#import "LCMHNexusWebDownloadVC.h"
#import "LCMHCommon.h"
#import <WebKit/WebKit.h>

@interface LCMHNexusWebDownloadVC () <WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate>
@property (nonatomic, strong) NSURL *initialURL;
@property (nonatomic, copy) NSString *modTitle;
@property (nonatomic, copy, nullable) NSString *expectedFileName;

@property (nonatomic, strong) WKWebView *webView;
@property (nonatomic, strong) UIProgressView *pageProgress;
@property (nonatomic, strong) UIView *downloadBanner;
@property (nonatomic, strong) UILabel *downloadLabel;
@property (nonatomic, strong) UIProgressView *downloadProgress;

@property (nonatomic, strong, nullable) WKDownload *activeDownload;
@property (nonatomic, strong, nullable) NSURL *activeDownloadDestURL;
@property (nonatomic, copy, nullable) NSString *activeDownloadName;
@property (nonatomic, assign) BOOL observingDownloadProgress;
@end

@implementation LCMHNexusWebDownloadVC

- (instancetype)initWithInitialURL:(NSURL *)initialURL
                          modTitle:(NSString *)modTitle
                  expectedFileName:(nullable NSString *)expectedFileName {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _initialURL = initialURL;
        _modTitle = modTitle ?: @"NexusMods 下载";
        _expectedFileName = expectedFileName;
    }
    return self;
}

- (void)dealloc {
    @try {
        [self.webView removeObserver:self forKeyPath:@"estimatedProgress"];
    } @catch (__unused NSException *ex) {}
    [self stopObservingDownload];
}

