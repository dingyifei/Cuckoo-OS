#ifndef TURBO_BACKUP_PROBE_H
#define TURBO_BACKUP_PROBE_H
/* The recovery backup status word: what the OTA installer would find in /mnt/nand_ota if it had to restore now.
 * The status word checks names, sizes and first bytes, so only the computer tool's COMPLETE opens a flash step.
 * Read only by construction: the I/O table below has no write, remove, rename, mkdir, mount or sync entry, so this core
 * cannot change a file. It runs only inside an explicit status query (diagnostics_service.c), never on the boot path. */
#include "diagnostics.h"
#define TD_BK_ABSENT 1             /* io stat/read: no such file (errno ENOENT) */
#define TD_BK_BUFFER 8192u         /* the manifest read buffer; stock 1.0.6.11's manifest is 2,901 bytes, 1.0.7.22's 3,548 */
#define TD_BK_SCRATCH (TD_BK_BUFFER+1024u)   /* a pass's scratch: the manifest, the parse state and one path */
#define TD_BK_BUDGET_MS 500u       /* a query starts no further file once this much time has gone; it always finishes one */
#define TD_BK_MEMBERS_MAX 32u      /* members checked per pass; more sets TD_BK_UNSURE */
typedef struct {
 /* 0 and the size: the file exists. TD_BK_ABSENT: it does not. Negative: any other failure. */
 int (*stat)(void *ctx,const char *path,uint64_t *bytes);
 /* Up to cap bytes from offset 0 into buf; *got the count. 0, TD_BK_ABSENT or negative, as stat. Opens read only. */
 int (*read)(void *ctx,const char *path,uint8_t *buf,size_t cap,size_t *got);
 /* The volume's total and available bytes. */
 bool (*volume)(void *ctx,const char *path,uint64_t *total,uint64_t *available);
 uint32_t (*clock)(void *ctx);   /* ms */
 /* Is this what the running build's refresh published? name NULL: the whole manifest, data and bytes, once in a pass; it may
  * read a file. Then each member by name, with its size, when all are done; no file calls. NULL: nothing to compare with. */
 bool (*known)(void *ctx,const char *name,size_t n,const uint8_t *data,uint64_t bytes);
 void *ctx;
} TDBackupIO;
/* One pass over the backup, kept by the caller between queries: on real flash one query's time is enough for a few files only.
 * Zeroed before the first use and whenever the files may have changed (its scratch released first). */
enum {TD_BK_NONE,TD_BK_OPEN,TD_BK_DONE};
typedef struct {
 uint8_t stage,next;bool asked,match;     /* next: the first member not yet checked; asked: `known` had the manifest */
 uint32_t prep;                           /* ms that the last query took before its first member: 0 when it went on or kept a result */
 uint32_t size,ms;                        /* the manifest's size at the start; the time of all queries of this pass */
 TDBackupWord word;                       /* the counts so far; they never go back within a pass */
 void *scratch;                           /* TD_BK_SCRATCH bytes, 4-byte aligned, from the caller: before td_backup_step, kept while OPEN */
} TDBackupPass;
/* A finished result, for one stat: true and *out when the manifest still has the size it had. Otherwise the pass goes on, or
 * starts again when the size has changed. */
bool td_backup_kept(const TDBackupIO *io,TDBackupPass *pass,TDBackupWord *out);
/* One query's share: it finishes at least one more member and then stops at the budget. Not done: TD_BK_TIME is set and the
 * counts say how far it is. Done: the whole word, and pass->match says whether it is what `known` expects. A result that
 * something could not be checked for, or that stands before an adopt, isn't kept. */
void td_backup_step(const TDBackupIO *io,TDBackupPass *pass,TDBackupWord *out);
/* One pass of one query, nothing kept. Fills *out (flags, counts, sizes, time). scratch: TD_BK_SCRATCH bytes, 4-byte aligned, from the caller (no stack array of
 * that size; nothing kept after the call). A smaller scratch reports TD_BK_UNSURE and reads nothing. */
void td_backup_probe(const TDBackupIO *io,void *scratch,size_t bytes,TDBackupWord *out);
/* The installer's per-member window in bytes, by member name (0: a name the installer tables do not hold). */
uint32_t td_backup_window(const char *name,size_t n);
#endif
