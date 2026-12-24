#import <Foundation/Foundation.h>
#include "battery_codec.h"
/* The battery readout and the charge hold on the phone (docs/battery-design.md). The TBQ:/TBA: records come from
 * battery_codec.c, byte-identical with the firmware copy. The glasses send raw MAX17335 words; every scale below is
 * applied here, so a scaling mistake is fixed without new firmware. Nothing is stored: the page reads the glasses on
 * every visit. The hold (TMG19, a measurement tool) only asks the glasses to skip their own charge keep-alive for a
 * bounded time; the phone never sends anything that writes to a chip. */

/* Scales (20 milliohm sense resistor, the vendor table's and the AP driver's value; datasheet Table 14). */
double TIOBatteryMah(uint16_t raw);            /* RepCap, FullCap*, nFullCap*: 0.25 mAh */
double TIOBatteryPercent(uint16_t raw);        /* RepSOC, Age: 1/256 % */
double TIOBatteryMillivolts(uint16_t raw);     /* VCell: 78.125 uV */
double TIOBatteryMilliamps(uint16_t raw);      /* Current: signed, 78.125 uA */
double TIOBatteryCelsius(uint16_t raw);        /* Temp: signed, 1/256 C */
double TIOBatteryCycles(uint16_t raw);         /* Cycles: 0.25 cycle */
unsigned TIOBatteryNvCycles(uint16_t raw);     /* nCycles: bits 15:3 (one count per cycle with the vendor's FibScl 2) */
double TIOBatteryHours(uint16_t raw);          /* TimerH, nTimerH: 3.2 h */
double TIOBatterySeconds(uint16_t raw);        /* TTE, TTF: 5.625 s; NAN for 0xffff (no estimate) */
double TIOBatteryOhms(uint16_t raw);           /* RCell: 1/4096 ohm */
double TIOBatteryDesignMah(uint16_t raw);      /* nDesignCap: DesignCap (bits 15:6) x the QScale (bits 2:0) capacity step */
double TIOBatteryTargetMillivolts(uint16_t raw);   /* ChargingVoltage: 78.125 uV (stock writes (mV x 64 + 2) / 5) */
double TIOBatteryTargetMilliamps(uint16_t raw);    /* ChargingCurrent: 78.125 uA, unsigned (stock writes mA x 12.8) */
/* MaxMin registers: high byte the maximum, low byte the minimum, both since the chip's last save of them. NO (outputs
 * untouched) for "no value": the chip's reset pattern (MaxMinVolt 0x00FF, MaxMinTemp and MaxMinCurr 0x807F) or any
 * minimum above its maximum. */
BOOL TIOBatteryVoltRange(uint16_t raw,double *minMv,double *maxMv);   /* 20 mV each, unsigned */
BOOL TIOBatteryTempRange(uint16_t raw,double *minC,double *maxC);     /* 1 C each, signed */
BOOL TIOBatteryCurrRange(uint16_t raw,double *minMa,double *maxMa);   /* 20 mA each, signed */
extern const double TIOBatteryLabelMah;        /* the pack label: 120 mAh per side */

