#import "NativeNavigationUI.h"
#import "TIOLanguage.h"
#import "MusicPlayer.h"
#import "NativeNavigation.h"
#import "NavigationNotice.h"
#import "TNVTransport.h"
#import "ProtocolContext.h"
#import "ExperimentalOTAFlash.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
static TNVSession *Session;static TNVTransport *Transport;static NSTimer *Timer;static NSString *Peer;
static BOOL FileLeftBehind;   // a session with an unresolved file was replaced: TNVPauseForOTA stays NO until Turbo restarts (TNVPauseForOTARule)
static TNVStatusFile *StatusFile;
static NSString *Lifecycle;
static NSString *StartNote;   // why the last TNVStart said no, shown as the status note until a session runs
static NSMutableArray *LifecycleTrace;
static UIBackgroundTaskIdentifier Drain;static BOOL DrainActive;
static NSUInteger DrainEpoch;static NSTimeInterval DrainUntil;static NSString *DrainResult;
static void EndDrain(NSString *result){UIBackgroundTaskIdentifier task=Drain;BOOL wasActive=DrainActive;DrainActive=NO;Drain=UIBackgroundTaskInvalid;DrainEpoch++;DrainResult=result;if(wasActive)[UIApplication.sharedApplication endBackgroundTask:task];}
static void CheckDrain(void){if(!DrainActive)return;
 if([Session.status[@"failed"] boolValue]){EndDrain(@"failed-ownership-preserved");return;}
 if(!Session.busy){EndDrain(@"both-gates-complete");return;}
 if(NSProcessInfo.processInfo.systemUptime>=DrainUntil){[Session backgroundDrainExpired];EndDrain(@"deadline-unknown");}
}
void TNVReplayPaused(BOOL paused){
 [Session setReplayPaused:paused];
 if(!paused){CheckDrain();if(DrainActive)EndDrain(@"foreground-normal-deadline");return;}
 if(!Session.active||!Session.busy||DrainActive)return;
 NSUInteger epoch=++DrainEpoch;DrainUntil=NSProcessInfo.processInfo.systemUptime+8;
 Drain=[UIApplication.sharedApplication beginBackgroundTaskWithName:@"TurboIO finish one navigation packet" expirationHandler:^{
  if(epoch!=DrainEpoch)return;[Session backgroundDrainExpired];EndDrain(@"system-expired-unknown");
 }];
 if(Drain==UIBackgroundTaskInvalid){[Session backgroundDrainExpired];DrainResult=@"grant-denied-unknown";return;}
 DrainActive=YES;
 DrainResult=@"draining-one-packet";
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_SEC),dispatch_get_main_queue(),^{if(epoch==DrainEpoch)CheckDrain();});
}
void TNVLifecycle(NSString *event){Lifecycle=[event copy];if(!LifecycleTrace)LifecycleTrace=[NSMutableArray new];
 [LifecycleTrace addObject:@{@"event":event,@"at":@(NSProcessInfo.processInfo.systemUptime),@"busy":@(Session.busy),@"failed":Session.status[@"failed"]?:@NO}];if(LifecycleTrace.count>32)[LifecycleTrace removeObjectAtIndex:0];}
BOOL TNVAlways(void){return [NSUserDefaults.standardUserDefaults boolForKey:@"TurboNavigationAlwaysOnV1"];}
void TNVSetAlways(BOOL value){[NSUserDefaults.standardUserDefaults setBool:value forKey:@"TurboNavigationAlwaysOnV1"];[Session setAlways:value];}
NSDictionary *TNVStatus(void){
 NSDictionary *status=Session.status?:@{@"active":@NO,@"busy":@NO,@"snapshots":@0,@"note":TIOText(@"TNV1专用固件：手机开始导航后可自动打开眼镜页面")};
 if(StartNote&&TMMusicPauseForOTA())StartNote=nil;
 if(!StartNote||Session.active||Session.busy)return status;
 NSMutableDictionary *d=[status mutableCopy];d[@"note"]=StartNote;return d;
}
BOOL TNVConsume(NSDictionary *e){
 [TNVTransport fileResult:e];   // also for a file whose session is gone; the session below still says whose event it is
 if(TNVAsksForMap(e)){NSString *here=TIOProtocolDevice();
  if([e[@"message"][@"deviceId"] isEqual:here])[NSNotificationCenter.defaultCenter postNotificationName:TIONavigationAskedName object:nil];
  else [NSNotificationCenter.defaultCenter postNotificationName:TIONavigationAskDroppedName object:here.length?@"other-glasses":@"no-glasses"];
  return YES;}
 if(Peer&&![Peer isEqual:TIOProtocolDevice()])[Session disconnect];BOOL used=[Session consume:e];CheckDrain();return used;}
