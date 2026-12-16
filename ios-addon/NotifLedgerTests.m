#import "NotifLedger.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
// Host tests for NotifLedger.m. No device, channel, network or file I/O: every message is built here. The mirror keys
// and the timestamp form follow the one glasses-to-phone business 21 type 1 message in the private wire findings
// (notificationUID, appId, appName, title, subtitle, content, location, carrier, timestamp, eventId, eventFlags,
// categoryID, categoryCount).

static NSMutableData *Varint(NSMutableData *d, uint64_t v) {
    do { uint8_t b = v & 0x7f; v >>= 7; if (v) b |= 0x80; [d appendBytes:&b length:1]; } while (v);
    return d;
}
static NSData *PbMsg(int64_t type, NSData *json, BOOL withF4) {
    NSMutableData *d = [NSMutableData new];
    Varint(d, (1 << 3) | 0); Varint(d, 1);
    Varint(d, (2 << 3) | 0); Varint(d, (uint64_t)type);
    if (json) { Varint(d, (3 << 3) | 2); Varint(d, json.length); [d appendData:json]; }
    if (withF4) { Varint(d, (4 << 3) | 2); Varint(d, 0); }
    return d;
}
static NSDictionary *Mirror(NSString *uid, NSString *title, NSString *body, NSString *stamp, long flags, long cat) {
    return @{@"notificationUID": uid, @"appId": @"com.example.chat", @"appName": @"Chat", @"title": title, @"subtitle": @"",
             @"content": body, @"location": @"", @"carrier": @"", @"timestamp": stamp, @"eventId": @0, @"eventFlags": @(flags),
             @"categoryID": @(cat), @"categoryCount": @1};
}
static NSData *JSON(NSDictionary *d) { return [NSJSONSerialization dataWithJSONObject:d options:0 error:NULL]; }
static NSString *Repeat(NSString *unit, NSUInteger n) { return [@"" stringByPaddingToLength:unit.length * n withString:unit startingAtIndex:0]; }
static long long C(TIONotifLedger *l, NSString *name) { NSNumber *v = l.counters[name]; assert(v); return v.longLongValue; }

