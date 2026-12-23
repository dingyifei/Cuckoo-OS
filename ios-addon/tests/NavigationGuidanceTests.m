#import "NavigationGuidance.h"
#import "TIOLanguage.h"
#include <assert.h>
#include <math.h>
static const double Lat0=37.7749,Lon0=-122.4194;
static NSArray *P(double east,double north){return @[@(Lat0+north/111319.49),@(Lon0+east/(111319.49*cos(Lat0*M_PI/180)))];}
static TIOGuideStep *Step(NSArray *points,NSString *text){return [TIOGuideStep stepWithPoints:points instructions:text];}
static BOOL Near(double a,double b,double tolerance){return fabs(a-b)<=tolerance;}
static TIOGuideRoute *Turn(double degrees,NSString *text){
    double r=degrees*M_PI/180;
    return [TIOGuideRoute routeWithSteps:@[Step(@[P(0,0),P(0,100)],text),Step(@[P(0,100),P(100*sin(r),100+100*cos(r))],@"Arrive at the destination")] expectedSeconds:200];
}
// The words of a maneuver as NavigationService.m makes them (TIONavWords).
static NSString *Words(TIOGuideRoute *route,NSInteger k,NSInteger icon,NSString *lang){
    NSString *number=@"left over",*words=TIOTextForLanguage(TIOGuideStepKey(route,k,icon,&number),lang);
    assert(!number||[words containsString:@"%@"]);words=[words stringByReplacingOccurrencesOfString:@"%@" withString:number?:@"?"];
    assert(![words hasPrefix:@"nav."]&&![words containsString:@"?"]&&[words lengthOfBytesUsingEncoding:NSUTF8StringEncoding]<48);return words;   // what a frame carries
}
int main(void){@autoreleasepool{
    // North 200 m, east 150 m, north 100 m; a zero-length MapKit start step is dropped.
    // As MKDirections returns it: each step's text is the maneuver at the END of its polyline.
    TIOGuideRoute *route=[TIOGuideRoute routeWithSteps:@[Step(@[P(0,0)],@"Start on Market Street"),Step(@[P(0,0),P(0,50),P(0,100),P(0,150),P(0,200)],@"Turn right onto Mission Street"),Step(@[P(0,200),P(150,200)],@"Turn left onto North 3rd Street toward Downtown"),Step(@[P(150,200),P(150,300)],@"The destination is on your left")] expectedSeconds:450];
    assert(route&&route.steps.count==3&&route.points.count==7&&Near(route.totalMeters,450,1));
    assert(![TIOGuideRoute routeWithSteps:@[Step(@[P(0,0)],@"")] expectedSeconds:10]);

    TIOGuideSnapResult s=TIOGuideSnap(route,[P(5,100)[0] doubleValue],[P(5,100)[1] doubleValue],0);
    assert(s.step==0&&Near(s.offRoute,5,0.5)&&Near(s.along,100,0.5)&&Near(s.bearing,0,1));
    TIOGuideProgressResult g=TIOGuideProgress(route,s);
    assert(Near(g.toManeuver,100,0.5)&&Near(g.remainingMeters,350,0.5)&&Near(g.remainingSeconds,350,0.5));
    s=TIOGuideSnap(route,[P(60,205)[0] doubleValue],[P(60,205)[1] doubleValue],0);assert(s.step==1&&Near(s.along,260,0.5)&&Near(s.bearing,90,1));
    // Outside the hinted window: falls back to the full route instead of reporting off-route.
    s=TIOGuideSnap(route,[P(150,280)[0] doubleValue],[P(150,280)[1] doubleValue],0);assert(s.step==2&&s.offRoute<0.5);
    // Inside the window: the hint keeps the result on the hinted steps.
    s=TIOGuideSnap(route,[P(10,190)[0] doubleValue],[P(10,190)[1] doubleValue],1);assert(s.step==1&&Near(s.offRoute,10,0.5));
    s=TIOGuideSnap(route,[P(300,0)[0] doubleValue],[P(300,0)[1] doubleValue],1);assert(s.offRoute>100);

    // Up a street, a U-turn, and back 12 m beside it. A position 7 m to the wrong side is nearer to the way back, but moves up the street.
    TIOGuideRoute *back=[TIOGuideRoute routeWithSteps:@[Step(@[P(0,0),P(0,600)],@"Make a U-turn"),Step(@[P(0,600),P(12,600),P(12,300)],@"The destination is on your right")] expectedSeconds:700];
    #define SNAP(route,x,y,hint,course,speed) TIOGuideSnapMoving(route,[P(x,y)[0] doubleValue],[P(x,y)[1] doubleValue],hint,course,speed)
    for(int y=20;y<=590;y+=10){s=SNAP(back,7,y,0,0,1.4);assert(s.step==0&&Near(s.offRoute,7,0.5)&&Near(s.along,y,0.5)&&TIOGuideIcon(back,s.step)==TIOGuideIconUTurn&&!TIOGuideArrived(back,s,[P(7,y)[0] doubleValue],[P(7,y)[1] doubleValue]));}
    s=SNAP(back,12,500,0,180,1.4);assert(s.step==1&&Near(s.along,712,0.5)); // on the way back
    s=SNAP(back,7,300,1,0,1.4);assert(s.step==1); // the U-turn is done: no way back to the step before it
    s=SNAP(back,45,500,0,0,1.4);assert(s.step==1&&Near(s.offRoute,33,0.5)); // too far from the way there
    const double still[][2]={{0,1},{0,0},{0,-1},{-1,1.4},{NAN,1.4},{0,NAN}};for(int i=0;i<6;i++){s=SNAP(back,7,500,0,still[i][0],still[i][1]);assert(s.step==1);} // no direction to go by: the nearest line
    // Walking back from a right-angle turn is no movement against the next step: the nearest line, as without a course.
    TIOGuideRoute *corner=Turn(90,@"Turn right onto Mission Street");s=SNAP(corner,4,97,0,180,1.4);assert(s.step==1&&Near(s.offRoute,3,0.5));s=SNAP(corner,1,60,0,180,1.4);assert(s.step==0&&Near(s.along,60,0.5));

    s=TIOGuideSnap(route,[P(0,100)[0] doubleValue],[P(0,100)[1] doubleValue],0);
    NSArray *ahead=TIOGuideUpcoming(route,s,512);assert(ahead.count==4);
    assert(TIOGuideDistance([ahead[0][0] doubleValue],[ahead[0][1] doubleValue],[P(0,100)[0] doubleValue],[P(0,100)[1] doubleValue])<0.5);
    assert([ahead.lastObject isEqual:route.points[5]]);assert(TIOGuideUpcoming(route,s,3).count==3);
    s=TIOGuideSnap(route,[P(150,300)[0] doubleValue],[P(150,300)[1] doubleValue],2);ahead=TIOGuideUpcoming(route,s,512);
    assert(ahead.count==2&&[ahead[1] isEqual:route.points.lastObject]);

    assert(TIOGuideIcon(route,0)==TIOGuideIconRight&&TIOGuideIcon(route,1)==TIOGuideIconLeft&&TIOGuideIcon(route,2)==TIOGuideIconArrive&&TIOGuideIcon(route,-1)==TIOGuideIconUnknown);
    NSDictionary *bands=@{@10:@(TIOGuideIconStraight),@(-10):@(TIOGuideIconStraight),@45:@(TIOGuideIconSlightRight),@(-45):@(TIOGuideIconSlightLeft),@90:@(TIOGuideIconRight),@(-90):@(TIOGuideIconLeft),@150:@(TIOGuideIconSharpRight),@(-150):@(TIOGuideIconSharpLeft),@178:@(TIOGuideIconUTurn)};
    for(NSNumber *deg in bands)assert(TIOGuideIcon(Turn(deg.doubleValue,@"Continue"),0)==[bands[deg] integerValue]);
    assert(TIOGuideIcon(Turn(30,@"At the roundabout, take the 2nd exit onto Oak Road"),0)==TIOGuideIconRoundabout);
    assert(TIOGuideIcon(Turn(10,@"Make a U-turn"),0)==TIOGuideIconUTurn);
    // Apple's words name the side: they win over the bend of the line, which near the junction can be slight or even the other way.
    NSDictionary *worded=@{@"Turn right onto Mission Street":@(TIOGuideIconRight),@"Take a left onto 5th Street":@(TIOGuideIconLeft),@"Take a slight right onto Pine Street":@(TIOGuideIconSlightRight),
        @"Bear left onto Main Street":@(TIOGuideIconSlightLeft),@"Keep left at the fork":@(TIOGuideIconSlightLeft),@"Make a sharp right onto Hill Road":@(TIOGuideIconSharpRight),@"Merge right onto US-101 South":@(TIOGuideIconSlightRight),
        @"Take exit 12 on the left":@(TIOGuideIconSlightLeft),@"Take the right exit toward Oakland":@(TIOGuideIconSlightRight)};
    for(NSString *text in worded)for(NSNumber *deg in @[@5,@(-30),@45,@100])assert(TIOGuideIcon(Turn(deg.doubleValue,text),0)==[worded[text] integerValue]);
    // Words that are only part of a road's name name no side.
    assert(TIOGuideIcon(Turn(2,@"Continue onto Keep Right Lane"),0)==TIOGuideIconStraight&&TIOGuideIcon(Turn(-90,@"Continue onto Turn Right Alley"),0)==TIOGuideIconLeft);
    // A motorway exit leaves at a few degrees: the side from the line further on, and the words whatever the line shows.
    assert(TIOGuideIcon(Turn(8,@"Take exit 432B toward San Francisco"),0)==TIOGuideIconSlightRight&&TIOGuideIcon(Turn(-8,@"Take the exit"),0)==TIOGuideIconSlightLeft);
    assert(TIOGuideIcon(Turn(1,@"Take exit 432B toward San Francisco"),0)==TIOGuideIconStraight&&TIOGuideIcon(Turn(8,@"Continue"),0)==TIOGuideIconStraight);
    NSDictionary *said=@{@"Take exit 432B toward San Francisco":@[@"Take exit 432B",@"从 432B 出口驶出"],@"Take exit 20a onto CA-1 South":@[@"Take exit 20A",@"从 20A 出口驶出"],@"Take exit 111A-114C onto CA-1 South":@[@"Take exit 111A-114C",@"从 111A-114C 出口驶出"],
        @"Take the exit":@[@"Take the exit",@"从出口驶出"],@"Take the ramp onto I-280 South":@[@"Take the ramp",@"进入匝道"],@"Keep right at the fork":@[@"Keep right",@"靠右行驶"],@"Keep left at the fork":@[@"Keep left",@"靠左行驶"],
        @"Turn right onto Mission Street":@[@"Turn right",@"右转"],@"At the roundabout, take the 2nd exit onto Oak Road":@[@"Enter roundabout",@"进入环岛"],@"Continue onto Exit 5 Road":@[@"Continue straight",@"直行"]};
    for(NSString *text in said){TIOGuideRoute *t=Turn(1,text);for(int i=0;i<2;i++)assert([Words(t,0,TIOGuideIcon(t,0),i?@"zh":@"en") isEqual:said[text][i]]);}
    assert([Words(route,2,TIOGuideIconArrive,@"en") isEqual:@"Arrive"]&&[Words(route,9,TIOGuideIconLeft,@"en") isEqual:@"Turn left"]&&[Words(route,0,TIOGuideIconUnknown,@"en") isEqual:@"Follow the route"]);
    assert([TIOGuideStepKey(Turn(1,@"Take exit 432B"),0,TIOGuideIconSlightRight,NULL) isEqual:@"nav.turn.exitNumber"]);
    // The road under it: the road taken, or where an exit leads.
    assert([TIOGuideManeuverRoad(Turn(5,@"Take exit 432B toward San Francisco"),0) isEqual:@"San Francisco"]&&[TIOGuideManeuverRoad(Turn(5,@"Take exit 20A onto CA-1 South toward Santa Cruz"),0) isEqual:@"CA-1 S"]&&[TIOGuideManeuverRoad(Turn(5,@"Take the exit on the left towards Main Street, then keep right"),0) isEqual:@"Main St"]);
    assert([TIOGuideManeuverRoad(Turn(5,@"Take exit 40A toward St. Louis"),0) isEqual:@"St. Louis"]&&[TIOGuideManeuverRoad(Turn(5,@"Take exit 9 toward Ft. Worth."),0) isEqual:@"Ft. Worth"]); // a full stop inside the name stays, one at the end goes
    NSDictionary *icons=@{@2:@"Turn left",@3:@"Turn right",@4:@"Slight left",@5:@"Slight right",@6:@"Sharp left",@7:@"Sharp right",@8:@"Make a U-turn",@9:@"Continue straight",@11:@"Enter roundabout",@15:@"Arrive"};
    for(NSInteger icon=0;icon<32;icon++)assert([Words(route,9,icon,@"en") isEqual:icons[@(icon)]?:@"Follow the route"]&&Words(route,9,icon,@"zh").length);

    // Driving north on step 0 the glasses show the road of the coming right turn, not the one after it.
    assert([TIOGuideManeuverRoad(route,0) isEqual:@"Mission St"]&&[TIOGuideManeuverRoad(route,1) isEqual:@"N 3rd St"]&&[TIOGuideManeuverRoad(route,2) isEqual:@""]&&[TIOGuideManeuverRoad(route,3) isEqual:@""]&&[TIOGuideManeuverRoad(route,-1) isEqual:@""]);
    assert([TIOGuideRoadName(@"Take a right onto McAllister St") isEqual:@"McAllister St"]);
    assert([TIOGuideRoadName(@"Turn right onto Mission Street") isEqual:@"Mission St"]);
    assert([TIOGuideRoadName(@"Turn left onto North 3rd Street toward Downtown") isEqual:@"N 3rd St"]);
    assert([TIOGuideRoadName(@"Continue on US-101 South.") isEqual:@"US-101 S"]);
    assert([TIOGuideRoadName(@"Arrive at the destination") isEqual:@""]&&[TIOGuideRoadName(@"Take exit 4A") isEqual:@""]&&[TIOGuideRoadName(nil) isEqual:@""]);
    assert([TIOGuideAbbreviate(@"South") isEqual:@"South"]&&[TIOGuideAbbreviate(@"Broadway") isEqual:@"Broadway"]&&[TIOGuideAbbreviate(@"Martin Luther King Jr Boulevard") isEqual:@"Martin Luther King Jr Blvd"]);

    assert(TIOGuideHeading(-1,5,90)==90&&TIOGuideHeading(180,0.5,90)==90&&TIOGuideHeading(180,5,90)==180&&TIOGuideHeading(NAN,5,450)==90);

    assert(TIOGuideRoundMeters(-3)==0&&TIOGuideRoundMeters(NAN)==0&&TIOGuideRoundMeters(42)==40&&TIOGuideRoundMeters(43)==45&&TIOGuideRoundMeters(347)==350&&TIOGuideRoundMeters(730)==750&&TIOGuideRoundMeters(1249)==1200&&TIOGuideRoundMeters(990)==1000);
    TIOGuideRerouteState r=TIOGuideRerouteInitial();
    assert(!TIOGuideShouldReroute(&r,50,0)&&!TIOGuideShouldReroute(&r,50,1)&&TIOGuideShouldReroute(&r,50,2));
    for(int t=3;t<=6;t++)assert(!TIOGuideShouldReroute(&r,50,t)); // 30 s spacing
    assert(!TIOGuideShouldReroute(&r,5,7)&&!TIOGuideShouldReroute(&r,50,33)&&!TIOGuideShouldReroute(&r,50,34)&&TIOGuideShouldReroute(&r,50,35)&&r.count==2);
    r.count=10;r.lastAt=1000;r.strikes=0;for(int t=1;t<120;t++)assert(!TIOGuideShouldReroute(&r,50,1000+t));assert(TIOGuideShouldReroute(&r,50,1120)&&r.count==11); // after ten: every 2 minutes, never over
    assert(TIOGuideFixSlack(5)==0&&TIOGuideFixSlack(20)==0&&TIOGuideFixSlack(35)==15&&TIOGuideFixSlack(80)==30&&TIOGuideFixSlack(-1)==0&&TIOGuideFixSlack(NAN)==0);

    s=TIOGuideSnap(route,[P(150,290)[0] doubleValue],[P(150,290)[1] doubleValue],2);assert(TIOGuideArrived(route,s,[P(150,290)[0] doubleValue],[P(150,290)[1] doubleValue]));
    s=TIOGuideSnap(route,[P(150,260)[0] doubleValue],[P(150,260)[1] doubleValue],2);assert(!TIOGuideArrived(route,s,[P(150,260)[0] doubleValue],[P(150,260)[1] doubleValue]));
    s=TIOGuideSnap(route,[P(0,10)[0] doubleValue],[P(0,10)[1] doubleValue],0);assert(!TIOGuideArrived(route,s,[P(150,300)[0] doubleValue],[P(150,300)[1] doubleValue]));

    TIOGuideRest rest={0,0,-1};NSArray *spot=P(0,0),*close=P(12,9),*away=P(30,0);
    assert(!TIOGuideResting(NULL,0,0,0,20,60)&&!TIOGuideResting(&rest,[spot[0] doubleValue],[spot[1] doubleValue],100,20,60)&&!TIOGuideResting(&rest,[close[0] doubleValue],[close[1] doubleValue],159,20,60)&&TIOGuideResting(&rest,[close[0] doubleValue],[close[1] doubleValue],160,20,60));
    assert(!TIOGuideResting(&rest,[away[0] doubleValue],[away[1] doubleValue],161,20,60)&&rest.since==161&&!TIOGuideResting(&rest,[spot[0] doubleValue],[spot[1] doubleValue],230,20,60)&&rest.since==230); // moved: from the start again
    TIOGuidePose pose=TIOGuideSimulate(route,0,1.4);assert(!pose.done&&Near(pose.heading,0,1)&&TIOGuideDistance(pose.lat,pose.lon,Lat0,Lon0)<0.5);
    pose=TIOGuideSimulate(route,250/1.4,1.4);assert(!pose.done&&Near(pose.heading,90,1)&&TIOGuideDistance(pose.lat,pose.lon,[P(50,200)[0] doubleValue],[P(50,200)[1] doubleValue])<0.5);
    pose=TIOGuideSimulate(route,1000,1.4);assert(pose.done&&TIOGuideDistance(pose.lat,pose.lon,[route.points.lastObject[0] doubleValue],[route.points.lastObject[1] doubleValue])<0.01);
    pose=TIOGuideSimulate(route,NAN,1.4);assert(!pose.done&&TIOGuideDistance(pose.lat,pose.lon,Lat0,Lon0)<0.5);
    puts("PASS guidance: junction dedupe, windowed snap with full-route fallback, the way back beside the way there after a U-turn, progress/ETA, >=2 upcoming points, icon bands, the side and the exit from Apple's words, roundabout/U-turn text, English turn text, road names/abbreviation, maneuver road from the current step, heading fallback, display distance steps, reroute strikes/spacing (slower after ten, never over) and the fix's own error, arrival, standing still, simulation");
}return 0;}
