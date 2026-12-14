#ifndef TIO_MEDIA_STORE_H
#define TIO_MEDIA_STORE_H
/* The "music from any app" switch (DESIGN-v2.1.md §5): TMS1, a 20-byte record in two banks,
 * /mnt/nand_data/turbo_media_v1_{0,1}.cfg, the same scheme as the language flag (lang_store.c).
 *   0 "TMS1" | 4 version 1 | 5 on (0/1) | 6..7 zero | 8 generation (u32, non-zero) | 12..15 zero | 16 CRC-32 of 0..15.
 * Both banks missing (read returns 0 bytes for each) reads on, with generation 0: music from any app is on by default
 * (DESIGN-v2.2.md §F3). A read error, a short record, a bad CRC, an unknown version, on > 1 and ambiguous banks all read
 * as off. Pure: IO through TMSIO.
 * TMG25: the record gates nothing any more (music from any app is always on; media_native.c reads it once at the guard
 * for the counters only and never writes it). tms_store stays for the tests and for the record's format. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
typedef struct { uint32_t generation; unsigned bank; bool readable; uint8_t on; } TMSStored;
typedef struct { void *ctx; int (*read)(void *, unsigned, uint8_t *, size_t); bool (*write)(void *, unsigned, const uint8_t *, size_t); } TMSIO;
void tms_file_encode(uint8_t *, unsigned on, uint32_t generation);
bool tms_file_decode(const uint8_t *, int, TMSStored *);
TMSStored tms_load(const TMSIO *);
/* Stores on/off and reads it back; true only when the read-back record is the one written (or nothing needed writing). */
bool tms_store(const TMSIO *, TMSStored *, unsigned on);
#endif
