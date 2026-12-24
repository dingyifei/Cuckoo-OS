// The playing song after iOS started the app in the background. The glasses send a song's records once per link, right at link-up, and
// that can be before RayNeo's first message (no pair is there yet) or before the notice of it. The real runtime, feed, switch link and
// player, a bridge that only counts, and glasses made of the firmware's own scheduler (media_uplink.c) and codec. Every order of the
// records, RayNeo's first message, its notice and the link event ends with the song known and the Music page open. The question for the
// missing set is the only query (TMQ1 op 0) that goes out in the background: at most three times per song, never during a firmware stage.
// All timers and the uptime are virtual (MediaRuntimeHarness.h; dispatch_after below).
#import "MediaRuntimeHarness.h"
#import "MusicPlayer.h"
#import "MusicBridge.h"
#import "MusicLyrics.h"
#import "MusicCover.h"
#import "CoverLookup.h"
#import "NativeNavigationUI.h"
#import "TDPhoneBridge.h"
#include "media_uplink.h"
#include "music.h"
#import <Security/Security.h>
#import <objc/runtime.h>

// ---- Time: the sources' own dispatch_after resolves here ---------------------------------------------------------------------------
dispatch_time_t dispatch_time(dispatch_time_t when,int64_t delta){(void)when;return (dispatch_time_t)delta;}
void dispatch_after(dispatch_time_t when,dispatch_queue_t queue,dispatch_block_t block){(void)queue;[Timers addObject:@[@(VNow+(double)when/NSEC_PER_SEC),[block copy]]];}

// ---- What MusicPlayer.m reaches for ------------------------------------------------------------------------------------------------
@implementation UIImage
+ (instancetype)imageWithCGImage:(CGImageRef)image{return [self new];}
- (CGImageRef)CGImage{return NULL;}
@end
OSStatus SecItemDelete(CFDictionaryRef query){return errSecItemNotFound;}   // never the host's keychain
BOOL TNVFileInFlight(void){return NO;}
uint32_t TDGlassesCaps(void){return 0;}
CGImageRef TMCoverThumbnail(NSData *encoded,CGFloat maxPixel){return NULL;}
NSData *TMGrayCover(CGImageRef image){return nil;}
@implementation TMCoverLookup
+ (instancetype)shared{static TMCoverLookup *c;static dispatch_once_t once;dispatch_once(&once,^{c=[self new];});return c;}
- (instancetype)initWithHTTP:(TMHTTP)http region:(NSString *(^)(void))region clock:(NSTimeInterval(^)(void))clock{return [self init];}
- (void)coverForSong:(NSDictionary *)song done:(void(^)(NSData *,NSTimeInterval))done{}
- (void)coverForSong:(NSDictionary *)song searches:(BOOL)searches wanted:(BOOL(^)(void))wanted done:(void(^)(NSData *,NSTimeInterval))done{}
@end
@implementation TMLyrics
+ (instancetype)shared{static TMLyrics *l;static dispatch_once_t once;dispatch_once(&once,^{l=[self new];});return l;}
- (instancetype)initWithHTTP:(TMHTTP)http{return [self init];}
- (void)lyricsForID:(NSString *)trackID title:(NSString *)title artist:(NSString *)artist album:(NSString *)album durationMs:(uint32_t)durationMs done:(void(^)(NSArray *,NSString *,BOOL))done{}
@end
TMGlassesMusic TMGlassesMusicFor(uint32_t caps,BOOL mediaLatched){return TMGlassesMusicPresent;}
static BOOL PageUp;static unsigned Opens;
@implementation TMMusicBridge
- (BOOL)active{return PageUp;}
- (void)openWithCover:(NSData *)cover lyrics:(NSArray *)lyrics{Opens++;PageUp=YES;}
- (void)reopen{Opens++;PageUp=YES;}
- (void)changed{}
- (void)whenAwake:(void(^)(void))then{if(PageUp)then();}
- (void)assetsCover:(NSData *)cover lyrics:(NSArray *)lyrics{}
- (void)close{PageUp=NO;}
- (void)closeForTrip{PageUp=NO;}
- (BOOL)recover{return YES;}
- (void)pump{}
- (BOOL)consume:(NSDictionary *)event{return NO;}
@end
@interface TMPlayer (Lens)
- (void)resumeFromGlasses;
@end
static TMPlayer *Player;
static void Pass(double seconds){   // the player's own 0.15 s timer runs along
 for(double end=VNow+seconds;VNow<end-1e-6;){Advance(MIN(.15,end-VNow));if(Player)[(NSTimer *)[Player valueForKey:@"timer"] fire];}
}

