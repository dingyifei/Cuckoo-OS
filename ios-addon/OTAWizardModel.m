#import "OTAWizardModel.h"
#import "ExperimentalOTAFlash.h"
#import "InstallerMark.h"
#import "TIOLanguage.h"
#import <CoreFoundation/CoreFoundation.h>

static BOOL IsAutoUpdateKey(id key) {
    return [key isKindOfClass:NSString.class] && [key hasSuffix:@"_ota_firmware_auto_update"];
}

NSUInteger TIOOTAAutoUpdateKeyCount(NSDictionary *prefs) {
    if (![prefs isKindOfClass:NSDictionary.class]) return 0;
    NSUInteger count = 0;
    for (id key in prefs) if (IsAutoUpdateKey(key)) count++;
    return count;
}

TIOAutoUpdateState TIOOTAAutoUpdateState(NSDictionary *prefs) {
    if (TIOOTAAutoUpdateDisabled(prefs)) return TIOAutoUpdateOff;
    return TIOOTAAutoUpdateKeyCount(prefs) ? TIOAutoUpdateOn : TIOAutoUpdateMissing;
}

BOOL TIOOTAAutoUpdateFixable(NSDictionary *prefs) {
    if (TIOOTAAutoUpdateState(prefs) != TIOAutoUpdateOn || TIOOTAAutoUpdateKeyCount(prefs) != 1) return NO;
    for (id key in prefs) {
        if (!IsAutoUpdateKey(key)) continue;
        id value = prefs[key];
        if ([value isKindOfClass:NSString.class]) return [value isEqualToString:@"true"] || [value isEqualToString:@"false"];
        return [value isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID();
    }
    return NO;
}

NSDictionary *TIOOTAFolderNote(NSDictionary *facts, NSDictionary *prefs) {
    NSMutableDictionary *note = [facts mutableCopy];
    note[@"unexpected"] = @([facts[@"unexpected"] count]);
    TIOAutoUpdateState state = TIOOTAAutoUpdateState(prefs);
    note[@"autoUpdate"] = state == TIOAutoUpdateOff ? @"off" : state == TIOAutoUpdateOn ? @"on" : @"not set";
    return note;
}

static NSDictionary *Dictionary(id value) { return [value isKindOfClass:NSDictionary.class] ? value : @{}; }
static NSNumber *Number(id value, NSNumber *fallback) { return [value isKindOfClass:NSNumber.class] ? value : fallback; }
// A version that a text can name; nil for none.
static NSString *VersionToName(id value) { return [value isKindOfClass:NSString.class] && [value length] && [value length] <= 40 ? value : nil; }

static NSString *FolderText(id folder) {
    if (![folder isKindOfClass:NSDictionary.class]) return @"";
    if (![folder[@"readable"] isEqual:@YES]) return TIOText(@"ota.folder.unreadable");
    NSArray *names = [folder[@"unexpected"] isKindOfClass:NSArray.class] ? folder[@"unexpected"] : @[];
    if (!names.count) return @"";
    NSArray *shown = names.count > 5 ? [[names subarrayWithRange:NSMakeRange(0, 5)] arrayByAddingObject:@"…"] : names;
    return [NSString stringWithFormat:TIOText(@"ota.folder.unexpected"), [shown componentsJoinedByString:@", "]];
}
static NSDictionary *LookFor(NSDictionary *look, id device);

NSDictionary *TIOOTAWizardSnapshot(NSDictionary *inputs) {
    NSDictionary *source = Dictionary(inputs);
    NSDictionary *flash = Dictionary(source[@"flash"]);
    NSDictionary *feed = Dictionary(source[@"feed"]);
    NSDictionary *guard = Dictionary(source[@"guard"]);
    NSDictionary *prefs = Dictionary(source[@"prefs"]);
    NSInteger stage = [flash[@"stage"] integerValue];
    // The glasses' no to the start, before any part of the package went out. The flash gate can't know it and stays "started" until RayNeo is
    // closed; the page shows it as the stopped install it is.
    BOOL refused = stage >= 2 && [source[@"startRefused"] isEqual:@YES] && ![flash[@"validatedSlices"] integerValue];
    if (refused) stage = 3;
    BOOL flashBuild = [flash[@"flashBuild"] boolValue];
    TIOOTAPhase phase = !flashBuild ? TIOOTAPhaseUnavailable :
        stage == 0 ? TIOOTAPhaseReady :
        stage == 1 ? TIOOTAPhaseAuthorized :
        stage == 2 ? TIOOTAPhaseInstalling : TIOOTAPhaseFailed;

    TIOOTACheck package = source[@"packageOK"] == nil ? TIOOTACheckPending :
        [source[@"packageOK"] boolValue] ? TIOOTACheckOK : TIOOTACheckFail;
    BOOL eligible = [feed[@"bootstrapEligible"] boolValue];
    BOOL running = [feed[@"running"] boolValue];
    BOOL healthy = [feed[@"healthPassed"] boolValue];
    // A self-test that failed is repeated by itself; one that failed again says to reopen RayNeo, but never while an install is authorized or running.
    BOOL silent = !healthy && [Number(feed[@"healthFailures"], @0) integerValue] >= 2 && stage != 1 && stage != 2;
    TIOOTACheck downloadSource = eligible && running && !silent ?
        (healthy ? TIOOTACheckOK : TIOOTACheckPending) : TIOOTACheckFail;
    TIOOTACheck protect = flashBuild && [guard[@"transportHookReady"] boolValue] ? TIOOTACheckOK : TIOOTACheckFail;
    TIOAutoUpdateState autoState = TIOOTAAutoUpdateState(prefs);
    TIOOTACheck autoUpdate = autoState == TIOAutoUpdateOff ? TIOOTACheckOK : TIOOTACheckAction;
    // Glasses that run the version already: nothing for the user to fix before an install, and how it should be after one.
    NSString *already = [flash[@"alreadyRuns"] isKindOfClass:NSString.class] ? flash[@"alreadyRuns"] : @"";
    TIOOTACheck version = already.length ? (stage ? TIOOTACheckOK : TIOOTACheckFail) : [flash[@"recentTargetVersionRead"] boolValue] ? TIOOTACheckOK : TIOOTACheckAction;
    // A version was read, but the chosen package doesn't take it, or the glasses have not confirmed their last update. Said only while another
    // package can be picked.
    BOOL tells = !stage && version == TIOOTACheckAction;
    NSString *refusedVersion = tells ? VersionToName(flash[@"refusedVersion"]) : nil, *unconfirmedVersion = tells ? VersionToName(flash[@"unconfirmedVersion"]) : nil;
    NSString *versionKey = unconfirmedVersion ? @"ota.version.unconfirmed" : [flash[@"refusedFitsAnother"] isEqual:@YES] ? @"ota.version.otherPackage" : @"ota.version.noPackage";
    NSString *versionText = refusedVersion || unconfirmedVersion ? [NSString stringWithFormat:TIOText(versionKey), unconfirmedVersion ?: refusedVersion] : @"";
    TIOOTACheck directory = source[@"directoryOK"] == nil ? TIOOTACheckPending :
        [source[@"directoryOK"] boolValue] ? TIOOTACheckOK : TIOOTACheckFail;

    BOOL installerNeeded = [flash[@"installerCheck"] boolValue] && stage == 0;   // the authorization has used the answer up
    NSDictionary *mark = Dictionary(source[@"installer"]);
    TIOInstallerStand stand = [Number(mark[@"stand"], @(TIOInstallerStandNotRead)) integerValue];
    TIOOTACheck installer = !installerNeeded || stand == TIOInstallerStandA ? TIOOTACheckOK :
        stand == TIOInstallerStandReading ? TIOOTACheckPending :
        stand == TIOInstallerStandNotRead || stand == TIOInstallerStandNotKnown ? TIOOTACheckAction : TIOOTACheckFail;
    NSInteger installerTap = installer == TIOOTACheckAction ? 1 : installer == TIOOTACheckPending ? 2 : 0;

    // The stops. An unknown host (flash knownHost NO) and an unrecognised update request (feed foreignRequests
    // above 0) last for the whole launch, so they hold the wizard at step 1. A foreign package (flash stops, from the
    // last check) is shown but does not hold it: opening the download and authorizing check the folder again, and
    // both refuse while it is there. A missing key here shows nothing; the actions themselves fail closed.
    NSArray *stops = [flash[@"stops"] isKindOfClass:NSArray.class] ? flash[@"stops"] : @[];
    BOOL unknownHost = [flash[@"knownHost"] isEqual:@NO];
    BOOL foreignRequest = [feed[@"foreignRequests"] isKindOfClass:NSNumber.class] && [feed[@"foreignRequests"] unsignedIntegerValue] > 0;
    BOOL lasting = unknownHost || foreignRequest;
    TIOOTACheck stop = lasting || stops.count ? TIOOTACheckFail : TIOOTACheckOK;
    NSMutableArray<NSString *> *stopKinds = [NSMutableArray array];
    if (unknownHost) [stopKinds addObject:@"host"];
    if (foreignRequest) [stopKinds addObject:@"request"];
    for (id s in stops) if ([s isKindOfClass:NSDictionary.class] && [s[@"stop"] isKindOfClass:NSString.class] && ![stopKinds containsObject:s[@"stop"]]) [stopKinds addObject:s[@"stop"]];
    // What step 1 says about a stop that lasts. Not while an install is authorized or running: its rows then tell the state.
    NSMutableArray<NSDictionary *> *lastingStops = [NSMutableArray array];
    if (stage != 1 && stage != 2) {
        if (unknownHost) [lastingStops addObject:@{@"stop":@"host"}];
        if (foreignRequest) {
            // Only the fields' names leave the feed's record of the request, as written (a field named twice stands twice:
            // that alone makes a request unrecognised), at most 32; nothing else of it is read.
            id names = Dictionary(feed[@"lastForeignRequest"])[@"fieldNames"]; NSMutableArray<NSString *> *fieldNames = [NSMutableArray array];
            for (id n in [names isKindOfClass:NSArray.class] ? names : @[])
                if ([n isKindOfClass:NSString.class] && [n length] && fieldNames.count < 32) [fieldNames addObject:n];
            [lastingStops addObject:@{@"stop":@"request", @"count":feed[@"foreignRequests"], @"fieldNames":fieldNames}];
        }
    }
    id firstMessage = [stops.firstObject isKindOfClass:NSDictionary.class] ? stops.firstObject[@"message"] : nil;

    BOOL canDownload = package == TIOOTACheckOK && downloadSource == TIOOTACheckOK &&
        protect == TIOOTACheckOK && stage == 0 && !lasting;
    BOOL canContinue = canDownload && autoUpdate == TIOOTACheckOK;
    BOOL canAuthorize = canContinue && version == TIOOTACheckOK && directory == TIOOTACheckOK && installer == TIOOTACheckOK && stage == 0;
    BOOL lookNeeded = source[@"lookNeeded"] && ![source[@"lookNeeded"] isEqual:@NO];
    canAuthorize = canAuthorize && (!lookNeeded || (!source[@"lookHold"] && TIOOTAWizardLookSettled(source[@"look"], source[@"lookDevice"])));
    // On the full host the stock firmware page offers an update only while the loopback feed serves one,
    // that is while the download window is open. A stock OTA folder left by an earlier flash passes the
    // directory check but does not make the page offer anything, so step 2 is never skipped there.
    BOOL downloadRequired = [flash[@"fullHost"] boolValue];
    // An authorization that ended unused left its reason on step 3, so the page opens there again. Only the recorded reason counts, never
    // "nothing is authorized": after a restart in the middle of a transfer that is so too, and then parts may have been sent.
    NSString *revoked = stage == 0 && [flash[@"revoked"] isKindOfClass:NSString.class] ? flash[@"revoked"] : @"";
    // The kind, not the text: the language may have changed since. Two reasons say themselves what to do and stay until the next authorization:
    // the 15 minutes are over, and a second dropped connection, which says not to authorize. "version": the version is to be read again.
    id kind = revoked.length ? flash[@"revokedKind"] : nil;
    BOOL stays = lasting || [kind isEqual:@"expired"] || [kind isEqual:@"again"], readVersion = [kind isEqual:@"version"];
    BOOL backToInstall = revoked.length && (installerNeeded || stays || readVersion) && directory == TIOOTACheckOK;
    // What step 3 says about it: the reason, until its row is done; then what is left to do, which this alone does not allow.
    BOOL waits = canAuthorize && [flash[@"waitsForBluetooth"] isEqual:@YES];   // only said: the button stays
    NSString *installText = stays ? revoked : waits ? TIOText(@"ota.install.waits") : !revoked.length ? @"" : canAuthorize ? TIOText(@"ota.install.again") : installer == TIOOTACheckOK && !readVersion ? @"" : revoked;
    NSInteger suggestedStep = stage >= 1 ? 3 : !canContinue ? 1 : backToInstall ? 3 : downloadRequired || directory != TIOOTACheckOK ? 2 : 3;
    NSMutableDictionary *snapshot = [@{
        @"package": @(package), @"source": @(downloadSource), @"protect": @(protect),
        @"autoUpdate": @(autoUpdate), @"version": @(version), @"alreadyRuns": already, @"versionText": versionText, @"directory": @(directory),
        @"downloadRequired": @(downloadRequired),
        @"installerNeeded": @(installerNeeded), @"installer": @(installer), @"installerTap": @(installerTap),
        @"installerText": [mark[@"text"] isKindOfClass:NSString.class] ? mark[@"text"] : TIOText(TIOInstallerStandText(stand)),
        @"autoUpdateState": @(autoState), @"autoUpdateFixable": @(TIOOTAAutoUpdateFixable(prefs)),
        @"downloadArmed": @([feed[@"armed"] boolValue]),
        @"downloadSecondsLeft": Number(feed[@"remainingSeconds"], @0),
        @"phase": @(phase), @"stage": refused ? @(stage) : Number(flash[@"stage"], @0), @"startRefused": @(refused),
        @"validatedSlices": Number(flash[@"validatedSlices"], @0),
        @"failure": refused ? TIOText(@"ota.install.refused") : [flash[@"failure"] isKindOfClass:NSString.class] ? flash[@"failure"] : @"",
        @"revoked": revoked, @"installText": installText,
        @"folderText": stage == 0 ? FolderText(source[@"folder"]) : @"",
        @"canDownload": @(canDownload), @"canContinueFromCheck": @(canContinue),
        @"canAuthorize": @(canAuthorize), @"suggestedStep": @(suggestedStep),
        @"stop": @(stop), @"stopKinds": stopKinds, @"lastingStops": lastingStops, @"stopMessage": [firstMessage isKindOfClass:NSString.class] ? firstMessage : @""
    } mutableCopy];
    if (lookNeeded) {
        NSDictionary *look = LookFor(Dictionary(source[@"look"]), source[@"lookDevice"]);
        NSDictionary *view = source[@"lookHold"] ? TIOOTAWizardLookHold(source[@"lookHold"]) : TIOOTAWizardLookView(look, [source[@"lookKnown"] isEqual:@YES]);
        // Running or stalled for 8 minutes (lookOverdue, TDBackupWaitSeconds): the one text that says to restart once, as on Glasses runtime.
        if (!source[@"lookHold"] && [source[@"lookOverdue"] isEqual:@YES] && [@[@"running", @"stalled"] containsObject:look[@"row"] ?: @""]) {
            NSMutableArray *text = [view[@"text"] mutableCopy]; text[0] = @"backup.reason.notComplete";
            NSMutableDictionary *timed = [view mutableCopy]; timed[@"text"] = text; view = timed;
        }
        snapshot[@"lookView"] = view;
    }
    // Whether the recorder starts again by itself when RayNeo AI is closed during an install. Anything but a plain YES is off.
    id atLaunch = source[@"recordAtLaunch"];
    if (atLaunch) {
        BOOL on = [atLaunch isKindOfClass:NSNumber.class] && [atLaunch boolValue];
        snapshot[@"recordAtLaunch"] = @(on ? TIOOTACheckOK : TIOOTACheckAction);
        snapshot[@"recordAtLaunchListed"] = @(!on);
    }
    return snapshot;
}

NSString *TIOOTAWizardLastingStopText(NSDictionary *snapshot, NSString *kind) {
    for (NSDictionary *s in snapshot[@"lastingStops"]) {
        if (![s[@"stop"] isEqual:kind]) continue;
        if ([kind isEqual:@"host"]) return TIOText(@"ota.stop.host");
        NSMutableArray *names = [NSMutableArray array];
        for (NSString *n in s[@"fieldNames"]) [names addObject:[n isEqual:@"unknown field"] ? TIOText(@"ota.stop.request.unknownField") : n];   // TIOOTAFeedUnknownField
        NSString *reason = [NSString stringWithFormat:TIOText(@"ota.stop.request"), (unsigned long)[s[@"count"] unsignedIntegerValue]];
        NSString *fields = names.count ? [NSString stringWithFormat:TIOText(@"ota.stop.request.fields"), [names componentsJoinedByString:@", "]] : TIOText(@"ota.stop.request.noFields");
        return [NSString stringWithFormat:@"%@\n%@", reason, fields];
    }
    return nil;
}

NSString *TIOOTAWizardHubStatusKey(NSDictionary *snapshot) {
    switch ([snapshot[@"phase"] integerValue]) {
        case TIOOTAPhaseUnavailable: return @"ota.hub.unavailable";
        case TIOOTAPhaseFailed: return @"ota.hub.failed";
        case TIOOTAPhaseInstalling: return @"ota.hub.installing";
        case TIOOTAPhaseAuthorized: return @"ota.hub.authorized";
        default:
            return [snapshot[@"downloadArmed"] boolValue] ? @"ota.hub.download" : @"ota.hub.ready";
    }
}

NSDictionary *TIOOTAWizardDownloadButtons(NSDictionary *snapshot) {
    BOOL open = [snapshot[@"downloadArmed"] boolValue];
    BOOL directoryOK = [snapshot[@"directory"] integerValue] == TIOOTACheckOK;
    BOOL required = [snapshot[@"downloadRequired"] boolValue];
    NSMutableDictionary *buttons = [NSMutableDictionary dictionary];
    if (directoryOK && !required) {
        [buttons addEntriesFromDictionary:@{@"primary":@"ota.continue", @"primaryAction":@"continue", @"primaryEnabled":@YES}];
    } else if (open) {
        [buttons addEntriesFromDictionary:@{@"primary":@"common.goRayNeo", @"primaryAction":@"leave", @"primaryEnabled":@YES}];
    } else {
        [buttons addEntriesFromDictionary:@{@"primary":@"ota.download.open", @"primaryAction":@"open",
            @"primaryEnabled":@([snapshot[@"canDownload"] boolValue])}];
    }
    if (open) [buttons addEntriesFromDictionary:@{@"secondary":@"ota.download.stop", @"secondaryAction":@"stop", @"secondaryDestructive":@YES}];
    else if (required && directoryOK) [buttons addEntriesFromDictionary:@{@"secondary":@"ota.continue", @"secondaryAction":@"continue", @"secondaryDestructive":@NO}];
    return buttons;
}

NSString *TIOOTAFormatClock(NSInteger seconds) {
    NSInteger bounded = MAX(0, seconds);
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(bounded / 60), (long)(bounded % 60)];
}

