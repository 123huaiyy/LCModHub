#import "LCMHNexusModDetailVC.h"
#import "LCMHCommon.h"
#import "LCMHModManager.h"
#import "LCMHDownloader.h"
#import "LCMHDownloadSheetVC.h"
#import "LCMHNexusWebDownloadVC.h"
#import "LCMHEventQuestUnlocker.h"
#import "LCMHSteamWorkshopClient.h"
#import "LCMHSteamAuthVC.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#pragma mark - Fullscreen Selectable Mod Description Reader (Supports iOS Native Translate & Copy)

@interface LCMHModDescriptionReaderVC : UIViewController
@property (nonatomic, copy) NSString *modTitleText;
@property (nonatomic, copy) NSString *bodyText;
@end

@implementation LCMHModDescriptionReaderVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.title = self.modTitleText.length > 0 ? self.modTitleText : @"Mod 完整简介";

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭"
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(closeTapped)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"复制全文"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(copyAllTapped)];

    UITextView *tv = [UITextView new];
    tv.translatesAutoresizingMaskIntoConstraints = NO;
    tv.editable = NO;
    tv.selectable = YES;
    tv.dataDetectorTypes = UIDataDetectorTypeLink;
    tv.alwaysBounceVertical = YES;
    tv.backgroundColor = UIColor.systemBackgroundColor;
    tv.textContainerInset = UIEdgeInsetsMake(16, 16, 28, 16);

    NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
    ps.lineSpacing = 5.0;
    ps.paragraphSpacing = 8.0;
    NSAttributedString *attr = [[NSAttributedString alloc] initWithString:(self.bodyText ?: @"")
                                                               attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:14.5],
        NSForegroundColorAttributeName: UIColor.labelColor,
        NSParagraphStyleAttributeName: ps,
    }];
    tv.attributedText = attr;
    [self.view addSubview:tv];

    [NSLayoutConstraint activateConstraints:@[
        [tv.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [tv.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [tv.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [tv.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)copyAllTapped {
    UIPasteboard.generalPasteboard.string = self.bodyText ?: @"";
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"已复制完整简介"
                                                                message:@"简介全文已复制到剪贴板；在阅读页长按任意英文段落也可直接调用 iOS 系统「翻译」。"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end

#pragma mark - LCMHNexusModDetailVC

typedef NS_ENUM(NSInteger, LCMHDetailSectionType) {
    LCMHDetailSectionRequirements = 0,
    LCMHDetailSectionDescription = 1,
    LCMHDetailSectionFiles = 2,
};

@interface LCMHNexusModDetailVC () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) LCMHNexusModItem *modItem;
@property (nonatomic, strong) LCMHGameEntry *targetGame;
@property (nonatomic, strong) NSArray<LCMHNexusModFile *> *files;
@property (nonatomic, strong) NSArray<LCMHModRecord *> *installedModsCache;
@property (nonatomic, assign) BOOL loadingFiles;
@property (nonatomic, assign) BOOL loadingDetails;
@property (nonatomic, assign) BOOL descriptionExpanded;
@property (nonatomic, copy, nullable) NSString *loadError;

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIImageView *bannerImageView;
@property (nonatomic, strong, nullable) UIAlertController *progressAlert;
@property (nonatomic, strong, nullable) LCMHSteamDownloadHandle *activeSteamDownload;
@end

@implementation LCMHNexusModDetailVC

- (instancetype)initWithModItem:(LCMHNexusModItem *)modItem targetGame:(LCMHGameEntry *)targetGame {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _modItem = modItem;
        _targetGame = targetGame;
        _files = @[];
        _installedModsCache = @[];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    switch (self.modItem.source) {
        case LCMHWorkshopSourceGameBanana: self.title = @"香蕉网 Mod 详情"; break;
        case LCMHWorkshopSourceThunderstore: self.title = @"Thunderstore 详情"; break;
        case LCMHWorkshopSourceGitHub: self.title = @"GitHub Release 详情"; break;
        case LCMHWorkshopSourceModrinth: self.title = @"Modrinth 详情"; break;
        case LCMHWorkshopSourceSteamWorkshop: self.title = @"Steam 创意工坊详情"; break;
        default: self.title = @"N 网 Mod 详情"; break;
    }

    if (!self.navigationController || self.navigationController.viewControllers.firstObject == self) {
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭"
                                                                                 style:UIBarButtonItemStylePlain
                                                                                target:self
                                                                                action:@selector(closeTapped)];
    }
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"网页打开"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(openWebPageTapped)];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 82;
    [self.view addSubview:self.tableView];

    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    self.installedModsCache = [[LCMHModManager sharedManager] modsForGameKey:self.targetGame.gameKey] ?: @[];
    [self buildHeaderView];
    [self loadModFullDetails];
    [self loadModFiles];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.installedModsCache = [[LCMHModManager sharedManager] modsForGameKey:self.targetGame.gameKey] ?: @[];
    [self.tableView reloadData];
}

- (void)buildHeaderView {
    CGFloat w = self.view.bounds.size.width > 0 ? self.view.bounds.size.width : 375.0;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 340)];

    self.bannerImageView = [UIImageView new];
    self.bannerImageView.translatesAutoresizingMaskIntoConstraints = NO;
    self.bannerImageView.contentMode = UIViewContentModeScaleAspectFill;
    self.bannerImageView.clipsToBounds = YES;
    self.bannerImageView.layer.cornerRadius = 16;
    self.bannerImageView.backgroundColor = UIColor.secondarySystemFillColor;
    [header addSubview:self.bannerImageView];

    UILabel *titleLabel = [UILabel new];
    titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    titleLabel.font = [UIFont systemFontOfSize:19 weight:UIFontWeightBold];
    titleLabel.textColor = UIColor.labelColor;
    titleLabel.numberOfLines = 2;
    titleLabel.text = self.modItem.name;
    [header addSubview:titleLabel];

    UILabel *metaLabel = [UILabel new];
    metaLabel.translatesAutoresizingMaskIntoConstraints = NO;
    metaLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    metaLabel.textColor = UIColor.secondaryLabelColor;
    NSString *srcName = @"NexusMods";
    if (self.modItem.source == LCMHWorkshopSourceGameBanana) srcName = @"香蕉网 (免登录多线程直链)";
    else if (self.modItem.source == LCMHWorkshopSourceThunderstore) srcName = @"Thunderstore (免登录多线程直链)";
    else if (self.modItem.source == LCMHWorkshopSourceGitHub) srcName = @"GitHub Releases (开源多线程直链)";
    else if (self.modItem.source == LCMHWorkshopSourceModrinth) srcName = @"Modrinth (免登录多线程直链)";
    else if (self.modItem.source == LCMHWorkshopSourceSteamWorkshop) srcName = @"Steam 创意工坊（需正版游戏账号校验）";
    metaLabel.text = [NSString stringWithFormat:@"%@ · 作者：%@ · 👍 %ld · 分类：%@",
                      srcName,
                      self.modItem.author.length ? self.modItem.author : @"未知",
                      (long)self.modItem.endorsements,
                      self.modItem.categoryName.length ? self.modItem.categoryName : @"通用"];
    [header addSubview:metaLabel];

    // 3-Tier Compatibility Diagnosis Card
    UIView *compatCard = [UIView new];
    compatCard.translatesAutoresizingMaskIntoConstraints = NO;
    compatCard.layer.cornerRadius = 12;
    compatCard.layer.borderWidth = 0.8;
    UIColor *accent = (self.modItem.compatLevel == LCMHCompatIncompatible) ? UIColor.systemRedColor
                    : (self.modItem.compatLevel == LCMHCompatLikelyCompatible) ? UIColor.systemGreenColor
                    : UIColor.systemOrangeColor;
    compatCard.backgroundColor = [accent colorWithAlphaComponent:0.12];
    compatCard.layer.borderColor = [accent colorWithAlphaComponent:0.4].CGColor;
    [header addSubview:compatCard];

    UILabel *compatLabel = [UILabel new];
    compatLabel.translatesAutoresizingMaskIntoConstraints = NO;
    compatLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
    compatLabel.textColor = accent;
    compatLabel.numberOfLines = 0;
    if (self.modItem.source == LCMHWorkshopSourceSteamWorkshop) {
        compatLabel.text = [NSString stringWithFormat:@"%@：%@\n🎯 目标游戏：%@（Steam 创意工坊 ID #%llu）\n🛡️ 正版账号说明：需登录已拥有此正版游戏的 Steam 账号方可下载（没有对应正版游戏账号无法下载，仅少数官方开放匿名工坊的游戏例外）。",
                            self.modItem.compatBadgeText.length ? self.modItem.compatBadgeText : @"兼容性评估",
                            self.modItem.compatReason,
                            self.targetGame.displayName,
                            self.modItem.steamPublishedFileId];
    } else {
        compatLabel.text = [NSString stringWithFormat:@"%@：%@\n🎯 目标游戏：%@（已内置自动解压 ZIP / RAR / 7Z）",
                            self.modItem.compatBadgeText.length ? self.modItem.compatBadgeText : @"兼容性评估",
                            self.modItem.compatReason,
                            self.targetGame.displayName];
    }
    [compatCard addSubview:compatLabel];

    UILabel *summaryLabel = [UILabel new];
    summaryLabel.translatesAutoresizingMaskIntoConstraints = NO;
    summaryLabel.font = [UIFont systemFontOfSize:13];
    summaryLabel.textColor = UIColor.secondaryLabelColor;
    summaryLabel.numberOfLines = 4;
    summaryLabel.text = self.modItem.summary.length > 0 ? self.modItem.summary : @"（作者未提供简介）";
    [header addSubview:summaryLabel];

    [NSLayoutConstraint activateConstraints:@[
        [self.bannerImageView.topAnchor constraintEqualToAnchor:header.topAnchor constant:12],
        [self.bannerImageView.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16],
        [self.bannerImageView.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-16],
        [self.bannerImageView.heightAnchor constraintEqualToConstant:168],

        [titleLabel.topAnchor constraintEqualToAnchor:self.bannerImageView.bottomAnchor constant:12],
        [titleLabel.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16],
        [titleLabel.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-16],

        [metaLabel.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:4],
        [metaLabel.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16],
        [metaLabel.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-16],

        [compatCard.topAnchor constraintEqualToAnchor:metaLabel.bottomAnchor constant:10],
        [compatCard.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16],
        [compatCard.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-16],

        [compatLabel.topAnchor constraintEqualToAnchor:compatCard.topAnchor constant:8],
        [compatLabel.bottomAnchor constraintEqualToAnchor:compatCard.bottomAnchor constant:-8],
        [compatLabel.leadingAnchor constraintEqualToAnchor:compatCard.leadingAnchor constant:10],
        [compatLabel.trailingAnchor constraintEqualToAnchor:compatCard.trailingAnchor constant:-10],

        [summaryLabel.topAnchor constraintEqualToAnchor:compatCard.bottomAnchor constant:8],
        [summaryLabel.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16],
        [summaryLabel.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-16],
        [summaryLabel.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-10],
    ]];

    CGSize fit = [header systemLayoutSizeFittingSize:CGSizeMake(w, UILayoutFittingCompressedSize.height)
                       withHorizontalFittingPriority:UILayoutPriorityRequired
                             verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    header.frame = CGRectMake(0, 0, w, fit.height);
    self.tableView.tableHeaderView = header;

    __weak typeof(self) weakSelf = self;
    [[LCMHNexusClient sharedClient] loadThumbnailURL:self.modItem.pictureUrl completion:^(UIImage *image) {
        if (image) weakSelf.bannerImageView.image = image;
    }];
}

- (void)loadModFullDetails {
    if (self.modItem.source == LCMHWorkshopSourceNexus && self.modItem.modId > 0) {
        if (self.modItem.fullDescription.length > 0) {
            self.loadingDetails = NO;
            return;
        }
        self.loadingDetails = YES;
        LCMHModAdapterType ad = [[LCMHModManager sharedManager] effectiveAdapterForGame:self.targetGame];
        __weak typeof(self) weakSelf = self;
        [[LCMHNexusClient sharedClient] fetchModDetailsForDomain:self.modItem.gameDomain
                                                          gameId:self.modItem.gameId
                                                           modId:self.modItem.modId
                                                   targetAdapter:ad
                                                      completion:^(LCMHNexusModItem *detailed, NSError *error) {
            if (!weakSelf) return;
            weakSelf.loadingDetails = NO;
            if (detailed) {
                if (detailed.fullDescription.length > 0) weakSelf.modItem.fullDescription = detailed.fullDescription;
                if (detailed.summary.length > 0 && weakSelf.modItem.summary.length == 0) weakSelf.modItem.summary = detailed.summary;
                if (detailed.requirements.count > 0) weakSelf.modItem.requirements = detailed.requirements;
                if (detailed.requiredModNames.count > 0) weakSelf.modItem.requiredModNames = detailed.requiredModNames;
                if (detailed.descriptionRequirementHints.count > 0) weakSelf.modItem.descriptionRequirementHints = detailed.descriptionRequirementHints;
                if (detailed.pictureUrl.length > 0 && weakSelf.modItem.pictureUrl.length == 0) {
                    weakSelf.modItem.pictureUrl = detailed.pictureUrl;
                    [[LCMHNexusClient sharedClient] loadThumbnailURL:detailed.pictureUrl completion:^(UIImage *image) {
                        if (image) weakSelf.bannerImageView.image = image;
                    }];
                }
            }
            [weakSelf.tableView reloadData];
        }];
    } else if (self.modItem.source == LCMHWorkshopSourceGameBanana) {
        // Full description arrives together with fetchGameBananaFilesForModId:
        self.loadingDetails = (self.modItem.fullDescription.length == 0);
    } else {
        if (self.modItem.fullDescription.length == 0 && self.modItem.summary.length > 0) {
            NSString *fmt = [LCMHNexusClient formatModDescription:self.modItem.summary];
            self.modItem.fullDescription = fmt;
            self.modItem.descriptionRequirementHints = [LCMHNexusClient extractRequirementHintsFromFormattedDescription:fmt];
        }
        self.loadingDetails = NO;
    }
}

- (void)loadModFiles {
    self.loadingFiles = YES;
    self.loadError = nil;
    [self.tableView reloadData];

    LCMHModAdapterType ad = [[LCMHModManager sharedManager] effectiveAdapterForGame:self.targetGame];
    __weak typeof(self) weakSelf = self;

    if (self.modItem.source == LCMHWorkshopSourceSteamWorkshop) {
        self.loadingFiles = NO;
        LCMHNexusModFile *f = [LCMHNexusModFile new];
        f.fileId = (NSInteger)(self.modItem.steamPublishedFileId & 0x7FFFFFFFFFFFFFFFULL);
        f.name = self.modItem.name.length ? self.modItem.name : [NSString stringWithFormat:@"Workshop #%llu", self.modItem.steamPublishedFileId];
        f.uri = [NSString stringWithFormat:@"steam_ws_%llu", self.modItem.steamPublishedFileId];
        f.version = [NSString stringWithFormat:@"ID #%llu", self.modItem.steamPublishedFileId];
        f.category = @"MAIN";
        f.sizeInBytes = self.modItem.fileSizeBytes;
        f.directDownloadUrl = self.modItem.directDownloadUrl;
        LCMHSteamAccountInfo *acc = [[LCMHSteamWorkshopClient sharedClient] currentAccount];
        f.fileCompatLevel = self.modItem.compatLevel;
        if (self.modItem.directDownloadUrl.length > 0) {
            f.fileCompatNote = @"Steam 官方旧版 UGC 直链 · 点击下载自动导入";
        } else if (acc) {
            f.fileCompatNote = [NSString stringWithFormat:@"✅ 已登录 Steam：%@ · 点击校验正版权限并下载", acc.accountName];
        } else {
            f.fileCompatNote = @"⚠️ 未登录 Steam · 需对应正版游戏账号才能下载（点击登录/下载）";
        }
        self.files = @[f];
        [self.tableView reloadData];
        return;
    }

    if (self.modItem.source == LCMHWorkshopSourceThunderstore) {
        self.loadingFiles = NO;
        if (self.modItem.directDownloadUrl.length > 0) {
            LCMHNexusModFile *f = [LCMHNexusModFile new];
            f.fileId = 1;
            NSString *ver = self.modItem.latestVersion.length ? self.modItem.latestVersion : @"latest";
            f.name = [NSString stringWithFormat:@"%@-%@.zip", self.modItem.name ?: @"mod", ver];
            f.uri = f.name;
            f.version = ver;
            f.category = @"MAIN";
            f.directDownloadUrl = self.modItem.directDownloadUrl;
            f.sizeInBytes = self.modItem.fileSizeBytes;
            [LCMHNexusClient evaluateCompatibilityForFile:f
                                            targetAdapter:ad
                                               gameDomain:self.modItem.gameDomain
                                                   gameId:self.modItem.gameId
                                                   source:LCMHWorkshopSourceThunderstore];
            self.files = @[f];
        } else {
            self.files = @[];
        }
        [self.tableView reloadData];
        return;
    }

    if (self.modItem.source == LCMHWorkshopSourceGitHub) {
        [[LCMHNexusClient sharedClient] fetchGitHubFilesForRepoFullName:self.modItem.externalId ?: @""
                                                          targetAdapter:ad
                                                             gameDomain:self.targetGame.defaultNexusDomain
                                                                 gameId:self.targetGame.defaultNexusGameId
                                                             completion:^(NSArray<LCMHNexusModFile *> *files, NSError *error) {
            weakSelf.loadingFiles = NO;
            if (error) weakSelf.loadError = error.localizedDescription;
            else weakSelf.files = files ?: @[];
            [weakSelf.tableView reloadData];
        }];
        return;
    }

    if (self.modItem.source == LCMHWorkshopSourceModrinth) {
        [[LCMHNexusClient sharedClient] fetchModrinthFilesForProjectId:self.modItem.externalId ?: @""
                                                         targetAdapter:ad
                                                            gameDomain:self.targetGame.defaultNexusDomain
                                                                gameId:self.targetGame.defaultNexusGameId
                                                            completion:^(NSArray<LCMHNexusModFile *> *files, NSError *error) {
            weakSelf.loadingFiles = NO;
            if (error) weakSelf.loadError = error.localizedDescription;
            else weakSelf.files = files ?: @[];
            [weakSelf.tableView reloadData];
        }];
        return;
    }

    if (self.modItem.source == LCMHWorkshopSourceGameBanana) {
        [[LCMHNexusClient sharedClient] fetchGameBananaFilesForModId:self.modItem.modId
                                                              gameId:self.modItem.gameId
                                                          gameDomain:self.modItem.gameDomain
                                                       targetAdapter:ad
                                                          completion:^(NSArray<LCMHNexusModFile *> *files, NSString *fullSummary, NSError *error) {
            weakSelf.loadingFiles = NO;
            weakSelf.loadingDetails = NO;
            if (fullSummary.length > 0) {
                NSString *fmt = [LCMHNexusClient formatModDescription:fullSummary];
                if (fmt.length > 0) {
                    weakSelf.modItem.fullDescription = fmt;
                    weakSelf.modItem.descriptionRequirementHints = [LCMHNexusClient extractRequirementHintsFromFormattedDescription:fmt];
                }
            }
            if (error) weakSelf.loadError = error.localizedDescription;
            else weakSelf.files = files ?: @[];
            [weakSelf.tableView reloadData];
        }];
    } else {
        [[LCMHNexusClient sharedClient] fetchFilesForModId:self.modItem.modId
                                                    gameId:self.modItem.gameId
                                                gameDomain:self.modItem.gameDomain
                                             targetAdapter:ad
                                                completion:^(NSArray<LCMHNexusModFile *> *files, NSError *error) {
            weakSelf.loadingFiles = NO;
            if (error) weakSelf.loadError = error.localizedDescription;
            else weakSelf.files = files ?: @[];
            [weakSelf.tableView reloadData];
        }];
    }
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)openWebPageTapped {
    NSString *urlStr = self.modItem.profileUrl.length > 0
        ? self.modItem.profileUrl
        : [NSString stringWithFormat:@"https://www.nexusmods.com/%@/mods/%ld?tab=files",
           self.modItem.gameDomain, (long)self.modItem.modId];
    NSURL *url = [NSURL URLWithString:urlStr];
    if (url) [self presentWebDownloaderForURL:url expectedFileName:nil fileVersion:nil];
}

#pragma mark - Download & Auto-Install Flow

- (void)confirmAndDownloadFile:(LCMHNexusModFile *)file {
    if (self.modItem.compatLevel == LCMHCompatIncompatible || file.fileCompatLevel == LCMHCompatIncompatible) {
        NSString *reason = (self.modItem.compatLevel == LCMHCompatIncompatible)
            ? self.modItem.compatReason
            : (file.fileCompatNote.length ? file.fileCompatNote : self.modItem.compatReason);
        UIAlertController *warn = [UIAlertController alertControllerWithTitle:@"⚠️ 检测到该 Mod 大概率不兼容 iOS"
                                                                      message:[NSString stringWithFormat:@"%@\n\n仍要强制下载尝试吗？", reason ?: @""]
                                                               preferredStyle:UIAlertControllerStyleAlert];
        __weak typeof(self) weakSelf = self;
        [warn addAction:[UIAlertAction actionWithTitle:@"取消（推荐）" style:UIAlertActionStyleCancel handler:nil]];
        [warn addAction:[UIAlertAction actionWithTitle:@"仍要下载" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
            [weakSelf startDownloadForFile:file];
        }]];
        [self presentViewController:warn animated:YES completion:nil];
        return;
    }
    [self startDownloadForFile:file];
}

- (void)startDownloadForFile:(LCMHNexusModFile *)file {
    // 0. Steam Workshop (Official Valve Steam3 + SteamPipe Protocol with Legitimate Ownership Check)
    if (self.modItem.source == LCMHWorkshopSourceSteamWorkshop) {
        [self startSteamWorkshopDownloadFlowForFile:file];
        return;
    }

    // 1. Direct CDN URL (GameBanana, Thunderstore, GitHub Releases, Modrinth -> Motrix multi-stream engine!)
    if (file.directDownloadUrl.length > 0) {
        NSURL *dl = [NSURL URLWithString:file.directDownloadUrl];
        if (dl) {
            [self downloadDirectlyFromURL:dl file:file];
            return;
        }
    }

    // 2. NexusMods Premium API Key or Free built-in WebView (which auto-hands off Slow Download URL to multi-stream engine!)
    NSString *apiKey = [LCMHModManager sharedManager].nexusApiKey;
    NSString *webUrlStr = [NSString stringWithFormat:@"https://www.nexusmods.com/%@/mods/%ld?tab=files&file_id=%ld",
                           self.modItem.gameDomain, (long)self.modItem.modId, (long)file.fileId];
    NSURL *webURL = [NSURL URLWithString:webUrlStr];

    if (apiKey.length >= 16) {
        [self showProgressAlertTitle:@"正在请求 N 网直链…" message:file.name];
        __weak typeof(self) weakSelf = self;
        [[LCMHNexusClient sharedClient] fetchDirectDownloadURLForDomain:self.modItem.gameDomain
                                                                  modId:self.modItem.modId
                                                                 fileId:file.fileId
                                                                 apiKey:apiKey
                                                             completion:^(NSURL *downloadURL, NSError *error) {
            if (!weakSelf) return;
            [weakSelf dismissProgressAlertWithCompletion:^{
                if (downloadURL) {
                    [weakSelf downloadDirectlyFromURL:downloadURL file:file];
                } else if (webURL) {
                    [weakSelf presentWebDownloaderForURL:webURL
                                        expectedFileName:file.uri.length ? file.uri : file.name
                                             fileVersion:file.version];
                }
            }];
        }];
    } else if (webURL) {
        [self presentWebDownloaderForURL:webURL
                        expectedFileName:file.uri.length ? file.uri : file.name
                             fileVersion:file.version];
    }
}

- (void)startSteamWorkshopDownloadFlowForFile:(LCMHNexusModFile *)file {
    // Legacy Steam UGC direct file_url -> download straight via multi-stream engine
    if (self.modItem.directDownloadUrl.length > 0) {
        NSURL *dl = [NSURL URLWithString:self.modItem.directDownloadUrl];
        if (dl) {
            [self downloadDirectlyFromURL:dl file:file];
            return;
        }
    }

    if ([[LCMHSteamWorkshopClient sharedClient] isLoggedIn]) {
        [self executeSteamPipeDownloadAllowAnonymous:NO version:file.version];
        return;
    }

    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"🛡️ Steam 创意工坊正版账号校验"
                                                                message:@"Steam 创意工坊下载走 Valve 官方 SteamPipe 协议，必须校验正版游戏所有权。\n\n⚠️ 若没有拥有该正版游戏的 Steam 账号，Steam 服务器将拒绝下发解密密钥，无法下载（仅极少数由发行商官方开放匿名工坊的游戏例外）。"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"🔑 登录我的 Steam 正版账号（推荐）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf presentSteamLoginAndResumeVersion:file.version];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"尝试官方公开匿名通道（仅限开放游戏）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf executeSteamPipeDownloadAllowAnonymous:YES version:file.version];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)presentSteamLoginAndResumeVersion:(nullable NSString *)version {
    LCMHSteamAuthVC *authVC = [LCMHSteamAuthVC new];
    __weak typeof(self) weakSelf = self;
    authVC.onAuthStateChanged = ^(LCMHSteamAccountInfo *account) {
        [weakSelf loadModFiles];
        if (account) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [weakSelf executeSteamPipeDownloadAllowAnonymous:NO version:version];
            });
        }
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:authVC];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)executeSteamPipeDownloadAllowAnonymous:(BOOL)allowAnon version:(nullable NSString *)version {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"正在从 Steam 创意工坊下载…"
                                                                message:@"正在连接 Valve 官方 SteamPipe 服务器…"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"取消下载" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        [weakSelf.activeSteamDownload cancel];
        weakSelf.activeSteamDownload = nil;
        weakSelf.progressAlert = nil;
    }]];
    self.progressAlert = ac;
    [self presentViewController:ac animated:YES completion:^{
        weakSelf.activeSteamDownload = [[LCMHSteamWorkshopClient sharedClient] downloadWorkshopItem:weakSelf.modItem
                                                                             allowAnonymousFallback:allowAnon
                                                                                           progress:^(NSString *statusText, double fraction) {
            if (!weakSelf.progressAlert) return;
            int pct = (int)llround(MAX(0.0, MIN(1.0, fraction)) * 100.0);
            weakSelf.progressAlert.title = [NSString stringWithFormat:@"Steam 创意工坊下载中 (%d%%)", pct];
            weakSelf.progressAlert.message = statusText;
        } completion:^(NSURL *extractedDirOrFileURL, NSError *error) {
            weakSelf.activeSteamDownload = nil;
            if (!weakSelf) return;
            [weakSelf dismissProgressAlertWithCompletion:^{
                if (error || !extractedDirOrFileURL) {
                    if (error.code == LCMHSteamErrorCancelled) return;
                    if (error.code == LCMHSteamErrorNoGameLicense || error.code == LCMHSteamErrorNotLoggedIn || error.code == LCMHSteamErrorAuthFailed) {
                        UIAlertController *errAc = [UIAlertController alertControllerWithTitle:@"❌ 无法从 Steam 创意工坊下载"
                                                                                       message:error.localizedDescription
                                                                                preferredStyle:UIAlertControllerStyleAlert];
                        [errAc addAction:[UIAlertAction actionWithTitle:@"🔑 登录 / 切换正版 Steam 账号" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                            [weakSelf presentSteamLoginAndResumeVersion:version];
                        }]];
                        [errAc addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleCancel handler:nil]];
                        [weakSelf presentViewController:errAc animated:YES completion:nil];
                        return;
                    }
                    [weakSelf showAlertTitle:@"Steam 工坊下载失败" message:error.localizedDescription ?: @"网络或协议异常，请稍后重试。"];
                    return;
                }
                [weakSelf showProgressAlertTitle:@"下载解密完成，正在自动导入游戏…" message:weakSelf.modItem.name completion:^{
                    [weakSelf installDownloadedLocalFile:extractedDirOrFileURL version:version];
                }];
            }];
        }];
    }];
}

