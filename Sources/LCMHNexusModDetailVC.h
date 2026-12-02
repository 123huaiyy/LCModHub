#import <UIKit/UIKit.h>
#import "LCMHHostBridge.h"
#import "LCMHNexusClient.h"

NS_ASSUME_NONNULL_BEGIN

/// Displays a NexusMods mod's artwork, summary, Switch compatibility notes, and downloadable files.
@interface LCMHNexusModDetailVC : UIViewController

@property (nonatomic, copy, nullable) void (^onModInstalled)(NSString *modName);

- (instancetype)initWithModItem:(LCMHNexusModItem *)modItem targetGame:(LCMHGameEntry *)targetGame;

@end

/// Full-site NexusMods game search sheet so the user can bind ANY of NexusMods' 3,000+ games.
@interface LCMHNexusGameSearchVC : UIViewController

@property (nonatomic, copy) void (^onGameSelected)(LCMHNexusGameItem *gameItem);

- (instancetype)initWithInitialQuery:(nullable NSString *)initialQuery;

@end

NS_ASSUME_NONNULL_END
