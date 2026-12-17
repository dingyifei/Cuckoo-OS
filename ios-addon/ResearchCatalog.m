#import "ResearchCatalog.h"
#import "TIOLanguage.h"
#import "FirmwarePins.h"
#import "HostCompatibility.h"

NSString *const TIOHubPageHome=@"";
NSString *const TIOHubPageGlasses=@"glasses";
NSString *const TIOHubPageSettings=@"settings";
NSString *const TIOHubPageDeveloper=@"developer";

typedef struct {
    __unsafe_unretained NSString *key;
    __unsafe_unretained NSString *icon;
    NSInteger tint;
    __unsafe_unretained NSString *page;
    TIOHubGroup group;
    __unsafe_unretained NSString *code;
    TIOFeature feature;     // shown only where this one is on (FeatureList.h)
} TIOHubRowDefinition;

// Page by page, group by group, in the order they are shown. The only dynamic code is the OTA build name, resolved below.
static const TIOHubRowDefinition Rows[] = {
    // Home: what the glasses are doing and what you can start.
#if TIO_MAPKIT_ENABLED
    {@"navigation", @"location.north.line", 0, @"", TIOHubGroupTiles, @"TNV1", TIOFeature_navigation},
#endif
    {@"camera", @"camera", 0, @"", TIOHubGroupTiles, @"TCM1", TIOFeature_camera},
    {@"focus", @"timer", 0, @"", TIOHubGroupTiles, @"", TIOFeature_focus},
    {@"music", @"music.note", 2, @"", TIOHubGroupTiles, @"TMU1", TIOFeature_music},
    {@"localTranslation", @"character.bubble", 2, @"", TIOHubGroupTiles, @"", TIOFeature_localTranslation},
    {@"recordings", @"waveform.circle", 2, @"", TIOHubGroupTiles, @"", TIOFeature_recordings},

    // Glasses: the device, its state and everything stored on it.
    {@"experimentalOTA", @"arrow.down.circle", 0, @"glasses", TIOHubGroupFirmware, @"", TIOFeature_base},
    {@"menuLayout", @"square.grid.3x3", 0, @"glasses", TIOHubGroupOnGlasses, @"", TIOFeature_menu},
    {@"dashboardEditor", @"rectangle.3.group", 0, @"glasses", TIOHubGroupOnGlasses, @"TCE1", TIOFeature_cards},
    {@"developerApps", @"square.stack.3d.up", 0, @"glasses", TIOHubGroupOnGlasses, @"TAP1", TIOFeature_apps},
    {@"reminders", @"checkmark.circle", 0, @"glasses", TIOHubGroupOnGlasses, @"", TIOFeature_reminders},
    {@"glassesLanguage", @"textformat", 0, @"glasses", TIOHubGroupOnGlasses, @"", TIOFeature_glassesLanguage},
    {@"textSize", @"textformat.size", 0, @"glasses", TIOHubGroupOnGlasses, @"", TIOFeature_menu},
    {@"glassesLock", @"lock", 0, @"glasses", TIOHubGroupProtect, @"", TIOFeature_lock},
    {@"chargeLimit", @"bolt.circle", 0, @"glasses", TIOHubGroupProtect, @"", TIOFeature_chargeLimit},
    {@"glassesBattery", @"battery.75percent", 0, @"glasses", TIOHubGroupDetails, @"", TIOFeature_battery},

    // Settings: the phone app and the assistant.
    {@"mode", @"sparkles", 1, @"settings", TIOHubGroupAssistant, @"", TIOFeature_voice},
    // Custom model's page has Deep thinking and Test connection; Web search's page has Test search.
    {@"api", @"cube", 1, @"settings", TIOHubGroupAssistant, @"", TIOFeature_voice},
    // Hermes' page (HermesUI.m): the connection, the switch, what it works on and its last answers.
    {@"hermes", @"paperplane", 1, @"settings", TIOHubGroupAssistant, @"", TIOFeature_voice},
    {@"search", @"globe", 1, @"settings", TIOHubGroupAssistant, @"", TIOFeature_webSearch},
    {@"knowledge", @"books.vertical", 1, @"settings", TIOHubGroupAssistant, @"", TIOFeature_knowledge},
    {@"aboutMe", @"person.text.rectangle", 1, @"settings", TIOHubGroupAssistant, @"", TIOFeature_voice},
    {@"tts", @"speaker.wave.2", 1, @"settings", TIOHubGroupVoice, @"", TIOFeature_voice},
    // "Pause music for the assistant" (AssistantAudio.h): the only row for that setting.
    {@"pauseMusic", @"pause.circle", 1, @"settings", TIOHubGroupVoice, @"", TIOFeature_assistantAudio},
    {@"ttsSpeed", @"speedometer", 1, @"settings", TIOHubGroupVoice, @"", TIOFeature_voice},
    {@"exit", @"waveform", 1, @"settings", TIOHubGroupVoice, @"", TIOFeature_voice},
    {@"capture", @"square.and.arrow.down", 2, @"settings", TIOHubGroupPrivacy, @"", TIOFeature_voice},
    {@"history", @"clock.arrow.circlepath", 1, @"settings", TIOHubGroupPrivacy, @"", TIOFeature_voice},
    {@"archive", @"square.and.arrow.up", 2, @"settings", TIOHubGroupPrivacy, @"", TIOFeature_voice},
    {@"language", @"textformat", 0, @"settings", TIOHubGroupApp, @"", TIOFeature_base},
    {@"tray", @"dock.rectangle", 0, @"settings", TIOHubGroupApp, @"", TIOFeature_tray},
    {@"about", @"info.circle", 3, @"settings", TIOHubGroupAbout, @"", TIOFeature_base},
    {@"developer", @"hammer", 3, @"settings", TIOHubGroupAbout, @"", TIOFeature_base},

    // Developer, at the bottom of Settings.
#if TIO_WIRE_LOG
    {@"wireLog", @"record.circle", 3, @"developer", TIOHubGroupLogs, @"", TIOFeature_base},
#endif
    {@"glassesLog", @"doc.text.magnifyingglass", 3, @"developer", TIOHubGroupLogs, @"", TIOFeature_crashRecord},
    {@"sensorLog", @"sensor", 3, @"developer", TIOHubGroupLogs, @"", TIOFeature_sensorLog},
    {@"flashDump", @"internaldrive", 3, @"developer", TIOHubGroupLogs, @"", TIOFeature_flashCopy},
    {@"status", @"checkmark.shield", 3, @"developer", TIOHubGroupStatus, @"", TIOFeature_base},
    {@"languageStatus", @"character.bubble", 3, @"developer", TIOHubGroupStatus, @"", TIOFeature_glassesLanguage},
    {@"diagnosticsRuntime", @"gauge.with.dots.needle.67percent", 3, @"developer", TIOHubGroupStatus, @"TDG1", TIOFeature_status},
    {@"glassesShell", @"terminal", 3, @"developer", TIOHubGroupStatus, @"", TIOFeature_glassesShell},
    {@"tools", @"wrench.and.screwdriver", 1, @"developer", TIOHubGroupStatus, @"", TIOFeature_voice},
    {@"prompt", @"text.bubble", 1, @"developer", TIOHubGroupStatus, @"", TIOFeature_voice},
    {@"cameraCounters", @"camera.viewfinder", 3, @"developer", TIOHubGroupStatus, @"", TIOFeature_camera},
    {@"notifCounts", @"bell", 3, @"developer", TIOHubGroupStatus, @"", TIOFeature_notifCounts},
    // The test responder, which Answer with no longer lists.
    {@"testReplies", @"dice", 3, @"developer", TIOHubGroupTests, @"", TIOFeature_voice},
    {@"ttsTest", @"play.circle", 3, @"developer", TIOHubGroupTests, @"", TIOFeature_voice},
    {@"todoTest", @"checklist", 3, @"developer", TIOHubGroupTests, @"", TIOFeature_todoCreate},
    {@"batteryLab", @"battery.100percent.bolt", 3, @"developer", TIOHubGroupLabs, @"", TIOFeature_battery},
#if TIO_APPLE_AI
    {@"appleAI", @"sparkles", 3, @"developer", TIOHubGroupLabs, @"", TIOFeature_appleAI},
#endif
    {@"testBench", @"testtube.2", 3, @"developer", TIOHubGroupLabs, @"TMU1 TFP1 TDC1", TIOFeature_music},
#if TIO_IMAGE_RX_LAB && TIO_DISPLAY_PHONE
    {@"displayPhone", @"rectangle.connected.to.line.below", 3, @"developer", TIOHubGroupLabs, @"PHONE 06", TIOFeature_display},
#endif
#if TIO_IMAGE_RX_LAB
    {@"imageRXLab", @"photo", 3, @"developer", TIOHubGroupLabs, @"N8W FIX 01", TIOFeature_imageUpload},
    {@"clenchLab", @"waveform.and.magnifyingglass", 3, @"developer", TIOHubGroupLabs, @"CLENCH A1", TIOFeature_clench},
#endif
    {@"dashboardCard", @"chart.bar.xaxis", 3, @"developer", TIOHubGroupLabs, @"TDC1", TIOFeature_cards},
    {@"a2ui", @"rectangle.on.rectangle", 3, @"developer", TIOHubGroupLabs, @"A2UI 7392/8642", TIOFeature_cards},
    {@"subtitleHUD", @"text.bubble", 3, @"developer", TIOHubGroupLabs, @"v1.1", TIOFeature_captions},
    {@"firmwareExport", @"square.and.arrow.up.on.square", 0, @"developer", TIOHubGroupTools, @"", TIOFeature_base},
    {@"featureCodes", @"list.bullet.rectangle", 3, @"developer", TIOHubGroupTools, @"", TIOFeature_base},
};

