#import "RemindersModel.h"
#import "TodoCodec.h"
#import <CommonCrypto/CommonDigest.h>
#include <assert.h>
// Synthetic reminders only. Times are fixed; the calendar is Gregorian in one fixed zone.
static NSCalendar *Cal(void){NSCalendar *c=[NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];c.timeZone=[NSTimeZone timeZoneWithName:@"America/Los_Angeles"];return c;}
static NSDate *At(NSInteger day,NSInteger hour){NSDateComponents *k=[NSDateComponents new];k.year=2026;k.month=12;k.day=day;k.hour=hour;return [Cal() dateFromComponents:k];}
static NSDictionary *R(NSString *ident,NSString *ext,NSString *title,BOOL done,NSDictionary *more){
    NSMutableDictionary *r=[@{@"id":ident,@"ext":ext,@"title":title,@"completed":@(done),@"created":At(1,9),@"modified":At(2,9)} mutableCopy];
    [r addEntriesFromDictionary:more];return r;
}
static NSString *Wire(NSDictionary *plan,NSString *ident){for(NSString *w in plan[@"map"])if([plan[@"map"][w][@"id"] isEqual:ident])return w;return nil;}
int main(void){@autoreleasepool{
    // IDs: pinned against an independent computation (Python hashlib, low 53 bits of the first 8 bytes, big-endian).
    assert(TIORemindersEventID(@"x:abc")==8360373855383490ULL&&TIORemindersEventID(@"i:local-1")==2609062127211580ULL);
    assert(TIORemindersEventID(@"x:abc")<(1ULL<<53));

    // Titles: blanks folded, ends trimmed, cut on whole composed characters at 200 characters or 240 UTF-16 units.
    // (240 units hold at most 720 bytes, so the 800-byte bound never binds first; it stays as the firmware's limit.)
    assert([TIORemindersClampTitle(@"  buy\tmilk\n\nand  bread  ") isEqual:@"buy milk and bread"]);
    assert(!TIORemindersClampTitle(@" \n\t ")&&!TIORemindersClampTitle((id)@42));
    assert([TIORemindersClampTitle([@"" stringByPaddingToLength:300 withString:@"a" startingAtIndex:0]) length]==200);
    NSString *cjk=TIORemindersClampTitle([@"" stringByPaddingToLength:300 withString:@"字" startingAtIndex:0]);
    assert(cjk.length==200&&[cjk lengthOfBytesUsingEncoding:NSUTF8StringEncoding]==600);
    NSString *family=@"\U0001F468‍\U0001F469‍\U0001F467‍\U0001F466";   // one composed character, 11 units
    NSMutableString *many=[NSMutableString string];for(int i=0;i<30;i++)[many appendString:family];
    NSString *cut=TIORemindersClampTitle(many);
    assert(cut.length==21*11&&[cut hasSuffix:family]);
    NSMutableString *smiles=[NSMutableString string];for(int i=0;i<300;i++)[smiles appendString:@"\U0001F600"];
    assert([TIORemindersClampTitle(smiles) length]==240);

    // A plan.
    NSDate *now=At(14,12);
    NSMutableArray *list=[NSMutableArray arrayWithArray:@[
        R(@"a",@"EA",@"due tomorrow",NO,@{@"due":At(15,9)}),
        R(@"b",@"EB",@"no due, high",NO,@{@"priority":@1}),
        R(@"c",@"",@"due today, low",NO,@{@"due":At(14,18),@"priority":@9}),
        R(@"d",@"ED",@"done today",YES,@{@"completedAt":At(14,10)}),
        R(@"e",@"EE",@"done yesterday",YES,@{@"completedAt":At(13,20)}),
        R(@"f",@"EF",@" \n ",NO,@{}),
        @{@"ext":@"EG",@"title":@"no id",@"completed":@NO},
        R(@"h",@"E1",@"shared ext one",NO,@{@"due":At(20,9)}),
        R(@"i",@"E1",@"shared ext two",NO,@{@"due":At(21,9)}),
        R(@"j",@"EJ",@"bad priority",NO,@{@"priority":@12}),
    ]];
    NSDictionary *plan=TIORemindersPlan(list,now,Cal(),0);
    NSArray *titles=[plan[@"rows"] valueForKey:@"title"];
    assert([titles isEqual:(@[@"due today, low",@"due tomorrow",@"shared ext one",@"shared ext two",@"no due, high",@"done today"])]);
    assert([plan[@"open"] isEqual:@5]&&[plan[@"done"] isEqual:@1]&&[plan[@"untitled"] isEqual:@1]&&[plan[@"invalid"] isEqual:@2]&&[plan[@"dropped"] isEqual:@0]);
    assert([plan[@"day"] isEqual:@"2026-12-14"]&&[plan[@"fingerprint"] length]==64);
    NSDictionary *rowB=plan[@"rows"][4],*rowD=plan[@"rows"][5];
    assert([rowB[@"isImportant"] isEqual:@YES]&&[plan[@"rows"][0][@"isImportant"] isEqual:@NO]&&[rowD[@"status"] isEqual:@1]);
    assert([rowB[@"createTime"] unsignedLongLongValue]==(unsigned long long)At(1,9).timeIntervalSince1970*1000ULL);
    assert([rowB[@"lastModifiedTime"] unsignedLongLongValue]==(unsigned long long)At(2,9).timeIntervalSince1970);
    assert([rowB[@"eventID"] unsignedLongLongValue]==TIORemindersEventID(@"x:EB"));
    assert([plan[@"rows"][0][@"eventID"] unsignedLongLongValue]==TIORemindersEventID(@"i:c"));      // no ext: the local id
    assert([plan[@"rows"][2][@"eventID"] unsignedLongLongValue]==TIORemindersEventID(@"i:h"));      // a shared ext names neither
    assert([plan[@"rows"][3][@"eventID"] unsignedLongLongValue]==TIORemindersEventID(@"i:i"));
    assert([plan[@"map"][Wire(plan,@"h")] isEqual:(@{@"id":@"h",@"ext":@""})]);
    assert([plan[@"map"] count]==6&&[plan[@"map"][Wire(plan,@"d")] isEqual:(@{@"id":@"d",@"ext":@"ED"})]);
    // The rows are valid codec rows: they batch.
    assert(TIOTodoListBodies(plan[@"rows"],1,4096).count==1);
    // Important is high priority, 1 to 4; medium (5) is not.
    NSDictionary *prios=TIORemindersPlan(@[R(@"p4",@"",@"four",NO,@{@"priority":@4}),R(@"p5",@"",@"five",NO,@{@"priority":@5})],now,Cal(),0);
    assert([[prios[@"rows"] valueForKey:@"isImportant"] isEqual:(@[@YES,@NO])]);
    // Stable: the same reminders in another order give the same plan; a changed title changes the fingerprint.
    NSArray *reversed=list.reverseObjectEnumerator.allObjects;
    assert([TIORemindersPlan(reversed,now,Cal(),0) isEqual:plan]);
    NSMutableArray *edited=[list mutableCopy];edited[0]=R(@"a",@"EA",@"due tomorrow!",NO,@{@"due":At(15,9)});
    assert(![TIORemindersPlan(edited,now,Cal(),0)[@"fingerprint"] isEqual:plan[@"fingerprint"]]);
    // A new day: yesterday's done row leaves, the day changes.
    NSDictionary *tomorrow=TIORemindersPlan(list,At(15,8),Cal(),0);
    assert([tomorrow[@"done"] isEqual:@0]&&[tomorrow[@"day"] isEqual:@"2026-12-15"]);
    // Caps.
    NSMutableArray *big=[NSMutableArray array];for(int i=0;i<1005;i++)[big addObject:R([NSString stringWithFormat:@"n%04d",i],@"",@"x",NO,@{})];
    NSDictionary *capped=TIORemindersPlan(big,now,Cal(),0);
    assert([capped[@"rows"] count]==999&&[capped[@"dropped"] isEqual:@6]);
    assert([TIORemindersPlan(big,now,Cal(),3)[@"rows"] count]==3&&[TIORemindersPlan(big,now,Cal(),5000)[@"rows"] count]==999);

    // Ticks.
    NSMutableDictionary *byID=[NSMutableDictionary dictionary];for(NSDictionary *r in list)if([r[@"id"] length])byID[r[@"id"]]=r;
    NSDictionary *tick=@{@"wireId":Wire(plan,@"c"),@"status":@1,@"deviceId":@"synthetic"};
    assert([TIORemindersTickWrite(tick,plan[@"map"],byID) isEqual:(@{@"id":@"c",@"ext":@"",@"completed":@YES})]);
    assert([TIORemindersTickWrite(@{@"wireId":Wire(plan,@"d"),@"status":@1},plan[@"map"],byID) isEqual:@{}]);
    assert([TIORemindersTickWrite(@{@"wireId":Wire(plan,@"d"),@"status":@0},plan[@"map"],byID)[@"completed"] isEqual:@NO]);
    assert(!TIORemindersTickWrite(@{@"wireId":@"12345",@"status":@1},plan[@"map"],byID));
    assert(!TIORemindersTickWrite(@{@"wireId":Wire(plan,@"c"),@"status":@2},plan[@"map"],byID));
    NSMutableDictionary *gone=[byID mutableCopy];[gone removeObjectForKey:@"c"];assert(!TIORemindersTickWrite(tick,plan[@"map"],gone));
    // The local id changed (a full sync), the external one did not: still found; two matches: not guessed.
    NSMutableDictionary *resynced=[byID mutableCopy];[resynced removeObjectForKey:@"a"];resynced[@"a2"]=R(@"a2",@"EA",@"due tomorrow",NO,@{});
    assert([TIORemindersTickWrite(@{@"wireId":Wire(plan,@"a"),@"status":@1},plan[@"map"],resynced)[@"id"] isEqual:@"a2"]);
    resynced[@"a3"]=R(@"a3",@"EA",@"copy",NO,@{});
    assert(!TIORemindersTickWrite(@{@"wireId":Wire(plan,@"a"),@"status":@1},plan[@"map"],resynced));

    // Offline ticks from a query reply: done on the glasses after the phone's last change wins; otherwise the phone.
    unsigned long long after=(unsigned long long)At(3,9).timeIntervalSince1970,before=(unsigned long long)At(2,8).timeIntervalSince1970;
    NSDictionary *reply=@{@"items":@[
        @{@"wireId":Wire(plan,@"c"),@"status":@1,@"rawOfflineTime":[@(after*1000ULL) stringValue]},   // milliseconds
        @{@"wireId":Wire(plan,@"b"),@"status":@1,@"rawOfflineTime":[@(before) stringValue]},          // seconds, older
        @{@"wireId":Wire(plan,@"a"),@"status":@0},
        @{@"wireId":Wire(plan,@"h"),@"status":@1},                                                    // done, no offline time
        @{@"wireId":Wire(plan,@"d"),@"status":@1,@"rawOfflineTime":[@(after) stringValue]},           // already done
        @{@"wireId":@"999",@"status":@1,@"rawOfflineTime":@"1"}]};
    assert([TIORemindersOfflineWrites(reply,plan[@"map"],byID) isEqual:(@[@{@"id":@"c",@"ext":@"",@"completed":@YES}])]);

    // Two reminders with one external identifier, the ticked one gone: the other is not completed, not at once and not
    // through a later plan, where it must not stand under the ID the ticked row had.
    NSMutableDictionary *one=[byID mutableCopy];[one removeObjectForKey:@"h"];NSString *wireH=Wire(plan,@"h");
    assert(!TIORemindersTickWrite(@{@"wireId":wireH,@"status":@1},plan[@"map"],one));
    NSDictionary *late=@{@"items":@[@{@"wireId":wireH,@"status":@1,@"rawOfflineTime":[@(after) stringValue]}]};
    assert(!TIORemindersOfflineWrites(late,plan[@"map"],one).count);
    NSDictionary *without=TIORemindersPlan(one.allValues,now,Cal(),0);
    assert(Wire(without,@"i")&&!without[@"map"][wireH]&&!TIORemindersOfflineWrites(late,without[@"map"],one).count);

    // A repeating reminder: the row stands for one date. Once the reminder has moved on, a tick on that row is too late.
    NSDateComponents *parts=[NSDateComponents new];parts.year=2026;parts.month=12;parts.day=14;assert([TIORemindersOccurrence(parts) isEqual:@"2026-12-14 00:00"]);
    parts.hour=9;parts.minute=5;parts.timeZone=[NSTimeZone timeZoneForSecondsFromGMT:0];assert([TIORemindersOccurrence(parts) isEqual:@"2026-12-14 09:05"]&&[TIORemindersOccurrence(nil) isEqual:@""]);
    NSDictionary *today=R(@"pills",@"EP",@"pills",NO,@{@"due":At(14,9),@"occurrence":@"2026-12-14 09:00"}),
                 *next=R(@"pills",@"EP",@"pills",NO,@{@"due":At(15,9),@"occurrence":@"2026-12-15 09:00"});
    NSDictionary *daily=TIORemindersPlan(@[today],now,Cal(),0);NSString *wireP=Wire(daily,@"pills");
    assert([daily[@"map"][wireP] isEqual:(@{@"id":@"pills",@"ext":@"EP",@"occurrence":@"2026-12-14 09:00"})]);
    assert(![Wire(TIORemindersPlan(@[next],now,Cal(),0),@"pills") isEqual:wireP]);
    NSDictionary *tickP=@{@"wireId":wireP,@"status":@1},*awayP=@{@"items":@[@{@"wireId":wireP,@"status":@1,@"rawOfflineTime":[@(after) stringValue]}]};
    assert([TIORemindersTickWrite(tickP,daily[@"map"],@{@"pills":today})[@"completed"] isEqual:@YES]&&TIORemindersOfflineWrites(awayP,daily[@"map"],@{@"pills":today}).count==1);
    assert(!TIORemindersTickWrite(tickP,daily[@"map"],@{@"pills":next})&&!TIORemindersOfflineWrites(awayP,daily[@"map"],@{@"pills":next}).count);
    assert(!TIORemindersTickWrite(@{@"wireId":wireP,@"status":@0},daily[@"map"],@{@"pills":next}));   // opened again too late
    // It began or stopped repeating since: which date the row was for is not known.
    NSDictionary *once=R(@"pills",@"EP",@"pills",NO,@{@"due":At(14,9)});
    assert(!TIORemindersTickWrite(tickP,daily[@"map"],@{@"pills":once})&&!TIORemindersTickWrite(@{@"wireId":Wire(TIORemindersPlan(@[once],now,Cal(),0),@"pills"),@"status":@1},TIORemindersPlan(@[once],now,Cal(),0)[@"map"],@{@"pills":today}));
    NSDictionary *kept=TIORemindersStateAfterPush(nil,daily,1);assert([TIORemindersStateDecode(TIORemindersStateEncode(kept)) isEqual:kept]);
    assert([TIORemindersPlan(@[R(@"z",@"",@"z",NO,@{@"occurrence":@5})],now,Cal(),0)[@"invalid"] isEqual:@1]);

    // Done rows the push would leave behind (the glasses append back absent done rows): every done row the plan does
    // not carry, with or without an offline time; never an open row, never a row the plan carries.
    NSString *gone1=[@(TIORemindersEventID(@"x:EGONE")) stringValue];    // ticked offline, then deleted on the phone
    NSString *older=[@(TIORemindersEventID(@"x:EE")) stringValue];       // "done yesterday": the plan leaves it out
    NSDictionary *held=@{@"items":@[
        @{@"wireId":gone1,@"status":@1,@"rawOfflineTime":[@(after) stringValue]},
        @{@"wireId":older,@"status":@1},                                    // no offline time: kept by keepForPage
        @{@"wireId":@"9223372036854775807",@"status":@1},                   // a stock row, not ours: the list is ours now
        @{@"wireId":Wire(plan,@"d"),@"status":@1},                          // done today, carried as a done row
        @{@"wireId":Wire(plan,@"c"),@"status":@1,@"rawOfflineTime":@"1"},   // carried (open): the present-row rule, not this one
        @{@"wireId":@"424242",@"status":@0},                                // open and absent: the type 6 drops it
        @{@"wireId":gone1,@"status":@1},                                    // the same row again (a reply merged from two batches): once
        @{@"wireId":@"0",@"status":@1}]};                                   // ID 0 is no event: never in a type 7
    assert(!Wire(plan,@"e")&&!plan[@"map"][gone1]&&!plan[@"map"][older]);
    NSArray *stale=TIORemindersStaleDone(held,plan);
    NSArray *want=[@[@(strtoull(gone1.UTF8String,NULL,10)),@(strtoull(older.UTF8String,NULL,10)),@9223372036854775807ULL]
                   sortedArrayUsingSelector:@selector(compare:)];
    assert([stale isEqual:want]);
    NSArray *deletes=TIOTodoDeleteBodies(stale,7);
    assert(deletes.count==1&&[deletes[0][@"eventIDList"] isEqual:want]);
    assert([TIORemindersStaleDone(@{@"items":@[]},plan) isEqual:@[]]&&[TIORemindersStaleDone(@{},@{}) isEqual:@[]]);

    // State.
    assert(TIORemindersNeedsPush(nil,plan,NO));
    NSDictionary *s1=TIORemindersStateAfterPush(nil,plan,TIORemindersNextChunk(nil));
    assert([s1[@"chunk"] isEqual:@1]&&[s1[@"prev"] isEqual:@{}]&&!TIORemindersNeedsPush(s1,plan,NO)&&TIORemindersNeedsPush(s1,plan,YES));
    assert(TIORemindersNeedsPush(s1,tomorrow,NO));
    NSData *file=TIORemindersStateEncode(s1);assert(file&&[TIORemindersStateDecode(file) isEqual:s1]);
    assert(![[[NSString alloc]initWithData:file encoding:NSUTF8StringEncoding] containsString:@"due today"]);   // no titles on disk
    NSDictionary *s2=TIORemindersStateAfterPush(s1,tomorrow,TIORemindersNextChunk(s1));
    assert([s2[@"chunk"] isEqual:@2]&&[s2[@"prev"] isEqual:plan[@"map"]]);
    NSDictionary *s3=TIORemindersStateAfterPush(s2,tomorrow,TIORemindersNextChunk(s2));   // same map again: prev kept
    assert([s3[@"prev"] isEqual:plan[@"map"]]&&[TIORemindersStateMap(s3)[Wire(plan,@"d")] isEqual:(@{@"id":@"d",@"ext":@"ED"})]);
    NSMutableDictionary *wrap=[s1 mutableCopy];wrap[@"chunk"]=@0x7fffffff;assert(TIORemindersNextChunk(wrap)==1);
    for(NSString *bad in @[@"{}",@"[]",@"{\"v\":2,\"fp\":\"\",\"day\":\"\",\"chunk\":1,\"map\":{},\"prev\":{}}",
                           @"{\"v\":1,\"fp\":\"\",\"day\":\"\",\"chunk\":1,\"map\":{\"x1\":{\"id\":\"a\",\"ext\":\"\"}},\"prev\":{}}",
                           @"{\"v\":1,\"fp\":\"\",\"day\":\"\",\"chunk\":-1,\"map\":{},\"prev\":{}}",
                           @"{\"v\":1,\"fp\":\"\",\"day\":\"\",\"chunk\":1,\"map\":{\"1\":{\"id\":\"a\"}},\"prev\":{}}",
                           @"{\"v\":1,\"fp\":\"\",\"day\":\"\",\"chunk\":1,\"map\":{\"1\":{\"id\":\"a\",\"ext\":\"\",\"occurrence\":1}},\"prev\":{}}",
                           @"{\"v\":1,\"fp\":\"\",\"day\":\"\",\"chunk\":1,\"map\":{\"1\":{\"id\":\"a\",\"ext\":\"\",\"more\":\"\"}},\"prev\":{}}"])
        assert(!TIORemindersStateDecode([bad dataUsingEncoding:NSUTF8StringEncoding]));
    assert(TIORemindersStateDecode([@"{\"v\":1,\"fp\":\"\",\"day\":\"\",\"chunk\":0,\"map\":{},\"prev\":{}}" dataUsingEncoding:NSUTF8StringEncoding]));

    // The order setting: "due" picks due order; anything else, including nothing stored, is stable.
    assert(TIORemindersOrderFromSetting(nil)==TIORemindersOrderStable&&TIORemindersOrderFromSetting(@"due")==TIORemindersOrderDue);
    for(id other in @[@"stable",@"DUE",@"",@1,@YES,@{}])assert(TIORemindersOrderFromSetting(other)==TIORemindersOrderStable);
    assert(TIORemindersOrderFromSetting(TIORemindersOrderSettingValue(TIORemindersOrderDue))==TIORemindersOrderDue&&
           TIORemindersOrderFromSetting(TIORemindersOrderSettingValue(TIORemindersOrderStable))==TIORemindersOrderStable);
    assert([TIORemindersOrderSettingKey isEqual:@"TIORemindersOrder"]);

    // Stable order is TIORemindersPlan: the chunkId is ignored, and the fingerprint is still SHA-256 of the sorted rows.
    assert([TIORemindersPlanInOrder(list,now,Cal(),0,TIORemindersOrderStable,7) isEqual:plan]&&[plan[@"order"] isEqual:@"stable"]);
    NSData *rowsJSON=[NSJSONSerialization dataWithJSONObject:plan[@"rows"] options:NSJSONWritingSortedKeys|NSJSONWritingWithoutEscapingSlashes error:nil];
    unsigned char md[CC_SHA256_DIGEST_LENGTH];CC_SHA256(rowsJSON.bytes,(CC_LONG)rowsJSON.length,md);
    NSMutableString *hex=[NSMutableString string];for(int i=0;i<CC_SHA256_DIGEST_LENGTH;i++)[hex appendFormat:@"%02x",md[i]];
    assert([plan[@"fingerprint"] isEqual:hex]);

    // Due order: the same rows in the same order; row i has ID (chunkId << 11) | (i + 1), so ascending ID is our order.
    NSDictionary *due5=TIORemindersPlanInOrder(list,now,Cal(),0,TIORemindersOrderDue,5);
    assert([due5[@"order"] isEqual:@"due"]&&[[due5[@"rows"] valueForKey:@"title"] isEqual:titles]);
    for(NSString *k in @[@"open",@"done",@"dropped",@"untitled",@"invalid",@"collisions",@"day"])assert([due5[k] isEqual:plan[k]]);
    NSArray *ids5=[due5[@"rows"] valueForKey:@"eventID"];
    for(NSUInteger i=0;i<ids5.count;i++){
        assert([ids5[i] unsignedLongLongValue]==((5ULL<<11)|(i+1)));
        NSMutableDictionary *a=[due5[@"rows"][i] mutableCopy],*b=[plan[@"rows"][i] mutableCopy];
        [a removeObjectForKey:@"eventID"];[b removeObjectForKey:@"eventID"];assert([a isEqual:b]);   // only the ID differs
        assert([due5[@"map"][[ids5[i] stringValue]] isEqual:plan[@"map"][[plan[@"rows"][i][@"eventID"] stringValue]]]);
    }
    assert([[ids5 sortedArrayUsingSelector:@selector(compare:)] isEqual:ids5]&&[due5[@"map"] count]==ids5.count);
    assert(TIOTodoListBodies(due5[@"rows"],5,4096).count==1);
    // The fingerprint covers the rank only: another chunkId gives new IDs and the same fingerprint; it is not stable's.
    NSDictionary *due6=TIORemindersPlanInOrder(list,now,Cal(),0,TIORemindersOrderDue,6);
    assert([due6[@"fingerprint"] isEqual:due5[@"fingerprint"]]&&![due6[@"rows"] isEqual:due5[@"rows"]]);
    assert(![due5[@"fingerprint"] isEqual:plan[@"fingerprint"]]&&[due5[@"fingerprint"] length]==64);
    assert(![TIORemindersPlanInOrder(@[],now,Cal(),0,TIORemindersOrderDue,1)[@"fingerprint"] isEqual:TIORemindersPlan(@[],now,Cal(),0)[@"fingerprint"]]);   // even empty
    assert(![TIORemindersPlanInOrder(edited,now,Cal(),0,TIORemindersOrderDue,5)[@"fingerprint"] isEqual:due5[@"fingerprint"]]);
    assert(!TIORemindersPlanInOrder(list,now,Cal(),0,TIORemindersOrderDue,0)&&!TIORemindersPlanInOrder(list,now,Cal(),0,TIORemindersOrderDue,0x80000000u));
    assert(!TIORemindersPlanInOrder(list,now,Cal(),0,(TIORemindersOrder)2,5));
    // The largest push (999 open and 99 done rows) at the largest chunkId: unique, ascending, inside 53 bits.
    NSMutableArray *full=[big mutableCopy];
    for(int i=0;i<120;i++)[full addObject:R([NSString stringWithFormat:@"t%03d",i],@"",@"y",YES,@{@"completedAt":At(14,11)})];
    NSDictionary *dueMax=TIORemindersPlanInOrder(full,now,Cal(),0,TIORemindersOrderDue,0x7fffffffu);
    NSArray *idsMax=[dueMax[@"rows"] valueForKey:@"eventID"];
    assert(idsMax.count==999+99&&[NSSet setWithArray:idsMax].count==idsMax.count&&[[idsMax sortedArrayUsingSelector:@selector(compare:)] isEqual:idsMax]);
    assert([idsMax.lastObject unsignedLongLongValue]==((0x7fffffffULL<<11)|1098ULL)&&[idsMax.lastObject unsignedLongLongValue]<(1ULL<<53));

    // The flip, stable to due: the next check pushes; afterwards a tick on either push's ID finds its reminder; the
    // done row the glasses keep under its stable ID is named for the type 7; the same list again does not push.
    NSDictionary *f1=TIORemindersStateAfterPush(nil,plan,1);
    uint32_t c2=TIORemindersNextChunk(f1);
    NSDictionary *flip=TIORemindersPlanInOrder(list,now,Cal(),0,TIORemindersOrderDue,c2);
    assert(TIORemindersNeedsPush(f1,flip,NO));
    NSDictionary *f2=TIORemindersStateAfterPush(f1,flip,c2);
    NSDictionary *merged=TIORemindersStateMap(f2);
    NSDictionary *want_c=@{@"id":@"c",@"ext":@"",@"completed":@YES};
    assert([TIORemindersTickWrite(@{@"wireId":Wire(plan,@"c"),@"status":@1},merged,byID) isEqual:want_c]);   // a late stable tick
    assert([TIORemindersTickWrite(@{@"wireId":Wire(flip,@"c"),@"status":@1},merged,byID) isEqual:want_c]);   // a due tick
    NSDictionary *doneRows=@{@"items":@[@{@"wireId":Wire(plan,@"d"),@"status":@1},@{@"wireId":Wire(flip,@"d"),@"status":@1}]};
    assert([TIORemindersStaleDone(doneRows,flip) isEqual:(@[@([Wire(plan,@"d") longLongValue])])]);
    uint32_t c3=TIORemindersNextChunk(f2);
    assert(!TIORemindersNeedsPush(f2,TIORemindersPlanInOrder(list,now,Cal(),0,TIORemindersOrderDue,c3),NO));
    // A change in due order: new IDs that no earlier push used; two pushes later an old due ID is unknown, never another reminder.
    NSDictionary *moved=TIORemindersPlanInOrder(edited,now,Cal(),0,TIORemindersOrderDue,c3);
    assert(TIORemindersNeedsPush(f2,moved,NO));
    NSMutableSet *overlap=[NSMutableSet setWithArray:[moved[@"map"] allKeys]];[overlap intersectSet:[NSSet setWithArray:[flip[@"map"] allKeys]]];
    assert(!overlap.count);
    NSDictionary *f3=TIORemindersStateAfterPush(f2,moved,c3);
    assert([TIORemindersTickWrite(@{@"wireId":Wire(flip,@"c"),@"status":@1},TIORemindersStateMap(f3),byID) isEqual:want_c]);
    uint32_t c4=TIORemindersNextChunk(f3);
    NSDictionary *f4=TIORemindersStateAfterPush(f3,TIORemindersPlanInOrder(list,now,Cal(),0,TIORemindersOrderDue,c4),c4);
    assert(!TIORemindersTickWrite(@{@"wireId":Wire(flip,@"c"),@"status":@1},TIORemindersStateMap(f4),byID));
    // And back to stable: the fingerprint differs again, so that check pushes too.
    assert(TIORemindersNeedsPush(f4,plan,NO));
    puts("PASS: reminders model; stable 53-bit IDs, title clamps on whole characters, order and caps, done-today rows, tick and offline write-back, stale done rows, sync state, the order setting (stable and due IDs) and its flip. Synthetic data only.");
}return 0;}
