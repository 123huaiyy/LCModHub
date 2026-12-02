#import "LCMHHostBridge.h"
#import "LCMHCommon.h"
#import <objc/message.h>
#import <objc/runtime.h>

@implementation LCMHGameEntry
@end

static NSString *LCMHCachedLCVersion = nil;
#if TARGET_OS_IPHONE
static NSCache<NSString *, UIImage *> *LCMHIconCache = nil;
static dispatch_queue_t LCMHIconQueue = nil;
#endif

static id LCMHSendId(id target, NSString *selectorName) {
    if (!target) return nil;
    SEL sel = NSSelectorFromString(selectorName);
    if (![target respondsToSelector:sel]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(target, sel);
}

static BOOL LCMHSendBool(id target, NSString *selectorName, BOOL fallback) {
    if (!target) return fallback;
    SEL sel = NSSelectorFromString(selectorName);
    if (![target respondsToSelector:sel]) return fallback;
    return ((BOOL (*)(id, SEL))objc_msgSend)(target, sel);
}

static NSString * _Nullable LCMHSafeStr(id val) {
    return [val isKindOfClass:NSString.class] ? (NSString *)val : nil;
}

static NSDictionary * _Nullable LCMHReadPlist(NSURL *url) {
    if (!url) return nil;
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfURL:url];
    return [d isKindOfClass:NSDictionary.class] ? d : nil;
}

@implementation LCMHHostBridge

+ (void)initialize {
#if TARGET_OS_IPHONE
    if (self == [LCMHHostBridge class]) {
        LCMHIconCache = [NSCache new];
        LCMHIconCache.countLimit = 80;
        LCMHIconCache.totalCostLimit = 12 * 1024 * 1024;
        LCMHIconQueue = dispatch_queue_create("com.lcmodhub.icons", DISPATCH_QUEUE_SERIAL);
    }
#endif
}

+ (BOOL)isLiveContainerHostUI {
    Class defaultsClass = NSUserDefaults.class;
    SEL liveProcSel = NSSelectorFromString(@"isLiveProcess");
    SEL guestIdSel = NSSelectorFromString(@"lcGuestAppId");
    if (![defaultsClass respondsToSelector:liveProcSel] || ![defaultsClass respondsToSelector:guestIdSel]) {
        return NO;
    }
    if (LCMHSendBool(defaultsClass, @"isLiveProcess", YES)) return NO;
    if (LCMHSendId(defaultsClass, @"lcGuestAppId") != nil) return NO;
    if (LCMHSendId(defaultsClass, @"guestAppInfo") != nil) return NO;
    if (LCMHSendBool(defaultsClass, @"isSideStore", NO)) return NO;

    NSBundle *hostBundle = LCMHSendId(defaultsClass, @"lcMainBundle");
    if (![hostBundle isKindOfClass:NSBundle.class]) return NO;
    if (![hostBundle.bundlePath isEqualToString:NSBundle.mainBundle.bundlePath]) return NO;
    if (NSClassFromString(@"LCUtils") == Nil) return NO;

    NSString *ver = LCMHSafeStr(hostBundle.infoDictionary[@"CFBundleShortVersionString"]);
    LCMHCachedLCVersion = ver ?: @"unknown";
    return YES;
}

+ (NSString *)detectedLiveContainerVersion {
    return LCMHCachedLCVersion ?: @"unknown";
}

+ (nullable NSString *)appUrlScheme {
    NSString *scheme = LCMHSafeStr(LCMHSendId(NSClassFromString(@"LCUtils"), @"appUrlScheme"));
    if (scheme.length > 0) return scheme;
    scheme = LCMHSafeStr(LCMHSendId(NSUserDefaults.class, @"lcAppUrlScheme"));
    return scheme;
}

+ (BOOL)isSecondaryLiveContainer {
    NSString *scheme = [self appUrlScheme];
    if (scheme.length == 0) return NO;
    return ![scheme.lowercaseString isEqualToString:@"livecontainer"];
}

+ (nullable NSURL *)sharedAppGroupURL {
    NSURL *groupURL = LCMHSendId(NSClassFromString(@"LCSharedUtils"), @"appGroupPath");
    if (![groupURL isKindOfClass:NSURL.class]) {
        NSString *groupStr = LCMHSafeStr(LCMHSendId(NSUserDefaults.class, @"lcAppGroupPath"));
        if (groupStr.length > 0) groupURL = [NSURL fileURLWithPath:groupStr];
    }
    if (!groupURL) {
        groupURL = [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:@"group.com.SideStore.SideStore"];
    }
    return groupURL;
}

