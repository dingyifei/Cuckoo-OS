#import <AppKit/AppKit.h>
#import "ResearchCatalog.h"
#import "TIOLanguage.h"
#include <assert.h>

static NSDictionary *RowForKey(NSArray<NSDictionary *> *catalog, NSString *key) {
    for (NSDictionary *row in catalog) if ([row[@"key"] isEqualToString:key]) return row;
    return nil;
}

static void CheckTitles(NSArray<NSDictionary *> *catalog, NSUInteger maxLength) {
    NSRegularExpression *code = [NSRegularExpression regularExpressionWithPattern:@"[A-Z]{2,}[0-9]" options:0 error:NULL];
    for (NSDictionary *row in catalog) {
        NSString *title = row[@"title"];
        assert(title.length > 0 && title.length <= maxLength);
        assert([title rangeOfString:@"·"].location == NSNotFound);
        assert([code numberOfMatchesInString:title options:0 range:NSMakeRange(0,title.length)] == 0);
        // Every row is named by its own hub.row string, under every build flag (Apple AI included).
        NSString *stringKey = [@"hub.row." stringByAppendingString:row[@"key"]];
        assert([title isEqualToString:TIOText(stringKey)]);
        assert(![title isEqualToString:stringKey]);
    }
}

// The pages of the full catalog and their groups, in order: page -> @[@[group, @[keys]], ...]. firmwareExport is in
// Developer > Tools on the full host only. Home has the tiles alone: the Recordings page holds what More and the Lifelog
// page had.
static NSDictionary<NSString *, NSArray *> *ExpectedPages(BOOL fullHost) {
    NSMutableArray *tiles = [NSMutableArray new];
#if TIO_MAPKIT_ENABLED
    [tiles addObject:@"navigation"];
#endif
    [tiles addObjectsFromArray:@[@"camera",@"focus",@"music",@"localTranslation",@"recordings"]];
    NSMutableArray *logs = [NSMutableArray new], *labs = [NSMutableArray arrayWithObject:@"batteryLab"];
#if TIO_WIRE_LOG
    [logs addObject:@"wireLog"];
#endif
    [logs addObjectsFromArray:@[@"glassesLog",@"sensorLog",@"flashDump"]];
#if TIO_APPLE_AI
    [labs addObject:@"appleAI"];
#endif
    [labs addObject:@"testBench"];
#if TIO_IMAGE_RX_LAB && TIO_DISPLAY_PHONE
    [labs addObject:@"displayPhone"];
#endif
#if TIO_IMAGE_RX_LAB
    [labs addObjectsFromArray:@[@"imageRXLab",@"clenchLab"]];
#endif
    [labs addObjectsFromArray:@[@"dashboardCard",@"a2ui",@"subtitleHUD"]];
    NSArray *tools = fullHost ? @[@"firmwareExport",@"featureCodes"] : @[@"featureCodes"];
    return @{
        @"": @[@[@(TIOHubGroupTiles), tiles]],
        @"glasses": @[@[@(TIOHubGroupFirmware), @[@"experimentalOTA"]],
                      @[@(TIOHubGroupOnGlasses), @[@"menuLayout",@"dashboardEditor",@"developerApps",@"reminders",@"glassesLanguage",@"textSize"]],
                      @[@(TIOHubGroupProtect), @[@"glassesLock",@"chargeLimit"]],
                      @[@(TIOHubGroupDetails), @[@"glassesBattery"]]],
        @"settings": @[@[@(TIOHubGroupAssistant), @[@"mode",@"api",@"hermes",@"search",@"knowledge",@"aboutMe"]],
                       @[@(TIOHubGroupVoice), @[@"tts",@"pauseMusic",@"ttsSpeed",@"exit"]],
                       @[@(TIOHubGroupPrivacy), @[@"capture",@"history",@"archive"]],
                       @[@(TIOHubGroupApp), @[@"language",@"tray"]],
                       @[@(TIOHubGroupAbout), @[@"about",@"developer"]]],
        @"developer": @[@[@(TIOHubGroupLogs), logs],
                        @[@(TIOHubGroupStatus), @[@"status",@"languageStatus",@"diagnosticsRuntime",@"glassesShell",@"tools",@"prompt",@"cameraCounters",@"notifCounts"]],
                        @[@(TIOHubGroupTests), @[@"testReplies",@"ttsTest",@"todoTest"]],
                        @[@(TIOHubGroupLabs), labs],
                        @[@(TIOHubGroupTools), tools]],
    };
}
static NSArray<NSString *> *PageOrder(void) {return @[@"", @"glasses", @"settings", @"developer"];}

