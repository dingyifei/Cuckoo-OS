/* The phone side of the battery readout and the charge hold (docs/battery-design.md §4, §5, §7): the scaling of every
 * field against the datasheet's units and examples, the capability bits, and the link: twelve pages in order from TMG19
 * glasses (eight from TMG18) through the shared codec (battery_codec.c, byte-identical with the firmware), replies
 * matched to the exact peer, request, chip, page and op, nothing resent, a refused or missing reply ending the readout,
 * one side unreadable, and HOLD / RELEASE. The simulated glasses answer with the firmware's own services
 * (battery_service.c, battery_hold.c) over a scripted chip. */
#import "BatteryInfo.h"
#import "BatteryLog.h"
#import "AppPresence.h"
#import "TIOLanguage.h"
#include "battery_codec.h"
#include "../firmware/src/battery-v1/battery_service.h"
#include "../firmware/src/battery-v1/battery_hold.h"
#include "../firmware/src/battery-v1/battery_limit.h"
#include "diagnostics.h"
#include <assert.h>
#import "LaterClock.h"
#include <limits.h>
#include <math.h>
#include <signal.h>
#include <unistd.h>
/* No answer: the readout is given up when the reply time is over, not before and not later. */
static void WaitIdle(TIOBatteryLink *link){Pass(TIOBatteryReplySeconds-.01);assert(link.busy);Pass(.01);}

/* Settings of this process alone: a name with its process id, in a temporary folder of its own. NSUserDefaults names are shared by
 * every process of the user, so with fixed names two runs at the same time changed each other's charge limit. The folder, not
 * ~/Library/Preferences: there the system writes a removed file back seconds later; with the folder gone it cannot. */
static char OwnFolder[PATH_MAX],OwnFiles[16][PATH_MAX];static volatile sig_atomic_t OwnFileCount;
static NSString *OwnSuite(NSString *name){
 if(!OwnFolder[0]){char folder[PATH_MAX];assert([[NSTemporaryDirectory() stringByAppendingPathComponent:@"battery-info.XXXXXX"] getFileSystemRepresentation:folder maxLength:sizeof folder]&&mkdtemp(folder));strlcpy(OwnFolder,folder,sizeof OwnFolder);}
 NSString *own=[@(OwnFolder) stringByAppendingFormat:@"/%@.%d",name,NSProcessInfo.processInfo.processIdentifier];
 char file[PATH_MAX];snprintf(file,sizeof file,"%s.plist",own.fileSystemRepresentation);
 for(int i=0;i<OwnFileCount;i++)if(!strcmp(file,OwnFiles[i]))return own;
 assert(OwnFileCount<16);strlcpy(OwnFiles[OwnFileCount],file,PATH_MAX);OwnFileCount++;return own;
}
/* At the end, and from the SIGABRT handler when a check fails; only calls that a handler may make. */
static void RemoveOwnSettings(void){for(int i=0;i<OwnFileCount;i++)unlink(OwnFiles[i]);if(OwnFolder[0])rmdir(OwnFolder);}
static void FailedCheck(int sig){(void)sig;RemoveOwnSettings();}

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
 static const uint16_t expect[TIOBatRegCount]={0x06,0x1a,0x1c,0x1b,0x05,0x10,0x23,0x17,0x35,0x07,0x11,0x20,0x14,0xbe,0x08,0x09,0x0a,0x1a4,0x1a5,0x1a8,0x1a9,0x1ab,0x1ac,0x1ad,0x1af,0x1b3,0x1c7,0x1d7,
  0xab,TBA_NONE,TBA_NONE,TBA_NONE,0x00,0x0b,0x28,0x2a,0x61,0xa3,0xaf,0xd9,0xf1,0xfb,0xdb,0x1d,0x1cc,0x1e4,0x1b5,0x1c1,
  0x1c2,0x1c4,0x1c5,0x1ce,0x1cd,0x1cf,0x1cb,0x19c};
 for(unsigned r=0;r<TIOBatRegCount;r++){assert(tba_regs[r/TBA_WORDS][r%TBA_WORDS]==expect[r]&&(expect[r]==TBA_NONE?!TIOBatteryRegName((TIOBatteryReg)r):TIOBatteryRegName((TIOBatteryReg)r).length>0));}
 assert(!TIOBatteryRegName(TIOBatRegCount)&&TIOBatRegCount==TBA_PAGES*TBA_WORDS);
 /* Charge targets: stock's USB profile 4530 mV (0x11b2 -> (4530 x 64 + 2) / 5 = 57984) and 72 mA (x 12.8 = 921). */
 assert(fabs(TIOBatteryTargetMillivolts(57984)-4530)<0.1&&fabs(TIOBatteryTargetMilliamps(921)-72)<0.1);
 /* Bits: a word that was not read is -1, else the bit. */
 {TIOBatterySide s={0};s.have=1u<<4|1u<<3;s.valid[4]=1u<<7;s.words[4][7]=0x0080;s.valid[3]=1u<<4;s.words[3][4]=0x00c1;
  assert(TIOBatteryBit(&s,TIOBatProtStatus,TIOBatBlockChgBit)==1&&TIOBatteryBit(&s,TIOBatProtStatus,11)==0&&TIOBatteryBit(&s,TIOBatConfig2,TIOBatBlockDisBit)==1);
  assert(TIOBatteryBit(&s,TIOBatHProtCfg2,TIOBatChgFetBit)==-1&&TIOBatteryBit(&s,TIOBatProtStatus,16)==-1);}
}
static void Caps(void){
 assert(TD_CAP_BATTERY_INFO==(1u<<12)&&TD_CAPS_TMG18==(TD_CAPS_TMG13|TD_CAP_BATTERY_INFO));
 assert(TIOBatteryCapsSupported(TD_CAPS_TMG18)&&TIOBatteryCapsSupported(TD_CAP_BATTERY_INFO));
 assert(!TIOBatteryCapsSupported(TD_CAPS_TMG13)&&!TIOBatteryCapsSupported(0));
 assert(TD_CAP_BATTERY_HOLD==(1u<<13)&&TD_CAPS_TMG19==(TD_CAPS_TMG18|TD_CAP_BATTERY_HOLD));
 assert(TIOBatteryHoldCapsSupported(TD_CAPS_TMG19)&&!TIOBatteryHoldCapsSupported(TD_CAPS_TMG18)&&!TIOBatteryHoldCapsSupported(TD_CAP_BATTERY_HOLD));
 assert(TIOBatteryPagesForCaps(TD_CAPS_TMG20)==7&&TIOBatteryPagesForCaps(TD_CAPS_TMG19)==6&&TIOBatteryPagesForCaps(TD_CAPS_TMG18)==4&&TIOBatteryPagesForCaps(0)==4);
 /* TMG20 page 6: the charge steps' NV configuration, named for the raw section and the log. */
 assert(TBA_PAGES==7&&TIOBatRegCount==56&&[TIOBatteryRegName(TIOBatNChgCfg0) isEqual:@"nChgCfg0"]&&[TIOBatteryRegName(TIOBatNRSense) isEqual:@"nRSense"]&&tba_regs[6][7]==0x19c);
 assert(TIOBatteryHoldPeriods[0]==20&&TIOBatteryHoldPeriods[1]==120&&TIOBatteryHoldPeriods[2]==TBH_CAP_PERIODS);
}

typedef struct {BOOL leftDead,rightDead,blocked,unsafe,mute,wrongRequest,wrongChip,wrongOp,otherDevice;unsigned muteAfter,blockAfter;BOOL failSend;unsigned commands,reads;uint16_t used;TBQCommand last;TBHold hold;uint64_t ticks;} Glasses;
static int ChipRead(void *ctx,unsigned chip,uint16_t reg,uint16_t *out){
 Glasses *g=ctx;g->reads++;if((chip==0&&g->leftDead)||(chip==1&&g->rightDead))return -5;*out=(uint16_t)(((chip?0x7000:0x3000)|reg)-(reg==0x06?g->used:0));return 0;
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
  _peer=@"glasses-19";_caps=TD_CAPS_TMG19;g.ticks=1000000;_allowed=YES;_wires=[NSMutableArray new];__weak Fixture *w=self;
  _link=[[TIOBatteryLink alloc]initWithPeer:^{return w.peer;} allowed:^BOOL{return w.allowed;} caps:^uint32_t{return w.caps;} send:^BOOL(NSData *d){
   Fixture *f=w;[f.wires addObject:d];uint8_t raw[32];TBQCommand q;
   assert(d.length==74&&!memcmp((const uint8_t *)d.bytes+6,"TBQ:",4)&&tba_uncarrier(d.bytes,d.length,raw,false)&&tbq_decode(raw,32,&q));
   if(f->g.failSend)return NO;
   f->g.commands++;f->g.last=q;if(f->g.mute||(f->g.muteAfter&&f->g.commands>f->g.muteAfter))return YES;
   if(f->g.blockAfter&&f->g.commands>f->g.blockAfter)f->g.blocked=YES;
   TBAReply r;   /* the firmware's own answer */
   if(q.op==TBQ_OP_READ_PAGE)tba_service(&q,!f->g.blocked,ChipRead,&f->g,&r);
   else if(q.op==TBQ_OP_LIMIT)tbl_service(&q,!f->g.blocked,!f->g.unsafe,&f->g.hold,f->g.ticks,&r);
   else tbh_service(&q,!f->g.blocked,!f->g.unsafe,&f->g.hold,f->g.ticks,&r);
   if(f->g.wrongRequest)r.request^=1;if(f->g.wrongChip)r.chip^=1;if(f->g.wrongOp)r.op=r.op==TBQ_OP_HOLD?TBQ_OP_RELEASE:TBQ_OP_HOLD;
   [f.link consume:Event(r,f->g.otherDevice?@"other-glasses":f.peer)];return YES;}];
 }
 return self;
}
- (void(^)(void))cb{__weak Fixture *w=self;return ^{w.done++;};}
@end

