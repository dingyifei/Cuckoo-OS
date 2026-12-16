#import "RemindersSync.h"
#import "RemindersPage.h"
#import "TodoCodec.h"
#import "TodoProtocol.h"
#include <assert.h>
// The takeover without a phone or glasses: which messages it holds and takes, and what it sends in which order, against
// a small model of the glasses' to-do list. Synthetic titles only.

static NSData *Frame(NSUInteger type,NSDictionary *body){NSData *d=TIOTodoFrame(type,body);assert(d);return d;}
static NSInteger TypeOf(NSData *d){return [TIOTodoEnvelope(d)[@"type"] integerValue];}
static NSDictionary *Body(NSData *d){return TIOTodoEnvelope(d)[@"json"];}

// The glasses, as their firmware treats the messages the addon sends: type 6 replaces the list and puts back the absent
// done rows that were ticked without the phone, type 7 erases todoTotal IDs, type 15 is answered without titles.
@interface Glasses : NSObject
@property NSMutableDictionary<NSString *,NSMutableDictionary *> *rows;
@property NSMutableArray *incoming;
@property BOOL deaf;
@end
@implementation Glasses
- (instancetype)init{if((self=[super init])){_rows=[NSMutableDictionary new];_incoming=[NSMutableArray new];}return self;}
- (NSData *)take:(NSData *)payload{
    NSDictionary *b=Body(payload);
    switch(TypeOf(payload)){
        case 6:{
            if([b[@"batchNo"] isEqual:@1])[self.incoming removeAllObjects];
            [self.incoming addObjectsFromArray:b[@"eventList"]];
            if(![b[@"isLastBatch"] boolValue])return nil;
            NSMutableDictionary *next=[NSMutableDictionary new];
            for(NSDictionary *r in self.incoming){
                NSString *k=[r[@"eventID"] stringValue];NSMutableDictionary *n=[r mutableCopy];NSDictionary *old=self.rows[k];
                if(old[@"offline"]&&[r[@"lastModifiedTime"] longLongValue]<[old[@"offline"] longLongValue]){n[@"status"]=@1;n[@"offline"]=old[@"offline"];}
                next[k]=n;
            }
            for(NSString *k in self.rows)if(!next[k]&&[self.rows[k][@"status"] isEqual:@1]&&self.rows[k][@"offline"])next[k]=self.rows[k];
            self.rows=next;return nil;
        }
        case 7:{
            NSArray *ids=b[@"eventIDList"];assert([b[@"scheduleTotal"] isEqual:@0]);
            for(NSUInteger i=0;i<ids.count&&i<[b[@"todoTotal"] unsignedIntegerValue];i++)[self.rows removeObjectForKey:[ids[i] stringValue]];
            return Frame(14,@{@"chunkId":b[@"chunkId"],@"successCount":@(ids.count),@"todoTotal":b[@"todoTotal"],@"scheduleTotal":@0,@"failList":@[]});
        }
        case 15:{
            NSMutableArray *list=[NSMutableArray new];
            for(NSString *k in self.rows){
                NSMutableDictionary *r=[@{@"eventType":@1,@"eventID":self.rows[k][@"eventID"],@"status":self.rows[k][@"status"]} mutableCopy];
                if(self.rows[k][@"offline"])r[@"offlineCompletedModifiedTime"]=self.rows[k][@"offline"];
                [list addObject:r];
            }
            return Frame(16,@{@"batchNo":@1,@"isLastBatch":@YES,@"needFullData":@NO,@"chunkInfo":@{},@"dataList":list});
        }
        default:return nil;
    }
}
- (NSArray *)titles:(NSInteger)status{
    NSMutableArray *a=[NSMutableArray new];for(NSDictionary *r in self.rows.allValues)if([r[@"status"] integerValue]==status)[a addObject:r[@"title"]];
    return [a sortedArrayUsingSelector:@selector(compare:)];
}
- (NSString *)idOf:(NSString *)title{for(NSString *k in self.rows)if([self.rows[k][@"title"] isEqual:title])return k;return nil;}
- (NSString *)openIDOf:(NSString *)title{for(NSString *k in self.rows)if([self.rows[k][@"title"] isEqual:title]&&[self.rows[k][@"status"] integerValue]==0)return k;return nil;}
@end

