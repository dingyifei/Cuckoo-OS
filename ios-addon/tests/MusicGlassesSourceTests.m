// Music from any app (TMG24) on the phone: MusicPlayer.m's glasses source asks lrclib for lyrics with the glasses' title, artist,
// album and duration. A music app can publish the duration after the title; the glasses then send a second set with the same
// text and the real duration. That set must ask for lyrics again with the duration (the first ask, with duration 0, finds
// nothing), and clock updates of the same song must not ask again.
// MusicPlayer.m compiles unchanged against tests/shims/UIKit/UIKit.h. SpotifyLyrics.m is not linked: TMSpotifyLyrics below
// records each ask and answers on the main queue, so nothing reaches the network.
#import "MusicPlayer.h"
#import "MusicBridge.h"
#import <objc/runtime.h>
#include "music.h"
#import "SpotifyLyrics.h"
#import "SpotifyAuth.h"
#import "TIOLanguage.h"
#include "diagnostics.h"
#include <assert.h>
#include <stdio.h>

NSString *const UIApplicationWillEnterForegroundNotification=@"UIApplicationWillEnterForegroundNotification";
@implementation UIApplication
+ (UIApplication *)sharedApplication{static UIApplication *a;static dispatch_once_t once;dispatch_once(&once,^{a=[self new];});return a;}
- (UIApplicationState)applicationState{return UIApplicationStateActive;}
- (UIBackgroundTaskIdentifier)beginBackgroundTaskWithName:(NSString *)name expirationHandler:(void(^)(void))handler{return 1;}
- (void)endBackgroundTask:(UIBackgroundTaskIdentifier)task{}
@end
@implementation UIImage
+ (instancetype)imageWithCGImage:(CGImageRef)image{return [self new];}
- (CGImageRef)CGImage{return NULL;}
@end
@implementation UIViewController
@end
static NSString *Root;
NSString *NSHomeDirectory(void){assert(Root.length);return Root;}   // test.py defines NSHomeDirectory=TIOTestHome for every linked source
NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@0};}
#import "ProtocolContext.h"
TIOProtocolLink TIOProtocolLinkState(void){return TIOProtocolLinkUp;}
NSString *const TIOProtocolLinkDidChangeNotification=@"linkChange";
id TIOProtocolPlugin(void){return nil;}
NSString *TIOProtocolDevice(void){return @"peer";}
void TDPDiagConfigure(NSURL *url){(void)url;}

// The glasses' now playing, as MediaRuntime.m's TIOMediaNowPlaying() gives it.
static uint32_t Caps;
NSNotificationName const TIOMediaDidChangeNotification=@"TIOMediaDidChange";
static NSDictionary *Now;
static BOOL Stopped;
BOOL TIOMediaSourceAvailable(void){return Now!=nil||Stopped;}
NSDictionary *TIOMediaSwitchStatus(void){return @{@"notUpdating":@(Stopped)};}
BOOL TIOMediaSupported(void){return NO;}
uint32_t TDGlassesCaps(void){return Caps;}   // the music note's input (MusicPlayer.m)
NSDictionary *TIOMediaNowPlaying(void){return Now;}

// lrclib, recorded: each ask's duration; a duration of 0 finds nothing (as TMLRCLIBRows' 2 s window does), any other finds rows.
// An ask with duration 0 is answered 0.3 s later, a real one at once, so the duration-0 answer can arrive after the set with
// the duration (a slow lookup).
static NSMutableArray<NSNumber *> *Asks;
@implementation TMSpotifyLyrics
+ (instancetype)shared{static TMSpotifyLyrics *l;static dispatch_once_t once;dispatch_once(&once,^{l=[self new];});return l;}
- (instancetype)initWithHTTP:(TMSpotifyHTTP)http{return [super init];}
- (void)lyricsForID:(NSString *)trackID title:(NSString *)title artist:(NSString *)artist album:(NSString *)album durationMs:(uint32_t)durationMs done:(void(^)(NSArray *,NSString *,BOOL))done{
 [Asks addObject:@(durationMs)];
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((durationMs?0:0.3)*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  if(durationMs)done(@[@{@"ms":@0,@"text":@"line one"},@{@"ms":@5000,@"text":@"line two"}],@"synced",NO);else done(@[],@"none",NO);
 });
}
@end

