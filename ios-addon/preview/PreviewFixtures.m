#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <MapKit/MapKit.h>
#import <objc/message.h>
#import <dlfcn.h>
#import "MapKitNavigationUI.h"
#import "NavigationService.h"
#import "NavigationTrace.h"
#import "NavigationGuidance.h"
#import "TIOLanguage.h"
#import "TIOKit.h"
#import "ResearchUI.h"
#import "RecordingsUI.h"
#import "RemindersSource.h"
#import "RemindersSync.h"

#if TIO_UI_PREVIEW
// Canned data only: WP5 supplies UI injection. These fixtures never open grants.
NSDictionary *TIOPreviewOTAFixture(NSString *state) {
    NSArray *states = @[@"locked", @"autoUpdateUnknown", @"versionStale",
                        @"downloadReady", @"authorized", @"started"];
    if (![states containsObject:state]) return nil;
    BOOL locked = [state isEqual:@"locked"];
    BOOL unknownAutoUpdate = [state isEqual:@"autoUpdateUnknown"];
    BOOL staleVersion = [state isEqual:@"versionStale"];
    BOOL started = [state isEqual:@"started"];
    BOOL authorized = started || [state isEqual:@"authorized"];
    BOOL available = !locked;
    BOOL automaticUpdateDisabled = available && !unknownAutoUpdate;
    BOOL recentTargetVersionRead = available && !staleVersion;
    NSUInteger stage = started ? 2 : (authorized ? 1 : 0);
    return @{
        @"flash": @{
            @"stage": @(stage),
            @"authorized": @(authorized),
            @"started": @(started),
            @"versionMatched": @(started),
            @"manifestMatched": @(started),
            @"validatedSlices": @(started ? 1 : 0),
            @"validatedSliceBytes": @(started ? 51200 : 0),
            @"failure": @"",
            @"runtimeValidated": @NO,
            @"flashBuild": @YES,
            @"automaticUpdateDisabled": @(automaticUpdateDisabled),
            @"recentTargetVersionRead": @(recentTargetVersionRead)
        },
        @"feed": @{
            @"running": @(available),
            @"port": @(available ? 18794 : 0),
            @"armed": @(available),
            @"remainingSeconds": @(available ? 900 : 0),
            @"queryCount": @0,
            @"firmwareQueries": @0,
            @"appQueries": @0,
            @"unknownQueries": @0,
            @"downloadRequests": @0,
            @"rejectedCount": @0,
            @"armingCompiledIn": @YES,
            @"runtimeValidated": @NO,
            @"bootstrapEligible": @(available),
            @"startAttempts": @(available ? 1 : 0),
            @"startErrorCode": @0,
            @"reason": @"",
            @"launchID": @"preview-fixture",
            @"processIdentifier": @0,
            @"healthPassed": @(available),
            @"healthCheckedAt": @(available ? 1 : 0)
        },
        @"guard": @{
            @"preparationBuild": @NO,
            @"transportHookReady": @(available),
            @"blockedCalls": @0,
            @"versionReadCalls": @(recentTargetVersionRead ? 1 : 0),
            @"releaseSupported": @NO
        }
    };
}

// ---- Navigation: the real TIOMapKitNavigationPanel with a stub route ----
// The plan and the trip live in TIONavigationService; the panel shows them. MKRoute has no public initialiser,
// so a subclass supplies the canned numbers that the panel reads from the service. Nothing here plans a route,
// starts a trip or contacts the glasses.
@interface TIOPreviewRoute : MKRoute
@property(nonatomic,strong) MKPolyline *stubLine;
@end
@implementation TIOPreviewRoute
- (MKPolyline *)polyline {return self.stubLine;}
- (NSTimeInterval)expectedTravelTime {return 14*60;}
- (CLLocationDistance)distance {return 1900;}
- (NSArray<MKRouteStep *> *)steps {return @[];}
@end

static void StubSet(id object,NSString *key,id value) {[object setValue:value forKey:key];}

