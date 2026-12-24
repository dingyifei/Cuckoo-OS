#import "BatteryInfo.h"
#import "TIOLanguage.h"
#include "diagnostics.h"
#include <math.h>

const double TIOBatteryReplySeconds=3,TIOBatteryLabelMah=120,TIOBatteryLevelFreshSeconds=10,TIOBatteryOldSeconds=300;
const uint16_t TIOBatteryHoldPeriods[3]={20,120,1200};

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
double TIOBatteryTargetMillivolts(uint16_t raw){return raw*0.078125;}
double TIOBatteryTargetMilliamps(uint16_t raw){return raw*0.078125;}
static BOOL Range(double l,double h,double *lo,double *hi){if(l>h)return NO;if(lo)*lo=l;if(hi)*hi=h;return YES;}
BOOL TIOBatteryVoltRange(uint16_t raw,double *lo,double *hi){return raw!=0x00ff&&Range((raw&0xff)*20.0,(raw>>8)*20.0,lo,hi);}
BOOL TIOBatteryTempRange(uint16_t raw,double *lo,double *hi){return raw!=0x807f&&Range((int8_t)(raw&0xff),(int8_t)(raw>>8),lo,hi);}
BOOL TIOBatteryCurrRange(uint16_t raw,double *lo,double *hi){return raw!=0x807f&&Range((int8_t)(raw&0xff)*20.0,(int8_t)(raw>>8)*20.0,lo,hi);}
NSString *TIOBatteryRegName(TIOBatteryReg reg){
 static NSString *const names[TIOBatRegCount]={@"RepSOC",@"VCell",@"Current",@"Temp",@"RepCap",@"FullCapRep",@"FullCapNom",@"Cycles",
  @"FullCap",@"Age",@"TTE",@"TTF",@"RCell",@"TimerH",@"MaxMinVolt",@"MaxMinTemp",
  @"MaxMinCurr",@"nCycles",@"nFullCapNom",@"nBattStatus",@"nFullCapRep",@"nMaxMinCurr",@"nMaxMinVolt",@"nMaxMinTemp",
  @"nTimerH",@"nDesignCap",@"nPackCfg",@"nProtCfg",@"Config2",nil,nil,nil,
  @"Status",@"Config",@"ChargingCurrent",@"ChargingVoltage",@"CommStat",@"ChgStat",@"ProtAlrt",@"ProtStatus",
  @"HProtCfg2",@"VFOCV",@"PCKP",@"AvgCurrent",@"nVChgCfg1",@"nChgCfg2",@"nFullCfg",@"nIChgTerm",
  @"nChgCfg0",@"nStepCurr",@"nStepVolt",@"nIChgCfg1",@"nVChgCfg2",@"nIChgCfg2",@"nChgCfg1",@"nRSense"};
 _Static_assert(TIOBatRegCount==TBA_PAGES*TBA_WORDS,"one name per slot of tba_regs");
 return reg<TIOBatRegCount?names[reg]:nil;
}
BOOL TIOBatteryWord(const TIOBatterySide *s,TIOBatteryReg reg,uint16_t *out){
 if(!s||reg>=TIOBatRegCount)return NO;unsigned p=(unsigned)reg/TBA_WORDS,i=(unsigned)reg%TBA_WORDS;
 if(!(s->have>>p&1)||!(s->valid[p]>>i&1))return NO;if(out)*out=s->words[p][i];return YES;
}
BOOL TIOBatterySideHasValues(const TIOBatterySide *s){if(!s)return NO;for(unsigned p=0;p<TBA_PAGES;p++)if((s->have>>p&1)&&s->valid[p])return YES;return NO;}
/* Unreadable: page 0 came back empty, so the link marked every page back (all TBA_PAGES bits, whatever it asked for). */
BOOL TIOBatterySideUnreadable(const TIOBatterySide *s){return s&&s->have==(1u<<TBA_PAGES)-1&&!TIOBatterySideHasValues(s);}
BOOL TIOBatteryCapsSupported(uint32_t caps){return (caps&TD_CAP_BATTERY_INFO)!=0;}
BOOL TIOBatteryHoldCapsSupported(uint32_t caps){return TIOBatteryCapsSupported(caps)&&(caps&TD_CAP_BATTERY_HOLD)!=0;}
BOOL TIOBatteryLimitCapsSupported(uint32_t caps){return TIOBatteryHoldCapsSupported(caps)&&(caps&TD_CAP_BATTERY_LIMIT)!=0;}
unsigned TIOBatteryPagesForCaps(uint32_t caps){return TIOBatteryLimitCapsSupported(caps)?TBA_PAGES:TIOBatteryHoldCapsSupported(caps)?6:4;}
int TIOBatteryLimitAskedSeconds(uint16_t w){unsigned s=w>>8;return s==TBL_ASKED_NEVER?-1:(int)s;}
int TIOBatteryLimitAnswer(uint16_t w){unsigned a=w>>8;return a<=100?(int)a:-1;}
unsigned TIOBatteryLimitSource(uint16_t w){unsigned s=w&0xff;return s<=TBL_SOURCE_BOX?s:TBL_SOURCE_NONE;}
const uint8_t TIOBatteryLimitChoices[TIOBatteryLimitChoiceCount]={60,65,70,75,80,85,90,95,TIOBatteryLimitOff};
uint8_t TIOBatteryLimitWireTarget(unsigned shown){return shown!=TIOBatteryLimitOff&&shown&&tbl_target_valid(shown)?(uint8_t)shown:0;}
unsigned TIOBatteryShownLevel(uint16_t raw){return raw>=0x5f00?100u:1u+99u*raw/0x5f00u;}
@implementation TIOChargeLimitSetting {NSUserDefaults *_defaults;}
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults{if((self=[super init]))_defaults=defaults;return self;}
- (unsigned)shown{
 id v=[_defaults objectForKey:@"chargeLimitShown"];if(![v isKindOfClass:NSNumber.class])return TIOBatteryLimitDefault;
 unsigned shown=[v unsignedIntValue];for(unsigned i=0;i<TIOBatteryLimitChoiceCount;i++)if(TIOBatteryLimitChoices[i]==shown)return shown;
 return TIOBatteryLimitDefault;
}
- (void)setShown:(unsigned)shown{for(unsigned i=0;i<TIOBatteryLimitChoiceCount;i++)if(TIOBatteryLimitChoices[i]==shown){[_defaults setObject:@(shown) forKey:@"chargeLimitShown"];return;}}
- (BOOL)chosen{id v=[_defaults objectForKey:@"chargeLimitShown"];if(![v isKindOfClass:NSNumber.class])return NO;
 for(unsigned i=0;i<TIOBatteryLimitChoiceCount;i++)if(TIOBatteryLimitChoices[i]==[v unsignedIntValue])return YES;return NO;}