/* Slots in tba_regs (page, index). */
typedef NS_ENUM(NSUInteger,TIOBatteryReg){
 TIOBatRepSOC,TIOBatVCell,TIOBatCurrent,TIOBatTemp,TIOBatRepCap,TIOBatFullCapRep,TIOBatFullCapNom,TIOBatCycles,
 TIOBatFullCap,TIOBatAge,TIOBatTTE,TIOBatTTF,TIOBatRCell,TIOBatTimerH,TIOBatMaxMinVolt,TIOBatMaxMinTemp,
 TIOBatMaxMinCurr,TIOBatNCycles,TIOBatNFullCapNom,TIOBatNBattStatus,TIOBatNFullCapRep,TIOBatNMaxMinCurr,TIOBatNMaxMinVolt,TIOBatNMaxMinTemp,
 TIOBatNTimerH,TIOBatNDesignCap,TIOBatNPackCfg,TIOBatNProtCfg,TIOBatConfig2,TIOBatEmpty29,TIOBatEmpty30,TIOBatEmpty31,
 /* TMG19 pages 4 and 5 */
 TIOBatStatus,TIOBatConfig,TIOBatChargingCurrent,TIOBatChargingVoltage,TIOBatCommStat,TIOBatChgStat,TIOBatProtAlrt,TIOBatProtStatus,
 TIOBatHProtCfg2,TIOBatVFOCV,TIOBatPCKP,TIOBatAvgCurrent,TIOBatNVChgCfg1,TIOBatNChgCfg2,TIOBatNFullCfg,TIOBatNIChgTerm,
 /* TMG20 page 6: the charge steps' NV configuration */
 TIOBatNChgCfg0,TIOBatNStepCurr,TIOBatNStepVolt,TIOBatNIChgCfg1,TIOBatNVChgCfg2,TIOBatNIChgCfg2,TIOBatNChgCfg1,TIOBatNRSense,
 TIOBatRegCount
};
NSString *TIOBatteryRegName(TIOBatteryReg reg);   /* the datasheet name, for the raw section; nil for an empty slot */
/* Bits the measurement steps check (datasheet register tables). */
enum {TIOBatParEnBit=6 /* nPackCfg */,TIOBatCmOvrdEnBit=10,TIOBatFullEnBit=13,TIOBatChgWDTEnBit=15 /* nProtCfg */,
      TIOBatBlockDisBit=0 /* Config2 */,TIOBatManChgBit=15 /* Config */,TIOBatBlockChgBit=7 /* ProtStatus */,
      TIOBatChgFetBit=0 /* HProtCfg2 CHGs */};


/* One chip as read. A page is `have` once a reply for it came back OK; a word has a value only with its valid bit.
 * sentAt and at (seconds since 1970, phone clock) are when the page's request left the phone and when its reply came
 * back; the glasses read the page between the two. Both are 0 for a page with no reply. */
typedef struct {uint8_t have;uint8_t valid[TBA_PAGES];uint16_t words[TBA_PAGES][TBA_WORDS];double sentAt[TBA_PAGES],at[TBA_PAGES];} TIOBatterySide;
BOOL TIOBatteryWord(const TIOBatterySide *side,TIOBatteryReg reg,uint16_t *out);
/* The bit of a word that was read: 1 or 0; -1 when the word was not read. */
int TIOBatteryBit(const TIOBatterySide *side,TIOBatteryReg reg,unsigned bit);
/* Not one word was read: page 0 came back with no valid word (no chip registered, ship mode, a bus error), so the
 * other pages were not asked for and count as back with nothing. */
BOOL TIOBatterySideUnreadable(const TIOBatterySide *side);
/* At least one word was read. */
BOOL TIOBatterySideHasValues(const TIOBatterySide *side);
/* YES when caps (diagnostics TD_CAP_*) carry TD_CAP_BATTERY_INFO. */
BOOL TIOBatteryCapsSupported(uint32_t caps);
/* YES when caps carry TD_CAP_BATTERY_HOLD (TMG19): pages 4 and 5 and the charge hold. */
BOOL TIOBatteryHoldCapsSupported(uint32_t caps);
/* Pages to ask for: 7 with TD_CAP_BATTERY_LIMIT (TMG20), 6 with TD_CAP_BATTERY_HOLD (TMG19), else 4 (TMG18). */
unsigned TIOBatteryPagesForCaps(uint32_t caps);
/* The hold durations the page offers, in keep-alive periods of 500 ms: 10 s, 60 s, 10 min. */
extern const uint16_t TIOBatteryHoldPeriods[3];
/* YES when caps carry TD_CAP_BATTERY_LIMIT (TMG20): the automatic charge limit (TBQ: LIMIT). */
BOOL TIOBatteryLimitCapsSupported(uint32_t caps);
/* The charge limit choices the page offers, in displayed percent: 60, 65, ..., 95 and 100, which is off. */
#define TIOBatteryLimitChoiceCount 9
extern const uint8_t TIOBatteryLimitChoices[TIOBatteryLimitChoiceCount];
#define TIOBatteryLimitOff 100u
/* The setting shown before the user chooses one: 100 (off). Nothing is sent that sets the limit until a level has been
 * chosen (TIOChargeLimitSetting.chosen: the limit is off until switched on); before that the phone only asks for
 * the status (QUERY), whatever this default says. */
#define TIOBatteryLimitDefault TIOBatteryLimitOff
/* The target byte of a LIMIT for a displayed choice: 0 for 100 (off) and for anything that is not a choice. */
uint8_t TIOBatteryLimitWireTarget(unsigned shown);
/* From a LIMIT reply: the seconds since the charger last asked for the level (-1: not since the glasses started;
 * TBL_ASKED_LONG means that long or longer), the level byte answered then (-1: none), and the charger type (TBL_SOURCE_*). */