static void ReadAll(void){@autoreleasepool{
 /* TMG19 glasses: 6 pages per side, 45 registers per side. */
 Fixture *f=[Fixture new];[f.link readAll:f.cb];
 assert(f.done==1&&!f.link.busy&&f.wires.count==12&&f->g.commands==12&&f->g.reads==90&&f.link.lastResult==TBA_R_OK&&!f.link.note&&f.link.known&&f.link.readAt);
 for(unsigned chip=0;chip<2;chip++){
  TIOBatterySide s=[f.link side:chip];assert(s.have==0x3f&&TIOBatterySideHasValues(&s)&&!TIOBatterySideUnreadable(&s));
  for(unsigned r=0;r<TIOBatRegCount;r++){uint16_t w;uint16_t reg=tba_regs[r/TBA_WORDS][r%TBA_WORDS];
   if(reg==TBA_NONE||r/TBA_WORDS>=6){assert(!TIOBatteryWord(&s,(TIOBatteryReg)r,&w));continue;}   /* page 6 is TMG20's */
   assert(TIOBatteryWord(&s,(TIOBatteryReg)r,&w)&&w==(uint16_t)((chip?0x7000:0x3000)|reg));}
  assert(!TIOBatteryWord(&s,TIOBatRegCount,NULL));
 }
 /* The order: page 0 of left and right, then left pages 1..5, then right 1..5; each request is fresh and its low 16 bits
    nonzero. */
 for(unsigned i=0;i<12;i++){uint8_t raw[32];TBQCommand q;assert(tba_uncarrier(f.wires[i].bytes,74,raw,false)&&tbq_decode(raw,32,&q)&&q.op==TBQ_OP_READ_PAGE&&q.chip==(i<2?i:(i-2)/5)&&q.page==(i<2?0:1+(i-2)%5)&&(q.request&0xffff));}
 /* A second readout starts empty and reads everything again. A dead right chip: the firmware ends each page at the
    first failed read and the phone asks only its page 0 (the second request), so 7 commands and one read on that side. */
 unsigned reads=f->g.reads;f->g.rightDead=YES;[f.link readAll:f.cb];assert(f.done==2&&f.wires.count==19&&f->g.reads==reads+45+1&&f.link.lastResult==TBA_R_OK&&!f.link.note);
 TIOBatterySide r=[f.link side:1],l=[f.link side:0];assert(r.have==0x7f&&TIOBatterySideUnreadable(&r)&&!TIOBatterySideHasValues(&r)&&TIOBatterySideHasValues(&l));
 uint16_t w;assert(!TIOBatteryWord(&r,TIOBatRepSOC,&w));
 {uint8_t raw[32];TBQCommand q;assert(tba_uncarrier(f.wires[13].bytes,74,raw,false)&&tbq_decode(raw,32,&q)&&q.chip==1&&q.page==0);}
 /* A dead left chip: its page 0 only, then all of the right. */
 f->g.rightDead=NO;f->g.leftDead=YES;[f.link readAll:f.cb];assert(f.done==3&&f.wires.count==26);
 l=[f.link side:0];r=[f.link side:1];assert(TIOBatterySideUnreadable(&l)&&r.have==0x3f&&TIOBatterySideHasValues(&r));
 {uint8_t raw[32];TBQCommand q;assert(tba_uncarrier(f.wires[20].bytes,74,raw,false)&&tbq_decode(raw,32,&q)&&q.chip==1&&q.page==0);}
 /* TMG20 glasses: 7 pages per side, 53 registers per side, page 6 the charge steps' NV words. */
 {Fixture *t=[Fixture new];t.caps=TD_CAPS_TMG20;[t.link readAll:t.cb];assert(t.wires.count==14&&t->g.reads==106&&t.link.lastResult==TBA_R_OK);
  for(unsigned i=0;i<14;i++){uint8_t raw[32];TBQCommand q;assert(tba_uncarrier(t.wires[i].bytes,74,raw,false)&&tbq_decode(raw,32,&q)&&q.chip==(i<2?i:(i-2)/6)&&q.page==(i<2?0:1+(i-2)%6));}
  TIOBatterySide s=[t.link side:1];uint16_t v;assert(s.have==0x7f&&TIOBatteryWord(&s,TIOBatNStepCurr,&v)&&v==(0x7000|0x1c4)&&TIOBatteryWord(&s,TIOBatNRSense,&v)&&v==(0x7000|0x19c));}
 /* TMG18 glasses (no hold bit): pages 0..3 only, and page 3's Config2 slot (TMG19) is simply not read. */
 {Fixture *t=[Fixture new];t.caps=TD_CAPS_TMG18;[t.link readAll:t.cb];assert(t.wires.count==8&&!t.link.holdSupported);
  for(unsigned i=0;i<8;i++){uint8_t raw[32];TBQCommand q;assert(tba_uncarrier(t.wires[i].bytes,74,raw,false)&&tbq_decode(raw,32,&q)&&q.chip==(i<2?i:(i-2)/3)&&q.page==(i<2?0:1+(i-2)%3));}
  TIOBatterySide s=[t.link side:0];assert(s.have==0x0f&&!TIOBatterySideUnreadable(&s));uint16_t v;assert(TIOBatteryWord(&s,TIOBatNProtCfg,&v)&&!TIOBatteryWord(&s,TIOBatStatus,&v));}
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
 /* No glasses: connect them. Glasses there but an update started or the app not in front: that, never "connect". */
 for(unsigned k=0;k<4;k++){Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;f.peer=k&1?@"":f.peer;f.allowed=k<2;if(k==0)continue;
  NSString *want=TIOText(k&1?@"battery.note.connect":@"battery.note.notNow");
  [f.link readAll:f.cb];assert(f.done==1&&!f.wires.count&&[f.link.note isEqual:want]);[f.link limit:80 flags:0 done:f.cb];assert(f.done==2&&!f.wires.count&&[f.link.note isEqual:want]);}
 assert(![TIOText(@"battery.note.notNow") isEqual:TIOText(@"battery.note.connect")]&&![TIOText(@"battery.note.notNow") isEqual:@"battery.note.notNow"]);
 {Fixture *f=[Fixture new];f.allowed=NO;[f.link readAll:f.cb];assert(f.done==1&&f.wires.count==0&&[f.link.note isEqual:TIOText(@"battery.note.notNow")]);}
 {Fixture *f=[Fixture new];f.peer=@"";assert(!f.link.connected);[f.link readAll:f.cb];assert(f.wires.count==0);}
 /* The glasses refuse (OTA, not bonded): the readout ends at the first page, no value, never resent. */
 {Fixture *f=[Fixture new];f->g.blocked=YES;[f.link readAll:f.cb];
  assert(f.done==1&&f.wires.count==1&&f->g.reads==0&&f.link.lastResult==TBA_R_BLOCKED&&[f.link.note isEqual:TIOText(@"battery.note.blocked")]);
  TIOBatterySide s=[f.link side:0];assert(!s.have);}
 /* Replies for another request, chip or device are not ours: the readout waits and then ends as no reply. */
 for(int k=0;k<3;k++){Fixture *f=[Fixture new];if(k==0)f->g.wrongRequest=YES;else if(k==1)f->g.wrongChip=YES;else f->g.otherDevice=YES;
  [f.link readAll:f.cb];assert(f.link.busy&&f.wires.count==1&&f.done==0);
  WaitIdle(f.link);
  assert(!f.link.busy&&f.done==1&&f.wires.count==1&&f.link.lastResult==TIOBatteryResultNoReply&&[f.link.note isEqual:TIOText(@"battery.note.noReply")]);}
 /* A missing reply part way (after page 0 of both sides): what was read stays, the rest is not asked for. */
 {Fixture *f=[Fixture new];__block unsigned n=0;__weak Fixture *w=f;
  TIOBatteryLink *link=[[TIOBatteryLink alloc]initWithPeer:^{return w.peer;} allowed:^BOOL{return YES;} caps:^uint32_t{return TD_CAPS_TMG18;} send:^BOOL(NSData *d){
   Fixture *x=w;[x.wires addObject:d];if(++n>2)return YES;uint8_t raw[32];TBQCommand q;assert(tba_uncarrier(d.bytes,74,raw,false)&&tbq_decode(raw,32,&q));
   TBAReply r;tba_service(&q,YES,ChipRead,&x->g,&r);NSDictionary *e=Event(r,x.peer);dispatch_async(dispatch_get_main_queue(),^{[x.link consume:e];});return YES;}];
  f.link=link;[link readAll:f.cb];
  WaitIdle(link);
  TIOBatterySide s=[link side:0],t=[link side:1];assert(!link.busy&&f.done==1&&f.wires.count==3&&s.have==0x01&&t.have==0x01&&link.lastResult==TIOBatteryResultNoReply);
  uint16_t v;assert(TIOBatteryWord(&s,TIOBatRepSOC,&v)&&TIOBatteryWord(&t,TIOBatRepSOC,&v)&&!TIOBatteryWord(&s,TIOBatMaxMinCurr,&v));}
 /* Cancel ends a readout at once; a late reply is dropped. */
 {Fixture *f=[Fixture new];f->g.mute=YES;[f.link readAll:f.cb];assert(f.link.busy);[f.link cancel];assert(!f.link.busy&&f.done==1&&f.link.lastResult==TIOBatteryResultNoReply);
  TBAReply r={.request=(uint16_t)f->g.last.request,.result=TBA_R_OK,.chip=0,.page=0,.valid=1,.words={7}};assert([f.link consume:Event(r,f.peer)]);TIOBatterySide s=[f.link side:0];assert(!s.have);}
 /* Not a TBA: reply at all. */
 {Fixture *f=[Fixture new];NSDictionary *junk=@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":@"x",@"payload":[NSData dataWithBytes:"junk" length:4]}};assert(![f.link consume:junk]);
  assert(!TIOBatteryIsReply(@{})&&!TIOBatteryIsReply(@{@"eventType":@"other"}));}
}}
static uint16_t HoldOp(NSData *d){uint8_t raw[32];TBQCommand q;assert(tba_uncarrier(d.bytes,74,raw,false)&&tbq_decode(raw,32,&q));return (uint16_t)(q.op<<12|q.periods);}
static void Hold(void){@autoreleasepool{
 /* HOLD 20 through the firmware's hold service: one command, OK, the status words shown. */
 {Fixture *f=[Fixture new];assert(f.link.holdSupported&&!f.link.holdKnown);
  [f.link hold:20 done:f.cb];assert(f.done==1&&!f.link.busy&&f.wires.count==1&&HoldOp(f.wires[0])==(TBQ_OP_HOLD<<12|20)&&f->g.reads==0);
  assert(f.link.holdKnown&&[f.link holdWord:TBH_W_ACTIVE]==1&&[f.link holdWord:TBH_W_LEFT_PERIODS]==20&&[f.link holdWord:TBH_W_CAP]==TBH_CAP_PERIODS&&!f.link.note);
  /* A second HOLD while one runs: refused (the cap is total), the first goes on. */
  [f.link hold:1200 done:f.cb];assert(f.done==2&&f.wires.count==2&&[f.link.note isEqual:TIOText(@"battery.hold.blocked")]&&[f.link holdWord:TBH_W_LEFT_PERIODS]==20);
  /* RELEASE: off, ended from the phone. */
  [f.link releaseHold:f.cb];assert(f.done==3&&HoldOp(f.wires[2])==(TBQ_OP_RELEASE<<12)&&![f.link holdWord:TBH_W_ACTIVE]&&[f.link holdWord:TBH_W_REASON]==TBH_END_PHONE);
  /* A readout after a hold reply still works, and a hold reply is not taken for a page (and the other way round). */
  [f.link readAll:f.cb];assert(f.wires.count==15&&f.link.lastResult==TBA_R_OK);
  /* Another peer: the hold state of these glasses is not shown for it. */
  f.peer=@"glasses-other";assert(!f.link.holdKnown&&![f.link holdWord:TBH_W_REASON]);}
 /* Refused by the glasses' gate: BLOCKED, nothing started. */
 {Fixture *f=[Fixture new];f->g.blocked=YES;[f.link hold:20 done:f.cb];assert(f.done==1&&!f.link.holdKnown&&[f.link.note isEqual:TIOText(@"battery.hold.blocked")]&&!f->g.hold.end);}
 /* Refused by the glasses' Config2 check (BlockDis on, or not read): UNSAFE, its own message, nothing started. */
 {Fixture *f=[Fixture new];f->g.unsafe=YES;[f.link hold:20 done:f.cb];assert(f.done==1&&!f.link.holdKnown&&f.link.lastResult==TBA_R_UNSAFE&&[f.link.note isEqual:TIOText(@"battery.hold.unsafe")]&&!f->g.hold.end);}
 /* TMG18 glasses, no glasses, not allowed: nothing is sent. */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG18;[f.link hold:20 done:f.cb];assert(f.done==1&&!f.wires.count&&[f.link.note isEqual:TIOText(@"battery.hold.unsupported")]);}
 {Fixture *f=[Fixture new];f.peer=@"";[f.link hold:20 done:f.cb];assert(f.done==1&&!f.wires.count);}
 {Fixture *f=[Fixture new];f.allowed=NO;[f.link releaseHold:f.cb];assert(f.done==1&&!f.wires.count&&[f.link.note isEqual:TIOText(@"battery.note.notNow")]);}
 /* A duration the glasses would refuse never leaves the phone. */
 {Fixture *f=[Fixture new];[f.link hold:1201 done:f.cb];assert(f.done==1&&!f.wires.count&&[f.link.note isEqual:TIOText(@"battery.hold.failed")]);
  [f.link hold:0 done:f.cb];assert(f.done==2&&!f.wires.count);}
 /* A reply with the other op, or for another request, is not ours: the request ends as no reply. */
 for(int k=0;k<2;k++){Fixture *f=[Fixture new];if(k)f->g.wrongRequest=YES;else f->g.wrongOp=YES;[f.link hold:20 done:f.cb];assert(f.link.busy);WaitIdle(f.link);
  assert(!f.link.busy&&f.done==1&&!f.link.holdKnown&&[f.link.note isEqual:TIOText(@"battery.hold.failed")]&&f.link.lastResult==TIOBatteryResultNoReply);}
 /* One request at a time: a hold asked for during a readout is not sent. */
 {Fixture *f=[Fixture new];f->g.mute=YES;[f.link readAll:f.cb];assert(f.link.busy);[f.link hold:20 done:f.cb];assert(f.done==1&&f.wires.count==1);[f.link cancel];}
}}
static void Limit(void){@autoreleasepool{
 /* Caps: bit 14 (TMG20) on top of the TMG19 bits; older glasses never get a LIMIT. */
 assert(TD_CAP_BATTERY_LIMIT==(1u<<14)&&TD_CAPS_TMG20==(TD_CAPS_TMG19|TD_CAP_BATTERY_LIMIT));
 assert(TIOBatteryLimitCapsSupported(TD_CAPS_TMG20)&&!TIOBatteryLimitCapsSupported(TD_CAPS_TMG19)&&!TIOBatteryLimitCapsSupported(TD_CAP_BATTERY_LIMIT));
 /* Choices: 60..95 go to the glasses as they are; 100 is off (0); nothing else is a target. */
 assert(TIOBatteryLimitChoiceCount==9&&TIOBatteryLimitChoices[0]==60&&TIOBatteryLimitChoices[7]==95&&TIOBatteryLimitChoices[8]==TIOBatteryLimitOff);
 for(unsigned i=0;i<8;i++)assert(TIOBatteryLimitWireTarget(TIOBatteryLimitChoices[i])==TIOBatteryLimitChoices[i]&&tbl_target_valid(TIOBatteryLimitChoices[i]));
 assert(!TIOBatteryLimitWireTarget(100)&&!TIOBatteryLimitWireTarget(82)&&!TIOBatteryLimitWireTarget(55)&&!TIOBatteryLimitWireTarget(0)&&!TIOBatteryLimitWireTarget(1000));
 /* The level the glasses show, from the stock formula: 80 from 19407 (75.8 % chip), 100 from 0x5f00 (95 % chip). */
 assert(TIOBatteryShownLevel(19407)==80&&TIOBatteryShownLevel(19406)==79&&TIOBatteryShownLevel(0x5f00)==100&&TIOBatteryShownLevel(0x5eff)==99&&TIOBatteryShownLevel(0)==1);
 /* The phone's setting: off, not chosen and the report off until changed; only a choice is stored; damage reads as the
    default and as not chosen. */
 {NSString *suite=OwnSuite(@"org.turboio.addon.battery.test");[[NSUserDefaults new] removePersistentDomainForName:suite];NSUserDefaults *d=[[NSUserDefaults alloc]initWithSuiteName:suite];
  TIOChargeLimitSetting *st=[[TIOChargeLimitSetting alloc]initWithDefaults:d];assert(st.shown==TIOBatteryLimitDefault&&!st.reportFull&&!st.chosen);
  /* Off until the user chooses: nothing is armed, and the page sends only a QUERY before a choice. */
  TBQCommand q=[st commandWithFull:0];assert(TIOBatteryLimitDefault==TIOBatteryLimitOff&&q.op==TBQ_OP_LIMIT&&!q.target&&!q.flags);
  st.shown=80;assert(st.chosen);q=[st commandWithFull:0];assert(q.target==80&&!q.flags);
  st.reportFull=YES;q=[st commandWithFull:0];assert(q.flags==TBL_F_REPORT);
  st.shown=65;st.reportFull=NO;assert(st.shown==65&&!st.reportFull);st.shown=82;assert(st.shown==65);
  q=[st commandWithFull:1];assert(q.target==65&&q.flags==TBL_F_FULL_SET);q=[st commandWithFull:-1];assert(q.flags==TBL_F_FULL_CLEAR);
  st.shown=100;q=[st commandWithFull:0];assert(!q.target&&st.chosen);   /* off chosen: sent, so glasses armed before are turned off */
  [d setObject:@"80" forKey:@"chargeLimitShown"];assert(st.shown==TIOBatteryLimitDefault&&!st.chosen);[d setObject:@77 forKey:@"chargeLimitShown"];assert(st.shown==TIOBatteryLimitDefault&&!st.chosen);
  [[NSUserDefaults new] removePersistentDomainForName:suite];}
 /* What the phone sends (the one decision, for the page, the re-arm and the full-charge row): a QUERY until a level is
    chosen, whatever full or the report switch say; then the setting. And when a reply calls for sending it again. */
 {NSString *suite=OwnSuite(@"org.turboio.addon.battery.test2");[[NSUserDefaults new] removePersistentDomainForName:suite];NSUserDefaults *d=[[NSUserDefaults alloc]initWithSuiteName:suite];
  TIOChargeLimitSetting *st=[[TIOChargeLimitSetting alloc]initWithDefaults:d];
  for(int full=-1;full<=1;full++){TBQCommand q=[st commandToSendWithFull:full];assert(q.op==TBQ_OP_LIMIT&&!q.target&&q.flags==TBL_F_QUERY);}
  st.reportFull=YES;assert(!st.chosen&&[st commandToSendWithFull:1].flags==TBL_F_QUERY);   /* the switch alone chooses nothing */
  uint16_t w[TBA_WORDS]={0};assert(![st differsFromReply:w]);w[TBL_W_TARGET]=80;assert(![st differsFromReply:w]);   /* not chosen: never sent again */
  st.shown=80;TBQCommand q=[st commandToSendWithFull:0];assert(q.target==80&&q.flags==TBL_F_REPORT);q=[st commandToSendWithFull:1];assert(q.flags==(TBL_F_REPORT|TBL_F_FULL_SET));
  w[TBL_W_FLAGS]=1;assert(![st differsFromReply:w]);w[TBL_W_FLAGS]=1|2;assert(![st differsFromReply:w]);   /* a full charge in force is no difference */
  w[TBL_W_FLAGS]=0;assert([st differsFromReply:w]);   /* the report switch did not reach them */
  w[TBL_W_FLAGS]=1;w[TBL_W_TARGET]=0;assert([st differsFromReply:w]);   /* restarted, or turned off by a refused request */
  st.shown=100;st.reportFull=NO;w[TBL_W_FLAGS]=0;assert(![st differsFromReply:w]);w[TBL_W_TARGET]=80;assert([st differsFromReply:w]);   /* off chosen: armed glasses are turned off */
  assert(![st differsFromReply:NULL]);
  [[NSUserDefaults new] removePersistentDomainForName:suite];}
 /* LIMIT through the firmware's own service: one command, OK, the glasses' state and the status words. */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;__block unsigned ended=0,endedOp=0,endedArg=0;f.link.holdEnded=^(uint8_t op,uint16_t arg,unsigned result,const uint16_t *words){ended++;endedOp=op;endedArg=arg;assert(result==TBA_R_OK&&words&&words[TBL_W_TARGET]==80);};
  assert(f.link.limitSupported&&!f.link.limitKnown&&!f.link.limitReplies);
  [f.link limit:80 flags:TBL_F_REPORT done:f.cb];assert(f.done==1&&!f.link.busy&&f.wires.count==1&&f->g.reads==0&&f.link.lastResult==TBA_R_OK&&!f.link.note);
  {uint8_t raw[32];TBQCommand q;assert(tba_uncarrier(f.wires[0].bytes,74,raw,false)&&tbq_decode(raw,32,&q)&&q.op==TBQ_OP_LIMIT&&q.target==80&&q.flags==TBL_F_REPORT);}
  assert(f->g.hold.limit.target==80&&f->g.hold.limit.report_on&&f.link.limitKnown&&f.link.limitReplies==1);
  assert([f.link limitWord:TBL_W_TARGET]==80&&[f.link limitWord:TBL_W_FLAGS]==1&&[f.link limitWord:TBL_W_HELD]==(TBL_ASKED_NEVER<<8)&&[f.link limitWord:TBL_W_WHY_LEFT]==TBL_WHY_NO_SOURCE&&[f.link limitWord:TBL_W_LEVEL_LEFT]==TBL_LEVEL_NONE);
  assert(ended==1&&endedOp==TBQ_OP_LIMIT&&endedArg==(80<<8|TBL_F_REPORT));
  /* A full charge asked for, and off. */
  f.link.holdEnded=nil;
  [f.link limit:80 flags:TBL_F_REPORT|TBL_F_FULL_SET done:f.cb];assert(f.done==2&&([f.link limitWord:TBL_W_FLAGS]&2)&&(f->g.hold.limit.fo_req&1));
  [f.link limit:0 flags:0 done:f.cb];assert(f.done==3&&!f->g.hold.limit.target&&![f.link limitWord:TBL_W_TARGET]&&[f.link limitWord:TBL_W_WHY_LEFT]==TBL_WHY_OFF&&f.link.limitReplies==3);
  /* A QUERY: the status, nothing set; the charger's last request shows (age in seconds, the byte answered, the type). */
  [f.link limit:80 flags:0 done:f.cb];f->g.hold.limit.report_at=(uint32_t)f->g.ticks-12*10000u;f->g.hold.limit.report_byte=80;
  [f.link limit:0 flags:TBL_F_QUERY done:f.cb];assert(f.done==5&&f->g.hold.limit.target==80&&[f.link limitWord:TBL_W_TARGET]==80&&f.link.limitReplies==5);
  assert(TIOBatteryLimitAskedSeconds([f.link limitWord:TBL_W_HELD])==12&&TIOBatteryLimitAnswer([f.link limitWord:TBL_W_SOURCE])==80&&TIOBatteryLimitSource([f.link limitWord:TBL_W_SOURCE])==TBL_SOURCE_NONE);
  assert(TIOBatteryLimitAskedSeconds(TBL_ASKED_NEVER<<8)==-1&&TIOBatteryLimitAnswer(TBL_ANSWER_NONE<<8|2)==-1&&TIOBatteryLimitSource(TBL_ANSWER_NONE<<8|2)==TBL_SOURCE_BOX&&TIOBatteryLimitSource(3)==TBL_SOURCE_NONE);
  [f.link limit:0 flags:0 done:f.cb];
  /* A readout after a limit reply still works (7 pages per side on TMG20); another peer does not see these glasses' limit state. */
  NSUInteger w0=f.wires.count;[f.link readAll:f.cb];assert(f.wires.count==w0+14&&f.link.lastResult==TBA_R_OK);
  f.peer=@"glasses-other";assert(!f.link.limitKnown&&![f.link limitWord:TBL_W_FLAGS]);}
 /* Refused: the gate (BLOCKED, and the glasses turn the limit off), Config2 (UNSAFE, nothing changes). */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;[f.link limit:80 flags:0 done:f.cb];f->g.blocked=YES;
  [f.link limit:85 flags:0 done:f.cb];assert(f.done==2&&!f->g.hold.limit.target&&[f.link.note isEqual:TIOText(@"battery.limit.blocked")]&&f.link.limitReplies==1);}
 /* A LIMIT with no reply: the limit's own text, not the hold's. */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;f->g.mute=YES;[f.link limit:80 flags:0 done:f.cb];assert(f.link.busy);WaitIdle(f.link);
  assert(!f.link.busy&&f.done==1&&f.link.lastResult==TIOBatteryResultNoReply&&[f.link.note isEqual:TIOText(@"battery.limit.failed")]);f->g.mute=NO;
  [f.link limit:80 flags:0 done:f.cb];assert(f.link.lastResult==TBA_R_OK);}
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;f->g.unsafe=YES;[f.link limit:80 flags:0 done:f.cb];
  assert(f.done==1&&!f.link.limitKnown&&f.link.lastResult==TBA_R_UNSAFE&&[f.link.note isEqual:TIOText(@"battery.limit.unsafe")]&&!f->g.hold.limit.target);
  [f.link limit:0 flags:0 done:f.cb];assert(f.link.lastResult==TBA_R_OK);}   /* off needs no Config2 */
 /* TMG19 glasses, no glasses, not allowed, a target the glasses would refuse: nothing is sent. */
 {Fixture *f=[Fixture new];[f.link limit:80 flags:0 done:f.cb];assert(f.done==1&&!f.wires.count&&[f.link.note isEqual:TIOText(@"battery.limit.unsupported")]);}
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;f.peer=@"";[f.link limit:80 flags:0 done:f.cb];assert(f.done==1&&!f.wires.count);}
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;f.allowed=NO;[f.link limit:80 flags:0 done:f.cb];assert(f.done==1&&!f.wires.count&&[f.link.note isEqual:TIOText(@"battery.note.notNow")]);}
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;[f.link limit:82 flags:0 done:f.cb];assert(f.done==1&&!f.wires.count);
  [f.link limit:80 flags:TBL_F_FULL_SET|TBL_F_FULL_CLEAR done:f.cb];assert(f.done==2&&!f.wires.count);
  [f.link limit:80 flags:TBL_F_QUERY done:f.cb];assert(f.done==3&&!f.wires.count);}   /* a QUERY carries no target */
 /* Busy: a limit asked for during a readout is not sent, and the reply count says so. */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;f->g.mute=YES;[f.link readAll:f.cb];[f.link limit:80 flags:0 done:f.cb];assert(f.done==1&&f.wires.count==1&&!f.link.limitReplies);[f.link cancel];}
 /* A reply with another op is not ours. */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;f->g.wrongOp=YES;[f.link limit:80 flags:0 done:f.cb];WaitIdle(f.link);assert(f.done==1&&!f.link.limitKnown&&f.link.lastResult==TIOBatteryResultNoReply);}
 /* The log's limit line. */
 {uint16_t w[TBA_WORDS]={80,3,7|5u<<8,19407,TBL_LEVEL_NONE,TBL_WHY_HELD,TBL_WHY_NO_SOURCE,TBL_SOURCE_BOX|100u<<8};
  NSDictionary *h=TIOBatteryLogLimit([NSMutableDictionary new],80,TBL_F_REPORT|TBL_F_FULL_SET,TBA_R_OK,w);
  assert([h[@"query"] isEqual:@NO]&&[h[@"target"] isEqual:@80]&&[h[@"report"] isEqual:@YES]&&[h[@"full"] isEqual:@"set"]&&[h[@"result"] isEqual:@"ok"]&&[h[@"armed_target"] isEqual:@80]);
  assert([h[@"full_in_force"] isEqual:@YES]&&[h[@"held_left"] isEqual:@YES]&&[h[@"would_answer_100"] isEqual:@YES]&&[h[@"left_why"] isEqual:@"held"]&&[h[@"right_why"] isEqual:@"no_source"]);
  assert(Near([h[@"left_level_pct"] doubleValue],19407/256.0)&&h[@"right_level_pct"]==NSNull.null&&[h[@"source"] isEqual:@"box"]);
  assert([h[@"report_on"] isEqual:@YES]&&[h[@"charger_asked_s"] isEqual:@5]&&[h[@"charger_answer_pct"] isEqual:@100]);
  w[TBL_W_HELD]=TBL_ASKED_NEVER<<8;w[TBL_W_SOURCE]=TBL_ANSWER_NONE<<8;h=TIOBatteryLogLimit([NSMutableDictionary new],0,TBL_F_QUERY,TBA_R_OK,w);
  assert([h[@"query"] isEqual:@YES]&&h[@"charger_asked_s"]==NSNull.null&&h[@"charger_answer_pct"]==NSNull.null&&[h[@"source"] isEqual:@"none"]);
  h=TIOBatteryLogLimit([NSMutableDictionary new],0,0,TBA_R_UNSAFE,NULL);assert([h[@"result"] isEqual:@"unsafe"]&&!h[@"armed_target"]&&[h[@"full"] isEqual:@"none"]);}
}}
static void Strings(void){
 for(NSString *key in @[@"hub.row.glassesBattery",@"battery.footer.main",@"battery.note.unsupported",@"battery.value.capacity",@"battery.row.cycles",
   @"battery.footer.hold",@"battery.hold.blocked",@"battery.hold.unsafe",@"battery.hold.failed",@"battery.hold.unsupported",@"battery.hold.confirm.title",@"battery.hold.reason.7",@"battery.note.readAt"]){
  NSString *t=TIOText(key);assert(t.length&&![t isEqual:key]);
 }
 NSString *format=TIOText(@"battery.value.capacity"),*cap=[NSString stringWithFormat:format,@"118.5",@"99"];assert([cap containsString:@"118.5"]&&[cap containsString:@"99%"]);
 NSString *confirmFormat=TIOText(@"battery.hold.confirm.message"),*confirm=[NSString stringWithFormat:confirmFormat,TIOText(@"battery.row.hold10s")];
 assert([confirm containsString:@"10"]&&[confirm containsString:@"70%"]&&![confirm containsString:@"%%"]);
 // Both languages give the same range with its two percent signs (one escaped %% each), so the strings tool's format check passes.
 for(NSString *lang in @[@"en",@"zh"]){NSString *langFormat=TIOTextForLanguage(@"battery.hold.confirm.message",lang),*text=[NSString stringWithFormat:langFormat,@"x"];
  assert([text containsString:@"40%"]&&[text containsString:@"70%"]&&![text containsString:@"%%"]&&[langFormat componentsSeparatedByString:@"%%"].count==3);}
 for(unsigned i=0;i<=TBH_END_LAST;i++){NSString *k=[NSString stringWithFormat:@"battery.hold.reason.%u",i];assert(![TIOText(k) isEqual:k]);}
 /* Every reason a side gives, and the limit texts with their arguments. */
 for(unsigned i=0;i<=TBL_WHY_LAST;i++){NSString *k=[NSString stringWithFormat:@"battery.limit.why.%u",i];assert(![TIOText(k) isEqual:k]);}
 for(NSString *key in @[@"battery.header.limit",@"battery.footer.limit",@"battery.row.limitTarget",@"battery.row.limitReport",@"battery.row.limitCharger",@"battery.row.limitStatus",@"battery.row.limitSides",
   @"battery.row.limitFull",@"battery.row.limitFullCancel",@"battery.limit.choiceOff",@"battery.limit.status.unknown",@"battery.limit.status.off",@"battery.limit.status.full",
   @"battery.limit.status.idle",@"battery.limit.status.released",@"battery.limit.source.0",@"battery.limit.source.1",@"battery.limit.source.2",@"battery.limit.unsupported",@"battery.limit.unsafe",@"battery.limit.failed",
   @"battery.limit.blocked",@"battery.limit.invalid",@"battery.limit.status.pending",@"battery.limit.source.offUnknown"]){
  NSString *t=TIOText(key);assert(t.length&&![t isEqual:key]&&![t containsString:@"%@"]);
 }
 for(NSString *key in @[@"battery.limit.status.held",@"battery.limit.status.heldReport",@"battery.limit.status.charging"]){
  NSString *t=[NSString stringWithFormat:TIOText(key),@"80%"];assert([t containsString:@"80%"]&&![t containsString:@"%@"]);}
 for(NSString *key in @[@"battery.limit.left",@"battery.limit.right"]){NSString *t=[NSString stringWithFormat:TIOText(key),@"held",@"80%"];assert([t containsString:@"held"]&&[t containsString:@"80%"]);}
 assert([TIOText(@"battery.limit.choiceOff") containsString:@"100"]);
 /* The line under the limit: the glasses hold it without the phone, until a restart (battery_limit.c keeps it in RAM and asks for no link). */
 assert([TIOTextForLanguage(@"battery.limit.held",@"en") containsString:@"until they restart"]&&[TIOTextForLanguage(@"battery.limit.held",@"zh") containsString:@"眼镜重启前"]);
 {NSString *t=[NSString stringWithFormat:TIOText(@"battery.limit.charger.asked"),@"USB",@"12",@"80%"];assert([t containsString:@"USB"]&&[t containsString:@"12"]&&[t containsString:@"80%"]&&![t containsString:@"%@"]);
  t=[NSString stringWithFormat:TIOText(@"battery.limit.charger.never"),@"USB"];assert([t containsString:@"USB"]&&![t containsString:@"%@"]);}
}

