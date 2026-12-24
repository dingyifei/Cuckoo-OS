#import "NavigationGuidance.h"
#include <math.h>
const double TIOGuideOffRouteMeters=40,TIOGuideArriveMeters=25;
static const double MetersPerDegree=111319.49;
static double Bearing(double lat1,double lon1,double lat2,double lon2){double x=(lon2-lon1)*cos((lat1+lat2)*M_PI/360),y=lat2-lat1;double b=atan2(x,y)*180/M_PI;return b<0?b+360:b;}
static double Delta(double from,double to){double d=fmod(to-from+540,360)-180;return d==-180?180:d;}
double TIOGuideDistance(double lat1,double lon1,double lat2,double lon2){double x=(lon2-lon1)*MetersPerDegree*cos((lat1+lat2)*M_PI/360),y=(lat2-lat1)*MetersPerDegree;return hypot(x,y);}
static BOOL LatLon(id p){return [p isKindOfClass:NSArray.class]&&[p count]==2&&[p[0] isKindOfClass:NSNumber.class]&&[p[1] isKindOfClass:NSNumber.class]&&isfinite([p[0] doubleValue])&&isfinite([p[1] doubleValue])&&fabs([p[0] doubleValue])<=85&&fabs([p[1] doubleValue])<=180;}

@interface TIOGuideRoute()
@property(readonly) const double *lat,*lon,*cum;
- (NSUInteger)startOf:(NSInteger)step;
- (NSUInteger)endOf:(NSInteger)step;
- (NSInteger)stepForSegment:(NSUInteger)segment;
- (TIOGuidePose)poseAt:(double)meters;
@end

static NSString *English(NSString *text);
@interface TIOGuideStep()
@property(readonly) NSString *said; // the instructions in English (English); nil: in a language that is not read here
@end
@implementation TIOGuideStep
+ (instancetype)stepWithPoints:(NSArray *)points instructions:(NSString *)instructions{
    TIOGuideStep *s=[self new];s->_points=[points copy]?:@[];s->_instructions=[instructions isKindOfClass:NSString.class]?[instructions copy]:@"";s->_said=English(s->_instructions);return s;
}
@end

@implementation TIOGuideRoute{
    NSMutableData *_lat,*_lon,*_cum,*_start,*_end;
}
+ (instancetype)routeWithSteps:(NSArray<TIOGuideStep *> *)input expectedSeconds:(double)seconds{
    TIOGuideRoute *r=[self new];NSMutableArray *steps=[NSMutableArray new],*points=[NSMutableArray new];
    NSMutableData *lat=[NSMutableData new],*lon=[NSMutableData new],*start=[NSMutableData new];
    for(TIOGuideStep *step in input){
        NSUInteger first=NSNotFound,added=0;
        for(NSArray *p in step.points){
            if(!LatLon(p))continue;double a=[p[0] doubleValue],o=[p[1] doubleValue];
            // Consecutive steps share their junction point; keep one copy.
            if(points.count&&TIOGuideDistance(a,o,[points.lastObject[0] doubleValue],[points.lastObject[1] doubleValue])<0.5){if(first==NSNotFound)first=points.count-1;continue;}
            if(first==NSNotFound)first=points.count;
            [points addObject:@[@(a),@(o)]];[lat appendBytes:&a length:sizeof a];[lon appendBytes:&o length:sizeof o];added++;
        }
        if(!r->_initialRoad.length)r->_initialRoad=TIOGuideFullRoadName(step.instructions);
        if(!added||points.count<2)continue; // Zero-length steps carry no geometry.
        [steps addObject:step];[start appendBytes:&first length:sizeof first];
    }
    if(steps.count<1||points.count<2)return nil;
    NSUInteger n=points.count,k=steps.count;const double *la=lat.bytes,*lo=lon.bytes;NSMutableData *cum=[NSMutableData dataWithLength:n*sizeof(double)];double *c=cum.mutableBytes;
    for(NSUInteger i=1;i<n;i++)c[i]=c[i-1]+TIOGuideDistance(la[i-1],lo[i-1],la[i],lo[i]);
    NSMutableData *end=[NSMutableData dataWithLength:k*sizeof(NSUInteger)];NSUInteger *e=end.mutableBytes;const NSUInteger *s=start.bytes;
    for(NSUInteger i=0;i<k;i++)e[i]=i+1<k?s[i+1]:n-1;
    r->_steps=steps;r->_points=points;r->_lat=lat;r->_lon=lon;r->_cum=cum;r->_start=start;r->_end=end;r->_totalMeters=c[n-1];r->_expectedSeconds=isfinite(seconds)&&seconds>0?seconds:0;return r;
}
- (const double *)lat{return _lat.bytes;}
- (const double *)lon{return _lon.bytes;}
- (const double *)cum{return _cum.bytes;}
- (NSUInteger)startOf:(NSInteger)step{return ((const NSUInteger *)_start.bytes)[step];}
- (NSUInteger)endOf:(NSInteger)step{return ((const NSUInteger *)_end.bytes)[step];}
- (NSInteger)stepForSegment:(NSUInteger)segment{for(NSInteger k=(NSInteger)_steps.count-1;k>=0;k--)if([self startOf:k]<=segment)return k;return 0;}
- (TIOGuidePose)poseAt:(double)meters{
    const double *la=self.lat,*lo=self.lon,*c=self.cum;NSUInteger n=_points.count,lo_=0,hi=n-1;meters=MAX(0,MIN(_totalMeters,meters));
    while(hi-lo_>1){NSUInteger mid=(lo_+hi)/2;if(c[mid]<=meters)lo_=mid;else hi=mid;}
    double len=c[hi]-c[lo_],t=len>0?(meters-c[lo_])/len:0;
    return (TIOGuidePose){la[lo_]+(la[hi]-la[lo_])*t,lo[lo_]+(lo[hi]-lo[lo_])*t,Bearing(la[lo_],lo[lo_],la[hi],lo[hi]),meters>=_totalMeters};
}
@end

