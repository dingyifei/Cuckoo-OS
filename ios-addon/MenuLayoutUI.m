#import "MenuLayoutUI.h"
#import "TIOLanguage.h"
#import "MenuLayout.h"
#import "ProtocolContext.h"
#import "GlassesVersion.h"
#import "GlassesLockUI.h"
#import "ExperimentalOTAFlash.h"
#import "ResearchUI.h"
#import "TIODesign.h"
#import "MenuLens.h"
#import "MenuPicture.h"
#import "TDPhoneBridge.h"
#import "TDPhoneRun.h"
#import "AppPresence.h"
#import "TIOKit.h"
#import "TIOConfirm.h"
#include "menu_config.h"
#include "tile_models.h"
#import <objc/message.h>
static TIOMenuLayoutLink *Link(void){
 static TIOMenuLayoutLink *link;static dispatch_once_t once;
 dispatch_once(&once,^{link=[[TIOMenuLayoutLink alloc]initWithPeer:^{return TIOProtocolDevice();} allowed:^BOOL{
  id stage=TIOOTAFlashStatus()[@"stage"];return TIOAppPresenceAllows(UIApplication.sharedApplication.applicationState)&&[stage isKindOfClass:NSNumber.class]&&[stage doubleValue]==0;
 } clock:^{return NSProcessInfo.processInfo.systemUptime;} send:^BOOL(NSData *data){
  id plugin=TIOProtocolPlugin(TIOFeature_menu);Class td=NSClassFromString(@"FlutterStandardTypedData"),mc=NSClassFromString(@"FlutterMethodCall");SEL wrap=NSSelectorFromString(@"typedDataWithBytes:"),make=NSSelectorFromString(@"methodCallWithMethodName:arguments:"),handle=NSSelectorFromString(@"handleMethodCall:result:");
  if(!plugin||![plugin respondsToSelector:handle]||![td respondsToSelector:wrap]||![mc respondsToSelector:make])return NO;
  NSMutableDictionary *args=[TIOProtocolRoute(15)mutableCopy];if(![args[@"deviceId"]isEqual:TIOProtocolDevice()])return NO;
  args[@"payload"]=((id(*)(id,SEL,id))objc_msgSend)(td,wrap,data);
  @try{id call=((id(*)(id,SEL,id,id))objc_msgSend)(mc,make,@"rayneonet_sendMessage",args);((void(*)(id,SEL,id,id))objc_msgSend)(plugin,handle,call,[^(id result){/* submission is not an ACK */} copy]);return YES;}@catch(NSException *e){return NO;}
 }];
 /* Control Center or a call only interrupts (AppPresence.h): a request under way finishes; a real background ends it. */
 static TIOAppPresence *presence;presence=[[TIOAppPresence alloc]initWithCenter:NSNotificationCenter.defaultCenter left:^{[link cancel];} back:nil];
 });return link;
}
static TIOTileLayoutLink *TileLink(void);
BOOL TIOMenuLayoutConsume(NSDictionary *e){return [Link() consume:e]||[TileLink() consume:e];}
NSString *const TIOTextSizeDidChangeNotification=@"TIOTextSizeChanged";
static TIOTextSizeSetting *TextSize(void){
 static TIOTextSizeSetting *setting;static dispatch_once_t once;
 dispatch_once(&once,^{setting=[[TIOTextSizeSetting alloc]initWithLink:Link() changed:^{[NSNotificationCenter.defaultCenter postNotificationName:TIOTextSizeDidChangeNotification object:nil];}];});return setting;
}
static NSString *TextSizeName(NSInteger size){return size==TML_TEXT_SMALL?TIOText(@"textSize.small"):size==TML_TEXT_MEDIUM?TIOText(@"textSize.medium"):nil;}
/* Glasses that never said what they can do are asked that first. The lock row does the same, but is not there while the lock is off. */
void TIOTextSizeRead(void){TIOGlassesLockHubRefresh();[TextSize() read];}
NSString *TIOTextSizeValue(void){return TextSizeName(TextSize().size);}
NSString *TIOTextSizeUnavailableReason(void){
 if(!TIOProtocolDevice().length)return TIOKitUnavailableReason(TIOKitUnavailableNotConnected);
 if(TDGlassesCaps()&&!Link().glassesReportTextSizeCaps)return TIOKitUnavailableReason(TIOKitUnavailableNeedsFirmware);
 return TextSize().size<0?TIOText(@"menu.wheel.unread"):nil;
}
TIOKitSaveState TIOTextSizeSaveState(void){
 switch(TextSize().state){case TIOTextSizeSending:return TIOKitSaveSending;case TIOTextSizeSaved:return TIOKitSaveSaved;case TIOTextSizeFailed:return TIOKitSaveFailed;default:return TIOKitSaveNone;}
}
void TIOTextSizeRetry(void){[TextSize() retry];}
UIViewController *TIOTextSizeChoiceController(void){
 NSMutableArray<TIOKitChoice *> *choices=[NSMutableArray new];
 for(NSInteger i=0;i<TML_TEXT_SIZES;i++)[choices addObject:[TIOKitChoice choiceWithTitle:TextSizeName(i) detail:nil]];
 TIOKitChoiceModel *model=[[TIOKitChoiceModel alloc]initWithChoices:choices current:TextSize().size];
 return [[TIOKitChoiceController alloc]initWithTitle:TIOText(@"hub.row.textSize") model:model footer:TIOText(@"textSize.footer") chose:^(NSInteger size){[TextSize() choose:(NSUInteger)size];}];
}
/* The phone-side picture of the glasses menu (docs/design-system PhoneMenuLayout, LensMenuCarousel and LensMenuGrid2, 540 x 220
 * glasses pixels): clock and battery, the icons of the chosen layout drawn from the real outlines, the focused name and the
 * carousel status line; for the carousel of 1.0.7.22 only one icon and its name. MenuPicture.h picks the tiles and their names. Always
 * lens-black with lens-* greens, whatever the phone's appearance. It is a surrogate drawn with the system font, not a firmware render, and
 * says so to VoiceOver. */
@interface TIOMenuLensView:UIView
@property(nonatomic) TIOMenuLensLayout layout;
@property(nonatomic) BOOL single; /* only the focused tile and its name */
@property(nonatomic,copy) NSArray<NSNumber *> *visible; /* tile ids in menu order */
@property(nonatomic) NSUInteger focus; /* index into visible */
@property(nonatomic,copy) NSString *name,*status;
@end
@implementation TIOMenuLensView
- (instancetype)initWithFrame:(CGRect)frame{self=[super initWithFrame:frame];self.contentMode=UIViewContentModeRedraw;return self;}
- (void)setLayout:(TIOMenuLensLayout)layout single:(BOOL)single visible:(NSArray<NSNumber *> *)visible focus:(NSUInteger)focus name:(NSString *)name status:(NSString *)status{
 if(_layout==layout&&_single==single&&_focus==focus&&[_visible isEqual:visible]&&[_name isEqual:name]&&[_status isEqual:status])return;
 _layout=layout;_single=single;_visible=[visible copy];_focus=focus;_name=[name copy];_status=[status copy];[self setNeedsDisplay];
}
static void LensText(NSString *text,UIFont *font,UIColor *color,CGFloat x,CGFloat width,CGFloat baseline,CGFloat s,NSTextAlignment alignment){
 if(!text.length)return;
 NSMutableParagraphStyle *style=[NSMutableParagraphStyle new];style.alignment=alignment;style.lineBreakMode=NSLineBreakByTruncatingTail;
 [text drawInRect:CGRectMake(x*s,baseline*s-font.ascender,width*s,ceil(font.lineHeight)) withAttributes:@{NSFontAttributeName:font,NSForegroundColorAttributeName:color,NSParagraphStyleAttributeName:style}];
}
- (void)drawRect:(CGRect)rect{
 CGFloat s=CGRectGetWidth(self.bounds)/TIOLensPageW;if(s<=0)return;
 UIColor *ink[3]={TIODesignColor(TIODesignColorLensFull),TIODesignColor(TIODesignColorLensMid),TIODesignColor(TIODesignColorLensTrack)};
 UIColor *mid=ink[TIOMenuLensInkMid],*high=TIODesignColor(TIODesignColorLensHigh),*full=ink[TIOMenuLensInkFull];
 CGContextRef g=UIGraphicsGetCurrentContext();
 if(!self.single){
  /* Band T: clock at the left of the core, battery at the right. */
  LensText(@"10:00",TIODesignLensFont(TIOLensMinSize,s,UIFontWeightRegular),mid,TIOLensCoreXStart,120,TIOMenuLensClockBaseline(),s,NSTextAlignmentLeft);
  CGContextSaveGState(g);[mid setStroke];[mid setFill];
  UIBezierPath *body=[UIBezierPath bezierPathWithRoundedRect:CGRectMake(471*s,25*s,22*s,10*s) cornerRadius:TIORadiusXS*s];body.lineWidth=2*s;[body stroke];
  UIRectFill(CGRectMake(473*s,27*s,15*s,6*s));CGContextRestoreGState(g);
 }
 /* Icons: the 48 x 48 outline scaled to the slot, 2.6 stroke, round caps and joins, no fill. */
 uint8_t tiles[TIOMenuLensSlotMax];NSUInteger count=MIN(self.visible.count,(NSUInteger)TIOMenuLensSlotMax);
 for(NSUInteger i=0;i<count;i++)tiles[i]=(uint8_t)self.visible[i].unsignedIntegerValue;
 TIOMenuLensSlot slots[TIOMenuLensSlotMax];NSUInteger n=0;
 if(!self.single)n=TIOMenuLensSlots(self.layout,tiles,count,self.focus,slots);
 else if(self.focus<count){slots[0]=TIOMenuLensSingleSlot(tiles[self.focus]);n=1;}
 for(NSUInteger i=0;i<n;i++){
  CGPathRef path=TIOMenuLensIconPath(slots[i].tile);if(!path)continue;
  CGContextSaveGState(g);
  CGContextTranslateCTM(g,(slots[i].cx-slots[i].size/2)*s,(slots[i].cy-slots[i].size/2)*s);CGContextScaleCTM(g,slots[i].size/TIOMenuLensIconGrid*s,slots[i].size/TIOMenuLensIconGrid*s);
  CGContextSetStrokeColorWithColor(g,ink[slots[i].ink].CGColor);CGContextSetLineWidth(g,TIOMenuLensIconStroke);CGContextSetLineCap(g,kCGLineCapRound);CGContextSetLineJoin(g,kCGLineJoinRound);
  CGContextAddPath(g,path);CGContextStrokePath(g);CGContextRestoreGState(g);
 }
 if(self.single){LensText(self.name,TIODesignLensFont(TIOLensMinSize,s,UIFontWeightRegular),full,TIOLensCoreXStart,TIOLensCoreXEnd-TIOLensCoreXStart,TIOMenuLensSingleNameBaseline(),s,NSTextAlignmentCenter);return;}
 /* Name (24 px) and, in the carousel, the focused app's status (16 px) under its icon, both centred on the core. */
 LensText(self.name,TIODesignLensFont(TIOLensTitleSize,s,UIFontWeightMedium),full,TIOLensCoreXStart,TIOLensCoreXEnd-TIOLensCoreXStart,TIOMenuLensNameBaseline(self.layout),s,NSTextAlignmentCenter);
 if(self.layout==TIOMenuLensCarousel)LensText(self.status,TIODesignLensFont(TIOLensMinSize,s,UIFontWeightRegular),high,TIOLensCoreXStart,TIOLensCoreXEnd-TIOLensCoreXStart,TIOMenuLensStatusBaseline(),s,NSTextAlignmentCenter);
}
@end