NSArray<NSString *> *TIOOTAWizardFixtureNames(void) {
    return @[@"unavailable", @"missing-key", @"auto-on", @"ready-download", @"download-open",
             @"stale-version", @"ready-authorize", @"authorized", @"installing", @"failed", @"full-directory",
             @"installer-read", @"installer-b", @"look-check", @"look-previous", @"look-busy"];
}

NSDictionary *TIOOTAWizardFixture(NSString *name) {
    if (![TIOOTAWizardFixtureNames() containsObject:name]) return @{};
    BOOL unavailable = [name isEqualToString:@"unavailable"];
    BOOL missingKey = [name isEqualToString:@"missing-key"];
    BOOL autoOn = [name isEqualToString:@"auto-on"];
    BOOL downloadOpen = [name isEqualToString:@"download-open"];
    BOOL staleVersion = [name isEqualToString:@"stale-version"];
    BOOL readyAuthorize = [name isEqualToString:@"ready-authorize"];
    BOOL authorized = [name isEqualToString:@"authorized"];
    BOOL installing = [name isEqualToString:@"installing"];
    BOOL failed = [name isEqualToString:@"failed"];
    // Full host, with a stock OTA folder from an earlier flash already in the container.
    BOOL fullHostDirectory = [name isEqualToString:@"full-directory"];
    // Stock 1.0.7.22 for glasses on 1.0.6.11, all but the installer reading done: not read yet, or copy B.
    BOOL installerRead = [name isEqualToString:@"installer-read"], installerB = [name isEqualToString:@"installer-b"];
    // On a host that asks first: the backup not looked at, an older one, and something left running on the glasses.
    BOOL look = [name hasPrefix:@"look-"];
    NSInteger stage = authorized ? 1 : installing ? 2 : failed ? 3 : 0;
    BOOL directoryReady = staleVersion || readyAuthorize || fullHostDirectory || installerRead || installerB || look || stage >= 1;
    BOOL recentVersion = readyAuthorize || installerRead || installerB || look || stage >= 1;
    NSDictionary *prefs = missingKey || unavailable ? @{} :
        @{@"flutter.fixture_ota_firmware_auto_update":autoOn ? (__bridge id)kCFBooleanTrue : (__bridge id)kCFBooleanFalse};
    NSDictionary *flash = @{@"flashBuild":@(!unavailable), @"stage":@(stage),
        @"recentTargetVersionRead":@(recentVersion),
        @"validatedSlices":@(installing ? 120 : 0), @"failure":failed ? @"unexpected slice" : @"",
        @"fullHost":@(fullHostDirectory), @"installerCheck":@(installerRead || installerB)};
    NSDictionary *feed = @{@"bootstrapEligible":@(!unavailable), @"running":@(!unavailable),
        @"healthPassed":@(!unavailable), @"armed":@(downloadOpen),
        @"remainingSeconds":@(downloadOpen ? 600 : 0)};
    NSMutableDictionary *fixture = [@{@"flash":flash, @"feed":feed,
        @"guard":@{@"transportHookReady":@(!unavailable)}, @"prefs":prefs,
        @"packageOK":@YES} mutableCopy];
    if (directoryReady) fixture[@"directoryOK"] = @YES;
    if (installerRead || installerB) fixture[@"installer"] = @{@"stand":@(installerB ? TIOInstallerStandB : TIOInstallerStandNotRead)};
    if (look) {
        NSDictionary *older = TIOOTAWizardLookNext(nil, @{@"device":@"fixture", @"kind":@"answer", @"look":@"previous", @"tapped":@YES});
        [fixture addEntriesFromDictionary:@{@"lookNeeded":@YES, @"lookDevice":@"fixture", @"look":[name isEqualToString:@"look-previous"] ? older : @{}}];
        if ([name isEqualToString:@"look-busy"]) fixture[@"lookHold"] = @"busy";
    }
    return fixture;
}

