#import "LCMHREEngineConverter.h"
#import "LCMHCommon.h"
#import <zlib.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

NSErrorDomain const LCMHREEngineErrorDomain = @"com.lcmodhub.reengine";

@implementation LCMHMHRiseConversionReport
- (instancetype)init {
    self = [super init];
    if (self) {
        _warnings = [NSMutableArray array];
        _summaryText = @"";
    }
    return self;
}
@end

static NSError *LCMHREMakeError(NSInteger code, NSString *msg) {
    return [NSError errorWithDomain:LCMHREEngineErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: msg ?: @"RE Engine 转换失败"}];
}

#pragma mark - Little-Endian Helpers

static inline uint16_t rd16(const uint8_t *p) {
    return (uint16_t)p[0] | ((uint16_t)p[1] << 8);
}
static inline uint32_t rd32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}
static inline uint64_t rd64(const uint8_t *p) {
    return (uint64_t)rd32(p) | ((uint64_t)rd32(p + 4) << 32);
}
static inline void wr16(uint8_t *p, uint16_t v) {
    p[0] = (uint8_t)(v & 0xFF);
    p[1] = (uint8_t)((v >> 8) & 0xFF);
}
static inline void wr32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v & 0xFF);
    p[1] = (uint8_t)((v >> 8) & 0xFF);
    p[2] = (uint8_t)((v >> 16) & 0xFF);
    p[3] = (uint8_t)((v >> 24) & 0xFF);
}
static inline void wr64(uint8_t *p, uint64_t v) {
    wr32(p, (uint32_t)(v & 0xFFFFFFFFULL));
    wr32(p + 4, (uint32_t)(v >> 32));
}

#pragma mark - MurmurHash3_x86_32 & xxHash (REE.PAK.Tool Compatible)

static inline uint32_t rotl32(uint32_t x, int r) {
    return (x << r) | (x >> (32 - r));
}

static inline uint64_t rotl64(uint64_t x, int r) {
    return (x << r) | (x >> (64 - r));
}

uint32_t LCMHMurmur3_32(const void *data, size_t len, uint32_t seed) {
    const uint8_t *bytes = (const uint8_t *)data;
    const uint32_t c1 = 0xCC9E2D51U;
    const uint32_t c2 = 0x1B873593U;

    uint32_t h1 = seed;
    size_t nblocks = len / 4;
    for (size_t i = 0; i < nblocks; i++) {
        uint32_t k1 = rd32(bytes + i * 4);
        k1 *= c1;
        k1 = rotl32(k1, 15);
        k1 *= c2;
        h1 ^= k1;
        h1 = rotl32(h1, 13);
        h1 = h1 * 5U + 0xE6546B64U;
    }

    const uint8_t *tail = bytes + nblocks * 4;
    uint32_t k1 = 0;
    switch (len & 3) {
        case 3: k1 ^= ((uint32_t)tail[2]) << 16; /* fallthrough */
        case 2: k1 ^= ((uint32_t)tail[1]) << 8;  /* fallthrough */
        case 1: k1 ^= ((uint32_t)tail[0]);
            k1 *= c1;
            k1 = rotl32(k1, 15);
            k1 *= c2;
            h1 ^= k1;
            break;
        default: break;
    }

    h1 ^= (uint32_t)len;
    h1 ^= h1 >> 16;
    h1 *= 0x85EBCA6BU;
    h1 ^= h1 >> 13;
    h1 *= 0xC2B2AE35U;
    h1 ^= h1 >> 16;
    return h1;
}

static uint32_t LCMHMurmur3UTF16LE(NSString *str) {
    if (str.length == 0) return LCMHMurmur3_32("", 0, 0xFFFFFFFFU);
    NSData *utf16 = [str dataUsingEncoding:NSUTF16LittleEndianStringEncoding];
    if (!utf16) return 0;
    return LCMHMurmur3_32(utf16.bytes, utf16.length, 0xFFFFFFFFU);
}

uint64_t LCMHREEnginePathHash64(NSString *relativePath) {
    NSString *norm = [relativePath stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];
    while ([norm hasPrefix:@"/"]) {
        norm = [norm substringFromIndex:1];
    }
    uint32_t hashLower = LCMHMurmur3UTF16LE(norm.lowercaseString);
    uint32_t hashUpper = LCMHMurmur3UTF16LE(norm.uppercaseString);
    return (((uint64_t)hashUpper) << 32) | (uint64_t)hashLower;
}

static uint32_t LCMHXXHash32(const uint8_t *p, size_t len, uint32_t seed) {
    const uint32_t P1 = 2654435761U;
    const uint32_t P2 = 2246822519U;
    const uint32_t P3 = 3266489917U;
    const uint32_t P4 = 668265263U;
    const uint32_t P5 = 374761393U;

    const uint8_t *end = p + len;
    uint32_t h32;
    if (len >= 16) {
        const uint8_t *limit = end - 16;
        uint32_t v1 = seed + P1 + P2;
        uint32_t v2 = seed + P2;
        uint32_t v3 = seed;
        uint32_t v4 = seed - P1;
        do {
            v1 = rotl32(v1 + rd32(p) * P2, 13) * P1; p += 4;
            v2 = rotl32(v2 + rd32(p) * P2, 13) * P1; p += 4;
            v3 = rotl32(v3 + rd32(p) * P2, 13) * P1; p += 4;
            v4 = rotl32(v4 + rd32(p) * P2, 13) * P1; p += 4;
        } while (p <= limit);
        h32 = rotl32(v1, 1) + rotl32(v2, 7) + rotl32(v3, 12) + rotl32(v4, 18);
    } else {
        h32 = seed + P5;
    }
    h32 += (uint32_t)len;
    while (p + 4 <= end) {
        h32 = rotl32(h32 + rd32(p) * P3, 17) * P4;
        p += 4;
    }
    while (p < end) {
        h32 = rotl32(h32 + (uint32_t)(*p++) * P5, 11) * P1;
    }
    h32 ^= h32 >> 15;
    h32 *= P2;
    h32 ^= h32 >> 13;
    h32 *= P3;
    h32 ^= h32 >> 16;
    return h32;
}

static uint64_t LCMHXXHash64Round(uint64_t acc, uint64_t input) {
    const uint64_t P1 = 11400714785074694791ULL;
    const uint64_t P2 = 14029467366897019727ULL;
    acc += input * P2;
    acc = rotl64(acc, 31);
    acc *= P1;
    return acc;
}

static uint64_t LCMHXXHash64Merge(uint64_t acc, uint64_t val) {
    const uint64_t P1 = 11400714785074694791ULL;
    const uint64_t P4 = 9650029242287828579ULL;
    val = LCMHXXHash64Round(0, val);
    acc ^= val;
    acc = acc * P1 + P4;
    return acc;
}

