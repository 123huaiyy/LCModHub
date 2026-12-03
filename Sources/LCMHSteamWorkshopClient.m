#import "LCMHSteamWorkshopClient.h"
#import "LCMHCommon.h"
#import "LCMHModManager.h"
#import <CommonCrypto/CommonCryptor.h>
#import <Security/Security.h>
#import <TargetConditionals.h>
#import <zlib.h>
#import <lzma.h>
#if defined(LCMH_USE_ZSTD) && LCMH_USE_ZSTD
#import <zstd.h>
#endif
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>

NSErrorDomain const LCMHSteamErrorDomain = @"com.lcmodhub.steam";

static const uint32_t kLCMHSteamProtoMask = 0x80000000U;
static const uint32_t kLCMHSteamEMsgMulti = 1;
static const uint32_t kLCMHSteamEMsgServiceMethodCallFromClient = 151;
static const uint32_t kLCMHSteamEMsgServiceMethodResponse = 152;
static const uint32_t kLCMHSteamEMsgClientLogOnResponse = 751;
static const uint32_t kLCMHSteamEMsgClientGetDepotDecryptionKey = 5438;
static const uint32_t kLCMHSteamEMsgClientGetDepotDecryptionKeyResponse = 5439;
static const uint32_t kLCMHSteamEMsgClientLogon = 5514;

static const uint32_t kLCMHSteamManifestPayloadMagic = 0x71F617D0U;
static const uint32_t kLCMHSteamManifestMetaMagic    = 0x1F4812BEU;
static const uint32_t kLCMHSteamManifestSigMagic     = 0x1B81B817U;
static const uint32_t kLCMHSteamManifestEOFMagic     = 0x32C415ABU;
static const uint32_t kLCMHSteamFlagDirectory        = 64U;

static inline uint16_t st_rd16(const uint8_t *p) {
    return (uint16_t)p[0] | ((uint16_t)p[1] << 8);
}
static inline uint32_t st_rd32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}
static inline uint64_t st_rd64(const uint8_t *p) {
    return (uint64_t)st_rd32(p) | ((uint64_t)st_rd32(p + 4) << 32);
}
static inline void st_wr32(uint8_t *p, uint32_t v) {
    p[0] = (uint8_t)(v & 0xFF);
    p[1] = (uint8_t)((v >> 8) & 0xFF);
    p[2] = (uint8_t)((v >> 16) & 0xFF);
    p[3] = (uint8_t)((v >> 24) & 0xFF);
}
static inline void st_wr64(uint8_t *p, uint64_t v) {
    st_wr32(p, (uint32_t)(v & 0xFFFFFFFFULL));
    st_wr32(p + 4, (uint32_t)(v >> 32));
}

static NSError *LCMHSteamMakeError(LCMHSteamErrorCode code, NSString *message) {
    return [NSError errorWithDomain:LCMHSteamErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"Steam 请求失败"}];
}

#pragma mark - Model Implementations

@implementation LCMHSteamAccountInfo
- (BOOL)isLoggedIn {
    return self.accountName.length > 0 && self.steamId64 > 0;
}
@end

@implementation LCMHSteamQRSession
@end

@implementation LCMHSteamCredSession
@end

@implementation LCMHSteamManifestChunk
@end

@implementation LCMHSteamManifestFile
@end

@interface LCMHSteamDownloadHandle ()
@property (nonatomic, assign) _Atomic(BOOL) cancelledFlag;
@property (nonatomic, copy, nullable) void (^onCancelBlock)(void);
@end

@implementation LCMHSteamDownloadHandle
- (BOOL)isCancelled {
    return atomic_load(&_cancelledFlag);
}
- (void)cancel {
    BOOL expected = NO;
    if (atomic_compare_exchange_strong(&_cancelledFlag, &expected, YES)) {
        void (^blk)(void) = self.onCancelBlock;
        self.onCancelBlock = nil;
        if (blk) blk();
    }
}
@end

#pragma mark - Minimal Self-Contained Protobuf Wire Codec

static void LCMHPBAppendVarint(NSMutableData *buf, uint64_t v) {
    uint8_t tmp[10];
    NSUInteger n = 0;
    do {
        uint8_t b = (uint8_t)(v & 0x7FULL);
        v >>= 7;
        if (v != 0) b |= 0x80U;
        tmp[n++] = b;
    } while (v != 0 && n < 10);
    [buf appendBytes:tmp length:n];
}

static void LCMHPBAppendFieldVarint(NSMutableData *buf, uint32_t fieldNum, uint64_t val) {
    LCMHPBAppendVarint(buf, ((uint64_t)fieldNum << 3) | 0ULL);
    LCMHPBAppendVarint(buf, val);
}

static void LCMHPBAppendFieldFixed64(NSMutableData *buf, uint32_t fieldNum, uint64_t val) {
    LCMHPBAppendVarint(buf, ((uint64_t)fieldNum << 3) | 1ULL);
    uint8_t b[8];
    st_wr64(b, val);
    [buf appendBytes:b length:8];
}

static void LCMHPBAppendFieldBytes(NSMutableData *buf, uint32_t fieldNum, NSData *bytes) {
    LCMHPBAppendVarint(buf, ((uint64_t)fieldNum << 3) | 2ULL);
    LCMHPBAppendVarint(buf, (uint64_t)bytes.length);
    if (bytes.length > 0) [buf appendData:bytes];
}

