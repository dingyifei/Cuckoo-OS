#import "BatteryInfoUI.h"
#import "TIOLanguage.h"
#import "ProtocolContext.h"
#import "ExperimentalOTAFlash.h"
#import "ResearchUI.h"
#import "TIODesign.h"
#import "TDPhoneBridge.h"
#import "BatteryLog.h"
#import "AppPresence.h"
#include "battery_codec.h"
#include "diagnostics.h"
#include <math.h>

static TIOBatteryLink *Link(void){
 static TIOBatteryLink *link;static dispatch_once_t once;
 dispatch_once(&once,^{link=[[TIOBatteryLink alloc]initWithPeer:^{return TIOProtocolDevice();} allowed:^BOOL{
  id stage=TIOOTAFlashStatus()[@"stage"];return TIOAppPresenceAllows(UIApplication.sharedApplication.applicationState)&&[stage isKindOfClass:NSNumber.class]&&[stage doubleValue]==0;
 } caps:^uint32_t{return TDGlassesCaps();} send:^BOOL(NSData *data){return TIOProtocolSendBusiness(15,data);}];
 /* Control Center or a call only interrupts (AppPresence.h): a readout under way finishes; a real background ends it. */
 static TIOAppPresence *presence;presence=[[TIOAppPresence alloc]initWithCenter:NSNotificationCenter.defaultCenter left:^{[link cancel];} back:nil];
 /* Glasses that disconnect may come back with other firmware: their remembered capability bits go. */
 [NSNotificationCenter.defaultCenter addObserverForName:TIOProtocolDeviceDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;[link forgetCaps];}];
 });return link;
}
BOOL TIOBatteryConsume(NSDictionary *e){return [Link() consume:e];}
static NSString *const TIOBatteryLogChanged=@"TIOBatteryLogChanged";
/* The battery log (BatteryLog.h): one recorder on the shared link. It records only while the app is in front: leaving
   it, even for Control Center or a call, stops the recording (a developer tool, unlike the readout, which an
   interruption does not end), and the screen is kept awake while it records. */
static TIOBatteryRecorder *Recorder(void){
 static TIOBatteryRecorder *recorder;static dispatch_once_t once;
 dispatch_once(&once,^{
  NSURL *dir=[[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject URLByAppendingPathComponent:@"TurboIO/BatteryLogs" isDirectory:YES];
  recorder=[[TIOBatteryRecorder alloc]initWithLink:Link() directory:dir clock:nil];
  __weak TIOBatteryRecorder *weak=recorder;
  recorder.changed=^{UIApplication.sharedApplication.idleTimerDisabled=weak.recording;[NSNotificationCenter.defaultCenter postNotificationName:TIOBatteryLogChanged object:weak];};
  [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;[weak stop:@"background"];}];
 });return recorder;
}

/* The charge limit setting (the phone keeps it; the glasses only in RAM) and the one way a LIMIT leaves the phone. */
static TIOChargeLimitSetting *Setting(void){
 static TIOChargeLimitSetting *setting;static dispatch_once_t once;
 dispatch_once(&once,^{setting=[[TIOChargeLimitSetting alloc]initWithDefaults:[[NSUserDefaults alloc]initWithSuiteName:@"org.turboio.addon.battery"]];});return setting;
}
static NSString *const TIOChargeLimitChanged=@"TIOChargeLimitChanged";
static NSString *ArmedPeer;   /* the peer whose glasses answered the current setting */
/* The chosen setting has not reached the glasses connected now: an attempt failed or was given up, or they answered with
   another target. The Now row says so, and the phone tries again (ArmLater, and at each readout or log sample). */
static BOOL LimitPending;
static unsigned SlowRetries,Resyncs;static NSDate *ResyncAt;
static void Changed(void){[NSNotificationCenter.defaultCenter postNotificationName:TIOChargeLimitChanged object:nil];}
/* Sends what the setting calls for (TIOChargeLimitSetting commandToSendWithFull:, full: +1 ask for a full charge, -1
   cancel it, 0 neither) once the link is free; done(YES) when the glasses answered OK just now. Before the owner has
   chosen a level that is a QUERY (the status, nothing set): the limit stays as the glasses have it, off after every
   restart. */
static void LimitSend(TIOBatteryLink *link,TIOBatteryRecorder *recorder,TIOChargeLimitSetting *setting,int full,void(^done)(BOOL ok)){
 [recorder whenIdle:^{
  NSUInteger before=link.limitReplies;NSString *peer=[TIOProtocolDevice() copy];
  TBQCommand q=[setting commandToSendWithFull:full];BOOL query=q.flags==TBL_F_QUERY;
  [link limit:q.target flags:q.flags done:^{
   BOOL ok=link.limitReplies>before&&link.lastResult==TBA_R_OK;
   if(ok&&!full&&!query&&peer.length)ArmedPeer=peer;
   if(!query&&!ok&&link.limitSupported)LimitPending=YES;
   Changed();
   if(done)done(ok);}];
 }];
}
static void ArmAttempt(NSString *peer,NSUInteger mine,unsigned left);
static void Arm(NSTimeInterval after);
static NSUInteger ArmEpoch;
/* A re-arm that could not finish: shown as pending, and tried again 30 s later, at most 10 times per connection (a
   readout or a log sample also tries again when the glasses answer with another target). */
static void ArmLater(void){
 if(!Setting().chosen)return;
 LimitPending=YES;Changed();
 if(SlowRetries>=10)return;
 SlowRetries++;Arm(30);
}
/* Re-arm the glasses now connected: caps first (asked for once when not known), then up to 3 retries 2 s apart. Nothing
   is asked for or sent before a level is chosen. */
