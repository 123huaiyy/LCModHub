#import <Foundation/Foundation.h>
#import "../Sources/LCMHCommon.h"
#import "../Sources/LCMHZipArchive.h"
#import "../Sources/LCMHREEngineConverter.h"
#import "../Sources/LCMHGameAutoProbe.h"
#import "../Sources/LCMHEventQuestUnlocker.h"
#import "../Sources/LCMHModManager.h"
#import "../Sources/LCMHDownloader.h"
#import "../Sources/LCMHNexusClient.h"
#import "../Sources/LCMHSteamWorkshopClient.h"
#import <Security/Security.h>
#import <zlib.h>
#import <lzma.h>
#if defined(LCMH_USE_ZSTD) && LCMH_USE_ZSTD
#import <zstd.h>
#endif
#include <arpa/inet.h>
#include <assert.h>
#include <netinet/in.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

static inline uint32_t t_rd32(const uint8_t *p) { return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24); }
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
    assert([LCMHNormalizeSafeRelativePath(@"./Mod/./natives/STM/a.tex.28") isEqualToString:@"Mod/natives/STM/a.tex.28"]);

    NSURL *zipURL = [tmpDir URLByAppendingPathComponent:@"sample_mod.zip"];
    NSError *err = nil;
    NSData *payload = [@"hello-lcmodhub-v1.1.1-archive-data-repeated-repeated" dataUsingEncoding:NSUTF8StringEncoding];
    BOOL ok = [LCMHZipArchive createZipAtURL:zipURL fromEntries:@{@"natives/STM/test.txt": payload, @"root_file.txt": payload} error:&err];
    assert(ok && err == nil);

    // Explicitly exercise BOTH /private/tmp/... AND symlinked /tmp/... (reproduces iOS /private/var vs /var trap!)
    NSString *tag = [NSString stringWithFormat:@"lcmh_priv_test_%@", [NSUUID.UUID.UUIDString substringToIndex:8]];
    NSURL *privateDest = [NSURL fileURLWithPath:[NSString stringWithFormat:@"/private/tmp/%@/zip_out", tag] isDirectory:YES];
    NSURL *symlinkDest = [NSURL fileURLWithPath:[NSString stringWithFormat:@"/tmp/%@/zip_out_sym", tag] isDirectory:YES];
    ok = [LCMHZipArchive extractArchiveAtURL:zipURL toDirectoryURL:privateDest limits:nil progress:nil error:&err];
    assert(ok && err == nil);
    assert([[NSData dataWithContentsOfURL:[privateDest URLByAppendingPathComponent:@"natives/STM/test.txt"]] isEqualToData:payload]);
    assert([[NSData dataWithContentsOfURL:[privateDest URLByAppendingPathComponent:@"root_file.txt"]] isEqualToData:payload]);

    ok = [LCMHZipArchive extractArchiveAtURL:zipURL toDirectoryURL:symlinkDest limits:nil progress:nil error:&err];
    assert(ok && err == nil);
    assert([[NSData dataWithContentsOfURL:[symlinkDest URLByAppendingPathComponent:@"natives/STM/test.txt"]] isEqualToData:payload]);

    // Verify pre-existing symlink escape attack is STILL blocked!
    NSURL *escapeDest = [tmpDir URLByAppendingPathComponent:@"escape_test" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:escapeDest withIntermediateDirectories:YES attributes:nil error:nil];
    NSURL *outsideDir = [tmpDir URLByAppendingPathComponent:@"outside_victim" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:outsideDir withIntermediateDirectories:YES attributes:nil error:nil];
    assert(symlink(outsideDir.path.fileSystemRepresentation, [escapeDest URLByAppendingPathComponent:@"natives"].path.fileSystemRepresentation) == 0);
    NSError *escErr = nil;
    ok = [LCMHZipArchive extractArchiveAtURL:zipURL toDirectoryURL:escapeDest limits:nil progress:nil error:&escErr];
    assert(!ok && escErr != nil && escErr.code == LCMHZipErrorUnsafePath);

    // Test libarchive real .tar.gz extraction into /private/tmp/... (exercises libarchive + zlib + realpath pipeline)
    NSURL *tarSrcDir = [tmpDir URLByAppendingPathComponent:@"tar_src" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:[tarSrcDir URLByAppendingPathComponent:@"sub"] withIntermediateDirectories:YES attributes:nil error:nil];
    [payload writeToURL:[tarSrcDir URLByAppendingPathComponent:@"sub/hello.txt"] atomically:YES];
    NSURL *tgzURL = [tmpDir URLByAppendingPathComponent:@"sample.tar.gz"];
    NSString *cmd = [NSString stringWithFormat:@"tar -czf '%@' -C '%@' sub/hello.txt", tgzURL.path, tarSrcDir.path];
    assert(system(cmd.UTF8String) == 0);
    assert(LCMHDetectArchiveFormatAtURL(tgzURL) == LCMHArchiveFormatTAR);
    NSURL *outTgzDir = [NSURL fileURLWithPath:[NSString stringWithFormat:@"/private/tmp/%@/tgz_out", tag] isDirectory:YES];
    ok = [LCMHZipArchive extractArchiveAtURL:tgzURL toDirectoryURL:outTgzDir limits:nil progress:nil error:&err];
    assert(ok && err == nil);
    assert([[NSData dataWithContentsOfURL:[outTgzDir URLByAppendingPathComponent:@"sub/hello.txt"]] isEqualToData:payload]);
    [NSFileManager.defaultManager removeItemAtPath:[NSString stringWithFormat:@"/private/tmp/%@", tag] error:nil];
    printf("  [PASS] Universal libarchive+liblzma extractor (/private/tmp + /tmp symlink + symlink-escape guard)\n");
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

static void TestCompatibilityEngine(void) {
    // 1. MHRise: FirstNatives-only requirement -> Yellow (bypassable via PAK), NOT red!
    LCMHNexusModItem *m1 = [LCMHNexusModItem new];
    m1.source = LCMHWorkshopSourceNexus;
    m1.gameId = 4095;
    m1.gameDomain = @"monsterhunterrise";
    m1.name = @"Silver Knight Layered Armor";
    m1.summary = @"Replaces Kamura armor mesh and textures.";
    m1.categoryName = @"Armour";
    m1.requiredModNames = @[@"FirstNatives - Native Mod Loader"];
    [LCMHNexusClient evaluateCompatibilityForMod:m1 targetAdapter:LCMHModAdapterMHRise];
    assert(m1.compatLevel == LCMHCompatNeedsCheck);
    assert([m1.compatBadgeText containsString:@"转PAK绕过"]);

    // 2. MHRise: FirstNatives + REFramework -> STILL Red!
    LCMHNexusModItem *m2 = [LCMHNexusModItem new];
    m2.source = LCMHWorkshopSourceNexus;
    m2.gameId = 4095;
    m2.gameDomain = @"monsterhunterrise";
    m2.name = @"Custom Skill Overlay";
    m2.categoryName = @"User Interface";
    m2.requiredModNames = @[@"FirstNatives", @"REFramework"];
    [LCMHNexusClient evaluateCompatibilityForMod:m2 targetAdapter:LCMHModAdapterMHRise];
    assert(m2.compatLevel == LCMHCompatIncompatible);

    // 3. MHRise: FirstNatives tool itself (category Utilities) -> STILL Red!
    LCMHNexusModItem *m3 = [LCMHNexusModItem new];
    m3.source = LCMHWorkshopSourceNexus;
    m3.gameId = 4095;
    m3.gameDomain = @"monsterhunterrise";
    m3.name = @"FirstNatives";
    m3.categoryName = @"Utilities";
    [LCMHNexusClient evaluateCompatibilityForMod:m3 targetAdapter:LCMHModAdapterMHRise];
    assert(m3.compatLevel == LCMHCompatIncompatible);

    // 4. MHRise: Armor mod mentioning FirstNatives in summary -> Yellow (bypassable via PAK)!
    LCMHNexusModItem *m4 = [LCMHNexusModItem new];
    m4.source = LCMHWorkshopSourceNexus;
    m4.gameId = 4095;
    m4.gameDomain = @"monsterhunterrise";
    m4.name = @"Great Sword Retexture";
    m4.summary = @"Install with Fluffy or FirstNatives.";
    m4.categoryName = @"Weapons";
    [LCMHNexusClient evaluateCompatibilityForMod:m4 targetAdapter:LCMHModAdapterMHRise];
    assert(m4.compatLevel == LCMHCompatNeedsCheck);
    assert([m4.compatBadgeText containsString:@"转PAK绕过"]);

    // 5. RimWorld: Requires Harmony -> Yellow C# Managed (NOT red!)
    LCMHNexusModItem *rw = [LCMHNexusModItem new];
    rw.source = LCMHWorkshopSourceNexus;
    rw.gameId = 424;
    rw.gameDomain = @"rimworld";
    rw.name = @"Combat Extended";
    rw.summary = @"Overhauls combat mechanics using Harmony patches.";
    rw.categoryName = @"Gameplay";
    rw.requiredModNames = @[@"Harmony"];
    [LCMHNexusClient evaluateCompatibilityForMod:rw targetAdapter:LCMHModAdapterGenericFolder];
    assert(rw.compatLevel == LCMHCompatNeedsCheck);
    assert([rw.compatBadgeText containsString:@"C#托管"]);

    // 6. Slay the Spire II: Mentions .dll + Harmony -> Yellow C# Managed (NOT red!)
    LCMHNexusModItem *sts2 = [LCMHNexusModItem new];
    sts2.source = LCMHWorkshopSourceNexus;
    sts2.gameId = 8916;
    sts2.gameDomain = @"slaythespire2";
    sts2.name = @"New Spire Character Pack";
    sts2.summary = @"Includes custom .dll assembly and Godot .pck resources.";
    sts2.categoryName = @"Characters";
    [LCMHNexusClient evaluateCompatibilityForMod:sts2 targetAdapter:LCMHModAdapterGenericFolder];
    assert(sts2.compatLevel == LCMHCompatNeedsCheck);
    assert([sts2.compatBadgeText containsString:@"C#托管"]);

    // 7. Stardew Valley: Requires SMAPI + Harmony -> Yellow C# Managed (NOT red!)
    LCMHNexusModItem *sdv = [LCMHNexusModItem new];
    sdv.source = LCMHWorkshopSourceNexus;
    sdv.gameId = 1303;
    sdv.gameDomain = @"stardewvalley";
    sdv.name = @"Automate";
    sdv.summary = @"SMAPI C# mod with .dll.";
    sdv.requiredModNames = @[@"SMAPI", @"Harmony"];
    [LCMHNexusClient evaluateCompatibilityForMod:sdv targetAdapter:LCMHModAdapterGenericFolder];
    assert(sdv.compatLevel == LCMHCompatNeedsCheck);

    // 8. C# game Trainer / .exe -> STILL Red!
    LCMHNexusModItem *badCSharp = [LCMHNexusModItem new];
    badCSharp.source = LCMHWorkshopSourceNexus;
    badCSharp.gameId = 424;
    badCSharp.gameDomain = @"rimworld";
    badCSharp.name = @"RimWorld Infinite Silver Trainer";
    badCSharp.summary = @"Windows .exe memory trainer.";
    [LCMHNexusClient evaluateCompatibilityForMod:badCSharp targetAdapter:LCMHModAdapterGenericFolder];
    assert(badCSharp.compatLevel == LCMHCompatIncompatible);

    // 9. Non-C# native game requiring Harmony / .dll -> STILL Red!
    LCMHNexusModItem *nativeDll = [LCMHNexusModItem new];
    nativeDll.source = LCMHWorkshopSourceNexus;
    nativeDll.gameId = 2432;
    nativeDll.gameDomain = @"darksoulsremastered";
    nativeDll.name = @"DSR Custom Hook";
    nativeDll.summary = @"Drop custom .dll into game directory.";
    [LCMHNexusClient evaluateCompatibilityForMod:nativeDll targetAdapter:LCMHModAdapterSwitchOverlay];
    assert(nativeDll.compatLevel == LCMHCompatIncompatible);

    // 10. File-level compatibility checks
    LCMHNexusModFile *fCSharpDll = [LCMHNexusModFile new];
    fCSharpDll.name = @"MyMod.dll";
    fCSharpDll.uri = @"MyMod.dll";
    [LCMHNexusClient evaluateCompatibilityForFile:fCSharpDll targetAdapter:LCMHModAdapterGenericFolder gameDomain:@"slaythespire2" gameId:8916 source:LCMHWorkshopSourceNexus];
    assert(fCSharpDll.fileCompatLevel == LCMHCompatNeedsCheck);

    LCMHNexusModFile *fSts2Pck = [LCMHNexusModFile new];
    fSts2Pck.name = @"HeroAssets.pck";
    fSts2Pck.uri = @"HeroAssets.pck";
    [LCMHNexusClient evaluateCompatibilityForFile:fSts2Pck targetAdapter:LCMHModAdapterGenericFolder gameDomain:@"slaythespire2" gameId:8916 source:LCMHWorkshopSourceNexus];
    assert(fSts2Pck.fileCompatLevel == LCMHCompatLikelyCompatible);

    LCMHNexusModFile *fLuau = [LCMHNexusModFile new];
    fLuau.name = @"Luau Festival Overhaul";
    fLuau.uri = @"Luau_Overhaul.zip";
    [LCMHNexusClient evaluateCompatibilityForFile:fLuau targetAdapter:LCMHModAdapterGenericFolder gameDomain:@"stardewvalley" gameId:1303 source:LCMHWorkshopSourceNexus];
    assert(fLuau.fileCompatLevel == LCMHCompatLikelyCompatible);

    LCMHNexusModFile *fNativeDll = [LCMHNexusModFile new];
    fNativeDll.name = @"d3d11.dll";
    fNativeDll.uri = @"d3d11.dll";
    [LCMHNexusClient evaluateCompatibilityForFile:fNativeDll targetAdapter:LCMHModAdapterMHRise gameDomain:@"monsterhunterrise" gameId:4095 source:LCMHWorkshopSourceNexus];
    assert(fNativeDll.fileCompatLevel == LCMHCompatIncompatible);

    LCMHNexusModFile *fRiseFN = [LCMHNexusModFile new];
    fRiseFN.name = @"Armor Pack (FirstNatives Loose)";
    fRiseFN.uri = @"Armor_FirstNatives.zip";
    [LCMHNexusClient evaluateCompatibilityForFile:fRiseFN targetAdapter:LCMHModAdapterMHRise gameDomain:@"monsterhunterrise" gameId:4095 source:LCMHWorkshopSourceNexus];
    assert(fRiseFN.fileCompatLevel == LCMHCompatNeedsCheck);

    printf("  [PASS] Smart Compatibility Engine (FirstNatives PAK bypass + C# Harmony/.dll relaxation + Luau safe)\n");
}

static atomic_int gTestSrvStop = 0;
static atomic_int gTestRangeReqCounter = 0;
static atomic_int gTestInjected503 = 0;
static atomic_int gTestInjectedShortDrop = 0;

static void WriteAllFd(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t done = 0;
    while (done < len) {
        ssize_t w = send(fd, p + done, len - done, 0);
        if (w <= 0) break;
        done += (size_t)w;
    }
}

