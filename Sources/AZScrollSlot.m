#import "AZScrollSlot.h"

static const CGFloat kSideMargin = 12.0;
static const CGFloat kTopGap = 8.0;
static const CGFloat kBottomGap = 10.0;

static void AZCollectScrollViews(UIView *view, UIView *exclude, NSMutableArray<UIScrollView *> *out) {
    if (view == exclude || view.hidden || view.alpha <= 0.01) return;
    if ([view isKindOfClass:UIScrollView.class] && ![view isKindOfClass:UITextView.class]) [out addObject:(UIScrollView *)view];
    for (UIView *sub in view.subviews) AZCollectScrollViews(sub, exclude, out);
}

static UIScrollView *AZMainScrollViewExcluding(UIView *root, UIView *exclude) {
    CGRect rootBounds = root.bounds;
    if (!root.window || rootBounds.size.width <= 0 || rootBounds.size.height <= 0) return nil;
    NSMutableArray<UIScrollView *> *candidates = [NSMutableArray array];
    AZCollectScrollViews(root, exclude, candidates);
    UIScrollView *best = nil;
    CGFloat bestArea = 0;
    for (UIScrollView *sv in candidates) {
        CGRect visible = CGRectIntersection([sv convertRect:sv.bounds toView:root], rootBounds);
        if (visible.size.width < rootBounds.size.width * 0.9 || visible.size.height < rootBounds.size.height * 0.5) continue;
        // Horizontal pagers (image galleries, carousels) are not the page
        if (sv.contentSize.width > sv.bounds.size.width + 1 && sv.contentSize.height <= sv.bounds.size.height + 1) continue;
        CGFloat area = visible.size.width * visible.size.height;
        if (area > bestArea + 1) { // ties keep the outermost one
            best = sv;
            bestArea = area;
        }
    }
    return best;
}

UIScrollView *AZMainScrollView(UIView *root) {
    return AZMainScrollViewExcluding(root, nil);
}

@implementation AZScrollSlot {
    __weak UIView *_view;
    __weak UIView *_root;
    CGFloat (^_heightForWidth)(CGFloat);
    CGFloat _applied;     // top inset added for the view
    CGFloat _expectedTop; // contentInset.top right after our change (NAN = not applied)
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
        view.translatesAutoresizingMaskIntoConstraints = YES;
        [main addSubview:view];
        if (!current && self.attachmentChanged) self.attachmentChanged(YES);
    }
    [self layoutInScrollView:main];
    return YES;
}

- (void)layoutInScrollView:(UIScrollView *)sv {
    UIView *view = _view;
    CGFloat width = sv.bounds.size.width - 2 * kSideMargin;
    if (width <= 0) return;
    CGFloat height = ceil(_heightForWidth(width));
    CGFloat applied = height > 0 ? height + kTopGap + kBottomGap : 0;

    UIEdgeInsets inset = sv.contentInset;
    BOOL ours = !isnan(_expectedTop) && fabs(inset.top - _expectedTop) < 0.5;
    CGFloat base = ours ? inset.top - _applied : inset.top; // otherwise first attach or the owner reset it
    if (!ours || fabs(applied - _applied) > 0.5) {
        BOOL atTop = sv.contentOffset.y <= -sv.adjustedContentInset.top + 1.0;
        inset.top = base + applied;
        sv.contentInset = inset;
        if (atTop) sv.contentOffset = CGPointMake(sv.contentOffset.x, -sv.adjustedContentInset.top);
    }
    _applied = applied;
    _expectedTop = base + applied;

    view.hidden = height <= 0;
    view.frame = CGRectMake(kSideMargin, -applied + kTopGap, width, height);
    if (view.superview != sv) [sv addSubview:view];
    if (sv.subviews.lastObject != view) [sv bringSubviewToFront:view];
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
