#import "NotifReport.h"
#import "TIOLanguage.h"

static long long N(NSDictionary<NSString *, NSNumber *> *c, NSString *name) { return c[name].longLongValue; }

long long TIONotifReportTotal(NSDictionary<NSString *, NSNumber *> *c) { return N(c, @"new") + N(c, @"repeatSameLink") + N(c, @"repeatNewLink"); }
BOOL TIONotifReportHasData(NSDictionary<NSString *, NSNumber *> *c) { return TIONotifReportTotal(c) > 0 || N(c, @"malformed") > 0; }

static NSString *Count(long long n) { return [NSString stringWithFormat:@"%lld", n]; }
static NSString *Seconds(NSString *format, double s) { return [NSString stringWithFormat:format, s]; }
static NSDictionary *Row(NSString *key, NSString *title, NSString *value) { return @{@"key": key, @"title": title, @"value": value}; }
static NSDictionary *Group(NSString *key, NSString *title, NSArray<NSDictionary *> *rows) { return @{@"key": key, @"title": title, @"rows": rows}; }

NSArray<NSDictionary *> *TIONotifReportGroups(NSDictionary<NSString *, NSNumber *> *c, NSDate *since) {
    NSMutableArray *arrived = [NSMutableArray arrayWithObject:Row(@"total", TIOText(@"notifCounts.total"), Count(TIONotifReportTotal(c)))];
    if (since) [arrived addObject:Row(@"since", TIOText(@"notifCounts.since"),
        [NSDateFormatter localizedStringFromDate:since dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle])];
    long long known = N(c, @"delayKnown");
    NSString *none = @"-";   // no time was readable yet, so there is no average and no slowest
    return @[
        Group(@"arrived", TIOText(@"notifCounts.group.arrived"), arrived),
        Group(@"delay", TIOText(@"notifCounts.group.delay"), @[
            Row(@"delayUnder2s", TIOText(@"notifCounts.delay.under2"), Count(N(c, @"delayUnder2s"))),
            Row(@"delay2to5s", TIOText(@"notifCounts.delay.2to5"), Count(N(c, @"delay2to5s"))),
            Row(@"delay5to30s", TIOText(@"notifCounts.delay.5to30"), Count(N(c, @"delay5to30s"))),
            Row(@"delayOver30s", TIOText(@"notifCounts.delay.over30"), Count(N(c, @"delayOver30s"))),
            Row(@"delayAverage", TIOText(@"notifCounts.delay.average"), known ? Seconds(TIOText(@"notifCounts.seconds.average"), (double)N(c, @"delaySumS") / (double)known) : none),
            Row(@"delayMax", TIOText(@"notifCounts.delay.slowest"), known ? Seconds(TIOText(@"notifCounts.seconds"), (double)N(c, @"delayMaxS")) : none),
            Row(@"delayUnknown", TIOText(@"notifCounts.delay.unknown"), Count(N(c, @"delayUnknown") + N(c, @"delayNegative")))]),
        Group(@"cut", TIOText(@"notifCounts.group.cut"), @[
            Row(@"titleNearCap", TIOText(@"notifCounts.cut.title"), Count(N(c, @"titleNearCap"))),
            Row(@"subtitleNearCap", TIOText(@"notifCounts.cut.subtitle"), Count(N(c, @"subtitleNearCap"))),
            Row(@"bodyNearCap", TIOText(@"notifCounts.cut.body"), Count(N(c, @"bodyNearCap")))]),
        Group(@"text", TIOText(@"notifCounts.group.text"), @[
            Row(@"anyEmoji", TIOText(@"notifCounts.text.emoji"), Count(N(c, @"anyEmoji"))),
            Row(@"anyScript", TIOText(@"notifCounts.text.scripts"), Count(N(c, @"anyScript"))),
            Row(@"replacement", TIOText(@"notifCounts.text.damaged"), Count(N(c, @"replacement")))]),
        Group(@"odd", TIOText(@"notifCounts.group.odd"), @[
            Row(@"repeatSameLink", TIOText(@"notifCounts.odd.repeat"), Count(N(c, @"repeatSameLink"))),
            Row(@"repeatNewLink", TIOText(@"notifCounts.odd.repeatReconnect"), Count(N(c, @"repeatNewLink"))),
            Row(@"preExisting", TIOText(@"notifCounts.odd.old"), Count(N(c, @"preExisting"))),
            Row(@"noName", TIOText(@"notifCounts.odd.noName"), Count(N(c, @"emptyAppName") + N(c, @"nameIsAppId"))),
            Row(@"malformed", TIOText(@"notifCounts.odd.unreadable"), Count(N(c, @"malformed")))]),
    ];
}

static NSString *LatestLine(NSDictionary<NSString *, id> *r) {
    NSNumber *delay = r[@"delay"]; NSString *app = r[@"app"]; NSArray<NSString *> *marks = r[@"marks"];
    NSMutableArray<NSString *> *parts = [NSMutableArray new];
    [parts addObject:delay ? Seconds(TIOText(@"notifCounts.seconds"), delay.doubleValue) : TIOText(@"notifCounts.delay.unknown")];
    [parts addObject:app.length ? app : TIOText(@"notifCounts.latest.noApp")];
    [parts addObject:[NSString stringWithFormat:TIOText(@"notifCounts.latest.lengths"), [r[@"title"] unsignedLongValue], [r[@"subtitle"] unsignedLongValue], [r[@"body"] unsignedLongValue]]];
    if ([marks containsObject:@"near-cap"]) [parts addObject:TIOText(@"notifCounts.group.cut")];
    if ([marks containsObject:@"astral"] || [marks containsObject:@"emoji"]) [parts addObject:TIOText(@"notifCounts.text.emoji")];
    if ([marks containsObject:@"script"]) [parts addObject:TIOText(@"notifCounts.text.scripts")];
    if ([marks containsObject:@"bad-utf8"]) [parts addObject:TIOText(@"notifCounts.text.damaged")];
    if ([marks containsObject:@"pre-existing"]) [parts addObject:TIOText(@"notifCounts.odd.old")];
    if ([marks containsObject:@"repeat"]) [parts addObject:TIOText(@"notifCounts.odd.repeat")];
    if ([marks containsObject:@"repeat-after-reconnect"]) [parts addObject:TIOText(@"notifCounts.odd.repeatReconnect")];
    return [parts componentsJoinedByString:@" · "];
}

NSArray<NSString *> *TIONotifReportLatest(NSArray<NSDictionary<NSString *, id> *> *recent) {
    NSMutableArray<NSString *> *lines = [NSMutableArray new];
    for (NSDictionary<NSString *, id> *r in recent) { if (lines.count == 8) break; [lines addObject:LatestLine(r)]; }
    return lines;
}

NSString *TIONotifReportText(NSDictionary<NSString *, NSNumber *> *c, NSDate *since, NSDate *now) {
    NSISO8601DateFormatter *iso = [NSISO8601DateFormatter new];   // UTC
    NSMutableString *text = [NSMutableString stringWithFormat:@"notification counts %@ to %@\n", since ? [iso stringFromDate:since] : @"?", [iso stringFromDate:now]];
    for (NSString *name in [c.allKeys sortedArrayUsingSelector:@selector(compare:)])
        if (c[name].longLongValue) [text appendFormat:@"%@ %lld\n", name, c[name].longLongValue];
    return text;
}
