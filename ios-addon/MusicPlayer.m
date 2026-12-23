#import "MusicPlayer.h"
#import "MusicBridge.h"
#import "MusicClock.h"
#import "MusicLead.h"
#import "MusicLyrics.h"
#import "MusicCover.h"
#import "CoverLookup.h"
#import "NativeNavigationUI.h"
#import "NavigationNotice.h"
#import "ExperimentalOTAFlash.h"
#import "TIOLanguage.h"
#import "MediaSwitch.h"
#import "MediaRemote.h"
#import "TDPhoneBridge.h"
#import "AppPresence.h"
#import "music.h"
#import <ImageIO/ImageIO.h>
#import <Security/Security.h>

static void TMPlayerOnMain(void(^block)(void)){if(NSThread.isMainThread)block();else dispatch_async(dispatch_get_main_queue(),block);}
static NSString *TMPlayerString(id value){return [value isKindOfClass:NSString.class]?value:@"";}
static NSTimeInterval TMPlayerUptime(void){return NSProcessInfo.processInfo.systemUptime;}
static NSString *TMPlayerTrackKey(NSDictionary *state){
 NSString *identifier=TMPlayerString(state[@"id"]);if(identifier.length)return identifier;
 // Local tracks can omit id. Their metadata still distinguishes generations.
 return [@[TMPlayerString(state[@"type"]),TMPlayerString(state[@"title"]),TMPlayerString(state[@"artist"]),TMPlayerString(state[@"album"])] componentsJoinedByString:@"\x1f"];
}
// One line of our own in place of lyrics, in the language of the glasses. Its row keeps the key, so that it can be made again (renewOwnLine).
static NSArray *OwnLine(NSString *key){return @[@{@"ms":@0,@"text":TIOGlassesText(key),@"key":key}];}
/* One source of truth: the song on the page is the glasses' AMS feed, the song any app plays on this
 * iPhone (MediaRuntime.m's TIOMediaNowPlaying), or the test bench's demo song. Lyrics come from lrclib (MusicLyrics.h), covers
 * from Apple's iTunes Search (CoverLookup.h), and play, pause, next and previous go to the glasses as TMQ1 op 3 (MediaRemote.h). */
