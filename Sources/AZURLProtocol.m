#import "AZURLProtocol.h"
#import "AZCore.h"
#import "AZNetwork.h"
#import "AZProductSignals.h"

static NSString *const kHandledKey = @"AZURLProtocolHandled";

void AZInstallProtocolInConfiguration(NSURLSessionConfiguration *configuration) {
    if (!configuration || configuration.identifier.length) return; // background sessions ignore custom protocols
#ifndef GNUSTEP // protocolClasses is read-only there; only the off-device tests build this file with GNUstep
    NSArray *classes = configuration.protocolClasses ?: @[];
    if ([classes containsObject:AZURLProtocol.class]) return;
    configuration.protocolClasses = [@[AZURLProtocol.class] arrayByAddingObjectsFromArray:classes];
#endif
}

static NSURLSession *AZForwardingSession(void) {
    static NSURLSession *session;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        session = [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.defaultSessionConfiguration];
    });
    return session;
}

static NSString *AZFirstGroup(NSRegularExpression *re, NSString *s) {
    NSTextCheckingResult *m = [re firstMatchInString:s options:0 range:NSMakeRange(0, s.length)];
    return m ? [s substringWithRange:[m rangeAtIndex:1]] : nil;
}

static NSString *AZPathAndQuery(NSURL *url) {
    NSString *path = url.path ?: @"";
    return url.query.length ? [NSString stringWithFormat:@"%@?%@", path, url.query] : path;
}

static id AZNonNull(id v) { return v == NSNull.null ? nil : v; }

@implementation AZURLProtocol {
    NSURLSessionDataTask *_task;
    NSThread *_clientThread;
    NSArray<NSString *> *_modes;
    BOOL _stopped;
}

+ (BOOL)isAlzaHost:(NSString *)host {
    host = host.lowercaseString;
    if (host.length == 0) return NO;
    for (NSString *tld in @[@"alza.cz", @"alza.sk", @"alza.hu", @"alza.de", @"alza.at", @"alza.co.uk"]) {
        if ([host isEqualToString:tld] || [host hasSuffix:[@"." stringByAppendingString:tld]]) {
            // Static assets never carry product context
            return !([host hasPrefix:@"image."] || [host hasPrefix:@"cdn."] || [host hasPrefix:@"static."]);
        }
    }
    return NO;
}

+ (NSString *)detailCommodityIdFromURL:(NSURL *)url {
    static NSRegularExpression *re;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        re = [NSRegularExpression regularExpressionWithPattern:@"/commodity/v\\d+/(\\d{3,10})/detailPriceInfo"
                                                       options:NSRegularExpressionCaseInsensitive error:NULL];
    });
    return AZFirstGroup(re, AZPathAndQuery(url));
}

+ (NSString *)weakCommodityIdFromURL:(NSURL *)url {
    static NSRegularExpression *re;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        re = [NSRegularExpression regularExpressionWithPattern:@"(?:/products?/|/commodit(?:y|ies)/(?:v\\d+/)?|[?&](?:productId|commodityId)=|-d)(\\d{4,10})(?![0-9])"
                                                       options:NSRegularExpressionCaseInsensitive error:NULL];
    });
    return AZFirstGroup(re, AZPathAndQuery(url));
}

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    if ([NSURLProtocol propertyForKey:kHandledKey inRequest:request] ||
        [NSURLProtocol propertyForKey:AZInternalRequestKey inRequest:request]) {
        return NO;
    }
    NSURL *url = request.URL;
    NSString *scheme = url.scheme.lowercaseString;
    if (!([scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"]) || ![self isAlzaHost:url.host]) return NO;

    [AZCore noteMarketFromAlzaURL:url];
    NSString *detailId = [self detailCommodityIdFromURL:url];
    if (detailId) {
        AZNoteProductRequest(detailId, YES);
        NSString *method = request.HTTPMethod.uppercaseString ?: @"GET";
        return [method isEqualToString:@"GET"];
    }
    NSString *weakId = [self weakCommodityIdFromURL:url];
    if (weakId) AZNoteProductRequest(weakId, NO);
    return NO;
}

+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
    return request;
}

- (void)startLoading {
    NSMutableURLRequest *req = [self.request mutableCopy];
    [NSURLProtocol setProperty:@YES forKey:kHandledKey inRequest:req];
    _clientThread = NSThread.currentThread;
    NSString *mode = NSRunLoop.currentRunLoop.currentMode;
    _modes = (mode && ![mode isEqualToString:NSDefaultRunLoopMode]) ? @[NSDefaultRunLoopMode, mode] : @[NSDefaultRunLoopMode];

    __weak typeof(self) weakSelf = self;
    NSURL *url = self.request.URL;
    _task = [AZForwardingSession() dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        typeof(self) self_ = weakSelf;
        if (!self_) return;
        NSURLResponse *outResponse = response;
        NSData *outData = data;
        if (!error && [response isKindOfClass:NSHTTPURLResponse.class]) {
            if (((NSHTTPURLResponse *)response).statusCode == 200 && data.length) {
                outData = [AZURLProtocol processPriceInfo:data url:url];
            }
            outResponse = [AZURLProtocol response:(NSHTTPURLResponse *)response forDecodedLength:outData.length];
        }
        [self_ performOnClientThread:^{
            if (self_->_stopped) return;
            id<NSURLProtocolClient> client = self_.client;
            if (error) {
                [client URLProtocol:self_ didFailWithError:error];
                return;
            }
            [client URLProtocol:self_ didReceiveResponse:outResponse cacheStoragePolicy:NSURLCacheStorageNotAllowed];
            if (outData.length) [client URLProtocol:self_ didLoadData:outData];
            [client URLProtocolDidFinishLoading:self_];
        }];
    }];
    [_task resume];
}

