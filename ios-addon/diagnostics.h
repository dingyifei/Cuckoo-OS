#ifndef TURBO_DIAGNOSTICS_V1_H
#define TURBO_DIAGNOSTICS_V1_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include "knob_calibration.h"

/* All access MUST use the same existing UI executor. Not an ISR/BT-thread API.
 * No allocator, timer, storage, Bluetooth or sleep-lock ownership in this core. */
#define TD_RING 64u
#define TD_WIRE_BYTES 256u
#define TD_CAPS_ALL 0x3fu
/* Every firmware from TMG6 on reports this build value and the name "TMG6". The phone reads no other; the firmware's copy of
 * this file also has the values of TMG4 and TMG5. */
#define TD_BUILD_TMG6 0x00060001u
#define TD_CAP_NAV_PASSING (1u<<8)
#define TD_CAP_NAV_SMOOTH 0x40u
#define TD_CAP_MUSIC_CONTROLS 0x80u
#define TD_CAPS_TMG5 (TD_CAPS_ALL|TD_CAP_NAV_SMOOTH|TD_CAP_MUSIC_CONTROLS)
#define TD_CAPS_TMG6 (TD_CAPS_TMG5|TD_CAP_NAV_PASSING)
/* TMG8: the glasses can show the carousel menu layout (layout record value 1). TMG7 and older never set it. */
#define TD_CAP_MENU_CAROUSEL (1u<<9)
#define TD_CAPS_TMG8 (TD_CAPS_TMG6|TD_CAP_MENU_CAROUSEL)
/* TMG9: the knob detent D is adjustable (300..600 in steps of 50, default 400) and the status "detent" field reports the live value.
 * TMG8 and older never set it. */
#define TD_CAP_KNOB_DETENT (1u<<10)
#define TD_CAPS_TMG9 (TD_CAPS_TMG8|TD_CAP_KNOB_DETENT)
/* TMG13: the glasses PIN lock (TLK:/TKA: family). */
#define TD_CAP_PIN_LOCK (1u<<11)
#define TD_CAPS_TMG13 (TD_CAPS_TMG9|TD_CAP_PIN_LOCK)
/* TMG18: the read-only battery readout (TBQ:/TBA: family). */
#define TD_CAP_BATTERY_INFO (1u<<12)
#define TD_CAPS_TMG18 (TD_CAPS_TMG13|TD_CAP_BATTERY_INFO)
/* TMG19: the charge hold for measurement (TBQ: HOLD / RELEASE) and readout pages 4 and 5. */
#define TD_CAP_BATTERY_HOLD (1u<<13)
#define TD_CAPS_TMG19 (TD_CAPS_TMG18|TD_CAP_BATTERY_HOLD)
/* TMG20: the automatic charge limit (TBQ: LIMIT) and the level byte the glasses report to the charging case. */
#define TD_CAP_BATTERY_LIMIT (1u<<14)
#define TD_CAPS_TMG20 (TD_CAPS_TMG19|TD_CAP_BATTERY_LIMIT)
/* TMG24: music from any app (the TMS:/TMR: switch and turbo_media_v1). Phones before C37 refuse a status with this bit,
 * so TMG24 needs at least C37 on the phone (phone_pins). */
#define TD_CAP_PHONE_MEDIA (1u<<15)
#define TD_CAPS_TMG24 (TD_CAPS_TMG20|TD_CAP_PHONE_MEDIA)
/* Bits of the caps word above TMG24's. Every bit is listed once, in firmware/status-bits.json, which a test compares with
 * this file and with the phone's copy. A phone that does not know a bit refuses the whole status that carries it, so the
 * phone that knows all of them goes on first. */
/* The read-only flash copy (TDQ:/TDR: family, dump-v1). */
#define TD_CAP_FLASH_DUMP (1u<<16)
/* The recovery backup status word (backup_probe.c): the glasses fill it on an explicit status query. */
#define TD_CAP_BACKUP_STATUS (1u<<17)
/* Fast knob turns in long lists have a setting (menu_config.h TML_PEER_FAST). */
#define TD_CAP_KNOB_FAST (1u<<19)
/* The text size of RayNeo's pages: the layout record and its messages carry it (menu_config.h TML_PEER_TEXT). */
#define TD_CAP_TEXT_SIZE (1u<<20)
/* Retired: TMG27 up to 1.0.7.22.1 looked for a wear chip and sent the result with this bit. No later firmware sets it. The bit
 * and the result's place in the status stay taken, and the phone still reads both from those glasses. */
