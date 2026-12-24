// Developer > Glasses screenshot with the real UIKit (Mac Catalyst): the page (GlassesShotUI.m), its model (GlassesShot.m) and its sender
// (GlassesShotSend.m) wired as in the app, with stand-ins for RayNeo's connection, the glasses and Photos. What it pins: opening the page
// sends no request for a picture; the reasons why none may be taken are shown and a tap then sends nothing, on older firmware too; a tap sends
// one request under the feature's name, for the eye that is chosen; a picture is shown without smoothing, each pixel of the same size, on
// black; after a try that failed the words say so, and an earlier picture stands under a title that says that it is one; Photos, the share
// sheet and Delete each only after a tap; the wire log gets one line without the picture; the phone's screen stays on only while a try
// runs; leaving the page and the background end it, a page on top does not; and the sender takes nothing but the two messages.
#import <UIKit/UIKit.h>
#import <Photos/Photos.h>
#import "GlassesShot.h"
#import "GlassesShotUI.h"
#import "FlashDump.h"
#import "FlashDumpUI.h"
#import "ProtocolContext.h"
#import "ExperimentalOTAFlash.h"
#import "TDPhoneBridge.h"
#import "TIOConfirm.h"
#import "TIOKit.h"
#import "TIOLanguage.h"
#import "TIOScreenHold.h"
#import "WireLog.h"
#include "diagnostics.h"
#import <CommonCrypto/CommonDigest.h>
#import <objc/runtime.h>
static unsigned Checks;
#define CHECK(x) do{Checks++;if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();}}while(0)
// ---- What the page links to
NSNotificationName const TIOProtocolLinkDidChangeNotification=@"link",TIOProtocolDeviceDidChangeNotification=@"device",TDGlassesStatusDidChangeNotification=@"status";
static TIOProtocolLink Link=TIOProtocolLinkUp;static NSString *Device;static NSDictionary *Stage;static BOOL Copying;static uint32_t Caps;static unsigned CapsAsked;static NSMutableArray<NSData *> *Sent;static NSMutableArray *Notes,*Confirms,*Sheets,*Stored;
TIOProtocolLink TIOProtocolLinkState(void){return Link;}
NSString *TIOProtocolDevice(void){return Device;}
BOOL TIOProtocolSendBusiness(TIOFeature feature,NSInteger business,NSData *payload){CHECK(feature==TIOFeature_screenshot&&business==15);[Sent addObject:payload];return YES;}
NSDictionary *TIOOTAFlashStatus(void){return Stage;}
BOOL TIOFlashDumpRunning(void){return Copying;}
uint32_t TDGlassesCaps(void){return Caps;}
BOOL TDGlassesCapsRefresh(void){CapsAsked++;return YES;}
void TIOWireLogNativeNote(NSString *kind,NSDictionary *fields){[Notes addObject:@[kind,fields]];}
void TIOAttachInfo(UIViewController *vc,NSString *title,NSString *body){(void)vc;CHECK(title.length&&body.length&&![body hasPrefix:@"shot."]);}
static BOOL Agree;
void TIOConfirm(UIViewController *from,NSString *title,NSString *message,NSString *action,BOOL destructive,void(^confirmed)(void)){(void)from;CHECK(destructive&&message.length&&action.length);[Confirms addObject:title];if(Agree)confirmed();}
void TIOChoose(UIViewController *f,NSString *t,NSString *m,NSArray<NSString *> *o,NSInteger s,NSIndexSet *d,void(^c)(NSInteger)){(void)f;(void)t;(void)m;(void)o;(void)s;(void)d;(void)c;}
void TIONotice(UIViewController *f,NSString *t,NSString *m){(void)f;(void)t;(void)m;}
static PHAuthorizationStatus Leave;static BOOL Stores;
@interface Library:NSObject @end
@implementation Library
- (void)performChanges:(dispatch_block_t)changes completionHandler:(void(^)(BOOL,NSError *))done{changes();done(Stores,nil);}
@end
@interface Request:NSObject @end
@implementation Request
- (void)addResourceWithType:(PHAssetResourceType)type data:(NSData *)data options:(id)options{(void)options;CHECK(type==PHAssetResourceTypePhoto);[Stored addObject:data];}
@end
// ---- The page as the table sees it
static UITableViewController *Page;static UINavigationController *Bar;
static NSIndexPath *Find(NSString *row){
 for(NSInteger s=0;s<[Page numberOfSectionsInTableView:Page.tableView];s++)for(NSInteger r=0;r<[Page tableView:Page.tableView numberOfRowsInSection:s];r++){
  NSIndexPath *p=[NSIndexPath indexPathForRow:r inSection:s];if([[Page tableView:Page.tableView cellForRowAtIndexPath:p].accessibilityIdentifier isEqual:[@"glasses-shot-" stringByAppendingString:row]])return p;}
 return nil;
}
static UITableViewCell *Cell(NSString *row){NSIndexPath *p=Find(row);CHECK(p);return [Page tableView:Page.tableView cellForRowAtIndexPath:p];}
static void Words(UIView *v,NSMutableArray *to){if([v isKindOfClass:UILabel.class]&&((UILabel *)v).text.length)[to addObject:((UILabel *)v).text];for(UIView *w in v.subviews)Words(w,to);}
static BOOL Shows(NSString *row,NSString *text){UITableViewCell *c=Cell(row);NSMutableArray *all=[NSMutableArray new];Words(c,all);if(c.accessibilityValue)[all addObject:c.accessibilityValue];return [[all componentsJoinedByString:@"|"] containsString:text];}
static BOOL Says(NSString *row,NSString *key){return Shows(row,TIOText(key));}
static void Tap(NSString *row){NSIndexPath *p=Find(row);CHECK(p);[Page tableView:Page.tableView didSelectRowAtIndexPath:p];}
static void Open(void){Page=(UITableViewController *)TIOGlassesShotController();[Page loadViewIfNeeded];Page.view.frame=CGRectMake(0,0,390,800);[Page beginAppearanceTransition:YES animated:NO];[Page endAppearanceTransition];}
static void Spin(double s){CFRunLoopRunInMode(kCFRunLoopDefaultMode,s,false);}
static NSString *Title(void){NSIndexPath *p=Find(@"picture");return p?[Page tableView:Page.tableView titleForHeaderInSection:p.section]:nil;}
static NSArray *Rows(void){NSMutableArray *a=[NSMutableArray new];for(NSString *k in @[@"status",@"eye",@"take",@"later",@"stop",@"taken",@"picture",@"save",@"share",@"delete"])if(Find(k))[a addObject:k];return a;}
// ---- The glasses
static TDDCommand Last(void){uint8_t raw[32];TDDCommand q;CHECK(Sent.count&&tdd_uncarrier(Sent.lastObject.bytes,Sent.lastObject.length,raw,false)&&tdq_decode(raw,32,&q));return q;}
static NSDictionary *Message(TDDReply r){uint8_t raw[32],out[74];tdr_encode(raw,&r);return @{@"eventType":@"messageReceived",@"message":@{@"deviceId":@"glasses-1",@"businessId":@15,@"payload":[NSData dataWithBytes:out length:tdd_carrier(out,raw,true)]}};}
static void Refuse(uint8_t result){TDDCommand q=Last();CHECK(TIOGlassesShotConsume(Message((TDDReply){.op=TDD_OP_SHOT,.region=q.region,.sequence=q.sequence,.result=result})));}
static NSData *File(unsigned eye){NSMutableData *f=[NSMutableData dataWithLength:TDD_SHOT_FILE_BYTES];uint8_t *b=f.mutableBytes;TDDShotHead h={.eye=(uint8_t)eye,.tries=2};tsc_encode(b,&h);for(unsigned i=64;i<TDD_SHOT_FILE_BYTES;i++)b[i]=(uint8_t)(i*7);return f;}
static NSMutableDictionary *Event(NSString *type){
 TDDCommand q=Last();return [@{@"eventType":type,@"role":@"receiver",@"device":@{@"id":@"glasses-1"},@"taskId":[NSString stringWithFormat:@"74696f64756d703100000007%08x",q.sequence],@"fileName":[NSString stringWithFormat:@"tio-dump1.00000007.%08x.99.0.e848.c0.u0.bin",q.sequence]} mutableCopy];
}
static NSURL *Home(NSString *path){return [[NSURL fileURLWithPath:NSHomeDirectory()] URLByAppendingPathComponent:path];}
static void Deliver(void){   // the answer, a piece on the way with its bytes, and the finished file, as the channel hook hands them on
 TDDCommand q=Last();CHECK(TIOGlassesShotConsume(Message((TDDReply){.op=TDD_OP_SHOT,.region=q.region,.sequence=q.sequence,.session=7,.a=TDD_SHOT_FILE_BYTES,.b=2})));
 NSMutableDictionary *piece=Event(@"fileShareProgress");piece[@"chunkData"]=[NSMutableData dataWithLength:4096];CHECK(TIOGlassesShotConsumeFile(piece));
 NSData *f=File(q.region);unsigned char h[16];CC_MD5(f.bytes,(CC_LONG)f.length,h);NSMutableString *md5=[NSMutableString new];for(int i=0;i<16;i++)[md5 appendFormat:@"%02x",h[i]];
 NSURL *u=[Home(@"tmp/ShareFileRecevier") URLByAppendingPathComponent:md5];CHECK([NSFileManager.defaultManager createDirectoryAtURL:u.URLByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil]&&[f writeToURL:u atomically:NO]);
 NSMutableDictionary *done=Event(@"fileShareSuccess");done[@"filePath"]=u.path;CHECK(TIOGlassesShotConsumeFile(done));Spin(0.05);CHECK(![NSFileManager.defaultManager fileExistsAtPath:u.path]);
}
static BOOL Awake;static NSTimeInterval Later;
static BOOL Held(BOOL on){return Awake==on&&TIOScreenHeld(@"glasses-screenshot")==on;}
static UIImageView *Picture(UIView *v){if([v isKindOfClass:UIImageView.class]&&((UIImageView *)v).image.size.width>=500)return (UIImageView *)v;for(UIView *w in v.subviews){UIImageView *p=Picture(w);if(p)return p;}return nil;}

