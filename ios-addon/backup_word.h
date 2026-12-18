#ifndef TURBO_BACKUP_WORD_H
#define TURBO_BACKUP_WORD_H
/* The phone's reading of the backup status word. Since C41 not byte for byte the firmware's copy (TMG27's firmware/src/diagnostics-v1,
 * pinned as an exception in test.py): this one adds TD_BKR_TIME and the repeat functions. The verdict follows
 * the OTA installer's own usability checks, in the order the installer meets them; see backup_probe.c for the list. */
#include "diagnostics.h"
enum TDBackupVerdict {
 TD_BACKUP_CANNOT_TELL=0,TD_BACKUP_MISSING=1,TD_BACKUP_INCOMPLETE=2,TD_BACKUP_COMPLETE=3,
 /* only from a refresh state (diagnostics.h, TDBackupRefresh) */
 TD_BACKUP_OLDER=4,TD_BACKUP_RUNNING=5,TD_BACKUP_STALLED=6
};
enum TDBackupReason {
 TD_BKR_NONE=0,          /* complete: every check passed */
 TD_BKR_NOT_REPORTED,    /* cannot tell: this status has no backup word (glasses without caps bit 17, or a periodic sample) */
 TD_BKR_ADOPT,           /* cannot tell: an adopt is owed or under way, so the backup is about to change */
 TD_BKR_NO_MANIFEST,     /* missing: no /mnt/nand_ota/OtaFileInfo.json on a mounted partition */
 TD_BKR_TOO_BIG,         /* cannot tell: the manifest is larger than the glasses' reader */
 TD_BKR_UNREADABLE,      /* cannot tell: the manifest could not be read just now */
 TD_BKR_NOT_ARRAY,       /* incomplete: the manifest is not a JSON array */
 TD_BKR_NO_INSTALLER,    /* incomplete: nuttx_ota.bin with BurnMode 1 is not listed */
 TD_BKR_MEMBER_MISSING,  /* incomplete: a listed member's file is absent */
 TD_BKR_MEMBER_FAILS,    /* incomplete: a member is larger than its window, or an image lacks the ff ff ff ff start */
 TD_BKR_UNSURE,          /* cannot tell: something could not be checked the installer's way (the budget running out: TD_BKR_TIME) */
 /* From here on: the refresh state's own reason. */
 TD_BKR_VERIFIED,        /* complete: the running build's backup; its contents were checked when it was written, now all files are there with the right sizes */
 TD_BKR_RUNNING,
 TD_BKR_STALLED,
 TD_BKR_OLDER,           /* older: a whole backup of an earlier build */
 TD_BKR_NOT_COMPLETE,    /* incomplete: the glasses say so, the file list shows no fault */
 TD_BKR_NOT_KNOWN,       /* cannot tell: the glasses don't know which build the backup is for */
 TD_BKR_REFUSED,         /* cannot tell: the state contradicts the rest of the word */
 TD_BKR_TIME,            /* cannot tell: the time budget ran out before every member was checked (TD_BK_TIME; C41, phone copy only) */
};
/* The verdict of one decoded status sample (td_decode's output); *reason when reason is not NULL. */
enum TDBackupVerdict td_backup_verdict(const TDSample *s,enum TDBackupReason *reason);
/* C41 P5, phone only: Glasses runtime asks again by itself when the glasses' time ran out. Files done: n = present + missing (a
 * failed file is one of the present ones, so it is not added). The page keeps one TDBackupRepeat per visit, zeroed when it opens,
 * on a tap and when it closes. Only the word's flags and counts are read: in state 6 the verdict says "not known" even with
 * TD_BK_TIME, and an answer of 7 of 7 may still carry it. */
#define TD_BACKUP_TRIES 8u   /* status questions in one run, the first one included */
enum TDBackupStep {TD_BKS_STOP=0,TD_BKS_AGAIN=1,TD_BKS_GAVE_UP=2};
typedef struct {unsigned tries,done,members;bool again;} TDBackupRepeat;
static inline unsigned td_backup_done(const TDBackupWord *b){return (unsigned)b->present+b->missing;}
/* One answer's word. AGAIN: ask once more, about 1 s later. GAVE_UP: the time ran out again, in the last of TD_BACKUP_TRIES
 * questions or with n the same as in the answer before (the ran-out-of-time text). STOP: any other answer, shown as it is: the
 * check is complete, missing or failed above 0, or a refresh state other than 0 or 6. A count that falls back goes on. */
enum TDBackupStep td_backup_repeat_answer(TDBackupRepeat *r,const TDBackupWord *b);
/* About 1 s after AGAIN: true to send the question now. Only with the page open, the link up and no update started; anything else
 * ends the run, and so does a call without AGAIN before it. */
bool td_backup_repeat_go(TDBackupRepeat *r,bool open,bool link,bool updating);
#endif