static void Arm(NSTimeInterval after){
 NSString *peer=[TIOProtocolDevice() copy];NSUInteger mine=++ArmEpoch;if(!peer.length||!Setting().chosen)return;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(after*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  if(mine!=ArmEpoch||![TIOProtocolDevice() isEqual:peer])return;
  if(Link().caps){ArmAttempt(peer,mine,3);return;}
  if(!TDGlassesCapsRefresh()){ArmLater();return;}
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,4*NSEC_PER_SEC),dispatch_get_main_queue(),^{
   if(mine!=ArmEpoch||![TIOProtocolDevice() isEqual:peer])return;
   if(!Link().caps){ArmLater();return;}   /* no capability sample yet: try again later, visibly */
   ArmAttempt(peer,mine,3);});
 });
}
static void ArmAttempt(NSString *peer,NSUInteger mine,unsigned left){
 if(!Setting().chosen||!Link().limitSupported||[ArmedPeer isEqual:peer])return;   /* nothing to send before a level is chosen */
 LimitSend(Link(),Recorder(),Setting(),0,^(BOOL ok){
  if(ok||mine!=ArmEpoch)return;
  if(!left){ArmLater();return;}
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),dispatch_get_main_queue(),^{if(mine==ArmEpoch&&[TIOProtocolDevice() isEqual:peer])ArmAttempt(peer,mine,left-1);});
 });
}
/* Every OK LIMIT reply (a readout's, a log sample's QUERY, a set): glasses that answer with a target other than the
   chosen one, or another report switch (they restarted without the phone seeing a disconnect, a refused request turned
   the limit off, or a change did not reach them) get the
   setting again, at most once per 30 s and 3 times in a row until a reply matches. Before a level is chosen nothing is
   sent. */
static void LimitAnswered(const uint16_t *words){
 TIOChargeLimitSetting *setting=Setting();
 if(![setting differsFromReply:words]){if(LimitPending||Resyncs){LimitPending=NO;Resyncs=0;Changed();}return;}
 LimitPending=YES;ArmedPeer=nil;Changed();
 if(Resyncs>=3||(ResyncAt&&-[ResyncAt timeIntervalSinceNow]<30))return;
 Resyncs++;ResyncAt=[NSDate date];Arm(0);
}
void TIOChargeLimitStart(void){
 NSCAssert(NSThread.isMainThread,@"main only");static dispatch_once_t once;
 dispatch_once(&once,^{
  __block NSString *last=[TIOProtocolDevice() copy];
  [NSNotificationCenter.defaultCenter addObserverForName:TIOProtocolDeviceDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
   (void)n;NSString *peer=[TIOProtocolDevice() copy];if([peer isEqual:last]||(!peer.length&&!last.length))return;
   last=peer;ArmedPeer=nil;SlowRetries=0;Resyncs=0;ResyncAt=nil;Arm(5);   /* a new connection: the glasses may have restarted, so the setting is sent again */
  }];
  Link().limitAnswered=^(const uint16_t *words){LimitAnswered(words);};
  /* The link sends only while the app is in front: a connection made in the background is armed on the way back. */
  [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
   (void)n;NSString *peer=TIOProtocolDevice();if(peer.length&&![ArmedPeer isEqual:peer])Arm(2);
  }];
  if(last.length)Arm(5);
 });
}

typedef NS_ENUM(NSInteger,TIOBatteryRow){RowCycles,RowCapacity,RowLevel,RowVoltage,RowCurrent,RowTemp,RowTime,RowVoltRange,RowTempRange,RowRawToggle,RowRaw,
 /* TMG19 measurement rows (pages 4 and 5) and the hold section */
 RowAvgCurrent,RowParEn,RowBlockDis,RowChgWdt,RowChargeFet,RowBlockChg,RowHoldStatus,RowHoldEnded,RowHold10s,RowHold60s,RowHold10m,RowHoldRelease,
 /* C29: the battery log */
 RowLogRecord,RowLogStatus,RowLogShare,
 /* C30: the charge limit */
 RowLimitTarget,RowLimitReport,RowLimitStatus,RowLimitSides,RowLimitCharger,RowLimitFull};
static NSString *const RowNames[]={@"cycles",@"capacity",@"level",@"voltage",@"current",@"temperature",@"time",@"voltage-range",@"temperature-range",@"raw-toggle",@"raw",
 @"avg-current",@"par-en",@"block-dis",@"chg-wdt",@"charge-fet",@"block-chg",@"hold-status",@"hold-ended",@"hold-10s",@"hold-60s",@"hold-10m",@"hold-release",@"log-record",@"log-status",@"log-share",
 @"target",@"report",@"status",@"sides",@"charger",@"full"};
static NSString *const RowText[]={@"battery.row.cycles",@"battery.row.capacity",@"battery.row.level",@"battery.row.voltage",@"battery.row.current",@"battery.row.temperature",@"battery.row.time",@"battery.row.voltageRange",@"battery.row.temperatureRange",@"battery.row.showRaw",@"battery.header.raw",
 @"battery.row.avgCurrent",@"battery.row.parEn",@"battery.row.blockDis",@"battery.row.chgWdt",@"battery.row.chargeFet",@"battery.row.blockChg",@"battery.row.holdStatus",@"battery.row.holdEnded",@"battery.row.hold10s",@"battery.row.hold60s",@"battery.row.hold10m",@"battery.row.holdRelease",@"battery.row.logRecord",@"battery.row.logStatus",@"battery.row.logShare",
 @"battery.row.limitTarget",@"battery.row.limitReport",@"battery.row.limitStatus",@"battery.row.limitSides",@"battery.row.limitCharger",@"battery.row.limitFull"};
static NSString *Bit(const TIOBatterySide *s,TIOBatteryReg reg,unsigned bit,NSString *one,NSString *zero){int b=TIOBatteryBit(s,reg,bit);return b<0?nil:TIOText(b?one:zero);}
/* Numbers in the user's locale. */
static NSString *Num(double v,int decimals){return [NSString localizedStringWithFormat:@"%.*f",decimals,v];}
static NSString *Fmt(NSString *key,...){va_list a;va_start(a,key);NSString *s=[[NSString alloc]initWithFormat:TIOText(key) locale:NSLocale.currentLocale arguments:a];va_end(a);return s;}

