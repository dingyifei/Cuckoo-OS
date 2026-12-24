#import <Foundation/Foundation.h>
#import "TDPhoneStore.h"
#import "GlassesVersion.h"   // for the enum only
/* Main executor; owns the session independently of any view controller.
 * Does not start automatically, reconnect, reset OTA state or renew leases. */
@interface TDPhoneRun : NSObject
- (instancetype)initWithStore:(TDPhoneStore *)store root:(NSURL *)root
 clock:(NSTimeInterval(^)(void))clock sendStart:(BOOL(^)(uint32_t,uint32_t))start
 sendStop:(void(^)(void))stop;
- (BOOL)start;
- (void)poll;
- (void)stop:(NSString *)reason;
- (BOOL)receive:(NSData *)packet device:(NSString *)device;
- (void)event:(NSString *)code fields:(NSDictionary *)fields;
- (void)checkpoint;
@property(nonatomic,readonly) TDPhoneStore *store;
@property(nonatomic,readonly) BOOL active;
@property(nonatomic,readonly) NSString *status;
@property(nonatomic,readonly) NSString *saveStatus;
@property(nonatomic,readonly) NSTimeInterval remaining;
@property(nonatomic,readonly) NSURL *reportDirectory;
- (NSData *)reportJSON;
- (NSString *)reportMarkdown;
/* Test/offline verification only; do not block the UI with this. */
- (void)waitForWrites;
@end

#include "command.h"
/* YES for one whole command that is the status question (TDQ_STATUS) and nothing else: the only command that may go to the
 * glasses on a host without features. */
BOOL TDStatusQuestion(NSData *packet);
// One-shot metadata and calibration ownership, independent of periodic samples.
/* The headline (a strings.jsonl key) for status[@"backup"]: "Not checked" without an answer that counts now, else the verdict. */
NSString *TDBackupHeadline(NSDictionary *backup);
/* Whether the line about the copy after the last update belongs on the page: never with a refresh state or on Strix OS 1.0.7.22,
 * which doesn't make that copy. Of an unknown Strix OS only glasses that report such a copy get it. */
BOOL TDBackupShowsCopy(NSDictionary *backup,TIOGlassesSystem system);
/* The line "runs on the spare Bluetooth file" (caps bit 18) for a session's status, nil for none. It is a warning, so it stays when
 * its answer is no longer current and then says when that answer was read. */
NSString *TDSpareBluetoothText(NSDictionary *status);
/* The line of the wear-chip check for status[@"sample"], nil for glasses without it (caps bit 21). TMG27 up to 1.0.7.22.1
 * check once per start, at the first status question 20 s or more after it, and repeat that answer; the phone can't ask for another
 * check. Newer firmware doesn't check. */
NSString *TDWearText(NSDictionary *sample);
NSString *TDReadTime(NSDate *at);
/* How the last status question ended. A question waits up to TDStatusFileSeconds for the end of its file, because the glasses can
 * answer only when they have all of it, and then TDAnswerSeconds for the answer. Calibration commands wait TDAnswerSeconds in all. */
#define TDStatusFileSeconds 15
#define TDAnswerSeconds 3
typedef NS_ENUM(NSInteger,TDStatusEnding){
 TDStatusNotEnded,     /* none asked yet, or one is out; also when RayNeo went on to other glasses, which were asked nothing */
 TDStatusAnswered,     /* whatever the answer said, "blocked" too */
 TDStatusSilent,       /* the file arrived, the app stayed in front, the link was not reported down, and no answer came */
 TDStatusNotDelivered, /* RayNeo reported the file as failed */
 TDStatusStuck,        /* no end of the file in time, or RayNeo did not accept it */
 TDStatusInterrupted,  /* the app left the front, the link went down, or nothing was sent */
};
/* Where a firmware install stands (TDGlassesInstall). Stopped: no restart comes. */
typedef NS_ENUM(NSInteger,TDInstall){TDInstallNone,TDInstallConfirmed,TDInstallStarted,TDInstallStopped};
/* What to do after an ending without an answer; nil for the other two. */
NSString *TDStatusEndingText(TDStatusEnding ending);
@interface TDRuntimeSession:NSObject
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed clock:(NSTimeInterval(^)(void))clock send:(BOOL(^)(TDCommand))send;
/* The automatic question: refused while `open` says no. */
- (BOOL)query;
/* The question the user tapped for (only TDGlassesAsk calls it); it doesn't ask `open`. While another status question is out that
 * one counts as tapped, and nothing more is sent. NO: none is out. */
- (BOOL)ask;
@property(nonatomic,copy) BOOL(^open)(void);   /* nil: always */
/* Called when a status question ends. build: the 64 hex digits of an answer ("blocked" names them too), nil for the other endings
 * and for an answer after a lost link. tapped: the user asked for it. */
