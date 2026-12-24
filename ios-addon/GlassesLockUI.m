#import "GlassesLockUI.h"
#import "TIOLanguage.h"
#import "ProtocolContext.h"
#import "ExperimentalOTAFlash.h"
#import "ResearchUI.h"
#import "TIODesign.h"
#import "TIOKit.h"
#import "TIOConfirm.h"
#import "TDPhoneBridge.h"
#import "TDPhoneRun.h"
#import "AppPresence.h"
#import "GlassesKnown.h"
#include "lock_codec.h"
#include "diagnostics.h"

NSString *const TIOGlassesUnlockedNotification=@"TIOGlassesUnlocked";
/* "Stay unlocked" is a feature of its own, because its command goes out without a tap. Everything else is the lock's. */
static TIOFeature SenderOf(NSData *carrier){
 uint8_t raw[32];TLKCommand q;
 return tlk_uncarrier(carrier.bytes,carrier.length,raw,false)&&tlk_decode(raw,32,&q)&&q.op==TLK_OP_MOTION_ON?TIOFeature_stayUnlocked:TIOFeature_lock;
}
/* A started update blocks the lock until the glasses have restarted (TIOLockFlashWatch). Read only: the flash gate is asked,
 * never changed. Stage 1 (authorized, nothing sent yet) blocks as before. */
static TIOLockFlashWatch *FlashWatch(void){
 static TIOLockFlashWatch *watch;static dispatch_once_t once;
 dispatch_once(&once,^{watch=[TIOLockFlashWatch new];
  /* A link lost while an update is started: the first half of "the glasses have restarted". */
  [NSNotificationCenter.defaultCenter addObserverForName:TIOProtocolGlassesLostNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
   NSDictionary *flash=TIOOTAFlashStatus();
   [watch linkLost:n.object started:[flash[@"started"] isEqual:@YES] pieces:[flash[@"validatedSlices"] unsignedIntegerValue]];
  }];
 });
 return watch;
}
static BOOL FlashBlocks(void){
 NSDictionary *flash=TIOOTAFlashStatus();id stage=flash[@"stage"];if(![stage isKindOfClass:NSNumber.class])return YES;
 if([stage doubleValue]==0)return NO;if([stage doubleValue]<2)return YES;
 NSString *pair=TIOProtocolDevice();   /* nil for glasses that aren't known: blocked, and nothing is sent to them anyway */
 return [FlashWatch() blocks:pair started:YES pieces:[flash[@"validatedSlices"] unsignedIntegerValue] version:[TIOGlassesKnown.shared versionOf:pair]];
}
static TIOGlassesLockLink *Link(void){
 static TIOGlassesLockLink *link;static dispatch_once_t once;
 dispatch_once(&once,^{link=[[TIOGlassesLockLink alloc]initWithPeer:^{return TIOProtocolDevice();} allowed:^BOOL{
  return TIOAppPresenceAllows(UIApplication.sharedApplication.applicationState)&&!FlashBlocks();
 } clock:^{return NSProcessInfo.processInfo.systemUptime;} caps:^uint32_t{return TDGlassesCaps();} send:^BOOL(NSData *data){return TIOProtocolSendBusiness(SenderOf(data),15,data);}];
 /* QUERY and MOTION_ON also from the background; the rest needs the app in front. */
 link.quiet=^BOOL{return !FlashBlocks();};
 /* Read only: what the flash gate reports (stage 2 and 3), until the glasses have restarted after it. */
 link.updateStarted=^BOOL{return [TIOOTAFlashStatus()[@"started"]isEqual:@YES]&&FlashBlocks();};
 link.seen=[[NSUserDefaults alloc]initWithSuiteName:@"org.turboio.addon.lock"];
 link.unlocked=^{[NSNotificationCenter.defaultCenter postNotificationName:TIOGlassesUnlockedNotification object:nil];};
 /* Control Center or a call only interrupts (AppPresence.h): a request under way finishes; a real background ends it. */
 static TIOAppPresence *presence;presence=[[TIOAppPresence alloc]initWithCenter:NSNotificationCenter.defaultCenter left:^{[link leave];} back:nil];
 });return link;
}
static TIOLockMotion *Motion(void){
 static TIOLockMotion *motion;static dispatch_once_t once;
 dispatch_once(&once,^{motion=[[TIOLockMotion alloc]initWithDefaults:[[NSUserDefaults alloc]initWithSuiteName:@"org.turboio.addon.lock"] clock:^{return NSProcessInfo.processInfo.systemUptime;}];});return motion;
}
BOOL TIOGlassesLockConsume(NSDictionary *e){return [Link() consume:e];}
void TIOGlassesLockReadCheck(void){[Link() readCheck];}
NSArray<NSArray<NSString *> *> *TIOGlassesLockCheckRows(void){TIOGlassesLockLink *l=Link();TLKReply r=l.checkReply;return TIOLockCheckRows(l.check,&r);}
BOOL TIOGlassesLockHubVisible(void){TIOGlassesLockLink *l=Link();return l.supported||l.undecided;}
NSString *TIOGlassesLockHubStatus(void){NSString *key=TIOLockPhaseTextId(Link().model.phase);return key?TIOText(key):nil;}
void TIOGlassesLockHubRefresh(void){
 static double asked;double now=NSProcessInfo.processInfo.systemUptime;
 if(!TIOProtocolDevice().length||TDGlassesCaps()||(asked>0&&now-asked<TDGlassesCapsRefreshSeconds))return;
 asked=now;if(!TDGlassesCapsRefresh())return;
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,4*NSEC_PER_SEC),dispatch_get_main_queue(),^{TIOHubReload();});   /* the subtitle may change */
}
/* Sends MOTION_ON to the connected glasses when the switch is on; counts the answer for the early-drop rule. */
static void SendMotion(TIOGlassesLockLink *link,TIOLockMotion *motion,void(^done)(void)){
 if(!motion.wanted){if(done)done();return;}
 [link motionOn:^{
  if(link.lastOp==TLK_OP_MOTION_ON&&link.lastResult==TLK_R_OK){
   [motion motionAccepted];NSString *peer=TIOProtocolDevice();
   dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)((TIOLockEarlyDropSeconds+1)*NSEC_PER_SEC)),dispatch_get_main_queue(),^{if([TIOProtocolDevice() isEqual:peer])[motion linkSurvived];});
  }
  if(done)done();
 }];
}
/* The one automatic arming (TIOLockArming). open: known glasses (TIOProtocolDevice is nil otherwise) that have shown
 * the lock. */
