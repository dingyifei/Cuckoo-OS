#import <UIKit/UIKit.h>
#import "TIODesign.h"
#import "TIOKitModel.h"
NS_ASSUME_NONNULL_BEGIN

/* Shared building blocks of the phone UI's three places (Home, Glasses, Settings; docs/design-system). Tokens only, both
 * appearances, Dynamic Type up to the accessibility sizes, 44 pt targets, and one VoiceOver element per card, tile and
 * row, whose words come from TIOKitModel.h. They take plain values and blocks; none of them talks to the glasses.
 * The views keep the blocks they are given (End, open, changed, settled, Retry, run) as long as they live, and the page
 * keeps the views: a block that needs the page captures it weakly (__weak typeof(self) weak=self), or the page leaks. */

#pragma mark Glasses status card

/* Name, one line under it, a status pill, a bar per known battery side (with info.gauges the two ring gauges instead), an
 * optional status line and chevron. With info.opens it is a button (UIControlEventTouchUpInside); without, it is static
 * text. One element either way. */
@interface TIOKitGlassesCard : UIControl
- (instancetype)initWithInfo:(TIOKitGlassesInfo *)info;
@property(nonatomic,strong) TIOKitGlassesInfo *info;   /* setting it redraws the card */
@end

#pragma mark Battery gauges

/* Two ring gauges, left and right: the level inside each ring and the side's name under it. A side whose level is not
 * known shows an empty ring with its reason inside ("No value"), or a dash without one. One VoiceOver element
 * (TIOKitGaugesSpoken), kit-gauges unless the page names it. */
@interface TIOKitBatteryGauges : UIView
@property(nonatomic) NSInteger leftPercent,rightPercent;               /* 0...100, or TIOKitNoBattery (the default) */
@property(nonatomic,copy,nullable) NSString *leftReason,*rightReason;   /* shown in a side's ring while its level is not known */
@end

#pragma mark Running strips

@interface TIOKitRunningItem : NSObject
/* end nil: the strip has no End button, for a function whose stop needs its own page. */
+ (instancetype)itemWithSymbol:(NSString *)symbol title:(NSString *)title detail:(nullable NSString *)detail end:(nullable void (^)(void))end;
@property(nonatomic,copy,readonly) NSString *symbol,*title;
@property(nonatomic,copy,readonly,nullable) NSString *detail;
@property(nonatomic,copy,readonly,nullable) void (^end)(void);
/* Tapping the strip outside End opens the function's page; nil leaves the strip as text. */
@property(nonatomic,copy,nullable) void (^open)(void);
/* The strip's accessibility identifier (End adds "-end"), for a page whose checks know it by key; kit-strip-<index> when nil. */
@property(nonatomic,copy,nullable) NSString *identifier;
@end

/* One strip per running item: icon, title, one detail line and a small End button. No items: hidden, no height.
 * Items of the same kinds as the strips shown (symbol, identifier, End and open given or not) update those strips in
 * place, so a strip refreshed every second keeps a press or VoiceOver's focus; other items build the strips again. */
@interface TIOKitRunningStack : UIView
@property(nonatomic,copy) NSArray<TIOKitRunningItem *> *items;
@end

#pragma mark Function tiles

@interface TIOKitTile : NSObject
/* section picks the icon tile's colour as in TIODesignHubIcon: 0 Glasses, 1 Assistant, 2 Media, 3 Developer. live: the
 * function is running; its state line is then in accent and says so ("Running" when state is nil). */
+ (instancetype)tileWithSymbol:(NSString *)symbol section:(NSInteger)section title:(NSString *)title
                         state:(nullable NSString *)state live:(BOOL)live open:(void (^)(void))open;
@property(nonatomic,copy,readonly) NSString *symbol,*title;
@property(nonatomic,copy,readonly,nullable) NSString *state;
@property(nonatomic,readonly) NSInteger section;
@property(nonatomic,readonly) BOOL live;
@property(nonatomic,copy,readonly) void (^open)(void);
/* The tile's accessibility identifier, for a page whose checks know its functions by key; kit-tile-<index> when nil. */
@property(nonatomic,copy,nullable) NSString *identifier;
@end

/* Two columns of tiles; one column from the first accessibility text size. Each tile is one button, and every row of
 * tiles is as tall as the tallest. Tiles with the same symbols, sections, titles and identifiers as those shown update
 * their state lines in place; other tiles build the grid again. */
