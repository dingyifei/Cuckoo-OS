#import "BoardWidgets.h"
#import "A2UIProbe.h"
#import "DashboardCard.h"
#include <stdatomic.h>
enum{Answers=19,Todos=2,Schedule=3};   /* the type of the glasses' answers about their dashboard; two of RayNeo's widget kinds, which are numbered from 1 up: 9 today, and a later release may have more */
static const double AnswerTime=5;
static NSString *(^Peer)(void);static double(^Clock)(void);static void(^Changed)(void);
static NSMutableDictionary<NSString *,NSNumber *> *Known;   /* pair -> which of the two are in its list (Listed); in memory only */
static NSString *Asked;static NSData *Question;static double Deadline;   /* Asked: the pair a question is out to */
/* The number of our last question. RayNeo's own numbers can be as high, so only this one is ours, and it stays ours: an answer that
 * comes too late must not reach the stock app either. */
static _Atomic(uint32_t) Number;

/* The payload of a message on the launcher's business, nil for anything else. */
static NSData *Payload(NSDictionary *e){
 if(![e isKindOfClass:NSDictionary.class]||![e[@"eventType"] isEqual:@"messageReceived"])return nil;
 NSDictionary *m=e[@"message"];
 return [m isKindOfClass:NSDictionary.class]&&[m[@"businessId"] isEqual:@15]&&[m[@"payload"] isKindOfClass:NSData.class]?m[@"payload"]:nil;
}
static BOOL Kind(id n){return [n isKindOfClass:NSNumber.class]&&CFGetTypeID((__bridge CFTypeRef)n)!=CFBooleanGetTypeID()&&[n doubleValue]>=1&&[n doubleValue]==floor([n doubleValue]);}
/* Bits 1<<Todos and 1<<Schedule; nil: another message, or a form that is not known. */
static NSNumber *Listed(NSDictionary *event){
 NSDictionary *p=TIOA2UIDecode(Payload(event)),*j=p[@"json"];
 if(![p[@"type"] isEqual:@(Answers)]||![j[@"cmd"] isEqual:@"dashboard_config"]||![j[@"payload"] isKindOfClass:NSDictionary.class])return nil;
 id data=j[@"payload"][@"data"];
 if([data isKindOfClass:NSString.class])data=[NSJSONSerialization JSONObjectWithData:[data dataUsingEncoding:NSUTF8StringEncoding]?:NSData.data options:0 error:nil];
 NSArray *list=[data isKindOfClass:NSDictionary.class]?data[@"widgets"]:nil;
 if(![list isKindOfClass:NSArray.class]||[NSSet setWithArray:list].count!=list.count)return nil;
 for(id n in list)if(!Kind(n))return nil;
 return @(([list containsObject:@(Todos)]?1<<Todos:0)|([list containsObject:@(Schedule)]?1<<Schedule:0));
}
static NSNumber *Has(NSDictionary *event,int kind){NSNumber *listed=Listed(event);return listed?@((listed.intValue>>kind&1)!=0):nil;}
NSNumber *TIOBoardWidgetsHaveSchedule(NSDictionary *event){return Has(event,Schedule);}
NSNumber *TIOBoardWidgetsHaveTodos(NSDictionary *event){return Has(event,Todos);}
BOOL TIOBoardWidgetsIsOurs(NSDictionary *event){
 uint32_t number=atomic_load(&Number);if(!number)return NO;
 NSDictionary *p=TIOA2UIDecode(Payload(event));
 return [p[@"type"] isEqual:@(Answers)]&&[p[@"sequence"] isEqual:@(number)]&&[p[@"mode"] isEqual:@2];
}

void TIOBoardWidgetsSetUp(NSString *(^peer)(void),double(^clock)(void),void(^changed)(void)){Peer=[peer copy];Clock=[clock copy];Changed=[changed copy];}
static NSString *Connected(void){NSString *now=Peer?Peer():nil;return now.length?now:nil;}
/* nil: not known */
static void Learn(NSString *pair,NSNumber *listed){
 NSNumber *was=Known[pair];if(listed==was||[listed isEqual:was])return;
 if(!Known)Known=[NSMutableDictionary new];
 Known[pair]=listed;if(Changed)Changed();
}
/* A question whose time is over leaves its pair unknown: what was learned before may be old. */
static void Overdue(void){if(!Asked||Clock()<Deadline)return;NSString *pair=Asked;Asked=nil;Learn(pair,nil);}
static TIOBoardWidgetsState Now(int kind){
 Overdue();NSString *pair=Connected();NSNumber *listed=pair?Known[pair]:nil;
 return !listed?TIOBoardWidgetsNotKnown:listed.intValue>>kind&1?TIOBoardWidgetsPresent:TIOBoardWidgetsAbsent;
}
TIOBoardWidgetsState TIOBoardWidgetsNow(void){return Now(Schedule);}
TIOBoardWidgetsState TIOBoardWidgetsTodosNow(void){return Now(Todos);}
BOOL TIOBoardWidgetsAsking(void){Overdue();return Asked!=nil;}
BOOL TIOBoardWidgetsAsk(BOOL(^send)(NSData *)){
 Overdue();NSString *pair=Connected();if(!pair||[Asked isEqual:pair])return NO;
 uint32_t old=atomic_load(&Number),number;do number=0x40000000+arc4random_uniform(0x3fffffff);while(number==old);
 NSData *question=TDCRequest(number,@{@"cmd":@"dashboard_config",@"payload":@{@"version":@1,@"value":@0}});if(!question)return NO;
 Asked=pair;Deadline=Clock()+AnswerTime;atomic_store(&Number,number);   /* before it goes out: the answer comes on another thread */
 Question=question;BOOL out=send(question);Question=nil;
 if(!out){Asked=nil;atomic_store(&Number,old);}
 return out;
}
BOOL TIOBoardWidgetsIsQuestion(NSData *packet){return Question&&[packet isEqual:Question];}
BOOL TIOBoardWidgetsConsume(NSDictionary *event){
 if(!TIOBoardWidgetsIsOurs(event))return NO;
 NSString *pair=Connected();if(pair&&[event[@"message"][@"deviceId"] isEqual:pair]){if([Asked isEqual:pair])Asked=nil;Learn(pair,Listed(event));}
 return YES;
}
void TIOBoardObserveEvent(NSDictionary *event){
 NSString *pair=Connected();if(!pair||![event isKindOfClass:NSDictionary.class]||![event[@"message"] isKindOfClass:NSDictionary.class]||![event[@"message"][@"deviceId"] isEqual:pair])return;
 NSNumber *listed=Listed(event);if(!listed)return;
 if([Asked isEqual:pair])Asked=nil;   /* it says what ours would */
 Learn(pair,listed);
}