@implementation TMPlayer{
 TMMusicBridge *_bridge;NSTimer *_timer;NSDictionary *_state;NSTimeInterval _fetchedAt;TMClockSample _sample;
 NSString *_trackID;NSUInteger _ticket,_sentTicket;UIImage *_cover;NSData *_gray;NSArray *_lyrics;NSString *_status;
 NSInteger _mode;BOOL _glasses,_panelVisible;uint32_t _request;
 TIOAppPresence *_presence;   // the Music page stays "visible" behind a locked phone and under another app
 BOOL _trip;   // a navigation trip runs (NavigationNotice.h)
 // Track/asset generations (_ticket) and request revisions (_revision) have different lifetimes.
 NSUInteger _revision,_viewRevision,_resumeRevision,_resumeViewRevision;
 BOOL _resumePending,_lyricsEnabled,_coverLoading,_lyricsLoading;
 BOOL _demo;   // the test bench's fake song is up: the feed is not followed
 BOOL _fromGlasses;   // the song on the page is the glasses' feed
 BOOL _closedByWearer;   // closed with the glasses' back key, and not opened again there or with "Show on glasses" since; stored (noteClosed:), iOS ends and starts the app by itself
 BOOL _unshown,_offered;   // the song (or the empty card) has not gone to the glasses yet; it was offered to the page that is up (offerToPage)
 NSDictionary *_held;NSTimeInterval _heldAt;double _heldRate;   // what the page on the glasses still shows while _state is another song or none (beginTrack)
 NSTimeInterval _quietSince;BOOL _resting;   // with "Never": since when the page that is up plays nothing (0: it plays, or no page is up); it may go dark (restQuietPage)
 NSArray *_feedIdentity;BOOL _stateDue;   // _stateDue: the feed has a new song without its own position yet (syncGlassesSource)
 NSUInteger _lyricsRetryTicket;NSTimeInterval _lyricsRetryAt;
 // Album covers for a glasses song (CoverLookup.h): asked once per ticket (AMS sends many updates per song), one retry.
 BOOL _coversEnabled;NSUInteger _coverTriedTicket,_coverRetryTicket;NSTimeInterval _coverRetryAt;
 // TMG25 controls for a glasses song (MediaRemote.h): a phone button's Play or Pause shown before the answer (-1 none), when its
 // answer came; the status line's word for the last command's answer and until when it shows.
 NSInteger _controlPending;BOOL _controlAccepted;NSTimeInterval _controlAcceptedAt;NSString *_controlNote;NSTimeInterval _controlNoteUntil;
#if TIO_UI_PREVIEW
 BOOL _previewControls;   // the preview's glasses song with controls: the feed and the remote link are not consulted
#endif
}
NSString *const TMMusicCoversKey=@"TurboMusicCoversV1";   // Album covers for songs from the glasses (on unless turned off)
NSString *const TMMusicLyricsLeadKey=@"TurboMusicLyricsLeadMsV1";
NSString *const TMMusicSpotifyCleanedKey=@"TurboMusicSpotifyCleanedV1";
NSNotificationName const TMPlayerControlDidChangeNotification=@"TMPlayerControlDidChange";
static NSString *const ClosedKey=@"TurboMusicClosedByWearerV1";
static TMPlayer *Live;   // set once the player exists; the navigation pump asks without creating it
+ (instancetype)shared{static TMPlayer *p;static dispatch_once_t once;dispatch_once(&once,^{p=[self new];Live=p;});return p;}
- (instancetype)init{
 if((self=[super init])){
  NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
  [defaults registerDefaults:@{@"TurboSpotifyLyricsV1":@YES,TMMusicCoversKey:@YES}];
  if(![defaults boolForKey:@"TurboMusicNetEaseCleanedV1"]){
   for(NSString *key in @[@"TurboMusicPlaybackV2",@"TurboMusicLastSongV1",@"TurboMusicLocalHistoryV2",@"TurboMusicLibraryKindV2",@"TurboMusicLibraryQueryV2",@"TurboMusicPageV2",@"TurboMusicAccountIDV2"])[defaults removeObjectForKey:key];
   SecItemDelete((__bridge CFDictionaryRef)@{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,(__bridge id)kSecAttrService:@"TurboIOMusicCookiesV1",(__bridge id)kSecAttrAccount:@"netease"});
   [defaults setBool:YES forKey:@"TurboMusicNetEaseCleanedV1"];
  }
  // What an earlier release's Spotify Web API integration stored: its sign-in (the tokens in the keychain), Client ID and
  // redirect choice are removed once. No token is revoked online; the user can remove the app's access in their Spotify account.
  // Done only when the keychain answers that the item is gone (deleted, or never there): any other status (a locked keychain,
  // say) tries again at the next start. The lyrics switch (TurboSpotifyLyricsV1) is the user's own setting and stays.
  if(![defaults boolForKey:TMMusicSpotifyCleanedKey]){
   for(NSString *key in @[@"TurboSpotifyClientIDV1",@"TurboSpotifyRedirectV1"])[defaults removeObjectForKey:key];
   OSStatus deleted=SecItemDelete((__bridge CFDictionaryRef)@{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,(__bridge id)kSecAttrService:@"TurboIOSpotifyV1",(__bridge id)kSecAttrAccount:@"default"});
   if(deleted==errSecSuccess||deleted==errSecItemNotFound)[defaults setBool:YES forKey:TMMusicSpotifyCleanedKey];
  }
  _controlPending=-1;
  _bridge=[TMMusicBridge new];_bridge.peerFileInFlight=^{return TNVFileInFlight();};
  _bridge.glassesMusic=^TMGlassesMusic{return TMGlassesMusicFor(TDGlassesCaps(),TIOMediaSupported());};_ticket=1;_revision=1;
  _mode=MAX(0,MIN(2,[defaults integerForKey:@"TurboMusicDisplayModeV1"]));
  _glasses=[defaults boolForKey:@"TurboMusicGlassesV1"];_closedByWearer=[defaults boolForKey:ClosedKey];
  _lyricsEnabled=[defaults boolForKey:@"TurboSpotifyLyricsV1"];_coversEnabled=[defaults boolForKey:TMMusicCoversKey];
  __weak typeof(self) weak=self;
  _presence=[[TIOAppPresence alloc]initWithCenter:NSNotificationCenter.defaultCenter left:nil back:^{[weak refreshNow];}];
  _bridge.snapshot=^NSDictionary *{
   TMPlayer *s=weak;if(!s)return @{};
   if(s->_held)return [s heldPage];
   // Asked for only when an OPEN or a CLOCK is made: from here on the lens counts from this position, so the next correction is measured from it.
   s->_sample=(TMClockSample){.playing=s.playing,.position_ms=(uint32_t)(s.position*1000),.duration_ms=[s->_state[@"duration_ms"] unsignedIntValue],.at=TMPlayerUptime()};
   return [s livePage];
  };
  _bridge.command=^(NSDictionary *q){
   TMPlayer *s=weak;if(!s)return;
   unsigned event=[q[@"event"] unsignedIntValue];s->_request=[q[@"request"] unsignedIntValue];if(!s->_resting)[s countQuietAnew];   // a resting page stays one until something opens it (restQuietPage)
   // A page that closes by itself (folded glasses, another page on top) sends no event today; firmware that tells gives another result.
   [s noteClosed:event==TM_VIEW_CLOSED&&[q[@"result"] unsignedIntValue]==TM_OK];
   if(event==TM_VIEW_CLOSED){++s->_viewRevision;s->_resumePending=NO;return;}
   // Where a lens key goes: the test bench's demo song; RESUME opens the page; a song from the glasses (any app) goes back to the
   // glasses as an AMS Remote Command; while the feed only pauses no command can go out, and a note on the phone says so; on the
   // empty page PLAY shows the page again and the other keys do nothing.
   if(s->_demo)[s demoEvent:event];
   else if(event==TM_RESUME)[s resumeFromGlasses];
   else if(s->_fromGlasses)[s glassesKey:event];
   else if([s keepsSong])[s noteNotSent:NO];
   else if(event==TM_PLAY)[s resumeFromGlasses];
   // Even when stock handles the control, acknowledge the request id on the next clock.
   if(event>=TM_PLAY&&event<=TM_PREV&&s->_bridge.active)[s->_bridge changed];
  };
  _timer=[NSTimer scheduledTimerWithTimeInterval:.15 repeats:YES block:^(NSTimer *timer){
   TMPlayer *s=weak;if(!s)return;[s->_bridge pump];
   if(s->_lyricsRetryAt&&s->_lyricsRetryTicket==s->_ticket&&[s ownerTime]>=s->_lyricsRetryAt){
    s->_lyricsRetryAt=0;[s fetchAssets];
   }
   if(s->_coverRetryAt&&s->_coverRetryTicket==s->_ticket&&[s ownerTime]>=s->_coverRetryAt){s->_coverRetryAt=0;[s fetchGlassesCover:YES];}
   // The glasses' song can be waiting for the caps or the switch reply, or for its position; take it once both allow it.
   if(!s->_demo&&(s->_stateDue||(!s->_feedIdentity&&[s feedSong])))[s syncGlassesSource];
   [s restQuietPage];
  }];
  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(foreground:) name:UIApplicationWillEnterForegroundNotification object:nil];
  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(mediaChanged:) name:TIOMediaDidChangeNotification object:nil];
  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(remoteAnswered:) name:TIOMediaRemoteDidAnswerNotification object:nil];
  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(tripChanged:) name:TIONavigationNoticeName object:nil];
 }
 return self;
}
- (NSDictionary *)livePage{
 // Our own words on the glasses' page, here and in place of the lyrics, are in the language of the glasses. One already sent stays until the next song or opening.
 return @{@"title":_state?TMPlayerString(_state[@"title"]):TIOGlassesText(/*i18n:id*/@"music.anyApp.idleTitle"),
          @"artist":_state?TMPlayerString(_state[@"artist"]):TIOGlassesText(/*i18n:id*/@"music.anyApp.idleArtist"),
          @"position":@(self.lensPosition),@"duration":@(self.lensDuration),
          @"playing":@(self.playing),@"mode":@(self.lensMode),@"request":@(_request)};
}
/* The page keeps the song it has until another one, or the empty card, goes to it (showOnGlasses): a clock packet carries a title and an artist
 * too, and those of the next song would stand over the cover and the lyrics of this one. Its clock runs on, as the glasses' own does. */
- (NSDictionary *)heldPage{
 NSMutableDictionary *page=[_held mutableCopy];
 double ms=[_held[@"position"] doubleValue]+MAX(0,TMPlayerUptime()-_heldAt)*1000*_heldRate;
 page[@"position"]=@((uint32_t)MAX(0,MIN([_held[@"duration"] doubleValue],ms)));page[@"mode"]=@(self.lensMode);page[@"request"]=@(_request);
 return page;
}
/* "Never" is for music that plays. A page that has played nothing for 60 s (a paused song, the empty card, a feed that stopped) gets 30 s in its
 * clock packets instead. The glasses count those from the last opening, so the page goes dark at the next packet. A song that plays lights it
 * again (applyGlasses). An opening and a key on a lit page begin the 60 s anew. A knob turn on the dark page lights nothing, so the page still
 * rests, and the next song that plays opens it; a press there is a Resume, which opens it. */