// ---- The glasses ---------------------------------------------------------------------------------------------------------------------
static TMUState Up;static TMPSnapshot Snap;static NSMutableArray<NSDictionary *> *Air;static NSString *Glasses;
static BOOL Silent;static NSUInteger Heard;   // Silent: what they send in answer is lost; Heard: the requests of Sent they have taken
static void Put(char *to,uint8_t *length,const char *text){*length=(uint8_t)strlen(text);memcpy(to,text,*length);}
static uint32_t Tick(void){return (uint32_t)(VNow*1000);}
static void Plays(uint32_t generation,BOOL playing){
 memset(&Snap,0,sizeof Snap);Snap.track_generation=generation;Snap.duration_ms=200000;Snap.have_state=true;Snap.play=playing?TMN_PLAY_PLAYING:TMN_PLAY_PAUSED;Snap.rate100=playing?100:0;Snap.elapsed_tick=Tick();
 Put(Snap.title,&Snap.title_len,"A title of two pages");Put(Snap.artist,&Snap.artist_len,"Artist");Put(Snap.album,&Snap.album_len,"Album");
}
static void Uplink(void){TMNRecord r;while(tmu_next(&Up,&Snap,Tick(),false,&r))[Air addObject:MediaEvent(Glasses,&r)];}
static void NewSong(uint32_t generation){Plays(generation,YES);Uplink();Advance(.3);Uplink();}   // on the same link: its set goes out once the song has stood for 250 ms
static void LinkedUp(void){memset(&Up,0,sizeof Up);tmu_query(&Up);[Air removeAllObjects];Uplink();}   // media_native.c: a new link gets the whole set
// As the hook does: with no pair there the gate is closed (DisplayPhoneUI.m), and only that reader sees the record.
static void Hear(NSDictionary *e){if(Device)CHECK(TIOMediaConsume(e));else TIOMediaHeardEarly(e);Drain();}
static void HearAll(void){while(Air.count){NSDictionary *e=Air[0];[Air removeObjectAtIndex:0];Hear(e);}}
static BOOL IsQuery(NSData *d){uint8_t raw[32];TMQCommand q;return tms_uncarrier(d.bytes,d.length,raw,false)&&tmq_decode(raw,32,&q)&&q.op==TMQ_QUERY&&!q.on;}
static void Live(double seconds){   // time passes, and the glasses answer every request 50 ms after it
 for(double end=VNow+seconds;VNow<end-1e-6;){
  Pass(MIN(.05,end-VNow));
  while(Heard<Sent.count){
   NSData *d=Sent[Heard++];CHECK(IsQuery(d));if(Silent)continue;
   uint8_t raw[32],out[32],wire[74];TMQCommand q;tms_uncarrier(d.bytes,d.length,raw,false);tmq_decode(raw,32,&q);
   TMRReply r={.request=q.request,.op=q.op,.on=1,.result=TMR_OK,.live=TMR_LIVE_RUNNING};tmr_encode(out,&r);tms_carrier(wire,out,true);
   Hear(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":Glasses,@"businessId":@15,@"payload":[NSData dataWithBytes:wire length:74]}});
   tmu_query(&Up);Uplink();
  }
  if(!Silent)HearAll();
 }
}

// ---- One start of the app -------------------------------------------------------------------------------------------------------------
static NSUInteger Before;static NSUInteger Asked(void){return Sent.count-Before;}
static void AppStarts(BOOL showOnGlasses){   // nothing is known: no pair, no link event, no player, no page
 Away=NO;OTAStage=0;Silent=NO;SetLink(TIOProtocolLinkDown);SetDevice(nil);SetLink(TIOProtocolLinkUp);Advance(200);Link=TIOProtocolLinkUnknown;
 [(NSTimer *)[Player valueForKey:@"timer"] invalidate];Player=nil;PageUp=NO;Opens=0;Stale=YES;RefreshCaps=0;
 [NSUserDefaults.standardUserDefaults setBool:showOnGlasses forKey:@"TurboMusicGlassesV1"];[NSUserDefaults.standardUserDefaults setBool:NO forKey:@"TurboMusicClosedByWearerV1"];
 Glasses=@"glasses";Before=Heard=Sent.count;Away=YES;Refusing=YES;   // the status question refuses in the background, as TDPhoneBridge.m does
}
static void FirstSend(void){Device=Glasses;}   // RayNeo's first message names the pair; its notice comes later (ProtocolContext.m Changed)
static void Notice(void){Post(TIOProtocolDeviceDidChangeNotification);}
static BOOL Known(uint32_t generation){NSDictionary *n=TIOMediaSourceAvailable()?TIOMediaNowPlaying():nil;return [n[@"generation"] isEqual:@(generation)]&&[n[@"title"] isEqual:@"A title of two pages"]&&[Player.song[@"name"] isEqual:n[@"title"]];}

// The set is TRACK, two title pages, artist, album, and its state: six records. The first message comes after `send` of them, its notice
// after `notice`, the link event after `link`.
static void Order(NSUInteger send,NSUInteger notice,NSUInteger link,BOOL playing){
 AppStarts(YES);Plays(1,playing);LinkedUp();NSArray *records=[Air copy];[Air removeAllObjects];CHECK(records.count==6);
 for(NSUInteger i=0;i<=records.count;i++){
  if(i==link)SetLink(TIOProtocolLinkUp);
  if(i==send)FirstSend();
  if(i==notice)Notice();
  if(i<records.count)Hear(records[i]);
 }
 Live(4);
 if(!Known(1)||Opens!=(playing?1:0)||Asked()!=(send?1:0)){fprintf(stderr,"FAIL order: first message after %lu records, notice after %lu, link event after %lu: known %d, opens %u, asks %lu\n",(unsigned long)send,(unsigned long)notice,(unsigned long)link,Known(1),Opens,(unsigned long)Asked());abort();}
 Checks++;
 if(!playing){Plays(1,YES);Uplink();Live(1);CHECK(Known(1)&&Opens==1);}   // the paused song starts: now it opens the page
 Live(10);CHECK(Asked()==(send?1:0)&&Opens==1);   // and nothing more is asked
}
// The app started, and `lost` first records went by before RayNeo's first message.
static void Start(NSUInteger lost){
 AppStarts(YES);Plays(1,YES);LinkedUp();SetLink(TIOProtocolLinkUp);
 for(NSUInteger i=0;i<lost;i++){Hear(Air[0]);[Air removeObjectAtIndex:0];}
 FirstSend();Notice();HearAll();
}

int main(void){@autoreleasepool{
 HarnessStart();Air=[NSMutableArray new];NSUserDefaults *d=NSUserDefaults.standardUserDefaults;
 [d removePersistentDomainForName:NSProcessInfo.processInfo.processName];
 method_setImplementation(class_getInstanceMethod([NSProcessInfo.processInfo class],@selector(systemUptime)),imp_implementationWithBlock(^NSTimeInterval(id info){return VNow;}));
 TIOMediaSetPlayer(^{if(!Player)Player=[TMPlayer new];});TIOMediaStart();

 // 1. Every order, for a song that plays and one that is paused. Nothing lost: nothing asked. Else one question, and the song is there.
 for(NSUInteger send=0;send<=6;send++)for(NSUInteger notice=send;notice<=6;notice++)for(NSUInteger link=0;link<=6;link++){Order(send,notice,link,YES);if(!link)Order(send,notice,link,NO);}

 // 2. The answers get lost: three questions and no more, however often the glasses report their state. In front again one goes out.
 Start(1);Silent=YES;Live(10);NSUInteger lost=Asked();CHECK(lost>=2&&lost<=3);
 for(int i=0;i<40;i++){Snap.rate100=i%2?100:50;Snap.elapsed_tick=Tick();[Air removeAllObjects];Uplink();HearAll();Live(5);}
 CHECK(Asked()==3&&!TIOMediaNowPlaying()&&!Opens);
 [[TMPlayer new] resumeFromGlasses];CHECK(Asked()==3);PageUp=NO;Opens=0;Silent=NO;
 Away=NO;Post(UIApplicationDidBecomeActiveNotification);CHECK(Asked()==4);Live(1);CHECK(Known(1)&&Opens==1);
 // The next song has questions of its own.
 Away=YES;NewSong(2);[Air removeObjectAtIndex:0];HearAll();Live(4);CHECK(Asked()==5&&Known(2));

 // 2b. The answer came but its records got lost: in front again the song is asked for, although the switch has its answer.
 Start(1);Pass(2.2);CHECK(Asked()==1);Silent=YES;Heard=Sent.count;AnswerLast();Live(20);NSUInteger asked=Asked();CHECK(asked<=3&&!TIOMediaNowPlaying());
 Silent=NO;Away=NO;Post(UIApplicationDidBecomeActiveNotification);CHECK(Asked()==asked+1);Live(1);CHECK(Known(1)&&Opens==1);

 // 3. A firmware stage: no question at any time of it, and one that is out is dropped as the stage starts.
 Start(1);OTAStage=1;Live(60);Snap.rate100=50;Snap.elapsed_tick=Tick();Uplink();HearAll();Live(60);CHECK(!Asked()&&!Opens);
 [[TMPlayer new] resumeFromGlasses];CHECK(!Asked());PageUp=NO;Opens=0;
 Start(1);Pass(2.2);CHECK(Asked()==1&&[TIOMediaSwitchStatus()[@"state"] isEqual:@"sending"]);OTAStage=2;CHECK([TIOMediaSwitchStatus()[@"state"] isEqual:@"idle"]);
 Silent=YES;Live(60);CHECK(Asked()==1);

 // 4. The other queries stay in the foreground: the status back-off and the open page's waiting tick.
 AppStarts(YES);Away=NO;SetLink(TIOProtocolLinkUp);FirstSend();Notice();Silent=YES;Status(TD_CAPS_TMG24);Live(1);TIOMediaRefresh();CHECK(TIOMediaSupported()&&Asked()==1);
 Away=YES;Live(200);CHECK(Asked()==1);
 Away=NO;TIOMediaRefresh();Heard=Sent.count;NSUInteger waiting=Asked();CHECK(waiting==2);AnswerLive(TMR_LIVE_WAITING);TIOMediaPageVisible(YES);Away=YES;Live(60);CHECK(Asked()==waiting);TIOMediaPageVisible(NO);

 // 5. The app starts again while the glasses kept their link: they send no set. Without a word of theirs nothing is asked, not even for Music
 // opened on the glasses. Their next state record is enough: one question, and the page opens.
 AppStarts(YES);Plays(7,YES);LinkedUp();[Air removeAllObjects];SetLink(TIOProtocolLinkUp);FirstSend();Notice();Live(30);CHECK(!Asked()&&!TIOMediaSupported());
 TIOMediaAskForSong();CHECK(!Asked());
 Snap.rate100=0;Snap.play=TMN_PLAY_PAUSED;Uplink();HearAll();Live(2);CHECK(Asked()==1&&Known(7)&&!Opens);
 Plays(7,YES);Uplink();HearAll();Live(1);CHECK(Opens==1&&Asked()==1);

 // 6. Music opened on the glasses while they are latched and the phone has no song: one question, and the song comes to the open page.
 AppStarts(YES);Away=NO;SetLink(TIOProtocolLinkUp);FirstSend();Notice();Status(TD_CAPS_TMG24);Live(1);Away=YES;Plays(9,YES);memset(&Up,0,sizeof Up);
 NSUInteger b=Asked();Player=[TMPlayer new];[Player resumeFromGlasses];CHECK(Asked()==b+1&&PageUp);Live(1);CHECK(Known(9));

 // 7. A song keeps to the settings: known, but not opened with "Show on glasses" off or after a close with the back key.
 AppStarts(NO);Plays(1,YES);LinkedUp();Hear(Air[0]);[Air removeObjectAtIndex:0];FirstSend();Notice();HearAll();Live(4);CHECK(Known(1)&&!Opens);
 AppStarts(YES);[d setBool:YES forKey:@"TurboMusicClosedByWearerV1"];Plays(1,YES);LinkedUp();Hear(Air[0]);[Air removeObjectAtIndex:0];FirstSend();Notice();HearAll();Live(4);CHECK(Known(1)&&!Opens);

 // 8. RayNeo lets go of the same glasses and takes them again: the records before its next message count then too.
 Start(0);Live(1);CHECK(Known(1)&&!Asked());SetLink(TIOProtocolLinkDown);Device=nil;SetLink(TIOProtocolLinkUp);LinkedUp();while(Air.count){Hear(Air[0]);[Air removeObjectAtIndex:0];}
 FirstSend();Notice();Live(4);CHECK(Asked()==1&&Known(1));

 // 9. What must not count: another pair's early record, one from before a lost link, and a damaged one. No question, no latch.
 for(int k=0;k<3;k++){
  AppStarts(YES);Plays(1,YES);LinkedUp();NSDictionary *first=Air[0];[Air removeAllObjects];
  if(k==2){NSMutableDictionary *m=[first[@"message"] mutableCopy];NSMutableData *p=[m[@"payload"] mutableCopy];const char *bytes=p.bytes;NSUInteger at=p.length-12;((char *)p.mutableBytes)[at]=bytes[at]=='0'?'1':'0';m[@"payload"]=p;first=@{@"eventType":@"messageReceived",@"message":m};}
  Hear(first);if(k==1){SetLink(TIOProtocolLinkDown);Hear(first);SetLink(TIOProtocolLinkUp);}
  Device=k?Glasses:@"others";Notice();Live(30);CHECK(!Asked()&&!TIOMediaSupported());
 }

 // 10. Another pair, whose first records come before the notice of the change: its song, with a smaller number, takes the first pair's place.
 AppStarts(YES);Plays(50,YES);LinkedUp();SetLink(TIOProtocolLinkUp);FirstSend();Notice();HearAll();Live(1);CHECK(Known(50));
 Glasses=@"others";Device=Glasses;CHECK(!TIOMediaSupported());Plays(3,YES);LinkedUp();HearAll();CHECK([TIOMediaNowPlaying()[@"generation"] isEqual:@3]);Notice();CHECK([TIOMediaNowPlaying()[@"generation"] isEqual:@3]&&TIOMediaSupported());

 [d removePersistentDomainForName:NSProcessInfo.processInfo.processName];
 printf("media-background: PASS (%u checks)\n",Checks);
}return 0;}
