#import "LCMHEventQuestUnlocker.h"
#import "LCMHCommon.h"
#import "LCMHZipArchive.h"
#import "LCMHREEngineConverter.h"
#import <zlib.h>
#include <string.h>

NSErrorDomain const LCMHEventUnlockErrorDomain = @"com.lcmodhub.eventunlock";

static NSError *LCMHEventError(NSInteger code, NSString *msg) {
    return [NSError errorWithDomain:LCMHEventUnlockErrorDomain code:code userInfo:@{NSLocalizedDescriptionKey: msg ?: @"活动任务解锁失败"}];
}

static inline uint16_t eu_rd16(const uint8_t *p) { return (uint16_t)p[0] | ((uint16_t)p[1] << 8); }
static inline uint32_t eu_rd32(const uint8_t *p) { return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24); }
static inline void eu_wr16(uint8_t *p, uint16_t v) { p[0] = (uint8_t)(v & 0xFF); p[1] = (uint8_t)((v >> 8) & 0xFF); }
static inline void eu_wr32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v & 0xFF); p[1] = (uint8_t)((v >> 8) & 0xFF);
    p[2] = (uint8_t)((v >> 16) & 0xFF); p[3] = (uint8_t)((v >> 24) & 0xFF);
}

@implementation LCMHMHGUEventStatus
@end

@implementation LCMHMHRiseSaveStatus
@end

#pragma mark - MHGU v1.4.0 Constants (from MHGURecomp runtime/services/bonus.c)

enum {
    kMHGUSaveSize     = 0x4EB8BCU,
    kMHGUHeaderSize   = 0x24U,
    kMHGUFlagsStart   = 0xB2A5U,
    kMHGUFlagsEnd     = 0xB310U,
    kMHGUAreaStart    = 0xC000U,
    kMHGUEventSlots   = 0xF899U,   // 160 slots, stride 0x1C00
    kMHGUChalSlots    = 0x127899U, // 40 slots, stride 0x1C00
    kMHGUSlotStride   = 0x1C00U,
};

#pragma mark - MHRise Switch DSSS v2 Constants (from mhrise-save-converter)

enum {
    kDSSSHeaderLen               = 12U,
    kDSSSChecksumLen             = 4U,
    kDSSSFlagDeflate             = 0x08U,
    kDSSSArrayMarker             = 0xFFEEFFEEU,
    kDSSSFieldTypeArray          = -1,
    kDSSSFieldTypeString         = 0x0F,
    kDSSSFieldTypeClass          = 0x11,
    kDSSSArrayTypeValue          = 0,
    kDSSSArrayTypeClass          = 1,
    kMHRiseDlcHunterNativeHash   = 0x1F613294U,
    kMHRiseExtItemPackNativeHash = 0xA81238C6U,
    kMHRiseQuestSaveClassHash    = 0xDC892E15U,
    kMHRisePlatformQuestField    = 0x2A41BA2EU,
};

#pragma mark - MHRise DSSS v2 Self-Describing SavePayload AST

@interface LCMHDSSSField : NSObject
@property (nonatomic, assign) uint32_t fieldHash;
@property (nonatomic, assign) int32_t fieldType;
@property (nonatomic, assign) uint32_t scalarSize;
@property (nonatomic, strong, nullable) NSData *scalarBytes;
@property (nonatomic, strong, nullable) NSData *utf16StringBytes; // raw u16 units
@property (nonatomic, assign) uint32_t utf16StringLen;
@property (nonatomic, strong, nullable) id childClassOrArray; // LCMHDSSSClass or LCMHDSSSArray
@end
@implementation LCMHDSSSField @end

@interface LCMHDSSSClass : NSObject
@property (nonatomic, assign) uint32_t classHash;
@property (nonatomic, strong) NSMutableArray<LCMHDSSSField *> *fields;
@end
@implementation LCMHDSSSClass
- (instancetype)init { self = [super init]; if (self) _fields = [NSMutableArray array]; return self; }
@end

@interface LCMHDSSSArray : NSObject
@property (nonatomic, assign) int32_t memberType;
@property (nonatomic, assign) uint32_t memberSize;
@property (nonatomic, assign) int32_t arrayType;
@property (nonatomic, strong, nullable) NSArray<NSNumber *> *classHashes;
@property (nonatomic, strong) NSMutableArray *values; // LCMHDSSSClass, LCMHDSSSArray, NSData (scalar/string)
@end
@implementation LCMHDSSSArray
- (instancetype)init { self = [super init]; if (self) _values = [NSMutableArray array]; return self; }
@end

@interface LCMHDSSSNativeEntry : NSObject
@property (nonatomic, assign) uint32_t nativeHash;
@property (nonatomic, strong) LCMHDSSSClass *rootClass;
@end
@implementation LCMHDSSSNativeEntry @end

typedef struct {
    const uint8_t *data;
    size_t len;
    size_t pos;
    size_t alignOrigin;
} LCMHDSSSReader;

static BOOL dsss_align(LCMHDSSSReader *r, size_t a) {
    if (a <= 1) return YES;
    size_t absPos = r->alignOrigin + r->pos;
    size_t aligned = (absPos + a - 1) & ~(a - 1);
    size_t nextPos = aligned - r->alignOrigin;
    if (nextPos > r->len) return NO;
    r->pos = nextPos;
    return YES;
}

static BOOL dsss_read_u32(LCMHDSSSReader *r, uint32_t *out) {
    if (r->pos + 4 > r->len) return NO;
    *out = eu_rd32(r->data + r->pos);
    r->pos += 4;
    return YES;
}

static LCMHDSSSClass * _Nullable dsss_read_class(LCMHDSSSReader *r, int depth);
static LCMHDSSSArray * _Nullable dsss_read_array(LCMHDSSSReader *r, int depth);

static NSData * _Nullable dsss_read_sized(LCMHDSSSReader *r, uint32_t size) {
    if (size == 0 || size > r->len) return nil;
    if (size != 1 && !dsss_align(r, size)) return nil;
    if (r->pos + size > r->len) return nil;
    NSData *d = [NSData dataWithBytes:r->data + r->pos length:size];
    r->pos += size;
    return d;
}

