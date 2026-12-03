#import "AZProductTracker.h"
#import <objc/runtime.h>
#import "AZCore.h"
#import "AZUI.h"
#import "AZPriceHistoryChartView.h"
#import "AZBenefitPricesButtonView.h"
#import "AZSettingsViewController.h"

static const void *kBoundIdKey = &kBoundIdKey;
static const void *kAppearTimeKey = &kAppearTimeKey;
static const void *kDockKey = &kDockKey;

static NSString *AZBoundId(UIViewController *vc) { return objc_getAssociatedObject(vc, kBoundIdKey); }
static void AZBind(UIViewController *vc, NSString *cid) {
    objc_setAssociatedObject(vc, kBoundIdKey, cid, OBJC_ASSOCIATION_COPY_NONATOMIC);
}
static CFAbsoluteTime AZAppearTime(UIViewController *vc) {
    return [objc_getAssociatedObject(vc, kAppearTimeKey) doubleValue];
}

// Most recent product request that has not been assigned to a screen yet.
static NSString *gPendingId;
static BOOL gPendingStrong;
static CFAbsoluteTime gPendingTime;
static BOOL gPendingConsumed = YES;
// Last in-place rebind (variant switch); undone if a new screen turns out to own the product.
static __weak UIViewController *gRebindVC;
static NSString *gRebindPreviousId;
static CFAbsoluteTime gRebindTime;

@implementation AZProductTracker

+ (void)noteProductId:(NSString *)commodityId strong:(BOOL)strong {
    if (commodityId.length == 0 || [commodityId isEqualToString:@"0"]) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
        if ([commodityId isEqualToString:gPendingId] && now - gPendingTime < 2.0) {
            // Same request seen again (canInitWithRequest runs several times per request)
            if (!gPendingConsumed) gPendingStrong |= strong;
            return;
        }
        if (!gPendingConsumed && gPendingStrong && !strong && now - gPendingTime < 6.0) {
            // A product page also requests related products (accessories, carousels): keep the detail id.
            return;
        }
        gPendingId = [commodityId copy];
        gPendingStrong = strong;
        gPendingTime = now;
        gPendingConsumed = NO;
        AZLog(@"product request detected id=%@ strong=%d", commodityId, strong);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self resolve]; });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.7 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ [self resolve]; });
    });
}

+ (void)viewControllerDidAppear:(UIViewController *)viewController {
    if ([viewController conformsToProtocol:@protocol(AZOwnViewController)]) return;
    objc_setAssociatedObject(viewController, kAppearTimeKey, @(CFAbsoluteTimeGetCurrent()), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    dispatch_async(dispatch_get_main_queue(), ^{ [self resolve]; });
}

+ (void)resolve {
    UIViewController *top = AZTopViewController();
    if (!top || [top conformsToProtocol:@protocol(AZOwnViewController)]) return;
    // System sheets presented over a product page never own a product
    if ([top isKindOfClass:UIActivityViewController.class] || [top isKindOfClass:UIAlertController.class]) return;
    id<UIViewControllerTransitionCoordinator> tc = top.transitionCoordinator;
    if (tc) {
        [tc animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> ctx) {
            dispatch_async(dispatch_get_main_queue(), ^{ [self resolve]; });
        }];
        return;
    }

    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    NSString *bound = AZBoundId(top);
    CFAbsoluteTime appear = AZAppearTime(top);

    // A screen pushed onto the same stack right after an in-place rebind is the real owner of that product.
    UIViewController *rebound = gRebindVC;
    BOOL sameStack = top.navigationController != nil && top.navigationController == rebound.navigationController;
    if (rebound && rebound != top && sameStack && !bound && now - gRebindTime < 3.0 && appear >= gRebindTime - 0.5) {
        NSString *moved = AZBoundId(rebound);
        AZBind(rebound, gRebindPreviousId);
        [AZProductDock attachToViewController:rebound commodityId:gRebindPreviousId];
        AZBind(top, moved);
        bound = moved;
        gRebindVC = nil;
        AZLog(@"moved product %@ to newly appeared screen %@", moved, NSStringFromClass(top.class));
    }

    if (!gPendingConsumed && gPendingId && now - gPendingTime < 6.0) {
        if ([bound isEqualToString:gPendingId]) {
            gPendingConsumed = YES;
        } else if (!bound) {
            // Only a screen that appeared around the request can be the product screen
            // (keeps list screens that prefetch product data from being picked up).
            if (appear >= gPendingTime - 1.5 && appear <= gPendingTime + 4.0) {
                AZBind(top, gPendingId);
                bound = gPendingId;
                gPendingConsumed = YES;
                AZLog(@"bound product %@ to %@", bound, NSStringFromClass(top.class));
            }
        } else if (gPendingStrong && appear < gPendingTime && now - gPendingTime >= 1.5) {
            // Product detail reloaded in place (e.g. variant switch) and no new screen appeared.
            gRebindVC = top;
            gRebindPreviousId = bound;
            gRebindTime = now;
            AZBind(top, gPendingId);
            bound = gPendingId;
            gPendingConsumed = YES;
            AZLog(@"rebound %@ to product %@", NSStringFromClass(top.class), bound);
        }
    }

    if (bound) [AZProductDock attachToViewController:top commodityId:bound];
}