- (void)downloadDirectlyFromURL:(NSURL *)url file:(LCMHNexusModFile *)file {
    NSString *fname = file.uri.length ? file.uri : [NSString stringWithFormat:@"%@.zip", LCMHSanitizeIdentifier(file.name)];
    LCMHDownloadRequest *req = [LCMHDownloadRequest new];
    req.url = url;
    req.suggestedFileName = fname;
    req.referer = self.modItem.profileUrl;
    req.maxConnections = MAX((NSUInteger)1, [LCMHModManager sharedManager].downloaderMaxConnections);

    LCMHDownloadSheetVC *sheet = [[LCMHDownloadSheetVC alloc] initWithDownloadRequest:req modTitle:self.modItem.name];
    __weak typeof(self) weakSelf = self;
    sheet.onDownloadFinished = ^(NSURL *localFileURL, NSString *resolvedName) {
        [weakSelf showProgressAlertTitle:@"下载完成，正在自动解压安装…" message:resolvedName completion:^{
            [weakSelf installDownloadedLocalFile:localFileURL version:file.version];
        }];
    };
    sheet.onRequestWebFallback = ^(NSURL *fallbackURL) {
        [weakSelf presentWebDownloaderForURL:fallbackURL expectedFileName:fname fileVersion:file.version];
    };
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)presentWebDownloaderForURL:(NSURL *)url
                  expectedFileName:(nullable NSString *)expectedName
                       fileVersion:(nullable NSString *)version {
    LCMHNexusWebDownloadVC *webVC = [[LCMHNexusWebDownloadVC alloc] initWithInitialURL:url
                                                                              modTitle:self.modItem.name
                                                                      expectedFileName:expectedName];
    __weak typeof(self) weakSelf = self;
    webVC.onDownloadCompleted = ^(NSURL *localFileURL, NSString *suggestedFileName) {
        [weakSelf showProgressAlertTitle:@"下载完成，正在自动解压安装…" message:suggestedFileName completion:^{
            [weakSelf installDownloadedLocalFile:localFileURL version:version];
        }];
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:webVC];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)installDownloadedLocalFile:(NSURL *)localFileURL version:(nullable NSString *)version {
    __weak typeof(self) weakSelf = self;
    [[LCMHModManager sharedManager] importModFromURL:localFileURL
                                            intoGame:self.targetGame
                                         displayName:self.modItem.name
                                              author:self.modItem.author
                                             version:version
                                         nexusDomain:self.modItem.gameDomain
                                          nexusModId:self.modItem.modId
                                     previewImageUrl:self.modItem.pictureUrl
                                            progress:^(NSString *statusText) {
        weakSelf.progressAlert.message = statusText;
    } completion:^(LCMHModRecord *record, NSError *error) {
        [NSFileManager.defaultManager removeItemAtURL:localFileURL error:nil];
        [weakSelf dismissProgressAlertWithCompletion:^{
            if (!record || error) {
                [weakSelf showAlertTitle:@"安装未完成" message:error.localizedDescription ?: @"未能识别压缩包内的 Mod 文件。"];
                return;
            }
            NSMutableString *msg = [NSMutableString stringWithFormat:@"已安装到「%@」\n%@", weakSelf.targetGame.displayName, record.summary];
            if (record.warnings.count > 0) {
                [msg appendString:@"\n\n注意事项：\n"];
                [msg appendString:[record.warnings componentsJoinedByString:@"\n"]];
            }
            UIAlertController *done = [UIAlertController alertControllerWithTitle:@"安装成功"
                                                                          message:msg
                                                                   preferredStyle:UIAlertControllerStyleAlert];
            [done addAction:[UIAlertAction actionWithTitle:@"好的" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
                if (weakSelf.onModInstalled) weakSelf.onModInstalled(record.name);
            }]];
            [weakSelf presentViewController:done animated:YES completion:nil];
        }];
    }];
}

