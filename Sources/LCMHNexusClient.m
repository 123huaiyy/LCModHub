#import "LCMHNexusClient.h"
#import "LCMHCommon.h"

static NSString * const kLCMHNexusGraphQLEndpoint = @"https://api.nexusmods.com/v2/graphql";

@implementation LCMHNexusGameItem
@end

@implementation LCMHNexusRequirementItem
@end

@implementation LCMHNexusModItem
- (instancetype)init {
    self = [super init];
    if (self) {
        _requiredModNames = @[];
        _requirements = @[];
        _descriptionRequirementHints = @[];
        _compatBadgeText = @"";
        _compatReason = @"";
    }
    return self;
}
@end

@implementation LCMHNexusModFile
@end

static NSString *LCMHNexusStr(id val) {
    return [val isKindOfClass:NSString.class] ? (NSString *)val : @"";
}

static NSString *LCMHEscapeGraphQLString(NSString *s) {
    if (s.length == 0) return @"";
    NSMutableString *out = [NSMutableString stringWithCapacity:s.length + 8];
    for (NSUInteger i = 0; i < s.length; i++) {
        unichar c = [s characterAtIndex:i];
        if (c == '\\') [out appendString:@"\\\\"];
        else if (c == '"') [out appendString:@"\\\""];
        else if (c == '\n') [out appendString:@" "];
        else if (c == '\r') continue;
        else [out appendFormat:@"%C", c];
    }
    return out;
}

@interface LCMHNexusDownloadDelegateProxy : NSObject <NSURLSessionDownloadDelegate>
@property (nonatomic, copy) NSString *suggestedFileName;
@property (nonatomic, copy, nullable) void (^progressBlock)(double fraction, int64_t written, int64_t total);
@property (nonatomic, copy) void (^completionBlock)(NSURL * _Nullable localURL, NSError * _Nullable error);
@end

@implementation LCMHNexusDownloadDelegateProxy

- (void)URLSession:(NSURLSession *)session
      downloadTask:(NSURLSessionDownloadTask *)downloadTask
      didWriteData:(int64_t)bytesWritten
 totalBytesWritten:(int64_t)totalBytesWritten
totalBytesExpectedToWrite:(int64_t)totalBytesExpectedToWrite {
    if (!self.progressBlock) return;
    double frac = (totalBytesExpectedToWrite > 0) ? ((double)totalBytesWritten / (double)totalBytesExpectedToWrite) : 0.0;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.progressBlock) self.progressBlock(frac, totalBytesWritten, totalBytesExpectedToWrite);
    });
}

- (void)URLSession:(NSURLSession *)session
      downloadTask:(NSURLSessionDownloadTask *)downloadTask
didFinishDownloadingToURL:(NSURL *)location {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *baseName = self.suggestedFileName.length > 0 ? self.suggestedFileName : (downloadTask.response.suggestedFilename ?: @"mod_download.zip");
    NSString *ext = baseName.pathExtension;
    NSString *stem = LCMHSanitizeIdentifier(baseName.stringByDeletingPathExtension);
    NSString *finalName = ext.length > 0 ? [NSString stringWithFormat:@"%@_%@.%@", stem, [NSUUID.UUID.UUIDString substringToIndex:6], ext] : stem;
    NSURL *dest = [LCMHDownloadsDirectoryURL() URLByAppendingPathComponent:finalName];
    [fm removeItemAtURL:dest error:nil];
    NSError *mvErr = nil;
    BOOL ok = [fm moveItemAtURL:location toURL:dest error:&mvErr];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.completionBlock) {
            self.completionBlock(ok ? dest : nil, ok ? nil : mvErr);
            self.completionBlock = nil;
        }
    });
    [session finishTasksAndInvalidate];
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (!error) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.completionBlock) {
            self.completionBlock(nil, error);
            self.completionBlock = nil;
        }
    });
    [session finishTasksAndInvalidate];
}

@end

@interface LCMHNexusClient ()
@property (nonatomic, strong) NSURLSession *apiSession;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSArray *> *thunderstoreCache;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSDate *> *thunderstoreCacheDates;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *domainGameIdCache;
#if TARGET_OS_IPHONE
@property (nonatomic, strong) NSCache<NSString *, UIImage *> *thumbCache;
#endif
@end

@implementation LCMHNexusClient

+ (instancetype)sharedClient {
    static LCMHNexusClient *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[LCMHNexusClient alloc] init];
    });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
        cfg.timeoutIntervalForRequest = 25.0;
        cfg.timeoutIntervalForResource = 60.0;
        cfg.HTTPAdditionalHeaders = @{
            @"User-Agent": [NSString stringWithFormat:@"LCModHub/%@ (iOS)", LCMHVersionString],
            @"Accept": @"application/json"
        };
        _apiSession = [NSURLSession sessionWithConfiguration:cfg];
        _thunderstoreCache = [NSMutableDictionary dictionary];
        _thunderstoreCacheDates = [NSMutableDictionary dictionary];
        _domainGameIdCache = [@{
            @"stardewvalley": @1303,
            @"monsterhunterrise": @4095,
            @"rimworld": @424,
            @"slaythespire2": @8916,
            @"slaythespire": @2376,
            @"hollowknight": @2490,
            @"darkestdungeon": @804,
            @"oxygennotincluded": @2665,
            @"subnautica": @1155,
            @"hades": @3466,
            @"hades2": @6388,
            @"persona3reload": @6120,
            @"brotato": @4843,
            @"bindingofisaacrebirth": @1356,
            @"bayonetta3": @5115,
        } mutableCopy];

#if TARGET_OS_IPHONE
        _thumbCache = [NSCache new];
        _thumbCache.countLimit = 100;
        _thumbCache.totalCostLimit = 24 * 1024 * 1024;
#endif
    }
    return self;
}

#pragma mark - 3-Tier Smart Compatibility Engine

+ (BOOL)isManagedCSharpGameDomain:(nullable NSString *)gameDomain
                           gameId:(NSInteger)gameId
                           source:(LCMHWorkshopSource)source {
    NSString *d = (gameDomain ?: @"").lowercaseString;
    if (source == LCMHWorkshopSourceSteamWorkshop) {
        // Verified Steam AppIDs for managed C# / .NET games:
        // 294100 = RimWorld, 2868840 = Slay the Spire 2, 646570 = Slay the Spire,
        // 413150 = Stardew Valley, 367520 = Hollow Knight, 457140 = Oxygen Not Included, 264710 = Subnautica
        if (gameId == 294100 || gameId == 2868840 || gameId == 646570 || gameId == 413150 ||
            gameId == 367520 || gameId == 457140 || gameId == 264710) {
            return YES;
        }
    } else if (source == LCMHWorkshopSourceGameBanana) {
        // 6129 = Stardew Valley, 6136 = Hollow Knight
        if (gameId == 6129 || gameId == 6136 ||
            [d isEqualToString:@"6129"] || [d isEqualToString:@"6136"]) {
            return YES;
        }
    } else {
        // Verified NexusMods IDs: 424 = RimWorld, 8916 = Slay The Spire II,
        // 1303 = Stardew Valley, 2490 = Hollow Knight, 2665 = Oxygen Not Included, 1155 = Subnautica
        if (gameId == 424 || gameId == 8916 || gameId == 1303 || gameId == 2490 || gameId == 2665 || gameId == 1155) {
            return YES;
        }
    }
    NSArray<NSString *> *csharpDomains = @[
        @"rimworld",
        @"slaythespire2",
        @"slaythespireii",
        @"stardewvalley",
        @"hollowknight",
        @"hollowknightsilksong",
        @"oxygennotincluded",
        @"subnautica"
    ];
    for (NSString *dom in csharpDomains) {
        if ([d isEqualToString:dom] || [d containsString:dom]) {
            return YES;
        }
    }
    return NO;
}

static BOOL LCMHIsREEngineNSW2Target(LCMHModAdapterType adapter, NSString * _Nullable gameDomain) {
    if (adapter == LCMHModAdapterREEngineNSW2) return YES;
    NSString *d = (gameDomain ?: @"").lowercaseString;
    return [d isEqualToString:@"pragmata"];
}

static BOOL LCMHIsREEnginePakTarget(LCMHModAdapterType adapter, NSString * _Nullable gameDomain, NSInteger gameId, LCMHWorkshopSource source) {
    if (adapter == LCMHModAdapterMHRise || adapter == LCMHModAdapterREEngineNSW2) return YES;
    NSString *d = (gameDomain ?: @"").lowercaseString;
    if ([d isEqualToString:@"monsterhunterrise"] || [d isEqualToString:@"pragmata"]) return YES;
    if (source == LCMHWorkshopSourceNexus && gameId == 4095) return YES;
    if (source == LCMHWorkshopSourceGameBanana && gameId == 8898) return YES;
    return NO;
}

