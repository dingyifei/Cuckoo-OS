// Authorize in the flash wizard asks every page of ours whether it is idle, and makes none whose feature is off. The real flash gate
// (ExperimentalOTAFlash.m with test.py's host seams), the real TDPPhonePauseForOTA (test.py copies its text out of DisplayPhoneUI.m),
// and the real music player, focus bridge and app bridge, which are the three that asking makes. The music player brings a timer,
// observers, a keychain cleanup and the display diagnostics file with it. Camera, navigation, the dashboard's layout, display session and Glasses runtime only
// look at what is there; they are stand-ins here that say busy when told to.
// This is a flash gate, so most cases are refusals: a busy page refuses with its feature on, and just the same when it is off by then.
// In the app a feature is fixed for the life of the process (FeatureList.h: a table in the build and one look at the host); here it is
// switched under a running page to show that the gate does not lean on that.
#import "TMG4WizardHost.h"
#import "FullHostFixture.h"
#import "AppBridge.h"
#import "AppTransport.h"
#import "BoardSend.h"
#import "CoverLookup.h"
#import "DisplayDiagnostics.h"
#import "DisplayPhoneTransport.h"
#import "DisplayPhoneUI.h"
#import "ExperimentalOTAFeed.h"
#import "ExperimentalOTAFlash.h"
#import "ExperimentalOTAGuard.h"
#import "FeatureList.h"
#import "FocusBridge.h"
#import "HostCompatibility.h"
#import "MediaRemote.h"
#import "MediaSwitch.h"
#import "MusicBridge.h"
#import "MusicCover.h"
#import "MusicLyrics.h"
#import "MusicPlayer.h"
#import "NativeNavigationUI.h"
#import "ProtocolContext.h"
#import "TDPhoneBridge.h"
#import "TIOLanguage.h"
#import "TNVTransport.h"
#import "camera-v1/CameraUI.h"
#include "app_command.h"
#include "focus.h"
#import <Security/Security.h>
#import <mach-o/loader.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>
static unsigned Checks;
#define CHECK(...) do { Checks++; if(!(__VA_ARGS__)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#__VA_ARGS__);abort();} } while(0)

// ---- The features, one switch each --------------------------------------------------------------------------------------------------
static BOOL On[TIOFeatureCount];
BOOL TIOFeatureOn(TIOFeature f){return f>=0&&f<TIOFeatureCount&&On[f];}
static void All(BOOL on){for(int i=0;i<TIOFeatureCount;i++)On[i]=on;}

// ---- The pages that only look at what is there -----------------------------------------------------------------------------------------
typedef NS_ENUM(int,Page){Nobody,Camera,Navigation,Runtime,Layout,DisplayFile,DisplayFeed};
static Page Busy;static NSUInteger RuntimeAsked;
BOOL TCCameraIdleForOTA(void){return Busy!=Camera;}
BOOL TNVPauseForOTA(void){return Busy!=Navigation;}
BOOL TIOBoardIdleForOTA(void){return Busy!=Layout;}
BOOL TDDiagnosticsPauseForOTA(void){RuntimeAsked++;return Busy!=Runtime;}
@interface FakeSession:NSObject
@end
@implementation FakeSession
- (BOOL)busy{return Busy==DisplayFile;}
- (BOOL)active{return Busy==DisplayFeed;}
- (void)setForegroundActive:(BOOL)on{CHECK(!on);}
@end
static FakeSession *Session,*NavFeed;   // DisplayPhoneUI.m's two, under their names there
#include "pause_for_ota.inc"

