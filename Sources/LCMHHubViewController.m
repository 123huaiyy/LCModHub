#import "LCMHHubViewController.h"
#import "LCMHCommon.h"
#import "LCMHZipArchive.h"
#import "LCMHHostBridge.h"
#import "LCMHGameAutoProbe.h"
#import "LCMHModManager.h"
#import "LCMHNexusClient.h"
#import "LCMHDownloader.h"
#import "LCMHDownloadSheetVC.h"
#import "LCMHNexusModDetailVC.h"
#import "LCMHNexusWebDownloadVC.h"
#import "LCMHEventQuestUnlocker.h"
#import "LCMHSteamWorkshopClient.h"
#import "LCMHSteamAuthVC.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#pragma mark - Workshop Mod Card Cell (3-Tier Compatibility Badge)

@interface LCMHWorkshopCardCell : UICollectionViewCell
@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) UILabel *badgeLabel;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *metaLabel;
@property (nonatomic, copy, nullable) NSString *currentImageURL;
- (void)configureWithMod:(LCMHNexusModItem *)mod;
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
        self.badgeLabel.layer.cornerRadius = 8;
        self.badgeLabel.layer.masksToBounds = YES;
        self.badgeLabel.textAlignment = NSTextAlignmentCenter;
        self.badgeLabel.adjustsFontSizeToFitWidth = YES;
        self.badgeLabel.minimumScaleFactor = 0.78;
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
            [self.coverView.heightAnchor constraintEqualToConstant:102],

            [self.badgeLabel.topAnchor constraintEqualToAnchor:self.coverView.topAnchor constant:6],
            [self.badgeLabel.leadingAnchor constraintEqualToAnchor:self.coverView.leadingAnchor constant:6],
            [self.badgeLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.coverView.trailingAnchor constant:-6],
            [self.badgeLabel.heightAnchor constraintEqualToConstant:19],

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

- (void)configureWithMod:(LCMHNexusModItem *)mod {
    self.titleLabel.text = mod.name;
    if (mod.source == LCMHWorkshopSourceGameBanana) {
        self.metaLabel.text = [NSString stringWithFormat:@"🍌 👍 %ld · 👁 %ld", (long)mod.endorsements, (long)mod.downloads];
    } else if (mod.source == LCMHWorkshopSourceThunderstore) {
        self.metaLabel.text = [NSString stringWithFormat:@"⚡ 👍 %ld · ⬇️ %ld", (long)mod.endorsements, (long)mod.downloads];
    } else if (mod.source == LCMHWorkshopSourceGitHub) {
        self.metaLabel.text = [NSString stringWithFormat:@"🐙 ⭐ %ld · 🍴 %ld", (long)mod.endorsements, (long)mod.downloads];
    } else if (mod.source == LCMHWorkshopSourceModrinth) {
        self.metaLabel.text = [NSString stringWithFormat:@"🧩 ❤️ %ld · ⬇️ %ld", (long)mod.endorsements, (long)mod.downloads];
    } else if (mod.source == LCMHWorkshopSourceSteamWorkshop) {
        self.metaLabel.text = [NSString stringWithFormat:@"🎮 ⭐ %ld · 📥 %ld", (long)mod.endorsements, (long)mod.downloads];
    } else {
        self.metaLabel.text = [NSString stringWithFormat:@"👍 %ld · ⬇️ %ld", (long)mod.endorsements, (long)mod.downloads];
    }

    self.badgeLabel.hidden = NO;
    self.badgeLabel.text = [NSString stringWithFormat:@"  %@  ", mod.compatBadgeText.length ? mod.compatBadgeText : @"需确认"];
    if (mod.compatLevel == LCMHCompatIncompatible) {
        self.badgeLabel.backgroundColor = [UIColor.systemRedColor colorWithAlphaComponent:0.90];
    } else if (mod.compatLevel == LCMHCompatLikelyCompatible) {
        self.badgeLabel.backgroundColor = [UIColor.systemGreenColor colorWithAlphaComponent:0.88];
    } else {
        self.badgeLabel.backgroundColor = [UIColor.systemOrangeColor colorWithAlphaComponent:0.86];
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

#pragma mark - Full-Screen Mod Cover Image Preview (Pinch-to-Zoom)

@interface LCMHImagePreviewVC : UIViewController <UIScrollViewDelegate>
@property (nonatomic, strong) UIImage *previewImage;
@property (nonatomic, copy) NSString *modTitle;
@property (nonatomic, copy, nullable) NSString *modSubtitle;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIImageView *imageView;
- (instancetype)initWithImage:(UIImage *)image title:(NSString *)title subtitle:(nullable NSString *)subtitle;
@end

@implementation LCMHImagePreviewVC

- (instancetype)initWithImage:(UIImage *)image title:(NSString *)title subtitle:(nullable NSString *)subtitle {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _previewImage = image;
        _modTitle = title ?: @"Mod 预览";
        _modSubtitle = subtitle;
        self.modalPresentationStyle = UIModalPresentationOverFullScreen;
        self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:0.92];

    self.scrollView = [UIScrollView new];
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView.delegate = self;
    self.scrollView.minimumZoomScale = 1.0;
    self.scrollView.maximumZoomScale = 4.0;
    self.scrollView.showsHorizontalScrollIndicator = NO;
    self.scrollView.showsVerticalScrollIndicator = NO;
    [self.view addSubview:self.scrollView];

    self.imageView = [[UIImageView alloc] initWithImage:self.previewImage];
    self.imageView.translatesAutoresizingMaskIntoConstraints = NO;
    self.imageView.contentMode = UIViewContentModeScaleAspectFit;
    self.imageView.userInteractionEnabled = YES;
    [self.scrollView addSubview:self.imageView];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [closeBtn setImage:[UIImage systemImageNamed:@"xmark.circle.fill"] forState:UIControlStateNormal];
    closeBtn.tintColor = [UIColor.whiteColor colorWithAlphaComponent:0.9];
    closeBtn.transform = CGAffineTransformMakeScale(1.35, 1.35);
    [closeBtn addTarget:self action:@selector(closeTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:closeBtn];

    UIView *infoBar = [UIView new];
    infoBar.translatesAutoresizingMaskIntoConstraints = NO;
    infoBar.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:0.65];
    infoBar.layer.cornerRadius = 14;
    infoBar.layer.masksToBounds = YES;
    [self.view addSubview:infoBar];

    UILabel *tLbl = [UILabel new];
    tLbl.translatesAutoresizingMaskIntoConstraints = NO;
    tLbl.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
    tLbl.textColor = UIColor.whiteColor;
    tLbl.numberOfLines = 2;
    tLbl.text = self.modTitle;
    [infoBar addSubview:tLbl];

    UILabel *sLbl = [UILabel new];
    sLbl.translatesAutoresizingMaskIntoConstraints = NO;
    sLbl.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
    sLbl.textColor = [UIColor.whiteColor colorWithAlphaComponent:0.78];
    sLbl.numberOfLines = 2;
    sLbl.text = self.modSubtitle.length ? self.modSubtitle : @"双指可缩放，轻点空白处关闭预览";
    [infoBar addSubview:sLbl];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(closeTapped)];
    [self.scrollView addGestureRecognizer:tap];

    [NSLayoutConstraint activateConstraints:@[
        [self.scrollView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [self.imageView.centerXAnchor constraintEqualToAnchor:self.scrollView.centerXAnchor],
        [self.imageView.centerYAnchor constraintEqualToAnchor:self.scrollView.centerYAnchor],
        [self.imageView.widthAnchor constraintEqualToAnchor:self.scrollView.widthAnchor constant:-20],
        [self.imageView.heightAnchor constraintEqualToAnchor:self.scrollView.heightAnchor constant:-160],

        [closeBtn.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:16],
        [closeBtn.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-20],
        [closeBtn.widthAnchor constraintEqualToConstant:36],
        [closeBtn.heightAnchor constraintEqualToConstant:36],

        [infoBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [infoBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [infoBar.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-14],

        [tLbl.topAnchor constraintEqualToAnchor:infoBar.topAnchor constant:10],
        [tLbl.leadingAnchor constraintEqualToAnchor:infoBar.leadingAnchor constant:12],
        [tLbl.trailingAnchor constraintEqualToAnchor:infoBar.trailingAnchor constant:-12],

        [sLbl.topAnchor constraintEqualToAnchor:tLbl.bottomAnchor constant:4],
        [sLbl.leadingAnchor constraintEqualToAnchor:infoBar.leadingAnchor constant:12],
        [sLbl.trailingAnchor constraintEqualToAnchor:infoBar.trailingAnchor constant:-12],
        [sLbl.bottomAnchor constraintEqualToAnchor:infoBar.bottomAnchor constant:-10],
    ]];
}

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView {
    return self.imageView;
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end

#pragma mark - Installed Mod Table Cell (With Cover Thumbnail + Tap-to-Preview)

@interface LCMHInstalledModCell : UITableViewCell
@property (nonatomic, strong) UIImageView *thumbView;
@property (nonatomic, strong) UIImageView *placeholderIcon;
@property (nonatomic, strong) UILabel *modTitleLabel;
@property (nonatomic, strong) UILabel *modDetailLabel;
@property (nonatomic, strong) UISwitch *enableSwitch;
@property (nonatomic, copy, nullable) NSString *currentModId;
@property (nonatomic, copy, nullable) void (^onToggleSwitch)(UISwitch *sw);
@property (nonatomic, copy, nullable) void (^onTapThumbnail)(UIImage * _Nullable image);
- (void)applyPreviewImage:(nullable UIImage *)image;
@end

@implementation LCMHInstalledModCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(nullable NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.clipsToBounds = YES;
        self.contentView.clipsToBounds = YES;

        self.thumbView = [UIImageView new];
        self.thumbView.translatesAutoresizingMaskIntoConstraints = NO;
        self.thumbView.contentMode = UIViewContentModeScaleAspectFill;
        self.thumbView.clipsToBounds = YES;
        self.thumbView.layer.cornerRadius = 10;
        self.thumbView.layer.borderWidth = 0.6;
        self.thumbView.layer.borderColor = [UIColor.separatorColor colorWithAlphaComponent:0.4].CGColor;
        self.thumbView.backgroundColor = [UIColor.systemTealColor colorWithAlphaComponent:0.12];
        self.thumbView.userInteractionEnabled = YES;
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(thumbTapped)];
        [self.thumbView addGestureRecognizer:tap];
        [self.contentView addSubview:self.thumbView];

        self.placeholderIcon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"shippingbox.fill"]];
        self.placeholderIcon.translatesAutoresizingMaskIntoConstraints = NO;
        self.placeholderIcon.tintColor = [UIColor.systemTealColor colorWithAlphaComponent:0.75];
        self.placeholderIcon.contentMode = UIViewContentModeScaleAspectFit;
        [self.thumbView addSubview:self.placeholderIcon];

        self.modTitleLabel = [UILabel new];
        self.modTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        self.modTitleLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightSemibold];
        self.modTitleLabel.textColor = UIColor.labelColor;
        self.modTitleLabel.numberOfLines = 2;
        self.modTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.modTitleLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [self.modTitleLabel setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [self.modTitleLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
        [self.contentView addSubview:self.modTitleLabel];

        self.modDetailLabel = [UILabel new];
        self.modDetailLabel.translatesAutoresizingMaskIntoConstraints = NO;
        self.modDetailLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
        self.modDetailLabel.textColor = UIColor.secondaryLabelColor;
        self.modDetailLabel.numberOfLines = 2;
        self.modDetailLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.modDetailLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [self.modDetailLabel setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
        [self.modDetailLabel setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
        [self.contentView addSubview:self.modDetailLabel];

        // Use UITableViewCell.accessoryView for the toggle switch so UIKit strictly right-aligns
        // every row's switch into one uniform column regardless of long CJK/English titles or iOS 26/27 switch sizing.
        self.enableSwitch = [UISwitch new];
        self.enableSwitch.onTintColor = UIColor.systemTealColor;
        [self.enableSwitch sizeToFit];
        [self.enableSwitch addTarget:self action:@selector(switchValueChanged:) forControlEvents:UIControlEventValueChanged];
        self.accessoryView = self.enableSwitch;

        NSLayoutConstraint *detailBottom = [self.modDetailLabel.bottomAnchor constraintLessThanOrEqualToAnchor:self.contentView.bottomAnchor constant:-10];
        detailBottom.priority = UILayoutPriorityRequired;
        NSLayoutConstraint *detailBottomPref = [self.modDetailLabel.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-10];
        detailBottomPref.priority = UILayoutPriorityDefaultHigh;

        [NSLayoutConstraint activateConstraints:@[
            [self.thumbView.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:14],
            [self.thumbView.centerYAnchor constraintEqualToAnchor:self.contentView.centerYAnchor],
            [self.thumbView.widthAnchor constraintEqualToConstant:72],
            [self.thumbView.heightAnchor constraintEqualToConstant:52],
            [self.thumbView.topAnchor constraintGreaterThanOrEqualToAnchor:self.contentView.topAnchor constant:10],
            [self.thumbView.bottomAnchor constraintLessThanOrEqualToAnchor:self.contentView.bottomAnchor constant:-10],

            [self.placeholderIcon.centerXAnchor constraintEqualToAnchor:self.thumbView.centerXAnchor],
            [self.placeholderIcon.centerYAnchor constraintEqualToAnchor:self.thumbView.centerYAnchor],
            [self.placeholderIcon.widthAnchor constraintEqualToConstant:24],
            [self.placeholderIcon.heightAnchor constraintEqualToConstant:24],

            [self.modTitleLabel.topAnchor constraintEqualToAnchor:self.contentView.topAnchor constant:10],
            [self.modTitleLabel.leadingAnchor constraintEqualToAnchor:self.thumbView.trailingAnchor constant:12],
            [self.modTitleLabel.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-8],

            [self.modDetailLabel.topAnchor constraintEqualToAnchor:self.modTitleLabel.bottomAnchor constant:3],
            [self.modDetailLabel.leadingAnchor constraintEqualToAnchor:self.modTitleLabel.leadingAnchor],
            [self.modDetailLabel.trailingAnchor constraintEqualToAnchor:self.modTitleLabel.trailingAnchor],
            detailBottom,
            detailBottomPref,
        ]];
    }
    return self;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.currentModId = nil;
    self.onToggleSwitch = nil;
    self.onTapThumbnail = nil;
    [self applyPreviewImage:nil];
}

- (void)applyPreviewImage:(nullable UIImage *)image {
    self.thumbView.image = image;
    self.placeholderIcon.hidden = (image != nil);
}

- (void)switchValueChanged:(UISwitch *)sender {
    if (self.onToggleSwitch) self.onToggleSwitch(sender);
}

- (void)thumbTapped {
    if (self.onTapThumbnail) self.onTapThumbnail(self.thumbView.image);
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

// Tab 1: Multi-Site Workshop (NexusMods | GameBanana | Steam Workshop | Open Direct APIs | All Web Portals)
@property (nonatomic, strong) UIView *workshopContainer;
@property (nonatomic, strong) UISegmentedControl *siteSourceControl;
@property (nonatomic, assign) LCMHWorkshopSource openDirectSubSource; // GitHub / Thunderstore / Modrinth
@property (nonatomic, strong) UIButton *siteGameButton;
@property (nonatomic, strong) UIView *steamNoticeBar;
@property (nonatomic, strong) UILabel *steamNoticeLabel;
@property (nonatomic, strong) UIButton *steamAccountButton;
@property (nonatomic, strong) NSLayoutConstraint *steamNoticeHeightConstraint;
@property (nonatomic, strong) NSLayoutConstraint *steamNoticeTopConstraint;
@property (nonatomic, strong) UISearchBar *workshopSearchBar;
@property (nonatomic, strong) UISegmentedControl *sortControl;
@property (nonatomic, strong) UIButton *compatFilterButton;
@property (nonatomic, assign) BOOL hideIncompatibleMods;

@property (nonatomic, strong) UICollectionView *workshopCollection;
@property (nonatomic, strong) UITableView *portalsTable;
@property (nonatomic, strong) UILabel *workshopStatusLabel;
@property (nonatomic, strong) NSMutableArray<LCMHNexusModItem *> *allWorkshopMods;
@property (nonatomic, strong) NSArray<LCMHNexusModItem *> *displayedWorkshopMods;
@property (nonatomic, assign) NSInteger workshopTotalCount;
@property (nonatomic, assign) NSInteger gbCurrentPage;
@property (nonatomic, assign) BOOL gbHasMore;
@property (nonatomic, assign) BOOL workshopLoading;
@property (nonatomic, copy, nullable) NSString *loadedWorkshopKey;

// Tab 2: Settings
@property (nonatomic, strong) UIView *settingsContainer;
@property (nonatomic, strong) UITableView *settingsTable;

@property (nonatomic, strong) NSCache<NSString *, UIImage *> *installedPreviewCache;
@property (nonatomic, strong) NSMutableSet<NSString *> *backfilledPreviewModIds;
@property (nonatomic, strong, nullable) UIAlertController *busyAlert;
@end

@implementation LCMHHubViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.allWorkshopMods = [NSMutableArray array];
    self.displayedWorkshopMods = @[];
    self.openDirectSubSource = LCMHWorkshopSourceGitHub;
    self.installedPreviewCache = [NSCache new];
    self.installedPreviewCache.countLimit = 80;
    self.backfilledPreviewModIds = [NSMutableSet set];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(onModsChanged:) name:LCMHModsDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(onSettingsChanged:) name:LCMHSettingsDidChangeNotification object:nil];

    self.games = [LCMHHostBridge scanInstalledGames];
    self.selectedGame = self.games.firstObject;

    [self setupNavigationBar];
    [self setupTabsAndContainers];
    [self refreshInstalledMods];
    [self switchToTabIndex:0];
    if (self.selectedGame) {
        [[LCMHModManager sharedManager] syncExternalModsForGame:self.selectedGame completion:nil];
    }
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if ((self.isBeingDismissed || self.navigationController.isBeingDismissed) && self.onDismiss) {
        void (^cb)(void) = self.onDismiss;
        self.onDismiss = nil;
        cb();
    }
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
    UIAction *importFile = [UIAction actionWithTitle:@"导入压缩包 / Mod (.zip/.rar/.7z/.pak/.nro/.txt)"
                                               image:[UIImage systemImageNamed:@"doc.zipper"]
                                          identifier:nil
                                             handler:^(__kindof UIAction *action) {
        [weakSelf openDocumentPickerForFolders:NO];
    }];
    UIAction *importFolder = [UIAction actionWithTitle:@"导入已解压文件夹"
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
    UIAction *syncExtMods = [UIAction actionWithTitle:@"同步游戏内已装 Mod（星露谷 / StS2 等）"
                                                image:[UIImage systemImageNamed:@"arrow.triangle.2.circlepath"]
                                           identifier:nil
                                              handler:^(__kindof UIAction *action) {
        if (!weakSelf.selectedGame) return;
        [[LCMHModManager sharedManager] syncExternalModsForGame:weakSelf.selectedGame completion:^(NSUInteger adopted, NSUInteger updated) {
            [weakSelf refreshInstalledMods];
            [weakSelf rebuildGamePickerMenu];
            NSString *msg = (adopted > 0 || updated > 0)
                ? [NSString stringWithFormat:@"已完成双向同步：新识别 %lu 个游戏内 Mod，状态同步 %lu 项。", (unsigned long)adopted, (unsigned long)updated]
                : @"当前游戏 Mod 目录已与 LCModHub 完全同步，无需新增项。";
            [weakSelf showAlertTitle:@"双向同步完成" message:msg];
        }];
    }];
    return [UIMenu menuWithTitle:@"导入与文件（内置 ZIP/RAR/7Z 解压）" children:@[importFile, importFolder, syncExtMods, openModsDir]];
}

- (void)rebuildGamePickerMenu {
    if (!self.selectedGame) {
        [self.gamePickerButton setTitle:@"未发现已装游戏" forState:UIControlStateNormal];
        return;
    }
    [self.gamePickerButton setTitle:[NSString stringWithFormat:@"%@ ▾", self.selectedGame.displayName] forState:UIControlStateNormal];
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
            // Auto-select GameBanana when switching to MHGU (since MHGU mods live on GameBanana!)
            if ([[LCMHModManager sharedManager] effectiveAdapterForGame:g] == LCMHModAdapterMHGU &&
                [[LCMHModManager sharedManager] effectiveNexusDomainForGame:g].length == 0) {
                weakSelf.siteSourceControl.selectedSegmentIndex = LCMHWorkshopSourceGameBanana;
            }
            [weakSelf rebuildGamePickerMenu];
            [weakSelf refreshInstalledMods];
            [weakSelf refreshWorkshopForCurrentGameIfNeeded:YES];
            [weakSelf.settingsTable reloadData];
            [[LCMHModManager sharedManager] syncExternalModsForGame:g completion:nil];
        }];
        if (@available(iOS 15.0, *)) act.subtitle = sub;
        act.state = [g.gameKey isEqualToString:self.selectedGame.gameKey] ? UIMenuElementStateOn : UIMenuElementStateOff;
        [actions addObject:act];
    }
    self.gamePickerButton.menu = [UIMenu menuWithTitle:@"选择目标游戏" children:actions];
}

