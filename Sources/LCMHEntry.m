#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#import "LCMHCommon.h"
#import "LCMHHostBridge.h"
#import "LCMHModManager.h"
#import "LCMHNexusClient.h"
#import "LCMHHubViewController.h"

@interface LCMHFloatingEntryController : NSObject <UIAdaptivePresentationControllerDelegate>
@property (nonatomic, weak, nullable) UIWindow *attachedWindow;
@property (nonatomic, strong, nullable) UIView *pillView;
@property (nonatomic, assign) CGSize lastAppliedWindowSize;
@property (nonatomic, strong, nullable) NSTimer *visibilityTimer;
@property (nonatomic, assign) BOOL hubPresented;
+ (instancetype)sharedController;
- (void)start;
@end

@implementation LCMHFloatingEntryController

+ (instancetype)sharedController {
    static LCMHFloatingEntryController *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[LCMHFloatingEntryController alloc] init];
    });
    return inst;
}

- (void)start {
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(onAppBecomeActive) name:UIApplicationDidBecomeActiveNotification object:nil];
    [nc addObserver:self selector:@selector(onAppDidEnterBackground) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [nc addObserver:self selector:@selector(scheduleAttach) name:UIWindowDidBecomeKeyNotification object:nil];
    [nc addObserver:self selector:@selector(scheduleAttach) name:UIWindowDidBecomeVisibleNotification object:nil];
    [nc addObserver:self selector:@selector(purgeCachesNow) name:UIApplicationDidReceiveMemoryWarningNotification object:nil];
    [nc addObserver:self selector:@selector(purgeCachesNow) name:LCMHPrepareForGameLaunchNotification object:nil];
    [nc addObserver:self selector:@selector(scheduleAttach) name:@"LCUltimateBuiltInModHubDidChange" object:nil];
    [nc addObserver:self selector:@selector(scheduleAttach) name:LCMHSettingsDidChangeNotification object:nil];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self ensureMounted];
        [self startVisibilityTimerIfNeeded];
    });
}

- (BOOL)isFloatingPillSuppressed {
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    BOOL builtInDisabled = ([ud objectForKey:@"LCUltimateBuiltInModHubEnabled"] != nil &&
                            ![ud boolForKey:@"LCUltimateBuiltInModHubEnabled"]);
    return builtInDisabled || self.hubPresented || [LCMHModManager sharedManager].floatingButtonHidden;
}

- (void)startVisibilityTimerIfNeeded {
    if (self.visibilityTimer) return;
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateBackground) return;
    if ([self isFloatingPillSuppressed]) return;
    self.visibilityTimer = [NSTimer scheduledTimerWithTimeInterval:2.0
                                                            target:self
                                                          selector:@selector(syncVisibility)
                                                          userInfo:nil
                                                           repeats:YES];
    self.visibilityTimer.tolerance = 0.8;
}

- (void)onAppBecomeActive {
    [self scheduleAttach];
    [self startVisibilityTimerIfNeeded];
}

- (void)onAppDidEnterBackground {
    [self.visibilityTimer invalidate];
    self.visibilityTimer = nil;
}

- (void)purgeCachesNow {
    [[LCMHNexusClient sharedClient] purgeThumbnailCache];
    [LCMHHostBridge purgeIconCache];
}

- (void)scheduleAttach {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self ensureMounted];
        [self syncVisibility];
        [self startVisibilityTimerIfNeeded];
    });
}

- (nullable UIWindow *)activeHostWindow {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        UIWindowScene *ws = (UIWindowScene *)scene;
        for (UIWindow *w in ws.windows) {
            if (w.isKeyWindow && !w.hidden && w.windowLevel == UIWindowLevelNormal && w.rootViewController != nil && w.bounds.size.width > 50.0) {
                return w;
            }
        }
        for (UIWindow *w in ws.windows) {
            if (!w.hidden && w.windowLevel == UIWindowLevelNormal && w.rootViewController != nil && w.bounds.size.width > 50.0) {
                return w;
            }
        }
    }
    return nil;
}

