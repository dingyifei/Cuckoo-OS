#import "OTAWizardModel.h"
#import "ExperimentalOTAFlash.h"
#import "InstallerMark.h"
#import "TIOLanguage.h"
#import "HostCompatibility.h"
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

static NSString *FolderText(id folder) {
    if (![folder isKindOfClass:NSDictionary.class]) return @"";
    if (![folder[@"readable"] isEqual:@YES]) return TIOText(@"ota.folder.unreadable");
    NSArray *names = [folder[@"unexpected"] isKindOfClass:NSArray.class] ? folder[@"unexpected"] : @[];
    if (!names.count) return @"";
    NSArray *shown = names.count > 5 ? [[names subarrayWithRange:NSMakeRange(0, 5)] arrayByAddingObject:@"…"] : names;
    return [NSString stringWithFormat:TIOText(@"ota.folder.unexpected"), [shown componentsJoinedByString:@", "]];
}

NSDictionary *TIOOTAWizardSnapshot(NSDictionary *inputs) {
    NSDictionary *source = Dictionary(inputs);
    NSDictionary *flash = Dictionary(source[@"flash"]);
    NSDictionary *feed = Dictionary(source[@"feed"]);
    NSDictionary *guard = Dictionary(source[@"guard"]);
    NSDictionary *prefs = Dictionary(source[@"prefs"]);
    NSInteger stage = [flash[@"stage"] integerValue];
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
    TIOOTACheck downloadSource = eligible && running ?
        (healthy ? TIOOTACheckOK : TIOOTACheckPending) : TIOOTACheckFail;
    TIOOTACheck protect = flashBuild && [guard[@"transportHookReady"] boolValue] ? TIOOTACheckOK : TIOOTACheckFail;
    TIOAutoUpdateState autoState = TIOOTAAutoUpdateState(prefs);
    TIOOTACheck autoUpdate = autoState == TIOAutoUpdateOff ? TIOOTACheckOK : TIOOTACheckAction;
    // Glasses that run the version already: nothing for the owner to fix before an install, and how it should be after one.
    NSString *already = [flash[@"alreadyRuns"] isKindOfClass:NSString.class] ? flash[@"alreadyRuns"] : @"";
    TIOOTACheck version = already.length ? (stage ? TIOOTACheckOK : TIOOTACheckFail) : [flash[@"recentTargetVersionRead"] boolValue] ? TIOOTACheckOK : TIOOTACheckAction;
    TIOOTACheck directory = source[@"directoryOK"] == nil ? TIOOTACheckPending :
        [source[@"directoryOK"] boolValue] ? TIOOTACheckOK : TIOOTACheckFail;

    BOOL installerNeeded = [flash[@"installerCheck"] boolValue] && stage == 0;   // the authorization has used the answer up
    NSDictionary *mark = Dictionary(source[@"installer"]);
    TIOInstallerStand stand = [Number(mark[@"stand"], @(TIOInstallerStandNotRead)) integerValue];
    TIOOTACheck installer = !installerNeeded || stand == TIOInstallerStandA ? TIOOTACheckOK :
        stand == TIOInstallerStandReading ? TIOOTACheckPending :
        stand == TIOInstallerStandNotRead || stand == TIOInstallerStandNotKnown ? TIOOTACheckAction : TIOOTACheckFail;
    NSInteger installerTap = installer == TIOOTACheckAction ? 1 : installer == TIOOTACheckPending ? 2 : 0;

    // The C40 stops. An unknown host (flash knownHost NO) and an unrecognised update request (feed foreignRequests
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
    // On the full host the stock firmware page offers an update only while the loopback feed serves one,
    // that is while the download window is open. A stock OTA folder left by an earlier flash passes the
    // directory check but does not make the page offer anything, so step 2 is never skipped there.
    BOOL downloadRequired = [flash[@"fullHost"] boolValue];
    // An authorization that ended unused left its reason on step 3, so the page opens there again. Only the recorded reason counts, never
    // "nothing is authorized": after a restart in the middle of a transfer that is so too, and then parts may have been sent.
    NSString *revoked = stage == 0 && [flash[@"revoked"] isKindOfClass:NSString.class] ? flash[@"revoked"] : @"";
    BOOL backToInstall = revoked.length && installerNeeded && directory == TIOOTACheckOK;
    // What step 3 says about it: the reason, until the installer row is done; then what is left to do, which this alone does not allow.
    NSString *installText = lasting ? revoked : !revoked.length ? @"" : canAuthorize ? TIOText(@"ota.install.again") : installer == TIOOTACheckOK ? @"" : revoked;
    NSInteger suggestedStep = stage >= 1 ? 3 : !canContinue ? 1 : backToInstall ? 3 : downloadRequired || directory != TIOOTACheckOK ? 2 : 3;
    NSMutableDictionary *snapshot = [@{
        @"package": @(package), @"source": @(downloadSource), @"protect": @(protect),
        @"autoUpdate": @(autoUpdate), @"version": @(version), @"alreadyRuns": already, @"directory": @(directory),
        @"downloadRequired": @(downloadRequired),
        @"installerNeeded": @(installerNeeded), @"installer": @(installer), @"installerTap": @(installerTap),
        @"installerText": [mark[@"text"] isKindOfClass:NSString.class] ? mark[@"text"] : TIOText(TIOInstallerStandText(stand)),
        @"autoUpdateState": @(autoState), @"autoUpdateFixable": @(TIOOTAAutoUpdateFixable(prefs)),
        @"downloadArmed": @([feed[@"armed"] boolValue]),
        @"downloadSecondsLeft": Number(feed[@"remainingSeconds"], @0),
        @"phase": @(phase), @"stage": Number(flash[@"stage"], @0),
        @"validatedSlices": Number(flash[@"validatedSlices"], @0),
        @"failure": [flash[@"failure"] isKindOfClass:NSString.class] ? flash[@"failure"] : @"",
        @"revoked": revoked, @"installText": installText,
        @"folderText": stage == 0 ? FolderText(source[@"folder"]) : @"",
        @"canDownload": @(canDownload), @"canContinueFromCheck": @(canContinue),
        @"canAuthorize": @(canAuthorize), @"suggestedStep": @(suggestedStep),
        @"stop": @(stop), @"stopKinds": stopKinds, @"lastingStops": lastingStops, @"stopMessage": [firstMessage isKindOfClass:NSString.class] ? firstMessage : @""
    } mutableCopy];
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

NSString *TIOOTAWizardRestartText(NSString *profile) {
    return [profile isEqual:TIO_HOST_PROFILE_1037_FULL] ? TIOText(@"ota.install.after.recorder") : TIOText(@"ota.install.after");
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

NSString *TIOOTAWizardPackageNote(NSDictionary *package, NSArray<NSDictionary *> *packages) {
    if (![package[@"kind"] isEqual:@"STOCK"]) return @"";
    if ([package[@"otaVersion"] isEqual:@"Strix OS 1.0.6.11"]) return TIOText(@"ota.package.stockNote");
    for (NSDictionary *p in packages) if (![p[@"kind"] isEqual:@"STOCK"]) return @"";
    return packages.count ? TIOText(@"ota.package.stockOnlyNote") : @"";
}

NSString *TIOOTAFormatClock(NSInteger seconds) {
    NSInteger bounded = MAX(0, seconds);
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(bounded / 60), (long)(bounded % 60)];
}

NSArray<NSString *> *TIOOTAWizardFixtureNames(void) {
    return @[@"unavailable", @"missing-key", @"auto-on", @"ready-download", @"download-open",
             @"stale-version", @"ready-authorize", @"authorized", @"installing", @"failed", @"full-directory",
             @"installer-read", @"installer-b"];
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
    NSInteger stage = authorized ? 1 : installing ? 2 : failed ? 3 : 0;
    BOOL directoryReady = staleVersion || readyAuthorize || fullHostDirectory || installerRead || installerB || stage >= 1;
    BOOL recentVersion = readyAuthorize || installerRead || installerB || stage >= 1;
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
    return fixture;
}
