// The caption page's own code (SubtitleHUD.m) with the real UIKit (Mac Catalyst): what it does with the messages it sees. The two
// Flutter classes, RayNeo's connection and the confirm are the stand-ins below. What it pins, by behaviour:
// - Audio (4 or 0x0e), RayNeo's caption tutorial (0xA3, 0xA4; both ways, no session id) and a session started on the glasses
//   (1, 2) end our session with one exit, and void the confirmation that the glasses are idle.
// - The question and answer about the tutorial (0xA1, 0xA2) do neither.
// - A setup is learned from RayNeo's preview, its accepted answer (also with fields 5 and 6) and its exit.
//   A confirm before that exit gives the preview up: nothing is saved then.
// - Each send goes to the connection RayNeo uses at that moment, none after a disconnect.
// - After a RayNeo session the page's own confirm is enough to start the test again.
// Not shown: the lens, real audio, the real app.
#import <UIKit/UIKit.h>
#import "SubtitleHUD.h"
#import "SubtitleHUDCore.h"
#import "NavigationSubtitleHUD.h"
#import "ProtocolContext.h"
#import "KnownForTests.h"
#import "ResearchUI.h"
#import "TIOConfirm.h"
#include <stdio.h>
#include <stdlib.h>
static unsigned Checks;
#define CHECK(x) do { Checks++; if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();} } while(0)

// ---- Stand-ins --------------------------------------------------------------------------------------------------------------
@interface FlutterStandardTypedData : NSObject
@property NSData *data;
+ (instancetype)typedDataWithBytes:(NSData *)data;
@end
@implementation FlutterStandardTypedData
+ (instancetype)typedDataWithBytes:(NSData *)data{FlutterStandardTypedData *t=[self new];t.data=data;return t;}
@end
@interface FlutterMethodCall : NSObject
@property NSString *method;
@property id arguments;
+ (instancetype)methodCallWithMethodName:(NSString *)method arguments:(id)arguments;
@end
@implementation FlutterMethodCall
+ (instancetype)methodCallWithMethodName:(NSString *)method arguments:(id)arguments{FlutterMethodCall *c=[self new];c.method=method;c.arguments=arguments;return c;}
@end
static NSString *const Glasses=@"glasses-test";
// RayNeo's connection: it keeps our messages. The app's hook shows our own calls to the page as well, so this does too.
@interface Link : NSObject
@property NSMutableArray<NSDictionary *> *sent;
@end
@implementation Link
- (instancetype)init{if((self=[super init]))_sent=[NSMutableArray new];return self;}
- (void)handleMethodCall:(FlutterMethodCall *)call result:(void(^)(id))result{
    NSDictionary *args=call.arguments;TIOSubtitleObserveCall(self,call.method,args);
    CHECK([call.method isEqual:@"rayneonet_sendMessage"]&&[args[@"businessId"] isEqual:@19]&&[args[@"deviceId"] isEqual:Glasses]);
    NSDictionary *e=TIOSubtitleEnvelope([args[@"payload"] data]);CHECK(e!=nil);
    [self.sent addObject:e];result(nil);
}
- (NSArray *)types{return [self.sent valueForKey:@"type"];}
@end
static unsigned Confirms;
void TIOConfirm(UIViewController *from,NSString *title,NSString *message,NSString *action,BOOL destructive,void(^confirmed)(void)){Confirms++;confirmed();}
void TIOStyleResearchTable(UITableViewController *controller){}
void TIOCloseResearch(UIViewController *source){}
BOOL TIOFeatureOn(TIOFeature feature){return YES;} BOOL TIOHostAsksFirst(void){return NO;}   // FeatureList.m's: ProtocolContext.m asks for the captions

