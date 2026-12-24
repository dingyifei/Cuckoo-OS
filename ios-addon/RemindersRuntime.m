#import "RemindersRuntime.h"
#import <UIKit/UIKit.h>
#import "ExperimentalOTAFlash.h"
#import "ProtocolContext.h"
#import "RemindersModel.h"
#import "RemindersPage.h"
#import "RemindersSource.h"
#import "RemindersSync.h"
#import "TDPhoneBridge.h"
#import "TIOLanguage.h"
#import "TodoProtocol.h"
#if TIO_WIRE_LOG
#import "WireLog.h"
#endif

NSNotificationName const TIORemindersStatusDidChangeNotification=@"TIORemindersStatusDidChange";
static NSString *const ListsKey=@"TIORemindersLists";   // the chosen lists' identifiers; nothing stored: every list
static NSString *const ModeKey=@"TIORemindersMode";     // TIORemindersMode; nothing stored: off
static TIORemindersSync *Sync;                          // set once, before the hook can ask
static BOOL Sending;                                    // main queue
static NSUInteger Held;                                 // main queue
static UIBackgroundTaskIdentifier Task;

static NSUserDefaults *Prefs(void){return NSUserDefaults.standardUserDefaults;}
static NSArray *Chosen(void){return TIORemindersChosenLists([Prefs() objectForKey:ListsKey]);}
static TIORemindersOrder Order(void){return TIORemindersOrderFromSetting([Prefs() objectForKey:TIORemindersOrderSettingKey]);}
static NSURL *StateFile(void){
    NSString *dir=[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil];
    return [NSURL fileURLWithPath:[dir stringByAppendingPathComponent:@"reminders-state.json"]];
}
void TIORemindersWriteStateFile(NSData *data){
    // Readable after the first unlock: the glasses connect while the phone is in a pocket. Kept out of backups: the atomic write
    // replaces the file and drops the flag, so it is set again after every write. The folder keeps its own backup setting.
    if(data){if([data writeToURL:StateFile() options:NSDataWritingAtomic|NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil])[StateFile() setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];}
    else [NSFileManager.defaultManager removeItemAtURL:StateFile() error:nil];
}
static void Save(TIORemindersMode mode,NSDictionary *state){
    TIORemindersWriteStateFile(state?TIORemindersStateEncode(state):nil);
    [Prefs() setInteger:mode forKey:ModeKey];
}
static BOOL Ready(void){
    return TIOProtocolDevice().length&&TIOProtocolLinkState()!=TIOProtocolLinkDown&&[TIOOTAFlashStatus()[@"stage"] unsignedIntegerValue]==0;
}
// Switched off, but on glasses with RayNeo's own firmware nothing of ours goes out any more, so the clearing would wait for ever.
static BOOL Silent(void){return Sync.mode==TIORemindersModeClearing&&TDGlassesSilent();}
static BOOL SendOne(NSData *payload){
    if(!payload)return NO;
    Sending=YES;BOOL ok=TIOProtocolSendBusiness(TIOFeature_reminders,22,payload);Sending=NO;   // runs through the hook before it returns
    return ok;
}
static void EndTask(void){
    if(Task==UIBackgroundTaskInvalid)return;
    UIBackgroundTaskIdentifier t=Task;Task=UIBackgroundTaskInvalid;[UIApplication.sharedApplication endBackgroundTask:t];
}
static void Changed(void){
    // A push takes seconds; leaving the app in the middle must not cut it.
    if(!Sync.busy)EndTask();
    else if(Task==UIBackgroundTaskInvalid)Task=[UIApplication.sharedApplication beginBackgroundTaskWithName:@"Reminders to glasses" expirationHandler:^{EndTask();}];
#if TIO_WIRE_LOG
    TIOWireLogNativeNote(@"reminders",@{@"mode":@(Sync.mode),@"busy":@(Sync.busy),@"unread":@(Sync.unread),@"held":@(Held)});
#endif
    [NSNotificationCenter.defaultCenter postNotificationName:TIORemindersStatusDidChangeNotification object:nil];
}
// EventKit posts several changes for one edit.
static void CheckSoon(void){
    static NSUInteger newest;NSUInteger mine=++newest;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{if(mine==newest)[Sync check];});
}
static void Observe(NSNotificationName name,dispatch_block_t block){
    [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *n){block();}];
}
// EventKit is asked for its changes only once this is on: opening its store is what iOS counts as use of Reminders.
static void ObserveReminders(void){
    static dispatch_once_t once;
    dispatch_once(&once,^{TIORemindersObserveChanges();Observe(TIORemindersDidChangeNotification,^{CheckSoon();});});
}
void TIORemindersStart(void){
    NSCAssert(NSThread.isMainThread,@"main only");
    static dispatch_once_t once;
    dispatch_once(&once,^{
        Task=UIBackgroundTaskInvalid;
        TIORemindersSync *s=[[TIORemindersSync alloc]initWithMode:[Prefs() integerForKey:ModeKey]];
        s.ready=^{return Ready();};
        s.send=^(NSData *payload){return SendOne(payload);};
        s.fetch=^(BOOL everyList,void (^done)(NSArray *)){TIORemindersFetch(Chosen(),everyList,done);};
        s.complete=^(NSString *ident,NSString *ext,BOOL completed){return TIORemindersSetCompleted(ident,ext,completed);};
        s.order=^{return Order();};
        s.now=^{return NSDate.date;};
        s.calendar=^{return NSCalendar.currentCalendar;};
        s.after=^(NSTimeInterval seconds,dispatch_block_t block){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(seconds*NSEC_PER_SEC)),dispatch_get_main_queue(),block);};
        s.save=^(TIORemindersMode mode,NSDictionary *state){Save(mode,state);};
        s.changed=^{Changed();};
        s.state=TIORemindersStateDecode([NSData dataWithContentsOfURL:StateFile()]);
        Sync=s;
        Observe(TIOProtocolDeviceDidChangeNotification,^{if(TIOProtocolDevice().length&&TIOProtocolLinkState()!=TIOProtocolLinkDown)[Sync linkCameUp];});
        Observe(TIOProtocolLinkDidChangeNotification,^{if(TIOProtocolLinkState()==TIOProtocolLinkDown)[Sync linkWentDown];else [Sync linkCameUp];});
        Observe(TDGlassesSilentDidChangeNotification,^{if(Sync.mode==TIORemindersModeClearing)Changed();});
        Observe(UIApplicationDidBecomeActiveNotification,^{CheckSoon();});
        Observe(NSCalendarDayChangedNotification,^{CheckSoon();});
        if(s.mode==TIORemindersModeOn)ObserveReminders();
        if(Ready())[s linkCameUp];
    });
}

