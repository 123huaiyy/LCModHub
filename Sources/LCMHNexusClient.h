#import <Foundation/Foundation.h>
#import <TargetConditionals.h>
#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
#endif
#import "LCMHHostBridge.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, LCMHWorkshopSource) {
    LCMHWorkshopSourceNexus = 0,
    LCMHWorkshopSourceGameBanana = 1,
    LCMHWorkshopSourceThunderstore = 2,
    LCMHWorkshopSourceGitHub = 3,
    LCMHWorkshopSourceModrinth = 4,
    LCMHWorkshopSourceWebPortals = 5,
    LCMHWorkshopSourceSteamWorkshop = 6,
};

typedef NS_ENUM(NSInteger, LCMHNexusSortMode) {
    LCMHNexusSortEndorsements = 0,
    LCMHNexusSortDownloads = 1,
    LCMHNexusSortUpdated = 2,
};

typedef NS_ENUM(NSInteger, LCMHCompatLevel) {
    LCMHCompatLikelyCompatible = 0, // 🟢 大概率可用
    LCMHCompatNeedsCheck = 1,       // 🟡 需查看确认
    LCMHCompatIncompatible = 2,     // 🔴 大概率不可用（PC专属注入/修改器）
};

@interface LCMHNexusGameItem : NSObject
@property (nonatomic, assign) LCMHWorkshopSource source;
@property (nonatomic, assign) NSInteger gameId;
@property (nonatomic, copy) NSString *domainName; // Nexus domain or GB gameId string
@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) NSInteger modCount;
@end

@interface LCMHNexusModItem : NSObject
@property (nonatomic, assign) LCMHWorkshopSource source;
@property (nonatomic, assign) NSInteger modId;
@property (nonatomic, assign) NSInteger gameId;
@property (nonatomic, copy) NSString *gameDomain;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *summary;
@property (nonatomic, copy) NSString *author;
@property (nonatomic, copy, nullable) NSString *categoryName;
@property (nonatomic, copy) NSArray<NSString *> *requiredModNames;
@property (nonatomic, copy, nullable) NSString *pictureUrl;
@property (nonatomic, copy, nullable) NSString *profileUrl;
@property (nonatomic, copy, nullable) NSString *externalId;        // GitHub owner/repo, Modrinth project_id, Thunderstore full_name
@property (nonatomic, copy, nullable) NSString *directDownloadUrl; // Direct CDN URL (e.g. Thunderstore latest)
@property (nonatomic, copy, nullable) NSString *latestVersion;
@property (nonatomic, assign) uint64_t fileSizeBytes;
@property (nonatomic, assign) uint64_t steamHContentId; // Steam Workshop SteamPipe manifest GID (if modern Depot UGC)
@property (nonatomic, assign) uint64_t steamPublishedFileId; // Full 64-bit Steam Workshop publishedfileid
@property (nonatomic, assign) NSInteger endorsements;
@property (nonatomic, assign) NSInteger downloads;
@property (nonatomic, copy, nullable) NSString *updatedAt;

// Smart 3-tier compatibility evaluation
@property (nonatomic, assign) LCMHCompatLevel compatLevel;
@property (nonatomic, copy) NSString *compatBadgeText;
@property (nonatomic, copy) NSString *compatReason;
@end

@interface LCMHNexusModFile : NSObject
@property (nonatomic, assign) NSInteger fileId;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *version;
@property (nonatomic, copy) NSString *category;
@property (nonatomic, copy) NSString *fileDescription;
@property (nonatomic, copy) NSString *uri;
@property (nonatomic, copy, nullable) NSString *directDownloadUrl; // GameBanana direct CDN URL!
@property (nonatomic, assign) uint64_t sizeInBytes;
@property (nonatomic, assign) LCMHCompatLevel fileCompatLevel;
@property (nonatomic, copy, nullable) NSString *fileCompatNote;
@end

@interface LCMHNexusClient : NSObject

+ (instancetype)sharedClient;

#pragma mark - NexusMods (GraphQL v2 + REST v1)
- (void)searchGamesWithKeyword:(NSString *)keyword
                    completion:(void (^)(NSArray<LCMHNexusGameItem *> * _Nullable games, NSError * _Nullable error))completion;

- (void)fetchModsForDomain:(NSString *)gameDomain
                   keyword:(nullable NSString *)keyword
                  sortMode:(LCMHNexusSortMode)sortMode
             targetAdapter:(LCMHModAdapterType)adapter
                    offset:(NSInteger)offset
                     count:(NSInteger)count
                completion:(void (^)(NSArray<LCMHNexusModItem *> * _Nullable mods,
                                     NSInteger totalCount,
                                     NSError * _Nullable error))completion;

- (void)fetchFilesForModId:(NSInteger)modId
                    gameId:(NSInteger)gameId
                gameDomain:(nullable NSString *)gameDomain
             targetAdapter:(LCMHModAdapterType)adapter
                completion:(void (^)(NSArray<LCMHNexusModFile *> * _Nullable files, NSError * _Nullable error))completion;

- (void)fetchDirectDownloadURLForDomain:(NSString *)gameDomain
                                  modId:(NSInteger)modId
                                 fileId:(NSInteger)fileId
                                 apiKey:(NSString *)apiKey
                             completion:(void (^)(NSURL * _Nullable downloadURL, NSError * _Nullable error))completion;

/// Lightweight GraphQL lookup to backfill cover art for previously installed NexusMods entries.
- (void)fetchPictureURLForDomain:(NSString *)gameDomain
                           modId:(NSInteger)modId
                      completion:(void (^)(NSString * _Nullable pictureUrl))completion;

