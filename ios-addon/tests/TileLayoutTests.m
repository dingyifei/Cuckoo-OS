#import "MenuLayout.h"
#import "TIOLanguage.h"
#include "tile_models.h"
#include <assert.h>
#include <string.h>

enum {All=TIO_TILE_VERSIONS};   // questions in one round, the newest version first
#define At(version) (All-(version))   // where that version's question is in a round

static NSDictionary *WireEvent(NSData *wire,NSString *peer){
    return @{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":peer,@"payload":wire}};
}

static NSData *ReplyWire(const TIOTileGlasses *g,TIOTileReply reply){
    uint8_t wire[TIO_TILE_WIRE];
    assert(g->write(&reply,wire));
    return [NSData dataWithBytes:wire length:sizeof wire];
}

static NSDictionary *Event(const TIOTileGlasses *g,TIOTileReply reply,NSString *peer){
    return WireEvent(ReplyWire(g,reply),peer);
}

static void LegacyV1(void){
    const TIOTileGlasses *g=&TIOTileGlassesV1;
    __block NSString *peer=@"one";
    __block BOOL allowed=YES;
    __block double now=100;
    __block NSData *wire=nil;
    __block NSUInteger sends=0,done=0;
    TIOTileLayoutLink *link=[[TIOTileLayoutLink alloc]initWithPeer:^{return peer;}
        allowed:^BOOL{return allowed;} clock:^{return now;} send:^BOOL(NSData *d){wire=d;sends++;return YES;}];
    assert(!link.ready&&!link.busy&&!link.tiles);
    [link query:^{done++;}];
    assert(link.busy&&sends==All);
    TIOTileCommand q;
    assert(g->read(wire.bytes,wire.length,&q)&&q.op==TIO_TILE_QUERY);
    TIOTileReply a={.request=q.request,.client=q.client,.token=99,.generation=UINT32_MAX,.op=TIO_TILE_QUERY,.count=13};
    assert(TIOTileLayoutIsReply(Event(g,a,peer))&&TIOMenuLayoutIsReply(Event(g,a,peer)));
    a.request++;
    assert([link consume:Event(g,a,peer)]&&link.busy&&done==0);
    a.request--;
    assert([link consume:Event(g,a,@"two")]&&link.busy);
    assert([link consume:Event(g,a,peer)]&&!link.busy&&done==1&&link.ready&&link.tiles.count==6);

    NSArray<NSNumber *> *tiles=@[@5,@4,@3,@2,@1,@0];
    [link saveTiles:tiles hidden:0x1f done:^{done++;}];
    assert(link.busy&&!link.ready&&sends==All+1);
    assert(g->read(wire.bytes,wire.length,&q)&&q.op==TIO_TILE_SET&&q.rank==719&&q.hide==0xf80&&q.generation==UINT32_MAX);
    a=(TIOTileReply){.request=q.request,.client=q.client,.generation=1,.op=TIO_TILE_SET,.count=8,.rank=719,.hide=0xf80};
    assert([link consume:Event(g,a,peer)]&&!link.busy&&done==2&&[link.tiles isEqual:tiles]&&link.hidden==0x1f&&!link.ready);

    // A SET consumes its grant, even after a successful ACK: another read is explicit.
    [link saveTiles:tiles hidden:0 done:^{done++;}];
    assert(sends==All+1&&done==3&&!link.busy);
    [link query:^{done++;}];
    assert(g->read(wire.bytes,wire.length,&q));
    a=(TIOTileReply){.request=q.request,.client=q.client,.token=7,.op=TIO_TILE_QUERY,.count=13};
    [link consume:Event(g,a,peer)];
    assert(link.ready);
    now+=111;
    assert(!link.ready);
    [link saveTiles:tiles hidden:0 done:nil];
    assert(!link.busy&&sends==2*All+1);
    [link query:nil];
    assert(link.busy);
    [link cancel];
    a.request=q.request;
    [link consume:Event(g,a,peer)];
    assert(!link.busy&&!link.ready);
    [link query:nil];
    peer=@"two";
    assert(!link.ready);
    [link cancel];
    allowed=NO;
    NSUInteger previous=sends;
    [link query:nil];
    assert(sends==previous&&!link.busy);
    allowed=YES;
    [link query:nil];
    assert(g->read(wire.bytes,wire.length,&q));
    a=(TIOTileReply){.request=q.request,.client=q.client,.op=TIO_TILE_QUERY,.count=13,.result=TIO_TILE_UNAVAILABLE};
    [link consume:Event(g,a,peer)];
    assert(!link.busy&&!link.ready);
}

static unsigned Nibble(uint8_t c){
    if(c>='0'&&c<='9')return c-'0';
    assert(c>='a'&&c<='f');
    return c-'a'+10;
}

static void Unpack(NSData *wire,uint8_t raw[32]){
    assert(wire.length==TIO_TILE_WIRE);
    const uint8_t *bytes=wire.bytes;
    for(unsigned i=0;i<32;i++)raw[i]=(Nibble(bytes[10+2*i])<<4)|Nibble(bytes[11+2*i]);
}

static uint32_t TestCRC(const uint8_t *bytes,size_t length){
    uint32_t crc=UINT32_MAX;
    for(size_t i=0;i<length;i++){
        crc^=bytes[i];
        for(unsigned bit=0;bit<8;bit++){
            bool low=crc&1u;
            crc>>=1;
            if(low)crc^=0xedb88320u;
        }
    }
    return crc^UINT32_MAX;
}

static void ReplyRecognition(void){
    TIOTileReply a={.request=11,.client=12,.token=13,.op=TIO_TILE_QUERY,.count=13};
    assert(TIOTileLayoutIsReply(Event(&TIOTileGlassesV1,a,@"one")));
    a.count=14;
    assert(TIOTileLayoutIsReply(Event(&TIOTileGlassesV2,a,@"one")));
    a.count=7;
    assert(TIOTileLayoutIsReply(Event(&TIOTileGlassesV4,a,@"one")));
    a.count=6;
    NSMutableData *unknown=[ReplyWire(&TIOTileGlassesV3,a) mutableCopy];
    assert(TIOTileLayoutIsReply(WireEvent(unknown,@"one")));
    uint8_t raw[32];
    Unpack(unknown,raw);
    uint32_t originalCRC=TestCRC(raw,28);
    for(unsigned i=0;i<4;i++)assert(raw[28+i]==(uint8_t)(originalCRC>>(8*i)));
    raw[4]=All+1;   // a version this phone does not know
    uint32_t crc=TestCRC(raw,28);
    for(unsigned i=0;i<4;i++)raw[28+i]=(uint8_t)(crc>>(8*i));
    static const char hex[]="0123456789abcdef";
    uint8_t *bytes=unknown.mutableBytes;
    for(unsigned i=0;i<32;i++){
        bytes[10+2*i]=hex[raw[i]>>4];
        bytes[11+2*i]=hex[raw[i]&15];
    }
    assert(!TIOTileLayoutIsReply(WireEvent(unknown,@"one")));
}

static void ProbesAndSaves(void){
    __block NSString *peer=@"one";
    NSMutableArray<NSData *> *frames=[NSMutableArray new];
    TIOTileLayoutLink *link=[[TIOTileLayoutLink alloc]initWithPeer:^{return peer;}
        allowed:^BOOL{return YES;} clock:^{return 100.0;} send:^BOOL(NSData *d){[frames addObject:d];return YES;}];
    [link query:nil];
    assert(frames.count==All);
    const TIOTileGlasses *const glasses[]={&TIOTileGlassesV4,&TIOTileGlassesV3,&TIOTileGlassesV2,&TIOTileGlassesV1};
    TIOTileCommand queries[All];
    uint8_t raw[All][32];
    for(unsigned i=0;i<All;i++){
        NSData *frame=frames[i];
        Unpack(frame,raw[i]);
        assert(raw[i][4]==All-i);
        assert(!memcmp(frame.bytes,frames[0].bytes,10));
        assert(!memcmp(raw[i],raw[0],4)&&!memcmp(raw[i]+5,raw[0]+5,23));
        assert(glasses[i]->read(frame.bytes,frame.length,&queries[i])&&queries[i].op==TIO_TILE_QUERY);
        assert(queries[i].request==queries[0].request&&queries[i].client==queries[0].client);
    }

    NSArray<NSNumber *> *defaults=@[@0,@1,@2,@3,@4,@5], *reversed=@[@5,@4,@3,@2,@1,@0];
    TIOTileReply a={.request=queries[0].request,.client=queries[0].client,.token=99,.op=TIO_TILE_QUERY,.count=6};
    assert([link consume:Event(&TIOTileGlassesV3,a,peer)]);
    assert(link.model==3&&link.stockCount==0&&[link.tiles isEqual:defaults]&&link.hidden==0&&link.ready);

    [frames removeAllObjects];
    [link saveTiles:reversed hidden:0x20 done:nil];
    assert(frames.count==0&&[link.note isEqual:TIOText(@"tmg4.tiles.invalid")]);
    [link saveTiles:@[@5,@4,@3,@2,@1,@1] hidden:0 done:nil];
    assert(frames.count==0&&[link.note isEqual:TIOText(@"tmg4.tiles.invalid")]);

    [link saveTiles:reversed hidden:0x03 done:nil];
    assert(frames.count==1);
    TIOTileCommand set;
    assert(TIOTileGlassesV3.read(frames[0].bytes,frames[0].length,&set));
    assert(set.op==TIO_TILE_SET&&set.rank==719&&set.hide==0x03&&set.token==a.token);
    TIOTileReply wrong={.request=set.request,.client=set.client,.generation=1,.op=set.op,.count=12,.rank=719,.hide=0x300};
    assert([link consume:Event(&TIOTileGlassesV2,wrong,peer)]);
    assert(!link.busy&&link.model==3&&[link.tiles isEqual:defaults]&&link.hidden==0);
    assert([link.note isEqual:TIOText(@"tmg4.tiles.uncertain")]);

    [frames removeAllObjects];
    [link query:nil];
    assert(frames.count==All&&TIOTileGlassesV2.read(frames[At(2)].bytes,frames[At(2)].length,&queries[At(2)]));
    a=(TIOTileReply){.request=queries[At(2)].request,.client=queries[At(2)].client,.token=7,.op=TIO_TILE_QUERY,.count=14};
    assert([link consume:Event(&TIOTileGlassesV2,a,peer)]);
    assert(link.model==2&&link.stockCount==8);
    peer=@"two";
    assert(link.model==0&&!link.tiles);
}

static TIOTileCommand ReadCommand(const TIOTileGlasses *g,NSData *wire,uint8_t op){
    TIOTileCommand q;
    assert(g->read(wire.bytes,wire.length,&q)&&q.op==op);
    return q;
}

static NSArray<NSNumber *> *Reversed(NSUInteger n){NSMutableArray *a=[NSMutableArray new];while(n)[a addObject:@(--n)];return a;}

// The tuner's version: seven tiles. A save goes out once and only in the version that answered, whatever the order is.
static void SavesInTheAnsweredVersion(void){
    const TIOTileGlasses *const glasses[]={&TIOTileGlassesV1,&TIOTileGlassesV2,&TIOTileGlassesV3,&TIOTileGlassesV4};
    for(unsigned version=1;version<=All;version++){
        const TIOTileGlasses *g=glasses[version-1];
        NSUInteger ours=version==4?7:6;
        void *state=g->make();
        assert(state);
        NSMutableArray<NSData *> *frames=[NSMutableArray new];
        __block __weak TIOTileLayoutLink *weak=nil;
        TIOTileLayoutLink *link=[[TIOTileLayoutLink alloc]initWithPeer:^{return @"one";}
            allowed:^BOOL{return YES;} clock:^{return 100.0;} send:^BOOL(NSData *d){
                [frames addObject:d];
                uint8_t answer[TIO_TILE_WIRE];
                if(g->answer(state,d.bytes,d.length,answer,1000,42))[weak consume:WireEvent([NSData dataWithBytes:answer length:sizeof answer],@"one")];
                return YES;
            }];
        weak=link;
        [link query:nil];
        assert(link.ready&&link.model==version&&link.tiles.count==ours&&frames.count==At(version)+1);
        [frames removeAllObjects];
        [link saveTiles:Reversed(13-ours) hidden:0 done:nil];   // the order of the other kind: six for seven, seven for six
        [link saveTiles:Reversed(ours) hidden:1u<<(ours-1) done:nil];   // Camera cannot be hidden
        assert(frames.count==0&&link.ready&&[link.note isEqual:TIOText(@"tmg4.tiles.invalid")]);
        [link saveTiles:Reversed(ours) hidden:0x11 done:nil];   // Display, and Tuner in version 4
        uint8_t raw[32];
        assert(frames.count==1);
        Unpack(frames[0],raw);
        assert(raw[4]==version&&raw[5]==TIO_TILE_SET);
        assert([link.tiles isEqual:Reversed(ours)]&&link.hidden==0x11&&g->generation(state)==1&&[link.note isEqual:TIOText(@"tmg4.tiles.saved")]);
        g->destroy(state);
    }
}

// The glasses get the tuner, then go back to firmware without it: each time the older order is dropped, not reused.
static void TunerComesAndGoes(void){
    NSMutableArray<NSData *> *frames=[NSMutableArray new];
    TIOTileLayoutLink *link=[[TIOTileLayoutLink alloc]initWithPeer:^{return @"one";}
        allowed:^BOOL{return YES;} clock:^{return 100.0;} send:^BOOL(NSData *d){[frames addObject:d];return YES;}];
    const TIOTileGlasses *const glasses[]={&TIOTileGlassesV3,&TIOTileGlassesV4,&TIOTileGlassesV3};
    for(unsigned i=0;i<3;i++){
        unsigned version=i==1?4:3,ours=i==1?7:6;
        for(unsigned ok=0;ok<=1;ok++){   // first that the menu was not opened yet, then the order
            [frames removeAllObjects];
            [link query:nil];
            TIOTileCommand q=ReadCommand(glasses[i],frames[At(version)],TIO_TILE_QUERY);
            TIOTileReply a={.request=q.request,.client=q.client,.token=ok?9:0,.op=q.op,.count=ours,.result=ok?TIO_TILE_OK:TIO_TILE_UNAVAILABLE};
            assert([link consume:Event(glasses[i],a,@"one")]&&link.model==version&&link.tiles.count==(ok?ours:0)&&link.ready==ok);
        }
    }
}

static void SynchronousAnswer(const TIOTileGlasses *g,uint8_t itemCount,NSUInteger expectedSends){
    // Arm ownership before send: a synchronous answer must stop the rest of the probe.
    __block __weak TIOTileLayoutLink *weak=nil;
    __block NSUInteger sends=0,done=0;
    TIOTileLayoutLink *sync=[[TIOTileLayoutLink alloc]initWithPeer:^{return @"sync";}
        allowed:^BOOL{return YES;} clock:^{return 100.0;} send:^BOOL(NSData *d){
            sends++;
            TIOTileCommand q;
            if(g->read(d.bytes,d.length,&q)){
                TIOTileReply a={.request=q.request,.client=q.client,.token=9,.op=TIO_TILE_QUERY,.count=itemCount};
                [weak consume:Event(g,a,@"sync")];
            }
            return YES;
        }];
    weak=sync;
    [sync query:^{done++;}];
    assert(sends==expectedSends&&done==1&&sync.ready&&!sync.busy);
}

static void EarlyCompletion(void){
    SynchronousAnswer(&TIOTileGlassesV1,13,4);
    SynchronousAnswer(&TIOTileGlassesV3,6,2);
    SynchronousAnswer(&TIOTileGlassesV4,7,1);

    __block NSUInteger sends=0,done=0;
    TIOTileLayoutLink *failure=[[TIOTileLayoutLink alloc]initWithPeer:^{return @"failure";}
        allowed:^BOOL{return YES;} clock:^{return 100.0;} send:^BOOL(NSData *d){(void)d;sends++;return NO;}];
    [failure query:^{done++;}];
    assert(sends==1&&done==1&&!failure.busy&&failure.model==0);
    assert([failure.note isEqual:TIOText(@"tmg4.tiles.uncertain")]);
}

static TIOTileLayoutLink *CaptureFrames(NSMutableArray<NSData *> *frames){
    return [[TIOTileLayoutLink alloc]initWithPeer:^{return @"one";}
        allowed:^BOOL{return YES;} clock:^{return 100.0;}
        send:^BOOL(NSData *d){[frames addObject:d];return YES;}];
}

static TIOTileReply V3Read(TIOTileLayoutLink *link,NSMutableArray<NSData *> *frames){
    NSUInteger before=frames.count;
    [link query:nil];
    assert(link.busy&&frames.count==before+All);
    TIOTileCommand q=ReadCommand(&TIOTileGlassesV3,frames[before+At(3)],TIO_TILE_QUERY);
    return (TIOTileReply){.request=q.request,.client=q.client,.token=99,.generation=41,.op=q.op,.count=6};
}

static void ReplyResults(void){
    const TIOTileGlasses *g=&TIOTileGlassesV3;
    NSMutableArray<NSData *> *frames=[NSMutableArray new];
    TIOTileLayoutLink *link=CaptureFrames(frames);
    TIOTileReply a=V3Read(link,frames);
    assert([link consume:Event(g,a,@"one")]&&link.ready);
    NSArray<NSNumber *> *original=link.tiles;
    assert(original.count==6&&link.hidden==0);

    const struct {uint8_t result; NSString *__unsafe_unretained key;} cases[]={
        {TIO_TILE_UNAVAILABLE,@"tmg4.tiles.unavailable"},
        {TIO_TILE_STORAGE,@"tmg4.tiles.storage"},
        {TIO_TILE_BLOCKED,@"tmg4.tiles.blocked"},
        {TIO_TILE_SESSION,@"tmg4.tiles.expired"},
    };
    for(unsigned i=0;i<sizeof cases/sizeof cases[0];i++){
        a=V3Read(link,frames);
        // Each error is a valid v3 reply whose layout differs from the displayed one.
        a.result=cases[i].result;
        a.token=0;
        a.rank=719;
        a.hide=0x01;
        a.count=5;
        assert([link consume:Event(g,a,@"one")]);
        assert(!link.busy&&!link.ready&&[link.note isEqual:TIOText(cases[i].key)]);
        assert([link.tiles isEqual:original]&&link.hidden==0);
    }
}

// TMG26 was read, an update follows, and TMG27 first answers that its menu has not been opened.
static void ErrorInAnotherModel(void){
    NSMutableArray<NSData *> *frames=[NSMutableArray new];
    __block BOOL sends=YES,allowed=YES;
    __block NSString *peer=@"one";
    TIOTileLayoutLink *link=[[TIOTileLayoutLink alloc]initWithPeer:^{return peer;}
        allowed:^BOOL{return allowed;} clock:^{return 100.0;} send:^BOOL(NSData *d){if(sends)[frames addObject:d];return sends;}];
    assert(!link.answered);
    [link query:nil];
    assert(!link.answered&&frames.count==All);
    TIOTileCommand q=ReadCommand(&TIOTileGlassesV2,frames[At(2)],TIO_TILE_QUERY);
    TIOTileReply a={.request=q.request,.client=q.client,.token=7,.op=q.op,.count=13,.rank=719,.hide=0x100};
    assert([link consume:Event(&TIOTileGlassesV2,a,@"one")]);
    assert(link.answered&&link.model==2&&link.tiles.count==6&&link.hidden==0x01);

    [link query:nil];
    assert(!link.answered&&link.model==2&&link.tiles.count==6); // asked again: the order stays, the question is open
    q=ReadCommand(&TIOTileGlassesV3,frames[All+At(3)],TIO_TILE_QUERY);
    a=(TIOTileReply){.request=q.request,.client=q.client,.op=q.op,.count=6,.result=TIO_TILE_UNAVAILABLE};
    assert([link consume:Event(&TIOTileGlassesV3,a,@"one")]&&!link.busy);
    assert(link.answered&&link.model==3&&!link.tiles&&link.hidden==0&&!link.ready);

    // A good read, then a question that cannot be sent, or may not be asked: the model stays, answered does not.
    a=V3Read(link,frames);
    assert([link consume:Event(&TIOTileGlassesV3,a,@"one")]&&link.answered&&link.tiles.count==6);
    sends=NO;
    [link query:nil];
    assert(!link.busy&&!link.answered&&link.model==3&&link.tiles.count==6);
    sends=YES;
    a=V3Read(link,frames);
    assert([link consume:Event(&TIOTileGlassesV3,a,@"one")]&&link.answered);
    allowed=NO;
    [link query:nil];
    assert(!link.busy&&!link.answered&&link.model==3);
    allowed=YES;
    a=V3Read(link,frames);
    assert([link consume:Event(&TIOTileGlassesV3,a,@"one")]&&link.answered);
    peer=@"two";
    assert(!link.answered);   // other glasses
    peer=@"one";
    [link cancel];
    assert(!link.answered&&link.model==0&&!link.tiles);
}

static void ReplyCorrelationAndSetACK(void){
    const TIOTileGlasses *g=&TIOTileGlassesV3;
    NSMutableArray<NSData *> *frames=[NSMutableArray new];
    TIOTileLayoutLink *link=CaptureFrames(frames);
    NSArray<NSNumber *> *original=@[@0,@1,@2,@3,@4,@5], *target=@[@5,@4,@3,@2,@1,@0];
    TIOTileReply a=V3Read(link,frames), wrong=a;
    wrong.client=(a.client==1)?2:1;
    assert([link consume:Event(g,wrong,@"one")]&&link.busy&&!link.tiles&&!link.ready);
    wrong=a;
    wrong.op=TIO_TILE_SET;
    wrong.token=0; // An OK SET reply must have zero token.
    assert([link consume:Event(g,wrong,@"one")]&&link.busy&&!link.tiles&&!link.ready);

    for(unsigned field=0;field<3;field++){
        // Each save needs a fresh grant, including after a rejected ACK.
        if(field)a=V3Read(link,frames);
        assert([link consume:Event(g,a,@"one")]&&link.ready&&[link.tiles isEqual:original]);
        NSUInteger before=frames.count;
        [link saveTiles:target hidden:0x03 done:nil];
        assert(link.busy&&frames.count==before+1);
        TIOTileCommand q=ReadCommand(g,frames.lastObject,TIO_TILE_SET);
        assert(q.rank==719&&q.hide==0x03&&q.token==a.token&&q.generation==41);
        TIOTileReply ack={.request=q.request,.client=q.client,.generation=42,.rank=719,
                          .hide=0x03,.op=q.op,.count=4};
        if(field==0)ack.rank=718;
        if(field==1){ack.hide=0x01;ack.count=5;}
        if(field==2)ack.generation++;
        assert([link consume:Event(g,ack,@"one")]);
        assert(!link.busy&&!link.ready&&[link.note isEqual:TIOText(@"tmg4.tiles.uncertain")]);
        assert([link.tiles isEqual:original]&&link.hidden==0);
    }
}

static void ShiftedHideGenerations(void){
    const TIOTileGlasses *g=&TIOTileGlassesV2;
    NSMutableArray<NSData *> *frames=[NSMutableArray new];
    TIOTileLayoutLink *link=CaptureFrames(frames);
    NSArray<NSNumber *> *original=@[@0,@1,@2,@3,@4,@5], *changed=@[@5,@4,@3,@2,@1,@0];
    for(unsigned change=0;change<=1;change++){
        NSUInteger before=frames.count;
        [link query:nil];
        assert(link.busy&&frames.count==before+All);
        TIOTileCommand q=ReadCommand(g,frames[before+At(2)],TIO_TILE_QUERY);
        TIOTileReply a={.request=q.request,.client=q.client,.token=90+change,.generation=17,
                        .op=q.op,.count=13,.hide=0x100};
        assert([link consume:Event(g,a,@"one")]&&link.ready&&link.model==2);
        assert([link.tiles isEqual:original]&&link.hidden==0x01);

        NSArray<NSNumber *> *target=change?changed:original;
        [link saveTiles:target hidden:0x01 done:nil];
        assert(link.busy&&frames.count==before+All+1);
        q=ReadCommand(g,frames.lastObject,TIO_TILE_SET);
        assert(q.token==a.token&&q.generation==17&&q.rank==(change?719:0)&&q.hide==0x100);
        a=(TIOTileReply){.request=q.request,.client=q.client,.generation=17+change,.rank=q.rank,
                         .hide=0x100,.op=q.op,.count=13};
        assert([link consume:Event(g,a,@"one")]);
        assert(!link.busy&&!link.ready&&[link.note isEqual:TIOText(@"tmg4.tiles.saved")]);
        assert([link.tiles isEqual:target]&&link.hidden==0x01);
    }
}

static void PeerResetAndNumberGuard(void){
    const TIOTileGlasses *g=&TIOTileGlassesV3;
    __block NSString *peer=@"one";
    __block NSUInteger sends=0,failOn=0,done=0;
    __block NSData *first=nil;
    __block __weak TIOTileLayoutLink *weak=nil;
    TIOTileLayoutLink *link=[[TIOTileLayoutLink alloc]initWithPeer:^{return peer;}
        allowed:^BOOL{return YES;} clock:^{return 100.0;} send:^BOOL(NSData *d){
            sends++;
            if(sends==All-2)first=d;
            if(sends==failOn){
                // The new transaction already owns this peer, but must not show the old layout.
                TIOTileLayoutLink *inFlight=weak;
                assert(inFlight.busy&&inFlight.model==0&&!inFlight.tiles&&inFlight.hidden==0);
                return NO;
            }
            return YES;
        }];
    weak=link;
    [link query:nil];
    assert(sends==All);
    TIOTileCommand q=ReadCommand(g,first,TIO_TILE_QUERY);
    TIOTileReply a={.request=q.request,.client=q.client,.token=99,.op=q.op,.count=5,.hide=0x01};
    assert([link consume:Event(g,a,peer)]&&link.model==3&&link.tiles.count==6&&link.ready);

    [link saveTiles:@[@256,@1,@2,@3,@4,@5] hidden:0x01 done:^{done++;}];
    assert(sends==All&&done==1&&!link.busy&&link.ready&&[link.note isEqual:TIOText(@"tmg4.tiles.invalid")]);

    peer=@"two";
    failOn=All+2;
    [link query:^{done++;}];
    assert(sends==All+2&&done==2&&!link.busy&&!link.ready);
    assert(link.model==0&&!link.tiles&&link.hidden==0&&[link.note isEqual:TIOText(@"tmg4.tiles.uncertain")]);
}

static void ProbeStopsOnGateOrPeerChange(void){
    for(unsigned changePeer=0;changePeer<=1;changePeer++){
        __block NSString *peer=@"one";
        __block BOOL allowed=YES;
        __block NSUInteger sends=0,done=0;
        TIOTileLayoutLink *link=[[TIOTileLayoutLink alloc]initWithPeer:^{return peer;}
            allowed:^BOOL{return allowed;} clock:^{return 100.0;} send:^BOOL(NSData *d){
                (void)d;
                if(++sends==1){
                    if(changePeer)peer=@"two";
                    else allowed=NO;
                }
                return YES;
            }];
        [link query:^{done++;}];
        assert(sends==1&&done==1&&!link.busy&&!link.ready);
        assert([link.note isEqual:TIOText(@"tmg4.tiles.canceled")]);
    }
}

static void DisplayOnlyRead(void){
    const TIOTileGlasses *g=&TIOTileGlassesV3;
    NSMutableArray<NSData *> *frames=[NSMutableArray new];
    TIOTileLayoutLink *link=CaptureFrames(frames);
    __block NSUInteger normalDone=0,skipDone=0,displayDone=0;
    [link query:^{normalDone++;}];
    assert(link.busy&&frames.count==All);
    TIOTileCommand q=ReadCommand(g,frames[At(3)],TIO_TILE_QUERY);
    [link queryForDisplay:^{skipDone++;}];
    assert(link.busy&&frames.count==All&&skipDone==1&&normalDone==0);
    TIOTileReply a={.request=q.request,.client=q.client,.token=99,.op=q.op,.count=6};
    assert([link consume:Event(g,a,@"one")]&&!link.busy&&normalDone==1&&link.ready);

    [link queryForDisplay:^{displayDone++;}];
    assert(link.busy&&frames.count==2*All&&displayDone==0);
    q=ReadCommand(g,frames[All+At(3)],TIO_TILE_QUERY);
    a=(TIOTileReply){.request=q.request,.client=q.client,.token=100,.op=q.op,
                     .count=5,.rank=719,.hide=0x01};
    NSArray<NSNumber *> *displayed=@[@5,@4,@3,@2,@1,@0];
    assert([link consume:Event(g,a,@"one")]&&!link.busy&&displayDone==1);
    assert(link.model==3&&[link.tiles isEqual:displayed]&&link.hidden==0x01&&!link.ready);
    [link saveTiles:displayed hidden:0x01 done:^{displayDone++;}];
    assert(frames.count==2*All&&displayDone==2&&!link.busy&&[link.note isEqual:TIOText(@"tmg4.tiles.expired")]);

    [link queryForDisplay:^{displayDone++;}];
    assert(link.busy&&frames.count==3*All);
    q=ReadCommand(g,frames[2*All+At(3)],TIO_TILE_QUERY);
    a.request=q.request;
    a.client=q.client;
    [link cancel];
    assert(displayDone==3&&!link.busy&&link.model==0&&!link.tiles&&link.hidden==0);
    assert([link consume:Event(g,a,@"one")]&&displayDone==3&&!link.busy&&!link.ready);
    assert(link.model==0&&!link.tiles&&link.hidden==0&&[link.note isEqual:TIOText(@"tmg4.tiles.canceled")]);
}

// Glasses that lose the first `lose` frames, on the real clock and run loop.
static void Spin(double seconds){CFRunLoopRunInMode(kCFRunLoopDefaultMode,seconds,false);}
static TIOTileLayoutLink *LossyLink(const TIOTileGlasses *g,void *state,NSMutableArray<NSData *> *frames,NSUInteger lose,NSMutableArray<NSDictionary *> *late){
    __block __weak TIOTileLayoutLink *weak=nil;
    double(^clock)(void)=^{return NSProcessInfo.processInfo.systemUptime;};
    TIOTileLayoutLink *link=[[TIOTileLayoutLink alloc]initWithPeer:^{return @"one";} allowed:^BOOL{return YES;} clock:clock send:^BOOL(NSData *d){
        [frames addObject:d];
        uint8_t wire[TIO_TILE_WIRE];
        if(frames.count<=lose&&!late)return YES;   // the question is lost
        if(!g->answer(state,d.bytes,d.length,wire,(uint32_t)(clock()*1000),(uint32_t)(40+frames.count)))return YES;
        NSDictionary *event=WireEvent([NSData dataWithBytes:wire length:sizeof wire],@"one");
        if(frames.count<=lose){[late addObject:event];return YES;}   // the answer is late
        dispatch_async(dispatch_get_main_queue(),^{[weak consume:event];});
        return YES;
    }];
    weak=link;
    return link;
}
static unsigned Version(NSData *frame){uint8_t raw[32];Unpack(frame,raw);return raw[4];}

static void LostQuestions(void){
    const TIOTileGlasses *const glasses[]={&TIOTileGlassesV1,&TIOTileGlassesV2,&TIOTileGlassesV3,&TIOTileGlassesV4};
    const uint8_t saved[TIO_TILE_OURS_MAX]={2,0,1,3,4,5,6};
    NSArray<NSNumber *> *savedTiles=@[@2,@0,@1,@3,@4,@5];
    NSMutableArray<TIOTileLayoutLink *> *links=[NSMutableArray new];
    NSMutableArray<NSMutableArray<NSData *> *> *sent=[NSMutableArray new];
    void *state[All],*lateState=TIOTileGlassesV2.make(),*quietState=TIOTileGlassesV3.make();
    for(unsigned i=0;i<All;i++){
        state[i]=glasses[i]->make();
        assert(state[i]&&glasses[i]->preset(state[i],saved,0x02));
        [sent addObject:[NSMutableArray new]];
        [links addObject:LossyLink(glasses[i],state[i],sent[i],All,nil)];
        [links[i] query:nil];
    }
    // Answers to the first round that arrive after the second round has started.
    NSMutableArray<NSData *> *lateFrames=[NSMutableArray new];
    NSMutableArray<NSDictionary *> *late=[NSMutableArray new];
    TIOTileLayoutLink *lateLink=LossyLink(&TIOTileGlassesV2,lateState,lateFrames,All,late);
    [lateLink query:nil];
    // Glasses that stop answering after one good read, and a read cancelled in the second round.
    assert(TIOTileGlassesV3.preset(quietState,saved,0x02));
    NSMutableArray<NSData *> *quietFrames=[NSMutableArray new],*cancelFrames=[NSMutableArray new],*setFrames=[NSMutableArray new];
    TIOTileLayoutLink *quiet=LossyLink(&TIOTileGlassesV3,quietState,quietFrames,NSUIntegerMax,nil);
    TIOTileLayoutLink *cancelled=LossyLink(&TIOTileGlassesV3,quietState,cancelFrames,NSUIntegerMax,nil);
    __block NSUInteger quietDone=0,cancelDone=0,setDone=0;
    [quiet query:nil];
    uint8_t good[TIO_TILE_WIRE];
    assert(TIOTileGlassesV3.answer(quietState,quietFrames[At(3)].bytes,quietFrames[At(3)].length,good,1000,7));
    assert([quiet consume:WireEvent([NSData dataWithBytes:good length:sizeof good],@"one")]&&quiet.ready&&quiet.model==3&&[quiet.tiles isEqual:savedTiles]);
    [quietFrames removeAllObjects];
    [quiet query:^{quietDone++;}];
    [cancelled query:^{cancelDone++;}];
    // A lost SET: asked once, never again.
    TIOTileLayoutLink *set=CaptureFrames(setFrames);
    TIOTileReply a=V3Read(set,setFrames);
    assert([set consume:Event(&TIOTileGlassesV3,a,@"one")]&&set.ready);
    [set saveTiles:savedTiles hidden:0x02 done:^{setDone++;}];
    assert(setFrames.count==All+1);

    Spin(1.0);
    assert(quietFrames.count==All&&lateFrames.count==All);
    Spin(0.8);
    assert(quietFrames.count==All+1&&cancelFrames.count==All+1&&lateFrames.count==All+1&&late.count==1);
    assert([lateLink consume:late[0]]&&lateLink.busy&&!lateLink.ready);
    [cancelled cancel];
    Spin(6.4);

    for(unsigned i=0;i<All;i++){
        unsigned version=i+1;
        NSMutableArray<NSData *> *frames=sent[i];
        assert(frames.count==All+(All+1-version));
        for(NSUInteger k=0;k<frames.count;k++)assert(Version(frames[k])==All-k%All);
        TIOTileCommand first=ReadCommand(glasses[i],frames[At(version)],TIO_TILE_QUERY),second=ReadCommand(glasses[i],frames.lastObject,TIO_TILE_QUERY);
        assert(first.request!=second.request&&first.client==second.client);
        assert(links[i].ready&&links[i].model==version&&[links[i].tiles isEqual:version==4?[savedTiles arrayByAddingObject:@6]:savedTiles]&&links[i].hidden==0x02);
    }
    // The grant is the newest one: the late link can save.
    assert(lateLink.ready&&lateLink.model==2);
    NSUInteger before=lateFrames.count;
    [lateLink saveTiles:savedTiles hidden:0x02 done:nil];
    Spin(0.2);
    assert(lateFrames.count==before+1&&[lateLink.note isEqual:TIOText(@"tmg4.tiles.saved")]&&TIOTileGlassesV2.generation(lateState)==1);

    // Silence: no version, no tiles, no grant, and a save sends nothing.
    assert(quietDone==1&&!quiet.busy&&!quiet.ready&&quiet.model==0&&quiet.stockCount==0&&!quiet.tiles&&quiet.hidden==0);
    assert([quiet.note isEqual:TIOText(@"tmg4.tiles.noAnswer")]);
    assert(quietFrames.count==2*All);
    [quiet saveTiles:@[@0,@1,@2,@3,@4,@5] hidden:0 done:nil];
    assert(quietFrames.count==2*All);
    for(NSData *frame in quietFrames){uint8_t raw[32];Unpack(frame,raw);assert(raw[5]==TIO_TILE_QUERY);}
    assert(TIOTileGlassesV3.generation(quietState)==1);
    assert(cancelDone==1&&cancelFrames.count==All+1&&!cancelled.ready&&[cancelled.note isEqual:TIOText(@"tmg4.tiles.canceled")]);
    assert(setDone==1&&setFrames.count==All+1&&!set.busy&&!set.ready&&[set.note isEqual:TIOText(@"tmg4.tiles.uncertain")]);
    for(unsigned i=0;i<All;i++)glasses[i]->destroy(state[i]);
    TIOTileGlassesV2.destroy(lateState);TIOTileGlassesV3.destroy(quietState);
}

/* An unsaved edit on the page: a tap on Read from glasses replaces it, the page's own read keeps it and says so. */
static void ReadsAndEdits(void){
    NSString *loaded=TIOText(@"tmg4.tiles.loaded"),*kept=TIOText(@"tmg4.tiles.kept"),*saved=TIOText(@"tmg4.tiles.saved");
    assert(![kept isEqual:loaded]&&![kept isEqual:@"tmg4.tiles.kept"]);
    assert(TIOTileReadShowsGlasses(YES,YES,2,2)&&TIOTileReadShowsGlasses(YES,NO,2,2));
    assert(!TIOTileReadShowsGlasses(NO,YES,2,2)&&TIOTileReadShowsGlasses(NO,NO,2,2)&&TIOTileReadShowsGlasses(NO,YES,2,3));
    assert([TIOTileReadNote(loaded,YES) isEqual:kept]&&[TIOTileReadNote(loaded,NO) isEqual:loaded]);
    assert([TIOTileReadNote(saved,YES) isEqual:saved]&&!TIOTileReadNote(nil,YES));   /* a later result keeps its own words */
}
int main(void){
    @autoreleasepool{
        LegacyV1();
        ReplyRecognition();
        ProbesAndSaves();
        SavesInTheAnsweredVersion();
        TunerComesAndGoes();
        EarlyCompletion();
        ReplyResults();
        ErrorInAnotherModel();
        ReplyCorrelationAndSetACK();
        ShiftedHideGenerations();
        PeerResetAndNumberGuard();
        ProbeStopsOnGateOrPeerChange();
        DisplayOnlyRead();
        LostQuestions();
        ReadsAndEdits();
        NSLog(@"PASS tile phone: reply results; an error in another model drops the older order; whether the last question was answered; client/op correlation; rank/hide/generation ACKs; unchanged and changed shifted-hide saves; peer reset, cancel, per-send gate/peer and number guard; display-only read, busy skip and stale reply; lost questions asked once more one at a time, silence leaves no version and no save, a lost SET is not repeated; legacy and versioned probes; a save only in the version that answered; the order dropped when the tuner comes or goes");
    }
    return 0;
}
