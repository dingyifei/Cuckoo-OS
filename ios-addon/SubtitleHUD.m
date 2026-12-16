#import "SubtitleHUD.h"
#import "TIOConfirm.h"
#import "TIOLanguage.h"
#import "SubtitleHUDCore.h"
#import "CaptionWire.h"
#import "NavigationSubtitleHUD.h"
#import "ResearchUI.h"
#import "TIODesign.h"
#import "ProtocolContext.h"
#import <objc/message.h>
static NSDictionary *Route,*Preview,*Stop;
static NSString *Device,*ObservedSID;
static BOOL Sending,ConfirmedIdle,PreviewAck,StopDifferentSID;
static NSTimeInterval SampleAt,ConfirmedAt;
static TIOSubtitleTrial *Trial;
static NSMutableArray *Events;
static NSTimer *Guard;
static BOOL TextPending;
static BOOL Capturing;
static NSTimeInterval TextDeadline;
static NSTimeInterval Now(void){return NSProcessInfo.processInfo.systemUptime;}
static id Get(id o,NSString *k){@try{return [o valueForKey:k];}@catch(NSException *e){return nil;}}
static NSData *Bytes(id o){if([o isKindOfClass:NSData.class])return o;id b=Get(o,@"data");return [b isKindOfClass:NSData.class]?b:nil;}
static void RestoreContext(void){
    if(Trial.active)return;NSString *d=TIOProtocolDevice();if(!d)return;
    if(![Device isEqual:d]){Preview=nil;Stop=nil;ObservedSID=nil;ConfirmedIdle=NO;Capturing=NO;}
    Route=TIOProtocolRoute(19);Device=d;
    if(Capturing)return;
    if(!Preview||!Stop){NSDictionary *saved=TIOProtocolTemplate(@"subtitle",d)?:TIOProtocolDefaultSubtitle();if(saved){ObservedSID=@"template";Preview=@{@"sid":ObservedSID,@"force":@NO,@"scope":@"temporary",@"config":saved[@"config"]};Stop=TIOCaptionExitBody(ObservedSID);}}
}
static BOOL Available(void){RestoreContext();return TIOProtocolPlugin()&&Preview&&Stop&&[Stop[@"sid"] isEqual:ObservedSID]&&[TIOProtocolDevice() isEqual:Device];}
static void Save(void){
    // Private metadata only; no audio, official text, device ID, route or credentials.
    NSString *dir=[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/TurboIOResearch/subtitle-hud"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:@{NSFileProtectionKey:NSFileProtectionCompleteUntilFirstUserAuthentication} error:nil];
    NSDictionary *d=@{@"version":@"subtitle-hud-v1.1",@"time":@(NSDate.date.timeIntervalSince1970),@"phase":Trial.phase?:@"idle",@"note":Trial.note?:TIOText(@"等待官方字幕预览→退出样本"),@"frame":@(Trial.frame),@"audioPackets":@(Trial.audioPackets),@"previewSample":@(Preview!=nil),@"stopSample":@(Stop!=nil),@"previewAck":@(PreviewAck),@"stopDifferentSID":@(StopDifferentSID),@"available":@(Available()),@"confirmedIdle":@(ConfirmedIdle),@"elapsed":@(Trial.began?Now()-Trial.began:0),@"events":Events?:@[]} ;
    [[NSJSONSerialization dataWithJSONObject:d options:NSJSONWritingPrettyPrinted error:nil] writeToFile:[dir stringByAppendingPathComponent:@"diagnostic.json"] options:NSDataWritingAtomic error:nil];
    [NSNotificationCenter.defaultCenter postNotificationName:@"TIOSubtitleChanged" object:nil];
}
static void Evidence(NSString *direction,NSDictionary *e){
    if(!Events)Events=[NSMutableArray new];NSDictionary *j=e[@"json"];
    NSMutableDictionary *r=[@{@"t":@(NSDate.date.timeIntervalSince1970),@"direction":direction,@"type":e[@"type"]?:@0,@"binaryBytes":e[@"binaryBytes"]?:@0,@"ownedSID":@([j[@"sid"] isEqual:Trial.sid]),@"previewSIDMatch":@([j[@"sid"] isEqual:ObservedSID]),@"previewAck":@(PreviewAck),@"stopDifferentSID":@(StopDifferentSID)} mutableCopy];
    for(NSString *k in @[@"code",@"mode",@"status",@"reason_code"])if([j[k] isKindOfClass:NSNumber.class])r[k]=j[k];
    [Events addObject:r];if(Events.count>80)[Events removeObjectAtIndex:0];Save();
}
static BOOL Send(NSUInteger type,NSDictionary *j){
    if(!NSThread.isMainThread)return NO;
    // The connection RayNeo uses now, asked for at each send: it can make a new one in mid-session.
    id plugin=TIOProtocolPlugin();if(!plugin||!Route||!Device||Sending||![TIOProtocolDevice() isEqual:Device])return NO;
    if(type==5&&TextPending)return NO;
    UIApplicationState state=UIApplication.sharedApplication.applicationState;if(!TIOSubtitleMaySend(type,Trial,state==UIApplicationStateActive,state==UIApplicationStateBackground))return NO;
    Class td=NSClassFromString(@"FlutterStandardTypedData"),call=NSClassFromString(@"FlutterMethodCall");SEL typed=NSSelectorFromString(@"typedDataWithBytes:"),make=NSSelectorFromString(@"methodCallWithMethodName:arguments:"),handle=NSSelectorFromString(@"handleMethodCall:result:");
    NSData *data=TIOSubtitlePacket(type,j);if(!data||![td respondsToSelector:typed]||![call respondsToSelector:make]||![plugin respondsToSelector:handle])return NO;
    NSMutableDictionary *args=[Route mutableCopy];args[@"businessId"]=@19;args[@"payload"]=((id(*)(id,SEL,id))objc_msgSend)(td,typed,data);
    id c=((id(*)(id,SEL,id,id))objc_msgSend)(call,make,@"rayneonet_sendMessage",args);NSString *sid=Trial.sid;Sending=YES;BOOL ok=YES;
    if(type==5){TextPending=YES;TextDeadline=Now()+8;}else if(type==3)TextPending=NO;
    Evidence(@"submit",TIOSubtitleEnvelope(data));
    @try{((void(*)(id,SEL,id,id))objc_msgSend)(plugin,handle,c,[^(id result){
        BOOL failure=([result isKindOfClass:NSDictionary.class]&&[result[@"success"] isEqual:@NO])||[NSStringFromClass([result class]) containsString:@"FlutterError"]||[result isEqual:@NO];
        if(type==5)dispatch_async(dispatch_get_main_queue(),^{if([Trial.sid isEqual:sid])TextPending=NO;});
        if(failure)dispatch_async(dispatch_get_main_queue(),^{if(![Trial.sid isEqual:sid])return;if(type==3){Trial.phase=@"uncertain";Trial.note=TIOText(@"SDK拒绝退出提交，请用实体按钮退出");Save();}else[Trial stop:TIOText(@"SDK拒绝提交") now:Now()];});
    } copy]);}@catch(NSException *e){if(type==5)TextPending=NO;ok=NO;}Sending=NO;return ok;
}
static void Ensure(void){
    if(Trial)return;Trial=[TIOSubtitleTrial new];Trial.send=^BOOL(NSUInteger t,NSDictionary *j){return Send(t,j);};Trial.changed=^{Save();};
    Guard=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t){if(TextPending&&Now()>=TextDeadline){TextPending=NO;[Trial stop:TIOText(@"SDK文字提交8秒无完成回调") now:Now()];}[Trial tick:Now()];}];
    // The developer test and navigation stop as soon as the app leaves the front; live captions outlast an interruption
    // (Control Center, a banner, a call) and stop when the app enters the background (TIOSubtitleOutlastsInterruption).
    for(NSString *name in @[UIApplicationWillResignActiveNotification,@"TIOResearchClosed"])[NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){if([n.name isEqual:UIApplicationWillResignActiveNotification]&&TIOSubtitleOutlastsInterruption(Trial))return;ConfirmedIdle=NO;[Trial stop:TIOText(@"手机离开前台或研究页面关闭") now:Now()];}];
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){ConfirmedIdle=NO;[Trial stop:TIOText(@"subtitleHUD.stop.background") now:Now()];}];
}
// liveCaption: the session is Live captions with glasses sync, not the Developer test, so other pages can name it.
NSDictionary *TIOSubtitleNavigationStatus(void){Ensure();return @{@"sid":Trial.sid?:@"",@"navigation":@(Trial.navigation),@"liveCaption":@(Trial.liveCaption),@"phase":Trial.phase,@"pending":@(TextPending),@"available":@(Available()),@"note":Trial.note?:@""};}
BOOL TIOSubtitleConfirmIdle(void){
    Ensure();if(Trial.active&&![@[@"stopping",@"uncertain"] containsObject:Trial.phase])return NO;
    Trial.phase=@"idle";Trial.sid=nil;TextPending=NO;Capturing=NO;RestoreContext();ConfirmedIdle=YES;ConfirmedAt=Now();Trial.note=TIOText(@"用户确认镜片已退出；非协议回执");Save();return YES;
}
NSString *TIOSubtitleNavigationStart(void){
    Ensure();if(!NSThread.isMainThread||UIApplication.sharedApplication.applicationState!=UIApplicationStateActive||!Available()||!ConfirmedIdle||Now()-ConfirmedAt>=120||Trial.active)return nil;
    ConfirmedIdle=NO;TextPending=NO;
    if(![Trial startNavigationWithPreview:Preview stop:Stop now:Now()])return nil;
    return Trial.sid;
}
BOOL TIOSubtitleNavigationText(NSString *sid,NSString *text){return NSThread.isMainThread&&Trial.navigation&&[Trial.sid isEqual:sid]&&!TextPending&&[Trial sendNavigationText:text now:Now()];}
NSString *TIOSubtitleLiveCaptionStart(void){
    Ensure();if(!NSThread.isMainThread||UIApplication.sharedApplication.applicationState!=UIApplicationStateActive||!Available()||!ConfirmedIdle||Now()-ConfirmedAt>=120||Trial.active)return nil;
    ConfirmedIdle=NO;TextPending=NO;
    return [Trial startLiveCaptionWithPreview:Preview stop:Stop now:Now()]?Trial.sid:nil;
}
void TIOSubtitleNavigationStop(NSString *sid,NSString *reason){if(NSThread.isMainThread&&Trial.navigation&&[Trial.sid isEqual:sid])[Trial stop:reason now:Now()];}
// RayNeo's caption tutorial, or a session started on the glasses, has the lens: ours ends. The learned preview and exit stay.
static BOOL LensTaken(TIOCaptionFrame kind){
    if(kind!=TIOCaptionFrameTutorial&&kind!=TIOCaptionFrameSession)return NO;
    ConfirmedIdle=NO;[Trial stop:kind==TIOCaptionFrameTutorial?TIOText(@"subtitleHUD.stop.tutorial"):TIOText(@"官方字幕会话或设备变化，停止本次实验") now:Now()];return YES;
}
void TIOSubtitleObserveCall(id plugin,NSString *method,NSDictionary *args){
    if(!Sending)TIOProtocolObserveCall(plugin,method,args);
    if(Sending||![method isEqual:@"rayneonet_sendMessage"]||![args[@"businessId"] isEqual:@19]||![args[@"deviceId"] isKindOfClass:NSString.class])return;
    NSDictionary *e=TIOSubtitleEnvelope(Bytes(args[@"payload"])),*j=e[@"json"];if(!e)return;NSString *sid=j[@"sid"];
    // Before the sid test: these messages may carry none.
    TIOCaptionFrame kind=TIOCaptionFrameKind(e,NO);if(kind==TIOCaptionFrameQuiet)return;
    if(LensTaken(kind)){if([args[@"deviceId"] isEqual:Device])Evidence(@"official-out",e);return;}
    if(![sid isKindOfClass:NSString.class]||!sid.length)return;
    Ensure();
    if(Trial.active){
        if(![args[@"deviceId"] isEqual:Device]||![sid isEqual:Trial.sid]){ConfirmedIdle=NO;[Trial stop:TIOText(@"官方字幕会话或设备变化，停止本次实验") now:Now()];}
        // Preserve owner route while stopping; never redirect cleanup to another device.
        return;
    }
    // A fresh official action invalidates the user's prior idle confirmation.
    // A full new preview -> stop sample and explicit lens confirmation are required.
    ConfirmedIdle=NO;
    if([e[@"type"] isEqual:@1]||([Device length]&&![args[@"deviceId"] isEqual:Device])){Stop=nil;PreviewAck=NO;Capturing=YES;}
    if([e[@"type"] isEqual:@7]&&[j[@"scope"] isEqual:@"temporary"]&&[j[@"config"] isKindOfClass:NSDictionary.class]&&[j[@"config"][@"is_display"] isEqual:@YES]&&![j[@"force"] boolValue]){
        Capturing=YES;NSMutableDictionary *r=[args mutableCopy];[r removeObjectForKey:@"payload"];Route=r;Device=args[@"deviceId"];Preview=j;ObservedSID=sid;Stop=nil;SampleAt=Now();ConfirmedIdle=NO;PreviewAck=NO;StopDifferentSID=NO;Trial.note=TIOText(@"已抓到官方临时预览；退出后保存配置");
    }else if([args[@"deviceId"] isEqual:Device]&&[e[@"type"] isEqual:@3]&&PreviewAck&&Now()-SampleAt<120){
        NSDictionary *contract=TIOSubtitleStopContract(j,ObservedSID);
        if(contract){Stop=contract;Capturing=NO;StopDifferentSID=![sid isEqual:ObservedSID];ConfirmedIdle=NO;BOOL saved=TIOProtocolSaveTemplate(@"subtitle",Device,@{@"config":Preview[@"config"]});Trial.note=saved?TIOText(@"字幕配置已保存，重启无需重复采样；请确认镜片已退出"):TIOText(@"已取得本次配置；含未支持字段，未持久化");}
    }
    if([args[@"deviceId"] isEqual:Device])Evidence(@"official-out",e);
}
void TIOSubtitleObserveEvent(NSDictionary *event){
    if(![event[@"eventType"] isEqual:@"messageReceived"])return;
    NSDictionary *m=event[@"message"];if(![m isKindOfClass:NSDictionary.class]||![m[@"deviceId"] isEqual:Device]||![m[@"businessId"] isEqual:@19])return;
    NSDictionary *e=TIOSubtitleEnvelope(Bytes(m[@"payload"]));if(!e)return;
    NSDictionary *j=e[@"json"];
    LensTaken(TIOCaptionFrameKind(e,YES));
    if(!Trial.active&&[e[@"type"] isEqual:@8]&&[j[@"sid"] isEqual:ObservedSID]&&TIOCaptionAckAccepted(j))PreviewAck=YES;
    if(TIOCaptionIsAudio(e)){ConfirmedIdle=NO;if(!Trial.active){PreviewAck=NO;Stop=nil;}}
    [Trial receive:e now:Now()];Evidence(@"receive",e);
}
@interface TIOSubtitlePanel:UITableViewController
@property NSTimer *timer;
@end
/* The test's phase in words: the phase names in SubtitleHUDCore.m are for code and the saved record. */
static NSString *PhaseText(NSString *phase){
    NSDictionary<NSString *,NSString *> *words=@{@"idle":TIOText(@"subtitleHUD.phase.idle"),@"starting":TIOText(@"subtitleHUD.phase.starting"),
        @"ready":TIOText(@"subtitleHUD.phase.ready"),@"stopping":TIOText(@"subtitleHUD.phase.stopping"),@"uncertain":TIOText(@"subtitleHUD.phase.uncertain")};
    return words[phase?:@"idle"]?:TIOText(@"subtitleHUD.phase.uncertain");
}
@implementation TIOSubtitlePanel
- (void)viewDidLoad{[super viewDidLoad];Ensure();self.title=TIOText(@"hub.row.subtitleHUD");TIOStyleResearchTable(self);Save();}
- (void)viewWillAppear:(BOOL)a{[super viewWillAppear:a];__weak typeof(self) w=self;self.timer=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t){[w.tableView reloadData];}];}
- (void)viewDidDisappear:(BOOL)a{[super viewDidDisappear:a];[self.timer invalidate];self.timer=nil;[Trial stop:TIOText(@"离开字幕测试页") now:Now()];}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{return 8;}
/* A developer tool: unlike live captions, it stops as soon as the app leaves the front (Ensure), and the page says so. */
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s{return TIOText(@"subtitleHUD.footer.leaveStops");}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
    // Styled before the table measures it: the table style puts the same fonts on every cell it shows.
    UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];TIODesignStyleRow(c);
    c.textLabel.text=@[TIOText(@"当前采集状态"),TIOText(@"可选：重新学习官方字幕配置"),TIOText(@"确认眼镜已退出，当前没有任何任务"),TIOText(@"1 · 建立临时预览会话"),TIOText(@"2 · 发 A：7392／右转80米"),TIOText(@"3 · 发 B：9264／右转60米"),TIOText(@"4 · 发 C：3815／右转35米"),TIOText(@"停止测试（需要镜片确认退出）")][p.row];
    c.accessibilityIdentifier=[NSString stringWithFormat:@"subtitle-hud-%ld",(long)p.row];
    if(p.row==0)c.detailTextLabel.text=[NSString stringWithFormat:TIOText(@"subtitle-hud-v1.1\n%@ · %@\n预览样本：%@ 退出格式：%@\n已发%lu段 · 字幕音频消息%lu\n建立起计时%ld秒（不是镜片亮屏计时）"),PhaseText(Trial.phase),Trial.note,Preview?TIOText(@"有"):TIOText(@"无"),Stop?TIOText(@"有"):TIOText(@"无"),(unsigned long)Trial.frame,(unsigned long)Trial.audioPackets,Trial.began?(long)(Now()-Trial.began):0];
    if(p.row==1)c.detailTextLabel.text=TIOText(@"正常使用无需此步骤；仅新配置不兼容时点预览并退出，保存通过校验的配置。");
    if(p.row==2)c.detailTextLabel.text=TIOText(@"需要你实际确认首页且没有录音/智记/提词/对话，不以手机发送成功判断退出。");
    if(p.row==3)c.detailTextLabel.text=TIOText(@"只发临时设置，不发字幕录音启动；等待同SID回执后才能发A。4分钟保护；锁屏/离开时请求退出。");
    if(p.row>=4&&p.row<=6)c.detailTextLabel.text=TIOText(@"mode3 / status0：测试同一句文字更新；观察覆盖还是追加、是否闪屏。检测到字幕音频消息立即停止；没有音频包不等于全链路未采音。");
    BOOL ready=[Trial.phase isEqual:@"ready"];
    BOOL on=p.row==0||p.row==1||(p.row==2&&(!Trial.active||[@[@"stopping",@"uncertain"] containsObject:Trial.phase]))||(p.row==3&&Available()&&ConfirmedIdle&&Now()-ConfirmedAt<120&&!Trial.active)||(p.row>=4&&p.row<=6&&ready&&Trial.frame==(NSUInteger)(p.row-4))||(p.row==7&&Trial.active);
    c.userInteractionEnabled=on;c.textLabel.textColor=on?TIODesignColor(TIODesignColorLabel):TIODesignColor(TIODesignColorLabelSecondary);return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
    [t deselectRowAtIndexPath:p animated:YES];
    if(p.row==1){[Trial stop:TIOText(@"回官方页面") now:Now()];TIOCloseResearch(self);}
    if(p.row==2){TIOConfirm(self,TIOText(@"common.ui.subtitle.confirm.title"),TIOText(@"common.ui.subtitle.confirm.message"),TIOText(@"common.ui.subtitle.confirm.action"),NO,^{if(Trial.active&&![@[@"stopping",@"uncertain"] containsObject:Trial.phase])return;Trial.phase=@"idle";Trial.note=TIOText(@"用户确认镜片已退出；仍不是协议回执");Trial.sid=nil;ConfirmedIdle=YES;ConfirmedAt=Now();Save();});}
    if(p.row==3&&Available()&&ConfirmedIdle&&Now()-ConfirmedAt<120){ConfirmedIdle=NO;[Trial startWithPreview:Preview stop:Stop now:Now()];}
    if(p.row>=4&&p.row<=6)[Trial nextAt:Now()];
    if(p.row==7)[Trial stop:TIOText(@"用户停止") now:Now()];[t reloadData];
}
@end
UIViewController *TIOSubtitleHUDController(void){return [[TIOSubtitlePanel alloc]initWithStyle:UITableViewStyleInsetGrouped];}