static void facts(void) {
    TIONotifFacts f = TIONotifFactsForText(@"Hello", 256);
    assert(f.bytes == 5 && f.text == 0 && !f.nearCap);
    f = TIONotifFactsForText(@"你好", 0);
    assert(f.bytes == 6 && (f.text & TIONotifTextCJK) && (f.text & TIONotifTextNonASCII) && !(f.text & TIONotifTextKana));
    assert(TIONotifFactsForText(@"こんにちは", 0).text & TIONotifTextKana);
    assert(TIONotifFactsForText(@"안녕하세요", 0).text & TIONotifTextHangul);
    // Hangul at the ends of each range: Jamo U+1100..U+11FF, compatibility jamo U+3131..U+318E, syllables U+AC00..U+D7A3;
    // the outward neighbours are not Hangul: U+10FF (Georgian), U+1200 (Ethiopic), U+312F (Bopomofo), U+3190 (kanbun mark),
    // U+ABFF (Meetei Mayek)
    const unichar hangulEdges[] = {0x1100, 0x11ff, 0x3131, 0x318e, 0xac00, 0xd7a3};
    for (size_t k = 0; k < sizeof hangulEdges / sizeof hangulEdges[0]; k++)
        assert(TIONotifFactsForText([NSString stringWithCharacters:&hangulEdges[k] length:1], 0).text & TIONotifTextHangul);
    const unichar notHangul[] = {0x10ff, 0x1200, 0x312f, 0x3190, 0xabff};
    for (size_t k = 0; k < sizeof notHangul / sizeof notHangul[0]; k++)
        assert(!(TIONotifFactsForText([NSString stringWithCharacters:&notHangul[k] length:1], 0).text & TIONotifTextHangul));
    assert(TIONotifFactsForText(@"مرحبا", 0).text & TIONotifTextRTL);
    assert(TIONotifFactsForText(@"שלום", 0).text & TIONotifTextRTL);
    assert(TIONotifFactsForText(@"สวัสดี", 0).text & TIONotifTextOtherScript);
    f = TIONotifFactsForText(@"ok \U0001F600", 0);                    // emoji outside the BMP, a surrogate pair in NSString
    assert(f.bytes == 7 && (f.text & TIONotifTextAstral) && !(f.text & TIONotifTextEmojiBMP));
    assert(TIONotifFactsForText(@"☀️", 0).text & TIONotifTextEmojiBMP);   // sun with emoji presentation
    // the emoji below U+FFFF that need no U+FE0F and stand outside U+2600..U+27BF and U+2B00..U+2BFF (Unicode 13
    // Emoji_Presentation): watch, hourglass, four double triangles, alarm clock, running hourglass, two squares; their
    // outward neighbours are not counted
    const unichar bmpEmoji[] = {0x231a, 0x231b, 0x23e9, 0x23ea, 0x23eb, 0x23ec, 0x23f0, 0x23f3, 0x25fd, 0x25fe};
    for (size_t k = 0; k < sizeof bmpEmoji / sizeof bmpEmoji[0]; k++)
        assert(TIONotifFactsForText([NSString stringWithCharacters:&bmpEmoji[k] length:1], 0).text & TIONotifTextEmojiBMP);
    const unichar notEmoji[] = {0x2319, 0x231c, 0x23e8, 0x23f4, 0x25fc, 0x25ff};
    for (size_t k = 0; k < sizeof notEmoji / sizeof notEmoji[0]; k++)
        assert(!(TIONotifFactsForText([NSString stringWithCharacters:&notEmoji[k] length:1], 0).text & TIONotifTextEmojiBMP));
    assert(TIONotifFactsForText(@"a�b", 0).text & TIONotifTextReplacement);
    assert(!(TIONotifFactsForText(@"café", 0).text & ~(uint32_t)TIONotifTextNonASCII));   // Latin-1: non-ASCII only
    // nearCap: within 3 bytes of the cap (414 for the body): 138 hanzi = 414 B, 137 = 411 B, 136 = 408 B
    assert(TIONotifFactsForText(Repeat(@"字", 138), TIONotifBodyCap).nearCap);
    assert(TIONotifFactsForText(Repeat(@"字", 137), TIONotifBodyCap).nearCap);
    assert(!TIONotifFactsForText(Repeat(@"字", 136), TIONotifBodyCap).nearCap);
    assert(TIONotifFactsForText(Repeat(@"a", 256), TIONotifTitleCap).nearCap && !TIONotifFactsForText(Repeat(@"a", 252), TIONotifTitleCap).nearCap);
    assert(!TIONotifFactsForText(Repeat(@"a", 9999), 0).nearCap);   // no cap known
    f = TIONotifFactsForText((NSString *)(id)@5, 10);                 // not a string
    assert(f.bytes == 0 && f.text == 0 && !f.nearCap);
    unichar lone = 0xd83d;
    f = TIONotifFactsForText([NSString stringWithCharacters:&lone length:1], 0);   // a lone high surrogate does not read past the end
    assert(f.text & TIONotifTextNonASCII);
}

static void dates(void) {
    NSTimeZone *utc = [NSTimeZone timeZoneForSecondsFromGMT:0];
    NSDate *d = TIONotifParseDate(@"20261214T213000", utc);
    assert(d && (long long)d.timeIntervalSince1970 == 1797283800LL);   // 2026-12-14 21:30:00 UTC
    NSDate *p = TIONotifParseDate(@"20261214T213000", [NSTimeZone timeZoneForSecondsFromGMT:-8 * 3600]);
    assert(p && (long long)[p timeIntervalSinceDate:d] == 8 * 3600);
    assert(!TIONotifParseDate(@"2026-12-14 21:30", utc));
    assert(!TIONotifParseDate(@"20261214X213000", utc));
    assert(!TIONotifParseDate(@"20261214T21300", utc));
    assert(!TIONotifParseDate(@"20260231T000000", utc));     // 31 February
    assert(!TIONotifParseDate(@"20261214T243000", utc));
    assert(!TIONotifParseDate(@"2026121AT213000", utc));
    assert(!TIONotifParseDate(nil, utc));
    assert(TIONotifParseDate(@"20240229T120000", utc));      // a leap day
}