// The phone around the sync: reminders in a dictionary, a clock that moves only when told.
@interface Phone : NSObject
@property TIORemindersSync *sync;
@property Glasses *glasses;
@property NSMutableDictionary<NSString *,NSMutableDictionary *> *reminders;   // nil: EventKit does not answer
@property NSSet<NSString *> *unchosen;   // reminders in lists that are switched off
@property NSMutableArray<NSData *> *sent;
@property NSMutableArray<NSDictionary *> *timers;
@property NSDate *now;
@property BOOL linked;
@property NSInteger refuse;             // sends that fail before one goes out again
@property TIORemindersOrder order;
@property TIORemindersMode savedMode;
@property NSDictionary *savedState;
@property NSUInteger saves,completions;
@end
static NSCalendar *UTC(void){NSCalendar *c=[NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];c.timeZone=[NSTimeZone timeZoneForSecondsFromGMT:0];return c;}
@implementation Phone
- (instancetype)initWithMode:(TIORemindersMode)mode state:(NSDictionary *)state{
    if(!(self=[super init]))return nil;
    _glasses=[Glasses new];_reminders=[NSMutableDictionary new];_sent=[NSMutableArray new];_timers=[NSMutableArray new];
    _now=[NSDate dateWithTimeIntervalSince1970:1796558400];_linked=YES;_savedMode=mode;_savedState=state;   // 12:00 UTC
    TIORemindersSync *s=_sync=[[TIORemindersSync alloc]initWithMode:mode];__weak Phone *p=self;
    s.state=state;
    s.ready=^{return p.linked;};
    s.send=^BOOL(NSData *payload){
        if(p.refuse>0){p.refuse--;return NO;}
        assert(payload);[p.sent addObject:payload];
        if(p.glasses.deaf)return YES;
        NSData *answer=[p.glasses take:payload];if(answer)p.sync.after(0.05,^{[p deliver:answer];});
        return YES;
    };
    s.fetch=^(BOOL everyList,void (^done)(NSArray *)){
        NSMutableArray *a=p.reminders?[NSMutableArray new]:nil;
        for(NSDictionary *r in p.reminders.allValues){
            BOOL unchosen=[p.unchosen containsObject:r[@"id"]];if(unchosen&&!everyList)continue;
            NSMutableDictionary *c=[r mutableCopy];if(unchosen)c[@"unchosen"]=@YES;
            [a addObject:c];
        }
        p.sync.after(0.01,^{done(a);});
    };
    s.complete=^BOOL(NSString *ident,__unused NSString *ext,BOOL completed){
        NSMutableDictionary *r=p.reminders[ident];if(!r)return NO;
        p.completions++;[p set:r done:completed];
        p.sync.after(1,^{[p.sync check];});   // EventKit's own change notice
        return YES;
    };
    s.order=^{return p.order;};s.now=^{return p.now;};s.calendar=^{return UTC();};s.changed=^{};
    s.after=^(NSTimeInterval seconds,dispatch_block_t block){[p.timers addObject:@{@"at":[p.now dateByAddingTimeInterval:seconds],@"do":[block copy]}];};
    s.save=^(TIORemindersMode m,NSDictionary *st){
        p.saves++;p.savedMode=m;
        NSData *d=st?TIORemindersStateEncode(st):nil;assert(!st||d);   // whatever is saved can be read back
        p.savedState=d?TIORemindersStateDecode(d):nil;
    };
    return self;
}
- (void)deliver:(NSData *)payload{
    TIORemindersEvent kind=TIORemindersEventOf(payload,self.sync.asked,self.sync.deleting);
    if(kind!=TIORemindersEventPass&&kind!=TIORemindersEventDrop)[self.sync glassesSent:kind payload:payload tick:nil];
}
- (void)add:(NSString *)ident made:(NSTimeInterval)ago due:(NSTimeInterval)due{
    self.reminders[ident]=[@{@"id":ident,@"ext":[@"X" stringByAppendingString:ident],@"title":[@"synthetic " stringByAppendingString:ident],@"completed":@NO,
        @"created":[self.now dateByAddingTimeInterval:-ago],@"modified":[self.now dateByAddingTimeInterval:-ago],@"due":[self.now dateByAddingTimeInterval:due]} mutableCopy];
}
- (void)repeat:(NSMutableDictionary *)r from:(NSDate *)due{
    r[@"due"]=due;
    r[@"occurrence"]=TIORemindersOccurrence([UTC() components:NSCalendarUnitYear|NSCalendarUnitMonth|NSCalendarUnitDay|NSCalendarUnitHour|NSCalendarUnitMinute fromDate:due]);
}
// What Reminders does with a completion. A repeating one moves on to its next date and leaves a done copy under another
// identifier: that is how EventKit is taken to do it, not yet seen on a phone.
- (void)set:(NSMutableDictionary *)r done:(BOOL)done{
    if(done&&r[@"occurrence"]){
        NSMutableDictionary *copy=[r mutableCopy];copy[@"id"]=[NSString stringWithFormat:@"%@ done %lu",r[@"id"],(unsigned long)self.reminders.count];
        copy[@"ext"]=copy[@"id"];[copy removeObjectForKey:@"occurrence"];self.reminders[copy[@"id"]]=copy;
        r[@"modified"]=self.now;[self repeat:r from:[r[@"due"] dateByAddingTimeInterval:86400]];
        r=copy;
    }
    r[@"completed"]=@(done);r[@"modified"]=self.now;if(done)r[@"completedAt"]=self.now;else [r removeObjectForKey:@"completedAt"];
}
- (void)wait:(NSTimeInterval)seconds{
    NSDate *end=[self.now dateByAddingTimeInterval:seconds];
    for(NSUInteger guard=0;;guard++){
        assert(guard<5000);   // the sequence always comes to rest
        NSDictionary *next=nil;for(NSDictionary *t in self.timers)if(!next||[t[@"at"] compare:next[@"at"]]==NSOrderedAscending)next=t;
        if(!next||[next[@"at"] compare:end]==NSOrderedDescending)break;
        [self.timers removeObjectIdenticalTo:next];self.now=next[@"at"];((dispatch_block_t)next[@"do"])();
    }
    self.now=end;
}
- (void)tick:(NSString *)wire done:(BOOL)done{
    if(self.glasses.rows[wire])self.glasses.rows[wire][@"status"]=@(done?1:0);   // a number in their answer, not true
    [self.sync glassesSent:TIORemindersEventTick payload:NSData.data tick:@{@"wireId":wire,@"status":@(done?1:0)}];
}
- (NSArray *)types{NSMutableArray *a=[NSMutableArray new];for(NSData *d in self.sent)[a addObject:@(TypeOf(d))];return a;}
- (NSUInteger)count:(NSInteger)type{NSUInteger n=0;for(NSNumber *t in self.types)if(t.integerValue==type)n++;return n;}
@end

