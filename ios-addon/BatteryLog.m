#import "BatteryLog.h"
#include "battery_codec.h"
#include <math.h>

static id Or(BOOL ok,id value){return ok?value:NSNull.null;}
static NSNumber *Round(double v,int decimals){double f=pow(10,decimals);return @(round(v*f)/f);}
static id Bit(const TIOBatterySide *s,TIOBatteryReg reg,unsigned bit){int b=TIOBatteryBit(s,reg,bit);return b<0?NSNull.null:@(b);}
static NSString *Hex(uint16_t w){return [NSString stringWithFormat:@"%04X",w];}

NSDictionary *TIOBatteryLogLimit(NSMutableDictionary *h,unsigned target,unsigned flags,unsigned result,const uint16_t *words){
 static NSString *const why[]={@"off",@"charging",@"held",@"full_once",@"no_level",@"low_vcell",@"unsafe",@"no_source"};
 _Static_assert(sizeof why/sizeof *why==TBL_WHY_LAST+1,"one name per TBL_WHY_*");
 static NSString *const source[]={@"none",@"usb",@"box"};
 h[@"query"]=@((flags&TBL_F_QUERY)!=0);h[@"target"]=@(target);h[@"report"]=@((flags&TBL_F_REPORT)!=0);
 h[@"full"]=flags&TBL_F_FULL_SET?@"set":flags&TBL_F_FULL_CLEAR?@"clear":@"none";h[@"result"]=TIOBatteryLogResult(result);
 if(words){
  h[@"armed_target"]=@(words[TBL_W_TARGET]);h[@"report_on"]=@((words[TBL_W_FLAGS]&1)!=0);h[@"full_in_force"]=@((words[TBL_W_FLAGS]&2)!=0);
  h[@"held_left"]=@((words[TBL_W_HELD]&1)!=0);h[@"held_right"]=@((words[TBL_W_HELD]&2)!=0);h[@"would_answer_100"]=@((words[TBL_W_HELD]&4)!=0);
  int asked=TIOBatteryLimitAskedSeconds(words[TBL_W_HELD]),answer=TIOBatteryLimitAnswer(words[TBL_W_SOURCE]);
  h[@"charger_asked_s"]=asked<0?(id)NSNull.null:@(asked);h[@"charger_answer_pct"]=answer<0?(id)NSNull.null:@(answer);
  for(unsigned c=0;c<2;c++){NSString *side=c?@"right":@"left";uint16_t level=words[TBL_W_LEVEL_LEFT+c];unsigned w=words[TBL_W_WHY_LEFT+c];
   h[[side stringByAppendingString:@"_level_pct"]]=level==TBL_LEVEL_NONE?(id)NSNull.null:@(TIOBatteryPercent(level));
   h[[side stringByAppendingString:@"_why"]]=w<=TBL_WHY_LAST?why[w]:@"unknown";}
  h[@"source"]=source[TIOBatteryLimitSource(words[TBL_W_SOURCE])];
 }
 return h;
}
unsigned TIOBatteryLogPages(const TIOBatterySide *s){unsigned n=0;for(unsigned p=0;p<TBA_PAGES;p++)n+=s->have>>p&1;return n;}
NSString *TIOBatteryLogResult(unsigned result){
 switch(result){case TBA_R_OK:return @"ok";case TBA_R_BLOCKED:return @"blocked";case TBA_R_INVALID:return @"invalid";case TBA_R_UNSAFE:return @"unsafe";
  case TIOBatteryResultNoReply:return @"no_reply";case TIOBatteryResultNotSent:return @"not_sent";default:return [NSString stringWithFormat:@"result_%u",result];}
}
NSArray *TIOBatteryLogRegisters(void){
 NSMutableArray *pages=[NSMutableArray new];
 for(unsigned p=0;p<TBA_PAGES;p++){NSMutableArray *words=[NSMutableArray new];
  for(unsigned i=0;i<TBA_WORDS;i++){uint16_t reg=tba_regs[p][i];TIOBatteryReg slot=(TIOBatteryReg)(p*TBA_WORDS+i);
   [words addObject:reg==TBA_NONE?NSNull.null:[NSString stringWithFormat:@"0x%03X %@",reg,TIOBatteryRegName(slot)]];}
  [pages addObject:words];}
 return pages;
}
NSDictionary *TIOBatteryLogSide(const TIOBatterySide *s){
 uint16_t w;double lo,hi;NSMutableDictionary *d=[NSMutableDictionary new];
 d[@"level_pct"]=Or(TIOBatteryWord(s,TIOBatRepSOC,&w),Round(TIOBatteryPercent(w),2));
 d[@"vcell_mv"]=Or(TIOBatteryWord(s,TIOBatVCell,&w),Round(TIOBatteryMillivolts(w),1));
 d[@"current_ma"]=Or(TIOBatteryWord(s,TIOBatCurrent,&w),Round(TIOBatteryMilliamps(w),2));
 d[@"avg_current_ma"]=Or(TIOBatteryWord(s,TIOBatAvgCurrent,&w),Round(TIOBatteryMilliamps(w),2));
 d[@"temp_c"]=Or(TIOBatteryWord(s,TIOBatTemp,&w),Round(TIOBatteryCelsius(w),2));
 d[@"rep_cap_mah"]=Or(TIOBatteryWord(s,TIOBatRepCap,&w),Round(TIOBatteryMah(w),2));
 d[@"full_cap_nom_mah"]=Or(TIOBatteryWord(s,TIOBatFullCapNom,&w),Round(TIOBatteryMah(w),2));
 d[@"charging_current_ma"]=Or(TIOBatteryWord(s,TIOBatChargingCurrent,&w),Round(TIOBatteryTargetMilliamps(w),1));
 d[@"charging_voltage_mv"]=Or(TIOBatteryWord(s,TIOBatChargingVoltage,&w),Round(TIOBatteryTargetMillivolts(w),1));
 BOOL range=TIOBatteryWord(s,TIOBatMaxMinVolt,&w)&&TIOBatteryVoltRange(w,&lo,&hi);
 d[@"max_vcell_mv"]=Or(range,@(hi));d[@"min_vcell_mv"]=Or(range,@(lo));
 d[@"chgs"]=Bit(s,TIOBatHProtCfg2,TIOBatChgFetBit);
 d[@"block_chg"]=Bit(s,TIOBatProtStatus,TIOBatBlockChgBit);
 d[@"par_en"]=Bit(s,TIOBatNPackCfg,TIOBatParEnBit);
 d[@"block_dis"]=Bit(s,TIOBatConfig2,TIOBatBlockDisBit);
 d[@"chg_wdt_en"]=Bit(s,TIOBatNProtCfg,TIOBatChgWDTEnBit);
 NSMutableArray *pages=[NSMutableArray new];
 for(unsigned p=0;p<TBA_PAGES;p++){
  if(!(s->have>>p&1)||s->at[p]<=0)continue;   /* no reply for this page (an unreadable side's later pages were never asked) */
  NSMutableArray *words=[NSMutableArray new];
  for(unsigned i=0;i<TBA_WORDS;i++)[words addObject:(s->valid[p]>>i&1)?Hex(s->words[p][i]):NSNull.null];
  [pages addObject:@{@"page":@(p),@"sent":Round(s->sentAt[p],3),@"at":Round(s->at[p],3),@"valid":[NSString stringWithFormat:@"%02X",s->valid[p]],@"words":words}];
 }
 d[@"pages"]=pages;d[@"unreadable"]=@(TIOBatterySideUnreadable(s));
 return d;
}
NSData *TIOBatteryLogLine(NSDictionary *object){
 NSMutableData *data=[[NSJSONSerialization dataWithJSONObject:object options:NSJSONWritingSortedKeys error:nil] mutableCopy];
 if(!data)return nil;[data appendBytes:"\n" length:1];return data;
}

