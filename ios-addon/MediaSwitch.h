#import <Foundation/Foundation.h>
#include <stdint.h>
#include "media_codec.h"
/* TMG24 music from any app: the glasses' switch over business 15 (TMS: query, TMR: reply; media_codec.h). Modelled on
 * TIOLanguageFlagLink. It only reads the switch: the phone has no off switch and never sends a SET.
 * Main queue only. The clock is monotonic seconds; send reports submission, not an ACK. A request waits 3 s for its reply; a
 * reply counts only when its deviceId is the current peer and its request and op are the ones in flight. Until the first
 * reply from the current peer, known is NO and on and live are off (TMR_LIVE_OFF). */
@interface TIOMediaSwitchLink : NSObject
@property(nonatomic,readonly) BOOL busy;
/* state: idle, sending, acked, blocked, storage, invalid, unavailable, failed (not submitted), timeout (no reply in 3 s).
 * known: a reply from this peer arrived. on: the glasses' stored switch. live: TMR_LIVE_*. result: the last reply's TMR_*
 * code (-1 before any). op: the last request's op, always TMQ_QUERY (0 before any). */
@property(nonatomic,readonly) NSDictionary *status;
@property(nonatomic,readonly) BOOL known,on;
@property(nonatomic,readonly) uint8_t live;
/* Replies that answered this link's request in flight, counted from the start (any peer). */
@property(nonatomic,readonly) NSUInteger answers;
/* Called when status changes. It can run inside -status, so whoever shows the state reloads it later, not from here. */
@property(nonatomic,copy) void(^changed)(void);
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed clock:(double(^)(void))clock send:(BOOL(^)(NSData *))send;
/* NO when nothing was sent: a request is in flight, not allowed, or no peer. */
- (BOOL)query;
/* The same request under a permission of its own, asked now and for as long as the request is out, in place of the link's. */
- (BOOL)queryWhen:(BOOL(^)(void))allowed;
/* YES for every TMR: reply (ours), matched or not. */
- (BOOL)consume:(NSDictionary *)event;
/* Drops the request in flight; known, on and live stay. */
- (void)cancel;
@end
BOOL TIOMediaSwitchIsReply(NSDictionary *);
/* The same check, filling the reply's numbers (op, stored on, result, request, live). */
BOOL TIOMediaSwitchDecodeReply(NSDictionary *,TMRReply *);

/* The app's one switch link and feed (MediaRuntime.m). */
FOUNDATION_EXPORT NSNotificationName const TIOMediaDidChangeNotification;   // switch status, track or play state changed (main queue, after the fact)
void TIOMediaStart(void);
/* Called on the main queue whenever the feed changed and has a song: makes the music player, which opens the Music page (Addon.m). Without it a
 * song that comes after a start of the app would find no player until something else makes one. Set before TIOMediaStart. */
void TIOMediaSetPlayer(void(^make)(void));
/* The glasses' capability bits from a fresh status that arrived at or after `after` (TDGlassesCapsAfter, 0 otherwise) and a caps
 * refresh (TDGlassesCapsRefresh), set by TDPhoneBridge.m at load. */
void TIOMediaSetCapsSource(uint32_t(^caps)(double after),BOOL(^refresh)(void));
/* The runtime's clock and timers; host tests only (default: systemUptime and dispatch_after on the main queue). */
void TIOMediaSetTimeSource(double(^clock)(void),void(^after)(double seconds,dispatch_block_t block));
/* YES for a TMR: reply or a turbo_media_v1 message; TIOMediaConsume takes both and returns YES for them only. */
BOOL TIOMediaIsMessage(NSDictionary *);
BOOL TIOMediaConsume(NSDictionary *);
/* A message that came while RayNeo had sent nothing yet, so these glasses aren't there for a feature. Of a turbo_media_v1 record only the
 * pair and the song's number are kept, until the pair is there or the link is lost: then its song is asked for (MediaRuntime.m). */
void TIOMediaHeardEarly(NSDictionary *);
/* Music was opened on the glasses: asks them for the song when the feed has none, or not the newest. */
void TIOMediaAskForSong(void);
/* The connected glasses reported TD_CAP_PHONE_MEDIA on this link (latched: see MediaRuntime.m). Main queue only. */
BOOL TIOMediaSupported(void);
/* Why TIOMediaSupported() is NO, for the Music page's status line: @"notConnected" (no glasses on a live link), @"firmware" (a
 * status of these glasses on this link without the media bit, TMG23 or older, kept after it ages out; or no answer to the first
 * status ask within its 3 s limit: stock firmware never answers it), @"checking" (connected, the first ask not yet sent or
 * still inside its limit); nil when supported. */
NSString *TIOMediaUnsupportedReason(void);
/* The glasses' stored switch: the current glasses' last reply, else on. The phone keeps no copy. */
BOOL TIOMediaSwitchOn(void);
/* The link's status (TIOMediaSwitchLink.status) plus @"notUpdating": the glasses marked the feed stopped, and @"noSong": their last set has no text,
 * so nothing plays (NO while the feed is stopped or has no set yet). */
NSDictionary *TIOMediaSwitchStatus(void);
/* The Music page opening: when supported, queries the switch (and, until this link's first reply, again on the back-off);
 * while no status of this link is known, starts asking for one (MediaRuntime.m, the asking). */
void TIOMediaRefresh(void);
/* The Music page shown (YES) or hidden (NO). While shown and the glasses' last answer is on + WAITING, the switch is queried
 * again every 5 s (MediaRuntime.m). */
void TIOMediaPageVisible(BOOL visible);
/* Supported and the switch on: the music player takes the glasses' now playing, its only song source. */
BOOL TIOMediaSourceAvailable(void);
/* The complete track and the latest state, or nil without a complete track: title, artist, album (strings), duration_ms,
 * progress_ms (the position now), playing (BOOL), rate (double, signed), generation, truncated (TMN_TRUNC_* bits: the glasses cut
 * that field to its record size). */
NSDictionary *TIOMediaNowPlaying(void);
#if TIO_WIRE_LOG
/* Wire-log builds only: the feed's counters and the latch, for the Music page's feed rows (MusicUI.m). Numbers and fixed
 * reasons only, never text from a record. Rows: @[label, value] pairs, plain English (a developer view). */
NSDictionary *TIOMediaWireLogSnapshot(void);
NSArray<NSArray<NSString *> *> *TIOMediaWireLogRows(void);
/* Reads the glasses' counters (TMQ1 op 2) page by page for the rows: now, or (now NO) when the last read is 5 s old or the
 * last unanswered read 30 s old. Latched (bit 15), foreground, no firmware stage. */
void TIOMediaWireLogReadCounters(BOOL now);
#endif