int TIOBatteryLimitAskedSeconds(uint16_t heldWord);
int TIOBatteryLimitAnswer(uint16_t sourceWord);
unsigned TIOBatteryLimitSource(uint16_t sourceWord);
/* The level the glasses show for a raw RepSOC (stock: 1 + 99 x raw / 0x5f00, 100 from 0x5f00 up). */
unsigned TIOBatteryShownLevel(uint16_t raw);
/* The phone's own charge limit setting (the glasses keep it in RAM only, so the phone sends it on every connect once
 * the user has chosen a level). Kept in the addon's battery defaults suite. */
@interface TIOChargeLimitSetting:NSObject
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults;
@property(nonatomic) unsigned shown;      /* a TIOBatteryLimitChoices value; default TIOBatteryLimitDefault */
@property(nonatomic) BOOL reportFull;     /* answer 100 to the charger's level question while held; default NO */
@property(nonatomic,readonly) BOOL chosen; /* a level has been stored: only then is the setting sent on its own */
/* The LIMIT command for this setting, plus full (+1 ask for a full charge, -1 cancel it, 0 neither). */
- (TBQCommand)commandWithFull:(int)full;
/* What the phone sends: a QUERY (the status, nothing set) until a level is chosen, whatever full asks for; after that
 * commandWithFull:. The one place the "off until chosen" rule is decided. */
- (TBQCommand)commandToSendWithFull:(int)full;
/* YES when the glasses answered a LIMIT (or QUERY) with a target or report switch other than the chosen ones (words: the
 * reply's TBL_W_* words): they restarted, a refused request turned the limit off, or a change did not reach them. NO
 * before a level is chosen. */
- (BOOL)differsFromReply:(const uint16_t *)words;
@end

enum {TIOBatteryResultNotSent=0xff,TIOBatteryResultNoReply=0xfe};
extern const double TIOBatteryOldSeconds;     /* 5 min: levels or a limit's state older than this are not shown as now */
extern const double TIOBatteryReplySeconds;   /* a page without a reply after this ends the readout; never resent */

@interface TIOBatteryLink:NSObject
@property(nonatomic,readonly) BOOL busy;
@property(nonatomic,readonly) BOOL connected;
/* The connected glasses report TD_CAP_BATTERY_INFO. With no capability sample yet (0) the readout is tried anyway; a
 * sample without the bit means other firmware, and nothing is sent. */
@property(nonatomic,readonly) BOOL supported;
@property(nonatomic,readonly) BOOL unsupported;
/* Replies from the connected glasses are known; side[] holds them. */
@property(nonatomic,readonly) BOOL known;
- (TIOBatterySide)side:(unsigned)chip;
/* The outcome of the last readout as a sentence for the page footer; nil after a complete read. */
@property(nonatomic,readonly) NSString *note;
@property(nonatomic,readonly) unsigned lastResult;
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed caps:(uint32_t(^)(void))caps send:(BOOL(^)(NSData *))send;
/* Reads both chips, page by page (page 0 of the left and the right first, so a readout that ends early still has both
 * levels; then the left's other pages, then the right's; 7 pages each from TMG20 glasses, 6 from TMG19, else 4), and
 * calls done once at the end. A refused page (BLOCKED) or a missing reply ends the readout there; what was read so far is kept. A chip
 * whose page 0 has no valid word is unreadable: its other pages are not asked for. */
- (void)readAll:(void(^)(void))done;
/* One sample for the battery log: the same pages as readAll, interleaved left and right page by page (L0 R0 L1
 * R1 ...) so the two sides are read as close together as one reply allows. The sides on show keep the previous
 * readout until the sample ends; then they hold what the sample read (also a partial one). Same refusals as readAll. */
- (void)sample:(void(^)(void))done;
/* The same with at least `pages` pages per side (the battery log keeps the count its start line gave). */
- (void)sample:(void(^)(void))done minimumPages:(unsigned)pages;
/* The level read made when glasses connect, for the Home card: page 0 of each chip (L0 R0, the same READ_PAGE
 * frames a readout or a sample starts with) and nothing else; staged like a sample, then shown only when both page 0
 * replies came back (cut short, it leaves the readout as it was). With a readout of these glasses known it replaces
 * their page 0 alone: the other pages and readAt stay. Sends
 * nothing while the link is busy, when the known levels are not old (levelsDue), when not allowed, or unless the capability bits are known to carry the readout
 * (stricter than readAll, which also tries with no sample). A readout or sample asked for while it runs takes over. */
