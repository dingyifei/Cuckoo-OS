// Music from any app (TMG24) on the phone: MusicPlayer.m's glasses source asks lrclib for lyrics with the glasses' title, artist,
// album and duration. A music app can publish the duration after the title; the glasses then send a second set with the same
// text and the real duration. That set must ask for lyrics again with the duration (the first ask, with duration 0, finds
// nothing), and clock updates of the same song must not ask again.
// MusicPlayer.m compiles unchanged against tests/shims/UIKit/UIKit.h. The test lyrics client below
// records each ask and answers on the main queue, so nothing reaches the network.
#import "MusicPlayer.h"
#import "MusicBridge.h"
#import "SpotifyAPI.h"
#import <objc/runtime.h>
#include "music.h"
#include "media_codec.h"   // TMN_TITLE_BYTES and the TMN_TRUNC_* bits
#import "SpotifyLyrics.h"
#import "SpotifyAuth.h"
#import "CoverLookup.h"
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
static BOOL Stopped,Available=YES;   // the feed's stopped flag; glasses with the media caps and the switch on
BOOL TIOMediaSourceAvailable(void){return Available;}
NSDictionary *TIOMediaSwitchStatus(void){return @{@"notUpdating":@(Stopped)};}
static BOOL Supported;   // the media caps latch (glasses with bit 15 on this link)
BOOL TIOMediaSupported(void){return Supported;}
uint32_t TDGlassesCaps(void){return Caps;}   // the music note's input (MusicPlayer.m)
// TMG25 controls (MediaRemote.h): each op 3 the player asks for, as command and origin; RemoteTakes: the link takes it.
static NSMutableArray<NSArray<NSNumber *> *> *Remote;static BOOL RemoteTakes=YES;
BOOL TIOMediaRemoteSend(uint8_t command,uint8_t origin){[Remote addObject:@[@(command),@(origin)]];return RemoteTakes;}
NSNotificationName const TIOMediaRemoteDidAnswerNotification=@"TIOMediaRemoteDidAnswer";
BOOL TIOMediaRemoteAllows(uint8_t command){return YES;}
NSDictionary *TIOMediaRemoteState(void){return @{@"support":@3,@"busy":@NO};}   // TIOMediaRemoteNo: no controls row here
NSDictionary *TIOMediaNowPlaying(void){return Now;}