static NSData * _Nullable dsss_read_string(LCMHDSSSReader *r, uint32_t *lenOut) {
    if (!dsss_align(r, 4)) return nil;
    uint32_t slen = 0;
    if (!dsss_read_u32(r, &slen)) return nil;
    if (slen > (r->len - r->pos) / 2) return nil;
    NSData *d = [NSData dataWithBytes:r->data + r->pos length:(size_t)slen * 2];
    r->pos += (size_t)slen * 2;
    if (lenOut) *lenOut = slen;
    return d;
}

static LCMHDSSSArray * _Nullable dsss_read_array(LCMHDSSSReader *r, int depth) {
    if (depth > 32) return nil;
    if (!dsss_align(r, 4)) return nil;
    uint32_t mt = 0, ms = 0, count = 0, at = 0;
    if (!dsss_read_u32(r, &mt) || !dsss_read_u32(r, &ms) || !dsss_read_u32(r, &count) || !dsss_read_u32(r, &at)) return nil;
    if ((int32_t)at != kDSSSArrayTypeValue && (int32_t)at != kDSSSArrayTypeClass) return nil;
    if (count > 2000000U) return nil;

    LCMHDSSSArray *arr = [LCMHDSSSArray new];
    arr.memberType = (int32_t)mt;
    arr.memberSize = ms;
    arr.arrayType = (int32_t)at;

    if ((int32_t)at == kDSSSArrayTypeClass && r->pos + 4 <= r->len && eu_rd32(r->data + r->pos) == kDSSSArrayMarker) {
        r->pos += 4;
        if (count > (r->len - r->pos) / 4) return nil;
        NSMutableArray<NSNumber *> *hashes = [NSMutableArray arrayWithCapacity:count];
        for (uint32_t i = 0; i < count; i++) {
            uint32_t h = 0;
            if (!dsss_read_u32(r, &h)) return nil;
            [hashes addObject:@(h)];
        }
        arr.classHashes = hashes;
    }

    for (uint32_t i = 0; i < count; i++) {
        if ((int32_t)at == kDSSSArrayTypeClass) {
            LCMHDSSSClass *c = dsss_read_class(r, depth + 1);
            if (!c) return nil;
            [arr.values addObject:c];
        } else if ((int32_t)mt == kDSSSFieldTypeArray) {
            LCMHDSSSArray *sub = dsss_read_array(r, depth + 1);
            if (!sub) return nil;
            [arr.values addObject:sub];
        } else if ((int32_t)mt == kDSSSFieldTypeString) {
            uint32_t slen = 0;
            NSData *s = dsss_read_string(r, &slen);
            if (!s) return nil;
            [arr.values addObject:s];
        } else {
            NSData *sc = dsss_read_sized(r, ms);
            if (!sc) return nil;
            [arr.values addObject:sc];
        }
    }
    if (!dsss_align(r, 4)) return nil;
    return arr;
}

static LCMHDSSSField * _Nullable dsss_read_field(LCMHDSSSReader *r, int depth) {
    if (depth > 32) return nil;
    uint32_t fh = 0, ft = 0;
    if (!dsss_read_u32(r, &fh) || !dsss_read_u32(r, &ft)) return nil;
    LCMHDSSSField *f = [LCMHDSSSField new];
    f.fieldHash = fh;
    f.fieldType = (int32_t)ft;

    if (f.fieldType == kDSSSFieldTypeArray) {
        LCMHDSSSArray *a = dsss_read_array(r, depth + 1);
        if (!a) return nil;
        f.childClassOrArray = a;
    } else if (f.fieldType == kDSSSFieldTypeClass) {
        LCMHDSSSClass *c = dsss_read_class(r, depth + 1);
        if (!c) return nil;
        f.childClassOrArray = c;
    } else if (f.fieldType == kDSSSFieldTypeString) {
        uint32_t slen = 0;
        NSData *s = dsss_read_string(r, &slen);
        if (!s) return nil;
        f.utf16StringLen = slen;
        f.utf16StringBytes = s;
    } else {
        if (!dsss_align(r, 4)) return nil;
        uint32_t sz = 0;
        if (!dsss_read_u32(r, &sz)) return nil;
        NSData *sc = dsss_read_sized(r, sz);
        if (!sc) return nil;
        f.scalarSize = sz;
        f.scalarBytes = sc;
    }
    if (!dsss_align(r, 4)) return nil;
    return f;
}

static LCMHDSSSClass * _Nullable dsss_read_class(LCMHDSSSReader *r, int depth) {
    if (depth > 32) return nil;
    uint32_t fc = 0, ch = 0;
    if (!dsss_read_u32(r, &fc) || !dsss_read_u32(r, &ch)) return nil;
    if (fc > (r->len - r->pos) / 8U) return nil;
    LCMHDSSSClass *c = [LCMHDSSSClass new];
    c.classHash = ch;
    for (uint32_t i = 0; i < fc; i++) {
        LCMHDSSSField *f = dsss_read_field(r, depth + 1);
        if (!f) return nil;
        [c.fields addObject:f];
    }
    return c;
}

static NSArray<LCMHDSSSNativeEntry *> * _Nullable dsss_parse_payload(NSData *rawPayload, size_t alignOrigin) {
    LCMHDSSSReader r = {(const uint8_t *)rawPayload.bytes, rawPayload.length, 0, alignOrigin};
    NSMutableArray<LCMHDSSSNativeEntry *> *entries = [NSMutableArray array];
    while (r.pos < r.len) {
        size_t rem = r.len - r.pos;
        if (rem < 12) {
            BOOL allZero = YES;
            for (size_t i = r.pos; i < r.len; i++) {
                if (r.data[i] != 0) { allZero = NO; break; }
            }
            if (allZero) break;
        }
        uint32_t nh = 0;
        if (!dsss_read_u32(&r, &nh)) return nil;
        LCMHDSSSClass *cls = dsss_read_class(&r, 0);
        if (!cls) return nil;
        LCMHDSSSNativeEntry *e = [LCMHDSSSNativeEntry new];
        e.nativeHash = nh;
        e.rootClass = cls;
        [entries addObject:e];
    }
    return entries;
}

static void dsss_w_align(NSMutableData *out, size_t alignOrigin, size_t a) {
    if (a <= 1) return;
    size_t absPos = alignOrigin + out.length;
    size_t aligned = (absPos + a - 1) & ~(a - 1);
    size_t targetLen = aligned - alignOrigin;
    if (targetLen > out.length) {
        [out increaseLengthBy:(targetLen - out.length)];
    }
}

