#import "LCMHGameAutoProbe.h"
#import "LCMHCommon.h"
#import "LCMHREEngineConverter.h"
#import <zlib.h>
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

@implementation LCMHGameProbeResult
- (instancetype)init {
    self = [super init];
    if (self) {
        _suggestedPatchIndex = 0;
        _sniffedAdapter = LCMHModAdapterGenericFolder;
        _summaryText = @"";
    }
    return self;
}
@end

@implementation LCMHHealthCheckItem
@end

@implementation LCMHHealthReport
@end

@implementation LCMHRemoteGameProfile
- (instancetype)init {
    self = [super init];
    if (self) {
        _adapter = -1;
        _kpkaVersion = -1;
        _hasSteamWorkshop = -1;
    }
    return self;
}
@end

static inline uint16_t pr_rd16(const uint8_t *p) {
    return (uint16_t)p[0] | ((uint16_t)p[1] << 8);
}
static inline uint32_t pr_rd32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}
static inline uint64_t pr_rd64(const uint8_t *p) {
    return (uint64_t)pr_rd32(p) | ((uint64_t)pr_rd32(p + 4) << 32);
}

static BOOL LCMHPreadAll(int fd, void *buf, size_t len, off_t off) {
    size_t got = 0;
    while (got < len) {
        ssize_t n = pread(fd, (char *)buf + got, len - got, off + (off_t)got);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return NO;
        got += (size_t)n;
    }
    return YES;
}

static NSInteger LCMHParsePatchIndexFromFilename(NSString *name) {
    if (name.length < 24) return 0;
    NSString *low = name.lowercaseString;
    if (![low hasPrefix:@"re_chunk_000.pak.patch_"] || ![low hasSuffix:@".pak"]) return 0;
    NSString *mid = [low substringWithRange:NSMakeRange(23, low.length - 27)];
    if (mid.length == 0 || mid.length > 4) return 0;
    for (NSUInteger i = 0; i < mid.length; i++) {
        unichar ch = [mid characterAtIndex:i];
        if (ch < '0' || ch > '9') return 0;
    }
    NSInteger val = mid.integerValue;
    return (val >= 1 && val < 900) ? val : 0;
}

#pragma mark - RE Engine runtime.args PatchVersion Parser & Lossless Patcher

static NSString * _Nullable LCMHDecodeRuntimeArgs(NSData *rawData, NSStringEncoding *encOut, NSData * _Nullable *bomOut) {
    if (!rawData || rawData.length < 4) return nil;
    const uint8_t *b = (const uint8_t *)rawData.bytes;
    NSStringEncoding enc = NSUTF8StringEncoding;
    NSUInteger bomLen = 0;
    if (rawData.length >= 2 && b[0] == 0xFF && b[1] == 0xFE) {
        enc = NSUTF16LittleEndianStringEncoding;
        bomLen = 2;
    } else if (rawData.length >= 2 && b[0] == 0xFE && b[1] == 0xFF) {
        enc = NSUTF16BigEndianStringEncoding;
        bomLen = 2;
    } else if (rawData.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) {
        enc = NSUTF8StringEncoding;
        bomLen = 3;
    } else if (rawData.length >= 4 && b[0] == '/' && b[1] == 0x00) {
        enc = NSUTF16LittleEndianStringEncoding;
        bomLen = 0;
    }
    if (encOut) *encOut = enc;
    if (bomOut) *bomOut = bomLen > 0 ? [NSData dataWithBytes:b length:bomLen] : nil;
    NSData *body = (bomLen > 0) ? [rawData subdataWithRange:NSMakeRange(bomLen, rawData.length - bomLen)] : rawData;
    return [[NSString alloc] initWithData:body encoding:enc];
}

NSInteger LCMHParseRuntimeArgsPatchVersion(NSData * _Nullable rawData) {
    NSString *text = LCMHDecodeRuntimeArgs(rawData, NULL, NULL);
    if (text.length == 0) return 0;
    NSString *key = @"/Environment/Package/PatchVersion:";
    NSRange r = [text rangeOfString:key];
    if (r.location == NSNotFound) return 0;
    NSUInteger pos = NSMaxRange(r);
    NSUInteger end = pos;
    while (end < text.length) {
        unichar ch = [text characterAtIndex:end];
        if (ch >= '0' && ch <= '9') end++;
        else break;
    }
    if (end == pos) return 0;
    NSInteger val = [[text substringWithRange:NSMakeRange(pos, end - pos)] integerValue];
    return (val >= 0 && val < 900) ? val : 0;
}

NSData * _Nullable LCMHPatchRuntimeArgsPatchVersionData(NSData *rawData,
                                                        NSInteger targetPatchVersion,
                                                        NSInteger * _Nullable oldVersionOut) {
    if (oldVersionOut) *oldVersionOut = 0;
    if (!rawData || rawData.length < 4 || targetPatchVersion <= 0) return nil;
    NSStringEncoding enc = NSUTF8StringEncoding;
    NSData *bom = nil;
    NSString *text = LCMHDecodeRuntimeArgs(rawData, &enc, &bom);
    if (text.length == 0) return nil;

    NSString *key = @"/Environment/Package/PatchVersion:";
    NSRange r = [text rangeOfString:key];
    if (r.location == NSNotFound) return rawData;

    NSUInteger pos = NSMaxRange(r);
    NSUInteger end = pos;
    while (end < text.length) {
        unichar ch = [text characterAtIndex:end];
        if (ch >= '0' && ch <= '9') end++;
        else break;
    }
    if (end == pos) return rawData;

    NSInteger oldVal = [[text substringWithRange:NSMakeRange(pos, end - pos)] integerValue];
    if (oldVersionOut) *oldVersionOut = oldVal;
    if (targetPatchVersion <= oldVal) return rawData;

    NSMutableString *patched = [text mutableCopy];
    [patched replaceCharactersInRange:NSMakeRange(pos, end - pos)
                           withString:[NSString stringWithFormat:@"%ld", (long)targetPatchVersion]];
    NSData *encoded = [patched dataUsingEncoding:enc];
    if (!encoded) return nil;
    if (bom.length > 0) {
        NSMutableData *full = [NSMutableData dataWithCapacity:bom.length + encoded.length];
        [full appendData:bom];
        [full appendData:encoded];
        return full;
    }
    return encoded;
}

