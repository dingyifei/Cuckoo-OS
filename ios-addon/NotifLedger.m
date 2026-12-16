#import "NotifLedger.h"
#import <CommonCrypto/CommonDigest.h>
// See NotifLedger.h. Pure Foundation: no UIKit, no channel, no file. Main thread only (the hook calls it there); the
// class itself takes no lock.

const NSUInteger TIONotifTitleCap = 0x100, TIONotifSubtitleCap = 0x100, TIONotifBodyCap = 0x19e;

static BOOL In(uint32_t c, uint32_t lo, uint32_t hi) { return c >= lo && c <= hi; }

static uint32_t ClassOf(uint32_t c) {
    if (c < 0x80) return 0;
    uint32_t t = TIONotifTextNonASCII;
    if (c > 0xffff) return t | TIONotifTextAstral;
    if (In(c, 0x2e80, 0x2fdf) || In(c, 0x3000, 0x303f) || In(c, 0x3400, 0x4dbf) || In(c, 0x4e00, 0x9fff) || In(c, 0xf900, 0xfaff) || In(c, 0xff00, 0xffef)) t |= TIONotifTextCJK;
    if (In(c, 0x3040, 0x30ff) || In(c, 0x31f0, 0x31ff)) t |= TIONotifTextKana;
    if (In(c, 0x1100, 0x11ff) || In(c, 0x3130, 0x318f) || In(c, 0xac00, 0xd7af)) t |= TIONotifTextHangul;
    if (In(c, 0x0590, 0x08ff) || In(c, 0xfb1d, 0xfdff) || In(c, 0xfe70, 0xfeff)) t |= TIONotifTextRTL;
    if (In(c, 0x231a, 0x231b) || In(c, 0x23e9, 0x23f3) || In(c, 0x25fd, 0x25fe) || In(c, 0x2600, 0x27bf) || In(c, 0x2b00, 0x2bff) || c == 0xfe0f || c == 0x200d) t |= TIONotifTextEmojiBMP;
    if (In(c, 0x0900, 0x0dff) || In(c, 0x0e00, 0x0eff) || In(c, 0x1000, 0x109f) || In(c, 0x1780, 0x17ff)) t |= TIONotifTextOtherScript;
    if (c == 0xfffd) t |= TIONotifTextReplacement;
    return t;
}