static void dsss_w_u32(NSMutableData *out, uint32_t v) {
    uint8_t b[4];
    eu_wr32(b, v);
    [out appendBytes:b length:4];
}

static void dsss_write_class(NSMutableData *out, size_t origin, LCMHDSSSClass *cls);
static void dsss_write_array(NSMutableData *out, size_t origin, LCMHDSSSArray *arr);

static void dsss_write_sized(NSMutableData *out, size_t origin, uint32_t size, NSData *bytes) {
    if (size != 1) dsss_w_align(out, origin, size);
    [out appendData:bytes];
}

static void dsss_write_string(NSMutableData *out, size_t origin, NSData *utf16Bytes) {
    dsss_w_align(out, origin, 4);
    dsss_w_u32(out, (uint32_t)(utf16Bytes.length / 2));
    [out appendData:utf16Bytes];
}

static void dsss_write_array(NSMutableData *out, size_t origin, LCMHDSSSArray *arr) {
    dsss_w_align(out, origin, 4);
    dsss_w_u32(out, (uint32_t)arr.memberType);
    dsss_w_u32(out, arr.memberSize);
    dsss_w_u32(out, (uint32_t)arr.values.count);
    dsss_w_u32(out, (uint32_t)arr.arrayType);

    if (arr.classHashes) {
        dsss_w_u32(out, kDSSSArrayMarker);
        for (NSNumber *n in arr.classHashes) {
            dsss_w_u32(out, n.unsignedIntValue);
        }
    }

    for (id val in arr.values) {
        if (arr.arrayType == kDSSSArrayTypeClass) {
            dsss_write_class(out, origin, (LCMHDSSSClass *)val);
        } else if (arr.memberType == kDSSSFieldTypeArray) {
            dsss_write_array(out, origin, (LCMHDSSSArray *)val);
        } else if (arr.memberType == kDSSSFieldTypeString) {
            dsss_write_string(out, origin, (NSData *)val);
        } else {
            dsss_write_sized(out, origin, arr.memberSize, (NSData *)val);
        }
    }
    dsss_w_align(out, origin, 4);
}

static void dsss_write_field(NSMutableData *out, size_t origin, LCMHDSSSField *f) {
    dsss_w_u32(out, f.fieldHash);
    dsss_w_u32(out, (uint32_t)f.fieldType);
    if (f.fieldType == kDSSSFieldTypeArray) {
        dsss_write_array(out, origin, (LCMHDSSSArray *)f.childClassOrArray);
    } else if (f.fieldType == kDSSSFieldTypeClass) {
        dsss_write_class(out, origin, (LCMHDSSSClass *)f.childClassOrArray);
    } else if (f.fieldType == kDSSSFieldTypeString) {
        dsss_write_string(out, origin, f.utf16StringBytes ?: [NSData data]);
    } else {
        dsss_w_align(out, origin, 4);
        dsss_w_u32(out, f.scalarSize);
        dsss_write_sized(out, origin, f.scalarSize, f.scalarBytes ?: [NSData data]);
    }
    dsss_w_align(out, origin, 4);
}

static void dsss_write_class(NSMutableData *out, size_t origin, LCMHDSSSClass *cls) {
    dsss_w_u32(out, (uint32_t)cls.fields.count);
    dsss_w_u32(out, cls.classHash);
    for (LCMHDSSSField *f in cls.fields) {
        dsss_write_field(out, origin, f);
    }
}

static NSData *dsss_encode_payload(NSArray<LCMHDSSSNativeEntry *> *entries, size_t alignOrigin) {
    NSMutableData *out = [NSMutableData data];
    for (LCMHDSSSNativeEntry *e in entries) {
        dsss_w_u32(out, e.nativeHash);
        dsss_write_class(out, alignOrigin, e.rootClass);
    }
    return out;
}

#pragma mark - Raw Deflate / Inflate for Switch DSSS v2

static NSData * _Nullable dsss_raw_inflate(const uint8_t *src, size_t srcLen) {
    z_stream strm;
    memset(&strm, 0, sizeof(strm));
    if (inflateInit2(&strm, -MAX_WBITS) != Z_OK) return nil;
    strm.next_in = (Bytef *)src;
    strm.avail_in = (uInt)srcLen;

    NSMutableData *out = [NSMutableData data];
    uint8_t chunk[65536];
    int ret = Z_OK;
    while (ret != Z_STREAM_END) {
        strm.next_out = chunk;
        strm.avail_out = sizeof(chunk);
        ret = inflate(&strm, Z_NO_FLUSH);
        if (ret != Z_OK && ret != Z_STREAM_END) {
            inflateEnd(&strm);
            return nil;
        }
        size_t got = sizeof(chunk) - strm.avail_out;
        if (got > 0) {
            if (out.length + got > 64 * 1024 * 1024) {
                inflateEnd(&strm);
                return nil;
            }
            [out appendBytes:chunk length:got];
        }
        if (ret == Z_OK && strm.avail_in == 0 && got == 0) {
            inflateEnd(&strm);
            return nil;
        }
    }
    inflateEnd(&strm);
    return out;
}

static NSData * _Nullable dsss_raw_deflate(NSData *raw) {
    z_stream strm;
    memset(&strm, 0, sizeof(strm));
    if (deflateInit2(&strm, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY) != Z_OK) {
        return nil;
    }
    NSMutableData *out = [NSMutableData dataWithLength:MAX((NSUInteger)256, raw.length / 2)];
    strm.next_in = (Bytef *)raw.bytes;
    strm.avail_in = (uInt)raw.length;
    int status = Z_OK;
    while (status == Z_OK) {
        if (strm.total_out >= out.length) {
            [out increaseLengthBy:MAX((NSUInteger)32768, raw.length / 4)];
        }
        strm.next_out = (Bytef *)out.mutableBytes + strm.total_out;
        strm.avail_out = (uInt)(out.length - strm.total_out);
        status = deflate(&strm, Z_FINISH);
    }
    deflateEnd(&strm);
    if (status != Z_STREAM_END) return nil;
    out.length = strm.total_out;
    return out;
}

#pragma mark - Helper: Extract Archive or Pass Through Directory/File

