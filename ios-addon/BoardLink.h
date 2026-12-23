#import <Foundation/Foundation.h>
#import "BoardDraft.h"
/* Reads the dashboard layout from the glasses, sends one and goes back to the built-in one, in the messages of board/tb_cfg.h.
 * One packet is out at a time; -tick drives the deadlines. Nothing is sent without a tap or an open page, and nothing is repeated
 * in the background. Main thread only, but for TIOBoardIsReply. */

/* What runs or ran last. */
typedef NS_ENUM(NSInteger,TIOBoardWork){TIOBoardWorkNone,TIOBoardWorkRead,TIOBoardWorkSend,TIOBoardWorkReset};
/* Checking: a COMMIT or RESET is out, or its outcome is being asked for. */
typedef NS_ENUM(NSInteger,TIOBoardPhase){TIOBoardPhaseIdle,TIOBoardPhaseReading,TIOBoardPhaseSending,TIOBoardPhaseChecking};
/* What a page has to ask before a send: which of two layouts to keep, whether to replace one that this app cannot read, whether to
 * send a layout again that the glasses have set aside. */
typedef NS_ENUM(NSInteger,TIOBoardQuestion){TIOBoardQuestionNone,TIOBoardQuestionTwoLayouts,TIOBoardQuestionForeign,TIOBoardQuestionSameAgain};
/* How the last work ended. */
typedef NS_ENUM(NSInteger,TIOBoardOutcome){
 TIOBoardOutcomeNone,
 TIOBoardOutcomeSaved,            /* only after the glasses confirmed it, or a read-back that is equal */
 TIOBoardOutcomeResetDone,
 TIOBoardOutcomeNotSaved,         /* the glasses did not store it */
 TIOBoardOutcomeFailed,
 TIOBoardOutcomeNoAnswer,
 TIOBoardOutcomeBlocked,          /* folded, locked, another app on top, or an update */
 TIOBoardOutcomeBusy,             /* another phone's transfer */
 TIOBoardOutcomeChangedOnGlasses,
 TIOBoardOutcomeDamaged,
 TIOBoardOutcomeRefused,          /* the glasses' check: code and offset say what */
 TIOBoardOutcomeStorage,
 TIOBoardOutcomeUnknown,          /* it may be stored; the next question settles it */
 TIOBoardOutcomeForeign,          /* the glasses hold a layout that this app cannot read */
 TIOBoardOutcomeNeedsFirmware,
 TIOBoardOutcomeNotInUse,         /* stored, but the glasses use the built-in one */
 TIOBoardOutcomeBoardOff,         /* the glasses have the dashboard switched off on this start */
 TIOBoardOutcomeNotReady,         /* the glasses can't say yet whether they use a stored layout */
 TIOBoardOutcomePhoneFault,
 TIOBoardOutcomeCancelled,
 TIOBoardOutcomeAppLeft,
 TIOBoardOutcomeLinkLost
};
/* What the glasses' boot guard says about the dashboard and a stored layout. */
typedef NS_ENUM(NSInteger,TIOBoardGuardState){
 TIOBoardGuardUnread,         /* no QUERY answered yet */
 TIOBoardGuardNormal,
 TIOBoardGuardSetAside,       /* a stored layout is not used after early restarts */
 TIOBoardGuardOff,            /* the dashboard is switched off */
 TIOBoardGuardBackNextStart,  /* it comes back when the glasses next start */
 TIOBoardGuardNotKnown        /* the glasses can't say yet */
};
typedef struct {TIOBoardGuardState state;uint8_t off,count,cleanOff,retries;} TIOBoardGuard;
/* From b and c of a QUERY that was answered OK. The one reader of these bits. */
TIOBoardGuard TIOBoardGuardOf(uint32_t b,uint32_t c);
/* Whether Main can show the title of the song that plays on the iPhone. */
typedef NS_ENUM(NSInteger,TIOBoardSong){TIOBoardSongNotKnown,TIOBoardSongNo,TIOBoardSongYes};

@interface TIOBoardLink:NSObject
/* can: the connected glasses say that they take a layout. Without that, without a pair or while allowed says NO nothing is sent. */
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed can:(BOOL(^)(void))can clock:(double(^)(void))clock send:(BOOL(^)(NSData *))send drafts:(TIOBoardDraft *)drafts;
/* These three return NO, and send nothing, when they can't start. confirmed: the user said yes to `question`. */
- (BOOL)read;
- (BOOL)sendDraft:(BOOL)confirmed;
- (BOOL)reset;
- (void)cancel;   /* the user's; only while canCancel */
- (void)leave;    /* the app enters the background */
- (void)tick;
- (BOOL)consume:(NSDictionary *)event;
@property(nonatomic,copy) void(^changed)(void);
@property(nonatomic,readonly) BOOL busy,canCancel;
@property(nonatomic,readonly) NSUInteger step,steps;   /* of a send */
@property(nonatomic,readonly) TIOBoardWork work;
@property(nonatomic,readonly) TIOBoardPhase phase;
@property(nonatomic,readonly) TIOBoardOutcome outcome;
@property(nonatomic,readonly) TIOBoardQuestion question;
@property(nonatomic,readonly) unsigned result,code;    /* the glasses' last result, and for Refused the checker's reason */
@property(nonatomic,readonly) size_t offset;           /* for Refused: the byte, for tio_board_place */
@property(nonatomic,readonly) TIOBoardGuard guard;
@property(nonatomic,readonly) TIOBoardSong song;       /* from the last QUERY that was answered OK; not known until then, and for another pair */
@end
/* A reply of this family by its form alone. Any thread; touches no state. */
BOOL TIOBoardIsReply(NSDictionary *event);
