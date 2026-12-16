#import "NotifReport.h"
#import "NotifLedger.h"
#import "TIOLanguage.h"
#include <assert.h>
#include <stdio.h>
// Host tests for NotifReport.m, the rows of Developer > Notification counts and the text it copies. The counters come
// from a real ledger fed with made-up notifications, so a counter the ledger renames shows up here. No device, no UIKit.
// argv: the ios-addon folder, for the one line in GlassesChannelHook.m that starts the counting.

static NSDictionary *Item(int uid, NSString *app, NSString *name, NSString *title, NSString *body, NSString *stamp, long flags) {
    return @{@"notificationUID": @(uid).stringValue, @"appId": app, @"appName": name, @"title": title, @"subtitle": @"", @"content": body,
             @"timestamp": stamp, @"eventFlags": @(flags), @"categoryID": @4};
}
static NSString *Value(NSArray<NSDictionary *> *groups, NSString *key) {
    NSString *found = nil;
    for (NSDictionary *g in groups) for (NSDictionary *r in g[@"rows"]) if ([r[@"key"] isEqual:key]) { assert(!found); found = r[@"value"]; }
    assert(found); return found;
}
static void Expect(NSArray<NSDictionary *> *groups, NSString *key, NSString *want) {
    NSString *got = Value(groups, key);
    if (![got isEqualToString:want]) { fprintf(stderr, "row %s: %s, expected %s\n", key.UTF8String, got.UTF8String, want.UTF8String); assert(0); }
}