static const NSTimeInterval QuietPage=60;
- (NSInteger)lensMode{return _resting&&!_mode?1:_mode;}
- (void)countQuietAnew{_quietSince=0;_resting=NO;}
- (void)restQuietPage{
 if(_mode||self.playing||!_bridge.active||_bridge.closing){[self countQuietAnew];return;}
 if(!_quietSince)_quietSince=[self ownerTime];
 if(_resting||[self ownerTime]-_quietSince<QuietPage)return;
 _resting=YES;[_bridge changed];
}
- (void)dealloc{[_timer invalidate];[NSNotificationCenter.defaultCenter removeObserver:self];}
- (NSDictionary *)song{
 if(!_state)return nil;
 return @{@"id":TMPlayerString(_state[@"id"]),@"name":TMPlayerString(_state[@"title"]),@"artist":TMPlayerString(_state[@"artist"]),@"album":TMPlayerString(_state[@"album"])};
}
- (NSArray *)lyrics{return _lyrics?:@[];}
- (UIImage *)cover{return _cover;}
- (BOOL)playing{return [_state[@"playing"] boolValue];}
- (double)position{
 if(!_state)return 0;
 // The demo song has no rate: 1 while playing. The glasses' state carries AMS's signed rate.
 double rate=_fromGlasses?[_state[@"rate"] doubleValue]:(self.playing?1:0);
 double milliseconds=[_state[@"progress_ms"] doubleValue]+MAX(0,TMPlayerUptime()-_fetchedAt)*1000*rate;
 double duration=[_state[@"duration_ms"] doubleValue];if(_fromGlasses&&duration<=0)duration=MAX(0,milliseconds);   // AMS can leave the duration unknown
 return MAX(0,MIN(duration,milliseconds))/1000;
}
- (BOOL)glassesSource{return _fromGlasses;}
- (double)duration{return [_state[@"duration_ms"] doubleValue]/1000;}
- (NSString *)status{
 if(_controlNote&&(_fromGlasses||[self keepsSong])&&[self ownerTime]<_controlNoteUntil)return _controlNote;   // the last command's answer, for a few seconds
 if(!_state){
  // The empty page: a firmware stage that blocks it says so. Where the glasses can feed the page: reconnecting while the feed is
  // stopped, else the hint to play something. Glasses that cannot feed it (no media caps, or the switch off) read "Nothing
  // playing", and the Music page's status row, always shown, adds why (MusicUI.m statusText: not connected, a firmware without
  // music from other apps, no status yet, or the switch and feed diagnosis).
  if(_status)return _status;
  if(!TIOMediaSourceAvailable())return TIOText(@"music.nothing");
  return TIOText([TIOMediaSwitchStatus()[@"notUpdating"] boolValue]?@"music.anyApp.reconnecting":@"music.anyApp.idleArtist");
 }
 return _status?:TIOText(@"music.nothing");}
- (NSString *)bridgeStatus{return _bridge.note;}
- (NSInteger)mode{return _mode;}
- (void)setMode:(NSInteger)value{_mode=MAX(0,MIN(2,value));[NSUserDefaults.standardUserDefaults setInteger:_mode forKey:@"TurboMusicDisplayModeV1"];}
- (BOOL)glasses{return _glasses;}
- (void)setGlasses:(BOOL)value{_glasses=value;[self noteClosed:NO];[NSUserDefaults.standardUserDefaults setBool:value forKey:@"TurboMusicGlassesV1"];if(value){[_bridge recover];[self fetchAssets];[self showOnGlasses];}else [self hideGlasses];}
- (void)noteClosed:(BOOL)closed{if(closed==_closedByWearer)return;_closedByWearer=closed;[NSUserDefaults.standardUserDefaults setBool:closed forKey:ClosedKey];}
- (BOOL)panelVisible{return _panelVisible;}
- (void)setPanelVisible:(BOOL)value{_panelVisible=value;if(value)[self refreshNow];}
- (BOOL)covers{return [NSUserDefaults.standardUserDefaults boolForKey:TMMusicCoversKey];}
/* Lyrics lead (MusicLead.h). A change on the playing song is one clock packet: no new generation, so the cover stays, the rows are
 * not sent again and a sleeping lens stays dark. With the page closed, or on a song the lead does not move, nothing is sent; the
 * next packet has the new lead. */
- (NSInteger)lyricsLead{
 id stored=[NSUserDefaults.standardUserDefaults objectForKey:TMMusicLyricsLeadKey];BOOL number=[stored isKindOfClass:NSNumber.class];
 return TMLeadRead(number,number?[stored longLongValue]:0);
}
- (void)setLyricsLead:(NSInteger)value{
 NSInteger before=self.lyricsLead,lead=TMLeadRead(true,value);
 [NSUserDefaults.standardUserDefaults setInteger:lead forKey:TMMusicLyricsLeadKey];
 if(lead!=before&&self.leadsLyrics&&_bridge.active)[_bridge changed];
}
/* Whether the lead moves the song on the page: a song from the glasses' feed with lyrics on, not the demo song. A note ("No synced
 * lyrics") is one row at 0 ms and has nothing to lead. A song whose rows are still looked up has the lead already: no clock packet
 * follows the rows, so they would run late until the next one, up to 20 s. */
