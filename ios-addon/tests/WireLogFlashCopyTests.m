// C41 (p5n): the Wire log page does not start a recording while a flash copy runs (or the installer mark is read), the other way round
// from FlashDump's refusal (flashDump.problem.recording). The real page (WireLogUI.m) and recorder (WireLog.m); the flash copy, the
// dialogs and the rest of the app are made up.
#import <UIKit/UIKit.h>
#import "WireLog.h"
#import "WireLogUI.h"
#import "TIOLanguage.h"
#include <assert.h>
#include <stdio.h>

static BOOL Copying;
static NSString *Noticed;
static void (^Confirmed)(void);
BOOL TIOFlashDumpRunning(void) { return Copying; }
void TIONotice(UIViewController *v, NSString *t, NSString *m) { (void)v; (void)t; Noticed = m; }
void TIOConfirm(UIViewController *h, NSString *t, NSString *m, NSString *a, BOOL d, void (^go)(void)) { (void)h; (void)t; (void)m; (void)a; (void)d; Confirmed = go; }
void TIOStyleResearchCell(UITableViewCell *c) { (void)c; }
void TIOAttachInfo(UIViewController *v, NSString *t, NSString *b) { (void)v; (void)t; (void)b; }
NSDictionary *TIOGlassesChannelTrafficStatus(void) { return @{}; }
NSString *TIOHostProfile(void) { return nil; }
NSString *TIOChannelCallOrigin(id reply) { (void)reply; return @"cuckoo"; }

static void Tap(UIViewController *page, UISwitch *sw) {
    sw.on = YES; Noticed = nil; Confirmed = nil;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    [page performSelector:NSSelectorFromString(@"toggleRecording:") withObject:sw];
#pragma clang diagnostic pop
}

int main(void) {
    @autoreleasepool {
        NSString *why = TIOText(@"wirelog.record.flashCopy");
        assert(why.length && ![why isEqualToString:@"wirelog.record.flashCopy"]);
        UIViewController *page = TIOWireLogController(); UISwitch *sw = [UISwitch new];
        assert(!TIOWireLogActive());
        // A copy runs: refused at once, with the reason, and nothing asked or started.
        Copying = YES; Tap(page, sw);
        assert([Noticed isEqualToString:why] && !Confirmed && !sw.on && !TIOWireLogActive());
        // A copy starts while Record is being asked: refused on Record.
        Copying = NO; Tap(page, sw);
        assert(!Noticed && Confirmed && !sw.on);
        Copying = YES; Confirmed();
        assert([Noticed isEqualToString:why] && !TIOWireLogActive());
        // No copy: Record starts the recording, as before.
        Copying = NO; Tap(page, sw);
        assert(Confirmed); Confirmed();
        assert(!Noticed && TIOWireLogActive());
        TIOWireLogStop(); assert(!TIOWireLogActive());
        puts("wire-log-flash-copy: refused while a flash copy runs, before and on Record; starts otherwise");
    }
    return 0;
}
