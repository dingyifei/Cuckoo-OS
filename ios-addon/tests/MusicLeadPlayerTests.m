// The lyrics lead in the player (MusicPlayer.m, MusicLead.h): what each packet to the lens says, and what a change of the setting
// asks of the bridge. The bridge below records instead of sending: each OPEN and CLOCK takes the snapshot as the real one does
// (music-lead-packets has the real bridge). lrclib and the cover lookup are recorders too, so nothing reaches the network, and
// the uptime stands still unless a case moves it.
#import "MusicPlayer.h"
#import "MusicBridge.h"
#import "MusicLyrics.h"
#import "MusicCover.h"
#import "CoverLookup.h"
#import "NativeNavigationUI.h"
#import "ExperimentalOTAFlash.h"
#import "MediaSwitch.h"
#import "MediaRemote.h"
#import "TDPhoneBridge.h"
#import "TIOLanguage.h"
#include "MusicLead.h"
#include "music.h"
#import <Security/Security.h>
#import <objc/runtime.h>
#include <stdio.h>
static unsigned Checks,Failed;
#define CHECK(x) do { Checks++; if(!(x)){Failed++;fprintf(stderr,"FAIL line %d: %s\n",__LINE__,#x);} } while(0)

// ---- What MusicPlayer.m reaches for ----------------------------------------------------------------------------------------
NSString *const UIApplicationWillEnterForegroundNotification=@"UIApplicationWillEnterForegroundNotification";
@implementation UIImage
+ (instancetype)imageWithCGImage:(CGImageRef)image{return [self new];}
- (CGImageRef)CGImage{return NULL;}
@end
OSStatus SecItemDelete(CFDictionaryRef query){return errSecItemNotFound;}   // never the host's keychain
NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@0};}
BOOL TNVFileInFlight(void){return NO;}
uint32_t TDGlassesCaps(void){return 0;}
CGImageRef TMCoverThumbnail(NSData *encoded,CGFloat maxPixel){return NULL;}
NSData *TMGrayCover(CGImageRef image){return nil;}
static NSDictionary *Now;
NSNotificationName const TIOMediaDidChangeNotification=@"TIOMediaDidChange";
BOOL TIOMediaSupported(void){return YES;}
void TIOMediaAskForSong(void){}
BOOL TIOMediaSourceAvailable(void){return YES;}
NSDictionary *TIOMediaSwitchStatus(void){return @{@"notUpdating":@NO};}
NSDictionary *TIOMediaNowPlaying(void){return Now;}
NSNotificationName const TIOMediaRemoteDidAnswerNotification=@"TIOMediaRemoteDidAnswer";
BOOL TIOMediaRemoteSend(uint8_t command,uint8_t origin){return NO;}
BOOL TIOMediaRemoteAllows(uint8_t command){return NO;}
NSDictionary *TIOMediaRemoteState(void){return @{@"support":@3,@"busy":@NO};}
static unsigned CoverLookups;
@implementation TMCoverLookup
+ (instancetype)shared{static TMCoverLookup *c;static dispatch_once_t once;dispatch_once(&once,^{c=[self new];});return c;}
- (instancetype)initWithHTTP:(TMHTTP)http region:(NSString *(^)(void))region clock:(NSTimeInterval(^)(void))clock{return [self init];}
- (void)coverForSong:(NSDictionary *)song done:(void(^)(NSData *,NSTimeInterval))done{CoverLookups++;}
- (void)coverForSong:(NSDictionary *)song searches:(BOOL)searches wanted:(BOOL(^)(void))wanted done:(void(^)(NSData *,NSTimeInterval))done{CoverLookups++;}
@end
static unsigned LyricLookups;static void(^Answer)(NSArray *rows,NSString *kind,BOOL failed);   // the lookup that is still out
@implementation TMLyrics
+ (instancetype)shared{static TMLyrics *l;static dispatch_once_t once;dispatch_once(&once,^{l=[self new];});return l;}
- (instancetype)initWithHTTP:(TMHTTP)http{return [self init];}
- (void)lyricsForID:(NSString *)trackID title:(NSString *)title artist:(NSString *)artist album:(NSString *)album durationMs:(uint32_t)durationMs done:(void(^)(NSArray *,NSString *,BOOL))done{LyricLookups++;Answer=[done copy];}
@end
TMGlassesMusic TMGlassesMusicFor(uint32_t caps,BOOL mediaLatched){return TMGlassesMusicPresent;}

