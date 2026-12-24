// A sender whose feature is off on this host gets no connection (ProtocolContext.m, unchanged source).
// argv: off | on. Every sender takes the connection under its feature's name from TIOProtocolPlugin() and hands its message to it,
// some of them through TIOProtocolSendBusiness. Off: only the recorder's names are on, as on 1.0.37 at the start, and 0 calls go out;
// on: each message is one call, and then with one name on at a time only that name's senders get through.
// gate: every name is on as on 1.0.37 one day, and the glasses are not known: 0 calls, and no device for anyone. Known: as on. Their
// entry goes: 0 again, in the same run. Other glasses, a disconnect and the question what still runs there: see Gates().
// What the stock app tells us (device, link) is the same in all cases.
#import "FeaturesOffHarness.h"
static BOOL Recorder(TIOFeature f){return f==TIOFeature_base||f==TIOFeature_status;}
// The connection goes to exactly the names that are on.
static NSUInteger Posts;
static void Drained(void){Spin(0.02);}
static NSUInteger SendAll(void){NSUInteger before=Calls.count;for(TIOFeature f=0;f<TIOFeatureCount;f++)(void)TIOProtocolSendBusiness(f,15,[NSData dataWithBytes:"x" length:1]);return Calls.count-before;}
static void Shut(void){CHECK(!TIOGlassesOpen()&&!TIOProtocolDevice()&&!TIOProtocolRoute(15));for(TIOFeature f=0;f<TIOFeatureCount;f++)CHECK(!TIOProtocolPlugin(f));CHECK(SendAll()==0);}
static void Free(NSString *device){CHECK(TIOGlassesOpen()&&[TIOProtocolDevice() isEqual:device]&&[TIOProtocolConnectedDevice() isEqual:device]);for(TIOFeature f=0;f<TIOFeatureCount;f++)CHECK(TIOProtocolPlugin(f)==Plugin);}
static void Goes(NSString *device){TIOProtocolObserveCall(Plugin,@"rayneonet_sendMessage",@{@"deviceId":device,@"businessId":@20});Drained();}
static void Gates(void){
 id token=[NSNotificationCenter.defaultCenter addObserverForName:TIOProtocolDeviceDidChangeNotification object:nil queue:nil usingBlock:^(NSNotification *n){(void)n;Posts++;}];
 // What runs on the glasses is asked while the features still see them, and only when the gate closes on them.
 __block BOOL runs=NO;__block NSUInteger asked=0;TIOGlassesSetBusyCheck(^BOOL{asked++;CHECK(TIOGlassesOpen()&&TIOProtocolDevice());return runs;});
 StockConnects();Drained();CHECK(Posts==1);Shut();CHECK([TIOProtocolConnectedDevice() isEqual:Peer]&&TIOProtocolStatusPlugin()==Plugin);
 // The installer reading brings the status connection and its own filter (InstallerCheck.m): it reaches glasses that aren't known.
 {NSUInteger before=Calls.count;CHECK(TIOProtocolDeliver(TIOProtocolStatusPlugin(),15,[NSData dataWithBytes:"x" length:1])&&Calls.count==before+1);}
 // An answer to a question nobody tapped opens nothing. A tapped one does, and everyone who listens for the glasses hears it.
 [TIOGlassesKnown.shared answered:Peer build:[@"" stringByPaddingToLength:64 withString:@"4" startingAtIndex:0] tapped:NO linkSeen:YES];Drained();CHECK(Posts==1);Shut();
 Known(YES);Drained();CHECK(Posts==2);Free(Peer);CHECK(SendAll()==TIOFeatureCount&&asked==0);
 Known(YES);Drained();CHECK(Posts==2);   // the same answer again changes nothing
 // An entry of other glasses says nothing about these, and theirs says nothing about others.
 [TIOGlassesKnown.shared forget:@"glasses-2"];Drained();CHECK(Posts==2&&TIOGlassesOpen());
 Known(NO);Drained();CHECK(Posts==3&&asked==1&&!TIOGlassesBusyAtClosing());Shut();
 Known(YES);Goes(@"glasses-2");CHECK(asked==2&&!TIOGlassesBusyAtClosing());Shut();Goes(Peer);Free(Peer);CHECK(asked==2);
 // Another OS version than the one the entry was made with closes it at once.
 [TIOGlassesKnown.shared versionRead:@"Strix OS 1.0.7.22" pair:Peer];CHECK(TIOGlassesOpen());[TIOGlassesKnown.shared versionRead:@"Strix OS 1.0.6.11" pair:Peer];CHECK(asked==3);Shut();Known(YES);
 // RayNeo disconnects: no device, as ever; nobody is asked. Known glasses need no tap when they are back, and none after a restart.
 TIOProtocolObserveCall(Plugin,@"rayneonet_disconnect",@{@"deviceId":Peer});Shut();CHECK(!TIOProtocolConnectedDevice()&&asked==3);Known(NO);Known(YES);CHECK(asked==3);
 Drained();NSUInteger before=Posts;StockConnects();Drained();Free(Peer);CHECK(Posts==before+1);
 // RayNeo disconnects another pair: the gate stays open for the pair in use, and nobody is told or asked.
 TIOProtocolObserveCall(Plugin,@"rayneonet_disconnect",@{@"device":@{@"id":@"glasses-2"}});Drained();Free(Peer);CHECK(Posts==before+1&&asked==3);
 // Something still runs when an install is authorized: kept for this run, also when the gate opens again.
 runs=YES;[TIOGlassesKnown.shared forgetAll];CHECK(asked==4&&TIOGlassesBusyAtClosing());Shut();runs=NO;Known(YES);CHECK(TIOGlassesOpen()&&TIOGlassesBusyAtClosing());
 [NSNotificationCenter.defaultCenter removeObserver:token];
 printf("PASS: the gate: 0 calls to glasses that are not known, one per name once they are (%u checks)\n",Checks);
}
static void Names(id connection){for(TIOFeature f=0;f<TIOFeatureCount;f++)CHECK(TIOProtocolPlugin(f)==(Recorder(f)||(Features&&(Only<0||f==Only))?connection:nil));}
int main(int argc,char **argv){@autoreleasepool{
 CHECK(argc==2&&(!strcmp(argv[1],"off")||!strcmp(argv[1],"on")||!strcmp(argv[1],"gate")));Features=strcmp(argv[1],"off")!=0;Gate=!strcmp(argv[1],"gate");
 if(Gate){Gates();return 0;}
 Names(nil);CHECK(!TIOProtocolStatusPlugin());   // nothing before the stock app used the connection
 StockConnects();if(!Features)Known(YES);   // off is the names' doing here, not the gate's
 Names(Plugin);
 CHECK(TIOProtocolStatusPlugin()==Plugin&&[TIOProtocolRoute(15) isEqual:(@{@"deviceId":Peer,@"businessId":@15})]);   // for Glasses runtime
 // The callers of the shared function and what they send, all on business 15 but the heading command, which is on stock's 0x58.
 NSArray<NSString *> *callers=@[@"language (LanguageFlagRuntime.m)",@"music switch question (MediaRuntime.m)",@"music remote command (MediaRuntime.m)",@"music counters question (MediaRuntime.m)",
  @"lock question (GlassesLockUI.m)",@"battery question (BatteryInfoUI.m)",@"wake-up setting (ClenchLabUI.m)",@"flash copy command (FlashDumpUI.m)",@"shell request (GlassesShellSend.m)",@"heading command (HeadingProbeSend.m)",@"screenshot request (GlassesShotSend.m)",@"dashboard layout (BoardSend.m)"];
 const TIOFeature names[]={TIOFeature_glassesLanguage,TIOFeature_music,TIOFeature_music,TIOFeature_music,TIOFeature_lock,TIOFeature_battery,TIOFeature_clench,TIOFeature_flashCopy,TIOFeature_glassesShell,TIOFeature_headingProbe,TIOFeature_screenshot,TIOFeature_board};CHECK(callers.count==sizeof names/sizeof names[0]);
 NSUInteger sent=0;
 for(NSUInteger i=0;i<callers.count;i++){
  NSData *message=[callers[i] dataUsingEncoding:NSUTF8StringEncoding];NSUInteger before=Calls.count;
  int business=names[i]==TIOFeature_headingProbe?0x58:15;CHECK(TIOProtocolSendBusiness(names[i],business,message)==Features);CHECK(Calls.count-before==(Features?1:0));
  if(Features){CHECK([Calls.lastObject isEqual:([NSString stringWithFormat:@"business %d",business])]&&[Payloads.lastObject isEqual:message]);sent++;}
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
