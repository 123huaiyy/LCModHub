#import "LCMHZipArchive.h"
#import "LCMHCommon.h"
#import <zlib.h>
#include <stdio.h>
#include <sys/stat.h>

#ifdef LCMH_USE_LIBARCHIVE
#include <archive.h>
#include <archive_entry.h>
#endif

NSErrorDomain const LCMHZipErrorDomain = @"com.lcmodhub.zip";

static NSError *LCMHZipMakeError(LCMHZipErrorCode code, NSString *msg) {
    return [NSError errorWithDomain:LCMHZipErrorDomain code:code userInfo:@{NSLocalizedDescriptionKey: msg ?: @"解压错误"}];
}

static inline uint16_t LCMHReadU16(const uint8_t *p) {
    return (uint16_t)p[0] | ((uint16_t)p[1] << 8);
}
static inline uint32_t LCMHReadU32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}
static inline uint64_t LCMHReadU64(const uint8_t *p) {
    return (uint64_t)LCMHReadU32(p) | ((uint64_t)LCMHReadU32(p + 4) << 32);
}
static inline void LCMHAppendU16(NSMutableData *d, uint16_t v) {
    uint8_t b[2] = { (uint8_t)(v & 0xFF), (uint8_t)((v >> 8) & 0xFF) };
    [d appendBytes:b length:2];
}
static inline void LCMHAppendU32(NSMutableData *d, uint32_t v) {
    uint8_t b[4] = {
        (uint8_t)(v & 0xFF), (uint8_t)((v >> 8) & 0xFF),
        (uint8_t)((v >> 16) & 0xFF), (uint8_t)((v >> 24) & 0xFF)
    };
    [d appendBytes:b length:4];
}

static NSString * _Nullable LCMHDecodeArchiveFilename(const uint8_t *bytes, size_t len, BOOL allowFallback) {
    if (len == 0) return nil;
    NSString *s = [[NSString alloc] initWithBytes:bytes length:len encoding:NSUTF8StringEncoding];
    if (s) return s;
    if (allowFallback) {
        NSStringEncoding gb = CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000);
        s = [[NSString alloc] initWithBytes:bytes length:len encoding:gb];
        if (s) return s;
        s = [[NSString alloc] initWithBytes:bytes length:len encoding:NSShiftJISStringEncoding];
        if (s) return s;
        s = [[NSString alloc] initWithBytes:bytes length:len encoding:NSISOLatin1StringEncoding];
        if (s) return s;
    }
    return nil;
}

static BOOL LCMHInflateToFile(const uint8_t *src,
                              size_t srcLen,
                              FILE *outFile,
                              uint64_t maxOutBytes,
                              uint64_t *writtenOut,
                              uint32_t *crcOut,
                              NSError **error) {
    z_stream strm;
    memset(&strm, 0, sizeof(strm));
    if (inflateInit2(&strm, -MAX_WBITS) != Z_OK) {
        if (error) *error = LCMHZipMakeError(LCMHZipErrorDecompressionFailed, @"zlib inflateInit2 失败");
        return NO;
    }

    size_t inOffset = 0;
    uint8_t outChunk[65536];
    uint64_t totalOut = 0;
    uLong crc = crc32(0L, Z_NULL, 0);
    int ret = Z_OK;

    while (ret != Z_STREAM_END) {
        if (strm.avail_in == 0 && inOffset < srcLen) {
            size_t step = MIN(srcLen - inOffset, (size_t)UINT32_MAX);
            strm.next_in = (Bytef *)(src + inOffset);
            strm.avail_in = (uInt)step;
            inOffset += step;
        }
        strm.next_out = outChunk;
        strm.avail_out = sizeof(outChunk);
        ret = inflate(&strm, Z_NO_FLUSH);
        if (ret != Z_OK && ret != Z_STREAM_END) {
            inflateEnd(&strm);
            if (error) *error = LCMHZipMakeError(LCMHZipErrorDecompressionFailed, @"ZIP 压缩数据流损坏");
            return NO;
        }
        size_t produced = sizeof(outChunk) - strm.avail_out;
        if (produced > 0) {
            if (totalOut + produced > maxOutBytes) {
                inflateEnd(&strm);
                if (error) *error = LCMHZipMakeError(LCMHZipErrorSizeLimitExceeded, @"单个文件解压体积超出安全限制");
                return NO;
            }
            if (fwrite(outChunk, 1, produced, outFile) != produced) {
                inflateEnd(&strm);
                if (error) *error = LCMHZipMakeError(LCMHZipErrorIOFailed, @"写入解压文件失败（请检查剩余存储空间）");
                return NO;
            }
            crc = crc32(crc, outChunk, (uInt)produced);
            totalOut += produced;
        }
        if (ret == Z_OK && strm.avail_in == 0 && inOffset >= srcLen && produced == 0) {
            inflateEnd(&strm);
            if (error) *error = LCMHZipMakeError(LCMHZipErrorDecompressionFailed, @"ZIP 压缩流意外截断");
            return NO;
        }
    }
    inflateEnd(&strm);
    if (writtenOut) *writtenOut = totalOut;
    if (crcOut) *crcOut = (uint32_t)crc;
    return YES;
}