/* The layout's save state under its segments, in the words and look of a setting row's (TIOKit.h): a spinner and Sending…, a check and Saved on
 * the glasses, or a stop sign, Not saved (Not read when the page could not read the layout) and Retry. One VoiceOver element; Retry is its action. */
@interface TIOMenuSaveLine:UIView
@property(nonatomic,copy) void(^retry)(void);
@property(nonatomic,copy) NSString *subject; /* read before the state: "Layout" */
- (void)setState:(TIOKitSaveState)state text:(NSString *)text;
@end
@implementation TIOMenuSaveLine{UIImageView *_icon;UIActivityIndicatorView *_spinner;UILabel *_label;UIButton *_button;}
- (instancetype)initWithFrame:(CGRect)frame{
 if(!(self=[super initWithFrame:frame]))return nil;
 _icon=[UIImageView new];_icon.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithTextStyle:UIFontTextStyleFootnote];_icon.contentMode=UIViewContentModeCenter;[_icon setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
 _spinner=[[UIActivityIndicatorView alloc]initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];_spinner.hidesWhenStopped=YES;_spinner.color=TIODesignColor(TIODesignColorLabelSecondary);
 _label=[UILabel new];_label.font=TIODesignFont(TIODesignTextStyleFootnote);_label.adjustsFontForContentSizeCategory=YES;_label.numberOfLines=0;
 UIButtonConfiguration *c=UIButtonConfiguration.plainButtonConfiguration;c.title=TIOText(@"kit.retry");c.baseForegroundColor=TIODesignColor(TIODesignColorAccent);c.background.backgroundColor=TIODesignColor(TIODesignColorAccentSoft);
 c.cornerStyle=UIButtonConfigurationCornerStyleCapsule;c.contentInsets=NSDirectionalEdgeInsetsMake(TIOSpace1,TIOSpace3,TIOSpace1,TIOSpace3);
 UIFont *font=TIODesignFontWeight(TIODesignTextStyleFootnote,UIFontWeightSemibold);c.titleTextAttributesTransformer=^NSDictionary<NSAttributedStringKey,id> *(NSDictionary<NSAttributedStringKey,id> *a){NSMutableDictionary *m=[a mutableCopy];m[NSFontAttributeName]=font;return m;};
 __weak typeof(self) weak=self;
 _button=[UIButton buttonWithConfiguration:c primaryAction:[UIAction actionWithHandler:^(UIAction *a){(void)a;TIOMenuSaveLine *s=weak;if(s.retry)s.retry();}]];_button.titleLabel.adjustsFontForContentSizeCategory=YES;_button.accessibilityIdentifier=@"layout-retry";
 [_button setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];[_button setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
 UIView *spacer=[UIView new];[spacer setContentHuggingPriority:UILayoutPriorityDefaultLow-1 forAxis:UILayoutConstraintAxisHorizontal];[spacer setContentCompressionResistancePriority:UILayoutPriorityDefaultLow-1 forAxis:UILayoutConstraintAxisHorizontal];
 UIStackView *line=[[UIStackView alloc]initWithArrangedSubviews:@[_icon,_spinner,_label,_button,spacer]];line.spacing=TIOSpace1;line.alignment=UIStackViewAlignmentCenter;[line setCustomSpacing:TIOSpace2 afterView:_label];
 line.translatesAutoresizingMaskIntoConstraints=NO;[self addSubview:line];
 [NSLayoutConstraint activateConstraints:@[[line.topAnchor constraintEqualToAnchor:self.topAnchor],[line.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],[line.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],[line.trailingAnchor constraintEqualToAnchor:self.trailingAnchor]]];
 self.isAccessibilityElement=YES;self.accessibilityIdentifier=@"layout-save";[self setState:TIOKitSaveNone text:nil];return self;
}
- (void)setState:(TIOKitSaveState)state text:(NSString *)text{
 TIODesignColorToken tone=state==TIOKitSaveSaved?TIODesignColorStatusOk:state==TIOKitSaveFailed?TIODesignColorStatusDanger:TIODesignColorLabelSecondary;
 _label.text=state==TIOKitSaveNone?nil:text?:TIOKitSaveStateText(state);_label.textColor=TIODesignColor(tone);
 _icon.hidden=state==TIOKitSaveSending;_icon.image=[UIImage systemImageNamed:state==TIOKitSaveFailed?@"xmark.octagon.fill":@"checkmark.circle.fill"];_icon.tintColor=TIODesignColor(tone);
 if(state==TIOKitSaveSending)[_spinner startAnimating];else [_spinner stopAnimating];
 _button.hidden=state!=TIOKitSaveFailed||!self.retry;self.hidden=state==TIOKitSaveNone;
}
- (NSString *)accessibilityLabel{return TIOKitSpoken(@[self.subject?:@"",_label.text?:@""]);}
- (NSArray<UIAccessibilityCustomAction *> *)accessibilityCustomActions{
 if(_button.hidden)return @[];__weak typeof(self) weak=self;
 return @[[[UIAccessibilityCustomAction alloc]initWithName:TIOText(@"kit.retry") actionHandler:^BOOL(UIAccessibilityCustomAction *a){(void)a;TIOMenuSaveLine *s=weak;if(s.retry)s.retry();return YES;}]];
}
/* Retry draws smaller than 44 pt; its touch area is widened to TIOHitMin. */
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event{
 if(!_button.hidden&&_button.window){CGRect r=[_button convertRect:_button.bounds toView:self];r=CGRectInset(r,-MAX(0,(TIOHitMin-r.size.width)/2),-MAX(0,(TIOHitMin-r.size.height)/2));if(CGRectContainsPoint(r,point))return _button;}
 return [super hitTest:point withEvent:event];
}
@end

/* Where the last layout read or write of this page ended. */
typedef NS_ENUM(NSUInteger,TIOMenuLayoutSave){TIOMenuLayoutSaveNone,TIOMenuLayoutSaveSending,TIOMenuLayoutSaveSaved,TIOMenuLayoutSaveFailed,TIOMenuLayoutSaveUnread};
@interface TIOMenuLayoutUI:UITableViewController
@property(nonatomic,strong) TIOMenuLayoutLink *link;
@property(nonatomic,strong) TIOTileLayoutLink *tileLink;
@property(nonatomic) BOOL layoutWanted; /* the link was busy with the Text size row when this page came to read: read once it is free */
@property(nonatomic) BOOL tilesVisible,readingTiles,tilesWanted; /* this page is visible, owns the display-only read, and has one still to start, respectively */
@property(nonatomic) BOOL tilesAnswered; /* the glasses answered this page's last tile question and the link has not dropped since: only then does the tile link tell which tiles they have */
@property(nonatomic,copy) NSString *(^firmware)(void); /* firmware label of the last status sample, nil when none */
@property(nonatomic,copy) BOOL(^refreshCaps)(void); /* asks the glasses for a status sample; NO when none can be asked for now */
@property(nonatomic,copy) uint32_t(^detent)(void); /* the D of the last fresh status sample (TDGlassesDetent), 0 when unknown */
@property(nonatomic,strong) UISegmentedControl *segments;
@property(nonatomic,strong) UIStackView *layoutBox; /* the segments and their save line */
@property(nonatomic,strong) TIOMenuSaveLine *saveLine;
@property(nonatomic,strong) TIOMenuLensView *lens;
@property(nonatomic,strong) UILabel *caption;
@property(nonatomic,strong) NSTimer *poll;
@property(nonatomic) NSUInteger pick,known; /* the layout shown and chosen, and the last one the glasses confirmed */
@property(nonatomic) NSTimeInterval capsAsked; /* uptime of the last status request for the caps bit */
@property(nonatomic) BOOL syncedCaps; /* the caps bit the last sync read: a stored carousel is drawn differently with and without it */
@property(nonatomic) TIOMenuLayoutSave saved;
@property(nonatomic) NSUInteger failedRows; /* the layout a write that failed tried to store; Retry sends it again */
@property(nonatomic,copy) NSString *drawnFooter; /* the layout footer the table last asked for */
@property(nonatomic,strong) TIOAppPresence *presence;
/* The wheel step (TMG9): the same TIOKnobStep write through this link and status read-back that Developer › Glasses runtime's Apply step made. */
@property(nonatomic,strong) TIOKnobStep *step;
@property(nonatomic) NSUInteger draft; /* the D the stepper settled on; 0 = follow what the glasses report */
@property(nonatomic) TIOKnobStepState announced;
@property(nonatomic,strong) UITableViewCell *wheelCell; /* kept: configured again in place, a tap that has not settled stays (TIOKitStepperRow) */
@property(nonatomic,weak) UIStepper *stepper;
@property(nonatomic,copy) NSString *wheelDrawn; /* what the wheel row last showed, so a tick that changes nothing leaves it (and VoiceOver focus) alone */
/* Fast turns: the level the glasses confirmed (TIOMenuLayoutLink fastTurns), or the one being written. */
@property(nonatomic,strong) UITableViewCell *fastCell;
@property(nonatomic) NSInteger fastPick; /* the level chosen here that the glasses have not confirmed, -1 none */
@property(nonatomic) BOOL fastWaits; /* chosen in the list page, which covers this one: sent once this page has read the glasses again */
@property(nonatomic) TIOKitSaveState fastSave;
@property(nonatomic,copy) NSString *fastDrawn;
@property(nonatomic) BOOL fastRead; /* this visit has read the glasses once more for the level (readFast) */
@property(nonatomic) BOOL away; /* covered by a page pushed over it (Tile order): a settled step waits until this page is back */
@property(nonatomic,copy) TIOGlassesSystem(^system)(void); /* the Strix OS the glasses run, which picks the page's texts */
@property(nonatomic) TIOGlassesSystem drawnSystem; /* the one the texts on the page were picked for */
@property(nonatomic) BOOL resume; /* a step settled or cut off while away: sent once the page has read the glasses again */
#if TIO_UI_PREVIEW
@property(nonatomic,copy) void(^previewAction)(TIOMenuLayoutUI *page); /* the fixture's change, made once the page is on screen */
#endif
@end
enum {SectionPreview,SectionLayout,SectionWheel,SectionTiles,SectionCount};
static const double CountsPerTurn=2000; /* the board estimate the items-per-turn figure is based on */
static NSUInteger ValidDetent(uint32_t d){return tml_detent_valid(d)?d:0;}
static NSString *FastName(NSInteger level){return level==TML_FAST_OFF?TIOText(@"menu.wheel.fast.off"):level==TML_FAST_NORMAL?TIOText(@"menu.wheel.fast.normal"):level==TML_FAST_STRONG?TIOText(@"menu.wheel.fast.strong"):TIOText(@"menu.wheel.unread");}
static NSString *MenuFormat(NSString *key,...){va_list args;va_start(args,key);NSString *value=[[NSString alloc]initWithFormat:TIOText(key) arguments:args];va_end(args);return value;}
/* "5.0 items per turn": one item per D counts, about 2000 / D items per turn. */
static NSString *PerTurn(double detent,TIOGlassesSystem system){return detent>0?MenuFormat(TIOGlassesTextKey(/*i18n:id*/@"menu.wheel.perTurn",system),[NSString stringWithFormat:@"%.1f",CountsPerTurn/detent]):nil;}
@implementation TIOMenuLayoutUI
- (void)viewDidLoad{
 [super viewDidLoad];self.title=TIOText(@"hub.row.menuLayout");TIOStyleResearchTable(self);self.tableView.rowHeight=UITableViewAutomaticDimension;self.tableView.estimatedRowHeight=90;
 if(!self.link)self.link=Link();
 if(!self.firmware)self.firmware=^NSString *{return TDGlassesFirmware();};
 if(!self.refreshCaps)self.refreshCaps=^BOOL{return TDGlassesCapsRefresh();};
 if(!self.detent)self.detent=^uint32_t{return TDGlassesDetent();};
 if(!self.system)self.system=^TIOGlassesSystem{return TIOGlassesSystemNow();};
 self.drawnSystem=self.system();
 self.pick=3;
 self.lens=[TIOMenuLensView new];self.lens.translatesAutoresizingMaskIntoConstraints=NO;self.lens.accessibilityIdentifier=@"layout-preview";
 self.caption=[UILabel new];self.caption.translatesAutoresizingMaskIntoConstraints=NO;self.caption.numberOfLines=0;self.caption.text=TIOText(@"tmg8.layout.previewCaption");TIODesignStyleHeaderLabel(self.caption);
 self.segments=[[UISegmentedControl alloc]initWithItems:@[TIOText(@"tmg8.layout.seg.carousel"),TIOText(@"tmg8.layout.seg.rows2"),TIOText(@"tmg8.layout.seg.rows3")]];
 self.segments.accessibilityIdentifier=@"layout-segments";[self.segments addTarget:self action:@selector(picked:) forControlEvents:UIControlEventValueChanged];
 __weak typeof(self) weak=self;
 self.saveLine=[TIOMenuSaveLine new];self.saveLine.subject=TIOText(@"tmg8.layout.header");self.saveLine.retry=^{[weak retryLayout];};
 self.layoutBox=[[UIStackView alloc]initWithArrangedSubviews:@[TIODesignSegmentedChoice(self.segments,TIOText(@"tmg8.layout.header")),self.saveLine]];self.layoutBox.axis=UILayoutConstraintAxisVertical;self.layoutBox.spacing=TIOSpace2;self.layoutBox.translatesAutoresizingMaskIntoConstraints=NO;
 self.step=[[TIOKnobStep alloc]initWithLink:self.link reported:^uint32_t{typeof(self) s=weak;return s.detent?s.detent():0;} refresh:^BOOL{typeof(self) s=weak;return s.refreshCaps?s.refreshCaps():NO;} clock:^double{return NSProcessInfo.processInfo.systemUptime;}];
 self.wheelCell=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
 self.fastCell=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];self.fastPick=-1;
 TIOAttachInfo(self,TIOText(@"hub.row.menuLayout"),[self infoText]);
 /* A real background cancels the reads (Link and TileLink); refresh only if this page is back on screen. */
 self.presence=[[TIOAppPresence alloc]initWithCenter:NSNotificationCenter.defaultCenter left:nil back:^{typeof(self) s=weak;if(s.tilesVisible&&s.view.window)[s refresh];}];
 [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(linkChanged) name:TIOProtocolLinkDidChangeNotification object:nil];
 [self render];[self configureWheel];[self configureFast];
}
/* An update restarts the glasses: an answer from before the link dropped says nothing about the next one (as in GlassesVersion.m). Nothing is asked here. */
- (void)linkChanged{if(TIOProtocolLinkState()==TIOProtocolLinkUp)return;self.tilesAnswered=NO;[self render];}
- (void)viewWillAppear:(BOOL)animated{
 [super viewWillAppear:animated];self.away=NO;self.fastRead=NO;[self refresh];
 __weak typeof(self) w=self;[self.poll invalidate];self.poll=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t){[w tick];}];
}
- (void)viewDidAppear:(BOOL)animated{
 [super viewDidAppear:animated];self.tilesVisible=YES;
 /* Let the editor cancel its own read on leave before starting the Menu page's display read. */
 [self refreshTiles];
#if TIO_UI_PREVIEW
 void(^action)(TIOMenuLayoutUI *)=self.previewAction;self.previewAction=nil;if(action)action(self);
#endif
}
/* Leaving is stopping, so a wheel tap that has not settled settles now rather than being lost with the page. Under Tile order the page keeps it
 * and sends it once it is back (a step cut off by the cancel goes again then), so tile and layout commands never overlap, as before. Leaving
 * for good, it is sent now and a step write under way is left to finish, as Apply step's was. Any other read or write of this page ends here. */