TIONotifFacts TIONotifFactsForText(NSString *text, NSUInteger capBytes) {
    TIONotifFacts f = {0, 0, NO};
    if (![text isKindOfClass:NSString.class] || !text.length) return f;
    f.bytes = [text lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
    NSUInteger n = text.length;
    for (NSUInteger i = 0; i < n; i++) {
        unichar u = [text characterAtIndex:i];
        uint32_t c = u;
        if (u >= 0xd800 && u <= 0xdbff && i + 1 < n) {
            unichar l = [text characterAtIndex:i + 1];
            if (l >= 0xdc00 && l <= 0xdfff) { c = 0x10000 + ((uint32_t)(u - 0xd800) << 10) + (l - 0xdc00); i++; }
        }
        f.text |= ClassOf(c);
    }
    f.nearCap = capBytes > 0 && f.bytes + 3 >= capBytes;
    return f;
}

NSDate *TIONotifParseDate(NSString *text, NSTimeZone *zone) {
    if (![text isKindOfClass:NSString.class] || text.length != 15 || [text characterAtIndex:8] != 'T') return nil;
    int v[6] = {0}; const int at[6] = {0, 4, 6, 9, 11, 13}, len[6] = {4, 2, 2, 2, 2, 2};
    for (int k = 0; k < 6; k++) for (int j = 0; j < len[k]; j++) {
        unichar ch = [text characterAtIndex:at[k] + j];
        if (ch < '0' || ch > '9') return nil;
        v[k] = v[k] * 10 + (ch - '0');
    }
    NSDateComponents *d = [NSDateComponents new];
    d.year = v[0]; d.month = v[1]; d.day = v[2]; d.hour = v[3]; d.minute = v[4]; d.second = v[5];
    if (d.month < 1 || d.month > 12 || d.day < 1 || d.day > 31 || d.hour > 23 || d.minute > 59 || d.second > 60) return nil;
    NSCalendar *cal = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    cal.timeZone = zone ?: NSTimeZone.localTimeZone;   // localTimeZone follows a later change of the phone's zone
    NSDate *date = [cal dateFromComponents:d];
    // Reject a day the month does not have (dateFromComponents rolls 31 February into March).
    NSDateComponents *back = date ? [cal components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay fromDate:date] : nil;
    if (!back || back.year != v[0] || back.month != v[1] || back.day != v[2]) return nil;
    return date;
}

static BOOL Varint(const uint8_t *p, NSUInteger n, NSUInteger *i, uint64_t *out) {
    uint64_t v = 0;
    for (int shift = 0; shift < 64; shift += 7) {
        if (*i >= n) return NO;
        uint8_t b = p[(*i)++];
        v |= (uint64_t)(b & 0x7f) << shift;
        if (!(b & 0x80)) { *out = v; return YES; }
    }
    return NO;
}

BOOL TIONotifReadPbMsg(NSData *payload, int64_t *type, NSData **json) {
    if (![payload isKindOfClass:NSData.class]) return NO;
    const uint8_t *p = payload.bytes; NSUInteger n = payload.length, i = 0;
    BOOL haveType = NO; NSData *text = nil; int64_t t = 0;
    while (i < n) {
        uint64_t key;
        if (!Varint(p, n, &i, &key)) return NO;
        uint64_t field = key >> 3, wire = key & 7, v;
        if (wire == 0) {
            if (!Varint(p, n, &i, &v)) return NO;
            if (field == 2) { t = (int64_t)v; haveType = YES; }
        } else if (wire == 2) {
            if (!Varint(p, n, &i, &v) || v > n - i) return NO;
            if (field == 3) text = [payload subdataWithRange:NSMakeRange(i, (NSUInteger)v)];
            i += (NSUInteger)v;
        } else return NO;
    }
    if (!haveType || !text) return NO;
    if (type) *type = t;
    if (json) *json = text;
    return YES;
}

// See NotifLedger.h.
NSData *TIONotifRepairUTF8(NSData *in, BOOL *changed) {
    const uint8_t *p = in.bytes; NSUInteger n = in.length, i = 0;
    NSMutableData *out = nil;
    while (i < n) {
        uint8_t b = p[i]; NSUInteger need = b < 0x80 ? 0 : (b & 0xe0) == 0xc0 ? 1 : (b & 0xf0) == 0xe0 ? 2 : (b & 0xf8) == 0xf0 ? 3 : 9;
        BOOL ok = need != 9 && i + need < n;   // the sequence's last byte is inside the data
        if (ok && need) {
            for (NSUInteger k = 1; ok && k <= need; k++) ok = (p[i + k] & 0xc0) == 0x80;
            if (ok) {
                uint32_t c = need == 1 ? (b & 0x1f) : need == 2 ? (b & 0x0f) : (b & 0x07);
                for (NSUInteger k = 1; k <= need; k++) c = (c << 6) | (p[i + k] & 0x3f);
                const uint32_t min[4] = {0, 0x80, 0x800, 0x10000};
                ok = c >= min[need] && c <= 0x10ffff && !(c >= 0xd800 && c <= 0xdfff);
            }
        }
        if (ok) { if (out) [out appendBytes:p + i length:need + 1]; i += need + 1; continue; }
        if (!out) { out = [NSMutableData dataWithBytes:p length:i]; }
        static const uint8_t rep[3] = {0xef, 0xbf, 0xbd};
        [out appendBytes:rep length:3]; i += 1;
    }
    if (changed) *changed = out != nil;
    return out ?: in;
}

static NSString *const kCounterNames[] = {
    @"links", @"messages", @"mirrors", @"malformed", @"repairedUTF8", @"new", @"repeatSameLink", @"repeatNewLink", @"uidReuseSameLink",
    @"preExisting", @"silent", @"important", @"titleNearCap", @"subtitleNearCap", @"bodyNearCap", @"emptyAppName",
    @"nonASCII", @"cjk", @"kana", @"hangul", @"rtl", @"astral", @"emojiBMP", @"otherScript", @"replacement",
    @"anyEmoji", @"anyScript", @"nameIsAppId",   // what the page shows: see NotifLedger.h counters
    @"delayKnown", @"delayUnknown", @"delayNegative", @"delayUnder2s", @"delay2to5s", @"delay5to30s", @"delayOver30s", @"delayMaxS", @"delaySumS",
    @"cat0", @"cat1", @"cat2", @"cat3", @"cat4", @"cat5", @"cat6", @"cat7", @"cat8", @"cat9", @"cat10", @"cat11", @"catOther",
};

@implementation TIONotifLedger {
    NSUInteger _recentMax, _keysMax;
    NSTimeZone *_zone;
    NSMutableDictionary<NSString *, NSNumber *> *_counts;
    NSMutableArray<NSDictionary<NSString *, id> *> *_recent; // newest last
    NSMutableDictionary<NSData *, NSNumber *> *_keyLink; // content hash -> link generation it was last seen on
    NSMutableArray<NSData *> *_keyOrder;              // oldest first
    NSMutableDictionary<NSString *, NSData *> *_uidKey; // this link's UID -> content hash
}

// localTimeZone, not systemTimeZone: it follows a change of the phone's zone while the app runs, and TIONotifParseDate
// builds its calendar per message, so each date is read in the zone current at its arrival.
- (instancetype)init { return [self initWithRecent:64 keys:512 zone:NSTimeZone.localTimeZone]; }

- (instancetype)initWithRecent:(NSUInteger)recent keys:(NSUInteger)keys zone:(NSTimeZone *)zone {
    if (!(self = [super init])) return nil;
    _recentMax = MAX(recent, (NSUInteger)1); _keysMax = MAX(keys, (NSUInteger)1); _zone = zone ?: NSTimeZone.localTimeZone;
    _counts = [NSMutableDictionary new];
    for (size_t k = 0; k < sizeof kCounterNames / sizeof kCounterNames[0]; k++) _counts[kCounterNames[k]] = @0;
    _recent = [NSMutableArray new]; _keyLink = [NSMutableDictionary new]; _keyOrder = [NSMutableArray new]; _uidKey = [NSMutableDictionary new];
    return self;
}

- (void)add:(NSString *)name by:(long long)n { _counts[name] = @(_counts[name].longLongValue + n); }
- (void)bump:(NSString *)name { [self add:name by:1]; }

- (void)linkUp { _link++; [_uidKey removeAllObjects]; [self bump:@"links"]; }

- (TIONotifNote)noteBusiness:(NSInteger)business payload:(NSData *)payload at:(NSDate *)now {
    if (business != 21) return TIONotifNoteIgnored;
    int64_t type = 0; NSData *json = nil;
    if (!TIONotifReadPbMsg(payload, &type, &json)) { [self bump:@"messages"]; [self bump:@"malformed"]; return TIONotifNoteMalformed; }
    [self bump:@"messages"];
    if (type != 1) return TIONotifNoteIgnored;
    BOOL repaired = NO; NSData *clean = TIONotifRepairUTF8(json, &repaired);
    id obj = [NSJSONSerialization JSONObjectWithData:clean options:0 error:NULL];
    if (![obj isKindOfClass:NSDictionary.class]) { [self bump:@"mirrors"]; [self bump:@"malformed"]; return TIONotifNoteMalformed; }
    if (repaired) [self bump:@"repairedUTF8"];
    return [self noteMirror:obj at:now];
}

static NSString *Str(NSDictionary *d, NSString *k) { id v = d[k]; return [v isKindOfClass:NSString.class] ? v : [v isKindOfClass:NSNumber.class] ? [v stringValue] : @""; }
static long long Num(NSDictionary *d, NSString *k, long long fallback) { id v = d[k]; return [v isKindOfClass:NSNumber.class] ? [v longLongValue] : fallback; }

static NSData *Hash(NSArray<NSString *> *parts) {
    NSMutableData *all = [NSMutableData new];
    for (NSString *s in parts) { NSData *b = [s dataUsingEncoding:NSUTF8StringEncoding]; uint32_t n = (uint32_t)b.length; [all appendBytes:&n length:4]; [all appendData:b]; }
    uint8_t h[CC_SHA256_DIGEST_LENGTH]; CC_SHA256(all.bytes, (CC_LONG)all.length, h);
    return [NSData dataWithBytes:h length:16];
}

- (TIONotifNote)noteMirror:(NSDictionary *)m at:(NSDate *)now {
    if (![m isKindOfClass:NSDictionary.class]) { [self bump:@"malformed"]; return TIONotifNoteMalformed; }
    [self bump:@"mirrors"];
    NSString *uid = Str(m, @"notificationUID"), *app = Str(m, @"appId"), *title = Str(m, @"title"), *sub = Str(m, @"subtitle"), *body = Str(m, @"content"), *stamp = Str(m, @"timestamp");
    long long flags = Num(m, @"eventFlags", 0), cat = Num(m, @"categoryID", -1);
    if (flags & 4) [self bump:@"preExisting"];
    if (flags & 1) [self bump:@"silent"];
    if (flags & 2) [self bump:@"important"];
    if (!Str(m, @"appName").length) [self bump:@"emptyAppName"];
    else if ([Str(m, @"appName") isEqualToString:app]) [self bump:@"nameIsAppId"];
    [self bump:(cat >= 0 && cat <= 11) ? [NSString stringWithFormat:@"cat%lld", cat] : @"catOther"];

    TIONotifFacts ft = TIONotifFactsForText(title, TIONotifTitleCap), fs = TIONotifFactsForText(sub, TIONotifSubtitleCap), fb = TIONotifFactsForText(body, TIONotifBodyCap);
    if (ft.nearCap) [self bump:@"titleNearCap"];
    if (fs.nearCap) [self bump:@"subtitleNearCap"];
    if (fb.nearCap) [self bump:@"bodyNearCap"];
    uint32_t text = ft.text | fs.text | fb.text;
    struct { uint32_t bit; NSString *name; } classes[] = {
        {TIONotifTextNonASCII, @"nonASCII"}, {TIONotifTextCJK, @"cjk"}, {TIONotifTextKana, @"kana"}, {TIONotifTextHangul, @"hangul"},
        {TIONotifTextRTL, @"rtl"}, {TIONotifTextAstral, @"astral"}, {TIONotifTextEmojiBMP, @"emojiBMP"}, {TIONotifTextOtherScript, @"otherScript"},
        {TIONotifTextReplacement, @"replacement"}};
    for (size_t k = 0; k < sizeof classes / sizeof classes[0]; k++) if (text & classes[k].bit) [self bump:classes[k].name];
    const uint32_t emoji = TIONotifTextAstral | TIONotifTextEmojiBMP, script = TIONotifTextKana | TIONotifTextHangul | TIONotifTextRTL | TIONotifTextOtherScript;
    if (text & emoji) [self bump:@"anyEmoji"];
    if (text & script) [self bump:@"anyScript"];

    NSDate *created = TIONotifParseDate(stamp, _zone);
    NSNumber *known = nil;   // the delay in whole seconds, when there is one
    if (!created || !now) [self bump:@"delayUnknown"];
    else {
        double s = [now timeIntervalSinceDate:created];
        if (s < -1.0) [self bump:@"delayNegative"];
        else {
            long long delay = s < 0 ? 0 : (long long)s;   // the date has whole seconds: up to 1 s of the delay is unseen
            [self bump:@"delayKnown"]; [self add:@"delaySumS" by:delay];
            if (delay > _counts[@"delayMaxS"].longLongValue) _counts[@"delayMaxS"] = @(delay);
            [self bump:delay < 2 ? @"delayUnder2s" : delay < 5 ? @"delay2to5s" : delay < 30 ? @"delay5to30s" : @"delayOver30s"];
            known = @(delay);
        }
    }

    NSData *key = Hash(@[app, title, sub, body, stamp]);
    TIONotifNote note = TIONotifNoteNew;
    NSNumber *seen = _keyLink[key];
    if (seen) {
        note = seen.unsignedIntegerValue == _link ? TIONotifNoteRepeatSameLink : TIONotifNoteRepeatNewLink;
        [self bump:note == TIONotifNoteRepeatSameLink ? @"repeatSameLink" : @"repeatNewLink"];
        [_keyOrder removeObject:key];
    } else [self bump:@"new"];
    _keyLink[key] = @(_link); [_keyOrder addObject:key];
    while (_keyOrder.count > _keysMax) { [_keyLink removeObjectForKey:_keyOrder.firstObject]; [_keyOrder removeObjectAtIndex:0]; }
    if (uid.length) {
        NSData *before = _uidKey[uid];
        if (before && ![before isEqual:key]) [self bump:@"uidReuseSameLink"];
        _uidKey[uid] = key;
    }

    NSMutableArray *marks = [NSMutableArray new];
    if (fb.nearCap || ft.nearCap || fs.nearCap) [marks addObject:@"near-cap"];
    if (text & TIONotifTextAstral) [marks addObject:@"astral"];
    if (text & TIONotifTextEmojiBMP) [marks addObject:@"emoji"];
    if (text & script) [marks addObject:@"script"];
    if (text & TIONotifTextReplacement) [marks addObject:@"bad-utf8"];
    if (flags & 4) [marks addObject:@"pre-existing"];
    if (note == TIONotifNoteRepeatSameLink) [marks addObject:@"repeat"];
    if (note == TIONotifNoteRepeatNewLink) [marks addObject:@"repeat-after-reconnect"];
    NSMutableDictionary *facts = [@{@"app": app, @"title": @(ft.bytes), @"subtitle": @(fs.bytes), @"body": @(fb.bytes), @"marks": marks} mutableCopy];
    if (known) facts[@"delay"] = known;
    [_recent addObject:facts];
    while (_recent.count > _recentMax) [_recent removeObjectAtIndex:0];
    return note;
}

- (NSDictionary<NSString *, NSNumber *> *)counters { return [_counts copy]; }
- (NSArray<NSDictionary<NSString *, id> *> *)recent { return _recent.reverseObjectEnumerator.allObjects; }
@end
