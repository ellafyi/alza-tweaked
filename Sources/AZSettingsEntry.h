// Gear button in the top bar of Alza's own Settings & Security screen (Menu → Nastavení a zabezpečení),
// next to where Alza draws its round back button; opens the tweak's settings dialog.

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface AZSettingsEntry : NSObject
/// Alza's settings screen view model received an intent (the screen was opened or is in use).
+ (void)noteSettingsScreenActivity;
/// Called from the -[UIViewController viewDidAppear:] hook; recognises the screen by its title.
+ (void)viewControllerDidAppear:(UIViewController *)viewController;
@end

NS_ASSUME_NONNULL_END
