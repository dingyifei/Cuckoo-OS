// TMG25 controls on the phone through the real MusicPlayer.m: the Music page's buttons for a song from another app. The
// row is there only while the glasses take op 3 (the remote link's support Yes); on TMG24 (support No) nothing is sent and the
// row stays away. A button asks the remote link for op 3 with origin phone: Play or Pause explicit by what the row shows, Next,
// Previous. Play and Pause flip the row's symbol at once, but the song's own state, which goes to the lens in the CLOCK, is not
// touched before the glasses answer (the lens shows a phone button only once the iPhone accepted it). The
// answer sets the status line to the word for it (Playing, Paused, Next, Previous) for 3 s when accepted, or to what kept it
// from acting for 10 s; a refused Play or Pause rolls the symbol back; an accepted one stays until the song follows or 3 s.
// VoiceOver hears a phone button's Next or Previous and every answer that did not act. While a command is out, or when the
// playing app's list lacks a command, its button is disabled. A lens key's answer shows on the status line too, unannounced.
// The remote link is faked here (MediaRemote.m has its own group, media-remote), except in 7c, where a real TIOMediaRemoteLink
// answers, so a link that ends goes through its own settle. No request reaches the network: lyrics answer
// at once with none, covers are off. MusicPlayer.m compiles unchanged against tests/shims/UIKit/UIKit.h.
#import "MusicPlayer.h"
#import "MusicBridge.h"
#import "MediaRemote.h"
#import "MusicLyrics.h"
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
id TIOProtocolPlugin(TIOFeature feature){return nil;}
NSString *TIOProtocolDevice(void){return @"peer";}
void TDPDiagConfigure(NSURL *url){(void)url;}
NSNotificationName const TIOMediaDidChangeNotification=@"TIOMediaDidChange";
static NSDictionary *Now;
void TIOMediaAskForSong(void){}
BOOL TIOMediaSourceAvailable(void){return YES;}
NSDictionary *TIOMediaSwitchStatus(void){return @{@"notUpdating":@NO};}
BOOL TIOMediaSupported(void){return YES;}
uint32_t TDGlassesCaps(void){return TD_CAPS_TMG24;}
NSDictionary *TIOMediaNowPlaying(void){return Now;}
TMHTTP TMDefaultHTTP(void){return ^(NSURLRequest *req,TMHTTPDone done){fprintf(stderr,"FAIL: a request for %s\n",req.URL.host.UTF8String);abort();};}

// The remote link, faked: support, one command out, the iPhone's list, and every op 3 the player asked for (command, origin).
// While Real is set (7c), the real remote link (MediaRemote.m) takes the sends instead; its answers post as the runtime posts them.
NSNotificationName const TIOMediaRemoteDidAnswerNotification=@"TIOMediaRemoteDidAnswer";
static TIOMediaRemoteSupport Support=TIOMediaRemoteNo;static BOOL Out;static uint16_t Mask=0x1f;static NSMutableArray<NSArray<NSNumber *> *> *Asked;
static TIOMediaRemoteLink *Real;static NSString *RealPeer;static NSMutableArray<NSData *> *RealWire;
BOOL TIOMediaRemoteSend(uint8_t command,uint8_t origin){
 if(Real){if(![Real send:command origin:origin])return NO;[Asked addObject:@[@(command),@(origin)]];return YES;}
 if(Support!=TIOMediaRemoteYes||Out)return NO;[Asked addObject:@[@(command),@(origin)]];Out=YES;return YES;
}
BOOL TIOMediaRemoteAllows(uint8_t command){return Real?[Real allows:command]:(Mask>>command)&1u;}
NSDictionary *TIOMediaRemoteState(void){return Real?@{@"support":@(Real.support),@"busy":@(Real.busy)}:@{@"support":@(Support),@"busy":@(Out)};}
static TMQCommand RealAt(NSUInteger i){uint8_t raw[32];TMQCommand q;CHECK(i<RealWire.count&&tms_uncarrier(RealWire[i].bytes,RealWire[i].length,raw,false)&&tmq_decode(raw,32,&q)&&q.op==TMQ_REMOTE);return q;}
static NSDictionary *RealReply(TMQCommand q,uint8_t result,uint8_t status){
 TMRReply r={.request=q.request,.op=TMQ_REMOTE,.result=result,.live=TMR_LIVE_RUNNING,.command=q.command,.origin=q.origin,.status=status,.flags=TMR_RC_FOUND|TMR_RC_LIST,.supported=0x1f};
 uint8_t out[32],wire[74];tmr_encode(out,&r);tms_carrier(wire,out,true);
 return @{@"eventType":@"messageReceived",@"message":@{@"deviceId":RealPeer,@"businessId":@15,@"payload":[NSData dataWithBytes:wire length:74]}};
}
// The real link on a new link: probe answered, support Yes.
static void RealLinkUp(void){
 RealPeer=@"glasses-1";CHECK([Real probe]);CHECK([Real consume:RealReply(RealAt(RealWire.count-1),TMR_OK,0xff)]&&Real.support==TIOMediaRemoteYes);
}