static NSURL * _Nullable LCMHPrepareSourceFolderOrFile(NSURL *sourceURL, NSURL *tmpDir, NSError **error) {
    NSFileManager *fm = NSFileManager.defaultManager;
    LCMHArchiveFormat fmt = LCMHDetectArchiveFormatAtURL(sourceURL);
    if (fmt == LCMHArchiveFormatDirectory) {
        return sourceURL;
    }
    if (fmt == LCMHArchiveFormatZIP || fmt == LCMHArchiveFormatRAR || fmt == LCMHArchiveFormat7Z || fmt == LCMHArchiveFormatTAR) {
        NSURL *outDir = [tmpDir URLByAppendingPathComponent:@"extracted" isDirectory:YES];
        if (![LCMHZipArchive extractArchiveAtURL:sourceURL toDirectoryURL:outDir limits:nil progress:nil error:error]) {
            return nil;
        }
        return outDir;
    }
    // Single raw file (e.g. `system` or `data001Slot.bin`)
    NSURL *singleDir = [tmpDir URLByAppendingPathComponent:@"single" isDirectory:YES];
    [fm createDirectoryAtURL:singleDir withIntermediateDirectories:YES attributes:nil error:nil];
    NSURL *dst = [singleDir URLByAppendingPathComponent:sourceURL.lastPathComponent];
    if (![fm copyItemAtURL:sourceURL toURL:dst error:error]) {
        return nil;
    }
    return singleDir;
}

#pragma mark - LCMHEventQuestUnlocker Implementation

@implementation LCMHEventQuestUnlocker

+ (BOOL)inspectMHGUSystemData:(NSData *)saveData
               eventQuestsOut:(NSInteger *)eventOut
           challengeQuestsOut:(NSInteger *)chalOut
                     slot1Out:(uint32_t *)slot1Out {
    if (!saveData || saveData.length != kMHGUSaveSize) return NO;
    const uint8_t *s = (const uint8_t *)saveData.bytes;
    if (eu_rd32(s + 0x1C) + kMHGUHeaderSize != kMHGUSaveSize) return NO;
    uint32_t slot1 = eu_rd32(s + 0x34) + kMHGUHeaderSize;
    if (slot1 <= kMHGUChalSlots + 40U * kMHGUSlotStride || slot1 >= kMHGUSaveSize) return NO;

    NSInteger ev = 0, ch = 0;
    for (uint32_t i = 0; i < 160; i++) {
        if (eu_rd32(s + kMHGUEventSlots + i * kMHGUSlotStride) != 0) ev++;
    }
    for (uint32_t i = 0; i < 40; i++) {
        if (eu_rd32(s + kMHGUChalSlots + i * kMHGUSlotStride) != 0) ch++;
    }
    if (eventOut) *eventOut = ev;
    if (chalOut) *chalOut = ch;
    if (slot1Out) *slot1Out = slot1;
    return YES;
}

+ (nullable NSData *)mergeMHGUDonorSystemData:(NSData *)donorData
                         intoTargetSystemData:(NSData *)targetData
                               eventQuestsOut:(NSInteger *)eventOut
                           challengeQuestsOut:(NSInteger *)chalOut
                                        error:(NSError **)error {
    NSInteger dEv = 0, dCh = 0;
    uint32_t dSlot1 = 0, tSlot1 = 0;
    if (![self inspectMHGUSystemData:donorData eventQuestsOut:&dEv challengeQuestsOut:&dCh slot1Out:&dSlot1]) {
        if (error) *error = LCMHEventError(1, @"供体文件不是有效的 MHGU v1.4.0 system 存档（需为 5,159,100 字节）。");
        return nil;
    }
    if (dEv == 0 && dCh == 0) {
        if (error) *error = LCMHEventError(2, @"供体存档内未检测到任何已下载的活动任务，请选择包含满配信数据的 system 存档。");
        return nil;
    }
    if (![self inspectMHGUSystemData:targetData eventQuestsOut:NULL challengeQuestsOut:NULL slot1Out:&tSlot1]) {
        if (error) *error = LCMHEventError(3, @"目标游戏当前 system 存档格式异常，已终止修改以保护存档。");
        return nil;
    }

    uint32_t copyEnd = MIN(dSlot1, tSlot1);
    NSMutableData *merged = [targetData mutableCopy];
    uint8_t *dst = (uint8_t *)merged.mutableBytes;
    const uint8_t *src = (const uint8_t *)donorData.bytes;

    // Exact regions from MHGURecomp bonus.c: [0xB2A5, 0xB310) & [0xC000, slot1)
    memcpy(dst + kMHGUFlagsStart, src + kMHGUFlagsStart, kMHGUFlagsEnd - kMHGUFlagsStart);
    memcpy(dst + kMHGUAreaStart, src + kMHGUAreaStart, copyEnd - kMHGUAreaStart);

    if (eventOut) *eventOut = dEv;
    if (chalOut) *chalOut = dCh;
    return merged;
}

+ (nullable NSURL *)locateMHGUSystemSaveInDocuments:(NSURL *)docsURL {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSArray<NSString *> *candidates = @[
        @"data/save/save_0/system",
        @"data/save_0/system",
        @"data/savedata/system",
        @"save/save_0/system",
        @"save_0/system",
        @"savedata/system",
        @"save/system",
    ];
    for (NSString *rel in candidates) {
        NSURL *u = [docsURL URLByAppendingPathComponent:rel];
        if ([fm fileExistsAtPath:u.path]) return u;
    }
    // Shallow scan for any file named `system` with exact size 0x4EB8BC (skip bonus/ & backups)
    NSDirectoryEnumerator<NSURL *> *en = [fm enumeratorAtURL:docsURL
                                  includingPropertiesForKeys:@[NSURLIsRegularFileKey, NSURLFileSizeKey]
                                                     options:NSDirectoryEnumerationSkipsHiddenFiles
                                                errorHandler:nil];
    for (NSURL *u in en) {
        if (![u.lastPathComponent isEqualToString:@"system"]) continue;
        if ([u.path containsString:@"/bonus/"] || [u.path containsString:@"lcmodhub"]) continue;
        NSNumber *sz = nil;
        [u getResourceValue:&sz forKey:NSURLFileSizeKey error:nil];
        if (sz.unsignedIntValue == kMHGUSaveSize) return u;
    }
    return nil;
}