static void pbmsg(void) {
    NSData *js = [@"{\"a\":1}" dataUsingEncoding:NSUTF8StringEncoding], *out = nil; int64_t type = -1;
    assert(TIONotifReadPbMsg(PbMsg(1, js, NO), &type, &out) && type == 1 && [out isEqual:js]);
    assert(TIONotifReadPbMsg(PbMsg(23, js, YES), &type, &out) && type == 23 && [out isEqual:js]);
    assert(!TIONotifReadPbMsg(PbMsg(1, nil, NO), &type, &out));            // no JSON field
    NSMutableData *bad = [PbMsg(1, js, NO) mutableCopy]; uint8_t fixed32 = (5 << 3) | 5; [bad appendBytes:&fixed32 length:1];
    assert(!TIONotifReadPbMsg(bad, &type, &out));                          // a wire type the envelope never uses
    NSData *whole = PbMsg(1, js, NO); NSData *cut = [whole subdataWithRange:NSMakeRange(0, whole.length - 2)];
    assert(!TIONotifReadPbMsg(cut, &type, &out));                          // length runs past the end
    cut = [whole subdataWithRange:NSMakeRange(0, whole.length - 1)];
    assert(!TIONotifReadPbMsg(cut, &type, &out));                          // length one byte past the end
    // the longest valid varint: a type of 2^64-1 takes 10 bytes and must still parse
    assert(TIONotifReadPbMsg(PbMsg(-1, js, NO), &type, &out) && type == -1 && [out isEqual:js]);
    // a payload that ends on a continuation byte: the bytes after the end ("\x00\x00") would finish a field 0 varint and
    // let the envelope parse, so a missing end test reads past the end and returns YES
    NSData *whole1 = PbMsg(1, js, NO);
    static uint8_t endsOnCont[64];
    assert(whole1.length + 3 <= sizeof endsOnCont);
    memcpy(endsOnCont, whole1.bytes, whole1.length); endsOnCont[whole1.length] = 0x80; endsOnCont[whole1.length + 1] = 0; endsOnCont[whole1.length + 2] = 0;
    assert(!TIONotifReadPbMsg([NSData dataWithBytesNoCopy:endsOnCont length:whole1.length + 1 freeWhenDone:NO], &type, &out));
    // the same for a field VALUE: a complete key (field 2, varint) and a value that ends on a continuation byte; the
    // static "\x00\x00" after the end would finish the value, so an end test of > instead of >= returns YES
    static uint8_t valueOnCont[64];
    assert(whole1.length + 4 <= sizeof valueOnCont);
    memcpy(valueOnCont, whole1.bytes, whole1.length);
    valueOnCont[whole1.length] = 0x10; valueOnCont[whole1.length + 1] = 0x80; valueOnCont[whole1.length + 2] = 0; valueOnCont[whole1.length + 3] = 0;
    assert(!TIONotifReadPbMsg([NSData dataWithBytesNoCopy:valueOnCont length:whole1.length + 2 freeWhenDone:NO], &type, &out));
    uint8_t endless[12]; memset(endless, 0xff, sizeof endless);
    assert(!TIONotifReadPbMsg([NSData dataWithBytes:endless length:sizeof endless], &type, &out));
    assert(!TIONotifReadPbMsg((NSData *)(id)@"x", &type, &out));
    assert(!TIONotifReadPbMsg([NSData data], &type, &out));
}