/* The value text of one row for one side; nil when the words it needs were not read. */
static NSString *SideValue(const TIOBatterySide *s,TIOBatteryRow row){
 uint16_t w;
 switch(row){
  case RowCycles:
   if(TIOBatteryWord(s,TIOBatCycles,&w))return Num(TIOBatteryCycles(w),2);
   if(TIOBatteryWord(s,TIOBatNCycles,&w))return Num(TIOBatteryNvCycles(w),0);
   return nil;
  case RowCapacity:
   if(!TIOBatteryWord(s,TIOBatFullCapNom,&w))return nil;
   return Fmt(@"battery.value.capacity",Num(TIOBatteryMah(w),1),Num(100*TIOBatteryMah(w)/TIOBatteryLabelMah,0));
  case RowLevel:return TIOBatteryWord(s,TIOBatRepSOC,&w)?Fmt(@"battery.value.percent",Num(TIOBatteryPercent(w),1)):nil;
  case RowVoltage:return TIOBatteryWord(s,TIOBatVCell,&w)?Fmt(@"battery.value.volts",Num(TIOBatteryMillivolts(w)/1000,3)):nil;
  case RowCurrent:return TIOBatteryWord(s,TIOBatCurrent,&w)?Fmt(@"battery.value.milliamps",Num(TIOBatteryMilliamps(w),1)):nil;
  case RowTemp:return TIOBatteryWord(s,TIOBatTemp,&w)?Fmt(@"battery.value.celsius",Num(TIOBatteryCelsius(w),1)):nil;
  case RowTime:{
   if(!TIOBatteryWord(s,TIOBatTimerH,&w)&&!TIOBatteryWord(s,TIOBatNTimerH,&w))return nil;
   double h=TIOBatteryHours(w);return h>=48?Fmt(@"battery.value.days",Num(h/24,0)):Fmt(@"battery.value.hours",Num(h,1));}
  case RowVoltRange:{
   double lo,hi;if(!TIOBatteryWord(s,TIOBatMaxMinVolt,&w)||!TIOBatteryVoltRange(w,&lo,&hi))return nil;
   return Fmt(@"battery.value.voltRange",Num(lo/1000,2),Num(hi/1000,2));}
  case RowTempRange:{
   double lo,hi;if(!TIOBatteryWord(s,TIOBatMaxMinTemp,&w)||!TIOBatteryTempRange(w,&lo,&hi))return nil;
   return Fmt(@"battery.value.tempRange",Num(lo,0),Num(hi,0));}
  case RowAvgCurrent:return TIOBatteryWord(s,TIOBatAvgCurrent,&w)?Fmt(@"battery.value.milliamps",Num(TIOBatteryMilliamps(w),1)):nil;
  case RowParEn:return Bit(s,TIOBatNPackCfg,TIOBatParEnBit,@"battery.value.on",@"battery.value.off");
  case RowBlockDis:return Bit(s,TIOBatConfig2,TIOBatBlockDisBit,@"battery.value.on",@"battery.value.off");
  case RowChgWdt:return Bit(s,TIOBatNProtCfg,TIOBatChgWDTEnBit,@"battery.value.on",@"battery.value.off");
  case RowChargeFet:return Bit(s,TIOBatHProtCfg2,TIOBatChgFetBit,@"battery.value.on",@"battery.value.off");
  case RowBlockChg:return Bit(s,TIOBatProtStatus,TIOBatBlockChgBit,@"battery.value.yes",@"battery.value.no");
  default:return nil;
 }
}
/* Every word of one side in hex, with its register; a dash for a word that was not read. */
static NSString *RawText(const TIOBatterySide *s){
 NSMutableArray *lines=[NSMutableArray new];
 for(unsigned r=0;r<TIOBatRegCount;r++){uint16_t w;unsigned reg=tba_regs[r/TBA_WORDS][r%TBA_WORDS];
  if(reg==TBA_NONE)continue;
  [lines addObject:TIOBatteryWord(s,(TIOBatteryReg)r,&w)?[NSString stringWithFormat:@"%03X %@ 0x%04X",reg,TIOBatteryRegName((TIOBatteryReg)r),w]:[NSString stringWithFormat:@"%03X %@ —",reg,TIOBatteryRegName((TIOBatteryReg)r)]];}
 return [lines componentsJoinedByString:@"\n"];
}

/* The charge limit's choice as the page shows it: "80%", or "100% (off)". */
static NSString *LimitChoice(unsigned shown){return shown==TIOBatteryLimitOff?TIOText(@"battery.limit.choiceOff"):Fmt(@"battery.value.percent",Num(shown,0));}
/* The glasses' answer in one line. */
static NSString *LimitStatusNow(TIOBatteryLink *l);
static NSString *LimitStatus(TIOBatteryLink *l){
 NSString *now=LimitStatusNow(l);
 return LimitPending&&Setting().chosen?[NSString stringWithFormat:@"%@\n%@",TIOText(@"battery.limit.status.pending"),now]:now;
}
static NSString *LimitStatusNow(TIOBatteryLink *l){
 if(!l.limitKnown)return TIOText(@"battery.limit.status.unknown");
 unsigned target=[l limitWord:TBL_W_TARGET],flags=[l limitWord:TBL_W_FLAGS],held=[l limitWord:TBL_W_HELD];
 unsigned wl=[l limitWord:TBL_W_WHY_LEFT],wr=[l limitWord:TBL_W_WHY_RIGHT];
 if(!target)return TIOText(@"battery.limit.status.off");
 if(flags&2)return TIOText(@"battery.limit.status.full");
 NSString *t=Fmt(@"battery.value.percent",Num(target,0));
 /* Told: the charger's last request was answered 100. Would be: held, the switch on, but no request answered 100 yet. */
 if((held&3)==3)return Fmt(!(held&4)?@"battery.limit.status.held":TIOBatteryLimitAnswer([l limitWord:TBL_W_SOURCE])==100?@"battery.limit.status.heldReport":@"battery.limit.status.heldWouldReport",t);
 if(wl==TBL_WHY_NO_SOURCE&&wr==TBL_WHY_NO_SOURCE)return TIOText(@"battery.limit.status.idle");
 if(wl==TBL_WHY_CHARGING||wr==TBL_WHY_CHARGING||held)return Fmt(@"battery.limit.status.charging",t);
 return TIOText(@"battery.limit.status.released");
}
/* Each side: why, and the level the glasses would show for that side alone. */
static NSString *LimitSides(TIOBatteryLink *l){
 if(!l.limitKnown||![l limitWord:TBL_W_TARGET])return nil;
 NSMutableArray *parts=[NSMutableArray new];
 for(unsigned c=0;c<2;c++){unsigned why=[l limitWord:TBL_W_WHY_LEFT+c];uint16_t level=[l limitWord:TBL_W_LEVEL_LEFT+c];
  NSString *w=TIOText([NSString stringWithFormat:@"battery.limit.why.%u",why<=TBL_WHY_LAST?why:0]);
  NSString *v=level==TBL_LEVEL_NONE?@"—":Fmt(@"battery.value.percent",Num(TIOBatteryShownLevel(level),0));
  [parts addObject:Fmt(c?@"battery.limit.right":@"battery.limit.left",w,v)];}
 return [parts componentsJoinedByString:@"\n"];
}