+ (void)classifyGameEntry:(LCMHGameEntry *)entry infoPlist:(NSDictionary *)info {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *execName = (LCMHSafeStr(info[@"CFBundleExecutable"]) ?: @"").lowercaseString;
    NSString *bid = (entry.bundleId ?: @"").lowercaseString;
    NSString *disp = (entry.displayName ?: @"").lowercaseString;
    NSString *folder = (entry.folderName ?: @"").lowercaseString;
    NSString *combined = [NSString stringWithFormat:@"%@ %@ %@ %@", execName, bid, disp, folder];

    // Check for nxnative dm/launcher.json inside bundle
    NSURL *launcherJsonURL = [entry.bundleURL URLByAppendingPathComponent:@"dm/launcher.json"];
    NSDictionary *launcherJson = LCMHReadPlist(launcherJsonURL); // fallback if plist
    if (!launcherJson && [fm fileExistsAtPath:launcherJsonURL.path]) {
        launcherJson = LCMHReadJSONFile(launcherJsonURL);
    }
    BOOL isNxNative = (launcherJson != nil) ||
                      [execName isEqualToString:@"dmios"] ||
                      [execName isEqualToString:@"dmshell"] ||
                      [fm fileExistsAtPath:[entry.bundleURL URLByAppendingPathComponent:@"dm"].path];

    NSString *titleId = nil;
    if ([launcherJson isKindOfClass:NSDictionary.class]) {
        titleId = LCMHSafeStr(launcherJson[@"title_id"]) ?: LCMHSafeStr(launcherJson[@"titleId"]) ?: LCMHSafeStr(launcherJson[@"program_id"]);
        if (!titleId && [launcherJson[@"game"] isKindOfClass:NSDictionary.class]) {
            titleId = LCMHSafeStr(launcherJson[@"game"][@"title_id"]) ?: LCMHSafeStr(launcherJson[@"game"][@"id"]);
        }
    }
    // Also inspect dm/cheats/D2FD97779381FB9A.txt (MHRise 16.0.2 signature)
    BOOL hasRiseCheatSig = [fm fileExistsAtPath:[entry.bundleURL URLByAppendingPathComponent:@"dm/cheats/D2FD97779381FB9A.txt"].path];
    entry.switchTitleId = titleId;

    // 1. Monster Hunter Rise (nxnative / RE Engine)
    if (hasRiseCheatSig ||
        [titleId.uppercaseString isEqualToString:@"0100559011740000"] ||
        [titleId.uppercaseString isEqualToString:@"0100B04011742000"] ||
        [combined containsString:@"monsterhunterrise"] ||
        [combined containsString:@"monster hunter rise"] ||
        [combined containsString:@"mhrise"] ||
        [combined containsString:@"怪物猎人崛起"] ||
        [combined containsString:@"崛起"]) {
        entry.defaultAdapter = LCMHModAdapterMHRise;
        entry.defaultNexusDomain = @"monsterhunterrise";
        entry.defaultNexusGameName = @"Monster Hunter Rise";
        entry.defaultNexusGameId = 4095;
        entry.defaultGameBananaGameId = 8898;
        entry.defaultGameBananaGameName = @"Monster Hunter Rise";
        entry.defaultModSubdir = @"mods";
        entry.engineBadge = @"MHRise · PC自动转Switch";
        return;
    }

    // 2. Monster Hunter Generations Ultimate (MHGURecomp)
    if ([execName containsString:@"mhgu"] ||
        [combined containsString:@"mhgurecomp"] ||
        [combined containsString:@"mhgu"] ||
        [combined containsString:@"mhxx"] ||
        [combined containsString:@"怪物猎人gu"] ||
        [combined containsString:@"怪物猎人xx"]) {
        entry.defaultAdapter = LCMHModAdapterMHGU;
        entry.defaultNexusDomain = nil;
        entry.defaultNexusGameName = nil;
        entry.defaultNexusGameId = 0;
        entry.defaultGameBananaGameId = 17088;
        entry.defaultGameBananaGameName = @"Monster Hunter Generations Ultimate";
        entry.defaultModSubdir = @"data/mods";
        entry.engineBadge = @"MHGU · 香蕉网/RomFS/活动任务";
        return;
    }

    // 3. Known multiplatform / Switch / PC-port titles (auto-matched to verified NexusMods & GameBanana IDs)
    typedef struct {
        const char *needle;
        const char *domain;
        const char *gameName;
        NSInteger gameId;
        NSInteger gbGameId;
        const char *subdir;
    } LCMHKnownGameRule;

    static const LCMHKnownGameRule kRules[] = {
        {"darksouls",       "darksoulsremastered", "Dark Souls Remastered", 2432,  6624, "mods"},
        {"dark souls",      "darksoulsremastered", "Dark Souls Remastered", 2432,  6624, "mods"},
        {"黑暗之魂",         "darksoulsremastered", "Dark Souls Remastered", 2432,  6624, "mods"},
        {"dyinglight",      "dyinglight",          "Dying Light",            793,     0, "mods"},
        {"dying light",     "dyinglight",          "Dying Light",            793,     0, "mods"},
        {"消逝的光芒",       "dyinglight",          "Dying Light",            793,     0, "mods"},
        {"darkest",         "darkestdungeon",      "Darkest Dungeon",        804,     0, "mods"},
        {"暗黑地牢",         "darkestdungeon",      "Darkest Dungeon",        804,     0, "mods"},
        {"rimworld",        "rimworld",            "Rimworld",               424,     0, "Mods"},
        {"边缘世界",         "rimworld",            "Rimworld",               424,     0, "Mods"},
        {"slaythespire2",   "slaythespire2",       "Slay The Spire II",     8916,     0, "mods"},
        {"slay the spire 2","slaythespire2",       "Slay The Spire II",     8916,     0, "mods"},
        {"slay the spire ii","slaythespire2",      "Slay The Spire II",     8916,     0, "mods"},
        {"sts2",            "slaythespire2",       "Slay The Spire II",     8916,     0, "mods"},
        {"杀戮尖塔2",        "slaythespire2",       "Slay The Spire II",     8916,     0, "mods"},
        {"杀戮尖塔 2",       "slaythespire2",       "Slay The Spire II",     8916,     0, "mods"},
        {"slaythespire",    "slaythespire",        "Slay the Spire",        2342,  7526, "mods"},
        {"杀戮尖塔",         "slaythespire",        "Slay the Spire",        2342,  7526, "mods"},
        {"nier",            "nierautomata",        "NieR: Automata",        1950,     0, "mods"},
        {"尼尔",             "nierautomata",        "NieR: Automata",        1950,     0, "mods"},
        {"hogwarts",        "hogwartslegacy",      "Hogwarts Legacy",       5113,     0, "mods"},
        {"霍格沃茨",         "hogwartslegacy",      "Hogwarts Legacy",       5113,     0, "mods"},
        {"stardew",         "stardewvalley",       "Stardew Valley",        1303,  6129, "Mods"},
        {"星露谷",           "stardewvalley",       "Stardew Valley",        1303,  6129, "Mods"},
        {"hollowknight",    "hollowknight",        "Hollow Knight",         2490,  6136, "mods"},
        {"hollow knight",   "hollowknight",        "Hollow Knight",         2490,  6136, "mods"},
        {"空洞骑士",         "hollowknight",        "Hollow Knight",         2490,  6136, "mods"},
        {"skyrim",          "skyrimspecialedition","Skyrim Special Edition",1704,     0, "mods"},
        {"witcher",         "witcher3",            "The Witcher 3",          952,     0, "mods"},
        {"cyberpunk",       "cyberpunk2077",       "Cyberpunk 2077",        3333,     0, "mods"},
        {"persona5",        "persona5royal",       "Persona 5 Royal",       4945, 16951, "mods"},
        {"fighterz",        "dragonballfighterz",  "Dragon Ball FighterZ",  2310,  6246, "mods"},
        {"龙珠",             "dragonballfighterz",  "Dragon Ball FighterZ",  2310,  6246, "mods"},
        {"ryza",            "atelierryza",         "Atelier Ryza",          3120,     0, "mods"},
        {"莱莎",             "atelierryza",         "Atelier Ryza",          3120,     0, "mods"},
        {"pragmata",        "pragmata",            "PRAGMATA",                 0,     0, "mods"},
    };

    for (size_t i = 0; i < sizeof(kRules) / sizeof(kRules[0]); i++) {
        NSString *needle = [NSString stringWithUTF8String:kRules[i].needle];
        if ([combined containsString:needle]) {
            entry.defaultNexusDomain = [NSString stringWithUTF8String:kRules[i].domain];
            entry.defaultNexusGameName = [NSString stringWithUTF8String:kRules[i].gameName];
            entry.defaultNexusGameId = kRules[i].gameId;
            entry.defaultGameBananaGameId = kRules[i].gbGameId;
            if (kRules[i].gbGameId > 0) entry.defaultGameBananaGameName = entry.defaultNexusGameName;
            entry.defaultModSubdir = [NSString stringWithUTF8String:kRules[i].subdir];
            break;
        }
    }

    if (isNxNative) {
        entry.defaultAdapter = LCMHModAdapterSwitchOverlay;
        if (entry.defaultModSubdir.length == 0) entry.defaultModSubdir = @"mods";
        entry.engineBadge = @"nxnative · Switch 覆盖";
    } else {
        entry.defaultAdapter = LCMHModAdapterGenericFolder;
        if (entry.defaultModSubdir.length == 0) entry.defaultModSubdir = @"mods";
        entry.engineBadge = entry.defaultNexusDomain.length > 0 ? @"通用目录 · 已匹配 N 网" : @"通用目录 Mod";
    }
}

