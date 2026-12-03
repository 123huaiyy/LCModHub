#import <Foundation/Foundation.h>
#import "LCMHHostBridge.h"
#import "LCMHNexusClient.h"

NS_ASSUME_NONNULL_BEGIN

extern NSErrorDomain const LCMHSteamErrorDomain;

typedef NS_ENUM(NSInteger, LCMHSteamErrorCode) {
    LCMHSteamErrorNotLoggedIn = 1001,
    LCMHSteamErrorNoGameLicense = 1002,
    LCMHSteamErrorAuthFailed = 1003,
    LCMHSteamErrorNetwork = 1004,
    LCMHSteamErrorProtocol = 1005,
    LCMHSteamErrorNoWorkshop = 1006,
    LCMHSteamErrorCancelled = 1007,
};

@interface LCMHSteamAccountInfo : NSObject
@property (nonatomic, copy) NSString *accountName;
@property (nonatomic, assign) uint64_t steamId64;
@property (nonatomic, assign, readonly) BOOL isLoggedIn;
@end

@interface LCMHSteamQRSession : NSObject
@property (nonatomic, assign) uint64_t clientId;
@property (nonatomic, strong) NSData *requestId;
@property (nonatomic, copy) NSString *challengeURL;
@property (nonatomic, assign) NSTimeInterval pollInterval;
@end

@interface LCMHSteamCredSession : NSObject
@property (nonatomic, assign) uint64_t clientId;
@property (nonatomic, strong) NSData *requestId;
@property (nonatomic, assign) uint64_t steamId64;
@property (nonatomic, assign) NSTimeInterval pollInterval;
@property (nonatomic, assign) BOOL requiresEmailCode;
@property (nonatomic, assign) BOOL requiresDeviceCode;
@property (nonatomic, assign) BOOL requiresDeviceConfirmation;
@property (nonatomic, copy, nullable) NSString *associatedMessage;
@end

@interface LCMHSteamManifestChunk : NSObject
@property (nonatomic, strong) NSData *sha1; // 20 bytes
@property (nonatomic, assign) uint32_t adler32;
@property (nonatomic, assign) uint64_t offset;
@property (nonatomic, assign) uint32_t cbOriginal;
@property (nonatomic, assign) uint32_t cbCompressed;
@end

@interface LCMHSteamManifestFile : NSObject
@property (nonatomic, copy) NSString *relativePath;
@property (nonatomic, assign) uint64_t fileSize;
@property (nonatomic, assign) uint32_t flags;
@property (nonatomic, assign) BOOL isDirectory;
@property (nonatomic, copy) NSArray<LCMHSteamManifestChunk *> *chunks;
@end

@interface LCMHSteamDownloadHandle : NSObject
@property (nonatomic, assign, readonly, getter=isCancelled) BOOL cancelled;
- (void)cancel;
@end

@interface LCMHSteamWorkshopClient : NSObject

+ (instancetype)sharedClient;

#pragma mark - Legitimate Steam Account Session (Keychain-backed on iOS)
- (nullable LCMHSteamAccountInfo *)currentAccount;
- (BOOL)isLoggedIn;
- (void)signOut;

- (void)beginQRAuthSessionWithCompletion:(void (^)(LCMHSteamQRSession * _Nullable session,
                                                   NSError * _Nullable error))completion;

- (void)beginCredentialsAuthWithUsername:(NSString *)username
                                password:(NSString *)password
                              completion:(void (^)(LCMHSteamCredSession * _Nullable session,
                                                   NSError * _Nullable error))completion;

- (void)submitSteamGuardCode:(NSString *)code
                  forSession:(LCMHSteamCredSession *)session
                 isEmailCode:(BOOL)isEmailCode
                  completion:(void (^)(BOOL accepted, NSError * _Nullable error))completion;

- (void)pollAuthSessionWithClientId:(uint64_t)clientId
                          requestId:(NSData *)requestId
                         completion:(void (^)(BOOL completed,
                                              NSString * _Nullable rotatedChallengeURL,
                                              uint64_t rotatedClientId,
                                              LCMHSteamAccountInfo * _Nullable account,
                                              NSError * _Nullable error))completion;

#pragma mark - Steam Store & Workshop Browse / Search (Public, Keyless)
- (void)searchSteamGamesWithKeyword:(NSString *)keyword
                         completion:(void (^)(NSArray<LCMHNexusGameItem *> * _Nullable games,
                                              NSError * _Nullable error))completion;

- (void)fetchWorkshopModsForAppId:(NSInteger)appId
                          keyword:(nullable NSString *)keyword
                         sortMode:(LCMHNexusSortMode)sortMode
                    targetAdapter:(LCMHModAdapterType)adapter
                             page:(NSInteger)page
                       completion:(void (^)(NSArray<LCMHNexusModItem *> * _Nullable mods,
                                            BOOL hasMore,
                                            BOOL workshopUnavailable,
                                            NSError * _Nullable error))completion;