- (void)viewWillDisappear:(BOOL)animated{
 [super viewWillDisappear:animated];[self stopTileRefresh];[self.poll invalidate];self.poll=nil;
 UINavigationController *nav=self.navigationController;self.away=[nav.viewControllers containsObject:self]&&nav.topViewController!=self&&!nav.isBeingDismissed;
 TIOKitRowSettleNow(self.wheelCell);
 BOOL stepping=self.step.state==TIOKnobStepPending;if(self.away&&stepping)self.resume=YES;
 if(self.away||!stepping)[self.link cancel];
}
/* Closed with Tile order still on top: a step that waited for this page is sent now, or it would be lost. */
- (void)dealloc{if(_resume)[self applyStep];}
- (void)refresh{
 BOOL reads=!self.link.busy; /* a busy link answers at once without reading: that is not this page's read */
 self.layoutWanted=!reads;
 __weak typeof(self) w=self;
 [self.link query:^{typeof(self) s=w;if(reads)s.saved=s.link.rows?TIOMenuLayoutSaveNone:TIOMenuLayoutSaveUnread;[s sync];[s render];[s.tableView reloadData];[s askCaps];[s resumeStep];[s sendFast];[s refreshTiles];}];self.tilesWanted=YES;[self render];[self.tableView reloadData];[self refreshTiles];
}
/* Starts only while the layout link is idle (tick tries again), so the tile questions are not sent on top of a layout question or write. */
- (void)refreshTiles{
 TIOTileLayoutLink *link=self.tileLink;if(!self.tilesWanted||!self.tilesVisible||!link||link.busy||self.link.busy)return;
 self.tilesWanted=NO;self.readingTiles=YES;__weak typeof(self) weak=self;
 [link queryForDisplay:^{
  typeof(self) s=weak;if(!s.readingTiles)return;s.readingTiles=NO;s.tilesAnswered=s.tileLink.answered;
  if(!s.tilesVisible)return;
  [s render];[s.tableView reloadSections:[NSIndexSet indexSetWithIndex:SectionTiles] withRowAnimation:UITableViewRowAnimationNone];
 }];
}
- (void)stopTileRefresh{
 self.tilesVisible=NO;
 /* Cancel only our pending display read, and suppress its completion before giving the editor the link. */
 if(self.readingTiles){self.readingTiles=NO;[self.tileLink cancel];}
}
- (void)resumeStep{if(!self.resume||self.away)return;self.resume=NO;[self applyStep];[self renderWheel];}
/* The status sample that carries the caps bit goes stale (TDGlassesCapsFreshSeconds); ask again well before, so the Carousel segment does not flip off on a long visit. */
- (void)askCaps{self.capsAsked=NSProcessInfo.processInfo.systemUptime;if(self.refreshCaps)(void)self.refreshCaps();}
- (void)tick{
 if(self.layoutWanted&&!self.link.busy)[self refresh];
 [self.step poll];[self readFast];[self refreshTiles];[self render];[self renderWheel];[self sendFast];[self renderFast];
 if(!self.link.busy&&NSProcessInfo.processInfo.systemUptime-self.capsAsked>=TDGlassesCapsRefreshSeconds)[self askCaps];
}
- (void)setSaved:(TIOMenuLayoutSave)saved{
 if(_saved==saved)return;_saved=saved;BOOL shown=!self.saveLine.hidden;
 [self.saveLine setState:saved==TIOMenuLayoutSaveSending?TIOKitSaveSending:saved==TIOMenuLayoutSaveSaved?TIOKitSaveSaved:saved==TIOMenuLayoutSaveNone?TIOKitSaveNone:TIOKitSaveFailed text:saved==TIOMenuLayoutSaveUnread?TIOText(@"menu.layout.notRead"):nil];
 if(shown!=!self.saveLine.hidden&&self.tableView.window)[UIView performWithoutAnimation:^{[self.tableView performBatchUpdates:nil completion:nil];}];
 if(saved!=TIOMenuLayoutSaveNone&&saved!=TIOMenuLayoutSaveSending&&UIAccessibilityIsVoiceOverRunning())UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,self.saveLine.accessibilityLabel);
}
- (void)retryLayout{
 if(self.link.busy)return;
 if(self.saved==TIOMenuLayoutSaveUnread)[self refresh];
 else if(self.saved==TIOMenuLayoutSaveFailed&&self.failedRows&&(self.failedRows!=TIOMenuLensCarousel||self.link.glassesReportTMG8Caps))[self chooseLayout:self.failedRows];
}
/* The layout the glasses confirmed, as it is drawn: a stored carousel on a peer without the TMG8 bit draws as the 2-row grid. */
- (NSUInteger)confirmed{NSUInteger rows=self.link.rows;if(rows==TML_CAROUSEL&&!self.link.glassesReportTMG8Caps)rows=2;return rows>=1&&rows<=3?rows:0;}
- (void)sync{
 self.syncedCaps=self.link.glassesReportTMG8Caps;NSUInteger rows=[self confirmed];if(rows)self.known=rows;self.pick=rows?:(self.known?:3);
 if(rows&&self.saved==TIOMenuLayoutSaveUnread)self.saved=TIOMenuLayoutSaveNone; /* a later read (readFast, sendFast) brought the layout */
}
/* A status sample has told what these glasses run (its label is only the protocol family, so it is never shown). */
- (BOOL)firmwareKnown{return self.firmware&&self.firmware().length;}
/* Under the segments only while Carousel cannot be chosen because the glasses' firmware lacks it. Before a status sample
 * that is not known, and the line says nothing: the layout's own line says Not read. What each layout does is behind the
 * page's (i). */