static TIOLockArming *Arming(void){
 static TIOLockArming *arming;static dispatch_once_t once;
 dispatch_once(&once,^{arming=[[TIOLockArming alloc]initWithLink:Link() motion:Motion() peer:^{return TIOProtocolDevice();} open:^BOOL{return TIOProtocolDevice().length>0&&TIOGlassesLockHubVisible();}
  later:^(double seconds,dispatch_block_t work){dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(seconds*NSEC_PER_SEC)),dispatch_get_main_queue(),work);}];});
 return arming;
}
void TIOGlassesLockStart(void){
 NSCAssert(NSThread.isMainThread,@"main only");static dispatch_once_t once;
 dispatch_once(&once,^{
  NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
  /* Arm again when the app becomes active, and when the link comes back up (same glasses, for example after a restart). */
  [center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){(void)n;[Arming() arm];}];
  __block NSUInteger upEpoch=0;
  [center addObserverForName:TIOProtocolLinkDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
   (void)n;NSUInteger mine=++upEpoch;TIOProtocolLink state=TIOProtocolLinkState();
   /* The early-drop rule: glasses out of range keep their device id, so a drop is seen here. One during a started update is the glasses' own restart. */
   if(state==TIOProtocolLinkDown&&![TIOOTAFlashStatus()[@"started"] isEqual:@YES])[Motion() linkDropped];
   if(state!=TIOProtocolLinkUp)return;
   dispatch_after(dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC),dispatch_get_main_queue(),^{if(mine==upEpoch&&TIOProtocolLinkState()==TIOProtocolLinkUp)[Arming() arm];});
  }];
  (void)FlashWatch();   /* watches link losses from launch on */
  __block NSString *last=[TIOProtocolDevice() copy];__block NSUInteger epoch=0;
  [NSNotificationCenter.defaultCenter addObserverForName:TIOProtocolDeviceDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
   (void)n;NSString *peer=[TIOProtocolDevice() copy];if([peer isEqual:last]||(!peer.length&&!last.length))return;
   if(last.length)[Motion() linkDropped];
   last=peer;NSUInteger mine=++epoch;if(!peer.length||!Motion().wanted)return;
   /* Give the connection a moment, make sure the capability bits are known, then send it once. */
   dispatch_after(dispatch_time(DISPATCH_TIME_NOW,5*NSEC_PER_SEC),dispatch_get_main_queue(),^{
    if(mine!=epoch||![TIOProtocolDevice() isEqual:peer])return;
    if(TIOGlassesLockHubVisible()){[Arming() arm];return;}
    if(!TDGlassesCapsRefresh())return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,4*NSEC_PER_SEC),dispatch_get_main_queue(),^{if(mine==epoch&&[TIOProtocolDevice() isEqual:peer]&&TIOGlassesLockHubVisible())[Arming() arm];});
   });
  }];
 });
}

typedef NS_ENUM(NSInteger,TIOLockRow){RowEnable,RowFold,RowIdle,RowWorn,RowChangePin};
static NSString *const RowIds[]={@"lock-enable",@"lock-fold",@"lock-idle",@"lock-worn",@"lock-change-pin"};
/* Where the command under way, or the last one, came from. Its result shows there: on the card for the card's actions and
 * the reads, on the row for a setting. */
typedef NS_ENUM(NSInteger,TIOLockOrigin){LockFromNone,LockFromCard,LockFromEnable,LockFromPin,LockFromFold,LockFromIdle,LockFromWorn};
static NSString *Minutes(unsigned minutes){NSString *format=TIOText(@"lock.minutes");return [NSString stringWithFormat:format,minutes];}

#pragma mark State card

/* A label that wraps at the width it is laid out at, so the table header measures the card at its real height. */
@interface TIOLockWrapLabel:UILabel
@end
@implementation TIOLockWrapLabel
- (void)setBounds:(CGRect)bounds{
 [super setBounds:bounds];CGFloat w=bounds.size.width;
 if(w>0&&fabs(self.preferredMaxLayoutWidth-w)>.5){self.preferredMaxLayoutWidth=w;[self invalidateIntrinsicContentSize];}
}
@end
static void Hug(UIView *v){[v setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];[v setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];}
static UILabel *CardLabel(UIFont *font,TIODesignColorToken color){UILabel *l=[TIOLockWrapLabel new];l.font=font;l.textColor=TIODesignColor(color);l.numberOfLines=0;l.adjustsFontForContentSizeCategory=YES;return l;}
static UIStackView *CardStack(NSArray<UIView *> *views,UILayoutConstraintAxis axis,CGFloat spacing,UIStackViewAlignment alignment){UIStackView *s=[[UIStackView alloc]initWithArrangedSubviews:views];s.axis=axis;s.spacing=spacing;s.alignment=alignment;return s;}
/* Decorative: the card's words say the same. */
static UIImageView *CardSymbol(void){UIImageView *v=[UIImageView new];v.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithTextStyle:UIFontTextStyleSubheadline];v.contentMode=UIViewContentModeCenter;Hug(v);return v;}
/* A capsule button with a fixed text style; CardPaint sets its title and colours. */
static UIButton *CardButton(UIFont *font,NSDirectionalEdgeInsets insets){
 UIButtonConfiguration *c=UIButtonConfiguration.plainButtonConfiguration;c.cornerStyle=UIButtonConfigurationCornerStyleCapsule;c.contentInsets=insets;
 c.titleTextAttributesTransformer=^NSDictionary<NSAttributedStringKey,id> *(NSDictionary<NSAttributedStringKey,id> *attributes){NSMutableDictionary *m=[attributes mutableCopy];m[NSFontAttributeName]=font;return m;};
 UIButton *b=[UIButton buttonWithConfiguration:c primaryAction:nil];b.titleLabel.adjustsFontForContentSizeCategory=YES;Hug(b);return b;
}
static void CardPaint(UIButton *b,NSString *title,TIODesignColorToken ink,TIODesignColorToken fill){
 UIButtonConfiguration *c=b.configuration;c.title=title;c.baseForegroundColor=TIODesignColor(ink);c.background.backgroundColor=TIODesignColor(fill);b.configuration=c;b.accessibilityLabel=title;
}

