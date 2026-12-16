// C41: the three senders that follow RayNeo's own messages (A2UI, crash record, sensor log), with the real pages (Mac Catalyst's
// UIKit) and the real ProtocolContext.m. Each asks for RayNeo's connection when it sends, and none keeps the one the hook showed it:
// off: their features are off, the pages are tapped after RayNeo's traffic went by, 0 calls;
// on:  RayNeo now sends to other glasses than the page's route names: 0 calls; after a disconnect: 0; back again: one call each.
// gate: the names are on as on 1.0.37 one day. RayNeo's traffic goes by while the glasses aren't known: 0 calls. Known, and
// the entry gone again: 0. Known: one each, with the route from before.
// Captions, the fourth that used to keep it: tests/CaptionObserverTests.m.
#import "FeaturesOffHarness.h"
#import <UIKit/UIKit.h>
#import "A2UIProbe.h"
#import "GlassesLogProbe.h"
#import "SyslogPullUI.h"
#import "FlashDumpUI.h"
#import "TIOConfirm.h"
#import "TIOLanguage.h"

BOOL TIOFlashDumpRunning(void){return NO;}
void TIOConfirm(UIViewController *h,NSString *t,NSString *m,NSString *a,BOOL d,void(^go)(void)){(void)h;(void)t;(void)m;(void)a;(void)d;go();}
void TIONotice(UIViewController *h,NSString *t,NSString *m){(void)h;(void)t;(void)m;}
void TIOAttachInfo(UIViewController *vc,NSString *title,NSString *body){(void)vc;(void)title;(void)body;}

// RayNeo sends one message of its own; the hook shows it to ProtocolContext first, then to the three.
static void StockSends(NSString *device,int business){
 NSDictionary *a=@{@"deviceId":device,@"businessId":@(business),@"payload":[FlutterStandardTypedData typedDataWithBytes:TIOA2UIPacket(18,7,@{@"cmd":@"dashboard_config"})]};
 TIOProtocolObserveCall(Plugin,@"rayneonet_sendMessage",a);TIOA2UIObserveCall(Plugin,@"rayneonet_sendMessage",a);TIOGlassesLogObserveCall(Plugin,@"rayneonet_sendMessage",a);TIOSyslogObserveCall(Plugin,@"rayneonet_sendMessage",a);
}
static void Tap(UITableViewController *page,NSInteger section,NSInteger row){[page loadViewIfNeeded];[page tableView:page.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:section]];Spin(0.05);}
static void TapA2UI(void){Tap((UITableViewController *)TIOA2UIController(),0,1);}   // "Read the dashboard"
static void TapSensor(void){Tap((UITableViewController *)TIOSyslogPullController(),0,1);}
static void TapCrash(void){UITableViewController *page=(UITableViewController *)TIOGlassesLogController();[page loadViewIfNeeded];NSUInteger s=[[page valueForKey:@"sections"] indexOfObject:@"record"];CHECK(s!=NSNotFound);Tap(page,(NSInteger)s,1);}
static void None(const char *when){NSUInteger before=Calls.count;TapA2UI();TapSensor();TapCrash();if(Calls.count!=before)fprintf(stderr,"%s: %s\n",when,[Calls componentsJoinedByString:@","].UTF8String);CHECK(Calls.count==before);}

int main(int argc,char **argv){@autoreleasepool{
 CHECK(argc==2&&(!strcmp(argv[1],"off")||!strcmp(argv[1],"on")||!strcmp(argv[1],"gate")));Features=strcmp(argv[1],"off")!=0;Gate=!strcmp(argv[1],"gate");
 CHECK(UIApplication.sharedApplication.applicationState==UIApplicationStateActive);   // no app object here, which reads as active
 None("before any traffic");StockConnects();StockSends(Peer,15);CHECK(TIOProtocolStatusPlugin()==Plugin);
 if(!Features){None("features off");puts("PASS: features off: traffic went by, three taps, 0 calls");return 0;}
 if(Gate){
  None("glasses not known");Known(YES);Known(NO);None("known for a moment");
  Known(YES);TapA2UI();TapSensor();TapCrash();CHECK([Calls isEqual:(@[@"business 15",@"business 16",@"business 11"])]);
  printf("PASS: gate: 0 calls while the glasses are not known, also after they were; one each once they are (%u checks)\n",Checks);return 0;
 }
 // Two pairs of glasses: the routes name the first, RayNeo's connection the second.
 TIOProtocolObserveCall(Plugin,@"rayneonet_sendMessage",@{@"deviceId":@"glasses-2",@"businessId":@20});CHECK([TIOProtocolDevice() isEqual:@"glasses-2"]);None("other glasses");
 StockSends(Peer,15);TIOProtocolObserveCall(Plugin,@"rayneonet_disconnect",@{@"deviceId":Peer});None("after a disconnect");
 // Only one of the three names on: only that page sends.
 StockSends(Peer,15);Only=TIOFeature_music;None("other features only");
 Only=TIOFeature_cards;TapSensor();TapCrash();CHECK(Calls.count==0);TapA2UI();CHECK([Calls isEqual:@[@"business 15"]]);
 Only=TIOFeature_sensorLog;TapCrash();CHECK(Calls.count==1);TapSensor();CHECK(Calls.count==2&&[Calls[1] isEqual:@"business 16"]);
 Only=TIOFeature_crashRecord;TapCrash();CHECK(Calls.count==3&&[Calls[2] isEqual:@"business 11"]);
 printf("PASS: features on: one call each, none to other glasses, after a disconnect or under another name (%u checks)\n",Checks);
}return 0;}
