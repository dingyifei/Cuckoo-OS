#import "RoadMap.h"
#import "TIOLanguage.h"
#include "nav_map.h"
#if TIO_MAPKIT_ENABLED
#import "NavigationGuidance.h"
#import "RoadTiles.h"
#include "near_roads.h"
#define TIO_ROAD_REQUESTS 40
#else
#define TIO_ROAD_REQUESTS 6
#endif
#include <math.h>
#include <float.h>
static BOOL N(id v,double lo,double hi){return [v isKindOfClass:NSNumber.class]&&isfinite([v doubleValue])&&[v doubleValue]>=lo&&[v doubleValue]<=hi;}
static BOOL LL(id p){return [p isKindOfClass:NSArray.class]&&[p count]==2&&N(p[0],-85,85)&&N(p[1],-180,180);}
static void W16(uint8_t *p,unsigned x){p[0]=x;p[1]=x>>8;}static void W32(uint8_t *p,uint32_t x){W16(p,x);W16(p+2,x>>16);}
static NSArray *XY(NSArray *ll,NSArray *origin){double y=([ll[0] doubleValue]-[origin[0] doubleValue])*111319.49,x=([ll[1] doubleValue]-[origin[1] doubleValue])*111319.49*cos([origin[0] doubleValue]*M_PI/180);return @[@(x),@(y)];}
static double Distance(NSArray *a,NSArray *b){NSArray *p=XY(a,b);return hypot([p[0] doubleValue],[p[1] doubleValue]);}
static BOOL Clip(double *x,double *y,double *xx,double *yy){double dx=*xx-*x,dy=*yy-*y,t0=0,t1=1,p[]={-dx,dx,-dy,dy},q[]={*x+500,500-*x,*y+500,500-*y};for(int i=0;i<4;i++){if(fabs(p[i])<1e-9){if(q[i]<0)return NO;}else{double t=q[i]/p[i];if(p[i]<0)t0=fmax(t0,t);else t1=fmin(t1,t);if(t0>t1)return NO;}}double ox=*x,oy=*y;*x=ox+dx*t0;*y=oy+dy*t0;*xx=ox+dx*t1;*yy=oy+dy*t1;return YES;}
static NSArray *Pieces(NSArray *coords,NSArray *origin,NSArray *(^convert)(double,double),BOOL osm){
 NSMutableArray *pieces=[NSMutableArray new],*part=nil;NSArray *last=nil;NSUInteger budget=0;
 for(id pair in coords){NSArray *ll=osm&&[pair isKindOfClass:NSArray.class]&&[pair count]==2?@[pair[1],pair[0]]:pair;if(!LL(ll)){last=nil;part=nil;continue;}if(osm&&convert)ll=convert([ll[0] doubleValue],[ll[1] doubleValue]);if(!LL(ll)){last=nil;part=nil;continue;}NSArray *xy=XY(ll,origin);
  if(last){double x=[last[0] doubleValue],y=[last[1] doubleValue],xx=[xy[0] doubleValue],yy=[xy[1] doubleValue];if(Clip(&x,&y,&xx,&yy)){
   NSArray *a=@[@((int)lround(x*4)),@((int)lround(y*4))],*b=@[@((int)lround(xx*4)),@((int)lround(yy*4))];
   if(!part||![part.lastObject isEqual:a]){part=[NSMutableArray arrayWithObject:a];[pieces addObject:part];}
   if(![part.lastObject isEqual:b]){
    // Compress dense straight route samples before the visible-segment budget.
    // Road tiles retain their original segmentation; route corners stay explicit.
    if(!osm&&part.count>=2){NSArray *u=part[part.count-2],*v=part.lastObject;double dx=[b[0] doubleValue]-[u[0] doubleValue],dy=[b[1] doubleValue]-[u[1] doubleValue],vx=[v[0] doubleValue]-[u[0] doubleValue],vy=[v[1] doubleValue]-[u[1] doubleValue],den=dx*dx+dy*dy,t=den?(vx*dx+vy*dy)/den:0;
     if(den&&t>=0&&t<=1&&fabs(vx*dy-vy*dx)<=4*sqrt(den)){[part removeLastObject];if(budget)budget--;}}
    [part addObject:b];budget++;}if(budget>=2048)break;
  }else part=nil;}last=xy;
 }
 return pieces;
}
static NSString *Text(id value){return [value isKindOfClass:NSString.class]?value:[value isKindOfClass:NSNumber.class]?[value stringValue]:@"";}
#if TIO_MAPKIT_ENABLED
// English labels, abbreviated to fit the 104 px glasses label slot.
static NSString *LabelName(NSDictionary *p){NSString *en=Text(p[@"name:en"]);return TIOGuideAbbreviate(en.length?en:Text(p[@"name"]));}
#else
static NSString *LabelName(NSDictionary *p){return Text(p[@"name:zh"]).length?Text(p[@"name:zh"]):Text(p[@"name"]);}
#endif
static NSArray *Simplify(NSArray *p){
 if(p.count<3||p.count>2049)return p;NSUInteger todo[4098],top=0;NSMutableIndexSet *keep=[NSMutableIndexSet indexSetWithIndex:0];[keep addIndex:p.count-1];todo[top++]=0;todo[top++]=p.count-1;
 while(top){NSUInteger b=todo[--top],a=todo[--top],at=0;double ax=[p[a][0] doubleValue],ay=[p[a][1] doubleValue],dx=[p[b][0] doubleValue]-ax,dy=[p[b][1] doubleValue]-ay,den=dx*dx+dy*dy,best=64;
  for(NSUInteger i=a+1;i<b;i++){double x=[p[i][0] doubleValue]-ax,y=[p[i][1] doubleValue]-ay,t=den?MAX(0,MIN(1,(x*dx+y*dy)/den)):0,ex=x-dx*t,ey=y-dy*t,d=ex*ex+ey*ey;if(d>best){best=d;at=i;}}
  if(at){[keep addIndex:at];todo[top++]=a;todo[top++]=at;todo[top++]=at;todo[top++]=b;}
 }
 NSMutableArray *out=[NSMutableArray new];[keep enumerateIndexesUsingBlock:^(NSUInteger i,BOOL *stop){[out addObject:p[i]];}];return out;
}
static NSData *NameData(id value){
 NSString *name=Text(value);NSMutableString *s=[NSMutableString new];__block unsigned width=0;
 [name enumerateSubstringsInRange:NSMakeRange(0,name.length) options:NSStringEnumerationByComposedCharacterSequences usingBlock:^(NSString *c,NSRange r,NSRange all,BOOL *stop){
  unichar u=[c characterAtIndex:0];if(c.length!=1||u<32||(u>=127&&u<=159)||(u>=0x200b&&u<=0x202e)||(u>=0x2060&&u<=0x206f)||u>=0xfff0)return;unsigned w=u<128?9:16;if(width+w>104||[s lengthOfBytesUsingEncoding:NSUTF8StringEncoding]+[c lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>=TNR_LABEL_BYTES){*stop=YES;return;}width+=w;[s appendString:c];
 }];return [s dataUsingEncoding:NSUTF8StringEncoding];
}
static unsigned RoadStyle(NSString *h){if([@[@"motorway",@"trunk",@"motorway_link",@"trunk_link"] containsObject:h])return 0;if([h hasPrefix:@"primary"])return 1;if([h hasPrefix:@"secondary"])return 2;if([h hasPrefix:@"tertiary"])return 3;if([@[@"residential",@"unclassified",@"living_street"] containsObject:h])return 4;return 5;}
// Route proximity is a render-time filter: existing saved tiles stay readable.
static double SegmentDistance(double x,double y,double ax,double ay,double bx,double by){double dx=bx-ax,dy=by-ay,t=MAX(0,MIN(1,((x-ax)*dx+(y-ay)*dy)/MAX(1,dx*dx+dy*dy)));return hypot(x-ax-t*dx,y-ay-t*dy);}
static BOOL NearRoute(NSArray *part,NSArray *routes,NSUInteger *budget){
 for(NSUInteger i=1;i<part.count;i++){double ax=[part[i-1][0]doubleValue],ay=[part[i-1][1]doubleValue],bx=[part[i][0]doubleValue],by=[part[i][1]doubleValue];
  for(NSArray *route in routes)for(NSUInteger j=1;j<route.count;j++){
   if(!*budget)return NO;--*budget;
   double cx=[route[j-1][0]doubleValue],cy=[route[j-1][1]doubleValue],dx=[route[j][0]doubleValue],dy=[route[j][1]doubleValue];
   if(MAX(ax,bx)+160<MIN(cx,dx)||MAX(cx,dx)+160<MIN(ax,bx)||MAX(ay,by)+160<MIN(cy,dy)||MAX(cy,dy)+160<MIN(ay,by))continue;
   double cross1=(bx-ax)*(cy-ay)-(by-ay)*(cx-ax),cross2=(bx-ax)*(dy-ay)-(by-ay)*(dx-ax),cross3=(dx-cx)*(ay-cy)-(dy-cy)*(ax-cx),cross4=(dx-cx)*(by-cy)-(dy-cy)*(bx-cx);
   if(cross1*cross2<=0&&cross3*cross4<=0&&MAX(ax,bx)>=MIN(cx,dx)&&MAX(cx,dx)>=MIN(ax,bx)&&MAX(ay,by)>=MIN(cy,dy)&&MAX(cy,dy)>=MIN(ay,by))return YES;
   if(MIN(MIN(SegmentDistance(ax,ay,cx,cy,dx,dy),SegmentDistance(bx,by,cx,cy,dx,dy)),MIN(SegmentDistance(cx,cy,ax,ay,bx,by),SegmentDistance(dx,dy,ax,ay,bx,by)))<=160)return YES;
  }
 }return NO;
}
// The paths that fit one scene file, simplified, in the order given.
static NSMutableArray *Fitting(NSArray *items){
 NSMutableArray *selected=[NSMutableArray new];NSUInteger points=0;for(NSDictionary *item in items){NSArray *part=Simplify(item[@"points"]);if(selected.count>=TNR_MAX_PATHS||points+part.count>TNR_MAX_POINTS||16+8*(selected.count+1)+4*(points+part.count)+40*TNR_MAX_LABELS+12>TNR_MAX_BYTES-32)continue;points+=part.count;NSMutableDictionary *simple=[item mutableCopy];simple[@"points"]=part;[selected addObject:simple];}
 return selected;
}
static NSMutableData *Packed(NSArray *selected,uint32_t generation,unsigned range){
 NSUInteger points=0;for(NSDictionary *r in selected)points+=[r[@"points"] count];
 NSMutableData *out=[NSMutableData dataWithLength:16+8*selected.count+4*points];uint8_t *b=out.mutableBytes;W32(b,generation);W16(b+4,range);W16(b+6,(unsigned)selected.count);W16(b+8,(unsigned)points);NSUInteger at=16+8*selected.count;
 for(NSUInteger i=0;i<selected.count;i++){NSDictionary *r=selected[i];NSArray *part=r[@"points"];W16(b+16+8*i,(unsigned)part.count);b[18+8*i]=[r[@"style"] intValue];b[19+8*i]=[r[@"flags"] intValue];b[20+8*i]=(uint8_t)[r[@"layer"] intValue];for(NSArray *p in part){W16(b+at,[p[0] intValue]);W16(b+at+2,[p[1] intValue]);at+=4;}}
 return out;
}
@implementation TIORoadMap{
 NSArray *(^_convert)(double,double);NSArray *_features,*_bbox,*_origin,*_regions,*_route;double _labelHeading,_sceneAt;NSData *_scene,*_scene2;uint32_t _generation;id _segment;NSString *_note;
 NSURLSession *_session;NSURLSessionDataTask *_task;NSMutableData *_received;NSTimeInterval _lastRequest;NSUInteger _requests,_epoch;BOOL _httpOK,_tileBusy,_partial,_retile;
#if TIO_MAPKIT_ENABLED
 TIORoadTileStore *_store,*_areaStore;
 // -nearby: the streets as plain lines in metres around _nearOrigin, made again when the features or the language change, and what the map shows of them.
 NSArray *_nearFeatures,*_nearOrigin;NSMutableArray *_nearNames;NSString *_nearLanguage;NSMutableDictionary *_nearIds;NSMutableData *_nearPoints,*_nearRoads;double _nearEdge;NRTrack _track;
 struct{BOOL valid;unsigned count;uint32_t street,cross[2];NRPoint at[2];}_shown;double _nearHeading;
#endif
}
- (instancetype)initWithWGS84ToMap:(NSArray *(^)(double,double))convert{if((self=[super init])){_convert=[convert copy];_note=TIOText(@"路网关闭 · 保留原路线示意图");}return self;}
- (NSString *)note{return _note?:@"";}
- (void)reset{_epoch++;[_task cancel];[_session invalidateAndCancel];_task=nil;_session=nil;_received=nil;_tileBusy=NO;_partial=NO;_retile=NO;_regions=nil;_features=nil;_bbox=nil;_scene=nil;_scene2=nil;_origin=nil;_segment=nil;_route=nil;_requests=0;_lastRequest=0;self.allowNetwork=NO;_note=TIOText(@"路网缓存已清理");
#if TIO_MAPKIT_ENABLED
 _nearFeatures=_nearOrigin=nil;_nearNames=nil;_nearIds=nil;_nearPoints=_nearRoads=nil;_track=(NRTrack){0};_shown.valid=NO;_nearHeading=0;
#endif
}
- (void)dealloc{[_session invalidateAndCancel];}
- (NSArray *)wgs:(NSArray *)map{
 if(!LL(map))return nil;if(!_convert)return map;
 // Only the Overpass search/fixture coverage uses WGS84. Render origin,
 // AMap route and pose stay in GCJ02; OSM lon/lat converts exactly once.
 double lat=[map[0] doubleValue],lon=[map[1] doubleValue];
 for(int i=0;i<6;i++){NSArray *candidate=@[@(lat),@(lon)];if(!LL(candidate))return nil;
  NSArray *q=_convert(lat,lon);if(!LL(q))return nil;
  if(Distance(q,map)<=.5)return candidate;
  lat-=[q[0] doubleValue]-[map[0] doubleValue];lon-=[q[1] doubleValue]-[map[1] doubleValue];
 }return nil; // Do not request/show a mismatched region when inverse fails.
}
// Two bounded geographic regions. Refresh coverage and render coverage are distinct.
- (BOOL)bbox:(NSArray *)b contains:(NSArray *)ll margin:(double)metres {
 if(b.count!=4||!LL(ll))return NO;
 double lat=[ll[0] doubleValue],lon=[ll[1] doubleValue],dy=metres/111319.49,dx=dy/MAX(.2,cos(lat*M_PI/180));
 return lat>=[b[0] doubleValue]+dy&&lat<=[b[2] doubleValue]-dy&&lon>=[b[1] doubleValue]+dx&&lon<=[b[3] doubleValue]-dx;
}
- (BOOL)hasCoverage:(NSArray *)ll margin:(double)metres {
 for(NSDictionary *r in _regions)if([self bbox:r[@"bbox"] contains:ll margin:metres])return YES;
 return NO;
}
- (void)installFeatures:(NSArray *)features bbox:(NSArray *)bbox {
 if(!features.count||features.count>5000||bbox.count!=4)return;
 NSMutableArray *regions=[NSMutableArray arrayWithArray:_regions?:@[]];
 NSIndexSet *same=[regions indexesOfObjectsPassingTest:^BOOL(NSDictionary *r,NSUInteger i,BOOL *stop){return [r[@"bbox"] isEqual:bbox];}];[regions removeObjectsAtIndexes:same];
 [regions addObject:@{@"bbox":bbox,@"features":features}];while(regions.count>2)[regions removeObjectAtIndex:0];_regions=regions;
 _bbox=bbox;NSMutableArray *all=[NSMutableArray new];NSMutableSet *seen=[NSMutableSet new];
 // Current region first. Deduplicate overlapping road fragments without persisting location.
 for(NSDictionary *r in [regions reverseObjectEnumerator])for(NSDictionary *f in r[@"features"]){
  if(all.count>=10000)break;if([seen containsObject:f])continue;[seen addObject:f];[all addObject:f];
 }
 _features=all;_scene=nil;_scene2=nil;
}
- (BOOL)covers:(NSArray *)ll {return [self hasCoverage:ll margin:0];}
- (NSDictionary *)coverageStatus {
 return @{@"regions":@(_regions.count),@"features":@(_features.count),@"requests":@(_requests),@"networkAllowed":@(self.allowNetwork),@"requestInFlight":@(_task!=nil||_tileBusy),@"requestLimit":@(TIO_ROAD_REQUESTS)
#if TIO_MAPKIT_ENABLED
  ,@"tiles":(self.area?_areaStore:_store).status?:@{}
#endif
 };
}
- (BOOL)hasVisibleLabelsAt:(NSArray *)position heading:(unsigned)heading {
 if(!_scene2||!_origin)return NO;
 // Evaluate the unchanged firmware's exact clipping/overlap rules locally.
 TNRState state={0};if(!tnr_receive(&state,TNR_SCENE2,_scene2.bytes,_scene2.length,0))return NO;
 NSArray *xy=XY(position,_origin);double x=[xy[0] doubleValue]*4,y=[xy[1] doubleValue]*4;
 if(fabs(x)>2000||fabs(y)>2000)return NO;
 uint8_t pose[12]={0};W32(pose,_generation);W16(pose+4,(int)lround(x));W16(pose+6,(int)lround(y));W16(pose+8,heading%360);
 if(!tnr_receive(&state,TNR_POSE,pose,12,0))return NO;
 TNRLabelView out[TNR_MAX_LABELS];return tnr_labels(&state,200,out)>0;
}
- (NSString *)fixturePath:(NSString *)name{return [NSBundle.mainBundle pathForResource:name ofType:@"json" inDirectory:@"TurboHUDMaps"];}
- (BOOL)loadFixture:(NSArray *)ll{for(NSString *name in @[@"shenzhen",@"hongkong"]){NSString *p=[self fixturePath:name];NSData *d=p?[NSData dataWithContentsOfFile:p]:nil;if(!d||d.length>2*1024*1024)continue;NSDictionary *j=[NSJSONSerialization JSONObjectWithData:d options:0 error:nil];if(![j isKindOfClass:NSDictionary.class]||![j[@"meta"] isKindOfClass:NSDictionary.class]||![j[@"geojson"] isKindOfClass:NSDictionary.class])continue;NSArray *b=j[@"meta"][@"bbox"],*features=j[@"geojson"][@"features"];if(![b isKindOfClass:NSArray.class]||b.count!=4||![features isKindOfClass:NSArray.class]||features.count>5000)continue;BOOL valid=YES;for(id n in b)valid&=N(n,-180,180);if(!valid)continue;double lat=[ll[0] doubleValue],lon=[ll[1] doubleValue];if(lat< [b[0] doubleValue]||lat>[b[2] doubleValue]||lon<[b[1] doubleValue]||lon>[b[3] doubleValue])continue;[self installFeatures:features bbox:b];_note=TIOText(@"公开区域离线路网 · © OpenStreetMap");return YES;}return NO;}
#if TIO_MAPKIT_ENABLED
// Roads come from this trip's saved OpenFreeMap tiles. The whole route corridor is saved when the route is planned,
// so streets keep drawing through dead zones; tiles around the car jump the queue when missing.
// (The public Overpass servers took 30+ s or failed outright.)
static NSURL *TileDirectory(NSString *name){return [[NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject URLByAppendingPathComponent:[@"TurboIOPrivateAddon" stringByAppendingPathComponent:name] isDirectory:YES];}
static NSURL *AreaDirectory(void){return TileDirectory(@"RoadArea");}
static NSURL *TripDirectory(void){return TileDirectory(@"RoadTiles");}
- (TIORoadTileStore *)store{
 if(self.area)return _areaStore?:(_areaStore=[self storeAt:AreaDirectory()]);
 return _store?:(_store=[self storeAt:TripDirectory()]);
}
+ (void)expireSavedRoads{TIORoadTilesExpire(AreaDirectory());TIORoadTilesExpire(TripDirectory());}
- (void)forgetArea{[_areaStore clear];NSFileManager *fm=NSFileManager.defaultManager;for(NSURL *u in [fm contentsOfDirectoryAtURL:AreaDirectory() includingPropertiesForKeys:nil options:0 error:nil])[fm removeItemAtURL:u error:nil];} // also what an earlier run of the app saved
- (TIORoadTileStore *)storeAt:(NSURL *)dir{
 NSURLSessionConfiguration *c=NSURLSessionConfiguration.ephemeralSessionConfiguration;c.URLCache=nil;c.HTTPCookieStorage=nil;c.timeoutIntervalForRequest=15;c.timeoutIntervalForResource=30;c.HTTPMaximumConnectionsPerHost=4;c.HTTPAdditionalHeaders=@{@"User-Agent":@"TurboIO-TNR1-private-pilot/1.0"};
 NSURLSession *session=[NSURLSession sessionWithConfiguration:c];
 TIORoadTileStore *store=[[TIORoadTileStore alloc]initWithDirectory:dir fetch:^(NSURL *url,void(^done)(NSData *)){[[session dataTaskWithURL:url completionHandler:^(NSData *d,NSURLResponse *r,NSError *e){
  done(!e&&[r isKindOfClass:NSHTTPURLResponse.class]&&[(NSHTTPURLResponse *)r statusCode]==200&&[r.URL.host isEqual:@"tiles.openfreemap.org"]?d:nil);}] resume];}];
 __weak typeof(self) weak=self;store.landed=^{TIORoadMap *m=weak;if(m&&m->_partial)m->_retile=YES;}; /* re-read only when a missing tile arrives, never on a timer */return store;
}
// The corridor matches the +-700 m box read around the car, so with no signal every visible road is already saved.
- (void)prefetchRoute:(NSArray *)coords{if(self.allowNetwork)[self.store want:TIORoadTilesAlongRoute(coords,14,700,3000) urgent:NO];}
- (void)forgetSavedRoads{
 if(_store){[_store clear];return;}
 // No store yet: what an earlier run of the app saved for a trip and didn't delete, because it ended before the trip did.
 NSFileManager *fm=NSFileManager.defaultManager;for(NSURL *u in [fm contentsOfDirectoryAtURL:TripDirectory() includingPropertiesForKeys:nil options:0 error:nil])if([u.pathExtension isEqual:@"tile"])[fm removeItemAtURL:u error:nil];
}
- (void)request:(NSArray *)ll{
 NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;if(!self.allowNetwork||_tileBusy||(!_retile&&_lastRequest&&now-_lastRequest<2))return;
 double lat=[ll[0] doubleValue],lon=[ll[1] doubleValue],dlat=700/111319.49,dlon=dlat/MAX(.2,cos(lat*M_PI/180)); // scene clips at 500 m
 NSArray *bbox=@[@(lat-dlat),@(lon-dlon),@(lat+dlat),@(lon+dlon)],*tiles=TIORoadTilesCovering(bbox,14,9);if(!tiles.count)return;
 if(self.area)[TIORoadMap expireSavedRoads]; // a tile saved a day ago is asked for again
 _tileBusy=YES;_retile=NO;_lastRequest=now;_requests++;NSUInteger epoch=_epoch;TIORoadTileStore *store=self.store;
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
  NSMutableArray *keep=[NSMutableArray new],*minor=[NSMutableArray new],*missing=[NSMutableArray new];NSArray *small=@[@"service",@"track",@"path",@"footway",@"cycleway",@"steps",@"bridleway",@"pedestrian"];
  for(NSArray *t in tiles){NSData *d=[store tile:t];if(!d){[missing addObject:t];continue;}
   for(NSDictionary *f in TIORoadTileFeatures(d,[t[0] unsignedIntValue],[t[1] unsignedIntValue],[t[2] unsignedIntValue],bbox))[([small containsObject:f[@"properties"][@"highway"]]&&!f[@"properties"][@"labelOnly"]?minor:keep) addObject:f];}
  // Names and main roads before paths when trimming to the 5000-feature region limit.
  for(NSDictionary *f in minor){if(keep.count>=5000)break;[keep addObject:f];}while(keep.count>5000)[keep removeLastObject];
  dispatch_async(dispatch_get_main_queue(),^{if(epoch!=self->_epoch)return;self->_tileBusy=NO;
   // Missing tiles: show what is saved, fetch the rest first, and look again when one lands.
   self->_partial=missing.count>0;if(missing.count)[store want:missing urgent:YES];
   if(keep.count)[self installFeatures:keep bbox:bbox];
   self->_note=keep.count?(missing.count?@"Some nearby roads not saved yet":@"Nearby roads ready · OpenFreeMap © OpenMapTiles © OpenStreetMap"):@"No saved roads here yet";});
 });
}
#else
- (void)request:(NSArray *)ll{
 NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;if(!self.allowNetwork||_task||_requests>=6||(_lastRequest&&now-_lastRequest<60))return;
 double lat=[ll[0] doubleValue],lon=[ll[1] doubleValue],dlat=.006,dlon=.006/MAX(.2,cos(lat*M_PI/180));
 NSArray *bbox=@[@(lat-dlat),@(lon-dlon),@(lat+dlat),@(lon+dlon)];
 NSString *query=[NSString stringWithFormat:@"[out:json][timeout:15][maxsize:16777216];way[highway](%.6f,%.6f,%.6f,%.6f);out tags geom;",lat-dlat,lon-dlon,lat+dlat,lon+dlon];
 NSString *encoded=[query stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet];NSURL *url=[NSURL URLWithString:[@"https://overpass-api.de/api/interpreter?data=" stringByAppendingString:encoded]];
 NSMutableURLRequest *r=[NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:22];[r setValue:@"TurboIO-TNR1-private-pilot/1.0" forHTTPHeaderField:@"User-Agent"];
 NSURLSessionConfiguration *c=NSURLSessionConfiguration.ephemeralSessionConfiguration;c.requestCachePolicy=NSURLRequestReloadIgnoringLocalCacheData;c.URLCache=nil;c.HTTPCookieStorage=nil;c.timeoutIntervalForResource=25;c.HTTPMaximumConnectionsPerHost=1;
 _session=[NSURLSession sessionWithConfiguration:c delegate:self delegateQueue:NSOperationQueue.mainQueue];_received=[NSMutableData new];_httpOK=NO;_task=[_session dataTaskWithRequest:r];_task.taskDescription=[[NSJSONSerialization dataWithJSONObject:bbox options:0 error:nil] base64EncodedStringWithOptions:0];
 _lastRequest=now;_requests++;_note=TIOText(@"试验图源请求中（最多6次/会话，间隔60秒）");[_task resume];
}
#endif
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t willPerformHTTPRedirection:(NSHTTPURLResponse *)r newRequest:(NSURLRequest *)q completionHandler:(void(^)(NSURLRequest *))done{done(nil);}
- (void)URLSession:(NSURLSession *)s dataTask:(NSURLSessionDataTask *)t didReceiveResponse:(NSURLResponse *)r completionHandler:(void(^)(NSURLSessionResponseDisposition))done{_httpOK=s==_session&&t==_task&&[(NSHTTPURLResponse *)r statusCode]==200&&r.expectedContentLength<=2*1024*1024;done(_httpOK?NSURLSessionResponseAllow:NSURLSessionResponseCancel);}
- (void)URLSession:(NSURLSession *)s dataTask:(NSURLSessionDataTask *)t didReceiveData:(NSData *)d{if(s!=_session||t!=_task)return;if(d.length>2*1024*1024-_received.length){_httpOK=NO;[t cancel];return;}[_received appendData:d];}
- (void)URLSession:(NSURLSession *)s task:(NSURLSessionTask *)t didCompleteWithError:(NSError *)error{
 if(s!=_session||t!=_task)return;NSData *data=_received;NSString *b64=t.taskDescription;BOOL ok=_httpOK&&!error;NSUInteger epoch=_epoch;_task=nil;_received=nil;_session=nil;[s finishTasksAndInvalidate];
 if(!ok){_note=TIOText(@"图源不可用 · 不伪造道路，保留路线示意图");return;}
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{NSDictionary *j=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];NSMutableArray *features=[NSMutableArray new];NSUInteger points=0;
  if([j isKindOfClass:NSDictionary.class]&&[j[@"elements"] isKindOfClass:NSArray.class]&&[j[@"elements"] count]<=5000&&!j[@"remark"])for(NSDictionary *way in j[@"elements"]){if(![way isKindOfClass:NSDictionary.class]||![way[@"type"] isEqual:@"way"]||![way[@"geometry"] isKindOfClass:NSArray.class])continue;NSMutableArray *coords=[NSMutableArray new];for(id point in way[@"geometry"]){if(![point isKindOfClass:NSDictionary.class]||!N(point[@"lat"],-85,85)||!N(point[@"lon"],-180,180)){[coords removeAllObjects];break;}[coords addObject:@[point[@"lon"],point[@"lat"]]];if(++points>40000)break;}if(points>40000){[features removeAllObjects];break;}if(coords.count>=2){NSMutableDictionary *p=[way[@"tags"] isKindOfClass:NSDictionary.class]?[way[@"tags"] mutableCopy]:[NSMutableDictionary new];p[@"kind"]=@"road";[features addObject:@{@"properties":p,@"geometry":@{@"coordinates":coords,@"type":@"LineString"}}];}}
  NSArray *bbox=[NSJSONSerialization JSONObjectWithData:[[NSData alloc]initWithBase64EncodedString:b64 options:0] options:0 error:nil];dispatch_async(dispatch_get_main_queue(),^{if(epoch!=self->_epoch)return;if(features.count&&bbox.count==4){[self installFeatures:features bbox:bbox];self->_note=TIOText(@"联网路网就绪 · © OpenStreetMap · 非高德底图");}else self->_note=TIOText(@"图源格式或容量不合格 · 已拒绝");});
 });
}
// Names are chosen in geographic order along the remaining route, independent
// of whether the legacy map-label budget selected a road for on-map lettering.
- (NSString *)passingAt:(NSArray *)position route:(NSArray *)coords fallback:(NSString *)fallback {
 NSArray *routes=Pieces(coords,position,nil,NO);NSString *next=@"",*current=fallback?:@"";double best=DBL_MAX,nearest=40;NSUInteger budget=200000,visited=0;
 BOOL zh=[TIOGlassesLanguage() isEqual:TIOLangChinese]; // the name stands in a line for the glasses
 for(NSDictionary *f in _features){if(++visited>10000||!budget)break;NSDictionary *p=f[@"properties"],*g=f[@"geometry"];
  if(![p[@"kind"] isEqual:@"road"]||![g[@"type"] isEqual:@"LineString"]||RoadStyle(Text(p[@"highway"]))==5||[Text(p[@"area"]) isEqual:@"yes"])continue;
  NSString *name=Text(p[zh?@"name:zh":@"name:en"]);if(!name.length)name=Text(p[@"name"]);if(!name.length)continue;
  for(NSArray *road in Pieces(g[@"coordinates"],position,_convert,YES))for(NSUInteger j=1;j<road.count&&budget;j++){
   double cx=[road[j-1][0]doubleValue],cy=[road[j-1][1]doubleValue],dx=[road[j][0]doubleValue]-cx,dy=[road[j][1]doubleValue]-cy;
   double distance=SegmentDistance(0,0,cx,cy,cx+dx,cy+dy);
   double along=0;for(NSArray *route in routes)for(NSUInteger k=1;k<route.count&&budget;k++){
    --budget;double ax=[route[k-1][0]doubleValue],ay=[route[k-1][1]doubleValue],bx=[route[k][0]doubleValue]-ax,by=[route[k][1]doubleValue]-ay,len=hypot(bx,by),den=bx*dy-by*dx;
    if(!fallback.length&&len>0&&fabs(den)<=0.1*len*hypot(dx,dy)&&SegmentDistance(0,0,ax,ay,ax+bx,ay+by)<=12&&distance<nearest){nearest=distance;current=name;}
    if(fabs(den)>1){double t=((cx-ax)*dy-(cy-ay)*dx)/den,u=((cx-ax)*by-(cy-ay)*bx)/den,d=along+t*len;
     if(t>=0&&t<=1&&u>=0&&u<=1&&d>12&&d<best){best=d;next=name;}}
    along+=len;
   }
  }
 }
 return next.length?next:current;
}
- (NSData *)scene:(NSArray *)coords origin:(NSArray *)origin{
 NSArray *routeParts=Pieces(coords,origin,nil,NO);NSUInteger proximityBudget=200000;NSMutableArray *items=[NSMutableArray new],*nameLines=[NSMutableArray new];NSUInteger visited=0; // name lines label drawn roads, never drawn themselves
 for(NSDictionary *f in _features){if(++visited>10000)break;NSDictionary *p=f[@"properties"],*g=f[@"geometry"];if(![p[@"kind"] isEqual:@"road"]||![g[@"type"] isEqual:@"LineString"]||![g[@"coordinates"] isKindOfClass:NSArray.class])continue;
  if([Text(p[@"area"]) isEqual:@"yes"])continue;BOOL labelOnly=[p[@"labelOnly"] isEqual:@YES];
  unsigned style=RoadStyle(Text(p[@"highway"]));if(style==5)continue;for(NSArray *part in Pieces(g[@"coordinates"],origin,_convert,YES)){if(part.count<2||(style==4&&!NearRoute(part,routeParts,&proximityBudget)))continue;double rank=DBL_MAX;for(NSUInteger i=1;i<part.count;i++){double x=[part[i-1][0] doubleValue],y=[part[i-1][1] doubleValue],dx=[part[i][0] doubleValue]-x,dy=[part[i][1] doubleValue]-y,t=MAX(0,MIN(1,-(x*dx+y*dy)/MAX(1,dx*dx+dy*dy)));rank=MIN(rank,hypot(x+dx*t,y+dy*t)/4);}NSString *bridge=Text(p[@"bridge"]),*tunnel=Text(p[@"tunnel"]);unsigned flags=(bridge.length&&![bridge isEqual:@"no"]?1:0)|(tunnel.length&&![tunnel isEqual:@"no"]?2:0);[items addObject:@{@"points":part,@"style":@(style),@"flags":@(flags),@"layer":@(MAX(-8,MIN(8,[Text(p[@"layer"]) intValue]))),@"name":LabelName(p),@"rank":@(rank+style*18)}];if(labelOnly){[nameLines addObject:items.lastObject];[items removeLastObject];}if(items.count>4096)break;}if(items.count>4096)break;
 }
 [items sortUsingComparator:^NSComparisonResult(id a,id b){return [a[@"rank"] compare:b[@"rank"]];}];
 NSMutableArray *route=[NSMutableArray new];for(NSArray *part in routeParts)if(part.count>=2)[route addObject:@{@"points":part,@"style":@6,@"flags":@0,@"layer":@8,@"rank":@0}];
 NSMutableArray *selected=Fitting([route arrayByAddingObjectsFromArray:items]);
 [selected sortUsingComparator:^NSComparisonResult(id a,id b){if([a[@"style"] intValue]==6||[b[@"style"] intValue]==6)return [a[@"style"] intValue]==[b[@"style"] intValue]?NSOrderedSame:[a[@"style"] intValue]==6?NSOrderedDescending:NSOrderedAscending;return [a[@"layer"] compare:b[@"layer"]];}];
 if(!selected.count||_generation==UINT32_MAX)return nil;NSMutableData *out=Packed(selected,++_generation,320);
 /* Labels derive only from actual road tags. Keep at most four unique names,
  * with geographic anchors; firmware clips/culls collisions on every pose. */
 // Place names on visible points along actual road segments, not arbitrary end vertices.
 // Use the same heading transform and occlusion zones as the unchanged firmware.
 NSMutableData *labels=[NSMutableData new];NSMutableSet *seen=[NSMutableSet new];NSMutableArray *occupied=[NSMutableArray new];
 double radians=_labelHeading*M_PI/180,ss=sin(radians),cc=cos(radians);
 double reach=0;for(NSDictionary *item in selected)if([item[@"style"] intValue]!=6)reach=MAX(reach,[item[@"rank"] doubleValue]);
 NSMutableArray *candidates=[selected mutableCopy];for(NSDictionary *line in nameLines)if([line[@"rank"] doubleValue]<=reach)[candidates addObject:line]; // only names of roads that made the drawn budget
 for(NSDictionary *item in [candidates sortedArrayUsingComparator:^NSComparisonResult(id a,id b){return [a[@"rank"] compare:b[@"rank"]];}]){
  NSData *name=NameData(item[@"name"]);if(!name.length||[seen containsObject:name])continue;
  unsigned width=0;NSString *text=[[NSString alloc]initWithData:name encoding:NSUTF8StringEncoding];for(NSUInteger j=0;j<text.length;j++)width+=[text characterAtIndex:j]<128?9:16;
  NSArray *part=item[@"points"],*anchor=nil,*screenRect=nil;double best=DBL_MAX;
  for(NSUInteger j=1;j<part.count;j++)for(unsigned step=0;step<=16;step++){
   double t=step/16.,x=[part[j-1][0] doubleValue]*(1-t)+[part[j][0] doubleValue]*t,y=[part[j-1][1] doubleValue]*(1-t)+[part[j][1] doubleValue]*t;
   double px=96+(x*cc-y*ss)*192/1280.,py=101-(x*ss+y*cc)*192/1280.;double left=px-width/2.,top=py-10;
   if(left<7||left+width>185||top<7||top+20>137||(left<115&&left+width>77&&top<118&&top+20>79)||(left<74&&left+width>0&&top<147&&top+20>112))continue;
   BOOL collision=NO;for(NSArray *r in occupied){double rx=[r[0] doubleValue],ry=[r[1] doubleValue],rw=[r[2] doubleValue];if(left<rx+rw+8&&left+width+8>rx&&top<ry+28&&top+28>ry){collision=YES;break;}}if(collision)continue;
   double score=(px-96)*(px-96)+(py-48)*(py-48);if(score<best){best=score;anchor=@[@((int)lround(x)),@((int)lround(y))];screenRect=@[@(left),@(top),@(width)];}
  }
  if(!anchor)continue;uint8_t q[40]={0};W16(q,[anchor[0] intValue]);W16(q+2,[anchor[1] intValue]);q[4]=(uint8_t)name.length;memcpy(q+8,name.bytes,name.length);[labels appendBytes:q length:40];[seen addObject:name];[occupied addObject:screenRect];if(seen.count>=TNR_MAX_LABELS)break;
 }
 NSMutableData *v2=[out mutableCopy];[v2 appendData:labels];uint8_t pose[12]={0};W32(pose,_generation);[v2 appendBytes:pose length:12];W16((uint8_t *)v2.mutableBytes+10,(unsigned)seen.count);_scene2=tnr_body_valid(TNR_SCENE2,v2.bytes,v2.length)?v2:nil;
 return tnr_body_valid(TNR_SCENE,out.bytes,out.length)?out:nil;
}
- (NSDictionary *)decorate:(NSDictionary *)frame coordinates:(NSArray *)coords{
 // The turn schematic is step-scoped; the geographic map gets the remaining
 // route independently, so later turns and route reentries are not cut off.
 NSArray *whole=frame[@"tnrRoute"];BOOL full=[whole isKindOfClass:NSArray.class]&&whole.count>=2&&whole.count<=65536;
 if(full)coords=whole;
 if(!self.enabled||![frame[@"phase"] isEqual:@"navigating"]||coords.count<2||coords.count>(full?65536:512)||!LL(frame[@"tnrLocation"])||!N(frame[@"tnrLocationAt"],0,DBL_MAX)||NSProcessInfo.processInfo.systemUptime-[frame[@"tnrLocationAt"] doubleValue]>4)return frame;
 NSArray *position=frame[@"tnrLocation"];NSArray *wgs=[self wgs:position];if(!LL(wgs)){_note=TIOText(@"坐标转换未收敛 · 不显示错位路网");return frame;}
 BOOL covered=[self covers:wgs];if(!covered)covered=[self loadFixture:wgs];
 // Prefetch before the rendered viewport reaches an edge. Do not clear the old
 // region while a new request is queued, rate-limited, fails, or is parsing.
 if(![self hasCoverage:wgs margin:300]||_retile) [self request:wgs];
 if(covered)_note=_task||_tileBusy?TIOText(@"周边路网已显示 · 正在预取下一段"):TIOText(@"周边路网已就绪 · © OpenStreetMap");
 else _note=_task||_tileBusy?TIOText(@"正在加载周边道路 · 保留已知路网"):self.allowNetwork?(_requests>=TIO_ROAD_REQUESTS?TIOText(@"本次图源请求已达上限 · 仅显示已有道路"):TIOText(@"当前区域路网暂缺 · 保留已有道路")):TIOText(@"未授权周边道路 · 仅显示已有道路");
 double now=NSProcessInfo.processInfo.systemUptime,heading=[frame[@"navHeading"] doubleValue],turn=fabs(fmod(heading-_labelHeading+540,360)-180);
 BOOL refreshNames=_features.count&&now-_sceneAt>=3&&(turn>=30||Distance(position,_origin?:position)>50||![self hasVisibleLabelsAt:position heading:(unsigned)heading]);
 if(!_scene||!_origin||(full&&_route!=coords)||Distance(position,_origin)>100||![_segment isEqual:frame[@"segment"]]||refreshNames){
  _origin=position;_segment=frame[@"segment"];_route=coords;_labelHeading=heading;_sceneAt=now;
  NSArray *geometry=coords;if(full){NSUInteger start=MIN([frame[@"tnrRouteStart"] unsignedIntegerValue],coords.count-2);NSMutableArray *remaining=[NSMutableArray arrayWithObject:position];[remaining addObjectsFromArray:[coords subarrayWithRange:NSMakeRange(start+1,coords.count-start-1)]];geometry=remaining;}
  _scene=[self scene:geometry origin:_origin];
 }
 if(!_scene)return frame;NSArray *xy=XY(position,_origin);double x=[xy[0] doubleValue]*4,y=[xy[1] doubleValue]*4;if(fabs(x)>2000||fabs(y)>2000)return frame;
 uint8_t pose[12]={0};W32(pose,_generation);W16(pose+4,(int)lround(x));W16(pose+6,(int)lround(y));W16(pose+8,[frame[@"navHeading"] unsignedIntValue]%360);
 NSMutableDictionary *out=[frame mutableCopy];
 NSArray *remaining=coords;if(full){NSUInteger start=MIN([frame[@"tnrRouteStart"] unsignedIntegerValue],coords.count-2);NSMutableArray *r=[NSMutableArray arrayWithObject:position];[r addObjectsFromArray:[coords subarrayWithRange:NSMakeRange(start+1,coords.count-start-1)]];remaining=r;}
 NSString *name=[self passingAt:position route:remaining fallback:Text(frame[@"tnrCurrentRoad"])];if(!name.length)name=Text(frame[@"tnrNextRoad"]);
 out[@"tnrPassing"]=name.length?[NSString stringWithFormat:TIOGlassesText(/*i18n:id*/@"nav.passing"),name]:@"";out[@"tnrPassingName"]=name; // the name alone: the page has its own words around it
 out[@"tnrScene"]=_scene;if(_scene2)out[@"tnrScene2"]=_scene2;out[@"tnrPose"]=[NSData dataWithBytes:pose length:12];out[@"tnrPoseAt"]=frame[@"tnrLocationAt"];double speed=[frame[@"navSpeed"] doubleValue];out[@"tnrSpeed"]=@((unsigned)lround(MIN(50.0,isfinite(speed)?MAX(0.0,speed):0.0)*4));return out;
}
#if TIO_MAPKIT_ENABLED
#pragma mark Without a route
static BOOL Tagged(id v){NSString *s=Text(v);return s.length&&![s isEqual:@"no"];}
// Every street near here as a plain line for near_roads.c, in metres around the middle of the newest region.
- (void)feed{
 NSString *lang=TIOGlassesLanguage();if(_nearFeatures==_features&&[lang isEqual:_nearLanguage])return;
 BOOL zh=[lang isEqual:TIOLangChinese];NSArray *origin=@[@(([_bbox[0] doubleValue]+[_bbox[2] doubleValue])/2),@(([_bbox[1] doubleValue]+[_bbox[3] doubleValue])/2)];
 if(_nearOrigin){NSArray *d=XY(origin,_nearOrigin);nr_shift(&_track,[d[0] doubleValue],[d[1] doubleValue]);}
 NSArray *corner=XY(@[_bbox[2],_bbox[3]],origin);_nearEdge=_partial?0:MAX(0,MIN([corner[0] doubleValue],[corner[1] doubleValue])); // with a tile missing no street end is claimed
 NSMutableData *points=[NSMutableData new],*roads=[NSMutableData new];if(!_nearIds){_nearIds=[NSMutableDictionary new];_nearNames=[NSMutableArray new];} // a name keeps its number: what _track remembers goes by it
 for(NSDictionary *f in _features){
  NSDictionary *p=f[@"properties"],*g=f[@"geometry"];NSString *h=Text(p[@"highway"]);
  if(![p[@"kind"] isEqual:@"road"]||!h.length||![g[@"type"] isEqual:@"LineString"]||[Text(p[@"area"]) isEqual:@"yes"]||[@[@"construction",@"proposed",@"corridor"] containsObject:h])continue;
  NSString *name=Text(p[zh?@"name:zh":@"name:en"]);if(!name.length)name=Text(p[@"name"]);if(!zh)name=TIOGuideAbbreviate(name);
  NRRoad r={.first=(uint32_t)(points.length/sizeof(NRPoint)),.cls=(uint8_t)RoadStyle(h),.layer=(int8_t)MAX(-8,MIN(8,[Text(p[@"layer"]) intValue]))};
  if(name.length){if(!_nearIds[name]){[_nearNames addObject:name];_nearIds[name]=@(_nearNames.count);}r.name=[_nearIds[name] unsignedIntValue];}
  if(r.cls==5&&!([h isEqual:@"pedestrian"]&&name.length))r.flags|=NR_MINOR;
  if([h hasPrefix:@"motorway"])r.flags|=NR_BARRED;if(Tagged(p[@"bridge"]))r.flags|=NR_BRIDGE;if(Tagged(p[@"tunnel"]))r.flags|=NR_TUNNEL;if([p[@"labelOnly"] isEqual:@YES])r.flags|=NR_NAME_ONLY;
  for(id q in g[@"coordinates"]){
   NSArray *ll=[q isKindOfClass:NSArray.class]&&[q count]==2?@[q[1],q[0]]:nil;if(LL(ll)&&_convert)ll=_convert([ll[0] doubleValue],[ll[1] doubleValue]);if(!LL(ll))continue;
   NSArray *xy=XY(ll,origin);NRPoint at={[xy[0] doubleValue],[xy[1] doubleValue]};if(fabs(at.x)>20000||fabs(at.y)>20000)continue;[points appendBytes:&at length:sizeof at];r.count++;}
  if(r.count<2){[points setLength:r.first*sizeof(NRPoint)];continue;}[roads appendBytes:&r length:sizeof r];
 }
 _nearFeatures=_features;_nearLanguage=lang;_nearOrigin=origin;_nearPoints=points;_nearRoads=roads;_shown.valid=NO;
}
- (NSString *)nearName:(uint32_t)name{return name&&name<=_nearNames.count?_nearNames[name-1]:@"";}
// The map's streets by what they mean: the wearer's own (style 0), the next two met (2), large ones for orientation (5), no others.
- (void)sceneNear:(const NRMap *)m view:(const NRView *)v{
 NSArray *d=XY(_origin,_nearOrigin);double ox=[d[0] doubleValue],oy=[d[1] doubleValue];NSMutableArray *items=[NSMutableArray new];unsigned met=MIN(v->count,2u);
 for(uint32_t i=0;i<m->road_count;i++){const NRRoad *r=&m->roads[i];if((r->flags&NR_NAME_ONLY)||((r->flags&NR_MINOR)&&i!=v->road))continue;
  NSMutableArray *part=nil;int last=-1;
  for(uint32_t j=0;j+1<r->count;j++){
   NRPoint a=m->points[r->first+j],b=m->points[r->first+j+1],mid={(a.x+b.x)/2,(a.y+b.y)/2};int role=-1;
   double x=a.x-ox,y=a.y-oy,xx=b.x-ox,yy=b.y-oy;BOOL in=!(MIN(x,xx)>330||MAX(x,xx)<-330||MIN(y,yy)>330||MAX(y,yy)<-330)&&Clip(&x,&y,&xx,&yy); // what a window of 320 m can show until the next scene
   if(in){
    uint32_t name=r->flags&NR_BARRED?0:nr_name_at(m,i,mid,atan2(b.x-a.x,b.y-a.y)*180/M_PI);
    if(v->state>=NR_ON_ROAD&&!(r->flags&NR_BARRED)&&(v->street?name==v->street:i==v->road))role=0;
    for(unsigned k=0;role<0&&k<met;k++){const NRJunction *q=&v->next[k];
     if(name?name==q->cross||name==q->cross_other:!(r->flags&NR_BARRED)&&!q->cross&&SegmentDistance(q->at.x,q->at.y,a.x,a.y,b.x,b.y)<=3)role=2;}
    if(role<0&&r->cls<=3)role=5;
   }
   if(role<0){part=nil;last=-1;continue;}
   NSArray *from=@[@((int)lround(x*4)),@((int)lround(y*4))],*to=@[@((int)lround(xx*4)),@((int)lround(yy*4))];
   if(role!=last||![part.lastObject isEqual:from]){part=[NSMutableArray arrayWithObject:from];last=role;
    [items addObject:@{@"points":part,@"style":@(role),@"flags":@((r->flags&NR_BRIDGE?1:0)|(r->flags&NR_TUNNEL?2:0)),@"layer":@(r->layer),@"rank":@(role*10000+MIN(9999,SegmentDistance(0,0,x,y,xx,yy)))}];}
   if(![part.lastObject isEqual:to])[part addObject:to];
  }
 }
 [items filterUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSDictionary *item,NSDictionary *bindings){return [item[@"points"] count]>=2;}]];
 [items sortUsingComparator:^NSComparisonResult(id a,id b){return [a[@"rank"] compare:b[@"rank"]];}];
 NSMutableArray *selected=Fitting(items);_scene=_scene2=nil;if(!selected.count||_generation==UINT32_MAX)return;
 [selected sortUsingComparator:^NSComparisonResult(id a,id b){NSComparisonResult c=[a[@"layer"] compare:b[@"layer"]];return c?c:[b[@"style"] compare:a[@"style"]];}]; // the own street last
 // The narrowest of three widths that holds the second street met: 101 of the map's 192 pixels lie ahead.
 double far=met?v->next[met-1].metres+5:DBL_MAX;unsigned range=far<=180*101/192.?180:far<=250*101/192.?250:320;
 NSMutableData *out=Packed(selected,++_generation,range),*v2=[out mutableCopy];uint8_t pose[12]={0};W32(pose,_generation);[v2 appendBytes:pose length:12];
 if(tnr_body_valid(TNR_SCENE,out.bytes,out.length))_scene=out;if(_scene&&tnr_body_valid(TNR_SCENE2,v2.bytes,v2.length))_scene2=v2;
}
// The streets on the map stay until the intersections they were chosen for change, or 100 m on.
- (BOOL)shows:(const NRView *)v{
 unsigned n=MIN(v->count,2u);if(!_shown.valid||_shown.count!=n||_shown.street!=v->street)return NO;
 for(unsigned i=0;i<n;i++)if(_shown.cross[i]!=v->next[i].cross||hypot(_shown.at[i].x-v->next[i].at.x,_shown.at[i].y-v->next[i].at.y)>15)return NO;
 return YES;
}
- (NSDictionary *)nearby:(NSDictionary *)frame{
 NSMutableDictionary *out=[frame mutableCopy];out[@"nearState"]=@(NR_NO_ROADS);
 NSArray *position=frame[@"tnrLocation"];if(!self.enabled||!LL(position)||!N(frame[@"tnrLocationAt"],0,DBL_MAX))return out;
 NSArray *wgs=[self wgs:position];if(!LL(wgs))return out;
 BOOL covered=[self covers:wgs]||[self loadFixture:wgs];if(![self hasCoverage:wgs margin:300]||_retile)[self request:wgs];
 if(!covered)return out;
 [self feed];NRMap map={_nearPoints.bytes,_nearRoads.bytes,(uint32_t)(_nearPoints.length/sizeof(NRPoint)),(uint32_t)(_nearRoads.length/sizeof(NRRoad)),_nearEdge};
 NSArray *xy=XY(position,_nearOrigin);NRFix fix={{[xy[0] doubleValue],[xy[1] doubleValue]},[frame[@"nearAccuracy"] doubleValue],[frame[@"navHeading"] doubleValue]};
 if(fix.heading<0)_track.way=-1; // the caller has held the last one for as long as it counts: what is remembered of it goes too
 NRView v;if(!nr_look(&map,&_track,&fix,&v))return out;
 out[@"nearState"]=@(v.state);out[@"nearStreet"]=[self nearName:v.street];if(v.state==NR_WEAK)return out; // the caller keeps what it showed
 if(v.count){out[@"nearCross"]=[self nearName:v.next[0].cross];out[@"nearMetres"]=@(v.next[0].metres);out[@"nearWays"]=@(v.next[0].arms);}
 if(v.count>1){out[@"nearThen"]=[self nearName:v.next[1].cross];out[@"nearThenMetres"]=@(v.next[1].metres);}
 if(v.state==NR_DEAD_END)out[@"nearEnd"]=@(v.end_metres);
 double now=NSProcessInfo.processInfo.systemUptime;
 if(!_scene||!_origin||Distance(position,_origin)>100||(![self shows:&v]&&now-_sceneAt>=2)){ // two seconds: a fix that flickers between two streets makes no stream of maps
  _origin=position;_route=nil;_segment=nil;_sceneAt=now;[self sceneNear:&map view:&v];
  _shown.valid=YES;_shown.count=MIN(v.count,2u);_shown.street=v.street;for(unsigned i=0;i<_shown.count;i++){_shown.cross[i]=v.next[i].cross;_shown.at[i]=v.next[i].at;}
 }
 if(!_scene)return out;
 if(v.way>=0)_nearHeading=v.way;else if(fix.heading>=0)_nearHeading=fix.heading; // not known: the map stays turned as it was
 NSArray *o=XY(_origin,_nearOrigin);NRPoint on=v.state>=NR_ON_ROAD?v.on:fix.at;double x=(on.x-[o[0] doubleValue])*4,y=(on.y-[o[1] doubleValue])*4;if(fabs(x)>2000||fabs(y)>2000)return out;
 uint8_t pose[12]={0};W32(pose,_generation);W16(pose+4,(int)lround(x));W16(pose+6,(int)lround(y));W16(pose+8,(unsigned)lround(_nearHeading)%360);
 double speed=v.way>=0?[frame[@"navSpeed"] doubleValue]:0;
 out[@"tnrScene"]=_scene;if(_scene2)out[@"tnrScene2"]=_scene2;out[@"tnrPose"]=[NSData dataWithBytes:pose length:12];out[@"tnrPoseAt"]=frame[@"tnrLocationAt"];out[@"tnrSpeed"]=@((unsigned)lround(MIN(50.0,isfinite(speed)?MAX(0.0,speed):0.0)*4));
 return out;
}
#endif
@end
