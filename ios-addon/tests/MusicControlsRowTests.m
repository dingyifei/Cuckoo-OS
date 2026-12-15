// The Music page's controls row (MusicControlsRow.m) with the real UIKit (Mac Catalyst): three buttons with tags 0, 1, 2 whose
// presses call `pressed` with -1 (Previous), 0 (Play or Pause), 1 (Next); and an update with the same or a new state keeps the same
// button objects (the 0.5 s refresh updates the row in place: no button is replaced under a finger or VoiceOver's focus), changing
// only the middle symbol, its VoiceOver value and each button's enabled state. The player's side of the mapping (pressControl:) is
// pinned by music-glasses-controls.
#import <UIKit/UIKit.h>
#import "MusicControlsRow.h"
#include <stdio.h>
#include <stdlib.h>
static unsigned Checks;
// A tap as UIKit dispatches it: every target-action pair the button registered for touch-up-inside (a process with no running
// UIApplication cannot route sendActionsForControlEvents:, so the pairs are performed directly).
static void Tap(UIButton *b){
 for(id target in b.allTargets)for(NSString *action in [b actionsForTarget:target forControlEvent:UIControlEventTouchUpInside]){
  SEL sel=NSSelectorFromString(action);IMP imp=[target methodForSelector:sel];((void(*)(id,SEL,id))imp)(target,sel,b);}
}
#define CHECK(x) do { Checks++; if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();} } while(0)

int main(void){@autoreleasepool{
 TMMusicControlsRow *row=[[TMMusicControlsRow alloc] initWithLabels:@[@"Previous",@"Play or pause",@"Next"]];
 NSArray<UIButton *> *buttons=row.buttons;
 CHECK(buttons.count==3&&[row.arrangedSubviews isEqualToArray:buttons]);
 for(NSInteger i=0;i<3;i++)CHECK(buttons[(NSUInteger)i].tag==i);
 CHECK([buttons[0].accessibilityLabel isEqual:@"Previous"]&&[buttons[1].accessibilityLabel isEqual:@"Play or pause"]&&[buttons[2].accessibilityLabel isEqual:@"Next"]);
 CHECK([buttons[1].accessibilityIdentifier isEqual:@"music-control-play"]);
 // Presses: which = tag - 1.
 NSMutableArray<NSNumber *> *pressed=[NSMutableArray array];
 row.pressed=^(NSInteger which){[pressed addObject:@(which)];};
 for(UIButton *b in buttons)Tap(b);
 CHECK([pressed isEqualToArray:(@[@-1,@0,@1])]);
 // Updates in place: the same buttons; the middle symbol and value follow the shown state; enabled per button.
 __block NSUInteger asked=0;
 [row showPlaying:NO playingValue:@"Playing" pausedValue:@"Paused" enabled:^BOOL(NSInteger which){asked++;return YES;}];
 UIImage *play=[buttons[1] imageForState:UIControlStateNormal];
 CHECK(play&&[buttons[1].accessibilityValue isEqual:@"Paused"]&&buttons[0].enabled&&buttons[1].enabled&&buttons[2].enabled&&asked==3);
 [row showPlaying:NO playingValue:@"Playing" pausedValue:@"Paused" enabled:^BOOL(NSInteger which){return YES;}];
 CHECK([row.buttons isEqualToArray:buttons]&&row.buttons[1]==buttons[1]&&[buttons[1] imageForState:UIControlStateNormal]==play);   // nothing changed: untouched
 [row showPlaying:YES playingValue:@"Playing" pausedValue:@"Paused" enabled:^BOOL(NSInteger which){return which==0;}];
 UIImage *pause=[buttons[1] imageForState:UIControlStateNormal];
 CHECK(row.buttons[0]==buttons[0]&&row.buttons[1]==buttons[1]&&row.buttons[2]==buttons[2]&&[row.arrangedSubviews isEqualToArray:buttons]);
 CHECK(pause&&pause!=play&&[buttons[1].accessibilityValue isEqual:@"Playing"]&&!buttons[0].enabled&&buttons[1].enabled&&!buttons[2].enabled);
 for(int i=0;i<100;i++)[row showPlaying:(i&1) playingValue:@"Playing" pausedValue:@"Paused" enabled:^BOOL(NSInteger which){return YES;}];
 CHECK(row.buttons[0]==buttons[0]&&row.buttons[1]==buttons[1]&&row.buttons[2]==buttons[2]&&row.arrangedSubviews.count==3);
 [pressed removeAllObjects];Tap(buttons[1]);CHECK([pressed isEqualToArray:@[@0]]);
 printf("controls row: tags 0, 1, 2 press -1, 0, 1; 102 updates keep the same three buttons, the middle symbol and value follow the state\n");
 printf("music-controls-row: PASS (%u checks)\n",Checks);
}return 0;}
