#import <UIKit/UIKit.h>
UIViewController *TCCameraController(void);
BOOL TCCameraRouteReply(NSDictionary *,void(^)(BOOL));
void TCCameraObserveConnection(NSDictionary *);
BOOL TCCameraIdleForOTA(void);
// Runtime selector contract only; does not initialize or open the camera.
void TCCameraReportLoaded(void);
// Developer > Camera counters: the frame and packet counts of the camera's last session since the app started.
UIViewController *TCCameraCountersController(void);
#if TIO_UI_PREVIEW
// Puts the camera page (from TCCameraController) in a state the preview cannot reach without a camera and glasses:
// @"running" (the camera on: Take photo and Stop) or @"stopped" (the app went to the background and the glasses still hold
// the link), or opens its Quality choice (@"quality"). Nothing is captured or sent.
void TCCameraPreviewFixture(UIViewController *page,NSString *fixture);
#endif