+ (void)evaluateCompatibilityForMod:(LCMHNexusModItem *)mod targetAdapter:(LCMHModAdapterType)adapter {
    NSString *title = (mod.name ?: @"").lowercaseString;
    NSString *summary = (mod.summary ?: @"").lowercaseString;
    NSString *cat = (mod.categoryName ?: @"").lowercaseString;
    NSString *combined = [NSString stringWithFormat:@"%@ %@ %@", title, summary, cat];

    BOOL isManagedCSharp = [self isManagedCSharpGameDomain:mod.gameDomain gameId:mod.gameId source:mod.source];
    BOOL isREEnginePak = LCMHIsREEnginePakTarget(adapter, mod.gameDomain, mod.gameId, mod.source);
    BOOL isREEngineNSW2 = LCMHIsREEngineNSW2Target(adapter, mod.gameDomain);

    // 1. Check explicit NexusMods required mods FIRST (highest accuracy!)
    NSArray<NSString *> *firstNativesNeedles = @[@"firstnatives", @"first natives", @"loose file loader"];
    NSArray<NSString *> *managedCSharpReqNeedles = @[@"harmony", @"hugslib", @"smapi", @"baselib"];
    NSArray<NSString *> *hardIncompatibleReqs = @[
        @"reframework", @"quest editor", @"script extender", @"skse", @"f4se", @"sfse",
        @"obse", @"nvse", @"bepinex", @"melonloader", @"ue4ss", @"red4ext", @"cyber engine tweaks",
        @"special k", @"reshade", @"stracker", @"dinput8", @"script hook", @"dll loader", @"asi loader",
        @"modthespire", @"basemod", @"native mod loader", @"direct2d", @"mhr overlay"
    ];

    NSMutableArray<NSString *> *hitHardReqs = [NSMutableArray array];
    NSMutableArray<NSString *> *hitFirstNativesReqs = [NSMutableArray array];
    NSMutableArray<NSString *> *hitManagedCSharpReqs = [NSMutableArray array];

    for (NSString *req in mod.requiredModNames) {
        NSString *rl = req.lowercaseString;

        // FirstNatives on RE Engine (MHRise / PRAGMATA): PC loose-file loader only -> bypassable via Switch KPKA .pak conversion!
        BOOL matchedFirstNatives = NO;
        if (isREEnginePak) {
            for (NSString *fn in firstNativesNeedles) {
                if ([rl containsString:fn]) {
                    [hitFirstNativesReqs addObject:req];
                    matchedFirstNatives = YES;
                    break;
                }
            }
        }
        if (matchedFirstNatives) continue;

        // Harmony / SMAPI / HugsLib / BaseLib on C#/.NET managed games -> NOT a Windows x64 native DLL!
        BOOL matchedManagedCSharp = NO;
        if (isManagedCSharp) {
            for (NSString *cs in managedCSharpReqNeedles) {
                if ([rl containsString:cs]) {
                    [hitManagedCSharpReqs addObject:req];
                    matchedManagedCSharp = YES;
                    break;
                }
            }
        }
        if (matchedManagedCSharp) continue;

        BOOL matchedHard = NO;
        for (NSString *bad in hardIncompatibleReqs) {
            if ([rl containsString:bad]) {
                [hitHardReqs addObject:req];
                matchedHard = YES;
                break;
            }
        }
        if (!matchedHard && !isREEnginePak && ([rl containsString:@"firstnatives"] || [rl containsString:@"first natives"])) {
            [hitHardReqs addObject:req];
            matchedHard = YES;
        }
        if (!matchedHard && !isManagedCSharp && [rl containsString:@"harmony"]) {
            [hitHardReqs addObject:req];
        }
    }

    if (hitHardReqs.count > 0) {
        mod.compatLevel = LCMHCompatIncompatible;
        mod.compatBadgeText = @"🔴 不可用";
        mod.compatReason = [NSString stringWithFormat:@"检测到 Windows PC 专属前置依赖：%@（iOS 无法加载 x64 DLL/脚本框架）。",
                            [hitHardReqs componentsJoinedByString:@"、"]];
        return;
    }

    // 2. Check explicit PC-only injectors / trainers / cheat tables in title/summary/category
    NSArray<NSString *> *hardPCKeywords = @[
        @"reframework", @"ref script", @"lua script", @".lua", @"dinput8", @"trainer",
        @"cheat table", @"cheat engine", @".ct ", @"reshade", @"enb preset", @"enb series",
        @"bepinex", @"melonloader", @"ue4ss", @"skse", @"f4se", @"red4ext", @"special k",
        @"fps unlocker", @"ultrawide fix", @"dlss", @"fsr 3", @"fsr3", @"direct2d",
        @"dps meter", @"damage meter", @"health bar overlay", @"auto-dango", @"auto dango",
        @"charm editor", @"item box editor", @"save editor", @"vortex extension", @"fluffy mod manager",
        @".exe", @".asi", @".msi"
    ];
    for (NSString *kw in hardPCKeywords) {
        if ([combined containsString:kw]) {
            // Exception: Switch native Forge/NRO mods on GameBanana
            if (mod.source == LCMHWorkshopSourceGameBanana && adapter == LCMHModAdapterMHGU && [combined containsString:@".nro"]) {
                continue;
            }
            mod.compatLevel = LCMHCompatIncompatible;
            mod.compatBadgeText = @"🔴 不可用";
            mod.compatReason = [NSString stringWithFormat:@"命中 Windows PC 专属工具/脚本特征（\"%@\"），iOS 端无法执行 x64 DLL/Lua/修改器。", kw];
            return;
        }
    }

    // For non-C# native games, .dll remains a strong Windows-only signal; for C#/.NET games it is relaxed below.
    NSString *managedCSharpKeywordHit = nil;
    if ([combined containsString:@".dll"]) {
        if (!isManagedCSharp) {
            mod.compatLevel = LCMHCompatIncompatible;
            mod.compatBadgeText = @"🔴 不可用";
            mod.compatReason = @"命中 Windows PC 专属工具/脚本特征（\".dll\"），iOS 端无法执行 x64 DLL/Lua/修改器。";
            return;
        }
        managedCSharpKeywordHit = @".dll";
    } else if (isManagedCSharp) {
        for (NSString *csKw in @[@"harmony", @"smapi", @"baselib", @"hugslib"]) {
            if ([combined containsString:csKw]) {
                managedCSharpKeywordHit = csKw;
                break;
            }
        }
    }

    // 3. Category check (Utilities / Tools / ReShade / Script)
    if ([cat containsString:@"reshade"] || [cat containsString:@"utilities"] || [cat containsString:@"tools"] ||
        [cat containsString:@"save games"] || [cat containsString:@"script"]) {
        if (isREEnginePak) {
            mod.compatLevel = LCMHCompatIncompatible;
            mod.compatBadgeText = @"🔴 不可用";
            mod.compatReason = [NSString stringWithFormat:@"分类为「%@」，通常为 PC 工具/着色器/脚本，Switch(nxnative) 无法直接运行。", mod.categoryName ?: @"工具"];
            return;
        }
        mod.compatLevel = LCMHCompatNeedsCheck;
        if (isManagedCSharp) {
            mod.compatBadgeText = @"🟡 C#托管·需JIT";
            mod.compatReason = [NSString stringWithFormat:@"分类为「%@」：该游戏支持 iOS JIT 运行跨平台 C# 托管 .dll，请展开文件列表确认不含 .exe/修改器后再安装。", mod.categoryName ?: @"工具"];
        } else {
            mod.compatBadgeText = @"🟡 需确认";
            mod.compatReason = [NSString stringWithFormat:@"分类为「%@」，请展开文件列表确认不含 .exe/.dll 后再安装。", mod.categoryName ?: @"工具"];
        }
        return;
    }

    // 4. FirstNatives downgrade on RE Engine (MHRise / PRAGMATA): Yellow advisory (NOT red, NOT hidden by filter!)
    BOOL mentionsFirstNatives = isREEnginePak && ([combined containsString:@"firstnatives"] || [combined containsString:@"first natives"]);
    if (hitFirstNativesReqs.count > 0 || mentionsFirstNatives) {
        mod.compatLevel = LCMHCompatNeedsCheck;
        mod.compatBadgeText = @"🟡 仅PC需·转PAK绕过";
        NSString *targetDesc = isREEngineNSW2 ? @"自动映射 natives/NSW2 并打包 KPKA .pak" : @"自动转 Switch .tex.28 并打包 KPKA .pak";
        if (hitFirstNativesReqs.count > 0) {
            mod.compatReason = [NSString stringWithFormat:@"仅 PC 需要，转 PAK 可绕过（检测到前置：%@）。该前置仅用于 PC 端加载松散文件，下载松散/Fluffy 版后由 LCModHub %@即可绕过生效！",
                                [hitFirstNativesReqs componentsJoinedByString:@"、"], targetDesc];
        } else {
            mod.compatReason = [NSString stringWithFormat:@"仅 PC 需要，转 PAK 可绕过（检测到 FirstNatives 说明）。下载松散/Fluffy 版后由 LCModHub %@即可绕过生效！", targetDesc];
        }
        return;
    }

    // 5. Relaxed C# managed .dll / Harmony advisory for RimWorld / Slay the Spire II / Stardew Valley / Hollow Knight / ONI
    if (isManagedCSharp && (hitManagedCSharpReqs.count > 0 || managedCSharpKeywordHit.length > 0)) {
        NSString *domLow = (mod.gameDomain ?: @"").lowercaseString;
        BOOL isInterpreterPort = [domLow isEqualToString:@"stardewvalley"] || mod.gameId == 1303 ||
                                 [domLow isEqualToString:@"slaythespire2"] || mod.gameId == 8916 ||
                                 (mod.source == LCMHWorkshopSourceSteamWorkshop && (mod.gameId == 413150 || mod.gameId == 2868840));
        mod.compatLevel = LCMHCompatNeedsCheck;
        mod.compatBadgeText = isInterpreterPort ? @"🟡 C#托管·免JIT" : @"🟡 C#托管·需JIT";
        if (hitManagedCSharpReqs.count > 0) {
            mod.compatReason = isInterpreterPort
                ? [NSString stringWithFormat:@"已放宽 C# 托管判定（前置：%@）：星露谷 (SVMono/SMAPI 4.5.2) 与 杀戮尖塔 2 (StS2Mono) 已内置 Mono 9 解释器 + Harmony，无需 JIT 即可直接加载跨平台 .NET 托管模组。",
                   [hitManagedCSharpReqs componentsJoinedByString:@"、"]]
                : [NSString stringWithFormat:@"已放宽 C# 托管判定（前置：%@）：边缘世界 / 缺氧 / 空洞骑士等支持运行跨平台 .NET IL 托管 .dll（非 Windows x64 原生 DLL），开启 JIT 后通常可用。",
                   [hitManagedCSharpReqs componentsJoinedByString:@"、"]];
        } else {
            mod.compatReason = isInterpreterPort
                ? [NSString stringWithFormat:@"已放宽 C# 托管判定（命中 \"%@\"）：SVMono / StS2Mono 内置 Mono 9 解释器 + AutoCompat，免 JIT 直接支持绝大多数跨平台 C# .dll 模组。", managedCSharpKeywordHit]
                : [NSString stringWithFormat:@"已放宽 C# 托管判定（命中 \"%@\"）：该游戏为 .NET/Mono/Godot C# 架构，托管 .dll 为跨平台 IL 字节码，iOS 开启 JIT 后通常可用（若内部调用 Win32 原生 API 则需实测）。",
                   managedCSharpKeywordHit];
        }
        return;
    }

    // 6. GameBanana MHGU (17088) or explicit Switch/NSW mods -> High probability compatible!
    if (mod.source == LCMHWorkshopSourceGameBanana && adapter == LCMHModAdapterMHGU) {
        mod.compatLevel = LCMHCompatLikelyCompatible;
        mod.compatBadgeText = @"🟢 原生可用";
        mod.compatReason = @"来自香蕉网 MHGU 专区（RomFS/贴图/Forge .nro），与 MHGURecomp 原生兼容！";
        return;
    }
    if ([combined containsString:@"switch"] || [combined containsString:@"nsw"] || [combined containsString:@"atmosphere"] || [combined containsString:@"romfs"]) {
        mod.compatLevel = LCMHCompatLikelyCompatible;
        mod.compatBadgeText = @"🟢 Switch原生";
        mod.compatReason = @"明确标注 Switch/RomFS/NSW，支持直接安装！";
        return;
    }

    // 7. Strong asset/data indicators
    NSArray<NSString *> *assetKeywords = @[
        @"armor", @"armour", @"layered", @"weapon", @"skin", @"texture", @"recolor", @"model",
        @"hair", @"face", @"outfit", @"costume", @"voice", @"music", @"bgm", @"sound", @"audio",
        @"longsword", @"greatsword", @"charge blade", @"switch axe", @"bow", @"dual blades",
        @"hammer", @"lance", @"gunlance", @"insect glaive", @"palico", @"palamute", @"mesh",
        @"character", @"npc", @"visual", @"graphics", @"clothing", @"portrait", @"sprite", @"ui",
        @"icon", @"translation", @"chinese", @"汉化", @"font", @"balance", @"class", @"dungeon",
        @"monster", @"retexture", @"hd ", @"4k", @"2k", @"hairstyle", @"body", @"fluffy",
        @"card", @"relic", @"potion", @"xml", @"colonist", @"pawn", @"crop", @"farm"
    ];
    BOOL isAsset = NO;
    for (NSString *kw in assetKeywords) {
        if ([combined containsString:kw]) { isAsset = YES; break; }
    }

    if (isREEnginePak) {
        if (isAsset || mod.source == LCMHWorkshopSourceGameBanana) {
            mod.compatLevel = LCMHCompatLikelyCompatible;
            mod.compatBadgeText = isREEngineNSW2 ? @"🟢 可转Switch2" : @"🟢 可转Switch";
            mod.compatReason = isREEngineNSW2
                ? @"外观/模型/贴图资产类且无 REFramework 依赖：下载 Fluffy/松散版（natives/STM）后由本工具自动映射 natives/NSW2、打包 KPKA .pak 并自动写入 env.txt！"
                : @"外观/模型/贴图/音效资产类且无 REFramework 依赖：下载松散版（Fluffy / natives/STM）后由本工具自动转 Switch .tex.28 并打包 .pak！";
        } else {
            mod.compatLevel = LCMHCompatNeedsCheck;
            mod.compatBadgeText = @"🟡 需确认";
            mod.compatReason = @"未明确标注资产/脚本类型：请点开文件列表优先选择 Fluffy / 松散文件版（不含 REFramework / Lua）。";
        }
        return;
    }

    if (isAsset || adapter == LCMHModAdapterGenericFolder || adapter == LCMHModAdapterModSubfolder) {
        if (isAsset) {
            mod.compatLevel = LCMHCompatLikelyCompatible;
            mod.compatBadgeText = @"🟢 大概率可用";
            mod.compatReason = isManagedCSharp
                ? @"资源/内容/数据类 Mod 且未检测到 Windows 原生程序前置，支持内置自动解压并按独立子目录无冲突部署。"
                : @"资源/贴图/立绘/数据类 Mod 且未检测到 PC 专属 DLL 注入前置，支持自动解压（ZIP/RAR/7Z）部署。";
        } else {
            mod.compatLevel = LCMHCompatNeedsCheck;
            mod.compatBadgeText = @"🟡 需确认";
            mod.compatReason = isManagedCSharp
                ? @"C# 游戏通用 Mod：请点开确认不含 Windows .exe/修改器（C# 托管 .dll 在 iOS JIT 下通常可用），支持内置解压 ZIP/RAR/7Z。"
                : @"通用 Mod：请点开查看文件后缀确认不含 Windows .exe/.dll，支持内置自动解压 ZIP/RAR/7Z。";
        }
        return;
    }

    mod.compatLevel = LCMHCompatNeedsCheck;
    mod.compatBadgeText = @"🟡 需确认";
    mod.compatReason = @"请展开文件列表核对具体内容（已内置自动解压 ZIP/RAR/7Z）。";
}