static TBQCommand Wire(NSData *d){uint8_t raw[32];TBQCommand q;assert(tba_uncarrier(d.bytes,d.length,raw,false)&&tbq_decode(raw,32,&q));return q;}
static void Sample(void){@autoreleasepool{
 /* A sample reads the same pages as a readout, interleaved: L0 R0 L1 R1 ... L5 R5. */
 Fixture *f=[Fixture new];[f.link sample:f.cb];
 assert(f.done==1&&!f.link.busy&&f.wires.count==12&&f->g.reads==90&&f.link.lastResult==TBA_R_OK&&f.link.known);
 for(unsigned i=0;i<12;i++){TBQCommand q=Wire(f.wires[i]);assert(q.op==TBQ_OP_READ_PAGE&&q.chip==i%2&&q.page==i/2);}
 TIOBatterySide l=[f.link side:0],r=[f.link side:1];
 assert(l.have==0x3f&&r.have==0x3f);
 /* Every page carries when its request left and when its reply came; the right side's page p follows the left's. */
 for(unsigned p=0;p<6;p++){assert(l.sentAt[p]>0&&l.at[p]>=l.sentAt[p]&&r.sentAt[p]>=l.at[p]&&r.at[p]>=r.sentAt[p]);if(p)assert(l.sentAt[p]>=r.at[p-1]);}
 uint16_t w;assert(TIOBatteryWord(&l,TIOBatRepSOC,&w)&&w==0x3006&&TIOBatteryWord(&r,TIOBatAvgCurrent,&w)&&w==0x701d);
 /* While a sample runs, the sides on show keep the previous readout; a sample that ends early shows what it read. */
 f->g.muteAfter=f->g.commands+1;[f.link sample:f.cb];assert(f.link.busy&&f.wires.count==14);
 l=[f.link side:0];assert(l.have==0x3f&&TIOBatteryWord(&l,TIOBatRepSOC,&w)&&w==0x3006);
 [f.link cancel];assert(f.done==2&&!f.link.busy);l=[f.link side:0];r=[f.link side:1];
 printf("cut sample: retained pages %02x/%02x\n",l.have,r.have);assert(l.have==0x3f&&r.have==0x3f);
 f->g.muteAfter=0;
 /* A dead right side: its page 0 only, then the rest of the left. */
 f->g.rightDead=YES;NSUInteger n=f.wires.count;[f.link sample:f.cb];assert(f.wires.count==n+7);
 static const uint8_t order[7][2]={{0,0},{1,0},{0,1},{0,2},{0,3},{0,4},{0,5}};
 for(unsigned i=0;i<7;i++){TBQCommand q=Wire(f.wires[n+i]);assert(q.chip==order[i][0]&&q.page==order[i][1]);}
 r=[f.link side:1];assert(TIOBatterySideUnreadable(&r)&&r.at[0]>0&&r.at[1]==0);f->g.rightDead=NO;
 /* TMG18 glasses: pages 0..3, interleaved. */
 {Fixture *t=[Fixture new];t.caps=TD_CAPS_TMG18;[t.link sample:t.cb];assert(t.wires.count==8);for(unsigned i=0;i<8;i++){TBQCommand q=Wire(t.wires[i]);assert(q.chip==i%2&&q.page==i/2);}}
 /* Refusals as in readAll: nothing sent, nothing shown changes. */
 {Fixture *t=[Fixture new];[t.link readAll:t.cb];t.allowed=NO;[t.link sample:t.cb];assert(t.done==2&&t.wires.count==12&&t.link.lastResult==TIOBatteryResultNotSent);
  TIOBatterySide s=[t.link side:0];assert(s.have==0x3f);}
 /* holdEnded: once per hold request, with the op, the periods asked and the reply words. */
 {Fixture *t=[Fixture new];__block unsigned calls=0;__block uint8_t lastOp=0;__block uint16_t lastPeriods=9;__block unsigned lastResult=99;__block uint16_t active=7;
  t.link.holdEnded=^(uint8_t op,uint16_t periods,unsigned result,const uint16_t *words){calls++;lastOp=op;lastPeriods=periods;lastResult=result;active=words?words[TBH_W_ACTIVE]:7;};
  [t.link hold:20 done:t.cb];assert(calls==1&&lastOp==TBQ_OP_HOLD&&lastPeriods==20&&lastResult==TBA_R_OK&&active==1);
  [t.link releaseHold:t.cb];assert(calls==2&&lastOp==TBQ_OP_RELEASE&&lastPeriods==0&&lastResult==TBA_R_OK&&active==0);
  t->g.unsafe=YES;[t.link hold:20 done:t.cb];assert(calls==3&&lastResult==TBA_R_UNSAFE&&active==7);
  [t.link readAll:t.cb];assert(calls==3);}
}}
static NSArray<NSDictionary *> *Lines(NSURL *file){
 NSString *text=[NSString stringWithContentsOfURL:file encoding:NSUTF8StringEncoding error:nil];assert([text hasSuffix:@"\n"]);NSMutableArray *out=[NSMutableArray new];
 for(NSString *line in [text componentsSeparatedByString:@"\n"]){if(!line.length)continue;id o=[NSJSONSerialization JSONObjectWithData:[line dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];assert([o isKindOfClass:NSDictionary.class]);[out addObject:o];}
 return out;
}
static void Log(void){@autoreleasepool{
 /* One side as a log entry: decoded values and the raw pages (left fixture words are 0x3000 | register). */
 Fixture *f=[Fixture new];[f.link sample:f.cb];TIOBatterySide l=[f.link side:0];NSDictionary *d=TIOBatteryLogSide(&l);
 assert([d[@"level_pct"] isEqual:@48.02]&&[d[@"chgs"] isEqual:@1]&&[d[@"block_chg"] isEqual:@1]&&[d[@"par_en"] isEqual:@1]&&[d[@"block_dis"] isEqual:@1]);
 assert(fabs([d[@"current_ma"] doubleValue]-TIOBatteryMilliamps(0x301c))<0.01&&fabs([d[@"avg_current_ma"] doubleValue]-TIOBatteryMilliamps(0x301d))<0.01);
 double lo,hi;assert(TIOBatteryVoltRange(0x3008,&lo,&hi)==NO||[d[@"max_vcell_mv"] isEqual:@(hi)]);
 NSArray *pages=d[@"pages"];assert(pages.count==6&&[pages[0][@"page"] isEqual:@0]&&[pages[0][@"words"][0] isEqual:@"3006"]&&[pages[0][@"valid"] isEqual:@"FF"]);
 assert([pages[3][@"words"][5] isEqual:NSNull.null]&&[pages[3][@"valid"] isEqual:@"1F"]&&[pages[5][@"sent"] doubleValue]>0);
 /* A side with nothing read: every value null, no pages. */
 {TIOBatterySide z={0};NSDictionary *e=TIOBatteryLogSide(&z);assert([e[@"level_pct"] isEqual:NSNull.null]&&[e[@"chgs"] isEqual:NSNull.null]&&[e[@"pages"] count]==0);}
 NSArray *regs=TIOBatteryLogRegisters();assert(regs.count==7&&[regs[6][7] isEqual:@"0x19C nRSense"]&&[regs[0][0] isEqual:@"0x006 RepSOC"]&&[regs[3][5] isEqual:NSNull.null]&&[regs[5][3] isEqual:@"0x01D AvgCurrent"]);
 assert([TIOBatteryLogResult(TBA_R_OK) isEqual:@"ok"]&&[TIOBatteryLogResult(TIOBatteryResultNotSent) isEqual:@"not_sent"]&&[TIOBatteryLogResult(TBA_R_UNSAFE) isEqual:@"unsafe"]);
 /* The recorder: start, samples, a hold, stop, in one file. */
 NSURL *dir=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"battery-log-test-%u",arc4random()]]];
 __block double clock=1764633600;NSDate *(^now)(void)=^{clock+=0.25;return [NSDate dateWithTimeIntervalSince1970:clock];};
 Fixture *g=[Fixture new];TIOBatteryRecorder *rec=[[TIOBatteryRecorder alloc]initWithLink:g.link directory:dir clock:now];__block unsigned changes=0;rec.changed=^{changes++;};
 assert([rec startWithCaps:TD_CAPS_TMG19]&&rec.recording&&rec.samples==1&&g.wires.count==12&&rec.file);
 __block BOOL ran=NO;[rec whenIdle:^{ran=YES;[g.link hold:20 done:nil];}];assert(ran&&g.wires.count==13);
 /* A hold asked while a sample waits for its reply runs when the sample ends. */
 g->g.mute=YES;[rec sampleNow];assert(g.link.busy);ran=NO;[rec whenIdle:^{ran=YES;}];assert(!ran);[g.link cancel];assert(ran&&rec.samples==2);g->g.mute=NO;
 /* A refresh under way is waited for too: the block runs once it has ended. */
 g->g.mute=YES;[g.link readAll:nil];ran=NO;[rec whenIdle:^{ran=YES;}];assert(!ran);[g.link cancel];Pass(0.6);assert(ran);g->g.mute=NO;
 /* Queued requests run in order and none is dropped: asked during a sample, the first
    runs when the sample ends, the second once the first one's request has ended. A separate recorder, so the counts
    below stay as they are. */
 {NSURL *dir2=[NSURL fileURLWithPath:[dir.path stringByAppendingString:@"-queue"]];Fixture *h=[Fixture new];TIOBatteryRecorder *r2=[[TIOBatteryRecorder alloc]initWithLink:h.link directory:dir2 clock:now];
  assert([r2 startWithCaps:TD_CAPS_TMG19]);NSMutableArray *order=[NSMutableArray new];h->g.mute=YES;[r2 sampleNow];assert(h.link.busy);
  [r2 whenIdle:^{[order addObject:@"a"];[h.link hold:20 done:nil];}];[r2 whenIdle:^{[order addObject:@"b"];}];assert(!order.count);
  [h.link cancel];assert([order isEqual:@[@"a"]]&&h.link.busy);   /* a ran when the sample ended; its hold holds the link */
  Pass(0.6);assert([order isEqual:@[@"a"]]);   /* b waits for the hold */
  [h.link cancel];Pass(0.6);assert([order isEqual:(@[@"a",@"b"])]);h->g.mute=NO;[r2 stop:@"switch"];[NSFileManager.defaultManager removeItemAtURL:dir2 error:nil];}
 /* Nothing sent: the sample says so and carries no side. */
 g.allowed=NO;[rec sampleNow];g.allowed=YES;
 [rec sampleNow];[rec stop:@"switch"];assert(!rec.recording&&rec.samples==4&&changes>=6);
 NSArray<NSDictionary *> *lines=Lines(rec.file);NSArray *types=[lines valueForKey:@"type"];
 assert([types isEqual:(@[@"start",@"sample",@"hold",@"sample",@"sample",@"sample",@"stop"])]);
 NSString *caps=[NSString stringWithFormat:@"0x%08X",TD_CAPS_TMG19];
 assert([lines[0][@"format"] isEqual:@1]&&[lines[0][@"caps"] isEqual:caps]&&[lines[0][@"pages"] isEqual:@6]&&[lines[0][@"registers"] count]==7);
 assert([lines[1][@"n"] isEqual:@1]&&[lines[1][@"result"] isEqual:@"ok"]&&[lines[1][@"left"][@"level_pct"] isEqual:@48.02]&&[lines[1][@"right"][@"pages"] count]==6&&[lines[1][@"t"] doubleValue]>1764633600);
 assert([lines[2][@"op"] isEqual:@"hold"]&&[lines[2][@"periods"] isEqual:@20]&&[lines[2][@"result"] isEqual:@"ok"]&&[lines[2][@"active"] isEqual:@1]&&[lines[2][@"reason_text"] isEqual:@"none"]);
 assert([lines[3][@"result"] isEqual:@"no_reply"]);
 assert([lines[4][@"result"] isEqual:@"not_sent"]&&lines[4][@"left"]==NSNull.null&&lines[4][@"right"]==NSNull.null);
 assert([lines[5][@"result"] isEqual:@"ok"]&&[lines[6][@"why"] isEqual:@"switch"]&&[lines[6][@"samples"] isEqual:@4]);
 assert([lines[0][@"time"] rangeOfString:@"T"].location!=NSNotFound&&[lines[0][@"time"] containsString:@"."]);
 /* No device ID, peer name or pairing data in the file. */
 NSString *text=[NSString stringWithContentsOfURL:rec.file encoding:NSUTF8StringEncoding error:nil];assert(![text containsString:g.peer]&&![text containsString:@"deviceId"]);
 /* A hold reply after the stop is not written; a second stop changes nothing. */
 [g.link releaseHold:nil];[rec stop:@"again"];assert(Lines(rec.file).count==7);
 /* A stop while a sample waits: the sample line first, then the stop line. */
 assert([rec startWithCaps:TD_CAPS_TMG19]&&rec.samples==1);g->g.mute=YES;[rec sampleNow];[rec stop:@"background"];assert(!rec.recording);[g.link cancel];g->g.mute=NO;
 lines=Lines(rec.file);assert([[lines valueForKey:@"type"] isEqual:(@[@"start",@"sample",@"sample",@"stop"])]&&[lines[3][@"why"] isEqual:@"background"]&&[lines[3][@"samples"] isEqual:@2]);
 /* The phone's capability bits count for only 300 s after a status sample; without them a sample asks for 4 pages
    only. The link keeps the bits of the connected glasses, and the
    recorder keeps the start line's page count, so the bits going stale changes nothing. */
 {assert([rec startWithCaps:g.link.caps]&&rec.samples==1);NSUInteger w=g.wires.count;
  g.caps=0;assert(g.link.caps==TD_CAPS_TMG19&&g.link.holdSupported);   /* stale: the remembered bits */
  [rec sampleNow];assert(g.wires.count==w+12);
  /* Even with the memory gone (forgetCaps) while the same glasses stay connected: the start line's 6 pages. */
  [g.link forgetCaps];assert(!g.link.caps&&!g.link.holdSupported);[rec sampleNow];assert(g.wires.count==w+24);
  /* Other glasses with no bits known: 4 pages are all the link may ask, and the sample says it is short. */
  g.peer=@"glasses-other";[rec sampleNow];assert(g.wires.count==w+32);
  [rec stop:@"switch"];g.peer=@"glasses-19";g.caps=TD_CAPS_TMG19;
  NSArray<NSDictionary *> *x=Lines(rec.file);
  assert([x[0][@"pages"] isEqual:@6]&&[x[1][@"result"] isEqual:@"ok"]&&[x[2][@"result"] isEqual:@"ok"]&&[x[3][@"result"] isEqual:@"ok"]);
  assert([x[2][@"left"][@"pages"] count]==6&&[x[3][@"right"][@"pages"] count]==6&&x[2][@"note"]==NSNull.null);
  assert([x[4][@"result"] isEqual:@"partial"]&&[x[4][@"note"] isEqual:@"fewer pages than the start line: left 4 of 6, right 4 of 6"]&&[x[4][@"left"][@"pages"] count]==4);
  NSString *t=[NSString stringWithContentsOfURL:rec.file encoding:NSUTF8StringEncoding error:nil];assert(![t containsString:@"glasses-other"]&&![t containsString:@"glasses-19"]);}
 /* A link without bits from another peer: the remembered ones do not carry over. */
 {Fixture *h=[Fixture new];assert(h.link.caps==TD_CAPS_TMG19);h.caps=0;h.peer=@"glasses-new";assert(!h.link.caps);h.peer=@"glasses-19";assert(h.link.caps==TD_CAPS_TMG19);}
 assert(TIOBatteryLogPages(&(TIOBatterySide){.have=0x0f})==4&&TIOBatteryLogPages(&(TIOBatterySide){.have=0x3f})==6);
 /* TMG20 glasses: 7 pages, and the limit's status from a QUERY (which changes nothing) inside each sample line; the
    query writes no line of its own. TMG19 samples carry no limit key. */
 assert(!lines[1][@"limit"]);
 {Fixture *k=[Fixture new];k.caps=TD_CAPS_TMG20;TIOBatteryRecorder *r2=[[TIOBatteryRecorder alloc]initWithLink:k.link directory:dir clock:now];
  [k.link limit:80 flags:0 done:k.cb];k->g.hold.limit.report_at=(uint32_t)k->g.ticks-3*10000u;k->g.hold.limit.report_byte=79;
  assert([r2 startWithCaps:k.link.caps]&&r2.samples==1&&k.wires.count==1+14+1&&k->g.hold.limit.target==80);
  TBQCommand q=Wire(k.wires.lastObject);assert(q.op==TBQ_OP_LIMIT&&q.flags==TBL_F_QUERY&&!q.target);
  /* Pages the glasses refuse: the sample says so, and no query follows. */
  k->g.blocked=YES;[r2 sampleNow];k->g.blocked=NO;
  [r2 stop:@"switch"];NSArray<NSDictionary *> *x=Lines(r2.file);
  assert([[x valueForKey:@"type"] isEqual:(@[@"start",@"sample",@"sample",@"stop"])]&&[x[0][@"pages"] isEqual:@7]&&[x[1][@"left"][@"pages"] count]==7&&[x[1][@"result"] isEqual:@"ok"]);
  NSDictionary *lim=x[1][@"limit"];
  assert([lim[@"query"] isEqual:@YES]&&[lim[@"result"] isEqual:@"ok"]&&[lim[@"armed_target"] isEqual:@80]&&[lim[@"charger_asked_s"] isEqual:@3]&&[lim[@"charger_answer_pct"] isEqual:@79]);
  assert([x[2][@"result"] isEqual:@"blocked"]&&!x[2][@"limit"]&&k.wires.count==1+14+1+1);   /* refused pages: no query after them */
 }
 /* Old files go: at most keepFiles remain. */
 rec.keepFiles=2;for(unsigned i=0;i<3;i++){clock+=2;assert([rec startWithCaps:TD_CAPS_TMG19]);[rec stop:@"switch"];}
 NSArray *files=[NSFileManager.defaultManager contentsOfDirectoryAtPath:dir.path error:nil];assert(files.count==2);
 [NSFileManager.defaultManager removeItemAtURL:dir error:nil];
}}
/* The app's lifecycle as UIKit posts it (UIApplicationState 0 active, 1 inactive, 2 background); the link's gate follows
   the state the way BatteryInfoUI.m sets it (TIOAppPresenceAllows). */