- (void)showProgressAlertTitle:(NSString *)title message:(NSString *)message {
    [self showProgressAlertTitle:title message:message completion:nil];
}

- (void)showProgressAlertTitle:(NSString *)title message:(NSString *)message completion:(nullable void (^)(void))completion {
    if (self.progressAlert) {
        self.progressAlert.title = title;
        self.progressAlert.message = message;
        if (completion) completion();
        return;
    }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    self.progressAlert = ac;
    [self presentViewController:ac animated:YES completion:completion];
}

- (void)dismissProgressAlertWithCompletion:(void (^)(void))completion {
    if (!self.progressAlert) { if (completion) completion(); return; }
    UIAlertController *ac = self.progressAlert;
    self.progressAlert = nil;
    [ac dismissViewControllerAnimated:YES completion:completion];
}

- (void)showAlertTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark - Requirements & Description Helpers

- (NSArray<NSNumber *> *)activeSections {
    NSMutableArray<NSNumber *> *secs = [NSMutableArray array];
    if (self.modItem.requirements.count > 0 || self.modItem.descriptionRequirementHints.count > 0) {
        [secs addObject:@(LCMHDetailSectionRequirements)];
    }
    [secs addObject:@(LCMHDetailSectionDescription)];
    [secs addObject:@(LCMHDetailSectionFiles)];
    return secs;
}