- (void)ensureMounted {
    if (![LCMHHostBridge isLiveContainerHostUI]) return;
    UIWindow *win = [self activeHostWindow];
    if (!win) return;

    if (!self.pillView) {
        [self buildPillView];
    }
    BOOL needsReposition = NO;
    if (self.pillView.superview != win) {
        [win addSubview:self.pillView];
        self.attachedWindow = win;
        needsReposition = YES;
    }
    if (!CGSizeEqualToSize(self.lastAppliedWindowSize, win.bounds.size)) {
        needsReposition = YES;
    }
    if (needsReposition) {
        [self applySavedPositionInWindow:win];
        self.lastAppliedWindowSize = win.bounds.size;
    }
    [win bringSubviewToFront:self.pillView];
}

- (void)buildPillView {
    UIView *container = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 78, 34)];
    container.layer.cornerRadius = 17.0;
    container.layer.cornerCurve = kCACornerCurveContinuous;
    container.layer.shadowColor = UIColor.blackColor.CGColor;
    container.layer.shadowOpacity = 0.12;
    container.layer.shadowRadius = 4.0;
    container.layer.shadowOffset = CGSizeMake(0, 2);
    container.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:container.bounds cornerRadius:17.0].CGPath;

    UIView *surface = [[UIView alloc] initWithFrame:container.bounds];
    surface.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    surface.backgroundColor = [UIColor.secondarySystemBackgroundColor colorWithAlphaComponent:0.92];
    surface.layer.cornerRadius = 17.0;
    surface.layer.cornerCurve = kCACornerCurveContinuous;
    surface.layer.masksToBounds = YES;
    surface.layer.borderWidth = 0.5;
    surface.layer.borderColor = [UIColor.separatorColor colorWithAlphaComponent:0.45].CGColor;
    surface.userInteractionEnabled = NO;
    [container addSubview:surface];

    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    btn.frame = container.bounds;
    btn.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    UIImageSymbolConfiguration *symCfg = [UIImageSymbolConfiguration configurationWithPointSize:13 weight:UIFontWeightSemibold];
    [btn setImage:[UIImage systemImageNamed:@"puzzlepiece.extension.fill" withConfiguration:symCfg] forState:UIControlStateNormal];
    [btn setTitle:@" Mod" forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightSemibold];
    btn.tintColor = UIColor.systemTealColor;
    [btn addTarget:self action:@selector(openModHubTapped) forControlEvents:UIControlEventTouchUpInside];
    [container addSubview:btn];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    [container addGestureRecognizer:pan];

    self.pillView = container;
}

- (void)applySavedPositionInWindow:(UIWindow *)win {
    if (!self.pillView || !win) return;
    LCMHModManager *mgr = [LCMHModManager sharedManager];
    UIEdgeInsets safe = win.safeAreaInsets;
    CGFloat bw = self.pillView.bounds.size.width;
    CGFloat bh = self.pillView.bounds.size.height;
    CGFloat minX = safe.left + 10.0 + bw * 0.5;
    CGFloat maxX = win.bounds.size.width - safe.right - 10.0 - bw * 0.5;
    CGFloat minY = safe.top + 56.0 + bh * 0.5;
    CGFloat maxY = win.bounds.size.height - safe.bottom - 76.0 - bh * 0.5;

    CGFloat cx = minX + (maxX - minX) * (CGFloat)MAX(0.0, MIN(1.0, mgr.floatingButtonNormX));
    CGFloat cy = minY + (maxY - minY) * (CGFloat)MAX(0.0, MIN(1.0, mgr.floatingButtonNormY));
    self.pillView.center = CGPointMake(MAX(minX, MIN(maxX, cx)), MAX(minY, MIN(maxY, cy)));
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    UIWindow *win = self.attachedWindow ?: [self activeHostWindow];
    if (!win || !self.pillView) return;
    CGPoint trans = [pan translationInView:win];
    [pan setTranslation:CGPointZero inView:win];

    UIEdgeInsets safe = win.safeAreaInsets;
    CGFloat bw = self.pillView.bounds.size.width;
    CGFloat bh = self.pillView.bounds.size.height;
    CGFloat minX = safe.left + 10.0 + bw * 0.5;
    CGFloat maxX = win.bounds.size.width - safe.right - 10.0 - bw * 0.5;
    CGFloat minY = safe.top + 56.0 + bh * 0.5;
    CGFloat maxY = win.bounds.size.height - safe.bottom - 76.0 - bh * 0.5;

    CGPoint c = self.pillView.center;
    c.x = MAX(minX, MIN(maxX, c.x + trans.x));
    c.y = MAX(minY, MIN(maxY, c.y + trans.y));
    self.pillView.center = c;

    if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        // Snap gently to nearest horizontal edge
        CGFloat snapX = (c.x < win.bounds.size.width * 0.5) ? minX : maxX;
        [UIView animateWithDuration:0.28 delay:0 usingSpringWithDamping:0.82 initialSpringVelocity:0.3 options:UIViewAnimationOptionAllowUserInteraction animations:^{
            self.pillView.center = CGPointMake(snapX, c.y);
        } completion:nil];

        LCMHModManager *mgr = [LCMHModManager sharedManager];
        mgr.floatingButtonNormX = (maxX > minX) ? (double)((snapX - minX) / (maxX - minX)) : 1.0;
        mgr.floatingButtonNormY = (maxY > minY) ? (double)((c.y - minY) / (maxY - minY)) : 0.72;
        [mgr saveSettings];
    }
}

