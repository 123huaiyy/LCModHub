#import "LCMHModManager.h"
#import "LCMHCommon.h"
#import "LCMHZipArchive.h"
#import "LCMHREEngineConverter.h"
#include <sys/stat.h>

static NSString * const kLCMHCheatBlockStart = @"// === LCModHub Managed Cheats Start ===";
static NSString * const kLCMHCheatBlockEnd   = @"// === LCModHub Managed Cheats End ===";

@implementation LCMHModRecord

- (instancetype)init {
    self = [super init];
    if (self) {
        _warnings = @[];
        _deployedRelativePaths = @[];
        _smapiUniqueIds = @[];
        _summary = @"";
    }
    return self;
}

- (NSDictionary *)toDictionary {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[@"modId"] = self.modId ?: @"";
    d[@"gameKey"] = self.gameKey ?: @"";
    d[@"name"] = self.name ?: @"Mod";
    if (self.author) d[@"author"] = self.author;
    if (self.version) d[@"version"] = self.version;
    if (self.nexusDomain) d[@"nexusDomain"] = self.nexusDomain;
    d[@"nexusModId"] = @(self.nexusModId);
    if (self.previewImageUrl) d[@"previewImageUrl"] = self.previewImageUrl;
    if (self.localPreviewImageName) d[@"localPreviewImageName"] = self.localPreviewImageName;
    d[@"enabled"] = @(self.enabled);
    d[@"installedAt"] = @(self.installedAt);
    d[@"sizeBytes"] = @(self.sizeBytes);
    d[@"summary"] = self.summary ?: @"";
    d[@"warnings"] = self.warnings ?: @[];
    d[@"stagedFolderName"] = self.stagedFolderName ?: @"";
    d[@"deployedRelativePaths"] = self.deployedRelativePaths ?: @[];
    if (self.mhguDeployedFolderName) d[@"mhguDeployedFolderName"] = self.mhguDeployedFolderName;
    if (self.externalSource) d[@"externalSource"] = self.externalSource;
    if (self.externalFolderName) d[@"externalFolderName"] = self.externalFolderName;
    if (self.smapiUniqueIds.count > 0) d[@"smapiUniqueIds"] = self.smapiUniqueIds;
    return d;
}

+ (nullable instancetype)fromDictionary:(NSDictionary *)dict {
    if (![dict isKindOfClass:NSDictionary.class]) return nil;
    NSString *modId = [dict[@"modId"] isKindOfClass:NSString.class] ? dict[@"modId"] : nil;
    NSString *gameKey = [dict[@"gameKey"] isKindOfClass:NSString.class] ? dict[@"gameKey"] : nil;
    if (modId.length == 0 || gameKey.length == 0) return nil;

    LCMHModRecord *r = [LCMHModRecord new];
    r.modId = modId;
    r.gameKey = gameKey;
    r.name = [dict[@"name"] isKindOfClass:NSString.class] ? dict[@"name"] : @"Mod";
    r.author = [dict[@"author"] isKindOfClass:NSString.class] ? dict[@"author"] : nil;
    r.version = [dict[@"version"] isKindOfClass:NSString.class] ? dict[@"version"] : nil;
    r.nexusDomain = [dict[@"nexusDomain"] isKindOfClass:NSString.class] ? dict[@"nexusDomain"] : nil;
    r.nexusModId = [dict[@"nexusModId"] integerValue];
    r.previewImageUrl = [dict[@"previewImageUrl"] isKindOfClass:NSString.class] ? dict[@"previewImageUrl"] : nil;
    r.localPreviewImageName = [dict[@"localPreviewImageName"] isKindOfClass:NSString.class] ? dict[@"localPreviewImageName"] : nil;
    r.enabled = [dict[@"enabled"] boolValue];
    r.installedAt = [dict[@"installedAt"] doubleValue];
    r.sizeBytes = [dict[@"sizeBytes"] unsignedLongLongValue];
    r.summary = [dict[@"summary"] isKindOfClass:NSString.class] ? dict[@"summary"] : @"";
    r.warnings = [dict[@"warnings"] isKindOfClass:NSArray.class] ? dict[@"warnings"] : @[];
    r.stagedFolderName = [dict[@"stagedFolderName"] isKindOfClass:NSString.class] ? dict[@"stagedFolderName"] : modId;
    r.deployedRelativePaths = [dict[@"deployedRelativePaths"] isKindOfClass:NSArray.class] ? dict[@"deployedRelativePaths"] : @[];
    r.mhguDeployedFolderName = [dict[@"mhguDeployedFolderName"] isKindOfClass:NSString.class] ? dict[@"mhguDeployedFolderName"] : nil;
    r.externalSource = [dict[@"externalSource"] isKindOfClass:NSString.class] ? dict[@"externalSource"] : nil;
    r.externalFolderName = [dict[@"externalFolderName"] isKindOfClass:NSString.class] ? dict[@"externalFolderName"] : nil;
    r.smapiUniqueIds = [dict[@"smapiUniqueIds"] isKindOfClass:NSArray.class] ? dict[@"smapiUniqueIds"] : @[];
    return r;
}

@end

@implementation LCMHGameOverrideConfig

- (instancetype)init {
    self = [super init];
    if (self) {
        _adapterOverride = -1;
        _kpkaVersionOverride = -1;
    }
    return self;
}

- (NSDictionary *)toDictionary {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    if (self.nexusDomain) d[@"nexusDomain"] = self.nexusDomain;
    if (self.nexusGameName) d[@"nexusGameName"] = self.nexusGameName;
    if (self.nexusGameId > 0) d[@"nexusGameId"] = @(self.nexusGameId);
    if (self.gameBananaGameId > 0) d[@"gameBananaGameId"] = @(self.gameBananaGameId);
    if (self.gameBananaGameName) d[@"gameBananaGameName"] = self.gameBananaGameName;
    if (self.thunderstoreSlug) d[@"thunderstoreSlug"] = self.thunderstoreSlug;
    if (self.thunderstoreName) d[@"thunderstoreName"] = self.thunderstoreName;
    if (self.steamAppId > 0) d[@"steamAppId"] = @(self.steamAppId);
    if (self.steamGameName) d[@"steamGameName"] = self.steamGameName;
    if (self.customModSubdir) d[@"customModSubdir"] = self.customModSubdir;
    d[@"adapterOverride"] = @(self.adapterOverride);
    if (self.kpkaVersionOverride >= 0) d[@"kpkaVersionOverride"] = @(self.kpkaVersionOverride);
    return d;
}

+ (instancetype)fromDictionary:(NSDictionary *)dict {
    LCMHGameOverrideConfig *c = [LCMHGameOverrideConfig new];
    if (![dict isKindOfClass:NSDictionary.class]) return c;
    c.nexusDomain = [dict[@"nexusDomain"] isKindOfClass:NSString.class] ? dict[@"nexusDomain"] : nil;
    c.nexusGameName = [dict[@"nexusGameName"] isKindOfClass:NSString.class] ? dict[@"nexusGameName"] : nil;
    c.nexusGameId = [dict[@"nexusGameId"] integerValue];
    c.gameBananaGameId = [dict[@"gameBananaGameId"] integerValue];
    c.gameBananaGameName = [dict[@"gameBananaGameName"] isKindOfClass:NSString.class] ? dict[@"gameBananaGameName"] : nil;
    c.thunderstoreSlug = [dict[@"thunderstoreSlug"] isKindOfClass:NSString.class] ? dict[@"thunderstoreSlug"] : nil;
    c.thunderstoreName = [dict[@"thunderstoreName"] isKindOfClass:NSString.class] ? dict[@"thunderstoreName"] : nil;
    c.steamAppId = [dict[@"steamAppId"] integerValue];
    c.steamGameName = [dict[@"steamGameName"] isKindOfClass:NSString.class] ? dict[@"steamGameName"] : nil;
    c.customModSubdir = [dict[@"customModSubdir"] isKindOfClass:NSString.class] ? dict[@"customModSubdir"] : nil;
    c.adapterOverride = (dict[@"adapterOverride"] != nil) ? [dict[@"adapterOverride"] integerValue] : -1;
    c.kpkaVersionOverride = (dict[@"kpkaVersionOverride"] != nil) ? [dict[@"kpkaVersionOverride"] integerValue] : -1;
    return c;
}

@end

static void * const kLCMHWorkQueueSpecificKey = (void *)&kLCMHWorkQueueSpecificKey;

@interface LCMHModManager ()
@property (nonatomic, strong) dispatch_queue_t workQueue;
@property (nonatomic, strong) NSMutableArray<LCMHModRecord *> *records;
@property (nonatomic, strong) NSMutableDictionary<NSString *, LCMHGameOverrideConfig *> *gameOverrides;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSArray<NSString *> *> *mhriseManagedPaksByGame;
@end

@implementation LCMHModManager

+ (instancetype)sharedManager {
    static LCMHModManager *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[LCMHModManager alloc] init];
    });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _workQueue = dispatch_queue_create("com.lcmodhub.modmanager", DISPATCH_QUEUE_SERIAL);
        dispatch_queue_set_specific(_workQueue, kLCMHWorkQueueSpecificKey, kLCMHWorkQueueSpecificKey, NULL);
        _records = [NSMutableArray array];
        _gameOverrides = [NSMutableDictionary dictionary];
        _mhriseManagedPaksByGame = [NSMutableDictionary dictionary];
        _downloaderMaxConnections = 6;
        _customPortalBookmarks = @[];
        _floatingButtonNormX = 0.90;
        _floatingButtonNormY = 0.72;
        [self loadFromDisk];
    }
    return self;
}

- (void)performSyncOnWorkQueue:(dispatch_block_t)block {
    if (!block) return;
    if (dispatch_get_specific(kLCMHWorkQueueSpecificKey) == kLCMHWorkQueueSpecificKey) {
        block();
    } else {
        dispatch_sync(self.workQueue, block);
    }
}

- (NSURL *)settingsFileURL {
    return [LCMHSupportDirectoryURL() URLByAppendingPathComponent:@"settings.json"];
}

- (NSURL *)libraryFileURL {
    return [LCMHSupportDirectoryURL() URLByAppendingPathComponent:@"mods_library.json"];
}

- (NSURL *)stagingURLForGameKey:(NSString *)gameKey stagedFolder:(NSString *)folder {
    NSURL *gDir = [LCMHStagingRootURL() URLByAppendingPathComponent:LCMHSanitizeIdentifier(gameKey) isDirectory:YES];
    return [gDir URLByAppendingPathComponent:LCMHSanitizeIdentifier(folder) isDirectory:YES];
}

- (void)loadFromDisk {
    NSDictionary *s = LCMHReadJSONFile([self settingsFileURL]);
    if (s) {
        self.nexusApiKey = [s[@"nexusApiKey"] isKindOfClass:NSString.class] ? s[@"nexusApiKey"] : nil;
        self.mhrisePatchIndex = [s[@"mhrisePatchIndex"] integerValue];
        self.mhriseUseDeflate = [s[@"mhriseUseDeflate"] boolValue];
        if (s[@"downloaderMaxConnections"]) {
            NSInteger conns = [s[@"downloaderMaxConnections"] integerValue];
            self.downloaderMaxConnections = (NSUInteger)MAX(1, MIN(8, conns));
        }
        if ([s[@"customPortalBookmarks"] isKindOfClass:NSArray.class]) {
            NSMutableArray *cleanBms = [NSMutableArray array];
            for (id item in (NSArray *)s[@"customPortalBookmarks"]) {
                if ([item isKindOfClass:NSDictionary.class] &&
                    [item[@"title"] isKindOfClass:NSString.class] &&
                    [item[@"url"] isKindOfClass:NSString.class]) {
                    [cleanBms addObject:@{@"title": item[@"title"], @"url": item[@"url"]}];
                }
            }
            self.customPortalBookmarks = cleanBms;
        }
        self.floatingButtonHidden = [s[@"floatingButtonHidden"] boolValue];
        if (s[@"floatingButtonNormX"]) self.floatingButtonNormX = [s[@"floatingButtonNormX"] doubleValue];
        if (s[@"floatingButtonNormY"]) self.floatingButtonNormY = [s[@"floatingButtonNormY"] doubleValue];
        NSDictionary *ov = [s[@"gameOverrides"] isKindOfClass:NSDictionary.class] ? s[@"gameOverrides"] : nil;
        for (NSString *k in ov) {
            self.gameOverrides[k] = [LCMHGameOverrideConfig fromDictionary:ov[k]];
        }
    }

    NSDictionary *lib = LCMHReadJSONFile([self libraryFileURL]);
    if (lib) {
        NSArray *arr = [lib[@"mods"] isKindOfClass:NSArray.class] ? lib[@"mods"] : nil;
        for (id item in arr) {
            LCMHModRecord *r = [LCMHModRecord fromDictionary:item];
            if (r) [self.records addObject:r];
        }
        NSDictionary *mp = [lib[@"mhriseManagedPaks"] isKindOfClass:NSDictionary.class] ? lib[@"mhriseManagedPaks"] : nil;
        for (NSString *k in mp) {
            if ([mp[k] isKindOfClass:NSArray.class]) {
                self.mhriseManagedPaksByGame[k] = mp[k];
            }
        }
    }
}

- (void)saveSettingsLocked {
    NSMutableDictionary *ovDict = [NSMutableDictionary dictionary];
    for (NSString *k in self.gameOverrides) {
        ovDict[k] = [self.gameOverrides[k] toDictionary];
    }
    NSMutableDictionary *s = [NSMutableDictionary dictionary];
    if (self.nexusApiKey.length > 0) s[@"nexusApiKey"] = self.nexusApiKey;
    s[@"mhrisePatchIndex"] = @(self.mhrisePatchIndex);
    s[@"mhriseUseDeflate"] = @(self.mhriseUseDeflate);
    s[@"downloaderMaxConnections"] = @(MAX((NSUInteger)1, MIN((NSUInteger)8, self.downloaderMaxConnections)));
    s[@"customPortalBookmarks"] = self.customPortalBookmarks ?: @[];
    s[@"floatingButtonHidden"] = @(self.floatingButtonHidden);
    s[@"floatingButtonNormX"] = @(self.floatingButtonNormX);
    s[@"floatingButtonNormY"] = @(self.floatingButtonNormY);
    s[@"gameOverrides"] = ovDict;
    LCMHWriteJSONFile(s, [self settingsFileURL], nil);
}

- (void)saveLibraryLocked {
    NSMutableArray *arr = [NSMutableArray arrayWithCapacity:self.records.count];
    for (LCMHModRecord *r in self.records) {
        [arr addObject:[r toDictionary]];
    }
    NSDictionary *payload = @{
        @"version": @1,
        @"mods": arr,
        @"mhriseManagedPaks": self.mhriseManagedPaksByGame ?: @{}
    };
    LCMHWriteJSONFile(payload, [self libraryFileURL], nil);
}

- (void)saveSettings {
    dispatch_async(self.workQueue, ^{
        [self saveSettingsLocked];
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:LCMHSettingsDidChangeNotification object:nil];
        });
    });
}

#pragma mark - Per-Game Config Resolution

- (LCMHGameOverrideConfig *)overrideConfigForGameKey:(NSString *)gameKey {
    __block LCMHGameOverrideConfig *res = nil;
    [self performSyncOnWorkQueue:^{
        res = self.gameOverrides[gameKey] ?: [LCMHGameOverrideConfig new];
    }];
    return res;
}

- (void)setOverrideConfig:(LCMHGameOverrideConfig *)config forGameKey:(NSString *)gameKey {
    if (!config || gameKey.length == 0) return;
    dispatch_async(self.workQueue, ^{
        self.gameOverrides[gameKey] = config;
        [self saveSettingsLocked];
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:LCMHSettingsDidChangeNotification object:gameKey];
        });
    });
}

- (LCMHModAdapterType)effectiveAdapterForGame:(LCMHGameEntry *)game {
    LCMHGameOverrideConfig *ov = [self overrideConfigForGameKey:game.gameKey];
    if (ov.adapterOverride >= 0 && ov.adapterOverride <= LCMHModAdapterModSubfolder) {
        return (LCMHModAdapterType)ov.adapterOverride;
    }
    return game.defaultAdapter;
}

- (nullable NSString *)effectiveNexusDomainForGame:(LCMHGameEntry *)game {
    LCMHGameOverrideConfig *ov = [self overrideConfigForGameKey:game.gameKey];
    if (ov.nexusDomain.length > 0) return ov.nexusDomain;
    return game.defaultNexusDomain;
}

- (nullable NSString *)effectiveNexusGameNameForGame:(LCMHGameEntry *)game {
    LCMHGameOverrideConfig *ov = [self overrideConfigForGameKey:game.gameKey];
    if (ov.nexusGameName.length > 0) return ov.nexusGameName;
    return game.defaultNexusGameName;
}

