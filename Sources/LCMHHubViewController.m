#import "LCMHHubViewController.h"
#import "LCMHCommon.h"
#import "LCMHHostBridge.h"
#import "LCMHModManager.h"
#import "LCMHNexusClient.h"
#import "LCMHNexusModDetailVC.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#pragma mark - Workshop Mod Card Cell

@interface LCMHWorkshopCardCell : UICollectionViewCell
@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) UILabel *badgeLabel;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *metaLabel;
@property (nonatomic, copy, nullable) NSString *currentImageURL;
- (void)configureWithMod:(LCMHNexusModItem *)mod showSwitchHint:(BOOL)showSwitchHint;
@end

@implementation LCMHWorkshopCardCell

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.contentView.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
        self.contentView.layer.cornerRadius = 16;
        self.contentView.layer.masksToBounds = YES;
        self.contentView.layer.borderWidth = 0.5;
        self.contentView.layer.borderColor = [UIColor.separatorColor colorWithAlphaComponent:0.35].CGColor;

        self.coverView = [UIImageView new];
        self.coverView.translatesAutoresizingMaskIntoConstraints = NO;
        self.coverView.contentMode = UIViewContentModeScaleAspectFill;
        self.coverView.clipsToBounds = YES;
        self.coverView.backgroundColor = UIColor.tertiarySystemFillColor;
        [self.contentView addSubview:self.coverView];

        self.badgeLabel = [UILabel new];
        self.badgeLabel.translatesAutoresizingMaskIntoConstraints = NO;
        self.badgeLabel.font = [UIFont systemFontOfSize:10 weight:UIFontWeightBold];
        self.badgeLabel.textColor = UIColor.whiteColor;
        self.badgeLabel.layer.cornerRadius = 7;
        self.badgeLabel.layer.masksToBounds = YES;
        self.badgeLabel.textAlignment = NSTextAlignmentCenter;
        [self.contentView addSubview:self.badgeLabel];

        self.titleLabel = [UILabel new];
        self.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        self.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        self.titleLabel.textColor = UIColor.labelColor;
        self.titleLabel.numberOfLines = 2;
        [self.contentView addSubview:self.titleLabel];

        self.metaLabel = [UILabel new];
        self.metaLabel.translatesAutoresizingMaskIntoConstraints = NO;
        self.metaLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightRegular];
        self.metaLabel.textColor = UIColor.secondaryLabelColor;
        self.metaLabel.numberOfLines = 1;
        [self.contentView addSubview:self.metaLabel];

        [NSLayoutConstraint activateConstraints:@[
            [self.coverView.topAnchor constraintEqualToAnchor:self.contentView.topAnchor],
            [self.coverView.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor],
            [self.coverView.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],
            [self.coverView.heightAnchor constraintEqualToConstant:104],

            [self.badgeLabel.topAnchor constraintEqualToAnchor:self.coverView.topAnchor constant:6],
            [self.badgeLabel.leadingAnchor constraintEqualToAnchor:self.coverView.leadingAnchor constant:6],
            [self.badgeLabel.heightAnchor constraintEqualToConstant:18],

            [self.titleLabel.topAnchor constraintEqualToAnchor:self.coverView.bottomAnchor constant:8],
            [self.titleLabel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:10],
            [self.titleLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-10],

            [self.metaLabel.topAnchor constraintGreaterThanOrEqualToAnchor:self.titleLabel.bottomAnchor constant:4],
            [self.metaLabel.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:10],
            [self.metaLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-10],
            [self.metaLabel.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-8],
        ]];
    }
    return self;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.currentImageURL = nil;
    self.coverView.image = nil;
    self.badgeLabel.hidden = YES;
}

- (void)configureWithMod:(LCMHNexusModItem *)mod showSwitchHint:(BOOL)showSwitchHint {
    self.titleLabel.text = mod.name;
    self.metaLabel.text = [NSString stringWithFormat:@"👍 %ld · ⬇️ %ld", (long)mod.endorsements, (long)mod.downloads];

    if (showSwitchHint) {
        if (mod.switchCompatHint == LCMHSwitchCompatLikelyPCScript) {
            self.badgeLabel.hidden = NO;
            self.badgeLabel.text = @"  PC脚本⚠️  ";
            self.badgeLabel.backgroundColor = [UIColor.systemOrangeColor colorWithAlphaComponent:0.88];
        } else if (mod.switchCompatHint == LCMHSwitchCompatLikelyAssets) {
            self.badgeLabel.hidden = NO;
            self.badgeLabel.text = @"  可转Switch  ";
            self.badgeLabel.backgroundColor = [UIColor.systemGreenColor colorWithAlphaComponent:0.88];
        } else {
            self.badgeLabel.hidden = YES;
        }
    } else {
        self.badgeLabel.hidden = YES;
    }

    NSString *url = mod.pictureUrl;
    self.currentImageURL = url;
    if (url.length > 0) {
        __weak typeof(self) weakSelf = self;
        [[LCMHNexusClient sharedClient] loadThumbnailURL:url completion:^(UIImage *image) {
            if ([weakSelf.currentImageURL isEqualToString:url]) {
                weakSelf.coverView.image = image;
            }
        }];
    }
}

@end

#pragma mark - LCMHHubViewController

@interface LCMHHubViewController () <UITableViewDataSource, UITableViewDelegate,
                                     UICollectionViewDataSource, UICollectionViewDelegateFlowLayout,
                                     UISearchBarDelegate, UIDocumentPickerDelegate>
@property (nonatomic, strong) NSArray<LCMHGameEntry *> *games;
@property (nonatomic, strong, nullable) LCMHGameEntry *selectedGame;
@property (nonatomic, strong) NSArray<LCMHModRecord *> *installedMods;

@property (nonatomic, strong) UIButton *gamePickerButton;
@property (nonatomic, strong) UISegmentedControl *tabControl;

// Tab 0: Installed Mods
@property (nonatomic, strong) UIView *installedContainer;
@property (nonatomic, strong) UITableView *installedTable;

