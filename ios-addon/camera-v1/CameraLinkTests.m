#import "CameraLink.h"
#include "camera.h"
#include "CameraProfiles.h"
#include <assert.h>
static NSDictionary *Event(const TCPacket *q,NSString *peer){uint8_t raw[240],wire[492];size_t n=tc_packet(raw,sizeof raw,q,true);assert(n);n=tc_wrap(wire,sizeof wire,raw,n,true);assert(n);return @{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":peer,@"payload":[NSData dataWithBytes:wire length:n]}};}
static TCPacket Packet(NSData *d){static uint8_t raw[240];size_t n=tc_unwrap(d.bytes,d.length,raw,sizeof raw,false);TCPacket q;assert(n&&tc_decode(raw,n,&q,false));return q;}
static void TestProfile(unsigned index){
 const TCPreviewProfile *p=tc_preview_profile(index);assert(p->frameSeconds<10&&p->frameSeconds==tc_preview_frame_budget(p->width,p->height,p->bits));
 __block double now=1;__block NSData *sent=nil;TCCameraLink *link=[[TCCameraLink alloc]initWithPeer:@"profile-test" sender:^BOOL(NSData *d){assert(!sent);sent=d;return YES;} clock:^double{return now;}];
 [link start];TCPacket ack=Packet(sent);sent=nil;ack.a=256;ack.b=144;ack.c=1000;[link consume:Event(&ack,@"profile-test")];ack=Packet(sent);sent=nil;[link consume:Event(&ack,@"profile-test")];assert(link.ready);
 NSMutableData *pixels=[NSMutableData dataWithLength:p->width*p->height],*packed=[NSMutableData dataWithLength:pixels.length*p->bits/8];uint8_t *b=pixels.mutableBytes;uint32_t random=123456;
 for(NSUInteger i=0;i<pixels.length;i++){random^=random<<13;random^=random>>17;random^=random<<5;b[i]=(uint8_t)random;}
 assert(tc_quantize(b,pixels.length,p->bits,packed.mutableBytes,packed.length));uint8_t comp[TC_COMP_MAX];size_t z=tc_compress(packed.bytes,packed.length,comp,sizeof comp);assert(z);
 [link offer:[NSData dataWithBytes:comp length:z] width:p->width height:p->height bits:p->bits review:NO];
 TCFrame *rx=aligned_alloc(64,(sizeof *rx+63)&~(size_t)63);memset(rx,0,sizeof *rx);
 for(unsigned i=0;i<300&&link.frames<1;i++){
  [link tick];if(!sent){now+=.07;continue;}TCPacket q=Packet(sent);ack=q;ack.data=NULL;ack.length=0;
  if(q.op==TC_BEGIN)ack.result=tc_begin(rx,q.seq,q.a&65535,q.a>>16,q.b>>24,q.b&0xffffff,q.c,(uint32_t)(now*1000));
  else if(q.op==TC_CHUNK)ack.result=tc_chunk(rx,q.seq,q.a,q.data,q.length,(uint32_t)(now*1000));
  else if(q.op==TC_COMMIT)ack.result=tc_commit(rx,q.seq,(uint32_t)(now*1000),true);
  else assert(q.op==TC_STATE||q.op==TC_PING);
  assert(ack.result==TC_OK);sent=nil;now+=.07;[link consume:Event(&ack,@"profile-test")];
 }
 assert(link.frames==1&&link.active&&link.lastFrameBytes==z&&link.lastFramePackets==(z+TC_DATA_MAX-1)/TC_DATA_MAX+2);
 assert(link.lastFrameWidth==p->width&&link.lastFrameHeight==p->height&&link.lastFrameBits==p->bits);
 if(index==3)assert(link.lastFrameSeconds>2.5&&link.lastFrameSeconds<8);
 unsigned max=(1u<<p->bits)-1;for(unsigned y=0;y<TC_HEIGHT;y++)for(unsigned x=0;x<TC_WIDTH;x++)assert(rx->pixels[rx->active][y*TC_WIDTH+x]==((b[(y*p->height/TC_HEIGHT)*p->width+x*p->width/TC_WIDTH]*max+127)/255)*255/max);
 free(rx);
}
/* The stock app's link events in the shape ProtocolRestartTests.m holds (top-level eventType, newState and device; device has
 * id, bleState, mfiState and isConnected). Its binary sends bleStateChanged and mfiStateChanged, never "bleStateChange", so
 * a listener on the old names would never stop the camera. The newState words rest on that fixture, not a recording. */
static NSDictionary *Link(NSString *type,NSString *state,NSString *device,id connected){
 NSMutableDictionary *d=[@{@"id":device,@"bleState":state,@"mfiState":@"disconnected"} mutableCopy];if(connected)d[@"isConnected"]=connected;
 return @{@"eventType":type,@"newState":state,@"device":d};
}
static void TestLinkLost(void){
 // Lost by the device map, as TIOProtocolObserveLink reads it, under either event name; only the camera's own peer.
 assert(TCCameraLinkLost(Link(@"bleStateChanged",@"disconnected",@"glasses-a",@NO),@"glasses-a"));
 assert(TCCameraLinkLost(Link(@"mfiStateChanged",@"disconnected",@"glasses-a",@NO),@"glasses-a"));
 assert(TCCameraLinkLost(Link(@"bleStateChanged",@"connecting",@"glasses-a",@NO),@"glasses-a"));
 assert(!TCCameraLinkLost(Link(@"bleStateChanged",@"disconnected",@"glasses-b",@NO),@"glasses-a"));
 // The old names never come from the stock app; they are not link events.
 for(NSString *old in @[@"bleStateChange",@"mfiStateChange",@"bondStateChanged",@"discoverStateChanged"])assert(!TCCameraLinkLost(Link(old,@"disconnected",@"glasses-a",@NO),@"glasses-a"));
 // The newState words are a second trigger on the BLE event, "interrupt" (the fixture's word) beside "interrupted".
 for(NSString *word in @[@"disconnected",@"connectFail",@"interrupted",@"interrupt",@"connectTimeout",@"connectTimeoutMax",@"authFailed",@"authInterrupt"]){
  assert(TCCameraLinkLost(Link(@"bleStateChanged",word,@"glasses-a",@YES),@"glasses-a"));
  assert(TCCameraLinkLost(Link(@"bleStateChanged",word,@"glasses-a",nil),@"glasses-a"));
  assert(!TCCameraLinkLost(Link(@"mfiStateChanged",word,@"glasses-a",@YES),@"glasses-a"));   // the MFi side reads disconnected while BLE carries the link
 }
 for(NSString *word in @[@"connected",@"connecting",@"authSuccess",@"bonded"])assert(!TCCameraLinkLost(Link(@"bleStateChanged",word,@"glasses-a",@YES),@"glasses-a"));
 // A device map that does not say false (missing, a string) leaves only the words; no camera peer, no event, no device: nothing.
 assert(!TCCameraLinkLost(Link(@"bleStateChanged",@"connected",@"glasses-a",@"false"),@"glasses-a"));
 assert(!TCCameraLinkLost(Link(@"bleStateChanged",@"disconnected",@"glasses-a",@NO),nil)&&!TCCameraLinkLost(Link(@"bleStateChanged",@"disconnected",@"",@NO),@""));
 assert(!TCCameraLinkLost(@{@"eventType":@"bleStateChanged",@"newState":@"disconnected"},@"glasses-a")&&!TCCameraLinkLost((NSDictionary *)@[],@"glasses-a")&&!TCCameraLinkLost(nil,@"glasses-a"));
}
int main(void){@autoreleasepool{
 __block double now=1;__block NSData *sent;__block NSUInteger submits=0;TCCameraLink *link=[[TCCameraLink alloc]initWithPeer:@"test" sender:^BOOL(NSData *d){assert(!sent);sent=d;submits++;return YES;} clock:^double{return now;}];
 [link start];assert(link.active&&!link.ready);TCPacket q=Packet(sent),ack=q;ack.a=256;ack.b=144;ack.c=1;sent=nil;
 [link consume:Event(&ack,@"wrong-peer")];assert(!link.ready);[link consume:Event(&ack,@"test")];assert(sent);q=Packet(sent);assert(q.op==TC_OPEN);sent=nil;[link consume:Event(&q,@"test")];assert(link.ready);
 __block unsigned shutters=0;link.action=^(unsigned op,uint32_t v){(void)v;if(op==TC_SHUTTER)shutters++;};
 TCPacket event={.op=TC_SHUTTER,.sid=q.sid,.seq=1};[link consume:Event(&event,@"test")];[link consume:Event(&event,@"test")];assert(shutters==1);
 event.seq=2;event.b=UINT32_MAX-3000;[link consume:Event(&event,@"test")];assert(shutters==1); // queued stale shutter never executes
 // The glasses show Taking from their own press on. Each press is answered with the phone's state, a stale one too, or their page stays there.
 for(unsigned i=0;i<2;i++){
  for(unsigned n=0;n<4;n++){[link tick];if(!sent)break;ack=Packet(sent);sent=nil;[link consume:Event(&ack,@"test")];}   // what was due before
  [link tick];assert(!sent);
  event.seq=3+i;event.b=i?UINT32_MAX-3000:0;[link consume:Event(&event,@"test")];assert(shutters==2);
  [link tick];assert(sent);q=Packet(sent);assert(q.op==TC_STATE&&q.a==TC_LIVE);sent=nil;ack=q;[link consume:Event(&ack,@"test")];
 }
 uint8_t pixels[128*72],packed[2304],comp[TC_COMP_MAX];for(size_t i=0;i<sizeof pixels;i++)pixels[i]=(uint8_t)(i*47);assert(tc_quantize(pixels,sizeof pixels,2,packed,sizeof packed));size_t z=tc_compress(packed,sizeof packed,comp,sizeof comp);NSData *frame=[NSData dataWithBytes:comp length:z];
 for(unsigned i=0;i<1000;i++)[link offer:frame width:128 height:72 bits:2 review:NO];assert(link.dropped==999);
 TCFrame *rx=aligned_alloc(64,(sizeof *rx+63)&~(size_t)63);memset(rx,0,sizeof *rx);
 for(unsigned steps=0;steps<1000&&link.frames<1;steps++){
  [link tick];if(!sent){now+=.025;continue;}q=Packet(sent);ack=q;ack.data=NULL;ack.length=0;
  if(q.op==TC_BEGIN)ack.result=tc_begin(rx,q.seq,q.a&65535,q.a>>16,q.b>>24,q.b&0xffffff,q.c,(uint32_t)(now*1000));
  else if(q.op==TC_CHUNK)ack.result=tc_chunk(rx,q.seq,q.a,q.data,q.length,(uint32_t)(now*1000));
  else if(q.op==TC_COMMIT)ack.result=tc_commit(rx,q.seq,(uint32_t)(now*1000),true);
  else assert(q.op==TC_STATE||q.op==TC_PING);sent=nil;[link consume:Event(&ack,@"test")];now+=.025;
 }
 assert(link.frames==1);for(unsigned y=0;y<144;y++)for(unsigned x=0;x<256;x++)assert(rx->pixels[rx->active][y*256+x]==((pixels[(y/2)*128+x/2]*3+127)/255)*85);
 [link close];assert(sent);q=Packet(sent);assert(q.op==TC_CLOSE);sent=nil;[link consume:Event(&q,@"test")];assert(!link.active&&!link.ready);
 // Timeout stops, never resends. Foreign and old-session frames don't revive it.
 TCCameraLink *late=[[TCCameraLink alloc]initWithPeer:@"test" sender:^BOOL(NSData *d){sent=d;submits++;return YES;} clock:^double{return now;}];[late start];NSUInteger count=submits;now+=4;[late tick];[late tick];assert(!late.active&&submits==count);[late consume:Event(&ack,@"test")];assert(!late.active);free(rx);
 for(unsigned i=0;i<TC_PREVIEW_PROFILES;i++)TestProfile(i);
 assert(tc_preview_profile(999)==tc_preview_profile(TC_PREVIEW_DEFAULT));assert(!tc_preview_frame_budget(512,288,4));
 // Start profile: nothing saved or out of range is the default; the 3 that earlier builds saved on every open is the default
 // unless the user chose it; any other saved value, and a chosen 3, is kept.
 assert(TC_PREVIEW_DEFAULT==0);assert(tc_preview_start_profile(-1,0)==TC_PREVIEW_DEFAULT&&tc_preview_start_profile(-1,1)==TC_PREVIEW_DEFAULT);
 assert(tc_preview_start_profile(4,1)==TC_PREVIEW_DEFAULT&&tc_preview_start_profile(3,0)==TC_PREVIEW_DEFAULT&&tc_preview_start_profile(3,1)==3);
 for(long i=0;i<3;i++)assert(tc_preview_start_profile(i,0)==i&&tc_preview_start_profile(i,1)==i);
 TestLinkLost();
 NSLog(@"PASS: real receiver, all four profiles with slow ACKs, fixed buffer, metrics, latest-only, stale shutter isolation and its state answer, close and no retry, lost link by the stock app's event names");
}return 0;}
