#import <Foundation/Foundation.h>
#import "BatteryInfo.h"
/* The battery log (C29, phone only): while recording, the phone samples the existing TMG18/TMG19 readout of both
 * gauges on a fixed interval and appends one JSON line per sample to a file the owner can share. It sends the readout's
 * page reads and, on TMG20 glasses (C30), one LIMIT QUERY after each sample's pages, which reads the limit's status and
 * changes nothing. Nothing it sends writes to a chip.
 *
 * The file is JSON Lines (one object per line), format 1:
 *   {"type":"start", time, t, format, interval_s, caps, pages, registers}  registers: per page, "0x006 RepSOC" or null
 *   {"type":"sample", n, time, t, duration_s, result, note, left, right[, limit]}   left/right null when nothing was sent;
 *     result "partial" (C30) when a readable side came back with fewer pages than the start line's, the note says how many;
 *     limit (C30, TMG20 glasses): the limit's status from a QUERY sent after the pages (the fields of a limit line)
 *     side: decoded values (null when the word was not read) and "pages": [{page, sent, at, valid, words}], each
 *     word four hex digits or null; sent and at are the phone's clock when the page's request left and its reply came
 *   {"type":"hold", time, t, op, periods, result, active, left_s, skips_left, skips_right, reason, reason_text, cap}
 *   {"type":"limit", time, t, query, target, report, full, result, armed_target, report_on, full_in_force, held_left,
 *     held_right, would_answer_100, charger_asked_s, charger_answer_pct, left_level_pct, right_level_pct, left_why,
 *     right_why, source}   (C30: a LIMIT that sets something and its reply; QUERYs are never written as limit lines, so
     query is always false here, and a sample's own QUERY goes into its sample line; charger_asked_s null = not asked since the glasses started,
 *     254 = that long or longer; source none, usb or box, box being the charging case or the TypeC clip)
 *   {"type":"stop", time, t, why, samples}
 * time is ISO 8601 with the phone's UTC offset and milliseconds; t is the same moment in seconds since 1970. No device
 * ID, serial number, peer name or pairing data is written. */

/* The text of one side for a sample line: decoded values and the raw pages. Pure; for tests. */
NSDictionary *TIOBatteryLogSide(const TIOBatterySide *side);
/* The register names by page, as the start line gives them. */
NSArray *TIOBatteryLogRegisters(void);
/* One object as one line: sorted keys, no spaces, ending in a newline. */
NSData *TIOBatteryLogLine(NSDictionary *object);
/* The fields of a limit line, added to h: what was sent (target, flags) and, for an OK reply, the TBL_W_* words. */
NSDictionary *TIOBatteryLogLimit(NSMutableDictionary *h,unsigned target,unsigned flags,unsigned result,const uint16_t *words);
/* Pages of a side that came back (an unreadable side counts all, as its later pages were never asked). */
unsigned TIOBatteryLogPages(const TIOBatterySide *side);
/* The result names the file uses: ok, blocked, invalid, unsafe, no_reply, not_sent (and "partial" on a sample line). */
NSString *TIOBatteryLogResult(unsigned result);

@interface TIOBatteryRecorder:NSObject
/* dir: where log files go (created when needed); clock: the wall clock (tests pass a fixed one). */
- (instancetype)initWithLink:(TIOBatteryLink *)link directory:(NSURL *)dir clock:(NSDate *(^)(void))clock;
@property(nonatomic,readonly) BOOL recording;
@property(nonatomic,readonly) NSURL *file;          /* the file being written, or the last one written; nil before */
@property(nonatomic,readonly) NSUInteger samples;   /* samples written to the current or last file */
@property(nonatomic,readonly) NSDate *lastSample;
/* Seconds from the start of one sample to the start of the next; a sample that runs longer is followed after
 * minimumGap. Defaults 5 and 1. */
@property(nonatomic) double interval,minimumGap;
/* Keep at most this many log files; the oldest go first when a new one starts. Default 20. */
@property(nonatomic) NSUInteger keepFiles;
/* Called on the main queue after every line written and on start and stop. */
@property(nonatomic,copy) void(^changed)(void);
/* Starts a new file with its start line and takes the first sample at once. NO (and nothing written) when the file
 * cannot be created; caps are the glasses' capability word for the start line. */
- (BOOL)startWithCaps:(uint32_t)caps;
/* Writes the stop line and ends the schedule. A sample under way is still written when it ends. */
- (void)stop:(NSString *)why;
/* Runs block now when neither a log sample nor another request holds the link; otherwise queues it and runs it once
 * they have ended. Queued blocks run in order, each after the request of the one before has ended, and none is dropped
 * (C30; C29 kept one and dropped the older). Hold and limit requests go through here so they never collide. */
- (void)whenIdle:(void(^)(void))block;
/* Takes one sample now (tests; the schedule calls it). */
- (void)sampleNow;
@end