static void LCMHPBAppendFieldString(NSMutableData *buf, uint32_t fieldNum, NSString *str) {
    NSData *d = [str dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
    LCMHPBAppendFieldBytes(buf, fieldNum, d);
}

@interface LCMHPBField : NSObject
@property (nonatomic, assign) uint32_t fieldNumber;
@property (nonatomic, assign) uint8_t wireType;
@property (nonatomic, assign) uint64_t intValue;
@property (nonatomic, strong, nullable) NSData *bytesValue;
@end

@implementation LCMHPBField
@end

static NSArray<LCMHPBField *> *LCMHPBDecode(NSData *data) {
    NSMutableArray<LCMHPBField *> *fields = [NSMutableArray array];
    if (!data || data.length == 0) return fields;
    const uint8_t *p = (const uint8_t *)data.bytes;
    NSUInteger n = data.length;
    NSUInteger pos = 0;

    while (pos < n) {
        uint64_t tag = 0;
        int shift = 0;
        BOOL ok = NO;
        while (pos < n && shift < 64) {
            uint8_t b = p[pos++];
            tag |= (uint64_t)(b & 0x7FU) << shift;
            if ((b & 0x80U) == 0) { ok = YES; break; }
            shift += 7;
        }
        if (!ok) break;
        uint32_t fn = (uint32_t)(tag >> 3);
        uint8_t wt = (uint8_t)(tag & 7U);
        if (fn == 0) break;

        LCMHPBField *f = [LCMHPBField new];
        f.fieldNumber = fn;
        f.wireType = wt;

        if (wt == 0) {
            uint64_t v = 0;
            shift = 0;
            ok = NO;
            while (pos < n && shift < 64) {
                uint8_t b = p[pos++];
                v |= (uint64_t)(b & 0x7FU) << shift;
                if ((b & 0x80U) == 0) { ok = YES; break; }
                shift += 7;
            }
            if (!ok) break;
            f.intValue = v;
        } else if (wt == 1) {
            if (pos + 8 > n) break;
            f.intValue = st_rd64(p + pos);
            pos += 8;
        } else if (wt == 2) {
            uint64_t ln = 0;
            shift = 0;
            ok = NO;
            while (pos < n && shift < 64) {
                uint8_t b = p[pos++];
                ln |= (uint64_t)(b & 0x7FU) << shift;
                if ((b & 0x80U) == 0) { ok = YES; break; }
                shift += 7;
            }
            if (!ok || ln > n - pos) break;
            f.bytesValue = [NSData dataWithBytes:p + pos length:(NSUInteger)ln];
            pos += (NSUInteger)ln;
        } else if (wt == 5) {
            if (pos + 4 > n) break;
            f.intValue = (uint64_t)st_rd32(p + pos);
            pos += 4;
        } else {
            break;
        }
        [fields addObject:f];
    }
    return fields;
}

static LCMHPBField * _Nullable LCMHPBFirst(NSArray<LCMHPBField *> *fields, uint32_t fieldNum) {
    for (LCMHPBField *f in fields) {
        if (f.fieldNumber == fieldNum) return f;
    }
    return nil;
}

static NSString * _Nullable LCMHPBString(NSArray<LCMHPBField *> *fields, uint32_t fieldNum) {
    LCMHPBField *f = LCMHPBFirst(fields, fieldNum);
    if (!f.bytesValue) return nil;
    return [[NSString alloc] initWithData:f.bytesValue encoding:NSUTF8StringEncoding];
}

static uint64_t LCMHPBUInt(NSArray<LCMHPBField *> *fields, uint32_t fieldNum, uint64_t defVal) {
    LCMHPBField *f = LCMHPBFirst(fields, fieldNum);
    return f ? f.intValue : defVal;
}

#pragma mark - JWT, Hex, RSA PKCS#1 DER & Steam Symmetric AES-256 Crypto

uint64_t LCMHSteamExtractSteamIdFromJWT(NSString * _Nullable jwt) {
    if (jwt.length == 0) return 0;
    NSArray<NSString *> *parts = [jwt componentsSeparatedByString:@"."];
    if (parts.count < 2) return 0;
    NSMutableString *b64 = [[parts[1] stringByReplacingOccurrencesOfString:@"-" withString:@"+"] mutableCopy];
    [b64 replaceOccurrencesOfString:@"_" withString:@"/" options:0 range:NSMakeRange(0, b64.length)];
    while ((b64.length % 4) != 0) [b64 appendString:@"="];
    NSData *payloadData = [[NSData alloc] initWithBase64EncodedString:b64 options:NSDataBase64DecodingIgnoreUnknownCharacters];
    if (!payloadData) return 0;
    NSDictionary *obj = [NSJSONSerialization JSONObjectWithData:payloadData options:0 error:nil];
    if (![obj isKindOfClass:NSDictionary.class]) return 0;
    id sub = obj[@"sub"];
    if ([sub isKindOfClass:NSString.class]) {
        return strtoull([(NSString *)sub UTF8String], NULL, 10);
    }
    if ([sub isKindOfClass:NSNumber.class]) {
        return [(NSNumber *)sub unsignedLongLongValue];
    }
    return 0;
}

static NSData * _Nullable LCMHDataFromHexString(NSString *hex) {
    NSString *clean = [hex stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (clean.length == 0 || (clean.length % 2) != 0) return nil;
    NSUInteger outLen = clean.length / 2;
    NSMutableData *out = [NSMutableData dataWithLength:outLen];
    uint8_t *dst = (uint8_t *)out.mutableBytes;
    const char *src = clean.UTF8String;
    if (!src) return nil;
    for (NSUInteger i = 0; i < outLen; i++) {
        char hi = src[i * 2];
        char lo = src[i * 2 + 1];
        int hv = (hi >= '0' && hi <= '9') ? (hi - '0') : (hi >= 'a' && hi <= 'f') ? (hi - 'a' + 10) : (hi >= 'A' && hi <= 'F') ? (hi - 'A' + 10) : -1;
        int lv = (lo >= '0' && lo <= '9') ? (lo - '0') : (lo >= 'a' && lo <= 'f') ? (lo - 'a' + 10) : (lo >= 'A' && lo <= 'F') ? (lo - 'A' + 10) : -1;
        if (hv < 0 || lv < 0) return nil;
        dst[i] = (uint8_t)((hv << 4) | lv);
    }
    return out;
}

static NSString *LCMHHexStringFromData(NSData *data) {
    const uint8_t *b = (const uint8_t *)data.bytes;
    NSMutableString *s = [NSMutableString stringWithCapacity:data.length * 2];
    for (NSUInteger i = 0; i < data.length; i++) {
        [s appendFormat:@"%02x", b[i]];
    }
    return s;
}

static void LCMHAppendDERLength(NSMutableData *dst, NSUInteger len) {
    if (len < 0x80) {
        uint8_t b = (uint8_t)len;
        [dst appendBytes:&b length:1];
    } else if (len < 0x100) {
        uint8_t b[2] = {0x81, (uint8_t)len};
        [dst appendBytes:b length:2];
    } else {
        uint8_t b[3] = {0x82, (uint8_t)((len >> 8) & 0xFF), (uint8_t)(len & 0xFF)};
        [dst appendBytes:b length:3];
    }
}

static NSData *LCMHBuildDERInteger(NSData *bigEndianUnsigned) {
    const uint8_t *p = (const uint8_t *)bigEndianUnsigned.bytes;
    NSUInteger len = bigEndianUnsigned.length;
    while (len > 1 && *p == 0) { p++; len--; }
    BOOL needPad = (len > 0 && (p[0] & 0x80U) != 0);
    NSMutableData *out = [NSMutableData data];
    uint8_t tag = 0x02;
    [out appendBytes:&tag length:1];
    LCMHAppendDERLength(out, len + (needPad ? 1 : 0));
    if (needPad) {
        uint8_t zero = 0x00;
        [out appendBytes:&zero length:1];
    }
    if (len > 0) [out appendBytes:p length:len];
    return out;
}

NSData * _Nullable LCMHSteamBuildRSAPublicKeyDER(NSData *modulusBytes, NSData *exponentBytes) {
    if (modulusBytes.length < 32 || exponentBytes.length == 0) return nil;
    NSData *modDer = LCMHBuildDERInteger(modulusBytes);
    NSData *expDer = LCMHBuildDERInteger(exponentBytes);
    NSMutableData *seq = [NSMutableData data];
    uint8_t tag = 0x30;
    [seq appendBytes:&tag length:1];
    LCMHAppendDERLength(seq, modDer.length + expDer.length);
    [seq appendData:modDer];
    [seq appendData:expDer];
    return seq;
}

NSString * _Nullable LCMHSteamEncryptPasswordWithRSAHex(NSString *password,
                                                       NSString *modulusHex,
                                                       NSString *exponentHex,
                                                       NSError **error) {
    NSData *modData = LCMHDataFromHexString(modulusHex);
    NSData *expData = LCMHDataFromHexString(exponentHex);
    NSData *der = (modData && expData) ? LCMHSteamBuildRSAPublicKeyDER(modData, expData) : nil;
    if (!der) {
        if (error) *error = LCMHSteamMakeError(LCMHSteamErrorAuthFailed, @"Steam RSA 公钥解析失败");
        return nil;
    }
    NSDictionary *attrs = @{
        (__bridge id)kSecAttrKeyType: (__bridge id)kSecAttrKeyTypeRSA,
        (__bridge id)kSecAttrKeyClass: (__bridge id)kSecAttrKeyClassPublic,
        (__bridge id)kSecAttrKeySizeInBits: @(modData.length * 8),
    };
    CFErrorRef cfErr = NULL;
    SecKeyRef pubKey = SecKeyCreateWithData((__bridge CFDataRef)der, (__bridge CFDictionaryRef)attrs, &cfErr);
    if (!pubKey) {
        if (error) *error = cfErr ? (__bridge_transfer NSError *)cfErr : LCMHSteamMakeError(LCMHSteamErrorAuthFailed, @"创建 RSA 公钥失败");
        else if (cfErr) CFRelease(cfErr);
        return nil;
    }
    NSData *plain = [password dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
    CFDataRef cipherRef = SecKeyCreateEncryptedData(pubKey, kSecKeyAlgorithmRSAEncryptionPKCS1, (__bridge CFDataRef)plain, &cfErr);
    CFRelease(pubKey);
    if (!cipherRef) {
        if (error) *error = cfErr ? (__bridge_transfer NSError *)cfErr : LCMHSteamMakeError(LCMHSteamErrorAuthFailed, @"密码 RSA 加密失败");
        else if (cfErr) CFRelease(cfErr);
        return nil;
    }
    NSData *cipherData = (__bridge_transfer NSData *)cipherRef;
    return [cipherData base64EncodedStringWithOptions:0];
}

NSData * _Nullable LCMHSteamSymmetricEncrypt(NSData *plainData, NSData *depotKey32, NSError **error) {
    if (!plainData || depotKey32.length != 32) {
        if (error) *error = LCMHSteamMakeError(LCMHSteamErrorProtocol, @"无效的 AES-256 密钥");
        return nil;
    }
    uint8_t iv[16];
    if (SecRandomCopyBytes(kSecRandomDefault, sizeof(iv), iv) != errSecSuccess) {
        arc4random_buf(iv, sizeof(iv));
    }
    uint8_t encIV[16];
    size_t ivOut = 0;
    CCCryptorStatus st = CCCrypt(kCCEncrypt, kCCAlgorithmAES, kCCOptionECBMode,
                                 depotKey32.bytes, 32, NULL,
                                 iv, sizeof(iv), encIV, sizeof(encIV), &ivOut);
    if (st != kCCSuccess || ivOut != 16) {
        if (error) *error = LCMHSteamMakeError(LCMHSteamErrorProtocol, @"AES-256-ECB 加密 IV 失败");
        return nil;
    }
    NSMutableData *cbcOut = [NSMutableData dataWithLength:plainData.length + kCCBlockSizeAES128];
    size_t cbcLen = 0;
    st = CCCrypt(kCCEncrypt, kCCAlgorithmAES, kCCOptionPKCS7Padding,
                 depotKey32.bytes, 32, iv,
                 plainData.bytes, plainData.length, cbcOut.mutableBytes, cbcOut.length, &cbcLen);
    if (st != kCCSuccess) {
        if (error) *error = LCMHSteamMakeError(LCMHSteamErrorProtocol, @"AES-256-CBC 加密失败");
        return nil;
    }
    cbcOut.length = cbcLen;
    NSMutableData *result = [NSMutableData dataWithCapacity:16 + cbcLen];
    [result appendBytes:encIV length:16];
    [result appendData:cbcOut];
    return result;
}

NSData * _Nullable LCMHSteamSymmetricDecrypt(NSData *cipherData, NSData *depotKey32, NSError **error) {
    if (cipherData.length < 32 || depotKey32.length != 32) {
        if (error) *error = LCMHSteamMakeError(LCMHSteamErrorProtocol, @"Steam 密文长度或 Depot 密钥无效");
        return nil;
    }
    uint8_t iv[16];
    size_t ivOut = 0;
    CCCryptorStatus st = CCCrypt(kCCDecrypt, kCCAlgorithmAES, kCCOptionECBMode,
                                 depotKey32.bytes, 32, NULL,
                                 cipherData.bytes, 16, iv, sizeof(iv), &ivOut);
    if (st != kCCSuccess || ivOut != 16) {
        if (error) *error = LCMHSteamMakeError(LCMHSteamErrorProtocol, @"Steam AES-256-ECB 解密 IV 失败");
        return nil;
    }
    const uint8_t *body = (const uint8_t *)cipherData.bytes + 16;
    NSUInteger bodyLen = cipherData.length - 16;
    NSMutableData *plainOut = [NSMutableData dataWithLength:bodyLen + kCCBlockSizeAES128];
    size_t plainLen = 0;
    st = CCCrypt(kCCDecrypt, kCCAlgorithmAES, kCCOptionPKCS7Padding,
                 depotKey32.bytes, 32, iv,
                 body, bodyLen, plainOut.mutableBytes, plainOut.length, &plainLen);
    if (st != kCCSuccess) {
        if (error) *error = LCMHSteamMakeError(LCMHSteamErrorProtocol, @"Steam AES-256-CBC 解密失败（密钥不匹配或数据损坏）");
        return nil;
    }
    plainOut.length = plainLen;
    return plainOut;
}

#pragma mark - In-Memory ZIP / GZIP / VZ (LZMA) / VSZa (Zstd) Decompression

static NSData * _Nullable LCMHInflateRawOrGzip(const uint8_t *src, NSUInteger srcLen, int windowBits) {
    z_stream strm;
    memset(&strm, 0, sizeof(strm));
    if (inflateInit2(&strm, windowBits) != Z_OK) return nil;
    strm.next_in = (Bytef *)src;
    strm.avail_in = (uInt)srcLen;

    NSMutableData *out = [NSMutableData dataWithCapacity:MAX((NSUInteger)4096, srcLen * 2)];
    uint8_t chunk[32768];
    int rc = Z_OK;
    while (rc == Z_OK) {
        strm.next_out = chunk;
        strm.avail_out = sizeof(chunk);
        rc = inflate(&strm, Z_NO_FLUSH);
        NSUInteger have = sizeof(chunk) - strm.avail_out;
        if (have > 0) [out appendBytes:chunk length:have];
    }
    inflateEnd(&strm);
    return (rc == Z_STREAM_END) ? out : nil;
}

static NSData * _Nullable LCMHExtractSingleEntryZipMemory(NSData *zipData) {
    if (zipData.length < 30) return nil;
    const uint8_t *p = (const uint8_t *)zipData.bytes;
    if (memcmp(p, "PK\x03\x04", 4) != 0) return nil;
    uint16_t flags = st_rd16(p + 6);
    uint16_t method = st_rd16(p + 8);
    uint32_t compSize = st_rd32(p + 18);
    uint16_t nameLen = st_rd16(p + 26);
    uint16_t extraLen = st_rd16(p + 28);
    NSUInteger dataOff = 30 + (NSUInteger)nameLen + (NSUInteger)extraLen;
    if (dataOff > zipData.length) return nil;

    // If data descriptor bit (0x08) is set and compSize==0, read compSize from central directory
    if ((flags & 0x08U) && compSize == 0) {
        for (NSInteger i = (NSInteger)zipData.length - 22; i >= 0 && i >= (NSInteger)zipData.length - 65560; i--) {
            if (memcmp(p + i, "PK\x05\x06", 4) == 0) {
                uint32_t cdOff = st_rd32(p + i + 16);
                if (cdOff + 46 <= zipData.length && memcmp(p + cdOff, "PK\x01\x02", 4) == 0) {
                    compSize = st_rd32(p + cdOff + 20);
                }
                break;
            }
        }
    }
    NSUInteger avail = zipData.length - dataOff;
    if (compSize == 0 || compSize > avail) compSize = (uint32_t)avail;

    if (method == 0) {
        return [NSData dataWithBytes:p + dataOff length:compSize];
    } else if (method == 8) {
        return LCMHInflateRawOrGzip(p + dataOff, compSize, -MAX_WBITS);
    }
    return nil;
}

NSData * _Nullable LCMHSteamDecompressChunkPayload(NSData *decryptedChunk,
                                                   uint32_t expectedOriginalSize,
                                                   NSError **error) {
    if (decryptedChunk.length == 0) return [NSData data];
    const uint8_t *p = (const uint8_t *)decryptedChunk.bytes;
    NSUInteger len = decryptedChunk.length;

    // 1. VSZa: Valve Zstandard chunk ([0..3]="VSZa", [4..7]=crc32, [8..]=Zstd frame 0xFD2FB528)
    if (len >= 23 && memcmp(p, "VSZa", 4) == 0) {
#if defined(LCMH_USE_ZSTD) && LCMH_USE_ZSTD
        NSUInteger zOff = 8;
        // Guard: verify Zstd frame magic 28 B5 2F FD at offset 8 (or scan first 16 bytes)
        if (memcmp(p + zOff, "\x28\xb5\x2f\xfd", 4) != 0) {
            for (NSUInteger s = 4; s + 4 <= MIN(len, (NSUInteger)24); s++) {
                if (memcmp(p + s, "\x28\xb5\x2f\xfd", 4) == 0) { zOff = s; break; }
            }
        }
        ZSTD_DStream *dstream = ZSTD_createDStream();
        if (!dstream) {
            if (error) *error = LCMHSteamMakeError(LCMHSteamErrorProtocol, @"创建 Zstd 解码器失败");
            return nil;
        }
        ZSTD_initDStream(dstream);
        ZSTD_inBuffer inBuf = { p + zOff, len - zOff, 0 };
        NSMutableData *out = [NSMutableData dataWithCapacity:expectedOriginalSize > 0 ? expectedOriginalSize : (len * 3)];
        uint8_t tmp[65536];
        size_t ret = 1;
        while (inBuf.pos < inBuf.size && ret != 0) {
            ZSTD_outBuffer outBuf = { tmp, sizeof(tmp), 0 };
            ret = ZSTD_decompressStream(dstream, &outBuf, &inBuf);
            if (ZSTD_isError(ret)) {
                NSString *zErr = [NSString stringWithUTF8String:ZSTD_getErrorName(ret) ?: "zstd error"];
                ZSTD_freeDStream(dstream);
                if (error) *error = LCMHSteamMakeError(LCMHSteamErrorProtocol, [NSString stringWithFormat:@"VSZa (Zstd) 分块解压失败：%@", zErr]);
                return nil;
            }
            if (outBuf.pos > 0) [out appendBytes:tmp length:outBuf.pos];
        }
        ZSTD_freeDStream(dstream);
        return out;
#else
        if (error) *error = LCMHSteamMakeError(LCMHSteamErrorProtocol, @"当前构建未启用 Zstd 解压支持");
        return nil;
#endif
    }

    // 2. VZ: Valve LZMA chunk ([0..1]="VZ", [2]='a', [3..6]=ts, [7..11]=5B props, [12..len-10]=lzma, [len-10..len-7]=crc32, [len-6..len-3]=size, [len-2..len-1]="zv")
    if (len >= 22 && p[0] == 'V' && p[1] == 'Z' && p[len - 2] == 'z' && p[len - 1] == 'v') {
        uint32_t uncompSize = st_rd32(p + len - 6);
        if (uncompSize == 0 && expectedOriginalSize > 0) uncompSize = expectedOriginalSize;
        NSMutableData *lzmaAlone = [NSMutableData dataWithCapacity:(len - 17) + 13];
        [lzmaAlone appendBytes:p + 7 length:5]; // 5-byte LZMA properties
        uint8_t szLE[8];
        st_wr64(szLE, (uint64_t)uncompSize);
        [lzmaAlone appendBytes:szLE length:8];
        [lzmaAlone appendBytes:p + 12 length:(len - 22)];

        lzma_stream strm = LZMA_STREAM_INIT;
        if (lzma_alone_decoder(&strm, 128ULL * 1024ULL * 1024ULL) != LZMA_OK) {
            if (error) *error = LCMHSteamMakeError(LCMHSteamErrorProtocol, @"初始化 LZMA 解码器失败");
            return nil;
        }
        strm.next_in = (const uint8_t *)lzmaAlone.bytes;
        strm.avail_in = lzmaAlone.length;
        NSMutableData *out = [NSMutableData dataWithCapacity:uncompSize > 0 ? uncompSize : len * 2];
        uint8_t tmp[65536];
        lzma_ret lrc = LZMA_OK;
        while (lrc == LZMA_OK) {
            strm.next_out = tmp;
            strm.avail_out = sizeof(tmp);
            lrc = lzma_code(&strm, LZMA_FINISH);
            NSUInteger have = sizeof(tmp) - strm.avail_out;
            if (have > 0) [out appendBytes:tmp length:have];
        }
        lzma_end(&strm);
        if (lrc != LZMA_STREAM_END && out.length != uncompSize) {
            if (error) *error = LCMHSteamMakeError(LCMHSteamErrorProtocol, [NSString stringWithFormat:@"VZ (LZMA) 分块解压失败 (code %d)", (int)lrc]);
            return nil;
        }
        return out;
    }

    // 3. PK\x03\x04: Valve ZIP chunk
    if (len >= 30 && memcmp(p, "PK\x03\x04", 4) == 0) {
        NSData *unzipped = LCMHExtractSingleEntryZipMemory(decryptedChunk);
        if (unzipped) return unzipped;
        if (error) *error = LCMHSteamMakeError(LCMHSteamErrorProtocol, @"PK (ZIP) 分块解压失败");
        return nil;
    }

    // 4. Raw uncompressed chunk fallback
    return decryptedChunk;
}

#pragma mark - SteamPipe ContentManifest Parser

NSArray<LCMHSteamManifestFile *> * _Nullable LCMHSteamParseContentManifest(NSData *rawManifestData,
                                                                          NSData *depotKey32,
                                                                          NSError **error) {
    if (rawManifestData.length < 8) {
        if (error) *error = LCMHSteamMakeError(LCMHSteamErrorProtocol, @"Manifest 数据为空或损坏");
        return nil;
    }
    NSData *manifest = rawManifestData;
    const uint8_t *mp = (const uint8_t *)manifest.bytes;
    if (manifest.length >= 30 && memcmp(mp, "PK\x03\x04", 4) == 0) {
        manifest = LCMHExtractSingleEntryZipMemory(rawManifestData);
        if (!manifest || manifest.length < 8) {
            if (error) *error = LCMHSteamMakeError(LCMHSteamErrorProtocol, @"解压 Manifest ZIP 容器失败");
            return nil;
        }
        mp = (const uint8_t *)manifest.bytes;
    }

    NSData *payloadSec = nil;
    BOOL filenamesEncrypted = NO;
    NSUInteger pos = 0;
    while (pos + 8 <= manifest.length) {
        uint32_t magic = st_rd32(mp + pos);
        uint32_t secLen = st_rd32(mp + pos + 4);
        pos += 8;
        if (magic == kLCMHSteamManifestEOFMagic) break;
        if (secLen > manifest.length - pos) break;
        NSData *sec = [NSData dataWithBytes:mp + pos length:secLen];
        pos += secLen;
        if (magic == kLCMHSteamManifestPayloadMagic) {
            payloadSec = sec;
        } else if (magic == kLCMHSteamManifestMetaMagic) {
            NSArray<LCMHPBField *> *mf = LCMHPBDecode(sec);
            filenamesEncrypted = (LCMHPBUInt(mf, 4, 0) != 0);
        } else if (magic == kLCMHSteamManifestSigMagic) {
            // Optional signature block
        }
    }

    if (!payloadSec) {
        if (error) *error = LCMHSteamMakeError(LCMHSteamErrorProtocol, @"未在 Manifest 中找到 ContentManifestPayload");
        return nil;
    }

    NSArray<LCMHPBField *> *payloadFields = LCMHPBDecode(payloadSec);
    NSMutableArray<LCMHSteamManifestFile *> *files = [NSMutableArray array];

    for (LCMHPBField *entry in payloadFields) {
        if (entry.fieldNumber != 1 || !entry.bytesValue) continue;
        NSArray<LCMHPBField *> *ff = LCMHPBDecode(entry.bytesValue);
        NSData *rawNameBytes = LCMHPBFirst(ff, 1).bytesValue;
        if (!rawNameBytes) continue;

        NSString *relPath = nil;
        if (filenamesEncrypted) {
            NSString *b64 = [[NSString alloc] initWithData:rawNameBytes encoding:NSUTF8StringEncoding];
            NSData *encBytes = b64 ? [[NSData alloc] initWithBase64EncodedString:b64 options:NSDataBase64DecodingIgnoreUnknownCharacters] : nil;
            NSData *decBytes = (encBytes && depotKey32.length == 32) ? LCMHSteamSymmetricDecrypt(encBytes, depotKey32, nil) : nil;
            if (decBytes.length > 0) {
                const uint8_t *db = (const uint8_t *)decBytes.bytes;
                NSUInteger dlen = decBytes.length;
                while (dlen > 0 && db[dlen - 1] == 0) dlen--;
                relPath = [[NSString alloc] initWithBytes:db length:dlen encoding:NSUTF8StringEncoding];
            }
        } else {
            relPath = [[NSString alloc] initWithData:rawNameBytes encoding:NSUTF8StringEncoding];
        }

        NSString *safeRel = LCMHNormalizeSafeRelativePath(relPath);
        if (safeRel.length == 0) continue;

        LCMHSteamManifestFile *mf = [LCMHSteamManifestFile new];
        mf.relativePath = safeRel;
        mf.fileSize = LCMHPBUInt(ff, 2, 0);
        mf.flags = (uint32_t)LCMHPBUInt(ff, 3, 0);
        mf.isDirectory = ((mf.flags & kLCMHSteamFlagDirectory) != 0);

        NSMutableArray<LCMHSteamManifestChunk *> *chunks = [NSMutableArray array];
        for (LCMHPBField *cf in ff) {
            if (cf.fieldNumber != 6 || !cf.bytesValue) continue;
            NSArray<LCMHPBField *> *chFields = LCMHPBDecode(cf.bytesValue);
            NSData *sha = LCMHPBFirst(chFields, 1).bytesValue;
            if (sha.length != 20) continue;
            LCMHSteamManifestChunk *ch = [LCMHSteamManifestChunk new];
            ch.sha1 = sha;
            ch.adler32 = (uint32_t)LCMHPBUInt(chFields, 2, 0);
            ch.offset = LCMHPBUInt(chFields, 3, 0);
            ch.cbOriginal = (uint32_t)LCMHPBUInt(chFields, 4, 0);
            ch.cbCompressed = (uint32_t)LCMHPBUInt(chFields, 5, 0);
            [chunks addObject:ch];
        }
        mf.chunks = chunks;
        [files addObject:mf];
    }
    return files;
}

#pragma mark - Steam3 CM Packet Framing & EMsgMulti Unpacking

static NSData *LCMHSteamPackCMPacket(uint32_t emsg, NSData *headerPB, NSData *bodyPB) {
    NSMutableData *pkt = [NSMutableData dataWithCapacity:8 + headerPB.length + bodyPB.length];
    uint8_t hdr[8];
    st_wr32(hdr, emsg | kLCMHSteamProtoMask);
    st_wr32(hdr + 4, (uint32_t)headerPB.length);
    [pkt appendBytes:hdr length:8];
    if (headerPB.length > 0) [pkt appendData:headerPB];
    if (bodyPB.length > 0) [pkt appendData:bodyPB];
    return pkt;
}

NSArray<NSDictionary<NSString *, id> *> *LCMHSteamUnpackCMPacket(NSData *rawPacket) {
    NSMutableArray<NSDictionary<NSString *, id> *> *out = [NSMutableArray array];
    if (rawPacket.length < 8) return out;
    const uint8_t *p = (const uint8_t *)rawPacket.bytes;
    uint32_t rawEmsg = st_rd32(p);
    BOOL isProto = ((rawEmsg & kLCMHSteamProtoMask) != 0);
    uint32_t emsg = rawEmsg & ~kLCMHSteamProtoMask;
    if (!isProto) return out;

    uint32_t hlen = st_rd32(p + 4);
    if (8ULL + (uint64_t)hlen > rawPacket.length) return out;
    NSData *headerPB = [NSData dataWithBytes:p + 8 length:hlen];
    NSData *bodyPB = [NSData dataWithBytes:p + 8 + hlen length:rawPacket.length - 8 - hlen];

    if (emsg == kLCMHSteamEMsgMulti) {
        NSArray<LCMHPBField *> *mf = LCMHPBDecode(bodyPB);
        uint32_t sizeUnzipped = (uint32_t)LCMHPBUInt(mf, 1, 0);
        NSData *payload = LCMHPBFirst(mf, 2).bytesValue;
        if (!payload) return out;
        if (sizeUnzipped > 0) {
            payload = LCMHInflateRawOrGzip((const uint8_t *)payload.bytes, payload.length, 16 + MAX_WBITS);
            if (!payload) return out;
        }
        const uint8_t *sub = (const uint8_t *)payload.bytes;
        NSUInteger pos = 0;
        while (pos + 4 <= payload.length) {
            uint32_t sz = st_rd32(sub + pos);
            pos += 4;
            if (sz == 0 || sz > payload.length - pos) break;
            NSData *subPkt = [NSData dataWithBytes:sub + pos length:sz];
            pos += sz;
            [out addObjectsFromArray:LCMHSteamUnpackCMPacket(subPkt)];
        }
        return out;
    }

    [out addObject:@{
        @"emsg": @(emsg),
        @"header": headerPB,
        @"body": bodyPB
    }];
    return out;
}

#pragma mark - Workshop HTML & JSON Parsing Helpers

uint64_t LCMHSteamExtractPublishedFileIdFromInput(NSString * _Nullable input) {
    NSString *s = [input stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (s.length == 0) return 0;
    NSCharacterSet *nonDigits = [NSCharacterSet decimalDigitCharacterSet].invertedSet;
    if ([s rangeOfCharacterFromSet:nonDigits].location == NSNotFound && s.length >= 6 && s.length <= 15) {
        return strtoull(s.UTF8String, NULL, 10);
    }
    NSRegularExpression *rx = [NSRegularExpression regularExpressionWithPattern:@"[?&]id=(\\d{6,15})" options:0 error:nil];
    NSTextCheckingResult *m = [rx firstMatchInString:s options:0 range:NSMakeRange(0, s.length)];
    if (m && m.numberOfRanges > 1) {
        NSString *idStr = [s substringWithRange:[m rangeAtIndex:1]];
        return strtoull(idStr.UTF8String, NULL, 10);
    }
    return 0;
}

NSArray<NSString *> *LCMHSteamExtractWorkshopIdsFromBrowseHTML(NSString *html, BOOL * _Nullable workshopUnavailableOut) {
    if (workshopUnavailableOut) *workshopUnavailableOut = NO;
    if (html.length == 0) return @[];

    // Detect "no Workshop for this app" (Steam redirects/renders a short ~53KB error shell or error box without browse cards)
    BOOL hasNoWorkshopMarker = ([html containsString:@"There is no Workshop"] ||
                                [html containsString:@"此产品没有创意工坊"] ||
                                [html containsString:@"workshop_error"] ||
                                ![html containsString:@"workshopBrowseItems"]);

    NSRegularExpression *rx = [NSRegularExpression regularExpressionWithPattern:@"filedetails/\\?id=(\\d{6,15})" options:0 error:nil];
    NSArray<NSTextCheckingResult *> *matches = [rx matchesInString:html options:0 range:NSMakeRange(0, html.length)];
    NSMutableArray<NSString *> *ordered = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (NSTextCheckingResult *m in matches) {
        if (m.numberOfRanges < 2) continue;
        NSString *wid = [html substringWithRange:[m rangeAtIndex:1]];
        if (![seen containsObject:wid]) {
            [seen addObject:wid];
            [ordered addObject:wid];
        }
    }
    if (ordered.count == 0 && hasNoWorkshopMarker && ![html containsString:@"workshopBrowsePagingInfo"] && ![html containsString:@"no_items"]) {
        if (workshopUnavailableOut) *workshopUnavailableOut = YES;
    }
    return ordered;
}

static NSString *LCMHSteamCleanBBCode(NSString *raw) {
    if (raw.length == 0) return @"";
    NSRegularExpression *rx = [NSRegularExpression regularExpressionWithPattern:@"\\[(?:/?[a-zA-Z0-9*=._:/-]+)\\]" options:0 error:nil];
    NSString *s = [rx stringByReplacingMatchesInString:raw options:0 range:NSMakeRange(0, raw.length) withTemplate:@""];
    s = [s stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
    return [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

NSArray<LCMHNexusModItem *> *LCMHSteamParsePublishedFileDetailsJSON(NSData *jsonData, LCMHModAdapterType adapter) {
    if (jsonData.length == 0) return @[];
    NSDictionary *root = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:nil];
    if (![root isKindOfClass:NSDictionary.class]) return @[];
    NSDictionary *resp = [root[@"response"] isKindOfClass:NSDictionary.class] ? root[@"response"] : nil;
    NSArray *details = [resp[@"publishedfiledetails"] isKindOfClass:NSArray.class] ? resp[@"publishedfiledetails"] : nil;
    if (!details) return @[];

    NSMutableArray<LCMHNexusModItem *> *out = [NSMutableArray arrayWithCapacity:details.count];
    for (id obj in details) {
        if (![obj isKindOfClass:NSDictionary.class]) continue;
        NSDictionary *d = (NSDictionary *)obj;
        if ([d[@"result"] integerValue] != 1) continue;
        NSString *pubStr = [d[@"publishedfileid"] isKindOfClass:NSString.class] ? d[@"publishedfileid"] : [d[@"publishedfileid"] description];
        uint64_t pubId = strtoull(pubStr.UTF8String ?: "0", NULL, 10);
        if (pubId == 0) continue;

        LCMHNexusModItem *m = [LCMHNexusModItem new];
        m.source = LCMHWorkshopSourceSteamWorkshop;
        m.steamPublishedFileId = pubId;
        m.modId = (NSInteger)(pubId & 0x7FFFFFFFFFFFFFFFULL);
        m.gameId = [d[@"consumer_app_id"] integerValue];
        m.gameDomain = [NSString stringWithFormat:@"%ld", (long)m.gameId];
        m.externalId = pubStr;
        m.name = [d[@"title"] isKindOfClass:NSString.class] ? d[@"title"] : [NSString stringWithFormat:@"Workshop #%@", pubStr];
        NSString *desc = [d[@"description"] isKindOfClass:NSString.class] ? d[@"description"] : @"";
        m.summary = LCMHSteamCleanBBCode(desc);
        NSString *creator = [d[@"creator"] isKindOfClass:NSString.class] ? d[@"creator"] : @"";
        m.author = creator.length > 4 ? [NSString stringWithFormat:@"Steam:%@", [creator substringFromIndex:creator.length - 6]] : @"Steam 创作者";
        m.pictureUrl = [d[@"preview_url"] isKindOfClass:NSString.class] ? d[@"preview_url"] : nil;
        m.profileUrl = [NSString stringWithFormat:@"https://steamcommunity.com/sharedfiles/filedetails/?id=%@", pubStr];

        NSString *furl = [d[@"file_url"] isKindOfClass:NSString.class] ? d[@"file_url"] : nil;
        if (furl.length > 0) m.directDownloadUrl = furl;

        NSString *hcStr = [d[@"hcontent_file"] isKindOfClass:NSString.class] ? d[@"hcontent_file"] : [d[@"hcontent_file"] description];
        if (hcStr.length > 0) {
            m.steamHContentId = strtoull(hcStr.UTF8String, NULL, 10);
        }

        id fsz = d[@"file_size"];
        if ([fsz respondsToSelector:@selector(longLongValue)]) {
            long long v = [fsz longLongValue];
            m.fileSizeBytes = (v > 0) ? (uint64_t)v : 0;
        }
        m.endorsements = [d[@"favorited"] integerValue];
        m.downloads = [d[@"subscriptions"] integerValue];

        // Extract tags as category summary
        if ([d[@"tags"] isKindOfClass:NSArray.class]) {
            NSMutableArray<NSString *> *tagNames = [NSMutableArray array];
            for (id t in (NSArray *)d[@"tags"]) {
                if ([t isKindOfClass:NSDictionary.class] && [t[@"tag"] isKindOfClass:NSString.class]) {
                    [tagNames addObject:t[@"tag"]];
                    if (tagNames.count >= 3) break;
                }
            }
            if (tagNames.count > 0) m.categoryName = [tagNames componentsJoinedByString:@" / "];
        }

        [LCMHNexusClient evaluateCompatibilityForMod:m targetAdapter:adapter];
        [out addObject:m];
    }
    return out;
}

#pragma mark - Keychain Credential Storage (iOS) / In-Memory (Host Tests)

static NSString * const kLCMHSteamKCService = @"com.lcmodhub.steam.auth.v1";
static NSString * const kLCMHSteamKCAccount = @"steam_session";

@interface LCMHSteamCDNServer : NSObject
@property (nonatomic, copy) NSString *type;
@property (nonatomic, copy) NSString *host;
@property (nonatomic, copy) NSString *vhost;
@property (nonatomic, copy) NSString *httpsSupport;
@property (nonatomic, copy) NSString *authToken;
- (NSString *)scheme;
@end

@implementation LCMHSteamCDNServer
- (NSString *)scheme {
    return ([self.httpsSupport isEqualToString:@"optional"] || [self.httpsSupport isEqualToString:@"mandatory"]) ? @"https" : @"http";
}
@end

@interface LCMHSteamWorkshopClient ()
@property (nonatomic, strong) NSURLSession *httpSession;
@property (nonatomic, strong) dispatch_queue_t authLockQueue;
@property (nonatomic, copy, nullable) NSString *cachedAccountName;
@property (nonatomic, assign) uint64_t cachedSteamId64;
@property (nonatomic, copy, nullable) NSString *cachedRefreshToken;
@end

@implementation LCMHSteamWorkshopClient

+ (instancetype)sharedClient {
    static LCMHSteamWorkshopClient *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[LCMHSteamWorkshopClient alloc] init];
    });
    return inst;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration defaultSessionConfiguration];
        cfg.timeoutIntervalForRequest = 20.0;
        cfg.timeoutIntervalForResource = 60.0;
        cfg.HTTPAdditionalHeaders = @{
            @"User-Agent": @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            @"Accept-Language": @"zh-CN,zh;q=0.9,en;q=0.8"
        };
        _httpSession = [NSURLSession sessionWithConfiguration:cfg];
        _authLockQueue = dispatch_queue_create("com.lcmodhub.steam.auth", DISPATCH_QUEUE_SERIAL);
        [self loadSavedCredentials];
    }
    return self;
}

- (void)loadSavedCredentials {
#if TARGET_OS_IPHONE
    NSDictionary *q = @{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: kLCMHSteamKCService,
        (__bridge id)kSecAttrAccount: kLCMHSteamKCAccount,
        (__bridge id)kSecReturnData: @YES,
        (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitOne,
    };
    CFTypeRef result = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)q, &result) == errSecSuccess && result) {
        NSData *data = (__bridge_transfer NSData *)result;
        NSDictionary *d = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if ([d isKindOfClass:NSDictionary.class]) {
            NSString *acc = [d[@"accountName"] isKindOfClass:NSString.class] ? d[@"accountName"] : nil;
            NSString *tok = [d[@"refreshToken"] isKindOfClass:NSString.class] ? d[@"refreshToken"] : nil;
            uint64_t sid = [d[@"steamId64"] respondsToSelector:@selector(unsignedLongLongValue)] ? [d[@"steamId64"] unsignedLongLongValue] : 0;
            if (sid == 0 && tok.length > 0) sid = LCMHSteamExtractSteamIdFromJWT(tok);
            if (acc.length > 0 && tok.length > 0 && sid > 0) {
                self.cachedAccountName = acc;
                self.cachedRefreshToken = tok;
                self.cachedSteamId64 = sid;
            }
        }
    }