static NSString *FirmwareCode(void) {
    id value = [NSBundle.mainBundle objectForInfoDictionaryKey:@"TIOExperimentalOTABuild"];
    if (![value isKindOfClass:NSString.class]) return TIO_FW_DEFAULT_NAME;
    NSRegularExpression *pattern = [NSRegularExpression regularExpressionWithPattern:@"^TMG[0-9]+$" options:0 error:NULL];
    NSString *code = value;
    return [pattern firstMatchInString:code options:0 range:NSMakeRange(0, code.length)] ? code : TIO_FW_DEFAULT_NAME;
}

static NSDictionary *RowDictionary(const TIOHubRowDefinition *row, NSString *page, TIOHubGroup group) {
    NSString *code = [row->key isEqualToString:@"experimentalOTA"] ? FirmwareCode() : row->code;
    NSString *title = TIOText([@"hub.row." stringByAppendingString:row->key]);
    return @{@"key":row->key, @"title":title, @"icon":row->icon, @"tint":@(row->tint), @"page":page, @"group":@(group), @"code":code};
}

// The firmware export row exists only on the known hosts. On the download-only host (1.0.21 or 1.0.37) it and the language row are the
// whole root list, plus the wire log row when the build has it (TIO_WIRE_LOG=1): the recorder is passive and only reads
// the channel. That host gets no other row and no other page: no TMG flash wizard, no feature rows. The full host
// ("ios1021") gets every row, the export row under Developer > Tools. Everything else (no profile: the UI preview, the
// Mac tests, or an app that is not the supported host) is the base catalog without the export row; on such an app the
// feature hooks stay off anyway, because they require the full host's pinned image.
// Today's order on that host: the export, the language, then the wire log.
static NSArray<NSString *> *DownloadOnlyKeys(void) {
#if TIO_WIRE_LOG
    return @[@"firmwareExport", @"language", @"wireLog"];
#else
    return @[@"firmwareExport", @"language"];
#endif
}