static void TestMessages(void){
    // Held: everything about to-dos. Passing: everything about the calendar, and kinds nobody knows.
    NSDictionary *todo=@{@"eventType":@1,@"eventID":@5,@"title":@"synthetic",@"status":@0};
    assert(TIORemindersHoldsStockSend(Frame(2,todo))&&TIORemindersHoldsStockSend(Frame(6,@{@"batchNo":@1,@"eventList":@[todo]}))&&TIORemindersHoldsStockSend(Frame(8,@{})));
    for(NSNumber *t in @[@1,@3,@4,@5,@11,@12,@14,@16,@99])assert(!TIORemindersHoldsStockSend(Frame(t.unsignedIntegerValue,@{@"eventType":@1})));
    assert(TIORemindersHoldsStockSend(Frame(7,@{@"todoTotal":@2,@"scheduleTotal":@0,@"eventIDList":@[@1,@2]}))&&TIORemindersHoldsStockSend(Frame(7,@{@"todoTotal":@1})));
    assert(!TIORemindersHoldsStockSend(Frame(7,@{@"todoTotal":@1,@"scheduleTotal":@1}))&&!TIORemindersHoldsStockSend(Frame(7,@{@"scheduleTotal":@1}))&&!TIORemindersHoldsStockSend(Frame(7,@{})));
    assert(TIORemindersHoldsStockSend(Frame(9,TIOTodoStatusBody()))&&!TIORemindersHoldsStockSend(Frame(9,@{@"eventType":@0})));
    assert(TIORemindersHoldsStockSend(Frame(15,TIOTodoQueryBody(NO)))&&TIORemindersHoldsStockSend(Frame(15,@{}))&&!TIORemindersHoldsStockSend(Frame(15,@{@"eventType":@0})));
    assert(!TIORemindersHoldsStockSend(nil)&&!TIORemindersHoldsStockSend((id)@"x")&&!TIORemindersHoldsStockSend(NSData.data));
    // A list whose JSON cannot be read is still a list.
    const uint8_t bad[]={8,1,16,6,0x1a,2,'{','x'},badOther[]={8,1,16,5,0x1a,2,'{','x'};
    assert(TIORemindersHoldsStockSend([NSData dataWithBytes:bad length:8])&&!TIORemindersHoldsStockSend([NSData dataWithBytes:badOther length:8]));

    NSData *tick=Frame(4,@{@"eventType":@1,@"eventID":@5,@"status":@1}),*meeting=Frame(4,@{@"eventType":@0,@"eventID":@5,@"status":@1});
    assert(TIORemindersEventOf(tick,NO,0)==TIORemindersEventTick&&TIORemindersEventOf(meeting,NO,0)==TIORemindersEventPass);
    NSData *ours=Frame(16,@{@"dataList":@[@{@"eventType":@1,@"eventID":@5,@"status":@1}]}),*calendar=Frame(16,@{@"dataList":@[@{@"eventType":@0,@"eventID":@6,@"status":@0}]}),*none=Frame(16,@{@"dataList":@[]});
    assert(TIORemindersEventOf(ours,YES,0)==TIORemindersEventReply&&TIORemindersEventOf(ours,NO,0)==TIORemindersEventDrop);
    assert(TIORemindersEventOf(calendar,YES,0)==TIORemindersEventPass&&TIORemindersEventOf(calendar,NO,0)==TIORemindersEventPass);
    assert(TIORemindersEventOf(none,YES,0)==TIORemindersEventReply&&TIORemindersEventOf(none,NO,0)==TIORemindersEventPass);
    assert(TIORemindersEventOf(Frame(16,@{@"dataList":@"?"}),NO,0)==TIORemindersEventDrop);
    NSData *receipt=Frame(14,@{@"chunkId":@7,@"successCount":@1});
    assert(TIORemindersEventOf(receipt,NO,7)==TIORemindersEventReceipt&&TIORemindersEventOf(receipt,NO,8)==TIORemindersEventPass&&TIORemindersEventOf(receipt,NO,0)==TIORemindersEventPass);
    assert(TIORemindersEventOf(Frame(13,@{}),YES,7)==TIORemindersEventPass&&TIORemindersEventOf(nil,YES,7)==TIORemindersEventPass);
}