- (void)stopLoading {
    _stopped = YES;
    [_task cancel];
    _task = nil;
}

- (void)performOnClientThread:(dispatch_block_t)block {
    [self performSelector:@selector(az_runBlock:) onThread:_clientThread withObject:[block copy] waitUntilDone:NO modes:_modes];
}

- (void)az_runBlock:(dispatch_block_t)block {
    block();
}

/// Reads the app's price box (discount header, primary price, currency) and strips HomeCredit in compact mode.
+ (NSData *)processPriceInfo:(NSData *)data url:(NSURL *)url {
    NSString *commodityId = [self detailCommodityIdFromURL:url];
    id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![root isKindOfClass:NSDictionary.class]) return data;

    NSDictionary *tag = AZNonNull(root[@"mainPriceTag"]);
    if (commodityId && [tag isKindOfClass:NSDictionary.class]) {
        NSString *primary = AZNonNull(tag[@"primaryPrice"]);
        NSString *header = AZNonNull(tag[@"headerText"]);
        NSString *compare = AZNonNull(tag[@"comparePrice"]);
        primary = [primary isKindOfClass:NSString.class] ? primary : nil;
        header = [header isKindOfClass:NSString.class] ? header : nil;
        compare = [compare isKindOfClass:NSString.class] ? compare : nil;
        [AZCore noteMarketFromPriceText:primary];
        [AZCore updateProductId:commodityId primaryPriceText:primary headerText:header comparePriceText:compare];
    }

    if (AZCore.isCompactMode) {
        NSData *stripped = [self dataByNullingTopLevelKey:@"alternativePriceTag" inJSON:data];
        if (stripped) {
            AZLog(@"compact mode active -> eliminating HomeCredit for %@", commodityId);
            return stripped;
        }
    }
    return data;
}

/// The forwarded body is already decompressed (and possibly edited): drop Content-Encoding, fix Content-Length.
+ (NSHTTPURLResponse *)response:(NSHTTPURLResponse *)response forDecodedLength:(NSUInteger)length {
    NSMutableDictionary *headers = [NSMutableDictionary dictionaryWithCapacity:response.allHeaderFields.count];
    [response.allHeaderFields enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSString *value, BOOL *stop) {
        if ([key caseInsensitiveCompare:@"Content-Encoding"] == NSOrderedSame) return;
        if ([key caseInsensitiveCompare:@"Content-Length"] == NSOrderedSame) return;
        headers[key] = value;
    }];
    headers[@"Content-Length"] = [NSString stringWithFormat:@"%lu", (unsigned long)length];
    return [[NSHTTPURLResponse alloc] initWithURL:response.URL statusCode:response.statusCode HTTPVersion:@"HTTP/1.1" headerFields:headers]
        ?: response;
}

+ (NSData *)dataByNullingTopLevelKey:(NSString *)key inJSON:(NSData *)json {
    const uint8_t *b = json.bytes;
    NSUInteger n = json.length;
    NSData *keyData = [key dataUsingEncoding:NSUTF8StringEncoding];
    NSUInteger klen = keyData.length;
    NSInteger depth = 0;

    // Skips a JSON string starting at b[i] == '"', returns index of the closing quote or n.
    NSUInteger (^skipString)(NSUInteger) = ^NSUInteger(NSUInteger i) {
        NSUInteger j = i + 1;
        while (j < n && b[j] != '"') j += (b[j] == '\\') ? 2 : 1;
        return j;
    };

    for (NSUInteger i = 0; i < n; i++) {
        uint8_t c = b[i];
        if (c == '"') {
            NSUInteger end = skipString(i);
            if (end >= n) return nil;
            BOOL isKey = depth == 1 && end - i - 1 == klen && memcmp(b + i + 1, keyData.bytes, klen) == 0;
            i = end;
            if (!isKey) continue;
            NSUInteger k = end + 1;
            while (k < n && (b[k] == ' ' || b[k] == '\t' || b[k] == '\r' || b[k] == '\n')) k++;
            if (k >= n || b[k] != ':') continue; // it was a value, not a key
            k++;
            while (k < n && (b[k] == ' ' || b[k] == '\t' || b[k] == '\r' || b[k] == '\n')) k++;
            if (k >= n || (b[k] != '{' && b[k] != '[')) return nil; // null or primitive: nothing to strip
            NSUInteger valueStart = k;
            NSInteger d = 0;
            for (; k < n; k++) {
                if (b[k] == '"') {
                    k = skipString(k);
                    if (k >= n) return nil;
                } else if (b[k] == '{' || b[k] == '[') {
                    d++;
                } else if (b[k] == '}' || b[k] == ']') {
                    if (--d == 0) break;
                }
            }
            if (k >= n) return nil;
            NSMutableData *out = [NSMutableData dataWithBytes:b length:valueStart];
            [out appendBytes:"null" length:4];
            [out appendBytes:b + k + 1 length:n - k - 1];
            return out;
        }
        if (c == '{' || c == '[') depth++;
        else if (c == '}' || c == ']') depth--;
    }
    return nil;
}

@end
