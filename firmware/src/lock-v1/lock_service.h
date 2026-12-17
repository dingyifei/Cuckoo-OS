#ifndef TIO_LOCK_SERVICE_H
#define TIO_LOCK_SERVICE_H
// Applies a decoded TLK: command to the lock state and the record, and builds the TKA: reply. No stock calls.
#include "lock_codec.h"
#include "lock_core.h"
#include "lock_store.h"
/* What DIAG reports about head motion, since boot; all zero at boot. The time of the last report is kept on both clocks: the ms tick
 * (not shown to count through sleep) and PMU seconds (0 while not valid); the age is the longer of the two. */
typedef struct {uint32_t ms,s,tick_ms,tick_s;uint16_t lock_age;uint8_t motion,lock:3,seen:1,unsure:1;} TLKMotionLog;   // tick_*: the last tick; lock: TLK_DIAG_*; unsure: not the whole boot was seen
/* motion_start: sends "motion on" to the head-motion hook (NULL: none); MOTION_ON is refused when it fails. */
typedef struct {TLK lock;TLKSession session;TLRStored stored;bool motion_on,motion_supported;bool (*motion_start)(void);TLKMotionLog log;} TLKService;
void tlk_service_boot(TLKService *,const TLRIO *);
// allowed: the TLK gate (no OTA running, bonded, connected; not fold state or top app).
unsigned tlk_service_command(TLKService *,const TLKCommand *,TLKReply *,uint32_t now_ms,uint32_t now_s,uint32_t nonce,const uint8_t salt[TLK_SALT_LEN],bool allowed,const TLRIO *);
// A motion report was seen now; a tick ended now (or the lock was made); the glasses locked by themselves now (idle or fold), with
// or without reports waiting that no tick had handled.
void tlk_log_motion(TLKMotionLog *,uint32_t now_ms,uint32_t now_s);
void tlk_log_tick(TLKMotionLog *,uint32_t now_ms,uint32_t now_s);
void tlk_log_lock(TLKMotionLog *,uint32_t now_ms,uint32_t now_s,bool waiting);
// Writes the record if the lock state changed it (wrong tries, unlock after wrong tries). False when the write failed.
bool tlk_service_persist(TLKService *,const TLRIO *);
#endif