- (LCMHDetailSectionType)sectionTypeForIndex:(NSInteger)section {
    NSArray<NSNumber *> *secs = [self activeSections];
    if (section < 0 || section >= (NSInteger)secs.count) return LCMHDetailSectionFiles;
    return (LCMHDetailSectionType)secs[(NSUInteger)section].integerValue;
}

- (NSString *)displayDescriptionText {
    if (self.modItem.fullDescription.length > 0) return self.modItem.fullDescription;
    if (self.modItem.summary.length > 0) return [LCMHNexusClient formatModDescription:self.modItem.summary];
    return @"";
}

- (nullable NSString *)installedStatusForRequirement:(LCMHNexusRequirementItem *)req {
    if (!req) return nil;
    NSString *dom = (self.modItem.gameDomain ?: self.targetGame.defaultNexusDomain ?: @"").lowercaseString;
    if (([dom isEqualToString:@"stardewvalley"] || self.modItem.gameId == 1303) &&
        [req.modName.lowercaseString containsString:@"smapi"]) {
        return @"已内置 SMAPI 4.5.2（无需重复安装）";
    }
    NSString *reqLow = req.modName.lowercaseString;
    NSString *reqCompact = [reqLow stringByReplacingOccurrencesOfString:@" " withString:@""];
    for (LCMHModRecord *rec in self.installedModsCache) {
        if (req.modId > 0 && rec.nexusModId == req.modId) {
            return [NSString stringWithFormat:@"本机已安装「%@」", rec.name];
        }
        NSString *recLow = (rec.name ?: @"").lowercaseString;
        if (reqLow.length >= 4 && ([recLow containsString:reqLow] || (recLow.length >= 4 && [reqLow containsString:recLow]))) {
            return [NSString stringWithFormat:@"本机已检测到「%@」", rec.name];
        }
        for (NSString *uid in rec.smapiUniqueIds) {
            if (reqCompact.length >= 4 && [uid.lowercaseString containsString:reqCompact]) {
                return [NSString stringWithFormat:@"本机已检测到「%@」", rec.name];
            }
        }
    }
    return nil;
}

