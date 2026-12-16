#import "SubtitleHUDCore.h"
#import "CaptionWire.h"
#include <assert.h>
// A message as the glasses build it: version 1, the type, then body as it stands.
static NSData *Wire(NSUInteger type,NSData *body){
    NSMutableData *d=[NSMutableData dataWithBytes:(uint8_t[]){8,1,16} length:3];NSUInteger n=type;
    do{uint8_t x=n&127;n>>=7;if(n)x|=128;[d appendBytes:&x length:1];}while(n);
    [d appendData:body];return d;
}
static NSData *Join(NSData *a,const uint8_t *b,NSUInteger n){NSMutableData *d=[a mutableCopy];[d appendBytes:b length:n];return d;}
#define WITH(base,...) Join(base,(const uint8_t[]){__VA_ARGS__},sizeof((const uint8_t[]){__VA_ARGS__}))
static NSData *JSONField(NSDictionary *j){
    NSData *json=[NSJSONSerialization dataWithJSONObject:j options:0 error:nil];assert(json.length<128);
    NSMutableData *d=[NSMutableData dataWithBytes:(uint8_t[]){26,(uint8_t)json.length} length:2];[d appendData:json];return d;
}
int main(void){@autoreleasepool{
    for(NSString *phase in @[@"idle",@"stopping",@"uncertain"]){assert(TIOCaptionInputAllowed(phase,NO,NO));assert(!TIOCaptionInputAllowed(phase,YES,NO));assert(!TIOCaptionInputAllowed(phase,NO,YES));}
    for(NSString *phase in @[@"starting",@"ready",@"unknown"])assert(!TIOCaptionInputAllowed(phase,NO,NO));
    NSDictionary *preview=@{@"sid":@"official",@"scope":@"temporary",@"force":@NO,@"config":@{@"is_display":@YES}},*stop=@{@"sid":@"official",@"reason_code":@10};
    NSMutableArray *sent=[NSMutableArray new];TIOSubtitleTrial *t=[TIOSubtitleTrial new];
    NSDictionary *differentStop=@{@"sid":@"different-official-id",@"reason_code":@10,@"text":@""};
    NSDictionary *derived=TIOSubtitleStopContract(differentStop,@"official");assert([derived[@"sid"] isEqual:@"official"]);assert([differentStop[@"sid"] isEqual:@"different-official-id"]);
    assert(!TIOSubtitleStopContract(@{@"sid":@"x",@"reason_code":@11,@"text":@""},@"official"));
    assert(!TIOSubtitleStopContract(@{@"sid":@"x",@"reason_code":@10,@"text":@"private"},@"official"));
    assert(!TIOSubtitleStopContract(@{@"sid":@"x",@"reason_code":@10,@"text":@"",@"force":@YES},@"official"));
    t.send=^BOOL(NSUInteger type,NSDictionary *j){[sent addObject:@{@"type":@(type),@"json":j}];assert(([@[@3,@5,@7] containsObject:@(type)]));return YES;};
    assert(![t nextAt:1]);assert(![t startWithPreview:@{} stop:stop now:1]);assert(![t startWithPreview:preview stop:@{@"sid":@"wrong"} now:1]);
    assert([t startWithPreview:preview stop:stop now:10]);assert(![t.sid isEqual:@"official"]);assert(![t startWithPreview:preview stop:stop now:11]);assert(![t nextAt:11]);
    [t receive:@{@"type":@8,@"json":@{@"sid":@"wrong",@"code":@1}} now:11];assert([t.phase isEqual:@"starting"]);
    [t receive:@{@"type":@8,@"json":@{@"sid":t.sid,@"code":@1}} now:12];assert([t.phase isEqual:@"ready"]);
    assert([t nextAt:13]);assert(![t nextAt:14]);assert([t nextAt:16]);assert([t nextAt:19]);assert(![t nextAt:25]);assert(sent.count==4);
    for(NSDictionary *e in sent){NSData *p=TIOSubtitlePacket([e[@"type"] unsignedIntegerValue],e[@"json"]);NSDictionary *decoded=TIOSubtitleEnvelope(p);assert([decoded[@"json"] isEqual:e[@"json"]]);}
    assert([sent[1][@"json"][@"mode"] isEqual:@3]);assert([sent[1][@"json"][@"status"] isEqual:@0]);
    [t tick:249];assert([t.phase isEqual:@"ready"]);[t tick:250];assert([t.phase isEqual:@"stopping"]);assert([sent.lastObject[@"type"] isEqual:@3]);assert([sent.lastObject[@"json"][@"reason_code"] isEqual:@10]);
    [t tick:258];assert([t.phase isEqual:@"uncertain"]);assert(![t startWithPreview:preview stop:stop now:259]);
    // Audio type4 with binary payload and no JSON must not be silently ignored.
    uint8_t audio[]={8,1,16,4,34,3,0xff,0,0x80};NSDictionary *ae=TIOSubtitleEnvelope([NSData dataWithBytes:audio length:sizeof(audio)]);assert([ae[@"type"] isEqual:@4]&&[ae[@"binaryBytes"] isEqual:@3]);
    t.phase=@"idle";assert([t startWithPreview:preview stop:stop now:300]);[t receive:ae now:301];assert(t.audioPackets==1&&[t.phase isEqual:@"stopping"]);NSUInteger count=sent.count;[t receive:ae now:302];assert(sent.count==count&&t.audioPackets==2);
    uint8_t malformed[]={8,1,16,4,34,127};assert(!TIOSubtitleEnvelope([NSData dataWithBytes:malformed length:sizeof(malformed)]));assert(!TIOSubtitlePacket(1,@{}));
    t.phase=@"idle";assert([t startWithPreview:preview stop:stop now:400]);[t tick:410];assert([t.phase isEqual:@"stopping"]);
    // New caption mode must not relax navigation limits, steal a SID or permit oversized text.
    t.phase=@"idle";assert([t startLiveCaptionWithPreview:preview stop:stop now:500]);assert(t.liveCaption);
    assert(![t sendNavigationText:@"before ack" now:501]);
    [t receive:@{@"type":@8,@"json":@{@"sid":t.sid,@"code":@1}} now:501];
    assert([t sendNavigationText:@"hello" now:502]);assert(![t sendNavigationText:@"too fast" now:502.1]);
    assert([t sendNavigationText:@"world" now:502.5]);
    assert(![t sendNavigationText:[@"中" stringByPaddingToLength:129 withString:@"中" startingAtIndex:0] now:503]);
    [t tick:800];assert([t.phase isEqual:@"ready"]);
    [t tick:1700];assert([t.phase isEqual:@"stopping"]);
    t.phase=@"idle";assert([t startNavigationWithPreview:preview stop:stop now:1800]);assert(!t.liveCaption);
    [t receive:@{@"type":@8,@"json":@{@"sid":t.sid,@"code":@1}} now:1801];
    assert([t sendNavigationText:@"nav" now:1802]);assert(![t sendNavigationText:@"nav2" now:1802.5]);
    [t tick:2040];assert([t.phase isEqual:@"stopping"]);
    // An interruption (inactive) keeps a live-caption session and its packets; the background ends it. The developer test and
    // navigation still stop and stay silent as soon as the app is inactive; the exit always goes out.
    TIOSubtitleTrial *c=[TIOSubtitleTrial new];c.send=t.send;assert(!TIOSubtitleOutlastsInterruption(c));
    assert([c startLiveCaptionWithPreview:preview stop:stop now:3000]);[c receive:@{@"type":@8,@"json":@{@"sid":c.sid,@"code":@1}} now:3001];
    assert(TIOSubtitleOutlastsInterruption(c));assert(TIOSubtitleMaySend(5,c,NO,NO));assert(TIOSubtitleMaySend(5,c,YES,NO));assert(!TIOSubtitleMaySend(5,c,NO,YES));assert(TIOSubtitleMaySend(3,c,NO,YES));
    [c stop:@"background" now:3002];assert([c.phase isEqual:@"stopping"]);assert(TIOSubtitleOutlastsInterruption(c));   // stopping is still active: the exit is not cut short
    c.phase=@"idle";assert(!TIOSubtitleOutlastsInterruption(c));assert(!TIOSubtitleMaySend(5,c,NO,NO));   // a finished live caption no longer counts
    for(int nav=0;nav<2;nav++){TIOSubtitleTrial *d=[TIOSubtitleTrial new];d.send=t.send;assert(nav?[d startNavigationWithPreview:preview stop:stop now:3100]:[d startWithPreview:preview stop:stop now:3100]);
        assert(d.active&&!TIOSubtitleOutlastsInterruption(d));assert(!TIOSubtitleMaySend(5,d,NO,NO));assert(!TIOSubtitleMaySend(7,d,NO,NO));assert(TIOSubtitleMaySend(5,d,YES,NO));assert(TIOSubtitleMaySend(3,d,NO,NO));}
    // The reader takes a sequence (field 5, key 0x28) and a mode (field 6, key 0x30), once each, as 32-bit numbers, and says the same as without.
    NSData *ack=Wire(8,JSONField(@{@"sid":@"s",@"code":@1}));NSDictionary *plain=TIOSubtitleEnvelope(ack);
    assert([plain isEqual:(@{@"type":@8,@"json":@{@"sid":@"s",@"code":@1},@"binaryBytes":@0})]);
    for(NSData *d in @[WITH(ack,0x28,7),WITH(ack,0x30,2),WITH(ack,0x28,7,0x30,2),WITH(ack,0x28,0,0x30,0),WITH(ack,0x28,0xff,0xff,0xff,0xff,0x0f),WITH(ack,0x30,0xff,0xff,0xff,0xff,0x0f)])assert([TIOSubtitleEnvelope(d) isEqual:plain]);
    // 5 or 6 twice; as bytes; above 32 bits; cut off; a field 7; a field 4 longer than the message.
    for(NSData *d in @[WITH(ack,0x28,7,0x28,7),WITH(ack,0x30,2,0x30,2),WITH(ack,0x2a,1,7),WITH(ack,0x32,1,2),WITH(ack,0x28,0x80,0x80,0x80,0x80,0x10),WITH(ack,0x30,0x80,0x80,0x80,0x80,0x10),WITH(ack,0x28),WITH(ack,0x28,0x80),WITH(ack,0x38,1),WITH(ack,0x22,5,1)])assert(!TIOSubtitleEnvelope(d));
    // A session gets ready on an answer that carries them.
    TIOSubtitleTrial *f=[TIOSubtitleTrial new];f.send=t.send;assert([f startWithPreview:preview stop:stop now:4000]);
    [f receive:TIOSubtitleEnvelope(WITH(Wire(8,JSONField(@{@"sid":f.sid,@"code":@1})),0x28,7,0x30,2)) now:4001];assert([f.phase isEqual:@"ready"]);
    // Audio is type 4 or 0x0e, with bytes and no JSON: it ends the session and is counted. 0x17 and 0x1a, which a session of
    // 1.0.7.22 sends as well, and 0x05 and 0x24 don't.
    const uint8_t sound[]={0x22,3,0xff,0,0x80};NSTimeInterval at=5000;
    for(NSNumber *type in @[@4,@0x0e,@0x05,@0x17,@0x1a,@0x24]){
        BOOL audio=type.intValue==4||type.intValue==0x0e;NSDictionary *e=TIOSubtitleEnvelope(Wire(type.unsignedIntegerValue,[NSData dataWithBytes:sound length:sizeof sound]));
        assert([e[@"type"] isEqual:type]&&[e[@"binaryBytes"] isEqual:@3]&&[e[@"json"] isEqual:@{}]);assert(TIOCaptionIsAudio(e)==audio);
        TIOSubtitleTrial *a=[TIOSubtitleTrial new];a.send=t.send;assert([a startLiveCaptionWithPreview:preview stop:stop now:at]);
        NSUInteger before=sent.count;[a receive:e now:at+1];
        assert([a.phase isEqual:audio?@"stopping":@"starting"]&&a.audioPackets==(audio?1:0)&&sent.count==before+(audio?1:0));
        if(audio)assert([sent.lastObject[@"type"] isEqual:@3]);
        at+=10;
    }
    // Only the numbers 1 and 2 are a yes.
    for(NSArray *pair in @[@[@1,@YES],@[@2,@YES],@[@0,@NO],@[@3,@NO],@[@65,@NO],@[@YES,@NO],@[@"1",@NO],@[NSNull.null,@NO]]){
        id code=pair[0];BOOL yes=[pair[1] boolValue];
        TIOSubtitleTrial *a=[TIOSubtitleTrial new];a.send=t.send;assert([a startWithPreview:preview stop:stop now:at]);
        [a receive:@{@"type":@8,@"json":@{@"sid":a.sid,@"code":code}} now:at+1];assert([a.phase isEqual:yes?@"ready":@"stopping"]);at+=10;
    }
    // What we send, written out, so that a change in CaptionWire.h is a change here as well.
    assert([TIOCaptionTextBody(@"s",@"hello") isEqual:(@{@"sid":@"s",@"mode":@3,@"status":@0,@"content":@{@"source_transcript":@"hello"}})]);
    assert([TIOCaptionExitBody(@"s") isEqual:(@{@"sid":@"s",@"reason_code":@10,@"text":@""})]);
    // RayNeo's exit is read in the form we send, whatever that form is; a missing or other value is not an exit.
    assert([TIOSubtitleStopContract(TIOCaptionExitBody(@"x"),@"s") isEqual:TIOCaptionExitBody(@"s")]);
    for(NSDictionary *other in @[@{@"sid":@"x",@"reason_code":@10},@{@"sid":@"x",@"text":@""},@{@"reason_code":@10,@"text":@""},@{@"sid":@"",@"reason_code":@10,@"text":@""},
        @{@"sid":@1,@"reason_code":@10,@"text":@""},@{@"sid":@"x",@"reason_code":@"10",@"text":@""},@{@"sid":@"x",@"reason_code":@YES,@"text":@""},@{@"sid":@"x",@"reason_code":@10,@"text":NSNull.null}])
        assert(!TIOSubtitleStopContract(other,@"s"));
    // RayNeo's side: what takes the lens, what is only a question. Types above 127 are two bytes, and the tutorial's need no sid.
    const uint8_t braces[]={26,2,'{','}'};NSData *empty=[NSData dataWithBytes:braces length:sizeof braces];
    TIOCaptionFrame (^kind)(NSUInteger,BOOL)=^TIOCaptionFrame(NSUInteger type,BOOL inbound){
        NSDictionary *e=TIOSubtitleEnvelope(Wire(type,empty));assert([e[@"type"] isEqual:@(type)]);return TIOCaptionFrameKind(e,inbound);};
    const uint8_t tutorial[]={8,1,16,0xA3,1,26,2,'{','}'};assert([Wire(0xA3,empty) isEqual:[NSData dataWithBytes:tutorial length:sizeof tutorial]]);
    for(int inbound=0;inbound<2;inbound++){
        assert(kind(0xA3,inbound)==TIOCaptionFrameTutorial&&kind(0xA4,inbound)==TIOCaptionFrameTutorial);
        assert(kind(0xA1,inbound)==TIOCaptionFrameQuiet&&kind(0xA2,inbound)==TIOCaptionFrameQuiet);
        assert(kind(1,inbound)==(inbound?TIOCaptionFrameSession:TIOCaptionFrameOther)&&kind(2,inbound)==(inbound?TIOCaptionFrameSession:TIOCaptionFrameOther));
        for(NSNumber *type in @[@3,@4,@5,@7,@8,@0x0e,@0x1a,@0xA0,@0xA5])assert(kind(type.unsignedIntegerValue,inbound)==TIOCaptionFrameOther);
    }
    assert(TIOCaptionFrameKind(TIOSubtitleEnvelope(Wire(2,JSONField(@{@"sid":@"s",@"code":@65}))),YES)==TIOCaptionFrameSession);
    NSLog(@"PASS subtitle HUD: original guards plus isolated live caption 0.5s/384bytes/20min; mock only.");
}return 0;}
