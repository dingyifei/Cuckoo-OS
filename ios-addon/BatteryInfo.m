#import "BatteryInfo.h"
#import "TIOLanguage.h"
#include "diagnostics.h"
#include <math.h>

const double TIOBatteryReplySeconds=3,TIOBatteryLabelMah=120;

double TIOBatteryMah(uint16_t raw){return raw*0.25;}
double TIOBatteryPercent(uint16_t raw){return raw/256.0;}
double TIOBatteryMillivolts(uint16_t raw){return raw*0.078125;}
double TIOBatteryMilliamps(uint16_t raw){return (int16_t)raw*0.078125;}
double TIOBatteryCelsius(uint16_t raw){return (int16_t)raw/256.0;}
double TIOBatteryCycles(uint16_t raw){return raw*0.25;}
unsigned TIOBatteryNvCycles(uint16_t raw){return raw>>3;}
double TIOBatteryHours(uint16_t raw){return raw*3.2;}
double TIOBatterySeconds(uint16_t raw){return raw==0xffff?NAN:raw*5.625;}
double TIOBatteryOhms(uint16_t raw){return raw/4096.0;}
/* Table 74, capacity step at 10 milliohm, halved for the 20 milliohm sense resistor. */
double TIOBatteryDesignMah(uint16_t raw){static const double step[8]={1.25,2.5,5,10,12.5,20,25,50};return (raw>>6)*step[raw&7]*(10.0/20.0);}
static BOOL Range(double l,double h,double *lo,double *hi){if(l>h)return NO;if(lo)*lo=l;if(hi)*hi=h;return YES;}
BOOL TIOBatteryVoltRange(uint16_t raw,double *lo,double *hi){return raw!=0x00ff&&Range((raw&0xff)*20.0,(raw>>8)*20.0,lo,hi);}
BOOL TIOBatteryTempRange(uint16_t raw,double *lo,double *hi){return raw!=0x807f&&Range((int8_t)(raw&0xff),(int8_t)(raw>>8),lo,hi);}
BOOL TIOBatteryCurrRange(uint16_t raw,double *lo,double *hi){return raw!=0x807f&&Range((int8_t)(raw&0xff)*20.0,(int8_t)(raw>>8)*20.0,lo,hi);}
NSString *TIOBatteryRegName(TIOBatteryReg reg){
 static NSString *const names[TIOBatRegCount]={@"RepSOC",@"VCell",@"Current",@"Temp",@"RepCap",@"FullCapRep",@"FullCapNom",@"Cycles",
  @"FullCap",@"Age",@"TTE",@"TTF",@"RCell",@"TimerH",@"MaxMinVolt",@"MaxMinTemp",
  @"MaxMinCurr",@"nCycles",@"nFullCapNom",@"nBattStatus",@"nFullCapRep",@"nMaxMinCurr",@"nMaxMinVolt",@"nMaxMinTemp",
  @"nTimerH",@"nDesignCap",@"nPackCfg",@"nProtCfg"};
 return reg<TIOBatRegCount?names[reg]:nil;
}
BOOL TIOBatteryWord(const TIOBatterySide *s,TIOBatteryReg reg,uint16_t *out){
 if(!s||reg>=TIOBatRegCount)return NO;unsigned p=(unsigned)reg/TBA_WORDS,i=(unsigned)reg%TBA_WORDS;
 if(!(s->have>>p&1)||!(s->valid[p]>>i&1))return NO;if(out)*out=s->words[p][i];return YES;
}
BOOL TIOBatterySideHasValues(const TIOBatterySide *s){if(!s)return NO;for(unsigned p=0;p<TBA_PAGES;p++)if((s->have>>p&1)&&s->valid[p])return YES;return NO;}
BOOL TIOBatterySideUnreadable(const TIOBatterySide *s){return s&&s->have==(1u<<TBA_PAGES)-1&&!TIOBatterySideHasValues(s);}
BOOL TIOBatteryCapsSupported(uint32_t caps){return (caps&TD_CAP_BATTERY_INFO)!=0;}

static BOOL Reply(NSDictionary *e,TBAReply *out){
 if(![e isKindOfClass:NSDictionary.class]||![e[@"eventType"]isEqual:@"messageReceived"])return NO;
 id m=e[@"message"];if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"]isEqual:@15]||![m[@"deviceId"]isKindOfClass:NSString.class]||![m[@"deviceId"]length]||![m[@"payload"]isKindOfClass:NSData.class])return NO;
 NSData *wire=m[@"payload"];uint8_t raw[32];TBAReply r;if(!tba_uncarrier(wire.bytes,wire.length,raw,true)||!tba_decode(raw,32,&r))return NO;
 if(out)*out=r;return YES;
}
BOOL TIOBatteryIsReply(NSDictionary *e){return Reply(e,NULL);}
/* A request whose low 16 bits (the part the reply echoes) are nonzero. */
static uint32_t Request(void){uint32_t r=arc4random();if(!(r&0xffff))r|=1;return r;}