- (void)openFullDescriptionReader {
    NSString *body = [self displayDescriptionText];
    if (body.length == 0) return;
    LCMHModDescriptionReaderVC *reader = [LCMHModDescriptionReaderVC new];
    reader.modTitleText = self.modItem.name;
    reader.bodyText = body;
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:reader];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)openRequirementItem:(LCMHNexusRequirementItem *)req {
    if (!req) return;
    if (!req.externalRequirement && req.modId > 0) {
        NSString *dom = req.gameDomain.length > 0 ? req.gameDomain : self.modItem.gameDomain;
        NSInteger gid = req.gameId > 0 ? req.gameId : self.modItem.gameId;
        LCMHModAdapterType ad = [[LCMHModManager sharedManager] effectiveAdapterForGame:self.targetGame];
        [self showProgressAlertTitle:@"正在读取前置 Mod 详情…" message:req.modName];
        __weak typeof(self) weakSelf = self;
        [[LCMHNexusClient sharedClient] fetchModDetailsForDomain:dom
                                                          gameId:gid
                                                           modId:req.modId
                                                   targetAdapter:ad
                                                      completion:^(LCMHNexusModItem *targetMod, NSError *error) {
            if (!weakSelf) return;
            [weakSelf dismissProgressAlertWithCompletion:^{
                if (!targetMod) {
                    if (req.url.length > 0) {
                        NSURL *u = [NSURL URLWithString:req.url];
                        if (u) {
                            [weakSelf presentWebDownloaderForURL:u expectedFileName:nil fileVersion:nil];
                            return;
                        }
                    }
                    [weakSelf showAlertTitle:@"无法加载前置 Mod" message:error.localizedDescription ?: @"请尝试点击右上角网页打开查看。"];
                    return;
                }
                LCMHNexusModDetailVC *vc = [[LCMHNexusModDetailVC alloc] initWithModItem:targetMod targetGame:weakSelf.targetGame];
                vc.onModInstalled = weakSelf.onModInstalled;
                if (weakSelf.navigationController) {
                    [weakSelf.navigationController pushViewController:vc animated:YES];
                } else {
                    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
                    [weakSelf presentViewController:nav animated:YES completion:nil];
                }
            }];
        }];
        return;
    }
    if (req.url.length > 0) {
        NSURL *u = [NSURL URLWithString:req.url];
        if (u) [self presentWebDownloaderForURL:u expectedFileName:nil fileVersion:nil];
    }
}

#pragma mark - UITableView

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return (NSInteger)[self activeSections].count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch ([self sectionTypeForIndex:section]) {
        case LCMHDetailSectionRequirements:
            return [NSString stringWithFormat:@"前置依赖与简介提及 (%lu)", (unsigned long)self.modItem.requirements.count];
        case LCMHDetailSectionDescription:
            return @"Mod 完整简介（可展开 / 全屏长按翻译）";
        case LCMHDetailSectionFiles:
        default:
            return [NSString stringWithFormat:@"可下载文件 (%lu)", (unsigned long)self.files.count];
    }
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch ([self sectionTypeForIndex:section]) {
        case LCMHDetailSectionRequirements: {
            NSInteger count = (NSInteger)self.modItem.requirements.count;
            if (self.modItem.descriptionRequirementHints.count > 0) count += 1;
            return MAX(1, count);
        }
        case LCMHDetailSectionDescription: {
            NSString *desc = [self displayDescriptionText];
            if (self.loadingDetails && desc.length == 0) return 1;
            if (desc.length == 0) return 1;
            return (desc.length > 260) ? 3 : 2;
        }
        case LCMHDetailSectionFiles:
        default:
            if (self.loadingFiles || self.loadError || self.files.count == 0) return 1;
            return (NSInteger)self.files.count;
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    LCMHDetailSectionType secType = [self sectionTypeForIndex:indexPath.section];

    if (secType == LCMHDetailSectionRequirements) {
        NSInteger reqCount = (NSInteger)self.modItem.requirements.count;
        if (indexPath.row < reqCount) {
            static NSString *reqRid = @"LCMHReqCellV1";
            UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reqRid];
            if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:reqRid];
            LCMHNexusRequirementItem *req = self.modItem.requirements[(NSUInteger)indexPath.row];
            NSString *installedMsg = [self installedStatusForRequirement:req];

            cell.textLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
            cell.textLabel.numberOfLines = 2;
            NSString *prefix = req.fromDescription ? @"[简介提及] " : (req.externalRequirement ? @"[站外前置] " : @"");
            cell.textLabel.text = [NSString stringWithFormat:@"%@%@", prefix, req.modName];

            NSMutableArray<NSString *> *parts = [NSMutableArray array];
            if (installedMsg.length > 0) [parts addObject:installedMsg];
            else if (req.fromDescription) [parts addObject:@"点击查看该关联 / 前置 Mod 详情"];
            else if (req.externalRequirement) [parts addObject:@"站外依赖 · 点击打开链接"];
            else [parts addObject:@"建议先安装此前置 · 点击直达"];
            if (req.notes.length > 0 && !req.fromDescription) {
                [parts addObject:[NSString stringWithFormat:@"作者说明：%@", req.notes]];
            }
            cell.detailTextLabel.font = [UIFont systemFontOfSize:12];
            cell.detailTextLabel.numberOfLines = 3;
            cell.detailTextLabel.textColor = installedMsg.length > 0 ? UIColor.systemGreenColor : UIColor.secondaryLabelColor;
            cell.detailTextLabel.text = [parts componentsJoinedByString:@"\n"];

            if (installedMsg.length > 0) {
                cell.imageView.image = [UIImage systemImageNamed:@"checkmark.circle.fill"];
                cell.imageView.tintColor = UIColor.systemGreenColor;
            } else if (req.fromDescription || req.externalRequirement) {
                cell.imageView.image = [UIImage systemImageNamed:@"link.circle.fill"];
                cell.imageView.tintColor = UIColor.systemTealColor;
            } else {
                cell.imageView.image = [UIImage systemImageNamed:@"exclamationmark.triangle.fill"];
                cell.imageView.tintColor = UIColor.systemOrangeColor;
            }
            cell.accessoryType = ((req.modId > 0 && !req.externalRequirement) || req.url.length > 0)
                ? UITableViewCellAccessoryDisclosureIndicator
                : UITableViewCellAccessoryNone;
            return cell;
        } else {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
            cell.imageView.image = [UIImage systemImageNamed:@"doc.text.magnifyingglass"];
            cell.imageView.tintColor = UIColor.systemOrangeColor;
            cell.textLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
            cell.textLabel.textColor = UIColor.systemOrangeColor;
            cell.textLabel.text = @"📝 简介中的前置 / 依赖提示";
            cell.detailTextLabel.font = [UIFont systemFontOfSize:12.5];
            cell.detailTextLabel.textColor = UIColor.labelColor;
            cell.detailTextLabel.numberOfLines = 0;
            NSMutableArray<NSString *> *bullets = [NSMutableArray array];
            for (NSString *h in self.modItem.descriptionRequirementHints) {
                [bullets addObject:[NSString stringWithFormat:@"• %@", h]];
            }
            cell.detailTextLabel.text = [bullets componentsJoinedByString:@"\n"];
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            return cell;
        }
    }

    if (secType == LCMHDetailSectionDescription) {
        NSString *desc = [self displayDescriptionText];
        if (self.loadingDetails && desc.length == 0) {
            UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
            c.textLabel.text = @"正在拉取完整简介与前置信息…";
            c.textLabel.textColor = UIColor.secondaryLabelColor;
            c.textLabel.font = [UIFont systemFontOfSize:13.5];
            c.selectionStyle = UITableViewCellSelectionStyleNone;
            return c;
        }
        if (desc.length == 0) {
            UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
            c.textLabel.text = @"（作者未提供详细简介，可点右上角「网页打开」查看）";
            c.textLabel.textColor = UIColor.secondaryLabelColor;
            c.textLabel.font = [UIFont systemFontOfSize:13];
            c.textLabel.numberOfLines = 0;
            c.selectionStyle = UITableViewCellSelectionStyleNone;
            return c;
        }
        if (indexPath.row == 0) {
            UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
            c.textLabel.font = [UIFont systemFontOfSize:13.5];
            c.textLabel.textColor = UIColor.labelColor;
            c.textLabel.numberOfLines = self.descriptionExpanded ? 0 : 10;
            c.textLabel.text = desc;
            c.selectionStyle = UITableViewCellSelectionStyleNone;
            return c;
        }
        if (indexPath.row == 1) {
            UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
            c.imageView.image = [UIImage systemImageNamed:@"book.pages.fill"];
            c.imageView.tintColor = UIColor.systemTealColor;
            c.textLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
            c.textLabel.textColor = UIColor.systemTealColor;
            c.textLabel.text = @"全屏阅读完整简介（可长按系统翻译 / 复制）";
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            return c;
        }
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        c.textLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightMedium];
        c.textLabel.textColor = UIColor.systemBlueColor;
        c.textLabel.textAlignment = NSTextAlignmentCenter;
        c.textLabel.text = self.descriptionExpanded ? @"收起简介 ▲" : @"在此展开全部简介 ▼";
        return c;
    }

    if (self.loadingFiles) {
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        c.textLabel.text = @"正在加载文件列表…";
        c.textLabel.textColor = UIColor.secondaryLabelColor;
        c.selectionStyle = UITableViewCellSelectionStyleNone;
        return c;
    }
    if (self.loadError) {
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        c.textLabel.text = @"加载失败（点击重试）";
        c.detailTextLabel.text = self.loadError;
        c.detailTextLabel.numberOfLines = 0;
        return c;
    }
    if (self.files.count == 0) {
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        c.textLabel.text = @"未返回公开文件条目";
        c.detailTextLabel.text = @"请点击右上角「网页打开」访问下载页，下载会自动接管。";
        c.detailTextLabel.numberOfLines = 0;
        return c;
    }

    static NSString *rid = @"LCMHFileCellV2";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:rid];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:rid];
    LCMHNexusModFile *f = self.files[(NSUInteger)indexPath.row];
    NSString *catTag = [f.category isEqualToString:@"MAIN"] ? @"[主文件] " :
                       [f.category isEqualToString:@"UPDATE"] ? @"[更新] " :
                       [f.category isEqualToString:@"OPTIONAL"] ? @"[可选] " : @"";
    cell.textLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightSemibold];
    cell.textLabel.numberOfLines = 2;
    cell.textLabel.text = [NSString stringWithFormat:@"%@%@", catTag, f.name];

    NSString *ver = f.version.length ? f.version : f.category;
    NSString *sz = f.sizeInBytes > 0 ? LCMHFormatBytes(f.sizeInBytes) : @"大小未知";
    cell.detailTextLabel.numberOfLines = 2;
    cell.detailTextLabel.textColor = (f.fileCompatLevel == LCMHCompatIncompatible) ? UIColor.systemRedColor
                                   : (f.fileCompatLevel == LCMHCompatNeedsCheck) ? UIColor.systemOrangeColor
                                   : UIColor.secondaryLabelColor;
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@ · %@", ver, sz, f.fileCompatNote ?: @""];

    UIImageView *dlIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.down.circle.fill"]];
    dlIcon.tintColor = (f.fileCompatLevel == LCMHCompatIncompatible) ? UIColor.systemRedColor : UIColor.systemTealColor;
    cell.accessoryView = dlIcon;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    LCMHDetailSectionType secType = [self sectionTypeForIndex:indexPath.section];

    if (secType == LCMHDetailSectionRequirements) {
        NSInteger reqCount = (NSInteger)self.modItem.requirements.count;
        if (indexPath.row < reqCount) {
            [self openRequirementItem:self.modItem.requirements[(NSUInteger)indexPath.row]];
        } else {
            [self openFullDescriptionReader];
        }
        return;
    }

    if (secType == LCMHDetailSectionDescription) {
        NSString *desc = [self displayDescriptionText];
        if (desc.length == 0) return;
        if (indexPath.row == 1) {
            [self openFullDescriptionReader];
        } else if (indexPath.row == 2) {
            self.descriptionExpanded = !self.descriptionExpanded;
            [tableView reloadSections:[NSIndexSet indexSetWithIndex:(NSUInteger)indexPath.section] withRowAnimation:UITableViewRowAnimationAutomatic];
        }
        return;
    }

    if (self.loadError) { [self loadModFiles]; return; }
    if (self.loadingFiles || indexPath.row >= (NSInteger)self.files.count) return;
    [self confirmAndDownloadFile:self.files[(NSUInteger)indexPath.row]];
}

