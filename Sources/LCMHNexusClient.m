#import "LCMHNexusClient.h"
#import "LCMHCommon.h"

static NSString * const kLCMHNexusGraphQLEndpoint = @"https://api.nexusmods.com/v2/graphql";

@implementation LCMHNexusGameItem
@end

@implementation LCMHNexusModItem
- (instancetype)init {
    self = [super init];
    if (self) {
        _requiredModNames = @[];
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
@property (nonatomic, strong) NSCache<NSString *, UIImage *> *thumbCache;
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
        cfg.timeoutIntervalForRequest = 20.0;
        cfg.timeoutIntervalForResource = 60.0;
        cfg.HTTPAdditionalHeaders = @{
            @"User-Agent": [NSString stringWithFormat:@"LCModHub/%@ (iOS)", LCMHVersionString],
            @"Accept": @"application/json"
        };
        _apiSession = [NSURLSession sessionWithConfiguration:cfg];

        _thumbCache = [NSCache new];
        _thumbCache.countLimit = 100;
        _thumbCache.totalCostLimit = 24 * 1024 * 1024;
    }
    return self;
}

#pragma mark - 3-Tier Smart Compatibility Engine

+ (void)evaluateCompatibilityForMod:(LCMHNexusModItem *)mod targetAdapter:(LCMHModAdapterType)adapter {
    NSString *title = (mod.name ?: @"").lowercaseString;
    NSString *summary = (mod.summary ?: @"").lowercaseString;
    NSString *cat = (mod.categoryName ?: @"").lowercaseString;
    NSString *combined = [NSString stringWithFormat:@"%@ %@ %@", title, summary, cat];

    // 1. Check explicit NexusMods required mods FIRST (highest accuracy!)
    NSArray<NSString *> *incompatibleReqs = @[
        @"reframework", @"firstnatives", @"quest editor", @"script extender", @"skse", @"f4se", @"sfse",
        @"obse", @"nvse", @"bepinex", @"melonloader", @"ue4ss", @"red4ext", @"cyber engine tweaks",
        @"special k", @"reshade", @"stracker", @"dinput8", @"script hook", @"dll loader", @"asi loader",
        @"modthespire", @"basemod", @"harmony", @"native mod loader", @"direct2d", @"mhr overlay"
    ];
    NSMutableArray<NSString *> *hitReqs = [NSMutableArray array];
    for (NSString *req in mod.requiredModNames) {
        NSString *rl = req.lowercaseString;
        for (NSString *bad in incompatibleReqs) {
            if ([rl containsString:bad]) {
                [hitReqs addObject:req];
                break;
            }
        }
    }
    if (hitReqs.count > 0) {
        mod.compatLevel = LCMHCompatIncompatible;
        mod.compatBadgeText = @"🔴 不可用";
        mod.compatReason = [NSString stringWithFormat:@"检测到 Windows PC 专属前置依赖：%@（iOS 无法加载 x64 DLL/脚本框架）。",
                            [hitReqs componentsJoinedByString:@"、"]];
        return;
    }

    // 2. Check explicit PC-only injectors / trainers / cheat tables in title/summary/category
    NSArray<NSString *> *hardPCKeywords = @[
        @"reframework", @"ref script", @"lua script", @".lua", @"dinput8", @".dll", @"trainer",
        @"cheat table", @"cheat engine", @".ct ", @"reshade", @"enb preset", @"enb series",
        @"bepinex", @"melonloader", @"ue4ss", @"skse", @"f4se", @"red4ext", @"special k",
        @"fps unlocker", @"ultrawide fix", @"dlss", @"fsr 3", @"fsr3", @"direct2d",
        @"dps meter", @"damage meter", @"health bar overlay", @"auto-dango", @"auto dango",
        @"charm editor", @"item box editor", @"save editor", @"vortex extension", @"fluffy mod manager"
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

    if ([cat containsString:@"reshade"] || [cat containsString:@"utilities"] || [cat containsString:@"tools"] ||
        [cat containsString:@"save games"] || [cat containsString:@"script"]) {
        if (adapter == LCMHModAdapterMHRise) {
            mod.compatLevel = LCMHCompatIncompatible;
            mod.compatBadgeText = @"🔴 不可用";
            mod.compatReason = [NSString stringWithFormat:@"分类为「%@」，通常为 PC 工具/着色器/脚本，Switch(nxnative) 无法直接运行。", mod.categoryName ?: @"工具"];
            return;
        }
        mod.compatLevel = LCMHCompatNeedsCheck;
        mod.compatBadgeText = @"🟡 需确认";
        mod.compatReason = [NSString stringWithFormat:@"分类为「%@」，请展开文件列表确认不含 .exe/.dll 后再安装。", mod.categoryName ?: @"工具"];
        return;
    }

    // 3. GameBanana MHGU (17088) or explicit Switch/NSW mods -> High probability compatible!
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

    // 4. Strong asset/data indicators
    NSArray<NSString *> *assetKeywords = @[
        @"armor", @"armour", @"layered", @"weapon", @"skin", @"texture", @"recolor", @"model",
        @"hair", @"face", @"outfit", @"costume", @"voice", @"music", @"bgm", @"sound", @"audio",
        @"longsword", @"greatsword", @"charge blade", @"switch axe", @"bow", @"dual blades",
        @"hammer", @"lance", @"gunlance", @"insect glaive", @"palico", @"palamute", @"mesh",
        @"character", @"npc", @"visual", @"graphics", @"clothing", @"portrait", @"sprite", @"ui",
        @"icon", @"translation", @"chinese", @"汉化", @"font", @"balance", @"class", @"dungeon",
        @"monster", @"retexture", @"hd ", @"4k", @"2k", @"hairstyle", @"body", @"fluffy"
    ];
    BOOL isAsset = NO;
    for (NSString *kw in assetKeywords) {
        if ([combined containsString:kw]) { isAsset = YES; break; }
    }

    if (adapter == LCMHModAdapterMHRise) {
        if (isAsset || mod.source == LCMHWorkshopSourceGameBanana) {
            mod.compatLevel = LCMHCompatLikelyCompatible;
            mod.compatBadgeText = @"🟢 可转Switch";
            mod.compatReason = @"外观/模型/贴图/音效资产类且无 REFramework 依赖：下载松散版（Fluffy / natives/STM）后由本工具自动转 Switch .tex.28 并打包 .pak！";
        } else {
            mod.compatLevel = LCMHCompatNeedsCheck;
            mod.compatBadgeText = @"🟡 需确认";
            mod.compatReason = @"未明确标注资产/脚本类型：请点开文件列表优先选择 Fluffy / 松散文件版（不含 REFramework / Lua）。";
        }
        return;
    }

    if (isAsset || adapter == LCMHModAdapterGenericFolder) {
        if (isAsset) {
            mod.compatLevel = LCMHCompatLikelyCompatible;
            mod.compatBadgeText = @"🟢 大概率可用";
            mod.compatReason = @"资源/贴图/立绘/数据类 Mod 且未检测到 PC 专属 DLL 注入前置，支持自动解压（ZIP/RAR/7Z）部署。";
        } else {
            mod.compatLevel = LCMHCompatNeedsCheck;
            mod.compatBadgeText = @"🟡 需确认";
            mod.compatReason = @"通用 Mod：请点开查看文件后缀确认不含 Windows .exe/.dll，支持内置自动解压 ZIP/RAR/7Z。";
        }
        return;
    }

    mod.compatLevel = LCMHCompatNeedsCheck;
    mod.compatBadgeText = @"🟡 需确认";
    mod.compatReason = @"请展开文件列表核对具体内容（已内置自动解压 ZIP/RAR/7Z）。";
}

+ (void)evaluateCompatibilityForFile:(LCMHNexusModFile *)file targetAdapter:(LCMHModAdapterType)adapter {
    NSString *nameLow = [NSString stringWithFormat:@"%@ %@ %@", file.name ?: @"", file.uri ?: @"", file.fileDescription ?: @""].lowercaseString;
    NSString *ext = (file.uri.pathExtension.length ? file.uri.pathExtension : file.name.pathExtension).lowercaseString;

    if ([@[@"exe", @"dll", @"msi", @"bat", @"ct", @"lua", @"asi"] containsObject:ext] ||
        [nameLow containsString:@"reframework"] || [nameLow containsString:@"ref "] ||
        [nameLow containsString:@"lua"] || [nameLow containsString:@"trainer"] || [nameLow containsString:@"dinput8"]) {
        file.fileCompatLevel = LCMHCompatIncompatible;
        file.fileCompatNote = @"🔴 PC 专属脚本/程序，iOS 无法运行";
        return;
    }

    if (adapter == LCMHModAdapterMHRise) {
        if ([nameLow containsString:@"switch"] || [nameLow containsString:@"nsw"]) {
            file.fileCompatLevel = LCMHCompatLikelyCompatible;
            file.fileCompatNote = @"🟢 Switch 原生版，一键直装";
            return;
        }
        if ([nameLow containsString:@"fluffy"] || [nameLow containsString:@"loose"] || [nameLow containsString:@"natives"]) {
            file.fileCompatLevel = LCMHCompatLikelyCompatible;
            file.fileCompatNote = @"🟢 Fluffy/松散版，完美支持自动转 Switch";
            return;
        }
        if ([nameLow containsString:@"pak"] && ![nameLow containsString:@"switch"]) {
            file.fileCompatLevel = LCMHCompatNeedsCheck;
            file.fileCompatNote = @"🟡 PC PAK 版可能无法被 Switch 识别，优先选 Fluffy 松散版";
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
    NSString *nameFilter = trimmed.length > 0
        ? [NSString stringWithFormat:@", name: [{ value: \"%@\", op: WILDCARD }]", LCMHEscapeGraphQLString(trimmed)]
        : @"";

    NSString *sortField = @"endorsements";
    if (sortMode == LCMHNexusSortDownloads) sortField = @"downloads";
    else if (sortMode == LCMHNexusSortUpdated) sortField = @"updatedAt";

    // Fetch modCategory & modRequirements live for high-precision 3-tier compatibility scoring!
    NSString *q = [NSString stringWithFormat:
        @"{ mods(filter: { gameDomainName: [{ value: \"%@\", op: EQUALS }]%@ }, sort: [{ %@: { direction: DESC } }], count: %ld, offset: %ld) { totalCount nodes { modId gameId name summary author pictureUrl endorsements downloads updatedAt game { domainName } modCategory { name } modRequirements { nexusRequirements { nodes { modName } } } } } }",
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
            LCMHNexusModItem *m = [LCMHNexusModItem new];
            m.source = LCMHWorkshopSourceNexus;
            m.modId = [obj[@"modId"] integerValue];
            m.gameId = [obj[@"gameId"] integerValue];
            NSDictionary *gObj = [obj[@"game"] isKindOfClass:NSDictionary.class] ? obj[@"game"] : nil;
            m.gameDomain = LCMHNexusStr(gObj[@"domainName"]).length > 0 ? LCMHNexusStr(gObj[@"domainName"]) : gameDomain;
            m.name = LCMHNexusStr(obj[@"name"]);
            m.summary = LCMHNexusStr(obj[@"summary"]);
            m.author = LCMHNexusStr(obj[@"author"]);
            NSDictionary *catObj = [obj[@"modCategory"] isKindOfClass:NSDictionary.class] ? obj[@"modCategory"] : nil;
            m.categoryName = catObj ? LCMHNexusStr(catObj[@"name"]) : nil;

            NSMutableArray<NSString *> *reqs = [NSMutableArray array];
            NSDictionary *reqRoot = [obj[@"modRequirements"] isKindOfClass:NSDictionary.class] ? obj[@"modRequirements"] : nil;
            NSDictionary *nexReqs = [reqRoot[@"nexusRequirements"] isKindOfClass:NSDictionary.class] ? reqRoot[@"nexusRequirements"] : nil;
            NSArray *reqNodes = [nexReqs[@"nodes"] isKindOfClass:NSArray.class] ? nexReqs[@"nodes"] : nil;
            for (id rn in reqNodes) {
                if ([rn isKindOfClass:NSDictionary.class]) {
                    NSString *rmn = LCMHNexusStr(rn[@"modName"]);
                    if (rmn.length > 0) [reqs addObject:rmn];
                }
            }
            m.requiredModNames = reqs;

            NSString *pic = LCMHNexusStr(obj[@"pictureUrl"]);
            m.pictureUrl = pic.length > 0 ? pic : nil;
            m.profileUrl = [NSString stringWithFormat:@"https://www.nexusmods.com/%@/mods/%ld", m.gameDomain, (long)m.modId];
            m.endorsements = [obj[@"endorsements"] integerValue];
            m.downloads = [obj[@"downloads"] integerValue];
            m.updatedAt = LCMHNexusStr(obj[@"updatedAt"]);
            [LCMHNexusClient evaluateCompatibilityForMod:m targetAdapter:adapter];
            if (m.modId > 0) [items addObject:m];
        }
        completion(items, total, nil);
    }];
}

- (void)fetchFilesForModId:(NSInteger)modId
                    gameId:(NSInteger)gameId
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
            [LCMHNexusClient evaluateCompatibilityForFile:f targetAdapter:adapter];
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
                [LCMHNexusClient evaluateCompatibilityForFile:f targetAdapter:adapter];
                if (f.fileId > 0 && f.directDownloadUrl.length > 0) [files addObject:f];
            }
            completion(files, desc.length ? desc : nil, nil);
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

@end
