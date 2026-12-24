#import "ExperimentalOTA.h"
#import "OTAWizardModel.h"
#import "ExperimentalOTAFlash.h"
#import "InstallerMark.h"
#import "TIOLanguage.h"
#import <CoreFoundation/CoreFoundation.h>
#include <assert.h>

static NSDictionary *Changed(NSDictionary *base, NSString *section, NSString *key, id value) {
    NSMutableDictionary *inputs = [base mutableCopy];
    NSMutableDictionary *part = [inputs[section] mutableCopy];
    if (value) part[key] = value; else [part removeObjectForKey:key];
    inputs[section] = part;
    return inputs;
}

static void CheckFixtures(void) {
    NSArray<NSString *> *names = @[@"unavailable",@"missing-key",@"auto-on",@"ready-download",
        @"download-open",@"stale-version",@"ready-authorize",@"authorized",@"installing",@"failed",@"full-directory",@"installer-read",@"installer-b",
        @"look-check",@"look-previous",@"look-busy"];
    NSArray<NSNumber *> *phases = @[@0,@1,@1,@1,@1,@1,@1,@2,@3,@4,@1,@1,@1,@1,@1,@1];
    NSArray<NSNumber *> *steps = @[@0,@1,@1,@2,@2,@3,@3,@3,@3,@3,@2,@3,@3,@3,@3,@3]; // 0 means no step assertion.
    NSArray<NSNumber *> *download = @[@NO,@YES,@YES,@YES,@YES,@YES,@YES,@NO,@NO,@NO,@YES,@YES,@YES,@YES,@YES,@YES];
    NSArray<NSNumber *> *continueFromCheck = @[@NO,@NO,@NO,@YES,@YES,@YES,@YES,@NO,@NO,@NO,@YES,@YES,@YES,@YES,@YES,@YES];
    NSArray<NSNumber *> *authorize = @[@NO,@NO,@NO,@NO,@NO,@NO,@YES,@NO,@NO,@NO,@NO,@NO,@NO,@NO,@NO,@NO];
    NSArray<NSString *> *hubKeys = @[@"ota.hub.unavailable",@"ota.hub.ready",@"ota.hub.ready",
        @"ota.hub.ready",@"ota.hub.download",@"ota.hub.ready",@"ota.hub.ready",
        @"ota.hub.authorized",@"ota.hub.installing",@"ota.hub.failed",@"ota.hub.ready",@"ota.hub.ready",@"ota.hub.ready",@"ota.hub.ready",@"ota.hub.ready",@"ota.hub.ready"];
    assert([TIOOTAWizardFixtureNames() isEqualToArray:names]);
    for (NSUInteger i = 0; i < names.count; i++) {
        NSDictionary *inputs = TIOOTAWizardFixture(names[i]);
        NSDictionary *snapshot = TIOOTAWizardSnapshot(inputs);
        assert([snapshot[@"phase"] isEqual:phases[i]]);
        if ([steps[i] integerValue]) assert([snapshot[@"suggestedStep"] isEqual:steps[i]]);
        assert([snapshot[@"canDownload"] isEqual:download[i]]);
        assert([snapshot[@"canContinueFromCheck"] isEqual:continueFromCheck[i]]);
        assert([snapshot[@"canAuthorize"] isEqual:authorize[i]]);
        assert([TIOOTAWizardHubStatusKey(snapshot) isEqualToString:hubKeys[i]]);
        assert([snapshot[@"stage"] isEqual:inputs[@"flash"][@"stage"]]);
        assert([snapshot[@"validatedSlices"] isEqual:inputs[@"flash"][@"validatedSlices"]]);
        assert([snapshot[@"failure"] isEqual:inputs[@"flash"][@"failure"]]);
    }
    assert(![TIOOTAWizardSnapshot(TIOOTAWizardFixture(@"missing-key"))[@"autoUpdateFixable"] boolValue]);
    assert([TIOOTAWizardSnapshot(TIOOTAWizardFixture(@"auto-on"))[@"autoUpdateFixable"] boolValue]);
    NSDictionary *open = TIOOTAWizardSnapshot(TIOOTAWizardFixture(@"download-open"));
    assert([open[@"downloadArmed"] boolValue] && [open[@"downloadSecondsLeft"] integerValue] == 600);
    NSDictionary *stale = TIOOTAWizardSnapshot(TIOOTAWizardFixture(@"stale-version"));
    assert([stale[@"version"] integerValue] == TIOOTACheckAction && !stale[@"versionAge"] && !stale[@"versionSecondsLeft"]);
    NSDictionary *ready = TIOOTAWizardSnapshot(TIOOTAWizardFixture(@"ready-authorize"));
    assert([ready[@"version"] integerValue] == TIOOTACheckOK && !ready[@"versionAge"]);
    assert([TIOOTAWizardSnapshot(TIOOTAWizardFixture(@"installing"))[@"validatedSlices"] integerValue] == 120);
    assert([TIOOTAWizardSnapshot(TIOOTAWizardFixture(@"failed"))[@"failure"] isEqualToString:@"unexpected slice"]);
    assert(TIOOTAWizardFixture(@"no-such-fixture").count == 0);
}

static void CheckAutoUpdate(void) {
    NSString *key = @"flutter.fixture_ota_firmware_auto_update";
    NSString *other = @"flutter.other_ota_firmware_auto_update";
    NSArray<NSDictionary *> *cases = @[@{}, @{key:@"true"}, @{key:@"false"},
        @{key:(__bridge id)kCFBooleanTrue}, @{key:(__bridge id)kCFBooleanFalse},
        @{key:@0}, @{key:@1}, @{key:@"false",other:@"false"},
        @{key:@"false",other:@"true"}, @{@"unrelated":@"true"}];
    NSArray<NSNumber *> *expectedStates = @[@0,@1,@2,@1,@2,@1,@1,@2,@1,@0];
    NSArray<NSNumber *> *expectedCounts = @[@0,@1,@1,@1,@1,@1,@1,@2,@2,@0];
    for (NSUInteger i = 0; i < cases.count; i++) {
        NSDictionary *prefs = cases[i];
        TIOAutoUpdateState state = TIOOTAAutoUpdateState(prefs);
        assert(state == [expectedStates[i] integerValue]);
        assert(TIOOTAAutoUpdateKeyCount(prefs) == [expectedCounts[i] unsignedIntegerValue]);
        assert((state == TIOAutoUpdateOff) == TIOOTAAutoUpdateDisabled(prefs));
        assert(TIOOTAAutoUpdateFixable(prefs) == (i == 1 || i == 3));
    }
    assert(CFGetTypeID((__bridge CFTypeRef)@0) != CFBooleanGetTypeID());
    assert(CFGetTypeID((__bridge CFTypeRef)@1) != CFBooleanGetTypeID());
}