+ (void)evaluateCompatibilityForFile:(LCMHNexusModFile *)file targetAdapter:(LCMHModAdapterType)adapter {
    [self evaluateCompatibilityForFile:file targetAdapter:adapter gameDomain:nil gameId:0 source:LCMHWorkshopSourceNexus];
}

+ (void)evaluateCompatibilityForFile:(LCMHNexusModFile *)file
                       targetAdapter:(LCMHModAdapterType)adapter
                          gameDomain:(nullable NSString *)gameDomain
                              gameId:(NSInteger)gameId
                              source:(LCMHWorkshopSource)source {
    NSString *nameLow = [NSString stringWithFormat:@"%@ %@ %@", file.name ?: @"", file.uri ?: @"", file.fileDescription ?: @""].lowercaseString;
    NSString *ext = (file.uri.pathExtension.length ? file.uri.pathExtension : file.name.pathExtension).lowercaseString;

    BOOL isManagedCSharp = [self isManagedCSharpGameDomain:gameDomain gameId:gameId source:source];
    BOOL isREEnginePak = LCMHIsREEnginePakTarget(adapter, gameDomain, gameId, source);
    BOOL isREEngineNSW2 = LCMHIsREEngineNSW2Target(adapter, gameDomain);

    BOOL isHardBadExt = [@[@"exe", @"msi", @"bat", @"ct", @"lua", @"asi"] containsObject:ext] ||
                        (!isManagedCSharp && [ext isEqualToString:@"dll"]);
    BOOL isHardBadName = [nameLow containsString:@"reframework"] ||
                         [nameLow containsString:@"ref "] ||
                         [nameLow containsString:@".lua"] ||
                         [nameLow containsString:@"lua script"] ||
                         [nameLow containsString:@"luascript"] ||
                         [nameLow containsString:@"trainer"] ||
                         [nameLow containsString:@"dinput8"] ||
                         [nameLow containsString:@"reshade"] ||
                         [nameLow containsString:@"bepinex"] ||
                         [nameLow containsString:@"melonloader"];

    if (isHardBadExt || isHardBadName) {
        file.fileCompatLevel = LCMHCompatIncompatible;
        file.fileCompatNote = @"🔴 PC 专属脚本/程序，iOS 无法运行";
        return;
    }

    if (isManagedCSharp) {
        if ([ext isEqualToString:@"dll"]) {
            file.fileCompatLevel = LCMHCompatNeedsCheck;
            file.fileCompatNote = @"🟡 C# 托管程序集 (.DLL)，iOS JIT 环境通常可用";
            return;
        }
        if ([ext isEqualToString:@"pck"]) {
            file.fileCompatLevel = LCMHCompatLikelyCompatible;
            file.fileCompatNote = @"🟢 Godot 资源包 (.PCK)，点击下载导入";
            return;
        }
        if ([nameLow containsString:@"harmony"] || [nameLow containsString:@"smapi"] || [nameLow containsString:@".dll"]) {
            file.fileCompatLevel = LCMHCompatNeedsCheck;
            file.fileCompatNote = @"🟡 C# 托管 Mod (Harmony/.DLL)，iOS JIT 环境通常可用";
            return;
        }
    }

    if (isREEnginePak) {
        if ([nameLow containsString:@"switch"] || [nameLow containsString:@"nsw"]) {
            file.fileCompatLevel = LCMHCompatLikelyCompatible;
            file.fileCompatNote = @"🟢 Switch 原生版，一键直装";
            return;
        }
        if ([nameLow containsString:@"firstnatives"] || [nameLow containsString:@"first natives"]) {
            file.fileCompatLevel = LCMHCompatNeedsCheck;
            file.fileCompatNote = isREEngineNSW2
                ? @"🟡 仅 PC 需要 FirstNatives，转 PAK 可绕过（支持自动映射 NSW2）"
                : @"🟡 仅 PC 需要 FirstNatives，转 PAK 可绕过（支持自动转 Switch）";
            return;
        }
        if ([nameLow containsString:@"fluffy"] || [nameLow containsString:@"loose"] || [nameLow containsString:@"natives"]) {
            file.fileCompatLevel = LCMHCompatLikelyCompatible;
            file.fileCompatNote = isREEngineNSW2
                ? @"🟢 Fluffy/松散版，支持自动映射 NSW2 + 打包 PAK"
                : @"🟢 Fluffy/松散版，完美支持自动转 Switch";
            return;
        }
        if ([nameLow containsString:@"pak"] && ![nameLow containsString:@"switch"] && ![nameLow containsString:@"nsw"]) {
            file.fileCompatLevel = LCMHCompatNeedsCheck;
            file.fileCompatNote = isREEngineNSW2
                ? @"🟡 PC PAK 版可能无法命中 NSW2 路径，优先选 Fluffy 松散版"
                : @"🟡 PC PAK 版可能无法被 Switch 识别，优先选 Fluffy 松散版";
            return;
        }
    }

    if ([@[@"zip", @"rar", @"7z", @"tar", @"gz", @"xz", @"pak", @"nro", @"txt"] containsObject:ext]) {
        file.fileCompatLevel = LCMHCompatLikelyCompatible;
        file.fileCompatNote = [NSString stringWithFormat:@"🟢 内置直接解压 .%@", ext.uppercaseString];
    } else {
        file.fileCompatLevel = LCMHCompatNeedsCheck;
        file.fileCompatNote = @"🟡 点击下载后自动识别导入";
    }
}

#pragma mark - NexusMods GraphQL v2

- (void)postGraphQLQuery:(NSString *)query
              completion:(void (^)(NSDictionary * _Nullable dataDict, NSError * _Nullable error))completion {
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:kLCMHNexusGraphQLEndpoint]];
    req.HTTPMethod = @"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{@"query": query} options:0 error:nil];

    [[self.apiSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err || !data) {
                completion(nil, err ?: [NSError errorWithDomain:@"LCMHNexus" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"无法连接 NexusMods 服务器，请检查网络或代理"}]);
                return;
            }
            NSHTTPURLResponse *http = (NSHTTPURLResponse *)resp;
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if (![json isKindOfClass:NSDictionary.class]) {
                NSError *e = [NSError errorWithDomain:@"LCMHNexus" code:http.statusCode userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"N网返回异常 (HTTP %ld)", (long)http.statusCode]}];
                completion(nil, e);
                return;
            }
            NSDictionary *d = [json[@"data"] isKindOfClass:NSDictionary.class] ? json[@"data"] : nil;
            if (!d) {
                NSArray *errs = [json[@"errors"] isKindOfClass:NSArray.class] ? json[@"errors"] : nil;
                NSString *msg = [errs.firstObject isKindOfClass:NSDictionary.class] ? LCMHNexusStr(errs.firstObject[@"message"]) : @"N网查询返回空数据";
                NSError *e = [NSError errorWithDomain:@"LCMHNexus" code:http.statusCode userInfo:@{NSLocalizedDescriptionKey: msg.length ? msg : @"N网查询失败"}];
                completion(nil, e);
                return;
            }
            completion(d, nil);
        });
    }] resume];
}

