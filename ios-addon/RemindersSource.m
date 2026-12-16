#import "RemindersSource.h"
#import "RemindersModel.h"
#import <EventKit/EventKit.h>

NSNotificationName const TIORemindersDidChangeNotification=@"TIORemindersDidChange";
static EKEventStore *Store(void){static EKEventStore *s;static dispatch_once_t once;dispatch_once(&once,^{s=[EKEventStore new];});return s;}

TIORemindersAccess TIORemindersAuthorization(void){
    EKAuthorizationStatus s=[EKEventStore authorizationStatusForEntityType:EKEntityTypeReminder];
    if(s==EKAuthorizationStatusNotDetermined)return TIORemindersAccessNotDetermined;
    if(s==EKAuthorizationStatusDenied)return TIORemindersAccessDenied;
    if(s==EKAuthorizationStatusRestricted)return TIORemindersAccessRestricted;
    if(@available(iOS 17.0,*)){
        if(s==EKAuthorizationStatusWriteOnly)return TIORemindersAccessWriteOnly;
        if(s==EKAuthorizationStatusFullAccess)return TIORemindersAccessFull;
        return TIORemindersAccessDenied;
    }
    return TIORemindersAccessFull;   // iOS 16: the one remaining state, authorized
}
void TIORemindersRequestAccess(void (^done)(TIORemindersAccess access)){
    void (^finish)(BOOL,NSError *)=^(__unused BOOL granted,__unused NSError *error){
        dispatch_async(dispatch_get_main_queue(),^{
            // A store made before the grant does not see the data until it is reset (EventKit's documented note).
            [Store() reset];
            if(done)done(TIORemindersAuthorization());
        });
    };
    if(@available(iOS 17.0,*))[Store() requestFullAccessToRemindersWithCompletion:finish];
    else [Store() requestAccessToEntityType:EKEntityTypeReminder completion:finish];
}
static BOOL Full(void){return TIORemindersAuthorization()==TIORemindersAccessFull;}
NSArray<NSDictionary *> *TIORemindersLists(void){
    if(!Full())return @[];
    NSMutableArray *out=[NSMutableArray array];
    for(EKCalendar *c in [Store() calendarsForEntityType:EKEntityTypeReminder])
        [out addObject:@{@"id":c.calendarIdentifier?:@"",@"title":c.title?:@""}];
    return out;
}
static NSDate *DueDate(NSDateComponents *k){
    if(!k)return nil;
    NSCalendar *cal=k.calendar?:NSCalendar.currentCalendar;
    NSDateComponents *c=[k copy];
    if(c.hour==NSDateComponentUndefined){c.hour=0;c.minute=0;}   // a date without a time sorts at the start of its day
    return [cal dateFromComponents:c];
}
static NSDictionary *Plain(EKReminder *r,NSArray<NSString *> *chosen){
    NSMutableDictionary *d=[NSMutableDictionary dictionary];
    d[@"id"]=r.calendarItemIdentifier?:@"";
    d[@"ext"]=r.calendarItemExternalIdentifier?:@"";
    d[@"title"]=r.title?:@"";
    d[@"completed"]=@(r.completed);
    d[@"priority"]=@(MIN(r.priority,(NSUInteger)9));
    if(r.completionDate)d[@"completedAt"]=r.completionDate;
    NSDate *due=DueDate(r.dueDateComponents);if(due)d[@"due"]=due;
    if(r.hasRecurrenceRules)d[@"occurrence"]=TIORemindersOccurrence(r.dueDateComponents);
    if(r.creationDate)d[@"created"]=r.creationDate;
    if(r.lastModifiedDate)d[@"modified"]=r.lastModifiedDate;
    if(chosen&&![chosen containsObject:r.calendar.calendarIdentifier?:@""])d[@"unchosen"]=@YES;
    return d;
}
void TIORemindersFetch(NSArray<NSString *> *listIDs,BOOL everyList,void (^done)(NSArray<NSDictionary *> *reminders)){
    if(!done)return;
    if(!Full()){dispatch_async(dispatch_get_main_queue(),^{done(nil);});return;}
    EKEventStore *store=Store();
    NSArray<EKCalendar *> *lists=nil;NSArray<NSString *> *chosen=nil;
    if(listIDs){
        NSMutableArray *picked=[NSMutableArray array];
        for(NSString *ident in listIDs){EKCalendar *c=[store calendarWithIdentifier:ident];if(c)[picked addObject:c];}
        if(everyList){
            // A chosen list that iOS no longer knows may be there under a new identifier: then no list is called unchosen.
            if(picked.count==listIDs.count)chosen=listIDs;
        }else{
            // None chosen is an empty list. Chosen ones that iOS no longer knows (a full sync gives new identifiers) are not.
            if(!picked.count){dispatch_async(dispatch_get_main_queue(),^{done(listIDs.count?nil:@[]);});return;}
            lists=picked;
        }
    }
    NSDate *today=[NSCalendar.currentCalendar startOfDayForDate:NSDate.date];
    NSPredicate *open=[store predicateForIncompleteRemindersWithDueDateStarting:nil ending:nil calendars:lists];
    NSPredicate *closed=[store predicateForCompletedRemindersWithCompletionDateStarting:today ending:NSDate.distantFuture calendars:lists];
    // Two fetches; EventKit answers each on its own queue. The rows are copied to plain values there.
    [store fetchRemindersMatchingPredicate:open completion:^(NSArray<EKReminder *> *a){
        if(!a){dispatch_async(dispatch_get_main_queue(),^{done(nil);});return;}
        NSMutableArray *rows=[NSMutableArray array];for(EKReminder *r in a)[rows addObject:Plain(r,chosen)];
        [store fetchRemindersMatchingPredicate:closed completion:^(NSArray<EKReminder *> *b){
            for(EKReminder *r in b)[rows addObject:Plain(r,chosen)];
            dispatch_async(dispatch_get_main_queue(),^{done(b?rows:nil);});
        }];
    }];
}
BOOL TIORemindersSetCompleted(NSString *identifier,NSString *ext,BOOL completed){
    if(!Full())return NO;
    EKEventStore *store=Store();
    EKCalendarItem *item=identifier.length?[store calendarItemWithIdentifier:identifier]:nil;
    if(![item isKindOfClass:EKReminder.class]&&ext.length){
        NSArray *hits=[store calendarItemsWithExternalIdentifier:ext];
        item=hits.count==1?hits.firstObject:nil;
    }
    if(![item isKindOfClass:EKReminder.class])return NO;
    EKReminder *r=(EKReminder *)item;
    if(r.completed==completed)return YES;
    r.completed=completed;   // EventKit sets or clears completionDate with it
    return [store saveReminder:r commit:YES error:nil];
}
void TIORemindersObserveChanges(void){
    static dispatch_once_t once;
    dispatch_once(&once,^{
        [NSNotificationCenter.defaultCenter addObserverForName:EKEventStoreChangedNotification object:Store() queue:NSOperationQueue.mainQueue
                                                    usingBlock:^(__unused NSNotification *n){
            [NSNotificationCenter.defaultCenter postNotificationName:TIORemindersDidChangeNotification object:nil];
        }];
    });
}
