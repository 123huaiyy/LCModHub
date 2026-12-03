#import "LCMHModManager.h"
#import "LCMHCommon.h"
#import "LCMHZipArchive.h"
#import "LCMHREEngineConverter.h"

static NSString * const kLCMHCheatBlockStart = @"// === LCModHub Managed Cheats Start ===";
static NSString * const kLCMHCheatBlockEnd   = @"// === LCModHub Managed Cheats End ===";

@implementation LCMHModRecord

- (instancetype)init {
    self = [super init];
    if (self) {
        _warnings = @[];
        _deployedRelativePaths = @[];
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
    // 1. Darkest Dungeon (project.xml), Slay the Spire 2 (mod_manifest.json), Stardew Valley (manifest.json)
    if (LCMHDirectoryHasFileCaseInsensitive(dirURL, @"project.xml") ||
        LCMHDirectoryHasFileCaseInsensitive(dirURL, @"mod_manifest.json") ||
        LCMHDirectoryHasFileCaseInsensitive(dirURL, @"manifest.json")) {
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
    if ([fm fileExistsAtPath:modPayloadDir.path]) {
        if (enabled) {
            if ([fm fileExistsAtPath:disabledURL.path] && ![fm fileExistsAtPath:activeURL.path]) {
                [fm moveItemAtURL:disabledURL toURL:activeURL error:nil];
            } else if (![fm fileExistsAtPath:activeURL.path]) {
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
            // Darkest Dungeon (project.xml), Stardew Valley (manifest.json), Madeira PC ports:
            // ALWAYS isolate each mod inside its own <ModFolder>/ so multiple mods never collide!
            [fm createDirectoryAtURL:payloadDir withIntermediateDirectories:YES attributes:nil error:nil];
            NSArray<NSURL *> *modRoots = LCMHFindPerModRootsInDirectory(extractedDir);
            if (modRoots.count > 0) {
                NSMutableSet<NSString *> *usedNames = [NSMutableSet set];
                NSMutableArray<NSString *> *folderNames = [NSMutableArray array];
                NSString *extractedCanon = LCMHCanonicalExistingPath(extractedDir);
                for (NSURL *rootURL in modRoots) {
                    NSString *rootCanon = LCMHCanonicalExistingPath(rootURL);
                    NSString *baseName = [rootCanon isEqualToString:extractedCanon]
                        ? LCMHSanitizeIdentifier(cleanName)
                        : LCMHSanitizeIdentifier(rootURL.lastPathComponent);
                    if (baseName.length == 0 || [baseName.lowercaseString isEqualToString:@"mods"]) {
                        baseName = LCMHSanitizeIdentifier(cleanName);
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
                // No known manifest (e.g., pure Godot .pck / C# .dll / resource mod): unwrap junk outer dir, then wrap in <SanitizedName>/
                NSURL *unwrapped = LCMHUnwrapSingleWrapperDirectoryIfNeeded(extractedDir);
                NSString *folderName = LCMHSanitizeIdentifier(cleanName);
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

        attachPreviewLocked();
        record.sizeBytes = LCMHDirectoryTotalBytes(stagedDir);
        NSError *depErr = nil;
        if (![self deployGenericRecordLocked:record enabled:YES forGame:game error:&depErr]) {
            [fm removeItemAtURL:stagedDir error:nil];
            finish(nil, depErr);
            return;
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
        finish(record, nil);
    });
}

- (void)setMod:(LCMHModRecord *)record
       enabled:(BOOL)enabled
       forGame:(LCMHGameEntry *)game
    completion:(void (^)(BOOL, NSString * _Nullable))completion {
    dispatch_async(self.workQueue, ^{
        LCMHModAdapterType adapter = [self effectiveAdapterForGame:game];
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
        } else {
            ok = [self deployGenericRecordLocked:record enabled:enabled forGame:game error:&err];
            msg = enabled ? @"已启用 Mod" : @"已停用 Mod（已从游戏目录安全移除）";
        }

        if (!ok) {
            record.enabled = prev;
        }
        [self saveLibraryLocked];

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
        }

        [fm removeItemAtURL:[self stagingURLForGameKey:game.gameKey stagedFolder:record.stagedFolderName] error:nil];
        [self.records removeObject:record];
        [self saveLibraryLocked];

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
            [actions addObject:@"已完成目录与探测校验"];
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
