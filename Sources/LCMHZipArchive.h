#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSErrorDomain const LCMHZipErrorDomain;

typedef NS_ENUM(NSInteger, LCMHZipErrorCode) {
    LCMHZipErrorInvalidFormat = 1,
    LCMHZipErrorUnsafePath = 2,
    LCMHZipErrorSizeLimitExceeded = 3,
    LCMHZipErrorTooManyEntries = 4,
    LCMHZipErrorDecompressionFailed = 5,
    LCMHZipErrorCRCMismatch = 6,
    LCMHZipErrorIOFailed = 7,
};

@interface LCMHZipLimits : NSObject
@property (nonatomic, assign) NSUInteger maxEntries;
@property (nonatomic, assign) uint64_t maxSingleFileBytes;
@property (nonatomic, assign) uint64_t maxTotalUncompressedBytes;
+ (instancetype)defaultModArchiveLimits;
@end

@interface LCMHZipArchive : NSObject

/// Streams a ZIP archive directly to disk with path-traversal protection, symlink blocking,
/// Windows backslash normalization, CRC32 validation, and low peak RAM usage.
+ (BOOL)extractZipAtURL:(NSURL *)zipURL
         toDirectoryURL:(NSURL *)destDir
                 limits:(nullable LCMHZipLimits *)limits
               progress:(nullable void (^)(NSUInteger extractedCount, NSUInteger totalCount))progress
                  error:(NSError **)error;

/// Creates a standard ZIP archive from in-memory entries (used for backups & unit tests).
+ (BOOL)createZipAtURL:(NSURL *)zipURL
           fromEntries:(NSDictionary<NSString *, NSData *> *)entries
                 error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