@interface QuietLyrics:TMLyrics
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
static void AnswerStatus(uint8_t command,uint8_t origin,TIOMediaRemoteOutcome outcome,uint8_t status){
 Out=NO;[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaRemoteDidAnswerNotification object:nil
  userInfo:@{@"command":@(command),@"origin":@(origin),@"outcome":@(outcome),@"result":@0,@"status":@(status),@"late":@NO,@"at":@(OwnerTime)}];Spin(0.02);
}
static void Answer(uint8_t command,uint8_t origin,TIOMediaRemoteOutcome outcome){AnswerStatus(command,origin,outcome,0xff);}
static NSArray *Op(uint8_t command,uint8_t origin){return @[@(command),@(origin)];}

int main(int argc,char **argv){@autoreleasepool{
 Root=[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"music-glasses-controls-%d",getpid()]];
 [NSFileManager.defaultManager createDirectoryAtPath:Root withIntermediateDirectories:YES attributes:nil error:nil];
 NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;[defaults removePersistentDomainForName:NSProcessInfo.processInfo.processName];
 [defaults setBool:NO forKey:TMMusicCoversKey];   // this group is about the controls: no cover lookup
 QuietLyrics *lyrics=[[QuietLyrics alloc]initWithHTTP:^(NSURLRequest *r,TMHTTPDone d){abort();}];
 method_setImplementation(class_getClassMethod(TMLyrics.class,@selector(shared)),imp_implementationWithBlock(^id(id r){return lyrics;}));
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
 // Accepted: the command's word on the status line for 3 s; the symbol stays until the song follows.
 Answer(TMQ_RC_PLAY,TMQ_FROM_PHONE,TIOMediaRemoteOK);
 CHECK([player.status isEqual:TIOText(@"music.status.playing")]&&player.shownPlaying&&Announced.count==0&&[player controlEnabled:0]);
 Publish(@"Song One",YES);CHECK(player.playing&&player.shownPlaying);
 OwnerTime+=3;CHECK([player.status isEqual:TIOText(@"music.status.playing")]);   // the song's own status, the same word
 // 3. Pause, not done (WRITE_FAILED 0x85): the symbol rolls back, the status line gives the status as a number and names no cause
 //    (the TMG25 contract), VoiceOver hears it.
 [player play:!player.shownPlaying];CHECK([Asked.lastObject isEqual:Op(TMQ_RC_PAUSE,TMQ_FROM_PHONE)]&&!player.shownPlaying&&player.playing);
 AnswerStatus(TMQ_RC_PAUSE,TMQ_FROM_PHONE,TIOMediaRemoteFailed,0x85);
 NSString *notDone=[TIOText(@"music.control.failed") stringByReplacingOccurrencesOfString:@"%@" withString:@"0x85"];
 CHECK(player.shownPlaying&&[player.status isEqual:notDone]&&[Announced.lastObject isEqual:notDone]&&[notDone containsString:@"0x85"]);
 CHECK(![notDone.lowercaseString containsString:@"refus"]&&![notDone containsString:@"拒绝"]&&![notDone containsString:@"断开"]);
 OwnerTime+=9.9;CHECK([player.status isEqual:notDone]);OwnerTime+=0.1;CHECK([player.status isEqual:TIOText(@"music.status.playing")]);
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
  {TIOMediaRemoteUnsupported,@"music.control.unsupported"},{TIOMediaRemoteNotSent,@"music.control.notSent"},{TIOMediaRemoteStale,@"music.control.stale"}};
 for(unsigned i=0;i<5;i++){OwnerTime+=20;[player step:1];Answer(TMQ_RC_NEXT,TMQ_FROM_PHONE,lines[i].outcome);
  CHECK([player.status isEqual:TIOText(lines[i].key)]&&![TIOText(lines[i].key) isEqual:lines[i].key]&&[Announced.lastObject isEqual:TIOText(lines[i].key)]);}
 Mask=0x7;CHECK(![player controlEnabled:1]&&![player controlEnabled:-1]&&[player controlEnabled:0]);Mask=0x1f;
 //    STALE (0xff) has its own line, not the busy one; a failed write with status 0xff still shows the number.
 CHECK(![TIOText(@"music.control.stale") isEqual:TIOText(@"music.control.busy")]);
 OwnerTime+=20;[player step:1];AnswerStatus(TMQ_RC_NEXT,TMQ_FROM_PHONE,TIOMediaRemoteFailed,0xff);
 CHECK([player.status isEqual:[TIOText(@"music.control.failed") stringByReplacingOccurrencesOfString:@"%@" withString:@"0xff"]]);
 // 7. A lens key's answer shows on the status line, unannounced, and never moves the row's symbol.
 OwnerTime+=20;announced=Announced.count;Out=YES;Answer(TMQ_RC_PAUSE,TMQ_FROM_LENS,TIOMediaRemoteOK);
 CHECK([player.status isEqual:TIOText(@"music.status.paused")]&&Announced.count==announced&&player.shownPlaying);
 Out=NO;
 // Every op 3 the buttons asked for came from the phone, and none is a Toggle.
 for(NSArray *a in Asked){CHECK([a[1] isEqual:@(TMQ_FROM_PHONE)]&&![a[0] isEqual:@(TMQ_RC_TOGGLE)]);}
 // 7b. A lens key that cannot be sent (a command still out, or no controls): a short note for 3 s, never announced, nothing asked.
 TMMusicBridge *lens=[player valueForKey:@"bridge"];
 OwnerTime+=20;announced=Announced.count;NSUInteger asked7=Asked.count;Out=YES;lens.command(@{@"event":@(TM_NEXT),@"request":@300});Spin(0.02);
 CHECK(Asked.count==asked7&&[player.status isEqual:TIOText(@"music.control.busy")]&&Announced.count==announced);
 OwnerTime+=2.9;CHECK([player.status isEqual:TIOText(@"music.control.busy")]);OwnerTime+=0.1;CHECK(![player.status isEqual:TIOText(@"music.control.busy")]);
 Out=NO;Support=TIOMediaRemoteNo;lens.command(@{@"event":@(TM_PREV),@"request":@301});Spin(0.02);
 CHECK(Asked.count==asked7&&[player.status isEqual:TIOText(@"music.control.notReady")]);Support=TIOMediaRemoteYes;OwnerTime+=20;
 //    A lens key that is sent sets no note of its own (the answer does).
 NSString *before=player.status;lens.command(@{@"event":@(TM_NEXT),@"request":@302});Spin(0.02);
 CHECK(Asked.count==asked7+1&&[Asked.lastObject isEqual:Op(TMQ_RC_NEXT,TMQ_FROM_LENS)]&&[player.status isEqual:before]);[Asked removeLastObject];Out=NO;
 // 7b2. A knob turn on an app without next and previous: after the refusal it goes out once as the skip the app's list has, and the status
 //      line keeps its word for the answer. A list without the skips, and a button on the phone, get the refusal's own line.
 NSString *(^turn)(uint8_t,uint8_t)=^NSString *(uint8_t command,uint8_t origin){OwnerTime+=20;[Asked removeAllObjects];Out=YES;Answer(command,origin,TIOMediaRemoteUnsupported);return player.status;};
 Mask=0x0607;NSString *quiet=player.status;
 CHECK([turn(TMQ_RC_NEXT,TMQ_FROM_LENS) isEqual:quiet]&&[Asked isEqual:(@[Op(TIOMediaRemoteSkipForward,TMQ_FROM_LENS)])]);
 Answer(TIOMediaRemoteSkipForward,TMQ_FROM_LENS,TIOMediaRemoteOK);CHECK([player.status isEqual:TIOText(@"music.next")]&&Asked.count==1);
 (void)turn(TMQ_RC_PREVIOUS,TMQ_FROM_LENS);CHECK([Asked isEqual:(@[Op(TIOMediaRemoteSkipBackward,TMQ_FROM_LENS)])]);
 Answer(TIOMediaRemoteSkipBackward,TMQ_FROM_LENS,TIOMediaRemoteUnsupported);CHECK([player.status isEqual:TIOText(@"music.control.unsupported")]&&Asked.count==1);   // never a third try
 CHECK([turn(TMQ_RC_NEXT,TMQ_FROM_PHONE) isEqual:TIOText(@"music.control.unsupported")]&&!Asked.count);
 Mask=0x7;CHECK([turn(TMQ_RC_NEXT,TMQ_FROM_LENS) isEqual:TIOText(@"music.control.unsupported")]&&!Asked.count);
 Mask=0x1f;OwnerTime+=20;
 // 7c. Through the real remote link (MediaRemote.m): a link drop with Play out settles it as NoAnswer before the link forgets it
 //     (-forget), so the symbol rolls back and VoiceOver hears it once. A drop while waiting for TMR_LATE after the glasses' own
 //     TMR_NO_ANSWER adds no second NoAnswer: still one announcement. When the feed brings the song back paused, the row shows play
 //     and one press plays.
 OwnerTime+=20;Publish(@"Song One",NO);CHECK(!player.shownPlaying);
 RealWire=[NSMutableArray new];
 Real=[[TIOMediaRemoteLink alloc]initWithPeer:^{return RealPeer;} allowed:^BOOL{return YES;} clock:^{return OwnerTime;}
   after:^(double seconds,dispatch_block_t block){(void)seconds;(void)block;} send:^BOOL(NSData *data){[RealWire addObject:data];return YES;}];
 Real.answered=^(NSDictionary *last){[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaRemoteDidAnswerNotification object:nil userInfo:last];};
 RealLinkUp();NSUInteger heard=Announced.count;
 [player play:!player.shownPlaying];CHECK([Asked.lastObject isEqual:Op(TMQ_RC_PLAY,TMQ_FROM_PHONE)]&&player.shownPlaying&&Real.busy);
 RealPeer=nil;[Real reset];Spin(0.02);   // the link drops (the runtime's Unlatch resets the link)
 CHECK(!Real.busy&&!player.shownPlaying&&Announced.count==heard+1&&[Announced.lastObject isEqual:TIOText(@"music.control.noAnswer")]);
 RealLinkUp();OwnerTime+=20;heard=Announced.count;
 [player play:!player.shownPlaying];TMQCommand out=RealAt(RealWire.count-1);CHECK(out.command==TMQ_RC_PLAY&&out.origin==TMQ_FROM_PHONE);
 CHECK([Real consume:RealReply(out,TMR_NO_ANSWER,0xff)]);Spin(0.02);
 CHECK(Real.busy&&!player.shownPlaying&&Announced.count==heard+1);   // NoAnswer heard; out until TMR_LATE
 RealPeer=nil;[Real reset];Spin(0.02);CHECK(!Real.busy&&Announced.count==heard+1);   // the drop: no second NoAnswer
 printf("through the real remote link: a drop with Play out rolls back and is heard once; a drop waiting for TMR_LATE adds nothing\n");
 Real=nil;Out=NO;
 Now=nil;[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];Spin(0.05);
 OwnerTime+=20;Publish(@"Song One",NO);CHECK(player.glassesSource&&!player.playing&&!player.shownPlaying);
 [player play:!player.shownPlaying];CHECK([Asked.lastObject isEqual:Op(TMQ_RC_PLAY,TMQ_FROM_PHONE)]);Answer(TMQ_RC_PLAY,TMQ_FROM_PHONE,TIOMediaRemoteOK);
 // 7d. The row's buttons through the player (pressControl:, which = the button's tag - 1, MusicControlsRow.m): Previous, Play or
 //     Pause by what the row shows (both ways), Next; anything else nothing.
 OwnerTime+=20;NSUInteger asked7d=Asked.count;
 [player pressControl:-1];Answer(TMQ_RC_PREVIOUS,TMQ_FROM_PHONE,TIOMediaRemoteOK);CHECK([Asked.lastObject isEqual:Op(TMQ_RC_PREVIOUS,TMQ_FROM_PHONE)]);
 [player pressControl:1];Answer(TMQ_RC_NEXT,TMQ_FROM_PHONE,TIOMediaRemoteOK);CHECK([Asked.lastObject isEqual:Op(TMQ_RC_NEXT,TMQ_FROM_PHONE)]);
 OwnerTime+=20;BOOL shown=player.shownPlaying;[player pressControl:0];CHECK([Asked.lastObject isEqual:Op(shown?TMQ_RC_PAUSE:TMQ_RC_PLAY,TMQ_FROM_PHONE)]);
 Answer(shown?TMQ_RC_PAUSE:TMQ_RC_PLAY,TMQ_FROM_PHONE,TIOMediaRemoteFailed);OwnerTime+=20;
 shown=player.shownPlaying;[player pressControl:0];CHECK([Asked.lastObject isEqual:Op(shown?TMQ_RC_PAUSE:TMQ_RC_PLAY,TMQ_FROM_PHONE)]);
 Answer(shown?TMQ_RC_PAUSE:TMQ_RC_PLAY,TMQ_FROM_PHONE,TIOMediaRemoteFailed);
 [player pressControl:2];[player pressControl:-2];CHECK(Asked.count==asked7d+4);
 // The row's state, not the song's: an accepted Play or Pause shows at once while the song has not followed yet (under 3 s), and
 // the next press sends the other one, by what the row shows.
 OwnerTime+=20;BOOL song=player.playing;CHECK(player.shownPlaying==song);[player pressControl:0];
 CHECK([Asked.lastObject isEqual:Op(song?TMQ_RC_PAUSE:TMQ_RC_PLAY,TMQ_FROM_PHONE)]);Answer(song?TMQ_RC_PAUSE:TMQ_RC_PLAY,TMQ_FROM_PHONE,TIOMediaRemoteOK);
 CHECK(player.playing==song&&player.shownPlaying==!song);[player pressControl:0];
 CHECK(Asked.count==asked7d+6&&[Asked.lastObject isEqual:Op(song?TMQ_RC_PLAY:TMQ_RC_PAUSE,TMQ_FROM_PHONE)]);Answer(song?TMQ_RC_PLAY:TMQ_RC_PAUSE,TMQ_FROM_PHONE,TIOMediaRemoteOK);
 printf("link drop with Play out: rolled back, the row shows play, one press plays; lens keys not sent: a 3 s note\n");
 // 8. A song that is not from the glasses (here: none) sends no op 3 from the buttons.
 OwnerTime+=20;Now=nil;[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];Spin(0.05);
 NSUInteger asked=Asked.count;CHECK(!player.glassesSource&&!player.glassesControls&&![player controlEnabled:-1]&&![player controlEnabled:0]&&![player controlEnabled:1]);[player play:YES];[player step:1];Spin(0.02);CHECK(Asked.count==asked);
 printf("TMG25: %lu op 3 from the buttons (Play, Pause, Next, Previous; never Toggle), symbol rolled back on a refusal, %lu announcements\n",(unsigned long)Asked.count,(unsigned long)Announced.count);
 [defaults removePersistentDomainForName:NSProcessInfo.processInfo.processName];[NSFileManager.defaultManager removeItemAtPath:Root error:nil];
 printf("music-glasses-controls: PASS (%u checks)\n",Checks);
}return 0;}
