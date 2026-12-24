#import <Foundation/Foundation.h>
#include "media_codec.h"
/* TMG24 music from any app: the glasses' now playing as TMN1 records (cmd "turbo_media_v1" on business 15, one record per
 * message; media_codec.h). Main queue only; the clock is monotonic seconds.
 * - A track is taken only as a complete set of one generation: the TRACK record plus every title, artist and album page it
 *   announces. Each field is the bytes before the first NUL of its joined pages, decoded as UTF-8 only after joining (a
 *   character may straddle two pages). The previous complete track stays until a newer set completes; a set of the current
 *   generation or an older one (serial order) is ignored, and every pending set goes when one completes.
 * - A state record stands alone: playing is AMS play state 1 without the stopped flag, rate is rate100 / 100 (signed),
 *   elapsed is as of arrival (the record has no age field).
 * - A set still incomplete 2 s after its first record asks for a resend (the query block, a TMS: query); after three
 *   such queries the set is dropped. A state record whose generation has no complete or pending set asks too (at most every
 *   2 s), and one behind the current generation also lets an older-numbered set in again (the glasses restarted). */
@interface TIOMediaFeed : NSObject
- (instancetype)initWithClock:(double(^)(void))clock query:(void(^)(void))query;
/* Called after the track or the state changed (not on an ignored or incomplete record). */
@property(nonatomic,copy) void(^changed)(void);
/* title, artist, album (strings), duration_ms, generation, truncated (TMN_TRUNC_* bits); nil before the first complete set. */
@property(nonatomic,readonly) NSDictionary *track;
/* play (AMS state 0..3), playing (BOOL), rate (double), elapsed_ms, stopped (BOOL), at (clock seconds), generation; nil before
 * the first state record. */
@property(nonatomic,readonly) NSDictionary *state;
/* YES while the newest track waits for its own state record: the position here is still the song before's. The glasses send the
 * state right behind the set, so this ends with the next message, or 0.4 s after the set when none comes (no player state). */
@property(nonatomic,readonly) BOOL stateDue;
@property(nonatomic,readonly) NSUInteger pendingSets;
/* Counts for the wire-log build's feed rows: sets completed, sets dropped incomplete (a fourth pending set pushed the oldest
 * out, or three resend queries went unanswered), and resend queries asked for. */
@property(nonatomic,readonly) NSUInteger setsComplete,setsDropped,resendQueries;
/* elapsed + (now - arrival) x rate, in ms, at least 0 and, with a known duration, at most the duration; the stopped flag
 * holds it at elapsed. -1 without a state record. */
- (double)positionMsAt:(double)now;
/* YES when the track or state changed. */
- (BOOL)takeRecord:(const TMNRecord *)record;
/* YES for every turbo_media_v1 message (ours, even when its record is bad or from another device); only the given peer's
 * decoded records are taken. */
- (BOOL)consume:(NSDictionary *)event peer:(NSString *)peer;
/* Sends the 2 s query when due. The feed schedules it itself; tests call it on their own clock. */
- (void)tick;
/* Forgets the track, the state and every pending set (link drop, switch off). */
- (void)clear;
/* A record of this song's set went by unread: waits for the set, and asks for it, as if that record had been taken. */
- (void)expect:(uint32_t)generation;
/* The newest song whose set is not complete, also after its set was dropped; 0 for none. */
@property(nonatomic,readonly) uint32_t wanted;
@end
/* YES for a business-15 messageReceived whose JSON cmd is turbo_media_v1; record is filled when its 64 hex digits decode as
 * a valid TMN1 record (record may be NULL). */
BOOL TIOMediaFeedMessage(NSDictionary *event,TMNRecord *record,BOOL *decoded);
