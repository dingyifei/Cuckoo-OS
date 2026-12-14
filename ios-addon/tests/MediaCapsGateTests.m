// TMG24 music from any app on a TMG23 (caps without TD_CAP_PHONE_MEDIA): the app's runtime (MediaRuntime.m, unchanged) says
// unsupported, the source stays unavailable and no TMS: request goes to the glasses, also with the switch stored on and on
// reconnects, where the caps are learned again from a new status (one ask, answered). With bit 15 the same runtime asks.
// The Music screen's "Music from any app" section is only present on supported glasses in wire-log builds; MusicUI.m does not build on
// the host, so that rule is checked in its source text (argv[1]). Virtual time (MediaRuntimeHarness.h): no waits.
#import "MediaRuntimeHarness.h"
#import "TIOLanguage.h"

static void SectionRule(const char *path){
 NSString *src=[NSString stringWithContentsOfFile:@(path) encoding:NSUTF8StringEncoding error:nil];CHECK(src.length);
 // Exactly one place adds the section, and it is guarded by TIOMediaSupported().
 NSString *add=@"[list addObject:@(TMMusicSectionAnyApp)]";
 CHECK([src componentsSeparatedByString:add].count==2);
 BOOL gated=[src containsString:[NSString stringWithFormat:@"#if TIO_WIRE_LOG\n    if (TIOMediaSupported()) %@;\n    [list addObject:@(TMMusicSectionFeedLog)];\n#endif",add]];
 printf("toggle gated by wire-log build and caps: %d\n",gated);CHECK(gated);
 // A glasses song (signed in to Spotify or not) is the song row and the status, no controls; signed out without one, the
 // status alone; a Spotify song keeps its controls row.
 BOOL statusOnly=[src containsString:@"case TMMusicSectionNowPlaying: return self.glassesSong ? 2 : (TMSpotifyAuth.shared.signedIn ? 3 : 1);"]&&
  [src containsString:@"if (self.glassesSong ? r == 1 : !signedIn) r = 2;"]&&
  [src containsString:@"- (BOOL)glassesSong { return TMPlayer.shared.glassesSource; }"]&&
  [src containsString:@"0 : [self tableView:self.tableView numberOfRowsInSection:now];"];
 BOOL signedOutOnly=[src containsString:@"#if !TIO_WIRE_LOG\n        NSString *diagnosis = !signedIn && TIOMediaSupported() ?"];
 NSRange refresh=[src rangeOfString:@"- (void)refreshNowPlayingRows {"],partial=[src rangeOfString:@"[self.tableView reloadSections:"];
 NSString *beforePartial=[src substringWithRange:NSMakeRange(refresh.location,partial.location-refresh.location)];
 BOOL rebuild=[src containsString:@"self.previousNeedsFeedStatus = [self needsFeedStatus];"]&&
  [beforePartial containsString:@"[self needsFeedStatus] != self.previousNeedsFeedStatus) {\n        [self syncStructureAndReload];\n        return;"];
 printf("X3 status only, no controls for a glasses song %d; X4 signed-out diagnosis only %d; X5 structure reload before partial %d\n",statusOnly,signedOutOnly,rebuild);
 CHECK(statusOnly);CHECK(signedOutOnly);CHECK(rebuild);
 // The footer: a failed query (the page opening) gets the neutral line, a failed SET the "did not confirm" one.
 CHECK([src containsString:@"[status[@\"op\"] isEqual:@(TMQ_QUERY)] ? @\"music.anyApp.queryFailed\" : @\"music.anyApp.failed\""]);
 // A change of support rebuilds the sections while the screen is open.
 CHECK([src containsString:@"TIOMediaSupported() != self.previousMediaSupported"]);
 // The footer: switched on and live WAITING (the boot guard has not decided "on": not yet, or it tripped on this start) says
 // why nothing plays. The line is translated and names the guard's 30 s.
 CHECK([src containsString:@"\n    else if ([status[@\"known\"] boolValue] && [status[@\"on\"] boolValue] && [status[@\"live\"] isEqual:@(TMR_LIVE_WAITING)]) return TIOText(@\"music.anyApp.waiting\")"]);
 // The page reports itself shown and hidden, so the waiting re-ask runs only while it is on screen.
 CHECK([src containsString:@"TIOMediaRefresh();\n    TIOMediaPageVisible(YES);"]);
 CHECK([src containsString:@"TMPlayer.shared.panelVisible = NO;\n    TIOMediaPageVisible(NO);"]);
 NSString *waiting=TIOText(@"music.anyApp.waiting");CHECK(![waiting isEqual:@"music.anyApp.waiting"]&&[waiting containsString:@"30"]);
 // It names the glasses' Dashboard as the phone does (仪表盘), and does not say the guard tripped: the reply cannot tell.
 CHECK([waiting containsString:@"仪表盘"]&&![waiting containsString:@"看板"]);
 // Both lines are matched whole, from the line start: a guard put in front of either condition (`NO && ...`) fails the
 // match (REVIEW-DEVICE2 m5). MusicUI.m does not build on the host, so the footer cannot be called here.
 // TMG24 (101): switched on and live INSTALLED (no link adopted yet, a step waiting for the iPhone, or a Service Changed stop)
 // says so: not running on this link yet (en), 在这次连接上尚未运行 (zh).
 CHECK([src containsString:@"\n    else if ([status[@\"known\"] boolValue] && [status[@\"on\"] boolValue] && [status[@\"live\"] isEqual:@(TMR_LIVE_INSTALLED)]) return TIOText(@\"music.anyApp.notRunning\")"]);
 NSString *notRunning=TIOText(@"music.anyApp.notRunning");CHECK(![notRunning isEqual:@"music.anyApp.notRunning"]&&[notRunning containsString:@"在这次连接上尚未运行"]);   // the test build reads Simplified Chinese
}

