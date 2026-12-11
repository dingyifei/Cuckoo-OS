#import "BatteryInfoUI.h"
#import "TIOLanguage.h"
#import "ProtocolContext.h"
#import "ExperimentalOTAFlash.h"
#import "ResearchUI.h"
#import "TIODesign.h"
#import "TIOKit.h"
#import "TIOConfirm.h"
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
/* A readout started by one of the battery pages began or ended: the others on the stack show it too. */
static NSString *const TIOBatteryReadChanged=@"TIOBatteryReadChanged";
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
NSString *const TIOChargeLimitDidChangeNotification=@"TIOChargeLimitChanged";
static NSString *ArmedPeer;   /* the peer whose glasses answered the current setting */
/* The chosen setting has not reached the glasses connected now: an attempt failed or was given up, or they answered with
   another target. The limit row says Not saved, and the phone tries again (ArmLater, and at each readout or log sample). */
static BOOL LimitPending;
/* Why the last set of the chosen level did not reach the glasses, shown under the Charge limit row while it says Not saved.
   Every set (a change, its Retry, a re-arm) replaces it and every OK reply clears it, so it is never a reason left from an
   older attempt. */
static NSString *LimitNote;
static unsigned SlowRetries,Resyncs;static NSDate *ResyncAt;
static void Changed(void){[NSNotificationCenter.defaultCenter postNotificationName:TIOChargeLimitDidChangeNotification object:nil];}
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
   if(!query&&!full)LimitNote=ok||link.busy?nil:link.note;   /* busy: the note is another request's, not this one's */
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
  /* Nothing is sent without the capability bits, so an older attempt's reason is not this one's. */
  if(!TDGlassesCapsRefresh()){LimitNote=nil;ArmLater();return;}
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,4*NSEC_PER_SEC),dispatch_get_main_queue(),^{
   if(mine!=ArmEpoch||![TIOProtocolDevice() isEqual:peer])return;
   if(!Link().caps){LimitNote=nil;ArmLater();return;}   /* no capability sample yet: try again later, visibly */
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
 /* Either way an earlier attempt's reason no longer applies: the glasses answered, with the setting or with another one. */
 if(![setting differsFromReply:words]){if(LimitPending||Resyncs||LimitNote){LimitPending=NO;Resyncs=0;LimitNote=nil;Changed();}return;}
 LimitPending=YES;LimitNote=nil;ArmedPeer=nil;Changed();
 if(Resyncs>=3||(ResyncAt&&-[ResyncAt timeIntervalSinceNow]<30))return;
 Resyncs++;ResyncAt=[NSDate date];Arm(0);
}
/* C37: the Home card's levels after a connection (TIOBatteryLevelsScheduler, TIOBatteryLink readLevels: page 0 of each
   chip, two READ_PAGE frames, nothing else). Started when glasses connect (a new id, or the link coming up again for
   the same one, whose last readout is then forgotten) and on each return to the app; it sends only while no readout of
   these glasses is known. */
static TIOBatteryLevelsScheduler *Levels(void){
 static TIOBatteryLevelsScheduler *levels;static dispatch_once_t once;
 dispatch_once(&once,^{levels=[[TIOBatteryLevelsScheduler alloc]initWithLink:Link() recording:^BOOL{return Recorder().recording;}
  after:^(NSTimeInterval t,dispatch_block_t b){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(t*NSEC_PER_SEC)),dispatch_get_main_queue(),b);} done:^{Changed();}];});
 return levels;
}
void TIOChargeLimitStart(void){
 NSCAssert(NSThread.isMainThread,@"main only");static dispatch_once_t once;
 dispatch_once(&once,^{
  __block NSString *last=[TIOProtocolDevice() copy];
  [NSNotificationCenter.defaultCenter addObserverForName:TIOProtocolDeviceDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
   (void)n;NSString *peer=[TIOProtocolDevice() copy];if([peer isEqual:last]||(!peer.length&&!last.length))return;
   last=peer;ArmedPeer=nil;SlowRetries=0;Resyncs=0;ResyncAt=nil;Arm(5);   /* a new connection: the glasses may have restarted, so the setting is sent again */
   [Levels() start:3 tries:3];
  }];
  /* The link going down and up again keeps the device id: the readout from before is not these glasses' state now. */
  __block TIOProtocolLink linkWas=TIOProtocolLinkState();
  [NSNotificationCenter.defaultCenter addObserverForName:TIOProtocolLinkDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
   (void)n;TIOProtocolLink now=TIOProtocolLinkState();if(now==linkWas)return;linkWas=now;
   [Link() forgetReadout];Changed();if(now==TIOProtocolLinkUp)[Levels() start:3 tries:3];
  }];
  Link().limitAnswered=^(const uint16_t *words){LimitAnswered(words);};
  /* Charge safety: the glasses turn the limit off on any request that fails their gate, a READ_PAGE included (a levels
     read, a log sample, a readout). The link has dropped its last LIMIT reply, so no page says Saved or Held; the
     chosen limit is marked Not saved and sent again. A refused set is already tried again by LimitSend (ArmLater); any
     other refused request (a page, a hold, a log QUERY) re-arms here. Nothing before a level is chosen. */
  Link().refused=^(uint8_t op,uint8_t flags){
   if(!Setting().chosen)return;
   ArmedPeer=nil;LimitPending=YES;LimitNote=Link().note;Changed();
   if(op==TBQ_OP_LIMIT&&!(flags&TBL_F_QUERY))return;
   Arm(2);
  };
  /* The link sends only while the app is in front: a connection made in the background is armed on the way back. */
  [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
   (void)n;NSString *peer=TIOProtocolDevice();if(peer.length&&![ArmedPeer isEqual:peer])Arm(2);
   if(peer.length)[Levels() start:1 tries:3];
  }];
  if(last.length){Arm(5);[Levels() start:3 tries:3];}
 });
}
/* A change made on a page (a level chosen, its Retry, the report switch) and the re-send after each page readout: LimitSend,
   and a change that did not reach the glasses is tried again (ArmLater). While a chosen setting is on its way its row says
   Sending…, and why the glasses did not take it shows under that row. done gets the note to show by the control (nil when
   the glasses answered OK, or when the link was busy with another request, whose note is not this one's). */
static BOOL LimitSending;
static void LimitChange(TIOBatteryLink *link,TIOBatteryRecorder *recorder,TIOChargeLimitSetting *setting,int full,void(^done)(NSString *note)){
 BOOL set=!full&&setting.chosen;if(set){LimitSending=YES;Changed();}
 LimitSend(link,recorder,setting,full,^(BOOL ok){
  NSString *note=ok||link.busy?nil:link.note;
  if(set)LimitSending=NO;
  if(!ok&&setting.chosen&&setting==Setting())ArmLater();
  if(done)done(note);
  if(set)Changed();
 });
}

