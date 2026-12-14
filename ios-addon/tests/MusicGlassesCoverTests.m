// Album covers for songs from the glasses (C38) through the real MusicPlayer.m and CoverLookup.m: a glasses song gets one
// search and one image, and exactly one 20,736-byte cover for its generation, sent late when the OPEN went first; clock
// updates ask nothing; a refined duration takes the cached search (a new ticket waits for a search still out; a refinement
// of 2 s or less on the same ticket picks again from the cache); a late answer for an earlier song is dropped; the Album
// covers switch, off, sends nothing for a song never looked up, stops a lookup that is out before its next request, and
// keeps a cover made after it went off from being shown or sent; it takes a shown cover back with a new generation and
// looks the song up when turned on again; a cover made for a song that was replaced meanwhile is dropped; a title the
// glasses cut finds its cover; a song Spotify owns never asks Apple; a failure brings one retry (20 s, or 60 s after Apple's
// rate limit) and then stops. Last, the bridge sends a late cover as 6 COVER packets and never a second cover in one
// generation.
// No request reaches the network: the cover lookup runs on the fake transport below, the Spotify cover path on a local
// fixture, and nothing links SpotifyHTTP.m. MusicPlayer.m compiles unchanged against tests/shims/UIKit/UIKit.h.
#import "MusicPlayer.h"
#import "MusicBridge.h"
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
// The glasses' now playing, as MediaRuntime.m gives it: glasses with the media caps and the switch on.
NSNotificationName const TIOMediaDidChangeNotification=@"TIOMediaDidChange";
static NSDictionary *Now;
BOOL TIOMediaSourceAvailable(void){return YES;}
NSDictionary *TIOMediaSwitchStatus(void){return @{@"notUpdating":@NO};}
BOOL TIOMediaSupported(void){return YES;}
BOOL TIOMediaRemoteSend(uint8_t command,uint8_t origin){return NO;}   // TMG25 op 3: no lens key here
NSNotificationName const TIOMediaRemoteDidAnswerNotification=@"TIOMediaRemoteDidAnswer";
BOOL TIOMediaRemoteAllows(uint8_t command){return YES;}
NSDictionary *TIOMediaRemoteState(void){return @{@"support":@3,@"busy":@NO};}   // TIOMediaRemoteNo: no controls row here
uint32_t TDGlassesCaps(void){return TD_CAPS_TMG24;}
NSDictionary *TIOMediaNowPlaying(void){return Now;}

static NSData *PNG(void){return [[NSData alloc]initWithBase64EncodedString:@"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGMIdTEGAAG+AM2Uq7eAAAAAAElFTkSuQmCC" options:0];}
// The Spotify cover path's transport: only the local fixture host.
TMSpotifyHTTP TMSpotifyDefaultHTTP(void){return ^(NSURLRequest *req,TMSpotifyHTTPDone done){
 if(![req.URL.host isEqual:@"cover.invalid"]){fprintf(stderr,"FAIL: the Spotify transport was asked for %s\n",req.URL.host.UTF8String);abort();}
 dispatch_async(dispatch_get_main_queue(),^{done(PNG(),[[NSHTTPURLResponse alloc]initWithURL:req.URL statusCode:200 HTTPVersion:nil headerFields:nil],nil);});
};}

// Spotify, signed out unless a step signs in.
static BOOL SignedIn;static NSDictionary *Spotify;
@interface FakeSpotify:NSObject
@end
@implementation FakeSpotify
- (BOOL)signedIn{return SignedIn;}
- (NSString *)clientID{return @"fixture";}
- (double)backoffUntil{return 0;}
- (void)player:(void(^)(NSDictionary *,TMSpotifyErrorKind,NSTimeInterval))done{done(Spotify,TMSpotifyOK,0);}
@end
// Lyrics: answered at once with none, so only the cover is under test.
@interface QuietLyrics:TMSpotifyLyrics
@end
@implementation QuietLyrics
- (void)lyricsForID:(NSString *)trackID title:(NSString *)title artist:(NSString *)artist album:(NSString *)album durationMs:(uint32_t)durationMs done:(void(^)(NSArray *,NSString *,BOOL))done{done(@[],@"none",NO);}
@end
// The player on the test's owner clock.
static double OwnerTime=1000;
@interface CoverPlayer:TMPlayer
@end
@implementation CoverPlayer
- (double)ownerTime{return OwnerTime;}
@end
// The lens side as the player drives it: OPENs (with or without a cover) and late assets.
static unsigned Opens,LateCovers;static NSUInteger OpenCoverBytes;
@interface CoverBridge:TMMusicBridge
@end
@implementation CoverBridge
- (BOOL)active{return YES;}
- (void)openWithCover:(NSData *)cover lyrics:(NSArray *)lyrics{Opens++;OpenCoverBytes=cover.length;}
- (void)reopen{}
- (void)assetsCover:(NSData *)cover lyrics:(NSArray *)lyrics{if(cover){CHECK(cover.length==TM_COVER_BYTES);LateCovers++;}}
- (void)changed{}
- (void)pump{}
@end