/* What the state card shows. active: the lock is on (the disc in accent). danger: the warning is a damaged record, not
 * wrong tries. busy: the note is a request under way. enabled: no request is under way, so the buttons work. */
@interface TIOLockCardFace:NSObject
@property(nonatomic,copy) NSString *symbol,*title,*detail,*warning,*note,*actionTitle,*actionId;
@property(nonatomic) BOOL active,danger,dismiss,busy,primary,enabled;
@property(nonatomic) unsigned wrong;   /* the count in the warning: what Dismiss may clear */
@end
@implementation TIOLockCardFace
@end

/* The state card: a symbol, the state and one line under it, and its one action: Lock now while unlocked, Unlock
 * glasses while locked, Read again before the glasses have answered. Under them the wrong tries with Dismiss (or a damaged
 * record) and what the card's last action did. The words are one VoiceOver element (lock-card); the action and Dismiss are
 * buttons of their own. */
@interface TIOLockCard:UIView
@property(nonatomic,strong) TIOLockCardFace *face;
@property(nonatomic,readonly) UIButton *action,*dismiss;
@end
@implementation TIOLockCard{UIView *_disc;UIImageView *_glyph,*_warnIcon,*_noteIcon;UILabel *_title,*_detail,*_warning,*_note;UIActivityIndicatorView *_spinner;UIStackView *_head,*_info,*_warnText,*_warnLine,*_noteLine;NSLayoutConstraint *_warnWidth;}
- (instancetype)initWithFrame:(CGRect)frame{
 if(!(self=[super initWithFrame:frame]))return nil;
 self.backgroundColor=TIODesignColor(TIODesignColorBgRaised);self.layer.cornerRadius=TIORadiusLG;self.layer.cornerCurve=kCACornerCurveContinuous;
 CGFloat side=TIOHitMin+TIOSpace1/2;   /* 46 pt, the disc of the glasses card */
 _disc=[UIView new];_disc.layer.cornerRadius=side/2;_glyph=[UIImageView new];_glyph.contentMode=UIViewContentModeCenter;_glyph.translatesAutoresizingMaskIntoConstraints=NO;[_disc addSubview:_glyph];
 _glyph.preferredSymbolConfiguration=[UIImageSymbolConfiguration configurationWithPointSize:TIODesignTextStyleSize(TIODesignTextStyleTitle2) weight:UIImageSymbolWeightRegular];
 [NSLayoutConstraint activateConstraints:@[[_disc.widthAnchor constraintEqualToConstant:side],[_disc.heightAnchor constraintEqualToConstant:side],[_glyph.centerXAnchor constraintEqualToAnchor:_disc.centerXAnchor],[_glyph.centerYAnchor constraintEqualToAnchor:_disc.centerYAnchor]]];
 _title=CardLabel(TIODesignFont(TIODesignTextStyleHeadline),TIODesignColorLabel);_detail=CardLabel(TIODesignFont(TIODesignTextStyleSubheadline),TIODesignColorLabelSecondary);
 // The words take the room and wrap; the action keeps its title on one line.
 for(UILabel *l in @[_title,_detail]){[l setContentHuggingPriority:UILayoutPriorityDefaultLow-1 forAxis:UILayoutConstraintAxisHorizontal];[l setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];}
 _info=CardStack(@[_disc,CardStack(@[_title,_detail],UILayoutConstraintAxisVertical,TIOSpace1/2,UIStackViewAlignmentFill)],UILayoutConstraintAxisHorizontal,TIOSpace3,UIStackViewAlignmentCenter);
 _action=CardButton(TIODesignFontWeight(TIODesignTextStyleSubheadline,UIFontWeightSemibold),NSDirectionalEdgeInsetsMake(TIOSpace2,TIOSpace4,TIOSpace2,TIOSpace4));
 [_action.heightAnchor constraintGreaterThanOrEqualToConstant:TIOHitMin].active=YES;
 _head=CardStack(@[_info,_action],UILayoutConstraintAxisHorizontal,TIOSpace3,UIStackViewAlignmentCenter);
 _warnIcon=CardSymbol();_warning=CardLabel(TIODesignFont(TIODesignTextStyleSubheadline),TIODesignColorLabel);
 _dismiss=CardButton(TIODesignFontWeight(TIODesignTextStyleFootnote,UIFontWeightSemibold),NSDirectionalEdgeInsetsMake(TIOSpace1,TIOSpace3,TIOSpace1,TIOSpace3));
 CardPaint(_dismiss,TIOText(@"lock.action.dismiss"),TIODesignColorAccent,TIODesignColorAccentSoft);_dismiss.accessibilityIdentifier=@"lock-dismiss";
 _warnText=CardStack(@[_warnIcon,_warning],UILayoutConstraintAxisHorizontal,TIOSpace2,UIStackViewAlignmentCenter);
 _warnLine=CardStack(@[_warnText,_dismiss],UILayoutConstraintAxisHorizontal,TIOSpace2,UIStackViewAlignmentCenter);_warnWidth=[_warnText.widthAnchor constraintEqualToAnchor:_warnLine.widthAnchor];
 _noteIcon=CardSymbol();_noteIcon.image=[UIImage systemImageNamed:@"xmark.octagon.fill"];_noteIcon.tintColor=TIODesignColor(TIODesignColorStatusDanger);
 _spinner=[[UIActivityIndicatorView alloc]initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];_spinner.color=TIODesignColor(TIODesignColorLabelSecondary);_spinner.hidesWhenStopped=YES;Hug(_spinner);
 _note=CardLabel(TIODesignFont(TIODesignTextStyleSubheadline),TIODesignColorLabelSecondary);
 _noteLine=CardStack(@[_spinner,_noteIcon,_note],UILayoutConstraintAxisHorizontal,TIOSpace2,UIStackViewAlignmentCenter);
 UIStackView *root=CardStack(@[_head,_warnLine,_noteLine],UILayoutConstraintAxisVertical,TIOSpace3,UIStackViewAlignmentFill);
 root.translatesAutoresizingMaskIntoConstraints=NO;[self addSubview:root];
 [NSLayoutConstraint activateConstraints:@[[root.topAnchor constraintEqualToAnchor:self.topAnchor constant:TIOSpace4],[root.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-TIOSpace4],
  [root.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:TIOSpace4],[root.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-TIOSpace4]]];
 _info.isAccessibilityElement=YES;_info.accessibilityTraits=UIAccessibilityTraitStaticText;_info.accessibilityIdentifier=@"lock-card";
 _action.isAccessibilityElement=YES;_dismiss.isAccessibilityElement=YES;   /* said outright: UIKit's own default needs an assistive technology running */
 [self layoutForTraits];self.face=[TIOLockCardFace new];return self;
}
/* At accessibility sizes the action moves under the words as a full-width button with rounded corners (its title may take
 * two lines), and Dismiss moves under the wrong tries, so the words keep the card's full width. */