static NSData * _Nullable LCMHDeflateRaw(NSData *input, BOOL *didCompressOut) {
    if (didCompressOut) *didCompressOut = NO;
    if (input.length == 0) return [NSData data];

    z_stream strm;
    memset(&strm, 0, sizeof(strm));
    if (deflateInit2(&strm, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY) != Z_OK) {
        return nil;
    }

    NSMutableData *output = [NSMutableData dataWithLength:MAX((NSUInteger)64, input.length / 2)];
    strm.next_in = (Bytef *)input.bytes;
    strm.avail_in = (uInt)input.length;

    int status = Z_OK;
    while (status == Z_OK) {
        if (strm.total_out >= output.length) {
            [output increaseLengthBy:MAX((NSUInteger)16384, input.length / 4)];
        }
        strm.next_out = (Bytef *)output.mutableBytes + strm.total_out;
        strm.avail_out = (uInt)(output.length - strm.total_out);
        status = deflate(&strm, Z_FINISH);
    }
    deflateEnd(&strm);
    if (status != Z_STREAM_END) return nil;
    output.length = strm.total_out;
    if (didCompressOut) *didCompressOut = YES;
    return output;
}

@implementation LCMHZipLimits

+ (instancetype)defaultModArchiveLimits {
    LCMHZipLimits *limits = [LCMHZipLimits new];
    limits.maxEntries = 25000;
    limits.maxSingleFileBytes = 1024ULL * 1024ULL * 1024ULL;       // 1 GB single file
    limits.maxTotalUncompressedBytes = 3ULL * 1024ULL * 1024ULL * 1024ULL; // 3 GB total
    return limits;
}

@end

@implementation LCMHZipArchive

+ (BOOL)supportsUniversalFormats {
#ifdef LCMH_USE_LIBARCHIVE
    return YES;
#else
    return NO;
#endif
}