// state: @"ready" (route planned, not started) or @"active" (navigating, End shown). The launch argument -TIOPreviewNav
// shows the page's other states: scrolled (the sheet's details scrolled to the lens preview), simulate (Simulate chosen,
// with its start row), simStart and position (their choice pages), drive (Drive chosen and Start tapped: the warning),
// roads and area (Nearby roads or Map without a route switched on: the question), noRoute (nothing planned), asked
// (the glasses asked for the map without a route while it is off; for 15 seconds, as nothing answers here) and requests
// (the list of the glasses' map requests, with one made up for each of ten reasons).
UIViewController *TIOPreviewNavigationController(NSString *state) {
    UIViewController *panel=TIOMapKitNavigationController();
    TIONavigationService *service=TIONavigationService.shared;
    // No location manager: the shot needs no location permission or fix, so no system prompt covers it.
    StubSet(service,@"locator",nil);
    [panel loadViewIfNeeded]; // attaches the panel to the shared service, which has no trip yet, so it starts empty
    NSString *variant=[NSUserDefaults.standardUserDefaults stringForKey:@"TIOPreviewNav"]?:@"";
    static const double pts[][2]={{37.7955,-122.3937},{37.7990,-122.3996},{37.8008,-122.4040},{37.8024,-122.4058}};
    NSMutableArray *stepPoints=[NSMutableArray array];
    CLLocationCoordinate2D coords[4];
    for (int i=0;i<4;i++) {coords[i]=CLLocationCoordinate2DMake(pts[i][0],pts[i][1]);}
    NSArray *instructions=@[@"Head northwest on The Embarcadero",@"Turn left onto Battery Street",@"Turn right onto Filbert Street",@"Arrive at Coit Tower"];
    for (int i=0;i<3;i++) {
        [stepPoints addObject:[TIOGuideStep stepWithPoints:@[@[@(pts[i][0]),@(pts[i][1])],@[@(pts[i+1][0]),@(pts[i+1][1])]] instructions:instructions[i]]];
    }
    [stepPoints addObject:[TIOGuideStep stepWithPoints:@[@[@(pts[3][0]),@(pts[3][1])],@[@(pts[3][0]),@(pts[3][1])]] instructions:instructions[3]]];
    TIOGuideRoute *guide=[TIOGuideRoute routeWithSteps:stepPoints expectedSeconds:14*60];
    TIOPreviewRoute *route=[TIOPreviewRoute new];
    route.stubLine=[MKPolyline polylineWithCoordinates:coords count:4];
    MKMapItem *destination=[[MKMapItem alloc] initWithPlacemark:[[MKPlacemark alloc] initWithCoordinate:coords[3]]];
    BOOL planned=![variant isEqual:@"noRoute"];
    if (planned) {
        StubSet(service,@"destination",destination);StubSet(service,@"destinationName",@"Coit Tower");
        StubSet(service,@"route",route);StubSet(service,@"guide",guide);StubSet(service,@"note",nil);
    }
    // Live, the default source, unless the variant chose Simulate (which hides the Apple Maps hand-off). Saved on the
    // simulator, so it is set every time.
    service.simulationChosen=[variant isEqual:@"simulate"]||[variant isEqual:@"simStart"];
    if ([variant isEqual:@"drive"]) ((UISegmentedControl *)[panel valueForKey:@"modeControl"]).selectedSegmentIndex=ModeDrive;
    MKMapView *map=[panel valueForKey:@"map"];
    if (planned) {
        UISearchBar *search=[panel valueForKey:@"search"];search.text=@"Coit Tower";
        MKPointAnnotation *pin=[MKPointAnnotation new];pin.coordinate=coords[3];pin.title=@"Coit Tower";[map addAnnotation:pin];StubSet(panel,@"destinationPin",pin);
        [map addOverlay:route.stubLine level:MKOverlayLevelAboveRoads];StubSet(panel,@"line",route.stubLine);
    }
    if ([state isEqual:@"active"]) {
        // Live-style navigation: the simulation clock is not running, so the shot is deterministic. The glasses
        // attempt is already spent (glassesTried), so the service's tick never starts a glasses session; the
        // simulator has no location fix to feed updates.
        StubSet(service,@"navigating",@YES);StubSet(service,@"simulated",@NO);StubSet(service,@"glassesTried",@YES);
        StubSet(service,@"display",@{@"turn":@"Turn left",@"icon":@(TIOGuideIconLeft),@"meters":@120,@"road":@"Battery Street",@"remainingSeconds":@(11*60),@"remainingMeters":@1500,
            @"tnrPassing":[TIOText(@"nav.passing") stringByReplacingOccurrencesOfString:@"%@" withString:@"The Embarcadero"],@"tnrLocation":@[@(pts[1][0]),@(pts[1][1])]});
    }
    SEL refresh=NSSelectorFromString(@"refresh");
    if ([panel respondsToSelector:refresh]) ((void(*)(id,SEL))objc_msgSend)(panel,refresh);
    // The panel follows the user on a live trip; the shot keeps the map still on the stub route, as before.
    map.userTrackingMode=MKUserTrackingModeNone;map.showsUserLocation=NO;
    UINavigationController *navigation=[[UINavigationController alloc] initWithRootViewController:panel];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.8*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        [map setVisibleMapRect:route.stubLine.boundingMapRect edgePadding:UIEdgeInsetsMake(200,40,300,40) animated:NO];
        // The variant's tap, as the user makes it; nothing here starts a trip or saves roads (both wait for a confirm).
        NSDictionary *taps=@{@"position":@"openSource",@"simStart":@"openSimStart",@"drive":@"start"};
        if (taps[variant]) ((void(*)(id,SEL))objc_msgSend)(panel,NSSelectorFromString(taps[variant]));
        if ([variant isEqual:@"roads"]) ((void(*)(id,SEL,BOOL))objc_msgSend)(panel,NSSelectorFromString(@"roadsSwitched:"),YES);
        if ([variant isEqual:@"area"]) ((void(*)(id,SEL,BOOL))objc_msgSend)(panel,NSSelectorFromString(@"areaSwitched:"),YES);
        if ([variant isEqual:@"requests"]) {
            NSArray *reasons=TIOMapRequestReasons();
            for (NSUInteger i=0;i<10;i++) [TIOMapRequests.shared noteIn:i%4?@"active":@"background" why:reasons[i*3]];
            ((void(*)(id,SEL))objc_msgSend)(panel,NSSelectorFromString(@"showAsked"));
        }
        if ([variant isEqual:@"asked"]) {[service setAreaAllowed:NO];[service glassesAsked];}
        if ([variant isEqual:@"scrolled"]) {UIScrollView *details=[panel valueForKey:@"sheetScroll"];[details setContentOffset:CGPointMake(0,MAX(0,details.contentSize.height-CGRectGetHeight(details.bounds))) animated:NO];}
    });
    return navigation;
}