- (BOOL)reportFull{id v=[_defaults objectForKey:@"chargeLimitReportFull"];return [v isKindOfClass:NSNumber.class]?[v boolValue]:NO;}
- (void)setReportFull:(BOOL)on{[_defaults setBool:on forKey:@"chargeLimitReportFull"];}
- (TBQCommand)commandWithFull:(int)full{
 return (TBQCommand){.op=TBQ_OP_LIMIT,.target=TIOBatteryLimitWireTarget(self.shown),.flags=(uint8_t)((self.reportFull?TBL_F_REPORT:0)|(full>0?TBL_F_FULL_SET:full<0?TBL_F_FULL_CLEAR:0))};
}
- (TBQCommand)commandToSendWithFull:(int)full{
 return self.chosen?[self commandWithFull:full]:(TBQCommand){.op=TBQ_OP_LIMIT,.flags=TBL_F_QUERY};
}
- (BOOL)differsFromReply:(const uint16_t *)words{
 return self.chosen&&words&&(words[TBL_W_TARGET]!=TIOBatteryLimitWireTarget(self.shown)||((words[TBL_W_FLAGS]&1)!=0)!=self.reportFull);
}
@end
int TIOBatteryBit(const TIOBatterySide *s,TIOBatteryReg reg,unsigned bit){uint16_t w;return bit<16&&TIOBatteryWord(s,reg,&w)?(int)(w>>bit&1):-1;}

static BOOL Reply(NSDictionary *e,TBAReply *out){
 if(![e isKindOfClass:NSDictionary.class]||![e[@"eventType"]isEqual:@"messageReceived"])return NO;
 id m=e[@"message"];if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"]isEqual:@15]||![m[@"deviceId"]isKindOfClass:NSString.class]||![m[@"deviceId"]length]||![m[@"payload"]isKindOfClass:NSData.class])return NO;
 NSData *wire=m[@"payload"];uint8_t raw[32];TBAReply r;if(!tba_uncarrier(wire.bytes,wire.length,raw,true)||!tba_decode(raw,32,&r))return NO;
 if(out)*out=r;return YES;
}
BOOL TIOBatteryIsReply(NSDictionary *e){return Reply(e,NULL);}
/* A request whose low 16 bits (the part the reply echoes) are nonzero. */
static uint32_t Request(void){uint32_t r=arc4random();if(!(r&0xffff))r|=1;return r;}

static double Now(void){return NSDate.date.timeIntervalSince1970;}
@implementation TIOBatteryLink {
 NSString *(^_peerNow)(void);BOOL(^_allowed)(void);uint32_t(^_caps)(void);BOOL(^_send)(NSData *);
 uint32_t _knownCaps;NSString *_knownCapsPeer;   /* the last nonzero caps and the peer they came from (forgetCaps clears) */
 NSString *_peer,*_note;BOOL _known;TIOBatterySide _sides[TBA_CHIPS];uint32_t _request;unsigned _chip,_page,_lastResult,_pages;
 NSUInteger _epoch;void(^_done)(void);NSDate *_readAt;
 uint8_t _plan[TBA_CHIPS*TBA_PAGES];unsigned _steps,_step;   /* the readout's (chip << 4 | page) in the order asked */
 BOOL _staged,_levelsRead,_drop,_sentNotUp,_prevKnown;TIOBatterySide _prevSides[TBA_CHIPS];   /* _prev*: what a readout under way replaced */   /* _sentNotUp: the request under way left while the link was not up */TIOBatterySide _stage[TBA_CHIPS];   /* _levelsRead: the request under way is readLevels' */double _sentAt;uint16_t _holdPeriods;
 uint8_t _holdOp;           /* 0: the pending request is a page; TBQ_OP_HOLD / TBQ_OP_RELEASE / TBQ_OP_LIMIT: a hold or limit request */
 BOOL _holdKnown;NSString *_holdPeer;uint16_t _hold[TBA_WORDS];
 BOOL _limitKnown;NSString *_limitPeer;uint16_t _limit[TBA_WORDS];uint8_t _limitTarget,_limitFlags;NSUInteger _limitReplies;double _limitAt;
}
- (instancetype)initWithPeer:(NSString *(^)(void))peer allowed:(BOOL(^)(void))allowed caps:(uint32_t(^)(void))caps send:(BOOL(^)(NSData *))send{
 if((self=[super init])){_peerNow=[peer copy];_allowed=[allowed copy];_caps=[caps copy];_send=[send copy];_lastResult=TIOBatteryResultNotSent;}return self;
}
- (BOOL)busy{return _done!=nil;}
- (BOOL)connected{return [_peerNow() length]>0;}
/* The source's bits when it has them; otherwise the last ones this peer reported. A status sample counts for only 300 s
   (TDGlassesCapsFreshSeconds), and a page or a log open longer than that must not fall back to the TMG18 pages. */
