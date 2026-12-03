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

@implementation AZScrollSlot {
    __weak UIView *_view;
    __weak UIView *_root;
    CGFloat (^_heightForWidth)(CGFloat);
    CGFloat _applied;     // top inset added for the view
    CGFloat _expectedTop; // contentInset.top right after our change (NAN = not applied)
    NSUInteger _resets;   // times the scroll view's owner overwrote our inset
    NSTimer *_timer;
}

- (instancetype)initWithView:(UIView *)view rootView:(UIView *)rootView heightForWidth:(CGFloat (^)(CGFloat))heightForWidth {
    if ((self = [super init])) {
        _view = view;
        _root = rootView;
        _heightForWidth = [heightForWidth copy];
        _expectedTop = NAN;
        // SwiftUI rebuilds scroll views (loading → content) and may reset insets; re-check periodically.
        __weak typeof(self) weakSelf = self;
        _timer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *t) { [weakSelf update]; }];
    }
    return self;
}

- (void)dealloc {
    [_timer invalidate];
}

- (BOOL)update {
    UIView *view = _view, *root = _root;
    if (!view || !root) {
        [self detach];
        return NO;
    }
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
    if ([self layoutInScrollView:main]) return YES;

    // The scroll view ignores or keeps resetting the extra inset (SwiftUI owns it): the view would sit
    // in the unreachable area under the top bar, so never use this scroll view again.
    AZRejectScrollView(main);
    [self detachFromScrollView];
    if (self.attachmentChanged) self.attachmentChanged(NO);
    return NO;
}

/// NO when the scroll view does not honour the inset.
- (BOOL)layoutInScrollView:(UIScrollView *)sv {
    UIView *view = _view;
    CGFloat width = sv.bounds.size.width - 2 * kSideMargin;
    if (width <= 0) return YES;
    CGFloat height = ceil(_heightForWidth(width));
    CGFloat applied = height > 0 ? height + kTopGap + kBottomGap : 0;

    UIEdgeInsets inset = sv.contentInset;
    BOOL ours = !isnan(_expectedTop) && fabs(inset.top - _expectedTop) < 0.5;
    if (!ours && !isnan(_expectedTop) && ++_resets >= 3) {
        AZLog(@"scroll slot: %@ reset the inset %lu times (now %.1f)", NSStringFromClass(sv.class), (unsigned long)_resets, inset.top);
        return NO;
    }
    CGFloat base = ours ? inset.top - _applied : inset.top; // otherwise first attach or the owner reset it
    if (!ours || fabs(applied - _applied) > 0.5) {
        CGFloat adjustedBefore = sv.adjustedContentInset.top;
        CGFloat delta = base + applied - inset.top;
        BOOL atTop = sv.contentOffset.y <= -adjustedBefore + 1.0;
        inset.top = base + applied;
        sv.contentInset = inset;
        if (fabs(sv.adjustedContentInset.top - (adjustedBefore + delta)) > 0.5) {
            AZLog(@"scroll slot: %@ ignores contentInset (adjusted %.1f -> %.1f, wanted +%.1f)",
                  NSStringFromClass(sv.class), adjustedBefore, sv.adjustedContentInset.top, delta);
            return NO;
        }
        if (atTop) sv.contentOffset = CGPointMake(sv.contentOffset.x, -sv.adjustedContentInset.top);
    }
    _applied = applied;
    _expectedTop = base + applied;

    view.hidden = height <= 0;
    view.frame = CGRectMake(kSideMargin, -applied + kTopGap, width, height);
    if (view.superview != sv) [sv addSubview:view];
    if (sv.subviews.lastObject != view) [sv bringSubviewToFront:view];
    return YES;
}

- (void)detachFromScrollView {
    UIScrollView *sv = _scrollView;
    if (sv && !isnan(_expectedTop) && fabs(sv.contentInset.top - _expectedTop) < 0.5) {
        UIEdgeInsets inset = sv.contentInset;
        inset.top -= _applied;
        sv.contentInset = inset;
    }
    UIView *view = _view;
    if (view.superview == sv) [view removeFromSuperview];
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
