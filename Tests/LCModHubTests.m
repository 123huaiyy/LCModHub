#import <Foundation/Foundation.h>
#import "../Sources/LCMHCommon.h"
#import "../Sources/LCMHZipArchive.h"
#import "../Sources/LCMHREEngineConverter.h"
#import "../Sources/LCMHEventQuestUnlocker.h"
#import <zlib.h>
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static inline uint32_t t_rd32(const uint8_t *p) { return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24); }
static inline uint64_t t_rd64(const uint8_t *p) { return (uint64_t)t_rd32(p) | ((uint64_t)t_rd32(p + 4) << 32); }
static inline uint16_t t_rd16(const uint8_t *p) { return (uint16_t)p[0] | ((uint16_t)p[1] << 8); }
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
    t_wr32(hdr + 20, (uint32_t)-1);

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
                p[i] = (uint8_t)((seed >> 24) | 1U);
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
    assert(sw != nil && err == nil && !alreadySwiz);
    const uint8_t *swB = (const uint8_t *)sw.bytes;
    assert((int32_t)t_rd32(swB + 20) == 1 && t_rd16(swB + 0x24) == 7 && t_rd16(swB + 0x26) == 1);
    BOOL already2 = NO;
    NSData *sw2 = LCMHConvertPCTex28ToSwitch(sw, &already2, &err);
    assert(sw2 != nil && already2 == YES && [sw2 isEqualToData:sw]);
    NSData *back = LCMHDeswizzleSwitchTex28(sw, &err);
    assert(back != nil && err == nil && [back isEqualToData:pc]);
    printf("  [PASS] .tex.28 PC<->Switch bit-exact roundtrip: %s\n", label);
}

static void TestUniversalArchives(NSURL *tmpDir) {
    assert([LCMHZipArchive supportsUniversalFormats]);
    assert(LCMHIsSafeRelativePath(@"natives/NSW/player/test.tex.28"));
    assert(!LCMHIsSafeRelativePath(@"../escape.txt"));
    assert(!LCMHIsSafeRelativePath(@"/etc/passwd"));
    assert([LCMHNormalizeSafeRelativePath(@"natives\\STM\\a.tex.28") isEqualToString:@"natives/STM/a.tex.28"]);

    NSURL *zipURL = [tmpDir URLByAppendingPathComponent:@"sample_mod.zip"];
    NSError *err = nil;
    NSData *payload = [@"hello-lcmodhub-v1.1-archive-data-repeated-repeated" dataUsingEncoding:NSUTF8StringEncoding];
    BOOL ok = [LCMHZipArchive createZipAtURL:zipURL fromEntries:@{@"natives/STM/test.txt": payload} error:&err];
    assert(ok && err == nil);
    NSURL *outZipDir = [tmpDir URLByAppendingPathComponent:@"out_zip"];
    ok = [LCMHZipArchive extractArchiveAtURL:zipURL toDirectoryURL:outZipDir limits:nil progress:nil error:&err];
    assert(ok && err == nil);
    assert([[NSData dataWithContentsOfURL:[outZipDir URLByAppendingPathComponent:@"natives/STM/test.txt"]] isEqualToData:payload]);

    // Test libarchive real .tar.gz extraction (exercises libarchive + zlib pipeline)
    NSURL *tarSrcDir = [tmpDir URLByAppendingPathComponent:@"tar_src" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:[tarSrcDir URLByAppendingPathComponent:@"sub"] withIntermediateDirectories:YES attributes:nil error:nil];
    [payload writeToURL:[tarSrcDir URLByAppendingPathComponent:@"sub/hello.txt"] atomically:YES];
    NSURL *tgzURL = [tmpDir URLByAppendingPathComponent:@"sample.tar.gz"];
    NSString *cmd = [NSString stringWithFormat:@"tar -czf '%@' -C '%@' sub/hello.txt", tgzURL.path, tarSrcDir.path];
    assert(system(cmd.UTF8String) == 0);
    assert(LCMHDetectArchiveFormatAtURL(tgzURL) == LCMHArchiveFormatTAR);
    NSURL *outTgzDir = [tmpDir URLByAppendingPathComponent:@"out_tgz"];
    ok = [LCMHZipArchive extractArchiveAtURL:tgzURL toDirectoryURL:outTgzDir limits:nil progress:nil error:&err];
    assert(ok && err == nil);
    assert([[NSData dataWithContentsOfURL:[outTgzDir URLByAppendingPathComponent:@"sub/hello.txt"]] isEqualToData:payload]);
    printf("  [PASS] Universal libarchive+liblzma extractor (ZIP + TAR.GZ + path safety)\n");
}