// ---- What the real files reach for ----------------------------------------------------------------------------------------------------
static NSString *Home;
NSString *TIOTestHome(void){return Home;} NSString *TMG4Home(void){return Home;} NSTimeInterval TMG4Now(void){return 100;}
static NSDictionary *Host;static const struct mach_header *Image;
NSDictionary *TMG4HostInfo(void){return Host;} const struct mach_header *TMG4MainImage(void){return Image;}
NSDictionary *TMG4Prefs(void){return @{};}   // Auto Update not read as off: the check right after the pause refuses
NSDictionary *TIOExperimentalOTAFeedStatus(void){return @{@"bootstrapEligible":@YES,@"running":@YES,@"healthPassed":@YES,@"foreignRequests":@0};}
BOOL TDPPhoneIsScopedCall(NSString *m,NSDictionary *a){return NO;} BOOL TNVIsScopedCall(NSString *m,NSDictionary *a){return NO;}
NSString *const UIApplicationWillEnterForegroundNotification=@"UIApplicationWillEnterForegroundNotification";
@implementation UIApplication
+ (UIApplication *)sharedApplication{static UIApplication *a;static dispatch_once_t once;dispatch_once(&once,^{a=[self new];});return a;}
- (UIApplicationState)applicationState{return UIApplicationStateActive;}
- (UIBackgroundTaskIdentifier)beginBackgroundTaskWithName:(NSString *)name expirationHandler:(void(^)(void))handler{return UIBackgroundTaskInvalid;}
- (void)endBackgroundTask:(UIBackgroundTaskIdentifier)task{}
@end
@implementation UIImage
+ (instancetype)imageWithCGImage:(CGImageRef)image{return [self new];}
- (CGImageRef)CGImage{return NULL;}
@end
static NSUInteger Keychain;
OSStatus SecItemDelete(CFDictionaryRef query){Keychain++;return errSecItemNotFound;}   // never the host's keychain
id TIOProtocolPlugin(TIOFeature f){return nil;} NSString *TIOProtocolDevice(void){return nil;} TIOProtocolLink TIOProtocolLinkState(void){return TIOProtocolLinkDown;}
NSString *const TIOProtocolDeviceDidChangeNotification=@"device",*const TIOProtocolLinkDidChangeNotification=@"link",*const TIOProtocolGlassesLostNotification=@"lost";
bool tap_command_decode(const uint8_t *,size_t,TAPCommand *){return 0;}   // no app command is sent
uint32_t TDGlassesCaps(void){return 0;} BOOL TNVFileInFlight(void){return NO;}
CGImageRef TMCoverThumbnail(NSData *encoded,CGFloat maxPixel){return NULL;} NSData *TMGrayCover(CGImageRef image){return nil;}
NSNotificationName const TIOMediaDidChangeNotification=@"TIOMediaDidChange",TIOMediaRemoteDidAnswerNotification=@"TIOMediaRemoteDidAnswer";
BOOL TIOMediaSupported(void){return NO;} void TIOMediaAskForSong(void){} BOOL TIOMediaSourceAvailable(void){return NO;} NSDictionary *TIOMediaSwitchStatus(void){return @{};} NSDictionary *TIOMediaNowPlaying(void){return nil;}
BOOL TIOMediaRemoteSend(uint8_t c,uint8_t o){return NO;} BOOL TIOMediaRemoteAllows(uint8_t c){return NO;} NSDictionary *TIOMediaRemoteState(void){return @{};}
@implementation TMCoverLookup
+ (instancetype)shared{return nil;}
- (instancetype)initWithHTTP:(TMHTTP)http region:(NSString *(^)(void))region clock:(NSTimeInterval(^)(void))clock{return [self init];}
- (void)coverForSong:(NSDictionary *)song done:(void(^)(NSData *,NSTimeInterval))done{}
- (void)coverForSong:(NSDictionary *)song searches:(BOOL)searches wanted:(BOOL(^)(void))wanted done:(void(^)(NSData *,NSTimeInterval))done{}
@end
@implementation TMLyrics
+ (instancetype)shared{return nil;}
- (instancetype)initWithHTTP:(TMHTTP)http{return [self init];}
- (void)lyricsForID:(NSString *)i title:(NSString *)t artist:(NSString *)a album:(NSString *)b durationMs:(uint32_t)d done:(void(^)(NSArray *,NSString *,BOOL))done{}
@end
static const struct mach_header *FakeImage(NSString *uuid){
 static struct {struct mach_header_64 h;struct uuid_command u;} f;f.h.magic=MH_MAGIC_64;f.h.filetype=MH_EXECUTE;f.h.ncmds=1;f.h.sizeofcmds=sizeof f.u;f.u.cmd=LC_UUID;f.u.cmdsize=sizeof f.u;
 [[[NSUUID alloc]initWithUUIDString:uuid] getUUIDBytes:f.u.uuid];return (const struct mach_header *)&f;
}

