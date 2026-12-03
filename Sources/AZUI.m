#import "AZUI.h"
#import "AZCore.h"
#import "AZDraw.h"

@implementation AZLabel

+ (instancetype)labelWithText:(NSString *)text size:(CGFloat)size bold:(BOOL)bold color:(UIColor *)color {
    AZLabel *l = [self new];
    l.text = text;
    l.font = AZFont(size, bold);
    l.textColor = color;
    l.numberOfLines = 0;
    return l;
}

- (void)drawTextInRect:(CGRect)rect {
    [super drawTextInRect:UIEdgeInsetsInsetRect(rect, _insets)];
}

- (CGSize)intrinsicContentSize {
    CGSize s = [super intrinsicContentSize];
    return CGSizeMake(s.width + _insets.left + _insets.right, s.height + _insets.top + _insets.bottom);
}

- (CGRect)textRectForBounds:(CGRect)bounds limitedToNumberOfLines:(NSInteger)lines {
    CGRect r = [super textRectForBounds:UIEdgeInsetsInsetRect(bounds, _insets) limitedToNumberOfLines:lines];
    return UIEdgeInsetsInsetRect(r, UIEdgeInsetsMake(-_insets.top, -_insets.left, -_insets.bottom, -_insets.right));
}

@end

UIView *AZSpacer(CGFloat height) {
    UIView *v = [UIView new];
    [v.heightAnchor constraintEqualToConstant:height].active = YES;
    return v;
}

UIView *AZFixedSize(UIView *view, CGFloat width, CGFloat height) {
    view.translatesAutoresizingMaskIntoConstraints = NO;
    if (width > 0) [view.widthAnchor constraintEqualToConstant:width].active = YES;
    if (height > 0) [view.heightAnchor constraintEqualToConstant:height].active = YES;
    return view;
}

UIWindow *AZKeyWindow(void) {
    UIWindow *fallback = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        UIWindowScene *ws = (UIWindowScene *)scene;
        for (UIWindow *w in ws.windows) {
            if (w.isKeyWindow) return w;
            if (!fallback && !w.hidden && w.windowLevel == UIWindowLevelNormal) fallback = w;
        }
    }
    return fallback;
}

static BOOL AZViewIsShown(UIView *v) {
    return v.window != nil && !v.hidden && v.alpha > 0.01;
}

UIViewController *AZTopViewController(void) {
    return AZLeafViewController(AZKeyWindow().rootViewController, YES);
}

UIViewController *AZLeafViewController(UIViewController *start, BOOL followPresentations) {
    UIViewController *vc = start;
    for (int guard = 0; vc && guard < 64; guard++) {
        UIViewController *presented = followPresentations ? vc.presentedViewController : nil;
        if (presented && !presented.isBeingDismissed) {
            vc = presented;
            continue;
        }
        if ([vc isKindOfClass:UINavigationController.class]) {
            UIViewController *top = ((UINavigationController *)vc).topViewController;
            if (top && top != vc) { vc = top; continue; }
            break;
        }
        if ([vc isKindOfClass:UITabBarController.class]) {
            UIViewController *sel = ((UITabBarController *)vc).selectedViewController;
            if (sel && sel != vc) { vc = sel; continue; }
            break;
        }
        // Generic container: descend into the visible child that covers most of the parent.
        UIViewController *best = nil;
        CGFloat bestArea = 0;
        CGFloat parentArea = vc.isViewLoaded ? vc.view.bounds.size.width * vc.view.bounds.size.height : 0;
        for (UIViewController *child in vc.childViewControllers) {
            if (!child.isViewLoaded || !AZViewIsShown(child.view)) continue;
            CGFloat area = child.view.bounds.size.width * child.view.bounds.size.height;
            if (area > bestArea) { bestArea = area; best = child; }
        }
        if (best && parentArea > 0 && bestArea >= parentArea * 0.5) {
            vc = best;
            continue;
        }
        break;
    }
    return vc;
}

void AZShowToast(NSString *message) {
    UIWindow *window = AZKeyWindow();
    if (!window) return;
    AZLabel *toast = [AZLabel labelWithText:message size:14.0 bold:NO color:UIColor.whiteColor];
    toast.insets = UIEdgeInsetsMake(10, 16, 10, 16);
    toast.textAlignment = NSTextAlignmentCenter;
    toast.backgroundColor = [UIColor colorWithWhite:0.15 alpha:0.92];
    toast.layer.cornerRadius = 18.0;
    toast.clipsToBounds = YES;
    toast.alpha = 0;
    toast.translatesAutoresizingMaskIntoConstraints = NO;
    [window addSubview:toast];
    [NSLayoutConstraint activateConstraints:@[
        [toast.centerXAnchor constraintEqualToAnchor:window.centerXAnchor],
        [toast.bottomAnchor constraintEqualToAnchor:window.safeAreaLayoutGuide.bottomAnchor constant:-64],
        [toast.widthAnchor constraintLessThanOrEqualToAnchor:window.widthAnchor constant:-48],
    ]];
    [UIView animateWithDuration:0.2 animations:^{ toast.alpha = 1; } completion:^(BOOL f) {
        [UIView animateWithDuration:0.3 delay:2.0 options:0 animations:^{ toast.alpha = 0; } completion:^(BOOL f2) {
            [toast removeFromSuperview];
        }];
    }];
}

