#import "LCMHDownloadSheetVC.h"
#import "LCMHCommon.h"

@interface LCMHDownloadSheetVC ()
@property (nonatomic, strong) LCMHDownloadRequest *downloadRequest;
@property (nonatomic, copy) NSString *modTitle;
@property (nonatomic, strong, nullable) LCMHDownloadTask *downloadTask;

@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *fileLabel;
@property (nonatomic, strong) UILabel *modeBadgeLabel;
@property (nonatomic, strong) UILabel *speedLabel;
@property (nonatomic, strong) UILabel *statsLabel;
@property (nonatomic, strong) UIProgressView *progressView;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *pauseButton;
@property (nonatomic, strong) UIButton *linkCopyButton;
@property (nonatomic, strong) UIButton *cancelButton;
@property (nonatomic, copy) NSString *latestDirectURL;
@end

@implementation LCMHDownloadSheetVC

- (instancetype)initWithDownloadRequest:(LCMHDownloadRequest *)request
                               modTitle:(NSString *)modTitle {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _downloadRequest = request;
        _modTitle = modTitle.length > 0 ? modTitle : @"内置多线程下载器";
        _latestDirectURL = request.url.absoluteString ?: @"";
        self.modalPresentationStyle = UIModalPresentationOverFullScreen;
        self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:0.48];

    UIView *card = [UIView new];
    card.translatesAutoresizingMaskIntoConstraints = NO;
    card.backgroundColor = UIColor.secondarySystemBackgroundColor;
    card.layer.cornerRadius = 22;
    card.layer.masksToBounds = YES;
    card.layer.borderWidth = 0.8;
    card.layer.borderColor = [UIColor.separatorColor colorWithAlphaComponent:0.45].CGColor;
    [self.view addSubview:card];

    self.titleLabel = [UILabel new];
    self.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.titleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightBold];
    self.titleLabel.textColor = UIColor.labelColor;
    self.titleLabel.text = self.modTitle;
    self.titleLabel.numberOfLines = 2;
    [card addSubview:self.titleLabel];

    self.modeBadgeLabel = [UILabel new];
    self.modeBadgeLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.modeBadgeLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
    self.modeBadgeLabel.textColor = UIColor.whiteColor;
    self.modeBadgeLabel.backgroundColor = UIColor.systemTealColor;
    self.modeBadgeLabel.layer.cornerRadius = 8;
    self.modeBadgeLabel.layer.masksToBounds = YES;
    self.modeBadgeLabel.textAlignment = NSTextAlignmentCenter;
    self.modeBadgeLabel.text = [NSString stringWithFormat:@"  ⚡ 类 Motrix %lu 线程引擎  ", (unsigned long)MAX((NSUInteger)1, self.downloadRequest.maxConnections)];
    [card addSubview:self.modeBadgeLabel];

    self.fileLabel = [UILabel new];
    self.fileLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.fileLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    self.fileLabel.textColor = UIColor.secondaryLabelColor;
    self.fileLabel.numberOfLines = 2;
    self.fileLabel.text = [NSString stringWithFormat:@"%@ · %@",
                           self.downloadRequest.suggestedFileName.length ? self.downloadRequest.suggestedFileName : (self.downloadRequest.url.lastPathComponent ?: @"Mod"),
                           self.downloadRequest.url.host ?: @"CDN"];
    [card addSubview:self.fileLabel];

    self.speedLabel = [UILabel new];
    self.speedLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.speedLabel.font = [UIFont monospacedDigitSystemFontOfSize:24 weight:UIFontWeightBold];
    self.speedLabel.textColor = UIColor.systemTealColor;
    self.speedLabel.text = @"连接中…";
    [card addSubview:self.speedLabel];

    self.statsLabel = [UILabel new];
    self.statsLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.statsLabel.font = [UIFont monospacedDigitSystemFontOfSize:12.5 weight:UIFontWeightMedium];
    self.statsLabel.textColor = UIColor.secondaryLabelColor;
    self.statsLabel.text = @"0 KB / 计算大小中…";
    [card addSubview:self.statsLabel];

    self.progressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.progressView.translatesAutoresizingMaskIntoConstraints = NO;
    self.progressView.tintColor = UIColor.systemTealColor;
    self.progressView.trackTintColor = UIColor.tertiarySystemFillColor;
    self.progressView.layer.cornerRadius = 3;
    self.progressView.clipsToBounds = YES;
    [card addSubview:self.progressView];

    self.statusLabel = [UILabel new];
    self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightRegular];
    self.statusLabel.textColor = UIColor.secondaryLabelColor;
    self.statusLabel.numberOfLines = 2;
    self.statusLabel.text = @"正在探测服务器 Range 多线程分片支持…";
    [card addSubview:self.statusLabel];

    self.pauseButton = [self makeActionButtonTitle:@"暂停" tint:UIColor.systemTealColor action:@selector(pauseResumeTapped)];
    self.linkCopyButton = [self makeActionButtonTitle:@"复制直链" tint:UIColor.systemIndigoColor action:@selector(copyLinkTapped)];
    self.cancelButton = [self makeActionButtonTitle:@"取消" tint:UIColor.systemRedColor action:@selector(cancelTapped)];

    UIStackView *btnRow = [[UIStackView alloc] initWithArrangedSubviews:@[self.pauseButton, self.linkCopyButton, self.cancelButton]];
    btnRow.translatesAutoresizingMaskIntoConstraints = NO;
    btnRow.axis = UILayoutConstraintAxisHorizontal;
    btnRow.distribution = UIStackViewDistributionFillEqually;
    btnRow.spacing = 10;
    [card addSubview:btnRow];

    [NSLayoutConstraint activateConstraints:@[
        [card.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [card.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:22],
        [card.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-22],

        [self.titleLabel.topAnchor constraintEqualToAnchor:card.topAnchor constant:18],
        [self.titleLabel.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],
        [self.titleLabel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-18],

        [self.modeBadgeLabel.topAnchor constraintEqualToAnchor:self.titleLabel.bottomAnchor constant:8],
        [self.modeBadgeLabel.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],
        [self.modeBadgeLabel.heightAnchor constraintEqualToConstant:22],

        [self.fileLabel.topAnchor constraintEqualToAnchor:self.modeBadgeLabel.bottomAnchor constant:8],
        [self.fileLabel.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],
        [self.fileLabel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-18],

        [self.speedLabel.topAnchor constraintEqualToAnchor:self.fileLabel.bottomAnchor constant:14],
        [self.speedLabel.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],
        [self.speedLabel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-18],

        [self.statsLabel.topAnchor constraintEqualToAnchor:self.speedLabel.bottomAnchor constant:4],
        [self.statsLabel.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],
        [self.statsLabel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-18],

        [self.progressView.topAnchor constraintEqualToAnchor:self.statsLabel.bottomAnchor constant:10],
        [self.progressView.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],
        [self.progressView.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-18],
        [self.progressView.heightAnchor constraintEqualToConstant:6],

        [self.statusLabel.topAnchor constraintEqualToAnchor:self.progressView.bottomAnchor constant:8],
        [self.statusLabel.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],
        [self.statusLabel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-18],

        [btnRow.topAnchor constraintEqualToAnchor:self.statusLabel.bottomAnchor constant:16],
        [btnRow.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:18],
        [btnRow.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-18],
        [btnRow.heightAnchor constraintEqualToConstant:40],
        [btnRow.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-18],
    ]];

    [self startDownload];
}

