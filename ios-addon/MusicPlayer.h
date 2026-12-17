#import <UIKit/UIKit.h>
FOUNDATION_EXPORT UIViewController *TMMusicController(void);
FOUNDATION_EXPORT BOOL TMMusicConsume(NSDictionary *);
FOUNDATION_EXPORT BOOL TMMusicPauseForOTA(void);
// The same for a feature that is off: asks the player only if it was made before, and never makes it (its timer, observers, keychain
// cleanup and the display diagnostics file).
FOUNDATION_EXPORT BOOL TMMusicPauseForOTAIfMade(void);
// The shared BLE file link: one native file in flight across music and navigation.
FOUNDATION_EXPORT BOOL TMMusicFileInFlight(void);
FOUNDATION_EXPORT BOOL TMMusicFileWaiting(void);
FOUNDATION_EXPORT void TMMusicPauseForVoice(void);
// Home's Music tile: @{@"musicPlaying":@(BOOL)} while the player follows a song from the glasses' feed (the feed not stopped),
// else nil: a song read earlier may have changed since. Never makes the player.
FOUNDATION_EXPORT NSDictionary *TMMusicHubFacts(void);
/* The Album covers setting (NSUserDefaults, YES unless the user turned it off): covers for songs from the glasses. */
FOUNDATION_EXPORT NSString *const TMMusicCoversKey;
/* The Lyrics lead setting (NSUserDefaults, whole milliseconds; not stored: the default, MusicLead.h). */
FOUNDATION_EXPORT NSString *const TMMusicLyricsLeadKey;
/* Set once the player removed what the Spotify Web API integration stored (C38): its keychain sign-in, Client ID and redirect. */
FOUNDATION_EXPORT NSString *const TMMusicSpotifyCleanedKey;
/* TMG25 controls: posted (main queue) when a command's state changed for the Music page's controls row and status line;
 * userInfo @"announce": the words VoiceOver says for a phone button's answer, when there are any. */
FOUNDATION_EXPORT NSNotificationName const TMPlayerControlDidChangeNotification;
@interface TMPlayer:NSObject
+ (instancetype)shared;
@property(nonatomic,readonly) NSDictionary *song;
@property(nonatomic,readonly) NSArray *lyrics;
@property(nonatomic,readonly) UIImage *cover;
@property(nonatomic,readonly) BOOL playing;
@property(nonatomic,readonly) double position,duration;
@property(nonatomic,readonly) NSString *status,*bridgeStatus;
@property(nonatomic) NSInteger mode;
@property(nonatomic) BOOL glasses,panelVisible;
/* The song comes from the glasses (AMS: music from any app on this iPhone, TMG24 and later), the only song source. The cover
 * comes from the album-cover lookup (CoverLookup.h) while covers is on. The phone's controls row shows for it only while the
 * glasses take remote commands (glassesControls, TMG25: MediaRemote.h); play: and step: then go to the glasses as op 3 with
 * origin phone. */
@property(nonatomic,readonly) BOOL glassesSource;
/* A song from the glasses, and these glasses answered op 3 on this link. */
@property(nonatomic,readonly) BOOL glassesControls;
/* The controls row's button for previous (-1), play or pause (0) and next (1) can be pressed: a glasses song, no command out, and
 * the iPhone's known list does not exclude the command. NO for anything else. */
- (BOOL)controlEnabled:(NSInteger)which;
/* Play or pause as the row shows it: the song's state, except that a phone button's Play or Pause on a glasses song shows at
 * once and is rolled back when the glasses do not take it or the song has not followed 3 s after the iPhone accepted it. */
@property(nonatomic,readonly) BOOL shownPlaying;
/* Album covers for songs from the glasses (TMMusicCoversKey, on by default). */
@property(nonatomic) BOOL covers;
/* How much earlier the lens shows each lyric line, in ms: 0 (off) to 3000 in steps of 250 (MusicLead.h). A change reaches a song
 * that is on the lens as one clock packet: the page is not opened again and nothing is looked up. */
@property(nonatomic) NSInteger lyricsLead;
/* The controls row: a glasses song's Play or Pause (play:) and Next or Previous (step:) as op 3; nothing for anything else. */
- (void)play:(BOOL)value;
- (void)step:(NSInteger)delta;
/* A press on the controls row's button (TMMusicControlsRow, which = tag - 1): -1 Previous, 0 Play or Pause by what the row shows
 * (shownPlaying, explicit, never a toggle), 1 Next. */
- (void)pressControl:(NSInteger)which;
- (void)showOnGlasses;
- (void)hideGlasses;
- (void)closeForTrip;   // hideGlasses for a trip the user starts; a music connection that failed is reset and gets its CLOSE too, it would refuse every start
- (void)refreshNow;
// Glasses test bench fixture (ds3 p2). Shows a made-up song on the glasses' music page through the normal TMU1 bridge. While it is up
// the glasses' feed is not followed and the glasses' play/pause keys act on the demo song only. Only an OTA firmware stage blocks it (NO, status set).
@property(nonatomic,readonly) BOOL benchActive;
- (BOOL)benchShowTitle:(NSString *)title artist:(NSString *)artist playing:(BOOL)playing positionMs:(uint32_t)position durationMs:(uint32_t)duration lyrics:(NSArray *)lyrics;
- (void)benchStop;
@end
