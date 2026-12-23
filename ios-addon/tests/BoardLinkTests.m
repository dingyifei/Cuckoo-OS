/* The layout link (BoardLink.h) against the glasses' own store and boot guard: tb_cfg_handle of board/tb_cfg.h and the rules of
 * board/tb_guard.h, on two files each in memory. Every packet and every answer can be lost, refused, late or changed, on both sides
 * the power can go, and what the phone says at the end has to be what the glasses hold. */
#import <Foundation/Foundation.h>
#import "BoardLink.h"
#include "board/tb_cfg.h"
#include <sys/stat.h>
#include <unistd.h>

static unsigned Checks;static NSString *Case=@"";
#define CHECK(c,...) do{Checks++;if(!(c)){fprintf(stderr,"%s:%d: [%s] CHECK(%s) ",__FILE__,__LINE__,Case.UTF8String,#c);fprintf(stderr,"" __VA_ARGS__);fprintf(stderr,"\n");exit(1);}}while(0)
static uint32_t Seed;static unsigned R(unsigned n){Seed^=Seed<<13;Seed^=Seed>>17;Seed^=Seed<<5;return Seed%n;}

/* ---- the glasses ---- */
static struct{uint8_t data[2][TB_FILE_MAX];int len[2];BOOL unreadable,writeFails,killFails;}Disk;
static TBCfgBlock Block;static BOOL Gate,Update;static double T;static uint32_t Tokens;
/* The power goes at the CutAt-th write from now, before it, in the middle or just after; from then on nothing is read, written or answered
 * until the next start. */
enum{BEFORE,TORN,AFTER,WHOLE};static unsigned CutAt,CutHow;static BOOL Dead;
static unsigned Write(void){if(Dead)return BEFORE;if(!CutAt||--CutAt)return WHOLE;Dead=YES;return CutHow;}
static int DRead(void *x,unsigned i,uint8_t *p,size_t cap){(void)x;if(Disk.unreadable||Dead)return TB_IO_ERROR;if(Disk.len[i]<0)return TB_IO_ABSENT;size_t n=MIN(cap,(size_t)Disk.len[i]);memcpy(p,Disk.data[i],n);return (int)n;}
static bool DWrite(void *x,unsigned i,const uint8_t *p,size_t n){
 (void)x;unsigned cut=Write();if(cut==BEFORE)return false;
 if(Disk.writeFails||cut==TORN){memcpy(Disk.data[i],p,n/2);Disk.len[i]=(int)n/2;return false;}memcpy(Disk.data[i],p,n);Disk.len[i]=(int)n;return true;
}
static bool DKill(void *x,unsigned i){(void)x;if(Write()<AFTER||Disk.killFails)return false;if(Disk.len[i]>=4)memset(Disk.data[i],0,4);return true;}
static void *DAlloc(void *x,size_t n){(void)x;return malloc(n);}
static void DFree(void *x,void *p){(void)x;free(p);}
static const TBCfgIO IO={NULL,DRead,DWrite,DKill,DAlloc,DFree};
/* The boot guard's own two files, and what one start decided from them; decided NO: the first seconds, before it has looked. */
static struct{uint8_t data[2][TBG_BYTES];int len[2];BOOL unreadable,writeFails;}Mark;
static struct{BOOL decided;unsigned d;TBGRecord rec;TBGStored st;}Start;
static const uint8_t Identity[TBG_ID_BYTES]={1,2,3,4,5,6,7};
static int GRead(void *x,unsigned i,uint8_t *p,size_t cap){(void)x;(void)cap;if(Mark.unreadable||Dead)return -1;memcpy(p,Mark.data[i],(size_t)Mark.len[i]);return Mark.len[i];}
static bool GWrite(void *x,unsigned i,const uint8_t *p,size_t n){(void)x;unsigned cut=Write();if(cut==BEFORE||Mark.writeFails)return false;memcpy(Mark.data[i],p,cut==TORN?n/2:n);Mark.len[i]=(int)n;return cut!=TORN;}
static const TBGIO GuardIO={NULL,GRead,GWrite};
static unsigned GLayout(void *x){(void)x;return Start.decided&&tbg_on(Start.d)?Start.rec.layout:TBG_LAY_SUSPENDED;}
static bool GPut(void *x,unsigned lay){(void)x;return Start.decided&&tbg_layout_put(&GuardIO,Start.d,&Start.rec,&Start.st,lay);}
static bool GReset(void *x){(void)x;return Start.decided&&tbg_reset(&GuardIO,Start.d,&Start.rec,&Start.st);}
/* Made new for each message, as the glasses do: what it says may change with every one. */
static TBCfgGuard Guard(void){uint32_t r=Start.decided?tbg_report(Start.d,&Start.rec):TBG_REP_NOT_ON|TBG_REP_UNKNOWN;return (TBCfgGuard){NULL,!(r&TBG_REP_NOT_ON),!(r&TBG_REP_UNKNOWN),r,GLayout,GPut,GReset};}
static void Load(void){TBCfgGuard g=Guard();tb_cfg_open(&Block,&IO,&g,NULL);}
/* A start of the glasses: first the guard has not decided; then it has, and the board, if it runs, shows for the first time. */
static void Early(void){Dead=NO;CutAt=0;tb_cfg_init(&Block);memset(&Start,0,sizeof Start);}
static void Decide(void){unsigned load;Start.d=tbg_boot(&GuardIO,true,Identity,&Start.rec,&Start.st,&load);Start.decided=YES;if(GLayout(NULL)!=TBG_LAY_SUSPENDED&&(!Block.loaded||Block.hold==2))Load();}
/* A start that ends soon after the board has shown. */
static void Short(void){Early();Decide();}
/* A start that lasts: the guard clears its count, or with the board off counts a clean start. */
static void Power(void){Short();tbg_clear(&GuardIO,Start.d,&Start.rec,&Start.st,1,1,1,1);}
static BOOL Runs(void){return Start.decided&&tbg_on(Start.d);}
/* Three starts that end early with the stored layout in use: the next one sets it aside. */
static void SetAside(void){for(int i=0;i<3;i++)Short();Power();CHECK(Start.d==TBG_ON_BUILTIN&&Start.rec.layout==TBG_LAY_SUSPENDED);}
/* And more of them: the board stays off. */
static void SwitchOff(void){int n=0;do{Short();CHECK(++n<9);}while(tbg_on(Start.d));CHECK(Start.d==TBG_OFF_TRIPPED);}
/* The board draws the stored layout, not the built-in one. */
static BOOL InUse(void){return Runs()&&Block.loaded&&!Block.hold&&Block.active<2;}
/* The stored layout, in use or not. A start that didn't open the files opens them at the first message. */
static NSData *Held(void){if(!Block.loaded)Load();size_t n=tb_cfg_active_len(&Block);return n?[NSData dataWithBytes:Block.slot[Block.active]+TB_FILE_HEAD length:n]:NSData.data;}
static void Ask(const TBCfgPacket *q,TBCfgPacket *a){if(Gate&&!Block.loaded)Load();TBCfgGuard g=Guard();TBCfgEnv e={.g=&g,.now=(uint32_t)(uint64_t)(T*1000),.token=0x1000+ ++Tokens*7,.gate=Gate,.ota=Update};tb_cfg_handle(&Block,q,&e,&IO,a);}
/* What the glasses would say of their guard now, as the phone reads it. */
static TIOBoardGuard Says(void){return TIOBoardGuardOf((uint32_t)Held().length|(Guard().report&0xff0000),Guard().report&0xff000000);}
/* Another phone. */
static uint32_t OtherQuery(void){TBCfgPacket q={.op=TB_OP_QUERY,.seq=5,.c=0x0107},a;Ask(&q,&a);return a.result?0:a.sid;}
static void OtherSends(NSData *d){
 uint32_t t=OtherQuery();CHECK(t);TBCfgPacket a,q={.op=TB_OP_BEGIN,.sid=t,.seq=6,.a=(uint32_t)d.length,.b=tb_cfg_crc32(d.bytes,d.length),.c=Block.file_gen};Ask(&q,&a);CHECK(!a.result);
 for(size_t at=0;at<d.length;at+=208){q=(TBCfgPacket){.op=TB_OP_CHUNK,.sid=t,.seq=7,.a=(uint32_t)at,.data=(const uint8_t *)d.bytes+at,.length=MIN(d.length-at,(size_t)208)};Ask(&q,&a);CHECK(!a.result);}
 q=(TBCfgPacket){.op=TB_OP_COMMIT,.sid=t,.seq=8,.a=(uint32_t)d.length,.b=tb_cfg_crc32(d.bytes,d.length)};Ask(&q,&a);CHECK(!a.result);
}

static void OtherResets(void){uint32_t t=OtherQuery();CHECK(t);TBCfgPacket a,q={.op=TB_OP_RESET,.sid=t,.seq=6,.c=Block.file_gen};Ask(&q,&a);CHECK(!a.result);}

