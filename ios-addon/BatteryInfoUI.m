#import "BatteryInfoUI.h"
#import "TIOLanguage.h"
#import "ProtocolContext.h"
#import "ExperimentalOTAFlash.h"
#import "ResearchUI.h"
#import "TIODesign.h"
#import "TDPhoneBridge.h"
#include "battery_codec.h"
#include "diagnostics.h"
#include <math.h>

static TIOBatteryLink *Link(void){
 static TIOBatteryLink *link;static dispatch_once_t once;
 dispatch_once(&once,^{link=[[TIOBatteryLink alloc]initWithPeer:^{return TIOProtocolDevice();} allowed:^BOOL{
  id stage=TIOOTAFlashStatus()[@"stage"];return UIApplication.sharedApplication.applicationState==UIApplicationStateActive&&[stage isKindOfClass:NSNumber.class]&&[stage doubleValue]==0;
 } caps:^uint32_t{return TDGlassesCaps();} send:^BOOL(NSData *data){return TIOProtocolSendBusiness(15,data);}];
 [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;[link cancel];}];
 });return link;
}
BOOL TIOBatteryConsume(NSDictionary *e){return [Link() consume:e];}

typedef NS_ENUM(NSInteger,TIOBatteryRow){RowCycles,RowCapacity,RowLevel,RowVoltage,RowCurrent,RowTemp,RowTime,RowVoltRange,RowTempRange,RowRawToggle,RowRaw};
static NSString *const RowNames[]={@"cycles",@"capacity",@"level",@"voltage",@"current",@"temperature",@"time",@"voltage-range",@"temperature-range",@"raw-toggle",@"raw"};
static NSString *const RowText[]={@"battery.row.cycles",@"battery.row.capacity",@"battery.row.level",@"battery.row.voltage",@"battery.row.current",@"battery.row.temperature",@"battery.row.time",@"battery.row.voltageRange",@"battery.row.temperatureRange",@"battery.row.showRaw",@"battery.header.raw"};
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
  default:return nil;
 }
}
/* Every word of one side in hex, with its register; a dash for a word that was not read. */
static NSString *RawText(const TIOBatterySide *s){
 NSMutableArray *lines=[NSMutableArray new];
 for(unsigned r=0;r<TIOBatRegCount;r++){uint16_t w;unsigned reg=tba_regs[r/TBA_WORDS][r%TBA_WORDS];
  [lines addObject:TIOBatteryWord(s,(TIOBatteryReg)r,&w)?[NSString stringWithFormat:@"%03X %@ 0x%04X",reg,TIOBatteryRegName((TIOBatteryReg)r),w]:[NSString stringWithFormat:@"%03X %@ —",reg,TIOBatteryRegName((TIOBatteryReg)r)]];}
 return [lines componentsJoinedByString:@"\n"];
}

