// Ports of upstream v1.10–v1.11 app tweaks: hide the Alzee assistant bubble, skip the seasonal splash,
// animation speed and the AlzaPlus+ referral share dialog (preview link + "Příště se neptat" switch).

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Constructor-time hooks (Remote Config flags, NSUserDefaults, window animation speed).
void AZInstallAppTweakHooks(void);
/// Hooks on Kotlin/Native-exported classes whose methods only exist once the Kotlin runtime is up;
/// cheap to call repeatedly (retries until the classes are ready).
void AZInstallDeferredAppTweakHooks(void);
/// NSUserDefaults instances Alza's Kotlin core uses (standard + suites it created).
NSArray<NSUserDefaults *> *AZAppDefaults(void);
/// Notifies Alza's own preference observers so the Alzee bubble follows the setting without a restart
/// (when Alza's remote flag already allows hiding).
void AZAlzeeSettingDidChange(void);

NS_ASSUME_NONNULL_END
