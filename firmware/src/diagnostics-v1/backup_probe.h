#ifndef TURBO_BACKUP_PROBE_H
#define TURBO_BACKUP_PROBE_H
/* The recovery backup status word: what the OTA installer would find in /mnt/nand_ota if it had to restore now.
 * The status word checks names, sizes and first bytes, so only the computer tool's COMPLETE opens a flash step.
 * Read only by construction: the I/O table below has no write, remove, rename, mkdir, mount or sync entry, so this core
 * cannot change a file. It runs only inside an explicit status query (diagnostics_service.c), never on the boot path. */
#include "diagnostics.h"
#define TD_BK_ABSENT 1             /* io stat/read: no such file (errno ENOENT) */
#define TD_BK_BUFFER 8192u         /* the manifest read buffer; stock 1.0.6.11's manifest is 2,901 bytes, 1.0.7.22's 3,548 */
#define TD_BK_SCRATCH (TD_BK_BUFFER+1024u)   /* the caller's scratch: the manifest, the parse state and one path */
#define TD_BK_BUDGET_MS 500u       /* no further file is opened once this much time has gone */
#define TD_BK_MEMBERS_MAX 32u      /* members checked per query; more sets TD_BK_UNSURE */
typedef struct {
 /* 0 and the size: the file exists. TD_BK_ABSENT: it does not. Negative: any other failure. */
 int (*stat)(void *ctx,const char *path,uint64_t *bytes);
 /* Up to cap bytes from offset 0 into buf; *got the count. 0, TD_BK_ABSENT or negative, as stat. Opens read only. */
 int (*read)(void *ctx,const char *path,uint8_t *buf,size_t cap,size_t *got);
 /* The volume's total and available bytes. */
 bool (*volume)(void *ctx,const char *path,uint64_t *total,uint64_t *available);
 uint32_t (*clock)(void *ctx);   /* ms */
 void *ctx;
} TDBackupIO;
/* Fills *out (flags, counts, sizes, time). scratch: TD_BK_SCRATCH bytes, 4-byte aligned, from the caller (no stack array of
 * that size; nothing kept after the call). A smaller scratch reports TD_BK_UNSURE and reads nothing. */
void td_backup_probe(const TDBackupIO *io,void *scratch,size_t bytes,TDBackupWord *out);
/* The installer's per-member window in bytes, by member name (0: a name the installer tables do not hold). */
uint32_t td_backup_window(const char *name,size_t n);
#endif