#endif
}

- (void)saveCredentialsAccountName:(NSString *)accountName steamId64:(uint64_t)steamId64 refreshToken:(NSString *)refreshToken {
    dispatch_sync(self.authLockQueue, ^{
        self.cachedAccountName = accountName;
        self.cachedSteamId64 = steamId64;
        self.cachedRefreshToken = refreshToken;
#if TARGET_OS_IPHONE
        NSDictionary *payload = @{
            @"accountName": accountName ?: @"",
            @"steamId64": @(steamId64),
            @"refreshToken": refreshToken ?: @"",
        };
        NSData *json = [NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];
        if (json) {
            NSDictionary *delQ = @{
                (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
                (__bridge id)kSecAttrService: kLCMHSteamKCService,
                (__bridge id)kSecAttrAccount: kLCMHSteamKCAccount,
            };
            SecItemDelete((__bridge CFDictionaryRef)delQ);
            NSDictionary *addQ = @{
                (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
                (__bridge id)kSecAttrService: kLCMHSteamKCService,
                (__bridge id)kSecAttrAccount: kLCMHSteamKCAccount,
                (__bridge id)kSecValueData: json,
                (__bridge id)kSecAttrAccessible: (__bridge id)kSecAttrAccessibleAfterFirstUnlock,
            };
            SecItemAdd((__bridge CFDictionaryRef)addQ, NULL);
        }
#endif
    });
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:LCMHSettingsDidChangeNotification object:@"steam_auth"];
    });
}