#ifdef LCMH_USE_LIBARCHIVE
+ (BOOL)extractWithLibarchiveAtURL:(NSURL *)archiveURL
                    toDirectoryURL:(NSURL *)destDir
                            limits:(LCMHZipLimits *)limits
                          progress:(nullable void (^)(NSUInteger, NSUInteger))progress
                             error:(NSError **)error {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSError *dirErr = nil;
    if (![fm createDirectoryAtURL:destDir withIntermediateDirectories:YES attributes:nil error:&dirErr]) {
        if (error) *error = dirErr ?: LCMHZipMakeError(LCMHZipErrorIOFailed, @"无法创建解压目标目录");
        return NO;
    }
    NSString *canonicalRoot = LCMHCanonicalExistingPath(destDir);
    NSString *canonicalPrefix = [canonicalRoot hasSuffix:@"/"] ? canonicalRoot : [canonicalRoot stringByAppendingString:@"/"];

    struct archive *a = archive_read_new();
    if (!a) {
        if (error) *error = LCMHZipMakeError(LCMHZipErrorDecompressionFailed, @"初始化内置解压引擎失败");
        return NO;
    }

    archive_read_support_filter_all(a);
    archive_read_support_format_zip(a);
    archive_read_support_format_rar(a);
    archive_read_support_format_rar5(a);
    archive_read_support_format_7zip(a);
    archive_read_support_format_tar(a);

    int r = archive_read_open_filename(a, archiveURL.path.fileSystemRepresentation, 65536);
    if (r != ARCHIVE_OK) {
        const char *emsg = archive_error_string(a);
        NSString *desc = emsg ? [NSString stringWithUTF8String:emsg] : @"无法打开压缩包";
        archive_read_free(a);
        if (error) *error = LCMHZipMakeError(LCMHZipErrorInvalidFormat, [NSString stringWithFormat:@"解压打开失败：%@", desc]);
        return NO;
    }

    struct archive_entry *entry = NULL;
    NSUInteger entryCount = 0;
    uint64_t runningBytes = 0;

    while ((r = archive_read_next_header(a, &entry)) == ARCHIVE_OK || r == ARCHIVE_WARN) {
        entryCount++;
        if (entryCount > limits.maxEntries) {
            archive_read_free(a);
            if (error) *error = LCMHZipMakeError(LCMHZipErrorTooManyEntries, @"压缩包文件数超过安全上限");
            return NO;
        }

        if (archive_entry_is_encrypted(entry)) {
            archive_read_free(a);
            if (error) *error = LCMHZipMakeError(LCMHZipErrorEncryptedArchive, @"该压缩包设有解压密码，暂不支持加密归档，请先解压后再导入文件夹。");
            return NO;
        }

        mode_t ftype = archive_entry_filetype(entry);
        // Skip directories and block symlinks/special nodes safely
        if (ftype == AE_IFDIR) {
            archive_read_data_skip(a);
            continue;
        }
        if (ftype == AE_IFLNK) {
            archive_read_free(a);
            if (error) *error = LCMHZipMakeError(LCMHZipErrorUnsafePath, @"压缩包包含非法符号链接，已拦截");
            return NO;
        }
        if (ftype != 0 && ftype != AE_IFREG) {
            archive_read_data_skip(a);
            continue;
        }

        const char *rawPath = archive_entry_pathname_utf8(entry);
        if (!rawPath) rawPath = archive_entry_pathname(entry);
        if (!rawPath || rawPath[0] == '\0') {
            archive_read_data_skip(a);
            continue;
        }

        NSString *decodedName = LCMHDecodeArchiveFilename((const uint8_t *)rawPath, strlen(rawPath), YES);
        if (!decodedName) {
            archive_read_free(a);
            if (error) *error = LCMHZipMakeError(LCMHZipErrorUnsafePath, @"压缩包包含无法识别编码的文件名");
            return NO;
        }

        NSString *slashName = [decodedName stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];
        if ([slashName hasPrefix:@"__MACOSX/"] || [slashName.lastPathComponent isEqualToString:@".DS_Store"] ||
            [slashName hasSuffix:@"/"] || [slashName isEqualToString:@"."]) {
            archive_read_data_skip(a);
            continue;
        }

        NSString *safeRel = LCMHNormalizeSafeRelativePath(slashName);
        if (!safeRel) {
            archive_read_free(a);
            if (error) *error = LCMHZipMakeError(LCMHZipErrorUnsafePath, [NSString stringWithFormat:@"检测到非法路径（防穿越保护）：%@", decodedName]);
            return NO;
        }

        NSString *targetPath = [canonicalPrefix stringByAppendingString:safeRel];
        NSString *parentPath = targetPath.stringByDeletingLastPathComponent;
        if (![fm createDirectoryAtPath:parentPath withIntermediateDirectories:YES attributes:nil error:nil]) {
            archive_read_free(a);
            if (error) *error = LCMHZipMakeError(LCMHZipErrorIOFailed, [NSString stringWithFormat:@"无法创建输出目录：%@", safeRel]);
            return NO;
        }
        NSString *resolvedParent = LCMHCanonicalExistingPath([NSURL fileURLWithPath:parentPath isDirectory:YES]);
        if (!([resolvedParent isEqualToString:canonicalRoot] || [resolvedParent hasPrefix:canonicalPrefix])) {
            archive_read_free(a);
            if (error) *error = LCMHZipMakeError(LCMHZipErrorUnsafePath, @"解压路径逃逸保护触发");
            return NO;
        }

        NSURL *target = [NSURL fileURLWithPath:targetPath isDirectory:NO];
        FILE *fp = fopen(targetPath.fileSystemRepresentation, "wb");
        if (!fp) {
            archive_read_free(a);
            if (error) *error = LCMHZipMakeError(LCMHZipErrorIOFailed, [NSString stringWithFormat:@"无法写入文件：%@", safeRel]);
            return NO;
        }

        const void *buff = NULL;
        size_t size = 0;
        la_int64_t offset = 0;
        uint64_t fileWritten = 0;
        BOOL writeOK = YES;
        int dr = ARCHIVE_OK;

        while ((dr = archive_read_data_block(a, &buff, &size, &offset)) == ARCHIVE_OK) {
            if (size == 0) continue;
            if (fileWritten + size > limits.maxSingleFileBytes || runningBytes + size > limits.maxTotalUncompressedBytes) {
                writeOK = NO;
                if (error) *error = LCMHZipMakeError(LCMHZipErrorSizeLimitExceeded, @"压缩包解压体积超过安全上限");
                break;
            }
            if (fwrite(buff, 1, size, fp) != size) {
                writeOK = NO;
                if (error) *error = LCMHZipMakeError(LCMHZipErrorIOFailed, @"写入磁盘失败（请检查剩余空间）");
                break;
            }
            fileWritten += size;
            runningBytes += size;
        }
        fclose(fp);

        if (!writeOK) {
            [fm removeItemAtURL:target error:nil];
            archive_read_free(a);
            return NO;
        }
        if (dr != ARCHIVE_EOF) {
            [fm removeItemAtURL:target error:nil];
            const char *emsg = archive_error_string(a);
            NSString *desc = emsg ? [NSString stringWithUTF8String:emsg] : @"压缩流解码失败";
            archive_read_free(a);
            if ([desc.lowercaseString containsString:@"passphrase"] || [desc.lowercaseString containsString:@"encrypt"]) {
                if (error) *error = LCMHZipMakeError(LCMHZipErrorEncryptedArchive, @"该压缩包加密，请先输入密码解压后再导入文件夹。");
            } else {
                if (error) *error = LCMHZipMakeError(LCMHZipErrorDecompressionFailed, [NSString stringWithFormat:@"解压失败（%@）：%@", safeRel, desc]);
            }
            return NO;
        }

        if (progress) progress(entryCount, 0);
    }

    if (r != ARCHIVE_EOF) {
        const char *emsg = archive_error_string(a);
        NSString *desc = emsg ? [NSString stringWithUTF8String:emsg] : @"压缩包格式损坏";
        archive_read_free(a);
        if (error) *error = LCMHZipMakeError(LCMHZipErrorDecompressionFailed, [NSString stringWithFormat:@"读取压缩包目录失败：%@", desc]);
        return NO;
    }

    archive_read_free(a);
    if (entryCount == 0) {
        if (error) *error = LCMHZipMakeError(LCMHZipErrorInvalidFormat, @"压缩包内没有任何文件");
        return NO;
    }
    return YES;
}
#endif