static NSDictionary *Facts(void){
    NSMutableDictionary *facts=[@{@"access":@(TIORemindersAuthorization()),@"due":@(Order()==TIORemindersOrderDue)} mutableCopy];
    if(Sync){   // without the channel hook nothing can be taken over: no switch
        facts[@"mode"]=@(Sync.mode);facts[@"busy"]=@(Sync.busy);facts[@"link"]=@(Ready());facts[@"silent"]=@(Silent());
        if(Sync.lastSent)facts[@"lastSent"]=Sync.lastSent;
    }
    NSArray *chosen=Chosen();NSMutableArray *lists=[NSMutableArray array];
    for(NSDictionary *l in TIORemindersLists())[lists addObject:@{@"id":l[@"id"],@"title":l[@"title"],@"on":@(!chosen||[chosen containsObject:l[@"id"]])}];
    facts[@"lists"]=lists;facts[@"gone"]=@(TIORemindersListsGone(chosen,lists));
    return facts;
}
void TIORemindersPageFacts(void (^done)(NSDictionary *facts)){
    NSDictionary *first=Facts();done(first);
    // The reminders themselves are read only once the switch is on, also when iOS gave the RayNeo app access before.
    if([first[@"access"] integerValue]!=TIORemindersAccessFull||Sync.mode!=TIORemindersModeOn)return;
    TIORemindersFetch(Chosen(),NO,^(NSArray *reminders){
        NSMutableDictionary *facts=[Facts() mutableCopy];
        if(reminders)facts[@"counts"]=TIORemindersCounts(TIORemindersPlanInOrder(reminders,NSDate.date,NSCalendar.currentCalendar,TIORemindersSendCap,Order()));
        else facts[@"failed"]=@YES;
        done(facts);
    });
}
void TIORemindersSetList(NSString *list,BOOL on){
    [Prefs() setObject:TIORemindersListsAfter([Prefs() objectForKey:ListsKey],TIORemindersLists(),list,on) forKey:ListsKey];
    CheckSoon();
}
void TIORemindersSetShown(BOOL on){if(on){ObserveReminders();[Sync turnOn];}else [Sync turnOff];}
void TIORemindersGiveBack(void){if(Silent())[Sync giveBack];}
void TIORemindersSetDueOrder(BOOL due){
    [Prefs() setObject:TIORemindersOrderSettingValue(due?TIORemindersOrderDue:TIORemindersOrderStable) forKey:TIORemindersOrderSettingKey];
    CheckSoon();
}
NSString *TIORemindersHubStatus(void){return Sync?TIOText(Sync.mode==TIORemindersModeOn?@"hub.status.on":@"hub.status.off"):nil;}