- (void)searchGamesWithKeyword:(NSString *)keyword
                    completion:(void (^)(NSArray<LCMHNexusGameItem *> * _Nullable, NSError * _Nullable))completion {
    NSString *trimmed = [keyword stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *filterPart = trimmed.length > 0
        ? [NSString stringWithFormat:@"filter: { name: [{ value: \"%@\", op: WILDCARD }] }, ", LCMHEscapeGraphQLString(trimmed)]
        : @"";
    NSString *q = [NSString stringWithFormat:@"{ games(%@count: 25) { nodes { id domainName name modCount } } }", filterPart];

    [self postGraphQLQuery:q completion:^(NSDictionary *dataDict, NSError *error) {
        if (error || !dataDict) { completion(nil, error); return; }
        NSArray *nodes = [dataDict[@"games"][@"nodes"] isKindOfClass:NSArray.class] ? dataDict[@"games"][@"nodes"] : @[];
        NSMutableArray<LCMHNexusGameItem *> *out = [NSMutableArray arrayWithCapacity:nodes.count];
        for (id obj in nodes) {
            if (![obj isKindOfClass:NSDictionary.class]) continue;
            LCMHNexusGameItem *g = [LCMHNexusGameItem new];
            g.source = LCMHWorkshopSourceNexus;
            g.gameId = [obj[@"id"] integerValue];
            g.domainName = LCMHNexusStr(obj[@"domainName"]);
            g.name = LCMHNexusStr(obj[@"name"]);
            g.modCount = [obj[@"modCount"] integerValue];
            if (g.domainName.length > 0) [out addObject:g];
        }
        [out sortUsingComparator:^NSComparisonResult(LCMHNexusGameItem *a, LCMHNexusGameItem *b) {
            if (a.modCount != b.modCount) return a.modCount > b.modCount ? NSOrderedAscending : NSOrderedDescending;
            return [a.name localizedStandardCompare:b.name];
        }];
        completion(out, nil);
    }];
}

- (void)fetchModsForDomain:(NSString *)gameDomain
                   keyword:(nullable NSString *)keyword
                  sortMode:(LCMHNexusSortMode)sortMode
             targetAdapter:(LCMHModAdapterType)adapter
                    offset:(NSInteger)offset
                     count:(NSInteger)count
                completion:(void (^)(NSArray<LCMHNexusModItem *> * _Nullable, NSInteger, NSError * _Nullable))completion {
    if (gameDomain.length == 0) {
        completion(@[], 0, nil);
        return;
    }

    NSString *trimmed = [keyword stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    // Direct Nexus Mod ID or URL shortcut (e.g. "3753" or "https://www.nexusmods.com/stardewvalley/mods/3753")
    if (trimmed.length > 0 && offset == 0) {
        NSInteger directId = 0;
        NSString *directDomain = gameDomain;
        NSRegularExpression *pureDigits = [NSRegularExpression regularExpressionWithPattern:@"^\\d{1,8}$" options:0 error:nil];
        if ([pureDigits firstMatchInString:trimmed options:0 range:NSMakeRange(0, trimmed.length)]) {
            directId = trimmed.integerValue;
        } else {
            NSRegularExpression *urlRx = [NSRegularExpression regularExpressionWithPattern:@"nexusmods\\.com/([a-z0-9_-]+)/mods/(\\d+)" options:NSRegularExpressionCaseInsensitive error:nil];
            NSTextCheckingResult *m = [urlRx firstMatchInString:trimmed options:0 range:NSMakeRange(0, trimmed.length)];
            if (m) {
                directDomain = [trimmed substringWithRange:[m rangeAtIndex:1]];
                directId = [[trimmed substringWithRange:[m rangeAtIndex:2]] integerValue];
            }
        }
        if (directId > 0) {
            [self fetchModDetailsForDomain:directDomain gameId:0 modId:directId targetAdapter:adapter completion:^(LCMHNexusModItem *modItem, NSError *error) {
                if (modItem) completion(@[modItem], 1, nil);
                else completion(@[], 0, error);
            }];
            return;
        }
    }

    NSString *nameFilter = trimmed.length > 0
        ? [NSString stringWithFormat:@", name: [{ value: \"%@\", op: WILDCARD }]", LCMHEscapeGraphQLString(trimmed)]
        : @"";

    NSString *sortField = @"endorsements";
    if (sortMode == LCMHNexusSortDownloads) sortField = @"downloads";
    else if (sortMode == LCMHNexusSortUpdated) sortField = @"updatedAt";

    // Fetch modCategory & full modRequirements live for high-precision 3-tier compatibility & prerequisite guidance!
    NSString *q = [NSString stringWithFormat:
        @"{ mods(filter: { gameDomainName: [{ value: \"%@\", op: EQUALS }]%@ }, sort: [{ %@: { direction: DESC } }], count: %ld, offset: %ld) { totalCount nodes { modId gameId name version summary author pictureUrl endorsements downloads updatedAt game { domainName } modCategory { name } modRequirements { nexusRequirements { nodes { modId modName notes externalRequirement url gameId } } } } } }",
        LCMHEscapeGraphQLString(gameDomain),
        nameFilter,
        sortField,
        (long)MAX(1, MIN(count, 40)),
        (long)MAX(0, offset)];

    [self postGraphQLQuery:q completion:^(NSDictionary *dataDict, NSError *error) {
        if (error || !dataDict) {
            completion(nil, 0, error);
            return;
        }
        NSDictionary *modsObj = [dataDict[@"mods"] isKindOfClass:NSDictionary.class] ? dataDict[@"mods"] : nil;
        NSInteger total = [modsObj[@"totalCount"] integerValue];
        NSArray *nodes = [modsObj[@"nodes"] isKindOfClass:NSArray.class] ? modsObj[@"nodes"] : @[];
        NSMutableArray<LCMHNexusModItem *> *items = [NSMutableArray arrayWithCapacity:nodes.count];
        for (id obj in nodes) {
            if (![obj isKindOfClass:NSDictionary.class]) continue;
            LCMHNexusModItem *m = [self parseNexusModNode:obj fallbackDomain:gameDomain targetAdapter:adapter];
            if (m && m.modId > 0) {
                if (m.gameId > 0 && m.gameDomain.length > 0) {
                    self.domainGameIdCache[m.gameDomain.lowercaseString] = @(m.gameId);
                }
                [items addObject:m];
            }
        }
        completion(items, total, nil);
    }];
}

- (LCMHNexusModItem *)parseNexusModNode:(NSDictionary *)obj
                         fallbackDomain:(nullable NSString *)fallbackDomain
                          targetAdapter:(LCMHModAdapterType)adapter {
    LCMHNexusModItem *m = [LCMHNexusModItem new];
    m.source = LCMHWorkshopSourceNexus;
    m.modId = [obj[@"modId"] integerValue];
    m.gameId = [obj[@"gameId"] integerValue];
    NSDictionary *gObj = [obj[@"game"] isKindOfClass:NSDictionary.class] ? obj[@"game"] : nil;
    NSString *dom = LCMHNexusStr(gObj[@"domainName"]);
    m.gameDomain = dom.length > 0 ? dom : (fallbackDomain ?: @"");
    m.name = LCMHNexusStr(obj[@"name"]);
    m.summary = LCMHNexusStr(obj[@"summary"]);
    m.latestVersion = LCMHNexusStr(obj[@"version"]);
    m.author = LCMHNexusStr(obj[@"author"]);
    NSDictionary *catObj = [obj[@"modCategory"] isKindOfClass:NSDictionary.class] ? obj[@"modCategory"] : nil;
    m.categoryName = catObj ? LCMHNexusStr(catObj[@"name"]) : nil;

    NSMutableArray<NSString *> *reqNames = [NSMutableArray array];
    NSMutableArray<LCMHNexusRequirementItem *> *reqItems = [NSMutableArray array];
    NSMutableSet<NSString *> *seenReqKeys = [NSMutableSet set];

    NSDictionary *reqRoot = [obj[@"modRequirements"] isKindOfClass:NSDictionary.class] ? obj[@"modRequirements"] : nil;
    NSDictionary *nexReqs = [reqRoot[@"nexusRequirements"] isKindOfClass:NSDictionary.class] ? reqRoot[@"nexusRequirements"] : nil;
    NSArray *reqNodes = [nexReqs[@"nodes"] isKindOfClass:NSArray.class] ? nexReqs[@"nodes"] : nil;
    for (id rn in reqNodes) {
        if (![rn isKindOfClass:NSDictionary.class]) continue;
        NSString *rmn = [LCMHNexusStr(rn[@"modName"]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (rmn.length == 0) continue;
        [reqNames addObject:rmn];
        LCMHNexusRequirementItem *ri = [LCMHNexusRequirementItem new];
        id rawId = rn[@"modId"];
        if ([rawId isKindOfClass:NSNumber.class]) ri.modId = [rawId integerValue];
        else if ([rawId isKindOfClass:NSString.class]) ri.modId = [(NSString *)rawId integerValue];
        id rawGid = rn[@"gameId"];
        if ([rawGid isKindOfClass:NSNumber.class]) ri.gameId = [rawGid integerValue];
        else if ([rawGid isKindOfClass:NSString.class]) ri.gameId = [(NSString *)rawGid integerValue];
        if (ri.gameId <= 0) ri.gameId = m.gameId;
        ri.gameDomain = m.gameDomain;
        ri.modName = rmn;
        NSString *notes = [LCMHNexusStr(rn[@"notes"]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        ri.notes = notes.length > 0 ? notes : nil;
        ri.externalRequirement = [rn[@"externalRequirement"] boolValue];
        NSString *rurl = [LCMHNexusStr(rn[@"url"]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (rurl.length > 0) {
            ri.url = rurl;
        } else if (!ri.externalRequirement && ri.modId > 0 && m.gameDomain.length > 0) {
            ri.url = [NSString stringWithFormat:@"https://www.nexusmods.com/%@/mods/%ld", m.gameDomain, (long)ri.modId];
        }
        ri.fromDescription = NO;
        NSString *dedupKey = (ri.modId > 0 && !ri.externalRequirement)
            ? [NSString stringWithFormat:@"id:%ld", (long)ri.modId]
            : [NSString stringWithFormat:@"name:%@", rmn.lowercaseString];
        if (![seenReqKeys containsObject:dedupKey]) {
            [seenReqKeys addObject:dedupKey];
            [reqItems addObject:ri];
        }
    }

    NSString *rawDesc = LCMHNexusStr(obj[@"description"]);
    if (rawDesc.length > 0) {
        NSString *formatted = [LCMHNexusClient formatModDescription:rawDesc];
        m.fullDescription = formatted;
        m.descriptionRequirementHints = [LCMHNexusClient extractRequirementHintsFromFormattedDescription:formatted];

        NSArray<LCMHNexusRequirementItem *> *descLinks = [LCMHNexusClient extractDescriptionLinkedRequirements:rawDesc
                                                                                                 defaultDomain:m.gameDomain
                                                                                                 defaultGameId:m.gameId
                                                                                                  excludeModId:m.modId];
        for (LCMHNexusRequirementItem *dl in descLinks) {
            NSString *dedupKey = [NSString stringWithFormat:@"id:%ld", (long)dl.modId];
            if (![seenReqKeys containsObject:dedupKey]) {
                [seenReqKeys addObject:dedupKey];
                [reqItems addObject:dl];
            }
        }
    }

    m.requiredModNames = reqNames;
    m.requirements = reqItems;

    NSString *pic = LCMHNexusStr(obj[@"pictureUrl"]);
    m.pictureUrl = pic.length > 0 ? pic : nil;
    m.profileUrl = [NSString stringWithFormat:@"https://www.nexusmods.com/%@/mods/%ld", m.gameDomain, (long)m.modId];
    m.endorsements = [obj[@"endorsements"] integerValue];
    m.downloads = [obj[@"downloads"] integerValue];
    m.updatedAt = LCMHNexusStr(obj[@"updatedAt"]);
    [LCMHNexusClient evaluateCompatibilityForMod:m targetAdapter:adapter];
    return m;
}

- (void)resolveGameIdForDomain:(nullable NSString *)gameDomain
                providedGameId:(NSInteger)gameId
                    completion:(void (^)(NSInteger resolvedGameId))completion {
    if (gameId > 0) {
        if (gameDomain.length > 0) self.domainGameIdCache[gameDomain.lowercaseString] = @(gameId);
        completion(gameId);
        return;
    }
    NSString *dom = [gameDomain ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
    if (dom.length == 0) { completion(0); return; }
    NSNumber *cached = self.domainGameIdCache[dom];
    if (cached && cached.integerValue > 0) {
        completion(cached.integerValue);
        return;
    }
    NSString *q = [NSString stringWithFormat:
        @"{ games(filter: { domainName: [{ value: \"%@\", op: EQUALS }] }, count: 1) { nodes { id domainName } } }",
        LCMHEscapeGraphQLString(dom)];
    [self postGraphQLQuery:q completion:^(NSDictionary *dataDict, NSError *error) {
        NSArray *nodes = [dataDict[@"games"][@"nodes"] isKindOfClass:NSArray.class] ? dataDict[@"games"][@"nodes"] : nil;
        NSDictionary *first = [nodes.firstObject isKindOfClass:NSDictionary.class] ? nodes.firstObject : nil;
        NSInteger gid = first ? [first[@"id"] integerValue] : 0;
        if (gid > 0) self.domainGameIdCache[dom] = @(gid);
        completion(gid);
    }];
}

- (void)fetchModDetailsForDomain:(nullable NSString *)gameDomain
                          gameId:(NSInteger)gameId
                           modId:(NSInteger)modId
                   targetAdapter:(LCMHModAdapterType)adapter
                      completion:(void (^)(LCMHNexusModItem * _Nullable, NSError * _Nullable))completion {
    if (modId <= 0) {
        completion(nil, [NSError errorWithDomain:@"LCMHNexus" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"无效的 Mod ID"}]);
        return;
    }
    [self resolveGameIdForDomain:gameDomain providedGameId:gameId completion:^(NSInteger resolvedGid) {
        if (resolvedGid <= 0) {
            completion(nil, [NSError errorWithDomain:@"LCMHNexus" code:-2 userInfo:@{NSLocalizedDescriptionKey: @"无法识别该游戏的 NexusMods ID"}]);
            return;
        }
        NSString *q = [NSString stringWithFormat:
            @"{ mods(filter: { gameId: [{ value: \"%ld\", op: EQUALS }], modId: [{ value: \"%ld\", op: EQUALS }] }, count: 1) { nodes { modId gameId name version summary description author pictureUrl endorsements downloads updatedAt game { domainName } modCategory { name } modRequirements { nexusRequirements { nodes { modId modName notes externalRequirement url gameId } } } } } }",
            (long)resolvedGid, (long)modId];
        [self postGraphQLQuery:q completion:^(NSDictionary *dataDict, NSError *error) {
            if (error || !dataDict) { completion(nil, error); return; }
            NSArray *nodes = [dataDict[@"mods"][@"nodes"] isKindOfClass:NSArray.class] ? dataDict[@"mods"][@"nodes"] : nil;
            NSDictionary *first = [nodes.firstObject isKindOfClass:NSDictionary.class] ? nodes.firstObject : nil;
            if (!first) {
                completion(nil, [NSError errorWithDomain:@"LCMHNexus" code:404 userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"未找到 Nexus Mod #%ld", (long)modId]}]);
                return;
            }
            LCMHNexusModItem *parsed = [self parseNexusModNode:first fallbackDomain:gameDomain targetAdapter:adapter];
            completion(parsed, nil);
        }];
    }];
}

- (void)fetchFilesForModId:(NSInteger)modId
                    gameId:(NSInteger)gameId
                gameDomain:(nullable NSString *)gameDomain
             targetAdapter:(LCMHModAdapterType)adapter
                completion:(void (^)(NSArray<LCMHNexusModFile *> * _Nullable, NSError * _Nullable))completion {
    NSString *q = [NSString stringWithFormat:
        @"{ modFiles(modId: %ld, gameId: %ld) { fileId name version sizeInBytes category description uri } }",
        (long)modId, (long)gameId];

    [self postGraphQLQuery:q completion:^(NSDictionary *dataDict, NSError *error) {
        if (error || !dataDict) {
            completion(nil, error);
            return;
        }
        NSArray *arr = [dataDict[@"modFiles"] isKindOfClass:NSArray.class] ? dataDict[@"modFiles"] : @[];
        NSMutableArray<LCMHNexusModFile *> *files = [NSMutableArray arrayWithCapacity:arr.count];
        for (id obj in arr) {
            if (![obj isKindOfClass:NSDictionary.class]) continue;
            NSString *cat = LCMHNexusStr(obj[@"category"]).uppercaseString;
            if ([cat isEqualToString:@"REMOVED"] || [cat isEqualToString:@"DELETED"]) continue;
            LCMHNexusModFile *f = [LCMHNexusModFile new];
            f.fileId = [obj[@"fileId"] integerValue];
            f.name = LCMHNexusStr(obj[@"name"]);
            f.version = LCMHNexusStr(obj[@"version"]);
            f.category = cat;
            f.fileDescription = LCMHNexusStr(obj[@"description"]);
            f.uri = LCMHNexusStr(obj[@"uri"]);
            id sz = obj[@"sizeInBytes"];
            if ([sz isKindOfClass:NSNumber.class]) f.sizeInBytes = [sz unsignedLongLongValue];
            else if ([sz isKindOfClass:NSString.class]) f.sizeInBytes = (uint64_t)[(NSString *)sz longLongValue];
            [LCMHNexusClient evaluateCompatibilityForFile:f
                                            targetAdapter:adapter
                                               gameDomain:gameDomain
                                                   gameId:gameId
                                                   source:LCMHWorkshopSourceNexus];
            if (f.fileId > 0) [files addObject:f];
        }

        NSDictionary<NSString *, NSNumber *> *order = @{
            @"MAIN": @0, @"UPDATE": @1, @"OPTIONAL": @2, @"MISCELLANEOUS": @3, @"OLD_VERSION": @4, @"ARCHIVED": @5
        };
        [files sortUsingComparator:^NSComparisonResult(LCMHNexusModFile *a, LCMHNexusModFile *b) {
            NSInteger ra = order[a.category] ? order[a.category].integerValue : 6;
            NSInteger rb = order[b.category] ? order[b.category].integerValue : 6;
            if (ra != rb) return ra < rb ? NSOrderedAscending : NSOrderedDescending;
            return a.fileId > b.fileId ? NSOrderedAscending : NSOrderedDescending;
        }];
        completion(files, nil);
    }];
}

- (void)fetchDirectDownloadURLForDomain:(NSString *)gameDomain
                                  modId:(NSInteger)modId
                                 fileId:(NSInteger)fileId
                                 apiKey:(NSString *)apiKey
                             completion:(void (^)(NSURL * _Nullable, NSError * _Nullable))completion {
    NSString *urlStr = [NSString stringWithFormat:@"https://api.nexusmods.com/v1/games/%@/mods/%ld/files/%ld/download_link.json",
                        gameDomain, (long)modId, (long)fileId];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlStr]];
    [req setValue:apiKey forHTTPHeaderField:@"apikey"];

    [[self.apiSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err || !data) { completion(nil, err); return; }
            NSHTTPURLResponse *http = (NSHTTPURLResponse *)resp;
            if (http.statusCode != 200) {
                completion(nil, [NSError errorWithDomain:@"LCMHNexusAPI" code:http.statusCode userInfo:@{NSLocalizedDescriptionKey: @"切换内置浏览器下载"}]);
                return;
            }
            id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([json isKindOfClass:NSArray.class] && [(NSArray *)json count] > 0) {
                NSDictionary *first = [(NSArray *)json firstObject];
                NSString *uri = [first isKindOfClass:NSDictionary.class] ? LCMHNexusStr(first[@"URI"]) : @"";
                NSURL *dl = uri.length > 0 ? [NSURL URLWithString:uri] : nil;
                completion(dl, dl ? nil : [NSError errorWithDomain:@"LCMHNexusAPI" code:-2 userInfo:@{NSLocalizedDescriptionKey: @"无效直链"}]);
                return;
            }
            completion(nil, [NSError errorWithDomain:@"LCMHNexusAPI" code:-3 userInfo:@{NSLocalizedDescriptionKey: @"解析失败"}]);
        });
    }] resume];
}