// ---- Messages ---------------------------------------------------------------------------------------------------------------
static void Number(NSMutableData *d,uint64_t n){do{uint8_t x=n&127;n>>=7;if(n)x|=128;[d appendBytes:&x length:1];}while(n);}
static void Field(NSMutableData *d,uint64_t tag,NSData *bytes){Number(d,tag<<3|2);Number(d,bytes.length);[d appendData:bytes];}
static NSData *Message(NSUInteger type,NSDictionary *json,NSUInteger sound,BOOL extra){
    NSMutableData *d=[NSMutableData new];Number(d,1<<3);Number(d,1);Number(d,2<<3);Number(d,type);
    if(json)Field(d,3,[NSJSONSerialization dataWithJSONObject:json options:0 error:nil]);
    if(sound)Field(d,4,[NSMutableData dataWithLength:sound]);
    if(extra){Number(d,5<<3);Number(d,7);Number(d,6<<3);Number(d,2);}
    return d;
}
static void AppSends(Link *link,NSString *device,NSInteger business,NSData *payload){
    TIOSubtitleObserveCall(link,@"rayneonet_sendMessage",@{@"deviceId":device,@"businessId":@(business),@"payload":[FlutterStandardTypedData typedDataWithBytes:payload]});
}
static void GlassesSend(NSString *device,NSData *payload){
    NSDictionary *event=@{@"eventType":@"messageReceived",@"message":@{@"deviceId":device,@"businessId":@19,@"payload":payload}};
    TIOProtocolObserveEvent(event);TIOSubtitleObserveEvent(event);
}
static void Spin(NSTimeInterval seconds){[NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];}
static NSString *Phase(void){return TIOSubtitleNavigationStatus()[@"phase"];}
static NSDictionary *Setup(void){return @{@"font_size":@2,@"content_width":@100,@"max_lines":@5,@"position":@"center",@"is_display":@YES,@"straight_view":@"original"};}

// Confirm, start, the answer of the glasses: a live session that waits for text.
static NSString *Ready(Link *link){
    CHECK(TIOSubtitleConfirmIdle());NSUInteger before=link.sent.count;
    NSString *sid=TIOSubtitleLiveCaptionStart();CHECK(sid.length>0);CHECK(link.sent.count==before+1);
    CHECK([link.sent.lastObject[@"type"] isEqual:@7]);
    NSDictionary *start=@{@"sid":sid,@"scope":@"temporary",@"force":@NO,@"config":Setup()};CHECK([link.sent.lastObject[@"json"] isEqual:start]);
    CHECK([Phase() isEqual:@"starting"]);GlassesSend(Glasses,Message(8,@{@"sid":sid,@"code":@1},0,YES));CHECK([Phase() isEqual:@"ready"]);
    return sid;
}

