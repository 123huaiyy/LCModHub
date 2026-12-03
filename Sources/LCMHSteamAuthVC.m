#import "LCMHSteamAuthVC.h"
#import <CoreImage/CoreImage.h>
#import <QuartzCore/QuartzCore.h>

@interface LCMHSteamAuthVC ()
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *mainStack;
@property (nonatomic, strong) UIView *accountCard;
@property (nonatomic, strong) UILabel *accountTitleLabel;
@property (nonatomic, strong) UILabel *accountSubLabel;

@property (nonatomic, strong) UISegmentedControl *modeControl;
@property (nonatomic, strong) UIView *qrContainer;
@property (nonatomic, strong) UIImageView *qrImageView;
@property (nonatomic, strong) UILabel *qrStatusLabel;
@property (nonatomic, strong) UIButton *openSteamAppButton;
@property (nonatomic, strong) UIButton *refreshQRButton;

@property (nonatomic, strong) UIView *credContainer;
@property (nonatomic, strong) UITextField *usernameField;
@property (nonatomic, strong) UITextField *passwordField;
@property (nonatomic, strong) UIButton *credLoginButton;
@property (nonatomic, strong) UILabel *credStatusLabel;

@property (nonatomic, strong, nullable) LCMHSteamQRSession *activeQRSession;
@property (nonatomic, strong, nullable) LCMHSteamCredSession *activeCredSession;
@property (nonatomic, strong, nullable) NSTimer *pollTimer;
@property (nonatomic, assign) BOOL pollInFlight;
@end

@implementation LCMHSteamAuthVC

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.title = @"Steam 正版账号登录";

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭"
                                                                             style:UIBarButtonItemStyleDone
                                                                            target:self
                                                                            action:@selector(closeTapped)];
    [self buildUI];
    [self refreshAccountStateUI];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self stopPolling];
}

- (void)dealloc {
    [self stopPolling];
}