// The full 1.0.37 host shows the pages with the rows whose feature is on there (FeatureList.h).
static BOOL FullHost1037(NSString *profile) {return [profile isEqual:TIO_HOST_PROFILE_1037_FULL];}
BOOL TIOHubIsFlat(NSString *profile) {return TIOHostProfileIsDownloadOnly(profile);}

// Until the glasses' language is on for 1.0.37, the choice is for our pages only.
NSString *TIOHubLanguageFooter(NSString *profile) {return FullHost1037(profile) && !TIOFeatureOnForProfile(TIOFeature_glassesLanguage, profile) ? TIOText(@"hub.language.footer.recorder") : TIOText(@"hub.language.footer");}

NSArray<NSDictionary *> *TIOHubCatalog(void) {return TIOHubCatalogForProfile(nil);}

// A tile's title fits one line, so every tile on Home has the same height. Each is its row's title: a function has one
// name on every screen (Live captions on its tile, its page and its notices alike).
NSString *TIOHubTileTitle(NSDictionary *row) {
    return row[@"title"];
}

NSArray<NSDictionary *> *TIOHubCatalogForProfile(NSString *profile) {
    BOOL fullHost = [profile isEqualToString:@"ios1021"];
    NSUInteger count = sizeof(Rows)/sizeof(Rows[0]);
    NSMutableArray<NSDictionary *> *catalog = [NSMutableArray arrayWithCapacity:count];
    if (TIOHubIsFlat(profile)) {
        for (NSString *key in DownloadOnlyKeys()) {
            for (NSUInteger index = 0; index < count; index++) {
                if (![Rows[index].key isEqualToString:key]) continue;
                [catalog addObject:RowDictionary(&Rows[index], TIOHubPageHome, TIOHubGroupList)];
            }
        }
        return catalog;
    }
    if (FullHost1037(profile)) return TIOHubRowsWhere(^BOOL(TIOFeature feature) {return TIOFeatureOnForProfile(feature, profile);});
    for (NSUInteger index = 0; index < count; index++) {
        const TIOHubRowDefinition *row = &Rows[index];
        if (!fullHost && [row->key isEqualToString:@"firmwareExport"]) continue;
        [catalog addObject:RowDictionary(row, row->page, row->group)];
    }
    return catalog;
}