#define TD_CAP_WEAR_PROBE (1u<<21)
/* The glasses shell's read-only commands, Tier A (TSQ: requests, turbo_shell_v1 replies; shell-v1, TMG27). Bit 22 goes on the
 * phone first: a phone that does not know it refuses the whole status. */
#define TD_CAP_SHELL_A (1u<<22)
/* The dashboard board is there. The glasses clear it on a start whose boot guard has switched the board off; before the
 * guard's decision, about 30 s after a start, it is set. */
#define TD_CAP_BOARD (1u<<23)
/* The glasses take a layout for the board (the TBS:/TBR: family), with the board on or off. */
#define TD_CAP_BOARD_STORE (1u<<24)
/* The glasses give a screenshot of what they draw (TDQ: SHOT, dump-v1). They clear it, as the board's bit, on a start whose
 * boot guard has switched our features off. It goes on the phone first: a phone that does not know it refuses the whole status. */
#define TD_CAP_SCREENSHOT (1u<<25)
/* What this glasses status says it can do; the state bits come on top of it. */
#define TD_CAPS_SENT (TD_CAPS_TMG24|TD_CAP_FLASH_DUMP|TD_CAP_BACKUP_STATUS|TD_CAP_KNOB_FAST|TD_CAP_TEXT_SIZE|TD_CAP_SHELL_A|TD_CAP_BOARD|TD_CAP_BOARD_STORE|TD_CAP_SCREENSHOT)
/* A state, not a capability: this start runs on the controller file embedded in the AP, because stock could not use
 * /mnt/nand_resource/bt_controller.bin (btc-fallback-v1). Clear on every healthy start. */
#define TD_STATE_OWN_BTC (1u<<18)
/* What a TMG6-build status may carry: the one mask of the codec, so a new bit is added here and in the list only. */
#define TD_BITS_KNOWN (TD_CAPS_SENT|TD_CAP_WEAR_PROBE|TD_STATE_OWN_BTC)
enum {TD_SAMPLE=0,TD_STATUS=1,TD_CALIBRATION=2};
enum {TD_EXT_NAND=1,TD_EXT_TILES=2,TD_EXT_LANGUAGE=4,TD_EXT_CALIBRATION=8,TD_EXT_BACKUP=16,TD_EXT_WEAR=32};
/* Backup status word flags. Each says what the glasses saw on /mnt/nand_ota (and two files of /mnt/nand_data/ota), read only. */
enum {
 TD_BK_MANIFEST=1u<<0,    /* /mnt/nand_ota/OtaFileInfo.json exists (the installer's first test) */
 TD_BK_READ=1u<<1,        /* it was read whole */
 TD_BK_ARRAY=1u<<2,       /* it parses as JSON with an array at the root */
 TD_BK_OTA_LISTED=1u<<3,  /* an item has Name "nuttx_ota.bin" and BurnMode 1 (the installer's two-pass rollback needs it) */
 TD_BK_ADOPT_OWED=1u<<4,  /* /mnt/nand_data/ota/OtaFileInfo.json and OtaValidationConfirmed both exist: an adopt is still owed */
 TD_BK_ADOPTING=1u<<5,    /* /mnt/nand_ota/.OtaFileInfo.json.adopting exists: an adopt is under way or was cut off */
 TD_BK_VOLUME=1u<<6,      /* free_kib and total_kib are valid (statfs of /mnt/nand_ota) */
 TD_BK_TOO_BIG=1u<<7,     /* the manifest is larger than the reader's buffer: not parsed */
 TD_BK_UNSURE=1u<<8,      /* something could not be checked the installer's way (see backup_probe.c); never a pass */
 TD_BK_TIME=1u<<9,        /* the time budget ran out before every member was checked */
 TD_BK_REFRESH=7u<<10,    /* bits 10 to 12: a TDBackupRefresh */
 TD_BK_ALL=0x1fffu
};
#define TD_BK_REFRESH_SHIFT 10u
/* What the glasses know about the backup beyond the flags above. Firmware that doesn't keep the backup itself sends 0. A phone
 * without these values refuses every status whose state isn't 0, so the phone that knows them goes on first. */
