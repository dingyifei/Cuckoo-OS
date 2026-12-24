// Music from any app (TMG24) on the phone: MusicPlayer.m's glasses source asks lrclib for lyrics with the glasses' title, artist,
// album and duration. A music app can publish the duration after the title; the glasses then send a second set with the same
// text and the real duration. That set must ask for lyrics again with the duration (the first ask, with duration 0, finds
// nothing), and clock updates of the same song must not ask again.
// The glasses' feed is the player's only song source: the page shows the feed's song or the
// any-app idle card, never anything else. The rest of this group checks that: the idle card and status lines, a stopped feed,
// a lost feed, which songs open the page by themselves (A1 to A9), RESUME answered once, lens keys (op 3, never anything else), a link drop with the card up.
// MusicPlayer.m compiles unchanged against tests/shims/UIKit/UIKit.h. The test lyrics client below
// records each ask and answers on the main queue, so nothing reaches the network.
#import "MusicPlayer.h"
#import "MusicBridge.h"
#import <objc/runtime.h>
#import <Security/Security.h>
#include "music.h"
#include "media_codec.h"   // the TMQ_RC_* commands and TMQ_FROM_LENS
#import "MusicLyrics.h"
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
id TIOProtocolPlugin(TIOFeature feature){return nil;}
NSString *TIOProtocolDevice(void){return @"peer";}
void TDPDiagConfigure(NSURL *url){(void)url;}

// The glasses' now playing, as MediaRuntime.m's TIOMediaNowPlaying() gives it.
static uint32_t Caps;
NSNotificationName const TIOMediaDidChangeNotification=@"TIOMediaDidChange";
static NSDictionary *Now;
static BOOL Stopped,NoSong,Available=YES;   // the feed's stopped flag; the glasses said that nothing plays; glasses with the media caps and the switch on
void TIOMediaAskForSong(void){}
BOOL TIOMediaSourceAvailable(void){return Available;}
NSDictionary *TIOMediaSwitchStatus(void){return @{@"notUpdating":@(Stopped),@"noSong":@(NoSong)};}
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

static unsigned Opens,Reopens,Clocks,Looks,StaleAssets;
static BOOL Awake=YES;   // the page on the glasses is lit (BridgeActive: it is up)
static NSArray *OpenLyrics;   // the lyric rows of the last OPEN
static BOOL BridgeActive=YES;
static unsigned Choices;
static dispatch_block_t LateLyrics;
static double OwnerTime=100;
static NSMutableArray<NSString *> *LookupIDs;
@interface TMPlayer (OwnerTest)
- (void)chooseOwner;
- (NSArray *)idleLyrics;
- (NSDictionary *)livePage;   // what an OPEN says now; a clock packet says it only once the page has it (the bridge's snapshot)
- (void)syncLyricsPreference;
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
- (void)openWithCover:(NSData *)cover lyrics:(NSArray *)lyrics{Opens++;OpenLyrics=lyrics;BridgeActive=YES;}   // the bridge is active from the asking on
- (void)reopen{Reopens++;BridgeActive=YES;}   // the same generation again: the lens answer for a RESUME on the ticket it holds
- (void)assetsCover:(NSData *)cover lyrics:(NSArray *)lyrics{if([lyrics.firstObject[@"text"] isEqual:@"late A"])StaleAssets++;}
- (void)changed{Clocks++;}
- (void)whenAwake:(void(^)(void))then{Looks++;if(BridgeActive&&Awake)then();}
- (void)pump{}
@end
// No network transport is linked, and the app's own transport fails the test if anything asks it.
TMHTTP TMDefaultHTTP(void){return ^(NSURLRequest *req,TMHTTPDone done){fprintf(stderr,"FAIL: the app's transport was asked for %s\n",req.URL.host.UTF8String);abort();};}
// lrclib, recorded: each ask's duration; a duration of 0 finds nothing (as TMLRCLIBRows' 2 s window does), any other finds rows.
// An ask with duration 0 is answered 0.3 s later, a real one at once, so the duration-0 answer can arrive after the set with
// the duration (a slow lookup).
static NSMutableArray<NSNumber *> *Asks;
static NSMutableArray<NSURL *> *Searches;
static NSInteger SearchStatus=200;
@interface SourceLyrics:TMLyrics
@end
@implementation SourceLyrics
- (void)lyricsForID:(NSString *)trackID title:(NSString *)title artist:(NSString *)artist album:(NSString *)album durationMs:(uint32_t)durationMs done:(void(^)(NSArray *,NSString *,BOOL))done{
 [Asks addObject:@(durationMs)];[LookupIDs addObject:trackID];
 if(!artist.length){[super lyricsForID:trackID title:title artist:artist album:album durationMs:durationMs done:done];return;}
 if([title hasPrefix:@"Lyrics: "]){NSString *kind=[title substringFromIndex:8];done(@[],kind,[kind isEqual:@"error"]);return;}   // a song without lines, or a lookup that fails
 if([title isEqual:@"App A"]){LateLyrics=^{done(@[@{@"ms":@0,@"text":@"late A"}],@"synced",NO);};return;}
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((durationMs?0:0.3)*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  if(durationMs)done(@[@{@"ms":@0,@"text":@"line one"},@{@"ms":@5000,@"text":@"line two"}],@"synced",NO);else done(@[],@"none",NO);
 });
}
@end

