/* The screenshot in dump_core_test.c: its records, the picture of every way stock sends a frame, a compose at every moment, every
 * refusal and every way out. ---------------------------------------------------------------- */
static TDDReply shoot(unsigned eye){   /* through the wire form; result OK here: accepted, and no answer yet */
 uint8_t raw[32],wire[74];TDDCommand q={.op=TDD_OP_SHOT,.sequence=++Sequence,.region=(uint8_t)eye},c;TDDReply r,back;
 tdq_encode(raw,&q);tdd_carrier(wire,raw,false);memset(raw,0,32);CHECK(tdd_uncarrier(wire,74,raw,false)&&tdq_decode(raw,32,&c)&&!memcmp(&c,&q,sizeof c));
 bool now=dump_command(&State,&c,&r);CHECK(now==(r.result!=TDD_R_OK)&&r.op==TDD_OP_SHOT&&r.region==eye&&r.sequence==Sequence&&!r.session&&!r.a&&!r.b&&!r.c);
 if(now){tdr_encode(raw,&r);CHECK(tdr_decode(raw,32,&back)&&!memcmp(&back,&r,sizeof r));}
 return r;
}
/* The flash copy's session, which the tests before may have left open. */
static void closed(void){if(State->session)CHECK(ask((TDDCommand){.op=TDD_OP_CANCEL,.session=State->session,.sequence=++Sequence}).result==0);run();settled();}
static void quarter(void){Now+=250;dump_tick(State);run();}
static bool shot_reply(unsigned result,unsigned eye){   /* the answer that came last, as the phone reads it */
 uint8_t raw[32];TDDReply r;tdr_encode(raw,&Reply);
 return tdr_decode(raw,32,&r)&&r.op==TDD_OP_SHOT&&r.result==result&&r.region==eye&&r.sequence==Sequence&&(result?!r.session&&!r.a&&!r.b:r.session==State->shot_session&&r.a==TDD_SHOT_FILE_BYTES&&r.b==State->shot_tries);
}
/* A whole screenshot up to the received file, which the caller frees. tries: how many it must take. */
static uint8_t *shot_file(unsigned eye,unsigned tries,TDDShotHead *h){
 unsigned was=Replies;CHECK(shoot(eye).result==TDD_R_OK);run();CHECK(Replies==was&&State->open&&Hold);
 for(unsigned i=1;i<tries;i++){quarter();CHECK(Replies==was&&State->open);}
 quarter();CHECK(Replies==was+1&&shot_reply(TDD_R_OK,eye)&&Reply.b==tries);
 Msg m;uint8_t *got=take(&m);char want[160];snprintf(want,sizeof want,"tio-dump1.%08x.%08x.99.0.e848.c0.u0.bin",State->shot_session,Sequence);
 CHECK(m.size==59464&&!strcmp(m.name,want)&&!strncmp(m.uuid,"74696f64756d7031",16));
 CHECK(tsc_decode(got,m.size,h)&&h->eye==eye&&h->tries==tries&&h->uptime==Now&&!memcmp(h->build,"0a1b2c3d",8));
 state(m.uuid);CHECK(Replies==was+1);settled();return got;
}
static void shot_records(void){
 uint8_t raw[32];TDDCommand c;TDDReply v;
 const TDDCommand no[]={{.op=6},{.op=6,.sequence=1,.session=1},{.op=6,.sequence=1,.region=2},{.op=6,.sequence=1,.flags=1},{.op=6,.sequence=1,.offset=1},{.op=6,.sequence=1,.length=1},{.op=7,.sequence=1},{.op=7,.sequence=1,.session=1}};
 for(size_t i=0;i<sizeof no/sizeof *no;i++){tdq_encode(raw,&no[i]);CHECK(!tdq_decode(raw,32,&c));}
 struct {TDDReply r;bool ok;} t[]={
  {{.op=6,.sequence=1,.session=3,.a=59464,.b=1},true},{{.op=6,.sequence=1,.session=3,.a=59464,.b=8,.region=1},true},{{.op=6,.sequence=1,.a=59464,.b=1},false},{{.op=6,.sequence=1,.session=3,.a=59465,.b=1},false},
  {{.op=6,.sequence=1,.session=3,.a=59464},false},{{.op=6,.sequence=1,.session=3,.a=59464,.b=9},false},{{.op=6,.sequence=1,.session=3,.a=59464,.b=1,.c=1},false},{{.op=6,.sequence=1,.session=3,.a=59464,.b=1,.region=2},false},
  {{.op=6,.sequence=1,.result=19},true},{{.op=6,.sequence=1,.result=20},true},{{.op=6,.sequence=1,.result=21},true},{{.op=6,.sequence=1,.result=22},false},{{.op=6,.sequence=1,.result=3,.region=1},true},{{.op=6,.sequence=1,.result=20,.b=8},false},{{.op=6,.result=20},false},
  {{.op=5,.sequence=1,.session=3,.result=21,.region=99,.b=59464},true},{{.op=5,.sequence=1,.session=3,.result=21,.region=2,.b=2048},false},{{.op=1,.sequence=1,.result=21},false},{{.op=3,.sequence=1,.session=1,.result=19},false},{{.op=4,.sequence=1,.session=1,.result=20},false},{{.op=7,.sequence=1},false}};
 for(size_t i=0;i<sizeof t/sizeof *t;i++){tdr_encode(raw,&t[i].r);if(tdr_decode(raw,32,&v)!=t[i].ok||(t[i].ok&&memcmp(&v,&t[i].r,sizeof v))){fprintf(stderr,"screenshot reply %zu\n",i);exit(1);}}
 CHECK(TDD_R_SCREEN_OFF==19&&TDD_R_SCREEN_BUSY==20&&TDD_R_OFF==21&&TDD_OP_SHOT==6&&TDD_REGIONS==10&&TDD_SHOT_REGION==99&&tdd_range(TDD_SHOT_REGION,0,512,1)==TDD_R_RANGE);
 /* The head: its bytes written by hand, and each byte that must not change what it says. */
 static uint8_t f[TDD_SHOT_FILE_BYTES],bad[TDD_SHOT_FILE_BYTES];
 const uint8_t want[64]={'T','S','C','1',1,4,64,0,0x1c,2,220,0,14,1,1,3,1,0xfe,5,60,8,0,0,0,4,3,2,1,8,7,6,5,'9','a','b','c','d','e','f','0'};
 const TDDShotHead h={.compose=0x01020304,.uptime=0x05060708,.eye=1,.selector=3,.eyes=1,.shift_left=-2,.shift_right=5,.panel_row=60,.tries=8,.build={'9','a','b','c','d','e','f','0'}};TDDShotHead g;
 tsc_encode(f,&h);CHECK(!memcmp(f,want,64)&&tsc_decode(f,sizeof f,&g)&&g.compose==h.compose&&g.uptime==h.uptime&&g.eye==1&&g.selector==3&&g.eyes==1&&g.shift_left==-2&&g.shift_right==5&&g.panel_row==60&&g.tries==8&&!memcmp(g.build,h.build,8));
 CHECK(!tsc_decode(f,sizeof f-1,&g)&&!tsc_decode(f,64,&g)&&!tsc_decode(NULL,sizeof f,&g));
 const uint8_t fixed[]={0,3,4,5,6,7,8,9,10,11,12,13,21,23,40,63};for(size_t i=0;i<sizeof fixed;i++){memcpy(bad,f,sizeof f);bad[fixed[i]]^=1;CHECK(!tsc_decode(bad,sizeof bad,&g));}
 const uint8_t value[][2]={{14,2},{20,0},{20,9}};for(size_t i=0;i<3;i++){memcpy(bad,f,sizeof f);bad[value[i][0]]=value[i][1];CHECK(!tsc_decode(bad,sizeof bad,&g));}
}
/* Every selector, with and without the eye flag, each eye, the shifts to both ends of their range and past them, the panel's row. */
static void shot_pictures(void){
 const int8_t shift[]={-128,-16,-1,0,1,16,127};unsigned done=0;
 for(unsigned sel=0;sel<5;sel++)for(unsigned eyes=0;eyes<2;eyes++)for(unsigned eye=0;eye<2;eye++)for(size_t k=0;k<sizeof shift;k++){
  Screen.selector=(uint8_t)sel;Screen.eyes=(uint8_t)eyes;Screen.shift_left=eye?3:shift[k];Screen.shift_right=eye?shift[k]:-5;Screen.panel_row=k==0?-1:(int8_t)(k*10);
  TDDShotHead h;uint8_t *got=shot_file(eye,1,&h);unsigned b=sel==3&&eyes?1+eye:0;int by=sel==2||sel==3?shift[k]:0;if(by>16)by=16;if(by<-16)by=-16;
  for(unsigned y=0;y<220;y++)for(unsigned x=0;x<270;x++)CHECK(got[64+y*270+x]==scan_byte(b,y,(unsigned)(16+(int)x-by)));
  CHECK(h.selector==sel&&h.eyes==eyes&&h.shift_left==Screen.shift_left&&h.shift_right==Screen.shift_right&&h.compose==77&&h.panel_row==((sel==1||sel==3)&&k?k*10:0));
  free(got);done++;
 }
 CHECK(done==140);show_reset();
}
/* Stock's display thread, played between the looks of one tick: look 1 is the tick's own for the panels, look 2 the one before the
 * copy, look 3 the one after it. Each kind of change makes the try fail and is gone at the next tick, but for the clock of a compose. */
