#import "AZScrollSlot.h"
#import "AZCore.h"

static const CGFloat kSideMargin = 12.0;
static const CGFloat kTopGap = 8.0;
static const CGFloat kBottomGap = 10.0;

static NSHashTable<UIScrollView *> *gRejected; // scroll views that do not honour an extra inset

static void AZRejectScrollView(UIScrollView *sv) {
    if (!gRejected) gRejected = [NSHashTable weakObjectsHashTable];
    [gRejected addObject:sv];
}

static void AZCollectScrollViews(UIView *view, UIView *exclude, NSUInteger depth, NSMutableArray *out) {
    if (view == exclude || view.hidden || view.alpha <= 0.01) return;
    if ([view isKindOfClass:UIScrollView.class] && ![view isKindOfClass:UITextView.class]) [out addObject:@[view, @(depth)]];
    for (UIView *sub in view.subviews) AZCollectScrollViews(sub, exclude, depth + 1, out);
}

/// Page scroller: covers most of the screen, scrolls vertically; among equals the innermost one
/// (full-screen containers wrap the scroll view that actually moves the content).
static UIScrollView *AZMainScrollViewExcluding(UIView *root, UIView *exclude) {
    CGRect rootBounds = root.bounds;
    if (!root.window || rootBounds.size.width <= 0 || rootBounds.size.height <= 0) return nil;
    NSMutableArray<NSArray *> *candidates = [NSMutableArray array];
    AZCollectScrollViews(root, exclude, 0, candidates);
    UIScrollView *best = nil;
    double bestScore = -1;
    for (NSArray *c in candidates) {
        UIScrollView *sv = c[0];
        if ([gRejected containsObject:sv] || !sv.scrollEnabled) continue;
        CGRect visible = CGRectIntersection([sv convertRect:sv.bounds toView:root], rootBounds);
        if (visible.size.width < rootBounds.size.width * 0.9 || visible.size.height < rootBounds.size.height * 0.5) continue;
        // Horizontal pagers (image galleries, carousels, page-style tab views) are not the page
        if (sv.contentSize.width > sv.bounds.size.width + 1 && sv.contentSize.height <= sv.bounds.size.height + 1) continue;
        BOOL scrollsVertically = sv.contentSize.height > sv.bounds.size.height - sv.adjustedContentInset.top - sv.adjustedContentInset.bottom + 1;
        double areaShare = (visible.size.width * visible.size.height) / (rootBounds.size.width * rootBounds.size.height);
        double score = (scrollsVertically ? 10.0 : 0.0) + round(areaShare * 20.0) + [c[1] unsignedIntegerValue] * 0.001;
        if (score > bestScore) {
            best = sv;
            bestScore = score;
        }
    }
    return best;
}

/// Breaks the CADisplayLink → target retain cycle.
@interface AZWeakProxy : NSProxy
@property (nonatomic, weak, readonly) id target;
+ (instancetype)proxyWithTarget:(id)target;
@end

@implementation AZWeakProxy
+ (instancetype)proxyWithTarget:(id)target {
    AZWeakProxy *p = [self alloc];
    p->_target = target;
    return p;
}
- (id)forwardingTargetForSelector:(SEL)sel { return _target; }
- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    return [_target methodSignatureForSelector:sel] ?: [NSObject instanceMethodSignatureForSelector:@selector(init)];
}
- (void)forwardInvocation:(NSInvocation *)invocation {} // target gone
@end

@implementation AZScrollSlot {
    __weak UIView *_view;
    __weak UIViewController *_host;
    CGFloat (^_heightForWidth)(CGFloat);
    CGFloat _applied;     // top safe area added for the view
    CGFloat _expectedTop; // additionalSafeAreaInsets.top right after our change (NAN = not applied)
    NSUInteger _resets;   // times the screen's owner overwrote our safe area
    NSTimer *_timer;
    CADisplayLink *_hold; // keeps the scroll position right after a resize
    CGFloat _holdTarget;
    CFTimeInterval _holdUntil;
    NSUInteger _holdCorrections;
}

- (instancetype)initWithView:(UIView *)view hostViewController:(UIViewController *)host heightForWidth:(CGFloat (^)(CGFloat))heightForWidth {
    if ((self = [super init])) {
        _view = view;
        _host = host;
        _heightForWidth = [heightForWidth copy];
        _expectedTop = NAN;
        // SwiftUI rebuilds scroll views (loading → content) and may reset the safe area; re-check periodically.
        __weak typeof(self) weakSelf = self;
        _timer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) { [weakSelf update]; }];
    }
    return self;
}

- (void)dealloc {
    [_timer invalidate];
    [_hold invalidate];
}

- (BOOL)update {
    UIView *view = _view;
    UIViewController *host = _host;
    if (!view || !host) {
        [self detach];
        return NO;
    }
    UIView *root = host.view;
    if (!root.window) return _scrollView != nil; // screen covered or being popped: keep the current state
    UIScrollView *current = _scrollView;
    UIScrollView *main = AZMainScrollViewExcluding(root, view);
    if (main != current) {
        [self detachFromScrollView];
        if (!main) {
            if (current && self.attachmentChanged) self.attachmentChanged(NO);
            return NO;
        }
        _scrollView = main;
        _resets = 0;
        view.translatesAutoresizingMaskIntoConstraints = YES;
        [main addSubview:view];
        if (!current && self.attachmentChanged) self.attachmentChanged(YES);
    }
    if ([self layoutInScrollView:main host:host]) return YES;

    // The screen ignores or keeps resetting the extra safe area: the view would sit in the unreachable
    // area under the top bar, so never use this scroll view again.
    AZRejectScrollView(main);
    [self detachFromScrollView];
    if (self.attachmentChanged) self.attachmentChanged(NO);
    return NO;
}