- (BOOL)leadsLyrics{
 return _fromGlasses&&!_demo&&_lyricsEnabled&&(_lyrics.count!=1||[_lyrics[0][@"ms"] unsignedIntValue]>0);
}
// The position as the lens gets it, in OPEN and CLOCK alike. Only the bridge's snapshot reads it: the phone's page, the keys and the
// check for a clock that ran off (TMClockDrifted) go by self.position, the song's own.
- (uint32_t)lensPosition{return TMLeadPosition((uint32_t)(self.position*1000),self.leadsLyrics?(uint32_t)self.lyricsLead:0);}
// A song without a length that plays at rate 0: a stream that gives no elapsed time either (media_parse.c tmp_apply). Its position stands.
static BOOL Standing(NSDictionary *song){return [song[@"playing"] boolValue]&&![song[@"duration_ms"] unsignedIntValue]&&[song[@"rate"] doubleValue]==0;}
// The length as the lens gets it. The lens draws no length; it only stops the position there (music.c tm_position). A song whose app
// gives no length (0) would stand at 0 for good and its lyrics with it, so it gets the largest length a packet may carry. While its position
// stands, the length is that position: the lens counts on from every packet that says playing, and would run ahead and jump back.
- (uint32_t)lensDuration{
 uint32_t ms=(uint32_t)(self.duration*1000);if(!_fromGlasses||ms)return ms;
 return Standing(_state)?self.lensPosition:TM_LEAD_POSITION_MAX_MS;
}
- (void)setCovers:(BOOL)value{[NSUserDefaults.standardUserDefaults setBool:value forKey:TMMusicCoversKey];[self syncCoverPreference];}
- (NSArray *)idleLyrics{return OwnLine(/*i18n:id*/@"music.anyApp.idleArtist");}
// A line of our own that is not in the language of the glasses any more is made again and counts as not sent: the bridge opens a page again with
// the lines it has.
- (void)renewOwnLine{NSString *key=_lyrics.firstObject[@"key"];if(key&&![_lyrics isEqual:OwnLine(key)]){_lyrics=OwnLine(key);_sentTicket=0;}}
- (void)invalidateRequests{
 ++_revision;_resumePending=NO;_coverLoading=_lyricsLoading=NO;
}
- (void)foreground:(NSNotification *)notification{__weak typeof(self) weak=self;TMPlayerOnMain(^{[weak refreshNow];});}
- (void)syncLyricsPreference{
 BOOL enabled=[NSUserDefaults.standardUserDefaults boolForKey:@"TurboSpotifyLyricsV1"];if(enabled==_lyricsEnabled)return;
 _lyricsEnabled=enabled;[self invalidateRequests];++_ticket;_lyrics=nil;
 // The bridge accepts each asset only once per generation, so replacing a
 // previously sent lyric asset requires a new generation even on the same track.
 if(_state)[self fetchAssets];else _lyrics=[self idleLyrics];
 [self renewPage];
}
/* Album covers on or off. The empty page and the demo song are not affected. On: the playing glasses song is looked
 * up now, and a cover found joins the generation already on the lens (one cover per generation, MusicBridge.m). Off with a
 * glasses cover shown: the lens keeps a cover for its whole generation, so a new one goes out without it, as the lyrics
 * switch does. A lookup still out stops before its next request (the lookup asks the player whether it is still wanted),
 * and an answer already on its way is dropped when it arrives. */
- (void)syncCoverPreference{
 BOOL enabled=[NSUserDefaults.standardUserDefaults boolForKey:TMMusicCoversKey];if(enabled==_coversEnabled)return;
 _coversEnabled=enabled;if(!_fromGlasses||!_state||_demo)return;
 if(enabled){[self fetchGlassesCover:YES];return;}
 if(!_cover)return;
 [self invalidateRequests];++_ticket;_cover=nil;_gray=nil;[self fetchAssets];
 [self renewPage];
}
// The page follows the glasses' feed. A RESUME waiting is answered here (finishResume) when the song did not change.
- (void)refreshNow{
 [self syncLyricsPreference];[self syncCoverPreference];
 [self syncGlassesSource];[self finishResume];
}
- (void)resumeFromGlasses{
 TIOMediaAskForSong();   // the page opens now, and the song comes to it
 [self syncLyricsPreference];_resumePending=YES;_resumeRevision=_revision;_resumeViewRevision=++_viewRevision;
 [self refreshNow];
}
- (BOOL)finishResume{
 if(!_resumePending)return NO;_resumePending=NO;
 if(_resumeRevision!=_revision||_resumeViewRevision!=_viewRevision)return NO;
 _glasses=YES;[NSUserDefaults.standardUserDefaults setBool:YES forKey:@"TurboMusicGlassesV1"];[self fetchAssets];
 if([self keepsSong]&&![TIOOTAFlashStatus()[@"stage"] unsignedIntegerValue]){[self countQuietAnew];[_bridge reopen];}   // the page lights up again with the song that it has
 else [self showOnGlasses];
 return YES;
}
- (NSTimeInterval)ownerTime{return TMPlayerUptime();}
static NSString *Trim(id v){return [TMPlayerString(v) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];}
- (NSDictionary *)feedSong{
 NSDictionary *g=TIOMediaSourceAvailable()?TIOMediaNowPlaying():nil;
 return Trim(g[@"title"]).length?g:nil;
}
- (void)beginTrack:(NSString *)key{
 if(_bridge.active&&!_held){_held=[self livePage];_heldAt=TMPlayerUptime();_heldRate=_fromGlasses?[_state[@"rate"] doubleValue]:(self.playing?1:0);}
 ++_ticket;_trackID=[key copy];_cover=nil;_gray=nil;_lyrics=nil;_coverLoading=_lyricsLoading=NO;_unshown=YES;_offered=NO;
}
// Comes on the main thread at a trip's start, before the page is asked to close, at its end and while its numbers change.
- (void)tripChanged:(NSNotification *)notification{_trip=[notification.userInfo[TIONavigationNoticeRunning] boolValue];}
/* Whether a song change may bring the page up by itself. Not during a trip: the route cannot start while the music page is up, so a
 * song that opened it while the route was away (a lost link, the second between the trip's CLOSE and its START) kept the route away.
 * A page that is up (Resume on the glasses, the switch on the phone) follows the songs; one that is being closed stays closed. */
- (BOOL)songMayOpen{return !_trip||(_bridge.active&&!_bridge.closing);}
/* A song that does not play, and the empty card, never open the page and never light a dark one: the glasses give their last song again as
 * paused after every reconnect. They go to a page that the glasses say is up and lit, asked once per song. Otherwise the song stays unshown
 * and opens the page when it starts to play (applyGlasses). A press on a dark page is a Resume and shows them (resumeFromGlasses). */
- (void)offerToPage{
 if(!_unshown||_offered||!_glasses||!_bridge.active||_bridge.closing)return;
 _offered=YES;__weak typeof(self) weak=self;
 [_bridge whenAwake:^{TMPlayer *s=weak;if(s&&s->_unshown&&s->_glasses&&!s->_demo)[s showOnGlasses];}];
}
// The page that is up needs what it shows again, with or without lyrics or cover (a switch on the phone).
- (void)renewPage{
 if(!_bridge.active)return;
 if(self.playing||_demo){[self showOnGlasses];return;}
 if(!_state&&![self nothingPlays])return;   // a feed that only pauses: the page keeps its song
 _unshown=YES;_offered=NO;[self offerToPage];
}
/* The glasses said that nothing plays. No song is not enough for that: a lost link and a feed that only pauses give none either, and the page
 * keeps what it has then (heldPage). */
