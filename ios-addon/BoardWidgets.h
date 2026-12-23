#import <Foundation/Foundation.h>
/* Whether the schedule is among the widgets of RayNeo's own dashboard. The glasses pass events on to our dashboard only then. It is
 * read and never changed. */
typedef NS_ENUM(NSInteger,TIOBoardWidgetsState){TIOBoardWidgetsNotKnown,TIOBoardWidgetsPresent,TIOBoardWidgetsAbsent};
/* For the glasses connected now. Main thread. */
TIOBoardWidgetsState TIOBoardWidgetsNow(void);
/* What the glasses' answer about their widget list says: YES, NO, or nil for any other message and any form that is not known. */
NSNumber *TIOBoardWidgetsHaveSchedule(NSDictionary *event);
/* The answer to our own question. Any thread. */
BOOL TIOBoardWidgetsIsOurs(NSDictionary *event);
/* Learns from the answers to RayNeo's own questions; the message goes on unchanged. Main thread. */
void TIOBoardObserveEvent(NSDictionary *event);