- (void)setupTabsAndContainers {
    self.tabControl = [[UISegmentedControl alloc] initWithItems:@[@"已装 Mod", @"Mod 工坊", @"设置与适配"]];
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

    // Tab 1: Multi-Site Workshop
    self.workshopContainer = [UIView new];
    self.workshopContainer.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.workshopContainer];

    self.siteSourceControl = [[UISegmentedControl alloc] initWithItems:@[@"N网", @"香蕉网", @"Steam工坊", @"开源直下", @"全网站点"]];
    self.siteSourceControl.translatesAutoresizingMaskIntoConstraints = NO;
    self.siteSourceControl.selectedSegmentIndex = 0;
    [self.siteSourceControl setTitleTextAttributes:@{NSFontAttributeName: [UIFont systemFontOfSize:11.5 weight:UIFontWeightSemibold]} forState:UIControlStateNormal];
    [self.siteSourceControl addTarget:self action:@selector(siteSourceChanged) forControlEvents:UIControlEventValueChanged];
    [self.workshopContainer addSubview:self.siteSourceControl];

    self.siteGameButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.siteGameButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.siteGameButton.titleLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
    self.siteGameButton.backgroundColor = [UIColor.systemTealColor colorWithAlphaComponent:0.15];
    self.siteGameButton.tintColor = UIColor.systemTealColor;
    self.siteGameButton.layer.cornerRadius = 10;
    self.siteGameButton.contentEdgeInsets = UIEdgeInsetsMake(6, 10, 6, 10);
    [self.siteGameButton addTarget:self action:@selector(pickSiteGameTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.workshopContainer addSubview:self.siteGameButton];

    self.steamNoticeBar = [UIView new];
    self.steamNoticeBar.translatesAutoresizingMaskIntoConstraints = NO;
    self.steamNoticeBar.layer.cornerRadius = 10;
    self.steamNoticeBar.layer.borderWidth = 0.7;
    self.steamNoticeBar.clipsToBounds = YES;
    self.steamNoticeBar.hidden = YES;
    [self.workshopContainer addSubview:self.steamNoticeBar];

    self.steamNoticeLabel = [UILabel new];
    self.steamNoticeLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.steamNoticeLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    self.steamNoticeLabel.numberOfLines = 2;
    [self.steamNoticeBar addSubview:self.steamNoticeLabel];

    self.steamAccountButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.steamAccountButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.steamAccountButton.titleLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightBold];
    self.steamAccountButton.backgroundColor = UIColor.systemBlueColor;
    self.steamAccountButton.tintColor = UIColor.whiteColor;
    self.steamAccountButton.layer.cornerRadius = 8;
    self.steamAccountButton.contentEdgeInsets = UIEdgeInsetsMake(5, 10, 5, 10);
    [self.steamAccountButton addTarget:self action:@selector(openSteamAuthTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.steamNoticeBar addSubview:self.steamAccountButton];

    self.workshopSearchBar = [UISearchBar new];
    self.workshopSearchBar.translatesAutoresizingMaskIntoConstraints = NO;
    self.workshopSearchBar.placeholder = @"搜索 Mod（英文关键词，如 armor / hd / skin）";
    self.workshopSearchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.workshopSearchBar.delegate = self;
    [self.workshopContainer addSubview:self.workshopSearchBar];

    self.sortControl = [[UISegmentedControl alloc] initWithItems:@[@"最多推荐", @"最多下载", @"最新"]];
    self.sortControl.translatesAutoresizingMaskIntoConstraints = NO;
    self.sortControl.selectedSegmentIndex = 0;
    [self.sortControl addTarget:self action:@selector(workshopSortChanged) forControlEvents:UIControlEventValueChanged];
    [self.workshopContainer addSubview:self.sortControl];

    self.compatFilterButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.compatFilterButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.compatFilterButton.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightBold];
    self.compatFilterButton.layer.cornerRadius = 8;
    self.compatFilterButton.contentEdgeInsets = UIEdgeInsetsMake(5, 10, 5, 10);
    [self.compatFilterButton addTarget:self action:@selector(toggleCompatFilterTapped) forControlEvents:UIControlEventTouchUpInside];
    [self updateCompatFilterButtonStyle];
    [self.workshopContainer addSubview:self.compatFilterButton];

    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.minimumInteritemSpacing = 12;
    layout.minimumLineSpacing = 12;
    layout.sectionInset = UIEdgeInsetsMake(8, 14, 24, 14);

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

    // Third sub-tab: Mainstream Mod Web Portals table
    self.portalsTable = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.portalsTable.translatesAutoresizingMaskIntoConstraints = NO;
    self.portalsTable.dataSource = self;
    self.portalsTable.delegate = self;
    self.portalsTable.hidden = YES;
    [self.workshopContainer addSubview:self.portalsTable];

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

        [self.siteSourceControl.topAnchor constraintEqualToAnchor:self.workshopContainer.topAnchor constant:2],
        [self.siteSourceControl.leadingAnchor constraintEqualToAnchor:self.workshopContainer.leadingAnchor constant:14],
        [self.siteSourceControl.trailingAnchor constraintEqualToAnchor:self.workshopContainer.trailingAnchor constant:-14],

        [self.siteGameButton.topAnchor constraintEqualToAnchor:self.siteSourceControl.bottomAnchor constant:6],
        [self.siteGameButton.leadingAnchor constraintEqualToAnchor:self.workshopContainer.leadingAnchor constant:14],
        [self.siteGameButton.trailingAnchor constraintEqualToAnchor:self.workshopContainer.trailingAnchor constant:-14],

        (self.steamNoticeTopConstraint = [self.steamNoticeBar.topAnchor constraintEqualToAnchor:self.siteGameButton.bottomAnchor constant:0]),
        [self.steamNoticeBar.leadingAnchor constraintEqualToAnchor:self.workshopContainer.leadingAnchor constant:14],
        [self.steamNoticeBar.trailingAnchor constraintEqualToAnchor:self.workshopContainer.trailingAnchor constant:-14],
        (self.steamNoticeHeightConstraint = [self.steamNoticeBar.heightAnchor constraintEqualToConstant:0]),

        [self.steamNoticeLabel.leadingAnchor constraintEqualToAnchor:self.steamNoticeBar.leadingAnchor constant:10],
        [self.steamNoticeLabel.centerYAnchor constraintEqualToAnchor:self.steamNoticeBar.centerYAnchor],
        [self.steamNoticeLabel.trailingAnchor constraintLessThanOrEqualToAnchor:self.steamAccountButton.leadingAnchor constant:-8],

        [self.steamAccountButton.trailingAnchor constraintEqualToAnchor:self.steamNoticeBar.trailingAnchor constant:-8],
        [self.steamAccountButton.centerYAnchor constraintEqualToAnchor:self.steamNoticeBar.centerYAnchor],
        [self.steamAccountButton.widthAnchor constraintGreaterThanOrEqualToConstant:72],

        [self.workshopSearchBar.topAnchor constraintEqualToAnchor:self.steamNoticeBar.bottomAnchor constant:2],
        [self.workshopSearchBar.leadingAnchor constraintEqualToAnchor:self.workshopContainer.leadingAnchor constant:8],
        [self.workshopSearchBar.trailingAnchor constraintEqualToAnchor:self.workshopContainer.trailingAnchor constant:-8],

        [self.sortControl.topAnchor constraintEqualToAnchor:self.workshopSearchBar.bottomAnchor constant:2],
        [self.sortControl.leadingAnchor constraintEqualToAnchor:self.workshopContainer.leadingAnchor constant:14],

        [self.compatFilterButton.centerYAnchor constraintEqualToAnchor:self.sortControl.centerYAnchor],
        [self.compatFilterButton.leadingAnchor constraintEqualToAnchor:self.sortControl.trailingAnchor constant:8],
        [self.compatFilterButton.trailingAnchor constraintEqualToAnchor:self.workshopContainer.trailingAnchor constant:-14],
        [self.compatFilterButton.widthAnchor constraintEqualToConstant:104],

        [self.workshopCollection.topAnchor constraintEqualToAnchor:self.sortControl.bottomAnchor constant:6],
        [self.workshopCollection.leadingAnchor constraintEqualToAnchor:self.workshopContainer.leadingAnchor],
        [self.workshopCollection.trailingAnchor constraintEqualToAnchor:self.workshopContainer.trailingAnchor],
        [self.workshopCollection.bottomAnchor constraintEqualToAnchor:self.workshopContainer.bottomAnchor],

        [self.portalsTable.topAnchor constraintEqualToAnchor:self.siteSourceControl.bottomAnchor constant:6],
        [self.portalsTable.leadingAnchor constraintEqualToAnchor:self.workshopContainer.leadingAnchor],
        [self.portalsTable.trailingAnchor constraintEqualToAnchor:self.workshopContainer.trailingAnchor],
        [self.portalsTable.bottomAnchor constraintEqualToAnchor:self.workshopContainer.bottomAnchor],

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
    __weak typeof(self) weakSelf = self;
    [self dismissViewControllerAnimated:YES completion:^{
        if (weakSelf.onDismiss) {
            void (^cb)(void) = weakSelf.onDismiss;
            weakSelf.onDismiss = nil;
            cb();
        }
    }];
}
- (void)tabChanged:(UISegmentedControl *)sender { [self switchToTabIndex:sender.selectedSegmentIndex]; }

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
    [self updateSteamNoticeBar];
    [self.settingsTable reloadData];
    if (self.tabControl.selectedSegmentIndex == 1) {
        [self refreshWorkshopForCurrentGameIfNeeded:YES];
    }
}