- (void)closeTapped {
    [self stopPolling];
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)buildUI {
    self.scrollView = [UIScrollView new];
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    [self.view addSubview:self.scrollView];

    self.mainStack = [UIStackView new];
    self.mainStack.translatesAutoresizingMaskIntoConstraints = NO;
    self.mainStack.axis = UILayoutConstraintAxisVertical;
    self.mainStack.spacing = 14;
    [self.scrollView addSubview:self.mainStack];

    [NSLayoutConstraint activateConstraints:@[
        [self.scrollView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [self.mainStack.topAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.topAnchor constant:16],
        [self.mainStack.leadingAnchor constraintEqualToAnchor:self.scrollView.frameLayoutGuide.leadingAnchor constant:16],
        [self.mainStack.trailingAnchor constraintEqualToAnchor:self.scrollView.frameLayoutGuide.trailingAnchor constant:-16],
        [self.mainStack.bottomAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.bottomAnchor constant:-28],
    ]];

    // 1. Mandatory Legitimate Ownership Notice Banner
    UIView *noticeCard = [UIView new];
    noticeCard.backgroundColor = [UIColor.systemBlueColor colorWithAlphaComponent:0.11];
    noticeCard.layer.cornerRadius = 14;
    noticeCard.layer.borderWidth = 0.8;
    noticeCard.layer.borderColor = [UIColor.systemBlueColor colorWithAlphaComponent:0.35].CGColor;

    UILabel *noticeLbl = [UILabel new];
    noticeLbl.translatesAutoresizingMaskIntoConstraints = NO;
    noticeLbl.numberOfLines = 0;
    noticeLbl.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
    noticeLbl.textColor = UIColor.labelColor;
    noticeLbl.text = @"🛡️ 正版游戏所有权校验说明\n• Steam 创意工坊严格走 Valve 官方 SteamPipe 协议，需验证登录账号是否拥有对应正版游戏。\n• 若账号未购买该游戏（或没有对应正版账号），Steam 服务器将拒绝下发解密密钥，无法下载。\n• 令牌仅加密存于本机 iOS 钥匙串，绝不上传至任何第三方服务器。";
    [noticeCard addSubview:noticeLbl];
    [NSLayoutConstraint activateConstraints:@[
        [noticeLbl.topAnchor constraintEqualToAnchor:noticeCard.topAnchor constant:12],
        [noticeLbl.bottomAnchor constraintEqualToAnchor:noticeCard.bottomAnchor constant:-12],
        [noticeLbl.leadingAnchor constraintEqualToAnchor:noticeCard.leadingAnchor constant:12],
        [noticeLbl.trailingAnchor constraintEqualToAnchor:noticeCard.trailingAnchor constant:-12],
    ]];
    [self.mainStack addArrangedSubview:noticeCard];

    // 2. Logged-In Account Card
    self.accountCard = [UIView new];
    self.accountCard.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    self.accountCard.layer.cornerRadius = 14;
    self.accountCard.layer.borderWidth = 0.6;
    self.accountCard.layer.borderColor = [UIColor.systemGreenColor colorWithAlphaComponent:0.45].CGColor;

    self.accountTitleLabel = [UILabel new];
    self.accountTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.accountTitleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];
    self.accountTitleLabel.textColor = UIColor.systemGreenColor;

    self.accountSubLabel = [UILabel new];
    self.accountSubLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.accountSubLabel.font = [UIFont systemFontOfSize:12.5];
    self.accountSubLabel.textColor = UIColor.secondaryLabelColor;
    self.accountSubLabel.numberOfLines = 0;

    UIButton *logoutBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    logoutBtn.translatesAutoresizingMaskIntoConstraints = NO;
    [logoutBtn setTitle:@"退出当前 Steam 账号" forState:UIControlStateNormal];
    logoutBtn.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    logoutBtn.backgroundColor = [UIColor.systemRedColor colorWithAlphaComponent:0.12];
    logoutBtn.tintColor = UIColor.systemRedColor;
    logoutBtn.layer.cornerRadius = 10;
    [logoutBtn addTarget:self action:@selector(logoutTapped) forControlEvents:UIControlEventTouchUpInside];

    [self.accountCard addSubview:self.accountTitleLabel];
    [self.accountCard addSubview:self.accountSubLabel];
    [self.accountCard addSubview:logoutBtn];
    [NSLayoutConstraint activateConstraints:@[
        [self.accountTitleLabel.topAnchor constraintEqualToAnchor:self.accountCard.topAnchor constant:14],
        [self.accountTitleLabel.leadingAnchor constraintEqualToAnchor:self.accountCard.leadingAnchor constant:14],
        [self.accountTitleLabel.trailingAnchor constraintEqualToAnchor:self.accountCard.trailingAnchor constant:-14],

        [self.accountSubLabel.topAnchor constraintEqualToAnchor:self.accountTitleLabel.bottomAnchor constant:4],
        [self.accountSubLabel.leadingAnchor constraintEqualToAnchor:self.accountCard.leadingAnchor constant:14],
        [self.accountSubLabel.trailingAnchor constraintEqualToAnchor:self.accountCard.trailingAnchor constant:-14],

        [logoutBtn.topAnchor constraintEqualToAnchor:self.accountSubLabel.bottomAnchor constant:12],
        [logoutBtn.leadingAnchor constraintEqualToAnchor:self.accountCard.leadingAnchor constant:14],
        [logoutBtn.trailingAnchor constraintEqualToAnchor:self.accountCard.trailingAnchor constant:-14],
        [logoutBtn.heightAnchor constraintEqualToConstant:42],
        [logoutBtn.bottomAnchor constraintEqualToAnchor:self.accountCard.bottomAnchor constant:-14],
    ]];
    [self.mainStack addArrangedSubview:self.accountCard];

    // 3. Mode Switcher (QR / App Approval vs Username + Password)
    self.modeControl = [[UISegmentedControl alloc] initWithItems:@[@"📱 扫码 / App 批准（推荐）", @"🔑 账号密码登录"]];
    self.modeControl.selectedSegmentIndex = 0;
    [self.modeControl addTarget:self action:@selector(modeChanged) forControlEvents:UIControlEventValueChanged];
    [self.mainStack addArrangedSubview:self.modeControl];

    // 4. QR / Mobile App Container
    self.qrContainer = [UIView new];
    self.qrContainer.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    self.qrContainer.layer.cornerRadius = 16;

    UIView *qrFrame = [UIView new];
    qrFrame.translatesAutoresizingMaskIntoConstraints = NO;
    qrFrame.backgroundColor = UIColor.whiteColor;
    qrFrame.layer.cornerRadius = 14;
    qrFrame.layer.borderWidth = 0.8;
    qrFrame.layer.borderColor = [UIColor.separatorColor colorWithAlphaComponent:0.4].CGColor;

    self.qrImageView = [UIImageView new];
    self.qrImageView.translatesAutoresizingMaskIntoConstraints = NO;
    self.qrImageView.contentMode = UIViewContentModeScaleAspectFit;
    self.qrImageView.layer.magnificationFilter = kCAFilterNearest;
    [qrFrame addSubview:self.qrImageView];

    self.qrStatusLabel = [UILabel new];
    self.qrStatusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.qrStatusLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    self.qrStatusLabel.textColor = UIColor.secondaryLabelColor;
    self.qrStatusLabel.textAlignment = NSTextAlignmentCenter;
    self.qrStatusLabel.numberOfLines = 0;
    self.qrStatusLabel.text = @"正在向 Steam 请求登录二维码…";

    self.openSteamAppButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.openSteamAppButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.openSteamAppButton setTitle:@"📱 在本机 Steam App 中一键批准登录" forState:UIControlStateNormal];
    self.openSteamAppButton.titleLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightBold];
    self.openSteamAppButton.backgroundColor = UIColor.systemBlueColor;
    self.openSteamAppButton.tintColor = UIColor.whiteColor;
    self.openSteamAppButton.layer.cornerRadius = 12;
    self.openSteamAppButton.enabled = NO;
    [self.openSteamAppButton addTarget:self action:@selector(openSteamAppTapped) forControlEvents:UIControlEventTouchUpInside];

    self.refreshQRButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.refreshQRButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.refreshQRButton setTitle:@"刷新二维码" forState:UIControlStateNormal];
    self.refreshQRButton.titleLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
    [self.refreshQRButton addTarget:self action:@selector(startQRSession) forControlEvents:UIControlEventTouchUpInside];

    [self.qrContainer addSubview:qrFrame];
    [self.qrContainer addSubview:self.qrStatusLabel];
    [self.qrContainer addSubview:self.openSteamAppButton];
    [self.qrContainer addSubview:self.refreshQRButton];

    [NSLayoutConstraint activateConstraints:@[
        [qrFrame.topAnchor constraintEqualToAnchor:self.qrContainer.topAnchor constant:18],
        [qrFrame.centerXAnchor constraintEqualToAnchor:self.qrContainer.centerXAnchor],
        [qrFrame.widthAnchor constraintEqualToConstant:208],
        [qrFrame.heightAnchor constraintEqualToConstant:208],

        [self.qrImageView.topAnchor constraintEqualToAnchor:qrFrame.topAnchor constant:12],
        [self.qrImageView.bottomAnchor constraintEqualToAnchor:qrFrame.bottomAnchor constant:-12],
        [self.qrImageView.leadingAnchor constraintEqualToAnchor:qrFrame.leadingAnchor constant:12],
        [self.qrImageView.trailingAnchor constraintEqualToAnchor:qrFrame.trailingAnchor constant:-12],

        [self.qrStatusLabel.topAnchor constraintEqualToAnchor:qrFrame.bottomAnchor constant:12],
        [self.qrStatusLabel.leadingAnchor constraintEqualToAnchor:self.qrContainer.leadingAnchor constant:16],
        [self.qrStatusLabel.trailingAnchor constraintEqualToAnchor:self.qrContainer.trailingAnchor constant:-16],

        [self.openSteamAppButton.topAnchor constraintEqualToAnchor:self.qrStatusLabel.bottomAnchor constant:12],
        [self.openSteamAppButton.leadingAnchor constraintEqualToAnchor:self.qrContainer.leadingAnchor constant:16],
        [self.openSteamAppButton.trailingAnchor constraintEqualToAnchor:self.qrContainer.trailingAnchor constant:-16],
        [self.openSteamAppButton.heightAnchor constraintEqualToConstant:46],

        [self.refreshQRButton.topAnchor constraintEqualToAnchor:self.openSteamAppButton.bottomAnchor constant:6],
        [self.refreshQRButton.centerXAnchor constraintEqualToAnchor:self.qrContainer.centerXAnchor],
        [self.refreshQRButton.bottomAnchor constraintEqualToAnchor:self.qrContainer.bottomAnchor constant:-12],
    ]];
    [self.mainStack addArrangedSubview:self.qrContainer];

    // 5. Credentials Container
    self.credContainer = [UIView new];
    self.credContainer.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    self.credContainer.layer.cornerRadius = 16;

    self.usernameField = [UITextField new];
    self.usernameField.translatesAutoresizingMaskIntoConstraints = NO;
    self.usernameField.placeholder = @"Steam 登录用户名（非昵称）";
    self.usernameField.borderStyle = UITextBorderStyleRoundedRect;
    self.usernameField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.usernameField.autocorrectionType = UITextAutocorrectionTypeNo;

    self.passwordField = [UITextField new];
    self.passwordField.translatesAutoresizingMaskIntoConstraints = NO;
    self.passwordField.placeholder = @"Steam 密码（RSA 加密直传 Valve 官方）";
    self.passwordField.borderStyle = UITextBorderStyleRoundedRect;
    self.passwordField.secureTextEntry = YES;
    self.passwordField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.passwordField.autocorrectionType = UITextAutocorrectionTypeNo;

    self.credLoginButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.credLoginButton.translatesAutoresizingMaskIntoConstraints = NO;
    [self.credLoginButton setTitle:@"登录 Steam 账号" forState:UIControlStateNormal];
    self.credLoginButton.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
    self.credLoginButton.backgroundColor = UIColor.systemBlueColor;
    self.credLoginButton.tintColor = UIColor.whiteColor;
    self.credLoginButton.layer.cornerRadius = 12;
    [self.credLoginButton addTarget:self action:@selector(credLoginTapped) forControlEvents:UIControlEventTouchUpInside];

    self.credStatusLabel = [UILabel new];
    self.credStatusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.credStatusLabel.font = [UIFont systemFontOfSize:12.5];
    self.credStatusLabel.textColor = UIColor.secondaryLabelColor;
    self.credStatusLabel.numberOfLines = 0;
    self.credStatusLabel.text = @"支持 Steam Guard 手机令牌、邮箱验证码与 Steam 手机 App 确认。";

    [self.credContainer addSubview:self.usernameField];
    [self.credContainer addSubview:self.passwordField];
    [self.credContainer addSubview:self.credLoginButton];
    [self.credContainer addSubview:self.credStatusLabel];

    [NSLayoutConstraint activateConstraints:@[
        [self.usernameField.topAnchor constraintEqualToAnchor:self.credContainer.topAnchor constant:16],
        [self.usernameField.leadingAnchor constraintEqualToAnchor:self.credContainer.leadingAnchor constant:14],
        [self.usernameField.trailingAnchor constraintEqualToAnchor:self.credContainer.trailingAnchor constant:-14],
        [self.usernameField.heightAnchor constraintEqualToConstant:44],

        [self.passwordField.topAnchor constraintEqualToAnchor:self.usernameField.bottomAnchor constant:10],
        [self.passwordField.leadingAnchor constraintEqualToAnchor:self.credContainer.leadingAnchor constant:14],
        [self.passwordField.trailingAnchor constraintEqualToAnchor:self.credContainer.trailingAnchor constant:-14],
        [self.passwordField.heightAnchor constraintEqualToConstant:44],

        [self.credLoginButton.topAnchor constraintEqualToAnchor:self.passwordField.bottomAnchor constant:14],
        [self.credLoginButton.leadingAnchor constraintEqualToAnchor:self.credContainer.leadingAnchor constant:14],
        [self.credLoginButton.trailingAnchor constraintEqualToAnchor:self.credContainer.trailingAnchor constant:-14],
        [self.credLoginButton.heightAnchor constraintEqualToConstant:46],

        [self.credStatusLabel.topAnchor constraintEqualToAnchor:self.credLoginButton.bottomAnchor constant:10],
        [self.credStatusLabel.leadingAnchor constraintEqualToAnchor:self.credContainer.leadingAnchor constant:14],
        [self.credStatusLabel.trailingAnchor constraintEqualToAnchor:self.credContainer.trailingAnchor constant:-14],
        [self.credStatusLabel.bottomAnchor constraintEqualToAnchor:self.credContainer.bottomAnchor constant:-16],
    ]];
    [self.mainStack addArrangedSubview:self.credContainer];
}