- (void)fetchPictureURLForDomain:(NSString *)gameDomain
                           modId:(NSInteger)modId
                      completion:(void (^)(NSString * _Nullable))completion {
    if (gameDomain.length == 0 || modId <= 0) {
        if (completion) completion(nil);
        return;
    }
    [self resolveGameIdForDomain:gameDomain providedGameId:0 completion:^(NSInteger gid) {
        if (gid <= 0) {
            if (completion) completion(nil);
            return;
        }
        NSString *q = [NSString stringWithFormat:
            @"{ mods(filter: { gameId: [{ value: \"%ld\", op: EQUALS }], modId: [{ value: \"%ld\", op: EQUALS }] }, count: 1) { nodes { pictureUrl } } }",
            (long)gid, (long)modId];
        [self postGraphQLQuery:q completion:^(NSDictionary *dataDict, NSError *error) {
            NSArray *nodes = [dataDict[@"mods"][@"nodes"] isKindOfClass:NSArray.class] ? dataDict[@"mods"][@"nodes"] : nil;
            NSDictionary *first = [nodes.firstObject isKindOfClass:NSDictionary.class] ? nodes.firstObject : nil;
            NSString *pic = first ? LCMHNexusStr(first[@"pictureUrl"]) : @"";
            if (completion) completion(pic.length > 0 ? pic : nil);
        }];
    }];
}

#pragma mark - Mod Description & Prerequisite Parsing

static NSString *LCMHDecodeHTMLEntities(NSString *input) {
    if (input.length == 0) return @"";
    NSMutableString *s = [input mutableCopy];
    [s replaceOccurrencesOfString:@"&nbsp;" withString:@" " options:NSCaseInsensitiveSearch range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@"&quot;" withString:@"\"" options:NSCaseInsensitiveSearch range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@"&#39;" withString:@"'" options:0 range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@"&apos;" withString:@"'" options:NSCaseInsensitiveSearch range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@"&lt;" withString:@"<" options:NSCaseInsensitiveSearch range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@"&gt;" withString:@">" options:NSCaseInsensitiveSearch range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@"&amp;" withString:@"&" options:NSCaseInsensitiveSearch range:NSMakeRange(0, s.length)];

    NSRegularExpression *numRx = [NSRegularExpression regularExpressionWithPattern:@"&#(x[0-9a-fA-F]+|[0-9]+);" options:0 error:nil];
    NSArray<NSTextCheckingResult *> *matches = [numRx matchesInString:s options:0 range:NSMakeRange(0, s.length)];
    for (NSTextCheckingResult *m in [matches reverseObjectEnumerator]) {
        NSString *code = [s substringWithRange:[m rangeAtIndex:1]];
        unsigned long cp = 0;
        if ([code.lowercaseString hasPrefix:@"x"]) {
            cp = strtoul([code substringFromIndex:1].UTF8String, NULL, 16);
        } else {
            cp = strtoul(code.UTF8String, NULL, 10);
        }
        if (cp >= 32 && cp <= 0x10FFFF) {
            uint32_t scalar = (uint32_t)cp;
            NSString *ch = [[NSString alloc] initWithBytes:&scalar length:sizeof(scalar) encoding:NSUTF32LittleEndianStringEncoding];
            if (ch.length > 0) [s replaceCharactersInRange:m.range withString:ch];
        }
    }
    return s;
}

static void LCMHRegexReplace(NSMutableString *s, NSString *pattern, NSString *templ, NSRegularExpressionOptions opts) {
    NSRegularExpression *rx = [NSRegularExpression regularExpressionWithPattern:pattern options:opts error:nil];
    if (!rx) return;
    [rx replaceMatchesInString:s options:0 range:NSMakeRange(0, s.length) withTemplate:templ];
}

+ (NSString *)formatModDescription:(nullable NSString *)rawText {
    if (rawText.length == 0) return @"";
    NSMutableString *s = [rawText mutableCopy];
    [s replaceOccurrencesOfString:@"\r\n" withString:@"\n" options:0 range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@"\r" withString:@"\n" options:0 range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@"\uFEFF" withString:@"" options:0 range:NSMakeRange(0, s.length)];

    // HTML line breaks & block separators
    LCMHRegexReplace(s, @"<br\\s*/?>", @"\n", NSRegularExpressionCaseInsensitive);
    LCMHRegexReplace(s, @"</(p|div|h[1-6]|tr|blockquote)>", @"\n", NSRegularExpressionCaseInsensitive);
    LCMHRegexReplace(s, @"<li[^>]*>", @"\n• ", NSRegularExpressionCaseInsensitive);
    LCMHRegexReplace(s, @"<hr\\s*/?>", @"\n──────────\n", NSRegularExpressionCaseInsensitive);
    LCMHRegexReplace(s, @"<a\\s+[^>]*href=[\"']([^\"']+)[\"'][^>]*>(.*?)</a>", @"$2", NSRegularExpressionCaseInsensitive | NSRegularExpressionDotMatchesLineSeparators);

    // Strip embedded images & videos (keep text readable)
    LCMHRegexReplace(s, @"\\[img[^\\]]*\\].*?\\[/img\\]", @"", NSRegularExpressionCaseInsensitive | NSRegularExpressionDotMatchesLineSeparators);
    LCMHRegexReplace(s, @"\\[youtube[^\\]]*\\].*?\\[/youtube\\]", @"[视频链接]", NSRegularExpressionCaseInsensitive | NSRegularExpressionDotMatchesLineSeparators);

    // Preserve BBCode link labels; if empty label, omit clutter or keep clean text
    LCMHRegexReplace(s, @"\\[url=([^\\]]+)\\](.*?)\\[/url\\]", @"$2", NSRegularExpressionCaseInsensitive | NSRegularExpressionDotMatchesLineSeparators);
    LCMHRegexReplace(s, @"\\[url\\](.*?)\\[/url\\]", @"$1", NSRegularExpressionCaseInsensitive | NSRegularExpressionDotMatchesLineSeparators);

    // List items, dividers & headings
    LCMHRegexReplace(s, @"\\[\\*\\]", @"\n• ", 0);
    LCMHRegexReplace(s, @"\\[line\\]", @"\n──────────\n", NSRegularExpressionCaseInsensitive);
    LCMHRegexReplace(s, @"\\[heading\\](.*?)\\[/heading\\]", @"\n【$1】\n", NSRegularExpressionCaseInsensitive | NSRegularExpressionDotMatchesLineSeparators);
    LCMHRegexReplace(s, @"\\[spoiler\\]", @"\n[折叠内容]\n", NSRegularExpressionCaseInsensitive);
    LCMHRegexReplace(s, @"\\[/spoiler\\]", @"\n", NSRegularExpressionCaseInsensitive);

    // Strip remaining BBCode formatting tags (repeat twice for nested tags)
    NSString *bbTagPattern = @"\\[/?(b|i|u|s|center|left|right|color|size|font|list|quote|code|indent|table|tr|td|th|heading|img|url)[^\\]]*\\]";
    LCMHRegexReplace(s, bbTagPattern, @"", NSRegularExpressionCaseInsensitive);
    LCMHRegexReplace(s, bbTagPattern, @"", NSRegularExpressionCaseInsensitive);

    // Strip remaining HTML tags
    LCMHRegexReplace(s, @"<[^>]+>", @"", 0);

    // Decode HTML entities
    s = [LCMHDecodeHTMLEntities(s) mutableCopy];

    // Normalize line whitespace and collapse excessive blank lines
    NSArray<NSString *> *rawLines = [s componentsSeparatedByString:@"\n"];
    NSMutableArray<NSString *> *cleanLines = [NSMutableArray arrayWithCapacity:rawLines.count];
    NSInteger consecutiveBlanks = 0;
    for (NSString *line in rawLines) {
        NSString *t = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (t.length == 0) {
            consecutiveBlanks++;
            if (consecutiveBlanks <= 1 && cleanLines.count > 0) {
                [cleanLines addObject:@""];
            }
        } else {
            consecutiveBlanks = 0;
            [cleanLines addObject:t];
        }
    }
    while (cleanLines.count > 0 && cleanLines.lastObject.length == 0) {
        [cleanLines removeLastObject];
    }
    return [cleanLines componentsJoinedByString:@"\n"];
}