typedef NS_ENUM(NSInteger,TIOBatteryRow){RowCycles,RowCapacity,RowLevel,RowVoltage,RowCurrent,RowTemp,RowTime,RowVoltRange,RowTempRange,RowRawToggle,RowRaw,
 /* TMG19 measurement rows (pages 4 and 5) and the hold section */
 RowAvgCurrent,RowParEn,RowBlockDis,RowChgWdt,RowChargeFet,RowBlockChg,RowHoldStatus,RowHoldEnded,RowHold10s,RowHold60s,RowHold10m,RowHoldRelease,
 /* C29: the battery log */
 RowLogRecord,RowLogStatus,RowLogShare,
 /* C30: the charge limit */
 RowLimitTarget,RowLimitReport,RowLimitStatus,RowLimitSides,RowLimitCharger,RowLimitFull,
 /* The Battery page: the Health table's column names and its rows, and the row that opens All readings */
 RowHealthSides,RowHealthCapacity,RowHealthCycles,RowHealthTemp,RowHealthVoltage,RowReadings};
static NSString *const RowNames[]={@"cycles",@"capacity",@"level",@"voltage",@"current",@"temperature",@"time",@"voltage-range",@"temperature-range",@"raw-toggle",@"raw",
 @"avg-current",@"par-en",@"block-dis",@"chg-wdt",@"charge-fet",@"block-chg",@"hold-status",@"hold-ended",@"hold-10s",@"hold-60s",@"hold-10m",@"hold-release",@"log-record",@"log-status",@"log-share",
 @"target",@"report",@"status",@"sides",@"charger",@"full",@"sides",@"capacity",@"cycles",@"temperature",@"voltage",@"readings"};
