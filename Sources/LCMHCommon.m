#import "LCMHCommon.h"
#import <os/log.h>
#include <limits.h>
#include <stdlib.h>
#include <string.h>

#ifndef LCMH_BUILD_COMMIT
#define LCMH_BUILD_COMMIT @"dev"
#endif

NSString * const LCMHVersionString = @"1.6.0";
NSString * const LCMHGitHubRepo = @"123huaiyy/LCModHub";
NSNotificationName const LCMHModsDidChangeNotification = @"LCMHModsDidChangeNotification";
NSNotificationName const LCMHSettingsDidChangeNotification = @"LCMHSettingsDidChangeNotification";
NSNotificationName const LCMHPrepareForGameLaunchNotification = @"LCATPrepareForGameLaunchNotification";

static dispatch_queue_t LCMHLogQueue(void) {
    static dispatch_queue_t q = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        q = dispatch_queue_create("com.lcmodhub.log", DISPATCH_QUEUE_SERIAL);
    });
    return q;
}

NSString *LCMHBuildCommit(void) {
    return LCMH_BUILD_COMMIT;
}

NSURL *LCMHSupportDirectoryURL(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *docs = [fm URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].lastObject;
    if (!docs) {
        docs = [NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES];
    }
    NSURL *dir = [docs URLByAppendingPathComponent:@"LCModHub" isDirectory:YES];
    if (![fm fileExistsAtPath:dir.path]) {
        [fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];
    }
    return dir;
}

NSURL *LCMHStagingRootURL(void) {
    NSURL *dir = [LCMHSupportDirectoryURL() URLByAppendingPathComponent:@"StagedMods" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}

NSURL *LCMHDownloadsDirectoryURL(void) {
    NSURL *dir = [LCMHSupportDirectoryURL() URLByAppendingPathComponent:@"Downloads" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}

NSURL *LCMHThumbCacheDirectoryURL(void) {
    NSURL *dir = [LCMHSupportDirectoryURL() URLByAppendingPathComponent:@"ThumbCache" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}

NSURL *LCMHLogFileURL(void) {
    NSURL *logsDir = [LCMHSupportDirectoryURL() URLByAppendingPathComponent:@"Logs" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:logsDir withIntermediateDirectories:YES attributes:nil error:nil];
    return [logsDir URLByAppendingPathComponent:@"lcmodhub.log"];
}

void LCMHLog(NSString *format, ...) {
    if (!format) return;
    va_list args;
    va_start(args, format);
    NSString *msg = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);

    static os_log_t logger = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        logger = os_log_create("com.lcmodhub.tweak", "general");
    });
    os_log(logger, "%{public}@", msg);

    NSDateFormatter *df = [NSDateFormatter new];
    df.dateFormat = @"HH:mm:ss";
    NSString *line = [NSString stringWithFormat:@"[%@] %@\n", [df stringFromDate:NSDate.date], msg];

    dispatch_async(LCMHLogQueue(), ^{
        NSURL *url = LCMHLogFileURL();
        NSFileManager *fm = NSFileManager.defaultManager;
        NSDictionary *attrs = [fm attributesOfItemAtPath:url.path error:nil];
        if ([attrs[NSFileSize] unsignedLongLongValue] > 512 * 1024) {
            [fm removeItemAtURL:url error:nil];
        }
        NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
        if (!data) return;
        if (![fm fileExistsAtPath:url.path]) {
            [data writeToURL:url atomically:YES];
        } else {
            NSFileHandle *fh = [NSFileHandle fileHandleForWritingToURL:url error:nil];
            if (fh) {
                [fh seekToEndOfFile];
                [fh writeData:data];
                [fh closeFile];
            }
        }
    });
}

NSString *LCMHReadRecentLogs(NSUInteger maxBytes) {
    __block NSString *result = @"";
    dispatch_sync(LCMHLogQueue(), ^{
        NSData *data = [NSData dataWithContentsOfURL:LCMHLogFileURL()];
        if (data.length == 0) {
            result = @"（暂无运行日志）";
            return;
        }
        if (maxBytes > 0 && data.length > maxBytes) {
            data = [data subdataWithRange:NSMakeRange(data.length - maxBytes, maxBytes)];
        }
        result = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"";
    });
    return result;
}

void LCMHClearLogs(void) {
    dispatch_async(LCMHLogQueue(), ^{
        [NSFileManager.defaultManager removeItemAtURL:LCMHLogFileURL() error:nil];
    });
}

