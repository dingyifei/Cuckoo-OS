#import "HeadingProbe.h"
#import "TIOLanguage.h"
#include <math.h>
#include <stdatomic.h>

static const NSTimeInterval AnswerSeconds=5,StallSeconds=3,RateSeconds=2,PairSeconds=1.5,LateSeconds=60;
static _Atomic uint32_t LastSession;   /* the session started last; 0 before the first */
static NSData *Payload(NSDictionary *event){
 if(![event isKindOfClass:NSDictionary.class]||![event[@"eventType"] isEqual:@"messageReceived"])return nil;NSDictionary *m=event[@"message"];
 if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"] isEqual:@(THD_BUSINESS)]||![m[@"payload"] isKindOfClass:NSData.class])return nil;
 return m[@"payload"];
}
BOOL TIOHeadingProbeIsReply(NSDictionary *event){
 NSData *p=Payload(event);uint32_t named=0,last=atomic_load(&LastSession);return p&&last&&thd_frame(p.bytes,p.length,&named)&&named==last;
}
/* A text with places for values. By its key, which the compiler must not take for the format. */
static NSString *Format(NSString *key){return TIOText(key);}
NSString *TIOHeadingDegrees(double degrees){return [NSString stringWithFormat:@"%ld°",lround(degrees)%360];}
NSString *TIOHeadingDifference(double degrees){long d=lround(degrees);return [NSString stringWithFormat:d?@"%+ld°":@"%ld°",d];}
NSString *TIOHeadingMode(unsigned mode){
 return mode==THD_MODE_NONE?TIOText(@"headingProbe.mode.none"):mode==THD_MODE_COMPASS?TIOText(@"headingProbe.mode.compass"):mode==THD_MODE_GYRO?TIOText(@"headingProbe.mode.gyro"):@"–";
}
NSString *TIOHeadingConfidence(double c){return c<0?@"–":[NSString stringWithFormat:@"%.2f",c];}
NSString *TIOHeadingYesNo(uint8_t v){return v>1?@(v).stringValue:TIOText(v?@"headingProbe.yes":@"headingProbe.no");}
NSString *TIOHeadingSensor(uint8_t sensor){return sensor==THD_SENSOR_ST?@"ST":sensor==THD_SENSOR_TDK?@"TDK":@(sensor).stringValue;}
NSString *TIOHeadingReason(THDValue v){
 switch(v.reason){
  case THD_REASON_NONE:return v.valid?@"–":TIOText(@"headingProbe.reason.0");
  case THD_REASON_COMPASS:return TIOText(@"headingProbe.reason.2");
  case THD_REASON_MOTION:return TIOText(@"headingProbe.reason.3");
  case THD_REASON_CALIBRATION:return TIOText(v.calibrated?@"headingProbe.reason.4.field":@"headingProbe.reason.4");
  case THD_REASON_WEAK:return TIOText(@"headingProbe.reason.5");
  case THD_REASON_DISTURBED:return TIOText(@"headingProbe.reason.6");
 }
 return @(v.reason).stringValue;
}
NSString *TIOHeadingTurn(THDValue v){
 if(isnan(v.yaw))return @"–";
 long right=-lround(v.yaw);return right?[NSString stringWithFormat:Format(right>0?@"headingProbe.turn.right":@"headingProbe.turn.left"),labs(right)]:@"0°";
}
@implementation TIOHeadingMark
- (instancetype)initWithValue:(THDValue)v phone:(double)phone at:(NSTimeInterval)at{
 if((self=[super init])){_value=v;_valid=v.valid;_phone=phone;_difference=v.valid?thd_difference(v.heading,phone):0;_at=at;}
 return self;
}
@end
NSString *TIOHeadingMarkText(TIOHeadingMark *m){
 THDValue v=m.value;
 if(!m.valid)return [NSString stringWithFormat:Format(@"headingProbe.mark.invalid"),m.at,TIOHeadingDegrees(m.phone),TIOHeadingTurn(v),TIOHeadingReason(v)];
 return [NSString stringWithFormat:Format(@"headingProbe.mark.line"),m.at,TIOHeadingDegrees(v.heading),TIOHeadingDegrees(m.phone),TIOHeadingDifference(m.difference),TIOHeadingTurn(v),TIOHeadingMode(v.mode),v.confidence];
}

