// C40: on a host without features no sender of ours gets RayNeo's connection (ProtocolContext.m, unchanged source).
// argv: off | on. Every sender takes the connection from TIOProtocolPlugin() and hands its message to it, eight of them through
// TIOProtocolSendBusiness. With features off there is no connection and 0 calls go out; with features on each message is one call,
// as on the 1.0.21 app before C40. What the stock app tells us (device, link) is the same on both.
#import "FeaturesOffHarness.h"
int main(int argc,char **argv){@autoreleasepool{
 CHECK(argc==2&&(!strcmp(argv[1],"off")||!strcmp(argv[1],"on")));Features=!strcmp(argv[1],"on");
 CHECK(!TIOProtocolPlugin()&&!TIOProtocolStatusPlugin());   // nothing before the stock app used the connection
 StockConnects();
 CHECK(TIOProtocolPlugin()==(Features?Plugin:nil));
 CHECK(TIOProtocolStatusPlugin()==Plugin&&[TIOProtocolRoute(15) isEqual:(@{@"deviceId":Peer,@"businessId":@15})]);   // for Glasses runtime
 // The eight callers of the shared function and what they send, all on business 15.
 NSArray<NSString *> *callers=@[@"language (LanguageFlagRuntime.m)",@"music switch question (MediaRuntime.m)",@"music remote command (MediaRuntime.m)",@"music counters question (MediaRuntime.m)",
  @"lock question (GlassesLockUI.m)",@"battery question (BatteryInfoUI.m)",@"wake-up setting (ClenchLabUI.m)",@"flash copy command (FlashDumpUI.m)"];
 NSUInteger sent=0;
 for(NSString *caller in callers){
  NSData *message=[caller dataUsingEncoding:NSUTF8StringEncoding];NSUInteger before=Calls.count;
  CHECK(TIOProtocolSendBusiness(15,message)==Features);CHECK(Calls.count-before==(Features?1:0));
  if(Features){CHECK([Calls.lastObject isEqual:@"business 15"]&&[Payloads.lastObject isEqual:message]);sent++;}
 }
 CHECK(sent==(Features?callers.count:0));
 // The installer reading (InstallerCheck.m) brings the status connection itself: the one other way out, the same on both. No connection, no call.
 {NSData *request=[@"installer" dataUsingEncoding:NSUTF8StringEncoding];NSUInteger before=Calls.count;CHECK(TIOProtocolDeliver(TIOProtocolStatusPlugin(),15,request)&&Calls.count==before+1&&[Calls.lastObject isEqual:@"business 15"]&&[Payloads.lastObject isEqual:request]);
  CHECK(TIOProtocolDeliver(TIOProtocolPlugin(),15,request)==Features&&!TIOProtocolDeliver(nil,15,request));}
 // After a drop nobody has the connection, the status question included; a new stock call brings it back the same way.
 TIOProtocolObserveCall(Plugin,@"rayneonet_disconnect",@{@"deviceId":Peer});CHECK(!TIOProtocolPlugin()&&!TIOProtocolStatusPlugin()&&!TIOProtocolDevice());
 CHECK(!TIOProtocolSendBusiness(15,[NSData dataWithBytes:"x" length:1]));
 StockConnects();CHECK(TIOProtocolPlugin()==(Features?Plugin:nil)&&TIOProtocolStatusPlugin()==Plugin);
 printf("PASS: features %s: %lu messages of %lu senders reached the connection (%u checks)\n",argv[1],(unsigned long)Calls.count,(unsigned long)callers.count,Checks);
}return 0;}
