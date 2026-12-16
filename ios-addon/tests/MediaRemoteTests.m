// TMG25 controls for music from any app, the phone's op 3 client (MediaRemote.m) and its place in the runtime (MediaRuntime.m).
// Part 1 drives a TIOMediaRemoteLink on a fake transport: the probe and support per link, silent glasses (TMG24) as "no
// controls" and never an error, one command out, a new request id each, every result code of the firmware brief §7 and its
// addendum §6 (LATE, BUSY after NO_ANSWER, NO_ANSWER "may still act", UNSUPPORTED with the list, NOT_READY why-bits, 0x85),
// the phone's own time, no retry and no resend, and which replies count. Part 2 runs the real runtime (MediaRuntimeHarness.h):
// the probe after the latch, once per link, again only when the Music page opens and the last answer is 30 s old; op 3 replies
// kept away from the switch link; sends need the latch and no firmware stage but not the foreground. The firmware's own golden
// replies (firmware/tests/media_op3_vectors.h) decode on the phone. Virtual time: no waits.
#import "MediaRuntimeHarness.h"
#import "MediaRemote.h"
#include "media_op3_vectors.h"

// ---- Part 1: the link on a fake transport ---------------------------------------------------------------------------------
static NSString *LinkPeer=@"glasses-1";static BOOL LinkAllowed=YES,LinkRefuse;
static NSMutableArray<NSData *> *Wire;static NSUInteger Notified;static NSMutableArray<NSDictionary *> *Outcomes;
static TIOMediaRemoteLink *NewLink(void){
 Wire=[NSMutableArray new];Outcomes=[NSMutableArray new];Notified=0;LinkPeer=@"glasses-1";LinkAllowed=YES;LinkRefuse=NO;
 TIOMediaRemoteLink *l=[[TIOMediaRemoteLink alloc]initWithPeer:^{return LinkPeer;} allowed:^BOOL{return LinkAllowed;} clock:^{return VNow;}
  after:^(double seconds,dispatch_block_t block){[Timers addObject:@[@(VNow+seconds),[block copy]]];} send:^BOOL(NSData *d){if(LinkRefuse)return NO;[Wire addObject:d];return YES;}];
 l.changed=^{Notified++;};l.answered=^(NSDictionary *last){[Outcomes addObject:last];};
 return l;
}
static TMQCommand WireAt(NSUInteger i){uint8_t raw[32];TMQCommand q;CHECK(i<Wire.count&&tms_uncarrier(Wire[i].bytes,Wire[i].length,raw,false)&&tmq_decode(raw,32,&q));
 CHECK(q.op==TMQ_REMOTE);for(unsigned k=12;k<28;k++)CHECK(raw[k]==0);return q;}
static NSDictionary *Reply(NSString *peer,TMQCommand q,uint8_t result,uint8_t status,uint8_t flags,uint16_t supported){return RemoteReplyEvent(peer,q,result,status,flags,supported);}
static TIOMediaRemoteOutcome Outcome(TIOMediaRemoteLink *l){return (TIOMediaRemoteOutcome)[l.last[@"outcome"] integerValue];}
static const uint8_t Found=TMR_RC_FOUND,Listed=TMR_RC_FOUND|TMR_RC_LIST;
// A link whose probe was answered: support Yes, the list as given.
static TIOMediaRemoteLink *Supported(uint8_t flags,uint16_t mask){
 TIOMediaRemoteLink *l=NewLink();CHECK([l probe]);TMQCommand p=WireAt(0);CHECK([l consume:Reply(LinkPeer,p,TMR_OK,0xff,flags,mask)]);
 CHECK(l.support==TIOMediaRemoteYes);return l;
}

