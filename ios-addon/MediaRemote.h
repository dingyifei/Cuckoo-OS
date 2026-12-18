#import <Foundation/Foundation.h>
#include <stdint.h>
#include "media_codec.h"
/* TMG25 controls for music from any app: the phone asks the glasses to write one AMS Remote Command to the iPhone (TMQ1 op 3
 * over the TMS: carrier, one TMR1 op 3 reply over TMR:, and a second one, TMR_LATE, only after TMR_NO_ANSWER; media_codec.h).
 * Main queue only. The clock is monotonic seconds and the timers go through `after`, so host tests run on virtual time.
 *
 * Support is learned per link from the glasses' answer, never from a caps bit: one probe (command TMQ_RC_PROBE, origin 0) on
 * a link that is allowed to send. Firmware before TMG25 drops op 3 without a reply, so a probe with no answer within
 * TIOMediaRemoteProbeSeconds reads "no controls" (TIOMediaRemoteNo): that is never shown as an error. Any op 3 answer of ours
 * on the link, a late one included, reads TIOMediaRemoteYes and carries the glasses' current flags, live state and the
 * iPhone's supported list. -reset forgets it all (a new link, another peer).
 *
 * One command at a time, each with a new request id (never reused, never 0): a command is out from its send until its final
 * answer, TIOMediaRemoteReplySeconds without one, or (after TMR_NO_ANSWER) its TMR_LATE or TIOMediaRemoteLateSeconds. Nothing
 * is ever sent again on the phone's own initiative: no retry, no resend after a timeout, and no probe while a command is out
 * (a probe would make the command's request no longer the glasses' newest). A command answered TMR_BUSY is done here; the
 * user's next press goes as a new request id (the TMG25 contract: a BUSY'd command is sent again only as a NEW id, since the
 * glasses may answer a same-id retry with their cached BUSY). TMR_STALE with status TMR_STALE_OLDER (0xfe, media_codec.h) says
 * "this older request id was not written again" (the TMG25 fix's ring of the last 8 posted ids): it proves nothing about the
 * first write, a real TMR_LATE may still follow, so it changes nothing here: the command keeps the state it had until its
 * TMR_LATE or the phone's own time ends. This client never sends an id twice, so it expects none. Only Play, Pause, Next, Previous and the two skips
 * are sent; never Toggle. A reply counts only when it comes from the current peer and answers this link's newest probe or command with the
 * same command and origin. */
typedef NS_ENUM(NSInteger,TIOMediaRemoteSupport){
 TIOMediaRemoteUnknown,   // not asked on this link yet
 TIOMediaRemoteAsking,    // the link's first probe is out, no answer yet
 TIOMediaRemoteYes,       // the glasses answered op 3 on this link (TMG25 and later)
 TIOMediaRemoteNo         // no answer to the probe in time: glasses before TMG25 (a late answer still turns it to Yes)
};
/* AMS's "skip forward" and "skip backward" (RemoteCommandIDs 9 and 10): a podcast's or a video's jump of some seconds, as far as the app
 * makes it. Sent only after the playing app's list refused Next or Previous for a lens key (MusicPlayer.m remoteAnswered). */
enum{TIOMediaRemoteSkipForward=9,TIOMediaRemoteSkipBackward=10};
/* What became of a command (TIOMediaRemoteLink.last[@"outcome"]):
 *   Pending      sent, no answer yet
 *   OK           the iPhone accepted the write (TMR_OK, or TMR_LATE with status 0). It reached the playing app, which may still
 *                ignore it: the feed shows what really happened.
 *   NoAnswer     written or being written with no answer from the iPhone yet (TMR_NO_ANSWER), or no reply from the glasses within
 *                the phone's time: it may still take effect.
 *   Failed       the write did not succeed (TMR_WRITE_FAILED, or TMR_LATE with a non-zero status). The status is the write
 *                status of media_codec.h (the iPhone's ATT code on 1.0.6.11 glasses, stock's mapped code, 1 for most refusals, on
 *                1.0.7.22), or the low byte of a write call the glasses' stack refused at once; the page shows the number and
 *                names no cause (the TMG25 contract: 0x85 is the same code for an app error and a dropped link).
 *   Unsupported  the iPhone's list for the playing app lacks this command (TMR_UNSUPPORTED); nothing was written.
 *   Busy         an earlier command was still out (TMR_BUSY).
 *   Stale        the glasses dropped this one unwritten (TMR_STALE with status 0xff: their control thread did not take it in
 *                time). TMR_STALE with TMR_STALE_OLDER (0xfe) is no outcome at all: see above.
 *   NotReady     AMS is not running with a Remote Command on this link (TMR_NOT_READY, status = the TMR_WHY_* bits).
 *   NotSent      the transport refused the record. */
