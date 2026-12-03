#import "AZInlinePlacement.h"
#import "AZCore.h"
#import "AZPriceRowScan.h"

static const CGFloat kScanHeight = 280;     // title bottom → price row is ~40 pt; HomeCredit was ~110 pt tall
static const CGFloat kMaxChartWidth = 200;
static const CGFloat kMaxChartHeight = 130; // down to the Price Guarantee checkmark
static const CGFloat kMinChartHeight = 56;
static const NSInteger kQuickAttempts = 12; // 6 s at 0.5 s, then every 3 s (rendering is not free)

/// The product title, AlzaEshop's UIKit text view inside the SwiftUI page.
static UIView *AZFindTitleView(UIView *view, NSUInteger depth) {
    if (depth > 30 || view.hidden) return nil;
    if ([NSStringFromClass(view.class) hasSuffix:@"BaseTextView"]) return view;
    for (UIView *sub in view.subviews) {
        UIView *found = AZFindTitleView(sub, depth + 1);
        if (found) return found;
    }
    return nil;
}

@implementation AZInlinePlacement {
    __weak UIView *_view;
    __weak UIViewController *_host;
    __weak UIScrollView *_scrollView;
    CGRect _lastTitleFrame;
    CGSize _lastContentSize;
    NSInteger _attempts;
    CFTimeInterval _nextAttempt;
    BOOL _reportedFailure;
    NSTimer *_timer;
}

- (instancetype)initWithView:(UIView *)view hostViewController:(UIViewController *)host {
    if ((self = [super init])) {
        _view = view;
        _host = host;
        __weak typeof(self) weakSelf = self;
        _timer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) { [weakSelf update]; }];
    }
    return self;
}

- (void)dealloc {
    [_timer invalidate];
}

- (void)setPlaced:(BOOL)placed {
    if (_placed == placed) return;
    _placed = placed;
    if (self.placementChanged) self.placementChanged(placed);
}

- (BOOL)update {
    UIView *view = _view;
    UIViewController *host = _host;
    if (!view || !host) {
        [self detach];
        return NO;
    }
    UIView *root = host.view;
    if (!root.window) return _placed;

    UIView *title = AZFindTitleView(root, 0);
    UIScrollView *sv = nil;
    for (UIView *v = title.superview; v && v != root; v = v.superview) {
        if ([v isKindOfClass:UIScrollView.class] && v.bounds.size.height >= root.bounds.size.height * 0.5) sv = (UIScrollView *)v;
    }
    if (!title || !sv) return [self failedAttempt:@"no product title in a page scroll view"];

    CGRect titleFrame = [title convertRect:title.bounds toView:sv]; // content coordinates
    BOOL layoutChanged = !CGRectEqualToRect(titleFrame, _lastTitleFrame) || !CGSizeEqualToSize(sv.contentSize, _lastContentSize)
                      || sv != _scrollView;
    if (_placed && !layoutChanged && view.superview == sv) return YES;
    if (!_placed && !layoutChanged && CACurrentMediaTime() < _nextAttempt) return NO;
    _lastTitleFrame = titleFrame;
    _lastContentSize = sv.contentSize;
    _scrollView = sv;

    // The SwiftUI page content lives in the scroll view's child that contains the title.
    UIView *container = title;
    while (container.superview && container.superview != sv) container = container.superview;
    CGFloat regionY = CGRectGetMaxY(titleFrame);
    AZPixelRect price, room;
    NSString *method = nil;
    CGRect region = CGRectMake(0, regionY, sv.bounds.size.width, kScanHeight);
    if (![self scanContainer:container region:region price:&price room:&room method:&method]) {
        return [self failedAttempt:@"no price row below the title"];
    }

    CGFloat width = MIN(kMaxChartWidth, room.width);
    CGFloat height = MAX(kMinChartHeight, MIN(kMaxChartHeight, room.height));
    CGRect frame = CGRectMake(room.x + room.width - width, regionY + room.y, width, height);
    if (!_placed || !CGRectEqualToRect(view.frame, frame) || view.superview != sv) {
        AZLog(@"inline chart: price at y=%.0f (%ld pt tall), free %ldx%ld, placed at %@ (%@)", regionY + price.y, (long)price.height,
              (long)room.width, (long)room.height, NSStringFromCGRect(frame), method);
    }
    view.translatesAutoresizingMaskIntoConstraints = YES;
    if (view.superview != sv) [sv addSubview:view];
    view.frame = frame;
    [sv bringSubviewToFront:view];
    _attempts = 0;
    _reportedFailure = NO;
    self.placed = YES;
    return YES;
}

- (BOOL)failedAttempt:(NSString *)reason {
    _attempts++;
    _nextAttempt = CACurrentMediaTime() + (_attempts < kQuickAttempts ? 0 : 3.0);
    if (_attempts >= kQuickAttempts && !_reportedFailure) {
        _reportedFailure = YES;
        AZLog(@"inline chart: %@ after %ld attempts, using the top panel", reason, (long)_attempts);
        UIView *view = _view;
        if (view.superview && view.superview == _scrollView) [view removeFromSuperview];
        _placed = YES; // so the change to NO is reported even if it was never placed
        self.placed = NO;
    }
    return NO;
}

/// Renders `region` (content coordinates) of the page and scans it. Core Animation rendering first, the render
/// server snapshot second (SwiftUI may draw text in ways renderInContext does not capture).
- (BOOL)scanContainer:(UIView *)container region:(CGRect)region price:(AZPixelRect *)price room:(AZPixelRect *)room method:(NSString **)method {
    NSInteger w = (NSInteger)ceil(region.size.width), h = (NSInteger)ceil(region.size.height);
    if (w <= 0 || h <= 0) return NO;
    NSInteger bpr = w * 4;
    uint8_t *pixels = calloc((size_t)(bpr * h), 1);
    if (!pixels) return NO;
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    BOOL found = NO;
    for (int pass = 0; pass < 2 && !found; pass++) {
        memset(pixels, 0, (size_t)(bpr * h));
        CGContextRef ctx = CGBitmapContextCreate(pixels, (size_t)w, (size_t)h, 8, (size_t)bpr, space,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        if (!ctx) break;
        CGContextTranslateCTM(ctx, 0, h);
        CGContextScaleCTM(ctx, 1, -1);
        CGContextTranslateCTM(ctx, -container.frame.origin.x, -(region.origin.y - container.frame.origin.y));
        if (pass == 0) {
            [container.layer renderInContext:ctx];
        } else {
            UIGraphicsPushContext(ctx);
            [container drawViewHierarchyInRect:container.bounds afterScreenUpdates:NO];
            UIGraphicsPopContext();
        }
        CGContextRelease(ctx);
        found = AZFindPriceRow(pixels, w, h, bpr, 140, 50, price, room);
        if (found && method) *method = pass == 0 ? @"layer render" : @"snapshot";
    }
    CGColorSpaceRelease(space);
    free(pixels);
    return found;
}

- (void)detach {
    [_timer invalidate];
    _timer = nil;
    UIView *view = _view;
    if (view.superview && view.superview == _scrollView) [view removeFromSuperview];
    _placed = NO;
}

@end