@end

#pragma mark - LCMHNexusGameSearchVC (Supports NexusMods & GameBanana)

@interface LCMHNexusGameSearchVC () <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate>
@property (nonatomic, assign) LCMHWorkshopSource source;
@property (nonatomic, copy, nullable) NSString *initialQuery;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray<LCMHNexusGameItem *> *results;
@property (nonatomic, assign) BOOL searching;
@end

@implementation LCMHNexusGameSearchVC

- (instancetype)initWithSource:(LCMHWorkshopSource)source initialQuery:(nullable NSString *)initialQuery {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _source = source;
        _initialQuery = initialQuery;
        _results = @[];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    if (self.source == LCMHWorkshopSourceGameBanana) self.title = @"绑定香蕉网游戏（全站搜）";
    else if (self.source == LCMHWorkshopSourceThunderstore) self.title = @"绑定 Thunderstore 专区";
    else if (self.source == LCMHWorkshopSourceSteamWorkshop) self.title = @"绑定 Steam 创意工坊游戏";
    else self.title = @"绑定 N 网游戏（全站搜）";

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"取消"
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(cancelTapped)];

    self.searchBar = [UISearchBar new];
    self.searchBar.translatesAutoresizingMaskIntoConstraints = NO;
    self.searchBar.placeholder = (self.source == LCMHWorkshopSourceSteamWorkshop)
        ? @"搜中文/英文游戏名或直接输 Steam AppID（如 294100）…"
        : @"输入英文游戏名，如 Monster Hunter / Hollow / RimWorld…";
    self.searchBar.delegate = self;
    self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.searchBar.text = self.initialQuery;
    [self.view addSubview:self.searchBar];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.view addSubview:self.tableView];

    [NSLayoutConstraint activateConstraints:@[
        [self.searchBar.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.searchBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:8],
        [self.searchBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-8],

        [self.tableView.topAnchor constraintEqualToAnchor:self.searchBar.bottomAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    if (self.initialQuery.length > 0) [self performSearch:self.initialQuery];
    else [self populateRecommendedGames];
}

- (void)populateRecommendedGames {
    NSMutableArray<LCMHNexusGameItem *> *arr = [NSMutableArray array];
    if (self.source == LCMHWorkshopSourceSteamWorkshop) {
        NSArray<NSDictionary *> *swPresets = @[
            @{@"id": @294100,  @"n": @"边缘世界 RimWorld（海量工坊 Mod）"},
            @{@"id": @2868840, @"n": @"杀戮尖塔 2 Slay the Spire 2"},
            @{@"id": @262060,  @"n": @"暗黑地牢 Darkest Dungeon"},
            @{@"id": @239140,  @"n": @"消逝的光芒 Dying Light"},
            @{@"id": @646570,  @"n": @"杀戮尖塔 Slay the Spire"},
            @{@"id": @292030,  @"n": @"巫师 3 The Witcher 3 (REDkit)"},
            @{@"id": @105600,  @"n": @"泰拉瑞亚 Terraria"},
            @{@"id": @322330,  @"n": @"饥荒联机版 Don't Starve Together"},
            @{@"id": @108600,  @"n": @"僵尸毁灭工程 Project Zomboid"},
            @{@"id": @457140,  @"n": @"缺氧 Oxygen Not Included"},
            @{@"id": @289070,  @"n": @"文明 6 Civilization VI"},
            @{@"id": @281990,  @"n": @"群星 Stellaris"},
        ];
        for (NSDictionary *p in swPresets) {
            LCMHNexusGameItem *g = [LCMHNexusGameItem new];
            g.source = LCMHWorkshopSourceSteamWorkshop;
            g.gameId = [p[@"id"] integerValue];
            g.domainName = [NSString stringWithFormat:@"%ld", (long)g.gameId];
            g.name = p[@"n"];
            [arr addObject:g];
        }
    } else if (self.source == LCMHWorkshopSourceThunderstore) {
        NSArray<NSDictionary *> *tsPresets = @[
            @{@"d": @"riskofrain2",       @"n": @"Risk of Rain 2",        @"m": @8200},
            @{@"d": @"valheim",           @"n": @"Valheim",               @"m": @15000},
            @{@"d": @"lethal-company",    @"n": @"Lethal Company",        @"m": @11000},
            @{@"d": @"cult-of-the-lamb",  @"n": @"Cult of the Lamb",      @"m": @120},
            @{@"d": @"subnautica",        @"n": @"Subnautica",            @"m": @600},
            @{@"d": @"balatro",           @"n": @"Balatro",               @"m": @400},
            @{@"d": @"hades-ii",          @"n": @"Hades II",              @"m": @150},
            @{@"d": @"bonelab",           @"n": @"BONELAB",               @"m": @4500},
            @{@"d": @"talespire",         @"n": @"TaleSpire",             @"m": @490},
            @{@"d": @"enter-the-gungeon", @"n": @"Enter the Gungeon",     @"m": @350},
        ];
        for (NSDictionary *p in tsPresets) {
            LCMHNexusGameItem *g = [LCMHNexusGameItem new];
            g.source = LCMHWorkshopSourceThunderstore;
            g.domainName = p[@"d"];
            g.name = p[@"n"];
            g.modCount = [p[@"m"] integerValue];
            [arr addObject:g];
        }
    } else if (self.source == LCMHWorkshopSourceGameBanana) {
        NSArray<NSDictionary *> *gbPresets = @[
            @{@"id": @17088, @"n": @"Monster Hunter Generations Ultimate (MHGU)"},
            @{@"id": @8898,  @"n": @"Monster Hunter Rise (Switch/PC)"},
            @{@"id": @19506, @"n": @"Monster Hunter Double Cross (MHXX)"},
            @{@"id": @6624,  @"n": @"Dark Souls: Remastered"},
            @{@"id": @6136,  @"n": @"Hollow Knight"},
            @{@"id": @6246,  @"n": @"Dragon Ball FighterZ"},
            @{@"id": @16951, @"n": @"Persona 5 Royal"},
            @{@"id": @7526,  @"n": @"Slay the Spire"},
            @{@"id": @6129,  @"n": @"Stardew Valley"},
            @{@"id": @7617,  @"n": @"The Legend of Zelda: Breath of the Wild"},
        ];
        for (NSDictionary *p in gbPresets) {
            LCMHNexusGameItem *g = [LCMHNexusGameItem new];
            g.source = LCMHWorkshopSourceGameBanana;
            g.gameId = [p[@"id"] integerValue];
            g.domainName = [NSString stringWithFormat:@"%ld", (long)g.gameId];
            g.name = p[@"n"];
            [arr addObject:g];
        }
    } else {
        NSArray<NSDictionary *> *presets = @[
            @{@"id": @4095, @"d": @"monsterhunterrise",   @"n": @"Monster Hunter Rise",       @"m": @3400},
            @{@"id": @0,    @"d": @"pragmata",            @"n": @"PRAGMATA",                  @"m": @100},
            @{@"id": @2531, @"d": @"monsterhunterworld",  @"n": @"Monster Hunter: World",     @"m": @6700},
            @{@"id": @6993, @"d": @"monsterhunterwilds",  @"n": @"Monster Hunter Wilds",      @"m": @4100},
            @{@"id": @2432, @"d": @"darksoulsremastered", @"n": @"Dark Souls Remastered",     @"m": @900},
            @{@"id": @793,  @"d": @"dyinglight",          @"n": @"Dying Light",               @"m": @600},
            @{@"id": @804,  @"d": @"darkestdungeon",      @"n": @"Darkest Dungeon",           @"m": @1500},
            @{@"id": @424,  @"d": @"rimworld",            @"n": @"Rimworld",                  @"m": @900},
            @{@"id": @8916, @"d": @"slaythespire2",       @"n": @"Slay The Spire II",         @"m": @100},
            @{@"id": @2342, @"d": @"slaythespire",        @"n": @"Slay the Spire",            @"m": @200},
            @{@"id": @1950, @"d": @"nierautomata",        @"n": @"NieR: Automata",            @"m": @650},
            @{@"id": @5113, @"d": @"hogwartslegacy",      @"n": @"Hogwarts Legacy",           @"m": @2100},
            @{@"id": @1303, @"d": @"stardewvalley",       @"n": @"Stardew Valley",            @"m": @22000},
            @{@"id": @1704, @"d": @"skyrimspecialedition",@"n": @"Skyrim Special Edition",    @"m": @95000},
            @{@"id": @3333, @"d": @"cyberpunk2077",       @"n": @"Cyberpunk 2077",            @"m": @15000},
        ];
        for (NSDictionary *p in presets) {
            LCMHNexusGameItem *g = [LCMHNexusGameItem new];
            g.source = LCMHWorkshopSourceNexus;
            g.gameId = [p[@"id"] integerValue];
            g.domainName = p[@"d"];
            g.name = p[@"n"];
            g.modCount = [p[@"m"] integerValue];
            [arr addObject:g];
        }
    }
    self.results = arr;
    [self.tableView reloadData];
}

- (void)performSearch:(NSString *)keyword {
    if (keyword.length == 0) { [self populateRecommendedGames]; return; }
    self.searching = YES;
    [self.tableView reloadData];
    __weak typeof(self) weakSelf = self;
    if (self.source == LCMHWorkshopSourceSteamWorkshop) {
        [[LCMHSteamWorkshopClient sharedClient] searchSteamGamesWithKeyword:keyword completion:^(NSArray<LCMHNexusGameItem *> *games, NSError *error) {
            weakSelf.searching = NO;
            if (games) weakSelf.results = games;
            [weakSelf.tableView reloadData];
        }];
    } else if (self.source == LCMHWorkshopSourceThunderstore) {
        [[LCMHNexusClient sharedClient] searchThunderstoreCommunitiesWithKeyword:keyword completion:^(NSArray<LCMHNexusGameItem *> *games, NSError *error) {
            weakSelf.searching = NO;
            if (games) weakSelf.results = games;
            [weakSelf.tableView reloadData];
        }];
    } else if (self.source == LCMHWorkshopSourceGameBanana) {
        [[LCMHNexusClient sharedClient] searchGameBananaGamesWithKeyword:keyword completion:^(NSArray<LCMHNexusGameItem *> *games, NSError *error) {
            weakSelf.searching = NO;
            if (games) weakSelf.results = games;
            [weakSelf.tableView reloadData];
        }];
    } else {
        [[LCMHNexusClient sharedClient] searchGamesWithKeyword:keyword completion:^(NSArray<LCMHNexusGameItem *> *games, NSError *error) {
            weakSelf.searching = NO;
            if (games) weakSelf.results = games;
            [weakSelf.tableView reloadData];
        }];
    }
}

- (void)cancelTapped { [self dismissViewControllerAnimated:YES completion:nil]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar { [searchBar resignFirstResponder]; [self performSearch:searchBar.text ?: @""]; }
- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText { if (searchText.length == 0) [self populateRecommendedGames]; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (self.searching) return 1;
    return MAX(1, (NSInteger)self.results.count);
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return self.searchBar.text.length > 0 ? @"全站搜索结果" : @"热门游戏快捷绑定（顶部搜索可查全站游戏）";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.searching) {
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        c.textLabel.text = @"正在全站检索游戏库…";
        c.textLabel.textColor = UIColor.secondaryLabelColor;
        return c;
    }
    if (self.results.count == 0) {
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        c.textLabel.text = @"未找到匹配游戏，请尝试英文游戏名";
        c.textLabel.textColor = UIColor.secondaryLabelColor;
        return c;
    }
    static NSString *rid = @"LCMHGameSearchCellV2";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:rid];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:rid];
    LCMHNexusGameItem *g = self.results[(NSUInteger)indexPath.row];
    cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    cell.textLabel.text = g.name;
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    if (g.source == LCMHWorkshopSourceSteamWorkshop) {
        cell.detailTextLabel.text = [NSString stringWithFormat:@"Steam AppID: %ld（下载需对应正版 Steam 账号）", (long)g.gameId];
    } else if (g.source == LCMHWorkshopSourceGameBanana) {
        cell.detailTextLabel.text = [NSString stringWithFormat:@"GameBanana ID: %ld（免登录多线程直链）", (long)g.gameId];
    } else if (g.source == LCMHWorkshopSourceThunderstore) {
        cell.detailTextLabel.text = [NSString stringWithFormat:@"Thunderstore: %@ · 约 %ld 个 Mod（免登录直链）", g.domainName, (long)g.modCount];
    } else {
        cell.detailTextLabel.text = [NSString stringWithFormat:@"域名：%@ · 约 %ld 个 Mod", g.domainName, (long)g.modCount];
    }
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.searching || indexPath.row >= (NSInteger)self.results.count) return;
    LCMHNexusGameItem *item = self.results[(NSUInteger)indexPath.row];
    void (^cb)(LCMHNexusGameItem *) = self.onGameSelected;
    [self dismissViewControllerAnimated:YES completion:^{ if (cb) cb(item); }];
}