// hub-running: Home during a trip to Coit Tower, 11 minutes left, with the glasses session counted as running. The
// service is given a trip's state as nav-active gives it to the page; nothing plans a route, ticks or talks to glasses.
void TIOPreviewStartTrip(void) {
    TIONavigationService *service=TIONavigationService.shared;
    CLLocationCoordinate2D tower=CLLocationCoordinate2DMake(37.8024,-122.4058);
    StubSet(service,@"destination",[[MKMapItem alloc] initWithPlacemark:[[MKPlacemark alloc] initWithCoordinate:tower]]);StubSet(service,@"destinationName",@"Coit Tower");
    StubSet(service,@"navigating",@YES);StubSet(service,@"simulated",@NO);StubSet(service,@"glassesTried",@YES);StubSet(service,@"glassesStarted",@YES);
    StubSet(service,@"display",@{@"turn":@"Turn left",@"icon":@(TIOGuideIconLeft),@"meters":@120,@"road":@"Battery Street",@"remainingSeconds":@(11*60),@"remainingMeters":@1500});
}

// What the report records about the panel, read by key so a renamed property reports NO rather than crashing.
NSDictionary *TIOPreviewNavigationFacts(UIViewController *panel) {
    if (![NSStringFromClass(panel.class) isEqual:@"TIOMapKitNavigationPanel"]) return @{};
    BOOL (^hidden)(NSString *)=^BOOL(NSString *key){
        @try {UIView *view=[panel valueForKey:key];return !view||view.hidden;} @catch (NSException *e) {return YES;}
    };
    NSString *(^text)(NSString *)=^NSString *(NSString *key){
        @try {return [[panel valueForKey:key] text]?:@"";} @catch (NSException *e) {return @"";}
    };
    BOOL navigating=NO,hasGuide=NO;
    @try {id service=[panel valueForKey:@"service"];navigating=[[service valueForKey:@"navigating"] boolValue];hasGuide=[service valueForKey:@"guide"]!=nil;} @catch (NSException *e) {}
    // The last action button on screen (Apple Maps, else End or Start) must sit fully inside the window and
    // inside every scroll view and clipping ancestor above it, so a button hidden below a fold fails.
    UIView *last=nil;
    for (NSString *key in @[@"startButton",@"stopButton",@"appleMapsButton"]) {
        @try {UIView *button=[panel valueForKey:key];if (button&&!button.hidden) last=button;} @catch (NSException *e) {}
    }
    BOOL (^shown)(UIView *)=^BOOL(UIView *view){
        if (!view.window||view.hidden) return NO;
        UIWindow *window=view.window;CGRect frame=[view convertRect:view.bounds toView:window];BOOL inside=CGRectContainsRect(window.bounds,frame);
        for (UIView *up=view.superview;up&&up!=window&&inside;up=up.superview) {
            if (up.hidden) return NO;
            if ([up isKindOfClass:UIScrollView.class]||up.clipsToBounds) inside=CGRectContainsRect([up convertRect:up.bounds toView:window],frame);
        }
        return inside;
    };
    BOOL actionOnScreen=shown(last),modeVisible=NO;CGRect actionFrame=last.window?[last convertRect:last.bounds toView:last.window]:CGRectZero;
    @try {UIView *mode=[panel valueForKey:@"modeControl"];modeVisible=mode&&!mode.hidden&&mode.window;} @catch (NSException *e) {}
    // The Options rows (one kit row element each: title, value, switch) and the ⋯ menu's items, so the matrix can check
    // that the settings are rows showing their state and the menu holds actions only.
    NSMutableArray *options=[NSMutableArray array],*menu=[NSMutableArray array];NSString *menuHint=@"";
    @try {
        UITableView *table=[panel valueForKey:@"optionsTable"];NSInteger count=[table.dataSource tableView:table numberOfRowsInSection:0];
        for (NSInteger i=0;i<count;i++) {
            NSIndexPath *path=[NSIndexPath indexPathForRow:i inSection:0];UITableViewCell *cell=[table cellForRowAtIndexPath:path]?:[table.dataSource tableView:table cellForRowAtIndexPath:path];
            id row=cell.accessibilityElements.firstObject?:cell;UISwitch *toggle=[cell.accessoryView isKindOfClass:UISwitch.class]?(UISwitch *)cell.accessoryView:nil;
            [options addObject:@{@"id":cell.accessibilityIdentifier?:@"",@"label":[row accessibilityLabel]?:@"",@"value":[row accessibilityValue]?:@"",
                @"button":@(([row accessibilityTraits]&UIAccessibilityTraitButton)!=0),@"chevron":@(cell.accessoryType==UITableViewCellAccessoryDisclosureIndicator),
                @"switchOn":toggle?@(toggle.on):NSNull.null,@"onScreen":@(shown(cell))}];
        }
        UIButton *more=[panel valueForKey:@"moreButton"];menuHint=more.accessibilityHint?:@"";
        for (UIMenuElement *item in more.menu.children) {
            if ([item isKindOfClass:UIMenu.class]) {for (UIMenuElement *inner in ((UIMenu *)item).children) [menu addObject:inner.title?:@""];}
            else [menu addObject:item.title?:@""];
        }
    } @catch (NSException *e) {}
    // Where the status notes sit: under the buttons, or (large text) in the details, before or after the Options group.
    NSString *notes=@"";BOOL footerShown=NO;
    @try {
        UIStackView *content=[panel valueForKey:@"sheetContent"];UIView *detail=[panel valueForKey:@"detailLabel"],*group=[panel valueForKey:@"optionsGroup"];
        NSUInteger at=[content.arrangedSubviews indexOfObject:detail],groupAt=[content.arrangedSubviews indexOfObject:group];
        notes=at==NSNotFound?@"footer":(at<groupAt?@"beforeOptions":@"afterOptions");footerShown=shown([panel valueForKey:@"optionsFooter"]);
    } @catch (NSException *e) {}
    // The details scroll in a clipping view that starts below the grabber's bar, so scrolled content is never drawn under it.
    BOOL grabberClear=NO;NSString *grabberGap=@"";
    @try {
        UIView *sheet=[panel valueForKey:@"sheet"],*grabber=[panel valueForKey:@"grabber"],*bar=grabber.subviews.firstObject;UIScrollView *details=[panel valueForKey:@"sheetScroll"];
        if (bar&&details.superview==sheet) {CGRect barFrame=[bar convertRect:bar.bounds toView:sheet];grabberClear=details.clipsToBounds&&CGRectGetMinY(details.frame)>=CGRectGetMaxY(barFrame);
            grabberGap=[NSString stringWithFormat:@"bar ends %.1f, details start %.1f",CGRectGetMaxY(barFrame),CGRectGetMinY(details.frame)];}
    } @catch (NSException *e) {}
    return @{@"navigating":@(navigating),@"routeLoaded":@(hasGuide),@"notes":notes,@"optionsFooterOnScreen":@(footerShown),@"grabberClear":@(grabberClear),@"grabberGap":grabberGap,@"title":text(@"titleLabel"),@"metrics":text(@"metricsLabel"),
             @"startVisible":@(!hidden(@"startButton")),@"endVisible":@(!hidden(@"stopButton")),@"appleMapsVisible":@(!hidden(@"appleMapsButton")),
             @"modeControlVisible":@(modeVisible),@"lastActionOnScreen":@(actionOnScreen),@"lastActionFrame":NSStringFromCGRect(actionFrame),
             @"searchText":[[panel valueForKey:@"search"] text]?:@"",
             @"options":options,@"optionsVisible":@(!hidden(@"optionsGroup")),@"optionsHeader":text(@"optionsHeader"),@"optionsFooter":text(@"optionsFooter"),@"menu":menu,@"menuHint":menuHint};
}