@interface TIOBatteryUI:UITableViewController
@property(nonatomic,strong) TIOBatteryLink *link;
@property(nonatomic) BOOL showRaw;
@property(nonatomic,copy) NSArray<NSDictionary *> *layout; /* sections: side (0 left, 1 right, 2 both, 3 raw), rows, header, footer */
@end
@implementation TIOBatteryUI
- (void)viewDidLoad{
 [super viewDidLoad];self.title=TIOText(@"hub.row.glassesBattery");TIOStyleResearchTable(self);self.tableView.rowHeight=UITableViewAutomaticDimension;self.tableView.estimatedRowHeight=48;
 if(!self.link)self.link=Link();
 UIRefreshControl *pull=[UIRefreshControl new];[pull addTarget:self action:@selector(pulled:) forControlEvents:UIControlEventValueChanged];self.refreshControl=pull;
 [self rebuild];
}
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];[self refresh];}
- (void)viewWillDisappear:(BOOL)animated{[super viewWillDisappear:animated];[self.link cancel];}
- (void)pulled:(UIRefreshControl *)control{[control endRefreshing];[self refresh];}
/* Read on open and on pull to refresh only; nothing polls. */
- (void)refresh{__weak typeof(self) w=self;[self.link readAll:^{[w rebuild];}];[self rebuild];}
- (void)rebuild{
 NSMutableArray *layout=[NSMutableArray new];TIOBatteryLink *l=self.link;
 if(!l.known&&!l.busy&&(!l.connected||l.unsupported)){
  NSString *why=TIOText(l.connected?@"battery.note.unsupported":@"battery.note.connect");
  [layout addObject:@{@"side":@(-1),@"rows":@[],@"header":TIOText(@"battery.header.unavailable"),@"footer":[NSString stringWithFormat:@"%@\n\n%@",why,TIOText(@"battery.footer.main")]}];
  self.layout=layout;[self.tableView reloadData];return;
 }
 NSArray *sideRows=@[@(RowCycles),@(RowCapacity),@(RowLevel),@(RowVoltage),@(RowCurrent),@(RowTemp),@(RowTime),@(RowVoltRange),@(RowTempRange)];
 for(unsigned chip=0;chip<TBA_CHIPS;chip++){
  TIOBatterySide s=[l side:chip];NSString *header=TIOText(chip?@"battery.header.right":@"battery.header.left");
  NSString *footer=chip==0?(l.note?:@""):@"";
  if(TIOBatterySideUnreadable(&s))[layout addObject:@{@"side":@(chip),@"rows":@[],@"header":header,@"footer":[NSString stringWithFormat:@"%@%@",footer.length?[footer stringByAppendingString:@"\n\n"]:@"",TIOText(@"battery.note.unreadable")]}];
  else [layout addObject:@{@"side":@(chip),@"rows":sideRows,@"header":header,@"footer":footer}];
 }
 TIOBatterySide a=[l side:0],b=[l side:1];
 if(TIOBatterySideHasValues(&a)&&TIOBatterySideHasValues(&b))[layout addObject:@{@"side":@2,@"rows":@[@(RowLevel),@(RowCapacity)],@"header":TIOText(@"battery.header.both"),@"footer":TIOText(@"battery.footer.both")}];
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
 NSString *prefix=side==0?@"left":side==1?@"right":side==2?@"both":@"raw";
 c.accessibilityIdentifier=[NSString stringWithFormat:@"battery-%@-%@",prefix,RowNames[row]];
 if(row==RowRawToggle){
  c.textLabel.text=TIOText(self.showRaw?@"battery.row.hideRaw":@"battery.row.showRaw");c.textLabel.textColor=TIODesignColor(TIODesignColorAccent);
  c.accessibilityTraits|=UIAccessibilityTraitButton;c.selectionStyle=UITableViewCellSelectionStyleDefault;return c;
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
 [t deselectRowAtIndexPath:p animated:YES];
 if([self.layout[p.section][@"rows"][p.row] integerValue]==RowRawToggle){self.showRaw=!self.showRaw;[self rebuild];}
}
@end
UIViewController *TIOBatteryController(void){return [[TIOBatteryUI alloc]initWithStyle:UITableViewStyleInsetGrouped];}

#if TIO_UI_PREVIEW
/* Canned glasses for the preview gate: a chip model answers through the real codec. Left: 80.5 %, 3.98 V, -12.5 mA,
 * 25.5 C, FullCapNom 118.5 mAh, 152.25 cycles. Right: slightly weaker, or no register at all. */
static uint16_t PreviewWord(unsigned chip,uint16_t reg){
 switch(reg){
  case 0x006:return chip?0x5000:0x5080;            /* RepSOC 80.0 / 80.5 % */
  case 0x01a:return chip?0xc6c0:0xc700;            /* VCell 3.975 / 3.980 V */
  case 0x01c:return chip?(uint16_t)-150:(uint16_t)-160;   /* Current -11.7 / -12.5 mA */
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
 BOOL rightDead=[fixture isEqual:@"right-unreadable"];uint32_t caps=[fixture isEqual:@"unsupported"]?TD_CAPS_TMG13:TD_CAPS_TMG18;
 __block __weak TIOBatteryLink *weak=nil;NSString *peer=@"preview-battery";
 TIOBatteryLink *link=[[TIOBatteryLink alloc]initWithPeer:^{return peer;} allowed:^BOOL{return YES;} caps:^uint32_t{return caps;} send:^BOOL(NSData *data){
  uint8_t raw[32],wire[74];TBQCommand q;if(!tba_uncarrier(data.bytes,data.length,raw,false)||!tbq_decode(raw,32,&q))return NO;
  TBAReply r={.request=(uint16_t)q.request,.result=TBA_R_OK,.chip=q.chip,.page=q.page};
  for(unsigned i=0;i<TBA_WORDS;i++){uint16_t reg=tba_regs[q.page][i];if(reg==TBA_NONE||(rightDead&&q.chip==1))continue;r.words[i]=PreviewWord(q.chip,reg);r.valid|=(uint8_t)(1u<<i);}
  tba_encode(raw,&r);tba_carrier(wire,raw,true);
  [weak consume:@{@"eventType":@"messageReceived",@"message":@{@"deviceId":peer,@"businessId":@15,@"payload":[NSData dataWithBytes:wire length:74]}}];return YES;
 }];weak=link;
 TIOBatteryUI *c=[[TIOBatteryUI alloc]initWithStyle:UITableViewStyleInsetGrouped];c.link=link;c.showRaw=YES;return c;
}
#endif