static id Get(id o,NSString *k){@try{return [o valueForKey:k];}@catch(__unused NSException *e){return nil;}}
static NSData *Data(id v){
    if([v isKindOfClass:NSData.class])return v;
    id d=[NSStringFromClass([v class]) isEqual:@"FlutterStandardTypedData"]?Get(v,@"data"):nil;
    return [d isKindOfClass:NSData.class]?d:nil;
}
// The glasses read the business as one byte.
static BOOL TodoBusiness(id v){return [v isKindOfClass:NSNumber.class]&&([v unsignedIntegerValue]&0xff)==22;}

BOOL TIORemindersIsSending(void){return NSThread.isMainThread&&Sending;}
BOOL TIORemindersHoldCall(id call,id reply){
    if(!Sync||Sync.mode==TIORemindersModeOff||TIORemindersIsSending())return NO;
    if(![Get(call,@"method") isEqual:@"rayneonet_sendMessage"])return NO;
    NSDictionary *args=Get(call,@"arguments");
    if(![args isKindOfClass:NSDictionary.class]||!TodoBusiness(args[@"businessId"])||!TIORemindersHoldsStockSend(Data(args[@"payload"])))return NO;
    dispatch_async(dispatch_get_main_queue(),^{Held++;});
    if(reply)((void(^)(id))reply)(@{@"success":@YES});
    return YES;
}
BOOL TIORemindersConsume(NSDictionary *event){
    NSDictionary *message=event[@"message"];
    if(!Sync||!TodoBusiness(message[@"businessId"]))return NO;
    NSData *payload=message[@"payload"];
    TIORemindersEvent kind=TIORemindersEventOf(payload,Sync.asked,Sync.deleting);
    // Off: the RayNeo app's again, but for the receipt of our own last delete.
    if(kind==TIORemindersEventPass||(Sync.mode==TIORemindersModeOff&&kind!=TIORemindersEventReceipt))return NO;
    NSDictionary *tick=kind==TIORemindersEventTick?TIOTodoPhysicalStatus(event):nil;
    if(kind!=TIORemindersEventDrop)dispatch_async(dispatch_get_main_queue(),^{[Sync glassesSent:kind payload:payload tick:tick];});
    return YES;
}
