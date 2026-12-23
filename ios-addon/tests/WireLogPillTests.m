// The REC mark's window belongs to one window scene. iOS can drop that scene while the app lives on and give the app a new one:
// the mark must then come up on the new scene. The real WireLogUI.m and recorder; the scenes, the application and the window
// are made up, since a test without an app has none.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "WireLog.h"
#import "WireLogUI.h"
#import "OwnWindow.h"
#include <assert.h>
#include <stdio.h>

BOOL TIOFlashDumpRunning(void) { return NO; }
void TIONotice(UIViewController *v, NSString *t, NSString *m) { (void)v; (void)t; (void)m; }
void TIOConfirm(UIViewController *h, NSString *t, NSString *m, NSString *a, BOOL d, void (^go)(void)) { (void)h; (void)t; (void)m; (void)a; (void)d; (void)go; }
void TIOStyleResearchCell(UITableViewCell *c) { (void)c; }
void TIOAttachInfo(UIViewController *v, NSString *t, NSString *b) { (void)v; (void)t; (void)b; }
NSDictionary *TIOGlassesChannelTrafficStatus(void) { return @{}; }
NSString *TIOHostProfile(void) { return nil; }
NSString *TIOChannelCallOrigin(id reply) { (void)reply; return @"cuckoo"; }

@interface TestScene : UIWindowScene
@end
@implementation TestScene
- (UISceneActivationState)activationState { return UISceneActivationStateForegroundActive; }
- (UIWindow *)keyWindow { return nil; }
- (NSArray<UIWindow *> *)windows { return @[]; }
@end
static NSMutableSet *Scenes;
@interface TestApplication : NSObject
@end
@implementation TestApplication
- (NSSet *)connectedScenes { return Scenes; }
@end
static id App(__unused id self, __unused SEL _cmd) { static TestApplication *app; if (!app) app = [TestApplication new]; return app; }

// A real window can't be made without an app: the window class hands out this view instead, which has what the mark uses of a
// window and keeps its scene weakly, as UIWindow does. Every one made is kept here.
@interface TestWindow : UIView
@property (nonatomic, weak) UIWindowScene *windowScene;
@property (nonatomic) UIWindowLevel windowLevel;
@property (nonatomic, strong) UIViewController *rootViewController;
@end
@implementation TestWindow
@end
static NSMutableArray<TestWindow *> *Made;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wobjc-designated-initializers"
@implementation TIOOwnWindow
- (instancetype)initWithWindowScene:(UIWindowScene *)scene {
    TestWindow *w = [[TestWindow alloc] initWithFrame:CGRectZero]; w.windowScene = scene; w.hidden = YES; [Made addObject:w];
    return (id)w;
}
@end
#pragma clang diagnostic pop

// The mark follows a timer of one second.
static void Tick(void) { [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.3]]; }
static TestScene *Scene(void) { static NSMutableArray *kept; if (!kept) kept = [NSMutableArray new]; TestScene *s = class_createInstance(TestScene.class, 0); [kept addObject:s]; return s; }

int main(void) {
    @autoreleasepool {
        Made = [NSMutableArray new]; Scenes = [NSMutableSet new];
        method_setImplementation(class_getClassMethod(UIApplication.class, @selector(sharedApplication)), (IMP)App);
        NSURL *dir = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString] isDirectory:YES];
        TIOWireLogConfigure(dir, 0, 0);
        TestScene *first = Scene(), *second = Scene(), *third = Scene();
        [Scenes addObject:first];
        TIOWireLogUIInstall(); Tick();
        assert(Made.count == 0);                                      // not recording: no mark
        assert(TIOWireLogStart()); Tick();
        assert(Made.count == 1 && Made[0].windowScene == first && !Made[0].hidden);
        Tick();
        assert(Made.count == 1);                                      // the same scene: the same window
        // The scene is dropped and none is there yet: the old window is put away, and nothing new is made.
        [Scenes removeAllObjects]; Made[0].windowScene = nil; Tick();
        assert(TIOWireLogActive() && Made.count == 1 && Made[0].hidden);
        // The app has a new scene: the mark is on it.
        [Scenes addObject:second]; Tick();
        assert(Made.count == 2 && Made[1].windowScene == second && !Made[1].hidden && Made[0].hidden);
        // A dropped scene that something still holds counts as gone too.
        [Scenes setSet:[NSSet setWithObject:third]]; Tick();
        assert(Made.count == 3 && Made[2].windowScene == third && !Made[2].hidden && Made[1].hidden);
        TIOWireLogStop(); Tick();
        assert(Made.count == 3 && Made[2].hidden);
        // On and off on the same scene uses the same window.
        TIOWireLogStart(); Tick();
        assert(Made.count == 3 && !Made[2].hidden);
        TIOWireLogStop(); TIOWireLogDrainForTest();
        [NSFileManager.defaultManager removeItemAtURL:dir error:nil];
        puts("wire-log-pill: the REC mark moves to the app's new scene, one window at a time");
    }
    return 0;
}