- (NSInteger)effectiveNexusGameIdForGame:(LCMHGameEntry *)game {
    LCMHGameOverrideConfig *ov = [self overrideConfigForGameKey:game.gameKey];
    if (ov.nexusGameId > 0) return ov.nexusGameId;
    return game.defaultNexusGameId;
}

- (NSInteger)effectiveGameBananaIdForGame:(LCMHGameEntry *)game {
    LCMHGameOverrideConfig *ov = [self overrideConfigForGameKey:game.gameKey];
    if (ov.gameBananaGameId > 0) return ov.gameBananaGameId;
    return game.defaultGameBananaGameId;
}

- (nullable NSString *)effectiveGameBananaNameForGame:(LCMHGameEntry *)game {
    LCMHGameOverrideConfig *ov = [self overrideConfigForGameKey:game.gameKey];
    if (ov.gameBananaGameName.length > 0) return ov.gameBananaGameName;
    return game.defaultGameBananaGameName;
}

- (nullable NSString *)effectiveThunderstoreSlugForGame:(LCMHGameEntry *)game {
    LCMHGameOverrideConfig *ov = [self overrideConfigForGameKey:game.gameKey];
    if (ov.thunderstoreSlug.length > 0) return ov.thunderstoreSlug;
    return game.defaultThunderstoreSlug;
}

- (nullable NSString *)effectiveThunderstoreNameForGame:(LCMHGameEntry *)game {
    LCMHGameOverrideConfig *ov = [self overrideConfigForGameKey:game.gameKey];
    if (ov.thunderstoreName.length > 0) return ov.thunderstoreName;
    return game.defaultThunderstoreName;
}

- (NSInteger)effectiveSteamAppIdForGame:(LCMHGameEntry *)game {
    LCMHGameOverrideConfig *ov = [self overrideConfigForGameKey:game.gameKey];
    if (ov.steamAppId > 0) return ov.steamAppId;
    return game.defaultSteamAppId;
}

- (nullable NSString *)effectiveSteamGameNameForGame:(LCMHGameEntry *)game {
    LCMHGameOverrideConfig *ov = [self overrideConfigForGameKey:game.gameKey];
    if (ov.steamGameName.length > 0) return ov.steamGameName;
    return game.defaultSteamGameName;
}

- (BOOL)effectiveHasSteamWorkshopForGame:(LCMHGameEntry *)game {
    LCMHGameOverrideConfig *ov = [self overrideConfigForGameKey:game.gameKey];
    if (ov.steamAppId > 0) return YES; // User manually bound a Steam AppID
    return game.defaultHasSteamWorkshop && game.defaultSteamAppId > 0;
}

- (NSString *)effectiveModSubdirForGame:(LCMHGameEntry *)game {
    LCMHGameOverrideConfig *ov = [self overrideConfigForGameKey:game.gameKey];
    if (ov.customModSubdir.length > 0) {
        NSString *norm = LCMHNormalizeSafeRelativePath(ov.customModSubdir);
        if (norm) return norm;
    }
    return game.defaultModSubdir.length > 0 ? game.defaultModSubdir : @"mods";
}

- (nullable NSURL *)effectiveModTargetURLForGame:(LCMHGameEntry *)game {
    if (!game.documentsURL) return nil;
    NSString *sub = [self effectiveModSubdirForGame:game];
    if ([sub isEqualToString:@"."] || sub.length == 0) return game.documentsURL;
    return [game.documentsURL URLByAppendingPathComponent:sub isDirectory:YES];
}

- (NSArray<LCMHModRecord *> *)modsForGameKey:(NSString *)gameKey {
    __block NSArray<LCMHModRecord *> *out = @[];
    [self performSyncOnWorkQueue:^{
        NSMutableArray *m = [NSMutableArray array];
        for (LCMHModRecord *r in self.records) {
            if ([r.gameKey isEqualToString:gameKey]) [m addObject:r];
        }
        out = [m copy];
    }];
    return out;
}

- (NSUInteger)totalEnabledModCount {
    __block NSUInteger c = 0;
    [self performSyncOnWorkQueue:^{
        for (LCMHModRecord *r in self.records) {
            if (r.enabled) c++;
        }
    }];
    return c;
}

#pragma mark - Helpers & Preview Image Detection

static NSURL * _Nullable LCMHFindBestPreviewImageInDirectory(NSURL *dirURL) {
    if (!dirURL) return nil;
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm fileExistsAtPath:dirURL.path]) return nil;

    NSString *rootPath = LCMHCanonicalExistingPath(dirURL);
    NSString *rootPrefix = [rootPath hasSuffix:@"/"] ? rootPath : [rootPath stringByAppendingString:@"/"];
    NSDirectoryEnumerator<NSURL *> *en = [fm enumeratorAtURL:dirURL
                                  includingPropertiesForKeys:@[NSURLIsRegularFileKey, NSURLFileSizeKey]
                                                     options:NSDirectoryEnumerationSkipsHiddenFiles
                                                errorHandler:nil];
    NSURL *bestURL = nil;
    NSInteger bestScore = NSIntegerMin;

    for (NSURL *u in en) {
        NSNumber *isReg = nil;
        [u getResourceValue:&isReg forKey:NSURLIsRegularFileKey error:nil];
        if (!isReg.boolValue) continue;

        NSString *ext = u.pathExtension.lowercaseString;
        if (![@[@"png", @"jpg", @"jpeg", @"webp"] containsObject:ext]) continue;

        NSNumber *szNum = nil;
        [u getResourceValue:&szNum forKey:NSURLFileSizeKey error:nil];
        uint64_t sz = szNum.unsignedLongLongValue;
        if (sz < 256 || sz > 16ULL * 1024ULL * 1024ULL) continue;

        NSString *full = LCMHCanonicalExistingPath(u);
        NSString *rel = [full hasPrefix:rootPrefix] ? [full substringFromIndex:rootPrefix.length] : u.lastPathComponent;
        NSString *relLow = rel.lowercaseString;
        NSString *nameLow = u.lastPathComponent.lowercaseString;

        // Avoid raw internal game engine textures under natives/
        if ([relLow hasPrefix:@"natives/"] || [relLow containsString:@"/natives/"]) continue;

        NSInteger score = 0;
        if ([nameLow containsString:@"preview"] || [nameLow containsString:@"screenshot"] ||
            [nameLow containsString:@"cover"] || [nameLow containsString:@"banner"] ||
            [nameLow containsString:@"thumb"] || [nameLow containsString:@"showcase"] ||
            [relLow containsString:@"about/preview"]) {
            score += 100;
        } else if ([nameLow containsString:@"icon"] || [nameLow containsString:@"logo"]) {
            score += 40;
        }
        NSUInteger depth = [[rel componentsSeparatedByString:@"/"] count];
        if (depth <= 2) score += 20;
        if (sz >= 8192) score += 15;

        if (score > bestScore) {
            bestScore = score;
            bestURL = u;
        }
    }
    return bestURL;
}

- (nullable NSURL *)localPreviewImageURLForMod:(LCMHModRecord *)record {
    if (!record || record.gameKey.length == 0 || record.stagedFolderName.length == 0) return nil;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *staged = [self stagingURLForGameKey:record.gameKey stagedFolder:record.stagedFolderName];

    if (record.localPreviewImageName.length > 0 && LCMHIsSafeRelativePath(record.localPreviewImageName)) {
        NSURL *u = [staged URLByAppendingPathComponent:record.localPreviewImageName];
        if ([fm fileExistsAtPath:u.path]) return u;
    }
    // Check standard cached filenames in staged dir
    for (NSString *cand in @[@"preview.img", @"preview.jpg", @"preview.png", @"preview.webp"]) {
        NSURL *u = [staged URLByAppendingPathComponent:cand];
        if ([fm fileExistsAtPath:u.path]) return u;
    }
    // Fallback for already-installed mods (v1.2.1): scan staged payload/ for bundled preview image
    NSURL *payload = [staged URLByAppendingPathComponent:@"payload" isDirectory:YES];
    return LCMHFindBestPreviewImageInDirectory(payload);
}

- (void)savePreviewImageData:(NSData *)imageData
                   remoteURL:(nullable NSString *)remoteURL
                      forMod:(LCMHModRecord *)record
                  completion:(nullable void (^)(NSURL * _Nullable))completion {
    if (!record || imageData.length == 0) {
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(nil); });
        return;
    }
    dispatch_async(self.workQueue, ^{
        NSURL *staged = [self stagingURLForGameKey:record.gameKey stagedFolder:record.stagedFolderName];
        [NSFileManager.defaultManager createDirectoryAtURL:staged withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *fname = @"preview.img";
        NSURL *dst = [staged URLByAppendingPathComponent:fname];
        BOOL ok = [imageData writeToURL:dst atomically:YES];
        if (ok) {
            record.localPreviewImageName = fname;
            if (remoteURL.length > 0) record.previewImageUrl = remoteURL;
            [self saveLibraryLocked];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(ok ? dst : nil);
        });
    });
}

- (void)cacheRemotePreviewInBackgroundForRecord:(LCMHModRecord *)record {
    NSString *urlStr = record.previewImageUrl;
    if (urlStr.length == 0 || record.localPreviewImageName.length > 0) return;
    NSURL *u = [NSURL URLWithString:urlStr];
    if (!u) return;
    __weak typeof(self) weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithURL:u completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        if (!err && data.length >= 256) {
            [weakSelf savePreviewImageData:data remoteURL:urlStr forMod:record completion:^(NSURL *savedFileURL) {
                if (savedFileURL) {
                    [NSNotificationCenter.defaultCenter postNotificationName:LCMHModsDidChangeNotification object:record.gameKey];
                }
            }];
        }
    }] resume];
}

static uint64_t LCMHDirectoryTotalBytes(NSURL *dirURL) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSDirectoryEnumerator<NSURL *> *en = [fm enumeratorAtURL:dirURL
                                  includingPropertiesForKeys:@[NSURLIsRegularFileKey, NSURLFileSizeKey]
                                                     options:0
                                                errorHandler:nil];
    uint64_t total = 0;
    for (NSURL *u in en) {
        NSNumber *isReg = nil;
        [u getResourceValue:&isReg forKey:NSURLIsRegularFileKey error:nil];
        if (!isReg.boolValue) continue;
        NSNumber *sz = nil;
        [u getResourceValue:&sz forKey:NSURLFileSizeKey error:nil];
        total += sz.unsignedLongLongValue;
    }
    return total;
}

static NSURL *LCMHUnwrapSingleWrapperDirectoryIfNeeded(NSURL *dirURL) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray<NSURL *> *items = [fm contentsOfDirectoryAtURL:dirURL
                                includingPropertiesForKeys:@[NSURLIsDirectoryKey]
                                                   options:NSDirectoryEnumerationSkipsHiddenFiles
                                                     error:nil];
    if (items.count != 1) return dirURL;
    NSURL *only = items.firstObject;
    NSNumber *isDir = nil;
    [only getResourceValue:&isDir forKey:NSURLIsDirectoryKey error:nil];
    if (!isDir.boolValue) return dirURL;

    // Don't unwrap structural directories like natives/, romfs/, exefs/, cheats/, atmosphere/, About/
    NSString *low = only.lastPathComponent.lowercaseString;
    if ([@[@"natives", @"romfs", @"exefs", @"cheats", @"atmosphere", @"contents", @"mods", @"plugins", @"nativenx", @"about"] containsObject:low]) {
        return dirURL;
    }
    return only;
}

static BOOL LCMHDirectoryHasFileCaseInsensitive(NSURL *dirURL, NSString *fileName) {
    NSArray<NSURL *> *items = [NSFileManager.defaultManager contentsOfDirectoryAtURL:dirURL
                                                          includingPropertiesForKeys:@[NSURLIsRegularFileKey]
                                                                             options:0
                                                                               error:nil];
    NSString *want = fileName.lowercaseString;
    for (NSURL *u in items) {
        if ([u.lastPathComponent.lowercaseString isEqualToString:want]) {
            NSNumber *isReg = nil;
            [u getResourceValue:&isReg forKey:NSURLIsRegularFileKey error:nil];
            if (isReg.boolValue) return YES;
        }
    }
    return NO;
}

static BOOL LCMHDirectoryIsCanonicalModRoot(NSURL *dirURL) {
    // 1. Darkest Dungeon (project.xml), Slay the Spire 2 (mod_manifest.json),
    //    Stardew Valley / Brotato (manifest.json), The Binding of Isaac (metadata.xml),
    //    Oxygen Not Included (mod_info.yaml)
    if (LCMHDirectoryHasFileCaseInsensitive(dirURL, @"project.xml") ||
        LCMHDirectoryHasFileCaseInsensitive(dirURL, @"mod_manifest.json") ||
        LCMHDirectoryHasFileCaseInsensitive(dirURL, @"manifest.json") ||
        LCMHDirectoryHasFileCaseInsensitive(dirURL, @"metadata.xml") ||
        LCMHDirectoryHasFileCaseInsensitive(dirURL, @"mod_info.yaml")) {
        return YES;
    }
    // 2. RimWorld (About/About.xml)
    NSArray<NSURL *> *items = [NSFileManager.defaultManager contentsOfDirectoryAtURL:dirURL
                                                          includingPropertiesForKeys:@[NSURLIsDirectoryKey]
                                                                             options:0
                                                                               error:nil];
    for (NSURL *u in items) {
        if ([u.lastPathComponent.lowercaseString isEqualToString:@"about"]) {
            NSNumber *isDir = nil;
            [u getResourceValue:&isDir forKey:NSURLIsDirectoryKey error:nil];
            if (isDir.boolValue && LCMHDirectoryHasFileCaseInsensitive(u, @"About.xml")) {
                return YES;
            }
        }
    }
    return NO;
}

#pragma mark - Manifest / Metadata Parsers (SMAPI / StS2 / RimWorld / DD / Isaac / ONI)

static NSString *LCMHStripJSONC(NSString *raw) {
    if (raw.length == 0) return @"";
    NSString *src = raw;
    if ([src hasPrefix:@"\uFEFF"]) src = [src substringFromIndex:1];

    // 1. Strip // and /* */ comments while respecting quoted strings
    NSMutableString *noComments = [NSMutableString stringWithCapacity:src.length];
    BOOL inStr = NO;
    BOOL esc = NO;
    NSUInteger n = src.length;
    for (NSUInteger i = 0; i < n; ) {
        unichar c = [src characterAtIndex:i];
        if (inStr) {
            [noComments appendFormat:@"%C", c];
            if (esc) esc = NO;
            else if (c == '\\') esc = YES;
            else if (c == '"') inStr = NO;
            i++;
        } else {
            if (c == '"') {
                inStr = YES;
                [noComments appendFormat:@"%C", c];
                i++;
            } else if (c == '/' && i + 1 < n && [src characterAtIndex:i + 1] == '/') {
                i += 2;
                while (i < n && [src characterAtIndex:i] != '\n') i++;
            } else if (c == '/' && i + 1 < n && [src characterAtIndex:i + 1] == '*') {
                i += 2;
                while (i + 1 < n && !([src characterAtIndex:i] == '*' && [src characterAtIndex:i + 1] == '/')) i++;
                i = MIN(n, i + 2);
            } else {
                [noComments appendFormat:@"%C", c];
                i++;
            }
        }
    }

    // 2. Strip trailing commas before } or ] (common in Stardew SMAPI manifest.json)
    NSMutableString *out = [NSMutableString stringWithCapacity:noComments.length];
    inStr = NO;
    esc = NO;
    NSUInteger m = noComments.length;
    for (NSUInteger i = 0; i < m; i++) {
        unichar c = [noComments characterAtIndex:i];
        if (inStr) {
            [out appendFormat:@"%C", c];
            if (esc) esc = NO;
            else if (c == '\\') esc = YES;
            else if (c == '"') inStr = NO;
        } else if (c == '"') {
            inStr = YES;
            [out appendFormat:@"%C", c];
        } else if (c == ',') {
            NSUInteger j = i + 1;
            while (j < m) {
                unichar w = [noComments characterAtIndex:j];
                if (w == ' ' || w == '\t' || w == '\r' || w == '\n') j++;
                else break;
            }
            if (j < m && ([noComments characterAtIndex:j] == '}' || [noComments characterAtIndex:j] == ']')) {
                continue; // Drop trailing comma
            }
            [out appendFormat:@"%C", c];
        } else {
            [out appendFormat:@"%C", c];
        }
    }
    return out;
}

static NSDictionary * _Nullable LCMHParseJSONCFile(NSURL *url) {
    if (!url) return nil;
    NSString *raw = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:nil];
    if (raw.length == 0) return nil;
    NSString *clean = LCMHStripJSONC(raw);
    NSData *data = [clean dataUsingEncoding:NSUTF8StringEncoding];
    if (data.length == 0) return nil;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return [obj isKindOfClass:NSDictionary.class] ? (NSDictionary *)obj : nil;
}