// The glasses answer the last TMS: request: switch on, live as given.
static void Answer(uint8_t live){
 NSData *w=Sent.lastObject;uint8_t raw[32];TMQCommand q;CHECK(w&&tms_uncarrier(w.bytes,w.length,raw,false)&&tmq_decode(raw,32,&q));
 TMRReply r={q.request,q.op,1,TMR_OK,live};uint8_t out[32],wire[74];tmr_encode(out,&r);tms_carrier(wire,out,true);
 CHECK(TIOMediaConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":Device,@"businessId":@15,@"payload":[NSData dataWithBytes:wire length:74]}}));Drain();
}

int main(int argc,char **argv){
 @autoreleasepool{
  NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;NSString *key=@"TurboMediaAnyAppV1";
  id old=[defaults objectForKey:key];[defaults removeObjectForKey:key];BOOL missing=TIOMediaSwitchOn();
  [defaults setBool:NO forKey:key];BOOL storedOff=!TIOMediaSwitchOn();
  if(old)[defaults setObject:old forKey:key];else [defaults removeObjectForKey:key];
  printf("missing defaults on %d, explicit Off stays off %d\n",missing,storedOff);CHECK(missing&&storedOff);
  CHECK(argc==2);SectionRule(argv[1]);
  HarnessStart();
  const uint32_t tmg23=TD_CAPS_TMG20;   // TMG21 to TMG23 added no caps bit
  CHECK(!(tmg23&TD_CAP_PHONE_MEDIA)&&(TD_CAPS_TMG24&TD_CAP_PHONE_MEDIA));
  Device=@"peer-a";Status(tmg23);RefreshCaps=tmg23;
  TIOMediaStart();

  // TMG23, caps known: unsupported, no source, nothing asked: on start, on the Music screen opening, reading its values.
  CHECK(!TIOMediaSupported());CHECK(TIOMediaSwitchOn());CHECK(!TIOMediaSourceAvailable());
  TIOMediaRefresh();Advance(300);CHECK(Asks.count==0);
  CHECK(TIOMediaNowPlaying()==nil);(void)TIOMediaSwitchStatus();
  // Reconnects to the same and another peer: 5 s after the new peer the runtime asks for a status (the old one no longer
  // counts); the TMG23 answer ends the asking, keeps it unsupported and sends nothing.
  Reconnect(@"peer-a");Advance(4.9);CHECK(Asks.count==0);Advance(0.1);CHECK(Asks.count==1);Advance(300);CHECK(Asks.count==1);
  Reconnect(@"peer-b");Advance(300);CHECK(Asks.count==2);
  TIOMediaRefresh();Advance(300);CHECK(Asks.count==2);   // a status of this link is known: not asked again
  CHECK(Sent.count==0&&Business15==0&&Requests()==0);
  CHECK(!TIOMediaSupported()&&!TIOMediaSourceAvailable());

  // TMG23 with no answer at first after a reconnect: asked again on the backoff, nothing sent while unknown, nor once the
  // answer arrives (it ends the asking).
  RefreshCaps=0;Reconnect(@"peer-c");Advance(5);CHECK(Asks.count==3);Advance(5);CHECK(Asks.count==4);
  TIOMediaRefresh();CHECK(Asks.count==4);   // the page opening while asking adds no ask
  RefreshCaps=tmg23;Advance(10);CHECK(Asks.count==5);Advance(600);CHECK(Asks.count==5);
  CHECK(Sent.count==0&&Business15==0&&Requests()==0);CHECK(!TIOMediaSupported()&&!TIOMediaSourceAvailable());

  // TMG24 (bit 15): supported, and the same entry point sends a TMS: query on business 15.
  Status(TD_CAPS_TMG24);CHECK(TIOMediaSupported());
  TIOMediaRefresh();
  CHECK(Sent.count==1&&Business15==1&&Carries(Sent[0],"TMS:"));
  uint8_t raw[32];CHECK(tms_uncarrier(Sent[0].bytes,Sent[0].length,raw,false));

  // The Music page's waiting line stays current: while the page is shown and the last answer is on + WAITING, the switch is
  // asked again every 5 s; never while the page is hidden, and not once the answer is something else (here RUNNING).
  Answer(TMR_LIVE_WAITING);CHECK(TIOMediaSwitchOn()&&[TIOMediaSwitchStatus()[@"live"] isEqual:@(TMR_LIVE_WAITING)]);
  NSUInteger r0=Requests();Advance(60);CHECK(Requests()==r0);                     // hidden: nothing
  TIOMediaPageVisible(YES);Advance(4.9);CHECK(Requests()==r0);Advance(0.1);CHECK(Requests()==r0+1);
  Answer(TMR_LIVE_WAITING);Advance(5);CHECK(Requests()==r0+2);
  Answer(TMR_LIVE_WAITING);TIOMediaPageVisible(NO);Advance(60);CHECK(Requests()==r0+2);   // hidden again: nothing
  TIOMediaPageVisible(YES);Advance(5);CHECK(Requests()==r0+3);
  Answer(TMR_LIVE_RUNNING);Advance(60);CHECK(Requests()==r0+3);                   // started: no more asks
  TIOMediaPageVisible(NO);
  TIOMediaRefresh();Answer(TMR_LIVE_REFUSED);NSDictionary *refused=TIOMediaSwitchStatus();
  NSString *ui=[NSString stringWithContentsOfFile:@(argv[1]) encoding:NSUTF8StringEncoding error:nil];
  BOOL refusedOnly=[refused[@"known"] boolValue]&&[refused[@"live"] isEqual:@(TMR_LIVE_REFUSED)]&&![refused[@"notUpdating"] boolValue]&&
   [ui containsString:@"if ([status[@\"known\"] boolValue] && [status[@\"live\"] isEqual:@(TMR_LIVE_REFUSED)]) return TIOText(@\"music.anyApp.refused\");"];
  printf("X2 refused without reconnecting: %d\n",refusedOnly);CHECK(refusedOnly);
  printf("media-caps-gate: PASS (%u checks)\n",Checks);
 }
 return 0;
}
