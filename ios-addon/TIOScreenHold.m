#import "TIOScreenHold.h"
#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
#endif
static NSMutableSet<NSString *> *Holders;static BOOL Before;static BOOL (^Read)(void);static void (^Write)(BOOL);
void TIOScreenHoldSetFlag(BOOL (^read)(void),void (^write)(BOOL)){Read=[read copy];Write=[write copy];}
static BOOL Flag(void){
#if TARGET_OS_IPHONE
 if(!Read)return UIApplication.sharedApplication.idleTimerDisabled;
#endif
 return Read?Read():NO;
}
static void SetFlag(BOOL on){
#if TARGET_OS_IPHONE
 if(!Write){UIApplication.sharedApplication.idleTimerDisabled=on;return;}
#endif
 if(Write)Write(on);
}
BOOL TIOScreenHeld(NSString *who){return [Holders containsObject:who];}
void TIOScreenHold(NSString *who,BOOL on){
 if(!Holders)Holders=[NSMutableSet new];
 if(on){if(!Holders.count)Before=Flag();[Holders addObject:who];SetFlag(YES);return;}
 if(![Holders containsObject:who])return;
 [Holders removeObject:who];if(!Holders.count)SetFlag(Before);
}