- (void)refreshInstalledMods {
    self.installedMods = self.selectedGame ? [[LCMHModManager sharedManager] modsForGameKey:self.selectedGame.gameKey] : @[];
    [self.installedTable reloadData];
}

#pragma mark - Multi-Site Workshop Logic

- (LCMHWorkshopSource)currentSiteSource {
    NSInteger seg = self.siteSourceControl.selectedSegmentIndex;
    if (seg == 0) return LCMHWorkshopSourceNexus;
    if (seg == 1) return LCMHWorkshopSourceGameBanana;
    if (seg == 2) return LCMHWorkshopSourceSteamWorkshop;
    if (seg == 3) return self.openDirectSubSource;
    return LCMHWorkshopSourceWebPortals;
}

- (void)updateSteamNoticeBar {
    BOOL isSteam = ([self currentSiteSource] == LCMHWorkshopSourceSteamWorkshop);
    self.steamNoticeBar.hidden = !isSteam;
    self.steamNoticeTopConstraint.constant = isSteam ? 6.0 : 0.0;
    self.steamNoticeHeightConstraint.constant = isSteam ? 42.0 : 0.0;
    if (!isSteam) return;

    LCMHSteamAccountInfo *acc = [[LCMHSteamWorkshopClient sharedClient] currentAccount];
    if (acc) {
        self.steamNoticeBar.backgroundColor = [UIColor.systemGreenColor colorWithAlphaComponent:0.12];
        self.steamNoticeBar.layer.borderColor = [UIColor.systemGreenColor colorWithAlphaComponent:0.35].CGColor;
        self.steamNoticeLabel.textColor = UIColor.systemGreenColor;
        self.steamNoticeLabel.text = [NSString stringWithFormat:@"✅ 已登录 Steam：%@ · 仅已购正版游戏可下载", acc.accountName];
        [self.steamAccountButton setTitle:@"切换/退出" forState:UIControlStateNormal];
        self.steamAccountButton.backgroundColor = [UIColor.systemGreenColor colorWithAlphaComponent:0.85];
    } else {
        self.steamNoticeBar.backgroundColor = [UIColor.systemOrangeColor colorWithAlphaComponent:0.13];
        self.steamNoticeBar.layer.borderColor = [UIColor.systemOrangeColor colorWithAlphaComponent:0.4].CGColor;
        self.steamNoticeLabel.textColor = UIColor.systemOrangeColor;
        self.steamNoticeLabel.text = @"⚠️ 未登录 Steam · 无对应正版游戏账号将无法下载";
        [self.steamAccountButton setTitle:@"登录 Steam" forState:UIControlStateNormal];
        self.steamAccountButton.backgroundColor = UIColor.systemBlueColor;
    }
}

