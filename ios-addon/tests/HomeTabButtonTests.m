// The tray bridge (HomeTabBridge.m) on a host without the tray. argv: ios1037 | ios1021.
// ios1037: C39's settings are there, the tray switched on and a bar layout that fits the window. The bridge walks nothing, asks Flutter
// for nothing, draws no bar and leaves the settings alone. It only hides the floating button under a native page and the keyboard, at
// once when the app comes back, and shows it again within its one-second timer when the page has closed.
// ios1021: the same probes do see the walk and the question to Flutter, until the owner switches the tray off.
// Addon.m starts the bridge only where the tray is on (1.0.21); on 1.0.37 the button has its own window (OwnWindow.h). The ios1037 run
// still shows that the bridge, if started there, stays inert.
// Window, page, engine and button are plain objects: this process has no UIApplication.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "HomeTabBridge.h"
#import "NavigationNotice.h"
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
static unsigned Checks;
#define CHECK(x) do { Checks++; if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();} } while(0)
static NSString *Host;
NSString *TIOHostProfile(void){return Host;}

// ---- The app around the bridge
static NSUInteger Walks,Asks,Drawn;
@interface TestTree:NSObject @end
@implementation TestTree
- (NSArray *)accessibilityElements{Walks++;return @[];}
@end
@interface TestEngine:NSObject @end
@implementation TestEngine
- (void)ensureSemanticsEnabled{Asks++;}
@end
@interface FlutterViewController:NSObject
@property(nonatomic) id view,engine,presentedViewController;
@end
@implementation FlutterViewController @end
@interface TestWindow:NSObject
@property(nonatomic) FlutterViewController *rootViewController;
@end
@implementation TestWindow
- (BOOL)isKeyWindow{return YES;}
- (BOOL)isHidden{return NO;}
- (UIWindowLevel)windowLevel{return UIWindowLevelNormal;}   // TIOHostWindow (OwnWindow.m) chooses the host window by these too
- (CGRect)bounds{return CGRectMake(0,0,420,912);}
- (UIEdgeInsets)safeAreaInsets{return UIEdgeInsetsMake(59,0,34,0);}
- (CGRect)convertRect:(CGRect)r fromWindow:(id)w{(void)w;return r;}
- (void)addSubview:(id)v{(void)v;Drawn++;}
- (void)bringSubviewToFront:(id)v{(void)v;Drawn++;}
@end
@interface TestApp:NSObject @end
static TestWindow *Window;
@implementation TestApp
- (NSSet *)connectedScenes{return [NSSet set];}
- (NSArray *)windows{return @[Window];}
- (UIApplicationState)applicationState{return UIApplicationStateActive;}
@end
static TestApp *App;
static id SharedApp(id self,SEL cmd){(void)self;(void)cmd;return App;}
@interface TestButton:NSObject
@property(nonatomic) BOOL hidden;
@end
@implementation TestButton @end

// ---- Settings of this test program's own, under the name the app uses, removed at the end
static NSString *const Suite=@"org.turboio.addon.hometabs";
static NSString *OwnName(void){return [NSString stringWithFormat:@"org.turboio.tests.hometabs.%d",getpid()];}
typedef __attribute__((ns_returns_retained)) id (*SuiteInit)(__attribute__((ns_consumed)) id,SEL,NSString *);
static SuiteInit StockInit;
static __attribute__((ns_returns_retained)) id OwnInit(__attribute__((ns_consumed)) id self,SEL cmd,NSString *suite){return StockInit(self,cmd,[suite isEqual:Suite]?OwnName():suite);}
static void RemoveOwn(void){@autoreleasepool{[[NSUserDefaults new] removePersistentDomainForName:OwnName()];}}

