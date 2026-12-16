#import "HomeTabBridge.h"
#import "FeatureList.h"
#import "TIOLanguage.h"
#import "HomeTabLayout.h"
#import "NavigationNotice.h"
#import "TIODesign.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>

// This is a native navigation adapter over the official Flutter tab capsule,
// NOT a new Dart HomeTab enum member and NOT a coordinate-tap injector.
// The official handlers are invoked only through their live accessibility
// actions. No patch of Flutter code, route strings, authentication or data.
@interface TIOHomeTabBridge:NSObject
@property(nonatomic,weak) UIButton *fallback;
@property(nonatomic,copy) void (^openResearch)(void);
@property(nonatomic) UIView *bar,*selection;
@property(nonatomic) UIVisualEffectView *glass;
@property(nonatomic) CAGradientLayer *glassSheen;
@property(nonatomic) NSString *appearanceKey;
@property(nonatomic) NSArray<UIButton *> *buttons;
@property(nonatomic) NSArray<NSDictionary *> *items;
@property(nonatomic) NSTimer *timer;
@property(nonatomic) NSHashTable *engines;
@property(nonatomic) BOOL queued,eventQueued,keyboardVisible,enabled;
@property(nonatomic) NSString *state,*stateKey,*lastWritten;
@property(nonatomic) NSUInteger treeCount,activations;
@property(nonatomic) NSUInteger semanticsCount;
@property(nonatomic) NSUInteger ensureAttempts;
@property(nonatomic) NSTimeInterval lastEnsure,lastEventWalk;
// Held state: the bar drawn from the last validated layout while the host's tree is empty.
@property(nonatomic) TIOHomeTabPresentation presentation;
@property(nonatomic) id lastLayout;                    // TIOHomeTabStoredLayout form; read back with TIOHomeTabStoredTitles
@property(nonatomic) NSUInteger lastSelected;           // slot selected in the last validated layout of this process
@property(nonatomic) NSTimeInterval heldSince;
@property(nonatomic) BOOL sawTree,everHeld,walkedEmpty;
@property(nonatomic) NSUInteger pendingSlot;            // a host-tab tap waiting for a validating walk
@property(nonatomic) NSTimeInterval pendingAt;
@property(nonatomic) NSUInteger quickGeneration;
@property(nonatomic) BOOL quickFromActivation;          // the running quick chain was started by activation
@property(nonatomic) NSTimeInterval quickUntil;
@property(nonatomic) BOOL trayOn;                       // the stored switch, read at start and set from Settings
// The trip badge: the trip as the last navigation notice gave it, and what the badge shows (at most one change a minute).
@property(nonatomic) UILabel *badge;
@property(nonatomic) BOOL tripRunning,tripArrived,badgeArrived,badgeQueued;
@property(nonatomic) NSInteger tripMinutes,badgeMinutes;
@property(nonatomic,copy) NSString *badgeShown;
@property(nonatomic) NSTimeInterval badgeShownAt;
- (void)refresh;
@end
static TIOHomeTabBridge *Bridge;
static NSTimeInterval Uptime(void){return NSProcessInfo.processInfo.systemUptime;}
static BOOL AppActive(void){return UIApplication.sharedApplication.applicationState==UIApplicationStateActive;}
// The four titles and the window they were validated for, so a cold launch can draw the held bar.
static NSUserDefaults *LayoutStore(void){return [[NSUserDefaults alloc]initWithSuiteName:@"org.turboio.addon.hometabs"];}
static NSString *const LayoutKey=@"lastLayout";
// "Turbo in the tab bar" (Settings > App). Absent means on. An unconfirmed host tap turns the bar off until the app
// restarts (enabled) and never writes this. Where the tray's name is off (1.0.37), it is off whatever an earlier version stored.
static NSString *const TrayKey=@"trayOn";
BOOL TIOHomeTabTrayEnabled(void){if(!TIOFeatureOn(TIOFeature_tray))return NO;id on=[LayoutStore() objectForKey:TrayKey];return [on isKindOfClass:NSNumber.class]?[on boolValue]:YES;}
static NSString *StateText(const char *key){
    if(!strcmp(key,"off"))return TIOText(@"已临时恢复官方底栏（重启恢复扩展）");
    if(!strcmp(key,"covered"))return TIOText(@"详情、弹层或键盘显示中");
    if(!strcmp(key,"voiceover"))return TIOText(@"VoiceOver：保留官方导航");
    if(!strcmp(key,"not-flutter"))return TIOText(@"不是官方 Flutter 页面");
    if(!strcmp(key,"validated"))return TIOText(@"官方四项 + 咕咕");
    if(!strcmp(key,"held"))return TIOText(@"tray.state.held");
    if(!strcmp(key,"tray-off"))return TIOText(@"tray.state.off");
    return TIOText(@"等待完整的官方四项导航；未覆盖底栏");
}
static UIWindow *HomeWindow(void){for(UIScene *s in UIApplication.sharedApplication.connectedScenes)if(s.activationState==UISceneActivationStateForegroundActive&&[s isKindOfClass:UIWindowScene.class])for(UIWindow *w in ((UIWindowScene *)s).windows)if(w.isKeyWindow)return w;
    for(UIWindow *w in UIApplication.sharedApplication.windows)if(w.isKeyWindow)return w;return nil;
}
static UIViewController *FlutterRoot(UIViewController *v){
    if([v isKindOfClass:NSClassFromString(@"FlutterViewController")])return v;
    if([v isKindOfClass:UINavigationController.class])return FlutterRoot(((UINavigationController *)v).visibleViewController);
    if([v isKindOfClass:UITabBarController.class])return FlutterRoot(((UITabBarController *)v).selectedViewController);
    for(UIViewController *child in v.childViewControllers){UIViewController *found=FlutterRoot(child);if(found)return found;}return nil;
}
static BOOL RealActivation(id obj){
    Method method=class_getInstanceMethod([obj class],@selector(accessibilityActivate));
    Method base=class_getInstanceMethod(NSObject.class,@selector(accessibilityActivate));
    if(!method||method_getNumberOfArguments(method)!=2||method_getImplementation(method)==(base?method_getImplementation(base):NULL))return NO;
    char *type=method_copyReturnType(method);BOOL ok=type&&(type[0]=='B'||type[0]=='c');free(type);return ok;
}
// Walk only the current app's public accessibility containers. Never retain or
// write arbitrary page text: diagnostics contain four allowlisted labels only.
static void Walk(id obj,UIWindow *window,NSMutableArray *hits,NSHashTable *seen,NSUInteger depth,NSUInteger *count,NSUInteger tabAncestor){
    if(!obj||depth>32||*count>=1800||[seen containsObject:obj])return;[seen addObject:obj];++*count;
    if([obj isKindOfClass:UIView.class]&&(((UIView *)obj).hidden||((UIView *)obj).alpha<0.01))return;
    @try{
        if([NSStringFromClass([obj class]) containsString:@"Semantics"]){
            NSString *name=TIOHomeTabName([obj accessibilityLabel]);CGRect r=[obj accessibilityFrame];r=[window convertRect:r fromWindow:nil];
            if(name&&r.size.width>0&&r.origin.y>window.bounds.size.height-160){[hits addObject:@{@"node":@(*count),@"tabAncestor":@(tabAncestor),@"name":name,@"x":@(r.origin.x),@"y":@(r.origin.y),@"width":@(r.size.width),@"height":@(r.size.height),@"selected":@(([obj accessibilityTraits]&UIAccessibilityTraitSelected)!=0),@"actionable":@(RealActivation(obj)),@"object":obj,@"class":NSStringFromClass([obj class])}];tabAncestor=*count;}
        }
        NSArray *elements=[obj respondsToSelector:@selector(accessibilityElements)]?[obj accessibilityElements]:nil;
        if([elements isKindOfClass:NSArray.class]){for(id child in elements){Walk(child,window,hits,seen,depth+1,count,tabAncestor);if(*count>=1800)break;}}
        else if([obj respondsToSelector:@selector(accessibilityElementCount)]&&[obj respondsToSelector:@selector(accessibilityElementAtIndex:)]){
            NSInteger n=[obj accessibilityElementCount];if(n>0&&n<500)for(NSInteger i=0;i<n;i++)Walk([obj accessibilityElementAtIndex:i],window,hits,seen,depth+1,count,tabAncestor);
        }
        if([obj isKindOfClass:UIView.class])for(UIView *child in ((UIView *)obj).subviews){Walk(child,window,hits,seen,depth+1,count,tabAncestor);if(*count>=1800)break;}
    }@catch(NSException *e){/* Unknown container: fail closed, keep official UI. */}
}
@implementation TIOHomeTabBridge
- (instancetype)init{if((self=[super init])){_engines=NSHashTable.weakObjectsHashTable;_state=TIOText(@"等待官方主页");_stateKey=@"waiting";_enabled=YES;_presentation=TIOHomeTabHidden;_lastSelected=NSNotFound;_pendingSlot=NSNotFound;_lastLayout=[LayoutStore() objectForKey:LayoutKey];_trayOn=TIOHomeTabTrayEnabled();_tripMinutes=_badgeMinutes=-1;}return self;}
- (void)schedule{if(_queued)return;_queued=YES;dispatch_after(dispatch_time(DISPATCH_TIME_NOW,150*NSEC_PER_MSEC),dispatch_get_main_queue(),^{self.queued=NO;[self refresh];});}
// Flutter's semantics-update notification (observed in TIOStartHomeTabBridge).
// It has never been seen on a device, so bound what it costs: one walk per
// 150 ms, 300 ms once the bar is validated.
- (void)semanticsUpdated{
    if(self.eventQueued||!AppActive()||!self.trayOn)return;self.eventQueued=YES;double gap=self.presentation==TIOHomeTabValidated?0.3:0.15,wait=fmax(0,self.lastEventWalk+gap-Uptime());
    __weak typeof(self) weak=self;dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(wait*NSEC_PER_SEC)),dispatch_get_main_queue(),^{typeof(self) s=weak;if(!s)return;s.eventQueued=NO;s.lastEventWalk=Uptime();[s refresh];});
}
// After activation (until the bar is validated) and while held (while the walk
// finds an empty tree), check again at 0, 100, 250 and 500 ms and then every
// 250 ms, for at most the hold bound, instead of once a second. A hold entered
// during an activation chain keeps the activation rule (TIOHomeTabQuickContinues).
- (void)quickStart:(BOOL)now fromActivation:(BOOL)fromActivation{self.quickFromActivation=fromActivation||(self.quickFromActivation&&Uptime()<self.quickUntil);self.quickUntil=Uptime()+TIOHomeTabHoldSeconds;NSUInteger generation=++self.quickGeneration;if(now)[self refresh];[self quickNext:0 generation:generation];}
- (void)quickNext:(NSUInteger)step generation:(NSUInteger)generation{
    if(generation!=self.quickGeneration||!TIOHomeTabQuickContinues(self.quickFromActivation,self.walkedEmpty,self.presentation)||!AppActive()||Uptime()>=self.quickUntil)return;
    double delay=step==0?0.1:step==1?0.15:0.25;__weak typeof(self) weak=self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay*NSEC_PER_SEC)),dispatch_get_main_queue(),^{typeof(self) s=weak;if(!s||generation!=s.quickGeneration)return;[s refresh];[s quickNext:step+1 generation:generation];});
}
// ensureSemanticsEnabled: once for each engine; once on every activation,
// whatever the count from before the app left says; and while the walk just
// found an empty tree, at most every 0.5 s and ten times per foreground. A
// request is answered a frame or more later, so a later walk sees it.
- (void)askSemantics:(UIViewController *)flutter always:(BOOL)always emptyTree:(BOOL)empty{
    @try{if(![flutter respondsToSelector:NSSelectorFromString(@"engine")])return;id engine=((id(*)(id,SEL))objc_msgSend)(flutter,NSSelectorFromString(@"engine"));SEL ensure=NSSelectorFromString(@"ensureSemanticsEnabled");NSTimeInterval now=Uptime();
        if(!engine||![engine respondsToSelector:ensure])return;
        BOOL retry=empty&&self.ensureAttempts<10&&now-self.lastEnsure>=0.5;
        if(!always&&!retry&&[self.engines containsObject:engine])return;
        [self.engines addObject:engine];self.lastEnsure=now;self.ensureAttempts++;((void(*)(id,SEL))objc_msgSend)(engine,ensure);}@catch(NSException *e){}
}
- (void)active{self.ensureAttempts=0;self.lastEnsure=0;[self.timer invalidate];__weak typeof(self) weak=self;self.timer=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *t){[weak refresh];}];
    // Switched off: the host's Semantics tree is not asked for and nothing is walked; the timer still places the floating button.
    if(!self.trayOn){[self refresh];return;}
    [self askSemantics:FlutterRoot(HomeWindow().rootViewController) always:YES emptyTree:NO];[self quickStart:YES fromActivation:YES];}
