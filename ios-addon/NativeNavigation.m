#import "NativeNavigation.h"
#import "TIOLanguage.h"
static unsigned U16(const uint8_t *p){return (unsigned)p[0]|((unsigned)p[1]<<8);}
#include <math.h>
#include <stdlib.h>
#include "nav_map.h"
#include "nav_text.h"
static uint32_t U32(const uint8_t *p){return p[0]|(uint32_t)p[1]<<8|(uint32_t)p[2]<<16|(uint32_t)p[3]<<24;}
// Integer narrowing wraps modulo 2^32; the receiver subtracts unsigned times.
static uint32_t MirrorMilliseconds(NSTimeInterval seconds){return (uint32_t)(uint64_t)(seconds*1000);}
static BOOL Var(const uint8_t *p,NSUInteger n,NSUInteger *at,uint32_t *v){*v=0;for(unsigned i=0;i<5;i++){if(*at>=n)return NO;uint8_t b=p[(*at)++];if(i==4&&(b&240))return NO;*v|=(uint32_t)(b&127)<<(i*7);if(!(b&128))return YES;}return NO;}
static BOOL DecodeReply(NSDictionary *event,TNReply *out,uint32_t *capabilities){
 if(![event isKindOfClass:NSDictionary.class]||![event[@"eventType"] isEqual:@"messageReceived"])return NO;
 NSDictionary *m=event[@"message"];if(![m isKindOfClass:NSDictionary.class]||![m[@"businessId"] isEqual:@15]||![m[@"payload"] isKindOfClass:NSData.class])return NO;
 NSData *d=m[@"payload"];if(d.length>512)return NO;const uint8_t *p=d.bytes;NSUInteger at=0;uint32_t version=0,type=0;NSData *json=nil;unsigned seen=0;
 while(at<d.length){uint32_t k,v;if(!Var(p,d.length,&at,&k)||k>>3>6||k>>3==0||(seen&(1u<<(k>>3))))return NO;seen|=1u<<(k>>3);
  if((k&7)==0){if(!Var(p,d.length,&at,&v))return NO;if(k>>3==1)version=v;else if(k>>3==2)type=v;}
  else if((k&7)==2){if(!Var(p,d.length,&at,&v)||v>d.length-at)return NO;if(k>>3==3)json=[d subdataWithRange:NSMakeRange(at,v)];at+=v;}else return NO;
 }
 if(version!=1||type!=6||!json)return NO;id j=[NSJSONSerialization JSONObjectWithData:json options:0 error:nil];if(![j isKindOfClass:NSDictionary.class]||![j[@"cmd"] isEqual:@"turbo_nav_v1"]||![j[@"payload"] isKindOfClass:NSDictionary.class])return NO;
 NSString *hex=j[@"payload"][@"data"];if(![hex isKindOfClass:NSString.class]||hex.length!=64)return NO;uint8_t b[32];
 for(unsigned i=0;i<32;i++){unsigned v=0;for(unsigned k=0;k<2;k++){unichar c=[hex characterAtIndex:2*i+k];unsigned x=c>='0'&&c<='9'?c-'0':c>='a'&&c<='f'?c-'a'+10:16;if(x>15)return NO;v=v*16+x;}b[i]=v;}
 if(memcmp(b,"TNA1",4)||b[4]!=1||b[5]>TN_NO_SESSION||(b[6]&~7)||b[7]>1||U32(b+16)!=60000||U32(b+20)!=32||tn_crc(b,28)!=U32(b+28))return NO;
 if(capabilities)*capabilities=U32(b+24);
 if(out)*out=(TNReply){.result=b[5],.sid=U32(b+8),.sequence=U32(b+12),.active=!!(b[6]&1),.awake=!!(b[6]&2),.stale=!!(b[6]&4),.mode=b[7]};return YES;
}
BOOL TNVDecodeReply(NSDictionary *event,TNReply *out){return DecodeReply(event,out,NULL);}
static void Clip(char *out,NSUInteger cap,id value){
 if(![value isKindOfClass:NSString.class])return;NSMutableString *s=[NSMutableString new];
 [value enumerateSubstringsInRange:NSMakeRange(0,[value length]) options:NSStringEnumerationByComposedCharacterSequences usingBlock:^(NSString *c,NSRange r,NSRange all,BOOL *stop){
  if([c rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location!=NSNotFound)return;
  if([s lengthOfBytesUsingEncoding:NSUTF8StringEncoding]+[c lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>=cap){*stop=YES;return;}[s appendString:c];}];
 NSData *d=[s dataUsingEncoding:NSUTF8StringEncoding];memcpy(out,d.bytes,d.length);
}
static NSData *PassingBody(NSData *map,id value){
 if(map.length<4||![value isKindOfClass:NSString.class])return nil;
 // Retain whole Unicode words before the bounded wire limit, including Chinese
 // boundaries supplied by Foundation rather than guessed by the firmware.
 if([value length]>4096)value=[value substringToIndex:4096];
 NSMutableString *clean=[NSMutableString new];[value enumerateSubstringsInRange:NSMakeRange(0,[value length]) options:NSStringEnumerationByComposedCharacterSequences usingBlock:^(NSString *c,NSRange r,NSRange all,BOOL *stop){NSData *d=[c dataUsingEncoding:NSUTF8StringEncoding];if(tn_text_width(d.bytes,d.length,14)!=UINT32_MAX)[clean appendString:c];}];
 NSMutableIndexSet *ends=[NSMutableIndexSet new];[clean enumerateSubstringsInRange:NSMakeRange(0,clean.length) options:NSStringEnumerationByWords usingBlock:^(NSString *word,NSRange r,NSRange all,BOOL *stop){[ends addIndex:NSMaxRange(r)];}];
 if([clean lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>191){__block NSUInteger end=0;[ends enumerateIndexesUsingBlock:^(NSUInteger i,BOOL *stop){if([[clean substringToIndex:i] lengthOfBytesUsingEncoding:NSUTF8StringEncoding]<=188)end=i;}];clean=[[clean substringToIndex:end] mutableCopy];[clean appendString:@"…"];}
 NSData *text=[clean dataUsingEncoding:NSUTF8StringEncoding];if(text.length>191)return nil;
 NSMutableData *body=[NSMutableData dataWithLength:224];uint8_t *b=body.mutableBytes;memcpy(b,map.bytes,4);b[4]=(uint8_t)text.length;memcpy(b+8,text.bytes,text.length);
 [clean enumerateSubstringsInRange:NSMakeRange(0,clean.length) options:NSStringEnumerationByWords usingBlock:^(NSString *word,NSRange r,NSRange all,BOOL *stop){NSUInteger offset=[[clean substringToIndex:NSMaxRange(r)] lengthOfBytesUsingEncoding:NSUTF8StringEncoding];if(offset<192)b[200+offset/8]|=1u<<(offset%8);}];
 if(text.length)b[200+text.length/8]|=1u<<(text.length%8);
 return tnr_body_valid(TNR_PASSING,body.bytes,body.length)?body:nil;
}
static BOOL Number(id v,double max){return [v isKindOfClass:NSNumber.class]&&isfinite([v doubleValue])&&[v doubleValue]>=0&&[v doubleValue]<=max;}
NSDictionary *TNVNormalizeCoordinates(NSArray *coords){
 if(![coords isKindOfClass:NSArray.class]||coords.count<2||coords.count>512)return @{};
 double xs[512],ys[512],loX=DBL_MAX,loY=DBL_MAX,hiX=-DBL_MAX,hiY=-DBL_MAX;
 for(NSUInteger i=0;i<coords.count;i++){id p=coords[i];if(![p isKindOfClass:NSArray.class]||[p count]!=2||![p[0] isKindOfClass:NSNumber.class]||![p[1] isKindOfClass:NSNumber.class])return @{};
  double lat=[p[0] doubleValue],lon=[p[1] doubleValue];if(!isfinite(lat)||!isfinite(lon)||fabs(lat)>85||fabs(lon)>180)return @{};
  double ref=[coords[0][0] doubleValue];xs[i]=(lon-[coords[0][1] doubleValue])*cos(ref*M_PI/180);ys[i]=-(lat-ref);loX=MIN(loX,xs[i]);hiX=MAX(hiX,xs[i]);loY=MIN(loY,ys[i]);hiY=MAX(hiY,ys[i]);
 }
 double span=MAX(hiX-loX,hiY-loY);if(span<1e-10)return @{};NSMutableArray *out=[NSMutableArray new];NSUInteger count=MIN(coords.count,32);
 for(NSUInteger i=0;i<count;i++){NSUInteger at=i*(coords.count-1)/(count-1);double x=511.5+(xs[at]-(loX+hiX)*.5)*900/span,y=511.5+(ys[at]-(loY+hiY)*.5)*900/span;[out addObject:@[@((unsigned)lround(x)),@((unsigned)lround(y))]];}
 double h=atan2(xs[1]-xs[0],-(ys[1]-ys[0]))*180/M_PI;if(h<0)h+=360;return @{@"navPoints":out,@"navHeading":@((unsigned)lround(h)%360)};
}
// The glasses' request for the map without a route: a reply that answers no packet, because no packet has session or sequence 0.
BOOL TNVAsksForMap(NSDictionary *event){TNReply q;return TNVDecodeReply(event,&q)&&!q.sid&&!q.sequence;}
// A frame without a route (nav_runtime.h, TNScene.nearby): turn, road, meters, nearbyWays, nearbyLost and nearbyAnswer.
static BOOL NearbyScene(NSDictionary *d,BOOL always,TNScene *s){
 if(!Number(d[@"meters"],1000000)||!Number(d[@"nearbyWays"],65535))return NO;
 memset(s,0,sizeof *s);s->nearby=1;s->mode=always?TN_ALWAYS:TN_SMART;s->distance_m=[d[@"meters"] unsignedIntValue];s->remaining_m=[d[@"nearbyAnswer"] boolValue];
 s->remaining_s=[d[@"nearbyWays"] unsignedIntValue]|([d[@"nearbyLost"] boolValue]?TN_NEARBY_LOST:0);Clip(s->road,sizeof s->road,d[@"road"]);Clip(s->turn,sizeof s->turn,d[@"turn"]);return YES;
}
BOOL TNVScene(NSDictionary *d,BOOL always,TNScene *s){
 if(s&&[d isKindOfClass:NSDictionary.class]&&[d[@"phase"] isEqual:@"nearby"])return NearbyScene(d,always,s);
 if(!s||![d isKindOfClass:NSDictionary.class]||![d[@"phase"] isEqual:@"navigating"]||!Number(d[@"meters"],1000000)||!Number(d[@"remainingMeters"],10000000)||!Number(d[@"remainingSeconds"],604800)||!Number(d[@"icon"],255))return NO;
 memset(s,0,sizeof *s);NSInteger i=[d[@"icon"] integerValue];switch(i){case 2:s->icon=TN_LEFT;break;case 3:s->icon=TN_RIGHT;break;case 4:s->icon=TN_SLIGHT_LEFT;break;case 5:s->icon=TN_SLIGHT_RIGHT;break;case 6:s->icon=TN_SHARP_LEFT;break;case 7:s->icon=TN_SHARP_RIGHT;break;case 8:case 19:s->icon=TN_UTURN;break;case 9:case 20:s->icon=TN_STRAIGHT;break;case 11:case 12:case 17:case 18:s->icon=TN_ROUNDABOUT;break;case 15:s->icon=TN_ARRIVE;break;default:s->icon=TN_UNKNOWN;}
 s->mode=always?TN_ALWAYS:TN_SMART;s->distance_m=[d[@"meters"] unsignedIntValue];s->remaining_m=[d[@"remainingMeters"] unsignedIntValue];s->remaining_s=[d[@"remainingSeconds"] unsignedIntValue];Clip(s->road,sizeof s->road,d[@"road"]);Clip(s->turn,sizeof s->turn,d[@"turn"]);
 NSArray *points=d[@"navPoints"];if(points){if(![points isKindOfClass:NSArray.class]||points.count>32)return NO;for(id pair in points){if(![pair isKindOfClass:NSArray.class]||[pair count]!=2||!Number(pair[0],1023)||!Number(pair[1],1023))return NO;s->points[s->point_count++]=(TNPoint){[pair[0] unsignedIntValue],[pair[1] unsignedIntValue]};}}
 if(s->point_count)s->position=s->points[0];if(Number(d[@"navHeading"],359))s->heading=[d[@"navHeading"] unsignedIntValue];return YES;
}
// kKeepAlive: the glasses end a route 60 s after its last START or UPDATE (TN_IDLE_MS); see -pump.
static const NSTimeInterval kYieldWindow=0.4,kYieldCooldown=1.0,kKeepAlive=11;
// The stuck file after a failure. -fail: keeps _fileBusy, because the phone's file sender may still own the file. Only
// that file's own result clears it: the sender refusing it, or fileShareSuccess/fileShareFailed for its native task
// (-consume:). When the link drops (lock, app switch, glasses gone, -backgroundDrainExpired, -disconnect) that result
// may never come, and the session stayed busy until Turbo restarted, so TNVStart refused every new session.
// The bound: a failed session's unresolved file stops blocking a new session TNVAbandonFileSeconds (90 s) after the
// failure. Why that is safe:
//  - A navigation file is at most 4 KB, one chunk that a working link carries in about a second (fileMs above 1 s
//    already counts as slow). What holds on every path: the file went to the phone's file sender (-send:) before the
//    session failed, so when the bound ends the sender has had it for more than 90 s. Only the 8 s deadline (-pump, or
//    an ACK after it) gave it 8 s before the failure; a disconnect, the background drain or a rejecting reply can fail
//    the session sooner after the file went out. A file still unresolved 90 s after the failure went out on a link that was lost,
//    so no file of the old session is moving when the next session sends its START.
//  - A late copy of the old file could not change what the glasses show anyway: the next START carries a higher session
//    id (TNVStart's persisted counter), and the glasses answer every packet of an older session with STALE or
//    NO_SESSION (firmware nav_runtime.c tn_receive and nav_service.c).
//  - Only starting a new session changes. busy is unchanged, so the OTA gates still wait for the old file while its
//    session is the current one, and once a new session replaces it TNVPauseForOTA stays NO for the rest of the process
//    (TNVPauseForOTARule below); fileInFlight was already NO for a failed session; the farewell STOP still waits for
//    the file's own result; and the file stays on disk until its own result (TNVTransport.h), never deleted on timeout.
const NSTimeInterval TNVAbandonFileSeconds=90;
// The glasses that take a resume START (nav_runtime.h, TN_CAP_RESUME), as they said in the answer to a QUERY since Turbo started. The QUERY goes
// out after the START, so what one session learns is for the next. Others refuse a flagged START: they never get one, and one that does refuse
// is forgotten, so that the next try goes without the flag. Main thread only, as the sessions are.
static NSMutableSet<NSString *> *ResumeDevices;
@implementation TNVSession{
 NSString *_device,*_task,*_nativeTask,*_note;uint32_t _sid,_seq;NSTimeInterval(^_clock)(void);void(^_sender)(NSData *,NSString *,TNVSubmitted);void(^_cleanup)(NSString *);
 NSData *_packet,*_latest,*_committed,*_sending;NSMutableArray *_early;BOOL _active,_fileBusy,_ack,_submitted,_failed,_stopping,_always;
 NSData *_passingLatest,*_passingCommitted;BOOL _passingCap;
 NSData *_mapLatest,*_map2Latest,*_mapCommitted,*_mapSending,*_poseLatest,*_poseCommitted;NSTimeInterval _poseAt,_lastPose;NSUInteger _maps,_poses;BOOL _extended,_probed,_mapV2,_paused,_wantFarewell,_farewell,_background;NSTimeInterval _backoffUntil;NSUInteger _files;
 NSString *_source;double _ackMs,_fileMs,_commitMs,_poseAgeMs;NSUInteger _wireBytes;
 BOOL _pose2;TNRState *_mirror;unsigned _speedLatest,_speedCommitted;NSTimeInterval _lastCorrection;BOOL _sceneSinceCorrection;double _pose2MaxError;
 NSMutableArray *_trace;
 NSTimeInterval _deadline,_lastOffer,_lastCommit,_lastWire,_lastRefresh,_next;NSUInteger _count;unsigned _op;
 BOOL _pageUp;unsigned _refused;   // from the last answer: the page is on the lens; and the answer that ended the session, 0 for none
 NSTimeInterval _yieldSince,_yieldHold;NSUInteger _yields;
 NSTimeInterval _failedAt;BOOL _gone;NSString *_stopped;   // _stopped: why the phone ended the session (NativeNavigation.h, status); nil when the glasses' answer did
 BOOL _asked;   // the QUERY of a session without a map went out
 BOOL _resume;   // the START says that the glasses already had this trip
 BOOL _linkWasDown;NSTimeInterval _quietUntil;   // the link at the last look; no farewell before _quietUntil
}
- (instancetype)initWithDevice:(NSString *)device session:(uint32_t)sid clock:(NSTimeInterval(^)(void))clock sender:(void(^)(NSData *,NSString *,TNVSubmitted))sender cleanup:(void(^)(NSString *))cleanup{if(!device.length||!sid||!clock||!sender)return nil;if((self=[super init])){_device=[device copy];_sid=sid;_clock=[clock copy];_sender=[sender copy];_cleanup=[cleanup copy];_note=TIOText(@"尚未开始");}return self;}
- (void)dealloc{free(_mirror);}
- (BOOL)active{return _active;}- (BOOL)backoff{return _background||_clock()<_backoffUntil;}- (void)setBackground:(BOOL)background{_background=background;}- (BOOL)busy{return _packet||_fileBusy;}
// A failed session keeps an uncertain native file but is no longer sending, so it does not hold the link against music.
- (BOOL)fileInFlight{return _packet||(_fileBusy&&!_failed);}
// A failed session's unresolved file blocks a new session for TNVAbandonFileSeconds after the failure (see above).
- (BOOL)fileAbandoned{return _failed&&_fileBusy&&!_packet&&_clock()-_failedAt>=TNVAbandonFileSeconds;}
- (BOOL)replaceable{return !_active&&(!self.busy||self.fileAbandoned);}
- (BOOL)failed{return _failed;}- (BOOL)sessionGone{return _gone;}
- (BOOL)peerHolds{return self.peerFileInFlight&&self.peerFileInFlight();}
// Called only where a non-urgent packet is about to go out. Yield for at most kYieldWindow, then not again for kYieldCooldown.
- (BOOL)yieldToPeer{
 if(!self.peerWaiting||!self.peerWaiting()){_yieldSince=0;return NO;}
 NSTimeInterval now=_clock();
 if(_yieldSince){if(now-_yieldSince<kYieldWindow)return YES;_yieldSince=0;return NO;}
 if(now<_yieldHold)return NO;
 _yieldSince=now;_yieldHold=now+kYieldWindow+kYieldCooldown;_yields++;return YES;
}
- (void)trace:(NSString *)event{if(!_trace)_trace=[NSMutableArray new];[_trace addObject:@{@"event":event,@"at":@(_clock()),@"seq":@(_seq),@"op":@(_op),@"ack":@(_ack),@"fileBusy":@(_fileBusy),@"submitted":@(_submitted),@"paused":@(_paused),@"pose2":@(_pose2)}];if(_trace.count>48)[_trace removeObjectAtIndex:0];}
- (NSDictionary *)status{return @{@"active":@(_active),@"busy":@(self.busy),@"note":_note?:@"",@"snapshots":@(_count),@"session":@(_sid),@"sequence":@(_seq),@"always":@(_always),@"failed":@(_failed),@"maps":@(_maps),@"poses":@(_poses),@"mapBytes":@(_mapV2?_map2Latest.length:_mapLatest.length),@"mapPaths":@(_mapLatest.length>=16?U16((const uint8_t *)_mapLatest.bytes+6):0),@"mapLabels":@(_map2Latest.length>=16?U16((const uint8_t *)_map2Latest.bytes+10):0),@"mapMode":@(_extended),@"roadLabels":@(_mapV2),@"replayPaused":@(_paused),@"source":_source?:@"unknown",@"ackMs":@(_ackMs),@"fileMs":@(_fileMs),@"commitMs":@(_commitMs),@"poseAgeMs":@(_poseAgeMs),@"wireBytes":@(_wireBytes),@"files":@(_files),@"backoff":@(self.backoff),@"pose2":@(_pose2),@"pose2MaxErrorQm":@(_pose2MaxError),@"yields":@(_yields),@"inFlightOp":@(_packet?_op:0),@"inFlightAck":@(_ack),@"nativeFilePending":@(_fileBusy),@"fileAbandoned":@(self.fileAbandoned),@"sessionGone":@(_gone),@"pageUp":@(_pageUp),@"refused":@(_refused),@"resume":@(_resume),@"stopped":_stopped?:@"",@"trace":[_trace copy]?:@[]};}
// Said just before -fail:. The first failure says why: -disconnect may come again at every pump, and the farewell STOP can fail too.
- (void)stopped:(NSString *)why{if(!_failed&&!_stopped)_stopped=why;}
- (void)fail:(NSString *)note{[self trace:@"failed"];if(!_failed)_failedAt=_clock();_active=NO;_failed=YES;_packet=nil;_note=note;/* preserve uncertain native file ownership */}
- (void)finish{if(!_packet||!_ack||_fileBusy||!_submitted)return;unsigned op=_op;_commitMs=(_clock()-_lastWire)*1000;_packet=nil;_nativeTask=nil;_early=nil;if(_cleanup)_cleanup(_task);_task=nil;if(op!=TN_QUERY||_extended)_next=_clock()+(_extended?0:1);
 if(_pose2&&_mirror&&op>=TNR_SCENE&&op<=TNR_POSE2){
  (void)tnr_receive(_mirror,op,_sending.bytes,_sending.length,MirrorMilliseconds(_lastWire+_ackMs/1000.0));
  if(op==TNR_SCENE||op==TNR_SCENE2)_sceneSinceCorrection=YES;
 }
 if(op==TN_START||op==TN_UPDATE){_committed=_sending;_lastCommit=_clock();_count++;}
 if(op==TNR_SCENE){_mapCommitted=_sending;_poseCommitted=nil;_maps++;}
 if(op==TNR_SCENE2){_mapCommitted=_mapSending;_mapSending=nil;_poseCommitted=[_sending subdataWithRange:NSMakeRange(_sending.length-12,12)];_lastPose=_clock();_maps++;_poses++;}
 if(op==TN_QUERY)_probed=YES;
 if(op==TNR_PASSING)_passingCommitted=_sending;
 if(op==TNR_POSE2){_lastCorrection=_clock();_speedCommitted=U16((const uint8_t *)_sending.bytes+12);_poseCommitted=_sending;_lastPose=_clock();_poses++;_sceneSinceCorrection=NO;}
 if(op==TNR_CLEAR){_passingCommitted=nil;_mapCommitted=nil;_poseCommitted=nil;_sceneSinceCorrection=NO;}
 _sending=nil;[self trace:@"committed"];
 if(op==TN_STOP){_active=NO;_stopping=NO;_note=TIOText(@"眼镜已确认退出导航");}else _note=TIOText(@"原生导航已提交 · 镜片效果待确认");
}
- (BOOL)send:(enum TNOp)op scene:(NSData *)scene{
 if(self.busy||_failed||_seq==UINT32_MAX||[self peerHolds])return NO;uint8_t b[TNR_MAX_BYTES];size_t n=op>=TNR_SCENE?tnr_wrap(b,sizeof b,op,_sid,++_seq,scene.bytes,scene.length):op==TN_START?tn_encode_start(b,sizeof b,_sid,++_seq,scene.bytes,_resume):tn_encode(b,sizeof b,op,_sid,++_seq,scene?(const TNScene *)scene.bytes:NULL);if(!n)return NO;
 _packet=[NSData dataWithBytes:b length:n];_wireBytes+=n;_files++;_task=NSUUID.UUID.UUIDString;_nativeTask=nil;_early=[NSMutableArray new];_ack=_submitted=NO;_fileBusy=YES;_op=op;_sending=op>=TNR_SCENE?[_packet subdataWithRange:NSMakeRange(32,_packet.length-32)]:[scene copy];_lastWire=_clock();if(op==TN_START||op==TN_UPDATE)_lastRefresh=_lastWire;_deadline=_lastWire+8;/* poses too: a slow background transfer is late, and failing loses STOP */NSString *task=_task;
 [self trace:@"send"];__weak typeof(self) weak=self;_sender(_packet,task,^(BOOL ok,NSString *native){TNVSession *s=weak;if(!s||![task isEqual:s->_task])return;
  if(!ok||![native isKindOfClass:NSString.class]||!native.length||native.length>256){s->_fileBusy=NO;[s stopped:@"file-failed"];[s fail:TIOText(@"文件提交失败；停止导航发送")];return;}
  s->_submitted=YES;s->_nativeTask=[native copy];NSArray *early=[s->_early copy];s->_early=nil;for(NSDictionary *e in early)[s consume:e];[s finish];});return YES;
}
- (void)mapOffer:(NSDictionary *)frame{
 if([frame[@"tnrHold"] isEqual:@YES])return; // words only, the position is lost: keep the map the glasses have (they dim it by themselves) instead of clearing it
 NSData *map=frame[@"tnrScene"],*pose=frame[@"tnrPose"];id at=frame[@"tnrPoseAt"];
 BOOL valid=[map isKindOfClass:NSData.class]&&[pose isKindOfClass:NSData.class]&&[at isKindOfClass:NSNumber.class]&&isfinite([at doubleValue])&&[at doubleValue]<=_clock()&&_clock()-[at doubleValue]<=4&&tnr_body_valid(TNR_SCENE,map.bytes,map.length)&&tnr_body_valid(TNR_POSE,pose.bytes,pose.length)&&U32(map.bytes)==U32(pose.bytes);
 if(!valid){_passingLatest=nil;_mapLatest=nil;_map2Latest=nil;_poseLatest=nil;return;}
 NSData *v2=frame[@"tnrScene2"];_map2Latest=[v2 isKindOfClass:NSData.class]&&tnr_body_valid(TNR_SCENE2,v2.bytes,v2.length)&&U32(v2.bytes)==U32(map.bytes)?[v2 copy]:nil;
 _passingLatest=PassingBody(map,frame[@"tnrPassing"]?:@"");
 _extended=YES;_mapLatest=[map copy];_poseLatest=[pose copy];_poseAt=[at doubleValue];
 _speedLatest=Number(frame[@"tnrSpeed"],TNR_MAX_SPEED)?[frame[@"tnrSpeed"] unsignedIntValue]:0;
}
- (BOOL)start:(NSDictionary *)frame always:(BOOL)always{if(_seq||_active||self.busy||_failed)return NO;TNScene s;if(!TNVScene(frame,always,&s))return NO;[self mapOffer:frame];_source=[@[@"offline-replay",@"amap-simulation",@"amap-realtime",@"mapkit-simulation",@"mapkit-realtime"] containsObject:frame[@"tnrSource"]]?frame[@"tnrSource"]:@"unknown";_always=always;_latest=[NSData dataWithBytes:&s length:sizeof s];_lastOffer=_clock();_active=YES;_resume=[frame[@"resume"] isEqual:@YES]&&[ResumeDevices containsObject:_device];_linkWasDown=self.linkDown&&self.linkDown();_note=TIOText(@"正在请求自动打开原生导航");if(![self send:TN_START scene:_latest]){_active=NO;return NO;}return YES;}
- (void)offer:(NSDictionary *)frame{if(!_active||_stopping)return;[self mapOffer:frame];TNScene s;if(!TNVScene(frame,_always,&s)){[self stop];return;}_latest=[NSData dataWithBytes:&s length:sizeof s];_lastOffer=_clock();}
- (void)setAlways:(BOOL)always{_always=always;if(_latest){NSMutableData *d=[_latest mutableCopy];((TNScene *)d.mutableBytes)->mode=always?TN_ALWAYS:TN_SMART;_latest=d;}}
// After a failure the glasses still show the last frame; send one STOP once no native file is uncertain.
- (void)farewell{
 if(!_wantFarewell||_farewell||!_failed||_fileBusy||_packet||_seq==UINT32_MAX||_clock()<_quietUntil||[self peerHolds])return;_farewell=YES;_failed=NO;_active=YES;_stopping=YES;
 if(![self send:TN_STOP scene:nil]){_failed=YES;_active=NO;_stopping=NO;}
}
- (void)stop{if(_failed){_wantFarewell=YES;[self farewell];return;}if(!_active)return;_stopping=YES;_note=TIOText(@"等待在途包结束后退出导航");[self pump];}
- (void)setReplayPaused:(BOOL)paused{if(_paused==paused)return;_paused=paused;[self trace:paused?@"pause":@"resume"];if(paused&&!_failed)_note=self.busy?TIOText(@"回放暂停中，正在收尾最后一笔文件"):TIOText(@"回放已暂停；不主动退出眼镜，旧地图按超时策略变暗息屏");}
- (void)backgroundDrainExpired{if(_packet||_fileBusy)[self fail:TIOText(@"锁屏在途文件未确认完成；结果未知，未重试。请回前台检查并退出旧会话。")];}
- (void)disconnect{[self stopped:@"link-lost"];[self fail:TIOText(@"连接中断；已停止。眼镜按60秒策略退出常亮，请查看手机。")];}
- (void)pump{
 // The link went down since the last look. Whatever goes out now is lost, and a lost file keeps the next START waiting for its result or
 // TNVAbandonFileSeconds (above). So the session ends here: with nothing under way a new one may start as soon as the link is back; a file that
 // was under way is waited for as before. Only the change counts: a START the user asked for while the link reads as down goes on.
 BOOL down=self.linkDown&&self.linkDown(),dropped=down&&!_linkWasDown;_linkWasDown=down;if(down)_quietUntil=_clock()+2;
 if(dropped&&_active){[self disconnect];return;}
 if(_packet&&_clock()>=_deadline){[self stopped:_fileBusy?@"file-stuck":@"no-answer"];[self fail:TIOText(@"导航协议超时；停止发送，请确认已刷TNV1固件并用实体键退出旧画面。")];return;}
 if(_wantFarewell&&_failed){[self farewell];return;}
 // Without a map nothing needs the capabilities, but the next START of this trip does (_resume). So ask once, after the START was taken, in the
 // second in which such a session sends nothing anyway, or while nothing has changed: the trip's own words don't wait for it.
 if(_active&&!_extended&&!_asked&&_committed&&!_stopping&&!_paused&&!self.busy&&(_clock()<_next||([_latest isEqual:_committed]&&_clock()-_lastRefresh<kKeepAlive))&&![self peerHolds]&&![self yieldToPeer]){
  _asked=[self send:TN_QUERY scene:nil];return;}
 if(!_active||self.busy||_clock()<_next||[self peerHolds])return;
 if(_stopping){[self send:TN_STOP scene:nil];return;}
 if(_paused)return;
 if(_extended&&!_probed){[self send:TN_QUERY scene:nil];return;}
 if(_extended&&!_pose2){[self fail:TIOText(@"tmg4.nav.requiresPose2")];return;}   // asked before the map came
 // One in-flight file, one latest geometry and one latest pose. Never replay old locations.
 NSTimeInterval now=_clock();
 if(_extended&&_mapCommitted&&!_mapLatest){[self send:(enum TNOp)TNR_CLEAR scene:nil];return;}
 // Keep-alive. Only START and UPDATE refresh the glasses' 60 s route timer; heartbeats, poses and maps do not. A phone standing still or in the
 // background has no fresh offer, and a steady pose stream can take every slot, so the latest text and numbers go again 11 s after the last
 // ones, ahead of poses, maps and a waiting peer. With one file in flight (8 s deadline) the next leaves within 20 s. Not a location: no pose
 // or map is sent for it.
 if(now-_lastRefresh>=kKeepAlive){[self send:TN_UPDATE scene:_latest?:_committed];return;}
 BOOL fresh=now-_lastOffer<=15;
 BOOL changed=![_latest isEqual:_committed],urgent=NO;
 if(_latest&&_committed){const TNScene *a=_latest.bytes,*b=_committed.bytes;urgent=a->icon!=b->icon||a->mode!=b->mode||strcmp(a->road,b->road)||strcmp(a->turn,b->turn);
  /* The vector map already moves the car and the route; resend only text and numbers. */
  if(_extended&&_mapCommitted)changed=urgent||a->distance_m!=b->distance_m||a->remaining_m!=b->remaining_m||a->remaining_s!=b->remaining_s;}
 // A routine number change waits up to 0.1 s for the pose forced at 1 s, so slow links keep poses steady; turns never wait.
 BOOL correctionDue=NO;
 if(_pose2&&_mapCommitted&&_poseLatest){
  TNRPose predicted;BOOL known=_mirror&&tnr_position(_mirror,MirrorMilliseconds(now),&predicted);
  BOOL same=known&&predicted.generation==U32(_poseLatest.bytes);
  unsigned difference=_speedLatest>_speedCommitted?_speedLatest-_speedCommitted:_speedCommitted-_speedLatest;
  correctionDue=!same||_sceneSinceCorrection||now-_lastCorrection>=(_speedCommitted?4:2.5)||(difference>=4&&difference*4>_speedCommitted);
  if(same){const uint8_t *p=_poseLatest.bytes;int error=abs(predicted.p.x-(int16_t)U16(p+4))+abs(predicted.p.y-(int16_t)U16(p+6));
   int heading=abs(((int)predicted.heading-(int)U16(p+8)+540)%360-180);_pose2MaxError=MAX(_pose2MaxError,error);if(error>12||heading>10)correctionDue=YES;}
  correctionDue=correctionDue&&now-_lastPose>=(self.backoff?1:0.2);
 }
 BOOL poseDue=_extended&&_mapCommitted&&_poseLatest&&(_pose2?correctionDue:now-_lastPose>=0.9);
 if((_mapCommitted||!_extended||!_mapLatest)&&fresh&&(urgent||(!poseDue&&(now-_lastCommit>=10||(changed&&now-_lastCommit>=1))))){if(!urgent&&[self yieldToPeer])return;[self send:TN_UPDATE scene:_latest];return;}
 if(_extended&&fresh&&_poseLatest&&now-_poseAt<=4&&now>=_poseAt){
  NSData *map=_mapV2&&_map2Latest?_map2Latest:_mapLatest;
  if(map&&![map isEqual:_mapCommitted]){
   if(_mapV2&&_map2Latest){NSMutableData *combined=[map mutableCopy];uint8_t *p=(uint8_t *)combined.mutableBytes+combined.length-12;memcpy(p,_poseLatest.bytes,12);unsigned age=(unsigned)((now-_poseAt)*1000);p[10]=age;p[11]=age>>8;_mapSending=map;_poseAgeMs=age;[self send:(enum TNOp)TNR_SCENE2 scene:combined];}
   else [self send:(enum TNOp)TNR_SCENE scene:map];return;
  }
  // Slow links and the background get one pose a second; otherwise 2 Hz, and only for >=1 m or >=3 degrees.
  if(_mapCommitted&&(_pose2?correctionDue:now-_lastPose>=(self.backoff?1:0.5))){
   if([self yieldToPeer])return;
   NSMutableData *pose=[_poseLatest mutableCopy];uint8_t *p=pose.mutableBytes;unsigned age=(unsigned)((now-_poseAt)*1000);p[10]=age;p[11]=age>>8;
   if(_pose2){[pose setLength:14];p=pose.mutableBytes;p[12]=(uint8_t)_speedLatest;p[13]=(uint8_t)(_speedLatest>>8);_poseAgeMs=age;[self send:(enum TNOp)TNR_POSE2 scene:pose];return;}
  }
  // Due position corrections must make progress even when label names churn.
  if(_passingCap&&_mapCommitted&&_passingLatest&&![_passingLatest isEqual:_passingCommitted]&&U32(_passingLatest.bytes)==U32(_mapCommitted.bytes)){if([self yieldToPeer])return;[self send:(enum TNOp)TNR_PASSING scene:_passingLatest];return;}
 }
 if(!_extended&&fresh&&changed){if(!urgent&&[self yieldToPeer])return;[self send:TN_UPDATE scene:_latest];return;}
 // Liveness after 10 quiet seconds is the latest scene, not a heartbeat: a heartbeat would not keep the route.
 if(_clock()-_lastWire>=10)[self send:TN_UPDATE scene:_latest?:_committed];
}
- (BOOL)consume:(NSDictionary *)e{
 if(![e isKindOfClass:NSDictionary.class])return NO;NSString *type=e[@"eventType"];
 if([@[@"fileShareSuccess",@"fileShareFailed"] containsObject:type]){
  NSDictionary *dev=e[@"device"];if(![dev isKindOfClass:NSDictionary.class]||![dev[@"id"] isEqual:_device]||![e[@"role"] isEqual:@"sender"])return NO;
  NSString *tid=e[@"taskId"];if(![tid isKindOfClass:NSString.class]||!tid.length||tid.length>256)return NO;
  if([type isEqual:@"fileShareSuccess"]&&![e[@"fileName"] isEqual:@"turbo-navigation.tnv"])return NO;
  if(!_nativeTask&&_fileBusy){if(_early.count<8)[_early addObject:[e copy]];return NO;}
  if(![tid isEqual:_nativeTask])return NO;_fileBusy=NO;_fileMs=(_clock()-_lastWire)*1000;if(_fileMs>1000)_backoffUntil=_clock()+30;
  [self trace:[type isEqual:@"fileShareFailed"]?@"file-failed":@"file-success"];
  if([type isEqual:@"fileShareFailed"]){[self stopped:@"file-failed"];[self fail:TIOText(@"导航文件传输失败，未继续发送")];}else [self finish];return YES;
 }
 TNReply q;uint32_t caps=0;if(!DecodeReply(e,&q,&caps))return NO;if(![e[@"message"][@"deviceId"] isEqual:_device])return NO;
 if(!_packet||q.sid!=_sid||q.sequence!=_seq)return YES;
 if(_clock()>=_deadline){[self stopped:@"no-answer"];[self fail:TIOText(@"收到迟到回执，未恢复发送")];return YES;}
 // NO_SESSION, STALE, or OK with the session not active: the glasses no longer hold this session (their page closed with no route kept, the route expired,
 // stock Navigation took over, they restarted). The phone cannot tell which, so it does not reconnect by itself after it.
 _pageUp=q.active&&q.awake;if(q.result==TN_BAD_PACKET)[ResumeDevices removeObject:_device];
 if(q.result!=TN_OK||(_op!=TN_STOP&&!q.active)){_refused=q.result;_gone=q.result==TN_NO_SESSION||q.result==TN_STALE||q.result==TN_OK;[self fail:[NSString stringWithFormat:TIOText(@"眼镜拒绝导航（%u）；先退出其他任务后重新开启"),q.result]];return YES;}
 if(_op==TN_QUERY){
  if(!ResumeDevices)ResumeDevices=[NSMutableSet new];if(caps&TN_CAP_RESUME)[ResumeDevices addObject:_device];else [ResumeDevices removeObject:_device];
  if(caps&2){_mapV2=!!(caps&1);_passingCap=!!(caps&8);if(!_mirror)_mirror=calloc(1,sizeof *_mirror);if(!_mirror){[self fail:TIOText(@"tmg4.nav.noMirror")];return YES;}_mirror->smooth=!!(caps&4);_pose2=YES;}
  else if(_extended){[self fail:TIOText(@"tmg4.nav.requiresPose2")];return YES;}   // only a map needs it
 }
 if(!_ack)_ackMs=(_clock()-_lastWire)*1000;_ack=YES;[self trace:@"ack"];[self finish];return YES;
}
@end

// A session is replaced only when it is replaceable: a busy one then holds an abandoned file (TNVAbandonFileSeconds).
BOOL TNVReplacingLeavesFile(TNVSession *old){return old.busy;}
BOOL TNVPauseForOTARule(TNVSession *current,BOOL fileLeftBehind){return !fileLeftBehind&&!current.active&&!current.busy;}

const NSTimeInterval TNVStatusFileSeconds=10;
@implementation TNVStatusFile{
 NSTimeInterval(^_clock)(void);void(^_write)(NSData *);NSData *_written;NSString *_phase;NSTimeInterval _lastLook,_lastWrite;BOOL _marked,_looked,_invalid;
}
- (instancetype)initWithClock:(NSTimeInterval(^)(void))clock write:(void(^)(NSData *))write{if((self=[super init])){_clock=[clock copy];_write=[write copy];}return self;}
- (void)mark{_marked=YES;}
- (void)update:(NSDictionary *(^)(void))build phase:(NSString *)phase{
 NSTimeInterval now=_clock();BOOL urgent=_marked||!(_phase==phase||[_phase isEqual:phase]);
 // 1 ms: the pump's clock steps are not exact. A due write whose content did not serialise is retried once a second.
 if((!urgent||_invalid)&&_looked&&now+0.001<_lastLook+1)return;_looked=YES;_lastLook=now;
 NSDictionary *status=build();_invalid=![NSJSONSerialization isValidJSONObject:status];if(_invalid)return;   // a NaN would raise
 NSData *body=[NSJSONSerialization dataWithJSONObject:status options:NSJSONWritingSortedKeys error:nil];
 _marked=NO;_phase=[phase copy];
 if([body isEqual:_written]||(!urgent&&_written&&now+0.001<_lastWrite+TNVStatusFileSeconds))return;
 NSMutableDictionary *d=[status mutableCopy];d[@"timestamp"]=@(NSDate.date.timeIntervalSince1970);
 NSData *json=[NSJSONSerialization dataWithJSONObject:d options:NSJSONWritingSortedKeys error:nil];if(!json)return;
 _written=body;_lastWrite=now;_writes++;_write(json);
}
@end