// The paged catalog with the rows whose feature is on. The firmware export reads the 1.0.21 app's own files, so it is never here.
NSArray<NSDictionary *> *TIOHubRowsWhere(BOOL (^on)(TIOFeature feature)) {
    NSMutableArray<NSDictionary *> *rows = [NSMutableArray new];
    for (NSUInteger index = 0; index < sizeof(Rows)/sizeof(Rows[0]); index++) {
        const TIOHubRowDefinition *row = &Rows[index];
        if (on(row->feature) && ![row->key isEqualToString:@"firmwareExport"]) [rows addObject:RowDictionary(row, row->page, row->group)];
    }
    return rows;
}

NSInteger TIOHubFeatureOfKey(NSString *key) {
    for (NSUInteger index = 0; index < sizeof(Rows)/sizeof(Rows[0]); index++) if ([Rows[index].key isEqualToString:key]) return Rows[index].feature;
    return -1;
}

BOOL TIOHubKeyUsesGlasses(NSString *key) {
    if ([key isEqualToString:@"cameraCounters"]) return NO;   // numbers the phone keeps
    switch (TIOHubFeatureOfKey(key)) {
        case TIOFeature_flashCopy: case TIOFeature_glassesShell: case TIOFeature_clench: case TIOFeature_crashRecord: case TIOFeature_sensorLog: case TIOFeature_lock:
        case TIOFeature_battery: case TIOFeature_chargeLimit: case TIOFeature_menu: case TIOFeature_display: case TIOFeature_apps:
        case TIOFeature_camera: case TIOFeature_focus: case TIOFeature_cards: case TIOFeature_music: case TIOFeature_navigation:
        case TIOFeature_captions: case TIOFeature_imageUpload: case TIOFeature_reminders: return YES;
        default: return NO;   // Glasses runtime has its own tap, the language choice and the assistant work on the phone
    }
}