- (nullable LCMHSteamAccountInfo *)currentAccount {
    __block LCMHSteamAccountInfo *info = nil;
    dispatch_sync(self.authLockQueue, ^{
        if (self.cachedAccountName.length > 0 && self.cachedRefreshToken.length > 0 && self.cachedSteamId64 > 0) {
            info = [LCMHSteamAccountInfo new];
            info.accountName = self.cachedAccountName;
            info.steamId64 = self.cachedSteamId64;
        }
    });
    return info;
}

- (BOOL)isLoggedIn {
    return [self currentAccount] != nil;
}

- (void)signOut {
    dispatch_sync(self.authLockQueue, ^{
        self.cachedAccountName = nil;
        self.cachedSteamId64 = 0;
        self.cachedRefreshToken = nil;
#if TARGET_OS_IPHONE
        NSDictionary *delQ = @{
            (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
            (__bridge id)kSecAttrService: kLCMHSteamKCService,
            (__bridge id)kSecAttrAccount: kLCMHSteamKCAccount,
        };
        SecItemDelete((__bridge CFDictionaryRef)delQ);
#endif
    });
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:LCMHSettingsDidChangeNotification object:@"steam_auth"];
    });
}

#pragma mark - Valve IAuthenticationService (QR & Credentials + Steam Guard)

- (void)postProtobufToSteamURL:(NSString *)urlStr
                      protobuf:(NSData *)pbData
                    completion:(void (^)(NSData * _Nullable respPB, NSInteger eresult, NSError * _Nullable error))completion {
    NSURL *url = [NSURL URLWithString:urlStr];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    [req setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
    NSString *b64 = [pbData base64EncodedStringWithOptions:0];
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
    NSString *enc = [b64 stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: @"";
    req.HTTPBody = [[NSString stringWithFormat:@"input_protobuf_encoded=%@", enc] dataUsingEncoding:NSUTF8StringEncoding];

    [[self.httpSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        if (err) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, 0, err); });
            return;
        }
        NSHTTPURLResponse *http = [resp isKindOfClass:NSHTTPURLResponse.class] ? (NSHTTPURLResponse *)resp : nil;
        NSInteger er = 1;
        NSString *erStr = http.allHeaderFields[@"X-eresult"] ?: http.allHeaderFields[@"x-eresult"];
        if (erStr.length > 0) er = [erStr integerValue];
        if (http.statusCode >= 400) {
            NSError *he = LCMHSteamMakeError(LCMHSteamErrorNetwork, [NSString stringWithFormat:@"Steam 登录接口返回 HTTP %ld", (long)http.statusCode]);
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, er, he); });
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(data, er, nil); });
    }] resume];
}