- (NSString *)footer{return self.link.glassesReportTMG8Caps||![self firmwareKnown]?nil:TIOText(@"menu.layout.carouselNeedsFirmware");}
- (NSString *)layoutName:(NSUInteger)rows{return TIOText(rows==TIOMenuLensCarousel?@"tmg8.layout.seg.carousel":rows==TIOMenuLensRows2?@"tmg8.layout.seg.rows2":@"tmg8.layout.seg.rows3");}
- (NSString *)infoText{return [@[TIOText(TIOGlassesTextKey(@"menu.info.layout",self.drawnSystem)),TIOText(TIOGlassesTextKey(@"menu.info.wheel",self.drawnSystem)),TIOText(@"menu.info.fast"),TIOText(@"menu.info.tiles"),TIOText(/*i18n:id*/@"menu.info.picture")] componentsJoinedByString:@"\n\n"];}
/* The glasses' version can become known, or lapse, with the page open: its texts follow. Not under a finger on the stepper. */
- (void)followSystem{
 TIOGlassesSystem system=self.system();if(system==self.drawnSystem||self.stepper.tracking)return;
 self.drawnSystem=system;TIOAttachInfo(self,TIOText(@"hub.row.menuLayout"),[self infoText]);
 if(self.tableView.window)[UIView performWithoutAnimation:^{[self.tableView reloadSections:[NSIndexSet indexSetWithIndex:SectionWheel] withRowAnimation:UITableViewRowAnimationNone];}];
}
/* Everything that follows the link, the caps bit or the selection; cheap and idempotent, so the poll may call it. */
- (void)render{
 [self followSystem];
 BOOL tmg8=self.link.glassesReportTMG8Caps;
 /* The caps bit arrives with the status sample, usually after the layout reply: a stored carousel was read as the 2-row grid without it, so read it again once the bit changes. */
 if(tmg8!=self.syncedCaps&&!self.link.busy)[self sync];
 if(!tmg8&&self.pick==TIOMenuLensCarousel)self.pick=self.known&&self.known!=TIOMenuLensCarousel?self.known:2;
 [self.segments setEnabled:tmg8 forSegmentAtIndex:0];[self.segments setEnabled:YES forSegmentAtIndex:1];[self.segments setEnabled:YES forSegmentAtIndex:2];
 self.segments.enabled=!self.link.busy;
 if(self.segments.selectedSegmentIndex!=(NSInteger)self.pick-1)self.segments.selectedSegmentIndex=(NSInteger)self.pick-1;
 /* The tiles: by the tile version the glasses answered with on this visit and this connection, or by their Strix OS as RayNeo read it; with neither, empty squares. */
 TIOTileLayoutLink *link=self.tileLink;NSUInteger model=self.tilesAnswered?link.model:0;TIOMenuList list=TIOMenuListFor(self.system(),model);
 NSArray<NSNumber *> *visible=TIOMenuPictureTiles(list,model,link.tiles,link.hidden);
 NSUInteger focus=TIOMenuPictureFocus(visible),tile=visible[focus].unsignedIntegerValue;NSString *name=TIOText(TIOMenuTileKey(tile,list));
 [self.lens setLayout:(TIOMenuLensLayout)self.pick single:TIOMenuPictureSingle(list,self.pick) visible:visible focus:focus name:name status:TIOMenuPictureHasStatus(list,self.pick,tile)?TIOText(@"tmg8.layout.preview.status"):@""];
 NSString *layoutName=[self layoutName:self.pick];
 TIODesignStyleLensPreview(self.lens,list==TIOMenuListUnknown?MenuFormat(/*i18n:id*/@"menu.picture.unknown.a11y",layoutName):[NSString stringWithFormat:TIOText(@"tmg8.layout.preview.a11y"),layoutName,name]);
 /* The footer comes and goes with the caps bit: the section is drawn again only when its words change. */
 NSString *footer=[self footer];
 if(!(footer==self.drawnFooter||[footer isEqual:self.drawnFooter])&&self.tableView.window)[UIView performWithoutAnimation:^{[self.tableView reloadSections:[NSIndexSet indexSetWithIndex:SectionLayout] withRowAnimation:UITableViewRowAnimationNone];}];
}
- (void)picked:(UISegmentedControl *)control{
 NSUInteger rows=(NSUInteger)control.selectedSegmentIndex+1;
 if(rows==TIOMenuLensCarousel&&!self.link.glassesReportTMG8Caps){[self render];return;}
 [self chooseLayout:rows];
}
/* The layout applies on tap, as before; the line under the segments says whether the glasses stored it. */
- (void)chooseLayout:(NSUInteger)rows{
 self.pick=rows;self.saved=TIOMenuLayoutSaveSending;[self render];
 __weak typeof(self) w=self;[self.link choose:rows done:^{typeof(self) s=w;BOOL stored=s.link.rows==rows;[s sync];s.failedRows=stored?0:rows;s.saved=stored?TIOMenuLayoutSaveSaved:TIOMenuLayoutSaveFailed;[s render];[s.tableView reloadData];}];[self render];[self.tableView reloadData];
}

#pragma mark Wheel step
- (NSUInteger)reportedDetent{return ValidDetent(self.detent?self.detent():0);}
/* The D the stepper shows: the one being sent, else the user's pick, else what the glasses report, else the TMG9 default. */
- (NSUInteger)wheelShown{
 if(self.step.state==TIOKnobStepPending)return self.step.target;
 NSUInteger d=self.draft?:[self reportedDetent];return d?:(NSUInteger)TIOLensWheelDetentDefault;
}
/* Sending while the step model waits for the glasses; Saved once it confirmed by reading the status back; Not saved while the stepper shows a D the
 * glasses do not report (the write failed, or the model declined it because the link was busy). */
- (TIOKitSaveState)wheelSaveState{
 if(self.step.state==TIOKnobStepPending)return TIOKitSaveSending;
 NSUInteger reported=[self reportedDetent];if(!reported)return TIOKitSaveNone;
 if([self wheelShown]!=reported)return TIOKitSaveFailed;
 return self.step.state==TIOKnobStepConfirmed?TIOKitSaveSaved:TIOKitSaveNone;
}
/* Why the step cannot be changed here: the glasses' status has no TMG9 bit (older firmware), or there is no status sample yet. */
- (NSString *)wheelReason{return [self firmwareKnown]?TIOKitUnavailableReason(TIOKitUnavailableNeedsFirmware):TIOText(@"menu.wheel.unread");}
- (NSString *)wheelSignature{
 BOOL on=self.step.enabled;
 return [NSString stringWithFormat:@"%ld|%d|%d|%lu|%lu|%ld|%@",(long)self.drawnSystem,on,on&&!self.link.busy&&self.step.state!=TIOKnobStepPending,(unsigned long)[self wheelShown],(unsigned long)[self reportedDetent],(long)[self wheelSaveState],on?@"":[self wheelReason]];
}
- (void)configureWheel{
 UITableViewCell *c=self.wheelCell;NSString *title=TIOText(@"menu.wheel.step");__weak typeof(self) weak=self;
 if(!self.step.enabled){TIOKitUnavailableRow(c,title,[self wheelReason]);TIOKitRowSetDetail(c,PerTurn([self reportedDetent],self.drawnSystem));self.stepper=nil;}
 else{
  UIStepper *stepper=TIOKitStepperRow(c,title,[self wheelShown],TIOLensWheelDetentMin,TIOLensWheelDetentMax,TIOLensWheelDetentStep,^NSString *(double v){return [NSString stringWithFormat:@"%.0f",v];},^(double v){[weak wheelSettled:v];});
  /* Off while the link is busy or the glasses have not answered; the status line says Sending and VoiceOver hears the row dimmed. */
  stepper.enabled=!self.link.busy&&self.step.state!=TIOKnobStepPending;
  [stepper addTarget:self action:@selector(wheelStepped:) forControlEvents:UIControlEventValueChanged];self.stepper=stepper;
  TIOKitRowSetDetail(c,PerTurn(stepper.value,self.drawnSystem)); /* the stepper's value, which is a tap that has not settled yet when there is one */
  [self showWheelState];
 }
 c.accessibilityIdentifier=@"knob-step";self.wheelDrawn=[self wheelSignature];
}
- (void)showWheelState{__weak typeof(self) weak=self;TIOKitRowSetSaveState(self.wheelCell,[self wheelSaveState],^{[weak applyStep];[weak renderWheel];});}
- (void)renderWheel{
 TIOKnobStepState state=self.step.state;
 if(state!=TIOKnobStepPending&&self.draft&&self.draft==[self reportedDetent])self.draft=0; /* the glasses have it: follow what they report from now on */
 if(state!=self.announced){self.announced=state;if(state==TIOKnobStepConfirmed&&UIAccessibilityIsVoiceOverRunning())UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,TIOKitSpoken(@[TIOText(@"menu.wheel.step"),TIOKitSaveStateText(TIOKitSaveSaved)]));}
 /* A new stepper under the finger would drop the touch; the next tick catches up. */
 if(self.stepper.tracking||[[self wheelSignature]isEqual:self.wheelDrawn])return;
 [self configureWheel];
 if(self.tableView.window)[UIView performWithoutAnimation:^{[self.tableView performBatchUpdates:nil completion:nil];}];
}
/* Each tap: the items per turn follow the stepper, and a Saved or Not saved line no longer describes what is shown. Nothing is sent until the
 * taps settle (wheelSettled:). */
