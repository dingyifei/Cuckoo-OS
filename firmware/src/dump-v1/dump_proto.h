#ifndef TIO_DUMP_PROTO_H
#define TIO_DUMP_PROTO_H
/* The two stock file-share messages the dump sends on business 0x11, and the segment's names. Pure code. The bytes are
 * the ones stock's own sender puts on the link (protobuf, zero fields left out; decomp emu/c35-logtask captures). */
#include <stddef.h>
#include <stdint.h>
/* A transfer's id has the shape of stock's own log transfers, 32 hex digits: "tiodump1" in ASCII, the session, the
 * sequence. Nothing shows that the phone's stock receiver takes any other shape. */
#define TDP_UUID_PREFIX "74696f64756d7031"
#define TDP_UUID_BYTES 33u
#define TDP_NAME_BYTES 160u
#define TDP_CHUNK_HEAD 64u      /* room for everything of a FileChunk before its data */
#define TDP_INFO_BYTES 256u
#define TDP_BAD_PAGES 8u
typedef struct {uint32_t session,sequence,offset,length,corrected,lost;uint32_t bad[TDP_BAD_PAGES];uint8_t region;} TDPSegment;
void tdp_uuid(char out[TDP_UUID_BYTES],uint32_t session,uint32_t sequence);
/* tio-dump1.<session>.<sequence>.<region>.<offset>.<length>.c<corrected>.u<lost>[.p<page>,<page>...].bin, hex without
 * leading zeros except the session and sequence (8 digits), region decimal; pages are pages of the region. Returns its length. */
size_t tdp_name(char out[TDP_NAME_BYTES],const TDPSegment *);
/* TransferMessage{FileInfoSync}; md5 is 32 characters. Returns the length, at most TDP_INFO_BYTES. */
size_t tdp_info(uint8_t out[TDP_INFO_BYTES],const char *uuid,const char *name,uint32_t size,const char *md5);
/* TransferMessage{FileChunk} up to its data, written so that it ends right before data. Returns the head's length. */
size_t tdp_chunk_head(uint8_t *data,const char *uuid,uint32_t id,uint32_t start,uint32_t size);
void tdp_hex(char *out,uint32_t v,unsigned digits);
size_t tdp_number(char *out,uint32_t v,unsigned base);   /* base 10 or 16, no leading zeros, no NUL; at most 10 characters */
#endif
