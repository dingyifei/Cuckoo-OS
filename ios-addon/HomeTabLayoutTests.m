#import "HomeTabLayout.h"
#import "TIOLanguage.h"
#include <assert.h>
#include <math.h>
#include <string.h>
int main(void){@autoreleasepool{
    NSMutableArray *nodes=[NSMutableArray new];NSArray *names=@[@"RayNeo",@"眼镜",@"记忆",@"发现"];
    for(int i=0;i<4;i++)[nodes addObject:@{@"name":names[i],@"x":@(24+i*93),@"y":@814,@"width":@93,@"height":@58,@"actionable":@YES}];
    assert(TIOHomeTabLayout(nodes,420,912,34));assert(!TIOHomeTabLayout([nodes subarrayWithRange:NSMakeRange(0,3)],420,912,34));
    assert(!TIOHomeTabLayout(nodes,912,420,34));assert(!TIOHomeTabLayout(nodes,420,912,NAN));
    NSArray *good=[nodes copy];NSMutableDictionary *bad=[nodes[2] mutableCopy];bad[@"name"]=@"删除";nodes[2]=bad;assert(!TIOHomeTabLayout(nodes,420,912,34));
    nodes=[good mutableCopy];bad=[nodes[2] mutableCopy];bad[@"y"]=@400;nodes[2]=bad;assert(!TIOHomeTabLayout(nodes,420,912,34));
    nodes=[good mutableCopy];bad=[nodes[2] mutableCopy];bad[@"actionable"]=@NO;nodes[2]=bad;assert(!TIOHomeTabLayout(nodes,420,912,34));
    assert([TIOHomeTabName(@"RayNeo\n标签页，第1项，共4项") isEqual:@"RayNeo"]);assert(!TIOHomeTabName(@"与 RayNeo AI 对话"));assert(!TIOHomeTabName(@"发现新东西"));
    assert([TIOHomeTabName(@"回忆\n标签页，第3项，共4项") isEqual:@"回忆"]);
    assert([TIOHomeTabName(@"探索，标签页") isEqual:@"探索"]);
    assert(!TIOHomeTabName(@"探索新功能"));assert(!TIOHomeTabName(@"回忆录"));
    NSMutableArray *newTabs=[NSMutableArray new];
    NSArray *newNames=@[@"RayNeo",@"眼镜",@"回忆",@"探索"];
    for(NSUInteger i=0;i<4;i++){NSMutableDictionary *row=[good[i] mutableCopy];row[@"name"]=newNames[i];[newTabs addObject:row];}
    NSDictionary *newLayout=TIOHomeTabLayout(TIOHomeTabCandidates(newTabs),420,912,34);
    assert(newLayout);assert([[newLayout[@"items"] valueForKey:@"name"] isEqual:newNames]);
    NSMutableArray *mixed=[newTabs mutableCopy];mixed[3]=good[3];assert(!TIOHomeTabLayout(mixed,420,912,34));
    NSMutableArray *ambiguous=[newTabs mutableCopy];[ambiguous addObject:good[2]];
    assert(TIOHomeTabCandidates(ambiguous).count==3);
    assert(!TIOHomeTabLayout(TIOHomeTabCandidates(ambiguous),420,912,34));
    [newTabs exchangeObjectAtIndex:2 withObjectAtIndex:3];assert(TIOHomeTabLayout(newTabs,420,912,34)); // enumeration order is irrelevant
    NSMutableDictionary *wrongSlot=[newTabs[2] mutableCopy];wrongSlot[@"x"]=@210;newTabs[2]=wrongSlot;
    assert(!TIOHomeTabLayout(newTabs,420,912,34));
    NSMutableArray *nested=[NSMutableArray new];
    for(int i=0;i<4;i++){
        NSMutableDictionary *parent=[good[i] mutableCopy];parent[@"node"]=@(i*2+1);parent[@"tabAncestor"]=@0;[nested addObject:parent];
        NSMutableDictionary *label=[parent mutableCopy];label[@"node"]=@(i*2+2);label[@"tabAncestor"]=parent[@"node"];label[@"height"]=@11.5;[nested addObject:label];
    }
    assert(TIOHomeTabCandidates(nested).count==4);assert(TIOHomeTabLayout(TIOHomeTabCandidates(nested),420,912,34));
    for(NSUInteger i=1;i<nested.count;i+=2){NSMutableDictionary *label=[nested[i] mutableCopy];label[@"tabAncestor"]=@0;nested[i]=label;}
    assert(TIOHomeTabCandidates(nested).count==4); // Actual Air: flattened small labels, no ownership exposed.
    NSMutableDictionary *unrelated=[nested[1] mutableCopy];unrelated[@"tabAncestor"]=@0;unrelated[@"height"]=@50;nested[1]=unrelated;assert(TIOHomeTabCandidates(nested).count==3);
    unrelated[@"tabAncestor"]=@3;assert(TIOHomeTabCandidates(nested).count==3); // A different tab is not a same-name ancestor.
    if(NSProcessInfo.processInfo.arguments.count>1){
        NSData *data=[NSData dataWithContentsOfFile:NSProcessInfo.processInfo.arguments[1]];
        NSDictionary *snapshot=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        NSArray *live=TIOHomeTabCandidates(snapshot[@"tabs"]);assert(live.count==4);
        assert(TIOHomeTabLayout(live,420,912,34));
        for(NSDictionary *row in live)assert([row[@"height"] doubleValue]==50);
        NSLog(@"PASS: real Air eight-node snapshot selects exactly four 50-pt targets");
    }
    NSArray *englishNames=@[@"RayNeo",@"Glasses",@"Memory",@"Discover"];
    NSMutableArray *englishTabs=[NSMutableArray new];
    for(NSUInteger i=0;i<4;i++){NSMutableDictionary *row=[good[i] mutableCopy];row[@"name"]=englishNames[i];[englishTabs addObject:row];}
    NSDictionary *englishLayout=TIOHomeTabLayout(englishTabs,420,912,34);
    assert(englishLayout);assert([[englishLayout[@"items"] valueForKey:@"name"] isEqual:englishNames]);
    NSMutableArray *mixedEnglish=[englishTabs mutableCopy];NSMutableDictionary *mixedMemory=[mixedEnglish[2] mutableCopy];mixedMemory[@"name"]=@"记忆";mixedEnglish[2]=mixedMemory;
    NSMutableDictionary *mixedDiscover=[mixedEnglish[3] mutableCopy];mixedDiscover[@"name"]=@"Discover";mixedEnglish[3]=mixedDiscover;assert(!TIOHomeTabLayout(mixedEnglish,420,912,34));
    NSMutableArray *unverified=[englishTabs mutableCopy];NSMutableDictionary *badMemory=[unverified[2] mutableCopy];badMemory[@"name"]=@"Memories";unverified[2]=badMemory;NSMutableDictionary *badDiscover=[unverified[3] mutableCopy];badDiscover[@"name"]=@"Explore";unverified[3]=badDiscover;assert(!TIOHomeTabLayout(unverified,420,912,34));
    assert([TIOHomeTabName(@"Glasses, Tab, 2 of 4") isEqual:@"Glasses"]);assert(!TIOHomeTabName(@"Discover more"));
    NSArray *hantNames=@[@"RayNeo",@"眼鏡",@"記憶",@"發現"];NSMutableArray *hant=[NSMutableArray new];
    for(NSUInteger i=0;i<4;i++){NSMutableDictionary *row=[good[i] mutableCopy];row[@"name"]=hantNames[i];[hant addObject:row];}
    assert(TIOHomeTabLayout(hant,420,912,34));
    NSLog(@"PASS: exact home-tab labels, geometry, complete four-item order, unknown/portrait/action guards");
    // The frame is a function of the window alone, and the validated layout uses it.
    NSDictionary *frame=TIOHomeTabFrame(420,912,34),*full=TIOHomeTabLayout(good,420,912,34);
    NSDictionary *expectedFrame=@{@"x":@24,@"y":@814,@"width":@372,@"height":@58};assert([frame isEqual:expectedFrame]);
    for(NSString *key in frame)assert([full[key] isEqual:frame[key]]);
    assert(!TIOHomeTabFrame(912,420,34)&&!TIOHomeTabFrame(420,912,NAN)&&!TIOHomeTabFrame(420,912,81)&&!TIOHomeTabFrame(299,912,34));
    // Decision table. Base: every show condition holds and a fresh walk validated the four tabs.
    TIOHomeTabInputs base={.trayOn=YES,.enabled=YES,.active=YES,.presented=NO,.keyboard=NO,.voiceOver=NO,.flutterRoot=YES,.semanticsNodes=12,.freshLayout=YES,.lastLayout=YES,.coldStart=NO,.previous=TIOHomeTabValidated,.heldSeconds=0};
    TIOHomeTabInputs in=base;TIOHomeTabDecision d=TIOHomeTabDecide(in);
    assert(d.presentation==TIOHomeTabValidated&&!d.fallback&&!d.frozen&&!strcmp(d.state,"validated"));
    for(NSInteger p=TIOHomeTabHidden;p<=TIOHomeTabValidated;p++){in=base;in.previous=p;assert(TIOHomeTabDecide(in).presentation==TIOHomeTabValidated);}
    // Not active: frozen, whatever it was (visible stays visible, hidden stays hidden), even with an empty tree.
    for(NSInteger p=TIOHomeTabHidden;p<=TIOHomeTabValidated;p++){
        in=base;in.active=NO;in.previous=p;d=TIOHomeTabDecide(in);assert(d.frozen&&d.presentation==p&&!strcmp(d.state,"inactive"));
        in.semanticsNodes=0;in.freshLayout=NO;in.lastLayout=NO;in.heldSeconds=60;d=TIOHomeTabDecide(in);assert(d.frozen&&d.presentation==p);
    }
    // I3: every other reason to hide applies at once, from validated and from held, with or without a tree.
    TIOHomeTabInputs held=base;held.semanticsNodes=0;held.freshLayout=NO;held.previous=TIOHomeTabHeld;held.heldSeconds=1;
    assert(TIOHomeTabDecide(held).presentation==TIOHomeTabHeld);
    for(int from=0;from<2;from++){
        TIOHomeTabInputs start=from?held:base;
        in=start;in.enabled=NO;d=TIOHomeTabDecide(in);assert(d.presentation==TIOHomeTabHidden&&d.fallback&&!d.frozen&&!strcmp(d.state,"off"));
        in=start;in.presented=YES;d=TIOHomeTabDecide(in);assert(d.presentation==TIOHomeTabHidden&&!d.fallback&&!strcmp(d.state,"covered"));
        in=start;in.keyboard=YES;d=TIOHomeTabDecide(in);assert(d.presentation==TIOHomeTabHidden&&!d.fallback&&!strcmp(d.state,"covered"));
        in=start;in.voiceOver=YES;d=TIOHomeTabDecide(in);assert(d.presentation==TIOHomeTabHidden&&d.fallback&&!strcmp(d.state,"voiceover"));
        in=start;in.flutterRoot=NO;d=TIOHomeTabDecide(in);assert(d.presentation==TIOHomeTabHidden&&d.fallback&&!strcmp(d.state,"not-flutter"));
    }
    // I2: a published tree without the four tabs hides at once, from any presentation, with a last layout at hand.
    for(NSInteger p=TIOHomeTabHidden;p<=TIOHomeTabValidated;p++){
        in=base;in.freshLayout=NO;in.previous=p;in.coldStart=YES;d=TIOHomeTabDecide(in);assert(d.presentation==TIOHomeTabHidden&&d.fallback&&!strcmp(d.state,"incomplete"));
        in.semanticsNodes=1;assert(TIOHomeTabDecide(in).presentation==TIOHomeTabHidden);
    }
    // Empty tree: held from validated (the return to the app) and from nothing yet (cold launch) only.
    in=base;in.semanticsNodes=0;in.freshLayout=NO;d=TIOHomeTabDecide(in);assert(d.presentation==TIOHomeTabHeld&&!d.fallback&&!strcmp(d.state,"held"));
    in.previous=TIOHomeTabHidden;in.coldStart=YES;d=TIOHomeTabDecide(in);assert(d.presentation==TIOHomeTabHeld&&!d.fallback);
    in.coldStart=NO;d=TIOHomeTabDecide(in);assert(d.presentation==TIOHomeTabHidden&&d.fallback&&!strcmp(d.state,"incomplete")); // never from hidden otherwise
    // No last layout for this window size: nothing to hold.
    for(NSInteger p=TIOHomeTabHidden;p<=TIOHomeTabValidated;p++){
        in=base;in.semanticsNodes=0;in.freshLayout=NO;in.lastLayout=NO;in.previous=p;in.coldStart=YES;in.heldSeconds=1;
        d=TIOHomeTabDecide(in);assert(d.presentation==TIOHomeTabHidden&&d.fallback&&!strcmp(d.state,"incomplete"));
    }
    // The hold is bounded: it continues below 5 s and ends at 5 s, hidden with the fallback; a bad clock ends it too.
    for(double s=0;s<4.99;s+=0.25){in=held;in.heldSeconds=s;assert(TIOHomeTabDecide(in).presentation==TIOHomeTabHeld);}
    double expired[]={5,5.01,60,-0.1,NAN,INFINITY};
    for(size_t i=0;i<sizeof expired/sizeof *expired;i++){in=held;in.heldSeconds=expired[i];d=TIOHomeTabDecide(in);assert(d.presentation==TIOHomeTabHidden&&d.fallback&&!strcmp(d.state,"held-expired"));}
    in=held;in.heldSeconds=60;in.coldStart=YES;assert(TIOHomeTabDecide(in).presentation==TIOHomeTabHidden);
    // A tree published during the hold decides by itself.
    in=held;in.freshLayout=YES;in.semanticsNodes=9;assert(TIOHomeTabDecide(in).presentation==TIOHomeTabValidated);
    in=held;in.semanticsNodes=9;d=TIOHomeTabDecide(in);assert(d.presentation==TIOHomeTabHidden&&d.fallback);
    assert([TIOHomeTabPresentationName(TIOHomeTabValidated) isEqual:@"validated"]&&[TIOHomeTabPresentationName(TIOHomeTabHeld) isEqual:@"held"]&&[TIOHomeTabPresentationName(TIOHomeTabHidden) isEqual:@"hidden"]);
    NSLog(@"PASS: show, hold and hide decision, every row");
    // The stored switch, in every state. Off: hidden, never frozen, the floating button unless a page or the keyboard
    // covers the host. On: the decision above, row for row (the reference below restates the table in the tray commit's order).
    TIOHomeTabDecision (^reference)(TIOHomeTabInputs)=^TIOHomeTabDecision(TIOHomeTabInputs x){
        TIOHomeTabDecision r={.presentation=TIOHomeTabHidden,.fallback=YES,.frozen=NO,.state="incomplete"};
        if(!x.active){r.presentation=x.previous;r.fallback=NO;r.frozen=YES;r.state="inactive";return r;}
        if(!x.enabled){r.state="off";return r;}
        if(x.presented||x.keyboard){r.fallback=NO;r.state="covered";return r;}
        if(x.voiceOver){r.state="voiceover";return r;}
        if(!x.flutterRoot){r.state="not-flutter";return r;}
        if(x.freshLayout){r.presentation=TIOHomeTabValidated;r.fallback=NO;r.state="validated";return r;}
        if(x.semanticsNodes>0||!x.lastLayout)return r;
        if(x.previous==TIOHomeTabHeld){if(isfinite(x.heldSeconds)&&x.heldSeconds>=0&&x.heldSeconds<TIOHomeTabHoldSeconds){r.presentation=TIOHomeTabHeld;r.fallback=NO;r.state="held";}else r.state="held-expired";return r;}
        if(x.previous==TIOHomeTabValidated||(x.previous==TIOHomeTabHidden&&x.coldStart)){r.presentation=TIOHomeTabHeld;r.fallback=NO;r.state="held";}
        return r;
    };
    double heldTimes[]={0,1,5,NAN};NSUInteger rows=0;
    for(unsigned bits=0;bits<(1u<<9);bits++)for(NSInteger p=TIOHomeTabHidden;p<=TIOHomeTabValidated;p++)for(int t=0;t<4;t++)for(int nodes=0;nodes<2;nodes++){
        TIOHomeTabInputs x={.enabled=bits&1,.active=bits>>1&1,.presented=bits>>2&1,.keyboard=bits>>3&1,.voiceOver=bits>>4&1,.flutterRoot=bits>>5&1,.freshLayout=bits>>6&1,.lastLayout=bits>>7&1,.coldStart=bits>>8&1,.previous=p,.heldSeconds=heldTimes[t],.semanticsNodes=nodes?9:0};
        x.trayOn=NO;d=TIOHomeTabDecide(x);
        assert(d.presentation==TIOHomeTabHidden&&!d.frozen&&d.fallback==!(x.presented||x.keyboard)&&!strcmp(d.state,"tray-off"));
        x.trayOn=YES;d=TIOHomeTabDecide(x);TIOHomeTabDecision want=reference(x);
        assert(d.presentation==want.presentation&&d.fallback==want.fallback&&d.frozen==want.frozen&&!strcmp(d.state,want.state)&&strcmp(d.state,"tray-off"));
        rows++;
    }
    assert(rows==(1u<<9)*3*4*2);
    NSLog(@"PASS: the tray switch: off hides in every state, on leaves every row as it was (%lu rows each)",(unsigned long)rows);
    // The trip badge and the TurboIO label, in English and Chinese.
    NSString *language=TIOUILanguageOverride();
    TIOSetUILanguageOverride(@"en");
    assert([TIOHomeTabTripBadge(1,NO) isEqual:@"1 min"]&&[TIOHomeTabTripBadge(59,NO) isEqual:@"59 min"]);
    assert([TIOHomeTabTripBadge(60,NO) isEqual:@"1 h"]&&[TIOHomeTabTripBadge(89,NO) isEqual:@"1 h"]&&[TIOHomeTabTripBadge(90,NO) isEqual:@"2 h"]&&[TIOHomeTabTripBadge(600,NO) isEqual:@"10 h"]);
    // Never "0 min": no time is no badge, and an arrived trip says so whatever the minutes.
    assert(!TIOHomeTabTripBadge(-1,NO)&&!TIOHomeTabTripBadge(0,NO));
    assert([TIOHomeTabTripBadge(-1,YES) isEqual:@"Arrived"]&&[TIOHomeTabTripBadge(0,YES) isEqual:@"Arrived"]&&[TIOHomeTabTripBadge(11,YES) isEqual:@"Arrived"]);
    assert([TIOHomeTabTurboLabel(NO,NO,11) isEqual:@"Cuckoo"]&&[TIOHomeTabTurboLabel(YES,NO,11) isEqual:@"Cuckoo, navigating, 11 minutes left"]);
    assert([TIOHomeTabTurboLabel(YES,NO,1) isEqual:@"Cuckoo, navigating, 1 minute left"]&&[TIOHomeTabTurboLabel(YES,NO,0) isEqual:@"Cuckoo, navigating"]);
    assert([TIOHomeTabTurboLabel(YES,NO,60) isEqual:@"Cuckoo, navigating, 1 hour left"]&&[TIOHomeTabTurboLabel(YES,NO,61) isEqual:@"Cuckoo, navigating, 1 hour 1 minute left"]);
    assert([TIOHomeTabTurboLabel(YES,NO,600) isEqual:@"Cuckoo, navigating, 10 hours left"]&&[TIOHomeTabTurboLabel(YES,NO,125) isEqual:@"Cuckoo, navigating, 2 hours 5 minutes left"]);
    assert([TIOHomeTabTurboLabel(YES,NO,-1) isEqual:@"Cuckoo, navigating"]);
    assert([TIOHomeTabTurboLabel(YES,YES,-1) isEqual:@"Cuckoo, you have arrived"]&&[TIOHomeTabTurboLabel(YES,YES,0) isEqual:@"Cuckoo, you have arrived"]&&[TIOHomeTabTurboLabel(NO,YES,-1) isEqual:@"Cuckoo"]);
    TIOSetUILanguageOverride(@"zh");
    assert([TIOHomeTabTripBadge(1,NO) isEqual:@"1 分钟"]&&[TIOHomeTabTripBadge(59,NO) isEqual:@"59 分钟"]&&[TIOHomeTabTripBadge(60,NO) isEqual:@"1 小时"]&&[TIOHomeTabTripBadge(600,NO) isEqual:@"10 小时"]);
    assert(!TIOHomeTabTripBadge(0,NO)&&[TIOHomeTabTripBadge(-1,YES) isEqual:@"已到达"]);
    assert([TIOHomeTabTurboLabel(NO,NO,11) isEqual:@"咕咕"]&&[TIOHomeTabTurboLabel(YES,NO,11) isEqual:@"咕咕，正在导航，剩余 11 分钟"]&&[TIOHomeTabTurboLabel(YES,NO,1) isEqual:@"咕咕，正在导航，剩余 1 分钟"]);
    assert([TIOHomeTabTurboLabel(YES,NO,125) isEqual:@"咕咕，正在导航，剩余 2 小时 5 分钟"]&&[TIOHomeTabTurboLabel(YES,NO,-1) isEqual:@"咕咕，正在导航"]&&[TIOHomeTabTurboLabel(YES,NO,0) isEqual:@"咕咕，正在导航"]);
    assert([TIOHomeTabTurboLabel(YES,YES,-1) isEqual:@"咕咕，已到达目的地"]);
    TIOSetUILanguageOverride(language);
    // What the tray takes from the notice: a running trip and its minutes (1 or more), or that it has arrived, nothing else.
    NSInteger minutes=99;BOOL arrived=YES;
    assert(TIOHomeTabTripFromNotice(@{@"running":@YES,@"minutesLeft":@11},&minutes,&arrived)&&minutes==11&&!arrived);
    assert(TIOHomeTabTripFromNotice(@{@"running":@YES,@"minutesLeft":@11,@"arrived":@NO},&minutes,&arrived)&&minutes==11&&!arrived);
    assert(TIOHomeTabTripFromNotice(@{@"running":@YES,@"minutesLeft":@-1},&minutes,&arrived)&&minutes==-1&&!arrived);
    assert(TIOHomeTabTripFromNotice(@{@"running":@YES},&minutes,&arrived)&&minutes==-1&&TIOHomeTabTripFromNotice(@{@"running":@YES,@"minutesLeft":@"11"},&minutes,&arrived)&&minutes==-1);
    assert(!TIOHomeTabTripFromNotice(@{@"running":@NO,@"minutesLeft":@11},&minutes,&arrived)&&minutes==-1&&!TIOHomeTabTripFromNotice(nil,&minutes,&arrived)&&!TIOHomeTabTripFromNotice(@{@"running":@"yes"},&minutes,&arrived)&&!TIOHomeTabTripFromNotice((id)@[],&minutes,&arrived));
    assert(TIOHomeTabTripFromNotice(@{@"running":@YES,@"minutesLeft":@(NAN)},&minutes,&arrived)&&minutes==-1);
    // Arrival (the service's notice for the 3 s before the trip ends): arrived, no minutes, even from a notice that still has some.
    assert(TIOHomeTabTripFromNotice(@{@"running":@YES,@"minutesLeft":@-1,@"arrived":@YES},&minutes,&arrived)&&minutes==-1&&arrived);
    assert(TIOHomeTabTripFromNotice(@{@"running":@YES,@"minutesLeft":@0,@"arrived":@YES},&minutes,&arrived)&&minutes==-1&&arrived);
    assert(TIOHomeTabTripFromNotice(@{@"running":@YES,@"minutesLeft":@3,@"arrived":@YES},&minutes,&arrived)&&minutes==-1&&arrived);
    assert(!TIOHomeTabTripFromNotice(@{@"running":@NO,@"minutesLeft":@-1,@"arrived":@YES},&minutes,&arrived)&&minutes==-1&&!arrived);
    assert(TIOHomeTabTripFromNotice(@{@"running":@YES,@"minutesLeft":@-1,@"arrived":@"yes"},&minutes,&arrived)&&!arrived);
    // A notice with 0 minutes and no arrival (an older sender): no time, so no "0 min" badge and no "0 minutes left".
    assert(TIOHomeTabTripFromNotice(@{@"running":@YES,@"minutesLeft":@0},&minutes,&arrived)&&minutes==-1&&!arrived&&!TIOHomeTabTripBadge(minutes,arrived));
    assert(TIOHomeTabTripFromNotice(@{@"running":@YES,@"minutesLeft":@0.5},&minutes,&arrived)&&minutes==-1);
    // The badge appears and goes away at once and changes its number at most once a minute; Arrived replaces it at once.
    assert(TIOHomeTabBadgeSeconds==60);
    assert(TIOHomeTabBadgeDue(nil,@"11 min",NO,0,0)&&TIOHomeTabBadgeDue(@"11 min",nil,NO,100,100.5)&&!TIOHomeTabBadgeDue(@"11 min",@"11 min",NO,100,500)&&!TIOHomeTabBadgeDue(nil,nil,NO,0,0));
    assert(!TIOHomeTabBadgeDue(@"11 min",@"10 min",NO,100,159.9)&&TIOHomeTabBadgeDue(@"11 min",@"10 min",NO,100,160)&&TIOHomeTabBadgeDue(@"11 min",@"10 min",NO,100,99)&&TIOHomeTabBadgeDue(@"11 min",@"10 min",NO,NAN,100));
    assert(TIOHomeTabBadgeDue(@"1 min",@"Arrived",YES,100,100.5)&&!TIOHomeTabBadgeDue(@"Arrived",@"Arrived",YES,100,100.5)&&TIOHomeTabBadgeDue(@"Arrived",nil,NO,100,100.5));
    NSLog(@"PASS: the trip badge for 1, 59, 60 and 600 minutes, never 0, Arrived at arrival, and the TurboIO label, in English and Chinese, from the notice, at most once a minute");
    // The quick re-check chain: after activation it runs until the bar is validated, also through a partly published
    // tree (hidden, tree not empty); a chain started by a hold runs only while the tree is empty.
    assert(TIOHomeTabQuickContinues(YES,NO,TIOHomeTabHidden)&&TIOHomeTabQuickContinues(YES,YES,TIOHomeTabHidden)&&TIOHomeTabQuickContinues(YES,YES,TIOHomeTabHeld)&&TIOHomeTabQuickContinues(YES,NO,TIOHomeTabHeld));
    assert(!TIOHomeTabQuickContinues(YES,NO,TIOHomeTabValidated)&&!TIOHomeTabQuickContinues(YES,YES,TIOHomeTabValidated));
    assert(TIOHomeTabQuickContinues(NO,YES,TIOHomeTabHeld)&&TIOHomeTabQuickContinues(NO,YES,TIOHomeTabHidden)&&!TIOHomeTabQuickContinues(NO,NO,TIOHomeTabHidden)&&!TIOHomeTabQuickContinues(NO,NO,TIOHomeTabHeld)&&!TIOHomeTabQuickContinues(NO,NO,TIOHomeTabValidated));
    NSLog(@"PASS: the quick re-check after activation lasts until the bar is validated");
    // A tap made while held waits for a validating walk, for at most 2 s; a stored target is never part of the rule.
    assert(TIOHomeTabPendingTap(NSNotFound,10,10,TIOHomeTabValidated)==TIOHomeTabTapNone);
    assert(TIOHomeTabPendingTap(0,10,10,TIOHomeTabValidated)==TIOHomeTabTapDeliver&&TIOHomeTabPendingTap(3,10,11.9,TIOHomeTabValidated)==TIOHomeTabTapDeliver&&TIOHomeTabPendingTap(2,10,12,TIOHomeTabValidated)==TIOHomeTabTapDeliver);
    assert(TIOHomeTabPendingTap(2,10,12.01,TIOHomeTabValidated)==TIOHomeTabTapDrop&&TIOHomeTabPendingTap(1,10,9.9,TIOHomeTabValidated)==TIOHomeTabTapDrop&&TIOHomeTabPendingTap(1,NAN,10,TIOHomeTabValidated)==TIOHomeTabTapDrop);
    assert(TIOHomeTabPendingTap(4,10,10,TIOHomeTabValidated)==TIOHomeTabTapDrop&&TIOHomeTabPendingTap(4,10,10,TIOHomeTabHeld)==TIOHomeTabTapDrop);
    assert(TIOHomeTabPendingTap(1,10,11,TIOHomeTabHeld)==TIOHomeTabTapKeep&&TIOHomeTabPendingTap(1,10,12.5,TIOHomeTabHeld)==TIOHomeTabTapDrop);
    assert(TIOHomeTabPendingTap(1,10,10.5,TIOHomeTabHidden)==TIOHomeTabTapDrop);
    NSLog(@"PASS: a held tap is delivered only after a validating walk within 2 s");
    // Persisted layout: four official titles and the window they were validated for; nothing else is accepted.
    NSDictionary *stored=TIOHomeTabStoredLayout(newLayout,420,912,34);
    assert(stored&&[TIOHomeTabStoredTitles(stored,420,912,34) isEqual:newNames]&&[TIOHomeTabStoredTitles(stored,420.2,912,34) isEqual:newNames]);
    assert(![stored[@"titles"] containsObject:NSNull.null]&&!stored[@"items"]); // titles only: no Semantics object is ever stored
    NSData *plist=[NSPropertyListSerialization dataWithPropertyList:stored format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    id reread=[NSPropertyListSerialization propertyListWithData:plist options:0 format:NULL error:nil];assert([TIOHomeTabStoredTitles(reread,420,912,34) isEqual:newNames]);
    assert(!TIOHomeTabStoredTitles(stored,430,932,34)&&!TIOHomeTabStoredTitles(stored,420,932,34)&&!TIOHomeTabStoredTitles(stored,420,912,0)&&!TIOHomeTabStoredTitles(stored,912,420,34)&&!TIOHomeTabStoredTitles(stored,420,912,NAN));
    assert(!TIOHomeTabStoredTitles(nil,420,912,34)&&!TIOHomeTabStoredTitles(@[stored],420,912,34)&&!TIOHomeTabStoredTitles(@"RayNeo",420,912,34)&&!TIOHomeTabStoredTitles(@{},420,912,34));
    NSDictionary *(^with)(NSString *,id)=^NSDictionary *(NSString *key,id value){NSMutableDictionary *m=[stored mutableCopy];if(value)m[key]=value;else [m removeObjectForKey:key];return m;};
    assert(TIOHomeTabStoredTitles(with(@"titles",newNames),420,912,34));
    assert(!TIOHomeTabStoredTitles(with(@"version",@2),420,912,34)&&!TIOHomeTabStoredTitles(with(@"version",nil),420,912,34)&&!TIOHomeTabStoredTitles(with(@"version",@"1"),420,912,34));
    assert(!TIOHomeTabStoredTitles(with(@"width",@"420"),420,912,34)&&!TIOHomeTabStoredTitles(with(@"width",@(NAN)),420,912,34)&&!TIOHomeTabStoredTitles(with(@"height",nil),420,912,34)&&!TIOHomeTabStoredTitles(with(@"inset",@{}),420,912,34));
    assert(!TIOHomeTabStoredTitles(with(@"titles",nil),420,912,34)&&!TIOHomeTabStoredTitles(with(@"titles",@"RayNeo"),420,912,34)&&!TIOHomeTabStoredTitles(with(@"titles",[newNames subarrayWithRange:NSMakeRange(0,3)]),420,912,34));
    assert(!TIOHomeTabStoredTitles(with(@"titles",@[@"RayNeo",@"眼镜",@"回忆",@1]),420,912,34)&&!TIOHomeTabStoredTitles(with(@"titles",@[@"RayNeo",@"眼镜",@"探索",@"回忆"]),420,912,34));
    assert(!TIOHomeTabStoredTitles(with(@"titles",@[@"RayNeo",@"Glasses",@"记忆",@"Discover"]),420,912,34)&&!TIOHomeTabStoredTitles(with(@"titles",[newNames arrayByAddingObject:@"Cuckoo"]),420,912,34));
    assert(!TIOHomeTabStoredLayout(nil,420,912,34)&&!TIOHomeTabStoredLayout(newLayout,912,420,34)&&!TIOHomeTabStoredLayout(@{@"items":mixed},420,912,34)&&!TIOHomeTabStoredLayout(@{@"items":@"x"},420,912,34));
    NSLog(@"PASS: stored layout read back only for its own window size, with official titles");
    {   // The floating button's host window: never one of ours.
        TIOEntryWindowInfo host={NO,NO,NO,0,420,912},pill={YES,YES,NO,2000+100,64,18},entry={YES,NO,NO,1,58,44};
        // Case: the key window is ours (the REC pill at alert+100, 64 x 18): the host's own window is chosen.
        TIOEntryWindowInfo w1[]={host,pill,entry};assert(TIOEntryHostIndex(w1,3)==0);
        TIOEntryWindowInfo w1b[]={pill,entry,host};assert(TIOEntryHostIndex(w1b,3)==2);
        // The pill, even unmarked and key, is not at the normal level: never chosen. Alone, nothing is chosen.
        TIOEntryWindowInfo unmarked=pill;unmarked.ours=NO;
        TIOEntryWindowInfo w2[]={unmarked,host};assert(TIOEntryHostIndex(w2,2)==1);
        TIOEntryWindowInfo w3[]={pill,entry};assert(TIOEntryHostIndex(w3,2)==NSNotFound);assert(TIOEntryHostIndex(w2,1)==NSNotFound);
        // The key window is the host's: chosen over a larger one.
        TIOEntryWindowInfo keyHost=host;keyHost.key=YES;keyHost.width=300;TIOEntryWindowInfo w4[]={host,keyHost};assert(TIOEntryHostIndex(w4,2)==1);
        // Case: the host root was replaced by a new window (the old one hidden, no key window): the shown one with the largest area.
        TIOEntryWindowInfo old=host;old.hidden=YES;old.width=1000;TIOEntryWindowInfo small=host;small.width=100;
        TIOEntryWindowInfo w5[]={old,small,host,pill};assert(TIOEntryHostIndex(w5,4)==2);
        // No window, a zero-sized one, or NAN sizes: nothing.
        TIOEntryWindowInfo zero=host;zero.width=0;TIOEntryWindowInfo nan=host;nan.height=NAN;
        TIOEntryWindowInfo w6[]={zero,nan};assert(TIOEntryHostIndex(w6,2)==NSNotFound);assert(TIOEntryHostIndex(NULL,0)==NSNotFound);
        // Case: nothing presented vs presented (the host's UI may itself be presented): shown; an alert on top: hidden;
        // the hub open, also with an alert inside it; no host. Fields: hostFound, presented, alert, hubOpen.
        assert(!strcmp(TIOEntryState((TIOEntryInputs){YES,NO,NO,NO}),"shown"));
        assert(!strcmp(TIOEntryState((TIOEntryInputs){YES,YES,NO,NO}),"shown"));
        assert(!strcmp(TIOEntryState((TIOEntryInputs){YES,YES,YES,NO}),"alert"));
        assert(!strcmp(TIOEntryState((TIOEntryInputs){YES,YES,YES,YES}),"hub-open"));
        assert(!strcmp(TIOEntryState((TIOEntryInputs){YES,YES,NO,YES}),"hub-open"));
        assert(!strcmp(TIOEntryState((TIOEntryInputs){NO,YES,YES,NO}),"no-host"));
        TIOEntryRect r=TIOEntryFrame(420,59,44);assert(r.x==350&&r.y==139&&r.width==58&&r.height==44);
        NSLog(@"PASS: the floating button's host window is never ours (REC pill key); it hides only over an alert, with the hub open or without a host");
    }
}return 0;}