static NSData *B(const char *bytes, size_t n) { return [NSData dataWithBytes:bytes length:n]; }
static void repair(void) {
    BOOL changed = YES; NSData *ok = B("a\xc3\xa9\xe5\xad\x97\xf0\x9f\x98\x80", 10);
    assert(TIONotifRepairUTF8(ok, &changed) == ok && !changed);                       // valid: the same object back
    // cut at the very end; the bytes after the end are the rest of the character, so a read past the end would
    // decode it whole instead of replacing the cut lead byte
    static char tail[] = "ab\xe5\xad\x97";
    NSData *r = TIONotifRepairUTF8([NSData dataWithBytesNoCopy:tail length:3 freeWhenDone:NO], &changed);
    assert(changed && [r isEqual:B("ab\xef\xbf\xbd", 5)]);
    // the same with two bytes of the character inside the data: the sequence's last byte is exactly one past the end
    // (i + need == n), so an end test of <= instead of < decodes the static \x97 after the end
    r = TIONotifRepairUTF8([NSData dataWithBytesNoCopy:tail length:4 freeWhenDone:NO], &changed);
    assert(changed && [r isEqual:B("ab\xef\xbf\xbd\xef\xbf\xbd", 8)]);
    r = TIONotifRepairUTF8(B("\xe5\xad", 2), &changed);                                // two bytes of a three-byte character
    assert(changed && [r isEqual:B("\xef\xbf\xbd\xef\xbf\xbd", 6)]);
    r = TIONotifRepairUTF8(B("\xc0\xaf", 2), &changed);                                // overlong '/'
    assert(changed && r.length == 6);
    r = TIONotifRepairUTF8(B("\xed\xa0\x80", 3), &changed);                           // a surrogate
    assert(changed && r.length == 9);
    r = TIONotifRepairUTF8(B("\xf4\x90\x80\x80x", 5), &changed);                      // above U+10FFFF
    assert(changed && r.length == 13);
    r = TIONotifRepairUTF8(B("\xff", 1), &changed);
    assert(changed && [r isEqual:B("\xef\xbf\xbd", 3)]);
    r = TIONotifRepairUTF8([NSData data], &changed);
    assert(!changed && r.length == 0);
}

