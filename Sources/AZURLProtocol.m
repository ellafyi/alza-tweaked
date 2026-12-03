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

/// Logs each distinct Alza endpoint once (ids replaced by {n}) so the diagnostics show which API the app uses.
static void AZNoteEndpoint(NSURLRequest *request) {
    static NSMutableSet<NSString *> *seen;
    static NSRegularExpression *digits;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        seen = [NSMutableSet set];
        digits = [NSRegularExpression regularExpressionWithPattern:@"\\d{3,}" options:0 error:NULL];
    });
    NSString *path = request.URL.path ?: @"";
    NSString *template = [NSString stringWithFormat:@"%@ %@%@", request.HTTPMethod ?: @"GET", request.URL.host,
                          [digits stringByReplacingMatchesInString:path options:0 range:NSMakeRange(0, path.length) withTemplate:@"{n}"]];
    @synchronized (seen) {
        if (seen.count >= 80 || [seen containsObject:template]) return;
        [seen addObject:template];
    }
    AZLog(@"api %@", template);
}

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

/// The app's product detail requests. Alza 2026.24 loads the product page from
/// www.alza.*/api/legacy/catalog/v14/product/<id> and webapi …/api/commodity/v1/<id> (both carry
/// `priceInfoV3`); older builds used webapi …/commodity/v<n>/<id>/detailPriceInfo*.
+ (NSString *)detailCommodityIdFromURL:(NSURL *)url {
    static NSRegularExpression *re;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        re = [NSRegularExpression regularExpressionWithPattern:
              @"^(?:.*/commodity/v\\d+/(\\d{3,10})/detailPriceInfo[^/?]*"
              @"|.*/legacy/catalog/v\\d+/product/(\\d{3,10})"
              @"|.*/api/commodity/v1/(\\d{3,10}))(?:\\?|$)"
              options:NSRegularExpressionCaseInsensitive error:NULL];
    });
    NSString *s = AZPathAndQuery(url);
    NSTextCheckingResult *m = [re firstMatchInString:s options:0 range:NSMakeRange(0, s.length)];
    for (NSUInteger g = 1; m && g < m.numberOfRanges; g++) {
        if ([m rangeAtIndex:g].location != NSNotFound) return [s substringWithRange:[m rangeAtIndex:g]];
    }
    return nil;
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
    AZNoteEndpoint(request);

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

/// Price box of the detail response: top level (detailPriceInfo*) or priceInfoV3 (legacy v14 product,
/// commodity v1).
static NSArray<NSArray<NSString *> *> *AZPriceTagParents(void) {
    return @[@[], @[@"priceInfoV3"]];
}

