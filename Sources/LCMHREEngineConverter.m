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

#pragma mark - DirectStorage GDeflate v1 Decompressor (32-Way Parallel DEFLATE64)

static uint32_t LCMHGDeflateReverseBits(uint32_t code, uint32_t bitLen) {
    uint32_t rev = 0;
    for (uint32_t i = 0; i < bitLen; i++) {
        rev = (rev << 1) | (code & 1U);
        code >>= 1;
    }
    return rev;
}

static BOOL LCMHGDeflateBuildLUT(const uint8_t *lengths,
                                 uint32_t numSyms,
                                 uint32_t maxBits,
                                 uint32_t *lut,
                                 uint32_t lutSize) {
    if (maxBits == 0 || maxBits > 15 || (1U << maxBits) != lutSize) return NO;
    memset(lut, 0, (size_t)lutSize * sizeof(uint32_t));

    uint32_t counts[16] = {0};
    for (uint32_t i = 0; i < numSyms; i++) {
        uint8_t l = lengths[i];
        if (l > maxBits) return NO;
        if (l > 0) counts[l]++;
    }

    uint32_t nextCode[16] = {0};
    uint32_t code = 0;
    for (uint32_t b = 1; b <= maxBits; b++) {
        code = (code + counts[b - 1]) << 1;
        nextCode[b] = code;
    }

    for (uint32_t sym = 0; sym < numSyms; sym++) {
        uint8_t l = lengths[sym];
        if (l == 0) continue;
        uint32_t c = nextCode[l]++;
        uint32_t rev = LCMHGDeflateReverseBits(c, l);
        uint32_t entry = (sym << 5) | (uint32_t)l;
        uint32_t step = 1U << l;
        for (uint32_t idx = rev; idx < lutSize; idx += step) {
            lut[idx] = entry;
        }
    }
    return YES;
}

static inline uint32_t LCMHGDeflateReadWordSafe(const uint8_t *buf, size_t len, size_t off) {
    if (off + 4U <= len) return rd32(buf + off);
    uint32_t v = 0;
    for (size_t i = 0; i < 4U && off + i < len; i++) {
        v |= ((uint32_t)buf[off + i]) << (i * 8U);
    }
    return v;
}

static BOOL LCMHGDeflateDecompressTile(const uint8_t *tileIn,
                                       size_t tileInLen,
                                       uint8_t *outBuf,
                                       size_t outSize,
                                       uint32_t *litLutBuf,
                                       uint32_t *distLutBuf) {
    static const uint8_t kHclenOrder[19] = {
        16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15
    };
    static const uint32_t kBaseDist[32] = {
        1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193,
        257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577, 32769, 49153
    };
    static const uint8_t kExtraDist[32] = {
        0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
        7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13, 14, 14
    };
    static const uint32_t kBaseLen[31] = {
        0, 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27,
        31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 3, 0
    };
    static const uint8_t kExtraLen[31] = {
        0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2,
        2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 16, 0
    };
    static const uint32_t kRepBase[4] = {1, 3, 3, 11};
    static const uint8_t kRepExtra[4] = {0, 2, 3, 7};

    if (!tileIn || tileInLen < 128U || !outBuf || outSize == 0) return NO;

    uint64_t bbuf[32];
    uint32_t bcnt[32];
    for (uint32_t t = 0; t < 32; t++) {
        bbuf[t] = (uint64_t)LCMHGDeflateReadWordSafe(tileIn, tileInLen, (size_t)t * 4U);
        bcnt[t] = 32U;
    }
    size_t basePos = 128U;

#define GD_EAT_LANE0(nBits) do { \
    uint32_t _nb = (uint32_t)(nBits); \
    bbuf[0] >>= _nb; \
    bcnt[0] -= _nb; \
    if (bcnt[0] < 32U) { \
        bbuf[0] |= ((uint64_t)LCMHGDeflateReadWordSafe(tileIn, tileInLen, basePos)) << bcnt[0]; \
        bcnt[0] += 32U; \
        basePos += 4U; \
    } \
} while (0)