// One page's groups exactly as expected: group, title, footer, row keys, and each row's page and group fields.
static void CheckPage(NSString *page, NSString *profile, NSArray *expected) {
    NSArray<NSDictionary *> *sections = TIOHubSectionsForProfile(page, profile);
    assert(sections.count == expected.count);
    for (NSUInteger i = 0; i < sections.count; i++) {
        NSDictionary *group = sections[i];TIOHubGroup want = [expected[i][0] integerValue];
        assert([group[@"group"] integerValue] == want);
        assert([group[@"title"] isEqualToString:TIOHubGroupTitle(want)] && [group[@"footer"] isEqualToString:TIOHubGroupFooter(want)]);
        assert([[group[@"rows"] valueForKey:@"key"] isEqual:expected[i][1]]);
        for (NSDictionary *row in group[@"rows"]) assert([row[@"page"] isEqualToString:page] && [row[@"group"] integerValue] == want);
    }
}

static void CheckFullStructure(NSString *profile, BOOL fullHost) {
    NSDictionary<NSString *, NSArray *> *pages = ExpectedPages(fullHost);
    NSArray<NSDictionary *> *catalog = TIOHubCatalogForProfile(profile);
    NSMutableArray<NSString *> *order = [NSMutableArray new];
    for (NSString *page in PageOrder()) {
        CheckPage(page, profile, pages[page]);
        for (NSArray *group in pages[page]) [order addObjectsFromArray:group[1]];
    }
    // The catalog is the pages in navigation order, each key once; no key is on a page not listed above.
    assert([[catalog valueForKey:@"key"] isEqual:order]);
    assert([NSSet setWithArray:order].count == order.count);
    for (NSDictionary *row in catalog) {
        assert([row[@"icon"] length] && [NSImage imageWithSystemSymbolName:row[@"icon"] accessibilityDescription:nil] != nil);
        NSInteger tint = [row[@"tint"] integerValue];assert(tint >= 0 && tint <= 3);
        assert(row[@"code"] != nil);
        assert([TIOHubPageOfKey(row[@"key"], profile) isEqualToString:row[@"page"]]);
        // A row that is not itself a page opens no page; every page is reachable from Home through pages.
        BOOL isPage = [pages.allKeys containsObject:row[@"key"]];
        assert((TIOHubSectionsForProfile(row[@"key"], profile).count > 0) == isPage);
        NSArray *path = TIOHubPathToPage(row[@"page"], profile);
        assert(path.count >= 1 && [path.firstObject isEqualToString:@""] && [path.lastObject isEqualToString:row[@"page"]]);
    }
    assert([TIOHubPathToPage(@"", profile) isEqual:@[@""]]);
    assert([TIOHubPathToPage(@"glasses", profile) isEqual:(@[@"",@"glasses"])]);
    assert([TIOHubPathToPage(@"settings", profile) isEqual:(@[@"",@"settings"])]);
    assert([TIOHubPathToPage(@"developer", profile) isEqual:(@[@"",@"settings",@"developer"])]);
    // The Lifelog page and Home's More group are gone: their rows are segments of the Recordings page, a tile on Home.
    assert(TIOHubPathToPage(@"lifelog", profile) == nil && TIOHubSectionsForProfile(@"lifelog", profile).count == 0);
    assert([TIOHubPageOfKey(@"recordings", profile) isEqualToString:@""] && TIOHubSectionsForProfile(@"recordings", profile).count == 0);
    for (NSString *key in @[@"summary",@"lifelog",@"lifelogText",@"lifelogAudio"]) assert(TIOHubPageOfKey(key, profile) == nil);
    assert(TIOHubPathToPage(@"unknown", profile) == nil && TIOHubSectionsForProfile(@"unknown", profile).count == 0);
    assert(TIOHubPageOfKey(@"unknown", profile) == nil);
    // The firmware row's code is the bundled build's name; Feature codes lists it with the other codes.
    NSRegularExpression *firmware = [NSRegularExpression regularExpressionWithPattern:@"^TMG[0-9]+$" options:0 error:NULL];
    NSString *otaCode = RowForKey(catalog, @"experimentalOTA")[@"code"];
    assert([firmware numberOfMatchesInString:otaCode options:0 range:NSMakeRange(0,otaCode.length)] == 1);
    assert([RowForKey(catalog, @"camera")[@"code"] isEqualToString:@"TCM1"] && ![RowForKey(catalog, @"mode")[@"code"] length]);
    // Only the Labs group has a footer; untitled groups are the tiles, Glasses' and Settings' last groups and the
    // download-only list.
    for (TIOHubGroup group = TIOHubGroupTiles; group <= TIOHubGroupList; group++) {
        BOOL untitled = group == TIOHubGroupTiles || group == TIOHubGroupDetails || group == TIOHubGroupAbout || group == TIOHubGroupList;
        assert((TIOHubGroupTitle(group).length == 0) == untitled);
        assert((TIOHubGroupFooter(group).length > 0) == (group == TIOHubGroupLabs));
    }
}