BOOL LCMHIsSafeRelativePath(NSString *path) {
    if (![path isKindOfClass:NSString.class] || path.length == 0) return NO;
    if ([path hasPrefix:@"/"] || [path hasPrefix:@"~"] || [path containsString:@"\\"]) return NO;
    if ([path containsString:@"\0"]) return NO;
    // Reject Windows drive letter prefixes like C:
    if (path.length >= 2 && [path characterAtIndex:1] == ':') return NO;
    NSArray<NSString *> *components = [path componentsSeparatedByString:@"/"];
    for (NSString *comp in components) {
        if (comp.length == 0 || [comp isEqualToString:@"."] || [comp isEqualToString:@".."]) {
            return NO;
        }
        for (NSUInteger i = 0; i < comp.length; i++) {
            unichar c = [comp characterAtIndex:i];
            if (c < 0x20 || c == 0x7F) return NO;
        }
    }
    return YES;
}

NSString * _Nullable LCMHNormalizeSafeRelativePath(NSString *rawPath) {
    if (![rawPath isKindOfClass:NSString.class] || rawPath.length == 0) return nil;
    NSString *s = [rawPath stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];
    // Strip leading ./ or /
    while ([s hasPrefix:@"/"]) {
        s = [s substringFromIndex:1];
    }
    while ([s hasPrefix:@"./"]) {
        s = [s substringFromIndex:2];
    }
    while ([s hasSuffix:@"/"]) {
        s = [s substringToIndex:s.length - 1];
    }
    // Collapse redundant slashes and no-op /./ segments
    while ([s containsString:@"//"]) {
        s = [s stringByReplacingOccurrencesOfString:@"//" withString:@"/"];
    }
    while ([s containsString:@"/./"]) {
        s = [s stringByReplacingOccurrencesOfString:@"/./" withString:@"/"];
    }
    if (s.length == 0) return nil;
    return LCMHIsSafeRelativePath(s) ? s : nil;
}

NSString *LCMHCanonicalExistingPath(NSURL *url) {
    if (!url) return @"";
    NSString *p = url.path;
    if (p.length == 0) return @"";
    char resolved[PATH_MAX];
    if (realpath(p.fileSystemRepresentation, resolved) != NULL) {
        NSString *rp = [NSFileManager.defaultManager stringWithFileSystemRepresentation:resolved length:strlen(resolved)];
        if (rp.length > 0) return rp;
    }
    return url.URLByResolvingSymlinksInPath.path ?: p;
}

NSString *LCMHSanitizeIdentifier(NSString *raw) {
    if (![raw isKindOfClass:NSString.class] || raw.length == 0) return @"item";
    NSMutableString *out = [NSMutableString stringWithCapacity:raw.length];
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-"];
    for (NSUInteger i = 0; i < raw.length; i++) {
        unichar c = [raw characterAtIndex:i];
        if ([allowed characterIsMember:c]) {
            [out appendFormat:@"%C", c];
        } else {
            [out appendString:@"_"];
        }
    }
    while ([out hasPrefix:@"."] || [out hasPrefix:@"_"]) {
        [out deleteCharactersInRange:NSMakeRange(0, 1)];
    }
    if (out.length == 0) return @"item";
    if (out.length > 64) return [out substringToIndex:64];
    return out;
}