#define GD_EAT_ALL(nArr, predArr) do { \
    for (uint32_t _t = 0; _t < 32U; _t++) { \
        if (predArr[_t]) { \
            uint32_t _nb = nArr[_t]; \
            bbuf[_t] >>= _nb; \
            bcnt[_t] -= _nb; \
            if (bcnt[_t] < 32U) { \
                bbuf[_t] |= ((uint64_t)LCMHGDeflateReadWordSafe(tileIn, tileInLen, basePos)) << bcnt[_t]; \
                bcnt[_t] += 32U; \
                basePos += 4U; \
            } \
        } \
    } \
} while (0)

    size_t dst = 0;
    BOOL done = NO;
    uint32_t clLut[128];

    while (!done) {
        uint32_t hdr = (uint32_t)bbuf[0];
        done = (hdr & 1U) != 0;
        uint32_t btype = (hdr >> 1) & 3U;
        GD_EAT_LANE0(3U);

        if (btype == 0U) {
            uint32_t blkSize = (uint32_t)(bbuf[0] & 0xFFFFU);
            GD_EAT_LANE0(16U);
            if (dst + (size_t)blkSize > outSize) return NO;
            uint32_t n8[32];
            uint8_t allPred[32];
            for (uint32_t t = 0; t < 32U; t++) { n8[t] = 8U; allPred[t] = 1; }

            uint32_t fullRounds = blkSize / 32U;
            for (uint32_t r = 0; r < fullRounds; r++) {
                for (uint32_t t = 0; t < 32U; t++) {
                    outBuf[dst + t] = (uint8_t)(bbuf[t] & 0xFFU);
                }
                GD_EAT_ALL(n8, allPred);
                dst += 32U;
            }
            uint32_t rem = blkSize % 32U;
            if (rem > 0U) {
                uint8_t remPred[32] = {0};
                for (uint32_t t = 0; t < rem; t++) {
                    outBuf[dst + t] = (uint8_t)(bbuf[t] & 0xFFU);
                    remPred[t] = 1;
                }
                GD_EAT_ALL(n8, remPred);
                dst += rem;
            }
        } else if (btype == 1U || btype == 2U) {
            uint32_t litMask = 0;
            uint32_t distMask = 0;
            if (btype == 2U) {
                uint32_t hlit = ((hdr >> 3) & 31U) + 257U;
                uint32_t hdist = ((hdr >> 8) & 31U) + 1U;
                uint32_t hclen = ((hdr >> 13) & 15U) + 4U;
                if (hlit > 288U || hdist > 32U || hclen > 19U) return NO;
                GD_EAT_LANE0(14U);

                uint8_t clLens[19] = {0};
                uint32_t n3[32];
                uint8_t clPred[32] = {0};
                for (uint32_t t = 0; t < 32U; t++) n3[t] = 3U;
                for (uint32_t t = 0; t < hclen; t++) {
                    clLens[kHclenOrder[t]] = (uint8_t)(bbuf[t] & 7U);
                    clPred[t] = 1;
                }
                GD_EAT_ALL(n3, clPred);

                if (!LCMHGDeflateBuildLUT(clLens, 19U, 7U, clLut, 128U)) return NO;

                uint32_t totalCodes = hlit + hdist;
                uint8_t codeLens[384];
                memset(codeLens, 0, sizeof(codeLens));
                uint32_t baseOff = 0;
                uint8_t lastLen = 0;

                while (baseOff < totalCodes) {
                    uint32_t syms[32], ns[32], eatN[32];
                    uint8_t laneCL[32];
                    for (uint32_t t = 0; t < 32U; t++) {
                        uint32_t bits = (uint32_t)(bbuf[t] & 0x3FFFU);
                        uint32_t entry = clLut[bits & 0x7FU];
                        uint32_t sym = entry >> 5;
                        uint32_t bl = entry & 31U;
                        if (bl == 0 || sym > 18U) return NO;
                        uint32_t idx = (sym <= 15U) ? 0U : (sym - 15U);
                        uint32_t xl = kRepExtra[idx];
                        uint32_t n = kRepBase[idx] + ((bits >> bl) & ((1U << xl) - 1U));
                        syms[t] = sym;
                        ns[t] = n;
                        eatN[t] = bl + xl;
                        laneCL[t] = (sym <= 15U) ? (uint8_t)sym : 0;
                    }
                    uint8_t curPrev = lastLen;
                    for (uint32_t t = 0; t < 32U; t++) {
                        if (syms[t] == 16U) {
                            laneCL[t] = curPrev;
                        } else {
                            curPrev = laneCL[t];
                        }
                    }
                    lastLen = laneCL[31];

                    uint8_t pred[32] = {0};
                    uint32_t acc = baseOff;
                    for (uint32_t t = 0; t < 32U; t++) {
                        if (acc < totalCodes) {
                            pred[t] = 1;
                            uint8_t clv = laneCL[t];
                            if (clv > 0) {
                                uint32_t end = acc + ns[t];
                                if (end > totalCodes) end = totalCodes;
                                for (uint32_t k = acc; k < end; k++) {
                                    codeLens[k] = clv;
                                }
                            }
                        }
                        acc += ns[t];
                    }
                    GD_EAT_ALL(eatN, pred);
                    baseOff = acc;
                }

                uint32_t maxLit = 1U;
                for (uint32_t i = 0; i < hlit; i++) {
                    if (codeLens[i] > maxLit) maxLit = codeLens[i];
                }
                uint32_t maxDist = 1U;
                for (uint32_t i = 0; i < hdist; i++) {
                    if (codeLens[hlit + i] > maxDist) maxDist = codeLens[hlit + i];
                }
                if (maxLit > 15U || maxDist > 15U) return NO;
                if (!LCMHGDeflateBuildLUT(codeLens, hlit, maxLit, litLutBuf, 1U << maxLit)) return NO;
                if (!LCMHGDeflateBuildLUT(codeLens + hlit, hdist, maxDist, distLutBuf, 1U << maxDist)) return NO;
                litMask = (1U << maxLit) - 1U;
                distMask = (1U << maxDist) - 1U;
            } else {
                uint8_t fixLit[288];
                for (uint32_t i = 0; i < 144U; i++) fixLit[i] = 8;
                for (uint32_t i = 144U; i < 256U; i++) fixLit[i] = 9;
                for (uint32_t i = 256U; i < 280U; i++) fixLit[i] = 7;
                for (uint32_t i = 280U; i < 288U; i++) fixLit[i] = 8;
                uint8_t fixDist[32];
                memset(fixDist, 5, sizeof(fixDist));
                if (!LCMHGDeflateBuildLUT(fixLit, 288U, 9U, litLutBuf, 512U)) return NO;
                if (!LCMHGDeflateBuildLUT(fixDist, 32U, 5U, distLutBuf, 32U)) return NO;
                litMask = 511U;
                distMask = 31U;
            }

            // Initial round
            uint32_t sym[32], eatN[32], val[32], length[32], offset[32], byteVal[32];
            uint8_t oob[32], iscopy[32], eatPred[32];
            uint32_t eob = 0;
            for (uint32_t t = 0; t < 32U; t++) {
                uint64_t bits = bbuf[t];
                uint32_t entry = litLutBuf[bits & litMask];
                uint32_t s = entry >> 5;
                uint32_t bl = entry & 31U;
                if (bl == 0 || s > 286U) return NO;
                sym[t] = s;
                if (s == 256U) eob |= (1U << t);
                if (s >= 256U) {
                    uint32_t idx = s - 256U;
                    uint32_t xl = kExtraLen[idx];
                    val[t] = kBaseLen[idx] + (uint32_t)((bits >> bl) & ((1ULL << xl) - 1ULL));
                    eatN[t] = bl + xl;
                } else {
                    val[t] = 1U;
                    eatN[t] = bl;
                }
            }
            uint32_t acc = 0;
            for (uint32_t t = 0; t < 32U; t++) {
                uint32_t lt = (t == 0U) ? 0U : ((1U << t) - 1U);
                oob[t] = ((eob & lt) != 0U) ? 1 : 0;
                eatPred[t] = oob[t] ? 0 : 1;
                length[t] = oob[t] ? 0U : val[t];
                offset[t] = acc;
                acc += length[t];
                iscopy[t] = (sym[t] > 256U) ? 1 : 0;
                byteVal[t] = sym[t];
            }
            GD_EAT_ALL(eatN, eatPred);

            while (eob == 0U) {
                eob = 0U;
                for (uint32_t t = 0; t < 32U; t++) {
                    uint64_t bits = bbuf[t];
                    if (iscopy[t]) {
                        uint32_t entry = distLutBuf[bits & distMask];
                        uint32_t s = entry >> 5;
                        uint32_t bl = entry & 31U;
                        if (bl == 0 || s >= 32U) return NO;
                        uint32_t xl = kExtraDist[s];
                        sym[t] = s;
                        val[t] = kBaseDist[s] + (uint32_t)((bits >> bl) & ((1ULL << xl) - 1ULL));
                        eatN[t] = bl + xl;
                    } else {
                        uint32_t entry = litLutBuf[bits & litMask];
                        uint32_t s = entry >> 5;
                        uint32_t bl = entry & 31U;
                        if (bl == 0 || s > 286U) return NO;
                        sym[t] = s;
                        if (s == 256U) eob |= (1U << t);
                        if (s >= 256U) {
                            uint32_t idx = s - 256U;
                            uint32_t xl = kExtraLen[idx];
                            val[t] = kBaseLen[idx] + (uint32_t)((bits >> bl) & ((1ULL << xl) - 1ULL));
                            eatN[t] = bl + xl;
                        } else {
                            val[t] = 1U;
                            eatN[t] = bl;
                        }
                    }
                }
                for (uint32_t t = 0; t < 32U; t++) {
                    uint32_t lt = (t == 0U) ? 0U : ((1U << t) - 1U);
                    oob[t] = ((eob & lt) != 0U) ? 1 : 0;
                    eatPred[t] = (iscopy[t] || !oob[t]) ? 1 : 0;
                }
                GD_EAT_ALL(eatN, eatPred);

                // WriteOutput: literals first, then copies in lane order
                if (dst + (size_t)offset[31] + (size_t)length[31] > outSize) return NO;
                for (uint32_t t = 0; t < 32U; t++) {
                    if (!iscopy[t] && length[t] != 0U) {
                        outBuf[dst + offset[t]] = (uint8_t)byteVal[t];
                    }
                }
                for (uint32_t t = 0; t < 32U; t++) {
                    if (iscopy[t]) {
                        size_t p = dst + (size_t)offset[t];
                        size_t dOff = (size_t)val[t];
                        size_t ln = (size_t)length[t];
                        if (dOff == 0 || dOff > p || p + ln > outSize) return NO;
                        size_t srcP = p - dOff;
                        if (dOff >= ln) {
                            memcpy(outBuf + p, outBuf + srcP, ln);
                        } else {
                            for (size_t i = 0; i < ln; i++) {
                                outBuf[p + i] = outBuf[srcP + i];
                            }
                        }
                    }
                }
                dst += (size_t)offset[31] + (size_t)length[31];

                acc = 0U;
                for (uint32_t t = 0; t < 32U; t++) {
                    uint32_t ln = (iscopy[t] || oob[t]) ? 0U : val[t];
                    length[t] = ln;
                    offset[t] = acc;
                    acc += ln;
                    iscopy[t] = (sym[t] > 256U) ? 1 : 0;
                    byteVal[t] = sym[t];
                }
            }

            // Final flush round
            uint32_t dist[32] = {0};
            for (uint32_t t = 0; t < 32U; t++) {
                iscopy[t] = (iscopy[t] && !oob[t]) ? 1 : 0;
                if (iscopy[t]) {
                    uint64_t bits = bbuf[t];
                    uint32_t entry = distLutBuf[bits & distMask];
                    uint32_t s = entry >> 5;
                    uint32_t bl = entry & 31U;
                    if (bl == 0 || s >= 32U) return NO;
                    uint32_t xl = kExtraDist[s];
                    dist[t] = kBaseDist[s] + (uint32_t)((bits >> bl) & ((1ULL << xl) - 1ULL));
                    eatN[t] = bl + xl;
                } else {
                    eatN[t] = 0U;
                }
            }
            GD_EAT_ALL(eatN, iscopy);

            if (dst + (size_t)offset[31] + (size_t)length[31] > outSize) return NO;
            for (uint32_t t = 0; t < 32U; t++) {
                if (!iscopy[t] && length[t] != 0U) {
                    outBuf[dst + offset[t]] = (uint8_t)byteVal[t];
                }
            }
            for (uint32_t t = 0; t < 32U; t++) {
                if (iscopy[t]) {
                    size_t p = dst + (size_t)offset[t];
                    size_t dOff = (size_t)dist[t];
                    size_t ln = (size_t)length[t];
                    if (dOff == 0 || dOff > p || p + ln > outSize) return NO;
                    size_t srcP = p - dOff;
                    if (dOff >= ln) {
                        memcpy(outBuf + p, outBuf + srcP, ln);
                    } else {
                        for (size_t i = 0; i < ln; i++) {
                            outBuf[p + i] = outBuf[srcP + i];
                        }
                    }
                }
            }
            dst += (size_t)offset[31] + (size_t)length[31];
        } else {
            return NO;
        }
    }