@implementation TIOBatteryRecorder {
 TIOBatteryLink *_link;NSURL *_dir;NSDate *(^_clock)(void);NSFileHandle *_handle;NSUInteger _gen;BOOL _sampling;NSMutableArray *_queue;BOOL _draining;
 NSISO8601DateFormatter *_iso;NSString *_stopWhy;
 unsigned _pages;NSString *_peer;   /* the start line's pages per side, and the glasses they were promised for (memory only) */
}
- (instancetype)initWithLink:(TIOBatteryLink *)link directory:(NSURL *)dir clock:(NSDate *(^)(void))clock{
 if((self=[super init])){
  _link=link;_dir=dir;_clock=[clock copy]?:[^{return [NSDate date];} copy];_interval=5;_minimumGap=1;_keepFiles=20;
  _iso=[NSISO8601DateFormatter new];_iso.formatOptions=NSISO8601DateFormatWithInternetDateTime|NSISO8601DateFormatWithFractionalSeconds;_iso.timeZone=NSTimeZone.localTimeZone;
  __weak typeof(self) weak=self;
  link.holdEnded=^(uint8_t op,uint16_t periods,unsigned result,const uint16_t *words){[weak hold:op periods:periods result:result words:words];};
 }
 return self;
}
- (NSMutableDictionary *)line:(NSString *)type{NSDate *now=_clock();return [@{@"type":type,@"time":[_iso stringFromDate:now],@"t":Round(now.timeIntervalSince1970,3)} mutableCopy];}
- (void)write:(NSDictionary *)object{
 NSData *line=TIOBatteryLogLine(object);if(!_handle||!line)return;
 @try{[_handle writeData:line];}@catch(NSException *e){(void)e;}
 if(_changed)_changed();
}
- (void)prune{
 NSArray<NSURL *> *files=[[NSFileManager.defaultManager contentsOfDirectoryAtURL:_dir includingPropertiesForKeys:nil options:0 error:nil]
  filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"lastPathComponent BEGINSWITH 'battery-' AND pathExtension == 'jsonl'"]];
 files=[files sortedArrayUsingComparator:^NSComparisonResult(NSURL *a,NSURL *b){return [a.lastPathComponent compare:b.lastPathComponent];}];
 for(NSUInteger i=0;i+_keepFiles<files.count+1&&i<files.count;i++)[NSFileManager.defaultManager removeItemAtURL:files[i] error:nil];
}
- (BOOL)startWithCaps:(uint32_t)caps{
 NSAssert(NSThread.isMainThread,@"main only");
 if(_recording)return YES;
 if(![NSFileManager.defaultManager createDirectoryAtURL:_dir withIntermediateDirectories:YES attributes:nil error:nil])return NO;
 [self prune];
 NSDateFormatter *f=[NSDateFormatter new];f.locale=[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];f.dateFormat=@"yyyyMMdd-HHmmss";
 NSURL *url=[_dir URLByAppendingPathComponent:[NSString stringWithFormat:@"battery-%@.jsonl",[f stringFromDate:_clock()]]];
 for(unsigned n=2;[NSFileManager.defaultManager fileExistsAtPath:url.path];n++)
  url=[_dir URLByAppendingPathComponent:[NSString stringWithFormat:@"battery-%@-%u.jsonl",[f stringFromDate:_clock()],n]];
 if(![NSFileManager.defaultManager createFileAtPath:url.path contents:nil attributes:nil])return NO;
 _handle=[NSFileHandle fileHandleForWritingAtPath:url.path];if(!_handle)return NO;
 _file=url;_samples=0;_lastSample=nil;_recording=YES;NSUInteger gen=++_gen;
 _pages=TIOBatteryPagesForCaps(caps);_peer=_link.currentPeer;
 NSMutableDictionary *start=[self line:@"start"];
 [start addEntriesFromDictionary:@{@"format":@1,@"interval_s":@(_interval),@"caps":[NSString stringWithFormat:@"0x%08X",caps],@"pages":@(TIOBatteryPagesForCaps(caps)),@"registers":TIOBatteryLogRegisters()}];
 [self write:start];
 [self tick:gen];
 return YES;
}
- (void)stop:(NSString *)why{
 if(!_recording)return;
 _recording=NO;_gen++;_stopWhy=why?:@"switch";
 if(!_sampling)[self close];   /* else the sample under way is written first, then the stop line */
}
- (void)close{
 NSMutableDictionary *stop=[self line:@"stop"];stop[@"why"]=_stopWhy?:@"switch";stop[@"samples"]=@(_samples);[self write:stop];
 @try{[_handle synchronizeFile];[_handle closeFile];}@catch(NSException *e){(void)e;}_handle=nil;if(_changed)_changed();}