+ (NSArray<LCMHNexusRequirementItem *> *)extractDescriptionLinkedRequirements:(nullable NSString *)rawText
                                                                defaultDomain:(nullable NSString *)defaultDomain
                                                                defaultGameId:(NSInteger)defaultGameId
                                                                 excludeModId:(NSInteger)excludeModId {
    if (rawText.length == 0) return @[];
    NSMutableArray<LCMHNexusRequirementItem *> *out = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];

    void (^recordMatch)(NSString *, NSInteger, NSString *) = ^(NSString *dom, NSInteger mid, NSString *label) {
        if (mid <= 0 || mid == excludeModId) return;
        NSString *normDom = (dom.length > 0 ? dom : (defaultDomain ?: @"")).lowercaseString;
        if (normDom.length == 0) return;
        // Only surface links for the same game (or any Nexus mod link if defaultDomain is empty)
        if (defaultDomain.length > 0 && ![normDom isEqualToString:defaultDomain.lowercaseString]) return;
        NSString *key = [NSString stringWithFormat:@"%@:%ld", normDom, (long)mid];
        if ([seen containsObject:key]) return;
        [seen addObject:key];

        NSString *cleanLabel = [LCMHNexusClient formatModDescription:label];
        cleanLabel = [[cleanLabel componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet] componentsJoinedByString:@" "];
        cleanLabel = [cleanLabel stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (cleanLabel.length == 0 || [cleanLabel.lowercaseString hasPrefix:@"http"] || cleanLabel.length > 80) {
            cleanLabel = [NSString stringWithFormat:@"Nexus Mod #%ld", (long)mid];
        }

        LCMHNexusRequirementItem *item = [LCMHNexusRequirementItem new];
        item.modId = mid;
        item.gameId = [normDom isEqualToString:(defaultDomain ?: @"").lowercaseString] ? defaultGameId : 0;
        item.gameDomain = normDom;
        item.modName = cleanLabel;
        item.notes = @"简介正文提及的关联 / 前置 Mod";
        item.externalRequirement = NO;
        item.url = [NSString stringWithFormat:@"https://www.nexusmods.com/%@/mods/%ld", normDom, (long)mid];
        item.fromDescription = YES;
        [out addObject:item];
    };

    // 1. BBCode [url=https://www.nexusmods.com/<domain>/mods/<id>...]Label[/url]
    NSRegularExpression *bbRx = [NSRegularExpression regularExpressionWithPattern:
        @"\\[url=https?://(?:www\\.)?nexusmods\\.com/([a-z0-9_-]+)/mods/(\\d+)[^\\]]*\\](.*?)\\[/url\\]"
        options:NSRegularExpressionCaseInsensitive | NSRegularExpressionDotMatchesLineSeparators error:nil];
    for (NSTextCheckingResult *m in [bbRx matchesInString:rawText options:0 range:NSMakeRange(0, rawText.length)]) {
        NSString *dom = [rawText substringWithRange:[m rangeAtIndex:1]];
        NSInteger mid = [[rawText substringWithRange:[m rangeAtIndex:2]] integerValue];
        NSString *lbl = [rawText substringWithRange:[m rangeAtIndex:3]];
        recordMatch(dom, mid, lbl);
    }

    // 2. HTML <a href="https://www.nexusmods.com/<domain>/mods/<id>...>Label</a>
    NSRegularExpression *htmlRx = [NSRegularExpression regularExpressionWithPattern:
        @"<a\\s+[^>]*href=[\"']https?://(?:www\\.)?nexusmods\\.com/([a-z0-9_-]+)/mods/(\\d+)[^\"']*[\"'][^>]*>(.*?)</a>"
        options:NSRegularExpressionCaseInsensitive | NSRegularExpressionDotMatchesLineSeparators error:nil];
    for (NSTextCheckingResult *m in [htmlRx matchesInString:rawText options:0 range:NSMakeRange(0, rawText.length)]) {
        NSString *dom = [rawText substringWithRange:[m rangeAtIndex:1]];
        NSInteger mid = [[rawText substringWithRange:[m rangeAtIndex:2]] integerValue];
        NSString *lbl = [rawText substringWithRange:[m rangeAtIndex:3]];
        recordMatch(dom, mid, lbl);
    }

    // 3. Bare NexusMods URLs
    NSRegularExpression *bareRx = [NSRegularExpression regularExpressionWithPattern:
        @"https?://(?:www\\.)?nexusmods\\.com/([a-z0-9_-]+)/mods/(\\d+)"
        options:NSRegularExpressionCaseInsensitive error:nil];
    for (NSTextCheckingResult *m in [bareRx matchesInString:rawText options:0 range:NSMakeRange(0, rawText.length)]) {
        NSString *dom = [rawText substringWithRange:[m rangeAtIndex:1]];
        NSInteger mid = [[rawText substringWithRange:[m rangeAtIndex:2]] integerValue];
        recordMatch(dom, mid, @"");
    }

    if (out.count > 12) {
        return [out subarrayWithRange:NSMakeRange(0, 12)];
    }
    return out;
}

+ (NSArray<NSString *> *)extractRequirementHintsFromFormattedDescription:(nullable NSString *)formattedText {
    if (formattedText.length == 0) return @[];
    NSArray<NSString *> *lines = [formattedText componentsSeparatedByString:@"\n"];
    NSMutableArray<NSString *> *hints = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];

    NSArray<NSString *> *sectionHeaders = @[
        @"requirements", @"requirement", @"dependencies", @"dependency", @"prerequisites", @"prerequisite",
        @"required mods", @"needed mods", @"install requirements",
        @"前置", @"前置需求", @"前置模组", @"前置mod", @"依赖", @"依赖模组", @"安装要求", @"使用要求", @"必装"
    ];
    NSArray<NSString *> *inlineCues = @[
        @"requires ", @"required:", @"requirements:", @"dependency", @"dependencies", @"prerequisite",
        @"you must install", @"must have ", @"you will need ", @"you need ", @"depends on ",
        @"needs ", @"前置", @"依赖", @"必须安装", @"需要先装", @"需要安装", @"需要前置", @"需装", @"必装"
    ];

    NSInteger captureRemaining = 0;
    for (NSString *rawLine in lines) {
        NSString *line = [rawLine stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (line.length == 0 || [line hasPrefix:@"────"]) {
            if (captureRemaining > 0 && line.length == 0) captureRemaining--;
            continue;
        }
        NSString *low = line.lowercaseString;
        NSString *strippedHeader = [[low stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@":：[]【】()•-*# "]]
                                    stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];

        BOOL isHeader = NO;
        if (line.length <= 42) {
            for (NSString *h in sectionHeaders) {
                if ([strippedHeader isEqualToString:h] || [strippedHeader hasPrefix:[h stringByAppendingString:@" "]] || [strippedHeader hasSuffix:h]) {
                    isHeader = YES;
                    break;
                }
            }
        }
        if (isHeader) {
            captureRemaining = 5;
            continue;
        }

        BOOL matched = NO;
        if (captureRemaining > 0) {
            matched = YES;
            captureRemaining--;
        } else {
            for (NSString *cue in inlineCues) {
                if ([low containsString:cue]) {
                    matched = YES;
                    break;
                }
            }
        }

        if (matched) {
            // Skip overly noisy generic lines (e.g. "no requirements" only kept if short & useful)
            NSString *clipped = line.length > 200 ? [[line substringToIndex:197] stringByAppendingString:@"…"] : line;
            if (![seen containsObject:clipped.lowercaseString]) {
                [seen addObject:clipped.lowercaseString];
                [hints addObject:clipped];
                if (hints.count >= 8) break;
            }
        }
    }
    return hints;
}

#pragma mark - GameBanana REST API v11 (Zero API Key & Direct CDN Downloads)

- (void)searchGameBananaGamesWithKeyword:(NSString *)keyword
                              completion:(void (^)(NSArray<LCMHNexusGameItem *> * _Nullable, NSError * _Nullable))completion {
    NSString *trimmed = [keyword stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *enc = [trimmed stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet] ?: @"";
    NSString *urlStr = [NSString stringWithFormat:@"https://gamebanana.com/apiv11/Util/Game/NameMatch?_sName=%@&_nPerpage=25", enc];
    NSURL *url = [NSURL URLWithString:urlStr];
    if (!url) { completion(@[], nil); return; }

    [[self.apiSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err || !data) {
                completion(nil, err ?: [NSError errorWithDomain:@"LCMHGB" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"无法连接 GameBanana 香蕉网"}]);
                return;
            }
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSArray *recs = [json[@"_aRecords"] isKindOfClass:NSArray.class] ? json[@"_aRecords"] : @[];
            NSMutableArray<LCMHNexusGameItem *> *out = [NSMutableArray array];
            for (id obj in recs) {
                if (![obj isKindOfClass:NSDictionary.class]) continue;
                LCMHNexusGameItem *g = [LCMHNexusGameItem new];
                g.source = LCMHWorkshopSourceGameBanana;
                g.gameId = [obj[@"_idRow"] integerValue];
                g.domainName = [NSString stringWithFormat:@"%ld", (long)g.gameId];
                g.name = LCMHNexusStr(obj[@"_sName"]);
                if (g.gameId > 0 && g.name.length > 0) [out addObject:g];
            }
            completion(out, nil);
        });
    }] resume];
}

- (void)fetchGameBananaModsForGameId:(NSInteger)gbGameId
                             keyword:(nullable NSString *)keyword
                            sortMode:(LCMHNexusSortMode)sortMode
                       targetAdapter:(LCMHModAdapterType)adapter
                                page:(NSInteger)page
                          completion:(void (^)(NSArray<LCMHNexusModItem *> * _Nullable, BOOL, NSError * _Nullable))completion {
    if (gbGameId <= 0) { completion(@[], NO, nil); return; }
    NSString *sortStr = (sortMode == LCMHNexusSortUpdated) ? @"new" : @"default";
    NSString *trimmed = [keyword stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *nameParam = @"";
    if (trimmed.length > 0) {
        NSString *enc = [trimmed stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet] ?: @"";
        nameParam = [NSString stringWithFormat:@"&_sName=%@", enc];
    }
    NSString *urlStr = [NSString stringWithFormat:@"https://gamebanana.com/apiv11/Game/%ld/Subfeed?_nPage=%ld&_nPerpage=20&_sSort=%@%@",
                        (long)gbGameId, (long)MAX(1, page), sortStr, nameParam];
    NSURL *url = [NSURL URLWithString:urlStr];
    if (!url) { completion(@[], NO, nil); return; }

    [[self.apiSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err || !data) {
                completion(nil, NO, err ?: [NSError errorWithDomain:@"LCMHGB" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"无法连接 GameBanana 香蕉网"}]);
                return;
            }
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSArray *recs = [json[@"_aRecords"] isKindOfClass:NSArray.class] ? json[@"_aRecords"] : @[];
            NSDictionary *meta = [json[@"_aMetadata"] isKindOfClass:NSDictionary.class] ? json[@"_aMetadata"] : nil;
            BOOL isComplete = [meta[@"_bIsComplete"] boolValue];

            NSMutableArray<LCMHNexusModItem *> *items = [NSMutableArray array];
            for (id obj in recs) {
                if (![obj isKindOfClass:NSDictionary.class]) continue;
                NSString *model = LCMHNexusStr(obj[@"_sModelName"]);
                if (![model isEqualToString:@"Mod"]) continue;

                LCMHNexusModItem *m = [LCMHNexusModItem new];
                m.source = LCMHWorkshopSourceGameBanana;
                m.modId = [obj[@"_idRow"] integerValue];
                m.gameId = gbGameId;
                m.gameDomain = [NSString stringWithFormat:@"%ld", (long)gbGameId];
                m.name = LCMHNexusStr(obj[@"_sName"]);
                m.profileUrl = LCMHNexusStr(obj[@"_sProfileUrl"]);
                m.endorsements = [obj[@"_nLikeCount"] integerValue];
                m.downloads = [obj[@"_nViewCount"] integerValue];

                NSDictionary *sub = [obj[@"_aSubmitter"] isKindOfClass:NSDictionary.class] ? obj[@"_aSubmitter"] : nil;
                m.author = sub ? LCMHNexusStr(sub[@"_sName"]) : @"GameBanana";
                NSDictionary *cat = [obj[@"_aRootCategory"] isKindOfClass:NSDictionary.class] ? obj[@"_aRootCategory"] : nil;
                m.categoryName = cat ? LCMHNexusStr(cat[@"_sName"]) : @"Mod";
                m.summary = [NSString stringWithFormat:@"GameBanana 香蕉网 · 分类：%@", m.categoryName];

                NSDictionary *media = [obj[@"_aPreviewMedia"] isKindOfClass:NSDictionary.class] ? obj[@"_aPreviewMedia"] : nil;
                NSArray *imgs = [media[@"_aImages"] isKindOfClass:NSArray.class] ? media[@"_aImages"] : nil;
                NSDictionary *firstImg = [imgs.firstObject isKindOfClass:NSDictionary.class] ? imgs.firstObject : nil;
                if (firstImg) {
                    NSString *base = LCMHNexusStr(firstImg[@"_sBaseUrl"]);
                    NSString *f530 = LCMHNexusStr(firstImg[@"_sFile530"]);
                    NSString *fraw = LCMHNexusStr(firstImg[@"_sFile"]);
                    NSString *pick = f530.length ? f530 : fraw;
                    if (base.length && pick.length) {
                        m.pictureUrl = [NSString stringWithFormat:@"%@/%@", base, pick];
                    }
                }
                [LCMHNexusClient evaluateCompatibilityForMod:m targetAdapter:adapter];
                if (m.modId > 0) [items addObject:m];
            }
            completion(items, !isComplete && recs.count > 0, nil);
        });
    }] resume];
}