#undef GD_EAT_LANE0
#undef GD_EAT_ALL
    return (dst == outSize);
}

NSData * _Nullable LCMHDecompressGDeflateStream(NSData *compressedData, NSError **error) {
    if (!compressedData || compressedData.length < 12) {
        if (error) *error = LCMHREMakeError(40, @"GDeflate 数据长度不足");
        return nil;
    }
    const uint8_t *src = (const uint8_t *)compressedData.bytes;
    size_t srcLen = compressedData.length;

    uint8_t codecId = src[0];
    uint8_t magic = src[1];
    uint16_t numTiles = rd16(src + 2);
    uint32_t flags = rd32(src + 4);
    uint32_t tileSizeIdx = flags & 3U;
    uint32_t lastTileSize = (flags >> 2) & 0x3FFFFU;

    if (codecId != 0x04 || magic != (uint8_t)(codecId ^ 0xFFU) || numTiles == 0 || tileSizeIdx != 1U) {
        if (error) *error = LCMHREMakeError(41, @"无效的 GDeflate TileStream 头");
        return nil;
    }
    size_t tileTableEnd = 8U + (size_t)numTiles * 4U;
    if (tileTableEnd > srcLen) {
        if (error) *error = LCMHREMakeError(42, @"GDeflate tile 偏移表越界");
        return nil;
    }

    const size_t kTileSize = 65536U;
    if (lastTileSize > kTileSize) {
        if (error) *error = LCMHREMakeError(43, @"GDeflate lastTileSize 非法");
        return nil;
    }
    size_t totalOut = (size_t)numTiles * kTileSize - (lastTileSize == 0U ? 0U : (kTileSize - (size_t)lastTileSize));
    if (totalOut == 0 || totalOut > 256U * 1024U * 1024U) {
        if (error) *error = LCMHREMakeError(44, @"GDeflate 解压目标尺寸超出安全限制");
        return nil;
    }

    NSMutableData *outData = [NSMutableData dataWithLength:totalOut];
    if (!outData) {
        if (error) *error = LCMHREMakeError(45, @"GDeflate 输出内存分配失败");
        return nil;
    }
    uint8_t *outBytes = (uint8_t *)outData.mutableBytes;

    // Reusable 15-bit Huffman LUT buffers (32768 * 4 * 2 = 256 KB)
    uint32_t *litLut = (uint32_t *)malloc(32768U * sizeof(uint32_t));
    uint32_t *distLut = (uint32_t *)malloc(32768U * sizeof(uint32_t));
    if (!litLut || !distLut) {
        free(litLut);
        free(distLut);
        if (error) *error = LCMHREMakeError(46, @"GDeflate Huffman 缓冲区分配失败");
        return nil;
    }

    BOOL ok = YES;
    uint32_t lastTileCompSize = rd32(src + 8);
    for (uint32_t i = 0; i < numTiles; i++) {
        size_t tOff = (i == 0U) ? 0U : (size_t)rd32(src + 8U + (size_t)i * 4U);
        size_t tLen = 0;
        if (i + 1U < numTiles) {
            size_t nextOff = (size_t)rd32(src + 8U + (size_t)(i + 1U) * 4U);
            if (nextOff < tOff) { ok = NO; break; }
            tLen = nextOff - tOff;
        } else {
            tLen = (size_t)lastTileCompSize;
        }
        if (tileTableEnd + tOff > srcLen || tLen > srcLen - (tileTableEnd + tOff)) {
            ok = NO;
            break;
        }
        size_t expectedOut = (i + 1U < numTiles || lastTileSize == 0U) ? kTileSize : (size_t)lastTileSize;
        if (!LCMHGDeflateDecompressTile(src + tileTableEnd + tOff,
                                        tLen,
                                        outBytes + (size_t)i * kTileSize,
                                        expectedOut,
                                        litLut,
                                        distLut)) {
            ok = NO;
            break;
        }
    }

    free(litLut);
    free(distLut);

    if (!ok) {
        if (error) *error = LCMHREMakeError(47, @"GDeflate tile 解压失败");
        return nil;
    }
    return outData;
}