// ---- Captions: the real Apple captions panel (Swift) with canned state ----
// preview/build.sh compiles TurboAppleAI.dylib for the simulator with -DTIO_UI_PREVIEW, which adds
// +makePreviewController:. fixture: @"listening" (default) or @"idle".
UIViewController *TIOPreviewCaptionsController(NSString *fixture) {
    NSString *path=[NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:@"TurboAppleAI.dylib"];
    if (!dlopen(path.fileSystemRepresentation,RTLD_NOW|RTLD_LOCAL)) return nil;
    // The host tells the module the UI language the same way (AppleAI.m); without it the panel stays English.
    Class probe=NSClassFromString(@"TIOAppleAIProbe");SEL language=NSSelectorFromString(@"setUILanguage:");
    if ([probe respondsToSelector:language]) ((void(*)(id,SEL,id))objc_msgSend)(probe,language,TIOUILanguage());
    Class panel=NSClassFromString(@"TIOAppleCaptionPanel");
    SEL make=NSSelectorFromString(@"makePreviewController:");
    if (![panel respondsToSelector:make]) return nil;
    id page=((id(*)(id,SEL,id))objc_msgSend)(panel,make,fixture?:@"listening");
    if (![page isKindOfClass:UIViewController.class]) return nil;
    return page; // the preview pushes it from the hub, as production does, so the hub's navigation delegate styles it
}

// ---- The shared building blocks (TIOKit.h) with the reviewed drafts' example content ----
// kit-home: the status card, one running strip and six tiles; kit-settings: every setting row kind and save state;
// kit-choice: the Answer with list; kit-form: the Custom model form with an error under Endpoint. The example text is
// fixture content in both languages; the components' own words (End, Retry, Saved on the glasses...) come from TIOText.
static NSString *KitWord(NSString *en,NSString *zh) {return [TIOUILanguage() isEqual:TIOLangChinese]?zh:en;}

#import "HermesClient.h"
// hermes-tasks and hermes-permission: one task at work, one that waits for the wearer's OK, a question that waits to be sent, and two that ended.
void TIOPreviewFillHermes(TIOHermesClient *client) {
    TIOHermesNews *wants=[TIOHermesNews new];wants.command=@"send_mail";wants.detail=KitWord(@"To Anna: I'm ten minutes late.",@"发给小安：我晚到十分钟。");
    [client previewTask:KitWord(@"Find this month's invoices",@"找出这个月的发票") wants:nil answer:nil problem:TIOHermesNoProblem];
    [client previewTask:KitWord(@"Tell Anna I'm running late",@"告诉小安我会晚到") wants:wants answer:nil problem:TIOHermesNoProblem];
    [client previewWaiting:KitWord(@"Which train goes home?",@"回家坐哪班车？")];
    [client previewTask:KitWord(@"What's on today?",@"今天有什么安排？") wants:nil answer:KitWord(@"Lunch with the team at one, the dentist at three. The evening is free.",@"一点和团队午餐，三点看牙医。晚上没有安排。") problem:TIOHermesNoProblem];
    [client previewTask:KitWord(@"Sum up my notes",@"总结我的笔记") wants:nil answer:nil problem:TIOHermesRestarted];
}