static void LinkTests(void){
 // 1. The probe: one TMQ1 op 3 with command 0xff and origin 0 on the link, once; support Asking until it is answered.
 TIOMediaRemoteLink *l=NewLink();CHECK(l.support==TIOMediaRemoteUnknown&&!l.busy&&!l.last);
 CHECK(![l send:TMQ_RC_PLAY origin:TMQ_FROM_PHONE]&&Wire.count==0);   // no command before the glasses answered
 CHECK([l probe]);CHECK(Wire.count==1);TMQCommand p=WireAt(0);CHECK(p.command==TMQ_RC_PROBE&&p.origin==0&&p.request);
 CHECK(l.support==TIOMediaRemoteAsking);CHECK(![l probe]&&![l reprobe:0]&&Wire.count==1);
 // 2. Silent glasses (TMG24 drops op 3): after 6 s support is No, quietly. No outcome is ever reported, nothing is sent again,
 //    and no command goes out.
 Advance(5.99);CHECK(l.support==TIOMediaRemoteAsking);Advance(0.01);CHECK(l.support==TIOMediaRemoteNo);
 CHECK(Outcomes.count==0&&!l.last);Advance(600);CHECK(Wire.count==1);
 CHECK(![l send:TMQ_RC_NEXT origin:TMQ_FROM_LENS]&&Wire.count==1&&Outcomes.count==0);
 printf("silent glasses: support no after 6 s, 1 probe sent, 0 outcomes\n");
 // 3. A late answer to the probe still counts: support Yes with the glasses' flags and list.
 CHECK([l consume:Reply(LinkPeer,p,TMR_OK,0xff,Listed,0x001f)]);CHECK(l.support==TIOMediaRemoteYes&&l.flags==Listed&&l.supported==0x1f&&l.live==TMR_LIVE_RUNNING);
 // The list: a known list excludes what it lacks; an unknown or empty one excludes nothing.
 CHECK([l allows:TMQ_RC_PLAY]&&[l allows:TMQ_RC_PREVIOUS]&&![l allows:5]&&![l allows:TMQ_RC_PROBE]);
 TIOMediaRemoteLink *u=Supported(Found,0);CHECK([u allows:TMQ_RC_NEXT]&&[u allows:5]);
 TIOMediaRemoteLink *e=Supported(Listed,0);CHECK([e allows:TMQ_RC_NEXT]);
 TIOMediaRemoteLink *three=Supported(Listed,0x7);CHECK([three allows:TMQ_RC_PAUSE]&&![three allows:TMQ_RC_NEXT]&&![three allows:TMQ_RC_PREVIOUS]);

 // 4. Play from a phone button: one record, a new request id, the command and origin as given; one command out at a time.
 l=Supported(Listed,0x1f);uint32_t probeRequest=WireAt(0).request;
 CHECK([l send:TMQ_RC_PLAY origin:TMQ_FROM_PHONE]);CHECK(Wire.count==2);TMQCommand c=WireAt(1);
 CHECK(c.command==TMQ_RC_PLAY&&c.origin==TMQ_FROM_PHONE&&c.request&&c.request!=probeRequest);
 CHECK(l.busy&&Outcome(l)==TIOMediaRemotePending&&Outcomes.count==0);
 CHECK(![l send:TMQ_RC_NEXT origin:TMQ_FROM_PHONE]&&![l send:TMQ_RC_NEXT origin:TMQ_FROM_LENS]&&Wire.count==2);   // one at a time
 CHECK(![l probe]&&![l reprobe:0]&&Wire.count==2);   // no probe while a command is out (it would make the command not the newest)
 CHECK([l consume:Reply(LinkPeer,c,TMR_OK,0,Listed,0x1f)]);
 CHECK(!l.busy&&Outcome(l)==TIOMediaRemoteOK&&Outcomes.count==1&&[Outcomes[0][@"command"] isEqual:@(TMQ_RC_PLAY)]&&[Outcomes[0][@"origin"] isEqual:@(TMQ_FROM_PHONE)]&&![Outcomes[0][@"late"] boolValue]);
 // The same answer again (the glasses repeat their newest reply for a retry) changes nothing.
 CHECK([l consume:Reply(LinkPeer,c,TMR_OK,0,Listed,0x1f)]);CHECK(Outcomes.count==1);
 // 5. Every command gets a new request id; nothing but Play, Pause, Next and Previous with a phone or lens origin is sent.
 NSMutableSet *ids=[NSMutableSet setWithObjects:@(probeRequest),@(c.request),nil];
 const uint8_t cmds[]={TMQ_RC_PAUSE,TMQ_RC_NEXT,TMQ_RC_PREVIOUS,TMQ_RC_PLAY};
 for(unsigned i=0;i<40;i++){
  uint8_t cmd=cmds[i%4],origin=i%2?TMQ_FROM_LENS:TMQ_FROM_PHONE;CHECK([l send:cmd origin:origin]);TMQCommand q=WireAt(Wire.count-1);
  CHECK(q.command==cmd&&q.origin==origin&&q.request&&![ids containsObject:@(q.request)]);[ids addObject:@(q.request)];
  CHECK([l consume:Reply(LinkPeer,q,TMR_OK,0,Listed,0x1f)]&&!l.busy);
 }
 NSUInteger sent=Wire.count;
 for(int bad=0;bad<=255;bad++){if(bad==TMQ_RC_PLAY||bad==TMQ_RC_PAUSE||bad==TMQ_RC_NEXT||bad==TMQ_RC_PREVIOUS||bad==TIOMediaRemoteSkipForward||bad==TIOMediaRemoteSkipBackward)continue;CHECK(![l send:(uint8_t)bad origin:TMQ_FROM_PHONE]);}
 CHECK(![l send:TMQ_RC_PLAY origin:0]&&![l send:TMQ_RC_PLAY origin:3]&&Wire.count==sent);   // never Toggle (2), never the probe as a command
 printf("request ids: %lu distinct over %lu records; Toggle, reserved commands and bad origins never sent\n",(unsigned long)ids.count,(unsigned long)Wire.count);

 // 6. The result codes, each with its outcome; nothing claims success but TMR_OK and a TMR_LATE with status 0.
 struct {uint8_t result,status;TIOMediaRemoteOutcome outcome;} codes[]={
  {TMR_WRITE_FAILED,0x85,TIOMediaRemoteFailed},{TMR_WRITE_FAILED,0x0e,TIOMediaRemoteFailed},{TMR_UNSUPPORTED,0xff,TIOMediaRemoteUnsupported},
  {TMR_NOT_READY,TMR_WHY_PHASE|TMR_WHY_NO_RC,TIOMediaRemoteNotReady},{TMR_BUSY,0xff,TIOMediaRemoteBusy},{TMR_STALE,0xff,TIOMediaRemoteStale},
  {TMR_LATE,0,TIOMediaRemoteOK},{TMR_LATE,0x85,TIOMediaRemoteFailed}};
 for(unsigned i=0;i<sizeof codes/sizeof codes[0];i++){
  CHECK([l send:TMQ_RC_NEXT origin:TMQ_FROM_PHONE]);TMQCommand q=WireAt(Wire.count-1);
  CHECK([l consume:Reply(LinkPeer,q,codes[i].result,codes[i].status,Listed,codes[i].result==TMR_UNSUPPORTED?0x7:0x1f)]);
  CHECK(!l.busy&&Outcome(l)==codes[i].outcome&&[l.last[@"result"] isEqual:@(codes[i].result)]&&[l.last[@"status"] isEqual:@(codes[i].status)]);
  if(codes[i].result==TMR_UNSUPPORTED)CHECK(l.supported==0x7&&![l allows:TMQ_RC_NEXT]);   // the reply's list is taken at once
 }
 // 6b. The skips (9 and 10) go out as any command once the list has them.
 CHECK([l send:TMQ_RC_NEXT origin:TMQ_FROM_LENS]);c=WireAt(Wire.count-1);CHECK([l consume:Reply(LinkPeer,c,TMR_UNSUPPORTED,0xff,Listed,0x0607)]);
 CHECK([l allows:TIOMediaRemoteSkipForward]&&[l allows:TIOMediaRemoteSkipBackward]&&[l send:TIOMediaRemoteSkipForward origin:TMQ_FROM_LENS]);c=WireAt(Wire.count-1);
 CHECK(c.command==9&&c.origin==TMQ_FROM_LENS&&[l consume:Reply(LinkPeer,c,TMR_OK,0,Listed,0x0607)]&&Outcome(l)==TIOMediaRemoteOK);
 // 7. NO_ANSWER: it may still act. The command stays out (the glasses answer BUSY until its outcome), so nothing else is sent;
 //    TMR_LATE ends it with the outcome. Nothing is ever resent.
 l=Supported(Listed,0x1f);CHECK([l send:TMQ_RC_PAUSE origin:TMQ_FROM_LENS]);c=WireAt(1);sent=Wire.count;
 CHECK([l consume:Reply(LinkPeer,c,TMR_NO_ANSWER,0xff,Listed,0x1f)]);CHECK(Outcome(l)==TIOMediaRemoteNoAnswer&&l.busy);
 Advance(5);CHECK(l.busy&&![l send:TMQ_RC_NEXT origin:TMQ_FROM_LENS]&&Wire.count==sent);
 CHECK([l consume:Reply(LinkPeer,c,TMR_LATE,0,Listed,0x1f)]);CHECK(!l.busy&&Outcome(l)==TIOMediaRemoteOK&&[l.last[@"late"] boolValue]&&Outcomes.count==2);
 CHECK([l consume:Reply(LinkPeer,c,TMR_LATE,0,Listed,0x1f)]);CHECK(Outcomes.count==2);   // a copy of it changes nothing
 // ...a late failure (0x85: shown as the number, no cause named)...
 CHECK([l send:TMQ_RC_PLAY origin:TMQ_FROM_PHONE]);c=WireAt(Wire.count-1);CHECK([l consume:Reply(LinkPeer,c,TMR_NO_ANSWER,0xff,Listed,0x1f)]);
 CHECK([l consume:Reply(LinkPeer,c,TMR_LATE,0x85,Listed,0x1f)]);CHECK(!l.busy&&Outcome(l)==TIOMediaRemoteFailed&&[l.last[@"status"] isEqual:@0x85]);
 // ...or no TMR_LATE at all (a disconnect, a newer post on the glasses): the command is no longer out after 10 s, still NoAnswer.
 CHECK([l send:TMQ_RC_NEXT origin:TMQ_FROM_PHONE]);c=WireAt(Wire.count-1);CHECK([l consume:Reply(LinkPeer,c,TMR_NO_ANSWER,0xff,Listed,0x1f)]);
 sent=Wire.count;Advance(9.99);CHECK(l.busy);Advance(0.01);CHECK(!l.busy&&Outcome(l)==TIOMediaRemoteNoAnswer&&Wire.count==sent);
 Advance(600);CHECK(Wire.count==sent);
 // 8. No reply within the phone's 6 s: NoAnswer, the command no longer out, nothing resent; the answer that comes later is taken.
 CHECK([l send:TMQ_RC_PREVIOUS origin:TMQ_FROM_LENS]);c=WireAt(Wire.count-1);sent=Wire.count;
 Advance(5.99);CHECK(l.busy&&Outcome(l)==TIOMediaRemotePending);Advance(0.01);CHECK(!l.busy&&Outcome(l)==TIOMediaRemoteNoAnswer&&Wire.count==sent);
 NSUInteger outcomes=Outcomes.count;CHECK([l consume:Reply(LinkPeer,c,TMR_OK,0,Listed,0x1f)]);CHECK(Outcome(l)==TIOMediaRemoteOK&&[l.last[@"late"] boolValue]&&Outcomes.count==outcomes+1);
 Advance(600);CHECK(Wire.count==sent);
 // 8b. The glasses' first answer comes after the phone's 6 s and is NO_ANSWER: the write is still out on the glasses (they answer
 //     BUSY until its outcome), so the command is out again here: nothing is sent until its TMR_LATE, or 10 s without one.
 CHECK([l send:TMQ_RC_NEXT origin:TMQ_FROM_LENS]);c=WireAt(Wire.count-1);Advance(6);CHECK(!l.busy&&Outcome(l)==TIOMediaRemoteNoAnswer);
 CHECK([l consume:Reply(LinkPeer,c,TMR_NO_ANSWER,0xff,Listed,0x1f)]);sent=Wire.count;
 CHECK(l.busy&&Outcome(l)==TIOMediaRemoteNoAnswer&&![l send:TMQ_RC_PLAY origin:TMQ_FROM_PHONE]&&Wire.count==sent);
 CHECK([l consume:Reply(LinkPeer,c,TMR_LATE,0,Listed,0x1f)]);CHECK(!l.busy&&Outcome(l)==TIOMediaRemoteOK&&[l.last[@"late"] boolValue]);
 CHECK([l send:TMQ_RC_PLAY origin:TMQ_FROM_PHONE]);c=WireAt(Wire.count-1);Advance(6);
 CHECK([l consume:Reply(LinkPeer,c,TMR_NO_ANSWER,0xff,Listed,0x1f)]);CHECK(l.busy);Advance(9.99);CHECK(l.busy);Advance(0.01);CHECK(!l.busy);
 CHECK([l consume:Reply(LinkPeer,c,TMR_OK,0,Listed,0x1f)]&&!l.busy);   // settle the link for the next case
 // 8c. TMR_STALE with status 0xfe (the TMG25 fix: "this older request id was not written again") proves nothing about the first
 //     write and a real TMR_LATE may still follow: the command keeps the state it had, out or not, until its TMR_LATE or the
 //     phone's own time ends; nothing is resent. The manager's checked case: A NO_ANSWER, then STALE/0xfe, then A's real LATE.
 //     P1 STALE/0xfe as the first answer: still out, still Pending, nothing posted. P2 after NO_ANSWER: still NoAnswer and out.
 NSUInteger stale0=Outcomes.count;
 CHECK([l send:TMQ_RC_PAUSE origin:TMQ_FROM_PHONE]);c=WireAt(Wire.count-1);sent=Wire.count;
 CHECK([l consume:Reply(LinkPeer,c,TMR_STALE,TMR_STALE_OLDER,Listed,0x1f)]);CHECK(l.busy&&Outcome(l)==TIOMediaRemotePending&&Outcomes.count==stale0);
 CHECK([l consume:Reply(LinkPeer,c,TMR_NO_ANSWER,0xff,Listed,0x1f)]);CHECK(l.busy&&Outcome(l)==TIOMediaRemoteNoAnswer);
 CHECK([l consume:Reply(LinkPeer,c,TMR_STALE,TMR_STALE_OLDER,Listed,0x1f)]);CHECK(l.busy&&Outcome(l)==TIOMediaRemoteNoAnswer&&Outcomes.count==stale0+1);
 CHECK([l consume:Reply(LinkPeer,c,TMR_LATE,0,Listed,0x1f)]);CHECK(!l.busy&&Outcome(l)==TIOMediaRemoteOK&&Wire.count==sent);
 //     P3 after an OK: still OK, nothing posted, the link free.
 CHECK([l send:TMQ_RC_PLAY origin:TMQ_FROM_PHONE]);c=WireAt(Wire.count-1);CHECK([l consume:Reply(LinkPeer,c,TMR_OK,0,Listed,0x1f)]);outcomes=Outcomes.count;
 CHECK([l consume:Reply(LinkPeer,c,TMR_STALE,TMR_STALE_OLDER,Listed,0x1f)]);CHECK(!l.busy&&Outcome(l)==TIOMediaRemoteOK&&Outcomes.count==outcomes);
 //     P4 after the phone's own time: still NoAnswer, no new outcome, and the real LATE still counts.
 CHECK([l send:TMQ_RC_NEXT origin:TMQ_FROM_PHONE]);c=WireAt(Wire.count-1);sent=Wire.count;Advance(6);CHECK(!l.busy&&Outcome(l)==TIOMediaRemoteNoAnswer);
 outcomes=Outcomes.count;CHECK([l consume:Reply(LinkPeer,c,TMR_STALE,TMR_STALE_OLDER,Listed,0x1f)]);
 CHECK(!l.busy&&Outcome(l)==TIOMediaRemoteNoAnswer&&Outcomes.count==outcomes);
 CHECK([l consume:Reply(LinkPeer,c,TMR_LATE,0x0e,Listed,0x1f)]);CHECK(Outcome(l)==TIOMediaRemoteFailed&&[l.last[@"status"] isEqual:@0x0e]);
 Advance(600);CHECK(Wire.count==sent);
 // 8d. BUSY: the command is done here and never sent again by the phone; the user's next press goes as a NEW request id (a same-id
 //     retry could get the glasses' cached BUSY forever).
 CHECK([l send:TMQ_RC_NEXT origin:TMQ_FROM_LENS]);TMQCommand busy=WireAt(Wire.count-1);
 sent=Wire.count;   // counted before the BUSY is taken: a resend made while taking it (the same id, at once) counts too
 CHECK([l consume:Reply(LinkPeer,busy,TMR_BUSY,0xff,Listed,0x1f)]);CHECK(!l.busy&&Outcome(l)==TIOMediaRemoteBusy&&Wire.count==sent);
 Advance(600);CHECK(Wire.count==sent);
 CHECK([l send:TMQ_RC_NEXT origin:TMQ_FROM_LENS]);c=WireAt(Wire.count-1);CHECK(c.request!=busy.request&&c.command==busy.command);
 CHECK([l consume:Reply(LinkPeer,c,TMR_OK,0,Listed,0x1f)]&&!l.busy);
 printf("TMG25 fix contract: STALE/0xfe keeps the command's state until LATE or the phone's time; BUSY never resent, the next press a new id\n");
 // 9. Replies that do not count: another peer, an older command, the right request with another command or origin, a probe answer
 //    with an origin. Each is ours (consumed), none changes the outcome. A switch reply (op 0) is not the remote link's.
 CHECK([l send:TMQ_RC_NEXT origin:TMQ_FROM_PHONE]);TMQCommand older=c;c=WireAt(Wire.count-1);outcomes=Outcomes.count;
 CHECK([l consume:Reply(@"glasses-2",c,TMR_OK,0,Listed,0x1f)]);
 CHECK([l consume:Reply(LinkPeer,older,TMR_WRITE_FAILED,0x85,Listed,0x1f)]);
 TMQCommand other=c;other.command=TMQ_RC_PREVIOUS;CHECK([l consume:Reply(LinkPeer,other,TMR_OK,0,Listed,0x1f)]);
 other=c;other.origin=TMQ_FROM_LENS;CHECK([l consume:Reply(LinkPeer,other,TMR_OK,0,Listed,0x1f)]);
 CHECK(l.busy&&Outcome(l)==TIOMediaRemotePending&&Outcomes.count==outcomes);
 { TMRReply s0={.request=c.request,.op=TMQ_QUERY,.on=1,.result=TMR_OK,.live=TMR_LIVE_RUNNING};uint8_t raw[32],w[74];tmr_encode(raw,&s0);tms_carrier(w,raw,true);
   NSDictionary *op0=@{@"eventType":@"messageReceived",@"message":@{@"deviceId":LinkPeer,@"businessId":@15,@"payload":[NSData dataWithBytes:w length:74]}};CHECK(![l consume:op0]); }
 CHECK([l consume:Reply(LinkPeer,c,TMR_OK,0,Listed,0x1f)]&&!l.busy);
 // 10. A new link forgets: support Unknown, and an answer for the old link no longer counts. A command still out with no answer
 //     is settled first as NoAnswer (one outcome posted), so whoever shows it rolls back.
 CHECK([l send:TMQ_RC_PLAY origin:TMQ_FROM_PHONE]);c=WireAt(Wire.count-1);outcomes=Outcomes.count;
 [l reset];CHECK(l.support==TIOMediaRemoteUnknown&&!l.busy&&!l.last);
 CHECK(Outcomes.count==outcomes+1&&[Outcomes.lastObject[@"outcome"] isEqual:@(TIOMediaRemoteNoAnswer)]&&[Outcomes.lastObject[@"request"] isEqual:@(c.request)]);
 CHECK([l consume:Reply(LinkPeer,c,TMR_OK,0,Listed,0x1f)]);CHECK(l.support==TIOMediaRemoteUnknown&&Outcomes.count==outcomes+1);
 Advance(600);CHECK(Outcomes.count==outcomes+1);   // the old command's timer is void too
 [l reset];CHECK(Outcomes.count==outcomes+1);   // nothing out: a reset posts nothing
 //     While waiting for TMR_LATE after the glasses' NO_ANSWER, the NoAnswer was posted already: the reset frees the link and posts
 //     no second one (VoiceOver hears the answer once).
 l=Supported(Listed,0x1f);CHECK([l send:TMQ_RC_NEXT origin:TMQ_FROM_LENS]);c=WireAt(1);outcomes=Outcomes.count;
 CHECK([l consume:Reply(LinkPeer,c,TMR_NO_ANSWER,0xff,Listed,0x1f)]&&l.busy);CHECK(Outcomes.count==outcomes+1&&[Outcomes.lastObject[@"outcome"] isEqual:@(TIOMediaRemoteNoAnswer)]);
 [l reset];CHECK(Outcomes.count==outcomes+1&&!l.busy&&!l.last);
 //     The same after the phone's own time and the glasses' later NO_ANSWER (R2): out until TMR_LATE, the reset posts nothing more.
 l=Supported(Listed,0x1f);CHECK([l send:TMQ_RC_NEXT origin:TMQ_FROM_LENS]);c=WireAt(1);Advance(TIOMediaRemoteReplySeconds);
 CHECK([l consume:Reply(LinkPeer,c,TMR_NO_ANSWER,0xff,Listed,0x1f)]&&l.busy);outcomes=Outcomes.count;[l reset];CHECK(Outcomes.count==outcomes&&!l.busy);
 // Another peer without a reset forgets as well, and settles a command out the same way.
 l=Supported(Listed,0x1f);CHECK([l send:TMQ_RC_PAUSE origin:TMQ_FROM_PHONE]);outcomes=Outcomes.count;LinkPeer=@"glasses-2";
 CHECK(l.support==TIOMediaRemoteUnknown&&Outcomes.count==outcomes+1&&[Outcomes.lastObject[@"outcome"] isEqual:@(TIOMediaRemoteNoAnswer)]);
 // 11. Not allowed (no latch, a firmware stage), no peer, or the transport refusing: nothing out.
 l=Supported(Listed,0x1f);LinkAllowed=NO;CHECK(![l send:TMQ_RC_PLAY origin:TMQ_FROM_PHONE]&&Wire.count==1&&!l.last);LinkAllowed=YES;
 LinkRefuse=YES;CHECK(![l send:TMQ_RC_PLAY origin:TMQ_FROM_PHONE]);CHECK(!l.busy&&Outcome(l)==TIOMediaRemoteNotSent&&Outcomes.count==1);LinkRefuse=NO;
 l=NewLink();LinkRefuse=YES;CHECK(![l probe]&&l.support==TIOMediaRemoteUnknown);LinkRefuse=NO;CHECK([l probe]);
 l=NewLink();LinkPeer=nil;CHECK(![l probe]&&Wire.count==0);
 // 12. Asking again: only when the last answer is old enough, never while a probe or a command is out; support stays meanwhile.
 l=Supported(Listed,0x1f);CHECK(![l reprobe:30]);Advance(29.9);CHECK(![l reprobe:30]);Advance(0.1);CHECK([l reprobe:30]&&Wire.count==2);
 p=WireAt(1);CHECK(p.command==TMQ_RC_PROBE&&l.support==TIOMediaRemoteYes&&![l reprobe:0]);
 Advance(6);CHECK(l.support==TIOMediaRemoteYes);   // an unanswered second probe does not take the controls away
 printf("link: probe, silence, late answers, one out, %u result codes, NO_ANSWER then LATE, timeouts, foreign replies, reset: ok\n",(unsigned)(sizeof codes/sizeof codes[0]));
}