@interface TIOKitTileGrid : UIView
@property(nonatomic,copy) NSArray<TIOKitTile *> *tiles;
@end

#pragma mark Setting rows

/* Each helper turns a cell of an inset-grouped table into one kind of setting row, so existing table pages can adopt
 * them. A configured cell is one VoiceOver element (title, detail, value, state). Give each kind its own reuse identifier.
 * The page still handles selection: a value row pushes its choice list, an action or destructive row runs its action. */
FOUNDATION_EXPORT void TIOKitValueRow(UITableViewCell *cell, NSString *title, NSString *_Nullable value);
FOUNDATION_EXPORT UISwitch *TIOKitSwitchRow(UITableViewCell *cell, NSString *title, BOOL on, void (^changed)(BOOL on));
/* The value stands beside the stepper and follows every tap; settled gets it once the user has stopped tapping for
 * TIOKitSettleDelay (0.6 s), and only when it differs from the value before. Configuring the same row again (same title,
 * range and step) while a tap waits keeps the tap: the stepper shows it, value becomes the one it is compared with, and
 * it still settles on time. A cell configured as another row, or freed, sends a waiting tap at once to the settled block
 * it was tapped under, a moment later on the main queue, so a reload or a reuse never loses a change. */
FOUNDATION_EXPORT UIStepper *TIOKitStepperRow(UITableViewCell *cell, NSString *title, double value, double minimum, double maximum,
                                              double step, NSString *(^format)(double value), void (^settled)(double value));
/* A stepper row's tap that has not settled goes to its settled block now, within this call: for a page that is about to
 * leave the screen and must still act on it. Nothing happens when no tap waits. */
FOUNDATION_EXPORT void TIOKitRowSettleNow(UITableViewCell *cell);
/* The row stays, greyed and not selectable; the value slot says why ("Needs TMG20"). */
FOUNDATION_EXPORT void TIOKitUnavailableRow(UITableViewCell *cell, NSString *title, NSString *reason);
FOUNDATION_EXPORT void TIOKitDestructiveRow(UITableViewCell *cell, NSString *title);
/* A command in accent ("Test voice", "Charge to full this time"): no value, no chevron. */
FOUNDATION_EXPORT void TIOKitActionRow(UITableViewCell *cell, NSString *title);
/* A secondary line under the title ("5 items per turn"), read after the title. Call it after the row helper, which
 * clears it; nil removes it. */
FOUNDATION_EXPORT void TIOKitRowSetDetail(UITableViewCell *cell, NSString *_Nullable detail);
/* Fills rows on screen again, without animation, and measures them once afterwards. Not reconfigureRowsAtIndexPaths: itself: a row whose detail
 * comes or goes asks the table to measure, and UIKit ends the app when that happens while a row is being filled. */
FOUNDATION_EXPORT void TIOKitReconfigureRows(UITableView *table, NSArray<NSIndexPath *> *paths);
/* What VoiceOver can do with a row besides opening it ("Move left"). A row is one element, so actions set on the cell are not heard, nor are
 * the controls of a table that is being edited. Call it after the row helper, which clears them. */
FOUNDATION_EXPORT void TIOKitRowSetActions(UITableViewCell *cell, NSArray<UIAccessibilityCustomAction *> *_Nullable actions);
/* The status line under the title of a setting stored on the glasses: Sending…, Saved on the glasses, or Not saved with
 * a Retry button (and a Retry VoiceOver action) that calls retry. TIOKitSaveNone removes the line. */
FOUNDATION_EXPORT void TIOKitRowSetSaveState(UITableViewCell *cell, TIOKitSaveState state, void (^_Nullable retry)(void));

#pragma mark Unavailable page

/* What a page that cannot work without the glasses or on their firmware shows in place of its controls: the shared empty
 * state (TIODesignEmptyState) with the cause's symbol and words (TIOKitModel.h), well below the bar, and its one button
 * when there is something to do from here. Not connected: Try again, and action reads the glasses again as pulling down
 * does. The glasses didn't answer: the same button. Needs newer firmware: Update firmware, and action opens Glasses firmware (TIOGlassesFirmwareOpener); nil on a host
 * without that page leaves the button out. The page puts it in its table's header, with no groups under it. Its title,
 * sentence and button are kit-unavailable-title, kit-unavailable-detail and kit-unavailable-action. */