- (void)openSteamAuthTapped {
    LCMHSteamAuthVC *vc = [LCMHSteamAuthVC new];
    __weak typeof(self) weakSelf = self;
    vc.onAuthStateChanged = ^(LCMHSteamAccountInfo *account) {
        [weakSelf updateSteamNoticeBar];
        [weakSelf.settingsTable reloadData];
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)siteSourceChanged {
    LCMHWorkshopSource src = [self currentSiteSource];
    BOOL isPortals = (src == LCMHWorkshopSourceWebPortals);
    self.portalsTable.hidden = !isPortals;
    self.siteGameButton.hidden = isPortals;
    self.workshopSearchBar.hidden = isPortals;
    self.sortControl.hidden = isPortals;
    self.compatFilterButton.hidden = isPortals;
    self.workshopCollection.hidden = isPortals;
    self.workshopSearchBar.placeholder = (src == LCMHWorkshopSourceSteamWorkshop)
        ? @"搜索 Steam 工坊（或粘贴工坊 ID / 链接）"
        : @"搜索 Mod（英文关键词，如 armor / hd / skin）";
    [self updateSteamNoticeBar];
    if (isPortals) {
        self.workshopStatusLabel.hidden = YES;
        [self.portalsTable reloadData];
    } else {
        [self refreshWorkshopForCurrentGameIfNeeded:YES];
    }
}

- (void)updateCompatFilterButtonStyle {
    if (self.hideIncompatibleMods) {
        [self.compatFilterButton setTitle:@"🟢 隐藏不可用" forState:UIControlStateNormal];
        self.compatFilterButton.backgroundColor = [UIColor.systemGreenColor colorWithAlphaComponent:0.22];
        self.compatFilterButton.tintColor = UIColor.systemGreenColor;
    } else {
        [self.compatFilterButton setTitle:@"全部显示 ▾" forState:UIControlStateNormal];
        self.compatFilterButton.backgroundColor = [UIColor.secondarySystemFillColor colorWithAlphaComponent:0.9];
        self.compatFilterButton.tintColor = UIColor.labelColor;
    }
}

- (void)toggleCompatFilterTapped {
    self.hideIncompatibleMods = !self.hideIncompatibleMods;
    [self updateCompatFilterButtonStyle];
    [self applyWorkshopFilterAndReload];
}

- (void)applyWorkshopFilterAndReload {
    if (!self.hideIncompatibleMods) {
        self.displayedWorkshopMods = [self.allWorkshopMods copy];
    } else {
        NSMutableArray *filtered = [NSMutableArray array];
        for (LCMHNexusModItem *m in self.allWorkshopMods) {
            if (m.compatLevel != LCMHCompatIncompatible) [filtered addObject:m];
        }
        self.displayedWorkshopMods = filtered;
    }
    if (!self.workshopLoading && self.allWorkshopMods.count > 0 && self.displayedWorkshopMods.count == 0) {
        self.workshopStatusLabel.hidden = NO;
        self.workshopStatusLabel.text = @"当前页全部为 PC 专属不可用 Mod（已自动过滤）。\n可尝试搜索 armor / skin / weapon 或关闭「隐藏不可用」查看原因。";
    } else if (self.displayedWorkshopMods.count > 0) {
        self.workshopStatusLabel.hidden = YES;
    }
    [self.workshopCollection reloadData];
}

- (void)updateSiteGameBanner {
    if (!self.selectedGame) {
        [self.siteGameButton setTitle:@"点击搜索并绑定游戏 ▾" forState:UIControlStateNormal];
        return;
    }
    LCMHModManager *mgr = [LCMHModManager sharedManager];
    LCMHWorkshopSource src = [self currentSiteSource];
    if (src == LCMHWorkshopSourceGameBanana) {
        NSInteger gbId = [mgr effectiveGameBananaIdForGame:self.selectedGame];
        NSString *gbName = [mgr effectiveGameBananaNameForGame:self.selectedGame];
        if (gbId > 0) {
            [self.siteGameButton setTitle:[NSString stringWithFormat:@"🍌 香蕉网：%@ (ID %ld) · 切换/全站搜", gbName.length ? gbName : @"已绑定", (long)gbId]
                                 forState:UIControlStateNormal];
        } else {
            [self.siteGameButton setTitle:@"🍌 未绑定香蕉网分区 · 点击全站搜索绑定（免登录直链）"
                                 forState:UIControlStateNormal];
        }
    } else if (src == LCMHWorkshopSourceGitHub) {
        NSString *qName = [mgr effectiveNexusGameNameForGame:self.selectedGame] ?: self.selectedGame.displayName;
        [self.siteGameButton setTitle:[NSString stringWithFormat:@"🐙 GitHub Releases (%@) · 点击切换 TS / Modrinth ▾", qName]
                             forState:UIControlStateNormal];
    } else if (src == LCMHWorkshopSourceThunderstore) {
        NSString *slug = [mgr effectiveThunderstoreSlugForGame:self.selectedGame];
        NSString *tsName = [mgr effectiveThunderstoreNameForGame:self.selectedGame];
        if (slug.length > 0) {
            [self.siteGameButton setTitle:[NSString stringWithFormat:@"⚡ Thunderstore：%@ · 切换专区 / 切源 ▾", tsName.length ? tsName : slug]
                                 forState:UIControlStateNormal];
        } else {
            [self.siteGameButton setTitle:@"⚡ Thunderstore：点击选专区或切 GitHub / Modrinth ▾"
                                 forState:UIControlStateNormal];
        }
    } else if (src == LCMHWorkshopSourceSteamWorkshop) {
        NSInteger appId = [mgr effectiveSteamAppIdForGame:self.selectedGame];
        NSString *sName = [mgr effectiveSteamGameNameForGame:self.selectedGame];
        BOOL hasWS = [mgr effectiveHasSteamWorkshopForGame:self.selectedGame];
        if (hasWS && appId > 0) {
            [self.siteGameButton setTitle:[NSString stringWithFormat:@"🎮 Steam 工坊：%@ (AppID %ld) · 切换/全站搜", sName.length ? sName : @"已绑定", (long)appId]
                                 forState:UIControlStateNormal];
        } else if (appId > 0) {
            [self.siteGameButton setTitle:[NSString stringWithFormat:@"🎮 %@ (AppID %ld · 暂无工坊) · 点击手动指定", sName.length ? sName : self.selectedGame.displayName, (long)appId]
                                 forState:UIControlStateNormal];
        } else {
            [self.siteGameButton setTitle:@"🎮 未绑定 Steam 创意工坊 · 点击搜游戏或输 AppID"
                                 forState:UIControlStateNormal];
        }
    } else if (src == LCMHWorkshopSourceModrinth) {
        [self.siteGameButton setTitle:@"🧩 Modrinth（免登录直链）· 点击切 GitHub / Thunderstore ▾"
                             forState:UIControlStateNormal];
    } else {
        NSString *dom = [mgr effectiveNexusDomainForGame:self.selectedGame];
        NSString *name = [mgr effectiveNexusGameNameForGame:self.selectedGame];
        if (dom.length > 0) {
            [self.siteGameButton setTitle:[NSString stringWithFormat:@"🌐 N网：%@ (%@) · 切换/全站搜", name.length ? name : dom, dom]
                                 forState:UIControlStateNormal];
        } else {
            [self.siteGameButton setTitle:@"🌐 未绑定 N网分区 · 点击全站搜索绑定（3000+ 款游戏）"
                                 forState:UIControlStateNormal];
        }
    }
}

- (void)refreshWorkshopForCurrentGameIfNeeded:(BOOL)force {
    if ([self currentSiteSource] == LCMHWorkshopSourceWebPortals) return;
    [self updateSiteGameBanner];
    [self updateSteamNoticeBar];
    if (!self.selectedGame) return;

    LCMHModManager *mgr = [LCMHModManager sharedManager];
    LCMHWorkshopSource src = [self currentSiteSource];
    NSString *key = nil;
    if (src == LCMHWorkshopSourceSteamWorkshop) {
        BOOL hasWS = [mgr effectiveHasSteamWorkshopForGame:self.selectedGame];
        NSInteger appId = [mgr effectiveSteamAppIdForGame:self.selectedGame];
        if (!hasWS || appId <= 0) {
            [self.allWorkshopMods removeAllObjects];
            self.displayedWorkshopMods = @[];
            self.loadedWorkshopKey = nil;
            self.workshopStatusLabel.hidden = NO;
            self.workshopStatusLabel.text = [NSString stringWithFormat:
                @"「%@」当前在 Steam 上暂无开放的创意工坊（或尚未绑定 AppID）。\n\n"
                @"• 若该游戏有 Steam 创意工坊，请点上方按钮全站搜游戏名或输入 AppID；\n"
                @"• 无 Steam 工坊的游戏请切到「N网」/「香蕉网」/「开源直下」。\n\n"
                @"⚠️ 注：Steam 创意工坊下载需登录拥有对应正版游戏的 Steam 账号，没有对应正版账号无法下载。",
                self.selectedGame.displayName];
            [self.workshopCollection reloadData];
            return;
        }
        key = [NSString stringWithFormat:@"sw_%ld", (long)appId];
    } else if (src == LCMHWorkshopSourceGameBanana) {
        NSInteger gbId = [mgr effectiveGameBananaIdForGame:self.selectedGame];
        if (gbId <= 0) {
            [self.allWorkshopMods removeAllObjects];
            self.displayedWorkshopMods = @[];
            self.loadedWorkshopKey = nil;
            self.workshopStatusLabel.hidden = NO;
            self.workshopStatusLabel.text = @"当前游戏尚未绑定香蕉网 (GameBanana) 分区。\n点击上方按钮即可全站搜索绑定（支持免登录 1 键多线程直链下载）！";
            [self.workshopCollection reloadData];
            return;
        }
        key = [NSString stringWithFormat:@"gb_%ld", (long)gbId];
    } else if (src == LCMHWorkshopSourceThunderstore) {
        NSString *slug = [mgr effectiveThunderstoreSlugForGame:self.selectedGame];
        if (slug.length == 0) {
            [self.allWorkshopMods removeAllObjects];
            self.displayedWorkshopMods = @[];
            self.loadedWorkshopKey = nil;
            self.workshopStatusLabel.hidden = NO;
            self.workshopStatusLabel.text = @"Thunderstore 尚未选择游戏专区。\n点击上方按钮选择专区（如 Risk of Rain 2 / Valheim / Balatro），或切回 GitHub Releases！";
            [self.workshopCollection reloadData];
            return;
        }
        key = [NSString stringWithFormat:@"ts_%@", slug];
    } else if (src == LCMHWorkshopSourceGitHub) {
        key = [NSString stringWithFormat:@"gh_%@", self.selectedGame.gameKey];
    } else if (src == LCMHWorkshopSourceModrinth) {
        key = @"mr_all";
    } else {
        NSString *dom = [mgr effectiveNexusDomainForGame:self.selectedGame];
        if (dom.length == 0) {
            [self.allWorkshopMods removeAllObjects];
            self.displayedWorkshopMods = @[];
            self.loadedWorkshopKey = nil;
            self.workshopStatusLabel.hidden = NO;
            self.workshopStatusLabel.text = @"当前游戏尚未绑定 NexusMods 分区。\n点击上方按钮搜 N网全站，或切到「香蕉网」/「开源直下」/「全网站点」！";
            [self.workshopCollection reloadData];
            return;
        }
        key = [NSString stringWithFormat:@"nx_%@", dom];
    }

    if (!force && [self.loadedWorkshopKey isEqualToString:key] && self.allWorkshopMods.count > 0) return;
    self.loadedWorkshopKey = key;
    [self reloadWorkshopFromStart];
}

- (void)reloadWorkshopFromStart {
    [self.allWorkshopMods removeAllObjects];
    self.displayedWorkshopMods = @[];
    self.workshopTotalCount = 0;
    self.gbCurrentPage = 1;
    self.gbHasMore = NO;
    [self.workshopCollection reloadData];
    [self fetchWorkshopNextPageReset:YES];
}

- (void)fetchWorkshopNextPageReset:(BOOL)isFirstPage {
    if (self.workshopLoading || !self.selectedGame) return;
    LCMHModManager *mgr = [LCMHModManager sharedManager];
    LCMHModAdapterType ad = [mgr effectiveAdapterForGame:self.selectedGame];
    LCMHNexusSortMode sort = (LCMHNexusSortMode)self.sortControl.selectedSegmentIndex;
    NSString *kw = self.workshopSearchBar.text;
    LCMHWorkshopSource src = [self currentSiteSource];

    self.workshopLoading = YES;
    if (isFirstPage) {
        self.workshopStatusLabel.hidden = NO;
        if (src == LCMHWorkshopSourceGameBanana) self.workshopStatusLabel.text = @"正在连接 GameBanana 香蕉网…";
        else if (src == LCMHWorkshopSourceSteamWorkshop) self.workshopStatusLabel.text = @"正在连接 Steam 创意工坊并分析 iOS 兼容性…";
        else if (src == LCMHWorkshopSourceThunderstore) self.workshopStatusLabel.text = @"正在加载 Thunderstore 公开目录（首次稍慢，后续秒开）…";
        else if (src == LCMHWorkshopSourceGitHub) self.workshopStatusLabel.text = @"正在检索 GitHub Releases 开源 Mod…";
        else if (src == LCMHWorkshopSourceModrinth) self.workshopStatusLabel.text = @"正在连接 Modrinth 公开直链库…";
        else self.workshopStatusLabel.text = @"正在连接 NexusMods N 网并分析可用性…";
    }

    __weak typeof(self) weakSelf = self;
    if (src == LCMHWorkshopSourceSteamWorkshop) {
        NSInteger appId = [mgr effectiveSteamAppIdForGame:self.selectedGame];
        NSInteger page = isFirstPage ? 1 : (self.gbCurrentPage + 1);
        [[LCMHSteamWorkshopClient sharedClient] fetchWorkshopModsForAppId:appId
                                                                  keyword:kw
                                                                 sortMode:sort
                                                            targetAdapter:ad
                                                                     page:page
                                                               completion:^(NSArray<LCMHNexusModItem *> *mods, BOOL hasMore, BOOL workshopUnavailable, NSError *error) {
            weakSelf.workshopLoading = NO;
            [weakSelf.workshopCollection.refreshControl endRefreshing];
            if (error) {
                if (weakSelf.allWorkshopMods.count == 0) {
                    weakSelf.workshopStatusLabel.hidden = NO;
                    weakSelf.workshopStatusLabel.text = [NSString stringWithFormat:@"连接 Steam 创意工坊失败：\n%@\n\n请检查网络后下拉重试", error.localizedDescription];
                }
                return;
            }
            weakSelf.gbCurrentPage = page;
            weakSelf.gbHasMore = hasMore;
            if (mods.count > 0) [weakSelf.allWorkshopMods addObjectsFromArray:mods];
            if (weakSelf.allWorkshopMods.count == 0) {
                weakSelf.workshopStatusLabel.hidden = NO;
                weakSelf.workshopStatusLabel.text = workshopUnavailable
                    ? [NSString stringWithFormat:@"该游戏（Steam AppID %ld）在 Steam 上未开放创意工坊。\n可切换「N网」/「香蕉网」或点上方按钮更换其他 AppID。", (long)appId]
                    : @"未找到符合条件的 Steam 创意工坊 Mod，可尝试换个关键词或直接粘贴工坊 ID。";
            } else {
                weakSelf.workshopStatusLabel.hidden = YES;
            }
            [weakSelf applyWorkshopFilterAndReload];
        }];
    } else if (src == LCMHWorkshopSourceGameBanana) {
        NSInteger gbId = [mgr effectiveGameBananaIdForGame:self.selectedGame];
        NSInteger page = isFirstPage ? 1 : (self.gbCurrentPage + 1);
        [[LCMHNexusClient sharedClient] fetchGameBananaModsForGameId:gbId
                                                             keyword:kw
                                                            sortMode:sort
                                                       targetAdapter:ad
                                                                page:page
                                                          completion:^(NSArray<LCMHNexusModItem *> *mods, BOOL hasMore, NSError *error) {
            weakSelf.workshopLoading = NO;
            [weakSelf.workshopCollection.refreshControl endRefreshing];
            if (error) {
                if (weakSelf.allWorkshopMods.count == 0) {
                    weakSelf.workshopStatusLabel.hidden = NO;
                    weakSelf.workshopStatusLabel.text = [NSString stringWithFormat:@"连接香蕉网失败：\n%@\n\n下拉重试", error.localizedDescription];
                }
                return;
            }
            weakSelf.gbCurrentPage = page;
            weakSelf.gbHasMore = hasMore;
            if (mods.count > 0) [weakSelf.allWorkshopMods addObjectsFromArray:mods];
            if (weakSelf.allWorkshopMods.count == 0) {
                weakSelf.workshopStatusLabel.hidden = NO;
                weakSelf.workshopStatusLabel.text = @"未找到符合条件的香蕉网 Mod。";
            } else {
                weakSelf.workshopStatusLabel.hidden = YES;
            }
            [weakSelf applyWorkshopFilterAndReload];
        }];
    } else if (src == LCMHWorkshopSourceThunderstore) {
        NSString *slug = [mgr effectiveThunderstoreSlugForGame:self.selectedGame] ?: @"";
        NSInteger offset = isFirstPage ? 0 : (NSInteger)self.allWorkshopMods.count;
        [[LCMHNexusClient sharedClient] fetchThunderstoreModsForCommunity:slug
                                                                  keyword:kw
                                                                 sortMode:sort
                                                            targetAdapter:ad
                                                                   offset:offset
                                                                    count:24
                                                               completion:^(NSArray<LCMHNexusModItem *> *mods, NSInteger totalCount, NSError *error) {
            weakSelf.workshopLoading = NO;
            [weakSelf.workshopCollection.refreshControl endRefreshing];
            if (error) {
                if (weakSelf.allWorkshopMods.count == 0) {
                    weakSelf.workshopStatusLabel.hidden = NO;
                    weakSelf.workshopStatusLabel.text = [NSString stringWithFormat:@"连接 Thunderstore 失败：\n%@", error.localizedDescription];
                }
                return;
            }
            weakSelf.workshopTotalCount = totalCount;
            if (mods.count > 0) [weakSelf.allWorkshopMods addObjectsFromArray:mods];
            if (weakSelf.allWorkshopMods.count == 0) {
                weakSelf.workshopStatusLabel.hidden = NO;
                weakSelf.workshopStatusLabel.text = @"未找到符合条件的 Thunderstore Mod。";
            } else {
                weakSelf.workshopStatusLabel.hidden = YES;
            }
            [weakSelf applyWorkshopFilterAndReload];
        }];
    } else if (src == LCMHWorkshopSourceGitHub) {
        NSInteger page = isFirstPage ? 1 : (self.gbCurrentPage + 1);
        NSString *baseGame = [mgr effectiveNexusGameNameForGame:self.selectedGame] ?: self.selectedGame.displayName;
        NSString *trimmedKw = [kw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSString *query = trimmedKw.length > 0
            ? [NSString stringWithFormat:@"%@ %@", baseGame, trimmedKw]
            : [NSString stringWithFormat:@"%@ mod", baseGame];
        [[LCMHNexusClient sharedClient] fetchGitHubModsWithQuery:query
                                                        sortMode:sort
                                                   targetAdapter:ad
                                                            page:page
                                                      completion:^(NSArray<LCMHNexusModItem *> *mods, BOOL hasMore, NSError *error) {
            weakSelf.workshopLoading = NO;
            [weakSelf.workshopCollection.refreshControl endRefreshing];
            if (error) {
                if (weakSelf.allWorkshopMods.count == 0) {
                    weakSelf.workshopStatusLabel.hidden = NO;
                    weakSelf.workshopStatusLabel.text = [NSString stringWithFormat:@"GitHub 查询失败：\n%@", error.localizedDescription];
                }
                return;
            }
            weakSelf.gbCurrentPage = page;
            weakSelf.gbHasMore = hasMore;
            if (mods.count > 0) [weakSelf.allWorkshopMods addObjectsFromArray:mods];
            if (weakSelf.allWorkshopMods.count == 0) {
                weakSelf.workshopStatusLabel.hidden = NO;
                weakSelf.workshopStatusLabel.text = @"未找到对应开源 Mod 仓库，可尝试在搜索框输入英文关键词。";
            } else {
                weakSelf.workshopStatusLabel.hidden = YES;
            }
            [weakSelf applyWorkshopFilterAndReload];
        }];
    } else if (src == LCMHWorkshopSourceModrinth) {
        NSInteger offset = isFirstPage ? 0 : (NSInteger)self.allWorkshopMods.count;
        [[LCMHNexusClient sharedClient] fetchModrinthModsWithQuery:kw
                                                          sortMode:sort
                                                     targetAdapter:ad
                                                            offset:offset
                                                             count:20
                                                        completion:^(NSArray<LCMHNexusModItem *> *mods, NSInteger totalCount, NSError *error) {
            weakSelf.workshopLoading = NO;
            [weakSelf.workshopCollection.refreshControl endRefreshing];
            if (error) {
                if (weakSelf.allWorkshopMods.count == 0) {
                    weakSelf.workshopStatusLabel.hidden = NO;
                    weakSelf.workshopStatusLabel.text = [NSString stringWithFormat:@"连接 Modrinth 失败：\n%@", error.localizedDescription];
                }
                return;
            }
            weakSelf.workshopTotalCount = totalCount;
            if (mods.count > 0) [weakSelf.allWorkshopMods addObjectsFromArray:mods];
            if (weakSelf.allWorkshopMods.count == 0) {
                weakSelf.workshopStatusLabel.hidden = NO;
                weakSelf.workshopStatusLabel.text = @"未找到符合条件的 Modrinth 项目。";
            } else {
                weakSelf.workshopStatusLabel.hidden = YES;
            }
            [weakSelf applyWorkshopFilterAndReload];
        }];
    } else {
        NSString *dom = [mgr effectiveNexusDomainForGame:self.selectedGame];
        NSInteger offset = isFirstPage ? 0 : (NSInteger)self.allWorkshopMods.count;
        [[LCMHNexusClient sharedClient] fetchModsForDomain:dom
                                                   keyword:kw
                                                  sortMode:sort
                                             targetAdapter:ad
                                                    offset:offset
                                                     count:20
                                                completion:^(NSArray<LCMHNexusModItem *> *mods, NSInteger totalCount, NSError *error) {
            weakSelf.workshopLoading = NO;
            [weakSelf.workshopCollection.refreshControl endRefreshing];
            if (error) {
                if (weakSelf.allWorkshopMods.count == 0) {
                    weakSelf.workshopStatusLabel.hidden = NO;
                    weakSelf.workshopStatusLabel.text = [NSString stringWithFormat:@"连接 N 网失败：\n%@\n\n下拉重试", error.localizedDescription];
                }
                return;
            }
            weakSelf.workshopTotalCount = totalCount;
            if (mods.count > 0) [weakSelf.allWorkshopMods addObjectsFromArray:mods];
            if (weakSelf.allWorkshopMods.count == 0) {
                weakSelf.workshopStatusLabel.hidden = NO;
                weakSelf.workshopStatusLabel.text = @"未找到符合条件的 Mod，可尝试换个英文关键词。";
            } else {
                weakSelf.workshopStatusLabel.hidden = YES;
            }
            [weakSelf applyWorkshopFilterAndReload];
        }];
    }
}

- (void)workshopSortChanged { [self reloadWorkshopFromStart]; }
- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar { [searchBar resignFirstResponder]; [self reloadWorkshopFromStart]; }
- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText { if (searchText.length == 0) [self reloadWorkshopFromStart]; }

- (void)presentGamePickerForSource:(LCMHWorkshopSource)src {
    if (!self.selectedGame) return;
    LCMHNexusGameSearchVC *vc = [[LCMHNexusGameSearchVC alloc] initWithSource:src initialQuery:nil];
    __weak typeof(self) weakSelf = self;
    vc.onGameSelected = ^(LCMHNexusGameItem *gameItem) {
        LCMHGameOverrideConfig *ov = [[LCMHModManager sharedManager] overrideConfigForGameKey:weakSelf.selectedGame.gameKey];
        if (gameItem.source == LCMHWorkshopSourceSteamWorkshop) {
            ov.steamAppId = gameItem.gameId;
            ov.steamGameName = gameItem.name;
        } else if (gameItem.source == LCMHWorkshopSourceGameBanana) {
            ov.gameBananaGameId = gameItem.gameId;
            ov.gameBananaGameName = gameItem.name;
        } else if (gameItem.source == LCMHWorkshopSourceThunderstore) {
            ov.thunderstoreSlug = gameItem.domainName;
            ov.thunderstoreName = gameItem.name;
        } else {
            ov.nexusDomain = gameItem.domainName;
            ov.nexusGameName = gameItem.name;
            ov.nexusGameId = gameItem.gameId;
        }
        [[LCMHModManager sharedManager] setOverrideConfig:ov forGameKey:weakSelf.selectedGame.gameKey];
        weakSelf.loadedWorkshopKey = nil;
        [weakSelf refreshWorkshopForCurrentGameIfNeeded:YES];
        [weakSelf.settingsTable reloadData];
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)pickSiteGameTapped {
    if (!self.selectedGame) return;
    LCMHWorkshopSource src = [self currentSiteSource];
    if (src == LCMHWorkshopSourceGitHub || src == LCMHWorkshopSourceThunderstore || src == LCMHWorkshopSourceModrinth) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"选择免登录直下源"
                                                                    message:@"以下全部支持免登录直接调用内置类 Motrix 多线程下载器："
                                                             preferredStyle:UIAlertControllerStyleActionSheet];
        __weak typeof(self) weakSelf = self;
        [ac addAction:[UIAlertAction actionWithTitle:@"🐙 GitHub Releases（按当前游戏搜开源 Mod/汉化/补丁）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            weakSelf.openDirectSubSource = LCMHWorkshopSourceGitHub;
            weakSelf.loadedWorkshopKey = nil;
            [weakSelf refreshWorkshopForCurrentGameIfNeeded:YES];
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"⚡ Thunderstore（选择/切换游戏专区）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            weakSelf.openDirectSubSource = LCMHWorkshopSourceThunderstore;
            [weakSelf presentGamePickerForSource:LCMHWorkshopSourceThunderstore];
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"🧩 Modrinth（公开直链 Mod/资源包库）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            weakSelf.openDirectSubSource = LCMHWorkshopSourceModrinth;
            weakSelf.loadedWorkshopKey = nil;
            [weakSelf refreshWorkshopForCurrentGameIfNeeded:YES];
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        ac.popoverPresentationController.sourceView = self.siteGameButton;
        ac.popoverPresentationController.sourceRect = self.siteGameButton.bounds;
        [self presentViewController:ac animated:YES completion:nil];
        return;
    }
    if (src == LCMHWorkshopSourceSteamWorkshop) {
        [self presentGamePickerForSource:LCMHWorkshopSourceSteamWorkshop];
        return;
    }
    [self presentGamePickerForSource:(src == LCMHWorkshopSourceGameBanana) ? LCMHWorkshopSourceGameBanana : LCMHWorkshopSourceNexus];
}

#pragma mark - All Mainstream Mod Portals + Custom Bookmarks + Direct URL Downloader

- (NSArray<NSDictionary *> *)chinesePortalEntries {
    return @[
        @{
            @"title": @"🔥 3DM Mod 站（中文大型综合 Mod 站）",
            @"sub": @"点击下载自动抓直链转入多线程下载器并自动解压 ZIP/RAR/7Z",
            @"url": @"https://mod.3dmgame.com/"
        },
        @{
            @"title": @"⚔️ 游侠网补丁 / Mod 站",
            @"sub": @"海量中文单机补丁、汉化与整合包，下载自动接管",
            @"url": @"https://patch.ali213.net/"
        },
        @{
            @"title": @"🐱 9DM Mod 论坛",
            @"sub": @"经典中文 Mod 社区（内置持久记住登录状态 + 自动接管下载）",
            @"url": @"https://www.9damaogames.com/"
        },
    ];
}

- (NSArray<NSDictionary *> *)globalPortalEntries {
    LCMHModManager *mgr = [LCMHModManager sharedManager];
    NSString *nxDom = self.selectedGame ? [mgr effectiveNexusDomainForGame:self.selectedGame] : nil;
    NSInteger gbId = self.selectedGame ? [mgr effectiveGameBananaIdForGame:self.selectedGame] : 0;
    NSInteger steamId = self.selectedGame ? [mgr effectiveSteamAppIdForGame:self.selectedGame] : 0;
    BOOL hasSteamWS = self.selectedGame ? [mgr effectiveHasSteamWorkshopForGame:self.selectedGame] : NO;
    NSString *gName = self.selectedGame ? ([mgr effectiveNexusGameNameForGame:self.selectedGame] ?: self.selectedGame.displayName) : @"Mod";
    NSString *encName = [gName stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet] ?: @"";

    return @[
        @{
            @"title": @"🎮 Steam 创意工坊网页版（需正版账号）",
            @"sub": (hasSteamWS && steamId > 0) ? [NSString stringWithFormat:@"直达 AppID %ld 创意工坊 · 下载请用原生「Steam工坊」分栏登录正版号", (long)steamId] : @"浏览 Steam 社区创意工坊（下载需对应正版 Steam 账号）",
            @"url": (hasSteamWS && steamId > 0) ? [NSString stringWithFormat:@"https://steamcommunity.com/app/%ld/workshop/", (long)steamId] : @"https://steamcommunity.com/workshop/"
        },
        @{
            @"title": @"🌐 NexusMods (N网) 完整网页版",
            @"sub": nxDom.length ? [NSString stringWithFormat:@"直达 %@ 专区 · 点 Slow Download 自动转多线程下载", nxDom] : @"浏览全球最大 PC/移植 Mod 站",
            @"url": nxDom.length ? [NSString stringWithFormat:@"https://www.nexusmods.com/%@", nxDom] : @"https://www.nexusmods.com/"
        },
        @{
            @"title": @"🍌 GameBanana 香蕉网网页版",
            @"sub": gbId > 0 ? @"直达当前游戏分区（含 MHGU/崛起 Switch Mod）" : @"Switch / 独立游戏 Mod 大本营",
            @"url": gbId > 0 ? [NSString stringWithFormat:@"https://gamebanana.com/games/%ld", (long)gbId] : @"https://gamebanana.com/"
        },
        @{
            @"title": @"🎮 GBAtemp Downloads（Switch RomFS / 怪猎 / 金手指）",
            @"sub": @"Switch 原生 RomFS Mod、满活动存档与 Atmosphère 金手指大本营",
            @"url": @"https://gbatemp.net/download/"
        },
        @{
            @"title": @"🛡️ ModDB（大型单机 / 高清材质 / 整合 Mod）",
            @"sub": @"海量老牌单机与独立游戏 Mod，下载自动转多线程加速",
            @"url": @"https://www.moddb.com/mods"
        },
        @{
            @"title": @"🛠️ CurseForge Mod 站",
            @"sub": @"多款热门 PC/独立游戏资源与整合包",
            @"url": @"https://www.curseforge.com/"
        },
        @{
            @"title": @"🚀 mod.io（跨平台官方 Mod 库）",
            @"sub": @"多款现代单机/独立游戏跨平台 Mod 站",
            @"url": @"https://mod.io/"
        },
        @{
            @"title": @"⚡ Thunderstore 网页版",
            @"sub": @"Unity / 肉鸽 / 独立游戏 Mod 社区",
            @"url": @"https://thunderstore.io/"
        },
        @{
            @"title": @"🧩 Modrinth 网页版",
            @"sub": @"开源高速直链资源与 Mod 平台",
            @"url": @"https://modrinth.com/"
        },
        @{
            @"title": @"🐙 GitHub Releases 网页搜索",
            @"sub": [NSString stringWithFormat:@"一键搜索「%@」相关开源 Mod / 汉化 / 补丁", gName],
            @"url": [NSString stringWithFormat:@"https://github.com/search?q=%@+mod&type=repositories", encName]
        },
        @{
            @"title": @"🔗 输入任意临时网址打开…",
            @"sub": @"打开任意网盘页面或专题论坛，点下载自动接管",
            @"url": @"CUSTOM"
        }
    ];
}

- (void)promptDirectMultiThreadURLDownload {
    if (!self.selectedGame) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"⚡ 类 Motrix 直链多线程下载"
                                                                message:[NSString stringWithFormat:@"粘贴任意文件直链（如 N网 CDN / GitHub / 香蕉网 / 网盘直链），直接启动 %lu 线程并发下载并自动解压安装到「%@」：",
                                                                         (unsigned long)MAX((NSUInteger)1, [LCMHModManager sharedManager].downloaderMaxConnections),
                                                                         self.selectedGame.displayName]
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"https://... (.zip / .rar / .7z / .pak)";
        tf.keyboardType = UIKeyboardTypeURL;
        NSString *clip = UIPasteboard.generalPasteboard.string;
        if ([clip.lowercaseString hasPrefix:@"http://"] || [clip.lowercaseString hasPrefix:@"https://"]) {
            tf.text = clip;
        }
    }];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"开始加速下载" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *raw = [ac.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (raw.length > 0 && ![raw containsString:@"://"]) raw = [@"https://" stringByAppendingString:raw];
        NSURL *u = [NSURL URLWithString:raw];
        if (!u) { [weakSelf showAlertTitle:@"链接无效" message:@"请输入有效的 http:// 或 https:// 直链。"]; return; }

        LCMHDownloadRequest *req = [LCMHDownloadRequest new];
        req.url = u;
        req.maxConnections = MAX((NSUInteger)1, [LCMHModManager sharedManager].downloaderMaxConnections);
        LCMHDownloadSheetVC *sheet = [[LCMHDownloadSheetVC alloc] initWithDownloadRequest:req modTitle:u.lastPathComponent.length ? u.lastPathComponent : @"直链下载"];
        sheet.onDownloadFinished = ^(NSURL *localFileURL, NSString *fileName) {
            [weakSelf importDownloadedFileURL:localFileURL suggestedName:fileName sourceTitle:@"直链加速下载"];
        };
        sheet.onRequestWebFallback = ^(NSURL *fallbackURL) {
            [weakSelf openPortalURL:fallbackURL title:@"直链网页下载"];
        };
        [weakSelf presentViewController:sheet animated:YES completion:nil];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)promptAddCustomBookmark {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"⭐ 添加常用 Mod 站点"
                                                                message:@"永久收藏到全网站点列表，自动持久保存登录态与多线程下载拦截。"
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.placeholder = @"站点名称（如：狩技论坛 / 某游戏站）"; }];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.placeholder = @"https://..."; tf.keyboardType = UIKeyboardTypeURL; }];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"添加收藏" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *name = [ac.textFields[0].text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSString *raw = [ac.textFields[1].text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (raw.length == 0) return;
        if (![raw containsString:@"://"]) raw = [@"https://" stringByAppendingString:raw];
        if (name.length == 0) name = [NSURL URLWithString:raw].host ?: raw;
        NSMutableArray *bms = [([LCMHModManager sharedManager].customPortalBookmarks ?: @[]) mutableCopy];
        [bms addObject:@{@"title": name, @"url": raw}];
        [LCMHModManager sharedManager].customPortalBookmarks = bms;
        [[LCMHModManager sharedManager] saveSettings];
        [weakSelf.portalsTable reloadData];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)importDownloadedFileURL:(NSURL *)localFileURL suggestedName:(NSString *)suggestedFileName sourceTitle:(NSString *)title {
    if (!self.selectedGame) return;
    __weak typeof(self) weakSelf = self;
    [self showBusyAlertTitle:@"下载完成，正在解压安装…" message:suggestedFileName completion:^{
        [[LCMHModManager sharedManager] importModFromURL:localFileURL
                                                intoGame:weakSelf.selectedGame
                                             displayName:suggestedFileName.stringByDeletingPathExtension
                                                  author:title
                                                 version:nil
                                             nexusDomain:nil
                                              nexusModId:0
                                                progress:^(NSString *statusText) {
            weakSelf.busyAlert.message = statusText;
        } completion:^(LCMHModRecord *record, NSError *error) {
            [NSFileManager.defaultManager removeItemAtURL:localFileURL error:nil];
            [weakSelf dismissBusyAlertWithCompletion:^{
                if (!record || error) {
                    [weakSelf showAlertTitle:@"安装未完成" message:error.localizedDescription ?: @"无法识别所下载文件内容。"];
                    return;
                }
                NSMutableString *msg = [NSMutableString stringWithFormat:@"%@\n%@", record.name, record.summary];
                if (record.warnings.count > 0) [msg appendFormat:@"\n\n注意事项：\n%@", [record.warnings componentsJoinedByString:@"\n"]];
                [weakSelf showAlertTitle:@"安装成功" message:msg];
                [weakSelf switchToTabIndex:0];
            }];
        }];
    }];
}

- (void)openPortalURL:(NSURL *)url title:(NSString *)title {
    if (!self.selectedGame) return;
    LCMHNexusWebDownloadVC *web = [[LCMHNexusWebDownloadVC alloc] initWithInitialURL:url modTitle:title expectedFileName:nil];
    __weak typeof(self) weakSelf = self;
    web.onDownloadCompleted = ^(NSURL *localFileURL, NSString *suggestedFileName) {
        [weakSelf importDownloadedFileURL:localFileURL suggestedName:suggestedFileName sourceTitle:title];
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:web];
    [self presentViewController:nav animated:YES completion:nil];
}

#pragma mark - Local Import & Event Quest Unlocker

- (void)openEventQuestUnlocker {
    if (!self.selectedGame) return;
    LCMHEventQuestVC *vc = [[LCMHEventQuestVC alloc] initWithGame:self.selectedGame];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)openDocumentPickerForFolders:(BOOL)foldersOnly {
    if (!self.selectedGame) { [self showAlertTitle:@"提示" message:@"未检测到已安装的 LiveContainer 游戏。"]; return; }
    NSArray<UTType *> *types = foldersOnly ? @[UTTypeFolder] : @[UTTypeZIP, UTTypeData, UTTypePlainText, UTTypeItem];
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:types];
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url || !self.selectedGame) return;
    __weak typeof(self) weakSelf = self;
    [self showBusyAlertTitle:@"正在解压并导入 Mod…" message:url.lastPathComponent completion:^{
        [[LCMHModManager sharedManager] importModFromURL:url
                                                intoGame:weakSelf.selectedGame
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
                if (record.warnings.count > 0) [msg appendFormat:@"\n\n注意事项：\n%@", [record.warnings componentsJoinedByString:@"\n"]];
                [weakSelf showAlertTitle:@"导入并启用成功" message:msg];
                [weakSelf switchToTabIndex:0];
            }];
        }];
    }];
}