- (void)fetchWorkshopItemDetailsById:(uint64_t)publishedFileId
                       targetAdapter:(LCMHModAdapterType)adapter
                          completion:(void (^)(LCMHNexusModItem * _Nullable modItem,
                                               NSError * _Nullable error))completion;

#pragma mark - SteamPipe Depot / UGC Download (Official Valve Protocol + Ownership Check)
/// Downloads a Steam Workshop item using Valve's official Steam3 WebSocket CM + SteamPipe CDN protocol.
/// Verifies legitimate game license ownership on Valve's servers via ClientGetDepotDecryptionKey.
- (LCMHSteamDownloadHandle *)downloadWorkshopItem:(LCMHNexusModItem *)modItem
                           allowAnonymousFallback:(BOOL)allowAnonymous
                                         progress:(nullable void (^)(NSString *statusText, double fraction))progress
                                       completion:(void (^)(NSURL * _Nullable extractedDirOrFileURL,
                                                            NSError * _Nullable error))completion;

@end

#pragma mark - Exported Low-Level Protocol & Crypto Helpers (Unit-Tested on macOS Host)

/// Extracts SteamID64 from the `sub` claim of a Steam JWT refresh_token/access_token.
FOUNDATION_EXPORT uint64_t LCMHSteamExtractSteamIdFromJWT(NSString * _Nullable jwt);

/// Builds an ASN.1 PKCS#1 RSAPublicKey DER blob suitable for SecKeyCreateWithData.
FOUNDATION_EXPORT NSData * _Nullable LCMHSteamBuildRSAPublicKeyDER(NSData *modulusBytes, NSData *exponentBytes);

/// Encrypts a password string using Steam's RSA public key (hex modulus + hex exponent) with PKCS#1 v1.5 padding.
FOUNDATION_EXPORT NSString * _Nullable LCMHSteamEncryptPasswordWithRSAHex(NSString *password,
                                                                          NSString *modulusHex,
                                                                          NSString *exponentHex,
                                                                          NSError **error);

/// Steam SymmetricEncrypt / SymmetricDecrypt (16B AES-256-ECB IV + AES-256-CBC PKCS#7 body).
FOUNDATION_EXPORT NSData * _Nullable LCMHSteamSymmetricEncrypt(NSData *plainData, NSData *depotKey32, NSError **error);
FOUNDATION_EXPORT NSData * _Nullable LCMHSteamSymmetricDecrypt(NSData *cipherData, NSData *depotKey32, NSError **error);

/// Decompresses a decrypted SteamPipe depot chunk (supports VSZa Zstd, VZ LZMA, PK ZIP, and raw).
FOUNDATION_EXPORT NSData * _Nullable LCMHSteamDecompressChunkPayload(NSData *decryptedChunk,
                                                                     uint32_t expectedOriginalSize,
                                                                     NSError **error);

/// Parses a SteamPipe ContentManifest (raw or ZIP-wrapped), decrypting filenames if encrypted.
FOUNDATION_EXPORT NSArray<LCMHSteamManifestFile *> * _Nullable LCMHSteamParseContentManifest(NSData *rawManifestData,
                                                                                             NSData *depotKey32,
                                                                                             NSError **error);

/// Unpacks a raw Steam3 CM protobuf packet, recursively expanding EMsgMulti (including gzip payloads).
/// Returns an array of dictionaries with keys: @"emsg" (NSNumber), @"header" (NSData), @"body" (NSData).
FOUNDATION_EXPORT NSArray<NSDictionary<NSString *, id> *> *LCMHSteamUnpackCMPacket(NSData *rawPacket);

/// Extracts ordered unique Steam Workshop publishedfileids from Steam Community Workshop browse HTML.
FOUNDATION_EXPORT NSArray<NSString *> *LCMHSteamExtractWorkshopIdsFromBrowseHTML(NSString *html,
                                                                                 BOOL * _Nullable workshopUnavailableOut);

/// Parses ISteamRemoteStorage/GetPublishedFileDetails/v1 JSON into LCMHNexusModItem objects.
FOUNDATION_EXPORT NSArray<LCMHNexusModItem *> *LCMHSteamParsePublishedFileDetailsJSON(NSData *jsonData,
                                                                                      LCMHModAdapterType adapter);

/// Extracts a numeric Steam Workshop publishedfileid from either a raw ID string or a Steam Workshop URL.
FOUNDATION_EXPORT uint64_t LCMHSteamExtractPublishedFileIdFromInput(NSString * _Nullable input);

NS_ASSUME_NONNULL_END
