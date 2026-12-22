#import <UIKit/UIKit.h>

// Stock firmware export panel (FirmwareExport.h).
FOUNDATION_EXPORT UIViewController *TIOFirmwareExportController(void);
// One-line hub status: download-only and blocked, or a guard warning.
FOUNDATION_EXPORT NSString *TIOFirmwareExportHubStatus(void);
