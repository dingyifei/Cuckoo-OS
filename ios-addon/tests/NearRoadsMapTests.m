// near_roads.c on real streets: the two public OpenStreetMap extracts in tests/maps. Their way node ids say which places
// are intersections; the model only gets the lines, so the ids are an independent answer.
#import <Foundation/Foundation.h>
#include "near_roads.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
static double Bearing(NRPoint a,NRPoint b){double d=atan2(b.x-a.x,b.y-a.y)*180/M_PI;return d<0?d+360:d;}
static double Gap(double a,double b){return fabs(remainder(a-b,360));}
static BOOL Yes(id v){return [v isKindOfClass:NSString.class]&&[v length]&&![v isEqual:@"no"];}
static uint8_t Rank(NSString *h){
    if([@[@"motorway",@"trunk",@"motorway_link",@"trunk_link"] containsObject:h])return 0;
    if([h hasPrefix:@"primary"])return 1;if([h hasPrefix:@"secondary"])return 2;if([h hasPrefix:@"tertiary"])return 3;
    return [@[@"residential",@"unclassified",@"living_street"] containsObject:h]?4:5;
}
static void City(NSString *directory,NSString *name){
    NSDictionary *j=[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:[directory stringByAppendingPathComponent:[name stringByAppendingString:@".json"]]] options:0 error:nil];
    double lon0=[j[@"meta"][@"origin"][0] doubleValue],lat0=[j[@"meta"][@"origin"][1] doubleValue];
    NSMutableData *points=[NSMutableData new],*roads=[NSMutableData new];NSMutableArray<NSArray *> *nodes=[NSMutableArray new];NSMutableDictionary *names=[NSMutableDictionary new];
    for(NSDictionary *f in j[@"geojson"][@"features"]){
        NSDictionary *p=f[@"properties"];NSString *h=p[@"highway"],*title=p[@"name"];NSArray *line=f[@"geometry"][@"coordinates"];
        if(![p[@"kind"] isEqual:@"road"]||!h.length||[@[@"construction",@"proposed",@"corridor"] containsObject:h]||[p[@"area"] isEqual:@"yes"]||![f[@"geometry"][@"type"] isEqual:@"LineString"])continue;
        assert([p[@"nodes"] count]==line.count&&line.count>=2);
        NRRoad r={.first=(uint32_t)(points.length/sizeof(NRPoint)),.count=(uint32_t)line.count,.cls=Rank(h),.layer=(int8_t)[p[@"layer"] intValue]};
        if(title.length){if(!names[title])names[title]=@(names.count+1);r.name=[names[title] unsignedIntValue];}
        if(r.cls==5&&!([h isEqual:@"pedestrian"]&&title.length))r.flags|=NR_MINOR;
        if([h hasPrefix:@"motorway"])r.flags|=NR_BARRED;if(Yes(p[@"bridge"]))r.flags|=NR_BRIDGE;if(Yes(p[@"tunnel"]))r.flags|=NR_TUNNEL;
        for(NSArray *q in line){NRPoint xy={([q[0] doubleValue]-lon0)*111319.49*cos(lat0*M_PI/180),([q[1] doubleValue]-lat0)*111319.49};[points appendBytes:&xy length:sizeof xy];}
        [roads appendBytes:&r length:sizeof r];[nodes addObject:p[@"nodes"]];
    }
    NRMap map={points.bytes,roads.bytes,(uint32_t)(points.length/sizeof(NRPoint)),(uint32_t)(roads.length/sizeof(NRRoad)),0};assert(nr_map_ok(&map)&&map.road_count>500);
    // Which neighbours each node has along streets that count, and where it is.
    NSMutableDictionary<NSNumber *,NSMutableDictionary *> *ways=[NSMutableDictionary new];NSMutableDictionary *place=[NSMutableDictionary new];
    for(uint32_t i=0;i<map.road_count;i++){const NRRoad *r=&map.roads[i];if(r->flags&(NR_MINOR|NR_BARRED))continue;
        for(uint32_t k=0;k<r->count;k++){NSNumber *n=nodes[i][k];NRPoint here=map.points[r->first+k];place[n]=[NSValue valueWithBytes:&here objCType:@encode(NRPoint)];if(!ways[n])ways[n]=[NSMutableDictionary new];
            if(k)ways[n][nodes[i][k-1]]=@(Bearing(here,map.points[r->first+k-1]));if(k+1<r->count)ways[n][nodes[i][k+1]]=@(Bearing(here,map.points[r->first+k+1]));}}
    NSUInteger tries=0,found=0,seen=0,real=0;
    for(uint32_t i=0;i<map.road_count;i++){const NRRoad *r=&map.roads[i];if(r->flags&(NR_MINOR|NR_BARRED))continue;
        for(uint32_t k=0;k<r->count;k++)for(int side=-1;side<=1;side+=2){
            if((side<0&&!k)||(side>0&&k+1==r->count))continue;
            NSArray *arms=ways[nodes[i][k]].allValues;BOOL plain=arms.count>=3;for(NSUInteger a=0;a<arms.count;a++)for(NSUInteger b=0;b<a;b++)if(Gap([arms[a] doubleValue],[arms[b] doubleValue])<40)plain=NO;if(!plain)continue;
            // 20 m before it on the straight piece that leads there.
            NRPoint to=map.points[r->first+k],from=map.points[r->first+(side<0?k-1:k+1)];double length=hypot(to.x-from.x,to.y-from.y);if(length<15)continue;double t=fmin(1,20/length);
            NRTrack track={0};NRView v;NRFix fix={{to.x+(from.x-to.x)*t,to.y+(from.y-to.y)*t},5,Bearing(from,to)};assert(nr_look(&map,&track,&fix,&v));if(v.road!=i)continue;
            tries++;for(unsigned q=0;q<v.count;q++)if(hypot(v.next[q].at.x-to.x,v.next[q].at.y-to.y)<=4){found++;break;}
            for(unsigned q=0;q<v.count;q++){seen++;BOOL any=NO;
                for(NSNumber *n in place){NRPoint at;[place[n] getValue:&at size:sizeof at];if(hypot(v.next[q].at.x-at.x,v.next[q].at.y-at.y)<=5&&ways[n].count>=3){any=YES;break;}}real+=any;}
        }}
    printf("near-roads-map %s: %lu roads, %lu approaches, %lu intersections found; %lu reported, %lu of them real\n",name.UTF8String,(unsigned long)map.road_count,(unsigned long)tries,(unsigned long)found,(unsigned long)seen,(unsigned long)real);
    assert(tries>=80&&found*100>=tries*98&&real*100>=seen*98);
}
int main(int argc,char **argv){@autoreleasepool{assert(argc==2);NSString *d=@(argv[1]);City(d,@"hongkong");City(d,@"shenzhen");puts("near-roads-map: PASS");}return 0;}