static uint64_t LCMHXXHash64(const uint8_t *p, size_t len, uint64_t seed) {
    const uint64_t P1 = 11400714785074694791ULL;
    const uint64_t P2 = 14029467366897019727ULL;
    const uint64_t P3 = 1609587929392839161ULL;
    const uint64_t P4 = 9650029242287828579ULL;
    const uint64_t P5 = 2870177450012600261ULL;

    const uint8_t *end = p + len;
    uint64_t h64;
    if (len >= 32) {
        const uint8_t *limit = end - 32;
        uint64_t v1 = seed + P1 + P2;
        uint64_t v2 = seed + P2;
        uint64_t v3 = seed;
        uint64_t v4 = seed - P1;
        do {
            v1 = LCMHXXHash64Round(v1, rd64(p)); p += 8;
            v2 = LCMHXXHash64Round(v2, rd64(p)); p += 8;
            v3 = LCMHXXHash64Round(v3, rd64(p)); p += 8;
            v4 = LCMHXXHash64Round(v4, rd64(p)); p += 8;
        } while (p <= limit);
        h64 = rotl64(v1, 1) + rotl64(v2, 7) + rotl64(v3, 12) + rotl64(v4, 18);
        h64 = LCMHXXHash64Merge(h64, v1);
        h64 = LCMHXXHash64Merge(h64, v2);
        h64 = LCMHXXHash64Merge(h64, v3);
        h64 = LCMHXXHash64Merge(h64, v4);
    } else {
        h64 = seed + P5;
    }
    h64 += (uint64_t)len;
    while (p + 8 <= end) {
        uint64_t k1 = LCMHXXHash64Round(0, rd64(p));
        h64 ^= k1;
        h64 = rotl64(h64, 27) * P1 + P4;
        p += 8;
    }
    if (p + 4 <= end) {
        h64 ^= (uint64_t)rd32(p) * P1;
        h64 = rotl64(h64, 23) * P2 + P3;
        p += 4;
    }
    while (p < end) {
        h64 ^= (uint64_t)(*p++) * P5;
        h64 = rotl64(h64, 11) * P1;
    }
    h64 ^= h64 >> 33;
    h64 *= P2;
    h64 ^= h64 >> 29;
    h64 *= P3;
    h64 ^= h64 >> 32;
    return h64;
}

uint64_t LCMHREEngineDataChecksum64(const void *data, size_t len) {
    if (!data || len == 0) return 0;
    uint64_t h64 = LCMHXXHash64((const uint8_t *)data, len, 0xFFFFFFFFULL);
    uint8_t h64Bytes[8];
    wr64(h64Bytes, h64);
    uint32_t h32 = LCMHXXHash32(h64Bytes, 8, 0xFFFFFFFFU);
    return (h64 << 32) | (uint64_t)h32;
}

#pragma mark - RE Engine .tex.28 Format & Tegra Block-Linear Swizzling

typedef struct {
    uint32_t blockW;
    uint32_t blockH;
    uint32_t blockBytes;
    uint32_t packetTexelW;
    uint32_t packetTexelH;
    BOOL supported;
} LCMHTexFormatInfo;

static LCMHTexFormatInfo LCMHGetTexFormatInfo(uint32_t fmt) {
    LCMHTexFormatInfo info = {0, 0, 0, 0, 0, NO};
    // BC1 / BC4: 4x4 block, 8 bytes/block -> 2 horizontal blocks per 16-byte packet -> (8, 4)
    if ((fmt >= 0x46 && fmt <= 0x48) || (fmt >= 0x4F && fmt <= 0x51)) {
        info = (LCMHTexFormatInfo){4, 4, 8, 8, 4, YES};
        return info;
    }
    // BC2 / BC3 / BC5 / BC6H / BC7: 4x4 block, 16 bytes/block -> (4, 4)
    if ((fmt >= 0x49 && fmt <= 0x4E) || (fmt >= 0x52 && fmt <= 0x54) || (fmt >= 0x5E && fmt <= 0x63)) {
        info = (LCMHTexFormatInfo){4, 4, 16, 4, 4, YES};
        return info;
    }
    // 128-bit uncompressed (R32G32B32A32)
    if (fmt >= 0x01 && fmt <= 0x04) {
        info = (LCMHTexFormatInfo){1, 1, 16, 1, 1, YES};
        return info;
    }
    // 64-bit uncompressed (R16G16B16A16, R32G32)
    if ((fmt >= 0x09 && fmt <= 0x12)) {
        info = (LCMHTexFormatInfo){1, 1, 8, 2, 1, YES};
        return info;
    }
    // 32-bit uncompressed (R8G8B8A8, B8G8R8A8, B8G8R8X8, R10G10B10A2, R11G11B10, R16G16, R32, R9G9B9E5)
    if ((fmt >= 0x17 && fmt <= 0x2B) || fmt == 0x43 || fmt == 0x57 || fmt == 0x58 || (fmt >= 0x59 && fmt <= 0x5D)) {
        info = (LCMHTexFormatInfo){1, 1, 4, 4, 1, YES};
        return info;
    }
    // 16-bit uncompressed (R8G8, R16, B5G6R5, B5G5R5A1)
    if ((fmt >= 0x30 && fmt <= 0x3B) || fmt == 0x55 || fmt == 0x56) {
        info = (LCMHTexFormatInfo){1, 1, 2, 8, 1, YES};
        return info;
    }
    // 8-bit uncompressed (R8, A8)
    if (fmt >= 0x3C && fmt <= 0x41) {
        info = (LCMHTexFormatInfo){1, 1, 1, 16, 1, YES};
        return info;
    }
    // ASTC Switch formats (block = 16 bytes, packet = 1 block)
    switch (fmt) {
        case 0x401: case 0x402: case 0x403: info = (LCMHTexFormatInfo){4, 4, 16, 4, 4, YES}; break;
        case 0x404: case 0x405: case 0x406: info = (LCMHTexFormatInfo){5, 4, 16, 5, 4, YES}; break;
        case 0x407: case 0x408: case 0x409: info = (LCMHTexFormatInfo){5, 5, 16, 5, 5, YES}; break;
        case 0x40A: case 0x40B: case 0x40C: info = (LCMHTexFormatInfo){6, 5, 16, 6, 5, YES}; break;
        case 0x40D: case 0x40E: case 0x40F: info = (LCMHTexFormatInfo){6, 6, 16, 6, 6, YES}; break;
        case 0x410: case 0x411: case 0x412: info = (LCMHTexFormatInfo){8, 5, 16, 8, 5, YES}; break;
        case 0x413: case 0x414: case 0x415: info = (LCMHTexFormatInfo){8, 6, 16, 8, 6, YES}; break;
        case 0x416: case 0x417: case 0x418: info = (LCMHTexFormatInfo){8, 8, 16, 8, 8, YES}; break;
        case 0x419: case 0x41A: case 0x41B: info = (LCMHTexFormatInfo){10, 5, 16, 10, 5, YES}; break;
        case 0x41C: case 0x41D: case 0x41E: info = (LCMHTexFormatInfo){10, 6, 16, 10, 6, YES}; break;
        case 0x41F: case 0x420: case 0x421: info = (LCMHTexFormatInfo){10, 8, 16, 10, 8, YES}; break;
        case 0x422: case 0x423: case 0x424: info = (LCMHTexFormatInfo){10, 10, 16, 10, 10, YES}; break;
        case 0x425: case 0x426: case 0x427: info = (LCMHTexFormatInfo){12, 10, 16, 12, 10, YES}; break;
        case 0x428: case 0x429: case 0x42A: info = (LCMHTexFormatInfo){12, 12, 16, 12, 12, YES}; break;
        default: break;
    }
    return info;
}

static inline uint32_t ruD(uint32_t x, uint32_t y) {
    return (x + y - 1U) / y;
}

static inline uint32_t ulog2_ceil(uint32_t x) {
    if (x <= 1U) return 0U;
    return 32U - (uint32_t)__builtin_clz(x - 1U);
}

static inline uint32_t LCMHComputeSwizzleY(uint32_t height, uint32_t packetTexelH) {
    uint32_t dy = ulog2_ceil(ruD(height, packetTexelH));
    if (dy <= 3U) return 0U;
    uint32_t sy = dy - 3U;
    return sy > 4U ? 4U : sy;
}