+ (LCMHMHGUEventStatus *)inspectMHGUStatusForGame:(LCMHGameEntry *)game {
    LCMHMHGUEventStatus *st = [LCMHMHGUEventStatus new];
    if (!game.documentsURL) {
        st.statusDescription = @"尚未生成 MHGU 数据容器，请先启动一次游戏创建存档。";
        return st;
    }
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *sysURL = [self locateMHGUSystemSaveInDocuments:game.documentsURL];
    st.activeSystemSaveURL = sysURL;

    NSURL *bonus1 = [game.documentsURL URLByAppendingPathComponent:@"bonus/system"];
    NSURL *bonus2 = [game.documentsURL URLByAppendingPathComponent:@"data/bonus/system"];
    if ([fm fileExistsAtPath:bonus1.path]) st.bonusSystemURL = bonus1;
    else if ([fm fileExistsAtPath:bonus2.path]) st.bonusSystemURL = bonus2;

    if (sysURL) {
        NSURL *bak = [sysURL.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"system.lcmodhub.bak"];
        st.hasBackup = [fm fileExistsAtPath:bak.path];
        NSData *d = [NSData dataWithContentsOfURL:sysURL];
        NSInteger ev = 0, ch = 0;
        if ([self inspectMHGUSystemData:d eventQuestsOut:&ev challengeQuestsOut:&ch slot1Out:NULL]) {
            st.unlockedEventQuests = ev;
            st.unlockedChallengeQuests = ch;
            st.statusDescription = [NSString stringWithFormat:@"当前存档已解锁 %ld/160 个活动任务 · %ld/40 个挑战任务%@",
                                    (long)ev, (long)ch, st.bonusSystemURL ? @" · 已配置 bonus/system" : @""];
        } else {
            st.statusDescription = @"已找到 system 文件，但大小与 MHGU v1.4.0 标准存档不同。";
        }
    } else if (st.bonusSystemURL) {
        st.statusDescription = @"已就绪 bonus/system！首次进游戏建档时 MHGURecomp 将自动注入全部活动任务。";
    } else {
        st.statusDescription = @"未检测到已创建的 MHGU 存档（可先导入供体到 bonus/system，建档即自动解锁全活动任务）。";
    }
    return st;
}

+ (BOOL)applyMHGUDonorFromURL:(NSURL *)sourceURL
                       toGame:(LCMHGameEntry *)game
                   summaryOut:(NSString * _Nullable * _Nullable)summaryOut
                        error:(NSError **)error {
    if (!game.documentsURL) {
        if (error) *error = LCMHEventError(10, @"未找到 MHGU 数据容器，请先启动一次游戏。");
        return NO;
    }

    BOOL scoped = [sourceURL startAccessingSecurityScopedResource];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *tmpDir = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]
                     URLByAppendingPathComponent:[NSString stringWithFormat:@"lcmh_mhgu_donor_%@", NSUUID.UUID.UUIDString]
                                     isDirectory:YES];
    [fm createDirectoryAtURL:tmpDir withIntermediateDirectories:YES attributes:nil error:nil];

    BOOL ok = NO;
    @try {
        NSURL *scanRoot = LCMHPrepareSourceFolderOrFile(sourceURL, tmpDir, error);
        if (!scanRoot) return NO;

        // Find donor MHGU v1.4.0 system file (exact 0x4EB8BC bytes)
        NSURL *donorURL = nil;
        NSData *donorData = nil;
        NSInteger dEv = 0, dCh = 0;
        NSDirectoryEnumerator<NSURL *> *en = [fm enumeratorAtURL:scanRoot
                                      includingPropertiesForKeys:@[NSURLIsRegularFileKey, NSURLFileSizeKey]
                                                         options:NSDirectoryEnumerationSkipsHiddenFiles
                                                    errorHandler:nil];
        for (NSURL *u in en) {
            NSNumber *isReg = nil, *sz = nil;
            [u getResourceValue:&isReg forKey:NSURLIsRegularFileKey error:nil];
            [u getResourceValue:&sz forKey:NSURLFileSizeKey error:nil];
            if (!isReg.boolValue || sz.unsignedIntValue != kMHGUSaveSize) continue;
            NSData *cand = [NSData dataWithContentsOfURL:u];
            if ([self inspectMHGUSystemData:cand eventQuestsOut:&dEv challengeQuestsOut:&dCh slot1Out:NULL] && (dEv > 0 || dCh > 0)) {
                donorURL = u;
                donorData = cand;
                break;
            }
        }
        if (!donorURL || !donorData) {
            if (error) *error = LCMHEventError(11, @"所选文件/压缩包中未找到含活动任务的 MHGU v1.4.0 `system` 存档（标准大小 5,159,100 字节）。");
            return NO;
        }

        // 1. Install donor into bonus/system & data/bonus/system so MHGURecomp bonus.c covers all new saves too
        for (NSString *bonusRel in @[@"bonus/system", @"data/bonus/system"]) {
            NSURL *bURL = [game.documentsURL URLByAppendingPathComponent:bonusRel];
            [fm createDirectoryAtURL:bURL.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
            [donorData writeToURL:bURL options:NSDataWritingAtomic error:nil];
        }

        // 2. Non-destructively splice into player's existing active `system` (& `system_backup`)!
        NSURL *activeSys = [self locateMHGUSystemSaveInDocuments:game.documentsURL];
        BOOL patchedActive = NO;
        if (activeSys) {
            NSData *curData = [NSData dataWithContentsOfURL:activeSys];
            NSData *merged = [self mergeMHGUDonorSystemData:donorData intoTargetSystemData:curData eventQuestsOut:&dEv challengeQuestsOut:&dCh error:error];
            if (!merged) return NO;

            NSURL *bakURL = [activeSys.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"system.lcmodhub.bak"];
            if (![fm fileExistsAtPath:bakURL.path]) {
                [curData writeToURL:bakURL options:NSDataWritingAtomic error:nil];
            }
            if (![merged writeToURL:activeSys options:NSDataWritingAtomic error:error]) return NO;

            NSURL *sysBak = [activeSys.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"system_backup"];
            if ([fm fileExistsAtPath:sysBak.path]) {
                NSData *curBak = [NSData dataWithContentsOfURL:sysBak];
                NSData *mergedBak = [self mergeMHGUDonorSystemData:donorData intoTargetSystemData:curBak eventQuestsOut:NULL challengeQuestsOut:NULL error:nil];
                if (mergedBak) [mergedBak writeToURL:sysBak options:NSDataWritingAtomic error:nil];
            }
            patchedActive = YES;
        }

        if (summaryOut) {
            *summaryOut = patchedActive
                ? [NSString stringWithFormat:@"已无损解锁 %ld 个活动任务 + %ld 个挑战任务 + 配信艾露猫/道具包！\n你的 3 个猎人进度 100%% 保留未改动（已自动备份原存档），同时写入了 bonus/system。", (long)dEv, (long)dCh]
                : [NSString stringWithFormat:@"已安装满配信 bonus/system（含 %ld 个活动任务 + %ld 个挑战任务），进游戏建档即可自动获得全部活动任务！", (long)dEv, (long)dCh];
        }
        ok = YES;
    } @finally {
        [fm removeItemAtURL:tmpDir error:nil];
        if (scoped) [sourceURL stopAccessingSecurityScopedResource];
    }
    return ok;
}