enum TDBackupRefresh {
 TD_RF_OLD_STYLE=0,       /* no state: only the installer's checks above */
 TD_RF_RUNNING=1,         /* the backup is being written or checked; its file list may be absent meanwhile */
 TD_RF_VERIFIED=2,        /* the running build's backup: its contents were checked by hash when it was written; now every file is there with the right size */
 TD_RF_OLDER=3,           /* whole, but an earlier build's; reserved: TMG27 never sends it */
 TD_RF_NOT_COMPLETE=4,
 TD_RF_STALLED=5,         /* running for longer than the limit; a restart of the glasses ends it */
 TD_RF_NOT_KNOWN=6,
 TD_RF_REFUSED=7          /* never sent: td_decode's result for a state that the rest of the word contradicts */
};
typedef struct {
 uint32_t flags,bytes;          /* bytes: the sizes of the present members, summed (saturates) */
 uint8_t items,members,present,missing,failed;  /* array items; BurnMode 1/2 members; of those: found, absent, failing a check */
 uint16_t free_kib,total_kib,ms; /* the partition's free and total space; the time the read took */
} TDBackupWord;
static inline unsigned td_backup_refresh(const TDBackupWord *b){return (b->flags&TD_BK_REFRESH)>>TD_BK_REFRESH_SHIFT;}
/* "Verified" needs the whole filtered list: seven members, all there, nothing left open. Any other state goes with any word. */
static inline bool td_backup_refresh_fits(const TDBackupWord *b){
 const uint32_t need=TD_BK_MANIFEST|TD_BK_READ|TD_BK_ARRAY|TD_BK_OTA_LISTED,open=TD_BK_ADOPT_OWED|TD_BK_ADOPTING|TD_BK_TOO_BIG|TD_BK_UNSURE|TD_BK_TIME;
 unsigned state=td_backup_refresh(b);if(state!=TD_RF_VERIFIED)return state!=TD_RF_REFUSED;
 return (b->flags&(need|open))==need&&b->members==7&&b->present==7&&!b->missing&&!b->failed;
}
/* For the firmware, after td_backup_probe. td_encode refuses a word that doesn't fit and the glasses then send nothing, so a
 * state that doesn't fit (a probe that ran out of time, say) goes out as "not known". */
static inline void td_backup_refresh_put(TDBackupWord *b,unsigned state){
 if(state>=TD_RF_REFUSED)state=TD_RF_NOT_KNOWN;
 b->flags=(b->flags&~(uint32_t)TD_BK_REFRESH)|state<<TD_BK_REFRESH_SHIFT;
 if(!td_backup_refresh_fits(b))b->flags=(b->flags&~(uint32_t)TD_BK_REFRESH)|(uint32_t)TD_RF_NOT_KNOWN<<TD_BK_REFRESH_SHIFT;
}
/* The result of the retired wear-chip check (TMG27 up to 1.0.7.22.1): what one read-only pass over AP I2C ports 0..2 found
 * at the 7-bit addresses 0x28..0x2F (registers 0xFA WhoAmI and 0xFE revision only), with three positive controls read before and after it.
 * Only in a status reply, only from glasses with caps bit 21, only with TD_EXT_WEAR; the wire keeps it in two places that
 * were reserved and zero: `word` in bytes 108..111 (the reserved 20th metric) and `status` in byte 251. */
enum {
 TW_S_AFTER=1u<<0,   /* after the pass, all three controls answered again with their expected values (the bus recovered) */
 TW_S_TIME=1u<<1,    /* the time budget ran out before every address was read: the pass is incomplete */
 TW_S_AW=1u<<2,      /* control: AW21104 (indicator LED) at 0x30, register 0x00 read 0x40, on port 0 or 1 */
 TW_S_LIGHT=1u<<3,   /* control: W1160/W1161 (light sensor) at 0x48, register 0x3e read 0xe6, on port 0 or 1 */
 TW_S_OTS=1u<<4,     /* control: the OTS knob sensor at 0x74, register 0x1b read 0xa1, 0xb1 or 0xc1, on port 0 or 1 */
 TW_S_BUS0=1u<<5     /* TW_S_BUS0<<n: port n's bus could be opened (n = 0, 1, 2) */
};
#define TW_S_CONTROLS (TW_S_AW|TW_S_LIGHT|TW_S_OTS)
#define TW_S_BUSES (TW_S_BUS0*7u)
/* word: bits 0..4 hits, the (port, address) slots of 24 where either read was acknowledged; bits 5..6 the first hit's port and
 * bits 7..9 its address - 0x28 (ports in order 0, 1, 2, addresses rising); bit 10 its WhoAmI read was acknowledged; bit 11
 * its revision read was; bits 12..15 zero; bits 16..23 the WhoAmI byte, bits 24..31 the revision byte (each zero unless its
 * bit is set). The whole word is zero when there is no hit. */