- (void)beginQRAuthSessionWithCompletion:(void (^)(LCMHSteamQRSession * _Nullable, NSError * _Nullable))completion {
    NSMutableData *dev = [NSMutableData data];
    LCMHPBAppendFieldString(dev, 1, @"LCModHub iOS");
    LCMHPBAppendFieldVarint(dev, 2, 1); // SteamClient

    NSMutableData *req = [NSMutableData data];
    LCMHPBAppendFieldString(req, 1, @"LCModHub iOS");
    LCMHPBAppendFieldVarint(req, 2, 1);
    LCMHPBAppendFieldBytes(req, 3, dev);

    [self postProtobufToSteamURL:@"https://api.steampowered.com/IAuthenticationService/BeginAuthSessionViaQR/v1"
                        protobuf:req
                      completion:^(NSData *respPB, NSInteger eresult, NSError *error) {
        if (error || eresult != 1 || respPB.length == 0) {
            NSError *e = error ?: LCMHSteamMakeError(LCMHSteamErrorAuthFailed, [NSString stringWithFormat:@"获取 Steam 登录二维码失败（错误码 %ld）", (long)eresult]);
            completion(nil, e);
            return;
        }
        NSArray<LCMHPBField *> *f = LCMHPBDecode(respPB);
        LCMHSteamQRSession *s = [LCMHSteamQRSession new];
        s.clientId = LCMHPBUInt(f, 1, 0);
        s.challengeURL = LCMHPBString(f, 2) ?: @"";
        s.requestId = LCMHPBFirst(f, 3).bytesValue ?: [NSData data];
        uint32_t fBits = (uint32_t)LCMHPBUInt(f, 4, 0);
        float interval = 5.0f;
        if (fBits != 0) memcpy(&interval, &fBits, sizeof(float));
        s.pollInterval = (interval >= 2.0f && interval <= 15.0f) ? (NSTimeInterval)interval : 5.0;
        if (s.clientId == 0 || s.challengeURL.length == 0 || s.requestId.length == 0) {
            completion(nil, LCMHSteamMakeError(LCMHSteamErrorProtocol, @"Steam 二维码会话响应不完整"));
            return;
        }
        completion(s, nil);
    }];
}

- (void)beginCredentialsAuthWithUsername:(NSString *)username
                                password:(NSString *)password
                              completion:(void (^)(LCMHSteamCredSession * _Nullable, NSError * _Nullable))completion {
    NSString *u = [username stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (u.length == 0 || password.length == 0) {
        completion(nil, LCMHSteamMakeError(LCMHSteamErrorAuthFailed, @"请输入 Steam 账号和密码"));
        return;
    }
    NSString *encUser = [u stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet] ?: u;
    NSURL *rsaURL = [NSURL URLWithString:[NSString stringWithFormat:@"https://api.steampowered.com/IAuthenticationService/GetPasswordRSAPublicKey/v1/?account_name=%@", encUser]];

    [[self.httpSession dataTaskWithURL:rsaURL completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        if (err || data.length == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, err ?: LCMHSteamMakeError(LCMHSteamErrorNetwork, @"无法获取 Steam 登录公钥"));
            });
            return;
        }
        NSDictionary *j = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        NSDictionary *r = [j[@"response"] isKindOfClass:NSDictionary.class] ? j[@"response"] : nil;
        NSString *modHex = [r[@"publickey_mod"] isKindOfClass:NSString.class] ? r[@"publickey_mod"] : nil;
        NSString *expHex = [r[@"publickey_exp"] isKindOfClass:NSString.class] ? r[@"publickey_exp"] : nil;
        NSString *tsStr  = [r[@"timestamp"] isKindOfClass:NSString.class] ? r[@"timestamp"] : [r[@"timestamp"] description];
        uint64_t ts = strtoull(tsStr.UTF8String ?: "0", NULL, 10);
        if (modHex.length == 0 || expHex.length == 0 || ts == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, LCMHSteamMakeError(LCMHSteamErrorAuthFailed, @"Steam 账号名无效或接口返回异常"));
            });
            return;
        }

        NSError *rsaErr = nil;
        NSString *encPass = LCMHSteamEncryptPasswordWithRSAHex(password, modHex, expHex, &rsaErr);
        if (!encPass) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, rsaErr); });
            return;
        }

        NSMutableData *dev = [NSMutableData data];
        LCMHPBAppendFieldString(dev, 1, @"LCModHub iOS");
        LCMHPBAppendFieldVarint(dev, 2, 1);

        NSMutableData *pb = [NSMutableData data];
        LCMHPBAppendFieldString(pb, 1, @"LCModHub iOS");
        LCMHPBAppendFieldString(pb, 2, u);
        LCMHPBAppendFieldString(pb, 3, encPass);
        LCMHPBAppendFieldVarint(pb, 4, ts);
        LCMHPBAppendFieldVarint(pb, 5, 1); // remember_login
        LCMHPBAppendFieldVarint(pb, 6, 1); // SteamClient
        LCMHPBAppendFieldVarint(pb, 7, 1); // Persistent
        LCMHPBAppendFieldString(pb, 8, @"Client");
        LCMHPBAppendFieldBytes(pb, 9, dev);

        [self postProtobufToSteamURL:@"https://api.steampowered.com/IAuthenticationService/BeginAuthSessionViaCredentials/v1"
                            protobuf:pb
                          completion:^(NSData *respPB, NSInteger eresult, NSError *postErr) {
            if (postErr || eresult != 1 || respPB.length == 0) {
                NSString *msg = (eresult == 5) ? @"Steam 账号或密码错误，请检查后重试。" :
                                (eresult == 84) ? @"登录尝试过于频繁，请稍后再试或改用手机扫码登录。" :
                                [NSString stringWithFormat:@"Steam 登录失败（错误码 %ld）", (long)eresult];
                completion(nil, postErr ?: LCMHSteamMakeError(LCMHSteamErrorAuthFailed, msg));
                return;
            }
            NSArray<LCMHPBField *> *f = LCMHPBDecode(respPB);
            LCMHSteamCredSession *s = [LCMHSteamCredSession new];
            s.clientId = LCMHPBUInt(f, 1, 0);
            s.requestId = LCMHPBFirst(f, 2).bytesValue ?: [NSData data];
            uint32_t fBits = (uint32_t)LCMHPBUInt(f, 3, 0);
            float interval = 5.0f;
            if (fBits != 0) memcpy(&interval, &fBits, sizeof(float));
            s.pollInterval = (interval >= 2.0f && interval <= 15.0f) ? (NSTimeInterval)interval : 5.0;
            s.steamId64 = LCMHPBUInt(f, 5, 0);

            for (LCMHPBField *cf in f) {
                if (cf.fieldNumber != 4 || !cf.bytesValue) continue;
                NSArray<LCMHPBField *> *ac = LCMHPBDecode(cf.bytesValue);
                uint64_t ctype = LCMHPBUInt(ac, 1, 0);
                NSString *amsg = LCMHPBString(ac, 2);
                if (ctype == 2) { s.requiresEmailCode = YES; if (amsg.length) s.associatedMessage = amsg; }
                else if (ctype == 3) { s.requiresDeviceCode = YES; }
                else if (ctype == 4) { s.requiresDeviceConfirmation = YES; }
            }
            completion(s, nil);
        }];
    }] resume];
}

- (void)submitSteamGuardCode:(NSString *)code
                  forSession:(LCMHSteamCredSession *)session
                 isEmailCode:(BOOL)isEmailCode
                  completion:(void (^)(BOOL, NSError * _Nullable))completion {
    NSString *clean = [code stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (clean.length == 0) {
        completion(NO, LCMHSteamMakeError(LCMHSteamErrorAuthFailed, @"请输入 Steam Guard 验证码"));
        return;
    }
    NSMutableData *pb = [NSMutableData data];
    LCMHPBAppendFieldVarint(pb, 1, session.clientId);
    LCMHPBAppendFieldFixed64(pb, 2, session.steamId64);
    LCMHPBAppendFieldString(pb, 3, clean);
    LCMHPBAppendFieldVarint(pb, 4, isEmailCode ? 2 : 3);

    [self postProtobufToSteamURL:@"https://api.steampowered.com/IAuthenticationService/UpdateAuthSessionWithSteamGuardCode/v1"
                        protobuf:pb
                      completion:^(NSData *respPB, NSInteger eresult, NSError *error) {
        if (error || eresult != 1) {
            NSString *msg = (eresult == 65 || eresult == 88) ? @"Steam Guard 验证码不正确或已过期，请重试。" :
                            [NSString stringWithFormat:@"验证码提交失败（错误码 %ld）", (long)eresult];
            completion(NO, error ?: LCMHSteamMakeError(LCMHSteamErrorAuthFailed, msg));
            return;
        }
        completion(YES, nil);
    }];
}

- (void)pollAuthSessionWithClientId:(uint64_t)clientId
                          requestId:(NSData *)requestId
                         completion:(void (^)(BOOL, NSString * _Nullable, uint64_t, LCMHSteamAccountInfo * _Nullable, NSError * _Nullable))completion {
    NSMutableData *pb = [NSMutableData data];
    LCMHPBAppendFieldVarint(pb, 1, clientId);
    LCMHPBAppendFieldBytes(pb, 2, requestId ?: [NSData data]);

    [self postProtobufToSteamURL:@"https://api.steampowered.com/IAuthenticationService/PollAuthSessionStatus/v1"
                        protobuf:pb
                      completion:^(NSData *respPB, NSInteger eresult, NSError *error) {
        if (error) {
            completion(NO, nil, 0, nil, error);
            return;
        }
        if (eresult != 1) {
            NSString *msg = (eresult == 27) ? @"登录会话已过期，请刷新二维码重新登录。" :
                            [NSString stringWithFormat:@"登录会话已失效（错误码 %ld）", (long)eresult];
            completion(NO, nil, 0, nil, LCMHSteamMakeError(LCMHSteamErrorAuthFailed, msg));
            return;
        }
        NSArray<LCMHPBField *> *f = LCMHPBDecode(respPB ?: [NSData data]);
        uint64_t newCid = LCMHPBUInt(f, 1, 0);
        NSString *newChallenge = LCMHPBString(f, 2);
        NSString *refreshTok = LCMHPBString(f, 3);
        NSString *accName = LCMHPBString(f, 6);

        if (refreshTok.length > 0) {
            uint64_t sid = LCMHSteamExtractSteamIdFromJWT(refreshTok);
            NSString *finalAcc = accName.length > 0 ? accName : [NSString stringWithFormat:@"Steam_%llu", sid];
            [self saveCredentialsAccountName:finalAcc steamId64:sid refreshToken:refreshTok];
            LCMHSteamAccountInfo *info = [LCMHSteamAccountInfo new];
            info.accountName = finalAcc;
            info.steamId64 = sid;
            LCMHLog(@"Steam auth succeeded for account %@ (SteamID %llu)", finalAcc, sid);
            completion(YES, nil, 0, info, nil);
            return;
        }
        completion(NO, newChallenge, newCid, nil, nil);
    }];
}

#pragma mark - Steam Store Search & Workshop Browse

- (void)searchSteamGamesWithKeyword:(NSString *)keyword
                         completion:(void (^)(NSArray<LCMHNexusGameItem *> * _Nullable, NSError * _Nullable))completion {
    NSString *kw = [keyword stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (kw.length == 0) {
        completion(@[], nil);
        return;
    }
    // Also allow typing a raw numeric Steam AppID directly!
    NSCharacterSet *nonDigits = [NSCharacterSet decimalDigitCharacterSet].invertedSet;
    if ([kw rangeOfCharacterFromSet:nonDigits].location == NSNotFound && kw.length >= 2 && kw.length <= 9) {
        NSInteger directAppId = [kw integerValue];
        if (directAppId > 0) {
            LCMHNexusGameItem *g = [LCMHNexusGameItem new];
            g.source = LCMHWorkshopSourceSteamWorkshop;
            g.gameId = directAppId;
            g.domainName = kw;
            g.name = [NSString stringWithFormat:@"Steam AppID %ld（直接绑定）", (long)directAppId];
            completion(@[g], nil);
            return;
        }
    }

    NSString *enc = [kw stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet] ?: @"";
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://store.steampowered.com/api/storesearch/?term=%@&l=schinese&cc=CN", enc]];
    [[self.httpSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        if (err || data.length == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, err ?: LCMHSteamMakeError(LCMHSteamErrorNetwork, @"连接 Steam 商店失败")); });
            return;
        }
        NSDictionary *j = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        NSArray *items = [j[@"items"] isKindOfClass:NSArray.class] ? j[@"items"] : @[];
        NSMutableArray<LCMHNexusGameItem *> *games = [NSMutableArray array];
        for (id obj in items) {
            if (![obj isKindOfClass:NSDictionary.class]) continue;
            NSInteger appId = [obj[@"id"] integerValue];
            NSString *name = [obj[@"name"] isKindOfClass:NSString.class] ? obj[@"name"] : nil;
            if (appId <= 0 || name.length == 0) continue;
            LCMHNexusGameItem *g = [LCMHNexusGameItem new];
            g.source = LCMHWorkshopSourceSteamWorkshop;
            g.gameId = appId;
            g.domainName = [NSString stringWithFormat:@"%ld", (long)appId];
            g.name = name;
            [games addObject:g];
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(games, nil); });
    }] resume];
}

