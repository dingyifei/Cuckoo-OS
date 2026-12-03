#import <UIKit/UIKit.h>
UIViewController *TDPPhoneController(void);
BOOL TDPPhoneConsumeEvent(NSDictionary *event);
BOOL TDPPhoneRouteReply(NSDictionary *event,void(^completion)(BOOL));
// Main-thread-only: do not authorize OTA over an uncertain file task.
BOOL TDPPhonePauseForOTA(void);
BOOL TDPPhoneCaptionInputIdle(void);
BOOL TDPPhoneNavigationStart(NSDictionary *frame);
BOOL TDPPhoneNavigationCanStart(void);   // TDPPhoneNavigationStart would not refuse before trying
void TDPPhoneNavigationOffer(NSDictionary *frame);
void TDPPhoneNavigationPump(void);
void TDPPhoneNavigationStop(void);
NSDictionary *TDPPhoneNavigationStatus(void);
