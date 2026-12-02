#import "LCMHNexusModDetailVC.h"
#import "LCMHCommon.h"
#import "LCMHModManager.h"
#import "LCMHNexusWebDownloadVC.h"

#pragma mark - LCMHNexusModDetailVC

@interface LCMHNexusModDetailVC () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) LCMHNexusModItem *modItem;
@property (nonatomic, strong) LCMHGameEntry *targetGame;
@property (nonatomic, strong) NSArray<LCMHNexusModFile *> *files;
@property (nonatomic, assign) BOOL loadingFiles;
@property (nonatomic, copy, nullable) NSString *loadError;

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIImageView *bannerImageView;
@property (nonatomic, strong, nullable) UIAlertController *progressAlert;
@property (nonatomic, strong, nullable) NSURLSessionDownloadTask *activeDownloadTask;
@end

@implementation LCMHNexusModDetailVC

- (instancetype)initWithModItem:(LCMHNexusModItem *)modItem targetGame:(LCMHGameEntry *)targetGame {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _modItem = modItem;
        _targetGame = targetGame;
        _files = @[];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.title = @"Mod 详情";

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭"
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(closeTapped)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"网页打开"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(openWebPageTapped)];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 76;
    [self.view addSubview:self.tableView];

    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    [self buildHeaderView];
    [self loadModFiles];
}