- (void)readLevels:(void(^)(void))done;
/* No readout of these glasses is known, or a side's page 0 came back more than TIOBatteryOldSeconds ago. */
@property(nonatomic,readonly) BOOL levelsDue;
/* Busy with readLevels: a readout, a sample, a hold, a release or a LIMIT asked for now ends it and goes out at once. */
@property(nonatomic,readonly) BOOL levelsReading;
/* The link went down or came back: the readout of the last connection is no longer shown as theirs (known NO), and a
 * readout, sample or levels read under way ends with nothing kept. */
- (void)forgetReadout;
/* The last LIMIT reply no longer says what the glasses do (limitKnown NO). */
- (void)forgetLimit;
/* The capability bits in use: the source's when it has them, else the last nonzero bits the connected peer reported
 * (a status sample counts for only 300 s, but these glasses keep their firmware until they disconnect). 0 when none. */
@property(nonatomic,readonly) uint32_t caps;
/* Forget the remembered bits: the glasses disconnected or changed (they may come back with other firmware). */
- (void)forgetCaps;
/* The connected peer now (nil or empty when none). In memory only: never written to a log. */
@property(nonatomic,readonly) NSString *currentPeer;
/* When the last complete or partial readout ended (nil before the first). */
@property(nonatomic,readonly) NSDate *readAt;
/* The connected glasses report TD_CAP_BATTERY_HOLD. */
@property(nonatomic,readonly) BOOL holdSupported;
/* The last OK hold reply from the connected glasses (TBH_W_* words); holdKnown NO before the first. */
@property(nonatomic,readonly) BOOL holdKnown;
- (uint16_t)holdWord:(unsigned)index;
/* Asks for a hold of `periods` (one of TIOBatteryHoldPeriods) or ends one; done once with the reply or the failure in
 * note. One request at a time, shared with readAll. */
- (void)hold:(uint16_t)periods done:(void(^)(void))done;
- (void)releaseHold:(void(^)(void))done;
/* The connected glasses report TD_CAP_BATTERY_LIMIT. */
@property(nonatomic,readonly) BOOL limitSupported;
/* The last OK LIMIT reply from the connected glasses (TBL_W_* words); limitKnown NO before the first. */
@property(nonatomic,readonly) BOOL limitKnown;
- (uint16_t)limitWord:(unsigned)index;
/* When the last OK LIMIT reply came back (clock), 0 before the first. */
@property(nonatomic,readonly) double limitAt;
/* A LIMIT reply is known that sets a level and came back at most TIOBatteryOldSeconds ago: the Home card, which shows no
 * time, says what the glasses do with the limit only from such a one. */
@property(nonatomic,readonly) BOOL limitStateCurrent;
/* The phone clock, seconds since 1970 (default the system clock): when a page's reply and a LIMIT reply came back. */
@property(nonatomic,copy) double(^clock)(void);
/* OK LIMIT replies so far (any peer): a caller tells "answered now" from "nothing sent" by comparing it before and after. */
@property(nonatomic,readonly) NSUInteger limitReplies;
/* Sends one LIMIT (target 0 or a valid target, TBL_F_* flags); done once with the reply or the failure in note. One
 * request at a time, shared with readAll and the hold: busy means nothing is sent and done runs at once (the caller
 * sees no new reply in limitReplies and tries again). */
- (void)limit:(uint8_t)target flags:(uint8_t)flags done:(void(^)(void))done;
/* The same, but silence is not followed by the status check (upTimeout): one frame, whatever comes back. */
- (void)limitOnce:(uint8_t)target flags:(uint8_t)flags done:(void(^)(void))done;
/* A request could go out now: the app is in front and no flash has been prepared or started. */
@property(nonatomic,readonly) BOOL sendingAllowed;
- (BOOL)consume:(NSDictionary *)event;
- (void)cancel;
/* Called once for every hold or limit request when it ends: the op (TBQ_OP_HOLD, TBQ_OP_RELEASE or TBQ_OP_LIMIT), the
 * periods asked for (0 for RELEASE; for LIMIT the target << 8 | flags sent), the result (TBA_R_* or TIOBatteryResult*)
 * and, for an OK reply, the TBH_W_* or TBL_W_* words (else NULL). */
