#import "RemindersRuntime.h"
#import "RemindersModel.h"
#import "RemindersPage.h"
#import "RemindersSource.h"

static NSString *const ListsKey=@"TIORemindersLists";   // the chosen lists' identifiers; nothing stored: every list
static NSUserDefaults *Prefs(void){return NSUserDefaults.standardUserDefaults;}

static NSDictionary *Plan(NSArray *reminders){
    return TIORemindersPlan(reminders,NSDate.date,NSCalendar.currentCalendar,TIORemindersSendCap);
}
static NSDictionary *Facts(void){
    NSMutableDictionary *facts=[@{@"access":@(TIORemindersAuthorization())} mutableCopy];
    NSArray *chosen=TIORemindersChosenLists([Prefs() objectForKey:ListsKey]);
    NSMutableArray *lists=[NSMutableArray array];
    for(NSDictionary *l in TIORemindersLists())[lists addObject:@{@"id":l[@"id"],@"title":l[@"title"],@"on":@(!chosen||[chosen containsObject:l[@"id"]])}];
    facts[@"lists"]=lists;facts[@"gone"]=@(TIORemindersListsGone(chosen,lists));
    return facts;
}
void TIORemindersPageFacts(void (^done)(NSDictionary *facts)){
    NSDictionary *first=Facts();done(first);
    if([first[@"access"] integerValue]!=TIORemindersAccessFull)return;
    TIORemindersFetch(TIORemindersChosenLists([Prefs() objectForKey:ListsKey]),^(NSArray *reminders){
        NSMutableDictionary *facts=[Facts() mutableCopy];
        if(reminders)facts[@"counts"]=TIORemindersCounts(Plan(reminders));else facts[@"failed"]=@YES;
        done(facts);
    });
}
void TIORemindersSetList(NSString *list,BOOL on){
    [Prefs() setObject:TIORemindersListsAfter([Prefs() objectForKey:ListsKey],TIORemindersLists(),list,on) forKey:ListsKey];
}