@implementation TIOHeadingProbe{
 NSString *_peerNow;NSMutableDictionary<NSString *,NSData *> *_owed;uint32_t _session,_counter,_request;int _result;NSTimeInterval _started,_first,_last;
 NSMutableArray<NSNumber *> *_reasons;   /* beside _times: the reason of an invalid value, -1 for a valid one */
 NSUInteger _why[256];NSTimeInterval _invalidFor;uint8_t _calibratedFirst;uint16_t _cellsMost;   /* invalid values by reason; seconds of invalid values without a valid one between them */
 BOOL _looked,_tried;double _yaw,_side,_sideLow,_sideHigh,_upLow,_upHigh,_sidewaysMost,_upDownMost;     /* _side: the yaw counted on past 180 degrees; _tried: far enough, with enough cells, for a calibration */
 NSMutableArray<NSNumber *> *_times;NSMutableArray<TIOHeadingMark *> *_marks;
}
- (instancetype)init{
 if((self=[super init])){
  _peer=^NSString *{return nil;};_allowed=^BOOL{return NO;};_hold=^NSString *{return nil;};_send=^BOOL(NSData *d,NSString *p){(void)d;(void)p;return NO;};
  _compass=^(BOOL on){(void)on;};_clock=^NSTimeInterval{return NSProcessInfo.processInfo.systemUptime;};
  _firstValid=-1;_times=[NSMutableArray new];_reasons=[NSMutableArray new];_marks=[NSMutableArray new];_owed=[NSMutableDictionary new];
 }
 return self;
}
- (void)tell{if(self.changed)self.changed();}
- (NSArray<TIOHeadingMark *> *)marks{return [_marks copy];}
- (NSTimeInterval)age{return _hasValue?MAX(0,self.clock()-_last):0;}
- (BOOL)stalled{return _running&&_hasValue&&self.age>StallSeconds;}
- (NSString *)problemText{
 if(![_problem hasPrefix:@"headingProbe.refused"])return _problem?TIOText(_problem):nil;
 return [NSString stringWithFormat:Format(_problem),_result];
}
- (double)rate{
 NSTimeInterval now=self.clock(),over=MIN(RateSeconds,now-_started);if(!_running||over<=0)return 0;
 NSUInteger n=0;for(NSNumber *at in _times)if(now-at.doubleValue<=RateSeconds)n++;
 return (double)n/MAX(over,0.5);
}
- (BOOL)hasPair{return _hasValue&&_value.valid&&_hasPhone&&self.age<PairSeconds;}
- (double)difference{return thd_difference(_value.heading,_phone);}
- (BOOL)canMark{return _hasValue&&_hasPhone&&self.age<PairSeconds;}
- (double)sideways{return _looked?MIN(360,_sideHigh-_sideLow):0;}
- (double)upDown{return _looked?_upHigh-_upLow:0;}
- (unsigned)reason{
 unsigned found=_value.reason,most=0;NSCountedSet<NSNumber *> *all=[[NSCountedSet alloc]initWithArray:_reasons];
 for(NSNumber *n in all){unsigned c=(unsigned)[all countForObject:n],code=(unsigned)n.intValue;if(n.intValue>=0&&(c>most||(c==most&&code<found))){most=c;found=code;}}
 return found;
}
- (NSString *)adviceText{
 if(!_running||!_hasValue||_value.valid||self.stalled)return nil;
 unsigned why=self.reason;BOOL fitted=_value.calibrated!=0;
 /* The other reasons are not the calibration's, so their own words stay. Below the range nothing was tried, so nothing was refused. */
 if(_invalidFor>=LateSeconds&&(why==THD_REASON_CALIBRATION||why==THD_REASON_DISTURBED))
  return [NSString stringWithFormat:Format(fitted||_tried?@"headingProbe.late":_cellsMost?@"headingProbe.late.look":@"headingProbe.late.empty"),why];
 switch(why){
  case THD_REASON_COMPASS:return TIOText(@"headingProbe.wait.compass");
  case THD_REASON_MOTION:return TIOText(@"headingProbe.wait.motion");
  case THD_REASON_CALIBRATION:return TIOText(fitted?@"headingProbe.wait.field":_value.cells?@"headingProbe.wait.look":@"headingProbe.wait.still");
  case THD_REASON_WEAK:return TIOText(@"headingProbe.wait.weak");
  case THD_REASON_DISTURBED:return TIOText(@"headingProbe.wait.disturbed");
 }
 return [NSString stringWithFormat:Format(@"headingProbe.wait.other"),why];
}
- (NSString *)refusal{
 if(_running)return @"headingProbe.problem.running";
 if(!self.peer().length)return @"headingProbe.problem.away";
 NSString *no=self.hold();if(no)return no;
 return self.allowed()?nil:@"headingProbe.problem.background";
}
- (NSData *)command:(uint8_t)type{
 uint8_t out[THD_COMMAND];_counter++;THDCommand c={.type=type,.session=_session,.counter=_counter,.request=_counter};
 size_t n=thd_command(out,&c);return n?[NSData dataWithBytes:out length:n]:nil;
}
- (void)forget{
 _hasValue=_hasPhone=_silent=_accepted=NO;_firstValid=-1;_count=0;_first=_last=0;[_times removeAllObjects];[_reasons removeAllObjects];[_marks removeAllObjects];
 _value=(THDValue){0};memset(_why,0,sizeof _why);_invalidFor=0;_calibratedFirst=0;_cellsMost=0;_restarts=0;_looked=_tried=NO;_sidewaysMost=_upDownMost=0;
}
- (BOOL)start{
 NSString *no=[self refusal];if(no){if(!_running){_problem=no;[self tell];}return NO;}
 [self forget];_problem=nil;_peerNow=[self.peer() copy];uint32_t before=_session;do _session=arc4random();while(!_session||_session==before);
 atomic_store(&LastSession,_session);_started=self.clock();
 if(!self.send([self command:THD_START],_peerNow)){_problem=@"headingProbe.problem.send";_peerNow=nil;[self tell];return NO;}
 _request=_counter;[_owed removeObjectForKey:_peerNow];   /* the glasses drop the old session for the new one */
 _running=YES;self.compass(YES);[self tell];return YES;
}
/* The one way out of a session. The STOP goes to the glasses that got the START, now or once they are back. Why they can't get it now
 * is not asked: glasses that are away for our features may still have their link, and then they measure on. idle: the glasses said
 * that nothing runs, so there is nothing to stop. */