// ---- What was made --------------------------------------------------------------------------------------------------------------------
static NSCountedSet<NSString *> *Made;   // every object of these classes, counted as it is allocated
typedef id(*Allocator)(Class,SEL,struct _NSZone *) NS_RETURNS_RETAINED;
static Allocator Plain;   // NSObject's
static id Counted(Class self,SEL cmd,struct _NSZone *z) NS_RETURNS_RETAINED;
static id Counted(Class self,SEL cmd,struct _NSZone *z){[Made addObject:NSStringFromClass(self)];return Plain(self,cmd,z);}
static void Count(Class c){
 Method m=class_getClassMethod(NSObject.class,@selector(allocWithZone:));Plain=(Allocator)method_getImplementation(m);
 CHECK(class_addMethod(object_getClass(c),@selector(allocWithZone:),(IMP)Counted,method_getTypeEncoding(m)));
}
static BOOL DiagnosticsFile(void){return [TDPDiagSnapshot()[@"events"] count]>0;}   // events are kept only once the file was set up
static BOOL MadeOnly(NSArray<NSString *> *classes){return [[NSSet setWithArray:Made.allObjects] isEqual:[NSSet setWithArray:classes]]&&DiagnosticsFile()==[classes containsObject:@"TMPlayer"]&&(Keychain>0)==[classes containsObject:@"TMPlayer"];}

// ---- Authorize ------------------------------------------------------------------------------------------------------------------------
typedef NS_ENUM(int,Answer){AppsWait,PageWaits,Past,Other};   // the app bridge's refusal, the pause's, the one after them
static Answer Authorize(void){
 NSError *e=nil;CHECK(!TIOOTAFlashAuthorize(&e)&&[TIOOTAFlashStatus()[@"stage"] intValue]==0);NSString *t=e.localizedDescription;
 return [t isEqual:TIOText(@"应用文件仍在传输或结果未知，先查询完成；未开放升级。")]?AppsWait:
  [t isEqual:TIOText(@"显示文件仍在传输或结果未知，请等待终态；未开放升级。若任务无法收尾，先退出显示页并重启 App 重新检查。")]?PageWaits:
  [t isEqual:TIOText(@"请先在官方眼镜软件版本页关闭自动更新；未读到明确关闭状态，不授予试刷权限。")]?Past:Other;
}
// A page that only looks: busy, then idle again.
static void LookingPages(void){for(Page p=Camera;p<=DisplayFeed;p++){Busy=p;CHECK(Authorize()==PageWaits);}Busy=Nobody;CHECK(Authorize()==Past);}
// One state of a real object, with its feature on, then switched off under it, then every feature off; and idle again with it off and on.
static void Holds(TIOFeature f,id object,NSString *field,id busy,id idle,Answer refusal){
 All(YES);CHECK(Authorize()==Past);[object setValue:busy forKey:field];CHECK(Authorize()==refusal);
 On[f]=NO;CHECK(Authorize()==refusal);All(NO);CHECK(Authorize()==refusal);On[f]=YES;CHECK(Authorize()==refusal);
 All(NO);[object setValue:idle forKey:field];CHECK(Authorize()==Past);All(YES);CHECK(Authorize()==Past);
}

