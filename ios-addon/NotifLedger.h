#import <Foundation/Foundation.h>
// Notification delivery ledger (Future directions 2: measure first). Observe-only: it reads the copy of each ANCS
// notification that the glasses send to the phone (business 21, PbMsg type 1, SEND_ANCS) and keeps counts and a short
// list of recent arrivals. It sends nothing, consumes nothing and changes no event. It keeps no notification text:
// only byte lengths, script classes, the app id, the ANCS numbers and a hash used to spot repeats. Nothing is written
// to disk. The stock glasses send this copy for every ANCS item except calls and items they drop as older than the
// moment ANCS was enabled, and they send it before they decide to show, queue or drop the item (static reading of
// stock 1.0.6.11 and 1.0.7.22, private notes), so an arrival here means "reached the glasses", not "shown on the lens".

// Script classes of one text field. NonASCII is any code point above U+007F.
typedef NS_OPTIONS(uint32_t, TIONotifText) {
    TIONotifTextNonASCII    = 1u << 0,
    TIONotifTextCJK         = 1u << 1,   // U+2E80..U+2FDF, U+3000..U+303F, U+3400..U+4DBF, U+4E00..U+9FFF, U+F900..U+FAFF, U+FF00..U+FFEF
    TIONotifTextKana        = 1u << 2,   // U+3040..U+30FF, U+31F0..U+31FF
    TIONotifTextHangul      = 1u << 3,   // U+1100..U+11FF, U+3130..U+318F, U+AC00..U+D7AF
    TIONotifTextRTL         = 1u << 4,   // U+0590..U+08FF (Hebrew, Arabic, Syriac, Thaana, NKo, ...), U+FB1D..U+FDFF, U+FE70..U+FEFF
    TIONotifTextAstral      = 1u << 5,   // any code point above U+FFFF: most emoji, rare hanzi, symbols
    TIONotifTextEmojiBMP    = 1u << 6,   // U+231A..U+231B, U+23E9..U+23F3, U+25FD..U+25FE, U+2600..U+27BF, U+2B00..U+2BFF, U+FE0F (emoji
                                         // presentation), U+200D (zero-width joiner)
    TIONotifTextOtherScript = 1u << 7,   // U+0900..U+0DFF (Indic), U+0E00..U+0EFF (Thai, Lao), U+1000..U+109F (Myanmar), U+1780..U+17FF (Khmer)
    TIONotifTextReplacement = 1u << 8,   // U+FFFD: a byte sequence that was not valid UTF-8 somewhere on the way
};

// One text field's facts. nearCap: the field is within 3 bytes of the cap the glasses ask iOS for (iOS cuts at that
// many bytes; whether it cuts on a character boundary or appends an ellipsis is not known, so "near" and not "at").
// cap 0 means no cap is known for the field and nearCap stays NO.
typedef struct { NSUInteger bytes; uint32_t text; BOOL nearCap; } TIONotifFacts;
FOUNDATION_EXPORT TIONotifFacts TIONotifFactsForText(NSString *text, NSUInteger capBytes);

// The caps stock 1.0.6.11 asks iOS for in its Get Notification Attributes request (title 256, subtitle 256, message
// 414 bytes; private notes, survey 02 finding 3). Stock 1.0.7.22 asks for the same three.
FOUNDATION_EXPORT const NSUInteger TIONotifTitleCap, TIONotifSubtitleCap, TIONotifBodyCap;

// The ANCS Date attribute as the glasses forward it, "yyyyMMdd'T'HHmmss" in the iPhone's local time; nil when the text
// has another form. The phone and the notification share one clock, so arrival minus this date is the delay from the
// notification's creation on the iPhone to the copy's arrival back on the phone (1 s resolution).
FOUNDATION_EXPORT NSDate *TIONotifParseDate(NSString *text, NSTimeZone *zone);

// The PbMsg envelope of a glasses message: field 2 (varint, message type) and field 3 (bytes, JSON text). Fields 1 and
// 4 and any other varint or length-delimited field are skipped. NO for any other wire type, a truncated field, or a
// missing field 2 or 3.
FOUNDATION_EXPORT BOOL TIONotifReadPbMsg(NSData *payload, int64_t *type, NSData **json);

// UTF-8 with every invalid byte replaced by U+FFFD (EF BF BD; one per byte that starts no valid sequence), so a body
// that reached the phone cut inside a character still parses and is counted under TIONotifTextReplacement. Overlong
// forms, surrogates and code points above U+10FFFF count as invalid. Returns the input itself when it is valid.
FOUNDATION_EXPORT NSData *TIONotifRepairUTF8(NSData *data, BOOL *changed);

typedef NS_ENUM(NSInteger, TIONotifNote) {
    TIONotifNoteIgnored = 0,     // not business 21 type 1
    TIONotifNoteMalformed,       // business 21 type 1 whose payload or JSON could not be read
    TIONotifNoteNew,             // first time this content was seen
    TIONotifNoteRepeatSameLink,  // the same content (app, title, subtitle, body, date) again on the same link; the date has
                                 // 1 s resolution, so two different notifications with the same text in the same second count here
    TIONotifNoteRepeatNewLink,   // the same content again after a reconnect
};

@interface TIONotifLedger : NSObject
// recent: how many arrivals the recent list keeps (oldest dropped first); keys: how many content hashes are kept for
// the repeat check (oldest dropped first). Both at least 1.
- (instancetype)initWithRecent:(NSUInteger)recent keys:(NSUInteger)keys zone:(NSTimeZone *)zone NS_DESIGNATED_INITIALIZER;
- (instancetype)init;   // 64 recent, 512 keys, NSTimeZone.localTimeZone (follows a later change of the phone's zone)
// A link came up: a new link generation starts (repeats are then counted as RepeatNewLink).
- (void)linkUp;
// One glasses-to-phone message: business id, the PbMsg payload, the arrival time.
- (TIONotifNote)noteBusiness:(NSInteger)business payload:(NSData *)payload at:(NSDate *)now;
// One SEND_ANCS JSON object (what noteBusiness: reads from the payload).
- (TIONotifNote)noteMirror:(NSDictionary *)mirror at:(NSDate *)now;
// Every counter by name (NSNumber values). Names are stable: see NotifLedger.m kCounterNames. One item counts once in
// anyEmoji (astral or emojiBMP) and once in anyScript (kana, hangul, rtl or otherScript), however many of those classes
// it holds. A missing app name arrives in one of two ways: empty (emptyAppName), or, from glasses on 1.0.7.22, which put
// the app id in its place, equal to the app id (nameIsAppId).
- (NSDictionary<NSString *, NSNumber *> *)counters;
// The recent arrivals, newest first, as facts without any text: app (the app id, empty when it is missing), delay (whole
// seconds; not there when the date is unreadable or lies ahead), title, subtitle and body (lengths in bytes), and marks:
// near-cap, astral, emoji, script, bad-utf8, pre-existing, repeat, repeat-after-reconnect.
- (NSArray<NSDictionary<NSString *, id> *> *)recent;
@property (nonatomic, readonly) NSUInteger link;   // link generation, 0 before the first linkUp
@end
