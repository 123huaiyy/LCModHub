#import <Foundation/Foundation.h>
#import "LCMHHostBridge.h"
#import "LCMHGameAutoProbe.h"

NS_ASSUME_NONNULL_BEGIN

@interface LCMHModRecord : NSObject
@property (nonatomic, copy) NSString *modId;
@property (nonatomic, copy) NSString *gameKey;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy, nullable) NSString *author;
@property (nonatomic, copy, nullable) NSString *version;
@property (nonatomic, copy, nullable) NSString *nexusDomain;
@property (nonatomic, assign) NSInteger nexusModId;
@property (nonatomic, copy, nullable) NSString *previewImageUrl;       // Remote cover URL (Nexus/GB/TS/GH/MR)
@property (nonatomic, copy, nullable) NSString *localPreviewImageName; // Offline cached file in staged folder (e.g. preview.img)
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) NSTimeInterval installedAt;
@property (nonatomic, assign) uint64_t sizeBytes;
@property (nonatomic, copy) NSString *summary;
@property (nonatomic, copy) NSArray<NSString *> *warnings;
@property (nonatomic, copy) NSString *stagedFolderName;
@property (nonatomic, copy) NSArray<NSString *> *deployedRelativePaths;
@property (nonatomic, copy, nullable) NSString *mhguDeployedFolderName; // Active name in Documents/data/mods/
@property (nonatomic, copy, nullable) NSString *externalSource;         // e.g. @"in_game" if adopted from game's own mod dir
@property (nonatomic, copy, nullable) NSString *externalFolderName;     // Top-level folder name inside targetRoot for external mods
@property (nonatomic, copy) NSArray<NSString *> *smapiUniqueIds;        // SMAPI manifest UniqueIDs for Stardew mods_control.json sync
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
@property (nonatomic, assign) NSInteger steamAppId;
@property (nonatomic, copy, nullable) NSString *steamGameName;
@property (nonatomic, copy, nullable) NSString *customModSubdir;
@property (nonatomic, assign) NSInteger adapterOverride;     // -1 = auto, else LCMHModAdapterType
@property (nonatomic, assign) NSInteger kpkaVersionOverride; // -1 = auto-probe, 0 = v4.0, 2 = v4.2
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
- (NSInteger)effectiveSteamAppIdForGame:(LCMHGameEntry *)game;
- (nullable NSString *)effectiveSteamGameNameForGame:(LCMHGameEntry *)game;
- (BOOL)effectiveHasSteamWorkshopForGame:(LCMHGameEntry *)game;
- (NSString *)effectiveModSubdirForGame:(LCMHGameEntry *)game;
- (nullable NSURL *)effectiveModTargetURLForGame:(LCMHGameEntry *)game;

// Query installed mods
- (NSArray<LCMHModRecord *> *)modsForGameKey:(NSString *)gameKey;
- (NSUInteger)totalEnabledModCount;

/// Returns the local cached preview image file URL for an installed mod if present on disk.
- (nullable NSURL *)localPreviewImageURLForMod:(LCMHModRecord *)record;

/// Persists downloaded cover image bytes offline into the mod's staged directory and updates mods_library.json.
- (void)savePreviewImageData:(NSData *)imageData
                   remoteURL:(nullable NSString *)remoteURL
                      forMod:(LCMHModRecord *)record
                  completion:(nullable void (^)(NSURL * _Nullable savedFileURL))completion;

/// Imports a .zip, .rar, .7z, extracted folder, .pak, .nro, or cheat .txt into the specified game,
/// automatically running PC->Switch conversion when targeting MHRise!
- (void)importModFromURL:(NSURL *)sourceURL
                intoGame:(LCMHGameEntry *)game
             displayName:(nullable NSString *)displayName
                  author:(nullable NSString *)author
                 version:(nullable NSString *)version
             nexusDomain:(nullable NSString *)nexusDomain
              nexusModId:(NSInteger)nexusModId
         previewImageUrl:(nullable NSString *)previewImageUrl
                progress:(nullable void (^)(NSString *statusText))progress
              completion:(void (^)(LCMHModRecord * _Nullable record, NSError * _Nullable error))completion;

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

/// Rebuilds the unified RE Engine KPKA patch .pak (MHRise Switch 1 or PRAGMATA Switch 2) + merged cheats for the given game.
- (void)rebuildMHRiseDeploymentForGame:(LCMHGameEntry *)game
                            completion:(void (^)(BOOL success, NSString * _Nullable message))completion;

/// Runs an on-device Mod Health Check (RomFS probe, env.txt, last launch log.txt, PAK version/slot, unconverted PC textures).
- (LCMHHealthReport *)runHealthCheckForGame:(LCMHGameEntry *)game;

/// One-tap self-heal: re-probes RomFS/PAK, upgrades any legacy unconverted PC .tex files in staged mods,
/// rebuilds collision-free KPKA patch, and ensures Documents/env.txt overlay mounting.
- (void)repairAndReprobeGame:(LCMHGameEntry *)game
                  completion:(void (^)(BOOL success, NSString * _Nullable summary))completion;

/// Scans the game's live mod directory to adopt mods installed externally (e.g. via Stardew's built-in
/// Nexus Workshop or StS2's built-in Steam Workshop), syncs Stardew mods_control.json enable/disable
/// states, migrates legacy Stardew Documents/Mods -> Documents/mods, and refreshes Documents/.lcmodhub_bridge.json.
- (void)syncExternalModsForGame:(LCMHGameEntry *)game
                     completion:(nullable void (^)(NSUInteger adoptedCount, NSUInteger updatedCount))completion;

@end

/// Ensures Documents/env.txt has DM_ROMFS_OVERLAY pointing to overlaySubdir (e.g. "mods/romfs")
/// while preserving all existing user environment variables and comments.
FOUNDATION_EXPORT BOOL LCMHEnsureDmIOSEnvOverlay(NSURL *documentsURL,
                                                 NSString *overlaySubdir,
                                                 NSError **error);

/// Parses DM_ROMFS_OVERLAY from Documents/env.txt, resolves relative entries against documentsPath,
/// and prepends them (deduplicated) ahead of currentEnvValue (e.g. PRAGMATA's bundled scene-texture overlay).
/// Returns nil if envTxtContent defines no DM_ROMFS_OVERLAY value.
FOUNDATION_EXPORT NSString * _Nullable LCMHMergeDmIOSRomFSOverlayValue(NSString * _Nullable envTxtContent,
                                                                       NSString *documentsPath,
                                                                       NSString * _Nullable currentEnvValue);

NS_ASSUME_NONNULL_END