- (void)openCurrentGameModsFolder {
    if (!self.selectedGame) return;
    NSURL *target = [[LCMHModManager sharedManager] effectiveModTargetURLForGame:self.selectedGame];
    if (!target) {
        [self showAlertTitle:@"未找到容器" message:@"请先启动一次该游戏以生成数据容器。"];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [LCMHHostBridge openFolderInFilesApp:target isShared:self.selectedGame.isShared completion:^(BOOL opened, NSString *message) {
        if (!opened && message.length > 0) [weakSelf showAlertTitle:@"无法跳转「文件」" message:message];
    }];
}

#pragma mark - UITableViewDataSource & Delegate

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    if (tableView == self.portalsTable) return 3;
    if (tableView == self.installedTable) return 2;
    return 4;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (tableView == self.portalsTable) {
        if (section == 0) return @"⭐ 直链加速下载与我的常用站收藏（左滑可删收藏）";
        if (section == 1) return @"🇨🇳 中文主流 Mod 站（持久登录 + 自动抓直链多线程加速）";
        return @"🌍 海外综合 / Switch 主机 / 开源 Mod 站";
    }
    if (tableView == self.installedTable) {
        if (section == 0) return @"当前游戏引擎与专属工具";
        return [NSString stringWithFormat:@"已安装 Mod (%lu)", (unsigned long)self.installedMods.count];
    }
    if (section == 0) return @"当前游戏适配与站点绑定";
    if (section == 1) return @"RE Engine (崛起 / PRAGMATA) PC->Switch 转换";
    if (section == 2) return @"内置多线程下载器（类 Motrix）与解压引擎";
    return @"模块与诊断";
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (tableView == self.portalsTable) {
        if (section == 0) return 2 + (NSInteger)[LCMHModManager sharedManager].customPortalBookmarks.count;
        if (section == 1) return (NSInteger)[self chinesePortalEntries].count;
        return (NSInteger)[self globalPortalEntries].count;
    }
    if (tableView == self.installedTable) {
        if (section == 0) {
            if (!self.selectedGame) return 1;
            LCMHModAdapterType ad = [[LCMHModManager sharedManager] effectiveAdapterForGame:self.selectedGame];
            if (ad == LCMHModAdapterMHRise) return 4;       // Status + Health/Repair + Event Quest Unlocker + Rebuild PAK
            if (ad == LCMHModAdapterREEngineNSW2) return 3; // Status + Health/Repair + Rebuild NSW2 PAK
            if (ad == LCMHModAdapterMHGU) return 3;         // Status + Health/Repair + Event Quest Unlocker
            return 2;                                       // Status + Health/Repair
        }
        return MAX(1, (NSInteger)self.installedMods.count);
    }
    if (section == 0) return 6;
    if (section == 1) return 3;
    if (section == 2) return 4;
    return 5;
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return (tableView == self.portalsTable && indexPath.section == 0 && indexPath.row >= 2);
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (tableView == self.portalsTable && editingStyle == UITableViewCellEditingStyleDelete && indexPath.section == 0 && indexPath.row >= 2) {
        NSUInteger idx = (NSUInteger)(indexPath.row - 2);
        NSMutableArray *bms = [([LCMHModManager sharedManager].customPortalBookmarks ?: @[]) mutableCopy];
        if (idx < bms.count) {
            [bms removeObjectAtIndex:idx];
            [LCMHModManager sharedManager].customPortalBookmarks = bms;
            [[LCMHModManager sharedManager] saveSettings];
            [tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
        }
    }
}

- (NSString *)adapterDisplayName:(LCMHModAdapterType)ad {
    switch (ad) {
        case LCMHModAdapterMHRise: return @"MHRise (PC .tex.28 转 Switch + 合并 PAK)";
        case LCMHModAdapterREEngineNSW2: return @"RE Engine Switch 2 (PC 转 NSW2 + 自动挂载 PAK)";
        case LCMHModAdapterMHGU: return @"MHGU (data/mods 下划线开关 + Forge .nro)";
        case LCMHModAdapterSwitchOverlay: return @"DmIOS Switch (RomFS 覆盖 + 自动 env.txt)";
        case LCMHModAdapterModSubfolder: return @"PC/原生移植 (每 Mod 独立子目录)";
        default: return @"通用目录 (Documents/子目录直拷)";
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (tableView == self.portalsTable) {
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        c.textLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightSemibold];
        c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        c.detailTextLabel.numberOfLines = 2;
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;

        if (indexPath.section == 0) {
            if (indexPath.row == 0) {
                c.textLabel.textColor = UIColor.systemTealColor;
                c.textLabel.text = @"⚡ 粘贴直链立即多线程下载（类 Motrix）";
                c.detailTextLabel.text = [NSString stringWithFormat:@"支持 N网/GitHub/香蕉网/网盘直链，%lu 线程并发分片 + 断点续传并自动解压安装",
                                          (unsigned long)MAX((NSUInteger)1, [LCMHModManager sharedManager].downloaderMaxConnections)];
                return c;
            }
            if (indexPath.row == 1) {
                c.textLabel.textColor = UIColor.systemIndigoColor;
                c.textLabel.text = @"➕ 收藏新的常用 Mod 站点…";
                c.detailTextLabel.text = @"永久保存你常逛的论坛/网盘/专题站到列表顶部";
                return c;
            }
            NSDictionary *bm = [LCMHModManager sharedManager].customPortalBookmarks[(NSUInteger)(indexPath.row - 2)];
            c.textLabel.text = [NSString stringWithFormat:@"⭐ %@", bm[@"title"] ?: @"自定义站点"];
            c.detailTextLabel.text = bm[@"url"] ?: @"";
            return c;
        }

        NSArray<NSDictionary *> *list = (indexPath.section == 1) ? [self chinesePortalEntries] : [self globalPortalEntries];
        NSDictionary *item = list[(NSUInteger)indexPath.row];
        c.textLabel.text = item[@"title"];
        c.detailTextLabel.text = item[@"sub"];
        return c;
    }
    if (tableView == self.installedTable) return [self installedTableCellForRowAtIndexPath:indexPath];
    return [self settingsTableCellForRowAtIndexPath:indexPath];
}

- (UITableViewCell *)installedTableCellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        LCMHModAdapterType ad = self.selectedGame ? [[LCMHModManager sharedManager] effectiveAdapterForGame:self.selectedGame] : LCMHModAdapterGenericFolder;
        if (indexPath.row == 0) {
            UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
            if (!self.selectedGame) {
                c.textLabel.text = @"未扫描到 LiveContainer 已装游戏";
                c.selectionStyle = UITableViewCellSelectionStyleNone;
                return c;
            }
            c.textLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
            c.textLabel.text = [self adapterDisplayName:ad];
            NSString *subdir = [[LCMHModManager sharedManager] effectiveModSubdirForGame:self.selectedGame];
            c.detailTextLabel.numberOfLines = 2;
            c.detailTextLabel.textColor = self.selectedGame.hasDataContainer ? UIColor.secondaryLabelColor : UIColor.systemOrangeColor;
            c.detailTextLabel.text = self.selectedGame.hasDataContainer
                ? [NSString stringWithFormat:@"目标目录：Documents/%@ · 点击在「文件」查看", subdir]
                : @"⚠️ 尚未生成数据容器，请先启动一次游戏";
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            return c;
        }
        if (indexPath.row == 1) {
            UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
            c.textLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightSemibold];
            c.textLabel.textColor = UIColor.systemGreenColor;
            c.textLabel.text = @"🩺 Mod 体检与一键自愈（自动探测引擎 / 日志 / 贴图）";
            c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
            c.detailTextLabel.text = @"自动检查游戏本体 RomFS、补丁槽位、env.txt、log.txt 与未转码 PC 贴图";
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            return c;
        }
        if (indexPath.row == 2 && (ad == LCMHModAdapterMHGU || ad == LCMHModAdapterMHRise)) {
            UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
            c.textLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightBold];
            c.textLabel.textColor = UIColor.systemIndigoColor;
            c.textLabel.text = (ad == LCMHModAdapterMHGU) ? @"🎁 离线解锁 MHGU 全部活动任务 (160+40)" : @"🎁 离线解锁崛起 16.0.2 全部活动任务";
            c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
            c.detailTextLabel.text = @"绕过联网校验，无损注入存档（保留你的猎人进度 + 自动备份）";
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            return c;
        }
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        c.textLabel.text = (ad == LCMHModAdapterREEngineNSW2)
            ? @"立即重新打包 Switch 2 合并补丁 (.pak) 并配置 env.txt"
            : @"立即重新打包 MHRise 合并补丁 (.pak)";
        c.textLabel.textColor = UIColor.systemTealColor;
        c.textLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        c.imageView.image = [UIImage systemImageNamed:@"arrow.triangle.2.circlepath"];
        c.imageView.tintColor = UIColor.systemTealColor;
        return c;
    }

    if (self.installedMods.count == 0) {
        UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
        c.textLabel.text = @"暂无已安装 Mod";
        c.textLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        c.detailTextLabel.numberOfLines = 2;
        c.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        c.detailTextLabel.text = @"点击前往「Mod 工坊」(N网 / 香蕉网 / 3DM)，或点右上角「+」导入本地 ZIP / RAR / 7Z。";
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return c;
    }

    static NSString *rid = @"LCMHInstalledModCellV3";
    LCMHInstalledModCell *cell = [self.installedTable dequeueReusableCellWithIdentifier:rid];
    if (!cell) cell = [[LCMHInstalledModCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:rid];
    LCMHModRecord *mod = self.installedMods[(NSUInteger)indexPath.row];
    cell.currentModId = mod.modId;
    cell.modTitleLabel.text = mod.warnings.count > 0
        ? [NSString stringWithFormat:@"⚠️ %@", mod.name]
        : (mod.externalSource.length > 0 ? [NSString stringWithFormat:@"🔗 %@", mod.name] : mod.name);
    cell.modDetailLabel.text = [NSString stringWithFormat:@"%@ · %@", LCMHFormatBytes(mod.sizeBytes), mod.summary.length ? mod.summary : @"已就绪"];
    cell.enableSwitch.on = mod.enabled;
    cell.enableSwitch.enabled = YES;

    __weak typeof(self) weakSelf = self;
    __weak typeof(cell) weakCell = cell;
    NSString *expectedModId = mod.modId;
    [self loadPreviewImageForInstalledMod:mod completion:^(UIImage *image) {
        if ([weakCell.currentModId isEqualToString:expectedModId]) {
            [weakCell applyPreviewImage:image];
        }
    }];

    cell.onToggleSwitch = ^(UISwitch *sw) {
        if (!weakSelf.selectedGame) return;
        BOOL newState = sw.on;
        sw.enabled = NO;
        [[LCMHModManager sharedManager] setMod:mod enabled:newState forGame:weakSelf.selectedGame completion:^(BOOL success, NSString *message) {
            sw.enabled = YES;
            if (!success) {
                sw.on = !newState;
                [weakSelf showAlertTitle:@"切换失败" message:message ?: @"请检查游戏数据容器。"];
            }
        }];
    };

    cell.onTapThumbnail = ^(UIImage *image) {
        if (image) {
            [weakSelf presentFullscreenPreviewImage:image forMod:mod];
        } else {
            [weakSelf showModActionSheetForMod:mod];
        }
    };
    return cell;
}