/* The charger: its type, and when it last asked the glasses for their level and what it was told (the device check of
   whether the case or the clip asks at all). */
static NSString *LimitCharger(TIOBatteryLink *l){
 if(!l.limitKnown)return nil;
 uint16_t held=[l limitWord:TBL_W_HELD],src=[l limitWord:TBL_W_SOURCE];
 /* The glasses look at the charger type only while a level is set (no extra call while the limit is off). */
 NSString *type=TIOText([l limitWord:TBL_W_TARGET]?[NSString stringWithFormat:@"battery.limit.source.%u",TIOBatteryLimitSource(src)]:@"battery.limit.source.offUnknown");
 int asked=TIOBatteryLimitAskedSeconds(held),answer=TIOBatteryLimitAnswer(src);
 if(asked<0||answer<0)return Fmt(@"battery.limit.charger.never",type);
 NSString *age=asked>=(int)TBL_ASKED_LONG?[Num(TBL_ASKED_LONG,0) stringByAppendingString:@"+"]:Num(asked,0);
 return Fmt(@"battery.limit.charger.asked",type,age,Fmt(@"battery.value.percent",Num(answer,0)));
}

void TIOBatteryCachedState(NSInteger *left,NSInteger *right,NSString **line){
 TIOBatteryLink *l=Link();NSInteger sides[2]={-1,-1};
 for(unsigned c=0;c<2;c++){
  uint16_t level=l.limitKnown?[l limitWord:TBL_W_LEVEL_LEFT+c]:TBL_LEVEL_NONE,w;
  if(level!=TBL_LEVEL_NONE)sides[c]=TIOBatteryShownLevel(level);
  else if(l.known){TIOBatterySide side=[l side:c];if(TIOBatteryWord(&side,TIOBatRepSOC,&w))sides[c]=TIOBatteryShownLevel(w);}
 }
 if(left)*left=sides[0];if(right)*right=sides[1];
 /* Off on the glasses: they charge as stock does and report no charger, so there is no state worth a line. */
 if(line)*line=l.limitKnown&&[l limitWord:TBL_W_TARGET]?LimitStatusNow(l):nil;
}

@interface TIOBatteryUI:UITableViewController
@property(nonatomic,strong) TIOBatteryLink *link;
@property(nonatomic) BOOL showRaw;
@property(nonatomic,copy) NSArray<NSDictionary *> *layout; /* sections: side (0 left, 1 right, 2 both, 3 raw, 4 hold, 5 log, 6 limit), rows, header, footer */
@property(nonatomic,copy) NSString *fixedTime;   /* preview: a fixed "read at" time, so screenshots do not change */
@property(nonatomic,strong) TIOBatteryRecorder *recorder;
@property(nonatomic,strong) id logObserver,limitObserver;
@property(nonatomic,strong) TIOChargeLimitSetting *setting;
@property(nonatomic,strong) TIOAppPresence *presence;
@end
@implementation TIOBatteryUI
- (void)viewDidLoad{
 [super viewDidLoad];self.title=TIOText(@"hub.row.glassesBattery");TIOStyleResearchTable(self);self.tableView.rowHeight=UITableViewAutomaticDimension;self.tableView.estimatedRowHeight=48;
 if(!self.link)self.link=Link();
 if(!self.recorder)self.recorder=Recorder();
 if(!self.setting)self.setting=Setting();
 __weak typeof(self) weak=self;
 self.logObserver=[NSNotificationCenter.defaultCenter addObserverForName:TIOBatteryLogChanged object:self.recorder queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;[weak rebuild];}];
 self.limitObserver=[NSNotificationCenter.defaultCenter addObserverForName:TIOChargeLimitChanged object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;[weak rebuild];}];
 UIRefreshControl *pull=[UIRefreshControl new];[pull addTarget:self action:@selector(pulled:) forControlEvents:UIControlEventValueChanged];self.refreshControl=pull;
 /* A real background cancels the readout (Link): back in front with this page on screen, it reads again by itself. */
 self.presence=[[TIOAppPresence alloc]initWithCenter:NSNotificationCenter.defaultCenter left:nil back:^{typeof(self) s=weak;if(s.isViewLoaded&&s.view.window)[s refresh];}];
 [self rebuild];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self refresh];}
- (void)viewWillDisappear:(BOOL)animated{[super viewWillDisappear:animated];if(!self.recorder.recording)[self.link cancel];}
- (void)dealloc{if(_logObserver)[NSNotificationCenter.defaultCenter removeObserver:_logObserver];if(_limitObserver)[NSNotificationCenter.defaultCenter removeObserver:_limitObserver];}
- (void)pulled:(UIRefreshControl *)control{[control endRefreshing];[self refresh];}
/* Read on open and on pull to refresh, and every few seconds while the log records (the samples refresh the page). */
- (void)refresh{
 if(self.recorder.recording){[self rebuild];return;}__weak typeof(self) w=self;
 /* After the readout, glasses with the limit get the setting again, which also brings back their limit status. */
 [self.link readAll:^{typeof(self) s=w;if(!s)return;if(s.link.limitSupported)[s sendLimit:0];[s rebuild];}];[self rebuild];
}
/* A change made on the page that did not reach the glasses is tried again (ArmLater), and the Now row says it is pending. */
- (void)sendLimit:(int)full{__weak typeof(self) w=self;TIOChargeLimitSetting *setting=self.setting;
 LimitSend(self.link,self.recorder,setting,full,^(BOOL ok){if(!ok&&setting.chosen&&setting==Setting())ArmLater();[w rebuild];});}