// SecItemDelete, interposed for this binary (MusicPlayer.m's own calls resolve here first): the queries the player sends, and
// the host's real keychain is never touched.
static NSMutableArray<NSDictionary *> *Deleted;static OSStatus DeleteAnswer=errSecItemNotFound;   // what the keychain answers
OSStatus SecItemDelete(CFDictionaryRef query){[Deleted addObject:[(__bridge NSDictionary *)query copy]];return DeleteAnswer;}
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
// T6: lens keys on a song from the glasses. Each is acknowledged by the next CLOCK, never runs the phone row's paths (play:,
// step:), and goes to the glasses as op 3 with origin lens: PREV as Previous, PAUSE as Pause (the lens picked it by
// the page's playing flag; never Toggle), NEXT as Next, PLAY as Play. Glasses that take no op 3 (the link refuses) only get the
// acknowledgement, as before.
static void GlassesControls(TMPlayer *player){
 TMMusicBridge *original=[player valueForKey:@"bridge"];ClockBridge *bridge=[ClockBridge new];
 bridge.command=original.command;bridge.snapshot=original.snapshot;[player setValue:bridge forKey:@"bridge"];
 __block unsigned actions=0;Method step=class_getInstanceMethod(TMPlayer.class,@selector(step:)),play=class_getInstanceMethod(TMPlayer.class,@selector(play:));
 IMP oldStep=method_setImplementation(step,imp_implementationWithBlock(^(id p,NSInteger delta){actions++;}));
 IMP oldPlay=method_setImplementation(play,imp_implementationWithBlock(^(id p,BOOL v){actions++;}));
 __block double now=500;bridge.clock=^{return now;};[bridge openWithCover:nil lyrics:nil];
 uint32_t sid=[[bridge valueForKey:@"sid"] unsignedIntValue],gen=[[bridge valueForKey:@"gen"] unsignedIntValue];
 unsigned acks=0;Remote=[NSMutableArray new];RemoteTakes=YES;
 const unsigned keys[]={TM_PREV,TM_PAUSE,TM_NEXT,TM_PLAY,TM_NEXT};
 for(unsigned i=0;i<5;i++){RemoteTakes=i<4;now+=.15;[bridge consume:Control(keys[i],sid,gen,80+i)];now+=.15;[bridge pump];acks+=bridge.acknowledged==80+i;}
 [bridge consume:Control(TM_NEXT,sid,gen,84)];   // the lens's retry of the same request: dropped by the bridge, nothing asked again
 method_setImplementation(step,oldStep);method_setImplementation(play,oldPlay);
 NSArray *want=@[@[@(TMQ_RC_PREVIOUS),@(TMQ_FROM_LENS)],@[@(TMQ_RC_PAUSE),@(TMQ_FROM_LENS)],@[@(TMQ_RC_NEXT),@(TMQ_FROM_LENS)],@[@(TMQ_RC_PLAY),@(TMQ_FROM_LENS)],@[@(TMQ_RC_NEXT),@(TMQ_FROM_LENS)]];
 printf("T6 glasses controls: CLOCK acks %u/5, phone row calls %u, op 3 asked %lu (Previous, Pause, Next, Play, Next; all from the lens)\n",acks,actions,(unsigned long)Remote.count);
 assert(acks==5&&!actions&&[Remote isEqual:want]);RemoteTakes=YES;
}
int main(int argc,char **argv){@autoreleasepool{
 Root=[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"music-glasses-%d",getpid()]];
 [NSFileManager.defaultManager createDirectoryAtPath:Root withIntermediateDirectories:YES attributes:nil error:nil];
 [NSUserDefaults.standardUserDefaults removePersistentDomainForName:NSProcessInfo.processInfo.processName];
 Asks=[NSMutableArray new];
 LookupIDs=[NSMutableArray new];
 Searches=[NSMutableArray new];
 SourceLyrics *lyrics=[[SourceLyrics alloc]initWithHTTP:^(NSURLRequest *req,TMHTTPDone done){
  [Searches addObject:req.URL];
  NSData *body=[NSJSONSerialization dataWithJSONObject:@[@{@"trackName":@"Title only",@"syncedLyrics":@"[00:01]title only",@"duration":@200}] options:0 error:nil];
  done(body,[[NSHTTPURLResponse alloc]initWithURL:req.URL statusCode:SearchStatus HTTPVersion:nil headerFields:nil],nil);
 }];
 method_setImplementation(class_getClassMethod(TMLyrics.class,@selector(shared)),imp_implementationWithBlock(^id(id receiver){return lyrics;}));
 // Album covers (on by default) find no match here, on a local fake: this test is about lyrics and the page's song, and
 // nothing may reach the network. The music-glasses-cover group tests the covers.
 __block unsigned coverSearches=0;
 TMCoverLookup *noCovers=[[TMCoverLookup alloc]initWithHTTP:^(NSURLRequest *req,TMHTTPDone done){
  assert([req.URL.host isEqual:@"itunes.apple.com"]);coverSearches++;
  dispatch_async(dispatch_get_main_queue(),^{done([@"{\"resultCount\":0,\"results\":[]}" dataUsingEncoding:NSUTF8StringEncoding],[[NSHTTPURLResponse alloc]initWithURL:req.URL statusCode:200 HTTPVersion:nil headerFields:nil],nil);});
 } region:^NSString *{return @"us";} clock:^NSTimeInterval{return OwnerTime;}];
 method_setImplementation(class_getClassMethod(TMCoverLookup.class,@selector(shared)),imp_implementationWithBlock(^id(id receiver){return noCovers;}));
 // What the Spotify Web API integration stored is removed once, when the player starts: the Client ID and the redirect
 // choice (NSUserDefaults) and the sign-in (the keychain item TurboIOSpotifyV1 / default). The next start removes nothing again.
 NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;Deleted=[NSMutableArray new];
 [defaults setObject:@"0123456789abcdef0123456789abcdef" forKey:@"TurboSpotifyClientIDV1"];[defaults setObject:@"turboio://callback" forKey:@"TurboSpotifyRedirectV1"];
 TMPlayer *player=[SourcePlayer new];assert(!player.glassesSource);
 NSDictionary *spotifyItem=@{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,(__bridge id)kSecAttrService:@"TurboIOSpotifyV1",(__bridge id)kSecAttrAccount:@"default"};
 BOOL cleaned=![defaults objectForKey:@"TurboSpotifyClientIDV1"]&&![defaults objectForKey:@"TurboSpotifyRedirectV1"]&&[Deleted containsObject:spotifyItem]&&[defaults boolForKey:TMMusicSpotifyCleanedKey];
 [defaults setObject:@"kept" forKey:@"TurboSpotifyClientIDV1"];NSUInteger deletes=Deleted.count;@autoreleasepool{(void)[SourcePlayer new];}   // a second start: gone again at once
 BOOL once=[[defaults objectForKey:@"TurboSpotifyClientIDV1"] isEqual:@"kept"]&&Deleted.count==deletes;[defaults removeObjectForKey:@"TurboSpotifyClientIDV1"];
 printf("Spotify data removed at the first start: %d; not again: %d\n",cleaned,once);assert(cleaned&&once);
 // A keychain that cannot delete now (locked): the flag stays unset and the next start tries again; once it answers success the
 // flag is set. The user's lyrics switch survives every start.
 [defaults removeObjectForKey:TMMusicSpotifyCleanedKey];[defaults setBool:NO forKey:@"TurboSpotifyLyricsV1"];
 DeleteAnswer=errSecInteractionNotAllowed;deletes=Deleted.count;@autoreleasepool{(void)[SourcePlayer new];}
 BOOL retryKept=![defaults boolForKey:TMMusicSpotifyCleanedKey]&&Deleted.count==deletes+1;
 @autoreleasepool{(void)[SourcePlayer new];}BOOL retried=Deleted.count==deletes+2&&![defaults boolForKey:TMMusicSpotifyCleanedKey];
 DeleteAnswer=errSecSuccess;@autoreleasepool{(void)[SourcePlayer new];}BOOL done=Deleted.count==deletes+3&&[defaults boolForKey:TMMusicSpotifyCleanedKey];
 @autoreleasepool{(void)[SourcePlayer new];}done&=Deleted.count==deletes+3;DeleteAnswer=errSecItemNotFound;
 BOOL lyricsKept=[defaults objectForKey:@"TurboSpotifyLyricsV1"]&&![defaults boolForKey:@"TurboSpotifyLyricsV1"];[defaults removeObjectForKey:@"TurboSpotifyLyricsV1"];
 printf("a failed keychain delete: flag unset %d, tried again %d, done on success %d; the lyrics switch kept %d\n",retryKept,retried,done,lyricsKept);
 assert(retryKept&&retried&&done&&lyricsKept);
 // Before anything is synced, the bridge's note follows the glasses' status (MusicPlayer.m wires TDGlassesCaps in).
 Caps=0;assert([player.bridgeStatus isEqual:TIOText(@"music.bridge.idleUnknown")]);
 Caps=TD_CAPS_TMG24;assert([player.bridgeStatus isEqual:TIOText(@"music.bridge.idle")]);
 Caps=0;

 // "Show on glasses" is off and the Music page is closed: nobody sees the lyrics or the cover, so no service hears of a song. Opening the page
 // asks once, for the song that plays.
 Publish(@"Unseen",180000,0,YES);Publish(@"Unseen too",181000,0,YES);for(int i=0;i<3;i++)Spin(.2);
 assert(player.glassesSource&&player.playing&&!Asks.count&&!coverSearches&&!player.lyrics.count);
 player.panelVisible=YES;Spin(.2);assert(Asks.count==1&&Asks[0].unsignedIntValue==181000&&coverSearches==1&&Synced(player));
 // The Music page stays open behind a locked phone or another app: nobody sees it, so two songs ask nothing. Back in front the song that plays then
 // is asked for once. Control Center alone changes nothing.
 {void (^app)(NSString *)=^(NSString *name){[NSNotificationCenter.defaultCenter postNotificationName:name object:nil];Spin(.05);};
  app(@"UIApplicationDidEnterBackgroundNotification");Publish(@"Locked one",184000,0,YES);Publish(@"Locked two",185000,0,YES);Spin(.2);assert(Asks.count==1&&coverSearches==1);
  app(UIApplicationWillEnterForegroundNotification);assert(Asks.count==1&&coverSearches==1);
  app(@"UIApplicationDidBecomeActiveNotification");Spin(.2);assert(Asks.count==2&&Asks[1].unsignedIntValue==185000&&coverSearches==2&&Synced(player));
  app(@"UIApplicationWillResignActiveNotification");Publish(@"Under Control Center",186000,0,YES);Spin(.2);assert(Asks.count==3&&coverSearches==3);app(@"UIApplicationDidBecomeActiveNotification");}
 player.panelVisible=NO;Publish(@"Unseen again",182000,0,YES);Spin(.2);assert(Asks.count==3&&coverSearches==3);
 Now=nil;[player refreshNow];[Asks removeAllObjects];[LookupIDs removeAllObjects];player.panelVisible=YES;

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
 // The lyrics cache key is the glasses song's own: title, artist and duration in seconds (no other source's id exists).
 assert([LookupIDs.lastObject isEqual:@"glasses:Song C|Artist|200"]);

 GlassesControls(player);
 {
  // The idle card, one for every case: a stopped feed, and glasses that cannot feed the page at all (no media caps,
  // or the switch off), both show "Music / Play something on your iPhone". The phone's status line tells them apart:
  // reconnecting, or "Nothing playing" (the Music page's status row adds why: media-caps-gate pins the reasons).
  Now=nil;Stopped=YES;[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];Spin(.05);
  NSDictionary *idle=[player livePage];
  BOOL stopped=!player.song&&[idle[@"title"] isEqual:TIOText(@"music.anyApp.idleTitle")]&&
   [idle[@"artist"] isEqual:TIOText(@"music.anyApp.idleArtist")]&&[player.status isEqual:TIOText(@"music.anyApp.reconnecting")]&&
   [player.idleLyrics[0][@"text"] isEqual:TIOText(@"music.anyApp.idleArtist")];
  Stopped=NO;BOOL empty=[player.status isEqual:TIOText(@"music.anyApp.idleArtist")];
  Available=NO;idle=[player livePage];
  BOOL noSource=[idle[@"title"] isEqual:TIOText(@"music.anyApp.idleTitle")]&&[idle[@"artist"] isEqual:TIOText(@"music.anyApp.idleArtist")]&&
   [player.status isEqual:TIOText(@"music.nothing")];
  Available=YES;
  printf("idle card: stopped feed (reconnecting) %d, empty (play something) %d, no source (nothing playing, same card) %d\n",stopped,empty,noSource);
  assert(stopped&&empty&&noSource);
 }

 SourceBridge *bridge=[SourceBridge new];bridge.snapshot=((TMMusicBridge *)[player valueForKey:@"bridge"]).snapshot;
 bridge.command=((TMMusicBridge *)[player valueForKey:@"bridge"]).command;[player setValue:bridge forKey:@"bridge"];
 // The same with "Show on glasses", turned on here or by a Resume on the glasses: the page opens with the lyrics when they are there at once.
 player.panelVisible=NO;
 for(int resume=0;resume<2;resume++){
  BridgeActive=NO;player.glasses=NO;[Asks removeAllObjects];coverSearches=0;Opens=0;
  Publish(resume?@"Resumed":@"Shown",183000,0,YES);Spin(.2);assert(!Asks.count&&!coverSearches&&!Opens);
  if(resume)bridge.command(@{@"event":@(TM_RESUME),@"request":@1});else player.glasses=YES;
  Spin(.3);assert(player.glasses&&Opens==1&&Asks.count==1&&Asks[0].unsignedIntValue==183000&&coverSearches==1&&Synced(player));
 }
 BridgeActive=YES;Now=nil;[player refreshNow];
 player.glasses=YES;[Asks removeAllObjects];[LookupIDs removeAllObjects];Opens=0;
 // T1: a song the feed brings opens the lens page once; its refinement on the same song opens nothing more.
 Publish(@"Local",194470,0,YES);unsigned was=Opens;Publish(@"Local",195000,100,YES);Spin(.2);
 printf("T1 a feed song: glasses %d, OPEN %u, refinement OPEN +%u\n",player.glassesSource,was,Opens-was);
 assert(player.glassesSource&&was==1&&Opens==was&&[player.song[@"name"] isEqual:@"Local"]);
 // T5: a real duration replaces unknown; refining an already known duration only updates the clock.
 Publish(@"Refined",0,0,YES);Publish(@"Refined",194470,100,YES);Spin(.35);
 BOOL real=Synced(player)&&[Asks.lastObject isEqual:@194470];
 Publish(@"Refined",194500,100,YES);was=Opens;unsigned clock=Clocks;NSUInteger asked=Asks.count;
 Publish(@"Refined",194470,100,YES);
 printf("T5 refinement: real %d, OPEN +%u, lookups +%lu, CLOCK +%u\n",real,Opens-was,(unsigned long)(Asks.count-asked),Clocks-clock);
 assert(real&&Opens==was&&Asks.count==asked&&Clocks==clock+1&&Synced(player));
 // T3: the empty page's card, then a paused glasses track: taken silently while the page is closed, shown on a page that is up.
 Now=nil;[player refreshNow];NSDictionary *idle=[player livePage];
 BOOL neutral=!player.song&&[idle[@"artist"] isEqual:TIOText(@"music.anyApp.idleArtist")]&&
  [idle[@"title"] isEqual:TIOText(@"music.anyApp.idleTitle")]&&[player.lyrics[0][@"text"] isEqual:idle[@"artist"]];
 was=Opens;BridgeActive=NO;Publish(@"Paused closed",195000,0,NO);BOOL silent=player.glassesSource&&!player.playing&&Opens==was;
 BridgeActive=YES;Publish(@"Paused phone",195000,0,NO);BOOL pausedGlasses=player.glassesSource&&!player.playing&&Opens==was+1;
 printf("T3 idle card %d, a paused glasses song opens no page %d and takes one that is up %d\n",neutral,silent,pausedGlasses);
 assert(neutral&&silent&&pausedGlasses);
 // T6: a missing or empty title empties the page. An empty artist still looks up a real title while the length is known.
 Now=nil;[player refreshNow];BOOL gone=!player.song&&!player.glassesSource;
 Publish(@"",1500,0,YES);BOOL noTitle=!player.song;
 SearchStatus=429;Now=@{@"title":@"Title only",@"artist":@"",@"album":@"",@"playing":@YES,@"progress_ms":@0,@"duration_ms":@200000,@"rate":@1};
 [NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];
 NSUInteger firstSearches=Searches.count;SearchStatus=200;
 OwnerTime+=19;[player refreshNow];Spin(.2);BOOL waitedToRetry=Searches.count==firstSearches;
 OwnerTime+=1;Spin(.3);
 NSArray *items=[NSURLComponents componentsWithURL:Searches.lastObject?:[NSURL URLWithString:@"about:blank"] resolvingAgainstBaseURL:NO].queryItems;
 BOOL searched=firstSearches==1&&waitedToRetry&&Searches.count==2&&[Searches.lastObject.path isEqual:@"/api/search"]&&items.count==1&&
  [[items[0] name] isEqual:@"track_name"]&&[[items[0] value] isEqual:@"Title only"]&&[player.lyrics.firstObject[@"text"] isEqual:@"title only"];
 printf("T6 no song %d, no title %d, title-only search %d, searches after 429: %lu\n",gone,noTitle,searched,(unsigned long)Searches.count);assert(gone&&noTitle&&searched);

 // R3: 20 timer ticks with an empty-title record: the player looks at it at most once.
 BridgeActive=NO;
 Now=@{@"title":@"  ",@"artist":@"Artist",@"album":@"Album",@"duration_ms":@9000,@"playing":@YES};
 [NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];
 unsigned beforeChoices=Choices;NSTimer *tick=[player valueForKey:@"timer"];
 for(unsigned i=0;i<20;i++){OwnerTime+=.15;[tick fire];}
 printf("R3 empty-title pickup choices in 3 s: %u\n",Choices-beforeChoices);assert(Choices-beforeChoices<=1);

 // R5: a song already known to the feed returns without a notification after a bench session.
 BridgeActive=YES;Publish(@"Paused phone",180000,200,NO);
 [player benchShowTitle:@"Demo" artist:@"Bench" playing:YES positionMs:0 durationMs:1000 lyrics:@[]];[player benchStop];[tick fire];
 BOOL r5=player.glassesSource&&[player.song[@"name"] isEqual:@"Paused phone"];
 printf("R5 song recovered on first tick after demo: %d\n",r5);assert(r5);

 // W1: a new song whose own position has not come yet: the page stays on the old song, and the next timer tick after the position is
 // there opens the new one, once, at that position.
 Publish(@"Before",200000,150000,YES);was=Opens;
 Now=@{@"title":@"After",@"artist":@"Artist",@"album":@"Album",@"playing":@YES,@"progress_ms":@150100,@"duration_ms":@190000,@"rate":@1,@"stateDue":@YES};
 [NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];[tick fire];
 BOOL waits=[player.song[@"name"] isEqual:@"Before"]&&Opens==was;
 Now=@{@"title":@"After",@"artist":@"Artist",@"album":@"Album",@"playing":@YES,@"progress_ms":@476,@"duration_ms":@190000,@"rate":@1,@"stateDue":@NO};
 [tick fire];BOOL taken=[player.song[@"name"] isEqual:@"After"]&&Opens==was+1&&player.position<1;
 printf("W1 a new song waits for its position %d, then opens once at it %d\n",waits,taken);assert(waits&&taken);

 // S2: losing the feed retires the previous ticket and its assets; a late lyrics answer for it is dropped.
 Publish(@"App A",175000,0,YES);assert(player.glassesSource&&LateLyrics);
 NSUInteger before=[[player valueForKey:@"ticket"] unsignedIntegerValue];
 OwnerTime+=15;Now=nil;[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];
 LateLyrics();LateLyrics=nil;
 BOOL cleared=!player.song&&!player.glassesSource&&!player.cover&&[[player valueForKey:@"ticket"] unsignedIntegerValue]==before+1&&
  ![player valueForKey:@"trackID"]&&[player.lyrics.firstObject[@"text"] isEqual:TIOText(@"music.anyApp.idleArtist")]&&!StaleAssets;
 printf("S2 removed glasses song cleared, its late lyrics dropped: %d\n",cleared);assert(cleared);

 NSDictionary *(^card)(void)=^NSDictionary *{return [player livePage];};
 BOOL (^clockSays)(NSString *)=^BOOL(NSString *title){return [bridge.snapshot()[@"title"] isEqual:title];};
 BOOL (^shows)(NSString *)=^BOOL(NSString *title){return player.glassesSource&&[player.song[@"name"] isEqual:title]&&[card()[@"title"] isEqual:title];};
 BOOL (^anyAppIdle)(void)=^BOOL{NSDictionary *c=card();
  return !player.song&&[c[@"artist"] isEqual:TIOText(@"music.anyApp.idleArtist")]&&[player.lyrics.firstObject[@"text"] isEqual:c[@"artist"]]&&
   [c[@"title"] isEqual:TIOText(@"music.anyApp.idleTitle")];};
 void (^clear)(void)=^{Now=nil;NoSong=!Stopped;[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];Spin(.05);};
 void (^notify)(void)=^{[NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];Spin(.05);};

 // F1: the glasses mark the feed stopped (a Service Changed pause): the idle card, now and after a refresh; the feed resuming
 // gives the page back to the song.
 Publish(@"Apple song",200000,0,YES);assert(shows(@"Apple song"));
 Stopped=YES;clear();BOOL stoppedIdle=!player.song&&!player.glassesSource&&anyAppIdle();
 OwnerTime+=1;[player refreshNow];BOOL stillIdle=!player.song&&anyAppIdle()&&[player.status isEqual:TIOText(@"music.anyApp.reconnecting")];
 Stopped=NO;Publish(@"Apple song",200000,5000,YES);BOOL resumedFeed=shows(@"Apple song");
 // A clock packet says what the page has: the song while the feed is stopped, its position still counted on, and the card once the page has that.
 Stopped=YES;clear();BOOL keeps=clockSays(@"Apple song")&&[bridge.snapshot()[@"playing"] boolValue];int at=[bridge.snapshot()[@"position"] intValue];Spin(.3);
 keeps&=[bridge.snapshot()[@"position"] intValue]-at>=250&&[bridge.snapshot()[@"position"] intValue]-at<2000;
 Stopped=NO;clear();BOOL carded=clockSays(TIOText(@"music.anyApp.idleTitle"));Publish(@"Apple song",200000,5000,YES);carded&=clockSays(@"Apple song");
 printf("F1 clock packets: the page's song while the feed is stopped %d, the card after it went out %d\n",keeps,carded);assert(keeps&&carded);
 printf("F1 stopped feed: idle card %d, after a refresh (reconnecting) %d, feed resumes %d\n",stoppedIdle,stillIdle,resumedFeed);
 assert(stoppedIdle&&stillIdle&&resumedFeed);

 // A: which songs open the page by themselves. Sent is what went out for `act`: OPENs of either kind, and looks at the page (whenAwake:).
 __block unsigned looks=0;unsigned (^sent)(dispatch_block_t)=^unsigned(dispatch_block_t act){unsigned b=Opens+Reopens,l=Looks;act();looks=Looks-l;return Opens+Reopens-b;};
 {
  void (^interrupt)(void)=^{Stopped=YES;NoSong=NO;Now=nil;notify();};
  // A1: the app starts, or the glasses come back, with a song that does not play: nothing goes out, however often it is told again. It opens the
  // page when it starts to play, once.
  BridgeActive=NO;clear();
  unsigned a1=sent(^{Publish(@"Old",200000,9000,NO);Publish(@"Old",200000,9000,NO);Publish(@"Old",200000,60000,NO);[player refreshNow];Spin(.2);});
  BOOL a1Taken=shows(@"Old")&&!looks;unsigned a1Play=sent(^{Publish(@"Old",200000,60000,YES);});unsigned a1Again=sent(^{Publish(@"Old",200000,61000,NO);Publish(@"Old",200000,61000,YES);});
  printf("A1 a paused song: OPEN %u, taken %d; it plays: OPEN %u; paused and played again: OPEN %u\n",a1,a1Taken,a1Play,a1Again);assert(!a1&&a1Taken&&a1Play==1&&!a1Again);
  // A2: the feed pauses (services changed) under a paused song and comes back with it; the page is closed. Then with a song that plays.
  BridgeActive=NO;unsigned a2=sent(^{Publish(@"Old",200000,61000,NO);interrupt();Stopped=NO;Publish(@"Old",200000,61000,NO);});assert(!a2&&!looks);
  a2=sent(^{Publish(@"Old",200000,61000,YES);});assert(a2==1);
  // A3: the same with the page up: the pause of the feed sends nothing; the song that comes back goes only to a lit page.
  for(int lit=0;lit<2;lit++){
   BridgeActive=YES;Awake=lit;Publish(lit?@"Lit":@"Dark",200000,0,YES);Publish(lit?@"Lit":@"Dark",200000,500,NO);
   unsigned stop=sent(^{interrupt();[player refreshNow];});BOOL quiet=!stop&&!looks;
   unsigned back=sent(^{Stopped=NO;Publish(lit?@"Lit":@"Dark",200000,500,NO);});
   printf("A3 feed paused under a %s page: quiet %d; the paused song is back: OPEN %u, looks %u\n",lit?"lit":"dark",quiet,back,looks);assert(quiet&&back==(unsigned)lit&&looks==1);
  }
  // A4: a new song that does not play, on a dark page: one look, no OPEN. It plays: OPEN. A new song that plays lights a dark page, as ever.
  Awake=NO;unsigned a4=sent(^{Publish(@"Next paused",180000,0,NO);Publish(@"Next paused",180000,4000,NO);});BOOL a4Look=looks==1&&!clockSays(@"Next paused");
  unsigned a4Play=sent(^{Publish(@"Next paused",180000,4000,YES);assert(clockSays(@"Next paused"));}),a4New=sent(^{Publish(@"Next playing",180000,0,YES);});
  printf("A4 dark page: a paused new song OPEN %u, looked once %d; it plays: OPEN %u; a playing new song: OPEN %u\n",a4,a4Look,a4Play,a4New);assert(!a4&&a4Look&&a4Play==1&&a4New==1);
  // A5: the song is gone (the glasses say that nothing plays): the card goes to a lit page once, never to a dark or a closed one.
  for(int k=0;k<3;k++){
   BridgeActive=YES;Awake=YES;Publish(@"Goes",180000,0,YES);BridgeActive=k<2;Awake=k==0;
   unsigned gone=sent(^{clear();[player refreshNow];clear();});assert(gone==(k==0)&&anyAppIdle());
   if(k)assert(sent(^{[player resumeFromGlasses];Spin(.05);})==1);   // Music opened on the glasses shows the card
  }
  // A6: the feed only paused, and then the glasses say that nothing plays: the page that still has the old song gets the card, once.
  BridgeActive=Awake=YES;Publish(@"Then gone",180000,0,YES);unsigned a6=sent(interrupt);Stopped=NO;unsigned a6Gone=sent(^{clear();clear();});assert(!a6&&a6Gone==1);
  // The lyrics switch while the feed only pauses: the page keeps its song, no card goes to it.
  BridgeActive=Awake=YES;Publish(@"Kept",180000,0,YES);interrupt();
  unsigned aSwitch=sent(^{[NSUserDefaults.standardUserDefaults setBool:NO forKey:@"TurboSpotifyLyricsV1"];[player syncLyricsPreference];
   [NSUserDefaults.standardUserDefaults setBool:YES forKey:@"TurboSpotifyLyricsV1"];[player syncLyricsPreference];});
  printf("A6b lyrics switch in a feed pause: OPEN +%u, keeps the song %d\n",aSwitch,clockSays(@"Kept"));assert(!aSwitch&&clockSays(@"Kept"));Stopped=NO;clear();
  // A7: a song that does not play is not opened by itself after the back key either, nor with the switch off, when it starts to play.
  Publish(@"Closed",180000,0,YES);BridgeActive=NO;((TMMusicBridge *)[player valueForKey:@"bridge"]).command(@{@"event":@(TM_VIEW_CLOSED),@"result":@(TM_OK),@"request":@300});
  unsigned a7=sent(^{Publish(@"After back",180000,0,NO);Publish(@"After back",180000,0,YES);});assert(!a7);
  unsigned a7Switch=sent(^{Publish(@"After back",180000,10,NO);player.glasses=YES;});assert(a7Switch==1);   // the switch shows a paused song
  player.glasses=NO;unsigned a7Off=sent(^{Publish(@"Switch off",180000,0,NO);Publish(@"Switch off",180000,0,YES);});assert(!a7Off);player.glasses=YES;
  // A8: lyrics switched on the phone while the song is paused: a dark page stays dark, and gets them when the song plays.
  BridgeActive=YES;Awake=NO;Publish(@"Toggle",180000,0,YES);Publish(@"Toggle",180000,100,NO);
  [defaults setBool:NO forKey:@"TurboSpotifyLyricsV1"];unsigned a8=sent(^{[player refreshNow];}),a8Play=sent(^{Publish(@"Toggle",180000,100,YES);});assert(!a8&&a8Play==1);
  [defaults setBool:YES forKey:@"TurboSpotifyLyricsV1"];assert(sent(^{[player refreshNow];})==1);   // it plays: at once
  // A9: Music opened on the glasses shows a song that does not play.
  Publish(@"Asked for",180000,0,NO);assert(sent(^{[player resumeFromGlasses];Spin(.05);})==1&&shows(@"Asked for"));Awake=YES;
  puts("A5-A9 no song, back key, switch, lyrics switch, Resume: PASS");
 }

 // N: "Never" is for music that plays. After 60 s with nothing playing, the clock packets carry 30 s, and the glasses' own rule turns the page
 // dark. A song that plays lights it again, and an opening, or a key on a lit page, counts anew. `after` is the clock packets sent in the time given.
 {
  int (^mode)(void)=^int{return [bridge.snapshot()[@"mode"] intValue];};
  BOOL (^dark)(void)=^BOOL{TMMusic glasses={.awake=true,.mode=(uint8_t)mode(),.last_contact=60000};return tm_expired(&glasses,60000);};   // lit a minute ago, a packet just now
  unsigned (^after)(double)=^unsigned(double seconds){unsigned c=Clocks;[tick fire];OwnerTime+=seconds;[tick fire];[tick fire];return Clocks-c;};
  unsigned (^quiet)(void)=^unsigned{assert(!after(59)&&mode()==0&&!dark());unsigned c=after(1);assert(mode()==1&&dark());return c;};
  void (^lensKey)(unsigned)=^(unsigned e){bridge.command(@{@"event":@(e),@"request":@400});Spin(.05);};
  assert(player.mode==0);BridgeActive=YES;Awake=NO;Stopped=NO;
  // N1: a song that plays keeps the page lit. Paused, it rests after 60 s, told once; the same song playing opens the page again.
  Publish(@"Long",400000,0,YES);assert(!after(600)&&mode()==0);Publish(@"Long",400000,1000,NO);
  assert(quiet()==1&&!after(600)&&mode()==1);unsigned n1=sent(^{Publish(@"Long",400000,1000,NO);});assert(!n1&&mode()==1);
  n1=sent(^{Publish(@"Long",400000,1000,YES);});assert(n1==1&&mode()==0&&!after(600)&&!dark());
  // N2: a short pause changes nothing: no packet of its own, and no opening when it goes on.
  Publish(@"Long",400000,2000,NO);assert(!after(59));assert(!sent(^{Publish(@"Long",400000,2000,YES);})&&mode()==0&&!after(59));
  // N3: a feed that stopped plays nothing, although the page still has a song that says playing. The song that comes back opens the page.
  Stopped=YES;NoSong=NO;Now=nil;notify();assert(quiet()==1&&clockSays(@"Long")&&[bridge.snapshot()[@"playing"] boolValue]);
  Stopped=NO;assert(sent(^{Publish(@"Long",400000,9000,YES);})==1&&mode()==0);
  // N4: the empty card. Music opened on the dark page shows it for another 60 s.
  Awake=YES;clear();Awake=NO;assert(clockSays(TIOText(@"music.anyApp.idleTitle"))&&quiet()==1);
  assert(sent(^{lensKey(TM_RESUME);})==1&&mode()==0&&quiet()==1);
  // N5: a key on a lit page counts anew. A knob turn on the dark page doesn't light it: it still rests, and the same song playing opens it, once.
  Publish(@"Keys",400000,0,YES);Publish(@"Keys",400000,10,NO);assert(!after(50));lensKey(TM_NEXT);assert(quiet()==1);
  for(int k=0;k<2;k++){
   lensKey(k?TM_PREV:TM_NEXT);int n5Mode=mode();unsigned n5=sent(^{Publish(@"Keys",400000,10,YES);});
   printf("N5 %s on the dark page: mode %d, the song plays: OPEN %u\n",k?"PREV":"NEXT",n5Mode,n5);assert(n5Mode==1&&n5==1&&mode()==0&&!after(200)&&!dark());
   Publish(@"Keys",400000,10,NO);assert(quiet()==1);
  }
  // N6: a page that was closed is not opened by the song that goes on, and a page opened later begins at 0.
  BridgeActive=NO;[tick fire];assert(mode()==0&&!sent(^{Publish(@"Keys",400000,10,YES);})&&!after(600)&&mode()==0);
  // N7: with 30 s or 1 min chosen the packets say that, and nothing is sent or opened here.
  for(int chosen=1;chosen<3;chosen++){
   player.mode=chosen;Publish(chosen==1?@"Half":@"Full",400000,0,YES);assert(BridgeActive);Publish(chosen==1?@"Half":@"Full",400000,10,NO);
   assert(!after(600)&&mode()==chosen&&!sent(^{Publish(chosen==1?@"Half":@"Full",400000,10,YES);}));
  }
  player.mode=0;[defaults removeObjectForKey:@"TurboMusicDisplayModeV1"];Awake=YES;
  puts("N1-N7 Never: dark after 60 s with nothing playing, lit again by a song that plays: PASS");
 }

 // T4-2: a lens RESUME gets exactly one answer (an OPEN, or the same generation again) for a song and for the empty page.
 BridgeActive=YES;
 unsigned (^resume)(void)=^unsigned{unsigned b=Opens+Reopens;[player resumeFromGlasses];Spin(.05);return Opens+Reopens-b;};
 Publish(@"Phone app song",190000,0,YES);assert(player.glassesSource);
 unsigned songAnswers=resume();BOOL kept=player.glassesSource;
 clear();assert(!player.song);
 unsigned emptyAnswers[2]={resume(),resume()};
 printf("T4-2 RESUME answers: a song %u (kept %d), the empty page %u/%u\n",songAnswers,kept,emptyAnswers[0],emptyAnswers[1]);
 assert(songAnswers==1&&kept&&emptyAnswers[0]==1&&emptyAnswers[1]==1);

 // P2-1: the idle card is on the lens and the link drops: the latch goes and the glasses close the page themselves. No OPEN
 // is queued while it is down or at the latch: the card is the same for every source. The lens's RESUME sends it once. With
 // "Show on glasses" off, a change of source sends nothing either.
 Supported=Available=YES;OwnerTime+=1;[player refreshNow];Spin(.05);
 unsigned cardAnswers=Opens+Reopens;BOOL cardUp=!player.song&&anyAppIdle();
 Supported=Available=NO;notify();OwnerTime+=1;[player refreshNow];Spin(.05);BOOL quietDown=Opens+Reopens==cardAnswers;
 Supported=Available=YES;notify();BOOL quietUp=Opens+Reopens==cardAnswers;
 [player resumeFromGlasses];Spin(.05);BOOL cardOnce=Opens+Reopens==cardAnswers+1&&[card()[@"title"] isEqual:TIOText(@"music.anyApp.idleTitle")];
 player.glasses=NO;Available=NO;notify();BOOL hiddenQuiet=Opens+Reopens==cardAnswers+1;Available=YES;notify();player.glasses=YES;Spin(.05);
 printf("P2-1 link drop with the idle card: card up %d, nothing while down %d, nothing at the latch %d, RESUME sends it once %d, glasses off quiet %d\n",
  cardUp,quietDown,quietUp,cardOnce,hiddenQuiet);
 assert(cardUp&&quietDown&&quietUp&&cardOnce&&hiddenQuiet);

 // P1-1: lens keys on the empty page. PLAY shows the page again (one answer); PAUSE, NEXT and PREV do nothing and ask for no op 3.
 Remote=[NSMutableArray new];Stopped=YES;clear();assert(!player.song&&anyAppIdle());
 unsigned lensAnswers=Opens+Reopens;
 for(NSNumber *e in @[@(TM_PAUSE),@(TM_NEXT),@(TM_PREV)])((TMMusicBridge *)[player valueForKey:@"bridge"]).command(@{@"event":e,@"request":@200});
 BOOL quietKeys=Opens+Reopens==lensAnswers&&!Remote.count;
 ((TMMusicBridge *)[player valueForKey:@"bridge"]).command(@{@"event":@(TM_PLAY),@"request":@201});Spin(.05);
 BOOL playReopens=Opens+Reopens==lensAnswers+1&&!Remote.count&&!player.song;
 printf("P1-1 empty page: PAUSE, NEXT, PREV quiet %d; PLAY shows the page again %d\n",quietKeys,playReopens);
 assert(quietKeys&&playReopens);Stopped=NO;BridgeActive=NO;

 // P1-2: the feed only pauses under a song's page. A key can't reach the iPhone then and says so on the phone's page for 3 s; a press on the dark
 // page (RESUME) opens the page again as it is, and turns "Show on glasses" on as ever. The card doesn't take the song's place either way.
 {
  void (^key)(unsigned)=^(unsigned e){((TMMusicBridge *)[player valueForKey:@"bridge"]).command(@{@"event":@(e),@"request":@210});Spin(.05);};
  BridgeActive=Awake=YES;Publish(@"Paused under it",180000,0,YES);Publish(@"Paused under it",180000,900,NO);Stopped=YES;clear();
  for(NSNumber *e in @[@(TM_PLAY),@(TM_PAUSE),@(TM_NEXT),@(TM_PREV)]){
   unsigned o=Opens+Reopens,c=Clocks;key(e.unsignedIntValue);
   assert(Opens+Reopens==o&&Clocks==c+1&&!Remote.count&&clockSays(@"Paused under it")&&[player.status isEqual:TIOText(@"music.control.notReady")]);
   OwnerTime+=3.1;assert([player.status isEqual:TIOText(@"music.anyApp.reconnecting")]);
  }
  unsigned o=Opens,r=Reopens;key(TM_RESUME);assert(Opens==o&&Reopens==r+1&&clockSays(@"Paused under it")&&![bridge.snapshot()[@"playing"] boolValue]&&player.glasses);
  // The page was closed: nothing is kept there, so Music opened on the glasses shows the card, as before.
  BridgeActive=NO;o=Opens;key(TM_RESUME);assert(Opens==o+1&&clockSays(TIOText(@"music.anyApp.idleTitle")));
  // The song is back, and then the glasses say that nothing plays: PLAY shows the card again.
  Stopped=NO;Publish(@"Paused under it",180000,900,YES);assert(clockSays(@"Paused under it"));Awake=NO;clear();
  o=Opens+Reopens;key(TM_PLAY);assert(Opens+Reopens==o+1&&clockSays(TIOText(@"music.anyApp.idleTitle")));Awake=YES;BridgeActive=NO;
  puts("P1-2 keys while the feed only pauses: the page keeps its song: PASS");
 }

 // Home's Music tile follows the glasses song: a playing
 // feed song reads playing, a paused one paused; the empty page, a stopped feed and the test bench's demo song read nothing.
 Publish(@"Tile song",200000,0,YES);BOOL tilePlaying=[[player valueForKey:@"hubFacts"] isEqual:@{@"musicPlaying":@YES}];
 Publish(@"Tile song",200000,100,NO);BOOL tilePaused=[[player valueForKey:@"hubFacts"] isEqual:@{@"musicPlaying":@NO}];
 Stopped=YES;BOOL tileStopped=[player valueForKey:@"hubFacts"]==nil;Stopped=NO;
 clear();BOOL tileEmpty=[player valueForKey:@"hubFacts"]==nil;
 [player benchShowTitle:@"Demo" artist:@"Bench" playing:YES positionMs:0 durationMs:1000 lyrics:@[]];BOOL tileDemo=[player valueForKey:@"hubFacts"]==nil;[player benchStop];
 printf("Home tile: playing %d, paused %d, stopped feed none %d, empty none %d, demo none %d\n",tilePlaying,tilePaused,tileStopped,tileEmpty,tileDemo);
 assert(tilePlaying&&tilePaused&&tileStopped&&tileEmpty&&tileDemo);

 // Our own words on the glasses' page are in the language of the glasses, and the phone's line in this app's: here always the other one.
 for(int zh=0;zh<2;zh++){
  NSString *page=zh?TIOLangEnglish:TIOLangChinese;TIOSetUILanguageOverride(page);TIOSetGlassesOwnLanguage(zh?TIOLangChinese:TIOLangEnglish);
  BOOL (^line)(NSString *,NSString *)=^BOOL(NSString *en,NSString *cn){return player.lyrics.count==1&&[player.lyrics[0][@"text"] isEqual:zh?cn:en];};
  BOOL (^status)(NSString *)=^BOOL(NSString *key){return [player.status isEqual:TIOTextForLanguage(key,page)];};
  clear();assert([card()[@"title"] isEqual:zh?@"音乐":@"Music"]&&[card()[@"artist"] isEqual:zh?@"请在 iPhone 上播放音乐":@"Play something on your iPhone"]&&line(@"Play something on your iPhone",@"请在 iPhone 上播放音乐")&&status(@"music.anyApp.idleArtist"));
  Publish(@"Lyrics: none",190000,0,YES);assert(line(@"No synced lyrics",@"暂无同步歌词")&&status(@"music.status.playing"));
  Publish(@"Lyrics: instrumental",191000,0,NO);assert(line(@"Instrumental",@"纯音乐")&&status(@"music.status.paused"));
  Publish(@"Lyrics: error",192000,0,YES);assert(!player.lyrics.count);OwnerTime+=21;Spin(.3);assert(line(@"Lyrics unavailable",@"歌词暂不可用"));   // the one try again fails too
  [defaults setBool:NO forKey:@"TurboSpotifyLyricsV1"];[player syncLyricsPreference];assert(line(@"Lyrics off",@"歌词已关闭")&&status(@"music.status.playing"));[defaults setBool:YES forKey:@"TurboSpotifyLyricsV1"];[player syncLyricsPreference];
 }
 // The bridge keeps the lines of a page it opens again. A line of ours that it has in another language than the glasses now use goes out anew, once;
 // a song's own lyrics have no language to follow.
 BridgeActive=YES;
 for(NSString *title in @[@"",@"Lyrics: none",@"Synced song"]){
  BOOL song=title.length>0,ours=![title isEqual:@"Synced song"];TIOSetGlassesOwnLanguage(TIOLangEnglish);
  if(song)Publish(title,193000,0,YES);else clear();
  NSString *en=song?@"No synced lyrics":@"Play something on your iPhone",*cn=song?@"暂无同步歌词":@"请在 iPhone 上播放音乐";
  unsigned opens=Opens;assert(resume()==1&&Opens==opens&&(!ours||[OpenLyrics[0][@"text"] isEqual:en]));
  TIOSetGlassesOwnLanguage(TIOLangChinese);[player refreshNow];assert(Opens==opens);   // nothing goes out by itself
  assert(resume()==1&&Opens==opens+ours&&(!ours||[OpenLyrics[0][@"text"] isEqual:cn]));
  assert(resume()==1&&Opens==opens+ours&&(ours||Synced(player)));
 }
 TIOSetUILanguageOverride(@"auto");TIOSetGlassesOwnLanguage(nil);

 printf("album-cover searches answered with no match: %u\n",coverSearches);assert(coverSearches>0);
 [NSUserDefaults.standardUserDefaults removePersistentDomainForName:NSProcessInfo.processInfo.processName];
 [NSFileManager.defaultManager removeItemAtPath:Root error:nil];
 puts("PASS music from any app: the glasses' feed is the only song source; a duration that arrives later asks lrclib again with it; a late answer for the earlier set is dropped; clock updates of the same song ask nothing");
}return 0;}
