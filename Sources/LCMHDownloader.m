#import "LCMHDownloader.h"
#import "LCMHCommon.h"
#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

NSErrorDomain const LCMHDownloadErrorDomain = @"com.lcmodhub.downloader";

static NSError *LCMHDownloadMakeError(LCMHDownloadErrorCode code, NSString *msg) {
    return [NSError errorWithDomain:LCMHDownloadErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: msg ?: @"下载失败"}];
}

typedef NS_ENUM(NSInteger, LCMHChunkState) {
    LCMHChunkStatePending = 0,
    LCMHChunkStateActive = 1,
    LCMHChunkStateDone = 2,
};

@interface LCMHDownloadChunk : NSObject
@property (nonatomic, assign) NSUInteger index;
@property (nonatomic, assign) int64_t startOffset;
@property (nonatomic, assign) int64_t endOffset; // inclusive
@property (nonatomic, assign) int64_t cursor;    // next byte offset to write
@property (nonatomic, assign) NSUInteger retryCount;
@property (nonatomic, assign) LCMHChunkState state;
@property (nonatomic, strong, nullable) NSURLSessionDataTask *dataTask;
@end

@implementation LCMHDownloadChunk
@end

@implementation LCMHDownloadRequest
- (instancetype)init {
    self = [super init];
    if (self) {
        _maxConnections = 6;
    }
    return self;
}
@end

@implementation LCMHDownloadProgress
- (instancetype)init {
    self = [super init];
    if (self) {
        _totalBytes = -1;
        _statusMessage = @"正在连接下载节点…";
        _resolvedFileName = @"mod_download.zip";
        _directURLString = @"";
    }
    return self;
}
@end

#pragma mark - LCMHDownloadTask Implementation

@interface LCMHDownloadTask () <NSURLSessionDataDelegate>
@property (nonatomic, strong) LCMHDownloadRequest *request;
@property (nonatomic, strong) NSURL *effectiveURL;
@property (nonatomic, copy) NSString *resolvedFileName;
@property (nonatomic, strong) NSURL *finalDestURL;
@property (nonatomic, strong) NSURL *partFileURL;

@property (nonatomic, strong) dispatch_queue_t stateQueue;
@property (nonatomic, strong) NSOperationQueue *delegateQueue;
@property (nonatomic, strong, nullable) NSURLSession *session;

@property (nonatomic, assign) int fd;
@property (nonatomic, assign) int64_t totalBytes;
@property (nonatomic, assign) int64_t bytesDownloaded;
@property (nonatomic, assign) NSUInteger configuredConnections;
@property (nonatomic, assign) NSUInteger currentConcurrency;
@property (nonatomic, assign) BOOL supportsMultiStream;
@property (nonatomic, assign) BOOL singleStreamMode;
@property (nonatomic, assign) NSUInteger probeRetryCount;
@property (nonatomic, assign) NSUInteger singleStreamRetryCount;
@property (nonatomic, assign) NSUInteger totalRetries;

@property (nonatomic, strong, nullable) NSURLSessionDataTask *probeTask;
@property (nonatomic, assign) BOOL probeHandledResponse;
@property (nonatomic, strong, nullable) NSURLSessionDataTask *singleTask;
@property (nonatomic, strong) NSMutableArray<LCMHDownloadChunk *> *chunks;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, LCMHDownloadChunk *> *taskToChunk;

@property (nonatomic, assign) BOOL paused;
@property (nonatomic, assign) BOOL cancelled;
@property (nonatomic, assign) BOOL finished;
@property (nonatomic, copy) NSString *statusMessage;

@property (nonatomic, assign) CFAbsoluteTime lastProgressEmitTime;
@property (nonatomic, assign) CFAbsoluteTime lastSpeedSampleTime;
@property (nonatomic, assign) int64_t lastSpeedSampleBytes;
@property (nonatomic, assign) double smoothedSpeed;

@property (nonatomic, copy, nullable) void (^progressBlock)(LCMHDownloadProgress *progress);
@property (nonatomic, copy, nullable) void (^completionBlock)(NSURL * _Nullable localFileURL, NSString * _Nullable fileName, NSError * _Nullable error);
@end

@implementation LCMHDownloadTask

- (instancetype)initWithRequest:(LCMHDownloadRequest *)request
                       progress:(nullable void (^)(LCMHDownloadProgress *))progress
                     completion:(void (^)(NSURL * _Nullable, NSString * _Nullable, NSError * _Nullable))completion {
    self = [super init];
    if (self) {
        _request = request;
        _effectiveURL = request.url;
        _resolvedFileName = request.suggestedFileName.length > 0
            ? request.suggestedFileName
            : (request.url.lastPathComponent.length > 0 ? request.url.lastPathComponent : @"mod_download.zip");
        _configuredConnections = MAX((NSUInteger)1, MIN((NSUInteger)8, request.maxConnections > 0 ? request.maxConnections : 6));
        _currentConcurrency = _configuredConnections;
        _fd = -1;
        _totalBytes = -1;
        _statusMessage = @"正在探测多线程下载节点…";
        _chunks = [NSMutableArray array];
        _taskToChunk = [NSMutableDictionary dictionary];
        _progressBlock = [progress copy];
        _completionBlock = [completion copy];

        _stateQueue = dispatch_queue_create("com.lcmodhub.downloader.task", DISPATCH_QUEUE_SERIAL);
        _delegateQueue = [NSOperationQueue new];
        _delegateQueue.maxConcurrentOperationCount = 1;
        _delegateQueue.underlyingQueue = _stateQueue;
    }
    return self;
}

