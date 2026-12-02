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
    LCMHZipErrorEncryptedArchive = 8,
};

@interface LCMHZipLimits : NSObject
@property (nonatomic, assign) NSUInteger maxEntries;
@property (nonatomic, assign) uint64_t maxSingleFileBytes;
@property (nonatomic, assign) uint64_t maxTotalUncompressedBytes;
+ (instancetype)defaultModArchiveLimits;
@end

@interface LCMHZipArchive : NSObject

/// Universal safe streaming extractor supporting .zip, .rar (RAR4 & RAR5), .7z (LZMA/LZMA2),
/// and .tar / .tar.gz / .tar.xz via statically linked libarchive + liblzma + libz.
/// Enforces path-traversal protection, symlink blocking, Windows backslash normalization, and size limits.
+ (BOOL)extractArchiveAtURL:(NSURL *)archiveURL
             toDirectoryURL:(NSURL *)destDir
                     limits:(nullable LCMHZipLimits *)limits
                   progress:(nullable void (^)(NSUInteger extractedCount, NSUInteger totalCount))progress
                      error:(NSError **)error;

/// Legacy ZIP entry point (delegates to native fast streaming ZIP extractor with libarchive fallback).
+ (BOOL)extractZipAtURL:(NSURL *)zipURL
         toDirectoryURL:(NSURL *)destDir
                 limits:(nullable LCMHZipLimits *)limits
               progress:(nullable void (^)(NSUInteger extractedCount, NSUInteger totalCount))progress
                  error:(NSError **)error;

/// Creates a standard ZIP archive from in-memory entries (used for backups & unit tests).
+ (BOOL)createZipAtURL:(NSURL *)zipURL
           fromEntries:(NSDictionary<NSString *, NSData *> *)entries
                 error:(NSError **)error;

/// Returns YES if built with statically linked libarchive (RAR4/RAR5/7z/TAR/ZIP).
+ (BOOL)supportsUniversalFormats;

@end

NS_ASSUME_NONNULL_END