NSString *TIOHubGroupTitle(TIOHubGroup group) {
    switch (group) {
        case TIOHubGroupFirmware: return TIOText(@"hub.group.firmware");
        case TIOHubGroupOnGlasses: return TIOText(@"hub.group.onGlasses");
        case TIOHubGroupProtect: return TIOText(@"hub.group.protect");
        case TIOHubGroupAssistant: return TIOText(@"hub.group.assistant");
        case TIOHubGroupVoice: return TIOText(@"hub.group.voice");
        case TIOHubGroupPrivacy: return TIOText(@"hub.group.privacy");
        case TIOHubGroupApp: return TIOText(@"hub.group.app");
        case TIOHubGroupLogs: return TIOText(@"hub.group.logs");
        case TIOHubGroupStatus: return TIOText(@"hub.group.status");
        case TIOHubGroupTests: return TIOText(@"hub.group.tests");
        case TIOHubGroupLabs: return TIOText(@"hub.group.labs");
        case TIOHubGroupTools: return TIOText(@"hub.group.tools");
        case TIOHubGroupTiles: case TIOHubGroupDetails: case TIOHubGroupAbout: case TIOHubGroupList: return @"";
    }
    return @"";
}

// A footer only for a consequence: what leaves the phone, what changes on the glasses.
NSString *TIOHubGroupFooter(TIOHubGroup group) {return group == TIOHubGroupLabs ? TIOText(@"hub.group.labs.footer") : @"";}

NSArray<NSDictionary *> *TIOHubSections(NSString *page) {return TIOHubSectionsForProfile(page, nil);}

NSArray<NSDictionary *> *TIOHubSectionsForProfile(NSString *page, NSString *profile) {
    NSString *target = page ?: TIOHubPageHome;
    NSMutableArray<NSDictionary *> *sections = [NSMutableArray new];
    NSMutableDictionary<NSNumber *, NSMutableArray *> *byGroup = [NSMutableDictionary new];
    for (NSDictionary *row in TIOHubCatalogForProfile(profile)) {
        if (![row[@"page"] isEqualToString:target]) continue;
        NSMutableArray *rows = byGroup[row[@"group"]];
        if (!rows) {
            rows = [NSMutableArray new]; byGroup[row[@"group"]] = rows;
            TIOHubGroup group = [row[@"group"] integerValue];
            [sections addObject:@{@"group":row[@"group"], @"title":TIOHubGroupTitle(group), @"footer":TIOHubGroupFooter(group), @"rows":rows}];
        }
        [rows addObject:row];
    }
    return sections;
}

NSString *TIOHubPageOfKey(NSString *key, NSString *profile) {
    for (NSDictionary *row in TIOHubCatalogForProfile(profile)) if ([row[@"key"] isEqualToString:key]) return row[@"page"];
    return nil;
}

NSString *TIOHubPageTitle(NSString *page, NSString *profile) {
    if (!page.length) return TIOText(@"hub.title");
    if ([page isEqualToString:TIOHubPageGlasses]) return TIOText(@"hub.page.glasses");
    if ([page isEqualToString:TIOHubPageSettings]) return TIOText(@"hub.page.settings");
    for (NSDictionary *row in TIOHubCatalogForProfile(profile)) if ([row[@"key"] isEqualToString:page]) return row[@"title"];
    return TIOText(@"hub.title");
}

