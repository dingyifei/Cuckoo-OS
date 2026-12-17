#ifndef RECOVERY_DRAFT_STORAGE_H
#define RECOVERY_DRAFT_STORAGE_H
#include "backup_manifest.h"

/* Draft only: there are no VFS symbol bindings in this directory. Normalize
 * -1 + errno to negative errno immediately at the platform boundary. */
/* The private directory on nand_data that holds the seven retained members (never under ota/). */
#define RS_RETAINED_DIR "/mnt/nand_data/turbo_br_retained"
enum { RS_DATA, RS_OTA, RS_STAGE=BR_FILES, RS_FILES=RS_STAGE+BR_MANIFEST,
       RS_LITTLEFS=0x0a732923, RS_IO=5, RS_FULL=28 };
/* What one statfs says. free: blocks that a write can take, 0 when the answer makes no sense. */
typedef struct { unsigned type; uint32_t block,free; } RSVolume;
typedef struct {
    int (*mount)(void *,unsigned,RSVolume *);
    /* Regular files only; no links/directories. BR_ABSENT only while the file's volume is mounted: a missing volume is
     * another error, so no caller can take it for a missing file. */
    int (*size)(void *,const char *);
    int (*read_at)(void *,const char *,unsigned,void *,unsigned); /* one small read with its own descriptor; not used by the store */
    int (*create)(void *,const char *,unsigned,unsigned);
    int (*write)(void *,int,const void *,unsigned);
    int (*sync)(void *,int);
    int (*close)(void *,int);
    int (*sync_existing)(void *,const char *); /* no truncate, fsync + checked close */
    int (*unlink)(void *,const char *);
    int (*rename)(void *,const char *,const char *);
    int (*prepare_retained_dir)(void *); /* ensure private directory, no pruning */
    int (*open)(void *,const char *); /* for reading: a descriptor for close, at offset 0 */
    int (*read)(void *,int,unsigned,void *,unsigned,bool seek); /* at this offset; seek: the descriptor is elsewhere */
} RSVfs;
typedef struct {
    const RSVfs *ops;
    void *ctx;
    unsigned first_error, file, written;
    uint32_t got;      /* bytes read from files since rs_init */
    uint32_t moved;    /* bytes read from and written to files since rs_init */
    int fd;
    /* The one read descriptor, kept over a file's reads and closed before that file is written, renamed or removed: what is
     * read back after a write comes from a new descriptor. Never open when a public call of the app task returns. */
    int rfd;unsigned rfile,rat;
    RSVolume backup;   /* the backup volume at its last mount check */
    bool checked;      /* that check was rs_room's, for the manifest's removal right after it */
    bool attempted,reserved,fresh,invalid_attempt_tmp,transfer;
    /* Checked metadata consists of one small copied header plus, for the
     * two records, a slice of the worker's stable manifest buffer. */
    uint8_t header[sizeof(BRPackage)+2*sizeof(uint32_t)];
    const uint8_t *suffix;
    unsigned header_bytes,watch;
    bool watching,renamed;
    uint32_t (*clock)(void *);   /* ms, the worker's: with it, the mount checks are timed (mount_ms, mounts) */
    uint32_t mount_ms;unsigned mounts;
    bool (*checkpoint)(void *,unsigned);
    void *checkpoint_ctx;
} RSStore;
void rs_init(RSStore *,const RSVfs *,void *); /* once per boot, never per attempt */
const char *rs_path(unsigned);
int rs_size(RSStore *,unsigned);
int rs_get(RSStore *,unsigned,unsigned,void *,unsigned);
int rs_put(RSStore *,unsigned,unsigned,const void *,unsigned);
bool rs_sync(RSStore *,unsigned);
bool rs_erase(RSStore *,unsigned);
bool rs_replace(RSStore *,unsigned,unsigned);
bool rs_finish_io(RSStore *);
bool rs_reserve(RSStore *,bool fresh_confirm);
bool rs_retain(RSStore *);
bool rs_retire(RSStore *);
bool rs_mounted(RSStore *);
/* Right before the published manifest is removed, instead of rs_erase's own mount check: both volumes are mounted, and the
 * backup volume can take every member of `replaced` (bit per member), each written after the file it replaces is erased,
 * with RS_SPARE blocks left. False without an error: too little room. */
enum { RS_SPARE=2 };
bool rs_room(RSStore *,const BRPackage *,unsigned replaced);
#endif
