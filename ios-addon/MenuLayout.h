#import <Foundation/Foundation.h>
/* Capability bits (diagnostics.h TD_CAP_*) the connected glasses reported in their last validated status sample, 0 when
 * none is known for the current peer. TMG7 and older glasses never set TD_CAP_MENU_CAROUSEL (the TMG8 bit). */
typedef uint32_t (^TIOGlassesCapsSource)(void);
/* Installed once by the diagnostics bridge; the four-argument initializer below reads it. */
void TIOMenuLayoutSetCapsSource(TIOGlassesCapsSource source);

@interface TIOMenuLayoutLink:NSObject
@property(nonatomic,readonly) BOOL busy,ready;
/* The stored layout the glasses confirmed: 1 carousel (TMG8 only), 2 or 3 grid rows; 0 when unknown. */
@property(nonatomic,readonly) NSUInteger rows;
@property(nonatomic,readonly) NSString *note;
/* YES when the connected glasses report the TMG8 caps bit. The carousel (layout 1) is offered and written only then. */
@property(nonatomic,readonly) BOOL glassesReportTMG8Caps;
/* YES when the connected glasses report the TMG9 caps bit (TD_CAP_KNOB_DETENT). A layout SET may carry the knob detent D only then. */
@property(nonatomic,readonly) BOOL glassesReportTMG9DetentCaps;
/* YES when the connected glasses report TD_CAP_KNOB_FAST. Only then is the fast-turn setting asked for or written. */
@property(nonatomic,readonly) BOOL glassesReportFastTurnCaps;
/* The fast-turn level (menu_config.h TML_FAST_*) these glasses last confirmed, -1 while none is known. */
@property(nonatomic,readonly) NSInteger fastTurns;
/* YES when these glasses report the setting, their level is not known and the link is free: the status sample came after the read that would
 * have asked for the level, so one more query brings it. */
@property(nonatomic,readonly) BOOL fastTurnsUnread;
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed clock:(double(^)(void))clock send:(BOOL(^)(NSData *))send;
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed clock:(double(^)(void))clock caps:(TIOGlassesCapsSource)caps send:(BOOL(^)(NSData *))send;
- (void)query:(void(^)(void))done;
- (void)choose:(NSUInteger)rows done:(void(^)(void))done;
/* Writes the knob detent D (300..600 in steps of 50) with the layout the glasses confirmed (the SET names a layout, so it re-sends that one). Only for a
 * TMG9 peer: any other peer, or a D outside the range, is refused before anything is encoded or sent. The glasses' reply confirms the layout only; the
 * new D is confirmed by reading the status "detent" back (TDGlassesDetent). */
- (void)chooseDetent:(NSUInteger)detent done:(void(^)(void))done;
/* Writes the fast-turn level with the layout the glasses confirmed, which it re-sends, as chooseDetent: does. The reply carries the level the
 * glasses stored, so fastTurns afterwards is the confirmation. Refused before anything is sent for glasses without the capability. */
- (void)chooseFastTurns:(NSUInteger)level done:(void(^)(void))done;
- (BOOL)consume:(NSDictionary *)event;
- (void)cancel;
@end
BOOL TIOMenuLayoutIsReply(NSDictionary *);
BOOL TIOMenuLayoutConsume(NSDictionary *);

/* The knob step setting (TMG9): applies a new detent D through the layout link and confirms it by reading the status "detent" back. Nothing is
 * shown as changed until the glasses report the new value: the SET reply only confirms the layout, so Pending lasts until the status says D, and
 * Failed means the layout reply was refused/missing or the status never reported D within the read-back window. No automatic retry. */
typedef NS_ENUM(NSUInteger,TIOKnobStepState){TIOKnobStepIdle,TIOKnobStepPending,TIOKnobStepConfirmed,TIOKnobStepFailed};
extern const double TIOKnobStepReadbackSeconds; /* from the layout reply to the status that must report D */
extern const double TIOKnobStepDeadlineSeconds; /* from apply to the end of the whole attempt */
@interface TIOKnobStep:NSObject
@property(nonatomic,readonly) TIOKnobStepState state;
@property(nonatomic,readonly) NSUInteger target; /* the D being applied, or last applied */
/* YES when the connected glasses report TD_CAP_KNOB_DETENT. Without it the setting is shown disabled and apply: refuses. */
@property(nonatomic,readonly) BOOL enabled;
/* reported: the fresh status "detent" (0 when unknown); refresh: asks the glasses for a new status sample (may decline). */
- (instancetype)initWithLink:(TIOMenuLayoutLink *)link reported:(uint32_t(^)(void))reported refresh:(BOOL(^)(void))refresh clock:(double(^)(void))clock;
/* NO (nothing sent, state unchanged) when not enabled, not 300..600 in steps of 50, already pending, the link is busy or D is already what the glasses report. */
- (BOOL)apply:(NSUInteger)detent;
/* Drives the read-back and the deadlines; call it about once a second while the screen is visible. */
- (void)poll;
/* Back to Idle (a new draft value was chosen); ignored while pending. */
- (void)reset;
@end

// Same one-shot transaction ownership as row settings; no optimistic save.
@interface TIOTileLayoutLink:NSObject
@property(nonatomic,readonly) BOOL busy,ready;
@property(nonatomic,readonly) NSArray<NSNumber *> *order;
@property(nonatomic,readonly) NSUInteger hide;
@property(nonatomic,readonly) NSString *note;
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed clock:(double(^)(void))clock send:(BOOL(^)(NSData *))send;
- (void)query:(void(^)(void))done;
- (void)saveOrder:(NSArray<NSNumber *> *)order hide:(NSUInteger)hide done:(void(^)(void))done;
- (BOOL)consume:(NSDictionary *)event;
- (void)cancel;
@end
BOOL TIOTileLayoutIsReply(NSDictionary *);