static void TestKPKAAndMHRisePipeline(NSURL *tmpDir) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *modSrc = [tmpDir URLByAppendingPathComponent:@"pc_mhrise_mod" isDirectory:YES];
    NSURL *stmDir = [modSrc URLByAppendingPathComponent:@"Mod/natives/STM/player" isDirectory:YES];
    NSURL *refDir = [modSrc URLByAppendingPathComponent:@"Mod/reframework/autorun" isDirectory:YES];
    [fm createDirectoryAtURL:stmDir withIntermediateDirectories:YES attributes:nil error:nil];
    [fm createDirectoryAtURL:refDir withIntermediateDirectories:YES attributes:nil error:nil];

    NSData *pcTex = BuildSyntheticPCTex28(64, 32, 0x62, 4, 4, 16, 1, 3);
    [pcTex writeToURL:[stmDir URLByAppendingPathComponent:@"armor_albm.tex.28"] atomically:YES];
    [@"FAKE_MESH" writeToURL:[stmDir URLByAppendingPathComponent:@"armor.mesh.2109148288"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [@"print('hi')" writeToURL:[refDir URLByAppendingPathComponent:@"script.lua"] atomically:YES encoding:NSUTF8StringEncoding error:nil];

    NSURL *staged = [tmpDir URLByAppendingPathComponent:@"staged_mhrise" isDirectory:YES];
    NSError *err = nil;
    LCMHMHRiseConversionReport *rep = LCMHConvertAndStageMHRiseModTree(modSrc, staged, &err);
    assert(rep != nil && rep.convertedTextures == 1 && rep.copiedAssets == 1 && rep.skippedIncompatibleScripts == 1);

    NSURL *mergedPak = [tmpDir URLByAppendingPathComponent:@"re_chunk_000.pak.patch_002.pak"];
    NSUInteger packedCount = 0;
    assert(LCMHBuildMergedKPKAPakFromRoots(@[[staged URLByAppendingPathComponent:@"pak_root"]], mergedPak, NO, &packedCount, &err));
    assert(packedCount == 2);
    LCMHKPKAInfo info = LCMHInspectKPKAPakAtURL(mergedPak);
    assert(info.valid && info.totalFiles == 2);
    printf("  [PASS] MHRise PC->Switch pipeline & KPKA v4.0 .pak verification\n");
}

static void TestMHGUEventQuestMerger(void) {
    const uint32_t saveSize = 0x4EB8BCU;
    const uint32_t slot1Rel = 0x1A0000U; // slot1 abs = 0x1A0024 (> 0x127899 + 40*0x1C00 = 0x16D899)
    NSMutableData *player = [NSMutableData dataWithLength:saveSize];
    NSMutableData *donor = [NSMutableData dataWithLength:saveSize];
    uint8_t *p = (uint8_t *)player.mutableBytes;
    uint8_t *d = (uint8_t *)donor.mutableBytes;

    t_wr32(p + 0x1C, saveSize - 0x24U);
    t_wr32(p + 0x34, slot1Rel);
    t_wr32(d + 0x1C, saveSize - 0x24U);
    t_wr32(d + 0x34, slot1Rel);

    // Put unique hunter data in player's hunter slot (must stay 100% untouched!)
    memset(p + slot1Rel + 0x24U, 0xAB, 4096);
    memset(d + slot1Rel + 0x24U, 0xCD, 4096);

    // Populate donor flags [0xB2A5, 0xB310) + 150 event slots + 35 challenge slots
    memset(d + 0xB2A5U, 0xFF, 0xB310U - 0xB2A5U);
    for (uint32_t i = 0; i < 150; i++) t_wr32(d + 0xF899U + i * 0x1C00U, 10000U + i);
    for (uint32_t i = 0; i < 35; i++) t_wr32(d + 0x127899U + i * 0x1C00U, 20000U + i);

    NSInteger ev = 0, ch = 0;
    NSError *err = nil;
    NSData *merged = [LCMHEventQuestUnlocker mergeMHGUDonorSystemData:donor intoTargetSystemData:player eventQuestsOut:&ev challengeQuestsOut:&ch error:&err];
    assert(merged != nil && err == nil && ev == 150 && ch == 35);

    NSInteger evAfter = 0, chAfter = 0;
    assert([LCMHEventQuestUnlocker inspectMHGUSystemData:merged eventQuestsOut:&evAfter challengeQuestsOut:&chAfter slot1Out:NULL]);
    assert(evAfter == 150 && chAfter == 35);
    // Verify hunter slot is 100% untouched (still 0xAB, NOT 0xCD!)
    const uint8_t *m = (const uint8_t *)merged.bytes;
    assert(m[0xB2A5U] == 0xFF);
    for (size_t k = 0; k < 4096; k++) assert(m[slot1Rel + 0x24U + k] == 0xAB);
    printf("  [PASS] MHGU v1.4.0 bonus.c byte-exact Event Quest merge (150 ev + 35 chal, hunter slots untouched)\n");
}

static void AppendU32(NSMutableData *d, uint32_t v) { uint8_t b[4]; t_wr32(b, v); [d appendBytes:b length:4]; }

static NSData *BuildSyntheticMHRiseDSSS(uint32_t hunterProgressVal, uint32_t dlcFlagVal, uint32_t questStateVal) {
    // Build raw SavePayload with alignment origin = 12 (Switch DSSS header size)
    NSMutableData *raw = [NSMutableData data];
    // Entry 1: Hunter Progress native class (nativeHash=0x11111111, classHash=0x22222222, 1 scalar u32 field)
    AppendU32(raw, 0x11111111U);
    AppendU32(raw, 1U);            // fieldCount
    AppendU32(raw, 0x22222222U);   // classHash
    AppendU32(raw, 0x33333333U);   // fieldHash
    AppendU32(raw, 8U);            // fieldType (u32)
    AppendU32(raw, 4U);            // size
    AppendU32(raw, hunterProgressVal);

    // Entry 2: DLC_HUNTER_SAVE_NATIVE_HASH (0x1F613294)
    AppendU32(raw, 0x1F613294U);
    AppendU32(raw, 1U);
    AppendU32(raw, 0x44444444U);
    AppendU32(raw, 0x55555555U);
    AppendU32(raw, 8U);
    AppendU32(raw, 4U);
    AppendU32(raw, dlcFlagVal);

    // Entry 3: QUEST_SAVE_DATA_CLASS_HASH (0xDC892E15) with PLATFORM_QUEST_STATE_LIST (0x2A41BA2E)
    AppendU32(raw, 0x66666666U);
    AppendU32(raw, 1U);
    AppendU32(raw, 0xDC892E15U);
    AppendU32(raw, 0x2A41BA2EU);
    AppendU32(raw, 8U);
    AppendU32(raw, 4U);
    AppendU32(raw, questStateVal);

    NSError *err = nil;
    NSData *packed = [LCMHEventQuestUnlocker packSwitchMHRiseDSSSPayload:raw error:&err];
    assert(packed != nil && err == nil);
    return packed;
}

static void TestMHRiseDSSSEventMerger(void) {
    NSData *playerDSSS = BuildSyntheticMHRiseDSSS(999U, 0U, 1U);   // Player HR=999, 0 DLC
    NSData *donorDSSS  = BuildSyntheticMHRiseDSSS(10U, 0xFACEU, 0xBEEFU); // Donor HR=10, full DLC & Event Quests

    NSError *err = nil;
    assert([LCMHEventQuestUnlocker validateSwitchMHRiseDSSSData:playerDSSS error:&err]);
    assert([LCMHEventQuestUnlocker validateSwitchMHRiseDSSSData:donorDSSS error:&err]);

    NSUInteger mergedClasses = 0;
    NSData *merged = [LCMHEventQuestUnlocker mergeMHRiseDonorEventData:donorDSSS intoTargetDSSS:playerDSSS mergedClassesOut:&mergedClasses error:&err];
    assert(merged != nil && err == nil && mergedClasses == 2);
    assert([LCMHEventQuestUnlocker validateSwitchMHRiseDSSSData:merged error:&err]);

    NSData *unpacked = [LCMHEventQuestUnlocker unpackSwitchMHRiseDSSSPayload:merged error:&err];
    assert(unpacked != nil);
    const uint8_t *b = (const uint8_t *)unpacked.bytes;
    // Entry 1 scalar at offset 24: MUST stay player's 999 (NOT donor's 10!)
    assert(t_rd32(b + 24) == 999U);
    // Entry 2 DLC scalar at offset 28 + 24: MUST be donor's 0xFACE!
    assert(t_rd32(b + 52) == 0xFACEU);
    // Entry 3 QuestState scalar at offset 56 + 24: MUST be donor's 0xBEEF!
    assert(t_rd32(b + 80) == 0xBEEFU);
    printf("  [PASS] MHRise Switch DSSS v2 SavePayload non-destructive Event Quest merge & Murmur3 verify\n");
}

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        printf("=== Running LCModHub v1.1.0 Host Unit Tests ===\n");
        NSURL *tmpDir = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]
                         URLByAppendingPathComponent:[NSString stringWithFormat:@"lcmh_tests_%@", NSUUID.UUID.UUIDString]
                                         isDirectory:YES];
        [NSFileManager.defaultManager createDirectoryAtURL:tmpDir withIntermediateDirectories:YES attributes:nil error:nil];

        TestUniversalArchives(tmpDir);
        TestTex28Roundtrip("BC7_128x64", 128, 64, 0x62, 4, 4, 16, 1, 5);
        TestTex28Roundtrip("BC1_100x60_OddBlockRow", 100, 60, 0x47, 4, 4, 8, 1, 4);
        TestTex28Roundtrip("BC5_64x64_Cubemap", 64, 64, 0x53, 4, 4, 16, 6, 3);
        TestTex28Roundtrip("RGBA8_37x29_NPOT", 37, 29, 0x1C, 1, 1, 4, 1, 3);
        TestKPKAAndMHRisePipeline(tmpDir);
        TestMHGUEventQuestMerger();
        TestMHRiseDSSSEventMerger();

        [NSFileManager.defaultManager removeItemAtURL:tmpDir error:nil];
        printf("=== ALL LCModHub v1.1.0 HOST UNIT TESTS PASSED ===\n");
    }
    return 0;
}
