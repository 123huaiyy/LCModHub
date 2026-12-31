#import "LCMHHostBridge.h"
#import "LCMHCommon.h"
#import "LCMHGameAutoProbe.h"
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
    // LC 3.8.18 uses this exact one-key dictionary to load UI add-ons in the host.
    id info = LCMHSendId(defaultsClass, @"guestAppInfo");
    if (info && (![info isKindOfClass:NSDictionary.class] ||
                 ![info isEqualToDictionary:@{@"LCTweakFolder": @"UIAddOns"}])) return NO;
    if (LCMHSendBool(defaultsClass, @"isStikDebug", NO)) return NO;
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
    // Fallback: parse 16-hex Switch/Switch 2 Title ID from bundleId like org.nxnative.0400c76024710000
    if (titleId.length == 0 && bid.length >= 16) {
        NSRegularExpression *tidRx = [NSRegularExpression regularExpressionWithPattern:@"(?:^|\\.)([0-9a-f]{16})(?:$|\\.)" options:0 error:nil];
        NSTextCheckingResult *tm = [tidRx firstMatchInString:bid options:0 range:NSMakeRange(0, bid.length)];
        if (tm && tm.numberOfRanges > 1) {
            titleId = [bid substringWithRange:[tm rangeAtIndex:1]].uppercaseString;
            isNxNative = YES;
        }
    }
    NSString *tidUpper = titleId.uppercaseString;
    // Also inspect dm/cheats/D2FD97779381FB9A.txt (MHRise 16.0.2 signature)
    BOOL hasRiseCheatSig = [fm fileExistsAtPath:[entry.bundleURL URLByAppendingPathComponent:@"dm/cheats/D2FD97779381FB9A.txt"].path];
    entry.switchTitleId = tidUpper.length ? tidUpper : nil;

    BOOL isMadeira = [execName isEqualToString:@"madeira"] ||
                     [bid containsString:@".madeira"] ||
                     [fm fileExistsAtPath:[entry.bundleURL URLByAppendingPathComponent:@"prefix-template.tar.gz"].path];

    // 1. Monster Hunter Rise (nxnative / Switch 1 RE Engine)
    if (hasRiseCheatSig ||
        [tidUpper isEqualToString:@"0100559011740000"] ||
        [tidUpper isEqualToString:@"0100B04011742000"] ||
        [bid containsString:@".mhr."] ||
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
        entry.defaultSteamAppId = 1446780;
        entry.defaultSteamGameName = @"Monster Hunter Rise";
        entry.defaultHasSteamWorkshop = NO;
        entry.defaultModSubdir = @"mods";
        entry.engineBadge = @"MHRise · PC自动转Switch";
        return;
    }

    // 2. PRAGMATA (nxnative / Switch 2 Ounce RE Engine -> natives/NSW2 + KPKA patch_004+ + auto env.txt overlay)
    if ([tidUpper isEqualToString:@"0400C76024710000"] ||
        [combined containsString:@"pragmata"] ||
        [combined containsString:@"识质存在"]) {
        entry.defaultAdapter = LCMHModAdapterREEngineNSW2;
        entry.defaultNexusDomain = @"pragmata";
        entry.defaultNexusGameName = @"PRAGMATA";
        entry.defaultNexusGameId = 0;
        entry.defaultGameBananaGameId = 0;
        entry.defaultSteamAppId = 3357650;
        entry.defaultSteamGameName = @"PRAGMATA";
        entry.defaultHasSteamWorkshop = NO;
        entry.defaultModSubdir = @"mods/romfs";
        entry.engineBadge = @"PRAGMATA · PC转NSW2 + 自动挂载";
        return;
    }

    // 3. Monster Hunter Generations Ultimate (MHGURecomp)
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
        entry.defaultSteamAppId = 0;
        entry.defaultHasSteamWorkshop = NO;
        entry.defaultModSubdir = @"data/mods";
        entry.engineBadge = @"MHGU · 香蕉网/RomFS/活动任务";
        return;
    }

    // 4. Verified Non-Switch Native / Port17 / Madeira Games (Per-Mod Subfolder deployment!)
    // 4a. RimWorld (Port17 iOS26 host: com.samilry.port17 / Port17Host -> Documents/game/Mods; Madeira -> Documents/RimWorld/mods)
    BOOL isPort17 = [bid containsString:@"port17"] || [execName containsString:@"port17"] || [disp isEqualToString:@"port17"];
    if (isPort17 || [combined containsString:@"rimworld"] || [combined containsString:@"边缘世界"]) {
        entry.defaultAdapter = LCMHModAdapterModSubfolder;
        entry.defaultNexusDomain = @"rimworld";
        entry.defaultNexusGameName = @"Rimworld";
        entry.defaultNexusGameId = 424;
        entry.defaultSteamAppId = 294100;
        entry.defaultSteamGameName = @"边缘世界 RimWorld";
        entry.defaultHasSteamWorkshop = YES;
        if (isPort17) {
            entry.defaultModSubdir = @"game/Mods";
            entry.engineBadge = @"边缘世界 (Port17) · Steam工坊/独立子目录";
        } else if (isMadeira) {
            BOOL hasCapMods = entry.documentsURL &&
                              [fm fileExistsAtPath:[entry.documentsURL URLByAppendingPathComponent:@"RimWorld/Mods"].path] &&
                              ![fm fileExistsAtPath:[entry.documentsURL URLByAppendingPathComponent:@"RimWorld/mods"].path];
            entry.defaultModSubdir = hasCapMods ? @"RimWorld/Mods" : @"RimWorld/mods";
            entry.engineBadge = @"边缘世界 (Madeira) · Steam工坊/独立子目录";
        } else {
            entry.defaultModSubdir = @"Mods";
            entry.engineBadge = @"边缘世界 · Steam工坊/独立子目录";
        }
        return;
    }

    // 4b. Slay the Spire 2 (Native Godot/StS2Mono: cv.o.sts2.* -> Documents/mods; Madeira: com.aai.sts2.madeira -> Documents/data/game/mods)
    if ([bid containsString:@"sts2"] ||
        [combined containsString:@"slaythespire2"] ||
        [combined containsString:@"slay the spire 2"] ||
        [combined containsString:@"slay the spire ii"] ||
        [combined containsString:@"sts2"] ||
        [combined containsString:@"杀戮尖塔2"] ||
        [combined containsString:@"杀戮尖塔 2"]) {
        entry.defaultAdapter = LCMHModAdapterModSubfolder;
        entry.defaultNexusDomain = @"slaythespire2";
        entry.defaultNexusGameName = @"Slay The Spire II";
        entry.defaultNexusGameId = 8916;
        entry.defaultSteamAppId = 2868840;
        entry.defaultSteamGameName = @"Slay the Spire 2";
        entry.defaultHasSteamWorkshop = YES;
        if (isMadeira) {
            entry.defaultModSubdir = @"data/game/mods";
            entry.engineBadge = @"杀戮尖塔2 (Madeira) · Steam工坊/独立子目录";
        } else {
            entry.defaultModSubdir = @"mods";
            entry.engineBadge = @"杀戮尖塔2 (Godot/C#) · Steam工坊/独立子目录";
        }
        return;
    }

    // 4c. Darkest Dungeon (Native ARM64 org.aai.darkest.ios & Madeira com.aai.darkest.madeira -> Documents/DarkestDungeon/mods)
    if ([bid containsString:@"darkest"] || [combined containsString:@"darkest"] || [combined containsString:@"暗黑地牢"]) {
        entry.defaultAdapter = LCMHModAdapterModSubfolder;
        entry.defaultNexusDomain = @"darkestdungeon";
        entry.defaultNexusGameName = @"Darkest Dungeon";
        entry.defaultNexusGameId = 804;
        entry.defaultSteamAppId = 262060;
        entry.defaultSteamGameName = @"暗黑地牢 Darkest Dungeon";
        entry.defaultHasSteamWorkshop = YES;
        BOOL useDDGameRoot = isMadeira ||
                             [bid containsString:@"aai.darkest"] ||
                             [execName isEqualToString:@"darkest"] ||
                             (entry.documentsURL && [fm fileExistsAtPath:[entry.documentsURL URLByAppendingPathComponent:@"DarkestDungeon"].path]);
        entry.defaultModSubdir = useDDGameRoot ? @"DarkestDungeon/mods" : @"mods";
        entry.engineBadge = isMadeira ? @"暗黑地牢 (Madeira) · Steam工坊/独立子目录" : @"暗黑地牢 (原生) · Steam工坊/独立子目录";
        return;
    }

    // 4d. Stardew Valley (SVMono + SMAPI 4.5.2: cv.o.stardew.* -> lowercase Documents/mods on case-sensitive iOS APFS!)
    if ([bid containsString:@"stardew"] ||
        [combined containsString:@"stardew"] ||
        [combined containsString:@"星露谷"] ||
        [combined containsString:@"svmono"]) {
        entry.defaultAdapter = LCMHModAdapterModSubfolder;
        entry.defaultNexusDomain = @"stardewvalley";
        entry.defaultNexusGameName = @"Stardew Valley";
        entry.defaultNexusGameId = 1303;
        entry.defaultGameBananaGameId = 6129;
        entry.defaultGameBananaGameName = @"Stardew Valley";
        entry.defaultSteamAppId = 413150;
        entry.defaultSteamGameName = @"Stardew Valley";
        entry.defaultHasSteamWorkshop = NO;
        entry.defaultModSubdir = @"mods";
        entry.engineBadge = @"星露谷物语 (SVMono/SMAPI) · 双向同步/独立子目录";
        return;
    }

    // 4e. Eternum (Ren'Py 8.3.4 iOS shell: com.caribdis.eternum -> Documents/game overlay)
    if ([bid containsString:@"eternum"] || [combined containsString:@"eternum"] || [combined containsString:@"永恒世界"]) {
        entry.defaultAdapter = LCMHModAdapterGenericFolder;
        entry.defaultModSubdir = @"game";
        entry.engineBadge = @"永恒世界 (Ren'Py) · game 覆盖目录";
        return;
    }

    // 4f. Verified Native Indie / VN / RPG Maker / xsystem4 iOS Ports
    if ([bid containsString:@"imouto"] || [combined containsString:@"simplelifesister"] || [combined containsString:@"存在感薄弱的妹妹"]) {
        entry.defaultAdapter = LCMHModAdapterGenericFolder;
        entry.defaultModSubdir = @"mods";
        entry.engineBadge = @"存在感薄弱的妹妹 (RPG Maker MZ) · 通用目录";
        return;
    }
    if ([bid containsString:@"kaijuprincess"] || [combined containsString:@"kaijuprincess"] || [combined containsString:@"怪兽公主"]) {
        entry.defaultAdapter = LCMHModAdapterGenericFolder;
        entry.defaultModSubdir = @"mods";
        entry.engineBadge = @"怪兽公主 · 通用目录";
        return;
    }
    if ([bid containsString:@"dohna"] || [combined containsString:@"dohnadohna"] || [combined containsString:@"多娜多娜"]) {
        entry.defaultAdapter = LCMHModAdapterGenericFolder;
        entry.defaultModSubdir = @"mods";
        entry.engineBadge = @"多娜多娜 (xsystem4) · 通用目录";
        return;
    }
    if ([bid containsString:@"ayuurei"] || [combined containsString:@"ayuurei"] || [combined containsString:@"啊幽灵"]) {
        entry.defaultAdapter = LCMHModAdapterGenericFolder;
        entry.defaultModSubdir = @"mods";
        entry.engineBadge = @"啊幽灵 · 通用目录";
        return;
    }

    // 5. Known multiplatform / Switch / PC-port titles (auto-matched by name or Switch Title ID)
    typedef struct {
        const char *needle;
        const char *domain;
        const char *gameName;
        NSInteger gameId;
        NSInteger gbGameId;
        NSInteger steamAppId;
        BOOL hasSteamWorkshop;
        const char *subdir;
        BOOL prefersSubfolder;
    } LCMHKnownGameRule;

    static const LCMHKnownGameRule kRules[] = {
        {"01004ab00a260000", "darksoulsremastered", "Dark Souls Remastered", 2432,  6624,  570940, NO,  "mods/romfs", NO},
        {"darksouls",        "darksoulsremastered", "Dark Souls Remastered", 2432,  6624,  570940, NO,  "mods/romfs", NO},
        {"dark souls",       "darksoulsremastered", "Dark Souls Remastered", 2432,  6624,  570940, NO,  "mods/romfs", NO},
        {"黑暗之魂",          "darksoulsremastered", "Dark Souls Remastered", 2432,  6624,  570940, NO,  "mods/romfs", NO},
        {"01008c8012920000", "dyinglight",          "Dying Light",            793,     0,  239140, YES, "mods/romfs", NO},
        {"dyinglight",       "dyinglight",          "Dying Light",            793,     0,  239140, YES, "mods/romfs", NO},
        {"dying light",      "dyinglight",          "Dying Light",            793,     0,  239140, YES, "mods/romfs", NO},
        {"消逝的光芒",        "dyinglight",          "Dying Light",            793,     0,  239140, YES, "mods/romfs", NO},
        {"0100b8e016f76000", "nierautomata",        "NieR: Automata",        1950,     0,  524220, NO,  "mods/romfs", NO},
        {"nier",             "nierautomata",        "NieR: Automata",        1950,     0,  524220, NO,  "mods/romfs", NO},
        {"尼尔",              "nierautomata",        "NieR: Automata",        1950,     0,  524220, NO,  "mods/romfs", NO},
        {"0100f7e00c70e000", "hogwartslegacy",      "Hogwarts Legacy",       5113,     0,  990080, NO,  "mods/romfs", NO},
        {"hogwarts",         "hogwartslegacy",      "Hogwarts Legacy",       5113,     0,  990080, NO,  "mods/romfs", NO},
        {"霍格沃茨",          "hogwartslegacy",      "Hogwarts Legacy",       5113,     0,  990080, NO,  "mods/romfs", NO},
        {"0100a250097f0000", "dragonballfighterz",  "Dragon Ball FighterZ",  2310,  6246,  678950, NO,  "mods/romfs", NO},
        {"fighterz",         "dragonballfighterz",  "Dragon Ball FighterZ",  2310,  6246,  678950, NO,  "mods/romfs", NO},
        {"龙珠",              "dragonballfighterz",  "Dragon Ball FighterZ",  2310,  6246,  678950, NO,  "mods/romfs", NO},
        {"01004a4010fea000", "bayonetta3",          "Bayonetta 3",              0, 17202,       0, NO,  "mods/romfs", NO},
        {"bayonetta3",       "bayonetta3",          "Bayonetta 3",              0, 17202,       0, NO,  "mods/romfs", NO},
        {"bayo3",            "bayonetta3",          "Bayonetta 3",              0, 17202,       0, NO,  "mods/romfs", NO},
        {"猎天使魔女3",        "bayonetta3",          "Bayonetta 3",              0, 17202,       0, NO,  "mods/romfs", NO},
        {"01005e9023a14000", "atelierryza2",        "Atelier Ryza 2",           0,     0, 1257290, NO,  "mods/romfs", NO},
        {"ryza2",            "atelierryza2",        "Atelier Ryza 2",           0,     0, 1257290, NO,  "mods/romfs", NO},
        {"ryza 2",           "atelierryza2",        "Atelier Ryza 2",           0,     0, 1257290, NO,  "mods/romfs", NO},
        {"莱莎2",             "atelierryza2",        "Atelier Ryza 2",           0,     0, 1257290, NO,  "mods/romfs", NO},
        {"0100729023a18000", "atelierryza3",        "Atelier Ryza 3",           0,     0, 1999770, NO,  "mods/romfs", NO},
        {"ryza3",            "atelierryza3",        "Atelier Ryza 3",           0,     0, 1999770, NO,  "mods/romfs", NO},
        {"ryza 3",           "atelierryza3",        "Atelier Ryza 3",           0,     0, 1999770, NO,  "mods/romfs", NO},
        {"莱莎3",             "atelierryza3",        "Atelier Ryza 3",           0,     0, 1999770, NO,  "mods/romfs", NO},
        {"01003b7023a12000", "atelierryza",         "Atelier Ryza",          3120,     0, 1121560, NO,  "mods/romfs", NO},
        {"ryza",             "atelierryza",         "Atelier Ryza",          3120,     0, 1121560, NO,  "mods/romfs", NO},
        {"莱莎",              "atelierryza",         "Atelier Ryza",          3120,     0, 1121560, NO,  "mods/romfs", NO},
        {"0100b0701aa78000", "fatesamurairemnant",  "Fate/Samurai Remnant",     0,     0, 1902690, NO,  "mods/romfs", NO},
        {"samurai remnant",  "fatesamurairemnant",  "Fate/Samurai Remnant",     0,     0, 1902690, NO,  "mods/romfs", NO},
        {"盈月之仪",          "fatesamurairemnant",  "Fate/Samurai Remnant",     0,     0, 1902690, NO,  "mods/romfs", NO},
        {"0100cd4012dca000", "romancetk14",         "ROMANCE OF THE THREE KINGDOMS XIV", 0, 0, 872410, NO, "mods/romfs", NO},
        {"sangokushi14",     "romancetk14",         "ROMANCE OF THE THREE KINGDOMS XIV", 0, 0, 872410, NO, "mods/romfs", NO},
        {"三国志14",          "romancetk14",         "ROMANCE OF THE THREE KINGDOMS XIV", 0, 0, 872410, NO, "mods/romfs", NO},
        {"oxygennotincluded","oxygennotincluded",   "Oxygen Not Included",   2665,     0,  457140, YES, "mods",       YES},
        {"oxygen not included","oxygennotincluded", "Oxygen Not Included",   2665,     0,  457140, YES, "mods",       YES},
        {"oni-ios",          "oxygennotincluded",   "Oxygen Not Included",   2665,     0,  457140, YES, "mods",       YES},
        {"缺氧",              "oxygennotincluded",   "Oxygen Not Included",   2665,     0,  457140, YES, "mods",       YES},
        {"brotato",          "brotato",             "Brotato",               5144,     0, 1942280, YES, "mods",       YES},
        {"土豆兄弟",          "brotato",             "Brotato",               5144,     0, 1942280, YES, "mods",       YES},
        {"bindingofisaac",   "thebindingofisaacrebirth", "The Binding of Isaac: Rebirth", 1314, 0, 250900, YES, "mods", YES},
        {"isaac",            "thebindingofisaacrebirth", "The Binding of Isaac: Rebirth", 1314, 0, 250900, YES, "mods", YES},
        {"以撒",              "thebindingofisaacrebirth", "The Binding of Isaac: Rebirth", 1314, 0, 250900, YES, "mods", YES},
        {"prototypef",       "prototype",           "Prototype",              774,     0,   10150, NO,  "mods",       NO},
        {"虐杀原形",          "prototype",           "Prototype",              774,     0,   10150, NO,  "mods",       NO},
        {"slaythespire",     "slaythespire",        "Slay the Spire",        2342,  7526,  646570, YES, "mods",       YES},
        {"杀戮尖塔",          "slaythespire",        "Slay the Spire",        2342,  7526,  646570, YES, "mods",       YES},
        {"silksong",         "hollowknightsilksong","Hollow Knight: Silksong",  0,     0, 1030300, NO,  "mods",       YES},
        {"丝之歌",            "hollowknightsilksong","Hollow Knight: Silksong",  0,     0, 1030300, NO,  "mods",       YES},
        {"hollowknight",     "hollowknight",        "Hollow Knight",         2490,  6136,  367520, NO,  "mods",       YES},
        {"hollow knight",    "hollowknight",        "Hollow Knight",         2490,  6136,  367520, NO,  "mods",       YES},
        {"空洞骑士",          "hollowknight",        "Hollow Knight",         2490,  6136,  367520, NO,  "mods",       YES},
        {"balatro",          "balatro",             "Balatro",               6193,     0, 2379780, NO,  "Mods",       YES},
        {"persona3reload",   "persona3reload",      "Persona 3 Reload",         0, 19665, 2161700, NO,  "mods",       YES},
        {"persona 3 reload", "persona3reload",      "Persona 3 Reload",         0, 19665, 2161700, NO,  "mods",       YES},
        {"女神异闻录3",        "persona3reload",      "Persona 3 Reload",         0, 19665, 2161700, NO,  "mods",       YES},
        {"persona5",         "persona5royal",       "Persona 5 Royal",       4945, 16951, 1687950, NO,  "mods/romfs", NO},
        {"hades2",           "hades2",              "Hades II",                 0,     0, 1145350, NO,  "mods",       YES},
        {"hades ii",         "hades2",              "Hades II",                 0,     0, 1145350, NO,  "mods",       YES},
        {"哈迪斯2",           "hades2",              "Hades II",                 0,     0, 1145350, NO,  "mods",       YES},
        {"hades",            "hades",               "Hades",                 3363,     0, 1145360, NO,  "mods",       YES},
        {"哈迪斯",            "hades",               "Hades",                 3363,     0, 1145360, NO,  "mods",       YES},
        {"subnautica",       "subnautica",          "Subnautica",            1155,     0,  264710, NO,  "mods",       YES},
        {"深海迷航",          "subnautica",          "Subnautica",            1155,     0,  264710, NO,  "mods",       YES},
        {"skyrim",           "skyrimspecialedition","Skyrim Special Edition",1704,     0,   72850, YES, "mods",       YES},
        {"witcher",          "witcher3",            "The Witcher 3",          952,     0,  292030, YES, "mods",       YES},
        {"cyberpunk",        "cyberpunk2077",       "Cyberpunk 2077",        3333,     0, 1091500, NO,  "mods",       NO},
        {"terraria",         "terraria",            "Terraria",               208,     0,  105600, YES, "mods",       YES},
        {"泰拉瑞亚",          "terraria",            "Terraria",               208,     0,  105600, YES, "mods",       YES},
        {"dontstarve",       "dontstarvetogether",  "Don't Starve Together",  854,     0,  322330, YES, "mods",       YES},
        {"饥荒",              "dontstarvetogether",  "Don't Starve Together",  854,     0,  322330, YES, "mods",       YES},
        {"projectzomboid",   "projectzomboid",      "Project Zomboid",       1212,     0,  108600, YES, "mods",       YES},
        {"僵毁",              "projectzomboid",      "Project Zomboid",       1212,     0,  108600, YES, "mods",       YES},
    };

    NSString *matchHaystack = tidUpper.length ? [NSString stringWithFormat:@"%@ %@", combined, tidUpper.lowercaseString] : combined;
    BOOL matchedKnownRule = NO;
    BOOL matchedPrefersSubfolder = NO;
    for (size_t i = 0; i < sizeof(kRules) / sizeof(kRules[0]); i++) {
        NSString *needle = [NSString stringWithUTF8String:kRules[i].needle];
        if ([matchHaystack containsString:needle]) {
            entry.defaultNexusDomain = [NSString stringWithUTF8String:kRules[i].domain];
            entry.defaultNexusGameName = [NSString stringWithUTF8String:kRules[i].gameName];
            entry.defaultNexusGameId = kRules[i].gameId;
            entry.defaultGameBananaGameId = kRules[i].gbGameId;
            if (kRules[i].gbGameId > 0) entry.defaultGameBananaGameName = entry.defaultNexusGameName;
            entry.defaultSteamAppId = kRules[i].steamAppId;
            entry.defaultSteamGameName = entry.defaultNexusGameName;
            entry.defaultHasSteamWorkshop = kRules[i].hasSteamWorkshop;
            entry.defaultModSubdir = [NSString stringWithUTF8String:kRules[i].subdir];
            matchedPrefersSubfolder = kRules[i].prefersSubfolder;
            matchedKnownRule = YES;
            break;
        }
    }

    // 6. Hot-updatable remote game profiles (Documents/LCModHub/remote_profiles.json) override/supplement defaults!
    NSArray<LCMHRemoteGameProfile *> *remoteProfiles = LCMHLoadCachedRemoteProfiles();
    LCMHRemoteGameProfile *remoteHit = LCMHMatchRemoteProfile(matchHaystack, remoteProfiles);
    if (remoteHit) {
        if (remoteHit.nexusDomain.length > 0) entry.defaultNexusDomain = remoteHit.nexusDomain;
        if (remoteHit.nexusGameName.length > 0) entry.defaultNexusGameName = remoteHit.nexusGameName;
        if (remoteHit.nexusGameId > 0) entry.defaultNexusGameId = remoteHit.nexusGameId;
        if (remoteHit.gameBananaGameId > 0) entry.defaultGameBananaGameId = remoteHit.gameBananaGameId;
        if (remoteHit.gameBananaGameName.length > 0) entry.defaultGameBananaGameName = remoteHit.gameBananaGameName;
        if (remoteHit.steamAppId > 0) entry.defaultSteamAppId = remoteHit.steamAppId;
        if (remoteHit.steamGameName.length > 0) entry.defaultSteamGameName = remoteHit.steamGameName;
        if (remoteHit.hasSteamWorkshop >= 0) entry.defaultHasSteamWorkshop = (remoteHit.hasSteamWorkshop > 0);
        if (remoteHit.modSubdir.length > 0) entry.defaultModSubdir = remoteHit.modSubdir;
        if (remoteHit.adapter >= 0 && remoteHit.adapter <= LCMHModAdapterModSubfolder) {
            entry.defaultAdapter = (LCMHModAdapterType)remoteHit.adapter;
            if (entry.defaultModSubdir.length == 0) {
                entry.defaultModSubdir = (entry.defaultAdapter == LCMHModAdapterREEngineNSW2 || entry.defaultAdapter == LCMHModAdapterSwitchOverlay) ? @"mods/romfs" : @"mods";
            }
            entry.engineBadge = remoteHit.engineBadge.length ? remoteHit.engineBadge : @"在线规则 · 已自动适配";
            return;
        }
    }

    // 7. Zero-hardcode on-device RomFS / PAK / Documents directory auto-probe!
    LCMHGameProbeResult *probe = LCMHProbeInstalledGame(entry);
    if (probe.isREEngine) {
        if (probe.isSwitch2) {
            entry.defaultAdapter = LCMHModAdapterREEngineNSW2;
            entry.defaultModSubdir = @"mods/romfs";
            entry.engineBadge = @"RE Switch 2 · 本机RomFS自动探测";
        } else {
            entry.defaultAdapter = LCMHModAdapterMHRise;
            entry.defaultModSubdir = @"mods";
            entry.engineBadge = @"RE Switch 1 · 本机RomFS自动探测";
        }
        return;
    }

    if (isNxNative) {
        entry.defaultAdapter = LCMHModAdapterSwitchOverlay;
        entry.defaultModSubdir = @"mods/romfs";
        entry.engineBadge = @"DmIOS Switch · 自动 RomFS 覆盖";
    } else if (isMadeira || matchedPrefersSubfolder) {
        entry.defaultAdapter = LCMHModAdapterModSubfolder;
        if (entry.defaultModSubdir.length == 0) {
            entry.defaultModSubdir = probe.hasSniffedModDir ? probe.sniffedModSubdir : @"mods";
        }
        entry.engineBadge = isMadeira ? @"Madeira PC 移植 · 独立子目录" : @"PC/原生移植 · 独立子目录";
    } else if (!matchedKnownRule && probe.hasSniffedModDir && probe.sniffedModSubdir.length > 0) {
        entry.defaultAdapter = probe.sniffedAdapter;
        entry.defaultModSubdir = probe.sniffedModSubdir;
        entry.engineBadge = [NSString stringWithFormat:@"自动嗅探 · Documents/%@", probe.sniffedModSubdir];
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

    // Sort: Dedicated RE Engine / MHGU / Verified non-Switch ports first, then Switch overlay & generic
    [games sortUsingComparator:^NSComparisonResult(LCMHGameEntry *a, LCMHGameEntry *b) {
        NSInteger pa = (a.defaultAdapter == LCMHModAdapterMHRise || a.defaultAdapter == LCMHModAdapterREEngineNSW2) ? 0 :
                       (a.defaultAdapter == LCMHModAdapterMHGU) ? 1 :
                       (a.defaultAdapter == LCMHModAdapterModSubfolder) ? 2 :
                       (a.defaultNexusDomain.length > 0) ? 3 :
                       (a.defaultAdapter == LCMHModAdapterSwitchOverlay) ? 4 : 5;
        NSInteger pb = (b.defaultAdapter == LCMHModAdapterMHRise || b.defaultAdapter == LCMHModAdapterREEngineNSW2) ? 0 :
                       (b.defaultAdapter == LCMHModAdapterMHGU) ? 1 :
                       (b.defaultAdapter == LCMHModAdapterModSubfolder) ? 2 :
                       (b.defaultNexusDomain.length > 0) ? 3 :
                       (b.defaultAdapter == LCMHModAdapterSwitchOverlay) ? 4 : 5;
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