- (void)buildHeaderView {
    CGFloat w = self.view.bounds.size.width > 0 ? self.view.bounds.size.width : 375.0;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 300)];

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
    metaLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    metaLabel.textColor = UIColor.secondaryLabelColor;
    metaLabel.text = [NSString stringWithFormat:@"作者：%@  ·  推荐 %ld  ·  下载 %ld",
                      self.modItem.author.length ? self.modItem.author : @"未知",
                      (long)self.modItem.endorsements,
                      (long)self.modItem.downloads];
    [header addSubview:metaLabel];

    UILabel *compatBadge = [UILabel new];
    compatBadge.translatesAutoresizingMaskIntoConstraints = NO;
    compatBadge.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    compatBadge.numberOfLines = 0;
    LCMHModAdapterType adapter = [[LCMHModManager sharedManager] effectiveAdapterForGame:self.targetGame];
    if (adapter == LCMHModAdapterMHRise) {
        if (self.modItem.switchCompatHint == LCMHSwitchCompatLikelyPCScript) {
            compatBadge.text = @"⚠️ 检测到 REFramework / Lua / DLL 关键词：Switch(nxnative) 无法运行 PC 脚本，仅模型/贴图/资产类 Mod 可自动转换。";
            compatBadge.textColor = UIColor.systemOrangeColor;
        } else if (self.modItem.switchCompatHint == LCMHSwitchCompatLikelyAssets) {
            compatBadge.text = @"✅ 疑似模型/贴图/外观类资产 Mod：下载松散版（Fluffy / natives/STM）后可自动转 Switch .tex.28 并打包 .pak！";
            compatBadge.textColor = UIColor.systemGreenColor;
        } else {
            compatBadge.text = @"ℹ️ MHRise 提示：请优先选择松散文件（Fluffy / natives/STM）ZIP，本工具会自动完成 PC->Switch 转换。";
            compatBadge.textColor = UIColor.systemTealColor;
        }
    } else {
        compatBadge.text = [NSString stringWithFormat:@"🎯 安装目标：%@ (Documents/%@)",
                            self.targetGame.displayName,
                            [[LCMHModManager sharedManager] effectiveModSubdirForGame:self.targetGame]];
        compatBadge.textColor = UIColor.systemTealColor;
    }
    [header addSubview:compatBadge];

    UILabel *summaryLabel = [UILabel new];
    summaryLabel.translatesAutoresizingMaskIntoConstraints = NO;
    summaryLabel.font = [UIFont systemFontOfSize:13.5];
    summaryLabel.textColor = UIColor.secondaryLabelColor;
    summaryLabel.numberOfLines = 4;
    summaryLabel.text = self.modItem.summary.length > 0 ? self.modItem.summary : @"（作者未提供简介）";
    [header addSubview:summaryLabel];

    [NSLayoutConstraint activateConstraints:@[
        [self.bannerImageView.topAnchor constraintEqualToAnchor:header.topAnchor constant:12],
        [self.bannerImageView.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16],
        [self.bannerImageView.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-16],
        [self.bannerImageView.heightAnchor constraintEqualToConstant:172],

        [titleLabel.topAnchor constraintEqualToAnchor:self.bannerImageView.bottomAnchor constant:12],
        [titleLabel.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16],
        [titleLabel.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-16],

        [metaLabel.topAnchor constraintEqualToAnchor:titleLabel.bottomAnchor constant:4],
        [metaLabel.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16],
        [metaLabel.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-16],

        [compatBadge.topAnchor constraintEqualToAnchor:metaLabel.bottomAnchor constant:8],
        [compatBadge.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16],
        [compatBadge.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-16],

        [summaryLabel.topAnchor constraintEqualToAnchor:compatBadge.bottomAnchor constant:8],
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

- (void)loadModFiles {
    self.loadingFiles = YES;
    self.loadError = nil;
    [self.tableView reloadData];

    __weak typeof(self) weakSelf = self;
    [[LCMHNexusClient sharedClient] fetchFilesForModId:self.modItem.modId
                                                gameId:self.modItem.gameId
                                            completion:^(NSArray<LCMHNexusModFile *> *files, NSError *error) {
        weakSelf.loadingFiles = NO;
        if (error) {
            weakSelf.loadError = error.localizedDescription;
        } else {
            weakSelf.files = files ?: @[];
        }
        [weakSelf.tableView reloadData];
    }];
}

- (void)closeTapped {
    [self.activeDownloadTask cancel];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)openWebPageTapped {
    NSString *urlStr = [NSString stringWithFormat:@"https://www.nexusmods.com/%@/mods/%ld?tab=files",
                        self.modItem.gameDomain, (long)self.modItem.modId];
    NSURL *url = [NSURL URLWithString:urlStr];
    if (!url) return;
    [self presentWebDownloaderForURL:url expectedFileName:nil fileVersion:nil];
}

#pragma mark - Download & Auto-Install Flow

- (void)startDownloadForFile:(LCMHNexusModFile *)file {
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
            if (downloadURL) {
                [weakSelf downloadDirectlyFromURL:downloadURL file:file];
            } else {
                // Gracefully fall back to built-in WebView for Free-tier keys (403)
                [weakSelf dismissProgressAlertWithCompletion:^{
                    if (webURL) {
                        [weakSelf presentWebDownloaderForURL:webURL
                                            expectedFileName:file.uri.length ? file.uri : file.name
                                                 fileVersion:file.version];
                    }
                }];
            }
        }];
    } else if (webURL) {
        [self presentWebDownloaderForURL:webURL
                        expectedFileName:file.uri.length ? file.uri : file.name
                             fileVersion:file.version];
    }
}

- (void)downloadDirectlyFromURL:(NSURL *)url file:(LCMHNexusModFile *)file {
    __weak typeof(self) weakSelf = self;
    NSString *fname = file.uri.length ? file.uri : [NSString stringWithFormat:@"%@.zip", LCMHSanitizeIdentifier(file.name)];
    self.activeDownloadTask = [[LCMHNexusClient sharedClient] downloadFileFromURL:url
                                                                suggestedFileName:fname
                                                                         progress:^(double fraction, int64_t written, int64_t total) {
        if (total > 0) {
            weakSelf.progressAlert.message = [NSString stringWithFormat:@"%@\n%@ / %@ (%.0f%%)",
                                              file.name,
                                              LCMHFormatBytes((uint64_t)MAX(0, written)),
                                              LCMHFormatBytes((uint64_t)total),
                                              fraction * 100.0];
        }
    } completion:^(NSURL *localFileURL, NSError *error) {
        weakSelf.activeDownloadTask = nil;
        if (!localFileURL || error) {
            [weakSelf dismissProgressAlertWithCompletion:^{
                [weakSelf showAlertTitle:@"下载失败" message:error.localizedDescription ?: @"请重试或使用内置浏览器下载。"];
            }];
            return;
        }
        [weakSelf installDownloadedLocalFile:localFileURL version:file.version];
    }];
}

