/* The refresh state of the backup word (flag bits 10 to 12): the wire (diagnostics.c), td_backup_refresh_put and the verdict
 * (backup_word.c). Host only. Compiled against the phone's copies (ios-addon/, -I ios-addon): the 1.0.6.11 tree's
 * firmware/src/diagnostics-v1 stays as TMG26 was pinned, and the firmware side comes with the 1.0.7.22 line. */
#include "backup_word.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);exit(1);}}while(0)
#define LIST (TD_BK_MANIFEST|TD_BK_READ|TD_BK_ARRAY|TD_BK_OTA_LISTED|TD_BK_VOLUME)
static const TDBackupWord whole={.flags=LIST,.items=7,.members=7,.present=7,.bytes=13115972u,.free_kib=5000,.total_kib=18432,.ms=40};
static TDBackupWord with(TDBackupWord w,unsigned state){w.flags=(w.flags&~(uint32_t)TD_BK_REFRESH)|state<<TD_BK_REFRESH_SHIFT;return w;}
static bool same(const TDBackupWord *a,const TDBackupWord *b){
 return a->flags==b->flags&&a->bytes==b->bytes&&a->items==b->items&&a->members==b->members&&a->present==b->present&&a->missing==b->missing&&a->failed==b->failed&&a->free_kib==b->free_kib&&a->total_kib==b->total_kib&&a->ms==b->ms;
}
static TDSample sample(TDBackupWord w){
 TDSample s;memset(&s,0,sizeof s);s.build=TD_BUILD_TMG6;s.kind=TD_STATUS;s.session=7;s.sequence=1;s.caps=TD_CAPS_SENT;s.detent=TK_DETENT_DEFAULT;memset(s.build_sha,0x5a,32);
 s.extension_valid=TD_EXT_BACKUP;s.backup=w;return s;
}
static void seal(uint8_t *p){uint32_t c=td_crc(p,252);for(unsigned i=0;i<4;i++)p[252+i]=(uint8_t)(c>>(8*i));}
/* The same word with its state written into the wire by hand: what the encoder here would refuse, another firmware may send. */
static bool patched(TDBackupWord w,unsigned state,TDSample *d){
 TDSample s=sample(with(w,TD_RF_OLD_STYLE));uint8_t p[TD_WIRE_BYTES];CHECK(td_encode(&s,p,sizeof p));
 uint32_t f=with(w,state).flags;for(unsigned i=0;i<4;i++)p[232+i]=(uint8_t)(f>>(8*i));seal(p);return td_decode(p,sizeof p,d);
}
/* Nine words that can't be "verified". */
static unsigned faults(TDBackupWord *out){
 unsigned n=0;const uint32_t open[]={TD_BK_ADOPT_OWED,TD_BK_ADOPTING,TD_BK_UNSURE,TD_BK_TIME};
 for(unsigned i=0;i<4;i++){out[n]=whole;out[n++].flags|=open[i];}
 out[n]=whole;out[n].present=6;out[n++].missing=1;
 out[n]=whole;out[n++].failed=1;
 out[n]=whole;out[n++].flags&=~(uint32_t)TD_BK_OTA_LISTED;
 out[n]=whole;out[n].items=out[n].members=6;out[n++].present=6;                      /* a whole list, but not the seven files */
 out[n++]=(TDBackupWord){.flags=TD_BK_VOLUME,.free_kib=18000,.total_kib=18432,.ms=3}; /* no list */
 return n;
}
static void expect(TDBackupWord w,unsigned state,enum TDBackupVerdict v,enum TDBackupReason r,const char *what){
 TDSample d;CHECK(patched(w,state,&d));enum TDBackupReason got;enum TDBackupVerdict gv=td_backup_verdict(&d,&got);
 if(gv!=v||got!=r){fprintf(stderr,"FAIL %s, state %u: verdict %d reason %d, want %d %d\n",what,state,gv,got,v,r);exit(1);}
 CHECK(td_backup_verdict(&d,NULL)==v);
}
int main(void){
 CHECK(TD_BK_REFRESH==0x1c00u&&TD_BK_REFRESH_SHIFT==10u&&TD_BK_ALL==0x1fffu&&TD_RF_REFUSED==7);
 /* 1. Every state a firmware may send goes through the wire unchanged, with the rest of the status. */
 uint8_t wire[TD_WIRE_BYTES];TDSample s,d;
 for(unsigned state=0;state<7;state++){
  s=sample(with(whole,state));CHECK(td_encode(&s,wire,sizeof wire)&&td_decode(wire,sizeof wire,&d));
  CHECK(same(&s.backup,&d.backup)&&td_backup_refresh(&d.backup)==state&&d.caps==TD_CAPS_SENT);
  CHECK((wire[233]&0x1cu)==state<<2);                                                /* the place in the record */
 }
 /* 2. A state that the word contradicts costs the state alone: the status, its build and its capability bits arrive. */
 TDBackupWord bad[16];unsigned n=faults(bad);CHECK(n==9);
 for(unsigned i=0;i<=n;i++){
  TDBackupWord w=i<n?bad[i]:whole;unsigned state=i<n?TD_RF_VERIFIED:TD_RF_REFUSED;       /* the last round: state 7 itself on the wire */
  s=sample(with(w,state));CHECK(!td_encode(&s,wire,sizeof wire));
  CHECK(patched(w,state,&d)&&td_backup_refresh(&d.backup)==TD_RF_REFUSED&&d.caps==TD_CAPS_SENT&&d.build==TD_BUILD_TMG6&&d.build_sha[31]==0x5a);
  TDBackupWord rest=with(d.backup,0),want=with(w,0);CHECK(same(&rest,&want));
 }
 /* What was refused before is refused still: the first flag past the state, a state without the word, counts that contradict each other. */
 s=sample(whole);CHECK(td_encode(&s,wire,sizeof wire));wire[233]|=0x20;seal(wire);CHECK(!td_decode(wire,sizeof wire,&d));
 s=sample(whole);s.backup.flags|=1u<<13;CHECK(!td_encode(&s,wire,sizeof wire));
 memset(&s.backup,0,sizeof s.backup);s.extension_valid=0;CHECK(td_encode(&s,wire,sizeof wire));wire[233]=TD_RF_RUNNING<<2;seal(wire);CHECK(!td_decode(wire,sizeof wire,&d));
 wire[233]=TD_RF_VERIFIED<<2;seal(wire);CHECK(!td_decode(wire,sizeof wire,&d));
 s=sample(with(whole,TD_RF_OLDER));s.backup.missing=1;CHECK(!td_encode(&s,wire,sizeof wire));
 /* 3. The firmware's setter never makes a word the encoder refuses, or the glasses would fall silent. */
 for(unsigned i=0;i<=n;i++)for(unsigned state=0;state<10;state++){
  TDBackupWord w=with(i<n?bad[i]:whole,state&7);td_backup_refresh_put(&w,state);s=sample(w);CHECK(td_encode(&s,wire,sizeof wire));
  unsigned want=state>=7||(state==TD_RF_VERIFIED&&i<n)?TD_RF_NOT_KNOWN:state;CHECK(td_backup_refresh(&w)==want);
 }
 {TDBackupWord w=whole;w.flags|=TD_BK_TIME;td_backup_refresh_put(&w,TD_RF_VERIFIED);CHECK(td_backup_refresh(&w)==TD_RF_NOT_KNOWN&&(w.flags&TD_BK_TIME));}
 /* 4. The verdict. Running, stalled and verified don't look at the list; a definite fault wins over the others. */
 const TDBackupWord missing=bad[8],faulty=bad[4];TDBackupWord unsure=whole,owed=whole;unsure.flags|=TD_BK_UNSURE;owed.flags|=TD_BK_ADOPT_OWED;
 /* C41: the time budget ran out after 3 of 7 members (as on real flash), with UNSURE too, and before the list was read. */
 TDBackupWord timed=whole,timedUnsure,timedList=whole;timed.flags|=TD_BK_TIME;timed.present=3;timedUnsure=timed;timedUnsure.flags|=TD_BK_UNSURE;
 timedList.flags=(timedList.flags|TD_BK_TIME)&~(TD_BK_READ|TD_BK_ARRAY|TD_BK_OTA_LISTED);timedList.items=timedList.members=timedList.present=0;timedList.bytes=0;
 const struct {const char *name;TDBackupWord w;enum TDBackupVerdict v;enum TDBackupReason r;bool fault;} lists[]={
  {"whole list",whole,TD_BACKUP_COMPLETE,TD_BKR_NONE,false},{"no list",missing,TD_BACKUP_MISSING,TD_BKR_NO_MANIFEST,true},
  {"a file absent",faulty,TD_BACKUP_INCOMPLETE,TD_BKR_MEMBER_MISSING,true},{"unsure",unsure,TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,false},
  {"copy owed",owed,TD_BACKUP_CANNOT_TELL,TD_BKR_ADOPT,false},{"out of time",timed,TD_BACKUP_CANNOT_TELL,TD_BKR_TIME,false},
  {"out of time, unsure",timedUnsure,TD_BACKUP_CANNOT_TELL,TD_BKR_TIME,false},{"out of time, no list",timedList,TD_BACKUP_CANNOT_TELL,TD_BKR_TIME,false}};
 for(unsigned i=0;i<sizeof lists/sizeof *lists;i++){
  const char *name=lists[i].name;TDBackupWord w=lists[i].w;bool f=lists[i].fault;
#define OR(V,R) (f?lists[i].v:(V)),(f?lists[i].r:(R))
  expect(w,TD_RF_OLD_STYLE,lists[i].v,lists[i].r,name);
  expect(w,TD_RF_RUNNING,TD_BACKUP_RUNNING,TD_BKR_RUNNING,name);
  expect(w,TD_RF_STALLED,TD_BACKUP_STALLED,TD_BKR_STALLED,name);
  expect(w,TD_RF_OLDER,OR(TD_BACKUP_OLDER,TD_BKR_OLDER),name);
  expect(w,TD_RF_NOT_COMPLETE,OR(TD_BACKUP_INCOMPLETE,TD_BKR_NOT_COMPLETE),name);
  expect(w,TD_RF_NOT_KNOWN,OR(TD_BACKUP_CANNOT_TELL,TD_BKR_NOT_KNOWN),name);
  expect(w,TD_RF_REFUSED,OR(TD_BACKUP_CANNOT_TELL,TD_BKR_REFUSED),name);
  if(i)expect(w,TD_RF_VERIFIED,OR(TD_BACKUP_CANNOT_TELL,TD_BKR_REFUSED),name);else expect(w,TD_RF_VERIFIED,TD_BACKUP_COMPLETE,TD_BKR_VERIFIED,name);
 }
 /* A sample that never went through the decoder can't pass as verified either. */
 s=sample(with(faulty,TD_RF_VERIFIED));CHECK(td_backup_verdict(&s,NULL)!=TD_BACKUP_COMPLETE);
 puts("backup refresh PASS: seven states through the wire, contradictions cost only the state, the setter always encodes, verdicts by state and list, out of time apart");
 return 0;
}