@property(nonatomic,copy) void(^ended)(TDStatusEnding ending,NSString *build,BOOL tapped);
@property(nonatomic,readonly) TDStatusEnding ending;
@property(nonatomic,readonly) BOOL tapped;        /* the user asked the open or last status question */
@property(nonatomic,readonly) BOOL fileOverdue;   /* a command's file is under way for longer than TDStatusFileSeconds */
@property(nonatomic,readonly) NSString *peer;     /* the glasses this session asks */
- (BOOL)beginCalibration;
- (void)finishCalibration;
- (void)cancelCalibration;
- (void)invalidate;
- (void)poll;
/* The end of a question's file: it arrived (the glasses have TDAnswerSeconds from now), it failed, or RayNeo did not accept it. */
- (void)fileDelivered;
- (void)transportFailed;
- (void)fileNotAccepted;
/* The link went down (YES) or came up (NO), also for the same glasses: they may have restarted or been updated. status[@"backup"] is
 * then no longer the glasses' answer. It is one only while it answers the last status question on this connection: a new question,
 * a refused or failed one, a link change and invalidate end that. It holds "asking" while a question is out, then "older" and
 * "read_at" (NSDate), never a verdict; it is empty when the glasses never reported one. For status[@"spare"] see TDSpareBluetoothText.
 * With a verdict come "refresh" (a TDBackupRefresh, only from glasses that report a backup) and "look", one word for the firmware
 * wizard: verified, previous (a whole backup of an older version), incomplete, running, stalled or unknown. While the glasses say
 * running or stalled (refresh state 1 or 5), "overdue" says whether TDBackupWaitSeconds have passed since the phone first saw one of
 * the two on this connection (the session's clock). A link change, other glasses or an answer about the backup that is neither start
 * the wait anew; a refusal (locked, folded) says nothing about the backup and leaves it. */
- (void)linkChanged:(BOOL)down;
/* The build code (64 hex digits) of the answer that counts now, by the rule at linkChanged:, a "blocked" one too, for it names the build as
 * well. nil without such an answer and for a code of zeros, which no build of ours has. status[@"identity"] is no substitute: it stays
 * when the link changes, and the glasses may have other firmware after that. */
@property(nonatomic,readonly) NSString *currentBuild;
/* The last two from an answer that counts now; else -1 and nil. */
- (int)backupRefresh;
- (NSString *)backupLook;
// Passive guard: never polls, cancels, or sends a queued command.
- (BOOL)idleForOTA;
- (BOOL)receive:(NSData *)packet device:(NSString *)device;
/* A status sample says what the glasses can do only for this long: a reflash in between would change the caps bit, and a stale TMG8 bit must
 * not let a carousel layout reach a TMG7 decoder. The menu layout screen asks again well inside it (TDGlassesCapsRefreshSeconds). */
#define TDGlassesCapsFreshSeconds 300
/* A correct refresh of the recovery backup takes up to 6 minutes; after 8 the page says to restart the glasses once. */
#define TDBackupWaitSeconds 480
#define TDGlassesCapsRefreshSeconds 120
/* Capability bits (diagnostics.h TD_CAP_*) from the last validated status sample of the current peer; 0 until one arrives,
 * once it is older than TDGlassesCapsFreshSeconds, and again as soon as the peer changes. A TMG7 or older peer never sets TD_CAP_MENU_CAROUSEL (the TMG8 bit). */
- (uint32_t)glassesCaps;
/* YES when the connected glasses report the TMG8 caps bit ("glasses report TMG8 caps"). */
- (BOOL)glassesReportTMG8Caps;
/* YES when the connected glasses report the TMG9 caps bit TD_CAP_KNOB_DETENT ("glasses report TMG9 detent caps"): the knob detent D is adjustable and
 * a layout SET may carry it. TMG8 and older glasses never set it. */
- (BOOL)glassesReportTMG9DetentCaps;
/* The detent the glasses reported in the same fresh status sample: the live D (300..600 in steps of 50) from a TMG9 peer, the fixed 300 or 600 an older
 * peer reports, and 0 when no sample is known (none yet, stale, another peer). */
- (uint32_t)glassesDetent;
/* The protocol name of the last validated status sample of the current peer, always "TMG6", or nil until one arrives, once it is
 * older than TDGlassesCapsFreshSeconds, and again as soon as the peer changes. */
- (NSString *)glassesFirmware;
/* The 64-hex-digit build identity of the same fresh status sample, or nil. */
- (NSString *)glassesBuild;
/* glassesCaps, only from a sample that arrived at or after `uptime` (the clock's seconds), else 0. */
- (uint32_t)glassesCapsAfter:(NSTimeInterval)uptime;
@property(nonatomic) BOOL fileBusy;
/* A new file of ours leaves now (TDPhoneBridge.m send:): busy, and fileOverdue counts from now, also when the one before has not ended
 * yet (a STOP queued behind it goes out from the native terminal callback while fileBusy is still YES). */
- (void)fileStarted;
@property(nonatomic,readonly) BOOL pending,holdsLease;
/* The connected glasses answered the last status question on this connection that they can't take one now: they are folded or locked, or
 * show a page they can't leave. NO as soon as another question is out, the link was lost or the app left the front. */
@property(nonatomic,readonly) BOOL refused;
/* The last status question ended as TDStatusSilent, on this connection, with the app in front since then and no newer question. */
@property(nonatomic,readonly) BOOL silent;
@property(nonatomic,copy) void(^silentChanged)(void);   /* called while the session is still changing: ask it later */
/* The last status question got no answer, whatever the ending. NO before the first question, while one is out and after an answer. */
@property(nonatomic,readonly) BOOL unanswered;
/* "sample": the last whole answer. "identity": firmware label and build of the last answer, also of one that refused ("blocked"). */
@property(nonatomic,readonly) NSDictionary *status;
@end