// Every key of the catalog before this structure, under the same build flags.
static NSSet<NSString *> *OldKeys(BOOL fullHost) {
    NSMutableSet *keys = [NSMutableSet setWithArray:@[@"experimentalOTA",@"camera",@"focus",@"menuLayout",@"glassesLock",@"glassesBattery",@"brightness",
        @"developerApps",@"dashboardEditor",@"language",@"mode",@"api",@"tts",@"ttsSpeed",@"search",@"knowledge",@"assistantMore",@"agent",@"thinking",
        @"exit",@"aboutMe",@"tools",@"prompt",@"history",@"music",@"localTranslation",@"recordings",@"summary",@"lifelog",@"lifelogText",@"lifelogAudio",
        @"capture",@"archive",@"status",@"diagnosticsRuntime",@"glassesLog",@"sensorLog",@"languageStatus",@"dashboardCard",@"testBench",@"a2ui",
        @"apiTest",@"searchTest",@"todoTest",@"ttsTest",@"subtitleHUD"]];
    if (fullHost) [keys addObject:@"firmwareExport"];
#if TIO_MAPKIT_ENABLED
    [keys addObject:@"navigation"];
#endif
#if TIO_APPLE_AI
    [keys addObject:@"appleAI"];
#endif
#if TIO_WIRE_LOG
    [keys addObject:@"wireLog"];
#endif
#if TIO_IMAGE_RX_LAB && TIO_DISPLAY_PHONE
    [keys addObject:@"displayPhone"];
#endif
#if TIO_IMAGE_RX_LAB
    [keys addObjectsFromArray:@[@"imageRXLab",@"clenchLab"]];
#endif
    return keys;
}

// Nothing disappears but the entries removed on purpose: brightness (the Display page has no control), assistantMore
// (the More settings page, whose rows moved to Settings and Developer), agent (the same picker is on the Knowledge page),
// summary, lifelog, lifelogText and lifelogAudio (Transcript cleanup is now an action on a text item and the Lifelog
// rows a segment, all on the page the Recordings tile opens), thinking (Deep thinking is a switch on the Custom model
// page), apiTest (Test connection on that page) and searchTest (Test search on the Web search page). The new rows are
// the ones added on purpose; tray ("Turbo in the tab bar") replaces the hidden press on the tray's TurboIO button,
// Camera counters holds what the camera page printed, testReplies is the test responder that Answer with no longer
// lists, Charge limit opens the Battery page's level list from Glasses, Battery lab holds the Battery page's
// developer tools, and pauseMusic ("Pause music") is the switch for "Pause music for the assistant" (AssistantAudio.h).
// Spotify sign-in (added in C11) went with the Spotify Web API in C38. Flash copy is the read-only flash dump.
// Notification counts is the page of the notification ledger (NotifLedger.h). Hermes is the owner's own agent (HermesUI.h).
// Glasses shell is the read-only command page (GlassesShell.h).
static void CheckAccounting(NSString *profile, BOOL fullHost) {
    NSSet *removed = [NSSet setWithArray:@[@"brightness",@"assistantMore",@"agent",@"summary",@"lifelog",@"lifelogText",@"lifelogAudio",
                                           @"thinking",@"apiTest",@"searchTest"]];
    NSSet *added = [NSSet setWithArray:@[@"glassesLanguage",@"about",@"developer",@"featureCodes",@"tray",@"cameraCounters",@"testReplies",
                                         @"chargeLimit",@"batteryLab",@"pauseMusic",@"flashDump",@"notifCounts",@"reminders",@"textSize",@"hermes",@"glassesShell"]];
    NSSet *now = [NSSet setWithArray:[TIOHubCatalogForProfile(profile) valueForKey:@"key"]];
    NSMutableSet *want = [OldKeys(fullHost) mutableCopy];[want minusSet:removed];[want unionSet:added];
    assert([now isEqualToSet:want]);
    for (NSString *key in OldKeys(fullHost)) assert([now containsObject:key] || [removed containsObject:key]);
    for (NSString *key in removed) assert(![now containsObject:key]);
}

static void CheckDownloadOnly(NSString *profile) {
    // Unchanged from before: the export and the language row, and the passive wire log in a wire log build, as one
    // plain list on the root page; no TMG wizard, no feature row and no other page.
    NSArray<NSDictionary *> *download = TIOHubCatalogForProfile(profile);
#if TIO_WIRE_LOG
    NSArray *keys = @[@"firmwareExport",@"language",@"wireLog"];
#else
    NSArray *keys = @[@"firmwareExport",@"language"];
#endif
    assert([[download valueForKey:@"key"] isEqual:keys]);
    CheckPage(@"", profile, @[@[@(TIOHubGroupList), keys]]);
    assert([TIOHubSectionsForProfile(@"", profile).firstObject[@"title"] isEqualToString:@""]);
    for (NSString *page in @[@"lifelog",@"glasses",@"settings",@"developer",@"assistantMore"]) {
        assert(TIOHubSectionsForProfile(page, profile).count == 0 && TIOHubPathToPage(page, profile) == nil);
    }
    assert(!RowForKey(download, @"experimentalOTA") && !RowForKey(download, @"mode") && !RowForKey(download, @"glassesLanguage"));
    // Pause music follows Read answers aloud: neither is on this host.
    assert(!RowForKey(download, @"tts") && !RowForKey(download, @"pauseMusic"));
    NSDictionary *exportRow = RowForKey(download, @"firmwareExport");
    assert(![exportRow[@"code"] length] && [NSImage imageWithSystemSymbolName:exportRow[@"icon"] accessibilityDescription:nil] != nil);
    assert([TIOHubPathToPage(@"", profile) isEqual:@[@""]] && [TIOHubPageOfKey(@"language", profile) isEqualToString:@""]);
    CheckTitles(download, 28);
}

