#import "OwnWindow.h"
#import "HomeTabLayout.h"

@implementation TIOOwnWindow
- (BOOL)canBecomeKeyWindow { return NO; }
@end

BOOL TIOIsOwnWindow(UIWindow *window) { return [window isKindOfClass:TIOOwnWindow.class]; }

static UIWindow *Choose(NSArray<UIWindow *> *windows) {
    NSUInteger n = windows.count; if (!n) return nil;
    TIOEntryWindowInfo *info = calloc(n, sizeof *info); if (!info) return nil;
    for (NSUInteger i = 0; i < n; i++) {
        UIWindow *w = windows[i];
        info[i] = (TIOEntryWindowInfo){TIOIsOwnWindow(w), w.isKeyWindow, w.hidden, w.windowLevel - UIWindowLevelNormal, w.bounds.size.width, w.bounds.size.height};
    }
    NSUInteger at = TIOEntryHostIndex(info, n); free(info);
    return at == NSNotFound ? nil : windows[at];
}

UIWindow *TIOHostWindow(void) {
    UIWindowScene *attached = nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:UIWindowScene.class]) continue;
        if (s.activationState == UISceneActivationStateForegroundActive) { UIWindow *w = Choose(((UIWindowScene *)s).windows); if (w) return w; }
        else if (!attached && s.activationState != UISceneActivationStateUnattached) attached = (UIWindowScene *)s;
    }
    if (attached) { UIWindow *w = Choose(attached.windows); if (w) return w; }
    // Official Flutter 1.0.2 uses the legacy application window lifecycle.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    return Choose(UIApplication.sharedApplication.windows);
#pragma clang diagnostic pop
}