+ (NSArray<LCMHGameEntry *> *)scanInstalledGames {
    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL secondaryLC = [self isSecondaryLiveContainer];
    NSURL *docs = [fm URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].lastObject;
    NSURL *groupURL = [self sharedAppGroupURL];

    NSMutableArray<NSDictionary *> *roots = [NSMutableArray array];
    if (!secondaryLC && docs) {
        [roots addObject:@{
            @"apps": [docs URLByAppendingPathComponent:@"Applications"],
            @"data": [docs URLByAppendingPathComponent:@"Data/Application"],
            @"shared": @NO
        }];
    }
    if (groupURL) {
        [roots addObject:@{
            @"apps": [groupURL URLByAppendingPathComponent:@"LiveContainer/Applications"],
            @"data": [groupURL URLByAppendingPathComponent:@"LiveContainer/Data/Application"],
            @"shared": @YES
        }];
    }

    NSMutableArray<LCMHGameEntry *> *games = [NSMutableArray array];
    NSMutableSet<NSString *> *seenFolders = [NSMutableSet set];

    for (NSDictionary *rootInfo in roots) {
        NSURL *appsRoot = rootInfo[@"apps"];
        NSURL *dataRoot = rootInfo[@"data"];
        BOOL isShared = [rootInfo[@"shared"] boolValue];

        NSArray<NSURL *> *items = [fm contentsOfDirectoryAtURL:appsRoot
                                    includingPropertiesForKeys:nil
                                                       options:NSDirectoryEnumerationSkipsHiddenFiles
                                                         error:nil];
        for (NSURL *url in items) {
            if (![url.pathExtension.lowercaseString isEqualToString:@"app"]) continue;
            NSString *folder = url.lastPathComponent;
            if ([seenFolders containsObject:folder]) continue; // Private takes priority over shared

            NSDictionary *info = LCMHReadPlist([url URLByAppendingPathComponent:@"Info.plist"]);
            if (!info) continue;
            if ([info[@"LC32BitTranslationLayer"] boolValue]) continue;

            NSDictionary *meta = LCMHReadPlist([url URLByAppendingPathComponent:@"LCAppInfo.plist"]);
            [seenFolders addObject:folder];

            LCMHGameEntry *entry = [LCMHGameEntry new];
            entry.bundleURL = url;
            entry.folderName = folder;
            entry.isShared = isShared;
            entry.gameKey = [NSString stringWithFormat:@"%@_%@", isShared ? @"shared" : @"private", LCMHSanitizeIdentifier(folder)];

            NSString *bid = [meta[@"doUseLCBundleId"] boolValue] ? LCMHSafeStr(meta[@"LCOrignalBundleIdentifier"]) : nil;
            if (bid.length == 0) bid = LCMHSafeStr(info[@"CFBundleIdentifier"]);
            entry.bundleId = bid ?: folder;

            NSString *disp = LCMHSafeStr(info[@"CFBundleDisplayName"]);
            if (disp.length == 0) disp = LCMHSafeStr(info[@"CFBundleName"]);
            if (disp.length == 0) disp = LCMHSafeStr(info[@"CFBundleExecutable"]);
            if (disp.length == 0) disp = folder.stringByDeletingPathExtension;
            entry.displayName = disp;
            entry.version = LCMHSafeStr(info[@"CFBundleShortVersionString"]) ?: LCMHSafeStr(info[@"CFBundleVersion"]);

            // Resolve active container folder UUID
            NSString *uuid = LCMHSafeStr(meta[@"LCDataUUID"]);
            if (uuid.length == 0 && [meta[@"LCContainers"] isKindOfClass:NSArray.class]) {
                for (id c in (NSArray *)meta[@"LCContainers"]) {
                    if ([c isKindOfClass:NSDictionary.class]) {
                        NSString *fn = LCMHSafeStr(c[@"folderName"]);
                        if (fn.length > 0 && LCMHIsSafeRelativePath(fn)) {
                            uuid = fn;
                            break;
                        }
                    }
                }
            }
            if (uuid.length > 0 && LCMHIsSafeRelativePath(uuid)) {
                entry.dataContainerURL = [dataRoot URLByAppendingPathComponent:uuid isDirectory:YES];
                entry.documentsURL = [entry.dataContainerURL URLByAppendingPathComponent:@"Documents" isDirectory:YES];
                entry.hasDataContainer = [fm fileExistsAtPath:entry.dataContainerURL.path];
            }

            [self classifyGameEntry:entry infoPlist:info];
            [games addObject:entry];
        }
    }

    // Sort: MHRise / MHGU / Nexus-matched games first, then alphabetical
    [games sortUsingComparator:^NSComparisonResult(LCMHGameEntry *a, LCMHGameEntry *b) {
        NSInteger pa = (a.defaultAdapter == LCMHModAdapterMHRise) ? 0 :
                       (a.defaultAdapter == LCMHModAdapterMHGU) ? 1 :
                       (a.defaultNexusDomain.length > 0) ? 2 :
                       (a.defaultAdapter == LCMHModAdapterSwitchOverlay) ? 3 : 4;
        NSInteger pb = (b.defaultAdapter == LCMHModAdapterMHRise) ? 0 :
                       (b.defaultAdapter == LCMHModAdapterMHGU) ? 1 :
                       (b.defaultNexusDomain.length > 0) ? 2 :
                       (b.defaultAdapter == LCMHModAdapterSwitchOverlay) ? 3 : 4;
        if (pa != pb) return pa < pb ? NSOrderedAscending : NSOrderedDescending;
        return [a.displayName localizedStandardCompare:b.displayName];
    }];

    return games;
}