static NSString *const RowText[]={@"battery.row.cycles",@"battery.row.capacity",@"battery.row.level",@"battery.row.voltage",@"battery.row.current",@"battery.row.temperature",@"battery.row.time",@"battery.row.voltageRange",@"battery.row.temperatureRange",@"battery.row.showRaw",@"battery.header.raw",
 @"battery.row.avgCurrent",@"battery.row.parEn",@"battery.row.blockDis",@"battery.row.chgWdt",@"battery.row.chargeFet",@"battery.row.blockChg",@"battery.row.holdStatus",@"battery.row.holdEnded",@"battery.row.hold10s",@"battery.row.hold60s",@"battery.row.hold10m",@"battery.row.holdRelease",@"battery.row.logRecord",@"battery.row.logStatus",@"battery.row.logShare",
 @"battery.row.limitTarget",@"battery.row.limitReport",@"battery.row.limitStatus",@"battery.row.limitSides",@"battery.row.limitCharger",@"battery.row.limitFull",
 @"battery.header.health",@"battery.row.capacity",@"battery.row.cycles",@"battery.row.temperature",@"battery.row.voltage",@"battery.row.readings"};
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
/* The Health table's short form of the same readings: capacity as a share of the label, whole cycles, voltage to 10 mV. */
static NSString *HealthValue(const TIOBatterySide *s,TIOBatteryRow row){
 uint16_t w;
 switch(row){
  case RowHealthCapacity:return TIOBatteryWord(s,TIOBatFullCapNom,&w)?Fmt(@"battery.value.percent",Num(100*TIOBatteryMah(w)/TIOBatteryLabelMah,0)):nil;
  case RowHealthCycles:
   if(TIOBatteryWord(s,TIOBatCycles,&w))return Num(floor(TIOBatteryCycles(w)),0);
   if(TIOBatteryWord(s,TIOBatNCycles,&w))return Num(TIOBatteryNvCycles(w),0);
   return nil;
  case RowHealthTemp:return SideValue(s,RowTemp);
  case RowHealthVoltage:return TIOBatteryWord(s,TIOBatVCell,&w)?Fmt(@"battery.value.volts",Num(TIOBatteryMillivolts(w)/1000,2)):nil;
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
/* The tone of LimitStatusNow's line on the Battery page's pill: held or charging as asked is fine, off the charger is
   neutral, and a limit the glasses cannot apply now is a warning. Mirrors LimitStatusNow's order. */
static TIODesignStatus LimitTone(TIOBatteryLink *l){
 if(![l limitWord:TBL_W_TARGET])return TIODesignStatusNeutral;   /* off: they charge to full, as stock does */
 unsigned flags=[l limitWord:TBL_W_FLAGS],held=[l limitWord:TBL_W_HELD],wl=[l limitWord:TBL_W_WHY_LEFT],wr=[l limitWord:TBL_W_WHY_RIGHT];
 if(flags&2||(held&3)==3)return TIODesignStatusOk;
 if(wl==TBL_WHY_NO_SOURCE&&wr==TBL_WHY_NO_SOURCE)return TIODesignStatusNeutral;
 return wl==TBL_WHY_CHARGING||wr==TBL_WHY_CHARGING||held?TIODesignStatusOk:TIODesignStatusWarn;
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

/* A status line with "Last levels the glasses read" after it when the levels shown are LIMIT words the glasses did not
   just read (TIOBatteryShownLevels oldWords). */
static NSString *WithLevelAge(NSString *line,TIOBatteryLevels v){
 if(!v.oldWords)return line;NSString *age=TIOText(@"battery.gauge.lastRead");
 return line.length?[NSString stringWithFormat:@"%@ · %@",line,age]:age;
}
void TIOBatteryCachedState(NSInteger *left,NSInteger *right,NSString **line){
 TIOBatteryLink *l=Link();TIOBatteryLevels v=TIOBatteryCardLevels(l);
 if(left)*left=v.level[0];if(right)*right=v.level[1];
 /* Off on the glasses: they charge as stock does and report no charger, so there is no state worth a line. */
 if(line)*line=WithLevelAge(l.limitKnown&&[l limitWord:TBL_W_TARGET]?LimitStatusNow(l):nil,v);
}

/* Where the chosen limit is: Sending… while a change is on its way, Not saved while it has not reached the glasses
   connected now (the phone also tries again by itself), Saved on the glasses once their reply carries it; nothing before a
   level is chosen, since nothing is stored on the glasses then. */
static TIOKitSaveState LimitSaveState(TIOBatteryLink *l,TIOChargeLimitSetting *setting){
 if(LimitSending)return TIOKitSaveSending;
 if(!setting.chosen)return TIOKitSaveNone;
 if(LimitPending)return TIOKitSaveFailed;
 if(!l.limitKnown)return TIOKitSaveNone;
 uint16_t words[TBA_WORDS];for(unsigned i=0;i<TBA_WORDS;i++)words[i]=[l limitWord:i];
 return [setting differsFromReply:words]?TIOKitSaveNone:TIOKitSaveSaved;
}
/* A feature these glasses lack says why: older firmware once their capability bits are known, else not read yet. */
static NSString *Missing(TIOBatteryLink *l){return l.caps?TIOKitUnavailableReason(TIOKitUnavailableNeedsFirmware):TIOText(@"battery.limit.notRead");}
/* Glasses without the limit say why; before their capability bits are known there is nothing to choose from yet. */
static NSString *LimitUnavailable(TIOBatteryLink *l){return l.limitSupported?nil:Missing(l);}
/* The levels, one row each, the current one marked; choosing one stores it and sends it as the list used to. */
static UIViewController *LimitChoicePage(NSString *title,TIOBatteryLink *link,TIOBatteryRecorder *recorder,TIOChargeLimitSetting *setting){
 NSMutableArray<TIOKitChoice *> *choices=[NSMutableArray new];NSInteger current=-1;
 for(unsigned i=0;i<TIOBatteryLimitChoiceCount;i++){unsigned shown=TIOBatteryLimitChoices[i];[choices addObject:[TIOKitChoice choiceWithTitle:LimitChoice(shown) detail:nil]];if(shown==setting.shown)current=(NSInteger)i;}
 TIOKitChoiceModel *model=[[TIOKitChoiceModel alloc]initWithChoices:choices current:current];
 return [[TIOKitChoiceController alloc]initWithTitle:title model:model footer:TIOText(@"battery.limit.choiceFooter") chose:^(NSInteger index){
  if(index<0||index>=TIOBatteryLimitChoiceCount)return;
  setting.shown=TIOBatteryLimitChoices[index];ArmedPeer=nil;LimitChange(link,recorder,setting,0,nil);
 }];
}
/* The Glasses page's Charge limit row: the same setting, list and save state as the Battery page's. */
NSString *TIOChargeLimitValue(void){unsigned shown=Setting().shown;return shown==TIOBatteryLimitOff?TIOText(@"battery.value.off"):Fmt(@"battery.value.percent",Num(shown,0));}
/* The same guard as the Battery page's: with no glasses that page has no limit row, and before their capability bits are
   known its row says Not read yet. */
NSString *TIOChargeLimitUnavailableReason(void){TIOBatteryLink *l=Link();return l.connected?LimitUnavailable(l):TIOKitUnavailableReason(TIOKitUnavailableNotConnected);}
TIOKitSaveState TIOChargeLimitSaveState(void){return LimitSaveState(Link(),Setting());}
NSString *TIOChargeLimitNote(void){return LimitNote;}
void TIOChargeLimitRetry(void){ArmedPeer=nil;LimitChange(Link(),Recorder(),Setting(),0,nil);}
UIViewController *TIOChargeLimitChoiceController(void){return LimitChoicePage(TIOText(@"hub.row.chargeLimit"),Link(),Recorder(),Setting());}
/* The (i) of the Battery and All readings pages: what the limit does, what the readings mean, and the Both sides figures. */
static NSString *InfoBody(void){
 NSMutableArray *parts=[NSMutableArray new];
 for(NSArray *topic in @[@[@"battery.header.limit",@"battery.footer.limit"],@[@"battery.header.health",@"battery.footer.main"],@[@"battery.header.both",@"battery.footer.both"]])
  [parts addObject:[NSString stringWithFormat:@"%@\n%@",TIOText(topic[0]),TIOText(topic[1])]];
 return [parts componentsJoinedByString:@"\n\n"];
}
/* A readout started by a battery page: reading, or why it stopped (nil after a complete one). One for all the pages, which
   share the link. */
static BOOL Reading;static NSString *ReadNote;

/* Three pages on the one link: the Battery page (gauges, the charge limit, the Health table), All readings (every reading
   of both sides) and Developer › Battery lab (the chip flags, the limit's details and report switch, the hold measurement,
   the battery log and the raw values, as the Battery page had them). */
typedef NS_ENUM(NSInteger,TIOBatteryPage){TIOBatteryPageMain,TIOBatteryPageReadings,TIOBatteryPageLab};
/* A page leaving the screen ends the readout it started, unless the battery log records (its samples read on). All readings
   only shows what the page under it read, and leaves the link as it is. */
static void LeaveScreen(TIOBatteryPage kind,TIOBatteryLink *link,TIOBatteryRecorder *recorder){if(kind!=TIOBatteryPageReadings&&!recorder.recording)[link cancel];}
/* A hidden, empty view in a page a battery page pushed: left runs when that page's view leaves the window. */
@interface TIOBatteryLeaveWatch:UIView
@property(nonatomic,copy) void(^left)(void);
@end
@implementation TIOBatteryLeaveWatch{BOOL _shown;}
- (instancetype)init{if((self=[super initWithFrame:CGRectZero])){self.hidden=YES;self.userInteractionEnabled=NO;self.isAccessibilityElement=NO;}return self;}
- (void)didMoveToWindow{[super didMoveToWindow];if(self.window){_shown=YES;return;}if(_shown&&self.left)self.left();}
@end
@interface TIOBatteryUI:UITableViewController
@property(nonatomic) TIOBatteryPage kind;
@property(nonatomic,strong) TIOBatteryLink *link;
@property(nonatomic) BOOL showRaw;
@property(nonatomic,copy) NSArray<NSDictionary *> *layout; /* sections: side (0 left, 1 right, 2 both, 3 raw, 4 hold, 5 log, 6 limit, 7 health, 8 readings), rows, header, footer */
@property(nonatomic,copy) NSString *fixedTime;   /* preview: a fixed "read at" time, so screenshots do not change */
@property(nonatomic,strong) TIOBatteryRecorder *recorder;
@property(nonatomic,strong) id logObserver,limitObserver,readObserver;
@property(nonatomic,strong) TIOChargeLimitSetting *setting;
@property(nonatomic,strong) TIOAppPresence *presence;
@property(nonatomic,strong) UIView *top;          /* the Battery page: gauges and the status line, or why there is no readout */
@property(nonatomic,weak) UIViewController *child;   /* a page this one pushed (the level list, All readings) */
@property(nonatomic) BOOL covered;                /* under that page: the link is kept as it is, and nothing is read on return */
@property(nonatomic) BOOL readOnReturn;           /* a real background ended the readout while covered: read again on return */
@property(nonatomic) BOOL fullSending;            /* Charge to full this time (or its cancel) is on its way */
@property(nonatomic,copy) NSString *fullNote,*holdNote;   /* why the last full charge or hold request did not work, shown by its control */
@end
@implementation TIOBatteryUI
- (void)viewDidLoad{
 [super viewDidLoad];
 self.title=TIOText(self.kind==TIOBatteryPageLab?@"hub.row.batteryLab":self.kind==TIOBatteryPageReadings?@"battery.row.readings":@"battery.title");
 TIOStyleResearchTable(self);self.tableView.rowHeight=UITableViewAutomaticDimension;self.tableView.estimatedRowHeight=48;
 if(!self.link)self.link=Link();
 if(!self.recorder)self.recorder=Recorder();
 if(!self.setting)self.setting=Setting();
 if(self.kind!=TIOBatteryPageLab)TIOAttachInfo(self,TIOText(@"battery.info.title"),InfoBody());
 __weak typeof(self) weak=self;
 self.logObserver=[NSNotificationCenter.defaultCenter addObserverForName:TIOBatteryLogChanged object:self.recorder queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;[weak rebuild];}];
 self.limitObserver=[NSNotificationCenter.defaultCenter addObserverForName:TIOChargeLimitDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;[weak rebuild];}];
 self.readObserver=[NSNotificationCenter.defaultCenter addObserverForName:TIOBatteryReadChanged object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;[weak rebuild];}];
 UIRefreshControl *pull=[UIRefreshControl new];[pull addTarget:self action:@selector(pulled:) forControlEvents:UIControlEventValueChanged];self.refreshControl=pull;
 /* A real background cancels the readout (Link): back in front with this page on screen, it reads again by itself; under a
    page of its own it stays covered (the leave watch in push: relies on that) and reads again when that page is popped. */
 self.presence=[[TIOAppPresence alloc]initWithCenter:NSNotificationCenter.defaultCenter left:^{typeof(self) s=weak;if(s.covered)s.readOnReturn=YES;} back:^{typeof(self) s=weak;if(s.isViewLoaded&&s.view.window)[s refresh];}];
 [self rebuild];
}
/* Read on open and on pull to refresh. All readings shows what the Battery page under it read, and reads only when pulled.
   Under a page of its own (the level list, All readings) a page keeps the link as it is and does not read again on return. */
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];BOOL again=self.readOnReturn;self.readOnReturn=NO;
 if(self.covered){self.covered=NO;if(!again){[self rebuild];return;}}if(self.kind!=TIOBatteryPageReadings)[self refresh];else [self rebuild];}
