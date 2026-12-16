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
/* YES when the connected glasses have the text size: they report TD_CAP_TEXT_SIZE, or the status sample has gone stale and they named a size before. */
@property(nonatomic,readonly) BOOL glassesReportTextSizeCaps;
/* The size of RayNeo's pages (menu_config.h TML_TEXT_*) these glasses last confirmed, -1 while none is known. */
@property(nonatomic,readonly) NSInteger textSize;
/* YES when these glasses have the text size, it is not known and the link is free: one query brings it. */
@property(nonatomic,readonly) BOOL textSizeUnread;
@property(nonatomic,readonly) NSString *peer;   /* the glasses connected now */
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
/* Writes the text size with the layout the glasses confirmed, which it re-sends, as chooseDetent: does. The reply names the size the glasses
 * stored, so textSize afterwards is the confirmation. Refused before anything is sent for glasses without the text size. */
- (void)chooseTextSize:(NSUInteger)size done:(void(^)(void))done;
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

/* The Text size row: what it shows, and where a chosen size is. Nothing counts as saved before the glasses name the size back; no automatic retry. */
typedef NS_ENUM(NSUInteger,TIOTextSizeState){TIOTextSizeIdle,TIOTextSizeSending,TIOTextSizeSaved,TIOTextSizeFailed};
@interface TIOTextSizeSetting:NSObject
@property(nonatomic,readonly) TIOTextSizeState state;   /* of the glasses connected now: a change of glasses makes it Idle */
@property(nonatomic,readonly) NSInteger size;           /* the chosen size while it is being saved or was not saved, else the confirmed one; -1 unknown */
/* changed: main thread, after every change of the two. */
- (instancetype)initWithLink:(TIOMenuLayoutLink *)link changed:(void(^)(void))changed;
- (void)read;   /* asks the glasses, only when their size is not known */
- (void)choose:(NSUInteger)size;
- (void)retry;
@end

// Same one-shot transaction ownership as row settings; no optimistic save. A read sends one QUERY per known tile model (versions 4, 3, 2, 1:
// tile_models.h); the glasses answer only their own, and that reply sets `model`. After 1.5 s of silence it asks once more, one version at a time.
// With no answer at all (about 7 s) model is 0, tiles is nil and nothing can be saved: no version is assumed. A SET goes out only in the model of the read that gave
// its grant. Our tiles are that model's module indexes (tile_models.h): six, or seven with the tuner in version 4.
@interface TIOTileLayoutLink:NSObject
@property(nonatomic,readonly) BOOL busy,ready;
@property(nonatomic,readonly) NSUInteger model;           /* 1, 2 or 3 from the last decoded reply of the current peer; 0 when none */
@property(nonatomic,readonly) BOOL answered;              /* the current peer answered the last question, a refusal included. `model` alone does not say so: it stays when a question cannot be sent */
@property(nonatomic,readonly) NSUInteger stockCount;      /* that model's fixed stock tiles: 7, 8 or 0; 0 when model is 0 */
@property(nonatomic,readonly) NSArray<NSNumber *> *tiles; /* ours as that model's module indexes, in menu order; nil until read, and again when an answer comes in another model without an order */
@property(nonatomic,readonly) NSUInteger hidden;          /* bit k hides module index k (k 0..4); Camera (5) never */
@property(nonatomic,readonly) NSString *note;
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed clock:(double(^)(void))clock send:(BOOL(^)(NSData *))send;
- (void)query:(void(^)(void))done;
// Refresh the display snapshot without retaining the returned write grant.
- (void)queryForDisplay:(void(^)(void))done;
- (void)saveTiles:(NSArray<NSNumber *> *)tiles hidden:(NSUInteger)hidden done:(void(^)(void))done;
- (BOOL)consume:(NSDictionary *)event;
- (void)cancel;
@end
BOOL TIOTileLayoutIsReply(NSDictionary *); /* a tile reply of any known model */
/* What a successful read does to the order on the page. A tap on Read from glasses (asked) always shows the glasses' order.
   A read the page makes by itself keeps an unsaved edit, unless the glasses now answer in another model. */
BOOL TIOTileReadShowsGlasses(BOOL asked,BOOL edited,NSUInteger draftModel,NSUInteger model);
/* The sentence under the buttons: the link's note, except that after a read which kept an unsaved edit it says so. */
NSString *TIOTileReadNote(NSString *note,BOOL kept);
