#import "NativeNavigation.h"
#import "TNVTransport.h"
#include "nav_map.h"
#include <assert.h>
static uint32_t U32(const uint8_t *p){uint32_t v;memcpy(&v,p,4);return v;}
static NSDictionary *Frame(unsigned n){return @{@"phase":@"navigating",@"icon":@3,@"meters":@(n),@"remainingMeters":@1200,@"remainingSeconds":@600,@"road":@"测试路",@"turn":@"前方右转",@"navPoints":@[@[@100,@900],@[@100,@500],@[@900,@500]],@"navHeading":@90};}
static uint8_t Caps=3;   // byte 24 of the answer to a QUERY
static NSDictionary *AckAwake(NSData *packet,unsigned result,BOOL awake){const uint8_t *p=packet.bytes;uint8_t raw[32];tn_reply_encode(raw,32,(TNReply){.result=result,.sid=U32(p+8),.sequence=U32(p+12),.active=p[5]!=TN_STOP,.awake=awake});if(p[5]==TN_QUERY){raw[24]=Caps;uint32_t crc=tn_crc(raw,28);memcpy(raw+28,&crc,4);}NSMutableString *hex=[NSMutableString new];for(int i=0;i<32;i++)[hex appendFormat:@"%02x",raw[i]];NSData *json=[NSJSONSerialization dataWithJSONObject:@{@"cmd":@"turbo_nav_v1",@"payload":@{@"value":@0,@"mode":@0,@"data":hex}} options:0 error:nil];assert(json.length<128);uint8_t header[]={8,1,16,6,26,(uint8_t)json.length};NSMutableData *pb=[NSMutableData dataWithBytes:header length:6];[pb appendData:json];return @{@"eventType":@"messageReceived",@"message":@{@"deviceId":@"test-peer",@"businessId":@15,@"payload":pb}};}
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
 [s pump];assert(sends==2&&((const uint8_t *)wire.bytes)[5]==TN_QUERY);submit(YES,@"sdk-query");[s consume:Ack(wire,0)];[s consume:File(@"sdk-query")];assert(!s.busy&&cleanups==2);   // what the glasses can do, asked once; the trip's own messages keep their times
 now+=1.1;[s pump];assert(sends==3);[trace addObject:[wire base64EncodedStringWithOptions:0]];submit(YES,@"sdk-native-2");assert([s consume:File(@"sdk-native-2")]);assert(s.busy);assert([s consume:Ack(wire,0)]);assert(!s.busy);
 now+=1.1;[s pump];assert(sends==3); // identical scene does not flood
 [s setAlways:YES];now+=1;[s pump];assert(sends==4);[trace addObject:[wire base64EncodedStringWithOptions:0]];submit(YES,@"sdk-native-3");[s consume:Ack(wire,0)];[s consume:File(@"sdk-native-3")];
 now+=20;[s pump];assert(sends==5&&((const uint8_t *)wire.bytes)[5]==TN_UPDATE);/* no offer for 20 s: the latest scene again (keep-alive), not a heartbeat */[trace addObject:[wire base64EncodedStringWithOptions:0]];submit(YES,@"sdk-native-4");[s consume:Ack(wire,0)];[s consume:File(@"sdk-native-4")];now+=1.1;[s pump];assert(sends==5);
 [s stop];assert(sends==6&&((const uint8_t *)wire.bytes)[5]==TN_STOP);[trace addObject:[wire base64EncodedStringWithOptions:0]];submit(YES,@"sdk-native-5");[s consume:Ack(wire,0)];[s consume:File(@"sdk-native-5")];assert(!s.active&&!s.busy&&cleanups==6);
 assert(![s start:Frame(40) always:NO]); // Each START requires a new persisted monotonic SID.
 s=[[TNVSession alloc]initWithDevice:@"test-peer" session:11 clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){wire=b;task=t;submit=done;} cleanup:nil];
 assert([s start:Frame(40) always:NO]);now+=9;[s pump];assert(!s.active&&s.busy&&s.failed&&!s.sessionGone&&![s.status[@"sessionGone"] boolValue]);submit(YES,@"late-task");[s consume:File(@"late-task")];[s consume:Ack(wire,0)];assert(!s.active&&!s.busy);assert(![s start:Frame(40) always:NO]); // a timeout is not the glasses' answer (sessionGone stays NO)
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
  now+=4;[s pump];assert(s.active&&![s.status[@"failed"] boolValue]);Settle();assert(s.active&&[s.status[@"poses"] unsignedIntValue]==1);
  // The phone lost its position: new words, marked to hold the map. The words go out and the map stays; an offer with no map and no mark clears it, as before.
  NSMutableDictionary *held=[Frame(80) mutableCopy];held[@"turn"]=@"No GPS";held[@"tnrHold"]=@YES;now+=12;[s offer:held];[s pump];assert(s.busy&&((const uint8_t *)wire.bytes)[5]==TN_UPDATE);Settle();
  unsigned quiet=n;now+=1.1;[s pump];assert(n==quiet&&!s.busy);[s offer:Frame(80)];[s pump];assert(n==quiet+1&&((const uint8_t *)wire.bytes)[5]==TNR_CLEAR);Settle();}

 // TMG8 background route state. The glasses close their page (long press, launcher hidden) but keep the route: every reply stays OK and active, only
 // awake is clear (the panel is not held). The phone has no page-closed signal, so its normal UPDATE and keep-alive cadence goes on unchanged.
 {__block unsigned n=0;
  s=[[TNVSession alloc]initWithDevice:@"test-peer" session:13 clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){wire=b;task=t;submit=done;n++;} cleanup:nil];
  void(^Settle)(BOOL)=^(BOOL awake){NSString *native=[NSString stringWithFormat:@"bg-%u",n];submit(YES,native);[s consume:AckAwake(wire,0,awake)];[s consume:File(native)];assert(!s.busy);};
  assert([s start:Frame(90) always:NO]);Settle(YES);   // the page is open
  [s pump];assert(((const uint8_t *)wire.bytes)[5]==TN_QUERY);Settle(YES);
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
  submit(YES,@"closed");[s consume:Ack(wire,TN_NO_SESSION)];[s consume:File(@"closed")];assert(!s.active&&[s.status[@"failed"] boolValue]&&s.sessionGone&&[s.status[@"sessionGone"] boolValue]);}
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
  // slower pump lands every time after the 0.2 s (1 s in the background) a pose waits, which would crowd out the periodic UPDATE.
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
 // Without a route: what the fields carry (nav_runtime.h, TNScene.nearby), and a route in the same session.
 {NSMutableDictionary *near=[@{@"phase":@"nearby",@"meters":@80,@"nearbyWays":@0x1011,@"nearbyLost":@NO,@"nearbyAnswer":@YES,@"turn":@"Cameron Rd",@"road":@"then Humphreys Ave · 140 m"} mutableCopy];
  assert(TNVScene(near,NO,&scene)&&scene.nearby==1&&scene.distance_m==80&&scene.remaining_m==1&&scene.remaining_s==0x1011&&!scene.point_count&&!strcmp(scene.turn,"Cameron Rd")&&!strcmp(scene.road,"then Humphreys Ave · 140 m"));
  n=tn_encode(bytes,512,TN_START,10,1,&scene);assert(n&&bytes[35]==1&&tn_packet_valid(bytes,n));assert(TNVScene(Frame(80),NO,&scene)&&!scene.nearby&&(n=tn_encode(bytes,512,TN_START,10,1,&scene))&&!bytes[35]); // a route's packet is what it was
  near[@"nearbyLost"]=@YES;near[@"nearbyAnswer"]=@NO;assert(TNVScene(near,NO,&scene)&&scene.remaining_s==(0x1011|TN_NEARBY_LOST)&&!scene.remaining_m);near[@"nearbyWays"]=@65536;assert(!TNVScene(near,NO,&scene));near[@"nearbyWays"]=@0;assert(TNVScene(near,YES,&scene)&&scene.mode==TN_ALWAYS);near[@"nearbyLost"]=@NO;
  s=[[TNVSession alloc]initWithDevice:@"test-peer" session:80 clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){wire=b;task=t;submit=done;} cleanup:nil];
  assert([s start:near always:NO]&&((const uint8_t *)wire.bytes)[35]==1);submit(YES,@"near-1");[s consume:AckAwake(wire,0,YES)];[s consume:File(@"near-1")];assert([s.status[@"pageUp"] boolValue]&&![s.status[@"refused"] intValue]);
  NSMutableDictionary *route=[near mutableCopy];route[@"phase"]=@"navigating";route[@"icon"]=@0;route[@"remainingMeters"]=@0;route[@"remainingSeconds"]=@0;
  now+=1.1;[s offer:route];[s pump];assert(s.busy&&((const uint8_t *)wire.bytes)[5]==TN_UPDATE&&!((const uint8_t *)wire.bytes)[35]);submit(YES,@"near-2");[s consume:AckAwake(wire,0,NO)];[s consume:File(@"near-2")];assert(s.active&&![s.status[@"pageUp"] boolValue]); // the page is closed
  s=[[TNVSession alloc]initWithDevice:@"test-peer" session:81 clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){wire=b;task=t;submit=done;} cleanup:nil];
  assert([s start:near always:NO]);submit(YES,@"old");[s consume:Ack(wire,TN_BAD_PACKET)];assert(s.failed&&!s.sessionGone&&[s.status[@"refused"] intValue]==TN_BAD_PACKET); // older glasses
  // The glasses' question is a reply to nothing; no session takes it, and no reply to a packet is one.
  uint8_t none[32]={0};NSDictionary *ask=AckAwake([NSData dataWithBytes:none length:32],0,YES);assert(TNVAsksForMap(ask)&&!TNVAsksForMap(Ack(wire,0))&&!TNVAsksForMap(File(@"old"))&&!TNVAsksForMap(@{}));}
 // Which failures are the glasses saying the session is gone (the service then does not reconnect by itself): NO_SESSION
 // and STALE, and OK for a session no longer active. BUSY, a bad packet, UI_FAILED, a timeout or a lost link are not.
 for(unsigned result=TN_BAD_PACKET;result<=TN_NO_SESSION;result++){
  s=[[TNVSession alloc]initWithDevice:@"test-peer" session:50+result clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){wire=b;task=t;submit=done;} cleanup:nil];
  assert([s start:Frame(90) always:NO]);submit(YES,@"answer");assert([s consume:Ack(wire,result)]);
  assert(s.failed&&!s.active&&s.sessionGone==(result==TN_NO_SESSION||result==TN_STALE)&&[s.status[@"sessionGone"] boolValue]==s.sessionGone);}
 s=[[TNVSession alloc]initWithDevice:@"test-peer" session:60 clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){wire=b;task=t;submit=done;} cleanup:nil];
 assert([s start:Frame(90) always:NO]);submit(YES,@"inactive");assert([s consume:AckAwake(wire,TN_OK,NO)]&&!s.failed&&s.active); // START answered OK and active
 [s consume:File(@"inactive")];assert(!s.busy);
 now+=1.1;[s offer:Frame(70)];[s pump];assert(s.busy);submit(YES,@"inactive-2");
 {const uint8_t *p=wire.bytes;uint8_t raw[32];tn_reply_encode(raw,32,(TNReply){.result=TN_OK,.sid=U32(p+8),.sequence=U32(p+12),.active=NO});NSMutableString *hex=[NSMutableString new];for(int i=0;i<32;i++)[hex appendFormat:@"%02x",raw[i]];
  NSData *json=[NSJSONSerialization dataWithJSONObject:@{@"cmd":@"turbo_nav_v1",@"payload":@{@"value":@0,@"mode":@0,@"data":hex}} options:0 error:nil];uint8_t header[]={8,1,16,6,26,(uint8_t)json.length};NSMutableData *pb=[NSMutableData dataWithBytes:header length:6];[pb appendData:json];
  NSDictionary *inactive=@{@"eventType":@"messageReceived",@"message":@{@"deviceId":@"test-peer",@"businessId":@15,@"payload":pb}};assert([s consume:inactive]);assert(s.failed&&s.sessionGone);}
 s=[[TNVSession alloc]initWithDevice:@"test-peer" session:61 clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){wire=b;task=t;submit=done;} cleanup:nil];
 assert([s start:Frame(90) always:NO]);submit(YES,@"link");[s disconnect];assert(s.failed&&!s.sessionGone);
 // Why the phone ended a session (status, "stopped"): the first reason stays, whatever comes after it. An answer of the glasses that ends it leaves the reason empty.
 {__block uint32_t sid=100;__block TNVSession *k=nil;NSString *(^Why)(void)=^NSString *{assert(k.failed);return k.status[@"stopped"];};
  void (^Begin)(NSString *)=^(NSString *native){k=[[TNVSession alloc]initWithDevice:@"test-peer" session:++sid clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){wire=b;task=t;submit=done;} cleanup:nil];
   assert([k start:Frame(90) always:NO]&&[k.status[@"stopped"] isEqual:@""]);if(native)submit(YES,native);};
  Begin(nil);submit(NO,nil);assert([Why() isEqual:@"file-failed"]);
  Begin(@"why-1");NSMutableDictionary *lost=[File(@"why-1") mutableCopy];lost[@"eventType"]=@"fileShareFailed";assert([k consume:lost]&&[Why() isEqual:@"file-failed"]);
  Begin(@"why-2");now+=9;[k pump];assert([Why() isEqual:@"file-stuck"]);[k disconnect];[k disconnect];assert([Why() isEqual:@"file-stuck"]);
  // Not by the STOP after it either, when that one fails in another way.
  [k consume:File(@"why-2")];[k stop];assert(k.busy&&!k.failed);submit(YES,@"why-3");[k consume:File(@"why-3")];now+=9;[k pump];assert([Why() isEqual:@"file-stuck"]);
  Begin(@"why-4");[k consume:File(@"why-4")];now+=9;[k pump];assert([Why() isEqual:@"no-answer"]);
  Begin(@"why-5");[k consume:File(@"why-5")];now+=9;[k consume:Ack(wire,0)];assert([Why() isEqual:@"no-answer"]); // the answer came after its time
  Begin(@"why-6");[k disconnect];assert([Why() isEqual:@"link-lost"]);
  Begin(@"why-7");[k consume:Ack(wire,TN_BUSY)];assert([Why() isEqual:@""]);[k disconnect];assert([Why() isEqual:@""]&&[k.status[@"refused"] intValue]==TN_BUSY);}
 // A resumed trip (header byte 6 of the START). Only glasses whose QUERY answer had bit 16 get the flag, each pair for itself, and only when the
 // caller says the glasses already had the trip; a refusal as a bad packet ends it. Their answer with the page closed (active, not awake) is accepted.
 {uint8_t map[32]={0};map[0]=1;map[4]=320&255;map[5]=320>>8;map[6]=1;map[8]=2;map[16]=2;map[18]=6;int16_t pts[4]={0,0,40,40};memcpy(map+24,pts,8);uint8_t pose[12]={0};pose[0]=1;
  NSMutableDictionary *f=[Frame(80) mutableCopy];f[@"tnrScene"]=[NSData dataWithBytes:map length:32];f[@"tnrPose"]=[NSData dataWithBytes:pose length:12];f[@"tnrPoseAt"]=@(now);
  __block unsigned sid=700,n=0;__block uint8_t caps=0;__block TNVSession *r=nil;
  NSDictionary *(^From)(NSDictionary *,NSString *)=^NSDictionary *(NSDictionary *e,NSString *device){NSMutableDictionary *c=[e mutableCopy],*m=[(e[@"message"]?:e[@"device"]) mutableCopy];m[e[@"message"]?@"deviceId":@"id"]=device;c[e[@"message"]?@"message":@"device"]=m;return c;};
  void(^Answer)(NSString *,unsigned,BOOL)=^(NSString *device,unsigned result,BOOL awake){NSString *native=[NSString stringWithFormat:@"resume-%u",++n];submit(YES,native);
   Caps=caps;[r consume:From(AckAwake(wire,result,awake),device)];Caps=3;[r consume:From(File(native),device)];};
  // One session: its START's byte 6; the START answered with `result`; then, with the map, the QUERY.
  unsigned(^Start)(NSString *,BOOL,unsigned,BOOL)=^unsigned(NSString *device,BOOL resume,unsigned result,BOOL awake){
   r=[[TNVSession alloc]initWithDevice:device session:++sid clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){assert(tn_packet_valid(b.bytes,b.length));wire=b;task=t;submit=done;} cleanup:nil];
   f[@"resume"]=resume?@YES:nil;f[@"tnrPoseAt"]=@(now);assert([r start:f always:NO]);const uint8_t *p=wire.bytes;assert(p[5]==TN_START&&!p[7]);unsigned flag=p[6];assert([r.status[@"resume"] boolValue]==(flag!=0));
   Answer(device,result,awake);if(result==TN_OK){now+=1.1;[r pump];assert(((const uint8_t *)wire.bytes)[5]==TN_QUERY&&!((const uint8_t *)wire.bytes)[6]);Answer(device,TN_OK,awake);assert(r.active);}else assert(r.failed);
   return flag;};
  caps=15;assert(Start(@"old",YES,TN_OK,YES)==0);assert(Start(@"old",YES,TN_OK,YES)==0);   // glasses without the bit: as before
  caps=31;assert(Start(@"new",YES,TN_OK,YES)==0);   // nothing is known of these yet
  assert(Start(@"new",YES,TN_OK,NO)==TN_FLAG_RESUME&&!r.failed&&!r.sessionGone&&![r.status[@"pageUp"] boolValue]&&[r.status[@"snapshots"] unsignedIntValue]==1);   // taken with the page closed
  assert(Start(@"new",NO,TN_OK,YES)==0);assert(Start(@"old",YES,TN_BUSY,YES)==0);   // a new trip; and the other pair inherits nothing
  assert(Start(@"new",YES,TN_BUSY,YES)==TN_FLAG_RESUME);assert(Start(@"new",YES,TN_BAD_PACKET,YES)==TN_FLAG_RESUME&&!r.sessionGone);   // busy changes nothing; a bad packet does
  assert(Start(@"new",YES,TN_OK,YES)==0);assert(Start(@"new",YES,TN_OK,YES)==TN_FLAG_RESUME);   // the next try goes without it, and its QUERY says again what they take
  caps=15;assert(Start(@"new",YES,TN_OK,YES)==TN_FLAG_RESUME);assert(Start(@"new",YES,TN_OK,YES)==0);}

 // The same without a map: one QUERY after each START that was taken, so the next START of the trip knows what the glasses take.
 {__block unsigned sid=900,n=0,asks=0;__block TNVSession *r=nil;unsigned(^Op)(void)=^unsigned{return ((const uint8_t *)wire.bytes)[5];};
  NSDictionary *(^From)(NSDictionary *,NSString *)=^NSDictionary *(NSDictionary *e,NSString *device){NSMutableDictionary *c=[e mutableCopy],*m=[(e[@"message"]?:e[@"device"]) mutableCopy];m[e[@"message"]?@"deviceId":@"id"]=device;c[e[@"message"]?@"message":@"device"]=m;return c;};
  void(^Answer)(NSString *,unsigned)=^(NSString *device,unsigned result){NSString *native=[NSString stringWithFormat:@"plain-%u",++n];submit(YES,native);[r consume:From(Ack(wire,result),device)];[r consume:From(File(native),device)];};
  // START, its answer, then a minute of driving with a new distance every half second: the flag of the START, the QUERYs, and the longest wait between two UPDATEs.
  __block NSTimeInterval gap=0,first=0;
  unsigned(^Drive)(NSString *,uint8_t,unsigned)=^unsigned(NSString *device,uint8_t caps,unsigned result){
   r=[[TNVSession alloc]initWithDevice:device session:++sid clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){wire=b;task=t;submit=done;if(((const uint8_t *)b.bytes)[5]==TN_QUERY)asks++;} cleanup:nil];
   NSMutableDictionary *f=[Frame(500) mutableCopy];f[@"resume"]=@YES;asks=0;gap=first=0;Caps=caps;assert([r start:f always:NO]);unsigned flag=((const uint8_t *)wire.bytes)[6];assert(Op()==TN_START);Answer(device,result);
   NSTimeInterval last=now;for(int i=0;i<1200&&r.active;i++){now+=.05;if(i%10==0)[r offer:Frame(499-i/10)];[r pump];if(r.busy){if(Op()==TN_UPDATE){gap=MAX(gap,now-last);if(!first)first=now-last;last=now;}now+=.2;Answer(device,TN_OK);}}Caps=3;return flag;};
  assert(Drive(@"plain-new",31,TN_OK)==0&&asks==1&&r.active);assert(Drive(@"plain-new",31,TN_OK)==TN_FLAG_RESUME&&asks==1);
  assert(Drive(@"plain-old",15,TN_OK)==0&&asks==1);assert(Drive(@"plain-old",15,TN_OK)==0&&asks==1);
  assert(first<=1.06&&gap<=1.31);   // the first UPDATE 1 s after the START and then one a second, as without the question: it fits in the pause
  assert(Drive(@"plain-no",31,TN_BUSY)==0&&asks==0&&r.failed);   // a START that was refused asks nothing
  assert(Drive(@"plain-bare",0,TN_OK)==0&&asks==1&&r.active);   // glasses too old for a map keep a trip without one
  // The map comes after the question: those still say no to it, others don't hear the question again.
  uint8_t map[32]={0};map[0]=1;map[4]=320&255;map[5]=320>>8;map[6]=1;map[8]=2;map[16]=2;map[18]=6;int16_t pts[4]={0,0,40,40};memcpy(map+24,pts,8);uint8_t pose[12]={0};pose[0]=1;
  NSMutableDictionary *f=[Frame(80) mutableCopy];f[@"tnrScene"]=[NSData dataWithBytes:map length:32];f[@"tnrPose"]=[NSData dataWithBytes:pose length:12];f[@"tnrPoseAt"]=@(now);now+=1.1;[r offer:f];[r pump];assert(r.failed&&asks==1);
  (void)Drive(@"plain-new",31,TN_OK);f[@"tnrPoseAt"]=@(now);[r offer:f];for(int i=0;i<60&&![r.status[@"maps"] intValue];i++){now+=.1;[r pump];if(r.busy)Answer(@"plain-new",TN_OK);}assert(r.active&&asks==1&&[r.status[@"maps"] intValue]==1);
  // Music that waits for the link goes first; a pause, a STOP or an overdue repeat too.
  Caps=31;r=[[TNVSession alloc]initWithDevice:@"plain-new" session:++sid clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){wire=b;task=t;submit=done;} cleanup:nil];__block BOOL waits=YES;r.peerWaiting=^{return waits;};
  assert([r start:Frame(80) always:NO]);Answer(@"plain-new",TN_OK);[r pump];assert(!r.busy);waits=NO;now+=2;[r offer:Frame(80)];[r pump];assert(r.busy&&Op()==TN_QUERY);Answer(@"plain-new",TN_OK);   // later, while nothing has changed
  r=[[TNVSession alloc]initWithDevice:@"plain-new" session:++sid clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){wire=b;task=t;submit=done;} cleanup:nil];assert([r start:Frame(80) always:NO]);Answer(@"plain-new",TN_OK);[r setReplayPaused:YES];[r pump];assert(!r.busy);[r setReplayPaused:NO];now+=12;[r pump];assert(Op()==TN_UPDATE&&r.busy);Answer(@"plain-new",TN_OK);
  now+=1.1;[r stop];assert(Op()==TN_STOP);Answer(@"plain-new",TN_OK);Caps=3;assert(!r.active);}

 // The link is reported down while a route runs.
 {__block BOOL down=NO;__block unsigned n=0;
  TNVSession *(^Make)(uint32_t)=^(uint32_t sid){TNVSession *k=[[TNVSession alloc]initWithDevice:@"test-peer" session:sid clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){wire=b;task=t;submit=done;n++;} cleanup:nil];k.linkDown=^{return down;};return k;};
  void(^Settle)(TNVSession *,NSString *)=^(TNVSession *k,NSString *native){submit(YES,native);[k consume:Ack(wire,0)];[k consume:File(native)];assert(!k.busy);};
  // Nothing under way: the session ends at the next pump, not one file goes into the dead link for a minute, and a new session may start at once.
  s=Make(80);assert([s start:Frame(90) always:NO]);Settle(s,@"drop-1");
  down=YES;now+=0.05;[s pump];assert(s.failed&&!s.active&&!s.busy&&s.replaceable&&!s.sessionGone);
  for(int i=0;i<1200;i++){now+=0.05;[s offer:Frame(89-i%60)];[s pump];}assert(n==1);
  // The trip ends while the glasses are away: its one STOP waits, and goes once the link has been back for 2 s.
  [s stop];now+=0.05;[s pump];assert(n==1);down=NO;now+=0.05;[s pump];now+=1.8;[s pump];assert(n==1);
  now+=0.2;[s pump];assert(n==2&&((const uint8_t *)wire.bytes)[5]==TN_STOP);Settle(s,@"drop-2");assert(!s.active);for(int i=0;i<200;i++){now+=0.05;[s pump];}assert(n==2);
  // A file was under way: the link is back soon, but the next session still waits for that file's result, or for the bound.
  s=Make(81);assert([s start:Frame(90) always:NO]&&n==3);submit(YES,@"lost-1");down=YES;now+=0.05;[s pump];NSTimeInterval at=now;
  assert(s.failed&&s.busy&&!s.replaceable);down=NO;now=at+TNVAbandonFileSeconds-0.1;[s pump];assert(!s.replaceable);now=at+TNVAbandonFileSeconds+0.01;assert(s.replaceable&&n==3);
  s=Make(82);assert([s start:Frame(90) always:NO]);submit(YES,@"lost-2");down=YES;now+=0.05;[s pump];down=NO;now+=5;[s pump];assert(!s.replaceable);[s consume:File(@"lost-2")];assert(!s.busy&&s.replaceable&&n==4);
  // A START asked for while the link reads as down goes on (that state may be wrong); a later drop ends it like any other.
  down=YES;s=Make(83);assert([s start:Frame(90) always:NO]&&n==5);now+=0.05;[s pump];assert(s.active&&s.busy);Settle(s,@"down-1");assert(s.active);
  now+=1.1;[s offer:Frame(80)];[s pump];assert(n==6);Settle(s,@"down-2");down=NO;now+=0.05;[s pump];assert(s.active);down=YES;now+=0.05;[s pump];assert(s.failed);}
 // native-navigation-status.json (TNVStatusFile). A two-hour trip pumped every 50 ms, its content changing every second, writes once every
 // TNVStatusFileSeconds (every second would be 7200 writes), and builds its content at most once a second. A failure, a new
 // session or a stop is written at once, and unchanged content is never written again.
 {__block NSTimeInterval t=0;__block NSUInteger written=0,builds=0,counter=0;__block NSData *last=nil;
  TNVStatusFile *f=[[TNVStatusFile alloc]initWithClock:^{return t;} write:^(NSData *json){written++;last=json;}];
  NSDictionary *(^Status)(void)=^NSDictionary *{builds++;return @{@"active":@YES,@"snapshots":@(counter)};};
  assert(TNVStatusFileSeconds==10);[f update:Status phase:@"a 1 0"];assert(written==1&&f.writes==1);
  NSTimeInterval lastAt=0,gap=1e9;
  while(t<7200){t+=0.05;counter=(NSUInteger)t;NSUInteger n=written;[f update:Status phase:@"a 1 0"];if(written>n){gap=MIN(gap,t-lastAt);lastAt=t;}}
  assert(written>=719&&written<=721&&gap>=TNVStatusFileSeconds-0.002&&builds<=7202);
  NSUInteger before=written;t+=0.05;counter++;[f update:Status phase:@"a 0 1"];assert(written==before+1);   // the failure, 50 ms after the last look
  t+=0.05;counter++;[f mark];[f update:Status phase:@"a 0 1"];assert(written==before+2);                     // the stop
  t+=0.05;counter++;[f update:Status phase:@"b 1 0"];assert(written==before+3);                              // a new session
  NSDictionary *o=[NSJSONSerialization JSONObjectWithData:last options:0 error:nil];assert([o[@"snapshots"] isEqual:@(counter)]&&[o[@"timestamp"] doubleValue]>1e9);
  before=written;for(int i=0;i<4000;i++){t+=0.05;[f update:Status phase:@"b 1 0"];}assert(written==before);   // nothing changed: nothing written
  [f mark];[f update:Status phase:@"b 1 0"];assert(written==before);
  // Content that does not serialise (a NaN) is not written and does not raise; a due write retries it once a second, not at every pump.
  __block BOOL odd=YES;NSUInteger built=builds;NSDictionary *(^Odd)(void)=^NSDictionary *{builds++;return odd?@{@"x":@(NAN)}:@{@"x":@1};};
  [f mark];for(int i=0;i<40;i++){t+=0.05;[f update:Odd phase:@"b 1 0"];}assert(written==before&&builds-built<=3);
  odd=NO;t+=1.01;[f update:Odd phase:@"b 1 0"];assert(written==before+1);}
 // TNVPauseForOTA's rule. It answers as before (no active session, nothing busy) until a session with an unresolved file is replaced; from
 // then on NO for the rest of the process, so the flash gates never open on a file nobody tracks any more.
 {s=[[TNVSession alloc]initWithDevice:@"test-peer" session:70 clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){wire=b;task=t;submit=done;} cleanup:nil];
  assert(TNVPauseForOTARule(nil,NO)&&!TNVPauseForOTARule(nil,YES)&&!TNVReplacingLeavesFile(nil));
  assert([s start:Frame(90) always:NO]);submit(YES,@"stuck");assert(!TNVPauseForOTARule(s,NO));now+=8.1;[s pump];
  assert(s.failed&&s.busy&&!TNVPauseForOTARule(s,NO));now+=TNVAbandonFileSeconds;assert(s.replaceable&&s.busy&&!TNVPauseForOTARule(s,NO));
  BOOL left=TNVReplacingLeavesFile(s);assert(left);
  TNVSession *next=[[TNVSession alloc]initWithDevice:@"test-peer" session:71 clock:^{return now;} sender:^(NSData *b,NSString *t,TNVSubmitted done){wire=b;task=t;submit=done;} cleanup:nil];
  assert([next start:Frame(90) always:NO]&&!TNVPauseForOTARule(next,left));submit(NO,nil);assert(!next.active&&!next.busy);
  assert(TNVPauseForOTARule(next,NO)&&!TNVPauseForOTARule(next,left));   // the new session ended: the old rule would say YES; the replacement keeps NO
  // A failed session whose file got its result before the replacement leaves nothing behind, as before the bound.
  [s consume:File(@"stuck")];assert(!s.busy&&!TNVReplacingLeavesFile(s)&&TNVPauseForOTARule(s,NO));}
 // Sender rejects wrong-peer / malformed data before touching SDK; cleanup is scoped.
 NSURL *root=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString] isDirectory:YES];
 __block BOOL called=NO,finished=NO;
 TNVTransport *transport=[[TNVTransport alloc]initWithRoot:root device:@"test-peer" currentDevice:^{return @"test-peer";} call:^BOOL(NSString *m,NSDictionary *a,void(^done)(id)){
  called=YES;assert(TNVIsScopedCall(m,a));assert(!TNVIsScopedCall(m,[a mutableCopy]));assert([a[@"filePath"] hasSuffix:@"turbo-navigation.tnv"]);done(@{@"success":@YES,@"taskId":@"native-task"});return YES;}];
 NSString *tid=NSUUID.UUID.UUIDString;[transport send:wire task:tid submitted:^(BOOL ok,NSString *native){assert(ok&&[native isEqual:@"native-task"]);finished=YES;}];
 NSDate *limit=[NSDate dateWithTimeIntervalSinceNow:60];while(!finished&&[limit timeIntervalSinceNow]>0)[NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];assert(called&&finished);[transport cleanup:tid];assert([[NSFileManager.defaultManager contentsOfDirectoryAtPath:root.path error:nil] count]==0);
 // A file's folder goes with its own final result, whichever way that comes; without one it stays. sent: what is left after a send that is answered so.
 {__block NSString *native=nil;__block id answer=nil;__block BOOL taken=YES,early=NO;__block void(^late)(id)=nil;NSString *(^mine)(void)=^NSString *{return NSUUID.UUID.UUIDString;};
  NSDictionary *(^result)(NSString *,BOOL)=^NSDictionary *(NSString *t,BOOL ok){return @{@"eventType":ok?@"fileShareSuccess":@"fileShareFailed",@"role":@"sender",@"taskId":t,@"device":@{@"id":@"test-peer"}};};
  TNVTransport *(^make)(void)=^TNVTransport *{return [[TNVTransport alloc]initWithRoot:root device:@"test-peer" currentDevice:^{return @"test-peer";} call:^BOOL(NSString *m,NSDictionary *a,void(^done)(id)){
   if(early){for(int i=0;i<3000;i++)[TNVTransport fileResult:result([NSString stringWithFormat:@"older-%d",i],NO)];[TNVTransport fileResult:result(native,NO)];}
   late=done;if(answer)done(answer);return taken;}];};
  NSUInteger(^left)(void)=^NSUInteger{return [NSFileManager.defaultManager contentsOfDirectoryAtPath:root.path error:nil].count;};
  NSUInteger(^sent)(TNVTransport *)=^NSUInteger(TNVTransport *t){__block BOOL told=NO;[t send:wire task:mine() submitted:^(BOOL ok,NSString *n){told=YES;}];
   if(answer||!taken){NSDate *end=[NSDate dateWithTimeIntervalSinceNow:60];while(!told&&end.timeIntervalSinceNow>0)[NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.002]];assert(told);}return left();};
  id(^accepted)(void)=^id{native=mine();return @{@"success":@YES,@"taskId":native};};
  TNVTransport *t=make();assert(!left());
  answer=accepted();NSString *first=native;assert(sent(t)==1);answer=accepted();assert(sent(t)==2);
  [TNVTransport fileResult:result(@"another",NO)];[TNVTransport fileResult:@{@"eventType":@"fileShareStart",@"role":@"sender",@"taskId":first}];[TNVTransport fileResult:@{@"eventType":@"fileShareFailed",@"role":@"sender"}];assert(left()==2);
  t=make();[TNVTransport fileResult:result(first,YES)];assert(left()==1);[TNVTransport fileResult:result(first,NO)];assert(left()==1);[TNVTransport fileResult:result(native,NO)];assert(!left());   // also with another transport since
  // The failure of a missing channel can overtake the answer to the call, in the middle of a burst about older files.
  answer=accepted();early=YES;assert(!sent(t));early=NO;
  // Refused: RayNeo never took it. An answer that says neither, or none at all, leaves it to its result or to the next launch.
  answer=@{@"success":@NO,@"errorCode":@-3};assert(!sent(t));answer=[NSError errorWithDomain:@"x" code:1 userInfo:nil];assert(!sent(t));answer=nil;taken=NO;assert(!sent(t));taken=YES;
  answer=@{@"success":@YES};assert(sent(t)==1);answer=NSNull.null;assert(sent(t)==2);answer=nil;assert(sent(t)==3);
  native=mine();late(@{@"success":@YES,@"taskId":native});[NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.02]];assert(left()==3);[TNVTransport fileResult:result(native,YES)];assert(left()==2);}
 [NSFileManager.defaultManager removeItemAtURL:root error:nil];
 if(argc==2){NSDictionary *record=@{@"syntheticOnly":@YES,@"packets":trace};assert([[NSJSONSerialization dataWithJSONObject:record options:NSJSONWritingPrettyPrinted error:nil] writeToFile:@(argv[1]) atomically:YES]);}
 puts("PASS TNV1 codec, real SDK task binding, early file/ACK ordering, latest-only pacing, keep-alive (a refreshing packet every 15 s with no offer, poses flowing, music waiting or the background; none paused, stopping, failed or idle), STOP, timeout/late ACK, post-failure STOP, slow pose survives, glasses page closed keeps the cadence (TMG8) and a NO_SESSION reply ends it (TMG7), which failures are the glasses saying the session is gone, the status file written at most every 10 s and at once on a start, stop or failure, the flash pause kept shut after a session with an unresolved file is replaced, bounded geometry, scoped transport and cleanup");
}return 0;}