- (void)presentWebDownloaderForURL:(NSURL *)url
                  expectedFileName:(nullable NSString *)expectedName
                       fileVersion:(nullable NSString *)version {
    LCMHNexusWebDownloadVC *webVC = [[LCMHNexusWebDownloadVC alloc] initWithInitialURL:url
                                                                              modTitle:self.modItem.name
                                                                      expectedFileName:expectedName];
    __weak typeof(self) weakSelf = self;
    webVC.onDownloadCompleted = ^(NSURL *localFileURL, NSString *suggestedFileName) {
        [weakSelf showProgressAlertTitle:@"下载完成，正在安装…" message:suggestedFileName];
        [weakSelf installDownloadedLocalFile:localFileURL version:version];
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
                                            progress:^(NSString *statusText) {
        weakSelf.progressAlert.message = statusText;
    } completion:^(LCMHModRecord *record, NSError *error) {
        // Clean up temporary download file after staging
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
    if (self.progressAlert) {
        self.progressAlert.title = title;
        self.progressAlert.message = message;
        return;
    }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    self.progressAlert = ac;
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)dismissProgressAlertWithCompletion:(void (^)(void))completion {
    if (!self.progressAlert) {
        if (completion) completion();
        return;
    }
    UIAlertController *ac = self.progressAlert;
    self.progressAlert = nil;
    [ac dismissViewControllerAnimated:YES completion:completion];
}

- (void)showAlertTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark - UITableViewDataSource & Delegate

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return [NSString stringWithFormat:@"可下载文件 (%lu)", (unsigned long)self.files.count];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (self.loadingFiles || self.loadError || self.files.count == 0) return 1;
    return (NSInteger)self.files.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.loadingFiles) {
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        c.textLabel.text = @"正在从 N 网加载文件列表…";
        c.textLabel.textColor = UIColor.secondaryLabelColor;
        c.selectionStyle = UITableViewCellSelectionStyleNone;
        return c;
    }
    if (self.loadError) {
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        c.textLabel.text = @"加载文件列表失败（点击重试）";
        c.detailTextLabel.text = self.loadError;
        c.detailTextLabel.numberOfLines = 0;
        return c;
    }
    if (self.files.count == 0) {
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        c.textLabel.text = @"未返回公开文件条目";
        c.detailTextLabel.text = @"可点击右上角「网页打开」直接访问该 Mod 的 N 网下载页。";
        c.detailTextLabel.numberOfLines = 0;
        return c;
    }

    static NSString *rid = @"LCMHFileCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:rid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:rid];
    }
    LCMHNexusModFile *f = self.files[(NSUInteger)indexPath.row];
    NSString *catTag = [f.category isEqualToString:@"MAIN"] ? @"[主文件] " :
                       [f.category isEqualToString:@"UPDATE"] ? @"[更新] " :
                       [f.category isEqualToString:@"OPTIONAL"] ? @"[可选] " : @"";
    cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    cell.textLabel.numberOfLines = 2;
    cell.textLabel.text = [NSString stringWithFormat:@"%@%@", catTag, f.name];

    NSString *ver = f.version.length ? [NSString stringWithFormat:@"v%@", f.version] : @"";
    NSString *sz = f.sizeInBytes > 0 ? LCMHFormatBytes(f.sizeInBytes) : @"大小未知";
    NSString *extHint = f.uri.pathExtension.lowercaseString;
    NSString *archiveNote = ([extHint isEqualToString:@"rar"] || [extHint isEqualToString:@"7z"])
        ? [NSString stringWithFormat:@" · .%@ (下载后建议用 DZIP 解压)", extHint]
        : @"";
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    cell.detailTextLabel.numberOfLines = 2;
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@%@", ver.length ? ver : f.category, sz, archiveNote];

    UIImageView *dlIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.down.circle.fill"]];
    dlIcon.tintColor = UIColor.systemTealColor;
    cell.accessoryView = dlIcon;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.loadError) {
        [self loadModFiles];
        return;
    }
    if (self.loadingFiles || indexPath.row >= (NSInteger)self.files.count) return;
    [self startDownloadForFile:self.files[(NSUInteger)indexPath.row]];
}