- (void)tick:(NSUInteger)gen{
 if(!_recording||gen!=_gen)return;
 if((_link.busy&&!_link.levelsReading)||_sampling||_queue.count){[self after:0.5 gen:gen];return;}   /* a refresh, a hold or a waiting request first */
 [self sampleNow];
}
- (void)after:(double)seconds gen:(NSUInteger)gen{
 __weak typeof(self) weak=self;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(seconds*NSEC_PER_SEC)),dispatch_get_main_queue(),^{[weak tick:gen];});
}
- (void)sampleNow{
 NSAssert(NSThread.isMainThread,@"main only");
 if(_sampling||(_link.busy&&!_link.levelsReading))return;
 _sampling=YES;NSDate *began=_clock();NSUInteger gen=_gen;__weak typeof(self) weak=self;
 /* As many pages as the start line promised, while the same glasses are connected. */
 unsigned pages=_peer.length&&[_link.currentPeer isEqual:_peer]?_pages:0;
 NSDate *previous=_link.readAt;
 [_link sample:^{[weak sampled:began gen:gen previous:previous];} minimumPages:pages];
}
- (void)sampled:(NSDate *)began gen:(NSUInteger)gen previous:(NSDate *)previous{
 NSMutableDictionary *sample=_handle?[self sampleLine:began fresh:_link.readAt!=previous]:nil;
 /* TMG20 glasses: the limit's status (a QUERY, which changes nothing) goes into the same sample line; only after pages
    the glasses answered, never after a refusal or a silence. */
 if(sample&&_link.lastResult==TBA_R_OK&&_link.limitSupported){
  __weak typeof(self) weak=self;NSUInteger before=_link.limitReplies;
  [_link limit:0 flags:TBL_F_QUERY done:^{[weak queried:sample replies:before began:began gen:gen];}];return;
 }
 [self finish:sample began:began gen:gen];
}
- (void)queried:(NSMutableDictionary *)sample replies:(NSUInteger)before began:(NSDate *)began gen:(NSUInteger)gen{
 /* Only a reply to this query counts: an OK with no new reply means the query never left (the link was busy). */
 unsigned result=_link.lastResult;BOOL fresh=_link.limitReplies>before;if(result==TBA_R_OK&&!fresh)result=TIOBatteryResultNotSent;
 uint16_t words[TBA_WORDS];
 for(unsigned i=0;i<TBA_WORDS;i++)words[i]=[_link limitWord:i];
 sample[@"limit"]=TIOBatteryLogLimit([NSMutableDictionary dictionary],0,TBL_F_QUERY,result,result==TBA_R_OK&&fresh&&_link.limitKnown?words:NULL);
 [self finish:sample began:began gen:gen];
}
/* The sample line from the readout just ended (not yet written). */
- (NSMutableDictionary *)sampleLine:(NSDate *)began fresh:(BOOL)fresh{
  unsigned result=_link.lastResult;BOOL sent=fresh&&result!=TIOBatteryResultNotSent;
  NSMutableDictionary *sample=[self line:@"sample"];
  sample[@"n"]=@(++_samples);sample[@"duration_s"]=Round([_clock() timeIntervalSinceDate:began],3);sample[@"result"]=TIOBatteryLogResult(result);sample[@"note"]=_link.note?:NSNull.null;
  /* Nothing sent (not connected, an update running, other firmware): no side is written, so an older readout is
     never logged as this sample. */
  TIOBatterySide l=[_link side:0],r=[_link side:1];
  sample[@"left"]=sent&&_link.known?TIOBatteryLogSide(&l):NSNull.null;sample[@"right"]=sent&&_link.known?TIOBatteryLogSide(&r):NSNull.null;
  /* A readable side with fewer pages than the start line promised is never an unmarked "ok". */
  if(sent&&_link.known&&result==TBA_R_OK){
   unsigned nl=TIOBatteryLogPages(&l),nr=TIOBatteryLogPages(&r);
   if(nl<_pages||nr<_pages){sample[@"result"]=@"partial";
    sample[@"note"]=[NSString stringWithFormat:@"fewer pages than the start line: left %u of %u, right %u of %u",nl,_pages,nr,_pages];}
  }
  return sample;
}
- (void)finish:(NSMutableDictionary *)sample began:(NSDate *)began gen:(NSUInteger)gen{
 _sampling=NO;
 if(sample&&_handle){_lastSample=_clock();[self write:sample];}
 if(!_recording&&_handle)[self close];
 [self drain];
 if(_recording&&gen==_gen){double spent=[_clock() timeIntervalSinceDate:began];[self after:fmax(_interval-spent,_minimumGap) gen:gen];}
}
- (void)whenIdle:(void(^)(void))block{
 if(!block)return;
 if(!_queue)_queue=[NSMutableArray new];
 if(!_queue.count&&!_sampling&&!(_link.busy&&!_link.levelsReading)){block();return;}
 [_queue addObject:[block copy]];[self drain];
}
/* Runs the oldest waiting block once neither a sample nor another request holds the link; the next one waits for the
   request that block made. Every block runs, in order: none is dropped. */