// ---- Golden replies: the firmware's own records (firmware/tests/media_op3_vectors.h) decode on the phone ----------------------
static void GoldenTests(void){
 const uint8_t expectCommand[]={TMQ_RC_PLAY,TMQ_RC_PROBE,TMQ_RC_PAUSE,TMQ_RC_PREVIOUS,TMQ_RC_NEXT,TMQ_RC_PLAY};
 const uint8_t expectResult[]={TMR_OK,TMR_OK,TMR_WRITE_FAILED,TMR_NOT_READY,TMR_BUSY,TMR_LATE};
 const unsigned n=sizeof op3_replies/sizeof op3_replies[0];CHECK(n==6);
 for(unsigned i=0;i<n;i++){
  uint8_t wire[74];tms_carrier(wire,op3_replies[i],true);TMRReply r;
  CHECK(TIOMediaRemoteDecodeReply(@{@"eventType":@"messageReceived",@"message":@{@"deviceId":@"g",@"businessId":@15,@"payload":[NSData dataWithBytes:wire length:74]}},&r));
  CHECK(r.op==TMQ_REMOTE&&r.command==expectCommand[i]&&r.result==expectResult[i]);
 }
 // And the phone's own records are the firmware's golden commands, byte for byte, for the same request, command and origin.
 const unsigned m=sizeof op3_commands/sizeof op3_commands[0];unsigned same=0;
 for(unsigned i=0;i<m;i++){TMQCommand q;CHECK(tmq_decode(op3_commands[i],32,&q));uint8_t raw[32];tmq_encode(raw,&q);same+=!memcmp(raw,op3_commands[i],32);}
 CHECK(same==m);
 printf("golden: %u firmware replies decode on the phone (LATE included), %u golden commands re-encode byte for byte\n",n,same);
}

