#import "MusicPlayer.h"
#import "MusicBridge.h"
#import "MusicClock.h"
#import "SpotifyAPI.h"
#import "SpotifyLyrics.h"
#import "SpotifyCover.h"
#import "CoverLookup.h"
#import "NativeNavigationUI.h"
#import "ExperimentalOTAFlash.h"
#import "TIOLanguage.h"
#import "MediaSwitch.h"
#import "MediaRemote.h"
#import "TDPhoneBridge.h"
#import "music.h"
#import <ImageIO/ImageIO.h>
#import <Security/Security.h>

static void TMPlayerOnMain(void(^block)(void)){if(NSThread.isMainThread)block();else dispatch_async(dispatch_get_main_queue(),block);}
static NSString *TMPlayerString(id value){return [value isKindOfClass:NSString.class]?value:@"";}
static NSTimeInterval TMPlayerUptime(void){return NSProcessInfo.processInfo.systemUptime;}
static NSString *TMPlayerStatus(TMSpotifyErrorKind kind){
 switch(kind){
  case TMSpotifyNotConfigured:return TIOText(@"music.status.config");
  case TMSpotifySignedOut:return TIOText(@"music.status.signin");
  case TMSpotifyPremiumRequired:return TIOText(@"music.status.premium");
  case TMSpotifyRestricted:return TIOText(@"music.status.restricted");
  case TMSpotifyNoActiveDevice:return TIOText(@"music.status.noDevice");
  case TMSpotifyRateLimited:return TIOText(@"music.status.rate");
  case TMSpotifyNetwork:case TMSpotifyServer:case TMSpotifyBadResponse:return TIOText(@"music.status.network");
  case TMSpotifyOK:return nil;
 }
 return TIOText(@"music.status.network");
}
/* An empty lens page while music from any app can feed it (glasses with the media caps, switch on): the any-app idle card,
 * signed in to Spotify or not, since any app can then own the page. Otherwise Spotify is the only source and its card stays. */
