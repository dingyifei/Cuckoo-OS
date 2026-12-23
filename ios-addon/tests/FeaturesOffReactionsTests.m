// What the music code does by itself when the glasses send something. On a host without features none of it may reach the
// glasses, although no page was opened and no starter ran: three senders react to incoming messages alone.
// argv: off | on. The real MediaRuntime.m, MediaRemote.m, MediaSwitch.m, MediaFeed.m, MusicPlayer.m, MusicBridge.m, the file
// transport, TDPhoneBridge.m and ProtocolContext.m, without TIOMediaStart. The messages are handed straight to the readers, so this
// shows the one shared switch (TIOProtocolPlugin) on its own; FeaturesOffHookTests.m shows that the readers are not even called.
// gate: the names are on as on 1.0.37 one day, the starter (Addon.m's own line) runs, the glasses are not known: 0 calls whatever comes, for
// ten minutes. They become known: the starter asks by itself. Their entry goes: silence again. known: known from an earlier run, it asks
// without any tap.
// songs: the same start with "Show on glasses" on, then song records and nothing else: the first song that plays opens the page.
// With features on the same messages must produce the remote question, a lens key and the music file: else this test shows nothing.
#import "FeaturesOffHarness.h"
#import "MusicPlayer.h"
#import "MusicBridge.h"
#import "MediaSwitch.h"
#import "MediaRemote.h"
#import "MusicHTTP.h"
#import "NativeNavigation.h"
#import "MenuLayout.h"
#import "ExperimentalOTAFlash.h"
#import "AppPresence.h"
#import "TDPhoneBridge.h"
#import "TDPhoneUI.h"
#include "media_codec.h"
#include "music.h"

// ---- The app around the music code ------------------------------------------------------------------------------------------
NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@0};}
BOOL TIOAppPresenceAllows(NSInteger state){(void)state;return YES;}
@implementation TIOAppPresence
- (instancetype)initWithCenter:(NSNotificationCenter *)center left:(void(^)(void))left back:(void(^)(void))back{(void)center;(void)left;(void)back;return [super init];}
@end
void TDPDiagConfigure(NSURL *url){(void)url;}
void TDPDiagRecord(NSString *event,NSDictionary *values){(void)event;(void)values;}
BOOL TNVFileInFlight(void){return NO;}
BOOL TNVDecodeReply(NSDictionary *e,TNReply *out){(void)e;(void)out;return NO;}
static uint32_t(^MenuCaps)(void);
void TIOMenuLayoutSetCapsSource(uint32_t(^caps)(void)){MenuCaps=[caps copy];}
UIViewController *TDPhoneController(TDPhoneRun *run,TDRuntimeSession *runtime,BOOL statusOnly){(void)run;(void)runtime;(void)statusOnly;return nil;}
// No request reaches the network: lyrics and covers get an error at once.
TMHTTP TMDefaultHTTP(void){return ^(NSURLRequest *request,TMHTTPDone done){(void)request;done(nil,nil,[NSError errorWithDomain:@"test" code:1 userInfo:nil]);};}

// ---- Virtual time for the media runtime (its timers); the player's own timer runs on the run loop ---------------------------
static double VNow=1000;static NSMutableArray<NSArray *> *Timers;
static void Advance(double seconds){
 double end=VNow+seconds;Spin(0.01);
 for(;;){
  NSUInteger best=NSNotFound;double due=0;
  for(NSUInteger i=0;i<Timers.count;i++){double t=[Timers[i][0]doubleValue];if(t<=end&&(best==NSNotFound||t<due)){best=i;due=t;}}
  if(best==NSNotFound)break;
  dispatch_block_t b=Timers[best][1];[Timers removeObjectAtIndex:best];if(due>VNow)VNow=due;b();Spin(0);
 }
 VNow=end;Spin(0.01);
}

