#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN

/* The logic under the shared phone building blocks (TIOKit.h): what VoiceOver reads, the stepper's settle rule, the
 * choice list and the form's state. Foundation only, so the host tests (tests/TIOKitModelTests.m) run it without UIKit.
 * Nothing here talks to the glasses. */

#pragma mark Spoken text

/* The non-empty parts joined with ", ". A " · " inside a part becomes ", " too, so VoiceOver pauses where the eye does. */
FOUNDATION_EXPORT NSString *TIOKitSpoken(NSArray<NSString *> *parts);

#pragma mark Glasses status card

/* A side whose battery is not known: its bar is left out, not drawn empty. */
FOUNDATION_EXPORT const NSInteger TIOKitNoBattery;

@interface TIOKitGlassesInfo : NSObject
@property(nonatomic,copy) NSString *name;                    /* "RayNeo iO" */
@property(nonatomic,copy,nullable) NSString *detail;         /* one line under the name, "TMG20 · Unlocked" */
@property(nonatomic) NSInteger status;                       /* a TIODesignStatus for the pill */
@property(nonatomic,copy) NSString *statusWord;              /* the pill's word, "Connected" */
@property(nonatomic) NSInteger leftPercent,rightPercent;     /* 0...100, or TIOKitNoBattery (the default) */
@property(nonatomic,copy,nullable) NSString *statusLine;     /* "Charging · holds at 80%" */
@property(nonatomic) BOOL opens;                             /* a chevron, and the card is a button */
@property(nonatomic) BOOL gauges;                            /* two ring gauges in place of the bars (the Glasses page) */
/* The card's one VoiceOver label: name, detail, pill word, each known side's battery, status line. */
@property(nonatomic,readonly) NSString *spokenLabel;
@end

/* "Left 80%" for VoiceOver; nil for TIOKitNoBattery. */
FOUNDATION_EXPORT NSString *_Nullable TIOKitBatterySpoken(BOOL left, NSInteger percent);
/* The two battery gauges as one element: "Left 80%, Right 79%". A side whose level is not known is read with the reason
 * its gauge shows ("Right, No value"), or not at all without one. */
FOUNDATION_EXPORT NSString *TIOKitGaugesSpoken(NSInteger left, NSInteger right, NSString *_Nullable leftReason, NSString *_Nullable rightReason);

#pragma mark Running strips and tiles

FOUNDATION_EXPORT NSString *TIOKitStripSpoken(NSString *title, NSString *_Nullable detail);
/* A tile's state line: the given state, or "Running" for a live tile without one, so the live look never stands alone. */
FOUNDATION_EXPORT NSString *_Nullable TIOKitTileState(NSString *_Nullable state, BOOL live);
FOUNDATION_EXPORT NSString *TIOKitTileSpoken(NSString *title, NSString *_Nullable state, BOOL live);

#pragma mark Setting rows

/* A setting stored on the glasses says where its last change is. */
typedef NS_ENUM(NSInteger, TIOKitSaveState) {
 TIOKitSaveNone,     /* no status line */
 TIOKitSaveSending,  /* "Sending…" */
 TIOKitSaveSaved,    /* "Saved on the glasses" */
 TIOKitSaveFailed    /* "Not saved", with Retry */
};
FOUNDATION_EXPORT NSString *_Nullable TIOKitSaveStateText(TIOKitSaveState state);

typedef NS_ENUM(NSInteger, TIOKitRowKind) {
 TIOKitRowValue,       /* title, current value, chevron */
 TIOKitRowSwitch,
 TIOKitRowStepper,
 TIOKitRowUnavailable, /* greyed; the value slot says why */
 TIOKitRowDestructive, /* red, centred */
 TIOKitRowAction       /* a command in accent ("Test voice"): no value, no chevron */
};
/* A row is one VoiceOver element that reads title, value, state. The detail line under the title ("5 items per turn")
 * follows the title in the label. A switch row's value is the switch's own (on or off), so its state follows the title
 * and detail in the label instead. */
