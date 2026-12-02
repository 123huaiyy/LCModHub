#import <UIKit/UIKit.h>
#import "LCMHDownloader.h"

NS_ASSUME_NONNULL_BEGIN

/// Motrix-style live multi-stream download modal controller.
/// Displays real-time speed, active thread count, ETA, pause/resume, copy direct link, and auto-retry status.
@interface LCMHDownloadSheetVC : UIViewController

@property (nonatomic, copy, nullable) void (^onDownloadFinished)(NSURL *localFileURL, NSString *fileName);
@property (nonatomic, copy, nullable) void (^onRequestWebFallback)(NSURL *url);

- (instancetype)initWithDownloadRequest:(LCMHDownloadRequest *)request
                               modTitle:(NSString *)modTitle;

@end

NS_ASSUME_NONNULL_END
