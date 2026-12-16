// C41: a sender whose feature is off on this host gets no connection (ProtocolContext.m, unchanged source).
// argv: off | on. Every sender takes the connection under its feature's name from TIOProtocolPlugin() and hands its message to it,
// eight of them through TIOProtocolSendBusiness. Off: only the recorder's names are on, as on 1.0.37 at the start, and 0 calls go out;
// on: each message is one call, as on the 1.0.21 app, and then with one name on at a time only that name's senders get through.
// What the stock app tells us (device, link) is the same in all cases.
#import "FeaturesOffHarness.h"
static BOOL Recorder(TIOFeature f){return f==TIOFeature_base||f==TIOFeature_status;}
// The connection goes to exactly the names that are on.
static void Names(id connection){for(TIOFeature f=0;f<TIOFeatureCount;f++)CHECK(TIOProtocolPlugin(f)==(Recorder(f)||(Features&&(Only<0||f==Only))?connection:nil));}
int main(int argc,char **argv){@autoreleasepool{
 CHECK(argc==2&&(!strcmp(argv[1],"off")||!strcmp(argv[1],"on")));Features=!strcmp(argv[1],"on");
 Names(nil);CHECK(!TIOProtocolStatusPlugin());   // nothing before the stock app used the connection
 StockConnects();
 Names(Plugin);
 CHECK(TIOProtocolStatusPlugin()==Plugin&&[TIOProtocolRoute(15) isEqual:(@{@"deviceId":Peer,@"businessId":@15})]);   // for Glasses runtime
 // The eight callers of the shared function and what they send, all on business 15.
 NSArray<NSString *> *callers=@[@"language (LanguageFlagRuntime.m)",@"music switch question (MediaRuntime.m)",@"music remote command (MediaRuntime.m)",@"music counters question (MediaRuntime.m)",
  @"lock question (GlassesLockUI.m)",@"battery question (BatteryInfoUI.m)",@"wake-up setting (ClenchLabUI.m)",@"flash copy command (FlashDumpUI.m)"];
 const TIOFeature names[]={TIOFeature_glassesLanguage,TIOFeature_music,TIOFeature_music,TIOFeature_music,TIOFeature_lock,TIOFeature_battery,TIOFeature_clench,TIOFeature_flashCopy};CHECK(callers.count==sizeof names/sizeof names[0]);
 NSUInteger sent=0;
 for(NSUInteger i=0;i<callers.count;i++){
  NSData *message=[callers[i] dataUsingEncoding:NSUTF8StringEncoding];NSUInteger before=Calls.count;
  CHECK(TIOProtocolSendBusiness(names[i],15,message)==Features);CHECK(Calls.count-before==(Features?1:0));
  if(Features){CHECK([Calls.lastObject isEqual:@"business 15"]&&[Payloads.lastObject isEqual:message]);sent++;}
 }
 CHECK(sent==(Features?callers.count:0));
 // The installer reading (InstallerCheck.m) brings the status connection itself: the one other way out, the same on both. No connection, no call.
 {NSData *request=[@"installer" dataUsingEncoding:NSUTF8StringEncoding];NSUInteger before=Calls.count;CHECK(TIOProtocolDeliver(TIOProtocolStatusPlugin(),15,request)&&Calls.count==before+1&&[Calls.lastObject isEqual:@"business 15"]&&[Payloads.lastObject isEqual:request]);
  CHECK(TIOProtocolDeliver(TIOProtocolPlugin(TIOFeature_music),15,request)==Features&&!TIOProtocolDeliver(nil,15,request));}
 if(Features){
  for(Only=0;Only<TIOFeatureCount;Only++){
   Names(Plugin);
   for(NSUInteger i=0;i<callers.count;i++){NSUInteger before=Calls.count;BOOL mine=names[i]==Only;CHECK(TIOProtocolSendBusiness(names[i],15,[NSData dataWithBytes:"x" length:1])==mine);CHECK(Calls.count-before==(mine?1:0));}
  }
  Only=-1;
 }
 // After a drop nobody has the connection, the status question included; a new stock call brings it back the same way.
 TIOProtocolObserveCall(Plugin,@"rayneonet_disconnect",@{@"deviceId":Peer});Names(nil);CHECK(!TIOProtocolStatusPlugin()&&!TIOProtocolDevice());
 for(TIOFeature f=0;f<TIOFeatureCount;f++)CHECK(!TIOProtocolSendBusiness(f,15,[NSData dataWithBytes:"x" length:1]));
 StockConnects();Names(Plugin);CHECK(TIOProtocolStatusPlugin()==Plugin);
 printf("PASS: features %s: %lu messages of %lu senders reached the connection (%u checks)\n",argv[1],(unsigned long)Calls.count,(unsigned long)callers.count,Checks);
}return 0;}