static void ledger(void) {
    NSTimeZone *utc = [NSTimeZone timeZoneForSecondsFromGMT:0];
    TIONotifLedger *l = [[TIONotifLedger alloc] initWithRecent:8 keys:64 zone:utc];
    NSDate *t0 = TIONotifParseDate(@"20261214T213000", utc);
    [l linkUp];
    assert(l.link == 1 && C(l, @"links") == 1);
    NSData *m1 = PbMsg(1, JSON(Mirror(@"7", @"Secret title", @"Secret body", @"20261214T213000", 0x10, 4)), NO);
    assert([l noteBusiness:21 payload:m1 at:[t0 dateByAddingTimeInterval:3]] == TIONotifNoteNew);
    assert(C(l, @"messages") == 1 && C(l, @"mirrors") == 1 && C(l, @"new") == 1 && C(l, @"cat4") == 1 && C(l, @"delay2to5s") == 1);
    assert(C(l, @"delayKnown") == 1 && C(l, @"delaySumS") == 3 && C(l, @"delayMaxS") == 3);
    // the recent list keeps these facts and nothing else: not the title, the text or the app's name
    assert([l.recent.firstObject isEqual:(@{@"app": @"com.example.chat", @"delay": @3, @"title": @12, @"subtitle": @0, @"body": @11, @"marks": @[]})]);
    // the same item again on the same link, then after a reconnect
    assert([l noteBusiness:21 payload:m1 at:[t0 dateByAddingTimeInterval:4]] == TIONotifNoteRepeatSameLink);
    assert(C(l, @"repeatSameLink") == 1 && C(l, @"repeatNewLink") == 0);   // the counter of its own kind only
    [l linkUp];
    assert([l noteBusiness:21 payload:m1 at:[t0 dateByAddingTimeInterval:60]] == TIONotifNoteRepeatNewLink);
    assert(C(l, @"repeatSameLink") == 1 && C(l, @"repeatNewLink") == 1 && C(l, @"delayOver30s") == 1 && C(l, @"delayMaxS") == 60);
    assert(C(l, @"uidReuseSameLink") == 0);
    // other businesses and other business 21 types are not mirrors
    assert([l noteBusiness:20 payload:m1 at:t0] == TIONotifNoteIgnored);
    long long messages = C(l, @"messages");
    assert([l noteBusiness:21 payload:PbMsg(23, JSON(@{@"x": @1}), NO) at:t0] == TIONotifNoteIgnored);
    assert(C(l, @"messages") == messages + 1 && C(l, @"mirrors") == 3);
    // malformed envelope and malformed JSON
    assert([l noteBusiness:21 payload:[NSData dataWithBytes:"\x08" length:1] at:t0] == TIONotifNoteMalformed);
    assert([l noteBusiness:21 payload:PbMsg(1, [@"[1,2]" dataUsingEncoding:NSUTF8StringEncoding], NO) at:t0] == TIONotifNoteMalformed);
    assert([l noteBusiness:21 payload:PbMsg(1, [@"{\"a\":" dataUsingEncoding:NSUTF8StringEncoding], NO) at:t0] == TIONotifNoteMalformed);
    assert(C(l, @"malformed") == 3);
    // a body cut inside a three-byte character: E5 AD (of U+5B57) then the closing quote
    NSMutableData *cutJSON = [[@"{\"notificationUID\":\"9\",\"appId\":\"com.example.chat\",\"title\":\"t\",\"content\":\"字" dataUsingEncoding:NSUTF8StringEncoding] mutableCopy];
    [cutJSON appendBytes:"\xe5\xad\"," length:4];
    [cutJSON appendData:[@"\"timestamp\":\"20261214T213000\",\"eventFlags\":0,\"categoryID\":2}" dataUsingEncoding:NSUTF8StringEncoding]];
    assert([l noteBusiness:21 payload:PbMsg(1, cutJSON, NO) at:t0] == TIONotifNoteNew);
    assert(C(l, @"repairedUTF8") == 1 && C(l, @"replacement") == 1 && C(l, @"cjk") >= 1 && C(l, @"delayUnder2s") == 1);
    // flags, categories, a missing app name, a bad and a future date
    NSMutableDictionary *pre = [Mirror(@"11", @"a", @"b", @"bad", 4 | 1 | 2, 12) mutableCopy]; pre[@"appName"] = @"";
    assert([l noteMirror:pre at:t0] == TIONotifNoteNew);
    assert(C(l, @"preExisting") == 1 && C(l, @"silent") == 1 && C(l, @"important") == 1 && C(l, @"catOther") == 1 && C(l, @"emptyAppName") == 2 && C(l, @"delayUnknown") == 1);   // the cut mirror above had no appName either
    assert([l noteMirror:Mirror(@"12", @"a", @"c", @"20261214T213010", 0, 0) at:t0] == TIONotifNoteNew);
    // each flag bit alone counts only its own counter
    assert([l noteMirror:Mirror(@"17", @"f", @"1", @"bad", 1, 0) at:t0] == TIONotifNoteNew);
    assert(C(l, @"silent") == 2 && C(l, @"important") == 1 && C(l, @"preExisting") == 1);
    assert([l noteMirror:Mirror(@"18", @"f", @"2", @"bad", 2, 0) at:t0] == TIONotifNoteNew);
    assert(C(l, @"silent") == 2 && C(l, @"important") == 2 && C(l, @"preExisting") == 1);
    assert([l noteMirror:Mirror(@"19", @"f", @"4", @"bad", 4, 0) at:t0] == TIONotifNoteNew);
    assert(C(l, @"silent") == 2 && C(l, @"important") == 2 && C(l, @"preExisting") == 2 && C(l, @"delayUnknown") == 4);
    assert(C(l, @"delayNegative") == 1);
    // bucket edges: 2 s is 2to5s, 5 s is 5to30s, 30 s is over30s
    assert([l noteMirror:Mirror(@"16", @"e", @"1", @"20261214T213000", 0, 0) at:[t0 dateByAddingTimeInterval:1]] == TIONotifNoteNew);
    assert(C(l, @"delayUnder2s") == 2);
    assert([l noteMirror:Mirror(@"13", @"e", @"2", @"20261214T213000", 0, 0) at:[t0 dateByAddingTimeInterval:2]] == TIONotifNoteNew);
    assert([l noteMirror:Mirror(@"14", @"e", @"5", @"20261214T213000", 0, 0) at:[t0 dateByAddingTimeInterval:5]] == TIONotifNoteNew);
    assert([l noteMirror:Mirror(@"15", @"e", @"30", @"20261214T213000", 0, 0) at:[t0 dateByAddingTimeInterval:30]] == TIONotifNoteNew);
    assert(C(l, @"delay2to5s") == 3 && C(l, @"delay5to30s") == 1 && C(l, @"delayOver30s") == 2);
    assert([l noteMirror:(NSDictionary *)(id)@"x" at:t0] == TIONotifNoteMalformed);
    // the same UID with new content on one link (stock drops ANCS Modified, so this should stay 0 on stock glasses)
    assert([l noteMirror:Mirror(@"20", @"a", @"one", @"20261214T213000", 0, 1) at:t0] == TIONotifNoteNew);
    assert([l noteMirror:Mirror(@"20", @"a", @"two", @"20261214T213000", 0, 1) at:t0] == TIONotifNoteNew);
    assert(C(l, @"uidReuseSameLink") == 1);
    [l linkUp];   // UIDs are per link: the same UID on the next link is not a reuse
    assert([l noteMirror:Mirror(@"20", @"a", @"three", @"20261214T213000", 0, 1) at:t0] == TIONotifNoteNew);
    assert(C(l, @"uidReuseSameLink") == 1);
    // script and cap counters through the whole path
    assert([l noteMirror:Mirror(@"30", @"\U0001F600", Repeat(@"字", 138), @"20261214T213000", 0, 4) at:t0] == TIONotifNoteNew);
    assert(C(l, @"bodyNearCap") == 1 && C(l, @"astral") == 1);
    assert(l.recent.count == 8);                                              // capped at 8, newest first
    assert([l.recent.firstObject isEqual:(@{@"app": @"com.example.chat", @"delay": @0, @"title": @4, @"subtitle": @0, @"body": @414, @"marks": @[@"near-cap", @"astral"]})]);
    // every counter name is present
    assert(l.counters.count == 50);
}