- (uint32_t)caps{
 uint32_t caps=_caps?_caps():0;NSString *peer=_peerNow();
 if(caps){_knownCaps=caps;_knownCapsPeer=[peer copy];return caps;}
 return peer.length&&[peer isEqual:_knownCapsPeer]?_knownCaps:0;
}
- (void)forgetCaps{_knownCaps=0;_knownCapsPeer=nil;}
- (NSString *)currentPeer{return [_peerNow() copy];}
- (BOOL)supported{return self.connected&&TIOBatteryCapsSupported(self.caps);}
- (BOOL)unsupported{uint32_t caps=self.caps;return self.connected&&caps&&!TIOBatteryCapsSupported(caps);}
- (BOOL)known{return _known&&[_peer isEqual:_peerNow()];}
- (TIOBatterySide)side:(unsigned)chip{return chip<TBA_CHIPS&&self.known?_sides[chip]:(TIOBatterySide){0};}
- (NSString *)note{return _note;}
- (NSDate *)readAt{return _readAt;}
- (BOOL)holdSupported{return self.connected&&TIOBatteryHoldCapsSupported(self.caps);}
- (BOOL)holdKnown{return _holdKnown&&[_holdPeer isEqual:_peerNow()];}
- (uint16_t)holdWord:(unsigned)index{return index<TBA_WORDS&&self.holdKnown?_hold[index]:0;}
- (unsigned)lastResult{return _lastResult;}
- (BOOL)limitSupported{return self.connected&&TIOBatteryLimitCapsSupported(self.caps);}
- (BOOL)limitKnown{return _limitKnown&&[_limitPeer isEqual:_peerNow()];}
- (uint16_t)limitWord:(unsigned)index{return index<TBA_WORDS&&self.limitKnown?_limit[index]:0;}
- (NSUInteger)limitReplies{return _limitReplies;}
- (double)limitAt{return _limitAt;}
- (double)now{return _clock?_clock():Now();}
- (BOOL)old:(double)at{double age=[self now]-at;return age<0||age>TIOBatteryOldSeconds;}
- (BOOL)levelsDue{return !self.known||[self old:_sides[0].at[0]]||[self old:_sides[1].at[0]];}
- (BOOL)limitStateCurrent{return self.limitKnown&&[self limitWord:TBL_W_TARGET]&&![self old:_limitAt];}
- (void)finish:(NSString *)note result:(unsigned)result{
 uint8_t op=_holdOp;
 /* A staged read counts only with both page 0 replies (also ones that found a side unreadable). Cut short (a LIMIT, a
    hold, a readout or sample taking over, a cancel, the timeout, a failed send), it leaves the readout as it was, so it
    is tried again. */
 BOOL keep=!_drop&&(!_staged||((_stage[0].have&1)&&(_stage[1].have&1)));
 /* A readout (unstaged: it fills the sides on show) that ends before both page 0 replies puts back the readout shown
    before it, or nothing known (the levels read then fills the card): never one side or none as current. */
 if(!op&&!_staged&&!_drop&&!((_sides[0].have&1)&&(_sides[1].have&1))){keep=NO;memcpy(_sides,_prevSides,sizeof _sides);_known=_prevKnown;}
 _drop=NO;
 if(!op&&keep&&_levelsRead&&_known)for(unsigned c=0;c<TBA_CHIPS;c++){   /* newer levels for a readout already shown: page 0 alone, and readAt stays */
  TIOBatterySide *s=&_sides[c],*n=&_stage[c];s->have|=1;s->valid[0]=n->valid[0];memcpy(s->words[0],n->words[0],sizeof s->words[0]);s->sentAt[0]=n->sentAt[0];s->at[0]=n->at[0];
 }else if(!op&&keep){_readAt=[NSDate date];if(_staged){memcpy(_sides,_stage,sizeof _sides);_known=YES;}}
 _staged=NO;_levelsRead=NO;_note=note;_lastResult=result;_request=0;_holdOp=0;_epoch++;void(^done)(void)=_done;_done=nil;
 if(op==TBQ_OP_LIMIT){if(_holdEnded)_holdEnded(op,(uint16_t)(_limitTarget<<8|_limitFlags),result,result==TBA_R_OK?_limit:NULL);}
 else if(op&&_holdEnded)_holdEnded(op,_holdPeriods,result,result==TBA_R_OK?_hold:NULL);
 if(done)done();
}
- (BOOL)linkNotUp{return _linkState&&_linkState()!=1;}
/* No reply in time. A request that left while the link was not up may have reached glasses that refused it (they turn
   the limit off before they answer, and that answer can be lost): the last LIMIT reply is dropped and refused runs, as
   for BLOCKED, with lost YES. */
- (void)noReply:(NSString *)note probe:(BOOL)probe{
 NSString *peer=_peer;
 BOOL lost=_sentNotUp;uint8_t op=_holdOp?_holdOp:TBQ_OP_READ_PAGE,flags=_holdOp==TBQ_OP_LIMIT?_limitFlags:0;
 if(lost)_limitKnown=NO;
 [self finish:note result:TIOBatteryResultNoReply];
 if(lost&&_refused)_refused(op,flags,YES);
 else if(!lost&&!probe&&![self linkNotUp]&&[peer isEqual:self.currentPeer]&&_upTimeout)_upTimeout(peer);
}
- (void)forgetLimit{_limitKnown=NO;}
- (void)cancel{if(self.busy)[self finish:TIOText(@"battery.note.canceled") result:TIOBatteryResultNoReply];}
- (void)readAll:(void(^)(void))done{[self read:NO minimum:0 levels:NO done:done];}
- (void)sample:(void(^)(void))done{[self read:YES minimum:0 levels:NO done:done];}
- (void)sample:(void(^)(void))done minimumPages:(unsigned)pages{[self read:YES minimum:pages levels:NO done:done];}
- (void)readLevels:(void(^)(void))done{
 NSAssert(NSThread.isMainThread,@"main only");
 /* Unprompted, so stricter than readAll: only glasses whose capability bits are known to carry the readout. Silent:
    the note of the last readout stays as it was when nothing is sent. A readout of these glasses already known is left
    as it is until its levels are old, and then gets a new page 0 alone (finish): two pages must not replace its seven. */
 if(self.busy||!self.levelsDue||!_allowed()||!self.supported){if(done)done();return;}
 [self read:YES minimum:0 levels:YES done:done];
}
/* The link went down or came back: a read under way ends now (its epoch with it, so neither its timeout nor a late
   reply can bring it back), and nothing it read is kept as known. A hold or LIMIT request keeps going. */
- (void)forgetReadout{_known=NO;   /* first: the read's done (a log sample writes its line there) sees nothing as known */
 if(self.busy&&!_holdOp){_drop=YES;[self finish:TIOText(@"battery.note.canceled") result:TIOBatteryResultNoReply];}}
