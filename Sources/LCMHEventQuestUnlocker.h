#import <Foundation/Foundation.h>
#import "LCMHHostBridge.h"

NS_ASSUME_NONNULL_BEGIN

extern NSErrorDomain const LCMHEventUnlockErrorDomain;

@interface LCMHMHGUEventStatus : NSObject
@property (nonatomic, strong, nullable) NSURL *activeSystemSaveURL;
@property (nonatomic, strong, nullable) NSURL *bonusSystemURL;
@property (nonatomic, assign) BOOL hasBackup;
@property (nonatomic, assign) NSInteger unlockedEventQuests;     // 0..160
@property (nonatomic, assign) NSInteger unlockedChallengeQuests; // 0..40
@property (nonatomic, copy) NSString *statusDescription;
@end

@interface LCMHMHRiseSaveStatus : NSObject
@property (nonatomic, strong, nullable) NSURL *saveDirectoryURL;
@property (nonatomic, assign) BOOL hasBackup;
@property (nonatomic, assign) NSInteger validSlotCount;
@property (nonatomic, assign) BOOL hasSystemSave;
@property (nonatomic, assign) BOOL hasDlcHunterClass;
@property (nonatomic, copy) NSString *statusDescription;
@end

@interface LCMHEventQuestUnlocker : NSObject

#pragma mark - MHGU (MHGURecomp v1.4.0 bonus.c exact byte spec)

/// Inspects an MHGU v1.4.0 system save (0x4EB8BC bytes) and counts unlocked event & challenge quests.
+ (BOOL)inspectMHGUSystemData:(NSData *)saveData
             eventQuestsOut:(NSInteger * _Nullable)eventOut
         challengeQuestsOut:(NSInteger * _Nullable)chalOut
                    slot1Out:(uint32_t * _Nullable)slot1Out;

/// Pure byte-level non-destructive merge: copies ONLY [0xB2A5, 0xB310) & [0xC000, slot1)
/// from donorData into targetData. All 3 hunter character slots stay 100% untouched.
+ (nullable NSData *)mergeMHGUDonorSystemData:(NSData *)donorData
                         intoTargetSystemData:(NSData *)targetData
                               eventQuestsOut:(NSInteger * _Nullable)eventOut
                           challengeQuestsOut:(NSInteger * _Nullable)chalOut
                                        error:(NSError **)error;

/// Scans an installed MHGU game container for active system save, bonus/system, and backup state.
+ (LCMHMHGUEventStatus *)inspectMHGUStatusForGame:(LCMHGameEntry *)game;

/// Imports a donor MHGU v1.4.0 `system` save (or archive .zip/.rar/.7z containing `system`),
/// automatically backs up existing saves, merges event/challenge/palico/item-pack regions non-destructively,
/// and installs bonus/system for future new saves.
+ (BOOL)applyMHGUDonorFromURL:(NSURL *)sourceURL
                       toGame:(LCMHGameEntry *)game
                   summaryOut:(NSString * _Nullable * _Nullable)summaryOut
                        error:(NSError **)error;

+ (BOOL)restoreMHGUBackupForGame:(LCMHGameEntry *)game error:(NSError **)error;

#pragma mark - MHRise 16.0.2 (Switch DSSS v2 + raw DEFLATE + MurmurHash3_32)

/// Validates a Switch MHRise DSSS v2 save file ("DSSS", version=2, DEFLATE=0x08, trailing MurmurHash3_32).
+ (BOOL)validateSwitchMHRiseDSSSData:(NSData *)data error:(NSError **)error;

/// Unpacks a Switch DSSS v2 DEFLATE container into its raw RE Engine SavePayload bytes.
+ (nullable NSData *)unpackSwitchMHRiseDSSSPayload:(NSData *)dsssData error:(NSError **)error;

/// Packs raw RE Engine SavePayload bytes into a valid Switch DSSS v2 DEFLATE container with MurmurHash3_32 checksum.
+ (nullable NSData *)packSwitchMHRiseDSSSPayload:(NSData *)rawPayload error:(NSError **)error;

/// Non-destructively splices ONLY Event Quest / DLC native classes (DLC_HUNTER_SAVE 0x1F613294,
/// EXTERNAL_DL_ITEM_PACK 0xA81238C6, and QuestSaveData PlatformQuestStateList 0x2A41BA2E)
/// from donorDSSSData into targetDSSSData while preserving all hunter progress & equipment untouched.
+ (nullable NSData *)mergeMHRiseDonorEventData:(NSData *)donorDSSSData
                              intoTargetDSSS:(NSData *)targetDSSSData
                             mergedClassesOut:(NSUInteger * _Nullable)mergedClassesOut
                                        error:(NSError **)error;

/// Scans an installed MHRise game container for Switch DSSS v2 saves & backups.
+ (LCMHMHRiseSaveStatus *)inspectMHRiseStatusForGame:(LCMHGameEntry *)game;

/// Imports a donor Switch MHRise 16.0.2 save (.bin / folder / .zip / .rar / .7z):
/// - If preserveHunterProgress == YES: splices ONLY DLC/Event Quest blocks into player's existing saves (auto-backup first).
/// - If preserveHunterProgress == NO: installs full donor Switch saves into Documents/save/ (auto-backup first).
+ (BOOL)applyMHRiseDonorFromURL:(NSURL *)sourceURL
                         toGame:(LCMHGameEntry *)game
         preserveHunterProgress:(BOOL)preserveHunterProgress
                     summaryOut:(NSString * _Nullable * _Nullable)summaryOut
                          error:(NSError **)error;

+ (BOOL)restoreMHRiseBackupForGame:(LCMHGameEntry *)game error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
