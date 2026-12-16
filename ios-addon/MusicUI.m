#import "MusicPlayer.h"
#import "MediaSwitch.h"
#include "media_codec.h"
#import "ResearchUI.h"
#import "TIOLanguage.h"
#import "TIODesign.h"
#import "TIOKit.h"
#import "MusicControlsRow.h"
#import "MusicLead.h"

#if TIO_UI_PREVIEW
@interface TMPlayer (Preview)
- (void)previewGlassesControls;
@end
#endif

@interface TMMusicPanel : UITableViewController
@property(nonatomic,strong) NSTimer *refreshTimer;
@property(nonatomic,strong) TMMusicControlsRow *controlsRow;   /* built once, updated in place (MusicControlsRow.h) */
@property(nonatomic,strong) NSMutableDictionary<NSNumber *,NSString *> *rowContent;   /* what each Now playing row shows, by kind */
@property(nonatomic,strong) id mediaObserver;
@property(nonatomic,strong) id controlObserver;
@property(nonatomic,strong) UITableViewCell *leadCell;   /* Lyrics lead: one kept cell, configured again in place (leadRow) */
@property(nonatomic,weak) UIStepper *leadStepper;
@property(nonatomic) BOOL previousGlassesSource;
@property(nonatomic) BOOL previousGlassesControls;
@property(nonatomic) BOOL previousMediaSupported;
#if TIO_WIRE_LOG
@property(nonatomic,copy) NSArray<NSArray<NSString *> *> *feedRows;   /* built once per reload */
#endif
#if TIO_UI_PREVIEW
@property(nonatomic,copy) void (^previewAction)(TMMusicPanel *panel);   /* the fixture's step, once the page is on screen */
#endif
@end

@implementation TMMusicPanel

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = TIOText(@"music.title");
    TIODesignStyleTable(self);
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 56;
    __weak typeof(self) weakSelf = self;
    /* Music from any app: the switch's reply, the glasses' song and its loss all reload the page. */
    self.mediaObserver = [NSNotificationCenter.defaultCenter addObserverForName:TIOMediaDidChangeNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            [weakSelf syncStructureAndReload];
        }];
    /* TMG25 controls: a press, and the glasses' answer to it, update the row and the status line at once, not on the 0.5 s
       refresh; VoiceOver hears a phone button's Next or Previous and any answer that did not act. */
    self.controlObserver = [NSNotificationCenter.defaultCenter addObserverForName:TMPlayerControlDidChangeNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            [weakSelf refreshNowPlayingRows];
            NSString *announce = note.userInfo[@"announce"];
            if (announce.length) UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, announce);
        }];
}

- (void)dealloc {
    [self.refreshTimer invalidate];
    if (self.mediaObserver) [NSNotificationCenter.defaultCenter removeObserver:self.mediaObserver];
    if (self.controlObserver) [NSNotificationCenter.defaultCenter removeObserver:self.controlObserver];
}

- (void)syncStructureAndReload {
    self.previousGlassesSource = TMPlayer.shared.glassesSource;
    self.previousGlassesControls = self.glassesControls;
    self.previousMediaSupported = TIOMediaSupported();
#if TIO_WIRE_LOG
    self.feedRows = TIOMediaWireLogRows();
#endif
    [self.rowContent removeAllObjects];
    [self.tableView reloadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    TMPlayer.shared.panelVisible = YES;
    [self syncStructureAndReload];
    [TMPlayer.shared refreshNow];
    TIOMediaRefresh();
    TIOMediaPageVisible(YES);   /* re-asks the switch while the glasses answer "on, waiting" */
#if TIO_WIRE_LOG
    TIOMediaWireLogReadCounters(YES);
#endif
    [self.refreshTimer invalidate];
    self.refreshTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self
        selector:@selector(refreshNowPlayingRows) userInfo:nil repeats:YES];
}

#if TIO_UI_PREVIEW
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    void (^action)(TMMusicPanel *) = self.previewAction;
    self.previewAction = nil;
    if (action) action(self);
}
#endif

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    TMPlayer.shared.panelVisible = NO;
    TIOMediaPageVisible(NO);
    [self.refreshTimer invalidate];
    self.refreshTimer = nil;
}