- (BOOL)isPaused { return self.paused; }
- (BOOL)isCancelled { return self.cancelled; }
- (BOOL)isFinished { return self.finished; }
- (NSString *)directURLString { return self.effectiveURL.absoluteString ?: self.request.url.absoluteString ?: @""; }

- (void)start {
    dispatch_async(self.stateQueue, ^{
        if (self.cancelled || self.finished) return;
        if (!self.request.url) {
            [self finishLockedWithURL:nil error:LCMHDownloadMakeError(LCMHDownloadErrorInvalidURL, @"下载链接无效")];
            return;
        }

        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
        cfg.timeoutIntervalForRequest = 30.0;
        cfg.timeoutIntervalForResource = 3600.0;
        cfg.HTTPMaximumConnectionsPerHost = 10;
        cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        cfg.URLCache = nil;
        if (@available(iOS 11.0, macOS 10.13, *)) {
            cfg.waitsForConnectivity = YES;
        }
        self.session = [NSURLSession sessionWithConfiguration:cfg delegate:self delegateQueue:self.delegateQueue];
        self.lastSpeedSampleTime = CFAbsoluteTimeGetCurrent();
        self.lastSpeedSampleBytes = 0;

        [self emitProgressLockedForce:YES];
        [self startProbeLocked];
    });
}

- (NSMutableURLRequest *)buildBaseURLRequestForURL:(NSURL *)url {
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url
                                                       cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                   timeoutInterval:30.0];
    req.HTTPMethod = @"GET";
    // Disable transparent gzip so byte-range offsets stay 100% raw & exact.
    [req setValue:@"identity" forHTTPHeaderField:@"Accept-Encoding"];
    [req setValue:@"*/*" forHTTPHeaderField:@"Accept"];
    if (self.request.userAgent.length > 0) {
        [req setValue:self.request.userAgent forHTTPHeaderField:@"User-Agent"];
    } else {
        [req setValue:[NSString stringWithFormat:@"LCModHub/%@ (iOS)", LCMHVersionString] forHTTPHeaderField:@"User-Agent"];
    }
    if (self.request.cookieHeader.length > 0) {
        [req setValue:self.request.cookieHeader forHTTPHeaderField:@"Cookie"];
    }
    if (self.request.referer.length > 0) {
        [req setValue:self.request.referer forHTTPHeaderField:@"Referer"];
    }
    for (NSString *k in self.request.extraHeaders) {
        NSString *v = self.request.extraHeaders[k];
        if (k.length > 0 && v.length > 0) {
            [req setValue:v forHTTPHeaderField:k];
        }
    }
    return req;
}

- (void)prepareDestinationLocked {
    if (self.partFileURL && self.fd >= 0) return;

    NSString *fname = self.resolvedFileName.length > 0 ? self.resolvedFileName : @"mod_download.zip";
    if (self.request.destinationURL) {
        self.finalDestURL = self.request.destinationURL;
    } else {
        NSString *ext = fname.pathExtension;
        NSString *stem = LCMHSanitizeIdentifier(fname.stringByDeletingPathExtension);
        NSString *unique = ext.length > 0
            ? [NSString stringWithFormat:@"%@_%@.%@", stem, [NSUUID.UUID.UUIDString substringToIndex:6], ext]
            : [NSString stringWithFormat:@"%@_%@", stem, [NSUUID.UUID.UUIDString substringToIndex:6]];
        self.finalDestURL = [LCMHDownloadsDirectoryURL() URLByAppendingPathComponent:unique];
    }

    NSFileManager *fm = NSFileManager.defaultManager;
    [fm createDirectoryAtURL:self.finalDestURL.URLByDeletingLastPathComponent
 withIntermediateDirectories:YES
                  attributes:nil
                       error:nil];

    self.partFileURL = [NSURL fileURLWithPath:[self.finalDestURL.path stringByAppendingString:@".lcmhpart"]];
    [fm removeItemAtURL:self.partFileURL error:nil];

    self.fd = open(self.partFileURL.path.fileSystemRepresentation, O_CREAT | O_RDWR | O_TRUNC, 0644);
    if (self.fd >= 0 && self.totalBytes > 0) {
        (void)ftruncate(self.fd, (off_t)self.totalBytes);
    }
}

- (BOOL)writeBytesLocked:(const uint8_t *)buf length:(size_t)len atOffset:(int64_t)offset {
    if (self.fd < 0 || len == 0) return (self.fd >= 0);
    size_t done = 0;
    while (done < len) {
        ssize_t w = pwrite(self.fd, buf + done, len - done, (off_t)(offset + (int64_t)done));
        if (w < 0) {
            if (errno == EINTR) continue;
            return NO;
        }
        if (w == 0) return NO;
        done += (size_t)w;
    }
    return YES;
}

