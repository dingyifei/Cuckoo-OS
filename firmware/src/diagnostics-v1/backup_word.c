#include "backup_word.h"
static enum TDBackupVerdict say(enum TDBackupVerdict v,enum TDBackupReason r,enum TDBackupReason *out){if(out)*out=r;return v;}
enum TDBackupVerdict td_backup_verdict(const TDSample *s,enum TDBackupReason *reason){
 if(!s||s->kind!=TD_STATUS||!(s->extension_valid&TD_EXT_BACKUP)||!(s->caps&TD_CAP_BACKUP_STATUS))return say(TD_BACKUP_CANNOT_TELL,TD_BKR_NOT_REPORTED,reason);
 const TDBackupWord *b=&s->backup;uint32_t f=b->flags;bool unsure=(f&(TD_BK_UNSURE|TD_BK_TIME))!=0;
 if(f&(TD_BK_ADOPT_OWED|TD_BK_ADOPTING))return say(TD_BACKUP_CANNOT_TELL,TD_BKR_ADOPT,reason);
 /* 1. The installer's access test. An error other than "no such file" leaves the flag clear and sets UNSURE. "No such file"
  * without the volume's answer is what a partition that is not mounted gives; glasses from before that check do not set UNSURE. */
 if(!(f&TD_BK_MANIFEST))return unsure||!(f&TD_BK_VOLUME)?say(TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,reason):say(TD_BACKUP_MISSING,TD_BKR_NO_MANIFEST,reason);
 if(f&TD_BK_TOO_BIG)return say(TD_BACKUP_CANNOT_TELL,TD_BKR_TOO_BIG,reason);
 if(!(f&TD_BK_READ))return say(TD_BACKUP_CANNOT_TELL,unsure&&!(f&TD_BK_TIME)?TD_BKR_UNREADABLE:TD_BKR_UNSURE,reason);
 /* 2. Parses as an array. A failure the reader may have caused itself (nesting too deep) comes with UNSURE. */
 if(!(f&TD_BK_ARRAY))return unsure?say(TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,reason):say(TD_BACKUP_INCOMPLETE,TD_BKR_NOT_ARRAY,reason);
 /* 3..6. A member found absent or failing is a definite failure, whatever else could not be checked. "Not listed" is definite
  * only when every item could be read (an item with an escaped Name is not matched, so it comes with UNSURE). */
 if(b->missing)return say(TD_BACKUP_INCOMPLETE,TD_BKR_MEMBER_MISSING,reason);
 if(b->failed)return say(TD_BACKUP_INCOMPLETE,TD_BKR_MEMBER_FAILS,reason);
 if(!(f&TD_BK_OTA_LISTED))return unsure?say(TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,reason):say(TD_BACKUP_INCOMPLETE,TD_BKR_NO_INSTALLER,reason);
 if(unsure||b->present!=b->members)return say(TD_BACKUP_CANNOT_TELL,TD_BKR_UNSURE,reason);
 return say(TD_BACKUP_COMPLETE,TD_BKR_NONE,reason);
}
