#import "ProtocolContext.h"
#import "TodoProtocol.h"
#import "CaptionWire.h"
#import "tests/KnownForTests.h"
#include <assert.h>
BOOL TIOFeatureOn(TIOFeature feature){return YES;} BOOL TIOHostAsksFirst(void){return NO;}   // FeatureList.m's; a host with features off is in FeaturesOffSendersTests.m
static NSString *Root;
// test.py defines NSHomeDirectory=TIOTestHome for every linked source.
NSString *NSHomeDirectory(void){assert(Root.length);return Root;}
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
                        link(@"bleStateChanged",@"connected",@"glasses-a",nil),link(@"bleStateChanged",@"connected",@"glasses-a",@"true"),link(@"bleStateChanged",@"connected",@"",@YES),@[],NSNull.null])TIOProtocolObserveLink(ignored);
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
    NSLog(@"PASS: the glasses link follows the stock app's link events, unknown until the first");
    // The caption setup for each RayNeo app: the same six keys check E4 sends, and all of them can be saved.
    NSDictionary *setup=@{@"font_size":@2,@"content_width":@100,@"max_lines":@5,@"position":@"center",@"is_display":@YES,@"straight_view":@"original"};
    for(NSString *version in @[@"1.0.21",@"1.0.37"]){
        NSDictionary *own=TIOCaptionDefaultSetup(version);assert([own isEqual:setup]);
        NSDictionary *kept=TIOProtocolSanitize(@"subtitle",@{@"config":own});assert([kept[@"config"] isEqual:own]);
    }
    assert(!TIOCaptionDefaultSetup(@"1.0.22")&&!TIOCaptionDefaultSetup(nil));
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