// One line per row. goOn: "check" (without checking, after a confirm), "anyway" (the text is the warning already) or none.
static NSDictionary *LookRow(NSDictionary *look) {
    static NSDictionary<NSString *, NSDictionary *> *rows; static dispatch_once_t once;
    dispatch_once(&once, ^{
        rows = @{
            @"none":       @{@"text":@[@"ota.look.none"], @"goOn":@"check"},
            @"silent":     @{@"text":@[@"ota.look.silent"], @"goOn":@"check"},
            @"stale":      @{@"text":@[@"ota.look.stale"], @"goOn":@"check"},
            @"notDelivered": @{@"text":@[@"runtime.ask.notDelivered"], @"goOn":@"check"},
            @"blocked":    @{@"text":@[@"ota.look.blocked"], @"goOn":@"check"},
            @"stalled":    @{@"text":@[@"ota.look.running"]},   // waits like running (the 8-minute rule), and never leads on to an update
            @"running":    @{@"text":@[@"ota.look.running"]},
            @"verified":   @{@"text":@[@"ota.look.verified"], @"good":@YES},
            @"previous":   @{@"text":@[@"ota.look.previous"], @"goOn":@"anyway"},
            @"incomplete": @{@"text":@[@"ota.look.incomplete", @"ota.look.risk"], @"goOn":@"anyway"},
            @"unknown":    @{@"text":@[@"ota.look.unknown", @"ota.look.risk"], @"goOn":@"anyway"},
        };
    });
    id row = look[@"row"] ?: @"none";
    return [row isKindOfClass:NSString.class] ? rows[row] : nil;
}

