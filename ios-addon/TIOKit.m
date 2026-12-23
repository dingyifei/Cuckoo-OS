#import "TIOKit.h"
#import "TIOLanguage.h"

/* Sizes the design drafts draw that are not tokens of their own, made from tokens. */
static const CGFloat KitDisc=TIOHitMin+TIOSpace1/2;       /* 46 pt: the glasses disc on the status card */
static const CGFloat KitStripDisc=TIOIconTile+TIOSpace1;  /* 34 pt: the icon disc on a running strip */
static const CGFloat KitRing=TIOHitMin*2+TIOSpace6+TIOSpace1;   /* 116 pt: a battery gauge at the Large text size */
static const CGFloat KitRingLine=TIOSpace2+TIOSpace1/2;       /* 10 pt: its stroke */

#pragma mark Shared pieces

static BOOL KitAX(UITraitCollection *traits){return UIContentSizeCategoryIsAccessibilityCategory(traits.preferredContentSizeCategory);}

static UILabel *KitLabelOf(Class cls,UIFont *font,TIODesignColorToken color){
 UILabel *l=[cls new];l.font=font;l.textColor=TIODesignColor(color);l.numberOfLines=0;l.adjustsFontForContentSizeCategory=YES;return l;
}
static UILabel *KitLabel(UIFont *font,TIODesignColorToken color){return KitLabelOf(UILabel.class,font,color);}
static UIStackView *KitStack(NSArray<UIView *> *views,UILayoutConstraintAxis axis,CGFloat spacing,UIStackViewAlignment alignment){
 UIStackView *s=[[UIStackView alloc]initWithArrangedSubviews:views];s.axis=axis;s.spacing=spacing;s.alignment=alignment;return s;
}
static void KitPin(UIView *view,UIView *host,CGFloat vertical,CGFloat horizontal){
 view.translatesAutoresizingMaskIntoConstraints=NO;[host addSubview:view];
 [NSLayoutConstraint activateConstraints:@[[view.topAnchor constraintEqualToAnchor:host.topAnchor constant:vertical],[view.bottomAnchor constraintEqualToAnchor:host.bottomAnchor constant:-vertical],
  [view.leadingAnchor constraintEqualToAnchor:host.leadingAnchor constant:horizontal],[view.trailingAnchor constraintEqualToAnchor:host.trailingAnchor constant:-horizontal]]];
}
/* A symbol that follows Dynamic Type through its text style. Decorative: the element around it says the same in words. */
static UIImageView *KitSymbol(NSString *name,UIFontTextStyle style,UIImageSymbolWeight weight,TIODesignColorToken color){
 UIImageSymbolConfiguration *c=[[UIImageSymbolConfiguration configurationWithTextStyle:style] configurationByApplyingConfiguration:[UIImageSymbolConfiguration configurationWithWeight:weight]];
 UIImageView *v=[[UIImageView alloc]initWithImage:[UIImage systemImageNamed:name withConfiguration:c]];
 v.tintColor=TIODesignColor(color);v.contentMode=UIViewContentModeCenter;v.isAccessibilityElement=NO;v.accessibilityElementsHidden=YES;
 [v setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
 [v setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
 return v;
}
/* A glyph centred in a fixed disc: the disc does not grow with the text, so the glyph keeps the text style's size at Large. */
static UIView *KitDiscView(NSString *symbol,CGFloat side,TIODesignTextStyle style,UIImageSymbolWeight weight,TIODesignColorToken fill,TIODesignColorToken ink){
 UIView *disc=[UIView new];disc.backgroundColor=TIODesignColor(fill);disc.layer.cornerRadius=side/2;
 UIImageSymbolConfiguration *c=[UIImageSymbolConfiguration configurationWithPointSize:TIODesignTextStyleSize(style) weight:weight];
 UIImageView *glyph=[[UIImageView alloc]initWithImage:[UIImage systemImageNamed:symbol withConfiguration:c]?:[UIImage systemImageNamed:@"circle" withConfiguration:c]];
 glyph.tintColor=TIODesignColor(ink);glyph.contentMode=UIViewContentModeCenter;glyph.translatesAutoresizingMaskIntoConstraints=NO;[disc addSubview:glyph];
 disc.translatesAutoresizingMaskIntoConstraints=NO;disc.isAccessibilityElement=NO;disc.accessibilityElementsHidden=YES;
 [NSLayoutConstraint activateConstraints:@[[disc.widthAnchor constraintEqualToConstant:side],[disc.heightAnchor constraintEqualToConstant:side],
  [glyph.centerXAnchor constraintEqualToAnchor:disc.centerXAnchor],[glyph.centerYAnchor constraintEqualToAnchor:disc.centerYAnchor]]];
 return disc;
}
static UIImageView *KitChevron(void){return KitSymbol(@"chevron.right",UIFontTextStyleFootnote,UIImageSymbolWeightSemibold,TIODesignColorLabelTertiary);}
/* A small capsule button: a text style for its title, foreground and fill tokens (fill < 0: none). */
static UIButton *KitSmallButton(NSString *title,UIFont *font,TIODesignColorToken ink,TIODesignColorToken fill,NSDirectionalEdgeInsets insets){
 UIButtonConfiguration *c=UIButtonConfiguration.plainButtonConfiguration;
 c.title=title;c.baseForegroundColor=TIODesignColor(ink);c.cornerStyle=UIButtonConfigurationCornerStyleCapsule;c.contentInsets=insets;
 if((NSInteger)fill>=0)c.background.backgroundColor=TIODesignColor(fill);
 c.titleTextAttributesTransformer=^NSDictionary<NSAttributedStringKey,id> *(NSDictionary<NSAttributedStringKey,id> *attributes){
  NSMutableDictionary *m=[attributes mutableCopy];m[NSFontAttributeName]=font;return m;
 };
 UIButton *b=[UIButton buttonWithConfiguration:c primaryAction:nil];b.titleLabel.adjustsFontForContentSizeCategory=YES;
 [b setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
 [b setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
 return b;
}
/* A small button may draw smaller than 44 pt; its touch area is widened to hit-min inside the view that holds it. */
static UIView *KitHit(UIView *host,UIButton *button,CGPoint point){
 if(!button||button.hidden||!button.enabled||!button.window)return nil;
 CGRect r=[button convertRect:button.bounds toView:host];
 r=CGRectInset(r,-MAX(0,(TIOHitMin-r.size.width)/2),-MAX(0,(TIOHitMin-r.size.height)/2));
 return CGRectContainsPoint(r,point)?button:nil;
}
static void KitAnnounce(NSString *text){if(text.length&&UIAccessibilityIsVoiceOverRunning())UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification,text);}

#pragma mark Glasses status card

/* A battery bar: a bg-sunken capsule track with an accent fill for the level. */
@interface TIOKitBar:UIView
@property(nonatomic) CGFloat fraction;
@end
@implementation TIOKitBar{UIView *_fill;}
- (instancetype)initWithFrame:(CGRect)frame{
 if(!(self=[super initWithFrame:frame]))return nil;
 self.backgroundColor=TIODesignColor(TIODesignColorBgSunken);self.clipsToBounds=YES;
 _fill=[UIView new];_fill.backgroundColor=TIODesignColor(TIODesignColorAccent);[self addSubview:_fill];
 self.isAccessibilityElement=NO;return self;
}
- (CGSize)intrinsicContentSize{return CGSizeMake(UIViewNoIntrinsicMetric,TIOSpace2);}
- (void)setFraction:(CGFloat)fraction{_fraction=MAX(0,MIN(1,fraction));[self setNeedsLayout];}
- (void)layoutSubviews{
 [super layoutSubviews];CGFloat h=self.bounds.size.height;
 self.layer.cornerRadius=h/2;_fill.layer.cornerRadius=h/2;
 _fill.frame=CGRectMake(0,0,round(self.bounds.size.width*_fraction),h);
}
@end

#pragma mark Battery gauges

/* One side's ring: a bg-sunken track, an accent arc for the level from the top, and the level, or why there is none,
 * inside. It grows with the text size up to the room two rings have side by side on a phone. */
@interface TIOKitRing:UIView
- (void)setPercent:(NSInteger)percent reason:(NSString *)reason;
@end
@implementation TIOKitRing{CAShapeLayer *_track,*_fill;UILabel *_inside;NSLayoutConstraint *_size;CGFloat _fraction;}
- (instancetype)initWithFrame:(CGRect)frame{
 if(!(self=[super initWithFrame:frame]))return nil;
 _track=[CAShapeLayer layer];_fill=[CAShapeLayer layer];
 for(CAShapeLayer *l in @[_track,_fill]){l.fillColor=UIColor.clearColor.CGColor;l.lineWidth=KitRingLine;l.lineCap=kCALineCapRound;[self.layer addSublayer:l];}
 _inside=KitLabel(TIODesignFont(TIODesignTextStyleSubheadline),TIODesignColorLabelSecondary);_inside.textAlignment=NSTextAlignmentCenter;
 _inside.numberOfLines=2;_inside.adjustsFontSizeToFitWidth=YES;_inside.minimumScaleFactor=.4;_inside.translatesAutoresizingMaskIntoConstraints=NO;[self addSubview:_inside];
 _size=[self.widthAnchor constraintEqualToConstant:KitRing];
 // The words stay inside the ring: a square inscribed in its inner circle is about 0.7 of the diameter.
 [NSLayoutConstraint activateConstraints:@[_size,[self.heightAnchor constraintEqualToAnchor:self.widthAnchor],
  [_inside.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],[_inside.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
  [_inside.widthAnchor constraintLessThanOrEqualToAnchor:self.widthAnchor multiplier:.68],[_inside.heightAnchor constraintLessThanOrEqualToAnchor:self.heightAnchor multiplier:.68]]];
 self.isAccessibilityElement=NO;self.accessibilityElementsHidden=YES;[self fitSize];return self;
}
- (void)fitSize{
 CGFloat scaled=[[UIFontMetrics metricsForTextStyle:UIFontTextStyleTitle1] scaledValueForValue:KitRing compatibleWithTraitCollection:self.traitCollection];
 _size.constant=round(MIN(scaled,KitRing+TIOSpace8+TIOSpace2));
}
- (void)setPercent:(NSInteger)percent reason:(NSString *)reason{
 BOOL known=percent>=0&&percent<=100;_fraction=known?percent/100.0:0;
 if(known){
  NSMutableAttributedString *t=[[NSMutableAttributedString alloc]initWithString:[NSString stringWithFormat:@"%ld",(long)percent]
   attributes:@{NSFontAttributeName:TIODesignMonospacedDigitFont(TIODesignTextStyleLargeTitle),NSForegroundColorAttributeName:TIODesignColor(TIODesignColorLabel)}];
  [t appendAttributedString:[[NSAttributedString alloc]initWithString:@"%" attributes:@{NSFontAttributeName:TIODesignFontWeight(TIODesignTextStyleSubheadline,UIFontWeightSemibold),NSForegroundColorAttributeName:TIODesignColor(TIODesignColorLabelSecondary)}]];
  _inside.attributedText=t;_inside.numberOfLines=1;
 }else{_inside.attributedText=nil;_inside.font=TIODesignFont(reason.length?TIODesignTextStyleSubheadline:TIODesignTextStyleTitle2);_inside.textColor=TIODesignColor(reason.length?TIODesignColorLabelSecondary:TIODesignColorLabelTertiary);
  _inside.text=reason.length?reason:@"—";_inside.numberOfLines=2;}
 [self setNeedsLayout];
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous{[super traitCollectionDidChange:previous];[self fitSize];[self setNeedsLayout];}
- (void)layoutSubviews{
 [super layoutSubviews];CGFloat d=MIN(self.bounds.size.width,self.bounds.size.height);if(d<=KitRingLine)return;
 UIBezierPath *path=[UIBezierPath bezierPathWithArcCenter:CGPointMake(self.bounds.size.width/2,self.bounds.size.height/2) radius:(d-KitRingLine)/2 startAngle:-M_PI_2 endAngle:3*M_PI_2 clockwise:YES];
 _track.path=path.CGPath;_fill.path=path.CGPath;_fill.strokeEnd=_fraction;_fill.hidden=_fraction<=0;
 // Layer colours do not follow the appearance by themselves: they are resolved for the ring's traits each layout.
 _track.strokeColor=[TIODesignColor(TIODesignColorBgSunken) resolvedColorWithTraitCollection:self.traitCollection].CGColor;
 _fill.strokeColor=[TIODesignColor(TIODesignColorAccent) resolvedColorWithTraitCollection:self.traitCollection].CGColor;
}
@end

@implementation TIOKitBatteryGauges{TIOKitRing *_rings[2];}
- (instancetype)initWithFrame:(CGRect)frame{
 if(!(self=[super initWithFrame:frame]))return nil;
 _leftPercent=_rightPercent=TIOKitNoBattery;NSMutableArray<UIView *> *columns=[NSMutableArray new];
 for(NSUInteger i=0;i<2;i++){
  _rings[i]=[TIOKitRing new];
  UILabel *name=KitLabel(TIODesignFontWeight(TIODesignTextStyleSubheadline,UIFontWeightSemibold),TIODesignColorLabel);name.textAlignment=NSTextAlignmentCenter;
  name.text=TIOText(i?@"kit.battery.rightName":@"kit.battery.leftName");
  [columns addObject:KitStack(@[_rings[i],name],UILayoutConstraintAxisVertical,TIOSpace2,UIStackViewAlignmentCenter)];
 }
 UIStackView *row=KitStack(columns,UILayoutConstraintAxisHorizontal,TIOSpace8,UIStackViewAlignmentTop);
 row.translatesAutoresizingMaskIntoConstraints=NO;[self addSubview:row];
 [NSLayoutConstraint activateConstraints:@[[row.topAnchor constraintEqualToAnchor:self.topAnchor],[row.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
  [row.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],[row.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.leadingAnchor],
  [columns[0].widthAnchor constraintEqualToAnchor:columns[1].widthAnchor]]];
 self.isAccessibilityElement=YES;self.accessibilityTraits=UIAccessibilityTraitStaticText;self.accessibilityIdentifier=@"kit-gauges";
 [self update];return self;
}
- (void)setLeftPercent:(NSInteger)p{_leftPercent=p;[self update];}
- (void)setRightPercent:(NSInteger)p{_rightPercent=p;[self update];}
- (void)setLeftReason:(NSString *)r{_leftReason=[r copy];[self update];}
- (void)setRightReason:(NSString *)r{_rightReason=[r copy];[self update];}
- (void)update{
 [_rings[0] setPercent:_leftPercent reason:_leftReason];[_rings[1] setPercent:_rightPercent reason:_rightReason];
 self.accessibilityLabel=TIOKitGaugesSpoken(_leftPercent,_rightPercent,_leftReason,_rightReason);
}
// The number's fonts are in its attributed text, which does not follow the text size by itself.
- (void)traitCollectionDidChange:(UITraitCollection *)previous{[super traitCollectionDidChange:previous];[self update];}
@end

/* A wrapping label in a centred horizontal stack is measured at a guessed width, narrower than the one it is laid out at,
 * so a long name made the card a line or more too tall, with its words floating in the extra room. This label wraps at the
 * width it was given, and measures itself again when that changes. */
@interface TIOKitWrapLabel:UILabel
@end
@implementation TIOKitWrapLabel
- (void)setBounds:(CGRect)bounds{
 [super setBounds:bounds];CGFloat w=bounds.size.width;
 if(w>0&&fabs(self.preferredMaxLayoutWidth-w)>.5){self.preferredMaxLayoutWidth=w;[self invalidateIntrinsicContentSize];}
}
@end

static UILabel *KitWrapLabel(UIFont *font,TIODesignColorToken color){return KitLabelOf(TIOKitWrapLabel.class,font,color);}

@implementation TIOKitGlassesCard{UIStackView *_root;BOOL _ax;}
- (instancetype)initWithInfo:(TIOKitGlassesInfo *)info{
 if(!(self=[super initWithFrame:CGRectZero]))return nil;
 self.backgroundColor=TIODesignColor(TIODesignColorBgRaised);
 self.layer.cornerRadius=TIORadiusLG;self.layer.cornerCurve=kCACornerCurveContinuous;
 self.isAccessibilityElement=YES;self.accessibilityIdentifier=@"kit-card";
 [self.heightAnchor constraintGreaterThanOrEqualToConstant:TIOHitMin].active=YES;
 _info=info?:[TIOKitGlassesInfo new];[self rebuild];return self;
}
- (void)setInfo:(TIOKitGlassesInfo *)info{_info=info?:[TIOKitGlassesInfo new];[self rebuild];}
- (void)traitCollectionDidChange:(UITraitCollection *)previous{
 [super traitCollectionDidChange:previous];
 if(KitAX(self.traitCollection)!=_ax)[self rebuild];
}
- (void)setHighlighted:(BOOL)highlighted{
 [super setHighlighted:highlighted];
 self.backgroundColor=TIODesignColor(highlighted&&_info.opens?TIODesignColorAccentSoft:TIODesignColorBgRaised);
}
- (UIStackView *)barFor:(BOOL)left percent:(NSInteger)percent{
 UILabel *side=KitLabel(TIODesignFontWeight(TIODesignTextStyleSubheadline,UIFontWeightSemibold),TIODesignColorLabelSecondary);
 side.text=TIOText(left?@"kit.battery.leftShort":@"kit.battery.rightShort");
 UILabel *number=KitLabel(TIODesignMonospacedDigitFont(TIODesignTextStyleSubheadline),TIODesignColorLabel);
 number.text=[NSString stringWithFormat:@"%ld%%",(long)percent];number.textAlignment=NSTextAlignmentRight;number.numberOfLines=1;
 TIOKitBar *bar=[TIOKitBar new];bar.fraction=percent/100.0;
 for(UILabel *l in @[side,number]){
  [l setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
  [l setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
 }
 return KitStack(@[side,bar,number],UILayoutConstraintAxisHorizontal,TIOSpace2,UIStackViewAlignmentCenter);
}
- (void)rebuild{
 [_root removeFromSuperview];_ax=KitAX(self.traitCollection);
 TIOKitGlassesInfo *info=_info;
 UIView *disc=KitDiscView(@"eyeglasses",KitDisc,TIODesignTextStyleTitle2,UIImageSymbolWeightRegular,TIODesignColorAccentSoft,TIODesignColorAccent);
 UILabel *name=KitWrapLabel(TIODesignFont(TIODesignTextStyleHeadline),TIODesignColorLabel);name.text=info.name;name.accessibilityIdentifier=@"kit-card-name";
 UILabel *detail=KitWrapLabel(TIODesignFont(TIODesignTextStyleSubheadline),TIODesignColorLabelSecondary);detail.text=info.detail;detail.hidden=!info.detail.length;
 UIStackView *labels=KitStack(@[name,detail],UILayoutConstraintAxisVertical,TIOSpace1/2,UIStackViewAlignmentFill);
 UIView *pill=TIODesignStatusPill((TIODesignStatus)info.status,info.statusWord?:@"");
 // A stack view has no size of its own, so the priorities go on the labels: the name takes the room, the pill hugs its word.
 for(UILabel *l in @[name,detail]){
  [l setContentHuggingPriority:UILayoutPriorityDefaultLow-1 forAxis:UILayoutConstraintAxisHorizontal];
  [l setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
 }
 for(UIView *v in pill.subviews)if([v isKindOfClass:UILabel.class]){
  [v setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
  [v setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];
 }
 // At accessibility sizes the pill drops under the name, as on the hub card today.
 UIStackView *head=KitStack(@[disc,labels,pill],_ax?UILayoutConstraintAxisVertical:UILayoutConstraintAxisHorizontal,TIOSpace3,_ax?UIStackViewAlignmentLeading:UIStackViewAlignmentCenter);
 // Stacked, the labels take the full width so they wrap at the card's edge, not at their first guess.
 if(_ax)[labels.widthAnchor constraintEqualToAnchor:head.widthAnchor].active=YES;
 NSMutableArray<UIView *> *top=[NSMutableArray arrayWithObject:head];
 if(info.opens)[top addObject:KitChevron()];
 UIStackView *root=KitStack(@[KitStack(top,UILayoutConstraintAxisHorizontal,TIOSpace2,UIStackViewAlignmentCenter)],UILayoutConstraintAxisVertical,TIOSpace3,UIStackViewAlignmentFill);
 NSMutableArray<UIStackView *> *bars=[NSMutableArray new];
 BOOL anySide=(info.leftPercent>=0&&info.leftPercent<=100)||(info.rightPercent>=0&&info.rightPercent<=100);
 // The Glasses page: the two gauges the Battery page opens with; the card's one element already reads both sides.
 if(info.gauges&&anySide){
  TIOKitBatteryGauges *gauges=[TIOKitBatteryGauges new];gauges.leftPercent=info.leftPercent;gauges.rightPercent=info.rightPercent;
  gauges.isAccessibilityElement=NO;gauges.accessibilityElementsHidden=YES;gauges.accessibilityIdentifier=nil;[root addArrangedSubview:gauges];
 }
 if(!info.gauges&&info.leftPercent>=0&&info.leftPercent<=100)[bars addObject:[self barFor:YES percent:info.leftPercent]];
 if(!info.gauges&&info.rightPercent>=0&&info.rightPercent<=100)[bars addObject:[self barFor:NO percent:info.rightPercent]];
 if(bars.count){
  [root addArrangedSubview:KitStack(bars,UILayoutConstraintAxisVertical,TIOSpace2,UIStackViewAlignmentFill)];
  // The side letters and the numbers line up in columns.
  for(NSUInteger i=1;i<bars.count;i++)for(NSUInteger k=0;k<3;k+=2)
   [bars[i].arrangedSubviews[k].widthAnchor constraintEqualToAnchor:bars[0].arrangedSubviews[k].widthAnchor].active=YES;
 }
 if(info.statusLine.length){UILabel *line=KitLabel(TIODesignFont(TIODesignTextStyleSubheadline),TIODesignColorLabelSecondary);line.text=info.statusLine;
  if(info.gauges&&anySide)line.textAlignment=NSTextAlignmentCenter;[root addArrangedSubview:line];}
 root.userInteractionEnabled=NO;KitPin(root,self,TIOSpace4,TIOSpace4);_root=root;
 self.userInteractionEnabled=info.opens;
 self.accessibilityLabel=info.spokenLabel;
 self.accessibilityTraits=info.opens?UIAccessibilityTraitButton:UIAccessibilityTraitStaticText;
}
@end

#pragma mark Running strips

@implementation TIOKitRunningItem
+ (instancetype)itemWithSymbol:(NSString *)symbol title:(NSString *)title detail:(NSString *)detail end:(void (^)(void))end{
 TIOKitRunningItem *item=[self new];item->_symbol=[symbol copy]?:@"circle";item->_title=[title copy]?:@"";item->_detail=[detail copy];
 item->_end=[end copy];
 return item;
}
/* What a strip is built from, as against the words it shows. */
- (NSString *)kind{return [NSString stringWithFormat:@"%@|%@|%d%d",_symbol,_identifier?:@"",_end!=nil,_open!=nil];}
@end

/* A strip's words: one VoiceOver element, which opens the strip's page when activated. */
@interface TIOKitStripWords:UIStackView
@property(nonatomic,copy) BOOL (^activate)(void);
@end
@implementation TIOKitStripWords
- (BOOL)accessibilityActivate{return self.activate?self.activate():NO;}
@end

/* A strip that opens its page is one control: a touch anywhere but End is the strip's (hitTest), so it highlights and
 * opens on release. */
@interface TIOKitStripView:UIControl
@property(nonatomic,strong) TIOKitRunningItem *item;
@end
@implementation TIOKitStripView{UIStackView *_root;TIOKitStripWords *_info;UILabel *_title,*_detail;UIButton *_end;NSLayoutConstraint *_infoWidth;}
- (instancetype)initWithItem:(TIOKitRunningItem *)item index:(NSUInteger)index{
 if(!(self=[super initWithFrame:CGRectZero]))return nil;
 self.backgroundColor=TIODesignColor(TIODesignColorAccentSoft);self.layer.cornerCurve=kCACornerCurveContinuous;
 UIView *disc=KitDiscView(item.symbol,KitStripDisc,TIODesignTextStyleHeadline,UIImageSymbolWeightSemibold,TIODesignColorAccentFill,TIODesignColorOnAccent);
 _title=KitLabel(TIODesignFontWeight(TIODesignTextStyleSubheadline,UIFontWeightSemibold),TIODesignColorLabel);
 _detail=KitLabel(TIODesignFont(TIODesignTextStyleFootnote),TIODesignColorLabelSecondary);
 UIStackView *text=KitStack(@[_title,_detail],UILayoutConstraintAxisVertical,0,UIStackViewAlignmentFill);
 // A strip that opens its page shows a chevron where End would be; with End, End holds that place.
 NSMutableArray<UIView *> *parts=[NSMutableArray arrayWithObjects:disc,text,nil];if(item.open&&!item.end)[parts addObject:KitChevron()];
 _info=[[TIOKitStripWords alloc]initWithArrangedSubviews:parts];_info.axis=UILayoutConstraintAxisHorizontal;_info.spacing=TIOSpace3;_info.alignment=UIStackViewAlignmentCenter;
 NSString *identifier=item.identifier?:[NSString stringWithFormat:@"kit-strip-%lu",(unsigned long)index];
 __weak typeof(self) weak=self;
 _info.activate=^BOOL{void (^open)(void)=weak.item.open;if(open)open();return open!=nil;};
 NSMutableArray<UIView *> *row=[NSMutableArray arrayWithObject:_info];
 if(item.end){
  // Destructive but soft: status-danger on bg-raised holds 5.4:1 in light, where red on its own tint over accent-soft does not.
  _end=KitSmallButton(TIOText(@"kit.end"),TIODesignFontWeight(TIODesignTextStyleSubheadline,UIFontWeightSemibold),TIODesignColorStatusDanger,TIODesignColorBgRaised,
                      NSDirectionalEdgeInsetsMake(TIOSpace2,TIOSpace4,TIOSpace2,TIOSpace4));
  [_end addAction:[UIAction actionWithHandler:^(UIAction *a){void (^end)(void)=weak.item.end;if(end)end();}] forControlEvents:UIControlEventTouchUpInside];
  _end.isAccessibilityElement=YES;_end.accessibilityLabel=TIOText(@"kit.end");_end.accessibilityIdentifier=[identifier stringByAppendingString:@"-end"];[row addObject:_end];
  // The strip's words carry End as an action too.
  _info.accessibilityCustomActions=@[[[UIAccessibilityCustomAction alloc]initWithName:TIOText(@"kit.end") actionHandler:^BOOL(UIAccessibilityCustomAction *a){void (^end)(void)=weak.item.end;if(end)end();return end!=nil;}]];
 }
 if(item.open)[self addAction:[UIAction actionWithHandler:^(UIAction *a){void (^open)(void)=weak.item.open;if(open)open();}] forControlEvents:UIControlEventTouchUpInside];
 _root=KitStack(row,UILayoutConstraintAxisHorizontal,TIOSpace3,UIStackViewAlignmentCenter);
 KitPin(_root,self,TIOSpace3,TIOSpace3);_infoWidth=[_info.widthAnchor constraintEqualToAnchor:_root.widthAnchor];[self layoutForTraits];
 _info.isAccessibilityElement=YES;_info.accessibilityIdentifier=identifier;_info.accessibilityTraits=item.open?UIAccessibilityTraitButton:UIAccessibilityTraitStaticText;
 self.accessibilityElements=_end?@[_info,_end]:@[_info];
 self.item=item;return self;
}
/* The words change in place; the kind (symbol, End, open) was checked by the stack. */
- (void)setItem:(TIOKitRunningItem *)item{
 _item=item;_title.text=item.title;_detail.text=item.detail;_detail.hidden=!item.detail.length;
 _info.accessibilityLabel=TIOKitStripSpoken(item.title,item.detail);_end.accessibilityValue=item.title;
}
- (void)layoutForTraits{
 BOOL ax=KitAX(self.traitCollection);
 // Stacked at accessibility sizes: the words take the full width and End sits under them.
 _root.axis=ax?UILayoutConstraintAxisVertical:UILayoutConstraintAxisHorizontal;_root.alignment=ax?UIStackViewAlignmentLeading:UIStackViewAlignmentCenter;
 _infoWidth.active=ax;
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous{[super traitCollectionDidChange:previous];[self layoutForTraits];}
- (void)layoutSubviews{[super layoutSubviews];self.layer.cornerRadius=MIN(TIORadiusLG,self.bounds.size.height/2);}
- (void)setHighlighted:(BOOL)highlighted{[super setHighlighted:highlighted];self.backgroundColor=TIODesignColor(highlighted&&_item.open?TIODesignColorBgSunken:TIODesignColorAccentSoft);}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event{
 UIView *end=KitHit(self,_end,point);if(end)return end;
 if(_item.open&&self.userInteractionEnabled&&!self.hidden)return [self pointInside:point withEvent:event]?self:nil;
 return [super hitTest:point withEvent:event];
}
@end

@implementation TIOKitRunningStack{UIStackView *_stack;NSLayoutConstraint *_empty;}
- (instancetype)initWithFrame:(CGRect)frame{
 if(!(self=[super initWithFrame:frame]))return nil;
 _stack=KitStack(@[],UILayoutConstraintAxisVertical,TIOSpace3,UIStackViewAlignmentFill);KitPin(_stack,self,0,0);
 _empty=[self.heightAnchor constraintEqualToConstant:0];
 self.items=@[];return self;
}
- (void)setItems:(NSArray<TIOKitRunningItem *> *)items{
 NSArray<TIOKitRunningItem *> *old=_items;_items=[items copy]?:@[];
 NSArray<TIOKitStripView *> *strips=(NSArray<TIOKitStripView *> *)_stack.arrangedSubviews;
 if(old.count==_items.count&&strips.count==_items.count&&[[old valueForKey:@"kind"] isEqual:[_items valueForKey:@"kind"]]){
  [_items enumerateObjectsUsingBlock:^(TIOKitRunningItem *item,NSUInteger i,BOOL *stop){strips[i].item=item;}];return;
 }
 for(UIView *v in _stack.arrangedSubviews){[_stack removeArrangedSubview:v];[v removeFromSuperview];}
 [_items enumerateObjectsUsingBlock:^(TIOKitRunningItem *item,NSUInteger i,BOOL *stop){[self->_stack addArrangedSubview:[[TIOKitStripView alloc]initWithItem:item index:i]];}];
 // Nothing running takes no room: hidden collapses it in a stack, and the zero height holds it anywhere else.
 self.hidden=!_items.count;_empty.active=!_items.count;
}
@end

#pragma mark Function tiles

@implementation TIOKitTile
+ (instancetype)tileWithSymbol:(NSString *)symbol section:(NSInteger)section title:(NSString *)title state:(NSString *)state live:(BOOL)live open:(void (^)(void))open{
 TIOKitTile *t=[self new];t->_symbol=[symbol copy]?:@"circle";t->_section=section;t->_title=[title copy]?:@"";t->_state=[state copy];t->_live=live;
 t->_open=[open copy];if(!t->_open)t->_open=^{};
 return t;
}
/* What a tile is built from, as against its state line. */
- (NSString *)kind{return [NSString stringWithFormat:@"%@|%ld|%@|%@",_symbol,(long)_section,_title,_identifier?:@""];}
@end

@interface TIOKitTileView:UIControl
@property(nonatomic,strong) TIOKitTile *tile;
@end
@implementation TIOKitTileView{UILabel *_state;}
- (instancetype)initWithTile:(TIOKitTile *)tile index:(NSUInteger)index{
 if(!(self=[super initWithFrame:CGRectZero]))return nil;
 self.backgroundColor=TIODesignColor(TIODesignColorBgRaised);self.layer.cornerRadius=TIORadiusLG;self.layer.cornerCurve=kCACornerCurveContinuous;
 UIImageView *icon=[[UIImageView alloc]initWithImage:TIODesignHubIcon(tile.symbol,tile.section)];
 // The icon keeps its 30 pt in a full-width slot, so the labels below can fill the width and wrap at the tile's edge.
 UIView *iconSlot=[UIView new];icon.translatesAutoresizingMaskIntoConstraints=NO;[iconSlot addSubview:icon];
 [NSLayoutConstraint activateConstraints:@[[icon.widthAnchor constraintEqualToConstant:TIOIconTile],[icon.heightAnchor constraintEqualToConstant:TIOIconTile],
  [icon.topAnchor constraintEqualToAnchor:iconSlot.topAnchor],[icon.bottomAnchor constraintEqualToAnchor:iconSlot.bottomAnchor],[icon.leadingAnchor constraintEqualToAnchor:iconSlot.leadingAnchor]]];
 UILabel *title=KitLabel(TIODesignFont(TIODesignTextStyleHeadline),TIODesignColorLabel);title.text=tile.title;
 UILabel *state=KitLabel(TIODesignFont(TIODesignTextStyleFootnote),TIODesignColorLabelSecondary);_state=state;
 UIStackView *stack=KitStack(@[iconSlot,title,state],UILayoutConstraintAxisVertical,TIOSpace1,UIStackViewAlignmentFill);
 [stack setCustomSpacing:TIOSpace2 afterView:iconSlot];stack.userInteractionEnabled=NO;
 stack.translatesAutoresizingMaskIntoConstraints=NO;[self addSubview:stack];
 [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:self.topAnchor constant:TIOSpace3],
  [stack.bottomAnchor constraintLessThanOrEqualToAnchor:self.bottomAnchor constant:-TIOSpace3],
  [stack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:TIOSpace4],[stack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-TIOSpace4],
  [self.heightAnchor constraintGreaterThanOrEqualToConstant:TIOHitMin*2]]];
 __weak typeof(self) weak=self;
 [self addAction:[UIAction actionWithHandler:^(UIAction *a){void (^open)(void)=weak.tile.open;if(open)open();}] forControlEvents:UIControlEventTouchUpInside];
 self.isAccessibilityElement=YES;self.accessibilityTraits=UIAccessibilityTraitButton;self.accessibilityIdentifier=tile.identifier?:[NSString stringWithFormat:@"kit-tile-%lu",(unsigned long)index];
 self.tile=tile;return self;
}
/* The state line and the label change in place; the kind (symbol, section, title) was checked by the grid. */
- (void)setTile:(TIOKitTile *)tile{
 _tile=tile;NSString *stateText=TIOKitTileState(tile.state,tile.live);
 // A live tile's state is in accent and semibold; the word itself ("Running", "25 min left") carries the meaning.
 _state.font=tile.live?TIODesignFontWeight(TIODesignTextStyleFootnote,UIFontWeightSemibold):TIODesignFont(TIODesignTextStyleFootnote);
 _state.textColor=TIODesignColor(tile.live?TIODesignColorAccent:TIODesignColorLabelSecondary);
 _state.text=stateText;_state.hidden=!stateText.length;self.accessibilityLabel=TIOKitTileSpoken(tile.title,tile.state,tile.live);
}
- (void)setHighlighted:(BOOL)highlighted{[super setHighlighted:highlighted];self.backgroundColor=TIODesignColor(highlighted?TIODesignColorAccentSoft:TIODesignColorBgRaised);}
@end

@implementation TIOKitTileGrid{UIStackView *_stack;BOOL _ax;}
- (instancetype)initWithFrame:(CGRect)frame{
 if(!(self=[super initWithFrame:frame]))return nil;
 _stack=KitStack(@[],UILayoutConstraintAxisVertical,TIOSpace3,UIStackViewAlignmentFill);KitPin(_stack,self,0,0);
 _tiles=@[];return self;
}
- (void)setTiles:(NSArray<TIOKitTile *> *)tiles{
 NSArray<TIOKitTile *> *old=_tiles;_tiles=[tiles copy]?:@[];NSMutableArray<TIOKitTileView *> *views=[NSMutableArray new];
 for(UIStackView *line in _stack.arrangedSubviews)for(UIView *v in line.arrangedSubviews)if([v isKindOfClass:TIOKitTileView.class])[views addObject:(TIOKitTileView *)v];
 if(old.count==_tiles.count&&views.count==_tiles.count&&[[old valueForKey:@"kind"] isEqual:[_tiles valueForKey:@"kind"]]){
  [_tiles enumerateObjectsUsingBlock:^(TIOKitTile *tile,NSUInteger i,BOOL *stop){views[i].tile=tile;}];return;
 }
 [self rebuild];
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous{
 [super traitCollectionDidChange:previous];
 if(KitAX(self.traitCollection)!=_ax)[self rebuild];
}
- (void)rebuild{
 _ax=KitAX(self.traitCollection);NSUInteger columns=_ax?1:2;
 for(UIView *v in _stack.arrangedSubviews){[_stack removeArrangedSubview:v];[v removeFromSuperview];}
 for(NSUInteger i=0;i<_tiles.count;i+=columns){
  NSMutableArray<UIView *> *row=[NSMutableArray new];
  for(NSUInteger k=i;k<i+columns;k++)[row addObject:k<_tiles.count?[[TIOKitTileView alloc]initWithTile:_tiles[k] index:k]:[UIView new]];
  UIStackView *line=KitStack(row,UILayoutConstraintAxisHorizontal,TIOSpace3,UIStackViewAlignmentFill);line.distribution=UIStackViewDistributionFillEqually;
  // One height for every tile: a row whose tiles have no state line is as tall as one whose tiles have one.
  UIStackView *first=_stack.arrangedSubviews.firstObject;[_stack addArrangedSubview:line];
  if(first)[line.heightAnchor constraintEqualToAnchor:first.heightAnchor].active=YES;
 }
}
@end

#pragma mark Setting rows

/* The content of a setting row and its one VoiceOver element. The switch or stepper sits in the cell's accessory and is
 * hidden from VoiceOver; this element acts for it (activate toggles, swipe up and down steps). */
@interface TIOKitRowView:UIView
@property(nonatomic) TIOKitRowKind kind;
@property(nonatomic,copy) NSString *title;
@property(nonatomic,copy) NSString *detail;
@property(nonatomic,copy) NSString *value;
@property(nonatomic) BOOL disabled;
@property(nonatomic) TIOKitSaveState state;
@property(nonatomic,copy) void (^retry)(void);
@property(nonatomic,copy) NSArray<UIAccessibilityCustomAction *> *actions;
@property(nonatomic,strong) UISwitch *toggle;
@property(nonatomic,copy) void (^changed)(BOOL on);
@property(nonatomic,strong) UIStepper *stepper;
@property(nonatomic,copy) NSString *(^format)(double value);
@property(nonatomic,copy) void (^settled)(double value);
@property(nonatomic,strong) TIOKitSettle *settle;
@property(nonatomic,readonly) BOOL statusShown;
- (void)update;
- (void)scheduleSettle:(NSTimeInterval)delay;
- (void)settleAtOnce;
@end
@implementation TIOKitRowView{UILabel *_titleLabel,*_detailLabel,*_valueLabel,*_statusLabel;UIImageView *_statusIcon;UIActivityIndicatorView *_spinner;UIButton *_retryButton;UIStackView *_root,*_lead,*_statusLine,*_retryLine;NSTimer *_timer;}
- (instancetype)initWithFrame:(CGRect)frame{
 if(!(self=[super initWithFrame:frame]))return nil;
 _titleLabel=KitLabel(TIODesignFont(TIODesignTextStyleBody),TIODesignColorLabel);
 _detailLabel=KitLabel(TIODesignFont(TIODesignTextStyleSubheadline),TIODesignColorLabelSecondary);_detailLabel.hidden=YES;
 _valueLabel=KitLabel(TIODesignFont(TIODesignTextStyleBody),TIODesignColorLabelSecondary);
 [_valueLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultHigh+1 forAxis:UILayoutConstraintAxisHorizontal];
 [_valueLabel setContentHuggingPriority:UILayoutPriorityDefaultHigh+1 forAxis:UILayoutConstraintAxisHorizontal];
 [_titleLabel setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
 _statusIcon=KitSymbol(@"checkmark.circle.fill",UIFontTextStyleFootnote,UIImageSymbolWeightRegular,TIODesignColorStatusOk);
 _spinner=[[UIActivityIndicatorView alloc]initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
 _spinner.color=TIODesignColor(TIODesignColorLabelSecondary);_spinner.hidesWhenStopped=YES;_spinner.isAccessibilityElement=NO;
 _statusLabel=KitLabel(TIODesignFont(TIODesignTextStyleFootnote),TIODesignColorLabelSecondary);
 _retryButton=KitSmallButton(TIOText(@"kit.retry"),TIODesignFontWeight(TIODesignTextStyleFootnote,UIFontWeightSemibold),TIODesignColorAccent,TIODesignColorAccentSoft,
                             NSDirectionalEdgeInsetsMake(TIOSpace1,TIOSpace3,TIOSpace1,TIOSpace3));
 _retryButton.accessibilityIdentifier=@"kit-row-retry";
 __weak typeof(self) weak=self;
 [_retryButton addAction:[UIAction actionWithHandler:^(UIAction *a){TIOKitRowView *row=weak;if(row.retry)row.retry();}] forControlEvents:UIControlEventTouchUpInside];
 // The labels fill their column so they wrap at its edge; the spacer keeps Retry right after its words.
 UIView *spacer=[UIView new];
 [spacer setContentHuggingPriority:UILayoutPriorityDefaultLow-1 forAxis:UILayoutConstraintAxisHorizontal];
 [spacer setContentCompressionResistancePriority:UILayoutPriorityDefaultLow-1 forAxis:UILayoutConstraintAxisHorizontal];
 _statusLine=KitStack(@[_statusIcon,_spinner,_statusLabel,_retryButton,spacer],UILayoutConstraintAxisHorizontal,TIOSpace1,UIStackViewAlignmentCenter);
 [_statusLine setCustomSpacing:TIOSpace2 afterView:_statusLabel];
 UIView *rest=[UIView new];[rest setContentHuggingPriority:UILayoutPriorityDefaultLow-1 forAxis:UILayoutConstraintAxisHorizontal];
 _retryLine=KitStack(@[rest],UILayoutConstraintAxisHorizontal,0,UIStackViewAlignmentCenter);_retryLine.hidden=YES;
 _lead=KitStack(@[_titleLabel,_detailLabel,_statusLine,_retryLine],UILayoutConstraintAxisVertical,TIOSpace1/2,UIStackViewAlignmentFill);
 _root=KitStack(@[_lead,_valueLabel],UILayoutConstraintAxisHorizontal,TIOSpace3,UIStackViewAlignmentCenter);
 _root.translatesAutoresizingMaskIntoConstraints=NO;[self addSubview:_root];
 NSLayoutConstraint *bottom=[_root.bottomAnchor constraintEqualToAnchor:self.bottomAnchor];bottom.priority=UILayoutPriorityRequired-1;
 [NSLayoutConstraint activateConstraints:@[[_root.topAnchor constraintEqualToAnchor:self.topAnchor],bottom,
  [_root.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],[_root.trailingAnchor constraintEqualToAnchor:self.trailingAnchor]]];
 return self;
}
- (void)dealloc{[_timer invalidate];[self flushSettle];}
/* A tap that has not settled when the row becomes another row or goes away is sent now, to the block it was tapped under.
 * It goes a moment later on the main queue, so the page is not called back in the middle of configuring a cell. */
- (void)flushSettle{
 double value=0;void (^settled)(double)=_settled;
 if(settled&&[_settle flush:&value])dispatch_async(dispatch_get_main_queue(),^{settled(value);});
}
- (void)reset{
 [_timer invalidate];_timer=nil;[self flushSettle];
 [_toggle removeTarget:self action:NULL forControlEvents:UIControlEventAllEvents];[_stepper removeTarget:self action:NULL forControlEvents:UIControlEventAllEvents];
 _toggle=nil;_stepper=nil;_changed=nil;_format=nil;_settled=nil;_settle=nil;_retry=nil;_actions=nil;_value=nil;_detail=nil;_disabled=NO;_state=TIOKitSaveNone;
}
- (BOOL)statusShown{return _state!=TIOKitSaveNone&&_kind!=TIOKitRowUnavailable&&_kind!=TIOKitRowDestructive&&_kind!=TIOKitRowAction;}
- (void)update{
 BOOL ax=KitAX(self.traitCollection),destructive=_kind==TIOKitRowDestructive;
 _titleLabel.text=_title;
 BOOL grey=_kind==TIOKitRowUnavailable||_disabled;
 _titleLabel.textColor=TIODesignColor(destructive&&!_disabled?TIODesignColorStatusDanger:grey?TIODesignColorLabelTertiary:_kind==TIOKitRowAction?TIODesignColorAccent:TIODesignColorLabel);
 _detailLabel.text=_detail;_detailLabel.hidden=!_detail.length;
 _detailLabel.textColor=TIODesignColor(_disabled?TIODesignColorLabelTertiary:TIODesignColorLabelSecondary);
 _titleLabel.textAlignment=destructive?NSTextAlignmentCenter:NSTextAlignmentNatural;
 // The reason a row is unavailable is information the user needs, so it stays label-secondary; only the title greys.
 _valueLabel.text=_value;_valueLabel.hidden=destructive||!_value.length;
 _valueLabel.textAlignment=ax?NSTextAlignmentNatural:NSTextAlignmentRight;
 // Beside the title the value keeps to its text, so the title column takes the room; under it, it takes the full line.
 [_valueLabel setContentHuggingPriority:ax?UILayoutPriorityDefaultLow:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
 // At accessibility sizes the value moves under the title and its detail, above the status line (ListRow).
 if(ax&&_valueLabel.superview!=_lead)[_lead insertArrangedSubview:_valueLabel atIndex:[_lead.arrangedSubviews indexOfObject:_statusLine]];
 else if(!ax&&_valueLabel.superview!=_root)[_root addArrangedSubview:_valueLabel];
 _valueLabel.numberOfLines=[self valueFits:self.expectedWidth]?1:0;
 BOOL shown=self.statusShown;_statusLine.hidden=!shown;
 TIODesignColorToken tone=_state==TIOKitSaveSaved?TIODesignColorStatusOk:_state==TIOKitSaveFailed?TIODesignColorStatusDanger:TIODesignColorLabelSecondary;
 _statusLabel.text=TIOKitSaveStateText(_state);_statusLabel.textColor=TIODesignColor(tone);
 // Every state pairs a word with a symbol: a spinner while sending, a check when saved, a stop sign when not.
 _statusIcon.hidden=_state==TIOKitSaveSending;
 _statusIcon.image=[UIImage systemImageNamed:_state==TIOKitSaveFailed?@"xmark.octagon.fill":@"checkmark.circle.fill" withConfiguration:_statusIcon.image.symbolConfiguration];
 _statusIcon.tintColor=TIODesignColor(tone);
 if(shown&&_state==TIOKitSaveSending)[_spinner startAnimating];else [_spinner stopAnimating];
 _retryButton.hidden=!(shown&&_state==TIOKitSaveFailed&&_retry);
 // At accessibility sizes Retry goes under its words, which beside it lost their last letter.
 if(ax&&_retryButton.superview!=_retryLine)[_retryLine insertArrangedSubview:_retryButton atIndex:0];
 else if(!ax&&_retryButton.superview!=_statusLine){
  [_statusLine insertArrangedSubview:_retryButton atIndex:[_statusLine.arrangedSubviews indexOfObject:_statusLabel]+1];[_statusLine setCustomSpacing:TIOSpace2 afterView:_statusLabel];
 }
 _retryLine.hidden=!ax||_retryButton.hidden;
}
/* A stack measures a value that may wrap at half the row, so "Hermes · Not connected" broke beside a one-word title. A value
 * that fits on one line with its title does not wrap. This is settled before the first layout, from the screen's width less
 * the table's insets, the cell's margins and what stands at the row's end: changed to one line later, the value is cut. */
- (BOOL)valueFits:(CGFloat)width{
 CGSize any=CGSizeMake(CGFLOAT_MAX,CGFLOAT_MAX);
 return _valueLabel.superview==_root&&ceil([_titleLabel sizeThatFits:any].width)+TIOSpace3+ceil([_valueLabel sizeThatFits:any].width)<=width;
}
- (CGFloat)expectedWidth{
 CGFloat end=MAX(_stepper.bounds.size.width,_toggle.bounds.size.width)+TIOSpace4;
 return UIScreen.mainScreen.bounds.size.width-2*(TIOSpace5+TIOSpace4)-MAX(end,TIOSpace8);
}
- (void)layoutSubviews{
 if(_valueLabel.numberOfLines==1&&self.bounds.size.width>0&&![self valueFits:self.bounds.size.width])_valueLabel.numberOfLines=0;
 [super layoutSubviews];
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous{[super traitCollectionDidChange:previous];[self update];}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event{return KitHit(self,_retryButton,point)?:[super hitTest:point withEvent:event];}
- (void)toggled:(UISwitch *)sender{if(_changed)_changed(sender.on);}
- (void)stepped:(UIStepper *)sender{
 [_settle tap:sender.value];self.value=_format?_format(sender.value):[NSString stringWithFormat:@"%g",sender.value];[self update];
 [self scheduleSettle:TIOKitSettleDelay];
}
- (void)scheduleSettle:(NSTimeInterval)delay{
 [_timer invalidate];__weak typeof(self) weak=self;
 _timer=[NSTimer scheduledTimerWithTimeInterval:delay repeats:NO block:^(NSTimer *timer){[weak settleNow];}];
}
- (void)settleNow{
 _timer=nil;double value=0;
 if([_settle settle:&value]){if(_settled)_settled(value);return;}
 if(_settle.pending)[self scheduleSettle:MAX(0.05,_settle.due-NSProcessInfo.processInfo.systemUptime)];
}
/* As flushSettle, but within the call: the page that asks is still there to act on the value. */
- (void)settleAtOnce{
 [_timer invalidate];_timer=nil;double value=0;
 if(_settled&&[_settle flush:&value])_settled(value);
}
#pragma mark VoiceOver
- (BOOL)isAccessibilityElement{return YES;}
- (NSString *)accessibilityLabel{return TIOKitRowSpokenLabel(_kind,_title,_detail,_state);}
- (NSString *)accessibilityValue{
 if(_kind!=TIOKitRowSwitch)return TIOKitRowSpokenValue(_kind,_value,_state);
 // The switch's own value and traits read as "switch button, on"; UIKit fills them in only while an assistive technology runs.
 NSString *own=_toggle.accessibilityValue;return own.length?own:TIOKitSwitchWord(_toggle.on);
}
- (UIAccessibilityTraits)accessibilityTraits{
 // A page may turn the stepper off for a while (a value being sent); VoiceOver then hears it dimmed and cannot adjust it.
 return [self kindTraits]|(_disabled||(_stepper&&!_stepper.enabled)?UIAccessibilityTraitNotEnabled:0);
}
- (UIAccessibilityTraits)kindTraits{
 switch(_kind){
  case TIOKitRowSwitch:return _toggle.accessibilityTraits?:UIAccessibilityTraitButton;
  case TIOKitRowStepper:return UIAccessibilityTraitAdjustable;
  case TIOKitRowUnavailable:return UIAccessibilityTraitStaticText|UIAccessibilityTraitNotEnabled;
  default:return UIAccessibilityTraitButton;
 }
}
- (BOOL)accessibilityActivate{
 if(_kind!=TIOKitRowSwitch||!_toggle||!_toggle.enabled)return NO;   // other rows: the tap selects the cell
 [_toggle setOn:!_toggle.on animated:YES];[_toggle sendActionsForControlEvents:UIControlEventValueChanged];return YES;
}
- (void)step:(double)direction{
 if(!_stepper||!_stepper.enabled)return;
 double v=MAX(_stepper.minimumValue,MIN(_stepper.maximumValue,_stepper.value+direction*_stepper.stepValue));
 if(v==_stepper.value)return;
 _stepper.value=v;[_stepper sendActionsForControlEvents:UIControlEventValueChanged];
}
- (void)accessibilityIncrement{[self step:1];}
- (void)accessibilityDecrement{[self step:-1];}
- (NSArray<UIAccessibilityCustomAction *> *)accessibilityCustomActions{
 NSArray<UIAccessibilityCustomAction *> *own=_actions?:@[];
 if(_retryButton.hidden)return own;
 __weak typeof(self) weak=self;
 return [@[[[UIAccessibilityCustomAction alloc]initWithName:TIOText(@"kit.retry") actionHandler:^BOOL(UIAccessibilityCustomAction *a){TIOKitRowView *row=weak;if(row.retry)row.retry();return YES;}]] arrayByAddingObjectsFromArray:own];
}
@end

static TIOKitRowView *KitFindRow(UITableViewCell *cell){
 for(UIView *v in cell.contentView.subviews)if([v isKindOfClass:TIOKitRowView.class])return (TIOKitRowView *)v;
 return nil;
}
/* Finds or adds the row content, clears what an earlier configuration left, and makes the content the cell's one element. */
static TIOKitRowView *KitRow(UITableViewCell *cell,TIOKitRowKind kind,NSString *title){
 TIOKitRowView *row=KitFindRow(cell);
 if(!row){
  row=[TIOKitRowView new];row.translatesAutoresizingMaskIntoConstraints=NO;[cell.contentView addSubview:row];
  UILayoutGuide *g=cell.contentView.layoutMarginsGuide;
  [NSLayoutConstraint activateConstraints:@[[row.topAnchor constraintEqualToAnchor:g.topAnchor],[row.bottomAnchor constraintEqualToAnchor:g.bottomAnchor],
   [row.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],[row.trailingAnchor constraintEqualToAnchor:g.trailingAnchor]]];
 }
 [row reset];
 cell.accessoryView=nil;cell.accessoryType=UITableViewCellAccessoryNone;cell.selectionStyle=UITableViewCellSelectionStyleDefault;cell.userInteractionEnabled=YES;
 cell.textLabel.text=nil;cell.detailTextLabel.text=nil;cell.imageView.image=nil;
 cell.isAccessibilityElement=NO;cell.accessibilityElements=@[row];
 row.kind=kind;row.title=title?:@"";
 return row;
}
static void KitFinish(UITableViewCell *cell,TIOKitRowView *row){[row update];TIODesignStyleRow(cell);}

void TIOKitValueRow(UITableViewCell *cell, NSString *title, NSString *value){
 TIOKitRowView *row=KitRow(cell,TIOKitRowValue,title);row.value=value;
 cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;KitFinish(cell,row);
}
UISwitch *TIOKitSwitchRow(UITableViewCell *cell, NSString *title, BOOL on, void (^changed)(BOOL on)){
 TIOKitRowView *row=KitRow(cell,TIOKitRowSwitch,title);
 UISwitch *toggle=[UISwitch new];toggle.on=on;toggle.onTintColor=TIODesignColor(TIODesignColorAccent);toggle.accessibilityElementsHidden=YES;
 [toggle addTarget:row action:@selector(toggled:) forControlEvents:UIControlEventValueChanged];
 row.toggle=toggle;row.changed=changed;cell.accessoryView=toggle;cell.selectionStyle=UITableViewCellSelectionStyleNone;
 KitFinish(cell,row);return toggle;
}
/* The system stepper looks the same when it is off, so a row whose change is being sent looked ready for another tap. */
@interface TIOKitStepper:UIStepper
@end
@implementation TIOKitStepper
- (void)setEnabled:(BOOL)enabled{[super setEnabled:enabled];self.alpha=1;}
// A cell sets its accessory's alpha back to 1 when it lays out.
- (void)setAlpha:(CGFloat)alpha{[super setAlpha:self.enabled?alpha:MIN(alpha,.4)];}
@end
UIStepper *TIOKitStepperRow(UITableViewCell *cell, NSString *title, double value, double minimum, double maximum, double step,
                            NSString *(^format)(double value), void (^settled)(double value)){
 // A page reloads its table often (a status timer, a reply from the glasses). The same row configured again while a tap
 // waits keeps that tap, so the stepper does not jump back and the change still settles; KitRow's reset would send it early.
 TIOKitRowView *old=KitFindRow(cell);TIOKitSettle *carry=nil;
 if(old.kind==TIOKitRowStepper&&old.stepper&&old.settle.pending&&[old.title isEqual:title?:@""]&&old.stepper.minimumValue==minimum
    &&old.stepper.maximumValue==maximum&&old.stepper.stepValue==step){carry=old.settle;old.settle=nil;}
 TIOKitRowView *row=KitRow(cell,TIOKitRowStepper,title);
 UIStepper *stepper=[TIOKitStepper new];stepper.minimumValue=minimum;stepper.maximumValue=maximum;stepper.stepValue=step;stepper.value=value;
 stepper.accessibilityElementsHidden=YES;[stepper addTarget:row action:@selector(stepped:) forControlEvents:UIControlEventValueChanged];
 row.stepper=stepper;row.format=format;row.settled=settled;
 if(carry){
  carry.reported=value;stepper.value=carry.value;row.settle=carry;
  [row scheduleSettle:MAX(0.05,carry.due-NSProcessInfo.processInfo.systemUptime)];
 }else row.settle=[[TIOKitSettle alloc]initWithValue:stepper.value clock:nil];
 row.value=format?format(stepper.value):[NSString stringWithFormat:@"%g",stepper.value];
 cell.accessoryView=stepper;cell.selectionStyle=UITableViewCellSelectionStyleNone;
 KitFinish(cell,row);return stepper;
}
void TIOKitUnavailableRow(UITableViewCell *cell, NSString *title, NSString *reason){
 TIOKitRowView *row=KitRow(cell,TIOKitRowUnavailable,title);row.value=reason;
 cell.selectionStyle=UITableViewCellSelectionStyleNone;cell.userInteractionEnabled=NO;KitFinish(cell,row);
}
void TIOKitDestructiveRow(UITableViewCell *cell, NSString *title){KitFinish(cell,KitRow(cell,TIOKitRowDestructive,title));}
void TIOKitActionRow(UITableViewCell *cell, NSString *title){KitFinish(cell,KitRow(cell,TIOKitRowAction,title));}

static UITableView *KitTable(UIView *view){
 for(UIView *v=view.superview;v;v=v.superview)if([v isKindOfClass:UITableView.class])return (UITableView *)v;
 return nil;
}
/* A line that appears or goes changes a row's height: the table measures again without reloading the cell. */
void TIOKitReadRows(UITableView *table){NSInteger n=table.numberOfSections;if(n>0)(void)[table rectForSection:n-1];}
static void KitRemeasureTable(UITableView *table){
 if(!table.window)return;
 [UIView performWithoutAnimation:^{[table performBatchUpdates:nil completion:nil];}];
}
/* Not at once: the table may be filling this row (its data source, reconfigureRowsAtIndexPaths:), and UIKit can end the app when it is asked to
 * measure then. A moment later, and once for all the rows that asked. */
static void KitRemeasure(UIView *inside){
 static NSHashTable<UITableView *> *waiting;UITableView *table=KitTable(inside);if(!table.window||[waiting containsObject:table])return;
 if(!waiting)waiting=[NSHashTable weakObjectsHashTable];[waiting addObject:table];
 dispatch_async(dispatch_get_main_queue(),^{[waiting removeObject:table];KitRemeasureTable(table);});
}
void TIOKitRowSetSaveState(UITableViewCell *cell, TIOKitSaveState state, void (^retry)(void)){
 TIOKitRowView *row=KitFindRow(cell);if(!row)return;
 BOOL shown=row.statusShown,failed=row.state==TIOKitSaveFailed;
 row.state=state;row.retry=retry;[row update];
 if(shown!=row.statusShown)KitRemeasure(cell);
 if(state==TIOKitSaveFailed&&!failed&&cell.window)KitAnnounce(TIOKitSpoken(@[row.title?:@"",TIOKitSaveStateText(state)?:@""]));
}

void TIOKitRowSettleNow(UITableViewCell *cell){[KitFindRow(cell) settleAtOnce];}

void TIOKitRowSetDetail(UITableViewCell *cell, NSString *detail){
 TIOKitRowView *row=KitFindRow(cell);if(!row)return;
 BOOL had=row.detail.length>0;row.detail=detail;[row update];
 if(had!=(detail.length>0))KitRemeasure(cell);
}
void TIOKitRowSetActions(UITableViewCell *cell, NSArray<UIAccessibilityCustomAction *> *actions){KitFindRow(cell).actions=actions;}
/* A form's switch or destructive item that cannot be used now: greyed in words and look, and its switch is off limits. */
static void KitRowSetEnabled(UITableViewCell *cell, BOOL enabled){
 TIOKitRowView *row=KitFindRow(cell);if(!row||row.disabled==!enabled)return;
 row.disabled=!enabled;row.toggle.enabled=enabled;row.stepper.enabled=enabled;[row update];
 if(row.kind==TIOKitRowDestructive)cell.selectionStyle=enabled?UITableViewCellSelectionStyleDefault:UITableViewCellSelectionStyleNone;
}

#pragma mark Unavailable page

UIView *TIOKitUnavailableView(TIOKitUnavailable cause, void (^action)(void)){
 BOOL firmware=cause==TIOKitUnavailableNeedsFirmware;
 /* The firmware cause has the Glasses firmware row's symbol, so the two causes differ at a glance too. */
 UIView *state=TIODesignEmptyState(firmware?@"arrow.down.circle":@"eyeglasses",TIOKitUnavailableTitle(cause),TIOKitUnavailableDetail(cause),action?TIOKitUnavailableAction(cause):nil,action);
 /* VoiceOver reads the title (a heading), the sentence, then the button; said here, not left to UIKit, so the preview's
    checks see the same. */
 NSArray<NSString *> *names=@[@"kit-unavailable-title",@"kit-unavailable-detail"];NSUInteger label=0;
 for(UIView *v in [state isKindOfClass:UIStackView.class]?((UIStackView *)state).arrangedSubviews:@[]){
  if([v isKindOfClass:UILabel.class]&&label<names.count){v.accessibilityIdentifier=names[label++];v.isAccessibilityElement=YES;}
  else if([v isKindOfClass:UIButton.class]){v.accessibilityIdentifier=@"kit-unavailable-action";v.isAccessibilityElement=YES;v.accessibilityTraits=UIAccessibilityTraitButton;}
 }
 UIView *box=[UIView new];box.accessibilityIdentifier=@"kit-unavailable";state.translatesAutoresizingMaskIntoConstraints=NO;[box addSubview:state];
 [NSLayoutConstraint activateConstraints:@[[state.topAnchor constraintEqualToAnchor:box.topAnchor constant:TIOSpace8],[state.bottomAnchor constraintEqualToAnchor:box.bottomAnchor],
  [state.leadingAnchor constraintEqualToAnchor:box.leadingAnchor],[state.trailingAnchor constraintEqualToAnchor:box.trailingAnchor]]];
 return box;
}

#pragma mark Choice list page

@implementation TIOKitChoiceController{NSString *_footer,*_actionTitle;void (^_chose)(NSInteger);void (^_action)(NSInteger);}
- (instancetype)initWithTitle:(NSString *)title model:(TIOKitChoiceModel *)model footer:(NSString *)footer chose:(void (^)(NSInteger))chose{
 if(!(self=[super initWithStyle:UITableViewStyleInsetGrouped]))return nil;
 self.title=title;_model=model;_footer=[footer copy];_chose=[chose copy];return self;
}
- (void)setActionTitle:(NSString *)title run:(void (^)(NSInteger))run{_actionTitle=[title copy];_action=[run copy];if(self.isViewLoaded)[self.tableView reloadData];}
- (void)viewDidLoad{[super viewDidLoad];TIODesignStyleTable(self);}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView{return _action?2:1;}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section{return section?1:_model.choices.count;}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section{return section?nil:_footer;}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path{
 if(path.section){
  UITableViewCell *a=[tableView dequeueReusableCellWithIdentifier:@"kit-choice-action"]?:[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"kit-choice-action"];
  TIOKitActionRow(a,_actionTitle?:@"");a.accessibilityIdentifier=@"kit-choice-action";return a;
 }
 UITableViewCell *c=[tableView dequeueReusableCellWithIdentifier:@"kit-choice"]?:[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"kit-choice"];
 NSInteger i=path.row;TIOKitChoice *option=_model.choices[i];BOOL current=i==_model.current;
 c.textLabel.text=option.title;c.detailTextLabel.text=option.detail;
 c.accessoryType=current?UITableViewCellAccessoryCheckmark:UITableViewCellAccessoryNone;
 c.userInteractionEnabled=option.available;c.selectionStyle=option.available?UITableViewCellSelectionStyleDefault:UITableViewCellSelectionStyleNone;
 // The checkmark is also the Selected trait, and an unavailable option is dimmed in words, not only in grey.
 c.accessibilityLabel=[_model spokenLabelAt:i];c.accessibilityValue=[_model spokenValueAt:i];
 c.accessibilityTraits=UIAccessibilityTraitButton|(current?UIAccessibilityTraitSelected:0)|(option.available?0:UIAccessibilityTraitNotEnabled);
 c.accessibilityIdentifier=[NSString stringWithFormat:@"kit-choice-%ld",(long)i];
 TIODesignStyleRow(c);return c;
}
- (BOOL)tableView:(UITableView *)tableView shouldHighlightRowAtIndexPath:(NSIndexPath *)path{return path.section||[_model canChoose:path.row];}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path{
 [tableView deselectRowAtIndexPath:path animated:YES];
 if(path.section){if(_action)_action(_model.current);return;}
 if(![_model canChoose:path.row])return;
 BOOL changed=[_model choose:path.row];[tableView reloadData];
 if(changed&&_chose)_chose(path.row);
 if(_action)return;
 UINavigationController *nav=self.navigationController;
 if(nav.viewControllers.count>1&&nav.topViewController==self)[nav popViewControllerAnimated:YES];
 else if(nav.viewControllers.firstObject==self&&nav.presentingViewController&&(nav.modalPresentationStyle==UIModalPresentationPageSheet||nav.modalPresentationStyle==UIModalPresentationFormSheet))
  [nav dismissViewControllerAnimated:YES completion:nil];
}
@end

#pragma mark Form page

typedef NS_ENUM(NSInteger, TIOKitFormItemKind){KitItemField,KitItemSwitch,KitItemAction,KitItemDestructive};
@interface TIOKitFormItem()
@property(nonatomic) TIOKitFormItemKind kind;
@property(nonatomic,strong) TIOKitFormField *field;
@property(nonatomic,copy) NSString *title;
@property(nonatomic) BOOL busy;
@property(nonatomic,copy) void (^changed)(BOOL on);
@property(nonatomic,copy) void (^run)(NSDictionary<NSString *,NSString *> *values, void (^done)(NSString *result, BOOL ok));
@property(nonatomic,copy) void (^runDestructive)(void);
@end
@implementation TIOKitFormItem
- (instancetype)init{if((self=[super init]))_enabled=YES;return self;}
+ (instancetype)itemWithField:(TIOKitFormField *)field{TIOKitFormItem *i=[self new];i.kind=KitItemField;i.field=field;i.title=field.label;return i;}
+ (instancetype)switchItemWithTitle:(NSString *)title on:(BOOL)on changed:(void (^)(BOOL))changed{TIOKitFormItem *i=[self new];i.kind=KitItemSwitch;i.title=title;i.on=on;i.changed=changed;return i;}
+ (instancetype)actionItemWithTitle:(NSString *)title run:(void (^)(NSDictionary<NSString *,NSString *> *, void (^)(NSString *, BOOL)))run{TIOKitFormItem *i=[self new];i.kind=KitItemAction;i.title=title;i.run=run;return i;}
+ (instancetype)destructiveItemWithTitle:(NSString *)title run:(void (^)(void))run{TIOKitFormItem *i=[self new];i.kind=KitItemDestructive;i.title=title;i.runDestructive=run;return i;}
@end

@interface TIOKitFormSection()
@property(nonatomic,copy) NSString *header,*footer;
@property(nonatomic,copy) NSArray<TIOKitFormItem *> *rows;   /* the items shown as rows */
@property(nonatomic,strong) TIOKitFormItem *action;          /* shown under the group, after the footer */
@end
@implementation TIOKitFormSection
+ (instancetype)sectionWithHeader:(NSString *)header footer:(NSString *)footer items:(NSArray<TIOKitFormItem *> *)items{
 TIOKitFormSection *s=[self new];s.header=header;s.footer=footer;NSMutableArray *rows=[NSMutableArray new];
 for(TIOKitFormItem *item in items){if(item.kind==KitItemAction&&!s.action)s.action=item;else if(item.kind!=KitItemAction)[rows addObject:item];}
 s.rows=rows;return s;
}
@end

/* A labelled field: the label stays above the field, the error line sits under it. A plain field wraps its text onto as
 * many lines as it needs, so a long address stays readable at every text size; a secret is a secure one-line field. */
@interface TIOKitFieldView:UIView<UITextFieldDelegate,UITextViewDelegate>
- (instancetype)initWithField:(TIOKitFormField *)field;
@property(nonatomic,copy) NSString *text;
@property(nonatomic,readonly) BOOL editing;
@property(nonatomic,copy) void (^began)(void);
@property(nonatomic,copy) void (^changed)(NSString *text);
@property(nonatomic,copy) void (^ended)(void);
@property(nonatomic,copy) void (^returned)(void);
- (void)focus;
- (void)setPlaceholder:(NSString *)placeholder;
- (BOOL)showError:(NSString *)error;   /* YES when the line appeared or went */
- (BOOL)takeHeightChange;              /* YES once after the wrapped text gained or lost a line */
@end
@implementation TIOKitFieldView{UILabel *_label,*_errorLabel,*_placeholder;UIStackView *_errorLine;NSString *_name;UITextField *_secure;UITextView *_plain;CGFloat _height;NSLayoutConstraint *_placeholderFloor;}
- (instancetype)initWithField:(TIOKitFormField *)field{
 if(!(self=[super initWithFrame:CGRectZero]))return nil;
 _name=field.label;
 _label=KitLabel(TIODesignFont(TIODesignTextStyleFootnote),TIODesignColorLabelSecondary);_label.text=field.label;_label.accessibilityElementsHidden=YES;
 UIView<UITextInputTraits> *input;
 if(field.secret){
  _secure=[UITextField new];_secure.font=TIODesignFont(TIODesignTextStyleBody);_secure.adjustsFontForContentSizeCategory=YES;
  _secure.textColor=TIODesignColor(TIODesignColorLabel);_secure.tintColor=TIODesignColor(TIODesignColorAccent);
  _secure.borderStyle=UITextBorderStyleNone;_secure.clearButtonMode=UITextFieldViewModeWhileEditing;_secure.secureTextEntry=YES;_secure.delegate=self;
  [_secure addTarget:self action:@selector(secureChanged) forControlEvents:UIControlEventEditingChanged];
  input=_secure;
 }else{
  _plain=[UITextView new];_plain.font=TIODesignFont(TIODesignTextStyleBody);_plain.adjustsFontForContentSizeCategory=YES;
  _plain.textColor=TIODesignColor(TIODesignColorLabel);_plain.tintColor=TIODesignColor(TIODesignColorAccent);_plain.backgroundColor=UIColor.clearColor;
  _plain.scrollEnabled=NO;_plain.textContainerInset=UIEdgeInsetsZero;_plain.textContainer.lineFragmentPadding=0;_plain.delegate=self;
  _placeholder=KitLabel(TIODesignFont(TIODesignTextStyleBody),TIODesignColorLabelTertiary);_placeholder.accessibilityElementsHidden=YES;
  _placeholder.translatesAutoresizingMaskIntoConstraints=NO;[_plain addSubview:_placeholder];
  [NSLayoutConstraint activateConstraints:@[[_placeholder.topAnchor constraintEqualToAnchor:_plain.topAnchor],[_placeholder.leadingAnchor constraintEqualToAnchor:_plain.leadingAnchor],
   [_placeholder.widthAnchor constraintEqualToAnchor:_plain.widthAnchor]]];
  // A placeholder that wraps keeps the empty field as tall as its lines, so it never runs into the row below.
  _placeholderFloor=[_plain.heightAnchor constraintGreaterThanOrEqualToAnchor:_placeholder.heightAnchor];
  input=_plain;
 }
 input.keyboardType=(UIKeyboardType)field.keyboardType;input.returnKeyType=UIReturnKeyNext;
 if(field.literal){input.autocorrectionType=UITextAutocorrectionTypeNo;input.autocapitalizationType=UITextAutocapitalizationTypeNone;input.spellCheckingType=UITextSpellCheckingTypeNo;}
 input.accessibilityIdentifier=[@"kit-field-" stringByAppendingString:field.key];
 _errorLabel=KitLabel(TIODesignFont(TIODesignTextStyleFootnote),TIODesignColorStatusDanger);
 _errorLine=KitStack(@[KitSymbol(@"exclamationmark.circle.fill",UIFontTextStyleFootnote,UIImageSymbolWeightRegular,TIODesignColorStatusDanger),_errorLabel],
                     UILayoutConstraintAxisHorizontal,TIOSpace1,UIStackViewAlignmentFirstBaseline);
 _errorLine.hidden=YES;_errorLine.accessibilityElementsHidden=YES;
 UIStackView *stack=KitStack(@[_label,input,_errorLine],UILayoutConstraintAxisVertical,TIOSpace1/2,UIStackViewAlignmentFill);
 stack.translatesAutoresizingMaskIntoConstraints=NO;[self addSubview:stack];
 NSLayoutConstraint *bottom=[stack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor];bottom.priority=UILayoutPriorityRequired-1;
 [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:self.topAnchor],bottom,
  [stack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],[stack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor]]];
 [self showError:nil];return self;
}
- (UIView *)input{return _secure?(UIView *)_secure:(UIView *)_plain;}
- (NSString *)text{return (_secure?_secure.text:_plain.text)?:@"";}
- (void)setText:(NSString *)text{if(_secure)_secure.text=text;else{_plain.text=text;[self updatePlaceholder];}}
- (BOOL)editing{return _secure?_secure.isEditing:_plain.isFirstResponder;}
- (void)focus{[self.input becomeFirstResponder];}
- (void)setPlaceholder:(NSString *)placeholder{
 if(_secure)_secure.attributedPlaceholder=placeholder.length?[[NSAttributedString alloc]initWithString:placeholder attributes:@{NSForegroundColorAttributeName:TIODesignColor(TIODesignColorLabelTertiary)}]:nil;
 else{_placeholder.text=placeholder;[self updatePlaceholder];}
}
- (void)updatePlaceholder{_placeholder.hidden=_plain.text.length>0||!_placeholder.text.length;_placeholderFloor.active=!_placeholder.hidden;}
- (BOOL)showError:(NSString *)error{
 BOOL was=!_errorLine.hidden;_errorLabel.text=error;_errorLine.hidden=!error.length;
 // VoiceOver hears the error with the field's name; the visible line is hidden from it so it is not read twice.
 self.input.accessibilityLabel=TIOKitFieldSpoken(_name,error);
 return was!=!_errorLine.hidden;
}
- (BOOL)takeHeightChange{
 if(!_plain||_plain.bounds.size.width<=0)return NO;
 CGFloat w=_plain.bounds.size.width,h=ceil([_plain sizeThatFits:CGSizeMake(w,CGFLOAT_MAX)].height);
 if(!_placeholder.hidden)h=MAX(h,ceil([_placeholder sizeThatFits:CGSizeMake(w,CGFLOAT_MAX)].height));
 if(fabs(h-_height)<.5)return NO;
 _height=h;return YES;
}
- (void)secureChanged{if(_changed)_changed(self.text);}
- (void)textFieldDidBeginEditing:(UITextField *)textField{if(_began)_began();}
- (void)textFieldDidEndEditing:(UITextField *)textField{if(_ended)_ended();}
- (BOOL)textFieldShouldReturn:(UITextField *)textField{if(_returned)_returned();return NO;}
- (void)textViewDidBeginEditing:(UITextView *)textView{if(_began)_began();}
- (void)textViewDidEndEditing:(UITextView *)textView{if(_ended)_ended();}
// Return moves on, as in a one-line field; a pasted line break is dropped, since every field holds one line of text.
- (BOOL)textView:(UITextView *)textView shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text{
 if(![text isEqual:@"\n"])return YES;
 if(_returned)_returned();
 return NO;
}
- (void)textViewDidChange:(UITextView *)textView{
 if([textView.text rangeOfCharacterFromSet:NSCharacterSet.newlineCharacterSet].location!=NSNotFound)
  textView.text=[[textView.text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet] componentsJoinedByString:@""];
 [self updatePlaceholder];if(_changed)_changed(self.text);
}
@end

/* The footer of a section with an action: the footer sentence, the button and its result line. */
@interface TIOKitActionFooter:UITableViewHeaderFooterView
@property(nonatomic,strong,readonly) UIButton *button;
@property(nonatomic) BOOL outdated;   /* the result was for other text than the form has now, and that text has an error */
- (instancetype)initWithFooter:(NSString *)footer item:(TIOKitFormItem *)item index:(NSInteger)index;
- (void)update;
@end
@implementation TIOKitActionFooter{TIOKitFormItem *_item;UILabel *_resultLabel;UIImageView *_resultIcon;UIStackView *_result;}
- (instancetype)initWithFooter:(NSString *)footer item:(TIOKitFormItem *)item index:(NSInteger)index{
 if(!(self=[super initWithReuseIdentifier:nil]))return nil;
 _item=item;
 UILabel *text=KitLabel(TIODesignFont(TIODesignTextStyleFootnote),TIODesignColorLabelSecondary);text.text=footer;text.hidden=!footer.length;
 text.accessibilityIdentifier=[NSString stringWithFormat:@"kit-form-footer-%ld",(long)index];   /* the preview report reads the group's footer here */
 _button=[UIButton buttonWithType:UIButtonTypeSystem];[_button setTitle:item.title forState:UIControlStateNormal];
 _button.translatesAutoresizingMaskIntoConstraints=NO;TIODesignStyleButton(_button,TIODesignButtonSecondary);
 _button.accessibilityIdentifier=[NSString stringWithFormat:@"kit-form-action-%ld",(long)index];_button.accessibilityLabel=item.title;
 _resultLabel=KitLabel(TIODesignFont(TIODesignTextStyleFootnote),TIODesignColorStatusOk);
 _resultIcon=KitSymbol(@"checkmark.circle.fill",UIFontTextStyleFootnote,UIImageSymbolWeightRegular,TIODesignColorStatusOk);
 _result=KitStack(@[_resultIcon,_resultLabel],UILayoutConstraintAxisHorizontal,TIOSpace1,UIStackViewAlignmentFirstBaseline);
 _result.isAccessibilityElement=YES;_result.accessibilityTraits=UIAccessibilityTraitStaticText;
 _result.accessibilityIdentifier=[NSString stringWithFormat:@"kit-form-result-%ld",(long)index];
 UIStackView *stack=KitStack(@[text,_button,_result],UILayoutConstraintAxisVertical,TIOSpace2,UIStackViewAlignmentFill);
 [stack setCustomSpacing:TIOSpace3 afterView:text];
 stack.translatesAutoresizingMaskIntoConstraints=NO;[self.contentView addSubview:stack];
 UILayoutGuide *g=self.contentView.layoutMarginsGuide;
 NSLayoutConstraint *bottom=[stack.bottomAnchor constraintEqualToAnchor:g.bottomAnchor];bottom.priority=UILayoutPriorityRequired-1;
 [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:g.topAnchor],bottom,
  [stack.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],[stack.trailingAnchor constraintEqualToAnchor:g.trailingAnchor]]];
 [self update];return self;
}
- (void)update{
 UIButtonConfiguration *c=_button.configuration;c.showsActivityIndicator=_item.busy;_button.configuration=c;_button.enabled=!_item.busy&&_item.enabled;
 TIODesignColorToken tone=_item.resultOK?TIODesignColorStatusOk:TIODesignColorStatusDanger;
 _resultLabel.text=_item.result;_resultLabel.textColor=TIODesignColor(tone);_resultIcon.tintColor=TIODesignColor(tone);
 _resultIcon.image=[UIImage systemImageNamed:_item.resultOK?@"checkmark.circle.fill":@"xmark.octagon.fill" withConfiguration:_resultIcon.image.symbolConfiguration];
 _result.hidden=!_item.result.length||_outdated;_result.accessibilityLabel=_item.result;
}
@end

/* "Not saved" over the form after a failed save, with the caller's message under it: a failure without a field error is
 * seen, not only announced to VoiceOver. */
@interface TIOKitFailureLine:UIView
- (void)showMessage:(NSString *)message spoken:(NSString *)spoken;
@end
@implementation TIOKitFailureLine{UILabel *_message;}
- (instancetype)initWithFrame:(CGRect)frame{
 if(!(self=[super initWithFrame:frame]))return nil;
 UILabel *title=KitLabel(TIODesignFontWeight(TIODesignTextStyleSubheadline,UIFontWeightSemibold),TIODesignColorStatusDanger);title.text=TIOText(@"kit.notSaved");
 _message=KitLabel(TIODesignFont(TIODesignTextStyleFootnote),TIODesignColorLabelSecondary);
 UIStackView *words=KitStack(@[title,_message],UILayoutConstraintAxisVertical,TIOSpace1/2,UIStackViewAlignmentFill);
 UIStackView *line=KitStack(@[KitSymbol(@"xmark.octagon.fill",UIFontTextStyleSubheadline,UIImageSymbolWeightRegular,TIODesignColorStatusDanger),words],
                            UILayoutConstraintAxisHorizontal,TIOSpace2,UIStackViewAlignmentFirstBaseline);
 // In line with the section headers and footers: the group's 16 pt inset plus the row's 20 pt.
 line.translatesAutoresizingMaskIntoConstraints=NO;[self addSubview:line];
 NSLayoutConstraint *bottom=[line.bottomAnchor constraintEqualToAnchor:self.bottomAnchor];bottom.priority=UILayoutPriorityRequired-1;
 [NSLayoutConstraint activateConstraints:@[[line.topAnchor constraintEqualToAnchor:self.topAnchor constant:TIOSpace4],bottom,
  [line.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:TIOSpace4+TIOSpace5],[line.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-(TIOSpace4+TIOSpace5)]]];
 self.isAccessibilityElement=YES;self.accessibilityTraits=UIAccessibilityTraitStaticText;self.accessibilityIdentifier=@"kit-form-failure";
 return self;
}
- (void)showMessage:(NSString *)message spoken:(NSString *)spoken{_message.text=message;_message.hidden=!message.length;self.accessibilityLabel=spoken;}
@end

@implementation TIOKitFormController{
 NSArray<TIOKitFormSection *> *_sections;TIOKitFormSave _save;UIBarButtonItem *_saveItem;TIOKitFailureLine *_failure;
 NSMutableDictionary<NSIndexPath *,UITableViewCell *> *_cells;NSMutableDictionary<NSNumber *,TIOKitActionFooter *> *_footers;
 NSMutableDictionary<NSString *,TIOKitFieldView *> *_fieldViews;NSMutableArray<NSString *> *_order;
 NSDictionary<NSString *,NSString *> *_resultValues;   // what the form held when its result line was set
}
- (instancetype)initWithTitle:(NSString *)title sections:(NSArray<TIOKitFormSection *> *)sections save:(TIOKitFormSave)save{
 if(!(self=[super initWithStyle:UITableViewStyleInsetGrouped]))return nil;
 self.title=title;_sections=[sections copy]?:@[];_save=[save copy];
 NSMutableArray<TIOKitFormField *> *fields=[NSMutableArray new];_order=[NSMutableArray new];
 for(TIOKitFormSection *s in _sections)for(TIOKitFormItem *item in s.rows)if(item.kind==KitItemField){[fields addObject:item.field];[_order addObject:item.field.key];}
 _model=[[TIOKitFormModel alloc]initWithFields:fields];
 _resultValues=_model.valuesToSave;
 _cells=[NSMutableDictionary new];_footers=[NSMutableDictionary new];_fieldViews=[NSMutableDictionary new];
 // Save sits in the trailing bar; the Turbo hub puts its Close in the outer slot beside it.
 _saveItem=[[UIBarButtonItem alloc]initWithTitle:TIOText(@"common.save") style:UIBarButtonItemStylePlain target:self action:@selector(saveTapped)];
 _saveItem.accessibilityIdentifier=@"kit-form-save";self.navigationItem.rightBarButtonItem=_saveItem;
 TIODesignStyleBarAction(_saveItem);
 _failure=[TIOKitFailureLine new];
 return self;
}
- (void)viewDidLoad{
 [super viewDidLoad];TIODesignStyleTable(self);
 self.tableView.sectionFooterHeight=UITableViewAutomaticDimension;self.tableView.estimatedSectionFooterHeight=TIOButtonHeight;
 [self reloadForm];
}
/* The failure line is the table's header view, which a table sizes only from its frame. */
- (void)viewDidLayoutSubviews{
 [super viewDidLayoutSubviews];
 UITableView *t=self.tableView;UIView *h=t.tableHeaderView;if(!h)return;
 CGFloat w=t.bounds.size.width;
 CGFloat height=ceil([h systemLayoutSizeFittingSize:CGSizeMake(w,0) withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel].height);
 if(fabs(h.frame.size.width-w)>.5||fabs(h.frame.size.height-height)>.5){h.frame=CGRectMake(0,0,w,height);t.tableHeaderView=h;}
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView{return _sections.count;}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section{return _sections[section].rows.count;}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section{return _sections[section].header;}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section{return _sections[section].action?nil:_sections[section].footer;}
- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section{
 TIOKitFormSection *s=_sections[section];if(!s.action)return nil;
 TIOKitActionFooter *f=_footers[@(section)];
 if(!f){
  f=[[TIOKitActionFooter alloc]initWithFooter:s.footer item:s.action index:section];_footers[@(section)]=f;
  f.outdated=self.resultOutdated;[f update];
  __weak typeof(self) weak=self;TIOKitFormItem *item=s.action;
  [f.button addAction:[UIAction actionWithHandler:^(UIAction *a){[weak runAction:item footer:section];}] forControlEvents:UIControlEventTouchUpInside];
 }
 return f;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)path{
 // A form is short and its fields keep focus and typed text, so each row keeps its own cell.
 UITableViewCell *cell=_cells[path];if(cell)return cell;
 TIOKitFormItem *item=_sections[path.section].rows[path.row];
 cell=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
 if(item.kind==KitItemField){
  TIOKitFieldView *view=[[TIOKitFieldView alloc]initWithField:item.field];NSString *key=item.field.key;__weak typeof(self) weak=self;
  view.began=^{TIOKitFormController *page=weak;page.model.editingKey=key;[page reloadForm];};
  view.changed=^(NSString *text){TIOKitFormController *page=weak;[page.model setText:text forKey:key];[page reloadForm];};
  view.ended=^{TIOKitFormController *page=weak;if([page.model.editingKey isEqual:key])page.model.editingKey=nil;[page reloadForm];};
  view.returned=^{[weak focusAfter:key];};
  view.translatesAutoresizingMaskIntoConstraints=NO;[cell.contentView addSubview:view];UILayoutGuide *g=cell.contentView.layoutMarginsGuide;
  [NSLayoutConstraint activateConstraints:@[[view.topAnchor constraintEqualToAnchor:g.topAnchor],[view.bottomAnchor constraintEqualToAnchor:g.bottomAnchor],
   [view.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],[view.trailingAnchor constraintEqualToAnchor:g.trailingAnchor]]];
  cell.selectionStyle=UITableViewCellSelectionStyleNone;cell.accessibilityIdentifier=[@"kit-form-" stringByAppendingString:item.field.key];
  _fieldViews[item.field.key]=view;[self syncField:item.field.key];TIODesignStyleRow(cell);
 }else if(item.kind==KitItemSwitch){
  TIOKitSwitchRow(cell,item.title,item.on,^(BOOL on){item.on=on;if(item.changed)item.changed(on);});KitRowSetEnabled(cell,item.enabled);TIOKitRowSetDetail(cell,item.detail);
  cell.accessibilityIdentifier=[NSString stringWithFormat:@"kit-form-switch-%ld-%ld",(long)path.section,(long)path.row];
 }else{
  TIOKitDestructiveRow(cell,item.title);KitRowSetEnabled(cell,item.enabled);
  cell.accessibilityIdentifier=[NSString stringWithFormat:@"kit-form-destructive-%ld",(long)path.section];
 }
 _cells[path]=cell;return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path{
 [tableView deselectRowAtIndexPath:path animated:YES];
 TIOKitFormItem *item=_sections[path.section].rows[path.row];
 if(item.kind==KitItemField)[_fieldViews[item.field.key] focus];
 else if(item.kind==KitItemDestructive&&item.enabled&&item.runDestructive){[self.view endEditing:YES];item.runDestructive();}
}
/* Return moves to the next field, and from the last one closes the keyboard. */
- (void)focusAfter:(NSString *)key{
 NSUInteger i=[_order indexOfObject:key];
 if(i!=NSNotFound&&i+1<_order.count)[_fieldViews[_order[i+1]] focus];else [self.view endEditing:YES];
}
/* The model's text, placeholder and error for one field; the text is left alone while the user is typing in it. */
- (BOOL)syncField:(NSString *)key{
 TIOKitFieldView *view=_fieldViews[key];if(!view)return NO;
 if(!view.editing)view.text=[_model textForKey:key];
 [view setPlaceholder:[_model placeholderForKey:key]];
 BOOL resized=[view showError:[_model errorForKey:key]];
 return [view takeHeightChange]||resized;
}
/* A result stays while the form is edited, but not beside an error in text it was not about: "Replied" over "Use an address
 * that starts with https://" reads as if the new address had answered. */
- (BOOL)resultOutdated{
 BOOL error=NO;for(NSString *key in _order)error|=[_model errorForKey:key]!=nil;
 return error&&![_resultValues isEqual:_model.valuesToSave];
}
- (void)reloadForm{
 BOOL resized=NO;for(NSString *key in _order)resized|=[self syncField:key];
 BOOL outdated=self.resultOutdated;
 for(TIOKitActionFooter *f in _footers.allValues){if(f.outdated!=outdated){f.outdated=outdated;resized=YES;}[f update];}
 // Switch items set in code: the switch follows without calling changed, a disabled one greys, as a disabled
 // destructive row does, and its detail line says why.
 [_sections enumerateObjectsUsingBlock:^(TIOKitFormSection *s,NSUInteger section,BOOL *stop){
  [s.rows enumerateObjectsUsingBlock:^(TIOKitFormItem *item,NSUInteger row,BOOL *stop2){
   UITableViewCell *cell=item.kind==KitItemSwitch||item.kind==KitItemDestructive?self->_cells[[NSIndexPath indexPathForRow:row inSection:section]]:nil;if(!cell)return;
   UISwitch *toggle=[cell.accessoryView isKindOfClass:UISwitch.class]?(UISwitch *)cell.accessoryView:nil;
   if(toggle.on!=item.on)[toggle setOn:item.on animated:cell.window!=nil];
   KitRowSetEnabled(cell,item.enabled);if(item.kind==KitItemSwitch)TIOKitRowSetDetail(cell,item.detail);
  }];
 }];
 _saveItem.enabled=_model.canSave;
 BOOL failed=_model.failed;[_failure showMessage:_model.failureMessage spoken:_model.failureSpoken];
 if(self.isViewLoaded&&(self.tableView.tableHeaderView!=nil)!=failed){self.tableView.tableHeaderView=failed?_failure:nil;[self.view setNeedsLayout];}
 if(resized&&self.isViewLoaded)KitRemeasureTable(self.tableView);
}
- (void)saveTapped{
 [self.view endEditing:YES];
 if(!_model.canSave)return;
 if(_confirmSave){__weak typeof(self) weak=self;_confirmSave(_model.valuesToSave,^{[weak saveNow];});return;}
 [self saveNow];
}
- (void)saveNow{
 if(![_model beginSave])return;
 _saveItem.enabled=NO;
 __weak typeof(self) weak=self;
 void (^finish)(NSDictionary<NSString *,NSString *> *)=^(NSDictionary<NSString *,NSString *> *errors){
  TIOKitFormController *page=weak;if(!page)return;
  if(errors){
   [page.model saveFailed:errors];
   NSString *first=nil;for(NSString *key in page->_order){if(errors[key].length){first=errors[key];break;}}
   KitAnnounce(TIOKitSpoken(@[TIOText(@"kit.notSaved"),first?:@""]));
  }else{
   [page.model saveSucceeded];
   // A typed secret leaves the field once saved; the field then says it is saved.
   for(NSString *key in page->_order)page->_fieldViews[key].text=[page.model textForKey:key];
  }
  [page reloadForm];
 };
 _save(_model.valuesToSave,^(NSDictionary<NSString *,NSString *> *errors){
  if(NSThread.isMainThread)finish(errors);else dispatch_async(dispatch_get_main_queue(),^{finish(errors);});
 });
}
- (void)runAction:(TIOKitFormItem *)item footer:(NSInteger)section{
 if(item.busy||!item.run)return;
 [self.view endEditing:YES];item.busy=YES;[_footers[@(section)] update];
 __weak typeof(self) weak=self;
 NSDictionary<NSString *,NSString *> *values=_model.valuesToSave;
 item.run(values,^(NSString *result,BOOL ok){
  void (^show)(void)=^{
   item.busy=NO;item.result=result;item.resultOK=ok;
   TIOKitFormController *page=weak;if(!page)return;
   page->_resultValues=values;page->_footers[@(section)].outdated=page.resultOutdated;
   [page->_footers[@(section)] update];if(page.isViewLoaded)KitRemeasureTable(page.tableView);KitAnnounce(result);
  };
  if(NSThread.isMainThread)show();else dispatch_async(dispatch_get_main_queue(),show);
 });
}
@end
