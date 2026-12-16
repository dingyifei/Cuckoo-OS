#import "RemindersPage.h"
#import "RemindersModel.h"
#import "TIOLanguage.h"
#import "TodoCodec.h"

const NSUInteger TIORemindersSendCap=100;
const NSUInteger TIORemindersMessageBudget=8192;

static NSString *Count(id n){return [NSNumberFormatter localizedStringFromNumber:[n isKindOfClass:NSNumber.class]?n:@0 numberStyle:NSNumberFormatterDecimalStyle];}
static NSDictionary *Row(NSString *ident,NSString *kind,NSString *title,NSDictionary *more){
    NSMutableDictionary *r=[@{@"id":ident,@"kind":kind,@"title":title} mutableCopy];[r addEntriesFromDictionary:more?:@{}];return r;
}
static NSDictionary *Section(NSString *ident,NSString *title,NSString *footer,NSArray *rows){return @{@"id":ident,@"title":title,@"footer":footer,@"rows":rows};}

NSDictionary *TIORemindersCounts(NSDictionary *plan){
    NSUInteger bytes=0;NSArray *bodies=TIOTodoListBodies(plan[@"rows"]?:@[],1,TIORemindersMessageBudget)?:@[];
    for(NSDictionary *b in bodies)bytes+=TIOTodoFrame(6,b).length;
    NSMutableDictionary *d=[@{@"bytes":@(bytes),@"messages":@(bodies.count)} mutableCopy];
    for(NSString *k in @[@"open",@"done",@"dropped",@"untitled"])d[k]=plan[k]?:@0;
    return d;
}
static NSDictionary *Access(NSInteger access){
    if(access==TIORemindersAccessNotDetermined)
        return Section(@"access",TIOText(@"reminders.group.access"),TIOText(@"reminders.access.footer"),@[Row(@"allow",@"action",TIOText(@"reminders.access.allow"),nil)]);
    if(access==TIORemindersAccessRestricted)   // a limit set on the iPhone: its Settings page cannot change it
        return Section(@"access",TIOText(@"reminders.group.access"),@"",@[Row(@"access",@"value",TIOText(@"reminders.access.row"),@{@"value":TIOText(@"reminders.access.blocked")})]);
    return Section(@"access",TIOText(@"reminders.group.access"),@"",@[
        Row(@"access",@"value",TIOText(@"reminders.access.row"),@{@"value":TIOText(@"reminders.access.off")}),
        Row(@"settings",@"action",TIOText(@"reminders.access.settings"),nil)]);
}
static NSDictionary *Lists(NSArray *lists,BOOL gone){
    NSMutableArray *rows=[NSMutableArray array];
    for(NSDictionary *l in lists)[rows addObject:Row([@"list-" stringByAppendingFormat:@"%lu",(unsigned long)rows.count],@"switch",l[@"title"],@{@"on":l[@"on"]?:@NO,@"list":l[@"id"]})];
    if(gone)[rows insertObject:Row(@"list-gone",@"value",TIOText(@"reminders.lists.gone"),@{@"detail":TIOText(@"reminders.lists.gone.detail")}) atIndex:0];
    if(!rows.count)[rows addObject:Row(@"list-none",@"value",TIOText(@"reminders.lists.none"),nil)];
    return Section(@"lists",TIOText(@"reminders.group.lists"),@"",rows);
}
static NSDictionary *Counts(NSDictionary *facts){
    NSString *title=TIOText(@"reminders.group.count");NSDictionary *c=facts[@"counts"];
    if([facts[@"failed"] boolValue])return Section(@"count",title,@"",@[Row(@"again",@"action",TIOText(@"kit.unavailable.tryAgain"),@{@"detail":TIOText(@"reminders.count.failed")})]);
    if(!c)return Section(@"count",title,@"",@[Row(@"reading",@"value",TIOText(@"reminders.count.reading"),nil)]);
    NSMutableArray *rows=[@[Row(@"open",@"value",TIOText(@"reminders.count.open"),@{@"value":Count(c[@"open"])}),
                            Row(@"done",@"value",TIOText(@"reminders.count.done"),@{@"value":Count(c[@"done"])})] mutableCopy];
    // Why some stay behind, each with its number; no row when everything goes.
    if([c[@"dropped"] integerValue]){NSString *why=TIOText(@"reminders.count.dropped.detail");
        [rows addObject:Row(@"dropped",@"value",TIOText(@"reminders.count.dropped"),@{@"value":Count(c[@"dropped"]),@"detail":[NSString stringWithFormat:why,Count(@(TIORemindersSendCap))]})];}
    if([c[@"untitled"] integerValue])[rows addObject:Row(@"untitled",@"value",TIOText(@"reminders.count.untitled"),@{@"value":Count(c[@"untitled"])})];
    NSString *size=TIOText([c[@"messages"] integerValue]==1?@"reminders.count.size.one":@"reminders.count.size.many");
    NSString *bytes=[NSByteCountFormatter stringFromByteCount:[c[@"bytes"] longLongValue] countStyle:NSByteCountFormatterCountStyleFile];
    [rows addObject:Row(@"size",@"value",TIOText(@"reminders.count.size"),@{@"value":[NSString stringWithFormat:size,bytes,Count(c[@"messages"])]})];
    return Section(@"count",title,@"",rows);
}
NSArray<NSDictionary *> *TIORemindersPageSections(NSDictionary *facts){
    NSInteger access=[facts[@"access"] integerValue];
    if(access!=TIORemindersAccessFull)return @[Access(access)];
    BOOL gone=[facts[@"gone"] boolValue];NSDictionary *lists=Lists(facts[@"lists"],gone);
    return gone?@[lists]:@[lists,Counts(facts)];   // nothing to count until lists are chosen again
}
NSString *TIORemindersPageInfo(void){
    NSMutableArray *parts=[NSMutableArray array];
    for(NSString *k in @[@"reminders.info.what",@"reminders.info.access"])[parts addObject:TIOText(k)];
    return [parts componentsJoinedByString:@"\n\n"];
}
static BOOL ListID(id v){return [v isKindOfClass:NSString.class]&&[v length]>0&&[v length]<=1024;}
NSArray<NSString *> *TIORemindersChosenLists(id stored){
    if(![stored isKindOfClass:NSArray.class])return nil;
    return [stored filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(id v,__unused NSDictionary *b){return ListID(v);}]];
}
BOOL TIORemindersListsGone(id stored,NSArray<NSDictionary *> *lists){
    NSArray *chosen=TIORemindersChosenLists(stored);
    return chosen.count>0&&![chosen firstObjectCommonWithArray:[lists valueForKey:@"id"]];
}
NSArray<NSString *> *TIORemindersListsAfter(id stored,NSArray<NSDictionary *> *lists,NSString *list,BOOL on){
    NSArray *all=[lists valueForKey:@"id"];
    NSMutableOrderedSet *set=[NSMutableOrderedSet orderedSetWithArray:TIORemindersChosenLists(stored)?:all];
    [set intersectSet:[NSSet setWithArray:all]];   // identifiers of lists that are gone do not pile up
    if(!ListID(list))return set.array;
    if(on)[set addObject:list];else [set removeObject:list];
    return set.array;
}