int main(void){@autoreleasepool{
 Host=TFHFullInfo();Image=FakeImage(TFH_UUID);NSFileManager *fm=NSFileManager.defaultManager;
 Home=[NSTemporaryDirectory() stringByAppendingPathComponent:[@"authorize-" stringByAppendingString:NSUUID.UUID.UUIDString]];CHECK([fm createDirectoryAtPath:Home withIntermediateDirectories:YES attributes:nil error:nil]);
 NSUserDefaults *d=NSUserDefaults.standardUserDefaults;for(NSString *k in @[@"TurboMusicNetEaseCleanedV1",TMMusicSpotifyCleanedKey])[d removeObjectForKey:k];   // the cleanup is still to do
 Made=[NSCountedSet new];Count(TMPlayer.class);Count(TMMusicBridge.class);Count(TFFocusBridge.class);Count(TAPPhoneBridge.class);
 TIOOTARecordTransportHookReady();CHECK(TIOOTAFullHost()&&TIOOTAFlashProtected());

 // 1. Every feature off, no page made: nothing holds Authorize back, and asking makes nothing. A page that is there and busy refuses.
 All(NO);for(int i=0;i<3;i++)CHECK(Authorize()==Past);CHECK(MadeOnly(@[])&&RuntimeAsked==3);
 Session=NavFeed=[FakeSession new];LookingPages();CHECK(MadeOnly(@[]));
 // The other way round: the three features off and all the rest on.
 All(YES);On[TIOFeature_apps]=On[TIOFeature_focus]=On[TIOFeature_music]=NO;CHECK(Authorize()==Past&&MadeOnly(@[]));LookingPages();CHECK(MadeOnly(@[]));
 // Another thread is refused, as before.
 __block BOOL other=YES;dispatch_semaphore_t done=dispatch_semaphore_create(0);[NSThread detachNewThreadWithBlock:^{other=TDPPhonePauseForOTA();dispatch_semaphore_signal(done);}];dispatch_semaphore_wait(done,DISPATCH_TIME_FOREVER);CHECK(!other);

 // 2. One feature on: its page is asked, and made; the others stay away.
 All(NO);On[TIOFeature_apps]=YES;CHECK(Authorize()==Past&&MadeOnly(@[@"TAPPhoneBridge"]));
 All(NO);On[TIOFeature_focus]=YES;CHECK(Authorize()==Past&&MadeOnly(@[@"TAPPhoneBridge",@"TFFocusBridge"]));
 All(NO);On[TIOFeature_music]=YES;CHECK(Authorize()==Past&&MadeOnly(@[@"TAPPhoneBridge",@"TFFocusBridge",@"TMPlayer",@"TMMusicBridge"]));
 // With everything on, the looking pages refuse too, Glasses runtime is asked each time, and there is one object of each.
 All(YES);NSUInteger asked=RuntimeAsked;CHECK(Authorize()==Past&&RuntimeAsked==asked+1);LookingPages();

 // 3. Busy, a file or an unknown result, and a running or paused focus timer: refused with the feature on, and when it is off by then.
 TMMusicBridge *music=[TMPlayer.shared valueForKey:@"_bridge"];TFFocusBridge *focus=TFFocusBridge.shared;TAPPhoneBridge *apps=TAPPhoneBridge.shared;CHECK(music&&focus&&apps);
 Holds(TIOFeature_music,music,@"_active",@YES,@NO,PageWaits);Holds(TIOFeature_music,music,@"_packet",[NSData dataWithBytes:"x" length:1],nil,PageWaits);
 Holds(TIOFeature_focus,focus,@"_packet",[NSData dataWithBytes:"x" length:1],nil,PageWaits);
 Holds(TIOFeature_focus,focus,@"_snapshot",@{@"status":@(TF_RUNNING)},@{@"status":@(TF_STOPPED)},PageWaits);Holds(TIOFeature_focus,focus,@"_snapshot",@{@"status":@(TF_PAUSED)},nil,PageWaits);
 Holds(TIOFeature_apps,apps,@"_pending",@7,@0,AppsWait);Holds(TIOFeature_apps,apps,@"_uncertain",@YES,@NO,AppsWait);
 for(NSString *c in Made)CHECK([Made countForObject:c]==1);

 [fm removeItemAtPath:Home error:nil];for(NSString *k in @[@"TurboMusicNetEaseCleanedV1",TMMusicSpotifyCleanedKey])[d removeObjectForKey:k];
 printf("PASS: Authorize makes no page whose feature is off, and a busy page refuses with its feature on or off (%u checks)\n",Checks);
}return 0;}
