#import <Foundation/Foundation.h>
#import "../Sources/LCMHCommon.h"
#import "../Sources/LCMHZipArchive.h"
#import "../Sources/LCMHREEngineConverter.h"
#import <zlib.h>
#include <assert.h>
#include <stdio.h>
#include <string.h>

static inline uint16_t t_rd16(const uint8_t *p) { return (uint16_t)p[0] | ((uint16_t)p[1] << 8); }
static inline uint32_t t_rd32(const uint8_t *p) { return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24); }
static inline uint64_t t_rd64(const uint8_t *p) { return (uint64_t)t_rd32(p) | ((uint64_t)t_rd32(p + 4) << 32); }
static inline void t_wr16(uint8_t *p, uint16_t v) { p[0] = (uint8_t)(v & 0xFF); p[1] = (uint8_t)((v >> 8) & 0xFF); }
static inline void t_wr32(uint8_t *p, uint32_t v) { p[0] = (uint8_t)(v & 0xFF); p[1] = (uint8_t)((v >> 8) & 0xFF); p[2] = (uint8_t)((v >> 16) & 0xFF); p[3] = (uint8_t)((v >> 24) & 0xFF); }
static inline void t_wr64(uint8_t *p, uint64_t v) { t_wr32(p, (uint32_t)v); t_wr32(p + 4, (uint32_t)(v >> 32)); }
static inline uint32_t t_ruD(uint32_t a, uint32_t b) { return (a + b - 1U) / b; }

static NSData *BuildSyntheticPCTex28(uint16_t w, uint16_t h, uint32_t fmt, uint32_t blockW, uint32_t blockH, uint32_t blockBytes, uint32_t imgCount, uint32_t mipCount) {
    size_t totalMips = (size_t)imgCount * mipCount;
    size_t headerLen = 0x28 + totalMips * 16;
    NSMutableData *out = [NSMutableData dataWithLength:headerLen];
    uint8_t *hdr = (uint8_t *)out.mutableBytes;
    memcpy(hdr, "TEX\0", 4);
    t_wr32(hdr + 4, 28);
    t_wr16(hdr + 8, w);
    t_wr16(hdr + 10, h);
    t_wr16(hdr + 12, 1);
    t_wr16(hdr + 14, (uint16_t)((mipCount << 12) | (imgCount & 0x3FF)));
    t_wr32(hdr + 16, fmt);
    t_wr32(hdr + 20, (uint32_t)-1); // PC linear

    NSMutableData *payloads = [NSMutableData data];
    uint64_t off = headerLen;
    uint32_t seed = 0x13579BDFU;

    for (uint32_t img = 0; img < imgCount; img++) {
        for (uint32_t m = 0; m < mipCount; m++) {
            uint32_t mw = t_ruD(w, 1U << m);
            uint32_t mh = t_ruD(h, 1U << m);
            uint32_t bx = t_ruD(mw, blockW);
            uint32_t by = t_ruD(mh, blockH);
            uint32_t rowBytes = bx * blockBytes;
            uint32_t mipBytes = rowBytes * by;

            NSMutableData *mipBuf = [NSMutableData dataWithLength:mipBytes];
            uint8_t *p = (uint8_t *)mipBuf.mutableBytes;
            for (uint32_t i = 0; i < mipBytes; i++) {
                seed = seed * 1664525U + 1013904223U;
                p[i] = (uint8_t)((seed >> 24) | 1U); // Non-zero deterministic pattern
            }

            size_t idx = (size_t)img * mipCount + m;
            uint8_t *mhPtr = (uint8_t *)out.mutableBytes + 0x28 + idx * 16;
            t_wr64(mhPtr + 0, off);
            t_wr32(mhPtr + 8, rowBytes);
            t_wr32(mhPtr + 12, mipBytes);

            [payloads appendData:mipBuf];
            off += mipBytes;
        }
    }
    [out appendData:payloads];
    return out;
}

static void TestTex28Roundtrip(const char *label, uint16_t w, uint16_t h, uint32_t fmt, uint32_t bw, uint32_t bh, uint32_t bb, uint32_t imgs, uint32_t mips) {
    NSData *pc = BuildSyntheticPCTex28(w, h, fmt, bw, bh, bb, imgs, mips);
    BOOL alreadySwiz = YES;
    NSError *err = nil;
    NSData *sw = LCMHConvertPCTex28ToSwitch(pc, &alreadySwiz, &err);
    assert(sw != nil && err == nil);
    assert(!alreadySwiz);

    const uint8_t *swB = (const uint8_t *)sw.bytes;
    assert(memcmp(swB, "TEX\0", 4) == 0);
    assert(t_rd32(swB + 4) == 28);
    assert((int32_t)t_rd32(swB + 20) == 1); // Switch swizzleControl == 1
    assert(t_rd16(swB + 0x24) == 7);        // SEVEN == 7
    assert(t_rd16(swB + 0x26) == 1);        // ONE_1 == 1

    // Re-running on already Switch texture must be pass-through
    BOOL already2 = NO;
    NSData *sw2 = LCMHConvertPCTex28ToSwitch(sw, &already2, &err);
    assert(sw2 != nil && already2 == YES);
    assert([sw2 isEqualToData:sw]);

    // Inverse deswizzle must recover BIT-EXACT PC linear .tex.28!
    NSData *back = LCMHDeswizzleSwitchTex28(sw, &err);
    assert(back != nil && err == nil);
    assert([back isEqualToData:pc]);
    printf("  [PASS] .tex.28 PC<->Switch bit-exact roundtrip: %s (%ux%u, imgs=%u, mips=%u)\n", label, w, h, imgs, mips);
}