- (void)syncVisibility {
    if ([self isFloatingPillSuppressed]) {
        self.pillView.hidden = YES;
        [self.visibilityTimer invalidate];
        self.visibilityTimer = nil;
        return;
    }
    if (!self.pillView) {
        [self ensureMounted];
        return;
    }
    UIWindow *win = [self activeHostWindow];
    if (!win) return;
    if (self.pillView.superview != win || !CGSizeEqualToSize(self.lastAppliedWindowSize, win.bounds.size)) {
        [win addSubview:self.pillView];
        self.attachedWindow = win;
        [self applySavedPositionInWindow:win];
        self.lastAppliedWindowSize = win.bounds.size;
    }
    BOOL guestActive = [LCMHHostBridge isMultitaskGuestVisibleInWindow:win];
    self.pillView.hidden = guestActive;
    if (!guestActive) {
        [win bringSubviewToFront:self.pillView];
    }
}

- (nullable UIViewController *)topMostViewControllerFrom:(nullable UIViewController *)root {
    UIViewController *cur = root;
    while (cur.presentedViewController != nil) {
        cur = cur.presentedViewController;
    }
    return cur;
}

- (void)openModHubTapped {
    UIWindow *win = [self activeHostWindow];
    UIViewController *presenter = [self topMostViewControllerFrom:win.rootViewController];
    if (!presenter) return;

    LCMHHubViewController *hub = [LCMHHubViewController new];
    __weak typeof(self) weakSelf = self;
    hub.onRequestResetFloatingButton = ^{
        LCMHModManager *mgr = [LCMHModManager sharedManager];
        mgr.floatingButtonHidden = NO;
        mgr.floatingButtonNormX = 1.0;
        mgr.floatingButtonNormY = 0.72;
        [mgr saveSettings];
        UIWindow *w = [weakSelf activeHostWindow];
        if (w) [weakSelf applySavedPositionInWindow:w];
    };

    __weak typeof(self) weakSelf = self;
    hub.onDismiss = ^{
        [weakSelf handleHubDismissed];
    };

    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:hub];
    nav.modalPresentationStyle = UIModalPresentationPageSheet;
    nav.presentationController.delegate = self;
    if (@available(iOS 15.0, *)) {
        UISheetPresentationController *sheet = nav.sheetPresentationController;
        sheet.detents = @[UISheetPresentationControllerDetent.largeDetent];
        sheet.prefersGrabberVisible = YES;
    }

    self.hubPresented = YES;
    self.pillView.hidden = YES;
    [self.visibilityTimer invalidate];
    self.visibilityTimer = nil;

    [presenter presentViewController:nav animated:YES completion:nil];
}

