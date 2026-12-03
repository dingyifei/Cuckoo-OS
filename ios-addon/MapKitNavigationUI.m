#import "MapKitNavigationUI.h"
#import "NavigationService.h"
#import "TIODesign.h"
#import "TIOLanguage.h"
#import "NavigationGuidance.h"
#import "ResearchUI.h"
#import "NativeNavigationUI.h"
#import <MapKit/MapKit.h>
#import <CoreLocation/CoreLocation.h>
#include <math.h>
// MKPlacemark is deprecated on newer SDKs but is the iOS 16 way to build a map item.
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

// TIOText with a printf template: a plain wrapper keeps clang from treating the key as the format.
static NSString *FormatText(NSString *key){return TIOText(key);}
// Text on map chrome (search, mode control, bar buttons) scales with Dynamic Type but stops growing
// at 28 pt, so the floating cards never swallow the map. Sheet text is uncapped and scrolls instead.
static UIFont *ChromeFont(TIODesignTextStyle style,UIFontWeight weight){
    UIFont *base=TIODesignFontWeight(style,weight);
    return [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody] scaledFontForFont:[base fontWithSize:TIODesignTextStyleSize(style)] maximumPointSize:28];
}
static NSString *Meters(double m){if(!isfinite(m)||m<0)return @"—";if(m>=1000)return [NSString stringWithFormat:FormatText(@"nav.unit.km"),m/1000];long r=m<50?lround(m):lround(m/10)*10;return [NSString stringWithFormat:FormatText(@"nav.unit.m"),r];}
static NSString *Minutes(double s){if(!isfinite(s)||s<0)return @"—";long m=MAX(1,lround(ceil(s/60)));return m>=60?[NSString stringWithFormat:FormatText(@"nav.unit.hmin"),m/60,m%60]:[NSString stringWithFormat:FormatText(@"nav.unit.min"),m];}
static NSString *Clock(double s){if(!isfinite(s)||s<0)return @"—";NSDateFormatter *f=[NSDateFormatter new];f.timeStyle=NSDateFormatterShortStyle;f.dateStyle=NSDateFormatterNoStyle;return [f stringFromDate:[NSDate dateWithTimeIntervalSinceNow:s]];}

// Turn wording for the screen. The glasses frame keeps its own English text (sent unchanged).
static NSString *TurnText(NSInteger icon){
    switch(icon){
        case TIOGuideIconLeft:return TIOText(@"nav.turn.left");case TIOGuideIconRight:return TIOText(@"nav.turn.right");
        case TIOGuideIconSlightLeft:return TIOText(@"nav.turn.slightLeft");case TIOGuideIconSlightRight:return TIOText(@"nav.turn.slightRight");
        case TIOGuideIconSharpLeft:return TIOText(@"nav.turn.sharpLeft");case TIOGuideIconSharpRight:return TIOText(@"nav.turn.sharpRight");
        case TIOGuideIconUTurn:return TIOText(@"nav.turn.uturn");case TIOGuideIconStraight:return TIOText(@"nav.turn.straight");
        case TIOGuideIconRoundabout:return TIOText(@"nav.turn.roundabout");case TIOGuideIconArrive:return TIOText(@"nav.turn.arrive");
        default:return TIOText(@"nav.turn.follow");
    }
}
static NSString *LensSymbol(NSInteger icon){
    switch(icon){
        case TIOGuideIconLeft:case TIOGuideIconSharpLeft:return @"arrow.turn.up.left";
        case TIOGuideIconRight:case TIOGuideIconSharpRight:return @"arrow.turn.up.right";
        case TIOGuideIconSlightLeft:return @"arrow.up.left";case TIOGuideIconSlightRight:return @"arrow.up.right";
        case TIOGuideIconUTurn:return @"arrow.uturn.left";case TIOGuideIconRoundabout:return @"arrow.triangle.turn.up.right.circle";
        case TIOGuideIconArrive:return @"mappin.and.ellipse";
        default:return @"arrow.up";
    }
}

// The phone-side picture of the glasses navigation page (docs/design-system LensPreview, 540x180
// glasses pixels): road being passed in band T, trip line in band M, arrow, distance and turn in
// band B, and the route on the right. Always lens-black with lens-* greens. It is a surrogate
// drawn with the system font, not a firmware render, and says so to VoiceOver.
@interface TIONavLensView:UIView
@property(nonatomic,copy) NSDictionary *model; // passing, trip, icon, distance, turn, road, route, here
@end
@implementation TIONavLensView
- (instancetype)initWithFrame:(CGRect)frame{self=[super initWithFrame:frame];self.contentMode=UIViewContentModeRedraw;return self;}
- (void)setModel:(NSDictionary *)model{if(_model==model||[_model isEqual:model])return;_model=[model copy];[self setNeedsDisplay];}
- (void)drawRect:(CGRect)rect{
    NSDictionary *m=self.model;CGFloat s=CGRectGetWidth(self.bounds)/TIOLensPageW;if(!m||s<=0)return;
    UIColor *full=TIODesignColor(TIODesignColorLensFull),*high=TIODesignColor(TIODesignColorLensHigh),*mid=TIODesignColor(TIODesignColorLensMid),*track=TIODesignColor(TIODesignColorLensTrack);
    NSMutableParagraphStyle *style=[NSMutableParagraphStyle new];style.lineBreakMode=NSLineBreakByTruncatingTail;
    CGFloat mapWidth=140,mapX=TIOLensCoreXEnd-mapWidth,textRight=mapX-10; // text stays left of the map column
    CGSize (^draw)(NSString *,UIFont *,UIColor *,CGFloat,CGFloat,CGFloat)=^CGSize(NSString *text,UIFont *font,UIColor *color,CGFloat x,CGFloat y,CGFloat maxX){
        NSDictionary *attributes=@{NSFontAttributeName:font,NSForegroundColorAttributeName:color,NSParagraphStyleAttributeName:style};
        CGSize size=[text sizeWithAttributes:attributes];
        [text drawInRect:CGRectMake(x*s,y*s,MAX(0,maxX-x)*s,ceil(size.height)) withAttributes:attributes];
        return CGSizeMake(MIN(size.width/s,MAX(0,maxX-x)),size.height/s);
    };
    NSString *passing=m[@"passing"];
    if(passing.length)draw(passing,TIODesignLensFont(TIOLensLabelSize,s,UIFontWeightRegular),mid,TIOLensCoreXStart,TIOLensBandTTop+(TIOLensBandTBottom-TIOLensBandTTop-TIOLensLabelLine)/2,textRight);
    NSString *trip=m[@"trip"];
    if(trip.length)draw(trip,TIODesignLensFont(TIOLensLabelSize,s,UIFontWeightRegular),high,TIOLensCoreXStart,TIOLensBandMTop+(TIOLensBandMBottom-TIOLensBandMTop-TIOLensLabelLine)/2,textRight);
    // Band B: arrow, distance and turn, the primary information lowest.
    CGFloat arrow=40,bandB=TIOLensBandBTop,x=TIOLensCoreXStart+arrow+12;
    UIImageSymbolConfiguration *config=[UIImageSymbolConfiguration configurationWithPointSize:arrow*s*0.8 weight:UIImageSymbolWeightSemibold];
    UIImage *glyph=[[UIImage systemImageNamed:LensSymbol([m[@"icon"] integerValue]) withConfiguration:config] imageWithTintColor:full renderingMode:UIImageRenderingModeAlwaysOriginal];
    if(glyph){CGSize g=glyph.size;[glyph drawInRect:CGRectMake((TIOLensCoreXStart+(arrow-g.width/s)/2)*s,(bandB+8+(arrow-g.height/s)/2)*s,g.width,g.height)];}
    NSString *distance=m[@"distance"];CGFloat turnX=x;
    if(distance.length){CGSize d=draw(distance,TIODesignLensFont(TIOLensPrimarySize,s,UIFontWeightMedium),full,x,bandB+2,textRight);turnX=x+d.width+14;}
    NSString *turn=m[@"turn"];
    if(turn.length&&turnX<textRight)draw(turn,TIODesignLensFont(TIOLensMinSize,s,UIFontWeightMedium),full,turnX,bandB+2+(TIOLensPrimaryLine-TIOLensMinLine)/2+4,textRight);
    NSString *road=m[@"road"];
    if(road.length)draw(road,TIODesignLensFont(TIOLensMinSize,s,UIFontWeightRegular),high,x,bandB+2+TIOLensPrimaryLine,textRight);
    // Right column: faint street grid with the route in full green.
    CGRect map=CGRectMake(mapX*s,(TIOLensBandTTop+8)*s,mapWidth*s,(TIOLensBandBBottom-TIOLensBandTTop-6)*s);
    CGContextRef g=UIGraphicsGetCurrentContext();CGContextSaveGState(g);CGContextClipToRect(g,map);
    [track setStroke];UIBezierPath *grid=[UIBezierPath bezierPath];grid.lineWidth=MAX(1,2*s);
    for(int i=1;i<4;i++){[grid moveToPoint:CGPointMake(CGRectGetMinX(map),CGRectGetMinY(map)+CGRectGetHeight(map)*i/4)];[grid addLineToPoint:CGPointMake(CGRectGetMaxX(map),CGRectGetMinY(map)+CGRectGetHeight(map)*i/4)];
        [grid moveToPoint:CGPointMake(CGRectGetMinX(map)+CGRectGetWidth(map)*i/4,CGRectGetMinY(map))];[grid addLineToPoint:CGPointMake(CGRectGetMinX(map)+CGRectGetWidth(map)*i/4,CGRectGetMaxY(map))];}
    [grid stroke];
    NSArray *route=m[@"route"];
    if(route.count>1){
        double minLat=90,maxLat=-90,minLon=180,maxLon=-180;
        for(NSArray *p in route){double la=[p[0] doubleValue],lo=[p[1] doubleValue];minLat=MIN(minLat,la);maxLat=MAX(maxLat,la);minLon=MIN(minLon,lo);maxLon=MAX(maxLon,lo);}
        double k=cos((minLat+maxLat)/2*M_PI/180),w=MAX((maxLon-minLon)*k,1e-9),h=MAX(maxLat-minLat,1e-9);
        CGFloat pad=10*s,fit=MIN((CGRectGetWidth(map)-2*pad)/w,(CGRectGetHeight(map)-2*pad)/h);
        CGPoint (^point)(NSArray *)=^CGPoint(NSArray *p){return CGPointMake(CGRectGetMidX(map)+([p[1] doubleValue]-(minLon+maxLon)/2)*k*fit,CGRectGetMidY(map)-([p[0] doubleValue]-(minLat+maxLat)/2)*fit);};
        UIBezierPath *line=[UIBezierPath bezierPath];line.lineWidth=MAX(1.5,4*s);line.lineJoinStyle=kCGLineJoinRound;line.lineCapStyle=kCGLineCapRound;
        NSUInteger stride=MAX(1,route.count/200);
        for(NSUInteger i=0;i<route.count;i+=stride){CGPoint p=point(route[i]);if(!i)[line moveToPoint:p];else [line addLineToPoint:p];}
        [line addLineToPoint:point(route.lastObject)];
        [full setStroke];[line stroke];
        NSArray *here=m[@"here"];
        if(here.count==2){CGPoint p=point(here);[full setFill];[[UIBezierPath bezierPathWithOvalInRect:CGRectMake(p.x-4*s,p.y-4*s,8*s,8*s)] fill];}
    }
    CGContextRestoreGState(g);
}
@end