static BOOL AnyAppIdle(void){return TIOMediaSourceAvailable();}
static NSString *TMPlayerTrackKey(NSDictionary *state){
 NSString *identifier=TMPlayerString(state[@"id"]);if(identifier.length)return identifier;
 // Local tracks can omit id. Their metadata still distinguishes generations.
 return [@[TMPlayerString(state[@"type"]),TMPlayerString(state[@"title"]),TMPlayerString(state[@"artist"]),TMPlayerString(state[@"album"])] componentsJoinedByString:@"\x1f"];
}
@implementation TMPlayer{
 TMMusicBridge *_bridge;NSTimer *_timer;NSDictionary *_state;NSTimeInterval _fetchedAt;TMClockSample _sample;
 NSString *_trackID;NSUInteger _ticket,_sentTicket;UIImage *_cover;NSData *_gray;NSArray *_lyrics;NSString *_status;
 NSInteger _mode;BOOL _glasses,_panelVisible;uint32_t _request;NSTimeInterval _pollAt;BOOL _inflight;
 // Track/asset generations and command/auth revisions have different lifetimes.
 // Poll ownership prevents an obsolete callback from releasing a newer request.
 NSUInteger _revision,_pollSerial,_viewRevision,_resumeRevision,_resumeViewRevision;
 BOOL _resumePending,_lyricsEnabled,_coverLoading,_lyricsLoading;
 BOOL _demo;   // the test bench's fake song is up: no Spotify poll, no Spotify calls
 // The selected song and its assets belong to the glasses feed, not the last Spotify poll.
 BOOL _fromGlasses,_pollAgain;
 NSDictionary *_spotifyState;NSArray *_feedIdentity;
 NSUInteger _lyricsRetryTicket;NSTimeInterval _lyricsRetryAt;
 NSTimeInterval _spotifyAt,_spotifyClockAt,_pausedSince;
 NSNumber *_sentIdle;   // the AnyAppIdle() of the idle card sent for _sentTicket; nil when that ticket was a song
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
NSNotificationName const TMPlayerControlDidChangeNotification=@"TMPlayerControlDidChange";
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
  _controlPending=-1;
  _bridge=[TMMusicBridge new];_bridge.peerFileInFlight=^{return TNVFileInFlight();};
  _bridge.glassesMusic=^TMGlassesMusic{return TMGlassesMusicFor(TDGlassesCaps(),TIOMediaSupported());};_ticket=1;_revision=1;
  _mode=MAX(0,MIN(2,[defaults integerForKey:@"TurboMusicDisplayModeV1"]));
  _glasses=[defaults boolForKey:@"TurboMusicGlassesV1"];
  _lyricsEnabled=[defaults boolForKey:@"TurboSpotifyLyricsV1"];_coversEnabled=[defaults boolForKey:TMMusicCoversKey];
  _status=TMSpotifyAuth.shared.signedIn?TIOText(@"music.nothing"):TMPlayerStatus(TMSpotifyAuth.shared.clientID.length?TMSpotifySignedOut:TMSpotifyNotConfigured);
  __weak typeof(self) weak=self;
  _bridge.snapshot=^NSDictionary *{
   TMPlayer *s=weak;if(!s)return @{};
   return @{@"title":s->_state?TMPlayerString(s->_state[@"title"]):TIOText(AnyAppIdle()?@"music.anyApp.idleTitle":@"music.glasses.idleTitle"),
            @"artist":s->_state?TMPlayerString(s->_state[@"artist"]):TIOText(AnyAppIdle()?@"music.anyApp.idleArtist":@"music.glasses.idleArtist"),
            @"position":@((uint32_t)(s.position*1000)),@"duration":@((uint32_t)(s.duration*1000)),
            @"playing":@(s.playing),@"mode":@(s.mode),@"request":@(s->_request)};
  };
  _bridge.command=^(NSDictionary *q){
   TMPlayer *s=weak;if(!s)return;
   unsigned event=[q[@"event"] unsignedIntValue];s->_request=[q[@"request"] unsignedIntValue];
   if(event==TM_VIEW_CLOSED){++s->_viewRevision;s->_resumePending=NO;return;}
   // Where a lens key goes: the test bench's demo song; RESUME opens the page; a page Spotify owns (or the empty page) uses the
   // Spotify Web API; a song from the glasses (_fromGlasses, any app) goes back to the glasses as an AMS Remote Command.
   if(s->_demo)[s demoEvent:event];
   else if(event==TM_RESUME)[s resumeFromGlasses];
   else if(!s->_fromGlasses){
    // Only an explicit phone action may discover a device and initiate a fresh transfer.
    // On the idle card a stopped feed keeps (chooseOwner), PLAY resumes the paused Spotify song the last poll holds.
    if(event==TM_PLAY){if(!s->_state&&!(TMSpotifyAuth.shared.signedIn&&s->_spotifyState&&[TIOMediaSwitchStatus()[@"notUpdating"] boolValue]))[s resumeFromGlasses];
     else [s play:YES allowTransfer:NO];}
    else if(event==TM_PAUSE)[s play:NO allowTransfer:NO];
    else if(event==TM_NEXT)[s step:1];else if(event==TM_PREV)[s step:-1];
   }
   else [s glassesKey:event];
   // Even when stock handles the control, acknowledge the request id on the next clock.
   if(event>=TM_PLAY&&event<=TM_PREV&&s->_bridge.active)[s->_bridge changed];
  };
  _timer=[NSTimer scheduledTimerWithTimeInterval:.15 repeats:YES block:^(NSTimer *timer){
   TMPlayer *s=weak;if(!s)return;[s->_bridge pump];NSTimeInterval now=TMPlayerUptime();
   if(s->_lyricsRetryAt&&s->_lyricsRetryTicket==s->_ticket&&[s ownerTime]>=s->_lyricsRetryAt){
    s->_lyricsRetryAt=0;[s fetchAssets];
   }
   if(s->_coverRetryAt&&s->_coverRetryTicket==s->_ticket&&[s ownerTime]>=s->_coverRetryAt){s->_coverRetryAt=0;[s fetchGlassesCover:YES];}
   // The glasses' song can be waiting for the caps or the switch reply; take it once both allow it.
   if(!s->_demo&&!s->_feedIdentity&&[s feedSong])[s syncGlassesSource];
   if(TMSpotifyAuth.shared.signedIn&&(s->_panelVisible||(s->_glasses&&s->_bridge.active))&&now>=s->_pollAt&&!s->_inflight&&now>=TMSpotifyAPI.shared.backoffUntil)[s poll];
  }];
  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(foreground:) name:UIApplicationWillEnterForegroundNotification object:nil];
  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(authChanged:) name:TMSpotifyAuthChanged object:TMSpotifyAuth.shared];
  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(mediaChanged:) name:TIOMediaDidChangeNotification object:nil];
  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(remoteAnswered:) name:TIOMediaRemoteDidAnswerNotification object:nil];
 }
 return self;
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
 // Spotify's state has no rate: 1 while playing, as before. The glasses' state carries AMS's signed rate.
 double rate=_fromGlasses?[_state[@"rate"] doubleValue]:(self.playing?1:0);
 double milliseconds=[_state[@"progress_ms"] doubleValue]+MAX(0,TMPlayerUptime()-_fetchedAt)*1000*rate;
 double duration=[_state[@"duration_ms"] doubleValue];if(_fromGlasses&&duration<=0)duration=MAX(0,milliseconds);   // AMS can leave the duration unknown
 return MAX(0,MIN(duration,milliseconds))/1000;
}
- (BOOL)glassesSource{return _fromGlasses;}
- (double)duration{return [_state[@"duration_ms"] doubleValue]/1000;}
- (NSString *)status{
 if(_controlNote&&[self ownerTime]<_controlNoteUntil)return _controlNote;   // the last command's answer, for a few seconds
 if(!_state&&AnyAppIdle()){
  // A stopped feed reads as reconnecting, signed in or not. The any-app hint replaces only the signed-out sign-in prompt, so a
  // signed-in user's Spotify statuses still show.
  if([TIOMediaSwitchStatus()[@"notUpdating"] boolValue]&&(!TMSpotifyAuth.shared.signedIn||!_status||[_status isEqual:TIOText(@"music.nothing")]))
   return TIOText(@"music.anyApp.reconnecting");
  if(!TMSpotifyAuth.shared.signedIn)return TIOText(@"music.anyApp.idleArtist");
 }
 return _status?:TIOText(@"music.nothing");}