- (void)refreshNowPlayingRows {
    if (TMPlayer.shared.glassesSource != self.previousGlassesSource || self.glassesControls != self.previousGlassesControls ||
        TIOMediaSupported() != self.previousMediaSupported) {
        [self syncStructureAndReload];
        return;
    }
#if TIO_WIRE_LOG
    TIOMediaWireLogReadCounters(NO);
    NSInteger feed = [self indexOfKind:TMMusicSectionFeedLog];
    self.feedRows = TIOMediaWireLogRows();
    if (feed != NSNotFound && self.tableView.numberOfSections > feed) [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:feed] withRowAnimation:UITableViewRowAnimationNone];
#endif
    NSInteger now = [self indexOfKind:TMMusicSectionNowPlaying];
    NSInteger rows = now == NSNotFound ? 0 : [self tableView:self.tableView numberOfRowsInSection:now];
    if (now == NSNotFound || self.tableView.numberOfSections <= now || [self.tableView numberOfRowsInSection:now] != rows) return;
    /* Same structure: the controls row is updated in place (its buttons stay, so a touch or VoiceOver's focus on one survives the
       tick), and the song and status rows are reloaded only when what they show changed. */
    [self updateControlsRow];
    NSMutableArray<NSIndexPath *> *paths = [NSMutableArray array];
    for (NSInteger row = 0; row < rows; row++) {
        NSInteger kind = [self nowPlayingKindOfRow:row];
        if (kind == 1) continue;
        NSString *content = [self nowPlayingContent:kind];
        if (![content isEqual:self.rowContent[@(kind)]]) [paths addObject:[NSIndexPath indexPathForRow:row inSection:now]];
    }
    if (paths.count) [self.tableView reloadRowsAtIndexPaths:paths withRowAnimation:UITableViewRowAnimationNone];
}

/* The Now playing section's rows by kind: 0 the song, 1 the controls (a glasses song with op 3 only), 2 the status. */
- (NSInteger)nowPlayingKindOfRow:(NSInteger)r {
    if (!self.glassesSong || (r == 1 && !self.glassesControls)) return 2;   /* a glasses song without op 3 has no controls row; without a song, the status alone */
    return r;
}

- (NSString *)songDetailText {
    TMPlayer *player = TMPlayer.shared;
    NSDictionary *song = player.song;
    NSString *artist = [song[@"artist"] isKindOfClass:NSString.class] ? song[@"artist"] : @"";
    // No-break spaces: a wrapped line keeps the position and the length together.
    NSString *detail = [NSString stringWithFormat:@"%@ · %@\u00a0/\u00a0%@", artist, [self clockString:player.position], [self clockString:player.duration]];
    if (song && self.glassesSong) detail = [NSString stringWithFormat:@"%@ · %@", TIOText(@"music.source.otherApp"), detail];
    return detail;
}

- (NSString *)songTitleText {
    NSDictionary *song = TMPlayer.shared.song;
    return [song[@"name"] isKindOfClass:NSString.class] ? song[@"name"] : TIOText(@"music.nothing");
}

- (NSString *)statusText {
    TMPlayer *player = TMPlayer.shared;
    NSString *text = [NSString stringWithFormat:@"%@ · %@", player.status ?: TIOText(@"music.nothing"), player.bridgeStatus ?: @""];
    /* Every build: the any-app diagnosis under the status (C38 removed the wire-log footer that showed it before). */
    NSString *diagnosis = TIOMediaSupported() ? [self liveDiagnosis:TIOMediaSwitchStatus()] : self.glassesSong ? nil : [self unsupportedDiagnosis];
    return diagnosis ? [text stringByAppendingFormat:@"\n%@", diagnosis] : text;
}

/* Glasses that cannot feed the page say why on the status line: not connected, a firmware without music from other apps (stock,
   TMG23 or older), or no status read yet. */
- (NSString *)unsupportedDiagnosis {
    NSString *reason = TIOMediaUnsupportedReason();
    if ([reason isEqual:@"notConnected"]) return TIOText(@"kit.unavailable.notConnected");
    if ([reason isEqual:@"firmware"]) return TIOText(@"music.anyApp.refused");
    if ([reason isEqual:@"checking"]) return TIOText(@"music.anyApp.checking");
    return nil;
}

