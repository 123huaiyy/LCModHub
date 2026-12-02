#import <Foundation/Foundation.h>
#import "LCMHHostBridge.h"

NS_ASSUME_NONNULL_BEGIN

@interface LCMHModRecord : NSObject
@property (nonatomic, copy) NSString *modId;
@property (nonatomic, copy) NSString *gameKey;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy, nullable) NSString *author;
@property (nonatomic, copy, nullable) NSString *version;
@property (nonatomic, copy, nullable) NSString *nexusDomain;
@property (nonatomic, assign) NSInteger nexusModId;
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) NSTimeInterval installedAt;
@property (nonatomic, assign) uint64_t sizeBytes;
@property (nonatomic, copy) NSString *summary;
@property (nonatomic, copy) NSArray<NSString *> *warnings;
@property (nonatomic, copy) NSString *stagedFolderName;
@property (nonatomic, copy) NSArray<NSString *> *deployedRelativePaths;
@property (nonatomic, copy, nullable) NSString *mhguDeployedFolderName; // Active name in Documents/data/mods/
- (NSDictionary *)toDictionary;
+ (nullable instancetype)fromDictionary:(NSDictionary *)dict;
@end

@interface LCMHGameOverrideConfig : NSObject
@property (nonatomic, copy, nullable) NSString *nexusDomain;
@property (nonatomic, copy, nullable) NSString *nexusGameName;
@property (nonatomic, assign) NSInteger nexusGameId;
@property (nonatomic, assign) NSInteger gameBananaGameId;
@property (nonatomic, copy, nullable) NSString *gameBananaGameName;
@property (nonatomic, copy, nullable) NSString *thunderstoreSlug;
@property (nonatomic, copy, nullable) NSString *thunderstoreName;
@property (nonatomic, copy, nullable) NSString *customModSubdir;
@property (nonatomic, assign) NSInteger adapterOverride; // -1 = auto, else LCMHModAdapterType
- (NSDictionary *)toDictionary;
+ (instancetype)fromDictionary:(NSDictionary *)dict;
@end

@interface LCMHModManager : NSObject

+ (instancetype)sharedManager;

// Settings
@property (nonatomic, copy, nullable) NSString *nexusApiKey;
@property (nonatomic, assign) NSInteger mhrisePatchIndex;      // 0 = auto detect, else 2..99
@property (nonatomic, assign) BOOL mhriseUseDeflate;           // Default NO (faster load on iOS)
@property (nonatomic, assign) NSUInteger downloaderMaxConnections; // Default 6 (1/4/6/8)
@property (nonatomic, copy) NSArray<NSDictionary<NSString *, NSString *> *> *customPortalBookmarks;
@property (nonatomic, assign) BOOL floatingButtonHidden;
@property (nonatomic, assign) double floatingButtonNormX;      // 0..1
@property (nonatomic, assign) double floatingButtonNormY;      // 0..1

- (void)saveSettings;

// Per-game resolved config
- (LCMHGameOverrideConfig *)overrideConfigForGameKey:(NSString *)gameKey;
- (void)setOverrideConfig:(LCMHGameOverrideConfig *)config forGameKey:(NSString *)gameKey;
- (LCMHModAdapterType)effectiveAdapterForGame:(LCMHGameEntry *)game;
- (nullable NSString *)effectiveNexusDomainForGame:(LCMHGameEntry *)game;
- (nullable NSString *)effectiveNexusGameNameForGame:(LCMHGameEntry *)game;
- (NSInteger)effectiveNexusGameIdForGame:(LCMHGameEntry *)game;
- (NSInteger)effectiveGameBananaIdForGame:(LCMHGameEntry *)game;
- (nullable NSString *)effectiveGameBananaNameForGame:(LCMHGameEntry *)game;
- (nullable NSString *)effectiveThunderstoreSlugForGame:(LCMHGameEntry *)game;
- (nullable NSString *)effectiveThunderstoreNameForGame:(LCMHGameEntry *)game;
- (NSString *)effectiveModSubdirForGame:(LCMHGameEntry *)game;
- (nullable NSURL *)effectiveModTargetURLForGame:(LCMHGameEntry *)game;

// Query installed mods
- (NSArray<LCMHModRecord *> *)modsForGameKey:(NSString *)gameKey;
- (NSUInteger)totalEnabledModCount;

/// Imports a .zip, extracted folder, .pak, .nro, or cheat .txt into the specified game,
/// automatically running PC->Switch conversion when targeting MHRise!
- (void)importModFromURL:(NSURL *)sourceURL
                intoGame:(LCMHGameEntry *)game
             displayName:(nullable NSString *)displayName
                  author:(nullable NSString *)author
                 version:(nullable NSString *)version
             nexusDomain:(nullable NSString *)nexusDomain
              nexusModId:(NSInteger)nexusModId
                progress:(nullable void (^)(NSString *statusText))progress
              completion:(void (^)(LCMHModRecord * _Nullable record, NSError * _Nullable error))completion;

- (void)setMod:(LCMHModRecord *)record
       enabled:(BOOL)enabled
       forGame:(LCMHGameEntry *)game
    completion:(void (^)(BOOL success, NSString * _Nullable message))completion;

- (void)moveMod:(LCMHModRecord *)record
      direction:(NSInteger)delta // -1 up (earlier), +1 down (later/higher priority)
        forGame:(LCMHGameEntry *)game
     completion:(void (^)(BOOL success, NSString * _Nullable message))completion;

- (void)deleteMod:(LCMHModRecord *)record
          forGame:(LCMHGameEntry *)game
       completion:(void (^)(BOOL success, NSString * _Nullable message))completion;

/// Rebuilds the unified MHRise KPKA patch .pak + merged cheats for the given game.
- (void)rebuildMHRiseDeploymentForGame:(LCMHGameEntry *)game
                            completion:(void (^)(BOOL success, NSString * _Nullable message))completion;

@end

NS_ASSUME_NONNULL_END