- (BOOL)nothingPlays{return TIOMediaSourceAvailable()&&(TIOMediaNowPlaying()||[TIOMediaSwitchStatus()[@"noSong"] boolValue]);}
/* The feed only pauses under a page that is up: the page still has its song, and the empty card must not take its place. With the page closed
 * there is nothing to keep, and an old song would come up. */
- (BOOL)keepsSong{return _held&&_bridge.active&&![self nothingPlays];}
- (void)applyIdle{
 if(_state){[self beginTrack:nil];_controlNote=nil;}   // an earlier command's answer goes with its song
 _fromGlasses=NO;_state=nil;_sample=(TMClockSample){.at=TMPlayerUptime()};_fetchedAt=_sample.at;if(!_lyrics)_lyrics=[self idleLyrics];[self renewOwnLine];_status=nil;
 if(![self finishResume]&&[self nothingPlays])[self offerToPage];
}
// The feed's song owns the page. With none (no song, a stopped feed, glasses that cannot feed it) the page is empty.
- (void)chooseOwner{
 if(_demo)return;
 NSDictionary *g=[self feedSong];
 if(g)[self applyGlasses:g];else [self applyIdle];
}
/* Keep the asset slot free on the first failure: the bridge accepts lyrics only once per generation. */
- (BOOL)scheduleLyricsRetry{
 if(_lyricsRetryTicket==_ticket)return NO;
 _lyricsRetryTicket=_ticket;_lyricsRetryAt=[self ownerTime]+20;return YES;
}
- (BOOL)lyricsRetryPending{return _lyricsRetryAt&&_lyricsRetryTicket==_ticket;}
/* Whether anybody can see the song's lyrics and cover: "Show on glasses" is on, the page on the glasses is up, or the Music page is on
 * this phone's screen, so not while the app is in the background. Without that no other service is asked about the song. What makes it true asks
 * then (setGlasses:, finishResume, setPanelVisible:, _presence). */