- (void)viewWillDisappear:(BOOL)animated{
 [super viewWillDisappear:animated];
 if(self.child&&self.navigationController.topViewController==self.child&&!self.isMovingFromParentViewController){self.covered=YES;return;}
 LeaveScreen(self.kind,self.link,self.recorder);
}
- (void)viewDidLayoutSubviews{[super viewDidLayoutSubviews];[self fitHeader];}
- (void)dealloc{for(id o in @[_logObserver?:NSNull.null,_limitObserver?:NSNull.null,_readObserver?:NSNull.null])if(o!=NSNull.null)[NSNotificationCenter.defaultCenter removeObserver:o];}
- (void)pulled:(UIRefreshControl *)control{[control endRefreshing];[self refresh];}
/* Read on open and on pull to refresh, and every few seconds while the log records (the samples refresh the page). */
- (void)refresh{
 if(self.recorder.recording){[self rebuild];return;}__weak typeof(self) w=self;
 /* After the readout, glasses with the limit get the setting again, which also brings back their limit status. */
 Reading=YES;ReadNote=nil;
 [self.link readAll:^{typeof(self) s=w;Reading=NO;if(!s)return;ReadNote=s.link.note;if(s.link.limitSupported)[s sendLimit:0];
  [NSNotificationCenter.defaultCenter postNotificationName:TIOBatteryReadChanged object:nil];[s rebuild];}];[self rebuild];
}
/* A change made on the page that did not reach the glasses is tried again (ArmLater), and its row says Not saved. */
- (void)sendLimit:(int)full{__weak typeof(self) w=self;if(full)self.fullSending=YES;
 LimitChange(self.link,self.recorder,self.setting,full,^(NSString *note){typeof(self) s=w;if(full){s.fullSending=NO;s.fullNote=note;}[s rebuild];});}
- (void)fitHeader{
 UIView *header=self.tableView.tableHeaderView;CGFloat width=self.tableView.bounds.size.width;if(!header||width<=0)return;
 CGSize size=[header systemLayoutSizeFittingSize:CGSizeMake(width,UILayoutFittingCompressedSize.height) withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
 if(fabs(header.frame.size.height-size.height)>.5||fabs(header.frame.size.width-width)>.5){header.frame=CGRectMake(0,0,width,size.height);self.tableView.tableHeaderView=header;}
}
- (BOOL)unavailable{TIOBatteryLink *l=self.link;return !l.known&&!l.busy&&(!l.connected||l.unsupported);}
/* What the last readout did, under the readings: reading, why it stopped, or when it ended (pull: and how to read again). */
- (NSString *)readLine:(BOOL)pull{
 if(Reading)return TIOText(@"battery.note.reading");
 if(ReadNote.length)return ReadNote;
 NSDate *at=self.link.readAt;if(!at&&!self.fixedTime)return nil;
 NSString *time=self.fixedTime?:[NSDateFormatter localizedStringFromDate:at dateStyle:NSDateFormatterNoStyle timeStyle:NSDateFormatterMediumStyle];
 return Fmt(pull?@"battery.note.readAtPull":@"battery.note.readAt",time);
}
- (void)rebuild{
 if(self.kind==TIOBatteryPageMain)[self rebuildMain];else [self rebuildDetails];
 [self.tableView reloadData];[self fitHeader];
}
- (BOOL)ax{return UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);}
- (void)traitCollectionDidChange:(UITraitCollection *)previous{
 [super traitCollectionDidChange:previous];BOOL was=previous.preferredContentSizeCategory.length&&UIContentSizeCategoryIsAccessibilityCategory(previous.preferredContentSizeCategory);
 if(self.isViewLoaded&&self.ax!=was)[self rebuild];
}

#pragma mark The Battery page
/* Two gauges and one status line, the charge limit under them, then four health readings of both sides in one table. */
- (void)rebuildMain{
 TIOBatteryLink *l=self.link;
 if([self unavailable]){[self showTop:[self unavailableView]];self.layout=@[];return;}
 [self showTop:[self gaugesView]];
 NSMutableArray *limit=[NSMutableArray arrayWithObject:@(RowLimitTarget)];
 /* A full charge means something only once a level is chosen and set (or while one is in force on the glasses). */
 if(l.limitSupported&&self.setting.chosen&&(self.setting.shown!=TIOBatteryLimitOff||(l.limitKnown&&([l limitWord:TBL_W_FLAGS]&2))))[limit addObject:@(RowLimitFull)];
 NSArray *health=@[@(RowHealthCapacity),@(RowHealthCycles),@(RowHealthTemp),@(RowHealthVoltage)];
 if(!self.ax)health=[@[@(RowHealthSides)] arrayByAddingObjectsFromArray:health];
 self.layout=@[@{@"side":@6,@"rows":limit,@"header":TIOText(@"battery.header.limit"),@"footer":l.limitSupported?TIOText(@"battery.limit.held"):@""},
  @{@"side":@7,@"rows":health,@"header":TIOText(@"battery.header.health"),@"footer":[self readLine:YES]?:@""},
  @{@"side":@8,@"rows":@[@(RowReadings)],@"header":@"",@"footer":@""}];
}
- (void)showTop:(UIView *)view{
 [self.top removeFromSuperview];self.top=view;
 // The inset grouped table puts its groups on its own layout margins; the header takes the same margins.
 UIView *header=[UIView new];header.preservesSuperviewLayoutMargins=YES;header.directionalLayoutMargins=NSDirectionalEdgeInsetsZero;
 view.translatesAutoresizingMaskIntoConstraints=NO;[header addSubview:view];
 [NSLayoutConstraint activateConstraints:@[[view.topAnchor constraintEqualToAnchor:header.topAnchor constant:TIOSpace4],[view.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-TIOSpace2],
  [view.leadingAnchor constraintEqualToAnchor:header.layoutMarginsGuide.leadingAnchor],[view.trailingAnchor constraintEqualToAnchor:header.layoutMarginsGuide.trailingAnchor]]];
 self.tableView.tableHeaderView=header;
}
/* The gauges answer how full each side is; the line under them whether they charge, whenever the glasses have answered
   about the limit (off: they charge to full). Glasses without the limit say nothing about charging that the page can trust
   (the sign of Current is not confirmed), so there is no line for them. A side that did not give any value says so in its
   ring. */
