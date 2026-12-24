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
// Exits as MKDirections returned them in December 2026: the line from 240 m before Apple's junction point to 130 m after it, in metres east
// and north of it, and the side on which it leaves the line of a second route that stays on the motorway (1 right, -1 left).
typedef struct {double x,y;} XY;
typedef struct {const char *text;int side,shown;XY before[9],after[11];} Exit; // both lists end at or start from {0,0}
static const Exit Exits[]={
    {"Take exit 402 onto Embarcadero Rd",1,1,{{-179.8,156.4},{-107.1,102.8},{-27.1,37.4},{-9.1,15.6},{0,0}},{{0,0},{12.1,-14.5},{87.6,-96.1}}},                          // US-101 South
    {"Take exit 46 toward Century Blvd",1,1,{{-7.9,239.7},{-8.6,181.6},{-8,124.9},{0,0}},{{0,0},{-4.1,-18},{-4.1,-29.7},{2.5,-129.3}}},                               // I-405 South
    {"Take exit 161 onto Albro Place toward Swift Ave",1,1,{{-105.7,214.5},{-90.4,175.9},{-68.5,125.4},{-37.9,69.8},{-18.3,40.7},{-11.2,19.4},{0,0}},{{0,0},{63.2,-87.4},{77.2,-104.5}}}, // I-5 South, which curves to the left
    {"Take exit 32 toward Gardanne, Fuveau",1,1,{{212.5,-102.6},{37.2,-38},{2,-2.1},{0,0}},{{0,0},{-44.6,15.8},{-63.7,26.4},{-96.2,47.2},{-113,61.8}}},               // A 8, France: 26 degrees back to the left at the junction point
    {"Take exit 8 onto A414 toward Hemel Hempstead",-1,-1,{{177.6,-160.3},{40.9,-26.7},{0,0}},{{0,0},{-65.6,59.4},{-95.3,88.4}}},                                     // M1, Britain
    {"Take exit 11 onto A505 toward Luton(C), Dunstable(C)",-1,-1,{{102.2,-216.4},{99.6,-212.3},{73.8,-164.7},{53.9,-122.8},{36.2,-79},{20.8,-34.5},{9.8,-16.2},{0,0}},{{0,0},{-12.9,47.5},{-22.8,98.1},{-26.2,127.1}}}, // M1, which curves to the right
    {"Take the exit toward Swanscombe, Erith. Bluewater",-1,-1,{{182,156.1},{103.1,81.9},{62.2,47.6},{0,0}},{{0,0},{-5.2,-9.4},{-27.2,-34.8},{-69.6,-74.2},{-89,-94.1}}}, // M25, which curves to the right
    {"Take the exit at Oi Matsuda IC toward Odawara, Oimatsuda",-1,0,{{204.3,-125},{194.8,-120.7},{151.2,-98.8},{109,-74.7},{59.5,-43.5},{0,0}},{{0,0},{-49.8,31.2},{-70.1,43.9},{-89.8,55.8},{-102,60.4},{-113,62.7}}}, // Tomei, Japan: the line does not show the split
    {"Take exit 57 onto B297 toward Kirchheim unter Teck",1,0,{{-230.6,64.9},{-188.3,52.9},{-105.5,31.1},{-33.2,14.3},{0,0}},{{0,0},{23.8,-7.2},{33.7,-12.7},{44.2,-22.5},{48.1,-28.7},{53.4,-45.7},{54.1,-72},{44.4,-85.7},{41,-90.6},{36.9,-93.9}}}, // A8, Germany: a bend to each side
};
// The recorded line, or its mirror image, with the step before the exit cut to its last `step` metres.
static TIOGuideRoute *ExitRoute(const Exit *e,int mirror,double step,NSString *text){
    NSMutableArray *in=[NSMutableArray new],*out=[NSMutableArray new];int n=1,m=1;while(e->before[n].x||e->before[n].y)n++;while(m<11&&(e->after[m].x||e->after[m].y))m++;
    double left=step;[in addObject:P(0,0)];for(int i=n;i>0&&left>0;i--){XY a=e->before[i],b=e->before[i-1];double d=hypot(a.x-b.x,a.y-b.y),t=MIN(1,left/d);[in insertObject:P(mirror*(a.x+(b.x-a.x)*t),a.y+(b.y-a.y)*t) atIndex:0];left-=d;}
    for(int i=0;i<m;i++)[out addObject:P(mirror*e->after[i].x,e->after[i].y)];
    return [TIOGuideRoute routeWithSteps:@[Step(in,text),Step(out,@"Arrive at the destination")] expectedSeconds:30];
}
// A motorway with a radius of `radius` m from `from` m before the junction on (0: straight; above 0 it curves to the right), and an exit that
// leaves by `split` degrees from `at` m before the junction on and turns back by two thirds of that after 40 m.
static TIOGuideRoute *Curve(double radius,double from,double split,double at,NSString *text){
    NSMutableArray *in=[NSMutableArray arrayWithObject:P(0,0)],*out=[NSMutableArray new];double x=0,y=0;
    for(int m=-400;m<150;m+=5){
        double h=radius&&m>=-from?(m+from)/radius*180/M_PI:0;if(m>=-at)h+=m<40-at?split:split/3;
        x+=5*sin(h*M_PI/180);y+=5*cos(h*M_PI/180);if(m==0)[out addObject:in.lastObject];[m<0?in:out addObject:P(x,y)];
    }
    return [TIOGuideRoute routeWithSteps:@[Step(in,text),Step(out,@"Arrive at the destination")] expectedSeconds:30];
}
// Apple's sentences in Chinese, as MKDirections (MapKit of macOS 27, preferred language zh-Hans, zh-Hant and zh-Hant-HK) returned them on 2026-12-23,
// each with the trip it came from. No trip (NULL): not a recorded sentence, but the other side of a recorded one, or a name made up of
// maneuver words.
typedef struct {const char *text,*key;NSInteger icon;const char *road,*number,*trip;} Sentence;
static const Sentence Chinese[]={
    // zh-Hans
    {"驶出423B号出口，朝San Bruno、I-280方向并线进入I-380 West","exitNumber",TIOGuideIconStraight,"I-380 W","423B","US-101, San Francisco to San Jose, exit to I-280"},
    {"驶出402号出口，进入Embarcadero Rd","exitNumber",TIOGuideIconStraight,"Embarcadero Rd","402","US-101, San Francisco to San Jose"},
    {"朝裕農路方向，驶出327A号出口","exitNumber",TIOGuideIconStraight,"裕農路","327A","Kaohsiung to Tainan"},
    {"驶出176号出口","exitNumber",TIOGuideIconStraight,"","176","I-70, Denver to Vail"},
    {"靠左驶出43B号出口，朝O'Hare - Rockford方向进入Kennedy Expy、Kennedy Expwy West","exitNumber",TIOGuideIconSlightLeft,"Kennedy Expy、Kennedy Expwy W","43B","I-90, Chicago to Rockford"},
    {"驶出出口，朝Rockford、Dixon方向进入IL-2","exit",TIOGuideIconStraight,"IL-2",NULL,"I-90, Chicago to Rockford"},
    {"朝貨運及航空服務區方向驶出出口","exit",TIOGuideIconStraight,"貨運及航空服務區",NULL,"Kowloon to Hong Kong airport"},
    {"向左驶出，朝San Jose方向并线进入US-101 South","exit",TIOGuideIconSlightLeft,"US-101 S",NULL,"I-280, San Francisco to San Jose"},
    {"朝City Center、A Street方向向左驶出","exit",TIOGuideIconSlightLeft,"City Center",NULL,"I-5, Seattle to Tacoma"},
    {"靠右行驶并线进入Voie Pierre Mathis","keepRight",TIOGuideIconSlightRight,"Voie Pierre Mathis",NULL,"A 8, Nice to Aix"},
    {"靠左行驶，朝The West、Slough方向并线进入M4","keepLeft",TIOGuideIconSlightLeft,"M4",NULL,"M4, London to Bristol"},
    {"在Kennedy Expy，朝O'Hare - Rockford方向靠右行驶","keepRight",TIOGuideIconSlightRight,"Kennedy Expy",NULL,"I-90, Chicago to Rockford"},
    {"在國1靠左行驶","keepLeft",TIOGuideIconSlightLeft,"國1",NULL,"Taipei to Taoyuan"},
    {"朝Santa Clara方向靠右行驶","keepRight",TIOGuideIconSlightRight,"Santa Clara",NULL,"I-280, San Francisco to San Jose"},
    {"靠右行驶","keepRight",TIOGuideIconSlightRight,"",NULL,"New Jersey Turnpike, Newark to Trenton"},
    {"左转，并线进入I-405 South","left",TIOGuideIconLeft,"I-405 S",NULL,"I-405, Los Angeles to Irvine"},
    {"右转，朝Rockford方向进入S Main St","right",TIOGuideIconRight,"S Main St",NULL,"I-90, Chicago to Rockford"},
    {"右转进入McAllister St","right",TIOGuideIconRight,"McAllister St",NULL,"walk in San Francisco"},
    {"左转","left",TIOGuideIconLeft,"",NULL,"Kowloon to Hong Kong airport"},
    {"稍向右转，进入人行道","slightRight",TIOGuideIconSlightRight,"人行道",NULL,"walk in San Francisco"},
    {"朝The Galleries、Arnolfini M Shed方向，稍向左转","slightLeft",TIOGuideIconSlightLeft,"The Galleries",NULL,"M4, London to Bristol"},
    {"向左急转","sharpLeft",TIOGuideIconSharpLeft,"",NULL,"Taipei to Taoyuan"},
    {"在小東路132巷掉头","uturn",TIOGuideIconUTurn,"",NULL,"Kaohsiung to Tainan"},
    {"在环岛掉头","uturn",TIOGuideIconUTurn,"",NULL,"M1, London to Northampton"},
    {"驶出环岛第3个出口，朝漢莎航空膳食、佳美航空膳食方向进入航膳西路","roundabout",TIOGuideIconRoundabout,"航膳西路",NULL,"Kowloon to Hong Kong airport"},
    {"驶出环岛，进入Massachusetts Ave NW","roundabout",TIOGuideIconRoundabout,"Massachusetts Ave NW",NULL,"Washington DC"},
    {"在环岛处，朝North Wales、Chester方向并线进入M6","roundabout",TIOGuideIconRoundabout,"M6",NULL,"M6, Warrington to Birmingham"},
    {"在环岛处，右转进入Mill Road","roundabout",TIOGuideIconRoundabout,"Mill Rd",NULL,"N7, Dublin to Limerick"},
    {"在环岛处，继续前行","roundabout",TIOGuideIconRoundabout,"",NULL,"Indianapolis, Carmel"},
    {"继续前行进入Jane Addams Memorial Tollway","straight",TIOGuideIconStraight,"Jane Addams Memorial Tollway",NULL,"I-90, Chicago to Rockford"},
    {"穿过New Oxford Street并稍向左转","slightLeft",TIOGuideIconSlightLeft,"",NULL,"walk in London"},
    {"穿过添美道并继续直行","straight",TIOGuideIconStraight,"",NULL,"walk in Hong Kong"},
    {"走上楼梯并经过天桥","straight",TIOGuideIconStraight,"",NULL,"walk in Hong Kong"},
    {"向右驶出，朝San Jose方向并线进入US-101 South","exit",TIOGuideIconSlightRight,"US-101 S",NULL,NULL},
    {"靠右驶出12号出口","exitNumber",TIOGuideIconSlightRight,"","12",NULL},
    {"向右急转","sharpRight",TIOGuideIconSharpRight,"",NULL,NULL},
    {"左转进入朝阳路","left",TIOGuideIconLeft,"朝阳路",NULL,NULL},
    {"靠右行驶进入左转环岛路","keepRight",TIOGuideIconSlightRight,"左转环岛路",NULL,NULL},
    // zh-Hant
    {"從3號出口下交流道上Route 8，朝青衣、大嶼山前進","exitNumber",TIOGuideIconStraight,"Route 8","3","Kowloon to Hong Kong airport"},
    {"從17號出口下交流道進入I-39 South、US-51 South，朝Bloomington、US-20前進","exitNumber",TIOGuideIconStraight,"I-39 South、US-51 S","17","I-90, Chicago to Rockford"},
    {"從327A號出口下交流道，朝裕農路前進","exitNumber",TIOGuideIconStraight,"裕農路","327A","Kaohsiung to Tainan"},
    {"從左側的43B號出口下交流道，進入Kennedy Expy、Kennedy Expwy West，朝O'Hare - Rockford前進","exitNumber",TIOGuideIconSlightLeft,"Kennedy Expy、Kennedy Expwy W","43B","I-90, Chicago to Rockford"},
    {"下交流道，走I-90 West、I-94 West，朝Wisconsin前進","exit",TIOGuideIconStraight,"I-90 West、I-94 W",NULL,"I-90, Chicago to Rockford"},
    {"下交流道上I-70 West，朝Grand Junction前進","exit",TIOGuideIconStraight,"I-70 W",NULL,"I-70, Denver to Vail"},
    {"從出口離開，朝貨運及航空服務區前進","exit",TIOGuideIconStraight,"貨運及航空服務區",NULL,"Kowloon to Hong Kong airport"},
    {"從出口離開圓環，進入A45","exit",TIOGuideIconStraight,"A45",NULL,"M1, London to Northampton; English: Take the exit onto A45"},
    {"在左側出口下交流道上US-101 South，朝San Jose前進","exit",TIOGuideIconSlightLeft,"US-101 S",NULL,"I-280, San Francisco to San Jose"},
    {"靠右行駛上國1，朝(五股)、堤頂交流道前進","keepRight",TIOGuideIconSlightRight,"國1",NULL,"Taipei to Taichung"},
    {"靠左行駛，朝西屯前進","keepLeft",TIOGuideIconSlightLeft,"西屯",NULL,"Taipei to Taichung"},
    {"靠左行駛，進入Dale Street","keepLeft",TIOGuideIconSlightLeft,"Dale St",NULL,"M62, Manchester to Liverpool"},
    {"左轉上I-405 South","left",TIOGuideIconLeft,"I-405 S",NULL,"I-405, Los Angeles to Irvine"},
    {"右轉進入S Main St，朝Rockford前進","right",TIOGuideIconRight,"S Main St",NULL,"I-90, Chicago to Rockford"},
    {"稍向左轉上國1，朝楠梓前進","slightLeft",TIOGuideIconSlightLeft,"國1",NULL,"Kaohsiung to Tainan"},
    {"稍向右轉，進入人行道","slightRight",TIOGuideIconSlightRight,"人行道",NULL,"walk in London"},
    {"向左急轉","sharpLeft",TIOGuideIconSharpLeft,"",NULL,"I-405, Los Angeles to Irvine, exit in Long Beach"},
    {"在小東路132巷迴轉","uturn",TIOGuideIconUTurn,"",NULL,"Kaohsiung to Tainan"},
    {"在圓環迴轉","uturn",TIOGuideIconUTurn,"",NULL,"M1, London to Northampton"},
    {"從第3個出口離開圓環，進入航膳西路，朝漢莎航空膳食、佳美航空膳食前進","roundabout",TIOGuideIconRoundabout,"航膳西路",NULL,"Kowloon to Hong Kong airport"},
    {"離開圓環，進入Massachusetts Ave NW","roundabout",TIOGuideIconRoundabout,"Massachusetts Ave NW",NULL,"Washington DC"},
    {"在圓環，上M6，朝North Wales、Chester前進","roundabout",TIOGuideIconRoundabout,"M6",NULL,"M6, Warrington to Birmingham"},
    {"在圓環，繼續沿著James Watt Queensway前進，朝Masshouse、Law Courts前進","roundabout",TIOGuideIconRoundabout,"James Watt Queensway",NULL,"M6, Warrington to Birmingham"},
    {"在圓環，繼續往前走","roundabout",TIOGuideIconRoundabout,"",NULL,"Indianapolis, Carmel"},
    {"繼續往Cours des Minimes前進","straight",TIOGuideIconStraight,"Cours des Minimes",NULL,"A 8, Nice to Aix"},
    {"穿越New Oxford Street並稍向左轉","slightLeft",TIOGuideIconSlightLeft,"",NULL,"walk in London"},
    {"穿越添美道並繼續直行","straight",TIOGuideIconStraight,"",NULL,"walk in Hong Kong"},
    {"走右側階梯往上並走過橋樑","straight",TIOGuideIconStraight,"",NULL,"walk in Hong Kong"},
    {"在右側出口下交流道，朝San Jose前進","exit",TIOGuideIconSlightRight,"San Jose",NULL,NULL},
    {"從右側的12號出口下交流道","exitNumber",TIOGuideIconSlightRight,"","12",NULL},
    {"右轉進入上海路","right",TIOGuideIconRight,"上海路",NULL,NULL},
    // zh-HK
    {"從3號出口離開公路，切入Route 8往青衣、大嶼山方向行駛","exitNumber",TIOGuideIconStraight,"Route 8","3","Kowloon to Hong Kong airport"},
    {"從42A號出口離開公路，進入Hawthorne Blvd往CA-107方向行駛","exitNumber",TIOGuideIconStraight,"Hawthorne Blvd","42A","I-405, Los Angeles to Irvine, exit in Torrance"},
    {"從327A號出口離開公路，往裕農路方向行駛","exitNumber",TIOGuideIconStraight,"裕農路","327A","Kaohsiung to Tainan"},
    {"從左邊43B號出口離開公路，進入Kennedy Expy、Kennedy Expwy West，往O'Hare - Rockford方向行駛","exitNumber",TIOGuideIconSlightLeft,"Kennedy Expy、Kennedy Expwy W","43B","I-90, Chicago to Rockford"},
    {"從左邊離開公路，切入US-101 South，往San Jose方向行駛","exit",TIOGuideIconSlightLeft,"US-101 S",NULL,"I-280, San Francisco to San Jose"},
    {"離開公路，往貨運及航空服務區方向行駛","exit",TIOGuideIconStraight,"貨運及航空服務區",NULL,"Kowloon to Hong Kong airport"},
    {"靠右切入3 號幹線，往大嶼山、葵涌方向行駛","keepRight",TIOGuideIconSlightRight,"3 號幹線",NULL,"Kowloon to Hong Kong airport"},
    {"靠右往Encagnane、Centre-Ville方向行駛","keepRight",TIOGuideIconSlightRight,"Encagnane",NULL,"A 8, Nice to Aix"},
    {"靠左進入新南路二段","keepLeft",TIOGuideIconSlightLeft,"新南路二段",NULL,"Taipei to Taoyuan"},
    {"靠右","keepRight",TIOGuideIconSlightRight,"",NULL,"New Jersey Turnpike, Newark to Trenton"},
    {"轉左切入I-405 South","left",TIOGuideIconLeft,"I-405 S",NULL,"I-405, Los Angeles to Irvine"},
    {"轉右進入S Main St，往Rockford方向行駛","right",TIOGuideIconRight,"S Main St",NULL,"I-90, Chicago to Rockford"},
    {"右轉進入停車場","right",TIOGuideIconRight,"停車場",NULL,"US-101, San Francisco to San Jose"},
    {"稍向左轉，切入Kennedy Expy往Addison St方向行駛","slightLeft",TIOGuideIconSlightLeft,"Kennedy Expy",NULL,"I-90, Chicago to Rockford"},
    {"向左急轉","sharpLeft",TIOGuideIconSharpLeft,"",NULL,"I-405, Los Angeles to Irvine, exit in Long Beach"},
    {"於小東路132巷掉頭","uturn",TIOGuideIconUTurn,"",NULL,"Kaohsiung to Tainan"},
    {"於迴旋處掉頭","uturn",TIOGuideIconUTurn,"",NULL,"M1, London to Northampton"},
    {"從第三個出口離開迴旋處，進入航膳西路往漢莎航空膳食、佳美航空膳食方向行駛","roundabout",TIOGuideIconRoundabout,"航膳西路",NULL,"Kowloon to Hong Kong airport"},
    {"離開迴旋處，進入Massachusetts Ave NW","roundabout",TIOGuideIconRoundabout,"Massachusetts Ave NW",NULL,"Washington DC"},
    {"喺迴旋處，切入M6，往North Wales、Chester方向行駛","roundabout",TIOGuideIconRoundabout,"M6",NULL,"M6, Warrington to Birmingham"},
    {"喺迴旋處，繼續沿James Watt Queensway往Masshouse、Law Courts方向行駛","roundabout",TIOGuideIconRoundabout,"James Watt Queensway",NULL,"M6, Warrington to Birmingham"},
    {"喺迴旋處，轉右","roundabout",TIOGuideIconRoundabout,"",NULL,"N7, Dublin to Limerick"},
    {"繼續沿北平西路前進","straight",TIOGuideIconStraight,"北平西路",NULL,"walk in Taipei"},
    {"橫過New Oxford Street，然後稍向左轉","slightLeft",TIOGuideIconSlightLeft,"",NULL,"walk in London"},
    {"橫過添美道然後繼續直行","straight",TIOGuideIconStraight,"",NULL,"walk in Hong Kong"},
    {"行樓梯然後走過橋","straight",TIOGuideIconStraight,"",NULL,"walk in Hong Kong"},
    {"從右邊離開公路，往San Jose方向行駛","exit",TIOGuideIconSlightRight,"San Jose",NULL,NULL},
    {"從右邊12號出口離開公路","exitNumber",TIOGuideIconSlightRight,"","12",NULL},
};
static int Side(NSInteger icon){return icon==TIOGuideIconSlightRight||icon==TIOGuideIconRight||icon==TIOGuideIconSharpRight?1:icon==TIOGuideIconSlightLeft||icon==TIOGuideIconLeft||icon==TIOGuideIconSharpLeft?-1:0;}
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
    // A motorway exit without a side in its words: the side of the split, which lies near Apple's junction point, not the ramp's way back. Where
    // the line does not settle it, the straight arrow: never the wrong side. Every exit also mirrored, for the other driving side.
    for(size_t i=0;i<sizeof Exits/sizeof *Exits;i++)for(int mirror=-1;mirror<2;mirror+=2){
        const Exit *e=&Exits[i];NSString *text=@(e->text),*number=nil;TIOGuideRoute *t=ExitRoute(e,mirror,240,text);NSInteger icon=TIOGuideIcon(t,0);assert(!e->shown||e->shown==e->side);
        if(icon!=(!e->shown?TIOGuideIconStraight:mirror*e->shown>0?TIOGuideIconSlightRight:TIOGuideIconSlightLeft)){printf("%s, mirror %d: icon %ld\n",e->text,mirror,(long)icon);abort();}
        assert([TIOGuideStepKey(t,0,icon,&number) hasPrefix:@"nav.turn.exit"]);
        for(int step=5;step<240;step+=5){int side=Side(TIOGuideIcon(ExitRoute(e,mirror,step,text),0));assert(!side||side==mirror*e->side);if(step<135)assert(!side);} // a short step
        for(NSString *side in @[@"left",@"right"])for(NSString *worded in @[@"Take exit 12 on the %@ onto Main Rd",@"Exit %@ toward Main St",@"Take the %@ exit"]) // the words win
            assert(TIOGuideIcon(ExitRoute(e,mirror,240,[NSString stringWithFormat:worded,side]),0)==([side isEqual:@"left"]?TIOGuideIconSlightLeft:TIOGuideIconSlightRight));
    }
    const double radii[]={0,400,-400,700,-700,1500,-1500,4000,-4000},starts[]={400,120,80,40,0};
    for(int i=0;i<9;i++)for(int j=0;j<5;j++)for(int split=-15;split<=15;split+=30)for(int at=-20;at<=60;at+=10){
        int side=Side(TIOGuideIcon(Curve(radii[i],starts[j],split,at,@"Take exit 12"),0)),right=split>0?1:-1;assert(side==right||(!side&&fabs(radii[i])==400));
    }
    for(int i=0;i<9;i++)for(int j=0;j<5;j++)assert(TIOGuideIcon(Curve(radii[i],starts[j],0,0,@"Take the exit onto Main Rd"),0)==TIOGuideIconStraight); // the road's own curve is no side
    assert(TIOGuideIcon(Turn(8,@"Take exit 432B toward San Francisco"),0)==TIOGuideIconStraight&&TIOGuideIcon(Turn(-30,@"Take the exit"),0)==TIOGuideIconStraight&&TIOGuideIcon(Turn(8,@"Continue"),0)==TIOGuideIconStraight);
    assert(TIOGuideIcon(Turn(90,@"Take the ramp onto I-280 South"),0)==TIOGuideIconRight&&TIOGuideIcon(Turn(-90,@"Take the exit onto I-90 West"),0)==TIOGuideIconLeft); // off a street, a turn at the junction itself
    TIOGuideRoute *leave=Turn(1,@"Exit left to merge onto US-101 South toward San Jose");assert(TIOGuideIcon(leave,0)==TIOGuideIconSlightLeft&&[TIOGuideStepKey(leave,0,TIOGuideIconSlightLeft,NULL) isEqual:@"nav.turn.exit"]);
    // The same maneuvers in Chinese: the icon, the words with the exit's number, and the road or the place it leads to.
    for(size_t i=0;i<sizeof Chinese/sizeof *Chinese;i++){
        const Sentence *c=&Chinese[i];TIOGuideRoute *t=Turn(1,@(c->text));NSString *number=nil;NSInteger icon=TIOGuideIcon(t,0);NSString *key=TIOGuideStepKey(t,0,icon,&number),*road=TIOGuideManeuverRoad(t,0);
        if(icon!=c->icon||![key isEqual:[@"nav.turn." stringByAppendingString:@(c->key)]]||![road isEqual:@(c->road)]||!(c->number?[number isEqual:@(c->number)]:!number)){printf("%s: icon %ld, %s, number %s, road \"%s\"\n",c->text,(long)icon,key.UTF8String,number.UTF8String?:"-",road.UTF8String);abort();}
    }
    // An exit without a side in its words has it from the line, in Chinese too.
    assert(TIOGuideIcon(ExitRoute(&Exits[0],1,240,@"驶出402号出口，进入Embarcadero Rd"),0)==TIOGuideIconSlightRight&&TIOGuideIcon(ExitRoute(&Exits[0],-1,240,@"從402號出口下交流道，進入Embarcadero Rd"),0)==TIOGuideIconSlightLeft);
    assert([TIOGuideFullRoadName(@"右转进入Mission Street") isEqual:@"Mission Street"]&&[TIOGuideFullRoadName(@"从遮打道出发") isEqual:@"遮打道"]&&[TIOGuideFullRoadName(@"目的地在你左侧") isEqual:@""]);
    // A language that is not read here (recorded, as above): a real turn from the line, and no "Continue straight" or slight turn that may be wrong.
    for(NSString *text in @[@"Ausfahrt 7 auf Jamboree Rd nehmen",@"Prenez la sortie 7 sur Jamboree Rd",@"出口7 Jamboree Rdへ",@"Jamboree Rd 방면 7번 출구로 나가기",@"Toma la salida 7 por Jamboree Rd",@"Prendi l’uscita 7 su Jamboree Rd",@"Użyj zjazdu 7 w Jamboree Rd"]){
        TIOGuideRoute *t=Turn(1,text);assert(TIOGuideIcon(t,0)==TIOGuideIconUnknown&&[Words(t,0,TIOGuideIconUnknown,@"en") isEqual:@"Follow the route"]&&!TIOGuideManeuverRoad(t,0).length&&!TIOGuideFullRoadName(text).length);
        assert(TIOGuideIcon(Turn(90,text),0)==TIOGuideIconRight&&TIOGuideIcon(Turn(-90,text),0)==TIOGuideIconLeft);
        for(size_t i=0;i<sizeof Exits/sizeof *Exits;i++)for(int mirror=-1;mirror<2;mirror+=2)for(int step=5;step<=240;step+=5){int side=Side(TIOGuideIcon(ExitRoute(&Exits[i],mirror,step,text),0));assert(!side||side==mirror*Exits[i].side);}
    }
    // "Rotary" in a name is no roundabout.
    NSString *five=nil;TIOGuideRoute *park=Turn(1,@"Take exit 5 toward Rotary Park");assert([TIOGuideStepKey(park,0,TIOGuideIcon(park,0),&five) isEqual:@"nav.turn.exitNumber"]&&[five isEqual:@"5"]);
    assert(TIOGuideIcon(Turn(90,@"Turn right onto Rotary Dr"),0)==TIOGuideIconRight&&TIOGuideIcon(Turn(-90,@"Turn left at Rotary Park"),0)==TIOGuideIconLeft&&TIOGuideIcon(Turn(90,@"At the rotary, take the second exit onto Main St"),0)==TIOGuideIconRoundabout);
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
    puts("PASS guidance: junction dedupe, windowed snap with full-route fallback, the way back beside the way there after a U-turn, progress/ETA, >=2 upcoming points, icon bands, the side and the exit from Apple's words, the side of recorded and drawn exits on straight and curved motorways, the same from Apple's Chinese words, nothing made up in other languages, roundabout/U-turn text, English turn text, road names/abbreviation, maneuver road from the current step, heading fallback, display distance steps, reroute strikes/spacing (slower after ten, never over) and the fix's own error, arrival, standing still, simulation");
}return 0;}