NSArray<NSString *> *TIOHubPathToPage(NSString *page, NSString *profile) {
    NSString *target = page ?: TIOHubPageHome;
    if (!TIOHubSectionsForProfile(target, profile).count) return nil;
    NSMutableArray<NSString *> *path = [NSMutableArray arrayWithObject:target];
    // Glasses and Settings are opened from Home itself (the status card and the gear); any other page by its row.
    while ([path.firstObject length]) {
        NSString *current = path.firstObject;
        NSString *parent = [@[TIOHubPageGlasses, TIOHubPageSettings] containsObject:current] ? TIOHubPageHome : TIOHubPageOfKey(current, profile);
        if (!parent || [path containsObject:parent]) return nil;
        [path insertObject:parent atIndex:0];
    }
    return path;
}

// Value text is bounded by composed characters so a model name or diagnostic cannot split an emoji or exceed the
// per-language budget of the value slot.
static NSString *Bounded(NSString *value) {
    if (![value isKindOfClass:NSString.class] || !value.length) return nil;
    NSUInteger limit = [TIOUILanguage() hasPrefix:@"zh"] ? 20 : 40;
    __block NSUInteger count=0, end=0, beforeLast=0;
    [value enumerateSubstringsInRange:NSMakeRange(0,value.length)
                             options:NSStringEnumerationByComposedCharacterSequences
                          usingBlock:^(NSString *part, NSRange range, NSRange enclosing, BOOL *stop) {
        if (count == limit) { *stop=YES; return; }
        beforeLast=end; count++; end=NSMaxRange(range);
    }];
    if (end == value.length) return value;
    // The ellipsis is part of the limit.
    return [[value substringToIndex:beforeLast] stringByAppendingString:@"…"];
}

static NSString *LanguageName(NSString *code) {
    return TIOText([@"hub.status.language." stringByAppendingString:[@[@"auto",@"en",@"zh"] containsObject:code] ? code : @"auto"]);
}

