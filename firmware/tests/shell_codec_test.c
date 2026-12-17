/* Table test of the shell codec (src/shell-v1/shell_codec.c), shared byte-identical with the phone: records, carrier,
 * envelope, CRC, every result code, the path assembler (in order, out of order, over-long) and every path rule of SPEC-A
 * section 5 with allowed and refused cases. Built with the flash dump's codec to show the CRC is the dump's. Host only. */
#include "shell-v1/shell_codec.h"
#include "dump-v1/dump_codec.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);exit(1);}}while(0)
static unsigned Cases;
static TSHRequest req(uint8_t op,uint8_t cmd,uint8_t part,uint32_t session,uint32_t sequence,uint32_t arg,const char *data){
 TSHRequest q;memset(&q,0,sizeof q);q.op=op;q.cmd=cmd;q.part=part;q.session=session;q.sequence=sequence;q.arg=arg;
 if(data)memcpy(q.data,data,strlen(data)<8?strlen(data):8);return q;
}
static void roundtrip(const TSHRequest *q){
 uint8_t raw[32],wire[74],back[32];TSHRequest d;tsq_encode(raw,q);CHECK(tsq_decode(raw,32,&d)&&!memcmp(&d,q,sizeof d));
 CHECK(tsq_carrier(wire,raw)==74&&!memcmp(wire,"\x08\x01\x10\x7f\x1a\x44TSQ:",10)&&tsq_uncarrier(wire,74,back)&&!memcmp(back,raw,32));
 for(unsigned i=0;i<32;i++){uint8_t bad[32];memcpy(bad,raw,32);bad[i]^=0x40;CHECK(!tsq_decode(bad,32,&d));}   /* any byte: magic, version or CRC */
 CHECK(!tsq_decode(raw,31,&d)&&!tsq_decode(raw,33,&d)&&!tsq_decode(NULL,32,&d));Cases++;
}
static unsigned rule(TSHRequest q){return tsq_rule(&q);}
/* A whole path through the assembler, piece by piece as the phone splits it. */
static unsigned assemble(TSHPath *t,const char *path){
 unsigned count=tsh_path_count(path),r=TSH_R_OK;CHECK(count);
 for(unsigned i=0;i<count&&r==TSH_R_OK;i++){TSHRequest q=req(TSH_OP_PATH,0,(uint8_t)(i<<4|count),5,10+i,0,NULL);tsh_path_split(path,i,q.data);CHECK(rule(q)==TSH_R_OK);r=tsh_path_piece(t,&q);}
 return r;
}
static unsigned path(const char *p,unsigned cmd,const char *normal){
 char out[TSH_PATH_MAX+1];memset(out,'x',sizeof out);unsigned r=tsh_path_rule(p,cmd,out);
 if(r==TSH_R_OK&&normal&&tsh_takes_path(cmd))CHECK(!strcmp(out,normal));
 Cases++;return r;
}
int main(void){
 /* CRC-32: the check value, and the same bytes as the flash dump's codec writes for a TDQ1 record. */
 CHECK(tsh_crc((const uint8_t *)"123456789",9)==0xcbf43926u);
 {uint8_t raw[32];TDDCommand c={.op=TDD_OP_HELLO,.sequence=7};tdq_encode(raw,&c);uint32_t v=tsh_crc(raw,28);CHECK(!memcmp(raw+28,&v,4));}
 /* Caps and paths per command; unknown commands have no cap. */
 const uint32_t caps[]={0,256,64,1024,256,16384,64,65536,8192,16384,32,1024,0};
 for(unsigned c=0;c<=12;c++){CHECK(tsh_cap(c)==caps[c]);CHECK(tsh_takes_path(c)==(c==5||c==6||c==7));}
 CHECK(tsh_cap(255)==0&&TSH_PATH_MAX==80&&TSH_PAGE==256);
 /* Requests: round trips, and the field rules. */
 TSHRequest ok[]={req(1,0,0,0,1,1,NULL),req(2,0,0,9,2,0,NULL),req(3,0,0x01,9,3,0,"/tmp"),req(3,0,0x9a,9,3,0,"12345678"),req(4,1,0,9,4,0,NULL),req(4,10,0,9,5,0x40080000u,NULL),req(4,7,0,9,0xffffffffu,0x10000,NULL)};
 for(size_t i=0;i<sizeof ok/sizeof *ok;i++){roundtrip(&ok[i]);CHECK(rule(ok[i])==TSH_R_OK);}
 struct {TSHRequest q;unsigned r;} rules[]={
  {req(1,0,0,0,0,1,NULL),TSH_R_INVALID},{req(0,0,0,9,1,0,NULL),TSH_R_INVALID},{req(5,0,0,9,1,0,NULL),TSH_R_INVALID},{req(255,0,0,9,1,0,NULL),TSH_R_INVALID},
  {req(1,0,0,9,1,1,NULL),TSH_R_INVALID},{req(2,0,0,0,1,0,NULL),TSH_R_INVALID},{req(3,0,0x01,0,1,0,"a"),TSH_R_INVALID},{req(4,1,0,0,1,0,NULL),TSH_R_INVALID},
  {req(1,1,0,0,1,1,NULL),TSH_R_INVALID},{req(1,0,1,0,1,1,NULL),TSH_R_INVALID},{req(1,0,0,0,1,1,"x"),TSH_R_INVALID},
  {req(1,0,0,0,1,0,NULL),TSH_R_TIER},{req(1,0,0,0,1,2,NULL),TSH_R_TIER},{req(1,0,0,0,1,3,NULL),TSH_R_TIER},{req(1,0,0,0,1,0x80000001u,NULL),TSH_R_TIER},
  {req(2,1,0,9,1,0,NULL),TSH_R_INVALID},{req(2,0,1,9,1,0,NULL),TSH_R_INVALID},{req(2,0,0,9,1,1,NULL),TSH_R_INVALID},{req(2,0,0,9,1,0,"x"),TSH_R_INVALID},
  {req(3,0,0x00,9,1,0,"a"),TSH_R_INVALID},{req(3,0,0x10,9,1,0,"a"),TSH_R_INVALID},{req(3,1,0x01,9,1,0,"a"),TSH_R_INVALID},{req(3,0,0x01,9,1,1,"a"),TSH_R_INVALID},
  {req(3,0,0x0b,9,1,0,"a"),TSH_R_LONG},{req(3,0,0x0f,9,1,0,"a"),TSH_R_LONG},{req(3,0,0x11,9,1,0,"a"),TSH_R_LONG},{req(3,0,0xa1,9,1,0,"a"),TSH_R_LONG},{req(3,0,0x9a,9,1,0,"a"),TSH_R_OK},
  {req(4,0,0,9,1,0,NULL),TSH_R_CMD},{req(4,12,0,9,1,0,NULL),TSH_R_CMD},{req(4,255,0,9,1,0,NULL),TSH_R_CMD},{req(4,1,1,9,1,0,NULL),TSH_R_INVALID},{req(4,1,0,9,1,0,"x"),TSH_R_INVALID},
  {req(4,11,0,9,1,0xffffffffu,NULL),TSH_R_OK}};
 for(size_t i=0;i<sizeof rules/sizeof *rules;i++){if(rule(rules[i].q)!=rules[i].r){fprintf(stderr,"rule case %zu: %u\n",i,rule(rules[i].q));exit(1);}Cases++;}
 for(unsigned c=1;c<=11;c++){CHECK(rule(req(4,(uint8_t)c,0,9,1,0,NULL))==TSH_R_OK);Cases++;}
 /* Carrier: the tag, lowercase hex only, the exact size. */
 {uint8_t raw[32],wire[74],back[32];tsq_encode(raw,&ok[0]);tsq_carrier(wire,raw);
  uint8_t bad[74];memcpy(bad,wire,74);bad[8]='R';CHECK(!tsq_uncarrier(bad,74,back));memcpy(bad,wire,74);bad[3]=0x7e;CHECK(!tsq_uncarrier(bad,74,back));
  memcpy(bad,wire,74);bad[6]='T';bad[7]='D';bad[8]='Q';CHECK(!tsq_uncarrier(bad,74,back));   /* the dump's TDQ: is not ours */
  for(unsigned i=10;i<74;i++){memcpy(bad,wire,74);if(bad[i]>='a'){bad[i]=(uint8_t)(bad[i]-'a'+'A');CHECK(!tsq_uncarrier(bad,74,back));}bad[i]='g';CHECK(!tsq_uncarrier(bad,74,back));}
  CHECK(!tsq_uncarrier(wire,73,back)&&!tsq_uncarrier(wire,75,back));}
 /* Replies: every result, payloads of every length, the refusal rule, the CRC over the payload, the envelope. */
 for(unsigned result=0;result<=TSH_R_LAST+1;result++)for(unsigned len=0;len<=TSH_PAGE;len+=(len<9?1:61)){
  TSHReply r,d;memset(&r,0,sizeof r);r.result=(uint8_t)result;r.op=TSH_OP_RUN;r.cmd=7;r.session=0x11223344u;r.sequence=0x55667788u;r.offset=256;r.total=70000;r.flags=3;r.length=(uint16_t)len;
  for(unsigned i=0;i<len;i++)r.payload[i]=(uint8_t)(i*7+result);
  uint8_t rec[TSH_REPLY_MAX],wire[TSH_WIRE_MAX],back[TSH_REPLY_MAX];size_t n=tsr_encode(rec,&r),m;
  CHECK(!memcmp(rec,"TSR1\x01",5)&&rec[5]==result&&n==TSH_RAW+(result?0:len));
  bool good=result<=TSH_R_LAST;CHECK(tsr_decode(rec,n,&d)==good);
  if(good){CHECK(d.result==result&&d.session==r.session&&d.sequence==r.sequence&&d.cmd==7&&d.op==TSH_OP_RUN);
   if(result){CHECK(!d.length&&!d.offset&&!d.total&&!d.flags);}else CHECK(d.length==len&&!memcmp(d.payload,r.payload,len)&&d.offset==256&&d.total==70000&&d.flags==3);}
  size_t w=tsr_envelope(wire,rec,n),head=46+2*n<128?6:7;CHECK(w==TSH_ENVELOPE_SIZE(n)&&w==head+46+2*n&&w<=TSH_WIRE_MAX);
  CHECK(!memcmp(wire,"\x08\x01\x10\x06\x1a",5)&&(head==6?wire[5]==46+2*n:((size_t)((wire[5]&127)|wire[6]<<7)==w-7&&(wire[5]&128)&&wire[6]&&!(wire[6]&128))));
  CHECK(!memcmp(wire+head,"{\"cmd\":\"turbo_shell_v1\",\"payload\":{\"data\":\"",43)&&!memcmp(wire+w-3,"\"}}",3));
  if(head==6){uint8_t padded[TSH_WIRE_MAX];memcpy(padded,wire,5);padded[5]=(uint8_t)(wire[5]|128);padded[6]=0;memcpy(padded+7,wire+6,w-6);CHECK(!tsr_unenvelope(padded,w+1,back,&m));}   /* not minimal: refused */
  CHECK(tsr_unenvelope(wire,w,back,&m)&&m==n&&!memcmp(back,rec,n));
  if(good&&!result&&len){uint8_t bad[TSH_REPLY_MAX];memcpy(bad,rec,n);bad[n-1]^=1;CHECK(!tsr_decode(bad,n,&d));}   /* a payload byte changes the CRC */
  {uint8_t bad[TSH_WIRE_MAX];memcpy(bad,wire,w);bad[w-4]='G';CHECK(!tsr_unenvelope(bad,w,back,&m));memcpy(bad,wire,w);bad[head-1]^=1;CHECK(!tsr_unenvelope(bad,w,back,&m));
   memcpy(bad,wire,w);bad[head+3]='X';CHECK(!tsr_unenvelope(bad,w,back,&m));CHECK(!tsr_unenvelope(wire,w-1,back,&m)&&!tsr_unenvelope(wire,w-2,back,&m));}
  Cases++;
 }
 {TSHReply r,d;memset(&r,0,sizeof r);r.op=TSH_OP_RUN;r.cmd=1;r.sequence=1;r.length=4;uint8_t rec[TSH_REPLY_MAX];size_t n=tsr_encode(rec,&r);
  uint8_t bad[TSH_REPLY_MAX];
  memcpy(bad,rec,n);CHECK(!tsr_decode(bad,n-1,&d)&&!tsr_decode(bad,n+1,&d));                 /* the length field is the size */
  memcpy(bad,rec,n);bad[24]=4;CHECK(!tsr_decode(bad,n,&d));                                    /* an unknown flag (CRC aside: refused first or by it) */
  memcpy(bad,rec,n);bad[12]=bad[13]=bad[14]=bad[15]=0;CHECK(!tsr_decode(bad,n,&d));            /* sequence 0 */
  memcpy(bad,rec,n);bad[6]=0;CHECK(!tsr_decode(bad,n,&d));memcpy(bad,rec,n);bad[6]=5;CHECK(!tsr_decode(bad,n,&d));
  r.length=TSH_PAGE+1;n=tsr_encode(rec,&r);CHECK(n==TSH_RAW);                                   /* never more than a page */
  CHECK(!tsr_envelope(bad,rec,31)&&!tsr_envelope(bad,rec,TSH_REPLY_MAX+1));}
 /* A refusal with fields: the decoder refuses it even with a good CRC. */
 {uint8_t rec[TSH_RAW]={'T','S','R','1',1,TSH_R_IO,TSH_OP_RUN,7};rec[12]=1;rec[16]=1;uint32_t c=~0u;for(unsigned i=0;i<28;i++){c^=rec[i];for(unsigned b=0;b<8;b++)c=(c>>1)^(0xedb88320u&(0u-(c&1)));}c=~c;memcpy(rec+28,&c,4);TSHReply d;CHECK(!tsr_decode(rec,32,&d));rec[16]=0;c=~0u;for(unsigned i=0;i<28;i++){c^=rec[i];for(unsigned b=0;b<8;b++)c=(c>>1)^(0xedb88320u&(0u-(c&1)));}c=~c;memcpy(rec+28,&c,4);CHECK(tsr_decode(rec,32,&d)&&d.result==TSH_R_IO);}
 /* The path assembler. */
 TSHPath t;tsh_path_reset(&t);CHECK(!tsh_path_get(&t));
 const char *paths[]={"/","/tmp","/mnt/nan","/mnt/nand","/mnt/nand_data/ota/OtaFileInfo.json","/proc/1/status",
  "/mnt/nand_data/turbo_br_retained/xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx",   /* 80 bytes */
  "/1234567/1234567/1234567/1234567/1234567/1234567/1234567/1234567/1234567/1234567"};
 for(size_t i=0;i<sizeof paths/sizeof *paths;i++){size_t n=strlen(paths[i]);CHECK(n<=80);CHECK(tsh_path_count(paths[i])==(n+7)/8);CHECK(assemble(&t,paths[i])==TSH_R_OK&&tsh_path_get(&t)&&!strcmp(tsh_path_get(&t),paths[i]));Cases++;}
 CHECK(!tsh_path_count("")&&!tsh_path_count("/1234567/1234567/1234567/1234567/1234567/1234567/1234567/1234567/1234567/12345679"));
 /* Out of order: a skipped piece, a repeated one, another count, a piece after the end; each drops the half path. */
 {TSHRequest a=req(3,0,0x03,5,1,0,"/1234567"),b=req(3,0,0x13,5,2,0,"/1234567"),c=req(3,0,0x23,5,3,0,"/abc");
  tsh_path_reset(&t);CHECK(tsh_path_piece(&t,&a)==TSH_R_OK&&!tsh_path_get(&t)&&tsh_path_piece(&t,&c)==TSH_R_LONG&&!tsh_path_get(&t)&&tsh_path_piece(&t,&b)==TSH_R_LONG);
  tsh_path_reset(&t);CHECK(tsh_path_piece(&t,&a)==TSH_R_OK&&tsh_path_piece(&t,&b)==TSH_R_OK&&tsh_path_piece(&t,&b)==TSH_R_LONG&&!t.count);
  TSHRequest b4=req(3,0,0x14,5,2,0,"/1234567");tsh_path_reset(&t);CHECK(tsh_path_piece(&t,&a)==TSH_R_OK&&tsh_path_piece(&t,&b4)==TSH_R_LONG);
  tsh_path_reset(&t);CHECK(tsh_path_piece(&t,&b)==TSH_R_LONG);   /* a first piece that is not piece 0 */
  tsh_path_reset(&t);CHECK(tsh_path_piece(&t,&a)==TSH_R_OK&&tsh_path_piece(&t,&b)==TSH_R_OK&&tsh_path_piece(&t,&c)==TSH_R_OK&&!strcmp(tsh_path_get(&t),"/1234567/1234567/abc"));
  CHECK(tsh_path_piece(&t,&c)==TSH_R_LONG&&!tsh_path_get(&t));    /* after the end */
  /* A new piece 0 drops a half path and a whole one. */
  TSHRequest one=req(3,0,0x01,5,9,0,"/etc");tsh_path_reset(&t);CHECK(tsh_path_piece(&t,&a)==TSH_R_OK&&tsh_path_piece(&t,&one)==TSH_R_OK&&!strcmp(tsh_path_get(&t),"/etc"));
  CHECK(tsh_path_piece(&t,&a)==TSH_R_OK&&!tsh_path_get(&t));
  /* Zero bytes: not inside a piece that is not the last, not first in a piece, not followed by more. */
  TSHRequest z=req(3,0,0x02,5,1,0,"/abc");tsh_path_reset(&t);CHECK(tsh_path_piece(&t,&z)==TSH_R_PATH);
  TSHRequest e=req(3,0,0x01,5,1,0,NULL);tsh_path_reset(&t);CHECK(tsh_path_piece(&t,&e)==TSH_R_PATH);
  TSHRequest e2=req(3,0,0x12,5,2,0,NULL);tsh_path_reset(&t);CHECK(tsh_path_piece(&t,&b)==TSH_R_LONG);TSHRequest a2=req(3,0,0x02,5,1,0,"/1234567");CHECK(tsh_path_piece(&t,&a2)==TSH_R_OK&&tsh_path_piece(&t,&e2)==TSH_R_PATH);
  TSHRequest after=req(3,0,0x01,5,1,0,"/ab");after.data[4]='c';tsh_path_reset(&t);CHECK(tsh_path_piece(&t,&after)==TSH_R_PATH&&!tsh_path_get(&t));
  Cases+=10;}
 /* Over 80 bytes: an 11th piece is refused by the rule (count 11 does not fit in the field's range of 1..10). */
 CHECK(rule(req(3,0,0x0b,5,1,0,"/"))==TSH_R_LONG);
 /* The path rules, SPEC-A section 5. */
 struct {const char *p;unsigned cmd,r;const char *normal;} pr[]={
  /* normalising */
  {"/tmp",5,0,"/tmp"},{"//tmp//x//",5,0,"/tmp/x"},{"/tmp/",6,0,"/tmp"},{"///proc///1///status",7,0,"/proc/1/status"},{"/tmp/a b",6,0,"/tmp/a b"},
  {"tmp",5,TSH_R_PATH,NULL},{"",5,TSH_R_PATH,NULL},{"/tmp/./x",5,TSH_R_PATH,NULL},{"/tmp/../dev",5,TSH_R_PATH,NULL},{"/tmp/..",6,TSH_R_PATH,NULL},{"/tmp/.",6,TSH_R_PATH,NULL},
  {"/./tmp",5,TSH_R_PATH,NULL},{"/tmp/..x",6,0,"/tmp/..x"},{"/tmp/.x",6,0,"/tmp/.x"},{"/tmp/x.",7,0,"/tmp/x."},{"/tmp/...",6,0,"/tmp/..."},
  {"/tmp/\x01",6,TSH_R_PATH,NULL},{"/tmp/\x7f",6,TSH_R_PATH,NULL},{"/tmp/\xc3\xa9",6,TSH_R_PATH,NULL},{"/tmp/\t",6,TSH_R_PATH,NULL},
  {"/1234567/1234567/1234567/1234567/1234567/1234567/1234567/1234567/1234567/1234567",6,TSH_R_PATH,NULL},   /* 80 bytes, outside the roots */
  {"/tmp/567/1234567/1234567/1234567/1234567/1234567/1234567/1234567/1234567/1234567",6,0,NULL},          /* 80 bytes */
  {"/tmp/567/1234567/1234567/1234567/1234567/1234567/1234567/1234567/1234567/12345679",6,TSH_R_LONG,NULL}, /* 81 bytes */
  {"/tmp//567/1234567/1234567/1234567/1234567/1234567/1234567/1234567/1234567/1234567",6,TSH_R_LONG,NULL}, /* 81 before the collapse */
  /* ls and stat roots */
  {"/mnt/nand_data",5,0,NULL},{"/mnt/nand_ota",5,0,NULL},{"/data",5,0,NULL},{"/etc",5,0,NULL},{"/proc",5,0,NULL},{"/tmp",5,0,NULL},
  {"/mnt/nand_data/x",6,0,NULL},{"/data/misc",5,0,NULL},{"/etc/init.d/rcS",6,0,NULL},{"/proc/1",5,0,NULL},
  {"/",5,TSH_R_PATH,NULL},{"/mnt",5,TSH_R_PATH,NULL},{"/mnt/nand_resource",5,TSH_R_PATH,NULL},{"/mnt/nand_datax",5,TSH_R_PATH,NULL},{"/datax",6,TSH_R_PATH,NULL},
  {"/mnt/ap",5,TSH_R_PATH,NULL},{"/TMP",5,TSH_R_PATH,NULL},{"/Data",6,TSH_R_PATH,NULL},{"/bin",5,TSH_R_PATH,NULL},
  /* refused everywhere: /dev, the recordings folder, the lock record */
  {"/dev",5,TSH_R_PATH,NULL},{"/dev/rnsyslog",7,TSH_R_PATH,NULL},{"/dev/",6,TSH_R_PATH,NULL},{"//dev//bes_nand",6,TSH_R_PATH,NULL},{"/DEV/x",6,TSH_R_PATH,NULL},
  {"/mnt/nand_data/recordings",5,TSH_R_PATH,NULL},{"/mnt/nand_data/recordings/",6,TSH_R_PATH,NULL},{"/mnt/nand_data/recordings/recordings_info.json",7,TSH_R_PATH,NULL},
  {"/mnt/nand_data//recordings/x",6,TSH_R_PATH,NULL},{"/mnt/nand_data/Recordings",5,TSH_R_PATH,NULL},{"/MNT/NAND_DATA/RECORDINGS/A",6,TSH_R_PATH,NULL},
  {"/mnt/nand_data/recordingsx",6,0,NULL},{"/mnt/nand_data/recording",6,0,NULL},
  {"/mnt/nand_data/turbo_lock_v1_0.cfg",6,TSH_R_PATH,NULL},{"/mnt/nand_data/turbo_lock_v1_1.cfg",7,TSH_R_PATH,NULL},{"/mnt/nand_data/turbo_lock",5,TSH_R_PATH,NULL},
  {"/mnt/nand_data/TURBO_LOCK_v1_0.cfg",6,TSH_R_PATH,NULL},{"/mnt/nand_data/turbo_lock_v2_0.cfg",6,TSH_R_PATH,NULL},{"/mnt/nand_data/turbo_lang_v1_0.cfg",6,0,NULL},
  /* cat roots */
  {"/mnt/nand_ota/OtaFileInfo.json",7,0,NULL},{"/mnt/nand_ota/.br-record",7,0,NULL},{"/mnt/nand_ota/.br-published",7,0,NULL},{"/mnt/nand_data/ota/OtaFileInfo.json",7,0,NULL},
  {"/mnt/nand_data/turbo_br.attempts",7,0,NULL},{"/mnt/nand_data/turbo_br.record",7,0,NULL},{"/mnt/nand_data/turbo_br_retained/smf.json",7,0,NULL},
  {"/proc/meminfo",7,0,NULL},{"/proc/1/status",7,0,NULL},{"/etc/build.prop",7,0,NULL},{"/tmp/db",7,0,NULL},
  {"/mnt/nand_ota",7,TSH_R_PATH,NULL},{"/mnt/nand_data/ota",7,TSH_R_PATH,NULL},{"/proc",7,TSH_R_PATH,NULL},{"/etc",7,TSH_R_PATH,NULL},{"/tmp",7,TSH_R_PATH,NULL},
  {"/mnt/nand_data/x",7,TSH_R_PATH,NULL},{"/mnt/nand_data/turbo_lang_v1_0.cfg",7,TSH_R_PATH,NULL},{"/mnt/nand_data/syslog/syslog.0.lz4",7,TSH_R_PATH,NULL},
  {"/data/muselink/credentials.v1",7,TSH_R_PATH,NULL},{"/data/misc/bt/x",7,TSH_R_PATH,NULL},{"/mnt/nand_data/otax/a",7,TSH_R_PATH,NULL},{"/mnt/nand_data/Launcher/phone_peer",7,TSH_R_PATH,NULL},
  {"/mnt/nand_data/turbo_b",7,TSH_R_PATH,NULL},{"/MNT/NAND_OTA/x",7,TSH_R_PATH,NULL},
  /* cat: no sound file, by any spelling of its ending */
  {"/tmp/record.wav",7,TSH_R_PATH,NULL},{"/tmp/speaker.WAV",7,TSH_R_PATH,NULL},{"/tmp/x.pcm",7,TSH_R_PATH,NULL},{"/tmp/x.Opus",7,TSH_R_PATH,NULL},
  {"/tmp/record.wav",5,0,NULL},{"/tmp/record.wav",6,0,NULL},{"/tmp/x.wavy",7,0,NULL},{"/tmp/wav",7,0,NULL},
  /* commands without a path accept anything */
  {NULL,1,0,NULL},{"/dev/x",9,0,NULL},{"..",10,0,NULL},{"/mnt/nand_data/recordings",11,0,NULL}};
 for(size_t i=0;i<sizeof pr/sizeof *pr;i++){unsigned r=path(pr[i].p,pr[i].cmd,pr[i].normal);if(r!=pr[i].r){fprintf(stderr,"path case %zu (%s, cmd %u): %u, wanted %u\n",i,pr[i].p?pr[i].p:"NULL",pr[i].cmd,r,pr[i].r);exit(1);}}
 /* Every refused path is refused for every path command, and an allowed ls path is allowed for stat. */
 const char *never[]={"/dev/null","/mnt/nand_data/recordings/a.opus","/mnt/nand_data/turbo_lock_v1_0.cfg","/tmp/../mnt"};
 for(size_t i=0;i<sizeof never/sizeof *never;i++)for(unsigned c=5;c<=7;c++)CHECK(path(never[i],c,NULL)==TSH_R_PATH);
 /* log: the window. */
 CHECK(tsh_log_window(0,100000)==4096&&tsh_log_window(0,10)==10&&tsh_log_window(300,1000)==300&&tsh_log_window(20000,100000)==16384&&tsh_log_window(20000,500)==500&&tsh_log_window(1,0)==0);
 printf("shell-codec: PASS (%u cases: records, carrier, envelope, CRC, %u results, assembler, path rules)\n",Cases,TSH_R_LAST+1);
 return 0;
}