// ---- Part 2: the runtime ----------------------------------------------------------------------------------------------------
static NSUInteger Answers;
static void RuntimeTests(void){
 [NSNotificationCenter.defaultCenter addObserverForName:TIOMediaRemoteDidAnswerNotification object:nil queue:nil usingBlock:^(NSNotification *n){Answers++;}];
 const uint32_t tmg23=TD_CAPS_TMG20,tmg24=TD_CAPS_TMG24;
 Device=@"peer-a";TIOMediaStart();
 // TMG23 (no bit 15): never a probe, nothing sent, no send possible.
 Status(tmg23);RefreshCaps=tmg23;TIOMediaRefresh();Advance(60);CHECK(RemoteSent.count==0&&Sent.count==0);
 CHECK(!TIOMediaRemoteSend(TMQ_RC_PLAY,TMQ_FROM_LENS)&&RemoteSent.count==0);
 CHECK([TIOMediaRemoteState()[@"support"] isEqual:@(TIOMediaRemoteUnknown)]);
 // 1. Latched by a status with bit 15 (the ask answered): the switch query and one probe.
 SetLink(TIOProtocolLinkDown);SetLink(TIOProtocolLinkUp);RefreshCaps=tmg24;Advance(6);CHECK(TIOMediaSupported());
 CHECK(RemoteSent.count==1&&Sent.count==1);TMQCommand p=RemoteAt(0);CHECK(p.command==TMQ_RC_PROBE&&p.origin==0);
 CHECK([TIOMediaRemoteState()[@"support"] isEqual:@(TIOMediaRemoteAsking)]);
 AnswerLast();   // the switch query (Sent's last) is answered as before
 // The Music page opening while the probe is out adds none.
 TIOMediaRefresh();Advance(1);CHECK(RemoteSent.count==1);
 // The probe's answer is the remote link's: support Yes, and the switch link's counters and state are untouched.
 NSDictionary *switchBefore=TIOMediaSwitchStatus();
 CHECK(TIOMediaConsume(RemoteReplyEvent(Device,p,TMR_OK,0xff,TMR_RC_FOUND|TMR_RC_LIST,0x1f)));Drain();
 CHECK([TIOMediaRemoteState()[@"support"] isEqual:@(TIOMediaRemoteYes)]&&[TIOMediaRemoteState()[@"supported"] isEqual:@0x1f]);
 CHECK([TIOMediaSwitchStatus() isEqual:switchBefore]);
 // 2. A lens key: one op 3 Next with origin lens; its OK reply is posted (TIOMediaRemoteDidAnswerNotification) with the outcome.
 Answers=0;CHECK(TIOMediaRemoteSend(TMQ_RC_NEXT,TMQ_FROM_LENS));CHECK(RemoteSent.count==2);TMQCommand c=RemoteAt(1);CHECK(c.command==TMQ_RC_NEXT&&c.origin==TMQ_FROM_LENS);
 CHECK(!TIOMediaRemoteSend(TMQ_RC_PREVIOUS,TMQ_FROM_LENS)&&RemoteSent.count==2);   // one at a time
 CHECK(TIOMediaConsume(RemoteReplyEvent(Device,c,TMR_OK,0,TMR_RC_FOUND|TMR_RC_LIST,0x1f)));Drain();
 CHECK(Answers==1&&[TIOMediaRemoteState()[@"last"][@"outcome"] isEqual:@(TIOMediaRemoteOK)]&&![TIOMediaRemoteState()[@"busy"] boolValue]);
 // 3. Not held back in the background (the switch query is); a firmware stage holds it back.
 Away=YES;CHECK(TIOMediaRemoteSend(TMQ_RC_PAUSE,TMQ_FROM_LENS));c=RemoteAt(2);CHECK(TIOMediaConsume(RemoteReplyEvent(Device,c,TMR_OK,0,TMR_RC_FOUND|TMR_RC_LIST,0x1f)));Drain();Away=NO;
 OTAStage=3;CHECK(!TIOMediaRemoteSend(TMQ_RC_PLAY,TMQ_FROM_PHONE)&&RemoteSent.count==3);OTAStage=0;
 // 4. The page opening asks again only when the last answer is 30 s old.
 TIOMediaRefresh();Advance(1);CHECK(RemoteSent.count==3);
 Advance(30);TIOMediaRefresh();Advance(1);CHECK(RemoteSent.count==4&&RemoteAt(3).command==TMQ_RC_PROBE);
 // 5. A link drop resets the support: nothing can be sent until the next link's probe is answered; the old link's answer to that
 //    second probe no longer counts.
 TMQCommand second=RemoteAt(3);SetLink(TIOProtocolLinkDown);CHECK([TIOMediaRemoteState()[@"support"] isEqual:@(TIOMediaRemoteUnknown)]);
 CHECK(TIOMediaConsume(RemoteReplyEvent(Device,second,TMR_OK,0xff,TMR_RC_FOUND,0)));Drain();CHECK([TIOMediaRemoteState()[@"support"] isEqual:@(TIOMediaRemoteUnknown)]);
 CHECK(!TIOMediaRemoteSend(TMQ_RC_PLAY,TMQ_FROM_PHONE)&&RemoteSent.count==4);
 // Latched again by a TMN1 record on the new link: one probe at once, a new request id.
 SetLink(TIOProtocolLinkUp);Play(40);Advance(0.1);CHECK(RemoteSent.count==5);p=RemoteAt(4);CHECK(p.command==TMQ_RC_PROBE&&p.request!=second.request);
 // 6. Silent glasses (here: no answer) end as no controls after 6 s, with no answer posted and nothing more sent on their own.
 Answers=0;Advance(6);CHECK([TIOMediaRemoteState()[@"support"] isEqual:@(TIOMediaRemoteNo)]&&Answers==0);Advance(600);CHECK(RemoteSent.count==5);
 //    A key then is not sent, but asks the list again (a probe, never the command), at most once per 10 s: one lost probe
 //    answer does not leave the keys dead until the Music page opens.
 CHECK(!TIOMediaRemoteSend(TMQ_RC_NEXT,TMQ_FROM_LENS)&&RemoteSent.count==6&&RemoteAt(5).command==TMQ_RC_PROBE);
 CHECK(!TIOMediaRemoteSend(TMQ_RC_NEXT,TMQ_FROM_LENS)&&RemoteSent.count==6);Advance(6);   // that probe times out too
 CHECK(!TIOMediaRemoteSend(TMQ_RC_NEXT,TMQ_FROM_LENS)&&RemoteSent.count==6);Advance(9.9);
 CHECK(!TIOMediaRemoteSend(TMQ_RC_NEXT,TMQ_FROM_LENS)&&RemoteSent.count==6);Advance(0.1);
 CHECK(!TIOMediaRemoteSend(TMQ_RC_PREVIOUS,TMQ_FROM_LENS)&&RemoteSent.count==7&&RemoteAt(6).command==TMQ_RC_PROBE);
 CHECK(TIOMediaConsume(RemoteReplyEvent(Device,RemoteAt(6),TMR_OK,0xff,TMR_RC_FOUND|TMR_RC_LIST,0x1f)));Drain();
 CHECK([TIOMediaRemoteState()[@"support"] isEqual:@(TIOMediaRemoteYes)]&&TIOMediaRemoteSend(TMQ_RC_NEXT,TMQ_FROM_LENS)&&RemoteSent.count==8&&RemoteAt(7).command==TMQ_RC_NEXT);
 CHECK(TIOMediaConsume(RemoteReplyEvent(Device,RemoteAt(7),TMR_OK,0,TMR_RC_FOUND|TMR_RC_LIST,0x1f)));Drain();
 // 7. Another peer: a reset, and its own probe once latched.
 SetDevice(@"peer-b");CHECK([TIOMediaRemoteState()[@"support"] isEqual:@(TIOMediaRemoteUnknown)]);Play(41);Advance(0.1);CHECK(RemoteSent.count==9&&RemoteAt(8).command==TMQ_RC_PROBE);
 // Every op 3 record the runtime sent: the probe or Play, Pause, Next, Previous; never a SET in any record.
 for(NSUInteger i=0;i<RemoteSent.count;i++){TMQCommand q=RemoteAt(i);CHECK(q.command==TMQ_RC_PROBE||q.command==TMQ_RC_PLAY||q.command==TMQ_RC_PAUSE||q.command==TMQ_RC_NEXT||q.command==TMQ_RC_PREVIOUS);}
 for(NSData *d in Sent){uint8_t raw[32];TMQCommand q;if(tms_uncarrier(d.bytes,d.length,raw,false)){CHECK(tmq_decode(raw,32,&q)&&q.op!=TMQ_SET);}}
 printf("runtime: TMG23 never probed; one probe per link after the latch (status or record); replies kept from the switch; background allowed, firmware stage not; %lu op 3 records\n",(unsigned long)RemoteSent.count);
}

int main(void){
 @autoreleasepool{
  HarnessStart();
  LinkTests();GoldenTests();
  Timers=[NSMutableArray new];RuntimeTests();
  printf("media-remote: PASS (%u checks)\n",Checks);
 }
 return 0;
}
