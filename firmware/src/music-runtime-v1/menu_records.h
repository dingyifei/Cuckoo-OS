#ifndef TIO_MENU_RECORDS_H
#define TIO_MENU_RECORDS_H
/* Stock 1.0.7.22 only (port-1 step 4c, decision D22 (b)): the module tiles as records in stock's own app list. Pure: no
 * stock call, no LVGL, no allocation of its own (the caller passes stock's allocator), so a host test can drive it.
 * A record is TIO_STOCK_RECORD_BYTES (20) bytes: a libc++ string id at +0, the launch gate type at +12, stock's hide flag
 * at +16. The module's ids are short-form strings (at most 10 characters: length << 1 in byte 0, the text and its NUL from
 * byte 1), so a module record owns no heap block; only the vector's buffer changes hands. */
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
typedef struct {uint8_t *begin,*end,*cap;} M8Records;   /* stock's vector header: the builder's result and the menu's copy */
enum {M8_RECORD_BYTES=20,M8_RECORD_MAX=64,M8_SHORT_MAX=10,M8_RECORD_TILES=7};
/* The long form of a record's id (bit 0 of byte 0 set): the length in the word at +4, the address of the text in the word at +8, 32 bits
 * each on the glasses. A 64-bit host test defines M8_ID_PTR to map that word into memory of its own. A record of type 1 is an app
 * that stock doesn't know: stock finds no entry for it and shows its placeholder. */
enum {M8_LONG_LENGTH=4,M8_LONG_TEXT=8,M8_RECORD_TYPE=12,M8_TYPE_NO_ENTRY=1};
#ifndef M8_ID_PTR
#define M8_ID_PTR(word) ((const char *)(uintptr_t)(word))
#endif
/* One id per module tile id 0..6 (Display, Navigation, Music, Focus, Tuner, My Apps, Camera; tile_config.h, version 4). */
static const char *const m8_record_ids[M8_RECORD_TILES]={"tio.disp","tio.nav","tio.music","tio.focus","tio.tuner","tio.apps","tio.cam"};
static inline unsigned m8_id_len(const char *s){unsigned n=0;while(s[n])n++;return n;}
/* The module tile id a record names (0..6), or -1. A long-form string is never one of ours. */
static inline int m8_record_tile(const uint8_t *r){
 if(r[0]&1u)return -1;unsigned n=r[0]>>1;if(n>M8_SHORT_MAX)return -1;
 for(int k=0;k<M8_RECORD_TILES;k++){const char *id=m8_record_ids[k];if(m8_id_len(id)!=n)continue;
  unsigned i=0;while(i<=n&&(uint8_t)id[i]==r[1+i])i++;if(i>n)return k;}
 return -1;
}
static inline uint32_t m8_record_word(const uint8_t *r,unsigned at){return *(const uint32_t *)(const void *)(r+at);}
/* True when record r carries the long-form id `name` of n characters. The text is read only when the record's own length is n, and never
 * past n characters. */
static inline bool m8_record_is(const uint8_t *r,const char *name,unsigned n){
 if(!(r[0]&1u)||m8_record_word(r,M8_LONG_LENGTH)!=n)return false;
 const uint32_t at=m8_record_word(r,M8_LONG_TEXT);if(!at)return false;
 const char *text=M8_ID_PTR(at);
 for(unsigned i=0;i<n;i++)if(text[i]!=name[i])return false;
 return true;
}
/* The record count of a vector header, or -1 unless it is an ordered whole vector of at most M8_RECORD_MAX records. */
static inline int m8_records_count(const M8Records *v){
 if(!v->begin)return v->end||v->cap?-1:0;
 if(v->end<v->begin||v->cap<v->end)return -1;size_t b=(size_t)(v->end-v->begin);
 return b%M8_RECORD_BYTES||b/M8_RECORD_BYTES>M8_RECORD_MAX?-1:(int)(b/M8_RECORD_BYTES);
}
/* Rebuilds *v as stock's records in stock's order (minus any record that carries one of our ids), then one record per
 * module tile id in ids[0..count) (type 0, hide flag 0), in one new block from alloc of exactly that size; the old block
 * goes to release. Stock's records are moved bitwise (a libc++ string holds no pointer to itself) and never changed.
 * Returns the number of module records written; on any failure -1, and *v is as it was. */
static inline int m8_records_append(M8Records *v,const uint8_t *ids,unsigned count,void *(*alloc)(size_t),void (*release)(void *)){
 int n=m8_records_count(v);if(n<0||count>M8_RECORD_TILES)return -1;
 for(unsigned k=0;k<count;k++)if(ids[k]>=M8_RECORD_TILES)return -1;
 unsigned keep=0;for(int i=0;i<n;i++)if(m8_record_tile(v->begin+(size_t)i*M8_RECORD_BYTES)<0)keep++;
 if(keep+count>M8_RECORD_MAX)return -1;
 size_t bytes=(size_t)(keep+count)*M8_RECORD_BYTES;uint8_t *b=NULL;
 if(bytes){b=alloc(bytes);if(!b)return -1;}
 uint8_t *w=b;
 for(int i=0;i<n;i++){const uint8_t *r=v->begin+(size_t)i*M8_RECORD_BYTES;if(m8_record_tile(r)>=0)continue;
  for(unsigned j=0;j<M8_RECORD_BYTES;j++)w[j]=r[j];w+=M8_RECORD_BYTES;}
 for(unsigned k=0;k<count;k++){const char *id=m8_record_ids[ids[k]];unsigned len=m8_id_len(id);
  for(unsigned j=0;j<M8_RECORD_BYTES;j++)w[j]=0;w[0]=(uint8_t)(len<<1);for(unsigned j=0;j<=len;j++)w[1+j]=(uint8_t)id[j];
  w+=M8_RECORD_BYTES;}
 if(v->begin)release(v->begin);
 v->begin=b;v->end=v->cap=b?b+bytes:NULL;return (int)count;
}
#endif
