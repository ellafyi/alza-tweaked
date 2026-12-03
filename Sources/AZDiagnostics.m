#import "AZDiagnostics.h"
#import "AZCore.h"

static const NSUInteger kMaxViewLines = 300;
static const NSUInteger kMaxDepth = 40;

static NSString *AZInsets(UIEdgeInsets i) {
    return [NSString stringWithFormat:@"{%.0f,%.0f,%.0f,%.0f}", i.top, i.left, i.bottom, i.right];
}

static void AZDumpViewControllers(UIViewController *vc, NSUInteger depth, NSMutableString *out) {
    if (!vc || depth > 12) return;
    NSString *title = vc.navigationItem.title ?: vc.title;
    [out appendFormat:@"%*s%@%@ addSafe=%@\n", (int)(depth * 2), "", NSStringFromClass(vc.class),
                      title.length ? [NSString stringWithFormat:@" \"%@\"", title] : @"", AZInsets(vc.additionalSafeAreaInsets)];
    for (UIViewController *child in vc.childViewControllers) AZDumpViewControllers(child, depth + 1, out);
}

static void AZDumpViews(UIView *view, UIView *root, NSUInteger depth, NSUInteger *lines, NSMutableString *out) {
    if (*lines >= kMaxViewLines || depth > kMaxDepth) return;
    CGRect f = [view convertRect:view.bounds toView:root];
    [out appendFormat:@"%*s%@ [%.0f,%.0f %.0fx%.0f]%@%@", (int)(depth * 2), "", NSStringFromClass(view.class),
                      f.origin.x, f.origin.y, f.size.width, f.size.height,
                      view.hidden ? @" hidden" : @"", view.alpha < 0.99 ? [NSString stringWithFormat:@" a=%.2f", view.alpha] : @""];
    if ([view isKindOfClass:UIScrollView.class]) {
        UIScrollView *sv = (UIScrollView *)view;
        [out appendFormat:@" SCROLL size=%.0fx%.0f off=%.0f,%.0f inset=%@ adj=%@ safe=%@ beh=%ld en=%d",
                          sv.contentSize.width, sv.contentSize.height, sv.contentOffset.x, sv.contentOffset.y,
                          AZInsets(sv.contentInset), AZInsets(sv.adjustedContentInset), AZInsets(sv.safeAreaInsets),
                          (long)sv.contentInsetAdjustmentBehavior, sv.scrollEnabled];
    }
    [out appendString:@"\n"];
    (*lines)++;
    for (UIView *sub in view.subviews) AZDumpViews(sub, root, depth + 1, lines, out);
}

/// SwiftUI content has no UIViews; its accessibility elements carry the on-screen frames of texts.
static void AZDumpAccessibility(id node, NSUInteger depth, NSUInteger *count, NSMutableString *out) {
    if (depth > 12 || *count >= 150) return;
    NSArray *children = nil;
    @try {
        children = [node accessibilityElements];
        if (!children.count && [node respondsToSelector:@selector(accessibilityElementCount)]) {
            NSInteger n = [node accessibilityElementCount];
            if (n > 0 && n != NSNotFound) {
                NSMutableArray *list = [NSMutableArray array];
                for (NSInteger i = 0; i < MIN(n, 200); i++) {
                    id e = [node accessibilityElementAtIndex:i];
                    if (e) [list addObject:e];
                }
                children = list;
            }
        }
    } @catch (NSException *e) {
        return;
    }
    if (!children.count && [node isKindOfClass:UIView.class]) children = ((UIView *)node).subviews;
    for (id child in children) {
        if ([child isAccessibilityElement] || [child accessibilityLabel].length) {
            CGRect f = [child accessibilityFrame];
            [out appendFormat:@"%*s%@ \"%@\" [%.0f,%.0f %.0fx%.0f]\n", (int)(depth * 2), "", NSStringFromClass([child class]),
                              [child accessibilityLabel] ?: @"", f.origin.x, f.origin.y, f.size.width, f.size.height];
            (*count)++;
        }
        AZDumpAccessibility(child, depth + 1, count, out);
    }
}

NSString *AZDiagnosticsReport(UIViewController *screen) {
    NSMutableString *out = [NSMutableString string];
    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    [out appendFormat:@"AlzaTweak diagnostics\niOS %@, Alza %@\n", UIDevice.currentDevice.systemVersion, info[@"CFBundleShortVersionString"]];
    UIViewController *root = screen;
    while (root.parentViewController) root = root.parentViewController;
    if (screen) {
        [out appendFormat:@"\n== screen: %@\n", NSStringFromClass(screen.class)];
        [out appendString:@"\n== view controllers\n"];
        AZDumpViewControllers(root, 0, out);
        [out appendString:@"\n== views (frames in screen view coordinates)\n"];
        NSUInteger lines = 0;
        if (screen.isViewLoaded) AZDumpViews(screen.view, screen.view, 0, &lines, out);
        if (lines >= kMaxViewLines) [out appendString:@"…\n"];
        [out appendString:@"\n== accessibility elements (screen coordinates)\n"];
        NSUInteger axCount = 0;
        if (screen.isViewLoaded) AZDumpAccessibility(screen.view, 0, &axCount, out);
        [out appendFormat:@"(%lu elements)\n", (unsigned long)axCount];
    }
    [out appendString:@"\n== log\n"];
    for (NSString *line in AZRecentLog()) [out appendFormat:@"%@\n", line];
    return out;
}