static UIView *KitHeader(NSString *text) {
    UILabel *header=[UILabel new];header.text=text;header.numberOfLines=0;TIODesignStyleHeaderLabel(header);
    header.accessibilityTraits=UIAccessibilityTraitHeader;
    UIView *headerRow=[UIView new];header.translatesAutoresizingMaskIntoConstraints=NO;[headerRow addSubview:header];
    [NSLayoutConstraint activateConstraints:@[[header.topAnchor constraintEqualToAnchor:headerRow.topAnchor],[header.bottomAnchor constraintEqualToAnchor:headerRow.bottomAnchor],
        [header.leadingAnchor constraintEqualToAnchor:headerRow.leadingAnchor constant:TIOSpace4],[header.trailingAnchor constraintEqualToAnchor:headerRow.trailingAnchor constant:-TIOSpace4]]];
    return headerRow;
}

static UIViewController *KitHomePage(void) {
    UIViewController *page=[UIViewController new];page.title=@"Cuckoo";page.view.backgroundColor=TIODesignColor(TIODesignColorBg);
    UIBarButtonItem *gear=[[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"gearshape"] style:UIBarButtonItemStylePlain target:nil action:NULL];
    gear.accessibilityLabel=KitWord(@"Settings",@"设置");page.navigationItem.rightBarButtonItems=@[gear];
    UIScrollView *scroll=[UIScrollView new];scroll.translatesAutoresizingMaskIntoConstraints=NO;[page.view addSubview:scroll];
    UIStackView *stack=[UIStackView new];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=TIOSpace3;stack.translatesAutoresizingMaskIntoConstraints=NO;
    stack.layoutMarginsRelativeArrangement=YES;stack.directionalLayoutMargins=NSDirectionalEdgeInsetsMake(TIOSpace2,TIOSpace4,TIOSpace8,TIOSpace4);[scroll addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:page.view.topAnchor],[scroll.bottomAnchor constraintEqualToAnchor:page.view.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:page.view.leadingAnchor],[scroll.trailingAnchor constraintEqualToAnchor:page.view.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],[stack.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.leadingAnchor],[stack.trailingAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.trailingAnchor]]];
    TIOKitGlassesInfo *info=[TIOKitGlassesInfo new];
    info.name=@"RayNeo iO";info.detail=KitWord(@"TMG20 · Unlocked",@"TMG20 · 已解锁");info.status=TIODesignStatusOk;info.statusWord=KitWord(@"Connected",@"已连接");
    info.leftPercent=80;info.rightPercent=80;info.statusLine=KitWord(@"Charging · holds at 80%",@"正在充电 · 保持在 80%");info.opens=YES;
    [stack addArrangedSubview:[[TIOKitGlassesCard alloc] initWithInfo:info]];
    TIOKitRunningStack *running=[TIOKitRunningStack new];
    running.items=@[[TIOKitRunningItem itemWithSymbol:@"location.north.fill" title:KitWord(@"Navigating to Coit Tower",@"正在导航到 Coit Tower")
                                               detail:KitWord(@"Turn left in 120 m · 11 min left",@"120 米后左转 · 还剩 11 分钟") end:^{}]];
    [stack addArrangedSubview:running];
    UIView *headerRow=KitHeader(KitWord(@"Start",@"开始"));
    [stack addArrangedSubview:headerRow];[stack setCustomSpacing:TIOSpace6 afterView:running];[stack setCustomSpacing:TIOSpace2 afterView:headerRow];
    TIOKitTileGrid *grid=[TIOKitTileGrid new];
    grid.tiles=@[[TIOKitTile tileWithSymbol:@"location.north.line" section:0 title:KitWord(@"Navigation",@"导航") state:nil live:YES open:^{}],
                 [TIOKitTile tileWithSymbol:@"camera" section:0 title:KitWord(@"Camera remote",@"遥控拍照") state:nil live:NO open:^{}],
                 [TIOKitTile tileWithSymbol:@"timer" section:0 title:KitWord(@"Focus timer",@"专注计时") state:KitWord(@"25 min",@"25 分钟") live:NO open:^{}],
                 [TIOKitTile tileWithSymbol:@"music.note" section:2 title:KitWord(@"Music",@"音乐") state:KitWord(@"Not playing",@"未在播放") live:NO open:^{}],
                 [TIOKitTile tileWithSymbol:@"character.bubble" section:2 title:KitWord(@"Live captions",@"实时字幕") state:KitWord(@"English → Chinese",@"英文 → 中文") live:NO open:^{}],
                 [TIOKitTile tileWithSymbol:@"waveform.circle" section:2 title:KitWord(@"Recordings",@"录音") state:KitWord(@"3 files",@"3 个文件") live:NO open:^{}]];
    [stack addArrangedSubview:grid];
    // A second card that tests the layout, not a draft: a name that wraps, with no detail, battery or chevron. The card
    // must fit its words, with 16 pt above and below them.
    UIView *otherHeader=KitHeader(KitWord(@"Other glasses",@"其他眼镜"));[stack setCustomSpacing:TIOSpace6 afterView:grid];
    [stack addArrangedSubview:otherHeader];[stack setCustomSpacing:TIOSpace2 afterView:otherHeader];
    TIOKitGlassesInfo *other=[TIOKitGlassesInfo new];
    other.name=KitWord(@"The spare RayNeo iO glasses that stay in the travel case for long trips",@"放在旅行收纳盒里、长途出行时才带上的那副备用 RayNeo iO 眼镜");
    other.status=TIODesignStatusNeutral;other.statusWord=KitWord(@"Not connected",@"未连接");
    TIOKitGlassesCard *otherCard=[[TIOKitGlassesCard alloc] initWithInfo:other];otherCard.accessibilityIdentifier=@"kit-card-long";
    [stack addArrangedSubview:otherCard];
    // The Glasses page's card: the two gauges in place of the bars (the Glasses draft), and the gauges alone with a side
    // that gave no value, as the Battery page shows them.
    UIView *gaugesHeader=KitHeader(KitWord(@"Battery gauges",@"电量环"));[stack setCustomSpacing:TIOSpace6 afterView:otherCard];
    [stack addArrangedSubview:gaugesHeader];[stack setCustomSpacing:TIOSpace2 afterView:gaugesHeader];
    TIOKitGlassesInfo *rings=[TIOKitGlassesInfo new];
    rings.name=@"RayNeo iO";rings.status=TIODesignStatusOk;rings.statusWord=KitWord(@"Connected",@"已连接");rings.leftPercent=80;rings.rightPercent=80;
    rings.statusLine=KitWord(@"Held at 80%",@"保持在 80%");rings.gauges=YES;
    TIOKitGlassesCard *ringCard=[[TIOKitGlassesCard alloc] initWithInfo:rings];ringCard.accessibilityIdentifier=@"kit-card-gauges";
    [stack addArrangedSubview:ringCard];
    TIOKitBatteryGauges *gauges=[TIOKitBatteryGauges new];gauges.leftPercent=84;gauges.rightReason=KitWord(@"No value",@"无数值");
    [stack addArrangedSubview:gauges];[stack setCustomSpacing:TIOSpace6 afterView:ringCard];
    return page;
}