FOUNDATION_EXPORT UIView *TIOKitUnavailableView(TIOKitUnavailable cause, void (^_Nullable action)(void));

#pragma mark Choice list page

/* One row per option with its one-line description and a checkmark on the current one; an unavailable option is
 * greyed with its reason as the description. Choosing another option calls chose and pops the page; as the first page of
 * a sheet (for a page that must stay on screen under it, like a running camera) it closes the sheet instead. */
@interface TIOKitChoiceController : UITableViewController
- (instancetype)initWithTitle:(NSString *)title model:(TIOKitChoiceModel *)model footer:(nullable NSString *)footer
                        chose:(void (^)(NSInteger index))chose;
@property(nonatomic,strong,readonly) TIOKitChoiceModel *model;
/* A command under the list ("Play sample") that gets the current option (-1 when none is). A page with one stays open
 * after a choice, so the user can try the new option at once. Set it before the page is shown. */
- (void)setActionTitle:(NSString *)title run:(void (^)(NSInteger current))run;
@end

#pragma mark Form page

@interface TIOKitFormItem : NSObject
/* A labelled field: the label stays above it and an error line appears under it. A plain field wraps long text onto
 * more lines; a secret is one secure line. */
+ (instancetype)itemWithField:(TIOKitFormField *)field;
/* A switch row; like every switch it takes effect at once, not with Save. */
+ (instancetype)switchItemWithTitle:(NSString *)title on:(BOOL)on changed:(void (^)(BOOL on))changed;
/* A button below the group with a result line under it ("Test connection", then "Replied in 0.8 s"). run gets the
 * form's current values and calls done with the line to show. At most one per section. */
+ (instancetype)actionItemWithTitle:(NSString *)title
                                run:(void (^)(NSDictionary<NSString *,NSString *> *values, void (^done)(NSString *result, BOOL ok)))run;
/* A red row; put it in the last section. */
+ (instancetype)destructiveItemWithTitle:(NSString *)title run:(void (^)(void))run;
@property(nonatomic,copy,nullable) NSString *result;   /* an action's result line, for example one kept from before */
@property(nonatomic) BOOL resultOK;
/* A switch item's state. The switch sets it; set it in code (a change that failed, a choice made elsewhere) and call
 * reloadForm: the switch moves without calling changed. */
@property(nonatomic) BOOL on;
/* NO greys a switch or destructive item (title, switch, VoiceOver dimmed; a greyed destructive row does nothing when
 * tapped) or turns an action's button off, for example while no endpoint is set. YES by default; takes effect on
 * reloadForm. */
@property(nonatomic) BOOL enabled;
/* A line under a switch item's title, read after it: why the switch is greyed ("Needs a key"). Takes effect on reloadForm. */
@property(nonatomic,copy,nullable) NSString *detail;
@end

@interface TIOKitFormSection : NSObject
+ (instancetype)sectionWithHeader:(nullable NSString *)header footer:(nullable NSString *)footer items:(NSArray<TIOKitFormItem *> *)items;
@end

/* save gets valuesToSave and calls done with nil when it worked, or with errors when it did not: field key -> text for the
 * line under that field, TIOKitFormMessageKey -> text for the whole form, or empty. A failed save keeps what was typed and
 * shows "Not saved" over the form, with that message under it. */
typedef void (^TIOKitFormSave)(NSDictionary<NSString *,NSString *> *values, void (^done)(NSDictionary<NSString *,NSString *> *_Nullable errors));

/* Groups of labelled fields with Save in the navigation bar, enabled only when something changed and every field is valid. */
@interface TIOKitFormController : UITableViewController
- (instancetype)initWithTitle:(NSString *)title sections:(NSArray<TIOKitFormSection *> *)sections save:(TIOKitFormSave)save;
@property(nonatomic,strong,readonly) TIOKitFormModel *model;
/* Asked on Save, before save, for a change with a consequence the user agrees to first ("this signs you out"): it gets
 * the values and calls proceed to save them. Not calling proceed is a cancel: nothing is saved and the form stays as
 * typed, with no Not saved line. nil saves at once. */
@property(nonatomic,copy,nullable) void (^confirmSave)(NSDictionary<NSString *,NSString *> *values, void (^proceed)(void));
/* Shows the model's text, errors, failure line and Save state, and the items' on and enabled, again after a change made
 * in code. */
- (void)reloadForm;
@end

NS_ASSUME_NONNULL_END