- (void)drain{
 while(_queue.count&&!_sampling&&!(_link.busy&&!_link.levelsReading)){void(^block)(void)=_queue.firstObject;[_queue removeObjectAtIndex:0];block();}
 if(!_queue.count||_draining)return;
 _draining=YES;__weak typeof(self) weak=self;   /* one poll at a time while something waits */
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(0.25*NSEC_PER_SEC)),dispatch_get_main_queue(),^{typeof(self) s=weak;if(!s)return;s->_draining=NO;[s drain];});
}
- (void)hold:(uint8_t)op periods:(uint16_t)periods result:(unsigned)result words:(const uint16_t *)words{
 if(!_recording||!_handle)return;
 if(op==TBQ_OP_LIMIT&&(periods&0xff)==TBL_F_QUERY)return;   /* a sample's own status query: written inside the sample line */
 if(op==TBQ_OP_LIMIT){[self write:TIOBatteryLogLimit([self line:@"limit"],periods>>8,periods&0xff,result,words)];return;}
 NSMutableDictionary *h=[self line:@"hold"];
 h[@"op"]=op==TBQ_OP_HOLD?@"hold":op==TBQ_OP_RELEASE?@"release":[NSString stringWithFormat:@"op_%u",op];
 h[@"periods"]=@(periods);h[@"result"]=TIOBatteryLogResult(result);
 if(words){unsigned why=words[TBH_W_REASON];
  [h addEntriesFromDictionary:@{@"active":@(words[TBH_W_ACTIVE]),@"left_s":@(words[TBH_W_LEFT_PERIODS]/2.0),@"skips_left":@(words[TBH_W_SKIPS_LEFT]),
   @"skips_right":@(words[TBH_W_SKIPS_RIGHT]),@"reason":@(why),@"cap":@(words[TBH_W_CAP])}];
  static NSString *const reasons[]={@"none",@"time_up",@"cable_removed",@"phone",@"clock",@"record",@"gate",@"total"};
  h[@"reason_text"]=why<=TBH_END_LAST?reasons[why]:@"unknown";}
 [self write:h];
}
@end
