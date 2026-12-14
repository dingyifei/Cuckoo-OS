#import "MusicPlayer.h"
#import "MediaSwitch.h"
#include "media_codec.h"
#import "TIOConfirm.h"
#import "ResearchUI.h"
#import "SpotifyAuth.h"
#import "SpotifySignIn.h"
#import "TIOLanguage.h"
#import "TIODesign.h"
#import "TIOKit.h"

@interface TMMusicPanel : UITableViewController
@property(nonatomic,strong) NSTimer *refreshTimer;
@property(nonatomic,strong) id authObserver;
@property(nonatomic,strong) id mediaObserver;
@property(nonatomic,copy) NSString *footerError;
@property(nonatomic) BOOL previousSignedIn;
@property(nonatomic) BOOL previousConfigured;
@property(nonatomic) BOOL previousGlassesSource;
@property(nonatomic) BOOL previousMediaSupported;
@property(nonatomic) BOOL previousNeedsFeedStatus;
#if TIO_WIRE_LOG
@property(nonatomic,copy) NSArray<NSArray<NSString *> *> *feedRows;   /* built once per reload */
#endif
#if TIO_UI_PREVIEW
@property(nonatomic) BOOL previewSignedIn;   /* the Client ID form as a signed-in user sees it; the page itself stays signed out */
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
    self.authObserver = [NSNotificationCenter.defaultCenter addObserverForName:TMSpotifyAuthChanged
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            TMMusicPanel *panel = weakSelf;
            if (!panel) return;
            panel.footerError = nil;
            [panel syncStructureAndReload];
        }];
    /* Music from any app: the switch's reply, the glasses' song and its loss all reload the page. */
    self.mediaObserver = [NSNotificationCenter.defaultCenter addObserverForName:TIOMediaDidChangeNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
            [weakSelf syncStructureAndReload];
        }];
}

- (void)dealloc {
    [self.refreshTimer invalidate];
    if (self.authObserver) [NSNotificationCenter.defaultCenter removeObserver:self.authObserver];
    if (self.mediaObserver) [NSNotificationCenter.defaultCenter removeObserver:self.mediaObserver];
}

- (BOOL)isConfigured {
    return TMSpotifyValidClientID(TMSpotifyAuth.shared.clientID);
}