static void Life(Fixture *f,NSNotificationCenter *c,NSInteger state,NSString *name){f.allowed=TIOAppPresenceAllows(state);[c postNotificationName:name object:nil];}
/* The glasses' answer to the last command, given late (the fixture was muted when it was sent). */
static void Late(Fixture *f){TBAReply r;tba_service(&f->g.last,!f->g.blocked,ChipRead,&f->g,&r);[f.link consume:Event(r,f.peer)];}
/* An interruption is not a stop (AppPresence.h), wired as BatteryInfoUI.m wires it: the link's presence cancels on a real
   background, and the page's reads again when the app is active after one. */
static void Presence(void){@autoreleasepool{
 NSNotificationCenter *c=[NSNotificationCenter new];Fixture *f=[Fixture new];__block unsigned back=0;
 TIOAppPresence *link=[[TIOAppPresence alloc]initWithCenter:c left:^{[f.link cancel];} back:nil];
 TIOAppPresence *page=[[TIOAppPresence alloc]initWithCenter:c left:nil back:^{back++;[f.link readAll:f.cb];}];
 /* Control Center, a banner, a call or a permission alert: the readout under way finishes, and a new one goes out. */
 f->g.mute=YES;[f.link readAll:f.cb];assert(f.link.busy&&f.wires.count==1);
 Life(f,c,1,@"UIApplicationWillResignActiveNotification");assert(f.link.busy&&f.done==0&&!link.away);
 f->g.mute=NO;Late(f);assert(!f.link.busy&&f.done==1&&f.wires.count==12&&f.link.lastResult==TBA_R_OK&&f.link.known);
 [f.link readAll:f.cb];assert(f.done==2&&f.wires.count==24&&f.link.lastResult==TBA_R_OK);
 Life(f,c,0,@"UIApplicationDidBecomeActiveNotification");assert(!back&&f.wires.count==24);
 /* A real background: the readout ends at once, a late reply is dropped, nothing is asked from the background. */
 f->g.mute=YES;[f.link readAll:f.cb];assert(f.link.busy&&f.wires.count==25);
 Life(f,c,1,@"UIApplicationWillResignActiveNotification");assert(f.link.busy);
 Life(f,c,2,@"UIApplicationDidEnterBackgroundNotification");assert(link.away&&page.away&&!f.link.busy&&f.done==3&&f.link.lastResult==TIOBatteryResultNoReply);
 f->g.mute=NO;Late(f);assert(!f.link.busy&&f.wires.count==25);
 [f.link readAll:f.cb];assert(f.done==4&&f.wires.count==25&&[f.link.note isEqual:TIOText(@"battery.note.notNow")]);
 /* Active again after the background: the page reads again by itself, once. */
 Life(f,c,1,@"UIApplicationWillEnterForegroundNotification");assert(!back&&f.wires.count==25);
 Life(f,c,0,@"UIApplicationDidBecomeActiveNotification");assert(back==1&&!page.away&&f.done==5&&f.wires.count==37&&f.link.lastResult==TBA_R_OK&&f.link.known);
 Life(f,c,1,@"UIApplicationWillResignActiveNotification");Life(f,c,0,@"UIApplicationDidBecomeActiveNotification");assert(back==1&&f.wires.count==37);
}}
/* The level each side shows (the gauges and the Home card). The firmware keeps a side's LEVEL word after the
   charger goes and refreshes it only while that side charges, so off the charger the words are from the last charge
   and one may be NONE. A fresh readout's RepSOC comes first; a LEVEL word counts as fresh only while that side's WHY
   says it was just read (charging, held, low VCell). Old words never stand next to an empty side: they are shown only
   as a pair, marked as from the last charge. */
static void Query(Fixture *f){[f.link limit:0 flags:TBL_F_QUERY done:f.cb];assert(f.link.limitKnown);}
static void Levels(void){@autoreleasepool{
 /* Off the charger, the right chip's last read failed: LEFT holds the last charge's level, RIGHT is NONE; no readout. */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;TBLimit *m=&f->g.hold.limit;m->target=80;m->level_ok[0]=1;m->level[0]=0x4000;Query(f);
  assert([f.link limitWord:TBL_W_LEVEL_LEFT]==0x4000&&[f.link limitWord:TBL_W_LEVEL_RIGHT]==TBL_LEVEL_NONE&&[f.link limitWord:TBL_W_WHY_LEFT]==TBL_WHY_NO_SOURCE&&!f.link.known);
  TIOBatteryLevels v=TIOBatteryShownLevels(f.link);
  printf("levels stale-left-none-right: left %ld right %ld oldWords %d\n",(long)v.level[0],(long)v.level[1],v.oldWords);
  assert(v.level[0]<0&&v.level[1]<0);   /* never the left alone */
  /* Both words from the last charge: both shown, marked as such. */
  m->level_ok[1]=1;m->level[1]=0x3000;Query(f);v=TIOBatteryShownLevels(f.link);
  assert(v.level[0]==(NSInteger)TIOBatteryShownLevel(0x4000)&&v.level[1]==(NSInteger)TIOBatteryShownLevel(0x3000)&&v.oldWords);
  /* A readout: its RepSOC on both sides, the old words set aside. */
  [f.link readAll:f.cb];v=TIOBatteryShownLevels(f.link);
  printf("levels readout over stale words: left %ld right %ld oldWords %d\n",(long)v.level[0],(long)v.level[1],v.oldWords);
  assert(v.level[0]==(NSInteger)TIOBatteryShownLevel(0x3006)&&v.level[1]==(NSInteger)TIOBatteryShownLevel(0x7006)&&!v.oldWords);
  /* A readout whose right side gave no value: the left from it, the right empty, not the right's old word. */
  f->g.rightDead=YES;[f.link readAll:f.cb];v=TIOBatteryShownLevels(f.link);
  assert(v.level[0]==(NSInteger)TIOBatteryShownLevel(0x3006)&&v.level[1]<0&&!v.oldWords);f->g.rightDead=NO;}
 /* On the charger: words just read (WHY charging or held) count as fresh, each side on its own. */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;TBLimit *m=&f->g.hold.limit;m->target=80;
  for(unsigned c=0;c<2;c++){m->level_ok[c]=1;m->level[c]=c?0x5000:0x4000;f->g.hold.last[c]=(uint32_t)f->g.ticks;}
  m->why[0]=TBL_WHY_CHARGING;m->why[1]=TBL_WHY_HELD;Query(f);TIOBatteryLevels v=TIOBatteryShownLevels(f.link);
  assert(v.level[0]==(NSInteger)TIOBatteryShownLevel(0x4000)&&v.level[1]==(NSInteger)TIOBatteryShownLevel(0x5000)&&!v.oldWords);
  /* The right side's level could not be read this insertion (NO_LEVEL): its word is old, so it is not shown. */
  m->why[1]=TBL_WHY_NO_LEVEL;Query(f);v=TIOBatteryShownLevels(f.link);assert(v.level[0]==(NSInteger)TIOBatteryShownLevel(0x4000)&&v.level[1]<0&&!v.oldWords);
  /* The limit off: the glasses read no level, so the words may be days old: nothing from them. */
  m->target=0;m->why[0]=m->why[1]=TBL_WHY_CHARGING;Query(f);v=TIOBatteryShownLevels(f.link);assert(v.level[0]<0&&v.level[1]<0&&!v.oldWords);}
 /* Nothing known: nothing shown. */
 {Fixture *f=[Fixture new];TIOBatteryLevels v=TIOBatteryShownLevels(f.link);assert(v.level[0]<0&&v.level[1]<0&&!v.oldWords);}
 for(NSString *lang in @[@"en",@"zh"]){NSString *t=TIOTextForLanguage(@"battery.gauge.lastRead",lang);assert(t.length&&![t isEqual:@"battery.gauge.lastRead"]&&![t containsString:@"%"]);}
}}
/* A readout asks page 0 of both chips first, so one that ends early (the page left, a refusal, a missing
   reply) still has both sides' levels. */
static void ReadOrder(void){@autoreleasepool{
 /* Cancelled while the third page is out (LeaveScreen): both RepSOC words were read. */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;f->g.muteAfter=2;[f.link readAll:f.cb];assert(f.link.busy&&f.wires.count==3);[f.link cancel];
  TIOBatterySide l=[f.link side:0],r=[f.link side:1];uint16_t a=0,b=0;BOOL la=TIOBatteryWord(&l,TIOBatRepSOC,&a),rb=TIOBatteryWord(&r,TIOBatRepSOC,&b);
  printf("readall cancel after 2 pages: left %s right %s\n",la?"read":"none",rb?"read":"none");
  assert(f.done==1&&!f.link.busy&&la&&rb&&a==0x3006&&b==0x7006);
  TIOBatteryLevels v=TIOBatteryShownLevels(f.link);assert(v.level[0]>0&&v.level[1]>0&&!v.oldWords);}
 /* Refused (BLOCKED) at the third page: the same. */
 {Fixture *f=[Fixture new];f->g.blockAfter=2;[f.link readAll:f.cb];
  TIOBatterySide l=[f.link side:0],r=[f.link side:1];uint16_t w;
  assert(f.done==1&&!f.link.busy&&f.wires.count==3&&f.link.lastResult==TBA_R_BLOCKED&&TIOBatteryWord(&l,TIOBatRepSOC,&w)&&TIOBatteryWord(&r,TIOBatRepSOC,&w));}
 /* The order: L0 R0, then the left's other pages, then the right's (TMG20: 7 pages each). */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;[f.link readAll:f.cb];assert(f.wires.count==14&&f.link.lastResult==TBA_R_OK);
  for(unsigned i=0;i<14;i++){TBQCommand q=Wire(f.wires[i]);unsigned chip=i<2?i:(i-2)/6,page=i<2?0:1+(i-2)%6;assert(q.op==TBQ_OP_READ_PAGE&&q.chip==chip&&q.page==page);}}
}}
/* The Home card. It shows both sides or none: never one side next to an empty one. On a connection the phone
   asks page 0 of each chip (readLevels): the same two READ_PAGE frames a readout or a sample starts with, and nothing
   else. */
