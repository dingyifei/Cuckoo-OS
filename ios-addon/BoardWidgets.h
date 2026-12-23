#import <Foundation/Foundation.h>
/* Whether the schedule and the to-dos are among the widgets of RayNeo's own dashboard. The glasses pass events and to-dos on to our dashboard
 * only then. The list is read and never changed. */
typedef NS_ENUM(NSInteger,TIOBoardWidgetsState){TIOBoardWidgetsNotKnown,TIOBoardWidgetsPresent,TIOBoardWidgetsAbsent};
/* The schedule, and the to-dos, for the glasses connected now. Main thread. */
TIOBoardWidgetsState TIOBoardWidgetsNow(void);
TIOBoardWidgetsState TIOBoardWidgetsTodosNow(void);
/* What the glasses' answer about their widget list says: YES, NO, or nil for any other message and any form that is not known. */
NSNumber *TIOBoardWidgetsHaveSchedule(NSDictionary *event);
NSNumber *TIOBoardWidgetsHaveTodos(NSDictionary *event);
/* The answer to our own question. Any thread. */
BOOL TIOBoardWidgetsIsOurs(NSDictionary *event);
/* Learns from the answers to RayNeo's own questions; the message goes on unchanged. Main thread. */
void TIOBoardObserveEvent(NSDictionary *event);

/* ---- for BoardSend.m, which knows the connected glasses and sends. Main thread. ---- */
/* peer: the glasses connected now. clock: seconds. changed: the state may be another one now. */
void TIOBoardWidgetsSetUp(NSString *(^peer)(void),double(^clock)(void),void(^changed)(void));
/* Asks the connected glasses for their widget list, once; without an answer in time the state is NotKnown. NO: nothing went out. */
BOOL TIOBoardWidgetsAsk(BOOL(^send)(NSData *question));
/* The question on its way out now, byte for byte. */
BOOL TIOBoardWidgetsIsQuestion(NSData *packet);
/* A question is out and its time is not over. */
BOOL TIOBoardWidgetsAsking(void);
/* Takes the answer to our own question, also a late one. */
BOOL TIOBoardWidgetsConsume(NSDictionary *event);