// One mirror per text class: the class reaches the counter of its own name and no other class counter (every class
// but plain non-ASCII also counts nonASCII). The text sits in the title, the subtitle or the body in turn, so a class
// seen in any one of the three fields counts. Then a title-only and a subtitle-only near-cap mirror.
static void classes(void) {
    NSTimeZone *utc = [NSTimeZone timeZoneForSecondsFromGMT:0];
    TIONotifLedger *l = [[TIONotifLedger alloc] initWithRecent:8 keys:64 zone:utc];
    NSDate *t0 = TIONotifParseDate(@"20261214T213000", utc);
    NSArray<NSString *> *names = @[@"nonASCII", @"cjk", @"kana", @"hangul", @"rtl", @"astral", @"emojiBMP", @"otherScript", @"replacement"];
    struct { NSString *text, *counter; } cases[] = {
        {@"café", @"nonASCII"}, {@"字", @"cjk"}, {@"こ", @"kana"}, {@"안", @"hangul"}, {@"ש", @"rtl"}, {@"\U0001F600", @"astral"},
        {@"☀", @"emojiBMP"}, {@"ส", @"otherScript"}, {@"�", @"replacement"}};
    NSArray<NSString *> *fields = @[@"title", @"subtitle", @"content"];
    for (size_t k = 0; k < sizeof cases / sizeof cases[0]; k++) {
        NSDictionary<NSString *, NSNumber *> *before = l.counters;
        NSMutableDictionary *m = [Mirror([NSString stringWithFormat:@"c%zu", k], @"t", @"b", @"20261214T213000", 0, 1) mutableCopy];
        NSString *field = fields[k % fields.count];
        m[field] = [m[field] stringByAppendingString:cases[k].text];
        assert([l noteMirror:m at:t0] == TIONotifNoteNew);
        for (NSString *name in names) {
            long long grew = C(l, name) - before[name].longLongValue;
            BOOL expected = [name isEqual:cases[k].counter] || [name isEqual:@"nonASCII"];
            if (grew != (expected ? 1 : 0)) { fprintf(stderr, "class %s: counter %s grew by %lld\n", cases[k].counter.UTF8String, name.UTF8String, grew); assert(0); }
        }
    }
    // near-cap in one field at a time: only that field's counter, and the recent list says near-cap
    NSMutableDictionary *titleCap = [Mirror(@"n1", Repeat(@"a", 256), @"b", @"20261214T213000", 0, 1) mutableCopy];
    assert([l noteMirror:titleCap at:t0] == TIONotifNoteNew);
    assert(C(l, @"titleNearCap") == 1 && C(l, @"subtitleNearCap") == 0 && C(l, @"bodyNearCap") == 0);
    assert([l.recent.firstObject[@"title"] isEqual:@256] && [l.recent.firstObject[@"marks"] isEqual:@[@"near-cap"]]);
    NSMutableDictionary *subCap = [Mirror(@"n2", @"t", @"b", @"20261214T213000", 0, 1) mutableCopy]; subCap[@"subtitle"] = Repeat(@"a", 256);
    assert([l noteMirror:subCap at:t0] == TIONotifNoteNew);
    assert(C(l, @"titleNearCap") == 1 && C(l, @"subtitleNearCap") == 1 && C(l, @"bodyNearCap") == 0);
    assert([l.recent.firstObject[@"subtitle"] isEqual:@256] && [l.recent.firstObject[@"marks"] isEqual:@[@"near-cap"]]);
}