- (void)loadPreviewImageForInstalledMod:(LCMHModRecord *)mod completion:(void (^)(UIImage * _Nullable image))completion {
    if (!mod || !completion) return;
    UIImage *cached = [self.installedPreviewCache objectForKey:mod.modId];
    if (cached) { completion(cached); return; }

    NSURL *localURL = [[LCMHModManager sharedManager] localPreviewImageURLForMod:mod];
    if (localURL) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
            UIImage *img = [UIImage imageWithContentsOfFile:localURL.path];
            if (img) [self.installedPreviewCache setObject:img forKey:mod.modId];
            dispatch_async(dispatch_get_main_queue(), ^{ completion(img); });
        });
        return;
    }

    if (mod.previewImageUrl.length > 0) {
        __weak typeof(self) weakSelf = self;
        NSURL *u = [NSURL URLWithString:mod.previewImageUrl];
        if (u) {
            [[NSURLSession.sharedSession dataTaskWithURL:u completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
                UIImage *img = (data.length > 0 && !err) ? [UIImage imageWithData:data] : nil;
                if (img) {
                    [weakSelf.installedPreviewCache setObject:img forKey:mod.modId];
                    [[LCMHModManager sharedManager] savePreviewImageData:data remoteURL:mod.previewImageUrl forMod:mod completion:nil];
                }
                dispatch_async(dispatch_get_main_queue(), ^{ completion(img); });
            }] resume];
            return;
        }
    }

    // Backfill cover art automatically for previously installed NexusMods entries (e.g. from v1.2.1)!
    if (mod.nexusDomain.length > 0 && mod.nexusModId > 0 && ![self.backfilledPreviewModIds containsObject:mod.modId]) {
        [self.backfilledPreviewModIds addObject:mod.modId];
        __weak typeof(self) weakSelf = self;
        [[LCMHNexusClient sharedClient] fetchPictureURLForDomain:mod.nexusDomain modId:mod.nexusModId completion:^(NSString *picUrl) {
            if (picUrl.length == 0) { completion(nil); return; }
            mod.previewImageUrl = picUrl;
            [weakSelf loadPreviewImageForInstalledMod:mod completion:completion];
        }];
        return;
    }

    completion(nil);
}

