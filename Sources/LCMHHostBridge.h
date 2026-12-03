#import <Foundation/Foundation.h>
#import <TargetConditionals.h>
#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
#endif

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, LCMHModAdapterType) {
    LCMHModAdapterGenericFolder = 0,
    LCMHModAdapterMHRise = 1,
    LCMHModAdapterMHGU = 2,
    LCMHModAdapterSwitchOverlay = 3,
    LCMHModAdapterREEngineNSW2 = 4,
    LCMHModAdapterModSubfolder = 5,
};

@interface LCMHGameEntry : NSObject
@property (nonatomic, copy) NSString *gameKey;          // Stable key (private_/shared_ + sanitized folder)
@property (nonatomic, copy) NSString *folderName;       // .app folder name
@property (nonatomic, copy) NSString *bundleId;
@property (nonatomic, copy) NSString *displayName;
@property (nonatomic, copy, nullable) NSString *version;
@property (nonatomic, strong) NSURL *bundleURL;
@property (nonatomic, strong, nullable) NSURL *dataContainerURL; // .../Data/Application/<UUID>
@property (nonatomic, strong, nullable) NSURL *documentsURL;     // .../Data/Application/<UUID>/Documents
@property (nonatomic, assign) BOOL isShared;
@property (nonatomic, assign) BOOL hasDataContainer;
@property (nonatomic, assign) LCMHModAdapterType defaultAdapter;
@property (nonatomic, copy, nullable) NSString *defaultNexusDomain;
@property (nonatomic, copy, nullable) NSString *defaultNexusGameName;
@property (nonatomic, assign) NSInteger defaultNexusGameId;
@property (nonatomic, assign) NSInteger defaultGameBananaGameId;
@property (nonatomic, copy, nullable) NSString *defaultGameBananaGameName;
@property (nonatomic, copy, nullable) NSString *defaultThunderstoreSlug;
@property (nonatomic, copy, nullable) NSString *defaultThunderstoreName;
@property (nonatomic, assign) NSInteger defaultSteamAppId;
@property (nonatomic, copy, nullable) NSString *defaultSteamGameName;
@property (nonatomic, assign) BOOL defaultHasSteamWorkshop;
@property (nonatomic, copy) NSString *defaultModSubdir; // Relative to game's Documents/
@property (nonatomic, copy, nullable) NSString *switchTitleId;
@property (nonatomic, copy) NSString *engineBadge;
@end

@interface LCMHHostBridge : NSObject

/// Strict guard: returns YES ONLY when running in the LiveContainer main host UI process.
/// Returns NO in all Guest apps, LiveProcess multitask extensions, and built-in SideStore.
+ (BOOL)isLiveContainerHostUI;

+ (NSString *)detectedLiveContainerVersion;

/// Scans installed LiveContainer apps, resolves each app's Data/Documents path, and infers mod adapter & NexusMods profile.
+ (NSArray<LCMHGameEntry *> *)scanInstalledGames;

/// Classifies an app entry's adapter, mod target subdirectory, and Workshop bindings from bundle metadata.
+ (void)classifyGameEntry:(LCMHGameEntry *)entry infoPlist:(NSDictionary *)info;

#if TARGET_OS_IPHONE
/// Loads app icon asynchronously with a small bounded cache (purgeable before game launch).
+ (void)loadIconForGame:(LCMHGameEntry *)game completion:(void (^)(UIImage * _Nullable image))completion;
+ (void)purgeIconCache;

/// Opens a private app folder directly in the iOS Files app via shareddocuments://.
+ (void)openFolderInFilesApp:(NSURL *)folderURL
                    isShared:(BOOL)isShared
                  completion:(nullable void (^)(BOOL opened, NSString * _Nullable message))completion;

/// Detects whether LiveContainer's multitask virtual window is currently active on screen.
+ (BOOL)isMultitaskGuestVisibleInWindow:(nullable UIWindow *)window;
#endif

/// Checks GitHub Releases for newer LCModHub versions.
+ (void)checkForLatestReleaseWithCompletion:(void (^)(NSString * _Nullable latestTag,
                                                      NSString * _Nullable htmlURL,
                                                      NSError * _Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