- (void)fetchPublishedFileDetailsForIds:(NSArray<NSString *> *)ids
                          targetAdapter:(LCMHModAdapterType)adapter
                             completion:(void (^)(NSArray<LCMHNexusModItem *> * _Nullable, NSError * _Nullable))completion {
    if (ids.count == 0) {
        completion(@[], nil);
        return;
    }
    NSMutableString *form = [NSMutableString stringWithFormat:@"itemcount=%lu", (unsigned long)ids.count];
    for (NSUInteger i = 0; i < ids.count; i++) {
        [form appendFormat:@"&publishedfileids[%lu]=%@", (unsigned long)i, ids[i]];
    }
    NSURL *url = [NSURL URLWithString:@"https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/"];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    [req setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = [form dataUsingEncoding:NSUTF8StringEncoding];

    [[self.httpSession dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        if (err || data.length == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, err ?: LCMHSteamMakeError(LCMHSteamErrorNetwork, @"拉取 Steam 工坊详情失败")); });
            return;
        }
        NSArray<LCMHNexusModItem *> *mods = LCMHSteamParsePublishedFileDetailsJSON(data, adapter);
        dispatch_async(dispatch_get_main_queue(), ^{ completion(mods, nil); });
    }] resume];
}

- (void)fetchWorkshopItemDetailsById:(uint64_t)publishedFileId
                       targetAdapter:(LCMHModAdapterType)adapter
                          completion:(void (^)(LCMHNexusModItem * _Nullable, NSError * _Nullable))completion {
    if (publishedFileId == 0) {
        completion(nil, LCMHSteamMakeError(LCMHSteamErrorProtocol, @"无效的 Steam 创意工坊 ID"));
        return;
    }
    NSString *idStr = [NSString stringWithFormat:@"%llu", publishedFileId];
    [self fetchPublishedFileDetailsForIds:@[idStr] targetAdapter:adapter completion:^(NSArray<LCMHNexusModItem *> *mods, NSError *error) {
        if (error) { completion(nil, error); return; }
        LCMHNexusModItem *first = mods.firstObject;
        if (!first) {
            completion(nil, LCMHSteamMakeError(LCMHSteamErrorProtocol, [NSString stringWithFormat:@"未找到创意工坊物品 #%llu（可能已下架或设为私密）", publishedFileId]));
            return;
        }
        completion(first, nil);
    }];
}

- (void)fetchWorkshopModsForAppId:(NSInteger)appId
                          keyword:(nullable NSString *)keyword
                         sortMode:(LCMHNexusSortMode)sortMode
                    targetAdapter:(LCMHModAdapterType)adapter
                             page:(NSInteger)page
                       completion:(void (^)(NSArray<LCMHNexusModItem *> * _Nullable, BOOL, BOOL, NSError * _Nullable))completion {
    if (appId <= 0) {
        completion(@[], NO, YES, nil);
        return;
    }
    // Check if the user pasted a direct Workshop URL or numeric Workshop ID into the search box!
    NSString *kw = [keyword stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    uint64_t directId = LCMHSteamExtractPublishedFileIdFromInput(kw);
    if (directId > 0 && page <= 1) {
        [self fetchWorkshopItemDetailsById:directId targetAdapter:adapter completion:^(LCMHNexusModItem *modItem, NSError *error) {
            if (error || !modItem) {
                completion(@[], NO, NO, error);
            } else {
                completion(@[modItem], NO, NO, nil);
            }
        }];
        return;
    }

    NSString *sortStr = (sortMode == LCMHNexusSortDownloads) ? @"totaluniquesubscribers" :
                        (sortMode == LCMHNexusSortUpdated) ? @"mostrecent" : @"trend";
    NSInteger pg = MAX(1, page);
    NSMutableString *urlStr = [NSMutableString stringWithFormat:
                               @"https://steamcommunity.com/workshop/browse/?appid=%ld&browsesort=%@&section=readytouseitems&actualsort=%@&p=%ld&numperpage=24",
                               (long)appId, sortStr, sortStr, (long)pg];
    if (kw.length > 0) {
        NSString *enc = [kw stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet] ?: @"";
        [urlStr appendFormat:@"&searchtext=%@", enc];
    }

    NSURL *url = [NSURL URLWithString:urlStr];
    [[self.httpSession dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        if (err || data.length == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, NO, NO, err ?: LCMHSteamMakeError(LCMHSteamErrorNetwork, @"无法连接 Steam 创意工坊（请检查网络环境）"));
            });
            return;
        }
        NSString *html = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]
                      ?: [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding]
                      ?: @"";
        BOOL unavailable = NO;
        NSArray<NSString *> *ids = LCMHSteamExtractWorkshopIdsFromBrowseHTML(html, &unavailable);
        if (ids.count == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(@[], NO, unavailable, nil);
            });
            return;
        }
        BOOL hasMore = (ids.count >= 20);
        [self fetchPublishedFileDetailsForIds:ids targetAdapter:adapter completion:^(NSArray<LCMHNexusModItem *> *mods, NSError *detErr) {
            if (detErr) {
                completion(nil, NO, NO, detErr);
                return;
            }
            completion(mods ?: @[], hasMore, NO, nil);
        }];
    }] resume];
}

#pragma mark - Steam3 CM WebSocket + SteamPipe Depot Downloader