#if TARGET_OS_IPHONE
+ (nullable UIImage *)fastIconForBundleURL:(NSURL *)bundleURL {
    if (!bundleURL) return nil;
    NSArray<NSString *> *names = @[
        @"LCAppIconLight.png", @"LCAppIconDark.png",
        @"AppIcon60x60@3x.png", @"AppIcon60x60@2x.png",
        @"Icon-60@3x.png", @"Icon-60@2x.png"
    ];
    for (NSString *n in names) {
        UIImage *img = [UIImage imageWithContentsOfFile:[bundleURL URLByAppendingPathComponent:n].path];
        if (img) return img;
    }
    NSDictionary *info = LCMHReadPlist([bundleURL URLByAppendingPathComponent:@"Info.plist"]);
    NSArray *files = info[@"CFBundleIcons"][@"CFBundlePrimaryIcon"][@"CFBundleIconFiles"];
    if ([files isKindOfClass:NSArray.class]) {
        for (NSString *base in files.reverseObjectEnumerator) {
            if (![base isKindOfClass:NSString.class]) continue;
            for (NSString *suf in @[@"@3x.png", @"@2x.png", @".png", @""]) {
                UIImage *img = [UIImage imageWithContentsOfFile:[bundleURL URLByAppendingPathComponent:[base stringByAppendingString:suf]].path];
                if (img) return img;
            }
        }
    }
    return nil;
}