// The stepper row configured again between a tap and its settle, as a page's reload does, and then reused for another row.
// The report carries what happened (TIOPreviewKitSettleFacts); tmg4-check.py asserts that the tap was kept and settled once,
// and that the reuse sent its waiting tap rather than losing it.
static NSMutableDictionary *KitSettleFacts;
static void KitSettleCheck(void) {
    if (KitSettleFacts) return;
    KitSettleFacts=[@{@"settled":[NSMutableArray array]} mutableCopy];
    NSMutableArray *settled=KitSettleFacts[@"settled"];
    UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    NSString *(^number)(double)=^NSString *(double v){return [NSString stringWithFormat:@"%.0f",v];};
    void (^configure)(void)=^{TIOKitStepperRow(cell,@"Wheel step",400,300,600,50,number,^(double v){[settled addObject:@(v)];});};
    configure();
    UIStepper *stepper=(UIStepper *)cell.accessoryView;stepper.value=450;[stepper sendActionsForControlEvents:UIControlEventValueChanged];
    configure();   // the reload: the page still says 400
    KitSettleFacts[@"shownAfterReload"]=@(((UIStepper *)cell.accessoryView).value);
    KitSettleFacts[@"spokenAfterReload"]=[cell.accessibilityElements.firstObject accessibilityValue]?:@"";
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.4*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        KitSettleFacts[@"settledBeforeDelay"]=@(settled.count);
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.9*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
        // Reuse for another row while a second tap waits: that tap goes out at once.
        UIStepper *again=(UIStepper *)cell.accessoryView;again.value=500;[again sendActionsForControlEvents:UIControlEventValueChanged];
        TIOKitValueRow(cell,@"Voice speed",@"1.2×");
    });
}
NSDictionary *TIOPreviewKitSettleFacts(void) {return KitSettleFacts?[KitSettleFacts copy]:@{};}

