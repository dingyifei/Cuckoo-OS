#import "NotifReportUI.h"
#import "NotifReport.h"
#import "NotifLedgerHook.h"
#import "TIOConfirm.h"
#import "TIODesign.h"
#import "TIOKit.h"
#import "TIOLanguage.h"

@interface TIONotifReportPage : UITableViewController
@end
@implementation TIONotifReportPage {
    NSDictionary<NSString *, NSNumber *> *_counters;
    NSArray<NSDictionary *> *_groups;   // TIONotifReportGroups; empty before the first copy
    NSArray<NSString *> *_latest;       // newest first
    NSTimer *_timer;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = TIOText(@"hub.row.notifCounts");
    TIOAttachInfo(self, TIOText(@"hub.row.notifCounts"), TIOText(@"notifCounts.info"));
    TIODesignStyleTable(self);
}
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refresh];
    __weak typeof(self) weak = self;
    [_timer invalidate];
    _timer = [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(__unused NSTimer *t) { [weak refresh]; }];
}
- (void)viewWillDisappear:(BOOL)animated { [super viewWillDisappear:animated]; [_timer invalidate]; _timer = nil; }
- (void)dealloc { [_timer invalidate]; }
// The table is drawn again only when a count changed, so a look of a second does not move what is being read.
- (void)refresh {
    NSDictionary *now = [TIONotifLedgerShared() counters];
    if ([now isEqual:_counters]) return;
    _counters = now;
    BOOL data = TIONotifReportHasData(now);
    _groups = data ? TIONotifReportGroups(now, TIONotifLedgerCountingSince()) : @[];
    _latest = data ? TIONotifReportLatest([TIONotifLedgerShared() recent]) : @[];
    if (data) self.tableView.backgroundView = nil;
    else if (!self.tableView.backgroundView) {
        UIView *empty = TIODesignEmptyState(@"bell", TIOText(@"notifCounts.none"), TIOText(@"notifCounts.none.detail"), nil, nil), *holder = [UIView new];
        empty.translatesAutoresizingMaskIntoConstraints = NO; [holder addSubview:empty];
        [NSLayoutConstraint activateConstraints:@[[empty.centerYAnchor constraintEqualToAnchor:holder.centerYAnchor],
            [empty.leadingAnchor constraintEqualToAnchor:holder.leadingAnchor], [empty.trailingAnchor constraintEqualToAnchor:holder.trailingAnchor]]];
        self.tableView.backgroundView = holder;
    }
    [self.tableView reloadData];
}
// The report's groups, then the latest arrivals, then Copy counts.
- (NSInteger)latestSection { return (NSInteger)_groups.count; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return _groups.count ? (NSInteger)_groups.count + 2 : 0; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s {
    if (s < self.latestSection) return (NSInteger)[_groups[(NSUInteger)s][@"rows"] count];
    return s == self.latestSection ? (NSInteger)_latest.count : 1;
}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s {
    if (s < self.latestSection) return _groups[(NSUInteger)s][@"title"];
    return s == self.latestSection && _latest.count ? TIOText(@"notifCounts.group.latest") : nil;
}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s { return s > self.latestSection ? TIOText(@"notifCounts.copy.footer") : nil; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    if (ip.section < self.latestSection) {
        NSDictionary *row = _groups[(NSUInteger)ip.section][@"rows"][(NSUInteger)ip.row];
        TIOKitValueRow(cell, row[@"title"], row[@"value"]);
        cell.accessoryType = UITableViewCellAccessoryNone; cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.accessibilityIdentifier = [@"notif-counts-" stringByAppendingString:row[@"key"]];
    } else if (ip.section == self.latestSection) {   // time, the app's identifier, lengths and what stood out, never text
        cell.textLabel.text = _latest[(NSUInteger)ip.row];
        TIODesignStyleRow(cell);
        cell.textLabel.font = TIODesignFont(TIODesignTextStyleCaption); cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.accessibilityIdentifier = [NSString stringWithFormat:@"notif-counts-latest-%ld", (long)ip.row];
    } else {
        TIOKitActionRow(cell, TIOText(@"notifCounts.copy")); cell.accessibilityIdentifier = @"notif-counts-copy";
    }
    return cell;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [t deselectRowAtIndexPath:ip animated:YES];
    if (!_groups.count || ip.section <= self.latestSection) return;
    UIPasteboard.generalPasteboard.string = TIONotifReportText([TIONotifLedgerShared() counters], TIONotifLedgerCountingSince(), NSDate.date);
    TIONotice(self, TIOText(@"notifCounts.copy"), TIOText(@"fwexport.copied"));
}
@end

UIViewController *TIONotifReportController(void) { return [[TIONotifReportPage alloc] initWithStyle:UITableViewStyleInsetGrouped]; }

#if TIO_UI_PREVIEW
void TIONotifReportPreviewFill(void) {
    NSDateFormatter *f = [NSDateFormatter new]; f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]; f.dateFormat = @"yyyyMMdd'T'HHmmss";
    NSString *longBody = [@"" stringByPaddingToLength:414 withString:@"example " startingAtIndex:0];
    NSArray *items = @[@[@"com.example.chat", @"Chat", @"Example", @"See you at six", @1], @[@"com.example.chat", @"Chat", @"Example", @"On my way \U0001F600", @1],
        @[@"com.example.mail", @"com.example.mail", @"Example", longBody, @7], @[@"com.example.news", @"News", @"Example", @"こんにちは", @40]];
    NSDate *now = NSDate.date; int uid = 100;
    for (NSArray *i in items)
        [TIONotifLedgerShared() noteMirror:@{@"notificationUID": [@(uid++) stringValue], @"appId": i[0], @"appName": i[1], @"title": i[2], @"subtitle": @"", @"content": i[3],
            @"timestamp": [f stringFromDate:[now dateByAddingTimeInterval:-[i[4] doubleValue]]], @"eventFlags": @0, @"categoryID": @4} at:now];
}
#endif