#pragma mark - Switch 2 (NVN2 / Tegra Ounce) .tex.251111100 Block-Linear Swizzle & Deswizzle

static inline uint32_t LCMHNSW2PickTileH(uint32_t blockRows) {
    uint32_t gobs = (blockRows * 3U) / 16U;
    return gobs >= 16U ? 4U : gobs >= 8U ? 3U : gobs >= 4U ? 2U : gobs >= 2U ? 1U : 0U;
}

static inline uint32_t LCMHNSW2AdjTileH(uint32_t shift, uint32_t blockRows) {
    if (shift == 0U) return 0U;
    uint32_t x = 8U << (shift - 1U);
    if (x >= blockRows) {
        while (shift > 0U) {
            shift--;
            x >>= 1;
            if (x < blockRows) break;
        }
    }
    return shift;
}

static void LCMHNSW2MoveMipLevel(uint32_t mipW,
                                 uint32_t mipH,
                                 LCMHTexFormatInfo fmtInfo,
                                 uint32_t topTileH,
                                 const uint8_t *srcBuf,
                                 uint8_t *dstBuf,
                                 BOOL toLinear,
                                 size_t *paddedBytesOut) {
    // Switch 2 (NVN2) GOB 16-byte packet ordering (from nvn_deswizzle.c):
    //   gob_off(x, y) = (x%64/32)*256 + (y%8/4)*128 + (x%32/16)*64 + (y%4/2)*32 + (y%2)*16 + x%16
    static const uint16_t kox2[4] = {0, 64, 256, 320};
    static const uint16_t koy2[8] = {0, 16, 32, 48, 128, 144, 160, 176};

    uint32_t bx = (mipW + fmtInfo.blockW - 1U) / fmtInfo.blockW;
    uint32_t rows = (mipH + fmtInfo.blockH - 1U) / fmtInfo.blockH;
    uint32_t rowBytes = bx * fmtInfo.blockBytes;
    uint32_t th = LCMHNSW2AdjTileH(topTileH, rows);
    uint32_t bh = 1U << th;
    uint64_t gobsX = (uint64_t)((rowBytes + 63U) >> 6);
    uint64_t blocksY = ((uint64_t)rows + 8ULL * bh - 1ULL) >> (3U + th);
    uint64_t blockSize = 512ULL * bh;
    if (paddedBytesOut) {
        *paddedBytesOut = (size_t)(gobsX * blocksY * blockSize);
    }
    if (!srcBuf || !dstBuf) return;

    uint32_t nfull = rowBytes >> 4;
    uint32_t tail = rowBytes & 15U;
    uint32_t bhMask = 8U * bh - 1U;

    for (uint32_t y = 0; y < rows; y++) {
        uint64_t yb = (uint64_t)(y >> (3U + th)) * gobsX * blockSize
                    + (uint64_t)((y & bhMask) >> 3) * 512ULL
                    + (uint64_t)koy2[y & 7U];
        size_t linRowOff = (size_t)y * (size_t)rowBytes;
        if (toLinear) {
            for (uint32_t j = 0; j < nfull; j++) {
                uint64_t blOff = yb + (uint64_t)(j >> 2) * blockSize + kox2[j & 3U];
                memcpy(dstBuf + linRowOff + ((size_t)j << 4), srcBuf + blOff, 16U);
            }
            if (tail > 0U) {
                uint64_t blOff = yb + (uint64_t)(nfull >> 2) * blockSize + kox2[nfull & 3U];
                memcpy(dstBuf + linRowOff + ((size_t)nfull << 4), srcBuf + blOff, tail);
            }
        } else {
            for (uint32_t j = 0; j < nfull; j++) {
                uint64_t blOff = yb + (uint64_t)(j >> 2) * blockSize + kox2[j & 3U];
                memcpy(dstBuf + blOff, srcBuf + linRowOff + ((size_t)j << 4), 16U);
            }
            if (tail > 0U) {
                uint64_t blOff = yb + (uint64_t)(nfull >> 2) * blockSize + kox2[nfull & 3U];
                memcpy(dstBuf + blOff, srcBuf + linRowOff + ((size_t)nfull << 4), tail);
            }
        }
    }
}