- (void)fetchGameBananaFilesForModId:(NSInteger)gbModId
                              gameId:(NSInteger)gbGameId
                          gameDomain:(nullable NSString *)gameDomain
                       targetAdapter:(LCMHModAdapterType)adapter
                          completion:(void (^)(NSArray<LCMHNexusModFile *> * _Nullable, NSString * _Nullable, NSError * _Nullable))completion {
    NSString *urlStr = [NSString stringWithFormat:@"https://gamebanana.com/apiv11/Mod/%ld/ProfilePage", (long)gbModId];
    NSURL *url = [NSURL URLWithString:urlStr];
    if (!url) { completion(@[], nil, nil); return; }

    [[self.apiSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err || !data) {
                completion(nil, nil, err ?: [NSError errorWithDomain:@"LCMHGB" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"加载香蕉网文件列表失败"}]);
                return;
            }
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSString *desc = LCMHNexusStr(json[@"_sDescription"]);
            NSArray *arr = [json[@"_aFiles"] isKindOfClass:NSArray.class] ? json[@"_aFiles"] : @[];
            NSMutableArray<LCMHNexusModFile *> *files = [NSMutableArray array];
            for (id obj in arr) {
                if (![obj isKindOfClass:NSDictionary.class]) continue;
                LCMHNexusModFile *f = [LCMHNexusModFile new];
                f.fileId = [obj[@"_idRow"] integerValue];
                f.name = LCMHNexusStr(obj[@"_sFile"]);
                f.uri = f.name;
                f.version = @"直链";
                f.category = @"MAIN";
                f.fileDescription = LCMHNexusStr(obj[@"_sDescription"]);
                f.directDownloadUrl = LCMHNexusStr(obj[@"_sDownloadUrl"]);
                f.sizeInBytes = [obj[@"_nFilesize"] unsignedLongLongValue];
                [LCMHNexusClient evaluateCompatibilityForFile:f
                                                targetAdapter:adapter
                                                   gameDomain:gameDomain
                                                       gameId:gbGameId
                                                       source:LCMHWorkshopSourceGameBanana];
                if (f.fileId > 0 && f.directDownloadUrl.length > 0) [files addObject:f];
            }
            completion(files, desc.length ? desc : nil, nil);
        });
    }] resume];
}

#pragma mark - Thunderstore (Public Direct CDN API)

- (void)searchThunderstoreCommunitiesWithKeyword:(NSString *)keyword
                                      completion:(void (^)(NSArray<LCMHNexusGameItem *> * _Nullable, NSError * _Nullable))completion {
    NSString *trimmed = [keyword stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *enc = [trimmed stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet] ?: @"";
    NSString *urlStr = [NSString stringWithFormat:@"https://thunderstore.io/api/cyberstorm/community/?page=1&search=%@", enc];
    NSURL *url = [NSURL URLWithString:urlStr];
    if (!url) { completion(@[], nil); return; }

    [[self.apiSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err || !data) {
                completion(nil, err ?: [NSError errorWithDomain:@"LCMHTS" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"无法连接 Thunderstore"}]);
                return;
            }
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSArray *recs = [json[@"results"] isKindOfClass:NSArray.class] ? json[@"results"] : @[];
            NSMutableArray<LCMHNexusGameItem *> *out = [NSMutableArray array];
            for (id obj in recs) {
                if (![obj isKindOfClass:NSDictionary.class]) continue;
                LCMHNexusGameItem *g = [LCMHNexusGameItem new];
                g.source = LCMHWorkshopSourceThunderstore;
                g.domainName = LCMHNexusStr(obj[@"identifier"]);
                g.name = LCMHNexusStr(obj[@"name"]);
                g.modCount = [obj[@"total_package_count"] integerValue];
                if (g.domainName.length > 0 && g.name.length > 0) [out addObject:g];
            }
            completion(out, nil);
        });
    }] resume];
}

- (void)sliceThunderstoreRawArray:(NSArray *)raw
                    communitySlug:(NSString *)slug
                          keyword:(nullable NSString *)keyword
                         sortMode:(LCMHNexusSortMode)sortMode
                    targetAdapter:(LCMHModAdapterType)adapter
                           offset:(NSInteger)offset
                            count:(NSInteger)count
                       completion:(void (^)(NSArray<LCMHNexusModItem *> *, NSInteger, NSError * _Nullable))completion {
    NSString *kwLow = [keyword stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
    NSMutableArray<LCMHNexusModItem *> *matched = [NSMutableArray array];

    for (id obj in raw) {
        if (![obj isKindOfClass:NSDictionary.class]) continue;
        if ([obj[@"is_deprecated"] boolValue]) continue;
        NSString *name = LCMHNexusStr(obj[@"name"]);
        NSString *owner = LCMHNexusStr(obj[@"owner"]);
        NSArray *vers = [obj[@"versions"] isKindOfClass:NSArray.class] ? obj[@"versions"] : nil;
        NSDictionary *latest = [vers.firstObject isKindOfClass:NSDictionary.class] ? vers.firstObject : nil;
        if (!latest) continue;
        NSString *desc = LCMHNexusStr(latest[@"description"]);
        if (kwLow.length > 0) {
            if (![name.lowercaseString containsString:kwLow] &&
                ![owner.lowercaseString containsString:kwLow] &&
                ![desc.lowercaseString containsString:kwLow]) {
                continue;
            }
        }
        LCMHNexusModItem *m = [LCMHNexusModItem new];
        m.source = LCMHWorkshopSourceThunderstore;
        m.externalId = LCMHNexusStr(obj[@"full_name"]);
        m.gameDomain = slug;
        m.name = name;
        m.author = owner.length ? owner : @"Thunderstore";
        m.summary = desc;
        m.profileUrl = LCMHNexusStr(obj[@"package_url"]);
        m.pictureUrl = LCMHNexusStr(latest[@"icon"]);
        m.directDownloadUrl = LCMHNexusStr(latest[@"download_url"]);
        m.latestVersion = LCMHNexusStr(latest[@"version_number"]);
        m.fileSizeBytes = [latest[@"file_size"] unsignedLongLongValue];
        m.endorsements = [obj[@"rating_score"] integerValue];
        m.downloads = [latest[@"downloads"] integerValue];
        m.updatedAt = LCMHNexusStr(obj[@"date_updated"]);
        NSArray *cats = [obj[@"categories"] isKindOfClass:NSArray.class] ? obj[@"categories"] : nil;
        m.categoryName = cats.count > 0 ? LCMHNexusStr(cats.firstObject) : @"Thunderstore";
        [LCMHNexusClient evaluateCompatibilityForMod:m targetAdapter:adapter];
        if (m.directDownloadUrl.length > 0) [matched addObject:m];
    }

    [matched sortUsingComparator:^NSComparisonResult(LCMHNexusModItem *a, LCMHNexusModItem *b) {
        if (sortMode == LCMHNexusSortUpdated) {
            return [(b.updatedAt ?: @"") compare:(a.updatedAt ?: @"")];
        } else if (sortMode == LCMHNexusSortDownloads) {
            if (a.downloads != b.downloads) return a.downloads > b.downloads ? NSOrderedAscending : NSOrderedDescending;
        } else {
            if (a.endorsements != b.endorsements) return a.endorsements > b.endorsements ? NSOrderedAscending : NSOrderedDescending;
        }
        return a.downloads > b.downloads ? NSOrderedAscending : NSOrderedDescending;
    }];

    NSInteger total = (NSInteger)matched.count;
    NSInteger start = MAX(0, offset);
    if (start >= total) {
        completion(@[], total, nil);
        return;
    }
    NSInteger len = MIN(MAX(1, count), total - start);
    NSArray<LCMHNexusModItem *> *slice = [matched subarrayWithRange:NSMakeRange((NSUInteger)start, (NSUInteger)len)];
    completion(slice, total, nil);
}

- (void)fetchThunderstoreModsForCommunity:(NSString *)communitySlug
                                  keyword:(nullable NSString *)keyword
                                 sortMode:(LCMHNexusSortMode)sortMode
                            targetAdapter:(LCMHModAdapterType)adapter
                                   offset:(NSInteger)offset
                                    count:(NSInteger)count
                               completion:(void (^)(NSArray<LCMHNexusModItem *> * _Nullable, NSInteger, NSError * _Nullable))completion {
    if (communitySlug.length == 0) { completion(@[], 0, nil); return; }

    NSArray *cached = self.thunderstoreCache[communitySlug];
    NSDate *cachedAt = self.thunderstoreCacheDates[communitySlug];
    if (cached && cachedAt && -[cachedAt timeIntervalSinceNow] < 600.0) {
        [self sliceThunderstoreRawArray:cached communitySlug:communitySlug keyword:keyword sortMode:sortMode targetAdapter:adapter offset:offset count:count completion:completion];
        return;
    }

    NSString *urlStr = [NSString stringWithFormat:@"https://thunderstore.io/c/%@/api/v1/package/", communitySlug];
    NSURL *url = [NSURL URLWithString:urlStr];
    if (!url) { completion(@[], 0, nil); return; }

    [[self.apiSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            if (err || !data) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    completion(nil, 0, err ?: [NSError errorWithDomain:@"LCMHTS" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"无法连接 Thunderstore"}]);
                });
                return;
            }
            id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if (![json isKindOfClass:NSArray.class]) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    completion(nil, 0, [NSError errorWithDomain:@"LCMHTS" code:-2 userInfo:@{NSLocalizedDescriptionKey: @"该 Thunderstore 专区暂无公开 Mod 列表，可点击上方切换其他专区。"}]);
                });
                return;
            }
            NSArray *arr = (NSArray *)json;
            dispatch_async(dispatch_get_main_queue(), ^{
                self.thunderstoreCache[communitySlug] = arr;
                self.thunderstoreCacheDates[communitySlug] = NSDate.date;
                [self sliceThunderstoreRawArray:arr communitySlug:communitySlug keyword:keyword sortMode:sortMode targetAdapter:adapter offset:offset count:count completion:completion];
            });
        });
    }] resume];
}

#pragma mark - GitHub Releases (Public Open-Source Mod API)