// A grouped table built only from the row helpers: value, action, switch, stepper (with a detail line), unavailable and destructive rows, and the
// three save states of a setting stored on the glasses.
@interface TIOPreviewKitSettings : UITableViewController
@property(nonatomic,copy) NSArray<NSDictionary *> *groups;
@end
@implementation TIOPreviewKitSettings
- (instancetype)init {
    if (!(self=[super initWithStyle:UITableViewStyleInsetGrouped])) return nil;
    self.title=KitWord(@"Settings",@"设置");
    NSString *(^number)(double)=^NSString *(double v){return [NSString stringWithFormat:@"%.0f",v];};
    self.groups=@[
        @{@"title":KitWord(@"On the glasses",@"眼镜上"),@"rows":@[
            ^(UITableViewCell *c){TIOKitValueRow(c,KitWord(@"Charge limit",@"充电上限"),@"80%");TIOKitRowSetSaveState(c,TIOKitSaveSaved,nil);c.accessibilityIdentifier=@"kit-row-charge";},
            // Language before Wheel: at accessibility sizes its Retry stays on screen for the matrix check.
            ^(UITableViewCell *c){
                __weak UITableViewCell *weak=c;
                TIOKitValueRow(c,KitWord(@"Language on glasses",@"眼镜语言"),KitWord(@"English",@"英文"));
                TIOKitRowSetSaveState(c,TIOKitSaveFailed,^{UITableViewCell *cell=weak;if(cell)TIOKitRowSetSaveState(cell,TIOKitSaveSaved,nil);});
                c.accessibilityIdentifier=@"kit-row-language";},
            ^(UITableViewCell *c){TIOKitStepperRow(c,KitWord(@"Wheel step",@"滚轮步长"),400,300,600,50,number,^(double v){});TIOKitRowSetDetail(c,KitWord(@"5 items per turn",@"每圈 5 项"));TIOKitRowSetSaveState(c,TIOKitSaveSending,nil);c.accessibilityIdentifier=@"kit-row-wheel";},
            ^(UITableViewCell *c){TIOKitUnavailableRow(c,KitWord(@"Stay unlocked while worn",@"佩戴时保持解锁"),KitWord(@"Needs TMG20",@"需要 TMG20"));c.accessibilityIdentifier=@"kit-row-worn";},
            ^(UITableViewCell *c){TIOKitActionRow(c,KitWord(@"Charge to full this time",@"本次充满"));c.accessibilityIdentifier=@"kit-row-full";}]},
        @{@"title":KitWord(@"Voice",@"语音"),@"rows":@[
            ^(UITableViewCell *c){TIOKitSwitchRow(c,KitWord(@"Read answers aloud",@"朗读回答"),YES,^(BOOL on){});c.accessibilityIdentifier=@"kit-row-read";},
            ^(UITableViewCell *c){TIOKitValueRow(c,KitWord(@"Voice speed",@"朗读速度"),@"1.2×");c.accessibilityIdentifier=@"kit-row-speed";},
            ^(UITableViewCell *c){TIOKitValueRow(c,KitWord(@"Answer with",@"回答方式"),KitWord(@"RayNeo assistant",@"RayNeo 助手"));c.accessibilityIdentifier=@"kit-row-answer";}]},
        @{@"title":@"",@"rows":@[
            ^(UITableViewCell *c){TIOKitDestructiveRow(c,KitWord(@"Clear conversation memory",@"清除对话记忆"));c.accessibilityIdentifier=@"kit-row-clear";}]}];
    return self;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {return self.groups.count;}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {return [self.groups[section][@"rows"] count];}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {NSString *t=self.groups[section][@"title"];return t.length?t:nil;}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    void (^configure)(UITableViewCell *)=self.groups[path.section][@"rows"][path.row];configure(cell);return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {[tableView deselectRowAtIndexPath:path animated:YES];}
@end

static UIViewController *KitChoicePage(void) {
    TIOKitChoiceModel *model=[[TIOKitChoiceModel alloc] initWithChoices:@[
        [TIOKitChoice choiceWithTitle:KitWord(@"RayNeo assistant",@"RayNeo 助手") detail:KitWord(@"The app answers as it does today.",@"由 App 照常回答。")],
        [TIOKitChoice unavailableChoiceWithTitle:KitWord(@"Custom model",@"自有模型") reason:KitWord(@"Set an endpoint in Custom model first.",@"请先在“自有模型”中设置接口地址。")],
        [TIOKitChoice choiceWithTitle:KitWord(@"Apple on-device",@"Apple 设备端") detail:KitWord(@"Answers on this iPhone, also offline.",@"在这台 iPhone 上回答，离线也可用。")]] current:0];
    return [[TIOKitChoiceController alloc] initWithTitle:KitWord(@"Answer with",@"回答方式") model:model
        footer:KitWord(@"Your questions go to the one you choose.",@"你的问题会发给所选的一方。") chose:^(NSInteger index){}];
}

static UIViewController *KitFormPage(void) {
    TIOKitFormField *endpoint=[TIOKitFormField fieldWithKey:@"endpoint" label:KitWord(@"Endpoint",@"接口地址") text:@"https://example.com/v1/chat/completions"];
    endpoint.literal=YES;endpoint.keyboardType=UIKeyboardTypeURL;
    NSString *https=KitWord(@"Use an address that starts with https://",@"请使用以 https:// 开头的地址");
    endpoint.check=^NSString *(NSString *text){return [text hasPrefix:@"https://"]?nil:https;};
    TIOKitFormField *model=[TIOKitFormField fieldWithKey:@"model" label:KitWord(@"Model",@"模型") text:@"my-model"];model.literal=YES;
    NSString *needModel=KitWord(@"Enter a model name",@"请输入模型名称");
    model.check=^NSString *(NSString *text){return text.length?nil:needModel;};
    TIOKitFormField *key=[TIOKitFormField secretFieldWithKey:@"key" label:KitWord(@"API key",@"API 密钥") saved:YES];
    TIOKitFormItem *test=[TIOKitFormItem actionItemWithTitle:KitWord(@"Test connection",@"测试连接") run:^(NSDictionary *values,void (^done)(NSString *,BOOL)){
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.8*NSEC_PER_SEC)),dispatch_get_main_queue(),^{done(KitWord(@"Replied in 0.8 s",@"0.8 秒后回复"),YES);});
    }];
    test.result=KitWord(@"Replied in 0.8 s",@"0.8 秒后回复");test.resultOK=YES;
    NSArray *sections=@[
        [TIOKitFormSection sectionWithHeader:KitWord(@"Connection",@"连接")
            footer:KitWord(@"The key stays in this phone's Keychain. A new endpoint needs a new key.",@"密钥只保存在这台手机的钥匙串中。更换接口地址需要新的密钥。")
            items:@[[TIOKitFormItem itemWithField:endpoint],[TIOKitFormItem itemWithField:model],[TIOKitFormItem itemWithField:key],test]],
        [TIOKitFormSection sectionWithHeader:KitWord(@"Use",@"使用") footer:nil items:@[
            [TIOKitFormItem switchItemWithTitle:KitWord(@"Answer with this model",@"用此模型回答") on:YES changed:^(BOOL on){}],
            [TIOKitFormItem switchItemWithTitle:KitWord(@"Deep thinking",@"深度思考") on:YES changed:^(BOOL on){}]]],
        [TIOKitFormSection sectionWithHeader:nil footer:nil items:@[[TIOKitFormItem destructiveItemWithTitle:KitWord(@"Remove custom model",@"移除自有模型") run:^{}]]]];
    TIOKitFormController *form=[[TIOKitFormController alloc] initWithTitle:KitWord(@"Custom model",@"自有模型") sections:sections
        save:^(NSDictionary *values,void (^done)(NSDictionary *)){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.8*NSEC_PER_SEC)),dispatch_get_main_queue(),^{done(nil);});}];
    // The endpoint was edited to an http:// address: its error line shows and Save stays off.
    [form.model setText:@"http://example.com/v1/chat/completions" forKey:@"endpoint"];
    return form;
}