- (void)layoutForTraits{
 BOOL ax=UIContentSizeCategoryIsAccessibilityCategory(self.traitCollection.preferredContentSizeCategory);
 _head.axis=ax?UILayoutConstraintAxisVertical:UILayoutConstraintAxisHorizontal;_head.alignment=ax?UIStackViewAlignmentFill:UIStackViewAlignmentCenter;
 _warnLine.axis=_head.axis;_warnLine.alignment=ax?UIStackViewAlignmentLeading:UIStackViewAlignmentCenter;_warnWidth.active=ax;
 UIButtonConfiguration *c=_action.configuration;c.cornerStyle=ax?UIButtonConfigurationCornerStyleLarge:UIButtonConfigurationCornerStyleCapsule;_action.configuration=c;
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous{[super traitCollectionDidChange:previous];[self layoutForTraits];}
- (void)setFace:(TIOLockCardFace *)f{
 _face=f;
 _disc.backgroundColor=TIODesignColor(f.active?TIODesignColorAccentSoft:TIODesignColorBgSunken);
 _glyph.image=[UIImage systemImageNamed:f.symbol?:@"lock"];_glyph.tintColor=TIODesignColor(f.active?TIODesignColorAccent:TIODesignColorLabelSecondary);
 _title.text=f.title;_detail.text=f.detail;_detail.hidden=!f.detail.length;
 // Symbol plus words, never colour alone.
 _warning.text=f.warning;_warnLine.hidden=!f.warning.length;_dismiss.hidden=!f.dismiss;_dismiss.enabled=f.enabled;
 _action.accessibilityTraits=_dismiss.accessibilityTraits=UIAccessibilityTraitButton|(f.enabled?0:UIAccessibilityTraitNotEnabled);
 _warnIcon.image=[UIImage systemImageNamed:f.danger?@"xmark.octagon.fill":@"exclamationmark.triangle.fill"];_warnIcon.tintColor=TIODesignColor(f.danger?TIODesignColorStatusDanger:TIODesignColorStatusWarn);
 _note.text=f.note;_noteLine.hidden=!f.note.length;_noteIcon.hidden=f.busy;
 if(f.busy&&f.note.length)[_spinner startAnimating];else [_spinner stopAnimating];
 _action.hidden=!f.actionTitle.length;_action.enabled=f.enabled;_action.accessibilityIdentifier=f.actionId;
 if(f.actionTitle.length)CardPaint(_action,f.actionTitle,!f.enabled?TIODesignColorLabelTertiary:f.primary?TIODesignColorOnAccent:TIODesignColorAccent,
                                   !f.enabled?TIODesignColorBgSunken:f.primary?TIODesignColorAccentFill:TIODesignColorAccentSoft);
 _info.accessibilityLabel=TIOKitSpoken(@[f.title?:@"",f.detail?:@"",f.warning?:@"",f.note?:@""]);
 __weak UIButton *dismiss=_dismiss;
 _info.accessibilityCustomActions=f.dismiss?@[[[UIAccessibilityCustomAction alloc]initWithName:TIOText(@"lock.action.dismiss") actionHandler:^BOOL(UIAccessibilityCustomAction *a){
  UIButton *b=dismiss;if(!b.enabled)return NO;[b sendActionsForControlEvents:UIControlEventTouchUpInside];return YES;}]]:@[];
 NSMutableArray *elements=[NSMutableArray arrayWithObject:_info];if(!_action.hidden)[elements addObject:_action];if(f.dismiss)[elements addObject:_dismiss];
 self.accessibilityElements=elements;
}
/* Dismiss draws smaller than 44 pt; its touch area is widened to hit-min inside the card. */
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event{
 if(!_warnLine.hidden&&!_dismiss.hidden&&_dismiss.enabled){
  CGRect r=[_dismiss convertRect:_dismiss.bounds toView:self];r=CGRectInset(r,-MAX(0,(TIOHitMin-r.size.width)/2),-MAX(0,(TIOHitMin-r.size.height)/2));
  if(CGRectContainsPoint(r,point))return _dismiss;
 }
 return [super hitTest:point withEvent:event];
}
@end

#pragma mark Page

@interface TIOGlassesLockUI:UITableViewController
@property(nonatomic,strong) TIOGlassesLockLink *link;
@property(nonatomic,strong) TIOLockMotion *motion;
@property(nonatomic,copy) NSArray<NSDictionary *> *layout; /* sections: rows (TIOLockRow), header, footer */
@property(nonatomic,strong) TIOAppPresence *presence;
@property(nonatomic,strong) TIOLockCard *card;
@property(nonatomic,strong) UIView *header;         /* the card, at the table's margins */
@property(nonatomic) TIOLockOrigin origin;
@property(nonatomic) BOOL enableWanted;             /* what the Lock with PIN switch last asked for: on (SET_PIN) or off (DISABLE) */
@property(nonatomic) unsigned wantFold,wantIdle;    /* the timer value sent last: the row shows it until the glasses have it */
@property(nonatomic,copy) NSString *infoBody;
@property(nonatomic,weak) UIViewController *picker;  /* the timer list this page pushed */
@property(nonatomic) BOOL covered;                  /* the page is under its own timer list, which keeps the link as it is */
- (void)saveTimer:(BOOL)fold minutes:(unsigned)minutes;
- (void)chooseMinutes:(BOOL)fold;
@end
@implementation TIOGlassesLockUI
- (void)viewDidLoad{
 [super viewDidLoad];self.title=TIOText(@"hub.row.glassesLock");TIOStyleResearchTable(self);self.tableView.rowHeight=UITableViewAutomaticDimension;self.tableView.estimatedRowHeight=62;
 if(!self.link)self.link=Link();
 if(!self.motion)self.motion=Motion();
 UIRefreshControl *pull=[UIRefreshControl new];[pull addTarget:self action:@selector(pulled:) forControlEvents:UIControlEventValueChanged];self.refreshControl=pull;
 /* A real background cancels the request (Link): back in front with this page on screen, it reads the state again by itself. */
 __weak typeof(self) weak=self;
 self.presence=[[TIOAppPresence alloc]initWithCenter:NSNotificationCenter.defaultCenter left:^{weak.covered=NO;} back:^{typeof(self) s=weak;if(s.isViewLoaded&&s.view.window)[s refresh];}];
 self.card=[TIOLockCard new];self.card.translatesAutoresizingMaskIntoConstraints=NO;
 [self.card.action addTarget:self action:@selector(cardAction) forControlEvents:UIControlEventTouchUpInside];[self.card.dismiss addTarget:self action:@selector(dismissFailures) forControlEvents:UIControlEventTouchUpInside];
 self.header=[self marginsAround:self.card top:TIOSpace2];
 [self rebuild];
}
/* The inset grouped table puts its groups on its own layout margins; the card, or the unavailable page, takes the same.
 * The unavailable page sits as far down as on the Battery page. */
- (UIView *)marginsAround:(UIView *)view top:(CGFloat)top{
 UIView *header=[UIView new];header.preservesSuperviewLayoutMargins=YES;header.directionalLayoutMargins=NSDirectionalEdgeInsetsZero;
 view.translatesAutoresizingMaskIntoConstraints=NO;[header addSubview:view];
 [NSLayoutConstraint activateConstraints:@[[view.topAnchor constraintEqualToAnchor:header.topAnchor constant:top],[view.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-TIOSpace2],
  [view.leadingAnchor constraintEqualToAnchor:header.layoutMarginsGuide.leadingAnchor],[view.trailingAnchor constraintEqualToAnchor:header.layoutMarginsGuide.trailingAnchor]]];
 return header;
}
/* The timer list is a page of its own. Going there and back
 * keeps the link: the token read on entry stays valid, so SET_TIME goes out alone, and coming back reads
 * nothing. Leaving the page any other way cancels and reads again; a real background while the list is up
 * (presence) ends the request and clears covered, so coming back reads again. */
- (void)viewWillAppear:(BOOL)animated{[super viewWillAppear:animated];if(self.covered){self.covered=NO;return;}[self refresh];}
- (void)viewWillDisappear:(BOOL)animated{
 [super viewWillDisappear:animated];
 if(self.picker&&self.navigationController.topViewController==self.picker&&!self.isMovingFromParentViewController){self.covered=YES;return;}
 [self.link cancel];
}
- (void)viewDidLayoutSubviews{[super viewDidLayoutSubviews];[self fitHeader];}
- (void)pulled:(UIRefreshControl *)control{[control endRefreshing];[self refresh];}
- (void)fitHeader{
 UIView *header=self.tableView.tableHeaderView;CGFloat width=self.tableView.bounds.size.width;if(!header||width<=0)return;
 CGSize size=[header systemLayoutSizeFittingSize:CGSizeMake(width,UILayoutFittingCompressedSize.height) withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
 if(fabs(header.frame.size.height-size.height)>.5||fabs(header.frame.size.width-width)>.5){header.frame=CGRectMake(0,0,width,size.height);self.tableView.tableHeaderView=header;}
}
/* The state is read from the glasses on every visit; with the switch on, glasses that can use head motion get MOTION_ON. A
 * read that cannot start (a command is under way) leaves the result line where it is. */
- (void)refresh{
 if(!self.link.busy)self.origin=LockFromCard;
 __weak typeof(self) w=self;
 [self.link query:^{typeof(self) s=w;[s switchOnMotion];[s rebuild];}];
 [self rebuild];
}
/* MOTION_ON after an OK reply, when the switch is on and the reply says the lock is on with head motion supported but off. */
- (void)switchOnMotion{
 TIOLockModel m=self.link.model;if(self.link.lastResult!=TLK_R_OK||!self.motion.wanted||!m.lockOn||!m.motionSupported||m.motionOn)return;
 if(!self.link.busy)self.origin=LockFromWorn;__weak typeof(self) w=self;SendMotion(self.link,self.motion,^{[w rebuild];});
}
/* The (i) holds the help that does not fit a footer; the worn part only for glasses that have the switch. */
- (void)attachInfo:(BOOL)worn{
 NSMutableArray<NSString *> *parts=[NSMutableArray arrayWithObjects:TIOText(@"lock.info.unlock"),TIOText(@"lock.info.auto"),nil];if(worn)[parts addObject:TIOText(@"lock.info.worn")];
 NSString *body=[parts componentsJoinedByString:@"\n\n"];if([body isEqual:self.infoBody])return;
 self.infoBody=body;TIOAttachInfo(self,TIOText(@"lock.info.title"),body);
}
- (void)rebuild{
 TIOLockModel m=self.link.model;[self attachInfo:m.motionSupported];
 /* No glasses, no answer, or glasses that said they have no lock: the unavailable page every Turbo page shows, no
  * controls. Try again reads as pulling down does. */
 TIOLockPage page=self.link.page;
 if(page!=TIOLockPageCard){
  BOOL firmware=page==TIOLockPageNeedsFirmware;__weak typeof(self) w=self;
  UIView *state=TIOKitUnavailableView(firmware?TIOKitUnavailableNeedsFirmware:page==TIOLockPageNoAnswer?TIOKitUnavailableNoAnswer:TIOKitUnavailableNotConnected,firmware?TIOGlassesFirmwareOpener(self):^{[w refresh];});
  self.tableView.tableHeaderView=[self marginsAround:state top:TIOSpace4];self.layout=@[];[self.tableView reloadData];[self fitHeader];return;
 }
 /* One group: the feature switch, and while it is on the timers, the worn switch (glasses with head motion) and Change PIN. */
 NSMutableArray *rows=[NSMutableArray arrayWithObject:@(RowEnable)];
 if(m.lockOn){[rows addObjectsFromArray:@[@(RowFold),@(RowIdle)]];if(m.motionSupported)[rows addObject:@(RowWorn)];[rows addObject:@(RowChangePin)];}
 self.layout=@[@{@"rows":rows,@"header":TIOText(@"lock.header.lock"),@"footer":TIOText(@"lock.footer.always")}];
 self.card.face=[self cardFace];
 if(self.tableView.tableHeaderView!=self.header)self.tableView.tableHeaderView=self.header;
 [self.tableView reloadData];[self fitHeader];
}
- (TIOLockCardFace *)cardFace{
 TIOLockModel m=self.link.model;BOOL known=self.link.known,busy=self.link.busy;NSString *phase=TIOLockPhaseTextId(m.phase);TIOLockCardFace *f=[TIOLockCardFace new];
 f.title=TIOText(known&&phase?phase:@"lock.state.unknown");f.active=known&&m.lockOn;f.enabled=!busy;
 f.symbol=!known?@"lock":m.phase==TIOLockPhaseLocked?@"lock.fill":m.phase==TIOLockPhaseUnlocked?@"lock.open.fill":@"lock.open";
 if(known&&m.phase==TIOLockPhaseUnlocked){NSString *format=TIOText(@"lock.card.folding");f.detail=[NSString stringWithFormat:format,m.foldMin];}
 else if(known&&m.phase==TIOLockPhaseOff)f.detail=TIOText(@"lock.card.off");
 if(m.damaged){f.warning=TIOText(@"lock.damaged");f.danger=YES;}
 else if(m.wrong){NSString *many=TIOText(@"lock.wrong.many");f.warning=m.wrong==1?TIOText(@"lock.wrong.one"):[NSString stringWithFormat:many,m.wrong];f.dismiss=YES;f.wrong=m.wrong;}
 if(self.origin==LockFromCard||self.origin==LockFromNone){f.note=self.link.note;f.busy=busy;}
 /* After an update was started nothing can be sent: no button, the note says what to do. */
 if(!known){if(!self.link.updating){f.actionTitle=TIOText(@"lock.action.read");f.actionId=@"lock-read";}}
 else if(m.showUnlock){f.actionTitle=TIOText(@"lock.action.unlock");f.actionId=@"lock-unlock";f.primary=YES;}
 else if(m.showLockNow){f.actionTitle=TIOText(@"lock.action.lockNow");f.actionId=@"lock-lock-now";}
 return f;
}
/* A setting stored on the glasses: Sending… while its command runs, then Saved on the glasses when the glasses accepted
 * exactly that command, else Not saved. Nothing for a row whose command is not the last one. */
- (TIOKitSaveState)saveFrom:(TIOLockOrigin)origin op:(unsigned)op{
 if(self.origin!=origin)return TIOKitSaveNone;
 if(self.link.busy)return TIOKitSaveSending;
 return self.link.lastOp==op&&self.link.lastResult==TLK_R_OK?TIOKitSaveSaved:TIOKitSaveFailed;
}
/* A failed row says why under its title (the glasses' answer) and offers Retry. */
- (void)showSave:(TIOKitSaveState)state on:(UITableViewCell *)cell detail:(NSString *)detail retry:(void(^)(void))retry{
 TIOKitRowSetDetail(cell,state==TIOKitSaveFailed&&self.link.note.length?self.link.note:detail);TIOKitRowSetSaveState(cell,state,state==TIOKitSaveFailed?retry:nil);
}
- (TIOLockRow)rowAt:(NSIndexPath *)p{return (TIOLockRow)[self.layout[p.section][@"rows"][p.row] integerValue];}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t{(void)t;return (NSInteger)self.layout.count;}
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s{(void)t;return (NSInteger)[self.layout[s][@"rows"] count];}
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s{(void)t;return self.layout[s][@"header"];}
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s{(void)t;NSString *f=self.layout[s][@"footer"];return f.length?f:nil;}
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p{
 (void)t;UITableViewCell *c=[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
 TIOLockRow row=[self rowAt:p];TIOLockModel m=self.link.model;BOOL idle=!self.link.busy;__weak typeof(self) w=self;
 switch(row){
  case RowEnable:{
   UISwitch *toggle=TIOKitSwitchRow(c,TIOText(@"lock.row.enable"),m.lockOn,^(BOOL on){(void)on;});toggle.enabled=self.link.known&&idle;
   [toggle addTarget:self action:@selector(enableChanged:) forControlEvents:UIControlEventValueChanged];
   [self showSave:[self saveFrom:LockFromEnable op:self.enableWanted?TLK_OP_SET_PIN:TLK_OP_DISABLE] on:c detail:nil retry:^{[w retryEnable];}];break;}
  case RowFold:case RowIdle:{
   BOOL fold=row==RowFold;TIOKitSaveState state=[self saveFrom:fold?LockFromFold:LockFromIdle op:TLK_OP_SET_TIME];
   unsigned value=state==TIOKitSaveSending||state==TIOKitSaveFailed?(fold?self.wantFold:self.wantIdle):(fold?m.foldMin:m.idleMin);
   TIOKitValueRow(c,TIOText(fold?@"lock.row.fold":@"lock.row.idle"),Minutes(value));c.userInteractionEnabled=idle;
   /* Firmware without the motion hook counts knob and key input only: worn glasses lock at the idle time too. */
   NSString *line=fold?nil:TIOLockIdleDetailText(m,self.motion.wanted);
   [self showSave:state on:c detail:line retry:^{[w saveTimer:fold minutes:value];}];break;}
  case RowWorn:{
   /* The switch is kept on the phone, not on the glasses: no saved state, only why it is off or what the glasses refused. */
   UISwitch *toggle=TIOKitSwitchRow(c,TIOText(@"lock.row.worn"),self.motion.wanted,^(BOOL on){(void)on;});toggle.enabled=idle;
   [toggle addTarget:self action:@selector(wornChanged:) forControlEvents:UIControlEventValueChanged];
   BOOL failed=self.origin==LockFromWorn&&idle&&!(self.link.lastOp==TLK_OP_MOTION_ON&&self.link.lastResult==TLK_R_OK);
   /* Else what the glasses' last reply says about head motion ("on", or "off since restart"). */
   NSString *state=self.link.known?TIOLockMotionLineId(m):nil;
   TIOKitRowSetDetail(c,self.motion.offAfterDrops?TIOText(@"lock.worn.offAfterDrops"):failed?self.link.note:state?TIOText(state):nil);break;}
  case RowChangePin:
   TIOKitValueRow(c,TIOText(@"lock.row.changePin"),nil);c.userInteractionEnabled=idle;
   [self showSave:[self saveFrom:LockFromPin op:TLK_OP_SET_PIN] on:c detail:nil retry:^{[w askPin:LockFromPin];}];break;
 }
 c.accessibilityIdentifier=RowIds[row];return c;
}
- (void)done{[self rebuild];}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p{
 [t deselectRowAtIndexPath:p animated:YES];if(self.link.busy)return;TIOLockRow row=[self rowAt:p];
 if(row==RowFold||row==RowIdle)[self chooseMinutes:row==RowFold];
 else if(row==RowChangePin)[self askPin:LockFromPin];
}
/* The card's one action: read the glasses again before they have answered, else Unlock glasses or Lock now. */
- (void)cardAction{
 if(self.link.busy)return;
 if(!self.link.known){[self refresh];return;}
 __weak typeof(self) w=self;TIOLockModel m=self.link.model;self.origin=LockFromCard;
 if(m.showUnlock)[self.link unlock:^{[w done];}];
 else if(m.showLockNow)[self.link lockNow:^{[w done];}];
 [self rebuild];
}
- (void)chooseMinutes:(BOOL)fold{
 TIOLockModel m=self.link.model;unsigned current=fold?m.foldMin:m.idleMin;
 NSMutableArray<NSNumber *> *values=[@[@1,@2,@5,@10,@15,@30,@60,@120,@240]mutableCopy];if(![values containsObject:@(current)]){[values addObject:@(current)];[values sortUsingSelector:@selector(compare:)];}
 NSMutableArray<TIOKitChoice *> *choices=[NSMutableArray new];for(NSNumber *v in values)[choices addObject:[TIOKitChoice choiceWithTitle:Minutes(v.unsignedIntValue) detail:nil]];
 TIOKitChoiceModel *model=[[TIOKitChoiceModel alloc]initWithChoices:choices current:(NSInteger)[values indexOfObject:@(current)]];
 __weak typeof(self) w=self;
 UIViewController *page=[[TIOKitChoiceController alloc]initWithTitle:TIOText(fold?@"lock.row.fold":@"lock.row.idle") model:model footer:nil chose:^(NSInteger index){
  typeof(self) s=w;if(!s||index<0||index>=(NSInteger)values.count)return;[s saveTimer:fold minutes:values[index].unsignedIntValue];
 }];
 self.picker=page;[self.navigationController pushViewController:page animated:YES];
}
/* SET_TIME carries both timers: the one chosen and the other as the glasses last reported it. */
- (void)saveTimer:(BOOL)fold minutes:(unsigned)minutes{
 if(self.link.busy)return;
 TIOLockModel now=self.link.model;self.origin=fold?LockFromFold:LockFromIdle;if(fold)self.wantFold=minutes;else self.wantIdle=minutes;
 __weak typeof(self) w=self;[self.link setFold:fold?minutes:now.foldMin idle:fold?now.idleMin:minutes done:^{[w done];}];[self rebuild];
}
/* A new 4-digit PIN, twice. Used to turn the lock on and for Change PIN, which never asks for the old one. Glasses that
 * restarted with the lock off have head motion off too, and take MOTION_ON only once the lock is on. */
- (void)askPin:(TIOLockOrigin)origin{
 UIAlertController *a=[UIAlertController alertControllerWithTitle:TIOText(@"lock.pin.title") message:TIOText(@"lock.pin.message") preferredStyle:UIAlertControllerStyleAlert];
 for(NSString *placeholder in @[TIOText(@"lock.pin.field"),TIOText(@"lock.pin.again")])[a addTextFieldWithConfigurationHandler:^(UITextField *f){f.placeholder=placeholder;f.secureTextEntry=YES;f.keyboardType=UIKeyboardTypeNumberPad;f.textContentType=UITextContentTypeOneTimeCode;}];
 [a addAction:[UIAlertAction actionWithTitle:TIOText(@"common.cancel") style:UIAlertActionStyleCancel handler:nil]];
 __weak UIAlertController *weakAlert=a;__weak typeof(self) w=self;
 [a addAction:[UIAlertAction actionWithTitle:TIOText(@"lock.pin.set") style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
  (void)action;typeof(self) s=w;NSString *first=weakAlert.textFields[0].text?:@"",*second=weakAlert.textFields[1].text?:@"";uint8_t pin[4];
  if(!s)return;
  if(![first isEqual:second]||!TIOLockParsePin(first,pin)){TIONotice(s,TIOText(@"lock.pin.title"),TIOText(@"lock.pin.mismatch"));return;}
  if(s.link.busy)return;
  s.origin=origin;[s.link setPin:first done:^{typeof(self) t=w;if(origin==LockFromEnable)[t switchOnMotion];[t done];}];[s rebuild];
 }]];
 [self presentViewController:a animated:YES completion:nil];
}
- (void)enableChanged:(UISwitch *)sender{
 BOOL on=sender.on;sender.on=self.link.model.lockOn; /* the switch follows the glasses' answer, never the tap */
 if(self.link.busy||on==self.link.model.lockOn)return;
 self.enableWanted=on;
 if(on){[self askPin:LockFromEnable];return;}
 [self confirmOff];
}
- (void)confirmOff{
 __weak typeof(self) w=self;
 TIOConfirm(self,TIOText(@"lock.off.title"),TIOText(@"lock.off.message"),TIOText(@"lock.off.action"),YES,^{typeof(self) s=w;if(!s||s.link.busy)return;s.origin=LockFromEnable;[s.link disable:^{[w done];}];[s rebuild];});
}
/* Retry asks again as the switch did: the PIN twice to turn the lock on, the confirmation to turn it off. */
- (void)retryEnable{if(self.link.busy)return;if(self.enableWanted)[self askPin:LockFromEnable];else [self confirmOff];}
- (void)wornChanged:(UISwitch *)sender{
 self.motion.wanted=sender.on;
 if(sender.on){__weak typeof(self) w=self;if(!self.link.busy)self.origin=LockFromWorn;SendMotion(self.link,self.motion,^{[w done];});}
 else if(self.origin==LockFromWorn)self.origin=LockFromNone;
 [self rebuild];
}
/* The count on the card, not the link's: the link may have read a newer one that the page has not drawn. */
- (void)dismissFailures{if(self.link.busy)return;__weak typeof(self) w=self;self.origin=LockFromCard;[self.link acknowledgeFailuresShown:self.card.face.wrong done:^{[w done];}];[self rebuild];}
@end
UIViewController *TIOGlassesLockController(void){return [[TIOGlassesLockUI alloc]initWithStyle:UITableViewStyleInsetGrouped];}

#if TIO_UI_PREVIEW
/* Every command the canned glasses were sent, in order, for the report: the preview check pins the sequence. */
static NSMutableArray<NSString *> *PreviewSent;
NSArray<NSString *> *TIOGlassesLockPreviewSent(void){return PreviewSent?[PreviewSent copy]:@[];}
static NSString *PreviewOpName(unsigned op){
 switch(op){case TLK_OP_QUERY:return @"QUERY";case TLK_OP_UNLOCK:return @"UNLOCK";case TLK_OP_LOCK_NOW:return @"LOCK_NOW";case TLK_OP_SET_PIN:return @"SET_PIN";
  case TLK_OP_SET_TIME:return @"SET_TIME";case TLK_OP_DISABLE:return @"DISABLE";case TLK_OP_ACK_FAILURES:return @"ACK_FAILURES";case TLK_OP_MOTION_ON:return @"MOTION_ON";}
 return [NSString stringWithFormat:@"op%u",op];
}
/* Canned glasses for the preview gate. The real link, codec and token session answer from a local state. */
UIViewController *TIOGlassesLockPreviewController(NSString *fixture){
 __block TLKSession session={0};__block uint32_t nonce=0;__block uint8_t flags=0,unacked=0,wrong=0,fold=5,idle=5;PreviewSent=[NSMutableArray new];
 /* "saved" and "failed": After folding set to 10 min on the page, which the glasses store or answer "could not save". */
 BOOL change=[fixture isEqual:@"saved"]||[fixture isEqual:@"failed"],failTime=[fixture isEqual:@"failed"],silent=[fixture isEqual:@"unread"],update=[fixture isEqual:@"update"];
 if([fixture isEqual:@"unlocked"]||[fixture isEqual:@"nomotion"]||change)flags=TLK_F_ENABLED;
 else if([fixture isEqual:@"locked"])flags=TLK_F_ENABLED|TLK_F_LOCKED;
 else if([fixture isEqual:@"wrong"]){flags=TLK_F_ENABLED|TLK_F_LOCKED;wrong=3;unacked=3;}
 /* "unsupported": glasses without the lock; "none": no glasses connected (the unavailable page); "unread":
  * glasses with the lock whose link takes nothing, so the page has no answer to show. */
 uint32_t caps=[fixture isEqual:@"unsupported"]?TD_CAPS_TMG9:[fixture isEqual:@"none"]?0:TD_CAP_PIN_LOCK;
 __block __weak TIOGlassesLockLink *weak=nil;NSString *peer=[fixture isEqual:@"none"]?@"":@"preview-lock";
 TIOGlassesLockLink *link=[[TIOGlassesLockLink alloc]initWithPeer:^{return peer;} allowed:^BOOL{return !update;} clock:^{return NSProcessInfo.processInfo.systemUptime;} caps:^uint32_t{return caps;} send:^BOOL(NSData *data){
  uint8_t raw[32],wire[74];TLKCommand q;if(!tlk_uncarrier(data.bytes,data.length,raw,false)||!tlk_decode(raw,32,&q))return NO;
  [PreviewSent addObject:PreviewOpName(q.op)];if(silent)return NO;
  unsigned r=tlk_session(&session,&q,(uint32_t)(NSProcessInfo.processInfo.systemUptime*1000),++nonce);
  if(r==TLK_R_OK)switch(q.op){
   case TLK_OP_UNLOCK:flags&=~TLK_F_LOCKED;wrong=0;break;
   case TLK_OP_LOCK_NOW:flags|=TLK_F_LOCKED;break;
   case TLK_OP_SET_PIN:flags|=TLK_F_ENABLED;wrong=0;break;
   case TLK_OP_SET_TIME:if(failTime)r=TLK_R_STORAGE;else{fold=q.fold_min;idle=q.idle_min;}break;
   case TLK_OP_DISABLE:flags&=~(TLK_F_ENABLED|TLK_F_LOCKED);break;
   case TLK_OP_ACK_FAILURES:unacked=0;break;
   case TLK_OP_MOTION_ON:r=TLK_R_REFUSED;break;   /* as milestone 2 firmware answers */
  }
  TLKReply reply={.request=q.request,.client=q.client,.op=q.op,.result=(uint8_t)r,.flags=flags,.token=q.op==TLK_OP_QUERY&&r==TLK_R_OK?session.token:0,.fold_min=fold,.idle_min=idle,.wrong=wrong,.unacked=unacked,.delay_left=wrong>=3&&(flags&TLK_F_LOCKED)?30:0};
  tlk_reply_encode(raw,&reply);tlk_carrier(wire,raw,true);
  [weak consume:@{@"eventType":@"messageReceived",@"message":@{@"deviceId":peer,@"businessId":@15,@"payload":[NSData dataWithBytes:wire length:74]}}];return YES;
 }];weak=link;link.updateStarted=^BOOL{return update;};
 NSString *suite=@"io.turboio.preview.lock";NSUserDefaults *defaults=[[NSUserDefaults alloc]initWithSuiteName:suite];[defaults removePersistentDomainForName:suite];
 TIOGlassesLockUI *c=[[TIOGlassesLockUI alloc]initWithStyle:UITableViewStyleInsetGrouped];c.link=link;c.motion=[[TIOLockMotion alloc]initWithDefaults:defaults clock:^{return NSProcessInfo.processInfo.systemUptime;}];if([fixture isEqual:@"nomotion"])c.motion.wanted=YES;
 /* Once the page has read the glasses, the user opens After folding's list and picks 10 min, through the real list page, so
  * the push and the pop run the page's own appear and disappear. */
 if(change)dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(.4*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
  [c chooseMinutes:YES];
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(NSEC_PER_SEC/2)),dispatch_get_main_queue(),^{
   TIOKitChoiceController *list=(TIOKitChoiceController *)c.navigationController.topViewController;if(![list isKindOfClass:TIOKitChoiceController.class])return;
   NSArray<TIOKitChoice *> *choices=list.model.choices;
   for(NSUInteger i=0;i<choices.count;i++)if([choices[i].title isEqual:Minutes(10)]){[list tableView:list.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:(NSInteger)i inSection:0]];break;}
  });
 });
 return c;
}
#endif
