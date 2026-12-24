#import "MapKitNavigationUI.h"
#import "NavigationService.h"
#import "NavigationTrace.h"
#import "TIODesign.h"
#import "TIOKit.h"
#import "TIOConfirm.h"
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
// Distance, time and turn wording come from the service, which shares them with the trip summary other screens show.
static NSString *Meters(double m){return TIONavMeters(m);}
static NSString *Minutes(double s){return TIONavMinutes(s);}
static NSString *TurnText(NSInteger icon){return TIONavTurnText(icon);}
static NSString *Clock(double s){if(!isfinite(s)||s<0)return @"—";NSDateFormatter *f=[NSDateFormatter new];f.timeStyle=NSDateFormatterShortStyle;f.dateStyle=NSDateFormatterNoStyle;return [f stringFromDate:[NSDate dateWithTimeIntervalSinceNow:s]];}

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

// The Options group in the sheet: kit rows in a table that does not scroll and is as tall as its rows, so the sheet's
// details scroll it with the rest.
@interface TIONavOptionsTable:UITableView
@end
@implementation TIONavOptionsTable
- (void)setContentSize:(CGSize)size{BOOL changed=!CGSizeEqualToSize(size,self.contentSize);[super setContentSize:size];if(changed)[self invalidateIntrinsicContentSize];}
- (CGSize)intrinsicContentSize{return CGSizeMake(UIViewNoIntrinsicMetric,self.contentSize.height);}
@end
// The simulation start's choice page. Choosing Point on map while it is already the choice picks a new point, so the
// current option answers too (the kit's page calls back only on a change).
@interface TIONavStartChoice:TIOKitChoiceController
@property(nonatomic,copy) void(^again)(NSInteger index);
@end
@implementation TIONavStartChoice
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
    BOOL same=p.row==self.model.current&&[self.model canChoose:p.row];void(^again)(NSInteger)=self.again;
    [super tableView:t didSelectRowAtIndexPath:p];if(same&&again)again(p.row);
}
@end

