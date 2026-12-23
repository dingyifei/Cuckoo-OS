#import "RoadMap.h"
#import "RoadTiles.h"
#import "TIOLanguage.h"
#include "nav_map.h"
#include "near_roads.h"
#include <assert.h>
#include <math.h>
#import <objc/runtime.h>
// The map without a route: -nearby: turns the tiles' lines into streets for near_roads.c and back into a few lines for the glasses. No network: the tile
// store is a stand-in. Arguments: tests/maps. Built with -DTIO_MAPKIT_ENABLED=1, once in each language.
static NSString *City,*Root;static NSMutableArray<NSURL *> *Asked;static NSMutableArray<NSURL *> *Folders;static NSData *Tile;
@interface NearMap:TIORoadMap @end
@interface TIORoadMap(Test)
- (void)installFeatures:(NSArray *)features bbox:(NSArray *)bbox;
@end
@implementation NearMap
- (NSString *)fixturePath:(NSString *)name{return City&&[name isEqual:@"hongkong"]?City:nil;}
- (TIORoadTileStore *)storeAt:(NSURL *)dir{
    [Folders addObject:dir];NSURL *here=[[NSURL fileURLWithPath:Root] URLByAppendingPathComponent:dir.lastPathComponent isDirectory:YES];
    return [[TIORoadTileStore alloc]initWithDirectory:here fetch:^(NSURL *url,void(^done)(NSData *)){[Asked addObject:url];
        done([url.path isEqual:@"/planet"]?[@"{\"tiles\":[\"https://tiles.openfreemap.org/planet/x/{z}/{x}/{y}.pbf\"]}" dataUsingEncoding:NSUTF8StringEncoding]:Tile);}];
}
@end
static NearMap *Map(void){NearMap *m=[[NearMap alloc]initWithWGS84ToMap:^NSArray *(double lat,double lon){return @[@(lat),@(lon)];}];m.enabled=YES;m.area=YES;return m;}
static const double Lat=37.78,Lon=-122.41;
static NSArray *At(double x,double y){return @[@(Lat+y/111319.49),@(Lon+x/(111319.49*cos(Lat*M_PI/180)))];}
static NSDictionary *Line(NSString *highway,NSString *name,BOOL label,double x,double y,double xx,double yy){
    NSArray *a=At(x,y),*b=At(xx,yy);NSMutableDictionary *p=[@{@"kind":@"road",@"highway":highway} mutableCopy];
    if(name)p[@"name"]=name;if(label)p[@"labelOnly"]=@YES;
    return @{@"properties":p,@"geometry":@{@"type":@"LineString",@"coordinates":@[@[a[1],a[0]],@[b[1],b[0]]]}};
}
// A street as OpenFreeMap has it: the line without a name, and the name on a line of its own over it.
static void Street(NSMutableArray *to,NSString *highway,NSString *name,double x,double y,double xx,double yy){[to addObject:Line(highway,nil,NO,x,y,xx,yy)];[to addObject:Line(highway,name,YES,x+.5,y+.5,xx+.5,yy+.5)];}
static NSArray *Box(void){NSArray *a=At(-700,-700),*b=At(700,700);return @[a[0],a[1],b[0],b[1]];}
static NSArray *Town(double elm){
    NSMutableArray *t=[NSMutableArray new];Street(t,@"residential",@"Main Street",-400,0,400,0);Street(t,@"residential",@"Oak Avenue",80,-300,80,300);Street(t,@"residential",@"Elm Street",elm,-300,elm,300);
    Street(t,@"residential",@"Side Street",-150,-300,-150,300);Street(t,@"primary",@"High Road",-400,200,400,200);[t addObject:Line(@"footway",nil,NO,40,-300,40,300)];return t;
}
static NSDictionary *Frame(NSArray *at,double heading,double speed){return @{@"tnrLocation":at,@"tnrLocationAt":@(NSProcessInfo.processInfo.systemUptime),@"nearAccuracy":@5,@"navHeading":@(heading),@"navSpeed":@(speed)};}
static unsigned u16(const uint8_t *p){return p[0]|(unsigned)p[1]<<8;}static uint32_t u32(const uint8_t *p){return u16(p)|(uint32_t)u16(p+2)<<16;}
static uint32_t Generation(NSDictionary *f){return u32([f[@"tnrScene"] bytes]);}
// How many of the map's points of a style lie within 2 m of x (or y) = c, in metres from where the scene was made; -1 of them all: any place.
static unsigned Drawn(NSDictionary *f,unsigned style,int axis,double c){
    NSData *d=f[@"tnrScene"];const uint8_t *b=d.bytes;unsigned paths=u16(b+6),n=0;NSUInteger at=16+8*paths;assert(tnr_body_valid(TNR_SCENE,b,d.length));
    for(unsigned i=0;i<paths;i++)for(unsigned k=0;k<u16(b+16+8*i);k++,at+=4)if(b[18+8*i]==style&&(axis<0||fabs((int16_t)u16(b+at+2*axis)/4.-c)<=2))n++;
    return n;
}
static NSArray *Caches(id self,SEL _cmd,NSSearchPathDirectory d,NSSearchPathDomainMask m){return @[[NSURL fileURLWithPath:Root isDirectory:YES]];}
static NSURL *PutIn(NSString *folder,NSString *name,double hours){
    NSFileManager *fm=NSFileManager.defaultManager;NSURL *dir=[[NSURL fileURLWithPath:Root] URLByAppendingPathComponent:[@"TurboIOPrivateAddon" stringByAppendingPathComponent:folder] isDirectory:YES],*u=[dir URLByAppendingPathComponent:name];
    assert([fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil]&&[@"x" writeToURL:u atomically:YES encoding:NSUTF8StringEncoding error:nil]&&[fm setAttributes:@{NSFileModificationDate:[NSDate dateWithTimeIntervalSinceNow:-hours*3600]} ofItemAtPath:u.path error:nil]);return u;
}
static NSURL *Put(NSString *name,double hours){return PutIn(@"RoadArea",name,hours);}
static BOOL There(NSURL *u){return [NSFileManager.defaultManager fileExistsAtPath:u.path];}
static void Spin(NSTimeInterval seconds){NSDate *until=[NSDate dateWithTimeIntervalSinceNow:seconds];while(until.timeIntervalSinceNow>0)CFRunLoopRunInMode(kCFRunLoopDefaultMode,until.timeIntervalSinceNow,false);}
int main(int argc,char **argv){@autoreleasepool{
    assert(argc==2);Asked=[NSMutableArray new];Folders=[NSMutableArray new];Root=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];assert([NSFileManager.defaultManager createDirectoryAtPath:Root withIntermediateDirectories:NO attributes:nil error:nil]);
    method_setImplementation(class_getInstanceMethod(NSFileManager.class,@selector(URLsForDirectory:inDomains:)),(IMP)Caches);
    BOOL zh=[TIOUILanguage() isEqual:TIOLangChinese];
    // Beside Main Street, walking east: Oak in 80 m, Elm after it, the footway between no intersection. Names come from their own lines, short as on the map.
    NearMap *m=Map();[m installFeatures:Town(170) bbox:Box()];NSDictionary *f=[m nearby:Frame(At(0,5),90,1.4)];
    NSString *(^said)(NSString *,NSString *)=^NSString *(NSString *full,NSString *brief){return zh?full:brief;};
    assert([f[@"nearState"] intValue]==NR_AHEAD&&[f[@"nearStreet"] isEqual:said(@"Main Street",@"Main St")]&&[f[@"nearCross"] isEqual:said(@"Oak Avenue",@"Oak Ave")]&&fabs([f[@"nearMetres"] doubleValue]-80)<1&&[f[@"nearWays"] intValue]==0x1011);
    assert([f[@"nearThen"] isEqual:said(@"Elm Street",@"Elm St")]&&fabs([f[@"nearThenMetres"] doubleValue]-170)<1&&!f[@"nearEnd"]);
    // The map: Main in style 0, Oak and Elm in 2, the large road in 5, and nothing else: not Side Street, not the footway, no route.
    assert(Drawn(f,0,-1,0)&&Drawn(f,0,-1,0)==Drawn(f,0,1,-5)&&Drawn(f,2,0,80)&&Drawn(f,2,0,170)&&Drawn(f,2,-1,0)==Drawn(f,2,0,80)+Drawn(f,2,0,170)&&Drawn(f,5,-1,0)&&Drawn(f,5,-1,0)==Drawn(f,5,1,195)&&!Drawn(f,6,-1,0));
    assert(u16((const uint8_t *)[f[@"tnrScene"] bytes]+4)==320&&!u16((const uint8_t *)[f[@"tnrScene2"] bytes]+10)&&tnr_body_valid(TNR_SCENE2,[f[@"tnrScene2"] bytes],[f[@"tnrScene2"] length]));
    const uint8_t *pose=[f[@"tnrPose"] bytes];assert(u32(pose)==Generation(f)&&abs((int16_t)u16(pose+4))<=2&&abs((int16_t)u16(pose+6)+20)<=2&&u16(pose+8)==90&&[f[@"tnrSpeed"] intValue]==6); // on the street, 5 m south of the fix
    // The narrowest width that still holds the second street met.
    for(int i=0;i<2;i++){NearMap *n=Map();[n installFeatures:Town(i?120:88) bbox:Box()];NSDictionary *g=[n nearby:Frame(At(0,5),90,1.4)];assert(u16((const uint8_t *)[g[@"tnrScene"] bytes]+4)==(i?250:180));}
    // The same streets: the same map, and only the position goes on. Past Oak the streets to draw are others: a new one, after two seconds at the earliest.
    uint32_t first=Generation(f);f=[m nearby:Frame(At(60,5),90,1.4)];assert(Generation(f)==first&&fabs([f[@"nearMetres"] doubleValue]-20)<1);
    f=[m nearby:Frame(At(90,5),90,1.4)];assert([f[@"nearCross"] isEqual:said(@"Elm Street",@"Elm St")]&&Generation(f)==first);[m setValue:@0 forKey:@"_sceneAt"];
    f=[m nearby:Frame(At(91,5),90,1.4)];assert(Generation(f)==first+1&&!Drawn(f,2,0,80-91)&&Drawn(f,2,0,170-91));
    // Standing, then the way is not known any more: the street stays, no intersection is claimed, no speed, and the map stays turned as it was.
    NearMap *still=Map();[still installFeatures:Town(170) bbox:Box()];f=[still nearby:Frame(At(0,5),-1,0)];assert([f[@"nearState"] intValue]==NR_ON_ROAD&&[f[@"nearStreet"] isEqual:said(@"Main Street",@"Main St")]&&!f[@"nearCross"]&&Drawn(f,0,-1,0)&&!Drawn(f,2,-1,0));
    // The end of the street is claimed only when the map is whole.
    NearMap *end=Map();NSMutableArray *dead=[NSMutableArray new];Street(dead,@"residential",@"Main Street",-400,0,90,0);[end installFeatures:dead bbox:Box()];
    f=[end nearby:Frame(At(0,5),90,1.4)];assert([f[@"nearState"] intValue]==NR_DEAD_END&&fabs([f[@"nearEnd"] doubleValue]-90)<1);
    end=Map();[end setValue:@YES forKey:@"_partial"];[end installFeatures:dead bbox:Box()];f=[end nearby:Frame(At(0,5),90,1.4)];assert([f[@"nearState"] intValue]==NR_CLEAR&&!f[@"nearEnd"]);
    // Away from any street, and a fix too poor to name one.
    f=[m nearby:Frame(At(-90,-100),90,1.4)];assert([f[@"nearState"] intValue]==NR_OFF_ROAD&&![f[@"nearStreet"] length]);
    NSMutableDictionary *poor=[Frame(At(0,5),90,1.4) mutableCopy];poor[@"nearAccuracy"]=@80;f=[m nearby:poor];assert([f[@"nearState"] intValue]==NR_WEAK&&!f[@"tnrScene"]);
    // The next region: names keep their numbers, so the street the wearer is on stays it.
    NSMutableArray *more=[NSMutableArray arrayWithObject:Line(@"residential",@"Zoo Lane",NO,600,-300,600,300)];[more addObjectsFromArray:Town(170)];NearMap *two=Map();[two installFeatures:Town(170) bbox:Box()];[two nearby:Frame(At(0,5),90,1.4)];
    NSArray *a=At(-300,-700),*b=At(1100,700);[two installFeatures:more bbox:@[a[0],a[1],b[0],b[1]]];f=[two nearby:Frame(At(10,9),0,0)];assert([f[@"nearState"] intValue]==NR_AHEAD&&fabs([f[@"nearMetres"] doubleValue]-70)<1); // looking across the street: the way along it is remembered
    f=[two nearby:Frame(At(10,9),-1,0)];assert([f[@"nearState"] intValue]==NR_ON_ROAD&&!f[@"nearMetres"]&&[f[@"tnrSpeed"] intValue]==0); // and forgotten once no direction holds
    // Streets with no map yet: the tiles of the area are asked for, at most four, never without the yes, and into their own folder.
    Tile=nil;NearMap *net=Map();f=[net nearby:Frame(At(0,5),90,1.4)];Spin(.3);assert([f[@"nearState"] intValue]==NR_NO_ROADS&&!f[@"tnrScene"]&&!Asked.count&&!Folders.count);
    net.allowNetwork=YES;[net nearby:Frame(At(0,5),90,1.4)];for(int i=0;i<600&&Asked.count<2;i++)Spin(.1);Spin(.3);NSUInteger tiles=Asked.count-1;assert([Asked[0].path isEqual:@"/planet"]&&tiles>=1&&tiles<=4&&Folders.count==1&&[Folders[0].lastPathComponent isEqual:@"RoadArea"]);
    for(NSURL *u in Asked)assert([u.host isEqual:@"tiles.openfreemap.org"]&&![u.absoluteString containsString:@"37.7"]);
    net.area=NO;[net prefetchRoute:@[At(0,0),At(500,0)]];assert(Folders.count==2&&[Folders[1].lastPathComponent isEqual:@"RoadTiles"]); // a trip's streets go where they always went
    // The area's map goes after 24 hours: each time streets are looked up, and all of it when it is taken back.
    NSURL *fresh=Put(@"a.tile",23.9),*old=Put(@"b.tile",24.1);NearMap *late=Map();late.allowNetwork=YES;[late nearby:Frame(At(0,5),90,1.4)];assert(There(fresh)&&!There(old));
    old=Put(@"b.tile",24.1);[TIORoadMap expireSavedRoads];assert(There(fresh)&&!There(old));
    // A trip's streets that an earlier run of the app left (it died during the trip) go the same way: after 24 hours, and at once when the trip's streets
    // are forgotten, though this run has saved none. Each folder is forgotten alone, and the address of the map server stays.
    NSURL *trip=PutIn(@"RoadTiles",@"a.tile",1),*older=PutIn(@"RoadTiles",@"b.tile",24.1),*address=PutIn(@"RoadTiles",@"template.txt",1);[TIORoadMap expireSavedRoads];assert(There(trip)&&!There(older));
    NSUInteger stores=Folders.count;[Map() forgetSavedRoads];assert(!There(trip)&&There(address)&&There(fresh)&&Folders.count==stores);
    trip=PutIn(@"RoadTiles",@"a.tile",1);[late forgetArea];assert(!There(fresh)&&There(trip));
    // A real place: Nathan Road in Hong Kong, walking south (the picture of the design).
    City=[@(argv[1]) stringByAppendingPathComponent:@"hongkong.json"];NSDictionary *j=[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:City] options:0 error:nil];double lon0=[j[@"meta"][@"origin"][0] doubleValue],lat0=[j[@"meta"][@"origin"][1] doubleValue];
    NearMap *hk=Map();f=[hk nearby:Frame(@[@(lat0-176/111319.49),@(lon0+4/(111319.49*cos(lat0*M_PI/180)))],173,1.3)];
    printf("nearby %s: %s, %s in %.0f m, then %s in %.0f m, %lu bytes\n",zh?"zh":"en",[f[@"nearStreet"] UTF8String],[f[@"nearCross"] UTF8String],[f[@"nearMetres"] doubleValue],[f[@"nearThen"] UTF8String],[f[@"nearThenMetres"] doubleValue],(unsigned long)[f[@"tnrScene2"] length]);
    assert(fabs([f[@"nearMetres"] doubleValue]-80)<6&&fabs([f[@"nearThenMetres"] doubleValue]-140)<6&&Drawn(f,0,-1,0)&&Drawn(f,2,-1,0));
    NSArray *want=zh?@[@"Nathan Road",@"Cameron Road",@"Humphreys Avenue"]:@[@"Nathan Rd",@"Cameron Rd",@"Humphreys Ave"]; // the extract has the Chinese name in front
    assert([f[@"nearStreet"] hasSuffix:want[0]]&&[f[@"nearCross"] hasSuffix:want[1]]&&[f[@"nearThen"] hasSuffix:want[2]]);
    [NSFileManager.defaultManager removeItemAtPath:Root error:nil];puts("PASS the map without a route: streets, names, choice of lines, width, new maps, street ends, the area's own tiles for 24 hours, what an earlier run left of a trip");
}return 0;}
