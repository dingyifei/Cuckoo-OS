#import "MenuLayout.h"
#include "tile_models.h"
#include <assert.h>
#include <string.h>

static const TIOTileGlasses *const Glasses[]={
    NULL, &TIOTileGlassesV1, &TIOTileGlassesV2, &TIOTileGlassesV3, &TIOTileGlassesV4
};
enum {Versions=4};
static const unsigned Items[]={0,13,14,6,7}, Stock[]={0,7,8,0,0}, Ours[]={0,6,6,6,7}, Orders[]={0,720,720,720,5040};
static const uint8_t DefaultTiles[TIO_TILE_OURS_MAX]={0,1,2,3,4,5,6};
static const uint16_t ReversedHide[]={0,0x180,0x300,0x003,0x003};
static NSArray<NSNumber *> *Numbers(const uint8_t *tiles,unsigned n){NSMutableArray *a=[NSMutableArray new];for(unsigned i=0;i<n;i++)[a addObject:@(tiles[i])];return a;}

static void ModelsAndExclusivity(void){
    assert(!TIOTileModelFor(0) && !TIOTileModelFor(5));
    for(unsigned a=1;a<=Versions;a++){
        const TIOTileModel *model=TIOTileModelFor(a);
        assert(model && model->version==a && model->items==Items[a] && model->stock==Stock[a] && model->ours==Ours[a]);
        assert(TIOTileModelProbe[Versions-a]==model); /* the newest is asked first */
        TIOTileCommand query={.request=11,.client=12,.op=TIO_TILE_QUERY};
        TIOTileReply reply={.request=11,.client=12,.token=13,.op=TIO_TILE_QUERY,.count=Items[a]};
        uint8_t queryWire[TIO_TILE_WIRE], replyWire[TIO_TILE_WIRE];
        assert(model->encode(&query,queryWire));
        assert(Glasses[a]->write(&reply,replyWire));
        for(unsigned b=1;b<=Versions;b++){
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
static bool NextPermutation(uint8_t *tiles,int n){
    int i=n-2;
    while(i>=0 && tiles[i]>tiles[i+1])i--;
    if(i<0)return false;
    int j=n-1;
    while(tiles[j]<tiles[i])j--;
    uint8_t temp=tiles[i]; tiles[i]=tiles[j]; tiles[j]=temp;
    for(int l=i+1,r=n-1;l<r;l++,r--){
        temp=tiles[l]; tiles[l]=tiles[r]; tiles[r]=temp;
    }
    return true;
}

static void RoundTrips(void){
    for(unsigned v=1;v<=Versions;v++){
        const TIOTileModel *model=TIOTileModelFor(v);
        const unsigned ours=Ours[v], masks=1u<<(ours-1);
        uint8_t tiles[TIO_TILE_OURS_MAX], decoded[TIO_TILE_OURS_MAX], reversed[TIO_TILE_OURS_MAX];
        uint16_t rank,hide;
        unsigned hiddenOut,permutations=0;
        memcpy(tiles,DefaultTiles,sizeof tiles);
        do{
            for(unsigned hidden=0;hidden<masks;hidden++){
                assert(model->to_wire(tiles,hidden,&rank,&hide));
                assert(rank==permutations); /* independent lexicographic index */
                assert(model->from_wire(rank,hide,decoded,&hiddenOut));
                assert(!memcmp(decoded,tiles,ours) && hiddenOut==hidden);
            }
            permutations++;
        }while(NextPermutation(tiles,(int)ours));
        assert(permutations==Orders[v]);
        assert(!model->to_wire(DefaultTiles,masks,&rank,&hide)); /* Camera */
        assert(!model->to_wire(DefaultTiles,masks<<1,&rank,&hide));
        uint8_t repeated[TIO_TILE_OURS_MAX], outOfRange[TIO_TILE_OURS_MAX];
        memcpy(repeated,DefaultTiles,sizeof repeated);memcpy(outOfRange,DefaultTiles,sizeof outOfRange);
        repeated[ours-1]=(uint8_t)(ours-2);outOfRange[ours-1]=(uint8_t)ours;
        for(unsigned i=0;i<ours;i++)reversed[i]=(uint8_t)(ours-1-i);
        assert(!model->to_wire(repeated,0,&rank,&hide));
        assert(!model->to_wire(outOfRange,0,&rank,&hide));
        assert(!model->from_wire(Orders[v],0,decoded,&hiddenOut));
        assert(model->to_wire(reversed,0x03,&rank,&hide) && rank==Orders[v]-1 && hide==ReversedHide[v]);
        uint8_t cycle[TIO_TILE_OURS_MAX];
        for(unsigned i=0;i<ours;i++)cycle[i]=(uint8_t)((i+1)%ours);
        const uint8_t other[]={2,0,1,3,4,5,6};
        const uint16_t shifted[]={0,0x80,0x100,0x01,0x01};
        assert(model->to_wire(cycle,1,&rank,&hide) && rank==(ours==6?153:873) && hide==shifted[v]);
        assert(model->to_wire(other,0,&rank,&hide) && rank==(ours==6?240:1440) && hide==0);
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
    // Version 4: the tuner between the Focus timer and My Apps; the others keep their icons.
    const unsigned v4[]={7,8,9,10,16,11,12};
    for(unsigned id=0;id<7;id++)assert(TIOTilePicture(4,id)==v4[id]);
    assert(TIOTilePicture(4,7)==255);
    assert(TIOTilePicture(0,0)==255 && TIOTilePicture(5,0)==255);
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

    const unsigned ours=Ours[version];
    NSArray<NSNumber *> *defaults=Numbers(DefaultTiles,ours), *reversed=defaults.reverseObjectEnumerator.allObjects;
    [link query:nil];
    assert(frames.count==Versions);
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
    assert(frames.count==Versions);
    reply=Deliver(link,answers,model);
    assert(reply.result==TIO_TILE_OK && reply.generation==1 && g->generation(state)==1);
    assert([link.tiles isEqual:reversed] && link.hidden==0x03);

    // A non-self-inverse SET, observed from the glasses' stored config rather than the phone decoder.
    [frames removeAllObjects];
    [answers removeAllObjects];
    [link saveTiles:[[defaults subarrayWithRange:NSMakeRange(1,ours-1)] arrayByAddingObject:@0] hidden:1 done:nil];
    assert(frames.count==1);
    reply=Deliver(link,answers,model);
    const uint8_t expected[][14]={{0},{0,1,2,3,4,5,6,8,9,10,11,12},
        {0,1,2,3,4,5,6,7,9,10,11,12,13},{1,2,3,4,5},{1,2,3,4,5,6}};
    const unsigned counts[]={0,12,13,5,6};
    uint8_t ids[14];
    assert(reply.result==TIO_TILE_OK && reply.rank==(ours==6?153:873) && reply.count==counts[version]);
    assert(g->visible(state,ids,sizeof ids)==counts[version]);
    assert(!memcmp(ids,expected[version],counts[version]));
    g->destroy(state);
}

static void SilentDrop(void){
    for(unsigned own=3;own<=Versions;own++){
        const TIOTileGlasses *g=Glasses[own];
        void *state=g->make();
        assert(state);
        TIOTileCommand query={.request=11,.client=12,.op=TIO_TILE_QUERY};
        for(unsigned v=1;v<=Versions;v++)if(v!=own){
            uint8_t wire[TIO_TILE_WIRE], answer[TIO_TILE_WIRE];
            assert(TIOTileModelFor(v)->encode(&query,wire));
            assert(!g->answer(state,wire,sizeof wire,answer,1000,42));
            assert(g->generation(state)==0);
        }
        g->destroy(state);
    }
}

int main(void){
    @autoreleasepool{
        ModelsAndExclusivity();
        RoundTrips();
        Pictures();
        for(unsigned v=1;v<=Versions;v++)LinkRoundTrip(v);
        SilentDrop();
        NSLog(@"PASS tile models: 391680 ranked round trips, non-self-inverse orders and stored visible ids, exclusive codecs, picture mappings, link saves and reboot, silent drop");
    }
    return 0;
}