@end

#pragma mark - LCMHEventQuestVC (MHGU & MHRise 16.0.2 Offline Event Quest Unlocker)

@interface LCMHEventQuestVC () <UITableViewDataSource, UITableViewDelegate, UIDocumentPickerDelegate>
@property (nonatomic, strong) LCMHGameEntry *game;
@property (nonatomic, assign) LCMHModAdapterType adapter;
@property (nonatomic, strong, nullable) LCMHMHGUEventStatus *mhguStatus;
@property (nonatomic, strong, nullable) LCMHMHRiseSaveStatus *mhriseStatus;
@property (nonatomic, assign) BOOL pendingPreserveHunterProgress;
@property (nonatomic, strong) UITableView *tableView;
@end

@implementation LCMHEventQuestVC

- (instancetype)initWithGame:(LCMHGameEntry *)game {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _game = game;
        _adapter = [[LCMHModManager sharedManager] effectiveAdapterForGame:game];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.title = (self.adapter == LCMHModAdapterMHGU) ? @"MHGU 离线全活动任务" : @"崛起 16.0.2 离线全活动任务";

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"完成"
                                                                             style:UIBarButtonItemStyleDone
                                                                            target:self
                                                                            action:@selector(closeTapped)];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    [self.view addSubview:self.tableView];
    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
    [self refreshStatus];
}