typedef NS_ENUM(NSInteger,TIOMediaRemoteOutcome){
 TIOMediaRemotePending,TIOMediaRemoteOK,TIOMediaRemoteNoAnswer,TIOMediaRemoteFailed,TIOMediaRemoteUnsupported,TIOMediaRemoteBusy,
 TIOMediaRemoteNotReady,TIOMediaRemoteNotSent,TIOMediaRemoteStale
};
FOUNDATION_EXPORT const double TIOMediaRemoteProbeSeconds;   // 6: the firmware brief asks for at least 5 s
FOUNDATION_EXPORT const double TIOMediaRemoteReplySeconds;   // 6: a command's first answer
FOUNDATION_EXPORT const double TIOMediaRemoteLateSeconds;    // 10: the wait for TMR_LATE after TMR_NO_ANSWER (the emulator saw 7.4 s)

@interface TIOMediaRemoteLink:NSObject
@property(nonatomic,readonly) TIOMediaRemoteSupport support;
/* The last op 3 answer's TMR_RC_* flags, live state (TMR_LIVE_*) and supported mask (bit n = RemoteCommandID n, meaningful with
 * TMR_RC_LIST); 0 before one on this link. */
@property(nonatomic,readonly) uint8_t flags,live;
@property(nonatomic,readonly) uint16_t supported;
/* A command is out (see above). */
@property(nonatomic,readonly) BOOL busy;
/* The link's newest command: command, origin, request, outcome (TIOMediaRemoteOutcome), result (the TMR_* code, -1 when none
 * came), status (the reply's byte 14, 0xff none), late (the outcome came with TMR_LATE or after the phone's time), at (the
 * clock when the outcome was set). nil before one on this link. */
@property(nonatomic,readonly) NSDictionary *last;
/* Replies that were ours, counted from the start (any link). */
@property(nonatomic,readonly) NSUInteger answers;
/* Called when support, busy or last changes. It can run inside a getter, so whoever shows the state reloads it later. */
@property(nonatomic,copy) void(^changed)(void);
/* Called with -last each time a command's outcome is set or changes (a late answer included). */
@property(nonatomic,copy) void(^answered)(NSDictionary *last);
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed clock:(double(^)(void))clock
                       after:(void(^)(double seconds,dispatch_block_t block))after send:(BOOL(^)(NSData *))send;
/* The iPhone's known list does not exclude the command (no list, or an empty one, excludes nothing). */
- (BOOL)allows:(uint8_t)command;
/* The link's first probe: only while support is Unknown, allowed, with a peer and no command out. NO when nothing was sent. */
- (BOOL)probe;
/* Asks again when support is Yes or No, the last answer (or the probe's time-out) is at least `age` seconds old, no probe and no
 * command is out. Support stays as it is until an answer comes. NO when nothing was sent. */
- (BOOL)reprobe:(double)age;
/* Sends Play, Pause, Next, Previous or a skip with origin TMQ_FROM_PHONE or TMQ_FROM_LENS. Only with support Yes, allowed, a peer and no
 * command out. NO when nothing was sent (a transport refusal sets last's outcome to NotSent). */
- (BOOL)send:(uint8_t)command origin:(uint8_t)origin;
/* YES for every op 3 TMR: reply (ours), matched or not. */
- (BOOL)consume:(NSDictionary *)event;
/* A new link: support Unknown, the probe forgotten, and a command still out with no answer yet settled as NoAnswer (answered is
 * called) before it is forgotten; one waiting for TMR_LATE, already answered NoAnswer, is only forgotten. Late answers for the old
 * link no longer count. A peer change does the same. */
- (void)reset;
@end
/* An op 3 TMR: reply, decoded (op 3 only). */
BOOL TIOMediaRemoteDecodeReply(NSDictionary *event,TMRReply *reply);

/* The app's one remote link (MediaRuntime.m). The glasses are probed once per link once they are latched (bit 15 or a TMN1
 * record), again when the Music page opens and the last answer is 30 s old, and the link is reset with the latch. Sends need
 * the latch and no firmware stage; unlike the switch query they are not held back while the app is in the background (a lens
 * key usually arrives with the phone in a pocket). */
FOUNDATION_EXPORT NSNotificationName const TIOMediaRemoteDidAnswerNotification;   // main queue, after the fact; userInfo: the link's last
BOOL TIOMediaRemoteSend(uint8_t command,uint8_t origin);
BOOL TIOMediaRemoteAllows(uint8_t command);
/* support (TIOMediaRemoteSupport), flags, live, supported, busy, and last when there is one. */
NSDictionary *TIOMediaRemoteState(void);