- (void)read:(BOOL)interleaved minimum:(unsigned)minimum levels:(BOOL)levels done:(void(^)(void))done{
 NSAssert(NSThread.isMainThread,@"main only");
 /* A readout or a sample asked for while the connection's level read runs takes over at once. */
 if(!levels)[self endLevelsRead];
 if(self.busy){if(done)done();return;}
 NSString *peer=[_peerNow() copy];
 if(!_allowed()||!peer.length){_note=self.closed;_lastResult=TIOBatteryResultNotSent;if(done)done();return;}
 if(self.unsupported){_note=TIOText(@"battery.note.unsupported");_lastResult=TIOBatteryResultNotSent;if(done)done();return;}
 if(![peer isEqual:_peer])_known=NO;_peer=peer;
 _pages=MIN((unsigned)TBA_PAGES,MAX(TIOBatteryPagesForCaps(self.caps),minimum));_holdOp=0;_steps=0;_step=0;_levelsRead=levels;
 /* Page 0 of both chips first, so a readout or sample that ends early still has both sides' levels (RepSOC is on page
    0); then the other pages, chip by chip for a readout, interleaved (L1 R1 L2 R2 ...) for a sample. */
 for(unsigned c=0;c<TBA_CHIPS;c++)_plan[_steps++]=(uint8_t)(c<<4);
 for(unsigned i=0;!levels&&i<TBA_CHIPS*(_pages-1);i++){unsigned chip=interleaved?i%TBA_CHIPS:i/(_pages-1),page=1+(interleaved?i/TBA_CHIPS:i%(_pages-1));_plan[_steps++]=(uint8_t)(chip<<4|page);}
 /* A readout fills the sides on show from empty: nothing from an earlier one is shown as current. A sample fills a
    stage and shows it when it ends, so the page does not blank every few seconds while the log records. */
 _staged=interleaved;if(!_staged){_prevKnown=self.known;memcpy(_prevSides,_sides,sizeof _sides);}
 memset(_staged?_stage:_sides,0,sizeof _sides);if(!_staged)_known=YES;
 _done=done?[done copy]:[^{} copy];_note=TIOText(@"battery.note.reading");
 [self sendStep];
}
/* The next page of the plan that has no reply yet (a side found unreadable has all its pages), or the end. */
- (void)sendStep{
 TIOBatterySide *t=_staged?_stage:_sides;
 while(_step<_steps&&(t[_plan[_step]>>4].have>>(_plan[_step]&15)&1))_step++;
 if(_step>=_steps){[self finish:nil result:TBA_R_OK];return;}
 [self sendChip:_plan[_step]>>4 page:_plan[_step]&15];
}
- (void)hold:(uint16_t)periods done:(void(^)(void))done{[self holdOp:TBQ_OP_HOLD periods:periods done:done];}
- (void)releaseHold:(void(^)(void))done{[self holdOp:TBQ_OP_RELEASE periods:0 done:done];}
- (BOOL)levelsReading{return self.busy&&_levelsRead;}
/* The connection's levels read gives way to anything asked for: it is only for the Home card. */
- (void)endLevelsRead{if(self.levelsReading)[self finish:nil result:TIOBatteryResultNoReply];}
- (BOOL)sendingAllowed{return _allowed();}
- (void)limit:(uint8_t)target flags:(uint8_t)flags done:(void(^)(void))done{[self limit:target flags:flags once:NO done:done];}
- (void)limitOnce:(uint8_t)target flags:(uint8_t)flags done:(void(^)(void))done{[self limit:target flags:flags once:YES done:done];}
- (void)limit:(uint8_t)target flags:(uint8_t)flags once:(BOOL)once done:(void(^)(void))done{
 NSAssert(NSThread.isMainThread,@"main only");
 [self endLevelsRead];
 if(self.busy){if(done)done();return;}
 if(_peerNow().length&&_allowed()&&!self.limitSupported){_note=TIOText(@"battery.limit.unsupported");if(done)done();return;}
 [self send:(TBQCommand){.op=TBQ_OP_LIMIT,.target=target,.flags=flags} done:done probe:once];
}
- (void)holdOp:(uint8_t)op periods:(uint16_t)periods done:(void(^)(void))done{
 NSAssert(NSThread.isMainThread,@"main only");
 [self endLevelsRead];
 if(self.busy){if(done)done();return;}
 _holdPeriods=periods;
 if(_peerNow().length&&_allowed()&&!self.holdSupported){_note=TIOText(@"battery.hold.unsupported");if(done)done();return;}
 [self send:(TBQCommand){.op=op,.periods=periods} done:done probe:NO];
}
/* Sends one HOLD, RELEASE or LIMIT and waits for its reply. */
- (void)probeLimit:(dispatch_block_t)done{
 [self endLevelsRead];if(!self.busy&&self.limitSupported)[self send:(TBQCommand){.op=TBQ_OP_LIMIT,.flags=TBL_F_QUERY} done:done probe:YES];
}
- (void)send:(TBQCommand)q done:(void(^)(void))done probe:(BOOL)probe{
 uint8_t op=q.op;
 if(op==TBQ_OP_LIMIT){_limitTarget=q.target;_limitFlags=q.flags;}
 NSString *peer=[_peerNow() copy];
 if(!_allowed()||!peer.length){_note=self.closed;if(done)done();return;}
 /* The one place a hold or limit record is encoded, and only one the glasses' own decoder accepts leaves the phone. */
 q.request=Request();TBQCommand verify;uint8_t raw[32],wire[74];
 NSString *failed=TIOText(op==TBQ_OP_LIMIT?@"battery.limit.failed":@"battery.hold.failed");
 tbq_encode(raw,&q);if(!tbq_decode(raw,32,&verify)){_note=failed;if(done)done();return;}
 tba_carrier(wire,raw,false);
 _peer=peer;_done=done?[done copy]:[^{} copy];_holdOp=op;_staged=NO;_request=q.request;_chip=0;_page=0;NSUInteger epoch=++_epoch;_sentNotUp=[self linkNotUp];
 BOOL sent=_send([NSData dataWithBytes:wire length:74]);if(_epoch!=epoch||!self.busy)return;
 if(!sent){[self finish:failed result:TIOBatteryResultNotSent];return;}
 __weak typeof(self) weak=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(TIOBatteryReplySeconds*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  typeof(self) s=weak;if(s&&s->_epoch==epoch&&s.busy)[s noReply:failed probe:probe];
 });
}
/* Why nothing goes out: no glasses, or glasses are there but an update is prepared or was started (the flash stage stays set
   until RayNeo is opened again) or the app is not in front; or a page is due but other glasses are connected now. */