- (BOOL)shown{return _glasses||(_panelVisible&&!_presence.away)||_bridge.active;}
- (void)fetchAssets{
 if(_fromGlasses){[self fetchGlassesLyrics];[self fetchGlassesCover:NO];}
}
// ---- The glasses' feed (music from any app, TMG24 and later) ----------------------------------------------------------
- (void)mediaChanged:(NSNotification *)notification{__weak typeof(self) weak=self;TMPlayerOnMain(^{[weak syncGlassesSource];});}
// Takes the glasses' complete track and latest state into _state: a new track gets a new ticket, lyrics through lrclib and a
// cover through the album-cover lookup; the same track with a drifted clock re-sends the clock. With no song the page is empty.
- (void)syncGlassesSource{
 if(_demo)return;
#if TIO_UI_PREVIEW
 if(_previewControls)return;
#endif
 NSDictionary *g=[self feedSong];
 // A new song comes a moment before its position. Taken at once it would open the page at the old song's position, and the packet that
 // puts that right would go ahead of the lyrics (MusicBridge.m pump). So the page keeps the old song until the position is there.
 _stateDue=[g[@"stateDue"] boolValue];if(_stateDue)return;
 _feedIdentity=g?@[g[@"title"],g[@"artist"],g[@"album"],g[@"duration_ms"],g[@"playing"]]:nil;   // the timer's "a song is waiting" check
 [self chooseOwner];
}
- (void)applyGlasses:(NSDictionary *)now{
 NSTimeInterval at=TMPlayerUptime();
 BOOL playing=[now[@"playing"] boolValue];uint32_t position=(uint32_t)MIN(86400000.0,[now[@"progress_ms"] doubleValue]),duration=[now[@"duration_ms"] unsignedIntValue];
 NSDictionary *state=@{@"id":@"",@"type":@"glasses",@"title":now[@"title"],@"artist":now[@"artist"],@"album":now[@"album"],
                       @"playing":@(playing),@"progress_ms":@(position),@"duration_ms":@(duration),@"rate":now[@"rate"],@"truncated":now[@"truncated"]?:@0};
 TMClockSample cur={.playing=playing,.position_ms=position,.duration_ms=duration,.at=at};
 NSString *track=[@"glasses:" stringByAppendingString:TMPlayerTrackKey(state)];
 uint32_t oldDuration=[_state[@"duration_ms"] unsignedIntValue];BOOL refined=duration!=oldDuration;
 BOOL changed=![track isEqual:_trackID]||(refined&&(!oldDuration||fabs((double)duration-oldDuration)>2000));
 BOOL starts=playing&&(changed||!self.playing);
 BOOL drifted=refined||Standing(state)!=Standing(_state)||TMClockDrifted(_sample,cur);
 if(changed)[self beginTrack:track];
 // _sample is the clock the lens was last told, not the last one seen: several corrections too small to send add up until they are sent.
 if(changed||drifted)_sample=cur;
 _fromGlasses=YES;_state=state;_fetchedAt=at;_status=playing?TIOText(@"music.status.playing"):TIOText(@"music.status.paused");
 [self fetchGlassesLyrics];
 // A duration refined by 2 s or less keeps the ticket. With no cover, no lookup out and no retry waiting, the cached search is
 // picked again with it (no search request goes out), since the rule's 2 s window may now take a candidate. An artwork that
 // already failed for this song is not asked again (CoverLookup.h).
 if(!changed&&refined&&duration&&!_cover&&!_coverLoading&&_coverTriedTicket==_ticket&&!(_coverRetryAt&&_coverRetryTicket==_ticket))
  [self fetchGlassesCover:YES searches:NO];
 else [self fetchGlassesCover:NO];
 [self finishResume];   // shows the song, so it is not unshown any more
 if(starts&&(_unshown||(_resting&&_bridge.active))&&_glasses&&!_closedByWearer&&[self songMayOpen]){[self showOnGlasses];return;}
 if(!changed&&drifted&&!_held)[_bridge changed];
 if(!playing)[self offerToPage];
}
// The lrclib path with the glasses' title, artist, album and duration.
- (void)fetchGlassesLyrics{
 if(!_state||!_fromGlasses||_lyrics.count||_lyricsLoading||self.lyricsRetryPending||!self.shown)return;
 if(!_lyricsEnabled){_lyrics=OwnLine(/*i18n:id*/@"music.lyrics.off");if(_sentTicket==_ticket)[_bridge assetsCover:nil lyrics:_lyrics];return;}
 _lyricsLoading=YES;NSUInteger ticket=_ticket,revision=_revision;NSDictionary *state=_state;__weak typeof(self) weak=self;
 NSString *cacheKey=[NSString stringWithFormat:@"glasses:%@|%@|%ld",state[@"title"],state[@"artist"],lround([state[@"duration_ms"] doubleValue]/1000)];
 [TMLyrics.shared lyricsForID:cacheKey title:TMPlayerString(state[@"title"]) artist:TMPlayerString(state[@"artist"]) album:TMPlayerString(state[@"album"]) durationMs:[state[@"duration_ms"] unsignedIntValue] done:^(NSArray *rows,NSString *kind,BOOL failed){TMPlayerOnMain(^{
  TMPlayer *s=weak;if(!s||ticket!=s->_ticket||revision!=s->_revision||!s->_fromGlasses)return;s->_lyricsLoading=NO;
  if(failed&&[s scheduleLyricsRetry])return;
  if(!failed&&[kind isEqual:@"synced"]&&rows.count)s->_lyrics=[rows copy];
  else s->_lyrics=OwnLine(failed?/*i18n:id*/@"music.lyrics.error":[kind isEqual:@"instrumental"]?/*i18n:id*/@"music.lyrics.instrumental":/*i18n:id*/@"music.lyrics.none");
  if(s->_sentTicket==s->_ticket)[s->_bridge assetsCover:nil lyrics:s->_lyrics];
 });}];
}
// The album cover for a glasses song (AMS has none): Apple's iTunes Search through CoverLookup.h, which sends only the title
// and artist. Asked once per ticket, since AMS sends many updates per song; retry:YES is the one retry a failure allows
// (after the lookup's retryAfter) or the setting turned on. Nothing for the demo song or with the setting off. The thumbnail
// and the lens's 144x144 gray come from MusicCover.h; a cover for a ticket already on the lens goes as that generation's late
// cover, once (MusicBridge.m).
- (void)fetchGlassesCover:(BOOL)retry{[self fetchGlassesCover:retry searches:YES];}
// searches:NO picks from the cached search only (a duration refined on the same ticket): no search request goes out.
- (void)fetchGlassesCover:(BOOL)retry searches:(BOOL)searches{
 if(!_state||!_fromGlasses||_demo||!_coversEnabled||_cover||_coverLoading||(_coverTriedTicket==_ticket&&!retry))return;
 if(!self.shown){if(retry&&searches)_coverTriedTicket=0;return;}   // a retry that was due: made when somebody can see the cover
 _coverTriedTicket=_ticket;_coverLoading=YES;NSUInteger ticket=_ticket,revision=_revision;NSDictionary *state=_state;__weak typeof(self) weak=self;
 NSDictionary *song=@{@"title":TMPlayerString(state[@"title"]),@"artist":TMPlayerString(state[@"artist"]),@"album":TMPlayerString(state[@"album"]),
                      @"duration_ms":state[@"duration_ms"]?:@0,@"truncated":state[@"truncated"]?:@0};
 // Asked by the lookup before each request it would send (the second storefront, the artwork): Album covers turned off, a new
 // track or another source stops it there.
 BOOL(^wanted)(void)=^BOOL{TMPlayer *s=weak;return s&&ticket==s->_ticket&&revision==s->_revision&&s->_fromGlasses&&s->_coversEnabled;};
 [TMCoverLookup.shared coverForSong:song searches:searches wanted:wanted done:^(NSData *image,NSTimeInterval retryAfter){TMPlayerOnMain(^{
  TMPlayer *s=weak;if(!s||ticket!=s->_ticket||revision!=s->_revision||!s->_fromGlasses)return;
  s->_coverLoading=NO;
  if(!image){if(retryAfter>0&&s->_coverRetryTicket!=ticket){s->_coverRetryTicket=ticket;s->_coverRetryAt=[s ownerTime]+retryAfter;}return;}
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
   CGImageRef thumbnail=TMCoverThumbnail(image,360);NSData *gray=thumbnail?TMGrayCover(thumbnail):nil;
   dispatch_async(dispatch_get_main_queue(),^{
    TMPlayer *current=weak;
    if(current&&ticket==current->_ticket&&revision==current->_revision&&current->_fromGlasses&&current->_coversEnabled&&!current->_cover&&thumbnail&&gray.length==TM_COVER_BYTES){
     current->_cover=[UIImage imageWithCGImage:thumbnail];current->_gray=gray;
     if(current->_sentTicket==current->_ticket)[current->_bridge assetsCover:gray lyrics:nil];
    }
    if(thumbnail)CGImageRelease(thumbnail);
   });
  });
 });}];
}
/* TMG25 controls: a lens key on a song from the glasses goes to the glasses as TMQ1 op 3 with origin lens (MediaRemote.h),
 * which write it to the iPhone as an AMS Remote Command for whatever app plays. The lens picked PLAY or PAUSE by the page's
 * playing flag, so they go as Play and Pause, never Toggle; NEXT and PREV as Next and Previous. The glasses already showed the
 * press (TMG25 lens feedback). Glasses that do not take op 3 (TMG24 and older: no answer to the probe) are sent nothing, and a
 * command still out sends nothing more: the key is acknowledged, the page shows a 3 s note (busy, or controls not ready), and
 * on "no controls" the runtime asks the list again (MediaRuntime.m TIOMediaRemoteSend: a probe, never the key). */
- (void)glassesKey:(unsigned)event{
 uint8_t command=event==TM_PLAY?TMQ_RC_PLAY:event==TM_PAUSE?TMQ_RC_PAUSE:event==TM_NEXT?TMQ_RC_NEXT:event==TM_PREV?TMQ_RC_PREVIOUS:TMQ_RC_PROBE;
 if(command==TMQ_RC_PROBE||TIOMediaRemoteSend(command,TMQ_FROM_LENS))return;
 // Not sent (a command still out, or no controls yet): a short note on the page, since the lens already showed the press.
 [self noteNotSent:[TIOMediaRemoteState()[@"busy"] boolValue]];
}
- (void)noteNotSent:(BOOL)busy{
 _controlNote=TIOText(busy?@"music.control.busy":@"music.control.notReady");_controlNoteUntil=[self ownerTime]+3;[self controlChanged:nil];
}
/* TMG25 controls, the phone side of a glasses song. A phone button asks the remote link for
 * op 3 with origin phone. Play and Pause flip the row's symbol at once (shownPlaying); the song's own state, which goes to the
 * lens, is never changed ahead of the glasses' answer, so the lens shows a phone button only when the iPhone accepted it. The
 * answer (TIOMediaRemoteDidAnswerNotification, a lens key's too) sets the status line: the words Playing, Paused, Next,
 * Previous when the iPhone accepted the command, else what kept it from acting. A refused Play or Pause rolls the symbol back.
 * VoiceOver hears a phone button's Next or Previous and every answer that did not act. */