NSString *TIOHostProfile(void) {return nil;}   // FeatureList.m asks for the running host; here the profile is always given

// Each row's feature, written out: a row under another name would show while its sender is off. Every feature that has a page or a
// switch of its own has a row; the others are named below.
static void CheckFeatures(void) {
    NSDictionary<NSString *, NSArray *> *rowsOf = @{
        @"base":@[@"experimentalOTA",@"language",@"about",@"developer",@"wireLog",@"status",@"firmwareExport",@"featureCodes"],@"status":@[@"diagnosticsRuntime"],
        @"navigation":@[@"navigation"],@"camera":@[@"camera",@"cameraCounters"],@"focus":@[@"focus"],@"music":@[@"music",@"testBench"],@"localTranslation":@[@"localTranslation"],@"recordings":@[@"recordings"],
        @"menu":@[@"menuLayout",@"textSize"],@"cards":@[@"dashboardEditor",@"dashboardCard",@"a2ui"],@"apps":@[@"developerApps"],@"glassesLanguage":@[@"glassesLanguage",@"languageStatus"],
        @"lock":@[@"glassesLock"],@"chargeLimit":@[@"chargeLimit"],@"battery":@[@"glassesBattery",@"batteryLab"],
        @"voice":@[@"mode",@"api",@"hermes",@"aboutMe",@"tts",@"ttsSpeed",@"exit",@"capture",@"history",@"archive",@"tools",@"prompt",@"testReplies",@"ttsTest"],
        @"webSearch":@[@"search"],@"knowledge":@[@"knowledge"],@"assistantAudio":@[@"pauseMusic"],@"appleAI":@[@"appleAI"],@"tray":@[@"tray"],@"todoCreate":@[@"todoTest"],
        @"crashRecord":@[@"glassesLog"],@"sensorLog":@[@"sensorLog"],@"notifCounts":@[@"notifCounts"],@"flashCopy":@[@"flashDump"],@"glassesShell":@[@"glassesShell"],@"display":@[@"displayPhone"],@"imageUpload":@[@"imageRXLab"],@"clench":@[@"clenchLab"],@"captions":@[@"subtitleHUD"],@"reminders":@[@"reminders"]};
    NSMutableDictionary *nameOf = [NSMutableDictionary new];
    for (NSString *name in rowsOf) for (NSString *key in rowsOf[name]) {assert(!nameOf[key]);nameOf[key] = name;}
    NSArray<NSDictionary *> *all = TIOHubCatalogForProfile(@"ios1021");
    for (NSDictionary *row in all) assert([TIOFeatureName(TIOHubFeatureOfKey(row[@"key"])) isEqualToString:nameOf[row[@"key"]]]);
    for (NSString *key in nameOf) assert(RowForKey(all, key) ? TIOHubFeatureOfKey(key) >= 0 : TIOHubFeatureOfKey(key) == -1);   // not in this build
    assert(TIOHubFeatureOfKey(@"unknown") == -1);
    // The hub asks glasses it doesn't know before it opens a page that sends to them, and before no other.
    NSSet *phoneOnly = [NSSet setWithArray:@[@"base",@"status",@"notifCounts",@"glassesLanguage",@"voice",@"noNetwork",@"todoCreate",@"todoList",@"appleAI",@"knowledge",@"webSearch",@"assistantAudio",@"alwaysOn",@"recordings",@"localTranslation",@"tray"]];
    for (NSDictionary *row in all) {NSString *key = row[@"key"];assert(TIOHubKeyUsesGlasses(key) == (![phoneOnly containsObject:nameOf[key]] && ![key isEqualToString:@"cameraCounters"]));}
    assert(!TIOHubKeyUsesGlasses(@"unknown"));
    // Without a row of their own: parts of other pages, and what only starts or reads.
    NSSet *without = [NSSet setWithArray:@[@"runtimeTools",@"pages",@"stayUnlocked",@"noNetwork",@"todoList",@"alwaysOn"]];
    for (TIOFeature f = 0; f < TIOFeatureCount; f++) assert((rowsOf[TIOFeatureName(f)] == nil) == [without containsObject:TIOFeatureName(f)]);
    // One feature on at a time: exactly its rows, and everything on is the 1.0.21 list without the export.
    for (TIOFeature f = 0; f < TIOFeatureCount; f++) {
        NSArray *rows = [TIOHubRowsWhere(^BOOL(TIOFeature asked) {return asked == f;}) valueForKey:@"key"];
        for (NSDictionary *row in all) {NSString *key = row[@"key"];assert([rows containsObject:key] == (TIOHubFeatureOfKey(key) == f && ![key isEqualToString:@"firmwareExport"]));}
    }
    NSMutableArray *whole = [all mutableCopy];[whole removeObject:RowForKey(all, @"firmwareExport")];
    assert([TIOHubRowsWhere(^BOOL(TIOFeature asked) {(void)asked;return YES;}) isEqual:whole] && !TIOHubRowsWhere(^BOOL(TIOFeature asked) {(void)asked;return NO;}).count);
}