@interface TIOMapKitNavigationPanel:UIViewController<MKMapViewDelegate,UISearchBarDelegate,MKLocalSearchCompleterDelegate,UITableViewDataSource,UITableViewDelegate,TIONavigationServiceDelegate>
@property TIONavigationService *service; // the trip and the plan live there; this page shows them and never ends a trip by closing
@property MKMapView *map;
@property UISearchBar *search;
@property UITableView *results;
@property MKLocalSearchCompleter *completer;
@property UISegmentedControl *modeControl,*sourceControl;
@property UILabel *titleLabel,*detailLabel,*metricsLabel,*glassesLabel;
@property UIButton *startButton,*stopButton,*appleMapsButton;
@property BOOL pickingStart,showingTrip;
@property MKPolyline *line;
@property MKPointAnnotation *destinationPin,*startPin,*simMarker;
@property NSTimeInterval lastUI,lastFollow,lastLabel;
// ClenchLabUI asks the page on screen for navigating (by key) to learn that navigation holds the idle timer.
@property(readonly) BOOL navigating;
// Layout: glass buttons, top card, bottom sheet. The service's state is untouched by the UI.
@property UIButton *backButton,*moreButton;
@property UIView *topCard,*sheet,*grabber,*pillHolder,*pill;
@property UIStackView *titleRow,*buttonRow,*sheetContent,*sheetFooter;
@property BOOL footnotesInContent;
@property NSLayoutConstraint *buttonRatio,*pillWidth;
@property UIScrollView *sheetScroll;
@property TIONavLensView *lensView;
@property BOOL collapsed;
@property NSString *pillKey,*menuKey;
@property NSDictionary *readyLens;
@property TIOGuideRoute *readyGuide;
@end

