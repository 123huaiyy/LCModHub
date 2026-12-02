#import <UIKit/UIKit.h>
#import "LCMHHostBridge.h"
#import "LCMHNexusClient.h"

NS_ASSUME_NONNULL_BEGIN

/// Displays any NexusMods or GameBanana mod's artwork, 3-tier compatibility diagnosis, and downloadable files.
@interface LCMHNexusModDetailVC : UIViewController
@property (nonatomic, copy, nullable) void (^onModInstalled)(NSString *modName);
- (instancetype)initWithModItem:(LCMHNexusModItem *)modItem targetGame:(LCMHGameEntry *)targetGame;
@end

/// Full-site game search sheet supporting both NexusMods (3,000+ games) and GameBanana (Switch/MHGU/MHRise/Indie).
@interface LCMHNexusGameSearchVC : UIViewController
@property (nonatomic, copy) void (^onGameSelected)(LCMHNexusGameItem *gameItem);
- (instancetype)initWithSource:(LCMHWorkshopSource)source initialQuery:(nullable NSString *)initialQuery;
@end

/// Dedicated Offline Event Quest Unlocker UI for MHGU (bonus.c byte merger) & MHRise 16.0.2 (Switch DSSS v2 merger).
@interface LCMHEventQuestVC : UIViewController
- (instancetype)initWithGame:(LCMHGameEntry *)game;
@end

NS_ASSUME_NONNULL_END