static void TestOffByDefault(void){
    Phone *p=[[Phone alloc]initWithMode:(TIORemindersMode)7 state:nil];[p add:@"a" made:100 due:100];   // an unknown stored value is off
    assert(p.sync.mode==TIORemindersModeOff);
    [p.sync linkCameUp];[p.sync check];[p tick:@"1" done:YES];[p.sync linkWentDown];[p.sync turnOff];[p wait:100];
    assert(!p.sent.count&&!p.saves&&!p.completions&&!p.timers.count);
}

static Phone *Running(void){
    Phone *p=[[Phone alloc]initWithMode:TIORemindersModeOff state:nil];
    [p add:@"a" made:300 due:3000];[p add:@"b" made:200 due:2000];[p add:@"c" made:100 due:1000];
    p.glasses.rows[@"77"]=[@{@"eventID":@77,@"status":@0,@"title":@"theirs open"} mutableCopy];
    p.glasses.rows[@"78"]=[@{@"eventID":@78,@"status":@1,@"title":@"theirs done",@"offline":@5} mutableCopy];
    [p.sync turnOn];[p wait:30];
    return p;
}

static void TestTakeover(void){
    Phone *p=Running();
    // Status and question, then the list, then the delete for the done row of the RayNeo app the list would leave.
    assert([p.types isEqual:(@[@9,@15,@6,@7])]&&[Body(p.sent[3])[@"eventIDList"] isEqual:@[@78]]);
    assert([[p.glasses titles:0] isEqual:(@[@"synthetic a",@"synthetic b",@"synthetic c"])]&&![p.glasses titles:1].count);
    assert(p.savedMode==TIORemindersModeOn&&[p.savedState[@"fp"] length]==64&&p.sync.lastSent&&!p.sync.busy&&!p.sync.deleting);
    // Nothing changed: nothing is sent.
    [p.sync check];[p.sync turnOn];[p wait:30];assert(p.sent.count==4);
    // A change sends the whole list once, however many notices come.
    [p add:@"d" made:0 due:50];[p.sync check];[p.sync check];[p.sync check];[p wait:30];
    assert([p count:6]==2&&[p.glasses titles:0].count==4);
    // The order is a change too, and no ID changes with it.
    NSArray *ids=[p.glasses.rows.allKeys sortedArrayUsingSelector:@selector(compare:)];
    p.order=TIORemindersOrderDue;[p.sync check];[p wait:30];assert([p count:6]==3);
    assert([[p.glasses.rows.allKeys sortedArrayUsingSelector:@selector(compare:)] isEqual:ids]);
    [p.sync check];[p wait:30];assert([p count:6]==3);
    // So is a new day, when nothing else changed.
    p.now=[p.now dateByAddingTimeInterval:86400];[p.sync check];[p wait:30];assert([p count:6]==4);
    // And a new connection, two seconds in; the link going away before that sends nothing.
    [p.sync linkCameUp];[p wait:1];[p.sync linkWentDown];[p wait:30];assert([p count:6]==4);
    [p.sync linkCameUp];[p wait:1];assert([p count:15]==4);[p wait:30];assert([p count:6]==5);
    // More rows than one message holds go out as several, in order, with one chunkId.
    for(int i=0;i<90;i++)[p add:[NSString stringWithFormat:@"long title number %03d %@",i,[@"" stringByPaddingToLength:80 withString:@"x" startingAtIndex:0]] made:10 due:10];
    NSUInteger before=p.sent.count;[p.sync check];[p wait:60];
    NSMutableArray *batches=[NSMutableArray new],*chunks=[NSMutableArray new];
    for(NSData *d in [p.sent subarrayWithRange:NSMakeRange(before,p.sent.count-before)])if(TypeOf(d)==6){[batches addObject:Body(d)[@"batchNo"]];[chunks addObject:Body(d)[@"chunkId"]];}
    assert(batches.count>=2&&[NSSet setWithArray:chunks].count==1);
    for(NSUInteger i=0;i<batches.count;i++)assert([batches[i] isEqual:@(i+1)]);
    assert([p.glasses titles:0].count==94);
}

