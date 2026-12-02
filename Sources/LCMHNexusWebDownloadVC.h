#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Compliant in-app WKWebView downloader for NexusMods Free accounts.
/// Opens the official NexusMods file page using a persistent browser session so the user
/// signs in and clicks "Slow Download" directly; WKDownloadDelegate intercepts the finished
/// file and delivers it straight back to LCModHub for conversion & installation.
@interface LCMHNexusWebDownloadVC : UIViewController

@property (nonatomic, copy) void (^onDownloadCompleted)(NSURL *localFileURL, NSString *suggestedFileName);

- (instancetype)initWithInitialURL:(NSURL *)initialURL
                          modTitle:(NSString *)modTitle
                  expectedFileName:(nullable NSString *)expectedFileName;

@end

NS_ASSUME_NONNULL_END