- (UIView *)gaugesView{
 TIOBatteryLink *l=self.link;TIOKitBatteryGauges *gauges=[TIOKitBatteryGauges new];gauges.accessibilityIdentifier=@"battery-gauges";
 TIOBatteryLevels v=TIOBatteryShownLevels(l);NSInteger *level=v.level;NSString *reason[2];
 for(unsigned c=0;c<2;c++)reason[c]=level[c]<0&&v.noValue[c]?TIOText(@"battery.gauge.noValue"):nil;
 gauges.leftPercent=level[0]>=0?level[0]:TIOKitNoBattery;gauges.rightPercent=level[1]>=0?level[1]:TIOKitNoBattery;gauges.leftReason=reason[0];gauges.rightReason=reason[1];
 UIStackView *stack=[[UIStackView alloc]initWithArrangedSubviews:@[gauges]];stack.axis=UILayoutConstraintAxisVertical;stack.alignment=UIStackViewAlignmentCenter;stack.spacing=TIOSpace4;
 [gauges.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active=YES;
 if(l.limitKnown){UIView *pill=TIODesignStatusPill(LimitTone(l),WithLevelAge(LimitStatusNow(l),v));pill.accessibilityIdentifier=@"battery-status";[stack addArrangedSubview:pill];}
 return stack;
}
/* No glasses, or glasses without the readout: the unavailable page every Turbo page shows, and nothing to set or read.
   The cause is the one -unavailable found: no peer, or a capability sample without the readout. Try again reads as
   pulling down does. */
- (UIView *)unavailableView{
 __weak typeof(self) w=self;BOOL firmware=self.link.connected;
 return TIOKitUnavailableView(firmware?TIOKitUnavailableNeedsFirmware:TIOKitUnavailableNotConnected,firmware?TIOGlassesFirmwareOpener(self):^{[w refresh];});
}
/* A Health row: the reading, then the left and right sides' values in two columns that line up down the table. One element
   ("Capacity", "Left 99%, Right 96%"); at accessibility sizes the values go under the title, each with its side. The first
   row names the columns and is not read: every row's value says its sides. */
- (UITableViewCell *)healthCell:(TIOBatteryRow)row{
 UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];TIOStyleResearchCell(c);c.selectionStyle=UITableViewCellSelectionStyleNone;
 BOOL head=row==RowHealthSides,ax=self.ax;NSString *values[2];NSString *const sides[2]={@"kit.battery.leftName",@"kit.battery.rightName"};
 for(unsigned chip=0;chip<2;chip++){TIOBatterySide s=[self.link side:chip];values[chip]=head?TIOText(sides[chip]):HealthValue(&s,row)?:TIOText(@"battery.value.none");}
 UILabel *title=[UILabel new],*left=[UILabel new],*right=[UILabel new];
 for(UILabel *x in @[title,left,right]){x.numberOfLines=0;x.adjustsFontForContentSizeCategory=YES;
  x.font=head?TIODesignFont(TIODesignTextStyleFootnote):x==title?TIODesignFont(TIODesignTextStyleBody):TIODesignMonospacedDigitFont(TIODesignTextStyleBody);
  x.textColor=TIODesignColor(head||(x!=title&&ax)?TIODesignColorLabelSecondary:TIODesignColorLabel);}
 title.text=head?@"":TIOText(RowText[row]);
 left.text=ax?Fmt(@"kit.battery.left",values[0]):values[0];right.text=ax?Fmt(@"kit.battery.right",values[1]):values[1];
 UIStackView *stack=[[UIStackView alloc]initWithArrangedSubviews:@[title,left,right]];stack.spacing=ax?TIOSpace1:TIOSpace3;
 stack.axis=ax?UILayoutConstraintAxisVertical:UILayoutConstraintAxisHorizontal;stack.alignment=ax?UIStackViewAlignmentLeading:UIStackViewAlignmentFirstBaseline;
 stack.translatesAutoresizingMaskIntoConstraints=NO;[c.contentView addSubview:stack];UILayoutGuide *g=c.contentView.layoutMarginsGuide;
 [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:g.topAnchor],[stack.bottomAnchor constraintEqualToAnchor:g.bottomAnchor],
  [stack.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],[stack.trailingAnchor constraintEqualToAnchor:g.trailingAnchor]]];
 if(!ax){for(UILabel *x in @[left,right]){x.textAlignment=NSTextAlignmentRight;[x.widthAnchor constraintEqualToAnchor:g.widthAnchor multiplier:.27].active=YES;}}
 c.isAccessibilityElement=!head;c.accessibilityElementsHidden=head;
 if(!head){c.accessibilityLabel=title.text;c.accessibilityValue=TIOKitSpoken(@[Fmt(@"kit.battery.left",values[0]),Fmt(@"kit.battery.right",values[1])]);c.accessibilityTraits=UIAccessibilityTraitStaticText;}
 c.accessibilityIdentifier=[@"battery-health-" stringByAppendingString:RowNames[row]];
 TIODesignStyleRow(c);return c;
}
/* The level row opens the list; it says where the chosen level is, and why it did not reach the glasses with Retry. */
- (UITableViewCell *)limitCell:(TIOBatteryRow)row{
 UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];TIOBatteryLink *l=self.link;__weak typeof(self) w=self;
 if(row==RowLimitTarget){
  NSString *why=LimitUnavailable(l);
  if(why)TIOKitUnavailableRow(c,TIOText(RowText[row]),why);
  else{TIOKitSaveState state=LimitSaveState(l,self.setting);TIOKitValueRow(c,TIOText(RowText[row]),LimitChoice(self.setting.shown));
   TIOKitRowSetDetail(c,state==TIOKitSaveFailed?LimitNote:nil);
   TIOKitRowSetSaveState(c,state,state==TIOKitSaveFailed?^{typeof(self) s=w;if(!s)return;ArmedPeer=nil;[s sendLimit:0];}:nil);}
 }else{
  BOOL inForce=l.limitKnown&&([l limitWord:TBL_W_FLAGS]&2);
  TIOKitActionRow(c,TIOText(inForce?@"battery.row.limitFullCancel":RowText[row]));TIOKitRowSetDetail(c,self.fullSending?TIOText(@"kit.sending"):self.fullNote);
 }
 c.accessibilityIdentifier=[@"battery-limit-" stringByAppendingString:RowNames[row]];return c;
}

