#import "HomeTabLayout.h"
#import "NavigationNotice.h"
#import "TIOLanguage.h"
#include <math.h>
static NSArray<NSArray<NSString *> *> *TabNamesBySlot(void){
    return @[@[@"RayNeo"],@[/*i18n:keep*/@"眼镜",@"Glasses",/*i18n:keep*/@"眼鏡"],@[/*i18n:keep*/@"记忆",/*i18n:keep*/@"回忆",@"Memory",/*i18n:keep*/@"記憶",/*i18n:keep*/@"回憶"],@[/*i18n:keep*/@"发现",/*i18n:keep*/@"探索",@"Discover",/*i18n:keep*/@"發現"]];
}
NSString *TIOHomeTabName(NSString *label){
    if(![label isKindOfClass:NSString.class]||label.length>100)return nil;
    NSString *s=[label stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    for(NSString *name in @[@"RayNeo",/*i18n:keep*/@"眼镜",@"Glasses",/*i18n:keep*/@"眼鏡",/*i18n:keep*/@"记忆",/*i18n:keep*/@"回忆",@"Memory",/*i18n:keep*/@"記憶",/*i18n:keep*/@"回憶",/*i18n:keep*/@"发现",/*i18n:keep*/@"探索",@"Discover",/*i18n:keep*/@"發現"]){
        if([s isEqual:name])return name;
        for(NSString *separator in @[@"\n",@",",/*i18n:keep*/@"，"]){if([s hasPrefix:[name stringByAppendingString:separator]])return name;}
    }return nil;
}
NSArray<NSDictionary *> *TIOHomeTabCandidates(NSArray<NSDictionary *> *hits){
    NSMutableArray *result=[NSMutableArray new];
    for(NSArray *aliases in TabNamesBySlot()){
        NSMutableArray *roots=[NSMutableArray new];
        for(NSDictionary *hit in hits){
            if(![aliases containsObject:hit[@"name"]]||![hit[@"actionable"] boolValue])continue;
            // Real Air semantics flattens both full 50-pt tab buttons and
            // 11.5-pt text labels, with no exposed ownership relation. Admit
            // only full touch-sized targets; no coordinate tap or inferred
            // parent relationship. Complete layout validation still follows.
            double height=[hit[@"height"] doubleValue],width=[hit[@"width"] doubleValue];
            if(!isfinite(height)||!isfinite(width)||height<40||height>80||width<44)continue;
            BOOL child=NO;
            for(NSDictionary *parent in hits){
                if([hit[@"tabAncestor"] unsignedIntegerValue]>0&&[hit[@"tabAncestor"] isEqual:parent[@"node"]]&&[parent[@"name"] isEqual:hit[@"name"]]&&[parent[@"actionable"] boolValue]){child=YES;break;}
            }
            if(!child)[roots addObject:hit];
        }
        if(roots.count==1)[result addObject:roots.firstObject];
    }
    return result;
}
// Only the complete allowed official layouts, not arbitrary aliases mixed across pages.
static BOOL OfficialTitles(NSArray *names){
    for(NSArray *set in @[@[@"RayNeo",/*i18n:keep*/@"眼镜",/*i18n:keep*/@"记忆",/*i18n:keep*/@"发现"],
                          @[@"RayNeo",/*i18n:keep*/@"眼镜",/*i18n:keep*/@"回忆",/*i18n:keep*/@"探索"],
                          @[@"RayNeo",@"Glasses",@"Memory",@"Discover"],
                          @[@"RayNeo",/*i18n:keep*/@"眼鏡",/*i18n:keep*/@"記憶",/*i18n:keep*/@"發現"],
                          @[@"RayNeo",/*i18n:keep*/@"眼鏡",/*i18n:keep*/@"回憶",/*i18n:keep*/@"探索"]])if([names isEqual:set])return YES;
    return NO;
}
static BOOL PortraitWindow(double w,double h,double inset){return isfinite(w)&&isfinite(h)&&isfinite(inset)&&w>=300&&h>=480&&w<h&&inset>=0&&inset<=80;}
// Matches the observed official capsule, leaving its page/assistant above
// untouched. Never resize Flutter's rendering surface or intercept it.
NSDictionary *TIOHomeTabFrame(double w,double h,double inset){
    if(!PortraitWindow(w,h,inset))return nil;
    return @{@"x":@24,@"y":@(h-inset-64),@"width":@(w-48),@"height":@58};
}
NSDictionary *TIOHomeTabLayout(NSArray<NSDictionary *> *nodes,double w,double h,double inset){
    if(!PortraitWindow(w,h,inset)||nodes.count!=4)return nil;
    NSArray *sorted=[nodes sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [a[@"x"] compare:b[@"x"]];}];
    NSArray *names=[sorted valueForKey:@"name"];
    // Retain the actual label for the native button title.
    if(!OfficialTitles(names))return nil;
    double previous=-1,minY=INFINITY,maxY=-INFINITY;
    for(NSUInteger i=0;i<4;i++){
        NSDictionary *n=sorted[i];double x=[n[@"x"] doubleValue],y=[n[@"y"] doubleValue],nw=[n[@"width"] doubleValue],nh=[n[@"height"] doubleValue];
        if(![n[@"name"] isEqual:names[i]]||!isfinite(x)||!isfinite(y)||!isfinite(nw)||!isfinite(nh)||x<0||nw<8||nw>w/2||nh<5||nh>105||x+nw>w+2||y<h-inset-115||y+nh>h-inset+14||![n[@"actionable"] boolValue])return nil;
        double center=x+nw/2;if(i&&center-previous<w*0.12)return nil;previous=center;minY=fmin(minY,y+nh/2);maxY=fmax(maxY,y+nh/2);
    }
    if(maxY-minY>24)return nil;
    NSMutableDictionary *layout=[TIOHomeTabFrame(w,h,inset) mutableCopy];layout[@"items"]=sorted;return layout;
}
const double TIOHomeTabHoldSeconds=5,TIOHomeTabTapSeconds=2;
NSString *TIOHomeTabPresentationName(TIOHomeTabPresentation p){return p==TIOHomeTabValidated?@"validated":p==TIOHomeTabHeld?@"held":@"hidden";}
static TIOHomeTabDecision Decision(TIOHomeTabPresentation p,BOOL fallback,const char *state){return (TIOHomeTabDecision){.presentation=p,.fallback=fallback,.frozen=NO,.state=state};}
TIOHomeTabDecision TIOHomeTabDecide(TIOHomeTabInputs in){
    // Switched off in Settings: no bar in any state, not even a frozen one. The floating button follows the covered rule.
    if(!in.trayOn)return Decision(TIOHomeTabHidden,!(in.presented||in.keyboard),"tray-off");
    // Control Center, a banner, a permission alert or the app switcher only
    // take active state away: the bar keeps what it had, nothing is walked.
    if(!in.active)return (TIOHomeTabDecision){.presentation=in.previous,.fallback=NO,.frozen=YES,.state="inactive"};
    // Every other reason to hide applies at once, held or not.
    if(!in.enabled)return Decision(TIOHomeTabHidden,YES,"off");
    if(in.presented||in.keyboard)return Decision(TIOHomeTabHidden,NO,"covered");
    if(in.voiceOver)return Decision(TIOHomeTabHidden,YES,"voiceover");
    if(!in.flutterRoot)return Decision(TIOHomeTabHidden,YES,"not-flutter");
    // A published tree decides by itself: the four tabs, or no bar.
    if(in.freshLayout)return Decision(TIOHomeTabValidated,NO,"validated");
    if(in.semanticsNodes>0)return Decision(TIOHomeTabHidden,YES,"incomplete");
    // Empty tree: the host has not published it yet. Hold the last layout,
    // but only one that was showing (or, on a cold launch, the stored one),
    // and never for longer than the hold bound.
    if(!in.lastLayout)return Decision(TIOHomeTabHidden,YES,"incomplete");
    if(in.previous==TIOHomeTabHeld)return isfinite(in.heldSeconds)&&in.heldSeconds>=0&&in.heldSeconds<TIOHomeTabHoldSeconds?Decision(TIOHomeTabHeld,NO,"held"):Decision(TIOHomeTabHidden,YES,"held-expired");
    if(in.previous==TIOHomeTabValidated||(in.previous==TIOHomeTabHidden&&in.coldStart))return Decision(TIOHomeTabHeld,NO,"held");
    return Decision(TIOHomeTabHidden,YES,"incomplete");
}
BOOL TIOHomeTabQuickContinues(BOOL fromActivation,BOOL walkedEmpty,TIOHomeTabPresentation presentation){return fromActivation?presentation!=TIOHomeTabValidated:walkedEmpty;}
TIOHomeTabTapAction TIOHomeTabPendingTap(NSUInteger slot,double tappedAt,double now,TIOHomeTabPresentation presentation){
    if(slot==NSNotFound)return TIOHomeTabTapNone;
    double age=now-tappedAt;
    if(slot>3||!isfinite(age)||age<0||age>TIOHomeTabTapSeconds||presentation==TIOHomeTabHidden)return TIOHomeTabTapDrop;
    return presentation==TIOHomeTabValidated?TIOHomeTabTapDeliver:TIOHomeTabTapKeep;
}
static BOOL SameMeasure(id value,double expected){return [value isKindOfClass:NSNumber.class]&&isfinite([value doubleValue])&&fabs([value doubleValue]-expected)<0.5;}
NSDictionary *TIOHomeTabStoredLayout(NSDictionary *layout,double w,double h,double inset){
    if(![layout isKindOfClass:NSDictionary.class]||![layout[@"items"] isKindOfClass:NSArray.class]||!PortraitWindow(w,h,inset))return nil;
    NSArray *titles=[layout[@"items"] valueForKey:@"name"];if(!OfficialTitles(titles))return nil;
    return @{@"version":@1,@"width":@(w),@"height":@(h),@"inset":@(inset),@"titles":titles};
}
NSArray<NSString *> *TIOHomeTabStoredTitles(id stored,double w,double h,double inset){
    if(![stored isKindOfClass:NSDictionary.class]||!PortraitWindow(w,h,inset))return nil;
    NSDictionary *s=stored;NSArray *titles=s[@"titles"];
    if(![s[@"version"] isEqual:@1]||!SameMeasure(s[@"width"],w)||!SameMeasure(s[@"height"],h)||!SameMeasure(s[@"inset"],inset))return nil;
    if(![titles isKindOfClass:NSArray.class]||titles.count!=4)return nil;
    for(id title in titles)if(![title isKindOfClass:NSString.class])return nil;
    return OfficialTitles(titles)?titles:nil;
}
BOOL TIOHomeTabTripFromNotice(NSDictionary *info,NSInteger *minutes,BOOL *arrived){
    if(minutes)*minutes=-1;if(arrived)*arrived=NO;
    if(![info isKindOfClass:NSDictionary.class]||![info[TIONavigationNoticeRunning] isKindOfClass:NSNumber.class]||![info[TIONavigationNoticeRunning] boolValue])return NO;
    id a=info[TIONavigationNoticeArrived];if([a isKindOfClass:NSNumber.class]&&[a boolValue]){if(arrived)*arrived=YES;return YES;}
    // A trip under way has a minute or more left; 0 is never a time to show.
    id m=info[TIONavigationNoticeMinutesLeft];
    if(minutes&&[m isKindOfClass:NSNumber.class]&&isfinite([m doubleValue])&&[m doubleValue]>=1&&[m doubleValue]<100000)*minutes=[m integerValue];
    return YES;
}
// TIOText with a printf template: a plain wrapper keeps clang from treating the key as the format.
static NSString *FormatText(NSString *key){return TIOText(key);}
NSString *TIOHomeTabTripBadge(NSInteger m,BOOL arrived){
    if(arrived)return TIOText(@"tray.badge.arrived");
    if(m<1)return nil;
    return m<60?[NSString stringWithFormat:FormatText(@"tray.badge.minutes"),(long)m]:[NSString stringWithFormat:FormatText(@"tray.badge.hours"),lround(m/60.0)];
}
static NSString *SpokenTime(NSInteger m){
    NSString *(^unit)(long,NSString *,NSString *)=^NSString *(long n,NSString *one,NSString *many){return n==1?TIOText(one):[NSString stringWithFormat:FormatText(many),n];};
    if(m<60)return unit((long)m,@"tray.spoken.minute",@"tray.spoken.minutes");
    NSString *hours=unit((long)(m/60),@"tray.spoken.hour",@"tray.spoken.hours");
    return m%60?[NSString stringWithFormat:@"%@ %@",hours,unit((long)(m%60),@"tray.spoken.minute",@"tray.spoken.minutes")]:hours;
}
NSString *TIOHomeTabTurboLabel(BOOL navigating,BOOL arrived,NSInteger m){
    NSString *name=TIOText(@"hub.title");
    if(!navigating)return name;
    if(arrived)return [NSString stringWithFormat:FormatText(@"tray.label.arrived"),name];
    return m<1?[NSString stringWithFormat:FormatText(@"tray.label.navigating"),name]:[NSString stringWithFormat:FormatText(@"tray.label.trip"),name,SpokenTime(m)];
}
const double TIOHomeTabBadgeSeconds=60;
BOOL TIOHomeTabBadgeDue(NSString *shown,NSString *wanted,BOOL arrived,double shownAt,double now){
    if(shown==wanted||[shown isEqual:wanted])return NO;
    if(!shown||!wanted||arrived)return YES;
    double age=now-shownAt;return !isfinite(age)||age<0||age>=TIOHomeTabBadgeSeconds;
}