/// Attempts to sample one official TEX\0 header from a KPKA stream (uncompressed or raw-deflate entries only;
/// bounded to first 48 small entries so probing always completes in < 3 ms).
static void LCMHSampleOfficialTexFromKPKAFd(int fd, uint64_t pakOffset, uint64_t pakSize, LCMHGameProbeResult *result) {
    if (result.probedTexVersion != 0 || pakSize < 64) return;
    uint8_t hdr[16];
    if (!LCMHPreadAll(fd, hdr, 16, (off_t)pakOffset)) return;
    if (memcmp(hdr, "KPKA", 4) != 0) return;

    uint8_t major = hdr[4];
    uint8_t minor = hdr[5];
    uint16_t feat = pr_rd16(hdr + 6);
    uint32_t count = pr_rd32(hdr + 8);
    if (major != 4 || (feat & 0x08U) != 0U || count == 0) return;

    result.kpkaMajor = major;
    result.kpkaMinor = minor;
    result.kpkaFeature = feat;
    if (minor >= 2 || (feat & 0x20U) != 0U) {
        result.usesKPKAv42 = YES;
        result.isSwitch2 = YES;
    }

    uint32_t toInspect = MIN(count, 48U);
    size_t tblBytes = (size_t)toInspect * 48U;
    if (16ULL + (uint64_t)tblBytes > pakSize) return;

    uint8_t *tbl = (uint8_t *)malloc(tblBytes);
    if (!tbl) return;
    if (!LCMHPreadAll(fd, tbl, tblBytes, (off_t)(pakOffset + 16ULL))) {
        free(tbl);
        return;
    }

    uint8_t compBuf[256];
    uint8_t texHdr[40];

    for (uint32_t i = 0; i < toInspect; i++) {
        const uint8_t *e = tbl + (size_t)i * 48U;
        uint64_t eOff = pr_rd64(e + 8);
        uint64_t cSize = pr_rd64(e + 16);
        uint64_t uSize = pr_rd64(e + 24);
        uint64_t attrs = pr_rd64(e + 32);
        uint32_t comp = (uint32_t)(attrs & 0x0FULL);
        if (cSize < 40 || uSize < 40 || eOff + cSize > pakSize) continue;
        if (attrs & 0x1000000ULL) continue; // encrypted entry

        BOOL gotHeader = NO;
        if (comp == 0) {
            gotHeader = LCMHPreadAll(fd, texHdr, 40, (off_t)(pakOffset + eOff));
        } else if (comp == 1) {
            size_t readLen = (size_t)MIN(cSize, (uint64_t)sizeof(compBuf));
            if (LCMHPreadAll(fd, compBuf, readLen, (off_t)(pakOffset + eOff))) {
                z_stream strm;
                memset(&strm, 0, sizeof(strm));
                if (inflateInit2(&strm, -MAX_WBITS) == Z_OK) {
                    strm.next_in = compBuf;
                    strm.avail_in = (uInt)readLen;
                    strm.next_out = texHdr;
                    strm.avail_out = 40;
                    int rc = inflate(&strm, Z_SYNC_FLUSH);
                    if ((rc == Z_OK || rc == Z_STREAM_END) && strm.total_out >= 40) {
                        gotHeader = YES;
                    }
                    inflateEnd(&strm);
                }
            }
        }
        if (gotHeader && memcmp(texHdr, "TEX\0", 4) == 0) {
            uint32_t ver = pr_rd32(texHdr + 4);
            int32_t swiz = (int32_t)pr_rd32(texHdr + 20);
            uint32_t marker = pr_rd32(texHdr + 36);
            if (ver > 0 && (swiz == 1 || swiz == 3)) {
                result.probedTexVersion = ver;
                result.probedTexSwizzle = swiz;
                result.probedTexMarker = marker;
                if (swiz == 3 || marker == 0x000100C9U) {
                    result.isSwitch2 = YES;
                }
                break;
            }
        }
    }
    free(tbl);
}

#pragma mark - DMROMFS1 romfs.img Inspector

typedef struct __attribute__((packed)) {
    uint64_t a;
    uint64_t b;
    uint32_t name;
    uint16_t nlen;
    uint8_t type;
    uint8_t flags;
} LCMHDmImgEnt;

BOOL LCMHInspectDmRomFSImageAtURL(NSURL *imageURL, LCMHGameProbeResult *result) {
    if (!imageURL || !result) return NO;
    int fd = open(imageURL.path.fileSystemRepresentation, O_RDONLY);
    if (fd < 0) return NO;

    struct stat st;
    uint8_t hdr[32];
    if (fstat(fd, &st) != 0 || st.st_size < 32 || !LCMHPreadAll(fd, hdr, 32, 0)) {
        close(fd);
        return NO;
    }
    if (memcmp(hdr, "DMROMFS1", 8) != 0) {
        close(fd);
        return NO;
    }

    uint64_t ioff = pr_rd64(hdr + 8);
    uint64_t isz = pr_rd64(hdr + 16);
    uint64_t n = pr_rd64(hdr + 24);
    // Guard against huge/corrupt index sizes (real games are a few KB to a few MB)
    if (n == 0 || ioff < 32 || ioff > (uint64_t)st.st_size || isz != (uint64_t)st.st_size - ioff ||
        isz > 64ULL * 1024ULL * 1024ULL || n > isz / sizeof(LCMHDmImgEnt)) {
        close(fd);
        return NO;
    }

    uint8_t *idxBuf = (uint8_t *)malloc((size_t)isz);
    if (!idxBuf) {
        close(fd);
        return NO;
    }
    if (!LCMHPreadAll(fd, idxBuf, (size_t)isz, (off_t)ioff)) {
        free(idxBuf);
        close(fd);
        return NO;
    }

    const LCMHDmImgEnt *ents = (const LCMHDmImgEnt *)idxBuf;
    const char *names = (const char *)(idxBuf + n * sizeof(LCMHDmImgEnt));
    uint64_t pool = isz - n * sizeof(LCMHDmImgEnt);

    if (ents[0].type != 0 || ents[0].a > n || ents[0].b > n - ents[0].a) {
        free(idxBuf);
        close(fd);
        return NO;
    }

    result.foundRomFS = YES;
    result.romFSIsImage = YES;
    result.romFSPath = imageURL.path;

    uint64_t basePakOff = 0, basePakSize = 0;
    uint64_t bestPatchOff = 0, bestPatchSize = 0;
    NSInteger bestPatchIdx = 0;

    // Walk root directory entries (and 1 level under natives/ if present)
    uint64_t first = ents[0].a;
    uint64_t count = ents[0].b;
    for (uint64_t i = 0; i < count; i++) {
        const LCMHDmImgEnt *e = &ents[first + i];
        if ((uint64_t)e->name + e->nlen > pool) continue;
        NSString *name = [[NSString alloc] initWithBytes:names + e->name length:e->nlen encoding:NSUTF8StringEncoding];
        if (!name) continue;
        NSString *low = name.lowercaseString;

        if (e->type == 0 && [low isEqualToString:@"natives"]) {
            // Check children of natives/ for NSW2 vs NSW and runtime.args (/Environment/Package/PatchVersion)
            if (e->a <= n && e->b <= n - e->a) {
                for (uint64_t j = 0; j < e->b; j++) {
                    const LCMHDmImgEnt *sub = &ents[e->a + j];
                    if ((uint64_t)sub->name + sub->nlen > pool) continue;
                    NSString *subName = [[NSString alloc] initWithBytes:names + sub->name length:sub->nlen encoding:NSUTF8StringEncoding];
                    NSString *subLow = subName.lowercaseString;
                    if ([subLow isEqualToString:@"nsw2"]) {
                        result.isSwitch2 = YES;
                    }
                    if (sub->type == 0 && ([subLow isEqualToString:@"nsw2"] || [subLow isEqualToString:@"nsw"]) &&
                        sub->a <= n && sub->b <= n - sub->a) {
                        for (uint64_t k = 0; k < sub->b; k++) {
                            const LCMHDmImgEnt *leaf = &ents[sub->a + k];
                            if (leaf->type != 1 || (uint64_t)leaf->name + leaf->nlen > pool) continue;
                            NSString *leafName = [[NSString alloc] initWithBytes:names + leaf->name length:leaf->nlen encoding:NSUTF8StringEncoding];
                            if ([leafName.lowercaseString isEqualToString:@"runtime.args"] &&
                                leaf->b > 0 && leaf->b <= 2ULL * 1024ULL * 1024ULL && leaf->a + leaf->b <= ioff) {
                                NSMutableData *raBuf = [NSMutableData dataWithLength:(NSUInteger)leaf->b];
                                if (LCMHPreadAll(fd, raBuf.mutableBytes, (size_t)leaf->b, (off_t)leaf->a)) {
                                    result.runtimeArgsRelPath = [NSString stringWithFormat:@"%@/%@/%@", name, subName, leafName];
                                    result.runtimeArgsPatchVersion = LCMHParseRuntimeArgsPatchVersion(raBuf);
                                }
                            }
                        }
                    }
                }
            }
        } else if (e->type == 1) {
            if ([low isEqualToString:@"re_chunk_000.pak"]) {
                result.isREEngine = YES;
                basePakOff = e->a;
                basePakSize = e->b;
            } else {
                NSInteger pIdx = LCMHParsePatchIndexFromFilename(name);
                if (pIdx > 0) {
                    result.isREEngine = YES;
                    if (pIdx > bestPatchIdx) {
                        bestPatchIdx = pIdx;
                        bestPatchOff = e->a;
                        bestPatchSize = e->b;
                    }
                }
            }
        }
    }

    if (bestPatchIdx > result.officialMaxPatchIndex) {
        result.officialMaxPatchIndex = bestPatchIdx;
    }
    if (bestPatchSize > 0 && bestPatchOff + bestPatchSize <= ioff) {
        LCMHSampleOfficialTexFromKPKAFd(fd, bestPatchOff, bestPatchSize, result);
    }
    if ((result.kpkaMajor == 0 || result.probedTexVersion == 0) && basePakSize > 0 && basePakOff + basePakSize <= ioff) {
        LCMHSampleOfficialTexFromKPKAFd(fd, basePakOff, basePakSize, result);
    }

    free(idxBuf);
    close(fd);
    return YES;
}