// Tab 1: NexusMods Workshop
@property (nonatomic, strong) UIView *workshopContainer;
@property (nonatomic, strong) UIButton *nexusGameButton;
@property (nonatomic, strong) UISearchBar *workshopSearchBar;
@property (nonatomic, strong) UISegmentedControl *sortControl;
@property (nonatomic, strong) UICollectionView *workshopCollection;
@property (nonatomic, strong) UILabel *workshopStatusLabel;
@property (nonatomic, strong) NSMutableArray<LCMHNexusModItem *> *workshopMods;
@property (nonatomic, assign) NSInteger workshopTotalCount;
@property (nonatomic, assign) BOOL workshopLoading;
@property (nonatomic, copy, nullable) NSString *loadedWorkshopDomain;

// Tab 2: Settings
@property (nonatomic, strong) UIView *settingsContainer;
@property (nonatomic, strong) UITableView *settingsTable;

@property (nonatomic, strong, nullable) UIAlertController *busyAlert;
@end

@implementation LCMHHubViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.workshopMods = [NSMutableArray array];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(onModsChanged:) name:LCMHModsDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(onSettingsChanged:) name:LCMHSettingsDidChangeNotification object:nil];

    self.games = [LCMHHostBridge scanInstalledGames];
    self.selectedGame = self.games.firstObject;

    [self setupNavigationBar];
    [self setupTabsAndContainers];
    [self refreshInstalledMods];
    [self switchToTabIndex:0];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)setupNavigationBar {
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"完成"
                                                                             style:UIBarButtonItemStyleDone
                                                                            target:self
                                                                            action:@selector(closeTapped)];

    self.gamePickerButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.gamePickerButton.showsMenuAsPrimaryAction = YES;
    self.gamePickerButton.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
    self.gamePickerButton.tintColor = UIColor.labelColor;
    self.gamePickerButton.backgroundColor = [UIColor.secondarySystemFillColor colorWithAlphaComponent:0.8];
    self.gamePickerButton.layer.cornerRadius = 15;
    self.gamePickerButton.contentEdgeInsets = UIEdgeInsetsMake(6, 12, 6, 12);
    self.navigationItem.titleView = self.gamePickerButton;

    UIBarButtonItem *importBtn = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"plus.circle.fill"]
                                                                   menu:[self buildImportMenu]];
    self.navigationItem.rightBarButtonItem = importBtn;
    [self rebuildGamePickerMenu];
}

- (UIMenu *)buildImportMenu {
    __weak typeof(self) weakSelf = self;
    UIAction *importFile = [UIAction actionWithTitle:@"导入 Mod 文件 (.zip / .pak / .nro / .txt)"
                                               image:[UIImage systemImageNamed:@"doc.zipper"]
                                          identifier:nil
                                             handler:^(__kindof UIAction *action) {
        [weakSelf openDocumentPickerForFolders:NO];
    }];
    UIAction *importFolder = [UIAction actionWithTitle:@"导入已解压文件夹（适配 RAR/7Z 解压后）"
                                                 image:[UIImage systemImageNamed:@"folder.badge.plus"]
                                            identifier:nil
                                               handler:^(__kindof UIAction *action) {
        [weakSelf openDocumentPickerForFolders:YES];
    }];
    UIAction *openModsDir = [UIAction actionWithTitle:@"在「文件」中打开当前游戏 Mod 目录"
                                                image:[UIImage systemImageNamed:@"folder"]
                                           identifier:nil
                                              handler:^(__kindof UIAction *action) {
        [weakSelf openCurrentGameModsFolder];
    }];
    return [UIMenu menuWithTitle:@"导入与文件" children:@[importFile, importFolder, openModsDir]];
}

- (void)rebuildGamePickerMenu {
    if (!self.selectedGame) {
        [self.gamePickerButton setTitle:@"未发现已装游戏" forState:UIControlStateNormal];
        return;
    }
    NSString *title = [NSString stringWithFormat:@"%@ ▾", self.selectedGame.displayName];
    [self.gamePickerButton setTitle:title forState:UIControlStateNormal];
    [self.gamePickerButton sizeToFit];

    __weak typeof(self) weakSelf = self;
    NSMutableArray<UIAction *> *actions = [NSMutableArray array];
    for (LCMHGameEntry *g in self.games) {
        NSUInteger cnt = [[LCMHModManager sharedManager] modsForGameKey:g.gameKey].count;
        NSString *sub = cnt > 0
            ? [NSString stringWithFormat:@"%@ · %lu 个 Mod", g.engineBadge, (unsigned long)cnt]
            : g.engineBadge;
        UIAction *act = [UIAction actionWithTitle:g.displayName
                                            image:nil
                                       identifier:nil
                                          handler:^(__kindof UIAction *a) {
            weakSelf.selectedGame = g;
            [weakSelf rebuildGamePickerMenu];
            [weakSelf refreshInstalledMods];
            [weakSelf refreshWorkshopForCurrentGameIfNeeded:YES];
            [weakSelf.settingsTable reloadData];
        }];
        act.discoverabilityTitle = sub;
        if (@available(iOS 15.0, *)) {
            act.subtitle = sub;
        }
        act.state = [g.gameKey isEqualToString:self.selectedGame.gameKey] ? UIMenuElementStateOn : UIMenuElementStateOff;
        [actions addObject:act];
    }
    self.gamePickerButton.menu = [UIMenu menuWithTitle:@"选择目标游戏" children:actions];
}

