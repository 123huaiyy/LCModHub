#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSErrorDomain const LCMHDownloadErrorDomain;

typedef NS_ENUM(NSInteger, LCMHDownloadErrorCode) {
    LCMHDownloadErrorCancelled = 1,
    LCMHDownloadErrorInvalidURL = 2,
    LCMHDownloadErrorHTTPFailed = 3,
    LCMHDownloadErrorAuthOrExpired = 4, // 401/403/410 -> caller may fallback to WKDownload
    LCMHDownloadErrorIOFailed = 5,
    LCMHDownloadErrorRetriesExhausted = 6,
};

@interface LCMHDownloadRequest : NSObject
@property (nonatomic, strong) NSURL *url;
@property (nonatomic, copy, nullable) NSString *suggestedFileName;
@property (nonatomic, copy, nullable) NSString *cookieHeader;
@property (nonatomic, copy, nullable) NSString *referer;
@property (nonatomic, copy, nullable) NSString *userAgent;
@property (nonatomic, copy, nullable) NSDictionary<NSString *, NSString *> *extraHeaders;
@property (nonatomic, assign) NSUInteger maxConnections; // Default 6 (clamped 1..8)
@property (nonatomic, strong, nullable) NSURL *destinationURL; // Optional explicit destination
@end

@interface LCMHDownloadProgress : NSObject
@property (nonatomic, assign) int64_t bytesDownloaded;
@property (nonatomic, assign) int64_t totalBytes; // -1 if unknown
@property (nonatomic, assign) double fraction;    // 0.0..1.0
@property (nonatomic, assign) double bytesPerSecond;
@property (nonatomic, assign) NSUInteger activeConnections;
@property (nonatomic, assign) NSUInteger configuredConnections;
@property (nonatomic, assign) BOOL supportsMultiStream;
@property (nonatomic, assign) BOOL isPaused;
@property (nonatomic, assign) NSUInteger retryCount;
@property (nonatomic, copy) NSString *statusMessage;
@property (nonatomic, copy) NSString *resolvedFileName;
@property (nonatomic, copy) NSString *directURLString;
@end

@interface LCMHDownloadTask : NSObject
@property (nonatomic, readonly) BOOL isPaused;
@property (nonatomic, readonly) BOOL isCancelled;
@property (nonatomic, readonly) BOOL isFinished;
@property (nonatomic, copy, readonly) NSString *directURLString;
- (void)pause;
- (void)resume;
- (void)cancel;
@end

@interface LCMHDownloader : NSObject

+ (instancetype)sharedDownloader;

/// Starts a Motrix/aria2-style multi-stream HTTP Range download with per-chunk auto-retry & breakpoint resume.
/// Falls back cleanly to single-stream download if the server does not support HTTP 206 Partial Content.
- (LCMHDownloadTask *)startDownloadWithRequest:(LCMHDownloadRequest *)request
                                      progress:(nullable void (^)(LCMHDownloadProgress *progress))progress
                                    completion:(void (^)(NSURL * _Nullable localFileURL,
                                                         NSString * _Nullable fileName,
                                                         NSError * _Nullable error))completion;

/// Parses RFC 5987 filename*=UTF-8''... or standard filename="..." from Content-Disposition.
+ (nullable NSString *)parseFilenameFromContentDisposition:(nullable NSString *)header;

/// Parses total file size from HTTP Content-Range (e.g. "bytes 0-0/25899827" -> 25899827, or -1 if unknown).
+ (int64_t)parseTotalLengthFromContentRange:(nullable NSString *)header;

@end

NS_ASSUME_NONNULL_END