- (NSString *)closed{return TIOText(!_peerNow().length?@"battery.note.connect":!_allowed()?@"battery.note.notNow":@"battery.note.canceled");}
- (void)sendChip:(unsigned)chip page:(unsigned)page{
 if(!_allowed()||![_peer isEqual:_peerNow()]){[self finish:self.closed result:TIOBatteryResultNotSent];return;}
 /* The one place a TBQ: record is encoded, and only a record the glasses' own decoder accepts leaves the phone. */
 TBQCommand q={.request=Request(),.op=TBQ_OP_READ_PAGE,.chip=(uint8_t)chip,.page=(uint8_t)page},verify;uint8_t raw[32],wire[74];
 tbq_encode(raw,&q);if(!tbq_decode(raw,32,&verify)){[self finish:TIOText(@"battery.note.noReply") result:TIOBatteryResultNotSent];return;}
 tba_carrier(wire,raw,false);
 _request=q.request;_chip=chip;_page=page;NSUInteger epoch=++_epoch;_sentAt=[self now];_sentNotUp=[self linkNotUp];
 BOOL sent=_send([NSData dataWithBytes:wire length:74]);if(_epoch!=epoch||!self.busy)return;
 if(!sent){[self finish:TIOText(@"battery.note.noReply") result:TIOBatteryResultNotSent];return;}
 __weak typeof(self) weak=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(TIOBatteryReplySeconds*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  typeof(self) s=weak;if(s&&s->_epoch==epoch&&s.busy)[s noReply:TIOText(@"battery.note.noReply") probe:NO];
 });
}
- (BOOL)consume:(NSDictionary *)event{
 TBAReply r;if(!Reply(event,&r))return NO;
 if(!self.busy||![_peer isEqual:_peerNow()]||![event[@"message"][@"deviceId"]isEqual:_peer]||r.request!=(uint16_t)_request||r.chip!=_chip||r.page!=_page||r.op!=_holdOp)return YES;
 if(!_allowed()){[self cancel];return YES;}
 /* Refused by the glasses' gate: on any refused request they end a hold and turn the limit off (battery_native.c), so
    the last LIMIT reply no longer says what they do. refused (the app re-arms) runs after done. */
 if(r.result==TBA_R_BLOCKED){
  uint8_t op=_holdOp?_holdOp:TBQ_OP_READ_PAGE,flags=_holdOp==TBQ_OP_LIMIT?_limitFlags:0;_limitKnown=NO;
  [self finish:TIOText(op==TBQ_OP_LIMIT?@"battery.limit.blocked":op==TBQ_OP_READ_PAGE?@"battery.note.blocked":@"battery.hold.blocked") result:r.result];
  if(_refused)_refused(op,flags,NO);return YES;
 }
 if(_holdOp==TBQ_OP_LIMIT){
  if(r.result==TBA_R_OK){memcpy(_limit,r.words,sizeof _limit);_limitKnown=YES;_limitAt=[self now];_limitPeer=_peer;_limitReplies++;uint16_t words[TBA_WORDS];memcpy(words,r.words,sizeof words);
   [self finish:nil result:r.result];if(_limitAnswered)_limitAnswered(words);}
  else [self finish:TIOText(r.result==TBA_R_BLOCKED?@"battery.limit.blocked":r.result==TBA_R_UNSAFE?@"battery.limit.unsafe":@"battery.limit.invalid") result:r.result];
  return YES;
 }
 if(_holdOp){
  if(r.result==TBA_R_OK){memcpy(_hold,r.words,sizeof _hold);_holdKnown=YES;_holdPeer=_peer;[self finish:nil result:r.result];}
  else [self finish:TIOText(r.result==TBA_R_BLOCKED?@"battery.hold.blocked":r.result==TBA_R_UNSAFE?@"battery.hold.unsafe":@"battery.hold.failed") result:r.result];
  return YES;
 }
 if(r.result==TBA_R_BLOCKED){[self finish:TIOText(@"battery.note.blocked") result:r.result];return YES;}
 if(r.result!=TBA_R_OK){[self finish:TIOText(@"battery.note.noReply") result:r.result];return YES;}
 TIOBatterySide *s=&(_staged?_stage:_sides)[r.chip];s->have|=(uint8_t)(1u<<r.page);s->valid[r.page]=r.valid;memcpy(s->words[r.page],r.words,sizeof r.words);
 s->sentAt[r.page]=_sentAt;s->at[r.page]=[self now];
 /* Page 0 with no valid word: the side is unreadable (no record, ship mode, a dead bus); its other pages are not asked
    for, so a dead bus costs one reply window per side, not one per page. */
 if(r.page==0&&!r.valid)s->have=(uint8_t)((1u<<TBA_PAGES)-1);
 _step++;[self sendStep];return YES;
}
@end
BOOL TIOBatteryLimitOffCharger(TIOBatteryLink *l){return l.limitKnown&&[l limitWord:TBL_W_WHY_LEFT]==TBL_WHY_NO_SOURCE&&[l limitWord:TBL_W_WHY_RIGHT]==TBL_WHY_NO_SOURCE;}
BOOL TIOBatteryFullInForce(TIOBatteryLink *l){return l.limitKnown&&([l limitWord:TBL_W_FLAGS]&2)&&!TIOBatteryLimitOffCharger(l);}
/* A LEVEL word was read just now only when that side's WHY comes from a level read within TBL_STALE_PERIODS (charging,
   held or under the VCell floor) and the reply itself is no older than that. Any other WHY (no charger, a full charge,
   a failed or unsafe read) leaves the word as it was when the glasses last read it. */