+ (void)loadIconForGame:(LCMHGameEntry *)game completion:(void (^)(UIImage * _Nullable))completion {
    if (!game || !completion) return;
    NSString *key = game.bundleURL.path ?: game.gameKey;
    UIImage *cached = [LCMHIconCache objectForKey:key];
    if (cached) {
        completion(cached);
        return;
    }
    dispatch_async(LCMHIconQueue, ^{
        UIImage *img = [self fastIconForBundleURL:game.bundleURL];
        if (!img) {
            SEL sel = NSSelectorFromString(@"generateIconForBundleURL:style:hasBorder:");
            if ([UIImage.class respondsToSelector:sel]) {
                @try {
                    img = ((id (*)(id, SEL, id, NSInteger, BOOL))objc_msgSend)(UIImage.class, sel, game.bundleURL, 0, NO);
                } @catch (__unused NSException *ex) {
                    img = nil;
                }
            }
        }
        if (img) {
            NSUInteger cost = (NSUInteger)(img.size.width * img.size.height * img.scale * img.scale * 4.0);
            [LCMHIconCache setObject:img forKey:key cost:cost];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(img);
        });
    });
}

+ (void)purgeIconCache {
    [LCMHIconCache removeAllObjects];
}

+ (void)openFolderInFilesApp:(NSURL *)folderURL
                    isShared:(BOOL)isShared
                  completion:(nullable void (^)(BOOL, NSString * _Nullable))completion {
    if (!folderURL.path.length) {
        if (completion) completion(NO, @"目录路径无效，请先启动一次游戏以生成数据容器。");
        return;
    }
    if (isShared) {
        if (completion) completion(NO, @"该游戏为共享容器应用，iOS「文件」不支持通过快捷链接打开 App Group 目录。");
        return;
    }
    [NSFileManager.defaultManager createDirectoryAtURL:folderURL withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *encoded = [folderURL.path stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet] ?: folderURL.path;
    NSURL *filesURL = [NSURL URLWithString:[@"shareddocuments://" stringByAppendingString:encoded]];
    if (!filesURL) {
        if (completion) completion(NO, @"无法构造跳转链接");
        return;
    }
    [UIApplication.sharedApplication openURL:filesURL options:@{} completionHandler:^(BOOL success) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(success, success ? nil : @"未能拉起系统「文件」App");
        });
    }];
}