static void Card(void){@autoreleasepool{
 /* No readout; on the charger the left's level was just read, the right's read failed (NO_LEVEL, word NONE). */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;TBLimit *m=&f->g.hold.limit;m->target=80;m->level_ok[0]=1;m->level[0]=0x4000;
  for(unsigned c=0;c<2;c++)f->g.hold.last[c]=(uint32_t)f->g.ticks;
  m->why[0]=TBL_WHY_CHARGING;m->why[1]=TBL_WHY_NO_LEVEL;Query(f);assert(!f.link.known);
  TIOBatteryLevels v=TIOBatteryCardLevels(f.link);printf("home no readout, left word only: left %ld right %ld\n",(long)v.level[0],(long)v.level[1]);
  assert(v.level[0]<0&&v.level[1]<0);
  /* The connection read: L0 and R0, then both sides on the card. */
  NSUInteger n=f.wires.count;[f.link readLevels:f.cb];v=TIOBatteryCardLevels(f.link);
  printf("home after readLevels: frames %lu left %ld right %ld\n",(unsigned long)(f.wires.count-n),(long)v.level[0],(long)v.level[1]);
  assert(f.done==2&&!f.link.busy&&f.wires.count==n+2&&f.link.lastResult==TBA_R_OK&&f.link.known);
  for(unsigned i=0;i<2;i++){TBQCommand q=Wire(f.wires[n+i]);assert(q.op==TBQ_OP_READ_PAGE&&q.chip==i&&q.page==0&&!q.target&&!q.flags&&!q.periods);}
  assert(v.level[0]==(NSInteger)TIOBatteryShownLevel(0x3006)&&v.level[1]==(NSInteger)TIOBatteryShownLevel(0x7006)&&!v.oldWords);
  /* A dead right chip: the card shows neither side (the Battery page says "No value" for it). */
  f->g.rightDead=YES;[f.link forgetReadout];[f.link readLevels:f.cb];v=TIOBatteryCardLevels(f.link);assert(f.wires.count==n+4&&v.level[0]<0&&v.level[1]<0);f->g.rightDead=NO;}
 /* The same frames a readout starts with, byte for byte apart from the request number. */
 {Fixture *a=[Fixture new],*b=[Fixture new];[a.link readLevels:a.cb];[b.link readAll:b.cb];assert(a.wires.count==2);
  for(unsigned i=0;i<2;i++){NSMutableData *x=[a.wires[i] mutableCopy],*y=[b.wires[i] mutableCopy];TBQCommand qa=Wire(x),qb=Wire(y);qa.request=qb.request=0;
   uint8_t ra[32],rb[32];tbq_encode(ra,&qa);tbq_encode(rb,&qb);assert(!memcmp(ra,rb,32));}}
 /* Gates as in readAll: not allowed, no glasses, glasses without the readout: nothing sent. */
 {Fixture *f=[Fixture new];f.allowed=NO;[f.link readLevels:f.cb];assert(f.done==1&&!f.wires.count);}
 {Fixture *f=[Fixture new];f.peer=@"";[f.link readLevels:f.cb];assert(f.done==1&&!f.wires.count);}
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG13;[f.link readLevels:f.cb];assert(f.done==1&&!f.wires.count);}
 {Fixture *f=[Fixture new];f.caps=0;[f.link readLevels:f.cb];assert(f.done==1&&!f.wires.count);}   /* no capability sample yet: not tried */
 /* A page opened while it runs: the page's readout takes over at once and reads everything. */
 {Fixture *f=[Fixture new];f->g.muteAfter=1;[f.link readLevels:f.cb];assert(f.link.busy&&f.wires.count==2);f->g.muteAfter=0;
  [f.link readAll:f.cb];assert(f.done==2&&!f.link.busy&&f.wires.count==14&&f.link.lastResult==TBA_R_OK);
  TIOBatterySide s=[f.link side:1];assert(s.have==0x3f);}
 /* Busy with anything else (a page's readout, a hold, a LIMIT): nothing sent, done at once. */
 {Fixture *f=[Fixture new];f->g.mute=YES;[f.link readAll:nil];assert(f.link.busy);NSUInteger n=f.wires.count;[f.link readLevels:f.cb];assert(f.done==1&&f.wires.count==n&&f.link.busy);[f.link cancel];}
}}
/* A full charge that ran, then glasses off the charger for ten hours: its flag, if they still send it, is not one in force. */
static void FinishedFull(void){@autoreleasepool{
 Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;[f.link limit:80 flags:TBL_F_FULL_SET done:nil];assert(TIOBatteryLimitOffCharger(f.link)&&!TIOBatteryFullInForce(f.link));
 for(unsigned c=0;c<2;c++)assert(!tbl_keepalive(&f->g.hold,(int)c,f->g.ticks,TBL_SOURCE_BOX,ChipRead,&f->g,NULL));
 [f.link limit:0 flags:TBL_F_QUERY done:nil];assert(!TIOBatteryLimitOffCharger(f.link)&&TIOBatteryFullInForce(f.link));
 f->g.ticks+=360000000;[f.link limit:0 flags:TBL_F_QUERY done:nil];assert(TIOBatteryLimitOffCharger(f.link)&&!TIOBatteryFullInForce(f.link));
}}
/* The levels read's scheduler (TIOBatteryLevelsScheduler) on a manual clock: each `after` is queued and run by
   the test. */
@interface Later:NSObject
@property(nonatomic,strong) NSMutableArray<dispatch_block_t> *blocks;@property(nonatomic,strong) NSMutableArray<NSNumber *> *delays;
- (void(^)(NSTimeInterval,dispatch_block_t))after;- (BOOL)runOne;
@end
@implementation Later
- (instancetype)init{if((self=[super init])){_blocks=[NSMutableArray new];_delays=[NSMutableArray new];}return self;}
- (void(^)(NSTimeInterval,dispatch_block_t))after{__weak Later *w=self;return ^(NSTimeInterval t,dispatch_block_t b){[w.delays addObject:@(t)];[w.blocks addObject:[b copy]];};}
- (BOOL)runOne{if(!_blocks.count)return NO;dispatch_block_t b=_blocks.firstObject;[_blocks removeObjectAtIndex:0];b();return YES;}
@end
static void Scheduler(void){@autoreleasepool{
 /* A full readout finishes before the queued levels read fires: nothing is sent, every page stays. */
 {Fixture *f=[Fixture new];Later *later=[Later new];__block unsigned ended=0;
  TIOBatteryLevelsScheduler *sch=[[TIOBatteryLevelsScheduler alloc]initWithLink:f.link recording:^BOOL{return NO;} after:later.after done:^{ended++;}];
  [sch start:3 tries:3];[f.link readAll:f.cb];assert(f.wires.count==12);
  while([later runOne]){}
  TIOBatterySide l=[f.link side:0],r=[f.link side:1];
  printf("scheduler after readAll: frames %lu left have 0x%02x right have 0x%02x\n",(unsigned long)f.wires.count,l.have,r.have);
  assert(f.wires.count==12&&l.have==0x3f&&r.have==0x3f);
  /* readLevels itself leaves a known readout alone. */
  [f.link readLevels:f.cb];l=[f.link side:0];assert(f.wires.count==12&&l.have==0x3f);
  /* The glasses connect again (the same id): the readout is forgotten and the next start reads the levels. */
  [f.link forgetReadout];assert(!f.link.known);[sch start:3 tries:3];while([later runOne]){}
  assert(f.wires.count==14&&ended==1&&f.link.known);}
 /* Capability bits never known: 1 + tries looks, 4 s apart, nothing sent. */
 {Fixture *f=[Fixture new];f.caps=0;Later *later=[Later new];
  TIOBatteryLevelsScheduler *sch=[[TIOBatteryLevelsScheduler alloc]initWithLink:f.link recording:^BOOL{return NO;} after:later.after done:nil];
  [sch start:3 tries:3];unsigned looks=0;while([later runOne])looks++;
  assert(looks==4&&f.wires.count==0&&[later.delays isEqual:(@[@3,@4,@4,@4])]);
  /* The bits arrive during the retries: sent at the next look. */
  [later.delays removeAllObjects];[sch start:3 tries:3];[later runOne];f.caps=TD_CAPS_TMG19;[later runOne];assert(f.wires.count==2&&!later.blocks.count);}
 /* The log records: nothing sent, no retry. Another peer by the time it fires: nothing. A newer start replaces an older. */
 {Fixture *f=[Fixture new];Later *later=[Later new];__block BOOL rec=YES;
  TIOBatteryLevelsScheduler *sch=[[TIOBatteryLevelsScheduler alloc]initWithLink:f.link recording:^BOOL{return rec;} after:later.after done:nil];
  [sch start:3 tries:3];while([later runOne]){}assert(f.wires.count==0&&later.delays.count==1);
  rec=NO;[sch start:3 tries:3];f.peer=@"glasses-other";while([later runOne]){}assert(f.wires.count==0);
  f.peer=@"glasses-19";[sch start:3 tries:3];[sch start:1 tries:0];while([later runOne]){}assert(f.wires.count==2);}
 /* Busy: retried, sent once the link is free. */
 {Fixture *f=[Fixture new];Later *later=[Later new];f->g.mute=YES;[f.link hold:20 done:nil];assert(f.link.busy);
  TIOBatteryLevelsScheduler *sch=[[TIOBatteryLevelsScheduler alloc]initWithLink:f.link recording:^BOOL{return NO;} after:later.after done:nil];
  [sch start:3 tries:3];[later runOne];assert(f.wires.count==1&&later.blocks.count==1);[f.link cancel];f->g.mute=NO;[later runOne];assert(f.wires.count==3);}
}}
/* Each side takes the newer of the readout and the LIMIT reply; a word counts as just read only while its WHY
   says so and the reply is at most TIOBatteryLevelFreshSeconds old; a side whose level the glasses could not read
   says "No value"; with the limit off the words are not used. Manual clock. */
static void Ages(void){@autoreleasepool{
 assert(TIOBatteryLevelFreshSeconds==TBL_STALE_PERIODS*TBH_PERIOD_TICKS/10000.0);
 __block double t=1000;
 /* An off-charger readout at 40 %, then a reply on the charger: the newer reply's words; then a newer readout. */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;f.link.clock=^double{return t;};TBLimit *m=&f->g.hold.limit;
  [f.link readAll:f.cb];t+=5;m->target=80;
  for(unsigned c=0;c<2;c++){m->level_ok[c]=1;m->level[c]=c?0x5000:0x4000;m->why[c]=TBL_WHY_CHARGING;f->g.hold.last[c]=(uint32_t)f->g.ticks;}
  Query(f);TIOBatteryLevels v=TIOBatteryShownLevels(f.link);
  printf("age older readout, newer charging words: left %ld right %ld\n",(long)v.level[0],(long)v.level[1]);
  assert(v.level[0]==(NSInteger)TIOBatteryShownLevel(0x4000)&&v.level[1]==(NSInteger)TIOBatteryShownLevel(0x5000)&&!v.oldWords);
  t+=1;[f.link readAll:f.cb];v=TIOBatteryShownLevels(f.link);
  assert(v.level[0]==(NSInteger)TIOBatteryShownLevel(0x3006)&&v.level[1]==(NSInteger)TIOBatteryShownLevel(0x7006)&&!v.oldWords);}
 /* No readout. A charging reply is just read for 10 s; then its words are old: shown as a pair, marked. */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;f.link.clock=^double{return t;};TBLimit *m=&f->g.hold.limit;m->target=80;
  for(unsigned c=0;c<2;c++){m->level_ok[c]=1;m->level[c]=c?0x5000:0x4000;m->why[c]=TBL_WHY_CHARGING;f->g.hold.last[c]=(uint32_t)f->g.ticks;}
  Query(f);t+=10;TIOBatteryLevels v=TIOBatteryShownLevels(f.link);assert(v.level[0]>0&&v.level[1]>0&&!v.oldWords);
  t+=1;v=TIOBatteryShownLevels(f.link);printf("age charging reply 11 s old: left %ld right %ld oldWords %d\n",(long)v.level[0],(long)v.level[1],v.oldWords);
  assert(v.level[0]==(NSInteger)TIOBatteryShownLevel(0x4000)&&v.level[1]==(NSInteger)TIOBatteryShownLevel(0x5000)&&v.oldWords);
  /* A mixed reply: the left charging, the right's read failed (NO_LEVEL, NONE): the right says No value. */
  m->level_ok[1]=0;m->why[1]=TBL_WHY_NO_LEVEL;Query(f);v=TIOBatteryShownLevels(f.link);
  printf("age mixed reply: left %ld right %ld right no value %d\n",(long)v.level[0],(long)v.level[1],v.noValue[1]);
  assert(v.level[0]>0&&v.level[1]<0&&!v.noValue[0]&&v.noValue[1]&&!v.oldWords);
  /* The same with an old word left on the right (level_ok, but older than the glasses' stale time): not shown, No value. */
  m->level_ok[1]=1;Query(f);v=TIOBatteryShownLevels(f.link);assert(v.level[0]>0&&v.level[1]<0&&v.noValue[1]&&!v.oldWords);
  /* UNSAFE: No value too. */
  m->why[1]=TBL_WHY_UNSAFE;Query(f);v=TIOBatteryShownLevels(f.link);assert(v.level[1]<0&&v.noValue[1]);
  /* LOW_VCELL is a level just read; FULL_ONCE is not (the glasses read no level while charging to full). */
  m->why[0]=m->why[1]=TBL_WHY_LOW_VCELL;Query(f);v=TIOBatteryShownLevels(f.link);assert(v.level[0]>0&&v.level[1]>0&&!v.oldWords);
  /* A side left empty next to a fresh one (its word is not one just read) says why, as NO_LEVEL does. */
  m->why[1]=TBL_WHY_FULL_ONCE;Query(f);v=TIOBatteryShownLevels(f.link);
  printf("age mixed full-once: left %ld right %ld right no value %d\n",(long)v.level[0],(long)v.level[1],v.noValue[1]);
  assert(v.level[0]>0&&v.level[1]<0&&v.noValue[1]&&!v.noValue[0]&&!v.oldWords);
  {uint32_t was=f->g.hold.last[1];f->g.hold.last[1]=0;Query(f);assert([f.link limitWord:TBL_W_WHY_RIGHT]==TBL_WHY_NO_SOURCE);v=TIOBatteryShownLevels(f.link);
   printf("age mixed no-source: left %ld right %ld right no value %d\n",(long)v.level[0],(long)v.level[1],v.noValue[1]);
   assert(v.level[0]>0&&v.level[1]<0&&v.noValue[1]&&!v.oldWords);f->g.hold.last[1]=was;}
  m->why[0]=TBL_WHY_FULL_ONCE;Query(f);v=TIOBatteryShownLevels(f.link);assert(v.level[0]>0&&v.level[1]>0&&v.oldWords);
  /* The limit off: the glasses read no level, and the words may be days old: nothing from them. */
  m->target=0;Query(f);v=TIOBatteryShownLevels(f.link);printf("age limit off: left %ld right %ld\n",(long)v.level[0],(long)v.level[1]);
  assert(v.level[0]<0&&v.level[1]<0&&!v.oldWords&&!v.noValue[0]&&!v.noValue[1]);}
 /* A readout whose right side gave no value: No value on that side. */
 {Fixture *f=[Fixture new];f->g.rightDead=YES;[f.link readAll:f.cb];TIOBatteryLevels v=TIOBatteryShownLevels(f.link);assert(v.level[0]>0&&v.level[1]<0&&v.noValue[1]&&!v.noValue[0]);}
}}
/* A LIMIT, HOLD or RELEASE asked while the connection's levels read waits takes over at once, and so does a
   request queued on the battery log's whenIdle. */
static void Preempt(void){@autoreleasepool{
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;f->g.mute=YES;[f.link readLevels:f.cb];assert(f.link.busy&&f.wires.count==1);f->g.mute=NO;
  [f.link limit:80 flags:0 done:f.cb];
  printf("preempt limit during levels read: frames %lu last op %u limit known %d\n",(unsigned long)f.wires.count,(unsigned)Wire(f.wires.lastObject).op,f.link.limitKnown);
  assert(f.done==2&&!f.link.busy&&f.wires.count==2&&Wire(f.wires[1]).op==TBQ_OP_LIMIT&&f.link.limitKnown&&[f.link limitWord:TBL_W_TARGET]==80);}
 {Fixture *f=[Fixture new];f->g.mute=YES;[f.link readLevels:nil];f->g.mute=NO;[f.link hold:20 done:f.cb];
  assert(f.done==1&&f.wires.count==2&&Wire(f.wires[1]).op==TBQ_OP_HOLD&&f.link.holdKnown);
  f->g.mute=YES;[f.link forgetReadout];[f.link readLevels:nil];f->g.mute=NO;[f.link releaseHold:f.cb];assert(f.done==2&&Wire(f.wires.lastObject).op==TBQ_OP_RELEASE&&!f.link.busy);}
 /* A page readout is not taken over by a LIMIT: busy, nothing sent. */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;f->g.mute=YES;[f.link readAll:nil];[f.link limit:80 flags:0 done:f.cb];assert(f.done==1&&f.wires.count==1&&f.link.busy);[f.link cancel];}
 /* The battery log's queue (LimitSend goes through it) does not wait for a levels read. */
 {NSURL *dir=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"battery-preempt-%u",arc4random()]]];
  NSDate *(^now)(void)=^{return [NSDate dateWithTimeIntervalSince1970:1764633600];};
  Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;TIOBatteryRecorder *rec=[[TIOBatteryRecorder alloc]initWithLink:f.link directory:dir clock:now];
  f->g.mute=YES;[f.link readLevels:nil];f->g.mute=NO;__block BOOL ran=NO;
  [rec whenIdle:^{ran=YES;[f.link limit:80 flags:0 done:nil];}];
  printf("preempt whenIdle during levels read: ran %d\n",ran);
  assert(ran&&Wire(f.wires.lastObject).op==TBQ_OP_LIMIT&&f.link.limitKnown);
  [NSFileManager.defaultManager removeItemAtURL:dir error:nil];}
}}
/* A LIMIT reply that comes back after a readout (the Battery page reads, then sends the limit) beats it only
   with a word the glasses just read (WHY charging, held, low VCell). Off the charger the firmware keeps sending the last
   charge's level with WHY NO_SOURCE: that word never beats a readout, however new the reply. */
static void OldWords(void){@autoreleasepool{
 __block double t=2000;
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;f.link.clock=^double{return t;};TBLimit *m=&f->g.hold.limit;m->target=80;
  for(unsigned c=0;c<2;c++){m->level_ok[c]=1;m->level[c]=c?0x2100:0x2000;}   /* the last charge's levels; not fed: NO_SOURCE */
  [f.link readAll:f.cb];t+=1;Query(f);assert([f.link limitWord:TBL_W_WHY_LEFT]==TBL_WHY_NO_SOURCE&&f.link.limitAt>0);
  TIOBatteryLevels v=TIOBatteryShownLevels(f.link);
  printf("age no-source words after a readout: left %ld right %ld oldWords %d\n",(long)v.level[0],(long)v.level[1],v.oldWords);
  assert(v.level[0]==(NSInteger)TIOBatteryShownLevel(0x3006)&&v.level[1]==(NSInteger)TIOBatteryShownLevel(0x7006)&&!v.oldWords);
  /* FULL_ONCE (fed, no level read while charging to full): the readout too. */
  for(unsigned c=0;c<2;c++){f->g.hold.last[c]=(uint32_t)f->g.ticks;m->why[c]=TBL_WHY_FULL_ONCE;}
  t+=1;Query(f);v=TIOBatteryShownLevels(f.link);assert(v.level[0]==(NSInteger)TIOBatteryShownLevel(0x3006)&&v.level[1]==(NSInteger)TIOBatteryShownLevel(0x7006)&&!v.oldWords);
  /* A word just read (charging) after the readout still wins. */
  m->why[0]=m->why[1]=TBL_WHY_CHARGING;t+=1;Query(f);v=TIOBatteryShownLevels(f.link);
  assert(v.level[0]==(NSInteger)TIOBatteryShownLevel(0x2000)&&v.level[1]==(NSInteger)TIOBatteryShownLevel(0x2100)&&!v.oldWords);}
}}
/* Three cases, in the order the app produces them (a readout, then the LIMIT or QUERY that
   follows it): a word beats the readout only when it was just read, by its WHY and its age. */
