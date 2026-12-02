#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, LCMHNexusSortMode) {
    LCMHNexusSortEndorsements = 0,
    LCMHNexusSortDownloads = 1,
    LCMHNexusSortUpdated = 2,
};

typedef NS_ENUM(NSInteger, LCMHSwitchCompatHint) {
    LCMHSwitchCompatNeutral = 0,
    LCMHSwitchCompatLikelyAssets = 1,
    LCMHSwitchCompatLikelyPCScript = 2,
};

@interface LCMHNexusGameItem : NSObject
@property (nonatomic, assign) NSInteger gameId;
@property (nonatomic, copy) NSString *domainName;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) NSInteger modCount;
@end

@interface LCMHNexusModItem : NSObject
@property (nonatomic, assign) NSInteger modId;
@property (nonatomic, assign) NSInteger gameId;
@property (nonatomic, copy) NSString *gameDomain;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *summary;
@property (nonatomic, copy) NSString *author;
@property (nonatomic, copy, nullable) NSString *pictureUrl;
@property (nonatomic, assign) NSInteger endorsements;
@property (nonatomic, assign) NSInteger downloads;
@property (nonatomic, copy, nullable) NSString *updatedAt;
@property (nonatomic, assign) LCMHSwitchCompatHint switchCompatHint;
@end

@interface LCMHNexusModFile : NSObject
@property (nonatomic, assign) NSInteger fileId;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *version;
@property (nonatomic, copy) NSString *category;
@property (nonatomic, copy) NSString *fileDescription;
@property (nonatomic, copy) NSString *uri;
@property (nonatomic, assign) uint64_t sizeInBytes;
@end

@interface LCMHNexusClient : NSObject

+ (instancetype)sharedClient;

/// Searches all games on NexusMods via public GraphQL v2 (no API key required).
- (void)searchGamesWithKeyword:(NSString *)keyword
                    completion:(void (^)(NSArray<LCMHNexusGameItem *> * _Nullable games, NSError * _Nullable error))completion;

/// Fetches mods for a given NexusMods game domain with optional search query & pagination (no API key required).
- (void)fetchModsForDomain:(NSString *)gameDomain
                   keyword:(nullable NSString *)keyword
                  sortMode:(LCMHNexusSortMode)sortMode
                    offset:(NSInteger)offset
                     count:(NSInteger)count
                completion:(void (^)(NSArray<LCMHNexusModItem *> * _Nullable mods,
                                     NSInteger totalCount,
                                     NSError * _Nullable error))completion;

/// Fetches downloadable files for a mod via public GraphQL v2 (no API key required).
- (void)fetchFilesForModId:(NSInteger)modId
                    gameId:(NSInteger)gameId
                completion:(void (^)(NSArray<LCMHNexusModFile *> * _Nullable files, NSError * _Nullable error))completion;

/// Optional Premium API v1 direct download link lookup (returns 403 error if free-tier key).
- (void)fetchDirectDownloadURLForDomain:(NSString *)gameDomain
                                  modId:(NSInteger)modId
                                 fileId:(NSInteger)fileId
                                 apiKey:(NSString *)apiKey
                             completion:(void (^)(NSURL * _Nullable downloadURL, NSError * _Nullable error))completion;

/// Downloads a direct URL to Downloads/ with live progress.
- (NSURLSessionDownloadTask *)downloadFileFromURL:(NSURL *)url
                                suggestedFileName:(NSString *)fileName
                                         progress:(nullable void (^)(double fraction, int64_t written, int64_t total))progress
                                       completion:(void (^)(NSURL * _Nullable localFileURL, NSError * _Nullable error))completion;

/// Async bounded thumbnail loader (purged automatically before game launch / on memory warning).
- (void)loadThumbnailURL:(nullable NSString *)urlString
              completion:(void (^)(UIImage * _Nullable image))completion;
- (void)purgeThumbnailCache;

+ (LCMHSwitchCompatHint)inferSwitchCompatForTitle:(NSString *)title summary:(NSString *)summary;

@end

NS_ASSUME_NONNULL_END