+ (BOOL)extractArchiveAtURL:(NSURL *)archiveURL
             toDirectoryURL:(NSURL *)destDir
                     limits:(nullable LCMHZipLimits *)limits
                   progress:(nullable void (^)(NSUInteger, NSUInteger))progress
                      error:(NSError **)error {
    if (!limits) limits = [LCMHZipLimits defaultModArchiveLimits];
    LCMHArchiveFormat fmt = LCMHDetectArchiveFormatAtURL(archiveURL);
    if (fmt == LCMHArchiveFormatZIP) {
        NSError *zipErr = nil;
        if ([self extractZipAtURL:archiveURL toDirectoryURL:destDir limits:limits progress:progress error:&zipErr]) {
            return YES;
        }
#ifdef LCMH_USE_LIBARCHIVE
        // Fallback to libarchive for exotic ZIP compression methods (Deflate64 / LZMA-ZIP / BZip2-ZIP)
        if (zipErr.code == LCMHZipErrorDecompressionFailed || zipErr.code == LCMHZipErrorInvalidFormat) {
            [NSFileManager.defaultManager removeItemAtURL:destDir error:nil];
            return [self extractWithLibarchiveAtURL:archiveURL toDirectoryURL:destDir limits:limits progress:progress error:error];
        }
#endif
        if (error) *error = zipErr;
        return NO;
    }

#ifdef LCMH_USE_LIBARCHIVE
    if (fmt == LCMHArchiveFormatRAR || fmt == LCMHArchiveFormat7Z || fmt == LCMHArchiveFormatTAR) {
        return [self extractWithLibarchiveAtURL:archiveURL toDirectoryURL:destDir limits:limits progress:progress error:error];
    }
#else
    if (fmt == LCMHArchiveFormatRAR || fmt == LCMHArchiveFormat7Z) {
        if (error) *error = LCMHZipMakeError(LCMHZipErrorDecompressionFailed, @"当前构建未启用 libarchive，暂不支持 .rar / .7z。");
        return NO;
    }
#endif

    if (error) *error = LCMHZipMakeError(LCMHZipErrorInvalidFormat, @"不支持的归档格式");
    return NO;
}