- (void)end:(NSString *)problem idle:(BOOL)idle{
 if(!_running)return;
 _running=_silent=_accepted=_hasValue=_hasPhone=NO;_problem=problem;self.compass(NO);
 if(!idle){NSData *stop=[self command:THD_STOP];if(!self.send(stop,_peerNow))_owed[_peerNow]=stop;}
 _peerNow=nil;[self tell];
}
- (void)end:(NSString *)problem{[self end:problem idle:NO];}
- (void)stop{[self end:nil];}
- (void)close{[self end:nil];[self forget];_problem=nil;[self tell];}
- (void)background{[self end:@"headingProbe.problem.background"];}
- (void)peerChanged{
 NSString *now=self.peer();
 if(_running&&![now isEqual:_peerNow])[self end:now.length?@"headingProbe.problem.peer":@"headingProbe.problem.dropped"];
 if(!now.length)return;
 NSData *stop=_owed[now];if(stop&&self.send(stop,now))[_owed removeObjectForKey:now];
 [self tell];
}
- (void)tick{
 if(!_running)return;
 if(![self.peer() isEqual:_peerNow]){[self peerChanged];return;}
 NSString *no=self.hold()?:(self.allowed()?nil:@"headingProbe.problem.background");if(no){[self end:no];return;}
 _silent=!_count&&self.clock()-_started>=AnswerSeconds;[self tell];
}
- (BOOL)mark{
 if(!self.canMark)return NO;
 [_marks addObject:[[TIOHeadingMark alloc]initWithValue:_value phone:_phone at:self.clock()-_started]];[self tell];return YES;
}
- (void)phoneHeading:(double)degrees error:(double)error{
 if(!_running)return;
 _hasPhone=error>=0&&degrees>=0&&degrees<=360;_phone=_hasPhone?fmod(degrees,360):0;   /* a NaN fails each of them */
}
/* How far the head moved for the calibration: from the first filled cell, and anew when the glasses throw the cells away. The glasses
 * widen their own range only at the fifth steady compass reading in a row, so a quick look counts here and not there. */
