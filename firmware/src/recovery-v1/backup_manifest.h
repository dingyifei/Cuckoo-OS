#ifndef BACKUP_MANIFEST_H
#define BACKUP_MANIFEST_H
#include "backup_refresh.h"

/* Build-generated little-endian data only. The AP field is a length, not a
 * self-digest. The six companion records skip the AP in package order. */
enum { BR_TABLE_BYTES=224+BR_MANIFEST_MAX };
typedef struct BRTable {
 uint32_t ap_bytes;
 BRMember companion[BR_MANIFEST-1];
 uint16_t length,md5_at;
 uint8_t text[BR_MANIFEST_MAX];
} BRTable;
_Static_assert(sizeof(BRTable)==BR_TABLE_BYTES,"recovery image table ABI");
unsigned br_render_manifest(const BRTable *,unsigned bytes,const uint8_t md5[16],uint8_t out[BR_MANIFEST_MAX]);
bool br_check_manifest(const BRTable *,const uint8_t md5[16],const uint8_t *stored,unsigned bytes);
#endif