static TIOGuideSnapResult SnapRange(TIOGuideRoute *r,double lat,double lon,NSUInteger from,NSUInteger to){
    const double *la=r.lat,*lo=r.lon,*c=r.cum;double k=cos(lat*M_PI/180)*MetersPerDegree;
    TIOGuideSnapResult best={0,from,INFINITY,0,lat,lon,0};
    for(NSUInteger i=from;i<to&&i+1<r.points.count;i++){
        double ax=(lo[i]-lon)*k,ay=(la[i]-lat)*MetersPerDegree,bx=(lo[i+1]-lon)*k,by=(la[i+1]-lat)*MetersPerDegree,dx=bx-ax,dy=by-ay,den=dx*dx+dy*dy;
        double t=den>0?MAX(0,MIN(1,-(ax*dx+ay*dy)/den)):0,d=hypot(ax+dx*t,ay+dy*t);
        if(d<best.offRoute){best.offRoute=d;best.segment=i;best.along=c[i]+(c[i+1]-c[i])*t;best.lat=la[i]+(la[i+1]-la[i])*t;best.lon=lo[i]+(lo[i+1]-lo[i])*t;best.bearing=Bearing(la[i],lo[i],la[i+1],lo[i+1]);}
    }
    best.step=[r stepForSegment:best.segment];return best;
}
TIOGuideSnapResult TIOGuideSnap(TIOGuideRoute *r,double lat,double lon,NSInteger hint){
    NSInteger last=(NSInteger)r.steps.count-1;
    if(hint>=0&&hint<=last){TIOGuideSnapResult near=SnapRange(r,lat,lon,[r startOf:hint],[r endOf:MIN(hint+1,last)]);if(near.offRoute<=TIOGuideOffRouteMeters)return near;}
    return SnapRange(r,lat,lon,0,r.points.count-1);
}
TIOGuideSnapResult TIOGuideSnapMoving(TIOGuideRoute *r,double lat,double lon,NSInteger hint,double course,double speed){
    TIOGuideSnapResult s=TIOGuideSnap(r,lat,lon,hint);
    if(hint<0||s.step!=hint+1||!isfinite(course)||course<0||!isfinite(speed)||speed<=1||fabs(Delta(s.bearing,course))<=120)return s;
    TIOGuideSnapResult here=SnapRange(r,lat,lon,[r startOf:hint],[r endOf:hint]);
    return here.offRoute<=TIOGuideOffRouteMeters?here:s;
}
TIOGuideProgressResult TIOGuideProgress(TIOGuideRoute *r,TIOGuideSnapResult s){
    double remaining=MAX(0,r.totalMeters-s.along),maneuver=MAX(0,r.cum[[r endOf:s.step]]-s.along);
    return (TIOGuideProgressResult){maneuver,remaining,r.totalMeters>0?r.expectedSeconds*remaining/r.totalMeters:0};
}
NSArray *TIOGuideUpcoming(TIOGuideRoute *r,TIOGuideSnapResult s,NSUInteger max){
    max=MAX(2,max);NSInteger last=(NSInteger)r.steps.count-1;NSUInteger stop=[r endOf:MIN(s.step+1,last)];
    NSMutableArray *out=[NSMutableArray arrayWithObject:@[@(s.lat),@(s.lon)]];
    for(NSUInteger i=s.segment+1;i<=stop&&out.count<max;i++)if(TIOGuideDistance(r.lat[i],r.lon[i],[out.lastObject[0] doubleValue],[out.lastObject[1] doubleValue])>=0.5)[out addObject:r.points[i]];
    if(out.count<2){NSUInteger n=r.points.count;return @[r.points[n-2],r.points[n-1]];}
    return out;
}
// What MapKit's English text says about the maneuver itself, before the road's name ("onto ...", "toward ...").
static NSRegularExpression *Pattern(NSString *p){return [NSRegularExpression regularExpressionWithPattern:p options:NSRegularExpressionCaseInsensitive error:nil];}
static NSString *Group(NSString *text,NSTextCheckingResult *m,NSUInteger i){NSRange r=m?[m rangeAtIndex:i]:NSMakeRange(NSNotFound,0);return r.location==NSNotFound?@"":[text substringWithRange:r].lowercaseString;}
// MapKit answers in the app's language, and what follows reads English. A Chinese sentence becomes the English one for the same maneuver, in the three
// ways Apple has of saying it: zh-Hans, zh-Hant (Taiwan) and zh-HK. The whole sentence has to have a known form, because the name of a road or place
// can hold any of these words. The forms come from recorded answers (tests/NavigationGuidanceTests.m). nil: none of them.
static NSString *Part(NSString *text,NSTextCheckingResult *m,NSString *name){NSRange r=[m rangeWithName:name];return r.location==NSNotFound?@"":[text substringWithRange:r];}
static NSString *FromChinese(NSString *text){
    static NSArray *heads;static NSRegularExpression *plain,*ahead,*circle,*uturn,*start,*cross,*other;static dispatch_once_t once;dispatch_once(&once,^{
        #define NUMBER @"([0-9][0-9A-Za-z/-]*)"
        #define EXIT_END @"(?:号出口|號出口(?:下交流道|離開公路))"
        heads=@[@[@"稍向([左右])[转轉]",@"Take a slight $1 turn"],@[@"向([左右])急[转轉]",@"Take a sharp $1 turn"],@[@"(?:([左右])[转轉]|轉([左右]))",@"Turn $1$2"],
            @[@"(?:靠([左右])驶出|從([左右])(?:側的|邊))" NUMBER EXIT_END,@"Take exit $3 on the $1$2"],@[@"(?:驶出|從)" NUMBER EXIT_END,@"Take exit $1"],
            @[@"(?:向([左右])驶出|在([左右])側出口下交流道|從([左右])邊離開公路)",@"Exit $1$2$3"],
            @[@"(?:驶出环岛(?:第[^，]{1,3}个出口)?|(?:從第[^，]{1,3}個出口)?離開(?:圓環|迴旋處))",@"At the roundabout, take the exit"],
            @[@"(?:驶出出口|下交流道|離開公路|從出口離開(?:圓環)?)",@"Take the exit"],@[@"靠([左右])(?:行[驶駛])?",@"Keep $1"],@[@"(?:继续前行|繼續前進|繼續往前走|繼續(?=沿|往))",@"Continue"]]; // the last form only before a road
        #undef NUMBER
        #undef EXIT_END
        NSMutableArray *forms=[NSMutableArray new];for(NSArray *h in heads)[forms addObject:h[0]];NSString *any=[NSString stringWithFormat:@"(?<head>%@)",[forms componentsJoinedByString:@"|"]];
        // "從出口離開圓環，進入A45" is Apple's Taiwan text for "Take the exit onto A45", also where there is no roundabout.
        // The road and where it leads follow the maneuver; in zh-Hans the place can also stand before it: "朝Santa Clara方向靠右行驶".
        plain=Pattern([NSString stringWithFormat:@"^%@?，?(?:朝(?<first>.+?)方向)?(?:并线)?(?:(?:进入|進入|切入|上|走|沿著?)(?<road>.+?)(?:前進)?)?(?:，?[朝往](?<last>.+?)(?:方向行駛|前進))?$",any]);
        ahead=Pattern([NSString stringWithFormat:@"^(?:在(?<road>.+?)，?)?(?:朝(?<first>.+?)方向，?)?%@$",any]);
        circle=Pattern(@"^(?:在环岛处|在圓環|喺迴旋處)，(?<rest>.+)$");uturn=Pattern(@"^(?:[在於].+)?(?:掉[头頭]|迴轉)$");start=Pattern(@"^[从從於](?<road>.+?)(?:出[发發]|開始路線)$");
        cross=Pattern(@"^(?:穿过|穿越|橫過).+(?:并|並|，然後)(?<head>稍向[左右][转轉])$");
        other=Pattern(@"^(?:穿过|穿過|穿越|橫過|经过|走[上下左右过過楼樓階]|行[右左樓]|搭|目的地在|到达|到達|抵達|请准备|準備|前往|往.+方向前進$|沿路前進$)");});
    NSString *(^english)(NSString *)=^NSString *(NSString *head){
        for(NSArray *h in heads){NSString *said=[head stringByReplacingOccurrencesOfString:[NSString stringWithFormat:@"^%@$",h[0]] withString:h[1] options:NSRegularExpressionSearch range:NSMakeRange(0,head.length)];
            if(![said isEqual:head])return [[said stringByReplacingOccurrencesOfString:@"左" withString:@"left"] stringByReplacingOccurrencesOfString:@"右" withString:@"right"];}
        return @"Continue";};
    NSTextCheckingResult *(^match)(NSRegularExpression *)=^(NSRegularExpression *form){return [form firstMatchInString:text options:0 range:NSMakeRange(0,text.length)];};
    NSTextCheckingResult *m=match(circle);
    if(m){NSString *rest=FromChinese(Part(text,m,@"rest"))?:@"Continue";return [@"At the roundabout, " stringByAppendingString:rest];}
    if(match(uturn))return @"Make a U-turn";
    if((m=match(start)))return [@"Start on " stringByAppendingString:Part(text,m,@"road")];
    if((m=match(cross)))return [@"Cross and " stringByAppendingString:english(Part(text,m,@"head"))];
    if(match(other))return @"Continue";
    NSString *link=@" onto ";if(!(m=match(plain))){link=@" on ";m=match(ahead);}if(!m)return nil;
    NSString *head=Part(text,m,@"head"),*road=Part(text,m,@"road"),*first=Part(text,m,@"first"),*toward=first.length||link.length==4?first:Part(text,m,@"last");
    if([head isEqual:@"繼續"]&&!road.length){road=toward;toward=@"";} // "繼續往Market St前進"
    NSString *said=english(head);
    if(road.length)said=[said stringByAppendingFormat:@"%@%@",link,road];
    if(toward.length)said=[said stringByAppendingFormat:@" toward %@",[toward stringByReplacingOccurrencesOfString:@"、" withString:@", "]];
    return said;
}
static NSString *English(NSString *text){
    static NSRegularExpression *english;static dispatch_once_t once;dispatch_once(&once,^{english=Pattern(@"^(?:$|(?:turn|take|keep|continue|merge|exit|make|use|at|enter|bear|stay|slight|sharp|hard|head|follow|proceed|go|start|walk|cross|ride|arrive|the destination|prepare)\\b)");});
    return [english firstMatchInString:text options:0 range:NSMakeRange(0,text.length)]?text:FromChinese(text);
}
static NSString *ManeuverWords(NSString *text){
    for(NSString *cut in @[@" onto ",@" toward"]){NSRange c=[text rangeOfString:cut options:NSCaseInsensitiveSearch];if(c.location!=NSNotFound)text=[text substringToIndex:c.location];}
    return text;
}
static BOOL AtCircle(NSString *text){ // "Turn right onto Rotary Dr" and "Turn left at Rotary Park" are none
    static NSRegularExpression *circle;static dispatch_once_t once;dispatch_once(&once,^{circle=Pattern(@"\\b(?:the|a) (?:roundabout|traffic circle|rotary)\\b");});
    NSString *words=ManeuverWords(text);return [circle firstMatchInString:words options:0 range:NSMakeRange(0,words.length)]!=nil;
}
// A motorway exit or ramp: 1 exit, 2 ramp, 0 neither. "Exit left" is one; "Take the 2nd exit" of a roundabout is not.
static int LeavesRoad(NSString *text){
    static NSRegularExpression *leave;static dispatch_once_t once;dispatch_once(&once,^{leave=Pattern(@"\\btake (?:the )?(?:(?:left|right|next) )?(exit|ramp|off-ramp|on-ramp)\\b|^(exit) (?:left|right)\\b");});
    if(AtCircle(text))return 0;NSString *words=ManeuverWords(text);NSTextCheckingResult *m=[leave firstMatchInString:words options:0 range:NSMakeRange(0,words.length)];
    return !m?0:[Group(words,m,1) hasSuffix:@"ramp"]?2:1;
}
// The icon those words name, or -1: "Turn right", "Take a slight left", "Bear right", "Keep left at the fork", "Take the exit on the right".
static NSInteger WordedIcon(NSString *text){
    static NSRegularExpression *side,*exitSide;static dispatch_once_t once;dispatch_once(&once,^{
        side=Pattern(@"\\b(slight|sharp|hard|bear|keep|stay|merge|turn|take a|make a)\\s+(?:(slight|sharp|hard)\\s+)?(left|right)\\b");
        exitSide=Pattern(@"\\b(?:exit|ramp)\\b.*\\bon (?:the|your) (left|right)\\b|\\b(left|right) (?:exit|ramp)\\b|^exit (left|right)\\b");});
    NSString *words=ManeuverWords(text);NSRange all=NSMakeRange(0,words.length);
    if(LeavesRoad(text)){
        NSTextCheckingResult *m=[exitSide firstMatchInString:words options:0 range:all];NSString *s=Group(words,m,1);if(!s.length)s=Group(words,m,2);if(!s.length)s=Group(words,m,3);
        if(s.length)return [s isEqual:@"left"]?TIOGuideIconSlightLeft:TIOGuideIconSlightRight;
    }
    NSTextCheckingResult *m=[side firstMatchInString:words options:0 range:all];if(!m)return -1;
    NSString *verb=Group(words,m,1),*how=Group(words,m,2);BOOL left=[Group(words,m,3) isEqual:@"left"];
    if([@[@"slight",@"bear",@"keep",@"stay",@"merge"] containsObject:verb]||[how isEqual:@"slight"])return left?TIOGuideIconSlightLeft:TIOGuideIconSlightRight;
    if([@[@"sharp",@"hard"] containsObject:verb]||how.length)return left?TIOGuideIconSharpLeft:TIOGuideIconSharpRight;
    return left?TIOGuideIconLeft:TIOGuideIconRight;
}
NSString *TIOGuideManeuverRoad(TIOGuideRoute *r,NSInteger k){
    if(k<0||k>=(NSInteger)r.steps.count)return @"";NSString *text=r.steps[k].said?:@"",*road=TIOGuideRoadName(text);if(road.length)return road;
    static NSRegularExpression *toward;static dispatch_once_t once;dispatch_once(&once,^{toward=Pattern(@"\\btowards? ([^,;]+)");}); // a full stop can be part of the name: "St. Louis"
    NSTextCheckingResult *m=[toward firstMatchInString:text options:0 range:NSMakeRange(0,text.length)];
    return m?TIOGuideAbbreviate([[text substringWithRange:[m rangeAtIndex:1]] stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" ."]]):@"";
}
NSString *TIOGuideStepKey(TIOGuideRoute *r,NSInteger k,NSInteger icon,NSString **exitNumber){
    if(exitNumber)*exitNumber=nil;
    NSString *plain=TIOGuideTurnKey(icon);if(k<0||k>=(NSInteger)r.steps.count||icon==TIOGuideIconArrive||icon==TIOGuideIconUnknown)return plain;
    NSString *text=r.steps[k].said?:@"",*words=ManeuverWords(text);NSRange all=NSMakeRange(0,words.length);
    static NSRegularExpression *number,*keep;static dispatch_once_t once;dispatch_once(&once,^{number=Pattern(@"\\bexit ([0-9]+[a-z]?(?:[-/][0-9a-z]{1,4})?)\\b");keep=Pattern(@"\\bkeep (left|right)\\b");});
    int leaves=LeavesRoad(text);
    if(leaves==1){NSString *n=Group(words,[number firstMatchInString:words options:0 range:all],1).uppercaseString;if(!n.length)return /*i18n:id*/@"nav.turn.exit";if(exitNumber)*exitNumber=n;return /*i18n:id*/@"nav.turn.exitNumber";}
    if(leaves==2)return /*i18n:id*/@"nav.turn.ramp";
    NSString *side=AtCircle(text)?@"":Group(words,[keep firstMatchInString:words options:0 range:all],1);
    return !side.length?plain:[side isEqual:@"left"]?/*i18n:id*/@"nav.turn.keepLeft":/*i18n:id*/@"nav.turn.keepRight";
}
static double Heading(TIOGuideRoute *r,double from,double to){TIOGuidePose a=[r poseAt:from],b=[r poseAt:to];return Bearing(a.lat,a.lon,b.lat,b.lon);}
// The side on which an exit leaves the road at `junction`: 1 right, -1 left, 0 when the line does not settle it. start and end: metres along
// the route where this step begins and the next one ends.
// A split is a short bend out of the road's direction and back, within some tens of metres of Apple's junction point, on either side of it. The
// road's own curve bends one way only, and the bend back is no exit to the other side. So: the piece of 20 or 40 m that differs most from the
// 40 m before it and the 40 m after it, both the same way. Two such pieces to opposite sides are the split and what the ramp does next; the
// first one counts, unless it is the smaller.
static const double ExitStep=140; // a shorter step does not show all of the split
static int ExitSide(TIOGuideRoute *r,double start,double junction,double end){
    double most[2]={0,0},where[2]={0,0};if(junction-start<ExitStep)return 0;
    for(int length=20;length<=40;length+=20)for(int at=-100;at+length<=60;at+=5){
        double from=junction+at,to=from+length;if(to+40>end)break;
        double h=Heading(r,from,to),out=Delta(Heading(r,from-40,from),h),back=Delta(Heading(r,to,to+40),h);if(out*back<=0)continue;
        int side=out>0;double size=MIN(fabs(out),fabs(back));if(size>most[side]){most[side]=size;where[side]=at;}
    }
    int side=most[1]>=most[0];double size=most[side],other=most[!side];
    return size>=5&&(size>=2*other||where[side]<where[!side])?(side?1:-1):0;
}
NSInteger TIOGuideIcon(TIOGuideRoute *r,NSInteger k){
    NSInteger last=(NSInteger)r.steps.count-1;if(k<0)return TIOGuideIconUnknown;if(k>=last)return TIOGuideIconArrive;
    NSString *text=r.steps[k].said,*next=text.lowercaseString; // MapKit: a step's text is the maneuver at its end
    BOOL unread=!text;if(unread)text=next=@"";
    if([next containsString:@"u-turn"]||[next containsString:@"make a u"])return TIOGuideIconUTurn;
    if(AtCircle(text))return TIOGuideIconRoundabout;
    NSInteger worded=WordedIcon(text);if(worded>=0)return worded;
    double junction=r.cum[[r endOf:k]],stepStart=r.cum[[r startOf:k]],nextEnd=r.cum[[r endOf:k+1]];
    double inFrom=MAX(stepStart,junction-20),outTo=MIN(nextEnd,junction+20);
    if(junction-inFrom<1||outTo-junction<1)return unread?TIOGuideIconUnknown:TIOGuideIconStraight;
    TIOGuidePose a=[r poseAt:inFrom],b=[r poseAt:junction],c=[r poseAt:outTo];
    double d=Delta(Bearing(a.lat,a.lon,b.lat,b.lon),Bearing(b.lat,b.lon,c.lat,c.lon)),m=fabs(d);BOOL right=d>0;
    if(LeavesRoad(text)){ // the bend at the junction itself can be the ramp's way back; only a turn off a street is a side of its own. No side: the words ("Take exit 432B") must do
        int side=ExitSide(r,stepStart,junction,nextEnd);
        if(m<45)return !side?TIOGuideIconStraight:side>0?TIOGuideIconSlightRight:TIOGuideIconSlightLeft;
        if(side&&(side>0)!=right)return TIOGuideIconStraight;
    }
    // In another language this can be an exit, so neither "Continue straight" nor a slight turn that the line does not settle.
    if(unread&&m<45&&(m<20||junction-stepStart<ExitStep||ExitSide(r,stepStart,junction,nextEnd)==(right?-1:1)))return TIOGuideIconUnknown;
    if(m<20)return TIOGuideIconStraight;if(m<60)return right?TIOGuideIconSlightRight:TIOGuideIconSlightLeft;
    if(m<135)return right?TIOGuideIconRight:TIOGuideIconLeft;if(m<=170)return right?TIOGuideIconSharpRight:TIOGuideIconSharpLeft;
    return TIOGuideIconUTurn;
}
NSString *TIOGuideTurnKey(NSInteger icon){
    switch(icon){
        case TIOGuideIconLeft:return /*i18n:id*/@"nav.turn.left";case TIOGuideIconRight:return /*i18n:id*/@"nav.turn.right";
        case TIOGuideIconSlightLeft:return /*i18n:id*/@"nav.turn.slightLeft";case TIOGuideIconSlightRight:return /*i18n:id*/@"nav.turn.slightRight";
        case TIOGuideIconSharpLeft:return /*i18n:id*/@"nav.turn.sharpLeft";case TIOGuideIconSharpRight:return /*i18n:id*/@"nav.turn.sharpRight";
        case TIOGuideIconUTurn:return /*i18n:id*/@"nav.turn.uturn";case TIOGuideIconStraight:return /*i18n:id*/@"nav.turn.straight";
        case TIOGuideIconRoundabout:return /*i18n:id*/@"nav.turn.roundabout";case TIOGuideIconArrive:return /*i18n:id*/@"nav.turn.arrive";
        default:return /*i18n:id*/@"nav.turn.follow";
    }
}
NSString *TIOGuideRoadName(NSString *text){return TIOGuideAbbreviate(TIOGuideFullRoadName(text));}
NSString *TIOGuideFullRoadName(NSString *text){
    if(![text isKindOfClass:NSString.class]||!(text=English(text)).length)return @"";NSRange at=NSMakeRange(NSNotFound,0);
    for(NSString *key in @[@" onto ",@" on "]){at=[text rangeOfString:key options:NSCaseInsensitiveSearch|NSBackwardsSearch];if(at.location!=NSNotFound)break;}
    if(at.location==NSNotFound)return @"";NSString *name=[text substringFromIndex:NSMaxRange(at)];
    if([name.lowercaseString hasPrefix:@"your "]||[name.lowercaseString hasPrefix:@"the left"]||[name.lowercaseString hasPrefix:@"the right"])return @""; // "The destination is on your left"
    for(NSString *cut in @[@" toward",@" towards",@", then"]){NSRange c=[name rangeOfString:cut options:NSCaseInsensitiveSearch];if(c.location!=NSNotFound)name=[name substringToIndex:c.location];}
    static NSRegularExpression *distanceSuffix;static dispatch_once_t once;dispatch_once(&once,^{distanceSuffix=[NSRegularExpression regularExpressionWithPattern:@" for (?:about )?[0-9]+(?:[.,][0-9]+)?\\s*(?:miles?|mi|meters?|metres?|m|kilometers?|kilometres?|km|feet|ft|yards?|yd|minutes?|mins?|seconds?|secs?)\\b" options:NSRegularExpressionCaseInsensitive error:nil];});
    NSTextCheckingResult *suffix=[distanceSuffix firstMatchInString:name options:0 range:NSMakeRange(0,name.length)];if(suffix)name=[name substringToIndex:suffix.range.location];
    name=[name stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" .,;"]];
    return [name.lowercaseString hasPrefix:@"the destination"]?@"":name;
}
NSString *TIOGuideAbbreviate(NSString *name){
    if(![name isKindOfClass:NSString.class])return @"";
    static NSDictionary *map;static dispatch_once_t once;dispatch_once(&once,^{map=@{@"street":@"St",@"avenue":@"Ave",@"road":@"Rd",@"boulevard":@"Blvd",@"drive":@"Dr",@"highway":@"Hwy",@"lane":@"Ln",@"parkway":@"Pkwy",@"court":@"Ct",@"place":@"Pl",@"terrace":@"Ter",@"expressway":@"Expy",@"freeway":@"Fwy",@"square":@"Sq",@"north":@"N",@"south":@"S",@"east":@"E",@"west":@"W",@"northeast":@"NE",@"northwest":@"NW",@"southeast":@"SE",@"southwest":@"SW"};});
    NSArray *words=[name componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceCharacterSet];NSMutableArray *out=[NSMutableArray new];
    for(NSString *w in words){if(!w.length)continue;NSString *short_=words.count>1?map[w.lowercaseString]:nil;[out addObject:short_?:w];}
    return [out componentsJoinedByString:@" "];
}
double TIOGuideHeading(double course,double speed,double segmentBearing){
    double h=isfinite(course)&&course>=0&&isfinite(speed)&&speed>1?course:segmentBearing;h=fmod(h,360);return h<0?h+360:h;
}
long TIOGuideRoundMeters(double meters){
    if(!isfinite(meters)||meters<=0)return 0;double step=meters<100?5:meters<500?10:meters<1000?50:100;return lround(meters/step)*(long)step;
}
TIOGuideRerouteState TIOGuideRerouteInitial(void){return (TIOGuideRerouteState){0,0,-INFINITY};}
BOOL TIOGuideShouldReroute(TIOGuideRerouteState *s,double offRoute,double now){
    if(!s)return NO;s->strikes=offRoute>TIOGuideOffRouteMeters?s->strikes+1:0;
    if(s->strikes<3||now-s->lastAt<(s->count<10?30:120))return NO;
    s->strikes=0;s->count++;s->lastAt=now;return YES;
}
double TIOGuideFixSlack(double accuracy){return isfinite(accuracy)?MAX(0,MIN(30,accuracy-20)):0;}
BOOL TIOGuideArrived(TIOGuideRoute *r,TIOGuideSnapResult s,double lat,double lon){
    NSArray *end=r.points.lastObject;return s.step==(NSInteger)r.steps.count-1&&TIOGuideDistance(lat,lon,[end[0] doubleValue],[end[1] doubleValue])<=TIOGuideArriveMeters;
}
BOOL TIOGuideResting(TIOGuideRest *s,double lat,double lon,double now,double radius,double seconds){
    if(!s)return NO;if(s->since<0||TIOGuideDistance(lat,lon,s->lat,s->lon)>radius){*s=(TIOGuideRest){lat,lon,now};return NO;}
    return now-s->since>=seconds;
}
TIOGuidePose TIOGuideSimulate(TIOGuideRoute *r,double elapsed,double mps){
    double d=isfinite(elapsed)&&isfinite(mps)?MAX(0,elapsed*mps):0;return [r poseAt:d];
}