@interface TIOMapKitNavigationPanel:UIViewController<MKMapViewDelegate,UISearchBarDelegate,MKLocalSearchCompleterDelegate,UITableViewDataSource,UITableViewDelegate,TIONavigationServiceDelegate>
@property TIONavigationService *service; // the trip and the plan live there; this page shows them and never ends a trip by closing
@property MKMapView *map;
@property UISearchBar *search;
@property UITableView *results;
@property MKLocalSearchCompleter *completer;
@property MKLocalSearch *finding;   // the destination search whose answer still counts
@property UISegmentedControl *modeControl;
// Options: Position, the simulation start (Simulate only, before a trip), nearby roads, the map without a route and the glasses display, as rows
// that show their state. The table is rebuilt only when what it shows changes.
@property UIStackView *optionsGroup;
@property UILabel *optionsHeader,*optionsFooter;
@property TIONavOptionsTable *optionsTable;
@property NSArray<NSString *> *optionKeys;
@property NSString *optionsKey;
@property UILabel *titleLabel,*detailLabel,*metricsLabel,*glassesLabel;
@property UIButton *startButton,*stopButton,*appleMapsButton,*nearbyButton;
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
@property NSLayoutConstraint *buttonRatio,*pillWidth,*pillStart,*pillEnd,*restHeight;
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
    c.backgroundColor=TIODesignColor(TIODesignColorBgSunken);   // the selected segment keeps the system's colour: bg-raised is darker than the track in dark, and looked like a hole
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
    self.moreButton=[self glassButton:nil symbol:@"ellipsis" label:TIOText(@"nav.more")];
    self.moreButton.showsMenuAsPrimaryAction=YES;
    [self.view addSubview:self.backButton];[self.view addSubview:self.moreButton];
    // Top card: search and the Walk/Cycle/Drive capsule. Simulate/Live is the Position row in the sheet.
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
    [self.view addSubview:top];
    self.results=[UITableView new];self.results.translatesAutoresizingMaskIntoConstraints=NO;self.results.dataSource=self;self.results.delegate=self;self.results.layer.cornerRadius=TIORadiusLG/2;self.results.layer.masksToBounds=YES;self.results.hidden=YES;
    self.results.backgroundColor=TIODesignColor(TIODesignColorBgRaised);self.results.separatorColor=TIODesignColor(TIODesignColorSeparator);[self.view addSubview:self.results];
    self.completer=[MKLocalSearchCompleter new];self.completer.delegate=self;self.completer.resultTypes=MKLocalSearchCompleterResultTypeAddress|MKLocalSearchCompleterResultTypePointOfInterest;
    // Bottom sheet: grabber, title and metrics with the glasses pill, Options, lens preview, Start / Apple Maps (End while
    // navigating), footnote. It is the page's own surface (bg), so the Options rows stand out as a group, as on a settings page.
    UIView *sheet=[UIView new];sheet.translatesAutoresizingMaskIntoConstraints=NO;sheet.backgroundColor=TIODesignColor(TIODesignColorBg);self.sheet=sheet;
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
    self.nearbyButton=[self action:TIOText(@"nav.near.show") icon:@"mappin.and.ellipse" selector:@selector(nearbyTapped) role:TIODesignButtonSecondary];
    self.buttonRow=[[UIStackView alloc]initWithArrangedSubviews:@[self.startButton,self.stopButton,self.appleMapsButton]];self.buttonRow.spacing=TIOSpace3;
    self.buttonRatio=[self.appleMapsButton.widthAnchor constraintEqualToAnchor:self.startButton.widthAnchor multiplier:.5];self.buttonRatio.priority=UILayoutPriorityDefaultHigh;self.buttonRatio.active=YES;
    // The details scroll; the actions (and the footnotes, until text grows large) sit in a footer under the scroll
    // view, so Start, End and Apple Maps are always on screen whatever the text size.
    [self buildOptions];
    // Options come before the lens preview, so the settings' state is on screen at rest (as drawn) and the preview is one scroll away.
    UIStackView *content=[[UIStackView alloc]initWithArrangedSubviews:@[self.titleRow,self.metricsLabel,self.optionsGroup,self.lensView]];self.sheetContent=content;
    content.axis=UILayoutConstraintAxisVertical;content.spacing=TIOSpace3-2;[content setCustomSpacing:2 afterView:self.titleRow];[content setCustomSpacing:TIOSpace5 afterView:self.optionsGroup];content.translatesAutoresizingMaskIntoConstraints=NO;
    UIStackView *footer=[[UIStackView alloc]initWithArrangedSubviews:@[self.nearbyButton,self.buttonRow,self.detailLabel,self.glassesLabel]];self.sheetFooter=footer;
    footer.axis=UILayoutConstraintAxisVertical;footer.spacing=TIOSpace3-2;footer.translatesAutoresizingMaskIntoConstraints=NO;
    for(UIView *v in @[self.titleLabel,self.metricsLabel,self.detailLabel,self.glassesLabel,self.optionsHeader,self.optionsFooter,self.optionsTable])[v setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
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
    NSLayoutConstraint *fit=[scroll.heightAnchor constraintEqualToAnchor:content.heightAnchor constant:TIOSpace6-TIOSpace5];fit.priority=UILayoutPriorityDefaultLow; // below every compression resistance: the cap shrinks the scroll view, never the content
    // The sheet rests at the end of the Options group (viewDidLayoutSubviews sets where): every row and the footer show, the map keeps its room.
    self.restHeight=[scroll.heightAnchor constraintLessThanOrEqualToConstant:10000];self.restHeight.priority=UILayoutPriorityDefaultLow+1;self.restHeight.active=YES;
    [NSLayoutConstraint activateConstraints:@[
        [self.map.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],[self.map.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],[self.map.topAnchor constraintEqualToAnchor:self.view.topAnchor],[self.map.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.backButton.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:TIOSpace2],[self.backButton.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [self.moreButton.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-TIOSpace2],[self.moreButton.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [top.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:TIOSpace4],[top.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-TIOSpace4],[top.topAnchor constraintEqualToAnchor:self.backButton.bottomAnchor constant:TIOSpace2],
        [self.results.leadingAnchor constraintEqualToAnchor:top.leadingAnchor],[self.results.trailingAnchor constraintEqualToAnchor:top.trailingAnchor],[self.results.topAnchor constraintEqualToAnchor:top.bottomAnchor constant:TIOSpace2],[self.results.heightAnchor constraintEqualToConstant:280],
        [sheet.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],[sheet.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],[sheet.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [sheet.topAnchor constraintGreaterThanOrEqualToAnchor:top.bottomAnchor constant:TIOSpace2],
        // The details scroll in a view that starts under the grabber's bar (8 to 13 pt down), so scrolled content is clipped
        // below it and never drawn under it; with the content 4 pt further down, the title sits space-6 down as before.
        [scroll.leadingAnchor constraintEqualToAnchor:sheet.leadingAnchor],[scroll.trailingAnchor constraintEqualToAnchor:sheet.trailingAnchor],[scroll.topAnchor constraintEqualToAnchor:sheet.topAnchor constant:TIOSpace5],
        [footer.topAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:TIOSpace3-2],[footer.leadingAnchor constraintEqualToAnchor:sheet.leadingAnchor constant:TIOSpace5],[footer.trailingAnchor constraintEqualToAnchor:sheet.trailingAnchor constant:-TIOSpace5],
        [footer.bottomAnchor constraintEqualToAnchor:sheet.safeAreaLayoutGuide.bottomAnchor constant:-TIOSpace2],fit,
        capHeight,
        [content.leadingAnchor constraintEqualToAnchor:scrollContent.leadingAnchor constant:TIOSpace5],[content.trailingAnchor constraintEqualToAnchor:scrollContent.trailingAnchor constant:-TIOSpace5],
        [content.topAnchor constraintEqualToAnchor:scrollContent.topAnchor constant:TIOSpace6-TIOSpace5],[content.bottomAnchor constraintEqualToAnchor:scrollContent.bottomAnchor],
        [content.widthAnchor constraintEqualToAnchor:scrollFrame.widthAnchor constant:-2*TIOSpace5],
                [grabber.leadingAnchor constraintEqualToAnchor:sheet.leadingAnchor],[grabber.trailingAnchor constraintEqualToAnchor:sheet.trailingAnchor],[grabber.topAnchor constraintEqualToAnchor:sheet.topAnchor],[grabber.heightAnchor constraintEqualToConstant:TIOHitMin],
        [bar.centerXAnchor constraintEqualToAnchor:grabber.centerXAnchor],[bar.topAnchor constraintEqualToAnchor:grabber.topAnchor constant:TIOSpace2],[bar.widthAnchor constraintEqualToConstant:36],[bar.heightAnchor constraintEqualToConstant:5]]];
    self.pillWidth=[self.pillHolder.widthAnchor constraintLessThanOrEqualToAnchor:self.titleRow.widthAnchor multiplier:.55];self.pillWidth.active=YES;
    [self.pillHolder.widthAnchor constraintLessThanOrEqualToAnchor:self.titleRow.widthAnchor].active=YES;
    // With no trip running the service forgets the last plan and this page starts empty; during a trip it shows that trip.
    self.service=TIONavigationService.shared;[self.service attachPage:self];
    if(!self.service.navigating&&!self.service.note)self.service.note=TIOText(@"nav.hint.search"); // the map without a route keeps its own note
    [self showPlan];[self adaptLayout];[self refresh];
}
// Options header, rows and footer. The rows' text lines up with the header's, as in an inset group.
- (void)buildOptions{
    UIView *(^inset)(UILabel *)=^UIView *(UILabel *l){UIStackView *v=[[UIStackView alloc]initWithArrangedSubviews:@[l]];v.layoutMarginsRelativeArrangement=YES;v.directionalLayoutMargins=NSDirectionalEdgeInsetsMake(0,TIOSpace4,0,TIOSpace4);return v;};
    self.optionsHeader=[self label:TIODesignTextStyleFootnote weight:UIFontWeightRegular];TIODesignStyleHeaderLabel(self.optionsHeader);self.optionsHeader.text=TIOText(@"nav.options.title");self.optionsHeader.accessibilityTraits|=UIAccessibilityTraitHeader;
    self.optionsFooter=[self label:TIODesignTextStyleFootnote weight:UIFontWeightRegular];TIODesignStyleHeaderLabel(self.optionsFooter);self.optionsFooter.text=TIOText(@"nav.options.footer");
    // A plain table drawn as one rounded group (bg-raised on the sheet's bg) that spans the sheet's content width.
    TIONavOptionsTable *t=[[TIONavOptionsTable alloc]initWithFrame:CGRectZero style:UITableViewStylePlain];self.optionsTable=t;
    t.dataSource=self;t.delegate=self;t.scrollEnabled=NO;t.scrollsToTop=NO;t.backgroundColor=TIODesignColor(TIODesignColorBgRaised);t.tintColor=TIODesignColor(TIODesignColorAccent);
    t.layer.cornerRadius=TIORadiusLG;t.layer.cornerCurve=kCACornerCurveContinuous;t.layer.masksToBounds=YES;
    t.separatorColor=TIODesignColor(TIODesignColorSeparator);t.separatorInset=UIEdgeInsetsMake(0,TIOSpace4,0,TIOSpace4);
    t.rowHeight=UITableViewAutomaticDimension;t.estimatedRowHeight=TIOHitMin+TIOSpace2;t.sectionHeaderTopPadding=0;
    t.preservesSuperviewLayoutMargins=NO;t.insetsLayoutMarginsFromSafeArea=NO;t.cellLayoutMarginsFollowReadableWidth=NO;t.directionalLayoutMargins=NSDirectionalEdgeInsetsZero;
    t.tableFooterView=[UIView new];t.accessibilityIdentifier=@"nav-options";
    self.optionsGroup=[[UIStackView alloc]initWithArrangedSubviews:@[inset(self.optionsHeader),t,inset(self.optionsFooter)]];self.optionsGroup.axis=UILayoutConstraintAxisVertical;self.optionsGroup.spacing=TIOSpace2;
    // The gap above the group belongs to the group, whatever precedes it (at large text the status notes move in front of it).
    self.optionsGroup.layoutMarginsRelativeArrangement=YES;self.optionsGroup.directionalLayoutMargins=NSDirectionalEdgeInsetsMake(TIOSpace5-(TIOSpace3-2),0,0,0);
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
    self.pillStart.active=self.pillEnd.active=NO;(large?self.pillStart:self.pillEnd).active=YES;
    // Large text: the footnotes join the scrolling details, under the title and metrics and above Options, so the footer is
    // only the buttons and a status such as a lost connection stays near the top rather than under the whole group.
    if(large!=self.footnotesInContent){
        self.footnotesInContent=large;
        for(UIView *note in @[self.detailLabel,self.glassesLabel]){[note removeFromSuperview];
            if(large)[self.sheetContent insertArrangedSubview:note atIndex:[self.sheetContent.arrangedSubviews indexOfObject:self.optionsGroup]];else [self.sheetFooter addArrangedSubview:note];}
    }
}
- (void)viewDidLayoutSubviews{
    [super viewDidLayoutSubviews];
    // The pill's word wraps instead of truncating once it has a width to wrap to.
    UIStackView *pillStack=[self.pill isKindOfClass:UIStackView.class]?(UIStackView *)self.pill:nil;UILabel *word=[pillStack.arrangedSubviews.lastObject isKindOfClass:UILabel.class]?pillStack.arrangedSubviews.lastObject:nil;
    CGFloat room=MAX(0,CGRectGetWidth(self.pillHolder.bounds)-4*TIOSpace2-TIOSpace5);
    if(word&&room>0&&fabs(word.preferredMaxLayoutWidth-room)>.5){word.preferredMaxLayoutWidth=room;[word invalidateIntrinsicContentSize];[self.pill invalidateIntrinsicContentSize];}
    // Resting height: the details down to the end of the Options group, its footer included (in the scroll's content, which
    // starts 4 pt down in a scroll view that starts space-5 down), so every setting shows its state; the lens preview below
    // is one scroll away. The 62% cap still wins.
    CGFloat rest=self.optionsGroup.hidden?10000:TIOSpace6-TIOSpace5+CGRectGetMaxY(self.optionsGroup.frame);
    if(fabs(self.restHeight.constant-rest)>.5)self.restHeight.constant=rest;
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
    self.lensView.hidden=self.collapsed||!self.service.guide;self.optionsGroup.hidden=self.collapsed;self.detailLabel.hidden=self.collapsed||!self.detailLabel.text.length;
    self.glassesLabel.hidden=self.collapsed||!self.glassesLabel.text.length;
}
- (void)viewWillAppear:(BOOL)animated{
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:animated]; // the map owns the top edge
    [self.service pageWillAppear:self]; // the tick and location run while the page is on screen
}
- (void)viewDidAppear:(BOOL)animated{[super viewDidAppear:animated];[self.sheetScroll flashScrollIndicators];[self showPendingAlert];} // the indicator says the preview is below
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
// Gone some other way than the checks above: the service holds the page weakly and sees it went (a newer page it
// already attached is left alone).
- (void)dealloc{[_service checkPage];}
- (void)alert:(NSString *)title message:(NSString *)message{UIAlertController *a=[UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];[a addAction:[UIAlertAction actionWithTitle:TIOText(@"common.ok") style:UIAlertActionStyleCancel handler:nil]];[self presentViewController:a animated:YES completion:nil];}
// The service never presents anything: an alert its trip logic left waits until this page is on screen.
- (void)showPendingAlert{
    if(!self.viewIfLoaded.window||self.presentedViewController)return;
    NSArray<NSString *> *pending=[self.service takePendingAlert];if(pending.count!=2)return;
    if([pending[0] isEqual:TIOText(@"hub.ask.title")])TIOAskGlasses(self);else [self alert:pending[0] message:pending[1]]; // the hub's question has a button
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
    if(service.destination&&!service.guide&&!service.planning&&!service.navigating)[self plan]; // destination chosen while there was no position
}
- (void)navigationService:(TIONavigationService *)service showsUserLocation:(BOOL)shows{self.map.showsUserLocation=shows;}
// The map views that belong to a running trip: the simulation marker, or following the user on a live trip. The
// controls show the trip's mode and source, as they did when it started (and when the page opens during it).
- (void)syncTrip{
    TIONavigationService *s=self.service;if(s.navigating==self.showingTrip)return;self.showingTrip=s.navigating;
    if(s.navigating){
        self.modeControl.selectedSegmentIndex=s.mode;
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
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{if(t==self.optionsTable)return self.optionKeys.count;return MIN(self.completer.results.count,(NSUInteger)8);}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
    if(t==self.optionsTable)return [self optionCell:p];
    UITableViewCell *c=[t dequeueReusableCellWithIdentifier:@"r"]?:[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"r"];
    NSArray<MKLocalSearchCompletion *> *found=self.completer.results;MKLocalSearchCompletion *r=p.row<(NSInteger)found.count?found[p.row]:nil;c.textLabel.text=r.title;c.detailTextLabel.text=r.subtitle;TIODesignStyleRow(c);return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{[t deselectRowAtIndexPath:p animated:YES];if(t==self.optionsTable){[self optionTapped:p];return;}if(p.row>=(NSInteger)self.completer.results.count)return;[self runSearch:[[MKLocalSearchRequest alloc]initWithCompletion:self.completer.results[p.row]]];}
- (void)runSearch:(MKLocalSearchRequest *)request{
    [self.search resignFirstResponder];self.results.hidden=YES;if(self.service.navigating){[self alert:TIOText(@"nav.alert.endFirst.title") message:TIOText(@"nav.alert.endFirst.dest")];return;}
    [self dropSearch];MKLocalSearch *search=[[MKLocalSearch alloc]initWithRequest:request];self.finding=search;
    [search startWithCompletionHandler:^(MKLocalSearchResponse *response,NSError *error){
        if(self.finding!=search)return;
        self.finding=nil;
        // The answer can come after Start or after the page has closed. A trip keeps its destination, and the field shows it again.
        if(self.service.delegate!=self)return;
        if(self.service.navigating){self.search.text=self.service.destinationName;return;}
        MKMapItem *item=response.mapItems.firstObject;if(!item){[self alert:TIOText(@"nav.alert.noResults.title") message:TIOText(@"nav.alert.noResults.message")];return;}
        [self setDestination:item name:item.name key:/*i18n:id*/@"nav.dest.default"];
    }];
}
// A newer search, another destination or Start: an older search no longer changes the destination, whenever its answer comes.
- (void)dropSearch{MKLocalSearch *old=self.finding;self.finding=nil;[old cancel];}
// Start and Apple Maps are for the destination on the page, also while the question before a drive is open. The field names it again.
- (void)keepDestination{[self dropSearch];self.search.text=self.service.destinationName;}
- (void)longPress:(UILongPressGestureRecognizer *)g{
    if(g.state!=UIGestureRecognizerStateBegan||self.service.navigating)return;
    CLLocationCoordinate2D c=[self.map convertPoint:[g locationInView:self.map] toCoordinateFromView:self.map];
    if(self.pickingStart){self.pickingStart=NO;[self.service setSimulationStart:c];self.service.simulationChosen=YES;
        if(self.startPin)[self.map removeAnnotation:self.startPin];self.startPin=[MKPointAnnotation new];self.startPin.coordinate=c;self.startPin.title=TIOText(@"nav.pin.simStart");[self.map addAnnotation:self.startPin];
        if(self.service.destination)[self plan];else{self.service.note=TIOText(@"nav.note.startSet");[self refresh];}return;}
    [self setDestination:[[MKMapItem alloc]initWithPlacemark:[[MKPlacemark alloc]initWithCoordinate:c]] name:nil key:/*i18n:id*/@"nav.dest.pin"];
}
// key: our words for a destination without a name.
- (void)setDestination:(MKMapItem *)item name:(NSString *)name key:(NSString *)key{
    [self dropSearch];
    if(name)[self.service setDestination:item name:name];else [self.service setDestination:item nameKey:key];
    name=self.service.destinationName;self.search.text=name;
    if(self.destinationPin)[self.map removeAnnotation:self.destinationPin];self.destinationPin=[MKPointAnnotation new];self.destinationPin.coordinate=item.placemark.coordinate;self.destinationPin.title=name;[self.map addAnnotation:self.destinationPin];
    [self plan];
}
- (void)optionsChanged{
    TIONavigationService *s=self.service;
    if(s.navigating){self.modeControl.selectedSegmentIndex=s.mode;[self alert:TIOText(@"nav.alert.endFirst.title") message:TIOText(@"nav.alert.endFirst.options")];return;}
    if(s.destination)[self plan];else[self refresh];
}

#pragma mark Routing
- (CLLocationCoordinate2D)originForSimulation:(BOOL)sim valid:(BOOL *)valid{
    TIONavigationService *s=self.service;
    if(sim&&s.hasSimStart){*valid=YES;return s.simStart;}
    *valid=s.fix&&fabs(s.fix.timestamp.timeIntervalSinceNow)<120;return s.fix.coordinate;
}
// The source the page plans and starts with: the running trip's own, else the saved Position choice (Live unless chosen).
- (BOOL)simulating{TIONavigationService *s=self.service;return s.navigating?s.simulated:s.simulationChosen;}
// Planning before a start: the page picks the origin and mode; the service finds the route (and later reroutes).
- (void)plan{
    BOOL sim=[self simulating],valid=NO;CLLocationCoordinate2D from=[self originForSimulation:sim valid:&valid];
    if(!valid){if(self.line&&!self.service.navigating)[self.map removeOverlay:self.line];self.line=nil;[self.service planWaitsForPosition];self.service.note=sim?TIOText(@"nav.note.waitSim"):TIOText(@"nav.note.waitLive");[self refresh];return;}
    [self.service planFrom:from mode:self.modeControl.selectedSegmentIndex];
}
- (MKOverlayRenderer *)mapView:(MKMapView *)map rendererForOverlay:(id<MKOverlay>)overlay{
    if([overlay isKindOfClass:MKPolyline.class]){MKPolylineRenderer *r=[[MKPolylineRenderer alloc]initWithPolyline:(MKPolyline *)overlay];r.lineWidth=6;r.lineCap=kCGLineCapRound;r.lineJoin=kCGLineJoinRound;r.strokeColor=[TIODesignColor(TIODesignColorAccent) resolvedColorWithTraitCollection:self.traitCollection];return r;}
    return [[MKOverlayRenderer alloc]initWithOverlay:overlay];
}

#pragma mark Navigation
- (void)start{[self keepDestination];[self confirmDrive:^(TIOMapKitNavigationPanel *me){[me.service startSimulated:[me simulating] mode:me.modeControl.selectedSegmentIndex];}];}
- (void)stopTapped{if(self.service.nearby)[self.service endNearby];else [self.service endTrip];}
- (void)nearbyTapped{[self.service showNearby];}
// Drive: every trip start first shows the "not for driving" warning, with Start and Cancel. Walk and Cycle start at once.
- (void)confirmDrive:(void(^)(TIOMapKitNavigationPanel *me))go{
    if(self.modeControl.selectedSegmentIndex!=ModeDrive){go(self);return;}
    __weak typeof(self) weak=self;
    TIOConfirm(self,TIOText(@"nav.drive.title"),TIOText(@"nav.options.message"),TIOText(@"nav.start"),NO,^{TIOMapKitNavigationPanel *me=weak;if(me)go(me);});
}

#pragma mark Apple Maps hand-off
- (void)appleMapsTapped{
    TIONavigationService *s=self.service;
    if(s.navigating){[s openAppleMaps];return;}
    if(!s.guide||s.planning)return;
    [self keepDestination];
    // Start first: the glasses session can only open while this app is in front. The hand-off is offered only for Live.
    [self confirmDrive:^(TIOMapKitNavigationPanel *me){
        [s startSimulated:NO mode:me.modeControl.selectedSegmentIndex];if(!s.navigating)return;
        [s openAppleMapsAfterGlasses];
    }];
}

#pragma mark UI
- (NSString *)turnTextFor:(NSDictionary *)d{
    // The words in the frame are in the language of the glasses; the screen shows the same ones in the UI language.
    NSString *key=d[@"turnKey"];if(key.length)return TIONavWords(key,d[@"turnNumber"],TIOUILanguage());
    return d[@"icon"]?TurnText([d[@"icon"] integerValue]):TIOText(@"nav.turn.follow");
}
- (NSString *)roadTextFor:(NSDictionary *)d{return d[@"roadKey"]?TIOText(d[@"roadKey"]):d[@"road"]?:@"";}
- (NSString *)tripLineForSeconds:(double)sec meters:(double)meters{
    return [NSString stringWithFormat:@"%@ · %@ · %@",Minutes(sec),Meters(meters),Clock(sec)];
}
// What the lens preview shows: the live maneuver while navigating, otherwise the first maneuver of the planned route.
- (NSDictionary *)lensModel{
    TIONavigationService *s=self.service;if(!s.guide)return nil;
    NSDictionary *d=s.display;NSInteger icon=TIOGuideIconUnknown;NSString *turn=@"",*road=@"",*passing=@"";double meters=0,seconds=0,total=0;NSArray *here=nil;
    if(s.navigating&&d){
        icon=[d[@"icon"] integerValue];turn=[self turnTextFor:d];road=[self roadTextFor:d];passing=[d[@"tnrPassingName"] length]?[NSString stringWithFormat:FormatText(/*i18n:id*/@"nav.passing"),d[@"tnrPassingName"]]:d[@"tnrPassing"]?:@"";meters=[d[@"meters"] doubleValue];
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
    // The pill hugs its word: at the end of the title's line, or at the start of its own line at the large sizes. A stack view has no size of its own, so the word hugs.
    for(UIView *v in pill.subviews)if([v isKindOfClass:UILabel.class])[v setContentHuggingPriority:UILayoutPriorityRequired-1 forAxis:UILayoutConstraintAxisHorizontal];
    BOOL under=self.titleRow.axis==UILayoutConstraintAxisVertical;self.pillStart=[pill.leadingAnchor constraintEqualToAnchor:self.pillHolder.leadingAnchor];self.pillEnd=[pill.trailingAnchor constraintEqualToAnchor:self.pillHolder.trailingAnchor];
    self.pillStart.active=under;self.pillEnd.active=!under;
    [NSLayoutConstraint activateConstraints:@[[pill.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.pillHolder.leadingAnchor],[pill.trailingAnchor constraintLessThanOrEqualToAnchor:self.pillHolder.trailingAnchor],[pill.topAnchor constraintEqualToAnchor:self.pillHolder.topAnchor],[pill.bottomAnchor constraintEqualToAnchor:self.pillHolder.bottomAnchor]]];
}
- (void)refresh{
    TIONavigationService *s=self.service;[self syncTrip];
    self.lastUI=NSProcessInfo.processInfo.systemUptime;BOOL sim=[self simulating];NSDictionary *d=s.display;
    NSString *shut=s.nearby&&!s.areaAllowed?TIOText(@"nav.near.shutNote"):nil; // the glasses asked for the map without a route and show that it is off: why End is here, also with a route planned
    if(s.navigating&&d){
        self.titleLabel.text=[NSString stringWithFormat:@"%@ · %@",[self turnTextFor:d],Meters([d[@"meters"] doubleValue])];
        NSString *road=[self roadTextFor:d];self.detailLabel.text=s.note?:(road.length?road:(s.simulated?TIOText(@"nav.detail.simulatedRoute"):TIOText(@"nav.turn.follow")));
        double sec=[d[@"remainingSeconds"] doubleValue];self.metricsLabel.text=[self metricsForSeconds:sec meters:[d[@"remainingMeters"] doubleValue]];
    }else if(s.guide&&!s.navigating){
        self.titleLabel.text=s.destinationName?:TIOText(@"nav.title.ready");self.detailLabel.text=shut?:s.note?:(sim?(s.hasSimStart?TIOText(@"nav.detail.simStart"):TIOText(@"nav.detail.simHere")):TIOText(@"nav.detail.live"));
        self.metricsLabel.text=[self metricsForSeconds:s.route.expectedTravelTime meters:s.route.distance];
    }else if(s.nearby&&!s.planning){self.titleLabel.text=TIOText(@"nav.near.title");self.detailLabel.text=shut?:s.note?:@"";self.metricsLabel.text=nil;
    }else{self.titleLabel.text=s.destinationName?:TIOText(@"nav.search.placeholder");self.detailLabel.text=s.note?:@"";self.metricsLabel.text=nil;}
    self.metricsLabel.hidden=!self.metricsLabel.text.length;
    UIButtonConfiguration *c=self.startButton.configuration;c.title=s.planning?TIOText(@"nav.start.finding"):sim?TIOText(@"nav.start.simulation"):TIOText(@"nav.start");self.startButton.configuration=c;
    self.startButton.hidden=s.navigating;self.startButton.enabled=s.guide&&!s.planning;self.stopButton.hidden=!s.navigating&&!s.nearby;
    // The map without a route: offered while no route is planned. While it runs, Start takes its place once there is a route.
    self.nearbyButton.hidden=s.navigating||s.nearby||s.planning||s.guide;if(s.nearby&&!s.guide)self.startButton.hidden=YES;
    // Apple Maps only follows your real position, so the hand-off is for live routes.
    self.appleMapsButton.hidden=s.navigating?s.simulated:sim||(s.nearby&&!s.guide);self.appleMapsButton.enabled=s.navigating||(s.guide&&!s.planning);
    // While navigating the top card is just the search field showing the destination.
    self.modeControl.enabled=!s.navigating;self.modeControl.hidden=s.navigating;self.search.userInteractionEnabled=!s.navigating;
    self.glassesLabel.text=[self glassesText];[self updateGlassesPill];
    NSDictionary *lens=[self lensModel];self.lensView.model=lens;
    TIODesignStyleLensPreview(self.lensView,lens?[NSString stringWithFormat:FormatText(@"nav.lens.a11y"),lens[@"summary"]]:@"");
    self.grabber.accessibilityLabel=TIOText(self.collapsed?@"nav.sheet.expand":@"nav.sheet.collapse");
    [self applySheetVisibility];[self refreshOptions];[self refreshMenu];[self showPendingAlert];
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
// The ⋯ menu holds actions only (the settings are the Options rows). It is rebuilt only when what it offers changes,
// never while it is open for the same state.
- (void)refreshMenu{
    TIONavigationService *s=self.service;NSString *key=[NSString stringWithFormat:@"%d%d",s.navigating,s.route!=nil];
    if([key isEqual:self.menuKey])return;self.menuKey=key;
    __weak typeof(self) me=self;NSMutableArray *items=[NSMutableArray new];
    if(s.navigating)[items addObject:[UIAction actionWithTitle:TIOText(@"nav.menu.reconnect") image:[UIImage systemImageNamed:@"arrow.triangle.2.circlepath"] identifier:nil handler:^(UIAction *a){[me reconnect];}]];
    if(s.route)[items addObject:[UIAction actionWithTitle:TIOText(@"nav.steps.title") image:[UIImage systemImageNamed:@"list.number"] identifier:nil handler:^(UIAction *a){[me showSteps];}]];
    [items addObject:[UIAction actionWithTitle:TIOText(@"nav.menu.asked") image:[UIImage systemImageNamed:@"list.bullet"] identifier:nil handler:^(UIAction *a){[me showAsked];}]];
    [items addObject:[UIAction actionWithTitle:TIOText(@"nav.menu.notes") image:[UIImage systemImageNamed:@"info.circle"] identifier:nil handler:^(UIAction *a){[me alert:TIOText(@"nav.menu.notes") message:[@[TIOText(@"nav.options.message"),TIOText(@"nav.near.first")] componentsJoinedByString:@"\n\n"]];}]];
    self.moreButton.menu=[UIMenu menuWithTitle:@"" children:items];
    // The spoken hint names what the menu holds now: Reconnect glasses only during a trip, Route steps only with a route.
    NSListFormatter *list=[NSListFormatter new];list.locale=[NSLocale localeWithLocaleIdentifier:[TIOUILanguage() isEqual:TIOLangChinese]?@"zh_Hans":@"en"];
    self.moreButton.accessibilityHint=[list stringFromItems:[items valueForKey:@"title"]];
}

#pragma mark Options
- (void)refreshOptions{
    TIONavigationService *s=self.service;BOOL sim=[self simulating];
    NSMutableArray *keys=[NSMutableArray arrayWithObject:@"source"];if(sim&&!s.navigating)[keys addObject:@"start"];[keys addObjectsFromArray:@[@"roads",@"area",@"display"]];
    NSString *key=[NSString stringWithFormat:@"%@|%d%d%d%d%d%d%d",[keys componentsJoinedByString:@","],sim,s.navigating,s.hasSimStart,self.pickingStart,s.roadsAllowed,s.areaAllowed,TNVAlways()];
    if([key isEqual:self.optionsKey])return;self.optionsKey=key;self.optionKeys=keys;[self.optionsTable reloadData];
}
- (NSString *)simStartValue{return TIOText(self.pickingStart?@"nav.simStart.unplaced":self.service.hasSimStart?@"nav.simStart.point":@"nav.simStart.here");}
- (UITableViewCell *)optionCell:(NSIndexPath *)p{
    NSString *key=self.optionKeys[p.row];TIONavigationService *s=self.service;__weak typeof(self) weak=self;
    UITableViewCell *c=[self.optionsTable dequeueReusableCellWithIdentifier:key]?:[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:key];
    if([key isEqual:@"source"])TIOKitValueRow(c,TIOText(@"nav.row.position"),TIOText([self simulating]?@"nav.source.simulate":@"nav.source.live"));
    else if([key isEqual:@"start"])TIOKitValueRow(c,TIOText(@"nav.pin.simStart"),[self simStartValue]);
    else if([key isEqual:@"roads"])TIOKitSwitchRow(c,TIOText(@"nav.row.roads"),s.roadsAllowed,^(BOOL on){[weak roadsSwitched:on];});
    else if([key isEqual:@"area"])TIOKitSwitchRow(c,TIOText(@"nav.near.title"),s.areaAllowed,^(BOOL on){[weak areaSwitched:on];});
    else TIOKitSwitchRow(c,TIOText(@"nav.row.display"),TNVAlways(),^(BOOL on){TNVSetAlways(on);[weak refresh];});
    // The group's rounded edge closes it: no separator under the last row.
    c.separatorInset=p.row+1==(NSInteger)self.optionKeys.count?UIEdgeInsetsMake(0,10000,0,0):UIEdgeInsetsMake(0,TIOSpace4,0,TIOSpace4);
    c.accessibilityIdentifier=[@"nav-option-" stringByAppendingString:key];return c;
}
- (void)optionTapped:(NSIndexPath *)p{
    NSString *key=p.row<(NSInteger)self.optionKeys.count?self.optionKeys[p.row]:nil;
    if([key isEqual:@"source"])[self openSource];else if([key isEqual:@"start"])[self openSimStart];
}
// Position: Live or Simulate. During a trip the page shows the trip's source, and the other one waits for the trip to end.
- (void)openSource{
    BOOL sim=[self simulating];NSString *locked=self.service.navigating?TIOText(@"nav.alert.endFirst.options"):nil;
    TIOKitChoice *(^option)(NSString *,NSString *,BOOL)=^TIOKitChoice *(NSString *title,NSString *detail,BOOL current){return locked&&!current?[TIOKitChoice unavailableChoiceWithTitle:title reason:locked]:[TIOKitChoice choiceWithTitle:title detail:detail];};
    TIOKitChoiceModel *model=[[TIOKitChoiceModel alloc]initWithChoices:@[option(TIOText(@"nav.source.live"),TIOText(@"nav.choice.live"),!sim),option(TIOText(@"nav.source.simulate"),TIOText(@"nav.choice.simulate"),sim)] current:sim?1:0];
    __weak typeof(self) weak=self;
    [self.navigationController pushViewController:[[TIOKitChoiceController alloc]initWithTitle:TIOText(@"nav.row.position") model:model footer:nil chose:^(NSInteger i){[weak chooseSimulation:i==1];}] animated:YES];
}
- (void)chooseSimulation:(BOOL)sim{
    TIONavigationService *s=self.service;if(!s.navigating){s.simulationChosen=sim;if(!sim)[self stopPicking];}
    [self optionsChanged]; // replans a chosen destination from the new source; during a trip it says to end it first
}
// A long-press waiting to set the simulation start goes back to choosing a destination.
- (void)stopPicking{
    TIONavigationService *s=self.service;if(!self.pickingStart)return;self.pickingStart=NO;
    if([s.note isEqual:TIOText(@"nav.note.pickStart")])s.note=s.destination?nil:TIOText(@"nav.hint.search");
}
// Where a simulation starts: here, or a point the user long-presses on the map.
- (void)openSimStart{
    NSInteger current=self.pickingStart||self.service.hasSimStart?1:0;
    TIOKitChoiceModel *model=[[TIOKitChoiceModel alloc]initWithChoices:@[[TIOKitChoice choiceWithTitle:TIOText(@"nav.simStart.here") detail:nil],[TIOKitChoice choiceWithTitle:TIOText(@"nav.simStart.point") detail:TIOText(@"nav.simStart.pointDetail")]] current:current];
    __weak typeof(self) weak=self;void(^chose)(NSInteger)=^(NSInteger i){[weak chooseSimStart:i];};
    TIONavStartChoice *page=[[TIONavStartChoice alloc]initWithTitle:TIOText(@"nav.pin.simStart") model:model footer:nil chose:chose];page.again=chose;
    [self.navigationController pushViewController:page animated:YES];
}
- (void)chooseSimStart:(NSInteger)index{
    TIONavigationService *s=self.service;if(s.navigating)return;
    if(index==1){self.pickingStart=YES;s.note=TIOText(@"nav.note.pickStart");[self refresh];return;}
    [self stopPicking];[s clearSimulationStart];if(self.startPin)[self.map removeAnnotation:self.startPin];self.startPin=nil;
    if(s.destination)[self plan];else [self refresh];
}
// Nearby roads take effect at once when turned off. Turning them on asks first, as before: the switch goes back off and
// turns on only when the user allows it.
- (void)roadsSwitched:(BOOL)on{
    if(!on){[self.service setRoadsAllowed:NO];[self refresh];return;}
    __weak typeof(self) weak=self;
    dispatch_async(dispatch_get_main_queue(),^{weak.optionsKey=nil;[weak refreshOptions];});
    TIOConfirm(self,TIOText(@"nav.roads.title"),TIOText(@"nav.roads.message"),TIOText(@"nav.roads.allow"),NO,^{[weak.service setRoadsAllowed:YES];[weak refresh];});
}
// The map without a route, in the same way: off at once, on asks first, and the switch shows off until the answer.
- (void)areaSwitched:(BOOL)on{
    if(!on){[self.service setAreaAllowed:NO];[self refresh];return;}
    __weak typeof(self) weak=self;
    dispatch_async(dispatch_get_main_queue(),^{weak.optionsKey=nil;[weak refreshOptions];});
    [self.service askForArea];
}
- (void)reconnect{
    if(![self.service reconnect])[self alert:TIOText(@"nav.alert.busy.title") message:TIOText(@"nav.alert.busy.message")];
}
- (void)showSteps{
    NSMutableArray *lines=[NSMutableArray new];
    for(MKRouteStep *s in self.service.route.steps){if(!s.instructions.length)continue;[lines addObject:[NSString stringWithFormat:@"%lu. %@ · %@",(unsigned long)lines.count+1,s.instructions,Meters(s.distance)]];if(lines.count>=40)break;}
    [self alert:TIOText(@"nav.steps.title") message:lines.count?[lines componentsJoinedByString:@"\n"]:TIOText(@"nav.steps.none")];
}
// What the map without a route needs, the glasses' last questions for it with how far each got, and what is kept (nav.asked.kept names the 10 too).
- (void)showAsked{
    NSArray<NSString *> *lines=TIOMapRequestLines(TIOMapRequests.shared.recent,10);
    [self alert:TIOText(@"nav.menu.asked") message:[@[TIOText(@"nav.near.first"),lines.count?[lines componentsJoinedByString:@"\n\n"]:TIOText(@"nav.asked.none"),TIOText(@"nav.asked.kept")] componentsJoinedByString:@"\n\n"]];
}
@end

UIViewController *TIOMapKitNavigationController(void){return [TIOMapKitNavigationPanel new];}