- (UIButton *)makeActionButtonTitle:(NSString *)title tint:(UIColor *)tint action:(SEL)sel {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.titleLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
    [btn setTitle:title forState:UIControlStateNormal];
    btn.tintColor = tint;
    btn.backgroundColor = [tint colorWithAlphaComponent:0.14];
    btn.layer.cornerRadius = 11;
    [btn addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (void)startDownload {
    __weak typeof(self) weakSelf = self;
    self.downloadTask = [[LCMHDownloader sharedDownloader] startDownloadWithRequest:self.downloadRequest
                                                                           progress:^(LCMHDownloadProgress *p) {
        [weakSelf updateUIWithProgress:p];
    } completion:^(NSURL *localFileURL, NSString *fileName, NSError *error) {
        [weakSelf handleCompletionURL:localFileURL fileName:fileName error:error];
    }];
}

- (void)updateUIWithProgress:(LCMHDownloadProgress *)p {
    if (p.directURLString.length > 0) self.latestDirectURL = p.directURLString;
    if (p.resolvedFileName.length > 0) {
        NSURL *u = [NSURL URLWithString:self.latestDirectURL];
        self.fileLabel.text = [NSString stringWithFormat:@"%@ · %@", p.resolvedFileName, u.host ?: @"CDN"];
    }

    if (p.isPaused) {
        self.modeBadgeLabel.text = @"  ⏸️ 已暂停（可断点续传）  ";
        self.modeBadgeLabel.backgroundColor = UIColor.systemOrangeColor;
        self.speedLabel.text = @"已暂停";
    } else if (p.supportsMultiStream) {
        self.modeBadgeLabel.text = [NSString stringWithFormat:@"  ⚡ %lu 线程并发加速  ", (unsigned long)MAX((NSUInteger)1, p.activeConnections)];
        self.modeBadgeLabel.backgroundColor = UIColor.systemTealColor;
        self.speedLabel.text = (p.bytesPerSecond > 10.0)
            ? [NSString stringWithFormat:@"%@/s", LCMHFormatBytes((uint64_t)p.bytesPerSecond)]
            : @"加速连接中…";
    } else {
        self.modeBadgeLabel.text = @"  🚀 单线程断点续传直链  ";
        self.modeBadgeLabel.backgroundColor = UIColor.systemBlueColor;
        self.speedLabel.text = (p.bytesPerSecond > 10.0)
            ? [NSString stringWithFormat:@"%@/s", LCMHFormatBytes((uint64_t)p.bytesPerSecond)]
            : @"连接中…";
    }

    self.progressView.progress = (float)p.fraction;
    if (p.totalBytes > 0) {
        NSString *eta = @"";
        if (!p.isPaused && p.bytesPerSecond > 1024.0 && p.totalBytes > p.bytesDownloaded) {
            double secs = (double)(p.totalBytes - p.bytesDownloaded) / p.bytesPerSecond;
            if (secs < 60.0) eta = [NSString stringWithFormat:@" · 剩余 %.0f 秒", ceil(secs)];
            else eta = [NSString stringWithFormat:@" · 剩余 %.1f 分钟", secs / 60.0];
        }
        self.statsLabel.text = [NSString stringWithFormat:@"%@ / %@ (%.1f%%)%@",
                                LCMHFormatBytes((uint64_t)MAX(0, p.bytesDownloaded)),
                                LCMHFormatBytes((uint64_t)p.totalBytes),
                                p.fraction * 100.0,
                                eta];
    } else {
        self.statsLabel.text = [NSString stringWithFormat:@"已下载 %@", LCMHFormatBytes((uint64_t)MAX(0, p.bytesDownloaded))];
    }

    self.statusLabel.text = p.statusMessage;
    [self.pauseButton setTitle:(p.isPaused ? @"继续" : @"暂停") forState:UIControlStateNormal];
}

- (void)handleCompletionURL:(nullable NSURL *)localFileURL fileName:(nullable NSString *)fileName error:(nullable NSError *)error {
    if (localFileURL && !error) {
        void (^cb)(NSURL *, NSString *) = self.onDownloadFinished;
        NSString *fn = fileName.length ? fileName : localFileURL.lastPathComponent;
        [self dismissViewControllerAnimated:YES completion:^{
            if (cb) cb(localFileURL, fn);
        }];
        return;
    }

    if (error && error.code == LCMHDownloadErrorCancelled) {
        [self dismissViewControllerAnimated:YES completion:nil];
        return;
    }

    NSString *msg = error.localizedDescription ?: @"网络连接中断";
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"多线程下载未完成"
                                                                message:[NSString stringWithFormat:@"%@\n\n你也可以点击「重试」或「复制直链」粘贴到外部工具。", msg]
                                                         preferredStyle:UIAlertControllerStyleAlert];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"立即重试" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        [weakSelf startDownload];
    }]];
    if (self.onRequestWebFallback && error.code == LCMHDownloadErrorAuthOrExpired) {
        [ac addAction:[UIAlertAction actionWithTitle:@"改用浏览器直下" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            void (^fb)(NSURL *) = weakSelf.onRequestWebFallback;
            NSURL *u = weakSelf.downloadRequest.url;
            [weakSelf dismissViewControllerAnimated:YES completion:^{
                if (fb && u) fb(u);
            }];
        }]];
    }
    [ac addAction:[UIAlertAction actionWithTitle:@"复制直链" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        if (weakSelf.latestDirectURL.length > 0) {
            UIPasteboard.generalPasteboard.string = weakSelf.latestDirectURL;
        }
        [weakSelf dismissViewControllerAnimated:YES completion:nil];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        [weakSelf dismissViewControllerAnimated:YES completion:nil];
    }]];
    [self presentViewController:ac animated:YES completion:nil];
}

- (void)pauseResumeTapped {
    if (!self.downloadTask) return;
    if (self.downloadTask.isPaused) {
        [self.downloadTask resume];
    } else {
        [self.downloadTask pause];
    }
}

- (void)copyLinkTapped {
    if (self.latestDirectURL.length > 0) {
        UIPasteboard.generalPasteboard.string = self.latestDirectURL;
        self.statusLabel.text = @"✅ 已复制真实下载直链（也可粘贴到 Motrix / 迅雷等工具）";
        self.statusLabel.textColor = UIColor.systemGreenColor;
    }
}

- (void)cancelTapped {
    [self.downloadTask cancel];
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