static void CheckGateMismatchesAndBoundaries(void) {
    NSDictionary *base = TIOOTAWizardFixture(@"ready-authorize");
    // The version check follows the gate's recentTargetVersionRead bit alone; an age, if any, means nothing.
    NSDictionary *snapshot = TIOOTAWizardSnapshot(Changed(base, @"flash", @"versionReadAge", @100000));
    assert([snapshot[@"version"] integerValue] == TIOOTACheckOK && [snapshot[@"canAuthorize"] boolValue]);
    NSDictionary *stale = Changed(base, @"flash", @"recentTargetVersionRead", @NO);
    snapshot = TIOOTAWizardSnapshot(stale);
    assert([snapshot[@"version"] integerValue] == TIOOTACheckAction);
    assert(![snapshot[@"canAuthorize"] boolValue]);

    // The preference snapshot wins over a stale summary bit in flash status.
    NSMutableDictionary *missing = [TIOOTAWizardFixture(@"missing-key") mutableCopy];
    missing[@"flash"] = Changed(@{@"flash":missing[@"flash"]}, @"flash", @"automaticUpdateDisabled", @YES)[@"flash"];
    snapshot = TIOOTAWizardSnapshot(missing);
    assert([snapshot[@"autoUpdate"] integerValue] == TIOOTACheckAction);
    assert(![snapshot[@"canAuthorize"] boolValue]);

    snapshot = TIOOTAWizardSnapshot(Changed(base, @"feed", @"healthPassed", @NO));
    assert([snapshot[@"source"] integerValue] == TIOOTACheckPending && ![snapshot[@"canDownload"] boolValue]);
    // Failed once, it is being repeated; failed again, the page says what to do. Nothing goes on either way, and a pass clears it. During an
    // install the page never says to reopen the app.
    for (NSNumber *failures in @[@0, @1, @2, @7]) {
        NSMutableDictionary *failing = [base mutableCopy], *feed = [base[@"feed"] mutableCopy];
        feed[@"healthPassed"] = @NO; feed[@"healthFailures"] = failures; failing[@"feed"] = feed;
        BOOL told = failures.integerValue >= 2;
        snapshot = TIOOTAWizardSnapshot(failing);
        assert([snapshot[@"source"] integerValue] == (told ? TIOOTACheckFail : TIOOTACheckPending));
        assert(![snapshot[@"canDownload"] boolValue] && ![snapshot[@"canContinueFromCheck"] boolValue] && ![snapshot[@"canAuthorize"] boolValue]);
        for (NSNumber *stage in @[@1, @2, @3]) {
            snapshot = TIOOTAWizardSnapshot(Changed(failing, @"flash", @"stage", stage));
            assert([snapshot[@"source"] integerValue] == (told && stage.integerValue == 3 ? TIOOTACheckFail : TIOOTACheckPending));
        }
        feed[@"healthPassed"] = @YES; failing[@"feed"] = feed;
        assert([TIOOTAWizardSnapshot(failing)[@"source"] integerValue] == TIOOTACheckOK);
    }
    snapshot = TIOOTAWizardSnapshot(Changed(base, @"feed", @"running", @NO));
    assert([snapshot[@"source"] integerValue] == TIOOTACheckFail && ![snapshot[@"canDownload"] boolValue]);
    snapshot = TIOOTAWizardSnapshot(Changed(base, @"guard", @"transportHookReady", @NO));
    assert([snapshot[@"protect"] integerValue] == TIOOTACheckFail && ![snapshot[@"canDownload"] boolValue]);
    NSMutableDictionary *inputs = [base mutableCopy];
    inputs[@"packageOK"] = @NO;
    snapshot = TIOOTAWizardSnapshot(inputs);
    assert([snapshot[@"package"] integerValue] == TIOOTACheckFail && ![snapshot[@"canDownload"] boolValue]);
    [inputs removeObjectForKey:@"packageOK"];
    snapshot = TIOOTAWizardSnapshot(inputs);
    assert([snapshot[@"package"] integerValue] == TIOOTACheckPending && ![snapshot[@"canDownload"] boolValue]);
    inputs = [base mutableCopy];
    inputs[@"directoryOK"] = @NO;
    snapshot = TIOOTAWizardSnapshot(inputs);
    assert([snapshot[@"directory"] integerValue] == TIOOTACheckFail && ![snapshot[@"canAuthorize"] boolValue]);
    [inputs removeObjectForKey:@"directoryOK"];
    snapshot = TIOOTAWizardSnapshot(inputs);
    assert([snapshot[@"directory"] integerValue] == TIOOTACheckPending && [snapshot[@"suggestedStep"] integerValue] == 2);
    for (NSInteger stage = 1; stage <= 3; stage++) {
        snapshot = TIOOTAWizardSnapshot(Changed(base, @"flash", @"stage", @(stage)));
        assert(![snapshot[@"canDownload"] boolValue] && ![snapshot[@"canAuthorize"] boolValue]);
        assert([snapshot[@"suggestedStep"] integerValue] == 3);
    }
}

static void CheckButtons(NSDictionary *snapshot, NSString *primary, NSString *action, BOOL enabled, NSString *secondary, NSString *secondaryAction) {
    NSDictionary *b = TIOOTAWizardDownloadButtons(snapshot);
    assert([b[@"primary"] isEqualToString:primary] && [b[@"primaryAction"] isEqualToString:action]);
    assert([b[@"primaryEnabled"] boolValue] == enabled);
    assert(secondary ? [b[@"secondary"] isEqualToString:secondary] : b[@"secondary"] == nil);
    assert(secondaryAction ? [b[@"secondaryAction"] isEqualToString:secondaryAction] : b[@"secondaryAction"] == nil);
}

// Step 2 on and off the full host. Off it (the model's plain case) a stock OTA folder already on disk skips the
// download step (the stock page installs from disk). On the full host the stock page offers an update only while
// the download window is open, so a leftover folder must not skip step 2 or hide "Open download".
static void CheckDownloadStep(void) {
    // Not the full host: unchanged.
    NSDictionary *ready = TIOOTAWizardFixture(@"ready-authorize");
    NSDictionary *snapshot = TIOOTAWizardSnapshot(ready);
    assert(![snapshot[@"downloadRequired"] boolValue] && [snapshot[@"suggestedStep"] integerValue] == 3);
    CheckButtons(snapshot, @"ota.continue", @"continue", YES, nil, nil);
    CheckButtons(TIOOTAWizardSnapshot(Changed(ready, @"feed", @"armed", @YES)), @"ota.continue", @"continue", YES, @"ota.download.stop", @"stop");
    CheckButtons(TIOOTAWizardSnapshot(TIOOTAWizardFixture(@"ready-download")), @"ota.download.open", @"open", YES, nil, nil);
    CheckButtons(TIOOTAWizardSnapshot(TIOOTAWizardFixture(@"download-open")), @"common.goRayNeo", @"leave", YES, @"ota.download.stop", @"stop");
    NSMutableDictionary *noPackage = [TIOOTAWizardFixture(@"ready-download") mutableCopy];
    noPackage[@"packageOK"] = @NO;
    CheckButtons(TIOOTAWizardSnapshot(noPackage), @"ota.download.open", @"open", NO, nil, nil);

    // Full host, directory present: stay on step 2 with "Open download" primary; authorization is not held back.
    NSDictionary *full = Changed(ready, @"flash", @"fullHost", @YES);
    snapshot = TIOOTAWizardSnapshot(full);
    assert([snapshot[@"downloadRequired"] boolValue] && [snapshot[@"directory"] integerValue] == TIOOTACheckOK);
    assert([snapshot[@"suggestedStep"] integerValue] == 2 && [snapshot[@"canAuthorize"] boolValue]);
    CheckButtons(snapshot, @"ota.download.open", @"open", YES, @"ota.continue", @"continue");
    CheckButtons(TIOOTAWizardSnapshot(TIOOTAWizardFixture(@"full-directory")), @"ota.download.open", @"open", YES, @"ota.continue", @"continue");
    // Window open: the existing leave / stop pair, with or without the folder.
    CheckButtons(TIOOTAWizardSnapshot(Changed(full, @"feed", @"armed", @YES)), @"common.goRayNeo", @"leave", YES, @"ota.download.stop", @"stop");
    NSMutableDictionary *noDirectory = [Changed(full, @"feed", @"armed", @YES) mutableCopy];
    [noDirectory removeObjectForKey:@"directoryOK"];
    CheckButtons(TIOOTAWizardSnapshot(noDirectory), @"common.goRayNeo", @"leave", YES, @"ota.download.stop", @"stop");
    // No folder and window closed: "Open download" alone, enabled per canDownload.
    noDirectory = [full mutableCopy];
    noDirectory[@"directoryOK"] = @NO;
    snapshot = TIOOTAWizardSnapshot(noDirectory);
    assert([snapshot[@"suggestedStep"] integerValue] == 2);
    CheckButtons(snapshot, @"ota.download.open", @"open", YES, nil, nil);
    NSMutableDictionary *fullNoPackage = [full mutableCopy];
    fullNoPackage[@"packageOK"] = @NO;
    snapshot = TIOOTAWizardSnapshot(fullNoPackage);
    assert([snapshot[@"suggestedStep"] integerValue] == 1);
    CheckButtons(snapshot, @"ota.download.open", @"open", NO, @"ota.continue", @"continue");
    // Failed checks still land on step 1; a started flash still lands on step 3.
    NSMutableDictionary *autoOn = [full mutableCopy];
    autoOn[@"prefs"] = @{@"flutter.fixture_ota_firmware_auto_update":(__bridge id)kCFBooleanTrue};
    assert([TIOOTAWizardSnapshot(autoOn)[@"suggestedStep"] integerValue] == 1);
    for (NSInteger stage = 1; stage <= 3; stage++)
        assert([TIOOTAWizardSnapshot(Changed(full, @"flash", @"stage", @(stage)))[@"suggestedStep"] integerValue] == 3);
}

// Full host: no step beyond the shared checks. Authorization needs the same checks on and off it, and the
// snapshot carries no arm state.
static void CheckFullHost(void) {
    NSDictionary *base = TIOOTAWizardFixture(@"ready-authorize");
    NSDictionary *full = Changed(base, @"flash", @"fullHost", @YES);
    for (NSDictionary *inputs in @[base, full]) {
        NSDictionary *snapshot = TIOOTAWizardSnapshot(inputs);
        assert([snapshot[@"canAuthorize"] boolValue] && !snapshot[@"arm"] && !snapshot[@"armRequired"] && !snapshot[@"armed"]);
        assert([TIOOTAWizardHubStatusKey(snapshot) isEqualToString:@"ota.hub.ready"]);
        assert([TIOOTAWizardHubStatusKey(TIOOTAWizardSnapshot(Changed(inputs, @"feed", @"armed", @YES))) isEqualToString:@"ota.hub.download"]);
        assert(![TIOOTAWizardSnapshot(Changed(inputs, @"flash", @"recentTargetVersionRead", @NO))[@"canAuthorize"] boolValue]);
        NSMutableDictionary *autoOn = [inputs mutableCopy];
        autoOn[@"prefs"] = @{@"flutter.fixture_ota_firmware_auto_update":(__bridge id)kCFBooleanTrue};
        assert(![TIOOTAWizardSnapshot(autoOn)[@"canAuthorize"] boolValue]);
    }
    // A stale arm bit left in a status dictionary changes nothing.
    assert([TIOOTAWizardSnapshot(Changed(full, @"flash", @"armed", @NO))[@"canAuthorize"] boolValue]);
}