static void AfterReadout(void){@autoreleasepool{
 __block double t=3000;
 for(unsigned k=0;k<2;k++){Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;f.link.clock=^double{return t;};TBLimit *m=&f->g.hold.limit;m->target=80;
  for(unsigned c=0;c<2;c++){m->level_ok[c]=1;m->level[c]=c?0x2100:0x2000;if(k){f->g.hold.last[c]=(uint32_t)f->g.ticks;m->why[c]=TBL_WHY_FULL_ONCE;}}
  [f.link readAll:f.cb];t+=0.3;Query(f);assert([f.link limitWord:TBL_W_WHY_LEFT]==(k?TBL_WHY_FULL_ONCE:TBL_WHY_NO_SOURCE));
  TIOBatteryLevels v=TIOBatteryShownLevels(f.link);
  printf("age readout then %s: left %ld right %ld oldWords %d\n",k?"FULL_ONCE":"NO_SOURCE",(long)v.level[0],(long)v.level[1],v.oldWords);
  assert(v.level[0]==(NSInteger)TIOBatteryShownLevel(0x3006)&&v.level[1]==(NSInteger)TIOBatteryShownLevel(0x7006)&&!v.oldWords);}
 /* A readout, a CHARGING reply (its words win), then 11 s: the readout again, not the old pair. */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;f.link.clock=^double{return t;};TBLimit *m=&f->g.hold.limit;m->target=80;
  for(unsigned c=0;c<2;c++){m->level_ok[c]=1;m->level[c]=c?0x2100:0x2000;f->g.hold.last[c]=(uint32_t)f->g.ticks;m->why[c]=TBL_WHY_CHARGING;}
  [f.link readAll:f.cb];t+=0.3;Query(f);TIOBatteryLevels v=TIOBatteryShownLevels(f.link);assert(v.level[0]==(NSInteger)TIOBatteryShownLevel(0x2000)&&!v.oldWords);
  t+=11;v=TIOBatteryShownLevels(f.link);
  printf("age readout then charging, 11 s on: left %ld right %ld oldWords %d\n",(long)v.level[0],(long)v.level[1],v.oldWords);
  assert(v.level[0]==(NSInteger)TIOBatteryShownLevel(0x3006)&&v.level[1]==(NSInteger)TIOBatteryShownLevel(0x7006)&&!v.oldWords);}
}}
/* A levels read counts only when both page 0 replies came back. Cut short (a LIMIT or HOLD, a cancel, the 3 s
   timeout, a failed send), it leaves the readout unknown and the scheduler tries again. */
static void ShortLevels(void){@autoreleasepool{
 /* A LIMIT before any page 0 reply: not known, a retry queued, which then reads both. */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;Later *later=[Later new];
  TIOBatteryLevelsScheduler *sch=[[TIOBatteryLevelsScheduler alloc]initWithLink:f.link recording:^BOOL{return NO;} after:later.after done:nil];
  f->g.mute=YES;[sch start:3 tries:3];[later runOne];assert(f.link.levelsReading&&f.wires.count==1);f->g.mute=NO;
  [f.link limit:80 flags:0 done:nil];
  printf("short levels read cut by a LIMIT: known %d readAt %d retry queued %lu\n",f.link.known,f.link.readAt!=nil,(unsigned long)later.blocks.count);
  assert(!f.link.known&&!f.link.readAt&&later.blocks.count==1);
  [later runOne];assert(f.link.known&&f.wires.count==4);TIOBatterySide l=[f.link side:0],r=[f.link side:1];assert((l.have&1)&&(r.have&1));}
 /* L0 back, R0 lost: the 3 s timeout. */
 {Fixture *f=[Fixture new];f->g.muteAfter=1;[f.link readLevels:f.cb];assert(f.link.busy&&f.wires.count==2);WaitIdle(f.link);
  printf("short levels read timed out: known %d\n",f.link.known);assert(f.done==1&&!f.link.known&&!f.link.readAt);}
 /* Cancelled (the app went to the background), and a send that failed. */
 {Fixture *f=[Fixture new];f->g.mute=YES;[f.link readLevels:f.cb];[f.link cancel];assert(f.done==1&&!f.link.known);}
 {Fixture *f=[Fixture new];f->g.failSend=YES;[f.link readLevels:f.cb];assert(f.done==1&&!f.link.busy&&!f.link.known);}
 /* A HOLD after L0 came back: not known either. */
 {Fixture *f=[Fixture new];f->g.muteAfter=1;[f.link readLevels:nil];f->g.muteAfter=0;[f.link hold:20 done:nil];assert(f.link.holdKnown&&!f.link.known);}
}}
/* The link drops and comes back (forgetReadout) while a read is under way: the read ends there, nothing it
   read before the drop is kept or shown, a late reply is dropped, and the next read works as usual. */
static void Bounce(void){@autoreleasepool{
 {Fixture *f=[Fixture new];f->g.muteAfter=3;[f.link readAll:f.cb];assert(f.link.busy&&f.wires.count==4);
  [f.link forgetReadout];
  printf("bounce during readAll: busy %d known %d done %u\n",f.link.busy,f.link.known,f.done);
  assert(!f.link.busy&&!f.link.known&&f.done==1);
  Late(f);assert(!f.link.known&&!f.link.busy);
  f->g.muteAfter=0;NSUInteger n=f.wires.count;[f.link readAll:f.cb];TIOBatterySide l=[f.link side:0],r=[f.link side:1];
  assert(f.done==2&&f.link.known&&f.wires.count==n+12&&l.have==0x3f&&r.have==0x3f&&f.link.lastResult==TBA_R_OK);}
 /* A levels read and a log sample (both staged): ended, nothing promoted, so the timeout cannot set known again. */
 for(int k=0;k<2;k++){Fixture *f=[Fixture new];f->g.muteAfter=2;if(k)[f.link sample:f.cb];else{f->g.muteAfter=1;[f.link readLevels:f.cb];}
  assert(f.link.busy);[f.link forgetReadout];assert(!f.link.busy&&!f.link.known&&f.done==1);Pass(TIOBatteryReplySeconds+0.3);assert(!f.link.known);}
}}
/* The glasses end a hold and turn the limit off on any request that fails their gate, a READ_PAGE included
   (battery_native.c:35). Any BLOCKED reply therefore leaves the last LIMIT reply unconfirmed (limitKnown NO, so no
   page says the limit is saved or held) and calls `refused`, where the app re-arms the chosen limit. */
static void Blocked(void){@autoreleasepool{
 for(int k=0;k<3;k++){Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;[f.link limit:80 flags:0 done:nil];assert(f.link.limitKnown&&[f.link limitWord:TBL_W_TARGET]==80);
  __block int refused=-1;__block unsigned calls=0;
  f.link.refused=^(uint8_t op,uint8_t flags,BOOL lost){(void)lost;(void)flags;refused=op;calls++;};   /* REFUSED-HOOK */
  f->g.blocked=YES;
  if(k==0)[f.link readLevels:nil];else if(k==1)[f.link sample:nil];else [f.link hold:20 done:nil];
  printf("blocked %s: limit confirmed %d refused op %d\n",k==0?"levels read":k==1?"sample":"hold",f.link.limitKnown,refused);
  assert(!f.link.limitKnown&&[f.link limitWord:TBL_W_TARGET]==0);
  assert(calls==1&&refused==(k==2?TBQ_OP_HOLD:TBQ_OP_READ_PAGE));   /* REFUSED-HOOK */
  /* The re-arm's LIMIT, once the gate passes, confirms it again. */
  f->g.blocked=NO;[f.link limit:80 flags:0 done:nil];assert(f.link.limitKnown&&[f.link limitWord:TBL_W_TARGET]==80);}
 /* A refused LIMIT reports its flags, so the app tells a log QUERY (re-arm) from a set (already retried). */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;__block uint8_t fl=0;f.link.refused=^(uint8_t op,uint8_t flags,BOOL lost){(void)lost;assert(op==TBQ_OP_LIMIT);fl=flags;};f->g.blocked=YES;   /* REFUSED-HOOK */
  [f.link limit:0 flags:TBL_F_QUERY done:nil];assert(fl==TBL_F_QUERY);}   /* REFUSED-HOOK */
}}
/* The scheduler on the app's real connection notifications (the same names and order, on a test center). The
   same glasses reconnecting after an explicit disconnect: the stock app's disconnect call clears the device id with
   no notification; the link comes up before the id is set again; then the id comes back, the same one. */
static NSString *const LinkName=@"TIOProtocolLinkDidChange",*const DeviceName=@"TIOProtocolDeviceDidChange",*const ActiveName=@"UIApplicationDidBecomeActiveNotification";
static void Reconnect(void){@autoreleasepool{
 NSNotificationCenter *c=[NSNotificationCenter new];__block NSInteger state=1;
 Fixture *f=[Fixture new];Later *later=[Later new];__block unsigned changed=0;
 TIOBatteryLevelsScheduler *sch=[[TIOBatteryLevelsScheduler alloc]initWithLink:f.link recording:^BOOL{return NO;} after:later.after done:^{changed++;}];
 f.peer=@"";[sch observe:c linkChanged:LinkName deviceChanged:DeviceName active:ActiveName linkState:^NSInteger{return state;}];
 /* First connection: the id is set; the levels read runs. */
 f.peer=@"glasses-19";[c postNotificationName:DeviceName object:nil];while([later runOne]){}assert(f.wires.count==2&&f.link.known);
 /* An explicit disconnect: id cleared (no notification), link down: the readout is forgotten. */
 f.peer=@"";state=0;[c postNotificationName:LinkName object:nil];assert(!f.link.known&&changed>=2);
 /* Link up with no id yet: nothing can start. Then the same id comes back. */
 state=1;[c postNotificationName:LinkName object:nil];while([later runOne]){}assert(f.wires.count==2);
 f.peer=@"glasses-19";[c postNotificationName:DeviceName object:nil];while([later runOne]){}
 printf("reconnect same id after disconnect: frames %lu known %d\n",(unsigned long)f.wires.count,f.link.known);
 assert(f.wires.count==4&&f.link.known);
 /* A short drop keeping the id: down, up, read again. A return to the app with a readout known: nothing. */
 state=0;[c postNotificationName:LinkName object:nil];state=1;[c postNotificationName:LinkName object:nil];while([later runOne]){}assert(f.wires.count==6&&f.link.known);
 [c postNotificationName:ActiveName object:nil];while([later runOne]){}assert(f.wires.count==6);
}}
/* Glasses worn for hours over a link that stays up: a return to the app reads page 0 of each side again once it is older than
   TIOBatteryOldSeconds, and nothing else does. */
static void OldLevels(void){@autoreleasepool{
 for(unsigned k=0;k<8;k++){@autoreleasepool{
  NSNotificationCenter *c=[NSNotificationCenter new];Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;Later *later=[Later new];__block double now=1000;f.link.clock=^{return now;};__block unsigned refused=0;
  TIOBatteryLevelsScheduler *sch=[[TIOBatteryLevelsScheduler alloc]initWithLink:f.link recording:^BOOL{return NO;} after:later.after done:nil];
  [sch observe:c linkChanged:LinkName deviceChanged:DeviceName active:ActiveName linkState:^NSInteger{return 1;}];f.link.refused=^(uint8_t op,uint8_t flags,BOOL lost){(void)flags;assert(op==TBQ_OP_READ_PAGE&&!lost);refused++;};
  [f.link readAll:nil];[f.link limit:80 flags:0 done:nil];assert(f.wires.count==15&&f.link.limitStateCurrent);
  TIOBatterySide was[2]={[f.link side:0],[f.link side:1]};NSDate *readAt=f.link.readAt;NSInteger before=TIOBatteryCardLevels(f.link).level[0];f->g.used=0x1000;NSUInteger n=15;
  /* Still fresh: a return sends nothing. */
  now+=TIOBatteryOldSeconds-1;[c postNotificationName:ActiveName object:nil];while([later runOne]){}assert(f.wires.count==n&&f.link.limitStateCurrent&&!f.link.levelsDue);
  /* An hour on, without a return to the app: nothing, also when the device id is set again. The limit's state is not shown any more. */
  now+=3600;[c postNotificationName:DeviceName object:nil];while([later runOne]){}assert(f.wires.count==n&&f.link.levelsDue&&!f.link.limitStateCurrent);
  if(k==1)f.allowed=NO;   /* a firmware stage */
  if(k==2)f->g.mute=YES;
  if(k==3)f->g.muteAfter=f->g.commands+1;   /* the left's page 0 back, the right's under way */
  if(k==4)f->g.blocked=YES;
  if(k==5)f->g.rightDead=YES;
  if(k==7){f.peer=@"";[c postNotificationName:ActiveName object:nil];assert(!later.blocks.count);f.peer=@"glasses-19";[c postNotificationName:DeviceName object:nil];while([later runOne]){}assert(f.wires.count==n);}   /* no glasses at the return */
  [c postNotificationName:ActiveName object:nil];if(k==6)[c postNotificationName:DeviceName object:nil];   /* the id set again before the read: it is still made */
  if(k==3){[later runOne];assert(f.link.levelsReading&&f.wires.count==n+2);f->g.muteAfter=0;[f.link limit:80 flags:0 done:nil];n+=3;   /* the LIMIT goes out at once; the readout is as it was, and read a little later */
   TIOBatterySide kept=[f.link side:0];assert(!memcmp(&kept,&was[0],sizeof kept)&&later.blocks.count==1);}
  unsigned looks=0;while([later runOne]){assert(++looks<9);if(k==2)WaitIdle(f.link);}
  NSUInteger sent=f.wires.count-n;TIOBatterySide is[2]={[f.link side:0],[f.link side:1]};printf("old levels %u: frames %lu refused %u\n",k,(unsigned long)sent,refused);
  assert(f.link.known&&!f.link.busy&&[f.link.readAt isEqual:readAt]);
  if(k==1||k==2||k==4){assert(sent==(k==1?0:4)&&refused==(k==4?4:0)&&!memcmp(is,was,sizeof is)&&f.link.levelsDue);   /* four tries at most, and the readout stays */
   f.allowed=YES;f->g.mute=f->g.blocked=NO;[c postNotificationName:DeviceName object:nil];while([later runOne]){}assert(f.wires.count==n+sent);continue;}   /* the return is over: only the next one reads */
  assert(sent==2&&!f.link.levelsDue&&f.link.limitStateCurrent==(k==3));
  for(unsigned s=0;s<2;s++){TBQCommand q=Wire(f.wires[n+s]);assert(q.op==TBQ_OP_READ_PAGE&&q.chip==s&&!q.page);
   assert(is[s].have==was[s].have&&is[s].at[0]==now&&!memcmp(is[s].valid+1,was[s].valid+1,TBA_PAGES-1)&&!memcmp(is[s].words+1,was[s].words+1,sizeof is[s].words-sizeof is[s].words[0])&&!memcmp(is[s].at+1,was[s].at+1,sizeof is[s].at-sizeof is[s].at[0]));}
  TIOBatteryLevels v=TIOBatteryShownLevels(f.link);uint16_t w;assert(v.level[0]>0&&v.level[0]<before&&TIOBatteryWord(&is[1],TIOBatRepSOC,&w)==(k!=5)&&TIOBatteryWord(&is[1],TIOBatNCycles,&w));
  [c postNotificationName:ActiveName object:nil];while([later runOne]){}assert(f.wires.count==n+2);
 }}
}}
/* A return to the app while the glasses are out of range (the id stays set, the link is down) sends nothing;
   the link coming up then reads. */
static void LinkDown(void){@autoreleasepool{
 NSNotificationCenter *c=[NSNotificationCenter new];__block NSInteger state=1;Fixture *f=[Fixture new];Later *later=[Later new];
 TIOBatteryLevelsScheduler *sch=[[TIOBatteryLevelsScheduler alloc]initWithLink:f.link recording:^BOOL{return NO;} after:later.after done:nil];
 [sch observe:c linkChanged:LinkName deviceChanged:DeviceName active:ActiveName linkState:^NSInteger{return state;}];
 state=0;[c postNotificationName:LinkName object:nil];[c postNotificationName:ActiveName object:nil];while([later runOne]){}
 printf("down link, return to the app: frames %lu\n",(unsigned long)f.wires.count);
 assert(f.wires.count==0&&!f.link.known);
 state=1;[c postNotificationName:LinkName object:nil];while([later runOne]){}assert(f.wires.count==2&&f.link.known);
 /* Unknown (no link event yet in this process): tried, as the stock app only sends over a live link. */
 {Fixture *g=[Fixture new];Later *l2=[Later new];TIOBatteryLevelsScheduler *s2=[[TIOBatteryLevelsScheduler alloc]initWithLink:g.link recording:^BOOL{return NO;} after:l2.after done:nil];
  [s2 observe:c linkChanged:@"x" deviceChanged:@"y" active:@"z" linkState:^NSInteger{return -1;}];[s2 start:1 tries:0];while([l2 runOne]){}assert(g.wires.count==2);}
}}
/* The "Last levels the glasses read" label through the real path: replies consumed by the link (readAll, a
   LIMIT), the card's levels and the line the page and the card show. */
static void Label(void){@autoreleasepool{
 NSString *label=TIOText(@"battery.gauge.lastRead");__block double t=4000;
 /* No readout, off the charger: the last charge's pair, labelled. */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;f.link.clock=^double{return t;};TBLimit *m=&f->g.hold.limit;m->target=80;
  for(unsigned c=0;c<2;c++){m->level_ok[c]=1;m->level[c]=c?0x2100:0x2000;}
  [f.link limit:80 flags:0 done:nil];TIOBatteryLevels v=TIOBatteryCardLevels(f.link);NSString *line=TIOBatteryLevelsLine(@"Not on a charger",v);
  assert(v.level[0]>0&&v.level[1]>0&&[line isEqual:[@"Not on a charger · " stringByAppendingString:label]]&&[TIOBatteryLevelsLine(nil,v) isEqual:label]);
  /* Then a readout (the page opens) and the LIMIT after it: the readout, no label. */
  t+=1;[f.link readAll:nil];t+=0.3;[f.link limit:80 flags:0 done:nil];v=TIOBatteryCardLevels(f.link);line=TIOBatteryLevelsLine(@"Not on a charger",v);
  printf("label after readout then limit: %s\n",line.UTF8String);
  assert([line isEqual:@"Not on a charger"]&&v.level[0]==(NSInteger)TIOBatteryShownLevel(0x3006));
  /* On the charger, just read: no label; 11 s later with no readout of its own... the readout again, still no label. */
  for(unsigned c=0;c<2;c++){f->g.hold.last[c]=(uint32_t)f->g.ticks;m->why[c]=TBL_WHY_CHARGING;}
  t+=1;[f.link limit:80 flags:0 done:nil];v=TIOBatteryCardLevels(f.link);assert(!v.oldWords&&v.level[0]==(NSInteger)TIOBatteryShownLevel(0x2000));
  t+=11;v=TIOBatteryCardLevels(f.link);assert(!v.oldWords&&[TIOBatteryLevelsLine(nil,v) length]==0&&v.level[0]==(NSInteger)TIOBatteryShownLevel(0x3006));}
}}
/* The Home card's line is its own:
   levels from the last charge show, and the line says they are the last ones read. Just-read levels show without it. */