// The full 1.0.37 host: the 1.0.21 host's rows, in its order and places, less those whose feature is off there and the firmware export. Which
// features are on is FeatureListTests' matter; here no row may show, or open, without its feature.
static void Check1037(void) {
    NSString *profile = @"ios1037"; NSArray<NSDictionary *> *rows = TIOHubCatalogForProfile(profile); NSMutableArray *want = [NSMutableArray new];
    assert(!TIOHubIsFlat(profile) && TIOFeatureOnForProfile(TIOFeature_pages, profile));
    for (NSDictionary *row in TIOHubCatalogForProfile(@"ios1021")) {
        NSString *key = row[@"key"]; BOOL on = ![key isEqualToString:@"firmwareExport"] && TIOFeatureOnForProfile((TIOFeature)TIOHubFeatureOfKey(key), profile);
        if (on) [want addObject:row];
        assert([TIOHubPageOfKey(key, profile) isEqual:row[@"page"]] == on && (TIOHubPageOfKey(key, profile) != nil) == on);
    }
    assert([rows isEqual:want]);
    for (NSString *key in @[@"tray",@"todoTest",@"imageRXLab",@"firmwareExport"]) assert(!RowForKey(rows, key) && !TIOHubPageOfKey(key, profile));   // not in C41 by decision
    for (NSString *key in @[@"experimentalOTA",@"language",@"about",@"developer",@"diagnosticsRuntime"]) assert(RowForKey(rows, key));
    // Every page that has a row can be reached from Home, and none is an empty group.
    for (NSDictionary *row in rows) assert(TIOHubPathToPage(row[@"page"], profile));
    for (NSString *page in @[@"",@"glasses",@"settings",@"developer"]) for (NSDictionary *section in TIOHubSectionsForProfile(page, profile)) assert([section[@"rows"] count]);
    CheckTitles(rows, 28);
    BOOL language = TIOFeatureOnForProfile(TIOFeature_glassesLanguage, profile);
    assert([TIOHubLanguageFooter(profile) isEqualToString:TIOText(language ? @"hub.language.footer" : @"hub.language.footer.recorder")]);
    for (id other in @[@"ios1021",@"ios1021-download",@"ios1037-download",@"other"]) assert([TIOHubLanguageFooter(other) isEqualToString:TIOText(@"hub.language.footer")]);
    // Flat only where nothing can be flashed or used.
    assert(TIOHubIsFlat(@"ios1021-download") && TIOHubIsFlat(@"ios1037-download") && !TIOHubIsFlat(@"ios1021") && !TIOHubIsFlat(nil));
}

// Home's tiles: every title is one line, so the tiles have one height (at most 14 characters in English, 4 in Chinese at
// the default size on a 402 pt phone), and each is its row's title. Live captions has that one name on its tile, its row,
// the notices that say it cannot open and the navigation note that says it still runs.
static void CheckTileTitles(BOOL chinese) {
    NSArray<NSDictionary *> *tiles = TIOHubSectionsForProfile(@"", @"ios1021").firstObject[@"rows"];
    assert(tiles.count >= 5 && [TIOHubSectionsForProfile(@"", @"ios1021").firstObject[@"group"] integerValue] == TIOHubGroupTiles);
    for (NSDictionary *row in tiles) {
        NSString *title = TIOHubTileTitle(row);
        assert(title.length > 0 && title.length <= (chinese ? 4 : 14) && [title rangeOfString:@"\n"].location == NSNotFound);
        assert([title isEqualToString:row[@"title"]]);
    }
    NSString *captions = chinese ? @"实时字幕" : @"Live captions";
    assert([RowForKey(tiles, @"localTranslation")[@"title"] isEqualToString:captions]);
    for (NSString *key in @[@"apple.captions.unavailable.title",@"common.ui.localTranslation.unavailable.title",@"nav.busy.captions"]) assert([TIOText(key) hasPrefix:captions]);
    // The notice that says Live captions cannot open names no internal package code (LOCAL-TRANSLATION-PHONE-01 was one).
    NSRegularExpression *code = [NSRegularExpression regularExpressionWithPattern:@"[A-Z]{2,}(-[A-Z0-9]+)+|[A-Z]{2,}[0-9]" options:0 error:NULL];
    for (NSString *key in @[@"common.ui.localTranslation.unavailable.title",@"common.ui.localTranslation.unavailable.message"]) {
        NSString *text = TIOText(key);
        assert(text.length && ![text isEqualToString:key] && [code numberOfMatchesInString:text options:0 range:NSMakeRange(0,text.length)] == 0);
    }
}

