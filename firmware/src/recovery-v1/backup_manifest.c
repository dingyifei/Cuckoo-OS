#include "backup_manifest.h"
#include <string.h>

static unsigned format(const BRTable *table,const uint8_t md5[16],uint8_t *out,const uint8_t *stored){
 static const uint8_t hex[]="0123456789abcdef";
 if(!table||!md5)return 0;
 unsigned n=table->length,at=table->md5_at;
 if(n>BR_MANIFEST_MAX||at+32>n)return 0;
 for(unsigned i=0;i<32;i++)if(table->text[at+i]!='@')return 0;
 if(stored){
  if(memcmp(stored,table->text,at)||memcmp(stored+at+32,table->text+at+32,n-at-32))return 0;
 }else memcpy(out,table->text,n);
 for(unsigned i=0;i<16;i++){
  uint8_t hi=hex[md5[i]>>4],lo=hex[md5[i]&15];
  if(stored){
   if(stored[at+2*i]!=hi||stored[at+2*i+1]!=lo)return 0;
  }else{
   out[at+2*i]=hi;out[at+2*i+1]=lo;
  }
 }
 return n;
}

unsigned br_render_manifest(const BRTable *table,unsigned bytes,const uint8_t md5[16],uint8_t out[BR_MANIFEST_MAX]){
 return bytes==sizeof *table&&out?format(table,md5,out,NULL):0;
}
bool br_check_manifest(const BRTable *table,const uint8_t md5[16],const uint8_t *stored,unsigned bytes){
 return table&&stored&&bytes&&bytes==table->length&&format(table,md5,NULL,stored)==bytes;
}
