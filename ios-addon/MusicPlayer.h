#import <UIKit/UIKit.h>
FOUNDATION_EXPORT UIViewController *TMMusicController(void);
/* Developer › Spotify sign-in: the redirect address and the callback log, out of the Music page. */
FOUNDATION_EXPORT UIViewController *TMMusicSignInController(void);
FOUNDATION_EXPORT BOOL TMMusicConsume(NSDictionary *);
FOUNDATION_EXPORT BOOL TMMusicPauseForOTA(void);
// The shared BLE file link: one native file in flight across music and navigation.
FOUNDATION_EXPORT BOOL TMMusicFileInFlight(void);
FOUNDATION_EXPORT BOOL TMMusicFileWaiting(void);
FOUNDATION_EXPORT void TMMusicPauseForVoice(void);
// Home's Music tile: @{@"musicPlaying":@(BOOL)} while the player follows a song (it asks Spotify every 3 s while the Music
// page is open or the glasses show the song), else nil: a song read earlier may have changed since. Never makes the player.
FOUNDATION_EXPORT NSDictionary *TMMusicHubFacts(void);
/* The Album covers setting (NSUserDefaults, YES unless the user turned it off): covers for songs from the glasses. */
FOUNDATION_EXPORT NSString *const TMMusicCoversKey;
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
/* TMG24 music from any app: the song comes from the glasses (AMS) when the glasses' switch is on and the phone song is
 * selected. Then the phone shows no player controls (the iPhone's own controls play, pause and skip), and the cover comes
 * from the album-cover lookup (CoverLookup.h) while covers is on. */
@property(nonatomic,readonly) BOOL glassesSource;
/* Album covers for songs from the glasses (TMMusicCoversKey, on by default). Spotify's covers do not depend on it. */
@property(nonatomic) BOOL covers;
- (void)play:(BOOL)value;
- (void)step:(NSInteger)delta;
- (void)seek:(double)seconds;
- (void)showOnGlasses;
- (void)hideGlasses;
- (void)refreshNow;
// Glasses test bench fixture (ds3 p2). Shows a made-up song on the glasses' music page through the normal TMU1 bridge. While it is up
// the Spotify poll is off and the glasses' play/pause keys act on the demo song only. Only an OTA firmware stage blocks it (NO, status set).
@property(nonatomic,readonly) BOOL benchActive;
- (BOOL)benchShowTitle:(NSString *)title artist:(NSString *)artist playing:(BOOL)playing positionMs:(uint32_t)position durationMs:(uint32_t)duration lyrics:(NSArray *)lyrics;
- (void)benchStop;
@end