NSString *LCMHSanitizeModFolderName(NSString *raw) {
    if (![raw isKindOfClass:NSString.class] || raw.length == 0) return @"Mod";
    NSMutableString *out = [NSMutableString stringWithCapacity:raw.length];
    NSCharacterSet *forbidden = [NSCharacterSet characterSetWithCharactersInString:@"/\\:*?\"<>|"];
    for (NSUInteger i = 0; i < raw.length; i++) {
        unichar c = [raw characterAtIndex:i];
        if (c < 0x20 || c == 0x7F || [forbidden characterIsMember:c]) {
            [out appendString:@"_"];
        } else {
            [out appendFormat:@"%C", c];
        }
    }
    NSString *trimmed = [out stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    // Strip leading dots so SMAPI / Unix hidden-folder rules never silently disable the deployed mod.
    while ([trimmed hasPrefix:@"."]) {
        trimmed = [[trimmed substringFromIndex:1] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    }
    if (trimmed.length == 0 || [trimmed isEqualToString:@"."] || [trimmed isEqualToString:@".."]) {
        return @"Mod";
    }
    if (trimmed.length > 96) {
        return [trimmed substringToIndex:96];
    }
    return trimmed;
}

NSString *LCMHFormatBytes(uint64_t bytes) {
    if (bytes < 1024ULL) {
        return [NSString stringWithFormat:@"%llu B", bytes];
    } else if (bytes < 1024ULL * 1024ULL) {
        return [NSString stringWithFormat:@"%.1f KB", (double)bytes / 1024.0];
    } else if (bytes < 1024ULL * 1024ULL * 1024ULL) {
        return [NSString stringWithFormat:@"%.2f MB", (double)bytes / (1024.0 * 1024.0)];
    } else {
        return [NSString stringWithFormat:@"%.2f GB", (double)bytes / (1024.0 * 1024.0 * 1024.0)];
    }
}

LCMHArchiveFormat LCMHDetectArchiveFormatAtURL(NSURL *fileURL) {
    if (!fileURL) return LCMHArchiveFormatUnknown;
    BOOL isDir = NO;
    if ([NSFileManager.defaultManager fileExistsAtPath:fileURL.path isDirectory:&isDir] && isDir) {
        return LCMHArchiveFormatDirectory;
    }
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingFromURL:fileURL error:nil];
    NSData *head = fh ? [fh readDataOfLength:32] : nil;
    [fh closeFile];

    const uint8_t *b = (const uint8_t *)head.bytes;
    NSUInteger len = head.length;

    // ZIP: PK\x03\x04 or PK\x05\x06 or PK\x07\x08
    if (len >= 4 && b[0] == 0x50 && b[1] == 0x4B &&
        ((b[2] == 0x03 && b[3] == 0x04) || (b[2] == 0x05 && b[3] == 0x06) || (b[2] == 0x07 && b[3] == 0x08))) {
        return LCMHArchiveFormatZIP;
    }
    // RAR4 / RAR5: Rar!\x1A\x07
    if (len >= 6 && b[0] == 0x52 && b[1] == 0x61 && b[2] == 0x72 && b[3] == 0x21 && b[4] == 0x1A && b[5] == 0x07) {
        return LCMHArchiveFormatRAR;
    }
    // 7z: 37 7A BC AF 27 1C
    if (len >= 6 && b[0] == 0x37 && b[1] == 0x7A && b[2] == 0xBC && b[3] == 0xAF && b[4] == 0x27 && b[5] == 0x1C) {
        return LCMHArchiveFormat7Z;
    }
    // RE Engine PAK: "KPKA"
    if (len >= 4 && b[0] == 'K' && b[1] == 'P' && b[2] == 'K' && b[3] == 'A') {
        return LCMHArchiveFormatKPKAPak;
    }
    // Switch NRO: magic "NRO0" at offset 0x10
    if (len >= 20 && b[16] == 'N' && b[17] == 'R' && b[18] == 'O' && b[19] == '0') {
        return LCMHArchiveFormatSwitchNRO;
    }

    // Godot PCK: "GDPC"
    if (len >= 4 && b[0] == 'G' && b[1] == 'D' && b[2] == 'P' && b[3] == 'C') {
        return LCMHArchiveFormatSingleModFile;
    }

    // GZIP (1F 8B) or XZ (FD 37 7A 58 5A 00) -> .tar.gz / .tar.xz
    if ((len >= 2 && b[0] == 0x1F && b[1] == 0x8B) ||
        (len >= 6 && b[0] == 0xFD && b[1] == 0x37 && b[2] == 0x7A && b[3] == 0x58 && b[4] == 0x5A && b[5] == 0x00)) {
        return LCMHArchiveFormatTAR;
    }

    NSString *ext = fileURL.pathExtension.lowercaseString;
    if ([ext isEqualToString:@"zip"]) return LCMHArchiveFormatZIP;
    if ([ext isEqualToString:@"rar"]) return LCMHArchiveFormatRAR;
    if ([ext isEqualToString:@"7z"]) return LCMHArchiveFormat7Z;
    if ([ext isEqualToString:@"tar"] || [ext isEqualToString:@"tgz"] || [ext isEqualToString:@"txz"] || [ext isEqualToString:@"gz"] || [ext isEqualToString:@"xz"]) return LCMHArchiveFormatTAR;
    if ([ext isEqualToString:@"pak"]) return LCMHArchiveFormatKPKAPak;
    if ([ext isEqualToString:@"nro"]) return LCMHArchiveFormatSwitchNRO;
    if ([ext isEqualToString:@"pck"] || [ext isEqualToString:@"dll"]) return LCMHArchiveFormatSingleModFile;
    if ([ext isEqualToString:@"txt"] || [ext isEqualToString:@"pchtxt"]) return LCMHArchiveFormatCheatText;
    return LCMHArchiveFormatUnknown;
}

NSDictionary * _Nullable LCMHReadJSONFile(NSURL *url) {
    if (!url) return nil;
    NSData *data = [NSData dataWithContentsOfURL:url];
    if (data.length == 0) return nil;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return [obj isKindOfClass:NSDictionary.class] ? (NSDictionary *)obj : nil;
}

BOOL LCMHWriteJSONFile(id jsonObject, NSURL *url, NSError **error) {
    if (!jsonObject || !url) return NO;
    NSData *data = [NSJSONSerialization dataWithJSONObject:jsonObject options:NSJSONWritingPrettyPrinted error:error];
    if (!data) return NO;
    [NSFileManager.defaultManager createDirectoryAtURL:url.URLByDeletingLastPathComponent
                           withIntermediateDirectories:YES
                                            attributes:nil
                                                 error:nil];
    return [data writeToURL:url options:NSDataWritingAtomic error:error];
}