// The repeat key is app, title, subtitle, body and the ANCS date, and nothing else: the same content under another UID
// and other flags is a repeat, and a change in any one of the five parts is a new item.
static void repeatKey(void) {
    NSTimeZone *utc = [NSTimeZone timeZoneForSecondsFromGMT:0];
    TIONotifLedger *l = [[TIONotifLedger alloc] initWithRecent:8 keys:64 zone:utc];
    NSDate *t0 = TIONotifParseDate(@"20261214T213000", utc);
    NSMutableDictionary *base = [Mirror(@"1", @"title", @"body", @"20261214T213000", 0, 1) mutableCopy]; base[@"subtitle"] = @"sub";
    assert([l noteMirror:base at:t0] == TIONotifNoteNew);
    NSMutableDictionary *m = [base mutableCopy]; m[@"notificationUID"] = @"2"; m[@"eventFlags"] = @16; m[@"categoryID"] = @4;
    assert([l noteMirror:m at:t0] == TIONotifNoteRepeatSameLink);
    NSDictionary *changes = @{@"appId": @"com.example.mail", @"title": @"title2", @"subtitle": @"sub2", @"content": @"body2", @"timestamp": @"20261214T213001"};
    for (NSString *part in changes) {
        m = [base mutableCopy]; m[part] = changes[part];
        if ([l noteMirror:m at:t0] != TIONotifNoteNew) { fprintf(stderr, "repeat key: a new %s gave no new item\n", part.UTF8String); assert(0); }
    }
    assert(C(l, @"new") == 6 && C(l, @"repeatSameLink") == 1 && C(l, @"repeatNewLink") == 0);
}

