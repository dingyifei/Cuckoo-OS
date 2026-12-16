#import <UIKit/UIKit.h>
#import "TDPhoneRun.h"
/* statusOnly (the 1.0.37 host, which runs no features): the page shows the status, the recovery backup and the resources of the last
 * answer and asks the glasses only when Refresh status is tapped, never when it opens. No language sync, wheel calibration,
 * collection or sharing. */
UIViewController *TDPhoneController(TDPhoneRun *run,TDRuntimeSession *runtime,BOOL statusOnly);
#if TIO_UI_PREVIEW
UIViewController *TDPhonePreviewController(NSString *fixture);
#endif
