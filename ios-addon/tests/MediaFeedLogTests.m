// Wire-log builds: the music feed's counters and the latch reason (MediaRuntime.m TIOMediaWireLogSnapshot / Rows, MediaFeed.m
// setsComplete / setsDropped / resendQueries), and the TMS: note (media.tms) the addon writes for each request it sends.
// Numbers and fixed reasons only: no text from a record ever reaches the snapshot or the rows. Built with TIO_WIRE_LOG=1;
// the recorder itself is not linked, its note entry point is recorded here. Virtual time (MediaRuntimeHarness.h).
#import "MediaRuntimeHarness.h"
#import "MediaFeed.h"
#import "WireLog.h"
#import "MediaRemote.h"

/* Only the three source-selection properties the diagnostics read. */
static BOOL Demo,GlassesSong;
@interface TMPlayer:NSObject
@end
@implementation TMPlayer
+ (instancetype)shared{static TMPlayer *p;return p?: (p=[self new]);}
- (BOOL)benchActive{return Demo;}
- (BOOL)glassesSource{return GlassesSong;}
- (NSDictionary *)song{return GlassesSong||Demo?@{}:nil;}
@end

static NSMutableArray<NSDictionary *> *Notes;
void TIOWireLogNativeNote(NSString *kind,NSDictionary *fields){[Notes addObject:@{@"kind":kind,@"fields":fields}];}