// Apple, faked: the search answers from Catalog ("country|term" or term -> results), the image is the one-pixel PNG.
// Per-title failures and delays. AfterImage runs once, right after an image answer was handed over (on the main queue, so
// before the player's conversion of that image can come back to it).
static NSMutableArray<NSURL *> *Searches,*Images;static NSMutableDictionary<NSString *,NSArray *> *Catalog;
static NSMutableDictionary<NSString *,NSNumber *> *Failing;   // title -> HTTP status for its search (0: a network error)
static NSNumber *ImageFail;   // when set, the HTTP status of every artwork answer (0: a network error)
static double AnswerDelay=0.02;static NSMutableDictionary<NSString *,NSNumber *> *Slow;   // title -> answer delay
static void(^AfterImage)(void);
static NSString *Item(NSURL *u,NSString *name){for(NSURLQueryItem *i in [NSURLComponents componentsWithURL:u resolvingAgainstBaseURL:NO].queryItems)if([i.name isEqual:name])return i.value;return @"";}
static NSString *Term(NSURL *u){return Item(u,@"term");}
static NSDictionary *Result(NSString *title,NSString *album,uint32_t ms,NSString *tag){
 return @{@"wrapperType":@"track",@"kind":@"song",@"trackName":title,@"artistName":@"Example Artist",@"collectionName":album,@"trackTimeMillis":@(ms),
          @"artworkUrl100":[NSString stringWithFormat:@"https://is1-ssl.mzstatic.com/image/thumb/Music/fixture/%@/100x100bb.jpg",tag]};
}
static TMCoverLookup *FakeApple(void){
 return [[TMCoverLookup alloc]initWithHTTP:^(NSURLRequest *r,TMSpotifyHTTPDone done){
  BOOL search=[r.URL.host isEqual:@"itunes.apple.com"];CHECK(search||[r.URL.host hasSuffix:@".mzstatic.com"]);
  NSString *term=search?Term(r.URL):@"";NSString *title=[term hasSuffix:@" Example Artist"]?[term substringToIndex:term.length-15]:term;
  if(search)[Searches addObject:r.URL];else [Images addObject:r.URL];
  NSNumber *fail=search?Failing[title]:ImageFail;NSError *error=fail&&!fail.integerValue?[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil]:nil;
  NSInteger status=fail?fail.integerValue:200;
  NSArray *results=search?Catalog[[NSString stringWithFormat:@"%@|%@",Item(r.URL,@"country"),term]]?:Catalog[term]?:@[]:nil;
  NSData *body=search?[NSJSONSerialization dataWithJSONObject:@{@"resultCount":@(results.count),@"results":results} options:0 error:nil]:PNG();
  NSHTTPURLResponse *response=error?nil:[[NSHTTPURLResponse alloc]initWithURL:r.URL statusCode:status HTTPVersion:@"HTTP/1.1" headerFields:nil];
  double delay=Slow[title]?Slow[title].doubleValue:AnswerDelay;
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
   done(error?nil:body,response,error);
   if(!search&&AfterImage){void(^after)(void)=AfterImage;AfterImage=nil;after();}
  });
 } region:^NSString *{return @"us";} clock:^NSTimeInterval{return OwnerTime;}];
}

static void Spin(double seconds){[NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];}
// The feed's song changes (TMN_TRUNC_* bits in cut); Publish then lets the run loop go for 50 ms.
static void Feed(NSString *title,NSString *album,uint32_t duration,double progress,BOOL playing,unsigned cut){
 Now=@{@"title":title,@"artist":@"Example Artist",@"album":album,@"playing":@(playing),@"progress_ms":@(progress),@"duration_ms":@(duration),@"rate":@(playing?1:0),@"truncated":@(cut)};
 [NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];
}
static void Publish(NSString *title,NSString *album,uint32_t duration,double progress,BOOL playing){Feed(title,album,duration,progress,playing,0);Spin(0.05);}
static BOOL Settle(BOOL(^done)(void)){for(int i=0;i<40&&!done();i++)Spin(0.025);Spin(0.1);return done();}

