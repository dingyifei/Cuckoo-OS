#import <Foundation/Foundation.h>
#import "BoardLink.h"
/* The app's one draft store and one layout link, and what the connected glasses can do with a layout. Main thread only. */
TIOBoardDraft *TIOBoardDraftShared(void);
TIOBoardLink *TIOBoardLinkShared(void);

/* What the connected glasses can do with a layout. NotKnown: they did not say, which is no reason to offer an update. */
typedef NS_ENUM(NSInteger,TIOBoardAbility){TIOBoardAbilityNotConnected,TIOBoardAbilityAsking,TIOBoardAbilityNotKnown,TIOBoardAbilityNeedsFirmware,TIOBoardAbilityReady};
TIOBoardAbility TIOBoardAbilityNow(void);
/* Asks the glasses for their status, which says what they can do. The only way for a page to ask. NO: nothing went out. */
BOOL TIOBoardAskGlasses(void);

BOOL TIOBoardConsume(NSDictionary *event);
/* No transfer is under way and no question of ours is out. */
BOOL TIOBoardIdleForOTA(void);
/* The draft, the link or what is known of the glasses changed. */
extern NSString *const TIOBoardDidChangeNotification;