// The stops in the wizard: an unknown host and an unrecognised update request hold every step; a foreign package
// from the last check is shown with its message but leaves the actions to check again; no stop, nothing changes.
static void CheckStops(void) {
    NSDictionary *base = TIOOTAWizardFixture(@"ready-authorize");
    NSDictionary *clear = TIOOTAWizardSnapshot(base);
    assert([clear[@"stop"] integerValue] == TIOOTACheckOK && [clear[@"stopKinds"] count] == 0 && [clear[@"stopMessage"] isEqual:@""] && [clear[@"canAuthorize"] boolValue]);
    assert([TIOOTAWizardSnapshot(Changed(base, @"flash", @"knownHost", @YES))[@"canAuthorize"] boolValue]);
    assert([TIOOTAWizardSnapshot(Changed(base, @"feed", @"foreignRequests", @0))[@"canAuthorize"] boolValue]);
    for (NSDictionary *inputs in @[Changed(base, @"flash", @"knownHost", @NO), Changed(base, @"feed", @"foreignRequests", @2)]) {
        NSDictionary *s = TIOOTAWizardSnapshot(inputs);
        assert([s[@"stop"] integerValue] == TIOOTACheckFail && [s[@"stopKinds"] count] == 1);
        assert(![s[@"canDownload"] boolValue] && ![s[@"canContinueFromCheck"] boolValue] && ![s[@"canAuthorize"] boolValue] && [s[@"suggestedStep"] integerValue] == 1);
    }
    NSDictionary *package = @{@"stop":@"package", @"names":@[@"Strix_OS_1.0.8.1"], @"message":@"m"};
    NSDictionary *s = TIOOTAWizardSnapshot(Changed(base, @"flash", @"stops", @[package]));
    assert([s[@"stop"] integerValue] == TIOOTACheckFail && [s[@"stopKinds"] isEqual:@[@"package"]] && [s[@"stopMessage"] isEqual:@"m"] && [s[@"canAuthorize"] boolValue]);
    s = TIOOTAWizardSnapshot(Changed(Changed(base, @"flash", @"stops", @[package]), @"flash", @"knownHost", @NO));
    assert([s[@"stopKinds"] isEqual:(@[@"host", @"package"])] && ![s[@"canAuthorize"] boolValue]);
    assert([TIOOTAWizardSnapshot(Changed(base, @"flash", @"stops", @"junk"))[@"stop"] integerValue] == TIOOTACheckOK);
}

// A stop that lasts is named on step 1 with its reason: the app version by its own text, an unrecognised request by its
// count and the names of its fields. No value of the request gets there, not even when the record carries one.
static void CheckLastingStops(void) {
    NSDictionary *base = TIOOTAWizardFixture(@"ready-authorize");
    NSDictionary *s = TIOOTAWizardSnapshot(base);
    assert([s[@"lastingStops"] isEqual:@[]] && !TIOOTAWizardLastingStopText(s, @"host") && !TIOOTAWizardLastingStopText(s, @"request"));
    // A foreign package does not last: opening the download looks again.
    s = TIOOTAWizardSnapshot(Changed(base, @"flash", @"stops", @[@{@"stop":@"package", @"message":@"m"}]));
    assert([s[@"lastingStops"] isEqual:@[]]);
    NSDictionary *unknown = Changed(base, @"flash", @"knownHost", @NO);
    s = TIOOTAWizardSnapshot(unknown);
    assert([s[@"lastingStops"] isEqual:(@[@{@"stop":@"host"}])] && [TIOOTAWizardLastingStopText(s, @"host") isEqual:TIOText(@"ota.stop.host")] && !TIOOTAWizardLastingStopText(s, @"request"));
    NSDictionary *last = @{@"kind":@"unknown", @"route":@"query-b", @"fieldNames":@[@"sn", @"cu", @"sn", @7, @""], @"fields":@[@{@"name":@"sn", @"value":@"SECRET-1"}], @"sn":@"SECRET-2"};
    NSDictionary *request = Changed(Changed(unknown, @"feed", @"foreignRequests", @3), @"feed", @"lastForeignRequest", last);
    s = TIOOTAWizardSnapshot(request);
    assert([s[@"lastingStops"] isEqual:(@[@{@"stop":@"host"}, @{@"stop":@"request", @"count":@3, @"fieldNames":@[@"sn", @"cu", @"sn"]}])]);
    NSString *text = TIOOTAWizardLastingStopText(s, @"request");
    NSString *reason = [NSString stringWithFormat:TIOText(@"ota.stop.request"), 3UL], *fields = [NSString stringWithFormat:TIOText(@"ota.stop.request.fields"), @"sn, cu, sn"];
    assert([text hasPrefix:reason] && [text hasSuffix:fields]);
    assert(![s.description containsString:@"SECRET"] && ![text containsString:@"SECRET"]);
    // A field the feed doesn't know by name reads as that, in the page's language, never as the feed's own word for it.
    s = TIOOTAWizardSnapshot(Changed(request, @"feed", @"lastForeignRequest", @{@"fieldNames":@[@"sn", @"unknown field"]}));
    fields = [NSString stringWithFormat:TIOText(@"ota.stop.request.fields"), [@"sn, " stringByAppendingString:TIOText(@"ota.stop.request.unknownField")]];
    assert([TIOOTAWizardLastingStopText(s, @"request") hasSuffix:fields] && ![TIOText(@"ota.stop.request.unknownField") isEqual:@"ota.stop.request.unknownField"]);
    NSMutableArray *many = [NSMutableArray array]; for (int i = 0; i < 40; i++) [many addObject:[NSString stringWithFormat:@"f%d", i]];   // the first 32 are shown
    s = TIOOTAWizardSnapshot(Changed(request, @"feed", @"lastForeignRequest", @{@"fieldNames":many}));
    assert([[s[@"lastingStops"] lastObject][@"fieldNames"] isEqual:[many subarrayWithRange:NSMakeRange(0, 32)]]);
    for (id junk in @[@"sn=SECRET-3", @{}, @{@"fieldNames":@"sn=SECRET-3"}, @{@"fieldNames":@[]}]) {
        s = TIOOTAWizardSnapshot(Changed(request, @"feed", @"lastForeignRequest", junk));
        text = TIOOTAWizardLastingStopText(s, @"request");
        assert([text hasSuffix:TIOText(@"ota.stop.request.noFields")] && ![text containsString:@"SECRET"] && ![s.description containsString:@"SECRET"]);
    }
    for (NSInteger stage = 0; stage <= 3; stage++)
        assert([TIOOTAWizardSnapshot(Changed(request, @"flash", @"stage", @(stage)))[@"lastingStops"] count] == (NSUInteger)(stage == 1 || stage == 2 ? 0 : 2));
}

// "Start recording at launch": shown only when the inputs have it (a wire-log build), asks for the user while it is off,
// and changes no step or button either way.
static void CheckRecordAtLaunch(void) {
    for (NSString *name in TIOOTAWizardFixtureNames()) {
        NSDictionary *base = TIOOTAWizardFixture(name), *plain = TIOOTAWizardSnapshot(base);
        assert(!plain[@"recordAtLaunch"] && !plain[@"recordAtLaunchListed"]);
        for (id value in @[@YES, @NO, @"junk", NSNull.null]) {
            NSMutableDictionary *inputs = [base mutableCopy]; inputs[@"recordAtLaunch"] = value;
            NSMutableDictionary *s = [TIOOTAWizardSnapshot(inputs) mutableCopy]; BOOL on = [value isEqual:@YES];
            assert([s[@"recordAtLaunch"] integerValue] == (on ? TIOOTACheckOK : TIOOTACheckAction) && [s[@"recordAtLaunchListed"] boolValue] == !on);
            [s removeObjectsForKeys:@[@"recordAtLaunch", @"recordAtLaunchListed"]];
            assert([s isEqual:plain]);
        }
    }
}

// After an install RayNeo stays open until the glasses have reconnected.
static void CheckRestartText(void) {
    for (NSString *language in @[TIOLangEnglish,TIOLangChinese]) {
        BOOL en=[language isEqual:TIOLangEnglish];
        assert([TIOTextForLanguage(@"ota.install.after", language) isEqualToString:en?@"When the glasses restart, leave RayNeo open until they have reconnected. Then close RayNeo completely, open it again and tap Refresh status once in Glasses runtime.":@"眼镜重启后，请保持 RayNeo 打开，直到眼镜重新连接。然后完全关闭并重新打开 RayNeo，并在“眼镜运行状态”中轻点一次“刷新状态”。"]);
        assert([TIOTextForLanguage(@"ota.install.confirm.message", language) containsString:@"80"]);
    }
}