static inline uint32_t LCMHMapPacketOffset(uint32_t x, uint32_t y, uint32_t swizzleH, uint32_t hyperWCount) {
    // Matches MHR_Tex_Chopper CoordinateMapping:
    // square = 2x2 (area 4), block = 2x4 squares -> CoB = 4x8 (area 32),
    // superblock = 1 x (1<<swizzleH) blocks -> CoSu = 4 x (8<<swizzleH) (area 32<<swizzleH)
    uint32_t sbH = 1U << swizzleH;
    uint32_t coSuW = 4U;
    uint32_t coSuH = 8U * sbH;
    uint32_t coSuArea = 32U * sbH;

    uint32_t superblockX = x / coSuW;
    uint32_t superblockY = y / coSuH;
    uint32_t sbX = x % coSuW;
    uint32_t sbY = y % coSuH;

    uint32_t blockX = sbX / 4U; // always 0 when sbW == 1
    uint32_t blockY = sbY / 8U;
    uint32_t bX = sbX % 4U;
    uint32_t bY = sbY % 8U;

    uint32_t squareX = bX / 2U;
    uint32_t squareY = bY / 2U;
    uint32_t lX = bX % 2U;
    uint32_t lY = bY % 2U;

    return superblockY * coSuArea * hyperWCount
         + superblockX * coSuArea
         + blockX * 32U * sbH
         + blockY * 32U
         + squareX * 4U * 4U
         + squareY * 4U
         + lX * 2U
         + lY;
}

NSData * _Nullable LCMHConvertPCTex28ToSwitch(NSData *inputData,
                                              BOOL * _Nullable alreadySwizzledOut,
                                              NSError **error) {
    if (alreadySwizzledOut) *alreadySwizzledOut = NO;
    if (!inputData || inputData.length < 40) {
        if (error) *error = LCMHREMakeError(1, @"TEX 文件过小或损坏");
        return nil;
    }

    const uint8_t *src = (const uint8_t *)inputData.bytes;
    size_t srcLen = inputData.length;

    if (src[0] != 'T' || src[1] != 'E' || src[2] != 'X' || src[3] != 0) {
        if (error) *error = LCMHREMakeError(2, @"无效的 RE Engine TEX 文件头");
        return nil;
    }

    uint32_t version = rd32(src + 4);
    if (version != 28 && version != 30) {
        if (error) *error = LCMHREMakeError(3, [NSString stringWithFormat:@"不支持的 TEX 版本 (%u)，MHRise 需要 .tex.28", version]);
        return nil;
    }

    uint16_t width = rd16(src + 8);
    uint16_t height = rd16(src + 10);
    uint16_t depth = rd16(src + 12);
    uint16_t counts = rd16(src + 14);
    uint32_t imageCount = (uint32_t)(counts & 0x3FFU);
    uint32_t mipCount = (uint32_t)((counts >> 12) & 0xFU);
    uint32_t format = rd32(src + 16);
    int32_t swizzleControl = (int32_t)rd32(src + 20);

    if (swizzleControl == 1) {
        if (alreadySwizzledOut) *alreadySwizzledOut = YES;
        return inputData;
    }

    if (width == 0 || height == 0 || imageCount == 0 || mipCount == 0) {
        if (error) *error = LCMHREMakeError(4, @"TEX 尺寸或 Mipmap 数量无效");
        return nil;
    }

    LCMHTexFormatInfo fmtInfo = LCMHGetTexFormatInfo(format);
    if (!fmtInfo.supported) {
        if (error) *error = LCMHREMakeError(5, [NSString stringWithFormat:@"未识别的纹理格式 (0x%X)", format]);
        return nil;
    }

    size_t totalMips = (size_t)imageCount * (size_t)mipCount;
    size_t mipTableOffset = 0x28;
    size_t headerTotalSize = mipTableOffset + totalMips * 16;
    if (headerTotalSize > srcLen) {
        if (error) *error = LCMHREMakeError(6, @"TEX Mipmap 表越界");
        return nil;
    }

    NSMutableData *outData = [NSMutableData dataWithLength:headerTotalSize];
    uint8_t *hdr = (uint8_t *)outData.mutableBytes;
    memcpy(hdr, src, 0x20); // Preserve magic, version, dims, counts, format, cubemap, unkn04, NULL0

    // Set Switch swizzleControl = 1 and Switch swizzleData at 0x20..0x27
    wr32(hdr + 20, 1U);
    uint32_t topSy = LCMHComputeSwizzleY(height, fmtInfo.packetTexelH);
    hdr[0x20] = (uint8_t)(topSy & 0x0FU); // swizzleHeightDepth (depth=0, height=topSy)
    hdr[0x21] = 0;                        // swizzleWidth = 0
    wr16(hdr + 0x22, 0);                  // NULL1 = 0
    wr16(hdr + 0x24, 7);                  // SEVEN = 7
    wr16(hdr + 0x26, 1);                  // ONE_1 = 1

    NSMutableData *payloads = [NSMutableData data];
    uint64_t runningOffset = (uint64_t)headerTotalSize;

    for (uint32_t img = 0; img < imageCount; img++) {
        for (uint32_t mip = 0; mip < mipCount; mip++) {
            size_t idx = (size_t)img * mipCount + mip;
            const uint8_t *pcMip = src + mipTableOffset + idx * 16;
            uint64_t pcOffset = rd64(pcMip + 0);
            uint32_t pcPitchOrComp = rd32(pcMip + 8);
            uint32_t pcUncompSize = rd32(pcMip + 12);

            uint32_t div = 1U << mip;
            uint32_t mw = ruD(width, div);
            uint32_t mh = ruD(height, div);

            uint32_t targetBlocksX = ruD(mw, fmtInfo.blockW);
            uint32_t targetBlocksY = ruD(mh, fmtInfo.blockH);
            uint32_t tightRowBytes = targetBlocksX * fmtInfo.blockBytes;

            // Detect whether PC mip uses scanline pitch padding or tightly-packed rows
            uint32_t srcRowStride = tightRowBytes;
            if (pcPitchOrComp >= tightRowBytes && (uint64_t)pcPitchOrComp * targetBlocksY <= pcUncompSize) {
                srcRowStride = pcPitchOrComp;
            }

            uint32_t wcount = ruD(mw, fmtInfo.packetTexelW);
            uint32_t hcount = ruD(mh, fmtInfo.packetTexelH);
            uint32_t paddedRowBytes = wcount * 16U;

            uint32_t sy = LCMHComputeSwizzleY(mh, fmtInfo.packetTexelH);
            if (sy > topSy) sy = topSy;
            uint32_t sbH = 1U << sy;
            uint32_t hyperWCount = ruD(wcount, 4U);
            uint32_t hyperHCount = ruD(hcount, 8U * sbH);
            uint32_t hyperW = hyperWCount * 4U;
            uint32_t hyperH = hyperHCount * (8U * sbH);
            uint64_t swizzledTotalBytes = (uint64_t)hyperW * (uint64_t)hyperH * 16ULL;

            if (swizzledTotalBytes > 256ULL * 1024ULL * 1024ULL) {
                if (error) *error = LCMHREMakeError(7, @"单张纹理尺寸超出安全上限");
                return nil;
            }

            // Build row-padded linear packet buffer
            size_t linearBufSize = (size_t)wcount * (size_t)hcount * 16U;
            uint8_t *linearBuf = (uint8_t *)calloc(1, linearBufSize);
            uint8_t *swizzledBuf = (uint8_t *)calloc(1, (size_t)swizzledTotalBytes);
            if (!linearBuf || !swizzledBuf) {
                free(linearBuf);
                free(swizzledBuf);
                if (error) *error = LCMHREMakeError(8, @"内存不足，无法转换纹理");
                return nil;
            }

            if (pcOffset < srcLen) {
                uint64_t availInFile = srcLen - pcOffset;
                uint64_t mipAvail = MIN(availInFile, (uint64_t)pcUncompSize);
                const uint8_t *pcData = src + pcOffset;

                uint32_t rowsToCopy = MIN(targetBlocksY, hcount);
                uint32_t copyPerRow = MIN(tightRowBytes, paddedRowBytes);
                for (uint32_t row = 0; row < rowsToCopy; row++) {
                    uint64_t rowOff = (uint64_t)row * srcRowStride;
                    if (rowOff >= mipAvail) break;
                    uint64_t canCopy = MIN((uint64_t)copyPerRow, mipAvail - rowOff);
                    memcpy(linearBuf + (size_t)row * paddedRowBytes, pcData + rowOff, (size_t)canCopy);
                }
            }

            // Permute 16-byte packets from linear (x, y) to Tegra Block-Linear swizzled offset
            uint32_t maxPackets = hyperW * hyperH;
            for (uint32_t y = 0; y < hcount; y++) {
                const uint8_t *rowPackets = linearBuf + (size_t)y * paddedRowBytes;
                for (uint32_t x = 0; x < wcount; x++) {
                    uint32_t dstPacket = LCMHMapPacketOffset(x, y, sy, hyperWCount);
                    if (dstPacket < maxPackets) {
                        memcpy(swizzledBuf + (size_t)dstPacket * 16U, rowPackets + (size_t)x * 16U, 16U);
                    }
                }
            }

            // Trim trailing zero bytes exactly like MHR_Tex_Chopper (dds.py trim)
            size_t trimmedLen = (size_t)swizzledTotalBytes;
            while (trimmedLen > 0 && swizzledBuf[trimmedLen - 1] == 0) {
                trimmedLen--;
            }

            // Write updated Switch mip header entry
            uint8_t *dstMip = (uint8_t *)outData.mutableBytes + mipTableOffset + idx * 16;
            wr64(dstMip + 0, runningOffset);
            wr32(dstMip + 8, (uint32_t)trimmedLen);
            wr32(dstMip + 12, (uint32_t)swizzledTotalBytes);

            if (trimmedLen > 0) {
                [payloads appendBytes:swizzledBuf length:trimmedLen];
                runningOffset += trimmedLen;
            }

            free(linearBuf);
            free(swizzledBuf);
        }
    }

    [outData appendData:payloads];
    (void)depth;
    return outData;
}