static void TestTicks(void){
    Phone *p=Running();NSString *a=[p.glasses idOf:@"synthetic a"];
    [p tick:a done:YES];[p wait:30];
    assert([p.reminders[@"a"][@"completed"] isEqual:@YES]&&p.completions==1&&[[p.glasses titles:1] isEqual:@[@"synthetic a"]]);
    [p tick:a done:NO];[p wait:30];   // ticked by mistake and opened again on the glasses
    assert([p.reminders[@"a"][@"completed"] isEqual:@NO]&&[p.glasses titles:0].count==3);
    // A tick that says what is already so writes nothing; one for a row nobody knows brings the list back.
    NSUInteger pushes=[p count:6];[p tick:a done:NO];[p wait:30];assert(p.completions==2&&[p count:6]==pushes);
    [p tick:@"12345" done:YES];[p wait:30];assert(p.completions==2&&[p count:6]==pushes+1);
    // The same in the middle of a push: another one follows.
    [p add:@"z" made:0 due:1];[p.sync check];while([p count:6]==pushes+1)[p wait:0.05];
    [p tick:@"12345" done:YES];[p wait:30];assert([p count:6]==pushes+3);
    // A reminder that cannot be written: the glasses get the list again and show it open.
    p.sync.complete=^BOOL(__unused NSString *i,__unused NSString *e,__unused BOOL c){return NO;};
    [p tick:a done:YES];[p wait:30];assert([p count:6]==pushes+4&&[p.glasses titles:0].count==4);
    // Ticked and opened again before the tick was looked up: the last one counts.
    p=Running();a=[p.glasses idOf:@"synthetic a"];[p tick:a done:YES];[p tick:a done:NO];[p wait:30];
    assert([p.reminders[@"a"][@"completed"] isEqual:@NO]&&[p.glasses titles:0].count==3);
}

static Phone *Repeating(void){Phone *p=Running();[p repeat:p.reminders[@"a"] from:p.reminders[@"a"][@"due"]];[p.sync check];[p wait:30];return p;}
// How many dates a repeating "a" has moved on from its first, which Running puts 3000 s after the start.
static NSInteger Moved(Phone *p){return (NSInteger)(([p.reminders[@"a"][@"due"] timeIntervalSince1970]-1796558400-3000)/86400);}
static void TestRepeating(void){
    // Ticked, and opened again at once: that date stays done, and the next one comes as a new row.
    Phone *p=Repeating();NSString *first=[p.glasses openIDOf:@"synthetic a"];assert(!Moved(p));
    [p tick:first done:YES];[p wait:0.3];[p tick:first done:NO];[p wait:30];
    assert(p.completions==1&&Moved(p)==1&&!p.glasses.rows[first]&&[p.glasses titles:0].count==3&&[[p.glasses titles:1] isEqual:@[@"synthetic a"]]);
    // The same with a third tap, all before the first was looked up: still one date.
    Phone *quick=Repeating();NSString *row=[quick.glasses openIDOf:@"synthetic a"];
    [quick tick:row done:YES];[quick tick:row done:NO];[quick tick:row done:YES];[quick wait:30];assert(quick.completions==1&&Moved(quick)==1);
    // A late tick on the old row does not reach the next date.
    [p tick:first done:YES];[p wait:30];assert(p.completions==1&&Moved(p)==1);
    // Done on the phone, and the old row ticked before the new list is there: the same.
    p=Repeating();[p set:p.reminders[@"a"] done:YES];[p tick:[p.glasses openIDOf:@"synthetic a"] done:YES];[p wait:30];assert(!p.completions&&Moved(p)==1);
    // The new row is the next date, and a tick on it is taken as one for that date.
    [p tick:[p.glasses openIDOf:@"synthetic a"] done:YES];[p wait:30];assert(p.completions==1&&Moved(p)==2);
}

