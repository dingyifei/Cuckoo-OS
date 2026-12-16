#import <Foundation/Foundation.h>
BOOL TNVStart(NSDictionary *);
BOOL TNVCanStart(void);   // TNVStart would not refuse for the music page, a running or blocking session, a flash or no glasses, and the link is not down
void TNVOffer(NSDictionary *),TNVPump(void),TNVStop(void),TNVSetAlways(BOOL);
BOOL TNVConsume(NSDictionary *),TNVPauseForOTA(void),TNVAlways(void);
// The shared BLE file link: one native file in flight across navigation and music (see MusicPlayer.h).
BOOL TNVFileInFlight(void);
NSDictionary *TNVStatus(void);
void TNVReplayPaused(BOOL paused);
void TNVLifecycle(NSString *event);