+ (BOOL)restoreMHGUBackupForGame:(LCMHGameEntry *)game error:(NSError **)error {
    if (!game.documentsURL) {
        if (error) *error = LCMHEventError(12, @"未找到游戏目录");
        return NO;
    }
    NSURL *activeSys = [self locateMHGUSystemSaveInDocuments:game.documentsURL];
    if (!activeSys) {
        if (error) *error = LCMHEventError(13, @"未找到当前存档路径");
        return NO;
    }
    NSURL *bak = [activeSys.URLByDeletingLastPathComponent URLByAppendingPathComponent:@"system.lcmodhub.bak"];
    if (![NSFileManager.defaultManager fileExistsAtPath:bak.path]) {
        if (error) *error = LCMHEventError(14, @"未找到 LCModHub 自动备份文件");
        return NO;
    }
    NSData *d = [NSData dataWithContentsOfURL:bak];
    return [d writeToURL:activeSys options:NSDataWritingAtomic error:error];
}

#pragma mark - MHRise 16.0.2 Switch DSSS v2 Implementation

+ (BOOL)validateSwitchMHRiseDSSSData:(NSData *)data error:(NSError **)error {
    if (!data || data.length < kDSSSHeaderLen + kDSSSChecksumLen + 2) {
        if (error) *error = LCMHEventError(20, @"文件过小，不是有效的 MHRise 存档");
        return NO;
    }
    const uint8_t *b = (const uint8_t *)data.bytes;
    if (memcmp(b, "DSSS", 4) != 0) {
        if (error) *error = LCMHEventError(21, @"缺少 DSSS 存档文件头");
        return NO;
    }
    uint32_t ver = eu_rd32(b + 4);
    uint32_t flags = eu_rd32(b + 8);
    if (ver != 2U) {
        if (error) *error = LCMHEventError(22, [NSString stringWithFormat:@"不支持的 DSSS 版本 (%u)", ver]);
        return NO;
    }
    if ((flags & kDSSSFlagDeflate) == 0) {
        if (error) *error = LCMHEventError(23, @"该文件不是 Switch 格式存档（可能是 Steam Citrus 加密存档，请导入 Switch 版 16.0.2 存档）。");
        return NO;
    }
    uint32_t stored = eu_rd32(b + data.length - kDSSSChecksumLen);
    uint32_t calc = LCMHMurmur3_32(b, data.length - kDSSSChecksumLen, 0xFFFFFFFFU);
    if (stored != calc) {
        if (error) *error = LCMHEventError(24, @"Switch 存档 MurmurHash3 校验不匹配（文件可能损坏）");
        return NO;
    }
    return YES;
}

+ (nullable NSData *)unpackSwitchMHRiseDSSSPayload:(NSData *)dsssData error:(NSError **)error {
    if (![self validateSwitchMHRiseDSSSData:dsssData error:error]) return nil;
    const uint8_t *b = (const uint8_t *)dsssData.bytes;
    size_t compLen = dsssData.length - kDSSSHeaderLen - kDSSSChecksumLen;
    NSData *raw = dsss_raw_inflate(b + kDSSSHeaderLen, compLen);
    if (!raw || raw.length == 0) {
        if (error) *error = LCMHEventError(25, @"解压 Switch DSSS DEFLATE 存档流失败");
        return nil;
    }
    return raw;
}

+ (nullable NSData *)packSwitchMHRiseDSSSPayload:(NSData *)rawPayload error:(NSError **)error {
    if (!rawPayload || rawPayload.length == 0) {
        if (error) *error = LCMHEventError(26, @"存档载荷为空");
        return nil;
    }
    NSData *deflated = dsss_raw_deflate(rawPayload);
    if (!deflated) {
        if (error) *error = LCMHEventError(27, @"压缩 Switch DSSS DEFLATE 流失败");
        return nil;
    }
    NSMutableData *out = [NSMutableData dataWithCapacity:kDSSSHeaderLen + deflated.length + kDSSSChecksumLen];
    uint8_t hdr[12];
    memcpy(hdr, "DSSS", 4);
    eu_wr32(hdr + 4, 2U);
    eu_wr32(hdr + 8, kDSSSFlagDeflate);
    [out appendBytes:hdr length:12];
    [out appendData:deflated];

    uint32_t crc = LCMHMurmur3_32(out.bytes, out.length, 0xFFFFFFFFU);
    uint8_t crcBytes[4];
    eu_wr32(crcBytes, crc);
    [out appendBytes:crcBytes length:4];
    return out;
}