static NSUInteger CounterSends(void){NSUInteger n=0;for(NSData *d in Sent){uint8_t raw[32];TMQCommand q;if(tms_uncarrier(d.bytes,d.length,raw,false)&&tmq_decode(raw,32,&q)&&q.op==TMQ_COUNTERS)n++;}return n;}
// Answers a whole counter read (started by the caller) with these words, page by page.
static void AnswerCounters(const uint32_t *words){
 for(unsigned pg=0;pg<TMC_PAGES;pg++){
  NSData *w=Sent.lastObject;uint8_t raw[32];TMQCommand q;CHECK(tms_uncarrier(w.bytes,w.length,raw,false)&&tmq_decode(raw,32,&q)&&q.op==TMQ_COUNTERS&&q.on==pg);
  TMCPage c={.request=q.request,.page=(uint8_t)pg,.pages=TMC_PAGES};for(unsigned i=0;i<4;i++){unsigned k=pg*4+i;c.words[i]=k<TMC_WORDS?words[k]:0;}
  uint8_t out[32],car[74];tmc_encode(out,&c);tms_carrier(car,out,true);
  CHECK(TIOMediaConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":Device,@"businessId":@15,@"payload":[NSData dataWithBytes:car length:74]}}));Drain();
 }
}
static NSDictionary *ByLabel(NSArray<NSArray<NSString *> *> *rows){NSMutableDictionary *d=[NSMutableDictionary new];for(NSArray *r in rows)d[r[0]]=r[1];return d;}
static NSDictionary *Snap(void){return TIOMediaWireLogSnapshot();}
static double Num(NSString *key){return [Snap()[key] doubleValue];}
static BOOL Why(NSString *why){return [Snap()[@"why"] isEqual:why];}
static NSDictionary *Record(NSString *peer,const TMNRecord *r,BOOL damage){
 uint8_t raw[32],wire[200];CHECK(tmn_encode(raw,r));if(damage)raw[6]^=1;size_t n=tmn_uplink(wire,sizeof wire,raw);CHECK(n);
 return @{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":peer,@"payload":[NSData dataWithBytes:wire length:n]}};
}
// Only numbers, and the reason from its fixed set; every row a pair of strings without the given text.
static void Clean(NSString *secret){
 NSDictionary *s=Snap();NSSet *whys=[NSSet setWithArray:@[@"record",@"status",@"noGlasses",@"linkDown",@"awaitingLinkUp",@"statusWithoutBit",@"noStatus"]];
 for(NSString *k in s){if([k isEqual:@"why"])CHECK([whys containsObject:s[k]]);else CHECK([s[k] isKindOfClass:NSNumber.class]);}
 NSArray *rows=TIOMediaWireLogRows();CHECK(rows.count>=8);
 for(NSArray *row in rows){CHECK(row.count==2&&[row[0] isKindOfClass:NSString.class]&&[row[1] isKindOfClass:NSString.class]&&[row[0] hasPrefix:@"Feed "]);
  if(secret){CHECK(![row[1] containsString:secret]);}}
}

int main(void){
 @autoreleasepool{
  HarnessStart();Notes=[NSMutableArray new];
  const uint32_t tmg23=TD_CAPS_TMG20,tmg24=TD_CAPS_TMG24;
  Device=@"peer-a";TIOMediaStart();

  // 1. Nothing yet: off without a status, no records, no replies.
  CHECK(Why(@"noStatus")&&![Snap()[@"latched"] boolValue]&&Num(@"records")==0&&Num(@"lastRecordAge")==-1&&Num(@"lastReplyAge")==-1);
  CHECK([TIOMediaWireLogRows()[0][1] isEqual:@"off, no status yet"]&&[TIOMediaWireLogRows()[6][1] isEqual:@"none"]);Clean(nil);

  // 2. A status with bit 15 latches; the switch query goes out with its note, and the reply is counted with its numbers.
  Status(tmg24);CHECK(Why(@"status")&&[Snap()[@"latched"] boolValue]);
  TIOMediaRefresh();CHECK(Num(@"requests")==1&&Notes.count==2);
  NSDictionary *note=Notes[0];uint8_t raw[32];TMQCommand q;
  CHECK(tms_uncarrier(Sent.lastObject.bytes,Sent.lastObject.length,raw,false)&&tmq_decode(raw,32,&q));
  CHECK([note[@"kind"] isEqual:@"media.tms"]&&[note[@"fields"][@"request"] isEqual:@(q.request)]&&[note[@"fields"][@"op"] isEqual:@(TMQ_QUERY)]&&
        [note[@"fields"][@"on"] isEqual:@0]&&[note[@"fields"][@"sent"] isEqual:@YES]);
  for(id v in [note[@"fields"] allValues])CHECK([v isKindOfClass:NSNumber.class]);
  // TMG25: the remote link's probe follows the latch, noted with its command and origin (MediaRemote.m); numbers only.
  NSDictionary *probe=Notes[1];TMQCommand pq=RemoteAt(0);
  CHECK([probe[@"kind"] isEqual:@"media.tms"]&&[probe[@"fields"][@"op"] isEqual:@(TMQ_REMOTE)]&&[probe[@"fields"][@"request"] isEqual:@(pq.request)]&&
        [probe[@"fields"][@"command"] isEqual:@(TMQ_RC_PROBE)]&&[probe[@"fields"][@"origin"] isEqual:@0]&&[probe[@"fields"][@"sent"] isEqual:@YES]);
  for(id v in [probe[@"fields"] allValues])CHECK([v isKindOfClass:NSNumber.class]);
  AnswerLive(TMR_LIVE_INSTALLED);CHECK(Num(@"replies")==1&&Num(@"replyOp")==TMQ_QUERY&&Num(@"replyResult")==TMR_OK&&Num(@"replyLive")==TMR_LIVE_INSTALLED&&Num(@"replyOn")==1);
  Advance(3);CHECK(Num(@"lastReplyAge")==3);
  CHECK([TIOMediaWireLogRows()[6][1] isEqual:@"query, on yes, ok, live installed, not running on this link yet, 3 s ago"]);
  CHECK([TIOMediaWireLogRows()[5][1] isEqual:@"1 sent (0 failed), 1 replies"]);

  TIOMediaRefresh();AnswerLive(TMR_LIVE_RUNNING);
  // 3. Records: good ones complete a song; the age follows the clock. A title never shows.
  TMNRecord t={0};t.kind=TMN_TRACK;t.pages=1;t.generation=7;t.duration_ms=1000;t.text_pages[0]=1;
  TMNRecord p={0};p.kind=TMN_TITLE;p.pages=1;p.generation=7;memcpy(p.text,"SECRETTITLE",11);
  CHECK(TIOMediaConsume(Record(Device,&t,NO)));CHECK(TIOMediaConsume(Record(Device,&p,NO)));Drain();
  CHECK(Num(@"records")==2&&Num(@"good")==2&&Num(@"setsComplete")==1&&Num(@"lastRecordAge")==0);
  CHECK([TIOMediaNowPlaying()[@"title"] isEqual:@"SECRETTITLE"]);Clean(@"SECRET");
  Advance(10);CHECK(Num(@"lastRecordAge")==10&&[TIOMediaWireLogRows()[3][1] isEqual:@"10 s ago"]);
  // A damaged record and one from other glasses.
  CHECK(TIOMediaConsume(Record(Device,&t,YES)));CHECK(TIOMediaConsume(Record(@"peer-z",&t,NO)));Drain();
  CHECK(Num(@"records")==4&&Num(@"bad")==1&&Num(@"otherPeer")==1&&Num(@"good")==2);

  // 4. The link drops: off, link down; a record then is "link not up". Up again but not yet reported: waiting for link-up.
  SetLink(TIOProtocolLinkDown);CHECK(Why(@"linkDown"));
  t.generation=8;CHECK(TIOMediaConsume(Record(Device,&t,NO)));Drain();CHECK(Num(@"notLive")==1);
  Link=TIOProtocolLinkUp;CHECK(Why(@"awaitingLinkUp"));
  CHECK(TIOMediaConsume(Record(Device,&t,NO)));Drain();CHECK(Num(@"notLive")==2&&Num(@"records")==6);
  // Reported up: the asking starts (first ask 5 s on), no status yet.
  SetLink(TIOProtocolLinkUp);CHECK(Why(@"noStatus")&&[Snap()[@"asking"] boolValue]&&Num(@"nextAsk")>4.9&&Num(@"nextAsk")<=5);
  CHECK([TIOMediaWireLogRows()[1][1] hasPrefix:@"asking, next in "]);
  // A fresh status without the bit.
  Status(tmg23);CHECK(Why(@"statusWithoutBit"));Advance(5);CHECK(Why(@"statusWithoutBit")&&![Snap()[@"asking"] boolValue]);   // the next ask tick sees it and stops

  // 5. Other glasses whose first record latches; then no glasses at all.
  SetDevice(@"peer-b");CHECK(Why(@"noStatus"));
  t.generation=9;t.text_pages[0]=0;CHECK(TIOMediaConsume(Record(Device,&t,NO)));Drain();CHECK(Why(@"record")&&[TIOMediaWireLogRows()[0][1] isEqual:@"on, from a record"]);
  SetDevice(nil);CHECK(Why(@"noGlasses"));Clean(@"SECRET");

  // 6. The feed's own counts, on its own clock: a set that never completes is asked for three times, then dropped; a fourth
  // pending set pushes the oldest out.
  __block double now=0;__block unsigned queries=0;
  TIOMediaFeed *f=[[TIOMediaFeed alloc]initWithClock:^{return now;} query:^{queries++;}];
  TMNRecord a={0};a.kind=TMN_TRACK;a.pages=1;a.generation=1;a.text_pages[0]=1;CHECK(![f takeRecord:&a]);
  for(int i=0;i<4;i++){now+=2.1;[f tick];}
  CHECK(f.resendQueries==3&&queries==3&&f.setsDropped==1&&f.pendingSets==0&&f.setsComplete==0);
  for(uint32_t g=2;g<=5;g++){a.generation=g;CHECK(![f takeRecord:&a]);}
  CHECK(f.setsDropped==2&&f.pendingSets==3);
  a.generation=6;a.text_pages[0]=0;CHECK([f takeRecord:&a]);CHECK(f.setsComplete==1&&f.pendingSets==0&&f.setsDropped==3);   // its own new set pushed one more out first
  // A state naming a generation the phone has no set for asks once (at most every 2 s).
  TMNRecord st={0};st.kind=TMN_STATE;st.pages=1;st.generation=40;CHECK([f takeRecord:&st]);CHECK(f.resendQueries==4);
  CHECK([f takeRecord:&st]);CHECK(f.resendQueries==4);

  // 7. The glasses' counters (TMQ1 op 2, TMC1 pages): only from latched glasses; page by page, each reply asking the next;
  // every request and page noted; the rows name the words. Firmware without counters: no answer, said so.
  SetDevice(@"peer-c");Status(tmg23);
  NSUInteger s0=Sent.count;TIOMediaWireLogReadCounters(YES);CHECK(Sent.count==s0);   // TMG23: never asked
  CHECK([[TIOMediaWireLogRows().lastObject objectAtIndex:1] isEqual:@"not read: needs bit 15"]);
  Status(tmg24);CHECK(TIOMediaSupported());s0=Sent.count;NSUInteger n0=Notes.count;
  TIOMediaWireLogReadCounters(YES);CHECK(Sent.count==s0+1);
  uint32_t want[TMC_WORDS];for(unsigned i=0;i<TMC_WORDS;i++)want[i]=1000+i;
  want[TMC_W_INSTALL]=TMC_INSTALL_DONE|1u<<8|1u<<16|1u<<24;want[TMC_W_STATE]=TMR_LIVE_INSTALLED|1u<<8;want[TMC_W_SUBSCRIBE]=0x00ffffffu;
  want[TMC_W_WRITES]=0xffffffffu;want[TMC_W_FAIL]=0;want[TMC_W_EVIDENCE_KIND]=TMC_BLOCK_EVIDENCE<<8;want[TMC_W_OFF_PHASE]=0;
  // TMG25, page 13 (words 52-55) after the controls lane's C1b run, with every pair of bytes distinct so a swap fails: handle 0x31
  // found (lookup 0, subscribe 5), list 0x1f known with 3 notifications, 5 writes, 4 completions, 1 answered without a write, 0
  // failed; last status 0, hand-off 3 ms, 772 ms to completion. The TMG25 fix's labels: word 52's top byte is a completion or a
  // refused call's return, word 54 byte 2 every command answered without a write the iPhone saw.
  want[TMC_W_RC]=0x05000031u;want[TMC_W_RC_LIST]=0x0301001fu;want[TMC_W_RC_COUNTS]=0x00010405u;want[TMC_W_RC_LAST]=0x03040300u;
  // Words 56-63: both halves and the two times distinct and not zero, so a dropped or swapped argument of the long row fails.
  want[TMC_W_EU_KINDS]=1056|2056u<<16;want[TMC_W_EU_SAME]=1057|2057u<<16;want[TMC_W_ANCS_EVENTS]=1059|2059u<<16;want[TMC_W_UPLINK]=1060|2060u<<16;
  want[TMC_W_UPLINK_FAST_MS]=61000;want[TMC_W_DARK_MS]=63000;
  for(unsigned pg=0;pg<TMC_PAGES;pg++){
   NSData *w=Sent.lastObject;uint8_t raw[32];TMQCommand q;CHECK(tms_uncarrier(w.bytes,w.length,raw,false)&&tmq_decode(raw,32,&q)&&q.op==TMQ_COUNTERS&&q.on==pg);
   TMCPage c={.request=q.request,.page=(uint8_t)pg,.pages=TMC_PAGES};for(unsigned i=0;i<4;i++){unsigned k=pg*4+i;c.words[i]=k<TMC_WORDS?want[k]:0;}
   uint8_t out[32],car[74];tmc_encode(out,&c);tms_carrier(car,out,true);NSUInteger before=Sent.count;
   CHECK(TIOMediaConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":Device,@"businessId":@15,@"payload":[NSData dataWithBytes:car length:74]}}));Drain();
   CHECK(Sent.count==before+(pg+1<TMC_PAGES?1:0));
   if(pg==0){   // a stale page (old request) is ours but changes nothing
    c.request=q.request+1000;tmc_encode(out,&c);tms_carrier(car,out,true);NSUInteger b2=Sent.count;
    CHECK(TIOMediaIsMessage(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":Device,@"businessId":@15,@"payload":[NSData dataWithBytes:car length:74]}}));
    CHECK(TIOMediaConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":Device,@"businessId":@15,@"payload":[NSData dataWithBytes:car length:74]}}));CHECK(Sent.count==b2);
   }
  }
  CHECK(Sent.count==s0+TMC_PAGES);
  NSUInteger tms=0,pages=0;for(NSUInteger i=n0;i<Notes.count;i++){if([Notes[i][@"kind"] isEqual:@"media.tms"]&&[Notes[i][@"fields"][@"op"] isEqual:@(TMQ_COUNTERS)])tms++;if([Notes[i][@"kind"] isEqual:@"media.counters"])pages++;
   for(id v in [Notes[i][@"fields"] allValues])CHECK([v isKindOfClass:NSNumber.class]);}
  CHECK(tms==TMC_PAGES&&pages==TMC_PAGES+1);   // one stale page noted too
  NSArray *gr=TIOMediaWireLogRows();CHECK(gr.count==9+14);Clean(nil);   // 14: the wake-up row (words 56-63) with 16 pages
  NSDictionary *byLabel=ByLabel(gr);
  CHECK([byLabel[@"Feed glasses counters"] isEqual:([NSString stringWithFormat:@"0 s ago, %u pages",(unsigned)TMC_PAGES])]);
  CHECK([byLabel[@"Feed glasses diagnosis"] hasPrefix:@"AMS started earlier on this boot (1004 link(s) adopted, 1007 start(s)), but has not started since the last disconnect"]);   // the fixture's numbers: phase byte 0, starts non-zero
  CHECK([byLabel[@"Feed glasses install"] hasPrefix:@"done, guard seen (1002 ms), installed at 1003 ms, anchor ok, switch on, live installed, not running on this link yet, phase 0"]);
  CHECK([byLabel[@"Feed glasses AMS start"] isEqual:@"links adopted 1004, evidence 1005 (kind 0), starts 1007, blocked 1008 (last: evidence)"]);
  CHECK([byLabel[@"Feed glasses subscribe"] isEqual:@"EU find -, found no, subscribe call -, done -"]);
  CHECK([byLabel[@"Feed glasses discovery"] isEqual:@"searches 1009 (call fails 1010), AMS results 1011 (last at 1038 ms), completions claimed 1012 (status 0), passed while searching 1039, absent 1013; our completion passed to a busy ANCS 0"]);   // words 38, 39: TMG24 (94)
  CHECK([byLabel[@"Feed glasses failure"] isEqual:@"none; Service Changed stops 0"]);
  // Words 40-43, TMG24 (102): 1041 is subscribe done +1041 ms, track done +0 ms; 1042's byte 2 (overdue) is 0.
  CHECK([byLabel[@"Feed glasses steps"] isEqual:@"subscribe call at 1040 ms; subscribe done +1041 ms, track done +0 ms, player done +1042 ms; overdue 0"]);
  CHECK([byLabel[@"Feed glasses records sent"] isEqual:@"state 1027, title 1028, artist 1029, album 1030, track 1031; refused 1032, busy reads 1033"]);
  CHECK([byLabel[@"Feed glasses controls"] isEqual:@"Remote Command handle 0x0031 (lookup 0x00, subscribe completion or refused call 0x05); list 0x001f, notifications 3; writes 5, completions 4, answered without a write 1, failed 0; last status 0x00, hand-off 3 ms, write to completion 772 ms"]);
  // Words 56-63, the wake-up measurement: 16-bit halves, full words, ms shown as whole seconds.
  CHECK([byLabel[@"Feed glasses wake-ups"] isEqual:@"AMS updates: track 1056 (unchanged 1057), player 2056 (unchanged 2057), groups 1058; ANCS notifications 1059, writes 2059; feed send ticks 1060 (over BLE after 30 s quiet: 2060), BLE link windows 61 s; screen-off ticks 1062 over 63 s"]);
  // Not again within 5 s unless asked; again after.
  s0=CounterSends();Advance(1);TIOMediaWireLogReadCounters(NO);CHECK(CounterSends()==s0);Advance(5);TIOMediaWireLogReadCounters(NO);CHECK(CounterSends()==s0+1);
  // No answer: after 3 s the read stops and says so; tried again only 30 s later.
  Advance(3);
  s0=CounterSends();TIOMediaWireLogReadCounters(NO);CHECK(CounterSends()==s0);Advance(30);TIOMediaWireLogReadCounters(NO);CHECK(CounterSends()==s0+1);
  // The glasses answered a read before, so the rows still show it: the row says the re-read went unanswered and how old the
  // read shown is (complete 43 s ago), never "firmware without counters?".
  Advance(4);NSDictionary *after=ByLabel(TIOMediaWireLogRows());
  CHECK([after[@"Feed glasses counters"] isEqual:([NSString stringWithFormat:@"no answer to the last re-read; showing the read from 43 s ago, %u pages",(unsigned)TMC_PAGES])]);
  CHECK(after[@"Feed glasses diagnosis"]!=nil);

  // 7b. Firmware before TMG25 answers the pages below the `pages` its replies carry (13 here, 11 on earlier TMG24 builds): words
  //     52-55 never arrive, and the row says the firmware has none rather than show zeros.
  //     Not yet read, and with a handle missing on TMG25: "not found", and the diagnosis says there are no controls.
  { Advance(31);TIOMediaWireLogReadCounters(YES);uint32_t old24[TMC_WORDS];for(unsigned i=0;i<TMC_WORDS;i++)old24[i]=want[i];
    const unsigned tmg24pages=TMC_W_RC/TMC_WORDS_PER_PAGE;   // 13: TMG24 has no words 52-55 (and none of the later pages)
    for(unsigned pg=0;pg<tmg24pages;pg++){
     NSData *w=Sent.lastObject;uint8_t raw[32];TMQCommand q;CHECK(tms_uncarrier(w.bytes,w.length,raw,false)&&tmq_decode(raw,32,&q)&&q.op==TMQ_COUNTERS&&q.on==pg);
     TMCPage c={.request=q.request,.page=(uint8_t)pg,.pages=tmg24pages};for(unsigned i=0;i<4;i++)c.words[i]=old24[pg*4+i];
     uint8_t out[32],car[74];tmc_encode(out,&c);tms_carrier(car,out,true);
     CHECK(TIOMediaConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":Device,@"businessId":@15,@"payload":[NSData dataWithBytes:car length:74]}}));Drain();
    }
    NSDictionary *tmg24rows=ByLabel(TIOMediaWireLogRows());
    CHECK([tmg24rows[@"Feed glasses counters"] isEqual:@"0 s ago, 13 pages"]);
    CHECK([tmg24rows[@"Feed glasses controls"] isEqual:@"not available: the glasses' firmware has no remote commands (before TMG25)"]);
    CHECK(tmg24rows[@"Feed glasses wake-ups"]==nil);   // words 56-63 never arrived: no row rather than zeros
    uint32_t norc[TMC_WORDS];for(unsigned i=0;i<TMC_WORDS;i++)norc[i]=want[i];
    norc[TMC_W_STATE]=TMR_LIVE_RUNNING|1u<<8|5u<<24;norc[TMC_W_RC]=0xff000000u;norc[TMC_W_RC_LIST]=0;norc[TMC_W_RC_COUNTS]=0;norc[TMC_W_RC_LAST]=0xffff00ffu;   // handle 0 after a lookup that returned 0
    Advance(31);TIOMediaWireLogReadCounters(YES);AnswerCounters(norc);NSDictionary *none=ByLabel(TIOMediaWireLogRows());
    CHECK([none[@"Feed glasses controls"] isEqual:@"Remote Command not found (lookup 0x00, subscribe completion or refused call -); list not known, notifications 0; writes 0, completions 0, answered without a write 0, failed 0; last status -, hand-off 0 ms, write to completion -"]);
    CHECK([none[@"Feed glasses diagnosis"] isEqual:@"AMS running and records sent to the phone. The iPhone offered no Remote Command on this link: no controls."]);
    // A lookup that returned an error names it and no cause; a lookup not done yet (0xff) adds nothing.
    norc[TMC_W_RC]=0xff070000u;Advance(31);TIOMediaWireLogReadCounters(YES);AnswerCounters(norc);
    CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] isEqual:@"AMS running and records sent to the phone. The Remote Command lookup failed (status 0x07): no controls."]);
    norc[TMC_W_RC]=0xffff0000u;Advance(31);TIOMediaWireLogReadCounters(YES);AnswerCounters(norc);
    CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] isEqual:@"AMS running and records sent to the phone."]);
    // An 11-page TMG24 build: the same "not available", never zeros.
    Advance(31);TIOMediaWireLogReadCounters(YES);
    for(unsigned pg=0;pg<11;pg++){
     NSData *w=Sent.lastObject;uint8_t raw[32];TMQCommand q;CHECK(tms_uncarrier(w.bytes,w.length,raw,false)&&tmq_decode(raw,32,&q)&&q.op==TMQ_COUNTERS&&q.on==pg);
     TMCPage c={.request=q.request,.page=(uint8_t)pg,.pages=11};for(unsigned i=0;i<4;i++)c.words[i]=old24[pg*4+i];
     uint8_t out[32],car[74];tmc_encode(out,&c);tms_carrier(car,out,true);
     CHECK(TIOMediaConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":Device,@"businessId":@15,@"payload":[NSData dataWithBytes:car length:74]}}));Drain();
    }
    NSDictionary *eleven=ByLabel(TIOMediaWireLogRows());
    CHECK([eleven[@"Feed glasses counters"] isEqual:@"0 s ago, 11 pages"]&&[eleven[@"Feed glasses controls"] isEqual:@"not available: the glasses' firmware has no remote commands (before TMG25)"]);
    // TMG25 before the wake-up counters: 14 pages carry words 52-55 (the controls row) but not 56-63, so no wake-up row.
    const unsigned tmg25pages=TMC_W_EU_KINDS/TMC_WORDS_PER_PAGE;   // 14
    Advance(31);TIOMediaWireLogReadCounters(YES);
    for(unsigned pg=0;pg<tmg25pages;pg++){
     NSData *w=Sent.lastObject;uint8_t raw[32];TMQCommand q;CHECK(tms_uncarrier(w.bytes,w.length,raw,false)&&tmq_decode(raw,32,&q)&&q.op==TMQ_COUNTERS&&q.on==pg);
     TMCPage c={.request=q.request,.page=(uint8_t)pg,.pages=tmg25pages};for(unsigned i=0;i<4;i++)c.words[i]=old24[pg*4+i];
     uint8_t out[32],car[74];tmc_encode(out,&c);tms_carrier(car,out,true);
     CHECK(TIOMediaConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":Device,@"businessId":@15,@"payload":[NSData dataWithBytes:car length:74]}}));Drain();
    }
    NSDictionary *fourteen=ByLabel(TIOMediaWireLogRows());
    CHECK([fourteen[@"Feed glasses counters"] isEqual:@"0 s ago, 14 pages"]&&[fourteen[@"Feed glasses controls"] hasPrefix:@"Remote Command handle 0x0031"]&&fourteen[@"Feed glasses wake-ups"]==nil);
    printf("counter page 13: decoded on TMG25 (14 pages), not available on TMG24 (13 and 11 pages), no Remote Command or a failed lookup named in the diagnosis; the wake-up row only with 16 pages\n");
  }
  // 7c. The phone's own side (MediaRemote.h): the probe's answer and the last command's outcome, numbers and fixed words only.
  { TIOMediaRefresh();Advance(0.1);CHECK(RemoteSent.count>0);TMQCommand p=RemoteAt(RemoteSent.count-1);CHECK(p.command==TMQ_RC_PROBE);
    CHECK(TIOMediaConsume(RemoteReplyEvent(Device,p,TMR_OK,0xff,TMR_RC_FOUND|TMR_RC_LIST,0x001f)));Drain();
    CHECK(TIOMediaRemoteSend(TMQ_RC_NEXT,TMQ_FROM_LENS));TMQCommand c=RemoteAt(RemoteSent.count-1);
    CHECK(TIOMediaConsume(RemoteReplyEvent(Device,c,TMR_WRITE_FAILED,0x85,TMR_RC_FOUND|TMR_RC_LIST,0x001f)));Drain();Advance(2);
    NSString *row=ByLabel(TIOMediaWireLogRows())[@"Feed controls"];
    CHECK([row hasPrefix:@"yes (flags 3, list 0x001f), "]&&[row hasSuffix:@"; last next from the lens: not done, result 7, status 0x85, 2 s ago"]);
    NSString *note=nil;for(NSDictionary *n in Notes)if([n[@"kind"] isEqual:@"media.tms"]&&[n[@"fields"][@"request"] isEqual:@(c.request)])note=n[@"fields"][@"command"];
    CHECK([note isEqual:@(TMQ_RC_NEXT)]);Clean(nil);
    // A reply's status always as a number, 0xff included; "-" only when no reply came (the phone's own time).
    CHECK(TIOMediaRemoteSend(TMQ_RC_PLAY,TMQ_FROM_PHONE));c=RemoteAt(RemoteSent.count-1);
    CHECK(TIOMediaConsume(RemoteReplyEvent(Device,c,TMR_WRITE_FAILED,0xff,TMR_RC_FOUND|TMR_RC_LIST,0x001f)));Drain();
    CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed controls"] hasSuffix:@"; last play from the phone: not done, result 7, status 0xff, 0 s ago"]);
    CHECK(TIOMediaRemoteSend(TMQ_RC_PAUSE,TMQ_FROM_PHONE));Advance(6);
    CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed controls"] hasSuffix:@"; last pause from the phone: no answer, result -, status -, 0 s ago"]);Clean(nil);
    printf("Feed controls: %s\n",row.UTF8String);
  }

  // 8. The late-install gap in plain words: installed, nothing started (no ANCS event yet, or adopted but blocked).
  uint32_t gap[TMC_WORDS]={0};gap[TMC_W_INSTALL]=TMC_INSTALL_DONE|1u<<8|1u<<16|1u<<24;gap[TMC_W_STATE]=TMR_LIVE_INSTALLED|1u<<8;
  gap[TMC_W_SUBSCRIBE]=0x00ffffffu;gap[TMC_W_WRITES]=0xffffffffu;
  Advance(31);TIOMediaWireLogReadCounters(YES);AnswerCounters(gap);
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] isEqual:@"Installed, but AMS never started: no ANCS event since install. It waits for the iPhone's next notification (or a reconnect)."]);
  gap[TMC_W_ADOPTIONS]=1;gap[TMC_W_START_BLOCKED]=2;gap[TMC_W_EVIDENCE_KIND]=TMC_BLOCK_EVIDENCE<<8;
  TIOMediaWireLogReadCounters(YES);AnswerCounters(gap);
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] isEqual:@"Installed and the iPhone link adopted, but AMS never started: the start check has not passed (last blocked by evidence)."]);
  // Adopted but no ANCS write or subscribe completion yet: nothing has blocked the start, it has not been tried.
  gap[TMC_W_START_BLOCKED]=0;gap[TMC_W_EVIDENCE_KIND]=0;
  TIOMediaWireLogReadCounters(YES);AnswerCounters(gap);
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] isEqual:@"Installed and the iPhone link adopted, but AMS never started: the start check has not passed (no ANCS write or subscribe completion yet)."]);
  // AMS ran on an earlier link this boot; the current link is idle and its start is blocked: the gap, not "starting".
  uint32_t again[TMC_WORDS];memcpy(again,gap,sizeof again);again[TMC_W_ADOPTIONS]=2;again[TMC_W_START_FIRES]=1;again[TMC_W_SEARCHES]=1;again[TMC_W_AMS_RESULTS]=1;
  again[TMC_W_START_BLOCKED]=3;again[TMC_W_EVIDENCE_KIND]=TMC_BLOCK_EVIDENCE<<8;
  TIOMediaWireLogReadCounters(YES);AnswerCounters(again);
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] isEqual:@"AMS started earlier on this boot (2 link(s) adopted, 1 start(s)), but has not started since the last disconnect (last block this boot: evidence)."]);
  again[TMC_W_START_BLOCKED]=0;again[TMC_W_EVIDENCE_KIND]=0;TIOMediaWireLogReadCounters(YES);AnswerCounters(again);
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] hasSuffix:@"since the last disconnect (no start check blocked this boot)."]);
  again[TMC_W_START_BLOCKED]=3;again[TMC_W_EVIDENCE_KIND]=TMC_BLOCK_EVIDENCE<<8;
  // Searching on the current link: starting.
  again[TMC_W_STATE]=TMR_LIVE_INSTALLED|1u<<8|1u<<16|1u<<24;
  TIOMediaWireLogReadCounters(YES);AnswerCounters(again);
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] isEqual:@"AMS starting: 1 search(es), 1 AMS result(s)."]);
  // TMG24 (101, 102): the subscribe step past 30 s (marked overdue in phase 2, the current phase) keeps waiting; the steps row
  // gives the call's tick, "-" for completions not yet seen (0xffff) and the overdue count, phase and tick.
  again[TMC_W_STATE]=TMR_LIVE_INSTALLED|1u<<8|1u<<16|2u<<24;again[TMC_W_SUBSCRIBE_MS]=21329;again[TMC_W_DONE_DELTAS]=0xffffffffu;
  again[TMC_W_PLAYER_OVERDUE]=0xffffu|1u<<16|2u<<24;again[TMC_W_OVERDUE_MS]=51329;
  TIOMediaWireLogReadCounters(YES);AnswerCounters(again);
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] isEqual:@"AMS waiting for the iPhone: step 2 has gone past 30 s (at 51329 ms). It goes on when the iPhone answers, or on the next link."]);
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses steps"] isEqual:@"subscribe call at 21329 ms; subscribe done -, track done -, player done -; overdue 1 (last in phase 2 at 51329 ms)"]);
  // The overdue words are per boot. A subscribe mark older than this link's subscribe call is an earlier
  // link's: "starting". A search mark: newer than the last subscribe call and AMS result, said with "or an earlier one";
  // older than either, not said.
  again[TMC_W_SUBSCRIBE_MS]=60000;TIOMediaWireLogReadCounters(YES);AnswerCounters(again);
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] isEqual:@"AMS starting: 1 search(es), 1 AMS result(s)."]);
  again[TMC_W_SUBSCRIBE_MS]=51329;TIOMediaWireLogReadCounters(YES);AnswerCounters(again);   // equal ticks: this link's
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] hasPrefix:@"AMS waiting for the iPhone: step 2"]);
  again[TMC_W_STATE]=TMR_LIVE_INSTALLED|1u<<8|1u<<16|1u<<24;again[TMC_W_PLAYER_OVERDUE]=0xffffu|1u<<16|1u<<24;again[TMC_W_SUBSCRIBE_MS]=21329;again[TMC_W_RESULT_MS]=21300;
  TIOMediaWireLogReadCounters(YES);AnswerCounters(again);
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] isEqual:@"AMS searching: a search went past 30 s on this boot (last at 51329 ms), on this link or an earlier one. It goes on when the iPhone answers, or on the next link."]);
  again[TMC_W_RESULT_MS]=52000;TIOMediaWireLogReadCounters(YES);AnswerCounters(again);   // a later AMS result: an earlier link's search
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] isEqual:@"AMS starting: 1 search(es), 1 AMS result(s)."]);
  again[TMC_W_RESULT_MS]=0;again[TMC_W_SUBSCRIBE_MS]=52000;TIOMediaWireLogReadCounters(YES);AnswerCounters(again);   // a later subscribe call
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] isEqual:@"AMS starting: 1 search(es), 1 AMS result(s)."]);
  again[TMC_W_SUBSCRIBE_MS]=21329;again[TMC_W_PLAYER_OVERDUE]=0xffffu|1u<<16|2u<<24;
  // The late completion came: the next phase, no longer the overdue one, so "starting" again; the latencies show.
  again[TMC_W_STATE]=TMR_LIVE_INSTALLED|1u<<8|1u<<16|4u<<24;again[TMC_W_DONE_DELTAS]=40007u|70u<<16;
  TIOMediaWireLogReadCounters(YES);AnswerCounters(again);
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] isEqual:@"AMS starting: 1 search(es), 1 AMS result(s)."]);
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses steps"] isEqual:@"subscribe call at 21329 ms; subscribe done +40007 ms, track done +70 ms, player done -; overdue 1 (last in phase 2 at 51329 ms)"]);
  again[TMC_W_SUBSCRIBE_MS]=again[TMC_W_DONE_DELTAS]=again[TMC_W_PLAYER_OVERDUE]=again[TMC_W_OVERDUE_MS]=0;   // firmware before (102)
  TIOMediaWireLogReadCounters(YES);AnswerCounters(again);
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses steps"] isEqual:@"subscribe call at -; subscribe done -, track done -, player done -; overdue 0"]);
  // Service Changed stopped AMS on the current link (phase STOPPED, no failure site).
  again[TMC_W_STATE]=TMR_LIVE_INSTALLED|1u<<8|1u<<16|6u<<24;again[TMC_W_OFF_PHASE]=1u<<8;
  TIOMediaWireLogReadCounters(YES);AnswerCounters(again);
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] isEqual:@"AMS paused or stopped on the current link: ANCS restarted discovery (Service Changed stops 1). The glasses resume by themselves at the iPhone's next answer; after a failure it waits for a reconnect."]);
  // TMG27: a failed or a refused search stops AMS on its link too (phase STOPPED, no failure site). Without a Service Changed stop
  // on this boot it is the cause; with one, the per-boot counts cannot tell, so both are named.
  again[TMC_W_OFF_PHASE]=0;again[TMC_W_AMS_ABSENT]=1;again[TMC_W_DISCOVER_FAILS]=0;TIOMediaWireLogReadCounters(YES);AnswerCounters(again);
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] isEqual:@"AMS stopped on the current link: the search for the iPhone's media service ended without it (1 on this boot) or was refused (0). The next connection searches again."]);
  again[TMC_W_AMS_ABSENT]=0;again[TMC_W_DISCOVER_FAILS]=1;TIOMediaWireLogReadCounters(YES);AnswerCounters(again);
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] isEqual:@"AMS stopped on the current link: the search for the iPhone's media service ended without it (0 on this boot) or was refused (1). The next connection searches again."]);
  again[TMC_W_OFF_PHASE]=1u<<8;again[TMC_W_AMS_ABSENT]=2;TIOMediaWireLogReadCounters(YES);AnswerCounters(again);
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] isEqual:@"AMS paused or stopped on the current link: ANCS restarted discovery (Service Changed stops 1). The glasses resume by themselves at the iPhone's next answer; after a failure it waits for a reconnect. Or the search for the iPhone's media service ended without it (2 on this boot) or was refused (1): then the next connection searches again."]);
  // 1.0.7.22.2 (word 47): a refused or failed setup step stops music on its link only (phase STOPPED, no failure site for the
  // boot). Counted alone it is the cause; with another kind counted on this boot too, each is named. 0 (firmware before): the texts above.
  { NSString *link=@"AMS stopped on the current link: a Bluetooth step failed (last: track write done, status 1; 3 on this boot). The next connection starts again.";
    NSString *search=@"AMS stopped on the current link: the search for the iPhone's media service ended without it (2 on this boot) or was refused (1). The next connection searches again.";
    NSString *paused=@"AMS paused or stopped on the current link: ANCS restarted discovery (Service Changed stops 1). The glasses resume by themselves at the iPhone's next answer; after a failure it waits for a reconnect.";
    NSString *orSearch=@" Or the search for the iPhone's media service ended without it (2 on this boot) or was refused (1): then the next connection searches again.";
    NSString *orStep=@" Or a Bluetooth step failed (last: track write done, status 1; 3 on this boot): then the next connection starts again.";
    for(unsigned k=0;k<8;k++){
     BOOL stop=k&1,noSearch=k&2,step=k&4;if(!k)continue;   // STOPPED with nothing counted: no firmware does that
     again[TMC_W_OFF_PHASE]=stop?1u<<8:0;again[TMC_W_AMS_ABSENT]=noSearch?2:0;again[TMC_W_DISCOVER_FAILS]=noSearch?1:0;
     again[TMC_W_LINK_FAIL]=step?TMC_FAIL_TRACK_DONE|3u<<8|1u<<16|3u<<24:0;
     TIOMediaWireLogReadCounters(YES);AnswerCounters(again);NSDictionary *rows=ByLabel(TIOMediaWireLogRows());
     NSString *want=stop?[NSString stringWithFormat:@"%@%@%@",paused,noSearch?orSearch:@"",step?orStep:@""]:noSearch?[search stringByAppendingString:step?orStep:@""]:link;
     CHECK([rows[@"Feed glasses diagnosis"] isEqual:want]);
     NSString *failure=[NSString stringWithFormat:@"none%@; Service Changed stops %u",step?@"; ended on one link: track write done (phase 3, status 1), 3 on this boot":@"",stop?1:0];
     CHECK([rows[@"Feed glasses failure"] isEqual:failure]);
    }
    // Every step by its name; a call refused at once has the call's return; an unknown step shows its number.
    NSDictionary *names=@{@(TMC_FAIL_SUBSCRIBE_CALL):@"subscribe call",@(TMC_FAIL_TRACK_CALL):@"track write call",@(TMC_FAIL_PLAYER_CALL):@"player write call",@(TMC_FAIL_SUBSCRIBE_DONE):@"subscribe done",
                          @(TMC_FAIL_TRACK_DONE):@"track write done",@(TMC_FAIL_PLAYER_DONE):@"player write done",@(TMC_FAIL_EU_FIND):@"EU find",@200:@"200"};
    again[TMC_W_OFF_PHASE]=again[TMC_W_AMS_ABSENT]=again[TMC_W_DISCOVER_FAILS]=0;
    for(NSNumber *site in names){
     again[TMC_W_LINK_FAIL]=site.unsignedIntValue|2u<<8|0x33u<<16|1u<<24;TIOMediaWireLogReadCounters(YES);AnswerCounters(again);NSDictionary *rows=ByLabel(TIOMediaWireLogRows());
     CHECK([rows[@"Feed glasses diagnosis"] isEqual:([NSString stringWithFormat:@"AMS stopped on the current link: a Bluetooth step failed (last: %@, status 51; 1 on this boot). The next connection starts again.",names[site]])]);
     CHECK([rows[@"Feed glasses failure"] isEqual:([NSString stringWithFormat:@"none; ended on one link: %@ (phase 2, status 51), 1 on this boot; Service Changed stops 0",names[site]])]);
    }
    // The next link runs: the diagnosis is that link's, the failure row keeps the count of the boot.
    uint32_t next[TMC_WORDS];memcpy(next,again,sizeof next);next[TMC_W_STATE]=TMR_LIVE_RUNNING|1u<<8|5u<<24;next[TMC_W_SENT_STATE]=3;next[TMC_W_RC]=0x31;
    next[TMC_W_LINK_FAIL]=TMC_FAIL_TRACK_DONE|3u<<8|1u<<16|3u<<24;TIOMediaWireLogReadCounters(YES);AnswerCounters(next);NSDictionary *rows=ByLabel(TIOMediaWireLogRows());
    CHECK([rows[@"Feed glasses diagnosis"] isEqual:@"AMS running and records sent to the phone."]);
    CHECK([rows[@"Feed glasses failure"] hasPrefix:@"none; ended on one link: track write done (phase 3, status 1), 3 on this boot;"]);
    again[TMC_W_LINK_FAIL]=0; }
  // Running and sending; running with every send refused; stopped by the deadline; refused.
  uint32_t run[TMC_WORDS];memcpy(run,gap,sizeof run);run[TMC_W_STATE]=TMR_LIVE_RUNNING|1u<<8|5u<<24;run[TMC_W_START_FIRES]=1;run[TMC_W_SEARCHES]=1;run[TMC_W_SENT_STATE]=3;
  run[TMC_W_RC]=0x31;   // TMG25: a Remote Command on this link (7b covers the case without one)
  TIOMediaWireLogReadCounters(YES);AnswerCounters(run);CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] isEqual:@"AMS running and records sent to the phone."]);
  run[TMC_W_SENT_STATE]=0;run[TMC_W_SEND_FAILS]=4;
  TIOMediaWireLogReadCounters(YES);AnswerCounters(run);CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] isEqual:@"AMS running, but no record reached the phone: the glasses' link refused 4 send(s)."]);
  run[TMC_W_SEND_FAILS]=0;
  TIOMediaWireLogReadCounters(YES);AnswerCounters(run);CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] hasPrefix:@"AMS running, but no record sent yet"]);
  run[TMC_W_STATE]=TMR_LIVE_RESTART|1u<<8|1u<<16|1u<<24;run[TMC_W_FAIL]=(uint32_t)TMC_OFF_DEADLINE<<24;
  TIOMediaWireLogReadCounters(YES);AnswerCounters(run);CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] isEqual:@"AMS stopped for this boot (no answer within 5 s, on firmware before the overdue mark). It starts again after the glasses restart."]);
  // A failed Entity Update lookup (TMC_FAIL_EU_FIND, appended after TMC_FAIL_UNEXPECTED) is named as the lookup, with its status.
  run[TMC_W_FAIL]=TMC_FAIL_EU_FIND|2u<<8|0x33u<<16;
  TIOMediaWireLogReadCounters(YES);AnswerCounters(run);CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses failure"] hasPrefix:@"EU find (phase 2, status 51, at "]);
  CHECK(TMC_FAIL_EU_FIND==TMC_FAIL_UNEXPECTED+1&&TMC_FAIL_UNEXPECTED==9);
  gap[TMC_W_INSTALL]=TMC_INSTALL_REFUSED_WORDS|1u<<8|1u<<16|1u<<24;
  TIOMediaWireLogReadCounters(YES);AnswerCounters(gap);CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses diagnosis"] hasPrefix:@"Not installed: this firmware's stock code differs"]);

  // 9. A read that the gate stops partway: a device change to TMG23 glasses, a page from the old glasses arriving after
  // it: no further TMS:, and the old counters leave the rows. Unlatching mid-read ends it too. A timeout keeps the last
  // complete set (no half-new words).
  SetDevice(@"peer-c");Status(tmg24);Advance(31);NSUInteger c0=CounterSends();TIOMediaWireLogReadCounters(YES);CHECK(CounterSends()==c0+1);
  NSData *first=Sent.lastObject;uint8_t raw1[32];TMQCommand q1;CHECK(tms_uncarrier(first.bytes,first.length,raw1,false)&&tmq_decode(raw1,32,&q1));
  SetDevice(@"peer-t23");Status(tmg23);
  { TMCPage c={.request=q1.request,.page=0,.pages=TMC_PAGES,.words={9,9,9,9}};uint8_t out[32],car[74];tmc_encode(out,&c);tms_carrier(car,out,true);
    CHECK(TIOMediaConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":@"peer-c",@"businessId":@15,@"payload":[NSData dataWithBytes:car length:74]}}));Drain(); }
  CHECK(CounterSends()==c0+1);   // nothing to the TMG23
  NSDictionary *rows9=ByLabel(TIOMediaWireLogRows());CHECK(!rows9[@"Feed glasses install"]&&[rows9[@"Feed glasses counters"] hasPrefix:@"not read"]);
  // Back on TMG24 glasses: a read, page 0 answered, then the link drops (unlatch): the next page is not asked.
  SetDevice(@"peer-c");Status(tmg24);Advance(31);c0=CounterSends();TIOMediaWireLogReadCounters(YES);
  NSData *r2=Sent.lastObject;CHECK(tms_uncarrier(r2.bytes,r2.length,raw1,false)&&tmq_decode(raw1,32,&q1));
  SetLink(TIOProtocolLinkDown);
  { TMCPage c={.request=q1.request,.page=0,.pages=TMC_PAGES};uint8_t out[32],car[74];tmc_encode(out,&c);tms_carrier(car,out,true);
    CHECK(TIOMediaConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":@"peer-c",@"businessId":@15,@"payload":[NSData dataWithBytes:car length:74]}}));Drain(); }
  CHECK(CounterSends()==c0+1);SetLink(TIOProtocolLinkUp);Status(tmg24);
  // The same glasses, still latched, leave the gate mid-read (a firmware stage starts): page 0 is taken, page 1 not asked.
  Advance(31);c0=CounterSends();TIOMediaWireLogReadCounters(YES);CHECK(CounterSends()==c0+1);
  NSData *rs=Sent.lastObject;CHECK(tms_uncarrier(rs.bytes,rs.length,raw1,false)&&tmq_decode(raw1,32,&q1));
  OTAStage=3;CHECK(TIOMediaSupported());
  { TMCPage c={.request=q1.request,.page=0,.pages=TMC_PAGES};uint8_t out[32],car[74];tmc_encode(out,&c);tms_carrier(car,out,true);
    CHECK(TIOMediaConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":@"peer-c",@"businessId":@15,@"payload":[NSData dataWithBytes:car length:74]}}));Drain(); }
  CHECK(CounterSends()==c0+1);CHECK(![ByLabel(TIOMediaWireLogRows())[@"Feed glasses counters"] isEqual:@"reading"]);
  OTAStage=0;Status(tmg24);
  // A complete set, then a read that times out after some pages: the rows keep the complete set.
  Advance(31);TIOMediaWireLogReadCounters(YES);uint32_t full[TMC_WORDS];for(unsigned i=0;i<TMC_WORDS;i++)full[i]=0;full[TMC_W_INSTALL]=TMC_INSTALL_DONE|1u<<8|1u<<16|1u<<24;full[TMC_W_ADOPTIONS]=42;
  full[TMC_W_SUBSCRIBE]=0x00ffffffu;full[TMC_W_WRITES]=0xffffffffu;AnswerCounters(full);
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses AMS start"] hasPrefix:@"links adopted 42,"]);
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses discovery"] isEqual:@"searches 0 (call fails 0), AMS results 0 (last at -), completions claimed 0 (status -), passed while searching 0, absent 0; our completion passed to a busy ANCS 0"]);   // no result, nothing claimed: no tick, no status
  full[TMC_W_RESULT_MS]=24270;full[TMC_W_COMPLETIONS]=1;full[TMC_W_SEARCH_PASSED]=0x85012345u;TIOMediaWireLogReadCounters(YES);AnswerCounters(full);   // the device's prediction, with a failed-search status
  CHECK([ByLabel(TIOMediaWireLogRows())[@"Feed glasses discovery"] isEqual:@"searches 0 (call fails 0), AMS results 0 (last at 24270 ms), completions claimed 1 (status 133), passed while searching 9029, absent 0; our completion passed to a busy ANCS 1"]);   // 0x2345 passed while searching; byte 2: our completion reached a busy ANCS
  TIOMediaWireLogReadCounters(YES);NSData *r3=Sent.lastObject;CHECK(tms_uncarrier(r3.bytes,r3.length,raw1,false)&&tmq_decode(raw1,32,&q1));
  { TMCPage c={.request=q1.request,.page=0,.pages=TMC_PAGES,.words={1,0,0,0}};uint8_t out[32],car[74];tmc_encode(out,&c);tms_carrier(car,out,true);
    CHECK(TIOMediaConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":@"peer-c",@"businessId":@15,@"payload":[NSData dataWithBytes:car length:74]}}));Drain(); }
  NSData *r4=Sent.lastObject;CHECK(tms_uncarrier(r4.bytes,r4.length,raw1,false)&&tmq_decode(raw1,32,&q1)&&q1.on==1);   // page 1 asked
  { TMCPage c={.request=q1.request,.page=1,.pages=TMC_PAGES,.words={7,0,0,0}};uint8_t out[32],car[74];tmc_encode(out,&c);tms_carrier(car,out,true);   // the right request, a page out of order
    NSUInteger b=CounterSends();CHECK(TIOMediaConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":@"peer-c",@"businessId":@15,@"payload":[NSData dataWithBytes:car length:74]}}));Drain();CHECK(CounterSends()==b+1); }
  Advance(4);   // page 2 never answered
  NSDictionary *rows10=ByLabel(TIOMediaWireLogRows());
  CHECK([rows10[@"Feed glasses AMS start"] hasPrefix:@"links adopted 42,"]&&[rows10[@"Feed glasses install"] hasPrefix:@"done"]&&[rows10[@"Feed glasses counters"] isEqual:([NSString stringWithFormat:@"no answer to the last re-read; showing the read from 4 s ago, %u pages",(unsigned)TMC_PAGES])]);
  // Glasses that never answered a read (here: new glasses, so the earlier set is dropped): the row asks whether the firmware
  // has counters, and no counter rows follow.
  SetDevice(@"peer-d");Status(tmg24);Advance(31);c0=CounterSends();TIOMediaWireLogReadCounters(YES);CHECK(CounterSends()==c0+1);
  Advance(4);NSArray *none=TIOMediaWireLogRows();
  CHECK([ByLabel(none)[@"Feed glasses counters"] isEqual:@"no answer (firmware without counters?)"]&&ByLabel(none)[@"Feed glasses diagnosis"]==nil);
  SetDevice(@"peer-c");Status(tmg24);
  // The device moves on without a notification (TIOProtocolDevice() alone changed) while a read waits: the old glasses'
  // page arrives and is not followed by a request to the new device.
  Status(tmg24);Advance(31);c0=CounterSends();TIOMediaWireLogReadCounters(YES);CHECK(CounterSends()==c0+1);
  NSData *r5=Sent.lastObject;CHECK(tms_uncarrier(r5.bytes,r5.length,raw1,false)&&tmq_decode(raw1,32,&q1));
  Device=@"peer-quiet";
  { TMCPage c={.request=q1.request,.page=0,.pages=TMC_PAGES};uint8_t out[32],car[74];tmc_encode(out,&c);tms_carrier(car,out,true);
    CHECK(TIOMediaConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":@"peer-c",@"businessId":@15,@"payload":[NSData dataWithBytes:car length:74]}}));Drain(); }
  CHECK(CounterSends()==c0+1);Device=@"peer-c";SetDevice(@"peer-c");Status(tmg24);
  // Replies from other glasses are not counted as this link's.
  NSUInteger replies=(NSUInteger)Num(@"replies");
  { TMRReply r={77,TMQ_QUERY,1,TMR_OK,TMR_LIVE_RUNNING};uint8_t out[32],car[74];tmr_encode(out,&r);tms_carrier(car,out,true);
    CHECK(TIOMediaConsume(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":@"peer-other",@"businessId":@15,@"payload":[NSData dataWithBytes:car length:74]}})); }
  CHECK((NSUInteger)Num(@"replies")==replies);

  unsigned cleared=0;
  for(unsigned pages=0;pages<=1;pages++){
   uint32_t gen=100+pages*2;Play(gen);
   NSDictionary *real=TIOMediaNowPlaying();
   CHECK([real[@"title"] isEqual:@"A"]&&[real[@"artist"] isEqual:@""]&&[real[@"album"] isEqual:@""]);
   TMNRecord empty={.kind=TMN_TRACK,.pages=1,.generation=gen+1,.text_pages={pages,pages,pages}};
   TIOMediaConsume(MediaEvent(Device,&empty));
   for(unsigned k=0;pages&&k<3;k++){TMNRecord blank={.kind=TMN_TITLE+k,.pages=1,.generation=gen+1};TIOMediaConsume(MediaEvent(Device,&blank));}
   Drain();if(!TIOMediaNowPlaying())cleared++;
  }
  printf("empty track forms cleared: %u/2\n",cleared);CHECK(cleared==2);

  // The player's song: none, the glasses' (any app) or the test bench's demo.
  NSArray *sources=@[@"none",@"glasses",@"demo"];
  unsigned matched=0;
  for(unsigned k=0;k<3;k++){
   Demo=k==2;GlassesSong=k==1;
   NSString *row=ByLabel(TIOMediaWireLogRows())[@"Feed player"];
   if([row hasPrefix:[sources[k] stringByAppendingString:@": "]]&&row.length>[sources[k] length]+2)matched++;
  }
  Demo=GlassesSong=NO;
  printf("Feed player sources with reason: %u/3\n",matched);CHECK(matched==3);

  SetDevice(@"peer-stopped");Status(tmg24);TIOMediaRefresh();AnswerLive(TMR_LIVE_INSTALLED);
  NSUInteger reads=Requests();TMNRecord track={.kind=TMN_TRACK,.pages=1,.generation=99,.text_pages={1,0,0}};
  TMNRecord title={.kind=TMN_TITLE,.pages=1,.generation=99,.text={'S','o','n','g'}};
  TMNRecord state={.kind=TMN_STATE,.pages=1,.generation=99,.play=TMN_PLAY_PLAYING,.rate100=100};
  TIOMediaConsume(MediaEvent(Device,&track));TIOMediaConsume(MediaEvent(Device,&title));TIOMediaConsume(MediaEvent(Device,&state));Drain();
  BOOL playing=[TIOMediaNowPlaying()[@"title"] isEqual:@"Song"];
  state.flags=TMN_F_STOPPED;TIOMediaConsume(MediaEvent(Device,&state));Drain();
  BOOL stopped=!TIOMediaNowPlaying()&&[TIOMediaSwitchStatus()[@"notUpdating"] boolValue];
  state.flags=0;TIOMediaConsume(MediaEvent(Device,&state));Drain();
  BOOL resumed=[TIOMediaNowPlaying()[@"title"] isEqual:@"Song"]&&![TIOMediaSwitchStatus()[@"notUpdating"] boolValue];
  printf("X1 INSTALLED: song %d, stopped %d, resumed %d, additional requests %lu\n",playing,stopped,resumed,(unsigned long)(Requests()-reads));
  CHECK(playing&&stopped&&resumed&&Requests()==reads);
  // A2-3: the feed's truncated bits reach the player with the song; a set the glasses did not cut reads 0.
  TMNRecord cut={.kind=TMN_TRACK,.pages=1,.generation=100,.text_pages={1,0,0},.truncated=TMN_TRUNC_TITLE|TMN_TRUNC_ARTIST};
  TMNRecord cutTitle={.kind=TMN_TITLE,.pages=1,.generation=100,.text={'L','o','n','g'}};
  TIOMediaConsume(MediaEvent(Device,&cut));TIOMediaConsume(MediaEvent(Device,&cutTitle));Drain();
  BOOL cutBits=[TIOMediaNowPlaying()[@"title"] isEqual:@"Long"]&&[TIOMediaNowPlaying()[@"truncated"] isEqual:@(TMN_TRUNC_TITLE|TMN_TRUNC_ARTIST)];
  cut.generation=cutTitle.generation=101;cut.truncated=0;
  TIOMediaConsume(MediaEvent(Device,&cut));TIOMediaConsume(MediaEvent(Device,&cutTitle));Drain();
  BOOL whole=[TIOMediaNowPlaying()[@"truncated"] isEqual:@0];
  printf("A2-3 truncated bits: cut %d, whole %d\n",cutBits,whole);CHECK(cutBits&&whole);
  printf("media-feed-log: PASS (%u checks)\n",Checks);
 }
 return 0;
}
