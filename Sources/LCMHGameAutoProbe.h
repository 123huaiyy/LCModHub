#import <Foundation/Foundation.h>
#import "LCMHHostBridge.h"

NS_ASSUME_NONNULL_BEGIN

/// Result of automatically probing an installed game's RomFS / romfs.img / PAK / Documents layout.
@interface LCMHGameProbeResult : NSObject
@property (nonatomic, assign) BOOL foundRomFS;
@property (nonatomic, assign) BOOL romFSIsImage;          // YES if DMROMFS1 romfs.img, NO if unpacked directory
@property (nonatomic, copy, nullable) NSString *romFSPath;
@property (nonatomic, assign) BOOL isREEngine;            // YES if re_chunk_000.pak found in RomFS
@property (nonatomic, assign) BOOL isSwitch2;             // YES if Switch 2 (0400... / KPKA v4.2 / natives/NSW2)
@property (nonatomic, assign) uint8_t kpkaMajor;          // e.g. 4
@property (nonatomic, assign) uint8_t kpkaMinor;          // e.g. 0 (MHRise) or 2 (PRAGMATA / Switch 2)
@property (nonatomic, assign) uint16_t kpkaFeature;       // e.g. 0x0 or 0x20
@property (nonatomic, assign) BOOL usesKPKAv42;           // YES if minor >= 2 or (feature & 0x20)
@property (nonatomic, assign) NSInteger officialMaxPatchIndex; // Highest official patch_NNN in RomFS/bundle (0 if none)
@property (nonatomic, assign) NSInteger suggestedPatchIndex;   // Always officialMaxPatchIndex + 1 (collision-free!)
@property (nonatomic, copy, nullable) NSString *runtimeArgsRelPath; // e.g. "natives/NSW2/runtime.args" if present in RomFS
@property (nonatomic, assign) NSInteger runtimeArgsPatchVersion;    // /Environment/Package/PatchVersion:<N> from runtime.args (0 if absent)
@property (nonatomic, assign) uint32_t probedTexVersion;  // Non-zero if an official TEX header was sampled
@property (nonatomic, assign) int32_t probedTexSwizzle;   // e.g. 1 (Switch 1) or 3 (Switch 2), 0 if unknown
@property (nonatomic, assign) uint32_t probedTexMarker;   // e.g. 0x10007 or 0x100C9, 0 if unknown
@property (nonatomic, assign) BOOL hasBundledOverlay;     // YES if <App>/dm/pragmata-textures* etc. exists
@property (nonatomic, assign) BOOL hasSniffedModDir;      // YES if Documents/ mod folder was auto-sniffed
@property (nonatomic, copy, nullable) NSString *sniffedModSubdir;
@property (nonatomic, assign) LCMHModAdapterType sniffedAdapter;
@property (nonatomic, copy) NSString *summaryText;
@end

/// One line item in the on-device Mod Health Check report.
typedef NS_ENUM(NSInteger, LCMHHealthStatus) {
    LCMHHealthStatusOK = 0,
    LCMHHealthStatusWarning = 1,
    LCMHHealthStatusError = 2,
};

@interface LCMHHealthCheckItem : NSObject
@property (nonatomic, assign) LCMHHealthStatus status;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *detail;
@end

@interface LCMHHealthReport : NSObject
@property (nonatomic, strong) LCMHGameProbeResult *probe;
@property (nonatomic, strong) NSArray<LCMHHealthCheckItem *> *items;
@property (nonatomic, assign) NSUInteger warningCount;
@property (nonatomic, assign) NSUInteger errorCount;
@property (nonatomic, assign) BOOL canAutoRepair;
@property (nonatomic, copy) NSString *formattedReportText;
@end

/// Lightweight hot-updatable remote game rule (from profiles.json).
@interface LCMHRemoteGameProfile : NSObject
@property (nonatomic, copy) NSString *match;              // Title ID, bundleId substring, or name keyword (lowercase)
@property (nonatomic, assign) NSInteger adapter;          // LCMHModAdapterType (-1 = unchanged)
@property (nonatomic, copy, nullable) NSString *modSubdir;
@property (nonatomic, copy, nullable) NSString *nexusDomain;
@property (nonatomic, copy, nullable) NSString *nexusGameName;
@property (nonatomic, assign) NSInteger nexusGameId;
@property (nonatomic, assign) NSInteger gameBananaGameId;
@property (nonatomic, copy, nullable) NSString *gameBananaGameName;
@property (nonatomic, assign) NSInteger steamAppId;
@property (nonatomic, copy, nullable) NSString *steamGameName;
@property (nonatomic, assign) NSInteger hasSteamWorkshop; // -1 = unspecified, 0 = no, 1 = yes
@property (nonatomic, copy, nullable) NSString *engineBadge;
@property (nonatomic, assign) NSInteger kpkaVersion;      // -1 = auto, 0 = v4.0, 2 = v4.2
@property (nonatomic, assign) NSInteger minBasePatch;     // 0 = auto
@end

