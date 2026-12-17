#include "backup_manifest.h"
#include <string.h>

unsigned br_render_manifest(const BRTable *table,unsigned bytes,const uint8_t md5[16],uint8_t out[BR_MANIFEST_MAX]){
 static const uint8_t hex[]="0123456789abcdef";
 if(!table||bytes!=sizeof *table||!md5||!out)return 0;
 unsigned n=table->length,at=table->md5_at;
 if(n>BR_MANIFEST_MAX||at+32>n)return 0;
 for(unsigned i=0;i<32;i++)if(table->text[at+i]!='@')return 0;
 memcpy(out,table->text,n);
 for(unsigned i=0;i<16;i++){
  out[at+2*i]=hex[md5[i]>>4];
  out[at+2*i+1]=hex[md5[i]&15];
 }
 return n;
}
