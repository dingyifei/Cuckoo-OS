/* The phone side of the read-only battery readout (docs/battery-design.md §4, §5): the scaling of every field against
 * the datasheet's units and examples, the capability bit, and the link: eight pages in order through the shared codec
 * (battery_codec.c, byte-identical with the firmware), replies matched to the exact peer, request, chip and page,
 * nothing resent, a refused or missing reply ending the readout, and one side unreadable. The simulated glasses answer
 * with the firmware's own service (battery_service.c) over a scripted chip. */
#import "BatteryInfo.h"
#import "TIOLanguage.h"
#include "battery_codec.h"
#include "../firmware/src/battery-v1/battery_service.h"
#include "diagnostics.h"
#include <assert.h>
#include <math.h>

static BOOL Near(double a,double b){return fabs(a-b)<1e-9;}
static void Scaling(void){
 /* Units (datasheet Table 14 at 20 milliohm): capacity 5.0 uVh / 20 mOhm = 0.25 mAh, percent 1/256 %, voltage 78.125 uV,
  * current 1.5625 uV / 20 mOhm = 78.125 uA signed, temperature 1/256 C signed, time 5.625 s, TimerH 3.2 h. */
 assert(Near(TIOBatteryMah(474),118.5)&&Near(TIOBatteryMah(0x0200),128)&&Near(TIOBatteryMah(0xffff),16383.75));   /* 0x0200: the vendor table's nFullCapNom, 128 mAh */
 assert(Near(TIOBatteryPercent(0x5080),80.5)&&Near(TIOBatteryPercent(0x5f00),95)&&Near(TIOBatteryPercent(0x4bcf),19407/256.0));
 assert(Near(TIOBatteryMillivolts(0xc700),3980)&&Near(TIOBatteryMillivolts(0),0));
 assert(Near(TIOBatteryMilliamps(0xff60),-12.5)&&Near(TIOBatteryMilliamps(0x0040),5)&&Near(TIOBatteryMilliamps(0x8000),-2560));
 assert(Near(TIOBatteryCelsius(0x1980),25.5)&&Near(TIOBatteryCelsius(0xff00),-1)&&Near(TIOBatteryCelsius(0x1900),25));
 assert(Near(TIOBatteryCycles(609),152.25)&&Near(TIOBatteryCycles(4),1));
 assert(TIOBatteryNvCycles((152<<3)|5)==152&&TIOBatteryNvCycles(0)==0);   /* bits 2:0 are nFib, not cycles */
 assert(Near(TIOBatteryHours(160),512)&&Near(TIOBatteryHours(1),3.2));
 assert(isnan(TIOBatterySeconds(0xffff))&&Near(TIOBatterySeconds(640),3600));
 assert(Near(TIOBatteryOhms(4096),1)&&Near(TIOBatteryOhms(0x00a0),0.0390625));
 /* nDesignCap: the vendor table's 0x0345 (DesignCap 13, QScale 5: 20.0 x 10/20 = 10 mAh) is 130 mAh; the datasheet's
  * default 0x2A83 (170 x QScale 3) is 1700 mAh at 10 milliohm, so 850 mAh at 20. */
 assert(Near(TIOBatteryDesignMah(0x0345),130)&&Near(TIOBatteryDesignMah(0x2a83),850));
 /* MaxMin: high byte the maximum, low byte the minimum. */
 double lo,hi;
 assert(TIOBatteryVoltRange(0xd5a0,&lo,&hi)&&Near(lo,3200)&&Near(hi,4260));
 assert(TIOBatteryTempRange(0x2df6,&lo,&hi)&&Near(lo,-10)&&Near(hi,45));
 assert(TIOBatteryCurrRange(0x0af0,&lo,&hi)&&Near(lo,-320)&&Near(hi,200));
 assert(TIOBatteryCurrRange(0xfe80,&lo,&hi)&&Near(lo,-2560)&&Near(hi,-40));
 assert(TIOBatteryVoltRange(0xc8c8,&lo,&hi)&&Near(lo,4000)&&Near(hi,4000));   /* min equal to max is a value */
 /* No value: the reset patterns, and any minimum above its maximum; the outputs are left untouched. */
 lo=hi=7;
 assert(!TIOBatteryVoltRange(0x00ff,&lo,&hi)&&!TIOBatteryTempRange(0x807f,&lo,&hi)&&!TIOBatteryCurrRange(0x807f,&lo,&hi));
 assert(!TIOBatteryVoltRange(0xa0d5,&lo,&hi)&&!TIOBatteryTempRange(0xf62d,&lo,&hi)&&!TIOBatteryCurrRange(0x80ff,&lo,&hi));
 assert(Near(lo,7)&&Near(hi,7));
 assert(!TIOBatteryVoltRange(0x00ff,NULL,NULL)&&TIOBatteryTempRange(0x2df6,NULL,NULL));
 /* The slot enum follows the table: every name maps to its register. */
 static const uint16_t expect[TIOBatRegCount]={0x06,0x1a,0x1c,0x1b,0x05,0x10,0x23,0x17,0x35,0x07,0x11,0x20,0x14,0xbe,0x08,0x09,0x0a,0x1a4,0x1a5,0x1a8,0x1a9,0x1ab,0x1ac,0x1ad,0x1af,0x1b3,0x1c7,0x1d7};
 for(unsigned r=0;r<TIOBatRegCount;r++){assert(tba_regs[r/TBA_WORDS][r%TBA_WORDS]==expect[r]&&TIOBatteryRegName((TIOBatteryReg)r).length);}
 assert(!TIOBatteryRegName(TIOBatRegCount));
}
static void Caps(void){
 assert(TD_CAP_BATTERY_INFO==(1u<<12)&&TD_CAPS_TMG18==(TD_CAPS_TMG13|TD_CAP_BATTERY_INFO));
 assert(TIOBatteryCapsSupported(TD_CAPS_TMG18)&&TIOBatteryCapsSupported(TD_CAP_BATTERY_INFO));
 assert(!TIOBatteryCapsSupported(TD_CAPS_TMG13)&&!TIOBatteryCapsSupported(0));
}