@end

#pragma mark - LCMHNexusGameSearchVC

@interface LCMHNexusGameSearchVC () <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate>
@property (nonatomic, copy, nullable) NSString *initialQuery;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray<LCMHNexusGameItem *> *results;
@property (nonatomic, assign) BOOL searching;
@end

@implementation LCMHNexusGameSearchVC

- (instancetype)initWithInitialQuery:(nullable NSString *)initialQuery {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _initialQuery = initialQuery;
        _results = @[];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.title = @"绑定 N 网游戏（全站搜索）";

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"取消"
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(cancelTapped)];

    self.searchBar = [UISearchBar new];
    self.searchBar.translatesAutoresizingMaskIntoConstraints = NO;
    self.searchBar.placeholder = @"输入英文游戏名，如 Monster Hunter / Elden / RimWorld…";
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

    if (self.initialQuery.length > 0) {
        [self performSearch:self.initialQuery];
    } else {
        // Show curated popular games immediately before searching
        [self populateRecommendedGames];
    }
}

- (void)populateRecommendedGames {
    NSArray<NSDictionary *> *presets = @[
        @{@"id": @4095, @"d": @"monsterhunterrise",   @"n": @"Monster Hunter Rise",       @"m": @3400},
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
    NSMutableArray<LCMHNexusGameItem *> *arr = [NSMutableArray array];
    for (NSDictionary *p in presets) {
        LCMHNexusGameItem *g = [LCMHNexusGameItem new];
        g.gameId = [p[@"id"] integerValue];
        g.domainName = p[@"d"];
        g.name = p[@"n"];
        g.modCount = [p[@"m"] integerValue];
        [arr addObject:g];
    }
    self.results = arr;
    [self.tableView reloadData];
}

- (void)performSearch:(NSString *)keyword {
    if (keyword.length == 0) {
        [self populateRecommendedGames];
        return;
    }
    self.searching = YES;
    [self.tableView reloadData];
    __weak typeof(self) weakSelf = self;
    [[LCMHNexusClient sharedClient] searchGamesWithKeyword:keyword completion:^(NSArray<LCMHNexusGameItem *> *games, NSError *error) {
        weakSelf.searching = NO;
        if (games) weakSelf.results = games;
        [weakSelf.tableView reloadData];
    }];
}

- (void)cancelTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
    [self performSearch:searchBar.text ?: @""];
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    if (searchText.length == 0) [self populateRecommendedGames];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (self.searching) return 1;
    return MAX(1, (NSInteger)self.results.count);
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return self.searchBar.text.length > 0 ? @"N 网全站搜索结果" : @"常用热门游戏快捷绑定（上方搜索可查 3000+ 款游戏）";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (self.searching) {
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        c.textLabel.text = @"正在查询 NexusMods 游戏库…";
        c.textLabel.textColor = UIColor.secondaryLabelColor;
        return c;
    }
    if (self.results.count == 0) {
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        c.textLabel.text = @"未找到匹配游戏，请尝试英文名关键词";
        c.textLabel.textColor = UIColor.secondaryLabelColor;
        return c;
    }
    static NSString *rid = @"LCMHGameSearchCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:rid];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:rid];
    LCMHNexusGameItem *g = self.results[(NSUInteger)indexPath.row];
    cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    cell.textLabel.text = g.name;
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    cell.detailTextLabel.text = [NSString stringWithFormat:@"域名：%@  ·  约 %ld 个 Mod", g.domainName, (long)g.modCount];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.searching || indexPath.row >= (NSInteger)self.results.count) return;
    LCMHNexusGameItem *item = self.results[(NSUInteger)indexPath.row];
    void (^cb)(LCMHNexusGameItem *) = self.onGameSelected;
    [self dismissViewControllerAnimated:YES completion:^{
        if (cb) cb(item);
    }];
}

@end