- (void)handleHubDismissed {
    if (!self.hubPresented) return;
    self.hubPresented = NO;
    [self syncVisibility];
    [self startVisibilityTimerIfNeeded];
}

- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    [self handleHubDismissed];
}

@end

#pragma mark - DmIOS Guest Runtime Overlay Guard (Preserves env.txt DM_ROMFS_OVERLAY across PRAGMATA Lossless Launcher)

static pthread_mutex_t gLCMHOverlayGuardLock = PTHREAD_MUTEX_INITIALIZER;
static BOOL gLCMHOverlayGuardInstalled = NO;

static void LCMHRestoreDmIOSOverlayFromEnvTxt(void) {
    @autoreleasepool {
        NSString *docsPath = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        if (docsPath.length == 0) return;
        NSString *envPath = [docsPath stringByAppendingPathComponent:@"env.txt"];
        NSString *envTxt = [NSString stringWithContentsOfFile:envPath encoding:NSUTF8StringEncoding error:nil];
        if (envTxt.length == 0) return;

        const char *curRaw = getenv("DM_ROMFS_OVERLAY");
        NSString *curVal = curRaw ? [NSString stringWithUTF8String:curRaw] : nil;
        NSString *merged = LCMHMergeDmIOSRomFSOverlayValue(envTxt, docsPath, curVal);
        if (merged.length == 0) return;

        if (!curVal || ![curVal isEqualToString:merged]) {
            setenv("DM_ROMFS_OVERLAY", merged.UTF8String, 1);
            fprintf(stderr, "[LCModHub] Restored DM_ROMFS_OVERLAY=%s (preserved user env.txt overlay)\n", merged.UTF8String);
        }
    }
}

static void LCMHInstallDmIOSOverlayGuardIfNeeded(void) {
    pthread_mutex_lock(&gLCMHOverlayGuardLock);
    if (gLCMHOverlayGuardInstalled) {
        pthread_mutex_unlock(&gLCMHOverlayGuardLock);
        return;
    }
    Class dmRootClass = NSClassFromString(@"DmRootVC");
    if (!dmRootClass) {
        pthread_mutex_unlock(&gLCMHOverlayGuardLock);
        return;
    }
    SEL startSel = NSSelectorFromString(@"startGame");
    Method startMethod = class_getInstanceMethod(dmRootClass, startSel);
    if (!startMethod) {
        pthread_mutex_unlock(&gLCMHOverlayGuardLock);
        return;
    }
    void (*origStartGame)(id, SEL) = (void (*)(id, SEL))method_getImplementation(startMethod);
    IMP wrapped = imp_implementationWithBlock(^(id selfObj) {
        LCMHRestoreDmIOSOverlayFromEnvTxt();
        origStartGame(selfObj, startSel);
    });
    method_setImplementation(startMethod, wrapped);
    gLCMHOverlayGuardInstalled = YES;
    pthread_mutex_unlock(&gLCMHOverlayGuardLock);
    fprintf(stderr, "[LCModHub] Installed DmIOS DmRootVC.startGame DM_ROMFS_OVERLAY guard\n");
}

__attribute__((constructor))
static void LCMHBootstrap(void) {
    @autoreleasepool {
        if (![LCMHHostBridge isLiveContainerHostUI]) {
            // Running inside a guest app: install DmIOS overlay guard if this is a Switch/Switch 2 port
            // (prevents PRAGMATA Lossless launcher's unsetenv("DM_ROMFS_OVERLAY") from dropping user mods/romfs).
            LCMHInstallDmIOSOverlayGuardIfNeeded();
            [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidFinishLaunchingNotification
                                                            object:nil
                                                             queue:nil
                                                        usingBlock:^(__unused NSNotification *note) {
                LCMHInstallDmIOSOverlayGuardIfNeeded();
            }];
            return;
        }
        LCMHLog(@"LCModHub v%@ (%@) initialized in LiveContainer %@ host UI",
                LCMHVersionString, LCMHBuildCommit(), [LCMHHostBridge detectedLiveContainerVersion]);
        dispatch_async(dispatch_get_main_queue(), ^{
            [[LCMHFloatingEntryController sharedController] start];
        });
    }
}