// The switch changed in Settings: it applies at once. Turned on, the bar comes back through the usual activation walk.
- (void)trayChanged{BOOL on=TIOHomeTabTrayEnabled();if(on==self.trayOn)return;self.trayOn=on;if(on&&AppActive())[self active];else [self refresh];}
// Control Center, a banner, a permission alert or the app switcher: keep the
// bar exactly as it is. Only the timer stops, and a waiting tap is dropped.
- (void)inactive{[self.timer invalidate];self.timer=nil;self.pendingSlot=NSNotFound;self.quickGeneration++;self.quickFromActivation=NO;}
- (void)keyboard:(NSNotification *)n{CGRect r=[n.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];UIWindow *w=HomeWindow();CGRect local=[w convertRect:r fromWindow:nil];self.keyboardVisible=w&&CGRectIntersectsRect(local,w.bounds)&&local.size.height>80;[self refresh];}
- (void)hide:(NSString *)state fallback:(BOOL)fallback{self.presentation=TIOHomeTabHidden;self.state=state;self.bar.hidden=YES;if(!self.trayOn)[self dropBar];self.fallback.hidden=!fallback;[self writeStatus];}
// Switched off: nothing of the tray stays in the window. makeBar builds it again once the switch is turned on.
- (void)dropBar{[self.bar removeFromSuperview];self.bar=nil;self.glass=nil;self.glassSheen=nil;self.selection=nil;self.buttons=nil;self.badge=nil;self.appearanceKey=nil;}
- (void)makeBar:(UIWindow *)w{
    if(!self.bar){self.bar=[UIView new];self.bar.accessibilityIdentifier=@"turboio-official-home-tabs";self.bar.layer.cornerRadius=29;self.bar.layer.cornerCurve=kCACornerCurveContinuous;self.bar.backgroundColor=UIColor.clearColor;
        // Frost the Flutter capsule underneath rather than making the entire
        // bar translucent (which would also fade the labels and touch targets).
        self.glass=[[UIVisualEffectView alloc]initWithEffect:nil];self.glass.userInteractionEnabled=NO;self.glass.accessibilityIdentifier=@"turboio-home-glass";self.glass.layer.cornerRadius=29;self.glass.layer.cornerCurve=kCACornerCurveContinuous;self.glass.clipsToBounds=YES;[self.bar addSubview:self.glass];
        self.glassSheen=[CAGradientLayer layer];self.glassSheen.startPoint=CGPointMake(0.2,0);self.glassSheen.endPoint=CGPointMake(0.8,1);[self.glass.contentView.layer addSublayer:self.glassSheen];
        self.selection=[UIView new];self.selection.layer.cornerRadius=24;self.selection.layer.cornerCurve=kCACornerCurveContinuous;self.selection.userInteractionEnabled=NO;[self.bar addSubview:self.selection];
        NSArray *names=@[@"RayNeo",/*i18n:keep*/@"眼镜",/*i18n:keep*/@"记忆",/*i18n:keep*/@"发现",TIOText(@"hub.title")],*icons=@[@"sparkles",@"eyeglasses",@"atom",@"safari",@"bolt.horizontal.circle"];
        NSMutableArray *buttons=[NSMutableArray new];for(NSUInteger i=0;i<5;i++){UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];UIButtonConfiguration *c=UIButtonConfiguration.plainButtonConfiguration;c.title=names[i];c.image=[UIImage systemImageNamed:icons[i] withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:21 weight:UIImageSymbolWeightRegular]];c.imagePlacement=NSDirectionalRectEdgeTop;c.imagePadding=3;c.contentInsets=NSDirectionalEdgeInsetsMake(5,0,4,0);c.titleTextAttributesTransformer=^NSDictionary *(NSDictionary *input){NSMutableDictionary *a=[input mutableCopy];a[NSFontAttributeName]=[UIFont systemFontOfSize:10.5 weight:UIFontWeightMedium];return a;};b.configuration=c;b.tag=i;b.accessibilityLabel=names[i];b.accessibilityIdentifier=[@"home-tab-" stringByAppendingString:i==4?@"TurboIO"/*i18n:keep*/:names[i]];[b addTarget:self action:@selector(tap:) forControlEvents:UIControlEventTouchUpInside];[self.bar addSubview:b];[buttons addObject:b];}self.buttons=buttons;
        // The trip badge sits on the bar's top edge over the TurboIO icon. It is only drawn: the button's label says it.
        self.badge=[UILabel new];self.badge.font=[UIFont monospacedDigitSystemFontOfSize:10 weight:UIFontWeightSemibold];self.badge.textAlignment=NSTextAlignmentCenter;self.badge.layer.cornerRadius=8;self.badge.layer.masksToBounds=YES;self.badge.userInteractionEnabled=NO;self.badge.isAccessibilityElement=NO;self.badge.accessibilityIdentifier=@"home-tab-trip-badge";self.badge.hidden=YES;[self.bar addSubview:self.badge];
    }if(self.bar.superview!=w)[w addSubview:self.bar];[w bringSubviewToFront:self.bar];
}
- (void)styleGlass:(BOOL)dark{
    BOOL reduced=UIAccessibilityIsReduceTransparencyEnabled(),contrast=UIAccessibilityDarkerSystemColorsEnabled();
    NSString *key=[NSString stringWithFormat:@"%d-%d-%d",dark,reduced,contrast];
    if(![self.appearanceKey isEqual:key]){
        self.appearanceKey=key;
        self.glass.effect=reduced?nil:[UIBlurEffect effectWithStyle:dark?UIBlurEffectStyleSystemMaterialDark:UIBlurEffectStyleSystemMaterialLight];
        self.glass.contentView.backgroundColor=reduced?(dark?[UIColor colorWithWhite:0.12 alpha:1]:[UIColor colorWithWhite:0.94 alpha:1]):UIColor.clearColor;
        self.glassSheen.hidden=reduced;
        self.glassSheen.colors=dark?@[(id)[UIColor colorWithWhite:1 alpha:0.13].CGColor,(id)[UIColor colorWithWhite:1 alpha:0.02].CGColor,(id)[UIColor colorWithRed:0 green:0.3 blue:0.23 alpha:0.12].CGColor]:@[(id)[UIColor colorWithWhite:1 alpha:0.48].CGColor,(id)[UIColor colorWithWhite:1 alpha:0.08].CGColor,(id)[UIColor colorWithRed:0.7 green:0.91 blue:0.83 alpha:0.16].CGColor];
        self.glass.layer.borderWidth=contrast?1.2:0.75;self.glass.layer.borderColor=(dark?[UIColor colorWithWhite:1 alpha:0.24]:[UIColor colorWithWhite:1 alpha:0.9]).CGColor;
        self.bar.layer.shadowColor=UIColor.blackColor.CGColor;self.bar.layer.shadowOpacity=dark?0.26:0.10;self.bar.layer.shadowRadius=14;self.bar.layer.shadowOffset=CGSizeMake(0,5);
        self.selection.backgroundColor=dark?[UIColor colorWithRed:0.2 green:0.9 blue:0.68 alpha:0.18]:[UIColor colorWithRed:0.12 green:0.68 blue:0.5 alpha:0.12];
        self.selection.layer.borderWidth=0.6;self.selection.layer.borderColor=(dark?[UIColor colorWithRed:0.5 green:1 blue:0.8 alpha:0.25]:[UIColor colorWithRed:0.12 green:0.6 blue:0.44 alpha:0.15]).CGColor;
        // The badge in the design system's accent fill, for the bar's appearance rather than the window's.
        uint32_t fill=TIODesignColorRGB(TIODesignColorAccentFill,dark),ink=TIODesignColorRGB(TIODesignColorOnAccent,dark);
        self.badge.backgroundColor=[UIColor colorWithRed:(fill>>16&255)/255.0 green:(fill>>8&255)/255.0 blue:(fill&255)/255.0 alpha:1];self.badge.textColor=[UIColor colorWithRed:(ink>>16&255)/255.0 green:(ink>>8&255)/255.0 blue:(ink&255)/255.0 alpha:1];
    }
    self.glass.frame=self.bar.bounds;
    [CATransaction begin];[CATransaction setDisableActions:YES];self.glassSheen.frame=self.bar.bounds;self.bar.layer.shadowPath=[UIBezierPath bezierPathWithRoundedRect:self.bar.bounds cornerRadius:29].CGPath;[CATransaction commit];
}
// One walk of the host's accessibility tree: sets the Semantics count and the
// status rows, and returns the validated layout (with its live targets) or nil.
- (NSDictionary *)walk:(UIViewController *)flutter window:(UIWindow *)w{
    NSMutableArray *hits=[NSMutableArray new];NSUInteger count=0;NSHashTable *walked=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];Walk(flutter.view,w,hits,walked,0,&count,0);self.treeCount=count;
    // Native decoration is not proof that Flutter has published semantics.
    // Keep the existing bounded cold-start retry even with a richer view tree.
    self.semanticsCount=0;for(id node in walked)if([NSStringFromClass([node class]) containsString:@"Semantics"])self.semanticsCount++;
    // Some Flutter containers enumerate labels separately. Resolve the public
    // container chain too; never infer ownership merely from matching frames.
    NSMapTable *byObject=[NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality valueOptions:NSPointerFunctionsStrongMemory];
    for(NSDictionary *hit in hits)[byObject setObject:hit forKey:hit[@"object"]];
    NSMutableArray *resolved=[NSMutableArray new];
    for(NSDictionary *hit in hits){NSMutableDictionary *row=[hit mutableCopy];id owner=hit[@"object"];NSHashTable *seen=[NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
        @try{for(NSUInteger depth=0;depth<32;depth++){
            if(![owner respondsToSelector:@selector(accessibilityContainer)])break;owner=[owner accessibilityContainer];
            if(!owner||[seen containsObject:owner]||owner==hit[@"object"])break;[seen addObject:owner];
            NSDictionary *parent=[byObject objectForKey:owner];if(parent){row[@"tabAncestor"]=parent[@"node"];break;}
        }}@catch(NSException *e){}
        [resolved addObject:row];
    }
    hits=resolved;NSArray *candidates=TIOHomeTabCandidates(hits);NSMutableArray *clean=[NSMutableArray new];
    for(NSDictionary *hit in hits){NSMutableDictionary *row=[hit mutableCopy];[row removeObjectForKey:@"object"];[clean addObject:row];}self.items=clean;
    return TIOHomeTabLayout(candidates,w.bounds.size.width,w.bounds.size.height,w.safeAreaInsets.bottom);
}
// The bar in the window: four titles with their selection marks and TurboIO, in the frame given, and the trip badge.
- (void)drawIn:(UIWindow *)w frame:(NSDictionary *)frame names:(NSArray<NSString *> *)names marks:(const BOOL *)marks dark:(BOOL)dark{
    [self makeBar:w];self.bar.frame=CGRectMake([frame[@"x"] doubleValue],[frame[@"y"] doubleValue],[frame[@"width"] doubleValue],[frame[@"height"] doubleValue]);
    self.bar.hidden=NO;self.fallback.hidden=YES;
    for(NSUInteger i=0;i<4;i++){
        UIButton *button=self.buttons[i];NSString *name=names[i];
        if(![button.configuration.title isEqual:name]){UIButtonConfiguration *config=[button.configuration copy];config.title=name;button.configuration=config;}
        button.accessibilityLabel=name;button.accessibilityIdentifier=[@"home-tab-" stringByAppendingString:name];
    }
    [self styleGlass:dark];
    CGFloat width=self.bar.bounds.size.width/5;self.selection.hidden=YES;
    for(NSUInteger i=0;i<5;i++){UIButton *button=self.buttons[i];button.frame=CGRectMake(i*width,0,width,58);BOOL selected=i<4&&marks[i];button.accessibilityTraits=UIAccessibilityTraitButton|(selected?UIAccessibilityTraitSelected:0);button.tintColor=selected?(dark?[UIColor colorWithRed:0.48 green:1 blue:0.78 alpha:1]:[UIColor colorWithRed:0 green:0.39 blue:0.29 alpha:1]):(dark?[UIColor colorWithWhite:0.88 alpha:1]:[UIColor colorWithWhite:0.25 alpha:1]);if(selected){self.selection.hidden=NO;self.selection.frame=CGRectMake(i*width+3,5,width-6,48);}}
    [self drawBadge];
}
// The service's notice (NavigationNotice.h): a trip started, ended, or its numbers changed (at most once a second).
- (void)navigationNotice:(NSNotification *)n{NSInteger minutes=-1;BOOL arrived=NO;self.tripRunning=TIOHomeTabTripFromNotice(n.userInfo,&minutes,&arrived);self.tripMinutes=minutes;self.tripArrived=arrived;[self applyBadge];}
// A badge appears, says Arrived and goes away at once; a new number waits until the shown one is a minute old (TIOHomeTabBadgeDue).
- (void)applyBadge{
    BOOL arrived=self.tripRunning&&self.tripArrived;NSString *wanted=self.tripRunning?TIOHomeTabTripBadge(self.tripMinutes,arrived):nil;NSTimeInterval now=Uptime();
    if(TIOHomeTabBadgeDue(self.badgeShown,wanted,arrived,self.badgeShownAt,now)){self.badgeShown=wanted;self.badgeShownAt=now;self.badgeMinutes=wanted?self.tripMinutes:-1;self.badgeArrived=wanted&&arrived;}
    else if(wanted&&![wanted isEqual:self.badgeShown]&&!self.badgeQueued){
        self.badgeQueued=YES;__weak typeof(self) weak=self;double wait=fmax(0.05,self.badgeShownAt+TIOHomeTabBadgeSeconds-now);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(wait*NSEC_PER_SEC)),dispatch_get_main_queue(),^{typeof(self) s=weak;if(!s)return;s.badgeQueued=NO;[s applyBadge];});
    }
    [self drawBadge];
}
- (void)drawBadge{
    UIButton *turbo=self.buttons.lastObject;if(!self.badge||!turbo)return;
    turbo.accessibilityLabel=TIOHomeTabTurboLabel(self.tripRunning,self.badgeShown&&self.badgeArrived,self.badgeShown?self.badgeMinutes:-1);
    self.badge.text=self.badgeShown;self.badge.hidden=!self.badgeShown.length;if(self.badge.hidden)return;
    CGFloat w=ceil([self.badgeShown sizeWithAttributes:@{NSFontAttributeName:self.badge.font}].width)+12,h=16;CGRect b=turbo.frame;
    self.badge.frame=CGRectMake(round(CGRectGetMidX(b)-w/2),-h/2,w,h);[self.bar bringSubviewToFront:self.badge];
}
// Show, hold or hide (TIOHomeTabDecide). Held draws the last validated
// titles and selection in the frame for this window, with no host targets.
- (void)refresh{
    UIWindow *w=HomeWindow();UIViewController *root=w.rootViewController,*flutter=FlutterRoot(root);NSTimeInterval now=Uptime();
    double W=w.bounds.size.width,H=w.bounds.size.height,inset=w.safeAreaInsets.bottom;
    TIOHomeTabInputs in={.trayOn=self.trayOn,.enabled=self.enabled,.active=AppActive(),.presented=root.presentedViewController!=nil,.keyboard=self.keyboardVisible,.voiceOver=UIAccessibilityIsVoiceOverRunning(),.flutterRoot=flutter!=nil,.coldStart=!self.sawTree&&!self.everHeld,.previous=self.presentation,.heldSeconds=now-self.heldSince};
    if(in.active&&!w){self.stateKey=@"no-window";[self hide:TIOText(@"应用不在前台") fallback:NO];return;}
    NSDictionary *layout=nil;NSArray<NSString *> *heldTitles=nil;self.walkedEmpty=NO;
    // Walk only while every ordinary show condition holds; never while the app is not active or the tray is switched off.
    if(in.trayOn&&in.active&&in.enabled&&!in.presented&&!in.keyboard&&!in.voiceOver&&in.flutterRoot){
        [self askSemantics:flutter always:NO emptyTree:NO];layout=[self walk:flutter window:w];heldTitles=TIOHomeTabStoredTitles(self.lastLayout,W,H,inset);
        in.semanticsNodes=self.semanticsCount;in.freshLayout=layout!=nil;in.lastLayout=heldTitles!=nil;
        // Ask again only after a walk found the tree empty, so a later walk sees the answer.
        if(self.semanticsCount)self.sawTree=YES;else{self.walkedEmpty=YES;[self askSemantics:flutter always:NO emptyTree:YES];}
    }
    TIOHomeTabDecision d=TIOHomeTabDecide(in);if(d.frozen)return;
    self.stateKey=@(d.state);
    if(d.presentation==TIOHomeTabHidden){self.pendingSlot=NSNotFound;[self hide:StateText(d.state) fallback:d.fallback];return;}
    BOOL validated=d.presentation==TIOHomeTabValidated,entering=!validated&&self.presentation!=TIOHomeTabHeld;
    if(entering){self.heldSince=now;self.everHeld=YES;}
    self.presentation=d.presentation;
    NSDictionary *frame=validated?layout:TIOHomeTabFrame(W,H,inset);NSArray<NSString *> *names=validated?[layout[@"items"] valueForKey:@"name"]:heldTitles;
    BOOL marks[4];NSUInteger selectedSlot=NSNotFound;
    for(NSUInteger i=0;i<4;i++){marks[i]=validated?[layout[@"items"][i][@"selected"] boolValue]:i==self.lastSelected;if(marks[i]&&selectedSlot==NSNotFound)selectedSlot=i;}
    self.state=StateText(d.state);
    [self drawIn:w frame:frame names:names marks:marks dark:flutter.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark];
    // Remember what was validated; the store is written only when it changes.
    if(validated){self.lastSelected=selectedSlot;NSDictionary *stored=TIOHomeTabStoredLayout(layout,W,H,inset);if(stored&&![stored isEqual:self.lastLayout]){self.lastLayout=stored;[LayoutStore() setObject:stored forKey:LayoutKey];}}
    [self writeStatus];
    if(entering)[self quickStart:NO fromActivation:NO];
    // A waiting tap reaches the host only through a target this pass's own
    // walk found and validated; never from a stored target.
    TIOHomeTabTapAction tap=TIOHomeTabPendingTap(self.pendingSlot,self.pendingAt,now,d.presentation);
    if(tap==TIOHomeTabTapDrop)self.pendingSlot=NSNotFound;
    else if(tap==TIOHomeTabTapDeliver){NSUInteger slot=self.pendingSlot;self.pendingSlot=NSNotFound;[self activate:layout[@"items"][slot][@"object"]];}
}
- (void)tap:(UIButton *)button{
    NSUInteger index=button.tag;
    // TurboIO opens at once, from a held bar as from a validated one.
    if(index==4){if(self.bar.hidden)return;self.bar.hidden=YES;if(self.openResearch)self.openResearch();return;}
    if(index>=4)return;
    // A host tab: remember the tap and walk now. A walk that validates the bar
    // delivers it, now or (while held) within 2 s; otherwise it is dropped.
    self.pendingSlot=index;self.pendingAt=Uptime();[self refresh];
}
- (void)activate:(id)target{
    BOOL result=NO;@try{result=[target accessibilityActivate];}@catch(NSException *e){}
    // Off until the app restarts; the stored switch is left as it is.
    if(!result){self.enabled=NO;self.stateKey=@"off";[self hide:TIOText(@"官方点击未确认，已恢复官方底栏") fallback:YES];return;}self.activations++;[self schedule];
}
- (NSDictionary *)status{return @{@"revision":@"home-tabs-v9-switch",@"trayOn":@(self.trayOn),@"presentation":TIOHomeTabPresentationName(self.presentation),@"stateKey":self.stateKey?:@"",@"appearance":self.appearanceKey?:@"",@"ensureAttempts":@(self.ensureAttempts),@"state":self.state?:@"",@"visible":@(self.bar&&!self.bar.hidden),@"treeNodes":@(self.treeCount),@"tabs":self.items?:@[],@"activations":@(self.activations),@"implementation":@"native accessibility navigation adapter"};}
- (void)writeStatus{NSData *data=[NSJSONSerialization dataWithJSONObject:[self status] options:NSJSONWritingSortedKeys error:nil];NSString *signature=[[NSString alloc]initWithData:data encoding:NSUTF8StringEncoding];if(!signature||[signature isEqual:self.lastWritten])return;self.lastWritten=signature;NSString *path=[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/HomeTabs-status.json"];[NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:nil];[data writeToFile:path options:NSDataWritingAtomic error:nil];[NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:path error:nil];}
@end
void TIOStartHomeTabBridge(UIButton *fallback,void (^openResearch)(void)){
    if(Bridge){Bridge.fallback=fallback;[Bridge refresh];return;}Bridge=[TIOHomeTabBridge new];Bridge.fallback=fallback;Bridge.openResearch=openResearch;
    // Flutter's constant names its notification ...Notification, but the name
    // actually posted (the constant's value, in the pinned Flutter image) is
    // the one below; tests/host_selectors.py checks it.
    NSNotificationCenter *n=NSNotificationCenter.defaultCenter;[n addObserver:Bridge selector:@selector(semanticsUpdated) name:@"FlutterSemanticsUpdate" object:nil];[n addObserver:Bridge selector:@selector(active) name:UIApplicationDidBecomeActiveNotification object:nil];[n addObserver:Bridge selector:@selector(inactive) name:UIApplicationWillResignActiveNotification object:nil];[n addObserver:Bridge selector:@selector(keyboard:) name:UIKeyboardWillChangeFrameNotification object:nil];[n addObserver:Bridge selector:@selector(refresh) name:@"TIOResearchClosed" object:nil];
    // The trip badge reads the navigation service's notice by name; the service itself is not linked here.
    [n addObserver:Bridge selector:@selector(navigationNotice:) name:TIONavigationNoticeName object:nil];[Bridge active];
}
NSDictionary *TIOHomeTabBridgeStatus(void){return Bridge?[Bridge status]:@{@"state":TIOText(@"尚未初始化")};}
void TIOHomeTabSetTrayEnabled(BOOL on){[LayoutStore() setBool:on forKey:TrayKey];[Bridge trayChanged];}
#if TIO_UI_PREVIEW
// The preview has no host tab bar to validate: it draws the bar with the titles it is given, the first one selected, as
// the bar would be held, and the badge for the trip a navigation notice with this userInfo gives (nil: no trip).
void TIOPreviewHomeTabBar(UIWindow *window,NSArray<NSString *> *names,NSDictionary *notice){
    static TIOHomeTabBridge *preview;preview=[TIOHomeTabBridge new];
    NSDictionary *frame=TIOHomeTabFrame(window.bounds.size.width,window.bounds.size.height,window.safeAreaInsets.bottom);if(!frame||names.count!=4)return;
    BOOL marks[4]={YES,NO,NO,NO};[preview navigationNotice:[NSNotification notificationWithName:TIONavigationNoticeName object:nil userInfo:notice]];
    [preview drawIn:window frame:frame names:names marks:marks dark:window.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark];
}
#endif