/// Probes a game's installed RomFS (both DMROMFS1 romfs.img and directory romfs/), official KPKA headers,
/// bundled overlays, and Documents/ mod folder conventions in < 5ms without loading large files into RAM.
FOUNDATION_EXPORT LCMHGameProbeResult *LCMHProbeInstalledGame(LCMHGameEntry *game);

/// Low-level helper to inspect a DMROMFS1 romfs.img file directly (used by LCMHProbeInstalledGame and unit tests).
FOUNDATION_EXPORT BOOL LCMHInspectDmRomFSImageAtURL(NSURL *imageURL, LCMHGameProbeResult *result);

/// Reads a small file (up to 8 MB) directly from the game's installed RomFS (romfs.img or unpacked romfs/).
FOUNDATION_EXPORT NSData * _Nullable LCMHReadFileFromGameRomFS(LCMHGameEntry *game, NSString *relativePath);

/// Parses /Environment/Package/PatchVersion:<N> from a UTF-16LE/BE or UTF-8 RE Engine runtime.args payload (0 if absent).
FOUNDATION_EXPORT NSInteger LCMHParseRuntimeArgsPatchVersion(NSData * _Nullable rawData);

/// Losslessly bumps /Environment/Package/PatchVersion:<old> to targetPatchVersion while preserving BOM, encoding & CRLF.
FOUNDATION_EXPORT NSData * _Nullable LCMHPatchRuntimeArgsPatchVersionData(NSData *rawData,
                                                                          NSInteger targetPatchVersion,
                                                                          NSInteger * _Nullable oldVersionOut);

/// Ensures Documents/<targetModSubdir>/natives/<NSW2|NSW>/runtime.args raises PatchVersion >= maxDeployedPatchIndex
/// whenever the stock game's runtime.args caps PatchVersion below the deployed Mod patch slot (e.g. PRAGMATA PatchVersion:3 -> 4).
FOUNDATION_EXPORT BOOL LCMHSyncREEngineRuntimeArgsPatchVersion(LCMHGameEntry *game,
                                                               NSString *targetModSubdir,
                                                               NSInteger maxDeployedPatchIndex,
                                                               BOOL hasActiveModPaks,
                                                               NSString * _Nullable * _Nullable noteOut);

/// Parses a profiles.json payload into validated LCMHRemoteGameProfile entries.
FOUNDATION_EXPORT NSArray<LCMHRemoteGameProfile *> *LCMHParseRemoteProfilesJSONData(NSData *jsonData, NSError **error);

/// Loads cached remote profiles from Documents/LCModHub/remote_profiles.json (empty array if never synced).
FOUNDATION_EXPORT NSArray<LCMHRemoteGameProfile *> *LCMHLoadCachedRemoteProfiles(void);

/// Finds the first matching cached remote profile for a haystack (bundleId + displayName + folder + titleId).
FOUNDATION_EXPORT LCMHRemoteGameProfile * _Nullable LCMHMatchRemoteProfile(NSString *haystackLower,
                                                                           NSArray<LCMHRemoteGameProfile *> *profiles);

/// Downloads and validates the latest profiles.json from GitHub, saving it to local cache.
FOUNDATION_EXPORT void LCMHSyncRemoteProfilesWithCompletion(void (^completion)(BOOL success,
                                                                               NSUInteger profileCount,
                                                                               NSString * _Nullable message));

/// Runs a comprehensive on-device Mod Health Check for a game (RomFS probe, env.txt, last launch log.txt,
/// built KPKA patch version & slot collision, unconverted staged PC textures, and deployed files).
FOUNDATION_EXPORT LCMHHealthReport *LCMHRunGameHealthCheck(LCMHGameEntry *game,
                                                           LCMHModAdapterType effectiveAdapter,
                                                           NSString *effectiveModSubdir,
                                                           NSInteger configuredPatchIndex,
                                                           NSInteger kpkaVersionOverride,
                                                           NSArray<NSString *> * _Nullable managedPakNames,
                                                           NSArray<NSURL *> * _Nullable enabledStagedDirectories);

NS_ASSUME_NONNULL_END