static NSArray *LookGoneList(NSDictionary *look) {
    return [look[@"goOnGone"] isKindOfClass:NSArray.class] ? look[@"goOnGone"] : @[];
}

static BOOL LookGone(NSDictionary *look, id device) {
    return device && [LookGoneList(look) containsObject:device];
}

// A row that went stale after "running" or "stalled". After the restart the worker is gone, but the backup may still be
// incomplete, and with the attempt counter at 3 no worker starts, so the glasses would take an update with an incomplete backup.
// Such a row offers no "Go on" and no way out, only "Check again". Stock glasses answer "unknown", not "stale", and keep theirs.
static NSArray *LookHeldList(NSDictionary *look) {
    return [look[@"staleHeld"] isKindOfClass:NSArray.class] ? look[@"staleHeld"] : @[];
}

static BOOL LookHeld(NSDictionary *look) {
    id device = look[@"device"];
    return [look[@"row"] isEqual:@"stale"] && device && [LookHeldList(look) containsObject:device];
}

static NSString *LookGoOn(NSDictionary *look) {
    return LookGone(look, look[@"device"]) || LookHeld(look) ? nil : LookRow(look)[@"goOn"];
}

// The look as it stands for these glasses. Other glasses start over, but a "Go on" they lost in this run stays lost.
static NSDictionary *LookFor(NSDictionary *look, id device) {
    if ([look[@"device"] isEqual:device]) return look;
    return LookGone(look, device) ? @{@"device":device, @"row":@"stale", @"goOnGone":look[@"goOnGone"], @"staleHeld":LookHeldList(look)} : @{};
}

