#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Main iOS 26 Liquid Glass Mod Hub modal presenting:
///  0. Installed Mods (per LiveContainer game toggle, PC->Switch auto-convert, priority order)
///  1. NexusMods Workshop (searchable 2-column visual card grid for ALL games)
///  2. Settings & Adapter (per-game Nexus binding, MHRise patch slot, optional API key, logs)
@interface LCMHHubViewController : UIViewController

@property (nonatomic, copy, nullable) void (^onRequestResetFloatingButton)(void);
@property (nonatomic, copy, nullable) void (^onDismiss)(void);

@end

NS_ASSUME_NONNULL_END
