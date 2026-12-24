// The glasses shell's phone side (GlassesShell.m) against made-up glasses that speak the shared codec (shell_codec.c): they
// check each request as the firmware's rules do (tsq_rule, the path assembler and the path rules), keep a session and its
// sequence, and serve canned output page by page as shell_core.c does (256 bytes, the last-page flag, the cap). No device.
// This tree's firmware/ is TMG26's and has no shell core; the run against the real one waits for the trees to join.
// What it pins: the switch is stored and off by default; every refusal before sending, in its order, sends nothing; OPEN once per
// session, the path in pieces, RUN page by page to the last page or the cap; sequence numbers only rise; 10 s per answer; answers
// of other glasses, other sessions or other requests change nothing; SESSION opens once more; a gate refusal ends the session;
// CLOSE on close, on the switch going off, and after the answer that was open; log by bytes from the end; peek32's one address;
// the saved file's modes; the output as text or hex; a flash copy or backup refresh that starts mid-command, or before a SESSION
// retry, stops every further request, CLOSE included (run one case alone with its name as the argument).
#undef NDEBUG
#import "../GlassesShell.h"
#include "../diagnostics.h"
#include <assert.h>
#include <sys/stat.h>
static unsigned Checks;
#define CHECK(x) do{Checks++;if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);abort();}}while(0)