/// Reserves the space as extra top safe area of the screen: SwiftUI keeps the scroll view's contentInset
/// at zero (it overwrites changes) and insets the page by the safe area instead, while the navigation bar
/// buttons live outside the screen's view and stay put. NO when the scroll view does not follow.
- (BOOL)layoutInScrollView:(UIScrollView *)sv host:(UIViewController *)host {
    UIView *view = _view;
    CGFloat width = sv.bounds.size.width - 2 * kSideMargin;
    if (width <= 0) return YES;
    CGFloat height = ceil(_heightForWidth(width));
    CGFloat applied = height > 0 ? height + kTopGap + kBottomGap : 0;

    UIEdgeInsets extra = host.additionalSafeAreaInsets;
    BOOL ours = !isnan(_expectedTop) && fabs(extra.top - _expectedTop) < 0.5;
    if (!ours && !isnan(_expectedTop) && ++_resets >= 3) {
        AZLog(@"scroll slot: %@ reset the safe area %lu times (now %.1f)", NSStringFromClass(host.class), (unsigned long)_resets, extra.top);
        return NO;
    }
    CGFloat base = ours ? extra.top - _applied : extra.top; // otherwise first attach or the owner reset it
    if (!ours || fabs(applied - _applied) > 0.5) {
        CGFloat adjustedBefore = sv.adjustedContentInset.top;
        CGFloat offsetBefore = sv.contentOffset.y;
        CGFloat delta = base + applied - extra.top;
        BOOL atTop = offsetBefore <= -adjustedBefore + 1.0;
        extra.top = base + applied;
        host.additionalSafeAreaInsets = extra;
        [host.view layoutIfNeeded]; // propagates the safe area to the scroll view's adjusted inset
        if (fabs(sv.adjustedContentInset.top - (adjustedBefore + delta)) > 0.5) {
            AZLog(@"scroll slot: %@ does not follow the safe area (adjusted %.1f -> %.1f, wanted +%.1f)",
                  NSStringFromClass(sv.class), adjustedBefore, sv.adjustedContentInset.top, delta);
            extra.top -= applied;
            host.additionalSafeAreaInsets = extra;
            _expectedTop = NAN;
            return NO;
        }
        // The view grows/shrinks upwards (it sits at negative content y): keep its top where it is on screen,
        // or the page at its top. SwiftUI re-anchors its scroll position after safe area changes (it jumped to
        // the specs section when the chart expanded), so the target is held for a moment.
        CGFloat target = atTop ? -sv.adjustedContentInset.top : (ours ? offsetBefore - delta : offsetBefore);
        [self holdScrollView:sv atOffsetY:target];
    }
    _applied = applied;
    _expectedTop = base + applied;

    view.hidden = height <= 0;
    view.frame = CGRectMake(kSideMargin, -applied + kTopGap, width, height);
    if (view.superview != sv) [sv addSubview:view];
    if (sv.subviews.lastObject != view) [sv bringSubviewToFront:view];
    return YES;
}

/// Re-applies `y` every frame for a short time unless the user scrolls meanwhile.
- (void)holdScrollView:(UIScrollView *)sv atOffsetY:(CGFloat)y {
    sv.contentOffset = CGPointMake(sv.contentOffset.x, y);
    [_hold invalidate];
    _holdTarget = y;
    _holdUntil = CACurrentMediaTime() + 0.6;
    _holdCorrections = 0;
    _hold = [CADisplayLink displayLinkWithTarget:[AZWeakProxy proxyWithTarget:self] selector:@selector(holdTick:)];
    [_hold addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

- (void)holdTick:(CADisplayLink *)link {
    UIScrollView *sv = _scrollView;
    BOOL userScrolling = sv.isTracking || sv.isDragging || sv.isDecelerating;
    if (!sv || userScrolling || CACurrentMediaTime() > _holdUntil) {
        if (_holdCorrections) AZLog(@"scroll slot: kept scroll position against %lu re-anchors", (unsigned long)_holdCorrections);
        [_hold invalidate];
        _hold = nil;
        return;
    }
    if (fabs(sv.contentOffset.y - _holdTarget) > 0.5) {
        _holdCorrections++;
        sv.contentOffset = CGPointMake(sv.contentOffset.x, _holdTarget);
    }
}

- (void)detachFromScrollView {
    [_hold invalidate];
    _hold = nil;
    UIViewController *host = _host;
    if (host && !isnan(_expectedTop) && fabs(host.additionalSafeAreaInsets.top - _expectedTop) < 0.5) {
        UIEdgeInsets extra = host.additionalSafeAreaInsets;
        extra.top -= _applied;
        host.additionalSafeAreaInsets = extra;
    }
    UIView *view = _view;
    if (view.superview == _scrollView) [view removeFromSuperview];
    _scrollView = nil;
    _applied = 0;
    _expectedTop = NAN;
}

- (void)detach {
    [_timer invalidate];
    _timer = nil;
    [self detachFromScrollView];
}

@end
