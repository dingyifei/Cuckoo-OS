// The floating button (SyncEntry in Addon.m, which test.py cuts into addon-entry.inc) follows the app's language while it
// stands there. No host window: the title is set before the button is placed.
#import <UIKit/UIKit.h>
#import "EntryButton.h"
#import "OwnWindow.h"
#import "TIODesign.h"
#import "TIOLanguage.h"
#include <assert.h>
#include <stdio.h>
@implementation TIOOwnWindow @end
UIWindow *TIOHostWindow(void) {return nil;}
@interface TIOEntryTarget:NSObject @end
@implementation TIOEntryTarget + (void)show {} @end
static UIButton *Entry;static TIOOwnWindow *EntryWindow;
static BOOL TIOInsideTurboHub(UIViewController *top) {return NO;}
static void NoteEntry(UIWindow *host,BOOL presented,UIViewController *top,NSString *state,NSString *reason) {}
#import "addon-entry.inc"

static void Reads(NSString *language) {
    TIOSetUILanguageOverride(language);SyncEntry(@"timer");
    assert([[Entry titleForState:UIControlStateNormal] isEqual:TIOTextForLanguage(@"hub.entry",language)]);
    assert([Entry.accessibilityLabel isEqual:TIOTextForLanguage(@"hub.title",language)]);
}
int main(void) {@autoreleasepool {
    assert(![TIOTextForLanguage(@"hub.entry",@"en") isEqual:TIOTextForLanguage(@"hub.entry",@"zh-Hans")]);
    Reads(@"en");UIButton *first=Entry;
    Reads(@"zh-Hans");Reads(@"en");assert(Entry==first);
    puts("entry-language: the floating button's title and its VoiceOver name follow the language");
}return 0;}