// ---- What the glasses send -----------------------------------------------------------------------------------------------
static void SongPlays(uint32_t generation,BOOL plays){
 TMNRecord records[3]={{0}};
 records[0]=(TMNRecord){.kind=TMN_TRACK,.pages=1,.generation=generation,.duration_ms=200000};records[0].text_pages[0]=1;
 records[1]=(TMNRecord){.kind=TMN_TITLE,.pages=1,.generation=generation,.text={'A'}};
 records[2]=(TMNRecord){.kind=TMN_STATE,.pages=1,.generation=generation,.play=plays?TMN_PLAY_PLAYING:TMN_PLAY_PAUSED,.rate100=plays?100:0};
 for(int i=0;i<3;i++){
  uint8_t raw[32],pb[200];CHECK(tmn_encode(raw,&records[i]));size_t n=tmn_uplink(pb,sizeof pb,raw);CHECK(n);
  NSDictionary *e=@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":Peer,@"payload":[NSData dataWithBytes:pb length:n]}};
  CHECK(TIOMediaIsMessage(e)&&TIOMediaConsume(e));Spin(0.01);
 }
}
static void Song(uint32_t generation){SongPlays(generation,YES);}
static void Put(uint8_t *p,uint32_t v){for(unsigned i=0;i<4;i++)p[i]=(uint8_t)(v>>(8*i));}
static NSUInteger Count(NSString *kind){NSUInteger n=0;for(NSString *c in Calls)n+=[c isEqual:kind];return n;}
static BOOL RemoteIn(NSData *d,TMQCommand *q){uint8_t raw[32];return tms_uncarrier(d.bytes,d.length,raw,false)&&tmq_decode(raw,32,q)&&q->op==TMQ_REMOTE;}
static NSUInteger Remote(uint8_t command){NSUInteger n=0;TMQCommand q;for(NSData *d in Payloads)n+=RemoteIn(d,&q)&&q.command==command;return n;}
// The glasses answer the remote question, if one went out: they take every command.
static void AnswerRemote(void){
 TMQCommand q;BOOL found=NO;for(NSData *d in Payloads)if(RemoteIn(d,&q)){found=YES;break;}if(!found)return;
 TMRReply r={.request=q.request,.op=TMQ_REMOTE,.result=TMR_OK,.live=TMR_LIVE_RUNNING,.command=q.command,.origin=q.origin,.status=0xff,.flags=TMR_RC_FOUND|TMR_RC_LIST,.supported=0x1f};
 uint8_t out[32],wire[74];tmr_encode(out,&r);tms_carrier(wire,out,true);
 CHECK(TIOMediaConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":Peer,@"businessId":@15,@"payload":[NSData dataWithBytes:wire length:74]}}));Spin(0.01);
}
// A key on the glasses' music page (music.h TM_PLAY ... TM_RESUME), glasses awake. With the page up (its file went out) the key
// names that page's session, as the glasses do.
static void LensKey(unsigned event,uint32_t request){
 uint8_t raw[32]={'T','M','A','1',1};raw[5]=event;raw[7]=2;Put(raw+8,1);Put(raw+20,request);
 for(NSUInteger i=0;i<Calls.count;i++)if([Calls[i] isEqual:@"turbo-music.tmu"]){memcpy(raw+8,(const uint8_t *)Payloads[i].bytes+8,8);raw[7]=3;}
 Put(raw+28,tm_crc(raw,28));
 NSMutableString *hex=[NSMutableString new];for(int i=0;i<32;i++)[hex appendFormat:@"%02x",raw[i]];
 NSData *json=[NSJSONSerialization dataWithJSONObject:@{@"cmd":@"turbo_music_v1",@"payload":@{@"value":@0,@"mode":@0,@"data":hex}} options:0 error:nil];
 NSMutableData *pb=[NSMutableData dataWithBytes:(uint8_t[]){8,1,16,6,26} length:5];NSUInteger n=json.length;do{uint8_t v=n&127;n>>=7;if(n)v|=128;[pb appendBytes:&v length:1];}while(n);[pb appendData:json];
 NSDictionary *e=@{@"eventType":@"messageReceived",@"message":@{@"deviceId":Peer,@"businessId":@15,@"payload":pb}};
 CHECK(TMMusicReply(e,NULL)&&TMMusicConsume(e));Spin(0.4);
}

// The lines that start music in the app, cut out of Addon.m by test.py.
static void StartMusic(void){
#include "music_start.inc"
}
// The app was started and nobody touched it: only song records come, no page of the app, no voice turn, no trip, no key.
static void SongsAlone(void){
 Known(YES);StartMusic();StockConnects();Advance(10);Spin(0.6);CHECK(!TMMusicHubFacts()&&!Count(@"turbo-music.tmu"));   // no song: no player
 SongPlays(1,NO);Spin(0.6);CHECK([TMMusicHubFacts() isEqual:@{@"musicPlaying":@NO}]&&!Count(@"turbo-music.tmu"));   // paused: Home knows it, the page stays closed
 SongPlays(2,YES);Spin(0.6);CHECK([TMMusicHubFacts() isEqual:@{@"musicPlaying":@YES}]&&Count(@"turbo-music.tmu")==1);
 TMPacket p;NSData *d=Payloads[[Calls indexOfObject:@"turbo-music.tmu"]];CHECK(tm_decode(d.bytes,d.length,&p)&&p.op==TM_OPEN);
 printf("PASS: a start of the app and song records alone: the first song that plays opens the page (%u checks)\n",Checks);
}
static void Gates(BOOL before){
 if(before)Known(YES);
 StartMusic();StockConnects();Spin(0.05);
 if(!before){
  Song(1);LensKey(TM_RESUME,7);LensKey(TM_NEXT,8);TIOProtocolObserveLink(LinkEvent(NO));Advance(1);StockConnects();Song(2);LensKey(TM_PLAY,9);Advance(600);
  [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];Advance(10);Spin(0.6);
  CHECK(Calls.count==0&&!TIOGlassesOpen()&&!TDGlassesCapsRefresh());Known(YES);
 }
 CHECK(TIOGlassesOpen());Advance(10);CHECK([Calls isEqual:@[@"turbo-diagnostics.tdg"]]);   // the music starter's own question, no tap
 Known(NO);Song(3);LensKey(TM_RESUME,20);Advance(600);Spin(0.6);CHECK(Calls.count==1);
 printf("PASS: gate: the music starter and its readers, %s (%u checks)\n",before?"known before the start":"known later",Checks);
}
int main(int argc,char **argv){@autoreleasepool{
 CHECK(argc==2);BOOL songs=!strcmp(argv[1],"songs");Gate=songs||!strcmp(argv[1],"gate")||!strcmp(argv[1],"known");Features=Gate||!strcmp(argv[1],"on");CHECK(Features||!strcmp(argv[1],"off"));
 // Nothing to clean up in a keychain, and no stored choice of this Mac's test home.
 NSUserDefaults *d=NSUserDefaults.standardUserDefaults;[d setVolatileDomain:@{TMMusicSpotifyCleanedKey:@YES,@"TurboMusicNetEaseCleanedV1":@YES,@"TurboMusicGlassesV1":@(songs),@"TurboSpotifyLyricsV1":@NO,TMMusicCoversKey:@NO} forName:NSArgumentDomain];
 Timers=[NSMutableArray new];TIOMediaSetTimeSource(^double{return VNow;},^(double seconds,dispatch_block_t block){[Timers addObject:@[@(VNow+seconds),[block copy]]];});
 if(songs){SongsAlone();return 0;}
 if(Gate){Gates(!strcmp(argv[1],"known"));return 0;}
 StockConnects();CHECK(Calls.count==0);if(!Features)Known(YES);   // off is the names' doing here, not the gate's
 // 1. Music plays: the first record makes the phone ask whether the glasses take remote commands.
 Song(1);NSUInteger afterSong=Calls.count;AnswerRemote();
 // 2. The lens asks for the music page.
 LensKey(TM_RESUME,7);Spin(0.6);NSUInteger files=Count(@"turbo-music.tmu");
 // 3. Lens keys. 4. The link drops and comes back, the music goes on. 5. Ten minutes pass.
 LensKey(TM_NEXT,8);LensKey(TM_PLAY,9);
 TIOProtocolObserveLink(LinkEvent(NO));Advance(1);StockConnects();Song(2);LensKey(TM_RESUME,10);
 Advance(600);Spin(0.6);
 // 6. A feature asks for the glasses' status (media, lock, battery and the teleprompter hold do).
 BOOL asked=TDGlassesCapsRefresh();Spin(0.1);
 printf("features %s: %lu calls: %s\n",argv[1],(unsigned long)Calls.count,[Calls componentsJoinedByString:@", "].UTF8String);
 if(Features){
  CHECK(afterSong==1&&Remote(TMQ_RC_PROBE)>=1);CHECK(files>=1);CHECK(Remote(TMQ_RC_NEXT)==1);CHECK(asked&&Count(@"turbo-diagnostics.tdg")==1);
 }else{CHECK(Calls.count==0);CHECK(!asked);}
 CHECK(TDDiagnosticsPauseForOTA()==!Features);   // features on: the question is still out; off: nothing holds the wizard back
 printf("PASS: features %s (%u checks)\n",argv[1],Checks);
}return 0;}
