#import <Foundation/Foundation.h>
#include "lock_codec.h"
/* The glasses PIN lock on the phone (docs/lock-design.md §4, §5). The TLK:/TKA: records come from lock_codec.c, which is
 * byte-identical with the firmware copy. Nothing about the lock is kept on the phone except the "Stay unlocked while worn"
 * switch and its early-drop counter (TIOLockMotion) and which glasses have shown the lock (TIOGlassesLockLink.seen); the
 * state shown is the glasses' last reply, read again on every visit. */

typedef NS_ENUM(NSUInteger,TIOLockPhase){TIOLockPhaseUnknown,TIOLockPhaseOff,TIOLockPhaseUnlocked,TIOLockPhaseLocked};
/* The page as the last reply describes it. */
typedef struct {
 TIOLockPhase phase;
 BOOL lockOn;                 /* the "Lock with PIN" switch */
 BOOL damaged;                /* both copies of the lock record damaged: the glasses stay locked until the phone unlocks or sets a PIN */
 BOOL showUnlock,showLockNow; /* the filled "Unlock glasses" while locked, the secondary "Lock now" while unlocked */
 unsigned wrong;              /* wrong tries not yet dismissed on the phone, also from before earlier unlocks; 0 hides the warning */
 unsigned foldMin,idleMin;
 BOOL motionSupported,motionOn;
} TIOLockModel;
/* What the page shows (TIOGlassesLockLink.page): its card and controls, or the unavailable page with one of three causes. */
typedef NS_ENUM(NSUInteger,TIOLockPage){TIOLockPageCard,TIOLockPageNotConnected,TIOLockPageNoAnswer,TIOLockPageNeedsFirmware};
/* NULL: nothing read yet (phase Unknown, every action hidden). */
TIOLockModel TIOLockModelFromReply(const TLKReply *reply);
/* String id of the phase word ("Off", "Unlocked", "Locked"); nil for Unknown. */
NSString *TIOLockPhaseTextId(TIOLockPhase phase);
/* String id of the line under "When idle": nil for glasses with head motion; without it worn glasses lock too, and while
 * "Stay unlocked while worn" is on (wornWanted), whose row is then hidden, the line says why. */
NSString *TIOLockIdleDetailId(TIOLockModel model,BOOL wornWanted);
/* String id of the lock page's head-motion line from the reply flags: "Head motion: on" or "Head motion: off since restart"
 * (the glasses forget it at every restart until MOTION_ON), or "Head motion: not supported on this firmware". */
NSString *TIOLockMotionLineId(TIOLockModel model);
/* The line under "When idle" for glasses without head motion: the "not supported" line, then TIOLockIdleDetailId's text.
 * nil for glasses with head motion (their worn row has the line). */
NSString *TIOLockIdleDetailText(TIOLockModel model,BOOL wornWanted);
/* Developer › Glasses runtime: the head-motion check (TLK_OP_DIAG), read only. Silence means that the firmware has no such check
 * (glasses before TMG27 drop the question); it is no error and nothing is asked again by itself. */
typedef NS_ENUM(NSUInteger,TIOLockCheck){TIOLockCheckNotRead,TIOLockCheckAsking,TIOLockCheckAnswered,TIOLockCheckNoAnswer};
/* The rows for it, each @[title, value, accessibility id]. reply: for TIOLockCheckAnswered. */
NSArray<NSArray<NSString *> *> *TIOLockCheckRows(TIOLockCheck check,const TLKReply *reply);
/* YES when caps (diagnostics TD_CAP_*) carry TD_CAP_PIN_LOCK. */
BOOL TIOLockCapsSupported(uint32_t caps);
/* Four ASCII digits into pin[4]; NO for anything else. */
BOOL TIOLockParsePin(NSString *text,uint8_t pin[4]);

/* lastResult when the command never reached the glasses or no reply came. */
enum {TIOLockResultNotSent=0xff,TIOLockResultNoReply=0xfe};
extern const double TIOLockReplySeconds;   /* a command without a reply after this is ended as unknown; never resent */
extern const double TIOLockTokenUseSeconds; /* a QUERY token is used only this long (the glasses accept it for 120 s) */

