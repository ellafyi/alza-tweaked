#import "AZSettingsEntry.h"
#import <objc/runtime.h>
#import "AZCore.h"
#import "AZDraw.h"
#import "AZScrollSlot.h"
#import "AZSettingsViewController.h"
#import "AZUI.h"

static const void *kEntrySlotKey = &kEntrySlotKey;
static const uint32_t kGreen = 0x00A651;

static UIColor *AZDynamic(uint32_t light, uint32_t dark) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *t) { return AZColor(AZIsDark(t) ? dark : light); }];
}

/// Card styled like a settings row: gear badge, title, short summary, chevron.
@interface AZSettingsEntryView : UIView
@end

@implementation AZSettingsEntryView

- (instancetype)init {
    if ((self = [super initWithFrame:CGRectZero])) {
        BOOL sk = AZCore.isSlovak;
        self.backgroundColor = AZDynamic(0xFFFFFF, 0x1E1E1E);
        self.layer.cornerRadius = 12;
        self.layer.borderWidth = 1;
        self.layer.borderColor = AZColor(0xE5E5EA).CGColor;

        AZLabel *icon = [AZLabel labelWithText:@"⚙︎" size:17 bold:YES color:UIColor.whiteColor];
        icon.textAlignment = NSTextAlignmentCenter;
        icon.backgroundColor = AZColor(kGreen);
        icon.layer.cornerRadius = 8;
        icon.clipsToBounds = YES;
        AZFixedSize(icon, 32, 32);

        UIStackView *text = [UIStackView new];
        text.axis = UILayoutConstraintAxisVertical;
        text.spacing = 2;
        [text addArrangedSubview:[AZLabel labelWithText:(sk ? @"ellafyi – Rozšírenie pre Alzu" : @"ellafyi – Rozšíření pro Alzu")
                                                   size:15 bold:YES color:AZDynamic(0x111827, 0xF3F4F6)]];
        [text addArrangedSubview:[AZLabel labelWithText:(sk ? @"Graf cien, cenníky Alzy, odkazy, Alzee, animácie"
                                                             : @"Graf cen, ceníky Alzy, odkazy, Alzee, animace")
                                                   size:12 bold:NO color:AZDynamic(0x6B7280, 0x8E8E93)]];

        AZLabel *chevron = [AZLabel labelWithText:@"›" size:22 bold:NO color:AZDynamic(0x9CA3AF, 0x6B7280)];
        [chevron setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];

        UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[icon, text, chevron]];
        row.axis = UILayoutConstraintAxisHorizontal;
        row.alignment = UIStackViewAlignmentCenter;
        row.spacing = 12;
        row.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:row];
        [NSLayoutConstraint activateConstraints:@[
            [row.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:12],
            [row.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-12],
            [row.topAnchor constraintEqualToAnchor:self.topAnchor constant:10],
            [row.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-10],
        ]];

        [self addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(open)]];
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton;
        self.accessibilityLabel = sk ? @"ellafyi – Rozšírenie pre Alzu" : @"ellafyi – Rozšíření pro Alzu";
    }
    return self;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    self.layer.borderColor = AZColor(AZIsDark(self.traitCollection) ? 0x333333 : 0xE5E5EA).CGColor;
}

- (void)open {
    [AZSettingsViewController presentIfNeeded];
}

@end

@implementation AZSettingsEntry

+ (void)attachToViewController:(UIViewController *)vc {
    if (!vc.isViewLoaded || [vc conformsToProtocol:@protocol(AZOwnViewController)]) return;
    AZScrollSlot *slot = objc_getAssociatedObject(vc, kEntrySlotKey);
    if (!slot) {
        AZSettingsEntryView *entry = [AZSettingsEntryView new];
        __weak AZSettingsEntryView *weakEntry = entry;
        slot = [[AZScrollSlot alloc] initWithView:entry rootView:vc.view heightForWidth:^CGFloat(CGFloat width) {
            return [weakEntry systemLayoutSizeFittingSize:CGSizeMake(width, UILayoutFittingCompressedSize.height)
                            withHorizontalFittingPriority:UILayoutPriorityRequired
                                  verticalFittingPriority:UILayoutPriorityFittingSizeLevel].height;
        }];
        // The slot only references the view weakly; the view controller keeps both alive.
        objc_setAssociatedObject(vc, kEntrySlotKey, slot, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(slot, kEntrySlotKey, entry, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        AZLog(@"settings entry added to %@", NSStringFromClass(vc.class));
    }
    [slot update]; // keeps retrying on its timer until the screen's scroll view exists
}

+ (void)attachToTopViewControllerAfterTransition {
    UIViewController *top = AZTopViewController();
    if (!top) return;
    id<UIViewControllerTransitionCoordinator> tc = top.transitionCoordinator;
    if (tc) {
        [tc animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> ctx) {
            dispatch_async(dispatch_get_main_queue(), ^{ [self attachToTopViewControllerAfterTransition]; });
        }];
        return;
    }
    [self attachToViewController:top];
}

+ (void)noteSettingsScreenActivity {
    dispatch_async(dispatch_get_main_queue(), ^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [self attachToTopViewControllerAfterTransition];
        });
    });
}

+ (void)viewControllerDidAppear:(UIViewController *)viewController {
    static NSSet<NSString *> *titles;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // Alza's own titles for Menu → Settings & Security (Kotlin string defaults of labelSettingsAndSecurity)
        titles = [NSSet setWithArray:@[@"nastavení a zabezpečení", @"nastavenie a zabezpečenie",
                                       @"settings and security", @"einstellungen und sicherheit"]];
    });
    NSString *title = viewController.navigationItem.title ?: viewController.title;
    if (title.length && [titles containsObject:title.lowercaseString]) [self attachToViewController:viewController];
}

@end
