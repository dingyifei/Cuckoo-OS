#import "RemindersPage.h"
#import "RemindersModel.h"
#import "RemindersSync.h"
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
    NSString *size=TIOText([c[@"messages"] integerValue]==1?/*i18n:id*/@"reminders.count.size.one":/*i18n:id*/@"reminders.count.size.many");
    NSString *bytes=[NSByteCountFormatter stringFromByteCount:[c[@"bytes"] longLongValue] countStyle:NSByteCountFormatterCountStyleFile];
    [rows addObject:Row(@"size",@"value",TIOText(@"reminders.count.size"),@{@"value":[NSString stringWithFormat:size,bytes,Count(c[@"messages"])]})];
    return Section(@"count",title,@"",rows);
}
static NSString *Clock(NSDate *d){
    NSDateFormatter *f=[NSDateFormatter new];f.timeStyle=NSDateFormatterShortStyle;f.dateStyle=NSDateFormatterShortStyle;f.doesRelativeDateFormatting=YES;
    f.locale=[NSLocale localeWithLocaleIdentifier:[TIOUILanguage() isEqual:TIOLangChinese]?@"zh_CN":@"en_US"];
    return [f stringFromDate:d];
}
// The takeover's switch and, while it does something, what the glasses have.
static NSDictionary *Show(NSDictionary *facts,BOOL full){
    NSInteger mode=[facts[@"mode"] integerValue];BOOL busy=[facts[@"busy"] boolValue],silent=[facts[@"silent"] boolValue],link=silent||[facts[@"link"] boolValue];
    NSMutableArray *rows=[@[Row(@"show",@"switch",TIOText(@"reminders.show"),@{@"on":@(mode==TIORemindersModeOn)})] mutableCopy];
    NSString *waits=link?TIOText(@"reminders.state.notYet"):TIOText(@"kit.unavailable.notConnectedShort");
    if(mode==TIORemindersModeOn){
        NSString *value=!full?TIOText(@"reminders.state.noAccess"):busy?TIOText(@"reminders.state.sending"):facts[@"lastSent"]?Clock(facts[@"lastSent"]):waits;
        [rows addObject:Row(@"state",@"value",TIOText(@"reminders.state.sent"),@{@"value":value})];
    }else if(mode==TIORemindersModeClearing){
        [rows addObject:Row(@"state",@"value",TIOText(@"reminders.state.clearing"),@{@"value":busy?TIOText(@"reminders.state.sending"):waits,@"detail":TIOText(@"reminders.state.clearing.detail")})];
        if(silent)[rows addObject:Row(@"giveBack",@"action",TIOText(@"reminders.giveBack"),@{@"detail":TIOText(@"reminders.giveBack.detail")})];
    }
    return Section(@"show",@"",TIOText(@"reminders.show.footer"),rows);
}
NSArray<NSDictionary *> *TIORemindersPageSections(NSDictionary *facts){
    NSInteger access=[facts[@"access"] integerValue],mode=[facts[@"mode"] integerValue];BOOL full=access==TIORemindersAccessFull;
    NSMutableArray *out=[NSMutableArray array];
    if(!full)[out addObject:Access(access)];
    // Access taken away while the reminders are on the glasses: the switch stays, so they can still be removed.
    if(facts[@"mode"]&&(full||mode!=TIORemindersModeOff))[out addObject:Show(facts,full)];
    if(!full)return out;
    if(mode==TIORemindersModeOn)[out addObject:Section(@"order",@"",TIOText(@"reminders.order.footer"),@[Row(@"due",@"switch",TIOText(@"reminders.order.due"),@{@"on":facts[@"due"]?:@NO})])];
    BOOL gone=[facts[@"gone"] boolValue];[out addObject:Lists(facts[@"lists"],gone)];
    if(!gone&&mode==TIORemindersModeOn)[out addObject:Counts(facts)];   // nothing is read before the switch is on, and nothing to count until lists are chosen again
    return out;
}
NSString *TIORemindersPageInfo(void){
    NSMutableArray *parts=[NSMutableArray array];
    for(NSString *k in @[/*i18n:id*/@"reminders.info.what",/*i18n:id*/@"reminders.info.order",/*i18n:id*/@"reminders.info.access"])[parts addObject:TIOText(k)];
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
