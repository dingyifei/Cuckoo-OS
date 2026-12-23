// TNVPauseForOTA through the real NativeNavigationUI.m (TNVStart, TNVConsume, TNVPump, TNVStop) with a controlled clock.
// The flash preconditions read it (TDPPhonePauseForOTA). Before the 90 s bound a failed session with an unresolved file
// stayed busy and was never replaced, so the answer stayed NO until Turbo restarted. Since the bound a new session may
// replace it; TNVStart must remember that the old file was left behind before it drops the old session, or the answer
// turns YES once the new session ends (invariant F1). NativeNavigationUI.m reads NSProcessInfo.systemUptime directly,
// so this binary swaps that method for a clock the test moves; nothing else in the process reads it.
#import "NativeNavigationUI.h"
#import "NativeNavigation.h"
#import "NavigationNotice.h"
#import "MusicPlayer.h"
#import "ProtocolContext.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include "nav_runtime.h"
#include <assert.h>
#include <stdio.h>
#include <sys/stat.h>

// ---- UIKit shim implementation and the app seams NativeNavigationUI.m reaches for -----------------------------------------
@implementation UIApplication
+ (UIApplication *)sharedApplication{static UIApplication *a;static dispatch_once_t once;dispatch_once(&once,^{a=[self new];});return a;}
- (UIApplicationState)applicationState{return UIApplicationStateActive;}
- (UIBackgroundTaskIdentifier)beginBackgroundTaskWithName:(NSString *)name expirationHandler:(void(^)(void))handler{return 1;}
- (void)endBackgroundTask:(UIBackgroundTaskIdentifier)task{}
@end
static NSString *Root;
NSString *NSHomeDirectory(void){assert(Root.length);return Root;}   // test.py defines NSHomeDirectory=TIOTestHome for every linked source
NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@0};}
BOOL TMMusicPauseForOTA(void){return YES;}
BOOL TMMusicFileInFlight(void){return NO;}
BOOL TMMusicFileWaiting(void){return NO;}
static id Plugin;
id TIOProtocolPlugin(TIOFeature feature){return Plugin;}
static NSString *Device=@"peer";
NSString *TIOProtocolDevice(void){return Device;}
static TIOProtocolLink Link=TIOProtocolLinkUnknown;
TIOProtocolLink TIOProtocolLinkState(void){return Link;}

// ---- The clock -------------------------------------------------------------------------------------------------------------
static NSTimeInterval Now=1000;
static NSTimeInterval FakeUptime(id self,SEL _cmd){return Now;}

