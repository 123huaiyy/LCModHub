#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSErrorDomain const LCMHREEngineErrorDomain;

typedef struct {
    uint32_t magic;
    uint8_t majorVersion;
    uint8_t minorVersion;
    uint16_t feature;
    uint32_t totalFiles;
    uint32_t fingerprint;
    BOOL valid;
    BOOL isEncrypted;
} LCMHKPKAInfo;

@interface LCMHMHRiseConversionReport : NSObject
@property (nonatomic, assign) NSUInteger convertedTextures;
@property (nonatomic, assign) NSUInteger alreadySwitchTextures;
@property (nonatomic, assign) NSUInteger failedTextures;
@property (nonatomic, assign) NSUInteger copiedAssets;
@property (nonatomic, assign) NSUInteger directPakFiles;
@property (nonatomic, assign) NSUInteger cheatFiles;
@property (nonatomic, assign) NSUInteger skippedIncompatibleScripts;
@property (nonatomic, strong) NSMutableArray<NSString *> *warnings;
@property (nonatomic, copy) NSString *summaryText;
@end

/// MurmurHash3_x86_32 matching RE Engine / REE.PAK.Tool.
FOUNDATION_EXPORT uint32_t LCMHMurmur3_32(const void *data, size_t len, uint32_t seed);

/// RE Engine KPKA v4 64-bit path hash: ((uint64_t)Murmur3(UTF16LE(UPPER)) << 32) | Murmur3(UTF16LE(lower)).
FOUNDATION_EXPORT uint64_t LCMHREEnginePathHash64(NSString *relativePath);

/// RE Engine REE.Packer compatible xxHash64/32 payload checksum.
FOUNDATION_EXPORT uint64_t LCMHREEngineDataChecksum64(const void *data, size_t len);

/// Losslessly converts a PC linear RE Engine .tex.28 (or .tex.30) texture to Switch Tegra Block-Linear GOB-swizzled .tex.28.
/// If the input is already Switch-swizzled (swizzleControl == 1), returns it unchanged and sets *alreadySwizzledOut = YES.
FOUNDATION_EXPORT NSData * _Nullable LCMHConvertPCTex28ToSwitch(NSData *inputData,
                                                                BOOL * _Nullable alreadySwizzledOut,
                                                                NSError **error);

/// Inverse operation (Switch swizzled .tex.28 -> PC linear .tex.28) for verification and host roundtrip tests.
FOUNDATION_EXPORT NSData * _Nullable LCMHDeswizzleSwitchTex28(NSData *switchTexData, NSError **error);

/// Inspects a KPKA .pak header without reading file payloads.
FOUNDATION_EXPORT LCMHKPKAInfo LCMHInspectKPKAPakAtURL(NSURL *pakURL);

/// Builds an unencrypted RE Engine KPKA v4.0 .pak archive from an in-memory map (relativePath -> NSData).
/// Entries are strictly sorted ascending by 64-bit path hash (required for RE Engine binary search).
FOUNDATION_EXPORT BOOL LCMHBuildKPKAPakFromFiles(NSDictionary<NSString *, NSData *> *files,
                                                 NSURL *outputPakURL,
                                                 BOOL useDeflateCompression,
                                                 NSError **error);

/// Streams files from an ordered list of root staging directories (later roots override earlier roots on same path)
/// into a single unified RE Engine KPKA v4.0 .pak file with low peak memory.
FOUNDATION_EXPORT BOOL LCMHBuildMergedKPKAPakFromRoots(NSArray<NSURL *> *rootDirectories,
                                                       NSURL *outputPakURL,
                                                       BOOL useDeflateCompression,
                                                       NSUInteger * _Nullable packedFileCountOut,
                                                       NSError **error);

typedef NS_ENUM(NSInteger, LCMHREEngineTargetPlatform) {
    LCMHREEngineTargetNSW = 0,   // Switch 1 (MHRise: natives/NSW/ + .tex.28 Tegra swizzle)
    LCMHREEngineTargetNSW2 = 1,  // Switch 2 (PRAGMATA: natives/NSW2/ + .tex.251111100 passthrough)
};

/// Inspects an extracted RE Engine mod tree (PC or Switch/Switch 2), converts natives/STM/ -> natives/NSW/ or natives/NSW2/,
/// runs .tex.28 swizzling on Switch 1 targets, filters incompatible scripts & stray source backups, and stages to stagedOutputDir.
FOUNDATION_EXPORT LCMHMHRiseConversionReport * _Nullable LCMHConvertAndStageREEngineModTree(NSURL *extractedSourceDir,
                                                                                            NSURL *stagedOutputDir,
                                                                                            LCMHREEngineTargetPlatform targetPlatform,
                                                                                            NSError **error);

/// Inspects an extracted MHRise mod tree (PC or Switch), converts PC natives/STM/ -> natives/NSW/ + .tex.28 swizzling,
/// detects Switch .pak / cheat .txt / incompatible REFramework Lua/DLL scripts, and writes normalized output to stagedDir.
FOUNDATION_EXPORT LCMHMHRiseConversionReport * _Nullable LCMHConvertAndStageMHRiseModTree(NSURL *extractedSourceDir,
                                                                                          NSURL *stagedOutputDir,
                                                                                          NSError **error);

/// Scans a game's Documents / romfs / mods / mods/romfs directories to suggest the next non-colliding RE Engine patch index.
FOUNDATION_EXPORT NSInteger LCMHDetectSuggestedREEnginePatchIndex(NSURL *gameDocumentsURL,
                                                                  NSSet<NSString *> * _Nullable managedPakNames,
                                                                  NSInteger minBasePatchIndex);

/// Scans a game's Documents / romfs / mods directories to suggest the next non-colliding MHRise patch index (e.g. 2 -> patch_002.pak).
FOUNDATION_EXPORT NSInteger LCMHDetectSuggestedMHRisePatchIndex(NSURL *gameDocumentsURL,
                                                                NSSet<NSString *> * _Nullable managedPakNames);

NS_ASSUME_NONNULL_END
