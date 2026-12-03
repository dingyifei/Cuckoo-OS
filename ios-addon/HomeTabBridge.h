#import <UIKit/UIKit.h>
FOUNDATION_EXPORT void TIOStartHomeTabBridge(UIButton *fallback,void (^openResearch)(void));
FOUNDATION_EXPORT NSDictionary *TIOHomeTabBridgeStatus(void);
// "Turbo in the tab bar" (Settings > App): stored, on by default. Off, no tray is drawn and the floating Turbo button is
// the way in, across restarts until it is switched on again. Setting it applies at once.
FOUNDATION_EXPORT BOOL TIOHomeTabTrayEnabled(void);
FOUNDATION_EXPORT void TIOHomeTabSetTrayEnabled(BOOL on);