- (void)updateFilenameFromResponseLocked:(NSURLResponse *)response {
    if ([response isKindOfClass:NSHTTPURLResponse.class]) {
        NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
        for (NSString *k in http.allHeaderFields) {
            if ([k.lowercaseString isEqualToString:@"content-disposition"]) {
                NSString *parsed = [LCMHDownloader parseFilenameFromContentDisposition:http.allHeaderFields[k]];
                if (parsed.length > 0) {
                    self.resolvedFileName = parsed;
                    return;
                }
            }
        }
    }
    if (self.request.suggestedFileName.length == 0) {
        NSString *sugg = response.suggestedFilename;
        if (sugg.length > 0 && ![sugg isEqualToString:@"Unknown"]) {
            self.resolvedFileName = sugg;
        } else if (response.URL.lastPathComponent.length > 0) {
            self.resolvedFileName = response.URL.lastPathComponent;
        }
    }
}

- (void)startProbeLocked {
    if (self.cancelled || self.finished || self.paused) return;
    self.probeHandledResponse = NO;
    self.statusMessage = @"正在探测多线程下载节点…";
    [self emitProgressLockedForce:YES];

    NSMutableURLRequest *req = [self buildBaseURLRequestForURL:self.effectiveURL];
    [req setValue:@"bytes=0-0" forHTTPHeaderField:@"Range"];
    self.probeTask = [self.session dataTaskWithRequest:req];
    [self.probeTask resume];
}

- (void)startSingleStreamLockedFromOffset:(int64_t)offset {
    if (self.cancelled || self.finished || self.paused) return;
    self.singleStreamMode = YES;
    self.supportsMultiStream = NO;
    [self prepareDestinationLocked];
    if (self.fd < 0) {
        [self finishLockedWithURL:nil error:LCMHDownloadMakeError(LCMHDownloadErrorIOFailed, @"无法创建临时下载文件（请检查存储空间）")];
        return;
    }

    NSMutableURLRequest *req = [self buildBaseURLRequestForURL:self.effectiveURL];
    if (offset > 0) {
        [req setValue:[NSString stringWithFormat:@"bytes=%lld-", offset] forHTTPHeaderField:@"Range"];
        self.statusMessage = [NSString stringWithFormat:@"单线程断点续传中 (第 %lu 次重试)", (unsigned long)self.singleStreamRetryCount];
    } else {
        self.bytesDownloaded = 0;
        self.statusMessage = @"单线程高速直链下载中…";
    }
    self.singleTask = [self.session dataTaskWithRequest:req];
    [self.singleTask resume];
    [self emitProgressLockedForce:YES];
}

- (void)beginMultiStreamLocked {
    [self prepareDestinationLocked];
    if (self.fd < 0) {
        [self finishLockedWithURL:nil error:LCMHDownloadMakeError(LCMHDownloadErrorIOFailed, @"无法创建临时下载文件（请检查存储空间）")];
        return;
    }

    self.supportsMultiStream = YES;
    self.singleStreamMode = NO;
    [self.chunks removeAllObjects];
    [self.taskToChunk removeAllObjects];

    int64_t chunkSize = 2LL * 1024LL * 1024LL; // 2 MB default
    if (self.totalBytes <= 4LL * 1024LL * 1024LL) {
        chunkSize = 512LL * 1024LL;
    } else if (self.totalBytes <= 24LL * 1024LL * 1024LL) {
        chunkSize = 1024LL * 1024LL;
    } else if (self.totalBytes > 128LL * 1024LL * 1024LL) {
        chunkSize = 4LL * 1024LL * 1024LL;
    }

    if (self.totalBytes < 512LL * 1024LL || self.configuredConnections <= 1) {
        chunkSize = self.totalBytes;
        self.currentConcurrency = 1;
    }

    NSUInteger idx = 0;
    for (int64_t off = 0; off < self.totalBytes; off += chunkSize) {
        LCMHDownloadChunk *c = [LCMHDownloadChunk new];
        c.index = idx++;
        c.startOffset = off;
        c.endOffset = MIN(self.totalBytes - 1, off + chunkSize - 1);
        c.cursor = off;
        c.state = LCMHChunkStatePending;
        [self.chunks addObject:c];
    }

    self.currentConcurrency = MIN(self.currentConcurrency, MAX((NSUInteger)1, self.chunks.count));
    self.statusMessage = (self.currentConcurrency > 1)
        ? [NSString stringWithFormat:@"⚡ %lu 线程分片加速中", (unsigned long)self.currentConcurrency]
        : @"单线程直链下载中";

    [self scheduleWorkersLocked];
    [self emitProgressLockedForce:YES];
}