- (void)wheelStepped:(UIStepper *)stepper{
 if(self.step.state==TIOKnobStepPending)return;
 [self.step reset];self.announced=self.step.state;TIOKitRowSetDetail(self.wheelCell,PerTurn(stepper.value,self.drawnSystem));[self showWheelState];self.wheelDrawn=[self wheelSignature];
}
- (void)wheelSettled:(double)value{
 NSUInteger d=(NSUInteger)llround(value);if(!tml_detent_valid((unsigned)d)||self.step.state==TIOKnobStepPending||!self.step.enabled)return;
 self.draft=d==[self reportedDetent]?0:d;[self.step reset];self.announced=self.step.state;
 if(self.away){self.resume=self.draft!=0;[self renderWheel];return;} /* settled as Tile order covered the page: sent when it is back */
 [self applyStep];[self renderWheel];
}
/* What the Apply step button did: the chosen D, unless the glasses already report it, through the knob step model (write, then status read-back). */
- (void)applyStep{
 NSUInteger reported=[self reportedDetent],draft=[self wheelShown];
 if(!draft||draft==reported||self.step.state==TIOKnobStepPending)return;
 if([self.step apply:draft])self.announced=self.step.state;
}

#pragma mark Fast turns
- (NSInteger)fastShown{return self.fastPick>=0?self.fastPick:self.link.fastTurns;}
- (NSString *)fastSignature{
 BOOL on=self.link.glassesReportFastTurnCaps;
 return [NSString stringWithFormat:@"%d|%ld|%ld|%@",on,(long)[self fastShown],(long)self.fastSave,on?@"":[self wheelReason]];
}
- (void)configureFast{
 UITableViewCell *c=self.fastCell;NSString *title=TIOText(@"menu.wheel.fast");__weak typeof(self) weak=self;
 if(!self.link.glassesReportFastTurnCaps)TIOKitUnavailableRow(c,title,[self wheelReason]);
 else{TIOKitValueRow(c,title,FastName([self fastShown]));TIOKitRowSetSaveState(c,self.fastSave,^{typeof(self) s=weak;s.fastWaits=s.fastPick>=0;[s sendFast];[s renderFast];});}
 c.accessibilityIdentifier=@"knob-fast";self.fastDrawn=[self fastSignature];
}
- (void)renderFast{
 if([[self fastSignature]isEqual:self.fastDrawn])return;
 [self configureFast];
 if(self.tableView.window)[UIView performWithoutAnimation:^{[self.tableView performBatchUpdates:nil completion:nil];}];
}
/* The bit comes with the status sample that the page asks for after its first read, so on a first visit that read did not ask for the level.
 * Read once more then, once a visit; a wheel tap that has not settled, a step write, a chosen level and the tiles' read go first. */
- (void)readFast{
 if(self.fastRead||self.away||self.fastWaits||self.readingTiles||self.step.state==TIOKnobStepPending||!self.link.fastTurnsUnread)return;
 if(self.stepper&&(self.stepper.tracking||self.stepper.value!=(double)[self wheelShown]))return;
 self.fastRead=YES;__weak typeof(self) w=self;[self.link query:^{typeof(self) s=w;[s sync];[s render];[s renderWheel];[s renderFast];}];
}
/* The list page covers this one, whose leaving ends the link's reads: the choice waits until this page is back and has read the glasses. */
- (void)openFast{
 NSInteger shown=[self fastShown];if(!self.link.glassesReportFastTurnCaps||self.fastSave==TIOKitSaveSending)return;
 if(shown<0){self.fastRead=NO;[self readFast];return;} /* Not read yet: a tap reads it */
 NSArray<TIOKitChoice *> *choices=@[[TIOKitChoice choiceWithTitle:FastName(TML_FAST_OFF) detail:TIOText(@"menu.wheel.fast.offDetail")],
  [TIOKitChoice choiceWithTitle:FastName(TML_FAST_NORMAL) detail:TIOText(@"menu.wheel.fast.normalDetail")],
  [TIOKitChoice choiceWithTitle:FastName(TML_FAST_STRONG) detail:TIOText(@"menu.wheel.fast.strongDetail")]];
 TIOKitChoiceModel *model=[[TIOKitChoiceModel alloc]initWithChoices:choices current:shown];__weak typeof(self) weak=self;
 [self.navigationController pushViewController:[[TIOKitChoiceController alloc]initWithTitle:TIOText(@"menu.wheel.fast") model:model footer:nil chose:^(NSInteger level){
  typeof(self) s=weak;if(!s||level<0||level>=TML_FAST_LEVELS)return;s.fastPick=level;s.fastWaits=YES;s.fastSave=TIOKitSaveSending;[s renderFast];
 }]animated:YES];
}
/* Sends a level that waits, when this page is on screen and neither link is busy; the page's tick asks again otherwise. */
- (void)sendFast{
 if(!self.fastWaits||self.away||self.link.busy||self.readingTiles||self.step.state==TIOKnobStepPending)return;
 self.fastWaits=NO;NSInteger level=self.fastPick;if(level<0)return;
 if(!self.link.glassesReportFastTurnCaps){self.fastSave=TIOKitSaveFailed;return;}
 self.fastSave=TIOKitSaveSending;__weak typeof(self) weak=self;
 [self.link chooseFastTurns:(NSUInteger)level done:^{
  typeof(self) s=weak;if(!s)return;BOOL stored=s.link.rows&&s.link.fastTurns==level;
  if(stored)s.fastPick=-1;s.fastSave=stored?TIOKitSaveSaved:TIOKitSaveFailed;[s sync];[s render];[s renderFast];
  if(UIAccessibilityIsVoiceOverRunning())UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,TIOKitSpoken(@[TIOText(@"menu.wheel.fast"),TIOKitSaveStateText(s.fastSave)]));
 }];
}

#pragma mark Table
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{return SectionCount;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{return s==SectionWheel?2:1;}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{return s==SectionLayout?TIOText(@"tmg8.layout.header"):s==SectionWheel?TIOText(@"menu.wheel.header"):s==SectionTiles?TIOText(@"menu.tiles.header"):nil;}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s{
 if(s==SectionLayout){self.drawnFooter=[self footer];return self.drawnFooter;}
 return s==SectionWheel?TIOText(TIOGlassesTextKey(@"menu.wheel.footer",self.drawnSystem)):nil;
}
/* How many tiles the menu shows, once the tile order has been read (Tile order and visibility); Camera always shows. */
- (NSString *)tilesShown{
 TIOTileLayoutLink *link=self.tileLink;NSUInteger shown=link.tiles.count,hidden=link.hidden;if(!shown)return nil;
 for(;hidden;hidden&=hidden-1)shown--;
 return MenuFormat(/*i18n:id*/@"menu.tiles.shown",(unsigned long)shown);
}
- (void)embed:(UIView *)view in:(UITableViewCell *)c top:(CGFloat)top bottom:(CGFloat)bottom{
 [view removeFromSuperview];[c.contentView addSubview:view];
 [NSLayoutConstraint activateConstraints:@[[view.leadingAnchor constraintEqualToAnchor:c.contentView.leadingAnchor constant:TIOSpace4],[view.trailingAnchor constraintEqualToAnchor:c.contentView.trailingAnchor constant:-TIOSpace4],[view.topAnchor constraintEqualToAnchor:c.contentView.topAnchor constant:top],[view.bottomAnchor constraintEqualToAnchor:c.contentView.bottomAnchor constant:-bottom]]];
}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 if(p.section==SectionWheel&&p.row==1){[self configureFast];return self.fastCell;}
 if(p.section==SectionWheel){if(!self.stepper.tracking)[self configureWheel];return self.wheelCell;}
 UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];TIOStyleResearchCell(c);c.textLabel.numberOfLines=0;c.detailTextLabel.numberOfLines=0;
 if(p.section==SectionTiles){TIOKitValueRow(c,TIOText(@"tmg4.tiles.title"),[self tilesShown]);c.accessibilityIdentifier=@"layout-tiles";return c;}
 if(p.section==SectionPreview){
  c.selectionStyle=UITableViewCellSelectionStyleNone;c.textLabel.text=nil;c.detailTextLabel.text=nil;c.accessibilityIdentifier=@"layout-lens";
  UIView *lens=self.lens;[lens removeFromSuperview];[self.caption removeFromSuperview];[c.contentView addSubview:lens];[c.contentView addSubview:self.caption];
  [NSLayoutConstraint activateConstraints:@[[lens.leadingAnchor constraintEqualToAnchor:c.contentView.leadingAnchor constant:TIOSpace3],[lens.trailingAnchor constraintEqualToAnchor:c.contentView.trailingAnchor constant:-TIOSpace3],[lens.topAnchor constraintEqualToAnchor:c.contentView.topAnchor constant:TIOSpace3],
   [lens.heightAnchor constraintEqualToAnchor:lens.widthAnchor multiplier:TIOLensMenuH/TIOLensPageW],
   [self.caption.leadingAnchor constraintEqualToAnchor:c.contentView.leadingAnchor constant:TIOSpace4],[self.caption.trailingAnchor constraintEqualToAnchor:c.contentView.trailingAnchor constant:-TIOSpace4],[self.caption.topAnchor constraintEqualToAnchor:lens.bottomAnchor constant:TIOSpace2],[self.caption.bottomAnchor constraintEqualToAnchor:c.contentView.bottomAnchor constant:-TIOSpace3]]];
  return c;
 }
 c.selectionStyle=UITableViewCellSelectionStyleNone;c.textLabel.text=nil;c.detailTextLabel.text=nil;c.accessibilityIdentifier=@"layout-choice";[self embed:self.layoutBox in:c top:TIOSpace2 bottom:TIOSpace2];return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];
 if(p.section==SectionTiles&&self.navigationController){
  [self stopTileRefresh];
  [self.navigationController pushViewController:TIOTileEditorController() animated:YES];
 }
 else if(p.section==SectionWheel&&p.row==1)[self openFast];
}
@end
UIViewController *TIOMenuLayoutController(void){TIOMenuLayoutUI *c=[[TIOMenuLayoutUI alloc]initWithStyle:UITableViewStyleInsetGrouped];c.tileLink=TileLink();return c;}

