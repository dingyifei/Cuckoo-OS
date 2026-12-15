#ifndef TIO_DUMP_MD5_H
#define TIO_DUMP_MD5_H
/* MD5 (RFC 1321), because the phone's stock file receiver checks one per file. Not a security measure. */
#include <stddef.h>
#include <stdint.h>
typedef struct {uint32_t s[4],bytes;uint8_t tail[64];} TDDHash;   /* messages under 4 GiB */
void tdd_md5_start(TDDHash *);
void tdd_md5_add(TDDHash *,const uint8_t *,size_t);
void tdd_md5_end(TDDHash *,uint8_t out[16]);
#endif