- (void)scheduleWorkersLocked {
    if (self.cancelled || self.finished || self.paused || !self.supportsMultiStream) return;

    NSUInteger activeCount = 0;
    NSUInteger doneCount = 0;
    for (LCMHDownloadChunk *c in self.chunks) {
        if (c.state == LCMHChunkStateActive) activeCount++;
        else if (c.state == LCMHChunkStateDone) doneCount++;
    }

    if (doneCount == self.chunks.count && self.chunks.count > 0) {
        [self finalizeSuccessLocked];
        return;
    }

    for (LCMHDownloadChunk *c in self.chunks) {
        if (activeCount >= self.currentConcurrency) break;
        if (c.state != LCMHChunkStatePending) continue;

        if (c.cursor > c.endOffset) {
            c.state = LCMHChunkStateDone;
            doneCount++;
            continue;
        }

        NSMutableURLRequest *req = [self buildBaseURLRequestForURL:self.effectiveURL];
        [req setValue:[NSString stringWithFormat:@"bytes=%lld-%lld", c.cursor, c.endOffset] forHTTPHeaderField:@"Range"];
        NSURLSessionDataTask *t = [self.session dataTaskWithRequest:req];
        c.state = LCMHChunkStateActive;
        c.dataTask = t;
        self.taskToChunk[@(t.taskIdentifier)] = c;
        activeCount++;
        [t resume];
    }

    if (doneCount == self.chunks.count && self.chunks.count > 0) {
        [self finalizeSuccessLocked];
    }
}

- (void)finalizeSuccessLocked {
    if (self.finished || self.cancelled) return;
    if (self.fd >= 0) {
        close(self.fd);
        self.fd = -1;
    }
    NSFileManager *fm = NSFileManager.defaultManager;
    [fm removeItemAtURL:self.finalDestURL error:nil];
    NSError *mvErr = nil;
    if (![fm moveItemAtURL:self.partFileURL toURL:self.finalDestURL error:&mvErr]) {
        [self finishLockedWithURL:nil error:mvErr ?: LCMHDownloadMakeError(LCMHDownloadErrorIOFailed, @"保存下载文件失败")];
        return;
    }
    self.statusMessage = @"下载完成，准备解压安装…";
    [self emitProgressLockedForce:YES];
    [self finishLockedWithURL:self.finalDestURL error:nil];
}

- (void)finishLockedWithURL:(nullable NSURL *)fileURL error:(nullable NSError *)error {
    if (self.finished) return;
    self.finished = YES;

    if (self.fd >= 0) {
        close(self.fd);
        self.fd = -1;
    }
    if (!fileURL && self.partFileURL) {
        [NSFileManager.defaultManager removeItemAtURL:self.partFileURL error:nil];
    }

    NSURLSession *s = self.session;
    self.session = nil;
    if (error) {
        [s invalidateAndCancel];
    } else {
        [s finishTasksAndInvalidate];
    }
    [self.taskToChunk removeAllObjects];
    self.probeTask = nil;
    self.singleTask = nil;

    void (^cb)(NSURL *, NSString *, NSError *) = self.completionBlock;
    NSString *fname = [self.resolvedFileName copy];
    self.completionBlock = nil;
    self.progressBlock = nil;
    if (cb) {
        dispatch_async(dispatch_get_main_queue(), ^{
            cb(fileURL, fname, error);
        });
    }
}

- (void)emitProgressLockedForce:(BOOL)force {
    if (!self.progressBlock || self.finished) return;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (!force && (now - self.lastProgressEmitTime) < 0.15) return;
    self.lastProgressEmitTime = now;

    double dt = now - self.lastSpeedSampleTime;
    if (dt >= 0.45) {
        int64_t delta = MAX((int64_t)0, self.bytesDownloaded - self.lastSpeedSampleBytes);
        double inst = (double)delta / dt;
        self.smoothedSpeed = (self.smoothedSpeed <= 1.0) ? inst : (self.smoothedSpeed * 0.65 + inst * 0.35);
        self.lastSpeedSampleTime = now;
        self.lastSpeedSampleBytes = self.bytesDownloaded;
    }
    if (self.paused) self.smoothedSpeed = 0.0;

    NSUInteger activeCount = 0;
    if (self.supportsMultiStream) {
        for (LCMHDownloadChunk *c in self.chunks) {
            if (c.state == LCMHChunkStateActive) activeCount++;
        }
    } else if (self.singleTask || self.probeTask) {
        activeCount = self.paused ? 0 : 1;
    }

    LCMHDownloadProgress *p = [LCMHDownloadProgress new];
    p.bytesDownloaded = self.bytesDownloaded;
    p.totalBytes = self.totalBytes;
    p.fraction = (self.totalBytes > 0) ? MIN(1.0, MAX(0.0, (double)self.bytesDownloaded / (double)self.totalBytes)) : 0.0;
    p.bytesPerSecond = self.smoothedSpeed;
    p.activeConnections = activeCount;
    p.configuredConnections = self.configuredConnections;
    p.supportsMultiStream = self.supportsMultiStream;
    p.isPaused = self.paused;
    p.retryCount = self.totalRetries;
    p.statusMessage = self.statusMessage ?: @"下载中…";
    p.resolvedFileName = self.resolvedFileName ?: @"mod_download.zip";
    p.directURLString = self.directURLString;

    void (^pb)(LCMHDownloadProgress *) = self.progressBlock;
    dispatch_async(dispatch_get_main_queue(), ^{
        pb(p);
    });
}

