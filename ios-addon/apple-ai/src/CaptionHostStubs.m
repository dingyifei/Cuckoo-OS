// For AppleCaptionPanelTests.swift: what LocalTranslationEntry.m needs besides the screen hold. No glasses are there.
#import "AppleAI.h"
#import "DisplayPhoneUI.h"
#import "NavigationSubtitleHUD.h"
#import "SubtitleHUDCore.h"
#import "TIOConfirm.h"
#import "TIOLanguage.h"
BOOL TIOAppleAILoaded(void){return YES;}
NSDictionary *TIOSubtitleNavigationStatus(void){return @{@"available":@YES,@"sid":@"",@"phase":@"idle"};}
BOOL TIOSubtitleConfirmIdle(void){return YES;}
NSString *TIOSubtitleLiveCaptionStart(void){return nil;}
BOOL TIOSubtitleNavigationText(NSString *sid,NSString *text){return NO;}
void TIOSubtitleNavigationStop(NSString *sid,NSString *reason){}
BOOL TIOCaptionInputAllowed(NSString *phase,BOOL pending,BOOL externalConflict){return YES;}
BOOL TDPPhoneCaptionInputIdle(void){return YES;}
NSString *TIOText(NSString *key){return key;}
void TIONotice(UIViewController *from,NSString *title,NSString *message){abort();}   // the page opens