// An authorization of stock 1.0.7.22 that ended unused: the page opens on step 3, where the reason stands, and only there and then.
static void CheckRevoked(void) {
    NSDictionary *ready = Changed(Changed(TIOOTAWizardFixture(@"installer-read"), @"flash", @"fullHost", @YES), @"feed", @"foreignRequests", @0);
    NSString *why = TIOText(@"ota.installer.dropped"), *again = TIOText(@"ota.install.again");
    NSDictionary *(^at)(NSDictionary *, TIOInstallerStand) = ^(NSDictionary *in, TIOInstallerStand stand) {
        NSMutableDictionary *m = [in mutableCopy]; m[@"installer"] = @{@"stand":@(stand)}; return TIOOTAWizardSnapshot(m); };
    NSDictionary *ended = Changed(ready, @"flash", @"revoked", why), *s = at(ended, TIOInstallerStandNotRead);
    assert([s[@"suggestedStep"] integerValue] == 3 && [s[@"installText"] isEqual:why] && ![s[@"canAuthorize"] boolValue]);
    for (NSNumber *stand in @[@(TIOInstallerStandReading), @(TIOInstallerStandNotKnown), @(TIOInstallerStandB), @(TIOInstallerStandUnclear)])
        assert([at(ended, stand.integerValue)[@"installText"] isEqual:why]);
    // A is read again: the row no longer asks for a reading, and nothing is authorized by it.
    s = at(ended, TIOInstallerStandA); assert([s[@"suggestedStep"] integerValue] == 3 && [s[@"installText"] isEqual:again] && [s[@"stage"] integerValue] == 0);
    // The second time the reason says not to authorize again, so it stays with A read too. The button is as before.
    NSString *twice = TIOText(@"ota.installer.droppedAgain"); s = at(Changed(Changed(ready, @"flash", @"revoked", twice), @"flash", @"revokedKind", @"again"), TIOInstallerStandA);
    assert([s[@"installText"] isEqual:twice] && [s[@"suggestedStep"] integerValue] == 3 && [s[@"canAuthorize"] boolValue]);
    // The 15 minutes are over: that reason stays until the next authorization and says itself what to do, also for a package that waits for no reading.
    NSString *over = TIOText(@"ota.install.expired");
    for (NSNumber *needed in @[@YES, @NO]) {
        s = at(Changed(Changed(Changed(ready, @"flash", @"revoked", over), @"flash", @"revokedKind", @"expired"), @"flash", @"installerCheck", needed), TIOInstallerStandA);
        assert([s[@"installText"] isEqual:over] && [s[@"suggestedStep"] integerValue] == 3 && [s[@"canAuthorize"] boolValue]);
    }
    // Glasses on 1.0.7.22 wait for no installer reading: the reason stands until their version is read again, then what is left to do.
    NSDictionary *gone = Changed(Changed(Changed(ready, @"flash", @"revoked", TIOText(@"ota.version.dropped")), @"flash", @"revokedKind", @"version"), @"flash", @"installerCheck", @NO);
    s = at(Changed(gone, @"flash", @"recentTargetVersionRead", @NO), TIOInstallerStandNotRead);
    assert([s[@"installText"] isEqual:TIOText(@"ota.version.dropped")] && [s[@"suggestedStep"] integerValue] == 3 && ![s[@"canAuthorize"] boolValue]);
    s = at(gone, TIOInstallerStandNotRead); assert([s[@"installText"] isEqual:again] && [s[@"canAuthorize"] boolValue]);
    // Bluetooth LE isn't up yet: said where the button is, which stays. Not over the reasons that stay, and not while something else is missing.
    NSDictionary *early = Changed(ready, @"flash", @"waitsForBluetooth", @YES); NSString *waits = TIOText(@"ota.install.waits");
    s = at(early, TIOInstallerStandA); assert([s[@"installText"] isEqual:waits] && [s[@"canAuthorize"] boolValue]);
    assert([at(early, TIOInstallerStandNotRead)[@"installText"] isEqual:@""] && [at(Changed(early, @"flash", @"revoked", why), TIOInstallerStandA)[@"installText"] isEqual:waits]);
    assert([at(Changed(Changed(early, @"flash", @"revoked", twice), @"flash", @"revokedKind", @"again"), TIOInstallerStandA)[@"installText"] isEqual:twice]);
    // It opens nothing: apart from the step and the texts the snapshot is the one without a reason, for every answer of the reading.
    for (NSInteger stand = TIOInstallerStandNotRead; stand <= TIOInstallerStandNoCapability; stand++) {
        NSMutableDictionary *with = [at(ended, stand) mutableCopy], *without = [at(ready, stand) mutableCopy];
        assert([without[@"suggestedStep"] integerValue] == 2 && [without[@"installText"] isEqual:@""]);
        for (NSString *k in @[@"suggestedStep", @"installText", @"revoked"]) { [with removeObjectForKey:k]; [without removeObjectForKey:k]; }
        assert([with isEqual:without]);
    }
    s = at(Changed(ended, @"flash", @"recentTargetVersionRead", @NO), TIOInstallerStandA); assert([s[@"installText"] isEqual:@""] && ![s[@"canAuthorize"] boolValue]);   // the version row says what is missing
    // RayNeo was restarted in the middle of a transfer: nothing is authorized and no reason is recorded, so step 2 as ever and no word about it.
    for (id none in @[@"", @7, NSNull.null]) { s = at(Changed(Changed(ready, @"flash", @"revoked", none), @"flash", @"failure", @"x"), TIOInstallerStandNotRead); assert([s[@"suggestedStep"] integerValue] == 2 && [s[@"installText"] isEqual:@""]); }
    // Not before the download is complete, not with an open check of step 1, and not while or after a transfer runs.
    NSMutableDictionary *m = [ended mutableCopy]; m[@"directoryOK"] = @NO; assert([at(m, TIOInstallerStandNotRead)[@"suggestedStep"] integerValue] == 2);
    [m removeObjectForKey:@"directoryOK"]; assert([at(m, TIOInstallerStandNotRead)[@"suggestedStep"] integerValue] == 2);
    m = [ended mutableCopy]; m[@"prefs"] = @{}; assert([at(m, TIOInstallerStandNotRead)[@"suggestedStep"] integerValue] == 1);
    for (NSInteger stage = 1; stage <= 3; stage++) assert([at(Changed(ended, @"flash", @"stage", @(stage)), TIOInstallerStandNotRead)[@"installText"] isEqual:@""]);
    // The reason of an update request that nobody here knows stays, and holds the page at step 1.
    s = at(Changed(ended, @"feed", @"foreignRequests", @1), TIOInstallerStandA); assert([s[@"suggestedStep"] integerValue] == 1 && [s[@"installText"] isEqual:why]);
    // A package that waits for no reading has no row above to read in: as before.
    s = TIOOTAWizardSnapshot(Changed(ended, @"flash", @"installerCheck", @NO)); assert([s[@"suggestedStep"] integerValue] == 2 && ![s[@"installText"] isEqual:why]);
}

// Glasses on the version that would be installed: the version check fails before an install, and passes once one has run.
static void CheckAlready(void) {
    NSDictionary *ready = TIOOTAWizardFixture(@"ready-authorize"), *on = Changed(ready, @"flash", @"alreadyRuns", @"Strix OS 1.0.7.22"), *s = TIOOTAWizardSnapshot(on);
    assert([TIOOTAWizardSnapshot(ready)[@"canAuthorize"] boolValue] && [TIOOTAWizardSnapshot(ready)[@"alreadyRuns"] isEqual:@""]);
    assert([s[@"alreadyRuns"] isEqual:@"Strix OS 1.0.7.22"] && [s[@"version"] integerValue] == TIOOTACheckFail && ![s[@"canAuthorize"] boolValue]);   // also beside a version read that counts
    assert([TIOOTAWizardSnapshot(Changed(on, @"flash", @"stage", @2))[@"version"] integerValue] == TIOOTACheckOK);
}

