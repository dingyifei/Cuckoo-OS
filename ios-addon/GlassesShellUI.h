#import <Foundation/Foundation.h>
/* Developer > Glasses shell (GlassesShell.h): the page, its one model and the wiring to the glasses. Main thread. */
BOOL TIOGlassesShellConsume(NSDictionary *event);       /* a turbo_shell_v1 reply: taken, whoever it was for */
NSString *TIOGlassesShellUnavailableReason(void);       /* the Developer row's: nil when the page may open, else a word or two */
/* GlassesShellSend.m: the one place a shell request goes to the glasses, under the feature's name, and only a valid TSQ:
 * request, only while the firmware update gate is at stage 0. */
BOOL TIOGlassesShellSend(NSData *carrier);
@class UIViewController;
UIViewController *TIOGlassesShellController(void);
#if TIO_UI_PREVIEW
UIViewController *TIOGlassesShellPreviewController(NSString *fixture);
#endif
