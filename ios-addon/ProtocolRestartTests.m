#import "ProtocolContext.h"
#import "TodoProtocol.h"
#import "CaptionWire.h"
#import "tests/KnownForTests.h"
#import <objc/runtime.h>
#include <assert.h>
BOOL TIOFeatureOn(TIOFeature feature){return YES;} BOOL TIOHostAsksFirst(void){return NO;}   // FeatureList.m's; a host with features off is in FeaturesOffSendersTests.m
static NSString *Root;
// test.py defines NSHomeDirectory=TIOTestHome for every linked source.
NSString *NSHomeDirectory(void){assert(Root.length);return Root;}
// ---- The link when RayNeo sends no link event ---------------------------------------------------------------------------------
static NSTimeInterval Now=5000;static NSTimeInterval Uptime(id self,SEL _cmd){return Now;}
static NSDictionary *Device(NSString *name,id connected){NSMutableDictionary *d=[@{@"id":name} mutableCopy];if(connected)d[@"isConnected"]=connected;return d;}
static NSDictionary *LinkWord(NSString *type,NSString *word,NSString *name,BOOL up){return @{@"eventType":type,@"newState":word,@"device":Device(name,@(up))};}
static NSDictionary *Sent(BOOL ok,NSString *name,id connected){return @{@"eventType":ok?@"fileShareSuccess":@"fileShareFailed",@"role":@"sender",@"taskId":NSUUID.UUID.UUIDString,@"device":Device(name,connected)};}
static NSDictionary *Message(NSString *name){return @{@"eventType":@"messageReceived",@"message":@{@"deviceId":name,@"businessId":@20}};}
static void LinkWithoutItsEvents(void){
    NSString *g=@"glasses-w";__block NSUInteger changes=0;NSMutableArray *lost=[NSMutableArray new];NSNotificationCenter *center=NSNotificationCenter.defaultCenter;
    Method uptime=class_getInstanceMethod(object_getClass(NSProcessInfo.processInfo),@selector(systemUptime));IMP real=method_setImplementation(uptime,(IMP)Uptime);assert(NSProcessInfo.processInfo.systemUptime==Now);
    id a=[center addObserverForName:TIOProtocolLinkDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *n){changes++;}];
    id b=[center addObserverForName:TIOProtocolGlassesLostNotification object:nil queue:nil usingBlock:^(NSNotification *n){[lost addObject:n.object];}];
    void(^see)(NSDictionary *)=^(NSDictionary *e){TIOProtocolObserveLink(e);};
    BOOL(^is)(TIOProtocolLink,NSUInteger,NSUInteger)=^BOOL(TIOProtocolLink state,NSUInteger changed,NSUInteger losses){return TIOProtocolLinkState()==state&&changes==changed&&lost.count==losses;};
    // Neither a file nor a message says anything about glasses that no link event has named yet.
    see(Sent(NO,g,@NO));see(Sent(YES,g,@YES));see(Message(g));assert(is(TIOProtocolLinkDown,0,0));
    see(LinkWord(@"bleStateChanged",@"authSuccess",g,YES));assert(is(TIOProtocolLinkUp,1,0));Now+=2400;
    // The log of 2026-12-22: the MFi link closes with the device still marked connected, 1.5 s later every file sent since the app started is
    // reported failed with the device not connected. One loss, told once; no link event comes.
    see(LinkWord(@"mfiStateChanged",@"disconnected",g,YES));assert(is(TIOProtocolLinkUp,1,0));Now+=1.5;
    // A failure alone is none: a file times out on a link that stands, or doesn't say, or belongs to glasses that aren't recorded.
    for(id connected in @[@YES,@"false",NSNull.null])see(Sent(NO,g,connected));see(Sent(NO,g,nil));see(Sent(NO,@"glasses-other",@NO));see(@{@"eventType":@"fileShareFailed"});see(@{@"eventType":@"fileShareFailed",@"device":@"x"});assert(is(TIOProtocolLinkUp,1,0));
    NSDictionary *failed=Sent(NO,g,@NO);clock_t start=clock();for(int i=0;i<2755;i++){Now+=0.00006;see(failed);}double took=(double)(clock()-start)/CLOCKS_PER_SEC;
    assert(is(TIOProtocolLinkDown,2,1)&&[lost[0] isEqual:g]);NSLog(@"2755 failed files: %.1f ms of processor time",took*1000);assert(took<0.1);
    // What was still on its way from the old link doesn't bring it back; nor does a delivered file whose device is not connected, at any time.
    see(Message(g));see(Sent(YES,g,@YES));see(Sent(YES,g,nil));Now+=1.5;see(Message(g));assert(is(TIOProtocolLinkDown,2,1));
    Now+=60;see(Sent(YES,g,@NO));see(Sent(NO,g,@YES));see(Message(@"glasses-other"));see(@{@"eventType":@"messageSendSuccess",@"message":@{@"deviceId":g}});see(@{@"eventType":@"messageReceived"});see(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":@7}});
    see(Sent(NO,g,@NO));assert(is(TIOProtocolLinkDown,2,1));
    // The reconnect, by RayNeo's own word: up at once. What is left of the old burst doesn't take it down again.
    see(LinkWord(@"bleStateChanged",@"authSuccess",g,YES));assert(is(TIOProtocolLinkUp,3,1));Now+=0.1;see(failed);Now+=1.8;see(failed);assert(is(TIOProtocolLinkUp,3,1));
    // A loss after that counts again. RayNeo's word brings it back at once, also right after a loss.
    Now+=0.2;see(failed);see(failed);assert(is(TIOProtocolLinkDown,4,2));Now+=0.1;see(LinkWord(@"mfiStateChanged",@"connected",g,YES));assert(is(TIOProtocolLinkUp,5,2));
    // It can't stay down while the glasses are there: without any link event a message brings it back, and so does a delivered file.
    Now+=10;see(failed);assert(is(TIOProtocolLinkDown,6,3));Now+=2.1;see(Message(g));see(Message(g));assert(is(TIOProtocolLinkUp,7,3));
    Now+=10;see(failed);Now+=2.1;see(Sent(YES,g,@YES));assert(is(TIOProtocolLinkUp,9,4));
    Now+=10;see(failed);Now+=2.1;see(Sent(YES,g,nil));assert(is(TIOProtocolLinkUp,11,5));
    // The same after a loss that RayNeo did report. While it goes on saying "not connected" (it is connecting) the glasses' first words don't count.
    Now+=10;see(LinkWord(@"bleStateChanged",@"disconnected",g,NO));assert(is(TIOProtocolLinkDown,12,6));Now+=30;see(LinkWord(@"bleStateChanged",@"connecting",g,NO));Now+=1;see(Message(g));assert(is(TIOProtocolLinkDown,12,7));
    Now+=1.1;see(Message(g));assert(is(TIOProtocolLinkUp,13,7));
    // Two pairs: the loss of one is told, the state stays up for the other.
    see(LinkWord(@"bleStateChanged",@"authSuccess",@"glasses-v",YES));Now+=10;see(failed);see(failed);assert(is(TIOProtocolLinkUp,13,8)&&[lost.lastObject isEqual:g]);
    see(LinkWord(@"bleStateChanged",@"disconnected",@"glasses-v",NO));assert(is(TIOProtocolLinkDown,14,9));Now+=3;see(Message(g));assert(is(TIOProtocolLinkUp,15,9));Now+=10;
    // Held (a firmware update was authorized): only RayNeo's link events count, in both directions, as if there were no other sign.
    __block BOOL held=YES;__block NSUInteger asked=0;TIOProtocolHoldLinkSigns(^BOOL{asked++;return held;});
    for(int i=0;i<100;i++)see(Message(g));assert(!asked);   // not asked for what changes nothing
    see(failed);see(failed);assert(is(TIOProtocolLinkUp,15,9)&&asked==2);
    see(LinkWord(@"bleStateChanged",@"disconnected",g,NO));assert(is(TIOProtocolLinkDown,16,10));Now+=10;see(Message(g));see(Sent(YES,g,@YES));assert(is(TIOProtocolLinkDown,16,10));
    see(LinkWord(@"bleStateChanged",@"authSuccess",g,YES));assert(is(TIOProtocolLinkUp,17,10));Now+=10;held=NO;see(failed);assert(is(TIOProtocolLinkDown,18,11));
    TIOProtocolHoldLinkSigns(nil);[center removeObserver:a];[center removeObserver:b];method_setImplementation(uptime,real);
    NSLog(@"PASS: a burst of failed files is one loss, late events don't undo it or a reconnect, any sign of life ends it, and an update holds all of this");
}
int main(int argc,char **argv){@autoreleasepool{
    assert(argc==3);Root=@(argv[2]);NSString *mode=@(argv[1]);
    assert(Root.isAbsolutePath);
    assert([NSHomeDirectory() isEqual:Root]);
    assert([mode isEqual:@"write"]||[mode isEqual:@"read"]);
    // TodoProtocol remains independently covered without a transport plugin.
    NSDictionary *intent=TIOTodoCreateIntent(@"task",@"create_task",@{@"task":@{@"content":@"  synthetic todo  "}});
    assert([intent[@"title"] isEqual:@"synthetic todo"]);
    assert(!TIOTodoCreateIntent(@"other",@"create_task",@{@"task":@{@"content":@"synthetic todo"}}));
    const uint8_t malformed[]={0x08};
    assert(!TIOTodoEnvelope([NSData dataWithBytes:malformed length:sizeof malformed]));
    // The glasses link as the stock app's channel reports it (wire log shapes: bleStateChanged and mfiStateChanged with
    // newState and the device map's isConnected). Unknown until the first such event; a change is posted once.
    __block NSUInteger linkPosts=0;
    id linkToken=[NSNotificationCenter.defaultCenter addObserverForName:TIOProtocolLinkDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *n){linkPosts++;}];
    NSDictionary *(^link)(NSString *,NSString *,NSString *,id)=^NSDictionary *(NSString *type,NSString *state,NSString *device,id connected){
        NSMutableDictionary *d=[@{@"id":device,@"bleState":state,@"mfiState":@"disconnected"} mutableCopy];if(connected)d[@"isConnected"]=connected;
        return @{@"eventType":type,@"newState":state,@"device":d};};
    assert(TIOProtocolLinkState()==TIOProtocolLinkUnknown);
    for(id ignored in @[@{@"eventType":@"discoverStateChanged",@"state":@"end"},@{@"eventType":@"bleStateChanged",@"newState":@"connected"},link(@"bondStateChanged",@"bonded",@"glasses-a",@YES),
                        link(@"bleStateChanged",@"connected",@"glasses-a",nil),link(@"bleStateChanged",@"connected",@"glasses-a",@"true"),link(@"bleStateChanged",@"connected",@"",@YES),
                        Sent(NO,@"glasses-a",@NO),Sent(YES,@"glasses-a",@YES),Message(@"glasses-a"),@[],NSNull.null])TIOProtocolObserveLink(ignored);
    assert(TIOProtocolLinkState()==TIOProtocolLinkUnknown&&linkPosts==0);
    TIOProtocolObserveLink(link(@"bleStateChanged",@"connecting",@"glasses-a",@NO));assert(TIOProtocolLinkState()==TIOProtocolLinkDown&&linkPosts==1);
    TIOProtocolObserveLink(link(@"bleStateChanged",@"connected",@"glasses-a",@NO));assert(TIOProtocolLinkState()==TIOProtocolLinkDown&&linkPosts==1);
    TIOProtocolObserveLink(link(@"mfiStateChanged",@"connected",@"glasses-a",@YES));assert(TIOProtocolLinkState()==TIOProtocolLinkUp&&linkPosts==2);
    TIOProtocolObserveLink(link(@"bleStateChanged",@"authSuccess",@"glasses-a",@YES));assert(TIOProtocolLinkState()==TIOProtocolLinkUp&&linkPosts==2);
    // Out of range: the stock app's disconnect event says so, while the last device the stock app sent to stays.
    TIOProtocolObserveLink(link(@"bleStateChanged",@"interrupt",@"glasses-a",@YES));assert(TIOProtocolLinkState()==TIOProtocolLinkUp);
    TIOProtocolObserveLink(link(@"bleStateChanged",@"disconnected",@"glasses-a",@NO));assert(TIOProtocolLinkState()==TIOProtocolLinkDown&&linkPosts==3);
    // Another device's state does not hide this one's: up while any device is up.
    TIOProtocolObserveLink(link(@"bleStateChanged",@"authSuccess",@"glasses-b",@YES));assert(TIOProtocolLinkState()==TIOProtocolLinkUp&&linkPosts==4);
    TIOProtocolObserveLink(link(@"bleStateChanged",@"disconnected",@"glasses-a",@NO));assert(TIOProtocolLinkState()==TIOProtocolLinkUp&&linkPosts==4);
    TIOProtocolObserveLink(link(@"mfiStateChanged",@"disconnected",@"glasses-b",@NO));assert(TIOProtocolLinkState()==TIOProtocolLinkDown&&linkPosts==5);
    [NSNotificationCenter.defaultCenter removeObserver:linkToken];
    // Each pair that is lost is named, also while another is up. Only isConnected decides: the MFi session closes while the glasses
    // stay connected. An event that does not say it counts as lost here, and changes nothing of the state above.
    __block NSMutableArray *lost=[NSMutableArray new];
    id lostToken=[NSNotificationCenter.defaultCenter addObserverForName:TIOProtocolGlassesLostNotification object:nil queue:nil usingBlock:^(NSNotification *n){[lost addObject:n.object];}];
    TIOProtocolObserveLink(link(@"bleStateChanged",@"authSuccess",@"glasses-a",@YES));TIOProtocolObserveLink(link(@"bleStateChanged",@"authSuccess",@"glasses-b",@YES));
    TIOProtocolObserveLink(link(@"mfiStateChanged",@"disconnected",@"glasses-a",@YES));TIOProtocolObserveLink(link(@"bondStateChanged",@"none",@"glasses-a",@NO));TIOProtocolObserveLink(link(@"bleStateChanged",@"disconnected",@"",@NO));assert(!lost.count);
    TIOProtocolObserveLink(link(@"bleStateChanged",@"disconnected",@"glasses-a",@NO));assert([lost isEqual:@[@"glasses-a"]]&&TIOProtocolLinkState()==TIOProtocolLinkUp);
    TIOProtocolObserveLink(link(@"mfiStateChanged",@"connected",@"glasses-b",nil));TIOProtocolObserveLink(link(@"bleStateChanged",@"connected",@"glasses-b",@"true"));assert([lost isEqual:(@[@"glasses-a",@"glasses-b",@"glasses-b"])]&&TIOProtocolLinkState()==TIOProtocolLinkUp);
    [NSNotificationCenter.defaultCenter removeObserver:lostToken];
    TIOProtocolObserveLink(link(@"bleStateChanged",@"disconnected",@"glasses-b",@NO));LinkWithoutItsEvents();
    NSLog(@"PASS: the glasses link follows the stock app's link events, unknown until the first");
    // The caption setup for the RayNeo app: exactly these six keys, and all of them can be saved.
    NSDictionary *setup=@{@"font_size":@2,@"content_width":@100,@"max_lines":@5,@"position":@"center",@"is_display":@YES,@"straight_view":@"original"};
    NSDictionary *own=TIOCaptionDefaultSetup(@"1.0.37");assert([own isEqual:setup]);
    NSDictionary *kept=TIOProtocolSanitize(@"subtitle",@{@"config":own});assert([kept[@"config"] isEqual:own]);
    assert(!TIOCaptionDefaultSetup(@"1.0.21")&&!TIOCaptionDefaultSetup(nil));
    assert(!TIOProtocolDefaultSubtitle());   // this test program is not the RayNeo app
    // A setup with a key we don't know isn't kept in part, one with fewer keys is kept as it is.
    NSMutableDictionary *more=[setup mutableCopy],*fewer=[setup mutableCopy];more[@"layout_mode"]=@"split";[fewer removeObjectForKey:@"max_lines"];
    assert(!TIOProtocolSanitize(@"subtitle",@{@"config":more}));
    NSDictionary *keptFewer=TIOProtocolSanitize(@"subtitle",@{@"config":fewer});assert([keptFewer[@"config"] isEqual:fewer]);
    if([mode isEqual:@"write"]){
        NSDictionary *sub=@{@"config":@{@"font_size":@2,@"content_width":@100,@"max_lines":@5,@"position":@"center",@"is_display":@YES,@"straight_view":@"original"}};assert(TIOProtocolSaveTemplate(@"subtitle",@"device-test",sub));
        for(NSNumber *n in @[@2,@3]){NSDictionary *p=@{@"did":@"PRIVATE-OLD-ID",@"total":@999,@"checksum":@"deadbeef",@"action":@1,@"scroll":n,@"speed":@120,@"countdown":@3,@"gear":@1,@"depth":@0,@"size":@2,@"width":@80,@"leading":@1};NSString *kind=n.integerValue==2?@"tele-auto":@"tele-manual";assert(TIOProtocolSaveTemplate(kind,@"device-test",@{@"prepare":p,@"start":p,@"fileKeys":@[@"deviceId",@"taskId",@"filePath"]}));
            for(id bad in @[@"unknown",@100001,NSNull.null]){NSMutableDictionary *broken=[p mutableCopy];broken[@"depth"]=bad;assert(!TIOProtocolSaveTemplate(kind,@"device-test",@{@"prepare":broken,@"start":p,@"fileKeys":@[@"deviceId",@"taskId",@"filePath"]}));}
            NSMutableDictionary *unknown=[p mutableCopy];unknown[@"unreviewed"]=@1;assert(!TIOProtocolSaveTemplate(kind,@"device-test",@{@"prepare":p,@"start":unknown,@"fileKeys":@[@"deviceId",@"taskId",@"filePath"]}));
        }
        assert(!TIOProtocolSaveTemplate(@"subtitle",@"device-test",@{@"config":@{@"is_display":@YES,@"apiKey":@"must-not-store"}}));
        assert(!TIOProtocolTemplate(@"subtitle",@"another-device"));
        assert(!TIOProtocolPlugin(TIOFeature_base)&&!TIOProtocolDevice());
        for(NSString *p in [NSFileManager.defaultManager subpathsAtPath:Root]){if(![p hasSuffix:@".json"])continue;NSString *s=[NSString stringWithContentsOfFile:[Root stringByAppendingPathComponent:p] encoding:NSUTF8StringEncoding error:nil];assert(![s containsString:@"PRIVATE-OLD-ID"]&&![s containsString:@"deadbeef"]&&![s containsString:@"must-not-store"]&&![s containsString:@"device-test"]);}
        NSLog(@"PASS: sanitized protocol persistence, no raw device/session/private fields");
    }else{
        // A new process restores only sanitized templates, never live context.
        assert(!TIOProtocolDevice()&&!TIOProtocolPlugin(TIOFeature_base));
        NSDictionary *subtitle=TIOProtocolTemplate(@"subtitle",@"device-test");
        assert([subtitle[@"config"][@"font_size"] isEqual:@2]);
        assert([subtitle[@"config"][@"is_display"] isEqual:@YES]);
        assert(!TIOProtocolTemplate(@"subtitle",@"another-device"));
        for(NSString *kind in @[@"tele-auto",@"tele-manual"]){
            NSDictionary *saved=TIOProtocolTemplate(kind,@"device-test");
            assert([saved[@"prepare"][@"did"] isEqual:@"template"]);
            assert([saved[@"prepare"][@"total"] isEqual:@1]);
            assert([saved[@"prepare"][@"checksum"] isEqual:@"00000000"]);
            assert([saved[@"start"][@"width"] isEqual:@80]);
            assert([saved[@"start"][@"scroll"] isEqual:([kind isEqual:@"tele-auto"]?@2:@3)]);
        }
        NSObject *plugin=[NSObject new];
        TIOProtocolObserveCall(plugin,@"rayneonet_sendMessage",@{@"businessId":@15,@"deviceId":@"device-test"});
        assert(TIOProtocolPlugin(TIOFeature_base)==plugin&&[TIOProtocolDevice() isEqual:@"device-test"]);
        assert([TIOProtocolRoute(22)[@"businessId"] isEqual:@22]);
        TIOProtocolObserveEvent(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":@"another-device"}});
        assert(!TIOProtocolDevice()&&!TIOProtocolPlugin(TIOFeature_base)&&!TIOProtocolRoute(22));
        NSLog(@"PASS: fresh process restores sanitized templates; live context is absent until observed and invalidated by a foreign device");
    }return 0;
}}