#pragma mark All readings and Battery lab
- (void)rebuildDetails{
 NSMutableArray *layout=[NSMutableArray new];TIOBatteryLink *l=self.link;BOOL lab=self.kind==TIOBatteryPageLab;
 if([self unavailable]){[self showTop:[self unavailableView]];self.layout=@[];return;}
 [self.top removeFromSuperview];self.tableView.tableHeaderView=nil;self.top=nil;
 /* All readings: every reading of each side. Battery lab: the current and, on TMG19, the values the measurement steps read
    (docs/battery-design.md §7). */
 NSArray *sideRows=lab?@[@(RowCurrent)]:@[@(RowCycles),@(RowCapacity),@(RowLevel),@(RowVoltage),@(RowCurrent),@(RowTemp),@(RowTime),@(RowVoltRange),@(RowTempRange)];
 if(lab&&l.holdSupported)sideRows=[sideRows arrayByAddingObjectsFromArray:@[@(RowAvgCurrent),@(RowParEn),@(RowBlockDis),@(RowChgWdt),@(RowChargeFet),@(RowBlockChg)]];
 for(unsigned chip=0;chip<TBA_CHIPS;chip++){
  TIOBatterySide s=[l side:chip];NSString *header=TIOText(chip?@"battery.header.right":@"battery.header.left");
  NSString *footer=chip==0?[self readLine:NO]?:@"":@"";
  if(TIOBatterySideUnreadable(&s))[layout addObject:@{@"side":@(chip),@"rows":@[],@"header":header,@"footer":[NSString stringWithFormat:@"%@%@",footer.length?[footer stringByAppendingString:@"\n\n"]:@"",TIOText(@"battery.note.unreadable")]}];
  else [layout addObject:@{@"side":@(chip),@"rows":sideRows,@"header":header,@"footer":footer}];
 }
 if(!lab){
  TIOBatterySide a=[l side:0],b=[l side:1];
  if(TIOBatterySideHasValues(&a)&&TIOBatterySideHasValues(&b))[layout addObject:@{@"side":@2,@"rows":@[@(RowLevel),@(RowCapacity)],@"header":TIOText(@"battery.header.both"),@"footer":@""}];
  self.layout=layout;return;
 }
 /* The limit's details for the device checks, with the switch that tells the charger the glasses are full. A change's
    result shows over the explanation. */
 if(l.limitSupported){
  NSMutableArray *rows=[@[@(RowLimitReport),@(RowLimitStatus)] mutableCopy];
  if(LimitSides(l))[rows addObject:@(RowLimitSides)];
  if(LimitCharger(l))[rows addObject:@(RowLimitCharger)];
  [layout addObject:@{@"side":@6,@"rows":rows,@"header":TIOText(@"battery.header.limit"),@"footer":[self withNote:LimitNote footer:TIOText(@"battery.footer.limit")]}];
 }
 /* The hold lives only here: glasses without it keep the group, with one greyed row that says why and sends nothing.
    (The limit stays greyed on the Battery page; its details here are for glasses that have it.) */
 if(l.holdSupported)[layout addObject:@{@"side":@4,@"rows":@[@(RowHoldStatus),@(RowHoldEnded),@(RowHold10s),@(RowHold60s),@(RowHold10m),@(RowHoldRelease)],
  @"header":TIOText(@"battery.header.hold"),@"footer":[self withNote:self.holdNote footer:TIOText(@"battery.footer.hold")]}];
 else [layout addObject:@{@"side":@4,@"rows":@[@(RowHoldStatus)],@"header":TIOText(@"battery.header.hold"),@"footer":@""}];
 [layout addObject:@{@"side":@5,@"rows":@[@(RowLogRecord),@(RowLogStatus),@(RowLogShare)],@"header":TIOText(@"battery.header.log"),@"footer":TIOText(@"battery.footer.log")}];
 [layout addObject:@{@"side":@3,@"rows":self.showRaw?@[@(RowRawToggle),@(RowRaw),@(RowRaw)]:@[@(RowRawToggle)],@"header":TIOText(@"battery.header.raw"),@"footer":TIOText(@"battery.footer.main")}];
 self.layout=layout;
}
- (NSString *)withNote:(NSString *)note footer:(NSString *)footer{return note.length?[NSString stringWithFormat:@"%@\n\n%@",note,footer]:footer;}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{(void)t;return (NSInteger)self.layout.count;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{(void)t;return (NSInteger)[self.layout[s][@"rows"] count];}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{(void)t;NSString *h=self.layout[s][@"header"];return h.length?h:nil;}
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
 if(side==7)return [self healthCell:row];
 if(self.kind==TIOBatteryPageMain&&side==6)return [self limitCell:row];
 if(row==RowReadings){UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];TIOKitValueRow(c,TIOText(RowText[row]),nil);c.accessibilityIdentifier=@"battery-readings";return c;}
 if(side==4&&!self.link.holdSupported){
  UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];TIOKitUnavailableRow(c,TIOText(RowText[row]),Missing(self.link));
  c.accessibilityIdentifier=[@"battery-hold-" stringByAppendingString:RowNames[row]];return c;
 }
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
/* The level list and All readings have no hook of their own for when they go: a hidden view in each says when its page leaves
   the window, looked at once that has settled. Back on this page, viewWillAppear has run (covered is NO); still on a stack on
   screen under more pages, nothing yet. Popped together with the page over it (this page may be freed by then) or closed with
   the whole stack (Close), this page has left the screen too, so its readout ends as it does when the page leaves by itself. */
