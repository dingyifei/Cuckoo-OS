// Host test for the TLK:/TKA: codec, the token session and the command service (docs/lock-design.md §5).
#include "../src/lock-v1/lock_service.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
typedef struct {uint8_t bytes[2][TLR_BYTES+1];int n[2];bool fail;} Disk;
static int rd(void *ctx,unsigned b,uint8_t *p,size_t cap){Disk *d=ctx;(void)cap;if(d->n[b]<0)return 0;memcpy(p,d->bytes[b],(size_t)d->n[b]);return d->n[b];}
static bool wr(void *ctx,unsigned b,const uint8_t *p,size_t n){Disk *d=ctx;if(d->fail)return false;memcpy(d->bytes[b],p,n);d->n[b]=(int)n;return true;}
static const uint8_t SALT[8]={1,2,3,4,5,6,7,8};
static uint32_t req=1;
static int sends;static bool send_ok(void){sends++;return true;}static bool send_fails(void){sends++;return false;}
static unsigned cmd(TLKService *s,const TLRIO *io,uint8_t op,uint32_t token,uint32_t client,uint32_t ms,TLKReply *r,const TLKCommand *extra,bool allowed){
 TLKCommand q={0};if(extra)q=*extra;q.op=op;q.token=token;q.client=client;q.request=req++;
 // Round-trip through the wire form, as the phone would send it.
 uint8_t raw[32],wire[74],back[32];tlk_encode(raw,&q);assert(tlk_carrier(wire,raw,false)==74&&tlk_uncarrier(wire,74,back,false)&&!memcmp(raw,back,32));
 TLKCommand d;assert(tlk_decode(back,32,&d));
 unsigned res=tlk_service_command(s,&d,r,ms,1000000+ms/1000,0xabcd0000u+ms,SALT,allowed,io);
 uint8_t rr[32],rw[74],rb[32];tlk_reply_encode(rr,r);tlk_carrier(rw,rr,true);assert(tlk_uncarrier(rw,74,rb,true));TLKReply rd2;assert(tlk_reply_decode(rb,32,&rd2)&&!memcmp(&rd2,r,sizeof rd2));
 assert(r->result==res&&r->request==q.request);return res;
}
static uint32_t query(TLKService *s,const TLRIO *io,uint32_t client,uint32_t ms,TLKReply *r){assert(cmd(s,io,TLK_OP_QUERY,0,client,ms,r,NULL,true)==TLK_R_OK&&r->token);return r->token;}
// A command's 32 bytes with one byte changed and the checksum made right again.
static bool decodes(const TLKCommand *q,unsigned at,uint8_t v){uint8_t x[32];TLKCommand o;tlk_encode(x,q);x[at]=v;uint32_t c=tlk_crc(x,28);for(unsigned i=0;i<4;i++)x[28+i]=(uint8_t)(c>>(8*i));return tlk_decode(x,32,&o);}
static TLKDiag check(TLKService *s,const TLRIO *io,uint32_t ms,unsigned want,TLKReply *r){
 TLKDiag d={0};assert(cmd(s,io,TLK_OP_DIAG,0,91,ms,r,NULL,want!=TLK_R_BLOCKED)==want&&!r->token);assert(tlk_diag_get(r,&d)==(want==TLK_R_OK));return d;
}
// DIAG: the read-only head-motion check.
static void diag(void){
 TLKCommand q={.op=TLK_OP_DIAG,.request=7,.client=9};assert(decodes(&q,5,TLK_OP_DIAG));
 for(unsigned i=12;i<16;i++)assert(!decodes(&q,i,1));   // a token
 for(unsigned i=20;i<28;i++)assert(!decodes(&q,i,1));   // an argument byte
 assert(!decodes(&q,6,1)&&!decodes(&q,7,1)&&!decodes(&q,5,10));
 assert(!decodes(&q,8,0)&&!decodes(&q,16,0));   // no request, no client
 // Where each value stands in the reply, and what the reader refuses.
 TLKReply r={.op=TLK_OP_DIAG,.request=7,.client=9,.flags=TLK_F_MOTION|TLK_F_MOTION_SUPPORTED},back;TLKDiag in={.age=0x01020304,.lock_age=0x0506,.motion=TLK_R_REFUSED+1,.lock=1},d;
 tlk_diag_put(&r,&in);uint8_t raw[32];tlk_reply_encode(raw,&r);
 assert(!memcmp(raw+20,(uint8_t[]){7,1,6,5,4,3,2,1},8)&&raw[5]==9&&raw[7]==24&&tlk_reply_decode(raw,32,&back)&&tlk_diag_get(&back,&d));
 assert(d.age==in.age&&d.lock_age==in.lock_age&&d.motion==in.motion&&d.lock==1);
 back=r;back.fold_min=8;assert(!tlk_diag_get(&back,&d));back=r;back.idle_min=0;assert(!tlk_diag_get(&back,&d));
 for(unsigned i=0;i<256;i++){back=r;back.idle_min=(uint8_t)i;assert(tlk_diag_get(&back,&d)==(i==1||i==3||i==5||i==7));back.wrong=back.unacked=0xff;assert(tlk_diag_get(&back,&d)==(!i||i==1||i==3||i==5||i==7));}   // bits 1 and 2 only with bit 0

 back=r;back.token=1;assert(!tlk_diag_get(&back,&d));back=r;back.op=TLK_OP_QUERY;assert(!tlk_diag_get(&back,&d));back=r;back.result=TLK_R_UNAVAILABLE;assert(!tlk_diag_get(&back,&d));
 // Nothing since boot.
 Disk disk={.n={-1,-1}};TLRIO io={&disk,rd,wr};TLKService s;tlk_service_boot(&s,&io);
 d=check(&s,&io,1000,TLK_R_OK,&r);assert(!d.motion&&!d.lock&&d.lock_age==TLK_DIAG_NO_LOCK_AGE&&d.age==TLK_DIAG_NONE&&r.flags==0);
 // Every MOTION_ON counts: without a good token, at a closed gate, refused, accepted.
 assert(cmd(&s,&io,TLK_OP_MOTION_ON,5,77,1100,&r,NULL,true)==TLK_R_SESSION);assert(check(&s,&io,1200,TLK_R_OK,&r).motion==TLK_R_SESSION+1);
 assert(cmd(&s,&io,TLK_OP_MOTION_ON,5,77,1300,&r,NULL,false)==TLK_R_BLOCKED);assert(check(&s,&io,1400,TLK_R_OK,&r).motion==TLK_R_BLOCKED+1);
 uint32_t tok=query(&s,&io,77,1500,&r);assert(cmd(&s,&io,TLK_OP_MOTION_ON,tok,77,1600,&r,NULL,true)==TLK_R_REFUSED);assert(check(&s,&io,1700,TLK_R_OK,&r).motion==TLK_R_REFUSED+1);
 TLKCommand pin={.pin={1,2,3,4}};tok=query(&s,&io,77,1800,&r);assert(cmd(&s,&io,TLK_OP_SET_PIN,tok,77,1900,&r,&pin,true)==TLK_R_OK);
 s.motion_supported=true;tok=query(&s,&io,77,2000,&r);
 // A DIAG between QUERY and MOTION_ON leaves the token good, whoever asks and also at a closed gate.
 TLKSession held=s.session;(void)check(&s,&io,2100,TLK_R_OK,&r);(void)check(&s,&io,2200,TLK_R_BLOCKED,&r);assert(!memcmp(&held,&s.session,sizeof held));
 assert(cmd(&s,&io,TLK_OP_MOTION_ON,tok,77,2300,&r,NULL,true)==TLK_R_OK);
 d=check(&s,&io,2400,TLK_R_OK,&r);assert(d.motion==TLK_R_OK+1&&d.age==TLK_DIAG_NONE&&r.flags==(TLK_F_ENABLED|TLK_F_MOTION|TLK_F_MOTION_SUPPORTED));
 // It changes nothing at all: not the token, the state, a delay that has not started or the record.
 s.lock.rec.wrong=3;s.lock.rec.delay_until=0;s.lock.dirty=false;s.session=held;TLKService before;Disk was=disk;memcpy(&before,&s,sizeof s);
 (void)check(&s,&io,2500,TLK_R_OK,&r);(void)check(&s,&io,2600,TLK_R_BLOCKED,&r);assert(!memcmp(&before,&s,sizeof s)&&!memcmp(&was,&disk,sizeof disk));
 s.lock.rec.wrong=0;
 // A lock before any report, then the age and the age at a lock, which stays.
 tlk_log_lock(&s.log,3000,1000003,false);d=check(&s,&io,3000,TLK_R_OK,&r);assert(d.lock&&d.lock_age==TLK_DIAG_NO_LOCK_AGE&&d.age==TLK_DIAG_NONE);
 tlk_log_motion(&s.log,10000,1000010);d=check(&s,&io,52000,TLK_R_OK,&r);assert(d.age==42&&d.lock_age==TLK_DIAG_NO_LOCK_AGE);
 tlk_log_lock(&s.log,310000,1000310,false);tlk_log_motion(&s.log,310000,1000310);d=check(&s,&io,313000,TLK_R_OK,&r);assert(d.age==3&&d.lock_age==300);
 tlk_log_lock(&s.log,310000+65533000u,0,false);assert(check(&s,&io,313000,TLK_R_OK,&r).lock_age==0xfffd);
 tlk_log_lock(&s.log,310000+65534000u,0,false);assert(check(&s,&io,313000,TLK_R_OK,&r).lock_age==0xfffe);tlk_log_lock(&s.log,310000+65600000u,0,false);assert(check(&s,&io,313000,TLK_R_OK,&r).lock_age==0xfffe);
 // The ms tick wraps; the PMU clock counts on through a sleep the tick missed, and counts only while valid and not set back.
 TLKMotionLog g={0};tlk_log_motion(&g,0xfffffc18u,0);tlk_log_lock(&g,4000,0,false);assert(g.lock_age==5);
 tlk_log_motion(&g,1000,5000);tlk_log_lock(&g,3000,5600,false);assert(g.lock_age==600);tlk_log_lock(&g,3000,0,false);assert(g.lock_age==2);tlk_log_lock(&g,3000,4000,false);assert(g.lock_age==2);
 tlk_log_motion(&g,1000,0);tlk_log_lock(&g,3000,5600,false);assert(g.lock_age==2);
 // The bits of the last such lock: reports waiting, and the previous tick 2 s or more before, on either clock. Each lock sets them anew.
 _Static_assert(sizeof(TLKMotionLog)==20,"RAM of the log");
 g=(TLKMotionLog){0};tlk_log_tick(&g,0xffffff00u,5000);
 const struct {uint32_t ms,s;bool waiting;uint8_t want;} at[]={{0xffffff00u+1999,5001,false,1},{0xffffff00u+2000,5001,false,5},{0xffffff00u+250,5002,false,5},{0xffffff00u+250,5001,true,3},{0xffffff00u+250,5400,true,7},{0xffffff00u+2000,0,true,7},{0xffffff00u+250,4000,false,1}};
 for(unsigned i=0;i<sizeof at/sizeof *at;i++){tlk_log_lock(&g,at[i].ms,at[i].s,at[i].waiting);assert(g.lock==at[i].want);}
 s.log=g;s.log.lock=7;s.log.lock_age=9;d=check(&s,&io,2690,TLK_R_OK,&r);assert(d.lock==7&&d.lock_age==9);
 // Not the whole boot seen: said, not guessed.
 s.log.unsure=true;(void)check(&s,&io,2700,TLK_R_UNAVAILABLE,&r);s.log.unsure=false;
 // The other ops' replies carry what they always did, whatever the log holds.
 for(unsigned i=0;i<2;i++){if(i)s.log=(TLKMotionLog){0};s.lock.rec.fold_min=6;s.lock.rec.idle_min=9;s.lock.rec.wrong=2;s.lock.rec.unacked=4;
  TLKCommand a={.op=TLK_OP_QUERY,.request=0x11121314,.client=0x21222324};assert(tlk_service_command(&s,&a,&r,3000,1000003,0x31323334,SALT,true,&io)==TLK_R_OK);tlk_reply_encode(raw,&r);
  const uint8_t want[28]={'T','K','A','1',1,1,0,25,0x14,0x13,0x12,0x11,0x34,0x33,0x32,0x31,0x24,0x23,0x22,0x21,6,9,2,4,0,0,0,0};assert(!memcmp(raw,want,28));
  a.op=TLK_OP_UNLOCK;a.token=1;assert(tlk_service_command(&s,&a,&r,3000,1000003,0,SALT,true,&io)==TLK_R_SESSION);tlk_reply_encode(raw,&r);
  uint8_t no[28];memcpy(no,want,28);no[5]=2;no[6]=TLK_R_SESSION;memset(no+12,0,4);assert(!memcmp(raw,no,28));}
}
int main(void){
 diag();
 // Codec bounds.
 uint8_t raw[32],wire[74];TLKCommand q={.op=TLK_OP_SET_PIN,.request=1,.token=5,.client=9,.pin={9,0,0,7}},o;tlk_encode(raw,&q);assert(raw[22]==0x90&&raw[23]==0x07&&tlk_decode(raw,32,&o)&&o.pin[0]==9&&o.pin[3]==7);
 for(unsigned i=0;i<32;i++)for(unsigned b=0;b<8;b++){uint8_t x[32];memcpy(x,raw,32);x[i]^=1u<<b;assert(!tlk_decode(x,32,&o));}
 raw[22]=0xa0;raw[28]=0;{uint32_t c=tlk_crc(raw,28);for(unsigned i=0;i<4;i++)raw[28+i]=(uint8_t)(c>>(8*i));}assert(!tlk_decode(raw,32,&o));  // BCD digit > 9
 TLKCommand bad={.op=TLK_OP_QUERY,.request=1,.token=3,.client=9};tlk_encode(raw,&bad);assert(!tlk_decode(raw,32,&o));      // QUERY with a token
 bad=(TLKCommand){.op=TLK_OP_UNLOCK,.request=1,.client=9};tlk_encode(raw,&bad);assert(!tlk_decode(raw,32,&o));             // op without a token
 bad=(TLKCommand){.op=TLK_OP_SET_TIME,.request=1,.token=1,.client=9,.fold_min=0,.idle_min=5};tlk_encode(raw,&bad);assert(!tlk_decode(raw,32,&o));
 bad.fold_min=241;tlk_encode(raw,&bad);assert(!tlk_decode(raw,32,&o));bad.fold_min=240;tlk_encode(raw,&bad);assert(tlk_decode(raw,32,&o));
 bad=(TLKCommand){.op=TLK_OP_LAST+1,.request=1,.token=1,.client=9};tlk_encode(raw,&bad);assert(!tlk_decode(raw,32,&o));
 // Carrier: tags are TLK:/TKA:, never the language family's TLG:/TLA:.
 tlk_encode(raw,&q);tlk_carrier(wire,raw,false);assert(!memcmp(wire+6,"TLK:",4));uint8_t back[32];assert(!tlk_uncarrier(wire,74,back,true));
 tlk_carrier(wire,raw,true);assert(!memcmp(wire+6,"TKA:",4));memcpy(wire+6,"TLA:",4);assert(!tlk_uncarrier(wire,74,back,true));
 tlk_carrier(wire,raw,false);wire[20]='G';assert(!tlk_uncarrier(wire,74,back,false));assert(!tlk_uncarrier(wire,73,back,false));
 // Service: start with no file (Off).
 Disk d={.n={-1,-1}};TLRIO io={&d,rd,wr};TLKService s;tlk_service_boot(&s,&io);assert(s.lock.state==TLK_OFF);TLKReply r;
 uint32_t tok=query(&s,&io,77,1000,&r);assert(r.flags==0&&r.fold_min==5&&r.idle_min==5);
 // Good token: SET_PIN enables the lock and writes the record.
 TLKCommand pin={.pin={1,2,3,4}};assert(cmd(&s,&io,TLK_OP_SET_PIN,tok,77,2000,&r,&pin,true)==TLK_R_OK&&(r.flags&TLK_F_ENABLED)&&!(r.flags&TLK_F_LOCKED)&&d.n[0]==TLR_BYTES);
 // Replayed token (used once), wrong client, expired token (>120 s), wrong token: SESSION.
 assert(cmd(&s,&io,TLK_OP_LOCK_NOW,tok,77,3000,&r,NULL,true)==TLK_R_SESSION&&!(r.flags&TLK_F_LOCKED));
 tok=query(&s,&io,77,4000,&r);assert(cmd(&s,&io,TLK_OP_LOCK_NOW,tok,78,5000,&r,NULL,true)==TLK_R_SESSION);
 tok=query(&s,&io,77,6000,&r);assert(cmd(&s,&io,TLK_OP_LOCK_NOW,tok,77,6000+TLK_TOKEN_MS+1,&r,NULL,true)==TLK_R_SESSION);
 tok=query(&s,&io,77,7000,&r);assert(cmd(&s,&io,TLK_OP_LOCK_NOW,tok+1,77,7001,&r,NULL,true)==TLK_R_SESSION);
 assert(cmd(&s,&io,TLK_OP_LOCK_NOW,tok,77,7002,&r,NULL,true)==TLK_R_SESSION);   // a refused try also spends the token
 tok=query(&s,&io,77,8000,&r);assert(cmd(&s,&io,TLK_OP_LOCK_NOW,tok,77,8000+TLK_TOKEN_MS,&r,NULL,true)==TLK_R_OK&&(r.flags&TLK_F_LOCKED));
 tok=query(&s,&io,77,8000,&r);assert(cmd(&s,&io,TLK_OP_LOCK_NOW,tok,77,8000+120001,&r,NULL,true)==TLK_R_SESSION);   // 120 s, in figures
 // Gate closed (OTA running, not bonded or not connected): BLOCKED, and an issued token dies.
 tok=query(&s,&io,77,9000,&r);assert(cmd(&s,&io,TLK_OP_QUERY,0,77,9100,&r,NULL,false)==TLK_R_BLOCKED);assert(cmd(&s,&io,TLK_OP_UNLOCK,tok,77,9200,&r,NULL,true)==TLK_R_SESSION);
 // Unlock, wrong tries reported, ACK clears the phone count.
 s.lock.rec.wrong=3;s.lock.rec.unacked=3;s.lock.rec.delay_until=0;
 tok=query(&s,&io,77,10000,&r);assert(r.wrong==3&&r.unacked==3&&r.delay_left==30&&(r.flags&TLK_F_LOCKED));
 assert(cmd(&s,&io,TLK_OP_UNLOCK,tok,77,10100,&r,NULL,true)==TLK_R_OK&&!(r.flags&TLK_F_LOCKED)&&r.wrong==0&&r.unacked==3&&r.delay_left==0&&s.lock.state==TLK_UNLOCKED_MSG&&s.lock.notice==3);
 tlk_tick(&s.lock,1000010,10100+TLK_UNLOCKED_LIGHT_MS);assert(s.lock.state==TLK_NOTICE);   // "Unlocked" first, then the failure notice
 tok=query(&s,&io,77,11000,&r);assert(cmd(&s,&io,TLK_OP_ACK_FAILURES,tok,77,11100,&r,NULL,true)==TLK_R_OK&&r.unacked==0);
 assert(s.lock.state==TLK_UNLOCKED&&!s.lock.notice&&!(r.flags&TLK_F_LOCKED));   // and ends the notice on the glasses
 // SET_TIME, then the record survives a reboot.
 TLKCommand tm={.fold_min=1,.idle_min=240};tok=query(&s,&io,77,12000,&r);assert(cmd(&s,&io,TLK_OP_SET_TIME,tok,77,12100,&r,&tm,true)==TLK_R_OK&&r.fold_min==1&&r.idle_min==240);
 tlk_service_boot(&s,&io);assert(s.lock.state==TLK_DARK&&s.lock.rec.fold_min==1&&s.lock.rec.idle_min==240&&s.lock.rec.unacked==0);
 // MOTION_ON: refused without the Bluetooth-core hook; with it, refused when "motion on" cannot be sent, else on.
 tok=query(&s,&io,77,13000,&r);assert(!(r.flags&TLK_F_MOTION_SUPPORTED));assert(cmd(&s,&io,TLK_OP_MOTION_ON,tok,77,13100,&r,NULL,true)==TLK_R_REFUSED&&!(r.flags&TLK_F_MOTION));
 s.motion_supported=true;s.motion_start=send_fails;
 tok=query(&s,&io,77,13200,&r);assert(r.flags&TLK_F_MOTION_SUPPORTED);assert(cmd(&s,&io,TLK_OP_MOTION_ON,tok,77,13300,&r,NULL,true)==TLK_R_REFUSED&&!(r.flags&TLK_F_MOTION)&&sends==1);
 s.motion_start=send_ok;tok=query(&s,&io,77,13400,&r);assert(cmd(&s,&io,TLK_OP_MOTION_ON,tok,77,13500,&r,NULL,true)==TLK_R_OK&&(r.flags&TLK_F_MOTION)&&sends==2);
 s.motion_on=false;s.motion_supported=false;s.motion_start=NULL;
 // Storage failure is reported; the next successful write catches up.
 d.fail=true;tok=query(&s,&io,77,14000,&r);assert(cmd(&s,&io,TLK_OP_SET_TIME,tok,77,14100,&r,&(TLKCommand){.fold_min=7,.idle_min=7},true)==TLK_R_STORAGE&&s.lock.dirty);
 d.fail=false;assert(tlk_service_persist(&s,&io)&&!s.lock.dirty);tlk_service_boot(&s,&io);assert(s.lock.rec.fold_min==7);
 // DISABLE: Off, record kept with enabled=0; a reboot stays Off.
 tok=query(&s,&io,77,15000,&r);assert(cmd(&s,&io,TLK_OP_DISABLE,tok,77,15100,&r,NULL,true)==TLK_R_OK&&r.flags==0);tlk_service_boot(&s,&io);assert(s.lock.state==TLK_OFF&&d.n[0]>0&&d.n[1]>0);
 // UNLOCK / LOCK_NOW while Off: refused.
 tok=query(&s,&io,77,16000,&r);assert(cmd(&s,&io,TLK_OP_UNLOCK,tok,77,16100,&r,NULL,true)==TLK_R_REFUSED);
 // Damaged record: locked, flagged, phone unlock works, SET_TIME refused, SET_PIN repairs.
 d.bytes[0][9]^=1;d.bytes[1][9]^=1;tlk_service_boot(&s,&io);assert(s.lock.state==TLK_DARK&&s.lock.damaged);
 tok=query(&s,&io,77,17000,&r);assert((r.flags&TLK_F_DAMAGED)&&(r.flags&TLK_F_LOCKED));
 assert(cmd(&s,&io,TLK_OP_SET_TIME,tok,77,17100,&r,&tm,true)==TLK_R_REFUSED);
 tok=query(&s,&io,77,18000,&r);assert(cmd(&s,&io,TLK_OP_UNLOCK,tok,77,18100,&r,NULL,true)==TLK_R_OK&&!(r.flags&TLK_F_LOCKED));
 tok=query(&s,&io,77,19000,&r);assert(cmd(&s,&io,TLK_OP_SET_PIN,tok,77,19100,&r,&pin,true)==TLK_R_OK&&!(r.flags&TLK_F_DAMAGED));
 tlk_service_boot(&s,&io);assert(s.lock.state==TLK_DARK&&!s.lock.damaged);
 // A nonce source failure: UNAVAILABLE and no token.
 TLKCommand qq={.op=TLK_OP_QUERY,.request=5,.client=1};assert(tlk_service_command(&s,&qq,&r,1,1,0,SALT,true,&io)==TLK_R_UNAVAILABLE&&!r.token);
 puts("PASS lock_codec: TLK:/TKA: wire bounds and tags, good/replayed/expired/foreign tokens, gate, every op, damaged record, storage faults; DIAG: its bytes, every MOTION_ON kept, ages on both clocks, nothing changed, the other replies as before");
}