- (BOOL)glassesControls{
#if TIO_UI_PREVIEW
 if(_previewControls)return YES;
#endif
 return _fromGlasses&&!_demo&&[TIOMediaRemoteState()[@"support"] integerValue]==TIOMediaRemoteYes;
}
- (uint8_t)commandFor:(NSInteger)which{return which<0?TMQ_RC_PREVIOUS:which>0?TMQ_RC_NEXT:self.shownPlaying?TMQ_RC_PAUSE:TMQ_RC_PLAY;}
- (BOOL)controlEnabled:(NSInteger)which{
 if(!_fromGlasses||_demo)return NO;
#if TIO_UI_PREVIEW
 if(_previewControls)return YES;
#endif
 return self.glassesControls&&![TIOMediaRemoteState()[@"busy"] boolValue]&&TIOMediaRemoteAllows([self commandFor:which]);
}
- (BOOL)shownPlaying{
 BOOL playing=self.playing;
 if(_controlPending<0||!_fromGlasses)return playing;
 BOOL want=_controlPending==TMQ_RC_PLAY;
 // Accepted: the symbol stays until the song follows, or 3 s (the app may ignore an accepted command: the song is the truth).
 if(_controlAccepted&&(playing==want||[self ownerTime]-_controlAcceptedAt>=3)){_controlPending=-1;return playing;}
 return want;
}
- (void)controlChanged:(NSString *)announce{
 [NSNotificationCenter.defaultCenter postNotificationName:TMPlayerControlDidChangeNotification object:self userInfo:announce.length?@{@"announce":announce}:nil];
}
- (void)glassesCommand:(uint8_t)command{
 if(!TIOMediaRemoteSend(command,TMQ_FROM_PHONE))return;   // not taken: the row was stale (a command out, no controls); a refused send answers NotSent
 _controlPending=command==TMQ_RC_PLAY||command==TMQ_RC_PAUSE?command:-1;_controlAccepted=NO;_controlNote=nil;
 [self controlChanged:nil];
}
- (void)remoteAnswered:(NSNotification *)notification{
 NSDictionary *last=notification.userInfo;TIOMediaRemoteOutcome outcome=(TIOMediaRemoteOutcome)[last[@"outcome"] integerValue];
 if(outcome==TIOMediaRemotePending)return;
 unsigned command=[last[@"command"] unsignedIntValue];BOOL phone=[last[@"origin"] unsignedIntValue]==TMQ_FROM_PHONE;
 // A knob turn on an app that has no next or previous but a skip (a podcast, a video): the glasses wrote nothing to the iPhone and sent
 // the app's list with their answer, so the turn goes out as the skip instead.
 if(outcome==TIOMediaRemoteUnsupported&&!phone&&(command==TMQ_RC_NEXT||command==TMQ_RC_PREVIOUS)){
  uint8_t skip=command==TMQ_RC_NEXT?TIOMediaRemoteSkipForward:TIOMediaRemoteSkipBackward;
  if(TIOMediaRemoteAllows(skip)&&TIOMediaRemoteSend(skip,TMQ_FROM_LENS))return;
 }
 NSString *word=command==TMQ_RC_PLAY?TIOText(@"music.status.playing"):command==TMQ_RC_PAUSE?TIOText(@"music.status.paused"):
               command==TMQ_RC_NEXT||command==TIOMediaRemoteSkipForward?TIOText(@"music.next"):TIOText(@"music.prev");
 NSString *note=outcome==TIOMediaRemoteOK?word:outcome==TIOMediaRemoteNoAnswer?TIOText(@"music.control.noAnswer"):
               outcome==TIOMediaRemoteFailed?[TIOText(@"music.control.failed") stringByReplacingOccurrencesOfString:@"%@" withString:[NSString stringWithFormat:@"0x%02x",[last[@"status"] unsignedIntValue]]]:outcome==TIOMediaRemoteUnsupported?TIOText(@"music.control.unsupported"):
               outcome==TIOMediaRemoteBusy?TIOText(@"music.control.busy"):outcome==TIOMediaRemoteStale?TIOText(@"music.control.stale"):outcome==TIOMediaRemoteNotReady?TIOText(@"music.control.notReady"):TIOText(@"music.control.notSent");
 _controlNote=note;_controlNoteUntil=[self ownerTime]+(outcome==TIOMediaRemoteOK?3:10);
 if(phone&&_controlPending>=0&&(unsigned)_controlPending==command){
  if(outcome==TIOMediaRemoteOK){_controlAccepted=YES;_controlAcceptedAt=[self ownerTime];}else _controlPending=-1;   // not done: rolled back
 }
 BOOL announce=phone&&(outcome!=TIOMediaRemoteOK||command==TMQ_RC_NEXT||command==TMQ_RC_PREVIOUS);
 [self controlChanged:announce?note:nil];
}
- (void)optimisticPlaying:(BOOL)value{   // the demo song's play and pause (the test bench)
 if(!_state)return;
 NSTimeInterval now=TMPlayerUptime();uint32_t position=(uint32_t)(self.position*1000);
 TMClockSample cur={.playing=value,.position_ms=position,.duration_ms=[_state[@"duration_ms"] unsignedIntValue],.at=now};BOOL drifted=TMClockDrifted(_sample,cur);
 NSMutableDictionary *state=[_state mutableCopy];state[@"playing"]=@(value);state[@"progress_ms"]=@(position);
 _state=state;_fetchedAt=now;_sample=cur;_status=value?TIOText(@"music.status.playing"):TIOText(@"music.status.paused");
 if(drifted)[_bridge changed];
}
// The Music page's controls row: a glasses song only, as TMQ1 op 3 with origin phone (glassesCommand). Nothing else plays.
- (void)play:(BOOL)value{
 if(_fromGlasses&&!_demo)[self glassesCommand:value?TMQ_RC_PLAY:TMQ_RC_PAUSE];
}
- (void)step:(NSInteger)delta{
 if(delta&&_fromGlasses&&!_demo)[self glassesCommand:delta>0?TMQ_RC_NEXT:TMQ_RC_PREVIOUS];
}
- (void)pressControl:(NSInteger)which{
 if(which==0)[self play:!self.shownPlaying];   // explicit Play or Pause by what the row shows, never a toggle
 else if(which==-1||which==1)[self step:which];
}
- (void)showOnGlasses{
 // A navigation session no longer blocks music: the glasses answer OPEN with BUSY while the nav page is on screen (the bridge
 // goes quiet and the glasses' Resume reopens), and the file link is shared packet by packet. Only a firmware stage blocks.
 if([TIOOTAFlashStatus()[@"stage"] unsignedIntegerValue]){_status=TIOText(@"music.status.blocked");return;}
 if(!_state){
  // The empty page's card: "Music / Play something on your iPhone", no cover.
  _cover=nil;_gray=nil;if(!_lyrics)_lyrics=[self idleLyrics];
 }
 [self renewOwnLine];_held=nil;[self countQuietAnew];
 if(_sentTicket==_ticket)[_bridge reopen];else{_sentTicket=_ticket;[_bridge openWithCover:_gray lyrics:_lyrics];if(!_bridge.active)_sentTicket=0;}
 _unshown=!_bridge.active;   // a failed bridge took nothing
}
- (BOOL)benchActive{return _demo;}
- (BOOL)benchShowTitle:(NSString *)title artist:(NSString *)artist playing:(BOOL)playing positionMs:(uint32_t)position durationMs:(uint32_t)duration lyrics:(NSArray *)lyrics{
 if([TIOOTAFlashStatus()[@"stage"] unsignedIntegerValue]){_status=TIOText(@"music.status.blocked");return NO;}
 NSTimeInterval now=TMPlayerUptime();
 [self invalidateRequests];++_ticket;++_viewRevision;_demo=YES;_fromGlasses=NO;
 NSDictionary *state=@{@"id":@"turbo-bench-demo",@"type":@"track",@"title":TMPlayerString(title),@"artist":TMPlayerString(artist),@"album":@"",
                       @"playing":@(playing),@"progress_ms":@(position),@"duration_ms":@(duration)};
 _state=state;_trackID=TMPlayerTrackKey(state);_fetchedAt=now;
 _sample=(TMClockSample){.playing=playing,.position_ms=position,.duration_ms=duration,.at=now};
 _cover=nil;_gray=nil;_coverLoading=_lyricsLoading=NO;_lyrics=lyrics.count?[lyrics copy]:[self idleLyrics];
 _status=TIOText(@"music.status.demo");
 _held=nil;[self countQuietAnew];_sentTicket=_ticket;[_bridge openWithCover:nil lyrics:_lyrics];if(!_bridge.active)_sentTicket=0;
 return _bridge.active;
}
- (void)benchStop{
 if(!_demo)return;
 _demo=NO;++_ticket;++_viewRevision;_resumePending=NO;_sentTicket=0;_fromGlasses=NO;_feedIdentity=nil;
 _state=nil;_trackID=nil;_cover=nil;_gray=nil;_lyrics=[self idleLyrics];_sample=(TMClockSample){.at=TMPlayerUptime()};_fetchedAt=TMPlayerUptime();
 _status=nil;
 // The glasses are only ever sent a CLOSE outside a firmware stage (an OTA stage cannot start while this bridge is active or busy, TMMusicPauseForOTA).
 if(![TIOOTAFlashStatus()[@"stage"] unsignedIntegerValue])[_bridge close];
}
// What the glasses ask for while the demo song is up: Resume reopens it, play and pause move the demo clock, next and previous do nothing.
- (void)demoEvent:(unsigned)event{
 if(event==TM_RESUME)[self showOnGlasses];
 else if(event==TM_PLAY)[self optimisticPlaying:YES];
 else if(event==TM_PAUSE)[self optimisticPlaying:NO];
}
- (void)hideGlasses{++_viewRevision;_resumePending=NO;[_bridge close];}
// A failed bridge (a packet lost in a short link drop) keeps that packet, sends no CLOSE and counts as busy until the link changes again,
// Resume or the switch: no trip could start on the glasses. The user's start is such a word too, and closes the page that may still be up there.
- (void)closeForTrip{++_viewRevision;_resumePending=NO;[_bridge closeForTrip];}
#if TIO_UI_PREVIEW
/* The preview's song from another app with the TMG25 controls row: playing, the iPhone accepted a phone button's Play a moment
 * ago (the status line's word), every command in the list. Nothing is sent. */
