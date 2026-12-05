#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString * const LCMHVersionString;
extern NSString * const LCMHGitHubRepo;
extern NSNotificationName const LCMHModsDidChangeNotification;
extern NSNotificationName const LCMHSettingsDidChangeNotification;
extern NSNotificationName const LCMHPrepareForGameLaunchNotification;

typedef NS_ENUM(NSInteger, LCMHArchiveFormat) {
    LCMHArchiveFormatUnknown = 0,
    LCMHArchiveFormatZIP,
    LCMHArchiveFormatRAR,
    LCMHArchiveFormat7Z,
    LCMHArchiveFormatTAR,
    LCMHArchiveFormatKPKAPak,
    LCMHArchiveFormatSwitchNRO,
    LCMHArchiveFormatCheatText,
    LCMHArchiveFormatSingleModFile,
    LCMHArchiveFormatDirectory,
};

FOUNDATION_EXPORT NSString *LCMHBuildCommit(void);
FOUNDATION_EXPORT NSURL *LCMHSupportDirectoryURL(void);
FOUNDATION_EXPORT NSURL *LCMHStagingRootURL(void);
FOUNDATION_EXPORT NSURL *LCMHDownloadsDirectoryURL(void);
FOUNDATION_EXPORT NSURL *LCMHThumbCacheDirectoryURL(void);
FOUNDATION_EXPORT NSURL *LCMHLogFileURL(void);

FOUNDATION_EXPORT void LCMHLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
FOUNDATION_EXPORT NSString *LCMHReadRecentLogs(NSUInteger maxBytes);
FOUNDATION_EXPORT void LCMHClearLogs(void);

FOUNDATION_EXPORT BOOL LCMHIsSafeRelativePath(NSString *path);
FOUNDATION_EXPORT NSString * _Nullable LCMHNormalizeSafeRelativePath(NSString *rawPath);
FOUNDATION_EXPORT NSString *LCMHCanonicalExistingPath(NSURL *url);
FOUNDATION_EXPORT NSString *LCMHSanitizeIdentifier(NSString *raw);
FOUNDATION_EXPORT NSString *LCMHSanitizeModFolderName(NSString *raw);
FOUNDATION_EXPORT NSString *LCMHFormatBytes(uint64_t bytes);
FOUNDATION_EXPORT LCMHArchiveFormat LCMHDetectArchiveFormatAtURL(NSURL *fileURL);

FOUNDATION_EXPORT NSDictionary * _Nullable LCMHReadJSONFile(NSURL *url);
FOUNDATION_EXPORT BOOL LCMHWriteJSONFile(id jsonObject, NSURL *url, NSError **error);

NS_ASSUME_NONNULL_END
