// TMG25 controls on the phone (C38) through the real MusicPlayer.m: the Music page's buttons for a song from another app. The
// row is there only while the glasses take op 3 (the remote link's support Yes); on TMG24 (support No) nothing is sent and the
// row stays away. A button asks the remote link for op 3 with origin phone: Play or Pause explicit by what the row shows, Next,
// Previous. Play and Pause flip the row's symbol at once, but the song's own state, which goes to the lens in the CLOCK, is not
// touched before the glasses answer (the lens shows a phone button only once the iPhone accepted it, owner decision 12). The
// answer sets the status line to the owner's word (Playing, Paused, Next, Previous) for 3 s when accepted, or to what kept it
// from acting for 10 s; a refused Play or Pause rolls the symbol back; an accepted one stays until the song follows or 3 s.
// VoiceOver hears a phone button's Next or Previous and every answer that did not act. While a command is out, or when the
// playing app's list lacks a command, its button is disabled. A lens key's answer shows on the status line too, unannounced.
// The remote link is faked here (MediaRemote.m has its own group, media-remote). No request reaches the network: lyrics answer
// at once with none, covers are off. MusicPlayer.m compiles unchanged against tests/shims/UIKit/UIKit.h.
#import "MusicPlayer.h"
#import "MusicBridge.h"
#import "MediaRemote.h"
#import "SpotifyAPI.h"
#import "SpotifyLyrics.h"
#import "SpotifyAuth.h"
#import "CoverLookup.h"
#import "TIOLanguage.h"
#import <objc/runtime.h>
#include "music.h"
#include "media_codec.h"
#include "diagnostics.h"
#include <stdio.h>
#include <stdlib.h>
static unsigned Checks;
#define CHECK(x) do { Checks++; if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();} } while(0)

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
NSString *NSHomeDirectory(void){CHECK(Root.length);return Root;}   // test.py defines NSHomeDirectory=TIOTestHome for every linked source
NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@0};}
#import "ProtocolContext.h"
TIOProtocolLink TIOProtocolLinkState(void){return TIOProtocolLinkUp;}
NSString *const TIOProtocolLinkDidChangeNotification=@"linkChange";
id TIOProtocolPlugin(void){return nil;}
NSString *TIOProtocolDevice(void){return @"peer";}
void TDPDiagConfigure(NSURL *url){(void)url;}
NSNotificationName const TIOMediaDidChangeNotification=@"TIOMediaDidChange";
static NSDictionary *Now;
BOOL TIOMediaSourceAvailable(void){return YES;}
NSDictionary *TIOMediaSwitchStatus(void){return @{@"notUpdating":@NO};}
BOOL TIOMediaSupported(void){return YES;}
uint32_t TDGlassesCaps(void){return TD_CAPS_TMG24;}
NSDictionary *TIOMediaNowPlaying(void){return Now;}
TMSpotifyHTTP TMSpotifyDefaultHTTP(void){return ^(NSURLRequest *req,TMSpotifyHTTPDone done){fprintf(stderr,"FAIL: a request for %s\n",req.URL.host.UTF8String);abort();};}

// The remote link, faked: support, one command out, the iPhone's list, and every op 3 the player asked for (command, origin).
NSNotificationName const TIOMediaRemoteDidAnswerNotification=@"TIOMediaRemoteDidAnswer";
static TIOMediaRemoteSupport Support=TIOMediaRemoteNo;static BOOL Out;static uint16_t Mask=0x1f;static NSMutableArray<NSArray<NSNumber *> *> *Asked;
BOOL TIOMediaRemoteSend(uint8_t command,uint8_t origin){if(Support!=TIOMediaRemoteYes||Out)return NO;[Asked addObject:@[@(command),@(origin)]];Out=YES;return YES;}
BOOL TIOMediaRemoteAllows(uint8_t command){return (Mask>>command)&1u;}
NSDictionary *TIOMediaRemoteState(void){return @{@"support":@(Support),@"busy":@(Out)};}

@interface FakeSpotify:NSObject
@end
@implementation FakeSpotify
- (BOOL)signedIn{return NO;}
- (NSString *)clientID{return @"fixture";}
- (double)backoffUntil{return 0;}
@end
@interface QuietLyrics:TMSpotifyLyrics
@end
@implementation QuietLyrics
- (void)lyricsForID:(NSString *)trackID title:(NSString *)title artist:(NSString *)artist album:(NSString *)album durationMs:(uint32_t)durationMs done:(void(^)(NSArray *,NSString *,BOOL))done{done(@[],@"none",NO);}
@end
static double OwnerTime=1000;
@interface ControlsPlayer:TMPlayer
@end
@implementation ControlsPlayer
- (double)ownerTime{return OwnerTime;}
@end
// The lens side: every CLOCK the player asks for (a change of the song's own state).
static unsigned Clocks;
@interface ControlsBridge:TMMusicBridge
@end
@implementation ControlsBridge
- (BOOL)active{return YES;}
- (void)openWithCover:(NSData *)cover lyrics:(NSArray *)lyrics{}
- (void)reopen{}
- (void)assetsCover:(NSData *)cover lyrics:(NSArray *)lyrics{}
- (void)changed{Clocks++;}
- (void)pump{}
@end