+ (BOOL)extractZipAtURL:(NSURL *)zipURL
         toDirectoryURL:(NSURL *)destDir
                 limits:(nullable LCMHZipLimits *)limits
               progress:(nullable void (^)(NSUInteger extractedCount, NSUInteger totalCount))progress
                  error:(NSError **)error {
    if (!limits) limits = [LCMHZipLimits defaultModArchiveLimits];
    NSError *readErr = nil;
    NSData *data = [NSData dataWithContentsOfURL:zipURL options:NSDataReadingMappedIfSafe error:&readErr];
    if (!data || data.length < 22) {
        if (error) *error = readErr ?: LCMHZipMakeError(LCMHZipErrorInvalidFormat, @"压缩包无效或为空");
        return NO;
    }

    const uint8_t *bytes = (const uint8_t *)data.bytes;
    size_t len = data.length;

    size_t maxBack = MIN(len, (size_t)65557);
    size_t eocdOffset = SIZE_MAX;
    for (size_t pos = len - 22; ; pos--) {
        if (LCMHReadU32(bytes + pos) == 0x06054B50) {
            uint16_t commentLen = LCMHReadU16(bytes + pos + 20);
            if (pos + 22 + commentLen == len) {
                eocdOffset = pos;
                break;
            }
        }
        if (pos == 0 || (len - pos) >= maxBack) break;
    }
    if (eocdOffset == SIZE_MAX) {
        if (error) *error = LCMHZipMakeError(LCMHZipErrorInvalidFormat, @"未找到 ZIP 索引目录");
        return NO;
    }

    uint64_t totalEntries = LCMHReadU16(bytes + eocdOffset + 10);
    uint64_t cdSize = LCMHReadU32(bytes + eocdOffset + 12);
    uint64_t cdOffset = LCMHReadU32(bytes + eocdOffset + 16);

    if ((totalEntries == 0xFFFF || cdSize == 0xFFFFFFFF || cdOffset == 0xFFFFFFFF) && eocdOffset >= 20) {
        size_t locPos = eocdOffset - 20;
        if (LCMHReadU32(bytes + locPos) == 0x07064B50) {
            uint64_t eocd64Off = LCMHReadU64(bytes + locPos + 8);
            if (eocd64Off + 56 <= len && LCMHReadU32(bytes + eocd64Off) == 0x06064B50) {
                totalEntries = LCMHReadU64(bytes + eocd64Off + 32);
                cdSize = LCMHReadU64(bytes + eocd64Off + 40);
                cdOffset = LCMHReadU64(bytes + eocd64Off + 48);
            }
        }
    }

    if (totalEntries > limits.maxEntries) {
        if (error) *error = LCMHZipMakeError(LCMHZipErrorTooManyEntries, @"压缩包内文件数量超过安全上限");
        return NO;
    }
    if (cdOffset + cdSize > len) {
        if (error) *error = LCMHZipMakeError(LCMHZipErrorInvalidFormat, @"ZIP 中央目录索引损坏");
        return NO;
    }

    NSFileManager *fm = NSFileManager.defaultManager;
    NSError *dirErr = nil;
    if (![fm createDirectoryAtURL:destDir withIntermediateDirectories:YES attributes:nil error:&dirErr]) {
        if (error) *error = dirErr ?: LCMHZipMakeError(LCMHZipErrorIOFailed, @"无法创建解压目标目录");
        return NO;
    }
    NSString *canonicalRoot = LCMHCanonicalExistingPath(destDir);
    NSString *canonicalPrefix = [canonicalRoot hasSuffix:@"/"] ? canonicalRoot : [canonicalRoot stringByAppendingString:@"/"];

    uint64_t runningUncompressed = 0;
    size_t cursor = (size_t)cdOffset;
    size_t cdEnd = (size_t)(cdOffset + cdSize);

    for (uint64_t i = 0; i < totalEntries; i++) {
        if (cursor + 46 > cdEnd || LCMHReadU32(bytes + cursor) != 0x02014B50) {
            if (error) *error = LCMHZipMakeError(LCMHZipErrorInvalidFormat, @"ZIP 中央目录条目损坏");
            return NO;
        }
        uint16_t gpFlag = LCMHReadU16(bytes + cursor + 8);
        uint16_t method = LCMHReadU16(bytes + cursor + 10);
        uint32_t expectedCRC = LCMHReadU32(bytes + cursor + 16);
        uint64_t compSize = LCMHReadU32(bytes + cursor + 20);
        uint64_t uncompSize = LCMHReadU32(bytes + cursor + 24);
        uint16_t nameLen = LCMHReadU16(bytes + cursor + 28);
        uint16_t extraLen = LCMHReadU16(bytes + cursor + 30);
        uint16_t commentLen = LCMHReadU16(bytes + cursor + 32);
        uint32_t extAttrs = LCMHReadU32(bytes + cursor + 38);
        uint64_t localHeaderOffset = LCMHReadU32(bytes + cursor + 42);

        if (cursor + 46 + nameLen + extraLen + commentLen > cdEnd) {
            if (error) *error = LCMHZipMakeError(LCMHZipErrorInvalidFormat, @"ZIP 文件名字段越界");
            return NO;
        }

        const uint8_t *extraPtr = bytes + cursor + 46 + nameLen;
        if (uncompSize == 0xFFFFFFFF || compSize == 0xFFFFFFFF || localHeaderOffset == 0xFFFFFFFF) {
            size_t ep = 0;
            while (ep + 4 <= extraLen) {
                uint16_t tag = LCMHReadU16(extraPtr + ep);
                uint16_t sz = LCMHReadU16(extraPtr + ep + 2);
                if (ep + 4 + sz > extraLen) break;
                if (tag == 0x0001) {
                    size_t fp = ep + 4;
                    if (uncompSize == 0xFFFFFFFF && fp + 8 <= ep + 4 + sz) { uncompSize = LCMHReadU64(extraPtr + fp); fp += 8; }
                    if (compSize == 0xFFFFFFFF && fp + 8 <= ep + 4 + sz) { compSize = LCMHReadU64(extraPtr + fp); fp += 8; }
                    if (localHeaderOffset == 0xFFFFFFFF && fp + 8 <= ep + 4 + sz) { localHeaderOffset = LCMHReadU64(extraPtr + fp); }
                    break;
                }
                ep += 4 + sz;
            }
        }

        NSString *rawName = LCMHDecodeArchiveFilename(bytes + cursor + 46, nameLen, (gpFlag & 0x0800) == 0);
        cursor += 46 + nameLen + extraLen + commentLen;

        if (!rawName) {
            if (error) *error = LCMHZipMakeError(LCMHZipErrorUnsafePath, @"ZIP 包含无法解码的文件名");
            return NO;
        }

        NSString *slashName = [rawName stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];
        if ([slashName hasPrefix:@"__MACOSX/"] || [slashName.lastPathComponent isEqualToString:@".DS_Store"] ||
            [slashName hasSuffix:@"/"] || [slashName isEqualToString:@"."]) {
            if (progress) progress((NSUInteger)(i + 1), (NSUInteger)totalEntries);
            continue;
        }

        uint32_t unixMode = (extAttrs >> 16) & 0xF000;
        if (unixMode == 0xA000) {
            if (error) *error = LCMHZipMakeError(LCMHZipErrorUnsafePath, @"压缩包不允许包含符号链接");
            return NO;
        }
        if ((gpFlag & 0x0001) != 0) {
            if (error) *error = LCMHZipMakeError(LCMHZipErrorEncryptedArchive, @"该 ZIP 设有解压密码，暂不支持加密压缩包。");
            return NO;
        }

        NSString *safeRel = LCMHNormalizeSafeRelativePath(slashName);
        if (!safeRel) {
            if (error) *error = LCMHZipMakeError(LCMHZipErrorUnsafePath, [NSString stringWithFormat:@"检测到非法路径（防穿越保护）：%@", rawName]);
            return NO;
        }

        if (uncompSize > limits.maxSingleFileBytes || runningUncompressed + uncompSize > limits.maxTotalUncompressedBytes) {
            if (error) *error = LCMHZipMakeError(LCMHZipErrorSizeLimitExceeded, @"压缩包解压后体积超过安全上限");
            return NO;
        }
        if (localHeaderOffset + 30 > len || LCMHReadU32(bytes + localHeaderOffset) != 0x04034B50) {
            if (error) *error = LCMHZipMakeError(LCMHZipErrorInvalidFormat, @"ZIP 本地文件头损坏");
            return NO;
        }

        uint16_t localNameLen = LCMHReadU16(bytes + localHeaderOffset + 26);
        uint16_t localExtraLen = LCMHReadU16(bytes + localHeaderOffset + 28);
        uint64_t dataOffset = localHeaderOffset + 30 + localNameLen + localExtraLen;
        if (dataOffset + compSize > len) {
            if (error) *error = LCMHZipMakeError(LCMHZipErrorInvalidFormat, @"ZIP 数据块越界");
            return NO;
        }

        NSString *targetPath = [canonicalPrefix stringByAppendingString:safeRel];
        NSString *parentPath = targetPath.stringByDeletingLastPathComponent;
        if (![fm createDirectoryAtPath:parentPath withIntermediateDirectories:YES attributes:nil error:nil]) {
            if (error) *error = LCMHZipMakeError(LCMHZipErrorIOFailed, [NSString stringWithFormat:@"无法创建输出目录：%@", safeRel]);
            return NO;
        }
        NSString *resolvedParent = LCMHCanonicalExistingPath([NSURL fileURLWithPath:parentPath isDirectory:YES]);
        if (!([resolvedParent isEqualToString:canonicalRoot] || [resolvedParent hasPrefix:canonicalPrefix])) {
            if (error) *error = LCMHZipMakeError(LCMHZipErrorUnsafePath, @"输出路径逃逸保护触发");
            return NO;
        }

        NSURL *target = [NSURL fileURLWithPath:targetPath isDirectory:NO];
        FILE *fp = fopen(targetPath.fileSystemRepresentation, "wb");
        if (!fp) {
            if (error) *error = LCMHZipMakeError(LCMHZipErrorIOFailed, [NSString stringWithFormat:@"无法写入文件：%@", safeRel]);
            return NO;
        }

        uint64_t written = 0;
        uint32_t actualCRC = 0;
        BOOL ok = NO;
        if (method == 0) {
            if (compSize != uncompSize) {
                fclose(fp);
                if (error) *error = LCMHZipMakeError(LCMHZipErrorInvalidFormat, @"未压缩条目长度不匹配");
                return NO;
            }
            const uint8_t *ptr = bytes + dataOffset;
            uint64_t rem = compSize;
            uLong crc = crc32(0L, Z_NULL, 0);
            ok = YES;
            while (rem > 0) {
                size_t chunk = (size_t)MIN(rem, (uint64_t)65536);
                if (fwrite(ptr, 1, chunk, fp) != chunk) {
                    ok = NO;
                    if (error) *error = LCMHZipMakeError(LCMHZipErrorIOFailed, @"写入解压数据失败");
                    break;
                }
                crc = crc32(crc, ptr, (uInt)chunk);
                ptr += chunk;
                rem -= chunk;
                written += chunk;
            }
            actualCRC = (uint32_t)crc;
        } else if (method == 8) {
            uint64_t budget = MIN(limits.maxSingleFileBytes, limits.maxTotalUncompressedBytes - runningUncompressed);
            ok = LCMHInflateToFile(bytes + dataOffset, (size_t)compSize, fp, budget, &written, &actualCRC, error);
        } else {
            if (error) *error = LCMHZipMakeError(LCMHZipErrorDecompressionFailed, [NSString stringWithFormat:@"扩展 ZIP 算法 (%u)", method]);
            ok = NO;
        }
        fclose(fp);

        if (!ok) {
            [fm removeItemAtURL:target error:nil];
            return NO;
        }
        if (actualCRC != expectedCRC) {
            [fm removeItemAtURL:target error:nil];
            if (error) *error = LCMHZipMakeError(LCMHZipErrorCRCMismatch, [NSString stringWithFormat:@"文件校验失败（CRC32 不匹配）：%@", safeRel]);
            return NO;
        }

        runningUncompressed += written;
        if (runningUncompressed > limits.maxTotalUncompressedBytes) {
            if (error) *error = LCMHZipMakeError(LCMHZipErrorSizeLimitExceeded, @"压缩包总解压体积超出限制");
            return NO;
        }
        if (progress) progress((NSUInteger)(i + 1), (NSUInteger)totalEntries);
    }

    return YES;
}

