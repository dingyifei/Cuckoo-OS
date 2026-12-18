#import <UIKit/UIKit.h>
// Our own windows (the REC pill, the floating Cuckoo button's window). They are never key, so the host's window stays
// the key window and keeps its touches, keyboard and status bar. Every window of ours is a TIOOwnWindow: that is the mark.
@interface TIOOwnWindow : UIWindow
@end
FOUNDATION_EXPORT BOOL TIOIsOwnWindow(UIWindow *window);
// The host's window, never one of ours (TIOEntryHostIndex in HomeTabLayout.h): over the windows of the foreground-active
// window scene, else of the first attached one, else the application's windows. nil when there is none.
FOUNDATION_EXPORT UIWindow *TIOHostWindow(void);