- (void)push:(UIViewController *)page{
 self.child=page;TIOBatteryLeaveWatch *watch=[TIOBatteryLeaveWatch new];__weak typeof(self) weak=self;
 TIOBatteryPage kind=self.kind;TIOBatteryLink *link=self.link;TIOBatteryRecorder *recorder=self.recorder;
 watch.left=^{dispatch_async(dispatch_get_main_queue(),^{
  typeof(self) s=weak;UINavigationController *nav=s.navigationController;
  if(s&&(!s.covered||(nav.view.window&&[nav.viewControllers containsObject:s])))return;
  s.covered=NO;LeaveScreen(kind,link,recorder);
 });};
 [page.view addSubview:watch];[self.navigationController pushViewController:page animated:YES];
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];TIOBatteryRow row=(TIOBatteryRow)[self.layout[p.section][@"rows"][p.row] integerValue];
 if(row==RowRawToggle){self.showRaw=!self.showRaw;[self rebuild];return;}
 __weak typeof(self) w=self;
 if(row==RowLogShare){[self shareLog];return;}
 if(row==RowLimitTarget){if(self.link.limitSupported)[self push:LimitChoicePage(TIOText(@"battery.row.limitTarget"),self.link,self.recorder,self.setting)];return;}
 if(row==RowLimitFull){BOOL inForce=self.link.limitKnown&&([self.link limitWord:TBL_W_FLAGS]&2);[self sendLimit:inForce?-1:1];[self rebuild];return;}
 if(row==RowReadings){TIOBatteryUI *page=[[TIOBatteryUI alloc]initWithStyle:UITableViewStyleInsetGrouped];page.kind=TIOBatteryPageReadings;
  page.link=self.link;page.recorder=self.recorder;page.setting=self.setting;page.fixedTime=self.fixedTime;[self push:page];return;}
 /* Hold requests wait for a log sample under way, so the two never collide on the one request slot. Their result shows
    over the hold section's explanation. */
 if(row==RowHoldRelease){self.holdNote=nil;[self.recorder whenIdle:^{[w.link releaseHold:^{w.holdNote=w.link.note;[w rebuild];}];[w rebuild];}];return;}
 if(row!=RowHold10s&&row!=RowHold60s&&row!=RowHold10m)return;
 /* A hold changes what the glasses do, so it is asked for once more, with the conditions of the test. */
 uint16_t periods=TIOBatteryHoldPeriods[row==RowHold10s?0:row==RowHold60s?1:2];
 UIAlertController *a=[UIAlertController alertControllerWithTitle:TIOText(@"battery.hold.confirm.title") message:Fmt(@"battery.hold.confirm.message",TIOText(RowText[row])) preferredStyle:UIAlertControllerStyleAlert];
 [a addAction:[UIAlertAction actionWithTitle:TIOText(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
 [a addAction:[UIAlertAction actionWithTitle:TIOText(@"battery.hold.confirm.ok") style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x){(void)x;
  typeof(self) s=w;if(!s)return;s.holdNote=nil;[s.recorder whenIdle:^{[w.link hold:periods done:^{w.holdNote=w.link.note;[w rebuild];}];[w rebuild];}];}]];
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
UIViewController *TIOBatteryLabController(void){TIOBatteryUI *page=[[TIOBatteryUI alloc]initWithStyle:UITableViewStyleInsetGrouped];page.kind=TIOBatteryPageLab;return page;}

#if TIO_UI_PREVIEW
/* Canned glasses for the preview gate: a chip model answers through the real codec. Left: 80.5 %, 3.98 V, -12.5 mA,
 * 25.5 C, FullCapNom 118.5 mAh, 152.25 cycles. Right: slightly weaker, or no register at all. */
static uint16_t PreviewWord(unsigned chip,uint16_t reg,BOOL holding,BOOL limitGlasses){
 switch(reg){
  /* TMG19 pages 4 and 5: parallel mode on, discharge block off, charge watchdog off; charging at about 60 mA, or held */
  case 0x000:return holding?0x0000:0x0020;case 0x00b:return 0x7217;case 0x028:return 0x0048*16*20/25;case 0x02a:return 0x11b2*64/5;
  case 0x061:return 0x00f9;case 0x0a3:return 0x0001;case 0x0af:return 0;case 0x0d9:return holding?0x0080:0;
  case 0x0f1:return holding?0x0002:0x0003;case 0x0fb:return 0xc500;case 0x0db:return 0x0f00;case 0x01d:return holding?(uint16_t)-6:768;
  case 0x1cc:return 0x0420;case 0x1e4:return 0x9801;case 0x1b5:return 0x067d;case 0x1c1:return 0x0100;case 0x0ab:return 0x00c0;
  /* RepSOC 80.0 / 80.5 % (shown 84); the TMG20 glasses hold at 80: 19560 / 19420, the LEVEL words of their reply (shown 80) */
  case 0x006:return limitGlasses?(chip?19420:19560):(chip?0x5000:0x5080);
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
 /* lab, limit-choice: TMG20 glasses holding at 80 % as in limit, on Battery lab or with the level list open over the page.
    limit-off: TMG20 glasses before a level is chosen. unsupported: glasses without the readout; none: no glasses. lab-<x>
    and readings-<x>: Battery lab (raw values open) and All readings with the glasses of fixture <x> (tmg18,
    right-unreadable, none). closed: the Battery page closed with All readings over it (below); closed-background: the same
    after a trip to the background and a pull to refresh in All readings. */
 BOOL labOf=[fixture hasPrefix:@"lab-"],readingsOf=[fixture hasPrefix:@"readings-"];
 NSString *glasses=labOf?[fixture substringFromIndex:4]:readingsOf?[fixture substringFromIndex:9]:fixture;
 BOOL rightDead=[glasses isEqual:@"right-unreadable"];BOOL limit=[@[@"limit",@"lab",@"limit-choice"] containsObject:fixture];
 uint32_t caps=[glasses isEqual:@"unsupported"]?TD_CAPS_TMG13:[glasses isEqual:@"tmg18"]?TD_CAPS_TMG18:limit||[fixture isEqual:@"limit-off"]?TD_CAPS_TMG20:TD_CAPS_TMG19;
 BOOL holding=[fixture isEqual:@"holding"],away=[fixture isEqual:@"closed-background"],slow=away||[fixture isEqual:@"closed"];   /* closed: each page answers a second after it is asked for */
 __block __weak TIOBatteryLink *weak=nil;NSString *peer=[glasses isEqual:@"none"]?@"":@"preview-battery";
 TIOBatteryLink *link=[[TIOBatteryLink alloc]initWithPeer:^{return peer;} allowed:^BOOL{return YES;} caps:^uint32_t{return caps;} send:^BOOL(NSData *data){
  uint8_t raw[32],wire[74];TBQCommand q;if(!tba_uncarrier(data.bytes,data.length,raw,false)||!tbq_decode(raw,32,&q))return NO;
  TBAReply r={.request=(uint16_t)q.request,.result=TBA_R_OK,.chip=q.chip,.page=q.page};
  if(q.op==TBQ_OP_LIMIT){   /* limit: TMG20 holding both sides at 80 % on a charger that has not asked for the level */
   r.op=q.op;r.valid=TBL_VALID;r.words[TBL_W_TARGET]=q.target;r.words[TBL_W_FLAGS]=q.flags&TBL_F_REPORT;r.words[TBL_W_HELD]=(uint16_t)((q.target?3:0)|TBL_ASKED_NEVER<<8);
   r.words[TBL_W_LEVEL_LEFT]=19560;r.words[TBL_W_LEVEL_RIGHT]=19420;r.words[TBL_W_WHY_LEFT]=r.words[TBL_W_WHY_RIGHT]=q.target?TBL_WHY_HELD:TBL_WHY_OFF;
   r.words[TBL_W_SOURCE]=(uint16_t)(TBL_SOURCE_USB|TBL_ANSWER_NONE<<8);
  }else if(q.op!=TBQ_OP_READ_PAGE){   /* hold: the reply TMG19 gives while a 10 s hold runs with 6 s left */
   r.op=q.op;r.valid=TBH_VALID;r.words[TBH_W_ACTIVE]=1;r.words[TBH_W_LEFT_PERIODS]=12;r.words[TBH_W_SKIPS_LEFT]=r.words[TBH_W_SKIPS_RIGHT]=8;r.words[TBH_W_CAP]=TBH_CAP_PERIODS;
  }else for(unsigned i=0;i<TBA_WORDS;i++){uint16_t reg=tba_regs[q.page][i];if(reg==TBA_NONE||(rightDead&&q.chip==1))continue;r.words[i]=PreviewWord(q.chip,reg,holding,caps==TD_CAPS_TMG20);r.valid|=(uint8_t)(1u<<i);}
  tba_encode(raw,&r);tba_carrier(wire,raw,true);
  NSDictionary *reply=@{@"eventType":@"messageReceived",@"message":@{@"deviceId":peer,@"businessId":@15,@"payload":[NSData dataWithBytes:wire length:74]}};
  if(slow)dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{[weak consume:reply];});else [weak consume:reply];return YES;
 }];weak=link;
 TIOBatteryUI *c=[[TIOBatteryUI alloc]initWithStyle:UITableViewStyleInsetGrouped];c.link=link;c.fixedTime=@"12:00:00";
 /* The hold, the log and the lab fixture are Battery lab (the raw values open on lab); readings is All readings. */
 c.kind=[@[@"holding",@"recording",@"lab"] containsObject:fixture]||labOf?TIOBatteryPageLab:[fixture isEqual:@"readings"]||readingsOf?TIOBatteryPageReadings:TIOBatteryPageMain;
 c.showRaw=[fixture isEqual:@"lab"]||labOf;
 /* The preview's own setting, in a suite it clears, so a screenshot never depends on what the device has stored. */
 if(limit||[fixture isEqual:@"limit-off"]){NSUserDefaults *d=[[NSUserDefaults alloc]initWithSuiteName:@"org.turboio.addon.battery.preview"];[d removeObjectForKey:@"chargeLimitShown"];[d removeObjectForKey:@"chargeLimitReportFull"];c.setting=[[TIOChargeLimitSetting alloc]initWithDefaults:d];
  if(limit)c.setting.shown=80;}   /* the owner chose 80; limit-off: nothing chosen yet */
 if([fixture isEqual:@"recording"]){   /* the log recording, one sample taken; a long interval keeps the count fixed */
  TIOBatteryRecorder *rec=[[TIOBatteryRecorder alloc]initWithLink:link directory:[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"preview-battery-log"] isDirectory:YES] clock:nil];
  __weak TIOBatteryRecorder *wr=rec;rec.changed=^{[NSNotificationCenter.defaultCenter postNotificationName:TIOBatteryLogChanged object:wr];};
  rec.interval=3600;c.recorder=rec;[rec startWithCaps:caps];
 }
 if(holding)[link hold:TIOBatteryHoldPeriods[0] done:nil];
 /* All readings shows what the Battery page under it read: the canned glasses are read once here, as that page would. */
 if(c.kind==TIOBatteryPageReadings)[link readAll:nil];
 if(slow){
  /* closed: the Battery page starts reading, All readings is opened from its row, then both are popped at once back to the
     Glasses page under them. That page's line shows what the shared link does then: reading still, or how it stopped. */
  UIViewController *under=[UIViewController new];under.title=TIOText(@"hub.page.glasses");under.view.backgroundColor=TIODesignColor(TIODesignColorBg);
  UILabel *line=[UILabel new];line.accessibilityIdentifier=@"battery-closed-readout";line.isAccessibilityElement=YES;line.numberOfLines=0;line.font=TIODesignFont(TIODesignTextStyleBody);line.adjustsFontForContentSizeCategory=YES;
  line.textColor=TIODesignColor(TIODesignColorLabelSecondary);line.translatesAutoresizingMaskIntoConstraints=NO;[under.view addSubview:line];
  [NSLayoutConstraint activateConstraints:@[[line.leadingAnchor constraintEqualToAnchor:under.view.layoutMarginsGuide.leadingAnchor],[line.trailingAnchor constraintEqualToAnchor:under.view.layoutMarginsGuide.trailingAnchor],
   [line.topAnchor constraintEqualToAnchor:under.view.safeAreaLayoutGuide.topAnchor constant:TIOSpace4]]];
  UINavigationController *hub=TIOCreateTurboHub(under);[hub pushViewController:c animated:NO];__weak TIOBatteryUI *page=c;
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.3*NSEC_PER_SEC)),dispatch_get_main_queue(),^{TIOBatteryUI *p=page;
   for(NSUInteger s=0;s<p.layout.count;s++){NSUInteger r=[p.layout[s][@"rows"] indexOfObject:@(RowReadings)];if(r!=NSNotFound){[p tableView:p.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:(NSInteger)r inSection:(NSInteger)s]];break;}}});
  /* closed-background: with All readings open, the app goes to the background (which ends the readout, as Link's own
     presence does) and comes back, so All readings reads again; then it is pulled to refresh before both pages are popped. */
  if(away)dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.5*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
   [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];[link cancel];
   [NSNotificationCenter.defaultCenter postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
   TIOBatteryUI *readings=(TIOBatteryUI *)page.child;if([readings isKindOfClass:TIOBatteryUI.class])[readings pulled:readings.refreshControl];});
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.9*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[hub popToRootViewControllerAnimated:NO];});
  /* closed-background keeps the Battery page alive after the pop, as a host that still holds it would, so its leave watch
     decides by the page's covered flag and not by the page being gone. */
  TIOBatteryUI *kept=away?c:nil;
  [NSTimer scheduledTimerWithTimeInterval:.1 repeats:YES block:^(NSTimer *t){(void)kept;line.text=link.busy?TIOText(@"battery.note.reading"):link.note?:@"";}];
  return hub;
 }
 if(![fixture isEqual:@"limit-choice"])return c;
 /* The level list as the Charge limit row opens it, over the page that has read the glasses. */
 UINavigationController *hub=TIOCreateTurboHub(c);
 [hub pushViewController:LimitChoicePage(TIOText(@"battery.row.limitTarget"),link,Recorder(),c.setting) animated:NO];
 return hub;
}
#endif