// A version was read, but the chosen package doesn't take it: the row says so, and whether another one does. Words only: nothing else moves.
static void CheckRefusedVersion(void) {
    NSDictionary *ready = TIOOTAWizardFixture(@"ready-authorize"), *unread = Changed(ready, @"flash", @"recentTargetVersionRead", @NO);
    NSDictionary *plain = TIOOTAWizardSnapshot(unread);
    assert([TIOOTAWizardSnapshot(ready)[@"versionText"] isEqual:@""] && [plain[@"versionText"] isEqual:@""]);   // none reported
    NSDictionary *(^with)(NSDictionary *, id, id) = ^NSDictionary *(NSDictionary *in, id version, id another) { return Changed(Changed(in, @"flash", @"refusedVersion", version), @"flash", @"refusedFitsAnother", another); };
    NSString *old = @"Strix OS 1.0.6.11", *new = @"Strix OS 1.0.8.22";
    NSDictionary *fits = TIOOTAWizardSnapshot(with(unread, old, @YES)), *none = TIOOTAWizardSnapshot(with(unread, new, @NO));
    NSString *pick = [NSString stringWithFormat:TIOText(@"ota.version.otherPackage"), old], *nothing = [NSString stringWithFormat:TIOText(@"ota.version.noPackage"), new];
    assert([fits[@"versionText"] isEqual:pick] && [none[@"versionText"] isEqual:nothing]);
    assert([TIOTextForLanguage(@"ota.version.otherPackage", TIOLangEnglish) isEqual:@"Last read: %@. This package doesn't take that version. Pick another package in step 1, or read it again."]);
    assert([TIOTextForLanguage(@"ota.version.noPackage", TIOLangEnglish) isEqual:@"Last read: %@. No package here is for that version."]);
    for (NSDictionary *said in @[fits, none]) { NSMutableDictionary *s = [said mutableCopy]; s[@"versionText"] = @""; assert([s isEqual:plain] && ![s[@"canAuthorize"] boolValue]); }
    // In the package's list, but the glasses have not confirmed their last update: another package would not help, so the row says to wait.
    NSString *same = @"Strix OS 1.0.7.22";
    NSDictionary *(^waits)(NSDictionary *, id) = ^NSDictionary *(NSDictionary *in, id version) { return Changed(with(in, @"", @YES), @"flash", @"unconfirmedVersion", version); };
    NSMutableDictionary *waiting = [TIOOTAWizardSnapshot(waits(unread, same)) mutableCopy];
    NSString *wait = [NSString stringWithFormat:TIOText(@"ota.version.unconfirmed"), same]; assert([waiting[@"versionText"] isEqual:wait] && ![waiting[@"canAuthorize"] boolValue]);
    waiting[@"versionText"] = @""; assert([waiting isEqual:plain]);
    assert([TIOTextForLanguage(@"ota.version.unconfirmed", TIOLangEnglish) isEqual:@"Last read: %@. The glasses haven't confirmed their last update yet. Wait a few minutes, then read it again."]);
    for (id odd in @[@"", NSNull.null, @7, [@"" stringByPaddingToLength:41 withString:@"9" startingAtIndex:0]]) assert([TIOOTAWizardSnapshot(waits(unread, odd))[@"versionText"] isEqual:@""]);
    assert([TIOOTAWizardSnapshot(waits(ready, same))[@"versionText"] isEqual:@""] && [TIOOTAWizardSnapshot(waits(Changed(unread, @"flash", @"alreadyRuns", same), same))[@"versionText"] isEqual:@""]);
    for (NSInteger stage = 1; stage <= 3; stage++) assert([TIOOTAWizardSnapshot(waits(Changed(unread, @"flash", @"stage", @(stage)), same))[@"versionText"] isEqual:@""]);
    // Reported and in the package's list, but it doesn't count; not a version; the text for glasses that run it already comes first; and once
    // an install is authorized no other package can be picked.
    for (id odd in @[@"", NSNull.null, @7, [@"" stringByPaddingToLength:41 withString:@"9" startingAtIndex:0]]) assert([TIOOTAWizardSnapshot(with(unread, odd, @YES))[@"versionText"] isEqual:@""]);
    assert([TIOOTAWizardSnapshot(with(Changed(unread, @"flash", @"alreadyRuns", @"Strix OS 1.0.7.22"), old, @YES))[@"versionText"] isEqual:@""]);
    for (NSInteger stage = 1; stage <= 3; stage++) assert([TIOOTAWizardSnapshot(with(Changed(unread, @"flash", @"stage", @(stage)), old, @YES))[@"versionText"] isEqual:@""]);
}

// The line under the firmware choice goes by the release's entries.
static void CheckFolder(void) {
    NSDictionary *clean = @{@"readable":@YES, @"unexpected":@[], @"afterDownload":@YES, @"entries":@[]};
    for (NSString *name in TIOOTAWizardFixtureNames()) {
        NSMutableDictionary *in = [TIOOTAWizardFixture(name) mutableCopy]; NSDictionary *plain = TIOOTAWizardSnapshot(in); NSInteger stage = [plain[@"stage"] integerValue];
        assert([plain[@"folderText"] isEqual:@""]); in[@"folder"] = clean; assert([TIOOTAWizardSnapshot(in) isEqual:plain]);
        for (NSDictionary *folder in @[@{@"readable":@YES, @"unexpected":@[@"a.zip"]}, @{@"readable":@NO, @"unexpected":@[]}, @{}]) {   // reported, and nothing else moves
            in[@"folder"] = folder; NSMutableDictionary *s = [TIOOTAWizardSnapshot(in) mutableCopy]; NSString *text = s[@"folderText"];
            assert(stage ? !text.length : [folder[@"readable"] isEqual:@YES] ? [text containsString:@"a.zip"] : [text isEqual:TIOText(@"ota.folder.unreadable")]);
            s[@"folderText"] = @""; assert([s isEqual:plain]);
        }
    }
    NSDictionary *in = @{@"flash":@{@"stage":@0}, @"folder":@{@"readable":@YES, @"unexpected":@[@"1.zip", @"2.zip", @"3.zip", @"4.zip", @"5.zip", @"6.zip"]}};
    NSString *text = TIOOTAWizardSnapshot(in)[@"folderText"]; assert([text containsString:@"5.zip, …"] && ![text containsString:@"6.zip"]);
    // The log's note: how many, never which; Auto Update in a word, never the account in the preference's name.
    NSString *key = @"flutter.user_4711_ota_firmware_auto_update"; NSArray *entries = @[@{@"entry":@"<id>.zip", @"kind":@"file", @"bytes":@5, @"expected":@NO}];
    NSDictionary *facts = @{@"readable":@YES, @"afterDownload":@NO, @"unexpected":@[@"serial123.zip"], @"entries":entries};
    for (NSArray *row in @[@[@{key:@"false"}, @"off"], @[@{key:@"true"}, @"on"], @[@{}, @"not set"]]) {
        NSDictionary *note = TIOOTAFolderNote(facts, row[0]);
        assert([note isEqual:(@{@"readable":@YES, @"afterDownload":@NO, @"unexpected":@1, @"entries":entries, @"autoUpdate":row[1]})]);
        assert(![note.description containsString:@"4711"] && ![note.description containsString:@"serial123"]);
    }
}


static NSDictionary *Event(NSString *device, NSString *kind, NSString *word, BOOL tapped) {
    NSMutableDictionary *e = [@{@"device":device, @"kind":kind, @"tapped":@(tapped)} mutableCopy];
    if (word) e[@"look"] = word;
    return e;
}
static NSDictionary *Answer(NSDictionary *look, NSString *word, BOOL tapped) {
    return TIOOTAWizardLookNext(look, [word isEqual:@"blocked"] ? Event(@"A", word, nil, tapped) : Event(@"A", @"answer", word, tapped));
}
static NSDictionary *Do(NSDictionary *look, NSString *kind) { return TIOOTAWizardLookNext(look, Event(@"A", kind, nil, YES)); }
static NSString *Offered(NSDictionary *look) { return TIOOTAWizardLookView(look, NO)[@"goOn"]; }