static BOOL TileMenuSend(NSData *data){
 id plugin=TIOProtocolPlugin(TIOFeature_menu);Class td=NSClassFromString(@"FlutterStandardTypedData"),mc=NSClassFromString(@"FlutterMethodCall");SEL wrap=NSSelectorFromString(@"typedDataWithBytes:"),make=NSSelectorFromString(@"methodCallWithMethodName:arguments:"),handle=NSSelectorFromString(@"handleMethodCall:result:");
 if(!plugin||![plugin respondsToSelector:handle]||![td respondsToSelector:wrap]||![mc respondsToSelector:make])return NO;
 NSMutableDictionary *args=[TIOProtocolRoute(15)mutableCopy];if(![args[@"deviceId"]isEqual:TIOProtocolDevice()])return NO;args[@"payload"]=((id(*)(id,SEL,id))objc_msgSend)(td,wrap,data);
 @try{id call=((id(*)(id,SEL,id,id))objc_msgSend)(mc,make,@"rayneonet_sendMessage",args);((void(*)(id,SEL,id,id))objc_msgSend)(plugin,handle,call,[^(id result){(void)result;} copy]);return YES;}@catch(NSException *e){return NO;}
}
static TIOTileLayoutLink *TileLink(void){
 static TIOTileLayoutLink *link;static dispatch_once_t once;dispatch_once(&once,^{link=[[TIOTileLayoutLink alloc]initWithPeer:^{return TIOProtocolDevice();} allowed:^BOOL{
  id stage=TIOOTAFlashStatus()[@"stage"];return TIOAppPresenceAllows(UIApplication.sharedApplication.applicationState)&&[stage isKindOfClass:NSNumber.class]&&[stage doubleValue]==0;
 } clock:^{return NSProcessInfo.processInfo.systemUptime;} send:^BOOL(NSData *data){return TileMenuSend(data);}];
 static TIOAppPresence *presence;presence=[[TIOAppPresence alloc]initWithCenter:NSNotificationCenter.defaultCenter left:^{[link cancel];} back:nil];});return link;   /* as Link() */
}
@interface TIOTileEditor:UITableViewController<TIOLeaveGuard>
@property(nonatomic,strong) TIOTileLayoutLink *link;
@property(nonatomic,strong) NSMutableArray<NSNumber *> *draft;
@property(nonatomic) NSUInteger hidden;
@property(nonatomic) NSUInteger draftModel; /* the model this draft was loaded from, 0 for the built-in order */
@property(nonatomic) BOOL edited; /* the draft was changed on the page since the glasses' order was loaded into it */
@property(nonatomic) BOOL kept; /* the latest read left an unsaved edit in place */
@property(nonatomic) BOOL visible,readSucceeded; /* this editor is on screen and its latest read succeeded, respectively */
@property(nonatomic,strong) TIOAppPresence *presence;
#if TIO_UI_PREVIEW
@property(nonatomic,copy) void(^previewAction)(TIOTileEditor *page); /* the fixture's change, made once the page is on screen */
#endif
@end
/* Our tiles in the built-in order of a model with `count` of them. */
static NSMutableArray<NSNumber *> *BuiltInTiles(NSUInteger count){NSMutableArray<NSNumber *> *all=[NSMutableArray new];for(NSUInteger k=0;k<count;k++)[all addObject:@(k)];return all;}
@implementation TIOTileEditor
- (void)viewDidLoad{[super viewDidLoad];self.title=TIOText(@"tmg4.tiles.title");TIOStyleResearchTable(self);self.tableView.rowHeight=UITableViewAutomaticDimension;self.tableView.estimatedRowHeight=62;self.tableView.editing=YES;self.tableView.allowsSelectionDuringEditing=YES;
 /* A real background cancels the grant (TileLink). The draft remains visible if edited, but the controls wait for a
  * successful read after foregrounding. Only a tap on Read from glasses, or another model, replaces an edited draft. */
 __weak typeof(self) weak=self;
 self.presence=[[TIOAppPresence alloc]initWithCenter:NSNotificationCenter.defaultCenter left:^{weak.readSucceeded=NO;}
  back:^{typeof(self) s=weak;if(s.visible&&s.view.window)[s read];}];}
/* Back with changes that are not saved asks first (confirmLeaving:); the swipe back is off while there are any. Only over another page:
 * on a page with no Back button a back action would add one. */
- (void)viewWillAppear:(BOOL)animated{
 [super viewWillAppear:animated];self.visible=YES;[self read];[self guardSwipe];__weak typeof(self) weak=self;
 self.navigationItem.backAction=self.navigationController.viewControllers.firstObject==self?nil:[UIAction actionWithHandler:^(UIAction *a){(void)a;[weak leave];}];
}
#if TIO_UI_PREVIEW
- (void)viewDidAppear:(BOOL)animated{[super viewDidAppear:animated];void(^action)(TIOTileEditor *)=self.previewAction;self.previewAction=nil;if(action)action(self);}
#endif
- (void)viewWillDisappear:(BOOL)animated{[super viewWillDisappear:animated];self.visible=NO;self.readSucceeded=NO;[self.link cancel];self.navigationController.interactivePopGestureRecognizer.enabled=YES;}
- (void)setEdited:(BOOL)edited{_edited=edited;[self guardSwipe];}
- (void)guardSwipe{UINavigationController *nav=self.navigationController;if(nav.topViewController==self)nav.interactivePopGestureRecognizer.enabled=!self.edited;}
- (void)leave{__weak typeof(self) weak=self;void(^pop)(void)=^{[weak.navigationController popViewControllerAnimated:YES];};if(![self confirmLeaving:pop])pop();}
- (BOOL)confirmLeaving:(void(^)(void))leave{
 if(!self.edited)return NO;
 TIOConfirm(self,TIOText(@"menu.tiles.discard.title"),TIOText(@"menu.tiles.discard.message"),TIOText(@"menu.tiles.discard.action"),YES,leave);return YES;
}
- (void)loadDraft{self.draft=[self.link.tiles mutableCopy];self.hidden=self.link.hidden;self.draftModel=self.link.model;self.edited=self.kept=NO;}
- (BOOL)hasReadTiles{return self.readSucceeded&&self.draftModel==self.link.model&&self.link.tiles.count!=0;}
/* The model the rows of our tiles follow: the draft's while it is shown, else the one the glasses answered with. Before they answer, the six
 * tiles of version 3: Tuner is listed only for glasses that have version 4. */
- (BOOL)showsDraft{return self.edited||[self hasReadTiles];}
- (const TIOTileModel *)rowModel{return TIOTileModelFor((unsigned)([self showsDraft]?self.draftModel:self.link.model))?:&TIOTileModelV3;}
- (BOOL)canChangeTiles{return self.visible&&[self hasReadTiles]&&!self.link.busy;}
- (void)readAsked:(BOOL)asked completion:(void(^)(void))done{
 if(!self.visible||self.link.busy)return;
 self.readSucceeded=self.kept=NO;__weak typeof(self) weak=self;
 [self.link query:^{
  typeof(self) s=weak;if(!s.visible)return;
  /* Retained tiles alone are not a successful read: only this QUERY can have given a fresh grant. */
  s.readSucceeded=s.link.ready&&s.link.model!=0&&s.link.tiles.count!=0;
  if(s.readSucceeded){if(TIOTileReadShowsGlasses(asked,s.edited,s.draftModel,s.link.model))[s loadDraft];else s.kept=YES;}
  [s.tableView reloadData];if(s.readSucceeded&&done)done();
 }];[self.tableView reloadData];
}
- (void)read{[self readAsked:NO completion:nil];}
/* Save only after a successful editor read. Restore and save sends the built-in order on purpose, once confirmed. */
- (void)save{if([self canChangeTiles])[self write];}
- (void)applyRestore{
 if(![self canChangeTiles]||!self.link.ready)return;
 self.draft=BuiltInTiles(self.link.tiles.count);self.hidden=0;self.edited=YES;[self sendDraft];
}
- (void)restore{
 if(!self.visible||self.link.busy)return;
 __weak typeof(self) weak=self;
 TIOConfirm(self,TIOText(@"menu.tiles.restore.title"),TIOText(@"menu.tiles.restore.message"),TIOText(@"menu.tiles.restore.action"),YES,^{
  typeof(self) s=weak;if(!s.visible||s.link.busy)return;
  if([s canChangeTiles]&&s.link.ready)[s applyRestore];
  else [s readAsked:NO completion:^{[weak applyRestore];}];
 });
}
- (void)write{
 if(![self canChangeTiles])return;
 __weak typeof(self) weak=self;
 if(!self.link.ready){
  NSUInteger model=self.draftModel;
  [self readAsked:NO completion:^{typeof(self) s=weak;if(s.draftModel==model&&s.link.ready)[s write];}];return;
 }
 [self sendDraft];
}
- (void)sendDraft{
 NSArray<NSNumber *> *tiles=[self.draft copy];__weak typeof(self) weak=self;NSUInteger hidden=self.hidden;
 [self.link saveTiles:tiles hidden:hidden done:^{typeof(self) s=weak;if(!s.visible)return;if([s.link.tiles isEqual:tiles]&&s.link.hidden==hidden)[s loadDraft];[s.tableView reloadData];}];[self.tableView reloadData];
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{(void)t;return 3;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{(void)t;return s==0?(NSInteger)[self stockPictures].count:s==1?(NSInteger)[self rowModel]->ours:3;}
/* The glasses' own names once they are known to run 1.0.7.22, else the older ones. */
- (NSString *)tileName:(NSUInteger)picture{return TIOText(TIOMenuTileKey(picture,TIOMenuListFor(TIOGlassesSystemNow(),[self showsDraft]?self.draftModel:self.link.model)));}
/* The fixed tiles of the version the glasses answered with, less the one the phone has no name for (1.0.6.11's fifth). Empty until they answer. */
- (NSArray<NSNumber *> *)stockPictures{
 NSMutableArray<NSNumber *> *all=[NSMutableArray new];
 for(unsigned id=0;id<self.link.stockCount;id++){unsigned picture=TIOTilePicture((unsigned)self.link.model,id);if(picture!=TIO_TILE_NO_PICTURE)[all addObject:@(picture)];}
 return all;
}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{
 if(s==0)return [self tableView:t numberOfRowsInSection:0]?TIOText(@"tmg4.tiles.stock"):nil;
 return s==1?TIOText(@"tmg4.tiles.custom"):TIOText(@"tmg4.tiles.changes");
}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s{(void)t;return s==1?TIOText(@"tmg4.tiles.instructions"):s==2?TIOTileReadNote(self.link.note,self.kept&&[self hasReadTiles]):nil;}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 (void)t;UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];TIOStyleResearchCell(c);c.textLabel.numberOfLines=0;c.detailTextLabel.numberOfLines=0;
 if(p.section==0){NSArray<NSNumber *> *stock=[self stockPictures];c.textLabel.text=p.row<(NSInteger)stock.count?[self tileName:stock[p.row].unsignedIntegerValue]:nil;c.detailTextLabel.text=TIOText(@"tmg4.tiles.fixed");c.selectionStyle=UITableViewCellSelectionStyleNone;}
 else if(p.section==1){BOOL showDraft=[self showsDraft],editable=[self canChangeTiles];const TIOTileModel *m=[self rowModel];
  if(p.row>=(NSInteger)m->ours)return c; /* a row of the model before, drawn until the table is loaded again */
  NSUInteger k=showDraft?self.draft[p.row].unsignedIntegerValue:(NSUInteger)p.row;
  c.textLabel.text=[self tileName:TIOTilePicture(m->version,m->stock+(unsigned)k)];c.showsReorderControl=editable;c.selectionStyle=UITableViewCellSelectionStyleNone;
  if(k==m->ours-1){c.detailTextLabel.text=TIOText(@"tmg4.tiles.camera");c.accessoryType=UITableViewCellAccessoryCheckmark;c.editingAccessoryType=UITableViewCellAccessoryCheckmark;}
  else{UISwitch *toggle=[UISwitch new];toggle.tag=k;toggle.on=!showDraft||!(self.hidden&(1u<<k));toggle.onTintColor=TIODesignColor(TIODesignColorAccentFill);toggle.accessibilityLabel=c.textLabel.text;toggle.enabled=editable;[toggle addTarget:self action:@selector(visibility:) forControlEvents:UIControlEventValueChanged];c.accessoryView=toggle;c.editingAccessoryView=toggle;}
 }else{[self styleAction:c row:p.row];}
 return c;
}
/* Save is the primary action; Read and Restore are secondary. The link's status
 * sentence is stated once, in this section's footer, not under every button. Save is off until the order was read. */