NSUInteger TIOEntryHostIndex(const TIOEntryWindowInfo *windows,NSUInteger count){
    if(!windows)return NSNotFound;
    // A usable host window is shown, has an area, sits at the normal level and is not ours. The REC pill (level alert+100,
    // 64 x 18) fails on both counts even if it were key, so the button never lands in it.
    #define USABLE(w) (!(w).ours&&!(w).hidden&&fabs((w).level)<0.5&&isfinite((w).width)&&isfinite((w).height)&&(w).width>0&&(w).height>0)
    for(NSUInteger i=0;i<count;i++)if(windows[i].key&&USABLE(windows[i]))return i;
    NSUInteger best=NSNotFound;double area=0;
    for(NSUInteger i=0;i<count;i++)if(USABLE(windows[i])&&windows[i].width*windows[i].height>area){area=windows[i].width*windows[i].height;best=i;}
    #undef USABLE
    return best;
}
const char *TIOEntryState(TIOEntryInputs inputs){
    if(!inputs.hostFound)return "no-host";
    if(inputs.hubOpen)return "hub-open";
    if(inputs.presented)return "presented";
    return "shown";
}
TIOEntryRect TIOEntryFrame(double hostWidth,double safeTop,double hit){
    return (TIOEntryRect){hostWidth-70,safeTop+80,58,hit};
}