- (void)stopObservingDownload {
    if (self.observingDownloadProgress && self.activeDownload) {
        @try {
            [self.activeDownload.progress removeObserver:self forKeyPath:@"fractionCompleted"];
        } @catch (__unused NSException *ex) {}
        self.observingDownloadProgress = NO;
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    self.title = self.modTitle;

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭"
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(closeTapped)];
    UIBarButtonItem *backBtn = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"chevron.backward"]
                                                                style:UIBarButtonItemStylePlain
                                                               target:self
                                                               action:@selector(goBackTapped)];
    UIBarButtonItem *reloadBtn = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.clockwise"]
                                                                  style:UIBarButtonItemStylePlain
                                                                 target:self
                                                                 action:@selector(reloadTapped)];
    self.navigationItem.rightBarButtonItems = @[reloadBtn, backBtn];

    // Hint bar
    UIView *tipBar = [UIView new];
    tipBar.translatesAutoresizingMaskIntoConstraints = NO;
    tipBar.backgroundColor = [UIColor.systemTealColor colorWithAlphaComponent:0.14];
    [self.view addSubview:tipBar];

    UILabel *tipLabel = [UILabel new];
    tipLabel.translatesAutoresizingMaskIntoConstraints = NO;
    tipLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    tipLabel.textColor = UIColor.labelColor;
    tipLabel.numberOfLines = 0;
    tipLabel.text = @"登录账号并点击下载（如 N网 Slow Download / 3DM / 香蕉网 / GitHub）后，ZIP / RAR / 7Z / PAK / 存档将被自动拦截接管并直接解压安装！";
    [tipBar addSubview:tipLabel];

    self.pageProgress = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleBar];
    self.pageProgress.translatesAutoresizingMaskIntoConstraints = NO;
    self.pageProgress.tintColor = UIColor.systemTealColor;
    [self.view addSubview:self.pageProgress];

    // Persistent WebKit store so user stays logged into NexusMods
    WKWebViewConfiguration *cfg = [WKWebViewConfiguration new];
    cfg.websiteDataStore = WKWebsiteDataStore.defaultDataStore;
    cfg.allowsInlineMediaPlayback = YES;
    self.webView = [[WKWebView alloc] initWithFrame:CGRectZero configuration:cfg];
    self.webView.translatesAutoresizingMaskIntoConstraints = NO;
    self.webView.navigationDelegate = self;
    self.webView.UIDelegate = self;
    self.webView.allowsBackForwardNavigationGestures = YES;
    [self.view addSubview:self.webView];

    // Download progress floating banner (hidden until download starts)
    self.downloadBanner = [UIView new];
    self.downloadBanner.translatesAutoresizingMaskIntoConstraints = NO;
    self.downloadBanner.hidden = YES;
    self.downloadBanner.layer.cornerRadius = 16;
    self.downloadBanner.layer.masksToBounds = YES;
    self.downloadBanner.backgroundColor = [UIColor.secondarySystemBackgroundColor colorWithAlphaComponent:0.96];
    self.downloadBanner.layer.borderWidth = 1.0;
    self.downloadBanner.layer.borderColor = [UIColor.systemTealColor colorWithAlphaComponent:0.45].CGColor;
    [self.view addSubview:self.downloadBanner];

    self.downloadLabel = [UILabel new];
    self.downloadLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.downloadLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    self.downloadLabel.textColor = UIColor.labelColor;
    self.downloadLabel.text = @"正在接收下载文件…";
    [self.downloadBanner addSubview:self.downloadLabel];

    self.downloadProgress = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.downloadProgress.translatesAutoresizingMaskIntoConstraints = NO;
    self.downloadProgress.tintColor = UIColor.systemTealColor;
    [self.downloadBanner addSubview:self.downloadProgress];

    [NSLayoutConstraint activateConstraints:@[
        [tipBar.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [tipBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [tipBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],

        [tipLabel.topAnchor constraintEqualToAnchor:tipBar.topAnchor constant:8],
        [tipLabel.bottomAnchor constraintEqualToAnchor:tipBar.bottomAnchor constant:-8],
        [tipLabel.leadingAnchor constraintEqualToAnchor:tipBar.leadingAnchor constant:14],
        [tipLabel.trailingAnchor constraintEqualToAnchor:tipBar.trailingAnchor constant:-14],

        [self.pageProgress.topAnchor constraintEqualToAnchor:tipBar.bottomAnchor],
        [self.pageProgress.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.pageProgress.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],

        [self.webView.topAnchor constraintEqualToAnchor:self.pageProgress.bottomAnchor],
        [self.webView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.webView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.webView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [self.downloadBanner.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16],
        [self.downloadBanner.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16],
        [self.downloadBanner.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor constant:-14],

        [self.downloadLabel.topAnchor constraintEqualToAnchor:self.downloadBanner.topAnchor constant:12],
        [self.downloadLabel.leadingAnchor constraintEqualToAnchor:self.downloadBanner.leadingAnchor constant:14],
        [self.downloadLabel.trailingAnchor constraintEqualToAnchor:self.downloadBanner.trailingAnchor constant:-14],

        [self.downloadProgress.topAnchor constraintEqualToAnchor:self.downloadLabel.bottomAnchor constant:8],
        [self.downloadProgress.leadingAnchor constraintEqualToAnchor:self.downloadBanner.leadingAnchor constant:14],
        [self.downloadProgress.trailingAnchor constraintEqualToAnchor:self.downloadBanner.trailingAnchor constant:-14],
        [self.downloadProgress.bottomAnchor constraintEqualToAnchor:self.downloadBanner.bottomAnchor constant:-12],
    ]];

    [self.webView addObserver:self forKeyPath:@"estimatedProgress" options:NSKeyValueObservingOptionNew context:nil];
    [self.webView loadRequest:[NSURLRequest requestWithURL:self.initialURL]];
}

- (void)closeTapped {
    if (self.activeDownload) {
        [self.activeDownload cancel:^(NSData * _Nullable resumeData) {}];
    }
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)goBackTapped {
    if (self.webView.canGoBack) [self.webView goBack];
}

- (void)reloadTapped {
    [self.webView reload];
}

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary<NSKeyValueChangeKey, id> *)change
                       context:(void *)context {
    if (object == self.webView && [keyPath isEqualToString:@"estimatedProgress"]) {
        float p = (float)self.webView.estimatedProgress;
        self.pageProgress.progress = p;
        self.pageProgress.hidden = (p >= 1.0f);
    } else if (self.activeDownload && object == self.activeDownload.progress && [keyPath isEqualToString:@"fractionCompleted"]) {
        double frac = self.activeDownload.progress.fractionCompleted;
        int64_t done = self.activeDownload.progress.completedUnitCount;
        int64_t total = self.activeDownload.progress.totalUnitCount;
        dispatch_async(dispatch_get_main_queue(), ^{
            self.downloadProgress.progress = (float)frac;
            if (total > 0) {
                self.downloadLabel.text = [NSString stringWithFormat:@"正在下载 %@ (%@ / %@)",
                                           self.activeDownloadName ?: @"Mod",
                                           LCMHFormatBytes((uint64_t)MAX(0, done)),
                                           LCMHFormatBytes((uint64_t)total)];
            } else {
                self.downloadLabel.text = [NSString stringWithFormat:@"正在下载 %@ (%.0f%%)",
                                           self.activeDownloadName ?: @"Mod", frac * 100.0];
            }
        });
    }
}

#pragma mark - WKUIDelegate (keep target="_blank" links inside this WebView)

- (nullable WKWebView *)webView:(WKWebView *)webView
 createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
            forNavigationAction:(WKNavigationAction *)navigationAction
                 windowFeatures:(WKWindowFeatures *)windowFeatures {
    if (!navigationAction.targetFrame.isMainFrame && navigationAction.request.URL) {
        [webView loadRequest:navigationAction.request];
    }
    return nil;
}

#pragma mark - WKNavigationDelegate (Intercept File Downloads)

- (void)webView:(WKWebView *)webView
decidePolicyForNavigationAction:(WKNavigationAction *)navigationAction
decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    if (navigationAction.shouldPerformDownload) {
        decisionHandler(WKNavigationActionPolicyDownload);
        return;
    }
    NSString *pathExt = navigationAction.request.URL.pathExtension.lowercaseString;
    if ([@[@"zip", @"rar", @"7z", @"tar", @"gz", @"tgz", @"xz", @"txz", @"pak", @"nro", @"bin"] containsObject:pathExt]) {
        decisionHandler(WKNavigationActionPolicyDownload);
        return;
    }
    decisionHandler(WKNavigationActionPolicyAllow);
}