@property(nonatomic,copy) void(^holdEnded)(uint8_t op,uint16_t periods,unsigned result,const uint16_t *words);
/* Called after any BLOCKED reply (a page, HOLD, RELEASE or LIMIT; for a LIMIT its flags, else 0), after done. The glasses
 * end a hold and turn the limit off on any request that fails their gate (battery_native.c), so the link also drops the
 * last LIMIT reply (limitKnown NO) and the app sends the chosen limit again. */
@property(nonatomic,copy) void(^refused)(uint8_t op,uint8_t flags,BOOL lost);
/* TIOProtocolLinkState() (-1 unknown, 0 down, 1 up); nil: always up. */
@property(nonatomic,copy) NSInteger(^linkState)(void);   /* a request sent while not up that gets no reply calls refused (lost YES) */
@property(nonatomic,copy) void(^upTimeout)(NSString *peer); /* one status check after silence on an up link */
/* Called after every OK LIMIT reply from the connected glasses (QUERY included), with its TBL_W_* words, after done. */
@property(nonatomic,copy) void(^limitAnswered)(const uint16_t *words);
@end
BOOL TIOBatteryIsReply(NSDictionary *event);
/* The last LIMIT reply says that neither side is on a charger. */
BOOL TIOBatteryLimitOffCharger(TIOBatteryLink *link);
/* "Charge to full this time" is in force on a charger. Off the charger the flag says nothing certain: firmware up to
 * 1.0.7.22.1 keeps it after a finished full charge until the next insertion, which then ends that request. */
BOOL TIOBatteryFullInForce(TIOBatteryLink *link);
/* Each side's level as the glasses show it (TIOBatteryShownLevel), for the gauges and the Home card; -1 for none. Each
 * side takes the newer of the last readout's page 0 (RepSOC) and the last LIMIT reply's LEVEL word, where only a word
 * just read (below) competes with a readout (others never beat one). Words are not used
 * with the limit off (the glasses then read no level), nor when that side's WHY is NO_LEVEL or UNSAFE. A word counts as
 * just read while its WHY is charging, held or low VCell and the reply is at most TIOBatteryLevelFreshSeconds old;
 * other words (oldWords YES) stand only next to each other, never next to a fresh value or an empty side, where the side
 * falls back to its readout or to nothing. noValue: an empty side the readout found unreadable, or one the glasses
 * answered about with the limit on but with no level to show (NO_LEVEL, UNSAFE, or a word not shown: NO_SOURCE,
 * FULL_ONCE). */
typedef struct {NSInteger level[2];BOOL oldWords;BOOL noValue[2];} TIOBatteryLevels;
/* A LEVEL word counts as just read for this long after its reply: the glasses' own TBL_STALE_PERIODS (20 x 500 ms). */
extern const double TIOBatteryLevelFreshSeconds;
TIOBatteryLevels TIOBatteryShownLevels(TIOBatteryLink *link);
/* A status line (nil for none) with "Last levels the glasses read" after it (" · ") when v shows LIMIT words the glasses
 * did not just read (oldWords): the Battery page's pill and the Home card's line. */
NSString *TIOBatteryLevelsLine(NSString *line,TIOBatteryLevels v);
/* The Home card's levels (TIOBatteryCachedState): TIOBatteryShownLevels, but both sides or none. The card cannot say why
 * a side is empty, so one side alone would read as the whole battery. */
TIOBatteryLevels TIOBatteryCardLevels(TIOBatteryLink *link);
/* When the Home card's level read (readLevels) is tried: once per start, `delay` seconds after it, and while the
 * capability bits are not known yet, the link is busy, or a levels read was cut short, at most `tries` more times 4 s
 * apart. A start replaces the one
 * before. A try sends nothing and stops when the link is down (observe's linkState 0), the connected peer is no longer
 * the one at the start, the log records
 * (its samples read both sides), the glasses lack the readout, or a readout of these glasses is known. Only after a
 * return to the app (active, below) are known levels read again, once they are old (levelsDue). `after` runs a
 * block later on the main queue (dispatch_after in the app); `done` runs after a levels read ends. */