static void TestMultiStreamDownloader(NSURL *tmpDir) {
    signal(SIGPIPE, SIG_IGN);

    // 1. Header parser tests
    assert([[LCMHDownloader parseFilenameFromContentDisposition:@"attachment; filename=\"Diana_Silverwolf.zip\""] isEqualToString:@"Diana_Silverwolf.zip"]);
    assert([[LCMHDownloader parseFilenameFromContentDisposition:@"attachment; filename*=UTF-8''JP%20-%20Diana.rar"] isEqualToString:@"JP - Diana.rar"]);
    assert([LCMHDownloader parseTotalLengthFromContentRange:@"bytes 0-0/25899827"] == 25899827);
    assert([LCMHDownloader parseTotalLengthFromContentRange:@"bytes 0-100/*"] == -1);

    // 2. Build deterministic 2.5 MB test payload for Range server + 600 KB payload for 200-only server
    const size_t rangeSize = 2560 * 1024; // 2.5 MB -> 5 chunks of 512 KB across 6 threads
    NSMutableData *rangePayload = [NSMutableData dataWithLength:rangeSize];
    uint8_t *rb = (uint8_t *)rangePayload.mutableBytes;
    uint32_t s = 0xDEADBEEFU;
    for (size_t i = 0; i < rangeSize; i++) {
        s = s * 1664525U + 1013904223U;
        rb[i] = (uint8_t)(s >> 24);
    }

    const size_t singleSize = 600 * 1024;
    NSData *singlePayload = [rangePayload subdataWithRange:NSMakeRange(0, singleSize)];

    // 3. Spin up real localhost HTTP/1.1 test server on ephemeral port
    int srvFd = socket(AF_INET, SOCK_STREAM, 0);
    assert(srvFd >= 0);
    int yes = 1;
    setsockopt(srvFd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    addr.sin_port = 0;
    assert(bind(srvFd, (struct sockaddr *)&addr, sizeof(addr)) == 0);
    assert(listen(srvFd, 32) == 0);
    socklen_t addrLen = sizeof(addr);
    assert(getsockname(srvFd, (struct sockaddr *)&addr, &addrLen) == 0);
    uint16_t port = ntohs(addr.sin_port);
    assert(port > 0);

    atomic_store(&gTestSrvStop, 0);
    atomic_store(&gTestRangeReqCounter, 0);
    atomic_store(&gTestInjected503, 0);
    atomic_store(&gTestInjectedShortDrop, 0);

    dispatch_queue_t srvQueue = dispatch_queue_create("com.lcmodhub.test.http", DISPATCH_QUEUE_CONCURRENT);
    dispatch_async(srvQueue, ^{
        while (!atomic_load(&gTestSrvStop)) {
            int cfd = accept(srvFd, NULL, NULL);
            if (cfd < 0) break;
            dispatch_async(srvQueue, ^{
                char reqBuf[4096];
                ssize_t n = recv(cfd, reqBuf, sizeof(reqBuf) - 1, 0);
                if (n <= 0) { close(cfd); return; }
                reqBuf[n] = '\0';
                NSString *reqStr = [NSString stringWithUTF8String:reqBuf] ?: @"";
                BOOL isSingle = [reqStr containsString:@"GET /single.zip"];

                if (isSingle) {
                    NSString *hdr = [NSString stringWithFormat:
                        @"HTTP/1.1 200 OK\r\n"
                        @"Content-Type: application/zip\r\n"
                        @"Content-Length: %zu\r\n"
                        @"Content-Disposition: attachment; filename=\"FallbackSingle.zip\"\r\n"
                        @"Connection: close\r\n\r\n", singlePayload.length];
                    NSData *hd = [hdr dataUsingEncoding:NSUTF8StringEncoding];
                    WriteAllFd(cfd, hd.bytes, hd.length);
                    WriteAllFd(cfd, singlePayload.bytes, singlePayload.length);
                    close(cfd);
                    return;
                }

                // Parse Range: bytes=start-end
                long long rStart = 0, rEnd = (long long)rangePayload.length - 1;
                NSRange rr = [reqStr rangeOfString:@"Range: bytes=" options:NSCaseInsensitiveSearch];
                if (rr.location != NSNotFound) {
                    NSString *after = [reqStr substringFromIndex:NSMaxRange(rr)];
                    NSRange eol = [after rangeOfString:@"\r\n"];
                    NSString *spec = (eol.location != NSNotFound) ? [after substringToIndex:eol.location] : after;
                    NSArray<NSString *> *parts = [spec componentsSeparatedByString:@"-"];
                    if (parts.count == 2) {
                        rStart = [parts[0] longLongValue];
                        if (parts[1].length > 0) rEnd = [parts[1] longLongValue];
                    }
                }
                if (rEnd >= (long long)rangePayload.length) rEnd = (long long)rangePayload.length - 1;
                size_t sliceLen = (size_t)(rEnd - rStart + 1);

                // Inject real-world faults on chunk requests (not the 1-byte probe):
                int reqNo = atomic_fetch_add(&gTestRangeReqCounter, 1);
                if (sliceLen > 1 && reqNo == 2 && atomic_exchange(&gTestInjected503, 1) == 0) {
                    const char *resp503 = "HTTP/1.1 503 Service Unavailable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
                    WriteAllFd(cfd, resp503, strlen(resp503));
                    close(cfd);
                    return;
                }
                BOOL dropHalf = (sliceLen > 8192 && reqNo == 3 && atomic_exchange(&gTestInjectedShortDrop, 1) == 0);

                NSString *hdr = [NSString stringWithFormat:
                    @"HTTP/1.1 206 Partial Content\r\n"
                    @"Content-Type: application/octet-stream\r\n"
                    @"Accept-Ranges: bytes\r\n"
                    @"Content-Range: bytes %lld-%lld/%zu\r\n"
                    @"Content-Length: %zu\r\n"
                    @"Content-Disposition: attachment; filename=\"Diana_Silverwolf.zip\"\r\n"
                    @"Connection: close\r\n\r\n", rStart, rEnd, rangePayload.length, sliceLen];
                NSData *hd = [hdr dataUsingEncoding:NSUTF8StringEncoding];
                WriteAllFd(cfd, hd.bytes, hd.length);
                size_t sendLen = dropHalf ? (sliceLen / 2) : sliceLen;
                WriteAllFd(cfd, (const uint8_t *)rangePayload.bytes + rStart, sendLen);
                close(cfd);
            });
        }
    });

    // 4. Test 6-thread Range download with injected 503 + mid-chunk socket drop!
    NSURL *destRange = [tmpDir URLByAppendingPathComponent:@"downloaded_range.zip"];
    LCMHDownloadRequest *req1 = [LCMHDownloadRequest new];
    req1.url = [NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%u/range.zip", port]];
    req1.maxConnections = 6;
    req1.destinationURL = destRange;

    __block BOOL done1 = NO;
    __block BOOL sawMultiStream = NO;
    __block NSURL *outURL1 = nil;
    __block NSString *outName1 = nil;
    __block NSError *outErr1 = nil;
    [[LCMHDownloader sharedDownloader] startDownloadWithRequest:req1 progress:^(LCMHDownloadProgress *p) {
        if (p.supportsMultiStream) sawMultiStream = YES;
    } completion:^(NSURL *localFileURL, NSString *fileName, NSError *error) {
        outURL1 = localFileURL;
        outName1 = fileName;
        outErr1 = error;
        done1 = YES;
    }];

    NSDate *deadline1 = [NSDate dateWithTimeIntervalSinceNow:30.0];
    while (!done1 && [deadline1 timeIntervalSinceNow] > 0) {
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    }
    assert(done1 && outErr1 == nil && outURL1 != nil);
    assert(sawMultiStream);
    assert([outName1 isEqualToString:@"Diana_Silverwolf.zip"]);
    assert([[NSData dataWithContentsOfURL:outURL1] isEqualToData:rangePayload]);

    // 5. Test 200-OK non-Range fallback server
    NSURL *destSingle = [tmpDir URLByAppendingPathComponent:@"downloaded_single.zip"];
    LCMHDownloadRequest *req2 = [LCMHDownloadRequest new];
    req2.url = [NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%u/single.zip", port]];
    req2.maxConnections = 6;
    req2.destinationURL = destSingle;

    __block BOOL done2 = NO;
    __block NSURL *outURL2 = nil;
    __block NSString *outName2 = nil;
    __block NSError *outErr2 = nil;
    [[LCMHDownloader sharedDownloader] startDownloadWithRequest:req2 progress:nil completion:^(NSURL *localFileURL, NSString *fileName, NSError *error) {
        outURL2 = localFileURL;
        outName2 = fileName;
        outErr2 = error;
        done2 = YES;
    }];

    NSDate *deadline2 = [NSDate dateWithTimeIntervalSinceNow:20.0];
    while (!done2 && [deadline2 timeIntervalSinceNow] > 0) {
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    }
    assert(done2 && outErr2 == nil && outURL2 != nil);
    assert([outName2 isEqualToString:@"FallbackSingle.zip"]);
    assert([[NSData dataWithContentsOfURL:outURL2] isEqualToData:singlePayload]);

    atomic_store(&gTestSrvStop, 1);
    shutdown(srvFd, SHUT_RDWR);
    close(srvFd);
    printf("  [PASS] Motrix-style Multi-Stream Downloader (6-thread 206 Range + 503 backoff + mid-chunk micro-resume + 200 fallback)\n");
}

static void SpinUntilDone(BOOL *doneFlag, NSTimeInterval timeoutSec) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeoutSec];
    while (!(*doneFlag) && [deadline timeIntervalSinceNow] > 0) {
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    assert(*doneFlag);
}

static void TestModManagerEndToEnd(NSURL *tmpDir) {
    NSFileManager *fm = NSFileManager.defaultManager;
    LCMHModManager *mgr = [LCMHModManager sharedManager];

    // 1. Generic Folder game (PRAGMATA / RimWorld style) -> import, toggle off, toggle on, delete
    LCMHGameEntry *genGame = [LCMHGameEntry new];
    genGame.gameKey = [NSString stringWithFormat:@"test_gen_%@", [NSUUID.UUID.UUIDString substringToIndex:6]];
    genGame.displayName = @"PRAGMATA Test";
    genGame.defaultAdapter = LCMHModAdapterGenericFolder;
    genGame.defaultModSubdir = @"mods";
    genGame.documentsURL = [tmpDir URLByAppendingPathComponent:@"gen_docs" isDirectory:YES];
    [fm createDirectoryAtURL:genGame.documentsURL withIntermediateDirectories:YES attributes:nil error:nil];

    NSURL *genZip = [tmpDir URLByAppendingPathComponent:@"diana_outfit.zip"];
    NSError *err = nil;
    NSData *pakPayload = [@"SILVERWOLF_OUTFIT_DATA" dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableData *fakePng = [NSMutableData dataWithLength:1024];
    ((uint8_t *)fakePng.mutableBytes)[0] = 0x89;
    ((uint8_t *)fakePng.mutableBytes)[1] = 'P';
    ((uint8_t *)fakePng.mutableBytes)[2] = 'N';
    ((uint8_t *)fakePng.mutableBytes)[3] = 'G';
    NSDictionary *genEntries = @{@"Diana/silverwolf.pak": pakPayload, @"Diana/preview.png": fakePng};
    assert([LCMHZipArchive createZipAtURL:genZip fromEntries:genEntries error:&err]);

    __block BOOL done = NO;
    __block LCMHModRecord *rec1 = nil;
    __block NSError *impErr = nil;
    [mgr importModFromURL:genZip intoGame:genGame displayName:@"Diana - Silver Wolf" author:@"JPTHEHERO" version:@"1.0" nexusDomain:@"pragmata" nexusModId:99 progress:nil completion:^(LCMHModRecord *r, NSError *e) {
        rec1 = r; impErr = e; done = YES;
    }];
    SpinUntilDone(&done, 15.0);
    assert(rec1 != nil && impErr == nil && rec1.enabled);
    assert([mgr modsForGameKey:genGame.gameKey].count == 1);
    NSURL *localPrev = [mgr localPreviewImageURLForMod:rec1];
    assert(localPrev != nil && [[NSData dataWithContentsOfURL:localPrev] isEqualToData:fakePng]);
    NSURL *deployedGenFile = [genGame.documentsURL URLByAppendingPathComponent:@"mods/silverwolf.pak"];
    assert([fm fileExistsAtPath:deployedGenFile.path]);

    // Verify offline remote preview persistence API
    done = NO;
    __block NSURL *savedPrevURL = nil;
    [mgr savePreviewImageData:fakePng remoteURL:@"https://staticdelivery.nexusmods.com/mods/test.jpg" forMod:rec1 completion:^(NSURL *u) {
        savedPrevURL = u; done = YES;
    }];
    SpinUntilDone(&done, 10.0);
    assert(savedPrevURL != nil && [rec1.previewImageUrl containsString:@"nexusmods.com"]);
    assert([fm fileExistsAtPath:savedPrevURL.path]);

    done = NO;
    __block BOOL toggleOK = NO;
    [mgr setMod:rec1 enabled:NO forGame:genGame completion:^(BOOL ok, NSString *msg) { toggleOK = ok; done = YES; }];
    SpinUntilDone(&done, 10.0);
    assert(toggleOK && ![fm fileExistsAtPath:deployedGenFile.path]);

    done = NO; toggleOK = NO;
    [mgr setMod:rec1 enabled:YES forGame:genGame completion:^(BOOL ok, NSString *msg) { toggleOK = ok; done = YES; }];
    SpinUntilDone(&done, 10.0);
    assert(toggleOK && [fm fileExistsAtPath:deployedGenFile.path]);

    done = NO; toggleOK = NO;
    [mgr deleteMod:rec1 forGame:genGame completion:^(BOOL ok, NSString *msg) { toggleOK = ok; done = YES; }];
    SpinUntilDone(&done, 10.0);
    assert(toggleOK && [mgr modsForGameKey:genGame.gameKey].count == 0 && ![fm fileExistsAtPath:deployedGenFile.path]);

    // 2. MHRise game -> import PC .tex.28 zip -> auto-convert + KPKA .pak -> disable -> delete
    LCMHGameEntry *riseGame = [LCMHGameEntry new];
    riseGame.gameKey = [NSString stringWithFormat:@"test_rise_%@", [NSUUID.UUID.UUIDString substringToIndex:6]];
    riseGame.displayName = @"MHRise Test";
    riseGame.defaultAdapter = LCMHModAdapterMHRise;
    riseGame.defaultModSubdir = @"mods";
    riseGame.documentsURL = [tmpDir URLByAppendingPathComponent:@"rise_docs" isDirectory:YES];
    [fm createDirectoryAtURL:riseGame.documentsURL withIntermediateDirectories:YES attributes:nil error:nil];

    NSURL *riseZip = [tmpDir URLByAppendingPathComponent:@"rise_armor.zip"];
    NSData *pcTex = BuildSyntheticPCTex28(64, 32, 0x62, 4, 4, 16, 1, 2);
    assert([LCMHZipArchive createZipAtURL:riseZip fromEntries:@{@"ArmorMod/natives/STM/player/armor.tex.28": pcTex} error:&err]);

    done = NO; rec1 = nil; impErr = nil;
    [mgr importModFromURL:riseZip intoGame:riseGame displayName:@"ArmorMod" author:@"Tester" version:@"1.0" nexusDomain:@"monsterhunterrise" nexusModId:42 progress:nil completion:^(LCMHModRecord *r, NSError *e) {
        rec1 = r; impErr = e; done = YES;
    }];
    SpinUntilDone(&done, 15.0);
    assert(rec1 != nil && impErr == nil);
    NSURL *pakOut = [riseGame.documentsURL URLByAppendingPathComponent:@"mods/re_chunk_000.pak.patch_002.pak"];
    assert([fm fileExistsAtPath:pakOut.path]);
    LCMHKPKAInfo pinfo = LCMHInspectKPKAPakAtURL(pakOut);
    assert(pinfo.valid && pinfo.totalFiles == 1);

    done = NO; toggleOK = NO;
    [mgr setMod:rec1 enabled:NO forGame:riseGame completion:^(BOOL ok, NSString *msg) { toggleOK = ok; done = YES; }];
    SpinUntilDone(&done, 10.0);
    assert(toggleOK && ![fm fileExistsAtPath:pakOut.path]);

    done = NO; toggleOK = NO;
    [mgr deleteMod:rec1 forGame:riseGame completion:^(BOOL ok, NSString *msg) { toggleOK = ok; done = YES; }];
    SpinUntilDone(&done, 10.0);
    assert(toggleOK && [mgr modsForGameKey:riseGame.gameKey].count == 0);

    // 3. MHGU game -> import RomFS zip -> underscore disable -> re-enable -> delete
    LCMHGameEntry *guGame = [LCMHGameEntry new];
    guGame.gameKey = [NSString stringWithFormat:@"test_gu_%@", [NSUUID.UUID.UUIDString substringToIndex:6]];
    guGame.displayName = @"MHGU Test";
    guGame.defaultAdapter = LCMHModAdapterMHGU;
    guGame.defaultModSubdir = @"data/mods";
    guGame.documentsURL = [tmpDir URLByAppendingPathComponent:@"gu_docs" isDirectory:YES];
    [fm createDirectoryAtURL:guGame.documentsURL withIntermediateDirectories:YES attributes:nil error:nil];

    NSURL *guZip = [tmpDir URLByAppendingPathComponent:@"gu_hd.zip"];
    assert([LCMHZipArchive createZipAtURL:guZip fromEntries:@{@"romfs/nativeNX/test.arc": pakPayload} error:&err]);

    done = NO; rec1 = nil; impErr = nil;
    [mgr importModFromURL:guZip intoGame:guGame displayName:@"GUHDPack" author:@"GB" version:@"1.0" nexusDomain:nil nexusModId:0 progress:nil completion:^(LCMHModRecord *r, NSError *e) {
        rec1 = r; impErr = e; done = YES;
    }];
    SpinUntilDone(&done, 15.0);
    assert(rec1 != nil && impErr == nil);
    NSURL *guActive = [guGame.documentsURL URLByAppendingPathComponent:@"data/mods/GUHDPack"];
    NSURL *guDisabled = [guGame.documentsURL URLByAppendingPathComponent:@"data/mods/_GUHDPack"];
    assert([fm fileExistsAtPath:guActive.path]);

    done = NO; toggleOK = NO;
    [mgr setMod:rec1 enabled:NO forGame:guGame completion:^(BOOL ok, NSString *msg) { toggleOK = ok; done = YES; }];
    SpinUntilDone(&done, 10.0);
    assert(toggleOK && ![fm fileExistsAtPath:guActive.path] && [fm fileExistsAtPath:guDisabled.path]);

    done = NO; toggleOK = NO;
    [mgr deleteMod:rec1 forGame:guGame completion:^(BOOL ok, NSString *msg) { toggleOK = ok; done = YES; }];
    SpinUntilDone(&done, 10.0);
    assert(toggleOK && [mgr modsForGameKey:guGame.gameKey].count == 0);

    printf("  [PASS] LCMHModManager End-to-End (Generic + MHRise + MHGU import/toggle/delete + preview image cache)\n");
}

static void TestGameClassificationAllPorts(NSURL *tmpDir) {
    // 1. PRAGMATA Switch 2 (0400C76024710000)
    LCMHGameEntry *prag = [LCMHGameEntry new];
    prag.bundleURL = [tmpDir URLByAppendingPathComponent:@"PRAGMATA.app" isDirectory:YES];
    prag.folderName = @"PRAGMATA.app";
    prag.bundleId = @"org.nxnative.0400c76024710000";
    prag.displayName = @"PRAGMATA";
    [LCMHHostBridge classifyGameEntry:prag infoPlist:@{@"CFBundleExecutable": @"DmIOS"}];
    assert(prag.defaultAdapter == LCMHModAdapterREEngineNSW2);
    assert([prag.defaultModSubdir isEqualToString:@"mods/romfs"]);
    assert([prag.defaultNexusDomain isEqualToString:@"pragmata"]);
    assert([prag.switchTitleId isEqualToString:@"0400C76024710000"]);

    // 2. RimWorld Port17 iOS 26 host (com.samilry.port17 / Port17Host)
    LCMHGameEntry *rwPort17 = [LCMHGameEntry new];
    rwPort17.bundleURL = [tmpDir URLByAppendingPathComponent:@"Port17Host.app" isDirectory:YES];
    rwPort17.folderName = @"Port17Host.app";
    rwPort17.bundleId = @"com.samilry.port17";
    rwPort17.displayName = @"Port17";
    [LCMHHostBridge classifyGameEntry:rwPort17 infoPlist:@{@"CFBundleExecutable": @"Port17Host"}];
    assert(rwPort17.defaultAdapter == LCMHModAdapterModSubfolder);
    assert([rwPort17.defaultModSubdir isEqualToString:@"game/Mods"]);
    assert([rwPort17.defaultNexusDomain isEqualToString:@"rimworld"] && rwPort17.defaultNexusGameId == 424);

    // 3. RimWorld Madeira (com.aai.rimworld.madeira)
    LCMHGameEntry *rwMad = [LCMHGameEntry new];
    rwMad.bundleURL = [tmpDir URLByAppendingPathComponent:@"RimWorldMadeira.app" isDirectory:YES];
    rwMad.folderName = @"RimWorldMadeira.app";
    rwMad.bundleId = @"com.aai.rimworld.madeira";
    rwMad.displayName = @"Madeira";
    [LCMHHostBridge classifyGameEntry:rwMad infoPlist:@{@"CFBundleExecutable": @"Madeira"}];
    assert(rwMad.defaultAdapter == LCMHModAdapterModSubfolder);
    assert([rwMad.defaultModSubdir isEqualToString:@"RimWorld/mods"]);
    assert([rwMad.defaultNexusDomain isEqualToString:@"rimworld"]);

    // 4. Slay the Spire 2 Native Godot/StS2Mono (cv.o.sts2.v0114)
    LCMHGameEntry *stsNative = [LCMHGameEntry new];
    stsNative.bundleURL = [tmpDir URLByAppendingPathComponent:@"sts2.app" isDirectory:YES];
    stsNative.folderName = @"sts2.app";
    stsNative.bundleId = @"cv.o.sts2.v0114";
    stsNative.displayName = @"杀戮尖塔2 0.114.0";
    [LCMHHostBridge classifyGameEntry:stsNative infoPlist:@{@"CFBundleExecutable": @"sts2"}];
    assert(stsNative.defaultAdapter == LCMHModAdapterModSubfolder);
    assert([stsNative.defaultModSubdir isEqualToString:@"mods"]);
    assert([stsNative.defaultNexusDomain isEqualToString:@"slaythespire2"] && stsNative.defaultNexusGameId == 8916);

    // 5. Slay the Spire 2 Madeira (com.aai.sts2.madeira)
    LCMHGameEntry *stsMad = [LCMHGameEntry new];
    stsMad.bundleURL = [tmpDir URLByAppendingPathComponent:@"StS2Madeira.app" isDirectory:YES];
    stsMad.folderName = @"StS2Madeira.app";
    stsMad.bundleId = @"com.aai.sts2.madeira";
    stsMad.displayName = @"Madeira";
    [LCMHHostBridge classifyGameEntry:stsMad infoPlist:@{@"CFBundleExecutable": @"Madeira"}];
    assert(stsMad.defaultAdapter == LCMHModAdapterModSubfolder);
    assert([stsMad.defaultModSubdir isEqualToString:@"data/game/mods"]);
    assert([stsMad.defaultNexusDomain isEqualToString:@"slaythespire2"]);

    // 6. Darkest Dungeon Native ARM64 (org.aai.darkest.ios) & Madeira (com.aai.darkest.madeira)
    LCMHGameEntry *ddNative = [LCMHGameEntry new];
    ddNative.bundleURL = [tmpDir URLByAppendingPathComponent:@"Darkest.app" isDirectory:YES];
    ddNative.folderName = @"Darkest.app";
    ddNative.bundleId = @"org.aai.darkest.ios";
    ddNative.displayName = @"Darkest Dungeon";
    [LCMHHostBridge classifyGameEntry:ddNative infoPlist:@{@"CFBundleExecutable": @"Darkest"}];
    assert(ddNative.defaultAdapter == LCMHModAdapterModSubfolder);
    assert([ddNative.defaultModSubdir isEqualToString:@"DarkestDungeon/mods"]);
    assert([ddNative.defaultNexusDomain isEqualToString:@"darkestdungeon"] && ddNative.defaultNexusGameId == 804);

    LCMHGameEntry *ddMad = [LCMHGameEntry new];
    ddMad.bundleURL = [tmpDir URLByAppendingPathComponent:@"DDMadeira.app" isDirectory:YES];
    ddMad.folderName = @"DDMadeira.app";
    ddMad.bundleId = @"com.aai.darkest.madeira";
    ddMad.displayName = @"Madeira";
    [LCMHHostBridge classifyGameEntry:ddMad infoPlist:@{@"CFBundleExecutable": @"Madeira"}];
    assert(ddMad.defaultAdapter == LCMHModAdapterModSubfolder);
    assert([ddMad.defaultModSubdir isEqualToString:@"DarkestDungeon/mods"]);

    // 7. DmIOS Switch 1 ports by Title ID (Fate/Samurai Remnant, Dying Light, Sangokushi 14)
    LCMHGameEntry *dl = [LCMHGameEntry new];
    dl.bundleURL = [tmpDir URLByAppendingPathComponent:@"DyingLight.app" isDirectory:YES];
    dl.folderName = @"DyingLight.app";
    dl.bundleId = @"org.nxnative.01008c8012920000";
    dl.displayName = @"消逝的光芒";
    [LCMHHostBridge classifyGameEntry:dl infoPlist:@{@"CFBundleExecutable": @"DmIOS"}];
    assert(dl.defaultAdapter == LCMHModAdapterSwitchOverlay);
    assert([dl.defaultModSubdir isEqualToString:@"mods/romfs"]);
    assert([dl.defaultNexusDomain isEqualToString:@"dyinglight"] && dl.defaultNexusGameId == 793);

    LCMHGameEntry *fate = [LCMHGameEntry new];
    fate.bundleURL = [tmpDir URLByAppendingPathComponent:@"Fate.app" isDirectory:YES];
    fate.folderName = @"Fate.app";
    fate.bundleId = @"org.nxnative.0100b0701aa78000";
    fate.displayName = @"Fate/Samurai Remnant";
    [LCMHHostBridge classifyGameEntry:fate infoPlist:@{@"CFBundleExecutable": @"DmIOS"}];
    assert(fate.defaultAdapter == LCMHModAdapterSwitchOverlay);
    assert([fate.defaultModSubdir isEqualToString:@"mods/romfs"]);
    assert([fate.defaultNexusDomain isEqualToString:@"fatesamurairemnant"]);

    // 8. Compatibility engine check for PRAGMATA (FirstNatives -> yellow, Fluffy outfit -> green Switch 2)
    LCMHNexusModItem *pragFn = [LCMHNexusModItem new];
    pragFn.name = @"Diana Cyber Outfit";
    pragFn.summary = @"Fluffy loose natives/STM outfit";
    pragFn.gameDomain = @"pragmata";
    pragFn.requiredModNames = @[@"FirstNatives"];
    [LCMHNexusClient evaluateCompatibilityForMod:pragFn targetAdapter:LCMHModAdapterREEngineNSW2];
    assert(pragFn.compatLevel == LCMHCompatNeedsCheck);
    assert([pragFn.compatBadgeText containsString:@"转PAK绕过"]);

    LCMHNexusModItem *pragOutfit = [LCMHNexusModItem new];
    pragOutfit.name = @"Diana - Silver Wolf Outfit";
    pragOutfit.summary = @"Replaces Diana outfit mesh and texture";
    pragOutfit.gameDomain = @"pragmata";
    [LCMHNexusClient evaluateCompatibilityForMod:pragOutfit targetAdapter:LCMHModAdapterREEngineNSW2];
    assert(pragOutfit.compatLevel == LCMHCompatLikelyCompatible);
    assert([pragOutfit.compatBadgeText containsString:@"Switch2"]);

    printf("  [PASS] Auto-Classification (PRAGMATA NSW2, RimWorld Port17/Madeira, StS2 Native/Madeira, DarkestDungeon Native/Madeira, Switch DmIOS)\n");
}

static const uint8_t kTestGDeflateFixed216[] = {
    0x04, 0xFB, 0x01, 0x00, 0x01, 0x00, 0x00, 0x00, 0xCC, 0x00, 0x00, 0x00, 0x33, 0x00, 0x00, 0x00,
    0x0C, 0x00, 0x00, 0x00, 0x7F, 0x00, 0x00, 0x00, 0xFF, 0x01, 0x00, 0x00, 0xFF, 0x01, 0x00, 0x00,
    0xFF, 0x01, 0x00, 0x00, 0xEB, 0x01, 0x00, 0x00, 0xAB, 0x00, 0x00, 0x00, 0xAB, 0x00, 0x00, 0x00,
    0xAB, 0x00, 0x00, 0x00, 0x5E, 0x00, 0x00, 0x00, 0x93, 0x00, 0x00, 0x00, 0x2A, 0x00, 0x00, 0x00,
    0x9E, 0x00, 0x00, 0x00, 0x93, 0x00, 0x00, 0x00, 0x2A, 0x00, 0x00, 0x00, 0x06, 0x00, 0x00, 0x00,
    0xA3, 0xEC, 0xFF, 0x7C, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
};

static const uint8_t kTestGDeflateDynamic824[] = {
    0x04, 0xFB, 0x01, 0x00, 0x01, 0x00, 0x00, 0x00, 0x2C, 0x03, 0x00, 0x00, 0xED, 0x9E, 0x31, 0x5A,
    0x9C, 0x5E, 0xE8, 0x01, 0xF6, 0xD2, 0xB5, 0xBB, 0xDA, 0x1C, 0x42, 0x3A, 0xC3, 0x45, 0x1E, 0x20,
    0xEB, 0x15, 0x2F, 0x59, 0x42, 0xEA, 0xEE, 0x9B, 0xA4, 0xAA, 0x54, 0x2F, 0x28, 0xA4, 0x33, 0x55,
    0xBC, 0x15, 0xFE, 0xC0, 0x08, 0xB1, 0x32, 0x45, 0x35, 0x1B, 0x5F, 0x0A, 0x38, 0x64, 0xC3, 0x7C,
    0x48, 0x13, 0x76, 0x6F, 0x38, 0xCB, 0x41, 0x28, 0xB6, 0x36, 0xCE, 0x68, 0x09, 0xA6, 0xC4, 0xEB,
    0x1E, 0xC4, 0x0E, 0xF3, 0x4A, 0x75, 0x8A, 0x8D, 0x3D, 0x72, 0x22, 0xCF, 0x68, 0x29, 0x63, 0x1E,
    0x4D, 0xF5, 0x6D, 0xCD, 0x70, 0xC4, 0x0B, 0x60, 0x54, 0x48, 0x9C, 0x6B, 0x35, 0xB6, 0x81, 0x87,
    0x05, 0xE8, 0x83, 0x75, 0xA5, 0x08, 0x62, 0xC7, 0xB7, 0xE0, 0x25, 0x2B, 0xD1, 0x6E, 0x3E, 0x31,
    0x37, 0x2F, 0x9B, 0x4E, 0x9E, 0xDA, 0xE4, 0xC9, 0x2A, 0x05, 0xF1, 0x39, 0x6C, 0xE2, 0xE2, 0x9E,
    0x84, 0xB7, 0x07, 0x34, 0x7E, 0x07, 0xCB, 0xB0, 0xA0, 0x0C, 0x41, 0xFD, 0xE3, 0xE5, 0x64, 0xFE,
    0x00, 0x85, 0x47, 0x69, 0x3E, 0xF2, 0x09, 0x78, 0xBD, 0x8F, 0x0C, 0x57, 0x6C, 0xFA, 0x9C, 0x76,
    0xA3, 0x1A, 0x59, 0xA5, 0xE7, 0xE7, 0x9E, 0x02, 0xDC, 0xF7, 0xC0, 0x99, 0xA3, 0x07, 0x7E, 0x6E,
    0xD6, 0x7A, 0xE5, 0xF5, 0xD4, 0x8B, 0xB0, 0xE4, 0x7D, 0x3B, 0xF1, 0x61, 0xD0, 0x98, 0xDB, 0xA8,
    0x97, 0x70, 0x6C, 0x6C, 0xB8, 0x7A, 0xE1, 0xBC, 0xF2, 0x60, 0x05, 0xFD, 0x60, 0xED, 0x57, 0x55,
    0xF3, 0x6D, 0xDD, 0xCB, 0x7E, 0xC7, 0x7A, 0x30, 0xFF, 0xC6, 0xEF, 0x95, 0x74, 0x7E, 0x6E, 0x43,
    0x6E, 0x42, 0xE0, 0x61, 0x75, 0xE7, 0xA5, 0xAE, 0x3E, 0x5A, 0x1D, 0xEC, 0xF7, 0x33, 0xA8, 0x0F,
    0x6D, 0xED, 0xCE, 0x19, 0x4F, 0xAD, 0xDC, 0x24, 0x85, 0x8D, 0x7B, 0x0A, 0x4C, 0x2C, 0x1F, 0xF8,
    0xE3, 0x95, 0x4C, 0x95, 0x7E, 0x5B, 0xD8, 0x23, 0x73, 0xFE, 0x7A, 0xFE, 0x3F, 0xEF, 0xC8, 0x0A,
    0xB3, 0xE9, 0x2E, 0x58, 0x3F, 0xD0, 0x57, 0x95, 0x6E, 0x7C, 0x57, 0xB8, 0xBE, 0xCC, 0xAA, 0x2B,
    0xAD, 0x79, 0x91, 0xC6, 0x3D, 0xCD, 0x8D, 0x03, 0x0D, 0x98, 0xB9, 0xAD, 0xE2, 0xE0, 0x84, 0x99,
    0xD6, 0x1D, 0xD2, 0xEB, 0xDC, 0x57, 0x5F, 0xD3, 0x63, 0xCD, 0x09, 0xE0, 0x4E, 0xCF, 0x44, 0x80,
    0x2F, 0xBB, 0x98, 0x7F, 0x7B, 0x36, 0x1B, 0xD4, 0xB0, 0x71, 0x3D, 0x54, 0xEC, 0xAB, 0xC4, 0x13,
    0x0B, 0x3B, 0x35, 0xAE, 0x1D, 0xCF, 0x18, 0x37, 0xA9, 0x88, 0x16, 0xA1, 0x64, 0x07, 0xC7, 0x41,
    0x0E, 0x3B, 0x47, 0x4F, 0x32, 0xB9, 0xA1, 0x9D, 0xDF, 0x5A, 0xE7, 0x6E, 0xF0, 0xFF, 0xF2, 0x6F,
    0xFB, 0x08, 0x53, 0xBF, 0x1F, 0x77, 0xE3, 0x43, 0xF8, 0xC2, 0xB2, 0x79, 0xB5, 0x48, 0x9A, 0x41,
    0xB4, 0x6F, 0x27, 0xE7, 0x47, 0xF8, 0x7A, 0xA7, 0x56, 0xD8, 0x59, 0x5D, 0xD0, 0xBD, 0xB8, 0xB1,
    0xE6, 0x63, 0x86, 0x80, 0x37, 0x06, 0xCD, 0x8B, 0xEF, 0xD0, 0xDF, 0x53, 0xEE, 0x1D, 0xE0, 0x6E,
    0xFD, 0x7F, 0x81, 0xF8, 0x34, 0xFE, 0x89, 0x60, 0x37, 0x0E, 0xF8, 0x7F, 0xA5, 0x97, 0xE9, 0x78,
    0x45, 0xEE, 0x29, 0xE0, 0x30, 0x32, 0xF9, 0x7F, 0xB1, 0x67, 0x8B, 0x74, 0xAC, 0x30, 0x5D, 0x26,
    0xFE, 0xDF, 0x70, 0xCB, 0xBE, 0x25, 0x78, 0x1E, 0x3D, 0x94, 0x3E, 0xDF, 0xE7, 0xE6, 0x1F, 0xFF,
    0xC0, 0xFF, 0xF1, 0x65, 0x61, 0x8B, 0xC6, 0xBF, 0x6C, 0x0E, 0x3B, 0x5B, 0x60, 0x48, 0x00, 0x00,
    0x36, 0x05, 0xFF, 0x6F, 0xBE, 0x2C, 0xD1, 0xF9, 0x9B, 0xCB, 0x87, 0xFE, 0x68, 0x09, 0xFF, 0x71,
    0xEB, 0xFF, 0x56, 0x06, 0xB6, 0xE3, 0x0E, 0x03, 0xFD, 0x4E, 0x39, 0x7F, 0xF7, 0x7D, 0xFC, 0x0C,
    0x9F, 0x97, 0x3E, 0xEA, 0x80, 0xE5, 0x59, 0x61, 0xFD, 0x4D, 0x09, 0x00, 0x81, 0x7B, 0x0F, 0xF8,
    0xD3, 0x7A, 0xF3, 0x7F, 0xFC, 0xEB, 0x5B, 0x87, 0x4E, 0x83, 0x66, 0xF1, 0xF5, 0x53, 0xDC, 0xCE,
    0x02, 0x22, 0x00, 0x00, 0xF0, 0x7F, 0xF1, 0x18, 0xFB, 0xC3, 0x00, 0x00, 0xAD, 0xDE, 0x08, 0x3B,
    0x6F, 0xA7, 0x24, 0x1E, 0xBF, 0xED, 0x03, 0x00, 0xDC, 0xCA, 0x94, 0x0F, 0xE4, 0x03, 0x00, 0x00,
    0x3F, 0x08, 0x7B, 0x74, 0x1B, 0x8C, 0x1F, 0xDC, 0x7D, 0xA9, 0x00, 0x00, 0x7F, 0x08, 0xBD, 0x32,
    0xBF, 0x08, 0x1D, 0xFE, 0xCF, 0x2D, 0x02, 0x0C, 0x1B, 0x00, 0x00, 0x00, 0xDE, 0xB5, 0x68, 0xFC,
    0xF4, 0xFB, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x61, 0x4F, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0xEF, 0x11, 0x00, 0x00, 0xD1, 0xFF, 0x01, 0x00, 0xD5, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x03, 0x00, 0x00, 0x00, 0xFF, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x39, 0x00, 0x00, 0x00,
    0x07, 0x00, 0x00, 0x00, 0xFF, 0x7F, 0xDE, 0x6F, 0x65, 0xE0, 0xFF, 0x00, 0x01, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xDC, 0xDD, 0x5F, 0x00,
    0x5C, 0x29, 0xE0, 0xFF, 0x00, 0x00, 0x00, 0x00, 0xC0, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x06, 0x00, 0x00, 0x00,
    0x7E, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x0F, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00
};

static NSData *BuildGDeflatePackedPC256x256BC7Tex(void) {
    // 256x256 BC7_SRGB (fmt=99), 2 mips: mip 0 = 65536 B (GDeflate dynamic 824B), mip 1 = 16384 B (uncompressed)
    const uint32_t mips = 2;
    const size_t hdrLen = 40 + mips * 16; // 72
    const size_t packedTblLen = mips * 8; // 16
    NSMutableData *out = [NSMutableData dataWithLength:hdrLen + packedTblLen];
    uint8_t *b = (uint8_t *)out.mutableBytes;
    memcpy(b, "TEX\0", 4);
    t_wr32(b + 4, 251111100U);
    t_wr16(b + 8, 256);
    t_wr16(b + 10, 256);
    t_wr16(b + 12, 1);
    t_wr16(b + 14, (uint16_t)((mips << 12) | 1U));
    t_wr32(b + 16, 99U);
    t_wr32(b + 20, (uint32_t)-1);
    t_wr32(b + 24, 0U);
    t_wr32(b + 28, 0x4500U); // PC GDeflate flag!
    t_wr32(b + 32, 0U);
    t_wr32(b + 36, 0U);

    // Mip 0: 256x256 BC7 -> pitch 1024, uncomp 65536
    t_wr64(b + 40, hdrLen);
    t_wr32(b + 48, 1024U);
    t_wr32(b + 52, 65536U);
    // Mip 1: 128x128 BC7 -> pitch 512, uncomp 16384
    t_wr64(b + 56, hdrLen + 65536ULL);
    t_wr32(b + 64, 512U);
    t_wr32(b + 68, 16384U);

    // Packed mip table at hdrLen
    uint32_t m0PackedSz = (uint32_t)sizeof(kTestGDeflateDynamic824);
    t_wr32(b + hdrLen + 0, m0PackedSz);
    t_wr32(b + hdrLen + 4, 0U);
    t_wr32(b + hdrLen + 8, 16384U);
    t_wr32(b + hdrLen + 12, m0PackedSz);

    [out appendBytes:kTestGDeflateDynamic824 length:sizeof(kTestGDeflateDynamic824)];
    NSMutableData *mip1 = [NSMutableData dataWithLength:16384];
    uint8_t *m1 = (uint8_t *)mip1.mutableBytes;
    for (size_t i = 0; i < 16384; i++) m1[i] = (uint8_t)((i * 37U + 11U) & 0xFFU);
    [out appendData:mip1];
    return out;
}

static void TestGDeflateAndSwitch2Textures(void) {
    NSError *err = nil;

    // 1. Real DirectStorage GDeflate Fixed-Huffman (btype=1) vector from PRAGMATA PC mod
    NSData *fixIn = [NSData dataWithBytes:kTestGDeflateFixed216 length:sizeof(kTestGDeflateFixed216)];
    NSData *fixOut = LCMHDecompressGDeflateStream(fixIn, &err);
    assert(fixOut != nil && err == nil && fixOut.length == 65536);
    uLong fixCrc = crc32(0L, (const Bytef *)fixOut.bytes, (uInt)fixOut.length);
    assert((uint32_t)fixCrc == 0x97894D06U);

    // 2. Real DirectStorage GDeflate Dynamic-Huffman (btype=2) vector from PRAGMATA PC mod
    NSData *dynIn = [NSData dataWithBytes:kTestGDeflateDynamic824 length:sizeof(kTestGDeflateDynamic824)];
    NSData *dynOut = LCMHDecompressGDeflateStream(dynIn, &err);
    assert(dynOut != nil && err == nil && dynOut.length == 65536);
    uLong dynCrc = crc32(0L, (const Bytef *)dynOut.bytes, (uInt)dynOut.length);
    assert((uint32_t)dynCrc == 0x46020F1DU);

    // 3. Reject corrupt header cleanly
    NSData *badIn = [@"NOT_GDEFLATE_HEADER" dataUsingEncoding:NSUTF8StringEncoding];
    NSError *badErr = nil;
    assert(LCMHDecompressGDeflateStream(badIn, &badErr) == nil && badErr != nil);

    // 4. End-to-end GDeflate PC .tex.251111100 -> Switch 2 NVN2 -> Deswizzle bit-exact roundtrip!
    NSData *pcGDeflateTex = BuildGDeflatePackedPC256x256BC7Tex();
    BOOL alreadySwiz = YES;
    NSData *sw2Tex = LCMHConvertPCTexNSW2ToSwitch2(pcGDeflateTex, &alreadySwiz, &err);
    assert(sw2Tex != nil && err == nil && !alreadySwiz);
    const uint8_t *sb = (const uint8_t *)sw2Tex.bytes;
    assert(memcmp(sb, "TEX\0", 4) == 0);
    assert(t_rd32(sb + 4) == 251111100U);
    assert(t_rd16(sb + 8) == 256 && t_rd16(sb + 10) == 256);
    assert((t_rd16(sb + 14) >> 12) == 2);
    assert(t_rd32(sb + 20) == 3U);           // Switch 2 swizzleControl == 3
    assert((t_rd32(sb + 28) & 0x4001U) == 0); // GDeflate & streaming bits cleared -> 0x500
    assert(t_rd32(sb + 32) == 3U);           // 256x256 BC7 (64 block rows -> layout=3)
    assert(t_rd32(sb + 36) == 0x000100C9U);  // Switch 2 PRAGMATA marker
    assert((t_rd32(sb + 40 + 12) % 512U) == 0); // mip 0 padded % 512 == 0
    assert((t_rd32(sb + 56 + 12) % 512U) == 0); // mip 1 padded % 512 == 0

    // Idempotency: passing already-converted Switch 2 texture must set alreadySwizzledOut = YES
    NSData *sw2Again = LCMHConvertPCTexNSW2ToSwitch2(sw2Tex, &alreadySwiz, &err);
    assert(sw2Again != nil && alreadySwiz && [sw2Again isEqualToData:sw2Tex]);

    // Inverse deswizzle must reproduce EXACT mip 0 CRC32 (0x46020F1D) and exact mip 1 bytes!
    NSData *deswiz = LCMHDeswizzleSwitch2Tex(sw2Tex, &err);
    assert(deswiz != nil && err == nil);
    const uint8_t *db = (const uint8_t *)deswiz.bytes;
    uint64_t dm0Off = (uint64_t)t_rd32(db + 40) | ((uint64_t)t_rd32(db + 44) << 32);
    uint32_t dm0Sz = t_rd32(db + 52);
    assert(dm0Sz == 65536U);
    uLong rtCrc = crc32(0L, (const Bytef *)(db + dm0Off), (uInt)dm0Sz);
    assert((uint32_t)rtCrc == 0x46020F1DU);

    // 5. PC linear .tex.251111100 with 256-byte row pitch & sub-8x8 tail mips (128x64 BC7, 7 mips -> truncated to 4 mips stopping at 16x8!)
    const uint32_t linMips = 7;
    NSMutableData *pcLin = [NSMutableData dataWithLength:40 + linMips * 16];
    uint8_t *lb = (uint8_t *)pcLin.mutableBytes;
    memcpy(lb, "TEX\0", 4);
    t_wr32(lb + 4, 251111100U);
    t_wr16(lb + 8, 128); t_wr16(lb + 10, 64); t_wr16(lb + 12, 1);
    t_wr16(lb + 14, (uint16_t)((linMips << 12) | 1U));
    t_wr32(lb + 16, 98U); // BC7_UNORM
    t_wr32(lb + 20, (uint32_t)-1);
    t_wr32(lb + 28, 0x0500U);
    NSMutableData *linPayloads = [NSMutableData data];
    NSMutableArray<NSData *> *tightMips = [NSMutableArray array];
    uint64_t lCursor = 40 + linMips * 16;
    uint32_t seed = 0xCAFE1234U;
    for (uint32_t m = 0; m < linMips; m++) {
        uint32_t mw = (128U >> m) ? (128U >> m) : 1U;
        uint32_t mh = (64U >> m) ? (64U >> m) : 1U;
        uint32_t bx = t_ruD(mw, 4U), rows = t_ruD(mh, 4U);
        uint32_t tightRow = bx * 16U;
        uint32_t pcPitch = MAX(256U, ((tightRow + 255U) / 256U) * 256U);
        NSMutableData *tight = [NSMutableData dataWithLength:tightRow * rows];
        NSMutableData *pitched = [NSMutableData dataWithLength:pcPitch * rows];
        uint8_t *tb = (uint8_t *)tight.mutableBytes;
        uint8_t *pb = (uint8_t *)pitched.mutableBytes;
        for (uint32_t y = 0; y < rows; y++) {
            for (uint32_t x = 0; x < tightRow; x++) {
                seed = seed * 1664525U + 1013904223U;
                uint8_t v = (uint8_t)(seed >> 24);
                tb[y * tightRow + x] = v;
                pb[y * pcPitch + x] = v;
            }
        }
        [tightMips addObject:tight];
        uint8_t *me = (uint8_t *)pcLin.mutableBytes + 40 + m * 16;
        t_wr64(me + 0, lCursor);
        t_wr32(me + 8, pcPitch);
        t_wr32(me + 12, (uint32_t)pitched.length);
        [linPayloads appendData:pitched];
        lCursor += pitched.length;
    }
    [pcLin appendData:linPayloads];

    NSData *sw2Lin = LCMHConvertPCTexNSW2ToSwitch2(pcLin, &alreadySwiz, &err);
    assert(sw2Lin != nil && err == nil && !alreadySwiz);
    assert((t_rd16((const uint8_t *)sw2Lin.bytes + 14) >> 12) == 4); // 128x64 -> 64x32 -> 32x16 -> 16x8 (stops before 8x4!)
    NSData *rtLin = LCMHDeswizzleSwitch2Tex(sw2Lin, &err);
    assert(rtLin != nil && err == nil);
    const uint8_t *rb = (const uint8_t *)rtLin.bytes;
    for (uint32_t m = 0; m < 4; m++) {
        uint64_t off = (uint64_t)t_rd32(rb + 40 + m * 16) | ((uint64_t)t_rd32(rb + 44 + m * 16) << 32);
        uint32_t sz = t_rd32(rb + 52 + m * 16);
        assert(sz == tightMips[m].length);
        assert(memcmp(rb + off, tightMips[m].bytes, sz) == 0);
    }

    printf("  [PASS] GDeflate v1 (Real Fixed+Dynamic Vectors) & Switch 2 NVN2 .tex.251111100 Roundtrip\n");
}

static void TestDmIOSOverlayGuardMerge(void) {
    // 1. PRAGMATA Lossless wiped DM_ROMFS_OVERLAY to nil -> restore resolved Documents/mods/romfs
    NSString *env1 = @"# comment\nDM_FPS_TARGET=30\nDM_ROMFS_OVERLAY=mods/romfs\n";
    NSString *m1 = LCMHMergeDmIOSRomFSOverlayValue(env1, @"/var/docs", nil);
    assert([m1 isEqualToString:@"/var/docs/mods/romfs"]);

    // 2. PRAGMATA Scene Textures set <App>/dm/pragmata-textures -> prepend user mods/romfs ahead of it!
    NSString *m2 = LCMHMergeDmIOSRomFSOverlayValue(env1, @"/var/docs/", @"/app/dm/pragmata-textures");
    assert([m2 isEqualToString:@"/var/docs/mods/romfs:/app/dm/pragmata-textures"]);

    // 3. Deduplication when already present
    NSString *m3 = LCMHMergeDmIOSRomFSOverlayValue(env1, @"/var/docs", @"/var/docs/mods/romfs:/app/dm/pragmata-textures");
    assert([m3 isEqualToString:@"/var/docs/mods/romfs:/app/dm/pragmata-textures"]);

    // 4. Empty or unrelated env.txt returns nil (never interferes with unmodded games)
    assert(LCMHMergeDmIOSRomFSOverlayValue(@"DM_FPS_TARGET=60\n", @"/var/docs", @"/app/dm/pragmata-textures") == nil);
    assert(LCMHMergeDmIOSRomFSOverlayValue(nil, @"/var/docs", nil) == nil);

    printf("  [PASS] DmIOS PRAGMATA Lossless DM_ROMFS_OVERLAY Guard Merge Logic\n");
}

static void TestPRAGMATAAndNonSwitchPipelines(NSURL *tmpDir) {
    NSFileManager *fm = NSFileManager.defaultManager;
    LCMHModManager *mgr = [LCMHModManager sharedManager];
    NSError *err = nil;

    // 1. PRAGMATA Switch 2 end-to-end: natives/stm -> natives/NSW2, skip .dds & Copy, pack patch_004.pak, preserve env.txt + add DM_ROMFS_OVERLAY
    LCMHGameEntry *pragGame = [LCMHGameEntry new];
    pragGame.gameKey = [NSString stringWithFormat:@"test_prag_%@", [NSUUID.UUID.UUIDString substringToIndex:6]];
    pragGame.displayName = @"PRAGMATA";
    pragGame.switchTitleId = @"0400C76024710000";
    pragGame.defaultAdapter = LCMHModAdapterREEngineNSW2;
    pragGame.defaultModSubdir = @"mods/romfs";
    pragGame.documentsURL = [tmpDir URLByAppendingPathComponent:@"prag_docs" isDirectory:YES];
    [fm createDirectoryAtURL:pragGame.documentsURL withIntermediateDirectories:YES attributes:nil error:nil];

    NSURL *envURL = [pragGame.documentsURL URLByAppendingPathComponent:@"env.txt"];
    [@"DM_FPS_TARGET=60\nDM_NVN_FB_SNAP=all\n" writeToURL:envURL atomically:YES encoding:NSUTF8StringEncoding error:nil];

    NSMutableData *fakePng = [NSMutableData dataWithLength:1024];
    ((uint8_t *)fakePng.mutableBytes)[0] = 0x89; ((uint8_t *)fakePng.mutableBytes)[1] = 'P';
    ((uint8_t *)fakePng.mutableBytes)[2] = 'N';  ((uint8_t *)fakePng.mutableBytes)[3] = 'G';
    NSData *meshBytes = [@"MESH_251121828_PAYLOAD" dataUsingEncoding:NSUTF8StringEncoding];
    NSData *texBytes = BuildGDeflatePackedPC256x256BC7Tex();
    NSDictionary *pragEntries = @{
        @"mods/showcase.jpg": fakePng,
        @"mods/natives/stm/character/ch/ch01/ch0100/00/ch0100_00.mesh.251121828": meshBytes,
        @"mods/natives/stm/character/GamerJP/Diana.tex.251111100": texBytes,
        @"mods/natives/stm/character/GamerJP/Diana.dds": [@"RAW_DDS_SKIP" dataUsingEncoding:NSUTF8StringEncoding],
        @"mods/natives/stm/character/ch/ch01/ch0171/00/ch0171_00.mesh - Copy.251121828": meshBytes,
    };
    NSURL *pragZip = [tmpDir URLByAppendingPathComponent:@"prag_silverwolf.zip"];
    assert([LCMHZipArchive createZipAtURL:pragZip fromEntries:pragEntries error:&err]);

    __block BOOL done = NO;
    __block LCMHModRecord *rec = nil;
    __block NSError *impErr = nil;
    [mgr importModFromURL:pragZip intoGame:pragGame displayName:@"Diana - Silver Wolf" author:@"Gamer JP" version:@"1.0" nexusDomain:@"pragmata" nexusModId:77 progress:nil completion:^(LCMHModRecord *r, NSError *e) {
        rec = r; impErr = e; done = YES;
    }];
    SpinUntilDone(&done, 15.0);
    assert(rec != nil && impErr == nil && rec.enabled);

    NSURL *pragPak = [pragGame.documentsURL URLByAppendingPathComponent:@"mods/romfs/re_chunk_000.pak.patch_004.pak"];
    assert([fm fileExistsAtPath:pragPak.path]);
    LCMHKPKAInfo pinfo = LCMHInspectKPKAPakAtURL(pragPak);
    assert(pinfo.valid && !pinfo.isEncrypted && pinfo.majorVersion == 4 && pinfo.minorVersion == 2 && pinfo.feature == 0x20 && pinfo.totalFiles == 2);

    // Verify KPKA v4.2 contains sorted natives/NSW2/... hashes, (0x80000, 0) chunk header, and Switch 2 converted TEX!
    NSData *pakData = [NSData dataWithContentsOfURL:pragPak];
    const uint8_t *pb = (const uint8_t *)pakData.bytes;
    uint64_t expectedMeshHash = LCMHREEnginePathHash64(@"natives/NSW2/character/ch/ch01/ch0100/00/ch0100_00.mesh.251121828");
    uint64_t expectedTexHash = LCMHREEnginePathHash64(@"natives/NSW2/character/GamerJP/Diana.tex.251111100");
    uint64_t h0 = 0, h1 = 0;
    memcpy(&h0, pb + 16, 8);
    memcpy(&h1, pb + 16 + 48, 8);
    assert((h0 == expectedMeshHash && h1 == expectedTexHash) || (h0 == expectedTexHash && h1 == expectedMeshHash));
    assert(h0 < h1); // Sorted ascending
    // Verify KPKA v4.2 8-byte chunk header (0x80000, 0) right after the 2*48-byte entry table
    assert(t_rd32(pb + 16 + 2 * 48) == 0x00080000U && t_rd32(pb + 16 + 2 * 48 + 4) == 0U);
    // Verify Diana.tex.251111100 payload inside patch_004.pak was converted to Switch 2 NVN2 (swizzle=3, marker=0x100C9)
    size_t texRecOff = (h0 == expectedTexHash) ? 16 : (16 + 48);
    uint64_t texPayloadOff = (uint64_t)t_rd32(pb + texRecOff + 8) | ((uint64_t)t_rd32(pb + texRecOff + 12) << 32);
    assert(texPayloadOff + 40 <= pakData.length);
    assert(memcmp(pb + texPayloadOff, "TEX\0", 4) == 0);
    assert(t_rd32(pb + texPayloadOff + 20) == 3U);
    assert(t_rd32(pb + texPayloadOff + 36) == 0x000100C9U);

    // Verify env.txt preserved user keys AND added DM_ROMFS_OVERLAY=mods/romfs idempotently
    NSString *envAfter = [NSString stringWithContentsOfURL:envURL encoding:NSUTF8StringEncoding error:nil];
    assert([envAfter containsString:@"DM_FPS_TARGET=60"]);
    assert([envAfter containsString:@"DM_NVN_FB_SNAP=all"]);
    assert([envAfter containsString:@"DM_ROMFS_OVERLAY=mods/romfs"]);
    assert(LCMHEnsureDmIOSEnvOverlay(pragGame.documentsURL, @"mods/romfs", nil));
    NSString *envAfter2 = [NSString stringWithContentsOfURL:envURL encoding:NSUTF8StringEncoding error:nil];
    assert([envAfter2 isEqualToString:envAfter]); // Strict idempotency!

    // Verify chaining with an existing custom overlay preserves it
    NSURL *chainDocs = [tmpDir URLByAppendingPathComponent:@"chain_docs" isDirectory:YES];
    [fm createDirectoryAtURL:chainDocs withIntermediateDirectories:YES attributes:nil error:nil];
    [@"DM_ROMFS_OVERLAY=user_custom\n" writeToURL:[chainDocs URLByAppendingPathComponent:@"env.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    assert(LCMHEnsureDmIOSEnvOverlay(chainDocs, @"mods/romfs", nil));
    NSString *chainTxt = [NSString stringWithContentsOfURL:[chainDocs URLByAppendingPathComponent:@"env.txt"] encoding:NSUTF8StringEncoding error:nil];
    assert([chainTxt containsString:@"DM_ROMFS_OVERLAY=mods/romfs:user_custom"]);

    done = NO;
    [mgr deleteMod:rec forGame:pragGame completion:^(BOOL ok, NSString *m) { assert(ok); done = YES; }];
    SpinUntilDone(&done, 10.0);
    assert(![fm fileExistsAtPath:pragPak.path]);

    // 2. RimWorld Port17 Per-Mod Subfolder deployment (Documents/game/Mods/<ModFolder>/About/About.xml)
    LCMHGameEntry *rwGame = [LCMHGameEntry new];
    rwGame.gameKey = [NSString stringWithFormat:@"test_rw_%@", [NSUUID.UUID.UUIDString substringToIndex:6]];
    rwGame.displayName = @"Port17";
    rwGame.defaultAdapter = LCMHModAdapterModSubfolder;
    rwGame.defaultModSubdir = @"game/Mods";
    rwGame.documentsURL = [tmpDir URLByAppendingPathComponent:@"rw_docs" isDirectory:YES];
    [fm createDirectoryAtURL:rwGame.documentsURL withIntermediateDirectories:YES attributes:nil error:nil];

    NSData *aboutXml = [@"<ModMetaData><name>Harmony</name></ModMetaData>" dataUsingEncoding:NSUTF8StringEncoding];
    NSData *dllBytes = [@"MZ_MANAGED_IL" dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *rwEntries1 = @{
        @"Release-v3/HarmonyMod/About/About.xml": aboutXml,
        @"Release-v3/HarmonyMod/Assemblies/0Harmony.dll": dllBytes,
    };
    NSURL *rwZip1 = [tmpDir URLByAppendingPathComponent:@"harmony_rw.zip"];
    assert([LCMHZipArchive createZipAtURL:rwZip1 fromEntries:rwEntries1 error:&err]);

    done = NO; rec = nil; impErr = nil;
    [mgr importModFromURL:rwZip1 intoGame:rwGame displayName:@"Harmony" author:@"pardeike" version:@"3.0" nexusDomain:@"rimworld" nexusModId:1 progress:nil completion:^(LCMHModRecord *r, NSError *e) {
        rec = r; impErr = e; done = YES;
    }];
    SpinUntilDone(&done, 15.0);
    assert(rec != nil && impErr == nil);
    NSURL *rwDeployedAbout = [rwGame.documentsURL URLByAppendingPathComponent:@"game/Mods/HarmonyMod/About/About.xml"];
    NSURL *rwWrongFlatAbout = [rwGame.documentsURL URLByAppendingPathComponent:@"game/Mods/About/About.xml"];
    assert([fm fileExistsAtPath:rwDeployedAbout.path]);
    assert(![fm fileExistsAtPath:rwWrongFlatAbout.path]);

    // Import second RimWorld mod whose About/About.xml is right at archive root -> must auto-wrap in its own subfolder!
    NSDictionary *rwEntries2 = @{@"About/About.xml": aboutXml};
    NSURL *rwZip2 = [tmpDir URLByAppendingPathComponent:@"colonist_mod.zip"];
    assert([LCMHZipArchive createZipAtURL:rwZip2 fromEntries:rwEntries2 error:&err]);
    __block LCMHModRecord *rec2 = nil;
    done = NO; impErr = nil;
    [mgr importModFromURL:rwZip2 intoGame:rwGame displayName:@"ColonistHUD" author:@"A" version:@"1.0" nexusDomain:@"rimworld" nexusModId:2 progress:nil completion:^(LCMHModRecord *r, NSError *e) {
        rec2 = r; impErr = e; done = YES;
    }];
    SpinUntilDone(&done, 15.0);
    assert(rec2 != nil && impErr == nil);
    NSURL *rw2About = [rwGame.documentsURL URLByAppendingPathComponent:@"game/Mods/ColonistHUD/About/About.xml"];
    assert([fm fileExistsAtPath:rw2About.path]);

    // Disable Mod 1 -> HarmonyMod/ directory completely pruned, ColonistHUD untouched!
    done = NO;
    [mgr setMod:rec enabled:NO forGame:rwGame completion:^(BOOL ok, NSString *m) { assert(ok); done = YES; }];
    SpinUntilDone(&done, 10.0);
    assert(![fm fileExistsAtPath:[rwGame.documentsURL URLByAppendingPathComponent:@"game/Mods/HarmonyMod"].path]);
    assert([fm fileExistsAtPath:rw2About.path]);

    done = NO; [mgr deleteMod:rec forGame:rwGame completion:^(BOOL ok, NSString *m) { done = YES; }]; SpinUntilDone(&done, 10.0);
    done = NO; [mgr deleteMod:rec2 forGame:rwGame completion:^(BOOL ok, NSString *m) { done = YES; }]; SpinUntilDone(&done, 10.0);

    // 3. Slay the Spire 2 Native (Documents/mods/<ModFolder>/ + protect .sts2compat_cache & steam-workshop-*) + single .pck import!
    LCMHGameEntry *stsGame = [LCMHGameEntry new];
    stsGame.gameKey = [NSString stringWithFormat:@"test_sts2_%@", [NSUUID.UUID.UUIDString substringToIndex:6]];
    stsGame.displayName = @"杀戮尖塔2 0.114.0";
    stsGame.defaultAdapter = LCMHModAdapterModSubfolder;
    stsGame.defaultModSubdir = @"mods";
    stsGame.documentsURL = [tmpDir URLByAppendingPathComponent:@"sts2_docs" isDirectory:YES];
    NSURL *stsCacheFile = [stsGame.documentsURL URLByAppendingPathComponent:@"mods/.sts2compat_cache/cached.bin"];
    [fm createDirectoryAtURL:stsCacheFile.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    [@"KEEP" writeToURL:stsCacheFile atomically:YES encoding:NSUTF8StringEncoding error:nil];

    NSURL *pckFile = [tmpDir URLByAppendingPathComponent:@"CustomCardPack.pck"];
    [@"GDPC_TEST_PCK_PAYLOAD" writeToURL:pckFile atomically:YES encoding:NSUTF8StringEncoding error:nil];
    assert(LCMHDetectArchiveFormatAtURL(pckFile) == LCMHArchiveFormatSingleModFile);

    done = NO; rec = nil; impErr = nil;
    [mgr importModFromURL:pckFile intoGame:stsGame displayName:@"CustomCardPack" author:@"StS" version:@"1.0" nexusDomain:@"slaythespire2" nexusModId:5 progress:nil completion:^(LCMHModRecord *r, NSError *e) {
        rec = r; impErr = e; done = YES;
    }];
    SpinUntilDone(&done, 15.0);
    assert(rec != nil && impErr == nil);
    NSURL *deployedPck = [stsGame.documentsURL URLByAppendingPathComponent:@"mods/CustomCardPack/CustomCardPack.pck"];
    assert([fm fileExistsAtPath:deployedPck.path]);

    done = NO; [mgr deleteMod:rec forGame:stsGame completion:^(BOOL ok, NSString *m) { assert(ok); done = YES; }]; SpinUntilDone(&done, 10.0);
    assert(![fm fileExistsAtPath:deployedPck.path]);
    assert([fm fileExistsAtPath:stsCacheFile.path]); // Sibling .sts2compat_cache untouched!

    // 4. Darkest Dungeon Native (Documents/DarkestDungeon/mods/<ModFolder>/project.xml)
    LCMHGameEntry *ddGame = [LCMHGameEntry new];
    ddGame.gameKey = [NSString stringWithFormat:@"test_dd_%@", [NSUUID.UUID.UUIDString substringToIndex:6]];
    ddGame.displayName = @"Darkest Dungeon";
    ddGame.defaultAdapter = LCMHModAdapterModSubfolder;
    ddGame.defaultModSubdir = @"DarkestDungeon/mods";
    ddGame.documentsURL = [tmpDir URLByAppendingPathComponent:@"dd_docs" isDirectory:YES];
    [fm createDirectoryAtURL:ddGame.documentsURL withIntermediateDirectories:YES attributes:nil error:nil];

    NSDictionary *ddEntries = @{
        @"HeroWrapper/SilverKnight/project.xml": [@"<project><Title>Silver Knight</Title></project>" dataUsingEncoding:NSUTF8StringEncoding],
        @"HeroWrapper/SilverKnight/heroes/sk.info.darkest": [@"hero_data" dataUsingEncoding:NSUTF8StringEncoding],
    };
    NSURL *ddZip = [tmpDir URLByAppendingPathComponent:@"dd_hero.zip"];
    assert([LCMHZipArchive createZipAtURL:ddZip fromEntries:ddEntries error:&err]);

    done = NO; rec = nil; impErr = nil;
    [mgr importModFromURL:ddZip intoGame:ddGame displayName:@"Silver Knight" author:@"DD" version:@"1.0" nexusDomain:@"darkestdungeon" nexusModId:12 progress:nil completion:^(LCMHModRecord *r, NSError *e) {
        rec = r; impErr = e; done = YES;
    }];
    SpinUntilDone(&done, 15.0);
    assert(rec != nil && impErr == nil);
    assert([fm fileExistsAtPath:[ddGame.documentsURL URLByAppendingPathComponent:@"DarkestDungeon/mods/SilverKnight/project.xml"].path]);
    done = NO; [mgr deleteMod:rec forGame:ddGame completion:^(BOOL ok, NSString *m) { done = YES; }]; SpinUntilDone(&done, 10.0);

    // 5. DmIOS Switch Overlay (Atmosphere romfs/ unwrap + auto env.txt)
    LCMHGameEntry *swGame = [LCMHGameEntry new];
    swGame.gameKey = [NSString stringWithFormat:@"test_sw_%@", [NSUUID.UUID.UUIDString substringToIndex:6]];
    swGame.displayName = @"Dying Light";
    swGame.defaultAdapter = LCMHModAdapterSwitchOverlay;
    swGame.defaultModSubdir = @"mods/romfs";
    swGame.documentsURL = [tmpDir URLByAppendingPathComponent:@"sw_docs" isDirectory:YES];
    [fm createDirectoryAtURL:swGame.documentsURL withIntermediateDirectories:YES attributes:nil error:nil];

    NSDictionary *swEntries = @{
        @"atmosphere/contents/01008C8012920000/romfs/DW/Data3.pak": [@"SWITCH_OVERLAY_DATA" dataUsingEncoding:NSUTF8StringEncoding],
    };
    NSURL *swZip = [tmpDir URLByAppendingPathComponent:@"dl_switch.zip"];
    assert([LCMHZipArchive createZipAtURL:swZip fromEntries:swEntries error:&err]);

    done = NO; rec = nil; impErr = nil;
    [mgr importModFromURL:swZip intoGame:swGame displayName:@"DL Texture Pack" author:@"SW" version:@"1.0" nexusDomain:@"dyinglight" nexusModId:88 progress:nil completion:^(LCMHModRecord *r, NSError *e) {
        rec = r; impErr = e; done = YES;
    }];
    SpinUntilDone(&done, 15.0);
    assert(rec != nil && impErr == nil);
    assert([fm fileExistsAtPath:[swGame.documentsURL URLByAppendingPathComponent:@"mods/romfs/DW/Data3.pak"].path]);
    NSString *swEnv = [NSString stringWithContentsOfURL:[swGame.documentsURL URLByAppendingPathComponent:@"env.txt"] encoding:NSUTF8StringEncoding error:nil];
    assert([swEnv containsString:@"DM_ROMFS_OVERLAY=mods/romfs"]);
    done = NO; [mgr deleteMod:rec forGame:swGame completion:^(BOOL ok, NSString *m) { done = YES; }]; SpinUntilDone(&done, 10.0);

    printf("  [PASS] PRAGMATA NSW2 PAK+env.txt, RimWorld Port17, StS2 .pck, DarkestDungeon, & DmIOS Switch Overlay End-to-End\n");
}

static NSData *BuildSyntheticDmRomFSImage(NSData *basePak, NSData *patchPak, NSString *patchFileName, NSData *runtimeArgsData) {
    // DMROMFS1 layout: 32B header + payload blobs + 6 * 24B entries + UTF-8 string pool
    // Entry 0: root dir (children 1..3)
    // Entry 1: dir "natives" (child 4)
    // Entry 2: file "re_chunk_000.pak"
    // Entry 3: file patchFileName
    // Entry 4: dir "NSW2" (child 5)
    // Entry 5: file "runtime.args"
    NSMutableData *img = [NSMutableData dataWithLength:32];
    uint64_t off0 = img.length;
    [img appendData:basePak];
    uint64_t off1 = img.length;
    [img appendData:patchPak];
    uint64_t off2 = img.length;
    [img appendData:runtimeArgsData];
    uint64_t ioff = img.length;

    NSMutableData *pool = [NSMutableData data];
    uint32_t (^addStr)(NSString *) = ^uint32_t(NSString *s) {
        uint32_t pos = (uint32_t)pool.length;
        NSData *utf8 = [s dataUsingEncoding:NSUTF8StringEncoding];
        [pool appendData:utf8];
        return pos;
    };

    uint32_t nRoot = addStr(@"");
    uint32_t nNat = addStr(@"natives");
    uint32_t nBase = addStr(@"re_chunk_000.pak");
    uint32_t nPatch = addStr(patchFileName);
    uint32_t nNsw2 = addStr(@"NSW2");
    uint32_t nRA = addStr(@"runtime.args");

    uint8_t ents[6 * 24];
    memset(ents, 0, sizeof(ents));
    uint8_t *entsPtr = ents;
    void (^setEnt)(int, uint64_t, uint64_t, uint32_t, uint16_t, uint8_t) =
        ^(int idx, uint64_t a, uint64_t b, uint32_t nameOff, uint16_t nlen, uint8_t type) {
            uint8_t *e = entsPtr + idx * 24;
            t_wr64(e + 0, a);
            t_wr64(e + 8, b);
            t_wr32(e + 16, nameOff);
            t_wr16(e + 20, nlen);
            e[22] = type;
            e[23] = 0;
        };

    setEnt(0, 1, 3, nRoot, 0, 0);
    setEnt(1, 4, 1, nNat, 7, 0);
    setEnt(2, off0, (uint64_t)basePak.length, nBase, 16, 1);
    setEnt(3, off1, (uint64_t)patchPak.length, nPatch, (uint16_t)patchFileName.length, 1);
    setEnt(4, 5, 1, nNsw2, 4, 0);
    setEnt(5, off2, (uint64_t)runtimeArgsData.length, nRA, 12, 1);

    [img appendBytes:ents length:sizeof(ents)];
    [img appendData:pool];

    uint64_t isz = (uint64_t)sizeof(ents) + (uint64_t)pool.length;
    uint8_t *hdr = (uint8_t *)img.mutableBytes;
    memcpy(hdr, "DMROMFS1", 8);
    t_wr64(hdr + 8, ioff);
    t_wr64(hdr + 16, isz);
    t_wr64(hdr + 24, 6ULL);
    return img;
}

static void TestAutoProbeAndSelfHeal(NSURL *tmpDir) {
    NSFileManager *fm = NSFileManager.defaultManager;
    LCMHModManager *mgr = [LCMHModManager sharedManager];
    NSError *err = nil;

    // 1. Build a real KPKA v4.2 PAK containing an official Switch 2 NVN2 .tex.251111100 and pack into DMROMFS1 romfs.img
    NSData *pcTex = BuildGDeflatePackedPC256x256BC7Tex();
    BOOL alreadySwiz = NO;
    NSData *officialSw2Tex = LCMHConvertPCTexNSW2ToSwitch2(pcTex, &alreadySwiz, &err);
    assert(officialSw2Tex != nil && err == nil && !alreadySwiz);

    NSURL *fakePakRoot = [tmpDir URLByAppendingPathComponent:@"probe_pak_root" isDirectory:YES];
    NSURL *fakeTexURL = [fakePakRoot URLByAppendingPathComponent:@"natives/NSW2/char/hero.tex.251111100"];
    [fm createDirectoryAtURL:fakeTexURL.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil];
    assert([officialSw2Tex writeToURL:fakeTexURL atomically:YES]);

    NSURL *basePakURL = [tmpDir URLByAppendingPathComponent:@"probe_base.pak"];
    NSUInteger packedCnt = 0;
    assert(LCMHBuildMergedKPKAPakFromRootsEx(@[fakePakRoot], basePakURL, NO, YES, &packedCnt, &err));
    assert(packedCnt == 1);
    NSData *basePakData = [NSData dataWithContentsOfURL:basePakURL];
    assert(basePakData.length > 64);

    // Brand-new UNKNOWN Capcom Switch 2 Title ID (never hardcoded in built-in rules!)
    LCMHGameEntry *unknownRE = [LCMHGameEntry new];
    unknownRE.gameKey = [NSString stringWithFormat:@"test_probe_re_%@", [NSUUID.UUID.UUIDString substringToIndex:6]];
    unknownRE.bundleURL = [tmpDir URLByAppendingPathComponent:@"UnknownCapcom.app" isDirectory:YES];
    unknownRE.folderName = @"UnknownCapcom.app";
    unknownRE.bundleId = @"org.nxnative.0400999988880000";
    unknownRE.displayName = @"Unknown Future RE9";
    unknownRE.documentsURL = [tmpDir URLByAppendingPathComponent:@"unknown_re_docs" isDirectory:YES];
    [fm createDirectoryAtURL:unknownRE.bundleURL withIntermediateDirectories:YES attributes:nil error:nil];
    [fm createDirectoryAtURL:unknownRE.documentsURL withIntermediateDirectories:YES attributes:nil error:nil];

    // Build genuine UTF-16LE BOM runtime.args with /Environment/Package/PatchVersion:4
    NSMutableData *stockRA = [NSMutableData dataWithBytes:"\xFF\xFE" length:2];
    NSString *raStr = @"/App/Region/Value:WW\r\n/Environment/Package/PatchVersion:4\r\n/BuildFarm/Platform:NSW2\r\n";
    [stockRA appendData:[raStr dataUsingEncoding:NSUTF16LittleEndianStringEncoding]];
    assert(LCMHParseRuntimeArgsPatchVersion(stockRA) == 4);

    NSData *romfsImg = BuildSyntheticDmRomFSImage(basePakData, basePakData, @"re_chunk_000.pak.patch_004.pak", stockRA);
    NSURL *romfsURL = [unknownRE.documentsURL URLByAppendingPathComponent:@"romfs.img"];
    assert([romfsImg writeToURL:romfsURL atomically:YES]);

    LCMHGameProbeResult *probe = LCMHProbeInstalledGame(unknownRE);
    assert(probe.foundRomFS && probe.romFSIsImage);
    assert(probe.isREEngine && probe.isSwitch2);
    assert(probe.kpkaMajor == 4 && probe.kpkaMinor == 2 && probe.kpkaFeature == 0x20 && probe.usesKPKAv42);
    assert(probe.officialMaxPatchIndex == 4 && probe.suggestedPatchIndex == 5);
    assert([probe.runtimeArgsRelPath isEqualToString:@"natives/NSW2/runtime.args"] && probe.runtimeArgsPatchVersion == 4);
    assert(probe.probedTexVersion == 251111100U && probe.probedTexSwizzle == 3 && probe.probedTexMarker == 0x000100C9U);

    // Verify classifyGameEntry auto-detects unknown Switch 2 RE Engine purely via RomFS probe!
    [LCMHHostBridge classifyGameEntry:unknownRE infoPlist:@{@"CFBundleExecutable": @"DmIOS"}];
    assert(unknownRE.defaultAdapter == LCMHModAdapterREEngineNSW2);
    assert([unknownRE.defaultModSubdir isEqualToString:@"mods/romfs"]);
    assert([unknownRE.switchTitleId isEqualToString:@"0400999988880000"]);

    // Verify bundled <App>/dm/* overlay patch_006 bumps officialMaxPatchIndex to 6 -> suggestedPatchIndex 7!
    NSURL *bundledOvDir = [unknownRE.bundleURL URLByAppendingPathComponent:@"dm/pragmata-textures" isDirectory:YES];
    [fm createDirectoryAtURL:bundledOvDir withIntermediateDirectories:YES attributes:nil error:nil];
    NSURL *bundledPatch6 = [bundledOvDir URLByAppendingPathComponent:@"re_chunk_000.pak.patch_006.pak"];
    assert([basePakData writeToURL:bundledPatch6 atomically:YES]);
    LCMHGameProbeResult *probeWithOv = LCMHProbeInstalledGame(unknownRE);
    assert(probeWithOv.hasBundledOverlay && probeWithOv.officialMaxPatchIndex == 6 && probeWithOv.suggestedPatchIndex == 7);
    [fm removeItemAtURL:bundledOvDir error:nil]; // Remove for self-heal test below (back to patch_004 -> 005)

    // 2. Unknown non-Switch game directory sniffer (BepInEx/plugins & Godot .pck)
    LCMHGameEntry *unknownUnity = [LCMHGameEntry new];
    unknownUnity.bundleURL = [tmpDir URLByAppendingPathComponent:@"IndieUnity.app" isDirectory:YES];
    unknownUnity.folderName = @"IndieUnity.app";
    unknownUnity.bundleId = @"com.indie.unknownunity";
    unknownUnity.displayName = @"Unknown Indie Unity";
    unknownUnity.documentsURL = [tmpDir URLByAppendingPathComponent:@"unknown_unity_docs" isDirectory:YES];
    [fm createDirectoryAtURL:[unknownUnity.documentsURL URLByAppendingPathComponent:@"BepInEx/plugins" isDirectory:YES]
         withIntermediateDirectories:YES attributes:nil error:nil];
    [LCMHHostBridge classifyGameEntry:unknownUnity infoPlist:@{@"CFBundleExecutable": @"IndieUnity"}];
    assert(unknownUnity.defaultAdapter == LCMHModAdapterModSubfolder);
    assert([unknownUnity.defaultModSubdir isEqualToString:@"BepInEx/plugins"]);

    LCMHGameEntry *unknownGodot = [LCMHGameEntry new];
    unknownGodot.bundleURL = [tmpDir URLByAppendingPathComponent:@"IndieGodot.app" isDirectory:YES];
    unknownGodot.folderName = @"IndieGodot.app";
    unknownGodot.bundleId = @"com.indie.unknowngodot";
    unknownGodot.displayName = @"Unknown Indie Godot";
    unknownGodot.documentsURL = [tmpDir URLByAppendingPathComponent:@"unknown_godot_docs" isDirectory:YES];
    [fm createDirectoryAtURL:unknownGodot.bundleURL withIntermediateDirectories:YES attributes:nil error:nil];
    [fm createDirectoryAtURL:unknownGodot.documentsURL withIntermediateDirectories:YES attributes:nil error:nil];
    [@"GDPC_MOCK" writeToURL:[unknownGodot.bundleURL URLByAppendingPathComponent:@"game.pck"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [LCMHHostBridge classifyGameEntry:unknownGodot infoPlist:@{@"CFBundleExecutable": @"GodotRunner"}];
    assert(unknownGodot.defaultAdapter == LCMHModAdapterModSubfolder);
    assert([unknownGodot.defaultModSubdir isEqualToString:@"mods"]);

    // 3. Hot-updatable remote profiles.json parser + path-traversal rejection + matcher
    NSString *sampleProfilesJSON =
        @"{\"schema\":1,\"profiles\":["
         "{\"match\":\"0400999988880000\",\"adapter\":\"re_nsw2\",\"modSubdir\":\"mods/romfs\","
          "\"nexusDomain\":\"residentevil9\",\"nexusGameId\":9999,\"kpkaVersion\":2,\"minBasePatch\":4},"
         "{\"match\":\"unsafe_game\",\"adapter\":\"subfolder\",\"modSubdir\":\"../../etc/passwd\"}"
        "]}";
    NSError *profErr = nil;
    NSArray<LCMHRemoteGameProfile *> *parsedProfs =
        LCMHParseRemoteProfilesJSONData([sampleProfilesJSON dataUsingEncoding:NSUTF8StringEncoding], &profErr);
    assert(profErr == nil && parsedProfs.count == 2);
    LCMHRemoteGameProfile *mRE9 = LCMHMatchRemoteProfile(@"org.nxnative.0400999988880000 unknown", parsedProfs);
    assert(mRE9 != nil && mRE9.adapter == LCMHModAdapterREEngineNSW2 && [mRE9.nexusDomain isEqualToString:@"residentevil9"] && mRE9.kpkaVersion == 2);
    LCMHRemoteGameProfile *mUnsafe = LCMHMatchRemoteProfile(@"unsafe_game", parsedProfs);
    assert(mUnsafe != nil && mUnsafe.modSubdir == nil); // Path traversal safely rejected!

    // 4. End-to-end Health Check & One-Tap Self-Heal (unconverted PC .tex + slot collision + KPKA v4.0 + missing env.txt)
    NSDictionary *modEntries = @{
        @"natives/stm/character/hero/suit.tex.251111100": pcTex,
    };
    NSURL *modZip = [tmpDir URLByAppendingPathComponent:@"re9_suit.zip"];
    assert([LCMHZipArchive createZipAtURL:modZip fromEntries:modEntries error:&err]);

    __block BOOL done = NO;
    __block LCMHModRecord *rec = nil;
    __block NSError *impErr = nil;
    [mgr importModFromURL:modZip intoGame:unknownRE displayName:@"Hero Suit" author:@"Tester" version:@"1.0" nexusDomain:@"residentevil9" nexusModId:1 progress:nil completion:^(LCMHModRecord *r, NSError *e) {
        rec = r; impErr = e; done = YES;
    }];
    SpinUntilDone(&done, 15.0);
    assert(rec != nil && impErr == nil && rec.enabled);

    // Initially auto-probed official patch_004 -> deployed to collision-free patch_005.pak (KPKA v4.2) AND patched runtime.args PatchVersion 4->5!
    NSURL *patch5URL = [unknownRE.documentsURL URLByAppendingPathComponent:@"mods/romfs/re_chunk_000.pak.patch_005.pak"];
    NSURL *overlayRA = [unknownRE.documentsURL URLByAppendingPathComponent:@"mods/romfs/natives/NSW2/runtime.args"];
    assert([fm fileExistsAtPath:patch5URL.path]);
    assert([fm fileExistsAtPath:overlayRA.path]);
    NSData *ovRAData = [NSData dataWithContentsOfURL:overlayRA];
    assert(ovRAData.length >= 2 && ((const uint8_t *)ovRAData.bytes)[0] == 0xFF && ((const uint8_t *)ovRAData.bytes)[1] == 0xFE);
    assert(LCMHParseRuntimeArgsPatchVersion(ovRAData) == 5);

    // Deleting overlay runtime.args while patch_005 is active must be caught by Health Check!
    [fm removeItemAtURL:overlayRA error:nil];
    LCMHHealthReport *raMissReport = [mgr runHealthCheckForGame:unknownRE];
    assert(raMissReport.errorCount >= 1 && raMissReport.canAutoRepair);

    // Now intentionally break 4 things to simulate legacy v1.3.0 upgrade + game update collision:
    // (a) Overwrite staged tex with unconverted PC GDeflate tex
    NSURL *stagedTex = [[[LCMHStagingRootURL() URLByAppendingPathComponent:LCMHSanitizeIdentifier(unknownRE.gameKey) isDirectory:YES]
                          URLByAppendingPathComponent:LCMHSanitizeIdentifier(rec.stagedFolderName) isDirectory:YES]
                         URLByAppendingPathComponent:@"pak_root/natives/NSW2/character/hero/suit.tex.251111100"];
    assert([fm fileExistsAtPath:stagedTex.path]);
    assert([pcTex writeToURL:stagedTex atomically:YES]);

    // (b) Force colliding slot 4 + wrong KPKA v4.0 override and rebuild
    mgr.mhrisePatchIndex = 4;
    LCMHGameOverrideConfig *badOv = [mgr overrideConfigForGameKey:unknownRE.gameKey];
    badOv.kpkaVersionOverride = 0; // force v4.0
    [mgr setOverrideConfig:badOv forGameKey:unknownRE.gameKey];
    done = NO;
    [mgr rebuildMHRiseDeploymentForGame:unknownRE completion:^(BOOL ok, NSString *m) { assert(ok); done = YES; }];
    SpinUntilDone(&done, 15.0);

    NSURL *patch4URL = [unknownRE.documentsURL URLByAppendingPathComponent:@"mods/romfs/re_chunk_000.pak.patch_004.pak"];
    assert([fm fileExistsAtPath:patch4URL.path]);
    LCMHKPKAInfo badInfo = LCMHInspectKPKAPakAtURL(patch4URL);
    assert(badInfo.valid && badInfo.minorVersion == 0);

    // (c) Delete env.txt and write a log.txt showing launcher clobber
    [fm removeItemAtURL:[unknownRE.documentsURL URLByAppendingPathComponent:@"env.txt"] error:nil];
    [@"boot: env DM_ROMFS_OVERLAY=/app/dm/pragmata-textures\nselective scene textures enabled\n"
        writeToURL:[unknownRE.documentsURL URLByAppendingPathComponent:@"log.txt"]
        atomically:YES encoding:NSUTF8StringEncoding error:nil];

    // Run Health Check -> must detect errors & warnings and offer Auto-Repair!
    LCMHHealthReport *badReport = [mgr runHealthCheckForGame:unknownRE];
    assert(badReport.errorCount >= 2);   // missing env.txt + slot collision with official patch_004
    assert(badReport.warningCount >= 2); // KPKA v4.0 + unconverted PC .tex + log warning
    assert(badReport.canAutoRepair);

    // Trigger One-Tap Self-Heal!
    __block BOOL healOK = NO;
    done = NO;
    [mgr repairAndReprobeGame:unknownRE completion:^(BOOL ok, NSString *msg) {
        healOK = ok;
        done = YES;
    }];
    SpinUntilDone(&done, 15.0);
    assert(healOK);

    // Verify all 4 issues are automatically fixed!
    assert(![fm fileExistsAtPath:patch4URL.path]); // Colliding patch_004 removed
    assert([fm fileExistsAtPath:patch5URL.path]);  // Migrated to collision-free patch_005!
    LCMHKPKAInfo goodInfo = LCMHInspectKPKAPakAtURL(patch5URL);
    assert(goodInfo.valid && goodInfo.majorVersion == 4 && goodInfo.minorVersion == 2 && goodInfo.feature == 0x20);

    NSData *repairedTex = [NSData dataWithContentsOfURL:stagedTex];
    assert(repairedTex.length >= 40 && memcmp(repairedTex.bytes, "TEX\0", 4) == 0);
    assert(t_rd32((const uint8_t *)repairedTex.bytes + 20) == 3U);          // Switch 2 NVN2 swizzle=3
    assert((t_rd32((const uint8_t *)repairedTex.bytes + 28) & 0x4000U) == 0); // GDeflate unpacked
    assert(t_rd32((const uint8_t *)repairedTex.bytes + 36) == 0x000100C9U); // Switch 2 marker

    NSString *healedEnv = [NSString stringWithContentsOfURL:[unknownRE.documentsURL URLByAppendingPathComponent:@"env.txt"]
                                                   encoding:NSUTF8StringEncoding error:nil];
    assert([healedEnv containsString:@"DM_ROMFS_OVERLAY=mods/romfs"]);
    // Verify self-heal restored overlay runtime.args with PatchVersion=5 (preserving UTF-16LE BOM)!
    assert([fm fileExistsAtPath:overlayRA.path]);
    assert(LCMHParseRuntimeArgsPatchVersion([NSData dataWithContentsOfURL:overlayRA]) == 5);

    // Simulate clean relaunch log and re-run health check -> 0 errors, 0 warnings!
    [@"[LCModHub] Restored DM_ROMFS_OVERLAY=/var/docs/mods/romfs\n"
        writeToURL:[unknownRE.documentsURL URLByAppendingPathComponent:@"log.txt"]
        atomically:YES encoding:NSUTF8StringEncoding error:nil];
    LCMHHealthReport *cleanReport = [mgr runHealthCheckForGame:unknownRE];
    assert(cleanReport.errorCount == 0 && cleanReport.warningCount == 0);

    // Clean up test mod & verify overlay runtime.args is automatically removed when no Mod PAKs remain!
    mgr.mhrisePatchIndex = 0;
    [mgr saveSettings];
    done = NO;
    [mgr deleteMod:rec forGame:unknownRE completion:^(BOOL ok, NSString *m) { done = YES; }];
    SpinUntilDone(&done, 10.0);
    assert(![fm fileExistsAtPath:overlayRA.path]);

    printf("  [PASS] Zero-Hardcode DMROMFS1/KPKA/runtime.args Auto-Probe, Folder Sniffer, Remote profiles.json & One-Tap Self-Heal\n");
}

static void t_pbVarint(NSMutableData *d, uint64_t v) {
    uint8_t b;
    do {
        b = (uint8_t)(v & 0x7FULL);
        v >>= 7;
        if (v) b |= 0x80U;
        [d appendBytes:&b length:1];
    } while (v);
}
static void t_pbFV(NSMutableData *d, uint32_t fn, uint64_t v) { t_pbVarint(d, ((uint64_t)fn << 3) | 0); t_pbVarint(d, v); }
static void t_pbFB(NSMutableData *d, uint32_t fn, NSData *b) { t_pbVarint(d, ((uint64_t)fn << 3) | 2); t_pbVarint(d, b.length); [d appendData:b]; }

static void TestSteamWorkshopEngine(NSURL *tmpDir) {
    // 1. JWT SteamID64 extraction (base64url without padding)
    NSString *jwtPayloadJson = @"{\"iss\":\"steam\",\"sub\":\"76561198087219327\",\"exp\":2000000000}";
    NSString *b64 = [[jwtPayloadJson dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
    b64 = [[b64 stringByReplacingOccurrencesOfString:@"+" withString:@"-"] stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
    b64 = [b64 stringByReplacingOccurrencesOfString:@"=" withString:@""];
    NSString *fakeJWT = [NSString stringWithFormat:@"eyJhbGciOiJFZERTQSJ9.%@.sig", b64];
    assert(LCMHSteamExtractSteamIdFromJWT(fakeJWT) == 76561198087219327ULL);
    assert(LCMHSteamExtractSteamIdFromJWT(@"invalid") == 0);

    // 2. RSA PKCS#1 DER builder + password encryption (test with a real 2048-bit key generated via SecKeyCreateRandomKey? Use fixed 1024-bit synthetic modulus or real SecKey!)
    NSDictionary *rsaParams = @{
        (__bridge id)kSecAttrKeyType: (__bridge id)kSecAttrKeyTypeRSA,
        (__bridge id)kSecAttrKeySizeInBits: @2048,
    };
    SecKeyRef privKey = SecKeyCreateRandomKey((__bridge CFDictionaryRef)rsaParams, NULL);
    assert(privKey != NULL);
    SecKeyRef pubKey = SecKeyCopyPublicKey(privKey);
    assert(pubKey != NULL);
    NSData *derCheck = (__bridge_transfer NSData *)SecKeyCopyExternalRepresentation(pubKey, NULL);
    assert(derCheck.length > 256);
    // Extract raw modulus & exponent from PKCS#1 DER and roundtrip through our DER builder + hex encryptor!
    const uint8_t *dp = (const uint8_t *)derCheck.bytes;
    assert(dp[0] == 0x30);
    NSUInteger p = (dp[1] & 0x80) ? (2 + (dp[1] & 0x7F)) : 2;
    assert(dp[p] == 0x02); p++;
    NSUInteger mlen = (dp[p] & 0x80) ? (((dp[p] & 0x7F) == 2) ? ((dp[p+1] << 8) | dp[p+2]) : dp[p+1]) : dp[p];
    p += (dp[p] & 0x80) ? (1 + (dp[p] & 0x7F)) : 1;
    if (dp[p] == 0) { p++; mlen--; }
    NSData *modBytes = [NSData dataWithBytes:dp + p length:mlen];
    p += mlen;
    assert(dp[p] == 0x02); p++;
    NSUInteger elen = dp[p++];
    NSData *expBytes = [NSData dataWithBytes:dp + p length:elen];
    NSMutableString *modHex = [NSMutableString stringWithCapacity:modBytes.length * 2];
    for (NSUInteger i = 0; i < modBytes.length; i++) [modHex appendFormat:@"%02x", ((const uint8_t *)modBytes.bytes)[i]];
    NSMutableString *expHex = [NSMutableString stringWithCapacity:expBytes.length * 2];
    for (NSUInteger i = 0; i < expBytes.length; i++) [expHex appendFormat:@"%02x", ((const uint8_t *)expBytes.bytes)[i]];

    NSError *err = nil;
    NSString *encB64 = LCMHSteamEncryptPasswordWithRSAHex(@"MyLegitSteamPass!2026", modHex, expHex, &err);
    assert(encB64.length > 100 && err == nil);
    NSData *encData = [[NSData alloc] initWithBase64EncodedString:encB64 options:0];
    NSData *decPass = (__bridge_transfer NSData *)SecKeyCreateDecryptedData(privKey, kSecKeyAlgorithmRSAEncryptionPKCS1, (__bridge CFDataRef)encData, NULL);
    assert(decPass != nil && [[[NSString alloc] initWithData:decPass encoding:NSUTF8StringEncoding] isEqualToString:@"MyLegitSteamPass!2026"]);
    CFRelease(pubKey);
    CFRelease(privKey);

    // 3. Steam AES-256 SymmetricEncrypt / SymmetricDecrypt roundtrip
    uint8_t keyBytes[32];
    for (int i = 0; i < 32; i++) keyBytes[i] = (uint8_t)(0xA5 ^ (i * 7));
    NSData *depotKey = [NSData dataWithBytes:keyBytes length:32];
    NSData *samplePlain = [@"<ModMetaData><name>Steam Workshop Test Mod</name><supportedVersions><li>1.5</li></supportedVersions></ModMetaData>" dataUsingEncoding:NSUTF8StringEncoding];
    NSData *cipher = LCMHSteamSymmetricEncrypt(samplePlain, depotKey, &err);
    assert(cipher.length >= 32 && err == nil);
    NSData *roundtrip = LCMHSteamSymmetricDecrypt(cipher, depotKey, &err);
    assert([roundtrip isEqualToData:samplePlain] && err == nil);

    // 4. All 3 Valve chunk decompressors: VSZa (Zstd), VZ (LZMA), PK (ZIP)
#if defined(LCMH_USE_ZSTD) && LCMH_USE_ZSTD
    {
        size_t bound = ZSTD_compressBound(samplePlain.length);
        NSMutableData *zframe = [NSMutableData dataWithLength:bound];
        size_t zlen = ZSTD_compress(zframe.mutableBytes, bound, samplePlain.bytes, samplePlain.length, 3);
        assert(!ZSTD_isError(zlen));
        zframe.length = zlen;
        NSMutableData *vsza = [NSMutableData data];
        [vsza appendBytes:"VSZa" length:4];
        uint32_t hdrCrc = (uint32_t)crc32(0, (const Bytef *)samplePlain.bytes, (uInt)samplePlain.length);
        uint8_t u4[4]; t_wr32(u4, hdrCrc); [vsza appendBytes:u4 length:4];
        [vsza appendData:zframe];
        uint8_t foot[15] = {0};
        t_wr32(foot, hdrCrc);
        t_wr32(foot + 4, (uint32_t)samplePlain.length);
        memcpy(foot + 12, "zsv", 3);
        [vsza appendBytes:foot length:15];
        NSData *outZ = LCMHSteamDecompressChunkPayload(vsza, (uint32_t)samplePlain.length, &err);
        assert([outZ isEqualToData:samplePlain] && err == nil);
    }
#endif
    {
        // Build VZ (LZMA) chunk
        lzma_options_lzma opt;
        lzma_lzma_preset(&opt, 3);
        lzma_stream ls = LZMA_STREAM_INIT;
        assert(lzma_alone_encoder(&ls, &opt) == LZMA_OK);
        ls.next_in = (const uint8_t *)samplePlain.bytes;
        ls.avail_in = samplePlain.length;
        uint8_t lbuf[4096];
        ls.next_out = lbuf;
        ls.avail_out = sizeof(lbuf);
        assert(lzma_code(&ls, LZMA_FINISH) == LZMA_STREAM_END);
        size_t aloneLen = sizeof(lbuf) - ls.avail_out;
        lzma_end(&ls);
        assert(aloneLen > 13);
        NSMutableData *vz = [NSMutableData data];
        [vz appendBytes:"VZa\x01\x02\x03\x04" length:7];
        [vz appendBytes:lbuf length:5]; // 5-byte LZMA properties
        [vz appendBytes:lbuf + 13 length:aloneLen - 13];
        uint8_t vzFoot[10];
        t_wr32(vzFoot, (uint32_t)crc32(0, (const Bytef *)samplePlain.bytes, (uInt)samplePlain.length));
        t_wr32(vzFoot + 4, (uint32_t)samplePlain.length);
        vzFoot[8] = 'z'; vzFoot[9] = 'v';
        [vz appendBytes:vzFoot length:10];
        NSData *outL = LCMHSteamDecompressChunkPayload(vz, (uint32_t)samplePlain.length, &err);
        assert([outL isEqualToData:samplePlain] && err == nil);
    }
    {
        // Build PK (ZIP) chunk
        NSURL *zurl = [tmpDir URLByAppendingPathComponent:@"steam_chunk.zip"];
        assert([LCMHZipArchive createZipAtURL:zurl fromEntries:@{@"chunk": samplePlain} error:&err]);
        NSData *zipChunk = [NSData dataWithContentsOfURL:zurl];
        NSData *outP = LCMHSteamDecompressChunkPayload(zipChunk, (uint32_t)samplePlain.length, &err);
        assert([outP isEqualToData:samplePlain] && err == nil);
    }

    // 5. ZIP-wrapped SteamPipe ContentManifest with AES-256 encrypted filenames + path traversal guard
    {
        NSData *goodNameEnc = LCMHSteamSymmetricEncrypt([@"About\\About.xml\0" dataUsingEncoding:NSUTF8StringEncoding], depotKey, &err);
        NSData *badNameEnc  = LCMHSteamSymmetricEncrypt([@"..\\..\\evil.txt\0" dataUsingEncoding:NSUTF8StringEncoding], depotKey, &err);
        NSMutableData *chPB = [NSMutableData data];
        uint8_t sha[20] = {1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20};
        t_pbFB(chPB, 1, [NSData dataWithBytes:sha length:20]);
        t_pbFV(chPB, 3, 0);
        t_pbFV(chPB, 4, (uint64_t)samplePlain.length);
        t_pbFV(chPB, 5, 128);

        NSMutableData *fGood = [NSMutableData data];
        t_pbFB(fGood, 1, [[goodNameEnc base64EncodedStringWithOptions:0] dataUsingEncoding:NSUTF8StringEncoding]);
        t_pbFV(fGood, 2, (uint64_t)samplePlain.length);
        t_pbFV(fGood, 3, 0);
        t_pbFB(fGood, 6, chPB);

        NSMutableData *fBad = [NSMutableData data];
        t_pbFB(fBad, 1, [[badNameEnc base64EncodedStringWithOptions:0] dataUsingEncoding:NSUTF8StringEncoding]);
        t_pbFV(fBad, 2, 10);
        t_pbFV(fBad, 3, 0);

        NSMutableData *payloadPB = [NSMutableData data];
        t_pbFB(payloadPB, 1, fGood);
        t_pbFB(payloadPB, 1, fBad);

        NSMutableData *metaPB = [NSMutableData data];
        t_pbFV(metaPB, 1, 294100);
        t_pbFV(metaPB, 4, 1); // filenames_encrypted = YES

        NSMutableData *rawMan = [NSMutableData data];
        uint8_t sh[8];
        t_wr32(sh, 0x71F617D0U); t_wr32(sh + 4, (uint32_t)payloadPB.length);
        [rawMan appendBytes:sh length:8]; [rawMan appendData:payloadPB];
        t_wr32(sh, 0x1F4812BEU); t_wr32(sh + 4, (uint32_t)metaPB.length);
        [rawMan appendBytes:sh length:8]; [rawMan appendData:metaPB];
        t_wr32(sh, 0x32C415ABU); t_wr32(sh + 4, 0);
        [rawMan appendBytes:sh length:8];

        NSURL *mzip = [tmpDir URLByAppendingPathComponent:@"manifest.zip"];
        assert([LCMHZipArchive createZipAtURL:mzip fromEntries:@{@"z": rawMan} error:&err]);
        NSArray<LCMHSteamManifestFile *> *parsed = LCMHSteamParseContentManifest([NSData dataWithContentsOfURL:mzip], depotKey, &err);
        assert(parsed.count == 1 && err == nil);
        assert([parsed[0].relativePath isEqualToString:@"About/About.xml"]);
        assert(parsed[0].chunks.count == 1 && parsed[0].chunks[0].cbOriginal == samplePlain.length);
    }

    // 6. Steam3 EMsgMulti (gzipped) unpacking
    {
        NSMutableData *sub1 = [NSMutableData data];
        uint8_t h1[8]; t_wr32(h1, 751U | 0x80000000U); t_wr32(h1 + 4, 0);
        [sub1 appendBytes:h1 length:8];
        [sub1 appendBytes:"ABC" length:3];

        NSMutableData *concat = [NSMutableData data];
        uint8_t sz4[4]; t_wr32(sz4, (uint32_t)sub1.length);
        [concat appendBytes:sz4 length:4]; [concat appendData:sub1];
        [concat appendBytes:sz4 length:4]; [concat appendData:sub1];

        z_stream zs; memset(&zs, 0, sizeof(zs));
        assert(deflateInit2(&zs, Z_DEFAULT_COMPRESSION, Z_DEFLATED, 16 + MAX_WBITS, 8, Z_DEFAULT_STRATEGY) == Z_OK);
        zs.next_in = (Bytef *)concat.bytes; zs.avail_in = (uInt)concat.length;
        uint8_t gz[512]; zs.next_out = gz; zs.avail_out = sizeof(gz);
        assert(deflate(&zs, Z_FINISH) == Z_STREAM_END);
        NSData *gzData = [NSData dataWithBytes:gz length:sizeof(gz) - zs.avail_out];
        deflateEnd(&zs);

        NSMutableData *multiBody = [NSMutableData data];
        t_pbFV(multiBody, 1, (uint64_t)concat.length);
        t_pbFB(multiBody, 2, gzData);

        NSMutableData *multiPkt = [NSMutableData data];
        uint8_t mh[8]; t_wr32(mh, 1U | 0x80000000U); t_wr32(mh + 4, 0);
        [multiPkt appendBytes:mh length:8]; [multiPkt appendData:multiBody];

        NSArray *unpacked = LCMHSteamUnpackCMPacket(multiPkt);
        assert(unpacked.count == 2);
        assert([unpacked[0][@"emsg"] unsignedIntValue] == 751U);
    }

    // 7. Workshop HTML ID extraction, URL parser, PublishedFileDetails JSON & AppID auto-mapping
    {
        BOOL unavail = NO;
        NSString *okHTML = @"<div class=\"workshopBrowseItems\"><a href=\"https://steamcommunity.com/sharedfiles/filedetails/?id=2009463077\"></a><a href=\"filedetails/?id=818773962\"></a><a href=\"filedetails/?id=2009463077\"></a></div>";
        NSArray<NSString *> *ids = LCMHSteamExtractWorkshopIdsFromBrowseHTML(okHTML, &unavail);
        assert(!unavail && ids.count == 2 && [ids[0] isEqualToString:@"2009463077"] && [ids[1] isEqualToString:@"818773962"]);

        BOOL unavail2 = NO;
        NSArray<NSString *> *emptyIds = LCMHSteamExtractWorkshopIdsFromBrowseHTML(@"<html><body>There is no Workshop for this app</body></html>", &unavail2);
        assert(unavail2 && emptyIds.count == 0);

        assert(LCMHSteamExtractPublishedFileIdFromInput(@"https://steamcommunity.com/sharedfiles/filedetails/?id=3847749746&searchtext=abc") == 3847749746ULL);
        assert(LCMHSteamExtractPublishedFileIdFromInput(@"2009463077") == 2009463077ULL);

        NSString *sampleJSON = @"{\"response\":{\"publishedfiledetails\":[{\"publishedfileid\":\"2009463077\",\"result\":1,\"consumer_app_id\":294100,\"title\":\"Harmony\",\"description\":\"[b]C# Harmony[/b] library\",\"file_size\":\"7830591\",\"hcontent_file\":\"5298988286550147164\",\"file_url\":\"\",\"subscriptions\":3382598,\"favorited\":99000,\"preview_url\":\"https://example.com/p.jpg\",\"tags\":[{\"tag\":\"Mod\"}]}]}}";
        NSArray<LCMHNexusModItem *> *mods = LCMHSteamParsePublishedFileDetailsJSON([sampleJSON dataUsingEncoding:NSUTF8StringEncoding], LCMHModAdapterModSubfolder);
        assert(mods.count == 1);
        assert(mods[0].source == LCMHWorkshopSourceSteamWorkshop);
        assert(mods[0].steamPublishedFileId == 2009463077ULL);
        assert(mods[0].steamHContentId == 5298988286550147164ULL);
        assert(mods[0].gameId == 294100);
        // RimWorld Harmony should be relaxed yellow (managed C#), NOT red incompatible!
        assert(mods[0].compatLevel != LCMHCompatIncompatible);

        // Verify built-in Steam Workshop mapping across games
        LCMHGameEntry *rw = [LCMHGameEntry new]; rw.displayName = @"边缘世界"; rw.bundleId = @"com.samilry.port17"; rw.folderName = @"Port17.app"; rw.bundleURL = tmpDir;
        [LCMHHostBridge classifyGameEntry:rw infoPlist:@{@"CFBundleExecutable": @"Port17Host"}];
        assert(rw.defaultSteamAppId == 294100 && rw.defaultHasSteamWorkshop == YES);

        LCMHGameEntry *sts2 = [LCMHGameEntry new]; sts2.displayName = @"杀戮尖塔2"; sts2.bundleId = @"cv.o.sts2"; sts2.folderName = @"STS2.app"; sts2.bundleURL = tmpDir;
        [LCMHHostBridge classifyGameEntry:sts2 infoPlist:@{@"CFBundleExecutable": @"STS2"}];
        assert(sts2.defaultSteamAppId == 2868840 && sts2.defaultHasSteamWorkshop == YES);

        LCMHGameEntry *dd = [LCMHGameEntry new]; dd.displayName = @"暗黑地牢"; dd.bundleId = @"org.aai.darkest.ios"; dd.folderName = @"Darkest.app"; dd.bundleURL = tmpDir;
        [LCMHHostBridge classifyGameEntry:dd infoPlist:@{@"CFBundleExecutable": @"darkest"}];
        assert(dd.defaultSteamAppId == 262060 && dd.defaultHasSteamWorkshop == YES);

        LCMHGameEntry *prag = [LCMHGameEntry new]; prag.displayName = @"PRAGMATA"; prag.bundleId = @"org.nxnative.0400c76024710000"; prag.folderName = @"PRAGMATA.app"; prag.bundleURL = tmpDir;
        [LCMHHostBridge classifyGameEntry:prag infoPlist:@{@"CFBundleExecutable": @"dmios"}];
        assert(prag.defaultSteamAppId == 3357650 && prag.defaultHasSteamWorkshop == NO);
    }

    printf("  [PASS] Steam Workshop Engine (JWT, RSA PKCS#1, AES-256, VSZa Zstd / VZ LZMA / PK ZIP, Encrypted Manifest, EMsgMulti, HTML/JSON & AppID Map)\n");
}

static void TestStardewAndMultiGameBidirectionalSync(NSURL *tmpDir) {
    NSFileManager *fm = NSFileManager.defaultManager;
    LCMHModManager *mgr = [LCMHModManager sharedManager];
    NSError *err = nil;

    // 1. Stardew Valley classification: MUST be lowercase "mods" + ModSubfolder + Nexus 1303!
    LCMHGameEntry *sv = [LCMHGameEntry new];
    sv.gameKey = [NSString stringWithFormat:@"test_sv_%@", [NSUUID.UUID.UUIDString substringToIndex:6]];
    sv.bundleURL = [tmpDir URLByAppendingPathComponent:@"StardewValley.app" isDirectory:YES];
    sv.folderName = @"StardewValley.app";
    sv.bundleId = @"cv.o.stardew.v1615";
    sv.displayName = @"星露谷物语";
    sv.documentsURL = [tmpDir URLByAppendingPathComponent:@"sv_docs" isDirectory:YES];
    [fm createDirectoryAtURL:sv.documentsURL withIntermediateDirectories:YES attributes:nil error:nil];
    [LCMHHostBridge classifyGameEntry:sv infoPlist:@{@"CFBundleExecutable": @"StardewValley"}];
    assert(sv.defaultAdapter == LCMHModAdapterModSubfolder);
    assert([sv.defaultModSubdir isEqualToString:@"mods"]);
    assert([sv.defaultNexusDomain isEqualToString:@"stardewvalley"]);
    assert(sv.defaultNexusGameId == 1303);
    assert(sv.defaultGameBananaGameId == 6129);
    assert(sv.defaultSteamAppId == 413150 && sv.defaultHasSteamWorkshop == NO);

    // 2. Other newly adapted games classification check
    LCMHGameEntry *mhrA15 = [LCMHGameEntry new];
    mhrA15.bundleURL = tmpDir; mhrA15.folderName = @"DmIOS.app"; mhrA15.bundleId = @"org.nxnative.mhr.a15test"; mhrA15.displayName = @"MHR A15";
    [LCMHHostBridge classifyGameEntry:mhrA15 infoPlist:@{@"CFBundleExecutable": @"DmIOS"}];
    assert(mhrA15.defaultAdapter == LCMHModAdapterMHRise && [mhrA15.defaultNexusDomain isEqualToString:@"monsterhunterrise"]);

    LCMHGameEntry *bayo3 = [LCMHGameEntry new];
    bayo3.bundleURL = tmpDir; bayo3.folderName = @"DmIOS.app"; bayo3.bundleId = @"org.nxnative.01004a4010fea000"; bayo3.displayName = @"猎天使魔女3";
    [LCMHHostBridge classifyGameEntry:bayo3 infoPlist:@{@"CFBundleExecutable": @"DmIOS"}];
    assert(bayo3.defaultAdapter == LCMHModAdapterSwitchOverlay && [bayo3.defaultModSubdir isEqualToString:@"mods/romfs"] && bayo3.defaultGameBananaGameId == 17202);

    LCMHGameEntry *ryza2 = [LCMHGameEntry new];
    ryza2.bundleURL = tmpDir; ryza2.folderName = @"DmIOS.app"; ryza2.bundleId = @"org.nxnative.test"; ryza2.displayName = @"莱莎2 DX";
    [LCMHHostBridge classifyGameEntry:ryza2 infoPlist:@{@"CFBundleExecutable": @"DmIOS"}];
    assert([ryza2.defaultNexusDomain isEqualToString:@"atelierryza2"]);

    LCMHGameEntry *brotato = [LCMHGameEntry new];
    brotato.bundleURL = tmpDir; brotato.folderName = @"Brotato.app"; brotato.bundleId = @"com.test.brotato"; brotato.displayName = @"土豆兄弟";
    [LCMHHostBridge classifyGameEntry:brotato infoPlist:@{@"CFBundleExecutable": @"Brotato"}];
    assert(brotato.defaultAdapter == LCMHModAdapterModSubfolder && brotato.defaultSteamAppId == 1942280 && brotato.defaultHasSteamWorkshop == YES);

    LCMHGameEntry *oni = [LCMHGameEntry new];
    oni.bundleURL = tmpDir; oni.folderName = @"ONI.app"; oni.bundleId = @"com.test.oni-ios"; oni.displayName = @"缺氧";
    [LCMHHostBridge classifyGameEntry:oni infoPlist:@{@"CFBundleExecutable": @"ONI"}];
    assert(oni.defaultAdapter == LCMHModAdapterModSubfolder && oni.defaultSteamAppId == 457140 && oni.defaultHasSteamWorkshop == YES);

    LCMHGameEntry *isaac = [LCMHGameEntry new];
    isaac.bundleURL = tmpDir; isaac.folderName = @"Isaac.app"; isaac.bundleId = @"com.test.isaac"; isaac.displayName = @"以撒的结合";
    [LCMHHostBridge classifyGameEntry:isaac infoPlist:@{@"CFBundleExecutable": @"Isaac"}];
    assert(isaac.defaultAdapter == LCMHModAdapterModSubfolder && isaac.defaultSteamAppId == 250900 && isaac.defaultHasSteamWorkshop == YES);

    LCMHGameEntry *et = [LCMHGameEntry new];
    et.bundleURL = tmpDir; et.folderName = @"Eternum.app"; et.bundleId = @"com.caribdis.eternum"; et.displayName = @"Eternum";
    [LCMHHostBridge classifyGameEntry:et infoPlist:@{@"CFBundleExecutable": @"Eternum"}];
    assert(et.defaultAdapter == LCMHModAdapterGenericFolder && [et.defaultModSubdir isEqualToString:@"game"]);

    // 3. Stardew Valley Unicode folder preservation + JSONC manifest + UpdateKeys + mods_control.json + .lcmodhub_bridge.json
    NSString *manifestJsonC = @"{\n  // Cute valley CP mod\n  \"Name\": \"Cute Valley\",\n  \"Author\": \"Junimo\",\n  \"Version\": \"1.2.3\",\n  \"UniqueID\": \"Junimo.CuteValley\",\n  \"UpdateKeys\": [\"Nexus:1915\"],\n}\n";
    NSDictionary *svEntries = @{
        @"【美化】[CP] 粉嫩山谷/manifest.json": [manifestJsonC dataUsingEncoding:NSUTF8StringEncoding],
        @"【美化】[CP] 粉嫩山谷/content.json": [@"{\"Format\":\"2.0.0\"}" dataUsingEncoding:NSUTF8StringEncoding],
    };
    NSURL *svZip = [tmpDir URLByAppendingPathComponent:@"cute_valley_cn.zip"];
    assert([LCMHZipArchive createZipAtURL:svZip fromEntries:svEntries error:&err]);

    __block BOOL done = NO;
    __block LCMHModRecord *svRec = nil;
    __block NSError *impErr = nil;
    [mgr importModFromURL:svZip intoGame:sv displayName:@"粉嫩山谷" author:nil version:nil nexusDomain:nil nexusModId:0 progress:nil completion:^(LCMHModRecord *r, NSError *e) {
        svRec = r; impErr = e; done = YES;
    }];
    SpinUntilDone(&done, 15.0);
    assert(svRec != nil && impErr == nil && svRec.enabled);
    assert(svRec.nexusModId == 1915 && [svRec.nexusDomain isEqualToString:@"stardewvalley"]);
    assert(svRec.smapiUniqueIds.count == 1 && [svRec.smapiUniqueIds[0] isEqualToString:@"Junimo.CuteValley"]);
    NSURL *svDeployedManifest = [sv.documentsURL URLByAppendingPathComponent:@"mods/【美化】[CP] 粉嫩山谷/manifest.json"];
    assert([fm fileExistsAtPath:svDeployedManifest.path]);

    // Verify .lcmodhub_bridge.json written for Stardew built-in Workshop
    NSDictionary *bridgeJson = LCMHReadJSONFile([sv.documentsURL URLByAppendingPathComponent:@".lcmodhub_bridge.json"]);
    assert(bridgeJson != nil && [bridgeJson[@"modSubdir"] isEqualToString:@"mods"]);
    assert([bridgeJson[@"mods"] isKindOfClass:NSArray.class] && [(NSArray *)bridgeJson[@"mods"] count] == 1);

    // Toggle OFF in LCModHub -> writes Junimo.CuteValley into Documents/mods_control.json while preserving folder on disk!
    done = NO;
    [mgr setMod:svRec enabled:NO forGame:sv completion:^(BOOL ok, NSString *m) { assert(ok); done = YES; }];
    SpinUntilDone(&done, 10.0);
    assert([fm fileExistsAtPath:svDeployedManifest.path]);
    NSDictionary *ctrlAfterOff = LCMHReadJSONFile([sv.documentsURL URLByAppendingPathComponent:@"mods_control.json"]);
    NSArray *disIds = ctrlAfterOff[@"disabledModIds"];
    assert([disIds isKindOfClass:NSArray.class] && [disIds containsObject:@"Junimo.CuteValley"]);

    // Simulate Stardew in-game N网 installing Automate + re-enabling Junimo.CuteValley inside Stardew!
    NSURL *extDir = [sv.documentsURL URLByAppendingPathComponent:@"mods/Automate" isDirectory:YES];
    [fm createDirectoryAtURL:extDir withIntermediateDirectories:YES attributes:nil error:nil];
    [@"{\"Name\":\"Automate\",\"Author\":\"Pathoschild\",\"Version\":\"2.2.0\",\"UniqueID\":\"Pathoschild.Automate\",\"UpdateKeys\":[\"Nexus:1063\"]}"
        writeToURL:[extDir URLByAppendingPathComponent:@"manifest.json"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    LCMHWriteJSONFile(@{
        @"schemaVersion": @1,
        @"folders": @{
            @"Automate": @{@"nexusModId": @1063, @"name": @"Automate", @"author": @"Pathoschild", @"version": @"2.2.0", @"previewImageUrl": @"https://example.com/automate.jpg"}
        }
    }, [sv.documentsURL URLByAppendingPathComponent:@".sv_installed_meta.json"], nil);
    LCMHWriteJSONFile(@{@"autoCompatEnabled": @YES, @"autoRepairShaders": @YES, @"disabledModIds": @[], @"quarantined": @{}},
                      [sv.documentsURL URLByAppendingPathComponent:@"mods_control.json"], nil);

    __block NSUInteger adopted = 0, updated = 0;
    done = NO;
    [mgr syncExternalModsForGame:sv completion:^(NSUInteger a, NSUInteger u) { adopted = a; updated = u; done = YES; }];
    SpinUntilDone(&done, 10.0);
    assert(adopted == 1 && updated >= 1);

    NSArray<LCMHModRecord *> *svMods = [mgr modsForGameKey:sv.gameKey];
    assert(svMods.count == 2);
    LCMHModRecord *autoRec = nil;
    for (LCMHModRecord *r in svMods) {
        if ([r.modId isEqualToString:svRec.modId]) assert(r.enabled == YES); // Re-enabled via in-game mods_control.json!
        if ([r.externalFolderName isEqualToString:@"Automate"]) autoRec = r;
    }
    assert(autoRec != nil && autoRec.nexusModId == 1063 && [autoRec.externalSource isEqualToString:@"in_game"]);
    assert([autoRec.smapiUniqueIds containsObject:@"Pathoschild.Automate"]);

    // Delete both mods and verify clean removal
    done = NO; [mgr deleteMod:svRec forGame:sv completion:^(BOOL ok, NSString *m) { assert(ok); done = YES; }]; SpinUntilDone(&done, 10.0);
    done = NO; [mgr deleteMod:autoRec forGame:sv completion:^(BOOL ok, NSString *m) { assert(ok); done = YES; }]; SpinUntilDone(&done, 10.0);
    assert(![fm fileExistsAtPath:extDir.path]);
    assert([mgr modsForGameKey:sv.gameKey].count == 0);

    // 4. Non-Stardew external sync + lossless disable/re-enable (Slay the Spire 2 built-in Steam Workshop mod)
    LCMHGameEntry *stsSync = [LCMHGameEntry new];
    stsSync.gameKey = [NSString stringWithFormat:@"test_stssync_%@", [NSUUID.UUID.UUIDString substringToIndex:6]];
    stsSync.displayName = @"杀戮尖塔2";
    stsSync.defaultAdapter = LCMHModAdapterModSubfolder;
    stsSync.defaultModSubdir = @"mods";
    stsSync.documentsURL = [tmpDir URLByAppendingPathComponent:@"sts_sync_docs" isDirectory:YES];
    NSURL *stsExtMod = [stsSync.documentsURL URLByAppendingPathComponent:@"mods/SpireRelicPack" isDirectory:YES];
    [fm createDirectoryAtURL:stsExtMod withIntermediateDirectories:YES attributes:nil error:nil];
    [@"{\"name\":\"Spire Relic Pack\",\"author\":\"SpireDev\",\"version\":\"1.0\"}"
        writeToURL:[stsExtMod URLByAppendingPathComponent:@"mod_manifest.json"] atomically:YES encoding:NSUTF8StringEncoding error:nil];

    done = NO; adopted = 0;
    [mgr syncExternalModsForGame:stsSync completion:^(NSUInteger a, NSUInteger u) { adopted = a; done = YES; }];
    SpinUntilDone(&done, 10.0);
    assert(adopted == 1);
    LCMHModRecord *stsExtRec = [mgr modsForGameKey:stsSync.gameKey].firstObject;
    assert(stsExtRec != nil && [stsExtRec.name isEqualToString:@"Spire Relic Pack"]);

    // Lossless disable (copies to staging before removing from live mods/) then re-enable restores file!
    done = NO; [mgr setMod:stsExtRec enabled:NO forGame:stsSync completion:^(BOOL ok, NSString *m) { assert(ok); done = YES; }]; SpinUntilDone(&done, 10.0);
    assert(![fm fileExistsAtPath:stsExtMod.path]);
    done = NO; [mgr setMod:stsExtRec enabled:YES forGame:stsSync completion:^(BOOL ok, NSString *m) { assert(ok); done = YES; }]; SpinUntilDone(&done, 10.0);
    assert([fm fileExistsAtPath:[stsExtMod URLByAppendingPathComponent:@"mod_manifest.json"].path]);
    done = NO; [mgr deleteMod:stsExtRec forGame:stsSync completion:^(BOOL ok, NSString *m) { assert(ok); done = YES; }]; SpinUntilDone(&done, 10.0);

    printf("  [PASS] Stardew Valley & Multi-Game Bidirectional Sync (Unicode folders, JSONC UpdateKeys, mods_control.json, .lcmodhub_bridge.json, StS2 lossless toggle)\n");
}

static void TestDescriptionAndRequirementsParser(void) {
    NSString *rawBB = @"[center][url=https://twitter.com/author][img]https://cdn.example/banner.png[/img][/url][/center]"
                       "<br />[heading]Requirements[/heading]<br />"
                       "[list][*]You must install [url=https://www.nexusmods.com/stardewvalley/mods/1915]Content Patcher[/url] &amp; [url=https://www.nexusmods.com/stardewvalley/mods/1348?tab=files]SpaceCore[/url]<br />"
                       "[*]前置需求：需要安装 Calcifer 框架（https://www.nexusmods.com/stardewvalley/mods/20802）<br />"
                       "[/list]<br />[color=#ff0000]Self link: https://www.nexusmods.com/stardewvalley/mods/9999[/color]";

    NSString *formatted = [LCMHNexusClient formatModDescription:rawBB];
    assert([formatted containsString:@"【Requirements】"]);
    assert([formatted containsString:@"Content Patcher & SpaceCore"]);
    assert([formatted containsString:@"前置需求：需要安装 Calcifer"]);
    assert(![formatted containsString:@"[img]"]);
    assert(![formatted containsString:@"[color="]);
    assert(![formatted containsString:@"<br"]);

    NSArray<LCMHNexusRequirementItem *> *links = [LCMHNexusClient extractDescriptionLinkedRequirements:rawBB
                                                                                         defaultDomain:@"stardewvalley"
                                                                                         defaultGameId:1303
                                                                                          excludeModId:9999];
    assert(links.count == 3);
    assert(links[0].modId == 1915 && [links[0].modName isEqualToString:@"Content Patcher"] && links[0].fromDescription);
    assert(links[1].modId == 1348 && [links[1].modName isEqualToString:@"SpaceCore"] && links[1].fromDescription);
    assert(links[2].modId == 20802 && links[2].fromDescription);

    NSArray<NSString *> *hints = [LCMHNexusClient extractRequirementHintsFromFormattedDescription:formatted];
    assert(hints.count >= 2);
    BOOL foundCP = NO, foundZh = NO;
    for (NSString *h in hints) {
        if ([h containsString:@"Content Patcher"]) foundCP = YES;
        if ([h containsString:@"Calcifer"]) foundZh = YES;
    }
    assert(foundCP && foundZh);
    printf("  [PASS] Mod Description BBCode/HTML Formatter & Prerequisite Link/Hint Extractor\n");
}

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        printf("=== Running LCModHub v1.6.1 Host Unit Tests ===\n");
        NSURL *tmpDir = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]
                         URLByAppendingPathComponent:[NSString stringWithFormat:@"lcmh_tests_%@", NSUUID.UUID.UUIDString]
                                         isDirectory:YES];
        [NSFileManager.defaultManager createDirectoryAtURL:tmpDir withIntermediateDirectories:YES attributes:nil error:nil];

        TestUniversalArchives(tmpDir);
        TestCompatibilityEngine();
        TestDescriptionAndRequirementsParser();
        TestMultiStreamDownloader(tmpDir);
        TestModManagerEndToEnd(tmpDir);
        TestGameClassificationAllPorts(tmpDir);
        TestGDeflateAndSwitch2Textures();
        TestDmIOSOverlayGuardMerge();
        TestPRAGMATAAndNonSwitchPipelines(tmpDir);
        TestAutoProbeAndSelfHeal(tmpDir);
        TestSteamWorkshopEngine(tmpDir);
        TestStardewAndMultiGameBidirectionalSync(tmpDir);
        TestTex28Roundtrip("BC7_128x64", 128, 64, 0x62, 4, 4, 16, 1, 5);
        TestTex28Roundtrip("BC1_100x60_OddBlockRow", 100, 60, 0x47, 4, 4, 8, 1, 4);
        TestTex28Roundtrip("BC5_64x64_Cubemap", 64, 64, 0x53, 4, 4, 16, 6, 3);
        TestTex28Roundtrip("RGBA8_37x29_NPOT", 37, 29, 0x1C, 1, 1, 4, 1, 3);
        TestKPKAAndMHRisePipeline(tmpDir);
        TestMHGUEventQuestMerger();
        TestMHRiseDSSSEventMerger();

        [NSFileManager.defaultManager removeItemAtURL:tmpDir error:nil];
        printf("=== ALL LCModHub v1.6.1 HOST UNIT TESTS PASSED ===\n");
    }
    return 0;
}