NSData * _Nullable LCMHDeswizzleSwitchTex28(NSData *switchTexData, NSError **error) {
    if (!switchTexData || switchTexData.length < 40) {
        if (error) *error = LCMHREMakeError(1, @"TEX 文件无效");
        return nil;
    }
    const uint8_t *src = (const uint8_t *)switchTexData.bytes;
    size_t srcLen = switchTexData.length;
    if (src[0] != 'T' || src[1] != 'E' || src[2] != 'X' || src[3] != 0) {
        if (error) *error = LCMHREMakeError(2, @"无效的 TEX 文件头");
        return nil;
    }
    uint32_t version = rd32(src + 4);
    if (version != 28 && version != 30) {
        if (error) *error = LCMHREMakeError(3, @"不支持的 TEX 版本");
        return nil;
    }
    int32_t swizzleControl = (int32_t)rd32(src + 20);
    if (swizzleControl != 1) {
        return switchTexData;
    }

    uint16_t width = rd16(src + 8);
    uint16_t height = rd16(src + 10);
    uint16_t counts = rd16(src + 14);
    uint32_t imageCount = (uint32_t)(counts & 0x3FFU);
    uint32_t mipCount = (uint32_t)((counts >> 12) & 0xFU);
    uint32_t format = rd32(src + 16);
    uint32_t topSy = (uint32_t)(src[0x20] & 0x0FU);

    LCMHTexFormatInfo fmtInfo = LCMHGetTexFormatInfo(format);
    if (!fmtInfo.supported) {
        if (error) *error = LCMHREMakeError(5, @"未识别的纹理格式");
        return nil;
    }

    size_t totalMips = (size_t)imageCount * (size_t)mipCount;
    size_t mipTableOffset = 0x28;
    size_t headerTotalSize = mipTableOffset + totalMips * 16;
    if (headerTotalSize > srcLen) {
        if (error) *error = LCMHREMakeError(6, @"TEX Mipmap 表越界");
        return nil;
    }

    NSMutableData *outData = [NSMutableData dataWithLength:headerTotalSize];
    uint8_t *hdr = (uint8_t *)outData.mutableBytes;
    memcpy(hdr, src, 0x20);
    wr32(hdr + 20, (uint32_t)-1); // PC linear swizzleControl = -1
    memset(hdr + 0x20, 0, 8);     // PC swizzleNull

    NSMutableData *payloads = [NSMutableData data];
    uint64_t runningOffset = (uint64_t)headerTotalSize;

    for (uint32_t img = 0; img < imageCount; img++) {
        for (uint32_t mip = 0; mip < mipCount; mip++) {
            size_t idx = (size_t)img * mipCount + mip;
            const uint8_t *swMip = src + mipTableOffset + idx * 16;
            uint64_t swOffset = rd64(swMip + 0);
            uint32_t swCompSize = rd32(swMip + 8);
            uint32_t swUncompSize = rd32(swMip + 12);

            uint32_t div = 1U << mip;
            uint32_t mw = ruD(width, div);
            uint32_t mh = ruD(height, div);

            uint32_t targetBlocksX = ruD(mw, fmtInfo.blockW);
            uint32_t targetBlocksY = ruD(mh, fmtInfo.blockH);
            uint32_t tightRowBytes = targetBlocksX * fmtInfo.blockBytes;
            uint32_t linearTotalBytes = tightRowBytes * targetBlocksY;

            uint32_t wcount = ruD(mw, fmtInfo.packetTexelW);
            uint32_t hcount = ruD(mh, fmtInfo.packetTexelH);
            uint32_t paddedRowBytes = wcount * 16U;

            uint32_t sy = LCMHComputeSwizzleY(mh, fmtInfo.packetTexelH);
            if (sy > topSy) sy = topSy;
            uint32_t sbH = 1U << sy;
            uint32_t hyperWCount = ruD(wcount, 4U);
            uint32_t hyperHCount = ruD(hcount, 8U * sbH);
            uint32_t hyperW = hyperWCount * 4U;
            uint32_t hyperH = hyperHCount * (8U * sbH);
            size_t expandedSize = MAX((size_t)swUncompSize, (size_t)hyperW * (size_t)hyperH * 16U);

            uint8_t *expanded = (uint8_t *)calloc(1, expandedSize);
            uint8_t *paddedLinear = (uint8_t *)calloc(1, (size_t)wcount * (size_t)hcount * 16U);
            uint8_t *tightLinear = (uint8_t *)calloc(1, linearTotalBytes);
            if (!expanded || !paddedLinear || !tightLinear) {
                free(expanded); free(paddedLinear); free(tightLinear);
                if (error) *error = LCMHREMakeError(8, @"内存不足");
                return nil;
            }

            if (swOffset < srcLen && swCompSize > 0) {
                size_t copyLen = MIN((size_t)swCompSize, MIN(srcLen - (size_t)swOffset, expandedSize));
                memcpy(expanded, src + swOffset, copyLen);
            }

            uint32_t maxPackets = (uint32_t)(expandedSize / 16U);
            for (uint32_t y = 0; y < hcount; y++) {
                uint8_t *rowPackets = paddedLinear + (size_t)y * paddedRowBytes;
                for (uint32_t x = 0; x < wcount; x++) {
                    uint32_t srcPacket = LCMHMapPacketOffset(x, y, sy, hyperWCount);
                    if (srcPacket < maxPackets) {
                        memcpy(rowPackets + (size_t)x * 16U, expanded + (size_t)srcPacket * 16U, 16U);
                    }
                }
            }

            // Trim row padding back down to tight block rows
            uint32_t copyRows = MIN(targetBlocksY, hcount);
            uint32_t copyCols = MIN(tightRowBytes, paddedRowBytes);
            for (uint32_t row = 0; row < copyRows; row++) {
                memcpy(tightLinear + (size_t)row * tightRowBytes, paddedLinear + (size_t)row * paddedRowBytes, copyCols);
            }

            uint8_t *dstMip = (uint8_t *)outData.mutableBytes + mipTableOffset + idx * 16;
            wr64(dstMip + 0, runningOffset);
            wr32(dstMip + 8, tightRowBytes);
            wr32(dstMip + 12, linearTotalBytes);

            [payloads appendBytes:tightLinear length:linearTotalBytes];
            runningOffset += linearTotalBytes;

            free(expanded);
            free(paddedLinear);
            free(tightLinear);
        }
    }

    [outData appendData:payloads];
    return outData;
}