static void Spin(double seconds){[NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];}
static void Post(NSString *name,NSDictionary *info){[NSNotificationCenter.defaultCenter postNotificationName:name object:nil userInfo:info];}
static void Keyboard(double y){Post(UIKeyboardWillChangeFrameNotification,@{UIKeyboardFrameEndUserInfoKey:[NSValue valueWithCGRect:CGRectMake(0,y,420,336)]});}
// Addon.m AddEntry at every return to the app: the button is shown and put on top, then the bridge is called.
static void Return(TestButton *button){button.hidden=NO;TIOStartHomeTabBridge((UIButton *)button,^{});}

int main(int argc,char **argv){@autoreleasepool{
 CHECK(argc==2);Host=@(argv[1]);BOOL tray=[Host isEqual:@"ios1021"];CHECK(tray||[Host isEqual:@"ios1037"]);
 Method m=class_getInstanceMethod(NSUserDefaults.class,@selector(initWithSuiteName:));StockInit=(SuiteInit)method_getImplementation(m);method_setImplementation(m,(IMP)OwnInit);
 RemoveOwn();atexit(RemoveOwn);NSUserDefaults *stored=[[NSUserDefaults alloc]initWithSuiteName:Suite];
 NSDictionary *layout=@{@"version":@1,@"width":@420,@"height":@912,@"inset":@34,@"titles":@[@"RayNeo",@"Glasses",@"Memory",@"Discover"]};
 [stored setBool:YES forKey:@"trayOn"];if(!tray)[stored setObject:layout forKey:@"lastLayout"];
 FlutterViewController *page=[FlutterViewController new];page.view=[TestTree new];page.engine=[TestEngine new];Window=[TestWindow new];Window.rootViewController=page;
 App=[TestApp new];method_setImplementation(class_getClassMethod(UIApplication.class,@selector(sharedApplication)),(IMP)SharedApp);
 TestButton *button=[TestButton new];NSObject *sheet=[NSObject new];

 Return(button);CHECK(TIOHomeTabTrayEnabled()==tray);CHECK([TIOHomeTabBridgeStatus()[@"trayOn"] boolValue]==tray&&!button.hidden);
 if(tray){
  CHECK(Walks&&Asks);
  TIOHomeTabSetTrayEnabled(NO);CHECK(!TIOHomeTabTrayEnabled()&&!button.hidden);Walks=Asks=0;
 }
 // A native page of RayNeo's is open and the owner comes back to the app: hidden at once, and by nobody but the timer shown again.
 page.presentedViewController=sheet;Return(button);CHECK(button.hidden);Spin(1.3);CHECK(button.hidden);
 page.presentedViewController=nil;Spin(1.3);CHECK(!button.hidden);
 // A page that opens while the app stays in front, and the keyboard.
 page.presentedViewController=sheet;Spin(1.3);CHECK(button.hidden);page.presentedViewController=nil;Spin(1.3);CHECK(!button.hidden);
 Keyboard(576);CHECK(button.hidden);Keyboard(912);CHECK(!button.hidden);
 // Everything else that reaches the bridge: the app's own state, Flutter's notice, a trip.
 Post(UIApplicationWillResignActiveNotification,nil);Post(UIApplicationDidBecomeActiveNotification,nil);Post(@"FlutterSemanticsUpdate",nil);Post(@"TIOResearchClosed",nil);
 Post(TIONavigationNoticeName,@{TIONavigationNoticeRunning:@YES,TIONavigationNoticeMinutesLeft:@11});Spin(1.3);
 if(!tray){
  CHECK([stored boolForKey:@"trayOn"]&&[[stored objectForKey:@"lastLayout"] isEqual:layout]);   // C39's settings, for the way back
  TIOHomeTabSetTrayEnabled(NO);TIOHomeTabSetTrayEnabled(YES);Spin(0.5);CHECK(![TIOHomeTabBridgeStatus()[@"trayOn"] boolValue]);
 }
 CHECK(!Walks&&!Asks&&!Drawn&&!button.hidden&&![TIOHomeTabBridgeStatus()[@"visible"] boolValue]);
 printf("hometab-button, %s: PASS (%u checks)\n",argv[1],Checks);
}return 0;}