- (void)refreshAccountStateUI {
    LCMHSteamAccountInfo *acc = [[LCMHSteamWorkshopClient sharedClient] currentAccount];
    BOOL loggedIn = (acc != nil);
    self.accountCard.hidden = !loggedIn;
    self.modeControl.hidden = loggedIn;

    if (loggedIn) {
        [self stopPolling];
        self.qrContainer.hidden = YES;
        self.credContainer.hidden = YES;
        self.accountTitleLabel.text = [NSString stringWithFormat:@"✅ 已登录：%@", acc.accountName];
        self.accountSubLabel.text = [NSString stringWithFormat:@"SteamID64：%llu\n下载创意工坊 Mod 时，将使用此账号向 Valve 官方服务器校验游戏所有权并获取解密密钥。", acc.steamId64];
    } else {
        [self modeChanged];
    }
}

- (void)modeChanged {
    [self stopPolling];
    BOOL isQR = (self.modeControl.selectedSegmentIndex == 0);
    self.qrContainer.hidden = !isQR;
    self.credContainer.hidden = isQR;
    if (isQR && ![[LCMHSteamWorkshopClient sharedClient] isLoggedIn]) {
        [self startQRSession];
    }
}

- (void)logoutTapped {
    [[LCMHSteamWorkshopClient sharedClient] signOut];
    if (self.onAuthStateChanged) self.onAuthStateChanged(nil);
    [self refreshAccountStateUI];
}