static void TestPathSecurityAndZip(NSURL *tmpDir) {
    assert(LCMHIsSafeRelativePath(@"natives/NSW/player/test.tex.28"));
    assert(!LCMHIsSafeRelativePath(@"../escape.txt"));
    assert(!LCMHIsSafeRelativePath(@"/etc/passwd"));
    assert(!LCMHIsSafeRelativePath(@"a/../../b"));
    assert(!LCMHIsSafeRelativePath(@"C:/Windows/win.ini"));
    assert([LCMHNormalizeSafeRelativePath(@"natives\\STM\\a.tex.28") isEqualToString:@"natives/STM/a.tex.28"]);
    assert(LCMHNormalizeSafeRelativePath(@"../bad/path") == nil);

    NSURL *zipURL = [tmpDir URLByAppendingPathComponent:@"sample_mod.zip"];
    NSError *err = nil;
    NSData *payload = [@"hello-lcmodhub-zip-data-1234567890-repeated-repeated-repeated" dataUsingEncoding:NSUTF8StringEncoding];
    BOOL ok = [LCMHZipArchive createZipAtURL:zipURL fromEntries:@{
        @"natives/STM/test.txt": payload,
        @"nested/sub/file.bin": [NSData dataWithBytes:"ABCD" length:4]
    } error:&err];
    assert(ok && err == nil);
    assert(LCMHDetectArchiveFormatAtURL(zipURL) == LCMHArchiveFormatZIP);

    NSURL *outDir = [tmpDir URLByAppendingPathComponent:@"unzipped"];
    ok = [LCMHZipArchive extractZipAtURL:zipURL toDirectoryURL:outDir limits:nil progress:nil error:&err];
    assert(ok && err == nil);
    NSData *readBack = [NSData dataWithContentsOfURL:[outDir URLByAppendingPathComponent:@"natives/STM/test.txt"]];
    assert([readBack isEqualToData:payload]);
    printf("  [PASS] Safe path validation & streaming ZIP roundtrip\n");
}

static void TestKPKAPakBuilder(NSURL *tmpDir) {
    uint64_t h1 = LCMHREEnginePathHash64(@"natives/NSW/player/armor.tex.28");
    uint64_t h2 = LCMHREEnginePathHash64(@"NATIVES\\nsw\\PLAYER\\ARMOR.TEX.28");
    assert(h1 == h2 && h1 != 0);

    NSDictionary<NSString *, NSData *> *files = @{
        @"natives/NSW/z_file.bin": [@"zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz" dataUsingEncoding:NSUTF8StringEncoding],
        @"natives/NSW/a_file.bin": [@"hello world!" dataUsingEncoding:NSUTF8StringEncoding],
        @"natives/NSW/m_file.tex.28": BuildSyntheticPCTex28(16, 16, 0x62, 4, 4, 16, 1, 2),
    };

    for (int mode = 0; mode < 2; mode++) {
        BOOL deflate = (mode == 1);
        NSURL *pakURL = [tmpDir URLByAppendingPathComponent:deflate ? @"test_deflate.pak" : @"test_none.pak"];
        NSError *err = nil;
        BOOL ok = LCMHBuildKPKAPakFromFiles(files, pakURL, deflate, &err);
        assert(ok && err == nil);

        LCMHKPKAInfo info = LCMHInspectKPKAPakAtURL(pakURL);
        assert(info.valid && !info.isEncrypted && info.majorVersion == 4 && info.totalFiles == 3);

        NSData *raw = [NSData dataWithContentsOfURL:pakURL];
        const uint8_t *b = (const uint8_t *)raw.bytes;
        uint64_t prevHash = 0;
        for (uint32_t i = 0; i < info.totalFiles; i++) {
            const uint8_t *ent = b + 16 + i * 48;
            uint64_t h = t_rd64(ent + 0);
            int64_t off = (int64_t)t_rd64(ent + 8);
            int64_t csz = (int64_t)t_rd64(ent + 16);
            int64_t dsz = (int64_t)t_rd64(ent + 24);
            int64_t attr = (int64_t)t_rd64(ent + 32);
            if (i > 0) assert(prevHash < h); // Strict ascending sort required by RE Engine!
            prevHash = h;
            assert(off >= (int64_t)(16 + info.totalFiles * 48));
            assert((size_t)(off + csz) <= raw.length);
            assert(dsz > 0);
            assert(attr == 0 || attr == 1);
        }
    }
    printf("  [PASS] RE Engine KPKA v4.0 .pak builder, Murmur3 UTF-16LE hashes, & sorted entry table\n");
}