- (void)syncStructureAndReload {
    self.previousSignedIn = TMSpotifyAuth.shared.signedIn;
    self.previousConfigured = self.isConfigured;
    self.previousGlassesSource = TMPlayer.shared.glassesSource;
    self.previousMediaSupported = TIOMediaSupported();
    self.previousNeedsFeedStatus = [self needsFeedStatus];
#if TIO_WIRE_LOG
    self.feedRows = TIOMediaWireLogRows();
#endif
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
    BOOL signedIn = TMSpotifyAuth.shared.signedIn;
    BOOL configured = self.isConfigured;
    if (signedIn != self.previousSignedIn || configured != self.previousConfigured ||
        TMPlayer.shared.glassesSource != self.previousGlassesSource || TIOMediaSupported() != self.previousMediaSupported ||
        [self needsFeedStatus] != self.previousNeedsFeedStatus) {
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
    NSMutableArray<NSIndexPath *> *paths = [NSMutableArray array];
    for (NSInteger row = 0; row < rows; row++) [paths addObject:[NSIndexPath indexPathForRow:row inSection:now]];
    [self.tableView reloadRowsAtIndexPaths:paths withRowAnimation:UITableViewRowAnimationNone];
}

/* Board order: now playing (signed in, or the song from the glasses), Glasses (incl. lyrics), Music from any app (glasses
 * that report TD_CAP_PHONE_MEDIA), Spotify (one Client ID row). The redirect URI and the callback log are Developer ›
 * Spotify sign-in (TMMusicSignInController). */
typedef NS_ENUM(NSInteger, TMMusicSection) { TMMusicSectionNowPlaying, TMMusicSectionGlasses, TMMusicSectionAnyApp, TMMusicSectionSpotify,
#if TIO_WIRE_LOG
    TMMusicSectionFeedLog,   /* wire-log builds only: the feed's counters, shown also while the any-app section is not */
#endif
};

/* The song comes from the glasses: no phone controls row (stock's own controls play, pause and skip). */
- (BOOL)glassesSong { return TMPlayer.shared.glassesSource; }

- (BOOL)needsFeedStatus {
    if (!TIOMediaSupported()) return NO;
    NSDictionary *status = TIOMediaSwitchStatus();
#if !TIO_WIRE_LOG
    if ([self liveDiagnosis:status]) return YES;
#endif
    return TIOMediaSwitchOn() && [status[@"notUpdating"] boolValue];
}

- (NSArray<NSNumber *> *)sections {
    NSMutableArray *list = [NSMutableArray array];
    if (TMSpotifyAuth.shared.signedIn || self.glassesSong || [self needsFeedStatus]) [list addObject:@(TMMusicSectionNowPlaying)];
    [list addObject:@(TMMusicSectionGlasses)];
#if TIO_WIRE_LOG
    if (TIOMediaSupported()) [list addObject:@(TMMusicSectionAnyApp)];
    [list addObject:@(TMMusicSectionFeedLog)];
#endif
    [list addObject:@(TMMusicSectionSpotify)];
    return list;
}

- (TMMusicSection)kindOfSection:(NSInteger)section { return (TMMusicSection)[self.sections[section] integerValue]; }

- (NSInteger)indexOfKind:(TMMusicSection)kind { return [self.sections indexOfObject:@(kind)]; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.sections.count; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch ([self kindOfSection:section]) {
        case TMMusicSectionNowPlaying: return self.glassesSong ? 2 : (TMSpotifyAuth.shared.signedIn ? 3 : 1);
        case TMMusicSectionGlasses: return 3;
        case TMMusicSectionAnyApp: return 1;
#if TIO_WIRE_LOG
        case TMMusicSectionFeedLog: return (NSInteger)self.feedRows.count;
#endif
        case TMMusicSectionSpotify:
            if (!self.isConfigured) return 1;
            return TMSpotifyAuth.shared.signedIn ? 3 : 2;
    }
    return 0;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch ([self kindOfSection:section]) {
        case TMMusicSectionNowPlaying: return TIOText(@"music.nowPlaying");
        case TMMusicSectionGlasses: return TIOText(@"music.glasses");
        case TMMusicSectionAnyApp: return nil;
#if TIO_WIRE_LOG
        case TMMusicSectionFeedLog: return @"Music feed (wire log build)";
#endif
        case TMMusicSectionSpotify: return TIOText(@"music.spotify");
    }
    return nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    TMMusicSection kind = [self kindOfSection:section];
    if (kind == TMMusicSectionSpotify) {
        if (self.footerError.length) return self.footerError;
        NSString *redirect = TMSpotifyAuth.shared.redirect ?: TMSpotifyDefaultRedirect;
        NSString *help = TIOText(@"music.clientID.help");
        return [NSString stringWithFormat:help, redirect];
    }
    if (kind == TMMusicSectionGlasses) return TIOText(@"music.lyrics.footer");
    if (kind == TMMusicSectionAnyApp) return [self anyAppFooter];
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
    BOOL signedIn = TMSpotifyAuth.shared.signedIn;
    TMMusicSection kind = [self kindOfSection:s];
    if (kind == TMMusicSectionSpotify) {
        if (r == 0) {
            /* The single Client ID row (masked once set). */
            UITableViewCell *cell = [self basicCell:@"client-id"];
            cell.textLabel.text = TIOText(@"music.clientID");
            NSString *value = TMSpotifyAuth.shared.clientID ?: @"";
            cell.detailTextLabel.text = self.isConfigured && value.length >= 8 ?
                [NSString stringWithFormat:@"%@…%@", [value substringToIndex:4], [value substringFromIndex:value.length - 4]] :
                TIOText(@"music.clientID.notSet");
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.accessibilityLabel = [NSString stringWithFormat:@"%@, %@", cell.textLabel.text, cell.detailTextLabel.text];
            cell.accessibilityTraits |= UIAccessibilityTraitButton;
            return cell;
        }
        if (!signedIn) {
            UITableViewCell *cell = [self basicCell:@"connect"];
            cell.textLabel.text = TIOText(@"music.connect");
            cell.textLabel.textColor = TIODesignColor(TIODesignColorAccent);
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.accessibilityTraits |= UIAccessibilityTraitButton;
            return cell;
        }
        UITableViewCell *cell = [self basicCell:@"account"];
        if (r == 1) {
            cell.textLabel.text = TIOText(@"music.connected");
            cell.accessoryType = UITableViewCellAccessoryCheckmark;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        } else {
            cell.textLabel.text = TIOText(@"music.signOut");
            cell.textLabel.textColor = TIODesignColor(TIODesignColorStatusDanger);
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.accessibilityTraits |= UIAccessibilityTraitButton;
        }
        return cell;
    }
    if (kind == TMMusicSectionNowPlaying) {
        TMPlayer *player = TMPlayer.shared;
        if (self.glassesSong ? r == 1 : !signedIn) r = 2;   /* a glasses song has no controls row, signed in or not; signed out without one, the status alone */
        if (r == 0) {
            UITableViewCell *cell = [self basicCell:@"now-playing"];
            NSDictionary *song = player.song;
            cell.textLabel.text = [song[@"name"] isKindOfClass:NSString.class] ? song[@"name"] : TIOText(@"music.nothing");
            NSString *artist = [song[@"artist"] isKindOfClass:NSString.class] ? song[@"artist"] : @"";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@ / %@", artist,
                [self clockString:player.position], [self clockString:player.duration]];
            if (song && !player.benchActive) {
                NSString *source = self.glassesSong ? TIOText(@"music.source.otherApp") : TIOText(@"music.spotify");
                cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@", source, cell.detailTextLabel.text];
            }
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
            UIView *oldStack = [cell.contentView viewWithTag:7404];
            [oldStack removeFromSuperview];
            UIStackView *stack = [[UIStackView alloc] init];
            stack.tag = 7404;
            stack.axis = UILayoutConstraintAxisHorizontal;
            stack.distribution = UIStackViewDistributionFillEqually;
            stack.alignment = UIStackViewAlignmentCenter;
            stack.spacing = 12;
            NSArray *symbols = @[@"backward.end.fill", player.playing ? @"pause.fill" : @"play.fill", @"forward.end.fill"];
            NSArray *labels = @[TIOText(@"music.prev"), TIOText(@"music.playPause"), TIOText(@"music.next")];
            for (NSUInteger i = 0; i < symbols.count; i++) {
                UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
                [button setImage:[UIImage systemImageNamed:symbols[i]] forState:UIControlStateNormal];
                button.accessibilityLabel = labels[i];
                button.tag = i;
                button.tintColor = TIODesignColor(TIODesignColorAccent);
                [button addTarget:self action:@selector(controlTapped:) forControlEvents:UIControlEventTouchUpInside];
                [stack addArrangedSubview:button];
            }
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
        cell.textLabel.text = [NSString stringWithFormat:@"%@ · %@", player.status ?: TIOText(@"music.status.network"), player.bridgeStatus ?: @""];
        cell.textLabel.textColor = TIODesignColor(TIODesignColorLabelSecondary);
#if !TIO_WIRE_LOG
        NSString *diagnosis = !signedIn && TIOMediaSupported() ? [self liveDiagnosis:TIOMediaSwitchStatus()] : nil;
        if (diagnosis) cell.textLabel.text = [cell.textLabel.text stringByAppendingFormat:@"\n%@", diagnosis];
        cell.textLabel.numberOfLines = diagnosis ? 0 : 2;
#else
        cell.textLabel.numberOfLines = 2;
#endif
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
    if (kind == TMMusicSectionAnyApp) {
        UITableViewCell *cell = [self basicCell:@"any-app-toggle"];
        cell.textLabel.text = TIOText(@"music.anyApp");
        NSDictionary *status = TIOMediaSwitchStatus();
        UISwitch *toggle = [UISwitch new];
        toggle.on = [status[@"wanted"] boolValue];
        toggle.enabled = ![status[@"live"] isEqual:@(TMR_LIVE_REFUSED)];
        toggle.accessibilityLabel = TIOText(@"music.anyApp");
        [toggle addTarget:self action:@selector(anyAppChanged:) forControlEvents:UIControlEventValueChanged];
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
    return [self basicCell:@"empty"];
}

- (NSString *)clockString:(double)value {
    NSInteger seconds = (NSInteger)MAX(0, value);
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(seconds / 60), (long)(seconds % 60)];
}

- (void)controlTapped:(UIButton *)sender {
    if (sender.tag == 0) [TMPlayer.shared step:-1];
    else if (sender.tag == 1) [TMPlayer.shared play:!TMPlayer.shared.playing];
    else [TMPlayer.shared step:1];
}

- (void)glassesChanged:(UISwitch *)sender { TMPlayer.shared.glasses = sender.isOn; }

- (void)anyAppChanged:(UISwitch *)sender { TIOMediaSwitchSet(sender.isOn); }

/* Shared by the wire-log footer and the release Now Playing status. */
- (NSString *)liveDiagnosis:(NSDictionary *)status {
    if ([status[@"known"] boolValue] && [status[@"live"] isEqual:@(TMR_LIVE_REFUSED)]) return TIOText(@"music.anyApp.refused");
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

- (NSString *)anyAppFooter {
    NSDictionary *status = TIOMediaSwitchStatus();
    NSMutableArray<NSString *> *lines = [NSMutableArray arrayWithObject:TIOText(@"music.anyApp.footer")];
    NSString *diagnosis = [self liveDiagnosis:status];
    if (diagnosis) [lines addObject:diagnosis];
    NSString *state = status[@"state"];
    /* A query (the page opening) changes nothing: its failure gets the neutral line, a SET's the "did not confirm" one. */
    if ([@[@"blocked", @"storage", @"invalid", @"unavailable", @"failed", @"timeout"] containsObject:state])
        [lines addObject:TIOText([status[@"op"] isEqual:@(TMQ_QUERY)] ? @"music.anyApp.queryFailed" : @"music.anyApp.failed")];
    return [lines componentsJoinedByString:@"\n\n"];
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

- (BOOL)isSignedIn {
#if TIO_UI_PREVIEW
    if (self.previewSignedIn) return YES;
#endif
    return TMSpotifyAuth.shared.signedIn;
}
- (void)lyricsChanged:(UISwitch *)sender {
    [NSUserDefaults.standardUserDefaults setBool:sender.isOn forKey:@"TurboSpotifyLyricsV1"];
    [TMPlayer.shared refreshNow];
}

/* The Client ID is a form page. A new ID while signed in signs you out (the stored sign-in belongs to the old one), so the
 * group says so and Save asks first; cancelling keeps what was typed and changes nothing. */
- (TIOKitFormController *)clientIDForm {
    NSString *invalid = TIOText(@"music.clientID.invalid");
    TIOKitFormField *field = [TIOKitFormField fieldWithKey:@"clientID" label:TIOText(@"music.clientID") text:TMSpotifyAuth.shared.clientID ?: @""];
    field.literal = YES;
    field.check = ^NSString *(NSString *text) {
        return TMSpotifyValidClientID([text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) ? nil : invalid;
    };
    TIOKitFormSection *section = [TIOKitFormSection sectionWithHeader:nil footer:self.isSignedIn ? TIOText(@"music.clientID.signsOut") : nil
        items:@[[TIOKitFormItem itemWithField:field]]];
    __weak typeof(self) weakSelf = self;
    TIOKitFormController *form = [[TIOKitFormController alloc] initWithTitle:TIOText(@"music.clientID") sections:@[section]
        save:^(NSDictionary<NSString *,NSString *> *values, void (^done)(NSDictionary<NSString *,NSString *> *errors)) {
        if (![TMSpotifyAuth.shared setClientIDString:values[@"clientID"] ?: @""]) { done(@{@"clientID": invalid}); return; }
        done(nil);
        TMMusicPanel *panel = weakSelf;
        if (!panel) return;
        panel.footerError = nil;
        [panel syncStructureAndReload];
        [panel.navigationController popToViewController:panel animated:YES];
    }];
    __weak TIOKitFormController *weakForm = form;
    form.confirmSave = ^(NSDictionary<NSString *,NSString *> *values, void (^proceed)(void)) {
        NSString *typed = [values[@"clientID"] ?: @"" stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (!weakSelf.isSignedIn || [typed isEqual:TMSpotifyAuth.shared.clientID]) { proceed(); return; }
        TIOConfirm(weakForm, TIOText(@"music.clientID.change.title"), TIOText(@"music.clientID.change.message"),
                   TIOText(@"music.clientID.change.action"), YES, proceed);
    };
    return form;
}

- (void)showClientIDEditor {
    [self.navigationController pushViewController:[self clientIDForm] animated:YES];
}

- (void)confirmSignOut {
    TIOConfirm(self,TIOText(@"common.ui.music.signOut.title"),nil,TIOText(@"common.ui.music.signOut.action"),YES,^{
        [TMSpotifyAuth.shared signOut];
    });
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSInteger s = indexPath.section, r = indexPath.row;
    TMMusicSection kind = [self kindOfSection:s];
    if (kind == TMMusicSectionGlasses && r == 1) { [self.navigationController pushViewController:[self timeoutChoice] animated:YES]; return; }
    if (kind == TMMusicSectionSpotify) {
        if (r == 0) { [self showClientIDEditor]; return; }
        if (!TMSpotifyAuth.shared.signedIn) {
            __weak typeof(self) weakSelf = self;
            TMSpotifySignIn(self, ^(NSString *error) {
                TMMusicPanel *panel = weakSelf;
                if (!panel || !error.length) return;
                dispatch_async(dispatch_get_main_queue(), ^{
                NSString *failure = TIOText(@"music.signin.failed");
                panel.footerError = [error isEqual:@"cancelled"] ? TIOText(@"music.signin.cancelled") :
                    [NSString stringWithFormat:failure, error];
                [panel syncStructureAndReload];
                });
            });
            return;
        }
        if (r == 2) [self confirmSignOut];
        return;
    }
}

@end

UIViewController *TMMusicController(void) {
    return [[TMMusicPanel alloc] initWithStyle:UITableViewStyleInsetGrouped];
}

/* Developer › Spotify sign-in: the rows the Music page had under Developer, as they were. Redirect URI picks the app link
 * or the local loopback; Copy callback log (builds with the display diagnostics) copies what the last sign-in callback
 * brought back. */
@interface TMMusicSignInPanel : UITableViewController
@end

@implementation TMMusicSignInPanel

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = TIOText(@"hub.row.spotifySignIn");
    TIODesignStyleTable(self);
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 56;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
#if TIO_DISPLAY_DIAGNOSTICS
    return 2;
#else
    return 1;
#endif
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    NSString *reuse = indexPath.row == 0 ? @"redirect" : @"callback-diagnostics";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuse] ?: [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:reuse];
    cell.textLabel.textColor = TIODesignColor(TIODesignColorLabel);
    cell.detailTextLabel.textColor = TIODesignColor(TIODesignColorLabelSecondary);
    cell.backgroundColor = TIODesignColor(TIODesignColorBgRaised);
    TIODesignStyleRow(cell);   /* text styles, wrapping and the standard row padding, the long callback log included */
    if (indexPath.row == 0) {
        cell.textLabel.text = TIOText(@"music.redirect");
        cell.detailTextLabel.text = TMSpotifyAuth.shared.redirect ?: TMSpotifyDefaultRedirect;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        cell.textLabel.text = TIOText(@"music.callback.copy");
        cell.detailTextLabel.text = TMSpotifyAuth.shared.callbackDiagnostics.length ? TMSpotifyAuth.shared.callbackDiagnostics : TIOText(@"music.callback.none");
        cell.detailTextLabel.numberOfLines = 0;
        cell.accessoryType = UITableViewCellAccessoryNone;
    }
    cell.accessibilityIdentifier = [@"spotify-" stringByAppendingString:reuse];
    return cell;
}

- (void)chooseRedirect {
    NSArray *options=@[TIOText(@"common.ui.music.redirect.custom"),TIOText(@"common.ui.music.redirect.loopback")];NSInteger selected=[TMSpotifyAuth.shared.redirect isEqual:TMSpotifyLoopbackRedirect]?1:0;TIOChoose(self,TIOText(@"common.ui.music.redirect.title"),nil,options,selected,nil,^(NSInteger index){if(index==0){
        TMSpotifyAuth.shared.redirect = TMSpotifyDefaultRedirect;
        [self.tableView reloadData];
    }else if(index==1){
        TMSpotifyAuth.shared.redirect = TMSpotifyLoopbackRedirect;
        [self.tableView reloadData];
    }});
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row == 0) [self chooseRedirect];
#if TIO_DISPLAY_DIAGNOSTICS
    else if (indexPath.row == 1 && TMSpotifyAuth.shared.callbackDiagnostics.length) {
        UIPasteboard.generalPasteboard.string = TMSpotifyAuth.shared.callbackDiagnostics;
    }
#endif
}

@end

UIViewController *TMMusicSignInController(void) {
    return [[TMMusicSignInPanel alloc] initWithStyle:UITableViewStyleInsetGrouped];
}

#if TIO_UI_PREVIEW
/* The Music page with one step taken. timeout: Screen timeout's choice page open. clientid: signed in, a new Client ID typed and
 * Save tapped, so the question about signing out is on screen. Nothing is stored: the question is never answered. */
UIViewController *TMMusicPreviewController(NSString *fixture) {
    TMMusicPanel *panel = [[TMMusicPanel alloc] initWithStyle:UITableViewStyleInsetGrouped];
    if ([fixture isEqual:@"timeout"]) panel.previewAction = ^(TMMusicPanel *page) {
        [page.navigationController pushViewController:[page timeoutChoice] animated:NO];
    };
    else if ([fixture isEqual:@"clientid"]) panel.previewAction = ^(TMMusicPanel *page) {
        page.previewSignedIn = YES;
        TIOKitFormController *form = [page clientIDForm];
        [page.navigationController pushViewController:form animated:NO];
        [form.model setText:@"0123456789abcdef0123456789abcdef" forKey:@"clientID"];
        [form reloadForm];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            for (UIBarButtonItem *item in form.navigationItem.rightBarButtonItems)
                if ([item.accessibilityIdentifier isEqual:@"kit-form-save"]) [UIApplication.sharedApplication sendAction:item.action to:item.target from:item forEvent:nil];
        });
    };
    else return nil;
    return panel;
}
#endif