static NSInteger LCMHExtractNexusIdFromUpdateKeys(id updateKeysObj) {
    if (![updateKeysObj isKindOfClass:NSArray.class]) return 0;
    for (id item in (NSArray *)updateKeysObj) {
        if (![item isKindOfClass:NSString.class]) continue;
        NSString *s = [(NSString *)item stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSRange r = [s rangeOfString:@"nexus:" options:NSCaseInsensitiveSearch];
        if (r.location == NSNotFound) continue;
        NSString *tail = [[s substringFromIndex:NSMaxRange(r)] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        NSUInteger end = 0;
        while (end < tail.length) {
            unichar ch = [tail characterAtIndex:end];
            if (ch >= '0' && ch <= '9') end++;
            else break;
        }
        if (end > 0) {
            NSInteger val = [[tail substringToIndex:end] integerValue];
            if (val > 0) return val;
        }
    }
    return 0;
}

static NSString * _Nullable LCMHExtractXMLTagValue(NSString *xml, NSString *tagName) {
    if (xml.length == 0 || tagName.length == 0) return nil;
    NSString *pattern = [NSString stringWithFormat:@"<%@[^>]*>([^<]+)</%@>", tagName, tagName];
    NSRegularExpression *rx = [NSRegularExpression regularExpressionWithPattern:pattern options:NSRegularExpressionCaseInsensitive error:nil];
    NSTextCheckingResult *m = [rx firstMatchInString:xml options:0 range:NSMakeRange(0, xml.length)];
    if (m && m.numberOfRanges > 1) {
        NSString *val = [[xml substringWithRange:[m rangeAtIndex:1]] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (val.length > 0) return val;
    }
    return nil;
}

static NSString * _Nullable LCMHExtractYAMLField(NSString *yaml, NSString *fieldName) {
    if (yaml.length == 0 || fieldName.length == 0) return nil;
    NSString *prefix = [[fieldName lowercaseString] stringByAppendingString:@":"];
    for (NSString *rawLine in [yaml componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *trim = [rawLine stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if ([trim.lowercaseString hasPrefix:prefix]) {
            NSString *val = [[trim substringFromIndex:prefix.length] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            val = [val stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"\"'"]];
            if (val.length > 0) return val;
        }
    }
    return nil;
}

static NSDictionary *LCMHCollectStardewManifestInfoInDirectory(NSURL *dirURL) {
    NSMutableArray<NSString *> *uniqueIds = [NSMutableArray array];
    NSMutableSet<NSString *> *seenIds = [NSMutableSet set];
    __block NSString *firstName = nil;
    __block NSString *firstAuthor = nil;
    __block NSString *firstVersion = nil;
    __block NSInteger firstNexusId = 0;

    if (!dirURL) return @{@"uniqueIds": @[]};
    NSFileManager *fm = NSFileManager.defaultManager;
    NSDirectoryEnumerator<NSURL *> *en = [fm enumeratorAtURL:dirURL
                                  includingPropertiesForKeys:@[NSURLIsDirectoryKey]
                                                     options:NSDirectoryEnumerationSkipsHiddenFiles
                                                errorHandler:nil];
    for (NSURL *u in en) {
        NSString *nameLow = u.lastPathComponent.lowercaseString;
        if ([nameLow isEqualToString:@"__macosx"] || [nameLow isEqualToString:@".svcompat_cache"] || [nameLow isEqualToString:@".svetc2_cache"]) {
            [en skipDescendants];
            continue;
        }
        if (![nameLow isEqualToString:@"manifest.json"]) continue;
        NSDictionary *dict = LCMHParseJSONCFile(u);
        if (!dict) continue;

        NSString *uid = [dict[@"UniqueID"] isKindOfClass:NSString.class] ? dict[@"UniqueID"] : nil;
        if (uid.length > 0 && ![seenIds containsObject:uid.lowercaseString]) {
            [seenIds addObject:uid.lowercaseString];
            [uniqueIds addObject:uid];
        }
        if (!firstName && [dict[@"Name"] isKindOfClass:NSString.class]) {
            firstName = dict[@"Name"];
        }
        if (!firstAuthor && [dict[@"Author"] isKindOfClass:NSString.class]) {
            firstAuthor = dict[@"Author"];
        }
        if (!firstVersion && [dict[@"Version"] isKindOfClass:NSString.class]) {
            firstVersion = dict[@"Version"];
        }
        if (firstNexusId == 0) {
            firstNexusId = LCMHExtractNexusIdFromUpdateKeys(dict[@"UpdateKeys"]);
        }
    }
    NSMutableDictionary *res = [NSMutableDictionary dictionary];
    res[@"uniqueIds"] = [uniqueIds copy];
    if (firstName.length > 0) res[@"name"] = firstName;
    if (firstAuthor.length > 0) res[@"author"] = firstAuthor;
    if (firstVersion.length > 0) res[@"version"] = firstVersion;
    if (firstNexusId > 0) res[@"nexusModId"] = @(firstNexusId);
    return res;
}

static NSArray<NSURL *> *LCMHFindPerModRootsInDirectory(NSURL *extractedDir) {
    NSFileManager *fm = NSFileManager.defaultManager;
    if (LCMHDirectoryIsCanonicalModRoot(extractedDir)) {
        return @[extractedDir];
    }

    NSMutableArray<NSURL *> *candidates = [NSMutableArray array];
    NSDirectoryEnumerator<NSURL *> *en = [fm enumeratorAtURL:extractedDir
                                  includingPropertiesForKeys:@[NSURLIsDirectoryKey]
                                                     options:NSDirectoryEnumerationSkipsHiddenFiles
                                                errorHandler:nil];
    for (NSURL *u in en) {
        NSNumber *isDir = nil;
        [u getResourceValue:&isDir forKey:NSURLIsDirectoryKey error:nil];
        if (!isDir.boolValue) continue;
        NSString *nameLow = u.lastPathComponent.lowercaseString;
        if ([nameLow isEqualToString:@"__macosx"]) {
            [en skipDescendants];
            continue;
        }
        if (LCMHDirectoryIsCanonicalModRoot(u)) {
            [candidates addObject:u];
            [en skipDescendants]; // Don't recurse inside an already-matched mod root
        }
    }
    return candidates;
}

static NSURL * _Nullable LCMHFindSwitchRomFSRoot(NSURL *extractedDir) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *basePath = LCMHCanonicalExistingPath(extractedDir);
    NSString *basePrefix = [basePath hasSuffix:@"/"] ? basePath : [basePath stringByAppendingString:@"/"];

    NSDirectoryEnumerator<NSURL *> *en = [fm enumeratorAtURL:extractedDir
                                  includingPropertiesForKeys:@[NSURLIsDirectoryKey]
                                                     options:NSDirectoryEnumerationSkipsHiddenFiles
                                                errorHandler:nil];
    NSURL *bestRomfs = nil;
    NSUInteger bestDepth = NSUIntegerMax;
    for (NSURL *u in en) {
        NSNumber *isDir = nil;
        [u getResourceValue:&isDir forKey:NSURLIsDirectoryKey error:nil];
        if (!isDir.boolValue) continue;
        NSString *nameLow = u.lastPathComponent.lowercaseString;
        if ([nameLow isEqualToString:@"__macosx"]) {
            [en skipDescendants];
            continue;
        }
        if ([nameLow isEqualToString:@"romfs"]) {
            NSString *full = LCMHCanonicalExistingPath(u);
            NSString *rel = [full hasPrefix:basePrefix] ? [full substringFromIndex:basePrefix.length] : u.lastPathComponent;
            NSUInteger depth = [[rel componentsSeparatedByString:@"/"] count];
            if (depth <= 5 && depth < bestDepth) {
                NSArray *children = [fm contentsOfDirectoryAtURL:u includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
                if (children.count > 0) {
                    bestDepth = depth;
                    bestRomfs = u;
                }
            }
            [en skipDescendants];
        }
    }
    return bestRomfs;
}

static void LCMHPruneEmptyDirectoriesUpTo(NSURL *dirURL, NSURL *stopRootURL) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *stopCanon = LCMHCanonicalExistingPath(stopRootURL);
    NSURL *cur = dirURL;
    for (NSUInteger guard = 0; guard < 16; guard++) {
        if (!cur) break;
        NSString *curCanon = LCMHCanonicalExistingPath(cur);
        if (curCanon.length == 0 || [curCanon isEqualToString:stopCanon]) break;
        if (![curCanon hasPrefix:[stopCanon stringByAppendingString:@"/"]]) break;
        NSArray *contents = [fm contentsOfDirectoryAtURL:cur includingPropertiesForKeys:nil options:0 error:nil];
        if (contents.count > 0) break;
        if (![fm removeItemAtURL:cur error:nil]) break;
        cur = cur.URLByDeletingLastPathComponent;
    }
}

BOOL LCMHEnsureDmIOSEnvOverlay(NSURL *documentsURL, NSString *overlaySubdir, NSError **error) {
    if (!documentsURL || overlaySubdir.length == 0) return NO;
    NSString *cleanSubdir = LCMHNormalizeSafeRelativePath(overlaySubdir);
    if (cleanSubdir.length == 0) return NO;

    NSFileManager *fm = NSFileManager.defaultManager;
    [fm createDirectoryAtURL:documentsURL withIntermediateDirectories:YES attributes:nil error:nil];
    NSURL *envURL = [documentsURL URLByAppendingPathComponent:@"env.txt"];

    NSString *existing = @"";
    if ([fm fileExistsAtPath:envURL.path]) {
        existing = [NSString stringWithContentsOfURL:envURL encoding:NSUTF8StringEncoding error:nil] ?: @"";
    }

    NSString *normalized = [existing stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
    NSArray<NSString *> *rawLines = normalized.length > 0 ? [normalized componentsSeparatedByString:@"\n"] : @[];
    NSMutableArray<NSString *> *outLines = [NSMutableArray arrayWithCapacity:rawLines.count + 2];

    BOOL foundKey = NO;
    BOOL changed = NO;

    for (NSUInteger i = 0; i < rawLines.count; i++) {
        NSString *line = rawLines[i];
        // Avoid trailing empty element duplication
        if (i == rawLines.count - 1 && line.length == 0) continue;

        NSString *trim = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (![trim hasPrefix:@"#"]) {
            NSRange eq = [trim rangeOfString:@"="];
            if (eq.location != NSNotFound) {
                NSString *key = [[trim substringToIndex:eq.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                if ([key isEqualToString:@"DM_ROMFS_OVERLAY"]) {
                    foundKey = YES;
                    NSString *val = [[trim substringFromIndex:eq.location + 1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                    NSArray<NSString *> *parts = val.length > 0 ? [val componentsSeparatedByString:@":"] : @[];
                    BOOL alreadyPresent = NO;
                    for (NSString *p in parts) {
                        NSString *np = LCMHNormalizeSafeRelativePath(p) ?: p;
                        if ([np isEqualToString:cleanSubdir]) {
                            alreadyPresent = YES;
                            break;
                        }
                    }
                    if (alreadyPresent) {
                        [outLines addObject:line];
                    } else {
                        NSString *newVal = val.length > 0 ? [NSString stringWithFormat:@"%@:%@", cleanSubdir, val] : cleanSubdir;
                        [outLines addObject:[NSString stringWithFormat:@"DM_ROMFS_OVERLAY=%@", newVal]];
                        changed = YES;
                    }
                    continue;
                }
            }
        }
        [outLines addObject:line];
    }

    if (!foundKey) {
        [outLines addObject:[NSString stringWithFormat:@"DM_ROMFS_OVERLAY=%@", cleanSubdir]];
        changed = YES;
    }

    if (!changed && [fm fileExistsAtPath:envURL.path]) {
        return YES;
    }

    NSString *finalText = [[outLines componentsJoinedByString:@"\n"] stringByAppendingString:@"\n"];
    return [finalText writeToURL:envURL atomically:YES encoding:NSUTF8StringEncoding error:error];
}

NSString * _Nullable LCMHMergeDmIOSRomFSOverlayValue(NSString * _Nullable envTxtContent,
                                                     NSString *documentsPath,
                                                     NSString * _Nullable currentEnvValue) {
    if (envTxtContent.length == 0) return nil;
    NSString *normalized = [envTxtContent stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
    NSString *envOverlayVal = nil;
    for (NSString *rawLine in [normalized componentsSeparatedByString:@"\n"]) {
        NSString *trim = [rawLine stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (trim.length == 0 || [trim hasPrefix:@"#"]) continue;
        NSRange eq = [trim rangeOfString:@"="];
        if (eq.location == NSNotFound || eq.location == 0) continue;
        NSString *k = [[trim substringToIndex:eq.location] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if ([k isEqualToString:@"DM_ROMFS_OVERLAY"]) {
            envOverlayVal = [[trim substringFromIndex:eq.location + 1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            break;
        }
    }
    if (envOverlayVal.length == 0) return nil;

    NSString *cleanDocs = documentsPath ?: @"";
    while (cleanDocs.length > 1 && [cleanDocs hasSuffix:@"/"]) {
        cleanDocs = [cleanDocs substringToIndex:cleanDocs.length - 1];
    }

    NSMutableArray<NSString *> *merged = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];

    void (^addParts)(NSString *, BOOL) = ^(NSString *rawList, BOOL resolveRel) {
        if (rawList.length == 0) return;
        for (NSString *rawPart in [rawList componentsSeparatedByString:@":"]) {
            NSString *part = [rawPart stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if (part.length == 0) continue;
            NSString *resolved = part;
            if (resolveRel && ![part hasPrefix:@"/"] && cleanDocs.length > 0) {
                NSString *normRel = LCMHNormalizeSafeRelativePath(part);
                if (normRel.length > 0) {
                    resolved = [cleanDocs stringByAppendingPathComponent:normRel];
                }
            }
            while (resolved.length > 1 && [resolved hasSuffix:@"/"]) {
                resolved = [resolved substringToIndex:resolved.length - 1];
            }
            if (resolved.length > 0 && ![seen containsObject:resolved]) {
                [seen addObject:resolved];
                [merged addObject:resolved];
            }
        }
    };

    // User's Documents/env.txt overlay roots ALWAYS take highest priority (prepended first)
    addParts(envOverlayVal, YES);
    // Preserve any launcher-configured overlay roots (e.g. PRAGMATA's bundled pragmata-textures) after user mods
    addParts(currentEnvValue ?: @"", NO);

    return merged.count > 0 ? [merged componentsJoinedByString:@":"] : nil;
}

static NSError *LCMHModError(NSInteger code, NSString *msg) {
    return [NSError errorWithDomain:@"com.lcmodhub.manager" code:code userInfo:@{NSLocalizedDescriptionKey: msg ?: @"Mod 操作失败"}];
}

static void LCMHMergeManagedCheatsIntoFile(NSURL *cheatFileURL, NSArray<NSString *> *managedSections) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *existing = @"";
    if ([fm fileExistsAtPath:cheatFileURL.path]) {
        existing = [NSString stringWithContentsOfURL:cheatFileURL encoding:NSUTF8StringEncoding error:nil] ?: @"";
    }

    // Strip previous LCModHub managed block while preserving all user-authored cheats!
    NSRange startR = [existing rangeOfString:kLCMHCheatBlockStart];
    NSRange endR = [existing rangeOfString:kLCMHCheatBlockEnd];
    NSString *userPart = existing;
    if (startR.location != NSNotFound && endR.location != NSNotFound && endR.location >= startR.location) {
        NSString *before = [existing substringToIndex:startR.location];
        NSString *after = [existing substringFromIndex:NSMaxRange(endR)];
        userPart = [[before stringByAppendingString:after] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    } else {
        userPart = [existing stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    }

    if (managedSections.count == 0) {
        if (userPart.length > 0) {
            [[userPart stringByAppendingString:@"\n"] writeToURL:cheatFileURL atomically:YES encoding:NSUTF8StringEncoding error:nil];
        } else {
            [fm removeItemAtURL:cheatFileURL error:nil];
        }
        return;
    }

    [fm createDirectoryAtURL:cheatFileURL.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    NSMutableString *out = [NSMutableString string];
    if (userPart.length > 0) {
        [out appendString:userPart];
        [out appendString:@"\n\n"];
    }
    [out appendString:kLCMHCheatBlockStart];
    [out appendString:@"\n"];
    for (NSString *sec in managedSections) {
        [out appendString:[sec stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]];
        [out appendString:@"\n\n"];
    }
    [out appendString:kLCMHCheatBlockEnd];
    [out appendString:@"\n"];
    [out writeToURL:cheatFileURL atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

#pragma mark - Engine-Specific Deployment (Always runs on self.workQueue)

- (BOOL)deployREEngineLockedForGame:(LCMHGameEntry *)game
                          isSwitch2:(BOOL)isSwitch2
                         messageOut:(NSString * _Nullable *)msgOut
                              error:(NSError **)error {
    if (!game.documentsURL) {
        if (error) *error = LCMHModError(10, @"未找到游戏数据目录，请先启动一次游戏生成容器。");
        return NO;
    }

    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *targetSubdir = [self effectiveModSubdirForGame:game];
    if (targetSubdir.length == 0 || [targetSubdir isEqualToString:@"."]) {
        targetSubdir = isSwitch2 ? @"mods/romfs" : @"mods";
    }
    NSURL *modsDir = [game.documentsURL URLByAppendingPathComponent:targetSubdir isDirectory:YES];
    [fm createDirectoryAtURL:modsDir withIntermediateDirectories:YES attributes:nil error:nil];

    // Remove previously LCModHub-managed .pak files (check current subdir and legacy mods/)
    NSArray<NSString *> *oldManaged = self.mhriseManagedPaksByGame[game.gameKey] ?: @[];
    NSURL *legacyModsDir = [game.documentsURL URLByAppendingPathComponent:@"mods" isDirectory:YES];
    for (NSString *pakName in oldManaged) {
        if (LCMHIsSafeRelativePath(pakName)) {
            [fm removeItemAtURL:[modsDir URLByAppendingPathComponent:pakName] error:nil];
            [fm removeItemAtURL:[legacyModsDir URLByAppendingPathComponent:pakName] error:nil];
        }
    }

    NSMutableArray<NSURL *> *enabledPakRoots = [NSMutableArray array];
    NSMutableArray<NSURL *> *enabledDirectPaks = [NSMutableArray array];
    NSMutableArray<NSString *> *cheatContents = [NSMutableArray array];

    for (LCMHModRecord *r in self.records) {
        if (![r.gameKey isEqualToString:game.gameKey] || !r.enabled) continue;
        NSURL *staged = [self stagingURLForGameKey:game.gameKey stagedFolder:r.stagedFolderName];
        NSURL *pakRoot = [staged URLByAppendingPathComponent:@"pak_root" isDirectory:YES];
        if ([fm fileExistsAtPath:pakRoot.path]) {
            [enabledPakRoots addObject:pakRoot];
        }
        NSURL *directDir = [staged URLByAppendingPathComponent:@"direct_paks" isDirectory:YES];
        NSArray<NSURL *> *paks = [fm contentsOfDirectoryAtURL:directDir includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
        for (NSURL *p in paks) {
            if ([p.pathExtension.lowercaseString isEqualToString:@"pak"]) {
                [enabledDirectPaks addObject:p];
            }
        }
        NSURL *cheatsDir = [staged URLByAppendingPathComponent:@"cheats" isDirectory:YES];
        NSArray<NSURL *> *cfiles = [fm contentsOfDirectoryAtURL:cheatsDir includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
        for (NSURL *cf in cfiles) {
            NSString *txt = [NSString stringWithContentsOfURL:cf encoding:NSUTF8StringEncoding error:nil];
            if (txt.length > 0) [cheatContents addObject:txt];
        }
    }

    // Auto-probe the game's installed RomFS/romfs.img & bundled overlays so patch slots and KPKA version
    // never collide even across future Capcom game updates or brand-new Switch 2 RE Engine titles!
    LCMHGameProbeResult *probe = LCMHProbeInstalledGame(game);
    LCMHGameOverrideConfig *ov = self.gameOverrides[game.gameKey];
    NSInteger kpkaOv = ov ? ov.kpkaVersionOverride : -1;
    BOOL useV42 = (kpkaOv == 2) ? YES : (kpkaOv == 0) ? NO : (probe.isREEngine ? probe.usesKPKAv42 : isSwitch2);

    NSSet<NSString *> *oldSet = [NSSet setWithArray:oldManaged];
    NSInteger minBasePatch = isSwitch2 ? 3 : 1;
    if (probe.isREEngine && probe.officialMaxPatchIndex > 0) {
        minBasePatch = probe.officialMaxPatchIndex;
    }
    NSInteger basePatch = (self.mhrisePatchIndex >= 2 && self.mhrisePatchIndex <= 99)
        ? self.mhrisePatchIndex
        : LCMHDetectSuggestedREEnginePatchIndex(game.documentsURL, oldSet, minBasePatch);

    NSMutableArray<NSString *> *newManaged = [NSMutableArray array];
    NSInteger nextPatch = basePatch;
    NSUInteger mergedFileCount = 0;

    if (enabledPakRoots.count > 0) {
        NSString *mergedName = [NSString stringWithFormat:@"re_chunk_000.pak.patch_%03ld.pak", (long)nextPatch];
        NSURL *mergedURL = [modsDir URLByAppendingPathComponent:mergedName];
        NSError *packErr = nil;
        if (!LCMHBuildMergedKPKAPakFromRootsEx(enabledPakRoots, mergedURL, self.mhriseUseDeflate, useV42, &mergedFileCount, &packErr)) {
            if (error) *error = packErr ?: LCMHModError(11, @"打包 RE Engine KPKA 补丁失败");
            return NO;
        }
        if (mergedFileCount > 0) {
            [newManaged addObject:mergedName];
            nextPatch++;
        }
    }

    for (NSURL *directPak in enabledDirectPaks) {
        NSString *slotName = [NSString stringWithFormat:@"re_chunk_000.pak.patch_%03ld.pak", (long)nextPatch];
        NSURL *dest = [modsDir URLByAppendingPathComponent:slotName];
        [fm removeItemAtURL:dest error:nil];
        NSError *cpErr = nil;
        if (![fm copyItemAtURL:directPak toURL:dest error:&cpErr]) {
            if (error) *error = cpErr ?: LCMHModError(12, @"部署独立 PAK 失败");
            return NO;
        }
        [newManaged addObject:slotName];
        nextPatch++;
    }

    // Switch 2 (PRAGMATA / DmIOS) requires DM_ROMFS_OVERLAY in Documents/env.txt to mount the overlay directory!
    BOOL wroteEnvOverlay = NO;
    if (isSwitch2 && newManaged.count > 0) {
        wroteEnvOverlay = LCMHEnsureDmIOSEnvOverlay(game.documentsURL, targetSubdir, nil);
    }

    // CRITICAL (verified from PRAGMATA main binary 0x159004c..0x1590430):
    // RE Engine games cap patch_NNN.pak loading at /Environment/Package/PatchVersion:<N> in natives/<plat>/runtime.args!
    // Automatically overlay runtime.args with PatchVersion=<highestDeployedPatch> whenever our Mod patch exceeds stock PatchVersion!
    NSInteger highestDeployedPatch = (newManaged.count > 0) ? (nextPatch - 1) : 0;
    NSString *runtimeArgsNote = nil;
    LCMHSyncREEngineRuntimeArgsPatchVersion(game, targetSubdir, highestDeployedPatch, newManaged.count > 0, &runtimeArgsNote);

    // Merge Switch Atmosphere cheats for MHRise 16.0.2 (Build ID D2FD97779381FB9A)
    if (!isSwitch2) {
        NSURL *cheatURL = [game.documentsURL URLByAppendingPathComponent:@"cheats/D2FD97779381FB9A.txt"];
        LCMHMergeManagedCheatsIntoFile(cheatURL, cheatContents);
    } else if (cheatContents.count > 0) {
        NSString *tid = game.switchTitleId.length ? game.switchTitleId : @"PRAGMATA";
        NSURL *cheatURL = [game.documentsURL URLByAppendingPathComponent:[NSString stringWithFormat:@"cheats/%@.txt", tid]];
        LCMHMergeManagedCheatsIntoFile(cheatURL, cheatContents);
    }

    self.mhriseManagedPaksByGame[game.gameKey] = [newManaged copy];
    [self saveLibraryLocked];

    if (msgOut) {
        if (newManaged.count > 0) {
            if (isSwitch2) {
                *msgOut = [NSString stringWithFormat:@"已生成 %@/%@（%lu 个资产%@%@）",
                           targetSubdir, newManaged.firstObject, (unsigned long)mergedFileCount,
                           wroteEnvOverlay ? @" · 已配置 env.txt 挂载" : @"",
                           runtimeArgsNote.length ? [NSString stringWithFormat:@" · %@", runtimeArgsNote] : @""];
            } else {
                *msgOut = [NSString stringWithFormat:@"已生成 %@（含 %lu 个资产文件，共 %lu 个补丁包%@）",
                           newManaged.firstObject, (unsigned long)mergedFileCount, (unsigned long)newManaged.count,
                           runtimeArgsNote.length ? [NSString stringWithFormat:@" · %@", runtimeArgsNote] : @""];
            }
        } else if (cheatContents.count > 0) {
            *msgOut = [NSString stringWithFormat:@"已更新 %lu 组金手指到 Documents/cheats/", (unsigned long)cheatContents.count];
        } else {
            *msgOut = isSwitch2 ? @"已清理所有 Switch 2 托管补丁包" : @"已清理所有 MHRise 托管补丁包";
        }
    }
    LCMHLog(@"RE Engine deploy (NSW2=%d) done for %@: %@", isSwitch2 ? 1 : 0, game.displayName, msgOut ? *msgOut : @"ok");
    return YES;
}

- (BOOL)deployMHRiseLockedForGame:(LCMHGameEntry *)game messageOut:(NSString * _Nullable *)msgOut error:(NSError **)error {
    BOOL isSwitch2 = ([self effectiveAdapterForGame:game] == LCMHModAdapterREEngineNSW2);
    return [self deployREEngineLockedForGame:game isSwitch2:isSwitch2 messageOut:msgOut error:error];
}

- (BOOL)deployMHGURecordLocked:(LCMHModRecord *)record
                       enabled:(BOOL)enabled
                       forGame:(LCMHGameEntry *)game
                         error:(NSError **)error {
    if (!game.documentsURL) {
        if (error) *error = LCMHModError(20, @"未找到 MHGU 数据容器，请先启动一次游戏。");
        return NO;
    }
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *modsDir = [game.documentsURL URLByAppendingPathComponent:@"data/mods" isDirectory:YES];
    NSURL *pluginsDir = [game.documentsURL URLByAppendingPathComponent:@"data/romfs/nativeNX/plugins" isDirectory:YES];
    NSURL *cheatsDir = [game.documentsURL URLByAppendingPathComponent:@"data/cheats" isDirectory:YES];
    [fm createDirectoryAtURL:modsDir withIntermediateDirectories:YES attributes:nil error:nil];

    NSURL *staged = [self stagingURLForGameKey:game.gameKey stagedFolder:record.stagedFolderName];
    NSString *baseName = record.mhguDeployedFolderName.length > 0 ? record.mhguDeployedFolderName : LCMHSanitizeIdentifier(record.name);
    if ([baseName hasPrefix:@"_"]) baseName = [baseName substringFromIndex:1];
    if (baseName.length == 0) baseName = record.modId;
    record.mhguDeployedFolderName = baseName;

    NSURL *activeURL = [modsDir URLByAppendingPathComponent:baseName isDirectory:YES];
    NSURL *disabledURL = [modsDir URLByAppendingPathComponent:[@"_" stringByAppendingString:baseName] isDirectory:YES];

    // Check if this mod is a Forge .nro plugin or cheat .txt or RomFS mod folder
    NSURL *nroDir = [staged URLByAppendingPathComponent:@"plugins" isDirectory:YES];
    NSURL *modPayloadDir = [staged URLByAppendingPathComponent:@"payload" isDirectory:YES];
    NSURL *cheatStagedDir = [staged URLByAppendingPathComponent:@"cheats" isDirectory:YES];

    // 1. Handle RomFS mod folder via MHGURecomp's native '_' prefix disable convention!
    if ([fm fileExistsAtPath:modPayloadDir.path] || [fm fileExistsAtPath:activeURL.path] || [fm fileExistsAtPath:disabledURL.path]) {
        if (enabled) {
            if ([fm fileExistsAtPath:disabledURL.path] && ![fm fileExistsAtPath:activeURL.path]) {
                [fm moveItemAtURL:disabledURL toURL:activeURL error:nil];
            } else if (![fm fileExistsAtPath:activeURL.path] && [fm fileExistsAtPath:modPayloadDir.path]) {
                if (![fm copyItemAtURL:modPayloadDir toURL:activeURL error:error]) return NO;
            }
        } else {
            if ([fm fileExistsAtPath:activeURL.path]) {
                [fm removeItemAtURL:disabledURL error:nil];
                [fm moveItemAtURL:activeURL toURL:disabledURL error:nil];
            }
        }
    }

    // 2. Handle Forge .nro plugins
    if ([fm fileExistsAtPath:nroDir.path]) {
        [fm createDirectoryAtURL:pluginsDir withIntermediateDirectories:YES attributes:nil error:nil];
        NSArray<NSURL *> *nros = [fm contentsOfDirectoryAtURL:nroDir includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
        for (NSURL *n in nros) {
            NSURL *dst = [pluginsDir URLByAppendingPathComponent:n.lastPathComponent];
            [fm removeItemAtURL:dst error:nil];
            if (enabled) {
                [fm copyItemAtURL:n toURL:dst error:nil];
            }
        }
    }

    // 3. Handle MHGU cheats
    if ([fm fileExistsAtPath:cheatStagedDir.path]) {
        [fm createDirectoryAtURL:cheatsDir withIntermediateDirectories:YES attributes:nil error:nil];
        NSArray<NSURL *> *cfs = [fm contentsOfDirectoryAtURL:cheatStagedDir includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
        for (NSURL *c in cfs) {
            NSURL *dst = [cheatsDir URLByAppendingPathComponent:c.lastPathComponent];
            [fm removeItemAtURL:dst error:nil];
            if (enabled) {
                [fm copyItemAtURL:c toURL:dst error:nil];
            }
        }
    }

    return YES;
}

- (BOOL)deployGenericRecordLocked:(LCMHModRecord *)record
                          enabled:(BOOL)enabled
                          forGame:(LCMHGameEntry *)game
                            error:(NSError **)error {
    NSURL *targetRoot = [self effectiveModTargetURLForGame:game];
    if (!targetRoot) {
        if (error) *error = LCMHModError(30, @"未找到游戏数据目录，请先启动一次游戏以初始化容器。");
        return NO;
    }

    NSFileManager *fm = NSFileManager.defaultManager;
    [fm createDirectoryAtURL:targetRoot withIntermediateDirectories:YES attributes:nil error:nil];

    // Remove previously deployed files of this mod and prune any now-empty mod subfolders
    for (NSString *rel in record.deployedRelativePaths) {
        if (!LCMHIsSafeRelativePath(rel)) continue;
        NSURL *u = [targetRoot URLByAppendingPathComponent:rel];
        [fm removeItemAtURL:u error:nil];
        LCMHPruneEmptyDirectoriesUpTo(u.URLByDeletingLastPathComponent, targetRoot);
    }

    if (!enabled) {
        record.deployedRelativePaths = @[];
        return YES;
    }

    // For DmIOS Switch Overlay games, automatically ensure Documents/env.txt has DM_ROMFS_OVERLAY=<subdir>
    if ([self effectiveAdapterForGame:game] == LCMHModAdapterSwitchOverlay && game.documentsURL) {
        LCMHEnsureDmIOSEnvOverlay(game.documentsURL, [self effectiveModSubdirForGame:game], nil);
    }

    NSURL *stagedPayload = [[self stagingURLForGameKey:game.gameKey stagedFolder:record.stagedFolderName]
                            URLByAppendingPathComponent:@"payload" isDirectory:YES];
    if (![fm fileExistsAtPath:stagedPayload.path]) {
        if (error) *error = LCMHModError(31, @"Mod 缓存目录缺失，请重新导入");
        return NO;
    }

    NSString *srcRoot = LCMHCanonicalExistingPath(stagedPayload);
    NSString *srcPrefix = [srcRoot hasSuffix:@"/"] ? srcRoot : [srcRoot stringByAppendingString:@"/"];
    NSMutableArray<NSString *> *deployed = [NSMutableArray array];

    NSDirectoryEnumerator<NSURL *> *en = [fm enumeratorAtURL:stagedPayload
                                  includingPropertiesForKeys:@[NSURLIsRegularFileKey]
                                                     options:NSDirectoryEnumerationSkipsHiddenFiles
                                                errorHandler:nil];
    for (NSURL *fileURL in en) {
        NSNumber *isReg = nil;
        [fileURL getResourceValue:&isReg forKey:NSURLIsRegularFileKey error:nil];
        if (!isReg.boolValue) continue;
        NSString *full = LCMHCanonicalExistingPath(fileURL);
        if (![full hasPrefix:srcPrefix]) continue;
        NSString *rel = LCMHNormalizeSafeRelativePath([full substringFromIndex:srcPrefix.length]);
        if (!rel) continue;

        NSURL *dst = [targetRoot URLByAppendingPathComponent:rel];
        [fm createDirectoryAtURL:dst.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
        [fm removeItemAtURL:dst error:nil];
        NSError *cpErr = nil;
        if (![fm copyItemAtURL:fileURL toURL:dst error:&cpErr]) {
            if (error) *error = cpErr ?: LCMHModError(32, @"复制 Mod 文件失败");
            return NO;
        }
        [deployed addObject:rel];
    }

    record.deployedRelativePaths = [deployed copy];
    return YES;
}

#pragma mark - Bidirectional Game Bridge & External Mod Sync (Stardew / StS2 / RimWorld / DD / All Games)

- (BOOL)isStardewGame:(LCMHGameEntry *)game {
    if (!game) return NO;
    NSString *dom = ([self effectiveNexusDomainForGame:game] ?: @"").lowercaseString;
    if ([dom isEqualToString:@"stardewvalley"]) return YES;
    NSString *bid = (game.bundleId ?: @"").lowercaseString;
    NSString *disp = (game.displayName ?: @"").lowercaseString;
    return [bid containsString:@"stardew"] || [disp containsString:@"stardew"] || [disp containsString:@"星露谷"];
}

- (NSArray<NSString *> *)deployedTopLevelFoldersForRecord:(LCMHModRecord *)record {
    NSMutableArray<NSString *> *folders = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    if (record.externalFolderName.length > 0 && ![seen containsObject:record.externalFolderName.lowercaseString]) {
        [seen addObject:record.externalFolderName.lowercaseString];
        [folders addObject:record.externalFolderName];
    }
    if (record.mhguDeployedFolderName.length > 0 && ![seen containsObject:record.mhguDeployedFolderName.lowercaseString]) {
        [seen addObject:record.mhguDeployedFolderName.lowercaseString];
        [folders addObject:record.mhguDeployedFolderName];
    }
    for (NSString *rel in record.deployedRelativePaths) {
        NSString *first = rel.pathComponents.firstObject;
        if (first.length > 0 && ![first isEqualToString:@"/"] && ![seen containsObject:first.lowercaseString]) {
            [seen addObject:first.lowercaseString];
            [folders addObject:first];
        }
    }
    return folders;
}

- (NSUInteger)migrateLegacyCapitalModsDirLockedForGame:(LCMHGameEntry *)game {
    if (![self isStardewGame:game] || !game.documentsURL) return 0;
    NSString *subdir = [self effectiveModSubdirForGame:game];
    if (![subdir isEqualToString:@"mods"]) return 0;

    NSURL *capURL = [game.documentsURL URLByAppendingPathComponent:@"Mods" isDirectory:YES];
    NSURL *lowURL = [game.documentsURL URLByAppendingPathComponent:@"mods" isDirectory:YES];
    NSFileManager *fm = NSFileManager.defaultManager;
    [fm createDirectoryAtURL:lowURL withIntermediateDirectories:YES attributes:nil error:nil];

    struct stat capSt, lowSt;
    if (lstat(capURL.path.fileSystemRepresentation, &capSt) != 0) return 0;
    // Skip symlinks (e.g. Mods -> mods created by SVMono bridge) and non-directories
    if (!S_ISDIR(capSt.st_mode)) return 0;
    if (stat(lowURL.path.fileSystemRepresentation, &lowSt) != 0) return 0;
    // On case-insensitive filesystems (e.g. macOS host tests), Mods and mods share the same inode -> do nothing!
    if (capSt.st_dev == lowSt.st_dev && capSt.st_ino == lowSt.st_ino) return 0;

    NSArray<NSURL *> *items = [fm contentsOfDirectoryAtURL:capURL
                                includingPropertiesForKeys:nil
                                                   options:0
                                                     error:nil];
    NSUInteger moved = 0;
    for (NSURL *item in items) {
        NSString *name = item.lastPathComponent;
        if ([name isEqualToString:@".DS_Store"]) {
            [fm removeItemAtURL:item error:nil];
            continue;
        }
        NSURL *dst = [lowURL URLByAppendingPathComponent:name];
        if (![fm fileExistsAtPath:dst.path]) {
            if ([fm moveItemAtURL:item toURL:dst error:nil]) {
                moved++;
            }
        }
    }
    NSArray<NSURL *> *rem = [fm contentsOfDirectoryAtURL:capURL includingPropertiesForKeys:nil options:0 error:nil];
    if (rem.count == 0) {
        [fm removeItemAtURL:capURL error:nil];
    }
    if (moved > 0) {
        LCMHLog(@"Migrated %lu legacy Stardew mod item(s) from Documents/Mods -> Documents/mods", (unsigned long)moved);
    }
    return moved;
}

- (NSSet<NSString *> *)readStardewDisabledModIdsLockedForGame:(LCMHGameEntry *)game {
    if (!game.documentsURL) return [NSSet set];
    NSURL *ctrlURL = [game.documentsURL URLByAppendingPathComponent:@"mods_control.json"];
    NSDictionary *dict = LCMHReadJSONFile(ctrlURL);
    NSArray *arr = [dict[@"disabledModIds"] isKindOfClass:NSArray.class] ? dict[@"disabledModIds"] : nil;
    NSMutableSet<NSString *> *set = [NSMutableSet set];
    for (id item in arr) {
        if ([item isKindOfClass:NSString.class] && [(NSString *)item length] > 0) {
            [set addObject:[(NSString *)item lowercaseString]];
        }
    }
    return set;
}

- (BOOL)updateStardewControlFileLockedForGame:(LCMHGameEntry *)game
                                    uniqueIds:(NSArray<NSString *> *)uniqueIds
                                     disabled:(BOOL)disabled {
    if (!game.documentsURL || uniqueIds.count == 0) return YES;
    NSURL *ctrlURL = [game.documentsURL URLByAppendingPathComponent:@"mods_control.json"];
    NSDictionary *existing = LCMHReadJSONFile(ctrlURL);
    NSMutableDictionary *mut = existing ? [existing mutableCopy] : [NSMutableDictionary dictionary];
    if (!mut[@"autoCompatEnabled"]) mut[@"autoCompatEnabled"] = @YES;
    if (!mut[@"autoRepairShaders"]) mut[@"autoRepairShaders"] = @YES;
    if (!mut[@"quarantined"]) mut[@"quarantined"] = @{};

    NSMutableArray<NSString *> *list = [NSMutableArray array];
    NSMutableSet<NSString *> *seenLow = [NSMutableSet set];
    if ([mut[@"disabledModIds"] isKindOfClass:NSArray.class]) {
        for (id item in (NSArray *)mut[@"disabledModIds"]) {
            if ([item isKindOfClass:NSString.class] && [(NSString *)item length] > 0) {
                NSString *s = (NSString *)item;
                if (![seenLow containsObject:s.lowercaseString]) {
                    [seenLow addObject:s.lowercaseString];
                    [list addObject:s];
                }
            }
        }
    }

    NSMutableSet<NSString *> *targetLow = [NSMutableSet set];
    for (NSString *uid in uniqueIds) {
        if (uid.length > 0) [targetLow addObject:uid.lowercaseString];
    }

    if (disabled) {
        for (NSString *uid in uniqueIds) {
            if (uid.length > 0 && ![seenLow containsObject:uid.lowercaseString]) {
                [seenLow addObject:uid.lowercaseString];
                [list addObject:uid];
            }
        }
    } else {
        NSMutableArray<NSString *> *kept = [NSMutableArray arrayWithCapacity:list.count];
        for (NSString *s in list) {
            if (![targetLow containsObject:s.lowercaseString]) {
                [kept addObject:s];
            }
        }
        list = kept;
    }

    mut[@"disabledModIds"] = list;
    return LCMHWriteJSONFile(mut, ctrlURL, nil);
}

- (void)removeFolderFromStardewInstalledMetaLocked:(NSString *)folderName forGame:(LCMHGameEntry *)game {
    if (!game.documentsURL || folderName.length == 0) return;
    NSURL *metaURL = [game.documentsURL URLByAppendingPathComponent:@".sv_installed_meta.json"];
    NSDictionary *meta = LCMHReadJSONFile(metaURL);
    NSDictionary *folders = [meta[@"folders"] isKindOfClass:NSDictionary.class] ? meta[@"folders"] : nil;
    if (!folders) return;
    NSMutableDictionary *mutFolders = [folders mutableCopy];
    BOOL removed = NO;
    for (NSString *k in [folders allKeys]) {
        if ([k caseInsensitiveCompare:folderName] == NSOrderedSame) {
            [mutFolders removeObjectForKey:k];
            removed = YES;
        }
    }
    if (removed) {
        NSMutableDictionary *mutMeta = [meta mutableCopy];
        mutMeta[@"folders"] = mutFolders;
        LCMHWriteJSONFile(mutMeta, metaURL, nil);
    }
}

- (void)writeBridgeManifestLockedForGame:(LCMHGameEntry *)game {
    if (!game || !game.documentsURL) return;
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm fileExistsAtPath:game.documentsURL.path]) return;

    NSMutableArray<NSDictionary *> *modsOut = [NSMutableArray array];
    for (LCMHModRecord *r in self.records) {
        if (![r.gameKey isEqualToString:game.gameKey]) continue;
        NSMutableDictionary *entry = [NSMutableDictionary dictionary];
        entry[@"modId"] = r.modId ?: @"";
        entry[@"name"] = r.name ?: @"Mod";
        if (r.author.length > 0) entry[@"author"] = r.author;
        if (r.version.length > 0) entry[@"version"] = r.version;
        if (r.nexusDomain.length > 0) entry[@"nexusDomain"] = r.nexusDomain;
        entry[@"nexusModId"] = @(r.nexusModId);
        entry[@"enabled"] = @(r.enabled);
        entry[@"externalSource"] = r.externalSource ?: @"";
        entry[@"installedAt"] = @(r.installedAt);
        entry[@"deployedFolders"] = [self deployedTopLevelFoldersForRecord:r];
        if (r.smapiUniqueIds.count > 0) entry[@"smapiUniqueIds"] = r.smapiUniqueIds;
        if (r.previewImageUrl.length > 0) entry[@"previewImageUrl"] = r.previewImageUrl;
        entry[@"summary"] = r.summary ?: @"";
        [modsOut addObject:entry];
    }

    NSMutableDictionary *bridge = [NSMutableDictionary dictionary];
    bridge[@"schemaVersion"] = @1;
    bridge[@"lcModHubVersion"] = LCMHVersionString;
    bridge[@"updatedAt"] = @((int64_t)NSDate.date.timeIntervalSince1970);
    bridge[@"gameKey"] = game.gameKey ?: @"";
    bridge[@"modSubdir"] = [self effectiveModSubdirForGame:game] ?: @"mods";
    NSString *dom = [self effectiveNexusDomainForGame:game];
    if (dom.length > 0) bridge[@"nexusDomain"] = dom;
    bridge[@"nexusGameId"] = @([self effectiveNexusGameIdForGame:game]);
    bridge[@"downloaderMaxConnections"] = @(MAX((NSUInteger)1, MIN((NSUInteger)8, self.downloaderMaxConnections)));
    bridge[@"mods"] = modsOut;

    NSURL *bridgeURL = [game.documentsURL URLByAppendingPathComponent:@".lcmodhub_bridge.json"];
    LCMHWriteJSONFile(bridge, bridgeURL, nil);
}

- (void)syncExternalModsLockedForGame:(LCMHGameEntry *)game
                           adoptedOut:(nullable NSUInteger *)adoptedOut
                           updatedOut:(nullable NSUInteger *)updatedOut {
    if (adoptedOut) *adoptedOut = 0;
    if (updatedOut) *updatedOut = 0;
    if (!game || !game.documentsURL) return;

    LCMHModAdapterType ad = [self effectiveAdapterForGame:game];
    if (ad != LCMHModAdapterModSubfolder && ad != LCMHModAdapterMHGU) {
        [self writeBridgeManifestLockedForGame:game];
        return;
    }

    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL isStardew = [self isStardewGame:game];
    BOOL dirty = NO;
    NSUInteger adopted = 0;
    NSUInteger updated = 0;

    if (isStardew) {
        if ([self migrateLegacyCapitalModsDirLockedForGame:game] > 0) {
            dirty = YES;
        }
    }

    NSURL *targetRoot = (ad == LCMHModAdapterMHGU)
        ? [game.documentsURL URLByAppendingPathComponent:@"data/mods" isDirectory:YES]
        : [self effectiveModTargetURLForGame:game];
    if (!targetRoot || ![fm fileExistsAtPath:targetRoot.path]) {
        [self writeBridgeManifestLockedForGame:game];
        return;
    }

    NSSet<NSString *> *stardewDisabled = isStardew ? [self readStardewDisabledModIdsLockedForGame:game] : [NSSet set];

    // Load optional in-game workshop metadata written by StardewValley-iOS (.sv_installed_meta.json)
    NSDictionary *svMetaFolders = nil;
    if (isStardew) {
        NSDictionary *svMeta = LCMHReadJSONFile([game.documentsURL URLByAppendingPathComponent:@".sv_installed_meta.json"]);
        if ([svMeta[@"folders"] isKindOfClass:NSDictionary.class]) {
            svMetaFolders = svMeta[@"folders"];
        }
    }

    // 1. Reconcile existing records for this game against live disk & mods_control.json
    NSMutableSet<NSString *> *claimedFoldersLow = [NSMutableSet set];
    NSMutableArray<LCMHModRecord *> *toRemove = [NSMutableArray array];

    for (LCMHModRecord *r in self.records) {
        if (![r.gameKey isEqualToString:game.gameKey]) continue;

        if (ad == LCMHModAdapterMHGU) {
            NSString *fn = r.mhguDeployedFolderName ?: r.externalFolderName;
            if (fn.length > 0) {
                NSString *clean = [fn hasPrefix:@"_"] ? [fn substringFromIndex:1] : fn;
                [claimedFoldersLow addObject:clean.lowercaseString];
                [claimedFoldersLow addObject:[@"_" stringByAppendingString:clean].lowercaseString];
                BOOL activeExists = [fm fileExistsAtPath:[targetRoot URLByAppendingPathComponent:clean].path];
                BOOL disExists = [fm fileExistsAtPath:[targetRoot URLByAppendingPathComponent:[@"_" stringByAppendingString:clean]].path];
                if (r.externalSource.length > 0 && !activeExists && !disExists) {
                    [toRemove addObject:r];
                    dirty = YES;
                    continue;
                }
                if (activeExists && !r.enabled) { r.enabled = YES; dirty = YES; updated++; }
                else if (!activeExists && disExists && r.enabled) { r.enabled = NO; dirty = YES; updated++; }
            }
            continue;
        }

        NSArray<NSString *> *folders = [self deployedTopLevelFoldersForRecord:r];
        BOOL anyFolderOnDisk = NO;
        for (NSString *fn in folders) {
            [claimedFoldersLow addObject:fn.lowercaseString];
            if ([fm fileExistsAtPath:[targetRoot URLByAppendingPathComponent:fn].path]) {
                anyFolderOnDisk = YES;
            }
        }

        if (r.externalSource.length > 0) {
            // If deleted inside the game (and no staged backup exists), prune stale record cleanly
            NSURL *stagedPayload = [[self stagingURLForGameKey:game.gameKey stagedFolder:r.stagedFolderName]
                                    URLByAppendingPathComponent:@"payload" isDirectory:YES];
            BOOL hasStagedBackup = [fm fileExistsAtPath:stagedPayload.path];
            if (!anyFolderOnDisk && !hasStagedBackup) {
                [toRemove addObject:r];
                dirty = YES;
                continue;
            }
        }

        if (isStardew && anyFolderOnDisk) {
            // Refresh smapiUniqueIds if missing (e.g. legacy LCModHub record from v1.5.1)
            if (r.smapiUniqueIds.count == 0) {
                NSMutableArray<NSString *> *uids = [NSMutableArray array];
                for (NSString *fn in folders) {
                    NSDictionary *info = LCMHCollectStardewManifestInfoInDirectory([targetRoot URLByAppendingPathComponent:fn isDirectory:YES]);
                    NSArray *foundIds = info[@"uniqueIds"];
                    if (foundIds.count > 0) [uids addObjectsFromArray:foundIds];
                    if (r.nexusModId == 0 && [info[@"nexusModId"] integerValue] > 0) {
                        r.nexusDomain = @"stardewvalley";
                        r.nexusModId = [info[@"nexusModId"] integerValue];
                        dirty = YES;
                    }
                }
                if (uids.count > 0) {
                    r.smapiUniqueIds = [uids copy];
                    dirty = YES;
                }
            }
            if (r.smapiUniqueIds.count > 0) {
                BOOL allDisabled = YES;
                for (NSString *uid in r.smapiUniqueIds) {
                    if (![stardewDisabled containsObject:uid.lowercaseString]) {
                        allDisabled = NO;
                        break;
                    }
                }
                BOOL diskEnabled = !allDisabled;
                if (r.enabled != diskEnabled) {
                    r.enabled = diskEnabled;
                    dirty = YES;
                    updated++;
                }
            }
        } else if (isStardew && !anyFolderOnDisk && r.enabled && r.externalSource.length == 0) {
            // User deleted an LCModHub-deployed folder inside Stardew -> mark disabled so user can re-enable from staging
            r.enabled = NO;
            dirty = YES;
            updated++;
        }
    }

    if (toRemove.count > 0) {
        [self.records removeObjectsInArray:toRemove];
        updated += toRemove.count;
    }

    // 2. Scan live mod directory for unmanaged folders (e.g. downloaded inside Stardew's built-in N网 / StS2 Steam Workshop / manual drop)
    NSArray<NSURL *> *topItems = [fm contentsOfDirectoryAtURL:targetRoot
                                   includingPropertiesForKeys:@[NSURLIsDirectoryKey]
                                                      options:NSDirectoryEnumerationSkipsHiddenFiles
                                                        error:nil];
    NSString *effDomain = [self effectiveNexusDomainForGame:game];
    NSString *effSubdir = (ad == LCMHModAdapterMHGU) ? @"data/mods" : [self effectiveModSubdirForGame:game];

    for (NSURL *dirURL in topItems) {
        NSNumber *isDir = nil;
        [dirURL getResourceValue:&isDir forKey:NSURLIsDirectoryKey error:nil];
        if (!isDir.boolValue) continue;

        NSString *folderName = dirURL.lastPathComponent;
        NSString *lowName = folderName.lowercaseString;
        if ([lowName hasPrefix:@"."] || [lowName isEqualToString:@"__macosx"]) continue;
        if ([claimedFoldersLow containsObject:lowName]) continue;

        NSString *displayName = folderName;
        NSString *author = nil;
        NSString *version = nil;
        NSString *previewUrl = nil;
        NSInteger nexusModId = 0;
        NSArray<NSString *> *smapiUids = @[];
        BOOL modEnabled = YES;
        NSString *sourceHint = @"游戏目录同步";

        if (ad == LCMHModAdapterMHGU) {
            BOOL disabledPref = [folderName hasPrefix:@"_"];
            NSString *cleanMHGU = disabledPref ? [folderName substringFromIndex:1] : folderName;
            if ([claimedFoldersLow containsObject:cleanMHGU.lowercaseString]) continue;
            displayName = cleanMHGU;
            modEnabled = !disabledPref;
        } else if (isStardew) {
            NSDictionary *info = LCMHCollectStardewManifestInfoInDirectory(dirURL);
            smapiUids = [info[@"uniqueIds"] isKindOfClass:NSArray.class] ? info[@"uniqueIds"] : @[];
            if ([info[@"name"] length] > 0) displayName = info[@"name"];
            if ([info[@"author"] length] > 0) author = info[@"author"];
            if ([info[@"version"] length] > 0) version = info[@"version"];
            nexusModId = [info[@"nexusModId"] integerValue];

            // Overlay richer metadata from Stardew's built-in Workshop (.sv_installed_meta.json) if available
            NSDictionary *svEntry = nil;
            for (NSString *k in svMetaFolders) {
                if ([k caseInsensitiveCompare:folderName] == NSOrderedSame && [svMetaFolders[k] isKindOfClass:NSDictionary.class]) {
                    svEntry = svMetaFolders[k];
                    break;
                }
            }
            if (svEntry) {
                NSInteger svNxId = [svEntry[@"nexusModId"] integerValue];
                if (svNxId > 0) nexusModId = svNxId;
                if ([svEntry[@"previewImageUrl"] isKindOfClass:NSString.class] && [svEntry[@"previewImageUrl"] length] > 0) {
                    previewUrl = svEntry[@"previewImageUrl"];
                }
                if (author.length == 0 && [svEntry[@"author"] isKindOfClass:NSString.class]) author = svEntry[@"author"];
                if (version.length == 0 && [svEntry[@"version"] isKindOfClass:NSString.class]) version = svEntry[@"version"];
                if ([svEntry[@"name"] isKindOfClass:NSString.class] && [svEntry[@"name"] length] > 0 && [displayName isEqualToString:folderName]) {
                    displayName = svEntry[@"name"];
                }
                sourceHint = @"游戏内 N网工坊同步";
            }

            if (smapiUids.count > 0) {
                BOOL allDisabled = YES;
                for (NSString *uid in smapiUids) {
                    if (![stardewDisabled containsObject:uid.lowercaseString]) {
                        allDisabled = NO;
                        break;
                    }
                }
                modEnabled = !allDisabled;
            }
        } else {
            // Slay the Spire 2 (mod_manifest.json)
            NSURL *stsMan = [dirURL URLByAppendingPathComponent:@"mod_manifest.json"];
            NSDictionary *stsDict = [fm fileExistsAtPath:stsMan.path] ? LCMHParseJSONCFile(stsMan) : nil;
            if (stsDict) {
                if ([stsDict[@"name"] isKindOfClass:NSString.class] && [stsDict[@"name"] length] > 0) displayName = stsDict[@"name"];
                if ([stsDict[@"author"] isKindOfClass:NSString.class]) author = stsDict[@"author"];
                if ([stsDict[@"version"] isKindOfClass:NSString.class]) version = stsDict[@"version"];
                sourceHint = @"StS2 工坊/目录同步";
            }
            // RimWorld (About/About.xml)
            NSURL *rwAbout = [dirURL URLByAppendingPathComponent:@"About/About.xml"];
            if ([fm fileExistsAtPath:rwAbout.path]) {
                NSString *xml = [NSString stringWithContentsOfURL:rwAbout encoding:NSUTF8StringEncoding error:nil];
                NSString *n = LCMHExtractXMLTagValue(xml, @"name");
                NSString *a = LCMHExtractXMLTagValue(xml, @"author");
                if (n.length > 0) displayName = n;
                if (a.length > 0) author = a;
                sourceHint = @"RimWorld 目录同步";
            }
            // Darkest Dungeon (project.xml)
            NSURL *ddProj = [dirURL URLByAppendingPathComponent:@"project.xml"];
            if ([fm fileExistsAtPath:ddProj.path]) {
                NSString *xml = [NSString stringWithContentsOfURL:ddProj encoding:NSUTF8StringEncoding error:nil];
                NSString *n = LCMHExtractXMLTagValue(xml, @"Title");
                NSString *a = LCMHExtractXMLTagValue(xml, @"Author");
                if (n.length > 0) displayName = n;
                if (a.length > 0) author = a;
                sourceHint = @"暗黑地牢目录同步";
            }
            // The Binding of Isaac (metadata.xml)
            NSURL *isaacMeta = [dirURL URLByAppendingPathComponent:@"metadata.xml"];
            if ([fm fileExistsAtPath:isaacMeta.path]) {
                NSString *xml = [NSString stringWithContentsOfURL:isaacMeta encoding:NSUTF8StringEncoding error:nil];
                NSString *n = LCMHExtractXMLTagValue(xml, @"name");
                if (n.length > 0) displayName = n;
                sourceHint = @"以撒目录同步";
            }
            // Oxygen Not Included (mod_info.yaml)
            NSURL *oniYaml = [dirURL URLByAppendingPathComponent:@"mod_info.yaml"];
            if ([fm fileExistsAtPath:oniYaml.path]) {
                NSString *yml = [NSString stringWithContentsOfURL:oniYaml encoding:NSUTF8StringEncoding error:nil];
                NSString *n = LCMHExtractYAMLField(yml, @"title");
                if (n.length > 0) displayName = n;
                sourceHint = @"缺氧目录同步";
            }
            // Generic manifest.json fallback (Brotato / Thunderstore)
            NSURL *genMan = [dirURL URLByAppendingPathComponent:@"manifest.json"];
            if ([fm fileExistsAtPath:genMan.path] && [displayName isEqualToString:folderName]) {
                NSDictionary *gm = LCMHParseJSONCFile(genMan);
                if ([gm[@"name"] isKindOfClass:NSString.class] && [gm[@"name"] length] > 0) displayName = gm[@"name"];
                else if ([gm[@"Name"] isKindOfClass:NSString.class] && [gm[@"Name"] length] > 0) displayName = gm[@"Name"];
                if (author.length == 0 && [gm[@"author"] isKindOfClass:NSString.class]) author = gm[@"author"];
            }
        }

        LCMHModRecord *extRec = [LCMHModRecord new];
        extRec.modId = [NSString stringWithFormat:@"ext_%@", [NSUUID.UUID.UUIDString substringToIndex:8].lowercaseString];
        extRec.gameKey = game.gameKey;
        extRec.name = displayName;
        extRec.author = author.length > 0 ? author : sourceHint;
        extRec.version = version;
        if (nexusModId > 0 && effDomain.length > 0) {
            extRec.nexusDomain = effDomain;
            extRec.nexusModId = nexusModId;
        }
        extRec.previewImageUrl = previewUrl;
        extRec.enabled = modEnabled;
        extRec.installedAt = NSDate.date.timeIntervalSince1970;
        extRec.sizeBytes = LCMHDirectoryTotalBytes(dirURL);
        extRec.stagedFolderName = [NSString stringWithFormat:@"%@_%@", extRec.modId, LCMHSanitizeIdentifier(folderName)];
        extRec.externalSource = @"in_game";
        extRec.externalFolderName = (ad == LCMHModAdapterMHGU && [folderName hasPrefix:@"_"]) ? [folderName substringFromIndex:1] : folderName;
        extRec.smapiUniqueIds = smapiUids;
        if (ad == LCMHModAdapterMHGU) {
            extRec.mhguDeployedFolderName = extRec.externalFolderName;
            extRec.deployedRelativePaths = @[];
        } else {
            extRec.deployedRelativePaths = @[folderName];
        }
        extRec.summary = [NSString stringWithFormat:@"%@ · Documents/%@/%@", sourceHint, effSubdir, folderName];

        // Cache bundled preview image if present (e.g. RimWorld About/Preview.png)
        NSURL *bundledPreview = LCMHFindBestPreviewImageInDirectory(dirURL);
        if (bundledPreview) {
            NSURL *stDir = [self stagingURLForGameKey:game.gameKey stagedFolder:extRec.stagedFolderName];
            [fm createDirectoryAtURL:stDir withIntermediateDirectories:YES attributes:nil error:nil];
            NSString *ext = bundledPreview.pathExtension.lowercaseString;
            NSString *destName = ext.length ? [NSString stringWithFormat:@"preview.%@", ext] : @"preview.img";
            NSURL *dstImg = [stDir URLByAppendingPathComponent:destName];
            [fm removeItemAtURL:dstImg error:nil];
            if ([fm copyItemAtURL:bundledPreview toURL:dstImg error:nil]) {
                extRec.localPreviewImageName = destName;
            }
        } else if (extRec.previewImageUrl.length > 0) {
            [self cacheRemotePreviewInBackgroundForRecord:extRec];
        }

        [self.records addObject:extRec];
        [claimedFoldersLow addObject:lowName];
        adopted++;
        dirty = YES;
    }

    if (dirty) {
        [self saveLibraryLocked];
    }
    [self writeBridgeManifestLockedForGame:game];
    if (adoptedOut) *adoptedOut = adopted;
    if (updatedOut) *updatedOut = updated;
}

- (void)syncExternalModsForGame:(LCMHGameEntry *)game
                     completion:(nullable void (^)(NSUInteger, NSUInteger))completion {
    if (!game) {
        if (completion) dispatch_async(dispatch_get_main_queue(), ^{ completion(0, 0); });
        return;
    }
    dispatch_async(self.workQueue, ^{
        NSUInteger adopted = 0, updated = 0;
        [self syncExternalModsLockedForGame:game adoptedOut:&adopted updatedOut:&updated];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (adopted > 0 || updated > 0) {
                [NSNotificationCenter.defaultCenter postNotificationName:LCMHModsDidChangeNotification object:game.gameKey];
            }
            if (completion) completion(adopted, updated);
        });
    });
}

#pragma mark - Public Async Mod Operations

- (void)importModFromURL:(NSURL *)sourceURL
                intoGame:(LCMHGameEntry *)game
             displayName:(nullable NSString *)displayName
                  author:(nullable NSString *)author
                 version:(nullable NSString *)version
             nexusDomain:(nullable NSString *)nexusDomain
              nexusModId:(NSInteger)nexusModId
                progress:(nullable void (^)(NSString *))progress
              completion:(void (^)(LCMHModRecord * _Nullable, NSError * _Nullable))completion {
    [self importModFromURL:sourceURL
                  intoGame:game
               displayName:displayName
                    author:author
                   version:version
               nexusDomain:nexusDomain
                nexusModId:nexusModId
           previewImageUrl:nil
                  progress:progress
                completion:completion];
}

- (void)importModFromURL:(NSURL *)sourceURL
                intoGame:(LCMHGameEntry *)game
             displayName:(nullable NSString *)displayName
                  author:(nullable NSString *)author
                 version:(nullable NSString *)version
             nexusDomain:(nullable NSString *)nexusDomain
              nexusModId:(NSInteger)nexusModId
         previewImageUrl:(nullable NSString *)previewImageUrl
                progress:(nullable void (^)(NSString *))progress
              completion:(void (^)(LCMHModRecord * _Nullable, NSError * _Nullable))completion {
    if (!sourceURL || !game) {
        if (completion) completion(nil, LCMHModError(1, @"参数无效"));
        return;
    }

    void (^reportProgress)(NSString *) = ^(NSString *msg) {
        if (!progress) return;
        dispatch_async(dispatch_get_main_queue(), ^{ progress(msg); });
    };

    dispatch_async(self.workQueue, ^{
        BOOL scoped = [sourceURL startAccessingSecurityScopedResource];
        NSFileManager *fm = NSFileManager.defaultManager;
        NSURL *tmpWorkDir = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]
                             URLByAppendingPathComponent:[NSString stringWithFormat:@"lcmh_import_%@", NSUUID.UUID.UUIDString]
                                             isDirectory:YES];

        void (^finish)(LCMHModRecord *, NSError *) = ^(LCMHModRecord *rec, NSError *err) {
            [fm removeItemAtURL:tmpWorkDir error:nil];
            if (scoped) [sourceURL stopAccessingSecurityScopedResource];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (rec) {
                    [NSNotificationCenter.defaultCenter postNotificationName:LCMHModsDidChangeNotification object:game.gameKey];
                }
                if (completion) completion(rec, err);
            });
        };

        LCMHArchiveFormat fmt = LCMHDetectArchiveFormatAtURL(sourceURL);
        [fm createDirectoryAtURL:tmpWorkDir withIntermediateDirectories:YES attributes:nil error:nil];
        NSURL *extractedDir = [tmpWorkDir URLByAppendingPathComponent:@"extracted" isDirectory:YES];
        [fm createDirectoryAtURL:extractedDir withIntermediateDirectories:YES attributes:nil error:nil];

        NSError *extractErr = nil;
        if (fmt == LCMHArchiveFormatZIP || fmt == LCMHArchiveFormatRAR || fmt == LCMHArchiveFormat7Z || fmt == LCMHArchiveFormatTAR) {
            NSString *fmtLabel = (fmt == LCMHArchiveFormatRAR) ? @"RAR" : (fmt == LCMHArchiveFormat7Z) ? @"7Z" : (fmt == LCMHArchiveFormatTAR) ? @"TAR" : @"ZIP";
            reportProgress([NSString stringWithFormat:@"正在使用内置引擎解压 %@ 压缩包…", fmtLabel]);
            if (![LCMHZipArchive extractArchiveAtURL:sourceURL toDirectoryURL:extractedDir limits:nil progress:nil error:&extractErr]) {
                finish(nil, extractErr ?: LCMHModError(3, [NSString stringWithFormat:@"%@ 解压失败", fmtLabel]));
                return;
            }
        } else if (fmt == LCMHArchiveFormatDirectory) {
            reportProgress(@"正在扫描文件夹内容…");
            [fm removeItemAtURL:extractedDir error:nil];
            if (![fm copyItemAtURL:sourceURL toURL:extractedDir error:&extractErr]) {
                finish(nil, extractErr ?: LCMHModError(4, @"读取文件夹失败"));
                return;
            }
        } else if (fmt == LCMHArchiveFormatKPKAPak || fmt == LCMHArchiveFormatSwitchNRO || fmt == LCMHArchiveFormatCheatText || fmt == LCMHArchiveFormatSingleModFile) {
            NSURL *dst = [extractedDir URLByAppendingPathComponent:sourceURL.lastPathComponent];
            if (![fm copyItemAtURL:sourceURL toURL:dst error:&extractErr]) {
                finish(nil, extractErr ?: LCMHModError(5, @"复制单文件 Mod 失败"));
                return;
            }
        } else {
            finish(nil, LCMHModError(6, @"未识别的文件格式。支持 .zip / .rar / .7z / .tar.gz / 文件夹 / .pak / .pck / .dll / .nro / 金手指 .txt。"));
            return;
        }

        NSString *cleanName = displayName.length > 0 ? displayName : sourceURL.lastPathComponent.stringByDeletingPathExtension;
        if (cleanName.length == 0) cleanName = @"未命名 Mod";

        NSString *modId = [NSString stringWithFormat:@"mod_%@", [NSUUID.UUID.UUIDString substringToIndex:8].lowercaseString];
        NSString *stagedName = [NSString stringWithFormat:@"%@_%@", modId, LCMHSanitizeIdentifier(cleanName)];
        NSURL *stagedDir = [self stagingURLForGameKey:game.gameKey stagedFolder:stagedName];

        LCMHModAdapterType adapter = [self effectiveAdapterForGame:game];
        LCMHModRecord *record = [LCMHModRecord new];
        record.modId = modId;
        record.gameKey = game.gameKey;
        record.name = cleanName;
        record.author = author;
        record.version = version;
        record.nexusDomain = nexusDomain;
        record.nexusModId = nexusModId;
        record.previewImageUrl = previewImageUrl.length > 0 ? previewImageUrl : nil;
        record.enabled = YES;
        record.installedAt = NSDate.date.timeIntervalSince1970;
        record.stagedFolderName = stagedName;

        // Capture bundled preview image for local/web imports; prefer official Workshop cover art when provided
        NSURL *bundledPreviewURL = (record.previewImageUrl.length == 0) ? LCMHFindBestPreviewImageInDirectory(extractedDir) : nil;
        void (^attachPreviewLocked)(void) = ^{
            if (bundledPreviewURL) {
                NSString *ext = bundledPreviewURL.pathExtension.lowercaseString;
                NSString *destName = ext.length ? [NSString stringWithFormat:@"preview.%@", ext] : @"preview.img";
                NSURL *destImg = [stagedDir URLByAppendingPathComponent:destName];
                [fm removeItemAtURL:destImg error:nil];
                if ([fm copyItemAtURL:bundledPreviewURL toURL:destImg error:nil]) {
                    record.localPreviewImageName = destName;
                }
            }
            if (record.localPreviewImageName.length == 0 && record.previewImageUrl.length > 0) {
                [self cacheRemotePreviewInBackgroundForRecord:record];
            }
        };

        if (adapter == LCMHModAdapterMHRise || adapter == LCMHModAdapterREEngineNSW2) {
            BOOL isSwitch2 = (adapter == LCMHModAdapterREEngineNSW2);
            reportProgress(isSwitch2
                           ? @"正在转换 PC 路径 (STM->NSW2) 并重排 Switch 2 纹理…"
                           : @"正在转换 PC 贴图 (.tex.28 -> Switch) 与路径映射…");
            NSError *convErr = nil;
            LCMHMHRiseConversionReport *rep = LCMHConvertAndStageREEngineModTree(extractedDir,
                                                                                 stagedDir,
                                                                                 isSwitch2 ? LCMHREEngineTargetNSW2 : LCMHREEngineTargetNSW,
                                                                                 &convErr);
            if (!rep) {
                [fm removeItemAtURL:stagedDir error:nil];
                finish(nil, convErr ?: LCMHModError(7, isSwitch2 ? @"Switch 2 RE Engine Mod 转换失败" : @"MHRise Mod 转换失败"));
                return;
            }
            record.summary = rep.summaryText;
            record.warnings = [rep.warnings copy];
            attachPreviewLocked();
            record.sizeBytes = LCMHDirectoryTotalBytes(stagedDir);

            [self.records addObject:record];
            [self saveLibraryLocked];

            reportProgress(isSwitch2
                           ? @"正在打包 Switch 2 KPKA .pak 补丁并配置 env.txt…"
                           : @"正在打包合并 RE Engine KPKA .pak 补丁…");
            NSString *deployMsg = nil;
            NSError *depErr = nil;
            if (![self deployREEngineLockedForGame:game isSwitch2:isSwitch2 messageOut:&deployMsg error:&depErr]) {
                // Keep record staged but mark disabled if container doesn't exist yet
                record.enabled = NO;
                [self saveLibraryLocked];
                finish(nil, depErr);
                return;
            }
            if (deployMsg.length > 0) {
                record.summary = [NSString stringWithFormat:@"%@ · %@", record.summary, deployMsg];
                [self saveLibraryLocked];
            }
            finish(record, nil);
            return;
        }

        if (adapter == LCMHModAdapterMHGU) {
            reportProgress(@"正在整理 MHGU RomFS / Forge 插件结构…");
            [fm removeItemAtURL:stagedDir error:nil];
            [fm createDirectoryAtURL:stagedDir withIntermediateDirectories:YES attributes:nil error:nil];

            NSURL *unwrapped = LCMHUnwrapSingleWrapperDirectoryIfNeeded(extractedDir);
            NSURL *pluginsDir = [stagedDir URLByAppendingPathComponent:@"plugins" isDirectory:YES];
            NSURL *cheatsDir = [stagedDir URLByAppendingPathComponent:@"cheats" isDirectory:YES];
            NSURL *payloadDir = [stagedDir URLByAppendingPathComponent:@"payload" isDirectory:YES];

            NSUInteger nroCount = 0, cheatCount = 0, assetCount = 0;
            NSDirectoryEnumerator<NSURL *> *en = [fm enumeratorAtURL:unwrapped
                                          includingPropertiesForKeys:@[NSURLIsRegularFileKey]
                                                             options:NSDirectoryEnumerationSkipsHiddenFiles
                                                        errorHandler:nil];
            NSString *basePath = LCMHCanonicalExistingPath(unwrapped);
            NSString *basePrefix = [basePath hasSuffix:@"/"] ? basePath : [basePath stringByAppendingString:@"/"];

            for (NSURL *u in en) {
                NSNumber *isReg = nil;
                [u getResourceValue:&isReg forKey:NSURLIsRegularFileKey error:nil];
                if (!isReg.boolValue) continue;
                NSString *full = LCMHCanonicalExistingPath(u);
                if (![full hasPrefix:basePrefix]) continue;
                NSString *rel = LCMHNormalizeSafeRelativePath([full substringFromIndex:basePrefix.length]);
                if (!rel) continue;

                NSString *ext = rel.pathExtension.lowercaseString;
                if ([ext isEqualToString:@"nro"]) {
                    [fm createDirectoryAtURL:pluginsDir withIntermediateDirectories:YES attributes:nil error:nil];
                    [fm copyItemAtURL:u toURL:[pluginsDir URLByAppendingPathComponent:u.lastPathComponent] error:nil];
                    nroCount++;
                } else if ([ext isEqualToString:@"txt"] && [rel.lowercaseString containsString:@"cheat"]) {
                    [fm createDirectoryAtURL:cheatsDir withIntermediateDirectories:YES attributes:nil error:nil];
                    [fm copyItemAtURL:u toURL:[cheatsDir URLByAppendingPathComponent:u.lastPathComponent] error:nil];
                    cheatCount++;
                } else {
                    NSURL *dst = [payloadDir URLByAppendingPathComponent:rel];
                    [fm createDirectoryAtURL:dst.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
                    [fm copyItemAtURL:u toURL:dst error:nil];
                    assetCount++;
                }
            }

            if (nroCount == 0 && cheatCount == 0 && assetCount == 0) {
                [fm removeItemAtURL:stagedDir error:nil];
                finish(nil, LCMHModError(8, @"未在压缩包中找到可用的 MHGU Mod 文件"));
                return;
            }

            NSMutableArray *parts = [NSMutableArray array];
            if (assetCount > 0) [parts addObject:[NSString stringWithFormat:@"RomFS/贴图 %lu 个", (unsigned long)assetCount]];
            if (nroCount > 0) [parts addObject:[NSString stringWithFormat:@"Forge .nro 插件 %lu 个", (unsigned long)nroCount]];
            if (cheatCount > 0) [parts addObject:[NSString stringWithFormat:@"金手指 %lu 个", (unsigned long)cheatCount]];
            record.summary = [parts componentsJoinedByString:@" · "];
            attachPreviewLocked();
            record.sizeBytes = LCMHDirectoryTotalBytes(stagedDir);
            record.mhguDeployedFolderName = LCMHSanitizeIdentifier(cleanName);

            NSError *depErr = nil;
            if (![self deployMHGURecordLocked:record enabled:YES forGame:game error:&depErr]) {
                [fm removeItemAtURL:stagedDir error:nil];
                finish(nil, depErr);
                return;
            }
            [self.records addObject:record];
            [self saveLibraryLocked];
            finish(record, nil);
            return;
        }

        // Non-Switch Per-Mod Subfolder / DmIOS Switch Overlay / Generic Folder adapters
        reportProgress(@"正在安装 Mod 到游戏数据目录…");
        [fm removeItemAtURL:stagedDir error:nil];
        [fm createDirectoryAtURL:stagedDir withIntermediateDirectories:YES attributes:nil error:nil];
        NSURL *payloadDir = [stagedDir URLByAppendingPathComponent:@"payload" isDirectory:YES];

        NSError *cpErr = nil;
        NSString *extraSummaryTag = nil;

        if (adapter == LCMHModAdapterModSubfolder) {
            // RimWorld (About/About.xml), Slay the Spire 2 (mod_manifest.json / .pck / .dll),
            // Darkest Dungeon (project.xml), Stardew Valley (manifest.json), Isaac (metadata.xml),
            // ONI (mod_info.yaml), Madeira PC ports:
            // ALWAYS isolate each mod inside its own <ModFolder>/ so multiple mods never collide!
            [self migrateLegacyCapitalModsDirLockedForGame:game];
            [fm createDirectoryAtURL:payloadDir withIntermediateDirectories:YES attributes:nil error:nil];
            NSArray<NSURL *> *modRoots = LCMHFindPerModRootsInDirectory(extractedDir);
            if (modRoots.count > 0) {
                NSMutableSet<NSString *> *usedNames = [NSMutableSet set];
                NSMutableArray<NSString *> *folderNames = [NSMutableArray array];
                NSString *extractedCanon = LCMHCanonicalExistingPath(extractedDir);
                for (NSURL *rootURL in modRoots) {
                    NSString *rootCanon = LCMHCanonicalExistingPath(rootURL);
                    NSString *baseName = [rootCanon isEqualToString:extractedCanon]
                        ? LCMHSanitizeModFolderName(cleanName)
                        : LCMHSanitizeModFolderName(rootURL.lastPathComponent);
                    if (baseName.length == 0 || [baseName.lowercaseString isEqualToString:@"mods"]) {
                        baseName = LCMHSanitizeModFolderName(cleanName);
                    }
                    NSString *uniqueName = baseName;
                    NSUInteger suffix = 2;
                    while ([usedNames containsObject:uniqueName.lowercaseString]) {
                        uniqueName = [NSString stringWithFormat:@"%@_%lu", baseName, (unsigned long)suffix++];
                    }
                    [usedNames addObject:uniqueName.lowercaseString];
                    [folderNames addObject:uniqueName];

                    NSURL *dstRoot = [payloadDir URLByAppendingPathComponent:uniqueName isDirectory:YES];
                    if (![fm copyItemAtURL:rootURL toURL:dstRoot error:&cpErr]) {
                        [fm removeItemAtURL:stagedDir error:nil];
                        finish(nil, cpErr ?: LCMHModError(9, @"暂存独立子目录 Mod 失败"));
                        return;
                    }
                }
                extraSummaryTag = (folderNames.count == 1)
                    ? [NSString stringWithFormat:@"独立目录 %@/", folderNames.firstObject]
                    : [NSString stringWithFormat:@"%lu 个独立 Mod 目录", (unsigned long)folderNames.count];
            } else {
                // No known manifest (e.g., pure Godot .pck / C# .dll / resource mod): unwrap junk outer dir, then wrap in <FolderName>/
                NSURL *unwrapped = LCMHUnwrapSingleWrapperDirectoryIfNeeded(extractedDir);
                NSString *folderName = LCMHSanitizeModFolderName(cleanName);
                NSURL *dstRoot = [payloadDir URLByAppendingPathComponent:folderName isDirectory:YES];
                if (![fm copyItemAtURL:unwrapped toURL:dstRoot error:&cpErr]) {
                    [fm removeItemAtURL:stagedDir error:nil];
                    finish(nil, cpErr ?: LCMHModError(9, @"暂存独立子目录 Mod 失败"));
                    return;
                }
                extraSummaryTag = [NSString stringWithFormat:@"独立目录 %@/", folderName];
            }
        } else if (adapter == LCMHModAdapterSwitchOverlay) {
            // DmIOS Switch / Switch 2 RomFS overlay: unwrap atmosphere/contents/<TID>/romfs/ or romfs/ directly to RomFS root!
            NSURL *romfsRoot = LCMHFindSwitchRomFSRoot(extractedDir);
            NSURL *srcRoot = romfsRoot ?: LCMHUnwrapSingleWrapperDirectoryIfNeeded(extractedDir);
            if (![fm copyItemAtURL:srcRoot toURL:payloadDir error:&cpErr]) {
                [fm removeItemAtURL:stagedDir error:nil];
                finish(nil, cpErr ?: LCMHModError(9, @"暂存 RomFS 覆盖 Mod 失败"));
                return;
            }
            extraSummaryTag = romfsRoot ? @"已自动提取 RomFS 根目录 · 自动配置 env.txt" : @"RomFS 覆盖 · 自动配置 env.txt";
        } else {
            NSURL *unwrapped = LCMHUnwrapSingleWrapperDirectoryIfNeeded(extractedDir);
            if (![fm copyItemAtURL:unwrapped toURL:payloadDir error:&cpErr]) {
                [fm removeItemAtURL:stagedDir error:nil];
                finish(nil, cpErr ?: LCMHModError(9, @"暂存 Mod 文件失败"));
                return;
            }
        }

        // For Stardew Valley (SMAPI): capture UniqueIDs & UpdateKeys Nexus ID for bidirectional mods_control.json sync
        if ([self isStardewGame:game]) {
            NSDictionary *svInfo = LCMHCollectStardewManifestInfoInDirectory(payloadDir);
            NSArray<NSString *> *uids = [svInfo[@"uniqueIds"] isKindOfClass:NSArray.class] ? svInfo[@"uniqueIds"] : @[];
            if (uids.count > 0) {
                record.smapiUniqueIds = uids;
            }
            if (record.nexusModId == 0 && [svInfo[@"nexusModId"] integerValue] > 0) {
                record.nexusDomain = @"stardewvalley";
                record.nexusModId = [svInfo[@"nexusModId"] integerValue];
            }
            if (record.author.length == 0 && [svInfo[@"author"] length] > 0) record.author = svInfo[@"author"];
            if (record.version.length == 0 && [svInfo[@"version"] length] > 0) record.version = svInfo[@"version"];
        }

        attachPreviewLocked();
        record.sizeBytes = LCMHDirectoryTotalBytes(stagedDir);
        NSError *depErr = nil;
        if (![self deployGenericRecordLocked:record enabled:YES forGame:game error:&depErr]) {
            [fm removeItemAtURL:stagedDir error:nil];
            finish(nil, depErr);
            return;
        }
        if ([self isStardewGame:game] && record.smapiUniqueIds.count > 0) {
            [self updateStardewControlFileLockedForGame:game uniqueIds:record.smapiUniqueIds disabled:NO];
        }
        NSString *effSubdir = [self effectiveModSubdirForGame:game];
        if (extraSummaryTag.length > 0) {
            record.summary = [NSString stringWithFormat:@"%@ · %lu 个文件 -> Documents/%@",
                              extraSummaryTag, (unsigned long)record.deployedRelativePaths.count, effSubdir];
        } else {
            record.summary = [NSString stringWithFormat:@"已部署 %lu 个文件 -> Documents/%@",
                              (unsigned long)record.deployedRelativePaths.count, effSubdir];
        }

        [self.records addObject:record];
        [self saveLibraryLocked];
        [self writeBridgeManifestLockedForGame:game];
        finish(record, nil);
    });
}

- (void)setMod:(LCMHModRecord *)record
       enabled:(BOOL)enabled
       forGame:(LCMHGameEntry *)game
    completion:(void (^)(BOOL, NSString * _Nullable))completion {
    dispatch_async(self.workQueue, ^{
        LCMHModAdapterType adapter = [self effectiveAdapterForGame:game];
        NSFileManager *fm = NSFileManager.defaultManager;
        BOOL prev = record.enabled;
        record.enabled = enabled;
        NSError *err = nil;
        NSString *msg = nil;
        BOOL ok = NO;

        if (adapter == LCMHModAdapterMHRise || adapter == LCMHModAdapterREEngineNSW2) {
            ok = [self deployREEngineLockedForGame:game
                                         isSwitch2:(adapter == LCMHModAdapterREEngineNSW2)
                                        messageOut:&msg
                                             error:&err];
        } else if (adapter == LCMHModAdapterMHGU) {
            ok = [self deployMHGURecordLocked:record enabled:enabled forGame:game error:&err];
            msg = enabled ? @"已启用 MHGU Mod" : @"已停用 MHGU Mod（自动添加 _ 前缀）";
        } else if ([self isStardewGame:game] && record.smapiUniqueIds.count > 0 && game.documentsURL) {
            // Bidirectional Stardew Valley toggle via Documents/mods_control.json (keeps mod visible as enabled/disabled in BOTH UIs!)
            NSURL *targetRoot = [self effectiveModTargetURLForGame:game];
            NSArray<NSString *> *folders = [self deployedTopLevelFoldersForRecord:record];
            BOOL anyOnDisk = NO;
            for (NSString *fn in folders) {
                if (targetRoot && [fm fileExistsAtPath:[targetRoot URLByAppendingPathComponent:fn].path]) {
                    anyOnDisk = YES;
                    break;
                }
            }
            if (enabled && !anyOnDisk) {
                // Re-deploy files from staging if previously removed from disk
                ok = [self deployGenericRecordLocked:record enabled:YES forGame:game error:&err];
                if (ok) {
                    [self updateStardewControlFileLockedForGame:game uniqueIds:record.smapiUniqueIds disabled:NO];
                }
            } else {
                ok = [self updateStardewControlFileLockedForGame:game uniqueIds:record.smapiUniqueIds disabled:!enabled];
            }
            msg = enabled
                ? @"已启用星露谷 Mod（已同步游戏内 mods_control.json）"
                : @"已停用星露谷 Mod（已同步游戏内工坊，保留文件方便随时恢复）";
        } else {
            // For externally adopted non-Stardew mods (e.g. StS2 / RimWorld / Darkest Dungeon),
            // copy into staging payload BEFORE removing from game directory so disable is 100% lossless!
            if (!enabled && record.externalSource.length > 0 && record.externalFolderName.length > 0) {
                NSURL *targetRoot = [self effectiveModTargetURLForGame:game];
                NSURL *liveFolder = targetRoot ? [targetRoot URLByAppendingPathComponent:record.externalFolderName isDirectory:YES] : nil;
                NSURL *stagedPayload = [[self stagingURLForGameKey:game.gameKey stagedFolder:record.stagedFolderName]
                                        URLByAppendingPathComponent:@"payload" isDirectory:YES];
                NSURL *stagedCopy = [stagedPayload URLByAppendingPathComponent:record.externalFolderName isDirectory:YES];
                if (liveFolder && [fm fileExistsAtPath:liveFolder.path] && ![fm fileExistsAtPath:stagedCopy.path]) {
                    [fm createDirectoryAtURL:stagedPayload withIntermediateDirectories:YES attributes:nil error:nil];
                    [fm copyItemAtURL:liveFolder toURL:stagedCopy error:nil];
                }
            }
            ok = [self deployGenericRecordLocked:record enabled:enabled forGame:game error:&err];
            msg = enabled ? @"已启用 Mod" : @"已停用 Mod（已从游戏目录安全移除）";
        }

        if (!ok) {
            record.enabled = prev;
        }
        [self saveLibraryLocked];
        [self writeBridgeManifestLockedForGame:game];

        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:LCMHModsDidChangeNotification object:game.gameKey];
            if (completion) completion(ok, ok ? msg : err.localizedDescription);
        });
    });
}

- (void)moveMod:(LCMHModRecord *)record
      direction:(NSInteger)delta
        forGame:(LCMHGameEntry *)game
     completion:(void (^)(BOOL, NSString * _Nullable))completion {
    dispatch_async(self.workQueue, ^{
        NSMutableArray<NSNumber *> *indices = [NSMutableArray array];
        for (NSUInteger i = 0; i < self.records.count; i++) {
            if ([self.records[i].gameKey isEqualToString:game.gameKey]) {
                [indices addObject:@(i)];
            }
        }
        NSUInteger localPos = NSNotFound;
        for (NSUInteger j = 0; j < indices.count; j++) {
            if ([self.records[indices[j].unsignedIntegerValue].modId isEqualToString:record.modId]) {
                localPos = j;
                break;
            }
        }
        if (localPos == NSNotFound) {
            dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(NO, nil); });
            return;
        }
        NSInteger targetLocal = (NSInteger)localPos + delta;
        if (targetLocal < 0 || targetLocal >= (NSInteger)indices.count) {
            dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(NO, nil); });
            return;
        }
        NSUInteger idxA = indices[localPos].unsignedIntegerValue;
        NSUInteger idxB = indices[(NSUInteger)targetLocal].unsignedIntegerValue;
        [self.records exchangeObjectAtIndex:idxA withObjectAtIndex:idxB];
        [self saveLibraryLocked];

        NSString *msg = @"已更新加载顺序";
        LCMHModAdapterType ad = [self effectiveAdapterForGame:game];
        if (ad == LCMHModAdapterMHRise || ad == LCMHModAdapterREEngineNSW2) {
            [self deployREEngineLockedForGame:game isSwitch2:(ad == LCMHModAdapterREEngineNSW2) messageOut:&msg error:nil];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:LCMHModsDidChangeNotification object:game.gameKey];
            if (completion) completion(YES, msg);
        });
    });
}

- (void)deleteMod:(LCMHModRecord *)record
          forGame:(LCMHGameEntry *)game
       completion:(void (^)(BOOL, NSString * _Nullable))completion {
    dispatch_async(self.workQueue, ^{
        LCMHModAdapterType adapter = [self effectiveAdapterForGame:game];
        NSFileManager *fm = NSFileManager.defaultManager;

        if (adapter == LCMHModAdapterMHGU && game.documentsURL && record.mhguDeployedFolderName.length > 0) {
            NSURL *modsDir = [game.documentsURL URLByAppendingPathComponent:@"data/mods" isDirectory:YES];
            [fm removeItemAtURL:[modsDir URLByAppendingPathComponent:record.mhguDeployedFolderName] error:nil];
            [fm removeItemAtURL:[modsDir URLByAppendingPathComponent:[@"_" stringByAppendingString:record.mhguDeployedFolderName]] error:nil];
            [self deployMHGURecordLocked:record enabled:NO forGame:game error:nil];
        } else if (adapter != LCMHModAdapterMHRise && adapter != LCMHModAdapterREEngineNSW2) {
            [self deployGenericRecordLocked:record enabled:NO forGame:game error:nil];
            if (record.externalFolderName.length > 0) {
                NSURL *targetRoot = [self effectiveModTargetURLForGame:game];
                if (targetRoot && LCMHIsSafeRelativePath(record.externalFolderName)) {
                    [fm removeItemAtURL:[targetRoot URLByAppendingPathComponent:record.externalFolderName] error:nil];
                }
            }
        }

        if ([self isStardewGame:game]) {
            if (record.smapiUniqueIds.count > 0) {
                [self updateStardewControlFileLockedForGame:game uniqueIds:record.smapiUniqueIds disabled:NO];
            }
            for (NSString *fn in [self deployedTopLevelFoldersForRecord:record]) {
                [self removeFolderFromStardewInstalledMetaLocked:fn forGame:game];
            }
        }

        [fm removeItemAtURL:[self stagingURLForGameKey:game.gameKey stagedFolder:record.stagedFolderName] error:nil];
        [self.records removeObject:record];
        [self saveLibraryLocked];
        [self writeBridgeManifestLockedForGame:game];

        NSString *msg = @"已彻底删除 Mod";
        if (adapter == LCMHModAdapterMHRise || adapter == LCMHModAdapterREEngineNSW2) {
            [self deployREEngineLockedForGame:game isSwitch2:(adapter == LCMHModAdapterREEngineNSW2) messageOut:&msg error:nil];
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:LCMHModsDidChangeNotification object:game.gameKey];
            if (completion) completion(YES, msg);
        });
    });
}

- (void)rebuildMHRiseDeploymentForGame:(LCMHGameEntry *)game
                            completion:(void (^)(BOOL, NSString * _Nullable))completion {
    dispatch_async(self.workQueue, ^{
        NSString *msg = nil;
        NSError *err = nil;
        BOOL isSwitch2 = ([self effectiveAdapterForGame:game] == LCMHModAdapterREEngineNSW2);
        BOOL ok = [self deployREEngineLockedForGame:game isSwitch2:isSwitch2 messageOut:&msg error:&err];
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:LCMHModsDidChangeNotification object:game.gameKey];
            if (completion) completion(ok, ok ? msg : err.localizedDescription);
        });
    });
}

- (LCMHHealthReport *)runHealthCheckForGame:(LCMHGameEntry *)game {
    __block LCMHHealthReport *report = nil;
    [self performSyncOnWorkQueue:^{
        LCMHModAdapterType ad = [self effectiveAdapterForGame:game];
        NSString *subdir = [self effectiveModSubdirForGame:game];
        LCMHGameOverrideConfig *ov = self.gameOverrides[game.gameKey];
        NSInteger kpkaOv = ov ? ov.kpkaVersionOverride : -1;
        NSArray<NSString *> *managed = self.mhriseManagedPaksByGame[game.gameKey] ?: @[];
        NSMutableArray<NSURL *> *stagedDirs = [NSMutableArray array];
        for (LCMHModRecord *r in self.records) {
            if ([r.gameKey isEqualToString:game.gameKey] && r.enabled) {
                [stagedDirs addObject:[self stagingURLForGameKey:game.gameKey stagedFolder:r.stagedFolderName]];
            }
        }
        report = LCMHRunGameHealthCheck(game, ad, subdir, self.mhrisePatchIndex, kpkaOv, managed, stagedDirs);
    }];
    return report;
}

- (void)repairAndReprobeGame:(LCMHGameEntry *)game
                  completion:(void (^)(BOOL, NSString * _Nullable))completion {
    dispatch_async(self.workQueue, ^{
        NSFileManager *fm = NSFileManager.defaultManager;
        LCMHGameProbeResult *probe = LCMHProbeInstalledGame(game);
        LCMHModAdapterType ad = [self effectiveAdapterForGame:game];
        BOOL isRE = (ad == LCMHModAdapterMHRise || ad == LCMHModAdapterREEngineNSW2);
        BOOL isSwitch2 = (ad == LCMHModAdapterREEngineNSW2);
        NSMutableArray<NSString *> *actions = [NSMutableArray array];

        // 1. If RomFS probe proves RE Engine platform mismatch on a manual override or legacy config, auto-fix it
        BOOL settingsDirty = NO;
        if (probe.isREEngine && (!isRE || probe.isSwitch2 != isSwitch2)) {
            LCMHGameOverrideConfig *ov = self.gameOverrides[game.gameKey] ?: [LCMHGameOverrideConfig new];
            ov.adapterOverride = probe.isSwitch2 ? LCMHModAdapterREEngineNSW2 : LCMHModAdapterMHRise;
            if (probe.isSwitch2 && ov.customModSubdir.length == 0 &&
                (game.defaultModSubdir.length == 0 || [game.defaultModSubdir isEqualToString:@"mods"])) {
                ov.customModSubdir = @"mods/romfs";
            }
            self.gameOverrides[game.gameKey] = ov;
            settingsDirty = YES;
            ad = (LCMHModAdapterType)ov.adapterOverride;
            isRE = YES;
            isSwitch2 = probe.isSwitch2;
            [actions addObject:isSwitch2 ? @"已根据 RomFS 修正为 Switch 2 RE 适配器" : @"已根据 RomFS 修正为 Switch 1 RE 适配器"];
        }
        if (probe.isREEngine && self.mhrisePatchIndex > 0 && probe.officialMaxPatchIndex > 0 &&
            self.mhrisePatchIndex <= probe.officialMaxPatchIndex) {
            self.mhrisePatchIndex = 0;
            settingsDirty = YES;
            [actions addObject:[NSString stringWithFormat:@"已解除撞上官方 patch_%03ld 的槽位锁定，改为自动避让", (long)probe.officialMaxPatchIndex]];
        }
        LCMHGameOverrideConfig *curOv = self.gameOverrides[game.gameKey];
        if (probe.isREEngine && curOv && curOv.kpkaVersionOverride == 0 && probe.usesKPKAv42) {
            curOv.kpkaVersionOverride = -1;
            settingsDirty = YES;
            [actions addObject:@"已将 KPKA 版本覆盖恢复为自动（KPKA v4.2）"];
        }
        if (settingsDirty) {
            [self saveSettingsLocked];
        }

        // 2. Re-convert any legacy unconverted PC .tex files sitting in staged pak_root/
        NSUInteger upgradedTex = 0;
        if (isRE) {
            for (LCMHModRecord *r in self.records) {
                if (![r.gameKey isEqualToString:game.gameKey] || !r.enabled) continue;
                NSURL *pakRoot = [[self stagingURLForGameKey:game.gameKey stagedFolder:r.stagedFolderName]
                                  URLByAppendingPathComponent:@"pak_root" isDirectory:YES];
                NSDirectoryEnumerator<NSURL *> *en = [fm enumeratorAtURL:pakRoot includingPropertiesForKeys:@[NSURLIsRegularFileKey] options:NSDirectoryEnumerationSkipsHiddenFiles errorHandler:nil];
                for (NSURL *fileURL in en) {
                    if (![fileURL.lastPathComponent.lowercaseString containsString:@".tex."]) continue;
                    NSData *raw = [NSData dataWithContentsOfURL:fileURL];
                    if (raw.length < 40 || memcmp(raw.bytes, "TEX\0", 4) != 0) continue;
                    BOOL alreadySwiz = NO;
                    NSData *conv = isSwitch2
                        ? LCMHConvertPCTexNSW2ToSwitch2(raw, &alreadySwiz, nil)
                        : LCMHConvertPCTex28ToSwitch(raw, &alreadySwiz, nil);
                    if (conv && !alreadySwiz) {
                        [conv writeToURL:fileURL atomically:YES];
                        upgradedTex++;
                    }
                }
            }
            if (upgradedTex > 0) {
                [actions addObject:[NSString stringWithFormat:@"已将 %lu 张旧版 PC 贴图升级转码为%@",
                                    (unsigned long)upgradedTex, isSwitch2 ? @"Switch 2 NVN2" : @"Switch Tegra"]];
            }
        }

        // 3. Rebuild deployment & ensure env.txt overlay
        BOOL ok = YES;
        NSString *deployMsg = nil;
        NSError *err = nil;
        if (isRE) {
            ok = [self deployREEngineLockedForGame:game isSwitch2:isSwitch2 messageOut:&deployMsg error:&err];
            if (deployMsg.length) [actions addObject:deployMsg];
        } else if (ad == LCMHModAdapterSwitchOverlay && game.documentsURL) {
            NSString *subdir = [self effectiveModSubdirForGame:game];
            if (LCMHEnsureDmIOSEnvOverlay(game.documentsURL, subdir, &err)) {
                [actions addObject:[NSString stringWithFormat:@"已校验并同步 env.txt (%@)", subdir]];
            } else {
                ok = NO;
            }
        } else {
            NSUInteger migrated = [self migrateLegacyCapitalModsDirLockedForGame:game];
            if (migrated > 0) {
                [actions addObject:[NSString stringWithFormat:@"已自动合并迁移 %lu 个旧版 Documents/Mods 模组到 Documents/mods", (unsigned long)migrated]];
            }
            NSUInteger adopted = 0, updated = 0;
            [self syncExternalModsLockedForGame:game adoptedOut:&adopted updatedOut:&updated];
            if (adopted > 0 || updated > 0) {
                [actions addObject:[NSString stringWithFormat:@"已双向同步游戏内 Mod（新识别 %lu 个，状态同步 %lu 项）", (unsigned long)adopted, (unsigned long)updated]];
            } else {
                [actions addObject:@"已完成目录与双向同步校验"];
            }
        }

        NSString *summary = ok
            ? (actions.count > 0 ? [actions componentsJoinedByString:@"\n"] : @"体检与修复完成，未发现需要改动项。")
            : (err.localizedDescription ?: @"自动修复失败");

        dispatch_async(dispatch_get_main_queue(), ^{
            [NSNotificationCenter.defaultCenter postNotificationName:LCMHModsDidChangeNotification object:game.gameKey];
            [NSNotificationCenter.defaultCenter postNotificationName:LCMHSettingsDidChangeNotification object:nil];
            if (completion) completion(ok, summary);
        });
    });
}

@end
