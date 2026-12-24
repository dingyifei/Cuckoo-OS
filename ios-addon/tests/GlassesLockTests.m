/* The phone side of the glasses PIN lock (docs/lock-design.md §4, §5): commands go out through the shared codec
 * (lock_codec.c, byte-identical with the firmware), replies are matched to the exact peer, request, client and op, every
 * change reads a fresh token first, nothing is resent, the caps bit gates every send, MOTION_ON refused is handled, and
 * the page model follows the reply. The simulated glasses use the same codec and the firmware's own token session. */
#import "GlassesLock.h"
#import "AppPresence.h"
#import "TIOLanguage.h"
#include "lock_codec.h"
#include "diagnostics.h"
#include <assert.h>
#import "LaterClock.h"

typedef struct {TLKSession session;uint8_t flags,fold,idle,wrong,unacked;uint8_t pin[4];BOOL motionSupported,motionOn,refuseMotion,blocked,mute;uint32_t nonce,delay;unsigned commands;TLKCommand last;TLKReply sent; /* the last answer */ BOOL stays; /* an OK UNLOCK leaves the lock on */ BOOL older; /* firmware without DIAG: no answer to it */ TLKDiag diag;unsigned diagResult; } Glasses;
static NSDictionary *Event(TLKReply r,NSString *peer){
 uint8_t raw[32],wire[74];tlk_reply_encode(raw,&r);tlk_carrier(wire,raw,true);
 return @{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":peer,@"payload":[NSData dataWithBytes:wire length:74]}};
}
/* What the glasses would answer, built with the firmware's session rules (tlk_session) and reply encoder. */
static TLKReply Answer(Glasses *g,NSData *wire,double now){
 uint8_t raw[32];TLKCommand q;assert(wire.length==74&&!memcmp((const uint8_t *)wire.bytes+6,"TLK:",4));
 assert(tlk_uncarrier(wire.bytes,wire.length,raw,false)&&tlk_decode(raw,32,&q));g->commands++;g->last=q;
 if(q.op==TLK_OP_DIAG){   /* reads only: the session is left alone, as in lock_service.c */
  TLKReply d={.request=q.request,.client=q.client,.op=q.op,.result=(uint8_t)(g->blocked?TLK_R_BLOCKED:g->diagResult),.flags=(uint8_t)(g->flags|(g->motionOn?TLK_F_MOTION:0)|(g->motionSupported?TLK_F_MOTION_SUPPORTED:0))};
  tlk_diag_put(&d,&g->diag);return d;
 }
 unsigned r=g->blocked?TLK_R_BLOCKED:tlk_session(&g->session,&q,(uint32_t)(now*1000),++g->nonce);
 if(r==TLK_R_OK)switch(q.op){
  case TLK_OP_UNLOCK:if(!g->stays)g->flags&=~TLK_F_LOCKED;g->wrong=0;g->delay=0;break;
  case TLK_OP_LOCK_NOW:if(g->flags&TLK_F_ENABLED)g->flags|=TLK_F_LOCKED;else r=TLK_R_REFUSED;break;
  case TLK_OP_SET_PIN:g->flags|=TLK_F_ENABLED;memcpy(g->pin,q.pin,4);g->wrong=0;break;
  case TLK_OP_SET_TIME:g->fold=q.fold_min;g->idle=q.idle_min;break;
  case TLK_OP_DISABLE:g->flags&=~(TLK_F_ENABLED|TLK_F_LOCKED);break;
  case TLK_OP_ACK_FAILURES:g->unacked=0;break;
  case TLK_OP_MOTION_ON:if(!g->motionSupported||g->refuseMotion)r=TLK_R_REFUSED;else g->motionOn=YES;break;
 }
 if(g->blocked)g->session.token=0;
 uint8_t flags=g->flags|(g->motionOn?TLK_F_MOTION:0)|(g->motionSupported?TLK_F_MOTION_SUPPORTED:0);
 return (TLKReply){.request=q.request,.client=q.client,.op=q.op,.result=(uint8_t)r,.flags=flags,.token=q.op==TLK_OP_QUERY&&r==TLK_R_OK?g->session.token:0,
  .fold_min=g->fold,.idle_min=g->idle,.wrong=g->wrong,.unacked=g->unacked,.delay_left=g->delay};
}
static uint8_t OpOf(NSData *wire){uint8_t raw[32];TLKCommand q;assert(tlk_uncarrier(wire.bytes,wire.length,raw,false)&&tlk_decode(raw,32,&q));return q.op;}
@interface TIOGlassesLockLink(Send)
- (void)send:(TLKCommand)q done:(void(^)(void))done;
@end
@interface Fixture:NSObject
@property(nonatomic,strong) TIOGlassesLockLink *link;
@property(nonatomic,copy) NSString *peer;
@property(nonatomic) double now;
@property(nonatomic) uint32_t caps;
@property(nonatomic) BOOL allowed;
@property(nonatomic) BOOL muteMotion;   /* MOTION_ON gets no answer and does nothing */
@property(nonatomic,strong) NSMutableArray<NSData *> *wires;
@property(nonatomic) unsigned done;
@end
@implementation Fixture {@public Glasses g;}
- (instancetype)init{
 if((self=[super init])){
  _peer=@"glasses-13";_now=1000;_caps=TD_CAPS_TMG13;_allowed=YES;_wires=[NSMutableArray new];
  g.fold=5;g.idle=5;__weak Fixture *w=self;
  _link=[[TIOGlassesLockLink alloc]initWithPeer:^{return w.peer;} allowed:^BOOL{return w.allowed;} clock:^{return w.now;} caps:^uint32_t{return w.caps;} send:^BOOL(NSData *d){
   Fixture *f=w;[f.wires addObject:d];if(f->g.mute||(f.muteMotion&&OpOf(d)==TLK_OP_MOTION_ON)||(f->g.older&&OpOf(d)==TLK_OP_DIAG))return YES;TLKReply r=f->g.sent=Answer(&f->g,d,f.now);[f.link consume:Event(r,f.peer)];return YES;}];
 }
 return self;
}
- (void(^)(void))cb{__weak Fixture *w=self;return ^{w.done++;};}
@end

static void Codec(void){@autoreleasepool{
 /* The phone's records are the glasses' records: each one the link sends decodes with the shared decoder, with the PIN as BCD. */
 Fixture *f=[Fixture new];[f.link setPin:@"9007" done:f.cb];
 assert(f.done==1&&f.wires.count==2&&f->g.commands==2);
 uint8_t raw[32];TLKCommand q;assert(tlk_uncarrier(f.wires[1].bytes,74,raw,false)&&tlk_decode(raw,32,&q));
 assert(q.op==TLK_OP_SET_PIN&&raw[22]==0x90&&raw[23]==0x07&&q.token&&q.client&&q.request&&!raw[20]&&!raw[21]);
 assert(tlk_uncarrier(f.wires[0].bytes,74,raw,false)&&tlk_decode(raw,32,&q)&&q.op==TLK_OP_QUERY&&!q.token);
 assert(!memcmp(f->g.pin,(uint8_t[]){9,0,0,7},4)&&(f->g.flags&TLK_F_ENABLED)&&f.link.lastResult==TLK_R_OK&&f.link.model.phase==TIOLockPhaseUnlocked);
 /* SET_TIME carries both minutes; 0 and 241 never leave the phone. */
 [f.wires removeAllObjects];[f.link setFold:1 idle:240 done:f.cb];
 assert(tlk_uncarrier(f.wires.lastObject.bytes,74,raw,false)&&tlk_decode(raw,32,&q)&&q.op==TLK_OP_SET_TIME&&q.fold_min==1&&q.idle_min==240);
 assert(f.link.model.foldMin==1&&f.link.model.idleMin==240);
 unsigned n=(unsigned)f.wires.count;[f.link setFold:0 idle:5 done:f.cb];[f.link setFold:5 idle:241 done:f.cb];assert(f.wires.count==n&&f.link.lastResult==TIOLockResultNotSent);
 /* PINs: exactly four ASCII digits. */
 uint8_t pin[4];assert(TIOLockParsePin(@"0000",pin)&&TIOLockParsePin(@"1234",pin)&&pin[0]==1&&pin[3]==4);
 for(NSString *bad in @[@"123",@"12345",@"12a4",@"１２３４",@" 123",@""])assert(!TIOLockParsePin(bad,pin));
 [f.link setPin:@"12a4" done:f.cb];assert(f.wires.count==n&&f.link.lastOp==TLK_OP_SET_PIN&&f.link.lastResult==TIOLockResultNotSent);
}}

static void Exchange(void){@autoreleasepool{
 Fixture *f=[Fixture new];f->g.flags=TLK_F_ENABLED|TLK_F_LOCKED;f->g.unacked=3;f->g.wrong=3;f->g.delay=30;
 /* QUERY: the state and the token; read-only. */
 [f.link query:f.cb];assert(f.done==1&&f.link.known&&f.link.lastOp==TLK_OP_QUERY&&f.link.lastResult==TLK_R_OK&&!f.link.note);
 TIOLockModel m=f.link.model;assert(m.phase==TIOLockPhaseLocked&&m.lockOn&&m.showUnlock&&!m.showLockNow&&m.wrong==3&&f.link.state.delay_left==30);
 /* Within the token's life the change uses it directly (one command), and the token is spent. */
 f.now+=50;[f.link unlock:f.cb];assert(f.wires.count==2&&f->g.last.op==TLK_OP_UNLOCK&&f.link.lastResult==TLK_R_OK&&f.link.model.phase==TIOLockPhaseUnlocked&&f.link.model.wrong==3);
 /* The next change reads a fresh token first: QUERY then the command. */
 [f.link acknowledgeFailuresShown:3 done:f.cb];assert(f.wires.count==4&&f->g.last.op==TLK_OP_ACK_FAILURES&&f.link.model.wrong==0);
 /* A token older than the phone's use window is not used: the phone reads again. */
 [f.link query:f.cb];f.now+=TIOLockTokenUseSeconds;unsigned before=(unsigned)f.wires.count;[f.link lockNow:f.cb];
 assert(f.wires.count==before+2&&f->g.last.op==TLK_OP_LOCK_NOW&&f.link.model.phase==TIOLockPhaseLocked&&f.link.model.showUnlock);
 /* DISABLE turns the lock off from any state. */
 [f.link disable:f.cb];assert(f.link.model.phase==TIOLockPhaseOff&&!f.link.model.lockOn&&!f.link.model.showUnlock&&!f.link.model.showLockNow);
 /* A refused or expired change is reported and never resent. */
 before=(unsigned)f.wires.count;[f.link lockNow:f.cb];assert(f.wires.count==before+2&&f.link.lastResult==TLK_R_REFUSED&&[f.link.note isEqual:TIOText(@"lock.note.refused")]);
 f->g.blocked=YES;before=(unsigned)f.wires.count;[f.link unlock:f.cb];assert(f.wires.count==before+1&&f.link.lastOp==TLK_OP_QUERY&&f.link.lastResult==TLK_R_BLOCKED&&[f.link.note isEqual:TIOText(@"lock.note.blocked")]);
 f->g.blocked=NO;
 /* The phone stops using a token before the glasses stop taking it. */
 assert(TIOLockTokenUseSeconds*1000<TLK_TOKEN_MS);
 /* The glasses could not write, could not make a token, or call the command wrong: said, in words. */
 const struct {uint8_t result;const char *note;} says[]={{TLK_R_STORAGE,"lock.note.storage"},{TLK_R_UNAVAILABLE,"lock.note.unavailable"},{TLK_R_INVALID,"lock.note.invalid"}};
 for(unsigned i=0;i<sizeof says/sizeof *says;i++){
  f->g.mute=YES;[f.link query:nil];TLKReply no=Answer(&f->g,f.wires.lastObject,f.now);no.result=says[i].result;no.token=0;[f.link consume:Event(no,f.peer)];f->g.mute=NO;
  assert(f.link.lastResult==says[i].result&&[f.link.note isEqual:TIOText(@(says[i].note))]&&![f.link.note isEqual:@(says[i].note)]);
 }
 /* The glasses spent the token (refused session): SESSION, no retry. */
 [f.link query:f.cb];f->g.session.token^=1;before=(unsigned)f.wires.count;[f.link unlock:f.cb];assert(f.wires.count==before+1&&f.link.lastResult==TLK_R_SESSION&&[f.link.note isEqual:TIOText(@"lock.note.session")]);
 for(NSString *key in @[@"lock.note.refused",@"lock.note.blocked",@"lock.note.session",@"lock.note.motionRefused",@"lock.note.noReply",@"lock.note.unsupported",@"lock.note.connect"])assert(![TIOText(key) isEqual:key]);
}}

/* No answer: the command is given up when the reply time is over, not before and not later. */
static void WaitForTimeout(Fixture *f){Pass(TIOLockReplySeconds-.01);assert(f.link.busy);Pass(.01);assert(!f.link.busy);}
static void Matching(void){@autoreleasepool{
 Fixture *f=[Fixture new];f->g.mute=YES;f->g.flags=TLK_F_ENABLED;
 [f.link query:f.cb];assert(f.link.busy&&f.wires.count==1);
 TLKReply r=Answer(&f->g,f.wires[0],f.now);
 assert(TIOGlassesLockIsReply(Event(r,f.peer)));
 /* Another peer, request, client or op is owned (it is a TKA: record) but changes nothing. */
 assert([f.link consume:Event(r,@"other")]&&f.link.busy);
 TLKReply x=r;x.request++;assert([f.link consume:Event(x,f.peer)]&&f.link.busy);
 x=r;x.client++;assert([f.link consume:Event(x,f.peer)]&&f.link.busy);
 x=r;x.op=TLK_OP_UNLOCK;x.token=0;assert([f.link consume:Event(x,f.peer)]&&f.link.busy);
 /* A successful QUERY without a token is not a state. */
 x=r;x.token=0;assert([f.link consume:Event(x,f.peer)]&&!f.link.busy&&!f.link.known&&f.link.lastResult==TIOLockResultNoReply);
 [f.link query:f.cb];r=Answer(&f->g,f.wires.lastObject,f.now);
 /* A late reply (at or after the reply window) cancels instead of counting. */
 f.now+=TIOLockReplySeconds;assert([f.link consume:Event(r,f.peer)]&&!f.link.busy&&!f.link.known);
 [f.link query:f.cb];r=Answer(&f->g,f.wires.lastObject,f.now);assert([f.link consume:Event(r,f.peer)]&&f.link.known);
 /* Not TKA: records: other families, other businesses, junk. */
 assert(!TIOGlassesLockIsReply(@{})&&![f.link consume:@{}]);
 NSMutableDictionary *e=[Event(r,f.peer) mutableCopy];NSMutableDictionary *msg=[e[@"message"] mutableCopy];msg[@"businessId"]=@14;e[@"message"]=msg;assert(!TIOGlassesLockIsReply(e));
 msg[@"businessId"]=@15;msg[@"deviceId"]=@"";e[@"message"]=msg;assert(!TIOGlassesLockIsReply(e));
 uint8_t raw[32],wire[74];tlk_reply_encode(raw,&r);tlk_carrier(wire,raw,true);memcpy(wire+6,"TLA:",4);msg[@"deviceId"]=f.peer;msg[@"payload"]=[NSData dataWithBytes:wire length:74];e[@"message"]=msg;assert(!TIOGlassesLockIsReply(e));
 tlk_carrier(wire,raw,false);msg[@"payload"]=[NSData dataWithBytes:wire length:74];e[@"message"]=msg;assert(!TIOGlassesLockIsReply(e)); /* a TLK: command echoed back */
 /* The peer changes: the old state is not shown for the new glasses. */
 f.peer=@"glasses-other";assert(!f.link.known&&f.link.model.phase==TIOLockPhaseUnknown);
 /* No reply at all: the command ends as unknown after the window, and nothing is resent.
 * The timers of the requests before it, answered .3 s and more ago, don't end it early. */
 f.peer=@"glasses-13";Pass(.3);[f.link query:f.cb];unsigned count=(unsigned)f.wires.count;
 WaitForTimeout(f);
 assert(!f.link.busy&&f.link.lastResult==TIOLockResultNoReply&&f.wires.count==count&&[f.link.note isEqual:TIOText(@"lock.note.noReply")]);
 /* Background or an update running: nothing leaves the phone. */
 f->g.mute=NO;f.allowed=NO;[f.link query:f.cb];assert(f.wires.count==count&&f.link.lastResult==TIOLockResultNotSent&&[f.link.note isEqual:TIOText(@"lock.note.connect")]);
 /* Cancel while waiting: a reply that arrives later does nothing. */
 f.allowed=YES;f->g.mute=YES;[f.link query:f.cb];r=Answer(&f->g,f.wires.lastObject,f.now);[f.link cancel];assert(!f.link.busy);assert([f.link consume:Event(r,f.peer)]&&f.link.lastResult==TIOLockResultNoReply);
}}

static void Caps(void){@autoreleasepool{
 /* Only glasses that report TD_CAP_PIN_LOCK (bit 11) are ever sent a TLK: record. */
 assert(TD_CAP_PIN_LOCK==(1u<<11)&&TD_CAPS_TMG13==(TD_CAPS_TMG9|TD_CAP_PIN_LOCK));
 assert(TIOLockCapsSupported(TD_CAPS_TMG13)&&TIOLockCapsSupported(TD_CAP_PIN_LOCK));
 for(NSNumber *old in @[@0,@(TD_CAPS_TMG6),@(TD_CAPS_TMG8),@(TD_CAPS_TMG9)])assert(!TIOLockCapsSupported(old.unsignedIntValue));
 Fixture *f=[Fixture new];f.caps=TD_CAPS_TMG9;
 assert(!f.link.supported);[f.link query:f.cb];[f.link unlock:f.cb];[f.link setPin:@"1234" done:f.cb];[f.link motionOn:f.cb];
 assert(f.done==4&&!f.wires.count&&f.link.lastResult==TIOLockResultNotSent&&[f.link.note isEqual:TIOText(@"lock.note.unsupported")]);
 /* Glasses that only gave no answer are never said to lack the lock. */
 {Fixture *m=[Fixture new];m.caps=0;m->g.mute=YES;[m.link query:nil];[m.link cancel];TLKCommand q={.op=TLK_OP_UNLOCK,.request=1,.client=1};[(id)m.link send:q done:m.cb];
  assert(m.done==1&&m.wires.count==1&&[m.link.note isEqual:TIOText(@"lock.note.noReply")]);}
 f.caps=TD_CAPS_TMG13;f.peer=@"";assert(!f.link.supported); /* no connected glasses */
 f.peer=@"glasses-13";assert(f.link.supported);[f.link query:f.cb];assert(f.wires.count==1&&f.link.known);
 /* No memory (seen nil): the caps bit goes away (another firmware, a stale sample): the state stays readable, nothing more is sent. */
 f.caps=0;[f.link lockNow:f.cb];assert(f.wires.count==1&&f.link.lastResult==TIOLockResultNotSent);
}}

static void CapsWhileLocked(void){@autoreleasepool{
 /* The glasses refuse the diagnostics status read while locked, so the caps sample goes stale (300 s) or
  * is never answered exactly when Unlock is needed. Caps sample stale or refused while locked: row shown, Unlock works. */
 NSString *suite=@"io.turboio.test.lock.seen";NSUserDefaults *d=[[NSUserDefaults alloc]initWithSuiteName:suite];[d removePersistentDomainForName:suite];
 Fixture *f=[Fixture new];f.link.seen=d;f->g.flags=TLK_F_ENABLED;
 /* Never seen and no sample: only a QUERY may go out (FirstContactLocked); a fresh sample without the bit sends nothing. */
 f.caps=TD_CAPS_TMG9;assert(f.link.connected&&!f.link.supported&&!f.link.undecided);[f.link query:f.cb];assert(!f.wires.count);
 /* Seen once with the caps bit, then locked: the sample is stale (0) and every status read refused. */
 f.caps=TD_CAPS_TMG13;assert(f.link.supported);f.caps=0;f->g.flags=TLK_F_ENABLED|TLK_F_LOCKED;
 assert(f.link.supported);   /* the hub row's TIOGlassesLockHubVisible */
 [f.link query:f.cb];assert(f.link.known&&f.link.model.showUnlock&&f.link.model.phase==TIOLockPhaseLocked);
 [f.link unlock:f.cb];assert(f->g.last.op==TLK_OP_UNLOCK&&f.link.lastResult==TLK_R_OK&&f.link.model.phase==TIOLockPhaseUnlocked);
 /* Remembered across app launches (a new link, same defaults), per glasses. */
 Fixture *g2=[Fixture new];g2.link.seen=d;g2.caps=0;assert(g2.link.supported);g2.peer=@"glasses-other";assert(!g2.link.supported);
 /* A TLK: answer also marks them (glasses that answered before this release kept the memory). */
 Fixture *g3=[Fixture new];g3.peer=@"glasses-answered";g3.link.seen=d;[g3.link query:g3.cb];g3.caps=0;assert(g3.link.supported);
 /* A fresh sample without the bit (reflashed to firmware without the lock) forgets them. */
 f.caps=TD_CAPS_TMG9;assert(!f.link.supported);f.caps=0;assert(!f.link.supported);
 unsigned n=(unsigned)f.wires.count;[f.link unlock:f.cb];assert(f.wires.count==n&&[f.link.note isEqual:TIOText(@"lock.note.unsupported")]);
 f.peer=@"";assert(!f.link.connected&&!f.link.supported);
 [d removePersistentDomainForName:suite];
}}

static void FirstContactLocked(void){@autoreleasepool{
 /* The phone build has never seen these glasses unlocked (installed while they were locked), so there
  * is no caps sample (the status read is refused while locked) and nothing remembered. The QUERY goes out; its reply
  * proves the lock, the page shows Unlock, Unlock works, and the glasses are remembered. */
 NSString *suite=@"io.turboio.test.lock.first";NSUserDefaults *d=[[NSUserDefaults alloc]initWithSuiteName:suite];[d removePersistentDomainForName:suite];
 Fixture *f=[Fixture new];f.link.seen=d;f.caps=0;f->g.flags=TLK_F_ENABLED|TLK_F_LOCKED;
 assert(f.link.connected&&!f.link.supported&&f.link.undecided);   /* hub row and page: possibly locked, not "Not available" */
 [f.link query:f.cb];assert(f.wires.count==1&&f->g.last.op==TLK_OP_QUERY&&f.link.known&&f.link.model.showUnlock&&f.link.model.phase==TIOLockPhaseLocked);
 assert(f.link.supported&&[[d arrayForKey:@"lockPeers"]containsObject:@"glasses-13"]);
 [f.link unlock:f.cb];assert(f->g.last.op==TLK_OP_UNLOCK&&f.link.lastResult==TLK_R_OK&&f.link.model.phase==TIOLockPhaseUnlocked);
 /* Unlock straight from the hub's first contact (no page visit first): QUERY, then UNLOCK with its token. */
 Fixture *h=[Fixture new];h.peer=@"glasses-first-unlock";h.link.seen=d;h.caps=0;h->g.flags=TLK_F_ENABLED|TLK_F_LOCKED;
 [h.link unlock:h.cb];assert(h.wires.count==2&&h->g.last.op==TLK_OP_UNLOCK&&h.link.lastResult==TLK_R_OK&&h.link.model.phase==TIOLockPhaseUnlocked);
 /* Glasses that never answer (stock): one QUERY, nothing else. */
 Fixture *g=[Fixture new];g.peer=@"glasses-stock";g.link.seen=d;g.caps=0;g->g.mute=YES;
 assert(g.link.undecided);[g.link unlock:g.cb];assert(g.wires.count==1&&g->g.commands==0);
 assert(!memcmp((const uint8_t *)g.wires[0].bytes+6,"TLK:",4));uint8_t raw[32];TLKCommand q;assert(tlk_uncarrier(g.wires[0].bytes,74,raw,false)&&tlk_decode(raw,32,&q)&&q.op==TLK_OP_QUERY);
 WaitForTimeout(g);
 assert(!g.link.busy&&g.link.lastResult==TIOLockResultNoReply&&!g.link.undecided&&!g.link.supported&&g.wires.count==1);
 [g.link lockNow:g.cb];[g.link motionOn:g.cb];assert(g.wires.count==1&&[g.link.note isEqual:TIOText(@"lock.note.noReply")]);
 /* Nothing connected: connect them, never "did not answer". */
 {NSString *was=g.peer;g.peer=@"";assert(!g.link.supported&&!g.link.undecided);[g.link lockNow:g.cb];assert([g.link.note isEqual:TIOText(@"lock.note.connect")]);
  [g.link query:g.cb];[g.link motionOn:g.cb];assert(g.wires.count==1&&[g.link.note isEqual:TIOText(@"lock.note.connect")]);g.peer=was;}
 /* Silent before, and now nothing may go out: the reason is that, an update that was started by its own name. */
 {g.allowed=NO;[g.link lockNow:g.cb];assert(g.wires.count==1&&[g.link.note isEqual:TIOText(@"lock.note.connect")]);
  g.link.updateStarted=^BOOL{return YES;};[g.link lockNow:g.cb];assert([g.link.note isEqual:TIOText(@"lock.note.updateStarted")]);
  [g.link motionOn:g.cb];assert(g.wires.count==1&&[g.link.note isEqual:TIOText(@"lock.note.updateStarted")]);g.link.updateStarted=nil;g.allowed=YES;}
 /* A later visit asks once more (the first QUERY may have been lost); an answer then settles it. */
 g->g.mute=NO;g->g.flags=TLK_F_ENABLED;[g.link query:g.cb];assert(g.wires.count==2&&g.link.known&&g.link.supported&&g.link.model.phase==TIOLockPhaseUnlocked);
 /* Other glasses are still undecided; a fresh sample without the bit ends it with nothing sent. */
 g.peer=@"glasses-other-2";assert(g.link.undecided);g.caps=TD_CAPS_TMG9;assert(!g.link.undecided&&!g.link.supported);
 [d removePersistentDomainForName:suite];
}}

/* The glasses' answer to the last command, given late (the fixture was muted when it was sent). */
static void Late(Fixture *f){f->g.mute=NO;TLKReply r=Answer(&f->g,f.wires.lastObject,f.now);[f.link consume:Event(r,f.peer)];}
static void Page(void){@autoreleasepool{
 /* One missed answer is not old firmware. Glasses this phone has never seen, no status sample, the question is lost. */
 Fixture *f=[Fixture new];f.caps=0;f->g.mute=YES;f->g.flags=TLK_F_ENABLED|TLK_F_LOCKED;
 assert(f.link.page==TIOLockPageCard);[f.link query:f.cb];assert(f.link.busy&&f.link.page==TIOLockPageCard);
 WaitForTimeout(f);assert(f.wires.count==1&&f.link.page==TIOLockPageNoAnswer);
 /* Try again: the card while it reads; the answer then shows the lock. */
 [f.link query:f.cb];assert(f.link.busy&&f.link.page==TIOLockPageCard);Late(f);
 assert(f.link.known&&f.link.page==TIOLockPageCard&&f.link.model.showUnlock);
 f.peer=@"";assert(f.link.page==TIOLockPageNotConnected);
 /* Glasses whose status says that they have no lock: Needs newer firmware, also once that sample is stale and the next
  * question goes unanswered. A status with the lock ends it. */
 Fixture *old=[Fixture new];old.caps=TD_CAPS_TMG9;assert(old.link.page==TIOLockPageNeedsFirmware);
 old.caps=0;old->g.mute=YES;[old.link query:old.cb];WaitForTimeout(old);assert(old.wires.count==1&&old.link.page==TIOLockPageNeedsFirmware);
 [old.link lockNow:old.cb];assert(old.wires.count==1&&[old.link.note isEqual:TIOText(@"lock.note.unsupported")]);
 old.peer=@"glasses-other";assert(old.link.page==TIOLockPageCard);old.peer=@"glasses-13";
 old.caps=TD_CAPS_TMG13;assert(old.link.page==TIOLockPageCard);
}}
static void UpdateStarted(void){@autoreleasepool{
 /* A flash is marked as started (the gate stays there until RayNeo is opened again): nothing is sent, the note says what to
  * do, and the state read before the update is not shown any more. */
 Fixture *f=[Fixture new];__block BOOL started=NO;f.link.updateStarted=^BOOL{return started;};f->g.flags=TLK_F_ENABLED;
 [f.link query:f.cb];assert(f.wires.count==1&&f.link.known&&f.link.model.showLockNow);
 f.allowed=NO;[f.link query:f.cb];assert(f.wires.count==1&&f.link.known&&[f.link.note isEqual:TIOText(@"lock.note.connect")]);   /* only authorized, or in the background */
 started=YES;assert(f.link.updating&&!f.link.known&&!f.link.model.showLockNow&&f.link.page==TIOLockPageCard);
 unsigned n=f.done;[f.link query:f.cb];[f.link unlock:f.cb];[f.link setPin:@"1234" done:f.cb];[f.link motionOn:f.cb];
 assert(f.done==n+4&&f.wires.count==1&&f.link.lastResult==TIOLockResultNotSent&&[f.link.note isEqual:TIOText(@"lock.note.updateStarted")]);
 /* Also for glasses without the lock before the update: never "Needs newer firmware" right after it. */
 f.caps=TD_CAPS_TMG9;assert(f.link.page==TIOLockPageCard);f.caps=0;assert(f.link.page==TIOLockPageCard);
 f.peer=@"";assert(f.link.page==TIOLockPageNotConnected);[f.link query:f.cb];assert([f.link.note isEqual:TIOText(@"lock.note.connect")]);
 /* RayNeo opened again: a new link, the gate at 0. */
 Fixture *g=[Fixture new];g->g.flags=TLK_F_ENABLED|TLK_F_LOCKED;g.link.updateStarted=^BOOL{return NO;};
 [g.link unlock:g.cb];assert(g.wires.count==2&&g.link.lastResult==TLK_R_OK&&g.link.model.phase==TIOLockPhaseUnlocked);
}}
static void IdleLine(void){
 TLKReply r={.op=TLK_OP_QUERY,.flags=TLK_F_ENABLED,.fold_min=5,.idle_min=5};TIOLockModel m=TIOLockModelFromReply(&r);
 assert([TIOLockIdleDetailId(m,NO) isEqual:@"lock.idle.worn"]&&[TIOLockIdleDetailId(m,YES) isEqual:@"lock.idle.noMotion"]);
 r.flags|=TLK_F_MOTION_SUPPORTED;m=TIOLockModelFromReply(&r);assert(!TIOLockIdleDetailId(m,NO)&&!TIOLockIdleDetailId(m,YES));
}

static void Motion(void){@autoreleasepool{
 /* Glasses without the motion hook (milestone 2): a fresh QUERY, then refused on the phone; MOTION_ON is never sent. */
 Fixture *f=[Fixture new];f->g.flags=TLK_F_ENABLED;
 [f.link motionOn:f.cb];assert(f.done==1&&f.wires.count==1&&f->g.last.op==TLK_OP_QUERY&&f.link.lastOp==TLK_OP_MOTION_ON&&f.link.lastResult==TLK_R_REFUSED);
 assert([f.link.note isEqual:TIOText(@"lock.note.motionRefused")]&&!f.link.model.motionSupported&&!f.link.model.motionOn&&f.link.model.phase==TIOLockPhaseUnlocked);
 /* The token of that QUERY is not left for anything else. */
 [f.link lockNow:f.cb];assert(f.wires.count==3);
 /* Glasses that report support but refuse (lock off, or a firmware that says no): the reply is refused, handled, not resent. */
 f->g.motionSupported=YES;f->g.refuseMotion=YES;unsigned n=(unsigned)f.wires.count;
 [f.link motionOn:f.cb];assert(f.wires.count==n+2&&f->g.last.op==TLK_OP_MOTION_ON&&f.link.lastResult==TLK_R_REFUSED&&[f.link.note isEqual:TIOText(@"lock.note.motionRefused")]&&!f.link.model.motionOn);
 f->g.refuseMotion=NO;[f.link motionOn:f.cb];assert(f.link.lastResult==TLK_R_OK&&f.link.model.motionOn&&f.link.model.motionSupported);

 /* The phone's switch and its early-drop counter. */
 NSString *suite=@"turboio.test.lock-motion";NSUserDefaults *d=[[NSUserDefaults alloc]initWithSuiteName:suite];[d removePersistentDomainForName:suite];
 __block double now=100;TIOLockMotion *mo=[[TIOLockMotion alloc]initWithDefaults:d clock:^{return now;}];
 assert(!mo.wanted&&!mo.earlyDrops&&!mo.offAfterDrops);
 mo.wanted=YES;[mo linkDropped];assert(mo.earlyDrops==0); /* no MOTION_ON accepted yet: a drop does not count */
 [mo motionAccepted];now+=10;[mo linkDropped];assert(mo.earlyDrops==1&&mo.wanted);
 [mo motionAccepted];now+=TIOLockEarlyDropSeconds;[mo linkDropped];assert(mo.earlyDrops==0&&mo.wanted); /* a link that lasted 60 s starts over */
 [mo motionAccepted];now+=59;[mo linkDropped];[mo motionAccepted];now+=1;[mo linkDropped];assert(!mo.wanted&&mo.offAfterDrops&&mo.earlyDrops==0);
 mo.wanted=YES;assert(mo.wanted&&!mo.offAfterDrops&&!mo.earlyDrops);
 [mo motionAccepted];now+=5;[mo linkDropped];[mo motionAccepted];now+=TIOLockEarlyDropSeconds;[mo linkSurvived];assert(mo.earlyDrops==0);
 [mo motionAccepted];now+=1;[mo linkDropped];assert(mo.earlyDrops==1&&mo.wanted);
 mo.wanted=NO;assert(!mo.offAfterDrops&&!mo.earlyDrops);
 /* Stored on the phone, in its own suite: a second reader sees the same switch. */
 mo.wanted=YES;assert([[TIOLockMotion alloc]initWithDefaults:d clock:^{return now;}].wanted);
 [d removePersistentDomainForName:suite];
}}

static void Model(void){@autoreleasepool{
 TIOLockModel m=TIOLockModelFromReply(NULL);assert(m.phase==TIOLockPhaseUnknown&&!m.lockOn&&!m.showUnlock&&!m.showLockNow&&!TIOLockPhaseTextId(m.phase));
 /* The four preview fixtures: off, unlocked, locked, locked with wrong tries. */
 TLKReply r={.op=TLK_OP_QUERY,.fold_min=5,.idle_min=5};m=TIOLockModelFromReply(&r);
 assert(m.phase==TIOLockPhaseOff&&!m.lockOn&&!m.showUnlock&&!m.showLockNow&&!m.wrong&&m.foldMin==5&&m.idleMin==5&&[TIOLockPhaseTextId(m.phase) isEqual:@"lock.state.off"]);
 r.flags=TLK_F_ENABLED;r.fold_min=10;r.idle_min=30;m=TIOLockModelFromReply(&r);
 assert(m.phase==TIOLockPhaseUnlocked&&m.lockOn&&!m.showUnlock&&m.showLockNow&&m.foldMin==10&&m.idleMin==30&&[TIOLockPhaseTextId(m.phase) isEqual:@"lock.state.unlocked"]);
 r.flags=TLK_F_ENABLED|TLK_F_LOCKED;m=TIOLockModelFromReply(&r);assert(m.phase==TIOLockPhaseLocked&&m.showUnlock&&!m.showLockNow&&!m.wrong&&[TIOLockPhaseTextId(m.phase) isEqual:@"lock.state.locked"]);
 r.wrong=4;r.unacked=4;m=TIOLockModelFromReply(&r);assert(m.wrong==4&&m.phase==TIOLockPhaseLocked);
 /* Unlocked after wrong tries: the warning stays until it is dismissed on the phone, whatever the knob counter says. */
 r.flags=TLK_F_ENABLED;r.wrong=0;m=TIOLockModelFromReply(&r);assert(m.wrong==4&&m.phase==TIOLockPhaseUnlocked);
 /* Damaged record: fail closed, the phone can unlock and set a new PIN. */
 r=(TLKReply){.op=TLK_OP_QUERY,.flags=TLK_F_LOCKED|TLK_F_DAMAGED,.fold_min=5,.idle_min=5};m=TIOLockModelFromReply(&r);assert(m.damaged&&m.phase==TIOLockPhaseLocked&&m.showUnlock&&!m.lockOn);
 /* Out-of-range minutes from a bad record show the defaults. */
 r.fold_min=0;r.idle_min=241;m=TIOLockModelFromReply(&r);assert(m.foldMin==5&&m.idleMin==5);
 r.flags=TLK_F_ENABLED|TLK_F_MOTION|TLK_F_MOTION_SUPPORTED;m=TIOLockModelFromReply(&r);assert(m.motionOn&&m.motionSupported);
 for(NSString *key in @[@"lock.state.off",@"lock.state.unlocked",@"lock.state.locked",@"hub.row.glassesLock"]){
  TIOSetUILanguageOverride(@"en");NSString *en=TIOText(key);TIOSetUILanguageOverride(@"zh");NSString *zh=TIOText(key);
  assert(![en isEqual:key]&&![zh isEqual:key]&&![en isEqual:zh]);
 }
 TIOSetUILanguageOverride(@"auto");
}}

/* The app's lifecycle as UIKit posts it (UIApplicationState 0 active, 1 inactive, 2 background); the link's gate follows
 * the state the way GlassesLockUI.m sets it (TIOAppPresenceAllows). */
static void Life(Fixture *f,NSNotificationCenter *c,NSInteger state,NSString *name){f.allowed=TIOAppPresenceAllows(state);[c postNotificationName:name object:nil];}
/* An interruption is not a stop (AppPresence.h), wired as GlassesLockUI.m wires it: the link's presence cancels on a real
 * background, and the page's reads the state again when the app is active after one. */
static void Presence(void){@autoreleasepool{
 NSNotificationCenter *c=[NSNotificationCenter new];Fixture *f=[Fixture new];f->g.flags=TLK_F_ENABLED|TLK_F_LOCKED;__block unsigned back=0;
 TIOAppPresence *link=[[TIOAppPresence alloc]initWithCenter:c left:^{[f.link cancel];} back:nil];
 TIOAppPresence *page=[[TIOAppPresence alloc]initWithCenter:c left:nil back:^{back++;[f.link query:f.cb];}];
 /* Control Center, a banner, a call or a permission alert: the read under way finishes, and a change still goes out. */
 f->g.mute=YES;[f.link query:f.cb];assert(f.link.busy&&f.wires.count==1);
 Life(f,c,1,@"UIApplicationWillResignActiveNotification");assert(f.link.busy&&f.done==0&&!link.away);
 Late(f);assert(!f.link.busy&&f.done==1&&f.link.known&&f.link.lastResult==TLK_R_OK&&f.link.model.phase==TIOLockPhaseLocked);
 [f.link unlock:f.cb];assert(f.done==2&&f.wires.count==2&&f->g.last.op==TLK_OP_UNLOCK&&f.link.model.phase==TIOLockPhaseUnlocked);
 Life(f,c,0,@"UIApplicationDidBecomeActiveNotification");assert(!back&&f.wires.count==2);
 /* A real background: the request ends at once, a late reply is dropped, nothing is sent from the background. */
 f->g.mute=YES;[f.link query:f.cb];assert(f.link.busy&&f.wires.count==3);
 Life(f,c,1,@"UIApplicationWillResignActiveNotification");assert(f.link.busy);
 Life(f,c,2,@"UIApplicationDidEnterBackgroundNotification");assert(link.away&&!f.link.busy&&f.done==3&&f.link.lastResult==TIOLockResultNoReply);
 f->g.flags|=TLK_F_LOCKED;   /* meanwhile the glasses lock themselves (folded); the dropped reply does not say so */
 Late(f);assert(!f.link.busy&&f.wires.count==3&&f.link.model.phase==TIOLockPhaseUnlocked);
 [f.link query:f.cb];assert(f.done==4&&f.wires.count==3);
 /* Active again after the background: the page reads the state again by itself, once, and sees the lock. */
 Life(f,c,1,@"UIApplicationWillEnterForegroundNotification");assert(!back);
 Life(f,c,0,@"UIApplicationDidBecomeActiveNotification");assert(back==1&&!page.away&&f.done==5&&f.wires.count==4&&f.link.model.phase==TIOLockPhaseLocked);
 Life(f,c,1,@"UIApplicationWillResignActiveNotification");Life(f,c,0,@"UIApplicationDidBecomeActiveNotification");assert(back==1&&f.wires.count==4);
}}
/* `unlocked` runs once per accepted UNLOCK, after done, and for nothing else. */
static void Unlocked(void){@autoreleasepool{
 Fixture *f=[Fixture new];f->g.flags=TLK_F_ENABLED|TLK_F_LOCKED;__block unsigned n=0;__block BOOL doneFirst=NO;__weak Fixture *w=f;
 f.link.unlocked=^{n++;doneFirst=w.done>0&&!w.link.busy;};
 [f.link query:nil];assert(n==0);
 f->g.blocked=YES;[f.link unlock:f.cb];assert(n==0);f->g.blocked=NO;f.done=0;
 f->g.session.token^=1;[f.link query:nil];f->g.session.token^=1;[f.link unlock:f.cb];assert(f.link.lastResult==TLK_R_SESSION&&n==0);f.done=0;
 [f.link unlock:f.cb];assert(f.link.lastResult==TLK_R_OK&&n==1&&doneFirst);
 [f.link lockNow:nil];[f.link setFold:5 idle:5 done:nil];[f.link setPin:@"1234" done:nil];[f.link acknowledgeFailuresShown:0 done:nil];[f.link disable:nil];assert(n==1);
 f->g.flags=TLK_F_ENABLED|TLK_F_LOCKED;[f.link query:nil];f->g.mute=YES;[f.link unlock:nil];[f.link cancel];assert(n==1);
 /* The glasses' answer to one unlock arriving twice counts once. */
 f->g.mute=NO;f->g.flags=TLK_F_ENABLED|TLK_F_LOCKED;[f.link query:nil];[f.link unlock:nil];assert(n==2);
 TLKReply twice=f->g.sent;assert(twice.op==TLK_OP_UNLOCK&&twice.result==TLK_R_OK);[f.link consume:Event(twice,f.peer)];assert(n==2);
 /* OK, but still locked: not an unlock. */
 f->g.stays=YES;f->g.flags=TLK_F_ENABLED|TLK_F_LOCKED;[f.link query:nil];[f.link unlock:nil];assert(f.link.lastResult==TLK_R_OK&&n==2);
}}
/* With the app in the background (allowed NO) only QUERY and MOTION_ON go out, and only while quiet says so;
 * every other command keeps the foreground rule. Leaving the foreground keeps such a request; it ends the others. */
static unsigned Ops(Fixture *f,unsigned op){unsigned n=0;for(NSData *w in f.wires){uint8_t raw[32];TLKCommand q;if(tlk_uncarrier(w.bytes,w.length,raw,false)&&tlk_decode(raw,32,&q)&&q.op==op)n++;}return n;}
static void Background(void){@autoreleasepool{
 Fixture *f=[Fixture new];f->g.flags=TLK_F_ENABLED;f->g.motionSupported=YES;__block BOOL quiet=YES;f.link.quiet=^BOOL{return quiet;};
 f.allowed=NO;
 [f.link query:f.cb];assert(f.wires.count==1&&f.link.lastResult==TLK_R_OK&&f.link.known);
 [f.link motionOn:f.cb];assert(Ops(f,TLK_OP_MOTION_ON)==1&&f.link.lastOp==TLK_OP_MOTION_ON&&f.link.lastResult==TLK_R_OK&&f.link.model.motionOn);
 for(unsigned op=TLK_OP_UNLOCK;op<=TLK_OP_ACK_FAILURES;op++)assert(![f.link allows:op]);
 assert([f.link allows:TLK_OP_QUERY]&&[f.link allows:TLK_OP_MOTION_ON]);
 unsigned n=(unsigned)f.wires.count;f->g.flags|=TLK_F_LOCKED;
 [f.link unlock:f.cb];[f.link lockNow:f.cb];[f.link setPin:@"1234" done:f.cb];[f.link setFold:5 idle:5 done:f.cb];[f.link disable:f.cb];[f.link acknowledgeFailuresShown:0 done:f.cb];
 /* Each reads a token (a QUERY may go), then stops before its command. */
 for(unsigned op=TLK_OP_UNLOCK;op<=TLK_OP_ACK_FAILURES;op++)assert(Ops(f,op)==0);
 assert(f.wires.count==n+6&&Ops(f,TLK_OP_QUERY)==f.wires.count-1);
 /* quiet NO (an update blocks): nothing at all. */
 quiet=NO;n=(unsigned)f.wires.count;[f.link query:f.cb];[f.link motionOn:f.cb];assert(f.wires.count==n&&f.link.lastResult==TIOLockResultNotSent);
 assert(![f.link allows:TLK_OP_QUERY]&&![f.link allows:TLK_OP_MOTION_ON]);
 /* In front again: everything as before. */
 f.allowed=YES;[f.link unlock:f.cb];assert(Ops(f,TLK_OP_UNLOCK)==1&&f.link.lastResult==TLK_R_OK);
 /* leave: a QUERY under way that quiet allows goes on and its reply counts; an UNLOCK under way ends. */
 quiet=YES;f->g.mute=YES;[f.link query:f.cb];assert(f.link.busy);[f.link leave];assert(f.link.busy);
 f.allowed=NO;Late(f);assert(!f.link.busy&&f.link.lastOp==TLK_OP_QUERY&&f.link.lastResult==TLK_R_OK);
 f.allowed=YES;f->g.mute=NO;[f.link query:nil];f->g.mute=YES;[f.link unlock:f.cb];assert(f.link.busy);[f.link leave];assert(!f.link.busy&&f.link.lastResult==TIOLockResultNoReply);
 quiet=NO;f->g.mute=YES;[f.link query:f.cb];assert(f.link.busy);[f.link leave];assert(!f.link.busy);
 /* Without quiet (nil) nothing changes: the old rule. */
 Fixture *o=[Fixture new];o->g.flags=TLK_F_ENABLED;o.allowed=NO;[o.link query:o.cb];[o.link motionOn:o.cb];assert(o.wires.count==0);
 o.allowed=YES;o->g.mute=YES;[o.link query:o.cb];[o.link leave];assert(!o.link.busy);
}}
/* A started update blocks until the glasses have restarted: a link lost while started, no piece since, a version on the new link. */
static void FlashWatch(void){@autoreleasepool{
 TIOLockFlashWatch *w=[TIOLockFlashWatch new];
 assert(![w blocks:@"a" started:NO pieces:0 version:nil]&&![w blocks:nil started:NO pieces:9 version:nil]);
 assert([w blocks:@"a" started:YES pieces:0 version:@"Strix OS 1.0.6.11"]);   /* started, no loss yet: the transfer may run */
 [w linkLost:@"a" started:NO pieces:0];assert([w blocks:@"a" started:YES pieces:0 version:@"Strix OS 1.0.6.11"]);   /* lost before the start */
 [w linkLost:@"a" started:YES pieces:40];
 assert([w blocks:@"a" started:YES pieces:40 version:nil]&&[w blocks:@"a" started:YES pieces:40 version:@""]);   /* back, but no version told yet */
 assert(![w blocks:@"a" started:YES pieces:40 version:@"Strix OS 1.0.6.11"]);   /* restarted */
 assert([w blocks:@"b" started:YES pieces:40 version:@"Strix OS 1.0.6.11"]&&[w blocks:nil started:YES pieces:40 version:@"x"]);   /* other glasses */
 assert([w blocks:@"a" started:YES pieces:41 version:@"Strix OS 1.0.6.11"]);   /* a piece went out since: the transfer went on */
 assert([w blocks:@"a" started:YES pieces:40 version:@"Strix OS 1.0.6.11"]);   /* and that stays until the next loss */
 [w linkLost:@"a" started:YES pieces:41];assert(![w blocks:@"a" started:YES pieces:41 version:@"Strix OS 1.0.6.11"]);
}}
/* TIOLockArming, with the simulated glasses and a clock of its own for the retries. */
@interface ArmFixture:Fixture
@property(nonatomic,strong) TIOLockMotion *motion;
@property(nonatomic,strong) TIOLockArming *arming;
@property(nonatomic,strong) NSMutableArray<NSArray *> *later;   /* [seconds, block] */
@property(nonatomic) BOOL open;
@property(nonatomic,strong) NSUserDefaults *defaults;
@end
@implementation ArmFixture
- (instancetype)init{
 if((self=[super init])){
  NSString *suite=@"turboio.test.lock-arming";_defaults=[[NSUserDefaults alloc]initWithSuiteName:suite];[_defaults removePersistentDomainForName:suite];
  __weak ArmFixture *w=self;_later=[NSMutableArray new];_open=YES;
  _motion=[[TIOLockMotion alloc]initWithDefaults:_defaults clock:^{return w.now;}];_motion.wanted=YES;
  _arming=[[TIOLockArming alloc]initWithLink:self.link motion:_motion peer:^{return w.peer;} open:^BOOL{return w.open;} later:^(double seconds,dispatch_block_t work){[w.later addObject:@[@(seconds),[work copy]]];}];
  g.flags=TLK_F_ENABLED;g.motionSupported=YES;
 }
 return self;
}
- (void)runLater{NSArray *jobs=[_later copy];[_later removeAllObjects];for(NSArray *j in jobs)((dispatch_block_t)j[1])();}
- (void)dealloc{[_defaults removePersistentDomainForName:@"turboio.test.lock-arming"];}
@end
static void Arming(void){@autoreleasepool{
 /* Switch on, lock on, motion supported but off: QUERY, then MOTION_ON with its token; the early-drop rule counts it. */
 ArmFixture *f=[ArmFixture new];[f.arming arm];
 assert(f.wires.count==2&&Ops(f,TLK_OP_QUERY)==1&&Ops(f,TLK_OP_MOTION_ON)==1&&f->g.motionOn&&f.link.lastResult==TLK_R_OK);
 assert(f.later.count==1&&[f.later[0][0] doubleValue]==TIOLockEarlyDropSeconds+1&&f.arming.retries==0);
 f.now+=5;[f.motion linkDropped];assert(f.motion.earlyDrops==1);   /* counted as the page's MOTION_ON is */
 /* Already on: the QUERY alone. */
 [f.later removeAllObjects];[f.arming arm];assert(f.wires.count==3&&Ops(f,TLK_OP_MOTION_ON)==1&&!f.later.count);
 /* Lock off, switch off, or not open: nothing more than the read, or nothing. */
 {ArmFixture *a=[ArmFixture new];a->g.flags=0;[a.arming arm];assert(a.wires.count==1&&!a->g.motionOn);}
 {ArmFixture *a=[ArmFixture new];a.motion.wanted=NO;[a.arming arm];assert(a.wires.count==0);}
 {ArmFixture *a=[ArmFixture new];a.open=NO;[a.arming arm];assert(a.wires.count==0&&!a.later.count);}   /* unknown glasses get nothing */
 {ArmFixture *a=[ArmFixture new];a->g.motionSupported=NO;[a.arming arm];assert(a.wires.count==1&&Ops(a,TLK_OP_MOTION_ON)==0&&!a.later.count);}
 /* The glasses refuse MOTION_ON outright: no retry. */
 {ArmFixture *a=[ArmFixture new];a->g.refuseMotion=YES;[a.arming arm];assert(Ops(a,TLK_OP_MOTION_ON)==1&&a.link.lastResult==TLK_R_REFUSED&&!a.later.count);}
 /* In the background (allowed NO, quiet YES): the same two records. */
 {ArmFixture *a=[ArmFixture new];a.allowed=NO;a.link.quiet=^BOOL{return YES;};[a.arming arm];assert(a.wires.count==2&&a->g.motionOn);}
 /* Blocked: tried again after TIOLockArmRetrySeconds, at most TIOLockArmRetries times; a new trigger starts the count over. */
 {ArmFixture *a=[ArmFixture new];a->g.blocked=YES;[a.arming arm];assert(a.wires.count==1&&a.later.count==1&&[a.later[0][0] doubleValue]==TIOLockArmRetrySeconds);
  for(NSUInteger i=1;i<=TIOLockArmRetries;i++){[a runLater];assert(a.wires.count==1+i);}
  assert(!a.later.count&&a.arming.retries==TIOLockArmRetries);
  a->g.blocked=NO;[a.arming arm];assert(a->g.motionOn&&a.arming.retries==0);}
 /* Nothing sent (an update blocks, quiet NO in the background): tried again, and goes once the block is gone. */
 {ArmFixture *a=[ArmFixture new];__block BOOL quiet=NO;a.allowed=NO;a.link.quiet=^BOOL{return quiet;};[a.arming arm];
  assert(a.wires.count==0&&a.link.lastResult==TIOLockResultNotSent&&a.later.count==1);quiet=YES;[a runLater];assert(a.wires.count==2&&a->g.motionOn);}
 /* Busy (a read under way): tried again later, nothing sent now. */
 {ArmFixture *a=[ArmFixture new];a->g.mute=YES;[a.link query:nil];assert(a.link.busy);[a.arming arm];assert(a.wires.count==1&&a.later.count==1);
  [a.link cancel];a->g.mute=NO;[a runLater];assert(a->g.motionOn);}
 /* No answer to the QUERY in TIOLockReplySeconds: asked again, at most TIOLockArmRetries times, 1 + 3 questions for one trigger. */
 {ArmFixture *a=[ArmFixture new];a->g.mute=YES;[a.arming arm];Pass(TIOLockReplySeconds);
  assert(a.wires.count==1&&a.link.lastResult==TIOLockResultNoReply&&a.later.count==1&&[a.later[0][0] doubleValue]==TIOLockArmRetrySeconds);
  for(NSUInteger i=1;i<=TIOLockArmRetries;i++){[a runLater];Pass(TIOLockReplySeconds);assert(a.wires.count==1+i&&Ops(a,TLK_OP_QUERY)==1+i);}
  assert(!a.later.count&&!a.link.busy);}
 {ArmFixture *a=[ArmFixture new];a->g.mute=YES;[a.arming arm];Pass(TIOLockReplySeconds);a->g.mute=NO;[a runLater];assert(a.wires.count==3&&a->g.motionOn);}
 /* No answer to MOTION_ON alone: the glasses are read again, and it goes out again only if head motion is still off. */
 for(int on=0;on<2;on++){ArmFixture *a=[ArmFixture new];a.muteMotion=YES;[a.arming arm];Pass(TIOLockReplySeconds);
  assert(Ops(a,TLK_OP_QUERY)==1&&Ops(a,TLK_OP_MOTION_ON)==1&&a.link.lastResult==TIOLockResultNoReply&&a.later.count==1);
  a.muteMotion=NO;a->g.motionOn=on;[a runLater];assert(Ops(a,TLK_OP_QUERY)==2&&Ops(a,TLK_OP_MOTION_ON)==2u-(unsigned)on&&a->g.motionOn);}
 {ArmFixture *a=[ArmFixture new];a.muteMotion=YES;[a.arming arm];for(int i=0;i<9;i++){Pass(TIOLockReplySeconds);[a runLater];}
  assert(Ops(a,TLK_OP_QUERY)==1+TIOLockArmRetries&&Ops(a,TLK_OP_MOTION_ON)==1+TIOLockArmRetries&&!a.later.count);}
 /* A trigger that comes while a retry waits replaces it: one chain, not two. */
 {ArmFixture *a=[ArmFixture new];a->g.blocked=YES;[a.arming arm];[a.arming arm];assert(a.later.count==2);a->g.blocked=NO;[a runLater];assert(Ops(a,TLK_OP_MOTION_ON)==1);}
}}
/* The page's head-motion line comes from the reply flag. */
static void MotionLine(void){
 TLKReply r={.op=TLK_OP_QUERY,.flags=TLK_F_ENABLED};TIOLockModel m=TIOLockModelFromReply(&r);assert([TIOLockMotionLineId(m) isEqual:@"lock.motion.unsupported"]);
 /* Without head motion the line stands under "When idle", before what that row said already (the preview check reads its end). */
 for(int wanted=0;wanted<2;wanted++){NSString *t=TIOLockIdleDetailText(m,wanted),*tail=TIOText(wanted?@"lock.idle.noMotion":@"lock.idle.worn");
  assert([t hasPrefix:TIOText(@"lock.motion.unsupported")]&&[t hasSuffix:tail]&&t.length>tail.length+TIOText(@"lock.motion.unsupported").length);}
 assert(![TIOText(@"lock.motion.unsupported") isEqual:@"lock.motion.unsupported"]);
 r.flags|=TLK_F_MOTION_SUPPORTED;m=TIOLockModelFromReply(&r);assert([TIOLockMotionLineId(m) isEqual:@"lock.motion.offSinceRestart"]&&!TIOLockIdleDetailText(m,NO)&&!TIOLockIdleDetailText(m,YES));
 r.flags|=TLK_F_MOTION;m=TIOLockModelFromReply(&r);assert([TIOLockMotionLineId(m) isEqual:@"lock.motion.on"]);
 assert([TIOText(@"lock.motion.on") length]&&![TIOText(@"lock.motion.on") isEqual:@"lock.motion.on"]&&![TIOText(@"lock.motion.offSinceRestart") isEqual:@"lock.motion.offSinceRestart"]);
}
/* The head-motion check of Developer › Glasses runtime. */
static NSArray<NSString *> *Values(TIOGlassesLockLink *l){TLKReply r=l.checkReply;NSMutableArray *a=[NSMutableArray new];for(NSArray *row in TIOLockCheckRows(l.check,&r))[a addObject:row[1]];return a;}
static void Check(void){@autoreleasepool{
 NSString *before=TIOUILanguage();TIOSetUILanguageOverride(@"en");
 Fixture *f=[Fixture new];TIOGlassesLockLink *l=f.link;
 assert(l.check==TIOLockCheckNotRead&&[Values(l) isEqual:@[TIOText(@"lock.check.notRead")]]&&!f.wires.count);
 /* One record: op 9, no token, no arguments. Nothing of the lock's own state, note or result changes. */
 f->g.flags=TLK_F_ENABLED;f->g.motionSupported=f->g.motionOn=YES;f->g.fold=7;f->g.idle=8;[l query:nil];TLKReply state=l.state;unsigned op=l.lastOp,result=l.lastResult;
 f->g.diag=(TLKDiag){.age=12,.lock_age=407,.motion=TLK_R_OK+1,.lock=1};[l readCheck];
 uint8_t raw[32];TLKCommand q;assert(f.wires.count==2&&tlk_uncarrier(f.wires[1].bytes,74,raw,false)&&tlk_decode(raw,32,&q)&&q.op==TLK_OP_DIAG&&!q.token);
 assert(l.check==TIOLockCheckAnswered&&!l.busy&&!l.note&&l.lastOp==op&&l.lastResult==result);TLKReply same=l.state;assert(!memcmp(&state,&same,sizeof same)&&l.model.foldMin==7);
 assert([Values(l) isEqual:(@[@"On",@"Accepted",@"12 s ago",@"407 s before it"])]);
 /* The words of each value. */
 const struct {TLKDiag d;const char *row[3];} words[]={
  {{TLK_DIAG_NONE,TLK_DIAG_NO_LOCK_AGE,0,0},{"lock.check.none","lock.check.none","lock.check.noLock"}},
  {{TLK_DIAG_NONE,TLK_DIAG_NO_LOCK_AGE,TLK_R_REFUSED+1,1},{"lock.check.refused.glasses","lock.check.none","lock.check.noneBefore"}},
  {{TLK_DIAG_NONE,TLK_DIAG_NO_LOCK_AGE,TLK_R_BLOCKED+1,0},{"lock.check.refused.blocked","lock.check.none","lock.check.noLock"}},
  {{TLK_DIAG_NONE,TLK_DIAG_NO_LOCK_AGE,TLK_R_SESSION+1,0},{"lock.check.refused.session","lock.check.none","lock.check.noLock"}},
  {{TLK_DIAG_NONE,TLK_DIAG_NO_LOCK_AGE,TLK_R_STORAGE+1,0},{"lock.check.accepted","lock.check.none","lock.check.noLock"}}};
 for(unsigned i=0;i<sizeof words/sizeof *words;i++){f->g.diag=words[i].d;[l readCheck];NSArray *v=Values(l);for(unsigned k=0;k<3;k++)assert([v[k+1] isEqual:TIOText(@(words[i].row[k]))]&&![v[k+1] hasPrefix:@"lock."]);}
 f->g.diag=(TLKDiag){.age=0,.lock_age=0xfffe,.motion=TLK_R_INVALID+1,.lock=1};f->g.motionOn=NO;[l readCheck];assert([Values(l) isEqual:(@[@"Off",@"Refused: code 2",@"0 s ago",@"65534 s or more before it"])]);
 f->g.motionSupported=NO;[l readCheck];assert([Values(l)[0] isEqual:TIOText(@"lock.check.noHook")]);
 /* What stood in the way at that lock: a line for each bit, none without one, also where no report came before it. */
 NSString *waiting=@"Motion reports had arrived but were not counted yet.",*late=@"The glasses had not checked for 2 s or more before it.";
 NSArray *bits=@[@[@1,@9,@"9 s before it"],@[@3,@9,[@"9 s before it\n" stringByAppendingString:waiting]],@[@5,@9,[@"9 s before it\n" stringByAppendingString:late]],
  @[@7,@(TLK_DIAG_NO_LOCK_AGE),[NSString stringWithFormat:@"None before it\n%@\n%@",waiting,late]]];
 for(NSArray *b in bits){f->g.diag=(TLKDiag){.age=1,.lock_age=(uint16_t)[b[1] unsignedIntValue],.lock=(uint8_t)[b[0] unsignedIntValue]};[l readCheck];assert([Values(l)[3] isEqual:b[2]]);}
 /* The glasses can't say, or the gate is closed: one line, no values. */
 f->g.diagResult=TLK_R_UNAVAILABLE;[l readCheck];assert([Values(l) isEqual:@[TIOText(@"lock.check.unknown")]]);f->g.diagResult=0;
 f->g.blocked=YES;[l readCheck];assert([Values(l) isEqual:@[TIOText(@"lock.note.blocked")]]);f->g.blocked=NO;
 /* Older firmware: no answer, so "does not have this check" after 3 s, nothing asked again by itself, and the lock works on. */
 f->g.older=YES;NSUInteger n=f.wires.count;[l readCheck];assert(f.wires.count==n+1&&l.check==TIOLockCheckAsking);[l readCheck];assert(f.wires.count==n+1);
 f.now+=TIOLockReplySeconds;assert(l.check==TIOLockCheckNoAnswer&&[Values(l) isEqual:@[TIOText(@"lock.check.unsupported")]]&&f.wires.count==n+1);[l query:nil];assert(l.lastResult==TLK_R_OK&&l.known);
 [l readCheck];assert(l.check==TIOLockCheckAsking);f->g.older=NO;
 /* Only the answer to this question counts; a late one does too. */
 assert(tlk_uncarrier(f.wires.lastObject.bytes,74,raw,false)&&tlk_decode(raw,32,&q)&&q.op==TLK_OP_DIAG);
 TLKReply r={.op=q.op,.request=q.request,.client=q.client};TLKDiag d={.age=3,.lock_age=TLK_DIAG_NO_LOCK_AGE,.motion=1};tlk_diag_put(&r,&d);TLKReply bad=r;
 bad.request^=1;assert([l consume:Event(bad,f.peer)]);bad=r;bad.client^=1;[l consume:Event(bad,f.peer)];bad=r;bad.token=1;[l consume:Event(bad,f.peer)];for(unsigned i=2;i<16;i+=2){bad=r;bad.idle_min=(uint8_t)i;[l consume:Event(bad,f.peer)];}[l consume:Event(r,@"other")];assert(l.check==TIOLockCheckAsking);
 f.now+=9;[l consume:Event(r,f.peer)];assert(l.check==TIOLockCheckAnswered&&[Values(l)[2] isEqual:@"3 s ago"]);
 /* Between QUERY and MOTION_ON, and while a command is under way: both go their own way. */
 {Fixture *a=[Fixture new];a->g.flags=TLK_F_ENABLED;a->g.motionSupported=YES;a->g.diag=d;[a.link query:nil];[a.link readCheck];[a.link motionOn:nil];
  assert(a.wires.count==3&&OpOf(a.wires[1])==TLK_OP_DIAG&&OpOf(a.wires[2])==TLK_OP_MOTION_ON&&a.link.lastResult==TLK_R_OK&&a->g.motionOn);
  a->g.mute=YES;[a.link query:nil];assert(a.link.busy);a->g.mute=NO;[a.link readCheck];assert(a.link.busy&&a.link.check==TIOLockCheckAnswered);[a.link cancel];}
 /* Nothing goes out in the background (quiet too), to glasses without the lock or to none; other glasses inherit nothing. */
 {Fixture *a=[Fixture new];a.link.quiet=^BOOL{return YES;};a.allowed=NO;[a.link readCheck];a.allowed=YES;a.caps=TD_CAPS_TMG13&~TD_CAP_PIN_LOCK;[a.link readCheck];a.caps=TD_CAPS_TMG13;a.peer=nil;[a.link readCheck];assert(!a.wires.count&&a.link.check==TIOLockCheckNotRead);}
 f.peer=@"glasses-other";assert(l.check==TIOLockCheckNotRead);
 /* The app leaves: the question is dropped, not called unsupported. */
 f.peer=@"glasses-13";f->g.older=YES;[l readCheck];[l leave];f.now+=9;assert(l.check==TIOLockCheckNotRead);
 l.quiet=^BOOL{return YES;};f->g.mute=YES;[l query:nil];[l readCheck];assert(l.busy&&l.check==TIOLockCheckAsking);[l leave];assert(l.busy&&l.check==TIOLockCheckNotRead);[l cancel];f->g.mute=NO;   /* a QUERY goes on in the background, the check doesn't */
 /* Chinese has its own words. */
 TIOSetUILanguageOverride(@"zh");f->g.older=NO;f->g.diag=d;[l readCheck];assert([Values(l)[2] isEqual:@"3 秒前"]);TIOSetUILanguageOverride(before);
}}
/* Dismiss clears only the wrong tries that the user saw. */
static void Dismiss(void){@autoreleasepool{
 Fixture *f=[Fixture new];f->g.flags=TLK_F_ENABLED|TLK_F_LOCKED;f->g.unacked=f->g.wrong=3;[f.link query:nil];assert(f.link.model.wrong==3);
 /* A 4th wrong try since: the glasses keep all four, although a token was at hand, and the phone now has the new count. */
 f->g.unacked=f->g.wrong=4;[f.link acknowledgeFailuresShown:3 done:f.cb];
 assert(f.done==1&&!f.link.busy&&f.wires.count==2&&!Ops(f,TLK_OP_ACK_FAILURES)&&f->g.unacked==4&&f.link.model.wrong==4&&!f.link.note);
 /* That count seen: one read, then one ACK_FAILURES. */
 [f.link acknowledgeFailuresShown:4 done:f.cb];assert(f.done==2&&f.wires.count==4&&Ops(f,TLK_OP_ACK_FAILURES)==1&&!f->g.unacked&&!f.link.model.wrong&&f.link.lastOp==TLK_OP_ACK_FAILURES&&f.link.lastResult==TLK_R_OK);
 /* A count below the one seen is made of other tries: 3 seen, cleared without the phone knowing (the answer to Dismiss lost, or another
  * phone), then 2 new ones. They stay, and the phone has their count. */
 f->g.unacked=3;[f.link query:nil];f->g.unacked=2;[f.link acknowledgeFailuresShown:3 done:f.cb];
 assert(f.done==3&&Ops(f,TLK_OP_ACK_FAILURES)==1&&f->g.unacked==2&&f.link.model.wrong==2&&!f.link.note);
 /* The read refused or unanswered: nothing is cleared. */
 f->g.unacked=3;[f.link query:nil];unsigned acks=Ops(f,TLK_OP_ACK_FAILURES);
 f->g.blocked=YES;[f.link acknowledgeFailuresShown:3 done:f.cb];f->g.blocked=NO;assert(f.done==4&&f.link.lastResult==TLK_R_BLOCKED);
 f->g.mute=YES;[f.link acknowledgeFailuresShown:3 done:f.cb];Pass(TIOLockReplySeconds);f->g.mute=NO;assert(f.done==5&&!f.link.busy&&f.link.lastResult==TIOLockResultNoReply);
 /* Other glasses since the count was shown: theirs is not cleared. */
 [f.link query:nil];f.peer=@"glasses-other";[f.link acknowledgeFailuresShown:3 done:f.cb];assert(f.done==6&&f.link.known&&f.link.model.wrong==3);
 assert(Ops(f,TLK_OP_ACK_FAILURES)==acks&&f->g.unacked==3);
}}
int main(void){@autoreleasepool{
 Codec();
 Unlocked();
 Exchange();
 Matching();
 Caps();
 CapsWhileLocked();
 FirstContactLocked();
 Page();
 UpdateStarted();
 IdleLine();
 Motion();
 Model();
 Presence();
 Background();
 Dismiss();
 FlashWatch();
 Arming();
 MotionLine();
 Check();
 puts("GlassesLock phone PASS: the head-motion check beside the lock's own exchange, its words, older firmware; C41 background QUERY and MOTION_ON only, the update block until a restart, automatic arming with retries, the head-motion line; an interruption does not end a request, a real background does and the page reads again after it; shared codec records, query-then-change with a fresh token, exact reply matching, no resend, caps bit 11 gate, caps sample stale or refused while locked: row shown, Unlock works, first contact while locked: QUERY proves the lock, no answer: The glasses didn't answer, Needs newer firmware only after a status without the lock, an update started: nothing sent and what to do, the idle line without head motion, MOTION_ON refused, early-drop counter, state to page model");
}return 0;}
