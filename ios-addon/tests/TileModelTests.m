#import "MenuLayout.h"
#include "tile_models.h"
#include <assert.h>
#include <string.h>

static const TIOTileGlasses *const Glasses[]={
    NULL, &TIOTileGlassesV1, &TIOTileGlassesV2, &TIOTileGlassesV3
};
static const unsigned Items[]={0,13,14,6}, Stock[]={0,7,8,0};
static const uint8_t DefaultTiles[TIO_TILE_OURS]={0,1,2,3,4,5};
static const uint8_t ReversedTiles[TIO_TILE_OURS]={5,4,3,2,1,0};
static const uint16_t ReversedHide[]={0,0x180,0x300,0x003};

static void ModelsAndExclusivity(void){
    assert(!TIOTileModelFor(0) && !TIOTileModelFor(4));
    for(unsigned a=1;a<=3;a++){
        const TIOTileModel *model=TIOTileModelFor(a);
        assert(model && model->version==a && model->items==Items[a] && model->stock==Stock[a]);
        TIOTileCommand query={.request=11,.client=12,.op=TIO_TILE_QUERY};
        TIOTileReply reply={.request=11,.client=12,.token=13,.op=TIO_TILE_QUERY,.count=Items[a]};
        uint8_t queryWire[TIO_TILE_WIRE], replyWire[TIO_TILE_WIRE];
        assert(model->encode(&query,queryWire));
        assert(Glasses[a]->write(&reply,replyWire));
        for(unsigned b=1;b<=3;b++){
            const TIOTileGlasses *g=Glasses[b];
            void *state=g->make();
            uint8_t answer[TIO_TILE_WIRE];
            assert(state);
            assert(g->answer(state,queryWire,sizeof queryWire,answer,1000,13)==(a==b));
            g->destroy(state);
            assert(TIOTileModelOfReply(replyWire,sizeof replyWire,NULL)==model);
            assert(TIOTileModelFor(b)->decode(replyWire,sizeof replyWire,NULL)==(a==b));
        }
    }
}

// Enumerate independently of the wire rank codec, in lexicographic order.
static bool NextPermutation(uint8_t tiles[TIO_TILE_OURS]){
    int i=TIO_TILE_OURS-2;
    while(i>=0 && tiles[i]>tiles[i+1])i--;
    if(i<0)return false;
    int j=TIO_TILE_OURS-1;
    while(tiles[j]<tiles[i])j--;
    uint8_t temp=tiles[i]; tiles[i]=tiles[j]; tiles[j]=temp;
    for(int l=i+1,r=TIO_TILE_OURS-1;l<r;l++,r--){
        temp=tiles[l]; tiles[l]=tiles[r]; tiles[r]=temp;
    }
    return true;
}

static void RoundTrips(void){
    for(unsigned v=1;v<=3;v++){
        const TIOTileModel *model=TIOTileModelFor(v);
        uint8_t tiles[TIO_TILE_OURS], decoded[TIO_TILE_OURS];
        uint16_t rank,hide;
        unsigned hiddenOut,permutations=0;
        memcpy(tiles,DefaultTiles,sizeof tiles);
        do{
            for(unsigned hidden=0;hidden<32;hidden++){
                assert(model->to_wire(tiles,hidden,&rank,&hide));
                assert(rank==permutations); /* independent lexicographic index */
                assert(model->from_wire(rank,hide,decoded,&hiddenOut));
                assert(!memcmp(decoded,tiles,sizeof tiles) && hiddenOut==hidden);
            }
            permutations++;
        }while(NextPermutation(tiles));
        assert(permutations==720);
        assert(!model->to_wire(DefaultTiles,0x20,&rank,&hide));
        assert(!model->to_wire(DefaultTiles,0x40,&rank,&hide));
        const uint8_t repeated[TIO_TILE_OURS]={0,1,2,3,4,4}, outOfRange[TIO_TILE_OURS]={0,1,2,3,4,6};
        assert(!model->to_wire(repeated,0,&rank,&hide));
        assert(!model->to_wire(outOfRange,0,&rank,&hide));
        assert(!model->from_wire(720,0,decoded,&hiddenOut));
        assert(model->to_wire(ReversedTiles,0x03,&rank,&hide) && rank==719 && hide==ReversedHide[v]);
        const uint8_t cycle[]={1,2,3,4,5,0}, other[]={2,0,1,3,4,5};
        const uint16_t shifted[]={0,0x80,0x100,0x01};
        assert(model->to_wire(cycle,1,&rank,&hide) && rank==153 && hide==shifted[v]);
        assert(model->to_wire(other,0,&rank,&hide) && rank==240 && hide==0);
    }
}

static void Pictures(void){
    for(unsigned id=0;id<=12;id++)assert(TIOTilePicture(1,id)==id);
    assert(TIOTilePicture(1,13)==255);
    for(unsigned id=0;id<=3;id++)assert(TIOTilePicture(2,id)==id);
    assert(TIOTilePicture(2,4)==255);
    for(unsigned id=5;id<=13;id++)assert(TIOTilePicture(2,id)==id-1);
    assert(TIOTilePicture(2,14)==255);
    for(unsigned id=0;id<=5;id++)assert(TIOTilePicture(3,id)==id+7);
    assert(TIOTilePicture(3,6)==255);
    assert(TIOTilePicture(0,0)==255 && TIOTilePicture(4,0)==255);
}