// ---- The bridge, recorded --------------------------------------------------------------------------------------------------
static BOOL Active;                          // the page is open on the lens, as the bridge knows it
static unsigned Opens,Reopens,Clocks,Rows;   // what the player asked for
static NSDictionary *Packet;                 // what the last OPEN or CLOCK said
@implementation TMMusicBridge
- (BOOL)active{return Active;}
- (void)openWithCover:(NSData *)cover lyrics:(NSArray *)lyrics{Opens++;Active=YES;Packet=self.snapshot();}
- (void)reopen{Reopens++;Active=YES;Packet=self.snapshot();}
- (void)changed{Clocks++;Packet=self.snapshot();}
- (void)whenAwake:(void(^)(void))then{if(Active)then();}   // a page that is up is lit here
- (void)assetsCover:(NSData *)cover lyrics:(NSArray *)lyrics{Rows+=lyrics.count>0;}
- (void)close{Active=NO;}
- (void)closeForTrip{Active=NO;}
- (BOOL)recover{return YES;}
- (void)pump{}
- (BOOL)consume:(NSDictionary *)event{return NO;}
@end
static uint32_t Sent(void){return [Packet[@"position"] unsignedIntValue];}
typedef struct{unsigned opens,reopens,clocks,rows,lyricLookups,coverLookups;}Asked;
static Asked Count(void){return (Asked){Opens,Reopens,Clocks,Rows,LyricLookups,CoverLookups};}
// Since `from`: this many opens (of either kind) and clocks, and no lookup.
static BOOL Only(Asked from,unsigned opens,unsigned clocks){
 return Opens+Reopens-from.opens-from.reopens==opens&&Clocks-from.clocks==clocks&&LyricLookups==from.lyricLookups&&CoverLookups==from.coverLookups;
}

static NSTimeInterval Uptime=5000;
static void Publish(NSString *title,uint32_t position,uint32_t duration,BOOL playing){
 Now=@{@"title":title,@"artist":@"Artist",@"album":@"Album",@"playing":@(playing),@"progress_ms":@(position),@"duration_ms":@(duration),@"rate":@(playing?1:0)};
 [NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];
}
static NSArray *Synced(void){return @[@{@"ms":@1000,@"text":@"one"},@{@"ms":@5000,@"text":@"two"}];}
static void Land(NSArray *rows,NSString *kind){void(^done)(NSArray *,NSString *,BOOL)=Answer;Answer=nil;if(done)done(rows,kind,NO);else CHECK(!"a lookup is out");}