/// Synchronously performs Steam3 WebSocket logon + fetches depot key (ownership verification), manifest request code, CDN list & auth token.
- (BOOL)performSteam3HandshakesForAppId:(uint32_t)appId
                             manifestId:(uint64_t)manifestId
                              useAccount:(BOOL)useAccount
                            accountName:(nullable NSString *)accountName
                              steamId64:(uint64_t)accountSteamId
                           refreshToken:(nullable NSString *)refreshToken
                                 handle:(LCMHSteamDownloadHandle *)handle
                               progress:(nullable void (^)(NSString *statusText, double fraction))progress
                            depotKeyOut:(NSData * _Nullable * _Nonnull)depotKeyOut
                         manifestCodeOut:(uint64_t *)manifestCodeOut
                          cdnServersOut:(NSArray<LCMHSteamCDNServer *> * _Nullable * _Nonnull)cdnServersOut
                                  error:(NSError ** _Nullable)errorOut {
    void (^report)(NSString *, double) = ^(NSString *txt, double frac) {
        if (!progress) return;
        dispatch_async(dispatch_get_main_queue(), ^{ progress(txt, frac); });
    };

    report(@"正在获取 Steam CM 节点列表…", 0.03);
    NSURL *cmListURL = [NSURL URLWithString:@"https://api.steampowered.com/ISteamDirectory/GetCMListForConnect/v1/?cmtype=websockets&maxcount=12"];
    dispatch_semaphore_t cmSem = dispatch_semaphore_create(0);
    __block NSData *cmListData = nil;
    __block NSError *cmListErr = nil;
    [[self.httpSession dataTaskWithURL:cmListURL completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        cmListData = d; cmListErr = e;
        dispatch_semaphore_signal(cmSem);
    }] resume];
    dispatch_semaphore_wait(cmSem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)));

    if (handle.isCancelled) { if (errorOut) *errorOut = LCMHSteamMakeError(LCMHSteamErrorCancelled, @"已取消下载"); return NO; }
    if (!cmListData) {
        if (errorOut) *errorOut = cmListErr ?: LCMHSteamMakeError(LCMHSteamErrorNetwork, @"无法获取 Steam CM 节点列表，请检查网络。");
        return NO;
    }
    NSDictionary *cmJson = [NSJSONSerialization JSONObjectWithData:cmListData options:0 error:nil];
    NSArray *rawServers = [cmJson[@"response"][@"serverlist"] isKindOfClass:NSArray.class] ? cmJson[@"response"][@"serverlist"] : @[];
    if (rawServers.count == 0) {
        if (errorOut) *errorOut = LCMHSteamMakeError(LCMHSteamErrorNetwork, @"Steam CM 服务器列表为空");
        return NO;
    }

    // Try connecting to CM WebSocket servers with automatic failover
    NSURLSessionConfiguration *wsCfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    wsCfg.timeoutIntervalForRequest = 12.0;
    NSURLSession *wsSession = [NSURLSession sessionWithConfiguration:wsCfg];

    NSURLSessionWebSocketTask *ws = nil;
    uint64_t activeSteamId = useAccount ? accountSteamId : ((1ULL << 56) | (10ULL << 52));
    int32_t sessionId = 0;
    uint32_t cellId = 0;
    NSError *lastConnErr = nil;

    NSUInteger maxTries = MIN((NSUInteger)6, rawServers.count);
    for (NSUInteger idx = 0; idx < maxTries; idx++) {
        if (handle.isCancelled) { [wsSession invalidateAndCancel]; if (errorOut) *errorOut = LCMHSteamMakeError(LCMHSteamErrorCancelled, @"已取消下载"); return NO; }
        NSString *endpoint = [rawServers[idx][@"endpoint"] isKindOfClass:NSString.class] ? rawServers[idx][@"endpoint"] : nil;
        if (endpoint.length == 0) continue;

        report([NSString stringWithFormat:@"正在连接 Steam CM (%lu/%lu)…", (unsigned long)(idx + 1), (unsigned long)maxTries], 0.06);
        NSURL *wsURL = [NSURL URLWithString:[NSString stringWithFormat:@"wss://%@/cmsocket/", endpoint]];
        NSURLSessionWebSocketTask *cand = [wsSession webSocketTaskWithURL:wsURL];
        cand.maximumMessageSize = 16 * 1024 * 1024;
        [cand resume];

        // Build ClientLogon (5514)
        NSMutableData *lhdr = [NSMutableData data];
        LCMHPBAppendFieldFixed64(lhdr, 1, activeSteamId);
        LCMHPBAppendFieldVarint(lhdr, 2, 0);
        NSMutableData *lbody = [NSMutableData data];
        LCMHPBAppendFieldVarint(lbody, 1, 65580);
        if (useAccount) {
            LCMHPBAppendFieldString(lbody, 50, accountName ?: @"");
            LCMHPBAppendFieldVarint(lbody, 104, 1);
            LCMHPBAppendFieldString(lbody, 108, refreshToken ?: @"");
        }
        NSData *logonPkt = LCMHSteamPackCMPacket(kLCMHSteamEMsgClientLogon, lhdr, lbody);

        dispatch_semaphore_t sendSem = dispatch_semaphore_create(0);
        __block NSError *sendErr = nil;
        [cand sendMessage:[[NSURLSessionWebSocketMessage alloc] initWithData:logonPkt] completionHandler:^(NSError *e) {
            sendErr = e;
            dispatch_semaphore_signal(sendSem);
        }];
        if (dispatch_semaphore_wait(sendSem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8 * NSEC_PER_SEC))) != 0 || sendErr) {
            lastConnErr = sendErr ?: LCMHSteamMakeError(LCMHSteamErrorNetwork, @"Steam CM 握手超时");
            [cand cancelWithCloseCode:NSURLSessionWebSocketCloseCodeGoingAway reason:nil];
            continue;
        }

        // Wait for ClientLogOnResponse (751)
        BOOL loggedOn = NO;
        BOOL authFatal = NO;
        for (int tries = 0; tries < 10 && !loggedOn && !authFatal; tries++) {
            dispatch_semaphore_t rSem = dispatch_semaphore_create(0);
            __block NSData *msgData = nil;
            __block NSError *rErr = nil;
            [cand receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *m, NSError *e) {
                if (m.type == NSURLSessionWebSocketMessageTypeData) msgData = m.data;
                rErr = e;
                dispatch_semaphore_signal(rSem);
            }];
            if (dispatch_semaphore_wait(rSem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8 * NSEC_PER_SEC))) != 0 || rErr || !msgData) {
                lastConnErr = rErr ?: LCMHSteamMakeError(LCMHSteamErrorNetwork, @"等待 Steam 登录响应超时");
                break;
            }
            for (NSDictionary *p in LCMHSteamUnpackCMPacket(msgData)) {
                if ([p[@"emsg"] unsignedIntValue] == kLCMHSteamEMsgClientLogOnResponse) {
                    NSArray<LCMHPBField *> *hf = LCMHPBDecode(p[@"header"]);
                    NSArray<LCMHPBField *> *bf = LCMHPBDecode(p[@"body"]);
                    uint64_t er = LCMHPBUInt(bf, 1, 0);
                    if (er == 1) {
                        activeSteamId = LCMHPBUInt(hf, 1, activeSteamId);
                        sessionId = (int32_t)LCMHPBUInt(hf, 2, 0);
                        cellId = (uint32_t)LCMHPBUInt(bf, 7, 0);
                        loggedOn = YES;
                    } else {
                        authFatal = YES;
                        NSString *msg = useAccount
                            ? [NSString stringWithFormat:@"Steam 登录凭证已失效或被拒绝（错误码 %llu），请在「Steam 账号」中重新登录后重试。", er]
                            : [NSString stringWithFormat:@"Steam 匿名连接被拒绝（错误码 %llu）。", er];
                        lastConnErr = LCMHSteamMakeError(LCMHSteamErrorAuthFailed, msg);
                    }
                    break;
                }
            }
        }

        if (loggedOn) {
            ws = cand;
            break;
        }
        [cand cancelWithCloseCode:NSURLSessionWebSocketCloseCodeGoingAway reason:nil];
        if (authFatal) break;
    }

    if (!ws) {
        [wsSession invalidateAndCancel];
        if (errorOut) *errorOut = lastConnErr ?: LCMHSteamMakeError(LCMHSteamErrorNetwork, @"无法连接任何 Steam CM 服务器");
        return NO;
    }

    report(useAccount ? @"正在向 Steam 服务器校验正版游戏权限与解密密钥…" : @"正在请求 Steam 工坊密钥与节点信息…", 0.14);

    // Helper block to send a job packet synchronously
    void (^sendCM)(uint32_t, uint64_t, NSString * _Nullable, NSData *) = ^(uint32_t emsg, uint64_t jobId, NSString *targetName, NSData *bodyPB) {
        NSMutableData *hp = [NSMutableData data];
        LCMHPBAppendFieldFixed64(hp, 1, activeSteamId);
        LCMHPBAppendFieldVarint(hp, 2, (uint64_t)(uint32_t)sessionId);
        LCMHPBAppendFieldFixed64(hp, 10, jobId);
        if (targetName.length > 0) LCMHPBAppendFieldString(hp, 12, targetName);
        NSData *pkt = LCMHSteamPackCMPacket(emsg, hp, bodyPB);
        dispatch_semaphore_t s = dispatch_semaphore_create(0);
        [ws sendMessage:[[NSURLSessionWebSocketMessage alloc] initWithData:pkt] completionHandler:^(NSError *e) { dispatch_semaphore_signal(s); }];
        dispatch_semaphore_wait(s, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5 * NSEC_PER_SEC)));
    };

    // Job 1001: ClientGetDepotDecryptionKey (Ownership verification!)
    NSMutableData *keyBody = [NSMutableData data];
    LCMHPBAppendFieldVarint(keyBody, 1, appId);
    LCMHPBAppendFieldVarint(keyBody, 2, appId);
    sendCM(kLCMHSteamEMsgClientGetDepotDecryptionKey, 1001, nil, keyBody);

    // Job 1002: ContentServerDirectory.GetManifestRequestCode#1
    NSMutableData *mrcBody = [NSMutableData data];
    LCMHPBAppendFieldVarint(mrcBody, 1, appId);
    LCMHPBAppendFieldVarint(mrcBody, 2, appId);
    LCMHPBAppendFieldVarint(mrcBody, 3, manifestId);
    LCMHPBAppendFieldString(mrcBody, 4, @"public");
    sendCM(kLCMHSteamEMsgServiceMethodCallFromClient, 1002, @"ContentServerDirectory.GetManifestRequestCode#1", mrcBody);

    // Job 1003: Local cell CDN servers
    NSMutableData *cdnLocal = [NSMutableData data];
    LCMHPBAppendFieldVarint(cdnLocal, 1, cellId);
    LCMHPBAppendFieldVarint(cdnLocal, 2, 10);
    sendCM(kLCMHSteamEMsgServiceMethodCallFromClient, 1003, @"ContentServerDirectory.GetServersForSteamPipe#1", cdnLocal);

    // Job 1004: Global HTTPS SteamCache fallback (cell_id = 1)
    NSMutableData *cdnGlobal = [NSMutableData data];
    LCMHPBAppendFieldVarint(cdnGlobal, 1, 1);
    LCMHPBAppendFieldVarint(cdnGlobal, 2, 6);
    sendCM(kLCMHSteamEMsgServiceMethodCallFromClient, 1004, @"ContentServerDirectory.GetServersForSteamPipe#1", cdnGlobal);

    NSData *depotKey = nil;
    int32_t depotKeyResult = 0;
    uint64_t mrc = 0;
    NSMutableArray<LCMHSteamCDNServer *> *localServers = [NSMutableArray array];
    NSMutableArray<LCMHSteamCDNServer *> *globalServers = [NSMutableArray array];
    BOOL gotKey = NO, gotMRC = NO, gotLocal = NO, gotGlobal = NO;

    NSArray<LCMHSteamCDNServer *> *(^parseServers)(NSData *) = ^(NSData *bpb) {
        NSMutableArray<LCMHSteamCDNServer *> *arr = [NSMutableArray array];
        for (LCMHPBField *sf in LCMHPBDecode(bpb)) {
            if (sf.fieldNumber != 1 || !sf.bytesValue) continue;
            NSArray<LCMHPBField *> *f = LCMHPBDecode(sf.bytesValue);
            NSString *tp = LCMHPBString(f, 1) ?: @"";
            NSString *hs = LCMHPBString(f, 8) ?: @"";
            NSString *vhs = LCMHPBString(f, 9) ?: hs;
            NSString *httpsSup = LCMHPBString(f, 12) ?: @"";
            if (hs.length == 0) continue;
            if (![tp isEqualToString:@"SteamCache"] && ![tp isEqualToString:@"CDN"]) continue;
            LCMHSteamCDNServer *srv = [LCMHSteamCDNServer new];
            srv.type = tp;
            srv.host = hs;
            srv.vhost = vhs.length ? vhs : hs;
            srv.httpsSupport = httpsSup;
            srv.authToken = @"";
            [arr addObject:srv];
        }
        return arr;
    };

    for (int loop = 0; loop < 40 && !(gotKey && gotMRC && gotLocal && gotGlobal); loop++) {
        if (handle.isCancelled) break;
        dispatch_semaphore_t rSem = dispatch_semaphore_create(0);
        __block NSData *msgData = nil;
        __block NSError *rErr = nil;
        [ws receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *m, NSError *e) {
            if (m.type == NSURLSessionWebSocketMessageTypeData) msgData = m.data;
            rErr = e;
            dispatch_semaphore_signal(rSem);
        }];
        if (dispatch_semaphore_wait(rSem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10 * NSEC_PER_SEC))) != 0 || rErr || !msgData) {
            break;
        }
        for (NSDictionary *p in LCMHSteamUnpackCMPacket(msgData)) {
            NSArray<LCMHPBField *> *hf = LCMHPBDecode(p[@"header"]);
            uint64_t jid = LCMHPBUInt(hf, 11, 0);
            NSData *bpb = p[@"body"];
            if (jid == 1001) {
                NSArray<LCMHPBField *> *bf = LCMHPBDecode(bpb);
                depotKeyResult = (int32_t)LCMHPBUInt(bf, 1, 0);
                depotKey = LCMHPBFirst(bf, 3).bytesValue;
                gotKey = YES;
            } else if (jid == 1002) {
                NSArray<LCMHPBField *> *bf = LCMHPBDecode(bpb);
                mrc = LCMHPBUInt(bf, 1, 0);
                gotMRC = YES;
            } else if (jid == 1003) {
                [localServers addObjectsFromArray:parseServers(bpb)];
                gotLocal = YES;
            } else if (jid == 1004) {
                [globalServers addObjectsFromArray:parseServers(bpb)];
                gotGlobal = YES;
            }
        }
    }

    if (handle.isCancelled) {
        [ws cancelWithCloseCode:NSURLSessionWebSocketCloseCodeNormalClosure reason:nil];
        [wsSession invalidateAndCancel];
        if (errorOut) *errorOut = LCMHSteamMakeError(LCMHSteamErrorCancelled, @"已取消下载");
        return NO;
    }

    // Strict ownership check result from Valve's server!
    if (!gotKey || depotKeyResult != 1 || depotKey.length != 32) {
        [ws cancelWithCloseCode:NSURLSessionWebSocketCloseCodeNormalClosure reason:nil];
        [wsSession invalidateAndCancel];
        NSString *msg = useAccount
            ? [NSString stringWithFormat:@"Steam 正版授权校验未通过：\n当前登录的 Steam 账号（%@）未拥有该正版游戏（AppID %u），Steam 官方服务器拒绝下发工坊解密密钥（错误码 %d），无法下载。\n\n请切换已购买对应正版游戏的 Steam 账号后再试。", accountName ?: @"", appId, depotKeyResult]
            : [NSString stringWithFormat:@"该游戏（AppID %u）的 Steam 创意工坊未对匿名访客开放（错误码 %d），必须登录已购买对应正版游戏的 Steam 账号才能下载。\n\n若没有对应的正版 Steam 账号，将无法从 Steam 创意工坊下载该 Mod。", appId, depotKeyResult];
        if (errorOut) *errorOut = LCMHSteamMakeError(LCMHSteamErrorNoGameLicense, msg);
        return NO;
    }

    if (!gotMRC || mrc == 0) {
        [ws cancelWithCloseCode:NSURLSessionWebSocketCloseCodeNormalClosure reason:nil];
        [wsSession invalidateAndCancel];
        if (errorOut) *errorOut = LCMHSteamMakeError(LCMHSteamErrorNoGameLicense, @"无法获取该工坊物品的 Manifest 授权码（可能需要拥有正版游戏账号或该物品已更新）。");
        return NO;
    }

    // Request CDNAuthToken for top local servers (required by China CDN nodes like st.dl.eccdnx.com / xz.pphimalayanrt.com)
    NSUInteger authCount = MIN((NSUInteger)3, localServers.count);
    for (NSUInteger i = 0; i < authCount; i++) {
        LCMHSteamCDNServer *srv = localServers[i];
        NSMutableData *tb = [NSMutableData data];
        LCMHPBAppendFieldVarint(tb, 1, appId);
        LCMHPBAppendFieldString(tb, 2, srv.vhost);
        LCMHPBAppendFieldVarint(tb, 3, appId);
        sendCM(kLCMHSteamEMsgServiceMethodCallFromClient, 2000 + i, @"ContentServerDirectory.GetCDNAuthToken#1", tb);
    }
    NSUInteger authDone = 0;
    for (int loop = 0; loop < 15 && authDone < authCount; loop++) {
        dispatch_semaphore_t rSem = dispatch_semaphore_create(0);
        __block NSData *msgData = nil;
        [ws receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *m, NSError *e) {
            if (m.type == NSURLSessionWebSocketMessageTypeData) msgData = m.data;
            dispatch_semaphore_signal(rSem);
        }];
        if (dispatch_semaphore_wait(rSem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4 * NSEC_PER_SEC))) != 0 || !msgData) break;
        for (NSDictionary *p in LCMHSteamUnpackCMPacket(msgData)) {
            uint64_t jid = LCMHPBUInt(LCMHPBDecode(p[@"header"]), 11, 0);
            if (jid >= 2000 && jid < 2000 + authCount) {
                NSString *tok = LCMHPBString(LCMHPBDecode(p[@"body"]), 1) ?: @"";
                localServers[(NSUInteger)(jid - 2000)].authToken = tok;
                authDone++;
            }
        }
    }

    [ws cancelWithCloseCode:NSURLSessionWebSocketCloseCodeNormalClosure reason:nil];
    [wsSession invalidateAndCancel];

    // Order candidate CDN servers: prefer HTTPS global/local SteamCache first, then token-authenticated local CN CDNs
    NSMutableArray<LCMHSteamCDNServer *> *ordered = [NSMutableArray array];
    for (LCMHSteamCDNServer *s in localServers) {
        if (s.authToken.length > 0 || ![s.httpsSupport isEqualToString:@"unavailable"]) [ordered addObject:s];
    }
    for (LCMHSteamCDNServer *s in globalServers) {
        [ordered addObject:s];
    }
    if (ordered.count == 0) {
        if (errorOut) *errorOut = LCMHSteamMakeError(LCMHSteamErrorNetwork, @"未获取到可用的 SteamPipe CDN 下载服务器");
        return NO;
    }

    *depotKeyOut = depotKey;
    *manifestCodeOut = mrc;
    *cdnServersOut = ordered;
    return YES;
}

- (NSData * _Nullable)syncFetchCDNPath:(NSString *)relPath
                               servers:(NSArray<LCMHSteamCDNServer *> *)servers
                         preferredIdx:(NSUInteger *)preferredIdx
                               session:(NSURLSession *)session
                                handle:(LCMHSteamDownloadHandle *)handle
                                 error:(NSError ** _Nullable)errorOut {
    NSUInteger count = servers.count;
    NSUInteger start = preferredIdx ? (*preferredIdx % count) : 0;
    NSError *lastErr = nil;

    for (NSUInteger attempt = 0; attempt < MIN(count, (NSUInteger)5); attempt++) {
        if (handle.isCancelled) {
            if (errorOut) *errorOut = LCMHSteamMakeError(LCMHSteamErrorCancelled, @"已取消下载");
            return nil;
        }
        NSUInteger idx = (start + attempt) % count;
        LCMHSteamCDNServer *srv = servers[idx];
        NSString *urlStr = [NSString stringWithFormat:@"%@://%@%@%@", srv.scheme, srv.host, relPath, srv.authToken ?: @""];
        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlStr]];
        [req setValue:srv.vhost forHTTPHeaderField:@"Host"];
        [req setValue:@"Valve/Steam HTTP Client 1.0" forHTTPHeaderField:@"User-Agent"];

        dispatch_semaphore_t sem = dispatch_semaphore_create(0);
        __block NSData *outData = nil;
        __block NSInteger status = 0;
        __block NSError *netErr = nil;
        [[session dataTaskWithRequest:req completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
            outData = d;
            netErr = e;
            status = [r isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)r).statusCode : 0;
            dispatch_semaphore_signal(sem);
        }] resume];
        dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(30 * NSEC_PER_SEC)));

        if (!netErr && status == 200 && outData.length > 0) {
            if (preferredIdx) *preferredIdx = idx;
            return outData;
        }
        lastErr = netErr ?: LCMHSteamMakeError(LCMHSteamErrorNetwork, [NSString stringWithFormat:@"Steam CDN %@ 返回 HTTP %ld", srv.host, (long)status]);
    }
    if (errorOut) *errorOut = lastErr;
    return nil;
}