@interface TIOBatteryLevelsScheduler:NSObject
- (instancetype)initWithLink:(TIOBatteryLink *)link recording:(BOOL(^)(void))recording after:(void(^)(NSTimeInterval seconds,dispatch_block_t block))after done:(void(^)(void))done;
- (void)start:(NSTimeInterval)delay tries:(unsigned)tries;
/* Called when the link comes up (linkChanged to state 1), after the readout is forgotten. */
@property(nonatomic,copy) void(^cameUp)(void);
/* The app's connection events on `center` (ProtocolContext.h): linkChanged (TIOProtocolLinkDidChangeNotification;
 * linkState gives TIOProtocolLinkState(): -1 unknown, 0 down, 1 up), deviceChanged (TIOProtocolDeviceDidChange) and
 * active (UIApplicationDidBecomeActive). A link state change forgets the readout (forgetReadout) and runs done; the
 * link coming up starts the levels read 3 s later, a device id set (also the same id again) 3 s later, a return to the
 * app 1 s later. */
/* Called after each OK LIMIT reply: when it carries a word just read, done runs once more when that word ages out
 * (TIOBatteryLevelFreshSeconds after the reply), so the gauges, the Home card and the label follow without a new reply.
 * A newer reply replaces the pending one. */
- (void)limitAnswered;
- (void)observe:(NSNotificationCenter *)center linkChanged:(NSString *)linkChanged deviceChanged:(NSString *)deviceChanged active:(NSString *)active linkState:(NSInteger(^)(void))linkState;
@end
/* The charge limit's re-arm (the glasses keep the limit in RAM only), with its state, so battery-info tests it.
 * One per app (BatteryInfoUI.m). armedPeer: the peer whose glasses answered the chosen setting; pending: the chosen
 * setting has not reached the glasses connected now (the row says Not saved); note: why the last set did not. Nothing
 * is asked for or sent before a level is chosen. `after` runs a block later on the main queue, `whenIdle` once the
 * link is free (the battery log's queue), capsRefresh asks for the capability bits (YES: asked), changed redraws. */
@interface TIOChargeLimitArmer:NSObject
- (instancetype)initWithLink:(TIOBatteryLink *)link setting:(TIOChargeLimitSetting *)setting whenIdle:(void(^)(dispatch_block_t block))whenIdle after:(void(^)(NSTimeInterval seconds,dispatch_block_t block))after capsRefresh:(BOOL(^)(void))capsRefresh changed:(void(^)(void))changed;
@property(nonatomic,copy) NSString *armedPeer;
@property(nonatomic) BOOL pending;
@property(nonatomic,copy) NSString *note;
/* Sends what `setting` calls for (commandToSendWithFull:) on `link` once whenIdle runs; done(YES) when the glasses
 * answered OK just now. The page's own link and setting may be other ones (the preview). */
- (void)send:(int)full link:(TIOBatteryLink *)link setting:(TIOChargeLimitSetting *)setting whenIdle:(void(^)(dispatch_block_t block))whenIdle done:(void(^)(BOOL ok))done;
/* Re-arm the glasses now connected `after` seconds from now: caps first (asked for once when not known), then up to 3
 * retries 2 s apart, then armLater. */
- (void)arm:(NSTimeInterval)after;
/* A re-arm that could not finish: pending, and tried again 30 s later, at most 10 times per connection. */
- (void)armLater;
/* The glasses accepted an unlock. With a limit chosen (not off), whatever an earlier reply said: the capability bits are
 * asked for once when not known, then the limit is sent once. No retry, no status check and no resync follows, whatever
 * comes back: a failure only shows as Not saved. The 3 fast re-arms are given back, the slow tries and the resyncs are not. */
- (void)unlocked;
/* New glasses (another device id): the counters start again. */
- (void)newPeer;
/* Every OK LIMIT reply: one that differs from the setting is sent again, at most once per 30 s and 3 times in a row. */
- (void)answered:(const uint16_t *)words;
/* A request the glasses refused (BLOCKED), or one sent while the link was not up that got no reply (lost YES): they may
 * have turned the limit off. */
- (void)refused:(uint8_t)op flags:(uint8_t)flags lost:(BOOL)lost;
/* The link came up again (also for the same device id): a chosen level is sent again, and off when it is still pending. */
- (void)linkUp;
/* A device id was set (TIOProtocolDeviceDidChangeNotification). */
- (void)deviceSet;
/* The device id at start (no notification for it): taken as known, so its first deviceSet is not a new peer. */
- (void)noteDevice;
@end
