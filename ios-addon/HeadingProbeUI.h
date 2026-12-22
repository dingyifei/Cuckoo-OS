#import <Foundation/Foundation.h>
/* Developer > Heading test (HeadingProbe.h): the page, its one model and the wiring to the glasses. Main thread. */
BOOL TIOHeadingProbeConsume(NSDictionary *event);            /* an answer to the session started last: taken */
/* HeadingProbeSend.m: the one place a heading command goes to the glasses, under the feature's name: exactly a START or a STOP, only
 * to the glasses RayNeo sends to now, and those must be peer. */
BOOL TIOHeadingProbeSend(NSData *command,NSString *peer);
/* What a test must not run beside, a Localization key: a firmware install, a flash copy, a trip or the map without a route. */
NSString *TIOHeadingProbeHold(void);
@class UIViewController;
UIViewController *TIOHeadingProbeController(void);
#if TIO_UI_PREVIEW
UIViewController *TIOHeadingProbePreviewController(NSString *fixture);
#endif
