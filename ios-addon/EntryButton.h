#import <Foundation/Foundation.h>
// Where the floating Cuckoo button's own window goes and when it shows (OwnWindow.m, Addon.m).
// One window of the scene, as the chooser sees it. ours: one of our windows (TIOOwnWindow: the REC pill, the button's window).
typedef struct{BOOL ours,key,hidden;double level,width,height;}TIOEntryWindowInfo;
// The host's window, never one of ours: the key window when it is shown and at the normal level (0); else the shown window at
// the normal level with the largest area. NSNotFound when there is none.
FOUNDATION_EXPORT NSUInteger TIOEntryHostIndex(const TIOEntryWindowInfo *windows,NSUInteger count);
// hostFound: the chooser found a window; presented: anything is presented on the host window's root (recorded only: the
// host's own UI may be presented over a native root, so it never hides the button); alert: the topmost presented controller
// is a UIAlertController; hubOpen: the top controller is inside our hub.
typedef struct{BOOL hostFound,presented,alert,hubOpen;}TIOEntryInputs;
// Why the button is shown or hidden: "shown", "no-host", "hub-open" or "alert" (never over a host dialog). Shown only for
// "shown", also while other controllers are presented.
FOUNDATION_EXPORT const char *TIOEntryState(TIOEntryInputs inputs);
// The button's window frame in the host window's coordinates: top right, below the safe top, 58 wide, hit high.
typedef struct{double x,y,width,height;}TIOEntryRect;
FOUNDATION_EXPORT TIOEntryRect TIOEntryFrame(double hostWidth,double safeTop,double hit);