#pragma mark - Pause / Resume / Cancel

- (void)pause {
    dispatch_async(self.stateQueue, ^{
        if (self.finished || self.cancelled || self.paused) return;
        self.paused = YES;
        self.statusMessage = @"已暂停（支持断点续传）";
        if (self.probeTask) {
            [self.probeTask cancel];
            self.probeTask = nil;
        }
        if (self.singleTask) {
            [self.singleTask cancel];
            self.singleTask = nil;
        }
        for (LCMHDownloadChunk *c in self.chunks) {
            if (c.state == LCMHChunkStateActive) {
                NSURLSessionDataTask *t = c.dataTask;
                c.dataTask = nil;
                c.state = LCMHChunkStatePending;
                if (t) {
                    [self.taskToChunk removeObjectForKey:@(t.taskIdentifier)];
                    [t cancel];
                }
            }
        }
        [self emitProgressLockedForce:YES];
    });
}

- (void)resume {
    dispatch_async(self.stateQueue, ^{
        if (self.finished || self.cancelled || !self.paused) return;
        self.paused = NO;
        self.lastSpeedSampleTime = CFAbsoluteTimeGetCurrent();
        self.lastSpeedSampleBytes = self.bytesDownloaded;

        if (self.supportsMultiStream && self.chunks.count > 0) {
            self.statusMessage = (self.currentConcurrency > 1)
                ? [NSString stringWithFormat:@"⚡ %lu 线程断点续传中", (unsigned long)self.currentConcurrency]
                : @"单线程断点续传中";
            [self scheduleWorkersLocked];
            [self emitProgressLockedForce:YES];
        } else if (self.singleStreamMode) {
            [self startSingleStreamLockedFromOffset:0];
        } else {
            [self startProbeLocked];
        }
    });
}

- (void)cancel {
    dispatch_async(self.stateQueue, ^{
        if (self.finished || self.cancelled) return;
        self.cancelled = YES;
        [self finishLockedWithURL:nil error:LCMHDownloadMakeError(LCMHDownloadErrorCancelled, @"下载已取消")];
    });
}

#pragma mark - NSURLSessionDataDelegate (All run serialized on self.stateQueue)

static NSString *LCMHBaseDomain(NSString *host) {
    NSArray<NSString *> *parts = [host.lowercaseString componentsSeparatedByString:@"."];
    if (parts.count >= 2) {
        return [NSString stringWithFormat:@"%@.%@", parts[parts.count - 2], parts[parts.count - 1]];
    }
    return host.lowercaseString ?: @"";
}

- (void)URLSession:(NSURLSession *)session
              task:(NSURLSessionTask *)task
willPerformHTTPRedirection:(NSHTTPURLResponse *)response
        newRequest:(NSURLRequest *)request
 completionHandler:(void (^)(NSURLRequest * _Nullable))completionHandler {
    NSMutableURLRequest *mut = [request mutableCopy];
    // Preserve Range & Accept-Encoding across redirects; strip Cookie when jumping to an unrelated CDN domain
    NSString *origRange = task.originalRequest.allHTTPHeaderFields[@"Range"];
    if (origRange.length > 0 && mut.allHTTPHeaderFields[@"Range"].length == 0) {
        [mut setValue:origRange forHTTPHeaderField:@"Range"];
    }
    [mut setValue:@"identity" forHTTPHeaderField:@"Accept-Encoding"];
    NSString *fromDom = LCMHBaseDomain(response.URL.host ?: @"");
    NSString *toDom = LCMHBaseDomain(request.URL.host ?: @"");
    if (fromDom.length > 0 && toDom.length > 0 && ![fromDom isEqualToString:toDom]) {
        [mut setValue:nil forHTTPHeaderField:@"Cookie"];
    }
    completionHandler(mut);
}

- (void)URLSession:(NSURLSession *)session
          dataTask:(NSURLSessionDataTask *)dataTask