#define TW_W_HITS(w) ((w)&31u)
#define TW_W_PORT(w) (((w)>>5)&3u)
#define TW_W_ADDR(w) (0x28u+(((w)>>7)&7u))
#define TW_W_WHO_OK (1u<<10)
#define TW_W_REV_OK (1u<<11)
#define TW_W_WHO(w) (((w)>>16)&0xffu)
#define TW_W_REV(w) ((w)>>24)
typedef struct {uint32_t word;uint8_t status;} TDWearWord;
#define TD_MAX_LEASE_MS 600000u
enum TDMetric {
 TD_LV_TOTAL, TD_LV_USED, TD_LV_PEAK, TD_LV_FREE, TD_LV_MAX_BLOCK,
 TD_SYS_TOTAL, TD_SYS_USED, TD_SYS_PEAK, TD_SYS_FREE, TD_SYS_MAX_BLOCK,
 TD_OWNED, TD_OWNED_PEAK, TD_ALLOC_FAILURES, TD_RX_COUNT, TD_RX_BYTES,
 TD_RX_MAX_MS, TD_RENDER_COUNT, TD_RENDER_MAX_MS, TD_ERRORS, TD_RESERVED,
 TD_METRICS
};
enum TDEventCode {TD_START=1,TD_STOP,TD_EXPIRED,TD_ALLOCATION_FAILED,TD_BAD_FREE,
 TD_RX,TD_RENDER,TD_ERROR,TD_SLOW_PROBE};
typedef struct {uint32_t sequence,tick_ms,code,a,b,c;} TDEvent;
typedef struct {
 uint32_t session,sequence,tick_ms,probe_ms,valid,build;
 uint32_t values[TD_METRICS],event_count,events_lost,flags;
 uint8_t kind,build_sha[32];uint32_t caps,extension_valid;
 uint64_t nand_total,nand_available;uint32_t tile_generation,detent;
 uint8_t language,language_source,calibration_state,calibration_result;
 uint32_t calibration_window,calibration_elapsed,calibration_samples;
 int64_t calibration_net;uint64_t calibration_absolute;
 uint32_t calibration_sequence,settings_flags;
 TDBackupWord backup;
 TDWearWord wear;
} TDSample;
typedef struct {
 uint32_t build,session,started,lease_ms,last_sample,sample_seq,event_seq;
 uint32_t values[TD_METRICS],valid,count,head,lost;
 bool enabled,sampled;
 TDEvent events[TD_RING];
} TDDiagnostics;
void td_init(TDDiagnostics *,uint32_t build);
bool td_start(TDDiagnostics *,uint32_t session,uint32_t now,uint32_t lease_ms);
void td_stop(TDDiagnostics *,uint32_t now);
bool td_active(TDDiagnostics *,uint32_t now);
void td_metric(TDDiagnostics *,enum TDMetric,uint32_t value,bool valid);
void td_event(TDDiagnostics *,uint32_t now,enum TDEventCode,uint32_t,uint32_t,uint32_t);
void td_allocation(TDDiagnostics *,uint32_t now,uint32_t bytes,bool success);
bool td_free(TDDiagnostics *,uint32_t now,uint32_t bytes);
void td_rx(TDDiagnostics *,uint32_t now,uint32_t bytes,uint32_t elapsed_ms);
void td_render(TDDiagnostics *,uint32_t now,uint32_t elapsed_ms);
/* Probe is called only when due, enabled and connected; must be nonblocking,
 * O(1), execute in owner context, and must not walk heaps or create logs. */
typedef void (*TDProbe)(void *,TDDiagnostics *);
typedef uint32_t (*TDClock)(void *);
bool td_sample(TDDiagnostics *,uint32_t now,bool connected,TDProbe,TDClock,void *,TDSample *);
size_t td_events(const TDDiagnostics *,TDEvent *,size_t capacity);
bool td_encode(const TDSample *,uint8_t *,size_t);
bool td_decode(const uint8_t *,size_t,TDSample *);
uint32_t td_crc(const void *,size_t);
bool td_nand_metrics(const void *,size_t,uint64_t *,uint64_t *);
#endif