// Every value is a state in a few words, never a description: no sentence, no list.
static void CheckState(NSString *value) {
    assert(value.length > 0);
    assert([value componentsSeparatedByString:@" "].count <= 4);
    assert(![value hasSuffix:@"."] && ![value hasSuffix:@"。"] && [value rangeOfString:@","].location == NSNotFound && [value rangeOfString:@"，"].location == NSNotFound);
}
static void Expect(NSString *key, NSDictionary *facts, NSString *want) {
    NSString *value = TIOHubValue(key, facts);
    if (!want) {assert(value == nil);return;}
    assert([value isEqualToString:want]);CheckState(value);
}

static void CheckValues(BOOL chinese) {
    TIOSetUILanguageOverride(chinese ? @"zh" : @"en");
    NSString *(^w)(NSString *, NSString *) = ^NSString *(NSString *en, NSString *zh) {return chinese ? zh : en;};
    Expect(@"language", @{@"language":@"auto"}, w(@"Automatic", @"自动"));
    Expect(@"language", @{@"language":@"en"}, @"English");
    Expect(@"language", @{@"language":@"zh"}, w(@"Chinese", @"中文"));
    Expect(@"language", @{}, w(@"Automatic", @"自动"));
    // The glasses' language only once they confirmed it; sending, idle, unsupported or a refusal is not a language.
    Expect(@"glassesLanguage", @{@"glassesLanguage":@{@"state":@"acked",@"lang":@1,@"source":@2,@"lastAckAge":@0}}, w(@"Chinese", @"中文"));
    Expect(@"glassesLanguage", @{@"glassesLanguage":@{@"state":@"acked",@"lang":@0,@"source":@2,@"lastAckAge":@4}}, @"English");
    for (NSString *state in @[@"idle",@"sending",@"unsupported",@"blocked",@"failed"])
        Expect(@"glassesLanguage", @{@"glassesLanguage":@{@"state":state,@"lang":@1,@"source":@0,@"lastAckAge":@-1}}, w(@"Not synced", @"未同步"));
    Expect(@"glassesLanguage", @{}, w(@"Not synced", @"未同步"));
    Expect(@"mode", @{@"mode":@0}, w(@"RayNeo assistant", @"RayNeo 助手"));
    Expect(@"mode", @{@"mode":@1}, w(@"Test replies", @"测试回复"));
    Expect(@"mode", @{@"mode":@2}, w(@"Custom model", @"自有模型"));
#if TIO_APPLE_AI
    Expect(@"mode", @{@"mode":@3}, w(@"Apple on-device", @"Apple 本机"));
#endif
    Expect(@"mode", @{@"mode":@4}, @"Hermes");
    Expect(@"hermes", @{@"hermesReady":@YES}, w(@"Set", @"已设置"));
    Expect(@"hermes", @{@"hermesReady":@NO}, w(@"Not set", @"未设置"));
    // The value is what answers now (TIOAnswerModeInEffect): -1 when a question gets only an error reply.
    Expect(@"mode", @{@"mode":@-1}, w(@"No answer", @"无法回答"));
    Expect(@"api", @{@"model":@"deepseek-chat"}, @"deepseek-chat");
    Expect(@"api", @{@"model":@""}, w(@"Not set", @"未设置"));
    Expect(@"search", @{@"searchKey":@NO,@"searchOn":@YES}, w(@"Needs a key", @"需要密钥"));
    Expect(@"search", @{@"searchKey":@YES,@"searchOn":@YES}, w(@"On", @"开启"));
    Expect(@"search", @{@"searchKey":@YES,@"searchOn":@NO}, w(@"Off", @"关闭"));
    Expect(@"knowledge", @{@"knowledgeAgent":@"Codex"}, @"Codex");
    Expect(@"knowledge", @{}, w(@"Off", @"关闭"));
    Expect(@"aboutMe", @{@"aboutMe":@"Call me Alex. I design products in Toronto."}, w(@"Set", @"已设置"));
    Expect(@"aboutMe", @{@"aboutMe":@""}, w(@"Not set", @"未设置"));
    Expect(@"ttsSpeed", @{@"ttsSpeed":@1.2}, @"1.2×");
    Expect(@"ttsSpeed", @{@"ttsSpeed":@1.35}, @"1.35×");
    Expect(@"history", @{@"history":@3}, w(@"3 of 50", @"3 / 50"));
    Expect(@"exit", @{}, w(@"Not on this version", @"此版本不可用"));
    Expect(@"status", @{@"hooks":@YES}, w(@"Active", @"已生效"));
    Expect(@"status", @{@"hooks":@NO}, w(@"Not active", @"未生效"));
    Expect(@"focus", @{@"focusRemaining":@124.2,@"focusMinutes":@40}, w(@"2:05 left", @"剩余 2:05"));
    Expect(@"focus", @{@"focusRemaining":@-3,@"focusMinutes":@40}, w(@"40 min", @"40 分钟"));
    Expect(@"focus", @{@"focusRemaining":@0,@"focusMinutes":@0}, w(@"25 min", @"25 分钟"));
    // The language link's state names never reach the row: each has its words, a new one reads Unknown.
    Expect(@"languageStatus", @{@"languageStatus":@"acked"}, w(@"Saved on the glasses", @"已保存到眼镜"));
    Expect(@"languageStatus", @{@"languageStatus":@"idle"}, w(@"Not synced", @"未同步"));
    Expect(@"languageStatus", @{@"languageStatus":@"sending"}, w(@"Sending…", @"正在发送…"));
    for (NSString *state in @[@"failed", @"storage"]) Expect(@"languageStatus", @{@"languageStatus":state}, w(@"Not saved", @"未保存"));
    Expect(@"languageStatus", @{@"languageStatus":@"unsupported"}, w(@"No answer", @"眼镜未回应"));
    Expect(@"languageStatus", @{@"languageStatus":@"blocked"}, w(@"Glasses busy", @"眼镜正忙"));
    for (NSString *state in @[@"unavailable", @"some_new_state"]) Expect(@"languageStatus", @{@"languageStatus":state}, w(@"Unknown", @"未知"));
    Expect(@"languageStatus", @{@"languageStatus":@""}, nil);
    // Home's Music tile: only a song the player follows; Recordings: how many audio files its Audio list has.
    Expect(@"music", @{@"musicPlaying":@YES}, w(@"Playing", @"播放中"));
    Expect(@"music", @{@"musicPlaying":@NO}, w(@"Paused", @"已暂停"));
    Expect(@"music", @{}, nil);
    Expect(@"music", @{@"musicPlaying":@"yes"}, nil);
    Expect(@"recordings", @{@"recordingFiles":@0}, w(@"No audio yet", @"还没有音频"));
    Expect(@"recordings", @{@"recordingFiles":@1}, w(@"1 audio file", @"1 个音频"));
    Expect(@"recordings", @{@"recordingFiles":@12}, w(@"12 audio files", @"12 个音频"));
    Expect(@"recordings", @{}, nil);
    Expect(@"recordings", @{@"recordingFiles":@-1}, nil);
    // Values another module words are passed through as they are.
    NSMutableArray<NSString *> *worded = [@[@"glassesLock",@"textSize",@"chargeLimit",@"reminders",@"experimentalOTA",@"firmwareExport",@"appleAI"] mutableCopy];
#if TIO_WIRE_LOG
    [worded addObject:@"wireLog"];
#else
    // A build without the recorder has no wire log row, so no value either.
    assert(TIOHubValue(@"wireLog", @{@"text":@"Off"}) == nil);
#endif
    for (NSString *key in worded) {
        Expect(key, @{@"text":w(@"Unlocked", @"已解锁")}, w(@"Unlocked", @"已解锁"));
        Expect(key, @{}, nil);
    }
    // Switches, commands and pages carry no value; neither do the tiles that have no cheap state (Camera and Live captions stop
    // when their page leaves the screen), nor Music and Recordings without their own facts.
    for (NSString *key in @[@"tts",@"pauseMusic",@"capture",@"tray",@"testReplies",@"archive",@"about",@"developer",@"featureCodes",@"tools",@"prompt",
                            @"ttsTest",@"todoTest",@"navigation",@"camera",@"music",@"localTranslation",@"recordings",@"menuLayout",
                            @"glassesBattery",@"batteryLab",@"glassesLog",@"flashDump",@"glassesShell",@"testBench",@"cameraCounters",@"notifCounts"])
        assert(TIOHubValue(key, @{@"text":@"ignored",@"language":@"en",@"mode":@1,@"model":@"m",@"hooks":@YES}) == nil);
    // Bounded by composed characters, the ellipsis included: 40 in English, 20 in Chinese.
    NSString *longModel = [@"" stringByPaddingToLength:60 withString:@"m" startingAtIndex:0];
    NSString *bounded = TIOHubValue(@"api", @{@"model":longModel});
    assert(bounded.length == (chinese ? 20 : 40) && [bounded hasSuffix:@"…"]);
    // An emoji with a skin tone is one composed character: it is never split.
    NSMutableString *emoji = [NSMutableString new];for (int i = 0; i < 50; i++) [emoji appendString:@"👍🏽"];
    NSString *cut = TIOHubValue(@"api", @{@"model":emoji});
    __block NSUInteger composed = 0;
    [cut enumerateSubstringsInRange:NSMakeRange(0,cut.length) options:NSStringEnumerationByComposedCharacterSequences usingBlock:^(NSString *part, NSRange r, NSRange e, BOOL *stop) {
        composed++;assert([part isEqualToString:@"👍🏽"] || [part isEqualToString:@"…"]);
    }];
    assert(composed == (chinese ? 20 : 40) && [cut hasSuffix:@"…"]);
}

