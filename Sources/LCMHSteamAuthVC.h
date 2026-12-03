#import <UIKit/UIKit.h>
#import "LCMHSteamWorkshopClient.h"

NS_ASSUME_NONNULL_BEGIN

/// Native iOS Steam authentication sheet supporting official Steam QR / Mobile App approval
/// and Username + Password + Steam Guard 2FA. Credentials stay strictly in local iOS Keychain.
@interface LCMHSteamAuthVC : UIViewController

@property (nonatomic, copy, nullable) void (^onAuthStateChanged)(LCMHSteamAccountInfo * _Nullable account);

@end

NS_ASSUME_NONNULL_END
