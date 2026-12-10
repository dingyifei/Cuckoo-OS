// Wire-log builds: the music feed's counters and the latch reason (MediaRuntime.m TIOMediaWireLogSnapshot / Rows, MediaFeed.m
// setsComplete / setsDropped / resendQueries), and the TMS: note (media.tms) the addon writes for each request it sends.
// Numbers and fixed reasons only: no text from a record ever reaches the snapshot or the rows. Built with TIO_WIRE_LOG=1;
// the recorder itself is not linked, its note entry point is recorded here. Virtual time (MediaRuntimeHarness.h).
#import "MediaRuntimeHarness.h"
#import "MediaFeed.h"
#import "WireLog.h"

static NSMutableArray<NSDictionary *> *Notes;
void TIOWireLogNativeNote(NSString *kind,NSDictionary *fields){[Notes addObject:@{@"kind":kind,@"fields":fields}];}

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
 NSArray *rows=TIOMediaWireLogRows();CHECK(rows.count==7);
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
  TIOMediaRefresh();CHECK(Num(@"requests")==1&&Notes.count==1);
  NSDictionary *note=Notes[0];uint8_t raw[32];TMQCommand q;
  CHECK(tms_uncarrier(Sent.lastObject.bytes,Sent.lastObject.length,raw,false)&&tmq_decode(raw,32,&q));
  CHECK([note[@"kind"] isEqual:@"media.tms"]&&[note[@"fields"][@"request"] isEqual:@(q.request)]&&[note[@"fields"][@"op"] isEqual:@(TMQ_QUERY)]&&
        [note[@"fields"][@"on"] isEqual:@0]&&[note[@"fields"][@"sent"] isEqual:@YES]);
  for(id v in [note[@"fields"] allValues])CHECK([v isKindOfClass:NSNumber.class]);
  AnswerLast();CHECK(Num(@"replies")==1&&Num(@"replyOp")==TMQ_QUERY&&Num(@"replyResult")==TMR_OK&&Num(@"replyLive")==TMR_LIVE_INSTALLED&&Num(@"replyOn")==1);
  Advance(3);CHECK(Num(@"lastReplyAge")==3);
  CHECK([TIOMediaWireLogRows()[6][1] isEqual:@"query, on yes, ok, live installed, 3 s ago"]);
  CHECK([TIOMediaWireLogRows()[5][1] isEqual:@"1 sent (0 failed), 1 replies"]);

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

  printf("media-feed-log: PASS (%u checks)\n",Checks);
 }
 return 0;
}