int main(void) {
    @autoreleasepool {
        TIOSetUILanguageOverride(@"en");
        // No host profile (preview, Mac tests, an unknown app): the full catalog without the firmware export row.
        NSArray<NSDictionary *> *catalog = TIOHubCatalog();
        CheckFullStructure(nil, NO);
        CheckFeatures();
        CheckAccounting(nil, NO);
        assert([TIOHubCatalogForProfile(nil) isEqual:catalog] && [TIOHubCatalogForProfile(@"ios107") isEqual:catalog] && [TIOHubCatalogForProfile(@"other") isEqual:catalog]);
        assert([TIOHubSections(@"settings") isEqual:TIOHubSectionsForProfile(@"settings", nil)]);
        // Near-miss and retired profile names get the base catalog, never the export row or the download-only list.
        for (NSString *near in @[@"ios1021-full",@"IOS1021",@"ios1021 ",@"ios10211",@"ios1011"]) assert([TIOHubCatalogForProfile(near) isEqual:catalog]);
        // The full 1.0.21 host: every row, the TMG wizard included, plus the export row in Developer > Tools.
        CheckFullStructure(@"ios1021", YES);
        CheckAccounting(@"ios1021", YES);
        NSMutableArray *withoutExport = [TIOHubCatalogForProfile(@"ios1021") mutableCopy];
        [withoutExport removeObject:RowForKey(withoutExport, @"firmwareExport")];
        assert([withoutExport isEqual:catalog]);
        CheckDownloadOnly(@"ios1021-download");CheckDownloadOnly(@"ios1037-download");Check1037();
        // The Display page went with its row: it had no control, so no page is left to title.
        assert([TIOTextForLanguage(@"hub.row.brightness", @"en") isEqualToString:@"hub.row.brightness"]);
        CheckTitles(catalog, 28);CheckTitles(TIOHubCatalogForProfile(@"ios1021"), 28);
        for (NSString *key in @[@"uiLanguage",@"searchKey",@"ttsEngine",@"ttsKey",@"weread",@"didi",@"netease",@"contextEnglish",@"dots",@"enhancedLifelog",@"notificationArchive",@"news",@"newsTeleprompter"]) assert(!RowForKey(catalog, key));
#if TIO_APPLE_AI
        assert([RowForKey(catalog,@"appleAI")[@"icon"] isEqual:@"sparkles"]);
#endif
        assert([TIOHubPageTitle(@"", nil) isEqualToString:@"Cuckoo"] && [TIOHubPageTitle(@"glasses", nil) isEqualToString:@"Glasses"]);
        assert([TIOHubPageTitle(@"settings", nil) isEqualToString:@"Settings"] && [TIOHubPageTitle(@"developer", nil) isEqualToString:@"Developer"]);
        // Home is the tiles alone, and a key that is no page has the root's title.
        assert(TIOHubSections(@"").count == 1 && [TIOHubSections(@"").firstObject[@"group"] integerValue] == TIOHubGroupTiles);
        assert([TIOHubPageTitle(@"lifelog", nil) isEqualToString:@"Cuckoo"]);
        NSArray *englishGroups = [TIOHubSections(@"settings") valueForKey:@"title"];
        assert([englishGroups isEqual:(@[@"Assistant",@"Voice",@"Privacy and data",@"App",@""])]);
        NSString *englishLanguageTitle = RowForKey(catalog, @"language")[@"title"];
        assert([RowForKey(catalog, @"tray")[@"title"] isEqualToString:@"Cuckoo in the tab bar"]);
        assert([RowForKey(catalog, @"pauseMusic")[@"title"] isEqualToString:@"Pause music"]);
        CheckValues(NO);CheckTileTitles(NO);
        TIOSetUILanguageOverride(@"zh");
        NSArray<NSDictionary *> *chineseCatalog = TIOHubCatalog();
        CheckTitles(chineseCatalog, 14);
        CheckTitles(TIOHubCatalogForProfile(@"ios1021-download"), 14);
        assert(![RowForKey(chineseCatalog, @"language")[@"title"] isEqualToString:englishLanguageTitle]);
        assert([[TIOHubSections(@"settings") valueForKey:@"title"] isEqual:(@[@"助手",@"语音",@"隐私与数据",@"应用",@""])]);
        assert([TIOHubPageTitle(@"glasses", nil) isEqualToString:@"眼镜"] && [TIOHubPageTitle(@"settings", nil) isEqualToString:@"设置"]);
        assert([TIOHubGroupFooter(TIOHubGroupLabs) rangeOfString:@"眼镜"].location != NSNotFound);
        CheckValues(YES);CheckTileTitles(YES);
        assert([RowForKey(chineseCatalog, @"tray")[@"title"] isEqualToString:@"标签栏中的 咕咕"]);
        assert([RowForKey(chineseCatalog, @"pauseMusic")[@"title"] isEqualToString:@"暂停音乐"]);
        TIOSetUILanguageOverride(@"auto");
        NSLog(@"PASS: hub pages, groups, order, removed and added rows, hosts, icons, titles, values and language switching");
    }
    return 0;
}