static void Spin(double seconds){[NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];}
static void Publish(NSString *title,uint32_t duration,double progress,BOOL playing){
 Now=@{@"title":title,@"artist":@"Artist",@"album":@"Album",@"playing":@(playing),@"progress_ms":@(progress),@"duration_ms":@(duration),@"rate":@(playing?1:0)};
 [NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];Spin(0.05);
}
static BOOL Synced(TMPlayer *p){return p.lyrics.count==2&&[p.lyrics[1][@"text"] isEqual:@"line two"];}

// Capture the real bridge's CLOCK state payload; no file leaves the host.
@interface ClockBridge:TMMusicBridge
@property(nonatomic) uint32_t acknowledged;
@end
@implementation ClockBridge
- (void)send:(unsigned)op data:(NSData *)data offset:(NSUInteger)off final:(BOOL)final{
 if(op==TM_OPEN)[self setValue:@NO forKey:@"needOpen"];   // model's successful OPEN
 if(op==TM_CLOCK){uint32_t req=0;memcpy(&req,(const uint8_t *)data.bytes+12,4);self.acknowledged=req;}
}
@end
static NSDictionary *Control(unsigned event,uint32_t sid,uint32_t gen,uint32_t req){
 uint8_t raw[32]={'T','M','A','1',1,event,TM_OK,3};memcpy(raw+8,&sid,4);memcpy(raw+12,&gen,4);memcpy(raw+20,&req,4);uint32_t crc=tm_crc(raw,28);memcpy(raw+28,&crc,4);
 NSMutableString *hex=[NSMutableString new];for(unsigned i=0;i<32;i++)[hex appendFormat:@"%02x",raw[i]];
 NSData *j=[NSJSONSerialization dataWithJSONObject:@{@"cmd":@"turbo_music_v1",@"payload":@{@"data":hex}} options:0 error:nil];
 NSMutableData *wire=[NSMutableData dataWithBytes:(uint8_t[]){8,1,16,6,26,(uint8_t)j.length} length:6];[wire appendData:j];
 return @{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":@"peer",@"payload":wire}};
}
static void GlassesControls(TMPlayer *player){
 TMMusicBridge *original=[player valueForKey:@"bridge"];ClockBridge *bridge=[ClockBridge new];
 bridge.command=original.command;bridge.snapshot=original.snapshot;[player setValue:bridge forKey:@"bridge"];
 __block unsigned actions=0;Method step=class_getInstanceMethod(TMPlayer.class,@selector(step:)),play=class_getInstanceMethod(TMPlayer.class,@selector(play:allowTransfer:));
 IMP oldStep=method_setImplementation(step,imp_implementationWithBlock(^(id p,NSInteger delta){actions++;}));
 IMP oldPlay=method_setImplementation(play,imp_implementationWithBlock(^(id p,BOOL v,BOOL transfer){actions++;}));
 __block double now=500;bridge.clock=^{return now;};[bridge openWithCover:nil lyrics:nil];
 uint32_t sid=[[bridge valueForKey:@"sid"] unsignedIntValue],gen=[[bridge valueForKey:@"gen"] unsignedIntValue];
 unsigned acks=0;
 for(unsigned i=0;i<2;i++){now+=.15;[bridge consume:Control(i?TM_PAUSE:TM_PREV,sid,gen,80+i)];now+=.15;[bridge pump];acks+=bridge.acknowledged==80+i;}
 method_setImplementation(step,oldStep);method_setImplementation(play,oldPlay);
 printf("T6 glasses controls: CLOCK acks %u/2, player commands %u\n",acks,actions);assert(acks==2&&!actions);
}
int main(int argc,char **argv){@autoreleasepool{
 Root=[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"music-glasses-%d",getpid()]];
 [NSFileManager.defaultManager createDirectoryAtPath:Root withIntermediateDirectories:YES attributes:nil error:nil];
 [NSUserDefaults.standardUserDefaults removePersistentDomainForName:NSProcessInfo.processInfo.processName];
 Asks=[NSMutableArray new];
 TMPlayer *player=TMPlayer.shared;assert(!player.glassesSource);
 // Before anything is synced, the bridge's note follows the glasses' status (MusicPlayer.m wires TDGlassesCaps in).
 Caps=0;assert([player.bridgeStatus isEqual:TIOText(@"music.bridge.idleUnknown")]);
 Caps=TD_CAPS_TMG24;assert([player.bridgeStatus isEqual:TIOText(@"music.bridge.idle")]);
 Caps=TD_CAPS_ALL;assert([player.bridgeStatus isEqual:TIOText(@"music.bridge.idle")]);   // TMG4 has TMU1 too
 Caps=0;

 // The app publishes the title first: the glasses' first set has duration 0 (unknown), and lrclib finds nothing for it.
 Publish(@"Song A",0,0,YES);
 assert(player.glassesSource);assert(Asks.count==1&&Asks[0].unsignedIntValue==0);
 Spin(0.4);assert(player.lyrics.count==1&&[player.lyrics[0][@"text"] isEqual:TIOText(@"music.lyrics.none")]);
 // The duration arrives later: a new set with the same text. Lyrics are asked again with the real duration and found.
 Publish(@"Song A",215000,1200,YES);
 assert(Asks.count==2&&Asks[1].unsignedIntValue==215000);assert(Synced(player));
 // Clock updates of the same song (position, pause, play) ask nothing more and keep the lyrics.
 Publish(@"Song A",215000,4000,YES);Publish(@"Song A",215000,9000,NO);Publish(@"Song A",215000,9000,YES);
 for(int i=0;i<4;i++)Spin(0.2);   // the player's 0.15 s timer runs too
 assert(Asks.count==2);assert(Synced(player));
 // A new song with its duration at once: one ask, with that duration.
 Publish(@"Song B",180000,0,YES);assert(Asks.count==3&&Asks[2].unsignedIntValue==180000);assert(Synced(player));
 Spin(0.5);assert(Asks.count==3);
 // A slow lookup: the duration arrives while the duration-0 ask is still out. The duration ask's rows show, and the late
 // duration-0 answer ("none") is dropped: it belongs to the earlier set (an older ticket).
 Publish(@"Song C",0,0,YES);assert(Asks.count==4&&Asks[3].unsignedIntValue==0);
 Publish(@"Song C",200000,300,YES);assert(Asks.count==5&&Asks[4].unsignedIntValue==200000);assert(Synced(player));
 Spin(0.5);assert(Synced(player));assert(Asks.count==5);

 GlassesControls(player);
 Now=nil;Stopped=YES;[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];Spin(.05);
 TMMusicBridge *bridge=[player valueForKey:@"bridge"];NSDictionary *idle=bridge.snapshot();
 BOOL neutral=!player.song&&[idle[@"title"] isEqual:TIOText(@"music.anyApp.idleTitle")]&&
  [idle[@"artist"] isEqual:TIOText(@"music.anyApp.idleArtist")]&&[player.status isEqual:TIOText(@"music.anyApp.reconnecting")];
 Method signedIn=class_getInstanceMethod(TMSpotifyAuth.class,@selector(signedIn));
 IMP old=method_setImplementation(signedIn,imp_implementationWithBlock(^BOOL(id a){return YES;}));
 idle=bridge.snapshot();BOOL spotify=[idle[@"title"] isEqual:TIOText(@"music.glasses.idleTitle")]&&[idle[@"artist"] isEqual:TIOText(@"music.glasses.idleArtist")];
 method_setImplementation(signedIn,old);printf("idle snapshot: any-app %d, Spotify %d\n",neutral,spotify);assert(neutral&&spotify);

 [NSUserDefaults.standardUserDefaults removePersistentDomainForName:NSProcessInfo.processInfo.processName];
 [NSFileManager.defaultManager removeItemAtPath:Root error:nil];
 puts("PASS music from any app: a duration that arrives later asks lrclib again with it; a late answer for the earlier set is dropped; clock updates of the same song ask nothing");
}return 0;}