@end

void AZNoteProductRequest(NSString *commodityId, BOOL strong) {
    [AZProductTracker noteProductId:commodityId strong:strong];
}

// MARK: - Dock

@implementation AZProductDock {
    __weak UIViewController *_host;
    UIStackView *_stack;
    AZPriceHistoryChartView *_chart;
    AZBenefitPricesButtonView *_benefit;
    NSLayoutConstraint *_top;
    CGFloat _panStartOffset;
    NSLayoutConstraint *_compactWidth;
}

+ (void)attachToViewController:(UIViewController *)vc commodityId:(NSString *)commodityId {
    if (!vc.isViewLoaded) return;
    AZProductDock *dock = objc_getAssociatedObject(vc, kDockKey);
    if (!dock || dock.superview != vc.view) {
        [dock removeFromSuperview];
        dock = [[AZProductDock alloc] initWithHost:vc];
        objc_setAssociatedObject(vc, kDockKey, dock, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [dock bindCommodityId:commodityId];
    [vc.view bringSubviewToFront:dock];
}

- (instancetype)initWithHost:(UIViewController *)host {
    if ((self = [super initWithFrame:CGRectZero])) {
        _host = host;
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.layer.zPosition = 1000;

        _stack = [UIStackView new];
        _stack.axis = UILayoutConstraintAxisVertical;
        _stack.spacing = 6;
        _stack.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_stack];

        UIView *root = host.view;
        [root addSubview:self];
        UILayoutGuide *safe = root.safeAreaLayoutGuide;
        _top = [self.topAnchor constraintEqualToAnchor:safe.topAnchor constant:AZCore.dockOffset];
        [NSLayoutConstraint activateConstraints:@[
            _top,
            [self.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:12],
            [self.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-12],
            [_stack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
            [_stack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
            [_stack.topAnchor constraintEqualToAnchor:self.topAnchor],
            [_stack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        ]];

        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
        [self addGestureRecognizer:pan];
        UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
        [self addGestureRecognizer:longPress];

        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(settingsChanged)
                                                   name:AZSettingsDidChangeNotification object:nil];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(productInfoChanged:)
                                                   name:AZProductInfoDidChangeNotification object:nil];
    }
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)bindCommodityId:(NSString *)commodityId {
    BOOL changed = ![commodityId isEqualToString:_commodityId];
    _commodityId = [commodityId copy];
    if (changed || _stack.arrangedSubviews.count == 0) [self rebuild];
}

- (void)rebuild {
    for (UIView *v in _stack.arrangedSubviews) [v removeFromSuperview];

    if (AZCore.isChartVisible) {
        if (!_chart) {
            _chart = [AZPriceHistoryChartView new];
            _chart.translatesAutoresizingMaskIntoConstraints = NO;
            _compactWidth = [_chart.widthAnchor constraintEqualToConstant:180];
            [self applyShadow:_chart];
            __weak typeof(self) weakSelf = self;
            _chart.heightDidChange = ^{ [weakSelf animateLayout]; };
        }
        [_chart removeFromSuperview];
        [_chart invalidateIntrinsicContentSize];
        [_chart setNeedsDisplay];
        _compactWidth.active = AZCore.isCompactMode;
        if (AZCore.isCompactMode) {
            // Compact card sits at the trailing edge like it sits next to the price on Android
            UIView *row = [UIView new];
            [row addSubview:_chart];
            [NSLayoutConstraint activateConstraints:@[
                [_chart.trailingAnchor constraintEqualToAnchor:row.trailingAnchor],
                [_chart.topAnchor constraintEqualToAnchor:row.topAnchor],
                [_chart.bottomAnchor constraintEqualToAnchor:row.bottomAnchor],
            ]];
            [_stack addArrangedSubview:row];
        } else {
            [_stack addArrangedSubview:_chart];
        }
        [_chart loadCommodityId:_commodityId];
    }

    if (AZCore.isBenefitPricesButtonVisible) {
        if (!_benefit) {
            _benefit = [AZBenefitPricesButtonView new];
            [self applyShadow:_benefit];
        }
        [_stack addArrangedSubview:_benefit];
        [_benefit loadCommodityId:_commodityId];
    }

    self.hidden = _stack.arrangedSubviews.count == 0;
    [self clampOffsetAnimated:NO];
}

- (void)applyShadow:(UIView *)v {
    v.layer.shadowColor = UIColor.blackColor.CGColor;
    v.layer.shadowOpacity = 0.18;
    v.layer.shadowRadius = 6;
    v.layer.shadowOffset = CGSizeMake(0, 2);
}

- (void)settingsChanged {
    [self rebuild];
    [_benefit setNeedsDisplay];
}

- (void)productInfoChanged:(NSNotification *)n {
    if ([n.userInfo[@"commodityId"] isEqualToString:_commodityId]) [_chart setNeedsDisplay];
}

- (void)animateLayout {
    [UIView animateWithDuration:0.2 animations:^{
        [self.superview layoutIfNeeded];
    } completion:^(BOOL finished) {
        [self clampOffsetAnimated:YES];
    }];
}

// Touches in the transparent gaps go to the app underneath.
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    for (UIView *v in _stack.arrangedSubviews) {
        UIView *target = (v == _chart || v == _benefit) ? v : v.subviews.firstObject;
        if (target && !target.hidden && CGRectContainsPoint([target convertRect:target.bounds toView:self], point)) return YES;
    }
    return NO;
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    switch (pan.state) {
        case UIGestureRecognizerStateBegan:
            _panStartOffset = _top.constant;
            break;
        case UIGestureRecognizerStateChanged:
            _top.constant = [self clamp:_panStartOffset + [pan translationInView:self.superview].y];
            break;
        case UIGestureRecognizerStateEnded:
        case UIGestureRecognizerStateCancelled:
            [AZCore setDockOffset:_top.constant];
            break;
        default:
            break;
    }
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)lp {
    if (lp.state == UIGestureRecognizerStateBegan) [AZSettingsViewController presentIfNeeded];
}

- (CGFloat)clamp:(CGFloat)offset {
    UIView *root = self.superview;
    if (!root) return offset;
    CGFloat available = root.safeAreaLayoutGuide.layoutFrame.size.height;
    CGFloat height = self.bounds.size.height;
    return MAX(0, MIN(offset, available - height));
}

- (void)clampOffsetAnimated:(BOOL)animated {
    [self.superview layoutIfNeeded];
    CGFloat clamped = [self clamp:AZCore.dockOffset];
    if (fabs(clamped - _top.constant) < 0.5) return;
    _top.constant = clamped;
    if (animated) [self animateLayout];
}

@end
