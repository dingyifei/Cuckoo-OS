#include "backup_word.h"
static enum TDBackupVerdict say(enum TDBackupVerdict v,enum TDBackupReason r,enum TDBackupReason *out){if(out)*out=r;return v;}
/* C41: "cannot tell" because the glasses' time budget ran out (on real flash 500 ms ended after 3 of 7 files) has its own reason,
 * also when something else was unsure: it is the one the owner can act on (refresh). Phone copy only: the firmware's copy (TMG27,
 * firmware/src/diagnostics-v1) has no TD_BKR_TIME; test.py lists it as an exception. */
static enum TDBackupReason unsure_why(uint32_t f){return f&TD_BK_TIME?TD_BKR_TIME:TD_BKR_UNSURE;}
/* The installer's own checks. */
static enum TDBackupVerdict files(const TDBackupWord *b,enum TDBackupReason *reason){
 uint32_t f=b->flags;bool unsure=(f&(TD_BK_UNSURE|TD_BK_TIME))!=0;
 /* 1. The installer's access test. An error other than "no such file" leaves the flag clear and sets UNSURE. "No such file"
  * without the volume's answer is what a partition that is not mounted gives; glasses from before that check do not set UNSURE. */
 if(!(f&TD_BK_MANIFEST))return unsure||!(f&TD_BK_VOLUME)?say(TD_BACKUP_CANNOT_TELL,unsure_why(f),reason):say(TD_BACKUP_MISSING,TD_BKR_NO_MANIFEST,reason);
 if(f&TD_BK_TOO_BIG)return say(TD_BACKUP_CANNOT_TELL,TD_BKR_TOO_BIG,reason);
 if(!(f&TD_BK_READ))return say(TD_BACKUP_CANNOT_TELL,f&TD_BK_TIME?TD_BKR_TIME:unsure?TD_BKR_UNREADABLE:TD_BKR_UNSURE,reason);
 /* 2. Parses as an array. A failure the reader may have caused itself (nesting too deep) comes with UNSURE. */
 if(!(f&TD_BK_ARRAY))return unsure?say(TD_BACKUP_CANNOT_TELL,unsure_why(f),reason):say(TD_BACKUP_INCOMPLETE,TD_BKR_NOT_ARRAY,reason);
 /* 3..6. A member found absent or failing is a definite failure, whatever else could not be checked. "Not listed" is definite
  * only when every item could be read (an item with an escaped Name is not matched, so it comes with UNSURE). */
 if(b->missing)return say(TD_BACKUP_INCOMPLETE,TD_BKR_MEMBER_MISSING,reason);
 if(b->failed)return say(TD_BACKUP_INCOMPLETE,TD_BKR_MEMBER_FAILS,reason);
 if(!(f&TD_BK_OTA_LISTED))return unsure?say(TD_BACKUP_CANNOT_TELL,unsure_why(f),reason):say(TD_BACKUP_INCOMPLETE,TD_BKR_NO_INSTALLER,reason);
 if(unsure||b->present!=b->members)return say(TD_BACKUP_CANNOT_TELL,unsure_why(f),reason);
 return say(TD_BACKUP_COMPLETE,TD_BKR_NONE,reason);
}
enum TDBackupVerdict td_backup_verdict(const TDSample *s,enum TDBackupReason *reason){
 if(!s||s->kind!=TD_STATUS||!(s->extension_valid&TD_EXT_BACKUP)||!(s->caps&TD_CAP_BACKUP_STATUS))return say(TD_BACKUP_CANNOT_TELL,TD_BKR_NOT_REPORTED,reason);
 const TDBackupWord *b=&s->backup;unsigned state=td_backup_refresh_fits(b)?td_backup_refresh(b):TD_RF_REFUSED;
 if(state==TD_RF_OLD_STYLE)return b->flags&(TD_BK_ADOPT_OWED|TD_BK_ADOPTING)?say(TD_BACKUP_CANNOT_TELL,TD_BKR_ADOPT,reason):files(b,reason);
 /* Under way: the file list may be absent on purpose, so nothing is read from it. */
 if(state==TD_RF_RUNNING)return say(TD_BACKUP_RUNNING,TD_BKR_RUNNING,reason);
 if(state==TD_RF_STALLED)return say(TD_BACKUP_STALLED,TD_BKR_STALLED,reason);
 if(state==TD_RF_VERIFIED)return say(TD_BACKUP_COMPLETE,TD_BKR_VERIFIED,reason);
 /* A definite fault of the files says more than the states below. */
 enum TDBackupReason why;enum TDBackupVerdict v=files(b,&why);
 if(v==TD_BACKUP_MISSING||v==TD_BACKUP_INCOMPLETE)return say(v,why,reason);
 if(state==TD_RF_OLDER)return say(TD_BACKUP_OLDER,TD_BKR_OLDER,reason);
 if(state==TD_RF_NOT_COMPLETE)return say(TD_BACKUP_INCOMPLETE,TD_BKR_NOT_COMPLETE,reason);
 return say(TD_BACKUP_CANNOT_TELL,state==TD_RF_NOT_KNOWN?TD_BKR_NOT_KNOWN:TD_BKR_REFUSED,reason);
}
enum TDBackupStep td_backup_repeat_answer(TDBackupRepeat *r,const TDBackupWord *b){
 unsigned n=td_backup_done(b),state=td_backup_refresh(b);bool same=r->tries&&n==r->done;
 r->again=false;r->tries++;r->done=n;r->members=b->members;
 if(!(b->flags&TD_BK_TIME)||(state!=TD_RF_OLD_STYLE&&state!=TD_RF_NOT_KNOWN)||b->missing||b->failed)return TD_BKS_STOP;
 if(r->tries>=TD_BACKUP_TRIES||same)return TD_BKS_GAVE_UP;
 r->again=true;return TD_BKS_AGAIN;
}
bool td_backup_repeat_go(TDBackupRepeat *r,bool open,bool link,bool updating){bool go=r->again&&open&&link&&!updating;r->again=false;return go;}