// The counters the page shows: an item with several emoji or script classes counts once, and a missing app name is told
// from a present one whether it arrives empty (1.0.6.11) or as the app id (1.0.7.22).
static void pageCounters(void) {
    NSTimeZone *utc = [NSTimeZone timeZoneForSecondsFromGMT:0];
    TIONotifLedger *l = [[TIONotifLedger alloc] initWithRecent:8 keys:64 zone:utc];
    NSDate *t0 = TIONotifParseDate(@"20261214T213000", utc);
    struct { NSString *text; long long emoji, script; } cases[] = {
        {@"plain", 0, 0}, {@"café 字", 0, 0}, {@"\U0001F600", 1, 0}, {@"☀", 1, 0}, {@"\u23f0", 1, 0}, {@"\U0001F600☀", 1, 0},
        {@"こ", 0, 1}, {@"안", 0, 1}, {@"ש", 0, 1}, {@"ส", 0, 1}, {@"こ안שส", 0, 1}, {@"こ☀\U0001F600", 1, 1}};
    for (size_t k = 0; k < sizeof cases / sizeof cases[0]; k++) {
        long long emoji = C(l, @"anyEmoji"), script = C(l, @"anyScript");
        NSString *uid = [NSString stringWithFormat:@"p%zu", k];
        assert([l noteMirror:Mirror(uid, uid, cases[k].text, @"20261214T213000", 0, 1) at:t0] == TIONotifNoteNew);
        if (C(l, @"anyEmoji") - emoji != cases[k].emoji || C(l, @"anyScript") - script != cases[k].script) { fprintf(stderr, "page counters: case %zu\n", k); assert(0); }
    }
    assert(C(l, @"emptyAppName") == 0 && C(l, @"nameIsAppId") == 0);
    NSMutableDictionary *m = [Mirror(@"n1", @"t", @"1", @"20261214T213000", 0, 1) mutableCopy]; m[@"appName"] = m[@"appId"];
    assert([l noteMirror:m at:t0] == TIONotifNoteNew && C(l, @"nameIsAppId") == 1 && C(l, @"emptyAppName") == 0);
    m = [Mirror(@"n2", @"t", @"2", @"20261214T213000", 0, 1) mutableCopy]; m[@"appName"] = @""; m[@"appId"] = @"";   // both empty: empty, not equal
    assert([l noteMirror:m at:t0] == TIONotifNoteNew && C(l, @"nameIsAppId") == 1 && C(l, @"emptyAppName") == 1);
}

static void bounds(void) {
    NSTimeZone *utc = [NSTimeZone timeZoneForSecondsFromGMT:0];
    TIONotifLedger *l = [[TIONotifLedger alloc] initWithRecent:0 keys:2 zone:utc];   // 0 is raised to 1
    NSDate *t0 = TIONotifParseDate(@"20261214T213000", utc);
    for (int i = 0; i < 3; i++) assert([l noteMirror:Mirror([@(i) stringValue], @"t", [@(i) stringValue], @"20261214T213000", 0, 1) at:t0] == TIONotifNoteNew);
    assert(l.recent.count == 1);
    // keys hold 2: item 0 was evicted, so it counts as new; item 2 is still known
    assert([l noteMirror:Mirror(@"0", @"t", @"0", @"20261214T213000", 0, 1) at:t0] == TIONotifNoteNew);
    assert([l noteMirror:Mirror(@"2", @"t", @"2", @"20261214T213000", 0, 1) at:t0] == TIONotifNoteRepeatSameLink);
    TIONotifLedger *d = [TIONotifLedger new];
    assert(d.link == 0 && d.recent.count == 0 && d.counters.count == 50);
    assert([d noteMirror:Mirror(@"1", @"t", @"b", @"20261214T213000", 0, 1) at:nil] == TIONotifNoteNew && C(d, @"delayUnknown") == 1);
}

int main(void) {
    @autoreleasepool { facts(); dates(); pbmsg(); repair(); ledger(); classes(); repeatKey(); pageCounters(); bounds(); }
    puts("NotifLedger: PASS");
    return 0;
}
