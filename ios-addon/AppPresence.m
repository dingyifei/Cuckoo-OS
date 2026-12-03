#import "AppPresence.h"
#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
static NSString *EnteredBackground(void){return UIApplicationDidEnterBackgroundNotification;}
static NSString *BecameActive(void){return UIApplicationDidBecomeActiveNotification;}
BOOL TIOAppPresenceAllows(NSInteger state){return state!=UIApplicationStateBackground;}
#else
/* Host tests (macOS, no UIKit): the names UIKit's constants carry, and UIApplicationStateBackground's value. */
static NSString *EnteredBackground(void){return @"UIApplicationDidEnterBackgroundNotification";}
static NSString *BecameActive(void){return @"UIApplicationDidBecomeActiveNotification";}
BOOL TIOAppPresenceAllows(NSInteger state){return state!=2;}
#endif
@implementation TIOAppPresence{NSNotificationCenter *_center;id _left,_back;}
- (instancetype)initWithCenter:(NSNotificationCenter *)center left:(void(^)(void))left back:(void(^)(void))back{
 if((self=[super init])){
  _center=center;__weak TIOAppPresence *w=self;void(^l)(void)=[left copy],(^b)(void)=[back copy];
  /* No queue: run as UIKit posts, on the main thread, so the cancel is done before the app is suspended. */
  _left=[center addObserverForName:EnteredBackground() object:nil queue:nil usingBlock:^(NSNotification *n){(void)n;TIOAppPresence *s=w;if(!s)return;s->_away=YES;if(l)l();}];
  _back=[center addObserverForName:BecameActive() object:nil queue:nil usingBlock:^(NSNotification *n){(void)n;TIOAppPresence *s=w;if(!s||!s->_away)return;s->_away=NO;if(b)b();}];
 }
 return self;
}
- (void)dealloc{[_center removeObserver:_left];[_center removeObserver:_back];}
@end
