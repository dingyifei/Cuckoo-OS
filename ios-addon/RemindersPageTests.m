#import "RemindersPage.h"
#import "RemindersModel.h"
#import "RemindersSync.h"
#import "TIOLanguage.h"
#include <assert.h>
// What the Reminders page shows for each state. Synthetic lists and numbers.
static NSDictionary *SectionNamed(NSDictionary *facts,NSString *ident){for(NSDictionary *s in TIORemindersPageSections(facts))if([s[@"id"] isEqual:ident])return s;return nil;}
static NSArray *Ids(NSDictionary *section){return [section[@"rows"] valueForKey:@"id"];}
static NSDictionary *RowNamed(NSDictionary *facts,NSString *ident){for(NSDictionary *s in TIORemindersPageSections(facts))for(NSDictionary *r in s[@"rows"])if([r[@"id"] isEqual:ident])return r;return nil;}
static NSDictionary *With(NSDictionary *a,NSDictionary *b){NSMutableDictionary *d=[a mutableCopy];[d addEntriesFromDictionary:b];return d;}

int main(void){@autoreleasepool{
    NSArray *lists=@[@{@"id":@"L1",@"title":@"One",@"on":@YES},@{@"id":@"L2",@"title":@"Two",@"on":@NO}];
    NSDictionary *full=@{@"access":@(TIORemindersAccessFull),@"lists":lists,@"mode":@(TIORemindersModeOn)};
    NSDictionary *counts=@{@"open":@5,@"done":@2,@"dropped":@0,@"untitled":@0,@"bytes":@900,@"messages":@1};
    for(NSString *lang in @[@"en",@"zh"]){
        TIOSetUILanguageOverride(lang);
        // Without access there is nothing but the way to get it: iOS asks once, then only iPhone Settings can change it.
        NSDictionary *ask=@{@"access":@(TIORemindersAccessNotDetermined),@"lists":lists,@"counts":counts};
        assert(TIORemindersPageSections(ask).count==1&&[Ids(SectionNamed(ask,@"access")) isEqual:@[@"allow"]]&&[SectionNamed(ask,@"access")[@"footer"] length]);
        for(NSNumber *off in @[@(TIORemindersAccessDenied),@(TIORemindersAccessWriteOnly)]){
            NSDictionary *f=@{@"access":off};
            assert(TIORemindersPageSections(f).count==1&&[Ids(SectionNamed(f,@"access")) isEqual:(@[@"access",@"settings"])]);
        }
        assert([Ids(SectionNamed(@{@"access":@(TIORemindersAccessRestricted)},@"access")) isEqual:@[@"access"]]);
        // The lists, each with its switch and its own name; none at all says so.
        assert([Ids(SectionNamed(full,@"lists")) isEqual:(@[@"list-0",@"list-1"])]);
        NSDictionary *two=RowNamed(full,@"list-1");
        assert([two[@"kind"] isEqual:@"switch"]&&[two[@"title"] isEqual:@"Two"]&&[two[@"list"] isEqual:@"L2"]&&[two[@"on"] isEqual:@NO]);
        assert([Ids(SectionNamed(With(full,@{@"lists":@[]}),@"lists")) isEqual:@[@"list-none"]]);
        // Chosen lists that iOS no longer knows: said above the switches, and no numbers.
        NSDictionary *gone=With(full,@{@"gone":@YES,@"failed":@YES});
        assert([Ids(SectionNamed(gone,@"lists")) isEqual:(@[@"list-gone",@"list-0",@"list-1"])]&&[RowNamed(gone,@"list-gone")[@"detail"] length]&&!SectionNamed(gone,@"count"));
        // The numbers: being read, not readable, read. What stays behind shows only when something does.
        assert([Ids(SectionNamed(full,@"count")) isEqual:@[@"reading"]]);
        assert([Ids(SectionNamed(With(full,@{@"failed":@YES}),@"count")) isEqual:@[@"again"]]);
        NSDictionary *read=With(full,@{@"counts":counts});
        assert([Ids(SectionNamed(read,@"count")) isEqual:(@[@"open",@"done",@"size"])]&&[RowNamed(read,@"open")[@"value"] isEqual:@"5"]);
        NSDictionary *left=With(full,@{@"counts":With(counts,@{@"dropped":@7,@"untitled":@1,@"messages":@3})});
        assert([Ids(SectionNamed(left,@"count")) isEqual:(@[@"open",@"done",@"dropped",@"untitled",@"size"])]);
        assert([RowNamed(left,@"dropped")[@"detail"] containsString:@"100"]&&[RowNamed(left,@"size")[@"value"] containsString:@"3"]);
        // The takeover: no switch where nothing can be taken over; off by default; then what the glasses have. Numbers only while it is on.
        NSMutableDictionary *none=[read mutableCopy];[none removeObjectForKey:@"mode"];assert([[TIORemindersPageSections(none) valueForKey:@"id"] isEqual:@[@"lists"]]);
        NSDictionary *off=With(read,@{@"mode":@(TIORemindersModeOff),@"link":@YES});
        assert([[TIORemindersPageSections(off) valueForKey:@"id"] isEqual:(@[@"show",@"lists"])]&&[Ids(SectionNamed(off,@"show")) isEqual:@[@"show"]]&&[RowNamed(off,@"show")[@"on"] isEqual:@NO]);
        NSDictionary *on=With(read,@{@"mode":@(TIORemindersModeOn),@"link":@YES,@"due":@YES,@"lastSent":[NSDate dateWithTimeIntervalSince1970:1796580000]});
        assert([[TIORemindersPageSections(on) valueForKey:@"id"] isEqual:(@[@"show",@"order",@"lists",@"count"])]&&[RowNamed(on,@"show")[@"on"] isEqual:@YES]&&[RowNamed(on,@"due")[@"on"] isEqual:@YES]);
        NSDictionary *busy=With(on,@{@"busy":@YES});NSMutableDictionary *away=[on mutableCopy];[away removeObjectForKey:@"lastSent"];away[@"link"]=@NO;
        NSDictionary *clearing=With(read,@{@"mode":@(TIORemindersModeClearing),@"link":@NO});
        NSDictionary *lost=@{@"access":@(TIORemindersAccessDenied),@"mode":@(TIORemindersModeOn),@"link":@YES};
        NSSet *values=[NSSet setWithArray:@[RowNamed(on,@"state")[@"value"],RowNamed(busy,@"state")[@"value"],RowNamed(away,@"state")[@"value"],RowNamed(lost,@"state")[@"value"]]];
        assert(values.count==4);   // sent at, sending, not connected, no access
        assert([RowNamed(clearing,@"show")[@"on"] isEqual:@NO]&&[RowNamed(clearing,@"state")[@"detail"] length]&&!SectionNamed(clearing,@"order")&&!SectionNamed(clearing,@"count"));
        // Back on RayNeo's own firmware: one more row, only while switched off, also without access; the glasses are there then.
        NSDictionary *silent=With(clearing,@{@"silent":@YES}),*refused=@{@"access":@(TIORemindersAccessDenied),@"mode":@(TIORemindersModeClearing),@"silent":@YES};
        assert([Ids(SectionNamed(clearing,@"show")) isEqual:(@[@"show",@"state"])]&&!RowNamed(With(on,@{@"silent":@YES}),@"giveBack")&&!RowNamed(With(off,@{@"silent":@YES}),@"giveBack"));
        for(NSDictionary *f in @[silent,refused])assert([Ids(SectionNamed(f,@"show")) isEqual:(@[@"show",@"state",@"giveBack"])]&&[RowNamed(f,@"giveBack")[@"kind"] isEqual:@"action"]&&[RowNamed(f,@"giveBack")[@"detail"] length]);
        assert(![RowNamed(silent,@"state")[@"value"] isEqual:RowNamed(clearing,@"state")[@"value"]]);
        assert([[TIORemindersPageSections(lost) valueForKey:@"id"] isEqual:(@[@"access",@"show"])]);
        assert([[TIORemindersPageSections(With(lost,@{@"mode":@(TIORemindersModeOff)})) valueForKey:@"id"] isEqual:@[@"access"]]);
        // Every text on every state is a real text, not a key.
        for(NSDictionary *f in @[off,on,busy,away,clearing,silent,lost,ask,@{@"access":@(TIORemindersAccessDenied)},@{@"access":@(TIORemindersAccessRestricted)},full,With(full,@{@"failed":@YES}),gone,left,With(full,@{@"lists":@[]})])
            for(NSDictionary *s in TIORemindersPageSections(f)){
                assert(([s[@"title"] length]||[@[@"show",@"order"] containsObject:s[@"id"]])&&![s[@"title"] hasPrefix:@"reminders."]&&![s[@"footer"] hasPrefix:@"reminders."]);
                for(NSDictionary *r in s[@"rows"])for(NSString *k in @[@"title",@"value",@"detail"])assert(![r[k] hasPrefix:@"reminders."]&&(![k isEqual:@"title"]||[r[k] length]));
            }
        assert(![TIORemindersPageInfo() containsString:@"reminders."]);
    }
    TIOSetUILanguageOverride(@"auto");

    // The numbers come from the plan and the messages that would carry it.
    NSMutableArray *rems=[NSMutableArray array];
    for(int i=0;i<130;i++)[rems addObject:@{@"id":[NSString stringWithFormat:@"r%03d",i],@"title":@"synthetic",@"completed":@NO}];
    NSDictionary *c=TIORemindersCounts(TIORemindersPlan(rems,NSDate.date,NSCalendar.currentCalendar,TIORemindersSendCap));
    assert([c[@"open"] isEqual:@100]&&[c[@"dropped"] isEqual:@30]&&[c[@"messages"] integerValue]>=1&&[c[@"bytes"] integerValue]>100*100);
    assert([TIORemindersCounts(TIORemindersPlan(@[],NSDate.date,NSCalendar.currentCalendar,0))[@"messages"] isEqual:@1]);   // an empty list is one message too

    // Which lists: all until one is switched; from then on only the chosen ones, so a new list stays off.
    assert(!TIORemindersChosenLists(nil)&&!TIORemindersChosenLists(@"L1")&&[TIORemindersChosenLists(@[@"L1",@"",@3]) isEqual:@[@"L1"]]);
    assert([TIORemindersListsAfter(nil,lists,@"L2",NO) isEqual:@[@"L1"]]);
    assert([TIORemindersListsAfter(@[@"L1"],lists,@"L2",YES) isEqual:(@[@"L1",@"L2"])]);
    assert([TIORemindersListsAfter(@[@"L1"],lists,@"L1",NO) isEqual:@[]]&&[TIORemindersChosenLists(@[]) isEqual:@[]]);   // none chosen is not "every list"
    assert([TIORemindersListsAfter(@[@"L1",@"gone"],lists,@"L2",YES) isEqual:(@[@"L1",@"L2"])]);
    // Gone: some were chosen and none is left. One that is left, none chosen and every list are not that.
    assert(TIORemindersListsGone(@[@"old"],lists)&&TIORemindersListsGone(@[@"old"],@[]));
    assert(!TIORemindersListsGone(@[@"old",@"L2"],lists)&&!TIORemindersListsGone(@[],lists)&&!TIORemindersListsGone(nil,lists));
    puts("PASS: reminders page; access states, lists and their switches, counts and what stays behind, every text in both languages. Synthetic data only.");
}return 0;}