didReceiveResponse:(NSURLResponse *)response
 completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    if (self.cancelled || self.finished || self.paused) {
        completionHandler(NSURLSessionResponseCancel);
        return;
    }

    NSHTTPURLResponse *http = [response isKindOfClass:NSHTTPURLResponse.class] ? (NSHTTPURLResponse *)response : nil;
    NSInteger code = http ? http.statusCode : 200;

    // 1. Probe task response
    if (dataTask == self.probeTask) {
        self.probeHandledResponse = YES;
        if (response.URL) {
            self.effectiveURL = response.URL;
        }
        [self updateFilenameFromResponseLocked:response];

        if (code == 206) {
            NSString *cr = nil;
            for (NSString *k in http.allHeaderFields) {
                if ([k.lowercaseString isEqualToString:@"content-range"]) {
                    cr = http.allHeaderFields[k];
                    break;
                }
            }
            int64_t total = [LCMHDownloader parseTotalLengthFromContentRange:cr];
            completionHandler(NSURLSessionResponseCancel);
            self.probeTask = nil;
            if (total > 0) {
                self.totalBytes = total;
                [self beginMultiStreamLocked];
            } else {
                [self startSingleStreamLockedFromOffset:0];
            }
            return;
        }

        if (code == 200) {
            // Server ignored Range -> stream directly on this connection!
            self.singleStreamMode = YES;
            self.supportsMultiStream = NO;
            self.totalBytes = response.expectedContentLength;
            self.bytesDownloaded = 0;
            self.singleTask = dataTask;
            self.probeTask = nil;
            [self prepareDestinationLocked];
            if (self.fd < 0) {
                completionHandler(NSURLSessionResponseCancel);
                [self finishLockedWithURL:nil error:LCMHDownloadMakeError(LCMHDownloadErrorIOFailed, @"无法创建临时文件")];
                return;
            }
            self.statusMessage = @"单线程高速直链下载中…";
            [self emitProgressLockedForce:YES];
            completionHandler(NSURLSessionResponseAllow);
            return;
        }

        if (code == 416) {
            completionHandler(NSURLSessionResponseCancel);
            self.probeTask = nil;
            [self startSingleStreamLockedFromOffset:0];
            return;
        }

        completionHandler(NSURLSessionResponseCancel);
        self.probeTask = nil;

        if (code == 401 || code == 403 || code == 410) {
            [self finishLockedWithURL:nil error:LCMHDownloadMakeError(LCMHDownloadErrorAuthOrExpired,
                [NSString stringWithFormat:@"下载直链鉴权拒绝或已过期 (HTTP %ld)", (long)code])];
            return;
        }
        if ((code == 429 || code == 502 || code == 503 || code == 504) && self.probeRetryCount < 3) {
            self.probeRetryCount++;
            self.totalRetries++;
            self.statusMessage = [NSString stringWithFormat:@"🔄 节点繁忙 (HTTP %ld)，自动重试中…", (long)code];
            [self emitProgressLockedForce:YES];
            double delay = 1.5 * self.probeRetryCount;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), self.stateQueue, ^{
                [self startProbeLocked];
            });
            return;
        }
        [self finishLockedWithURL:nil error:LCMHDownloadMakeError(LCMHDownloadErrorHTTPFailed,
            [NSString stringWithFormat:@"服务器返回异常状态码 HTTP %ld", (long)code])];
        return;
    }

    // 2. Single-stream response
    if (dataTask == self.singleTask) {
        [self updateFilenameFromResponseLocked:response];
        if (code == 200 || code == 206) {
            if (code == 200 && self.totalBytes <= 0 && response.expectedContentLength > 0) {
                self.totalBytes = response.expectedContentLength;
            }
            if (code == 200) {
                // Server reset to offset 0
                self.bytesDownloaded = 0;
            }
            completionHandler(NSURLSessionResponseAllow);
            return;
        }
        completionHandler(NSURLSessionResponseCancel);
        if (code == 401 || code == 403 || code == 410) {
            [self finishLockedWithURL:nil error:LCMHDownloadMakeError(LCMHDownloadErrorAuthOrExpired,
                [NSString stringWithFormat:@"直链失效 (HTTP %ld)", (long)code])];
            return;
        }
        return;
    }

    // 3. Multi-stream chunk worker response
    LCMHDownloadChunk *chunk = self.taskToChunk[@(dataTask.taskIdentifier)];
    if (!chunk) {
        completionHandler(NSURLSessionResponseCancel);
        return;
    }

    if (code == 206 || (code == 200 && chunk.cursor == 0 && chunk.endOffset == self.totalBytes - 1)) {
        completionHandler(NSURLSessionResponseAllow);
        return;
    }

    // Rate limit (429 / 503): gracefully back off concurrency and retry chunk!
    if (code == 429 || code == 502 || code == 503 || code == 504) {
        completionHandler(NSURLSessionResponseCancel);
        [self.taskToChunk removeObjectForKey:@(dataTask.taskIdentifier)];
        chunk.dataTask = nil;
        chunk.state = LCMHChunkStatePending;
        if (self.currentConcurrency > 1) {
            self.currentConcurrency = MAX((NSUInteger)1, self.currentConcurrency / 2);
        }
        chunk.retryCount++;
        self.totalRetries++;
        if (chunk.retryCount > 6) {
            [self finishLockedWithURL:nil error:LCMHDownloadMakeError(LCMHDownloadErrorRetriesExhausted,
                [NSString stringWithFormat:@"节点持续限流 (HTTP %ld)，请稍后重试", (long)code])];
            return;
        }
        self.statusMessage = [NSString stringWithFormat:@"🔄 节点限流，已自动降速至 %lu 线程续传…", (unsigned long)self.currentConcurrency];
        [self emitProgressLockedForce:YES];
        double delay = MIN(5.0, 1.2 * chunk.retryCount);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), self.stateQueue, ^{
            [self scheduleWorkersLocked];
        });
        return;
    }

    // Unexpected 200 on non-zero chunk -> fallback cleanly to single stream
    if (code == 200) {
        completionHandler(NSURLSessionResponseCancel);
        for (LCMHDownloadChunk *c in self.chunks) {
            if (c.dataTask) {
                [self.taskToChunk removeObjectForKey:@(c.dataTask.taskIdentifier)];
                [c.dataTask cancel];
                c.dataTask = nil;
            }
        }
        [self.chunks removeAllObjects];
        [self startSingleStreamLockedFromOffset:0];
        return;
    }

    completionHandler(NSURLSessionResponseCancel);
    [self.taskToChunk removeObjectForKey:@(dataTask.taskIdentifier)];
    chunk.dataTask = nil;
    if (code == 401 || code == 403 || code == 410) {
        [self finishLockedWithURL:nil error:LCMHDownloadMakeError(LCMHDownloadErrorAuthOrExpired,
            [NSString stringWithFormat:@"下载链接已过期或被拒绝 (HTTP %ld)", (long)code])];
    } else {
        chunk.state = LCMHChunkStatePending;
        chunk.retryCount++;
        self.totalRetries++;
        if (chunk.retryCount > 6) {
            [self finishLockedWithURL:nil error:LCMHDownloadMakeError(LCMHDownloadErrorHTTPFailed,
                [NSString stringWithFormat:@"分片下载失败 (HTTP %ld)", (long)code])];
        } else {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), self.stateQueue, ^{
                [self scheduleWorkersLocked];
            });
        }
    }
}