int main(void){@autoreleasepool{
    // Files go to the test's own home only (test.py sets it); an earlier run's setups are removed there.
    const char *home=getenv("CFFIXED_USER_HOME");CHECK(home&&*home);
    CHECK([NSHomeDirectory().stringByResolvingSymlinksInPath isEqual:@(home).stringByResolvingSymlinksInPath]);
    [NSFileManager.defaultManager removeItemAtPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/TurboIOPrivateAddon/ProtocolTemplates-v1"] error:nil];
    CHECK(UIApplication.sharedApplication.applicationState==UIApplicationStateActive);   // no app object here, which reads as active
    Link *a=[Link new],*b=[Link new];
    CHECK(!TIOProtocolDefaultSubtitle()&&TIOProtocolSaveTemplate(@"subtitle",Glasses,@{@"config":Setup()}));
    AppSends(a,Glasses,15,[NSData data]);   // any message of RayNeo's tells us the connection and the glasses

    // 1. A session, one text, then something that takes the lens: start, text, one exit.
    NSDictionary<NSString *,dispatch_block_t> *taken=@{
        @"audio 0x04":^{GlassesSend(Glasses,Message(4,nil,40,NO));},
        @"audio 0x0e":^{GlassesSend(Glasses,Message(0x0e,nil,40,NO));},
        @"tutorial 0xA3 from the glasses":^{GlassesSend(Glasses,Message(0xA3,@{@"business":@"translation"},0,NO));},
        @"tutorial 0xA4 from the glasses":^{GlassesSend(Glasses,Message(0xA4,@{@"business":@"translation"},0,NO));},
        @"tutorial 0xA3 from RayNeo":^{AppSends(a,Glasses,19,Message(0xA3,@{@"business":@"translation"},0,NO));},
        @"tutorial 0xA4 from RayNeo":^{AppSends(a,Glasses,19,Message(0xA4,@{@"business":@"translation"},0,NO));},
        @"start on the glasses, 0x01":^{GlassesSend(Glasses,Message(1,@{@"sid":@"r",@"trigger":@1},0,NO));},
        @"handed to the tutorial, 0x02 code 65":^{GlassesSend(Glasses,Message(2,@{@"sid":@"r",@"code":@65},0,NO));}};
    for(NSString *name in [taken.allKeys sortedArrayUsingSelector:@selector(compare:)]){
        [a.sent removeAllObjects];NSString *sid=Ready(a);CHECK(TIOSubtitleNavigationText(sid,@"hello"));Spin(0.02);
        NSDictionary *text=@{@"sid":sid,@"mode":@3,@"status":@0,@"content":@{@"source_transcript":@"hello"}},*end=@{@"sid":sid,@"reason_code":@10,@"text":@""};
        NSArray *two=@[@7,@5],*three=@[@7,@5,@3];
        CHECK([a.types isEqual:two]&&[a.sent[1][@"json"] isEqual:text]);
        taken[name]();Spin(0.02);
        CHECK([a.types isEqual:three]&&[a.sent[2][@"json"] isEqual:end]);CHECK([Phase() isEqual:@"stopping"]);
        taken[name]();CHECK(a.sent.count==3);   // once more: no second exit
        printf("%s: one exit\n",name.UTF8String);
    }

    // 2. No session, the user has confirmed: the same messages void that, and a new confirm brings it back.
    for(NSString *name in [taken.allKeys sortedArrayUsingSelector:@selector(compare:)]){
        CHECK(TIOSubtitleConfirmIdle());[a.sent removeAllObjects];taken[name]();
        CHECK(!TIOSubtitleLiveCaptionStart()&&a.sent.count==0);CHECK([Phase() isEqual:@"idle"]);
    }
    // RayNeo's home page asks about the tutorial by itself: nothing changes, with or without a session id, before or in a session.
    NSArray<dispatch_block_t> *asked=@[^{AppSends(a,Glasses,19,Message(0xA1,@{@"business":@"translation"},0,NO));},
        ^{AppSends(a,Glasses,19,Message(0xA1,@{@"business":@"transcription",@"sid":@"r"},0,NO));},
        ^{GlassesSend(Glasses,Message(0xA2,@{@"business":@"translation",@"version":@1},0,NO));}];
    CHECK(TIOSubtitleConfirmIdle());for(dispatch_block_t ask in asked)ask();
    NSString *sid=TIOSubtitleLiveCaptionStart();CHECK(sid.length>0);GlassesSend(Glasses,Message(8,@{@"sid":sid,@"code":@2},0,NO));CHECK([Phase() isEqual:@"ready"]);
    NSUInteger before=a.sent.count;for(dispatch_block_t ask in asked)ask();CHECK([Phase() isEqual:@"ready"]&&a.sent.count==before);
    TIOSubtitleNavigationStop(sid,@"done");CHECK([a.sent.lastObject[@"type"] isEqual:@3]);

    // 3. Learning from RayNeo's own preview, for glasses without a setup: start, answer, exit under another id.
    for(NSNumber *code in @[@3,@2]){
        NSString *device=[@"glasses-learn-" stringByAppendingString:code.stringValue];CHECK(TIOSubtitleConfirmIdle());CHECK(!TIOProtocolTemplate(@"subtitle",device));
        NSMutableDictionary *config=[Setup() mutableCopy];config[@"font_size"]=@3;
        AppSends(a,device,19,Message(7,@{@"sid":@"preview",@"scope":@"temporary",@"force":@NO,@"config":config},0,NO));
        GlassesSend(device,Message(8,@{@"sid":@"preview",@"code":code},0,YES));
        AppSends(a,device,19,Message(3,@{@"sid":@"finish",@"reason_code":@10,@"text":@""},0,NO));
        NSDictionary *saved=TIOProtocolTemplate(@"subtitle",device);
        if([code isEqual:@2])CHECK([saved[@"config"] isEqual:config]);else CHECK(saved==nil);
    }
    // With a saved setup: the user confirms before RayNeo's exit, so the saved setup is back in use and the exit must not pass for a
    // learned one. The note tells: the file would hold the same setup again. The next full preview is learned.
    NSString *known=@"glasses-known";CHECK(TIOProtocolSaveTemplate(@"subtitle",known,@{@"config":Setup()}));
    for(NSNumber *early in @[@YES,@NO]){
        NSMutableDictionary *config=[Setup() mutableCopy];config[@"font_size"]=@3;
        AppSends(a,known,19,Message(7,@{@"sid":@"preview",@"scope":@"temporary",@"force":@NO,@"config":config},0,NO));
        GlassesSend(known,Message(8,@{@"sid":@"preview",@"code":@1},0,NO));
        if(early.boolValue)CHECK(TIOSubtitleConfirmIdle());
        NSString *note=TIOSubtitleNavigationStatus()[@"note"];
        AppSends(a,known,19,Message(3,@{@"sid":@"finish",@"reason_code":@10,@"text":@""},0,NO));
        CHECK([TIOSubtitleNavigationStatus()[@"note"] isEqual:note]==early.boolValue);
        NSDictionary *saved=TIOProtocolTemplate(@"subtitle",known),*want=early.boolValue?Setup():config;CHECK([saved[@"config"] isEqual:want]);
    }

    // 4. RayNeo makes a new connection in mid-session and the old one is still there: the next text takes the new one.
    AppSends(a,Glasses,15,[NSData data]);[a.sent removeAllObjects];sid=Ready(a);
    AppSends(b,Glasses,15,[NSData data]);CHECK(TIOSubtitleNavigationText(sid,@"new connection"));
    CHECK(a.sent.count==1&&b.sent.count==1&&[b.sent[0][@"type"] isEqual:@5]);Spin(0.6);   // live captions: half a second between texts
    // After a disconnect nothing goes out, the exit neither, and the page says that the exit isn't confirmed.
    TIOSubtitleObserveCall(b,@"rayneonet_disconnect",@{@"deviceId":Glasses});
    CHECK(!TIOSubtitleNavigationText(sid,@"nobody there"));CHECK(a.sent.count==1&&b.sent.count==1);CHECK([Phase() isEqual:@"uncertain"]);

    // 5. The page after a RayNeo session: confirm (row 2), then start (row 3) sends one setup.
    AppSends(b,Glasses,15,[NSData data]);CHECK(TIOSubtitleConfirmIdle());[b.sent removeAllObjects];
    AppSends(b,Glasses,19,Message(1,@{@"sid":@"r",@"trigger":@1},0,NO));
    UITableViewController *page=(UITableViewController *)TIOSubtitleHUDController();UITableView *table=page.tableView;
    void (^tap)(NSInteger)=^(NSInteger row){[page tableView:table didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:0]];};
    tap(3);CHECK(b.sent.count==0);   // not confirmed yet
    tap(2);CHECK(Confirms==1);tap(3);
    CHECK(b.sent.count==1&&[b.sent[0][@"type"] isEqual:@7]&&[b.sent[0][@"json"][@"config"] isEqual:Setup()]);
    tap(7);CHECK(b.sent.count==2&&[b.sent[1][@"type"] isEqual:@3]);
    printf("caption-observers: PASS (%u checks)\n",Checks);
}return 0;}