#pragma mark - RE Engine KPKA v4.0 .pak Builder & Inspector

LCMHKPKAInfo LCMHInspectKPKAPakAtURL(NSURL *pakURL) {
    LCMHKPKAInfo info;
    memset(&info, 0, sizeof(info));
    if (!pakURL) return info;
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingFromURL:pakURL error:nil];
    NSData *head = fh ? [fh readDataOfLength:16] : nil;
    [fh closeFile];
    if (head.length < 16) return info;

    const uint8_t *b = (const uint8_t *)head.bytes;
    info.magic = rd32(b + 0);
    info.majorVersion = b[4];
    info.minorVersion = b[5];
    info.feature = rd16(b + 6);
    info.totalFiles = rd32(b + 8);
    info.fingerprint = rd32(b + 12);
    info.valid = (info.magic == 0x414B504BU && (info.majorVersion == 2 || info.majorVersion == 4));
    info.isEncrypted = (info.feature != 0);
    return info;
}

typedef struct {
    uint64_t hashName;
    int64_t offset;
    int64_t compressedSize;
    int64_t decompressedSize;
    int64_t attributes;
    uint64_t checksum;
} LCMHKPKAEntryRecord;

static int LCMHCompareKPKAEntries(const void *a, const void *b) {
    uint64_t ha = ((const LCMHKPKAEntryRecord *)a)->hashName;
    uint64_t hb = ((const LCMHKPKAEntryRecord *)b)->hashName;
    if (ha < hb) return -1;
    if (ha > hb) return 1;
    return 0;
}

static BOOL LCMHShouldKeepUncompressedInPAK(const uint8_t *buf, size_t len) {
    if (len < 8) return YES;
    uint32_t m1 = rd32(buf);
    uint32_t m2 = rd32(buf + 4);
    // Matches REE.Packer: mov, wem/bnk, pck, pak, ftyp must stay uncompressed
    if (m1 == 0x75B22630U || m1 == 0x564D4552U || m1 == 0x44484B42U || m1 == 0x4B504B41U || m2 == 0x70797466U) {
        return YES;
    }
    return NO;
}