- (void)closeTapped { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)refreshStatus {
    if (self.adapter == LCMHModAdapterMHGU) {
        self.mhguStatus = [LCMHEventQuestUnlocker inspectMHGUStatusForGame:self.game];
    } else {
        self.mhriseStatus = [LCMHEventQuestUnlocker inspectMHRiseStatusForGame:self.game];
    }
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"当前存档活动任务状态";
    if (section == 1) return @"离线解锁操作（自动备份，绝不丢档）";
    return @"在线获取满活动供体存档 / 解锁包";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) {
        return (self.adapter == LCMHModAdapterMHGU)
            ? @"原理：MHGU 全部 160 个活动任务、40 个挑战任务、配信艾露猫与道具包都保存在 system 存档的 DLC 区域（0xB2A5 与 0xC000 段）。无损注入仅替换这两段，绝对不触碰你的 3 个猎人角色进度，断网即可在集会所全部游玩！"
            : @"原理：崛起 16.0.2 游戏本体 RomFS 已含全部活动任务，通过纯 C 解析 Switch DSSS v2 存档，只将供体的活动任务与配信特典数据段（0x1F613294 / 0xA81238C6）无损移植进你的猎人槽位，完全保留你的装备/HR/MR/箱子进度，绕过任天堂服务器离线直玩！";
    }
    return nil;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 1;
    if (section == 1) return (self.adapter == LCMHModAdapterMHGU) ? 2 : 3;
    return 2;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    c.textLabel.numberOfLines = 0;
    c.detailTextLabel.numberOfLines = 0;

    if (indexPath.section == 0) {
        c.selectionStyle = UITableViewCellSelectionStyleNone;
        c.textLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightSemibold];
        if (self.adapter == LCMHModAdapterMHGU) {
            c.textLabel.text = self.mhguStatus.statusDescription ?: @"检查中…";
            c.detailTextLabel.text = self.mhguStatus.activeSystemSaveURL ? self.mhguStatus.activeSystemSaveURL.lastPathComponent : @"尚未生成 system 存档";
        } else {
            c.textLabel.text = self.mhriseStatus.statusDescription ?: @"检查中…";
            c.detailTextLabel.text = self.mhriseStatus.saveDirectoryURL ? @"路径：Documents/save/（Switch DSSS v2）" : @"未找到存档目录";
        }
        return c;
    }

    if (indexPath.section == 1) {
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        if (self.adapter == LCMHModAdapterMHGU) {
            if (indexPath.row == 0) {
                c.textLabel.text = @"🎁 导入 MHGU 满活动供体存档（保留我的猎人进度）";
                c.textLabel.textColor = UIColor.systemTealColor;
                c.detailTextLabel.text = @"支持裸 system 文件或 .zip / .rar / .7z，自动备份并同步写入 bonus/system";
            } else {
                c.textLabel.text = @"↩️ 一键恢复 MHGU 原存档备份";
                c.textLabel.textColor = self.mhguStatus.hasBackup ? UIColor.systemOrangeColor : UIColor.tertiaryLabelColor;
                c.detailTextLabel.text = self.mhguStatus.hasBackup ? @"发现 system.lcmodhub.bak，随时可无损回退" : @"暂无备份（首次注入时自动创建）";
            }
        } else {
            if (indexPath.row == 0) {
                c.textLabel.text = @"🎁 无损移植 16.0.2 满活动任务（保留我的猎人进度）";
                c.textLabel.textColor = UIColor.systemTealColor;
                c.detailTextLabel.text = @"选择 Switch 16.0.2 满活动存档 (.zip/.rar/.7z/.bin)，只合并活动任务与特典段";
            } else if (indexPath.row == 1) {
                c.textLabel.text = @"📂 导入完整 Switch 16.0.2 满活动存档（自动备份原档）";
                c.detailTextLabel.text = @"适合新开档或想直接体验全解锁存档，原存档自动备份到 save_lcmodhub_backup";
            } else {
                c.textLabel.text = @"↩️ 一键恢复崛起原存档备份";
                c.textLabel.textColor = self.mhriseStatus.hasBackup ? UIColor.systemOrangeColor : UIColor.tertiaryLabelColor;
                c.detailTextLabel.text = self.mhriseStatus.hasBackup ? @"发现 save_lcmodhub_backup，随时可回退" : @"暂无备份（首次修改时自动创建）";
            }
        }
        return c;
    }

    c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    if (indexPath.row == 0) {
        c.textLabel.text = (self.adapter == LCMHModAdapterMHGU)
            ? @"🌐 内置浏览器搜 MHGU 满配信 system 供体存档"
            : @"🌐 内置浏览器搜 崛起 Switch 16.0.2 满活动存档";
        c.detailTextLabel.text = @"网页里点下载 .zip/.rar/.7z 会自动拦截接管并直接触发无损活动任务注入！";
    } else {
        c.textLabel.text = @"📁 在系统「文件」中打开当前游戏存档目录";
        c.detailTextLabel.text = @"便于手动导出备份或检查存档文件";
    }
    return c;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 1) {
        if (self.adapter == LCMHModAdapterMHGU) {
            if (indexPath.row == 0) {
                self.pendingPreserveHunterProgress = YES;
                [self pickDonorFile];
            } else if (self.mhguStatus.hasBackup) {
                NSError *err = nil;
                BOOL ok = [LCMHEventQuestUnlocker restoreMHGUBackupForGame:self.game error:&err];
                [self refreshStatus];
                [self showAlertTitle:ok ? @"已恢复原存档" : @"恢复失败" message:ok ? @"MHGU 原 system 存档已无损还原。" : (err.localizedDescription ?: @"")];
            }
        } else {
            if (indexPath.row == 0) {
                self.pendingPreserveHunterProgress = YES;
                [self pickDonorFile];
            } else if (indexPath.row == 1) {
                self.pendingPreserveHunterProgress = NO;
                [self pickDonorFile];
            } else if (self.mhriseStatus.hasBackup) {
                NSError *err = nil;
                BOOL ok = [LCMHEventQuestUnlocker restoreMHRiseBackupForGame:self.game error:&err];
                [self refreshStatus];
                [self showAlertTitle:ok ? @"已恢复原存档" : @"恢复失败" message:ok ? @"崛起原 Documents/save 已无损还原。" : (err.localizedDescription ?: @"")];
            }
        }
        return;
    }

    if (indexPath.section == 2) {
        if (indexPath.row == 0) {
            self.pendingPreserveHunterProgress = YES;
            NSString *searchURL = (self.adapter == LCMHModAdapterMHGU)
                ? @"https://github.com/search?q=MHGU+bonus+system+DLC+save&type=repositories"
                : @"https://github.com/search?q=Monster+Hunter+Rise+Switch+16.0.2+save+event+quests&type=repositories";
            LCMHNexusWebDownloadVC *web = [[LCMHNexusWebDownloadVC alloc] initWithInitialURL:[NSURL URLWithString:searchURL]
                                                                                   modTitle:@"下载活动任务供体存档"
                                                                           expectedFileName:@"donor_save.zip"];
            __weak typeof(self) weakSelf = self;
            web.onDownloadCompleted = ^(NSURL *localFileURL, NSString *suggestedFileName) {
                [weakSelf applyDonorURL:localFileURL cleanupTemp:YES];
            };
            UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:web];
            [self presentViewController:nav animated:YES completion:nil];
        } else {
            NSURL *dir = (self.adapter == LCMHModAdapterMHGU)
                ? (self.mhguStatus.activeSystemSaveURL.URLByDeletingLastPathComponent ?: self.game.documentsURL)
                : (self.mhriseStatus.saveDirectoryURL ?: self.game.documentsURL);
            if (dir) {
                [LCMHHostBridge openFolderInFilesApp:dir isShared:self.game.isShared completion:nil];
            }
        }
    }
}

- (void)pickDonorFile {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeData, UTTypeZIP, UTTypeItem, UTTypeFolder]];
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *u = urls.firstObject;
    if (u) [self applyDonorURL:u cleanupTemp:NO];
}

- (void)applyDonorURL:(NSURL *)url cleanupTemp:(BOOL)cleanupTemp {
    UIAlertController *busy = [UIAlertController alertControllerWithTitle:@"正在处理离线活动任务…" message:url.lastPathComponent preferredStyle:UIAlertControllerStyleAlert];
    [self presentViewController:busy animated:YES completion:nil];

    BOOL preserve = self.pendingPreserveHunterProgress;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *summary = nil;
        NSError *err = nil;
        BOOL ok = NO;
        if (self.adapter == LCMHModAdapterMHGU) {
            ok = [LCMHEventQuestUnlocker applyMHGUDonorFromURL:url toGame:self.game summaryOut:&summary error:&err];
        } else {
            ok = [LCMHEventQuestUnlocker applyMHRiseDonorFromURL:url toGame:self.game preserveHunterProgress:preserve summaryOut:&summary error:&err];
        }
        if (cleanupTemp) [NSFileManager.defaultManager removeItemAtURL:url error:nil];

        dispatch_async(dispatch_get_main_queue(), ^{
            [busy dismissViewControllerAnimated:YES completion:^{
                [self refreshStatus];
                [self showAlertTitle:ok ? @"🎉 离线活动任务解锁成功" : @"处理未完成"
                             message:ok ? (summary ?: @"完成") : (err.localizedDescription ?: @"请检查所选存档文件")];
            }];
        });
    });
}

- (void)showAlertTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end