FOUNDATION_EXPORT NSString *TIOKitRowSpokenLabel(TIOKitRowKind kind, NSString *title, NSString *_Nullable detail, TIOKitSaveState state);
FOUNDATION_EXPORT NSString *_Nullable TIOKitRowSpokenValue(TIOKitRowKind kind, NSString *_Nullable value, TIOKitSaveState state);
/* "On" or "Off": a switch row's value when the switch itself gives none (UIKit fills it in only while an assistive
 * technology runs). */
FOUNDATION_EXPORT NSString *TIOKitSwitchWord(BOOL on);

#pragma mark Unavailable page

/* Why a page that needs the glasses cannot work. Three causes, the same words on every page, and no release or feature
 * code: the glasses show none to compare with. */
typedef NS_ENUM(NSInteger, TIOKitUnavailable) {
 TIOKitUnavailableNotConnected,   /* "Glasses not connected" */
 TIOKitUnavailableNeedsFirmware,  /* "Needs newer firmware": the glasses' firmware is older than the feature needs */
 TIOKitUnavailableNoAnswer        /* "The glasses didn't answer": connected, but nothing is known about their firmware */
};
FOUNDATION_EXPORT NSString *TIOKitUnavailableTitle(TIOKitUnavailable cause);    /* what is wrong, in a few words */
FOUNDATION_EXPORT NSString *TIOKitUnavailableDetail(TIOKitUnavailable cause);   /* what to do, in one sentence */
FOUNDATION_EXPORT NSString *TIOKitUnavailableAction(TIOKitUnavailable cause);   /* its one button: "Try again", "Update firmware" */
/* A greyed row's value for the same cause: "Not connected", "Needs newer firmware", "The glasses didn't answer". */
FOUNDATION_EXPORT NSString *TIOKitUnavailableReason(TIOKitUnavailable cause);

#pragma mark Stepper settle rule

/* 0.6 s: a stepper reports its value once the user has stopped tapping for this long. */
FOUNDATION_EXPORT const NSTimeInterval TIOKitSettleDelay;

@interface TIOKitSettle : NSObject
/* reported: the value the setting holds now. clock: seconds, increasing; nil uses the system uptime. */
- (instancetype)initWithValue:(double)reported clock:(NSTimeInterval (^_Nullable)(void))clock NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@property(nonatomic) double reported;          /* set it when the glasses report their value */
@property(nonatomic,readonly) BOOL pending;    /* a tap has not settled yet */
@property(nonatomic,readonly) double value;    /* what the stepper shows: the last tap while pending, else reported */
/* The user tapped the stepper to this value. */
- (void)tap:(double)value;
/* Clock time at which the last tap settles; 0 when nothing is pending. */
- (NSTimeInterval)due;
/* YES, once, when the last tap is at least TIOKitSettleDelay old and its value differs from reported; reported becomes
 * that value. A burst that ends where it started settles without a report. */
- (BOOL)settle:(double *)value;
/* As settle:, but now, however recent the last tap: for a row that is reused for another setting or goes away, so a tap
 * is sent early rather than lost. */
- (BOOL)flush:(double *)value;
@end

#pragma mark Choice list

@interface TIOKitChoice : NSObject
+ (instancetype)choiceWithTitle:(NSString *)title detail:(nullable NSString *)detail;
/* An option that cannot be chosen now; the reason replaces its description. */
+ (instancetype)unavailableChoiceWithTitle:(NSString *)title reason:(NSString *)reason;
@property(nonatomic,copy,readonly) NSString *title;
@property(nonatomic,copy,readonly,nullable) NSString *detail;   /* the description, or the reason when unavailable */
@property(nonatomic,readonly) BOOL available;
@end

@interface TIOKitChoiceModel : NSObject
/* current: the chosen index, or -1 when none is. */
- (instancetype)initWithChoices:(NSArray<TIOKitChoice *> *)choices current:(NSInteger)current;
@property(nonatomic,copy,readonly) NSArray<TIOKitChoice *> *choices;
@property(nonatomic,readonly) NSInteger current;
- (BOOL)canChoose:(NSInteger)index;      /* in range and available */
/* YES when index can be chosen and was not current: it becomes current. Choosing the current one changes nothing. */
- (BOOL)choose:(NSInteger)index;
- (NSString *)spokenLabelAt:(NSInteger)index;
- (nullable NSString *)spokenValueAt:(NSInteger)index;
@end