@interface TIOGlassesLockLink:NSObject
@property(nonatomic,readonly) BOOL busy;
/* The connected glasses report TD_CAP_PIN_LOCK, or this phone has seen the lock on them before (seen). Without either
 * nothing but a first QUERY (undecided) is encoded or sent. The glasses refuse the diagnostics status read while locked, so the caps sample goes stale
 * exactly when Unlock is needed: once seen, the TLK: QUERY answer is the live state. A fresh sample
 * without the bit (other firmware) forgets them again. */
@property(nonatomic,readonly) BOOL supported;
/* Connected glasses with no caps sample and not remembered (first contact while locked: the status read is refused).
 * Only a QUERY is sent; a valid TKA: reply proves the lock and remembers the glasses. undecided stays YES until that
 * QUERY goes unanswered or a fresh sample without the bit arrives, so the page and the hub treat them as possibly
 * locked, not as lacking the lock. */
@property(nonatomic,readonly) BOOL undecided;
/* Where the glasses that have shown the lock are remembered (key "lockPeers"); nil: the live caps only. */
@property(nonatomic,strong) NSUserDefaults *seen;
/* Glasses are connected (a peer). */
@property(nonatomic,readonly) BOOL connected;
/* A glasses update was started since the app was opened. From then on allowed stays NO until RayNeo is opened again, or
 * until the glasses have restarted after it (TIOLockFlashWatch, in GlassesLockUI.m's allowed, quiet and this block), so nothing is
 * sent, the page says what to do, and the state read before the update is no longer known. nil: never. */
@property(nonatomic,copy) BOOL(^updateStarted)(void);
@property(nonatomic,readonly) BOOL updating;   /* what updateStarted says now */
/* Needs newer firmware only for glasses whose status said that they have no lock. Glasses that gave no answer at all get
 * No answer, since the one question may have been lost or the glasses may have just started. */
@property(nonatomic,readonly) TIOLockPage page;
/* A reply from the connected glasses is known; state and model describe it. */
@property(nonatomic,readonly) BOOL known;
@property(nonatomic,readonly) TLKReply state;
@property(nonatomic,readonly) TIOLockModel model;
/* The outcome of the last command as a sentence for the page footer; nil after a plain successful read. */
@property(nonatomic,readonly) NSString *note;
@property(nonatomic,readonly) unsigned lastOp,lastResult;
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed clock:(double(^)(void))clock caps:(uint32_t(^)(void))caps send:(BOOL(^)(NSData *))send;
- (void)query:(void(^)(void))done;
/* Every change reads a fresh token first (QUERY), then sends the one command with it. A refused or lost command is never resent. */
- (void)unlock:(void(^)(void))done;
/* Called after done once the glasses accepted an UNLOCK (OK, and no longer locked); never for another command, a refusal or
 * a missing reply. */
@property(nonatomic,copy) void(^unlocked)(void);
- (void)lockNow:(void(^)(void))done;
- (void)setPin:(NSString *)digits done:(void(^)(void))done;
- (void)setFold:(NSUInteger)fold idle:(NSUInteger)idle done:(void(^)(void))done;
- (void)disable:(void(^)(void))done;
/* Dismiss. shown: the count of wrong tries that the user saw. Always reads the glasses first, and clears the count there only when it is
 * still shown. Any other count, also a lower one, can have tries that the user did not see: it stays, and model has it. */
- (void)acknowledgeFailuresShown:(unsigned)shown done:(void(^)(void))done;
/* Only when the glasses report "motion supported"; otherwise it ends at once with lastResult TLK_R_REFUSED and nothing sent. */
- (void)motionOn:(void(^)(void))done;
/* Asks for the head-motion check once. Apart from the commands above: it takes no token, doesn't count as busy and leaves state, note,
 * lastOp and lastResult alone, so it can't get in the way of a QUERY and the MOTION_ON after it. Keeps `allowed` (never quiet). */