- (LCMHSteamDownloadHandle *)downloadWorkshopItem:(LCMHNexusModItem *)modItem
                           allowAnonymousFallback:(BOOL)allowAnonymous
                                         progress:(nullable void (^)(NSString *, double))progress
                                       completion:(void (^)(NSURL * _Nullable, NSError * _Nullable))completion {
    LCMHSteamDownloadHandle *handle = [LCMHSteamDownloadHandle new];
    void (^report)(NSString *, double) = ^(NSString *txt, double frac) {
        if (!progress) return;
        dispatch_async(dispatch_get_main_queue(), ^{ progress(txt, frac); });
    };
    void (^finish)(NSURL * _Nullable, NSError * _Nullable) = ^(NSURL *u, NSError *e) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(u, e); });
    };

    // Case 1: Legacy Steam UGC direct file_url (Valve populates file_url for legacy UGC even when hcontent_file is also set)
    if (modItem.directDownloadUrl.length > 0) {
        NSURL *u = [NSURL URLWithString:modItem.directDownloadUrl];
        if (u) {
            report(@"正在通过 Steam 官方直链下载…", 0.15);
            NSURLSessionDownloadTask *dt = [self.httpSession downloadTaskWithURL:u completionHandler:^(NSURL *loc, NSURLResponse *r, NSError *e) {
                if (handle.isCancelled) { finish(nil, LCMHSteamMakeError(LCMHSteamErrorCancelled, @"已取消下载")); return; }
                if (e || !loc) { finish(nil, e ?: LCMHSteamMakeError(LCMHSteamErrorNetwork, @"Steam 直链下载失败")); return; }
                NSString *fname = [NSString stringWithFormat:@"steam_%llu_%@.zip", modItem.steamPublishedFileId, [NSUUID.UUID.UUIDString substringToIndex:6]];
                NSURL *dest = [LCMHDownloadsDirectoryURL() URLByAppendingPathComponent:fname];
                [NSFileManager.defaultManager removeItemAtURL:dest error:nil];
                NSError *mvErr = nil;
                BOOL ok = [NSFileManager.defaultManager moveItemAtURL:loc toURL:dest error:&mvErr];
                finish(ok ? dest : nil, ok ? nil : mvErr);
            }];
            handle.onCancelBlock = ^{ [dt cancel]; };
            [dt resume];
            return handle;
        }
    }

    // Case 2: Modern SteamPipe Depot UGC
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        if (modItem.steamHContentId == 0 || modItem.gameId <= 0) {
            finish(nil, LCMHSteamMakeError(LCMHSteamErrorProtocol, @"该创意工坊物品缺少 SteamPipe Manifest 信息，无法下载。"));
            return;
        }

        __block NSString *accName = nil;
        __block uint64_t accSid = 0;
        __block NSString *refTok = nil;
        dispatch_sync(self.authLockQueue, ^{
            accName = self.cachedAccountName;
            accSid = self.cachedSteamId64;
            refTok = self.cachedRefreshToken;
        });

        BOOL useAccount = (accName.length > 0 && refTok.length > 0 && accSid > 0);
        if (!useAccount && !allowAnonymous) {
            finish(nil, LCMHSteamMakeError(LCMHSteamErrorNotLoggedIn, @"请先登录已拥有该正版游戏的 Steam 账号。没有对应正版游戏账号将无法从 Steam 创意工坊下载。"));
            return;
        }

        NSData *depotKey = nil;
        uint64_t mrc = 0;
        NSArray<LCMHSteamCDNServer *> *cdnServers = nil;
        NSError *hsErr = nil;
        BOOL hsOK = [self performSteam3HandshakesForAppId:(uint32_t)modItem.gameId
                                               manifestId:modItem.steamHContentId
                                               useAccount:useAccount
                                              accountName:accName
                                                steamId64:accSid
                                             refreshToken:refTok
                                                   handle:handle
                                                 progress:progress
                                              depotKeyOut:&depotKey
                                          manifestCodeOut:&mrc
                                            cdnServersOut:&cdnServers
                                                    error:&hsErr];
        if (!hsOK) {
            finish(nil, hsErr);
            return;
        }

        NSURLSessionConfiguration *dlCfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        dlCfg.timeoutIntervalForRequest = 25.0;
        dlCfg.timeoutIntervalForResource = 120.0;
        dlCfg.HTTPMaximumConnectionsPerHost = 8;
        NSURLSession *cdnSession = [NSURLSession sessionWithConfiguration:dlCfg];
        handle.onCancelBlock = ^{ [cdnSession invalidateAndCancel]; };

        report(@"正版校验通过！正在下载工坊清单 (Manifest)…", 0.22);
        NSUInteger prefIdx = 0;
        NSString *mPath = [NSString stringWithFormat:@"/depot/%ld/manifest/%llu/5/%llu", (long)modItem.gameId, modItem.steamHContentId, mrc];
        NSError *mErr = nil;
        NSData *rawManifest = [self syncFetchCDNPath:mPath servers:cdnServers preferredIdx:&prefIdx session:cdnSession handle:handle error:&mErr];
        if (!rawManifest) {
            [cdnSession invalidateAndCancel];
            finish(nil, mErr ?: LCMHSteamMakeError(LCMHSteamErrorNetwork, @"下载 Steam Manifest 失败"));
            return;
        }

        NSArray<LCMHSteamManifestFile *> *files = LCMHSteamParseContentManifest(rawManifest, depotKey, &mErr);
        if (!files || files.count == 0) {
            [cdnSession invalidateAndCancel];
            finish(nil, mErr ?: LCMHSteamMakeError(LCMHSteamErrorProtocol, @"解析 Steam Manifest 失败或清单为空"));
            return;
        }

        // Count total chunks & prepare target folder
        NSUInteger totalChunks = 0;
        uint64_t totalOrigBytes = 0;
        for (LCMHSteamManifestFile *f in files) {
            if (!f.isDirectory) {
                totalChunks += f.chunks.count;
                totalOrigBytes += f.fileSize;
            }
        }

        NSString *safeTitle = LCMHSanitizeIdentifier(modItem.name.length ? modItem.name : [NSString stringWithFormat:@"ws_%llu", modItem.steamPublishedFileId]);
        if (safeTitle.length > 48) safeTitle = [safeTitle substringToIndex:48];
        NSString *rootName = [NSString stringWithFormat:@"steam_%llu_%@_%@",
                              modItem.steamPublishedFileId, safeTitle, [NSUUID.UUID.UUIDString substringToIndex:6]];
        NSURL *stagingDir = [LCMHDownloadsDirectoryURL() URLByAppendingPathComponent:rootName isDirectory:YES];
        NSFileManager *fm = NSFileManager.defaultManager;
        [fm removeItemAtURL:stagingDir error:nil];
        [fm createDirectoryAtURL:stagingDir withIntermediateDirectories:YES attributes:nil error:nil];

        // Create directories & empty files first
        for (LCMHSteamManifestFile *f in files) {
            NSURL *dst = [stagingDir URLByAppendingPathComponent:f.relativePath];
            if (f.isDirectory) {
                [fm createDirectoryAtURL:dst withIntermediateDirectories:YES attributes:nil error:nil];
            } else {
                [fm createDirectoryAtURL:dst.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
                if (f.chunks.count == 0) {
                    [[NSData data] writeToURL:dst atomically:YES];
                }
            }
        }

        // Download & assemble chunks with bounded concurrency
        NSUInteger maxConns = MAX((NSUInteger)2, MIN((NSUInteger)8, [LCMHModManager sharedManager].downloaderMaxConnections));
        dispatch_semaphore_t concSem = dispatch_semaphore_create((long)maxConns);
        dispatch_group_t grp = dispatch_group_create();
        dispatch_queue_t errQueue = dispatch_queue_create("com.lcmodhub.steam.dlerr", DISPATCH_QUEUE_SERIAL);
        __block NSError *chunkError = nil;
        __block _Atomic(NSUInteger) doneChunks = 0;
        __block _Atomic(uint64_t) doneBytes = 0;
        NSUInteger lockedPrefIdx = prefIdx;

        for (LCMHSteamManifestFile *f in files) {
            if (f.isDirectory || f.chunks.count == 0) continue;
            if (handle.isCancelled) break;
            __block BOOL hasErr = NO;
            dispatch_sync(errQueue, ^{ hasErr = (chunkError != nil); });
            if (hasErr) break;

            NSURL *dstFileURL = [stagingDir URLByAppendingPathComponent:f.relativePath];
            // Pre-create file for random-offset writes
            [[NSData data] writeToURL:dstFileURL atomically:YES];

            for (LCMHSteamManifestChunk *ch in f.chunks) {
                dispatch_semaphore_wait(concSem, DISPATCH_TIME_FOREVER);
                dispatch_group_enter(grp);
                dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
                    @autoreleasepool {
                        __block BOOL abortNow = handle.isCancelled;
                        if (!abortNow) {
                            dispatch_sync(errQueue, ^{ if (chunkError) abortNow = YES; });
                        }
                        if (!abortNow) {
                            NSString *hexSha = LCMHHexStringFromData(ch.sha1);
                            NSString *cPath = [NSString stringWithFormat:@"/depot/%ld/chunk/%@", (long)modItem.gameId, hexSha];
                            NSUInteger localPref = lockedPrefIdx;
                            NSError *localErr = nil;
                            NSData *encChunk = [self syncFetchCDNPath:cPath servers:cdnServers preferredIdx:&localPref session:cdnSession handle:handle error:&localErr];
                            NSData *decChunk = encChunk ? LCMHSteamSymmetricDecrypt(encChunk, depotKey, &localErr) : nil;
                            NSData *plainChunk = decChunk ? LCMHSteamDecompressChunkPayload(decChunk, ch.cbOriginal, &localErr) : nil;

                            if (!plainChunk) {
                                dispatch_sync(errQueue, ^{
                                    if (!chunkError) chunkError = localErr ?: LCMHSteamMakeError(LCMHSteamErrorProtocol, @"分块解密或解压失败");
                                });
                            } else {
                                // Write at exact offset
                                dispatch_sync(errQueue, ^{
                                    if (chunkError) return;
                                    NSFileHandle *fh = [NSFileHandle fileHandleForWritingToURL:dstFileURL error:nil];
                                    if (!fh) {
                                        chunkError = LCMHSteamMakeError(LCMHSteamErrorProtocol, [NSString stringWithFormat:@"无法写入文件：%@", f.relativePath]);
                                        return;
                                    }
                                    @try {
                                        [fh seekToFileOffset:ch.offset];
                                        [fh writeData:plainChunk];
                                    } @catch (NSException *ex) {
                                        chunkError = LCMHSteamMakeError(LCMHSteamErrorProtocol, ex.reason ?: @"写入文件失败");
                                    } @finally {
                                        [fh closeFile];
                                    }
                                });
                                NSUInteger dc = atomic_fetch_add(&doneChunks, 1) + 1;
                                uint64_t db = atomic_fetch_add(&doneBytes, (uint64_t)plainChunk.length) + (uint64_t)plainChunk.length;
                                double frac = 0.25 + 0.72 * ((double)dc / (double)MAX((NSUInteger)1, totalChunks));
                                NSString *st = [NSString stringWithFormat:@"正在下载并解密 Steam 工坊文件 (%lu/%lu · %@ / %@)…",
                                                (unsigned long)dc, (unsigned long)totalChunks,
                                                LCMHFormatBytes(db), LCMHFormatBytes(totalOrigBytes)];
                                report(st, frac);
                            }
                        }
                        dispatch_semaphore_signal(concSem);
                        dispatch_group_leave(grp);
                    }
                });
            }
        }

        dispatch_group_wait(grp, DISPATCH_TIME_FOREVER);
        [cdnSession invalidateAndCancel];

        if (handle.isCancelled) {
            [fm removeItemAtURL:stagingDir error:nil];
            finish(nil, LCMHSteamMakeError(LCMHSteamErrorCancelled, @"已取消下载"));
            return;
        }
        if (chunkError) {
            [fm removeItemAtURL:stagingDir error:nil];
            finish(nil, chunkError);
            return;
        }

        report(@"Steam 创意工坊下载与解密完成，正在导入游戏…", 0.99);
        finish(stagingDir, nil);
    });

    return handle;
}

@end