- (void)styleAction:(UITableViewCell *)c row:(NSInteger)row{
 NSString *titles[]={TIOText(@"tmg4.tiles.save"),TIOText(@"tmg4.tiles.read"),TIOText(@"tmg4.tiles.reset")};NSString *ids[]={@"tiles-save",@"tiles-read",@"tiles-reset"};
 BOOL enabled=row==0?[self canChangeTiles]:!self.link.busy,primary=row==0;
 c.detailTextLabel.text=nil;c.backgroundColor=UIColor.clearColor;c.backgroundView=nil;c.selectedBackgroundView=nil;c.selectionStyle=UITableViewCellSelectionStyleNone;
 c.textLabel.text=titles[row];c.textLabel.hidden=YES; /* the capsule label below is drawn instead, so the table styling cannot recolor it */
 UIColor *ink=!enabled?TIODesignColor(TIODesignColorLabelTertiary):primary?TIODesignColor(TIODesignColorOnAccent):TIODesignColor(TIODesignColorAccent);
 UIView *capsule=[UIView new];capsule.translatesAutoresizingMaskIntoConstraints=NO;capsule.userInteractionEnabled=NO;capsule.layer.cornerRadius=TIOButtonHeight/2;capsule.layer.cornerCurve=kCACornerCurveContinuous;
 capsule.backgroundColor=!enabled?TIODesignColor(TIODesignColorBgSunken):primary?TIODesignColor(TIODesignColorAccentFill):TIODesignColor(TIODesignColorAccentSoft);
 UILabel *label=[UILabel new];label.translatesAutoresizingMaskIntoConstraints=NO;label.text=titles[row];label.textAlignment=NSTextAlignmentCenter;label.numberOfLines=0;label.textColor=ink;label.font=TIODesignFont(TIODesignTextStyleHeadline);label.adjustsFontForContentSizeCategory=YES;label.isAccessibilityElement=NO;
 [capsule addSubview:label];[c.contentView insertSubview:capsule atIndex:0];
 [NSLayoutConstraint activateConstraints:@[[label.leadingAnchor constraintEqualToAnchor:capsule.leadingAnchor constant:TIOSpace4],[label.trailingAnchor constraintEqualToAnchor:capsule.trailingAnchor constant:-TIOSpace4],[label.topAnchor constraintEqualToAnchor:capsule.topAnchor constant:TIOSpace3],[label.bottomAnchor constraintEqualToAnchor:capsule.bottomAnchor constant:-TIOSpace3]]];
 NSLayoutConstraint *tall=[capsule.heightAnchor constraintGreaterThanOrEqualToConstant:primary?TIOButtonHeight:TIOHitMin];
 [NSLayoutConstraint activateConstraints:@[[capsule.leadingAnchor constraintEqualToAnchor:c.contentView.leadingAnchor constant:TIOSpace4],[capsule.trailingAnchor constraintEqualToAnchor:c.contentView.trailingAnchor constant:-TIOSpace4],[capsule.topAnchor constraintEqualToAnchor:c.contentView.topAnchor constant:TIOSpace1],[capsule.bottomAnchor constraintEqualToAnchor:c.contentView.bottomAnchor constant:-TIOSpace1],tall]];
 c.userInteractionEnabled=enabled;c.accessibilityTraits=UIAccessibilityTraitButton|(enabled?0:UIAccessibilityTraitNotEnabled);c.accessibilityLabel=titles[row];c.accessibilityIdentifier=ids[row];
}
- (void)visibility:(UISwitch *)sender{if(sender.tag<0||sender.tag>=(NSInteger)[self rowModel]->ours-1||![self canChangeTiles])return;if(sender.on)self.hidden&=~(1u<<sender.tag);else self.hidden|=1u<<sender.tag;self.edited=YES;}
- (BOOL)tableView:(UITableView *)t canEditRowAtIndexPath:(NSIndexPath *)p{(void)t;return p.section==1;}
- (BOOL)tableView:(UITableView *)t canMoveRowAtIndexPath:(NSIndexPath *)p{(void)t;return p.section==1&&[self canChangeTiles];}
- (UITableViewCellEditingStyle)tableView:(UITableView *)t editingStyleForRowAtIndexPath:(NSIndexPath *)p{(void)t;(void)p;return UITableViewCellEditingStyleNone;}
- (BOOL)tableView:(UITableView *)t shouldIndentWhileEditingRowAtIndexPath:(NSIndexPath *)p{(void)t;(void)p;return NO;}
- (NSIndexPath *)tableView:(UITableView *)t targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)from toProposedIndexPath:(NSIndexPath *)to{(void)t;return to.section==1?to:from;}
- (void)tableView:(UITableView *)t moveRowAtIndexPath:(NSIndexPath *)from toIndexPath:(NSIndexPath *)to{(void)t;if(![self tableView:t canMoveRowAtIndexPath:from]||to.section!=1||from.row>=(NSInteger)self.draft.count||to.row>=(NSInteger)self.draft.count)return;NSNumber *tile=self.draft[from.row];[self.draft removeObjectAtIndex:from.row];[self.draft insertObject:tile atIndex:to.row];self.edited=YES;}
/* The capsules are buttons, not list rows: no hairline between them. Hide the separator with a zero-length one, exactly as wide as the cell (an inset larger than the cell draws the line in the margin outside the card). */
- (void)tableView:(UITableView *)t willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)p{(void)t;if(p.section==2)cell.separatorInset=UIEdgeInsetsMake(0,cell.bounds.size.width,0,0);}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{[t deselectRowAtIndexPath:p animated:YES];if(p.section!=2)return;if(p.row==1)[self readAsked:YES completion:nil];else if(p.row==0)[self save];else [self restore];}
@end
UIViewController *TIOTileEditorController(void){TIOTileEditor *c=[[TIOTileEditor alloc]initWithStyle:UITableViewStyleInsetGrouped];c.link=TileLink();return c;}
#if TIO_UI_PREVIEW
/* The preview link's send block owns these canned settings banks. */
@interface TIOTilePreviewBanks:NSObject
- (instancetype)initWithGlasses:(const TIOTileGlasses *)glasses hidden:(unsigned)hidden;
- (BOOL)answer:(NSData *)data wire:(uint8_t *)wire;
@end
@implementation TIOTilePreviewBanks {
 const TIOTileGlasses *_glasses;
 void *_state;
}
- (instancetype)initWithGlasses:(const TIOTileGlasses *)glasses hidden:(unsigned)hidden{
 if(!(self=[super init]))return nil;
 _glasses=glasses;_state=glasses->make();uint8_t reversed[TIO_TILE_OURS_MAX];const unsigned ours=glasses==&TIOTileGlassesV4?7:6;
 for(unsigned i=0;i<ours;i++)reversed[i]=(uint8_t)(ours-1-i);
 if(!_state||!glasses->preset(_state,reversed,hidden))return nil;
 return self;
}
- (void)dealloc{if(_state)_glasses->destroy(_state);}
- (BOOL)answer:(NSData *)data wire:(uint8_t *)wire{
 uint32_t now=(uint32_t)(uint64_t)(NSProcessInfo.processInfo.systemUptime*1000);
 return _glasses->answer(_state,data.bytes,data.length,wire,now,99);
}
@end
/* A tile link with canned glasses: the order reversed, the modules of the mask hidden (0x03: Display and Navigation). With unread the first
 * question cannot be sent; without glasses none can. */
static TIOTileLayoutLink *PreviewTileLink(const TIOTileGlasses *glasses,unsigned hidden,BOOL unread){
 __block NSUInteger sends=0;TIOTilePreviewBanks *banks=glasses?[[TIOTilePreviewBanks alloc]initWithGlasses:glasses hidden:hidden]:nil;
 __block __weak TIOTileLayoutLink *weak=nil;
 TIOTileLayoutLink *link=[[TIOTileLayoutLink alloc]initWithPeer:^{return @"preview-tiles";} allowed:^BOOL{return YES;} clock:^{return NSProcessInfo.processInfo.systemUptime;} send:^BOOL(NSData *data){
  if(unread&&sends++==0)return NO;
  if(!banks)return NO;
  uint8_t wire[TIO_TILE_WIRE];
  if([banks answer:data wire:wire]){
   NSDictionary *event=@{@"eventType":@"messageReceived",@"message":@{@"deviceId":@"preview-tiles",@"businessId":@15,@"payload":[NSData dataWithBytes:wire length:sizeof wire]}};[weak consume:event];
  }
  return YES;
 }];weak=link;return link;
}
/* The page with canned glasses. fixture: @"" (a reversed order read, then Save as Main.m taps it), @"unread" (the first read cannot be sent,
 * the glasses answer later, and Save is tapped: nothing may be written), @"leave" (an edit, then Back: the discard question), @"restore"
 * (Restore tapped: its question), @"v2" (1.0.6.11 glasses), @"v3" (only our six tiles) or @"v4" (our seven, with Tuner). leave is pushed over a page, so it has a Back button. */