static void TestFailures(void){
    // Reminders that cannot be read are not an empty list.
    Phone *p=Running();NSDictionary *kept=p.reminders;NSUInteger n=p.sent.count;
    p.reminders=nil;[p.sync linkCameUp];[p wait:60];assert(p.sent.count==n&&p.sync.unread&&p.glasses.rows.count==3);
    p.reminders=[kept mutableCopy];[p.sync check];[p wait:60];assert(!p.sync.unread&&p.sent.count>n);
    // No answer: asked three times, then the list without a delete; it counts as unconfirmed and goes again next time.
    p=Running();n=p.sent.count;p.glasses.deaf=YES;[p.sync linkCameUp];[p wait:60];
    NSArray *late=[p.types subarrayWithRange:NSMakeRange(n,p.sent.count-n)];
    assert([late isEqual:(@[@9,@15,@9,@15,@9,@15,@6])]&&!p.sync.lastSent&&!p.sync.busy);
    p.glasses.deaf=NO;[p.sync check];[p wait:60];assert(p.sync.lastSent&&[p count:6]==3);
    // A message that does not go out: tried again after ten seconds, three times at most.
    p=Running();n=[p count:6];p.refuse=1;[p add:@"d" made:0 due:9];[p.sync check];[p wait:60];
    assert([p count:6]==n+1&&[p.glasses titles:0].count==4);
    p=Running();n=p.sent.count;p.refuse=1000;[p add:@"d" made:0 due:9];[p.sync check];[p wait:600];
    assert(p.sent.count==n&&p.refuse==1000-4&&!p.sync.busy&&[p.savedState[@"fp"] length]==64);
    // Cut in the middle of the list: what was sent does not count, the IDs are known, and the next link sends all of it.
    p=Running();[p add:@"d" made:0 due:9];[p.sync check];while([p count:6]<2)[p wait:0.05];
    [p.sync linkWentDown];p.linked=NO;[p wait:60];
    assert(!p.sync.busy&&[p.savedState[@"fp"] isEqual:@""]&&[p.savedState[@"map"] count]==4);
    p.linked=YES;[p.sync linkCameUp];[p wait:60];assert([p count:6]==3&&[p.savedState[@"fp"] length]==64);
    // No link, or a firmware update that has it: nothing goes out.
    p=Running();n=p.sent.count;p.linked=NO;[p add:@"e" made:0 due:9];[p.sync check];[p tick:[p.glasses idOf:@"synthetic a"] done:YES];[p wait:60];
    assert(p.sent.count==n&&p.completions==1);
}

static void TestSwitchedOff(void){
    // Off with glasses there: the list goes, the done rows go, and only then is it off.
    Phone *p=Running();[p tick:[p.glasses idOf:@"synthetic a"] done:YES];[p wait:30];assert([p.glasses titles:1].count==1);
    NSUInteger n=p.sent.count;[p.sync turnOff];assert(p.sync.mode==TIORemindersModeClearing&&p.savedMode==TIORemindersModeClearing&&p.savedState);
    while([p count:7]<2)[p wait:0.05];assert(p.sync.mode==TIORemindersModeClearing);
    [p wait:30];
    NSArray *last=[p.types subarrayWithRange:NSMakeRange(n,p.sent.count-n)];
    assert([last isEqual:(@[@9,@15,@6,@7])]&&!p.glasses.rows.count&&p.sync.mode==TIORemindersModeOff&&p.savedMode==TIORemindersModeOff&&!p.savedState);
    [p.sync linkCameUp];[p.sync check];[p wait:60];assert(p.sent.count==n+4);
    // Off without glasses, or with glasses that do not answer: it waits, over a restart of the app too.
    p=Running();p.linked=NO;[p.sync linkWentDown];[p.sync turnOff];[p wait:600];assert(p.sync.mode==TIORemindersModeClearing&&p.glasses.rows.count==3);
    p.linked=YES;p.glasses.deaf=YES;[p.sync linkCameUp];[p wait:600];assert(p.sync.mode==TIORemindersModeClearing&&[p count:6]==1);
    Phone *q=[[Phone alloc]initWithMode:p.savedMode state:p.savedState];q.glasses=p.glasses;q.glasses.deaf=NO;
    [q.sync linkCameUp];[q wait:60];assert(q.sync.mode==TIORemindersModeOff&&!q.glasses.rows.count&&!q.savedState);
    // On again before that: the list is back.
    p=Running();p.linked=NO;[p.sync linkWentDown];[p.sync turnOff];[p.sync turnOn];p.linked=YES;[p.sync linkCameUp];[p wait:60];
    assert(p.sync.mode==TIORemindersModeOn&&p.glasses.rows.count==3);
    // Switched on and off before anything went out: nothing to clear.
    p=[[Phone alloc]initWithMode:TIORemindersModeOff state:nil];p.linked=NO;[p.sync turnOn];[p.sync turnOff];
    assert(p.sync.mode==TIORemindersModeOff&&!p.sent.count);
}