+ (BOOL)createZipAtURL:(NSURL *)zipURL
           fromEntries:(NSDictionary<NSString *, NSData *> *)entries
                 error:(NSError **)error {
    if (!zipURL || ![entries isKindOfClass:NSDictionary.class]) {
        if (error) *error = LCMHZipMakeError(LCMHZipErrorInvalidFormat, @"无效的打包参数");
        return NO;
    }
    NSMutableData *archive = [NSMutableData data];
    NSMutableData *centralDir = [NSMutableData data];
    NSArray<NSString *> *sortedNames = [entries.allKeys sortedArrayUsingSelector:@selector(compare:)];
    uint16_t entryCount = 0;

    for (NSString *name in sortedNames) {
        NSString *safe = LCMHNormalizeSafeRelativePath(name);
        if (!safe) {
            if (error) *error = LCMHZipMakeError(LCMHZipErrorUnsafePath, [NSString stringWithFormat:@"非法路径：%@", name]);
            return NO;
        }
        NSData *raw = entries[name];
        if (![raw isKindOfClass:NSData.class]) continue;
        NSData *nameData = [safe dataUsingEncoding:NSUTF8StringEncoding];
        if (!nameData || nameData.length > 0xFFFF) continue;

        uint32_t crc = (uint32_t)crc32(0L, Z_NULL, 0);
        if (raw.length > 0) {
            crc = (uint32_t)crc32(crc, (const Bytef *)raw.bytes, (uInt)raw.length);
        }

        uint16_t method = 0;
        NSData *payload = raw;
        if (raw.length >= 64) {
            BOOL ok = NO;
            NSData *deflated = LCMHDeflateRaw(raw, &ok);
            if (ok && deflated && deflated.length < raw.length) {
                method = 8;
                payload = deflated;
            }
        }

        uint32_t localOffset = (uint32_t)archive.length;
        LCMHAppendU32(archive, 0x04034B50);
        LCMHAppendU16(archive, 20);
        LCMHAppendU16(archive, 0x0800);
        LCMHAppendU16(archive, method);
        LCMHAppendU16(archive, 0);
        LCMHAppendU16(archive, 0);
        LCMHAppendU32(archive, crc);
        LCMHAppendU32(archive, (uint32_t)payload.length);
        LCMHAppendU32(archive, (uint32_t)raw.length);
        LCMHAppendU16(archive, (uint16_t)nameData.length);
        LCMHAppendU16(archive, 0);
        [archive appendData:nameData];
        [archive appendData:payload];

        LCMHAppendU32(centralDir, 0x02014B50);
        LCMHAppendU16(centralDir, 20);
        LCMHAppendU16(centralDir, 20);
        LCMHAppendU16(centralDir, 0x0800);
        LCMHAppendU16(centralDir, method);
        LCMHAppendU16(centralDir, 0);
        LCMHAppendU16(centralDir, 0);
        LCMHAppendU32(centralDir, crc);
        LCMHAppendU32(centralDir, (uint32_t)payload.length);
        LCMHAppendU32(centralDir, (uint32_t)raw.length);
        LCMHAppendU16(centralDir, (uint16_t)nameData.length);
        LCMHAppendU16(centralDir, 0);
        LCMHAppendU16(centralDir, 0);
        LCMHAppendU16(centralDir, 0);
        LCMHAppendU16(centralDir, 0);
        LCMHAppendU32(centralDir, 0);
        LCMHAppendU32(centralDir, localOffset);
        [centralDir appendData:nameData];

        entryCount++;
    }

    uint32_t cdOffset = (uint32_t)archive.length;
    uint32_t cdSize = (uint32_t)centralDir.length;
    [archive appendData:centralDir];

    LCMHAppendU32(archive, 0x06054B50);
    LCMHAppendU16(archive, 0);
    LCMHAppendU16(archive, 0);
    LCMHAppendU16(archive, entryCount);
    LCMHAppendU16(archive, entryCount);
    LCMHAppendU32(archive, cdSize);
    LCMHAppendU32(archive, cdOffset);
    LCMHAppendU16(archive, 0);

    NSError *writeErr = nil;
    if (![archive writeToURL:zipURL options:NSDataWritingAtomic error:&writeErr]) {
        if (error) *error = writeErr ?: LCMHZipMakeError(LCMHZipErrorIOFailed, @"写入 ZIP 失败");
        return NO;
    }
    return YES;
}

@end
