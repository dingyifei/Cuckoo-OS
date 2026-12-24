#import "RemindersSync.h"
#import "RemindersPage.h"
#import "TodoCodec.h"
#import "TodoProtocol.h"

// The message type alone, for a message whose JSON cannot be read: the two fields every to-do message starts with.
static NSInteger LeadingType(NSData *d){const uint8_t *b=d.bytes;return d.length>=4&&b[0]==8&&b[2]==16&&b[3]<128?b[3]:0;}
static NSInteger Int(id v,NSInteger none){return [v isKindOfClass:NSNumber.class]?[v integerValue]:none;}
BOOL TIORemindersHoldsStockSend(NSData *payload){
    if(![payload isKindOfClass:NSData.class])return NO;
    NSDictionary *e=TIOTodoEnvelope(payload),*b=e[@"json"];
    switch(e?[e[@"type"] integerValue]:LeadingType(payload)){
        case 2:case 6:case 8:return YES;
        case 7:return Int(b[@"todoTotal"],0)>0&&Int(b[@"scheduleTotal"],0)<=0;
        case 9:return Int(b[@"eventType"],0)==1;
        case 15:return e&&Int(b[@"eventType"],1)!=0;   // without a kind it asks for both lists
        default:return NO;
    }
}
TIORemindersEvent TIORemindersEventOf(NSData *payload,BOOL asked,uint32_t deleting){
    if(![payload isKindOfClass:NSData.class])return TIORemindersEventPass;
    NSDictionary *e=TIOTodoEnvelope(payload),*b=e[@"json"];
    switch(e?[e[@"type"] integerValue]:LeadingType(payload)){
        case 4:return Int(b[@"eventType"],1)==0?TIORemindersEventPass:TIORemindersEventTick;
        case 14:return deleting&&Int(b[@"chunkId"],0)==(NSInteger)deleting?TIORemindersEventReceipt:TIORemindersEventPass;
        case 16:{
            NSDictionary *r=TIOTodoQueryReply(payload);
            if(!r)return TIORemindersEventDrop;   // unreadable: it may hold our rows
            if([r[@"items"] count])return asked?TIORemindersEventReply:TIORemindersEventDrop;
            return asked&&![r[@"schedules"] integerValue]?TIORemindersEventReply:TIORemindersEventPass;
        }
        default:return TIORemindersEventPass;
    }
}

static const NSTimeInterval SettleFor=2,AnswerIn=5,Pace=0.2,RetryIn=10;
static const NSUInteger AskTimes=3,RetryTimes=3;

@interface TIORemindersSync()
@property(atomic) TIORemindersMode mode;
@property(atomic) BOOL asked;
@property(atomic) uint32_t deleting;
@end
@implementation TIORemindersSync{
    BOOL _fresh;        // the glasses may hold something else than the state says
    BOOL _again;        // something changed during this run
    NSUInteger _run;    // the run under way; a late answer or timer of an older one finds another number and stops
    NSUInteger _link;   // the same for timers that wait for a link
    NSUInteger _question,_retries;
    void (^_answer)(NSDictionary *reply);
    NSMutableArray<void (^)(NSArray<NSDictionary *> *)> *_looks;
}
- (instancetype)initWithMode:(TIORemindersMode)mode{
    if((self=[super init])){_mode=mode==TIORemindersModeOn||mode==TIORemindersModeClearing?mode:TIORemindersModeOff;_fresh=YES;_looks=[NSMutableArray array];}
    return self;
}
- (void)stop{_run++;_busy=NO;_again=NO;self.asked=NO;_answer=nil;self.deleting=0;}
- (void)keep:(NSDictionary *)state{self.state=state;self.save(self.mode,state);}

- (void)turnOn{
    if(self.mode==TIORemindersModeOn)return;
    [self stop];_fresh=YES;_retries=0;self.mode=TIORemindersModeOn;[self keep:self.state];self.changed();[self run];
}
- (void)turnOff{
    if(self.mode!=TIORemindersModeOn)return;
    [self stop];_retries=0;_unread=NO;_lastSent=nil;
    // Nothing of ours ever went out: nothing to take back.
    self.mode=self.state?TIORemindersModeClearing:TIORemindersModeOff;
    [self keep:self.state];self.changed();[self run];
}
- (void)giveBack{
    if(self.mode!=TIORemindersModeClearing)return;
    [self stop];_retries=0;self.mode=TIORemindersModeOff;[self keep:nil];self.changed();
}
- (void)linkCameUp{
    if(self.mode==TIORemindersModeOff)return;
    _fresh=YES;_retries=0;[self runIn:SettleFor];self.changed();
}
- (void)linkWentDown{
    _link++;[self stop];_fresh=YES;if(self.mode!=TIORemindersModeOff)self.changed();
}
- (void)check{[self run];}
- (void)runIn:(NSTimeInterval)seconds{
    NSUInteger link=++_link;__weak typeof(self) weak=self;
    self.after(seconds,^{typeof(self) s=weak;if(s&&s->_link==link)[s run];});
}

