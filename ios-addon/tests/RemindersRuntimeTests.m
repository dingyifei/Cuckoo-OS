// Apple Reminders on the glasses on RayNeo AI 1.0.37: the real runtime, rules and connection (RemindersRuntime.m, RemindersSync.m,
// ProtocolContext.m) on stand-ins for EventKit and for RayNeo's connection, with the glasses' first answer still to come.
// What it pins: until the page's switch is on no reminder is read, not for the page either, although iOS gave RayNeo AI access, and the
// RayNeo app's to-dos pass; glasses that aren't known get nothing; once they are known and the switch is on, the question goes out.
// In real time: a list goes out 2 s after the link.
#import "FeaturesOffHarness.h"
#import "ExperimentalOTAFlash.h"
#import "RemindersRuntime.h"
#import "RemindersSource.h"
#import "TodoCodec.h"
#import "TodoProtocol.h"

static NSUInteger Reads;   // how often the reminders themselves were read
NSNotificationName const TIORemindersDidChangeNotification=@"TIORemindersDidChange";
TIORemindersAccess TIORemindersAuthorization(void){return TIORemindersAccessFull;}
NSArray<NSDictionary *> *TIORemindersLists(void){return @[@{@"id":@"L1",@"title":@"One"}];}
void TIORemindersFetch(NSArray<NSString *> *lists,BOOL everyList,void(^done)(NSArray<NSDictionary *> *)){(void)lists;(void)everyList;Reads++;dispatch_async(dispatch_get_main_queue(),^{done(@[@{@"id":@"r1",@"title":@"synthetic",@"completed":@NO}]);});}
BOOL TIORemindersSetCompleted(NSString *ident,NSString *ext,BOOL completed){(void)ident;(void)ext;(void)completed;return YES;}
void TIORemindersObserveChanges(void){}
NSDictionary *TIOOTAFlashStatus(void){return @{@"stage":@0};}

static NSArray<NSNumber *> *Sent(void){   // the types of the to-do messages that reached RayNeo's connection
 NSMutableArray *types=[NSMutableArray new];
 for(NSUInteger i=0;i<Calls.count;i++)if([Calls[i] isEqual:@"business 22"])[types addObject:TIOTodoEnvelope(Payloads[i])[@"type"]];
 return types;
}
static BOOL Held(void){   // the RayNeo app sends its list
 id call=[FlutterMethodCall methodCallWithMethodName:@"rayneonet_sendMessage" arguments:@{@"deviceId":Peer,@"businessId":@22,@"payload":[FlutterStandardTypedData typedDataWithBytes:TIOTodoFrame(6,TIOTodoListBodies(@[],1,8192)[0])]}];
 __block id answer=nil;BOOL held=TIORemindersHoldCall(call,^(id v){answer=v;});CHECK(!held||[answer[@"success"] isEqual:@YES]);return held;
}
static NSDictionary *Page(void){__block NSDictionary *last=nil;TIORemindersPageFacts(^(NSDictionary *f){last=f;});Spin(0.05);return last;}
static void Forget(void){for(NSString *k in @[@"TIORemindersMode",@"TIORemindersLists"])[NSUserDefaults.standardUserDefaults removeObjectForKey:k];}

int main(void){@autoreleasepool{
 CHECK([NSHomeDirectory() containsString:@"catalyst-home"]);Forget();atexit(Forget);Features=Gate=YES;
 TIORemindersStart();StockConnects();Known(YES);Spin(2.5);
 // Off, with access to Reminders and with known glasses: nothing read, nothing sent, nothing held. The page shows the lists alone.
 CHECK(!Sent().count&&!Held());
 NSDictionary *page=Page();CHECK([page[@"lists"] count]==1&&!page[@"counts"]&&!page[@"failed"]&&Reads==0);
 // On, but the glasses aren't known (they were flashed, say): they get nothing, and the RayNeo app's list stays here.
 Known(NO);TIORemindersSetShown(YES);Spin(2.5);
 CHECK(!Sent().count&&Held());
 // Known again: the state and the question, by itself.
 Known(YES);Spin(2.5);
 CHECK([Sent() isEqual:(@[@9,@15])]&&Reads>0);
 CHECK([Page()[@"counts"][@"open"] isEqual:@1]);
 // The glasses' answer stays from the RayNeo app; another question's doesn't.
 CHECK(!TIORemindersConsume(@{@"eventType":@"messageReceived",@"message":@{@"businessId":@21,@"deviceId":Peer,@"payload":[NSData data]}}));
 TIORemindersSetShown(NO);Spin(0.05);CHECK(!Held());
 printf("PASS: reminders runtime: nothing read, sent or held before the switch is on, nothing to glasses that aren't known, the question once they are (%u checks)\n",Checks);
}return 0;}