- (void)fetchGitHubModsWithQuery:(NSString *)query
                        sortMode:(LCMHNexusSortMode)sortMode
                   targetAdapter:(LCMHModAdapterType)adapter
                            page:(NSInteger)page
                      completion:(void (^)(NSArray<LCMHNexusModItem *> * _Nullable, BOOL, NSError * _Nullable))completion {
    NSString *trimmed = [query stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmed.length == 0) trimmed = @"game mod";
    NSString *enc = [trimmed stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet] ?: @"mod";
    NSString *sortStr = (sortMode == LCMHNexusSortUpdated) ? @"updated" : @"stars";
    NSString *urlStr = [NSString stringWithFormat:@"https://api.github.com/search/repositories?q=%@&sort=%@&order=desc&per_page=20&page=%ld",
                        enc, sortStr, (long)MAX(1, page)];
    NSURL *url = [NSURL URLWithString:urlStr];
    if (!url) { completion(@[], NO, nil); return; }

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    [req setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];

    [[self.apiSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err || !data) {
                completion(nil, NO, err ?: [NSError errorWithDomain:@"LCMHGH" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"无法连接 GitHub API"}]);
                return;
            }
            NSHTTPURLResponse *http = (NSHTTPURLResponse *)resp;
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if (http.statusCode == 403) {
                completion(nil, NO, [NSError errorWithDomain:@"LCMHGH" code:403 userInfo:@{NSLocalizedDescriptionKey: @"GitHub 匿名查询频率暂时受限，请稍等 1 分钟再试，或切到「全网站点 → GitHub 网页搜索」。"}]);
                return;
            }
            NSArray *recs = [json[@"items"] isKindOfClass:NSArray.class] ? json[@"items"] : @[];
            NSMutableArray<LCMHNexusModItem *> *out = [NSMutableArray array];
            for (id obj in recs) {
                if (![obj isKindOfClass:NSDictionary.class]) continue;
                LCMHNexusModItem *m = [LCMHNexusModItem new];
                m.source = LCMHWorkshopSourceGitHub;
                m.modId = [obj[@"id"] integerValue];
                m.externalId = LCMHNexusStr(obj[@"full_name"]);
                m.gameDomain = @"github";
                m.name = LCMHNexusStr(obj[@"name"]);
                m.summary = LCMHNexusStr(obj[@"description"]);
                NSDictionary *owner = [obj[@"owner"] isKindOfClass:NSDictionary.class] ? obj[@"owner"] : nil;
                m.author = owner ? LCMHNexusStr(owner[@"login"]) : @"GitHub";
                m.pictureUrl = owner ? LCMHNexusStr(owner[@"avatar_url"]) : nil;
                m.profileUrl = LCMHNexusStr(obj[@"html_url"]);
                m.endorsements = [obj[@"stargazers_count"] integerValue];
                m.downloads = [obj[@"forks_count"] integerValue];
                m.updatedAt = LCMHNexusStr(obj[@"updated_at"]);
                m.categoryName = @"GitHub Release";
                [LCMHNexusClient evaluateCompatibilityForMod:m targetAdapter:adapter];
                if (m.externalId.length > 0) [out addObject:m];
            }
            completion(out, recs.count >= 20, nil);
        });
    }] resume];
}

- (void)fetchGitHubFilesForRepoFullName:(NSString *)fullName
                          targetAdapter:(LCMHModAdapterType)adapter
                             gameDomain:(nullable NSString *)gameDomain
                                 gameId:(NSInteger)gameId
                             completion:(void (^)(NSArray<LCMHNexusModFile *> * _Nullable, NSError * _Nullable))completion {
    if (fullName.length == 0) { completion(@[], nil); return; }
    NSString *urlStr = [NSString stringWithFormat:@"https://api.github.com/repos/%@/releases?per_page=10", fullName];
    NSURL *url = [NSURL URLWithString:urlStr];
    if (!url) { completion(@[], nil); return; }

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    [req setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];

    [[self.apiSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err || !data) {
                completion(nil, err ?: [NSError errorWithDomain:@"LCMHGH" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"获取 GitHub Releases 失败"}]);
                return;
            }
            NSHTTPURLResponse *http = (NSHTTPURLResponse *)resp;
            if (http.statusCode == 403) {
                completion(nil, [NSError errorWithDomain:@"LCMHGH" code:403 userInfo:@{NSLocalizedDescriptionKey: @"GitHub 匿名限流，请点右上角「网页打开」进入 Releases 页直接点击下载（自动加速接管）！"}]);
                return;
            }
            id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSArray *rels = [json isKindOfClass:NSArray.class] ? (NSArray *)json : @[];
            NSMutableArray<LCMHNexusModFile *> *files = [NSMutableArray array];
            NSInteger fid = 1;
            for (id rel in rels) {
                if (![rel isKindOfClass:NSDictionary.class]) continue;
                NSString *tag = LCMHNexusStr(rel[@"tag_name"]);
                NSArray *assets = [rel[@"assets"] isKindOfClass:NSArray.class] ? rel[@"assets"] : @[];
                for (id a in assets) {
                    if (![a isKindOfClass:NSDictionary.class]) continue;
                    NSString *dl = LCMHNexusStr(a[@"browser_download_url"]);
                    NSString *nm = LCMHNexusStr(a[@"name"]);
                    if (dl.length == 0 || nm.length == 0) continue;
                    LCMHNexusModFile *f = [LCMHNexusModFile new];
                    f.fileId = [a[@"id"] integerValue] ?: fid++;
                    f.name = nm;
                    f.uri = nm;
                    f.version = tag.length ? tag : @"Release";
                    f.category = (files.count == 0) ? @"MAIN" : @"OPTIONAL";
                    f.directDownloadUrl = dl;
                    f.sizeInBytes = [a[@"size"] unsignedLongLongValue];
                    [LCMHNexusClient evaluateCompatibilityForFile:f targetAdapter:adapter gameDomain:gameDomain gameId:gameId source:LCMHWorkshopSourceGitHub];
                    [files addObject:f];
                }
                if (assets.count == 0) {
                    NSString *zb = LCMHNexusStr(rel[@"zipball_url"]);
                    if (zb.length > 0) {
                        LCMHNexusModFile *f = [LCMHNexusModFile new];
                        f.fileId = fid++;
                        f.name = [NSString stringWithFormat:@"%@-source.zip", tag.length ? tag : @"release"];
                        f.uri = f.name;
                        f.version = tag.length ? tag : @"Source";
                        f.category = @"OPTIONAL";
                        f.directDownloadUrl = zb;
                        [LCMHNexusClient evaluateCompatibilityForFile:f targetAdapter:adapter gameDomain:gameDomain gameId:gameId source:LCMHWorkshopSourceGitHub];
                        [files addObject:f];
                    }
                }
            }
            completion(files, nil);
        });
    }] resume];
}

#pragma mark - Modrinth (Public REST API v2)

- (void)fetchModrinthModsWithQuery:(nullable NSString *)query
                          sortMode:(LCMHNexusSortMode)sortMode
                     targetAdapter:(LCMHModAdapterType)adapter
                            offset:(NSInteger)offset
                             count:(NSInteger)count
                        completion:(void (^)(NSArray<LCMHNexusModItem *> * _Nullable, NSInteger, NSError * _Nullable))completion {
    NSString *trimmed = [query stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *enc = [trimmed stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet] ?: @"";
    NSString *idx = (sortMode == LCMHNexusSortUpdated) ? @"updated"
                  : (sortMode == LCMHNexusSortDownloads) ? @"downloads"
                  : @"follows";
    NSString *urlStr = [NSString stringWithFormat:@"https://api.modrinth.com/v2/search?query=%@&index=%@&limit=%ld&offset=%ld",
                        enc, idx, (long)MAX(1, MIN(count, 40)), (long)MAX(0, offset)];
    NSURL *url = [NSURL URLWithString:urlStr];
    if (!url) { completion(@[], 0, nil); return; }

    [[self.apiSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err || !data) {
                completion(nil, 0, err ?: [NSError errorWithDomain:@"LCMHMR" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"无法连接 Modrinth"}]);
                return;
            }
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSInteger total = [json[@"total_hits"] integerValue];
            NSArray *hits = [json[@"hits"] isKindOfClass:NSArray.class] ? json[@"hits"] : @[];
            NSMutableArray<LCMHNexusModItem *> *out = [NSMutableArray array];
            for (id obj in hits) {
                if (![obj isKindOfClass:NSDictionary.class]) continue;
                LCMHNexusModItem *m = [LCMHNexusModItem new];
                m.source = LCMHWorkshopSourceModrinth;
                m.externalId = LCMHNexusStr(obj[@"project_id"]);
                m.gameDomain = @"modrinth";
                m.name = LCMHNexusStr(obj[@"title"]);
                m.summary = LCMHNexusStr(obj[@"description"]);
                m.author = LCMHNexusStr(obj[@"author"]);
                m.pictureUrl = LCMHNexusStr(obj[@"icon_url"]);
                NSString *slug = LCMHNexusStr(obj[@"slug"]);
                m.profileUrl = slug.length ? [NSString stringWithFormat:@"https://modrinth.com/mod/%@", slug] : @"https://modrinth.com/";
                m.endorsements = [obj[@"follows"] integerValue];
                m.downloads = [obj[@"downloads"] integerValue];
                m.categoryName = LCMHNexusStr(obj[@"project_type"]).length ? LCMHNexusStr(obj[@"project_type"]) : @"Modrinth";
                [LCMHNexusClient evaluateCompatibilityForMod:m targetAdapter:adapter];
                if (m.externalId.length > 0) [out addObject:m];
            }
            completion(out, total, nil);
        });
    }] resume];
}

- (void)fetchModrinthFilesForProjectId:(NSString *)projectId
                         targetAdapter:(LCMHModAdapterType)adapter
                            gameDomain:(nullable NSString *)gameDomain
                                gameId:(NSInteger)gameId
                            completion:(void (^)(NSArray<LCMHNexusModFile *> * _Nullable, NSError * _Nullable))completion {
    if (projectId.length == 0) { completion(@[], nil); return; }
    NSString *urlStr = [NSString stringWithFormat:@"https://api.modrinth.com/v2/project/%@/version", projectId];
    NSURL *url = [NSURL URLWithString:urlStr];
    if (!url) { completion(@[], nil); return; }

    [[self.apiSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err || !data) {
                completion(nil, err ?: [NSError errorWithDomain:@"LCMHMR" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"获取 Modrinth 文件列表失败"}]);
                return;
            }
            id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSArray *vers = [json isKindOfClass:NSArray.class] ? (NSArray *)json : @[];
            NSMutableArray<LCMHNexusModFile *> *files = [NSMutableArray array];
            NSInteger fid = 1;
            NSUInteger cap = MIN(vers.count, (NSUInteger)25);
            for (NSUInteger i = 0; i < cap; i++) {
                NSDictionary *v = [vers[i] isKindOfClass:NSDictionary.class] ? vers[i] : nil;
                if (!v) continue;
                NSArray *vfiles = [v[@"files"] isKindOfClass:NSArray.class] ? v[@"files"] : nil;
                NSDictionary *f0 = [vfiles.firstObject isKindOfClass:NSDictionary.class] ? vfiles.firstObject : nil;
                if (!f0) continue;
                NSString *dl = LCMHNexusStr(f0[@"url"]);
                NSString *fn = LCMHNexusStr(f0[@"filename"]);
                if (dl.length == 0 || fn.length == 0) continue;
                LCMHNexusModFile *f = [LCMHNexusModFile new];
                f.fileId = fid++;
                f.name = fn;
                f.uri = fn;
                f.version = LCMHNexusStr(v[@"version_number"]);
                f.category = (i == 0) ? @"MAIN" : @"OLD_VERSION";
                f.directDownloadUrl = dl;
                f.sizeInBytes = [f0[@"size"] unsignedLongLongValue];
                [LCMHNexusClient evaluateCompatibilityForFile:f targetAdapter:adapter gameDomain:gameDomain gameId:gameId source:LCMHWorkshopSourceModrinth];
                [files addObject:f];
            }
            completion(files, nil);
        });
    }] resume];
}

#pragma mark - Direct Downloader & Thumbnail Cache

- (NSURLSessionDownloadTask *)downloadFileFromURL:(NSURL *)url
                                suggestedFileName:(NSString *)fileName
                                         progress:(nullable void (^)(double, int64_t, int64_t))progress
                                       completion:(void (^)(NSURL * _Nullable, NSError * _Nullable))completion {
    LCMHNexusDownloadDelegateProxy *proxy = [LCMHNexusDownloadDelegateProxy new];
    proxy.suggestedFileName = fileName;
    proxy.progressBlock = progress;
    proxy.completionBlock = completion;

    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
    cfg.timeoutIntervalForResource = 600.0;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:cfg delegate:proxy delegateQueue:nil];
    NSURLSessionDownloadTask *task = [session downloadTaskWithURL:url];
    [task resume];
    return task;
}

#if TARGET_OS_IPHONE
- (void)loadThumbnailURL:(nullable NSString *)urlString
              completion:(void (^)(UIImage * _Nullable))completion {
    if (!completion) return;
    if (urlString.length == 0) { completion(nil); return; }
    UIImage *cached = [self.thumbCache objectForKey:urlString];
    if (cached) { completion(cached); return; }
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) { completion(nil); return; }
    [[self.apiSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        UIImage *img = (data.length > 0 && !err) ? [UIImage imageWithData:data] : nil;
        if (img) {
            NSUInteger cost = (NSUInteger)(img.size.width * img.size.height * img.scale * img.scale * 4.0);
            [self.thumbCache setObject:img forKey:urlString cost:cost];
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(img); });
    }] resume];
}

- (void)purgeThumbnailCache {
    [self.thumbCache removeAllObjects];
}
#endif

@end