- (void)setupTabsAndContainers {
    self.tabControl = [[UISegmentedControl alloc] initWithItems:@[@"已装 Mod", @"N网工坊", @"设置与适配"]];
    self.tabControl.translatesAutoresizingMaskIntoConstraints = NO;
    self.tabControl.selectedSegmentIndex = 0;
    [self.tabControl addTarget:self action:@selector(tabChanged:) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:self.tabControl];

    [NSLayoutConstraint activateConstraints:@[
        [self.tabControl.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:8],
        [self.tabControl.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [self.tabControl.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
    ]];

    // Tab 0: Installed Mods
    self.installedContainer = [UIView new];
    self.installedContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.installedContainer];

    self.installedTable = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.installedTable.translatesAutoresizingMaskIntoConstraints = NO;
    self.installedTable.dataSource = self;
    self.installedTable.delegate = self;
    self.installedTable.rowHeight = UITableViewAutomaticDimension;
    self.installedTable.estimatedRowHeight = 72;
    [self.installedContainer addSubview:self.installedTable];

    [NSLayoutConstraint activateConstraints:@[
        [self.installedContainer.topAnchor constraintEqualToAnchor:self.tabControl.bottomAnchor constant:8],
        [self.installedContainer.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.installedContainer.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.installedContainer.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [self.installedTable.topAnchor constraintEqualToAnchor:self.installedContainer.topAnchor],
        [self.installedTable.leadingAnchor constraintEqualToAnchor:self.installedContainer.leadingAnchor],
        [self.installedTable.trailingAnchor constraintEqualToAnchor:self.installedContainer.trailingAnchor],
        [self.installedTable.bottomAnchor constraintEqualToAnchor:self.installedContainer.bottomAnchor],
    ]];

    // Tab 1: Workshop
    self.workshopContainer = [UIView new];
    self.workshopContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.workshopContainer];

    self.nexusGameButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.nexusGameButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.nexusGameButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    self.nexusGameButton.backgroundColor = [UIColor.systemTealColor colorWithAlphaComponent:0.15];
    self.nexusGameButton.tintColor = UIColor.systemTealColor;
    self.nexusGameButton.layer.cornerRadius = 11;
    self.nexusGameButton.contentEdgeInsets = UIEdgeInsetsMake(7, 12, 7, 12);
    [self.nexusGameButton addTarget:self action:@selector(pickNexusGameTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.workshopContainer addSubview:self.nexusGameButton];

    self.workshopSearchBar = [UISearchBar new];
    self.workshopSearchBar.translatesAutoresizingMaskIntoConstraints = NO;
    self.workshopSearchBar.placeholder = @"搜索 N 网 Mod（英文关键词，如 armor / hd / weapon）";
    self.workshopSearchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.workshopSearchBar.delegate = self;
    [self.workshopContainer addSubview:self.workshopSearchBar];

    self.sortControl = [[UISegmentedControl alloc] initWithItems:@[@"最多推荐", @"最多下载", @"最新更新"]];
    self.sortControl.translatesAutoresizingMaskIntoConstraints = NO;
    self.sortControl.selectedSegmentIndex = 0;
    [self.sortControl addTarget:self action:@selector(workshopSortChanged) forControlEvents:UIControlEventValueChanged];
    [self.workshopContainer addSubview:self.sortControl];

    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.minimumInteritemSpacing = 12;
    layout.minimumLineSpacing = 12;
    layout.sectionInset = UIEdgeInsetsMake(10, 14, 24, 14);

    self.workshopCollection = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    self.workshopCollection.translatesAutoresizingMaskIntoConstraints = NO;
    self.workshopCollection.backgroundColor = UIColor.clearColor;
    self.workshopCollection.dataSource = self;
    self.workshopCollection.delegate = self;
    self.workshopCollection.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.workshopCollection registerClass:LCMHWorkshopCardCell.class forCellWithReuseIdentifier:@"LCMHWorkshopCard"];
    UIRefreshControl *rc = [UIRefreshControl new];
    [rc addTarget:self action:@selector(reloadWorkshopFromStart) forControlEvents:UIControlEventValueChanged];
    self.workshopCollection.refreshControl = rc;
    [self.workshopContainer addSubview:self.workshopCollection];

    self.workshopStatusLabel = [UILabel new];
    self.workshopStatusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.workshopStatusLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    self.workshopStatusLabel.textColor = UIColor.secondaryLabelColor;
    self.workshopStatusLabel.textAlignment = NSTextAlignmentCenter;
    self.workshopStatusLabel.numberOfLines = 0;
    self.workshopStatusLabel.hidden = YES;
    [self.workshopContainer addSubview:self.workshopStatusLabel];

    [NSLayoutConstraint activateConstraints:@[
        [self.workshopContainer.topAnchor constraintEqualToAnchor:self.tabControl.bottomAnchor constant:8],
        [self.workshopContainer.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.workshopContainer.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.workshopContainer.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [self.nexusGameButton.topAnchor constraintEqualToAnchor:self.workshopContainer.topAnchor constant:4],
        [self.nexusGameButton.leadingAnchor constraintEqualToAnchor:self.workshopContainer.leadingAnchor constant:14],
        [self.nexusGameButton.trailingAnchor constraintEqualToAnchor:self.workshopContainer.trailingAnchor constant:-14],

        [self.workshopSearchBar.topAnchor constraintEqualToAnchor:self.nexusGameButton.bottomAnchor constant:2],
        [self.workshopSearchBar.leadingAnchor constraintEqualToAnchor:self.workshopContainer.leadingAnchor constant:8],
        [self.workshopSearchBar.trailingAnchor constraintEqualToAnchor:self.workshopContainer.trailingAnchor constant:-8],

        [self.sortControl.topAnchor constraintEqualToAnchor:self.workshopSearchBar.bottomAnchor constant:2],
        [self.sortControl.leadingAnchor constraintEqualToAnchor:self.workshopContainer.leadingAnchor constant:14],
        [self.sortControl.trailingAnchor constraintEqualToAnchor:self.workshopContainer.trailingAnchor constant:-14],

        [self.workshopCollection.topAnchor constraintEqualToAnchor:self.sortControl.bottomAnchor constant:6],
        [self.workshopCollection.leadingAnchor constraintEqualToAnchor:self.workshopContainer.leadingAnchor],
        [self.workshopCollection.trailingAnchor constraintEqualToAnchor:self.workshopContainer.trailingAnchor],
        [self.workshopCollection.bottomAnchor constraintEqualToAnchor:self.workshopContainer.bottomAnchor],

        [self.workshopStatusLabel.centerYAnchor constraintEqualToAnchor:self.workshopCollection.centerYAnchor],
        [self.workshopStatusLabel.leadingAnchor constraintEqualToAnchor:self.workshopContainer.leadingAnchor constant:28],
        [self.workshopStatusLabel.trailingAnchor constraintEqualToAnchor:self.workshopContainer.trailingAnchor constant:-28],
    ]];

    // Tab 2: Settings
    self.settingsContainer = [UIView new];
    self.settingsContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.settingsContainer];

    self.settingsTable = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.settingsTable.translatesAutoresizingMaskIntoConstraints = NO;
    self.settingsTable.dataSource = self;
    self.settingsTable.delegate = self;
    [self.settingsContainer addSubview:self.settingsTable];

    [NSLayoutConstraint activateConstraints:@[
        [self.settingsContainer.topAnchor constraintEqualToAnchor:self.tabControl.bottomAnchor constant:8],
        [self.settingsContainer.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.settingsContainer.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.settingsContainer.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [self.settingsTable.topAnchor constraintEqualToAnchor:self.settingsContainer.topAnchor],
        [self.settingsTable.leadingAnchor constraintEqualToAnchor:self.settingsContainer.leadingAnchor],
        [self.settingsTable.trailingAnchor constraintEqualToAnchor:self.settingsContainer.trailingAnchor],
        [self.settingsTable.bottomAnchor constraintEqualToAnchor:self.settingsContainer.bottomAnchor],
    ]];
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)tabChanged:(UISegmentedControl *)sender {
    [self switchToTabIndex:sender.selectedSegmentIndex];
}

- (void)switchToTabIndex:(NSInteger)idx {
    self.tabControl.selectedSegmentIndex = idx;
    self.installedContainer.hidden = (idx != 0);
    self.workshopContainer.hidden = (idx != 1);
    self.settingsContainer.hidden = (idx != 2);
    if (idx == 0) {
        [self refreshInstalledMods];
    } else if (idx == 1) {
        [self refreshWorkshopForCurrentGameIfNeeded:NO];
    } else if (idx == 2) {
        [self.settingsTable reloadData];
    }
}

- (void)onModsChanged:(NSNotification *)note {
    [self refreshInstalledMods];
    [self rebuildGamePickerMenu];
}

- (void)onSettingsChanged:(NSNotification *)note {
    [self refreshInstalledMods];
    [self.settingsTable reloadData];
    if (self.tabControl.selectedSegmentIndex == 1) {
        [self refreshWorkshopForCurrentGameIfNeeded:YES];
    }
}

- (void)refreshInstalledMods {
    if (!self.selectedGame) {
        self.installedMods = @[];
    } else {
        self.installedMods = [[LCMHModManager sharedManager] modsForGameKey:self.selectedGame.gameKey];
    }
    [self.installedTable reloadData];
}

#pragma mark - Workshop Loading

- (void)updateNexusGameBanner {
    if (!self.selectedGame) {
        [self.nexusGameButton setTitle:@"点击搜索并选择 N 网游戏 ▾" forState:UIControlStateNormal];
        return;
    }
    NSString *dom = [[LCMHModManager sharedManager] effectiveNexusDomainForGame:self.selectedGame];
    NSString *name = [[LCMHModManager sharedManager] effectiveNexusGameNameForGame:self.selectedGame];
    if (dom.length > 0) {
        [self.nexusGameButton setTitle:[NSString stringWithFormat:@"🌐 N网分区：%@ (%@)  ·  切换/全站搜", name.length ? name : dom, dom]
                              forState:UIControlStateNormal];
    } else {
        [self.nexusGameButton setTitle:@"🌐 未绑定 N 网游戏 · 点击全站搜索绑定（支持 3000+ 款游戏）"
                              forState:UIControlStateNormal];
    }
}

- (void)refreshWorkshopForCurrentGameIfNeeded:(BOOL)force {
    [self updateNexusGameBanner];
    if (!self.selectedGame) return;
    NSString *dom = [[LCMHModManager sharedManager] effectiveNexusDomainForGame:self.selectedGame];
    if (dom.length == 0) {
        [self.workshopMods removeAllObjects];
        self.loadedWorkshopDomain = nil;
        self.workshopStatusLabel.hidden = NO;
        self.workshopStatusLabel.text = @"当前游戏尚未绑定 NexusMods 分区。\n点击上方蓝色按钮即可搜索 N 网全部 3000+ 款游戏并绑定！";
        [self.workshopCollection reloadData];
        return;
    }
    if (!force && [self.loadedWorkshopDomain isEqualToString:dom] && self.workshopMods.count > 0) {
        return;
    }
    self.loadedWorkshopDomain = dom;
    [self reloadWorkshopFromStart];
}

- (void)reloadWorkshopFromStart {
    [self.workshopMods removeAllObjects];
    self.workshopTotalCount = 0;
    [self.workshopCollection reloadData];
    [self fetchWorkshopPageAtOffset:0];
}

- (void)fetchWorkshopPageAtOffset:(NSInteger)offset {
    if (self.workshopLoading || !self.selectedGame) return;
    NSString *dom = [[LCMHModManager sharedManager] effectiveNexusDomainForGame:self.selectedGame];
    if (dom.length == 0) {
        [self.workshopCollection.refreshControl endRefreshing];
        return;
    }
    self.workshopLoading = YES;
    if (offset == 0) {
        self.workshopStatusLabel.hidden = NO;
        self.workshopStatusLabel.text = @"正在连接 NexusMods N 网工坊…";
    }

    LCMHNexusSortMode sort = (LCMHNexusSortMode)self.sortControl.selectedSegmentIndex;
    NSString *kw = self.workshopSearchBar.text;
    __weak typeof(self) weakSelf = self;
    [[LCMHNexusClient sharedClient] fetchModsForDomain:dom
                                               keyword:kw
                                              sortMode:sort
                                                offset:offset
                                                 count:20
                                            completion:^(NSArray<LCMHNexusModItem *> *mods, NSInteger totalCount, NSError *error) {
        weakSelf.workshopLoading = NO;
        [weakSelf.workshopCollection.refreshControl endRefreshing];
        if (error) {
            if (weakSelf.workshopMods.count == 0) {
                weakSelf.workshopStatusLabel.hidden = NO;
                weakSelf.workshopStatusLabel.text = [NSString stringWithFormat:@"加载 N 网工坊失败：\n%@\n\n下拉可重试", error.localizedDescription];
            }
            return;
        }
        weakSelf.workshopTotalCount = totalCount;
        if (mods.count > 0) [weakSelf.workshopMods addObjectsFromArray:mods];
        if (weakSelf.workshopMods.count == 0) {
            weakSelf.workshopStatusLabel.hidden = NO;
            weakSelf.workshopStatusLabel.text = @"未找到符合条件的 Mod，可尝试换个英文关键词或切换排序。";
        } else {
            weakSelf.workshopStatusLabel.hidden = YES;
        }
        [weakSelf.workshopCollection reloadData];
    }];
}

- (void)workshopSortChanged {
    [self reloadWorkshopFromStart];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
    [self reloadWorkshopFromStart];
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    if (searchText.length == 0) [self reloadWorkshopFromStart];
}

- (void)pickNexusGameTapped {
    if (!self.selectedGame) return;
    LCMHNexusGameSearchVC *vc = [[LCMHNexusGameSearchVC alloc] initWithInitialQuery:nil];
    __weak typeof(self) weakSelf = self;
    vc.onGameSelected = ^(LCMHNexusGameItem *gameItem) {
        LCMHGameOverrideConfig *ov = [[LCMHModManager sharedManager] overrideConfigForGameKey:weakSelf.selectedGame.gameKey];
        ov.nexusDomain = gameItem.domainName;
        ov.nexusGameName = gameItem.name;
        ov.nexusGameId = gameItem.gameId;
        [[LCMHModManager sharedManager] setOverrideConfig:ov forGameKey:weakSelf.selectedGame.gameKey];
        weakSelf.loadedWorkshopDomain = nil;
        [weakSelf updateNexusGameBanner];
        [weakSelf refreshWorkshopForCurrentGameIfNeeded:YES];
        [weakSelf.settingsTable reloadData];
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    [self presentViewController:nav animated:YES completion:nil];
}

#pragma mark - Local File / Folder Import

- (void)openDocumentPickerForFolders:(BOOL)foldersOnly {
    if (!self.selectedGame) {
        [self showAlertTitle:@"提示" message:@"未检测到已安装的 LiveContainer 游戏。"];
        return;
    }
    NSArray<UTType *> *types = foldersOnly ? @[UTTypeFolder] : @[UTTypeZIP, UTTypeData, UTTypePlainText, UTTypeItem];
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:types];
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url || !self.selectedGame) return;
    [self showBusyAlertTitle:@"正在导入 Mod…" message:url.lastPathComponent];

    __weak typeof(self) weakSelf = self;
    [[LCMHModManager sharedManager] importModFromURL:url
                                            intoGame:self.selectedGame
                                         displayName:nil
                                              author:@"本地导入"
                                             version:nil
                                         nexusDomain:nil
                                          nexusModId:0
                                            progress:^(NSString *statusText) {
        weakSelf.busyAlert.message = statusText;
    } completion:^(LCMHModRecord *record, NSError *error) {
        [weakSelf dismissBusyAlertWithCompletion:^{
            if (!record || error) {
                [weakSelf showAlertTitle:@"导入失败" message:error.localizedDescription ?: @"无法导入所选文件。"];
                return;
            }
            NSMutableString *msg = [NSMutableString stringWithFormat:@"%@\n%@", record.name, record.summary];
            if (record.warnings.count > 0) {
                [msg appendString:@"\n\n注意事项：\n"];
                [msg appendString:[record.warnings componentsJoinedByString:@"\n"]];
            }
            [weakSelf showAlertTitle:@"导入并启用成功" message:msg];
            [weakSelf switchToTabIndex:0];
        }];
    }];
}

- (void)openCurrentGameModsFolder {
    if (!self.selectedGame) return;
    NSURL *target = [[LCMHModManager sharedManager] effectiveModTargetURLForGame:self.selectedGame];
    if (!target) {
        [self showAlertTitle:@"未找到容器" message:@"请先在 LiveContainer 中启动一次该游戏以生成数据容器。"];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [LCMHHostBridge openFolderInFilesApp:target isShared:self.selectedGame.isShared completion:^(BOOL opened, NSString *message) {
        if (!opened && message.length > 0) {
            [weakSelf showAlertTitle:@"无法跳转「文件」" message:message];
        }
    }];
}

#pragma mark - UITableViewDataSource & Delegate (Installed Mods & Settings)

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    if (tableView == self.installedTable) {
        return 2; // Section 0: Game status card, Section 1: Installed mods
    }
    return 4; // Settings: 0 Current Game, 1 MHRise, 2 NexusMods, 3 Diagnostics
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (tableView == self.installedTable) {
        if (section == 0) return @"当前游戏与 Mod 引擎";
        return [NSString stringWithFormat:@"已安装 Mod (%lu)", (unsigned long)self.installedMods.count];
    }
    if (section == 0) return @"当前游戏适配设置";
    if (section == 1) return @"怪物猎人崛起 (MHRise) PC->Switch 转换";
    if (section == 2) return @"NexusMods (N网) 下载设置";
    return @"模块与诊断";
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (tableView == self.installedTable) {
        if (section == 0) {
            if (!self.selectedGame) return 1;
            LCMHModAdapterType ad = [[LCMHModManager sharedManager] effectiveAdapterForGame:self.selectedGame];
            return (ad == LCMHModAdapterMHRise) ? 2 : 1;
        }
        return MAX(1, (NSInteger)self.installedMods.count);
    }
    if (section == 0) return 3;
    if (section == 1) return 2;
    if (section == 2) return 1;
    return 4;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (tableView == self.installedTable) {
        return [self installedTableCellForRowAtIndexPath:indexPath];
    }
    return [self settingsTableCellForRowAtIndexPath:indexPath];
}

- (NSString *)adapterDisplayName:(LCMHModAdapterType)ad {
    switch (ad) {
        case LCMHModAdapterMHRise: return @"MHRise (PC .tex.28 自动转 Switch + 合并 PAK)";
        case LCMHModAdapterMHGU: return @"MHGU (data/mods 下划线开关 + Forge .nro)";
        case LCMHModAdapterSwitchOverlay: return @"nxnative Switch (Documents/mods 覆盖)";
        default: return @"通用目录 (Documents/mods 增删同步)";
    }
}

- (UITableViewCell *)installedTableCellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
            if (!self.selectedGame) {
                c.textLabel.text = @"未扫描到 LiveContainer 已装游戏";
                c.selectionStyle = UITableViewCellSelectionStyleNone;
                return c;
            }
            LCMHModAdapterType ad = [[LCMHModManager sharedManager] effectiveAdapterForGame:self.selectedGame];
            c.textLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
            c.textLabel.text = [self adapterDisplayName:ad];
            NSString *subdir = [[LCMHModManager sharedManager] effectiveModSubdirForGame:self.selectedGame];
            c.detailTextLabel.numberOfLines = 2;
            c.detailTextLabel.textColor = self.selectedGame.hasDataContainer ? UIColor.secondaryLabelColor : UIColor.systemOrangeColor;
            c.detailTextLabel.text = self.selectedGame.hasDataContainer
                ? [NSString stringWithFormat:@"目标目录：Documents/%@ · 点击在「文件」中查看", subdir]
                : @"⚠️ 尚未生成数据容器，请先启动一次游戏后再启用 Mod";
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            return c;
        } else {
            UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
            c.textLabel.text = @"立即重新打包 MHRise 合并补丁 (.pak)";
            c.textLabel.textColor = UIColor.systemTealColor;
            c.textLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
            c.imageView.image = [UIImage systemImageNamed:@"arrow.triangle.2.circlepath"];
            c.imageView.tintColor = UIColor.systemTealColor;
            return c;
        }
    }

    if (self.installedMods.count == 0) {
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        c.textLabel.text = @"暂无已安装 Mod";
        c.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        c.detailTextLabel.numberOfLines = 2;
        c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        c.detailTextLabel.text = @"点击此处前往「N网工坊」一键逛 Mod，或点右上角「+」导入本地 .zip / 文件夹 / .pak。";
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return c;
    }

    static NSString *rid = @"LCMHInstalledModCell";
    UITableViewCell *cell = [self.installedTable dequeueReusableCellWithIdentifier:rid];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:rid];
    }
    LCMHModRecord *mod = self.installedMods[(NSUInteger)indexPath.row];
    cell.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    cell.textLabel.numberOfLines = 2;
    cell.textLabel.text = mod.warnings.count > 0 ? [NSString stringWithFormat:@"⚠️ %@", mod.name] : mod.name;

    cell.detailTextLabel.numberOfLines = 3;
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    NSString *sz = LCMHFormatBytes(mod.sizeBytes);
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@", sz, mod.summary.length ? mod.summary : @"已就绪"];

    UISwitch *sw = [UISwitch new];
    sw.on = mod.enabled;
    sw.onTintColor = UIColor.systemTealColor;
    sw.tag = indexPath.row;
    [sw addTarget:self action:@selector(modSwitchToggled:) forControlEvents:UIControlEventValueChanged];
    cell.accessoryView = sw;
    return cell;
}