// The look at the recovery backup, row by row: what it says, what it offers, and what may be authorized.
static void CheckLook(void) {
    NSString *check = @"ota.look.goOn", *anyway = @"ota.look.goOnAnyway", *wayOut = @"ota.look.wayOut", *risk = @"ota.look.risk";
    // The word, "Go on" after an automatic and after a tapped question ("" = not offered), settled without a choice, the texts.
    NSArray<NSArray *> *rows = @[
        @[@"verified", @"", @"", @YES, @[@"ota.look.verified"]],
        @[@"previous", anyway, anyway, @NO, @[@"ota.look.previous"]],
        @[@"incomplete", anyway, anyway, @NO, @[@"ota.look.incomplete", risk]],
        @[@"unknown", anyway, anyway, @NO, @[@"ota.look.unknown", risk]],
        @[@"running", @"", @"", @NO, @[@"ota.look.running"]],
        @[@"stalled", @"", @"", @NO, @[@"ota.look.running"]],
        @[@"blocked", check, @"", @NO, @[@"ota.look.blocked"]]];
    for (NSArray *row in rows) for (NSNumber *tapped in @[@NO, @YES]) {
        NSDictionary *look = Answer(nil, row[0], tapped.boolValue), *view = TIOOTAWizardLookView(look, NO);
        NSString *goOn = row[tapped.boolValue ? 2 : 1];
        BOOL stuck = tapped.boolValue && [row[0] isEqual:@"blocked"];
        assert([view[@"text"] isEqual:stuck ? [row[4] arrayByAddingObject:wayOut] : row[4]]);
        assert([(view[@"goOn"] ?: @"") isEqual:goOn] && [view[@"check"] isEqual:@"ota.look.again"] && [view[@"settled"] isEqual:row[3]]);
        assert((view[@"confirm"] != nil) == [goOn isEqual:check]);   // "Go on anyway" stands under its warning, so it asks nothing more
        assert(TIOOTAWizardLookSettled(look, @"A") == [row[3] boolValue] && !TIOOTAWizardLookSettled(look, @"B") && !TIOOTAWizardLookSettled(look, nil));
        // The user's choice counts where it was offered, and only there.
        look = Do(look, @"goOn");
        assert(TIOOTAWizardLookSettled(look, @"A") == ([row[3] boolValue] || goOn.length > 0) && !TIOOTAWizardLookSettled(look, @"B"));
    }
    // Nothing asked yet, and no answer, as from the original firmware: one more tap, after a question.
    for (NSDictionary *start in @[@{}, Do(nil, @"silent")]) {
        BOOL silent = start.count > 0; NSDictionary *view = TIOOTAWizardLookView(start, NO);
        assert([view[@"text"] isEqual:@[silent ? @"ota.look.silent" : @"ota.look.none"]] && [view[@"check"] isEqual:silent ? @"ota.look.again" : @"ota.look.check"]);
        assert([view[@"goOn"] isEqual:check] && [view[@"confirm"] isEqual:(@[@"ota.look.confirm.title", @"ota.look.confirm.message"])] && [view[@"settled"] isEqual:@NO]);
        view = TIOOTAWizardLookView(start, YES);   // glasses that answered before
        assert([view[@"confirm"] count] == 3 && [[view[@"confirm"] lastObject] isEqual:@"ota.look.confirm.known"] && [view[@"text"] isEqual:@[silent ? @"ota.look.silentKnown" : @"ota.look.none"]]);
    }
    assert(TIOOTAWizardLookSettled(Do(Do(nil, @"silent"), @"goOn"), @"A"));
    // "Not checked" is about no glasses yet, so the choice names them.
    NSDictionary *none = Do(nil, @"stale");
    assert([none[@"row"] isEqual:@"none"] && TIOOTAWizardLookSettled(Do(nil, @"goOn"), @"A") && !TIOOTAWizardLookSettled(Do(nil, @"goOn"), @"B") && TIOOTAWizardLookSettled(Do(none, @"goOn"), @"A") && TIOOTAWizardLookSettled(Do(Do(none, @"goOn"), @"silent"), @"A"));
    // An answer that no longer counts: not "not checked", and the same choice as there. Only running and stalled have taken "Go on" away
    // here, and after them the row has no way out either, only "Check again".
    for (NSString *word in @[@"verified", @"previous", @"incomplete", @"unknown", @"running", @"stalled", @"blocked", @"perfect"]) {
        NSDictionary *look = Do(Answer(nil, word, NO), @"stale"), *view = TIOOTAWizardLookView(look, NO);
        BOOL running = [word isEqual:@"running"] || [word isEqual:@"stalled"];
        assert([view[@"text"] isEqual:@[@"ota.look.stale"]] && [view[@"check"] isEqual:@"ota.look.again"]);
        assert([(view[@"goOn"] ?: @"") isEqual:running ? @"" : check] && !TIOOTAWizardLookSettled(look, @"A") && [Do(look, @"stale") isEqual:look]);
        assert(TIOOTAWizardLookSettled(Do(Do(look, @"goOn"), @"silent"), @"A") == !running);
    }
    assert([Do(Do(nil, @"silent"), @"stale")[@"row"] isEqual:@"silent"]);
    // The question didn't arrive: as "not checked", under its own text. It tells as little as no answer, so a choice outlives both.
    NSDictionary *lost = Do(nil, @"notDelivered"), *lostView = TIOOTAWizardLookView(lost, YES);
    assert([lostView[@"text"] isEqual:@[@"runtime.ask.notDelivered"]] && [lostView[@"goOn"] isEqual:check] && [lostView[@"check"] isEqual:@"ota.look.again"] && [lostView[@"settled"] isEqual:@NO]);
    assert([Do(lost, @"stale") isEqual:lost] && !Offered(Do(Answer(nil, @"running", NO), @"notDelivered")) && !TIOOTAWizardLookSettled(Do(Do(Answer(nil, @"previous", YES), @"goOn"), @"notDelivered"), @"A"));
    for (NSArray *pair in @[@[@"silent", @"notDelivered"], @[@"notDelivered", @"silent"]]) assert(TIOOTAWizardLookSettled(Do(Do(Do(nil, pair[0]), @"goOn"), pair[1]), @"A"));

    // "Go on" stays away after running, stalled or blocked until a better answer. No answer and an old answer are none.
    for (NSString *word in @[@"running", @"stalled", @"blocked"]) {
        NSDictionary *gone = Answer(Do(Answer(nil, @"previous", YES), @"goOn"), word, YES);
        assert(!TIOOTAWizardLookSettled(gone, @"A"));
        for (NSString *kind in @[@"silent", @"stale"]) {
            NSDictionary *look = Do(gone, kind);
            assert(!Offered(look) && !TIOOTAWizardLookSettled(Do(look, @"goOn"), @"A"));
            BOOL held = [kind isEqual:@"stale"] && ![word isEqual:@"blocked"];   // Stale after running or stalled has no way out
            assert([TIOOTAWizardLookView(look, NO)[@"text"] isEqual:held ? @[@"ota.look.stale"] : (@[[@"ota.look." stringByAppendingString:kind], wayOut])]);
        }
        // Nor do other glasses in between, which have a button of their own.
        for (NSString *between in @[@"silent", @"stale", @"goOn", @"blocked"]) {
            NSDictionary *b = TIOOTAWizardLookNext(gone, Event(@"B", between, nil, NO));
            assert([b[@"device"] isEqual:@"B"] && [Offered(b) isEqual:check] && !TIOOTAWizardLookSettled(b, @"A"));
            for (NSString *kind in @[@"silent", @"stale", @"goOn"]) {
                NSDictionary *look = Do(b, kind);
                assert(!Offered(look) && !TIOOTAWizardLookSettled(look, @"A") && !TIOOTAWizardLookSettled(Do(look, @"goOn"), @"A"));
            }
            assert(TIOOTAWizardLookSettled(Answer(b, @"verified", NO), @"A") && [Offered(Answer(b, @"previous", NO)) isEqual:anyway]);
            assert([Offered(Do(Answer(b, @"verified", NO), @"stale")) isEqual:check]);   // given back for good
        }
        // An automatic "stalled" or "blocked" afterwards doesn't bring it back either.
        for (NSString *other in @[@"stalled", @"blocked"]) assert(!Offered(Answer(gone, other, NO)));
        assert(TIOOTAWizardLookSettled(Answer(gone, @"verified", NO), @"A"));
        for (NSString *better in @[@"previous", @"incomplete", @"unknown"]) {
            NSDictionary *look = Answer(gone, better, NO);
            assert([Offered(look) isEqual:anyway] && !TIOOTAWizardLookSettled(look, @"A") && TIOOTAWizardLookSettled(Do(look, @"goOn"), @"A"));
        }
    }
    // "Stalled" never leads on to an update, from an automatic question or a tapped one: no "Go on", no confirm, a "Go on"
    // tapped on it makes no choice, and an earlier choice is gone with it. Its text is the 8-minute one, without the way out.
    for (NSNumber *tapped in @[@NO, @YES]) {
        NSDictionary *stalled = Answer(nil, @"stalled", tapped.boolValue), *view = TIOOTAWizardLookView(stalled, NO), *known = TIOOTAWizardLookView(stalled, YES);
        assert(!view[@"goOn"] && !view[@"confirm"] && !known[@"goOn"] && !known[@"confirm"] && [view[@"settled"] isEqual:@NO] && !TIOOTAWizardLookSettled(stalled, @"A"));
        assert([view[@"text"] isEqual:@[@"ota.look.running"]] && [stalled[@"goOnGone"] isEqual:@[@"A"]]);
        NSDictionary *tappedOn = Do(stalled, @"goOn");
        assert(![tappedOn[@"choice"] boolValue] && !TIOOTAWizardLookSettled(tappedOn, @"A"));
        NSDictionary *after = Answer(Do(Answer(nil, @"previous", YES), @"goOn"), @"stalled", tapped.boolValue);
        assert(![after[@"choice"] boolValue] && !Offered(after) && !TIOOTAWizardLookSettled(after, @"A") && !TIOOTAWizardLookSettled(Do(after, @"goOn"), @"A"));
    }
    assert([TIOTextForLanguage(@"ota.look.running", TIOLangEnglish) isEqual:@"Wait for the recovery backup to finish. This can take up to 8 minutes."]);
    assert([TIOTextForLanguage(@"ota.look.running", TIOLangChinese) isEqual:@"请等待恢复备份完成，最多可能需要 8 分钟。"]);
    assert([TIOTextForLanguage(@"backup.reason.notComplete", TIOLangEnglish) isEqual:@"Don't start a firmware update. Restart the glasses once and wait 8 minutes. If it still doesn't say \"Backup complete\", don't restart again; tell us."]);
    assert([TIOTextForLanguage(@"backup.reason.notComplete", TIOLangChinese) isEqual:@"请不要开始固件更新。请重启眼镜一次，等待 8 分钟。如果仍未显示“备份完整”，请不要再次重启，并告诉我们。"]);
    // A row that went stale after "running" or "stalled", from an automatic or a tapped question, with or without a choice made
    // before: no "Go on", no confirm, no way out, only "Check again"; nothing settles and a "Go on" tap makes no choice. It stays so
    // while it stays stale, also with other glasses in between, and the next answer decides as before.
    for (NSString *word in @[@"running", @"stalled"]) for (NSNumber *tapped in @[@NO, @YES]) for (NSNumber *chose in @[@NO, @YES]) {
        NSDictionary *start = chose.boolValue ? Do(Answer(nil, @"previous", YES), @"goOn") : nil;
        NSDictionary *stale = Do(Answer(start, word, tapped.boolValue), @"stale");
        assert([stale[@"row"] isEqual:@"stale"] && [stale[@"staleHeld"] isEqual:@[@"A"]]);
        for (NSDictionary *look in @[stale, Do(stale, @"stale"), Do(TIOOTAWizardLookNext(stale, Event(@"B", @"silent", nil, NO)), @"stale")])
            for (NSNumber *known in @[@NO, @YES]) {
                NSDictionary *view = TIOOTAWizardLookView(look, known.boolValue);
                assert(!view[@"goOn"] && !view[@"confirm"] && [view[@"text"] isEqual:@[@"ota.look.stale"]] && ![view[@"text"] containsObject:wayOut]);
                assert([view[@"check"] isEqual:@"ota.look.again"] && [view[@"settled"] isEqual:@NO] && !TIOOTAWizardLookSettled(look, @"A"));
                NSDictionary *tappedOn = Do(look, @"goOn");
                assert(![tappedOn[@"choice"] boolValue] && !TIOOTAWizardLookSettled(tappedOn, @"A"));
            }
        assert(TIOOTAWizardLookSettled(Answer(stale, @"verified", NO), @"A") && [Offered(Answer(stale, @"previous", NO)) isEqual:anyway]);
        assert(![Do(stale, @"silent")[@"staleHeld"] containsObject:@"A"]);   // not stale any more
    }
    // Stale after any other state keeps today's rule: "Go on without checking" with its confirm, and no way out.
    for (NSString *word in @[@"verified", @"previous", @"incomplete", @"unknown"]) for (NSNumber *tapped in @[@NO, @YES]) {
        NSDictionary *look = Do(Answer(nil, word, tapped.boolValue), @"stale"), *view = TIOOTAWizardLookView(look, NO);
        assert([look[@"staleHeld"] isEqual:@[]] && [view[@"goOn"] isEqual:check] && view[@"confirm"] && [view[@"text"] isEqual:@[@"ota.look.stale"]]);
        assert(TIOOTAWizardLookSettled(Do(look, @"goOn"), @"A"));
    }
    for (NSDictionary *first in @[@{}, Do(nil, @"silent")]) {   // none and silent stay as they are, "Go on" with its confirm
        NSDictionary *look = Do(first, @"stale"), *view = TIOOTAWizardLookView(look, NO);
        assert(![look[@"row"] isEqual:@"stale"] && [view[@"goOn"] isEqual:check] && view[@"confirm"] && TIOOTAWizardLookSettled(Do(look, @"goOn"), @"A"));
    }
    // "Running" as before, from either question.
    for (NSNumber *tapped in @[@NO, @YES]) { NSDictionary *running = Answer(nil, @"running", tapped.boolValue); assert(!Offered(running) && !TIOOTAWizardLookSettled(Do(running, @"goOn"), @"A")); }
    // A choice ends with the row it was made on; the same answer again keeps it.
    NSDictionary *chosen = Do(Answer(nil, @"previous", YES), @"goOn");
    assert(TIOOTAWizardLookSettled(Answer(chosen, @"previous", NO), @"A"));
    for (NSString *word in @[@"incomplete", @"unknown", @"stalled", @"blocked", @"running"]) assert(!TIOOTAWizardLookSettled(Answer(chosen, word, NO), @"A"));
    for (NSString *kind in @[@"stale", @"silent"]) assert(!TIOOTAWizardLookSettled(Do(chosen, kind), @"A"));
    assert(!TIOOTAWizardLookSettled(Do(Answer(nil, @"verified", YES), @"stale"), @"A"));
    for (NSString *word in @[@"stalled", @"previous"]) assert(!TIOOTAWizardLookSettled(Answer(Do(none, @"goOn"), word, NO), @"A"));
    // Other glasses start over, and a choice can't be made for glasses whose row the user didn't see.
    NSDictionary *other = TIOOTAWizardLookNext(chosen, Event(@"B", @"goOn", nil, YES));
    assert(!TIOOTAWizardLookSettled(other, @"A") && !TIOOTAWizardLookSettled(other, @"B") && [other[@"row"] isEqual:@"none"]);
    assert(TIOOTAWizardLookSettled(TIOOTAWizardLookNext(chosen, Event(@"B", @"answer", @"verified", NO)), @"B"));
    // The row per pair: what "Go on" was tapped on.
    assert([TIOOTAWizardLookRow(nil, @"A") isEqual:@"none"] && [TIOOTAWizardLookRow(chosen, @"A") isEqual:@"previous"] && [TIOOTAWizardLookRow(chosen, @"B") isEqual:@"none"] && [TIOOTAWizardLookRow(@{@"device":@"A", @"row":@7}, @"A") isEqual:@"none"]);
    assert([TIOOTAWizardLookRow(TIOOTAWizardLookNext(Answer(nil, @"running", NO), Event(@"B", @"silent", nil, NO)), @"A") isEqual:@"stale"]);
    // What this model doesn't know settles nothing: a strange word, a strange event, a strange row.
    NSDictionary *strange = Answer(chosen, @"perfect", YES);
    assert([strange[@"row"] isEqual:@"stale"] && !TIOOTAWizardLookSettled(strange, @"A") && !TIOOTAWizardLookSettled(Answer(nil, nil, YES), @"A"));
    assert(!Offered(Answer(Answer(nil, @"running", NO), @"perfect", YES)));
    // Nor does a choice outlive a strange word when the row stays "stale" by it.
    NSDictionary *old = Do(Do(Answer(nil, @"previous", YES), @"stale"), @"goOn");
    assert(TIOOTAWizardLookSettled(old, @"A") && !TIOOTAWizardLookSettled(Answer(old, @"perfect", YES), @"A") && !TIOOTAWizardLookSettled(Answer(old, nil, NO), @"A"));
    assert([Do(chosen, @"later") isEqual:chosen] && [TIOOTAWizardLookNext(chosen, @{@"kind":@"silent"}) isEqual:chosen] && [TIOOTAWizardLookNext(nil, nil) isEqual:@{}]);
    NSDictionary *row = @{@"device":@"A", @"row":@"asking", @"choice":@YES, @"goOnGone":@[]};
    assert(!TIOOTAWizardLookSettled(row, @"A") && !Offered(row) && ![TIOOTAWizardLookView(row, NO)[@"text"] count] && !TIOOTAWizardLookSettled(Do(row, @"goOn"), @"A"));
}