static void CardOldLevels(void){@autoreleasepool{
 Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;TBLimit *m=&f->g.hold.limit;m->target=80;
 for(unsigned c=0;c<2;c++){m->level_ok[c]=1;m->level[c]=c?0x2100:0x2000;}
 [f.link limit:80 flags:0 done:nil];
 TIOBatteryLevels v=TIOBatteryCardLevels(f.link);assert(v.level[0]>0&&v.level[1]>0&&v.oldWords);
 assert([TIOBatteryLevelsLine(nil,v) isEqual:TIOText(@"battery.gauge.lastRead")]);
 for(unsigned c=0;c<2;c++){f->g.hold.last[c]=(uint32_t)f->g.ticks;m->why[c]=TBL_WHY_HELD;}
 [f.link limit:80 flags:0 done:nil];v=TIOBatteryCardLevels(f.link);assert(v.level[0]>0&&v.level[1]>0&&!v.oldWords&&![TIOBatteryLevelsLine(nil,v) length]);
}}
/* One redraw when a just-read word ages out, through the scheduler's `after`. */
static void AgeRedraw(void){@autoreleasepool{
 Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;Later *later=[Later new];__block unsigned redraws=0;TBLimit *m=&f->g.hold.limit;m->target=80;
 TIOBatteryLevelsScheduler *sch=[[TIOBatteryLevelsScheduler alloc]initWithLink:f.link recording:^BOOL{return NO;} after:later.after done:^{redraws++;}];
 for(unsigned c=0;c<2;c++){m->level_ok[c]=1;m->level[c]=0x4000;f->g.hold.last[c]=(uint32_t)f->g.ticks;m->why[c]=TBL_WHY_CHARGING;}
 [f.link limit:80 flags:0 done:nil];[sch limitAnswered];
 printf("age redraw queued: %lu delay %.2f\n",(unsigned long)later.blocks.count,later.delays.count?[later.delays.lastObject doubleValue]:-1.0);
 assert(later.blocks.count==1&&[later.delays.lastObject doubleValue]>TIOBatteryLevelFreshSeconds&&[later.delays.lastObject doubleValue]<TIOBatteryLevelFreshSeconds+1);
 /* A newer reply replaces it: the first does nothing, the second redraws once. */
 [f.link limit:80 flags:0 done:nil];[sch limitAnswered];while([later runOne]){}assert(redraws==1);
 /* A reply with no word just read (off the charger): no timer. */
 for(unsigned c=0;c<2;c++)f->g.hold.last[c]=0;[f.link limit:80 flags:0 done:nil];[sch limitAnswered];assert(!later.blocks.count&&redraws==1);
}}
/* The re-arm on the link's own events, with the app's armer (TIOChargeLimitArmer) and scheduler on manual
   clocks. */
static TIOChargeLimitSetting *ChosenSetting(NSString *suite,unsigned shown){[[NSUserDefaults new] removePersistentDomainForName:suite];
 TIOChargeLimitSetting *st=[[TIOChargeLimitSetting alloc]initWithDefaults:[[NSUserDefaults alloc]initWithSuiteName:suite]];st.shown=shown;return st;}
static unsigned Limits(Fixture *f,uint8_t target){unsigned n=0;for(NSData *d in f.wires){TBQCommand q=Wire(d);if(q.op==TBQ_OP_LIMIT&&q.target==target&&!(q.flags&TBL_F_QUERY))n++;}return n;}
static void Rearm(void){@autoreleasepool{
 NSNotificationCenter *c=[NSNotificationCenter new];
 /* A link bounce on the same id re-sends the chosen limit; a hold running keeps running, its value and the full
    charge request unchanged. */
 {__block NSInteger state=1;Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;Later *later=[Later new];TIOChargeLimitSetting *st=ChosenSetting(OwnSuite(@"org.turboio.addon.battery.rearm"),80);
  TIOChargeLimitArmer *armer=[[TIOChargeLimitArmer alloc]initWithLink:f.link setting:st whenIdle:^(dispatch_block_t b){b();} after:later.after capsRefresh:^BOOL{return NO;} changed:nil];
  TIOBatteryLevelsScheduler *sch=[[TIOBatteryLevelsScheduler alloc]initWithLink:f.link recording:^BOOL{return NO;} after:later.after done:nil];
  sch.cameUp=^{[armer linkUp];};f.link.refused=^(uint8_t op,uint8_t flags,BOOL lost){[armer refused:op flags:flags lost:lost];};
  [sch observe:c linkChanged:LinkName deviceChanged:DeviceName active:ActiveName linkState:^NSInteger{return state;}];
  [armer arm:0];while([later runOne]){}assert(Limits(f,80)==1&&[armer.armedPeer isEqual:f.peer]);
  [f.link hold:20 done:nil];uint32_t end=f->g.hold.end,fo=f->g.hold.limit.fo_req;assert(end&&f.link.holdKnown);
  state=0;[c postNotificationName:LinkName object:nil];state=1;[c postNotificationName:LinkName object:nil];while([later runOne]){}
  printf("rearm link bounce same id: limits sent %u hold end kept %d\n",Limits(f,80),f->g.hold.end==end);
  assert(Limits(f,80)==2&&f.link.limitKnown&&[f.link limitWord:TBL_W_TARGET]==80&&!armer.pending);
  assert(f->g.hold.end==end&&f->g.hold.limit.fo_req==fo&&f->g.hold.limit.target==80);
  /* Off chosen: a bounce sends nothing new. */
  st.shown=TIOBatteryLimitOff;NSUInteger n=f.wires.count;state=0;[c postNotificationName:LinkName object:nil];state=1;[c postNotificationName:LinkName object:nil];
  for(unsigned i=0;i<20&&[later runOne];i++){}
  NSUInteger limits=0;for(NSUInteger i=n;i<f.wires.count;i++)if(Wire(f.wires[i]).op==TBQ_OP_LIMIT)limits++;assert(limits==0);}
 /* A request sent while the link was down that gets no reply: the last LIMIT reply is dropped, refused (lost). */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;[f.link limit:80 flags:0 done:nil];assert(f.link.limitKnown);
  __block BOOL lost=NO;f.link.refused=^(uint8_t op,uint8_t flags,BOOL l){(void)op;(void)flags;lost=l;};
  f.link.linkState=^NSInteger{return 0;};f->g.mute=YES;[f.link readAll:nil];WaitIdle(f.link);
  printf("rearm no reply while down: limit confirmed %d lost %d\n",f.link.limitKnown,lost);
  assert(!f.link.limitKnown&&lost);
  /* The same with the link up: a lost reply says nothing about the limit. */
  f->g.mute=NO;[f.link limit:80 flags:0 done:nil];f.link.linkState=^NSInteger{return 1;};lost=NO;f->g.mute=YES;[f.link readAll:nil];WaitIdle(f.link);assert(f.link.limitKnown&&!lost);}
 /* Refused again and again (the gate stays shut): the re-arm is bounded and spaced. */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;Later *later=[Later new];TIOChargeLimitSetting *st=ChosenSetting(OwnSuite(@"org.turboio.addon.battery.rearm2"),80);
  TIOChargeLimitArmer *armer=[[TIOChargeLimitArmer alloc]initWithLink:f.link setting:st whenIdle:^(dispatch_block_t b){b();} after:later.after capsRefresh:^BOOL{return NO;} changed:nil];
  f.link.refused=^(uint8_t op,uint8_t flags,BOOL lost){[armer refused:op flags:flags lost:lost];};f->g.blocked=YES;
  for(unsigned round=0;round<20;round++){[f.link readAll:nil];for(unsigned i=0;i<500&&[later runOne];i++){}assert(!later.blocks.count);}
  double least=1e9;for(NSNumber *d in later.delays)least=MIN(least,d.doubleValue);
  printf("rearm blocked 20 times: limits sent %u least spacing %.0f s pending %d\n",Limits(f,80),least,armer.pending);
  assert(Limits(f,80)<=52&&least>=2&&armer.pending);}
}}
/* A log sample cut short by a link bounce must not see the previous sample's sides when it ends (the log
   writes its line from [link side:] in the sample's done). */
static void BounceSample(void){@autoreleasepool{
 Fixture *f=[Fixture new];[f.link sample:nil];assert(f.link.known);
 f->g.muteAfter=f->g.commands+1;__block BOOL knownAtDone=YES;__block uint8_t haveAtDone=0xff;__weak Fixture *w=f;
 [f.link sample:^{knownAtDone=w.link.known;TIOBatterySide s=[w.link side:0];haveAtDone=s.have;}];assert(f.link.busy);
 [f.link forgetReadout];
 printf("bounce sample done: known %d left have 0x%02x\n",knownAtDone,haveAtDone);
 assert(!knownAtDone&&haveAtDone==0&&!f.link.known);
}}
/* The battery log recording against glasses whose gate keeps refusing: every 5 s sample comes back BLOCKED.
   The re-arm stays within its per-connection bound (52 LIMITs, at least 2 s apart). */
static void SampleBound(void){@autoreleasepool{
 Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;Later *later=[Later new];TIOChargeLimitSetting *st=ChosenSetting(OwnSuite(@"org.turboio.addon.battery.rearm3"),80);
 TIOChargeLimitArmer *armer=[[TIOChargeLimitArmer alloc]initWithLink:f.link setting:st whenIdle:^(dispatch_block_t b){b();} after:later.after capsRefresh:^BOOL{return NO;} changed:nil];
 f.link.refused=^(uint8_t op,uint8_t flags,BOOL lost){[armer refused:op flags:flags lost:lost];};f->g.blocked=YES;
 unsigned samples=0;for(unsigned round=0;round<60;round++){[f.link sample:nil];samples++;for(unsigned i=0;i<500&&[later runOne];i++){}}
 double least=1e9;for(NSNumber *d in later.delays)least=MIN(least,d.doubleValue);
 printf("rearm log samples blocked %u times: limits sent %u least spacing %.0f s pending %d\n",samples,Limits(f,80),least,armer.pending);
 assert(Limits(f,80)<=52&&least>=2&&armer.pending&&!later.blocks.count);
}}
/* The stock app's disconnect call clears the id with no notification; the link comes up while it is empty,
   then the same id is set again. Exactly one LIMIT goes out: the chosen target, no FULL flag. */
static void SameIdBack(void){@autoreleasepool{
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;Later *later=[Later new];TIOChargeLimitSetting *st=ChosenSetting(OwnSuite(@"org.turboio.addon.battery.sameid"),80);
  TIOChargeLimitArmer *armer=[[TIOChargeLimitArmer alloc]initWithLink:f.link setting:st whenIdle:^(dispatch_block_t b){b();} after:later.after capsRefresh:^BOOL{return NO;} changed:nil];
  f.link.limitAnswered=^(const uint16_t *words){[armer answered:words];};   /* as the app wires it */
  [armer noteDevice];[armer arm:0];while([later runOne]){}assert(Limits(f,80)==1);
  [f.link hold:20 done:nil];uint32_t end=f->g.hold.end,fo=f->g.hold.limit.fo_req;NSUInteger n=f.wires.count;
  f.peer=@"";[armer linkUp];while([later runOne]){}
  printf("rearm same id back: pending after empty link up %d\n",armer.pending);
  assert(armer.pending&&f.wires.count==n);
  f.peer=@"glasses-19";[armer deviceSet];while([later runOne]){}
  unsigned limits=0;for(NSUInteger i=n;i<f.wires.count;i++){TBQCommand q=Wire(f.wires[i]);if(q.op==TBQ_OP_LIMIT){limits++;assert(q.target==80&&!(q.flags&(TBL_F_FULL_SET|TBL_F_FULL_CLEAR|TBL_F_QUERY)));}}
  printf("rearm same id back: limits sent %u\n",limits);
  assert(limits==1&&!armer.pending&&[armer.armedPeer isEqual:@"glasses-19"]&&f->g.hold.end==end&&f->g.hold.limit.fo_req==fo);
  /* Armed already: the same id set again sends nothing. */
  n=f.wires.count;[armer deviceSet];while([later runOne]){}assert(f.wires.count==n);
  /* Off chosen: the same order sends nothing. */
  st.shown=TIOBatteryLimitOff;f.peer=@"";[armer linkUp];f.peer=@"glasses-19";[armer deviceSet];while([later runOne]){}assert(f.wires.count==n);}
 /* The id event lands during refused rounds: at most 52 LIMITs after the link-up, none closer than 2 s. */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;Later *later=[Later new];TIOChargeLimitSetting *st=ChosenSetting(OwnSuite(@"org.turboio.addon.battery.sameid2"),80);
  TIOChargeLimitArmer *armer=[[TIOChargeLimitArmer alloc]initWithLink:f.link setting:st whenIdle:^(dispatch_block_t b){b();} after:later.after capsRefresh:^BOOL{return NO;} changed:nil];
  f.link.refused=^(uint8_t op,uint8_t flags,BOOL lost){[armer refused:op flags:flags lost:lost];};[armer noteDevice];f->g.blocked=YES;
  f.peer=@"";[armer linkUp];f.peer=@"glasses-19";
  for(unsigned round=0;round<20;round++){if(round==5||round==6)[armer deviceSet];[f.link sample:nil];for(unsigned i=0;i<500&&[later runOne];i++){}}
  double least=1e9;for(NSNumber *d in later.delays)least=MIN(least,d.doubleValue);
  printf("rearm same id during refusals: limits sent %u least spacing %.0f s\n",Limits(f,80),least);
  assert(Limits(f,80)<=52&&least>=2&&armer.pending);}
}}
/* A Battery page readout cut short before both page 0 replies (Back, the background, a refused or missing page
   0) leaves the readout the card showed before: the card keeps both sides. */
static void CutReadout(void){@autoreleasepool{
 for(unsigned k=0;k<3;k++){Fixture *f=[Fixture new];
  [f.link readLevels:nil];TIOBatteryLevels v=TIOBatteryCardLevels(f.link);assert(f.link.known&&v.level[0]>0&&v.level[1]>0);
  if(k<2){f->g.muteAfter=f->g.commands+k;[f.link readAll:nil];assert(f.link.busy);[f.link cancel];}
  else{f->g.blocked=YES;[f.link readAll:nil];f->g.blocked=NO;}
  v=TIOBatteryCardLevels(f.link);
  printf("cut readout after %u page 0 replies%s: known %d card left %ld right %ld\n",k<2?k:0,k==2?" (BLOCKED)":"",f.link.known,(long)v.level[0],(long)v.level[1]);
  assert(f.link.known&&v.level[0]==(NSInteger)TIOBatteryShownLevel(0x3006)&&v.level[1]==(NSInteger)TIOBatteryShownLevel(0x7006));
  /* A readout that gets both page 0 replies replaces it as before. */
  f->g.muteAfter=f->g.commands+2;[f.link readAll:nil];[f.link cancel];TIOBatterySide l=[f.link side:0];assert(f.link.known&&l.have==0x01);}
 /* No readout before: a cut-short one leaves nothing known, so the scheduler's next levels read can fill the card. */
 {Fixture *f=[Fixture new];f->g.mute=YES;[f.link readAll:nil];[f.link cancel];assert(!f.link.known);f->g.mute=NO;[f.link readLevels:nil];assert(f.link.known);}
}}
/* With the limit chosen Off, a BLOCKED reply sends nothing, leaves the row as it was and the counters alone. */
static void OffBlocked(void){@autoreleasepool{
 Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;Later *later=[Later new];TIOChargeLimitSetting *st=ChosenSetting(OwnSuite(@"org.turboio.addon.battery.offblocked"),TIOBatteryLimitOff);
 TIOChargeLimitArmer *armer=[[TIOChargeLimitArmer alloc]initWithLink:f.link setting:st whenIdle:^(dispatch_block_t b){b();} after:later.after capsRefresh:^BOOL{return NO;} changed:nil];
 f.link.refused=^(uint8_t op,uint8_t flags,BOOL lost){[armer refused:op flags:flags lost:lost];};f->g.blocked=YES;
 for(unsigned i=0;i<5;i++){[f.link sample:nil];while([later runOne]){}}
 unsigned limits=0;for(NSData *d in f.wires)if(Wire(d).op==TBQ_OP_LIMIT)limits++;
 printf("off blocked: limits sent %u pending %d\n",limits,armer.pending);
 assert(limits==0&&!armer.pending&&!armer.note);
}}
static void NextArms(void){@autoreleasepool{
 for(unsigned scenario=2;scenario<=5;scenario++){
  Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;Later *timer=[Later new],*idle=[Later new];
  TIOChargeLimitSetting *st=ChosenSetting(OwnSuite(@"org.turboio.addon.battery.next"),80);
  TIOChargeLimitArmer *a=[[TIOChargeLimitArmer alloc]initWithLink:f.link setting:st whenIdle:^(dispatch_block_t b){
   if(scenario==2)[idle.blocks addObject:[b copy]];else b();
  } after:timer.after capsRefresh:nil changed:nil];
  f.link.limitAnswered=^(const uint16_t *words){[a answered:words];};
  BOOL ok=NO;
  if(scenario==2){
   [a arm:0];[timer runOne];[a arm:0];[timer runOne];
   [idle runOne];unsigned stale=Limits(f,80);
   [a send:0 link:f.link setting:st whenIdle:^(dispatch_block_t b){b();} done:nil];[idle runOne];
   printf("queued LIMIT: stale %u, total %u\n",stale,Limits(f,80));ok=!stale&&Limits(f,80)==1;
  }else if(scenario==3){
   [a refused:TBQ_OP_READ_PAGE flags:0 lost:NO];[a armLater];[timer runOne];
   printf("fast timer: sets %u\n",Limits(f,80));ok=Limits(f,80)==1;
  }else if(scenario==4){
   f->g.blocked=YES;__block double now=100;f.link.clock=^{return now;};[a linkUp];while([timer runOne]){}
   uint16_t off[TBA_WORDS]={0};
   for(unsigned i=0;i<6;i++){now+=31;[a answered:off];while([timer runOne]){}[a arm:2];while([timer runOne]){}}
   printf("resync and foreground: sets %u\n",Limits(f,80));ok=Limits(f,80)<=52;
  }else{
   f.link.linkState=^NSInteger{return 1;};[a arm:0];while([timer runOne]){}
   f->g.mute=YES;[f.link readAll:nil];f->g.hold.limit.target=0;f->g.mute=NO;WaitIdle(f.link);
   while([timer runOne]){}
   TBQCommand q=f.wires.count>2?Wire(f.wires[2]):(TBQCommand){0};
   printf("up timeout: query %d, target %u, frames %lu\n",q.flags==TBL_F_QUERY,f->g.hold.limit.target,(unsigned long)f.wires.count);
   ok=q.op==TBQ_OP_LIMIT&&q.flags==TBL_F_QUERY&&q.target==0&&f->g.hold.limit.target==80&&f.wires.count==4;
  }
  assert(ok);
 }
}}
static void ReviewedArms(void){@autoreleasepool{
 for(unsigned k=0;k<5;k++){
  Fixture *f=[Fixture new];f.caps=k==3?0:TD_CAPS_TMG20;
  Later *timer=[Later new],*idle=[Later new];f.link.clock=^double{return 1234;};
  TIOChargeLimitSetting *st=ChosenSetting(OwnSuite(@"org.turboio.addon.battery.review"),80);
  TIOChargeLimitArmer *a=[[TIOChargeLimitArmer alloc]initWithLink:f.link setting:st whenIdle:^(dispatch_block_t b){
   if(k==2||k==4)[idle.blocks addObject:[b copy]];else b();
  } after:timer.after capsRefresh:^BOOL{return YES;} changed:nil];
  f.link.linkState=^NSInteger{return 1;};
  f.link.refused=^(uint8_t op,uint8_t flags,BOOL lost){[a refused:op flags:flags lost:lost];};
  f.link.limitAnswered=^(const uint16_t *words){[a answered:words];};
  NSString *label;unsigned got;
  if(k<2){
   // A recent resync arms the second case; its 30 s throttle is still in effect.
   if(k){uint16_t off[TBA_WORDS]={0};[a answered:off];}else [a arm:0];
   while([timer runOne]){}
   f->g.hold.limit.target=0;f->g.mute=YES;[f.link readAll:nil];f->g.mute=NO;f->g.blocked=!k;WaitIdle(f.link);
   f->g.blocked=NO;while([timer runOne]){}
   got=Limits(f,80)-1;label=k?@"differing probe under throttle":@"blocked probe";
  }else if(k<4){
   [a refused:TBQ_OP_READ_PAGE flags:0 lost:NO];[timer runOne];[a armLater];
   if(k==2)[idle runOne];else{f.caps=TD_CAPS_TMG20;[timer runOne];}
   got=Limits(f,80);label=k==2?@"fast arm waiting for idle":@"fast arm waiting for caps";
  }else{
   [a arm:0];[timer runOne];st.shown=60;
   [a send:0 link:f.link setting:st whenIdle:^(dispatch_block_t b){[idle.blocks addObject:[b copy]];} done:nil];
   [a arm:2];while([idle runOne]){}
   got=Limits(f,60);label=@"queued user choice 60";
  }
  printf("%s: sets %u\n",label.UTF8String,got);assert(got==1);
 }
}}
/* One accepted unlock gives at most one status question and one LIMIT, whatever comes back. The armer is wired as the
   app wires it; every `after` is run to its end, so a retry, a resync, a status check or a 30 s try would show. */
