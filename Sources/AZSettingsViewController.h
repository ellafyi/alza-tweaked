// Port of MorpheSettingsCardView.java as a dialog (opened by shaking the device, long-pressing the
// product panel, or the ⚙︎ button in the benefit prices dialog).

#import "AZUI.h"

@interface AZSettingsViewController : AZDialogViewController
/// Presents the settings dialog unless one is already visible.
+ (void)presentIfNeeded;
@end