// The snapshot: a look is one more condition for Authorize and takes the place of none of the old ones.
static void CheckLookInSnapshot(void) {
    NSDictionary *good = Answer(nil, @"verified", YES);
    for (NSString *name in TIOOTAWizardFixtureNames()) {
        if ([name hasPrefix:@"look-"]) continue;   // these have a look of their own
        NSDictionary *base = TIOOTAWizardFixture(name), *plain = TIOOTAWizardSnapshot(base);
        assert(!plain[@"lookView"]);
        NSMutableDictionary *inputs = [base mutableCopy];
        inputs[@"look"] = good; inputs[@"lookDevice"] = @"A";
        for (id off in @[@NO, NSNull.null]) {   // only a plain NO leaves the look out
            inputs[@"lookNeeded"] = off;
            assert([TIOOTAWizardSnapshot(inputs) isEqual:plain] == [off isEqual:@NO]);
        }
        inputs[@"lookNeeded"] = @YES;
        NSMutableDictionary *s = [TIOOTAWizardSnapshot(inputs) mutableCopy];
        assert([s[@"lookView"] isEqual:TIOOTAWizardLookView(good, NO)]);
        [s removeObjectForKey:@"lookView"]; assert([s isEqual:plain]);   // a settled look opens nothing that was closed
        for (id bad in @[@{}, @"junk", NSNull.null, Answer(nil, @"running", NO), Answer(nil, @"previous", YES), Do(nil, @"silent")]) {
            inputs[@"look"] = bad;
            assert(![TIOOTAWizardSnapshot(inputs)[@"canAuthorize"] boolValue] && [TIOOTAWizardSnapshot(inputs)[@"lookView"] count]);
        }
    }
    NSMutableDictionary *inputs = [TIOOTAWizardFixture(@"ready-authorize") mutableCopy];
    inputs[@"lookNeeded"] = @YES; inputs[@"lookDevice"] = @"A";
    assert(![TIOOTAWizardSnapshot(inputs)[@"canAuthorize"] boolValue]);   // no look at all
    inputs[@"look"] = Do(Answer(nil, @"previous", YES), @"goOn");
    assert([TIOOTAWizardSnapshot(inputs)[@"canAuthorize"] boolValue]);
    assert(![TIOOTAWizardSnapshot(Changed(inputs, @"flash", @"recentTargetVersionRead", @NO))[@"canAuthorize"] boolValue]);
    // The install is for another pair: the look doesn't count, and its text isn't shown for them.
    for (id device in @[@"B", NSNull.null]) {
        inputs[@"lookDevice"] = device;
        NSDictionary *s = TIOOTAWizardSnapshot(inputs);
        assert(![s[@"canAuthorize"] boolValue] && [s[@"lookView"] isEqual:TIOOTAWizardLookView(nil, NO)]);
    }
    // Nor is "Go on" back for glasses that lost it, when the last look was at another pair.
    inputs[@"lookDevice"] = @"A"; inputs[@"look"] = TIOOTAWizardLookNext(Answer(nil, @"running", NO), Event(@"B", @"answer", @"verified", NO));
    NSDictionary *lost = TIOOTAWizardSnapshot(inputs);
    assert(![lost[@"canAuthorize"] boolValue] && !lost[@"lookView"][@"goOn"] && [lost[@"lookView"][@"text"] isEqual:(@[@"ota.look.stale", @"ota.look.wayOut"])]);
    // What stands before the look closes Authorize over the best one and offers no way on. Only an automatic question can be taken over.
    inputs[@"look"] = good; assert([TIOOTAWizardSnapshot(inputs)[@"canAuthorize"] boolValue]);
    for (id hold in @[@"busy", @"stuck", @"otherGlasses", @"asking", @"askingSelf", @"strange"]) {
        inputs[@"lookHold"] = hold;
        NSDictionary *s = TIOOTAWizardSnapshot(inputs), *view = s[@"lookView"];
        assert(![s[@"canAuthorize"] boolValue] && [view isEqual:TIOOTAWizardLookHold(hold)] && [view[@"text"] count] == 1 && !view[@"goOn"] && [view[@"settled"] isEqual:@NO]);
        assert((view[@"check"] != nil) == [hold isEqual:@"askingSelf"]);
    }
    [inputs removeObjectForKey:@"lookHold"];
    // The 8-minute rule: running and stalled say to wait; once lookOverdue, the one "restart once" text, and nothing else changes.
    for (NSString *word in @[@"running", @"stalled"]) for (NSNumber *tapped in @[@NO, @YES]) {
        inputs[@"look"] = Answer(nil, word, tapped.boolValue); [inputs removeObjectForKey:@"lookOverdue"];
        NSDictionary *wait = TIOOTAWizardSnapshot(inputs)[@"lookView"];
        assert([[wait[@"text"] firstObject] isEqual:@"ota.look.running"] && [wait isEqual:TIOOTAWizardLookView(inputs[@"look"], NO)]);
        inputs[@"lookOverdue"] = @NO; assert([TIOOTAWizardSnapshot(inputs)[@"lookView"] isEqual:wait]);
        inputs[@"lookOverdue"] = @YES; NSMutableDictionary *late = [TIOOTAWizardSnapshot(inputs)[@"lookView"] mutableCopy];
        assert([[late[@"text"] firstObject] isEqual:@"backup.reason.notComplete"] && [late[@"text"] count] == [wait[@"text"] count] && ![TIOOTAWizardSnapshot(inputs)[@"canAuthorize"] boolValue]);
        NSMutableArray *t = [late[@"text"] mutableCopy]; t[0] = @"ota.look.running"; late[@"text"] = t; assert([late isEqual:wait]);
        inputs[@"lookHold"] = @"asking"; assert([TIOOTAWizardSnapshot(inputs)[@"lookView"] isEqual:TIOOTAWizardLookHold(@"asking")]); [inputs removeObjectForKey:@"lookHold"];
    }
    for (NSString *word in @[@"verified", @"previous", @"incomplete", @"unknown", @"blocked"]) {   // the others don't wait, so they don't run late
        inputs[@"look"] = Answer(nil, word, NO); inputs[@"lookOverdue"] = @YES; NSDictionary *v = TIOOTAWizardSnapshot(inputs)[@"lookView"];
        assert([v isEqual:TIOOTAWizardLookView(inputs[@"look"], NO)] && ![v[@"text"] containsObject:@"backup.reason.notComplete"]);
    }
    for (NSString *lang in @[TIOLangEnglish, TIOLangChinese]) assert(![TIOTextForLanguage(@"ota.look.running", lang) containsString:@"5"] && [TIOTextForLanguage(@"backup.reason.notComplete", lang) containsString:@"8"]);
    [inputs removeObjectForKey:@"lookOverdue"];
    inputs[@"look"] = Do(nil, @"silent"); inputs[@"lookKnown"] = @YES;
    assert([TIOOTAWizardSnapshot(inputs)[@"lookView"][@"text"] isEqual:@[@"ota.look.silentKnown"]]);
}