- (NSString *)bridgeStatus{return _bridge.note;}
- (NSInteger)mode{return _mode;}
- (void)setMode:(NSInteger)value{_mode=MAX(0,MIN(2,value));[NSUserDefaults.standardUserDefaults setInteger:_mode forKey:@"TurboMusicDisplayModeV1"];}
- (BOOL)glasses{return _glasses;}
- (void)setGlasses:(BOOL)value{_glasses=value;[NSUserDefaults.standardUserDefaults setBool:value forKey:@"TurboMusicGlassesV1"];if(value){[_bridge recover];[self showOnGlasses];}else [self hideGlasses];}
- (BOOL)panelVisible{return _panelVisible;}
- (void)setPanelVisible:(BOOL)value{_panelVisible=value;if(value)[self refreshNow];}
- (BOOL)covers{return [NSUserDefaults.standardUserDefaults boolForKey:TMMusicCoversKey];}
- (void)setCovers:(BOOL)value{[NSUserDefaults.standardUserDefaults setBool:value forKey:TMMusicCoversKey];[self syncCoverPreference];}
- (NSArray *)idleLyrics{return @[@{@"ms":@0,@"text":TIOText(AnyAppIdle()?@"music.anyApp.idleArtist":@"music.glasses.idleArtist")}];}
- (void)invalidateRequests{
 ++_revision;++_pollSerial;_inflight=NO;_pollAgain=NO;_resumePending=NO;_coverLoading=_lyricsLoading=NO;
}
- (BOOL)validTicket:(NSUInteger)ticket revision:(NSUInteger)revision client:(NSString *)client{
 return ticket==_ticket&&revision==_revision&&TMSpotifyAuth.shared.signedIn&&[client isEqual:TMSpotifyAuth.shared.clientID];
}
// Explicit phone recovery follows command intent across player polls, including
// 204. Track assets and ordinary old-track command errors retain validTicket:.
- (BOOL)validIntentRevision:(NSUInteger)revision client:(NSString *)client{
 return revision==_revision&&TMSpotifyAuth.shared.signedIn&&[client isEqual:TMSpotifyAuth.shared.clientID];
}
- (void)foreground:(NSNotification *)notification{__weak typeof(self) weak=self;TMPlayerOnMain(^{[weak refreshNow];});}
- (void)authChanged:(NSNotification *)notification{
 __weak typeof(self) weak=self;TMPlayerOnMain(^{
  TMPlayer *s=weak;if(!s)return;[s invalidateRequests];++s->_ticket;++s->_viewRevision;s->_demo=NO;
  s->_state=nil;s->_trackID=nil;s->_cover=nil;s->_gray=nil;s->_lyrics=nil;s->_sample=(TMClockSample){0};s->_fetchedAt=TMPlayerUptime();s->_pollAt=0;s->_fromGlasses=NO;s->_spotifyState=nil;s->_feedIdentity=nil;s->_pollAgain=NO;
  [s->_bridge close];
  s->_status=TMSpotifyAuth.shared.signedIn?TIOText(@"music.nothing"):TMPlayerStatus(TMSpotifyAuth.shared.clientID.length?TMSpotifySignedOut:TMSpotifyNotConfigured);
  if(TMSpotifyAuth.shared.signedIn)[s refreshNow];else [s syncGlassesSource];
 });
}
- (void)syncLyricsPreference{
 BOOL enabled=[NSUserDefaults.standardUserDefaults boolForKey:@"TurboSpotifyLyricsV1"];if(enabled==_lyricsEnabled)return;
 _lyricsEnabled=enabled;[self invalidateRequests];++_ticket;_lyrics=nil;
 // The bridge accepts each asset only once per generation, so replacing a
 // previously sent lyric asset requires a new generation even on the same track.
 if(_state)[self fetchAssets];else _lyrics=[self idleLyrics];
 if(_bridge.active)[self showOnGlasses];
}
/* Album covers on or off. Spotify's own covers and the empty page are not affected. On: the playing glasses song is looked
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
 if(_bridge.active)[self showOnGlasses];
}
- (void)refreshNow{
 [self syncLyricsPreference];[self syncCoverPreference];_pollAt=0;
 if(!TMSpotifyAuth.shared.signedIn){_status=TMPlayerStatus(TMSpotifyAuth.shared.clientID.length?TMSpotifySignedOut:TMSpotifyNotConfigured);[self syncGlassesSource];[self finishResume];return;}
 if(TMPlayerUptime()<TMSpotifyAPI.shared.backoffUntil){[self spotifyUnavailable:TMSpotifyRateLimited];return;}
 if(!_inflight)[self poll];
}
- (void)resumeFromGlasses{
 [self syncLyricsPreference];_resumePending=YES;_resumeRevision=_revision;_resumeViewRevision=++_viewRevision;
 [self refreshNow];
}
- (BOOL)finishResume{
 if(!_resumePending)return NO;_resumePending=NO;
 if(_resumeRevision!=_revision||_resumeViewRevision!=_viewRevision)return NO;
 _glasses=YES;[NSUserDefaults.standardUserDefaults setBool:YES forKey:@"TurboMusicGlassesV1"];
 [self showOnGlasses];return YES;
}
- (void)poll{
 if(_demo||_inflight||!TMSpotifyAuth.shared.signedIn||TMPlayerUptime()<TMSpotifyAPI.shared.backoffUntil)return;
 _inflight=YES;_pollAt=TMPlayerUptime()+3;
 NSUInteger serial=++_pollSerial,revision=_revision;NSString *client=[TMSpotifyAuth.shared.clientID copy];
 __weak typeof(self) weak=self;
 [TMSpotifyAPI.shared player:^(NSDictionary *state,TMSpotifyErrorKind kind,NSTimeInterval retry){TMPlayerOnMain(^{
  TMPlayer *s=weak;if(!s||serial!=s->_pollSerial||![s validIntentRevision:revision client:client])return;
  s->_inflight=NO;
  // A feed change during this poll asks Spotify again before an owner is chosen, except while the lens waits on a RESUME:
  // that is answered from this (fresh) answer, and the follow-up poll runs after it.
  BOOL again=s->_pollAgain;s->_pollAgain=NO;
  if(again&&!s->_resumePending&&TMPlayerUptime()>=TMSpotifyAPI.shared.backoffUntil){[s poll];return;}
  if(kind!=TMSpotifyOK)[s spotifyUnavailable:kind];
  else{s->_spotifyState=[state copy];s->_spotifyAt=[s ownerTime];s->_spotifyClockAt=TMPlayerUptime();[s chooseOwner];}
  if(again&&!s->_inflight&&TMPlayerUptime()>=TMSpotifyAPI.shared.backoffUntil)[s poll];
 });}];
}
- (NSTimeInterval)ownerTime{return TMPlayerUptime();}
static NSString *Trim(id v){return [TMPlayerString(v) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];}
// The glasses cut a long title or artist on a character boundary and mark the field truncated: such a field matches when it
// is the start of Spotify's. A field that was not cut must match whole.
static BOOL SameField(id glasses,id spotify,BOOL cut){
 NSString *g=Trim(glasses),*s=Trim(spotify);
 // The glasses cut on a code point, which can split a composed character sequence (a combining mark, Thai, a ZWJ emoji):
 // the literal search matches that start too.
 NSStringCompareOptions prefix=NSCaseInsensitiveSearch|NSAnchoredSearch;
 if(cut&&g.length)return [s rangeOfString:g options:prefix].location==0||[s rangeOfString:g options:prefix|NSLiteralSearch].location==0;
 return [g caseInsensitiveCompare:s]==NSOrderedSame;
}
static BOOL SameTrack(NSDictionary *glasses,NSDictionary *spotify){
 double duration=[glasses[@"duration_ms"] doubleValue];unsigned cut=[glasses[@"truncated"] unsignedIntValue];
 return glasses&&spotify&&SameField(glasses[@"title"],spotify[@"title"],cut&TMN_TRUNC_TITLE)&&SameField(glasses[@"artist"],spotify[@"artist"],cut&TMN_TRUNC_ARTIST)&&
  (!duration||fabs(duration-[spotify[@"duration_ms"] doubleValue])<=2000);
}
- (NSDictionary *)feedSong{
 NSDictionary *g=TIOMediaSourceAvailable()?TIOMediaNowPlaying():nil;
 return Trim(g[@"title"]).length?g:nil;
}
- (void)beginTrack:(NSString *)key{
 ++_ticket;_trackID=[key copy];_cover=nil;_gray=nil;_lyrics=nil;_coverLoading=_lyricsLoading=NO;
}
- (void)applyIdle{
 BOOL had=_state!=nil;
 if(had)[self beginTrack:nil];
 _fromGlasses=NO;_state=nil;_sample=(TMClockSample){.at=TMPlayerUptime()};_fetchedAt=_sample.at;_lyrics=[self idleLyrics];
 _status=TMSpotifyAuth.shared.signedIn?TIOText(@"music.nothing"):TMPlayerStatus(TMSpotifyAuth.shared.clientID.length?TMSpotifySignedOut:TMSpotifyNotConfigured);
 BOOL resumed=[self finishResume];if(had&&_bridge.active&&!resumed)[self showOnGlasses];else if(!resumed)[self refreshIdleCard];
}
- (void)spotifyUnavailable:(TMSpotifyErrorKind)kind{
 NSDictionary *g=[self feedSong];
 // A Spotify song (or nothing at all) stays as it is: only a fresh poll can change it (R2).
 if(!_fromGlasses&&(_state||!g)){_status=TMPlayerStatus(kind);if(![self finishResume])[self refreshIdleCard];return;}
 // No new Spotify answer: update the current glasses owner, or retire it if the feed disappeared. An empty page has no
 // owner to keep, so the feed's song takes it rather than staying hidden until Spotify answers.
 if(g)[self applyGlasses:g];else [self applyIdle];
}
- (void)chooseOwner{
 if(_demo)return;
 NSTimeInterval at=[self ownerTime];
 BOOL signedIn=TMSpotifyAuth.shared.signedIn;
 if(signedIn&&TMPlayerUptime()<TMSpotifyAPI.shared.backoffUntil){[self spotifyUnavailable:TMSpotifyRateLimited];return;}
 NSDictionary *g=[self feedSong],*s=signedIn?_spotifyState:nil;
 if(signedIn&&at-_spotifyAt>10){
  // Stale is unknown, not an empty Spotify player. Only a fresh poll can hand ownership over.
  if(_fromGlasses&&g)[self applyGlasses:g];
  else if((g||_fromGlasses)&&TMPlayerUptime()>=TMSpotifyAPI.shared.backoffUntil){_pollAt=0;[self poll];}
  return;
 }
 BOOL gp=[g[@"playing"] boolValue],sp=[s[@"playing"] boolValue];
 // A stopped feed is not updating (X1), and its app may still be playing. A Spotify that is not playing does not take a
 // glasses-owned or empty page from it: the any-app idle card stays until the feed resumes or clears. A playing Spotify wins.
 if(!g&&!sp&&!(_state&&!_fromGlasses)&&AnyAppIdle()&&[TIOMediaSwitchStatus()[@"notUpdating"] boolValue]){[self applyIdle];return;}
 BOOL takeGlasses;
 if(sp&&(!g||SameTrack(g,s)))takeGlasses=NO;
 else if(gp)takeGlasses=YES;
 else if(sp)takeGlasses=g&&_fromGlasses&&at-_pausedSince<30;
 else takeGlasses=g&&(!s||_fromGlasses);
 if(takeGlasses){[self applyGlasses:g];return;}
 if(!s){[self applyIdle];return;}
 TMClockSample cur={.playing=sp,.position_ms=[s[@"progress_ms"] unsignedIntValue],.duration_ms=[s[@"duration_ms"] unsignedIntValue],.at=_spotifyClockAt};
 NSString *track=[@"spotify:" stringByAppendingString:TMPlayerTrackKey(s)];BOOL changed=![track isEqual:_trackID],drifted=TMClockDrifted(_sample,cur);
 if(changed)[self beginTrack:track];
 _fromGlasses=NO;_state=s;_sample=cur;_fetchedAt=cur.at;_status=sp?TIOText(@"music.status.playing"):TIOText(@"music.status.paused");
 [self fetchAssets];BOOL resumed=[self finishResume];if(changed&&_glasses&&!resumed)[self showOnGlasses];
 else if(!changed&&drifted)[_bridge changed];
}
/* Keep the asset slot free on the first failure: the bridge accepts lyrics only once per generation. */
- (BOOL)scheduleLyricsRetry{
 if(_lyricsRetryTicket==_ticket)return NO;
 _lyricsRetryTicket=_ticket;_lyricsRetryAt=[self ownerTime]+20;return YES;
}
- (BOOL)lyricsRetryPending{return _lyricsRetryAt&&_lyricsRetryTicket==_ticket;}
- (void)fetchAssets{
 if(_fromGlasses){[self fetchGlassesLyrics];[self fetchGlassesCover:NO];return;}
 if(!_state||_demo)return;
 NSUInteger ticket=_ticket,revision=_revision;NSString *client=[TMSpotifyAuth.shared.clientID copy];NSDictionary *state=_state;__weak typeof(self) weak=self;
 NSURL *image=[state[@"image"] isKindOfClass:NSURL.class]?state[@"image"]:nil;
 if(image&&!_cover&&!_coverLoading){
  _coverLoading=YES;
  TMSpotifyDefaultHTTP()([NSURLRequest requestWithURL:image],^(NSData *data,NSHTTPURLResponse *response,NSError *error){TMPlayerOnMain(^{
   TMPlayer *s=weak;if(!s||![s validTicket:ticket revision:revision client:client])return;
   if(error||response.statusCode!=200||!data.length||data.length>8*1024*1024){s->_coverLoading=NO;return;}
   dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
    CGImageRef thumbnail=TMSpotifyThumbnail(data,360);NSData *gray=thumbnail?TMGrayCover(thumbnail):nil;
    dispatch_async(dispatch_get_main_queue(),^{
     TMPlayer *current=weak;
     if(current&&[current validTicket:ticket revision:revision client:client]){
      current->_coverLoading=NO;
      if(thumbnail&&gray.length==TM_COVER_BYTES){current->_cover=[UIImage imageWithCGImage:thumbnail];current->_gray=gray;if(current->_sentTicket==current->_ticket)[current->_bridge assetsCover:gray lyrics:nil];}
     }
     if(thumbnail)CGImageRelease(thumbnail);
    });
   });
  });});
 }
 if(_lyrics.count||_lyricsLoading||self.lyricsRetryPending)return;
 if(!_lyricsEnabled){_lyrics=@[@{@"ms":@0,@"text":TIOText(@"music.lyrics.off")}];if(_sentTicket==_ticket)[_bridge assetsCover:nil lyrics:_lyrics];return;}
 _lyricsLoading=YES;
 [TMSpotifyLyrics.shared lyricsForID:TMPlayerString(state[@"id"]) title:TMPlayerString(state[@"title"]) artist:TMPlayerString(state[@"artist"]) album:TMPlayerString(state[@"album"]) durationMs:[state[@"duration_ms"] unsignedIntValue] done:^(NSArray *rows,NSString *kind,BOOL failed){TMPlayerOnMain(^{
  TMPlayer *s=weak;if(!s||![s validTicket:ticket revision:revision client:client])return;s->_lyricsLoading=NO;
  if(failed&&[s scheduleLyricsRetry])return;
  if(!failed&&[kind isEqual:@"synced"]&&rows.count)s->_lyrics=[rows copy];
  else s->_lyrics=@[@{@"ms":@0,@"text":failed?TIOText(@"music.lyrics.error"):[kind isEqual:@"instrumental"]?TIOText(@"music.lyrics.instrumental"):TIOText(@"music.lyrics.none")}];
  if(s->_sentTicket==s->_ticket)[s->_bridge assetsCover:nil lyrics:s->_lyrics];
 });}];
}
// ---- Music from any app (TMG24): the glasses' playback when selected by chooseOwner ----------------------------------
- (void)mediaChanged:(NSNotification *)notification{__weak typeof(self) weak=self;TMPlayerOnMain(^{
 TMPlayer *s=weak;[s syncGlassesSource];
 if(s&&!s->_inflight)[s refreshIdleCard];   // a poll in flight checks the card on its answer (applyIdle or spotifyUnavailable)
});}
// The source the empty page's card names can change while the lens shows it: the media caps latch after its OPEN, or the
// switch goes off. One new generation then replaces its title, artist and lyric line together; the same source sends nothing.
- (void)refreshIdleCard{
 // A lost latch means the link dropped and the glasses closed the page: nothing is queued, the next RESUME sends the card.
 if(_glasses&&!_state&&!_demo&&_bridge.active&&_sentTicket==_ticket&&_sentIdle&&[_sentIdle boolValue]!=AnyAppIdle()&&
    (AnyAppIdle()||TIOMediaSupported()))[self showOnGlasses];
}
// Takes the glasses' complete track and latest state into _state, as a poll does for Spotify: a new track gets a new ticket,
// lyrics through lrclib and a cover through the album-cover lookup; the same track with a drifted clock re-sends the clock.
// The owner is chosen after the Spotify poll.
- (void)syncGlassesSource{
 if(_demo)return;
#if TIO_UI_PREVIEW
 if(_previewControls)return;
#endif
 NSDictionary *g=[self feedSong];
 NSArray *identity=g?@[g[@"title"],g[@"artist"],g[@"album"],g[@"duration_ms"],g[@"playing"]]:nil;
 BOOL changed=identity!=_feedIdentity&&![identity isEqual:_feedIdentity];
 if(changed){
  if(g&&![g[@"playing"] boolValue]&&(!_feedIdentity||[_feedIdentity.lastObject boolValue]||![_feedIdentity[0] isEqual:g[@"title"]]))_pausedSince=[self ownerTime];
  _feedIdentity=identity;
  if(TMSpotifyAuth.shared.signedIn&&TMPlayerUptime()>=TMSpotifyAPI.shared.backoffUntil){
   _pollAt=0;if(_inflight)_pollAgain=YES;else [self poll];return;
  }
 }
 if(!_inflight)[self chooseOwner];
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
 BOOL drifted=refined||TMClockDrifted(_sample,cur);
 if(changed)[self beginTrack:track];
 _fromGlasses=YES;_sample=cur;_state=state;_fetchedAt=at;_status=playing?TIOText(@"music.status.playing"):TIOText(@"music.status.paused");
 [self fetchGlassesLyrics];
 // A duration refined by 2 s or less keeps the ticket. With no cover, no lookup out and no retry waiting, the cached search is
 // picked again with it (no search request goes out), since the rule's 2 s window may now take a candidate. An artwork that
 // already failed for this song is not asked again (CoverLookup.h).
 if(!changed&&refined&&duration&&!_cover&&!_coverLoading&&_coverTriedTicket==_ticket&&!(_coverRetryAt&&_coverRetryTicket==_ticket))
  [self fetchGlassesCover:YES searches:NO];
 else [self fetchGlassesCover:NO];
 BOOL resumed=[self finishResume];if(changed&&_glasses&&!resumed)[self showOnGlasses];
 else if(!changed&&drifted)[_bridge changed];
}
// The lrclib path with the glasses' title, artist, album and duration.
- (void)fetchGlassesLyrics{
 if(!_state||!_fromGlasses||_lyrics.count||_lyricsLoading||self.lyricsRetryPending)return;
 if(!_lyricsEnabled){_lyrics=@[@{@"ms":@0,@"text":TIOText(@"music.lyrics.off")}];if(_sentTicket==_ticket)[_bridge assetsCover:nil lyrics:_lyrics];return;}
 _lyricsLoading=YES;NSUInteger ticket=_ticket,revision=_revision;NSDictionary *state=_state;__weak typeof(self) weak=self;
 NSString *cacheKey=[NSString stringWithFormat:@"glasses:%@|%@|%ld",state[@"title"],state[@"artist"],lround([state[@"duration_ms"] doubleValue]/1000)];
 [TMSpotifyLyrics.shared lyricsForID:cacheKey title:TMPlayerString(state[@"title"]) artist:TMPlayerString(state[@"artist"]) album:TMPlayerString(state[@"album"]) durationMs:[state[@"duration_ms"] unsignedIntValue] done:^(NSArray *rows,NSString *kind,BOOL failed){TMPlayerOnMain(^{
  TMPlayer *s=weak;if(!s||ticket!=s->_ticket||revision!=s->_revision||!s->_fromGlasses)return;s->_lyricsLoading=NO;
  if(failed&&[s scheduleLyricsRetry])return;
  if(!failed&&[kind isEqual:@"synced"]&&rows.count)s->_lyrics=[rows copy];
  else s->_lyrics=@[@{@"ms":@0,@"text":failed?TIOText(@"music.lyrics.error"):[kind isEqual:@"instrumental"]?TIOText(@"music.lyrics.instrumental"):TIOText(@"music.lyrics.none")}];
  if(s->_sentTicket==s->_ticket)[s->_bridge assetsCover:nil lyrics:s->_lyrics];
 });}];
}
// The album cover for a glasses song (AMS has none): Apple's iTunes Search through CoverLookup.h, which sends only the title
// and artist. Asked once per ticket, since AMS sends many updates per song; retry:YES is the one retry a failure allows
// (after the lookup's retryAfter) or the setting turned on. Nothing for Spotify's songs, the demo song or with the setting
// off. The thumbnail and the lens's 144x144 gray are made as for Spotify's covers; a cover for a ticket already on the lens
// goes as that generation's late cover, once (MusicBridge.m).
- (void)fetchGlassesCover:(BOOL)retry{[self fetchGlassesCover:retry searches:YES];}
// searches:NO picks from the cached search only (a duration refined on the same ticket): no search request goes out.
- (void)fetchGlassesCover:(BOOL)retry searches:(BOOL)searches{
 if(!_state||!_fromGlasses||_demo||!_coversEnabled||_cover||_coverLoading||(_coverTriedTicket==_ticket&&!retry))return;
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
   CGImageRef thumbnail=TMSpotifyThumbnail(image,360);NSData *gray=thumbnail?TMGrayCover(thumbnail):nil;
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
/* TMG25 controls (C38): a lens key on a song from the glasses goes to the glasses as TMQ1 op 3 with origin lens (MediaRemote.h),
 * which write it to the iPhone as an AMS Remote Command for whatever app plays. The lens picked PLAY or PAUSE by the page's
 * playing flag, so they go as Play and Pause, never Toggle; NEXT and PREV as Next and Previous. The glasses already showed the
 * press (TMG25 lens feedback). Glasses that do not take op 3 (TMG24 and older: no answer to the probe) are sent nothing, and a
 * command still out sends nothing more: the key is only acknowledged, as before. */
- (void)glassesKey:(unsigned)event{
 uint8_t command=event==TM_PLAY?TMQ_RC_PLAY:event==TM_PAUSE?TMQ_RC_PAUSE:event==TM_NEXT?TMQ_RC_NEXT:event==TM_PREV?TMQ_RC_PREVIOUS:TMQ_RC_PROBE;
 if(command!=TMQ_RC_PROBE)(void)TIOMediaRemoteSend(command,TMQ_FROM_LENS);
}
/* TMG25 controls, the phone side of a glasses song (plan 3.3, owner decisions 3 and 12). A phone button asks the remote link for
 * op 3 with origin phone. Play and Pause flip the row's symbol at once (shownPlaying); the song's own state, which goes to the
 * lens, is never changed ahead of the glasses' answer, so the lens shows a phone button only when the iPhone accepted it. The
 * answer (TIOMediaRemoteDidAnswerNotification, a lens key's too) sets the status line: the owner's words Playing, Paused, Next,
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
 if(!_fromGlasses||_demo)return YES;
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
 NSString *word=command==TMQ_RC_PLAY?TIOText(@"music.status.playing"):command==TMQ_RC_PAUSE?TIOText(@"music.status.paused"):
               command==TMQ_RC_NEXT?TIOText(@"music.next"):TIOText(@"music.prev");
 NSString *note=outcome==TIOMediaRemoteOK?word:outcome==TIOMediaRemoteNoAnswer?TIOText(@"music.control.noAnswer"):
               outcome==TIOMediaRemoteRefused?TIOText(@"music.control.refused"):outcome==TIOMediaRemoteUnsupported?TIOText(@"music.control.unsupported"):
               outcome==TIOMediaRemoteBusy?TIOText(@"music.control.busy"):outcome==TIOMediaRemoteNotReady?TIOText(@"music.control.notReady"):TIOText(@"music.control.notSent");
 _controlNote=note;_controlNoteUntil=[self ownerTime]+(outcome==TIOMediaRemoteOK?3:10);
 if(phone&&_controlPending>=0&&(unsigned)_controlPending==command){
  if(outcome==TIOMediaRemoteOK){_controlAccepted=YES;_controlAcceptedAt=[self ownerTime];}else _controlPending=-1;   // not done: rolled back
 }
 BOOL announce=phone&&(outcome!=TIOMediaRemoteOK||command==TMQ_RC_NEXT||command==TMQ_RC_PREVIOUS);
 [self controlChanged:announce?note:nil];
}
- (BOOL)beginControl{
 if(_demo||_fromGlasses)return NO;
 if(!TMSpotifyAuth.shared.signedIn){_status=TMPlayerStatus(TMSpotifyAuth.shared.clientID.length?TMSpotifySignedOut:TMSpotifyNotConfigured);return NO;}
 [self syncLyricsPreference];[self invalidateRequests];_pollAt=TMPlayerUptime()+.5;
 return YES;
}
- (void)followUpForTicket:(NSUInteger)ticket revision:(NSUInteger)revision client:(NSString *)client{
 _pollAt=TMPlayerUptime()+.5;__weak typeof(self) weak=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(1.5*NSEC_PER_SEC)),dispatch_get_main_queue(),^{TMPlayer *s=weak;if(!s||![s validTicket:ticket revision:revision client:client])return;[s refreshNow];});
}
- (void)optimisticPlaying:(BOOL)value{
 if(!_state)return;
 NSTimeInterval now=TMPlayerUptime();uint32_t position=(uint32_t)(self.position*1000);
 TMClockSample cur={.playing=value,.position_ms=position,.duration_ms=[_state[@"duration_ms"] unsignedIntValue],.at=now};BOOL drifted=TMClockDrifted(_sample,cur);
 NSMutableDictionary *state=[_state mutableCopy];state[@"playing"]=@(value);state[@"progress_ms"]=@(position);
 _state=state;_fetchedAt=now;_sample=cur;_status=value?TIOText(@"music.status.playing"):TIOText(@"music.status.paused");
 if(drifted)[_bridge changed];
}
- (void)play:(BOOL)value{
 if(_fromGlasses&&!_demo){[self glassesCommand:value?TMQ_RC_PLAY:TMQ_RC_PAUSE];return;}   // a phone button on a glasses song (TMG25)
 [self play:value allowTransfer:YES];
}
- (void)play:(BOOL)value allowTransfer:(BOOL)allowTransfer{
 if(![self beginControl])return;[self optimisticPlaying:value];[self fetchAssets];
 NSUInteger ticket=_ticket,revision=_revision;NSString *client=[TMSpotifyAuth.shared.clientID copy];__weak typeof(self) weak=self;
 [self followUpForTicket:ticket revision:revision client:client];
 void(^done)(TMSpotifyErrorKind,NSTimeInterval)=^(TMSpotifyErrorKind kind,NSTimeInterval retry){TMPlayerOnMain(^{
  TMPlayer *s=weak;if(!s||![s validIntentRevision:revision client:client])return;
  if(kind==TMSpotifyNoActiveDevice&&value&&allowTransfer){
   [TMSpotifyAPI.shared devices:^(NSArray *devices,TMSpotifyErrorKind deviceKind){TMPlayerOnMain(^{
    TMPlayer *current=weak;if(!current||![current validIntentRevision:revision client:client])return;
    if(deviceKind!=TMSpotifyOK){current->_status=TMPlayerStatus(deviceKind);return;}
    NSString *device=TMSpotifyPickDevice(devices);if(!device.length){current->_status=TIOText(@"music.status.noDevice");return;}
    [TMSpotifyAPI.shared transfer:device play:YES done:^(TMSpotifyErrorKind transferKind,NSTimeInterval transferRetry){TMPlayerOnMain(^{
     TMPlayer *latest=weak;if(!latest||![latest validIntentRevision:revision client:client])return;
     if(transferKind!=TMSpotifyOK)latest->_status=TMPlayerStatus(transferKind);
     [latest followUpForTicket:latest->_ticket revision:revision client:client];
    });}];
   });}];
  }else if(kind!=TMSpotifyOK&&[s validTicket:ticket revision:revision client:client])s->_status=TMPlayerStatus(kind);
 });};
 if(value)[TMSpotifyAPI.shared play:done];else [TMSpotifyAPI.shared pause:done];
}
- (void)step:(NSInteger)delta{
 if(delta&&_fromGlasses&&!_demo){[self glassesCommand:delta>0?TMQ_RC_NEXT:TMQ_RC_PREVIOUS];return;}   // a phone button on a glasses song (TMG25)
 if(!delta||![self beginControl])return;[self fetchAssets];
 NSUInteger ticket=_ticket,revision=_revision;NSString *client=[TMSpotifyAuth.shared.clientID copy];__weak typeof(self) weak=self;
 [self followUpForTicket:ticket revision:revision client:client];
 void(^done)(TMSpotifyErrorKind,NSTimeInterval)=^(TMSpotifyErrorKind kind,NSTimeInterval retry){TMPlayerOnMain(^{TMPlayer *s=weak;if(!s||![s validTicket:ticket revision:revision client:client])return;if(kind!=TMSpotifyOK)s->_status=TMPlayerStatus(kind);});};
 if(delta>0)[TMSpotifyAPI.shared next:done];else [TMSpotifyAPI.shared previous:done];
}
- (void)seek:(double)seconds{
 if(!isfinite(seconds)||!_state||![self beginControl])return;
 uint32_t milliseconds=(uint32_t)(MAX(0,MIN(self.duration,seconds))*1000);[self fetchAssets];
 NSUInteger ticket=_ticket,revision=_revision;NSString *client=[TMSpotifyAuth.shared.clientID copy];__weak typeof(self) weak=self;
 [self followUpForTicket:ticket revision:revision client:client];
 [TMSpotifyAPI.shared seek:milliseconds done:^(TMSpotifyErrorKind kind,NSTimeInterval retry){TMPlayerOnMain(^{
  TMPlayer *s=weak;if(!s||![s validTicket:ticket revision:revision client:client])return;
  if(kind!=TMSpotifyOK){s->_status=TMPlayerStatus(kind);return;}
  NSTimeInterval now=TMPlayerUptime();TMClockSample cur={.playing=s.playing,.position_ms=milliseconds,.duration_ms=[s->_state[@"duration_ms"] unsignedIntValue],.at=now};BOOL drifted=TMClockDrifted(s->_sample,cur);
  NSMutableDictionary *state=[s->_state mutableCopy];state[@"progress_ms"]=@(milliseconds);s->_state=state;s->_sample=cur;s->_fetchedAt=now;
  if(drifted)[s->_bridge changed];
 });}];
}
- (void)showOnGlasses{
 // A navigation session no longer blocks music: the glasses answer OPEN with BUSY while the nav page is on screen (the bridge
 // goes quiet and the glasses' Resume reopens), and the file link is shared packet by packet. Only a firmware stage blocks.
 if([TIOOTAFlashStatus()[@"stage"] unsignedIntegerValue]){_status=TIOText(@"music.status.blocked");return;}
 if(!_state){
  // The lens takes a lyric line once per generation, so an idle card sent with the other source's text needs a new one.
  if(_sentTicket==_ticket&&_sentIdle&&[_sentIdle boolValue]!=AnyAppIdle())[self beginTrack:nil];
  _cover=nil;_gray=nil;_lyrics=[self idleLyrics];
 }
 if(_sentTicket==_ticket)[_bridge reopen];else{_sentTicket=_ticket;[_bridge openWithCover:_gray lyrics:_lyrics];if(!_bridge.active)_sentTicket=0;}
 _sentIdle=_state?nil:@(AnyAppIdle());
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
 _sentTicket=_ticket;[_bridge openWithCover:nil lyrics:_lyrics];if(!_bridge.active)_sentTicket=0;
 return _bridge.active;
}
- (void)benchStop{
 if(!_demo)return;
 _demo=NO;++_ticket;++_viewRevision;_resumePending=NO;_sentTicket=0;_fromGlasses=NO;_feedIdentity=nil;
 _state=nil;_trackID=nil;_cover=nil;_gray=nil;_lyrics=[self idleLyrics];_sample=(TMClockSample){.at=TMPlayerUptime()};_fetchedAt=TMPlayerUptime();
 _status=TMSpotifyAuth.shared.signedIn?TIOText(@"music.nothing"):TMPlayerStatus(TMSpotifyAuth.shared.clientID.length?TMSpotifySignedOut:TMSpotifyNotConfigured);
 // The glasses are only ever sent a CLOSE outside a firmware stage (an OTA stage cannot start while this bridge is active or busy, TMMusicPauseForOTA).
 if(![TIOOTAFlashStatus()[@"stage"] unsignedIntegerValue])[_bridge close];
 _pollAt=0;
}
// What the glasses ask for while the demo song is up: Resume reopens it, play and pause move the demo clock, next and previous do nothing.
- (void)demoEvent:(unsigned)event{
 if(event==TM_RESUME)[self showOnGlasses];
 else if(event==TM_PLAY)[self optimisticPlaying:YES];
 else if(event==TM_PAUSE)[self optimisticPlaying:NO];
}
- (void)hideGlasses{++_viewRevision;_resumePending=NO;[_bridge close];}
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
 _lyrics=state?@[@{@"ms":@0,@"text":TIOText(@"music.lyrics.none")}]:[self idleLyrics];
 _glasses=NO;_panelVisible=NO;_request=0;_pollAt=0;
 _status=state?(_sample.playing?TIOText(@"music.status.playing"):TIOText(@"music.status.paused")):(TMSpotifyAuth.shared.signedIn?TIOText(@"music.nothing"):TMPlayerStatus(TMSpotifyAuth.shared.clientID.length?TMSpotifySignedOut:TMSpotifyNotConfigured));
}
#endif

- (BOOL)consume:(NSDictionary *)e{return [_bridge consume:e];}
- (BOOL)otaIdle{return !_bridge.busy&&!_bridge.active;}
- (BOOL)fileInFlight{return _bridge.fileInFlight;}
- (BOOL)fileWaiting{return _bridge.waiting;}
- (void)pauseForVoice{}
/* Only while the poll timer keeps the song current (its own condition); the test bench's demo song is not the user's. */
- (NSDictionary *)hubFacts{
 if(!_state||_demo||!TMSpotifyAuth.shared.signedIn||!(_panelVisible||(_glasses&&_bridge.active)))return nil;
 return @{@"musicPlaying":@(self.playing)};
}
@end
NSDictionary *TMMusicHubFacts(void){return [Live hubFacts];}
BOOL TMMusicConsume(NSDictionary *e){return [[TMPlayer shared]consume:e];}
BOOL TMMusicPauseForOTA(void){return [[TMPlayer shared]otaIdle];}
BOOL TMMusicFileInFlight(void){return [Live fileInFlight];}
BOOL TMMusicFileWaiting(void){return [Live fileWaiting];}
void TMMusicPauseForVoice(void){[[TMPlayer shared]pauseForVoice];}
