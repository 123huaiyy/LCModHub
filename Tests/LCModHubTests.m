#import <Foundation/Foundation.h>
#import "../Sources/LCMHCommon.h"
#import "../Sources/LCMHZipArchive.h"
#import "../Sources/LCMHREEngineConverter.h"
#import "../Sources/LCMHEventQuestUnlocker.h"
#import "../Sources/LCMHModManager.h"
#import "../Sources/LCMHDownloader.h"
#import "../Sources/LCMHNexusClient.h"
#import <zlib.h>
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
    const uint8_t rawTexMagic[] = {'T','E','X',0, 0xBC,0xA6,0xF7,0x0E, 0,16, 0,16, 1,0, 1,0xD0};
    NSData *texBytes = [NSData dataWithBytes:rawTexMagic length:sizeof(rawTexMagic)];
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
    assert(pinfo.valid && pinfo.totalFiles == 2); // Only mesh + tex, NOT .dds or Copy!

    // Verify KPKA contains natives/NSW2/... hashes!
    NSData *pakData = [NSData dataWithContentsOfURL:pragPak];
    uint64_t expectedMeshHash = LCMHREEnginePathHash64(@"natives/NSW2/character/ch/ch01/ch0100/00/ch0100_00.mesh.251121828");
    uint64_t expectedTexHash = LCMHREEnginePathHash64(@"natives/NSW2/character/GamerJP/Diana.tex.251111100");
    uint64_t h0 = 0, h1 = 0;
    memcpy(&h0, (const uint8_t *)pakData.bytes + 16, 8);
    memcpy(&h1, (const uint8_t *)pakData.bytes + 16 + 48, 8);
    assert((h0 == expectedMeshHash && h1 == expectedTexHash) || (h0 == expectedTexHash && h1 == expectedMeshHash));
    assert(h0 < h1); // Sorted ascending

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

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        printf("=== Running LCModHub v1.3.0 Host Unit Tests ===\n");
        NSURL *tmpDir = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]
                         URLByAppendingPathComponent:[NSString stringWithFormat:@"lcmh_tests_%@", NSUUID.UUID.UUIDString]
                                         isDirectory:YES];
        [NSFileManager.defaultManager createDirectoryAtURL:tmpDir withIntermediateDirectories:YES attributes:nil error:nil];

        TestUniversalArchives(tmpDir);
        TestCompatibilityEngine();
        TestMultiStreamDownloader(tmpDir);
        TestModManagerEndToEnd(tmpDir);
        TestGameClassificationAllPorts(tmpDir);
        TestPRAGMATAAndNonSwitchPipelines(tmpDir);
        TestTex28Roundtrip("BC7_128x64", 128, 64, 0x62, 4, 4, 16, 1, 5);
        TestTex28Roundtrip("BC1_100x60_OddBlockRow", 100, 60, 0x47, 4, 4, 8, 1, 4);
        TestTex28Roundtrip("BC5_64x64_Cubemap", 64, 64, 0x53, 4, 4, 16, 6, 3);
        TestTex28Roundtrip("RGBA8_37x29_NPOT", 37, 29, 0x1C, 1, 1, 4, 1, 3);
        TestKPKAAndMHRisePipeline(tmpDir);
        TestMHGUEventQuestMerger();
        TestMHRiseDSSSEventMerger();

        [NSFileManager.defaultManager removeItemAtURL:tmpDir error:nil];
        printf("=== ALL LCModHub v1.3.0 HOST UNIT TESTS PASSED ===\n");
    }
    return 0;
}