@implementation TIOBatteryLink {
 NSString *(^_peerNow)(void);BOOL(^_allowed)(void);uint32_t(^_caps)(void);BOOL(^_send)(NSData *);
 NSString *_peer,*_note;BOOL _known;TIOBatterySide _sides[TBA_CHIPS];uint32_t _request;unsigned _chip,_page,_lastResult;
 NSUInteger _epoch;void(^_done)(void);
}
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed caps:(uint32_t(^)(void))caps send:(BOOL(^)(NSData *))send{
 if((self=[super init])){_peerNow=[peer copy];_allowed=[allowed copy];_caps=[caps copy];_send=[send copy];_lastResult=TIOBatteryResultNotSent;}return self;
}
- (BOOL)busy{return _done!=nil;}
- (BOOL)connected{return [_peerNow() length]>0;}
- (BOOL)supported{return self.connected&&_caps&&TIOBatteryCapsSupported(_caps());}
- (BOOL)unsupported{uint32_t caps=_caps?_caps():0;return self.connected&&caps&&!TIOBatteryCapsSupported(caps);}
- (BOOL)known{return _known&&[_peer isEqual:_peerNow()];}
- (TIOBatterySide)side:(unsigned)chip{return chip<TBA_CHIPS&&self.known?_sides[chip]:(TIOBatterySide){0};}
- (NSString *)note{return _note;}
- (unsigned)lastResult{return _lastResult;}
- (void)finish:(NSString *)note result:(unsigned)result{
 _note=note;_lastResult=result;_request=0;_epoch++;void(^done)(void)=_done;_done=nil;if(done)done();
}
- (void)cancel{if(self.busy)[self finish:TIOText(@"battery.note.canceled") result:TIOBatteryResultNoReply];}
- (void)readAll:(void(^)(void))done{
 NSAssert(NSThread.isMainThread,@"main only");
 if(self.busy){if(done)done();return;}
 NSString *peer=[_peerNow() copy];
 if(!_allowed()||!peer.length){_note=TIOText(@"battery.note.connect");_lastResult=TIOBatteryResultNotSent;if(done)done();return;}
 if(self.unsupported){_note=TIOText(@"battery.note.unsupported");_lastResult=TIOBatteryResultNotSent;if(done)done();return;}
 if(![peer isEqual:_peer])_known=NO;_peer=peer;
 memset(_sides,0,sizeof _sides);_known=YES;   /* a new readout starts empty: nothing from an earlier one is shown as current */
 _done=done?[done copy]:[^{} copy];_note=TIOText(@"battery.note.reading");
 [self sendChip:0 page:0];
}
- (void)sendChip:(unsigned)chip page:(unsigned)page{
 if(!_allowed()||![_peer isEqual:_peerNow()]){[self finish:TIOText(@"battery.note.connect") result:TIOBatteryResultNotSent];return;}
 /* The one place a TBQ: record is encoded, and only a record the glasses' own decoder accepts leaves the phone. */
 TBQCommand q={.request=Request(),.op=TBQ_OP_READ_PAGE,.chip=(uint8_t)chip,.page=(uint8_t)page},verify;uint8_t raw[32],wire[74];
 tbq_encode(raw,&q);if(!tbq_decode(raw,32,&verify)){[self finish:TIOText(@"battery.note.noReply") result:TIOBatteryResultNotSent];return;}
 tba_carrier(wire,raw,false);
 _request=q.request;_chip=chip;_page=page;NSUInteger epoch=++_epoch;
 BOOL sent=_send([NSData dataWithBytes:wire length:74]);if(_epoch!=epoch||!self.busy)return;
 if(!sent){[self finish:TIOText(@"battery.note.noReply") result:TIOBatteryResultNotSent];return;}
 __weak typeof(self) weak=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(TIOBatteryReplySeconds*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  typeof(self) s=weak;if(s&&s->_epoch==epoch&&s.busy)[s finish:TIOText(@"battery.note.noReply") result:TIOBatteryResultNoReply];
 });
}
- (BOOL)consume:(NSDictionary *)event{
 TBAReply r;if(!Reply(event,&r))return NO;
 if(!self.busy||![_peer isEqual:_peerNow()]||![event[@"message"][@"deviceId"]isEqual:_peer]||r.request!=(uint16_t)_request||r.chip!=_chip||r.page!=_page)return YES;
 if(!_allowed()){[self cancel];return YES;}
 if(r.result==TBA_R_BLOCKED){[self finish:TIOText(@"battery.note.blocked") result:r.result];return YES;}
 if(r.result!=TBA_R_OK){[self finish:TIOText(@"battery.note.noReply") result:r.result];return YES;}
 TIOBatterySide *s=&_sides[r.chip];s->have|=(uint8_t)(1u<<r.page);s->valid[r.page]=r.valid;memcpy(s->words[r.page],r.words,sizeof r.words);
 unsigned next=r.chip*TBA_PAGES+r.page+1;
 /* Page 0 with no valid word: the side is unreadable (no record, ship mode, a dead bus); its other pages are not asked
    for, so a dead bus costs one reply window per side, not four. */
 if(r.page==0&&!r.valid){s->have=(uint8_t)((1u<<TBA_PAGES)-1);next=(r.chip+1)*TBA_PAGES;}
 if(next>=TBA_CHIPS*TBA_PAGES){[self finish:nil result:TBA_R_OK];return YES;}
 [self sendChip:next/TBA_PAGES page:next%TBA_PAGES];return YES;
}
@end