NSString *TIOHubValue(NSString *key, NSDictionary *facts) {
    NSString *value = nil;
    if ([key isEqual:@"language"]) value = LanguageName(facts[@"language"]);
    else if ([key isEqual:@"glassesLanguage"]) {
        // The link says "acked" only after these glasses stored the language it sent (LanguageFlag.m); any other state
        // (idle, sending, unsupported, a refusal) means no language is confirmed for the glasses connected now.
        NSDictionary *flag = facts[@"glassesLanguage"];
        BOOL confirmed = [flag isKindOfClass:NSDictionary.class] && [flag[@"state"] isEqual:@"acked"];
        value = confirmed ? LanguageName([flag[@"lang"] integerValue] == 1 ? @"zh" : @"en") : TIOText(@"hub.status.glassesLanguage.unsynced");
    } else if ([key isEqual:@"mode"]) {
        // What answers now (Addon.m passes TIOAnswerModeInEffect): -1 when a question gets only an error reply.
        NSInteger mode = [facts[@"mode"] integerValue];
        NSString *kind = mode < 0 ? @"none" : mode == 1 ? @"test" : mode == 2 ? @"custom" : mode == 4 ? @"hermes" : @"official";
#if TIO_APPLE_AI
        if (mode == 3) kind = @"apple";
#endif
        value = TIOText([@"hub.status.mode." stringByAppendingString:kind]);
    } else if ([key isEqual:@"api"]) value = [facts[@"model"] length] ? facts[@"model"] : TIOText(@"hub.status.api.unset");
    else if ([key isEqual:@"hermes"]) value = TIOText([facts[@"hermesReady"] boolValue] ? @"hub.status.aboutMe.set" : @"hub.status.api.unset");
    else if ([key isEqual:@"search"]) value = TIOText(![facts[@"searchKey"] boolValue] ? @"hub.status.search.nokey" : [facts[@"searchOn"] boolValue] ? @"hub.status.on" : @"hub.status.off");
    else if ([key isEqual:@"knowledge"]) value = [facts[@"knowledgeAgent"] length] ? facts[@"knowledgeAgent"] : TIOText(@"hub.status.off");
    else if ([key isEqual:@"aboutMe"]) value = TIOText([facts[@"aboutMe"] length] ? @"hub.status.aboutMe.set" : @"hub.status.api.unset");
    else if ([key isEqual:@"ttsSpeed"]) value = [NSString stringWithFormat:@"%.3g×", [facts[@"ttsSpeed"] doubleValue]];
    else if ([key isEqual:@"history"]) {NSString *format = TIOText(@"hub.status.history"); value = [NSString stringWithFormat:format, (unsigned long)[facts[@"history"] unsignedIntegerValue]];}
    else if ([key isEqual:@"exit"]) value = TIOText(@"hub.status.exit.unavailable");
    else if ([key isEqual:@"status"]) value = TIOText([facts[@"hooks"] boolValue] ? @"hub.status.status.ok" : @"hub.status.status.off");
    else if ([key isEqual:@"focus"]) {
        NSInteger remaining = (NSInteger)ceil([facts[@"focusRemaining"] doubleValue]);
        NSString *running = TIOText(@"hub.status.focus.running"), *idle = TIOText(@"hub.status.focus.idle");
        if (remaining > 0) value = [NSString stringWithFormat:running, [NSString stringWithFormat:@"%ld:%02ld", (long)(remaining/60), (long)(remaining%60)]];
        else value = [NSString stringWithFormat:idle, (long)MAX(1, [facts[@"focusMinutes"] integerValue] ?: 25)];
    } else if ([key isEqual:@"music"]) {
        // Only what the player follows now (TMMusicHubFacts); with no fact the tile has no state line.
        id playing = facts[@"musicPlaying"];
        if ([playing isKindOfClass:NSNumber.class]) value = TIOText([playing boolValue] ? @"music.status.playing" : @"music.status.paused");
    } else if ([key isEqual:@"recordings"]) {
        // The Recordings page's Audio list, counted (TIORecordingsCountAudio); none: its empty state's words.
        id files = facts[@"recordingFiles"];
        if ([files isKindOfClass:NSNumber.class] && [files integerValue] >= 0) {
            NSInteger count = [files integerValue];NSString *many = TIOText(@"hub.status.recordings.many");
            value = count == 0 ? TIOText(@"recordings.audio.empty.title") : count == 1 ? TIOText(@"hub.status.recordings.one") : [NSString stringWithFormat:many, (long)count];
        }
    } else if ([key isEqual:@"languageStatus"]) {
        // LanguageFlag.m's state names are for code and logs; "acked" only after the glasses stored the language.
        NSDictionary<NSString *, NSString *> *words = @{
            @"idle":TIOText(@"hub.status.glassesLanguage.unsynced"), @"sending":TIOText(@"kit.sending"), @"acked":TIOText(@"kit.saved"),
            @"failed":TIOText(@"kit.notSaved"), @"storage":TIOText(@"kit.notSaved"), @"unsupported":TIOText(@"hub.status.languageStatus.noAnswer"),   /* LanguageFlag.m: 3 s of silence, whatever the firmware */
            @"blocked":TIOText(@"hub.status.languageStatus.blocked"), @"unavailable":TIOText(@"hub.status.languageStatus.unavailable")};
        id state = facts[@"languageStatus"];
        if ([state isKindOfClass:NSString.class] && [state length]) value = words[state] ?: TIOText(@"hub.status.languageStatus.unavailable");
    }
    else if ([@[@"glassesLock", @"textSize", @"chargeLimit", @"reminders", @"experimentalOTA", @"firmwareExport", @"appleAI"] containsObject:key]) value = facts[@"text"];
#if TIO_WIRE_LOG
    else if ([key isEqual:@"wireLog"]) value = facts[@"text"];
#endif
    return Bounded(value);
}