@implementation TIOMapKitNavigationPanel
- (BOOL)navigating{return self.service.navigating;}
- (UILabel *)label:(TIODesignTextStyle)style weight:(UIFontWeight)weight{UILabel *l=[UILabel new];l.numberOfLines=0;l.font=TIODesignFontWeight(style,weight);l.textColor=TIODesignColor(TIODesignColorLabel);l.adjustsFontForContentSizeCategory=YES;return l;}
- (UIButton *)action:(NSString *)title icon:(NSString *)icon selector:(SEL)sel role:(TIODesignButtonRole)role{
    UIButtonConfiguration *c=[UIButtonConfiguration plainButtonConfiguration];c.title=title;
    UIButton *b=[UIButton buttonWithConfiguration:c primaryAction:nil];b.translatesAutoresizingMaskIntoConstraints=NO;
    TIODesignStyleButton(b,role);
    if(icon){c=b.configuration;c.image=[UIImage systemImageNamed:icon withConfiguration:[UIImageSymbolConfiguration configurationWithTextStyle:UIFontTextStyleHeadline scale:UIImageSymbolScaleSmall]];c.imagePadding=TIOSpace1+2;b.configuration=c;}
    [b addTarget:self action:sel forControlEvents:UIControlEventTouchUpInside];return b;
}
// Floating glass surface (bar buttons, top card): bg-raised at 94%, opaque when Reduce Transparency is on.
- (void)glass:(UIView *)v radius:(CGFloat)radius{
    CGFloat alpha=UIAccessibilityIsReduceTransparencyEnabled()?1:.94;
    v.backgroundColor=[TIODesignColor(TIODesignColorBgRaised) colorWithAlphaComponent:alpha];v.layer.cornerRadius=radius;v.layer.cornerCurve=kCACornerCurveContinuous;
    v.layer.shadowColor=TIODesignColor(TIODesignColorLensBlack).CGColor;v.layer.shadowOpacity=.14;v.layer.shadowRadius=TIOSpace3+TIOSpace1+TIOSpace1;v.layer.shadowOffset=CGSizeMake(0,TIOSpace1+2);
}
- (UIButton *)glassButton:(NSString *)title symbol:(NSString *)symbol label:(NSString *)label{
    UIButtonConfiguration *c=[UIButtonConfiguration plainButtonConfiguration];
    c.image=[UIImage systemImageNamed:symbol withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:TIOSpace4+1 weight:UIImageSymbolWeightSemibold]];
    c.title=title;c.imagePadding=TIOSpace1;c.cornerStyle=UIButtonConfigurationCornerStyleCapsule;
    c.contentInsets=NSDirectionalEdgeInsetsMake(0,title?TIOSpace2:TIOSpace3,0,title?TIOSpace3:TIOSpace3);
    c.baseForegroundColor=title?TIODesignColor(TIODesignColorAccent):TIODesignColor(TIODesignColorLabel);
    c.titleTextAttributesTransformer=^NSDictionary<NSAttributedStringKey,id> *(NSDictionary<NSAttributedStringKey,id> *attributes){
        NSMutableDictionary *m=[attributes mutableCopy];m[NSFontAttributeName]=ChromeFont(TIODesignTextStyleBody,UIFontWeightRegular);return m;
    };
    UIButton *b=[UIButton buttonWithConfiguration:c primaryAction:nil];b.translatesAutoresizingMaskIntoConstraints=NO;
    [self glass:b radius:TIOHitMin/2];b.accessibilityLabel=label;
    [b.heightAnchor constraintEqualToConstant:TIOHitMin].active=YES;[b.widthAnchor constraintGreaterThanOrEqualToConstant:TIOHitMin].active=YES;
    return b;
}
- (void)styleSegments:(UISegmentedControl *)c{
    UIFont *font=ChromeFont(TIODesignTextStyleFootnote,UIFontWeightSemibold);
    [c setTitleTextAttributes:@{NSFontAttributeName:font,NSForegroundColorAttributeName:TIODesignColor(TIODesignColorLabel)} forState:UIControlStateNormal];
    [c setTitleTextAttributes:@{NSFontAttributeName:font,NSForegroundColorAttributeName:TIODesignColor(TIODesignColorLabel)} forState:UIControlStateSelected];
    [c setTitleTextAttributes:@{NSFontAttributeName:font,NSForegroundColorAttributeName:TIODesignColor(TIODesignColorLabelTertiary)} forState:UIControlStateDisabled];
    c.backgroundColor=TIODesignColor(TIODesignColorBgSunken);c.selectedSegmentTintColor=TIODesignColor(TIODesignColorBgRaised);
}
- (void)viewDidLoad{
    [super viewDidLoad];self.title=TIOText(@"hub.row.navigation");self.view.backgroundColor=TIODesignColor(TIODesignColorBg);self.view.tintColor=TIODesignColor(TIODesignColorAccent);
    // Map first: it fills the screen, and everything else floats over it.
    self.map=[MKMapView new];self.map.delegate=self;self.map.translatesAutoresizingMaskIntoConstraints=NO;self.map.showsCompass=YES;[self.view addSubview:self.map];
    [self.map addGestureRecognizer:[[UILongPressGestureRecognizer alloc]initWithTarget:self action:@selector(longPress:)]];
    UILayoutGuide *safe=self.view.safeAreaLayoutGuide;
    // Glass back and options buttons.
    self.backButton=[self glassButton:TIOText(@"hub.title") symbol:@"chevron.left" label:TIOText(@"nav.back.a11y")];
    [self.backButton addTarget:self action:@selector(backTapped) forControlEvents:UIControlEventTouchUpInside];
    self.moreButton=[self glassButton:nil symbol:@"ellipsis" label:TIOText(@"nav.options.title")];
    self.moreButton.accessibilityHint=TIOText(@"nav.options.hint");self.moreButton.showsMenuAsPrimaryAction=YES;
    [self.view addSubview:self.backButton];[self.view addSubview:self.moreButton];
    // Top card: search and the Walk/Cycle/Drive capsule. Simulate/Live lives in the options menu; the
    // source control below only holds that choice (the menu writes it) and is never shown.
    UIStackView *top=[UIStackView new];top.axis=UILayoutConstraintAxisVertical;top.spacing=TIOSpace2;top.layoutMargins=UIEdgeInsetsMake(TIOSpace2,TIOSpace2,TIOSpace2,TIOSpace2);top.layoutMarginsRelativeArrangement=YES;top.translatesAutoresizingMaskIntoConstraints=NO;
    [self glass:top radius:TIORadiusLG];self.topCard=top;
    self.search=[UISearchBar new];self.search.placeholder=TIOText(@"nav.search.placeholder");self.search.delegate=self;self.search.searchBarStyle=UISearchBarStyleMinimal;
    self.search.accessibilityLabel=TIOText(@"nav.search.a11y");
    UISearchTextField *field=self.search.searchTextField;field.font=ChromeFont(TIODesignTextStyleBody,UIFontWeightRegular);field.adjustsFontForContentSizeCategory=YES;field.textColor=TIODesignColor(TIODesignColorLabel);
    field.backgroundColor=TIODesignColor(TIODesignColorBgSunken);field.layer.cornerRadius=TIOHitMin*.4;field.layer.cornerCurve=kCACornerCurveContinuous;field.layer.masksToBounds=YES;field.tintColor=TIODesignColor(TIODesignColorAccent);
    field.attributedPlaceholder=[[NSAttributedString alloc]initWithString:TIOText(@"nav.search.placeholder") attributes:@{NSForegroundColorAttributeName:TIODesignColor(TIODesignColorLabelSecondary),NSFontAttributeName:ChromeFont(TIODesignTextStyleBody,UIFontWeightRegular)}];
    field.leftView.tintColor=TIODesignColor(TIODesignColorLabelSecondary);
    [self.search.heightAnchor constraintGreaterThanOrEqualToConstant:TIOHitMin].active=YES;[top addArrangedSubview:self.search];
    self.modeControl=[[UISegmentedControl alloc]initWithItems:@[TIOText(@"nav.mode.walk"),TIOText(@"nav.mode.cycle"),TIOText(@"nav.mode.drive")]];self.modeControl.selectedSegmentIndex=ModeWalk;
    [self.modeControl addTarget:self action:@selector(optionsChanged) forControlEvents:UIControlEventValueChanged];self.modeControl.accessibilityLabel=TIOText(@"nav.mode.a11y");
    [self styleSegments:self.modeControl];[self.modeControl.heightAnchor constraintGreaterThanOrEqualToConstant:TIOHitMin].active=YES;[top addArrangedSubview:self.modeControl];
    self.sourceControl=[[UISegmentedControl alloc]initWithItems:@[TIOText(@"nav.source.simulate"),TIOText(@"nav.source.live")]];self.sourceControl.selectedSegmentIndex=0;
    [self.view addSubview:top];
    self.results=[UITableView new];self.results.translatesAutoresizingMaskIntoConstraints=NO;self.results.dataSource=self;self.results.delegate=self;self.results.layer.cornerRadius=TIORadiusLG/2;self.results.layer.masksToBounds=YES;self.results.hidden=YES;
    self.results.backgroundColor=TIODesignColor(TIODesignColorBgRaised);self.results.separatorColor=TIODesignColor(TIODesignColorSeparator);[self.view addSubview:self.results];
    self.completer=[MKLocalSearchCompleter new];self.completer.delegate=self;self.completer.resultTypes=MKLocalSearchCompleterResultTypeAddress|MKLocalSearchCompleterResultTypePointOfInterest;
    // Bottom sheet: grabber, title and metrics with the glasses pill, lens preview, Start / Apple Maps (End while navigating), footnote.
    UIView *sheet=[UIView new];sheet.translatesAutoresizingMaskIntoConstraints=NO;sheet.backgroundColor=TIODesignColor(TIODesignColorBgRaised);self.sheet=sheet;
    sheet.layer.cornerRadius=TIORadiusLG;sheet.layer.maskedCorners=kCALayerMinXMinYCorner|kCALayerMaxXMinYCorner;sheet.layer.cornerCurve=kCACornerCurveContinuous;
    sheet.layer.shadowColor=TIODesignColor(TIODesignColorLensBlack).CGColor;sheet.layer.shadowOpacity=.12;sheet.layer.shadowRadius=TIOSpace5;sheet.layer.shadowOffset=CGSizeMake(0,-TIOSpace1);
    self.titleLabel=[self label:TIODesignTextStyleTitle3 weight:UIFontWeightSemibold];self.titleLabel.accessibilityTraits|=UIAccessibilityTraitHeader;
    self.metricsLabel=[self label:TIODesignTextStyleSubheadline weight:UIFontWeightRegular];self.metricsLabel.textColor=TIODesignColor(TIODesignColorLabelSecondary);self.metricsLabel.font=TIODesignMonospacedDigitFont(TIODesignTextStyleSubheadline);
    self.detailLabel=[self label:TIODesignTextStyleFootnote weight:UIFontWeightRegular];self.detailLabel.textColor=TIODesignColor(TIODesignColorLabelSecondary);self.detailLabel.textAlignment=NSTextAlignmentCenter;
    self.glassesLabel=[self label:TIODesignTextStyleCaption weight:UIFontWeightRegular];self.glassesLabel.textColor=TIODesignColor(TIODesignColorLabelSecondary);self.glassesLabel.textAlignment=NSTextAlignmentCenter;
        self.pillHolder=[UIView new];self.pillHolder.translatesAutoresizingMaskIntoConstraints=NO;[self.pillHolder setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];[self.pillHolder setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
    self.titleRow=[[UIStackView alloc]initWithArrangedSubviews:@[self.titleLabel,self.pillHolder]];self.titleRow.axis=UILayoutConstraintAxisHorizontal;self.titleRow.alignment=UIStackViewAlignmentTop;self.titleRow.spacing=TIOSpace2;
    [self.titleLabel setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    self.lensView=[TIONavLensView new];self.lensView.translatesAutoresizingMaskIntoConstraints=NO;TIODesignStyleLensPreview(self.lensView,@"");
    self.lensView.accessibilityHint=TIOText(@"nav.lens.approx");
    [self.lensView.heightAnchor constraintEqualToAnchor:self.lensView.widthAnchor multiplier:TIOLensPageH/TIOLensPageW].active=YES;
    self.startButton=[self action:TIOText(@"nav.start") icon:@"location.north.fill" selector:@selector(start) role:TIODesignButtonPrimary];
    self.stopButton=[self action:TIOText(@"nav.end") icon:@"stop.fill" selector:@selector(stopTapped) role:TIODesignButtonDestructive];
    self.appleMapsButton=[self action:TIOText(@"nav.appleMaps") icon:nil selector:@selector(appleMapsTapped) role:TIODesignButtonSecondary];
    self.buttonRow=[[UIStackView alloc]initWithArrangedSubviews:@[self.startButton,self.stopButton,self.appleMapsButton]];self.buttonRow.spacing=TIOSpace3;
    self.buttonRatio=[self.appleMapsButton.widthAnchor constraintEqualToAnchor:self.startButton.widthAnchor multiplier:.5];self.buttonRatio.priority=UILayoutPriorityDefaultHigh;self.buttonRatio.active=YES;
    // The details scroll; the actions (and the footnotes, until text grows large) sit in a footer under the scroll
    // view, so Start, End and Apple Maps are always on screen whatever the text size.
    UIStackView *content=[[UIStackView alloc]initWithArrangedSubviews:@[self.titleRow,self.metricsLabel,self.lensView]];self.sheetContent=content;
    content.axis=UILayoutConstraintAxisVertical;content.spacing=TIOSpace3-2;[content setCustomSpacing:2 afterView:self.titleRow];content.translatesAutoresizingMaskIntoConstraints=NO;
    UIStackView *footer=[[UIStackView alloc]initWithArrangedSubviews:@[self.buttonRow,self.detailLabel,self.glassesLabel]];self.sheetFooter=footer;
    footer.axis=UILayoutConstraintAxisVertical;footer.spacing=TIOSpace3-2;footer.translatesAutoresizingMaskIntoConstraints=NO;
    for(UIView *v in @[self.titleLabel,self.metricsLabel,self.detailLabel,self.glassesLabel])[v setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
    UIScrollView *scroll=[UIScrollView new];scroll.translatesAutoresizingMaskIntoConstraints=NO;scroll.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;scroll.alwaysBounceVertical=NO;self.sheetScroll=scroll;
    [scroll addSubview:content];[sheet addSubview:scroll];[sheet addSubview:footer];
    // The grabber's 44 pt hit area overlaps the sheet's top margin; tap or drag toggles the details.
    UIView *grabber=[UIView new];grabber.translatesAutoresizingMaskIntoConstraints=NO;self.grabber=grabber;
    UIView *bar=[UIView new];bar.translatesAutoresizingMaskIntoConstraints=NO;bar.backgroundColor=TIODesignColor(TIODesignColorSeparator);bar.layer.cornerRadius=TIORadiusXS+.5;bar.userInteractionEnabled=NO;[grabber addSubview:bar];
    grabber.isAccessibilityElement=YES;grabber.accessibilityTraits=UIAccessibilityTraitButton;
    [grabber addGestureRecognizer:[[UITapGestureRecognizer alloc]initWithTarget:self action:@selector(toggleSheet)]];
    [grabber addGestureRecognizer:[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(grabberPan:)]];
    [sheet addSubview:grabber];[self.view addSubview:sheet];
    UILayoutGuide *scrollContent=scroll.contentLayoutGuide,*scrollFrame=scroll.frameLayoutGuide;
    // Sheet height follows its content (top margin included) up to 62% of the screen, then the details scroll above the footer.
    NSLayoutConstraint *capHeight=[sheet.heightAnchor constraintLessThanOrEqualToAnchor:self.view.heightAnchor multiplier:.62];capHeight.priority=UILayoutPriorityDefaultHigh+1;
    NSLayoutConstraint *fit=[scroll.heightAnchor constraintEqualToAnchor:content.heightAnchor constant:TIOSpace6];fit.priority=UILayoutPriorityDefaultLow; // below every compression resistance: the cap shrinks the scroll view, never the content
    [NSLayoutConstraint activateConstraints:@[
        [self.map.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],[self.map.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],[self.map.topAnchor constraintEqualToAnchor:self.view.topAnchor],[self.map.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.backButton.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:TIOSpace2],[self.backButton.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [self.moreButton.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-TIOSpace2],[self.moreButton.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [top.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:TIOSpace4],[top.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-TIOSpace4],[top.topAnchor constraintEqualToAnchor:self.backButton.bottomAnchor constant:TIOSpace2],
        [self.results.leadingAnchor constraintEqualToAnchor:top.leadingAnchor],[self.results.trailingAnchor constraintEqualToAnchor:top.trailingAnchor],[self.results.topAnchor constraintEqualToAnchor:top.bottomAnchor constant:TIOSpace2],[self.results.heightAnchor constraintEqualToConstant:280],
        [sheet.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],[sheet.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],[sheet.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [sheet.topAnchor constraintGreaterThanOrEqualToAnchor:top.bottomAnchor constant:TIOSpace2],
        [scroll.leadingAnchor constraintEqualToAnchor:sheet.leadingAnchor],[scroll.trailingAnchor constraintEqualToAnchor:sheet.trailingAnchor],[scroll.topAnchor constraintEqualToAnchor:sheet.topAnchor],
        [footer.topAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:TIOSpace3-2],[footer.leadingAnchor constraintEqualToAnchor:sheet.leadingAnchor constant:TIOSpace5],[footer.trailingAnchor constraintEqualToAnchor:sheet.trailingAnchor constant:-TIOSpace5],
        [footer.bottomAnchor constraintEqualToAnchor:sheet.safeAreaLayoutGuide.bottomAnchor constant:-TIOSpace2],fit,
        capHeight,
        [content.leadingAnchor constraintEqualToAnchor:scrollContent.leadingAnchor constant:TIOSpace5],[content.trailingAnchor constraintEqualToAnchor:scrollContent.trailingAnchor constant:-TIOSpace5],
        [content.topAnchor constraintEqualToAnchor:scrollContent.topAnchor constant:TIOSpace6],[content.bottomAnchor constraintEqualToAnchor:scrollContent.bottomAnchor],
        [content.widthAnchor constraintEqualToAnchor:scrollFrame.widthAnchor constant:-2*TIOSpace5],
                [grabber.leadingAnchor constraintEqualToAnchor:sheet.leadingAnchor],[grabber.trailingAnchor constraintEqualToAnchor:sheet.trailingAnchor],[grabber.topAnchor constraintEqualToAnchor:sheet.topAnchor],[grabber.heightAnchor constraintEqualToConstant:TIOHitMin],
        [bar.centerXAnchor constraintEqualToAnchor:grabber.centerXAnchor],[bar.topAnchor constraintEqualToAnchor:grabber.topAnchor constant:TIOSpace2],[bar.widthAnchor constraintEqualToConstant:36],[bar.heightAnchor constraintEqualToConstant:5]]];
    self.pillWidth=[self.pillHolder.widthAnchor constraintLessThanOrEqualToAnchor:self.titleRow.widthAnchor multiplier:.55];self.pillWidth.active=YES;
    [self.pillHolder.widthAnchor constraintLessThanOrEqualToAnchor:self.titleRow.widthAnchor].active=YES;
    // With no trip running the service forgets the last plan and this page starts empty; during a trip it shows that trip.
    self.service=TIONavigationService.shared;[self.service attachPage:self];
    if(!self.service.navigating)self.service.note=TIOText(@"nav.hint.search");
    [self showPlan];[self adaptLayout];[self refresh];
}
// What the service already holds when the page opens during a trip: destination, simulation start and route line.
// The trip's own map views (simulation marker, following the user) come from syncTrip.
- (void)showPlan{
    TIONavigationService *s=self.service;
    if(s.destination){self.search.text=s.destinationName;self.destinationPin=[MKPointAnnotation new];self.destinationPin.coordinate=s.destination.placemark.coordinate;self.destinationPin.title=s.destinationName;[self.map addAnnotation:self.destinationPin];}
    if(s.hasSimStart){self.startPin=[MKPointAnnotation new];self.startPin.coordinate=s.simStart;self.startPin.title=TIOText(@"nav.pin.simStart");[self.map addAnnotation:self.startPin];}
    if(s.route){self.line=s.route.polyline;[self.map addOverlay:self.line level:MKOverlayLevelAboveRoads];[self.map setVisibleMapRect:self.line.boundingMapRect edgePadding:[self mapPadding] animated:NO];}
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous{
    [super traitCollectionDidChange:previous];
    if(previous.preferredContentSizeCategory!=self.traitCollection.preferredContentSizeCategory){[self styleSegments:self.modeControl];[self adaptLayout];}
    // The route stroke is resolved when the renderer is made; resolve it again when light and dark switch with the panel open.
    if(previous.userInterfaceStyle!=self.traitCollection.userInterfaceStyle&&self.line){
        MKPolylineRenderer *r=(MKPolylineRenderer *)[self.map rendererForOverlay:self.line];
        if([r isKindOfClass:MKPolylineRenderer.class]){r.strokeColor=[TIODesignColor(TIODesignColorAccent) resolvedColorWithTraitCollection:self.traitCollection];[r setNeedsDisplay];}
    }
}
// At accessibility text sizes the pill drops under the title and the buttons stack.
- (void)adaptLayout{
    BOOL large=UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
    self.titleRow.axis=large?UILayoutConstraintAxisVertical:UILayoutConstraintAxisHorizontal;self.titleRow.alignment=large?UIStackViewAlignmentFill:UIStackViewAlignmentTop;
    self.buttonRow.axis=large?UILayoutConstraintAxisVertical:UILayoutConstraintAxisHorizontal;self.buttonRow.distribution=UIStackViewDistributionFill;self.buttonRatio.active=!large;self.pillWidth.active=!large;
    // Large text: the footnotes join the scrolling details so the footer is only the buttons.
    if(large!=self.footnotesInContent){
        self.footnotesInContent=large;
        for(UIView *note in @[self.detailLabel,self.glassesLabel]){[note removeFromSuperview];[(large?self.sheetContent:self.sheetFooter) addArrangedSubview:note];}
    }
}
- (void)viewDidLayoutSubviews{
    [super viewDidLayoutSubviews];
    // The pill's word wraps instead of truncating once it has a width to wrap to.
    UIStackView *pillStack=[self.pill isKindOfClass:UIStackView.class]?(UIStackView *)self.pill:nil;UILabel *word=[pillStack.arrangedSubviews.lastObject isKindOfClass:UILabel.class]?pillStack.arrangedSubviews.lastObject:nil;
    CGFloat room=MAX(0,CGRectGetWidth(self.pillHolder.bounds)-4*TIOSpace2-TIOSpace5);
    if(word&&room>0&&fabs(word.preferredMaxLayoutWidth-room)>.5){word.preferredMaxLayoutWidth=room;[word invalidateIntrinsicContentSize];[self.pill invalidateIntrinsicContentSize];}
    // Keep Apple's attribution and the compass clear of the floating cards.
    self.map.layoutMargins=UIEdgeInsetsMake(CGRectGetMaxY(self.topCard.frame),TIOSpace2,MAX(0,CGRectGetHeight(self.view.bounds)-CGRectGetMinY(self.sheet.frame)),TIOSpace2);
}
- (UIEdgeInsets)mapPadding{
    CGFloat top=200,bottom=260;
    if(CGRectGetHeight(self.view.bounds)>200){[self.view layoutIfNeeded];top=CGRectGetMaxY(self.topCard.frame)+TIOSpace5;bottom=CGRectGetHeight(self.view.bounds)-CGRectGetMinY(self.sheet.frame)+TIOSpace5;}
    return UIEdgeInsetsMake(top,40,bottom,40);
}
- (void)backTapped{
    UINavigationController *nav=self.navigationController;
    if(nav.viewControllers.count>1)[nav popViewControllerAnimated:YES];else if(self.presentingViewController)[self dismissViewControllerAnimated:YES completion:nil];
}
- (void)toggleSheet{[self setSheetCollapsed:!self.collapsed];}
- (void)grabberPan:(UIPanGestureRecognizer *)g{
    if(g.state!=UIGestureRecognizerStateEnded)return;
    CGFloat dy=[g translationInView:self.sheet].y,vy=[g velocityInView:self.sheet].y;
    if(dy>TIOSpace5||vy>300)[self setSheetCollapsed:YES];else if(dy<-TIOSpace5||vy<-300)[self setSheetCollapsed:NO];
}
- (void)setSheetCollapsed:(BOOL)collapsed{
    if(collapsed==self.collapsed)return;self.collapsed=collapsed;
    TIODesignAnimate(.25,^{[self applySheetVisibility];[self.view layoutIfNeeded];},nil);
    self.grabber.accessibilityLabel=TIOText(collapsed?@"nav.sheet.expand":@"nav.sheet.collapse");
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification,nil);
}
- (void)applySheetVisibility{
    self.lensView.hidden=self.collapsed||!self.service.guide;self.detailLabel.hidden=self.collapsed||!self.detailLabel.text.length;
    self.glassesLabel.hidden=self.collapsed||!self.glassesLabel.text.length;
}
- (void)viewWillAppear:(BOOL)animated{
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:animated]; // the map owns the top edge
    [self.service pageWillAppear:self]; // the tick and location run while the page is on screen
}
- (void)viewDidAppear:(BOOL)animated{[super viewDidAppear:animated];[self showPendingAlert];}
- (void)viewWillDisappear:(BOOL)animated{
    [super viewWillDisappear:animated];
    if(self.isMovingFromParentViewController||self.navigationController.topViewController!=self)[self.navigationController setNavigationBarHidden:NO animated:animated];
}
- (void)viewDidDisappear:(BOOL)animated{
    [super viewDidDisappear:animated];
    // A presented alert or the lock screen is not leaving the page. Leaving it, or closing Turbo, does not end a
    // trip either: the service keeps the trip running and stops only what nothing needs.
    if(!self.isMovingFromParentViewController&&!self.isBeingDismissed&&!self.navigationController.isBeingDismissed)return;
    [self.service pageClosed];
}
- (void)alert:(NSString *)title message:(NSString *)message{UIAlertController *a=[UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];[a addAction:[UIAlertAction actionWithTitle:TIOText(@"common.ok") style:UIAlertActionStyleCancel handler:nil]];[self presentViewController:a animated:YES completion:nil];}
// The service never presents anything: an alert its trip logic left waits until this page is on screen.
- (void)showPendingAlert{
    if(!self.viewIfLoaded.window||self.presentedViewController)return;
    NSArray<NSString *> *pending=[self.service takePendingAlert];if(pending.count==2)[self alert:pending[0] message:pending[1]];
}

#pragma mark Service
- (void)navigationServiceChanged:(TIONavigationService *)service{[self refresh];}
- (void)navigationServiceTicked:(TIONavigationService *)service{
    NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    if(now-self.lastLabel>=1){self.lastLabel=now;self.glassesLabel.text=[self glassesText];} // map-saving progress
    if(now-self.lastUI>=0.5&&!service.inBackground)[self refresh];
}
- (void)navigationService:(TIONavigationService *)service simulatedTo:(CLLocationCoordinate2D)position{
    if(!self.simMarker)return;self.simMarker.coordinate=position;NSTimeInterval now=NSProcessInfo.processInfo.systemUptime;
    if(now-self.lastFollow>=1){self.lastFollow=now;[self.map setCenterCoordinate:self.simMarker.coordinate animated:YES];}
}
- (void)navigationService:(TIONavigationService *)service foundRoute:(BOOL)reroute{
    if(self.line)[self.map removeOverlay:self.line];self.line=service.route.polyline;[self.map addOverlay:self.line level:MKOverlayLevelAboveRoads];
    if(!reroute)[self.map setVisibleMapRect:self.line.boundingMapRect edgePadding:[self mapPadding] animated:YES];
}
- (void)navigationServiceFirstFix:(TIONavigationService *)service{
    if(!service.destination)[self.map setRegion:MKCoordinateRegionMakeWithDistance(service.fix.coordinate,1200,1200) animated:YES];
    if(service.destination&&!service.guide&&!service.planning&&!service.navigating)[self plan]; // destination chosen before the first fix
}
- (void)navigationService:(TIONavigationService *)service showsUserLocation:(BOOL)shows{self.map.showsUserLocation=shows;}
// The map views that belong to a running trip: the simulation marker, or following the user on a live trip. The
// controls show the trip's mode and source, as they did when it started (and when the page opens during it).
- (void)syncTrip{
    TIONavigationService *s=self.service;if(s.navigating==self.showingTrip)return;self.showingTrip=s.navigating;
    if(s.navigating){
        self.modeControl.selectedSegmentIndex=s.mode;self.sourceControl.selectedSegmentIndex=s.simulated?0:1;
        if(s.simulated){self.simMarker=[MKPointAnnotation new];self.simMarker.title=TIOText(@"nav.pin.simPosition");if(s.hasSimPosition)self.simMarker.coordinate=s.simPosition;[self.map addAnnotation:self.simMarker];}
        else [self.map setUserTrackingMode:MKUserTrackingModeFollowWithHeading animated:YES];
    }else{
        if(self.simMarker){[self.map removeAnnotation:self.simMarker];self.simMarker=nil;}
        self.map.userTrackingMode=MKUserTrackingModeNone;
    }
}

#pragma mark Destination
- (void)completerDidUpdateResults:(MKLocalSearchCompleter *)c{self.results.hidden=!c.results.count||!self.search.isFirstResponder;[self.results reloadData];if(!self.results.hidden)[self.view bringSubviewToFront:self.results];   /* the sheet is added after the table: lift the suggestions above it on short phones */}
- (void)completer:(MKLocalSearchCompleter *)c didFailWithError:(NSError *)error{self.results.hidden=YES;}
- (void)searchBar:(UISearchBar *)bar textDidChange:(NSString *)text{if(!text.length){self.results.hidden=YES;return;}self.completer.region=self.map.region;self.completer.queryFragment=text;}
- (void)searchBarSearchButtonClicked:(UISearchBar *)bar{MKLocalSearchRequest *r=[MKLocalSearchRequest new];r.naturalLanguageQuery=bar.text;r.region=self.map.region;[self runSearch:r];}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{return MIN(self.completer.results.count,(NSUInteger)8);}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
    UITableViewCell *c=[t dequeueReusableCellWithIdentifier:@"r"]?:[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"r"];
    MKLocalSearchCompletion *r=self.completer.results[p.row];c.textLabel.text=r.title;c.detailTextLabel.text=r.subtitle;TIODesignStyleRow(c);return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{[t deselectRowAtIndexPath:p animated:YES];if(p.row>=(NSInteger)self.completer.results.count)return;[self runSearch:[[MKLocalSearchRequest alloc]initWithCompletion:self.completer.results[p.row]]];}
- (void)runSearch:(MKLocalSearchRequest *)request{
    [self.search resignFirstResponder];self.results.hidden=YES;if(self.service.navigating){[self alert:TIOText(@"nav.alert.endFirst.title") message:TIOText(@"nav.alert.endFirst.dest")];return;}
    [[[MKLocalSearch alloc]initWithRequest:request] startWithCompletionHandler:^(MKLocalSearchResponse *response,NSError *error){
        MKMapItem *item=response.mapItems.firstObject;if(!item){[self alert:TIOText(@"nav.alert.noResults.title") message:TIOText(@"nav.alert.noResults.message")];return;}
        [self setDestination:item name:item.name?:TIOText(@"nav.dest.default")];
    }];
}
- (void)longPress:(UILongPressGestureRecognizer *)g{
    if(g.state!=UIGestureRecognizerStateBegan||self.service.navigating)return;
    CLLocationCoordinate2D c=[self.map convertPoint:[g locationInView:self.map] toCoordinateFromView:self.map];
    if(self.pickingStart){self.pickingStart=NO;[self.service setSimulationStart:c];self.sourceControl.selectedSegmentIndex=0;
        if(self.startPin)[self.map removeAnnotation:self.startPin];self.startPin=[MKPointAnnotation new];self.startPin.coordinate=c;self.startPin.title=TIOText(@"nav.pin.simStart");[self.map addAnnotation:self.startPin];
        if(self.service.destination)[self plan];else{self.service.note=TIOText(@"nav.note.startSet");[self refresh];}return;}
    [self setDestination:[[MKMapItem alloc]initWithPlacemark:[[MKPlacemark alloc]initWithCoordinate:c]] name:TIOText(@"nav.dest.pin")];
}
- (void)setDestination:(MKMapItem *)item name:(NSString *)name{
    [self.service setDestination:item name:name];self.search.text=name;
    if(self.destinationPin)[self.map removeAnnotation:self.destinationPin];self.destinationPin=[MKPointAnnotation new];self.destinationPin.coordinate=item.placemark.coordinate;self.destinationPin.title=name;[self.map addAnnotation:self.destinationPin];
    [self plan];
}
- (void)optionsChanged{
    TIONavigationService *s=self.service;
    if(s.navigating){self.modeControl.selectedSegmentIndex=s.mode;self.sourceControl.selectedSegmentIndex=s.simulated?0:1;[self alert:TIOText(@"nav.alert.endFirst.title") message:TIOText(@"nav.alert.endFirst.options")];return;}
    if(s.destination)[self plan];else[self refresh];
}

#pragma mark Routing
- (CLLocationCoordinate2D)originForSimulation:(BOOL)sim valid:(BOOL *)valid{
    TIONavigationService *s=self.service;
    if(sim&&s.hasSimStart){*valid=YES;return s.simStart;}
    *valid=s.fix&&fabs(s.fix.timestamp.timeIntervalSinceNow)<120;return s.fix.coordinate;
}
// Planning before a start: the page picks the origin and mode; the service finds the route (and later reroutes).
- (void)plan{
    BOOL sim=self.sourceControl.selectedSegmentIndex==0,valid=NO;CLLocationCoordinate2D from=[self originForSimulation:sim valid:&valid];
    if(!valid){self.service.note=sim?TIOText(@"nav.note.waitSim"):TIOText(@"nav.note.waitLive");[self refresh];return;}
    [self.service planFrom:from mode:self.modeControl.selectedSegmentIndex];
}
- (MKOverlayRenderer *)mapView:(MKMapView *)map rendererForOverlay:(id<MKOverlay>)overlay{
    if([overlay isKindOfClass:MKPolyline.class]){MKPolylineRenderer *r=[[MKPolylineRenderer alloc]initWithPolyline:(MKPolyline *)overlay];r.lineWidth=6;r.lineCap=kCGLineCapRound;r.lineJoin=kCGLineJoinRound;r.strokeColor=[TIODesignColor(TIODesignColorAccent) resolvedColorWithTraitCollection:self.traitCollection];return r;}
    return [[MKOverlayRenderer alloc]initWithOverlay:overlay];
}

#pragma mark Navigation
- (void)start{[self.service startSimulated:self.sourceControl.selectedSegmentIndex==0 mode:self.modeControl.selectedSegmentIndex];}
- (void)stopTapped{[self.service endTrip];}

#pragma mark Apple Maps hand-off
- (void)appleMapsTapped{
    TIONavigationService *s=self.service;
    if(s.navigating){[s openAppleMaps];return;}
    if(!s.guide||s.planning)return;
    // Start first: the glasses session can only open while this app is in front.
    self.sourceControl.selectedSegmentIndex=1;[self start];if(!s.navigating)return;
    [s openAppleMapsAfterGlasses];
}

#pragma mark UI
- (NSString *)turnTextFor:(NSDictionary *)d{
    // The glasses frame carries English wording; the screen shows the same maneuver in the UI language.
    if([d[@"turn"] isEqual:@"Rerouting…"])return TIOText(@"nav.turn.rerouting");
    return d[@"icon"]?TurnText([d[@"icon"] integerValue]):(d[@"turn"]?:TIOText(@"nav.turn.follow"));
}
- (NSString *)tripLineForSeconds:(double)sec meters:(double)meters{
    return [NSString stringWithFormat:@"%@ · %@ · %@",Minutes(sec),Meters(meters),Clock(sec)];
}
// What the lens preview shows: the live maneuver while navigating, otherwise the first maneuver of the planned route.
- (NSDictionary *)lensModel{
    TIONavigationService *s=self.service;if(!s.guide)return nil;
    NSDictionary *d=s.display;NSInteger icon=TIOGuideIconUnknown;NSString *turn=@"",*road=@"",*passing=@"";double meters=0,seconds=0,total=0;NSArray *here=nil;
    if(s.navigating&&d){
        icon=[d[@"icon"] integerValue];turn=[self turnTextFor:d];road=d[@"road"]?:@"";passing=d[@"tnrPassing"]?:@"";meters=[d[@"meters"] doubleValue];
        seconds=[d[@"remainingSeconds"] doubleValue];total=[d[@"remainingMeters"] doubleValue];here=d[@"tnrLocation"];
    }else{
        NSArray *points=s.guide.points;
        if(self.readyGuide!=s.guide||!self.readyLens){
            NSMutableDictionary *first=[NSMutableDictionary new];
            if(points.count){
                TIOGuideSnapResult snap=TIOGuideSnap(s.guide,[points[0][0] doubleValue],[points[0][1] doubleValue],0);
                TIOGuideProgressResult progress=TIOGuideProgress(s.guide,snap);
                first[@"icon"]=@(TIOGuideIcon(s.guide,snap.step));first[@"road"]=TIOGuideManeuverRoad(s.guide,snap.step)?:@"";first[@"meters"]=@(progress.toManeuver);
            }
            self.readyLens=first;self.readyGuide=s.guide;
        }
        icon=[self.readyLens[@"icon"] integerValue];turn=TurnText(icon);road=self.readyLens[@"road"]?:@"";meters=[self.readyLens[@"meters"] doubleValue];
        seconds=s.route.expectedTravelTime;total=s.route.distance;
    }
    NSString *distance=Meters(meters),*trip=[self tripLineForSeconds:seconds meters:total];
    NSString *onto=road.length?[NSString stringWithFormat:FormatText(@"nav.lens.onto"),road]:@"";
    NSMutableArray *spoken=[NSMutableArray arrayWithObjects:turn,distance,nil];if(onto.length)[spoken addObject:onto];if(passing.length)[spoken addObject:passing];
    NSMutableDictionary *m=[@{@"passing":passing,@"trip":trip,@"icon":@(icon),@"distance":distance,@"turn":turn,@"road":onto,@"summary":[spoken componentsJoinedByString:@", "]} mutableCopy];
    NSArray *route=s.guide.points;if(route.count)m[@"route"]=route;if(here.count==2)m[@"here"]=here;
    return m;
}
- (void)updateGlassesPill{
    // The pill shows a short word (it must fit at large text sizes); VoiceOver gets the full phrase.
    TIONavigationService *s=self.service;TIODesignStatus status;NSString *word,*spoken;
    if([s.glassesStatus[@"active"] boolValue]){status=TIODesignStatusOk;word=TIOText(@"nav.glasses.connected.short");spoken=TIOText(@"nav.glasses.connected");}
    else if(s.navigating){if(s.glassesTried){status=TIODesignStatusWarn;word=TIOText(@"nav.glasses.notConnected.short");spoken=TIOText(@"nav.glasses.notConnected");}else{status=TIODesignStatusNeutral;word=TIOText(@"nav.glasses.connecting.short");spoken=TIOText(@"nav.glasses.connecting");}}
    else{status=TIODesignStatusNeutral;word=TIOText(@"nav.glasses.onStart");spoken=word;}
    NSString *key=[NSString stringWithFormat:@"%ld|%@",(long)status,word];
    if([key isEqual:self.pillKey])return;self.pillKey=key;
    [self.pill removeFromSuperview];UIView *pill=TIODesignStatusPill(status,word);pill.translatesAutoresizingMaskIntoConstraints=NO;pill.accessibilityLabel=spoken;self.pill=pill;
    [self.pillHolder addSubview:pill];
    [NSLayoutConstraint activateConstraints:@[[pill.leadingAnchor constraintEqualToAnchor:self.pillHolder.leadingAnchor],[pill.trailingAnchor constraintEqualToAnchor:self.pillHolder.trailingAnchor],[pill.topAnchor constraintEqualToAnchor:self.pillHolder.topAnchor],[pill.bottomAnchor constraintEqualToAnchor:self.pillHolder.bottomAnchor]]];
}
- (void)refresh{
    TIONavigationService *s=self.service;[self syncTrip];
    self.lastUI=NSProcessInfo.processInfo.systemUptime;BOOL sim=self.sourceControl.selectedSegmentIndex==0;NSDictionary *d=s.display;
    if(s.navigating&&d){
        self.titleLabel.text=[NSString stringWithFormat:@"%@ · %@",[self turnTextFor:d],Meters([d[@"meters"] doubleValue])];
        NSString *road=d[@"road"];self.detailLabel.text=s.note?:(road.length?road:(s.simulated?TIOText(@"nav.detail.simulatedRoute"):TIOText(@"nav.turn.follow")));
        double sec=[d[@"remainingSeconds"] doubleValue];self.metricsLabel.text=[self metricsForSeconds:sec meters:[d[@"remainingMeters"] doubleValue]];
    }else if(s.guide&&!s.navigating){
        self.titleLabel.text=s.destinationName?:TIOText(@"nav.title.ready");self.detailLabel.text=s.note?:(sim?(s.hasSimStart?TIOText(@"nav.detail.simStart"):TIOText(@"nav.detail.simHere")):TIOText(@"nav.detail.live"));
        self.metricsLabel.text=[self metricsForSeconds:s.route.expectedTravelTime meters:s.route.distance];
    }else{self.titleLabel.text=s.destinationName?:TIOText(@"nav.search.placeholder");self.detailLabel.text=s.note?:@"";self.metricsLabel.text=nil;}
    self.metricsLabel.hidden=!self.metricsLabel.text.length;
    UIButtonConfiguration *c=self.startButton.configuration;c.title=s.planning?TIOText(@"nav.start.finding"):sim?TIOText(@"nav.start.simulation"):TIOText(@"nav.start");self.startButton.configuration=c;
    self.startButton.hidden=s.navigating;self.startButton.enabled=s.guide&&!s.planning;self.stopButton.hidden=!s.navigating;
    // Apple Maps only follows your real position, so the hand-off is for live routes.
    self.appleMapsButton.hidden=s.navigating?s.simulated:sim;self.appleMapsButton.enabled=s.navigating||(s.guide&&!s.planning);
    // While navigating the top card is just the search field showing the destination.
    self.modeControl.enabled=!s.navigating;self.modeControl.hidden=s.navigating;self.search.userInteractionEnabled=!s.navigating;
    self.glassesLabel.text=[self glassesText];[self updateGlassesPill];
    NSDictionary *lens=[self lensModel];self.lensView.model=lens;
    TIODesignStyleLensPreview(self.lensView,lens?[NSString stringWithFormat:FormatText(@"nav.lens.a11y"),lens[@"summary"]]:@"");
    self.grabber.accessibilityLabel=TIOText(self.collapsed?@"nav.sheet.expand":@"nav.sheet.collapse");
    [self applySheetVisibility];[self refreshMenu];[self showPendingAlert];
}
- (NSString *)metricsForSeconds:(double)sec meters:(double)meters{
    return [NSString stringWithFormat:@"%@ · %@ · %@",Minutes(sec),Meters(meters),[NSString stringWithFormat:FormatText(@"nav.metrics.arrive"),Clock(sec)]];
}
// Road-map detail under the footnote: how the street map for the glasses is doing. Empty when roads are off.
- (NSString *)glassesText{
    NSDictionary *s=self.service.glassesStatus;NSDictionary *c=self.service.roadCoverage,*t=c[@"tiles"];NSUInteger saved=[t[@"saved"] unsignedIntegerValue],wanted=[t[@"wanted"] unsignedIntegerValue];
    NSMutableArray *parts=[NSMutableArray new];
    if([s[@"active"] boolValue])[parts addObject:[NSString stringWithFormat:FormatText(@"nav.glasses.stats"),s[@"snapshots"]?:@0,s[@"maps"]?:@0]];
    if(self.service.roadsEnabled)[parts addObject:[c[@"features"] unsignedIntegerValue]?TIOText(@"nav.roads.on"):TIOText(@"nav.roads.waiting")];
    if(wanted>saved){
        NSString *saving=[NSString stringWithFormat:FormatText(@"nav.roads.saving"),(unsigned long)saved,(unsigned long)wanted];
        [parts addObject:[t[@"failed"] unsignedIntegerValue]?[NSString stringWithFormat:@"%@, %@",saving,TIOText(@"nav.roads.noSignal")]:saving];
    }else if(wanted)[parts addObject:TIOText(@"nav.roads.saved")];
    return [parts componentsJoinedByString:@" · "];
}
// Simulate/Live, nearby roads and the glasses controls live in the ⋯ menu. It is rebuilt only when what it
// offers changes, never while it is open for the same state.
- (void)refreshMenu{
    TIONavigationService *s=self.service;BOOL sim=self.sourceControl.selectedSegmentIndex==0,roads=s.roadsAllowed;
    NSString *key=[NSString stringWithFormat:@"%d%d%d%d%d%d",sim,s.navigating,s.route!=nil,s.hasSimStart,roads,TNVAlways()];
    if([key isEqual:self.menuKey])return;self.menuKey=key;
    __weak typeof(self) me=self;
    UIAction *simulate=[UIAction actionWithTitle:TIOText(@"nav.source.simulate") image:[UIImage systemImageNamed:@"play.circle"] identifier:nil handler:^(UIAction *a){me.sourceControl.selectedSegmentIndex=0;[me optionsChanged];}];
    UIAction *live=[UIAction actionWithTitle:TIOText(@"nav.source.live") image:[UIImage systemImageNamed:@"location"] identifier:nil handler:^(UIAction *a){me.sourceControl.selectedSegmentIndex=1;[me optionsChanged];}];
    simulate.state=sim?UIMenuElementStateOn:UIMenuElementStateOff;live.state=sim?UIMenuElementStateOff:UIMenuElementStateOn;
    if(s.navigating){simulate.attributes=live.attributes=UIMenuElementAttributesDisabled;}
    UIMenu *source=[UIMenu menuWithTitle:TIOText(@"nav.source.title") image:nil identifier:nil options:UIMenuOptionsDisplayInline children:@[simulate,live]];
    NSMutableArray *glasses=[NSMutableArray new];
    [glasses addObject:[UIAction actionWithTitle:TIOText(roads?@"nav.menu.roadsOff":@"nav.menu.roadsOn") image:[UIImage systemImageNamed:@"road.lanes"] identifier:nil handler:^(UIAction *a){[me toggleRoads];}]];
    [glasses addObject:[UIAction actionWithTitle:TIOText(TNVAlways()?@"nav.menu.displaySleep":@"nav.menu.displayOn") image:[UIImage systemImageNamed:@"eyeglasses"] identifier:nil handler:^(UIAction *a){TNVSetAlways(!TNVAlways());me.menuKey=nil;[me refresh];}]];
    if(s.navigating)[glasses addObject:[UIAction actionWithTitle:TIOText(@"nav.menu.reconnect") image:[UIImage systemImageNamed:@"arrow.triangle.2.circlepath"] identifier:nil handler:^(UIAction *a){[me reconnect];}]];
    NSMutableArray *route=[NSMutableArray new];
    if(!s.navigating){
        [route addObject:[UIAction actionWithTitle:TIOText(@"nav.menu.setStart") image:[UIImage systemImageNamed:@"mappin.and.ellipse"] identifier:nil handler:^(UIAction *a){me.pickingStart=YES;me.service.note=TIOText(@"nav.note.pickStart");[me refresh];}]];
        if(s.hasSimStart)[route addObject:[UIAction actionWithTitle:TIOText(@"nav.menu.simHere") image:[UIImage systemImageNamed:@"location.circle"] identifier:nil handler:^(UIAction *a){[me.service clearSimulationStart];if(me.startPin)[me.map removeAnnotation:me.startPin];me.startPin=nil;if(me.service.destination)[me plan];}]];
    }
    if(s.route)[route addObject:[UIAction actionWithTitle:TIOText(@"nav.steps.title") image:[UIImage systemImageNamed:@"list.number"] identifier:nil handler:^(UIAction *a){[me showSteps];}]];
    [route addObject:[UIAction actionWithTitle:TIOText(@"nav.menu.notes") image:[UIImage systemImageNamed:@"info.circle"] identifier:nil handler:^(UIAction *a){[me alert:TIOText(@"nav.options.title") message:TIOText(@"nav.options.message")];}]];
    self.moreButton.menu=[UIMenu menuWithTitle:TIOText(@"nav.options.title") children:@[source,[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:glasses],[UIMenu menuWithTitle:@"" image:nil identifier:nil options:UIMenuOptionsDisplayInline children:route]]];
}
- (void)toggleRoads{
    if(self.service.roadsAllowed){[self.service setRoadsAllowed:NO];[self refresh];return;}
    UIAlertController *a=[UIAlertController alertControllerWithTitle:TIOText(@"nav.roads.title") message:TIOText(@"nav.roads.message") preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:TIOText(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
    [a addAction:[UIAlertAction actionWithTitle:TIOText(@"nav.roads.allow") style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){[self.service setRoadsAllowed:YES];[self refresh];}]];
    [self presentViewController:a animated:YES completion:nil];
}
- (void)reconnect{
    if(![self.service reconnect])[self alert:TIOText(@"nav.alert.busy.title") message:TIOText(@"nav.alert.busy.message")];
}
- (void)showSteps{
    NSMutableArray *lines=[NSMutableArray new];
    for(MKRouteStep *s in self.service.route.steps){if(!s.instructions.length)continue;[lines addObject:[NSString stringWithFormat:@"%lu. %@ · %@",(unsigned long)lines.count+1,s.instructions,Meters(s.distance)]];if(lines.count>=40)break;}
    [self alert:TIOText(@"nav.steps.title") message:lines.count?[lines componentsJoinedByString:@"\n"]:TIOText(@"nav.steps.none")];
}
@end

UIViewController *TIOMapKitNavigationController(void){return [TIOMapKitNavigationPanel new];}