// The glasses' no to the start reads as a stopped install with what to do, but only before the first part went out and once one was started.
static void CheckRefusedStart(void) {
    for (NSString *name in TIOOTAWizardFixtureNames()) {
        NSMutableDictionary *in = [TIOOTAWizardFixture(name) mutableCopy]; NSInteger stage = [in[@"flash"][@"stage"] integerValue]; BOOL sent = [in[@"flash"][@"validatedSlices"] integerValue] > 0;
        NSDictionary *plain = TIOOTAWizardSnapshot(in); assert([plain[@"startRefused"] isEqual:@NO]);
        for (id no in @[@NO, @"YES", NSNull.null]) { in[@"startRefused"] = no; assert([TIOOTAWizardSnapshot(in) isEqual:plain]); }
        in[@"startRefused"] = @YES; NSDictionary *s = TIOOTAWizardSnapshot(in);
        if (stage < 2 || sent) { assert([s isEqual:plain]); continue; }
        assert([s[@"startRefused"] isEqual:@YES] && [s[@"stage"] isEqual:@3] && [s[@"phase"] integerValue] == TIOOTAPhaseFailed && [s[@"failure"] isEqual:TIOText(@"ota.install.refused")] && ![s[@"canAuthorize"] boolValue]);
    }
    NSMutableDictionary *in = [Changed(TIOOTAWizardFixture(@"installing"), @"flash", @"validatedSlices", @0) mutableCopy];
    assert([TIOOTAWizardSnapshot(in)[@"stage"] isEqual:@2] && [TIOOTAWizardSnapshot(in)[@"phase"] integerValue] == TIOOTAPhaseInstalling);
    in[@"startRefused"] = @YES; NSDictionary *s = TIOOTAWizardSnapshot(in);
    assert([s[@"stage"] isEqual:@3] && [TIOOTAWizardHubStatusKey(s) isEqual:@"ota.hub.failed"] && [s[@"failure"] isEqual:TIOText(@"ota.install.refused")] && ![s[@"canDownload"] boolValue] && ![s[@"canAuthorize"] boolValue]);
}

// Every text the look can show is there in both languages, and the way out names its button as the button does.
static void CheckLookTexts(void) {
    NSMutableSet<NSString *> *keys = [NSMutableSet setWithObject:@"ota.look.title"];
    NSMutableArray<NSDictionary *> *looks = [@[@{}, Do(nil, @"silent"), Do(nil, @"notDelivered"), Do(Answer(nil, @"verified", YES), @"stale")] mutableCopy];
    for (NSString *word in @[@"verified", @"previous", @"incomplete", @"unknown", @"running", @"stalled", @"blocked"])
        for (NSNumber *tapped in @[@NO, @YES]) [looks addObject:Answer(nil, word, tapped.boolValue)];
    for (NSDictionary *look in looks) for (NSNumber *known in @[@NO, @YES]) {
        NSDictionary *view = TIOOTAWizardLookView(look, known.boolValue);
        [keys addObjectsFromArray:view[@"text"]]; [keys addObject:view[@"check"]];
        if (view[@"goOn"]) [keys addObject:view[@"goOn"]];
        if (view[@"confirm"]) [keys addObjectsFromArray:view[@"confirm"]];
    }
    for (NSString *hold in @[@"busy", @"stuck", @"asking"]) [keys addObjectsFromArray:TIOOTAWizardLookHold(hold)[@"text"]];
    [keys addObject:TIOOTAWizardLookHold(@"strange")[@"text"][0]];
    assert(keys.count == 25);   // stalled waits with running's text
    for (NSString *language in @[TIOLangEnglish, TIOLangChinese]) {
        NSMutableSet *texts = [NSMutableSet set];
        for (NSString *key in keys) { NSString *text = TIOTextForLanguage(key, language); assert(text.length && ![text isEqual:key]); [texts addObject:text]; }
        assert(texts.count == keys.count);
        assert([TIOTextForLanguage(@"ota.look.wayOut", language) containsString:TIOTextForLanguage(@"ota.look.goOn", language)]);
    }
}

int main(void) {
    @autoreleasepool {
        CheckFolder(); CheckRevoked(); CheckAlready(); CheckRefusedVersion();
        CheckLookTexts();
        CheckLook();
        CheckLookInSnapshot();
        CheckRefusedStart();
        CheckStops();
        CheckLastingStops();
        CheckRecordAtLaunch();
        CheckFixtures();
        CheckRestartText();
        CheckFullHost();
        CheckDownloadStep();
        CheckAutoUpdate();
        CheckGateMismatchesAndBoundaries();
        assert([TIOOTAFormatClock(872) isEqualToString:@"14:32"]);
        assert([TIOOTAFormatClock(-5) isEqualToString:@"0:00"]);
        assert([TIOOTAFormatClock(60) isEqualToString:@"1:00"]);
        NSLog(@"PASS: OTA wizard fixtures, auto-update gate consistency, and boundaries");
    }
    return 0;
}