static void AfterUnlock(void){@autoreleasepool{
 enum {Lost,Known,Has,Restarted,Off,Unset,OldFirmware,NoAnswer,FileBusy,Flash,FlashLater,Blocked,Unsafe,Silent,SilentDown,SendFails,OtherValue,OtherGlasses,Reconnected,OffLater,Cases};
 static const char *names[Cases]={"limit lost, abilities not known","abilities known","glasses have it","restarted without a link event","100 % chosen","nothing chosen","firmware without the limit","question not answered","question not sent","flash started","flash started after the question","command refused","command unsafe","command not answered","command not answered, link down","command not sent","answered with another level","other glasses after the question","reconnected after the question","100 % chosen after the question"};
 NSString *suite=OwnSuite(@"org.turboio.addon.battery.unlock");
 for(unsigned k=0;k<Cases;k++){
  Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;Later *later=[Later new];
  TIOChargeLimitSetting *st=ChosenSetting(suite,k==Off?TIOBatteryLimitOff:80);if(k==Unset)[[[NSUserDefaults alloc]initWithSuiteName:suite]removeObjectForKey:@"chargeLimitShown"];
  assert(st.chosen==(k!=Unset));
  __block unsigned asked=0;__weak Fixture *w=f;
  TIOChargeLimitArmer *armer=[[TIOChargeLimitArmer alloc]initWithLink:f.link setting:st whenIdle:^(dispatch_block_t b){b();} after:later.after
   capsRefresh:^BOOL{asked++;if(k==FileBusy)return NO;if(k!=NoAnswer)w.caps=k==OldFirmware?TD_CAPS_TMG19:TD_CAPS_TMG20;return YES;} changed:nil];
  f.link.limitAnswered=^(const uint16_t *words){uint16_t w[TBA_WORDS];memcpy(w,words,sizeof w);if(k==OtherValue)w[TBL_W_TARGET]=60;[armer answered:w];};
  f.link.refused=^(uint8_t op,uint8_t flags,BOOL lost){[armer refused:op flags:flags lost:lost];};
  f.link.linkState=^NSInteger{return k==SilentDown?0:1;};[armer noteDevice];
  if(k==Has||k==Restarted){[armer arm:0];while([later runOne]){}assert(f->g.hold.limit.target==80&&!armer.pending);if(k==Restarted)f->g.hold.limit.target=0;}
  else if(k!=Known){f.caps=0;[f.link forgetCaps];}
  unsigned wantAsked=k==Known||k==Has||k==Restarted||k==Off||k==Unset||k==Flash?0:1;
  NSUInteger before=f.wires.count;
  f.allowed=k!=Flash;f->g.blocked=k==Blocked;f->g.unsafe=k==Unsafe;f->g.mute=k==Silent||k==SilentDown;f->g.failSend=k==SendFails;
  [armer unlocked];
  if(wantAsked&&k!=FileBusy)assert([later.delays.lastObject isEqual:@4]);   /* the answer to the question gets 4 s */
  if(k==FlashLater)f.allowed=NO;
  if(k==OffLater)st.shown=TIOBatteryLimitOff;
  if(k==OtherGlasses)f.peer=@"other-glasses";
  if(k==Reconnected){st.shown=TIOBatteryLimitOff;[armer linkUp];st.shown=80;[armer newPeer];}
  unsigned ran=0;while([later runOne])assert(++ran<50);
  if(f.link.busy){WaitIdle(f.link);while([later runOne])assert(++ran<50);}
  unsigned sets=0,others=0;for(NSUInteger i=before;i<f.wires.count;i++){TBQCommand q=Wire(f.wires[i]);if(q.op==TBQ_OP_LIMIT&&q.target==80&&!q.flags)sets++;else others++;}
  unsigned wantSets=k==Lost||k==Known||k==Has||k==Restarted||(k>=Blocked&&k<=SendFails)||k==OtherValue?1:0;
  printf("unlock, %s: questions %u commands %u others %u pending %d\n",names[k],asked,sets,others,armer.pending);
  assert(asked==wantAsked&&sets==wantSets&&!others);
  if(k==Lost||k==Known||k==Has||k==Restarted)assert(f->g.hold.limit.target==80&&!armer.pending&&[armer.armedPeer isEqual:f.peer]);
  else if(k==FlashLater)assert(!armer.pending);   /* stopped before the send, not refused by the link */
  else if(wantSets)assert(armer.pending);   /* the row says Not saved, with Retry */
 }
 /* Two unlocks before the question is answered: the later one counts, one command in all. */
 {Fixture *f=[Fixture new];f.caps=0;Later *later=[Later new];TIOChargeLimitSetting *st=ChosenSetting(suite,80);__weak Fixture *w=f;
  TIOChargeLimitArmer *armer=[[TIOChargeLimitArmer alloc]initWithLink:f.link setting:st whenIdle:^(dispatch_block_t b){b();} after:later.after capsRefresh:^BOOL{return YES;} changed:nil];
  [armer unlocked];[armer unlocked];w.caps=TD_CAPS_TMG20;while([later runOne]){}assert(Limits(f,80)==1);}
 /* The re-arm's ten tries used up while the glasses were locked: the unlock sends the limit. */
 {Fixture *f=[Fixture new];f.caps=0;Later *later=[Later new];TIOChargeLimitSetting *st=ChosenSetting(suite,80);__weak Fixture *w=f;__block BOOL locked=YES;__block unsigned asked=0;
  TIOChargeLimitArmer *armer=[[TIOChargeLimitArmer alloc]initWithLink:f.link setting:st whenIdle:^(dispatch_block_t b){b();} after:later.after capsRefresh:^BOOL{asked++;if(!locked)w.caps=TD_CAPS_TMG20;return YES;} changed:nil];
  f.link.limitAnswered=^(const uint16_t *words){[armer answered:words];};
  [armer arm:5];while([later runOne]){}assert(asked==11&&!f.wires.count&&armer.pending);
  locked=NO;while([later runOne]){}assert(!f.wires.count);
  [armer unlocked];while([later runOne]){}printf("unlock after ten tries: questions %u commands %u\n",asked-11,Limits(f,80));
  assert(asked==12&&f.wires.count==1&&Limits(f,80)==1&&f->g.hold.limit.target==80&&!armer.pending);}
 /* Fast and slow tries all used up: a return to the app does nothing. The unlock sends once; when that LIMIT is refused,
    the next three returns to the app send up to 4 times each, because the unlock gave the fast re-arms back, and only those. */
 {Fixture *f=[Fixture new];f.caps=0;Later *later=[Later new];TIOChargeLimitSetting *st=ChosenSetting(suite,80);__weak Fixture *w=f;__block BOOL locked=YES;
  TIOChargeLimitArmer *armer=[[TIOChargeLimitArmer alloc]initWithLink:f.link setting:st whenIdle:^(dispatch_block_t b){b();} after:later.after capsRefresh:^BOOL{if(!locked)w.caps=TD_CAPS_TMG20;return YES;} changed:nil];
  f.link.limitAnswered=^(const uint16_t *words){[armer answered:words];};
  for(unsigned i=0;i<6;i++){[armer arm:2];while([later runOne]){}}
  locked=NO;[armer arm:2];while([later runOne]){}assert(!f.wires.count);   /* used up: the return is silent */
  f->g.blocked=YES;[armer unlocked];while([later runOne]){}assert(Limits(f,80)==1&&f.wires.count==1&&armer.pending);
  for(unsigned i=0;i<4;i++){unsigned had=Limits(f,80);[armer arm:2];while([later runOne]){}
   printf("unlock with all tries used up, refused, then return %u to the app: commands %u\n",i+1,Limits(f,80)-had);assert(Limits(f,80)-had==(i<3?4:0)&&armer.pending);}
  [armer unlocked];while([later runOne]){}f->g.blocked=NO;[armer arm:2];while([later runOne]){}
  assert(Limits(f,80)==15&&f->g.hold.limit.target==80&&!armer.pending);}
 /* An unlock doesn't end the 30 s pause between two resyncs: an answer with another level right after it schedules nothing. */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;Later *later=[Later new];TIOChargeLimitSetting *st=ChosenSetting(suite,80);uint16_t other[TBA_WORDS]={0};other[TBL_W_TARGET]=60;
  TIOChargeLimitArmer *armer=[[TIOChargeLimitArmer alloc]initWithLink:f.link setting:st whenIdle:^(dispatch_block_t b){b();} after:later.after capsRefresh:^BOOL{return YES;} changed:nil];
  f.link.limitAnswered=^(const uint16_t *words){[armer answered:words];};
  [armer answered:other];assert(later.blocks.count==1);while([later runOne]){}assert(!armer.pending);
  [armer unlocked];while([later runOne]){}NSUInteger n=later.delays.count;[armer answered:other];assert(armer.pending&&later.delays.count==n);}
}}
/* A chosen setting that did not reach the glasses is still owed: off after a link that came back, and any level whose
   re-send failed although the glasses had taken it before. */
static void Unsent(void){@autoreleasepool{
 /* 80 is in force, the link goes, 100 % (off) is chosen, and every try is used up without a link. The link coming back
    (with the id still set, or with the id set after it) sends off once; later link-ups send nothing more. */
 for(unsigned idLater=0;idLater<2;idLater++){
  Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;Later *later=[Later new];TIOChargeLimitSetting *st=ChosenSetting(OwnSuite(@"org.turboio.addon.battery.unsent"),80);
  TIOChargeLimitArmer *a=[[TIOChargeLimitArmer alloc]initWithLink:f.link setting:st whenIdle:^(dispatch_block_t b){b();} after:later.after capsRefresh:^BOOL{return NO;} changed:nil];
  f.link.limitAnswered=^(const uint16_t *words){[a answered:words];};f.link.refused=^(uint8_t op,uint8_t flags,BOOL lost){[a refused:op flags:flags lost:lost];};
  [a noteDevice];[a arm:0];while([later runOne]){}assert(f->g.hold.limit.target==80&&!a.pending);
  f->g.failSend=YES;st.shown=TIOBatteryLimitOff;__weak TIOChargeLimitArmer *w=a;
  [a send:0 link:f.link setting:st whenIdle:^(dispatch_block_t b){b();} done:^(BOOL ok){if(!ok)[w armLater];}];
  while([later runOne]){}for(unsigned i=0;i<4;i++){[a arm:2];while([later runOne]){}}
  assert(a.pending&&f->g.hold.limit.target==80);
  f->g.failSend=NO;[a arm:2];while([later runOne]){}assert(f->g.hold.limit.target==80);   /* used up: a return to the app is silent */
  NSUInteger n=f.wires.count;
  if(idLater){f.peer=@"";[a linkUp];while([later runOne]){}assert(f.wires.count==n&&a.pending);f.peer=@"glasses-19";[a deviceSet];}else [a linkUp];
  while([later runOne]){}
  printf("unsent off, link back%s: sent %lu, glasses at %u, pending %d\n",idLater?" before the id":"",(unsigned long)(f.wires.count-n),f->g.hold.limit.target,a.pending);
  assert(f.wires.count==n+1&&f->g.hold.limit.target==0&&!a.pending);TBQCommand q=Wire(f.wires.lastObject);assert(q.op==TBQ_OP_LIMIT&&!q.target&&!(q.flags&TBL_F_QUERY));
  [a linkUp];[a deviceSet];while([later runOne]){}assert(f.wires.count==n+1);}
 /* Off that is refused at every link-up stays within the bound of any level. */
 {Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;Later *later=[Later new];TIOChargeLimitSetting *st=ChosenSetting(OwnSuite(@"org.turboio.addon.battery.unsent2"),TIOBatteryLimitOff);
  TIOChargeLimitArmer *a=[[TIOChargeLimitArmer alloc]initWithLink:f.link setting:st whenIdle:^(dispatch_block_t b){b();} after:later.after capsRefresh:^BOOL{return NO;} changed:nil];
  f.link.refused=^(uint8_t op,uint8_t flags,BOOL lost){[a refused:op flags:flags lost:lost];};[a noteDevice];f->g.blocked=YES;
  [a send:0 link:f.link setting:st whenIdle:^(dispatch_block_t b){b();} done:nil];assert(a.pending);NSUInteger n=f.wires.count;
  [a linkUp];for(unsigned i=0;i<20;i++){[a arm:2];[f.link sample:nil];while([later runOne]){}}
  double least=1e9;for(NSNumber *d in later.delays)least=MIN(least,d.doubleValue);
  printf("unsent off refused: limits sent %u least spacing %.0f s\n",Limits(f,0),least);assert(Limits(f,0)>1&&Limits(f,0)<=53&&least>=2&&f.wires.count>n);}
 /* The glasses have 80. Its re-send is cut off (the page is left) or gets no answer: one more LIMIT, then Saved. */
 for(unsigned k=0;k<2;k++){
  Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG20;Later *later=[Later new];TIOChargeLimitSetting *st=ChosenSetting(OwnSuite(@"org.turboio.addon.battery.resend"),80);
  TIOChargeLimitArmer *a=[[TIOChargeLimitArmer alloc]initWithLink:f.link setting:st whenIdle:^(dispatch_block_t b){b();} after:later.after capsRefresh:^BOOL{return NO;} changed:nil];
  f.link.limitAnswered=^(const uint16_t *words){[a answered:words];};
  [a arm:0];while([later runOne]){}assert([a.armedPeer isEqual:f.peer]&&!a.pending&&Limits(f,80)==1);
  f->g.mute=YES;__weak TIOChargeLimitArmer *w=a;
  [a send:0 link:f.link setting:st whenIdle:^(dispatch_block_t b){b();} done:^(BOOL ok){if(!ok)[w armLater];}];assert(f.link.busy);
  if(k){WaitIdle(f.link);WaitIdle(f.link);}else [f.link cancel];   /* the status question that follows a lost reply is lost too */
  assert(a.pending&&!f.link.busy&&Limits(f,80)==2);f->g.mute=NO;while([later runOne]){}
  printf("re-send %s: limits sent %u pending %d\n",k?"not answered":"cut off",Limits(f,80),a.pending);
  assert(Limits(f,80)==3&&!a.pending&&[a.armedPeer isEqual:f.peer]);}
}}
int main(void){@autoreleasepool{signal(SIGABRT,FailedCheck);Unsent();AfterUnlock();ReviewedArms();NextArms();
 Scaling();Caps();ReadAll();Refusals();Hold();Limit();Strings();Sample();Log();Presence();Levels();ReadOrder();Card();FinishedFull();Scheduler();Ages();Preempt();OldWords();AfterReadout();ShortLevels();Bounce();Blocked();Reconnect();OldLevels();LinkDown();Label();CardOldLevels();AgeRedraw();Rearm();BounceSample();SampleBound();SameIdBack();CutReadout();OffBlocked();
 puts("BatteryInfo phone PASS: scaling of every field (datasheet units, nDesignCap 130 mAh, MaxMin bytes and their no-value patterns, charge targets, bits), caps bits 12 to 14, twelve pages in order (eight from TMG18), a dead side asked only page 0, refusals, mismatched replies, timeout, partial read, cancel; HOLD/RELEASE, total cap, gate, unsupported glasses, bad durations, mismatched replies; caps bit 14, 7 pages and LIMIT through the firmware's service (setting chosen or not, the report switch, QUERY, the charger's last request, choices, refusals and their own texts, busy, log line); what is sent (QUERY until chosen) and when a reply calls for sending again; the request queue (in order, none dropped, a refresh waited for); remembered caps and the log's start-line page count (C29's 4-page samples), partial samples marked; the limit status in TMG20 sample lines; an interruption does not end a readout, a real background does, and the page reads again after it");
 RemoveOwnSettings();
}return 0;}