// ---- the phone around the model
static NSTimeInterval Now=1000;static NSString *Peer=@"glasses-1";static BOOL Front=YES,Installing,Copying;static int Refresh=-1;static uint32_t Caps=TD_CAPS_SENT;
static NSMutableArray<NSData *> *Out;   // every carrier handed to the connection, in order
static NSMutableArray<NSData *> *Pending;   // carriers the glasses have not read yet
static BOOL SendFails;
// ---- the glasses
static uint32_t Session,LastSequence,Opens,Closes;static TSHPath Path;static BOOL Mute;
static unsigned Gate=TSH_R_OK,SessionRefusals,ServeLast=1;   // ServeLast 0: never mark a last page (a glasses fault the phone must survive)
static NSMutableDictionary<NSString *,NSData *> *Files;static NSData *Ring;static NSString *Other=@"glasses-2";
static NSMutableArray<NSNumber *> *Args;   // RUN's arg, per request
static NSData *Text(NSString *s){return [s dataUsingEncoding:NSUTF8StringEncoding];}
static NSDictionary *Event(NSString *device,TSHReply r){
 uint8_t raw[TSH_REPLY_MAX],wire[TSH_WIRE_MAX];size_t n=tsr_encode(raw,&r),m=tsr_envelope(wire,raw,n);assert(m);
 return @{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":device,@"payload":[NSData dataWithBytes:wire length:m]}};
}
static NSData *Output(const TSHRequest *q){
 switch(q->cmd){
  case TSH_CMD_VERSION:return Text(@"build=4444 stock=1.0.7.22 label=EMU-ONLY-SHA1\n");
  case TSH_CMD_PEEK32:return Text(@"0x40080000=0x00002003\n");
  case TSH_CMD_LS:case TSH_CMD_STAT:case TSH_CMD_CAT:return Files[@(tsh_path_get(&Path))];
  default:return Text(@"ms=600000 epoch=0\n");
 }
}
// One page of a whole output, as shell_core.c serves it: the bytes at the offset, last when nothing follows, truncated at the cap.
static void Page(NSData *all,uint32_t at,uint32_t cap,TSHReply *r){
 uint32_t size=(uint32_t)MIN((NSUInteger)cap,all.length),n=at<size?MIN(TSH_PAGE,size-at):0;memcpy(r->payload,(const uint8_t *)all.bytes+at,n);
 r->offset=at;r->length=(uint16_t)n;r->total=all.length>cap?cap:(uint32_t)all.length;
 if(at+n>=size&&ServeLast)r->flags=(uint16_t)(TSH_F_LAST|(all.length>cap?TSH_F_TRUNCATED:0));
 if(!ServeLast&&n<TSH_PAGE){r->length=TSH_PAGE;memset(r->payload+n,'z',TSH_PAGE-n);r->total=TSH_TOTAL_UNKNOWN;}   /* goes on past the cap */
}
static NSDictionary *Serve(NSData *carrier){
 uint8_t raw[TSH_RAW];TSHRequest q;assert(TIOGlassesShellIsRequest(carrier)&&tsq_uncarrier(carrier.bytes,carrier.length,raw)&&tsq_decode(raw,TSH_RAW,&q)&&tsq_rule(&q)==TSH_R_OK);
 assert(q.sequence>LastSequence);LastSequence=q.sequence;   // the phone's numbers only rise, sessions or not
 TSHReply r={.session=q.session,.sequence=q.sequence,.op=q.op,.cmd=q.cmd};
 if(q.op==TSH_OP_OPEN){Opens++;if(Gate){r.result=(uint8_t)Gate;r.session=0;return Event(Peer,r);}Session=arc4random()|1;r.session=Session;r.length=8;r.total=8;r.flags=TSH_F_LAST;uint32_t w[2]={TSH_LEASE_S,TSH_CAPS};memcpy(r.payload,w,8);tsh_path_reset(&Path);return Event(Peer,r);}
 if(q.session!=Session||!Session){r.result=TSH_R_SESSION;return Event(Peer,r);}
 if(SessionRefusals){SessionRefusals--;Session=0;r.result=TSH_R_SESSION;return Event(Peer,r);}
 if(q.op==TSH_OP_CLOSE){Closes++;Session=0;return Event(Peer,r);}
 if(Gate){r.result=(uint8_t)Gate;Session=0;return Event(Peer,r);}   // the glasses end the session on a gate failure
 if(q.op==TSH_OP_PATH){r.result=(uint8_t)tsh_path_piece(&Path,&q);return Event(Peer,r);}
 [Args addObject:@(q.arg)];
 if(tsh_takes_path(q.cmd)){char normal[TSH_PATH_MAX+1];const char *p=tsh_path_get(&Path);
  if(!p||tsh_path_rule(p,q.cmd,normal)!=TSH_R_OK){r.result=TSH_R_PATH;return Event(Peer,r);}
  if(q.cmd==TSH_CMD_CAT&&!strncmp(normal,"/proc/",6)){   // cat under /proc/ reads only meminfo and <pid>/status
   const char *rest=normal+6;size_t digits=strspn(rest,"0123456789");
   if(strcmp(rest,"meminfo")&&!(digits&&!strcmp(rest+digits,"/status"))){r.result=TSH_R_PATH;return Event(Peer,r);}}
  if(!Files[@(p)]){r.result=TSH_R_NOTFOUND;return Event(Peer,r);}}
 if(q.cmd==TSH_CMD_PEEK32&&q.arg!=TSH_PEEK_CHIP_ID){r.result=TSH_R_ADDR;return Event(Peer,r);}
 if(q.cmd==TSH_CMD_LOG){   // the first min(256, n) bytes of the last n, n from tsh_log_window; offset = arg, total = n
  uint32_t n=tsh_log_window(q.arg,(uint32_t)Ring.length),page=MIN(n,TSH_PAGE);memcpy(r.payload,(const uint8_t *)Ring.bytes+Ring.length-n,page);
  r.offset=q.arg;r.total=n;r.length=(uint16_t)page;if(n<=TSH_PAGE)r.flags=TSH_F_LAST;return Event(Peer,r);
 }
 Page(Output(&q),q.cmd==TSH_CMD_PEEK32?0:q.arg,tsh_cap(q.cmd),&r);return Event(Peer,r);   // peek32's reply has offset 0
}
static TIOGlassesShell *Shell;
// The glasses read what was sent and answer, until nothing is left. A mute pair reads and keeps quiet.
static void Pump(void){while(Pending.count){NSData *c=Pending.firstObject;[Pending removeObjectAtIndex:0];NSDictionary *e=Serve(c);if(!Mute)CHECK([Shell consume:e]);}}
static TSHRequest Sent(NSUInteger i){uint8_t raw[TSH_RAW];TSHRequest q;CHECK(tsq_uncarrier(Out[i].bytes,Out[i].length,raw)&&tsq_decode(raw,TSH_RAW,&q));return q;}
static NSArray<NSNumber *> *Ops(NSUInteger from){NSMutableArray *a=[NSMutableArray new];for(NSUInteger i=from;i<Out.count;i++)[a addObject:@(Sent(i).op)];return a;}
static NSString *Suite;
static TIOGlassesShell *Make(void){
 TIOGlassesShell *s=[[TIOGlassesShell alloc]initWithDefaults:[[NSUserDefaults alloc]initWithSuiteName:Suite]];
 s.peer=^NSString *{return Peer;};s.allowed=^BOOL{return Front;};s.installing=^BOOL{return Installing;};s.copying=^BOOL{return Copying;};
 s.backupRefresh=^int{return Refresh;};s.caps=^uint32_t{return Caps;};s.clock=^NSTimeInterval{return Now;};
 s.send=^BOOL(NSData *d){if(SendFails)return NO;[Out addObject:d];[Pending addObject:d];return YES;};
 return s;
}
static BOOL Run(unsigned cmd,NSString *path,uint32_t arg){BOOL ok=[Shell run:cmd path:path arg:arg];Pump();return ok;}

static void Switch(void){
 CHECK([TIOGlassesShellSuite isEqual:@"org.turboio.addon.shell"]&&[TIOGlassesShellReadOnlyKey isEqual:@"readOnlyOn"]);
 CHECK(!Shell.readOnlyOn&&[[Shell refusal] isEqual:@"shell.problem.off"]);   // off unless turned on
 CHECK(![Shell run:TSH_CMD_VERSION path:nil arg:0]&&Out.count==0&&[Shell.problem isEqual:@"shell.problem.off"]);
 Shell.readOnlyOn=YES;CHECK(Out.count==0);   // turning it on sends nothing
 CHECK(Make().readOnlyOn&&[[[NSUserDefaults alloc]initWithSuiteName:Suite] boolForKey:@"readOnlyOn"]);   // stored
}
// Each refusal alone, in the order the model asks them; none sends anything.
static void Refusals(void){
 struct {const char *key;void (^set)(BOOL);} rows[]={
  {"shell.problem.away",^(BOOL on){Peer=on?nil:@"glasses-1";}},{"shell.problem.installing",^(BOOL on){Installing=on;}},
  {"shell.problem.notNow",^(BOOL on){Front=!on;}},{"shell.problem.asking",^(BOOL on){Caps=on?0:TD_CAPS_SENT;}},
  {"shell.problem.caps",^(BOOL on){Caps=on?TD_CAPS_SENT&~TD_CAP_SHELL_A:TD_CAPS_SENT;}},{"shell.problem.copying",^(BOOL on){Copying=on;}},
  {"shell.problem.backupRefresh",^(BOOL on){Refresh=on?TD_RF_RUNNING:-1;}},{"shell.problem.backupRefresh",^(BOOL on){Refresh=on?TD_RF_STALLED:-1;}}};
 const unsigned n=sizeof rows/sizeof rows[0];
 for(unsigned i=0;i<n;i++){
  rows[i].set(YES);CHECK([[Shell refusal] isEqual:@(rows[i].key)]);
  for(unsigned j=i+1;j<n;j++){if(i==3&&j==4)continue;rows[j].set(YES);CHECK([[Shell refusal] isEqual:@(rows[i].key)]);rows[j].set(NO);rows[i].set(YES);}   // an earlier one goes first (3 and 4 are the same caps word)
  CHECK(![Shell run:TSH_CMD_LS path:@"/tmp" arg:0]&&[Shell.problem isEqual:@(rows[i].key)]&&Out.count==0);rows[i].set(NO);
 }
 for(int state=TD_RF_NOT_KNOWN;state<=TD_RF_STALLED;state++){Refresh=state;CHECK(([Shell refusal]!=nil)==(state==TD_RF_RUNNING||state==TD_RF_STALLED));}Refresh=-1;
 CHECK(![Shell refusal]&&[[Shell refusalForCommand:0 path:nil] isEqual:@"shell.problem.command"]&&[[Shell refusalForCommand:TSH_CMD_LAST+1 path:nil] isEqual:@"shell.problem.command"]);
 // The path rules, before anything goes out: the shared codec's.
 NSString *eighty=[@"/tmp/" stringByPaddingToLength:81 withString:@"a" startingAtIndex:0];
 NSDictionary *paths=@{@"":@"shell.problem.noPath",@"tmp":@"shell.problem.path",@"/dev/rnsyslog":@"shell.problem.path",@"/mnt/nand_data/recordings/a.opus":@"shell.problem.path",
  @"/mnt/nand_data/turbo_lock_v1_0.cfg":@"shell.problem.path",@"/etc/../mnt":@"shell.problem.path",@"/tmp/./x":@"shell.problem.path",@"/tmp/é":@"shell.problem.path",
  [NSString stringWithFormat:@"/tmp/a%Cb",(unichar)0]:@"shell.problem.path",@"/sys":@"shell.problem.path",eighty:@"shell.problem.long"};
 for(NSString *p in paths){CHECK([[Shell refusalForCommand:TSH_CMD_LS path:p] isEqual:paths[p]]);CHECK(![Shell run:TSH_CMD_STAT path:p arg:0]&&Out.count==0);}
 CHECK(Shell.command==TSH_CMD_STAT&&!Shell.path&&!Shell.output&&!Shell.finished);   // the refused tap is what the status names
 CHECK([[Shell refusalForCommand:TSH_CMD_CAT path:@"/mnt/nand_data/x"] isEqual:@"shell.problem.path"]&&![Shell refusalForCommand:TSH_CMD_LS path:@"/mnt/nand_data/x"]);   // cat has the narrower roots
 CHECK(![Shell refusalForCommand:TSH_CMD_VERSION path:@"/dev/x"]);   // a command without a path takes none
 CHECK(!Shell.running&&!Shell.session&&Out.count==0);
 // A refused tap: the status names that command, and no output stands under it.
 Peer=nil;CHECK(Run(TSH_CMD_VERSION,nil,0)==NO&&[Shell.problem isEqual:@"shell.problem.away"]&&Shell.command==TSH_CMD_VERSION&&!Shell.output);Peer=@"glasses-1";
}
static void Commands(void){
 // version: OPEN, then one RUN at offset 0.
 CHECK(Run(TSH_CMD_VERSION,nil,0)&&!Shell.running&&Shell.finished&&!Shell.problem&&[Shell.output isEqual:Output(&(TSHRequest){.cmd=TSH_CMD_VERSION})]);
 CHECK([Ops(0) isEqual:(@[@(TSH_OP_OPEN),@(TSH_OP_RUN)])]&&Sent(0).arg==TSH_TIER_A&&!Sent(0).session&&Sent(1).session==Session&&Shell.session==Session&&Opens==1);
 // ls: the same session, the path normalised and in pieces, then the pages of 600 bytes.
 NSMutableString *list=[NSMutableString new];for(int i=0;i<30;i++)[list appendFormat:@"f %3d %013d\n",i,i];CHECK(list.length==600);
 Files[@"/mnt/nand_ota"]=Text(list);NSUInteger from=Out.count;[Args removeAllObjects];
 CHECK(Run(TSH_CMD_LS,@"/mnt//nand_ota/",0)&&Shell.finished&&[Shell.output isEqual:Text(list)]&&[Shell.path isEqual:@"/mnt/nand_ota"]&&!Shell.truncated);
 CHECK([Ops(from) isEqual:(@[@(TSH_OP_PATH),@(TSH_OP_PATH),@(TSH_OP_RUN),@(TSH_OP_RUN),@(TSH_OP_RUN)])]&&Opens==1&&[Args isEqual:(@[@0,@256,@512])]);
 CHECK(Sent(from).part==0x02&&Sent(from+1).part==0x12&&!memcmp(Sent(from).data,"/mnt/nan",8)&&!memcmp(Sent(from+1).data,"d_ota\0\0\0",8));
 // cat: the glasses stop at 64 KiB and say so.
 NSMutableData *big=[NSMutableData dataWithLength:70000];memset(big.mutableBytes,'q',big.length);Files[@"/tmp/big"]=big;[Args removeAllObjects];
 CHECK(Run(TSH_CMD_CAT,@"/tmp/big",0)&&Shell.finished&&Shell.truncated&&Shell.output.length==65536&&Args.count==256);
 // Glasses that never mark a last page: the phone stops at the cap by itself.
 ServeLast=0;[Args removeAllObjects];CHECK(Run(TSH_CMD_CAT,@"/tmp/big",0)&&Shell.finished&&Shell.truncated&&Shell.output.length==65536&&Args.count==256);ServeLast=1;
 // A file that isn't there: the glasses' word; the session stays.
 uint32_t was=Shell.session;CHECK(Run(TSH_CMD_STAT,@"/tmp/none",0)&&!Shell.finished&&[Shell.problem isEqual:@"shell.result.notFound"]&&Shell.result==TSH_R_NOTFOUND&&Shell.session==was);
 // peek32: its one address, whatever the page asks.
 from=Out.count;CHECK(Run(TSH_CMD_PEEK32,nil,0x1234)&&Shell.finished&&Sent(from).arg==TSH_PEEK_CHIP_ID&&[Shell.output isEqual:Output(&(TSHRequest){.cmd=TSH_CMD_PEEK32})]);
 // log: by bytes from the end. 1000 asked of a ring of 600: 600, 344, 88, and the output is the ring.
 NSMutableData *ring=[NSMutableData dataWithLength:600];for(int i=0;i<600;i++)((uint8_t *)ring.mutableBytes)[i]=(uint8_t)('a'+i%26);Ring=ring;[Args removeAllObjects];
 CHECK(Run(TSH_CMD_LOG,nil,1000)&&Shell.finished&&[Shell.output isEqual:Ring]&&[Args isEqual:(@[@1000,@344,@88])]);
 [Args removeAllObjects];CHECK(Run(TSH_CMD_LOG,nil,0)&&[Args.firstObject isEqual:@(TSH_LOG_DEFAULT)]&&[Shell.output isEqual:Ring]);   // 0: the default, sent as a number
 [Args removeAllObjects];CHECK(Run(TSH_CMD_LOG,nil,100000)&&[Args.firstObject isEqual:@16384]);   // never more than the cap
 NSMutableData *long_=[NSMutableData dataWithLength:5000];memset(long_.mutableBytes,'l',5000);Ring=long_;[Args removeAllObjects];
 CHECK(Run(TSH_CMD_LOG,nil,700)&&[Args isEqual:(@[@700,@444,@188])]&&Shell.output.length==700);
}
static void Answers(void){
 // Another pair's answer, an answer to another request, an answer of another session: nothing changes.
 Mute=YES;NSUInteger from=Out.count;CHECK([Shell run:TSH_CMD_UPTIME path:nil arg:0]&&Shell.running);Pump();
 TSHRequest q=Sent(from);TSHReply r={.session=q.session,.sequence=q.sequence,.op=TSH_OP_RUN,.cmd=TSH_CMD_UPTIME,.length=3,.flags=TSH_F_LAST,.total=3};memcpy(r.payload,"bad",3);
 CHECK([Shell consume:Event(Other,r)]&&Shell.running&&!Shell.output.length);
 TSHReply s=r;s.sequence++;CHECK([Shell consume:Event(Peer,s)]&&Shell.running);
 s=r;s.session^=1;CHECK([Shell consume:Event(Peer,s)]&&Shell.running);
 s=r;s.op=TSH_OP_PATH;CHECK([Shell consume:Event(Peer,s)]&&Shell.running);
 NSDictionary *notOurs=@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":Peer,@"payload":Text(@"{}")}};CHECK(![Shell consume:notOurs]&&Shell.running);   // not ours at all
 // One request at a time: a second tap is refused while this one is open.
 CHECK([[Shell refusal] isEqual:@"shell.problem.running"]&&![Shell run:TSH_CMD_VERSION path:nil arg:0]&&Out.count==from+1);
 // 10 s for an answer.
 Now+=9;[Shell tick];CHECK(Shell.running);Now+=1;[Shell tick];CHECK(!Shell.running&&[Shell.problem isEqual:@"shell.problem.noAnswer"]&&!Shell.session);
 CHECK([Shell consume:Event(Peer,r)]&&!Shell.finished);   // too late
 // The next command opens a new session.
 Mute=NO;from=Out.count;uint32_t opens=Opens;CHECK(Run(TSH_CMD_UPTIME,nil,0)&&Shell.finished&&Opens==opens+1&&Sent(from).op==TSH_OP_OPEN);
 // The glasses forgot the session: one new OPEN, then on; twice in a row is their word.
 SessionRefusals=1;opens=Opens;CHECK(Run(TSH_CMD_VERSION,nil,0)&&Shell.finished&&Opens==opens+1);
 SessionRefusals=2;opens=Opens;CHECK(Run(TSH_CMD_VERSION,nil,0)&&!Shell.finished&&[Shell.problem isEqual:@"shell.result.session"]&&Opens==opens+1&&!Shell.session);
 // A gate on the glasses: their reason, and the session is gone.
 SessionRefusals=0;CHECK(Run(TSH_CMD_VERSION,nil,0)&&Shell.finished&&Shell.session);
 Gate=TSH_R_LOCKED;CHECK(Run(TSH_CMD_VERSION,nil,0)&&[Shell.problem isEqual:@"shell.result.locked"]&&Shell.result==TSH_R_LOCKED&&!Shell.session);
 opens=Opens;CHECK(Run(TSH_CMD_VERSION,nil,0)&&[Shell.problem isEqual:@"shell.result.locked"]&&Opens==opens+1&&!Shell.session);   // refused at OPEN
 const unsigned gates[]={TSH_R_BLOCKED,TSH_R_EARLY,TSH_R_UPDATE,TSH_R_INSTALL,TSH_R_REFRESH,TSH_R_COPY,TSH_R_TIER};
 const char *words[]={"shell.result.blocked","shell.result.early","shell.result.update","shell.result.install","shell.result.refresh","shell.result.copy","shell.result.tier"};
 for(unsigned i=0;i<sizeof gates/sizeof gates[0];i++){Gate=gates[i];CHECK(Run(TSH_CMD_FREE,nil,0)&&[Shell.problem isEqual:@(words[i])]&&!Shell.session);}
 Gate=TSH_R_OK;
 // The glasses go away mid-command, or an update starts, or the app leaves: the command ends.
 Mute=YES;CHECK([Shell run:TSH_CMD_UPTIME path:nil arg:0]);Pump();[Shell linkDown];CHECK(!Shell.running&&[Shell.problem isEqual:@"shell.problem.dropped"]&&!Shell.session);Mute=NO;
 CHECK(Run(TSH_CMD_UPTIME,nil,0)&&Shell.session);Mute=YES;CHECK([Shell run:TSH_CMD_UPTIME path:nil arg:0]);Pump();
 Peer=@"glasses-3";[Shell tick];CHECK(!Shell.running&&[Shell.problem isEqual:@"shell.problem.dropped"]);Peer=@"glasses-1";Mute=NO;
 CHECK(Run(TSH_CMD_UPTIME,nil,0)&&Shell.finished);Mute=YES;CHECK([Shell run:TSH_CMD_UPTIME path:nil arg:0]);Pump();
 Installing=YES;[Shell tick];CHECK(!Shell.running&&[Shell.problem isEqual:@"shell.problem.installing"]);Installing=NO;Mute=NO;
 // A send that fails ends the command at once.
 SendFails=YES;CHECK(![Shell run:TSH_CMD_UPTIME path:nil arg:0]&&!Shell.running&&[Shell.problem isEqual:@"shell.problem.send"]);SendFails=NO;
}
static void Closing(void){
 CHECK(Run(TSH_CMD_VERSION,nil,0)&&Shell.session&&Shell.output.length);uint32_t closes=Closes;NSUInteger from=Out.count;
 [Shell close];Pump();CHECK(!Shell.session&&!Shell.output&&!Shell.command&&!Shell.problem&&Closes==closes+1&&[Ops(from) isEqual:@[@(TSH_OP_CLOSE)]]&&!Sent(from).cmd&&!Sent(from).arg);
 [Shell close];CHECK(Out.count==from+1);   // nothing to close
 // Closed while a request is open: CLOSE follows its answer, never before it.
 CHECK(Run(TSH_CMD_VERSION,nil,0));Mute=YES;from=Out.count;CHECK([Shell run:TSH_CMD_UPTIME path:nil arg:0]);NSData *open=Pending.firstObject;[Pending removeAllObjects];
 [Shell close];CHECK(!Shell.running&&Out.count==from+1);Mute=NO;closes=Closes;CHECK([Shell consume:Serve(open)]);Pump();CHECK(Closes==closes+1&&Sent(Out.count-1).op==TSH_OP_CLOSE&&!Shell.session&&!Shell.output);
 // Stop: the same.
 CHECK(Run(TSH_CMD_VERSION,nil,0));Mute=YES;CHECK([Shell run:TSH_CMD_UPTIME path:nil arg:0]);open=Pending.firstObject;[Pending removeAllObjects];
 [Shell stop];CHECK(!Shell.running&&[Shell.problem isEqual:@"shell.problem.stopped"]);Mute=NO;closes=Closes;CHECK([Shell consume:Serve(open)]);Pump();CHECK(Closes==closes+1&&!Shell.session);
 // The switch going off closes and forgets, and stays off.
 CHECK(Run(TSH_CMD_VERSION,nil,0)&&Shell.session);closes=Closes;Shell.readOnlyOn=NO;Pump();
 CHECK(Closes==closes+1&&!Shell.session&&!Shell.output&&!Make().readOnlyOn&&[[Shell refusal] isEqual:@"shell.problem.off"]);
 Mute=YES;Shell.readOnlyOn=YES;CHECK([Shell run:TSH_CMD_UPTIME path:nil arg:0]);[Pending removeAllObjects];Shell.readOnlyOn=NO;CHECK(!Shell.running);Mute=NO;Shell.readOnlyOn=YES;
 // A session idle for its lease is not used again.
 CHECK(Run(TSH_CMD_VERSION,nil,0));uint32_t opens=Opens;Now+=TSH_LEASE_S;CHECK(Run(TSH_CMD_VERSION,nil,0)&&Opens==opens+1);
}
// What may change while a command is out. Each starts with an idle shell, the switch on, no session.
static void Fresh(void){[Shell close];Pump();Copying=NO;Refresh=-1;Installing=NO;Front=YES;Peer=@"glasses-1";Mute=NO;Gate=TSH_R_OK;SessionRefusals=0;ServeLast=1;Shell.readOnlyOn=YES;
 if(!Files[@"/tmp/big"]){NSMutableData *big=[NSMutableData dataWithLength:70000];memset(big.mutableBytes,'q',big.length);Files[@"/tmp/big"]=big;}}
// The glasses answer only the next n requests waiting.
static void Step(unsigned n){while(n--&&Pending.count){NSData *c=Pending.firstObject;[Pending removeObjectAtIndex:0];CHECK([Shell consume:Serve(c)]);}}
// P1: a flash copy starts while a long cat pages: nothing more goes out, not even CLOSE, and the command ends with why.
static void CopyMidCommand(void){
 Fresh();
 CHECK([Shell run:TSH_CMD_CAT path:@"/tmp/big" arg:0]);Step(4);CHECK(Shell.running&&Shell.state==TIOGlassesShellRunning);   // OPEN, PATH, RUN 0 and 256 answered: RUN 512 is out
 Copying=YES;NSUInteger from=Out.count;Pump();
 CHECK(Out.count==from&&!Shell.running&&[Shell.problem isEqual:@"shell.problem.copying"]&&!Shell.finished);
 [Shell close];Pump();CHECK(Out.count==from);   // no CLOSE while the copy runs: the lease ends the session
 // The same through the clock: a request open when the copy starts ends at the next tick, and its late answer sends nothing.
 Fresh();Copying=NO;Mute=YES;CHECK([Shell run:TSH_CMD_UPTIME path:nil arg:0]);NSData *open=Pending.firstObject;[Pending removeAllObjects];Mute=NO;
 Copying=YES;from=Out.count;[Shell tick];CHECK(!Shell.running&&[Shell.problem isEqual:@"shell.problem.copying"]);
 CHECK([Shell consume:Serve(open)]);Pump();CHECK(Out.count==from);Copying=NO;
}
// P2: the backup refresh turns RUNNING, then STALLED, while a cat pages: the same.
static void RefreshMidCommand(void){
 for(int i=0;i<2;i++){int state=i?TD_RF_STALLED:TD_RF_RUNNING;
  Fresh();CHECK([Shell run:TSH_CMD_CAT path:@"/tmp/big" arg:0]);Step(4);CHECK(Shell.running);
  Refresh=state;NSUInteger from=Out.count;Pump();
  CHECK(Out.count==from&&!Shell.running&&[Shell.problem isEqual:@"shell.problem.backupRefresh"]);
  Fresh();Refresh=-1;Mute=YES;CHECK([Shell run:TSH_CMD_UPTIME path:nil arg:0]);[Pending removeAllObjects];Mute=NO;
  Refresh=state;[Shell tick];CHECK(!Shell.running&&[Shell.problem isEqual:@"shell.problem.backupRefresh"]);Refresh=-1;
 }
}
// P3: the glasses forget the session while a flash copy has started: no new OPEN; and the retry asks every refusal, not only the copy.
static void RetryWhileCopying(void){
 Fresh();SessionRefusals=1;CHECK([Shell run:TSH_CMD_VERSION path:nil arg:0]);Step(1);   // OPEN answered: RUN is out and will be refused SESSION
 Copying=YES;NSUInteger from=Out.count,opens=Opens;Pump();
 CHECK(Out.count==from&&Opens==opens&&!Shell.running&&[Shell.problem isEqual:@"shell.problem.copying"]);Copying=NO;
 Fresh();SessionRefusals=1;CHECK([Shell run:TSH_CMD_VERSION path:nil arg:0]);Step(1);
 Front=NO;from=Out.count;Pump();CHECK(Out.count==from&&[Shell.problem isEqual:@"shell.problem.notNow"]);Front=YES;
 Fresh();SessionRefusals=1;CHECK([Shell run:TSH_CMD_VERSION path:nil arg:0]);Step(1);
 Caps=TD_CAPS_SENT&~TD_CAP_SHELL_A;from=Out.count;Pump();CHECK(Out.count==from&&[Shell.problem isEqual:@"shell.problem.caps"]);Caps=TD_CAPS_SENT;
 Fresh();SessionRefusals=1;opens=Opens;CHECK(Run(TSH_CMD_VERSION,nil,0)&&Shell.finished&&Opens==opens+2);   // nothing in the way: the retry still runs
}
// P4: a log whose session is lost on its second page starts again with the bytes first asked for, not fewer.
static void LogRetry(void){
 Fresh();NSMutableData *ring=[NSMutableData dataWithLength:5000];for(int i=0;i<5000;i++)((uint8_t *)ring.mutableBytes)[i]=(uint8_t)('A'+i%26);Ring=ring;
 [Args removeAllObjects];CHECK([Shell run:TSH_CMD_LOG path:nil arg:1000]);Step(2);   // OPEN and the first page answered: the page of 744 is out
 SessionRefusals=1;Pump();
 CHECK(Shell.finished&&!Shell.truncated&&[Args isEqual:(@[@1000,@1000,@744,@488,@232])]&&[Shell.output isEqual:[Ring subdataWithRange:NSMakeRange(4000,1000)]]);
}
// A cat under /proc/ that the glasses refuse with PATH says which /proc files they read; another PATH does not.
static void ProcPath(void){
 Fresh();Files[@"/proc/meminfo"]=Text(@"MemTotal: 1 kB\n");Files[@"/proc/12/status"]=Text(@"Name: init\n");Files[@"/proc/cpuinfo"]=Text(@"x\n");Files[@"/mnt/nand_ota/x"]=Text(@"x\n");
 CHECK(Run(TSH_CMD_CAT,@"/proc/cpuinfo",0)&&!Shell.finished&&Shell.result==TSH_R_PATH&&[Shell.problem isEqual:@"shell.result.procPath"]);
 CHECK(Run(TSH_CMD_CAT,@"/proc/meminfo",0)&&Shell.finished&&Run(TSH_CMD_CAT,@"/proc/12/status",0)&&Shell.finished);   // the two it reads
 // A PATH for a cat outside /proc/ keeps the generic word. (cat /mnt/nand_data/x never reaches the glasses: the codec's cat roots
 // refuse it on the phone, see Refusals; /mnt/nand_ota/x is a cat the phone sends.) The glasses' PATH is answered by hand.
 Fresh();Mute=YES;CHECK([Shell run:TSH_CMD_CAT path:@"/mnt/nand_ota/x" arg:0]);Pump();Mute=NO;
 TSHRequest q=Sent(Out.count-1);TSHReply r={.session=q.session,.sequence=q.sequence,.op=q.op,.cmd=q.cmd,.result=TSH_R_PATH};
 CHECK([Shell consume:Event(Peer,r)]&&[Shell.problem isEqual:@"shell.result.path"]);
 Fresh();Mute=YES;CHECK([Shell run:TSH_CMD_LS path:@"/proc/1" arg:0]);Pump();Mute=NO;q=Sent(Out.count-1);r=(TSHReply){.session=q.session,.sequence=q.sequence,.op=q.op,.cmd=q.cmd,.result=TSH_R_PATH};
 CHECK([Shell consume:Event(Peer,r)]&&[Shell.problem isEqual:@"shell.result.path"]);   // only cat has the /proc rule
}
// The app leaves the front with a session open and no request: exactly one CLOSE goes out, by design (GlassesShell.h).
static void BackgroundClose(void){
 Fresh();CHECK(Run(TSH_CMD_VERSION,nil,0)&&Shell.session);NSUInteger from=Out.count;uint32_t closes=Closes;
 Front=NO;[Shell stop];Pump();CHECK(Out.count==from+1&&Sent(from).op==TSH_OP_CLOSE&&Closes==closes+1&&!Shell.session);
 [Shell stop];Pump();CHECK(Out.count==from+1);Front=YES;
}
static void Saving(NSURL *box){
 NSURL *folder=[box URLByAppendingPathComponent:@"GlassesShell"];[Shell close];CHECK(![Shell saveTo:folder]);   // nothing to save
 CHECK(Run(TSH_CMD_VERSION,nil,0));NSURL *u=[Shell saveTo:folder];CHECK(u&&[[NSData dataWithContentsOfURL:u] isEqual:Shell.output]&&[u.lastPathComponent isEqual:@"last-output"]);
 struct stat st;CHECK(!stat(u.fileSystemRepresentation,&st)&&(st.st_mode&0777)==0600&&!stat(folder.fileSystemRepresentation,&st)&&(st.st_mode&0777)==0700);
 NSNumber *excluded;CHECK([folder getResourceValue:&excluded forKey:NSURLIsExcludedFromBackupKey error:nil]&&excluded.boolValue);
 CHECK([Shell saveTo:folder]&&[[NSFileManager.defaultManager contentsOfDirectoryAtPath:folder.path error:nil] isEqual:@[@"last-output"]]);   // one file
 // 0600 whatever the umask, and a save that cannot write leaves no side file.
 mode_t was=umask(0);CHECK([Shell saveTo:folder]&&!stat(u.fileSystemRepresentation,&st)&&(st.st_mode&0777)==0600);umask(was);
 NSFileManager *fm=NSFileManager.defaultManager;CHECK([fm removeItemAtURL:u error:nil]&&[fm createDirectoryAtURL:u withIntermediateDirectories:NO attributes:nil error:nil]);   // in the way
 CHECK(![Shell saveTo:folder]&&[[fm contentsOfDirectoryAtPath:folder.path error:nil] isEqual:@[@"last-output"]]);[fm removeItemAtURL:u error:nil];
}
static void Shown(NSURL *box){
 CHECK([TIOGlassesShellShown(TSH_CMD_CAT,Text(@"a\tb\nc")) isEqual:@"a\tb\nc"]&&[TIOGlassesShellShown(TSH_CMD_CAT,[NSData data]) isEqual:@""]);
 CHECK([TIOGlassesShellShown(TSH_CMD_CAT,Text(@"中文")) isEqual:@"中文"]);
 NSData *cut=[Text(@"ab中") subdataWithRange:NSMakeRange(0,4)];CHECK([TIOGlassesShellShown(TSH_CMD_CAT,cut) isEqual:@"ab"]);   // a character the cap cut
 CHECK([TIOGlassesShellShown(TSH_CMD_CAT,[NSData dataWithBytes:"\x00\x01\xff" length:3]) isEqual:@"00000000  00 01 ff\n"]);
 CHECK([TIOGlassesShellShown(TSH_CMD_CAT,Text(@"a\rb")) hasPrefix:@"00000000  61 0d 62"]);
 // The log is always text: its window can start and end inside a character, and a few bytes of it that are no text don't hide the rest.
 NSData *ring=Text(@"中┌ ok\n文");const NSUInteger all=ring.length;
 CHECK([TIOGlassesShellShown(TSH_CMD_LOG,ring) isEqual:@"中┌ ok\n文"]&&[TIOGlassesShellShown(TSH_CMD_LOG,[NSData data]) isEqual:@""]);
 for(NSUInteger in=1;in<3;in++){
  CHECK([TIOGlassesShellShown(TSH_CMD_LOG,[ring subdataWithRange:NSMakeRange(in,all-in)]) isEqual:@"\uFFFD┌ ok\n文"]);
  CHECK([TIOGlassesShellShown(TSH_CMD_LOG,[ring subdataWithRange:NSMakeRange(0,all-in)]) isEqual:@"中┌ ok\n\uFFFD"]);
 }
 CHECK([TIOGlassesShellShown(TSH_CMD_LOG,[NSData dataWithBytes:"a\x00\x1b[1m\tb\r\n\x7f\xff" length:12]) isEqual:@"a\uFFFD\uFFFD[1m\tb\uFFFD\n\uFFFD\uFFFD"]);
 CHECK([TIOGlassesShellShown(TSH_CMD_LOG,[NSData dataWithBytes:"\xe4\xb8" "A\xc0\x80" "B\xed\xa0\x80" "C\xf0\x9f\x98\x80\xf4\x90\x80\x80" "D\xc2" length:20]) isEqual:@"\uFFFDA\uFFFDB\uFFFDC\U0001F600\uFFFDD\uFFFD"]);   // cut, too long, a surrogate, past the last character
 // Through a log command: the window of 300 starts one byte into a character. Save keeps the bytes as they came.
 Fresh();NSData *log=Text([@"┌" stringByPaddingToLength:299 withString:@"line\n" startingAtIndex:0]);CHECK(log.length==301);Ring=log;
 CHECK(Run(TSH_CMD_LOG,nil,300)&&Shell.finished&&Shell.output.length==300&&[TIOGlassesShellShown(Shell.command,Shell.output) hasPrefix:@"\uFFFDline\nline\n"]);
 NSURL *folder=[box URLByAppendingPathComponent:@"GlassesShellLog"],*u=[Shell saveTo:folder];CHECK(u&&[[NSData dataWithContentsOfURL:u] isEqual:[log subdataWithRange:NSMakeRange(1,300)]]);
 for(unsigned i=0;i<TSH_CMD_LAST;i++)CHECK(TIOGlassesShellCommands[i]==i+1&&tsh_cap(TIOGlassesShellCommands[i])&&TIOGlassesShellName(i+1).length);
 CHECK([TIOGlassesShellName(TSH_CMD_PEEK32) isEqual:@"peek32"]&&[TIOGlassesShellName(99) isEqual:@""]);
 uint8_t raw[TSH_RAW],c[TSH_CARRIER];TSHRequest q={.op=TSH_OP_RUN,.cmd=TSH_CMD_PS,.session=5,.sequence=6};tsq_encode(raw,&q);tsq_carrier(c,raw);
 CHECK(TIOGlassesShellIsRequest([NSData dataWithBytes:c length:74])&&!TIOGlassesShellIsRequest([NSData dataWithBytes:c length:73]));
 q.cmd=99;tsq_encode(raw,&q);tsq_carrier(c,raw);CHECK(!TIOGlassesShellIsRequest([NSData dataWithBytes:c length:74]));
 CHECK(!TIOGlassesShellIsRequest((NSData *)@"TSQ:")&&TIOGlassesShellIsReply(Event(Peer,(TSHReply){.sequence=1,.op=TSH_OP_RUN})));
}
int main(int argc,char **argv){@autoreleasepool{
 Suite=[@"org.turboio.addon.shell.test-" stringByAppendingString:NSUUID.UUID.UUIDString];Out=[NSMutableArray new];Pending=[NSMutableArray new];Files=[NSMutableDictionary new];Args=[NSMutableArray new];
 NSURL *box=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:Suite]];
 Shell=Make();
 // Named cases alone (argv), after the switch.
 struct {const char *name;void (*run)(void);} cases[]={{"copy",CopyMidCommand},{"refresh",RefreshMidCommand},{"retry",RetryWhileCopying},{"log-retry",LogRetry},{"proc-path",ProcPath},{"background-close",BackgroundClose}};
 if(argc>1){Switch();for(int a=1;a<argc;a++)for(unsigned i=0;i<sizeof cases/sizeof cases[0];i++)if(!strcmp(argv[a],cases[i].name)){cases[i].run();printf("case %s: PASS\n",argv[a]);}return 0;}
 Switch();Refusals();Commands();Answers();Closing();
 for(unsigned i=0;i<sizeof cases/sizeof cases[0];i++)cases[i].run();
 Fresh();Saving(box);Shown(box);
 for(NSUInteger i=1;i<Out.count;i++)CHECK(Sent(i).sequence>Sent(i-1).sequence);   // across sessions too
 [NSUserDefaults.standardUserDefaults removePersistentDomainForName:Suite];[NSFileManager.defaultManager removeItemAtURL:box error:nil];
 printf("GlassesShellTests: PASS (%u checks, %lu requests)\n",Checks,(unsigned long)Out.count);
}return 0;}