static BOOL LCMHInspectUnpackedRomFSDir(NSURL *romDirURL, LCMHGameProbeResult *result) {
    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL isDir = NO;
    if (!romDirURL || ![fm fileExistsAtPath:romDirURL.path isDirectory:&isDir] || !isDir) return NO;

    NSArray<NSURL *> *items = [fm contentsOfDirectoryAtURL:romDirURL
                                includingPropertiesForKeys:@[NSURLIsRegularFileKey, NSURLIsDirectoryKey]
                                                   options:NSDirectoryEnumerationSkipsHiddenFiles
                                                     error:nil];
    if (items.count == 0) return NO;

    result.foundRomFS = YES;
    result.romFSIsImage = NO;
    result.romFSPath = romDirURL.path;

    NSURL *basePakURL = nil;
    NSURL *bestPatchURL = nil;
    NSInteger bestPatchIdx = 0;

    for (NSURL *u in items) {
        NSString *name = u.lastPathComponent;
        NSString *low = name.lowercaseString;
        if ([low isEqualToString:@"natives"]) {
            if ([fm fileExistsAtPath:[u URLByAppendingPathComponent:@"NSW2"].path] ||
                [fm fileExistsAtPath:[u URLByAppendingPathComponent:@"nsw2"].path]) {
                result.isSwitch2 = YES;
            }
            for (NSString *plat in @[@"NSW2", @"nsw2", @"NSW", @"nsw"]) {
                NSURL *raURL = [[u URLByAppendingPathComponent:plat isDirectory:YES] URLByAppendingPathComponent:@"runtime.args"];
                if ([fm fileExistsAtPath:raURL.path]) {
                    NSData *raData = [NSData dataWithContentsOfURL:raURL];
                    if (raData.length > 0 && raData.length <= 2 * 1024 * 1024) {
                        result.runtimeArgsRelPath = [NSString stringWithFormat:@"%@/%@/runtime.args", name, plat];
                        result.runtimeArgsPatchVersion = LCMHParseRuntimeArgsPatchVersion(raData);
                        break;
                    }
                }
            }
        } else if ([low isEqualToString:@"re_chunk_000.pak"]) {
            result.isREEngine = YES;
            basePakURL = u;
        } else {
            NSInteger pIdx = LCMHParsePatchIndexFromFilename(name);
            if (pIdx > 0) {
                result.isREEngine = YES;
                if (pIdx > bestPatchIdx) {
                    bestPatchIdx = pIdx;
                    bestPatchURL = u;
                }
            }
        }
    }

    if (bestPatchIdx > result.officialMaxPatchIndex) {
        result.officialMaxPatchIndex = bestPatchIdx;
    }

    void (^sampleFile)(NSURL *) = ^(NSURL *pakURL) {
        if (!pakURL) return;
        int fd = open(pakURL.path.fileSystemRepresentation, O_RDONLY);
        if (fd < 0) return;
        struct stat st;
        if (fstat(fd, &st) == 0 && st.st_size > 64) {
            LCMHSampleOfficialTexFromKPKAFd(fd, 0, (uint64_t)st.st_size, result);
        }
        close(fd);
    };

    if (bestPatchURL) sampleFile(bestPatchURL);
    if ((result.kpkaMajor == 0 || result.probedTexVersion == 0) && basePakURL) sampleFile(basePakURL);
    return YES;
}