/* What a row of the given kind shows, as one string: a reload happens only when it changes. */
- (NSString *)nowPlayingContent:(NSInteger)kind {
    if (kind == 0) return [NSString stringWithFormat:@"%@\n%@\n%p", [self songTitleText], [self songDetailText], (void *)TMPlayer.shared.cover];
    if (kind == 2) return [self statusText];
    return @"";
}

- (TMMusicControlsRow *)ensureControlsRow {
    if (!self.controlsRow) {
        self.controlsRow = [[TMMusicControlsRow alloc] initWithLabels:@[TIOText(@"music.prev"), TIOText(@"music.playPause"), TIOText(@"music.next")]];
        self.controlsRow.tintColor = TIODesignColor(TIODesignColorAccent);
        self.controlsRow.pressed = ^(NSInteger which) { [TMPlayer.shared pressControl:which]; };
    }
    return self.controlsRow;
}

/* A glasses song's row (TMG25): its Play or Pause shows at once and is rolled back if the glasses do not take it (shownPlaying); a
   button is disabled while a command is out or the playing app's list lacks its command. */
- (void)updateControlsRow {
    TMPlayer *player = TMPlayer.shared;
    [self.controlsRow showPlaying:player.shownPlaying playingValue:TIOText(@"music.status.playing") pausedValue:TIOText(@"music.status.paused")
                          enabled:^BOOL(NSInteger which) { return [player controlEnabled:which]; }];
}

/* Board order: now playing (the song from the glasses, or the feed's status alone), Glasses (incl. lyrics), Album covers (one
 * switch, with its own footer naming the service). The glasses' feed is the only song source (C38, owner decision 5: no
 * Spotify section). Music from any app has no switch on the phone (C38, owner decision 4), and the phone never sends the
 * glasses a SET: the switch the glasses stored decides (TMG24 keeps an off stored by an earlier candidate, and the status line
 * then says so). */
typedef NS_ENUM(NSInteger, TMMusicSection) { TMMusicSectionNowPlaying, TMMusicSectionGlasses, TMMusicSectionCovers,
#if TIO_WIRE_LOG
    TMMusicSectionFeedLog,   /* wire-log builds only: the feed's counters */
#endif
};

/* The song comes from the glasses. Its controls row shows only while these glasses take remote commands (TMG25, TMQ1 op 3:
   the probe answered on this link); before that, and on TMG24, the iPhone's own controls play, pause and skip it. */
- (BOOL)glassesSong { return TMPlayer.shared.glassesSource; }
- (BOOL)glassesControls { return TMPlayer.shared.glassesControls; }

- (NSArray<NSNumber *> *)sections {
    NSMutableArray *list = [NSMutableArray array];
    [list addObject:@(TMMusicSectionNowPlaying)];   /* always: a glasses song, or the status line alone (with why, when there is a reason) */
    [list addObject:@(TMMusicSectionGlasses)];
    [list addObject:@(TMMusicSectionCovers)];
#if TIO_WIRE_LOG
    [list addObject:@(TMMusicSectionFeedLog)];
#endif
    return list;
}

- (TMMusicSection)kindOfSection:(NSInteger)section { return (TMMusicSection)[self.sections[section] integerValue]; }

- (NSInteger)indexOfKind:(TMMusicSection)kind { return [self.sections indexOfObject:@(kind)]; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.sections.count; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch ([self kindOfSection:section]) {
        case TMMusicSectionNowPlaying: return self.glassesSong ? (self.glassesControls ? 3 : 2) : 1;
        case TMMusicSectionGlasses: return 4;
        case TMMusicSectionCovers: return 1;
#if TIO_WIRE_LOG
        case TMMusicSectionFeedLog: return (NSInteger)self.feedRows.count;
#endif
    }
    return 0;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch ([self kindOfSection:section]) {
        case TMMusicSectionNowPlaying: return TIOText(@"music.nowPlaying");
        case TMMusicSectionGlasses: return TIOText(@"music.glasses");
        case TMMusicSectionCovers: return nil;
#if TIO_WIRE_LOG
        case TMMusicSectionFeedLog: return @"Music feed (wire log build)";
#endif
    }
    return nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    TMMusicSection kind = [self kindOfSection:section];
    if (kind == TMMusicSectionGlasses) return TIOText(@"music.lyrics.footer");
    if (kind == TMMusicSectionCovers) return TIOText(@"music.covers.footer");
    return nil;
}

