#import "Brightness.h"
/* No brightness, LifeLog, or other device-setting writes. The Display page is gone: it had no control, only text about a
 * paused brightness experiment and a firmware patch this build does not ship. The event hook still calls this. */
void TIOBrightnessObserveEvent(NSDictionary *event) {}