- (void)rebuild{
 NSMutableArray *layout=[NSMutableArray new];TIOBatteryLink *l=self.link;
 if(!l.known&&!l.busy&&(!l.connected||l.unsupported)){
  NSString *why=TIOText(l.connected?@"battery.note.unsupported":@"battery.note.connect");
  [layout addObject:@{@"side":@(-1),@"rows":@[],@"header":TIOText(@"battery.header.unavailable"),@"footer":[NSString stringWithFormat:@"%@\n\n%@",why,TIOText(@"battery.footer.main")]}];
  self.layout=layout;[self.tableView reloadData];return;
 }
 NSArray *sideRows=@[@(RowCycles),@(RowCapacity),@(RowLevel),@(RowVoltage),@(RowCurrent),@(RowTemp),@(RowTime),@(RowVoltRange),@(RowTempRange)];
 /* TMG19: the values the measurement steps read (docs/battery-design.md §7), on every side that has them. */
 if(l.holdSupported)sideRows=[sideRows arrayByAddingObjectsFromArray:@[@(RowAvgCurrent),@(RowParEn),@(RowBlockDis),@(RowChgWdt),@(RowChargeFet),@(RowBlockChg)]];
 NSString *readAt=l.readAt?Fmt(@"battery.note.readAt",[NSDateFormatter localizedStringFromDate:l.readAt dateStyle:NSDateFormatterNoStyle timeStyle:NSDateFormatterMediumStyle]):nil;
 if(self.fixedTime)readAt=Fmt(@"battery.note.readAt",self.fixedTime);
 for(unsigned chip=0;chip<TBA_CHIPS;chip++){
  TIOBatterySide s=[l side:chip];NSString *header=TIOText(chip?@"battery.header.right":@"battery.header.left");
  NSString *footer=chip==0?[@[l.note?:@"",readAt?:@""] componentsJoinedByString:l.note.length&&readAt?@"\n":@""]:@"";
  if(TIOBatterySideUnreadable(&s))[layout addObject:@{@"side":@(chip),@"rows":@[],@"header":header,@"footer":[NSString stringWithFormat:@"%@%@",footer.length?[footer stringByAppendingString:@"\n\n"]:@"",TIOText(@"battery.note.unreadable")]}];
  else [layout addObject:@{@"side":@(chip),@"rows":sideRows,@"header":header,@"footer":footer}];
 }
 TIOBatterySide a=[l side:0],b=[l side:1];
 if(TIOBatterySideHasValues(&a)&&TIOBatterySideHasValues(&b))[layout addObject:@{@"side":@2,@"rows":@[@(RowLevel),@(RowCapacity)],@"header":TIOText(@"battery.header.both"),@"footer":TIOText(@"battery.footer.both")}];
 if(l.limitSupported){
  NSMutableArray *rows=[@[@(RowLimitTarget),@(RowLimitReport),@(RowLimitStatus)] mutableCopy];
  if(LimitSides(l))[rows addObject:@(RowLimitSides)];
  if(LimitCharger(l))[rows addObject:@(RowLimitCharger)];
  /* A full charge means something only once a level is chosen and set (or while one is in force on the glasses). */
  if(self.setting.chosen&&(self.setting.shown!=TIOBatteryLimitOff||(l.limitKnown&&([l limitWord:TBL_W_FLAGS]&2))))[rows addObject:@(RowLimitFull)];
  [layout addObject:@{@"side":@6,@"rows":rows,@"header":TIOText(@"battery.header.limit"),@"footer":TIOText(@"battery.footer.limit")}];
 }
 if(l.holdSupported)[layout addObject:@{@"side":@4,@"rows":@[@(RowHoldStatus),@(RowHoldEnded),@(RowHold10s),@(RowHold60s),@(RowHold10m),@(RowHoldRelease)],
  @"header":TIOText(@"battery.header.hold"),@"footer":TIOText(@"battery.footer.hold")}];
 [layout addObject:@{@"side":@5,@"rows":@[@(RowLogRecord),@(RowLogStatus),@(RowLogShare)],@"header":TIOText(@"battery.header.log"),@"footer":TIOText(@"battery.footer.log")}];
 [layout addObject:@{@"side":@3,@"rows":self.showRaw?@[@(RowRawToggle),@(RowRaw),@(RowRaw)]:@[@(RowRawToggle)],@"header":TIOText(@"battery.header.raw"),@"footer":TIOText(@"battery.footer.main")}];
 self.layout=layout;[self.tableView reloadData];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{(void)t;return (NSInteger)self.layout.count;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{(void)t;return (NSInteger)[self.layout[s][@"rows"] count];}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{(void)t;return self.layout[s][@"header"];}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s{(void)t;NSString *f=self.layout[s][@"footer"];return f.length?f:nil;}
/* "Both sides": the average level, and the lower of the two capacities (the weaker side limits the glasses). */
- (NSString *)bothValue:(TIOBatteryRow)row{
 TIOBatterySide a=[self.link side:0],b=[self.link side:1];uint16_t x,y;
 if(row==RowLevel){if(!TIOBatteryWord(&a,TIOBatRepSOC,&x)||!TIOBatteryWord(&b,TIOBatRepSOC,&y))return nil;return Fmt(@"battery.value.percent",Num((TIOBatteryPercent(x)+TIOBatteryPercent(y))/2,1));}
 if(row==RowCapacity){if(!TIOBatteryWord(&a,TIOBatFullCapNom,&x)||!TIOBatteryWord(&b,TIOBatFullCapNom,&y))return nil;double m=fmin(TIOBatteryMah(x),TIOBatteryMah(y));
  return Fmt(@"battery.value.capacity",Num(m,1),Num(100*m/TIOBatteryLabelMah,0));}
 return nil;
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 (void)t;NSDictionary *sec=self.layout[p.section];NSInteger side=[sec[@"side"] integerValue];TIOBatteryRow row=(TIOBatteryRow)[sec[@"rows"][p.row] integerValue];
 UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:row==RowRaw?UITableViewCellStyleSubtitle:UITableViewCellStyleValue1 reuseIdentifier:nil];TIOStyleResearchCell(c);
 c.textLabel.numberOfLines=0;c.detailTextLabel.numberOfLines=0;c.selectionStyle=UITableViewCellSelectionStyleNone;
 NSString *prefix=side==0?@"left":side==1?@"right":side==2?@"both":side==4?@"hold":side==5?@"log":side==6?@"limit":@"raw";
 c.accessibilityIdentifier=[NSString stringWithFormat:@"battery-%@-%@",prefix,RowNames[row]];
 if(row==RowRawToggle){
  c.textLabel.text=TIOText(self.showRaw?@"battery.row.hideRaw":@"battery.row.showRaw");c.textLabel.textColor=TIODesignColor(TIODesignColorAccent);
  c.accessibilityTraits|=UIAccessibilityTraitButton;c.selectionStyle=UITableViewCellSelectionStyleDefault;return c;
 }
 if(row==RowHold10s||row==RowHold60s||row==RowHold10m||row==RowHoldRelease){
  c.textLabel.text=TIOText(RowText[row]);c.textLabel.textColor=TIODesignColor(TIODesignColorAccent);
  c.accessibilityTraits|=UIAccessibilityTraitButton;c.selectionStyle=UITableViewCellSelectionStyleDefault;return c;
 }
 if(row==RowLimitTarget){
  c.textLabel.text=TIOText(RowText[row]);c.detailTextLabel.text=LimitChoice(self.setting.shown);c.detailTextLabel.font=TIODesignMonospacedDigitFont(TIODesignTextStyleBody);
  c.detailTextLabel.textColor=TIODesignColor(TIODesignColorAccent);c.accessibilityTraits|=UIAccessibilityTraitButton;c.selectionStyle=UITableViewCellSelectionStyleDefault;return c;
 }
 if(row==RowLimitReport){
  c.textLabel.text=TIOText(RowText[row]);c.textLabel.numberOfLines=0;UISwitch *sw=[UISwitch new];sw.on=self.setting.reportFull;sw.onTintColor=TIODesignColor(TIODesignColorAccent);
  sw.accessibilityIdentifier=@"battery-limit-report-switch";[sw addTarget:self action:@selector(reportSwitched:) forControlEvents:UIControlEventValueChanged];c.accessoryView=sw;
  return c;
 }
 if(row==RowLimitStatus||row==RowLimitSides||row==RowLimitCharger){
  c.textLabel.text=TIOText(RowText[row]);c.detailTextLabel.text=row==RowLimitStatus?LimitStatus(self.link):row==RowLimitSides?LimitSides(self.link):LimitCharger(self.link);
  c.detailTextLabel.textColor=TIODesignColor(TIODesignColorLabel);c.detailTextLabel.font=TIODesignMonospacedDigitFont(TIODesignTextStyleBody);
  return c;
 }
 if(row==RowLimitFull){
  BOOL inForce=self.link.limitKnown&&([self.link limitWord:TBL_W_FLAGS]&2);
  c.textLabel.text=TIOText(inForce?@"battery.row.limitFullCancel":RowText[row]);c.textLabel.textColor=TIODesignColor(TIODesignColorAccent);
  c.accessibilityTraits|=UIAccessibilityTraitButton;c.selectionStyle=UITableViewCellSelectionStyleDefault;return c;
 }
 if(row==RowLogRecord){
  c.textLabel.text=TIOText(RowText[row]);UISwitch *sw=[UISwitch new];sw.on=self.recorder.recording;sw.onTintColor=TIODesignColor(TIODesignColorAccent);
  sw.accessibilityIdentifier=@"battery-log-log-record-switch";[sw addTarget:self action:@selector(recordSwitched:) forControlEvents:UIControlEventValueChanged];c.accessoryView=sw;
  return c;
 }
 if(row==RowLogStatus){
  TIOBatteryRecorder *r=self.recorder;NSString *value=nil;
  if(r.recording){NSString *at=self.fixedTime?:r.lastSample?[NSDateFormatter localizedStringFromDate:r.lastSample dateStyle:NSDateFormatterNoStyle timeStyle:NSDateFormatterMediumStyle]:@"—";
   value=Fmt(@"battery.log.on",Num(r.samples,0),at);}
  else value=r.file?Fmt(@"battery.log.last",Num(r.samples,0)):TIOText(@"battery.log.off");
  c.textLabel.text=TIOText(RowText[row]);c.detailTextLabel.text=value;c.detailTextLabel.font=TIODesignMonospacedDigitFont(TIODesignTextStyleBody);c.detailTextLabel.textColor=TIODesignColor(TIODesignColorLabel);
  return c;
 }
 if(row==RowLogShare){
  BOOL can=self.recorder.file!=nil;c.textLabel.text=TIOText(RowText[row]);c.textLabel.textColor=TIODesignColor(can?TIODesignColorAccent:TIODesignColorLabelTertiary);
  c.accessibilityTraits|=UIAccessibilityTraitButton;if(!can)c.accessibilityTraits|=UIAccessibilityTraitNotEnabled;
  c.selectionStyle=can?UITableViewCellSelectionStyleDefault:UITableViewCellSelectionStyleNone;return c;
 }
 if(row==RowHoldStatus||row==RowHoldEnded){
  c.textLabel.text=TIOText(RowText[row]);NSString *value=nil;TIOBatteryLink *l=self.link;
  if(l.holdKnown&&row==RowHoldStatus)value=[l holdWord:TBH_W_ACTIVE]?Fmt(@"battery.hold.status.on",Num([l holdWord:TBH_W_LEFT_PERIODS]/2.0,0)):TIOText(@"battery.hold.status.off");
  if(l.holdKnown&&row==RowHoldEnded){unsigned why=[l holdWord:TBH_W_REASON];value=TIOText([NSString stringWithFormat:@"battery.hold.reason.%u",why<=TBH_END_LAST?why:0]);}
  c.detailTextLabel.text=value?:TIOText(@"battery.value.none");c.detailTextLabel.textColor=TIODesignColor(value?TIODesignColorLabel:TIODesignColorLabelTertiary);
  return c;
 }
 if(row==RowRaw){
  unsigned chip=p.row==1?0:1;TIOBatterySide s=[self.link side:chip];c.accessibilityIdentifier=chip?@"battery-raw-right":@"battery-raw-left";
  c.textLabel.text=TIOText(chip?@"battery.header.right":@"battery.header.left");
  c.detailTextLabel.text=RawText(&s);c.detailTextLabel.font=TIODesignMonospacedDigitFont(TIODesignTextStyleFootnote);c.detailTextLabel.textColor=TIODesignColor(TIODesignColorLabelSecondary);
  return c;
 }
 c.textLabel.text=TIOText(side==2&&row==RowLevel?@"battery.row.levelAverage":side==2&&row==RowCapacity?@"battery.row.capacityLower":RowText[row]);
 TIOBatterySide s=[self.link side:side==1?1:0];
 NSString *value=side==2?[self bothValue:row]:SideValue(&s,row);
 c.detailTextLabel.text=value?:TIOText(@"battery.value.none");c.detailTextLabel.font=TIODesignMonospacedDigitFont(TIODesignTextStyleBody);
 c.detailTextLabel.textColor=TIODesignColor(value?TIODesignColorLabel:TIODesignColorLabelTertiary);
 return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];TIOBatteryRow row=(TIOBatteryRow)[self.layout[p.section][@"rows"][p.row] integerValue];
 if(row==RowRawToggle){self.showRaw=!self.showRaw;[self rebuild];return;}
 __weak typeof(self) w=self;
 if(row==RowLogShare){[self shareLog];return;}
 if(row==RowLimitTarget){[self pickLimitAt:[t rectForRowAtIndexPath:p]];return;}
 if(row==RowLimitFull){BOOL inForce=self.link.limitKnown&&([self.link limitWord:TBL_W_FLAGS]&2);[self sendLimit:inForce?-1:1];return;}
 /* Hold requests wait for a log sample under way, so the two never collide on the one request slot. */
 if(row==RowHoldRelease){[self.recorder whenIdle:^{[w.link releaseHold:^{[w rebuild];}];[w rebuild];}];return;}
 if(row!=RowHold10s&&row!=RowHold60s&&row!=RowHold10m)return;
 /* A hold changes what the glasses do, so it is asked for once more, with the conditions of the test. */
 uint16_t periods=TIOBatteryHoldPeriods[row==RowHold10s?0:row==RowHold60s?1:2];
 UIAlertController *a=[UIAlertController alertControllerWithTitle:TIOText(@"battery.hold.confirm.title") message:Fmt(@"battery.hold.confirm.message",TIOText(RowText[row])) preferredStyle:UIAlertControllerStyleAlert];
 [a addAction:[UIAlertAction actionWithTitle:TIOText(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
 [a addAction:[UIAlertAction actionWithTitle:TIOText(@"battery.hold.confirm.ok") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x){(void)x;
  typeof(self) s=w;if(!s)return;[s.recorder whenIdle:^{[w.link hold:periods done:^{[w rebuild];}];[w rebuild];}];}]];
 [self presentViewController:a animated:YES completion:nil];
}
/* The list opens at the row (row: its rect in the table). On iOS 26 an iPhone action sheet is a popover at its anchor,
   and a fixed point near the top of the table's scrolled content lies above the screen once the page is scrolled down. */
- (void)pickLimitAt:(CGRect)row{
 UIAlertController *a=[UIAlertController alertControllerWithTitle:TIOText(@"battery.row.limitTarget") message:nil preferredStyle:UIAlertControllerStyleActionSheet];
 __weak typeof(self) w=self;
 for(unsigned i=0;i<TIOBatteryLimitChoiceCount;i++){unsigned shown=TIOBatteryLimitChoices[i];
  UIAlertAction *x=[UIAlertAction actionWithTitle:LimitChoice(shown) style:UIAlertActionStyleDefault handler:^(UIAlertAction *y){(void)y;
   typeof(self) s=w;if(!s)return;s.setting.shown=shown;ArmedPeer=nil;[s sendLimit:0];[s rebuild];}];
  [a addAction:x];}
 [a addAction:[UIAlertAction actionWithTitle:TIOText(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
 a.popoverPresentationController.sourceView=self.tableView;a.popoverPresentationController.sourceRect=row;
 [self presentViewController:a animated:YES completion:nil];
}
- (void)reportSwitched:(UISwitch *)sw{self.setting.reportFull=sw.on;ArmedPeer=nil;[self sendLimit:0];[self rebuild];}
- (void)recordSwitched:(UISwitch *)sw{
 if(!sw.on){[self.recorder stop:@"switch"];[self rebuild];return;}
 if(![self.recorder startWithCaps:self.link.caps]){sw.on=NO;
  UIAlertController *a=[UIAlertController alertControllerWithTitle:TIOText(@"battery.header.log") message:TIOText(@"battery.log.failed") preferredStyle:UIAlertControllerStyleAlert];
  [a addAction:[UIAlertAction actionWithTitle:TIOText(@"common.ok") style:UIAlertActionStyleDefault handler:nil]];[self presentViewController:a animated:YES completion:nil];}
 [self rebuild];
}
- (void)shareLog{
 NSURL *file=self.recorder.file;if(!file)return;
 UIActivityViewController *sheet=[[UIActivityViewController alloc]initWithActivityItems:@[file] applicationActivities:nil];
 sheet.popoverPresentationController.sourceView=self.view;sheet.popoverPresentationController.sourceRect=CGRectMake(self.view.bounds.size.width/2,100,1,1);
 [self presentViewController:sheet animated:YES completion:nil];
}
@end
UIViewController *TIOBatteryController(void){return [[TIOBatteryUI alloc]initWithStyle:UITableViewStyleInsetGrouped];}

#if TIO_UI_PREVIEW
/* Canned glasses for the preview gate: a chip model answers through the real codec. Left: 80.5 %, 3.98 V, -12.5 mA,
 * 25.5 C, FullCapNom 118.5 mAh, 152.25 cycles. Right: slightly weaker, or no register at all. */
static uint16_t PreviewWord(unsigned chip,uint16_t reg,BOOL holding){
 switch(reg){
  /* TMG19 pages 4 and 5: parallel mode on, discharge block off, charge watchdog off; charging at about 60 mA, or held */
  case 0x000:return holding?0x0000:0x0020;case 0x00b:return 0x7217;case 0x028:return 0x0048*16*20/25;case 0x02a:return 0x11b2*64/5;
  case 0x061:return 0x00f9;case 0x0a3:return 0x0001;case 0x0af:return 0;case 0x0d9:return holding?0x0080:0;
  case 0x0f1:return holding?0x0002:0x0003;case 0x0fb:return 0xc500;case 0x0db:return 0x0f00;case 0x01d:return holding?(uint16_t)-6:768;
  case 0x1cc:return 0x0420;case 0x1e4:return 0x9801;case 0x1b5:return 0x067d;case 0x1c1:return 0x0100;case 0x0ab:return 0x00c0;
  case 0x006:return chip?0x5000:0x5080;            /* RepSOC 80.0 / 80.5 % */
  case 0x01a:return chip?0xc6c0:0xc700;            /* VCell 3.975 / 3.980 V */
  case 0x01c:return holding?(uint16_t)-8:chip?(uint16_t)-150:(uint16_t)-160;   /* Current -11.7 / -12.5 mA (held: -0.6 mA) */
  case 0x01b:return chip?0x1a00:0x1980;            /* Temp 26.0 / 25.5 C */
  case 0x005:return chip?380:386;                  /* RepCap 95.0 / 96.5 mAh */
  case 0x010:case 0x023:case 0x035:return chip?462:474;   /* 115.5 / 118.5 mAh */
  case 0x017:return chip?605:609;                  /* Cycles 151.25 / 152.25 */
  case 0x007:return chip?0x58d8:0x5b28;            /* Age */
  case 0x011:return 0xffff;case 0x020:return 0xffff;   /* no estimate */
  case 0x014:return 0x00a0;case 0x0be:case 0x1af:return 160;   /* RCell, TimerH 512 h */
  case 0x008:return 0xd5a0;                        /* MaxMinVolt 3.20 .. 4.26 V */
  case 0x009:return 0x2d0a;                        /* MaxMinTemp 10 .. 45 C */
  case 0x00a:return 0x0af0;                        /* MaxMinCurr -320 .. 200 mA */
  case 0x1a4:return (uint16_t)((chip?151:152)<<3);case 0x1b3:return 0x0345;case 0x1c7:return 0x3c40;case 0x1d7:return 0x2400;
  default:return 0;
 }
}
UIViewController *TIOBatteryPreviewController(NSString *fixture){
 BOOL rightDead=[fixture isEqual:@"right-unreadable"];BOOL limit=[fixture isEqual:@"limit"];
 uint32_t caps=[fixture isEqual:@"unsupported"]?TD_CAPS_TMG13:[fixture isEqual:@"tmg18"]?TD_CAPS_TMG18:limit?TD_CAPS_TMG20:TD_CAPS_TMG19;
 BOOL holding=[fixture isEqual:@"holding"];
 __block __weak TIOBatteryLink *weak=nil;NSString *peer=@"preview-battery";
 TIOBatteryLink *link=[[TIOBatteryLink alloc]initWithPeer:^{return peer;} allowed:^BOOL{return YES;} caps:^uint32_t{return caps;} send:^BOOL(NSData *data){
  uint8_t raw[32],wire[74];TBQCommand q;if(!tba_uncarrier(data.bytes,data.length,raw,false)||!tbq_decode(raw,32,&q))return NO;
  TBAReply r={.request=(uint16_t)q.request,.result=TBA_R_OK,.chip=q.chip,.page=q.page};
  if(q.op==TBQ_OP_LIMIT){   /* limit: TMG20 holding both sides at 80 % on a cable that has not asked for the level */
   r.op=q.op;r.valid=TBL_VALID;r.words[TBL_W_TARGET]=q.target;r.words[TBL_W_FLAGS]=q.flags&TBL_F_REPORT;r.words[TBL_W_HELD]=(uint16_t)((q.target?3:0)|TBL_ASKED_NEVER<<8);
   r.words[TBL_W_LEVEL_LEFT]=19560;r.words[TBL_W_LEVEL_RIGHT]=19420;r.words[TBL_W_WHY_LEFT]=r.words[TBL_W_WHY_RIGHT]=q.target?TBL_WHY_HELD:TBL_WHY_OFF;
   r.words[TBL_W_SOURCE]=(uint16_t)(TBL_SOURCE_USB|TBL_ANSWER_NONE<<8);
  }else if(q.op!=TBQ_OP_READ_PAGE){   /* hold: the reply TMG19 gives while a 10 s hold runs with 6 s left */
   r.op=q.op;r.valid=TBH_VALID;r.words[TBH_W_ACTIVE]=1;r.words[TBH_W_LEFT_PERIODS]=12;r.words[TBH_W_SKIPS_LEFT]=r.words[TBH_W_SKIPS_RIGHT]=8;r.words[TBH_W_CAP]=TBH_CAP_PERIODS;
  }else for(unsigned i=0;i<TBA_WORDS;i++){uint16_t reg=tba_regs[q.page][i];if(reg==TBA_NONE||(rightDead&&q.chip==1))continue;r.words[i]=PreviewWord(q.chip,reg,holding);r.valid|=(uint8_t)(1u<<i);}
  tba_encode(raw,&r);tba_carrier(wire,raw,true);
  [weak consume:@{@"eventType":@"messageReceived",@"message":@{@"deviceId":peer,@"businessId":@15,@"payload":[NSData dataWithBytes:wire length:74]}}];return YES;
 }];weak=link;
 TIOBatteryUI *c=[[TIOBatteryUI alloc]initWithStyle:UITableViewStyleInsetGrouped];c.link=link;c.showRaw=!holding&&!limit;c.fixedTime=@"12:00:00";
 /* The preview's own setting, in a suite it clears, so a screenshot never depends on what the device has stored. */
 if(limit){NSUserDefaults *d=[[NSUserDefaults alloc]initWithSuiteName:@"org.turboio.addon.battery.preview"];[d removeObjectForKey:@"chargeLimitShown"];[d removeObjectForKey:@"chargeLimitReportFull"];c.setting=[[TIOChargeLimitSetting alloc]initWithDefaults:d];c.setting.shown=80;}   /* the owner chose 80 */
 if([fixture isEqual:@"recording"]){   /* the log recording, one sample taken; a long interval keeps the count fixed */
  TIOBatteryRecorder *rec=[[TIOBatteryRecorder alloc]initWithLink:link directory:[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"preview-battery-log"] isDirectory:YES] clock:nil];
  __weak TIOBatteryRecorder *wr=rec;rec.changed=^{[NSNotificationCenter.defaultCenter postNotificationName:TIOBatteryLogChanged object:wr];};
  rec.interval=3600;c.recorder=rec;c.showRaw=NO;[rec startWithCaps:caps];
 }
 if(holding)[link hold:TIOBatteryHoldPeriods[0] done:nil];
 return c;
}
#endif