- (void)modSwitchToggled:(UISwitch *)sender {
    NSInteger row = sender.tag;
    if (!self.selectedGame || row < 0 || row >= (NSInteger)self.installedMods.count) return;
    LCMHModRecord *mod = self.installedMods[(NSUInteger)row];
    BOOL newState = sender.on;
    sender.enabled = NO;

    __weak typeof(self) weakSelf = self;
    [[LCMHModManager sharedManager] setMod:mod enabled:newState forGame:self.selectedGame completion:^(BOOL success, NSString *message) {
        sender.enabled = YES;
        if (!success) {
            sender.on = !newState;
            [weakSelf showAlertTitle:@"切换失败" message:message ?: @"请检查游戏数据容器状态。"];
        }
    }];
}

- (UITableViewCell *)settingsTableCellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    LCMHModManager *mgr = [LCMHModManager sharedManager];

    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            c.textLabel.text = @"绑定 N 网游戏分区";
            c.detailTextLabel.text = self.selectedGame ? ([mgr effectiveNexusDomainForGame:self.selectedGame] ?: @"未绑定") : @"-";
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (indexPath.row == 1) {
            c.textLabel.text = @"Mod 适配引擎";
            LCMHModAdapterType ad = self.selectedGame ? [mgr effectiveAdapterForGame:self.selectedGame] : LCMHModAdapterGenericFolder;
            c.detailTextLabel.text = (ad == LCMHModAdapterMHRise) ? @"MHRise" :
                                     (ad == LCMHModAdapterMHGU) ? @"MHGU" :
                                     (ad == LCMHModAdapterSwitchOverlay) ? @"Switch覆盖" : @"通用目录";
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else {
            c.textLabel.text = @"自定义游戏内目标目录";
            c.detailTextLabel.text = self.selectedGame ? [NSString stringWithFormat:@"Documents/%@", [mgr effectiveModSubdirForGame:self.selectedGame]] : @"-";
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        }
        return c;
    }

    if (indexPath.section == 1) {
        if (indexPath.row == 0) {
            c.textLabel.text = @"MHRise PAK Patch 槽位";
            c.detailTextLabel.text = (mgr.mhrisePatchIndex >= 2)
                ? [NSString stringWithFormat:@"patch_%03ld.pak", (long)mgr.mhrisePatchIndex]
                : @"自动检测（默认 002）";
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else {
            c.textLabel.text = @"PAK 启用 DEFLATE 压缩（省空间）";
            UISwitch *sw = [UISwitch new];
            sw.on = mgr.mhriseUseDeflate;
            [sw addTarget:self action:@selector(deflateSwitchChanged:) forControlEvents:UIControlEventValueChanged];
            c.accessoryView = sw;
            c.selectionStyle = UITableViewCellSelectionStyleNone;
        }
        return c;
    }

    if (indexPath.section == 2) {
        c.textLabel.text = @"NexusMods 个人 API Key（选填）";
        c.detailTextLabel.text = mgr.nexusApiKey.length >= 16 ? @"已配置 (Premium直链)" : @"留空（免费账号内置网页下载）";
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return c;
    }

    if (indexPath.row == 0) {
        c.textLabel.text = @"检查 LCModHub 新版本";
        c.detailTextLabel.text = [NSString stringWithFormat:@"v%@ (%@)", LCMHVersionString, LCMHBuildCommit()];
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.row == 1) {
        c.textLabel.text = @"重置「Mod工坊」悬浮按钮位置";
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.row == 2) {
        c.textLabel.text = @"查看 / 复制运行诊断日志";
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        c.textLabel.text = @"清空 N 网缩略图缓存";
        c.textLabel.textColor = UIColor.systemRedColor;
    }
    return c;
}