// Which answers take "Go on" away. "Running" and "stalled" always: the glasses keep admission closed while the refresh
// worker is in their task table, and a stalled worker is, so an Authorize then fails at the glasses anyway. A restart removes
// the worker; after the third attempt no worker starts and the state is "not complete", not "stalled". So a pair can't stay
// stalled across a restart, and the way out is to restart once and wait 8 minutes (backup.reason.notComplete), not "Go on".
// "Blocked" (folded, locked or an app on the lens) only after a question the user tapped: known glasses are asked
// automatically soon after RayNeo starts.
static BOOL LookTakesGoOn(NSString *row, BOOL tapped) {
    return [row isEqual:@"running"] || [row isEqual:@"stalled"] || (tapped && [row isEqual:@"blocked"]);
}

NSDictionary *TIOOTAWizardLookNext(NSDictionary *look, NSDictionary *event) {
    look = Dictionary(look); event = Dictionary(event);
    NSString *device = event[@"device"], *kind = event[@"kind"];
    if (![device isKindOfClass:NSString.class] || !device.length) return look;
    BOOL same = [look[@"device"] isEqual:device];
    NSDictionary *theirs = LookFor(look, device);
    NSString *row = theirs[@"row"] ?: @"none", *before = row;
    BOOL choice = [theirs[@"choice"] boolValue], gone = LookGone(theirs, device), held = LookHeld(theirs);
    if ([kind isEqual:@"goOn"]) {
        // A choice is about the row the user saw, so never about other glasses. Before the first event the row names none.
        if ((same || !look[@"device"]) && LookGoOn(look)) choice = YES;
    } else if ([kind isEqual:@"silent"] || [kind isEqual:@"notDelivered"]) {
        row = kind;
    } else if ([kind isEqual:@"stale"]) {
        if (![@[@"none", @"silent", @"notDelivered"] containsObject:row]) row = @"stale";
    } else if ([kind isEqual:@"blocked"] || [kind isEqual:@"answer"]) {
        NSArray *words = @[@"verified", @"previous", @"incomplete", @"unknown", @"running", @"stalled"];
        BOOL blocked = [kind isEqual:@"blocked"], word = !blocked && event[@"look"] && [words containsObject:event[@"look"]];
        row = blocked ? @"blocked" : word ? event[@"look"] : @"stale";
        BOOL bad = blocked || [row isEqual:@"running"] || [row isEqual:@"stalled"];
        if (LookTakesGoOn(row, [event[@"tapped"] isEqual:@YES])) gone = YES;
        else if (word && !bad) gone = NO;
        // An answer without a word we know says nothing, and nothing from before it counts.
        if (!blocked && !word) choice = NO;
    } else {
        return look;
    }
    // A choice ends with the row it was made on; only "no answer" after another row that knows nothing tells nothing new.
    NSArray *nothing = @[@"none", @"stale", @"silent", @"notDelivered"];
    if (![row isEqual:before] && !([nothing containsObject:before] && ([row isEqual:@"silent"] || [row isEqual:@"notDelivered"]))) choice = NO;
    if (gone) choice = NO;
    NSMutableArray *goneList = [LookGoneList(look) mutableCopy];
    [goneList removeObject:device];
    if (gone) [goneList addObject:device];
    // Stale after running or stalled, or still the same such stale row.
    held = [row isEqual:@"stale"] && ([before isEqual:@"running"] || [before isEqual:@"stalled"] || ([before isEqual:@"stale"] && held));
    NSMutableArray *heldList = [LookHeldList(look) mutableCopy];
    [heldList removeObject:device];
    if (held) [heldList addObject:device];
    return @{@"device":device, @"row":row, @"choice":@(choice), @"goOnGone":goneList, @"staleHeld":heldList};
}