- (UITableViewCell *)basicCell:(NSString *)reuse {
    UITableViewCell *cell = [self.tableView dequeueReusableCellWithIdentifier:reuse];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:reuse];
    cell.textLabel.textColor = TIODesignColor(TIODesignColorLabel);
    cell.detailTextLabel.textColor = TIODesignColor(TIODesignColorLabelSecondary);
    cell.backgroundColor = TIODesignColor(TIODesignColorBgRaised);
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    TIODesignStyleRow(cell);   /* text styles, wrapping and the standard row padding for every row, long diagnostics included */
    return cell;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSInteger s = indexPath.section, r = indexPath.row;
    TMMusicSection kind = [self kindOfSection:s];
    if (kind == TMMusicSectionNowPlaying) {
        TMPlayer *player = TMPlayer.shared;
        r = [self nowPlayingKindOfRow:r];
        if (!self.rowContent) self.rowContent = [NSMutableDictionary dictionary];
        if (r != 1) self.rowContent[@(r)] = [self nowPlayingContent:r];
        if (r == 0) {
            UITableViewCell *cell = [self basicCell:@"now-playing"];
            cell.textLabel.text = [self songTitleText];
            cell.detailTextLabel.text = [self songDetailText];
            UIImage *cover = player.cover;
            if (cover) {
                UIGraphicsBeginImageContextWithOptions(CGSizeMake(56, 56), NO, 0);
                [cover drawInRect:CGRectMake(0, 0, 56, 56)];
                UIImage *scaled = UIGraphicsGetImageFromCurrentImageContext();
                UIGraphicsEndImageContext();
                cell.imageView.image = scaled;
            } else {
                cell.imageView.image = [UIImage systemImageNamed:@"music.note"];
                cell.imageView.tintColor = TIODesignColor(TIODesignColorLabelSecondary);
            }
            cell.imageView.layer.cornerRadius = 8;
            cell.imageView.clipsToBounds = YES;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            return cell;
        }
        if (r == 1) {
            UITableViewCell *cell = [self basicCell:@"controls"];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.accessibilityIdentifier = @"music-controls";
            TMMusicControlsRow *stack = [self ensureControlsRow];
            [self updateControlsRow];
            if (stack.superview == cell.contentView) return cell;   /* the same row, already in this cell */
            [stack removeFromSuperview];
            cell.contentView.layoutMargins = UIEdgeInsetsMake(8, 20, 8, 20);
            stack.translatesAutoresizingMaskIntoConstraints = NO;
            [cell.contentView addSubview:stack];
            [NSLayoutConstraint activateConstraints:@[
                [stack.leadingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.leadingAnchor],
                [stack.trailingAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.trailingAnchor],
                [stack.topAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.topAnchor],
                [stack.bottomAnchor constraintEqualToAnchor:cell.contentView.layoutMarginsGuide.bottomAnchor],
                [stack.heightAnchor constraintGreaterThanOrEqualToConstant:44]
            ]];
            return cell;
        }
        UITableViewCell *cell = [self basicCell:@"status"];
        cell.textLabel.text = [self statusText];
        cell.textLabel.textColor = TIODesignColor(TIODesignColorLabelSecondary);
        cell.textLabel.numberOfLines = [cell.textLabel.text containsString:@"\n"] ? 0 : 2;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }

    if (kind == TMMusicSectionGlasses && r == 0) {
        UITableViewCell *cell = [self basicCell:@"glasses"];
        cell.textLabel.text = TIOText(@"music.showOnGlasses");
        UISwitch *toggle = [UISwitch new];
        toggle.on = TMPlayer.shared.glasses;
        toggle.accessibilityLabel = TIOText(@"music.showOnGlasses");
        [toggle addTarget:self action:@selector(glassesChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    if (kind == TMMusicSectionGlasses && r == 1) {
        /* One of three: a value row that opens its choice page. */
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"timeout-value"] ?:
            [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"timeout-value"];
        TIOKitValueRow(cell, TIOText(@"music.timeout"), self.timeoutNames[MAX(0, MIN(2, TMPlayer.shared.mode))]);
        cell.accessibilityIdentifier = @"music-timeout";
        return cell;
    }
#if TIO_WIRE_LOG
    if (kind == TMMusicSectionFeedLog) {
        UITableViewCell *cell = [self basicCell:@"turbo-wirelog-media-feed"];
        NSArray<NSArray<NSString *> *> *rows = self.feedRows;
        NSArray<NSString *> *pair = r < (NSInteger)rows.count ? rows[r] : @[@"", @""];
        cell.textLabel.text = pair[0];
        cell.detailTextLabel.text = pair[1];
        cell.detailTextLabel.numberOfLines = 0;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
#endif
    if (kind == TMMusicSectionCovers) {
        /* Album covers for songs from other apps (CoverLookup.h). */
        UITableViewCell *cell = [self basicCell:@"covers-toggle"];
        cell.textLabel.text = TIOText(@"music.covers.toggle");
        UISwitch *toggle = [UISwitch new];
        toggle.on = TMPlayer.shared.covers;
        toggle.accessibilityLabel = TIOText(@"music.covers.toggle");
        [toggle addTarget:self action:@selector(coversChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    if (kind == TMMusicSectionGlasses && r == 2) {
        UITableViewCell *cell = [self basicCell:@"lyrics-toggle"];
        cell.textLabel.text = TIOText(@"music.lyrics.toggle");
        UISwitch *toggle = [UISwitch new];
        toggle.on = [NSUserDefaults.standardUserDefaults boolForKey:@"TurboSpotifyLyricsV1"];
        toggle.accessibilityLabel = TIOText(@"music.lyrics.toggle");
        [toggle addTarget:self action:@selector(lyricsChanged:) forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }
    if (kind == TMMusicSectionGlasses && r == 3) return [self leadRow];
    return [self basicCell:@"empty"];
}

/* Lyrics lead (MusicLead.h): how much earlier the lens shows each line. The page reloads on every media notification, and a new
   stepper under the finger would drop the touch: the cell is kept and left alone while it is touched. The stepper reports a value
   once the taps have stopped, and a tap still waiting when the page goes away too (TIOKitStepperRow). */
- (UITableViewCell *)leadRow {
    if (!self.leadCell) {
        self.leadCell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        self.leadCell.accessibilityIdentifier = @"music-lyrics-lead";
    }
    if (!self.leadStepper.tracking) [self configureLeadRow];
    return self.leadCell;
}

- (void)configureLeadRow {
    NSString *title = TIOText(@"music.lyrics.lead");
    if (![NSUserDefaults.standardUserDefaults boolForKey:@"TurboSpotifyLyricsV1"]) {
        TIOKitUnavailableRow(self.leadCell, title, TIOText(@"music.lyrics.off"));
        return;
    }
    self.leadStepper = TIOKitStepperRow(self.leadCell, title, TMPlayer.shared.lyricsLead, 0, TM_LEAD_MAX_MS, TM_LEAD_STEP_MS, ^NSString *(double ms) {
        if (ms <= 0) return TIOText(@"kit.off");
        return [TIOText(@"music.lyrics.lead.value") stringByReplacingOccurrencesOfString:@"%@" withString:[NSString stringWithFormat:@"%g", ms / 1000]];
    }, ^(double ms) { TMPlayer.shared.lyricsLead = lround(ms); });
}

- (NSString *)clockString:(double)value {
    NSInteger seconds = (NSInteger)MAX(0, value);
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(seconds / 60), (long)(seconds % 60)];
}

- (void)glassesChanged:(UISwitch *)sender { TMPlayer.shared.glasses = sender.isOn; }

- (void)coversChanged:(UISwitch *)sender { TMPlayer.shared.covers = sender.isOn; }

/* The Now Playing status line's any-app diagnosis, in every build. Nothing before the glasses' first reply. */
- (NSString *)liveDiagnosis:(NSDictionary *)status {
    if ([status[@"known"] boolValue] && [status[@"live"] isEqual:@(TMR_LIVE_REFUSED)]) return TIOText(@"music.anyApp.refused");
    /* Off: glasses that stored an off record (an earlier candidate's switch, or both banks damaged). The phone has no switch
       and sends no SET, so this says why the lens shows only the idle card. */
    else if ([status[@"known"] boolValue] && ![status[@"on"] boolValue]) return TIOText(@"music.anyApp.off");
    else if ([status[@"known"] boolValue] && [status[@"on"] boolValue] && [status[@"live"] isEqual:@(TMR_LIVE_RESTART)]) return TIOText(@"music.anyApp.restart");
    /* Waiting: music from any app has not started on this start. Either the boot guard has not decided yet (about 30 s after
       a start), or it kept it off: the guard has the board off, or the feature could not start. The reply cannot tell these
       apart; while the page is open the switch is asked again every 5 s (TIOMediaPageVisible), so the line goes once it starts. */
    else if ([status[@"known"] boolValue] && [status[@"on"] boolValue] && [status[@"live"] isEqual:@(TMR_LIVE_WAITING)]) return TIOText(@"music.anyApp.waiting");
    /* Installed, not running on this link: no link adopted yet, a step still waiting for the iPhone (TMG24 (101): a late
       step is never stopped, only marked overdue), or a Service Changed pause, which the glasses resume from by themselves on the same link
       (only a failure stays stopped until the next connection). */
    else if ([status[@"known"] boolValue] && [status[@"on"] boolValue] && [status[@"live"] isEqual:@(TMR_LIVE_INSTALLED)]) return TIOText(@"music.anyApp.notRunning");
    return nil;
}

- (NSArray<NSString *> *)timeoutNames {
    return @[TIOText(@"music.timeout.always"), TIOText(@"music.timeout.30"), TIOText(@"music.timeout.60")];
}

- (UIViewController *)timeoutChoice {
    NSMutableArray<TIOKitChoice *> *choices = [NSMutableArray array];
    for (NSString *name in self.timeoutNames) [choices addObject:[TIOKitChoice choiceWithTitle:name detail:nil]];
    TIOKitChoiceModel *model = [[TIOKitChoiceModel alloc] initWithChoices:choices current:MAX(0, MIN(2, TMPlayer.shared.mode))];
    __weak typeof(self) weakSelf = self;
    return [[TIOKitChoiceController alloc] initWithTitle:TIOText(@"music.timeout") model:model footer:nil chose:^(NSInteger index) {
        TMPlayer.shared.mode = index;
        [weakSelf.tableView reloadData];
    }];
}

- (void)lyricsChanged:(UISwitch *)sender {
    [NSUserDefaults.standardUserDefaults setBool:sender.isOn forKey:@"TurboSpotifyLyricsV1"];
    [TMPlayer.shared refreshNow];
    if (!self.leadCell) return;
    [self configureLeadRow];   /* greyed while lyrics are off */
    [self refreshNowPlayingRows];   /* a song can have come or gone since the last tick: the table counts its rows again first, or UIKit throws below */
    if (self.tableView.window) [UIView performWithoutAnimation:^{ [self.tableView performBatchUpdates:nil completion:nil]; }];   /* its height can differ at large text sizes */
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSInteger s = indexPath.section, r = indexPath.row;
    TMMusicSection kind = [self kindOfSection:s];
    if (kind == TMMusicSectionGlasses && r == 1) [self.navigationController pushViewController:[self timeoutChoice] animated:YES];
}

@end

UIViewController *TMMusicController(void) {
    return [[TMMusicPanel alloc] initWithStyle:UITableViewStyleInsetGrouped];
}

#if TIO_UI_PREVIEW
/* The Music page with one step taken. timeout: Screen timeout's choice page open. controls: a song from another app with the
 * TMG25 controls row, just after the iPhone accepted Play (MusicPlayer.m previewGlassesControls). */
UIViewController *TMMusicPreviewController(NSString *fixture) {
    TMMusicPanel *panel = [[TMMusicPanel alloc] initWithStyle:UITableViewStyleInsetGrouped];
    if ([fixture isEqual:@"controls"]) [TMPlayer.shared previewGlassesControls];
    else if ([fixture isEqual:@"timeout"]) panel.previewAction = ^(TMMusicPanel *page) {
        [page.navigationController pushViewController:[page timeoutChoice] animated:NO];
    };
    else return nil;
    return panel;
}
#endif