static void TestMHRiseEndToEndPipeline(NSURL *tmpDir) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *modSrc = [tmpDir URLByAppendingPathComponent:@"pc_mhrise_mod" isDirectory:YES];
    NSURL *stmDir = [modSrc URLByAppendingPathComponent:@"MyAwesomeArmor/natives/STM/player" isDirectory:YES];
    NSURL *refDir = [modSrc URLByAppendingPathComponent:@"MyAwesomeArmor/reframework/autorun" isDirectory:YES];
    NSURL *cheatDir = [modSrc URLByAppendingPathComponent:@"MyAwesomeArmor/cheats" isDirectory:YES];
    [fm createDirectoryAtURL:stmDir withIntermediateDirectories:YES attributes:nil error:nil];
    [fm createDirectoryAtURL:refDir withIntermediateDirectories:YES attributes:nil error:nil];
    [fm createDirectoryAtURL:cheatDir withIntermediateDirectories:YES attributes:nil error:nil];

    NSData *pcTex = BuildSyntheticPCTex28(64, 32, 0x62, 4, 4, 16, 1, 3);
    [pcTex writeToURL:[stmDir URLByAppendingPathComponent:@"armor_albm.tex.28"] atomically:YES];
    [@"FAKE_MESH_DATA" writeToURL:[stmDir URLByAppendingPathComponent:@"armor.mesh.2109148288"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [@"print('hello')" writeToURL:[refDir URLByAppendingPathComponent:@"script.lua"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [@"DLL" writeToURL:[modSrc URLByAppendingPathComponent:@"MyAwesomeArmor/dinput8.dll"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [@"[Infinite Stamina]\n04000000 01234567 D503201F\n" writeToURL:[cheatDir URLByAppendingPathComponent:@"D2FD97779381FB9A.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];

    NSURL *staged = [tmpDir URLByAppendingPathComponent:@"staged_mhrise" isDirectory:YES];
    NSError *err = nil;
    LCMHMHRiseConversionReport *rep = LCMHConvertAndStageMHRiseModTree(modSrc, staged, &err);
    assert(rep != nil && err == nil);
    assert(rep.convertedTextures == 1);
    assert(rep.copiedAssets == 1);
    assert(rep.cheatFiles == 1);
    assert(rep.skippedIncompatibleScripts == 2);
    assert(rep.warnings.count >= 1);

    // Verify converted texture is Switch swizzled and deswizzles bit-exact back to pcTex
    NSData *convertedTex = [NSData dataWithContentsOfURL:[staged URLByAppendingPathComponent:@"pak_root/natives/NSW/player/armor_albm.tex.28"]];
    assert(convertedTex != nil);
    assert((int32_t)t_rd32((const uint8_t *)convertedTex.bytes + 20) == 1);
    NSData *roundtrip = LCMHDeswizzleSwitchTex28(convertedTex, &err);
    assert([roundtrip isEqualToData:pcTex]);

    // Build merged patch .pak
    NSURL *mergedPak = [tmpDir URLByAppendingPathComponent:@"re_chunk_000.pak.patch_002.pak"];
    NSUInteger packedCount = 0;
    BOOL ok = LCMHBuildMergedKPKAPakFromRoots(@[[staged URLByAppendingPathComponent:@"pak_root"]], mergedPak, NO, &packedCount, &err);
    assert(ok && err == nil && packedCount == 2);
    LCMHKPKAInfo info = LCMHInspectKPKAPakAtURL(mergedPak);
    assert(info.valid && info.totalFiles == 2);
    printf("  [PASS] MHRise PC->Switch end-to-end staging, Lua/DLL warning filter, & merged KPKA .pak\n");
}

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        printf("=== Running LCModHub Host Unit Tests ===\n");
        NSURL *tmpDir = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]
                         URLByAppendingPathComponent:[NSString stringWithFormat:@"lcmh_tests_%@", NSUUID.UUID.UUIDString]
                                         isDirectory:YES];
        [NSFileManager.defaultManager createDirectoryAtURL:tmpDir withIntermediateDirectories:YES attributes:nil error:nil];

        TestPathSecurityAndZip(tmpDir);
        TestTex28Roundtrip("BC7_128x64", 128, 64, 0x62, 4, 4, 16, 1, 5);
        TestTex28Roundtrip("BC1_100x60_OddBlockRow", 100, 60, 0x47, 4, 4, 8, 1, 4);
        TestTex28Roundtrip("BC5_64x64_Cubemap", 64, 64, 0x53, 4, 4, 16, 6, 3);
        TestTex28Roundtrip("RGBA8_37x29_NPOT", 37, 29, 0x1C, 1, 1, 4, 1, 3);
        TestTex28Roundtrip("R8_19x13_NPOT", 19, 13, 0x3D, 1, 1, 1, 1, 2);
        TestKPKAPakBuilder(tmpDir);
        TestMHRiseEndToEndPipeline(tmpDir);

        [NSFileManager.defaultManager removeItemAtURL:tmpDir error:nil];
        printf("=== ALL LCModHub HOST UNIT TESTS PASSED ===\n");
    }
    return 0;
}