- (void)deflateSwitchChanged:(UISwitch *)sender {
    [LCMHModManager sharedManager].mhriseUseDeflate = sender.on;
    [[LCMHModManager sharedManager] saveSettings];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (tableView == self.installedTable) {
        if (indexPath.section == 0) {
            if (indexPath.row == 0) {
                [self openCurrentGameModsFolder];
            } else if (self.selectedGame) {
                [self showBusyAlertTitle:@"正在重新打包…" message:@"正在合并所有已启用的 MHRise Mod 为 KPKA .pak"];
                __weak typeof(self) weakSelf = self;
                [[LCMHModManager sharedManager] rebuildMHRiseDeploymentForGame:self.selectedGame completion:^(BOOL ok, NSString *msg) {
                    [weakSelf dismissBusyAlertWithCompletion:^{
                        [weakSelf showAlertTitle:ok ? @"打包完成" : @"打包失败" message:msg ?: @""];
                    }];
                }];
            }
            return;
        }
        if (self.installedMods.count == 0) {
            [self switchToTabIndex:1];
            return;
        }
        LCMHModRecord *mod = self.installedMods[(NSUInteger)indexPath.row];
        [self showModActionSheetForMod:mod];
        return;
    }

    // Settings selections
    if (indexPath.section == 0) {
        if (indexPath.row == 0) [self pickNexusGameTapped];
        else if (indexPath.row == 1) [self pickAdapterOverride];
        else if (indexPath.row == 2) [self editCustomSubdir];
    } else if (indexPath.section == 1 && indexPath.row == 0) {
        [self pickMHRisePatchSlot];
    } else if (indexPath.section == 2) {
        [self editNexusApiKey];
    } else if (indexPath.section == 3) {
        if (indexPath.row == 0) {
            __weak typeof(self) weakSelf = self;
            [LCMHHostBridge checkForLatestReleaseWithCompletion:^(NSString *latestTag, NSString *htmlURL, NSError *error) {
                if (error || latestTag.length == 0) {
                    [weakSelf showAlertTitle:@"检查更新失败" message:error.localizedDescription ?: @"无法访问 GitHub"];
                    return;
                }
                NSString *cur = [@"v" stringByAppendingString:LCMHVersionString];
                if ([latestTag isEqualToString:cur]) {
                    [weakSelf showAlertTitle:@"已是最新版本" message:[NSString stringWithFormat:@"当前版本 %@ 为最新。", cur]];
                } else {
                    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"发现新版本"
                                                                                message:[NSString stringWithFormat:@"最新：%@（当前 %@）", latestTag, cur]
                                                                         preferredStyle:UIAlertControllerStyleAlert];
                    [ac addAction:[UIAlertAction actionWithTitle:@"前往下载" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                        if (htmlURL.length) [UIApplication.sharedApplication openURL:[NSURL URLWithString:htmlURL] options:@{} completionHandler:nil];
                    }]];
                    [ac addAction:[UIAlertAction actionWithTitle:@"稍后" style:UIAlertActionStyleCancel handler:nil]];
                    [weakSelf presentViewController:ac animated:YES completion:nil];
                }
            }];
        } else if (indexPath.row == 1) {
            if (self.onRequestResetFloatingButton) self.onRequestResetFloatingButton();
            [self showAlertTitle:@"已重置" message:@"「Mod工坊」悬浮按钮已恢复到右侧默认位置。"];
        } else if (indexPath.row == 2) {
            NSString *logs = LCMHReadRecentLogs(16 * 1024);
            UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"LCModHub 运行日志"
                                                                        message:logs
                                                                 preferredStyle:UIAlertControllerStyleAlert];
            [ac addAction:[UIAlertAction actionWithTitle:@"复制全部" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                UIPasteboard.generalPasteboard.string = logs;
            }]];
            [ac addAction:[UIAlertAction actionWithTitle:@"清空日志" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
                LCMHClearLogs();
            }]];
            [ac addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
            [self presentViewController:ac animated:YES completion:nil];
        } else if (indexPath.row == 3) {
            [[LCMHNexusClient sharedClient] purgeThumbnailCache];
            [LCMHHostBridge purgeIconCache];
            [self showAlertTitle:@"已清理" message:@"缩略图与图标缓存已释放。"];
        }
    }
}

