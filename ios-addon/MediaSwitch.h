#import <Foundation/Foundation.h>
#include <stdint.h>
#include "media_codec.h"
/* TMG24 music from any app: the glasses' switch over business 15 (TMS: query or set, TMR: reply; media_codec.h). Modelled on
 * TIOLanguageFlagLink. Main queue only. The clock is monotonic seconds; send reports submission, not an ACK. A request waits
 * 3 s for its reply; a reply counts only when its deviceId is the current peer and its request and op are the ones in flight.
 * Until the first reply from the current peer, known is NO and on and live are off (TMR_LIVE_OFF). */
@interface TIOMediaSwitchLink : NSObject
@property(nonatomic,readonly) BOOL busy;
/* state: idle, sending, acked, blocked, storage, invalid, unavailable, failed (not submitted or a SET answered with another
 * value), timeout (no reply in 3 s). known: a reply from this peer arrived. on: the glasses' stored switch. live: TMR_LIVE_*.
 * result: the last reply's TMR_* code (-1 before any). op: the last request's TMQ_QUERY or TMQ_SET (0 before any), so a
 * read that went unanswered is not shown as a change that failed. */
@property(nonatomic,readonly) NSDictionary *status;
@property(nonatomic,readonly) BOOL known,on;
@property(nonatomic,readonly) uint8_t live;
/* Called when status changes. It can run inside -status, so whoever shows the state reloads it later, not from here. */
@property(nonatomic,copy) void(^changed)(void);
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed clock:(double(^)(void))clock send:(BOOL(^)(NSData *))send;
/* NO when nothing was sent: a request is in flight, not allowed, or no peer. */
- (BOOL)query;
/* Latest wins: while a request is in flight the value waits and goes out after its reply (unless that reply already has it). */
- (void)setOn:(BOOL)on;
/* YES for every TMR: reply (ours), matched or not. */
- (BOOL)consume:(NSDictionary *)event;
/* Drops the request in flight and a waiting value; known, on and live stay. */
- (void)cancel;
@end
BOOL TIOMediaSwitchIsReply(NSDictionary *);
/* The same check, filling the reply's numbers (op, stored on, result, request, live). */
BOOL TIOMediaSwitchDecodeReply(NSDictionary *,TMRReply *);

/* The app's one switch link and feed (MediaRuntime.m). */
FOUNDATION_EXPORT NSNotificationName const TIOMediaDidChangeNotification;   // switch status, track or play state changed (main queue, after the fact)
void TIOMediaStart(void);
/* The glasses' capability bits from a fresh status that arrived at or after `after` (TDGlassesCapsAfter, 0 otherwise) and a caps
 * refresh (TDGlassesCapsRefresh), set by TDPhoneBridge.m at load. */
void TIOMediaSetCapsSource(uint32_t(^caps)(double after),BOOL(^refresh)(void));
/* The runtime's clock and timers; host tests only (default: systemUptime and dispatch_after on the main queue). */
void TIOMediaSetTimeSource(double(^clock)(void),void(^after)(double seconds,dispatch_block_t block));
/* YES for a TMR: reply or a turbo_media_v1 message; TIOMediaConsume takes both and returns YES for them only. */
BOOL TIOMediaIsMessage(NSDictionary *);
BOOL TIOMediaConsume(NSDictionary *);
/* The connected glasses reported TD_CAP_PHONE_MEDIA on this link (latched: see MediaRuntime.m). Main queue only. */
BOOL TIOMediaSupported(void);
/* The glasses' stored switch: their last reply, else the last one seen on this phone (off by default). */
BOOL TIOMediaSwitchOn(void);
/* The link's status (TIOMediaSwitchLink.status) plus @"wanted": the value the page shows while a SET is in flight. */
NSDictionary *TIOMediaSwitchStatus(void);
void TIOMediaSwitchSet(BOOL on);
/* The Music page opening: when supported, queries the switch; while no status of this link is known, starts asking for one
 * (MediaRuntime.m, the asking). */
void TIOMediaRefresh(void);
/* The Music page shown (YES) or hidden (NO). While shown and the glasses' last answer is on + WAITING, the switch is queried
 * again every 5 s (MediaRuntime.m). */
void TIOMediaPageVisible(BOOL visible);
/* Supported and the switch on: the music player may take the glasses' now playing while Spotify is not signed in. */
BOOL TIOMediaSourceAvailable(void);
/* The complete track and the latest state, or nil without a complete track: title, artist, album (strings), duration_ms,
 * progress_ms (the position now), playing (BOOL), rate (double, signed), generation, truncated (TMN_TRUNC_* bits: the glasses cut
 * that field to its record size). */
NSDictionary *TIOMediaNowPlaying(void);
#if TIO_WIRE_LOG
/* Wire-log builds only: the feed's counters and the latch, for the rows under the any-app switch (MusicUI.m). Numbers and
 * fixed reasons only, never text from a record. Rows: @[label, value] pairs, plain English (a developer view). */
NSDictionary *TIOMediaWireLogSnapshot(void);
NSArray<NSArray<NSString *> *> *TIOMediaWireLogRows(void);
/* Reads the glasses' counters (TMQ1 op 2) page by page for the rows: now, or (now NO) when the last read is 5 s old or the
 * last unanswered read 30 s old. Latched (bit 15), foreground, no firmware stage. */
void TIOMediaWireLogReadCounters(BOOL now);
#endif