#pragma mark - GameBanana (REST API v11 — Zero API Key & Direct CDN Downloads)
- (void)searchGameBananaGamesWithKeyword:(NSString *)keyword
                              completion:(void (^)(NSArray<LCMHNexusGameItem *> * _Nullable games, NSError * _Nullable error))completion;

- (void)fetchGameBananaModsForGameId:(NSInteger)gbGameId
                             keyword:(nullable NSString *)keyword
                            sortMode:(LCMHNexusSortMode)sortMode
                       targetAdapter:(LCMHModAdapterType)adapter
                                page:(NSInteger)page
                          completion:(void (^)(NSArray<LCMHNexusModItem *> * _Nullable mods,
                                               BOOL hasMore,
                                               NSError * _Nullable error))completion;

- (void)fetchGameBananaFilesForModId:(NSInteger)gbModId
                              gameId:(NSInteger)gbGameId
                          gameDomain:(nullable NSString *)gameDomain
                       targetAdapter:(LCMHModAdapterType)adapter
                          completion:(void (^)(NSArray<LCMHNexusModFile *> * _Nullable files,
                                               NSString * _Nullable fullSummary,
                                               NSError * _Nullable error))completion;

#pragma mark - Thunderstore (Public Direct CDN API)
- (void)searchThunderstoreCommunitiesWithKeyword:(NSString *)keyword
                                      completion:(void (^)(NSArray<LCMHNexusGameItem *> * _Nullable games, NSError * _Nullable error))completion;

- (void)fetchThunderstoreModsForCommunity:(NSString *)communitySlug
                                  keyword:(nullable NSString *)keyword
                                 sortMode:(LCMHNexusSortMode)sortMode
                            targetAdapter:(LCMHModAdapterType)adapter
                                   offset:(NSInteger)offset
                                    count:(NSInteger)count
                               completion:(void (^)(NSArray<LCMHNexusModItem *> * _Nullable mods,
                                                    NSInteger totalCount,
                                                    NSError * _Nullable error))completion;

#pragma mark - GitHub Releases (Public Open-Source Mod API)
- (void)fetchGitHubModsWithQuery:(NSString *)query
                        sortMode:(LCMHNexusSortMode)sortMode
                   targetAdapter:(LCMHModAdapterType)adapter
                            page:(NSInteger)page
                      completion:(void (^)(NSArray<LCMHNexusModItem *> * _Nullable mods,
                                           BOOL hasMore,
                                           NSError * _Nullable error))completion;

- (void)fetchGitHubFilesForRepoFullName:(NSString *)fullName
                          targetAdapter:(LCMHModAdapterType)adapter
                             gameDomain:(nullable NSString *)gameDomain
                                 gameId:(NSInteger)gameId
                             completion:(void (^)(NSArray<LCMHNexusModFile *> * _Nullable files,
                                                  NSError * _Nullable error))completion;

#pragma mark - Modrinth (Public REST API v2)
- (void)fetchModrinthModsWithQuery:(nullable NSString *)query
                          sortMode:(LCMHNexusSortMode)sortMode
                     targetAdapter:(LCMHModAdapterType)adapter
                            offset:(NSInteger)offset
                             count:(NSInteger)count
                        completion:(void (^)(NSArray<LCMHNexusModItem *> * _Nullable mods,
                                             NSInteger totalCount,
                                             NSError * _Nullable error))completion;

- (void)fetchModrinthFilesForProjectId:(NSString *)projectId
                         targetAdapter:(LCMHModAdapterType)adapter
                            gameDomain:(nullable NSString *)gameDomain
                                gameId:(NSInteger)gameId
                            completion:(void (^)(NSArray<LCMHNexusModFile *> * _Nullable files,
                                                 NSError * _Nullable error))completion;

#pragma mark - Downloads, Compatibility & Thumbnails
- (NSURLSessionDownloadTask *)downloadFileFromURL:(NSURL *)url
                                suggestedFileName:(NSString *)fileName
                                         progress:(nullable void (^)(double fraction, int64_t written, int64_t total))progress
                                       completion:(void (^)(NSURL * _Nullable localFileURL, NSError * _Nullable error))completion;

#if TARGET_OS_IPHONE
- (void)loadThumbnailURL:(nullable NSString *)urlString
              completion:(void (^)(UIImage * _Nullable image))completion;
- (void)purgeThumbnailCache;
#endif

/// Returns YES for .NET / Mono / Godot C# games whose iOS JIT ports can execute cross-platform managed CIL .dll assemblies (RimWorld, Slay the Spire II, Stardew Valley, Hollow Knight).
+ (BOOL)isManagedCSharpGameDomain:(nullable NSString *)gameDomain
                           gameId:(NSInteger)gameId
                           source:(LCMHWorkshopSource)source;

/// Evaluates compatibility for any mod across MHRise / MHGU / Switch / C# Managed / Generic iOS ports.
+ (void)evaluateCompatibilityForMod:(LCMHNexusModItem *)mod targetAdapter:(LCMHModAdapterType)adapter;
+ (void)evaluateCompatibilityForFile:(LCMHNexusModFile *)file
                       targetAdapter:(LCMHModAdapterType)adapter
                          gameDomain:(nullable NSString *)gameDomain
                              gameId:(NSInteger)gameId
                              source:(LCMHWorkshopSource)source;
+ (void)evaluateCompatibilityForFile:(LCMHNexusModFile *)file targetAdapter:(LCMHModAdapterType)adapter;

@end

NS_ASSUME_NONNULL_END