static TIOTileReply Deliver(TIOTileLayoutLink *link,NSArray<NSData *> *answers,const TIOTileModel *model){
    assert(link.busy && answers.count==1);
    NSData *wire=answers[0];
    TIOTileReply reply;
    assert(model->decode(wire.bytes,wire.length,&reply));
    NSDictionary *event=@{@"eventType":@"messageReceived",@"message":@{
        @"businessId":@15,@"deviceId":@"peer",@"payload":wire
    }};
    assert([link consume:event]);
    assert(!link.busy);
    return reply;
}

static void LinkRoundTrip(unsigned version){
    const TIOTileModel *model=TIOTileModelFor(version);
    const TIOTileGlasses *g=Glasses[version];
    void *state=g->make();
    assert(state);
    NSMutableArray<NSData *> *frames=[NSMutableArray new], *answers=[NSMutableArray new];
    __block uint32_t now=1000;
    TIOTileLayoutLink *link=[[TIOTileLayoutLink alloc]initWithPeer:^{return @"peer";}
        allowed:^BOOL{return YES;} clock:^{return now/1000.0;} send:^BOOL(NSData *frame){
            [frames addObject:frame];
            uint8_t answer[TIO_TILE_WIRE];
            if(g->answer(state,frame.bytes,frame.length,answer,now,42)){
                [answers addObject:[NSData dataWithBytes:answer length:sizeof answer]];
            }
            return YES;
        }];

    NSArray<NSNumber *> *defaults=@[@0,@1,@2,@3,@4,@5], *reversed=@[@5,@4,@3,@2,@1,@0];
    [link query:nil];
    assert(frames.count==3);
    Deliver(link,answers,model);
    assert(link.model==version && [link.tiles isEqual:defaults] && link.hidden==0 && link.stockCount==Stock[version]);

    [frames removeAllObjects];
    [answers removeAllObjects];
    now+=1000;
    [link saveTiles:reversed hidden:0x03 done:nil];
    assert(frames.count==1);
    TIOTileCommand set;
    assert(g->read(frames[0].bytes,frames[0].length,&set) && set.op==TIO_TILE_SET);
    TIOTileReply reply=Deliver(link,answers,model);
    assert(reply.result==TIO_TILE_OK && reply.generation==1 && reply.count==Items[version]-2);
    assert(g->generation(state)==1 && [link.tiles isEqual:reversed] && link.hidden==0x03);

    g->reboot(state);
    [frames removeAllObjects];
    [answers removeAllObjects];
    now+=1000;
    [link query:nil];
    assert(frames.count==3);
    reply=Deliver(link,answers,model);
    assert(reply.result==TIO_TILE_OK && reply.generation==1 && g->generation(state)==1);
    assert([link.tiles isEqual:reversed] && link.hidden==0x03);

    // A non-self-inverse SET, observed from the glasses' stored config rather than the phone decoder.
    [frames removeAllObjects];
    [answers removeAllObjects];
    [link saveTiles:@[@1,@2,@3,@4,@5,@0] hidden:1 done:nil];
    assert(frames.count==1);
    reply=Deliver(link,answers,model);
    const uint8_t expected[][14]={{0},{0,1,2,3,4,5,6,8,9,10,11,12},
        {0,1,2,3,4,5,6,7,9,10,11,12,13},{1,2,3,4,5}};
    const unsigned counts[]={0,12,13,5};
    uint8_t ids[14];
    assert(reply.result==TIO_TILE_OK && reply.rank==153 && reply.count==counts[version]);
    assert(g->visible(state,ids,sizeof ids)==counts[version]);
    assert(!memcmp(ids,expected[version],counts[version]));
    g->destroy(state);
}

static void SilentDrop(void){
    void *state=TIOTileGlassesV3.make();
    assert(state);
    TIOTileCommand query={.request=11,.client=12,.op=TIO_TILE_QUERY};
    for(unsigned v=1;v<=2;v++){
        uint8_t wire[TIO_TILE_WIRE], answer[TIO_TILE_WIRE];
        assert(TIOTileModelFor(v)->encode(&query,wire));
        assert(!TIOTileGlassesV3.answer(state,wire,sizeof wire,answer,1000,42));
        assert(TIOTileGlassesV3.generation(state)==0);
    }
    TIOTileGlassesV3.destroy(state);
}

int main(void){
    @autoreleasepool{
        ModelsAndExclusivity();
        RoundTrips();
        Pictures();
        for(unsigned v=1;v<=3;v++)LinkRoundTrip(v);
        SilentDrop();
        NSLog(@"PASS tile models: 69120 ranked round trips, non-self-inverse orders and stored visible ids, exclusive codecs, picture mappings, link saves and reboot, silent drop");
    }
    return 0;
}