// Ticked on the glasses while the phone was away: the time is the glasses' own, in milliseconds.
static void Offline(Phone *p,NSString *title){
    NSMutableDictionary *r=p.glasses.rows[[p.glasses idOf:title]];assert(r);
    r[@"status"]=@1;r[@"offline"]=@((long long)(p.now.timeIntervalSince1970*1000));
}
static void TestOffline(void){
    // Away, a tick, back: the reminder is completed before the list goes out, so one list is enough.
    Phone *p=Running();[p.sync linkWentDown];p.linked=NO;[p wait:600];Offline(p,@"synthetic a");[p wait:600];
    p.linked=YES;[p.sync linkCameUp];[p wait:60];
    assert(p.completions==1&&[p.reminders[@"a"][@"completed"] isEqual:@YES]&&[p count:6]==2);
    assert([[p.glasses titles:1] isEqual:@[@"synthetic a"]]&&[p.glasses titles:0].count==2);
    // Seen again at the next connection: already done, nothing to write.
    [p.sync linkCameUp];[p wait:60];assert(p.completions==1);
    // Changed on the phone after the tick: the phone wins and the glasses show it open.
    p=Running();[p.sync linkWentDown];p.linked=NO;Offline(p,@"synthetic a");[p wait:600];p.reminders[@"a"][@"modified"]=p.now;[p wait:600];
    p.linked=YES;[p.sync linkCameUp];[p wait:60];assert(!p.completions&&[p.glasses titles:0].count==3&&![p.glasses titles:1].count);
    // Ticked, then deleted on the phone: the row goes, though the glasses would keep it.
    p=Running();[p.sync linkWentDown];p.linked=NO;Offline(p,@"synthetic a");[p wait:600];[p.reminders removeObjectForKey:@"a"];
    p.linked=YES;[p.sync linkCameUp];[p wait:60];assert(!p.completions&&p.glasses.rows.count==2&&![p.glasses titles:1].count);
    // Cannot be written: the glasses keep the tick, and it is written at a later connection.
    p=Running();BOOL (^complete)(NSString *,NSString *,BOOL)=p.sync.complete;p.sync.complete=^BOOL(__unused NSString *i,__unused NSString *e,__unused BOOL c){return NO;};
    [p.sync linkWentDown];p.linked=NO;[p wait:60];Offline(p,@"synthetic a");p.linked=YES;[p.sync linkCameUp];[p wait:60];
    assert([p.reminders[@"a"][@"completed"] isEqual:@NO]&&[p.glasses titles:1].count==1);
    p.sync.complete=complete;[p.sync linkCameUp];[p wait:60];assert(p.completions==1&&[p.reminders[@"a"][@"completed"] isEqual:@YES]);
    // Ticked away and opened again on the glasses just after they answered: the reminder ends up open.
    p=Running();NSString *a=[p.glasses idOf:@"synthetic a"];[p.sync linkWentDown];p.linked=NO;[p wait:60];Offline(p,@"synthetic a");p.linked=YES;[p.sync linkCameUp];
    while(!p.sync.asked)[p wait:0.002];while(p.sync.asked)[p wait:0.002];
    [p.glasses.rows[a] removeObjectForKey:@"offline"];[p tick:a done:NO];[p wait:60];
    assert([p.reminders[@"a"][@"completed"] isEqual:@NO]&&[p.glasses titles:0].count==3);
    // A change made while the glasses were being asked is in the list that goes out.
    p=Running();NSUInteger asks=[p count:15];[p.sync linkCameUp];while([p count:15]==asks)[p wait:0.02];
    [p add:@"d" made:0 due:9];[p wait:60];assert([p count:6]==2&&[p.glasses titles:0].count==4);
}

// Back at the glasses, twice: what the first connection leaves on them must not count at the second.
static void BackTwice(Phone *p){for(int i=0;i<2;i++){[p.sync linkWentDown];p.linked=YES;[p.sync linkCameUp];[p wait:60];}}
static void TestOfflineOther(void){
    // A repeating reminder was done on the phone, then its old row was ticked away from it: the next date stays open.
    Phone *p=Repeating();[p.sync linkWentDown];p.linked=NO;[p wait:600];[p set:p.reminders[@"a"] done:YES];[p wait:600];Offline(p,@"synthetic a");[p wait:60];
    BackTwice(p);assert(!p.completions&&Moved(p)==1&&[p.glasses titles:0].count==3);
    // Ticked only on the glasses, whose clock is 30 s ahead: one date is done, not two.
    p=Repeating();[p.sync linkWentDown];p.linked=NO;[p wait:60];p.now=[p.now dateByAddingTimeInterval:30];Offline(p,@"synthetic a");p.now=[p.now dateByAddingTimeInterval:-28];
    BackTwice(p);assert(p.completions==1&&Moved(p)==1&&[p.glasses titles:0].count==3);
    // Two reminders with one external identifier, the ticked one deleted: the other one stays open, in a chosen list or not.
    for(int other=0;other<2;other++){
        p=Running();p.reminders[@"a"][@"ext"]=@"shared";p.reminders[@"b"][@"ext"]=@"shared";if(other)p.unchosen=[NSSet setWithObject:@"b"];
        [p.sync check];[p wait:30];[p.sync linkWentDown];p.linked=NO;[p wait:60];Offline(p,@"synthetic a");[p.reminders removeObjectForKey:@"a"];[p wait:60];
        BackTwice(p);assert(!p.completions&&[p.reminders[@"b"][@"completed"] isEqual:@NO]&&[p.glasses titles:0].count==(other?1:2)&&![p.glasses titles:1].count);
    }
    // A full sync gives every reminder and list a new identifier, so RemindersSource.m marks none as unchosen: a tick made
    // before it is found by the external one, here while the switch goes off.
    p=Running();[p.sync linkWentDown];p.linked=NO;[p wait:60];Offline(p,@"synthetic a");NSMutableDictionary *renamed=[NSMutableDictionary new];
    for(NSMutableDictionary *r in p.reminders.allValues){r[@"id"]=[@"new " stringByAppendingString:r[@"id"]];renamed[r[@"id"]]=r;}
    p.reminders=renamed;[p.sync turnOff];BackTwice(p);
    assert(p.completions==1&&[renamed[@"new a"][@"completed"] isEqual:@YES]&&!p.glasses.rows.count&&p.sync.mode==TIORemindersModeOff);
}