enum {AT_WAITING,AT_REFRESH,AT_BUSY,BEFORE_KINDS,IN_COMPOSE=BEFORE_KINDS,IN_FRAME,IN_WAITING,IN_REFRESH,IN_BUSY,IN_PANEL,IN_SELECTOR,IN_ROW,IN_SHIFT,KINDS};
static unsigned Kind;
static void move(unsigned look){
 if(look!=(Kind<BEFORE_KINDS?2u:3u))return;
 switch(Kind){case AT_WAITING:case IN_WAITING:Screen.waiting=1;break;case AT_REFRESH:case IN_REFRESH:Screen.refresh=1;break;case AT_BUSY:case IN_BUSY:Screen.busy=0x4000;break;
  case IN_COMPOSE:Screen.compose++;break;case IN_FRAME:Screen.frame++;break;case IN_PANEL:Screen.panel=0;break;case IN_SELECTOR:Screen.selector=0;break;case IN_ROW:Screen.panel_row=61;break;default:Screen.shift_left=4;}
}
static void shot_moving(void){
 for(Kind=0;Kind<KINDS;Kind++)for(unsigned n=0;n<=9;n++){   /* it moves in the first n tries */
  show_reset();Screen.selector=3;Screen.eyes=1;Screen.panel_row=60;const TDDScreen calm=Screen;
  CHECK(shoot(0).result==TDD_R_OK);run();unsigned was=Replies,sends=Sends,tick=0;
  while(Replies==was){
   CHECK(tick<8);uint32_t compose=Screen.compose;Screen=calm;Screen.compose=compose;Looks=0;OnLook=tick<n?move:NULL;
   tick++;quarter();CHECK(Looks==(tick<=n&&Kind<BEFORE_KINDS?2u:3u));OnLook=NULL;
  }
  if(n<8){TDDShotHead h;CHECK(tick==n+1&&shot_reply(TDD_R_OK,0));Msg m;uint8_t *got=take(&m);CHECK(tsc_decode(got,m.size,&h)&&h.tries==n+1&&h.compose==Screen.compose&&got[64]==scan_byte(1,0,16));free(got);state(m.uuid);}
  else CHECK(tick==8&&shot_reply(TDD_R_SCREEN_BUSY,0)&&Sends==sends);   /* 8 tries in 2 seconds, and nothing was sent */
  settled();
 }
 show_reset();
}
/* A page that is being composed while it is copied, for real: the buffer changes under the copy, between two rows of it. The
 * picture that is sent is all of the new frame. */