int main(int argc, char **argv) {
    @autoreleasepool {
        assert(argc == 2);
        TIOSetUILanguageOverride(@"en");
        NSTimeZone *utc = [NSTimeZone timeZoneForSecondsFromGMT:0];
        TIONotifLedger *l = [[TIONotifLedger alloc] initWithRecent:8 keys:64 zone:utc];
        // Every counter the rows read is one the ledger keeps: a missing name would read as 0 for ever.
        NSDictionary *empty = l.counters;
        for (NSString *name in @[@"new", @"repeatSameLink", @"repeatNewLink", @"malformed", @"delayKnown", @"delayUnknown", @"delayNegative", @"delayUnder2s",
                                 @"delay2to5s", @"delay5to30s", @"delayOver30s", @"delayMaxS", @"delaySumS", @"titleNearCap", @"subtitleNearCap", @"bodyNearCap",
                                 @"anyEmoji", @"anyScript", @"replacement", @"preExisting", @"emptyAppName", @"nameIsAppId"]) assert(empty[name]);
        assert(TIONotifReportTotal(empty) == 0 && !TIONotifReportHasData(empty));
        NSArray *groups = TIONotifReportGroups(empty, nil);
        Expect(groups, @"total", @"0"); Expect(groups, @"delayAverage", @"-"); Expect(groups, @"delayMax", @"-");   // no time known yet
        assert([groups.firstObject[@"rows"] count] == 1);                                                         // no date, no date row

        NSDate *t0 = TIONotifParseDate(@"20261214T213000", utc);
        NSString *longBody = [@"" stringByPaddingToLength:414 withString:@"a" startingAtIndex:0];
        NSDictionary *first = Item(1, @"com.example.chat", @"Chat", @"Secret", @"hello", @"20261214T213000", 0);
        [l noteMirror:first at:t0];                                                                                                   // 0 s
        [l noteMirror:first at:t0];                                                                                                   // the same again
        [l noteMirror:Item(2, @"com.example.mail", @"com.example.mail", @"b", longBody, @"20261214T212955", 0) at:t0];                // 5 s, cut, no name
        [l noteMirror:Item(3, @"com.example.news", @"", @"c", @"\U0001F600☀", @"20261214T212900", 0) at:t0];                          // 60 s, emoji, no name
        [l noteMirror:Item(4, @"com.example.news", @"News", @"d", @"こ", @"bad", 4) at:t0];                                           // no time, old
        [l linkUp];
        [l noteMirror:first at:t0];                                                                                                   // again after a reconnect
        [l noteMirror:(NSDictionary *)(id)@"x" at:t0];                                                                                // not readable
        NSDictionary *c = l.counters;
        assert(TIONotifReportTotal(c) == 6 && TIONotifReportHasData(c));
        groups = TIONotifReportGroups(c, t0);
        Expect(groups, @"total", @"6");
        Expect(groups, @"delayUnder2s", @"3"); Expect(groups, @"delay2to5s", @"0"); Expect(groups, @"delay5to30s", @"1"); Expect(groups, @"delayOver30s", @"1");
        Expect(groups, @"delayAverage", @"13.0 s"); Expect(groups, @"delayMax", @"60 s"); Expect(groups, @"delayUnknown", @"1");       // (0+0+5+60+0)/5
        Expect(groups, @"titleNearCap", @"0"); Expect(groups, @"subtitleNearCap", @"0"); Expect(groups, @"bodyNearCap", @"1");
        Expect(groups, @"anyEmoji", @"1"); Expect(groups, @"anyScript", @"1"); Expect(groups, @"replacement", @"0");
        Expect(groups, @"repeatSameLink", @"1"); Expect(groups, @"repeatNewLink", @"1"); Expect(groups, @"preExisting", @"1");
        Expect(groups, @"noName", @"2"); Expect(groups, @"malformed", @"1");
        assert(Value(groups, @"since").length);
        // The four time rows and Time not known add up to the total.
        long long sum = 0; for (NSString *k in @[@"delayUnder2s", @"delay2to5s", @"delay5to30s", @"delayOver30s", @"delayUnknown"]) sum += Value(groups, k).longLongValue;
        assert(sum == TIONotifReportTotal(c));
        // A build that only ever gets unreadable copies says so instead of looking empty.
        TIONotifLedger *odd = [TIONotifLedger new]; [odd noteMirror:(NSDictionary *)(id)@"x" at:t0];
        assert(TIONotifReportTotal(odd.counters) == 0 && TIONotifReportHasData(odd.counters));

        // Latest: the whole line of each arrival, newest first. No title, no text and no app name ("Chat", "News") is in it.
        NSArray *lines = TIONotifReportLatest(l.recent);
        NSArray *want = @[@"0 s · com.example.chat · Title 6, subtitle 0, text 5 bytes · Again after reconnecting",
                          @"Time not known · com.example.news · Title 1, subtitle 0, text 3 bytes · Other scripts · Older than the connection",
                          @"60 s · com.example.news · Title 1, subtitle 0, text 7 bytes · With emoji",
                          @"5 s · com.example.mail · Title 1, subtitle 0, text 414 bytes · Probably cut short",
                          @"0 s · com.example.chat · Title 6, subtitle 0, text 5 bytes · Arrived twice",
                          @"0 s · com.example.chat · Title 6, subtitle 0, text 5 bytes"];
        if (![lines isEqual:want]) { fprintf(stderr, "latest: %s\n", [lines componentsJoinedByString:@"\n"].UTF8String); assert(0); }
        // One with no app id, a damaged character and an emoji below U+FFFF.
        [odd noteMirror:Item(1, @"", @"", @"t", @"\ufffd\u23f0", @"bad", 0) at:t0];
        assert([TIONotifReportLatest(odd.recent) isEqual:(@[@"Time not known · No app identifier · Title 1, subtitle 0, text 6 bytes · With emoji · Damaged characters"])]);
        // The page lists the newest eight of the app's own ledger, which keeps more than that.
        TIONotifLedger *many = [TIONotifLedger new];
        for (int i = 0; i < 9; i++) [many noteMirror:Item(i, [NSString stringWithFormat:@"com.example.app%d", i], @"App", @"t", @"b", @"20261214T213000", 0) at:t0];
        NSArray *latest = TIONotifReportLatest(many.recent);
        assert(many.recent.count == 9 && latest.count == 8 && [latest[0] containsString:@"com.example.app8 "] && [latest[7] containsString:@"com.example.app1 "]);
        assert(TIONotifReportLatest(@[]).count == 0);

        // Every title has both languages: none shows its key, and Chinese differs from English.
        NSMutableDictionary<NSString *, NSString *> *english = [NSMutableDictionary new];
        void (^check)(NSString *, NSString *) = ^(NSString *key, NSString *title) {
            NSString *en = english[key];
            if (!title.length || [title hasPrefix:@"notifCounts."] || [title isEqualToString:en]) { fprintf(stderr, "title %s: %s\n", key.UTF8String, title.UTF8String); assert(0); }
            if (!en) english[key] = title;
        };
        for (NSString *language in @[@"en", @"zh"]) {
            TIOSetUILanguageOverride(language);
            for (NSDictionary *g in TIONotifReportGroups(c, t0)) {
                check([@"group " stringByAppendingString:g[@"key"]], g[@"title"]);
                for (NSDictionary *r in g[@"rows"]) check(r[@"key"], r[@"title"]);
            }
        }
        Expect(TIONotifReportGroups(c, t0), @"delayMax", @"60 秒");
        assert([TIONotifReportLatest(l.recent)[3] isEqual:@"5 秒 · com.example.mail · 标题 1、副标题 0、正文 414 字节 · 可能被截短"]);

        // The copied text: times and numbers, no app id, no text, no zero.
        NSString *text = TIONotifReportText(c, t0, [t0 dateByAddingTimeInterval:3600]);
        assert([text hasPrefix:@"notification counts 2026-12-14T21:30:00Z to 2026-12-14T22:30:00Z\n"]);
        assert([text containsString:@"\nnew 4\n"] && [text containsString:@"\ndelayMaxS 60\n"] && [text containsString:@"\nnameIsAppId 1\n"]);
        assert(![text containsString:@"com.example"] && ![text containsString:@"Secret"] && ![text containsString:@" 0\n"]);
        assert([TIONotifReportText(empty, nil, t0) isEqualToString:@"notification counts ? to 2026-12-14T21:30:00Z\n"]);

        // Counted since: installing the channel hook starts it. The first message may come hours later, and most messages never
        // reach the ledger's line.
        NSString *hook = [NSString stringWithContentsOfFile:[@(argv[1]) stringByAppendingPathComponent:@"GlassesChannelHook.m"] encoding:NSUTF8StringEncoding error:nil];
        NSArray *install = [hook componentsSeparatedByString:@"BOOL TIOInstallGlassesChannelHook(void){"]; assert(install.count == 2);
        NSString *body = [install[1] componentsSeparatedByString:@"\nBOOL "].firstObject;
        assert([body rangeOfString:@"Installed=YES;"].location < [body rangeOfString:@"TIONotifLedgerCountingSince()"].location && [body containsString:@"TIONotifLedgerCountingSince()"]);
    }
    puts("NotifReport: PASS");
    return 0;
}