static BOOL LevelJustRead(TIOBatteryLink *l,unsigned c){
 unsigned why=[l limitWord:TBL_W_WHY_LEFT+c];double age=l.clock?l.clock()-l.limitAt:NSDate.date.timeIntervalSince1970-l.limitAt;
 return (why==TBL_WHY_CHARGING||why==TBL_WHY_HELD||why==TBL_WHY_LOW_VCELL)&&age>=0&&age<=TIOBatteryLevelFreshSeconds;
}
TIOBatteryLevels TIOBatteryShownLevels(TIOBatteryLink *l){
 TIOBatteryLevels out={{-1,-1},NO,{NO,NO}};NSInteger readout[2]={-1,-1};BOOL old[2]={NO,NO};
 /* With the limit off the glasses read no level: words left from when it was on may be days old, so none is used. */
 BOOL words=l.limitKnown&&[l limitWord:TBL_W_TARGET];
 for(unsigned c=0;c<2;c++){
  uint16_t w;TIOBatterySide side=[l side:c];   /* empty unless a readout of the connected glasses is known */
  if(TIOBatteryWord(&side,TIOBatRepSOC,&w))readout[c]=TIOBatteryShownLevel(w);
  uint16_t level=words?[l limitWord:TBL_W_LEVEL_LEFT+c]:TBL_LEVEL_NONE;unsigned why=words?[l limitWord:TBL_W_WHY_LEFT+c]:TBL_WHY_OFF;
  /* The newer of the two: the readout's page 0 reply (also one that found the side unreadable) or the LIMIT reply. Only
     a word just read (LevelJustRead: WHY charging, held or low VCell, and a reply at most TIOBatteryLevelFreshSeconds
     old) competes on time with a readout: off the charger the glasses keep sending the last charge's level
     (NO_SOURCE), and a reply that came back after the readout says nothing about when its word was read. Without a
     readout of the side any word may stand, as one of a pair (below). A word the glasses say they could not read now
     (NO_LEVEL, UNSAFE) is not a level. */
  BOOL newer=level!=TBL_LEVEL_NONE&&l.limitAt>side.at[0]&&(!side.at[0]||LevelJustRead(l,c))&&why!=TBL_WHY_NO_LEVEL&&why!=TBL_WHY_UNSAFE;
  if(newer){out.level[c]=TIOBatteryShownLevel(level);old[c]=!LevelJustRead(l,c);}else out.level[c]=readout[c];
 }
 /* Words not just read stand only next to other such words: next to a fresh value or an empty side, the side falls
    back to its readout, or to nothing. */
 for(unsigned c=0;c<2;c++)if(old[c]&&(out.level[!c]<0||!old[!c])){out.level[c]=readout[c];old[c]=NO;}
 out.oldWords=old[0]||old[1];
 /* An empty side says why when it has one: the readout found nothing on it, or the glasses answered about it with the
    limit on but gave no level to show (NO_LEVEL, UNSAFE, or a word not just read left out: NO_SOURCE, FULL_ONCE). */
 for(unsigned c=0;c<2;c++)if(out.level[c]<0){TIOBatterySide side=[l side:c];unsigned why=words?[l limitWord:TBL_W_WHY_LEFT+c]:TBL_WHY_OFF;
  out.noValue[c]=TIOBatterySideUnreadable(&side)||why!=TBL_WHY_OFF;}
 return out;
}
TIOBatteryLevels TIOBatteryCardLevels(TIOBatteryLink *l){
 TIOBatteryLevels v=TIOBatteryShownLevels(l);
 /* The card has no room to say why a side is empty: one side alone would read as the whole battery. */
 if((v.level[0]<0)!=(v.level[1]<0))return (TIOBatteryLevels){{-1,-1},NO,{NO,NO}};
 return v;
}
@implementation TIOBatteryLevelsScheduler{TIOBatteryLink *_link;BOOL(^_recording)(void);void(^_after)(NSTimeInterval,dispatch_block_t);void(^_done)(void);NSUInteger _epoch;
 NSInteger(^_linkState)(void);NSInteger _linkWas;NSMutableArray *_observers;NSUInteger _ageEpoch;
 BOOL _returned;}   /* since a return to the app, until its tries end: only then are known levels that are old read again */
- (void)limitAnswered{
 NSUInteger mine=++_ageEpoch;TIOBatteryLink *l=_link;BOOL any=NO;
 for(unsigned c=0;c<2;c++)any|=l.limitKnown&&[l limitWord:TBL_W_TARGET]&&[l limitWord:TBL_W_LEVEL_LEFT+c]!=TBL_LEVEL_NONE&&LevelJustRead(l,c);
 if(!any||!_after)return;
 double now=l.clock?l.clock():NSDate.date.timeIntervalSince1970,wait=TIOBatteryLevelFreshSeconds-(now-l.limitAt)+0.1;__weak typeof(self) weak=self;
 _after(wait>0.1?wait:0.1,^{typeof(self) s=weak;if(s&&mine==s->_ageEpoch&&s->_done)s->_done();});
}
- (void)observe:(NSNotificationCenter *)center linkChanged:(NSString *)linkChanged deviceChanged:(NSString *)deviceChanged active:(NSString *)active linkState:(NSInteger(^)(void))linkState{
 _linkState=[linkState copy];_linkWas=linkState?linkState():-1;if(!_observers)_observers=[NSMutableArray new];__weak typeof(self) weak=self;
 [_observers addObject:[center addObserverForName:linkChanged object:nil queue:nil usingBlock:^(NSNotification *n){(void)n;typeof(self) s=weak;if(!s)return;
  NSInteger now=s->_linkState?s->_linkState():-1;if(now==s->_linkWas)return;s->_linkWas=now;
  [s->_link forgetReadout];if(s->_done)s->_done();if(now==1){if(s->_cameUp)s->_cameUp();[s start:3 tries:3];}}]];
 [_observers addObject:[center addObserverForName:deviceChanged object:nil queue:nil usingBlock:^(NSNotification *n){(void)n;typeof(self) s=weak;if(!s)return;
  /* Every time an id is set, also the same one again: after the stock app's disconnect call clears it (no notification)
     the link can come up before the id returns, and that start found no peer. The start skips a known readout. */
  if(s->_link.currentPeer.length)[s start:3 tries:3];}]];
 [_observers addObject:[center addObserverForName:active object:nil queue:nil usingBlock:^(NSNotification *n){(void)n;typeof(self) s=weak;if(s&&s->_link.currentPeer.length){s->_returned=YES;[s start:1 tries:3];}}]];
}
- (BOOL)due{return _returned?_link.levelsDue:!_link.known;}
- (instancetype)initWithLink:(TIOBatteryLink *)link recording:(BOOL(^)(void))recording after:(void(^)(NSTimeInterval,dispatch_block_t))after done:(void(^)(void))done{
 if((self=[super init])){_link=link;_recording=[recording copy];_after=[after copy];_done=[done copy];}return self;
}
- (void)start:(NSTimeInterval)delay tries:(unsigned)tries{
 NSString *peer=_link.currentPeer;NSUInteger mine=++_epoch;if(!peer.length){_returned=NO;return;}
 __weak typeof(self) weak=self;
 _after(delay,^{
  typeof(self) s=weak;if(!s||mine!=s->_epoch)return;TIOBatteryLink *l=s->_link;
  /* The id stays set while the glasses are out of range: with the link down nothing is sent, and the link coming up
     starts it again. Unknown (no link event yet) is tried, as the stock app only sends over a live link. */
  if(![l.currentPeer isEqual:peer]||(s->_recording&&s->_recording())||l.unsupported||!s.due||(s->_linkState&&s->_linkState()==0)){s->_returned=NO;return;}
  if(!l.supported||l.busy){if(tries)[s start:4 tries:tries-1];else s->_returned=NO;return;}
  /* A levels read cut short leaves them due: the next look comes 4 s later, within the same tries. */
  [l readLevels:^{typeof(self) t=weak;if(!t)return;if(t->_done)t->_done();if(mine!=t->_epoch)return;if(t.due&&tries)[t start:4 tries:tries-1];else t->_returned=NO;}];
 });
}
@end
NSString *TIOBatteryLevelsLine(NSString *line,TIOBatteryLevels v){
 if(!v.oldWords)return line;NSString *age=TIOText(@"battery.gauge.lastRead");
 return line.length?[NSString stringWithFormat:@"%@ · %@",line,age]:age;
}
@implementation TIOChargeLimitArmer{TIOBatteryLink *_link;TIOChargeLimitSetting *_setting;void(^_whenIdle)(dispatch_block_t);void(^_after)(NSTimeInterval,dispatch_block_t);
 BOOL(^_capsRefresh)(void);void(^_changed)(void);NSUInteger _armEpoch;unsigned _slowRetries,_resyncs,_refusedArms;double _resyncAt,_armDue;NSString *_lastPeer;BOOL _probeAnswered,_onceAnswered;NSUInteger _unlockEpoch;}