- (void)URLSession:(NSURLSession *)session
          dataTask:(NSURLSessionDataTask *)dataTask
    didReceiveData:(NSData *)data {
    if (self.cancelled || self.finished || self.paused || data.length == 0) return;

    if (dataTask == self.singleTask) {
        if (![self writeBytesLocked:(const uint8_t *)data.bytes length:data.length atOffset:self.bytesDownloaded]) {
            [dataTask cancel];
            [self finishLockedWithURL:nil error:LCMHDownloadMakeError(LCMHDownloadErrorIOFailed, @"写入下载文件失败（请检查剩余存储空间）")];
            return;
        }
        self.bytesDownloaded += (int64_t)data.length;
        [self emitProgressLockedForce:NO];
        return;
    }

    LCMHDownloadChunk *chunk = self.taskToChunk[@(dataTask.taskIdentifier)];
    if (!chunk) return;

    int64_t remaining = (chunk.endOffset - chunk.cursor) + 1;
    if (remaining <= 0) return;
    size_t toWrite = (size_t)MIN((uint64_t)data.length, (uint64_t)remaining);
    if (![self writeBytesLocked:(const uint8_t *)data.bytes length:toWrite atOffset:chunk.cursor]) {
        [dataTask cancel];
        [self finishLockedWithURL:nil error:LCMHDownloadMakeError(LCMHDownloadErrorIOFailed, @"写入分片数据失败（请检查剩余存储空间）")];
        return;
    }
    chunk.cursor += (int64_t)toWrite;
    self.bytesDownloaded += (int64_t)toWrite;
    [self emitProgressLockedForce:NO];
}

- (void)URLSession:(NSURLSession *)session
              task:(NSURLSessionTask *)task