UIButton *AZButton(NSString *title, UIFont *font, UIColor *foreground, UIColor *background,
                   CGFloat cornerRadius, NSDirectionalEdgeInsets insets, UIColor *stroke) {
    UIButtonConfiguration *cfg = [UIButtonConfiguration plainButtonConfiguration];
    cfg.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName: font,
        NSForegroundColorAttributeName: foreground,
    }];
    cfg.contentInsets = insets;
    cfg.background.backgroundColor = background ?: UIColor.clearColor;
    cfg.background.cornerRadius = cornerRadius;
    if (stroke) {
        cfg.background.strokeColor = stroke;
        cfg.background.strokeWidth = 1;
    }
    return [UIButton buttonWithConfiguration:cfg primaryAction:nil];
}

void AZCopyToPasteboard(NSString *text) {
    AZCore.suppressPasteboardProcessing = YES;
    UIPasteboard.generalPasteboard.string = text;
    AZCore.suppressPasteboardProcessing = NO;
}

@implementation AZDialogViewController {
    UIView *_card;
    NSLayoutConstraint *_cardWidth;
}

- (instancetype)init {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        self.modalPresentationStyle = UIModalPresentationOverFullScreen;
        self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
        UITraitCollection *traits = AZKeyWindow().traitCollection ?: UITraitCollection.currentTraitCollection;
        _dark = AZIsDark(traits);
        _sk = AZCore.isSlovak;
        _contentStack = [UIStackView new];
        _contentStack.axis = UILayoutConstraintAxisVertical;
        _contentStack.alignment = UIStackViewAlignmentFill;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = _dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    self.view.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
    UITapGestureRecognizer *outside = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(backgroundTapped:)];
    outside.cancelsTouchesInView = NO;
    [self.view addGestureRecognizer:outside];

    _card = [UIView new];
    _card.translatesAutoresizingMaskIntoConstraints = NO;
    _card.backgroundColor = _dark ? AZColor(0x1E1E1E) : UIColor.whiteColor;
    _card.layer.cornerRadius = 16.0;
    _card.layer.borderWidth = 1.0;
    _card.layer.borderColor = AZColor(_dark ? 0x333333 : 0xE5E5EA).CGColor;
    _card.clipsToBounds = YES;
    [self.view addSubview:_card];

    UIScrollView *scroll = [UIScrollView new];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.alwaysBounceVertical = NO;
    [_card addSubview:scroll];

    _contentStack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:_contentStack];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    // Fixed (required) card width: wrapped labels and fixed-width table columns must never be able
    // to shrink the card. A merely preferred width lost against content priorities on device and
    // collapsed the dialog to a sliver. Updated with the screen size in -viewWillLayoutSubviews.
    _cardWidth = [_card.widthAnchor constraintEqualToConstant:[self cardWidthForViewWidth:self.view.bounds.size.width]];
    NSLayoutConstraint *fitHeight = [_card.heightAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.heightAnchor];
    // Below the labels' vertical compression resistance (750): content taller than the screen scrolls
    // instead of being squeezed to fit the capped card.
    fitHeight.priority = UILayoutPriorityDefaultHigh - 10;
    [NSLayoutConstraint activateConstraints:@[
        [_card.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [_card.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor],
        _cardWidth,
        [_card.heightAnchor constraintLessThanOrEqualToAnchor:safe.heightAnchor constant:-24],
        fitHeight,

        [scroll.leadingAnchor constraintEqualToAnchor:_card.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:_card.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:_card.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:_card.bottomAnchor],

        [_contentStack.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:16],
        [_contentStack.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-16],
        [_contentStack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:16],
        [_contentStack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-16],
        [_contentStack.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-32],
    ]];

    [self buildContent];
}

- (CGFloat)cardWidthForViewWidth:(CGFloat)viewWidth {
    if (viewWidth <= 0) viewWidth = UIScreen.mainScreen.bounds.size.width;
    return floor(MIN(viewWidth - 32.0, 440.0));
}

- (void)viewWillLayoutSubviews {
    [super viewWillLayoutSubviews];
    CGFloat width = [self cardWidthForViewWidth:self.view.bounds.size.width];
    if (fabs(_cardWidth.constant - width) > 0.5) _cardWidth.constant = width;
}

- (void)buildContent {}

- (void)backgroundTapped:(UITapGestureRecognizer *)tap {
    if (!CGRectContainsPoint(_card.frame, [tap locationInView:self.view])) {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

- (void)presentFromTopViewController {
    UIViewController *top = AZTopViewController();
    if (!top) return;
    [top presentViewController:self animated:YES completion:nil];
}

- (UIView *)dividerWithVerticalMargin:(CGFloat)margin {
    UIView *wrap = [UIView new];
    UIView *line = [UIView new];
    line.backgroundColor = AZColor(_dark ? 0x333333 : 0xE5E5EA);
    line.translatesAutoresizingMaskIntoConstraints = NO;
    [wrap addSubview:line];
    [NSLayoutConstraint activateConstraints:@[
        [line.leadingAnchor constraintEqualToAnchor:wrap.leadingAnchor],
        [line.trailingAnchor constraintEqualToAnchor:wrap.trailingAnchor],
        [line.centerYAnchor constraintEqualToAnchor:wrap.centerYAnchor],
        [line.heightAnchor constraintEqualToConstant:1.0],
        [wrap.heightAnchor constraintEqualToConstant:1.0 + 2 * margin],
    ]];
    return wrap;
}

@end