int main(void){@autoreleasepool{
 Sent=[NSMutableArray new];Notes=[NSMutableArray new];Confirms=[NSMutableArray new];Sheets=[NSMutableArray new];Stored=[NSMutableArray new];Stage=@{@"stage":@0};Caps=TD_CAPS_SENT;
 [NSFileManager.defaultManager removeItemAtURL:Home(@"Library/Application Support/TurboIOPrivateAddon/Screenshot") error:nil];TIOScreenHoldSetFlag(^BOOL{return Awake;},^(BOOL on){Awake=on;});
 Library *library=[Library new];Request *request=[Request new];
 method_setImplementation(class_getClassMethod(PHPhotoLibrary.class,@selector(sharedPhotoLibrary)),imp_implementationWithBlock(^(id c){(void)c;return library;}));
 method_setImplementation(class_getClassMethod(PHAssetCreationRequest.class,@selector(creationRequestForAsset)),imp_implementationWithBlock(^(id c){(void)c;return request;}));
 method_setImplementation(class_getClassMethod(PHPhotoLibrary.class,@selector(requestAuthorizationForAccessLevel:handler:)),imp_implementationWithBlock(^(id c,PHAccessLevel l,void(^h)(PHAuthorizationStatus)){(void)c;CHECK(l==PHAccessLevelAddOnly);h(Leave);}));
 method_setImplementation(class_getInstanceMethod(UIViewController.class,@selector(presentViewController:animated:completion:)),imp_implementationWithBlock(^(id me,UIViewController *vc,BOOL a,dispatch_block_t d){(void)me;(void)a;(void)d;[Sheets addObject:vc];}));

 // Opening sends nothing for a picture; unknown abilities are asked for with the status question alone.
 TIOGlassesShotStart();Open();CHECK(!Sent.count&&Held(NO)&&[Rows() isEqual:(@[@"eye",@"take",@"later"])]&&Says(@"take",@"shot.problem.away")&&!CapsAsked);
 Device=@"glasses-1";Caps=0;Open();CHECK(CapsAsked==1&&!Sent.count&&Says(@"take",@"shot.problem.asking"));
 // Old firmware, a start with our features off, and everything else in the way: the page says it, and a tap sends nothing.
 struct {uint32_t caps;const char *why;} old[]={{TD_CAPS_SENT&~TD_CAP_SCREENSHOT,"firmware"},{TD_CAPS_TMG24,"firmware"},{TD_CAPS_SENT&~(TD_CAP_SCREENSHOT|TD_CAP_BOARD),"off"}};
 for(unsigned i=0;i<3;i++){Caps=old[i].caps;CHECK(Says(@"take",[@"shot.problem." stringByAppendingString:@(old[i].why)]));for(NSString *k in @[@"take",@"later"]){CHECK(Cell(k).selectionStyle==UITableViewCellSelectionStyleNone);Tap(k);}Spin(0.3);CHECK(!Sent.count&&!Find(@"stop")&&!Notes.count);}
 Caps=TD_CAPS_SENT;Link=TIOProtocolLinkDown;CHECK(Says(@"take",@"shot.problem.away"));Link=TIOProtocolLinkUp;Copying=YES;CHECK(Says(@"take",@"shot.problem.copying")&&Says(@"take",@"shot.take")&&!Says(@"later",@"shot.problem.copying"));Tap(@"take");Copying=NO;
 for(NSDictionary *stage in @[@{@"stage":@1},@{}]){Stage=stage;CHECK(Says(@"take",@"shot.problem.installing"));Tap(@"take");Tap(@"later");}Stage=@{@"stage":@0};CHECK(!Sent.count);

 // A picture: one tap, one request, the left eye.
 Tap(@"take");CHECK(Sent.count==1&&Last().op==TDD_OP_SHOT&&Last().region==TDD_EYE_LEFT&&Held(YES)&&[Rows() isEqual:(@[@"status",@"stop"])]&&Says(@"status",@"shot.state.taking"));Awake=NO;Spin(0.6);CHECK(Held(YES));
 Deliver();CHECK(Sent.count==1&&Held(NO)&&[Rows() isEqual:(@[@"eye",@"take",@"later",@"taken",@"picture",@"save",@"share",@"delete"])]&&[Title() isEqual:TIOText(@"shot.picture")]&&Says(@"taken",@"shot.eye.left"));
 CHECK(Notes.count==1&&[Notes[0][0] isEqual:@"screenshot taken"]&&[Notes[0][1][@"result"] isEqual:@"ok"]);for(id v in [Notes[0][1] allValues])CHECK([v isKindOfClass:NSString.class]?[v length]<20:[v isKindOfClass:NSNumber.class]);
 // On black, unsmoothed, each pixel as many whole screen pixels as fit; read out with its eye and time.
 UITableViewCell *c=Cell(@"picture");UIImageView *v=Picture(c);CHECK(v&&[c.contentView.backgroundColor isEqual:TIODesignColor(TIODesignColorLensBlack)]&&Find(@"picture").row==1&&[v.layer.magnificationFilter isEqual:kCAFilterNearest]&&[v.layer.minificationFilter isEqual:kCAFilterNearest]&&v.image.size.width==540&&v.image.size.height==220);
 for(NSNumber *room in @[@358,@288,@200]){
  CGFloat w=room.doubleValue,scale=c.traitCollection.displayScale;CGSize size=[c systemLayoutSizeFittingSize:CGSizeMake(w,0) withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel];c.frame=CGRectMake(0,0,w,size.height);[c setNeedsLayout];[c layoutIfNeeded];
  CGFloat times=v.bounds.size.width*scale/540;CHECK(v.bounds.size.width<=w+0.01&&fabs(v.bounds.size.height*540/220-v.bounds.size.width)<1.5&&(w*scale<540||fabs(times-round(times))<0.01)&&size.height>=v.bounds.size.height);}
 CHECK([c.accessibilityElements isEqual:@[v]]&&v.isAccessibilityElement&&[v.accessibilityLabel containsString:TIOText(@"shot.eye.left")]&&v.accessibilityValue.length);

 // A try that fails: the page says why, and the picture from before is called an earlier one.
 Tap(@"take");CHECK(![Rows() containsObject:@"picture"]);Refuse(TDD_R_SCREEN_OFF);CHECK([Rows().firstObject isEqual:@"status"]&&Says(@"status",@"shot.state.failed")&&Says(@"status",@"shot.problem.screenOff")&&[Title() isEqual:TIOText(@"shot.earlier")]&&Held(NO));
 CHECK(Notes.count==2&&[Notes[1][0] isEqual:@"screenshot failed"]&&[Notes[1][1][@"result"] isEqual:@"screenOff"]);
 // The page opened again after that still says so.
 Open();CHECK(Says(@"status",@"shot.problem.screenOff")&&[Title() isEqual:TIOText(@"shot.earlier")]);

 // The other eye, chosen on its list. A page on top of this one ends no try.
 Bar=[[UINavigationController alloc]initWithRootViewController:Page];Tap(@"eye");TIOKitChoiceController *list=(id)Bar.topViewController;CHECK([list isKindOfClass:TIOKitChoiceController.class]&&list.model.current==0&&list.model.choices.count==2);[list loadViewIfNeeded];[list tableView:list.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
 CHECK(Says(@"eye",@"shot.eye.right"));Open();NSUInteger sent=Sent.count;Tap(@"take");CHECK(Sent.count==sent+1&&Last().region==TDD_EYE_RIGHT);[Page beginAppearanceTransition:NO animated:NO];[Page endAppearanceTransition];CHECK(Held(YES)&&Sent.count==sent+1);
 [Page beginAppearanceTransition:YES animated:NO];[Page endAppearanceTransition];Deliver();CHECK(!Find(@"status")&&[Title() isEqual:TIOText(@"shot.picture")]&&Says(@"taken",@"shot.eye.right"));

 // Photos, the share sheet and Delete: nothing by itself, each from its tap.
 CHECK(!Stored.count&&!Sheets.count&&!Confirms.count);NSData *png=[NSData dataWithContentsOfURL:Home(@"Library/Application Support/TurboIOPrivateAddon/Screenshot/last.png")];
 Leave=PHAuthorizationStatusDenied;Tap(@"save");Spin(0.05);CHECK(!Stored.count&&Says(@"save",@"shot.save.denied"));
 Leave=PHAuthorizationStatusAuthorized;Tap(@"save");Spin(0.05);CHECK(Stored.count==1&&[Stored[0] isEqual:png]&&Says(@"save",@"shot.save.failed"));Stores=YES;Tap(@"save");Spin(0.05);CHECK(Stored.count==2&&Says(@"save",@"shot.save.done"));
 Tap(@"share");CHECK(Sheets.count==1&&[Sheets[0] isKindOfClass:UIActivityViewController.class]);
 Tap(@"delete");CHECK(Confirms.count==1&&Find(@"picture"));Agree=YES;Tap(@"delete");CHECK(Confirms.count==2&&!Find(@"picture")&&![NSFileManager.defaultManager fileExistsAtPath:Home(@"Library/Application Support/TurboIOPrivateAddon/Screenshot").path]);

 // In 5 seconds: the count, and Stop before anything went out.
 sent=Sent.count;Tap(@"later");CHECK(Sent.count==sent&&Held(YES)&&[Rows() isEqual:(@[@"status",@"stop"])]);NSString *format=TIOText(@"shot.state.counting"),*five=[NSString stringWithFormat:format,5u],*three=[NSString stringWithFormat:format,3u];
 CHECK(Shows(@"status",five));Spin(2.6);CHECK(Shows(@"status",three)&&Sent.count==sent);Tap(@"stop");CHECK(Held(NO)&&Says(@"status",@"shot.problem.stopped"));Spin(3);CHECK(Sent.count==sent);
 Tap(@"later");Spin(5.6);CHECK(Sent.count==sent+1&&Last().op==TDD_OP_SHOT);Refuse(TDD_R_LOCKED);CHECK(Says(@"status",@"shot.problem.locked"));

 // An interruption is none; the background ends a try, and so does a lost link.
 NSNotificationCenter *center=NSNotificationCenter.defaultCenter;Tap(@"take");[center postNotificationName:UIApplicationWillResignActiveNotification object:nil];CHECK(Held(YES));
 [center postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];CHECK(Held(NO)&&Says(@"status",@"shot.problem.stopped"));[center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];Spin(0.05);
 Tap(@"take");Link=TIOProtocolLinkDown;[center postNotificationName:TIOProtocolLinkDidChangeNotification object:nil];Spin(0.05);CHECK(Held(NO)&&Says(@"status",@"shot.problem.dropped"));Link=TIOProtocolLinkUp;
 // Leaving the page: the glasses are told. Without a window UIKit runs no pop, so the page's class is swapped for one that says it is being popped.
 Tap(@"take");TDDCommand q=Last();CHECK(TIOGlassesShotConsume(Message((TDDReply){.op=TDD_OP_SHOT,.region=q.region,.sequence=q.sequence,.session=9,.a=TDD_SHOT_FILE_BYTES,.b=1})));sent=Sent.count;
 Class page=object_getClass(Page),moving=objc_allocateClassPair(page,"GlassesShotPageLeaving",0);class_addMethod(moving,@selector(isMovingFromParentViewController),imp_implementationWithBlock(^BOOL(id me){(void)me;return YES;}),"B@:");objc_registerClassPair(moving);
 object_setClass(Page,moving);[Page beginAppearanceTransition:NO animated:NO];[Page endAppearanceTransition];object_setClass(Page,page);CHECK(Held(NO)&&Sent.count==sent+1&&Last().op==TDD_OP_CANCEL&&Last().session==9);

 // 24 hours: the picture goes while the app lives on, whether it comes back to the front, only hears from the glasses, or shows the page all the time.
 NSURL *last=Home(@"Library/Application Support/TurboIOPrivateAddon/Screenshot/last.png");BOOL (^kept)(void)=^{return [NSFileManager.defaultManager fileExistsAtPath:last.path];};
 method_setImplementation(class_getClassMethod(NSDate.class,@selector(date)),imp_implementationWithBlock(^NSDate *(id c){(void)c;return [NSDate dateWithTimeIntervalSinceReferenceDate:CFAbsoluteTimeGetCurrent()+Later];}));
 for(unsigned way=0;way<4;way++){
  Open();Tap(@"take");Deliver();CHECK(Find(@"picture")&&kept());[Page beginAppearanceTransition:NO animated:NO];[Page endAppearanceTransition];if(way==3)[Page beginAppearanceTransition:YES animated:NO],[Page endAppearanceTransition];
  void (^happens)(void)=^{
   if(way==0){[center postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];[center postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];}
   else if(way<3)[center postNotificationName:way==1?TDGlassesStatusDidChangeNotification:TIOProtocolLinkDidChangeNotification object:nil];
   Spin(way==3?3.3:0.05);};
  Later+=23*3600;happens();CHECK(Find(@"picture")&&kept());Later+=2*3600;happens();CHECK(!kept()&&!Find(@"picture"));
 }

 // The flash copy's own messages and files are not the screenshot's.
 CHECK(!TIOGlassesShotConsume(Message((TDDReply){.op=TDD_OP_HELLO,.sequence=1,.session=1,.a=TDD_REGIONS,.b=TDD_SEGMENT_MAX}))&&!TIOGlassesShotConsumeFile(@{@"eventType":@"fileShareSuccess",@"role":@"receiver",@"taskId":@"74696f64756d70310000000100000001",@"fileName":@"tio-dump1.00000001.00000001.6.0.200000.c0.u0.bin"}));
 // The sender: a SHOT or a CANCEL, for the glasses connected now, only while nothing is installed or copied, only on the main thread.
 NSData *(^wire)(TDDCommand)=^(TDDCommand k){uint8_t raw[32],out[74];tdq_encode(raw,&k);return [NSData dataWithBytes:out length:tdd_carrier(out,raw,false)];};
 NSData *take=wire((TDDCommand){.op=TDD_OP_SHOT,.sequence=1}),*end=wire((TDDCommand){.op=TDD_OP_CANCEL,.sequence=1,.session=1});[Sent removeAllObjects];CHECK(TIOGlassesShotSend(take,Device)&&TIOGlassesShotSend(end,Device)&&Sent.count==2);
 for(NSData *no in @[wire((TDDCommand){.op=TDD_OP_HELLO,.sequence=1}),wire((TDDCommand){.op=TDD_OP_REGION,.sequence=1,.session=1}),wire((TDDCommand){.op=TDD_OP_SEGMENT,.sequence=1,.session=1,.region=6,.length=2048}),NSData.data,[take subdataWithRange:NSMakeRange(0,73)],(NSData *)@"x"])CHECK(!TIOGlassesShotSend(no,Device));
 CHECK(!TIOGlassesShotSend(take,@"glasses-2")&&!TIOGlassesShotSend(take,(id)nil));for(NSDictionary *stage in @[@{@"stage":@1},@{@"stage":@2},@{}]){Stage=stage;CHECK(!TIOGlassesShotSend(take,Device)&&!TIOGlassesShotSend(end,Device));}Stage=@{@"stage":@0};
 Copying=YES;CHECK(!TIOGlassesShotSend(take,Device));Copying=NO;__block BOOL off=YES;dispatch_semaphore_t done=dispatch_semaphore_create(0);[NSThread detachNewThreadWithBlock:^{off=TIOGlassesShotSend(take,Device);dispatch_semaphore_signal(done);}];dispatch_semaphore_wait(done,DISPATCH_TIME_FOREVER);CHECK(!off&&Sent.count==2);
 printf("GlassesShotPageTests: PASS (%u checks)\n",Checks);
}return 0;}
