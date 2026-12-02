#import "LCMHNexusClient.h"
#import "LCMHCommon.h"

static NSString * const kLCMHNexusGraphQLEndpoint = @"https://api.nexusmods.com/v2/graphql";

@implementation LCMHNexusGameItem
@end

@implementation LCMHNexusModItem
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
    NSString *baseName = self.suggestedFileName.length > 0 ? self.suggestedFileName : (downloadTask.response.suggestedFilename ?: @"nexus_mod.zip");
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
        _thumbCache.countLimit = 90;
        _thumbCache.totalCostLimit = 22 * 1024 * 1024;
    }
    return self;
}

+ (LCMHSwitchCompatHint)inferSwitchCompatForTitle:(NSString *)title summary:(NSString *)summary {
    NSString *text = [[NSString stringWithFormat:@"%@ %@", title ?: @"", summary ?: @""] lowercaseString];
    NSArray<NSString *> *pcScriptWords = @[
        @"reframework", @"ref ", @"ref.", @".lua", @"lua script", @"dinput8", @".dll",
        @"firstnatives", @"reshade", @"overlay", @"dps meter", @"damage meter", @"quest editor",
        @"charm editor", @"item box editor", @"auto-dango", @"auto dango", @"script"
    ];
    for (NSString *w in pcScriptWords) {
        if ([text containsString:w]) return LCMHSwitchCompatLikelyPCScript;
    }
    NSArray<NSString *> *assetWords = @[
        @"armor", @"armour", @"layered", @"weapon", @"skin", @"texture", @"recolor", @"model",
        @"hair", @"face", @"outfit", @"costume", @"voice", @"music", @"bgm", @"sound",
        @"longsword", @"greatsword", @"charge blade", @"switch axe", @"bow", @"dual blades",
        @"hammer", @"lance", @"gunlance", @"insect glaive", @"palico", @"palamute", @"mesh", @"pak", @"fluffy"
    ];
    for (NSString *w in assetWords) {
        if ([text containsString:w]) return LCMHSwitchCompatLikelyAssets;
    }
    return LCMHSwitchCompatNeutral;
}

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
    NSString *q = [NSString stringWithFormat:@"{ games(%@sort: [{ modCount: { direction: DESC } }], count: 25) { nodes { id domainName name modCount } } }", filterPart];

    [self postGraphQLQuery:q completion:^(NSDictionary *dataDict, NSError *error) {
        if (error) {
            // Fallback without sort if API rejects sort on Games
            if (trimmed.length > 0) {
                NSString *q2 = [NSString stringWithFormat:@"{ games(filter: { name: [{ value: \"%@\", op: WILDCARD }] }, count: 25) { nodes { id domainName name modCount } } }", LCMHEscapeGraphQLString(trimmed)];
                [self postGraphQLQuery:q2 completion:^(NSDictionary *d2, NSError *e2) {
                    if (e2 || !d2) { completion(nil, e2 ?: error); return; }
                    [self parseGamesResponse:d2 completion:completion];
                }];
                return;
            }
            completion(nil, error);
            return;
        }
        [self parseGamesResponse:dataDict completion:completion];
    }];
}

