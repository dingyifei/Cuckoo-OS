#import <UIKit/UIKit.h>
UIViewController *TDPPhoneController(void);
BOOL TDPPhoneConsumeEvent(NSDictionary *event);
BOOL TDPPhoneRouteReply(NSDictionary *event,void(^completion)(BOOL));
// Main-thread-only: do not authorize OTA over an uncertain file task.
BOOL TDPPhonePauseForOTA(void);
BOOL TDPPhoneCaptionInputIdle(void);
BOOL TDPPhoneNavigationStart(NSDictionary *frame);
BOOL TDPPhoneNavigationCanStart(void);   // TDPPhoneNavigationStart would not refuse before trying
NSString *TDPPhoneNavigationRefusal(void);   // why TDPPhoneNavigationStart has just said no: a reason of TIOMapRequests (NavigationTrace.h). It only reads
void TDPPhoneNavigationOffer(NSDictionary *frame);
void TDPPhoneNavigationPump(void);
void TDPPhoneNavigationStop(void);
NSDictionary *TDPPhoneNavigationStatus(void);