// ---- The link: the plugin accepts every file at once; the test answers for the glasses ----------------------------------------
@interface FlutterMethodCall:NSObject
@property(nonatomic,copy) NSString *method;@property(nonatomic,copy) NSDictionary *args;
+ (instancetype)methodCallWithMethodName:(NSString *)method arguments:(id)arguments;
@end
@implementation FlutterMethodCall
+ (instancetype)methodCallWithMethodName:(NSString *)method arguments:(id)arguments{FlutterMethodCall *c=[self new];c.method=method;c.args=arguments;return c;}
@end
static NSData *Last;static NSString *LastNative,*LastFolder;static unsigned Natives;
@interface FakePlugin:NSObject
@end
@implementation FakePlugin
- (void)handleMethodCall:(FlutterMethodCall *)call result:(void(^)(id))result{
 assert([call.method isEqual:@"rayneonet_sendFile"]);assert(!Last);   // one file at a time
 Last=[NSData dataWithContentsOfFile:call.args[@"filePath"]];assert(Last.length>=32);LastFolder=[call.args[@"filePath"] stringByDeletingLastPathComponent];
 LastNative=[NSString stringWithFormat:@"native-%u",++Natives];result(@{@"success":@YES,@"taskId":LastNative});
}
@end
static uint32_t U32(const uint8_t *p){uint32_t v;memcpy(&v,p,4);return v;}
static unsigned Op(NSData *packet){return ((const uint8_t *)packet.bytes)[5];}
static NSDictionary *NavReply(NSData *packet,unsigned result,BOOL active){
 const uint8_t *p=packet.bytes;uint8_t raw[32];tn_reply_encode(raw,32,(TNReply){.result=result,.sid=U32(p+8),.sequence=U32(p+12),.active=active,.awake=active});
 NSMutableString *hex=[NSMutableString new];for(int i=0;i<32;i++)[hex appendFormat:@"%02x",raw[i]];
 NSData *json=[NSJSONSerialization dataWithJSONObject:@{@"cmd":@"turbo_nav_v1",@"payload":@{@"value":@0,@"mode":@0,@"data":hex}} options:0 error:nil];
 NSMutableData *pb=[NSMutableData dataWithBytes:(uint8_t[]){8,1,16,6,26} length:5];NSUInteger n=json.length;do{uint8_t v=n&127;n>>=7;if(n)v|=128;[pb appendBytes:&v length:1];}while(n);[pb appendData:json];
 return @{@"eventType":@"messageReceived",@"message":@{@"deviceId":@"peer",@"businessId":@15,@"payload":pb}};
}
static NSDictionary *FileEvent(NSString *native){return @{@"eventType":@"fileShareSuccess",@"device":@{@"id":@"peer"},@"taskId":native,@"fileName":@"turbo-navigation.tnv",@"role":@"sender"};}
static NSDictionary *FileFailed(NSString *native){return @{@"eventType":@"fileShareFailed",@"device":@{@"id":@"peer",@"isConnected":@NO},@"taskId":native,@"role":@"sender",@"error":@{@"message":@"disconnect"}};}
static NSString *Folder(void){return [Root stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/NativeNavigationV1"];}
static NSArray<NSString *> *Kept(void){return [[NSFileManager.defaultManager contentsOfDirectoryAtPath:Folder() error:nil] sortedArrayUsingSelector:@selector(compare:)];}
static BOOL There(NSString *path){struct stat st;return !lstat(path.fileSystemRepresentation,&st);}
static NSDictionary *Frame(unsigned meters){return @{@"phase":@"navigating",@"icon":@3,@"meters":@(meters),@"remainingMeters":@(meters+1000),@"remainingSeconds":@600,@"road":@"Road",@"turn":@"Turn right",@"navPoints":@[@[@100,@900],@[@100,@500],@[@900,@500]],@"navHeading":@90};}
// The transport hands the native task back on the main queue: run it (real time; the session's clock stands still meanwhile).
static void Spin(void){NSDate *end=[NSDate dateWithTimeIntervalSinceNow:0.06];while(end.timeIntervalSinceNow>0)[NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];}
static void Spin2(void){__block BOOL done=NO;dispatch_async(dispatch_get_main_queue(),^{done=YES;});while(!done)[NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];}   // only what is already queued
static BOOL Active(void){return [TNVStatus()[@"active"] boolValue];}
static BOOL Busy(void){return [TNVStatus()[@"busy"] boolValue];}
static BOOL Failed(void){return [TNVStatus()[@"failed"] boolValue];}
// The glasses answer the file in flight OK, and its file result arrives.
static void Settle(void){
 assert(Last);Spin();NSData *packet=Last;NSString *native=LastNative;Last=nil;
 assert(TNVConsume(NavReply(packet,TN_OK,Op(packet)!=TN_STOP)));assert(TNVConsume(FileEvent(native)));assert(!Busy());
}
// A running session ends the normal way: STOP goes out, is answered, and its file result arrives.
static void EndSession(void){
 assert(Active()&&!Busy());TNVStop();for(int i=0;i<40&&!Last;i++){Now+=0.1;TNVPump();}
 assert(Last&&Op(Last)==TN_STOP);Settle();assert(!Active()&&!Busy());
}
static NSDictionary *StatusFile(void){
 NSString *file=[Root stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/native-navigation-status.json"];
 struct stat st;assert(!stat(file.fileSystemRepresentation,&st)&&(st.st_mode&0777)==0600);
 return [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:file] options:0 error:nil];
}

int main(int argc,char **argv){@autoreleasepool{
 Root=[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"nav-pause-%d",getpid()]];
 [NSFileManager.defaultManager createDirectoryAtPath:Root withIntermediateDirectories:YES attributes:nil error:nil];
 [NSUserDefaults.standardUserDefaults removePersistentDomainForName:NSProcessInfo.processInfo.processName];
 Method uptime=class_getInstanceMethod(object_getClass(NSProcessInfo.processInfo),@selector(systemUptime));assert(uptime);method_setImplementation(uptime,(IMP)FakeUptime);
 assert(NSProcessInfo.processInfo.systemUptime==Now);
 Plugin=[FakePlugin new];
 assert(TNVPauseForOTA());   // no session yet
 // An automatic try waits while the link is known to be down; no word about the link (as before its first event) does not stop it.
 assert(TNVCanStart());Link=TIOProtocolLinkDown;assert(!TNVCanStart());Link=TIOProtocolLinkUp;assert(TNVCanStart());

 // What earlier app runs left behind: 512 files, at which the transport refuses every send, go before the first one. Only our own folders do:
 // another name, a plain file and a link stay, and nothing outside is touched, neither through the link nor through one inside a folder of ours.
 NSFileManager *fm=NSFileManager.defaultManager;NSString *outside=[Root stringByAppendingPathComponent:@"outside"],*precious=[outside stringByAppendingPathComponent:@"precious"];
 assert([fm createDirectoryAtPath:outside withIntermediateDirectories:YES attributes:nil error:nil]&&[@"x" writeToFile:precious atomically:YES encoding:NSUTF8StringEncoding error:nil]);
 NSString *old=nil;for(int i=0;i<512;i++){old=[Folder() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];assert([fm createDirectoryAtPath:old withIntermediateDirectories:YES attributes:nil error:nil]&&[@"x" writeToFile:[old stringByAppendingPathComponent:@"turbo-navigation.tnv"] atomically:NO encoding:NSUTF8StringEncoding error:nil]);}
 assert([fm createSymbolicLinkAtPath:[old stringByAppendingPathComponent:@"link"] withDestinationPath:outside error:nil]);
 NSString *link=NSUUID.UUID.UUIDString,*plain=NSUUID.UUID.UUIDString;assert([fm createSymbolicLinkAtPath:[Folder() stringByAppendingPathComponent:link] withDestinationPath:outside error:nil]);
 assert([@"x" writeToFile:[Folder() stringByAppendingPathComponent:plain] atomically:NO encoding:NSUTF8StringEncoding error:nil]&&[fm createDirectoryAtPath:[Folder() stringByAppendingPathComponent:@"notes"] withIntermediateDirectories:NO attributes:nil error:nil]);
 NSArray *foreign=[@[link,plain,@"notes"] sortedArrayUsingSelector:@selector(compare:)];assert(Kept().count==515);
 assert(TNVStart(Frame(90))&&Last&&There(LastFolder)&&Kept().count==4&&There(precious));Settle();assert([Kept() isEqual:foreign]&&!There(LastFolder));EndSession();assert([Kept() isEqual:foreign]);
 // Once per app launch: a folder that turns up later stays.
 old=[Folder() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];assert([fm createDirectoryAtPath:old withIntermediateDirectories:NO attributes:nil error:nil]);
 Now+=1;assert(TNVStart(Frame(90)));Settle();EndSession();assert(There(old)&&[fm removeItemAtPath:old error:nil]&&[Kept() isEqual:foreign]);
 for(NSString *name in foreign)assert([fm removeItemAtPath:[Folder() stringByAppendingPathComponent:name] error:nil]);assert(There(precious)&&!Kept().count);Now+=1;

 // Control. A failed session whose file gets its result before a new session starts leaves nothing behind: once the
 // new session ends the answer is YES again, as before the bound.
 assert(TNVStart(Frame(90))&&Last&&Op(Last)==TN_START);Spin();assert(!TNVPauseForOTA());
 {NSData *packet=Last;NSString *native=LastNative;Last=nil;
  assert(TNVConsume(NavReply(packet,TN_NO_SESSION,NO)));assert(Failed()&&Busy()&&!TNVPauseForOTA()&&!TNVCanStart());   // the file is still unresolved
  assert(There(LastFolder)&&TNVConsume(FileEvent(native)));assert(!Busy()&&TNVPauseForOTA()&&!Kept().count);}                                           // its result arrives
 assert(TNVCanStart()&&TNVStart(Frame(90))&&Op(Last)==TN_START);Settle();assert(Active()&&!TNVPauseForOTA());
 EndSession();assert(TNVPauseForOTA());assert(![StatusFile()[@"fileLeftBehind"] boolValue]);

 // The link drops with nothing under way: the session ends and no file follows it. The route may start again when the link is back.
 Now+=1;assert(TNVStart(Frame(85)));Settle();unsigned files=Natives;Link=TIOProtocolLinkDown;
 for(int i=0;i<600;i++){Now+=0.05;TNVOffer(Frame(84-i%60));TNVPump();}
 assert(Natives==files&&Failed()&&!Active()&&!Busy()&&!TNVCanStart());
 Link=TIOProtocolLinkUp;TNVPump();assert(TNVCanStart()&&TNVStart(Frame(60))&&Natives==files+1&&Op(Last)==TN_START);Settle();assert(Active());
 // It drops with a file under way: no start before that file has its result, however long the link has been back (the fake takes one file at a time).
 Now+=1.1;TNVOffer(Frame(50));TNVPump();assert(Last&&Op(Last)==TN_UPDATE);Spin();
 {NSString *native=LastNative;Last=nil;Link=TIOProtocolLinkDown;Now+=0.05;TNVPump();assert(Failed()&&Busy());
  Link=TIOProtocolLinkUp;Now+=60;TNVPump();assert(!TNVCanStart()&&!TNVStart(Frame(50))&&!Last&&There(LastFolder));
  assert(TNVConsume(FileEvent(native)));assert(!Busy()&&TNVCanStart()&&TNVPauseForOTA()&&!Kept().count);}
 // The log of 2026-12-22, hours of it: every retry's file fails at once, and none is left behind.
 for(int i=0;i<600;i++){Now+=61;assert(TNVStart(Frame(50))&&Last);Spin2();NSString *native=LastNative;Last=nil;assert(TNVConsume(FileFailed(native))&&Failed()&&!Busy()&&!Kept().count);}

 // A session fails on the 8 s deadline with its file unresolved. It blocks a new session for TNVAbandonFileSeconds and
 // keeps the answer NO meanwhile.
 Now+=1;assert(TNVStart(Frame(80))&&Op(Last)==TN_START);Spin();NSString *stuck=LastNative,*stuckFolder=LastFolder;Last=nil;
 Now+=8.1;TNVPump();assert(Failed()&&Busy()&&!Active()&&!TNVPauseForOTA());
 Now+=TNVAbandonFileSeconds-1;assert(!TNVCanStart()&&!TNVStart(Frame(80))&&!Last&&!TNVPauseForOTA());
 // Past the bound a new session replaces it, runs, and ends normally. The old file was never accounted for, so the answer
 // stays NO; before the bound it was NO here too (the old session stayed busy until Turbo restarted).
 Now+=1.1;assert(TNVCanStart()&&TNVStart(Frame(80))&&Op(Last)==TN_START);Settle();assert(Active()&&!TNVPauseForOTA());
 EndSession();assert(!Failed()&&!TNVPauseForOTA());assert(There(stuckFolder)&&Kept().count==1);   // no timeout deletes it
 assert([StatusFile()[@"fileLeftBehind"] boolValue]);   // the stop is written at once, with the reason
 // The old file's result arriving late changes no answer, because the session that owned it is gone; but its folder goes.
 {NSMutableDictionary *theirs=[FileEvent(stuck) mutableCopy];theirs[@"role"]=@"receiver";assert(!TNVConsume(theirs)&&!TNVConsume(FileEvent(@"another"))&&There(stuckFolder));}
 assert(!TNVConsume(FileEvent(stuck)));assert(!TNVPauseForOTA()&&!Kept().count);
 // Nor does another clean session, or time.
 Now+=1;assert(TNVStart(Frame(70)));Settle();EndSession();Now+=3600;TNVPump();assert(!TNVPauseForOTA());

 // The wearer opened Navigation on the glasses with nothing running: posted once for each question, only for the glasses in use, never for a reply to a packet.
 {__block unsigned asked=0;id token=[NSNotificationCenter.defaultCenter addObserverForName:TIONavigationAskedName object:nil queue:nil usingBlock:^(NSNotification *n){asked++;}];
  uint8_t none[32]={0};NSDictionary *ask=NavReply([NSData dataWithBytes:none length:32],TN_OK,NO);assert(TNVConsume(ask)&&asked==1);
  NSMutableDictionary *other=[ask mutableCopy],*from=[ask[@"message"] mutableCopy];from[@"deviceId"]=@"another";other[@"message"]=from;
  // One that goes no further is told apart, once: from a pair not in use, or from the right one while the phone doesn't know which pair is connected.
  NSMutableArray *dropped=[NSMutableArray new];id ends=[NSNotificationCenter.defaultCenter addObserverForName:TIONavigationAskDroppedName object:nil queue:nil usingBlock:^(NSNotification *n){[dropped addObject:n.object];}];
  assert(TNVConsume(other)&&asked==1&&[dropped isEqual:@[@"other-glasses"]]);Device=nil;assert(TNVConsume(ask)&&asked==1&&([dropped isEqual:@[@"other-glasses",@"no-glasses"]]));Device=@"peer";
  Now+=1;assert(TNVStart(Frame(60)));Settle();assert(asked==1&&Active());assert(TNVConsume(ask)&&asked==2&&Active()&&dropped.count==2);EndSession();[NSNotificationCenter.defaultCenter removeObserver:token];[NSNotificationCenter.defaultCenter removeObserver:ends];}

 [NSUserDefaults.standardUserDefaults removePersistentDomainForName:NSProcessInfo.processInfo.processName];
 [NSFileManager.defaultManager removeItemAtPath:Root error:nil];
 puts("PASS TNVPauseForOTA through NativeNavigationUI: a failed session's file resolved before the next session leaves the answer YES once that session ends; a session that failed on the 8 s deadline with its file unresolved, replaced after the 90 s bound, keeps it NO after the new session ends, after the late file result and for the rest of the process; the status file records it at 0600");
}return 0;}