// Ticks and the switch going off: the row is taken away only after its tick is in Reminders.
static void TestSwitchedOffWithTicks(void){
    // Ticked without the phone, then switched off before the glasses are back.
    Phone *p=Running();[p.sync linkWentDown];p.linked=NO;[p wait:60];Offline(p,@"synthetic a");[p wait:60];[p.sync turnOff];
    NSUInteger n=p.sent.count;p.linked=YES;[p.sync linkCameUp];[p wait:60];
    assert(p.completions==1&&[p.reminders[@"a"][@"completed"] isEqual:@YES]&&!p.glasses.rows.count&&p.sync.mode==TIORemindersModeOff);
    assert([[p.types subarrayWithRange:NSMakeRange(n,p.sent.count-n)] isEqual:(@[@9,@15,@6,@7])]);
    // The same over a restart of the app.
    p=Running();[p.sync linkWentDown];p.linked=NO;Offline(p,@"synthetic a");[p.sync turnOff];
    Phone *q=[[Phone alloc]initWithMode:p.savedMode state:p.savedState];q.glasses=p.glasses;q.reminders=p.reminders;
    [q.sync linkCameUp];[q wait:60];assert(q.completions==1&&!q.glasses.rows.count&&q.sync.mode==TIORemindersModeOff);
    // Changed on the phone after the tick: the phone wins here too.
    p=Running();[p.sync linkWentDown];p.linked=NO;Offline(p,@"synthetic a");[p wait:60];p.reminders[@"a"][@"modified"]=p.now;[p.sync turnOff];
    p.linked=YES;[p.sync linkCameUp];[p wait:60];assert(!p.completions&&!p.glasses.rows.count&&p.sync.mode==TIORemindersModeOff);
    // Ticked with the phone there, just before the switch and just after it.
    p=Running();[p tick:[p.glasses idOf:@"synthetic a"] done:YES];[p.sync turnOff];[p tick:[p.glasses idOf:@"synthetic b"] done:YES];[p wait:60];
    assert(p.completions==2&&!p.glasses.rows.count&&p.sync.mode==TIORemindersModeOff);
    // Reminders that cannot be read or written do not keep the switch from working; that tick is lost.
    p=Running();[p.sync linkWentDown];p.linked=NO;Offline(p,@"synthetic a");p.reminders=nil;[p.sync turnOff];
    p.linked=YES;[p.sync linkCameUp];[p wait:60];assert(!p.completions&&!p.glasses.rows.count&&p.sync.mode==TIORemindersModeOff);
    p=Running();[p.sync linkWentDown];p.linked=NO;Offline(p,@"synthetic a");p.sync.complete=^BOOL(__unused NSString *i,__unused NSString *e,__unused BOOL c){return NO;};[p.sync turnOff];
    p.linked=YES;[p.sync linkCameUp];[p wait:60];assert([p.reminders[@"a"][@"completed"] isEqual:@NO]&&!p.glasses.rows.count&&p.sync.mode==TIORemindersModeOff);
    // Ticked without the phone, then its list is switched off: the tick counts, and the row goes.
    p=Running();[p.sync linkWentDown];p.linked=NO;Offline(p,@"synthetic a");p.unchosen=[NSSet setWithObject:@"a"];
    p.linked=YES;[p.sync linkCameUp];[p wait:60];
    assert(p.completions==1&&[p.reminders[@"a"][@"completed"] isEqual:@YES]&&[[p.glasses titles:0] isEqual:(@[@"synthetic b",@"synthetic c"])]&&![p.glasses titles:1].count);
}

int main(void){@autoreleasepool{
    TestMessages();TestOffByDefault();TestTakeover();TestTicks();TestRepeating();TestFailures();TestOffline();TestOfflineOther();TestSwitchedOff();TestSwitchedOffWithTicks();
    puts("PASS: reminders sync; held and taken messages, off by default, push order and batches, ticks, ticks made without the phone, lost answers and links, switching off. Synthetic data only.");
}return 0;}