#pragma mark - QR / Mobile App Approval

- (nullable UIImage *)renderQRCodeImageForString:(NSString *)str {
    NSData *data = [str dataUsingEncoding:NSUTF8StringEncoding];
    if (!data) return nil;
    CIFilter *filter = [CIFilter filterWithName:@"CIQRCodeGenerator"];
    [filter setValue:data forKey:@"inputMessage"];
    [filter setValue:@"M" forKey:@"inputCorrectionLevel"];
    CIImage *ci = filter.outputImage;
    if (!ci) return nil;
    CGAffineTransform scale = CGAffineTransformMakeScale(8.0, 8.0);
    CIImage *scaled = [ci imageByApplyingTransform:scale];
    CIContext *ctx = [CIContext contextWithOptions:nil];
    CGImageRef cg = [ctx createCGImage:scaled fromRect:scaled.extent];
    if (!cg) return nil;
    UIImage *img = [UIImage imageWithCGImage:cg];
    CGImageRelease(cg);
    return img;
}

- (void)startQRSession {
    [self stopPolling];
    self.activeQRSession = nil;
    self.openSteamAppButton.enabled = NO;
    self.qrImageView.image = nil;
    self.qrStatusLabel.textColor = UIColor.secondaryLabelColor;
    self.qrStatusLabel.text = @"正在连接 Valve 官方登录服务生成二维码…";

    __weak typeof(self) weakSelf = self;
    [[LCMHSteamWorkshopClient sharedClient] beginQRAuthSessionWithCompletion:^(LCMHSteamQRSession *session, NSError *error) {
        if (!weakSelf) return;
        if (error || !session) {
            weakSelf.qrStatusLabel.textColor = UIColor.systemRedColor;
            weakSelf.qrStatusLabel.text = [NSString stringWithFormat:@"二维码获取失败：%@\n请检查网络后点下方刷新，或切换账号密码登录。", error.localizedDescription ?: @"网络超时"];
            return;
        }
        weakSelf.activeQRSession = session;
        weakSelf.qrImageView.image = [weakSelf renderQRCodeImageForString:session.challengeURL];
        weakSelf.openSteamAppButton.enabled = YES;
        weakSelf.qrStatusLabel.textColor = UIColor.secondaryLabelColor;
        weakSelf.qrStatusLabel.text = @"用 Steam 手机 App 扫描上方二维码，或直接点击下方按钮在本机 Steam App 中批准登录。";
        [weakSelf startPollingWithClientId:session.clientId requestId:session.requestId interval:session.pollInterval isQR:YES];
    }];
}