typedef struct {BOOL leftDead,rightDead,blocked,mute,wrongRequest,wrongChip,otherDevice;unsigned commands,reads;TBQCommand last;} Glasses;
static int ChipRead(void *ctx,unsigned chip,uint16_t reg,uint16_t *out){
 Glasses *g=ctx;g->reads++;if((chip==0&&g->leftDead)||(chip==1&&g->rightDead))return -5;*out=(uint16_t)((chip?0x7000:0x3000)|reg);return 0;
}
static NSDictionary *Event(TBAReply r,NSString *peer){
 uint8_t raw[32],wire[74];tba_encode(raw,&r);tba_carrier(wire,raw,true);
 return @{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":peer,@"payload":[NSData dataWithBytes:wire length:74]}};
}
@interface Fixture:NSObject
@property(nonatomic,strong) TIOBatteryLink *link;
@property(nonatomic,copy) NSString *peer;
@property(nonatomic) uint32_t caps;
@property(nonatomic) BOOL allowed;
@property(nonatomic,strong) NSMutableArray<NSData *> *wires;
@property(nonatomic) unsigned done;
@end
@implementation Fixture {@public Glasses g;}
- (instancetype)init{
 if((self=[super init])){
  _peer=@"glasses-18";_caps=TD_CAPS_TMG18;_allowed=YES;_wires=[NSMutableArray new];__weak Fixture *w=self;
  _link=[[TIOBatteryLink alloc]initWithPeer:^{return w.peer;} allowed:^BOOL{return w.allowed;} caps:^uint32_t{return w.caps;} send:^BOOL(NSData *d){
   Fixture *f=w;[f.wires addObject:d];uint8_t raw[32];TBQCommand q;
   assert(d.length==74&&!memcmp((const uint8_t *)d.bytes+6,"TBQ:",4)&&tba_uncarrier(d.bytes,d.length,raw,false)&&tbq_decode(raw,32,&q));
   f->g.commands++;f->g.last=q;if(f->g.mute)return YES;
   TBAReply r;tba_service(&q,!f->g.blocked,ChipRead,&f->g,&r);   /* the firmware's own answer */
   if(f->g.wrongRequest)r.request^=1;if(f->g.wrongChip)r.chip^=1;
   [f.link consume:Event(r,f->g.otherDevice?@"other-glasses":f.peer)];return YES;}];
 }
 return self;
}
- (void(^)(void))cb{__weak Fixture *w=self;return ^{w.done++;};}
@end

static void ReadAll(void){@autoreleasepool{
 Fixture *f=[Fixture new];[f.link readAll:f.cb];
 assert(f.done==1&&!f.link.busy&&f.wires.count==8&&f->g.commands==8&&f->g.reads==56&&f.link.lastResult==TBA_R_OK&&!f.link.note&&f.link.known);
 for(unsigned chip=0;chip<2;chip++){
  TIOBatterySide s=[f.link side:chip];assert(s.have==0x0f&&TIOBatterySideHasValues(&s)&&!TIOBatterySideUnreadable(&s));
  for(unsigned r=0;r<TIOBatRegCount;r++){uint16_t w;assert(TIOBatteryWord(&s,(TIOBatteryReg)r,&w)&&w==(uint16_t)((chip?0x7000:0x3000)|tba_regs[r/TBA_WORDS][r%TBA_WORDS]));}
  assert(!TIOBatteryWord(&s,TIOBatRegCount,NULL));
 }
 /* The order: left pages 0..3, then right 0..3; each request is fresh and its low 16 bits nonzero. */
 for(unsigned i=0;i<8;i++){uint8_t raw[32];TBQCommand q;assert(tba_uncarrier(f.wires[i].bytes,74,raw,false)&&tbq_decode(raw,32,&q)&&q.chip==i/4&&q.page==i%4&&(q.request&0xffff));}
 /* A second readout starts empty and reads everything again. A dead right chip: the firmware ends each page at the
    first failed read and the phone asks only its page 0, so 5 commands and one read on that side. */
 unsigned reads=f->g.reads;f->g.rightDead=YES;[f.link readAll:f.cb];assert(f.done==2&&f.wires.count==13&&f->g.reads==reads+28+1&&f.link.lastResult==TBA_R_OK&&!f.link.note);
 TIOBatterySide r=[f.link side:1],l=[f.link side:0];assert(r.have==0x0f&&TIOBatterySideUnreadable(&r)&&!TIOBatterySideHasValues(&r)&&TIOBatterySideHasValues(&l));
 uint16_t w;assert(!TIOBatteryWord(&r,TIOBatRepSOC,&w));
 {uint8_t raw[32];TBQCommand q;assert(tba_uncarrier(f.wires[12].bytes,74,raw,false)&&tbq_decode(raw,32,&q)&&q.chip==1&&q.page==0);}
 /* A dead left chip: its page 0 only, then all of the right. */
 f->g.rightDead=NO;f->g.leftDead=YES;[f.link readAll:f.cb];assert(f.done==3&&f.wires.count==18);
 l=[f.link side:0];r=[f.link side:1];assert(TIOBatterySideUnreadable(&l)&&r.have==0x0f&&TIOBatterySideHasValues(&r));
 {uint8_t raw[32];TBQCommand q;assert(tba_uncarrier(f.wires[14].bytes,74,raw,false)&&tbq_decode(raw,32,&q)&&q.chip==1&&q.page==0);}
 f->g.leftDead=NO;
 /* Another peer: nothing from these glasses is shown for it. */
 f.peer=@"glasses-other";assert(!f.link.known);TIOBatterySide gone=[f.link side:0];assert(!gone.have);
}}
static void Refusals(void){@autoreleasepool{
 /* Glasses without the readout (a sample without bit 12): nothing is sent. */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG13;assert(f.link.unsupported&&!f.link.supported);[f.link readAll:f.cb];
  assert(f.done==1&&f.wires.count==0&&f.link.lastResult==TIOBatteryResultNotSent&&[f.link.note isEqual:TIOText(@"battery.note.unsupported")]);}
 /* No sample yet (0): tried anyway. */
 {Fixture *f=[Fixture new];f.caps=0;assert(!f.link.unsupported&&!f.link.supported);[f.link readAll:f.cb];assert(f.wires.count==8&&f.link.lastResult==TBA_R_OK);}
 /* Not allowed (flashing, app in background) or no glasses: nothing is sent. */
 {Fixture *f=[Fixture new];f.allowed=NO;[f.link readAll:f.cb];assert(f.done==1&&f.wires.count==0&&[f.link.note isEqual:TIOText(@"battery.note.connect")]);}
 {Fixture *f=[Fixture new];f.peer=@"";assert(!f.link.connected);[f.link readAll:f.cb];assert(f.wires.count==0);}
 /* The glasses refuse (OTA, not bonded): the readout ends at the first page, no value, never resent. */
 {Fixture *f=[Fixture new];f->g.blocked=YES;[f.link readAll:f.cb];
  assert(f.done==1&&f.wires.count==1&&f->g.reads==0&&f.link.lastResult==TBA_R_BLOCKED&&[f.link.note isEqual:TIOText(@"battery.note.blocked")]);
  TIOBatterySide s=[f.link side:0];assert(!s.have);}
 /* Replies for another request, chip or device are not ours: the readout waits and then ends as no reply. */
 for(int k=0;k<3;k++){Fixture *f=[Fixture new];if(k==0)f->g.wrongRequest=YES;else if(k==1)f->g.wrongChip=YES;else f->g.otherDevice=YES;
  [f.link readAll:f.cb];assert(f.link.busy&&f.wires.count==1&&f.done==0);
  NSDate *until=[NSDate dateWithTimeIntervalSinceNow:TIOBatteryReplySeconds+1];while(f.link.busy&&[until timeIntervalSinceNow]>0)[NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.05]];
  assert(!f.link.busy&&f.done==1&&f.wires.count==1&&f.link.lastResult==TIOBatteryResultNoReply&&[f.link.note isEqual:TIOText(@"battery.note.noReply")]);}
 /* A missing reply part way: what was read stays, the rest is not asked for. */
 {Fixture *f=[Fixture new];__block unsigned n=0;__weak Fixture *w=f;
  TIOBatteryLink *link=[[TIOBatteryLink alloc]initWithPeer:^{return w.peer;} allowed:^BOOL{return YES;} caps:^uint32_t{return TD_CAPS_TMG18;} send:^BOOL(NSData *d){
   Fixture *x=w;[x.wires addObject:d];if(++n>2)return YES;uint8_t raw[32];TBQCommand q;assert(tba_uncarrier(d.bytes,74,raw,false)&&tbq_decode(raw,32,&q));
   TBAReply r;tba_service(&q,YES,ChipRead,&x->g,&r);NSDictionary *e=Event(r,x.peer);dispatch_async(dispatch_get_main_queue(),^{[x.link consume:e];});return YES;}];
  f.link=link;[link readAll:f.cb];
  NSDate *until=[NSDate dateWithTimeIntervalSinceNow:TIOBatteryReplySeconds+2];while(link.busy&&[until timeIntervalSinceNow]>0)[NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:.05]];
  TIOBatterySide s=[link side:0];assert(!link.busy&&f.done==1&&f.wires.count==3&&s.have==0x03&&link.lastResult==TIOBatteryResultNoReply);
  uint16_t v;assert(TIOBatteryWord(&s,TIOBatRepSOC,&v)&&!TIOBatteryWord(&s,TIOBatMaxMinCurr,&v));}
 /* Cancel ends a readout at once; a late reply is dropped. */
 {Fixture *f=[Fixture new];f->g.mute=YES;[f.link readAll:f.cb];assert(f.link.busy);[f.link cancel];assert(!f.link.busy&&f.done==1&&f.link.lastResult==TIOBatteryResultNoReply);
  TBAReply r={.request=(uint16_t)f->g.last.request,.result=TBA_R_OK,.chip=0,.page=0,.valid=1,.words={7}};assert([f.link consume:Event(r,f.peer)]);TIOBatterySide s=[f.link side:0];assert(!s.have);}
 /* Not a TBA: reply at all. */
 {Fixture *f=[Fixture new];NSDictionary *junk=@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":@"x",@"payload":[NSData dataWithBytes:"junk" length:4]}};assert(![f.link consume:junk]);
  assert(!TIOBatteryIsReply(@{})&&!TIOBatteryIsReply(@{@"eventType":@"other"}));}
}}
static void Strings(void){
 for(NSString *key in @[@"hub.row.glassesBattery",@"battery.footer.main",@"battery.note.unsupported",@"battery.value.capacity",@"battery.row.cycles"]){
  NSString *t=TIOText(key);assert(t.length&&![t isEqual:key]);
 }
 NSString *format=TIOText(@"battery.value.capacity"),*cap=[NSString stringWithFormat:format,@"118.5",@"99"];assert([cap containsString:@"118.5"]&&[cap containsString:@"99%"]);
}
int main(void){@autoreleasepool{
 Scaling();Caps();ReadAll();Refusals();Strings();
 puts("BatteryInfo phone PASS: scaling of every field (datasheet units, nDesignCap 130 mAh, MaxMin bytes and their no-value patterns), caps bit 12, eight pages in order, a dead side asked only page 0, refusals, mismatched replies, timeout, partial read, cancel");
}return 0;}