static BOOL LCMHViewHasMultitaskGuest(UIView *view, NSUInteger depth) {
    if (!view || view.hidden || view.alpha < 0.01 || depth > 8) return NO;
    NSString *clsName = NSStringFromClass(view.class);
    if ([clsName containsString:@"VirtualWindowsHost"] ||
        [clsName containsString:@"DecoratedAppScene"] ||
        [clsName containsString:@"AppSceneView"]) {
        if (view.subviews.count > 0 && !CGRectIsEmpty(view.bounds)) {
            return YES;
        }
    }
    for (UIView *sub in view.subviews) {
        if (LCMHViewHasMultitaskGuest(sub, depth + 1)) return YES;
    }
    return NO;
}

+ (BOOL)isMultitaskGuestVisibleInWindow:(nullable UIWindow *)window {
    if (!window) return NO;
    return LCMHViewHasMultitaskGuest(window.rootViewController.view, 0);
}
#endif

+ (void)checkForLatestReleaseWithCompletion:(void (^)(NSString * _Nullable, NSString * _Nullable, NSError * _Nullable))completion {
    if (!completion) return;
    NSString *urlStr = [NSString stringWithFormat:@"https://api.github.com/repos/%@/releases/latest", LCMHGitHubRepo];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlStr]
                                                       cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                   timeoutInterval:10.0];
    [req setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    [req setValue:@"LCModHub" forHTTPHeaderField:@"User-Agent"];
    [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err || !data) {
                completion(nil, nil, err);
                return;
            }
            NSHTTPURLResponse *http = (NSHTTPURLResponse *)resp;
            if (http.statusCode != 200) {
                NSError *e = [NSError errorWithDomain:@"LCMHUpdate" code:http.statusCode userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"HTTP %ld", (long)http.statusCode]}];
                completion(nil, nil, e);
                return;
            }
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            completion(LCMHSafeStr(json[@"tag_name"]), LCMHSafeStr(json[@"html_url"]), nil);
        });
    }] resume];
}

@end
