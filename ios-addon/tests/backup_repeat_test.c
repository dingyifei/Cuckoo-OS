/* C41 P5: Glasses runtime asks again by itself when the glasses ran out of time (td_backup_repeat_answer / _go, backup_word.c).
 * Each run below is fed answer by answer, the way the page feeds them: one go per AGAIN, then the next answer. "Requests" counts the
 * page's first question plus every go that said yes. */
#include "backup_word.h"
#include <stdio.h>
#include <stdlib.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);exit(1);}}while(0)
#define LIST (TD_BK_MANIFEST|TD_BK_READ|TD_BK_ARRAY|TD_BK_OTA_LISTED|TD_BK_VOLUME)
static TDBackupWord word(uint32_t flags,unsigned state,unsigned present,unsigned missing,unsigned failed){
 return (TDBackupWord){.flags=flags|state<<TD_BK_REFRESH_SHIFT,.items=16,.members=7,.present=(uint8_t)present,.missing=(uint8_t)missing,.failed=(uint8_t)failed};
}
/* Feeds words[0..count) until the run ends; returns the last step, *requests the questions sent (the first one included). */
static enum TDBackupStep run(TDBackupRepeat *r,const TDBackupWord *words,unsigned count,unsigned *requests){
 enum TDBackupStep step=TD_BKS_STOP;*requests=1;
 for(unsigned i=0;i<count;i++){
  step=td_backup_repeat_answer(r,&words[i]);if(step!=TD_BKS_AGAIN)return step;
  if(!td_backup_repeat_go(r,true,true,false))return TD_BKS_STOP;
  ++*requests;
 }
 return step;
}
int main(void){
 TDBackupRepeat r;unsigned requests;
 /* 1. One failed file: n = present + missing = 7, never 8 of 7; the failed result is shown, nothing is asked again. */
 {r=(TDBackupRepeat){0};TDBackupWord w=word(LIST|TD_BK_TIME,0,7,0,1);
  CHECK(td_backup_repeat_answer(&r,&w)==TD_BKS_STOP&&r.done==7&&r.members==7&&!r.again&&td_backup_done(&w)==7);
  TDSample s={.kind=TD_STATUS,.caps=TD_CAP_BACKUP_STATUS,.extension_valid=TD_EXT_BACKUP,.backup=w};enum TDBackupReason why;
  CHECK(td_backup_verdict(&s,&why)==TD_BACKUP_INCOMPLETE&&why==TD_BKR_MEMBER_FAILS);
  r=(TDBackupRepeat){0};w=word(LIST,0,7,0,1);CHECK(td_backup_repeat_answer(&r,&w)==TD_BKS_STOP&&r.done==7);}
 /* A missing file: shown and stopped, n counts it. */
 {r=(TDBackupRepeat){0};TDBackupWord w=word(LIST|TD_BK_TIME,0,5,2,0);CHECK(td_backup_repeat_answer(&r,&w)==TD_BKS_STOP&&r.done==7);}
 /* 2. Time ran out with n rising 3, 5, then complete (TIME clear): two repeats, then the complete answer stands. */
 {r=(TDBackupRepeat){0};TDBackupWord w[]={word(LIST|TD_BK_TIME,0,3,0,0),word(LIST|TD_BK_TIME,0,5,0,0),word(LIST,0,7,0,0)};
  CHECK(run(&r,w,3,&requests)==TD_BKS_STOP&&requests==3&&r.tries==3&&r.done==7);
  /* The same in state 6, whose verdict says "not known". */
  r=(TDBackupRepeat){0};TDBackupWord w6[]={word(LIST|TD_BK_TIME,6,3,0,0),word(LIST|TD_BK_TIME,6,5,0,0),word(LIST,6,7,0,0)};
  CHECK(run(&r,w6,3,&requests)==TD_BKS_STOP&&requests==3);}
 /* 3. n equal twice (3, 3): gives up after the second answer. */
 {r=(TDBackupRepeat){0};TDBackupWord w[]={word(LIST|TD_BK_TIME,0,3,0,0),word(LIST|TD_BK_TIME,0,3,0,0),word(LIST|TD_BK_TIME,0,5,0,0)};
  CHECK(run(&r,w,3,&requests)==TD_BKS_GAVE_UP&&requests==2&&r.tries==2&&r.done==3&&!r.again);}
 /* 4. Eight answers, all with TIME, rising but incomplete (0..7; 7 of 7 may still carry TIME): exactly eight questions, then
  * the ran-out-of-time text. */
 {r=(TDBackupRepeat){0};TDBackupWord w[9];for(unsigned i=0;i<9;i++)w[i]=word(LIST|TD_BK_TIME,0,i<8?i:7,0,0);
  CHECK(run(&r,w,9,&requests)==TD_BKS_GAVE_UP&&requests==TD_BACKUP_TRIES&&TD_BACKUP_TRIES==8&&r.tries==8&&r.done==7);
  /* The list not read yet (no members): the same eight. */
  r=(TDBackupRepeat){0};TDBackupWord none[8];for(unsigned i=0;i<8;i++){none[i]=(TDBackupWord){.flags=TD_BK_TIME|(uint32_t)(i%2?6:0)<<TD_BK_REFRESH_SHIFT};}
  for(unsigned i=0;i<8;i++)none[i].present=(uint8_t)i;   /* n rising: never equal twice in a row */
  CHECK(run(&r,none,8,&requests)==TD_BKS_GAVE_UP&&requests==8);}
 /* 5. A refresh state other than 0 or 6, or TIME clear: no repeat. */
 for(unsigned state=1;state<8;state++){if(state==6)continue;r=(TDBackupRepeat){0};TDBackupWord w=word(LIST|TD_BK_TIME,state,3,0,0);
  CHECK(td_backup_repeat_answer(&r,&w)==TD_BKS_STOP&&!r.again&&!td_backup_repeat_go(&r,true,true,false));}
 {r=(TDBackupRepeat){0};TDBackupWord w=word(LIST|TD_BK_UNSURE,0,3,0,0);CHECK(td_backup_repeat_answer(&r,&w)==TD_BKS_STOP&&!td_backup_repeat_go(&r,true,true,false));}
 /* 6. Page closed, link down or update started between an answer and its repeat: no question, and the run is over. */
 for(unsigned which=0;which<3;which++){r=(TDBackupRepeat){0};TDBackupWord w=word(LIST|TD_BK_TIME,0,3,0,0);
  CHECK(td_backup_repeat_answer(&r,&w)==TD_BKS_AGAIN&&r.again);
  CHECK(!td_backup_repeat_go(&r,which!=0,which!=1,which==2)&&!r.again&&!td_backup_repeat_go(&r,true,true,false));}
 /* 7. A count that falls back (5, then 4) goes on. */
 {r=(TDBackupRepeat){0};TDBackupWord w[]={word(LIST|TD_BK_TIME,0,5,0,0),word(LIST|TD_BK_TIME,0,4,0,0),word(LIST,0,7,0,0)};
  CHECK(run(&r,w,3,&requests)==TD_BKS_STOP&&requests==3&&r.tries==3);}
 /* A file whose lookup gives an error counts in neither (UNSURE): n may stay equal once, and that ends the run early. */
 {r=(TDBackupRepeat){0};TDBackupWord w[]={word(LIST|TD_BK_TIME|TD_BK_UNSURE,0,4,0,0),word(LIST|TD_BK_TIME|TD_BK_UNSURE,0,4,0,0)};
  CHECK(run(&r,w,2,&requests)==TD_BKS_GAVE_UP&&requests==2);}
 puts("backup-repeat: PASS");return 0;
}