- (void)showModActionSheetForMod:(LCMHModRecord *)mod {
    if (!self.selectedGame) return;
    NSMutableString *detail = [NSMutableString stringWithFormat:@"摘要：%@\n大小：%@", mod.summary, LCMHFormatBytes(mod.sizeBytes)];
    if (mod.warnings.count > 0) {
        [detail appendFormat:@"\n\n警告：\n%@", [mod.warnings componentsJoinedByString:@"\n"]];
    }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:mod.name message:detail preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"上移（降低覆盖优先级）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [[LCMHModManager sharedManager] moveMod:mod direction:-1 forGame:weakSelf.selectedGame completion:^(BOOL ok, NSString *m) {}];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"下移（提高覆盖优先级）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [[LCMHModManager sharedManager] moveMod:mod direction:+1 forGame:weakSelf.selectedGame completion:^(BOOL ok, NSString *m) {}];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"彻底删除此 Mod" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [[LCMHModManager sharedManager] deleteMod:mod forGame:weakSelf.selectedGame completion:^(BOOL ok, NSString *m) {
            if (m.length) [weakSelf showAlertTitle:@"已删除" message:m];
        }];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    ac.popoverPresentationController.sourceView = self.view;
    ac.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)pickAdapterOverride {
    if (!self.selectedGame) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"选择 Mod 适配引擎"
                                                                message:@"通常保持「自动识别」即可。"
                                                         preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    void (^apply)(NSInteger) = ^(NSInteger val) {
        LCMHGameOverrideConfig *ov = [[LCMHModManager sharedManager] overrideConfigForGameKey:weakSelf.selectedGame.gameKey];
        ov.adapterOverride = val;
        [[LCMHModManager sharedManager] setOverrideConfig:ov forGameKey:weakSelf.selectedGame.gameKey];
    };
    [ac addAction:[UIAlertAction actionWithTitle:@"自动识别（推荐）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { apply(-1); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"MHRise（PC 自动转 Switch + 合并 PAK）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { apply(LCMHModAdapterMHRise); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"MHGU（data/mods 下划线开关 + .nro）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { apply(LCMHModAdapterMHGU); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"nxnative Switch（Documents/mods 覆盖）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { apply(LCMHModAdapterSwitchOverlay); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"通用目录（Documents/自定义子目录）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { apply(LCMHModAdapterGenericFolder); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    ac.popoverPresentationController.sourceView = self.view;
    ac.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)editCustomSubdir {
    if (!self.selectedGame) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"自定义游戏内 Mod 子目录"
                                                                message:@"相对于游戏容器 Documents/，例如 mods、Mods、data/mods（留空恢复默认）"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"mods";
        tf.text = [[LCMHModManager sharedManager] effectiveModSubdirForGame:self.selectedGame];
    }];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *val = [ac.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        LCMHGameOverrideConfig *ov = [[LCMHModManager sharedManager] overrideConfigForGameKey:weakSelf.selectedGame.gameKey];
        ov.customModSubdir = val.length ? val : nil;
        [[LCMHModManager sharedManager] setOverrideConfig:ov forGameKey:weakSelf.selectedGame.gameKey];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)pickMHRisePatchSlot {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"设置 MHRise Patch 槽位编号"
                                                                message:@"RE Engine 要求 patch_00X.pak 紧接在游戏官方最新补丁号之后（不能跳号）。若进游戏 Mod 未生效，可依次切换 002 / 003 / 004 后点击「重新打包」。"
                                                         preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    void (^setSlot)(NSInteger) = ^(NSInteger idx) {
        [LCMHModManager sharedManager].mhrisePatchIndex = idx;
        [[LCMHModManager sharedManager] saveSettings];
        [weakSelf.settingsTable reloadData];
    };
    [ac addAction:[UIAlertAction actionWithTitle:@"自动检测（默认 002）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { setSlot(0); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"patch_002.pak" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { setSlot(2); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"patch_003.pak" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { setSlot(3); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"patch_004.pak" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { setSlot(4); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"patch_005.pak" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { setSlot(5); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"手动输入编号 (002~099)" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        UIAlertController *inAc = [UIAlertController alertControllerWithTitle:@"输入 Patch 编号" message:@"例如输入 12 表示 patch_012.pak" preferredStyle:UIAlertControllerStyleAlert];
        [inAc addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.keyboardType = UIKeyboardTypeNumberPad; tf.placeholder = @"2"; }];
        [inAc addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(UIAlertAction *b) {
            NSInteger v = [inAc.textFields.firstObject.text integerValue];
            if (v >= 2 && v <= 99) setSlot(v);
        }]];
        [inAc addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        [weakSelf presentViewController:inAc animated:YES completion:nil];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    ac.popoverPresentationController.sourceView = self.view;
    ac.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)editNexusApiKey {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"NexusMods 个人 API Key（选填）"
                                                                message:@"如果您是 N 网 Premium 会员，粘贴个人 API Key 可实现一键直链高速下载。\n免费账号留空即可，下载时会自动打开内置 N 网浏览器由您点击 Slow Download 接管安装。"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"留空使用免费账号内置网页下载";
        tf.text = [LCMHModManager sharedManager].nexusApiKey;
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *key = [ac.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        [LCMHModManager sharedManager].nexusApiKey = key.length ? key : nil;
        [[LCMHModManager sharedManager] saveSettings];
        [weakSelf.settingsTable reloadData];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark - UICollectionView (Workshop Cards)

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return (NSInteger)self.workshopMods.count;
}

- (__kindof UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    LCMHWorkshopCardCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"LCMHWorkshopCard" forIndexPath:indexPath];
    LCMHNexusModItem *mod = self.workshopMods[(NSUInteger)indexPath.item];
    BOOL isMHRise = (self.selectedGame && [[LCMHModManager sharedManager] effectiveAdapterForGame:self.selectedGame] == LCMHModAdapterMHRise);
    [cell configureWithMod:mod showSwitchHint:isMHRise];

    // Auto load next page when nearing bottom
    if (indexPath.item >= (NSInteger)self.workshopMods.count - 4 &&
        (NSInteger)self.workshopMods.count < self.workshopTotalCount &&
        !self.workshopLoading) {
        [self fetchWorkshopPageAtOffset:(NSInteger)self.workshopMods.count];
    }
    return cell;
}

- (CGSize)collectionView:(UICollectionView *)collectionView
                  layout:(UICollectionViewLayout *)collectionViewLayout
  sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    CGFloat totalW = collectionView.bounds.size.width;
    NSInteger cols = (totalW >= 620.0) ? 3 : 2;
    CGFloat spacing = 12.0;
    CGFloat insets = 28.0;
    CGFloat itemW = floor((totalW - insets - spacing * (cols - 1)) / cols);
    return CGSizeMake(MAX(120.0, itemW), 174.0);
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    if (!self.selectedGame || indexPath.item >= (NSInteger)self.workshopMods.count) return;
    LCMHNexusModItem *mod = self.workshopMods[(NSUInteger)indexPath.item];
    LCMHNexusModDetailVC *detail = [[LCMHNexusModDetailVC alloc] initWithModItem:mod targetGame:self.selectedGame];
    __weak typeof(self) weakSelf = self;
    detail.onModInstalled = ^(NSString *modName) {
        [weakSelf refreshInstalledMods];
        [weakSelf switchToTabIndex:0];
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:detail];
    [self presentViewController:nav animated:YES completion:nil];
}

#pragma mark - Helpers

- (void)showBusyAlertTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    self.busyAlert = ac;
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)dismissBusyAlertWithCompletion:(void (^)(void))completion {
    if (!self.busyAlert) {
        if (completion) completion();
        return;
    }
    UIAlertController *ac = self.busyAlert;
    self.busyAlert = nil;
    [ac dismissViewControllerAnimated:YES completion:completion];
}

- (void)showAlertTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end