- (void)parseGamesResponse:(NSDictionary *)dataDict
                completion:(void (^)(NSArray<LCMHNexusGameItem *> * _Nullable, NSError * _Nullable))completion {
    NSArray *nodes = [dataDict[@"games"][@"nodes"] isKindOfClass:NSArray.class] ? dataDict[@"games"][@"nodes"] : @[];
    NSMutableArray<LCMHNexusGameItem *> *out = [NSMutableArray arrayWithCapacity:nodes.count];
    for (id obj in nodes) {
        if (![obj isKindOfClass:NSDictionary.class]) continue;
        LCMHNexusGameItem *g = [LCMHNexusGameItem new];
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
}

- (void)fetchModsForDomain:(NSString *)gameDomain
                   keyword:(nullable NSString *)keyword
                  sortMode:(LCMHNexusSortMode)sortMode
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

    NSString *q = [NSString stringWithFormat:
        @"{ mods(filter: { gameDomainName: [{ value: \"%@\", op: EQUALS }]%@ }, sort: [{ %@: { direction: DESC } }], count: %ld, offset: %ld) { totalCount nodes { modId gameId name summary author pictureUrl endorsements downloads updatedAt game { domainName } } } }",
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
            m.modId = [obj[@"modId"] integerValue];
            m.gameId = [obj[@"gameId"] integerValue];
            NSDictionary *gObj = [obj[@"game"] isKindOfClass:NSDictionary.class] ? obj[@"game"] : nil;
            m.gameDomain = LCMHNexusStr(gObj[@"domainName"]).length > 0 ? LCMHNexusStr(gObj[@"domainName"]) : gameDomain;
            m.name = LCMHNexusStr(obj[@"name"]);
            m.summary = LCMHNexusStr(obj[@"summary"]);
            m.author = LCMHNexusStr(obj[@"author"]);
            NSString *pic = LCMHNexusStr(obj[@"pictureUrl"]);
            m.pictureUrl = pic.length > 0 ? pic : nil;
            m.endorsements = [obj[@"endorsements"] integerValue];
            m.downloads = [obj[@"downloads"] integerValue];
            m.updatedAt = LCMHNexusStr(obj[@"updatedAt"]);
            m.switchCompatHint = [LCMHNexusClient inferSwitchCompatForTitle:m.name summary:m.summary];
            if (m.modId > 0) [items addObject:m];
        }
        completion(items, total, nil);
    }];
}

- (void)fetchFilesForModId:(NSInteger)modId
                    gameId:(NSInteger)gameId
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
            if (f.fileId > 0) [files addObject:f];
        }

        // Prioritize MAIN -> UPDATE -> OPTIONAL -> MISCELLANEOUS -> OLD_VERSION -> ARCHIVED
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
            if (err || !data) {
                completion(nil, err);
                return;
            }
            NSHTTPURLResponse *http = (NSHTTPURLResponse *)resp;
            if (http.statusCode != 200) {
                NSString *msg = (http.statusCode == 403)
                    ? @"当前 API Key 为免费账号（仅 Premium 会员支持 API 直链），将自动切换至内置 N 网浏览器下载。"
                    : [NSString stringWithFormat:@"N网 API 返回状态 %ld", (long)http.statusCode];
                completion(nil, [NSError errorWithDomain:@"LCMHNexusAPI" code:http.statusCode userInfo:@{NSLocalizedDescriptionKey: msg}]);
                return;
            }
            id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([json isKindOfClass:NSArray.class] && [(NSArray *)json count] > 0) {
                NSDictionary *first = [(NSArray *)json firstObject];
                NSString *uri = [first isKindOfClass:NSDictionary.class] ? LCMHNexusStr(first[@"URI"]) : @"";
                NSURL *dl = uri.length > 0 ? [NSURL URLWithString:uri] : nil;
                completion(dl, dl ? nil : [NSError errorWithDomain:@"LCMHNexusAPI" code:-2 userInfo:@{NSLocalizedDescriptionKey: @"未返回有效下载地址"}]);
                return;
            }
            completion(nil, [NSError errorWithDomain:@"LCMHNexusAPI" code:-3 userInfo:@{NSLocalizedDescriptionKey: @"下载链接解析失败"}]);
        });
    }] resume];
}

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
    if (urlString.length == 0) {
        completion(nil);
        return;
    }
    UIImage *cached = [self.thumbCache objectForKey:urlString];
    if (cached) {
        completion(cached);
        return;
    }
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        completion(nil);
        return;
    }
    [[self.apiSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        UIImage *img = (data.length > 0 && !err) ? [UIImage imageWithData:data] : nil;
        if (img) {
            NSUInteger cost = (NSUInteger)(img.size.width * img.size.height * img.scale * img.scale * 4.0);
            [self.thumbCache setObject:img forKey:urlString cost:cost];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(img);
        });
    }] resume];
}

- (void)purgeThumbnailCache {
    [self.thumbCache removeAllObjects];
}

@end