// The bridge itself: the player's late cover in an open generation, after the lyrics.
@interface PacketBridge:TMMusicBridge
@property NSMutableArray<NSArray *> *sent;   // [op, offset, length, final], each "acknowledged" at once
@end
@implementation PacketBridge
- (void)send:(unsigned)op data:(NSData *)data offset:(NSUInteger)off final:(BOOL)final{
 [self.sent addObject:@[@(op),@(off),@(data.length),@(final)]];
 if(op==TM_OPEN)[self setValue:@NO forKey:@"needOpen"];
 if(op==TM_LYRICS)[self setValue:@(off+data.length) forKey:@"lyricsAt"];
 if(op==TM_COVER)[self setValue:@(off+data.length) forKey:@"coverAt"];
}
@end
static void BridgeLateCover(void){
 PacketBridge *b=[PacketBridge new];b.sent=[NSMutableArray new];__block double now=500;b.clock=^{return now;};
 b.snapshot=^NSDictionary *{return @{@"title":@"T",@"artist":@"A",@"position":@0,@"duration":@1000,@"playing":@YES,@"mode":@0,@"request":@0};};
 [b openWithCover:nil lyrics:@[@{@"ms":@0,@"text":@"line"}]];for(int i=0;i<4;i++)[b pump];
 NSMutableArray *ops=[NSMutableArray new];for(NSArray *p in b.sent)[ops addObject:p[0]];CHECK([ops isEqual:(@[@(TM_OPEN),@(TM_LYRICS)])]);
 NSMutableData *gray=[NSMutableData dataWithLength:TM_COVER_BYTES];[b assetsCover:gray lyrics:nil];for(int i=0;i<12;i++)[b pump];
 NSArray *covers=[b.sent filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSArray *p,id x){return [p[0] unsignedIntValue]==TM_COVER;}]];
 CHECK(covers.count==6);NSUInteger total=0;
 for(NSUInteger i=0;i<6;i++){CHECK([covers[i][1] unsignedIntegerValue]==i*4064);CHECK([covers[i][3] boolValue]==(i==5));total+=[covers[i][2] unsignedIntegerValue];}
 CHECK(total==TM_COVER_BYTES&&[covers[5][1] unsignedIntegerValue]==20320);
 // A second cover in the same generation is not taken: the glasses would answer it TM_BAD, which the bridge treats as fatal.
 NSUInteger sent=b.sent.count;[b assetsCover:[NSMutableData dataWithLength:TM_COVER_BYTES] lyrics:nil];for(int i=0;i<12;i++)[b pump];CHECK(b.sent.count==sent);
 printf("bridge: a late cover after the lyrics goes as 6 COVER packets (offsets 0 to 20320, final on the last), and only once\n");
}