NSData * _Nullable LCMHConvertPCTexNSW2ToSwitch2(NSData *inputData,
                                                 BOOL * _Nullable alreadySwizzledOut,
                                                 NSError **error) {
    if (alreadySwizzledOut) *alreadySwizzledOut = NO;
    if (!inputData || inputData.length < 40) {
        if (error) *error = LCMHREMakeError(50, @"Switch 2 纹理数据过短");
        return nil;
    }

    const uint8_t *src = (const uint8_t *)inputData.bytes;
    size_t srcLen = inputData.length;
    if (memcmp(src, "TEX\0", 4) != 0) {
        if (error) *error = LCMHREMakeError(51, @"无效 TEX 文件头");
        return nil;
    }

    uint32_t version = rd32(src + 4);
    uint16_t width = rd16(src + 8);
    uint16_t height = rd16(src + 10);
    uint16_t depth = rd16(src + 12);
    uint16_t packed = rd16(src + 14);
    uint32_t imageCount = (uint32_t)(packed & 0x0FFFU);
    uint32_t mipCount = (uint32_t)(packed >> 12);
    uint32_t format = rd32(src + 16);
    int32_t swizzleControl = (int32_t)rd32(src + 20);
    uint32_t face = rd32(src + 24);
    uint32_t flags = rd32(src + 28);
    uint32_t marker = rd32(src + 36);

    if (swizzleControl == 3 && marker == 0x000100C9U && (flags & 0x4000U) == 0U) {
        if (alreadySwizzledOut) *alreadySwizzledOut = YES;
        return inputData;
    }

    if (width == 0 || height == 0 || depth != 1 || imageCount != 1 || face != 0 || mipCount == 0 || mipCount > 15) {
        if (error) *error = LCMHREMakeError(52, @"暂不支持非单层 2D / 立方体 / 3D Switch 2 纹理转换");
        return nil;
    }

    LCMHTexFormatInfo fmtInfo = LCMHGetTexFormatInfo(format);
    if (!fmtInfo.supported) {
        if (error) *error = LCMHREMakeError(53, [NSString stringWithFormat:@"不支持的 Switch 2 DXGI 纹理格式 (0x%X)", format]);
        return nil;
    }

    const size_t mipTableOffset = 40U;
    if (mipTableOffset + (size_t)mipCount * 16U > srcLen) {
        if (error) *error = LCMHREMakeError(54, @"PC 纹理 Mip 表越界");
        return nil;
    }

    BOOL isGDeflate = ((flags & 0x4000U) != 0U);
    uint64_t m0Off = rd64(src + mipTableOffset);
    uint64_t packedDataBase = 0;
    if (isGDeflate) {
        if (m0Off > (uint64_t)srcLen || (uint64_t)mipCount * 8ULL > (uint64_t)srcLen - m0Off) {
            if (error) *error = LCMHREMakeError(55, @"PC GDeflate Mip 索引表越界");
            return nil;
        }
        packedDataBase = m0Off + (uint64_t)mipCount * 8ULL;
    }

    // Official Switch 2 PRAGMATA multi-mip textures stop at min(mw, mh) >= 8
    uint32_t keepMips = 0;
    for (uint32_t m = 0; m < mipCount; m++) {
        uint32_t mw = (width >> m) > 0 ? (uint32_t)(width >> m) : 1U;
        uint32_t mh = (height >> m) > 0 ? (uint32_t)(height >> m) : 1U;
        if (m == 0U || MIN(mw, mh) >= 8U) {
            keepMips = m + 1U;
        } else {
            break;
        }
    }
    if (keepMips == 0U) keepMips = 1U;

    uint32_t mip0BlockRows = (height + fmtInfo.blockH - 1U) / fmtInfo.blockH;
    uint32_t topTileH = LCMHNSW2PickTileH(mip0BlockRows);

    size_t outHeaderTotal = 40U + (size_t)keepMips * 16U;
    NSMutableData *outData = [NSMutableData dataWithLength:outHeaderTotal];
    uint8_t *hdr = (uint8_t *)outData.mutableBytes;
    memcpy(hdr, "TEX\0", 4);
    wr32(hdr + 4, version);
    wr16(hdr + 8, width);
    wr16(hdr + 10, height);
    wr16(hdr + 12, depth);
    wr16(hdr + 14, (uint16_t)((keepMips << 12) | (imageCount & 0x0FFFU)));
    wr32(hdr + 16, format);
    wr32(hdr + 20, 3U); // Switch 2 NVN2 swizzleControl = 3
    wr32(hdr + 24, face);
    wr32(hdr + 28, flags & ~0x4001U); // Clear PC GDeflate (0x4000) and streaming partner (0x0001) bits
    wr32(hdr + 32, topTileH);
    wr32(hdr + 36, 0x000100C9U); // Switch 2 PRAGMATA marker

    NSMutableData *payloads = [NSMutableData data];
    uint64_t runningOffset = (uint64_t)outHeaderTotal;

    for (uint32_t m = 0; m < keepMips; m++) {
        @autoreleasepool {
            const uint8_t *pcMip = src + mipTableOffset + (size_t)m * 16U;
            uint64_t pcOff = rd64(pcMip + 0);
            uint32_t pcPitch = rd32(pcMip + 8);
            uint32_t pcUncompSize = rd32(pcMip + 12);

            __attribute__((objc_precise_lifetime)) NSData *decodedMipObj = nil;
            const uint8_t *rawMipBytes = NULL;
            size_t rawMipLen = 0;

            if (isGDeflate) {
                const uint8_t *pkEntry = src + (size_t)m0Off + (size_t)m * 8U;
                uint32_t packedSize = rd32(pkEntry + 0);
                uint32_t packedRelOff = rd32(pkEntry + 4);
                uint64_t absOff = packedDataBase + (uint64_t)packedRelOff;
                if (absOff > (uint64_t)srcLen || (uint64_t)packedSize > (uint64_t)srcLen - absOff) {
                    if (error) *error = LCMHREMakeError(56, @"GDeflate Mip 数据偏移越界");
                    return nil;
                }
                if (packedSize != pcUncompSize) {
                    NSData *compSlice = [NSData dataWithBytesNoCopy:(void *)(src + (size_t)absOff)
                                                             length:(NSUInteger)packedSize
                                                       freeWhenDone:NO];
                    NSError *gdErr = nil;
                    decodedMipObj = LCMHDecompressGDeflateStream(compSlice, &gdErr);
                    if (!decodedMipObj) {
                        if (error) *error = gdErr ?: LCMHREMakeError(57, @"GDeflate Mip 解压失败");
                        return nil;
                    }
                    rawMipBytes = (const uint8_t *)decodedMipObj.bytes;
                    rawMipLen = decodedMipObj.length;
                } else {
                    rawMipBytes = src + (size_t)absOff;
                    rawMipLen = (size_t)packedSize;
                }
            } else {
                if (pcOff > (uint64_t)srcLen) {
                    if (error) *error = LCMHREMakeError(58, @"PC 线性 Mip 偏移越界");
                    return nil;
                }
                rawMipBytes = src + (size_t)pcOff;
                rawMipLen = MIN((size_t)pcUncompSize, srcLen - (size_t)pcOff);
            }

            uint32_t mw = (width >> m) > 0 ? (uint32_t)(width >> m) : 1U;
            uint32_t mh = (height >> m) > 0 ? (uint32_t)(height >> m) : 1U;
            uint32_t bx = (mw + fmtInfo.blockW - 1U) / fmtInfo.blockW;
            uint32_t rows = (mh + fmtInfo.blockH - 1U) / fmtInfo.blockH;
            uint32_t tightRow = bx * fmtInfo.blockBytes;
            size_t tightTotal = (size_t)tightRow * (size_t)rows;

            uint8_t *tightLinear = (uint8_t *)calloc(1, MAX((size_t)1, tightTotal));
            if (!tightLinear) {
                if (error) *error = LCMHREMakeError(59, @"内存不足");
                return nil;
            }
            uint32_t srcStride = (pcPitch >= tightRow) ? pcPitch : tightRow;
            for (uint32_t y = 0; y < rows; y++) {
                size_t sOff = (size_t)y * (size_t)srcStride;
                if (sOff >= rawMipLen) break;
                size_t copyLen = MIN((size_t)tightRow, rawMipLen - sOff);
                memcpy(tightLinear + (size_t)y * (size_t)tightRow, rawMipBytes + sOff, copyLen);
            }

            size_t paddedBytes = 0;
            LCMHNSW2MoveMipLevel(mw, mh, fmtInfo, topTileH, NULL, NULL, NO, &paddedBytes);
            uint8_t *swizBuf = (uint8_t *)calloc(1, MAX((size_t)512, paddedBytes));
            if (!swizBuf) {
                free(tightLinear);
                if (error) *error = LCMHREMakeError(60, @"内存不足");
                return nil;
            }
            LCMHNSW2MoveMipLevel(mw, mh, fmtInfo, topTileH, tightLinear, swizBuf, NO, &paddedBytes);
            free(tightLinear);

            // Trim trailing zero bytes matching official Switch 2 PRAGMATA TEX files (keep >= 1 byte)
            size_t usedBytes = paddedBytes;
            while (usedBytes > 1U && swizBuf[usedBytes - 1U] == 0) {
                usedBytes--;
            }

            uint8_t *dstMip = (uint8_t *)outData.mutableBytes + 40U + (size_t)m * 16U;
            wr64(dstMip + 0, runningOffset);
            wr32(dstMip + 8, (uint32_t)usedBytes);
            wr32(dstMip + 12, (uint32_t)paddedBytes);

            [payloads appendBytes:swizBuf length:usedBytes];
            free(swizBuf);
            runningOffset += (uint64_t)usedBytes;
        }
    }

    [outData appendData:payloads];
    return outData;
}