- (void)openSteamAppTapped {
    NSString *u = self.activeQRSession.challengeURL;
    if (u.length == 0) return;
    NSURL *url = [NSURL URLWithString:u];
    if (url) {
        [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
    }
}

#pragma mark - Credentials + Steam Guard

- (void)credLoginTapped {
    [self.view endEditing:YES];
    NSString *user = self.usernameField.text ?: @"";
    NSString *pass = self.passwordField.text ?: @"";
    if (user.length == 0 || pass.length == 0) {
        self.credStatusLabel.textColor = UIColor.systemRedColor;
        self.credStatusLabel.text = @"请完整输入 Steam 账号与密码。";
        return;
    }

    self.credLoginButton.enabled = NO;
    self.credStatusLabel.textColor = UIColor.secondaryLabelColor;
    self.credStatusLabel.text = @"正在通过 RSA 公钥加密连接 Steam 登录服务…";

    __weak typeof(self) weakSelf = self;
    [[LCMHSteamWorkshopClient sharedClient] beginCredentialsAuthWithUsername:user password:pass completion:^(LCMHSteamCredSession *session, NSError *error) {
        if (!weakSelf) return;
        weakSelf.credLoginButton.enabled = YES;
        if (error || !session) {
            weakSelf.credStatusLabel.textColor = UIColor.systemRedColor;
            weakSelf.credStatusLabel.text = error.localizedDescription ?: @"登录失败";
            return;
        }
        weakSelf.activeCredSession = session;
        if (session.requiresDeviceCode || session.requiresEmailCode) {
            BOOL isEmail = !session.requiresDeviceCode && session.requiresEmailCode;
            NSString *promptMsg = isEmail
                ? [NSString stringWithFormat:@"Steam 已向您的邮箱（%@）发送验证码，请输入：", session.associatedMessage ?: @"绑定邮箱"]
                : @"请输入 Steam 手机令牌显示的 5 位验证码（如您已在 Steam App 直接点击批准也可取消并等待）：";
            weakSelf.credStatusLabel.textColor = UIColor.systemBlueColor;
            weakSelf.credStatusLabel.text = session.requiresDeviceConfirmation
                ? @"等待 Steam 手机令牌验证码或 App 确认中…"
                : @"请输入 Steam Guard 验证码完成登录…";
            [weakSelf startPollingWithClientId:session.clientId requestId:session.requestId interval:session.pollInterval isQR:NO];
            [weakSelf promptGuardCodeForSession:session isEmail:isEmail message:promptMsg];
        } else if (session.requiresDeviceConfirmation) {
            weakSelf.credStatusLabel.textColor = UIColor.systemBlueColor;
            weakSelf.credStatusLabel.text = @"请在 Steam 手机 App 中点击「批准登录」，批准后本页会自动完成登录…";
            [weakSelf startPollingWithClientId:session.clientId requestId:session.requestId interval:session.pollInterval isQR:NO];
        } else {
            weakSelf.credStatusLabel.textColor = UIColor.systemBlueColor;
            weakSelf.credStatusLabel.text = @"正在完成会话授权…";
            [weakSelf startPollingWithClientId:session.clientId requestId:session.requestId interval:2.0 isQR:NO];
        }
    }];
}

- (void)promptGuardCodeForSession:(LCMHSteamCredSession *)session isEmail:(BOOL)isEmail message:(NSString *)msg {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Steam Guard 安全验证" message:msg preferredStyle:UIAlertControllerStyleAlert];
    [ac addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"5 位验证码（如 A1B2C）";
        tf.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
    __weak typeof(self) weakSelf = self;
    [ac addAction:[UIAlertAction actionWithTitle:@"提交验证" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        NSString *code = ac.textFields.firstObject.text ?: @"";
        [[LCMHSteamWorkshopClient sharedClient] submitSteamGuardCode:code forSession:session isEmailCode:isEmail completion:^(BOOL accepted, NSError *error) {
            if (!weakSelf) return;
            if (!accepted) {
                weakSelf.credStatusLabel.textColor = UIColor.systemRedColor;
                weakSelf.credStatusLabel.text = error.localizedDescription ?: @"验证码无效";
                [weakSelf promptGuardCodeForSession:session isEmail:isEmail message:(error.localizedDescription ?: @"验证码错误，请重试：")];
            } else {
                weakSelf.credStatusLabel.textColor = UIColor.systemBlueColor;
                weakSelf.credStatusLabel.text = @"验证码已通过，正在获取会话令牌…";
                [weakSelf pollOnceClientId:session.clientId requestId:session.requestId isQR:NO];
            }
        }];
    }]];
    [ac addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

#pragma mark - Session Polling

- (void)stopPolling {
    [self.pollTimer invalidate];
    self.pollTimer = nil;
    self.pollInFlight = NO;
}

- (void)startPollingWithClientId:(uint64_t)clientId requestId:(NSData *)requestId interval:(NSTimeInterval)interval isQR:(BOOL)isQR {
    [self stopPolling];
    NSTimeInterval iv = MAX(2.0, MIN(10.0, interval));
    __weak typeof(self) weakSelf = self;
    self.pollTimer = [NSTimer scheduledTimerWithTimeInterval:iv repeats:YES block:^(NSTimer *t) {
        LCMHSteamAuthVC *s = weakSelf;
        if (!s) { [t invalidate]; return; }
        uint64_t cid = isQR ? (s.activeQRSession.clientId ?: clientId) : clientId;
        [s pollOnceClientId:cid requestId:requestId isQR:isQR];
    }];
}

- (void)pollOnceClientId:(uint64_t)clientId requestId:(NSData *)requestId isQR:(BOOL)isQR {
    if (self.pollInFlight) return;
    self.pollInFlight = YES;
    __weak typeof(self) weakSelf = self;
    [[LCMHSteamWorkshopClient sharedClient] pollAuthSessionWithClientId:clientId
                                                              requestId:requestId
                                                             completion:^(BOOL completed,
                                                                          NSString *rotatedChallengeURL,
                                                                          uint64_t rotatedClientId,
                                                                          LCMHSteamAccountInfo *account,
                                                                          NSError *error) {
        if (!weakSelf) return;
        weakSelf.pollInFlight = NO;
        if (error) {
            [weakSelf stopPolling];
            UILabel *lbl = isQR ? weakSelf.qrStatusLabel : weakSelf.credStatusLabel;
            lbl.textColor = UIColor.systemRedColor;
            lbl.text = error.localizedDescription ?: @"登录会话已失效";
            return;
        }
        if (completed && account) {
            [weakSelf stopPolling];
            if (weakSelf.onAuthStateChanged) weakSelf.onAuthStateChanged(account);
            [weakSelf refreshAccountStateUI];
            UIAlertController *ok = [UIAlertController alertControllerWithTitle:@"✅ Steam 登录成功"
                                                                        message:[NSString stringWithFormat:@"已登录账号：%@\n现在可直接在 Steam 创意工坊下载该账号已拥有的正版游戏 Mod！", account.accountName]
                                                                 preferredStyle:UIAlertControllerStyleAlert];
            [ok addAction:[UIAlertAction actionWithTitle:@"太棒了" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                [weakSelf dismissViewControllerAnimated:YES completion:nil];
            }]];
            [weakSelf presentViewController:ok animated:YES completion:nil];
            return;
        }
        if (isQR && rotatedChallengeURL.length > 0) {
            weakSelf.activeQRSession.challengeURL = rotatedChallengeURL;
            if (rotatedClientId > 0) weakSelf.activeQRSession.clientId = rotatedClientId;
            weakSelf.qrImageView.image = [weakSelf renderQRCodeImageForString:rotatedChallengeURL];
        }
    }];
}

@end