static void Spin(double seconds){[NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];}
static void Publish(NSString *title,BOOL playing){
 Now=@{@"title":title,@"artist":@"Example Artist",@"album":@"Album",@"playing":@(playing),@"progress_ms":@0,@"duration_ms":@200000,@"rate":@(playing?1:0),@"truncated":@0};
 [NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];Spin(0.05);
}
static NSMutableArray<NSString *> *Announced;static unsigned ControlPosts;
// The glasses' answer to the command out (as TIOMediaRemoteDidAnswerNotification carries it).
static void Answer(uint8_t command,uint8_t origin,TIOMediaRemoteOutcome outcome){
 Out=NO;[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaRemoteDidAnswerNotification object:nil
  userInfo:@{@"command":@(command),@"origin":@(origin),@"outcome":@(outcome),@"result":@0,@"status":@0xff,@"late":@NO,@"at":@(OwnerTime)}];Spin(0.02);
}
static NSArray *Op(uint8_t command,uint8_t origin){return @[@(command),@(origin)];}

int main(int argc,char **argv){@autoreleasepool{
 Root=[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"music-glasses-controls-%d",getpid()]];
 [NSFileManager.defaultManager createDirectoryAtPath:Root withIntermediateDirectories:YES attributes:nil error:nil];
 NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;[defaults removePersistentDomainForName:NSProcessInfo.processInfo.processName];
 [defaults setBool:NO forKey:TMMusicCoversKey];   // this group is about the controls: no cover lookup
 FakeSpotify *spotify=[FakeSpotify new];
 for(Class cls in @[TMSpotifyAuth.class,TMSpotifyAPI.class])method_setImplementation(class_getClassMethod(cls,@selector(shared)),imp_implementationWithBlock(^id(id r){return spotify;}));
 QuietLyrics *lyrics=[[QuietLyrics alloc]initWithHTTP:^(NSURLRequest *r,TMSpotifyHTTPDone d){abort();}];
 method_setImplementation(class_getClassMethod(TMSpotifyLyrics.class,@selector(shared)),imp_implementationWithBlock(^id(id r){return lyrics;}));
 Asked=[NSMutableArray new];Announced=[NSMutableArray new];
 [NSNotificationCenter.defaultCenter addObserverForName:TMPlayerControlDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *n){
  ControlPosts++;NSString *a=n.userInfo[@"announce"];if(a)[Announced addObject:a];}];
 TMPlayer *player=[ControlsPlayer new];ControlsBridge *bridge=[ControlsBridge new];
 TMMusicBridge *original=[player valueForKey:@"bridge"];bridge.command=original.command;bridge.snapshot=original.snapshot;[player setValue:bridge forKey:@"bridge"];

 // 1. TMG24 (no answer to the probe): a glasses song has no controls; the buttons, were they pressed, send nothing.
 Publish(@"Song One",NO);CHECK(player.glassesSource&&!player.glassesControls);
 CHECK(![player controlEnabled:-1]&&![player controlEnabled:0]&&![player controlEnabled:1]);
 [player play:YES];[player step:1];[player step:-1];Spin(0.02);CHECK(Asked.count==0&&ControlPosts==0&&!player.shownPlaying);
 printf("TMG24: no controls row, presses send nothing\n");

 // 2. TMG25: the row is there and every button can be pressed. Play (the row shows paused): op 3 Play from the phone; the symbol
 //    flips at once, the song's own state does not (no CLOCK to the lens before the answer), and every button waits.
 Support=TIOMediaRemoteYes;CHECK(player.glassesControls&&[player controlEnabled:-1]&&[player controlEnabled:0]&&[player controlEnabled:1]);
 unsigned clocks=Clocks;[player play:!player.shownPlaying];
 CHECK([Asked isEqual:(@[Op(TMQ_RC_PLAY,TMQ_FROM_PHONE)])]&&player.shownPlaying&&!player.playing&&Clocks==clocks&&ControlPosts==1);
 CHECK(![player controlEnabled:-1]&&![player controlEnabled:0]&&![player controlEnabled:1]);
 [player step:1];CHECK(Asked.count==1);   // one command at a time: not taken
 // Accepted: the owner's word on the status line for 3 s; the symbol stays until the song follows.
 Answer(TMQ_RC_PLAY,TMQ_FROM_PHONE,TIOMediaRemoteOK);
 CHECK([player.status isEqual:TIOText(@"music.status.playing")]&&player.shownPlaying&&Announced.count==0&&[player controlEnabled:0]);
 Publish(@"Song One",YES);CHECK(player.playing&&player.shownPlaying);
 OwnerTime+=3;CHECK([player.status isEqual:TIOText(@"music.status.playing")]);   // the song's own status, the same word
 // 3. Pause, refused (the app refused it, or the link dropped): the symbol rolls back, the status line says why, VoiceOver hears it.
 [player play:!player.shownPlaying];CHECK([Asked.lastObject isEqual:Op(TMQ_RC_PAUSE,TMQ_FROM_PHONE)]&&!player.shownPlaying&&player.playing);
 Answer(TMQ_RC_PAUSE,TMQ_FROM_PHONE,TIOMediaRemoteRefused);
 CHECK(player.shownPlaying&&[player.status isEqual:TIOText(@"music.control.refused")]&&[Announced.lastObject isEqual:TIOText(@"music.control.refused")]);
 OwnerTime+=9.9;CHECK([player.status isEqual:TIOText(@"music.control.refused")]);OwnerTime+=0.1;CHECK([player.status isEqual:TIOText(@"music.status.playing")]);
 // 4. Pause accepted, but the app ignores it: after 3 s the symbol follows the song again.
 [player play:NO];Answer(TMQ_RC_PAUSE,TMQ_FROM_PHONE,TIOMediaRemoteOK);CHECK(!player.shownPlaying&&[player.status isEqual:TIOText(@"music.status.paused")]);
 OwnerTime+=2.9;CHECK(!player.shownPlaying);OwnerTime+=0.1;CHECK(player.shownPlaying&&player.playing);
 // 5. Next and Previous: no symbol flip; accepted is announced with its word. No answer in time is announced too.
 NSUInteger announced=Announced.count;
 [player step:1];CHECK([Asked.lastObject isEqual:Op(TMQ_RC_NEXT,TMQ_FROM_PHONE)]&&player.shownPlaying);Answer(TMQ_RC_NEXT,TMQ_FROM_PHONE,TIOMediaRemoteOK);
 CHECK([player.status isEqual:TIOText(@"music.next")]&&Announced.count==announced+1&&[Announced.lastObject isEqual:TIOText(@"music.next")]);
 [player step:-1];CHECK([Asked.lastObject isEqual:Op(TMQ_RC_PREVIOUS,TMQ_FROM_PHONE)]);Answer(TMQ_RC_PREVIOUS,TMQ_FROM_PHONE,TIOMediaRemoteNoAnswer);
 CHECK([player.status isEqual:TIOText(@"music.control.noAnswer")]&&[Announced.lastObject isEqual:TIOText(@"music.control.noAnswer")]);
 // 6. The other answers, each with its own line: busy, not ready, unsupported (and the list then disables the button), not sent.
 struct {TIOMediaRemoteOutcome outcome;NSString *key;} lines[]={{TIOMediaRemoteBusy,@"music.control.busy"},{TIOMediaRemoteNotReady,@"music.control.notReady"},
  {TIOMediaRemoteUnsupported,@"music.control.unsupported"},{TIOMediaRemoteNotSent,@"music.control.notSent"}};
 for(unsigned i=0;i<4;i++){OwnerTime+=20;[player step:1];Answer(TMQ_RC_NEXT,TMQ_FROM_PHONE,lines[i].outcome);
  CHECK([player.status isEqual:TIOText(lines[i].key)]&&![TIOText(lines[i].key) isEqual:lines[i].key]&&[Announced.lastObject isEqual:TIOText(lines[i].key)]);}
 Mask=0x7;CHECK(![player controlEnabled:1]&&![player controlEnabled:-1]&&[player controlEnabled:0]);Mask=0x1f;
 // 7. A lens key's answer shows on the status line, unannounced, and never moves the row's symbol.
 OwnerTime+=20;announced=Announced.count;Out=YES;Answer(TMQ_RC_PAUSE,TMQ_FROM_LENS,TIOMediaRemoteOK);
 CHECK([player.status isEqual:TIOText(@"music.status.paused")]&&Announced.count==announced&&player.shownPlaying);
 // Every op 3 the buttons asked for came from the phone, and none is a Toggle.
 for(NSArray *a in Asked){CHECK([a[1] isEqual:@(TMQ_FROM_PHONE)]&&![a[0] isEqual:@(TMQ_RC_TOGGLE)]);}
 // 8. A song that is not from the glasses (here: none) sends no op 3 from the buttons.
 OwnerTime+=20;Now=nil;[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];Spin(0.05);
 NSUInteger asked=Asked.count;CHECK(!player.glassesSource&&!player.glassesControls);[player play:YES];[player step:1];Spin(0.02);CHECK(Asked.count==asked);
 printf("TMG25: %lu op 3 from the buttons (Play, Pause, Next, Previous; never Toggle), symbol rolled back on a refusal, %lu announcements\n",(unsigned long)Asked.count,(unsigned long)Announced.count);
 [defaults removePersistentDomainForName:NSProcessInfo.processInfo.processName];[NSFileManager.defaultManager removeItemAtPath:Root error:nil];
 printf("music-glasses-controls: PASS (%u checks)\n",Checks);
}return 0;}