static void LCMHScanBundledDmOverlays(NSURL *bundleURL, LCMHGameProbeResult *result) {
    if (!bundleURL) return;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *dmDir = [bundleURL URLByAppendingPathComponent:@"dm" isDirectory:YES];
    NSArray<NSURL *> *subs = [fm contentsOfDirectoryAtURL:dmDir includingPropertiesForKeys:@[NSURLIsDirectoryKey] options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
    for (NSURL *sub in subs) {
        NSNumber *isDir = nil;
        [sub getResourceValue:&isDir forKey:NSURLIsDirectoryKey error:nil];
        if (!isDir.boolValue) continue;
        NSArray<NSURL *> *files = [fm contentsOfDirectoryAtURL:sub includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
        for (NSURL *f in files) {
            NSInteger pIdx = LCMHParsePatchIndexFromFilename(f.lastPathComponent);
            if (pIdx > 0) {
                result.hasBundledOverlay = YES;
                result.isREEngine = YES;
                if (pIdx > result.officialMaxPatchIndex) {
                    result.officialMaxPatchIndex = pIdx;
                }
                if (result.kpkaMajor == 0) {
                    int fd = open(f.path.fileSystemRepresentation, O_RDONLY);
                    if (fd >= 0) {
                        struct stat st;
                        if (fstat(fd, &st) == 0 && st.st_size > 64) {
                            LCMHSampleOfficialTexFromKPKAFd(fd, 0, (uint64_t)st.st_size, result);
                        }
                        close(fd);
                    }
                }
            }
        }
    }
}

static void LCMHSniffNonSwitchModFolder(LCMHGameEntry *game, LCMHGameProbeResult *result) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *docs = game.documentsURL;
    if (!docs) return;

    // Ordered from most specific engine convention to generic
    NSArray<NSString *> *knownCandidates = @[
        @"BepInEx/plugins",
        @"game/Mods",
        @"data/game/mods",
        @"DarkestDungeon/mods",
        @"RimWorld/Mods",
        @"RimWorld/mods",
        @"mods",
        @"Mods",
    ];
    NSString *firstExisting = nil;
    for (NSString *cand in knownCandidates) {
        BOOL isDir = NO;
        NSURL *u = [docs URLByAppendingPathComponent:cand isDirectory:YES];
        if ([fm fileExistsAtPath:u.path isDirectory:&isDir] && isDir) {
            if (!firstExisting) firstExisting = cand;
            NSArray *children = [fm contentsOfDirectoryAtURL:u includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
            if (children.count > 0) {
                result.hasSniffedModDir = YES;
                result.sniffedModSubdir = cand;
                result.sniffedAdapter = LCMHModAdapterModSubfolder;
                return;
            }
        }
    }
    if (firstExisting.length > 0) {
        result.hasSniffedModDir = YES;
        result.sniffedModSubdir = firstExisting;
        result.sniffedAdapter = LCMHModAdapterModSubfolder;
        return;
    }

    // Check 1 level down inside Documents/<GameDir>/(mods|Mods) (e.g. Madeira ports)
    NSArray<NSURL *> *top = [fm contentsOfDirectoryAtURL:docs includingPropertiesForKeys:@[NSURLIsDirectoryKey] options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
    for (NSURL *sub in top) {
        NSNumber *isDir = nil;
        [sub getResourceValue:&isDir forKey:NSURLIsDirectoryKey error:nil];
        if (!isDir.boolValue) continue;
        NSString *name = sub.lastPathComponent;
        NSString *low = name.lowercaseString;
        if ([@[@"save", @"saves", @"temp", @"tmp", @"system", @"aoc", @"romfs", @"cheats", @"inbox", @"lcmodhub"] containsObject:low]) {
            continue;
        }
        for (NSString *leaf in @[@"Mods", @"mods"]) {
            BOOL leafDir = NO;
            NSURL *candURL = [sub URLByAppendingPathComponent:leaf isDirectory:YES];
            if ([fm fileExistsAtPath:candURL.path isDirectory:&leafDir] && leafDir) {
                result.hasSniffedModDir = YES;
                result.sniffedModSubdir = [NSString stringWithFormat:@"%@/%@", name, leaf];
                result.sniffedAdapter = LCMHModAdapterModSubfolder;
                return;
            }
        }
    }

    // Also inspect bundle for Godot .pck or Unity Data markers
    if (game.bundleURL) {
        NSArray<NSURL *> *bItems = [fm contentsOfDirectoryAtURL:game.bundleURL includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
        for (NSURL *bu in bItems) {
            NSString *ext = bu.pathExtension.lowercaseString;
            if ([ext isEqualToString:@"pck"]) {
                result.hasSniffedModDir = YES;
                result.sniffedModSubdir = @"mods";
                result.sniffedAdapter = LCMHModAdapterModSubfolder;
                return;
            }
        }
    }
}

LCMHGameProbeResult *LCMHProbeInstalledGame(LCMHGameEntry *game) {
    LCMHGameProbeResult *res = [LCMHGameProbeResult new];
    if (!game) return res;

    if (game.switchTitleId.length >= 2 && [game.switchTitleId.uppercaseString hasPrefix:@"04"]) {
        res.isSwitch2 = YES;
    }

    NSFileManager *fm = NSFileManager.defaultManager;
    // Follow exact DmIOS main.m RomFS search precedence:
    // 1. Documents/romfs.img (case-insensitive)
    // 2. Documents/romfs/
    // 3. <App>/romfs.img
    // 4. <App>/romfs/
    BOOL probed = NO;
    if (game.documentsURL) {
        NSArray<NSURL *> *docItems = [fm contentsOfDirectoryAtURL:game.documentsURL includingPropertiesForKeys:nil options:0 error:nil];
        for (NSURL *u in docItems) {
            if ([u.lastPathComponent caseInsensitiveCompare:@"romfs.img"] == NSOrderedSame) {
                if (LCMHInspectDmRomFSImageAtURL(u, res)) {
                    probed = YES;
                    break;
                }
            }
        }
        if (!probed) {
            probed = LCMHInspectUnpackedRomFSDir([game.documentsURL URLByAppendingPathComponent:@"romfs" isDirectory:YES], res);
        }
    }
    if (!probed && game.bundleURL) {
        probed = LCMHInspectDmRomFSImageAtURL([game.bundleURL URLByAppendingPathComponent:@"romfs.img"], res);
        if (!probed) {
            probed = LCMHInspectUnpackedRomFSDir([game.bundleURL URLByAppendingPathComponent:@"romfs" isDirectory:YES], res);
        }
    }

    // Also scan <App>/dm/* bundled overlays (e.g. pragmata-textures/re_chunk_000.pak.patch_003.pak)
    LCMHScanBundledDmOverlays(game.bundleURL, res);

    if (res.isREEngine) {
        res.suggestedPatchIndex = MAX((NSInteger)1, res.officialMaxPatchIndex + 1);
        NSMutableArray<NSString *> *parts = [NSMutableArray array];
        [parts addObject:res.isSwitch2 ? @"RE Engine Switch 2" : @"RE Engine Switch 1"];
        if (res.kpkaMajor > 0) {
            [parts addObject:[NSString stringWithFormat:@"KPKA v%u.%u (0x%X)", res.kpkaMajor, res.kpkaMinor, res.kpkaFeature]];
        }
        if (res.officialMaxPatchIndex > 0) {
            [parts addObject:[NSString stringWithFormat:@"官方补丁至 %03ld → 自动槽位 %03ld",
                              (long)res.officialMaxPatchIndex, (long)res.suggestedPatchIndex]];
        } else {
            [parts addObject:[NSString stringWithFormat:@"自动槽位 %03ld", (long)res.suggestedPatchIndex]];
        }
        if (res.runtimeArgsPatchVersion > 0) {
            [parts addObject:[NSString stringWithFormat:@"runtime.args PatchVersion=%ld", (long)res.runtimeArgsPatchVersion]];
        }
        if (res.probedTexVersion > 0) {
            [parts addObject:[NSString stringWithFormat:@".tex.%u (swiz=%d)", res.probedTexVersion, res.probedTexSwizzle]];
        }
        res.summaryText = [parts componentsJoinedByString:@" · "];
    } else if (res.foundRomFS) {
        res.summaryText = res.romFSIsImage ? @"已探测 DmIOS RomFS.img（非 RE 引擎 · 走标准覆盖层）" : @"已探测 DmIOS romfs 目录（非 RE 引擎 · 走标准覆盖层）";
    } else {
        LCMHSniffNonSwitchModFolder(game, res);
        if (res.hasSniffedModDir) {
            res.summaryText = [NSString stringWithFormat:@"自动嗅探目录 Documents/%@（独立子目录模式）", res.sniffedModSubdir];
        } else {
            res.summaryText = @"未发现本地 RomFS 镜像或现成 Mod 目录（使用规则默认配置）";
        }
    }

    return res;
}

static NSData * _Nullable LCMHReadFileFromDmRomFSImageURL(NSURL *imageURL, NSString *relativePath) {
    if (!imageURL || relativePath.length == 0) return nil;
    int fd = open(imageURL.path.fileSystemRepresentation, O_RDONLY);
    if (fd < 0) return nil;

    struct stat st;
    uint8_t hdr[32];
    if (fstat(fd, &st) != 0 || st.st_size < 32 || !LCMHPreadAll(fd, hdr, 32, 0) || memcmp(hdr, "DMROMFS1", 8) != 0) {
        close(fd);
        return nil;
    }
    uint64_t ioff = pr_rd64(hdr + 8);
    uint64_t isz = pr_rd64(hdr + 16);
    uint64_t n = pr_rd64(hdr + 24);
    if (n == 0 || ioff < 32 || ioff > (uint64_t)st.st_size || isz != (uint64_t)st.st_size - ioff ||
        isz > 64ULL * 1024ULL * 1024ULL || n > isz / sizeof(LCMHDmImgEnt)) {
        close(fd);
        return nil;
    }
    uint8_t *idxBuf = (uint8_t *)malloc((size_t)isz);
    if (!idxBuf || !LCMHPreadAll(fd, idxBuf, (size_t)isz, (off_t)ioff)) {
        free(idxBuf);
        close(fd);
        return nil;
    }
    const LCMHDmImgEnt *ents = (const LCMHDmImgEnt *)idxBuf;
    const char *names = (const char *)(idxBuf + n * sizeof(LCMHDmImgEnt));
    uint64_t pool = isz - n * sizeof(LCMHDmImgEnt);

    NSArray<NSString *> *parts = [[relativePath stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]] componentsSeparatedByString:@"/"];
    uint64_t curIdx = 0;
    BOOL found = (ents[0].type == 0);
    for (NSString *part in parts) {
        if (part.length == 0) continue;
        if (!found || curIdx >= n || ents[curIdx].type != 0) { found = NO; break; }
        uint64_t first = ents[curIdx].a, count = ents[curIdx].b;
        if (first > n || count > n - first) { found = NO; break; }
        BOOL stepHit = NO;
        for (uint64_t i = 0; i < count; i++) {
            const LCMHDmImgEnt *c = &ents[first + i];
            if ((uint64_t)c->name + c->nlen > pool) continue;
            NSString *cname = [[NSString alloc] initWithBytes:names + c->name length:c->nlen encoding:NSUTF8StringEncoding];
            if (cname && [cname caseInsensitiveCompare:part] == NSOrderedSame) {
                curIdx = first + i;
                stepHit = YES;
                break;
            }
        }
        if (!stepHit) { found = NO; break; }
    }

    NSData *out = nil;
    if (found && curIdx < n && ents[curIdx].type == 1) {
        uint64_t fOff = ents[curIdx].a;
        uint64_t fSz = ents[curIdx].b;
        if (fSz > 0 && fSz <= 8ULL * 1024ULL * 1024ULL && fOff + fSz <= ioff) {
            NSMutableData *buf = [NSMutableData dataWithLength:(NSUInteger)fSz];
            if (LCMHPreadAll(fd, buf.mutableBytes, (size_t)fSz, (off_t)fOff)) {
                out = buf;
            }
        }
    }
    free(idxBuf);
    close(fd);
    return out;
}

NSData * _Nullable LCMHReadFileFromGameRomFS(LCMHGameEntry *game, NSString *relativePath) {
    if (!game || relativePath.length == 0) return nil;
    NSString *norm = LCMHNormalizeSafeRelativePath(relativePath);
    if (!norm) return nil;
    NSFileManager *fm = NSFileManager.defaultManager;

    if (game.documentsURL) {
        NSArray<NSURL *> *docItems = [fm contentsOfDirectoryAtURL:game.documentsURL includingPropertiesForKeys:nil options:0 error:nil];
        for (NSURL *u in docItems) {
            if ([u.lastPathComponent caseInsensitiveCompare:@"romfs.img"] == NSOrderedSame) {
                NSData *d = LCMHReadFileFromDmRomFSImageURL(u, norm);
                if (d) return d;
            }
        }
        NSURL *docFile = [[game.documentsURL URLByAppendingPathComponent:@"romfs" isDirectory:YES] URLByAppendingPathComponent:norm];
        if ([fm fileExistsAtPath:docFile.path]) {
            return [NSData dataWithContentsOfURL:docFile];
        }
    }
    if (game.bundleURL) {
        NSData *d = LCMHReadFileFromDmRomFSImageURL([game.bundleURL URLByAppendingPathComponent:@"romfs.img"], norm);
        if (d) return d;
        NSURL *bFile = [[game.bundleURL URLByAppendingPathComponent:@"romfs" isDirectory:YES] URLByAppendingPathComponent:norm];
        if ([fm fileExistsAtPath:bFile.path]) {
            return [NSData dataWithContentsOfURL:bFile];
        }
    }
    return nil;
}

BOOL LCMHSyncREEngineRuntimeArgsPatchVersion(LCMHGameEntry *game,
                                             NSString *targetModSubdir,
                                             NSInteger maxDeployedPatchIndex,
                                             BOOL hasActiveModPaks,
                                             NSString * _Nullable * _Nullable noteOut) {
    if (!game || !game.documentsURL) return NO;
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *subdir = (targetModSubdir.length > 0 && ![targetModSubdir isEqualToString:@"."]) ? targetModSubdir : @"mods/romfs";
    NSURL *modsDir = [game.documentsURL URLByAppendingPathComponent:subdir isDirectory:YES];

    void (^removeOverlayRuntimeArgs)(void) = ^{
        for (NSString *rel in @[@"natives/NSW2/runtime.args", @"natives/NSW/runtime.args"]) {
            NSURL *f = [modsDir URLByAppendingPathComponent:rel];
            if ([fm fileExistsAtPath:f.path]) {
                [fm removeItemAtURL:f error:nil];
                NSURL *platDir = f.URLByDeletingLastPathComponent;
                if ([fm contentsOfDirectoryAtPath:platDir.path error:nil].count == 0) {
                    [fm removeItemAtURL:platDir error:nil];
                }
                NSURL *natDir = platDir.URLByDeletingLastPathComponent;
                if ([fm contentsOfDirectoryAtPath:natDir.path error:nil].count == 0) {
                    [fm removeItemAtURL:natDir error:nil];
                }
            }
        }
    };

    if (!hasActiveModPaks || maxDeployedPatchIndex <= 0) {
        removeOverlayRuntimeArgs();
        return YES;
    }

    LCMHGameProbeResult *probe = LCMHProbeInstalledGame(game);
    if (probe.runtimeArgsRelPath.length == 0 || probe.runtimeArgsPatchVersion <= 0) {
        return YES;
    }
    if (maxDeployedPatchIndex <= probe.runtimeArgsPatchVersion) {
        removeOverlayRuntimeArgs();
        return YES;
    }

    NSData *stock = LCMHReadFileFromGameRomFS(game, probe.runtimeArgsRelPath);
    if (!stock) return NO;
    NSInteger oldVer = 0;
    NSData *patched = LCMHPatchRuntimeArgsPatchVersionData(stock, maxDeployedPatchIndex, &oldVer);
    if (!patched) return NO;

    NSURL *destURL = [modsDir URLByAppendingPathComponent:probe.runtimeArgsRelPath];
    [fm createDirectoryAtURL:destURL.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    if (![patched writeToURL:destURL options:NSDataWritingAtomic error:nil]) {
        return NO;
    }
    if (noteOut) {
        *noteOut = [NSString stringWithFormat:@"已同步 %@ (PatchVersion %ld→%ld)",
                    probe.runtimeArgsRelPath, (long)oldVer, (long)maxDeployedPatchIndex];
    }
    LCMHLog(@"Patched overlay %@ PatchVersion: %ld -> %ld", probe.runtimeArgsRelPath, (long)oldVer, (long)maxDeployedPatchIndex);
    return YES;
}

#pragma mark - Hot-Updatable Remote Game Profiles (profiles.json)

static NSURL *LCMHRemoteProfilesCacheURL(void) {
    return [LCMHSupportDirectoryURL() URLByAppendingPathComponent:@"remote_profiles.json"];
}

static NSString * _Nullable LCMHProfStr(id val) {
    return [val isKindOfClass:NSString.class] ? (NSString *)val : nil;
}

NSArray<LCMHRemoteGameProfile *> *LCMHParseRemoteProfilesJSONData(NSData *jsonData, NSError **error) {
    if (!jsonData || jsonData.length == 0) {
        if (error) *error = [NSError errorWithDomain:@"com.lcmodhub.probe" code:1 userInfo:@{NSLocalizedDescriptionKey: @"规则文件为空"}];
        return @[];
    }
    id root = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:error];
    NSArray *rawList = nil;
    if ([root isKindOfClass:NSDictionary.class]) {
        id arr = ((NSDictionary *)root)[@"profiles"];
        if ([arr isKindOfClass:NSArray.class]) rawList = (NSArray *)arr;
    } else if ([root isKindOfClass:NSArray.class]) {
        rawList = (NSArray *)root;
    }
    if (!rawList) {
        if (error && !*error) {
            *error = [NSError errorWithDomain:@"com.lcmodhub.probe" code:2 userInfo:@{NSLocalizedDescriptionKey: @"profiles.json 缺少 profiles 数组"}];
        }
        return @[];
    }

    NSMutableArray<LCMHRemoteGameProfile *> *parsed = [NSMutableArray arrayWithCapacity:rawList.count];
    for (id item in rawList) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *d = (NSDictionary *)item;
        NSString *match = [LCMHProfStr(d[@"match"]) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].lowercaseString;
        if (match.length == 0) continue;

        LCMHRemoteGameProfile *p = [LCMHRemoteGameProfile new];
        p.match = match;

        id adVal = d[@"adapter"];
        if ([adVal isKindOfClass:NSString.class]) {
            NSString *as = ((NSString *)adVal).lowercaseString;
            if ([as isEqualToString:@"mhrise"] || [as isEqualToString:@"re_nsw"]) p.adapter = LCMHModAdapterMHRise;
            else if ([as isEqualToString:@"re_nsw2"] || [as isEqualToString:@"nsw2"]) p.adapter = LCMHModAdapterREEngineNSW2;
            else if ([as isEqualToString:@"mhgu"]) p.adapter = LCMHModAdapterMHGU;
            else if ([as isEqualToString:@"switch_overlay"]) p.adapter = LCMHModAdapterSwitchOverlay;
            else if ([as isEqualToString:@"subfolder"] || [as isEqualToString:@"mod_subfolder"]) p.adapter = LCMHModAdapterModSubfolder;
            else if ([as isEqualToString:@"generic"]) p.adapter = LCMHModAdapterGenericFolder;
        } else if ([adVal isKindOfClass:NSNumber.class]) {
            NSInteger n = [adVal integerValue];
            if (n >= 0 && n <= LCMHModAdapterModSubfolder) p.adapter = n;
        }

        NSString *subdir = LCMHProfStr(d[@"modSubdir"]);
        if (subdir.length > 0) {
            NSString *safeSub = LCMHNormalizeSafeRelativePath(subdir);
            if (safeSub.length > 0) p.modSubdir = safeSub;
        }
        p.nexusDomain = LCMHProfStr(d[@"nexusDomain"]);
        p.nexusGameName = LCMHProfStr(d[@"nexusGameName"]);
        p.nexusGameId = [d[@"nexusGameId"] respondsToSelector:@selector(integerValue)] ? [d[@"nexusGameId"] integerValue] : 0;
        p.gameBananaGameId = [d[@"gameBananaGameId"] respondsToSelector:@selector(integerValue)] ? [d[@"gameBananaGameId"] integerValue] : 0;
        p.gameBananaGameName = LCMHProfStr(d[@"gameBananaGameName"]);
        p.steamAppId = [d[@"steamAppId"] respondsToSelector:@selector(integerValue)] ? [d[@"steamAppId"] integerValue] : 0;
        p.steamGameName = LCMHProfStr(d[@"steamGameName"]);
        p.hasSteamWorkshop = (d[@"hasSteamWorkshop"] != nil && [d[@"hasSteamWorkshop"] respondsToSelector:@selector(boolValue)]) ? ([d[@"hasSteamWorkshop"] boolValue] ? 1 : 0) : -1;
        p.engineBadge = LCMHProfStr(d[@"engineBadge"]);
        if ([d[@"kpkaVersion"] respondsToSelector:@selector(integerValue)]) {
            NSInteger kv = [d[@"kpkaVersion"] integerValue];
            if (kv == 0 || kv == 2) p.kpkaVersion = kv;
        }
        if ([d[@"minBasePatch"] respondsToSelector:@selector(integerValue)]) {
            NSInteger mp = [d[@"minBasePatch"] integerValue];
            if (mp >= 0 && mp < 900) p.minBasePatch = mp;
        }
        [parsed addObject:p];
    }
    return parsed;
}

NSArray<LCMHRemoteGameProfile *> *LCMHLoadCachedRemoteProfiles(void) {
    NSData *d = [NSData dataWithContentsOfURL:LCMHRemoteProfilesCacheURL()];
    if (d.length == 0) return @[];
    return LCMHParseRemoteProfilesJSONData(d, nil);
}

LCMHRemoteGameProfile * _Nullable LCMHMatchRemoteProfile(NSString *haystackLower,
                                                         NSArray<LCMHRemoteGameProfile *> *profiles) {
    if (haystackLower.length == 0 || profiles.count == 0) return nil;
    for (LCMHRemoteGameProfile *p in profiles) {
        if (p.match.length > 0 && [haystackLower containsString:p.match]) {
            return p;
        }
    }
    return nil;
}

void LCMHSyncRemoteProfilesWithCompletion(void (^completion)(BOOL success,
                                                             NSUInteger profileCount,
                                                             NSString * _Nullable message)) {
    NSString *urlStr = [NSString stringWithFormat:@"https://raw.githubusercontent.com/%@/main/profiles.json", LCMHGitHubRepo];
    NSURL *u = [NSURL URLWithString:urlStr];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:12.0];
    [req setValue:@"LCModHub/1.4" forHTTPHeaderField:@"User-Agent"];

    [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSInteger status = [resp isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)resp).statusCode : 0;
        if (err || status != 200 || data.length == 0) {
            NSString *msg = err ? err.localizedDescription : [NSString stringWithFormat:@"HTTP %ld", (long)status];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(NO, 0, msg);
            });
            return;
        }
        NSError *parseErr = nil;
        NSArray<LCMHRemoteGameProfile *> *profiles = LCMHParseRemoteProfilesJSONData(data, &parseErr);
        if (parseErr || profiles.count == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) completion(NO, 0, parseErr.localizedDescription ?: @"规则内容为空");
            });
            return;
        }
        [data writeToURL:LCMHRemoteProfilesCacheURL() atomically:YES];
        LCMHLog(@"Synced %lu remote game profiles from GitHub", (unsigned long)profiles.count);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) completion(YES, profiles.count, [NSString stringWithFormat:@"已同步 %lu 条在线适配规则，即时生效无需重装插件。", (unsigned long)profiles.count]);
        });
    }] resume];
}