static NSData * _Nullable LCMHRawDeflatePayload(NSData *src) {
    if (src.length == 0) return [NSData data];
    z_stream strm;
    memset(&strm, 0, sizeof(strm));
    if (deflateInit2(&strm, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY) != Z_OK) {
        return nil;
    }
    NSMutableData *out = [NSMutableData dataWithLength:MAX((NSUInteger)64, src.length / 2)];
    strm.next_in = (Bytef *)src.bytes;
    strm.avail_in = (uInt)src.length;
    int status = Z_OK;
    while (status == Z_OK) {
        if (strm.total_out >= out.length) {
            [out increaseLengthBy:MAX((NSUInteger)32768, src.length / 4)];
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

static BOOL LCMHWriteKPKAWithProvider(NSArray<NSString *> *paths,
                                      NSData * _Nullable (^dataProvider)(NSString *relPath, NSError **err),
                                      NSURL *outputPakURL,
                                      BOOL useDeflateCompression,
                                      NSError **error) {
    if (!outputPakURL || paths.count == 0) {
        if (error) *error = LCMHREMakeError(20, @"没有可打包的文件");
        return NO;
    }

    NSFileManager *fm = NSFileManager.defaultManager;
    [fm createDirectoryAtURL:outputPakURL.URLByDeletingLastPathComponent
 withIntermediateDirectories:YES
                  attributes:nil
                       error:nil];

    NSURL *tmpURL = [outputPakURL.URLByDeletingLastPathComponent
                     URLByAppendingPathComponent:[NSString stringWithFormat:@".%@.tmp", outputPakURL.lastPathComponent]];
    FILE *fp = fopen(tmpURL.path.fileSystemRepresentation, "wb");
    if (!fp) {
        if (error) *error = LCMHREMakeError(21, @"无法创建临时 PAK 输出文件");
        return NO;
    }

    uint32_t totalFiles = (uint32_t)paths.count;
    uint8_t header[16];
    wr32(header + 0, 0x414B504BU); // "KPKA"
    wr32(header + 4, 4U);          // major=4, minor=0, feature=0
    wr32(header + 8, totalFiles);
    wr32(header + 12, 0xDEC0ADDEU);

    if (fwrite(header, 1, 16, fp) != 16) {
        fclose(fp);
        [fm removeItemAtURL:tmpURL error:nil];
        if (error) *error = LCMHREMakeError(22, @"写入 PAK 文件头失败");
        return NO;
    }

    // Reserve entry table (48 bytes * totalFiles)
    size_t tableBytes = (size_t)totalFiles * 48U;
    uint8_t *zeros = (uint8_t *)calloc(1, tableBytes);
    if (!zeros || fwrite(zeros, 1, tableBytes, fp) != tableBytes) {
        free(zeros);
        fclose(fp);
        [fm removeItemAtURL:tmpURL error:nil];
        if (error) *error = LCMHREMakeError(23, @"写入 PAK 索引表占位失败");
        return NO;
    }
    free(zeros);

    LCMHKPKAEntryRecord *records = (LCMHKPKAEntryRecord *)calloc(totalFiles, sizeof(LCMHKPKAEntryRecord));
    if (!records) {
        fclose(fp);
        [fm removeItemAtURL:tmpURL error:nil];
        if (error) *error = LCMHREMakeError(24, @"内存不足");
        return NO;
    }

    int64_t currentOffset = 16LL + (int64_t)tableBytes;
    for (uint32_t i = 0; i < totalFiles; i++) {
        @autoreleasepool {
            NSString *relPath = paths[i];
            NSError *provErr = nil;
            NSData *raw = dataProvider(relPath, &provErr);
            if (!raw) {
                free(records);
                fclose(fp);
                [fm removeItemAtURL:tmpURL error:nil];
                if (error) *error = provErr ?: LCMHREMakeError(25, [NSString stringWithFormat:@"读取打包文件失败：%@", relPath]);
                return NO;
            }

            LCMHKPKAEntryRecord rec;
            rec.hashName = LCMHREEnginePathHash64(relPath);
            rec.offset = currentOffset;
            rec.decompressedSize = (int64_t)raw.length;
            rec.checksum = LCMHREEngineDataChecksum64(raw.bytes, raw.length);

            NSData *toWrite = raw;
            int64_t attrs = 0; // Compression.NONE
            if (useDeflateCompression && raw.length >= 64 && !LCMHShouldKeepUncompressedInPAK((const uint8_t *)raw.bytes, raw.length)) {
                NSData *deflated = LCMHRawDeflatePayload(raw);
                if (deflated && deflated.length > 0 && deflated.length < raw.length) {
                    toWrite = deflated;
                    attrs = 1; // Compression.INFLATE
                }
            }
            rec.compressedSize = (int64_t)toWrite.length;
            rec.attributes = attrs;

            if (toWrite.length > 0 && fwrite(toWrite.bytes, 1, toWrite.length, fp) != toWrite.length) {
                free(records);
                fclose(fp);
                [fm removeItemAtURL:tmpURL error:nil];
                if (error) *error = LCMHREMakeError(26, @"写入 PAK 文件内容失败（请检查存储空间）");
                return NO;
            }
            currentOffset += (int64_t)toWrite.length;
            records[i] = rec;
        }
    }

    // CRITICAL: RE Engine requires entry table sorted ascending by uint64_t hashName!
    qsort(records, totalFiles, sizeof(LCMHKPKAEntryRecord), LCMHCompareKPKAEntries);

    if (fseeko(fp, 16, SEEK_SET) != 0) {
        free(records);
        fclose(fp);
        [fm removeItemAtURL:tmpURL error:nil];
        if (error) *error = LCMHREMakeError(27, @"定位 PAK 索引表失败");
        return NO;
    }

    uint8_t entryBuf[48];
    for (uint32_t i = 0; i < totalFiles; i++) {
        wr64(entryBuf + 0, records[i].hashName);
        wr64(entryBuf + 8, (uint64_t)records[i].offset);
        wr64(entryBuf + 16, (uint64_t)records[i].compressedSize);
        wr64(entryBuf + 24, (uint64_t)records[i].decompressedSize);
        wr64(entryBuf + 32, (uint64_t)records[i].attributes);
        wr64(entryBuf + 40, records[i].checksum);
        if (fwrite(entryBuf, 1, 48, fp) != 48) {
            free(records);
            fclose(fp);
            [fm removeItemAtURL:tmpURL error:nil];
            if (error) *error = LCMHREMakeError(28, @"回写 PAK 索引表失败");
            return NO;
        }
    }

    free(records);
    fclose(fp);

    [fm removeItemAtURL:outputPakURL error:nil];
    NSError *mvErr = nil;
    if (![fm moveItemAtURL:tmpURL toURL:outputPakURL error:&mvErr]) {
        [fm removeItemAtURL:tmpURL error:nil];
        if (error) *error = mvErr ?: LCMHREMakeError(29, @"移动 PAK 到目标目录失败");
        return NO;
    }
    return YES;
}

BOOL LCMHBuildKPKAPakFromFiles(NSDictionary<NSString *, NSData *> *files,
                               NSURL *outputPakURL,
                               BOOL useDeflateCompression,
                               NSError **error) {
    NSArray<NSString *> *keys = [files.allKeys sortedArrayUsingSelector:@selector(compare:)];
    return LCMHWriteKPKAWithProvider(keys, ^NSData * _Nullable(NSString *relPath, NSError **err) {
        return files[relPath];
    }, outputPakURL, useDeflateCompression, error);
}

BOOL LCMHBuildMergedKPKAPakFromRoots(NSArray<NSURL *> *rootDirectories,
                                     NSURL *outputPakURL,
                                     BOOL useDeflateCompression,
                                     NSUInteger * _Nullable packedFileCountOut,
                                     NSError **error) {
    if (packedFileCountOut) *packedFileCountOut = 0;
    NSFileManager *fm = NSFileManager.defaultManager;

    // Map lowercase relative path -> canonical relative path & source file URL (later roots override earlier roots)
    NSMutableDictionary<NSString *, NSURL *> *pathToFile = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSString *> *lowerToCanonical = [NSMutableDictionary dictionary];

    for (NSURL *root in rootDirectories) {
        if (![fm fileExistsAtPath:root.path]) continue;
        NSDirectoryEnumerator<NSURL *> *en = [fm enumeratorAtURL:root
                                      includingPropertiesForKeys:@[NSURLIsRegularFileKey]
                                                         options:NSDirectoryEnumerationSkipsHiddenFiles
                                                    errorHandler:nil];
        NSString *rootPath = LCMHCanonicalExistingPath(root);
        NSString *rootPrefix = [rootPath hasSuffix:@"/"] ? rootPath : [rootPath stringByAppendingString:@"/"];

        for (NSURL *fileURL in en) {
            NSNumber *isReg = nil;
            [fileURL getResourceValue:&isReg forKey:NSURLIsRegularFileKey error:nil];
            if (!isReg.boolValue) continue;

            NSString *full = LCMHCanonicalExistingPath(fileURL);
            if (![full hasPrefix:rootPrefix]) continue;
            NSString *rel = [full substringFromIndex:rootPrefix.length];
            NSString *norm = LCMHNormalizeSafeRelativePath(rel);
            if (!norm) continue;
            // Only pack natives/... inside KPKA patch
            if (![norm.lowercaseString hasPrefix:@"natives/"]) continue;

            NSString *key = norm.lowercaseString;
            lowerToCanonical[key] = norm;
            pathToFile[key] = fileURL;
        }
    }

    if (pathToFile.count == 0) {
        [fm removeItemAtURL:outputPakURL error:nil];
        return YES;
    }

    NSMutableArray<NSString *> *canonicalPaths = [NSMutableArray arrayWithCapacity:pathToFile.count];
    NSMutableDictionary<NSString *, NSURL *> *canonicalToURL = [NSMutableDictionary dictionaryWithCapacity:pathToFile.count];
    for (NSString *k in [pathToFile.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        NSString *c = lowerToCanonical[k];
        [canonicalPaths addObject:c];
        canonicalToURL[c] = pathToFile[k];
    }

    BOOL ok = LCMHWriteKPKAWithProvider(canonicalPaths, ^NSData * _Nullable(NSString *relPath, NSError **err) {
        NSURL *u = canonicalToURL[relPath];
        return [NSData dataWithContentsOfURL:u options:NSDataReadingMappedIfSafe error:err];
    }, outputPakURL, useDeflateCompression, error);

    if (ok && packedFileCountOut) {
        *packedFileCountOut = canonicalPaths.count;
    }
    return ok;
}

#pragma mark - RE Engine PC -> Switch / Switch 2 Mod Tree Staging & Analysis

static NSString * _Nullable LCMHExtractNativesRelativePathForTarget(NSString *relPath,
                                                                    LCMHREEngineTargetPlatform targetPlatform,
                                                                    BOOL *wasSTMOut) {
    if (wasSTMOut) *wasSTMOut = NO;
    NSString *targetPrefix = (targetPlatform == LCMHREEngineTargetNSW2) ? @"natives/NSW2/" : @"natives/NSW/";
    NSArray<NSString *> *parts = [relPath componentsSeparatedByString:@"/"];
    for (NSUInteger i = 0; i < parts.count; i++) {
        if ([parts[i].lowercaseString isEqualToString:@"natives"] && i + 2 < parts.count) {
            NSString *platform = parts[i + 1].uppercaseString;
            NSArray<NSString *> *rest = [parts subarrayWithRange:NSMakeRange(i + 2, parts.count - (i + 2))];
            NSString *tail = [rest componentsJoinedByString:@"/"];
            if ([platform isEqualToString:@"STM"] || [platform isEqualToString:@"X64"]) {
                if (wasSTMOut) *wasSTMOut = YES;
                return [targetPrefix stringByAppendingString:tail];
            } else if ([platform isEqualToString:@"NSW"] || [platform isEqualToString:@"NSW2"]) {
                return [targetPrefix stringByAppendingString:tail];
            }
        }
    }
    return nil;
}

static BOOL LCMHShouldSkipJunkAssetInNatives(NSString *relPath) {
    NSString *nameLow = relPath.lastPathComponent.lowercaseString;
    NSString *ext = nameLow.pathExtension;
    // Author source textures / docs / duplicate backup copies inside natives/
    if ([@[@"dds", @"png", @"jpg", @"jpeg", @"webp", @"ini", @"md", @"bak", @"orig", @"psd"] containsObject:ext]) {
        return YES;
    }
    if ([nameLow containsString:@" - copy."]) {
        return YES;
    }
    return NO;
}

static BOOL LCMHIsTex28Path(NSString *path) {
    NSString *lower = path.lowercaseString;
    return [lower hasSuffix:@".tex.28"] || [lower hasSuffix:@".tex.30"];
}

static BOOL LCMHIsModernRETexPath(NSString *path) {
    NSString *lower = path.lowercaseString;
    return [lower containsString:@".tex."];
}

static BOOL LCMHIsStreamingTexPath(NSString *path) {
    NSString *lower = path.lowercaseString;
    return [lower containsString:@"/streaming/"] && ([lower hasSuffix:@".tex.28"] || [lower hasSuffix:@".tex.30"]);
}

static BOOL LCMHIsIncompatibleWindowsScriptPath(NSString *path) {
    NSString *lower = path.lowercaseString;
    if ([lower containsString:@"reframework/"] || [lower hasPrefix:@"reframework/"]) return YES;
    NSString *ext = lower.pathExtension;
    return [@[@"lua", @"dll", @"asi", @"exe", @"bat", @"cmd", @"ps1"] containsObject:ext];
}

static BOOL LCMHLooksLikeAtmosphereCheatFile(NSURL *fileURL) {
    if (![fileURL.pathExtension.lowercaseString isEqualToString:@"txt"]) return NO;
    NSData *d = [NSData dataWithContentsOfURL:fileURL];
    if (d.length == 0 || d.length > 512 * 1024) return NO;
    NSString *text = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    if (!text) return NO;
    // Atmosphere cheats contain [Section] and 8-hex-digit opcode lines like 04000000
    BOOL hasBracket = [text containsString:@"["] && [text containsString:@"]"];
    NSRegularExpression *rx = [NSRegularExpression regularExpressionWithPattern:@"(?m)^\\s*[0-9A-Fa-f]{8}\\s+[0-9A-Fa-f]{8}" options:0 error:nil];
    BOOL hasCode = [rx firstMatchInString:text options:0 range:NSMakeRange(0, text.length)] != nil;
    return hasBracket && hasCode;
}

LCMHMHRiseConversionReport * _Nullable LCMHConvertAndStageMHRiseModTree(NSURL *extractedSourceDir,
                                                                        NSURL *stagedOutputDir,
                                                                        NSError **error) {
    return LCMHConvertAndStageREEngineModTree(extractedSourceDir, stagedOutputDir, LCMHREEngineTargetNSW, error);
}

LCMHMHRiseConversionReport * _Nullable LCMHConvertAndStageREEngineModTree(NSURL *extractedSourceDir,
                                                                          NSURL *stagedOutputDir,
                                                                          LCMHREEngineTargetPlatform targetPlatform,
                                                                          NSError **error) {
    BOOL isNSW2 = (targetPlatform == LCMHREEngineTargetNSW2);
    NSFileManager *fm = NSFileManager.defaultManager;
    [fm removeItemAtURL:stagedOutputDir error:nil];
    if (![fm createDirectoryAtURL:stagedOutputDir withIntermediateDirectories:YES attributes:nil error:error]) {
        return nil;
    }

    NSURL *pakRootDir = [stagedOutputDir URLByAppendingPathComponent:@"pak_root" isDirectory:YES];
    NSURL *directPaksDir = [stagedOutputDir URLByAppendingPathComponent:@"direct_paks" isDirectory:YES];
    NSURL *cheatsDir = [stagedOutputDir URLByAppendingPathComponent:@"cheats" isDirectory:YES];

    LCMHMHRiseConversionReport *report = [LCMHMHRiseConversionReport new];
    NSDirectoryEnumerator<NSURL *> *en = [fm enumeratorAtURL:extractedSourceDir
                                  includingPropertiesForKeys:@[NSURLIsRegularFileKey]
                                                     options:NSDirectoryEnumerationSkipsHiddenFiles
                                                errorHandler:nil];
    NSString *srcRoot = LCMHCanonicalExistingPath(extractedSourceDir);
    NSString *srcPrefix = [srcRoot hasSuffix:@"/"] ? srcRoot : [srcRoot stringByAppendingString:@"/"];

    NSUInteger streamingTexCount = 0;
    NSUInteger modernTexCount = 0;

    for (NSURL *fileURL in en) {
        @autoreleasepool {
            NSNumber *isReg = nil;
            [fileURL getResourceValue:&isReg forKey:NSURLIsRegularFileKey error:nil];
            if (!isReg.boolValue) continue;

            NSString *full = LCMHCanonicalExistingPath(fileURL);
            if (![full hasPrefix:srcPrefix]) continue;
            NSString *rel = LCMHNormalizeSafeRelativePath([full substringFromIndex:srcPrefix.length]);
            if (!rel) continue;

            // 1. Flag Windows REFramework / Lua / DLL files honestly
            if (LCMHIsIncompatibleWindowsScriptPath(rel)) {
                report.skippedIncompatibleScripts++;
                continue;
            }

            // 2. Check for natives/STM/... or natives/NSW/... or natives/NSW2/...
            BOOL wasSTM = NO;
            NSString *mappedRel = LCMHExtractNativesRelativePathForTarget(rel, targetPlatform, &wasSTM);
            if (mappedRel.length > 0) {
                if (LCMHShouldSkipJunkAssetInNatives(mappedRel)) {
                    continue;
                }
                NSURL *dest = [pakRootDir URLByAppendingPathComponent:mappedRel];
                [fm createDirectoryAtURL:dest.URLByDeletingLastPathComponent
             withIntermediateDirectories:YES
                              attributes:nil
                                   error:nil];

                if (!isNSW2 && LCMHIsTex28Path(mappedRel)) {
                    if (wasSTM && LCMHIsStreamingTexPath(mappedRel)) {
                        // Streaming textures lack full headers on their own; copy through and record advisory note
                        streamingTexCount++;
                    }
                    NSData *raw = [NSData dataWithContentsOfURL:fileURL];
                    if (raw.length >= 40 && memcmp(raw.bytes, "TEX\0", 4) == 0) {
                        BOOL alreadySwiz = NO;
                        NSError *convErr = nil;
                        NSData *converted = LCMHConvertPCTex28ToSwitch(raw, &alreadySwiz, &convErr);
                        if (converted) {
                            [converted writeToURL:dest atomically:YES];
                            if (alreadySwiz) {
                                report.alreadySwitchTextures++;
                            } else {
                                report.convertedTextures++;
                            }
                        } else {
                            // Keep original bytes as fallback and warn user
                            [raw writeToURL:dest atomically:YES];
                            report.failedTextures++;
                            if (report.warnings.count < 10) {
                                [report.warnings addObject:[NSString stringWithFormat:@"纹理转换跳过 (%@): %@",
                                                            fileURL.lastPathComponent,
                                                            convErr.localizedDescription ?: @"未知格式"]];
                            }
                        }
                    } else {
                        [fm copyItemAtURL:fileURL toURL:dest error:nil];
                        report.copiedAssets++;
                    }
                } else {
                    if (isNSW2 && LCMHIsModernRETexPath(mappedRel)) {
                        modernTexCount++;
                    }
                    [fm removeItemAtURL:dest error:nil];
                    [fm copyItemAtURL:fileURL toURL:dest error:nil];
                    report.copiedAssets++;
                }
                continue;
            }

            // 3. Direct .pak file
            if ([rel.pathExtension.lowercaseString isEqualToString:@"pak"]) {
                LCMHKPKAInfo info = LCMHInspectKPKAPakAtURL(fileURL);
                if (info.valid) {
                    [fm createDirectoryAtURL:directPaksDir withIntermediateDirectories:YES attributes:nil error:nil];
                    NSURL *dest = [directPaksDir URLByAppendingPathComponent:fileURL.lastPathComponent];
                    [fm removeItemAtURL:dest error:nil];
                    [fm copyItemAtURL:fileURL toURL:dest error:nil];
                    report.directPakFiles++;
                } else {
                    [report.warnings addObject:[NSString stringWithFormat:@"已忽略无效 PAK 文件：%@", fileURL.lastPathComponent]];
                }
                continue;
            }

            // 4. Switch Atmosphere Cheat .txt
            if (LCMHLooksLikeAtmosphereCheatFile(fileURL)) {
                [fm createDirectoryAtURL:cheatsDir withIntermediateDirectories:YES attributes:nil error:nil];
                NSURL *dest = [cheatsDir URLByAppendingPathComponent:fileURL.lastPathComponent];
                [fm removeItemAtURL:dest error:nil];
                [fm copyItemAtURL:fileURL toURL:dest error:nil];
                report.cheatFiles++;
                continue;
            }
        }
    }

    if (streamingTexCount > 0) {
        [report.warnings addObject:[NSString stringWithFormat:@"检测到 %lu 个 streaming 流式纹理文件，若游戏内出现贴图模糊，建议寻找带完整 .tex.28 的版本。", (unsigned long)streamingTexCount]];
    }
    if (report.skippedIncompatibleScripts > 0) {
        [report.warnings addObject:[NSString stringWithFormat:@"已自动忽略 %lu 个 PC 专属 REFramework/Lua/DLL 脚本文件（Switch/nxnative 仅支持模型/贴图/动作/参数资产与金手指，无法运行 Windows x64 DLL/Lua）。", (unsigned long)report.skippedIncompatibleScripts]];
    }
    if (report.directPakFiles > 0 && report.convertedTextures == 0 && report.copiedAssets == 0) {
        [report.warnings addObject:isNSW2
            ? @"检测到直接打包的 .pak 文件：若该 .pak 原本是 PC 版（含 natives/STM 哈希），Switch 2 引擎将无法命中 natives/NSW2 路径；请优先下载 Fluffy 松散文件版让本工具自动重映射。"
            : @"检测到直接打包的 .pak 文件：若该 .pak 原本是 PC 版（含 natives/STM 哈希），Switch 版引擎将无法命中路径；请优先在 N 网下载 Fluffy 松散文件版（natives/STM/...）让本工具自动转换。"];
    }

    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (isNSW2 && report.copiedAssets > 0) {
        [parts addObject:[NSString stringWithFormat:@"PC->NSW2 映射 %lu 个资产%@",
                          (unsigned long)report.copiedAssets,
                          modernTexCount > 0 ? [NSString stringWithFormat:@"（含 %lu 张贴图）", (unsigned long)modernTexCount] : @""]];
    } else {
        if (report.convertedTextures > 0) {
            [parts addObject:[NSString stringWithFormat:@"PC->Switch 纹理转换 %lu 个", (unsigned long)report.convertedTextures]];
        }
        if (report.alreadySwitchTextures > 0) {
            [parts addObject:[NSString stringWithFormat:@"Switch 原生纹理 %lu 个", (unsigned long)report.alreadySwitchTextures]];
        }
        if (report.copiedAssets > 0) {
            [parts addObject:[NSString stringWithFormat:@"资产文件 %lu 个", (unsigned long)report.copiedAssets]];
        }
    }
    if (report.directPakFiles > 0) {
        [parts addObject:[NSString stringWithFormat:@"独立 PAK %lu 个", (unsigned long)report.directPakFiles]];
    }
    if (report.cheatFiles > 0) {
        [parts addObject:[NSString stringWithFormat:@"金手指 %lu 个", (unsigned long)report.cheatFiles]];
    }
    if (report.skippedIncompatibleScripts > 0) {
        [parts addObject:[NSString stringWithFormat:@"跳过 PC 脚本 %lu 个", (unsigned long)report.skippedIncompatibleScripts]];
    }

    if (parts.count == 0) {
        if (error) {
            NSString *errMsg = isNSW2
                ? @"压缩包中未检测到可用的 RE Engine Mod 文件（natives/STM、natives/NSW2、.pak 或金手指 .txt）。如果这是纯 REFramework/Lua 脚本 Mod，Switch 2/nxnative 暂无法运行。"
                : @"压缩包中未检测到可用的 MHRise Mod 文件（natives/STM、natives/NSW、.pak 或金手指 .txt）。如果这是纯 REFramework/Lua 脚本 Mod，Switch/nxnative 暂无法运行。";
            *error = LCMHREMakeError(30, errMsg);
        }
        return nil;
    }

    report.summaryText = [parts componentsJoinedByString:@" · "];
    return report;
}

NSInteger LCMHDetectSuggestedMHRisePatchIndex(NSURL *gameDocumentsURL,
                                              NSSet<NSString *> * _Nullable managedPakNames) {
    return LCMHDetectSuggestedREEnginePatchIndex(gameDocumentsURL, managedPakNames, 1);
}

NSInteger LCMHDetectSuggestedREEnginePatchIndex(NSURL *gameDocumentsURL,
                                                NSSet<NSString *> * _Nullable managedPakNames,
                                                NSInteger minBasePatchIndex) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSRegularExpression *rx = [NSRegularExpression regularExpressionWithPattern:@"^re_chunk_000\\.pak\\.patch_(\\d{3})\\.pak$"
                                                                        options:NSRegularExpressionCaseInsensitive
                                                                          error:nil];
    NSInteger maxExisting = MAX((NSInteger)1, minBasePatchIndex);

    NSArray<NSURL *> *scanDirs = @[
        gameDocumentsURL,
        [gameDocumentsURL URLByAppendingPathComponent:@"romfs"],
        [gameDocumentsURL URLByAppendingPathComponent:@"mods"],
        [gameDocumentsURL URLByAppendingPathComponent:@"mods/romfs"],
        [gameDocumentsURL URLByAppendingPathComponent:@"data"],
    ];

    for (NSURL *dir in scanDirs) {
        NSArray<NSURL *> *items = [fm contentsOfDirectoryAtURL:dir includingPropertiesForKeys:nil options:0 error:nil];
        for (NSURL *u in items) {
            NSString *name = u.lastPathComponent;
            if ([managedPakNames containsObject:name]) continue;
            NSTextCheckingResult *m = [rx firstMatchInString:name options:0 range:NSMakeRange(0, name.length)];
            if (m && m.numberOfRanges > 1) {
                NSInteger idx = [[name substringWithRange:[m rangeAtIndex:1]] integerValue];
                if (idx > maxExisting && idx < 900) {
                    maxExisting = idx;
                }
            }
        }
    }
    return maxExisting + 1;
}
