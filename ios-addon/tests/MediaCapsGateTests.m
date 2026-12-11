// TMG24 music from any app on a TMG23 (caps without TD_CAP_PHONE_MEDIA): the app's runtime (MediaRuntime.m, unchanged) says
// unsupported, the source stays unavailable and no TMS: request goes to the glasses, also with the switch stored on and on
// reconnects, where the caps are learned again from a new status (one ask, answered). With bit 15 the same runtime asks.
// The Music screen's "Music from any app" section is built from TIOMediaSupported() alone; MusicUI.m does not build on
// the host, so that rule is checked in its source text (argv[1]). Virtual time (MediaRuntimeHarness.h): no waits.
#import "MediaRuntimeHarness.h"
#import "TIOLanguage.h"

static void SectionRule(const char *path){
 NSString *src=[NSString stringWithContentsOfFile:@(path) encoding:NSUTF8StringEncoding error:nil];CHECK(src.length);
 // Exactly one place adds the section, and it is guarded by TIOMediaSupported().
 NSString *add=@"[list addObject:@(TMMusicSectionAnyApp)]";
 CHECK([src componentsSeparatedByString:add].count==2);
 CHECK([src containsString:[@"if (TIOMediaSupported()) " stringByAppendingString:add]]);
 // The footer: a failed query (the page opening) gets the neutral line, a failed SET the "did not confirm" one.
 CHECK([src containsString:@"[status[@\"op\"] isEqual:@(TMQ_QUERY)] ? @\"music.anyApp.queryFailed\" : @\"music.anyApp.failed\""]);
 // A change of support rebuilds the sections while the screen is open.
 CHECK([src containsString:@"TIOMediaSupported() != self.previousMediaSupported"]);
 // The footer: switched on and live WAITING (the boot guard has not decided "on": not yet, or it tripped on this start) says
 // why nothing plays. The line is translated and names the guard's 30 s.
 CHECK([src containsString:@"[status[@\"on\"] boolValue] && [status[@\"live\"] isEqual:@(TMR_LIVE_WAITING)]) [lines addObject:TIOText(@\"music.anyApp.waiting\")]"]);
 NSString *waiting=TIOText(@"music.anyApp.waiting");CHECK(![waiting isEqual:@"music.anyApp.waiting"]&&[waiting containsString:@"30"]);
}

int main(int argc,char **argv){
 @autoreleasepool{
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
  printf("media-caps-gate: PASS (%u checks)\n",Checks);
 }
 return 0;
}