+ (nullable NSData *)mergeMHRiseDonorEventData:(NSData *)donorDSSSData
                              intoTargetDSSS:(NSData *)targetDSSSData
                             mergedClassesOut:(NSUInteger *)mergedClassesOut
                                        error:(NSError **)error {
    NSData *donorRaw = [self unpackSwitchMHRiseDSSSPayload:donorDSSSData error:error];
    if (!donorRaw) return nil;
    NSData *targetRaw = [self unpackSwitchMHRiseDSSSPayload:targetDSSSData error:error];
    if (!targetRaw) return nil;

    NSArray<LCMHDSSSNativeEntry *> *donorEntries = dsss_parse_payload(donorRaw, kDSSSHeaderLen);
    NSArray<LCMHDSSSNativeEntry *> *targetEntries = dsss_parse_payload(targetRaw, kDSSSHeaderLen);
    if (!donorEntries || !targetEntries) {
        if (error) *error = LCMHEventError(28, @"解析 MHRise RE Engine 存档类结构失败");
        return nil;
    }

    NSMutableDictionary<NSNumber *, LCMHDSSSNativeEntry *> *donorByNative = [NSMutableDictionary dictionary];
    LCMHDSSSField *donorPlatformQuestField = nil;

    for (LCMHDSSSNativeEntry *de in donorEntries) {
        donorByNative[@(de.nativeHash)] = de;
        if (de.rootClass.classHash == kMHRiseQuestSaveClassHash) {
            for (LCMHDSSSField *f in de.rootClass.fields) {
                if (f.fieldHash == kMHRisePlatformQuestField) {
                    donorPlatformQuestField = f;
                }
            }
        }
    }

    NSMutableArray<LCMHDSSSNativeEntry *> *mergedEntries = [NSMutableArray arrayWithCapacity:targetEntries.count];
    NSUInteger mergedCount = 0;
    BOOL hasDlc = NO, hasExtPack = NO;

    for (LCMHDSSSNativeEntry *te in targetEntries) {
        if (te.nativeHash == kMHRiseDlcHunterNativeHash && donorByNative[@(kMHRiseDlcHunterNativeHash)]) {
            [mergedEntries addObject:donorByNative[@(kMHRiseDlcHunterNativeHash)]];
            hasDlc = YES;
            mergedCount++;
            continue;
        }
        if (te.nativeHash == kMHRiseExtItemPackNativeHash && donorByNative[@(kMHRiseExtItemPackNativeHash)]) {
            [mergedEntries addObject:donorByNative[@(kMHRiseExtItemPackNativeHash)]];
            hasExtPack = YES;
            mergedCount++;
            continue;
        }
        if (te.rootClass.classHash == kMHRiseQuestSaveClassHash && donorPlatformQuestField) {
            for (NSUInteger i = 0; i < te.rootClass.fields.count; i++) {
                if (te.rootClass.fields[i].fieldHash == kMHRisePlatformQuestField) {
                    te.rootClass.fields[i] = donorPlatformQuestField;
                    mergedCount++;
                    break;
                }
            }
        }
        [mergedEntries addObject:te];
    }

    if (!hasDlc && donorByNative[@(kMHRiseDlcHunterNativeHash)]) {
        [mergedEntries addObject:donorByNative[@(kMHRiseDlcHunterNativeHash)]];
        mergedCount++;
    }
    if (!hasExtPack && donorByNative[@(kMHRiseExtItemPackNativeHash)]) {
        [mergedEntries addObject:donorByNative[@(kMHRiseExtItemPackNativeHash)]];
        mergedCount++;
    }

    if (mergedClassesOut) *mergedClassesOut = mergedCount;
    NSData *encoded = dsss_encode_payload(mergedEntries, kDSSSHeaderLen);
    return [self packSwitchMHRiseDSSSPayload:encoded error:error];
}

+ (LCMHMHRiseSaveStatus *)inspectMHRiseStatusForGame:(LCMHGameEntry *)game {
    LCMHMHRiseSaveStatus *st = [LCMHMHRiseSaveStatus new];
    if (!game.documentsURL) {
        st.statusDescription = @"尚未生成崛起数据容器，请先启动一次游戏创建存档。";
        return st;
    }
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *saveDir = [game.documentsURL URLByAppendingPathComponent:@"save" isDirectory:YES];
    st.saveDirectoryURL = saveDir;
    st.hasBackup = [fm fileExistsAtPath:[game.documentsURL URLByAppendingPathComponent:@"save_lcmodhub_backup"].path];

    NSURL *sysBin = [saveDir URLByAppendingPathComponent:@"data00-1.bin"];
    if ([fm fileExistsAtPath:sysBin.path]) {
        NSData *d = [NSData dataWithContentsOfURL:sysBin];
        st.hasSystemSave = [self validateSwitchMHRiseDSSSData:d error:nil];
    }

    NSInteger slots = 0;
    for (int i = 1; i <= 3; i++) {
        NSURL *slotURL = [saveDir URLByAppendingPathComponent:[NSString stringWithFormat:@"data00%dSlot.bin", i]];
        if (![fm fileExistsAtPath:slotURL.path]) continue;
        NSData *d = [NSData dataWithContentsOfURL:slotURL];
        NSData *raw = [self unpackSwitchMHRiseDSSSPayload:d error:nil];
        if (raw) {
            slots++;
            NSArray<LCMHDSSSNativeEntry *> *entries = dsss_parse_payload(raw, kDSSSHeaderLen);
            for (LCMHDSSSNativeEntry *e in entries) {
                if (e.nativeHash == kMHRiseDlcHunterNativeHash) st.hasDlcHunterClass = YES;
            }
        }
    }
    st.validSlotCount = slots;

    if (slots > 0 || st.hasSystemSave) {
        st.statusDescription = [NSString stringWithFormat:@"检测到 Switch DSSS v2 存档（系统档 %@ · 猎人槽位 %ld 个）%@",
                                st.hasSystemSave ? @"正常" : @"缺失",
                                (long)slots,
                                st.hasBackup ? @" · 已有安全备份" : @""];
    } else {
        st.statusDescription = @"未在 Documents/save/ 检测到崛起存档，请先进入游戏创建角色，或直接导入全量 16.0.2 满活动存档。";
    }
    return st;
}

