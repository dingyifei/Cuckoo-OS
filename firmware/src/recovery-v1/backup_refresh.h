#ifndef BACKUP_REFRESH_H
#define BACKUP_REFRESH_H
#include <stdbool.h>
#include <stdint.h>

/* Logical file IDs only. No path or offset supplied by a phone reaches the filesystem.
 * The first eight IDs are the confirmed source, followed by the same files in recovery.
 * BR_TEMP is on the recovery volume. Record temporaries share their destination volume. */
enum { BR_AUDIO, BR_AP, BR_BTH, BR_APC1, BR_INSTALLER, BR_SMF, BR_VAD, BR_MANIFEST,
       BR_COUNT, BR_DEST=BR_COUNT, BR_TEMP=BR_DEST+BR_COUNT, BR_RECORD,
       BR_RECORD_TMP=BR_RECORD+2, BR_PUBLISHED=BR_RECORD_TMP+2, BR_PUBLISH_TMP,
       BR_REPAIR, BR_INCOMING=BR_REPAIR+BR_COUNT, BR_LIVE, BR_ATTEMPTS, BR_ATTEMPTS_TMP, BR_FILES, BR_CHUNK=4096, BR_MANIFEST_MAX=8192, BR_ABSENT=-2 };
enum BRState { BR_UNKNOWN, BR_CHECKING, BR_REFRESHING, BR_VERIFIED, BR_REQUIRED, BR_REPAIRING, BR_TRANSFER };
typedef struct { uint32_t bytes; uint8_t sha[32]; } BRMember;
typedef struct { uint8_t build[32]; BRMember member[BR_COUNT]; } BRPackage;
struct BRTable;
/* Single storage worker. size distinguishes ENOENT from I/O errors. put(0) truncates;
 * put at later offsets appends. sync includes flush and checked close. erase (also OK
 * when absent) and replace must commit the directory change before reporting success.
 * digest reads the whole named file and returns SHA-256 or fails, never a prefix. */
typedef struct {
 int (*size)(void *,unsigned);
 int (*get)(void *,unsigned,uint32_t,void *,unsigned);
 int (*put)(void *,unsigned,uint32_t,const void *,unsigned);
 bool (*sync)(void *,unsigned);
 bool (*erase)(void *,unsigned);
 bool (*replace)(void *,unsigned,unsigned);
 bool (*digest)(void *,unsigned,uint8_t [32]);
 /* Require exactly the canonical seven rows, destinations and content MD5s.
  * Callback must compare against the actual source; never trust OTA runtime info. */
 bool (*manifest_matches)(void *);
 /* Read the stock record now, not a cached version-match flag. */
 bool (*idle)(void *);
 bool (*advertising)(void *);
 /* Volatile, consumed once, set only by this boot's stock PEND -> idle confirm. */
 bool (*take_confirm)(void *);
 bool (*sha256)(void *,const void *,unsigned,uint8_t [32]);
 /* Local, never obtained from a repair session. The adapter hashes exactly
  * the running AP length with only the first word converted to erased bytes.
  * MD5 is used for the installer's JSON, not to authorize a payload. */
 const struct BRTable *table;
 bool (*live_hashes)(void *,unsigned,uint8_t [32],uint8_t [16]);
 /* Right before the published manifest is removed (replaced: a bit per member to be written): may this run go on? False
  * stops it with the old set whole. NULL: always. */
 bool (*enter)(void *,const BRPackage *,unsigned replaced);
 void *ctx; /* owned by this worker for its entire lifetime */
} BRIO;
/* Supplied by an authenticated dispatcher on EVERY call. Not credentials,
 * not values to be taken on trust from a command payload. */
typedef struct { uint32_t peer,connection,request; } BRSession;
typedef struct {
 const BRIO *io;
 uint8_t build[32];
 unsigned state;
 bool reserved;
 BRSession session;
 uint32_t offset;
 unsigned incoming,needed;
 BRPackage package,reference;
 bool have_reference;
 /* No manifest-sized objects on the worker stack. */
 uint8_t buffer[BR_CHUNK],manifest[BR_MANIFEST_MAX];
 unsigned copies;
} BRWorker;
/* Is this the publication receipt (the whole of BR_PUBLISHED) of this very build? Then *out is the set it names: hashed
 * file by file when it was written. It says nothing about the files now. */
enum { BR_RECEIPT_BYTES=328 };
bool br_receipt_fits(const void *data,unsigned bytes,const uint8_t build[32],BRPackage *out);
void br_init(BRWorker *,const BRIO *,const uint8_t build[32]);
enum BRState br_state(const BRWorker *);
/* Atomic ownership: once admitted no refresh or second admission until reinitialization
 * by the worker after transfer teardown and a fresh validation. */
bool br_admit(BRWorker *);
/* On a confirmed boot the AP length and companion pins come from trusted local
 * inputs, not a manifest under examination. No AP digest is embedded in itself. */
bool br_bind(BRWorker *,const BRPackage *pins,BRPackage *bound);
/* trusted is optional and NEVER a phone-supplied descriptor. When provided it must
 * already bind all seven files and the canonical filtered manifest to this confirmed
 * image. Idle alone is not confirmation. No trusted descriptor: use durable records. */
bool br_refresh(BRWorker *,bool confirmed,const BRPackage *trusted);
/* Only after a failed refresh on a confirmed boot. One sequential file at a
 * time, payloads only (0..6). The adapter cancels on disconnect, expiry or loss of authorization. */
bool br_begin(BRWorker *,const BRSession *,const uint8_t build[32]);
bool br_data(BRWorker *,const BRSession *,unsigned index,uint32_t offset,const void *,unsigned bytes);
bool br_finish(BRWorker *,const BRSession *);
void br_cancel(BRWorker *);
#endif