- (void)run{
    if(self.mode==TIORemindersModeOff)return;
    if(_busy){_again=YES;return;}
    if(!self.ready())return;   // the next link, or the next change, comes back here
    NSUInteger run=++_run;_busy=YES;_again=NO;self.changed();
    __weak typeof(self) weak=self;
    if(self.mode==TIORemindersModeClearing){
        [self ask:run times:AskTimes then:^(NSDictionary *reply){[weak takeBack:reply run:run then:^{[weak clear:reply run:run];}];}];
        return;
    }
    [self plan:run then:^(NSDictionary *plan){
        typeof(self) s=weak;if(!s)return;
        if(!TIORemindersNeedsPush(s.state,plan,s->_fresh)){[s finish:run];return;}
        [s ask:run times:AskTimes then:^(NSDictionary *reply){
            [weak takeBack:reply run:run then:^{[weak plan:run then:^(NSDictionary *now){[weak push:now reply:reply run:run];}];}];
        }];
    }];
}
// What was ticked on the glasses while the phone was away goes into Reminders before the list goes out or is taken
// away; before it goes out the list is read again, as the answer may have taken seconds. Every list is looked at: the
// row may be from one that is no longer chosen. A reminder that cannot be written stays open on the phone and done on
// the glasses, whose own rule keeps a tick that is newer than the row; when the list is taken away, that tick is lost.
- (void)takeBack:(NSDictionary *)reply run:(NSUInteger)run then:(dispatch_block_t)then{
    if(run!=_run)return;
    if(!reply){then();return;}
    __weak typeof(self) weak=self;
    [self look:^(NSArray<NSDictionary *> *reminders){
        typeof(self) s=weak;if(!s||run!=s->_run)return;
        NSMutableDictionary *byID=[NSMutableDictionary dictionary];for(NSDictionary *r in reminders)if(r[@"id"])byID[r[@"id"]]=r;
        for(NSDictionary *w in TIORemindersOfflineWrites(reply,TIORemindersStateMap(s.state),byID))s.complete(w[@"id"],w[@"ext"],[w[@"completed"] boolValue]);
        then();
    }];
}
- (void)finish:(NSUInteger)run{
    if(run!=_run)return;
    BOOL again=_again;[self endRun];self.changed();
    if(again)[self run];
}
- (void)endRun{_run++;_busy=NO;_again=NO;self.asked=NO;_answer=nil;}
// A message did not go out. What the glasses hold now is not known, so the whole list goes again.
- (void)fail:(NSUInteger)run{
    if(run!=_run)return;
    [self endRun];_fresh=YES;self.changed();
    if(_retries++<RetryTimes)[self runIn:RetryIn];
}
- (void)plan:(NSUInteger)run then:(void (^)(NSDictionary *plan))then{
    __weak typeof(self) weak=self;
    self.fetch(NO,^(NSArray<NSDictionary *> *reminders){
        typeof(self) s=weak;if(!s||run!=s->_run)return;
        s->_unread=!reminders;
        if(!reminders){[s finish:run];return;}   // no access or no answer is not an empty list: the glasses keep theirs
        then(TIORemindersPlanInOrder(reminders,s.now(),s.calendar(),TIORemindersSendCap,s.order()));
    });
}
- (void)ask:(NSUInteger)run times:(NSUInteger)times then:(void (^)(NSDictionary *reply))then{
    if(run!=_run)return;
    if(!self.ready()||!self.send(TIOTodoFrame(9,TIOTodoStatusBody()))||!self.send(TIOTodoFrame(15,TIOTodoQueryBody(NO)))){[self fail:run];return;}
    NSUInteger question=++_question;_answer=[then copy];self.asked=YES;
    __weak typeof(self) weak=self;
    self.after(AnswerIn,^{
        typeof(self) s=weak;if(!s||run!=s->_run||question!=s->_question||!s.asked)return;
        if(times>1){[s ask:run times:times-1 then:then];return;}
        s.asked=NO;s->_answer=nil;then(nil);
    });
}
- (void)push:(NSDictionary *)plan reply:(NSDictionary *)reply run:(NSUInteger)run{
    if(run!=_run)return;
    uint32_t chunk=TIORemindersNextChunk(self.state);
    NSMutableArray<NSData *> *frames=[self list:plan[@"rows"] chunk:chunk];
    [self addDeletes:reply?TIORemindersStaleDone(reply,plan):@[] to:frames chunk:chunk];
    // The IDs are kept before the first message and the fingerprint after the last: a tick during the push finds its
    // reminder, and a push that is cut short counts as not sent.
    NSDictionary *sent=TIORemindersStateAfterPush(self.state,plan,chunk);
    NSMutableDictionary *begun=[sent mutableCopy];begun[@"fp"]=@"";[self keep:begun];
    // Without an answer nobody knows whether the glasses were there: the next look sends the list again. Said now, not
    // at the end: a tick during the push may ask for another one.
    _fresh=!reply;
    __weak typeof(self) weak=self;
    [self send:frames from:0 run:run then:^{
        typeof(self) s=weak;if(!s)return;
        s->_retries=0;s->_lastSent=reply?s.now():nil;[s keep:sent];[s finish:run];
    }];
}
// Switched off: an empty list takes the open rows away, a delete the done ones. Only glasses that answered are known to
// be there; without an answer the reminders count as still on them, and the RayNeo app waits. Reminders that cannot be
// read do not hold this up: the switch must also work after access was taken away.
- (void)clear:(NSDictionary *)reply run:(NSUInteger)run{
    if(run!=_run)return;
    if(!reply){[self fail:run];return;}
    uint32_t chunk=TIORemindersNextChunk(self.state);NSArray *ids=TIORemindersStaleDone(reply,@{});
    NSMutableArray<NSData *> *frames=[self list:@[] chunk:chunk];[self addDeletes:ids to:frames chunk:chunk];
    __weak typeof(self) weak=self;
    [self send:frames from:0 run:run then:^{
        typeof(self) s=weak;if(!s)return;
        // A late second answer from before the clearing may still name reminders: the RayNeo app must not see it.
        s.after(SettleFor,^{
            typeof(self) t=weak;if(!t||run!=t->_run)return;
            t.mode=TIORemindersModeOff;[t keep:nil];[t finish:run];
        });
    }];
}
- (NSMutableArray<NSData *> *)list:(NSArray *)rows chunk:(uint32_t)chunk{
    NSMutableArray *frames=[NSMutableArray array];
    for(NSDictionary *b in TIOTodoListBodies(rows,chunk,TIORemindersMessageBudget))[frames addObject:TIOTodoFrame(6,b)];
    return frames;
}
- (void)addDeletes:(NSArray<NSNumber *> *)ids to:(NSMutableArray<NSData *> *)frames chunk:(uint32_t)chunk{
    self.deleting=ids.count?chunk:0;
    for(NSDictionary *b in ids.count?TIOTodoDeleteBodies(ids,chunk):@[])[frames addObject:TIOTodoFrame(7,b)];
}
- (void)send:(NSArray<NSData *> *)frames from:(NSUInteger)i run:(NSUInteger)run then:(dispatch_block_t)then{
    if(run!=_run)return;
    if(i==frames.count){then();return;}
    if(!self.ready()||!self.send(frames[i])){[self fail:run];return;}
    __weak typeof(self) weak=self;
    self.after(Pace,^{[weak send:frames from:i+1 run:run then:then];});
}