- (instancetype)initWithLink:(TIOBatteryLink *)link setting:(TIOChargeLimitSetting *)setting whenIdle:(void(^)(dispatch_block_t))whenIdle after:(void(^)(NSTimeInterval,dispatch_block_t))after capsRefresh:(BOOL(^)(void))capsRefresh changed:(void(^)(void))changed{
 if((self=[super init])){_link=link;_setting=setting;_whenIdle=[whenIdle copy];_after=[after copy];_capsRefresh=[capsRefresh copy];_changed=[changed copy];
  __weak typeof(self) weak=self;
  link.upTimeout=^(NSString *peer){typeof(self) s=weak;if(!s||!TIOBatteryLimitWireTarget(s->_setting.shown))return;
   s->_whenIdle(^{typeof(self) t=weak;if(t&&TIOBatteryLimitWireTarget(t->_setting.shown)&&[peer isEqual:t->_link.currentPeer]&&![t->_link linkNotUp]){
    NSUInteger before=t->_link.limitReplies;
    [t->_link probeLimit:^{t->_probeAnswered=t->_link.limitReplies>before;}];   /* answered: runs just after done */
   }});
  };
 }return self;
}
- (double)now{return _link.clock?_link.clock():NSDate.date.timeIntervalSince1970;}
- (void)changed{if(_changed)_changed();}
- (void)send:(int)full link:(TIOBatteryLink *)link setting:(TIOChargeLimitSetting *)setting whenIdle:(void(^)(dispatch_block_t))whenIdle done:(void(^)(BOOL ok))done{
 whenIdle(^{[self sendNow:full link:link setting:setting once:NO done:done];});
}
- (void)sendNow:(int)full link:(TIOBatteryLink *)link setting:(TIOChargeLimitSetting *)setting once:(BOOL)once done:(void(^)(BOOL ok))done{
 __weak typeof(self) weak=self;
 NSUInteger before=link.limitReplies;NSString *peer=link.currentPeer;
 TBQCommand q=[setting commandToSendWithFull:full];BOOL query=q.flags==TBL_F_QUERY;
  void(^ended)(void)=^{typeof(self) s=weak;
   BOOL ok=link.limitReplies>before&&link.lastResult==TBA_R_OK;
   if(s){
    if(once&&ok)s->_onceAnswered=YES;   /* answered: runs just after done */
    if(ok&&!full&&!query&&peer.length)s.armedPeer=peer;
    /* An earlier OK no longer stands for the setting: a try that follows must not take it for one. */
    if(!query&&!ok&&link.limitSupported){s.pending=YES;s.armedPeer=nil;}
    if(!query&&!full)s.note=ok||link.busy?nil:link.note;   /* busy: the note is another request's, not this one's */
    [s changed];
   }
   if(done)done(ok);};
  if(once)[link limitOnce:q.target flags:q.flags done:ended];else [link limit:q.target flags:q.flags done:ended];
}
/* An accepted unlock: at most one status question and one LIMIT, both bounded here. Asked directly, not through arm:,
   whose resyncs and 30 s tries stay as they are. */
- (void)unlocked{
 NSUInteger mine=++_unlockEpoch;NSString *peer=_link.currentPeer;
 if(!peer.length||![self unlockOwes])return;
 /* Only the fast re-arms used up while the glasses were locked are given back: if this one LIMIT is lost too, the next
    three returns to the app may send it again, up to 4 times each. The slow tries and the resyncs keep their counts.
    Nothing is scheduled here. */
 _refusedArms=0;
 if(_link.caps){[self sendAfterUnlock:peer mine:mine];return;}
 if(!_capsRefresh||!_capsRefresh())return;
 __weak typeof(self) weak=self;_after(4,^{[weak sendAfterUnlock:peer mine:mine];});
}
/* A limit is chosen, not off, and a request may go out now. An earlier reply that carried the limit doesn't count: it is
   forgotten only when RayNeo reports the link up again, so glasses that restarted without that event would keep none. */