didCompleteWithError:(nullable NSError *)error {
    if (self.cancelled || self.finished) return;

    // 1. Probe task completed
    if (task == self.probeTask) {
        self.probeTask = nil;
        if (self.paused || self.probeHandledResponse) return;
        if (error && self.probeRetryCount < 3) {
            self.probeRetryCount++;
            self.totalRetries++;
            self.statusMessage = [NSString stringWithFormat:@"🔄 探测超时，自动重连中 (第 %lu 次)…", (unsigned long)self.probeRetryCount];
            [self emitProgressLockedForce:YES];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * self.probeRetryCount * NSEC_PER_SEC)), self.stateQueue, ^{
                [self startProbeLocked];
            });
            return;
        }
        if (error) {
            [self finishLockedWithURL:nil error:LCMHDownloadMakeError(LCMHDownloadErrorRetriesExhausted,
                [NSString stringWithFormat:@"连接下载节点失败：%@", error.localizedDescription ?: @"请求超时"])];
        }
        return;
    }

    // 2. Single-stream task completed
    if (task == self.singleTask) {
        self.singleTask = nil;
        if (self.paused) return;
        if (!error) {
            if (self.totalBytes > 0 && self.bytesDownloaded < self.totalBytes && self.singleStreamRetryCount < 4) {
                self.singleStreamRetryCount++;
                self.totalRetries++;
                int64_t resumeOff = self.bytesDownloaded;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), self.stateQueue, ^{
                    [self startSingleStreamLockedFromOffset:resumeOff];
                });
                return;
            }
            [self finalizeSuccessLocked];
            return;
        }
        if (self.singleStreamRetryCount < 4) {
            self.singleStreamRetryCount++;
            self.totalRetries++;
            int64_t resumeOff = self.bytesDownloaded;
            self.statusMessage = [NSString stringWithFormat:@"🔄 网络波动，单线程自动续传 (第 %lu 次)…", (unsigned long)self.singleStreamRetryCount];
            [self emitProgressLockedForce:YES];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * self.singleStreamRetryCount * NSEC_PER_SEC)), self.stateQueue, ^{
                [self startSingleStreamLockedFromOffset:resumeOff];
            });
            return;
        }
        [self finishLockedWithURL:nil error:LCMHDownloadMakeError(LCMHDownloadErrorRetriesExhausted,
            [NSString stringWithFormat:@"下载多次重试后仍中断：%@", error.localizedDescription ?: @"网络超时"])];
        return;
    }

    // 3. Multi-stream chunk worker completed
    LCMHDownloadChunk *chunk = self.taskToChunk[@(task.taskIdentifier)];
    if (!chunk) return;
    [self.taskToChunk removeObjectForKey:@(task.taskIdentifier)];
    chunk.dataTask = nil;

    if (self.paused) {
        chunk.state = LCMHChunkStatePending;
        return;
    }

    if (!error && chunk.cursor > chunk.endOffset) {
        chunk.state = LCMHChunkStateDone;
        self.statusMessage = (self.currentConcurrency > 1)
            ? [NSString stringWithFormat:@"⚡ %lu 线程分片加速中", (unsigned long)self.currentConcurrency]
            : @"单线程直链下载中";
        [self emitProgressLockedForce:NO];
        [self scheduleWorkersLocked];
        return;
    }

    // Chunk failed or closed short -> micro-resume from chunk.cursor!
    chunk.state = LCMHChunkStatePending;
    chunk.retryCount++;
    self.totalRetries++;
    if (chunk.retryCount > 6) {
        [self finishLockedWithURL:nil error:LCMHDownloadMakeError(LCMHDownloadErrorRetriesExhausted,
            [NSString stringWithFormat:@"分片多次重连失败：%@", error.localizedDescription ?: @"节点连接中断"])];
        return;
    }

    self.statusMessage = [NSString stringWithFormat:@"🔄 节点波动，分片自动断点续传 (第 %lu 次)", (unsigned long)self.totalRetries];
    [self emitProgressLockedForce:YES];
    double delay = MIN(5.0, 0.8 * chunk.retryCount);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), self.stateQueue, ^{
        [self scheduleWorkersLocked];
    });
}

@end

#pragma mark - LCMHDownloader Facade & HTTP Header Parsers

@implementation LCMHDownloader

+ (instancetype)sharedDownloader {
    static LCMHDownloader *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[LCMHDownloader alloc] init];
    });
    return inst;
}

- (LCMHDownloadTask *)startDownloadWithRequest:(LCMHDownloadRequest *)request
                                      progress:(nullable void (^)(LCMHDownloadProgress *))progress
                                    completion:(void (^)(NSURL * _Nullable, NSString * _Nullable, NSError * _Nullable))completion {
    LCMHDownloadTask *task = [[LCMHDownloadTask alloc] initWithRequest:request progress:progress completion:completion];
    [task start];
    return task;
}

+ (nullable NSString *)parseFilenameFromContentDisposition:(nullable NSString *)header {
    if (header.length == 0) return nil;
    // 1. RFC 5987: filename*=UTF-8''encoded_name
    NSRegularExpression *rxExt = [NSRegularExpression regularExpressionWithPattern:@"filename\\*\\s*=\\s*[^']*'[^']*'([^;\\r\\n]+)"
                                                                         options:NSRegularExpressionCaseInsensitive
                                                                           error:nil];
    NSTextCheckingResult *mExt = [rxExt firstMatchInString:header options:0 range:NSMakeRange(0, header.length)];
    if (mExt && mExt.numberOfRanges > 1) {
        NSString *raw = [[header substringWithRange:[mExt rangeAtIndex:1]] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSString *decoded = raw.stringByRemovingPercentEncoding ?: raw;
        decoded = [decoded stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"\"'"]];
        if (decoded.length > 0) return decoded.lastPathComponent;
    }
    // 2. Standard: filename="name.zip" or filename=name.zip
    NSRegularExpression *rxStd = [NSRegularExpression regularExpressionWithPattern:@"filename\\s*=\\s*\"?([^\";\\r\\n]+)\"?"
                                                                         options:NSRegularExpressionCaseInsensitive
                                                                           error:nil];
    NSTextCheckingResult *mStd = [rxStd firstMatchInString:header options:0 range:NSMakeRange(0, header.length)];
    if (mStd && mStd.numberOfRanges > 1) {
        NSString *name = [[header substringWithRange:[mStd rangeAtIndex:1]] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (name.length > 0) return name.lastPathComponent;
    }
    return nil;
}

+ (int64_t)parseTotalLengthFromContentRange:(nullable NSString *)header {
    if (header.length == 0) return -1;
    NSRange slash = [header rangeOfString:@"/" options:NSBackwardsSearch];
    if (slash.location == NSNotFound || slash.location + 1 >= header.length) return -1;
    NSString *tail = [[header substringFromIndex:slash.location + 1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([tail isEqualToString:@"*"] || tail.length == 0) return -1;
    long long v = [tail longLongValue];
    return v > 0 ? (int64_t)v : -1;
}

@end