- (void)presentFullscreenPreviewImage:(UIImage *)image forMod:(LCMHModRecord *)mod {
    NSString *sub = [NSString stringWithFormat:@"%@%@ · %@",
                     mod.author.length ? [NSString stringWithFormat:@"作者：%@ · ", mod.author] : @"",
                     LCMHFormatBytes(mod.sizeBytes),
                     mod.summary.length ? mod.summary : @""];
    LCMHImagePreviewVC *vc = [[LCMHImagePreviewVC alloc] initWithImage:image title:mod.name subtitle:sub];
    [self presentViewController:vc animated:YES completion:nil];
}

- (UITableViewCell *)settingsTableCellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    LCMHModManager *mgr = [LCMHModManager sharedManager];

    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            c.textLabel.text = @"绑定 N 网 (NexusMods) 分区";
            c.detailTextLabel.text = self.selectedGame ? ([mgr effectiveNexusDomainForGame:self.selectedGame] ?: @"未绑定") : @"-";
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (indexPath.row == 1) {
            c.textLabel.text = @"绑定香蕉网 (GameBanana) 分区";
            NSInteger gid = self.selectedGame ? [mgr effectiveGameBananaIdForGame:self.selectedGame] : 0;
            c.detailTextLabel.text = gid > 0 ? [NSString stringWithFormat:@"ID %ld", (long)gid] : @"未绑定";
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (indexPath.row == 2) {
            c.textLabel.text = @"绑定 Steam 创意工坊 AppID";
            NSInteger sid = self.selectedGame ? [mgr effectiveSteamAppIdForGame:self.selectedGame] : 0;
            BOOL hasWS = self.selectedGame ? [mgr effectiveHasSteamWorkshopForGame:self.selectedGame] : NO;
            c.detailTextLabel.text = (hasWS && sid > 0) ? [NSString stringWithFormat:@"AppID %ld", (long)sid] : (sid > 0 ? @"无工坊(可改)" : @"未绑定");
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (indexPath.row == 3) {
            c.textLabel.text = @"Mod 适配引擎";
            LCMHModAdapterType ad = self.selectedGame ? [mgr effectiveAdapterForGame:self.selectedGame] : LCMHModAdapterGenericFolder;
            c.detailTextLabel.text = (ad == LCMHModAdapterMHRise) ? @"MHRise" :
                                     (ad == LCMHModAdapterREEngineNSW2) ? @"Switch 2 RE" :
                                     (ad == LCMHModAdapterMHGU) ? @"MHGU" :
                                     (ad == LCMHModAdapterSwitchOverlay) ? @"Switch覆盖" :
                                     (ad == LCMHModAdapterModSubfolder) ? @"独立子目录" : @"通用目录";
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (indexPath.row == 4) {
            c.textLabel.text = @"自定义游戏内目标目录";
            c.detailTextLabel.text = self.selectedGame ? [NSString stringWithFormat:@"Documents/%@", [mgr effectiveModSubdirForGame:self.selectedGame]] : @"-";
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else {
            c.textLabel.text = @"🩺 Mod 体检与一键自愈";
            c.textLabel.textColor = UIColor.systemGreenColor;
            c.detailTextLabel.text = @"探测 RomFS / 日志";
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        }
        return c;
    }

    if (indexPath.section == 1) {
        if (indexPath.row == 0) {
            c.textLabel.text = @"RE Engine PAK Patch 槽位";
            c.detailTextLabel.text = (mgr.mhrisePatchIndex >= 2) ? [NSString stringWithFormat:@"patch_%03ld.pak", (long)mgr.mhrisePatchIndex] : @"自动（读本体 RomFS 探测）";
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (indexPath.row == 1) {
            c.textLabel.text = @"KPKA 补丁版本";
            LCMHGameOverrideConfig *ov = self.selectedGame ? [mgr overrideConfigForGameKey:self.selectedGame.gameKey] : nil;
            NSInteger kv = ov ? ov.kpkaVersionOverride : -1;
            c.detailTextLabel.text = (kv == 2) ? @"强制 v4.2 (Switch 2)" : (kv == 0) ? @"强制 v4.0 (Switch 1)" : @"自动探测（推荐）";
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
        if (indexPath.row == 0) {
            c.textLabel.text = @"⚡ 多线程并发数（类 Motrix 加速）";
            c.detailTextLabel.text = [NSString stringWithFormat:@"%lu 线程", (unsigned long)MAX((NSUInteger)1, mgr.downloaderMaxConnections)];
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (indexPath.row == 1) {
            c.textLabel.text = @"NexusMods 个人 API Key（选填）";
            c.detailTextLabel.text = mgr.nexusApiKey.length >= 16 ? @"已配置 (直链)" : @"留空（网页抓直链加速）";
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (indexPath.row == 2) {
            c.textLabel.text = @"🎮 Steam 正版账号（创意工坊下载）";
            LCMHSteamAccountInfo *acc = [[LCMHSteamWorkshopClient sharedClient] currentAccount];
            c.detailTextLabel.text = acc ? [NSString stringWithFormat:@"✅ %@", acc.accountName] : @"未登录（无正版无法下）";
            c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else {
            c.textLabel.text = @"内置万能解压引擎状态";
            c.detailTextLabel.text = [LCMHZipArchive supportsUniversalFormats] ? @"✅ ZIP / RAR4&5 / 7Z / ZSTD" : @"仅 ZIP";
            c.selectionStyle = UITableViewCellSelectionStyleNone;
        }
        return c;
    }

    if (indexPath.row == 0) {
        c.textLabel.text = @"检查 LCModHub 新版本";
        c.detailTextLabel.text = [NSString stringWithFormat:@"v%@ (%@)", LCMHVersionString, LCMHBuildCommit()];
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.row == 1) {
        c.textLabel.text = @"☁️ 同步在线适配规则库 (profiles.json)";
        NSUInteger cachedCnt = LCMHLoadCachedRemoteProfiles().count;
        c.detailTextLabel.text = cachedCnt > 0 ? [NSString stringWithFormat:@"已缓存 %lu 条", (unsigned long)cachedCnt] : @"热更新无需重装";
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.row == 2) {
        c.textLabel.text = @"重置「Mod」悬浮按钮位置";
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.row == 3) {
        c.textLabel.text = @"查看 / 复制运行诊断日志";
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        c.textLabel.text = @"清空缩略图缓存";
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
    if (tableView == self.portalsTable) {
        if (indexPath.section == 0) {
            if (indexPath.row == 0) {
                [self promptDirectMultiThreadURLDownload];
            } else if (indexPath.row == 1) {
                [self promptAddCustomBookmark];
            } else {
                NSDictionary *bm = [LCMHModManager sharedManager].customPortalBookmarks[(NSUInteger)(indexPath.row - 2)];
                NSURL *u = [NSURL URLWithString:bm[@"url"] ?: @""];
                if (u) [self openPortalURL:u title:bm[@"title"] ?: @"自定义站点"];
            }
            return;
        }

        NSArray<NSDictionary *> *list = (indexPath.section == 1) ? [self chinesePortalEntries] : [self globalPortalEntries];
        NSDictionary *item = list[(NSUInteger)indexPath.row];
        NSString *uStr = item[@"url"];
        if ([uStr isEqualToString:@"CUSTOM"]) {
            UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"打开自定义 Mod 网址" message:@"输入完整 URL（https://...），点击下载自动抓直链加速" preferredStyle:UIAlertControllerStyleAlert];
            [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.placeholder = @"https://"; tf.keyboardType = UIKeyboardTypeURL; }];
            __weak typeof(self) weakSelf = self;
            [ac addAction:[UIAlertAction actionWithTitle:@"打开" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                NSString *raw = [ac.textFields.firstObject.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                if (raw.length > 0 && ![raw containsString:@"://"]) raw = [@"https://" stringByAppendingString:raw];
                NSURL *u = [NSURL URLWithString:raw];
                if (u) [weakSelf openPortalURL:u title:@"自定义网址"];
            }]];
            [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
            [self presentViewController:ac animated:YES completion:nil];
        } else {
            NSURL *u = [NSURL URLWithString:uStr];
            if (u) [self openPortalURL:u title:item[@"title"]];
        }
        return;
    }

    if (tableView == self.installedTable) {
        LCMHModAdapterType ad = self.selectedGame ? [[LCMHModManager sharedManager] effectiveAdapterForGame:self.selectedGame] : LCMHModAdapterGenericFolder;
        if (indexPath.section == 0) {
            if (indexPath.row == 0) {
                [self openCurrentGameModsFolder];
            } else if (indexPath.row == 1) {
                [self presentHealthCheckAndRepair];
            } else if (indexPath.row == 2 && (ad == LCMHModAdapterMHGU || ad == LCMHModAdapterMHRise)) {
                [self openEventQuestUnlocker];
            } else if (self.selectedGame) {
                NSString *busyMsg = (ad == LCMHModAdapterREEngineNSW2)
                    ? @"正在合并已启用的 Switch 2 Mod 为 KPKA .pak 并同步 env.txt"
                    : @"正在合并所有已启用的 MHRise Mod 为 KPKA .pak";
                [self showBusyAlertTitle:@"正在重新打包…" message:busyMsg];
                __weak typeof(self) weakSelf = self;
                [[LCMHModManager sharedManager] rebuildMHRiseDeploymentForGame:self.selectedGame completion:^(BOOL ok, NSString *msg) {
                    [weakSelf dismissBusyAlertWithCompletion:^{ [weakSelf showAlertTitle:ok ? @"打包完成" : @"打包失败" message:msg ?: @""]; }];
                }];
            }
            return;
        }
        if (self.installedMods.count == 0) { [self switchToTabIndex:1]; return; }
        [self showModActionSheetForMod:self.installedMods[(NSUInteger)indexPath.row]];
        return;
    }

    if (indexPath.section == 0) {
        if (indexPath.row == 0) { [self presentGamePickerForSource:LCMHWorkshopSourceNexus]; }
        else if (indexPath.row == 1) { [self presentGamePickerForSource:LCMHWorkshopSourceGameBanana]; }
        else if (indexPath.row == 2) { [self presentGamePickerForSource:LCMHWorkshopSourceSteamWorkshop]; }
        else if (indexPath.row == 3) [self pickAdapterOverride];
        else if (indexPath.row == 4) [self editCustomSubdir];
        else if (indexPath.row == 5) [self presentHealthCheckAndRepair];
    } else if (indexPath.section == 1) {
        if (indexPath.row == 0) [self pickMHRisePatchSlot];
        else if (indexPath.row == 1) [self pickKPKAVersionOverride];
    } else if (indexPath.section == 2) {
        if (indexPath.row == 0) [self pickDownloaderConcurrency];
        else if (indexPath.row == 1) [self editNexusApiKey];
        else if (indexPath.row == 2) [self openSteamAuthTapped];
    } else if (indexPath.section == 3) {
        if (indexPath.row == 0) {
            __weak typeof(self) weakSelf = self;
            [LCMHHostBridge checkForLatestReleaseWithCompletion:^(NSString *latestTag, NSString *htmlURL, NSError *error) {
                if (error || latestTag.length == 0) { [weakSelf showAlertTitle:@"检查更新失败" message:error.localizedDescription ?: @"无法访问 GitHub"]; return; }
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
            [self syncRemoteProfilesTapped];
        } else if (indexPath.row == 2) {
            if (self.onRequestResetFloatingButton) self.onRequestResetFloatingButton();
            [self showAlertTitle:@"已重置" message:@"「Mod」悬浮按钮已恢复到右侧默认位置。"];
        } else if (indexPath.row == 3) {
            NSString *logs = LCMHReadRecentLogs(16 * 1024);
            UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"LCModHub 运行日志" message:logs preferredStyle:UIAlertControllerStyleAlert];
            [ac addAction:[UIAlertAction actionWithTitle:@"复制全部" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { UIPasteboard.generalPasteboard.string = logs; }]];
            [ac addAction:[UIAlertAction actionWithTitle:@"清空日志" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { LCMHClearLogs(); }]];
            [ac addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
            [self presentViewController:ac animated:YES completion:nil];
        } else if (indexPath.row == 4) {
            [[LCMHNexusClient sharedClient] purgeThumbnailCache];
            [self.installedPreviewCache removeAllObjects];
            [LCMHHostBridge purgeIconCache];
            [self showAlertTitle:@"已清理" message:@"缩略图与图标缓存已释放。"];
        }
    }
}

- (void)showModActionSheetForMod:(LCMHModRecord *)mod {
    if (!self.selectedGame) return;
    NSMutableString *detail = [NSMutableString stringWithFormat:@"摘要：%@\n大小：%@", mod.summary, LCMHFormatBytes(mod.sizeBytes)];
    if (mod.warnings.count > 0) [detail appendFormat:@"\n\n警告：\n%@", [mod.warnings componentsJoinedByString:@"\n"]];
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:mod.name message:detail preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"🔍 查看封面大图预览" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf loadPreviewImageForInstalledMod:mod completion:^(UIImage *image) {
            if (image) {
                [weakSelf presentFullscreenPreviewImage:image forMod:mod];
            } else {
                [weakSelf showAlertTitle:@"暂无封面图" message:@"该 Mod 压缩包和来源暂未提供预览图。"];
            }
        }];
    }]];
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
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"选择 Mod 适配引擎" message:@"通常保持「自动识别」即可。" preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    void (^apply)(NSInteger) = ^(NSInteger val) {
        LCMHGameOverrideConfig *ov = [[LCMHModManager sharedManager] overrideConfigForGameKey:weakSelf.selectedGame.gameKey];
        ov.adapterOverride = val;
        [[LCMHModManager sharedManager] setOverrideConfig:ov forGameKey:weakSelf.selectedGame.gameKey];
    };
    [ac addAction:[UIAlertAction actionWithTitle:@"自动识别（推荐）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { apply(-1); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"MHRise（PC .tex.28 转 Switch + 合并 PAK）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { apply(LCMHModAdapterMHRise); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"RE Engine Switch 2（PRAGMATA：PC 转 NSW2 + 自动挂载 PAK）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { apply(LCMHModAdapterREEngineNSW2); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"MHGU（data/mods 下划线开关 + .nro）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { apply(LCMHModAdapterMHGU); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"DmIOS Switch（mods/romfs 覆盖 + 自动 env.txt）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { apply(LCMHModAdapterSwitchOverlay); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"PC/原生移植（星露谷 / 边缘世界 / 杀戮尖塔2 / 暗黑地牢独立子目录）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { apply(LCMHModAdapterModSubfolder); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"通用目录（Documents/自定义子目录直拷）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { apply(LCMHModAdapterGenericFolder); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    ac.popoverPresentationController.sourceView = self.view;
    ac.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)editCustomSubdir {
    if (!self.selectedGame) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"自定义游戏内 Mod 子目录" message:@"相对于 Documents/，如 mods、Mods、data/mods（留空恢复默认）" preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) { tf.placeholder = @"mods"; tf.text = [[LCMHModManager sharedManager] effectiveModSubdirForGame:self.selectedGame]; }];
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
                                                                message:@"RE Engine 要求补丁号紧接官方补丁后不能跳号。若进游戏未生效，可切换 002 / 003 / 004 后点击「重新打包」。"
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

- (void)pickDownloaderConcurrency {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"内置多线程下载器并发数（类 Motrix）"
                                                                message:@"并发分片可大幅提升 N网/海外节点下载速度并在单线波动时自动断点续传。遇到限流节点会自动降速。"
                                                         preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    void (^setConns)(NSUInteger) = ^(NSUInteger n) {
        [LCMHModManager sharedManager].downloaderMaxConnections = n;
        [[LCMHModManager sharedManager] saveSettings];
        [weakSelf.settingsTable reloadData];
        [weakSelf.portalsTable reloadData];
    };
    [ac addAction:[UIAlertAction actionWithTitle:@"6 线程并发（推荐 · 平衡提速与防限流）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { setConns(6); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"8 线程并发（极速模式）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { setConns(8); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"4 线程并发（稳健模式）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { setConns(4); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"1 线程（纯单线程断点续传）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { setConns(1); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    ac.popoverPresentationController.sourceView = self.view;
    ac.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)editNexusApiKey {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"NexusMods 个人 API Key（选填）"
                                                                message:@"Premium 会员填写可一键直链下载；免费账号留空走内置浏览器接管下载。"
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

- (void)presentHealthCheckAndRepair {
    if (!self.selectedGame) return;
    LCMHGameEntry *game = self.selectedGame;
    [self showBusyAlertTitle:@"正在体检…" message:@"正在读取游戏本体 RomFS、env.txt、启动日志与贴图格式"];
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        LCMHHealthReport *report = [[LCMHModManager sharedManager] runHealthCheckForGame:game];
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf dismissBusyAlertWithCompletion:^{
                NSString *title = (report.errorCount > 0)
                    ? [NSString stringWithFormat:@"体检发现 %lu 项异常", (unsigned long)report.errorCount]
                    : (report.warningCount > 0)
                        ? [NSString stringWithFormat:@"体检发现 %lu 项提醒", (unsigned long)report.warningCount]
                        : @"✅ Mod 体检全部正常";
                UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                                            message:report.formattedReportText
                                                                     preferredStyle:UIAlertControllerStyleAlert];
                if (report.canAutoRepair) {
                    [ac addAction:[UIAlertAction actionWithTitle:@"🔧 一键自愈修复" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                        [weakSelf showBusyAlertTitle:@"正在自愈修复…" message:@"重新探测引擎、升级未转码 PC 贴图并重打包补丁"];
                        [[LCMHModManager sharedManager] repairAndReprobeGame:game completion:^(BOOL ok, NSString *summary) {
                            [weakSelf dismissBusyAlertWithCompletion:^{
                                [weakSelf showAlertTitle:ok ? @"✅ 自愈修复完成" : @"修复失败" message:summary ?: @""];
                            }];
                        }];
                    }]];
                }
                [ac addAction:[UIAlertAction actionWithTitle:@"复制诊断报告" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                    UIPasteboard.generalPasteboard.string = report.formattedReportText ?: @"";
                }]];
                [ac addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
                [weakSelf presentViewController:ac animated:YES completion:nil];
            }];
        });
    });
}

- (void)pickKPKAVersionOverride {
    if (!self.selectedGame) return;
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"设置 KPKA 补丁版本"
                                                                message:@"默认「自动探测」会直接读取游戏本体 re_chunk_000.pak 头决定 v4.0 或 v4.2，通常无需手动更改。"
                                                         preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    void (^apply)(NSInteger) = ^(NSInteger kv) {
        LCMHGameOverrideConfig *ov = [[LCMHModManager sharedManager] overrideConfigForGameKey:weakSelf.selectedGame.gameKey];
        ov.kpkaVersionOverride = kv;
        [[LCMHModManager sharedManager] setOverrideConfig:ov forGameKey:weakSelf.selectedGame.gameKey];
        [weakSelf.settingsTable reloadData];
    };
    [ac addAction:[UIAlertAction actionWithTitle:@"自动探测（推荐）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { apply(-1); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"强制 KPKA v4.2（Switch 2 / 识质存在）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { apply(2); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"强制 KPKA v4.0（Switch 1 / 怪猎崛起）" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { apply(0); }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    ac.popoverPresentationController.sourceView = self.view;
    ac.popoverPresentationController.sourceRect = CGRectMake(self.view.bounds.size.width / 2, self.view.bounds.size.height / 2, 1, 1);
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)syncRemoteProfilesTapped {
    [self showBusyAlertTitle:@"同步在线适配规则…" message:@"正在从 GitHub 拉取最新 profiles.json"];
    __weak typeof(self) weakSelf = self;
    LCMHSyncRemoteProfilesWithCompletion(^(BOOL success, NSUInteger profileCount, NSString *message) {
        [weakSelf dismissBusyAlertWithCompletion:^{
            if (success) {
                NSString *curKey = weakSelf.selectedGame.gameKey;
                weakSelf.games = [LCMHHostBridge scanInstalledGames];
                LCMHGameEntry *matched = nil;
                for (LCMHGameEntry *g in weakSelf.games) {
                    if ([g.gameKey isEqualToString:curKey]) { matched = g; break; }
                }
                weakSelf.selectedGame = matched ?: weakSelf.games.firstObject;
                [weakSelf rebuildGamePickerMenu];
                [weakSelf refreshInstalledMods];
                [weakSelf.settingsTable reloadData];
            }
            [weakSelf showAlertTitle:success ? @"规则同步成功" : @"规则同步失败" message:message ?: @""];
        }];
    });
}

#pragma mark - UICollectionView (Workshop Cards)

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return (NSInteger)self.displayedWorkshopMods.count;
}

- (__kindof UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    LCMHWorkshopCardCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"LCMHWorkshopCard" forIndexPath:indexPath];
    LCMHNexusModItem *mod = self.displayedWorkshopMods[(NSUInteger)indexPath.item];
    [cell configureWithMod:mod];

    if (indexPath.item >= (NSInteger)self.displayedWorkshopMods.count - 4 && !self.workshopLoading) {
        LCMHWorkshopSource src = [self currentSiteSource];
        BOOL canLoadMore = (src == LCMHWorkshopSourceGameBanana || src == LCMHWorkshopSourceGitHub || src == LCMHWorkshopSourceSteamWorkshop)
            ? self.gbHasMore
            : ((NSInteger)self.allWorkshopMods.count < self.workshopTotalCount);
        if (canLoadMore) [self fetchWorkshopNextPageReset:NO];
    }
    return cell;
}

- (CGSize)collectionView:(UICollectionView *)collectionView
                  layout:(UICollectionViewLayout *)collectionViewLayout
  sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    CGFloat totalW = collectionView.bounds.size.width;
    NSInteger cols = (totalW >= 620.0) ? 3 : 2;
    CGFloat itemW = floor((totalW - 28.0 - 12.0 * (cols - 1)) / cols);
    return CGSizeMake(MAX(120.0, itemW), 172.0);
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    if (!self.selectedGame || indexPath.item >= (NSInteger)self.displayedWorkshopMods.count) return;
    LCMHNexusModItem *mod = self.displayedWorkshopMods[(NSUInteger)indexPath.item];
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
    [self showBusyAlertTitle:title message:message completion:nil];
}

- (void)showBusyAlertTitle:(NSString *)title message:(NSString *)message completion:(nullable void (^)(void))completion {
    if (self.busyAlert) {
        self.busyAlert.title = title;
        self.busyAlert.message = message;
        if (completion) completion();
        return;
    }
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    self.busyAlert = ac;
    [self presentViewController:ac animated:YES completion:completion];
}

- (void)dismissBusyAlertWithCompletion:(void (^)(void))completion {
    if (!self.busyAlert) { if (completion) completion(); return; }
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