#pragma mark - On-Device Mod Health Check & Diagnostics

static LCMHHealthCheckItem *LCMHMakeHealthItem(LCMHHealthStatus status, NSString *title, NSString *detail) {
    LCMHHealthCheckItem *it = [LCMHHealthCheckItem new];
    it.status = status;
    it.title = title;
    it.detail = detail;
    return it;
}

LCMHHealthReport *LCMHRunGameHealthCheck(LCMHGameEntry *game,
                                         LCMHModAdapterType effectiveAdapter,
                                         NSString *effectiveModSubdir,
                                         NSInteger configuredPatchIndex,
                                         NSInteger kpkaVersionOverride,
                                         NSArray<NSString *> * _Nullable managedPakNames,
                                         NSArray<NSURL *> * _Nullable enabledStagedDirectories) {
    LCMHHealthReport *report = [LCMHHealthReport new];
    LCMHGameProbeResult *probe = LCMHProbeInstalledGame(game);
    report.probe = probe;

    NSMutableArray<LCMHHealthCheckItem *> *items = [NSMutableArray array];
    NSFileManager *fm = NSFileManager.defaultManager;
    BOOL needsRepair = NO;

    // 1. Data container check
    if (!game.documentsURL || ![fm fileExistsAtPath:game.documentsURL.path]) {
        [items addObject:LCMHMakeHealthItem(LCMHHealthStatusError, @"游戏数据容器", @"未找到 Documents 目录，请先启动一次游戏。")] ;
    } else {
        [items addObject:LCMHMakeHealthItem(LCMHHealthStatusOK, @"游戏数据容器", [NSString stringWithFormat:@"已定位 Documents/%@", effectiveModSubdir])];
    }

    // 2. RomFS / Engine auto-probe report
    BOOL isRE = (effectiveAdapter == LCMHModAdapterMHRise || effectiveAdapter == LCMHModAdapterREEngineNSW2);
    BOOL isSwitch2 = (effectiveAdapter == LCMHModAdapterREEngineNSW2);
    BOOL isDmIOS = (isRE || effectiveAdapter == LCMHModAdapterSwitchOverlay);

    if (probe.isREEngine) {
        BOOL mismatch = (!isRE || probe.isSwitch2 != isSwitch2);
        if (mismatch) {
            needsRepair = YES;
            NSString *curName = isRE ? (isSwitch2 ? @"Switch 2 RE" : @"Switch 1 MHRise") : @"非 RE 引擎模式";
            [items addObject:LCMHMakeHealthItem(LCMHHealthStatusError, @"引擎自动探测与当前设置不一致",
                [NSString stringWithFormat:@"探测到 %@，但当前适配器为 %@；建议改回自动识别或一键修复。",
                 probe.summaryText, curName])];
        } else {
            [items addObject:LCMHMakeHealthItem(LCMHHealthStatusOK, @"游戏本体 RomFS 自动探测", probe.summaryText)];
        }
    } else if (isDmIOS) {
        [items addObject:LCMHMakeHealthItem(probe.foundRomFS ? LCMHHealthStatusOK : LCMHHealthStatusWarning,
                                            @"游戏本体 RomFS 探测",
                                            probe.summaryText)];
    } else {
        [items addObject:LCMHMakeHealthItem(LCMHHealthStatusOK, @"本地目录嗅探", probe.summaryText)];
    }

    // 3. DmIOS env.txt & last-launch log.txt verification
    if (isDmIOS && game.documentsURL) {
        NSURL *envURL = [game.documentsURL URLByAppendingPathComponent:@"env.txt"];
        NSString *envTxt = [NSString stringWithContentsOfURL:envURL encoding:NSUTF8StringEncoding error:nil];
        BOOL hasOverlayKey = ([envTxt containsString:@"DM_ROMFS_OVERLAY="]);
        if (isSwitch2 || effectiveAdapter == LCMHModAdapterSwitchOverlay) {
            if (hasOverlayKey) {
                [items addObject:LCMHMakeHealthItem(LCMHHealthStatusOK, @"env.txt 覆盖挂载配置",
                    [NSString stringWithFormat:@"已配置 DM_ROMFS_OVERLAY（目标：%@）", effectiveModSubdir])];
            } else if (enabledStagedDirectories.count > 0) {
                needsRepair = YES;
                [items addObject:LCMHMakeHealthItem(LCMHHealthStatusError, @"缺少 env.txt 挂载配置",
                    @"Documents/env.txt 未包含 DM_ROMFS_OVERLAY，游戏将看不到 mods/romfs！点击「一键自愈」可自动补全。")] ;
            } else {
                [items addObject:LCMHMakeHealthItem(LCMHHealthStatusOK, @"env.txt 挂载状态", @"当前无已启用 Mod（启用后自动写入）")];
            }
        }

        // Inspect recent DmIOS Documents/log.txt if available
        NSURL *logURL = [game.documentsURL URLByAppendingPathComponent:@"log.txt"];
        NSFileHandle *lfh = [NSFileHandle fileHandleForReadingFromURL:logURL error:nil];
        if (lfh) {
            NSData *head = [lfh readDataOfLength:32768];
            [lfh closeFile];
            NSString *logTxt = [[NSString alloc] initWithData:head encoding:NSUTF8StringEncoding] ?: @"";
            if ([logTxt containsString:@"[LCModHub] Restored DM_ROMFS_OVERLAY="]) {
                [items addObject:LCMHMakeHealthItem(LCMHHealthStatusOK, @"最近启动日志 (log.txt)",
                    @"已确认 LCModHub 启动器挂载保护生效，mods/romfs 成功挂载。")] ;
            } else if ([logTxt containsString:@"boot: env DM_ROMFS_OVERLAY="]) {
                if ([logTxt containsString:@"selective scene textures enabled"] || [logTxt containsString:@"scene edition"]) {
                    [items addObject:LCMHMakeHealthItem(LCMHHealthStatusWarning, @"最近启动日志 (log.txt)",
                        @"检测到 PRAGMATA 无损启动器可能覆盖了 env.txt 的挂载路径；请确认已将 LCModHub v1.3.1+ 设为 LiveContainer 全局插件后重启游戏。")] ;
                } else {
                    [items addObject:LCMHMakeHealthItem(LCMHHealthStatusOK, @"最近启动日志 (log.txt)",
                        @"已读取到 DM_ROMFS_OVERLAY 环境变量。")];
                }
            } else if (logTxt.length > 0 && enabledStagedDirectories.count > 0 && (isSwitch2 || effectiveAdapter == LCMHModAdapterSwitchOverlay)) {
                [items addObject:LCMHMakeHealthItem(LCMHHealthStatusWarning, @"最近启动日志 (log.txt)",
                    @"日志中未出现 DM_ROMFS_OVERLAY，可能是启用 Mod 后尚未重启游戏。")];
            }
        }
    }

    // 4. RE Engine PAK slot collision, KPKA version, and staged unconverted PC textures check
    if (isRE && game.documentsURL) {
        BOOL wantV42 = (kpkaVersionOverride == 2) ? YES : (kpkaVersionOverride == 0) ? NO : (probe.isREEngine ? probe.usesKPKAv42 : isSwitch2);
        NSURL *modsDir = [game.documentsURL URLByAppendingPathComponent:effectiveModSubdir isDirectory:YES];

        NSInteger highestManagedSlot = 0;
        if (managedPakNames.count > 0) {
            for (NSString *pakName in managedPakNames) {
                NSURL *pakURL = [modsDir URLByAppendingPathComponent:pakName];
                if (![fm fileExistsAtPath:pakURL.path]) {
                    needsRepair = YES;
                    [items addObject:LCMHMakeHealthItem(LCMHHealthStatusError, @"补丁包缺失",
                        [NSString stringWithFormat:@"%@ 不存在，点击「一键自愈」重新生成。", pakName])];
                    continue;
                }
                NSInteger slot = LCMHParsePatchIndexFromFilename(pakName);
                if (slot > highestManagedSlot) highestManagedSlot = slot;
                if (probe.officialMaxPatchIndex > 0 && slot > 0 && slot <= probe.officialMaxPatchIndex) {
                    needsRepair = YES;
                    [items addObject:LCMHMakeHealthItem(LCMHHealthStatusError, @"补丁槽位与官方冲突",
                        [NSString stringWithFormat:@"当前 %@ 撞上官方 patch_%03ld，点击「一键自愈」自动迁移至 patch_%03ld。",
                         pakName, (long)probe.officialMaxPatchIndex, (long)(probe.officialMaxPatchIndex + 1)])];
                }
                LCMHKPKAInfo ki = LCMHInspectKPKAPakAtURL(pakURL);
                if (!ki.valid) {
                    needsRepair = YES;
                    [items addObject:LCMHMakeHealthItem(LCMHHealthStatusError, @"补丁包头损坏", pakName)];
                } else if (wantV42 && (ki.minorVersion < 2 || (ki.feature & 0x20U) == 0U)) {
                    needsRepair = YES;
                    [items addObject:LCMHMakeHealthItem(LCMHHealthStatusWarning, @"旧版 KPKA v4.0 补丁",
                        [NSString stringWithFormat:@"%@ 为 KPKA v%u.%u，本游戏应为 KPKA v4.2，点击「一键自愈」无损升级。", pakName, ki.majorVersion, ki.minorVersion])];
                } else {
                    [items addObject:LCMHMakeHealthItem(LCMHHealthStatusOK, @"补丁包格式校验",
                        [NSString stringWithFormat:@"%@（KPKA v%u.%u · %u 项资产 · 无槽位冲突）", pakName, ki.majorVersion, ki.minorVersion, ki.totalFiles])];
                }
            }
        } else if (enabledStagedDirectories.count > 0) {
            needsRepair = YES;
            [items addObject:LCMHMakeHealthItem(LCMHHealthStatusError, @"尚未生成补丁 PAK", @"存在已启用的 Mod 但未生成补丁包，点击「一键自愈」重新打包。")] ;
        }

        // CRITICAL CHECK: RE Engine games like PRAGMATA cap patch loading at /Environment/Package/PatchVersion:<N> in runtime.args!
        if (probe.runtimeArgsRelPath.length > 0 && probe.runtimeArgsPatchVersion > 0 && highestManagedSlot > probe.runtimeArgsPatchVersion) {
            NSURL *ovRA = [modsDir URLByAppendingPathComponent:probe.runtimeArgsRelPath];
            NSInteger ovPatchVer = LCMHParseRuntimeArgsPatchVersion([NSData dataWithContentsOfURL:ovRA]);
            if (ovPatchVer < highestManagedSlot) {
                needsRepair = YES;
                [items addObject:LCMHMakeHealthItem(LCMHHealthStatusError, @"runtime.args 补丁上限不足（Mod 被游戏忽略！）",
                    [NSString stringWithFormat:@"本体 %@ 仅允许加载至 patch_%03ld，导致 patch_%03ld 根本不会被游戏读取！点击「一键自愈」自动覆写 PatchVersion=%ld。",
                     probe.runtimeArgsRelPath, (long)probe.runtimeArgsPatchVersion, (long)highestManagedSlot, (long)highestManagedSlot])];
            } else {
                [items addObject:LCMHMakeHealthItem(LCMHHealthStatusOK, @"runtime.args 补丁上限",
                    [NSString stringWithFormat:@"已覆写 %@（PatchVersion=%ld，允许加载至 patch_%03ld）",
                     probe.runtimeArgsRelPath, (long)ovPatchVer, (long)highestManagedSlot])];
            }
        }

        // Scan enabled staged pak_root/ for any unconverted PC .tex files (e.g. imported under v1.3.0!)
        NSUInteger unconvertedPC = 0;
        for (NSURL *staged in enabledStagedDirectories) {
            NSURL *pakRoot = [staged URLByAppendingPathComponent:@"pak_root" isDirectory:YES];
            NSDirectoryEnumerator<NSURL *> *en = [fm enumeratorAtURL:pakRoot includingPropertiesForKeys:@[NSURLIsRegularFileKey] options:NSDirectoryEnumerationSkipsHiddenFiles errorHandler:nil];
            for (NSURL *f in en) {
                if (![f.lastPathComponent.lowercaseString containsString:@".tex."]) continue;
                NSFileHandle *tfh = [NSFileHandle fileHandleForReadingFromURL:f error:nil];
                NSData *th = tfh ? [tfh readDataOfLength:40] : nil;
                [tfh closeFile];
                if (th.length >= 40 && memcmp(th.bytes, "TEX\0", 4) == 0) {
                    const uint8_t *tb = (const uint8_t *)th.bytes;
                    int32_t swiz = (int32_t)pr_rd32(tb + 20);
                    uint32_t flags = pr_rd32(tb + 28);
                    uint32_t marker = pr_rd32(tb + 36);
                    if (isSwitch2) {
                        if (swiz != 3 || marker != 0x000100C9U || (flags & 0x4000U) != 0U) unconvertedPC++;
                    } else {
                        if (swiz != 1) unconvertedPC++;
                    }
                }
            }
        }
        if (unconvertedPC > 0) {
            needsRepair = YES;
            [items addObject:LCMHMakeHealthItem(LCMHHealthStatusWarning, @"发现未转码的 PC 贴图",
                [NSString stringWithFormat:@"已启用 Mod 中仍有 %lu 张旧版 PC 原始贴图（会导致贴图变紫），点击「一键自愈」立即自动转码并重打包！", (unsigned long)unconvertedPC])];
        } else if (enabledStagedDirectories.count > 0) {
            [items addObject:LCMHMakeHealthItem(LCMHHealthStatusOK, @"贴图格式校验",
                isSwitch2 ? @"全部贴图均为 Switch 2 原生 NVN2 格式 (swizzle=3)" : @"全部贴图均为 Switch 原生 Tegra 格式 (swizzle=1)")];
        }
        (void)configuredPatchIndex;
    }

    NSUInteger wCount = 0, eCount = 0;
    NSMutableString *txt = [NSMutableString stringWithFormat:@"【%@ · Mod 体检报告】\n", game.displayName];
    for (LCMHHealthCheckItem *it in items) {
        NSString *icon = @"✅";
        if (it.status == LCMHHealthStatusWarning) { icon = @"⚠️"; wCount++; }
        else if (it.status == LCMHHealthStatusError) { icon = @"❌"; eCount++; }
        [txt appendFormat:@"\n%@ %@\n   %@\n", icon, it.title, it.detail];
    }
    report.items = items;
    report.warningCount = wCount;
    report.errorCount = eCount;
    report.canAutoRepair = needsRepair || (enabledStagedDirectories.count > 0);
    report.formattedReportText = txt;
    return report;
}