- (void)follow:(THDValue)v after:(uint16_t)cells{
 if(v.cells<cells){_restarts++;_looked=NO;}
 _cellsMost=MAX(_cellsMost,v.cells);if(!v.cells||isnan(v.yaw)||isnan(v.pitch))return;
 if(!_looked){_looked=YES;_side=_sideLow=_sideHigh=0;_upLow=_upHigh=v.pitch;}
 else{_side+=thd_difference(v.yaw,_yaw);_sideLow=MIN(_sideLow,_side);_sideHigh=MAX(_sideHigh,_side);_upLow=MIN(_upLow,v.pitch);_upHigh=MAX(_upHigh,v.pitch);}
 _yaw=v.yaw;_sidewaysMost=MAX(_sidewaysMost,self.sideways);_upDownMost=MAX(_upDownMost,self.upDown);
 if(self.sideways>THD_FIRST_TURN&&self.upDown>THD_FIRST_TILT&&v.cells>=THD_FIRST_CELLS)_tried=YES;
}
- (BOOL)consume:(NSDictionary *)event{
 if(!TIOHeadingProbeIsReply(event))return NO;
 NSData *p=Payload(event);THDValue v;THDResult r;
 if(!_running||![event[@"message"][@"deviceId"] isEqual:_peerNow])return YES;
 if(thd_result_decode(p.bytes,p.length,_session,_request,&r)){
  if(r.type!=THD_START)return YES;
  if(!r.result){_accepted=YES;return YES;}
  BOOL idle=thd_refused_idle(&r);_result=r.result;[self end:r.result==THD_BUSY?@"headingProbe.refused.busy":idle?@"headingProbe.refused":@"headingProbe.refused.unsure" idle:idle];return YES;
 }
 if(!thd_value_decode(p.bytes,p.length,_session,&v))return YES;
 NSTimeInterval now=self.clock();if(!_count){_first=now;_calibratedFirst=v.calibrated;}
 if(v.valid)_invalidFor=0;else{_why[v.reason]++;if(_count)_invalidFor+=MIN(1,now-_last);}
 [self follow:v after:_value.cells];
 _count++;_last=now;_value=v;_hasValue=YES;_silent=NO;if(v.valid&&_firstValid<0)_firstValid=now-_started;
 [_times addObject:@(now)];[_reasons addObject:@(v.valid?-1:v.reason)];while(_times.count&&now-_times.firstObject.doubleValue>RateSeconds){[_times removeObjectAtIndex:0];[_reasons removeObjectAtIndex:0];}
 return YES;   /* the page draws at the next tick */
}
/* What the values said about the calibration, valid or not: enough to judge why there was no direction. */
- (NSArray<NSString *> *)calibrationLines{
 NSMutableArray<NSString *> *why=[NSMutableArray new];NSUInteger invalid=0;THDValue v=_value;
 for(unsigned i=0;i<256;i++)if(_why[i]){invalid+=_why[i];[why addObject:[NSString stringWithFormat:Format(@"headingProbe.text.reason"),i,(unsigned long)_why[i]]];}
 return @[invalid?[NSString stringWithFormat:Format(@"headingProbe.text.invalid"),(unsigned long)invalid,[why componentsJoinedByString:@" · "]]:TIOText(@"headingProbe.text.noInvalid"),
  [NSString stringWithFormat:Format(@"headingProbe.text.last"),TIOText(v.valid?@"headingProbe.yes":@"headingProbe.no"),TIOHeadingReason(v),TIOHeadingMode(v.mode),TIOHeadingConfidence(v.confidence)],
  [NSString stringWithFormat:Format(@"headingProbe.text.turn"),TIOHeadingTurn(v),lround(_sidewaysMost),lround(_upDownMost)],
  [NSString stringWithFormat:Format(@"headingProbe.text.calibration"),TIOHeadingYesNo(v.calibrated),TIOHeadingYesNo(_calibratedFirst),TIOHeadingConfidence(v.quality),[NSString stringWithFormat:Format(@"headingProbe.cells"),(unsigned)v.cells,(unsigned)THD_CELLS],(unsigned)_cellsMost,(unsigned long)_restarts],
  [NSString stringWithFormat:Format(@"headingProbe.text.sensor"),TIOHeadingSensor(v.sensor)]];
}
- (NSString *)text{
 NSMutableArray<NSString *> *lines=[NSMutableArray arrayWithObject:TIOText(@"hub.row.headingProbe")];
 [lines addObject:_firstValid<0?TIOText(@"headingProbe.text.noValid"):[NSString stringWithFormat:Format(@"headingProbe.text.first"),_firstValid]];
 [lines addObject:[NSString stringWithFormat:Format(@"headingProbe.text.count"),(unsigned long)_count,_count>1&&_last>_first?(double)(_count-1)/(_last-_first):0.0]];
 if(_count)[lines addObjectsFromArray:[self calibrationLines]];
 if(!_marks.count)[lines addObject:TIOText(@"headingProbe.text.noMarks")];
 else{
  /* The average of directions: around the circle, so that +179 and -179 make 180 and not 0. */
  double x=0,y=0,largest=0;BOOL any=NO;for(TIOHeadingMark *m in _marks)if(m.valid){any=YES;double r=m.difference*M_PI/180;x+=cos(r);y+=sin(r);if(fabs(m.difference)>fabs(largest))largest=m.difference;}
  [lines addObject:any?[NSString stringWithFormat:Format(@"headingProbe.text.marks"),(unsigned long)_marks.count,TIOHeadingDifference(atan2(y,x)*180/M_PI),TIOHeadingDifference(largest)]:[NSString stringWithFormat:Format(@"headingProbe.text.marks.invalid"),(unsigned long)_marks.count]];
  [_marks enumerateObjectsUsingBlock:^(TIOHeadingMark *m,NSUInteger i,BOOL *stop){(void)stop;[lines addObject:[NSString stringWithFormat:@"%lu. %@",(unsigned long)i+1,TIOHeadingMarkText(m)]];}];
 }
 return [lines componentsJoinedByString:@"\n"];
}
@end