// What the glasses say is looked up and written one at a time, in the order it came. A tick looked up before the one ahead
// of it is written would see the old state: a row ticked and opened again at once would stay done in Reminders, and one
// ticked again would also complete the next date of a repeating reminder.
- (void)look:(void (^)(NSArray<NSDictionary *> *reminders))use{
    [_looks addObject:[use copy]];if(_looks.count==1)[self nextLook];
}
- (void)nextLook{
    __weak typeof(self) weak=self;
    self.fetch(YES,^(NSArray<NSDictionary *> *reminders){
        typeof(self) s=weak;if(!s)return;
        void (^use)(NSArray<NSDictionary *> *)=s->_looks.firstObject;use(reminders);[s->_looks removeObjectAtIndex:0];
        if(s->_looks.count)[s nextLook];
    });
}
- (void)glassesSent:(TIORemindersEvent)kind payload:(NSData *)payload tick:(NSDictionary *)tick{
    if(kind==TIORemindersEventReceipt){self.deleting=0;return;}
    if(kind==TIORemindersEventReply){
        NSDictionary *reply=self.asked?TIOTodoQueryReply(payload):nil;if(!reply)return;
        void (^answer)(NSDictionary *)=_answer;self.asked=NO;_answer=nil;if(answer)answer(reply);
        return;
    }
    // A tick counts until the rows are gone, also after the switch went off.
    if(kind!=TIORemindersEventTick||!tick||self.mode==TIORemindersModeOff)return;
    __weak typeof(self) weak=self;
    [self look:^(NSArray<NSDictionary *> *reminders){
        typeof(self) s=weak;if(!s||s.mode==TIORemindersModeOff)return;
        NSMutableDictionary *byID=[NSMutableDictionary dictionary];for(NSDictionary *r in reminders)if(r[@"id"])byID[r[@"id"]]=r;
        NSDictionary *write=reminders?TIORemindersTickWrite(tick,TIORemindersStateMap(s.state),byID):nil;
        // A tick that could not become a change in Reminders: the glasses get the list again and show what is true.
        if(!write||(write.count&&!s.complete(write[@"id"],write[@"ext"],[write[@"completed"] boolValue])))s->_fresh=YES;
        [s run];
    }];
}
@end