NSData * _Nullable LCMHDeswizzleSwitch2Tex(NSData *switch2TexData, NSError **error) {
    if (!switch2TexData || switch2TexData.length < 40) {
        if (error) *error = LCMHREMakeError(61, @"Switch 2 纹理数据过短");
        return nil;
    }
    const uint8_t *src = (const uint8_t *)switch2TexData.bytes;
    size_t srcLen = switch2TexData.length;
    if (memcmp(src, "TEX\0", 4) != 0) {
        if (error) *error = LCMHREMakeError(62, @"无效 TEX 文件头");
        return nil;
    }
    uint16_t width = rd16(src + 8);
    uint16_t height = rd16(src + 10);
    uint16_t depth = rd16(src + 12);
    uint16_t packed = rd16(src + 14);
    uint32_t imageCount = (uint32_t)(packed & 0x0FFFU);
    uint32_t mipCount = (uint32_t)(packed >> 12);
    uint32_t format = rd32(src + 16);
    int32_t swiz = (int32_t)rd32(src + 20);
    uint32_t topTileH = rd32(src + 32);

    if (swiz != 3 || depth != 1 || imageCount != 1 || mipCount == 0 || mipCount > 15) {
        if (error) *error = LCMHREMakeError(63, @"非 Switch 2 NVN2 纹理");
        return nil;
    }
    LCMHTexFormatInfo fmtInfo = LCMHGetTexFormatInfo(format);
    if (!fmtInfo.supported || 40U + (size_t)mipCount * 16U > srcLen) {
        if (error) *error = LCMHREMakeError(64, @"Switch 2 纹理格式或 Mip 表非法");
        return nil;
    }

    size_t headerTotal = 40U + (size_t)mipCount * 16U;
    NSMutableData *outData = [NSMutableData dataWithLength:headerTotal];
    uint8_t *hdr = (uint8_t *)outData.mutableBytes;
    memcpy(hdr, src, 40U);
    wr32(hdr + 20, (uint32_t)-1);
    wr32(hdr + 32, 0U);
    wr32(hdr + 36, 0U);

    NSMutableData *payloads = [NSMutableData data];
    uint64_t runningOffset = (uint64_t)headerTotal;

    for (uint32_t m = 0; m < mipCount; m++) {
        const uint8_t *swMip = src + 40U + (size_t)m * 16U;
        uint64_t st = rd64(swMip + 0);
        uint32_t used = rd32(swMip + 8);
        uint32_t padded = rd32(swMip + 12);

        uint32_t mw = (width >> m) > 0 ? (uint32_t)(width >> m) : 1U;
        uint32_t mh = (height >> m) > 0 ? (uint32_t)(height >> m) : 1U;
        uint32_t bx = (mw + fmtInfo.blockW - 1U) / fmtInfo.blockW;
        uint32_t rows = (mh + fmtInfo.blockH - 1U) / fmtInfo.blockH;
        uint32_t tightRow = bx * fmtInfo.blockBytes;
        size_t tightTotal = (size_t)tightRow * (size_t)rows;

        size_t calcPad = 0;
        LCMHNSW2MoveMipLevel(mw, mh, fmtInfo, topTileH, NULL, NULL, YES, &calcPad);
        size_t expandSize = MAX((size_t)padded, calcPad);
        uint8_t *expanded = (uint8_t *)calloc(1, MAX((size_t)512, expandSize));
        uint8_t *lin = (uint8_t *)calloc(1, MAX((size_t)1, tightTotal));
        if (!expanded || !lin) {
            free(expanded);
            free(lin);
            if (error) *error = LCMHREMakeError(65, @"内存不足");
            return nil;
        }
        if (st < (uint64_t)srcLen && used > 0U) {
            size_t cp = MIN((size_t)used, MIN(srcLen - (size_t)st, expandSize));
            memcpy(expanded, src + (size_t)st, cp);
        }
        LCMHNSW2MoveMipLevel(mw, mh, fmtInfo, topTileH, expanded, lin, YES, NULL);
        free(expanded);

        uint8_t *dstMip = (uint8_t *)outData.mutableBytes + 40U + (size_t)m * 16U;
        wr64(dstMip + 0, runningOffset);
        wr32(dstMip + 8, tightRow);
        wr32(dstMip + 12, (uint32_t)tightTotal);
        [payloads appendBytes:lin length:tightTotal];
        free(lin);
        runningOffset += (uint64_t)tightTotal;
    }

    [outData appendData:payloads];
    return outData;
}