+ (BOOL)applyMHRiseDonorFromURL:(NSURL *)sourceURL
                         toGame:(LCMHGameEntry *)game
         preserveHunterProgress:(BOOL)preserveHunterProgress
                     summaryOut:(NSString * _Nullable * _Nullable)summaryOut
                          error:(NSError **)error {
    if (!game.documentsURL) {
        if (error) *error = LCMHEventError(30, @"未找到崛起数据容器，请先启动一次游戏。");
        return NO;
    }

    BOOL scoped = [sourceURL startAccessingSecurityScopedResource];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *tmpDir = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]
                     URLByAppendingPathComponent:[NSString stringWithFormat:@"lcmh_mhr_donor_%@", NSUUID.UUID.UUIDString]
                                     isDirectory:YES];
    [fm createDirectoryAtURL:tmpDir withIntermediateDirectories:YES attributes:nil error:nil];

    BOOL ok = NO;
    @try {
        NSURL *scanRoot = LCMHPrepareSourceFolderOrFile(sourceURL, tmpDir, error);
        if (!scanRoot) return NO;

        NSMutableDictionary<NSString *, NSURL *> *donorBins = [NSMutableDictionary dictionary];
        NSDirectoryEnumerator<NSURL *> *en = [fm enumeratorAtURL:scanRoot
                                      includingPropertiesForKeys:@[NSURLIsRegularFileKey]
                                                         options:NSDirectoryEnumerationSkipsHiddenFiles
                                                    errorHandler:nil];
        for (NSURL *u in en) {
            NSNumber *isReg = nil;
            [u getResourceValue:&isReg forKey:NSURLIsRegularFileKey error:nil];
            if (!isReg.boolValue) continue;
            if (![u.pathExtension.lowercaseString isEqualToString:@"bin"]) continue;
            NSData *d = [NSData dataWithContentsOfURL:u];
            if ([self validateSwitchMHRiseDSSSData:d error:nil]) {
                donorBins[u.lastPathComponent] = u;
            }
        }

        if (donorBins.count == 0) {
            if (error) *error = LCMHEventError(31, @"未在所选文件/压缩包中找到有效的 Switch 版 MHRise 存档（data00-1.bin / data001Slot.bin）。注意：Steam PC 加密存档无法直接用于 Switch 版，请使用 Switch 16.0.2 存档或先转换。");
            return NO;
        }

        NSURL *saveDir = [game.documentsURL URLByAppendingPathComponent:@"save" isDirectory:YES];
        [fm createDirectoryAtURL:saveDir withIntermediateDirectories:YES attributes:nil error:nil];

        // Auto-backup existing Documents/save/ once before first modification
        NSURL *bakDir = [game.documentsURL URLByAppendingPathComponent:@"save_lcmodhub_backup" isDirectory:YES];
        if (![fm fileExistsAtPath:bakDir.path]) {
            [fm copyItemAtURL:saveDir toURL:bakDir error:nil];
        }

        if (!preserveHunterProgress) {
            for (NSString *fname in donorBins) {
                NSURL *dst = [saveDir URLByAppendingPathComponent:fname];
                [fm removeItemAtURL:dst error:nil];
                if (![fm copyItemAtURL:donorBins[fname] toURL:dst error:error]) return NO;
            }
            if (summaryOut) {
                *summaryOut = [NSString stringWithFormat:@"已导入 %lu 个 Switch 16.0.2 存档文件到 Documents/save/（原存档已自动备份到 save_lcmodhub_backup，随时可一键还原）。", (unsigned long)donorBins.count];
            }
            ok = YES;
            return YES;
        }

        // Preserve player's own hunter progress: splice donor DLC/Event Quest blocks into player's existing slots!
        NSURL *donorSlotURL = donorBins[@"data001Slot.bin"] ?: donorBins[@"data002Slot.bin"] ?: donorBins[@"data003Slot.bin"];
        NSURL *donorSysURL = donorBins[@"data00-1.bin"];

        NSUInteger patchedSlots = 0, totalMergedClasses = 0;
        if (donorSlotURL) {
            NSData *donorSlotData = [NSData dataWithContentsOfURL:donorSlotURL];
            for (int i = 1; i <= 3; i++) {
                NSString *slotName = [NSString stringWithFormat:@"data00%dSlot.bin", i];
                NSURL *playerSlotURL = [saveDir URLByAppendingPathComponent:slotName];
                if (![fm fileExistsAtPath:playerSlotURL.path]) continue;
                NSData *playerData = [NSData dataWithContentsOfURL:playerSlotURL];
                NSUInteger mc = 0;
                NSData *merged = [self mergeMHRiseDonorEventData:donorSlotData intoTargetDSSS:playerData mergedClassesOut:&mc error:error];
                if (!merged) return NO;
                if (![merged writeToURL:playerSlotURL options:NSDataWritingAtomic error:error]) return NO;
                patchedSlots++;
                totalMergedClasses += mc;
            }
        }

        if (donorSysURL) {
            NSURL *playerSysURL = [saveDir URLByAppendingPathComponent:@"data00-1.bin"];
            if ([fm fileExistsAtPath:playerSysURL.path]) {
                NSData *mergedSys = [self mergeMHRiseDonorEventData:[NSData dataWithContentsOfURL:donorSysURL]
                                                     intoTargetDSSS:[NSData dataWithContentsOfURL:playerSysURL]
                                                   mergedClassesOut:NULL
                                                              error:nil];
                if (mergedSys) [mergedSys writeToURL:playerSysURL options:NSDataWritingAtomic error:nil];
            }
        }

        if (patchedSlots == 0) {
            if (error) *error = LCMHEventError(32, @"你的 Documents/save/ 中尚未找到可合并的猎人槽位（data001Slot.bin）。若还没建角色，请选「直接导入全量 16.0.2 满活动存档」。");
            return NO;
        }

        if (summaryOut) {
            *summaryOut = [NSString stringWithFormat:@"已无损将供体的活动任务/配信特典数据段（共 %lu 项）移植进你的 %lu 个猎人槽位！\n你的装备、HR/MR 与箱子进度 100%% 保留，且已自动备份原存档。",
                           (unsigned long)totalMergedClasses, (unsigned long)patchedSlots];
        }
        ok = YES;
    } @finally {
        [fm removeItemAtURL:tmpDir error:nil];
        if (scoped) [sourceURL stopAccessingSecurityScopedResource];
    }
    return ok;
}

+ (BOOL)restoreMHRiseBackupForGame:(LCMHGameEntry *)game error:(NSError **)error {
    if (!game.documentsURL) {
        if (error) *error = LCMHEventError(33, @"未找到游戏目录");
        return NO;
    }
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *bakDir = [game.documentsURL URLByAppendingPathComponent:@"save_lcmodhub_backup" isDirectory:YES];
    if (![fm fileExistsAtPath:bakDir.path]) {
        if (error) *error = LCMHEventError(34, @"未找到崛起存档自动备份");
        return NO;
    }
    NSURL *saveDir = [game.documentsURL URLByAppendingPathComponent:@"save" isDirectory:YES];
    [fm removeItemAtURL:saveDir error:nil];
    return [fm copyItemAtURL:bakDir toURL:saveDir error:error];
}

@end