int main(int argc,char **argv){@autoreleasepool{
 Root=[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"music-glasses-cover-%d",getpid()]];
 [NSFileManager.defaultManager createDirectoryAtPath:Root withIntermediateDirectories:YES attributes:nil error:nil];
 [NSUserDefaults.standardUserDefaults removePersistentDomainForName:NSProcessInfo.processInfo.processName];
 Searches=[NSMutableArray new];Images=[NSMutableArray new];Catalog=[NSMutableDictionary new];Failing=[NSMutableDictionary new];Slow=[NSMutableDictionary new];
 FakeSpotify *spotify=[FakeSpotify new];
 for(Class cls in @[TMSpotifyAuth.class,TMSpotifyAPI.class])method_setImplementation(class_getClassMethod(cls,@selector(shared)),imp_implementationWithBlock(^id(id r){return spotify;}));
 QuietLyrics *lyrics=[[QuietLyrics alloc]initWithHTTP:^(NSURLRequest *r,TMSpotifyHTTPDone d){abort();}];
 method_setImplementation(class_getClassMethod(TMSpotifyLyrics.class,@selector(shared)),imp_implementationWithBlock(^id(id r){return lyrics;}));
 TMCoverLookup *apple=FakeApple();
 method_setImplementation(class_getClassMethod(TMCoverLookup.class,@selector(shared)),imp_implementationWithBlock(^id(id r){return apple;}));
 Catalog[@"Morning Signal Example Artist"]=@[Result(@"Morning Signal",@"First Album",201000,@"a1")];
 Catalog[@"Second Song Example Artist"]=@[Result(@"Second Song",@"Second Album",185000,@"b1")];
 Catalog[@"Slow Song Example Artist"]=@[Result(@"Slow Song",@"Slow Album",190000,@"s1")];
 Catalog[@"Flaky Song Example Artist"]=@[Result(@"Flaky Song",@"Flaky Album",190000,@"f1")];
 Catalog[@"Limited Song Example Artist"]=@[Result(@"Limited Song",@"Limited Album",190000,@"l1")];
 Catalog[@"Private Song Example Artist"]=@[Result(@"Private Song",@"Private Album",200000,@"p1")];
 Catalog[@"Quiet Song Example Artist"]=@[Result(@"Quiet Song",@"Quiet Album",190000,@"q1")];
 Catalog[@"tw|夜曲 Example Artist"]=@[];Catalog[@"us|夜曲 Example Artist"]=@[Result(@"夜曲",@"Night Album",210000,@"n1")];
 Catalog[@"Late Song Example Artist"]=@[Result(@"Late Song",@"Late Album",190000,@"v1")];
 Catalog[@"Turn Song Example Artist"]=@[Result(@"Turn Song",@"Turn Album",190000,@"u1")];
 Catalog[@"A Very Long Title That The Gla Example Artist"]=@[Result(@"A Very Long Title That The Glasses Cut",@"Long Album",200000,@"t1")];
 Catalog[@"Edge Song Example Artist"]=@[Result(@"Edge Song",@"Store Album",200000,@"e1")];
 Catalog[@"Dup Song Example Artist"]=@[Result(@"Dup Song",@"Dup Album",180000,@"d1")];

 TMPlayer *player=[CoverPlayer new];CoverBridge *bridge=[CoverBridge new];
 bridge.snapshot=((TMMusicBridge *)[player valueForKey:@"bridge"]).snapshot;bridge.command=((TMMusicBridge *)[player valueForKey:@"bridge"]).command;
 [player setValue:bridge forKey:@"bridge"];player.glasses=YES;Spin(0.05);
 CHECK(player.covers);   // on by default
 CHECK(Opens==1&&!player.song);Opens=0;   // the idle card went out when Show on glasses turned on

 // 1. A glasses song: one search, one image, a cover on the phone and exactly one late cover for its generation (the OPEN went
 //    first, without one). Clock updates of the same song (position, pause, play) ask nothing more and send nothing more.
 Publish(@"Morning Signal",@"First Album",201000,0,YES);
 CHECK(player.glassesSource&&Opens==1&&OpenCoverBytes==0);
 CHECK(Settle(^BOOL{return player.cover!=nil;})&&LateCovers==1&&Searches.count==1&&Images.count==1);
 Publish(@"Morning Signal",@"First Album",201000,4000,YES);Publish(@"Morning Signal",@"First Album",201000,9000,NO);Publish(@"Morning Signal",@"First Album",201000,9000,YES);
 for(int i=0;i<6;i++)Spin(0.15);
 CHECK(Searches.count==1&&Images.count==1&&LateCovers==1&&Opens==1&&player.cover);
 printf("1 glasses song: searches %lu, images %lu, OPENs %u, late covers %u\n",(unsigned long)Searches.count,(unsigned long)Images.count,Opens,LateCovers);

 // 2. The duration arrives after the title: the first set (duration 0, an album that does not match) gets no cover; the
 //    refined set is a new generation, takes the cached search and fetches only the image.
 Publish(@"Second Song",@"Some Playlist",0,0,YES);CHECK(Settle(^BOOL{return Searches.count==2;}));Spin(0.1);
 CHECK(!player.cover&&Searches.count==2&&Images.count==1);unsigned opens=Opens,late=LateCovers;
 Publish(@"Second Song",@"Some Playlist",185000,500,YES);
 CHECK(Settle(^BOOL{return player.cover!=nil;})&&Searches.count==2&&Images.count==2&&Opens==opens+1&&LateCovers==late+1);
 printf("2 refined duration: no second search, one image, one cover for the new generation\n");

 // 3. A late answer for an earlier song is dropped: the next song (with no match) shows no cover and gets none, and the
 //    earlier song's lookup, still wanted by no one, sends no artwork request (the track term of the still-wanted check).
 Slow[@"Slow Song"]=@0.4;late=LateCovers;NSUInteger slowImages=Images.count;
 Publish(@"Slow Song",@"Slow Album",190000,0,YES);Publish(@"Unknown Song",@"Nowhere",170000,0,YES);Spin(0.7);
 CHECK(!player.cover&&LateCovers==late&&[player.song[@"name"] isEqual:@"Unknown Song"]&&Images.count==slowImages);
 printf("3 late answer for the earlier song dropped\n");

 // 4. Album covers off: no request at all, for a song never looked up (nothing of it cached). 5. On again: the playing song is
 //    looked up now and its cover joins the open generation. 6. Off with that cover shown: a new generation goes out without
 //    it; on again, the cover comes from the caches.
 player.covers=NO;NSUInteger searches=Searches.count,images=Images.count;
 Publish(@"Private Song",@"Private Album",200000,0,YES);Spin(0.3);
 CHECK(!player.cover&&Searches.count==searches&&Images.count==images);
 opens=Opens;late=LateCovers;player.covers=YES;
 CHECK(Settle(^BOOL{return player.cover!=nil;})&&Opens==opens&&LateCovers==late+1&&Searches.count==searches+1&&Images.count==images+1);
 opens=Opens;player.covers=NO;Spin(0.1);
 CHECK(!player.cover&&Opens==opens+1&&OpenCoverBytes==0);
 searches=Searches.count;images=Images.count;player.covers=YES;CHECK(Settle(^BOOL{return player.cover!=nil;}));
 CHECK(Searches.count==searches&&Images.count==images);   // from the caches: no request
 printf("4-6 switch: off sends nothing, on looks up the song, off takes a shown cover back with a new generation\n");

 // 7. A song Spotify owns (signed in, Spotify playing the same song) uses Spotify's cover and never asks Apple.
 SignedIn=YES;Spotify=@{@"id":@"sp1",@"type":@"track",@"title":@"Spotify Song",@"artist":@"Example Artist",@"album":@"Album",@"duration_ms":@200000,
                        @"playing":@YES,@"progress_ms":@0,@"image":[NSURL URLWithString:@"https://cover.invalid/image"]};
 searches=Searches.count;Publish(@"Spotify Song",@"Album",200000,0,YES);
 CHECK(Settle(^BOOL{return player.cover!=nil;})&&!player.glassesSource&&[player.song[@"id"] isEqual:@"sp1"]&&Searches.count==searches);
 SignedIn=NO;Spotify=nil;
 printf("7 Spotify-owned song: Spotify's cover, no search\n");

 // 8. A network failure: one retry 20 s later (owner clock), then nothing more. A failed search is not cached, so the AMS
 //    updates in between (position, pause) must not ask again: the song is tried once per ticket.
 Failing[@"Flaky Song"]=@0;searches=Searches.count;
 Publish(@"Flaky Song",@"Flaky Album",190000,0,YES);CHECK(Settle(^BOOL{return Searches.count==searches+1;})&&!player.cover);
 Publish(@"Flaky Song",@"Flaky Album",190000,3000,YES);Publish(@"Flaky Song",@"Flaky Album",190000,3000,NO);Publish(@"Flaky Song",@"Flaky Album",190000,3000,YES);
 OwnerTime+=19;Spin(0.4);CHECK(Searches.count==searches+1);
 OwnerTime+=1;CHECK(Settle(^BOOL{return Searches.count==searches+2;}));
 Publish(@"Flaky Song",@"Flaky Album",190000,6000,YES);OwnerTime+=300;Spin(0.4);CHECK(Searches.count==searches+2&&!player.cover);
 // 9. Apple's rate limit (403): the retry waits the 60 s back-off; nothing goes out before it.
 Failing[@"Limited Song"]=@403;searches=Searches.count;
 Publish(@"Limited Song",@"Limited Album",190000,0,YES);CHECK(Settle(^BOOL{return Searches.count==searches+1;}));
 [Failing removeObjectForKey:@"Limited Song"];
 OwnerTime+=59;Spin(0.4);CHECK(Searches.count==searches+1&&!player.cover);
 OwnerTime+=1;CHECK(Settle(^BOOL{return player.cover!=nil;})&&Searches.count==searches+2);
 printf("8-9 failures: one retry after 20 s; after a 403 the retry waits 60 s and then finds the cover\n");

 // 10. Album covers off while a lookup is out: it stops before its next request. A slow search, then off: no artwork request,
 //     no cover, none sent; on again, the cached search and the artwork. A Han title (tw first from a US phone, no match
 //     there), off while tw is out: the second storefront (us) is not asked; on again, it is, and the cover comes.
 Slow[@"Quiet Song"]=@0.4;searches=Searches.count;images=Images.count;late=LateCovers;
 Publish(@"Quiet Song",@"Quiet Album",190000,0,YES);CHECK(Searches.count==searches+1);
 player.covers=NO;Spin(0.8);
 CHECK(Searches.count==searches+1&&Images.count==images&&!player.cover&&LateCovers==late);
 player.covers=YES;CHECK(Settle(^BOOL{return player.cover!=nil;})&&Searches.count==searches+1&&Images.count==images+1);
 Slow[@"夜曲"]=@0.4;searches=Searches.count;images=Images.count;late=LateCovers;
 Publish(@"夜曲",@"Night Album",210000,0,YES);CHECK(Searches.count==searches+1&&[Item(Searches.lastObject,@"country") isEqual:@"tw"]);
 player.covers=NO;Spin(0.8);
 CHECK(Searches.count==searches+1&&Images.count==images&&!player.cover&&LateCovers==late);
 player.covers=YES;CHECK(Settle(^BOOL{return player.cover!=nil;})&&Searches.count==searches+2&&[Item(Searches.lastObject,@"country") isEqual:@"us"]);
 printf("10 off with a lookup out: no artwork request after a slow search, no second storefront after a slow first one\n");
 // 11. Off after the artwork arrived, while its cover is being made: no cover is set and none is sent (the check when the
 //     conversion ends). On again, the cover comes from the caches.
 searches=Searches.count;images=Images.count;late=LateCovers;AfterImage=^{player.covers=NO;};
 Publish(@"Late Song",@"Late Album",190000,0,YES);CHECK(Settle(^BOOL{return Images.count==images+1&&!AfterImage;}));Spin(0.3);
 CHECK(!player.cover&&LateCovers==late);
 player.covers=YES;CHECK(Settle(^BOOL{return player.cover!=nil;})&&Searches.count==searches+1&&Images.count==images+1&&LateCovers==late+1);
 // 12. A new song while the previous one's cover is being made: that cover is dropped (the ticket and revision checked when
 //     the conversion ends), and the new song, with no match, shows none.
 late=LateCovers;AfterImage=^{Feed(@"Nowhere Song",@"Nowhere",170000,0,YES,0);};
 Publish(@"Turn Song",@"Turn Album",190000,0,YES);CHECK(Settle(^BOOL{return !AfterImage;}));Spin(0.4);
 CHECK(!player.cover&&LateCovers==late&&[player.song[@"name"] isEqual:@"Nowhere Song"]);
 printf("11-12 a cover made after the switch went off, or for a song since replaced, is neither shown nor sent\n");
 // 13. A title the glasses cut (TMN_TRUNC_TITLE in the feed): the player passes the bit on, and the cut title finds its cover.
 searches=Searches.count;images=Images.count;
 Feed(@"A Very Long Title That The Gla",@"Long Album",200000,0,YES,TMN_TRUNC_TITLE);
 CHECK(Settle(^BOOL{return player.cover!=nil;})&&Searches.count==searches+1&&Images.count==images+1);
 // 14. A duration refined by 2 s or less keeps the ticket: the cached search is picked again with it (no search request), and
 //     the candidate now within 2 s gives the cover, late in the same generation.
 searches=Searches.count;images=Images.count;
 Publish(@"Edge Song",@"Other Album",202500,0,YES);CHECK(Settle(^BOOL{return Searches.count==searches+1;}));Spin(0.2);CHECK(!player.cover);
 opens=Opens;late=LateCovers;Publish(@"Edge Song",@"Other Album",201000,500,YES);
 CHECK(Settle(^BOOL{return player.cover!=nil;})&&Searches.count==searches+1&&Images.count==images+1&&Opens==opens&&LateCovers==late+1);
 // 15. The duration arrives while the first search (duration 0, with an album) is still out: the new ticket's lookup waits for
 //     that search instead of sending it again. One search, and the cover.
 Slow[@"Dup Song"]=@0.4;searches=Searches.count;
 Publish(@"Dup Song",@"Some Playlist",0,0,YES);Publish(@"Dup Song",@"Some Playlist",180000,100,YES);
 CHECK(Settle(^BOOL{return player.cover!=nil;})&&Searches.count==searches+1);
 printf("13-15 a cut title gets its cover; a refinement within 2 s picks again from the cache; a duration during the search sends no second one\n");
 // 16-17. No path today leaves the glasses source, or moves the request revision on a glasses song, without a new ticket, so
 //     these steps set the player's flags directly to guard the checks' other terms. 16: the source leaves the glasses while
 //     a search is out: no artwork request, no cover. 17: the revision moves on, or the source leaves the glasses, while the
 //     cover is being made: it is neither shown nor sent.
 Catalog[@"Source Song Example Artist"]=@[Result(@"Source Song",@"Source Album",190000,@"o1")];
 Slow[@"Source Song"]=@0.4;searches=Searches.count;images=Images.count;late=LateCovers;
 Publish(@"Source Song",@"Source Album",190000,0,YES);CHECK(Searches.count==searches+1);
 [player setValue:@NO forKey:@"fromGlasses"];Spin(0.8);
 CHECK(Images.count==images&&!player.cover&&LateCovers==late);
 Catalog[@"Revision Song Example Artist"]=@[Result(@"Revision Song",@"Revision Album",190000,@"x1")];
 images=Images.count;AfterImage=^{[player setValue:@([[player valueForKey:@"revision"] unsignedIntegerValue]+1) forKey:@"revision"];};
 Publish(@"Revision Song",@"Revision Album",190000,0,YES);CHECK(Settle(^BOOL{return Images.count==images+1&&!AfterImage;}));Spin(0.3);
 CHECK(!player.cover&&LateCovers==late);
 Catalog[@"Source Two Example Artist"]=@[Result(@"Source Two",@"Source Album",190000,@"x2")];
 images=Images.count;AfterImage=^{[player setValue:@NO forKey:@"fromGlasses"];};
 Publish(@"Source Two",@"Source Album",190000,0,YES);CHECK(Settle(^BOOL{return Images.count==images+1&&!AfterImage;}));Spin(0.3);
 CHECK(!player.cover&&LateCovers==late);
 // 18. A search that failed for good (a 404: not cached, no retry), then the duration refined by 2 s or less: the re-pick takes
 //     cached searches only, so no search goes out again.
 Failing[@"Gone Song"]=@404;searches=Searches.count;
 Publish(@"Gone Song",@"Gone Album",190000,0,YES);CHECK(Settle(^BOOL{return Searches.count==searches+1;}));Spin(0.2);
 Publish(@"Gone Song",@"Gone Album",191000,500,YES);Spin(0.4);CHECK(Searches.count==searches+1&&!player.cover);
 // 19. An artwork that answers 404, then the duration refined by 2 s or less five times on the same ticket: one artwork
 //     request in all (a re-pick does not ask again for an artwork that failed for this song).
 Catalog[@"Refine Song Example Artist"]=@[Result(@"Refine Song",@"Refine Album",200000,@"r1")];
 ImageFail=@404;searches=Searches.count;images=Images.count;
 Publish(@"Refine Song",@"Refine Album",200000,0,YES);CHECK(Settle(^BOOL{return Images.count==images+1;}));Spin(0.2);
 const uint32_t refined[]={201000,200500,201500,199500,200800};
 for(int k=0;k<5;k++){Publish(@"Refine Song",@"Refine Album",refined[k],1000*(k+1),YES);Spin(0.2);}
 CHECK(Searches.count==searches+1&&Images.count==images+1&&!player.cover);ImageFail=nil;
 printf("16-19 a source change or a new revision stops a lookup and drops a cover being made; a refinement sends no search after a failed one, and no artwork after a failed one\n");

 BridgeLateCover();
 // Every search carried the five query items and nothing more.
 for(NSURL *u in Searches){NSArray *items=[NSURLComponents componentsWithURL:u resolvingAgainstBaseURL:NO].queryItems;CHECK(items.count==5&&[[items valueForKey:@"name"] isEqual:(@[@"term",@"media",@"entity",@"country",@"limit"])]);}
 [NSUserDefaults.standardUserDefaults removePersistentDomainForName:NSProcessInfo.processInfo.processName];
 [NSFileManager.defaultManager removeItemAtPath:Root error:nil];
 printf("music-glasses-cover: PASS (%u checks)\n",Checks);
}return 0;}