/// Reads the app's price box (discount header, primary price, currency) and strips HomeCredit in compact mode.
+ (NSData *)processPriceInfo:(NSData *)data url:(NSURL *)url {
    NSString *commodityId = [self detailCommodityIdFromURL:url];
    id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    if (![root isKindOfClass:NSDictionary.class]) return data;

    for (NSArray<NSString *> *parentPath in AZPriceTagParents()) {
        id parent = root;
        for (NSString *key in parentPath) parent = [parent isKindOfClass:NSDictionary.class] ? AZNonNull(parent[key]) : nil;
        NSDictionary *tag = [parent isKindOfClass:NSDictionary.class] ? AZNonNull(parent[@"mainPriceTag"]) : nil;
        if (!commodityId || ![tag isKindOfClass:NSDictionary.class]) continue;
        NSString *primary = AZNonNull(tag[@"primaryPrice"]);
        NSString *header = AZNonNull(tag[@"headerText"]);
        NSString *compare = AZNonNull(tag[@"comparePrice"]);
        primary = [primary isKindOfClass:NSString.class] ? primary : nil;
        header = [header isKindOfClass:NSString.class] ? header : nil;
        compare = [compare isKindOfClass:NSString.class] ? compare : nil;
        [AZCore noteMarketFromPriceText:primary];
        [AZCore updateProductId:commodityId primaryPriceText:primary headerText:header comparePriceText:compare];
        break;
    }

    if (AZCore.isCompactMode) {
        for (NSArray<NSString *> *parentPath in AZPriceTagParents()) {
            NSData *stripped = [self dataByNullingValueAtPath:[parentPath arrayByAddingObject:@"alternativePriceTag"] inJSON:data];
            if (stripped) {
                AZLog(@"compact mode active -> eliminating HomeCredit for %@", commodityId);
                return stripped;
            }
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

// Minimal JSON byte scanner: replaces one value in place so the rest of the response stays byte-identical
// (re-serialising would reformat numbers and reorder keys).

static NSUInteger AZSkipWhitespace(const uint8_t *b, NSUInteger n, NSUInteger i) {
    while (i < n && (b[i] == ' ' || b[i] == '\t' || b[i] == '\r' || b[i] == '\n')) i++;
    return i;
}

/// `i` at an opening quote; index after the closing quote, or NSNotFound.
static NSUInteger AZSkipString(const uint8_t *b, NSUInteger n, NSUInteger i) {
    for (NSUInteger j = i + 1; j < n; j++) {
        if (b[j] == '\\') j++;
        else if (b[j] == '"') return j + 1;
    }
    return NSNotFound;
}

/// `i` at the first byte of a value; index after it, or NSNotFound.
static NSUInteger AZSkipValue(const uint8_t *b, NSUInteger n, NSUInteger i) {
    if (i >= n) return NSNotFound;
    if (b[i] == '"') return AZSkipString(b, n, i);
    if (b[i] == '{' || b[i] == '[') {
        NSInteger depth = 0;
        for (NSUInteger k = i; k < n; k++) {
            if (b[k] == '"') {
                k = AZSkipString(b, n, k);
                if (k == NSNotFound) return NSNotFound;
                k--;
            } else if (b[k] == '{' || b[k] == '[') {
                depth++;
            } else if ((b[k] == '}' || b[k] == ']') && --depth == 0) {
                return k + 1;
            }
        }
        return NSNotFound;
    }
    NSUInteger k = i;
    while (k < n && b[k] != ',' && b[k] != '}' && b[k] != ']' && b[k] != ' ' && b[k] != '\t' && b[k] != '\r' && b[k] != '\n') k++;
    return k;
}

/// Byte range of the value at `path` (object keys from the object starting at `i`), or {NSNotFound, 0}.
static NSRange AZRangeOfValueAtPath(const uint8_t *b, NSUInteger n, NSUInteger i, NSArray<NSData *> *path, NSUInteger level) {
    i = AZSkipWhitespace(b, n, i);
    if (i >= n || b[i] != '{') return NSMakeRange(NSNotFound, 0);
    i++;
    NSData *wanted = path[level];
    while (YES) {
        i = AZSkipWhitespace(b, n, i);
        if (i >= n || b[i] != '"') return NSMakeRange(NSNotFound, 0); // '}' or malformed
        NSUInteger keyEnd = AZSkipString(b, n, i);
        if (keyEnd == NSNotFound) return NSMakeRange(NSNotFound, 0);
        BOOL match = keyEnd - i - 2 == wanted.length && memcmp(b + i + 1, wanted.bytes, wanted.length) == 0;
        i = AZSkipWhitespace(b, n, keyEnd);
        if (i >= n || b[i] != ':') return NSMakeRange(NSNotFound, 0);
        NSUInteger valueStart = AZSkipWhitespace(b, n, i + 1);
        NSUInteger valueEnd = AZSkipValue(b, n, valueStart);
        if (valueEnd == NSNotFound) return NSMakeRange(NSNotFound, 0);
        if (match) {
            if (level + 1 == path.count) return NSMakeRange(valueStart, valueEnd - valueStart);
            return AZRangeOfValueAtPath(b, n, valueStart, path, level + 1);
        }
        i = AZSkipWhitespace(b, n, valueEnd);
        if (i < n && b[i] == ',') i++;
        else return NSMakeRange(NSNotFound, 0);
    }
}

+ (NSData *)dataByNullingValueAtPath:(NSArray<NSString *> *)path inJSON:(NSData *)json {
    if (path.count == 0) return nil;
    NSMutableArray<NSData *> *keys = [NSMutableArray arrayWithCapacity:path.count];
    for (NSString *key in path) [keys addObject:[key dataUsingEncoding:NSUTF8StringEncoding]];
    const uint8_t *b = json.bytes;
    NSRange r = AZRangeOfValueAtPath(b, json.length, 0, keys, 0);
    if (r.location == NSNotFound || (b[r.location] != '{' && b[r.location] != '[')) return nil; // absent, null or primitive
    NSMutableData *out = [NSMutableData dataWithBytes:b length:r.location];
    [out appendBytes:"null" length:4];
    [out appendBytes:b + NSMaxRange(r) length:json.length - NSMaxRange(r)];
    return out;
}

@end
