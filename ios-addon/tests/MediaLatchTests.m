// TMG24 music from any app: TD_CAP_PHONE_MEDIA latched for the current peer and link (MediaRuntime.m). A status sample's caps
// read 0 once it is older than TDGlassesCapsFreshSeconds; the song must not drop then. The latch is set by a status with the
// bit that arrived after the last clear, or by a TMN1 record from the current peer on a live link (after a drop: once the
// link is reported up again), and cleared by a link drop, a device change, another peer and a fresh status without the bit,
// so glasses that come back as TMG23 (a rollback) are never sent a TMS: request. After a reconnect the runtime asks for a
// status until one arrives (gaps 5, 10, 20, 40, 80, then 120 s), and while latched it asks the switch QUERY on the same gaps
// until this link's reply. Virtual time (MediaRuntimeHarness.h): no waits.
#import "MediaRuntimeHarness.h"
#import "MediaFeed.h"

static NSArray<NSNumber *> *Gaps(NSUInteger from){
 NSMutableArray *g=[NSMutableArray new];for(NSUInteger i=from+1;i<Asks.count;i++)[g addObject:@([Asks[i]doubleValue]-[Asks[i-1]doubleValue])];return g;
}

int main(void){
 @autoreleasepool{
  HarnessStart();
  const uint32_t tmg23=TD_CAPS_TMG20,tmg24=TD_CAPS_TMG24;
  Device=@"peer-a";TIOMediaStart();
  CHECK(!TIOMediaSupported());   // no status yet

  // 1. The stale sample: a TMG24 status, a song, then the sample ages out. The bit, the source and the song stay.
  Status(tmg24);CHECK(TIOMediaSupported()&&TIOMediaSourceAvailable());
  Play(5);CHECK(TIOMediaNowPlaying()!=nil);
  Stale=YES;CHECK(TIOMediaSupported()&&TIOMediaSourceAvailable());
  Play(6);CHECK(TIOMediaNowPlaying()!=nil&&[TIOMediaNowPlaying()[@"generation"]isEqual:@6]);
  // A new song whose state record is still to come is marked, until that record: the player waits for it (MusicPlayer.m syncGlassesSource).
  // Read right after the set, since the feed ends the wait after 0.4 s of the real clock.
  {TMNRecord r={.kind=TMN_TRACK,.pages=1,.generation=7,.duration_ms=200000,.text_pages={1}};CHECK(TIOMediaConsume(MediaEvent(Device,&r)));
   r=(TMNRecord){.kind=TMN_TITLE,.pages=1,.generation=7,.text={'B'}};NSDictionary *title=MediaEvent(Device,&r);
   r=(TMNRecord){.kind=TMN_STATE,.pages=1,.generation=7,.play=TMN_PLAY_PLAYING,.rate100=100};NSDictionary *state=MediaEvent(Device,&r);
   CHECK(TIOMediaConsume(title));NSDictionary *early=TIOMediaNowPlaying();
   CHECK(TIOMediaConsume(state));NSDictionary *full=TIOMediaNowPlaying();Drain();
   CHECK([early[@"generation"]isEqual:@7]&&[early[@"stateDue"]isEqual:@YES]);
   CHECK([full[@"generation"]isEqual:@7]&&[full[@"stateDue"]isEqual:@NO]);}
  // Only a set without text says that nothing plays. A stopped feed, one that has no set yet and a song say no such thing (the player puts the
  // empty card on an open page only then).
  {BOOL (^noSong)(void)=^BOOL{return [TIOMediaSwitchStatus()[@"noSong"]boolValue];};CHECK(!noSong());
   TMNRecord r={.kind=TMN_TRACK,.pages=1,.generation=8};CHECK(TIOMediaConsume(MediaEvent(Device,&r)));Drain();CHECK(noSong()&&!TIOMediaNowPlaying());
   r=(TMNRecord){.kind=TMN_STATE,.pages=1,.generation=8,.play=TMN_PLAY_PAUSED,.flags=TMN_F_STOPPED};CHECK(TIOMediaConsume(MediaEvent(Device,&r)));CHECK(!noSong()&&!TIOMediaNowPlaying());
   Play(9);CHECK(!noSong()&&TIOMediaNowPlaying()!=nil);}
  Advance(600);CHECK(TIOMediaSupported()&&TIOMediaSourceAvailable()&&TIOMediaNowPlaying()!=nil);
  CHECK(Sent.count==0&&Asks.count==0);   // nothing asked or sent while latched

  // 2. A fresh status without the bit (same peer, same link) clears it at once.
  Status(tmg23);CHECK(!TIOMediaSupported()&&!TIOMediaSourceAvailable());
  Stale=YES;CHECK(!TIOMediaSupported());   // and an aged-out sample brings nothing back
  Status(tmg24);CHECK(TIOMediaSupported());

  // 3. A link drop clears it; the TMG24 sample from before the drop is still fresh but no longer counts after the link is
  // back. Link-up starts the asking (first ask 5 s later); the Music page opening while asking adds no ask. The status
  // that arrives then latches, posts the change and sends the switch query once.
  SetLink(TIOProtocolLinkDown);CHECK(!TIOMediaSupported()&&!TIOMediaSourceAvailable()&&TIOMediaNowPlaying()==nil&&![TIOMediaSwitchStatus()[@"noSong"]boolValue]);
  SetLink(TIOProtocolLinkUp);CHECK(!TIOMediaSupported());
  TIOMediaRefresh();CHECK(Asks.count==0);
  Advance(5);CHECK(Asks.count==1);Advance(30);CHECK(Sent.count==0&&!TIOMediaSupported());   // unanswered
  NSUInteger changes=Changes;Status(tmg24);Advance(1);
  CHECK(TIOMediaSupported()&&Changes>changes);CHECK(Sent.count==1&&Requests()==1);AnswerLast();
  NSUInteger asks=Asks.count;Advance(600);CHECK(Asks.count==asks&&Sent.count==1);   // the asking ended

  // 4. A device change clears it: another peer, and back to the first one with its old sample still fresh. Each change
  // restarts the asking (unanswered here); nothing is sent.
  SetDevice(@"peer-b");CHECK(!TIOMediaSupported());Advance(5);CHECK(Asks.count==asks+1);
  SetDevice(@"peer-a");CHECK(!TIOMediaSupported());Advance(5);CHECK(Asks.count==asks+2);
  // Away and back with no read in between: the device-change notifications alone clear it.
  Status(tmg24);CHECK(TIOMediaSupported());Advance(1);CHECK(Sent.count==2);AnswerLast();
  SetDevice(@"peer-b");SetDevice(@"peer-a");CHECK(!TIOMediaSupported());
  Status(tmg24);CHECK(TIOMediaSupported());Advance(600);AnswerLast();

  // 5. Another peer without a notification (TIOProtocolDevice() moved on): cleared on the next read, and the first peer's
  // old sample does not count when it comes back.
  Device=@"peer-b";CHECK(!TIOMediaSupported());
  Device=@"peer-a";CHECK(!TIOMediaSupported());
  Status(tmg24);CHECK(TIOMediaSupported());

  // 6. Rollback: the glasses were TMG24 (latched, switch stored on), drop, come back as TMG23 within the fresh window of the
  // old sample. One ask, answered TMG23: no TMS: request, no records, unlatched.
  NSUInteger sent=Sent.count;asks=Asks.count;
  RefreshCaps=tmg23;Reconnect(@"peer-a");CHECK(!TIOMediaSupported());
  Advance(600);TIOMediaRefresh();Advance(600);
  CHECK(Asks.count==asks+1);CHECK(Sent.count==sent);CHECK(!TIOMediaSupported()&&!TIOMediaSourceAvailable());

  // 7. The same reconnect to glasses that are still TMG24: the switch query goes out once the new status says so.
  RefreshCaps=tmg24;Reconnect(@"peer-a");Advance(5);CHECK(!TIOMediaSupported()||Sent.count==sent);Advance(1);   // asked at 5 s, the answer seen on the next tick
  CHECK(TIOMediaSupported());CHECK(Sent.count==sent+1&&Carries(Sent.lastObject,"TMS:"));AnswerLast();
  Advance(600);CHECK(Sent.count==sent+1);

  // 8. Phone locked while listening: a drop and reconnect to the same glasses (the device id stays), the app not active so
  // every ask is refused, no status at all. The glasses send their set again when the link is up: the first record latches,
  // the song flows, and the record alone sends no TMS:.
  RefreshCaps=0;Refusing=YES;sent=Sent.count;asks=Asks.count;
  SetLink(TIOProtocolLinkDown);SetLink(TIOProtocolLinkUp);Advance(300);
  CHECK(!TIOMediaSupported()&&Asks.count==asks);   // asks were tried and refused
  changes=Changes;Play(9);
  CHECK(TIOMediaSupported()&&TIOMediaSourceAvailable()&&[TIOMediaNowPlaying()[@"generation"]isEqual:@9]&&Changes>changes);
  Advance(600);CHECK(Sent.count==sent&&TIOMediaSupported());
  // A state that names a set the phone missed asks for it again: allowed now that it is latched.
  TMNRecord st={0};st.kind=TMN_STATE;st.pages=1;st.generation=11;st.play=TMN_PLAY_PLAYING;st.rate100=100;
  CHECK(TIOMediaConsume(MediaEvent(Device,&st)));Drain();CHECK(Sent.count==sent+1&&Carries(Sent.lastObject,"TMS:"));AnswerLast();
  Refusing=NO;

  // 9. Records that must not latch: delivered while the link is down or before it is reported up again after a drop
  // (and their missing-set resend sends nothing), from another peer, or damaged.
  sent=Sent.count;SetLink(TIOProtocolLinkDown);CHECK(!TIOMediaSupported());
  st.generation=21;CHECK(TIOMediaConsume(MediaEvent(Device,&st)));Drain();
  CHECK(!TIOMediaSupported()&&Sent.count==sent);
  Link=TIOProtocolLinkUp;   // the link is up again but not yet reported: still waiting for link-up
  st.generation=22;CHECK(TIOMediaConsume(MediaEvent(Device,&st)));Drain();CHECK(!TIOMediaSupported()&&Sent.count==sent);
  SetLink(TIOProtocolLinkUp);
  TMNRecord t={0};t.kind=TMN_TRACK;t.pages=1;t.generation=23;t.duration_ms=1000;
  CHECK(TIOMediaConsume(MediaEvent(@"peer-z",&t)));Drain();CHECK(!TIOMediaSupported());   // another peer
  // A damaged record: the envelope and JSON are intact (the feed takes the message as ours) but the 32 record bytes no
  // longer match their CRC, so it does not decode.
  uint8_t raw[32],wire[200];CHECK(tmn_encode(raw,&t));raw[6]^=0x01;size_t n=tmn_uplink(wire,sizeof wire,raw);CHECK(n);
  NSDictionary *bad=@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":Device,@"payload":[NSData dataWithBytes:wire length:n]}};
  TMNRecord out;BOOL decoded=YES;CHECK(TIOMediaFeedMessage(bad,&out,&decoded)&&!decoded);   // ours, not decoded
  CHECK(TIOMediaConsume(bad));Drain();CHECK(!TIOMediaSupported());
  CHECK(Sent.count==sent);
  Play(24);CHECK(TIOMediaSupported());   // a good record after link-up does

  // 10. The backoff: glasses that never answer (stock firmware) are asked after 5, 10, 20, 40, 80 and then every 120 s,
  // at most one per 120 s from then on, and never sent a TMS:.
  RefreshCaps=0;sent=Sent.count;Reconnect(@"peer-s");asks=Asks.count;Advance(1200);
  NSArray *gaps=Gaps(asks);CHECK(gaps.count>=8);
  NSArray *want=@[@5,@10,@20,@40,@80,@120,@120,@120];for(NSUInteger i=0;i<want.count;i++)CHECK([gaps[i]isEqual:want[i]]);
  for(NSUInteger i=5;i<gaps.count;i++)CHECK([gaps[i]doubleValue]>=120);
  CHECK(Sent.count==sent&&!TIOMediaSupported());
  // Becoming active starts again from the first gap (asks made in the background were refused).
  NSUInteger before=Asks.count;Post(UIApplicationDidBecomeActiveNotification);CHECK(Asks.count==before+1);
  Advance(5);CHECK(Asks.count==before+2);Advance(10);CHECK(Asks.count==before+3);
  // Answered TMG23 on the next ask: exactly one more, then none.
  RefreshCaps=tmg23;Advance(20);CHECK(Asks.count==before+4);Advance(1200);CHECK(Asks.count==before+4);
  CHECK(Sent.count==sent&&!TIOMediaSupported());

  // 11. The phone keeps no copy of the switch, so no stored off stops the asks after a link-up, a device change and
  // becoming active. App releases up to C37 stored one: the harness holds that key NO for the whole run, and each of these still
  // starts the asking (no answer here): link-up and a device change ask 5 s later, becoming active at once.
  NSUserDefaults *d=NSUserDefaults.standardUserDefaults;CHECK([d objectForKey:@"TurboMediaAnyAppV1"]&&![d boolForKey:@"TurboMediaAnyAppV1"]);
  RefreshCaps=0;before=Asks.count;
  SetLink(TIOProtocolLinkDown);SetLink(TIOProtocolLinkUp);Advance(4.9);CHECK(Asks.count==before);Advance(0.1);CHECK(Asks.count==before+1);
  SetDevice(@"peer-off");Advance(4.9);CHECK(Asks.count==before+1);Advance(0.1);CHECK(Asks.count==before+2);
  Post(UIApplicationDidBecomeActiveNotification);CHECK(Asks.count==before+3);
  CHECK(TIOMediaSwitchOn());   // no reply from these glasses yet: on
  CHECK(Sent.count==sent&&!TIOMediaSupported());

  // 12. Latched glasses whose switch reply never comes (lost, or the request dropped when the app left the
  // foreground) are asked again while no reply of this link has arrived: on the asks' back-off, 5, 10, 20, 40, 80, then
  // every 120 s (each within the runtime's 1 s tick), QUERY only, and the switch reads on meanwhile. Becoming active asks at
  // once and starts the gaps again. A reply ends it (here: off, which the switch then reads). A drop clears it: the next
  // link's query is repeated the same way until its reply. Glasses that are not latched get nothing, also on becoming active.
  RefreshCaps=tmg24;sent=Sent.count;Reconnect(@"peer-q");Advance(6.5);CHECK(TIOMediaSupported()&&Sent.count==sent+1);
  NSUInteger firstQuery=Sent.count-1;Advance(600);
  NSArray *queryGaps=@[@5,@10,@20,@40,@80,@120,@120];CHECK(SentAt.count>=firstQuery+queryGaps.count+1);
  for(NSUInteger i=0;i<queryGaps.count;i++){double g=[SentAt[firstQuery+i+1]doubleValue]-[SentAt[firstQuery+i]doubleValue];CHECK(g>=[queryGaps[i]doubleValue]-0.01&&g<=[queryGaps[i]doubleValue]+1.01);}
  for(NSUInteger i=firstQuery+queryGaps.count+1;i<SentAt.count;i++)CHECK([SentAt[i]doubleValue]-[SentAt[i-1]doubleValue]>=119.99);
  CHECK(TIOMediaSwitchOn()&&TIOMediaSourceAvailable());   // no reply yet: on
  before=Sent.count;Post(UIApplicationDidBecomeActiveNotification);CHECK(Sent.count==before+1);   // at once
  Advance(6.5);CHECK(Sent.count==before+2);Advance(11);CHECK(Sent.count==before+3);
  AnswerOff();Advance(600);CHECK(Sent.count==before+3&&!TIOMediaSwitchOn()&&!TIOMediaSourceAvailable());
  Post(UIApplicationDidBecomeActiveNotification);Advance(60);CHECK(Sent.count==before+3);   // answered on this link: nothing more
  Reconnect(@"peer-q");Advance(6.5);CHECK(Sent.count==before+4);Advance(6);CHECK(Sent.count==before+5);
  AnswerLast();Advance(600);CHECK(Sent.count==before+5&&TIOMediaSwitchOn());
  RefreshCaps=tmg23;Reconnect(@"peer-r");Advance(600);Post(UIApplicationDidBecomeActiveNotification);Advance(600);
  CHECK(!TIOMediaSupported()&&Sent.count==before+5);
  // Every TMS: request this run sent is a QUERY: the runtime has no SET path.
  for(NSData *d in Sent){uint8_t raw[32];TMQCommand q;if(tms_uncarrier(d.bytes,d.length,raw,false))CHECK(tmq_decode(raw,32,&q)&&q.op==TMQ_QUERY&&q.on==0);}
  printf("media-latch: PASS (%u checks)\n",Checks);
 }
 return 0;
}