#pragma mark - RE Engine KPKA v4.0 / v4.2 .pak Builder & Inspector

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
    info.isEncrypted = ((info.feature & 0x08U) != 0U);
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
                                      BOOL useV42Format,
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
    header[4] = 4;                 // majorVersion = 4
    header[5] = useV42Format ? 2 : 0; // minorVersion = 2 (PRAGMATA / Switch 2) or 0 (MHRise / Switch 1)
    wr16(header + 6, useV42Format ? 0x0020U : 0x0000U); // feature = 0x20 (chunk header) for v4.2
    wr32(header + 8, totalFiles);
    wr32(header + 12, useV42Format ? 0x0400C760U : 0xDEC0ADDEU);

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

    int64_t currentOffset = 16LL + (int64_t)tableBytes;
    if (useV42Format) {
        // KPKA v4.2 (feature 0x20) carries an 8-byte chunk header (0x80000, 0) immediately after the entry table
        uint8_t chunkHdr[8];
        wr32(chunkHdr + 0, 0x00080000U);
        wr32(chunkHdr + 4, 0x00000000U);
        if (fwrite(chunkHdr, 1, 8, fp) != 8) {
            fclose(fp);
            [fm removeItemAtURL:tmpURL error:nil];
            if (error) *error = LCMHREMakeError(23, @"写入 KPKA v4.2 分块头失败");
            return NO;
        }
        currentOffset += 8LL;
    }

    LCMHKPKAEntryRecord *records = (LCMHKPKAEntryRecord *)calloc(totalFiles, sizeof(LCMHKPKAEntryRecord));
    if (!records) {
        fclose(fp);
        [fm removeItemAtURL:tmpURL error:nil];
        if (error) *error = LCMHREMakeError(24, @"内存不足");
        return NO;
    }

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