UIViewController *TIOTileEditorPreviewController(NSString *fixture){
 BOOL unread=[fixture isEqual:@"unread"],leave=[fixture isEqual:@"leave"],restore=[fixture isEqual:@"restore"];
 TIOTileEditor *c=[[TIOTileEditor alloc]initWithStyle:UITableViewStyleInsetGrouped];
 c.link=PreviewTileLink([fixture isEqual:@"v4"]?&TIOTileGlassesV4:[fixture isEqual:@"v3"]?&TIOTileGlassesV3:[fixture isEqual:@"v2"]?&TIOTileGlassesV2:&TIOTileGlassesV1,0x03,unread);
 NSIndexPath *save=[NSIndexPath indexPathForRow:0 inSection:2],*reset=[NSIndexPath indexPathForRow:2 inSection:2];
 /* The third custom tile moved up one place, then the page's own read, as when the app comes back. */
 if([fixture isEqual:@"kept"])c.previewAction=^(TIOTileEditor *page){
  [page tableView:page.tableView moveRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:1] toIndexPath:[NSIndexPath indexPathForRow:1 inSection:1]];[page read];
  [page.tableView layoutIfNeeded];[page.tableView scrollRectToVisible:[page.tableView rectForSection:2] animated:NO];
 };
 if(unread)c.previewAction=^(TIOTileEditor *page){[page.tableView scrollToRowAtIndexPath:reset atScrollPosition:UITableViewScrollPositionBottom animated:NO];[page tableView:page.tableView didSelectRowAtIndexPath:save];};
 if(restore)c.previewAction=^(TIOTileEditor *page){[page.tableView scrollToRowAtIndexPath:reset atScrollPosition:UITableViewScrollPositionBottom animated:NO];[page tableView:page.tableView didSelectRowAtIndexPath:reset];};
 if(!leave)return c;
 /* The third custom tile moved up one place, then Back as the bar's button sends it. */
 c.previewAction=^(TIOTileEditor *page){
  [page tableView:page.tableView moveRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:1] toIndexPath:[NSIndexPath indexPathForRow:1 inSection:1]];[page.tableView reloadData];
  [page.navigationItem.backAction performWithSender:nil target:nil];
 };
 UIViewController *under=[UIViewController new];under.title=TIOText(@"hub.row.menuLayout");under.view.backgroundColor=TIODesignColor(TIODesignColorBg);
 UINavigationController *hub=TIOCreateTurboHub(under);[hub pushViewController:c animated:NO];return hub;
}
#endif
#if TIO_UI_PREVIEW
#include "diagnostics.h"
#include "knob_calibration.h"
/* Canned glasses for the preview gate. The layout link, the knob step model, the status session and the codecs are the real ones; only the glasses
 * are simulated. As on a cold app run, the caps bits and D arrive with the status sample the page asks for after the layout reply. Fixtures:
 * tmg8 (carousel stored, fixed step 300), tmg7 (three rows, no carousel, the 600 older glasses report), layout-failed (TMG8 glasses refuse the 2-row
 * layout), layout-unread (nothing reaches the glasses: neither the layout read nor the status request can be sent), knob-tmg9 (D = 400),
 * knob-tmg9-confirmed (450 saved and read back), knob-tmg9-failed (the glasses refuse 450), knob-tmg9-sending (450 sent, no answer yet),
 * knob-tmg9-left (450 tapped, the page left before it settled, opened again) and knob-tmg8 (as tmg8); knob-fast (glasses with fast turns, Normal),
 * knob-fast-saved (Strong chosen and stored) and knob-fast-late (the first read is not sent, the second one is answered). All of them run 1.0.6.11 and answer the
 * tile question in version 2 (tmg7: version 1; layout-unread: not asked). layout-10722 (Strix OS 1.0.7.22, carousel stored, Music
 * hidden instead) and layout-10722-rows (three rows) answer in version 3; layout-unknown (three rows) has no known system, and its link drops after
 * the answer. */
UIViewController *TIOMenuLayoutPreviewController(NSString *fixture){
 BOOL now=[fixture hasPrefix:@"layout-10722"],unknown=[fixture isEqual:@"layout-unknown"];
 BOOL fast=[fixture hasPrefix:@"knob-fast"],tmg9=now||unknown||fast||[fixture hasPrefix:@"knob-tmg9"],tmg7=[fixture isEqual:@"tmg7"],refuse=[fixture isEqual:@"knob-tmg9-failed"]||[fixture isEqual:@"layout-failed"];
 BOOL mute=[fixture isEqual:@"knob-tmg9-sending"],unsent=[fixture isEqual:@"layout-unread"];__block BOOL late=[fixture isEqual:@"knob-fast-late"];
 __block uint32_t glassesD=tmg9?TK_DETENT_DEFAULT:tmg7?TK_DETENT_LEGACY:TK_DETENT_RAW;__block unsigned rows=tmg7||unknown||[fixture isEqual:@"layout-10722-rows"]?3:TML_CAROUSEL,generation=7;__block uint8_t fastTurns=TML_FAST_NORMAL+1;
 __block __weak TDRuntimeSession *weakRuntime=nil;__block __weak TIOMenuLayoutLink *weakLink=nil;
 TDRuntimeSession *runtime=[[TDRuntimeSession alloc]initWithPeer:^{return @"preview-layout";} allowed:^BOOL{return YES;} clock:^{return NSProcessInfo.processInfo.systemUptime;} send:^BOOL(TDCommand q){
  if(q.op!=TDQ_STATUS||unsent)return NO;
  TDSample s={.build=TD_BUILD_TMG6,.kind=TD_STATUS,.session=q.session,.sequence=q.sequence,.caps=fast?TD_CAPS_TMG9|TD_CAP_KNOB_FAST:tmg9?TD_CAPS_TMG9:tmg7?TD_CAPS_TMG6:TD_CAPS_TMG8,.detent=glassesD};memset(s.build_sha,0x66,32);
  uint8_t raw[TD_WIRE_BYTES];if(!td_encode(&s,raw,sizeof raw))return NO;[weakRuntime receive:[NSData dataWithBytes:raw length:sizeof raw] device:@"preview-layout"];return YES;
 }];weakRuntime=runtime;
 TIOMenuLayoutLink *link=[[TIOMenuLayoutLink alloc]initWithPeer:^{return @"preview-layout";} allowed:^BOOL{return YES;} clock:^{return NSProcessInfo.processInfo.systemUptime;} caps:^uint32_t{return weakRuntime.glassesCaps;} send:^BOOL(NSData *data){
  if(late){late=NO;return NO;}
  TMLCommand q;uint8_t raw[32];if(unsent||!tml_uncarrier(data.bytes,data.length,raw,false)||!tml_decode(raw,32,&q))return NO;
  if(q.op==TML_SET&&mute)return YES; /* sent, and the glasses never answer: the link gives up after 3 s */
  unsigned result=TML_OK;
  if(q.op==TML_SET){if(refuse)result=TML_STORAGE;else{if(q.detent)glassesD=q.detent;if(q.fast)fastTurns=q.fast;if(q.rows!=rows){rows=q.rows;generation++;}}}
  TMLState state={.token=q.op==TML_QUERY?99:0,.stored={.rows=rows,.generation=generation,.fast=fastTurns}};uint8_t reply[32],wire[74];tml_reply(reply,&state,&q,result);tml_carrier(wire,reply,true);
  [weakLink consume:@{@"eventType":@"messageReceived",@"message":@{@"deviceId":@"preview-layout",@"businessId":@15,@"payload":[NSData dataWithBytes:wire length:74]}}];return YES;
 }];weakLink=link;
 TIOTileLayoutLink *tileLink=PreviewTileLink(unsent?NULL:now?&TIOTileGlassesV3:tmg7?&TIOTileGlassesV1:&TIOTileGlassesV2,[fixture isEqual:@"layout-10722"]?0x04:0x03,NO);
 TIOGlassesSystem system=now?TIOGlassesSystem10722:unknown?TIOGlassesSystemUnknown:TIOGlassesSystemOld;
 TIOMenuLayoutUI *(^make)(void)=^TIOMenuLayoutUI *{
  TIOMenuLayoutUI *c=[[TIOMenuLayoutUI alloc]initWithStyle:UITableViewStyleInsetGrouped];c.link=link;c.tileLink=tileLink;
  c.firmware=^NSString *{return runtime.glassesFirmware;};c.system=^TIOGlassesSystem{return system;};c.refreshCaps=^BOOL{return [runtime query];};c.detent=^uint32_t{return runtime.glassesDetent;};return c;
 };
 TIOMenuLayoutUI *c=make();
 /* The user's change, made once the page has read the glasses: 450 with the stepper, or the 2-row layout. knob-tmg9-left taps 450 and leaves before
  * the tap settles; the page opened again in its place reads 450 from the glasses, which it does only if the leaving page sent it. */
 if([fixture isEqual:@"layout-failed"])c.previewAction=^(TIOMenuLayoutUI *page){[page chooseLayout:2];};
 else if([fixture isEqual:@"knob-tmg9-left"])c.previewAction=^(TIOMenuLayoutUI *page){
  UIStepper *stepper=page.stepper;stepper.value=450;[stepper sendActionsForControlEvents:UIControlEventValueChanged];
  [page.navigationController setViewControllers:@[make()] animated:NO];
 };
 else if(unknown)c.previewAction=^(TIOMenuLayoutUI *page){(void)page;TIOProtocolObserveLink(@{@"eventType":@"bleStateChanged",@"device":@{@"id":@"preview-layout",@"isConnected":@NO}});};
 else if([fixture isEqual:@"knob-fast-saved"])c.previewAction=^(TIOMenuLayoutUI *page){page.fastPick=TML_FAST_STRONG;page.fastWaits=YES;[page sendFast];[page renderFast];};
 else if([fixture hasPrefix:@"knob-tmg9-"])c.previewAction=^(TIOMenuLayoutUI *page){page.draft=450;[page applyStep];[page.step poll];[page renderWheel];};
 return c;
}
#endif