- (void)previewGlassesControls{
 [self previewState:@{@"id":@"",@"type":@"glasses",@"title":@"Morning Signal",@"artist":@"Example Artist",@"album":@"First Album",@"playing":@YES,
                      @"progress_ms":@62000,@"duration_ms":@201000,@"rate":@1,@"truncated":@0} cover:nil];
 _fromGlasses=YES;_previewControls=YES;_controlPending=-1;_controlNote=TIOText(@"music.status.playing");_controlNoteUntil=INFINITY;
}
- (void)previewState:(NSDictionary *)state cover:(UIImage *)cover{
 [_timer invalidate];_timer=nil;[self invalidateRequests];++_ticket;_sentTicket=0;
 _state=[state copy];_trackID=state?TMPlayerTrackKey(state):nil;_fetchedAt=TMPlayerUptime();
 _sample=(TMClockSample){.playing=[state[@"playing"] boolValue],.position_ms=[state[@"progress_ms"] unsignedIntValue],.duration_ms=[state[@"duration_ms"] unsignedIntValue],.at=_fetchedAt};
 _cover=cover;_gray=cover.CGImage?TMGrayCover(cover.CGImage):nil;
 _lyrics=state?OwnLine(/*i18n:id*/@"music.lyrics.none"):[self idleLyrics];
 _glasses=NO;_panelVisible=NO;_request=0;
 _status=state?(_sample.playing?TIOText(@"music.status.playing"):TIOText(@"music.status.paused")):nil;
}
#endif

- (BOOL)consume:(NSDictionary *)e{return [_bridge consume:e];}
- (BOOL)otaIdle{return !_bridge.busy&&!_bridge.active;}
- (BOOL)fileInFlight{return _bridge.fileInFlight;}
- (BOOL)fileWaiting{return _bridge.waiting;}
- (void)pauseForVoice{}
/* Only while the glasses' feed keeps the song current: a song from the feed, the feed not stopped. The test bench's demo song is
 * not the user's. */
- (NSDictionary *)hubFacts{
 if(!_state||_demo||!_fromGlasses||[TIOMediaSwitchStatus()[@"notUpdating"] boolValue])return nil;
 return @{@"musicPlaying":@(self.playing)};
}
@end
NSDictionary *TMMusicHubFacts(void){return [Live hubFacts];}
BOOL TMMusicConsume(NSDictionary *e){return [[TMPlayer shared]consume:e];}
BOOL TMMusicPauseForOTA(void){return [[TMPlayer shared]otaIdle];}
BOOL TMMusicPauseForOTAIfMade(void){return !Live||[Live otaIdle];}
BOOL TMMusicFileInFlight(void){return [Live fileInFlight];}
BOOL TMMusicFileWaiting(void){return [Live fileWaiting];}
void TMMusicPauseForVoice(void){[[TMPlayer shared]pauseForVoice];}
