#import <Foundation/Foundation.h>
/* Developer > Glasses screenshot (GlassesShot.h): the page, its one model and the wiring to the glasses. Main thread, but the file events. */
void TIOGlassesShotStart(void);                            /* at the app's start: a picture older than 24 hours goes. Sends nothing */
BOOL TIOGlassesShotConsume(NSDictionary *event);           /* a screenshot's answer: taken, whoever it was for */
BOOL TIOGlassesShotConsumeFile(NSDictionary *event);       /* a file event of a screenshot: ends here, so Flutter never sees it. Any thread */
/* GlassesShotSend.m: the one place a screenshot's request goes to the glasses, under the feature's name: exactly a SHOT or a CANCEL, only
 * while the firmware update gate is at stage 0 and no flash copy runs, and only to the glasses RayNeo sends to now, which must be peer. */
BOOL TIOGlassesShotSend(NSData *carrier,NSString *peer);
@class UIViewController;
UIViewController *TIOGlassesShotController(void);
#if TIO_UI_PREVIEW
UIViewController *TIOGlassesShotPreviewController(NSString *fixture);
#endif