int main(void){@autoreleasepool{
 NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;NSString *domain=NSProcessInfo.processInfo.processName;
 [defaults removePersistentDomainForName:domain];
 method_setImplementation(class_getInstanceMethod([NSProcessInfo.processInfo class],@selector(systemUptime)),imp_implementationWithBlock(^NSTimeInterval(id info){return Uptime;}));
 TMPlayer *player=[TMPlayer new];TMMusicBridge *bridge=[player valueForKey:@"bridge"];
 [(NSTimer *)[player valueForKey:@"timer"] invalidate];
 player.glasses=YES;   // "Show on glasses"; the empty page goes out
 CHECK(Opens==1&&Sent()==0);

 // The stored setting: nothing stored is the default, 0 is "Off", anything else is held to the steps.
 CHECK(player.lyricsLead==TM_LEAD_DEFAULT_MS);
 for(NSArray *c in @[@[@0,@0],@[@130,@250],@[@750,@750],@[@-5,@0],@[@99999,@3000]]){[defaults setObject:c[0] forKey:TMMusicLyricsLeadKey];CHECK(player.lyricsLead==[c[1] integerValue]);}
 [defaults setObject:@"1000" forKey:TMMusicLyricsLeadKey];CHECK(player.lyricsLead==TM_LEAD_DEFAULT_MS);   // not a number: nothing usable is stored
 [defaults removeObjectForKey:TMMusicLyricsLeadKey];

 // A new song goes out while its lyrics are still looked up. No packet follows the rows, so the OPEN must have the lead already.
 Publish(@"Song A",60000,200000,YES);
 CHECK(Answer!=nil&&Opens==2&&Sent()==60500);
 Asked at=Count();Land(Synced(),@"synced");
 CHECK(Rows==at.rows+1&&Only(at,0,0)&&[player.lyrics isEqual:Synced()]);   // the rows go out as they are

 // A change on the playing song: one clock packet with the new lead. The same value again: nothing.
 at=Count();NSUInteger ticket=[[player valueForKey:@"ticket"] unsignedIntegerValue];
 player.lyricsLead=1250;CHECK(Only(at,0,1)&&Sent()==61250&&[[defaults objectForKey:TMMusicLyricsLeadKey] isEqual:@1250]);
 player.lyricsLead=1250;CHECK(Only(at,0,1));
 player.lyricsLead=0;CHECK(Only(at,0,2)&&Sent()==60000&&[[defaults objectForKey:TMMusicLyricsLeadKey] isEqual:@0]&&player.lyricsLead==0);
 CHECK([[player valueForKey:@"ticket"] unsignedIntegerValue]==ticket&&Rows==at.rows&&[player.lyrics isEqual:Synced()]);

 // Off: the packet says exactly what it said before there was a lead.
 Uptime+=2.25;
 NSDictionary *plain=@{@"title":@"Song A",@"artist":@"Artist",@"position":@62250,@"duration":@200000,@"playing":@YES,@"mode":@0,@"request":@0};
 CHECK([bridge.snapshot() isEqual:plain]);
 // On: the position alone differs, by the lead.
 player.lyricsLead=3000;NSMutableDictionary *led=[plain mutableCopy];led[@"position"]=@65250;CHECK([bridge.snapshot() isEqual:led]);

 // The phone's own time and the check for a clock that ran off never see the lead: at 3 s, more than the 2 s a clock may be off,
 // the feed's next update of the same song is still no drift.
 CHECK(player.position==62.25&&player.duration==200);
 at=Count();Uptime+=4;Publish(@"Song A",66250,200000,YES);CHECK(Only(at,0,0)&&player.position==66.25);
 // A real jump is still seen, and goes out with the lead.
 Publish(@"Song A",90000,200000,YES);CHECK(Only(at,0,1)&&Sent()==93000);

 // A correction under 2 s (TMG28 passes on those over 0.4 s, TMG27 and older only those over 2 s): 400 ms go out at once, 200 ms do not,
 // and two of 200 ms the same way do.
 at=Count();Publish(@"Song A",90400,200000,YES);CHECK(Only(at,0,1)&&Sent()==93400);
 Publish(@"Song A",90600,200000,YES);CHECK(Only(at,0,1));Publish(@"Song A",90800,200000,YES);CHECK(Only(at,0,2)&&Sent()==93800);
 Publish(@"Song A",90000,200000,YES);CHECK(Only(at,0,3)&&Sent()==93000);
 // The regular packet tells the lens a position too: 250 ms, too small to go out at once, go with it, and 450 ms the other way are measured from there.
 at=Count();Publish(@"Song A",90250,200000,YES);CHECK(Only(at,0,0));Uptime+=5;CHECK([bridge.snapshot()[@"position"] isEqual:@98250]);
 Uptime+=2;Publish(@"Song A",96800,200000,YES);CHECK(Only(at,0,1)&&Sent()==99800);

 // Paused: ahead by the lead once, however often the packet is made; a change moves it from the song's own position.
 Publish(@"Song A",90000,200000,NO);CHECK(Sent()==93000);
 Uptime+=30;[bridge changed];[bridge changed];CHECK(Sent()==93000&&player.position==90);
 player.lyricsLead=500;CHECK(Sent()==90500);

 // Closed with the glasses' back key: a new song does not open the page.
 void(^closed)(unsigned)=^(unsigned result){Active=NO;bridge.command(@{@"event":@(TM_VIEW_CLOSED),@"result":@(result),@"request":@6});};
 closed(TM_OK);at=Count();Publish(@"Song A2",1000,200000,YES);CHECK(Opens==at.opens&&Reopens==at.reopens&&[player.song[@"name"] isEqual:@"Song A2"]);
 Publish(@"Song A",90000,200000,NO);CHECK(Opens==at.opens&&Reopens==at.reopens);Land(Synced(),@"synced");
 // Nor is anything asked of the bridge for the lead. Opening Music on the glasses shows the page, with the new lead.
 at=Count();player.lyricsLead=1000;CHECK(Only(at,0,0)&&Sent()==90500);
 bridge.command(@{@"event":@(TM_RESUME),@"request":@7});CHECK(Only(at,1,0)&&Sent()==91000);
 // From then on the next song opens it again. So it does on a page that closed by itself: without a word (folded glasses, a navigation, a
 // start of the app) or with a result that says so.
 Active=NO;at=Count();Publish(@"Song A3",1000,200000,YES);CHECK(Opens==at.opens+1);
 closed(TM_BUSY);at=Count();Publish(@"Song A4",1000,200000,YES);CHECK(Opens==at.opens+1);
 // "Show on glasses" turned on opens the page, and the next song does again.
 closed(TM_OK);at=Count();player.glasses=YES;CHECK(Only(at,1,0));Active=NO;at=Count();Publish(@"Song A5",1000,200000,YES);CHECK(Opens==at.opens+1);

 // A new song that does not play is taken without a packet while the page is closed, and opens it once, where it then is, when it starts to play.
 Active=NO;at=Count();Publish(@"Song A6",3000,200000,NO);CHECK(Opens==at.opens&&Reopens==at.reopens&&[player.song[@"name"] isEqual:@"Song A6"]);
 Publish(@"Song A6",4000,200000,YES);CHECK(Opens==at.opens+1&&Reopens==at.reopens&&Sent()==5000);
 at=Count();Publish(@"Song A6",4000,200000,NO);Publish(@"Song A6",4000,200000,YES);CHECK(Opens==at.opens&&Reopens==at.reopens&&Clocks==at.clocks+2);

 // A song change while a tap on the stepper still waits: the new song opens once, with the lead as it was, and the settled tap
 // is one clock packet after it.
 at=Count();Publish(@"Song B",0,180000,YES);CHECK(Opens==at.opens+1&&Sent()==1000);
 at=Count();player.lyricsLead=1500;CHECK(Only(at,0,1)&&Sent()==1500);
 Land(@[@{@"ms":@2000,@"text":@"only line"}],@"synced");CHECK(Only(at,0,1)&&[bridge.snapshot()[@"position"] isEqual:@1500]);   // one synced line is no note

 // One-row notes (no synced lyrics, instrumental) have nothing to lead: no lead once the note is known, and a change sends nothing.
 for(NSString *kind in @[@"none",@"instrumental"]){
  Publish([@"Note " stringByAppendingString:kind],10000,180000,YES);Land(@[],kind);CHECK(player.lyrics.count==1&&[bridge.snapshot()[@"position"] isEqual:@10000]);
  at=Count();player.lyricsLead=player.lyricsLead==500?750:500;CHECK(Only(at,0,0));
 }

 // Lyrics off: no lead, and a change sends nothing (it is stored). On again: the new OPEN has it.
 Publish(@"Song C",20000,180000,YES);Land(Synced(),@"synced");
 [defaults setBool:NO forKey:@"TurboSpotifyLyricsV1"];at=Count();[player refreshNow];CHECK(Opens==at.opens+1&&Sent()==20000);
 at=Count();player.lyricsLead=2000;CHECK(Only(at,0,0)&&player.lyricsLead==2000);
 [defaults setBool:YES forKey:@"TurboSpotifyLyricsV1"];at=Count();[player refreshNow];CHECK(Opens==at.opens+1&&Sent()==22000);
 Land(Synced(),@"synced");

 // The test bench's demo song: its position is the one the bench asked for.
 CHECK([player benchShowTitle:@"Demo" artist:@"Bench" playing:NO positionMs:5000 durationMs:60000 lyrics:Synced()]&&Sent()==5000);
 at=Count();player.lyricsLead=2500;CHECK(Only(at,0,0)&&[bridge.snapshot()[@"position"] isEqual:@5000]);
 [player benchStop];

 // The largest position a packet may carry, on a song whose length is not known.
 Publish(@"Endless",86399900,0,YES);CHECK(Sent()==TM_LEAD_POSITION_MAX_MS);
 // The lens stops the position at the song's length, so an unknown one goes out as the largest (music-lead shows the lens with both).
 CHECK([Packet[@"duration"] isEqual:@(TM_LEAD_POSITION_MAX_MS)]&&player.duration==0);
 // Without a length and at rate 0 (a stream without an elapsed time) the position stands while the packet says playing: it is the length too,
 // so the lens doesn't count on. A change of the rate alone goes out at once. Paused, the lens doesn't count: the largest length again.
 void(^stream)(BOOL,double,uint32_t)=^(BOOL playing,double rate,uint32_t position){
  Now=@{@"title":@"Stream",@"artist":@"Artist",@"album":@"",@"playing":@(playing),@"progress_ms":@(position),@"duration_ms":@0,@"rate":@(rate)};
  [NSNotificationCenter.defaultCenter postNotificationName:TIOMediaDidChangeNotification object:nil];};
 stream(YES,0,0);CHECK(Sent()==2500&&[Packet[@"duration"] isEqual:@2500]&&[Packet[@"playing"] boolValue]);
 at=Count();stream(YES,1,0);CHECK(Only(at,0,1)&&Sent()==2500&&[Packet[@"duration"] isEqual:@(TM_LEAD_POSITION_MAX_MS)]);
 stream(YES,0,0);CHECK(Only(at,0,2)&&[Packet[@"duration"] isEqual:@2500]);
 stream(NO,0,120000);CHECK(Only(at,0,3)&&Sent()==122500&&[Packet[@"duration"] isEqual:@(TM_LEAD_POSITION_MAX_MS)]);
 Publish(@"Known",1000,180000,YES);CHECK([Packet[@"duration"] isEqual:@180000]);

 // The back key holds over a new start of the app: iOS ends the app in the background and starts it again, and the glasses give the song that
 // plays once more. Music opened on the glasses, "Show on glasses" turned on and a page that closed by itself end it, also for the next start.
 __block TMPlayer *run=player;
 unsigned (^restarted)(void)=^unsigned{
  [NSNotificationCenter.defaultCenter removeObserver:run];Active=NO;Now=nil;run=[TMPlayer new];[(NSTimer *)[run valueForKey:@"timer"] invalidate];
  Asked from=Count();Publish(@"Still playing",30000,180000,YES);return Opens+Reopens-from.opens-from.reopens;};
 void(^lens)(unsigned,unsigned)=^(unsigned event,unsigned result){
  if(event==TM_VIEW_CLOSED)Active=NO;((TMMusicBridge *)[run valueForKey:@"bridge"]).command(@{@"event":@(event),@"result":@(result),@"request":@9});};
 CHECK(restarted()==1);
 lens(TM_VIEW_CLOSED,TM_OK);CHECK(restarted()==0);CHECK(restarted()==0);
 lens(TM_RESUME,TM_OK);CHECK(Active);CHECK(restarted()==1);
 lens(TM_VIEW_CLOSED,TM_OK);run.glasses=YES;CHECK(restarted()==1);
 lens(TM_VIEW_CLOSED,TM_OK);lens(TM_VIEW_CLOSED,TM_BUSY);CHECK(restarted()==1);
 [NSNotificationCenter.defaultCenter removeObserver:run];

 [defaults removePersistentDomainForName:domain];
 if(Failed){fprintf(stderr,"music-lead-player: %u of %u checks failed\n",Failed,Checks);return 1;}
 printf("music-lead-player: PASS (%u checks)\n",Checks);
}return 0;}