BOOL TIOOTAWizardLookSettled(NSDictionary *look, NSString *device) {
    look = Dictionary(look);
    if (![device isKindOfClass:NSString.class] || !device.length || ![look[@"device"] isEqual:device]) return NO;
    return [LookRow(look)[@"good"] boolValue] || ([look[@"choice"] boolValue] && LookGoOn(look));
}

NSString *TIOOTAWizardLookRow(NSDictionary *look, NSString *device) {
    id row = LookFor(Dictionary(look), device)[@"row"];
    return [row isKindOfClass:NSString.class] ? row : @"none";
}

NSDictionary *TIOOTAWizardLookHold(NSString *hold) {
    NSDictionary *text = @{@"otherGlasses":@"ota.installer.otherGlasses", @"busy":@"ota.look.busy", @"stuck":@"ota.look.onItsWay", @"asking":@"ota.look.reading", @"askingSelf":@"ota.look.reading"};
    NSMutableDictionary *view = [@{@"text":@[text[hold] ?: @"ota.look.changed"], @"settled":@NO, @"hold":hold ?: @""} mutableCopy];
    if ([hold isEqual:@"askingSelf"]) view[@"check"] = @"ota.look.check";
    return view;
}

NSDictionary *TIOOTAWizardLookView(NSDictionary *look, BOOL known) {
    look = Dictionary(look);
    NSDictionary *row = LookRow(look); NSString *goOn = LookGoOn(look), *name = look[@"row"];
    NSMutableArray<NSString *> *text = [row[@"text"] mutableCopy] ?: [NSMutableArray array];
    if (known && [name isEqual:@"silent"]) [text setArray:@[@"ota.look.silentKnown"]];
    if (!goOn && row[@"goOn"] && !LookHeld(look)) [text addObject:@"ota.look.wayOut"];
    NSMutableDictionary *view = [@{@"text":text, @"check":name && ![name isEqual:@"none"] ? @"ota.look.again" : @"ota.look.check",
        @"settled":@(TIOOTAWizardLookSettled(look, look[@"device"]))} mutableCopy];
    if (goOn) view[@"goOn"] = [goOn isEqual:@"anyway"] ? @"ota.look.goOnAnyway" : @"ota.look.goOn";
    if ([goOn isEqual:@"check"]) {
        NSArray *confirm = @[@"ota.look.confirm.title", @"ota.look.confirm.message"];
        view[@"confirm"] = known ? [confirm arrayByAddingObject:@"ota.look.confirm.known"] : confirm;
    }
    return view;
}