BOOL LCMHBuildKPKAPakFromFilesEx(NSDictionary<NSString *, NSData *> *files,
                                 NSURL *outputPakURL,
                                 BOOL useDeflateCompression,
                                 BOOL useV42Format,
                                 NSError **error) {
    NSArray<NSString *> *keys = [files.allKeys sortedArrayUsingSelector:@selector(compare:)];
    return LCMHWriteKPKAWithProvider(keys, ^NSData * _Nullable(NSString *relPath, NSError **err) {
        return files[relPath];
    }, outputPakURL, useDeflateCompression, useV42Format, error);
}

BOOL LCMHBuildKPKAPakFromFiles(NSDictionary<NSString *, NSData *> *files,
                               NSURL *outputPakURL,
                               BOOL useDeflateCompression,
                               NSError **error) {
    return LCMHBuildKPKAPakFromFilesEx(files, outputPakURL, useDeflateCompression, NO, error);
}

BOOL LCMHBuildMergedKPKAPakFromRootsEx(NSArray<NSURL *> *rootDirectories,
                                       NSURL *outputPakURL,
                                       BOOL useDeflateCompression,
                                       BOOL useV42Format,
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
        NSData *raw = [NSData dataWithContentsOfURL:u options:NSDataReadingMappedIfSafe error:err];
        if (!raw) return nil;
        // Seamless migration: if a PRAGMATA / NSW2 mod was staged by an older LCModHub version
        // with unconverted PC .tex files, convert them on the fly while building the KPKA v4.2 patch!
        if (useV42Format && [relPath.lowercaseString containsString:@".tex."] &&
            raw.length >= 40 && memcmp(raw.bytes, "TEX\0", 4) == 0) {
            BOOL alreadySwiz = NO;
            NSData *converted = LCMHConvertPCTexNSW2ToSwitch2(raw, &alreadySwiz, nil);
            if (converted && !alreadySwiz) {
                return converted;
            }
        }
        return raw;
    }, outputPakURL, useDeflateCompression, useV42Format, error);

    if (ok && packedFileCountOut) {
        *packedFileCountOut = canonicalPaths.count;
    }
    return ok;
}

BOOL LCMHBuildMergedKPKAPakFromRoots(NSArray<NSURL *> *rootDirectories,
                                     NSURL *outputPakURL,
                                     BOOL useDeflateCompression,
                                     NSUInteger * _Nullable packedFileCountOut,
                                     NSError **error) {
    return LCMHBuildMergedKPKAPakFromRootsEx(rootDirectories, outputPakURL, useDeflateCompression, NO, packedFileCountOut, error);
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
                } else if (isNSW2 && LCMHIsModernRETexPath(mappedRel)) {
                    NSData *raw = [NSData dataWithContentsOfURL:fileURL];
                    if (raw.length >= 40 && memcmp(raw.bytes, "TEX\0", 4) == 0) {
                        BOOL alreadySwiz = NO;
                        NSError *convErr = nil;
                        NSData *converted = LCMHConvertPCTexNSW2ToSwitch2(raw, &alreadySwiz, &convErr);
                        if (converted) {
                            [converted writeToURL:dest atomically:YES];
                            if (alreadySwiz) {
                                report.alreadySwitchTextures++;
                            } else {
                                report.convertedTextures++;
                            }
                        } else {
                            [raw writeToURL:dest atomically:YES];
                            report.failedTextures++;
                            if (report.warnings.count < 10) {
                                [report.warnings addObject:[NSString stringWithFormat:@"Switch 2 纹理转换跳过 (%@): %@",
                                                            fileURL.lastPathComponent,
                                                            convErr.localizedDescription ?: @"未知格式"]];
                            }
                        }
                    } else {
                        [fm removeItemAtURL:dest error:nil];
                        [fm copyItemAtURL:fileURL toURL:dest error:nil];
                        report.copiedAssets++;
                    }
                } else {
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
    if (isNSW2) {
        if (report.convertedTextures > 0) {
            [parts addObject:[NSString stringWithFormat:@"PC->Switch 2 纹理转换 %lu 个", (unsigned long)report.convertedTextures]];
        }
        if (report.alreadySwitchTextures > 0) {
            [parts addObject:[NSString stringWithFormat:@"Switch 2 原生纹理 %lu 个", (unsigned long)report.alreadySwitchTextures]];
        }
        if (report.copiedAssets > 0) {
            [parts addObject:[NSString stringWithFormat:@"NSW2 资产 %lu 个", (unsigned long)report.copiedAssets]];
        }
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