/* ---- the air: what may go wrong with the nth packet of an op, from 1 ---- */
static NSString *const PairA=@"AA:BB:CC:00:11:22",*const PairB=@"RayNeo-iO-7788";
static NSString *Peer;static BOOL Can,Allowed,Refuse,Inside;
static BOOL(^LoseRequest)(const TBCfgPacket *,int),(^LoseReply)(const TBCfgPacket *,int);
static void(^Before)(const TBCfgPacket *,int);                       /* before the glasses see it */
static BOOL(^Instead)(const TBCfgPacket *,int,TBCfgPacket *);        /* YES: this is the answer, and the glasses don't see it */
static void(^Change)(const TBCfgPacket *,int,TBCfgPacket *,uint8_t *);   /* the answer on its way; its data may be changed at the last argument */
static NSMutableArray<NSDictionary *> *Air;static NSMutableArray<NSData *> *Out;static int Count[TB_OPS];static NSUInteger BytesOut;
static NSMutableArray<NSData *> *Commits;   /* the layouts that COMMITs went out for */
static TIOBoardDraft *Drafts;static TIOBoardLink *Link;static NSUInteger Changes;
static NSDictionary *Event(NSString *from,NSData *wire){return @{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":from,@"payload":wire}};}
static NSDictionary *ReplyEvent(NSString *from,const TBCfgPacket *a){uint8_t raw[TB_CFG_RAW_MAX],wire[TB_CFG_WIRE_MAX];size_t n=tb_cfg_packet(raw,sizeof raw,a,true),w=tb_cfg_wrap(wire,sizeof wire,raw,n,true);CHECK(w);return Event(from,[NSData dataWithBytes:wire length:w]);}
static BOOL Send(NSData *wire){
 if(Refuse)return NO;
 uint8_t raw[TB_CFG_RAW_MAX];TBCfgPacket q,a;size_t n=tb_cfg_unwrap(wire.bytes,wire.length,raw,sizeof raw,false);
 CHECK(n&&tb_cfg_decode(raw,n,&q,false)&&wire.length<=491);BytesOut+=wire.length;
 int k=++Count[q.op];[Out addObject:wire];
 if(q.op==TB_OP_COMMIT)[Commits addObject:Drafts.pending[@"bytes"]?:NSData.data];
 if(q.op==TB_OP_COMMIT||q.op==TB_OP_RESET){   /* written down before it goes out, on the disk too */
  TIOBoardDraft *d=Drafts;CHECK([d.pending[@"kind"] isEqual:q.op==TB_OP_COMMIT?@"send":@"reset"]);
 }
 if(LoseRequest&&LoseRequest(&q,k))return YES;
 if(Before)Before(&q,k);
 if(Dead)return YES;
 if(!(Instead&&(memset(&a,0,sizeof a),a.op=q.op,a.sid=q.sid,a.seq=q.seq,Instead(&q,k,&a))))Ask(&q,&a);
 if(Dead)return YES;
 if(LoseReply&&LoseReply(&q,k))return YES;
 uint8_t data[TB_CFG_DATA_MAX];if(a.length){memcpy(data,a.data,a.length);a.data=data;}
 if(Change)Change(&q,k,&a,data);
 NSDictionary *e=ReplyEvent(PairA,&a);if(Inside)CHECK([Link consume:e]);else [Air addObject:e];return YES;
}
/* The settings of this run alone, in a file beside the drafts: two runs at once must not meet, and nothing stays behind. */
static NSURL *Folder;static NSUserDefaults *Defaults;static NSString *Suite;
static void Tidy(void){@autoreleasepool{chmod(Folder.path.fileSystemRepresentation,0700);[Defaults removePersistentDomainForName:Suite];[NSFileManager.defaultManager removeItemAtPath:Suite.stringByDeletingLastPathComponent error:nil];}}
static void Quiet(void){LoseRequest=LoseReply=nil;Before=nil;Instead=nil;Change=nil;Refuse=Inside=NO;Gate=Can=Allowed=YES;Update=NO;Peer=PairA;Disk.unreadable=Disk.writeFails=Disk.killFails=Mark.unreadable=Mark.writeFails=NO;CutAt=0;if(Dead||!Start.decided||!tbg_known(Start.d))Power();}
/* A new start of the app: nothing is left but the files. */
static void App(void){
 Air=[NSMutableArray new];Out=[NSMutableArray new];Commits=[NSMutableArray new];memset(Count,0,sizeof Count);BytesOut=Changes=0;
 Drafts=[[TIOBoardDraft alloc]initWithFolder:Folder defaults:Defaults];
 Link=[[TIOBoardLink alloc]initWithPeer:^{return Peer;} allowed:^{return Allowed;} can:^{return Can;} clock:^{return T;} send:^(NSData *w){return Send(w);} drafts:Drafts];
 Link.changed=^{Changes++;};
}
static void Forget(void){chmod(Folder.path.fileSystemRepresentation,0700);[NSFileManager.defaultManager removeItemAtURL:Folder error:nil];[Defaults removePersistentDomainForName:Suite];}
static void Fresh(void){Forget();memset(&Disk,0,sizeof Disk);memset(&Mark,0,sizeof Mark);Disk.len[0]=Disk.len[1]=-1;Early();Quiet();T+=1000;App();}
static void Step(void){T+=.25;NSArray *air=Air;Air=[NSMutableArray new];for(NSDictionary *e in air)CHECK([Link consume:e]);[Link tick];}
static void Run(void){int n=0;while(Link.busy){Step();CHECK(++n<2000,"never ends");}CHECK(Link.phase==TIOBoardPhaseIdle&&!Link.canCancel);for(int i=0;i<4;i++)Step();CHECK(!Link.busy);}

/* ---- layouts ---- */
static TIOBoardLayout Default(void){TIOBoardLayout l;tio_board_default(&l);return l;}
/* A layout whose record has `size` bytes: shortcuts on 4 x 4 pages, first at the sides, then in the second layer and on a hand-made Main. */
static TIOBoardLayout Sized(size_t size,unsigned variant){
 TIOBoardLayout l=Default();CHECK((size-TB_REC_MIN)%4==0);memset(l.left,0,sizeof l.left);memset(l.right,0,sizeof l.right);l.nl=l.nr=0;l.clock[0]=(uint8_t)(1+variant%7);
 size_t k=(size-TB_REC_MIN)/4;
 for(unsigned page=0;k;page++){
  TIOBoardPage *p;CHECK(page<11);
  if(page<6){int side=page%2?TIO_SIDE_LEFT:TIO_SIDE_RIGHT,i=tio_board_page_add(&l,side,TB_GRID_4X4);CHECK(i>=0);p=side==TIO_SIDE_LEFT?&l.left[i]:&l.right[i];}
  else if(page<10){p=&l.layer2[l.n2++];l.flags|=1u<<4;}else{p=&l.main_page;l.main_mode=1;memcpy(l.slot[0],(uint8_t[]){0},1);}
  p->grid=TB_GRID_4X4;p->status=TB_STATUS_TIME;k--;
  for(unsigned i=0;i<16&&k;i++,k--){TBBlock b={TB_BLK_SHORTCUT,(uint8_t)(i/4),(uint8_t)(i%4),1,1,(uint8_t)(1+(i+variant)%13)};CHECK(tio_board_block_put(p,&b,-1));}
 }
 return l;
}
static NSData *Bytes(TIOBoardLayout l){uint8_t r[TB_REC_MAX];unsigned code;size_t off,n=tio_board_encode(&l,0,r,&code,&off);CHECK(n,"code %u at %zu",code,off);return [NSData dataWithBytes:r length:n];}
static BOOL Same(NSData *a,NSData *b){return tio_board_same(a.bytes,a.length,b.bytes,b.length);}
static BOOL Holds(TIOBoardLayout l){return Same(Held(),Bytes(l));}
static BOOL Drafted(TIOBoardLayout l){TIOBoardLayout d=Drafts.draft;return !memcmp(&d,&l,sizeof l);}
static void Draft(TIOBoardLayout l){[Drafts setDraft:&l];}
static void Read(TIOBoardOutcome is){CHECK([Link read]);Run();CHECK(Link.outcome==is,"outcome %ld",(long)Link.outcome);}
static void Press(TIOBoardOutcome is){CHECK([Link sendDraft:NO],"question %ld",(long)Link.question);Run();CHECK(Link.outcome==is,"outcome %ld",(long)Link.outcome);}
static void ResetIt(TIOBoardOutcome is){CHECK([Link reset]);Run();CHECK(Link.outcome==is,"outcome %ld",(long)Link.outcome);}
/* The glasses hold a, the phone knows it and has b unsent. */
static void Ready(TIOBoardLayout a,TIOBoardLayout b){Fresh();Draft(a);Press(TIOBoardOutcomeSaved);Draft(b);CHECK([Drafts flush]);App();}

static void RoundTrips(void){
 static const size_t sizes[]={46,206,210,302,454,794};
 for(unsigned i=0;i<6;i++){
  Case=[NSString stringWithFormat:@"%zu bytes",sizes[i]];Fresh();TIOBoardLayout l=Sized(sizes[i],i);CHECK(Bytes(l).length==sizes[i]);
  if(sizes[i]==794){l.beyond_l2[0]=TB_BEYOND_LIST;l.clock[3]|=2;}   /* parts that no page offers */
  Read(TIOBoardOutcomeNone);CHECK(Drafts.builtIn);Draft(l);
  CHECK([Link sendDraft:NO]&&Link.busy&&Link.canCancel&&Link.work==TIOBoardWorkSend&&Link.phase==TIOBoardPhaseSending&&![Link read]&&![Link reset]&&![Link sendDraft:YES]);
  NSUInteger chunks=(sizes[i]+207)/208,last=0;CHECK(Link.steps==chunks+2);BOOL checking=NO;
  while(Link.busy){CHECK(Link.step>=last&&Link.step<=Link.steps);last=Link.step;checking|=Link.phase==TIOBoardPhaseChecking&&!Link.canCancel&&last==chunks+2;Step();}
  CHECK(checking&&Link.outcome==TIOBoardOutcomeSaved&&Holds(l)&&!Drafts.differs&&!Drafts.pending&&Drafts.generation==1&&Link.guard.state==TIOBoardGuardNormal);
  CHECK(Count[TB_OP_QUERY]==2&&Count[TB_OP_BEGIN]==1&&Count[TB_OP_CHUNK]==(int)chunks&&Count[TB_OP_COMMIT]==1&&!Count[TB_OP_ABORT]);
  CHECK(![Link sendDraft:NO]&&!Link.busy,"nothing to send");
  /* another phone reads it, changes one tile and sends it; everything else comes back */
  Forget();App();Read(TIOBoardOutcomeNone);CHECK(Drafted(l)&&!Drafts.differs&&Drafts.generation==1&&Count[TB_OP_GET]==(int)chunks);
  TIOBoardLayout m=Drafts.draft;if(m.nr)m.right[0].block[0].arg=m.right[0].block[0].arg%13+1;else m.soon=5;
  Draft(m);Press(TIOBoardOutcomeSaved);CHECK(Holds(m));Power();CHECK(Holds(m));Forget();App();Read(TIOBoardOutcomeNone);CHECK(Drafted(m));
  if(m.nr)m.right[0].block[0].arg=l.right[0].block[0].arg;else m.soon=l.soon;CHECK(!memcmp(&m,&l,sizeof l));
  CHECK([Link reset]&&Link.phase==TIOBoardPhaseChecking&&!Link.canCancel);Run();
  CHECK(Link.outcome==TIOBoardOutcomeResetDone&&Link.work==TIOBoardWorkReset&&!Held().length&&Drafted(Default())&&Drafts.builtIn&&!Drafts.pending&&Drafts.generation==3);
 }
 Case=@"counter wraps";Fresh();OtherSends(Bytes(Sized(46,1)));Disk.data[0][4]=Disk.data[0][5]=Disk.data[0][6]=Disk.data[0][7]=0xff;
 tb_file_seal(Disk.data[0],UINT32_MAX,46);Power();CHECK(Block.file_gen==UINT32_MAX);
 Read(TIOBoardOutcomeNone);Draft(Sized(210,2));Press(TIOBoardOutcomeSaved);CHECK(Drafts.generation==1&&Block.file_gen==1);ResetIt(TIOBoardOutcomeResetDone);CHECK(Drafts.generation==2);
}

/* What this phone says of its last press, against what the glasses hold and use. */
static void Truth(void){
 if(Dead)Power();
 NSData *held=Held();BOOL mine=NO;for(NSData *c in Commits)mine|=[c isEqual:held];
 TIOBoardOutcome o=Link.outcome;
 if(o==TIOBoardOutcomeUnknown){CHECK(Drafts.pending);return;}
 if(o!=TIOBoardOutcomeNotReady)CHECK(!Drafts.pending,"outcome %ld",(long)o);
 if(Link.work==TIOBoardWorkSend){
  if(o==TIOBoardOutcomeSaved){CHECK(Same(held,Bytes(Drafts.draft)),"said saved, but it is not there");if(Runs())CHECK(InUse()||Start.rec.layout==TBG_LAY_NONE,"said saved, but it is set aside");}
  else if(o==TIOBoardOutcomeNotInUse)CHECK(Same(held,Bytes(Drafts.draft))&&!InUse(),"said not in use");
  else if(o!=TIOBoardOutcomeNotReady)CHECK(!mine,"outcome %ld for a stored layout",(long)o);
 }
 if(Link.work==TIOBoardWorkReset&&o==TIOBoardOutcomeResetDone)CHECK(!held.length);
}
/* Later: everything works again, and the app was closed in between. */
static void Later(void){
 Quiet();Disk.unreadable=NO;NSDictionary *open=Drafts.pending;BOOL there=[Held() isEqual:open[@"bytes"]],reset=[open[@"kind"] isEqual:@"reset"];
 App();CHECK([Link read]&&(!open||Link.phase==TIOBoardPhaseChecking));Run();CHECK(!Drafts.pending);
 if(open&&!reset)CHECK(Link.outcome==(there?TIOBoardOutcomeSaved:TIOBoardOutcomeNotSaved),"outcome %ld",(long)Link.outcome);
 if(open&&reset)CHECK(Link.outcome==(Held().length?TIOBoardOutcomeNotSaved:TIOBoardOutcomeResetDone),"outcome %ld",(long)Link.outcome);
}
static void Losses(void){
 TIOBoardLayout a=Sized(206,1),b=Sized(454,2);
 for(int op=0;op<TB_OPS;op++)for(int nth=1;nth<=3;nth++)for(int way=0;way<4;way++)for(int work=TIOBoardWorkRead;work<=TIOBoardWorkReset;work++){
  if(op==TB_OP_ABORT||(op!=TB_OP_CHUNK&&op!=TB_OP_GET&&nth>1))continue;
  Case=[NSString stringWithFormat:@"op %d nth %d way %d work %d",op,nth,way,work];
  Ready(work==TIOBoardWorkRead?b:a,work==TIOBoardWorkRead?Default():b);__block int seen=0;
  if(work==TIOBoardWorkRead){[Drafts setDraft:&b];[Drafts flush];App();}
  BOOL(^lose)(const TBCfgPacket *,int)=^BOOL(const TBCfgPacket *q,int k){if(q->op!=op||k<nth)return NO;seen++;return way>1||k==nth;};   /* way 0, 1: once; 2, 3: from then on */
  if(way&1)LoseReply=lose;else LoseRequest=lose;
  CHECK(work==TIOBoardWorkRead?[Link read]:work==TIOBoardWorkSend?[Link sendDraft:NO]:[Link reset]);Run();
  BOOL uses=op==TB_OP_QUERY||(work==TIOBoardWorkRead?op==TB_OP_GET:work==TIOBoardWorkSend?op==TB_OP_BEGIN||op==TB_OP_CHUNK||op==TB_OP_COMMIT:op==TB_OP_RESET);
  CHECK(uses==(seen>0));CHECK(Count[TB_OP_RESET]<=1);
  if(op==TB_OP_COMMIT&&work==TIOBoardWorkSend){NSMutableArray *c=[NSMutableArray new];for(NSData *w in Out){uint8_t raw[240];if(tb_cfg_unwrap(w.bytes,w.length,raw,240,false)&&raw[5]==TB_OP_COMMIT)[c addObject:w];}CHECK(c.count==2&&[c[0] isEqual:c[1]],"the second COMMIT is another packet");}
  Truth();TIOBoardOutcome good=work==TIOBoardWorkRead?TIOBoardOutcomeNone:work==TIOBoardWorkSend?TIOBoardOutcomeSaved:TIOBoardOutcomeResetDone,is=Link.outcome;
  if(!uses||way<2){
   if(op==TB_OP_RESET&&uses&&way==0)CHECK(is==TIOBoardOutcomeNotSaved);else CHECK(is==good,"outcome %ld",(long)is);
  }else if(op==TB_OP_COMMIT)CHECK(is==(way==2?TIOBoardOutcomeNotSaved:TIOBoardOutcomeSaved),"outcome %ld",(long)is);
  else if(op==TB_OP_RESET)CHECK(is==(way==2?TIOBoardOutcomeNotSaved:TIOBoardOutcomeResetDone));
  else CHECK(is==TIOBoardOutcomeNoAnswer,"outcome %ld",(long)is);
  Later();
 }
}
/* How long the phone waits before it sends again, or after a RESET asks what became of it: a save may take the glasses longer. */
static void Waits(void){
 static const struct{int op,then;double wait;}row[]={{TB_OP_QUERY,TB_OP_QUERY,3},{TB_OP_BEGIN,TB_OP_BEGIN,3},{TB_OP_CHUNK,TB_OP_CHUNK,3},{TB_OP_COMMIT,TB_OP_COMMIT,5},{TB_OP_RESET,TB_OP_QUERY,5}};
 for(unsigned i=0;i<sizeof row/sizeof *row;i++){
  int op=row[i].op;Case=[NSString stringWithFormat:@"wait after op %d",op];Ready(Sized(46,1),Sized(206,2));LoseReply=^BOOL(const TBCfgPacket *q,int k){return q->op==op&&k==1;};
  CHECK(op==TB_OP_RESET?[Link reset]:[Link sendDraft:NO]);int n=0;while(!Count[op]){Step();CHECK(++n<99);}
  double sent=T;int then=Count[row[i].then];while(Count[row[i].then]==then){Step();CHECK(++n<99);}
  CHECK(T-sent>=row[i].wait&&T-sent<=row[i].wait+.25,"%.2f s",T-sent);Run();Truth();
 }
}
/* Every result at every step, given by glasses that did not do what they were asked. */
static void Refusals(void){
 enum{N=TIOBoardOutcomeNone,OK=TIOBoardOutcomeSaved,PF=TIOBoardOutcomePhoneFault,FA=TIOBoardOutcomeFailed,BU=TIOBoardOutcomeBusy,DA=TIOBoardOutcomeDamaged,ST=TIOBoardOutcomeStorage,BL=TIOBoardOutcomeBlocked,OFF=TIOBoardOutcomeBoardOff,RE=TIOBoardOutcomeRefused,NS=TIOBoardOutcomeNotSaved,RD=TIOBoardOutcomeResetDone};
 struct{int op,result;uint32_t a,b;int once,always;}row[]={   /* the outcome when it happens once, and each time */
  {TB_OP_QUERY,TB_R_INVALID,0,0,PF,PF},{TB_OP_QUERY,TB_R_BUSY,0,0,BU,BU},{TB_OP_QUERY,TB_R_STORAGE,0,0,OK,ST},{TB_OP_QUERY,TB_R_BLOCKED,0,0,BL,BL},{TB_OP_QUERY,TB_R_CRC,0,0,FA,FA},
  {TB_OP_BEGIN,TB_R_INVALID,0,0,PF,PF},{TB_OP_BEGIN,TB_R_SESSION,0,0,OK,FA},{TB_OP_BEGIN,TB_R_STORAGE,0,0,ST,ST},{TB_OP_BEGIN,TB_R_BLOCKED,0,0,BL,BL},{TB_OP_BEGIN,TB_R_BLOCKED,1,0,OFF,OFF},{TB_OP_BEGIN,TB_R_OK,3,0,OK,DA},
  {TB_OP_CHUNK,TB_R_INVALID,0,0,PF,PF},{TB_OP_CHUNK,TB_R_SESSION,0,0,OK,FA},{TB_OP_CHUNK,TB_R_ORDER,0,0,OK,DA},{TB_OP_CHUNK,TB_R_ORDER,9999,0,OK,DA},{TB_OP_CHUNK,TB_R_BLOCKED,0,0,BL,BL},{TB_OP_CHUNK,TB_R_OK,7,0,OK,DA},
  {TB_OP_COMMIT,TB_R_INVALID,0,0,PF,PF},{TB_OP_COMMIT,TB_R_SESSION,0,0,OK,FA},{TB_OP_COMMIT,TB_R_ORDER,0,0,OK,DA},{TB_OP_COMMIT,TB_R_CRC,0,0,OK,DA},{TB_OP_COMMIT,TB_R_RECORD,TB_CHK_COUNTS,27,RE,RE},
  {TB_OP_COMMIT,TB_R_STORAGE,0,0,ST,ST},{TB_OP_COMMIT,TB_R_STORAGE,0,1,NS,NS},{TB_OP_COMMIT,TB_R_BLOCKED,0,0,BL,BL},{TB_OP_COMMIT,TB_R_BLOCKED,1,0,OFF,OFF},{TB_OP_COMMIT,TB_R_OK,77,0,NS,NS},
  {TB_OP_RESET,TB_R_INVALID,0,0,PF,PF},{TB_OP_RESET,TB_R_SESSION,0,0,RD,FA},{TB_OP_RESET,TB_R_STORAGE,0,0,ST,ST},{TB_OP_RESET,TB_R_STORAGE,0,1,NS,NS},{TB_OP_RESET,TB_R_BLOCKED,0,0,BL,BL},
  {TB_OP_GET,TB_R_INVALID,0,0,N,FA},{TB_OP_GET,TB_R_SESSION,0,0,N,FA},{TB_OP_GET,TB_R_BLOCKED,0,0,BL,BL},{TB_OP_GET,TB_R_OK,0,46,N,FA},{TB_OP_GET,TB_R_OK,0,454,N,FA},
 };
 TIOBoardLayout a=Sized(454,1),b=Sized(454,2);
 for(unsigned i=0;i<sizeof row/sizeof *row;i++)for(int always=0;always<2;always++)for(int nth=1;nth<=(row[i].op==TB_OP_CHUNK||row[i].op==TB_OP_GET?3:1);nth++){
  Case=[NSString stringWithFormat:@"row %u always %d nth %d",i,always,nth];int op=row[i].op,result=row[i].result;uint32_t ra=row[i].a,rb=row[i].b;Ready(a,b);
  Instead=^BOOL(const TBCfgPacket *q,int k,TBCfgPacket *r){if(q->op!=op||k<nth||(!always&&k>nth))return NO;r->result=(uint8_t)result;r->a=ra;r->b=rb;return YES;};
  if(op==TB_OP_GET){CHECK([Link read]);}else CHECK(op==TB_OP_RESET?[Link reset]:[Link sendDraft:NO]);
  Run();int want=always?row[i].always:row[i].once;CHECK((int)Link.outcome==want,"outcome %ld, not %d",(long)Link.outcome,want);CHECK((int)Link.result==(want==OK||want==RD||want==NS||want==N?0:result)||(result==TB_R_OK));
  if(want==RE)CHECK(Link.code==TB_CHK_COUNTS&&Link.offset==27);
  CHECK(want==OK?Holds(b):want==RD?!Held().length:Holds(a));Truth();
  if(op!=TB_OP_RESET||want!=RD)CHECK(Drafted(b),"a failure changed the draft");
  Later();
 }
 /* BLOCKED for each of the three works: a page tells them apart by work */
 for(int work=TIOBoardWorkRead;work<=TIOBoardWorkReset;work++){
  Case=[NSString stringWithFormat:@"blocked, work %d",work];Ready(a,b);Gate=NO;CHECK(work==TIOBoardWorkRead?[Link read]:work==TIOBoardWorkSend?[Link sendDraft:NO]:[Link reset]);Run();CHECK(Link.outcome==TIOBoardOutcomeBlocked&&(int)Link.work==work&&Link.result==TB_R_BLOCKED);
 }
 Case=@"order, resumed";Ready(a,b);Instead=^BOOL(const TBCfgPacket *q,int k,TBCfgPacket *r){if(q->op!=TB_OP_CHUNK||k!=3)return NO;r->result=TB_R_ORDER;r->a=208;return YES;};
 Block.session.last_len=0;CHECK([Link sendDraft:NO]);Before=^(const TBCfgPacket *q,int k){if(q->op==TB_OP_CHUNK&&k==4){CHECK(q->a==208);Block.session.received=208;Block.session.last_len=0;}};Run();CHECK(Link.outcome==TIOBoardOutcomeSaved&&Count[TB_OP_QUERY]==1&&Count[TB_OP_CHUNK]==5&&Holds(b));
 for(int k=0;k<4;k++){   /* a piece that is too short, or of a layout with another length: read again from the start, once */
  Case=[NSString stringWithFormat:@"odd piece %d",k];Ready(a,b);
  Change=^(const TBCfgPacket *q,int n,TBCfgPacket *r,uint8_t *d){(void)d;if(q->op!=TB_OP_GET||(k<2?n!=2:n<2))return;if(k&1)r->length--;else r->b+=4;};
  Read(k<2?TIOBoardOutcomeNone:TIOBoardOutcomeFailed);CHECK(Count[TB_OP_QUERY]==2&&Drafted(b)&&Same(Drafts.base,Bytes(a)));
 }
 Case=@"older firmware";for(int k=0;k<2;k++){Ready(a,b);Change=^(const TBCfgPacket *q,int n,TBCfgPacket *r,uint8_t *d){(void)n;(void)d;if(q->op==TB_OP_QUERY)r->c=k?(400u|2u<<16):(1024u|1u<<16);};Press(TIOBoardOutcomeNeedsFirmware);CHECK(!Count[TB_OP_BEGIN]);}
}
static void Storage(void){
 TIOBoardLayout a=Sized(206,1),b=Sized(302,2);
 Case=@"store not mounted yet";Ready(a,b);Disk.unreadable=YES;Power();double from=T;CHECK([Link sendDraft:NO]);while(Count[TB_OP_QUERY]<2){Step();if(T>from+5)Disk.unreadable=NO;CHECK(T<from+12);}CHECK(T>=from+10);Run();CHECK(Link.outcome==TIOBoardOutcomeSaved&&Holds(b));
 Case=@"store never there";Ready(a,b);Disk.unreadable=YES;Power();Read(TIOBoardOutcomeStorage);CHECK(!Drafts.builtIn&&Drafted(b)&&Count[TB_OP_QUERY]==2);
 Case=@"write fails";Ready(a,b);Disk.writeFails=YES;Press(TIOBoardOutcomeStorage);CHECK(Holds(a)&&Drafts.differs);Truth();
 Case=@"write and kill fail";Ready(a,b);Disk.writeFails=Disk.killFails=YES;Press(TIOBoardOutcomeNotSaved);CHECK(Holds(a));Truth();
 Case=@"disk gone after a save that failed";Ready(a,b);Disk.writeFails=Disk.killFails=YES;Before=^(const TBCfgPacket *q,int k){(void)k;if(q->op==TB_OP_QUERY&&Count[TB_OP_COMMIT])Disk.unreadable=YES;};
 Press(TIOBoardOutcomeUnknown);CHECK(Drafts.pending&&Count[TB_OP_QUERY]==3);Later();CHECK(Drafted(b)&&Drafts.differs);
 /* the COMMIT is stored, its answer is lost, and by the time of the second copy ... */
 for(int k=0;k<3;k++){
  Case=[NSString stringWithFormat:@"second copy refused, %d",k];Ready(a,b);
  LoseReply=^BOOL(const TBCfgPacket *q,int n){return q->op==TB_OP_COMMIT&&n==1;};
  if(k==2)Disk.killFails=Disk.writeFails=YES;
  Before=^(const TBCfgPacket *q,int n){if(q->op!=TB_OP_COMMIT||n!=2)return;if(k==0)Gate=NO;if(k==1)CHECK(OtherQuery());if(k==2)Disk.writeFails=NO;};
  CHECK([Link sendDraft:NO]);Run();CHECK(Link.outcome==(k==0?TIOBoardOutcomeUnknown:k==1?TIOBoardOutcomeSaved:TIOBoardOutcomeNotSaved),"outcome %ld",(long)Link.outcome);Truth();CHECK(k==2?Holds(a):Holds(b));Later();
 }
 Case=@"the store is lost and starts over with a number seen before";Ready(a,b);Disk.len[0]=Disk.len[1]=-1;Power();OtherSends(Bytes(Sized(210,5)));CHECK(Drafts.generation==Block.file_gen);
 Press(TIOBoardOutcomeChangedOnGlasses);CHECK(Link.question==TIOBoardQuestionTwoLayouts);
}
static void PendingNotWritten(void){
 TIOBoardLayout a=Sized(206,1),b=Sized(302,2);
 Case=@"no record of the COMMIT";Ready(a,b);(void)Drafts.client;CHECK([Drafts flush]);
 Before=^(const TBCfgPacket *q,int k){(void)k;if(q->op==TB_OP_CHUNK)chmod(Folder.path.fileSystemRepresentation,0500);};
 Press(TIOBoardOutcomePhoneFault);CHECK(!Count[TB_OP_COMMIT]&&Count[TB_OP_ABORT]==1&&Block.session.state==TB_SS_IDLE&&Holds(a)&&!Drafts.pending);
 chmod(Folder.path.fileSystemRepresentation,0700);Before=nil;Press(TIOBoardOutcomeSaved);
 Case=@"no record of the RESET";chmod(Folder.path.fileSystemRepresentation,0500);ResetIt(TIOBoardOutcomePhoneFault);CHECK(!Count[TB_OP_RESET]&&Holds(b)&&Drafted(b));chmod(Folder.path.fileSystemRepresentation,0700);
}
static void Sessions(void){
 TIOBoardLayout a=Sized(206,1),b=Sized(454,2),c=Sized(302,3);
 Case=@"late answer to the first QUERY";Ready(a,b);__block NSDictionary *late=nil;
 CHECK([Link sendDraft:NO]&&Air.count==1);late=Air[0];[Air removeAllObjects];while(Count[TB_OP_QUERY]<2)Step();
 CHECK(Air.count==1&&![Out[0] isEqual:Out[1]]);NSUInteger out=Out.count;CHECK([Link consume:late]&&Out.count==out,"took a dead token");Run();CHECK(Link.outcome==TIOBoardOutcomeSaved&&Count[TB_OP_QUERY]==2);
 Case=@"token too old";Ready(a,b);CHECK([Link sendDraft:NO]);while(Count[TB_OP_CHUNK]<2)Step();T+=111;NSArray *air=Air;Air=[NSMutableArray new];CHECK([Link consume:air[0]]);CHECK(Count[TB_OP_QUERY]==2&&Count[TB_OP_CHUNK]==2);Run();CHECK(Link.outcome==TIOBoardOutcomeSaved&&Holds(b));
 Case=@"the transfer of an app that was closed";Ready(a,b);CHECK([Link sendDraft:NO]);while(Count[TB_OP_CHUNK]<2)Step();CHECK(Block.session.state==TB_SS_TRANSFER);App();Press(TIOBoardOutcomeSaved);CHECK(Count[TB_OP_QUERY]==1);
 Case=@"another phone's transfer";Ready(a,b);uint32_t t=OtherQuery();TBCfgPacket r,q={.op=TB_OP_BEGIN,.sid=t,.seq=9,.a=46,.c=Block.file_gen};Ask(&q,&r);CHECK(!r.result);Press(TIOBoardOutcomeBusy);T+=121;Press(TIOBoardOutcomeSaved);
 /* another phone's layout is never replaced without a question */
 for(int answer=0;answer<2;answer++)for(int when=0;when<3;when++){
  Case=[NSString stringWithFormat:@"changed by another phone, %d, answer %d",when,answer];Ready(a,b);
  if(when==0)OtherSends(Bytes(c));
  else Before=^(const TBCfgPacket *p,int k){if(k==1&&p->op==(when==1?TB_OP_BEGIN:TB_OP_COMMIT)){if(when==2)Power();OtherSends(Bytes(c));}};   /* 2: the glasses restart in between */
  Press(TIOBoardOutcomeChangedOnGlasses);CHECK(Holds(c)&&Drafted(b)&&Link.question==TIOBoardQuestionTwoLayouts&&!Drafts.pending);
  int packets=Count[TB_OP_QUERY];CHECK(![Link sendDraft:NO]&&![Link sendDraft:YES]&&Count[TB_OP_QUERY]==packets,"sent without an answer");
  if(answer)[Drafts takeGlasses];else [Drafts keepPhone];CHECK(Link.question==TIOBoardQuestionNone&&Link.outcome==TIOBoardOutcomeNone&&Drafted(answer?c:b));
  if(answer)CHECK(![Link sendDraft:NO]);else{Press(TIOBoardOutcomeSaved);CHECK(Holds(b));}
 }
 Case=@"changed, nothing unsent here";Ready(a,a);OtherSends(Bytes(c));Read(TIOBoardOutcomeNone);CHECK(Drafted(c)&&Link.question==TIOBoardQuestionNone);
 Case=@"changed, read with unsent changes";Ready(a,b);OtherSends(Bytes(c));Read(TIOBoardOutcomeNone);CHECK(Drafted(b)&&Link.question==TIOBoardQuestionTwoLayouts);Read(TIOBoardOutcomeNone);CHECK(Link.question==TIOBoardQuestionTwoLayouts,"asked again at the next opening");
 Case=@"the other phone sent the same";Ready(a,b);OtherSends(Bytes(b));Press(TIOBoardOutcomeSaved);CHECK(!Count[TB_OP_BEGIN]&&!Drafts.differs);
 /* No answer to the COMMIT, and by the time the phone asks what became of it another phone has sent the same layout, or gone back to the
  * built-in one that is the draft here: the glasses hold the draft, whoever sent it. */
 for(int stored=0;stored<2;stored++)for(int then=0;then<4;then++){
  Case=[NSString stringWithFormat:@"no answer, then another phone, stored %d, %d",stored,then];TIOBoardLayout mine=then==3?Default():b;Ready(a,mine);
  BOOL(^lose)(const TBCfgPacket *,int)=^BOOL(const TBCfgPacket *q,int k){(void)k;return q->op==TB_OP_COMMIT;};if(stored)LoseReply=lose;else LoseRequest=lose;
  Before=^(const TBCfgPacket *q,int k){if(q->op!=TB_OP_QUERY||k!=2)return;Power();if(then<3){OtherSends(Bytes(then==1?c:b));if(then==2)SetAside();}else OtherResets();};
  Press(then==0?TIOBoardOutcomeSaved:then==1?TIOBoardOutcomeChangedOnGlasses:then==2?TIOBoardOutcomeNotInUse:TIOBoardOutcomeNone);Truth();CHECK(!Drafts.pending&&Drafted(mine)&&Drafts.differs==(then==1)&&Count[TB_OP_QUERY]==2);
  if(then==2){Quiet();Press(TIOBoardOutcomeSaved);CHECK(InUse()&&Holds(b));}
 }
 Case=@"the glasses fell back";Ready(a,b);Disk.len[0]=Disk.len[1]=-1;Power();CHECK(!Held().length);Press(TIOBoardOutcomeSaved);CHECK(Holds(b));
 Case=@"answers that are not ours";Ready(a,b);CHECK([Link sendDraft:NO]);
 while(Link.busy){
  T+=.25;NSArray *in=Air;Air=[NSMutableArray new];
  for(NSDictionary *e in in){
   uint8_t raw[240];TBCfgPacket p;NSData *w=e[@"message"][@"payload"];size_t n=tb_cfg_unwrap(w.bytes,w.length,raw,240,true);CHECK(n&&tb_cfg_decode(raw,n,&p,true));NSUInteger was=Out.count;
   CHECK([Link consume:Event(PairB,w)]&&Out.count==was,"another pair's");
   TBCfgPacket x=p;x.seq++;CHECK([Link consume:ReplyEvent(PairA,&x)]&&Out.count==was,"another number");
   x=p;x.sid=p.op==TB_OP_QUERY?0:p.sid+1;CHECK([Link consume:ReplyEvent(PairA,&x)]&&Out.count==was,"another token");
   x=p;x.op=p.op==TB_OP_COMMIT?TB_OP_CHUNK:TB_OP_COMMIT;CHECK([Link consume:ReplyEvent(PairA,&x)]&&Out.count==was,"another op");
   BOOL last=p.op==TB_OP_COMMIT;CHECK([Link consume:e]&&Out.count==was+!last);CHECK([Link consume:e]&&Out.count==was+!last,"counted twice");
  }
  [Link tick];
 }
 CHECK(Link.outcome==TIOBoardOutcomeSaved&&Holds(b)&&Count[TB_OP_COMMIT]==1);
 Case=@"answers within the send call";Ready(a,b);Inside=YES;Press(TIOBoardOutcomeSaved);CHECK(Holds(b));Read(TIOBoardOutcomeNone);ResetIt(TIOBoardOutcomeResetDone);
}
static void Leaving(void){
 TIOBoardLayout a=Sized(206,1),b=Sized(454,2);
 for(int work=TIOBoardWorkRead;work<=TIOBoardWorkReset;work++)for(int way=0;way<4;way++)for(int after=1;after<9;after++){   /* way 0: background, 1: link lost, 2: another pair, 3: cancel */
  Case=[NSString stringWithFormat:@"work %d way %d after %d",work,way,after];Ready(a,b);Read(TIOBoardOutcomeNone);App();
  CHECK(work==TIOBoardWorkRead?[Link read]:work==TIOBoardWorkSend?[Link sendDraft:NO]:[Link reset]);for(int i=1;i<after&&Link.busy;i++)Step();if(!Link.busy)break;
  BOOL out=Drafts.pending!=nil,can=Link.canCancel;NSUInteger sent=Out.count;CHECK(can==(work==TIOBoardWorkSend&&!out));
  if(way==0){[Link leave];Allowed=NO;}else if(way==1)Peer=nil;else if(way==2){Peer=PairB;}else [Link cancel];
  if(way==3){
   if(!can){CHECK(Link.busy);Run();continue;}
   CHECK(!Link.busy&&Link.outcome==TIOBoardOutcomeCancelled&&Count[TB_OP_ABORT]==(Count[TB_OP_BEGIN]?1:0));CHECK(Block.session.state!=TB_SS_TRANSFER&&Holds(a)&&Drafted(b));
   for(int i=0;i<4;i++)Step();CHECK(!Link.busy&&Link.outcome==TIOBoardOutcomeCancelled);continue;
  }
  if(way==0&&out){CHECK(Link.busy);Run();CHECK(Out.count==sent&&Link.outcome==(work==TIOBoardWorkSend?TIOBoardOutcomeSaved:TIOBoardOutcomeResetDone),"its answer still counts");continue;}
  if(way==0)CHECK(!Link.busy&&Link.outcome==TIOBoardOutcomeAppLeft);
  if(way==1){[Link tick];CHECK(!Link.busy&&Link.outcome==(out?TIOBoardOutcomeUnknown:TIOBoardOutcomeLinkLost)&&Drafted(b));}
  if(way==2){[Link tick];CHECK(!Link.busy&&Link.outcome==TIOBoardOutcomeNone&&Link.work==TIOBoardWorkNone&&Link.guard.state==TIOBoardGuardUnread&&Drafted(Default())&&!Drafts.pending&&!Drafts.base);Peer=PairA;[Link tick];CHECK(!!Drafts.pending==out);}
  CHECK(Out.count==sent);for(int i=0;i<30;i++)Step();CHECK(!Link.busy&&Out.count==sent,"something went out afterwards");Later();
 }
 Case=@"background, no answer";Ready(a,b);LoseReply=^BOOL(const TBCfgPacket *q,int k){(void)k;return q->op==TB_OP_COMMIT;};CHECK([Link sendDraft:NO]);while(!Drafts.pending)Step();[Link leave];Run();CHECK(Link.outcome==TIOBoardOutcomeUnknown&&Count[TB_OP_COMMIT]==1&&Count[TB_OP_QUERY]==1,"repeated from the background");Later();CHECK(Holds(b));
 Case=@"another pair at the tap";Ready(a,b);Peer=PairB;CHECK(![Link sendDraft:NO]&&!Out.count&&Drafted(Default()),"sent a draft that the page did not show");Peer=PairA;CHECK(![Link reset]&&!Out.count);
 Case=@"first pair at the tap";Forget();Peer=nil;App();Draft(b);Peer=PairA;[Link tick];CHECK(Drafted(b)&&!Out.count);Read(TIOBoardOutcomeNone);CHECK(Link.question==TIOBoardQuestionTwoLayouts);
 /* closed between COMMIT or RESET and its answer */
 for(int reset=0;reset<2;reset++)for(int stored=0;stored<2;stored++)for(int then=TIOBoardWorkRead;then<=TIOBoardWorkReset;then++){
  Case=[NSString stringWithFormat:@"app closed, reset %d stored %d then %d",reset,stored,then];Ready(a,b);LoseRequest=^BOOL(const TBCfgPacket *q,int k){(void)k;return !stored&&(q->op==TB_OP_COMMIT||q->op==TB_OP_RESET);};
  CHECK(reset?[Link reset]:[Link sendDraft:NO]);while(!Drafts.pending)Step();Quiet();App();CHECK(Drafts.pending);
  if(then==TIOBoardWorkRead)Read(!stored?TIOBoardOutcomeNotSaved:reset?TIOBoardOutcomeResetDone:TIOBoardOutcomeSaved);
  else if(then==TIOBoardWorkSend){Press(TIOBoardOutcomeSaved);CHECK(Holds(b)&&Count[TB_OP_BEGIN]==(stored&&!reset?0:1),"in the same press");}
  else{ResetIt(TIOBoardOutcomeResetDone);CHECK(!Held().length&&Count[TB_OP_RESET]==(stored&&reset?0:1)&&Drafted(Default()));}
  CHECK(!Drafts.pending);
 }
 Case=@"changed since a reset nobody confirmed";Ready(a,a);LoseReply=^BOOL(const TBCfgPacket *q,int k){(void)k;return q->op==TB_OP_RESET;};CHECK([Link reset]);while(!Drafts.pending)Step();App();Quiet();Draft(b);Read(TIOBoardOutcomeResetDone);CHECK(Drafted(b)&&Drafts.builtIn&&Drafts.differs,"lost what was arranged afterwards");
 Case=@"changed by another phone after a send nobody confirmed";Ready(a,b);CHECK([Link sendDraft:NO]);while(!Drafts.pending)Step();App();OtherSends(Bytes(Sized(454,6)));Read(TIOBoardOutcomeNone);CHECK(Link.question==TIOBoardQuestionTwoLayouts&&!Drafts.pending);
}
static void NothingGoesOut(void){
 for(int way=0;way<5;way++){
  Case=[NSString stringWithFormat:@"way %d",way];Ready(Sized(206,1),Sized(302,2));if(way==0)Can=NO;else if(way==1)Allowed=NO;else if(way==2)Peer=nil;else if(way==3)Peer=@"";else Refuse=YES;
  CHECK(![Link read]&&![Link sendDraft:NO]&&![Link sendDraft:YES]&&![Link reset]);[Link cancel];[Link leave];for(int i=0;i<50;i++)Step();CHECK(!BytesOut&&!Link.busy&&Link.outcome==TIOBoardOutcomeNone&&!Drafts.pending);
 }
 Case=@"firmware that is found out to be older";Ready(Sized(206,1),Sized(302,2));CHECK([Link sendDraft:NO]);Can=NO;NSUInteger n=Out.count;Run();CHECK(Out.count==n&&Link.outcome==TIOBoardOutcomeNeedsFirmware);
 Case=@"a draft that does not encode";Ready(Sized(206,1),Sized(302,2));TIOBoardLayout l=Sized(206,1);l.nr=4;Draft(l);CHECK(![Link sendDraft:NO]&&!Out.count&&Link.outcome==TIOBoardOutcomePhoneFault&&Link.code==TB_CHK_COUNTS&&Link.offset==TB_REC_NRIGHT&&Link.work==TIOBoardWorkSend);
}
static void Unreadable(void){
 TIOBoardLayout a=Sized(206,1),b=Sized(302,2);__block BOOL newer=YES;
 for(int way=0;way<2;way++){
  Case=[NSString stringWithFormat:@"a newer layout, %d",way];Ready(a,b);newer=YES;OtherSends(Bytes(Sized(206,4)));
  Change=^(const TBCfgPacket *q,int k,TBCfgPacket *r,uint8_t *d){(void)k;if(!newer||Held().length!=206)return;if(way==0&&q->op==TB_OP_GET&&!q->a)d[4]=3;if(way==1&&q->op==TB_OP_QUERY)r->b=1500;};
  if(way==0)Read(TIOBoardOutcomeForeign);else Press(TIOBoardOutcomeForeign);
  CHECK(Drafts.foreign&&Drafted(b)&&Link.question==TIOBoardQuestionForeign&&![Link sendDraft:NO]&&!Count[TB_OP_BEGIN]);
  OtherSends(Bytes(Sized(206,5)));CHECK([Link sendDraft:YES]);Run();CHECK(Link.outcome==TIOBoardOutcomeForeign&&!Count[TB_OP_BEGIN]&&Link.question==TIOBoardQuestionForeign,"the yes was for another layout");
  CHECK([Link sendDraft:YES]);Run();CHECK(Link.outcome==TIOBoardOutcomeSaved&&Holds(b)&&!Drafts.foreign&&Link.question==TIOBoardQuestionNone);
 }
 Case=@"a newer layout goes away";Ready(a,b);newer=YES;Change=^(const TBCfgPacket *q,int k,TBCfgPacket *r,uint8_t *d){(void)k;(void)r;if(newer&&q->op==TB_OP_GET)d[4]=3;};Read(TIOBoardOutcomeForeign);newer=NO;Read(TIOBoardOutcomeNone);CHECK(!Drafts.foreign&&Link.question==TIOBoardQuestionNone);Press(TIOBoardOutcomeSaved);
 Case=@"a newer layout, reset";Ready(a,b);newer=YES;Read(TIOBoardOutcomeNone);ResetIt(TIOBoardOutcomeResetDone);
}
/* Bit 19 of b in the answer to a QUERY says that Main can show the iPhone's song (TB_CFG_SONG); bits 20 to 23 have no meaning yet. Older
 * glasses set none of them, later ones may set more, and the length, the guard and the layout are read the same with and without them.
 * Every state of the glasses is read, and a layout sent and reset, with each bit alone and with all five; what the link says of the layout
 * and shows, the draft, the packets and what the glasses hold are the same. */
static NSString *Picture(void){
 TIOBoardGuard g=Link.guard;TIOBoardLayout d=Drafts.draft;NSMutableString *s=[NSMutableString new];
 [s appendFormat:@"outcome %ld question %ld result %u code %u at %zu step %lu/%lu guard %ld %u %u %u %u",(long)Link.outcome,(long)Link.question,Link.result,Link.code,Link.offset,(unsigned long)Link.step,(unsigned long)Link.steps,(long)g.state,g.off,g.count,g.cleanOff,g.retries];
 [s appendFormat:@" builtIn %d foreign %d differs %d pending %d changes %lu bytes %lu packets",Drafts.builtIn,Drafts.foreign,Drafts.differs,!!Drafts.pending,(unsigned long)Changes,(unsigned long)BytesOut];
 for(int op=0;op<TB_OPS;op++)[s appendFormat:@" %d",Count[op]];
 [s appendFormat:@" draft %@ base %@ held %@",[NSData dataWithBytes:&d length:sizeof d],Drafts.base,Held()];return s;
}
static void BitsToCome(void){
 static const uint32_t bits[]={0,1u<<19,1u<<20,1u<<21,1u<<22,1u<<23,31u<<19};enum{IN_USE,BUILT_IN,SET_ASIDE,OFF,NOT_KNOWN,STATES};
 _Static_assert(!((31u<<19)&(0xffffu|TBG_REP_SUSPENDED|TBG_REP_NOT_ON|TBG_REP_UNKNOWN)),"clear of the length and of the guard's bits");
 static const TIOBoardGuardState says[STATES]={TIOBoardGuardNormal,TIOBoardGuardNormal,TIOBoardGuardSetAside,TIOBoardGuardOff,TIOBoardGuardNotKnown};
 TIOBoardLayout a=Sized(206,1),b=Sized(302,2);
 for(int state=0;state<STATES;state++)for(int work=0;work<3;work++){
  NSArray *plain=nil;
  for(unsigned i=0;i<7;i++){
   Case=[NSString stringWithFormat:@"bits to come %06x, state %d, work %d",bits[i],state,work];
   if(state==BUILT_IN){Fresh();Draft(b);CHECK([Drafts flush]);App();}else Ready(a,b);
   if(state==SET_ASIDE)SetAside();if(state==OFF)SwitchOff();if(state==NOT_KNOWN)Early();
   __block int seen=0;uint32_t more=bits[i];
   Change=^(const TBCfgPacket *q,int k,TBCfgPacket *r,uint8_t *d){(void)k;(void)d;if(q->op!=TB_OP_QUERY||r->result)return;CHECK((r->b&31u<<19)==TB_CFG_SONG);r->b=(r->b&~(31u<<19))|more;seen++;};
   NSMutableArray *now=[NSMutableArray new];CHECK([Link read]);Run();[now addObject:Picture()];
   CHECK(seen&&Link.outcome==TIOBoardOutcomeNone&&Link.guard.state==says[state],"outcome %ld guard %ld",(long)Link.outcome,(long)Link.guard.state);
   if(work){CHECK(work==1?[Link sendDraft:NO]:[Link reset]);Run();[now addObject:Picture()];}
   if(!i)plain=now;else CHECK([now isEqual:plain],"\n%s\nwithout the bits:\n%s",[now componentsJoinedByString:@"\n"].UTF8String,[plain componentsJoinedByString:@"\n"].UTF8String);
  }
 }
}
/* Whether Main can show the iPhone's song: what the last good answer to a QUERY said, for as long as the glasses are the same pair. */
static void Song(void){
 TIOBoardLayout a=Sized(206,1),b=Sized(302,2);__block BOOL older=NO;
 void(^firmware)(void)=^{Change=^(const TBCfgPacket *q,int k,TBCfgPacket *r,uint8_t *d){(void)k;(void)d;if(older&&q->op==TB_OP_QUERY)r->b&=~TB_CFG_SONG;};};
 #define SONG(s) CHECK(Link.song==(s),"song %ld",(long)Link.song)
 Case=@"song, yes";Ready(a,b);SONG(TIOBoardSongNotKnown);Read(TIOBoardOutcomeNone);SONG(TIOBoardSongYes);
 Case=@"song, other firmware on the same glasses";firmware();older=YES;Read(TIOBoardOutcomeNone);SONG(TIOBoardSongNo);older=NO;Read(TIOBoardOutcomeNone);SONG(TIOBoardSongYes);
 Case=@"song, told by a send and by a reset";older=YES;Press(TIOBoardOutcomeSaved);SONG(TIOBoardSongNo);older=NO;ResetIt(TIOBoardOutcomeResetDone);SONG(TIOBoardSongYes);
 for(int was=0;was<2;was++){
  TIOBoardSong known=was?TIOBoardSongYes:TIOBoardSongNo;
  Case=[NSString stringWithFormat:@"song %d, no answer and a refusal say nothing",was];Ready(a,b);firmware();older=!was;Read(TIOBoardOutcomeNone);SONG(known);
  LoseReply=^BOOL(const TBCfgPacket *q,int k){(void)q;(void)k;return YES;};Read(TIOBoardOutcomeNoAnswer);SONG(known);LoseReply=nil;
  Change=^(const TBCfgPacket *q,int k,TBCfgPacket *r,uint8_t *d){(void)q;(void)k;(void)d;r->b^=TB_CFG_SONG;};Gate=NO;Read(TIOBoardOutcomeBlocked);SONG(known);Gate=YES;firmware();
  Case=[NSString stringWithFormat:@"song %d, out of range, then another pair",was];Peer=nil;[Link tick];SONG(known);Peer=PairA;[Link tick];SONG(known);
  Peer=PairB;[Link tick];SONG(TIOBoardSongNotKnown);Peer=PairA;[Link tick];SONG(TIOBoardSongNotKnown);Read(TIOBoardOutcomeNone);SONG(known);
 }
 #undef SONG
}
static void Guards(void){
 /* the glasses' word for every decision and record, read by the phone */
 for(unsigned d=TBG_ON;d<=TBG_ON_BUILTIN;d++)for(unsigned n=0;n<4*3*4*3*3*2;n++){
  TBGRecord rec={.count=n%4,.off=n/4%3,.clean_off=n/12%4,.retries=n/48%3,.layout=n/144%3};uint32_t length=n/432?302:0,says=tbg_report(d,&rec);
  Case=[NSString stringWithFormat:@"decision %u record %u",d,n];TIOBoardGuard g=TIOBoardGuardOf(length|(says&0xff0000),(says&0xff000000)|TB_REC_VERSION<<16|TB_CFG_CAP);
  if(!tbg_known(d)){CHECK(g.state==TIOBoardGuardNotKnown&&!g.off&&!g.count&&!g.cleanOff&&!g.retries);continue;}
  CHECK(g.off==rec.off&&g.count==rec.count&&g.cleanOff==rec.clean_off&&g.retries==rec.retries);
  CHECK(g.state==(!tbg_on(d)?(rec.off?TIOBoardGuardOff:TIOBoardGuardBackNextStart):length&&rec.layout==TBG_LAY_SUSPENDED?TIOBoardGuardSetAside:TIOBoardGuardNormal),"state %ld",(long)g.state);
 }
 TIOBoardLayout a=Sized(206,1),b=Sized(302,2);
 #define SAYS(s) do{TIOBoardGuard g=Link.guard,w=Says();CHECK(g.state==(s),"state %ld",(long)g.state);CHECK(g.state==w.state&&g.off==w.off&&g.count==w.count&&g.cleanOff==w.cleanOff&&g.retries==w.retries,"the glasses say state %ld count %u",(long)w.state,w.count);}while(0)
 Case=@"a start that hasn't cleared its count yet";Ready(a,b);Short();Short();CHECK(Guard().report==2u<<26);Press(TIOBoardOutcomeSaved);SAYS(TIOBoardGuardNormal);CHECK(Link.guard.count==2&&InUse());
 Case=@"set aside, the same layout";Ready(a,a);CHECK(Link.guard.state==TIOBoardGuardUnread);SetAside();Read(TIOBoardOutcomeNone);SAYS(TIOBoardGuardSetAside);CHECK(Drafted(a)&&Same(Drafts.base,Bytes(a))&&Link.question==TIOBoardQuestionNone);
 CHECK(![Link sendDraft:NO]&&Link.question==TIOBoardQuestionSameAgain&&!Count[TB_OP_BEGIN]&&!InUse());CHECK([Link sendDraft:YES]);Run();CHECK(Link.outcome==TIOBoardOutcomeSaved&&Count[TB_OP_COMMIT]==1&&Link.question==TIOBoardQuestionNone&&InUse()&&Holds(a));SAYS(TIOBoardGuardNormal);
 Power();CHECK(InUse()&&Holds(a));CHECK(![Link sendDraft:NO]&&Link.question==TIOBoardQuestionNone);
 Case=@"set aside, found out while sending";Ready(a,b);OtherSends(Bytes(b));SetAside();Press(TIOBoardOutcomeNone);CHECK(Link.question==TIOBoardQuestionSameAgain&&!Count[TB_OP_BEGIN]);CHECK([Link sendDraft:YES]);Run();CHECK(Link.outcome==TIOBoardOutcomeSaved&&InUse());
 Case=@"set aside, a changed layout";Ready(a,b);SetAside();Read(TIOBoardOutcomeNone);Press(TIOBoardOutcomeSaved);CHECK(InUse()&&Holds(b));SAYS(TIOBoardGuardNormal);
 Case=@"set aside, the question ends with a change";Ready(a,a);SetAside();Read(TIOBoardOutcomeNone);CHECK(![Link sendDraft:NO]&&Link.question==TIOBoardQuestionSameAgain);Draft(b);CHECK(Link.question==TIOBoardQuestionNone);Press(TIOBoardOutcomeSaved);CHECK(InUse());
 Case=@"set aside, reset";Ready(a,b);SetAside();ResetIt(TIOBoardOutcomeResetDone);SAYS(TIOBoardGuardNormal);CHECK(!Held().length&&Drafted(Default()));Power();CHECK(!Held().length&&Start.d==TBG_ON);
 Case=@"set aside, another phone";Ready(a,b);SetAside();Forget();App();Read(TIOBoardOutcomeNone);CHECK(Drafted(a)&&Link.guard.state==TIOBoardGuardSetAside);
 for(int way=0;way<3;way++){   /* the guard has not looked yet, can't read its files, can't write them */
  Case=[NSString stringWithFormat:@"not known, %d",way];Ready(a,b);if(way)Mark.unreadable=way==1,Mark.writeFails=way==2;if(way)Power();else Early();
  Read(TIOBoardOutcomeNone);SAYS(TIOBoardGuardNotKnown);CHECK(Same(Drafts.base,Bytes(a))&&Drafted(b));Press(TIOBoardOutcomeNotReady);ResetIt(TIOBoardOutcomeNotReady);CHECK(!Count[TB_OP_BEGIN]&&!Count[TB_OP_RESET]&&Holds(a)&&!Drafts.pending);
  if(way){Quiet();Power();}else Decide();CHECK(InUse());Press(TIOBoardOutcomeSaved);CHECK(InUse()&&Holds(b));
 }
 /* the way out of off: reset, a new start, send */
 for(int stored=0;stored<2;stored++){
  Case=[NSString stringWithFormat:@"off, stored %d",stored];Ready(a,b);if(!stored){ResetIt(TIOBoardOutcomeResetDone);Draft(b);CHECK([Drafts flush]);App();}
  SwitchOff();Read(TIOBoardOutcomeNone);SAYS(TIOBoardGuardOff);CHECK(Link.guard.off==TBG_OFF_CRASH&&Drafted(b)&&Drafts.builtIn==!stored);
  Press(TIOBoardOutcomeBoardOff);CHECK(!Count[TB_OP_BEGIN]&&!Drafts.pending);ResetIt(TIOBoardOutcomeResetDone);SAYS(TIOBoardGuardBackNextStart);CHECK(!Held().length&&Drafted(Default()));
  Draft(b);Press(TIOBoardOutcomeBoardOff);SAYS(TIOBoardGuardBackNextStart);ResetIt(TIOBoardOutcomeResetDone);SAYS(TIOBoardGuardBackNextStart);
  Power();CHECK(Runs());Draft(b);Press(TIOBoardOutcomeSaved);SAYS(TIOBoardGuardNormal);CHECK(InUse()&&Holds(b));Power();CHECK(InUse());
 }
 Case=@"off, and back by itself with the built-in layout";Ready(a,a);SwitchOff();for(int i=0;i<4;i++)Power();CHECK(Runs());Read(TIOBoardOutcomeNone);SAYS(TIOBoardGuardSetAside);
 /* the glasses start again in the middle of a send, and the board doesn't run or the guard hasn't looked */
 for(int op=TB_OP_BEGIN;op<=TB_OP_COMMIT;op++)for(int off=0;off<2;off++)for(int copy=0;copy<(op==TB_OP_COMMIT?2:1);copy++){   /* copy: the first COMMIT was stored, its answer lost */
  Case=[NSString stringWithFormat:@"new start before op %d, off %d copy %d",op,off,copy];Ready(a,b);LoseReply=^BOOL(const TBCfgPacket *q,int k){return copy&&q->op==TB_OP_COMMIT&&k==1;};
  Before=^(const TBCfgPacket *q,int k){if(q->op!=op||k!=1+copy)return;if(off)SwitchOff();else Early();};
  CHECK([Link sendDraft:NO]);Run();Truth();TIOBoardOutcome is=Link.outcome;
  if(!copy)CHECK(is==(op==TB_OP_CHUNK?(off?TIOBoardOutcomeBoardOff:TIOBoardOutcomeNotReady):TIOBoardOutcomeBoardOff)&&Holds(a)&&!Drafts.pending,"outcome %ld",(long)is);
  else{CHECK(is==(off?TIOBoardOutcomeSaved:TIOBoardOutcomeNotReady)&&Holds(b)&&!!Drafts.pending==!off,"outcome %ld",(long)is);if(off)CHECK(Link.guard.state==TIOBoardGuardOff);}
  if(off)continue;
  Decide();if(copy)Read(TIOBoardOutcomeSaved);else Press(TIOBoardOutcomeSaved);CHECK(InUse()&&Holds(b));
 }
 /* the layout is stored, the guard's record is not */
 Case=@"stored, not in use";Ready(a,b);SetAside();Mark.writeFails=YES;Press(TIOBoardOutcomeNotInUse);Truth();SAYS(TIOBoardGuardSetAside);CHECK(Holds(b)&&!Drafts.pending&&!Drafts.differs&&Drafts.generation==2&&Link.question==TIOBoardQuestionNone);
 Mark.writeFails=NO;Press(TIOBoardOutcomeSaved);Truth();CHECK(Count[TB_OP_COMMIT]==2&&InUse());
 Case=@"reset, but still set aside";SetAside();Mark.writeFails=YES;ResetIt(TIOBoardOutcomeFailed);CHECK(!Held().length&&Drafts.builtIn&&!Drafts.pending&&Drafts.generation==4&&Drafted(b));SAYS(TIOBoardGuardNormal);Mark.writeFails=NO;ResetIt(TIOBoardOutcomeResetDone);CHECK(Drafted(Default()));SAYS(TIOBoardGuardNormal);
 /* The first layout ever. The glasses don't say afterwards that it waits for the next start: nothing was set aside. */
 Case=@"the first layout, not in use before the next start";Fresh();Draft(b);Mark.writeFails=YES;Press(TIOBoardOutcomeNotInUse);SAYS(TIOBoardGuardNormal);CHECK(Holds(b)&&!InUse());App();Read(TIOBoardOutcomeNone);CHECK(!Drafts.differs&&![Link sendDraft:NO]&&Link.question==TIOBoardQuestionNone);Mark.writeFails=NO;Power();CHECK(InUse()&&Holds(b));
 /* and the answer to that COMMIT is lost: its second copy is refused */
 for(int then=0;then<3;then++){
  Case=[NSString stringWithFormat:@"found set aside afterwards, %d",then];Ready(a,b);SetAside();Mark.writeFails=YES;LoseReply=^BOOL(const TBCfgPacket *q,int k){return q->op==TB_OP_COMMIT&&k==1;};
  if(then==0){Press(TIOBoardOutcomeNotInUse);CHECK(!Drafts.differs&&Count[TB_OP_COMMIT]==2);Truth();SAYS(TIOBoardGuardSetAside);Quiet();Press(TIOBoardOutcomeSaved);CHECK(InUse());continue;}
  CHECK([Link sendDraft:NO]);while(!Drafts.pending)Step();Quiet();App();
  if(then==1){Read(TIOBoardOutcomeNotInUse);CHECK(!Drafts.differs&&!Drafts.pending);Truth();Press(TIOBoardOutcomeSaved);}
  else{Press(TIOBoardOutcomeSaved);CHECK(Count[TB_OP_COMMIT]==1,"sent again in the same press");}
  CHECK(InUse());
 }
 for(int lost=0;lost<2;lost++){
  Case=[NSString stringWithFormat:@"off, a reset the guard did not store, lost %d",lost];Ready(a,b);SwitchOff();Mark.writeFails=YES;LoseReply=^BOOL(const TBCfgPacket *q,int k){(void)k;return lost&&q->op==TB_OP_RESET;};
  ResetIt(TIOBoardOutcomeFailed);CHECK(!Drafts.pending&&Count[TB_OP_RESET]==1&&Drafted(b)&&Drafts.builtIn&&!Held().length);SAYS(TIOBoardGuardOff);Quiet();ResetIt(TIOBoardOutcomeResetDone);SAYS(TIOBoardGuardBackNextStart);
 }
 Case=@"not known while settling";Ready(a,b);LoseReply=^BOOL(const TBCfgPacket *q,int k){(void)k;return q->op==TB_OP_COMMIT;};Before=^(const TBCfgPacket *q,int k){if(q->op==TB_OP_QUERY&&k==2)Early();};
 Press(TIOBoardOutcomeNotReady);CHECK(Drafts.pending);App();Before=nil;Read(TIOBoardOutcomeNotReady);CHECK(Drafts.pending);Decide();Read(TIOBoardOutcomeSaved);CHECK(InUse());
}
/* The power goes at each write of a COMMIT and a RESET. The phone gets no answer; after the next start it finds out what is there. */
static void Cuts(void){
 TIOBoardLayout a=Sized(206,1),b=Sized(454,2);enum{NOTHING,USED,ASIDE,OFF,STATES};
 static const unsigned writes[STATES][2]={{3,2},{1,2},{3,3},{0,3}};   /* of a send and of a reset: the layout, the guard's record if it changes, and zeros over the older layout if that was not checked */
 for(int state=0;state<STATES;state++)for(int work=state==OFF?TIOBoardWorkReset:TIOBoardWorkSend;work<=TIOBoardWorkReset;work++)for(unsigned how=BEFORE;how<=AFTER;how++)for(unsigned at=1;;at++){
  Case=[NSString stringWithFormat:@"state %d work %d cut %u at write %u",state,work,how,at];if(state==NOTHING){Fresh();Draft(b);}else Ready(a,b);if(state==ASIDE)SetAside();if(state==OFF)SwitchOff();
  int op=work==TIOBoardWorkSend?TB_OP_COMMIT:TB_OP_RESET;Before=^(const TBCfgPacket *q,int k){if(q->op==op&&k==1){CutAt=at;CutHow=how;}};
  CHECK(work==TIOBoardWorkSend?[Link sendDraft:NO]:[Link reset]);Run();
  if(!Dead){CHECK(at-1==writes[state][work==TIOBoardWorkReset],"%u writes",at-1);CHECK(Link.outcome==(work==TIOBoardWorkSend?TIOBoardOutcomeSaved:TIOBoardOutcomeResetDone));break;}
  CHECK(Link.outcome==TIOBoardOutcomeUnknown&&Drafts.pending);Quiet();App();BOOL there=work==TIOBoardWorkSend?Holds(b):!Held().length;
  CHECK(there==(at>1||how==AFTER)||(state==NOTHING&&work==TIOBoardWorkReset),"the layout file comes first");CHECK([Link read]);Run();TIOBoardOutcome is=Link.outcome;Truth();
  if(work==TIOBoardWorkSend)CHECK(is==(!there?TIOBoardOutcomeNotSaved:InUse()?TIOBoardOutcomeSaved:TIOBoardOutcomeNotInUse),"outcome %ld",(long)is);
  else CHECK(is==(Block.file_gen==(state==NOTHING?0:1)?TIOBoardOutcomeNotSaved:Start.rec.off?TIOBoardOutcomeFailed:TIOBoardOutcomeResetDone),"outcome %ld",(long)is);
  if(state==ASIDE&&work==TIOBoardWorkSend&&there)CHECK((is==TIOBoardOutcomeNotInUse)==(at==1||(at==2&&how!=AFTER)),"set aside until the guard's record is written");
  /* and from there everything can be put right */
  if(!Runs()){ResetIt(TIOBoardOutcomeResetDone);Power();}
  Draft(b);if([Link sendDraft:NO]){Run();CHECK(Link.outcome==TIOBoardOutcomeSaved,"outcome %ld",(long)Link.outcome);}CHECK(InUse()&&Holds(b));Power();CHECK(InUse()&&Holds(b));
 }
}
static void Forms(void){
 Case=@"forms";Fresh();TBCfgPacket a={.op=TB_OP_QUERY,.seq=1,.sid=2};NSDictionary *e=ReplyEvent(PairA,&a);CHECK(TIOBoardIsReply(e)&&[Link consume:e]&&!Out.count);
 NSData *w=e[@"message"][@"payload"];uint8_t raw[240],own[492];TBCfgPacket q={.op=TB_OP_QUERY,.seq=1};size_t n=tb_cfg_packet(raw,240,&q,false);NSData *request=[NSData dataWithBytes:own length:tb_cfg_wrap(own,492,raw,n,false)];
 NSMutableData *bent=[w mutableCopy];((uint8_t *)bent.mutableBytes)[40]^=1;
 for(id x in @[NSNull.null,@{},@{@"eventType":@"messageReceived"},@{@"eventType":@"messageReceived",@"message":@"x"},@{@"eventType":@"fileReceived",@"message":e[@"message"]},Event(PairA,request),Event(PairA,bent),Event(PairA,NSData.data),
  @{@"eventType":@"messageReceived",@"message":@{@"businessId":@14,@"deviceId":PairA,@"payload":w}},@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"payload":w}},@{@"eventType":@"messageReceived",@"message":@{@"businessId":@15,@"deviceId":PairA,@"payload":@"x"}}])CHECK(!TIOBoardIsReply(x)&&![Link consume:x]);
 Ready(Sized(206,1),Sized(302,2));Changes=0;CHECK([Link sendDraft:NO]&&Changes==1);Run();CHECK(Changes>=5);
}
/* Anything can happen at any time; what the phone says stays true, and in the end a layout can be sent and is in use. */
static void Storm(void){
 for(unsigned run=0;run<1500;run++){
  Seed=run*2654435761u+1;Case=[NSString stringWithFormat:@"storm %u",run];Fresh();unsigned bad=R(30);__block TIOBoardLayout l=Sized(46+4*R(100),run);
  LoseRequest=^BOOL(const TBCfgPacket *q,int k){(void)q;(void)k;return R(100)<bad;};LoseReply=LoseRequest;
  Before=^(const TBCfgPacket *q,int k){(void)k;
   if(R(100)<bad/3)Gate=!Gate;
   Disk.writeFails=R(100)<bad;Disk.killFails=R(100)<bad;Disk.unreadable=R(100)<bad/3;Mark.writeFails=R(100)<bad/2;Mark.unreadable=R(100)<bad/6;
   if(Dead?R(3)==0:R(100)<bad/3)switch(R(5)){case 0:Power();break;case 1:Early();break;case 2:for(unsigned n=R(5);n;n--)Short();break;default:Short();}
   if(!Start.decided&&R(3)==0)Decide();
   if(!Dead&&R(100)<bad/3){CutAt=1+R(3);CutHow=R(3);}
   if(Gate&&!Dead&&!CutAt&&Runs()&&!Disk.unreadable&&!Disk.writeFails&&!Mark.writeFails&&!Mark.unreadable&&Block.ready&&R(100)<bad/4&&q->op!=TB_OP_QUERY&&Block.session.state!=TB_SS_TRANSFER)OtherSends(Bytes(Sized(46+4*R(60),R(99))));
  };
  for(int press=0;press<5;press++){
   if(R(2)){l=Sized(46+4*R(100),R(1000));Draft(l);}
   if(R(4)==0){CHECK([Drafts flush]);App();}
   [Commits removeAllObjects];unsigned w=R(5);if(Link.question==TIOBoardQuestionTwoLayouts){if(R(2))[Drafts takeGlasses];else [Drafts keepPhone];}
   if(w==0)[Link read];else if(w==1)[Link reset];else [Link sendDraft:Link.question!=TIOBoardQuestionNone];
   int kill=R(8)?-1:(int)R(40),n=0;while(Link.busy&&n!=kill){Step();CHECK(++n<2000);}
   if(Link.busy){CHECK([Drafts flush]);App();continue;}
   Truth();CHECK(Link.outcome!=TIOBoardOutcomePhoneFault&&Link.outcome!=TIOBoardOutcomeForeign&&Link.outcome!=TIOBoardOutcomeRefused);
  }
  Quiet();App();CHECK([Link read]);Run();CHECK(!Drafts.pending,"never settled");
  if(!Runs()){ResetIt(TIOBoardOutcomeResetDone);Power();CHECK(Runs());}
  if(Link.question==TIOBoardQuestionTwoLayouts)[Drafts keepPhone];Draft(Sized(302,run));
  if(![Link sendDraft:NO]&&Link.question)CHECK([Link sendDraft:YES]);Run();CHECK(Holds(Drafts.draft)&&(InUse()||Start.rec.layout==TBG_LAY_NONE),"outcome %ld question %ld guard %ld layout %u hold %u",(long)Link.outcome,(long)Link.question,(long)Link.guard.state,Start.rec.layout,Block.hold);
 }
}
int main(void){@autoreleasepool{
 NSString *own=[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"tio-board-link-%d",getpid()]];Suite=[own stringByAppendingPathComponent:@"settings"];Folder=[NSURL fileURLWithPath:[own stringByAppendingPathComponent:@"drafts"] isDirectory:YES];
 [NSFileManager.defaultManager removeItemAtPath:own error:nil];CHECK([NSFileManager.defaultManager createDirectoryAtPath:own withIntermediateDirectories:YES attributes:nil error:nil]);atexit(Tidy);
 Defaults=[[NSUserDefaults alloc]initWithSuiteName:Suite];
 RoundTrips();Losses();Waits();Refusals();Storage();PendingNotWritten();Sessions();Leaving();NothingGoesOut();Unreadable();BitsToCome();Song();Guards();Cuts();Forms();Storm();Forget();
 printf("board-link: %u checks\n",Checks);
}return 0;}