BOOL TNVPauseForOTA(void){return TNVPauseForOTARule(Session,FileLeftBehind);}
BOOL TNVFileInFlight(void){return Session.fileInFlight;}
// native-navigation-status.json is for reading off the phone (nothing in Turbo reads it); TNVStatusFile paces it.
static void SaveStatus(void){
 if(!StatusFile)StatusFile=[[TNVStatusFile alloc]initWithClock:^{return NSProcessInfo.processInfo.systemUptime;} write:^(NSData *json){
  NSString *root=[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon"];
  [NSFileManager.defaultManager createDirectoryAtPath:root withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil];
  NSString *file=[root stringByAppendingPathComponent:@"native-navigation-status.json"];[json writeToFile:file options:NSDataWritingAtomic error:nil];[NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:file error:nil];
 }];
 NSString *phase=[NSString stringWithFormat:@"%p %d %d",(__bridge void *)Session,Session.active,Session.failed];
 [StatusFile update:^NSDictionary *{
  NSMutableDictionary *d=[TNVStatus() mutableCopy];d[@"build"]=@"TNR3-PHONE-01";d[@"lifecycle"]=Lifecycle?:@"none";d[@"physicalVerified"]=@NO;d[@"appState"]=@(UIApplication.sharedApplication.applicationState);
  d[@"lifecycleTrace"]=[LifecycleTrace copy]?:@[];d[@"drainActive"]=@(DrainActive);d[@"drainResult"]=DrainResult?:@"none";d[@"fileLeftBehind"]=@(FileLeftBehind);return d;
 } phase:phase];
}
void TNVPump(void){
 if(Peer&&![Peer isEqual:TIOProtocolDevice()])[Session disconnect];
 [Session setBackground:UIApplication.sharedApplication.applicationState==UIApplicationStateBackground];[Session pump];CheckDrain();SaveStatus();
}
// What TNVStart would refuse before it touches anything: the music page, a session that cannot be replaced yet, a
// firmware flash, no glasses. The navigation service asks this before an automatic reconnect, so it spends no attempt.
// And a link known to be down: the file would be lost and block the next START for TNVAbandonFileSeconds. TNVStart itself does
// not look at the link, so a start the user asks for still goes out if that state is ever wrong.
BOOL TNVCanStart(void){
 return NSThread.isMainThread&&TMMusicPauseForOTA()&&(!Session||Session.replaceable)&&![TIOOTAFlashStatus()[@"stage"] unsignedIntegerValue]&&TIOProtocolDevice().length&&TIOProtocolLinkState()!=TIOProtocolLinkDown;
}
BOOL TNVStart(NSDictionary *frame){
 NSCAssert(NSThread.isMainThread,@"main only");
 // The reverse gate stays: the glasses refuse a navigation START while their music page is open. Say so instead of failing silently.
 if(!TMMusicPauseForOTA()){StartNote=TIOText(@"nav.blockedByMusic");return NO;}
 // A failed session's unresolved file blocks a new one only for TNVAbandonFileSeconds (NativeNavigation.m says why that is safe).
 if((Session&&!Session.replaceable)||[TIOOTAFlashStatus()[@"stage"] unsignedIntegerValue])return NO;StartNote=nil;
 NSString *device=TIOProtocolDevice();if(!device.length)return NO;TNScene scene;if(!TNVScene(frame,TNVAlways(),&scene))return NO;
 NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;uint64_t last=[[defaults objectForKey:@"TurboNavigationSessionCounterV1"] unsignedLongLongValue];
 uint64_t epoch=(uint64_t)MAX(1,NSDate.date.timeIntervalSince1970);uint64_t sid=MAX(last+1,epoch);if(sid>UINT32_MAX)return NO;
 [defaults setObject:@(sid) forKey:@"TurboNavigationSessionCounterV1"];if(![defaults synchronize])return NO;
 Peer=[device copy];NSString *pinned=Peer;
 NSURL *root=[NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/NativeNavigationV1"] isDirectory:YES];
 Transport=[[TNVTransport alloc]initWithRoot:root device:device currentDevice:^{return TIOProtocolDevice();} call:^BOOL(NSString *method,NSDictionary *args,void(^result)(id)){
  if(!NSThread.isMainThread||![pinned isEqual:TIOProtocolDevice()])return NO;id plugin=TIOProtocolPlugin(TIOFeature_navigation);Class cls=NSClassFromString(@"FlutterMethodCall");SEL make=NSSelectorFromString(@"methodCallWithMethodName:arguments:"),handle=NSSelectorFromString(@"handleMethodCall:result:");
  if(!plugin||![cls respondsToSelector:make]||![plugin respondsToSelector:handle])return NO;
  @try{id call=((id(*)(id,SEL,id,id))objc_msgSend)(cls,make,method,args);((void(*)(id,SEL,id,id))objc_msgSend)(plugin,handle,call,[result copy]);return YES;}@catch(NSException *e){return NO;}
 }];TNVTransport *transport=Transport;
 if(TNVReplacingLeavesFile(Session))FileLeftBehind=YES;   // the old session's file is no longer tracked: keep the flash gates closed
 [StatusFile mark];
 Session=[[TNVSession alloc]initWithDevice:device session:(uint32_t)sid clock:^{return NSProcessInfo.processInfo.systemUptime;} sender:^(NSData *packet,NSString *task,TNVSubmitted done){[transport send:packet task:task submitted:done];} cleanup:^(NSString *task){[transport cleanup:task];}];
 Session.peerFileInFlight=^{return TMMusicFileInFlight();};Session.peerWaiting=^{return TMMusicFileWaiting();};
 Session.linkDown=^BOOL{return TIOProtocolLinkState()==TIOProtocolLinkDown;};
 if(!Timer){Timer=[NSTimer timerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *t){TNVPump();}];[NSRunLoop.mainRunLoop addTimer:Timer forMode:NSRunLoopCommonModes];}
 BOOL started=[Session start:frame always:TNVAlways()];SaveStatus();return started;   // a start is in the file at once
}
void TNVOffer(NSDictionary *frame){[Session offer:frame];}
void TNVStop(void){[Session stop];[StatusFile mark];SaveStatus();}   // so is a stop; a failure is written at the next pump (its phase changed)