- (BOOL)unlockOwes{return TIOBatteryLimitWireTarget(_setting.shown)&&_link.sendingAllowed;}
- (void)sendAfterUnlock:(NSString *)peer mine:(NSUInteger)mine{
 __weak typeof(self) weak=self;
 _whenIdle(^{typeof(self) s=weak;
  if(!s||mine!=s->_unlockEpoch||![s->_link.currentPeer isEqual:peer]||!s->_link.limitSupported||![s unlockOwes])return;
  [s sendNow:0 link:s->_link setting:s->_setting once:YES done:nil];});
}
- (void)armLater{
 if(!_setting.chosen)return;
 self.pending=YES;[self changed];
 if(_slowRetries>=10||(_armDue&&_armDue<=[self now]+30))return;
 _slowRetries++;[self scheduleArm:30];
}
- (void)scheduleArm:(NSTimeInterval)after{
 NSString *peer=_link.currentPeer;NSUInteger mine=++_armEpoch;_armDue=0;if(!peer.length||!_setting.chosen)return;
 __weak typeof(self) weak=self;
 _armDue=[self now]+after;
 _after(after,^{typeof(self) s=weak;
  if(!s||mine!=s->_armEpoch)return;s->_armDue=0;
  if(![s->_link.currentPeer isEqual:peer])return;
  if(s->_link.caps){[s attempt:peer mine:mine left:3];return;}
  /* Nothing is sent without the capability bits, so an older attempt's reason is not this one's. */
  s->_armDue=[s now]+4;
  if(!s->_capsRefresh||!s->_capsRefresh()){s->_armDue=0;s.note=nil;[s armLater];return;}
  s->_after(4,^{typeof(self) t=weak;
   if(!t||mine!=t->_armEpoch)return;t->_armDue=0;
   if(![t->_link.currentPeer isEqual:peer])return;
   if(!t->_link.caps){t.note=nil;[t armLater];return;}   /* no capability sample yet: try again later, visibly */
   [t attempt:peer mine:mine left:3];});
 });
}
- (void)attempt:(NSString *)peer mine:(NSUInteger)mine left:(unsigned)left{
 if(!_setting.chosen||!_link.limitSupported||[self.armedPeer isEqual:peer])return;
 __weak typeof(self) weak=self;TIOBatteryLink *link=_link;
 _armDue=-1;   /* ready now, waiting for the recorder's idle slot */
 _whenIdle(^{typeof(self) s=weak;if(!s||mine!=s->_armEpoch)return;s->_armDue=0;
  if(![link.currentPeer isEqual:peer]||!s->_setting.chosen)return;
  if([s.armedPeer isEqual:peer]&&link.limitKnown&&[link limitWord:TBL_W_TARGET]==TIOBatteryLimitWireTarget(s->_setting.shown)&&
     (([link limitWord:TBL_W_FLAGS]&1)!=0)==s->_setting.reportFull)return;
  [s sendNow:0 link:link setting:s->_setting once:NO done:^(BOOL ok){typeof(self) t=weak;
   if(!t||ok||mine!=t->_armEpoch)return;
   if(!left){[t armLater];return;}
   t->_armDue=[t now]+2;
   t->_after(2,^{typeof(self) u=weak;if(u&&mine==u->_armEpoch){u->_armDue=0;if([u->_link.currentPeer isEqual:peer])[u attempt:peer mine:mine left:left-1];}});
  }];
 });
}
- (void)newPeer{_armEpoch++;_unlockEpoch++;_armDue=0;self.armedPeer=nil;_slowRetries=0;_resyncs=0;_resyncAt=0;_refusedArms=0;}
- (void)answered:(const uint16_t *)words{
 /* Either way an earlier attempt's reason no longer applies: the glasses answered, with the setting or with another one. */
 BOOL probe=_probeAnswered,once=_onceAnswered;_probeAnswered=_onceAnswered=NO;
 if(![_setting differsFromReply:words]){_refusedArms=0;if(self.pending||_resyncs||self.note){self.pending=NO;_resyncs=0;self.note=nil;[self changed];}return;}
 self.pending=YES;self.note=nil;self.armedPeer=nil;[self changed];
 if(once)return;   /* the one LIMIT after an unlock: no second one follows it */
 if(probe){uint8_t target=TIOBatteryLimitWireTarget(_setting.shown);
  if(!target)return;
  if(words[TBL_W_TARGET]!=target){[self arm:0];return;}   /* probe found the limit lost: bounded but not throttled */
 }
 if(_resyncs>=3||(_resyncAt&&[self now]-_resyncAt<30))return;
 _resyncs++;_resyncAt=[self now];[self arm:0];
}
/* Re-arms through arm: (bounded there). A refused set LIMIT is left to its own sender's retry. With the limit chosen
   off nothing is sent, refused or lost (the glasses' disarm is off already). */
- (void)refused:(uint8_t)op flags:(uint8_t)flags lost:(BOOL)lost{
 if(!_setting.chosen)return;
 /* Off chosen: the glasses' disarm is off already, refused or lost: nothing is sent, the row and the counters stay. */
 if(!TIOBatteryLimitWireTarget(_setting.shown))return;
 self.armedPeer=nil;self.pending=YES;self.note=_link.note;[self changed];
 if(op==TBQ_OP_LIMIT&&!(flags&TBL_F_QUERY))return;
 [self arm:2];
}
/* The link came up (also for the same id): the glasses may have restarted or refused something meanwhile. The last
   LIMIT reply no longer says what they do (nothing claims Saved until one does), and a chosen level is sent again 5 s
   later with fresh counters. Off chosen: sent only while it is still owed (pending: its last send did not reach the
   glasses, which may go on holding at the level from before). */
- (BOOL)linkUpOwes{return _setting.chosen&&(self.pending||TIOBatteryLimitWireTarget(_setting.shown));}
- (void)noteDevice{_lastPeer=_link.currentPeer;}
/* A fast re-arm, counted: the link-up itself, the same id back and refusals share 3 per link-up or connection, then
   armLater (30 s, at most 10). While every reply is refused or missing, a link-up sends at most 52 LIMITs (3 chains of
   up to 4, 2 s apart, then 10 of 4, 30 s apart). An accepted unlock sends one and gives only the 3 fast chains back. A
   matching reply resets the fast count, so otherwise the bound is one re-arm per refusal, at least 2 s after it. */
- (void)arm:(NSTimeInterval)after{if(!_setting.chosen)return;if(_refusedArms<3){_refusedArms++;[self scheduleArm:after];}else [self armLater];}
/* A device id set. Another id: new glasses, the counters start again and the setting is sent (as before). The same id
   back (the stock app's disconnect call cleared it with no notification, and the link may have come up before it
   returned): the chosen level is sent again unless these glasses already answered it; off only while still owed. */
- (void)deviceSet{
 NSString *peer=_link.currentPeer;if(!peer.length)return;
 if(![peer isEqual:_lastPeer]){_lastPeer=peer;[self newPeer];[self arm:5];return;}
 if(![self linkUpOwes]||[self.armedPeer isEqual:peer])return;
 [self arm:5];
}
- (void)linkUp{
 [_link forgetLimit];[self changed];
 if(![self linkUpOwes])return;
 [self newPeer];
 /* No id yet (cleared by a disconnect call): nothing can be sent now, so the row says Not saved until it is. */
 if(!_link.currentPeer.length){self.pending=YES;[self changed];return;}
 [self arm:5];
}
@end