// ---- Recordings: the real page on one segment, with canned lists instead of the files in this sandbox ----
// text and lifelog: the Text and Lifelog segments as the preview has them (nothing saved, no RayNeo Lifelog controller);
// files: two prepared audio files; lifelog-files: audio saving on, Lifelog not running, two saved copies; lifelog-busy:
// Lifelog shown while an audio copy is still being made (the page busy, its saved list not read yet). Nothing is
// written to disk and nothing is shared: the rows point at no file.
UIViewController *TIOPreviewRecordingsController(NSString *fixture) {
    NSDictionary *segments=@{@"text":@1,@"lifelog":@2,@"files":@0,@"lifelog-files":@2,@"lifelog-busy":@2};
    if (!segments[fixture]) return nil;
    UIViewController *page=TIORecordingsController();[page setValue:segments[fixture] forKey:@"segment"];
    if ([fixture isEqual:@"lifelog-busy"]) [page setValue:@YES forKey:@"busy"];
    NSDate *(^at)(NSInteger)=^NSDate *(NSInteger minute){
        NSDateComponents *c=[NSDateComponents new];c.year=2026;c.month=12;c.day=3;c.hour=9;c.minute=minute;
        return [NSCalendar.currentCalendar dateFromComponents:c];
    };
    NSArray *audio=@[], *saved=@[];
    if ([fixture isEqual:@"files"]) audio=@[
        @{@"url":[NSURL fileURLWithPath:@"/preview/team-sync.m4a"],@"name":KitWord(@"Team sync.m4a",@"周会.m4a"),@"date":at(41),@"bytes":@4718592},
        @{@"url":[NSURL fileURLWithPath:@"/preview/interview.mp3"],@"name":KitWord(@"Interview with Dana.mp3",@"采访记录.mp3"),@"date":at(5),@"bytes":@12058624}];
    if ([fixture isEqual:@"lifelog-files"]) saved=@[
        @{@"url":[NSURL fileURLWithPath:@"/preview/realtime_0001.opus"],@"name":@"realtime_0001.opus",@"kind":TIOText(@"实时音频"),@"date":at(38),@"bytes":@1153434},
        @{@"url":[NSURL fileURLWithPath:@"/preview/cached_0001.pcm"],@"name":@"cached_0001.pcm",@"kind":TIOText(@"缓存音频"),@"date":at(37),@"bytes":@3840000}];
    NSDictionary *status=[fixture hasPrefix:@"lifelog-"]?@{@"dumpEnabled":@YES,@"alwaysOnRunning":@NO,@"realtimePackets":@120,@"cachedPackets":@8}:nil;
    [page setValue:^NSArray *{return audio;} forKey:@"audioFiles"];
    [page setValue:^NSArray *{return saved;} forKey:@"savedFiles"];
    [page setValue:^NSDictionary *{return status;} forKey:@"lifelogStatus"];
    return page;
}

// name: home, settings, choice or form. Returns the Turbo hub with the page on top of the stack it is reached through.
UIViewController *TIOPreviewKitController(NSString *name) {
    UINavigationController *hub=TIOCreateTurboHub(KitHomePage());
    UIViewController *settings=[TIOPreviewKitSettings new];
    if ([name isEqual:@"settings"]) KitSettleCheck();
    if ([name isEqual:@"settings"]) [hub setViewControllers:@[hub.viewControllers.firstObject,settings] animated:NO];
    else if ([name isEqual:@"choice"]) [hub setViewControllers:@[hub.viewControllers.firstObject,settings,KitChoicePage()] animated:NO];
    else if ([name isEqual:@"form"]) [hub setViewControllers:@[hub.viewControllers.firstObject,settings,KitFormPage()] animated:NO];
    else if (![name isEqual:@"home"]) return nil;
    return hub;
}
#endif

// The Reminders page's facts (RemindersPage.h): reminders-ask and reminders-off, no access yet or switched off;
// reminders-lists, lists to choose before the switch is on; reminders-on, with its numbers; reminders-clearing, just switched off; reminders-failed, on and
// not readable. Made-up list names and numbers.
NSDictionary *TIOPreviewRemindersFacts(NSString *state){
    if([state isEqual:@"ask"])return @{@"access":@(TIORemindersAccessNotDetermined)};
    if([state isEqual:@"off"])return @{@"access":@(TIORemindersAccessDenied)};
    NSMutableDictionary *facts=[@{@"access":@(TIORemindersAccessFull),@"lists":@[@{@"id":@"1",@"title":@"Groceries",@"on":@YES},@{@"id":@"2",@"title":@"Work",@"on":@YES},@{@"id":@"3",@"title":@"Gift ideas",@"on":@NO}]} mutableCopy];
    BOOL failed=[state isEqual:@"failed"],on=failed||[state isEqual:@"on"],clearing=[state isEqual:@"clearing"];
    if(failed)facts[@"failed"]=@YES;
    else if(on)facts[@"counts"]=@{@"open":@100,@"done":@3,@"dropped":@12,@"untitled":@1,@"bytes":@19350,@"messages":@3};
    facts[@"mode"]=@(on?TIORemindersModeOn:clearing?TIORemindersModeClearing:TIORemindersModeOff);facts[@"link"]=@(!clearing);
    if(on)facts[@"lastSent"]=[NSDate dateWithTimeIntervalSince1970:1796580000];
    return facts;
}