- (void)webView:(WKWebView *)webView
decidePolicyForNavigationResponse:(WKNavigationResponse *)navigationResponse
decisionHandler:(void (^)(WKNavigationResponsePolicy))decisionHandler {
    if (!navigationResponse.canShowMIMEType) {
        decisionHandler(WKNavigationResponsePolicyDownload);
        return;
    }
    if ([navigationResponse.response isKindOfClass:NSHTTPURLResponse.class]) {
        NSHTTPURLResponse *http = (NSHTTPURLResponse *)navigationResponse.response;
        NSString *disp = [http.allHeaderFields[@"Content-Disposition"] lowercaseString];
        if ([disp containsString:@"attachment"]) {
            decisionHandler(WKNavigationResponsePolicyDownload);
            return;
        }
    }
    decisionHandler(WKNavigationResponsePolicyAllow);
}

- (void)webView:(WKWebView *)webView navigationAction:(WKNavigationAction *)navigationAction didBecomeDownload:(WKDownload *)download {
    [self attachDownload:download];
}

- (void)webView:(WKWebView *)webView navigationResponse:(WKNavigationResponse *)navigationResponse didBecomeDownload:(WKDownload *)download {
    [self attachDownload:download];
}

- (void)attachDownload:(WKDownload *)download {
    [self stopObservingDownload];
    self.activeDownload = download;
    download.delegate = self;
    [download.progress addObserver:self forKeyPath:@"fractionCompleted" options:NSKeyValueObservingOptionNew context:nil];
    self.observingDownloadProgress = YES;
    self.downloadBanner.hidden = NO;
    self.downloadProgress.progress = 0.0f;
    self.downloadLabel.text = @"已接管下载，正在缓冲…";
}

#pragma mark - WKDownloadDelegate

- (void)download:(WKDownload *)download
decideDestinationUsingResponse:(NSURLResponse *)response
suggestedFilename:(NSString *)suggestedFilename
completionHandler:(void (^)(NSURL * _Nullable))completionHandler {
    NSString *name = suggestedFilename.length > 0 ? suggestedFilename : (self.expectedFileName ?: @"nexus_mod.zip");
    self.activeDownloadName = name;
    NSString *ext = name.pathExtension;
    NSString *stem = LCMHSanitizeIdentifier(name.stringByDeletingPathExtension);
    NSString *unique = ext.length > 0
        ? [NSString stringWithFormat:@"%@_%@.%@", stem, [NSUUID.UUID.UUIDString substringToIndex:6], ext]
        : [NSString stringWithFormat:@"%@_%@", stem, [NSUUID.UUID.UUIDString substringToIndex:6]];

    NSURL *dest = [LCMHDownloadsDirectoryURL() URLByAppendingPathComponent:unique];
    [NSFileManager.defaultManager removeItemAtURL:dest error:nil];
    self.activeDownloadDestURL = dest;

    dispatch_async(dispatch_get_main_queue(), ^{
        self.downloadLabel.text = [NSString stringWithFormat:@"正在下载 %@…", name];
    });
    completionHandler(dest);
}

- (void)downloadDidFinish:(WKDownload *)download {
    [self stopObservingDownload];
    NSURL *dest = self.activeDownloadDestURL;
    NSString *name = self.activeDownloadName ?: dest.lastPathComponent;
    self.activeDownload = nil;

    dispatch_async(dispatch_get_main_queue(), ^{
        self.downloadProgress.progress = 1.0f;
        self.downloadLabel.text = @"下载完成，正在自动导入安装…";
        void (^cb)(NSURL *, NSString *) = self.onDownloadCompleted;
        [self dismissViewControllerAnimated:YES completion:^{
            if (cb && dest) cb(dest, name);
        }];
    });
}

- (void)download:(WKDownload *)download didFailWithError:(NSError *)error resumeData:(nullable NSData *)resumeData {
    [self stopObservingDownload];
    self.activeDownload = nil;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.downloadBanner.hidden = YES;
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"下载中断"
                                                                    message:error.localizedDescription ?: @"网络连接中断，请重试。"
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
    });
}

@end
