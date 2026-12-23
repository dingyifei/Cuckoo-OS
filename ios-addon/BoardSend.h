#import <Foundation/Foundation.h>
#import "BoardLink.h"
#include "diagnostics.h"
/* The app's one draft store and one layout link, and what the connected glasses can do with a layout. Main thread only. */
TIOBoardDraft *TIOBoardDraftShared(void);
TIOBoardLink *TIOBoardLinkShared(void);

/* What the connected glasses can do with a layout. NotKnown: they did not say, which is no reason to offer an update. */
typedef NS_ENUM(NSInteger,TIOBoardAbility){TIOBoardAbilityNotConnected,TIOBoardAbilityAsking,TIOBoardAbilityNotKnown,TIOBoardAbilityNeedsFirmware,TIOBoardAbilityReady};
TIOBoardAbility TIOBoardAbilityNow(void);
/* The rule behind it. caps: of a status that came after the last lost link, 0 without one. takes: they said so on this link; it outlives
 * the status, which gets too old after a few minutes. */
static inline TIOBoardAbility TIOBoardAbilityOf(BOOL connected,uint32_t caps,BOOL asking,BOOL *takes){
 if(!connected)return TIOBoardAbilityNotConnected;
 if(caps)*takes=(caps&TD_CAP_BOARD_STORE)!=0;
 if(*takes)return TIOBoardAbilityReady;
 return caps?TIOBoardAbilityNeedsFirmware:asking?TIOBoardAbilityAsking:TIOBoardAbilityNotKnown;
}
/* Asks the glasses for their status, which says what they can do, and those that take a layout for RayNeo's widget list, too
 * (BoardWidgets.h). The only way for a page to ask: on opening, when the glasses are back, at Try again. NO: no status question went out. */
BOOL TIOBoardAskGlasses(void);

BOOL TIOBoardConsume(NSDictionary *event);
/* No transfer is under way and no question of ours is out. */
BOOL TIOBoardIdleForOTA(void);
/* The draft, the link or what is known of the glasses changed. */
extern NSString *const TIOBoardDidChangeNotification;