#pragma mark Form

/* The key in a failed save's errors for a message about the whole form rather than one field ("No reply from the server"). */
FOUNDATION_EXPORT NSString *const TIOKitFormMessageKey;

/* A field's VoiceOver label: its name, and the error under it when there is one ("Endpoint, error: …"). */
FOUNDATION_EXPORT NSString *TIOKitFieldSpoken(NSString *label, NSString *_Nullable error);

@interface TIOKitFormField : NSObject
+ (instancetype)fieldWithKey:(NSString *)key label:(NSString *)label text:(nullable NSString *)text;
/* A secret is never read back into the field. saved: one is stored, so the empty field says "Saved · tap to replace"
 * and keeps it; typing replaces it. */
+ (instancetype)secretFieldWithKey:(NSString *)key label:(NSString *)label saved:(BOOL)saved;
@property(nonatomic,copy,readonly) NSString *key,*label;
@property(nonatomic,copy) NSString *text;                     /* the committed value ("" for a secret) */
@property(nonatomic,readonly) BOOL secret;
@property(nonatomic) BOOL saved;                              /* a secret is stored */
@property(nonatomic,copy,nullable) NSString *placeholder;     /* shown when empty and no secret is saved */
/* The error to show under the field, or nil when the text is fine. Not asked for an empty secret that keeps a saved one. */
@property(nonatomic,copy,nullable) NSString *_Nullable (^check)(NSString *text);
@property(nonatomic) BOOL literal;                            /* no autocorrection or capitals: addresses, names, keys */
@property(nonatomic) NSInteger keyboardType;                  /* a UIKeyboardType */
@end

@interface TIOKitFormModel : NSObject
- (instancetype)initWithFields:(NSArray<TIOKitFormField *> *)fields;
@property(nonatomic,copy,readonly) NSArray<TIOKitFormField *> *fields;
- (nullable TIOKitFormField *)fieldForKey:(NSString *)key;
- (NSString *)textForKey:(NSString *)key;
/* The user typed: the text is kept until saved or edited again; a failed save's error on this field goes away. */
- (void)setText:(NSString *)text forKey:(NSString *)key;
/* The field being edited, or nil. Its check is not shown while the user types, unless it already was. */
@property(nonatomic,copy,nullable) NSString *editingKey;
@property(nonatomic,readonly) BOOL changed;   /* some text differs from what is saved */
@property(nonatomic,readonly) BOOL valid;     /* every check passes */
@property(nonatomic,readonly) BOOL saving;
@property(nonatomic,readonly) BOOL canSave;   /* changed, valid and not saving: the Save button's state */
/* The last save failed: the page shows "Not saved" over the form, with failureMessage under it, until the next save or
 * until nothing differs from what is saved. Field errors alone would leave a failure without a field error unseen. */
@property(nonatomic,readonly) BOOL failed;
@property(nonatomic,copy,readonly,nullable) NSString *failureMessage;   /* errors[TIOKitFormMessageKey] */
/* What VoiceOver reads for that line: "Not saved, <message>"; nil when the last save did not fail. */
@property(nonatomic,readonly,nullable) NSString *failureSpoken;
/* The error line under a field: a failed save's error for it, else its check once the field was left after typing
 * or the form has changes. nil hides the line. */
- (nullable NSString *)errorForKey:(NSString *)key;
- (nullable NSString *)placeholderForKey:(NSString *)key;
/* Every plain field's text, and a secret's only when one was typed. */
- (NSDictionary<NSString *,NSString *> *)valuesToSave;
/* NO, changing nothing, unless canSave; else saving until one of the two below. */
- (BOOL)beginSave;
/* The save failed: everything typed stays, errors (field key -> text) show under their fields, errors[TIOKitFormMessageKey]
 * under "Not saved" over the form, and Save is offered again. */
- (void)saveFailed:(nullable NSDictionary<NSString *,NSString *> *)errors;
/* The save worked: the typed text becomes the saved text; a typed secret becomes "saved" and leaves the field. */
- (void)saveSucceeded;
@end

NS_ASSUME_NONNULL_END
