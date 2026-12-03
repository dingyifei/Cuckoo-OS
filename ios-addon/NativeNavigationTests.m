#import "NativeNavigation.h"
#import "TNVTransport.h"
#include "nav_map.h"
#include <assert.h>
static uint32_t U32(const uint8_t *p){uint32_t v;memcpy(&v,p,4);return v;}
static NSDictionary *Frame(unsigned n){return @{@"phase":@"navigating",@"icon":@3,@"meters":@(n),@"remainingMeters":@1200,@"remainingSeconds":@600,@"road":@"测试路",@"turn":@"前方右转",@"navPoints":@[@[@100,@900],@[@100,@500],@[@900,@500]],@"navHeading":@90};}
static NSDictionary *AckAwake(NSData *packet,unsigned result,BOOL awake){const uint8_t *p=packet.bytes;uint8_t raw[32];tn_reply_encode(raw,32,(TNReply){.result=result,.sid=U32(p+8),.sequence=U32(p+12),.active=p[5]!=TN_STOP,.awake=awake});if(p[5]==TN_QUERY){raw[24]=3;uint32_t crc=tn_crc(raw,28);memcpy(raw+28,&crc,4);}NSMutableString *hex=[NSMutableString new];for(int i=0;i<32;i++)[hex appendFormat:@"%02x",raw[i]];NSData *json=[NSJSONSerialization dataWithJSONObject:@{@"cmd":@"turbo_nav_v1",@"payload":@{@"value":@0,@"mode":@0,@"data":hex}} options:0 error:nil];assert(json.length<128);uint8_t header[]={8,1,16,6,26,(uint8_t)json.length};NSMutableData *pb=[NSMutableData dataWithBytes:header length:6];[pb appendData:json];return @{@"eventType":@"messageReceived",@"message":@{@"deviceId":@"test-peer",@"businessId":@15,@"payload":pb}};}
static NSDictionary *Ack(NSData *packet,unsigned result){return AckAwake(packet,result,YES);}
static NSDictionary *File(NSString *task){return @{@"eventType":@"fileShareSuccess",@"device":@{@"id":@"test-peer"},@"taskId":task,@"fileName":@"turbo-navigation.tnv",@"role":@"sender"};}
int main(int argc,char **argv){@autoreleasepool{
 TNScene scene;assert(TNVScene(Frame(80),NO,&scene));assert(scene.icon==TN_RIGHT&&scene.point_count==3);uint8_t bytes[512];size_t n=tn_encode(bytes,512,TN_START,10,1,&scene);assert(n&&n<=328&&tn_packet_valid(bytes,n));bytes[n-1]^=1;assert(!tn_packet_valid(bytes,n));
 NSMutableDictionary *bad=[Frame(80) mutableCopy];bad[@"navPoints"]=@[@[@1024,@0]];assert(!TNVScene(bad,NO,&scene));bad[@"navPoints"]=@[];bad[@"meters"]=@(-1);assert(!TNVScene(bad,NO,&scene));
 NSDictionary *geo=TNVNormalizeCoordinates(@[@[@39.9,@116.4],@[@39.901,@116.4],@[@39.901,@116.401]]);assert([geo[@"navPoints"] count]==3&&[geo[@"navHeading"] intValue]==0);assert(!TNVNormalizeCoordinates(@[@[@0,@0],@[@0,@0]]).count);
 NSMutableArray *longgeo=[NSMutableArray new];for(int i=0;i<512;i++)[longgeo addObject:@[@(40+i*.00001),@(116+i*.00001)]];assert([TNVNormalizeCoordinates(longgeo)[@"navPoints"] count]==32);
 __block NSTimeInterval now=1;__block NSData *wire;__block NSString *task;__block TNVSubmitted submit;__block unsigned sends=0,cleanups=0;
 TNVSession *s=[[TNVSession alloc]initWithDevice:@"test-peer" session:10 clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){assert(tn_packet_valid(b.bytes,b.length));wire=b;task=t;submit=done;sends++;} cleanup:^(NSString *t){assert([t isEqual:task]);cleanups++;}];
 NSMutableArray *trace=[NSMutableArray new];
 assert([s start:Frame(80) always:NO]);[trace addObject:[wire base64EncodedStringWithOptions:0]];assert(s.busy&&s.active&&sends==1);for(int i=0;i<100;i++)[s offer:Frame(i)];[s pump];assert(sends==1);
 assert(![s consume:File(@"sdk-native-1")]);assert([s consume:Ack(wire,0)]);assert(s.busy);submit(YES,@"sdk-native-1");assert(!s.busy&&cleanups==1);
 now+=1.1;[s pump];assert(sends==2);[trace addObject:[wire base64EncodedStringWithOptions:0]];submit(YES,@"sdk-native-2");assert([s consume:File(@"sdk-native-2")]);assert(s.busy);assert([s consume:Ack(wire,0)]);assert(!s.busy);
 now+=1.1;[s pump];assert(sends==2); // identical scene does not flood
 [s setAlways:YES];now+=1;[s pump];assert(sends==3);[trace addObject:[wire base64EncodedStringWithOptions:0]];submit(YES,@"sdk-native-3");[s consume:Ack(wire,0)];[s consume:File(@"sdk-native-3")];
 now+=20;[s pump];assert(sends==4&&((const uint8_t *)wire.bytes)[5]==TN_UPDATE);/* no offer for 20 s: the latest scene again (keep-alive), not a heartbeat */[trace addObject:[wire base64EncodedStringWithOptions:0]];submit(YES,@"sdk-native-4");[s consume:Ack(wire,0)];[s consume:File(@"sdk-native-4")];now+=1.1;[s pump];assert(sends==4);
 [s stop];assert(sends==5&&((const uint8_t *)wire.bytes)[5]==TN_STOP);[trace addObject:[wire base64EncodedStringWithOptions:0]];submit(YES,@"sdk-native-5");[s consume:Ack(wire,0)];[s consume:File(@"sdk-native-5")];assert(!s.active&&!s.busy&&cleanups==5);
 assert(![s start:Frame(40) always:NO]); // Each START requires a new persisted monotonic SID.
 s=[[TNVSession alloc]initWithDevice:@"test-peer" session:11 clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){wire=b;task=t;submit=done;} cleanup:nil];
 assert([s start:Frame(40) always:NO]);now+=9;[s pump];assert(!s.active&&s.busy);submit(YES,@"late-task");[s consume:File(@"late-task")];[s consume:Ack(wire,0)];assert(!s.active&&!s.busy);assert(![s start:Frame(40) always:NO]);
 // A failed session still owes the glasses a STOP once its uncertain file settles.
 [s stop];assert(s.busy&&((const uint8_t *)wire.bytes)[5]==TN_STOP);submit(YES,@"farewell");[s consume:Ack(wire,0)];[s consume:File(@"farewell")];assert(!s.active&&!s.busy);
 [s stop];assert(!s.busy); // only one farewell
 // A slow position file (background BLE) is late, not lost: the session must survive it.
 {uint8_t map[16+8+8]={0};map[0]=1;map[4]=320&255;map[5]=320>>8;map[6]=1;map[8]=2;map[16]=2;map[18]=6;int16_t pts[4]={0,0,40,40};memcpy(map+24,pts,8);
  uint8_t pose[12]={0};pose[0]=1;assert(tnr_body_valid(TNR_SCENE,map,sizeof map)&&tnr_body_valid(TNR_POSE,pose,12));
  uint8_t *mp=map,*pp=pose;NSMutableDictionary *(^MapFrame)(void)=^{NSMutableDictionary *f=[Frame(80) mutableCopy];f[@"tnrScene"]=[NSData dataWithBytes:mp length:32];f[@"tnrPose"]=[NSData dataWithBytes:pp length:12];f[@"tnrPoseAt"]=@(now);return f;};
  __block unsigned n=0;s=[[TNVSession alloc]initWithDevice:@"test-peer" session:12 clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){wire=b;task=t;submit=done;n++;} cleanup:nil];
  void(^Settle)(void)=^{NSString *native=[NSString stringWithFormat:@"pose-%u",n];submit(YES,native);[s consume:Ack(wire,0)];[s consume:File(native)];assert(!s.busy);};
  assert([s start:MapFrame() always:NO]);Settle();
  for(int i=0;i<6&&((const uint8_t *)wire.bytes)[5]!=TNR_POSE2;i++){now+=0.3;[s offer:MapFrame()];pose[4]++;[s pump];if(s.busy&&((const uint8_t *)wire.bytes)[5]!=TNR_POSE2)Settle();}
  assert(s.busy&&((const uint8_t *)wire.bytes)[5]==TNR_POSE2);
  now+=4;[s pump];assert(s.active&&![s.status[@"failed"] boolValue]);Settle();assert(s.active&&[s.status[@"poses"] unsignedIntValue]==1);}

 // TMG8 background route state. The glasses close their page (long press, launcher hidden) but keep the route: every reply stays OK and active, only
 // awake is clear (the panel is not held). The phone has no page-closed signal, so its normal UPDATE and keep-alive cadence goes on unchanged.
 {__block unsigned n=0;
  s=[[TNVSession alloc]initWithDevice:@"test-peer" session:13 clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){wire=b;task=t;submit=done;n++;} cleanup:nil];
  void(^Settle)(BOOL)=^(BOOL awake){NSString *native=[NSString stringWithFormat:@"bg-%u",n];submit(YES,native);[s consume:AckAwake(wire,0,awake)];[s consume:File(native)];assert(!s.busy);};
  assert([s start:Frame(90) always:NO]);Settle(YES);   // the page is open
  unsigned base=n;
  for(int i=0;i<40;i++){   // the page is closed: one UPDATE per changed scene, at most one a second, for 40 s of route
   now+=1.1;[s offer:Frame(89-i)];[s pump];
   assert(s.busy&&((const uint8_t *)wire.bytes)[5]==TN_UPDATE&&n==base+1+(unsigned)i);
   Settle(NO);assert(s.active&&![s.status[@"failed"] boolValue]);
   now+=0.05;[s pump];assert(n==base+1+(unsigned)i);   // nothing more inside the same second
  }
  now+=10.5;[s pump];assert(s.busy&&((const uint8_t *)wire.bytes)[5]==TN_UPDATE);Settle(NO);   // an unchanged route is refreshed every 10 s: the glasses' 60 s limit never nears
  now+=16;[s pump];assert(s.busy&&((const uint8_t *)wire.bytes)[5]==TN_UPDATE);Settle(NO);assert(s.active);   // no fresh offer: the latest scene again, so the glasses keep the route
  now+=1.1;[s stop];assert(s.busy&&((const uint8_t *)wire.bytes)[5]==TN_STOP);Settle(NO);assert(!s.active);   // route end from the phone
  // Glasses without the background state (TMG7) answer the first UPDATE after a page close with NO_SESSION: the phone's session ends there.
  s=[[TNVSession alloc]initWithDevice:@"test-peer" session:14 clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){wire=b;task=t;submit=done;n++;} cleanup:nil];
  assert([s start:Frame(90) always:NO]);Settle(YES);now+=1.1;[s offer:Frame(80)];[s pump];assert(s.busy);
  submit(YES,@"closed");[s consume:Ack(wire,TN_NO_SESSION)];[s consume:File(@"closed")];assert(!s.active&&[s.status[@"failed"] boolValue]);}
 // Keep-alive. The glasses end a route 60 s after its last START or UPDATE (TN_IDLE_MS); heartbeats, poses and maps do not refresh it. A running
 // trip sends one at least every 15 s (commits at most 20 s apart) for 3 minutes: with no new offer, with poses flowing (also when the pump runs
 // only as often as a pose falls due, and in the background), and with music waiting for the link. No pose or map older than 4 s goes out.
 {__block NSData *kw=nil;__block TNVSubmitted ks=nil;__block BOOL out=NO,peer=NO;__block NSTimeInterval sentAt=0,lastSend=0,lastCommit=0,maxSend=0,maxCommit=0,poseAt=-100;
  __block unsigned refreshes=0,locations=0,stale=0,total=0,settled=0,turn=0;
  uint8_t kmap[32]={0};kmap[0]=1;kmap[4]=320&255;kmap[5]=320>>8;kmap[6]=1;kmap[8]=2;kmap[16]=2;kmap[18]=6;int16_t kpts[4]={0,0,40,40};memcpy(kmap+24,kpts,8);NSData *mapData=[NSData dataWithBytes:kmap length:32];
  NSDictionary *(^MapFrame)(void)=^{uint8_t pose[12]={0};pose[0]=1;pose[4]=turn&1?40:0;pose[8]=turn&1?90:0;turn++;   // each offer moves and turns the car: a correction is always due
   NSMutableDictionary *f=[Frame(80) mutableCopy];f[@"tnrScene"]=mapData;f[@"tnrPose"]=[NSData dataWithBytes:pose length:12];f[@"tnrPoseAt"]=@(now);poseAt=now;return f;};
  TNVSession *(^Make)(uint32_t)=^(uint32_t sid){TNVSession *k=[[TNVSession alloc]initWithDevice:@"test-peer" session:sid clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){
    assert(!out);out=YES;kw=b;ks=done;sentAt=now;total++;unsigned op=((const uint8_t *)b.bytes)[5];   // one file in flight at a time
    if(op==TN_START||op==TN_UPDATE){maxSend=MAX(maxSend,now-lastSend);lastSend=now;refreshes++;}
    if(op==TNR_SCENE||op==TNR_SCENE2||op==TNR_POSE||op==TNR_POSE2){locations++;if(now-poseAt>4)stale++;}} cleanup:nil];
   k.peerWaiting=^{return peer;};return k;};
  void(^Reset)(void)=^{kw=nil;ks=nil;out=peer=NO;lastSend=lastCommit=now;maxSend=maxCommit=0;refreshes=locations=stale=total=0;poseAt=-100;};
  void(^Settle)(TNVSession *,unsigned)=^(TNVSession *k,unsigned result){unsigned op=((const uint8_t *)kw.bytes)[5];NSString *native=[NSString stringWithFormat:@"keep-%u",++settled];
   ks(YES,native);[k consume:Ack(kw,result)];[k consume:File(native)];out=NO;if(!result){assert(!k.busy);if(op==TN_START||op==TN_UPDATE){maxCommit=MAX(maxCommit,now-lastCommit);lastCommit=now;}}};
  // A file settles 0.25 s after it went out, between pumps; every step ends with an offer (when on) and a pump. The UI pumps every 50 ms; a
  // slower pump lands every time after the 0.2 s (1 s in the background) a pose waits, which is what used to crowd out the periodic UPDATE.
  void(^Drive)(TNVSession *,NSTimeInterval,NSTimeInterval,BOOL)=^(TNVSession *k,NSTimeInterval seconds,NSTimeInterval step,BOOL offers){
   NSTimeInterval end=now+seconds;while(now<end-1e-6){NSTimeInterval next=now+step;if(out&&sentAt+0.25<next){now=MAX(now,sentAt+0.25);Settle(k,0);}now=next;if(offers)[k offer:MapFrame()];[k pump];}
   maxSend=MAX(maxSend,now-lastSend);maxCommit=MAX(maxCommit,now-lastCommit);};
  // Offers stop right after START (phone still, or no location in the background), alone and with music waiting the whole time.
  for(int waiting=0;waiting<2;waiting++){TNVSession *k=Make(20+waiting);Reset();peer=waiting;assert([k start:Frame(500) always:NO]);Drive(k,180,0.05,NO);
   assert(k.active&&![k.status[@"failed"] boolValue]&&refreshes>=13&&maxSend<=15&&maxCommit<=20&&locations==0);}
  // Map mode: offers stop after 5 s of poses. The route is kept alive and no old pose or map is replayed.
  {TNVSession *k=Make(22);Reset();assert([k start:MapFrame() always:NO]);Drive(k,5,0.05,YES);assert(locations>0&&[k.status[@"mapMode"] boolValue]);Drive(k,180,0.05,NO);
   assert(k.active&&![k.status[@"failed"] boolValue]&&refreshes>=13&&maxSend<=15&&maxCommit<=20&&stale==0);}
  // Map mode with poses flowing for 3 minutes: pump every 50 ms, every 0.5 s and (background) every 1.5 s; then the same with music waiting.
  struct {NSTimeInterval step;BOOL background,peer;} runs[]={{0.05,NO,NO},{0.5,NO,NO},{1.5,YES,NO},{0.05,NO,YES},{0.5,NO,YES},{1.5,YES,YES}};
  for(unsigned i=0;i<sizeof runs/sizeof *runs;i++){TNVSession *k=Make(30+i);Reset();peer=runs[i].peer;[k setBackground:runs[i].background];assert([k start:MapFrame() always:NO]);Drive(k,180,runs[i].step,YES);
   assert(k.active&&![k.status[@"failed"] boolValue]&&[k.status[@"poses"] unsignedIntValue]>=40&&refreshes>=13&&maxSend<=15&&maxCommit<=20&&stale==0);}
  // No keep-alive while replay is paused.
  {TNVSession *k=Make(40);Reset();assert([k start:Frame(500) always:NO]);now+=0.3;Settle(k,0);[k setReplayPaused:YES];Drive(k,180,0.05,NO);assert(k.active&&total==1);}
  // An overdue repeat does not go ahead of STOP, and nothing follows the STOP.
  {TNVSession *k=Make(41);Reset();assert([k start:Frame(500) always:NO]);now+=0.3;Settle(k,0);now+=13;[k stop];assert(out&&((const uint8_t *)kw.bytes)[5]==TN_STOP&&total==2);
   now+=0.3;Settle(k,0);assert(!k.active);Drive(k,180,0.05,NO);assert(total==2);
   // A STOP asked for while the repeat is in flight goes next, still ahead of any further repeat.
   k=Make(42);Reset();assert([k start:Frame(500) always:NO]);now+=0.3;Settle(k,0);now+=13;[k pump];assert(out&&((const uint8_t *)kw.bytes)[5]==TN_UPDATE);[k stop];assert(total==2);
   now+=7;Settle(k,0);now+=1;[k pump];assert(out&&((const uint8_t *)kw.bytes)[5]==TN_STOP&&total==3);now+=0.3;Settle(k,0);assert(!k.active);Drive(k,180,0.05,NO);assert(total==3);}
  // None after a failure (the glasses ended the route), and none with no session.
  {TNVSession *k=Make(43);Reset();assert([k start:Frame(500) always:NO]);now+=0.3;Settle(k,TN_NO_SESSION);assert(!k.active&&[k.status[@"failed"] boolValue]);Drive(k,180,0.05,NO);assert(total==1);
   k=Make(44);Reset();Drive(k,180,0.05,NO);assert(total==0&&!k.active);}}
 // Sender rejects wrong-peer / malformed data before touching SDK; cleanup is scoped.
 NSURL *root=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString] isDirectory:YES];
 __block BOOL called=NO,finished=NO;
 TNVTransport *transport=[[TNVTransport alloc]initWithRoot:root device:@"test-peer" currentDevice:^{return @"test-peer";} call:^BOOL(NSString *m,NSDictionary *a,void(^done)(id)){
  called=YES;assert(TNVIsScopedCall(m,a));assert(!TNVIsScopedCall(m,[a mutableCopy]));assert([a[@"filePath"] hasSuffix:@"turbo-navigation.tnv"]);done(@{@"success":@YES,@"taskId":@"native-task"});return YES;}];
 NSString *tid=NSUUID.UUID.UUIDString;[transport send:wire task:tid submitted:^(BOOL ok,NSString *native){assert(ok&&[native isEqual:@"native-task"]);finished=YES;}];
 NSDate *limit=[NSDate dateWithTimeIntervalSinceNow:2];while(!finished&&[limit timeIntervalSinceNow]>0)[NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];assert(called&&finished);[transport cleanup:tid];assert([[NSFileManager.defaultManager contentsOfDirectoryAtPath:root.path error:nil] count]==0);
 [NSFileManager.defaultManager removeItemAtURL:root error:nil];
 if(argc==2){NSDictionary *record=@{@"syntheticOnly":@YES,@"packets":trace};assert([[NSJSONSerialization dataWithJSONObject:record options:NSJSONWritingPrettyPrinted error:nil] writeToFile:@(argv[1]) atomically:YES]);}
 puts("PASS TNV1 codec, real SDK task binding, early file/ACK ordering, latest-only pacing, keep-alive (a refreshing packet every 15 s with no offer, poses flowing, music waiting or the background; none paused, stopping, failed or idle), STOP, timeout/late ACK, post-failure STOP, slow pose survives, glasses page closed keeps the cadence (TMG8) and a NO_SESSION reply ends it (TMG7), bounded geometry, scoped transport and cleanup");
}return 0;}