static void redraw(unsigned look){if(look==3){scan_write(true);memset(Scan[0]+100*STRIDE,0x11,SCAN-100*STRIDE);scan_write(false);Screen.compose++;}}
static void shot_torn(void){
 show_reset();CHECK(shoot(0).result==TDD_R_OK);run();Looks=0;OnLook=redraw;quarter();OnLook=NULL;CHECK(State->open&&State->shot_tries==1);quarter();CHECK(shot_reply(TDD_R_OK,0)&&Reply.b==2);
 Msg m;uint8_t *got=take(&m);for(unsigned y=0;y<220;y++)for(unsigned x=0;x<270;x++)CHECK(got[64+y*270+x]==(y<100?scan_byte(0,y,16+x):0x11));
 free(got);state(m.uuid);settled();show_reset();
}
static void shot_refusals(void){
 /* Before any command, and with every refusal: no state, no memory. */
 TDDState *kept=State;uint32_t blocks=Blocks;State=NULL;dump_tick(NULL);
 const unsigned gate[]={TDD_R_BLOCKED,TDD_R_LOCKED,TDD_R_OFF,TDD_R_BUSY};
 for(size_t i=0;i<4;i++){ShotGate=gate[i];CHECK(shoot(1).result==gate[i]&&!State&&Blocks==blocks&&!Big&&Head==Tail);}
 ShotGate=0;Screen.panel=0;CHECK(shoot(0).result==TDD_R_SCREEN_OFF&&!State);Screen.panel=1;NoScreen=true;CHECK(shoot(0).result==TDD_R_SCREEN_OFF&&!State);NoScreen=false;
 NoPage=true;CHECK(shoot(0).result==TDD_R_MEMORY&&!State);NoPage=false;State=kept;settled();
 PostFails=true;CHECK(shoot(0).result==TDD_R_MEMORY);PostFails=false;settled();
 /* The same while the tries run: the reason is the answer, and everything is given back. */
 for(size_t i=0;i<4;i++){Screen.waiting=1;CHECK(shoot(1).result==0);run();quarter();CHECK(State->open);ShotGate=gate[i];unsigned looks=Looks;quarter();CHECK(shot_reply(gate[i],1)&&Looks==looks);settled();ShotGate=0;}
 CHECK(shoot(1).result==0);run();quarter();Screen.panel=0;quarter();CHECK(shot_reply(TDD_R_SCREEN_OFF,1));settled();show_reset();
 /* A lock screen that may still be in the display's memory: no copy, up to the last try. */
 Uncovered=false;CHECK(shoot(0).result==0);run();for(unsigned i=0;i<7;i++){quarter();CHECK(State->open);}Uncovered=true;quarter();CHECK(shot_reply(0,0)&&Reply.b==8);Msg m=parse(1);state(m.uuid);settled();
 Uncovered=false;CHECK(shoot(0).result==0);run();for(unsigned i=0;i<8;i++)quarter();CHECK(shot_reply(TDD_R_SCREEN_BUSY,0));settled();show_reset();
 /* Stock's sender busy, no memory for either buffer, and an answer that no job can follow. */
 HoldBusy=true;CHECK(shoot(0).result==0);run();HoldBusy=false;CHECK(shot_reply(TDD_R_STOCK_BUSY,0));settled();NoBig=true;CHECK(shoot(0).result==0);run();NoBig=false;CHECK(shot_reply(TDD_R_MEMORY,0));settled();
 CHECK(shoot(0).result==0);run();SendFails=true;quarter();SendFails=false;CHECK(Reply.op==TDD_OP_END&&Reply.region==99&&Reply.result==TDD_R_SEND&&Reply.session==State->shot_session&&!Reply.a&&Reply.b==59464);settled();
 CHECK(shoot(0).result==0);run();PostFails=true;quarter();PostFails=false;CHECK(State->open);for(unsigned i=0;i<31&&State->open;i++){Now+=1000;dump_tick(State);run();}CHECK(shot_reply(TDD_R_TIMEOUT,0));settled();
 /* A link thread that is slow: no try before the memory is there. One that never comes: "busy" after 2 seconds, and its late jobs change nothing. */
 CHECK(shoot(0).result==0);unsigned looks=Looks;for(unsigned i=0;i<7;i++){Now+=250;dump_tick(State);}CHECK(Looks==looks&&!State->shot_tries);run();quarter();CHECK(shot_reply(0,0)&&Reply.b==1);m=parse(1);state(m.uuid);settled();
 CHECK(shoot(0).result==0);for(unsigned i=0;i<12;i++){Now+=250;dump_tick(State);}run();CHECK(shot_reply(TDD_R_STOCK_BUSY,0));settled();
 /* A job that was lost: the slot is free again after 30 seconds, without an answer. */
 CHECK(shoot(0).result==0);Head=Tail;unsigned was=Replies;for(unsigned i=0;i<9;i++)Now+=250,dump_tick(State);Head=Tail;for(unsigned i=0;i<31;i++){Now+=1000;dump_tick(State);run();}CHECK(Replies==was&&!State->open);settled();
}
static void shot_busy(void){   /* one thing at a time, whichever came first */
 show_reset();
 /* During a screenshot: another one, a flash copy's HELLO. The first goes on to its end. */
 Screen.waiting=1;CHECK(shoot(0).result==0);run();uint32_t mine=State->shot_session;CHECK(shoot(1).result==TDD_R_BUSY&&ask((TDDCommand){.op=TDD_OP_HELLO,.sequence=++Sequence}).result==TDD_R_BUSY);run();CHECK(State->open&&State->shot_session==mine);
 Screen.waiting=0;quarter();CHECK(Reply.op==TDD_OP_SHOT&&!Reply.result&&Reply.session==mine);Msg m=parse(1);
 CHECK(shoot(0).result==TDD_R_BUSY&&ask((TDDCommand){.op=TDD_OP_HELLO,.sequence=++Sequence}).result==TDD_R_BUSY);run();CHECK(State->open);
 /* Its session is no session of the flash copy. */
 CHECK(segment(mine,2,0,2048,0).result==TDD_R_SESSION&&ask((TDDCommand){.op=TDD_OP_REGION,.session=mine,.sequence=++Sequence}).result==TDD_R_SESSION);
 uint8_t *got=take(&m);free(got);state(m.uuid);settled();
 /* During a flash copy or the installer check: also between two of their segments, up to the CANCEL that ends them. */
 uint32_t s=hello();CHECK(shoot(0).result==TDD_R_BUSY);CHECK(segment(s,7,0x180000,512,1).result==0);run();CHECK(shoot(0).result==TDD_R_BUSY);got=take(&m);CHECK(got[0]==nor_byte(0x180000)&&m.size==512);free(got);state(m.uuid);settled();
 CHECK(shoot(0).result==TDD_R_BUSY);CHECK(segment(s,7,0x180000,512,1).result==0);run();m=parse(1);state(m.uuid);ask((TDDCommand){.op=TDD_OP_CANCEL,.session=s,.sequence=++Sequence});run();settled();
 TDDShotHead h;free(shot_file(0,1,&h));
 /* And a whole flash segment right after a screenshot, with its own rules. */
 whole(TDD_REGION_FONT,0,0x20000);closed();
}
static void shot_ends(void){
 /* The first five minutes, no charger, a warm battery: rules of the flash copy, which a screenshot is not asked, for as long as the
  * transfer runs. A flash segment still ends by them. */
 show_reset();TDDShotHead h;const unsigned flash[]={TDD_R_EARLY,TDD_R_BATTERY,TDD_R_HOT,TDD_R_NO_TEMP};
 for(size_t i=0;i<4;i++){
  uint32_t s=hello();CHECK(segment(s,2,0,0x10000,0).result==0);run();Gate=flash[i];for(unsigned k=0;k<7;k++){Now+=1000;dump_tick(State);run();}CHECK(Reply.op==TDD_OP_END&&Reply.region==2&&Reply.result==flash[i]);settled();
  CHECK(shoot(1).result==0);run();quarter();CHECK(shot_reply(0,1));Msg m=parse(1);for(unsigned k=0;k<20;k++){Now+=1000;dump_tick(State);run();CHECK(State->open);}
  uint8_t *got=take(&m);CHECK(tsc_decode(got,m.size,&h));free(got);state(m.uuid);settled();Gate=0;
 }
 /* Its own gate is asked each second of the transfer. */
 const unsigned gate[]={TDD_R_BLOCKED,TDD_R_LOCKED,TDD_R_OFF};
 for(size_t i=0;i<3;i++){CHECK(shoot(0).result==0);run();quarter();ShotGate=gate[i];Now+=1000;dump_tick(State);run();uint8_t raw[32];TDDReply r;tdr_encode(raw,&Reply);CHECK(tdr_decode(raw,32,&r)&&r.op==TDD_OP_END&&r.region==99&&r.result==gate[i]&&r.session==State->shot_session);settled();ShotGate=0;}
 /* The phone went away: over after 30 seconds. The page was left: over at the CANCEL with the answer's session, not with another. */
 CHECK(shoot(0).result==0);run();quarter();unsigned was=Replies;for(unsigned i=0;i<29;i++){Now+=1000;dump_tick(State);run();CHECK(State->open);}Now+=1250;dump_tick(State);run();CHECK(Replies==was+1&&Reply.op==TDD_OP_END&&Reply.result==TDD_R_TIMEOUT&&Reply.region==99);settled();
 CHECK(shoot(0).result==0);run();quarter();uint32_t mine=State->shot_session;CHECK(ask((TDDCommand){.op=TDD_OP_CANCEL,.session=mine^1,.sequence=++Sequence}).result==TDD_R_SESSION);run();CHECK(State->open);
 CHECK(ask((TDDCommand){.op=TDD_OP_CANCEL,.session=mine,.sequence=++Sequence}).result==0);run();CHECK(Reply.op==TDD_OP_END&&Reply.result==TDD_R_CANCELLED);settled();CHECK(ask((TDDCommand){.op=TDD_OP_CANCEL,.session=mine,.sequence=++Sequence}).result==TDD_R_SESSION);
 Screen.waiting=1;CHECK(shoot(0).result==0);run();quarter();CHECK(ask((TDDCommand){.op=TDD_OP_CANCEL,.session=State->shot_session,.sequence=++Sequence}).result==0);unsigned looks=Looks;Sequence--;quarter();CHECK(Looks==looks&&shot_reply(TDD_R_CANCELLED,0));Sequence++;settled();show_reset();
 /* Not one request for a place outside the file, and no flash read in any of this. */
 CHECK(shoot(0).result==0);run();quarter();Msg m=parse(1);was=Sends;request(m.uuid,0,59464,1);request(m.uuid,0,0xfffffff0u,64);CHECK(Sends==was);request(m.uuid,0,59463,40960);Msg c=parse(4);CHECK(c.bytes==1&&c.data[0]==scan_byte(0,219,16+269));state(m.uuid);settled();
}
static void shots(void){
 show_reset();closed();shot_records();unsigned reads=Reads;shot_pictures();shot_moving();shot_torn();shot_refusals();CHECK(Reads==reads);shot_busy();shot_ends();show_reset();
}