- (void)readCheck;
@property(nonatomic,readonly) TIOLockCheck check;   /* of the connected glasses */
@property(nonatomic,readonly) TLKReply checkReply;
- (BOOL)consume:(NSDictionary *)event;
- (void)cancel;
/* While `allowed` says no, QUERY and MOTION_ON may still go out when this says yes. GlassesLockUI.m makes
 * `allowed` the foreground and no blocking update, and this the second part alone, so head motion can be switched on with the app in
 * the background. UNLOCK, LOCK_NOW, SET_PIN, SET_TIME, DISABLE and ACK_FAILURES keep `allowed`. nil: no exception. Everything still
 * leaves only through `send`, the one function on business 15, and so through the gate of known glasses (ProtocolContext.h). */
@property(nonatomic,copy) BOOL(^quiet)(void);
- (BOOL)allows:(unsigned)op;
/* The app entered the background: like cancel, but a QUERY or MOTION_ON that `quiet` allows goes on. */
- (void)leave;
@end
BOOL TIOGlassesLockIsReply(NSDictionary *event);

/* "Stay unlocked while worn": the phone's switch and its early-drop counter. When the link drops within 60 s of a
 * MOTION_ON that the glasses accepted, that counts; two such drops in a row switch it off and leave a reason. A link that
 * stays up 60 s, or the user turning the switch on again, starts the count over. */
extern const double TIOLockEarlyDropSeconds;
@interface TIOLockMotion:NSObject
@property(nonatomic) BOOL wanted;
@property(nonatomic,readonly) NSUInteger earlyDrops;
/* YES after the switch was turned off by two early drops, until the user turns it on again. */
@property(nonatomic,readonly) BOOL offAfterDrops;
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults clock:(double(^)(void))clock;
- (void)motionAccepted;   /* the glasses answered OK to MOTION_ON */
- (void)linkDropped;      /* the glasses link went away (link down, or the peer changed or gone) */
- (void)linkSurvived;     /* call when the link is still up: 60 s after an accepted MOTION_ON the count starts over */
@end

/* When a glasses update that was started stops blocking the lock. The flash gate stays "started" until RayNeo is opened again
 * (ExperimentalOTAFlash.m, not changed for this), but once the glasses have restarted nothing of that session can still be under way.
 * Restarted means: their link was lost while the update was started, no update piece was let through since, and they have told RayNeo
 * their OS version on the new link (TIOGlassesKnown versionOf:, which a lost link clears). A piece let through after the loss means
 * the transfer went on: blocked again until the next loss. Main thread. */
@interface TIOLockFlashWatch:NSObject
/* The pair's link was reported down. started: the flash gate at stage 2 or 3; pieces: its validatedSlices. */
- (void)linkLost:(NSString *)pair started:(BOOL)started pieces:(NSUInteger)pieces;
/* NO when nothing is started, else YES until the pair has restarted as above. version: the version told on the current link, or nil. */
- (BOOL)blocks:(NSString *)pair started:(BOOL)started pieces:(NSUInteger)pieces version:(NSString *)version;
@end

/* Switches head motion on again by itself. Each trigger (the app became active, the
 * link came up, other glasses) reads the state (QUERY) and sends MOTION_ON only if the reply says the lock is on and motion is
 * supported but off while "Stay unlocked while worn" is on: the page's own rule, made automatic. A refused, busy or
 * unanswered attempt (the link busy, nothing sent, no answer, or the glasses answering blocked, unavailable or session) is tried again
 * after TIOLockArmRetrySeconds, at most TIOLockArmRetries times per trigger; each try reads the state first. open: the glasses are known and connected and have shown the lock; while it says
 * no nothing is sent. later: dispatch_after on the main queue (a test passes its own). */
extern const double TIOLockArmRetrySeconds;
extern const NSUInteger TIOLockArmRetries;
@interface TIOLockArming:NSObject
- (instancetype)initWithLink:(TIOGlassesLockLink *)link motion:(TIOLockMotion *)motion peer:(NSString *(^)(void))peer open:(BOOL(^)(void))open later:(void(^)(double seconds,dispatch_block_t work))later;
- (void)arm;
@property(nonatomic,readonly) NSUInteger retries;   /* retries scheduled since the last trigger */
@end
