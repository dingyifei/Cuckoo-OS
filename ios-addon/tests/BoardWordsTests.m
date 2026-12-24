// The words of the Dashboard pages (BoardWords.h), in both languages: every state of the line at the bottom has words and one button, never a
// key or a protocol name; the names are the ones the glasses draw; what VoiceOver reads for a page.
// And the licenses of the pixel fonts (BoardFontLicenses.h). The app carries every file of firmware/src/font-v1/LICENSES byte for byte,
// and the page that shows them has every word, in order, each file under its font's name. Argument: that folder.
#undef NDEBUG
#import <Foundation/Foundation.h>
#import "BoardWords.h"
#import "TIOLanguage.h"
#include "BoardFontLicenses.h"
#include "BoardLens.h"
#include <assert.h>

static NSArray<NSString *> *Words(NSString *text) {
    return [[text componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
}

static void Licenses(NSString *folder) {
    NSDictionary<NSString *, NSString *> *fileOf = @{@"Fusion Pixel Font":@"fusion-pixel-OFL.txt", @"Ark Pixel Font":@"ark-pixel-OFL.txt", @"Galmuri":@"galmuri-LICENSE.txt",
                                                     @"Cubic 11":@"cubic-11-OFL.txt", @"GNU Unifont":@"unifont-OFL.txt"};
    size_t count = 0;
    const TIOBoardFontLicense *licenses = tio_board_font_licenses(&count);
    NSArray *files = [[NSFileManager.defaultManager contentsOfDirectoryAtPath:folder error:nil] filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"NOT SELF BEGINSWITH '.'"]];
    assert(files.count && [[NSSet setWithArray:files] isEqual:[NSSet setWithArray:fileOf.allValues]] && count == files.count);   // a file added there belongs in the app too
    NSString *page = [NSString stringWithUTF8String:tio_board_font_licenses_page()];
    assert(page.length && ![page containsString:@"\r"] && tio_board_font_licenses_page() == tio_board_font_licenses_page());
    NSArray<NSString *> *shown = Words(page);
    NSUInteger at = 0, from = 0;
    NSMutableSet *names = [NSMutableSet new];
    for (size_t i = 0; i < count; i++) {
        NSString *name = @(licenses[i].name);
        [names addObject:name];
        NSData *file = [NSData dataWithContentsOfFile:[folder stringByAppendingPathComponent:fileOf[name]]];
        assert(file.length && [file isEqualToData:[NSData dataWithBytes:licenses[i].text length:licenses[i].length]]);
        NSString *text = [[NSString alloc] initWithData:file encoding:NSUTF8StringEncoding];
        // Every word of the file, in one piece, after what came before.
        NSArray<NSString *> *words = Words(text);
        if (![text hasPrefix:[name stringByAppendingString:@"\n"]]) at += Words(name).count;
        assert(at + words.count <= shown.count && [[shown subarrayWithRange:NSMakeRange(at, words.count)] isEqual:words]);
        at += words.count;
        // The name is the first line of a paragraph of more than one line: a heading (TIOHelpView).
        NSRange heading = [page rangeOfString:[name stringByAppendingString:@"\n"] options:0 range:NSMakeRange(from, page.length - from)];
        assert(heading.location != NSNotFound && (heading.location == 0 || [[page substringWithRange:NSMakeRange(heading.location - 2, 2)] isEqual:@"\n\n"]));
        assert([page characterAtIndex:NSMaxRange(heading)] != '\n');
        from = NSMaxRange(heading);
    }
    assert(at == shown.count && names.count == count);   // nothing else on the page
}

static BOOL Zh;
static void Speak(BOOL zh) { Zh = zh; TIOSetUILanguageOverride(zh ? TIOLangChinese : TIOLangEnglish); assert([TIOUILanguage() isEqual:zh ? TIOLangChinese : TIOLangEnglish]); }
static void Same(NSString *got, NSString *want, int line) {
    if ([got isEqual:want] || (!got && !want)) return;
    fprintf(stderr, "BoardWordsTests.m:%d: \"%s\", not \"%s\"\n", line, got.UTF8String, want.UTF8String);
    exit(1);
}
/* In the language spoken now. */
#define SAYS(got, en, zh) Same(got, Zh ? zh : en, __LINE__)
static void Whole(NSString *text) {   // words, not the key of a text that is missing, and no format left over
    if (text.length && ![text containsString:@"board."] && ![text containsString:@"kit."] && ![text containsString:@"%@"] && ![text containsString:@"%l"] && ![text containsString:@"$"]) return;
    fprintf(stderr, "not words: \"%s\"\n", text.UTF8String);
    exit(1);
}

#pragma mark The line and the button

static const TIOBoardBarState Rest = {.ability = TIOBoardAbilityReady, .canUpdate = YES, .guard = {.state = TIOBoardGuardNormal}, .builtIn = YES, .steps = 5, .step = 2};
static void Bar(TIOBoardBarState s, NSString *en, NSString *zh, NSString *buttonEn, NSString *buttonZh, TIOBoardDo action, BOOL enabled, TIOBoardTone tone, int line) {
    TIOBoardBarLook *look = TIOBoardBar(&s);
    Same(look.line, Zh ? zh : en, line);
    Same(look.button, Zh ? buttonZh : buttonEn, line);
    if (look.action != action || look.enabled != enabled || look.tone != tone) { fprintf(stderr, "BoardWordsTests.m:%d: action %ld enabled %d tone %ld\n", line, (long)look.action, look.enabled, (long)look.tone); exit(1); }
}
#define BAR(s, ...) Bar(s, __VA_ARGS__, __LINE__)
#define SEND @"Send to glasses", @"发送到眼镜", TIOBoardDoSend
#define AGAIN @"Send again", @"再次发送", TIOBoardDoSend
#define RETRY @"Try again", @"重试"
#define CANCEL @"Cancel", @"取消", TIOBoardDoCancel
#define RESET @"Reset layout", @"恢复内置布局", TIOBoardDoReset
static TIOBoardBarState Ended(TIOBoardWork work, TIOBoardOutcome outcome) { TIOBoardBarState s = Rest; s.work = work; s.outcome = outcome; s.differs = YES; s.builtIn = NO; return s; }

static void Rows(void) {
    TIOBoardBarState s = Rest;
    BAR(s, @"The glasses use the built-in layout", @"眼镜正在使用内置布局", SEND, NO, TIOBoardToneGood);
    s.builtIn = NO;
    BAR(s, @"Saved on the glasses", @"已保存到眼镜", SEND, NO, TIOBoardToneGood);
    s.differs = YES;
    BAR(s, @"Changed on this phone, not sent yet", @"已在手机上更改，尚未发送", SEND, YES, TIOBoardToneQuiet);
    s.writeFailed = YES;
    BAR(s, @"Couldn't save your changes on this phone. Check its free storage.", @"无法在手机上保存你的更改，请检查手机的可用存储空间。", SEND, YES, TIOBoardToneWarn);
    s = Rest; s.guard.state = TIOBoardGuardUnread;   // what an earlier day knew is not called saved
    BAR(s, @"The glasses' layout hasn't been read yet", @"尚未读取眼镜上的布局", @"Read layout", @"读取布局", TIOBoardDoRead, YES, TIOBoardToneQuiet);

    // Glasses that were never asked are "not connected" for the link, and still have their own line and button. From here each state wins over the ones after it.
    s = Ended(TIOBoardWorkSend, TIOBoardOutcomeStorage);
    s.guard = (TIOBoardGuard){.state = TIOBoardGuardOff, .off = 1}; s.phase = TIOBoardPhaseSending; s.canCancel = YES; s.updating = TDInstallConfirmed; s.unasked = YES; s.refused = YES; s.ability = TIOBoardAbilityNotConnected;
    BAR(s, @"Cuckoo OS hasn't asked these glasses yet", @"咕咕OS 尚未检测过这副眼镜", @"Ask these glasses", @"检测这副眼镜", TIOBoardDoFirstAsk, YES, TIOBoardToneQuiet);
    // The authorization of an install forgets the glasses, so a started or stopped one comes with unasked glasses, and they are gone while they restart. No question goes out then.
    s.updating = TDInstallStarted;
    BAR(s, @"An install was started. Leave RayNeo open until the glasses have restarted and reconnected. Then close it completely and open it again.", @"安装已开始。请保持 RayNeo 打开，直到眼镜重启并重新连接，然后完全关闭并重新打开它。", SEND, NO, TIOBoardToneQuiet);
    SAYS(TIOBoardResetReason(&s), @"Updating firmware", @"正在更新固件");
    s.updating = TDInstallStopped;
    BAR(s, @"The install stopped. Close RayNeo completely and open it again.", @"安装已停止。请完全关闭并重新打开 RayNeo。", SEND, NO, TIOBoardToneWarn);
    SAYS(TIOBoardResetReason(&s), @"Install stopped", @"安装已停止");
    s.updating = TDInstallConfirmed;   // the question's answer says how to go on
    SAYS(TIOBoardResetReason(&s), @"Not asked yet", @"尚未检测");
    s.unasked = NO;
    BAR(s, @"Glasses not connected", @"眼镜未连接", SEND, NO, TIOBoardToneQuiet);
    s.ability = TIOBoardAbilityAsking;
    BAR(s, @"Not while a firmware update is under way", @"固件更新期间不可用", SEND, NO, TIOBoardToneQuiet);
    s.updating = TDInstallStarted;
    BAR(s, @"An install was started. Leave RayNeo open until the glasses have restarted and reconnected. Then close it completely and open it again.", @"安装已开始。请保持 RayNeo 打开，直到眼镜重启并重新连接，然后完全关闭并重新打开它。", SEND, NO, TIOBoardToneQuiet);
    s.updating = TDInstallStopped;
    BAR(s, @"The install stopped. Close RayNeo completely and open it again.", @"安装已停止。请完全关闭并重新打开 RayNeo。", SEND, NO, TIOBoardToneWarn);
    s.updating = TDInstallNone;
    BAR(s, @"Sending… 2 of 5", @"正在发送… 2/5", CANCEL, YES, TIOBoardToneQuiet);
    s.phase = TIOBoardPhaseChecking; s.canCancel = NO;
    BAR(s, @"Checking that it was saved…", @"正在确认是否已保存…", CANCEL, NO, TIOBoardToneQuiet);
    s.work = TIOBoardWorkReset;
    BAR(s, @"Going back to the built-in layout…", @"正在恢复内置布局…", SEND, NO, TIOBoardToneQuiet);
    s.work = TIOBoardWorkRead; s.phase = TIOBoardPhaseReading;
    BAR(s, @"Asking the glasses…", @"正在检测眼镜…", SEND, NO, TIOBoardToneQuiet);
    s.ability = TIOBoardAbilityNotKnown;   // they answered, and refused
    BAR(s, @"Unfold and unlock the glasses, go to their home page, and keep this app open. If that doesn't help, restart the glasses.", @"请展开并解锁眼镜，回到眼镜首页，并保持本 App 打开。如仍无效，请重启眼镜。", RETRY, TIOBoardDoAskStatus, YES, TIOBoardToneWarn);
    s.refused = NO;
    BAR(s, @"The glasses didn't answer", @"眼镜没有回应", RETRY, TIOBoardDoAskStatus, YES, TIOBoardToneWarn);
    s.ability = TIOBoardAbilityNeedsFirmware;
    BAR(s, @"Needs newer firmware", @"需要更新的固件", @"Update firmware", @"更新固件", TIOBoardDoFirmware, YES, TIOBoardToneQuiet);
    s.canUpdate = NO;
    BAR(s, @"Needs newer firmware", @"需要更新的固件", SEND, NO, TIOBoardToneQuiet);
    s.ability = TIOBoardAbilityReady;
    BAR(s, @"Reading the glasses' layout…", @"正在读取眼镜上的布局…", SEND, NO, TIOBoardToneQuiet);
    s.phase = TIOBoardPhaseIdle; s.outcome = TIOBoardOutcomeNoAnswer;
    BAR(s, @"Couldn't read the layout. The glasses didn't answer.", @"无法读取布局。眼镜没有回应。", RETRY, TIOBoardDoRead, YES, TIOBoardToneWarn);
    s.work = TIOBoardWorkSend;
    BAR(s, @"The glasses kept restarting, so they switched this dashboard off and show RayNeo's instead", @"眼镜反复重启，因此关闭了此仪表盘，改为显示 RayNeo 的看板", RESET, YES, TIOBoardToneWarn);
    s.work = TIOBoardWorkReset;   // the only way out failed: that has to be said
    BAR(s, @"Not reset. The glasses didn't answer.", @"未恢复。眼镜没有回应。", RESET, YES, TIOBoardToneBad);
    s.outcome = TIOBoardOutcomeNone; s.guard.off = 2;
    BAR(s, @"The glasses switched this dashboard off and show RayNeo's instead", @"眼镜已关闭此仪表盘，改为显示 RayNeo 的看板", RESET, YES, TIOBoardToneWarn);
    s.guard = (TIOBoardGuard){.state = TIOBoardGuardBackNextStart}; s.outcome = TIOBoardOutcomeResetDone;
    BAR(s, @"This dashboard comes back when the glasses next start", @"眼镜下次启动后会恢复此仪表盘", SEND, NO, TIOBoardToneGood);
    s.guard.state = TIOBoardGuardNotKnown; s.outcome = TIOBoardOutcomeNotReady;
    BAR(s, @"The glasses can't say yet whether they use your layout. Try again in a minute. If that doesn't help, restart the glasses.", @"眼镜暂时无法确定是否使用你的布局，请一分钟后重试。如仍无效，请重启眼镜。", RETRY, TIOBoardDoRead, YES, TIOBoardToneWarn);
    s = Ended(TIOBoardWorkSend, TIOBoardOutcomeNoAnswer); s.guard.state = TIOBoardGuardSetAside; s.foreign = YES;
    BAR(s, @"Not saved. The glasses didn't answer.", @"未保存。眼镜没有回应。", AGAIN, YES, TIOBoardToneBad);
    s.edited = YES;
    BAR(s, @"The layout on the glasses comes from a newer version of this app. Sending replaces it.", @"眼镜上的布局由本 App 的更新版本创建。发送会替换它。", SEND, YES, TIOBoardToneWarn);
    s.foreign = NO;
    BAR(s, @"The glasses kept restarting, so they went back to the built-in layout", @"眼镜反复重启，因此改用了内置布局", SEND, YES, TIOBoardToneWarn);
    s.guard.state = TIOBoardGuardNormal;
    BAR(s, @"Changed on this phone, not sent yet", @"已在手机上更改，尚未发送", SEND, YES, TIOBoardToneQuiet);
}

// The phone's storage is full: that is said wherever the user would otherwise wait for a send that can't come, and nowhere else.
#define NOTKEPT @"Couldn't save your changes on this phone. Check its free storage.", @"无法在手机上保存你的更改，请检查手机的可用存储空间。", SEND
static void Full(void) {
    TIOBoardBarState s = Rest; s.builtIn = NO; s.differs = s.writeFailed = YES;
    s.ability = TIOBoardAbilityNotConnected;
    BAR(s, NOTKEPT, NO, TIOBoardToneWarn);
    s.differs = NO;
    BAR(s, @"Glasses not connected", @"眼镜未连接", SEND, NO, TIOBoardToneQuiet);
    s.differs = YES; s.writeFailed = NO;
    BAR(s, @"Glasses not connected", @"眼镜未连接", SEND, NO, TIOBoardToneQuiet);
    s.writeFailed = YES; s.ability = TIOBoardAbilityReady; s.updating = TDInstallConfirmed;
    BAR(s, NOTKEPT, NO, TIOBoardToneWarn);
    s.phase = TIOBoardPhaseSending; s.work = TIOBoardWorkSend;
    BAR(s, @"Not while a firmware update is under way", @"固件更新期间不可用", SEND, NO, TIOBoardToneQuiet);
    s.phase = TIOBoardPhaseIdle; s.work = TIOBoardWorkNone; s.updating = TDInstallStarted;   // what to do about the install comes first
    BAR(s, @"An install was started. Leave RayNeo open until the glasses have restarted and reconnected. Then close it completely and open it again.", @"安装已开始。请保持 RayNeo 打开，直到眼镜重启并重新连接，然后完全关闭并重新打开它。", SEND, NO, TIOBoardToneQuiet);
    s.updating = TDInstallNone; s.ability = TIOBoardAbilityNotKnown;   // the buttons of these two stay
    BAR(s, @"The glasses didn't answer", @"眼镜没有回应", RETRY, TIOBoardDoAskStatus, YES, TIOBoardToneWarn);
    s.ability = TIOBoardAbilityNeedsFirmware;
    BAR(s, @"Needs newer firmware", @"需要更新的固件", @"Update firmware", @"更新固件", TIOBoardDoFirmware, YES, TIOBoardToneQuiet);
    // A send that the phone itself stopped, also over a layout that this app can't read.
    s = Ended(TIOBoardWorkSend, TIOBoardOutcomePhoneFault); s.writeFailed = YES;
    BAR(s, NOTKEPT, YES, TIOBoardToneWarn);
    s.foreign = YES;
    BAR(s, NOTKEPT, YES, TIOBoardToneWarn);
    s.foreign = s.writeFailed = NO;
    BAR(s, @"Not sent. Something went wrong on this phone.", @"未发送。手机端出现错误。", AGAIN, YES, TIOBoardToneBad);
    s.writeFailed = YES; s.outcome = TIOBoardOutcomeNoAnswer;
    BAR(s, @"Not saved. The glasses didn't answer.", @"未保存。眼镜没有回应。", AGAIN, YES, TIOBoardToneBad);
    s.work = TIOBoardWorkReset; s.outcome = TIOBoardOutcomePhoneFault;
    BAR(s, @"Not reset. Something went wrong on this phone.", @"未恢复。手机端出现错误。", RESET, YES, TIOBoardToneBad);
}

static void Stops(void) {
    static const TIOBoardOutcome again[] = {TIOBoardOutcomeNoAnswer, TIOBoardOutcomeFailed, TIOBoardOutcomeNotSaved, TIOBoardOutcomeDamaged, TIOBoardOutcomeStorage, TIOBoardOutcomeBusy, TIOBoardOutcomeBlocked, TIOBoardOutcomePhoneFault};
    for (unsigned i = 0; i < sizeof again / sizeof *again; i++) {
        TIOBoardBarState s = Ended(TIOBoardWorkSend, again[i]);
        TIOBoardBarLook *send = TIOBoardBar(&s);
        SAYS(send.button, @"Send again", @"再次发送");
        assert(send.action == TIOBoardDoSend && send.enabled && send.tone == TIOBoardToneBad && [send.line hasPrefix:Zh ? @"未" : @"Not "]);
        // The same reason after a reading or a reset never says that a layout was not saved, but for what a reading found out about an earlier send.
        s.work = TIOBoardWorkRead; TIOBoardBarLook *read = TIOBoardBar(&s);
        s.work = TIOBoardWorkReset; TIOBoardBarLook *reset = TIOBoardBar(&s);
        assert([read.line hasPrefix:again[i] == TIOBoardOutcomeNotSaved ? (Zh ? @"上次更改" : @"The last change") : (Zh ? @"无法读取布局。" : @"Couldn't read the layout. ")]);
        assert([reset.line hasPrefix:Zh ? @"未恢复。" : @"Not reset. "] && reset.action == TIOBoardDoReset && reset.enabled);
    }
    TIOBoardBarState s = Ended(TIOBoardWorkSend, TIOBoardOutcomeBlocked);
    BAR(s, @"Not saved. Unfold and unlock the glasses, go to their home page, and keep this app open. If that doesn't help, restart the glasses.", @"未保存。请展开并解锁眼镜，回到眼镜首页，并保持本 App 打开。如仍无效，请重启眼镜。", AGAIN, YES, TIOBoardToneBad);
    static const TIOBoardOutcome quiet[] = {TIOBoardOutcomeCancelled, TIOBoardOutcomeAppLeft, TIOBoardOutcomeLinkLost};
    for (unsigned i = 0; i < 3; i++) { s = Ended(TIOBoardWorkSend, quiet[i]); BAR(s, @"Not sent. The glasses keep their layout.", @"未发送。眼镜保留原有布局。", SEND, YES, TIOBoardToneQuiet); }
    s = Ended(TIOBoardWorkSend, TIOBoardOutcomeUnknown);
    BAR(s, @"The glasses didn't say whether the layout was saved.", @"无法确认布局是否已保存。", @"Check again", @"再次确认", TIOBoardDoRead, YES, TIOBoardToneWarn);
    s = Ended(TIOBoardWorkSend, TIOBoardOutcomeNotInUse); s.differs = NO;
    BAR(s, @"The layout is stored, but the glasses still use the built-in one. Send it again.", @"布局已存到眼镜，但眼镜仍在使用内置布局。请再次发送。", AGAIN, YES, TIOBoardToneWarn);
    s = Ended(TIOBoardWorkSend, TIOBoardOutcomeBoardOff);
    BAR(s, @"Not sent. The glasses have switched this dashboard off.", @"未发送。眼镜已关闭此仪表盘。", RETRY, TIOBoardDoRead, YES, TIOBoardToneWarn);
    s = Ended(TIOBoardWorkSend, TIOBoardOutcomeNotReady);
    BAR(s, @"The glasses aren't ready yet. Try again in a minute.", @"眼镜尚未就绪，请一分钟后重试。", RETRY, TIOBoardDoRead, YES, TIOBoardToneWarn);
    s = Ended(TIOBoardWorkSend, TIOBoardOutcomeNeedsFirmware);
    BAR(s, @"Not sent. The glasses need newer firmware for this layout.", @"未发送。此布局需要更新的眼镜固件。", @"Update firmware", @"更新固件", TIOBoardDoFirmware, YES, TIOBoardToneQuiet);
    s = Ended(TIOBoardWorkSend, TIOBoardOutcomeChangedOnGlasses);
    BAR(s, @"The layout on the glasses has changed. Choose which one to keep.", @"眼镜上的布局已更改，请选择保留哪一份。", SEND, YES, TIOBoardToneWarn);
    // Where the glasses refused it: pages by the number they have on the page's list.
    static const struct { TIOBoardPlace at; const char *en, *zh; } place[] = {
        {{TIO_AT_LEFT, 0, 3}, "Left 2", "“左 2”"}, {{TIO_AT_LEFT, 1, -1}, "Left 1", "“左 1”"}, {{TIO_AT_RIGHT, 1, 0}, "Right 2", "“右 2”"}, {{TIO_AT_CLOCK, 0, -1}, "the clock", "时钟设置"},
        {{TIO_AT_CONTROLS, 0, -1}, "the settings under Controls", "“操作”中的设置"}, {{TIO_AT_ITEMS, 0, -1}, "Main", "“主页面”"}, {{TIO_AT_MAIN_BLOCKS, 0, 1}, "Main", "“主页面”"}, {{TIO_AT_MAIN_PAGE, 0, 0}, "Main", "“主页面”"},
        {{TIO_AT_LAYER2, 0, 0}, "this layout", "此布局"}, {{TIO_AT_LAYOUT, 0, -1}, "this layout", "此布局"}};
    for (unsigned i = 0; i < sizeof place / sizeof *place; i++) {
        s = Ended(TIOBoardWorkSend, TIOBoardOutcomeRefused); s.place = place[i].at; s.leftPages = 2;
        BAR(s, ([NSString stringWithFormat:@"Not saved. The glasses can't use %s. Change it, then send again.", place[i].en]), ([NSString stringWithFormat:@"未保存。眼镜无法使用%@。请修改后再发送。", @(place[i].zh)]), SEND, NO, TIOBoardToneBad);
    }
}

// Every state there can be: words, one button for each line, and nothing offered that the link would refuse.
static void AllStates(void) {
    NSMutableDictionary<NSString *, NSString *> *buttonOf = [NSMutableDictionary new];
    NSMutableSet *lines = [NSMutableSet new];
    for (unsigned head = 0; head < 10; head++) for (int ability = 0; ability <= TIOBoardAbilityReady; ability++) for (int work = 0; work <= TIOBoardWorkReset; work++)
    for (int phase = 0; phase <= TIOBoardPhaseChecking; phase++) for (int outcome = 0; outcome <= TIOBoardOutcomeLinkLost; outcome++) for (int guard = 0; guard <= TIOBoardGuardNotKnown + 1; guard++) for (unsigned bits = 0; bits < 32; bits++) @autoreleasepool {
        if ((head || ability != TIOBoardAbilityReady || phase) && (bits & 6)) continue;   // these two are not looked at then
        static const TDInstall install[10] = {[2] = TDInstallConfirmed, [4] = TDInstallStarted, [5] = TDInstallStopped, [7] = TDInstallConfirmed, [8] = TDInstallStarted, [9] = TDInstallStopped};
        TIOBoardBarState s = {.unasked = head == 1 || head > 6, .updating = install[head], .canUpdate = head != 3, .refused = head == 6, .ability = ability, .work = work, .phase = phase, .outcome = outcome, .canCancel = phase == TIOBoardPhaseSending, .step = 0, .steps = phase == TIOBoardPhaseReading ? 0 : 3,
            .differs = bits & 1, .builtIn = bits >> 1 & 1, .foreign = bits >> 2 & 1, .writeFailed = bits >> 3 & 1, .edited = bits >> 4 & 1, .place = {TIO_AT_RIGHT, 0, -1}};
        s.guard.state = guard > TIOBoardGuardNotKnown ? TIOBoardGuardOff : guard; s.guard.off = guard > TIOBoardGuardNotKnown ? 2 : guard == TIOBoardGuardOff;
        TIOBoardBarLook *look = TIOBoardBar(&s);
        Whole(look.line); Whole(look.button);
        assert(look.symbol.length || (!look.enabled || look.action == TIOBoardDoCancel));   // a spinner only while something runs
        NSString *key = [look.line stringByAppendingFormat:@"|%d", s.canUpdate], *button = [look.button stringByAppendingFormat:@"|%ld", (long)look.action];
        if (buttonOf[key]) Same(button, buttonOf[key], __LINE__); else buttonOf[key] = button;
        [lines addObject:look.line];
        BOOL reachable = !s.unasked && !s.updating && ability == TIOBoardAbilityReady && !phase, dead = s.guard.state == TIOBoardGuardOff || s.guard.state == TIOBoardGuardBackNextStart || s.guard.state == TIOBoardGuardNotKnown;
        if (look.enabled && look.action == TIOBoardDoSend) assert(reachable && !dead);
        if (look.enabled && (look.action == TIOBoardDoRead || look.action == TIOBoardDoReset)) assert(reachable);
        if (look.enabled && look.action == TIOBoardDoReset) assert(s.guard.state != TIOBoardGuardNotKnown && s.guard.state != TIOBoardGuardBackNextStart);
        if ([look.line isEqual:Zh ? @"已保存到眼镜" : @"Saved on the glasses"]) assert(reachable && s.guard.state == TIOBoardGuardNormal && !s.differs && !s.foreign && !s.builtIn);
        NSString *reason = TIOBoardResetReason(&s);
        if (reason) Whole(reason);
        BOOL can = !s.unasked && !s.updating && ability == TIOBoardAbilityReady && (s.guard.state == TIOBoardGuardOff || (!s.builtIn || s.foreign)) && s.guard.state != TIOBoardGuardNotKnown && s.guard.state != TIOBoardGuardUnread
            && !(phase && work == TIOBoardWorkRead);   // the link takes no reset then
        assert(!reason == can);
        if (look.action == TIOBoardDoFirstAsk) assert(s.unasked && s.updating != TDInstallStarted && s.updating != TDInstallStopped);
        if (s.updating == TDInstallStarted || s.updating == TDInstallStopped || (s.updating && !s.unasked && ability == TIOBoardAbilityReady)) SAYS(reason, s.updating == TDInstallStopped ? @"Install stopped" : @"Updating firmware", s.updating == TDInstallStopped ? @"安装已停止" : @"正在更新固件");
        if (s.refused && ability == TIOBoardAbilityNotKnown) SAYS(reason, @"Not ready yet", @"尚未就绪");
    }
    assert(lines.count > 45);
}

#pragma mark Names

static void Names(void) {
    // The words on the tiles are the glasses' own (tio_text.c).
    static const char *const app[2][TB_APPS] = {{"", "Recorder", "Captions", "Assist", "Prompter", "Focus", "Navigate", "Music", "Camera", "To-do", "Lifelog", "Maps", "My apps", "Apps"},
                                                {"", "录音", "字幕", "助手", "提词", "专注", "导航", "音乐", "相机", "待办", "全天智记", "地图", "我的应用", "应用"}};
    static const char *const title[2][TB_TITLES] = {{"None", "Tools", "Today", "Quick", "Apps", "Media", "Work", "Home", "More"}, {"无", "工具", "今天", "常用", "应用", "媒体", "工作", "家庭", "更多"}};
    for (unsigned a = 1; a < TB_APPS; a++) Same(TIOBoardBlockName(TB_BLK_SHORTCUT, a), @(app[Zh][a]), __LINE__);
    for (unsigned t = 0; t < TB_TITLES; t++) Same(TIOBoardTitleName(t), @(title[Zh][t]), __LINE__);
    SAYS(TIOBoardBlockName(TB_BLK_ACTION, TB_ACTION_DOWN), @"Dimmer", @"调暗");
    SAYS(TIOBoardBlockName(TB_BLK_ACTION, TB_ACTION_UP), @"Brighter", @"调亮");
    assert(!*tio_board_lens_tile_name(TB_BLK_SHORTCUT, 0, Zh) && !*tio_board_lens_tile_name(TB_BLK_SHORTCUT, TB_APPS, Zh) && !*tio_board_lens_tile_name(TB_BLK_ACTION, 3, Zh) && !*tio_board_lens_tile_name(TB_BLK_DATE, 0, Zh) && !*tio_board_lens_page_name(TB_TITLES, Zh));
    NSMutableSet *names = [NSMutableSet new];
    for (unsigned i = 0; i < TIO_BOARD_INFO_KINDS; i++) { NSString *n = TIOBoardBlockName(tio_board_info_kinds[i], 0); Whole(n); [names addObject:n]; }
    Whole(TIOBoardBlockName(TB_BLK_COUNT, 0)); assert(names.count == TIO_BOARD_INFO_KINDS);
    SAYS(TIOBoardBlockShort(TB_BLK_COUNT, 0), @"Alerts", @"通知"); Same(TIOBoardBlockShort(TB_BLK_SHORTCUT, TB_APP_PROMPTER), TIOBoardBlockName(TB_BLK_SHORTCUT, TB_APP_PROMPTER), __LINE__);
    SAYS(TIOBoardBlockDetail(TB_BLK_SHORTCUT, TB_APP_RECORDER), @"Starts at once", @"打开后立即开始");
    SAYS(TIOBoardBlockDetail(TB_BLK_SHORTCUT, TB_APP_ASSIST), @"Starts at once", @"打开后立即开始");
    SAYS(TIOBoardBlockDetail(TB_BLK_SHORTCUT, TB_APP_MEMORY), @"Starts at once", @"打开后立即开始");
    SAYS(TIOBoardBlockDetail(TB_BLK_SHORTCUT, TB_APP_LIST), @"The app list", @"应用列表");
    assert(!TIOBoardBlockDetail(TB_BLK_SHORTCUT, TB_APP_MUSIC) && !TIOBoardBlockDetail(TB_BLK_ACTION, TB_ACTION_DOWN));
    SAYS(TIOBoardNoRoom(TB_GRID_2X4, TB_BLK_SCHED_LIST), @"Needs 2 × 2 empty cells", @"需要 2 × 2 个空格");
    for (unsigned s = 0; s <= TB_STYLE_ANALOGUE; s++) Whole(TIOBoardStyleName(s));
    for (unsigned s = 0; s <= TB_SIZE_XL; s++) Whole(TIOBoardClockSizeName(s));
    for (unsigned p = 0; p <= TB_POS_TOP; p++) Whole(TIOBoardPositionName(p));
    for (unsigned i = 0; i <= 10; i++) Whole(TIOBoardItemName(1u << i));
    SAYS(TIOBoardCountdownName(0), @"Off", @"关");
    SAYS(TIOBoardCountdownName(15), @"15 min", @"15 分钟");
    SAYS(TIOBoardClockReason(tio_board_clock_fit(TB_STYLE_HOLLOW, TB_SIZE_M, TB_POS_BOTTOM)), @"Not in this style", @"此样式无此大小");
    SAYS(TIOBoardClockReason(tio_board_clock_fit(TB_STYLE_PIXEL, TB_SIZE_XL, TB_POS_LEFT)), @"Too wide for this position", @"此位置放不下");
    assert(!TIOBoardClockReason(TIO_BOARD_CLOCK_OK));
    [names removeAllObjects];
    for (unsigned i = 0; i < TIO_BOARD_ENDS; i++) {
        NSString *n = TIOBoardEndName(tio_board_ends[i][0], tio_board_ends[i][1]); Whole(n); [names addObject:n];
        BOOL click = tio_board_ends[i][0] == TB_BEYOND_APP && (tio_board_ends[i][1] == TB_APP_RECORDER || tio_board_ends[i][1] == TB_APP_CAPTIONS ||
                                                                       tio_board_ends[i][1] == TB_APP_ASSIST || tio_board_ends[i][1] == TB_APP_MEMORY);
        SAYS(TIOBoardEndDetail(tio_board_ends[i][0], tio_board_ends[i][1]), click ? @"Starts with a click" : nil, click ? @"单击后开始" : nil);
    }
    assert(names.count == TIO_BOARD_ENDS);
    SAYS(TIOBoardEndName(TB_BEYOND_DIAL, 0), @"Brightness", @"亮度");
    // Sizes, cells and grids.
    SAYS(TIOBoardSizeDetail(2, 1), @"2 rows, 1 column", @"2 行 1 列");
    SAYS(TIOBoardGridDetail(TB_GRID_1X2), @"1 row, 2 columns", @"1 行 2 列");
    SAYS(TIOBoardGridDetail(TB_GRID_3X3), @"3 rows, 3 columns, no name or time", @"3 行 3 列，不显示名称和时间");
    SAYS(TIOBoardGridName(TB_GRID_4X2), @"4 × 2", @"4 × 2");
    SAYS(TIOBoardCellName(0, 1, 1, 1), @"Row 1, column 2", @"第 1 行第 2 列");
    SAYS(TIOBoardCellName(0, 0, 1, 2), @"Row 1, columns 1 to 2", @"第 1 行第 1 至 2 列");
    SAYS(TIOBoardCellName(1, 2, 3, 1), @"Rows 2 to 4, column 3", @"第 2 至 4 行第 3 列");
    // Pages.
    SAYS(TIOBoardPageName(TIOBoardPagePosition(TIO_SIDE_LEFT, 0, 3)), @"Left 3", @"左 3");
    SAYS(TIOBoardPageName(TIOBoardPagePosition(TIO_SIDE_RIGHT, 0, 3)), @"Right 1", @"右 1");
    TIOBoardLayout l; tio_board_default(&l);
    SAYS(TIOBoardPageTitle(&l.left[0]), @"Quick", @"常用");
    SAYS(TIOBoardPageDetail(&l.left[1]), @"2 × 4, 8 blocks", @"2 × 4，8 项内容");
    TIOBoardPage p = l.left[1]; p.n = 1; SAYS(TIOBoardPageDetail(&p), @"2 × 4, 1 block", @"2 × 4，1 项内容");
    p.n = 0; SAYS(TIOBoardPageDetail(&p), @"2 × 4, empty", @"2 × 4，空");
    p.grid = TB_GRID_4X2; assert(!TIOBoardPageTitle(&p).length);   // named, but this grid has no row for it
    SAYS(TIOBoardMainValue(&l), @"Pixel clock", @"像素时钟");
    l.clock[0] = TB_STYLE_HOLLOW; SAYS(TIOBoardMainValue(&l), @"Hollow clock", @"空心时钟");
    l.clock[2] = TB_POS_TOP; SAYS(TIOBoardMainValue(&l), @"Pixel clock", @"像素时钟");
    tio_board_set_clock_shown(&l, false); SAYS(TIOBoardMainValue(&l), @"No clock", @"无时钟");
    l.main_mode = 1; SAYS(TIOBoardMainValue(&l), @"Can't be changed here", @"无法在此更改");
    // The row on the Glasses page.
    TIOBoardGuard ok = {.state = TIOBoardGuardNormal}, off = {.state = TIOBoardGuardOff, .off = 1};
    SAYS(TIOBoardHubWord(off, YES), @"Switched off", @"已关闭"); SAYS(TIOBoardHubWord(ok, YES), @"Not sent yet", @"尚未发送"); assert(!TIOBoardHubWord(ok, NO));
}

static uint16_t Shown(const TIOBoardLayout *l, int scene, uint16_t *wanted) {
    static uint8_t gray[TIO_BOARD_LENS_W * TIO_BOARD_LENS_H]; uint8_t rec[TB_REC_MAX]; TIOBoardLensResult r;
    size_t n = tio_board_encode(l, 0, rec, NULL, NULL);
    TIOBoardLensWant want = {.now = 1796305620, .scene = (uint8_t)scene, .level = 80};
    assert(n && tio_board_lens_draw(rec, n, 0, &want, gray, &r));
    if (wanted) *wanted = r.wanted;
    return r.shown;
}
static void Spoken(void) {
    TIOBoardLayout l; tio_board_default(&l);
    SAYS(TIOBoardSpoken(&l, 0, Shown(&l, TIO_BOARD_LENS_IDLE, NULL)), @"Main, Pixel clock, Bottom, Date, Next event, Top to-do, Battery", @"主页面, 像素时钟，底部, 日期, 下一个日程, 首个待办, 电量");
    SAYS(TIOBoardSpoken(&l, 0, Shown(&l, TIO_BOARD_LENS_ROUTE, NULL)), @"Main, Pixel clock, Bottom, Date, Next turn, Battery", @"主页面, 像素时钟，底部, 日期, 下一个转弯, 电量");
    SAYS(TIOBoardSpoken(&l, -1, 0), @"Left 1, Tools, 2 rows, 4 columns, Recorder, Captions, Assist, Prompter, Focus, Navigate, Music, Camera", @"左 1, 工具, 2 行 4 列, 录音, 字幕, 助手, 提词, 专注, 导航, 音乐, 相机");
    SAYS(TIOBoardSpoken(&l, 1, 0), @"Right 1, Today, 1 row, 2 columns, To-do list, Schedule", @"右 1, 今天, 1 行 2 列, 待办列表, 日程");
    SAYS(TIOBoardCellSpoken(&l.left[1], 0, 3), @"Row 1, column 4, Prompter", @"第 1 行第 4 列, 提词");
    SAYS(TIOBoardCellSpoken(&l.right[2], 3, 1), @"Row 4, column 2, Empty", @"第 4 行第 2 列, 空");
    // In reading order, whatever the order in the layout, and a large block once.
    TIOBoardPage p = {.grid = TB_GRID_2X4, .n = 2, .block = {{TB_BLK_WEATHER, 1, 3, 1, 1, 0}, {TB_BLK_TODO_LIST, 0, 0, 2, 2, 0}}};
    l.right[0] = p; SAYS(TIOBoardSpoken(&l, 1, 0), @"Right 1, 2 rows, 4 columns, To-do list, Weather", @"右 1, 2 行 4 列, 待办列表, 天气");
    SAYS(TIOBoardCellSpoken(&p, 1, 1), @"Rows 1 to 2, columns 1 to 2, To-do list", @"第 1 至 2 行第 1 至 2 列, 待办列表");
    assert(tio_board_page_remove(&l, TIO_SIDE_RIGHT, 2) && tio_board_page_add(&l, TIO_SIDE_RIGHT, TB_GRID_2X4) == 2);
    SAYS(TIOBoardSpoken(&l, 3, 0), @"Right 3, Empty", @"右 3, 空");
    tio_board_set_clock_shown(&l, false); tio_board_set_item(&l, TB_ITEM_DATE, false);
    SAYS(TIOBoardSpoken(&l, 0, 0), @"Main, No clock", @"主页面, 无时钟");
    l.main_mode = 1; l.main_page = p; l.main_page.title = TB_TITLE_HOME;
    SAYS(TIOBoardSpoken(&l, 0, 0), @"Main, Home, 2 rows, 4 columns, To-do list, Weather", @"主页面, 家庭, 2 行 4 列, 待办列表, 天气");
    SAYS(TIOBoardCaption(0, NO), @"Main · example data", @"主页面 · 示例数据");
    SAYS(TIOBoardCaption(-2, YES), @"Left 2 · example data · clock approximate", @"左 2 · 示例数据 · 时钟为近似效果");
    // A very large clock leaves one line on a busy Main: the switches of the others say that there was no room.
    uint16_t wanted; tio_board_default(&l); l.clock[1] = TB_SIZE_XL; tio_board_set_item(&l, TB_ITEM_PLAY, true);
    uint16_t shown = Shown(&l, TIO_BOARD_LENS_BUSY, &wanted);
    unsigned out = TIOBoardItemsWithoutRoom(shown, wanted);
    assert(out && !(out & ~(unsigned)l.items) && (out & TB_ITEM_PLAY) && !(out & TB_ITEM_TIMER) && !TIOBoardItemsWithoutRoom(wanted, wanted));
    assert(TIOBoardItemsWithoutRoom(TB_ML_CHIP_BIT(TB_CH_TIMER), TB_ML_LINE_BIT(TB_LN_TIMER)) == 0);   // shown as a chip in place of its line
}

#pragma mark Questions

static void Questions(void) {
    TIOBoardGuard ok = {.state = TIOBoardGuardNormal}, off = {.state = TIOBoardGuardOff, .off = 1};
    assert(!TIOBoardAskDelete(-1, 0) && !TIOBoardAskGrid(TB_GRID_2X2, 0) && !TIOBoardAskBeforeSend(TIOBoardQuestionNone));
    TIOBoardAsk *a = TIOBoardAskDelete(-2, 4);
    SAYS(a.title, @"Delete Left 2?", @"删除“左 2”？"); SAYS(a.message, @"Its 4 blocks are removed.", @"其中的 4 项内容会一并移除。"); assert(a.destructive && a.options.count == 1);
    SAYS(TIOBoardAskDelete(1, 1).message, @"Its block is removed.", @"其中的内容会一并移除。");
    a = TIOBoardAskGrid(TB_GRID_2X2, 3);
    SAYS(a.title, @"Change to a 2\u00a0×\u00a02 grid?", @"更改为 2\u00a0×\u00a02 网格？"); SAYS(a.message, @"3 blocks don't fit and are removed.", @"有 3 项内容放不下，会被移除。");
    SAYS(TIOBoardAskGrid(TB_GRID_2X2, 1).message, @"1 block doesn't fit and is removed.", @"有 1 项内容放不下，会被移除。");
    SAYS(TIOBoardAskReset(ok).message, @"Your layout is removed from the glasses and from this phone.", @"你的布局将从眼镜和手机上删除。");
    SAYS(TIOBoardAskReset(off).message, @"Your layout is removed from the glasses and from this phone. This dashboard comes back when the glasses next start.", @"你的布局将从眼镜和手机上删除。眼镜下次启动后会恢复此仪表盘。");
    SAYS(TIOBoardAskUndo(YES).message, @"This phone goes back to the built-in layout.", @"手机将恢复为内置布局。");
    SAYS(TIOBoardAskUndo(NO).message, @"This phone goes back to the layout on the glasses.", @"手机将恢复为眼镜上的布局。");
    a = TIOBoardAskBeforeSend(TIOBoardQuestionTwoLayouts);
    assert(a.options.count == 2 && !a.destructive); SAYS(a.options[0], @"Use the glasses' layout", @"使用眼镜上的布局"); SAYS(a.options[1], @"Keep this phone's", @"保留手机上的布局");
    assert(TIOBoardAskBeforeSend(TIOBoardQuestionForeign).destructive && !TIOBoardAskBeforeSend(TIOBoardQuestionSameAgain).destructive && TIOBoardAskAdd().options.count == 2);
    NSArray<TIOBoardAsk *> *all = @[TIOBoardAskDelete(1, 2), TIOBoardAskGrid(0, 2), TIOBoardAskAdd(), TIOBoardAskUndo(YES), TIOBoardAskReset(off), a, TIOBoardAskBeforeSend(TIOBoardQuestionForeign), TIOBoardAskBeforeSend(TIOBoardQuestionSameAgain)];
    for (TIOBoardAsk *q in all) { Whole(q.title); if (q.message) Whole(q.message); assert([q.title hasSuffix:Zh ? @"？" : @"?"] || q.options.count == 2); for (NSString *o in q.options) Whole(o); }
}

// The texts themselves: no name of the protocol or of a build, and row titles of three words at most.
static void Texts(void) {
    NSRegularExpression *inside = [NSRegularExpression regularExpressionWithPattern:@"\\b(records?|tokens?|CRC|TMG\\w*|TB[SR]|commit|query|packets?|generation|guard|slots?|payload|drafts?|bytes?|sync)\\b|草稿|令牌|校验|数据包|字节|协议" options:NSRegularExpressionCaseInsensitive error:nil];
    __block NSUInteger count = 0;
    [TIOStringTable() enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSArray<NSString *> *text, BOOL *stop) {
        (void)stop;
        if (![key hasPrefix:@"board."]) return;
        count++;
        for (NSString *t in text) if (!t.length || [inside firstMatchInString:t options:0 range:NSMakeRange(0, t.length)]) { fprintf(stderr, "%s: \"%s\"\n", key.UTF8String, t.UTF8String); exit(1); }
        assert(![text[0] isEqual:text[1]] || [key isEqual:@"board.out.join"]);
    }];
    assert(count > 180);
    for (NSString *row in @[@"add", @"leftEnd", @"rightEnd", @"hold", @"click", @"undo", @"reset", @"clock.show", @"clock.style", @"clock.size", @"clock.position", @"clock.24h", @"countdown", @"grid", @"name", @"delete.this", @"block.clockStyle", @"item.event", @"item.todo", @"item.turn", @"item.playing"]) {
        NSArray *text = TIOStringTable()[[@"board." stringByAppendingString:row]];
        assert(text && [text[0] componentsSeparatedByString:@" "].count <= 3);
    }
    // The page's help: four headings in each language, by the rule of TIOHelpView.
    for (NSString *t in TIOStringTable()[@"board.info"]) for (NSString *part in [t componentsSeparatedByString:@"\n\n"]) { assert([t componentsSeparatedByString:@"\n\n"].count == 4 && [part componentsSeparatedByString:@"\n"].count == 2 && [part componentsSeparatedByString:@"\n"][0].length < 20); }
}

int main(int argc, char **argv) {
    @autoreleasepool {
        assert(argc == 2);
        Licenses(@(argv[1]));
        Texts();
        for (int zh = 0; zh < 2; zh++) { Speak(zh); Rows(); Full(); Stops(); AllStates(); Names(); Spoken(); Questions(); }
        puts("BoardWordsTests: PASS");
    }
    return 0;
}