static BOOL SignedIn;
static NSDictionary *Spotify;
static unsigned Polls,Opens,Reopens,Clocks,StaleAssets,PlayCalls;
static NSArray *OpenLyrics;   // the lyric rows of the last OPEN
static BOOL HoldPoll,BridgeActive=YES;
static double Backoff;static unsigned Choices;
static void(^AnswerPoll)(NSDictionary *,TMSpotifyErrorKind,NSTimeInterval);
static dispatch_block_t LateLyrics;
static double OwnerTime=100;
static NSMutableArray<NSString *> *LookupIDs;
@interface FakeSource:NSObject
@end
@implementation FakeSource
- (BOOL)signedIn{return SignedIn;}
- (NSString *)clientID{return @"fixture";}
- (double)backoffUntil{return Backoff;}
- (void)player:(void(^)(NSDictionary *,TMSpotifyErrorKind,NSTimeInterval))done{Polls++;if(HoldPoll)AnswerPoll=[done copy];else done(Spotify,TMSpotifyOK,0);}
- (void)play:(void(^)(TMSpotifyErrorKind,NSTimeInterval))done{PlayCalls++;done(TMSpotifyOK,0);}
@end
@interface TMPlayer (OwnerTest)
- (void)chooseOwner;
- (NSArray *)idleLyrics;
- (void)resumeFromGlasses;
@end
@interface SourcePlayer:TMPlayer
@end
@implementation SourcePlayer
- (double)ownerTime{return OwnerTime;}
- (void)chooseOwner{Choices++;[super chooseOwner];}
@end
@interface SourceBridge:TMMusicBridge
@end
@implementation SourceBridge
- (BOOL)active{return BridgeActive;}
- (void)openWithCover:(NSData *)cover lyrics:(NSArray *)lyrics{Opens++;OpenLyrics=lyrics;}
- (void)reopen{Reopens++;}   // the same generation again: the lens answer for a RESUME on the ticket it holds
- (void)assetsCover:(NSData *)cover lyrics:(NSArray *)lyrics{if([lyrics.firstObject[@"text"] isEqual:@"late A"])StaleAssets++;}
- (void)changed{Clocks++;}
- (void)pump{}
@end
// No network transport is linked. The sole HTTP request here is a local one-pixel cover fixture.
TMSpotifyHTTP TMSpotifyDefaultHTTP(void){return ^(NSURLRequest *req,TMSpotifyHTTPDone done){
 assert([req.URL.host isEqual:@"cover.invalid"]);
 NSData *png=[[NSData alloc]initWithBase64EncodedString:@"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGMIdTEGAAG+AM2Uq7eAAAAAAElFTkSuQmCC" options:0];
 done(png,[[NSHTTPURLResponse alloc]initWithURL:req.URL statusCode:200 HTTPVersion:nil headerFields:nil],nil);
};}
// lrclib, recorded: each ask's duration; a duration of 0 finds nothing (as TMLRCLIBRows' 2 s window does), any other finds rows.
// An ask with duration 0 is answered 0.3 s later, a real one at once, so the duration-0 answer can arrive after the set with
// the duration (a slow lookup).
static NSMutableArray<NSNumber *> *Asks;
static NSMutableArray<NSURL *> *Searches;
static NSInteger SearchStatus=200;
@interface SourceLyrics:TMSpotifyLyrics
@end
@implementation SourceLyrics
- (void)lyricsForID:(NSString *)trackID title:(NSString *)title artist:(NSString *)artist album:(NSString *)album durationMs:(uint32_t)durationMs done:(void(^)(NSArray *,NSString *,BOOL))done{
 [Asks addObject:@(durationMs)];[LookupIDs addObject:trackID];
 if(!artist.length){[super lyricsForID:trackID title:title artist:artist album:album durationMs:durationMs done:done];return;}
 if([title isEqual:@"App A"]){LateLyrics=^{done(@[@{@"ms":@0,@"text":@"late A"}],@"synced",NO);};return;}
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
// T6 (C38): lens keys on a song from the glasses. Each is acknowledged by the next CLOCK, never runs the Spotify paths (step:,
// play:allowTransfer:), and goes to the glasses as op 3 with origin lens: PREV as Previous, PAUSE as Pause (the lens picked it by
// the page's playing flag; never Toggle), NEXT as Next, PLAY as Play. Glasses that take no op 3 (the link refuses) only get the
// acknowledgement, as before.
static void GlassesControls(TMPlayer *player){
 TMMusicBridge *original=[player valueForKey:@"bridge"];ClockBridge *bridge=[ClockBridge new];
 bridge.command=original.command;bridge.snapshot=original.snapshot;[player setValue:bridge forKey:@"bridge"];
 __block unsigned actions=0;Method step=class_getInstanceMethod(TMPlayer.class,@selector(step:)),play=class_getInstanceMethod(TMPlayer.class,@selector(play:allowTransfer:));
 IMP oldStep=method_setImplementation(step,imp_implementationWithBlock(^(id p,NSInteger delta){actions++;}));
 IMP oldPlay=method_setImplementation(play,imp_implementationWithBlock(^(id p,BOOL v,BOOL transfer){actions++;}));
 __block double now=500;bridge.clock=^{return now;};[bridge openWithCover:nil lyrics:nil];
 uint32_t sid=[[bridge valueForKey:@"sid"] unsignedIntValue],gen=[[bridge valueForKey:@"gen"] unsignedIntValue];
 unsigned acks=0;Remote=[NSMutableArray new];RemoteTakes=YES;
 const unsigned keys[]={TM_PREV,TM_PAUSE,TM_NEXT,TM_PLAY,TM_NEXT};
 for(unsigned i=0;i<5;i++){RemoteTakes=i<4;now+=.15;[bridge consume:Control(keys[i],sid,gen,80+i)];now+=.15;[bridge pump];acks+=bridge.acknowledged==80+i;}
 [bridge consume:Control(TM_NEXT,sid,gen,84)];   // the lens's retry of the same request: dropped by the bridge, nothing asked again
 method_setImplementation(step,oldStep);method_setImplementation(play,oldPlay);
 NSArray *want=@[@[@(TMQ_RC_PREVIOUS),@(TMQ_FROM_LENS)],@[@(TMQ_RC_PAUSE),@(TMQ_FROM_LENS)],@[@(TMQ_RC_NEXT),@(TMQ_FROM_LENS)],@[@(TMQ_RC_PLAY),@(TMQ_FROM_LENS)],@[@(TMQ_RC_NEXT),@(TMQ_FROM_LENS)]];
 printf("T6 glasses controls: CLOCK acks %u/5, Spotify commands %u, op 3 asked %lu (Previous, Pause, Next, Play, Next; all from the lens)\n",acks,actions,(unsigned long)Remote.count);
 assert(acks==5&&!actions&&[Remote isEqual:want]);RemoteTakes=YES;
}
int main(int argc,char **argv){@autoreleasepool{
 Root=[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"music-glasses-%d",getpid()]];
 [NSFileManager.defaultManager createDirectoryAtPath:Root withIntermediateDirectories:YES attributes:nil error:nil];
 [NSUserDefaults.standardUserDefaults removePersistentDomainForName:NSProcessInfo.processInfo.processName];
 Asks=[NSMutableArray new];
 LookupIDs=[NSMutableArray new];FakeSource *fake=[FakeSource new];
 for(Class cls in @[TMSpotifyAuth.class,TMSpotifyAPI.class])method_setImplementation(class_getClassMethod(cls,@selector(shared)),imp_implementationWithBlock(^id(id receiver){return fake;}));
 Searches=[NSMutableArray new];
 SourceLyrics *lyrics=[[SourceLyrics alloc]initWithHTTP:^(NSURLRequest *req,TMSpotifyHTTPDone done){
  [Searches addObject:req.URL];
  NSData *body=[NSJSONSerialization dataWithJSONObject:@[@{@"syncedLyrics":@"[00:01]title only",@"duration":@200}] options:0 error:nil];
  done(body,[[NSHTTPURLResponse alloc]initWithURL:req.URL statusCode:SearchStatus HTTPVersion:nil headerFields:nil],nil);
 }];
 method_setImplementation(class_getClassMethod(TMSpotifyLyrics.class,@selector(shared)),imp_implementationWithBlock(^id(id receiver){return lyrics;}));
 // Album covers (C38, on by default) find no match here, on a local fake: this test is about lyrics and ownership, and
 // nothing may reach the network. The music-glasses-cover group tests the covers.
 __block unsigned coverSearches=0;
 TMCoverLookup *noCovers=[[TMCoverLookup alloc]initWithHTTP:^(NSURLRequest *req,TMSpotifyHTTPDone done){
  assert([req.URL.host isEqual:@"itunes.apple.com"]);coverSearches++;
  dispatch_async(dispatch_get_main_queue(),^{done([@"{\"resultCount\":0,\"results\":[]}" dataUsingEncoding:NSUTF8StringEncoding],[[NSHTTPURLResponse alloc]initWithURL:req.URL statusCode:200 HTTPVersion:nil headerFields:nil],nil);});
 } region:^NSString *{return @"us";} clock:^NSTimeInterval{return OwnerTime;}];
 method_setImplementation(class_getClassMethod(TMCoverLookup.class,@selector(shared)),imp_implementationWithBlock(^id(id receiver){return noCovers;}));
 TMPlayer *player=[SourcePlayer new];assert(!player.glassesSource);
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
 {
  // A stopped feed: the any-app idle card on the lens and the reconnecting status, signed in to Spotify or not. Only glasses
  // that cannot feed the page (no media caps, or the switch off) get the Spotify card.
  Now=nil;Stopped=YES;[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];Spin(.05);
  TMMusicBridge *clock=[player valueForKey:@"bridge"];NSDictionary *idle=clock.snapshot();
  BOOL neutral=!player.song&&[idle[@"title"] isEqual:TIOText(@"music.anyApp.idleTitle")]&&
   [idle[@"artist"] isEqual:TIOText(@"music.anyApp.idleArtist")]&&[player.status isEqual:TIOText(@"music.anyApp.reconnecting")];
  SignedIn=YES;idle=clock.snapshot();
  BOOL signedInNeutral=[idle[@"title"] isEqual:TIOText(@"music.anyApp.idleTitle")]&&[idle[@"artist"] isEqual:TIOText(@"music.anyApp.idleArtist")]&&
   [player.idleLyrics[0][@"text"] isEqual:TIOText(@"music.anyApp.idleArtist")];
  Available=NO;idle=clock.snapshot();
  BOOL spotify=[idle[@"title"] isEqual:TIOText(@"music.glasses.idleTitle")]&&[idle[@"artist"] isEqual:TIOText(@"music.glasses.idleArtist")];
  SignedIn=NO;Available=YES;Stopped=NO;
  printf("idle snapshot: any-app %d, any-app signed in %d, Spotify without the source %d\n",neutral,signedInNeutral,spotify);assert(neutral&&signedInNeutral&&spotify);
 }

 // T1: both sources describe this phone's Spotify song. Keep its cover and cached-id lookup through AMS refinement.
 SourceBridge *bridge=[SourceBridge new];bridge.snapshot=((TMMusicBridge *)[player valueForKey:@"bridge"]).snapshot;
 bridge.command=((TMMusicBridge *)[player valueForKey:@"bridge"]).command;[player setValue:bridge forKey:@"bridge"];
 player.glasses=YES;SignedIn=YES;[Asks removeAllObjects];[LookupIDs removeAllObjects];Opens=0;
 Spotify=@{@"id":@"sp1",@"type":@"track",@"title":@" Local ",@"artist":@"artist",@"album":@"Album",@"duration_ms":@194500,
           @"playing":@YES,@"progress_ms":@0,@"image":[NSURL URLWithString:@"https://cover.invalid/image"]};
 Publish(@"LOCAL",194470,0,YES);Publish(@"LOCAL",195000,100,YES);Spin(.2);
 printf("T1 Spotify: polls %u opens %u lookups %lu cover %d\n",Polls,Opens,(unsigned long)LookupIDs.count,player.cover!=nil);
 assert(!player.glassesSource&&Opens==1&&[LookupIDs isEqual:@[@"sp1"]]&&player.cover);

 // T2: remote Spotify and another playing phone app. A brief pause keeps the glasses, expiry selects Spotify.
 Publish(@"Other app",180000,0,YES);BOOL first=player.glassesSource&&[Asks.lastObject isEqual:@180000];
 Publish(@"Other app",180000,100,NO);OwnerTime+=29;[player refreshNow];BOOL held=player.glassesSource;
 OwnerTime+=1;[player refreshNow];BOOL expired=!player.glassesSource;
 Publish(@"Other app",180000,100,YES);
 printf("T2 remote ownership: glasses %d, held %d, expired %d, resumed %d\n",first,held,expired,player.glassesSource);
 BOOL cacheKey=[LookupIDs.lastObject isEqual:@"glasses:Other app|Artist|180"];
 printf("T2 resumed glasses cache key: %s\n",cacheKey?"present":"missing");assert(first&&held&&expired&&player.glassesSource&&cacheKey);
 // T4: don't open the provisional AMS version of the Spotify song while its forced poll is outstanding.
 Publish(@"App A",180000,0,YES);unsigned was=Opens;HoldPoll=YES;
 Publish(@"Local",194500,0,YES);BOOL waited=Opens==was&&[player.song[@"name"] isEqual:@"App A"];
 HoldPoll=NO;assert(AnswerPoll);AnswerPoll(Spotify,TMSpotifyOK,0);AnswerPoll=nil;
 BOOL oneOpen=!player.glassesSource&&Opens==was+1;LateLyrics();LateLyrics=nil;
 NSMutableDictionary *paused=[Spotify mutableCopy];paused[@"playing"]=@NO;Spotify=paused;Publish(@"App B",214000,0,YES);
 printf("T4 handoff: waited %d, one OPEN %d, late assets %u, glasses %d\n",waited,oneOpen,StaleAssets,player.glassesSource);
 assert(waited&&oneOpen&&!StaleAssets&&player.glassesSource&&[player.song[@"name"] isEqual:@"App B"]);
 // T5: a real duration replaces unknown; refining an already known duration only updates the clock.
 Publish(@"Refined",0,0,YES);Publish(@"Refined",194470,100,YES);Spin(.35);
 BOOL real=Synced(player)&&[Asks.lastObject isEqual:@194470];
 Publish(@"Refined",194500,100,YES);was=Opens;unsigned clock=Clocks;NSUInteger asked=Asks.count;
 Publish(@"Refined",194470,100,YES);
 printf("T5 refinement: real %d, OPEN +%u, lookups +%lu, CLOCK +%u\n",real,Opens-was,(unsigned long)(Asks.count-asked),Clocks-clock);
 assert(real&&Opens==was&&Asks.count==asked&&Clocks==clock+1&&Synced(player));
 // T3: neutral lens idle, then a paused glasses track; another paused source must not reopen it.
 Spotify=nil;Now=nil;[player refreshNow];NSDictionary *idle=bridge.snapshot();
 BOOL neutral=!player.song&&[idle[@"artist"] isEqual:TIOText(@"music.anyApp.idleArtist")]&&
  [idle[@"title"] isEqual:TIOText(@"music.anyApp.idleTitle")]&&[player.lyrics[0][@"text"] isEqual:idle[@"artist"]];
 Publish(@"Paused phone",195000,0,NO);BOOL pausedGlasses=player.glassesSource&&!player.playing;was=Opens;
 Spotify=paused;[player refreshNow];
 printf("T3 idle neutral %d, glasses paused %d, both paused OPEN +%u\n",neutral,pausedGlasses,Opens-was);
 assert(neutral&&pausedGlasses&&player.glassesSource&&Opens==was);
 // T6: missing or empty title gives the song back. Empty artist still looks up a real title.
 Now=nil;[player refreshNow];BOOL back=!player.glassesSource&&[player.song[@"id"] isEqual:@"sp1"];
 Spotify=nil;Publish(@"",1500,0,YES);BOOL noTitle=!player.song;
 SearchStatus=429;Now=@{@"title":@"Title only",@"artist":@"",@"album":@"",@"playing":@YES,@"progress_ms":@0,@"duration_ms":@0,@"rate":@1};
 [NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];
 NSUInteger firstSearches=Searches.count;SearchStatus=200;
 OwnerTime+=19;[player refreshNow];Spin(.2);BOOL waitedToRetry=Searches.count==firstSearches;
 OwnerTime+=1;Spin(.3);
 NSArray *items=[NSURLComponents componentsWithURL:Searches.lastObject?:[NSURL URLWithString:@"about:blank"] resolvingAgainstBaseURL:NO].queryItems;
 BOOL searched=firstSearches==1&&waitedToRetry&&Searches.count==2&&[Searches.lastObject.path isEqual:@"/api/search"]&&items.count==1&&
  [[items[0] name] isEqual:@"track_name"]&&[[items[0] value] isEqual:@"Title only"]&&[player.lyrics.firstObject[@"text"] isEqual:@"title only"];
 printf("T6 fallback %d, no title %d, title-only search %d, searches after 429: %lu\n",back,noTitle,searched,(unsigned long)Searches.count);assert(back&&noTitle&&searched);

 // R1: a position-only feed update after the hidden bridge stopped polling must wait for Spotify.
 Spotify=@{@"id":@"local",@"type":@"track",@"title":@"Local",@"artist":@"Artist",@"playing":@YES,
           @"progress_ms":@0,@"duration_ms":@194500,@"image":[NSURL URLWithString:@"https://cover.invalid/image"]};
 Publish(@"Local",194500,0,YES);BridgeActive=NO;OwnerTime+=11;HoldPoll=YES;
 was=Opens;asked=LookupIDs.count;unsigned polls=Polls;
 Publish(@"Local",194500,12000,YES);
 BOOL waiting=Polls==polls+1&&AnswerPoll&&!player.glassesSource&&Opens==was&&LookupIDs.count==asked;
 HoldPoll=NO;if(AnswerPoll){AnswerPoll(Spotify,TMSpotifyOK,0);AnswerPoll=nil;}
 BOOL r1=waiting&&!player.glassesSource&&[player.song[@"id"] isEqual:@"local"]&&Opens==was&&LookupIDs.count==asked;
 printf("R1 stale mirror waits, Spotify retains song without OPEN or lookup: %d\n",r1);assert(r1);

 // R2: neither a timed-out poll nor refresh during backoff confirms that the track ended.
 Now=nil;[player refreshNow];Spin(.2);NSNumber *ticket=[player valueForKey:@"ticket"];UIImage *cover=player.cover;NSArray *rows=player.lyrics;was=Opens;
 BOOL (^kept)(void)=^BOOL{return cover&&rows.count&&[player.song[@"id"] isEqual:@"local"]&&
  [[player valueForKey:@"ticket"] isEqual:ticket]&&player.cover==cover&&player.lyrics==rows&&Opens==was;};
 HoldPoll=YES;[player refreshNow];OwnerTime+=15;HoldPoll=NO;AnswerPoll(nil,TMSpotifyNetwork,0);AnswerPoll=nil;
 BOOL failedPollKept=kept();Backoff=NSProcessInfo.processInfo.systemUptime+60;[player refreshNow];BOOL backoffKept=kept();Backoff=0;
 printf("R2 failed poll kept song %d, backoff kept song %d\n",failedPollKept,backoffKept);assert(failedPollKept&&backoffKept);

 // R3: 20 timer ticks with an empty-title record. The bridge is inactive, so no normal Spotify polls are due.
 Now=@{@"title":@"  ",@"artist":@"Artist",@"album":@"Album",@"duration_ms":@9000,@"playing":@YES};
 [NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];
 unsigned beforeChoices=Choices;NSTimer *tick=[player valueForKey:@"timer"];
 for(unsigned i=0;i<20;i++){OwnerTime+=.15;[tick fire];}
 printf("R3 empty-title pickup choices in 3 s: %u\n",Choices-beforeChoices);assert(Choices-beforeChoices<=1);

 // R4: first AMS set has no duration; refinement must not open a second copy of this local Spotify song.
 Publish(@"Other app",190000,0,YES);was=Opens;asked=LookupIDs.count;
 Publish(@"LOCAL",0,100,YES);BOOL immediate=!player.glassesSource;Publish(@"LOCAL",194470,200,YES);
 BOOL r4=immediate&&!player.glassesSource&&Opens==was+1&&LookupIDs.count==asked+1&&[LookupIDs.lastObject isEqual:@"local"];
 printf("R4 zero-duration mirror: Spotify %d, opens %u, lookups %lu\n",immediate,Opens-was,(unsigned long)(LookupIDs.count-asked));assert(r4);

 // R5: a signed-out song already known to the feed returns without a notification after a bench session.
 BridgeActive=YES;SignedIn=NO;Publish(@"Paused phone",180000,200,NO);
 [player benchShowTitle:@"Demo" artist:@"Bench" playing:YES positionMs:0 durationMs:1000 lyrics:@[]];[player benchStop];[tick fire];
 BOOL r5=player.glassesSource&&[player.song[@"name"] isEqual:@"Paused phone"];
 printf("R5 song recovered on first tick after demo: %d\n",r5);assert(r5);
 // S1: Spotify is unavailable; its failed poll or backoff must not freeze the current glasses feed.
 SignedIn=YES;BridgeActive=NO;Publish(@"First phone song",180000,0,YES);assert(player.glassesSource);
 HoldPoll=YES;polls=Polls;Publish(@"Second phone song",181000,0,YES);assert(AnswerPoll);
 OwnerTime+=15;AnswerPoll(nil,TMSpotifyNetwork,0);AnswerPoll=nil;HoldPoll=NO;
 BOOL afterFailure=player.glassesSource&&[player.song[@"name"] isEqual:@"Second phone song"]&&Polls==polls+1;
 Backoff=NSProcessInfo.processInfo.systemUptime+60;Publish(@"Third phone song",182000,0,YES);
 BOOL duringBackoff=player.glassesSource&&[player.song[@"name"] isEqual:@"Third phone song"]&&Polls==polls+1;
 printf("S1 new glasses title: failed poll %d, backoff %d\n",afterFailure,duringBackoff);assert(afterFailure&&duringBackoff);
 Backoff=0;

 // S2: losing the feed retires the previous ticket and its assets, without reviving cached Spotify playback.
 BOOL cleared[2];
 for(unsigned k=0;k<2;k++){
  Publish(@"App A",k?179000:175000,0,YES);assert(player.glassesSource&&LateLyrics);
  NSUInteger before=[[player valueForKey:@"ticket"] unsignedIntegerValue];polls=Polls;
  if(k)Backoff=NSProcessInfo.processInfo.systemUptime+60;else HoldPoll=YES;
  OwnerTime+=15;Now=nil;[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];
  if(!k){assert(AnswerPoll);AnswerPoll(nil,TMSpotifyNetwork,0);AnswerPoll=nil;HoldPoll=NO;}
  LateLyrics();LateLyrics=nil;
  cleared[k]=!player.song&&!player.glassesSource&&!player.cover&&[[player valueForKey:@"ticket"] unsignedIntegerValue]==before+1&&
   ![player valueForKey:@"trackID"]&&[player.lyrics.firstObject[@"text"] isEqual:TIOText(@"music.anyApp.idleArtist")]&&Polls==polls+(k?0:1);
  Backoff=0;
 }
 printf("S2 removed glasses song cleared: failed poll %d, backoff %d\n",cleared[0],cleared[1]);assert(cleared[0]&&cleared[1]);

 // D1 (C37 on the device): Spotify signed in, another app (Apple Music) plays through the feed. Its song owns the page whether
 // Spotify answers with no playback, fails or is in backoff; once it goes, the lens gets the any-app idle card, never the
 // Spotify one ("Open Spotify on your phone").
 SignedIn=YES;Spotify=nil;HoldPoll=NO;Backoff=0;
 NSDictionary *(^card)(void)=^NSDictionary *{return ((TMMusicBridge *)[player valueForKey:@"bridge"]).snapshot();};
 BOOL (^shows)(NSString *)=^BOOL(NSString *title){return player.glassesSource&&[player.song[@"name"] isEqual:title]&&[card()[@"title"] isEqual:title];};
 BOOL (^anyAppIdle)(void)=^BOOL{NSDictionary *c=card();NSString *spotifyText=TIOText(@"music.glasses.idleArtist");
  return !player.song&&[c[@"artist"] isEqual:TIOText(@"music.anyApp.idleArtist")]&&[player.lyrics.firstObject[@"text"] isEqual:c[@"artist"]]&&
   ![c[@"artist"] isEqual:spotifyText]&&![c[@"title"] isEqual:TIOText(@"music.glasses.idleTitle")];};
 void (^clear)(void)=^{Now=nil;[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];Spin(.05);};
 clear();BOOL idleBefore=anyAppIdle();
 Publish(@"Apple song",200000,0,YES);BOOL noPlayback=shows(@"Apple song");
 clear();BOOL idleAfter=anyAppIdle();
 HoldPoll=YES;Publish(@"Offline song",201000,0,YES);assert(AnswerPoll);
 AnswerPoll(nil,TMSpotifyNetwork,0);AnswerPoll=nil;HoldPoll=NO;BOOL failedPoll=shows(@"Offline song");
 clear();Backoff=NSProcessInfo.processInfo.systemUptime+60;Publish(@"Backoff song",202000,0,YES);BOOL backoff=shows(@"Backoff song");Backoff=0;
 printf("D1 signed in, another app: idle any-app %d/%d, song with no Spotify playback %d, failed poll %d, backoff %d\n",
  idleBefore,idleAfter,noPlayback,failedPoll,backoff);
 assert(idleBefore&&idleAfter&&noPlayback&&failedPoll&&backoff);

 // F1: Spotify is paused on this phone, another app owns the page, and the glasses mark the feed stopped (a Service Changed
 // pause). The paused Spotify song does not take the page, now or on the next poll; the any-app idle card shows. The feed
 // resuming gives the page back to the other app, and a playing Spotify still wins over a stopped feed.
 NSURL *coverURL=[NSURL URLWithString:@"https://cover.invalid/image"];
 Spotify=@{@"id":@"sp-paused",@"type":@"track",@"title":@"Spotify paused",@"artist":@"Someone",@"album":@"Album",@"duration_ms":@200000,
           @"playing":@NO,@"progress_ms":@0,@"image":coverURL};
 Publish(@"Apple song",200000,0,YES);assert(shows(@"Apple song"));
 polls=Polls;Stopped=YES;clear();
 BOOL stoppedIdle=Polls==polls+1&&!player.song&&!player.glassesSource&&anyAppIdle()&&![LookupIDs containsObject:@"sp-paused"];
 OwnerTime+=1;[player refreshNow];BOOL nextPoll=Polls==polls+2&&!player.song&&anyAppIdle();
 Stopped=NO;Publish(@"Apple song",200000,5000,YES);BOOL resumedFeed=shows(@"Apple song");
 Spotify=@{@"id":@"sp-playing",@"type":@"track",@"title":@"Spotify playing",@"artist":@"Someone",@"album":@"Album",@"duration_ms":@200000,
           @"playing":@YES,@"progress_ms":@0,@"image":coverURL};
 Stopped=YES;clear();BOOL spotifyWins=!player.glassesSource&&[player.song[@"id"] isEqual:@"sp-playing"];Stopped=NO;
 printf("F1 stopped feed, paused Spotify: idle card %d, after the next poll %d, feed resumes %d, playing Spotify wins %d\n",
  stoppedIdle,nextPoll,resumedFeed,spotifyWins);
 assert(stoppedIdle&&nextPoll&&resumedFeed&&spotifyWins);

 // F2: the phone's status line says reconnecting during a stopped feed when signed in too; the any-app hint
 // ("Play something on your iPhone") stays a signed-out status, so a signed-in empty page keeps Spotify's own status.
 Spotify=nil;Stopped=YES;[player refreshNow];Spin(.05);
 BOOL signedInStopped=!player.song&&[player.status isEqual:TIOText(@"music.anyApp.reconnecting")];
 // P1-3: a more specific Spotify status (here rate limited) stays visible during the stop.
 Backoff=NSProcessInfo.processInfo.systemUptime+60;[player refreshNow];BOOL spotifyError=[player.status isEqual:TIOText(@"music.status.rate")];Backoff=0;
 Stopped=NO;[player refreshNow];Spin(.05);BOOL signedInEmpty=!player.song&&[player.status isEqual:TIOText(@"music.nothing")];
 SignedIn=NO;BOOL signedOutEmpty=[player.status isEqual:TIOText(@"music.anyApp.idleArtist")];SignedIn=YES;
 printf("F2 status: signed in and stopped reconnecting %d, Spotify error kept %d, signed in and empty %d, signed out and empty %d\n",signedInStopped,spotifyError,signedInEmpty,signedOutEmpty);
 assert(signedInStopped&&spotifyError&&signedInEmpty&&signedOutEmpty);

 // F3: the lens opens the empty page before the glasses' media caps latch, so the card names Spotify. When the latch arrives,
 // one new-generation OPEN carries the any-app card: title, artist and lyric line. The same source again sends nothing; losing
 // it again sends the Spotify card once more.
 BridgeActive=YES;Available=NO;unsigned opens=Opens;[player resumeFromGlasses];Spin(.05);
 BOOL preLatch=Opens==opens+1&&[OpenLyrics.firstObject[@"text"] isEqual:TIOText(@"music.glasses.idleArtist")]&&[card()[@"title"] isEqual:TIOText(@"music.glasses.idleTitle")];
 Supported=Available=YES;[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];Spin(.05);
 BOOL latched=Opens==opens+2&&[OpenLyrics.firstObject[@"text"] isEqual:TIOText(@"music.anyApp.idleArtist")]&&anyAppIdle();
 [NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];Spin(.05);OwnerTime+=1;[player refreshNow];Spin(.05);
 BOOL quiet=Opens==opens+2;
 Available=NO;[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];Spin(.05);   // the switch goes off
 BOOL lost=Opens==opens+3&&[OpenLyrics.firstObject[@"text"] isEqual:TIOText(@"music.glasses.idleArtist")];Available=YES;
 printf("F3 idle card: before the latch Spotify %d, after it one any-app OPEN %d, unchanged source quiet %d, switch off %d\n",preLatch,latched,quiet,lost);
 assert(preLatch&&latched&&quiet&&lost);
 [NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];Spin(.05);BridgeActive=NO;Supported=NO;

 // A2-3: Spotify plays a song whose title is longer than the glasses' 96-byte title record; the feed has its first 96 bytes.
 // Marked truncated, that start is Spotify's own song (cover, controls); unmarked, only a whole title matches. The same for
 // a CJK title cut on a character boundary (32 characters of 3 bytes).
 void (^feed)(NSString *,unsigned)=^(NSString *title,unsigned cut){
  Now=@{@"title":title,@"artist":@"Artist",@"album":@"Album",@"playing":@YES,@"progress_ms":@0,@"duration_ms":@300000,@"rate":@1,@"truncated":@(cut)};
  [NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];Spin(.05);};
 NSString *longTitle=@"Symphony No. 9 in D minor, Op. 125 \"Choral\": IV. Presto - Allegro assai - Allegro assai vivace (Recitative) - Live";
 NSString *head=[[NSString alloc]initWithData:[[longTitle dataUsingEncoding:NSUTF8StringEncoding] subdataWithRange:NSMakeRange(0,TMN_TITLE_BYTES)] encoding:NSUTF8StringEncoding];
 assert([longTitle lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>TMN_TITLE_BYTES&&head.length);
 Spotify=@{@"id":@"sp-long",@"type":@"track",@"title":longTitle,@"artist":@"artist",@"album":@"Album",@"duration_ms":@300500,
           @"playing":@YES,@"progress_ms":@0,@"image":coverURL};
 feed(head,0);BOOL uncut=player.glassesSource;
 feed(head,TMN_TRUNC_TITLE);BOOL cutTitle=!player.glassesSource&&[player.song[@"id"] isEqual:@"sp-long"];
 NSString *cjk=@"夜空中最亮的星能否听清那仰望的人心底的孤独和叹息夜空中最亮的星能否记起曾与我同行消失在风里的身影现场版";
 NSString *cjkHead=[cjk substringToIndex:32];
 assert([cjkHead lengthOfBytesUsingEncoding:NSUTF8StringEncoding]==TMN_TITLE_BYTES&&[cjk lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>TMN_TITLE_BYTES);
 Spotify=@{@"id":@"sp-cjk",@"type":@"track",@"title":cjk,@"artist":@"Artist",@"album":@"Album",@"duration_ms":@300000,
           @"playing":@YES,@"progress_ms":@0,@"image":coverURL};
 feed(cjkHead,TMN_TRUNC_TITLE);BOOL cutCJK=!player.glassesSource&&[player.song[@"id"] isEqual:@"sp-cjk"];
 feed([cjk substringToIndex:20],TMN_TRUNC_ARTIST);BOOL titleWhole=player.glassesSource;   // only the artist was cut: the title must match whole
 printf("A2-3 cut titles: uncut prefix is another app %d, cut 96-byte title is Spotify %d, cut CJK title is Spotify %d, uncut CJK prefix is another app %d\n",
  uncut,cutTitle,cutCJK,titleWhole);
 assert(uncut&&cutTitle&&cutCJK&&titleWhole);
 Now=nil;Spotify=nil;[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];Spin(.05);

 // L3-2: a lens RESUME while signed in is answered from the poll already out, although the feed changes twice during it;
 // the follow-up poll for those changes runs after the answer and opens nothing more.
 typedef void(^PollAnswer)(NSDictionary *,TMSpotifyErrorKind,NSTimeInterval);
 BridgeActive=YES;HoldPoll=YES;polls=Polls;unsigned answers=Opens+Reopens;
 [player resumeFromGlasses];assert(AnswerPoll&&Polls==polls+1);
 Publish(@"Changed during poll",210000,0,YES);Publish(@"Changed again",211000,0,YES);
 PollAnswer heldFirst=AnswerPoll;AnswerPoll=nil;heldFirst(nil,TMSpotifyOK,0);
 BOOL answered=Opens+Reopens==answers+1&&[player.song[@"name"] isEqual:@"Changed again"]&&Polls==polls+2&&AnswerPoll;
 HoldPoll=NO;PollAnswer heldSecond=AnswerPoll;AnswerPoll=nil;if(heldSecond)heldSecond(nil,TMSpotifyOK,0);
 BOOL once=Opens+Reopens==answers+1&&player.glassesSource;
 printf("L3-2 RESUME during a feed change: one answer from the first poll %d, nothing more after the follow-up %d\n",answered,once);
 assert(answered&&once);
 Now=nil;[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];Spin(.05);BridgeActive=NO;

 // T4-1: Spotify plays on this phone and the feed mirrors the same song, so Spotify owns the page. A failed poll and a
 // refresh during a 429 backoff keep Spotify's song: no glasses copy, no OPEN, no lookup (R2 with a feed song present).
 Spotify=@{@"id":@"mirror",@"type":@"track",@"title":@"Mirror",@"artist":@"Artist",@"album":@"Album",@"duration_ms":@200000,
           @"playing":@YES,@"progress_ms":@0,@"image":coverURL};
 Publish(@"Mirror",200000,0,YES);assert(!player.glassesSource&&[player.song[@"id"] isEqual:@"mirror"]);
 unsigned mirrorOpens=Opens;NSUInteger mirrorLookups=LookupIDs.count;
 BOOL (^spotifyKept)(void)=^BOOL{return !player.glassesSource&&[player.song[@"id"] isEqual:@"mirror"]&&Opens==mirrorOpens&&LookupIDs.count==mirrorLookups;};
 HoldPoll=YES;OwnerTime+=1;[player refreshNow];assert(AnswerPoll);
 PollAnswer heldMirror=AnswerPoll;AnswerPoll=nil;HoldPoll=NO;heldMirror(nil,TMSpotifyNetwork,0);BOOL mirrorFailed=spotifyKept();
 Backoff=NSProcessInfo.processInfo.systemUptime+60;[player refreshNow];BOOL mirrorBackoff=spotifyKept();Backoff=0;
 printf("T4-1 Spotify page with the same song in the feed: failed poll kept %d, backoff kept %d\n",mirrorFailed,mirrorBackoff);
 assert(mirrorFailed&&mirrorBackoff);

 // T4-2: a lens RESUME while signed in gets exactly one answer (an OPEN, or the same generation again) for every owner:
 // another app's song with Spotify answering no playback, failing, or in backoff; an empty page; Spotify's song.
 BridgeActive=YES;
 unsigned (^resume)(unsigned)=^unsigned(unsigned how){   // 0 answered, 1 failed poll, 2 backoff
  unsigned before=Opens+Reopens;
  if(how==2)Backoff=NSProcessInfo.processInfo.systemUptime+60;
  HoldPoll=how==1;[player resumeFromGlasses];
  if(how==1){assert(AnswerPoll);PollAnswer held=AnswerPoll;AnswerPoll=nil;HoldPoll=NO;held(nil,TMSpotifyNetwork,0);}
  Backoff=0;Spin(.05);return Opens+Reopens-before;};
 Spotify=nil;Publish(@"Phone app song",190000,0,YES);assert(player.glassesSource);
 unsigned glassesAnswers[3];for(unsigned how=0;how<3;how++){glassesAnswers[how]=resume(how);assert(player.glassesSource);}
 Now=nil;[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];Spin(.05);assert(!player.song);
 unsigned emptyAnswers[2]={resume(0),resume(1)};
 Spotify=@{@"id":@"mirror",@"type":@"track",@"title":@"Mirror",@"artist":@"Artist",@"album":@"Album",@"duration_ms":@200000,
           @"playing":@YES,@"progress_ms":@0,@"image":coverURL};
 OwnerTime+=1;[player refreshNow];Spin(.05);assert([player.song[@"id"] isEqual:@"mirror"]);
 unsigned spotifyAnswers[2]={resume(0),resume(1)};
 printf("T4-2 signed-in RESUME answers: another app's song %u/%u/%u (no playback, failed poll, backoff), empty page %u/%u, Spotify %u/%u (answered, failed poll)\n",
  glassesAnswers[0],glassesAnswers[1],glassesAnswers[2],emptyAnswers[0],emptyAnswers[1],spotifyAnswers[0],spotifyAnswers[1]);
 assert(glassesAnswers[0]==1&&glassesAnswers[1]==1&&glassesAnswers[2]==1&&emptyAnswers[0]==1&&emptyAnswers[1]==1&&spotifyAnswers[0]==1&&spotifyAnswers[1]==1);
 BridgeActive=NO;Spotify=nil;
 void (^notify)(void)=^{[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];Spin(.05);};

 // P2-1: the any-app idle card is on the lens and the link drops: the latch goes and the glasses close the page themselves.
 // No OPEN is queued while it is down, by the feed's clear or by a poll. After the reconnect and the latch, the lens's
 // RESUME sends the any-app card once. With "Show on glasses" off, a change of source sends nothing either.
 BridgeActive=YES;Supported=Available=YES;OwnerTime+=1;[player refreshNow];Spin(.05);
 unsigned cardAnswers=Opens+Reopens;BOOL cardUp=!player.song&&[OpenLyrics.firstObject[@"text"] isEqual:TIOText(@"music.anyApp.idleArtist")];
 Supported=Available=NO;notify();OwnerTime+=1;[player refreshNow];Spin(.05);BOOL quietDown=Opens+Reopens==cardAnswers;
 Supported=Available=YES;notify();BOOL quietUp=Opens+Reopens==cardAnswers;
 [player resumeFromGlasses];Spin(.05);BOOL cardOnce=Opens+Reopens==cardAnswers+1&&[card()[@"title"] isEqual:TIOText(@"music.anyApp.idleTitle")];
 player.glasses=NO;Available=NO;notify();BOOL hiddenQuiet=Opens+Reopens==cardAnswers+1;Available=YES;notify();player.glasses=YES;Spin(.05);
 printf("P2-1 link drop with the idle card: card up %d, nothing while down %d, nothing at the latch %d, RESUME sends it once %d, glasses off quiet %d\n",
  cardUp,quietDown,quietUp,cardOnce,hiddenQuiet);
 assert(cardUp&&quietDown&&quietUp&&cardOnce&&hiddenQuiet);

 // P2-2: the Spotify card went out before the latch. The latch arrives while a poll is out and that poll fails: the
 // any-app card is sent on the failed answer.
 Supported=Available=NO;notify();[player resumeFromGlasses];Spin(.05);
 BOOL spotifyCardUp=[OpenLyrics.firstObject[@"text"] isEqual:TIOText(@"music.glasses.idleArtist")];unsigned cardOpens=Opens;
 HoldPoll=YES;OwnerTime+=1;[player refreshNow];assert(AnswerPoll);
 Supported=Available=YES;notify();BOOL leftToPoll=Opens==cardOpens;
 PollAnswer heldLatch=AnswerPoll;AnswerPoll=nil;HoldPoll=NO;heldLatch(nil,TMSpotifyNetwork,0);
 BOOL sentOnFailure=Opens==cardOpens+1&&[OpenLyrics.firstObject[@"text"] isEqual:TIOText(@"music.anyApp.idleArtist")];
 printf("P2-2 latch during a failed poll: Spotify card first %d, left to the poll %d, any-app card on the failed answer %d\n",spotifyCardUp,leftToPoll,sentOnFailure);
 assert(spotifyCardUp&&leftToPoll&&sentOnFailure);

 // P2-4: the glasses cut a title inside a composed character sequence (between a letter and its combining accent): the cut
 // start still matches Spotify's title. P1-4: an artist list longer than the 80-byte artist record, cut on a character
 // boundary, matches Spotify's whole list.
 Spotify=@{@"id":@"sp-accent",@"type":@"track",@"title":@"Cafe\u0301 de Flore",@"artist":@"Artist",@"album":@"Album",@"duration_ms":@300000,
           @"playing":@YES,@"progress_ms":@0,@"image":coverURL};
 feed(@"Cafe",TMN_TRUNC_TITLE);BOOL accentCut=!player.glassesSource&&[player.song[@"id"] isEqual:@"sp-accent"];
 NSString *artists=@"Wiener Philharmoniker, Herbert von Karajan, Anne-Sophie Mutter, Mstislav Rostropovich, Mark Zeltser";
 NSData *artistBytes=[artists dataUsingEncoding:NSUTF8StringEncoding];assert(artistBytes.length>TMN_ARTIST_BYTES);
 NSString *artistHead=[[NSString alloc]initWithData:[artistBytes subdataWithRange:NSMakeRange(0,TMN_ARTIST_BYTES)] encoding:NSUTF8StringEncoding];assert(artistHead.length);
 Spotify=@{@"id":@"sp-artists",@"type":@"track",@"title":@"Triple Concerto",@"artist":artists,@"album":@"Album",@"duration_ms":@300000,
           @"playing":@YES,@"progress_ms":@0,@"image":coverURL};
 Now=@{@"title":@"Triple Concerto",@"artist":artistHead,@"album":@"Album",@"playing":@YES,@"progress_ms":@0,@"duration_ms":@300000,@"rate":@1,
       @"truncated":@(TMN_TRUNC_ARTIST)};notify();
 BOOL artistCut=!player.glassesSource&&[player.song[@"id"] isEqual:@"sp-artists"];
 printf("P2-4 title cut inside a combining sequence is Spotify %d; P1-4 artist list cut to 80 bytes is Spotify %d\n",accentCut,artistCut);
 assert(accentCut&&artistCut);

 // P1-1 (last: it starts the phone's 1.5 s follow-up): signed in, the last poll holds a paused Spotify song, the feed stops
 // and the lens shows the idle card that leaves (F1). A lens PLAY resumes Spotify, with no transfer, instead of reopening
 // the card; Spotify playing then takes the page.
 Spotify=@{@"id":@"sp-paused",@"type":@"track",@"title":@"Spotify paused",@"artist":@"Someone",@"album":@"Album",@"duration_ms":@200000,
           @"playing":@NO,@"progress_ms":@0,@"image":coverURL};
 Publish(@"Apple song",200000,0,YES);assert(shows(@"Apple song"));
 Stopped=YES;clear();assert(!player.song&&anyAppIdle());
 unsigned lensAnswers=Opens+Reopens,plays=PlayCalls;
 ((TMMusicBridge *)[player valueForKey:@"bridge"]).command(@{@"event":@(TM_PLAY),@"request":@201});
 BOOL playedSpotify=PlayCalls==plays+1&&Opens+Reopens==lensAnswers;
 Spotify=@{@"id":@"sp-paused",@"type":@"track",@"title":@"Spotify paused",@"artist":@"Someone",@"album":@"Album",@"duration_ms":@200000,
           @"playing":@YES,@"progress_ms":@0,@"image":coverURL};
 OwnerTime+=1;[player refreshNow];Spin(.05);BOOL spotifyPage=!player.glassesSource&&[player.song[@"id"] isEqual:@"sp-paused"]&&player.playing;
 printf("P1-1 lens PLAY on the stopped feed's idle card: Spotify play called and no card reopened %d, Spotify takes the page %d\n",playedSpotify,spotifyPage);
 assert(playedSpotify&&spotifyPage);Stopped=NO;BridgeActive=NO;
 printf("album-cover searches answered with no match: %u\n",coverSearches);assert(coverSearches>0);
 [NSUserDefaults.standardUserDefaults removePersistentDomainForName:NSProcessInfo.processInfo.processName];
 [NSFileManager.defaultManager removeItemAtPath:Root error:nil];
 puts("PASS music from any app: a duration that arrives later asks lrclib again with it; a late answer for the earlier set is dropped; clock updates of the same song ask nothing");
}return 0;}
