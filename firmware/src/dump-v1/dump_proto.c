#include "dump_proto.h"
#include <string.h>
static const char digit[]="0123456789abcdef";
void tdp_hex(char *out,uint32_t v,unsigned digits){for(unsigned i=0;i<digits;i++)out[i]=digit[v>>(4*(digits-1-i))&15];}
size_t tdp_number(char *out,uint32_t v,unsigned base){
 char t[10];size_t n=0;do{t[n++]=digit[v%base];v/=base;}while(v);
 for(size_t i=0;i<n;i++)out[i]=t[n-1-i];return n;
}
void tdp_uuid(char out[TDP_UUID_BYTES],uint32_t session,uint32_t sequence){
 memcpy(out,TDP_UUID_PREFIX,16);tdp_hex(out+16,session,8);tdp_hex(out+24,sequence,8);out[32]=0;
}
size_t tdp_name(char out[TDP_NAME_BYTES],const TDPSegment *s){
 char *p=out;memcpy(p,"tio-dump1.",10);p+=10;tdp_hex(p,s->session,8);p+=8;*p++='.';tdp_hex(p,s->sequence,8);p+=8;*p++='.';
 p+=tdp_number(p,s->region,10);*p++='.';p+=tdp_number(p,s->offset,16);*p++='.';p+=tdp_number(p,s->length,16);
 *p++='.';*p++='c';p+=tdp_number(p,s->corrected,16);*p++='.';*p++='u';p+=tdp_number(p,s->lost,16);
 for(unsigned i=0;i<s->lost&&i<TDP_BAD_PAGES;i++){if(i)*p++=',';else{*p++='.';*p++='p';}p+=tdp_number(p,s->bad[i],16);}
 memcpy(p,".bin",5);return (size_t)(p-out)+4;
}
static uint8_t *varint(uint8_t *p,uint32_t v){while(v>127){*p++=(uint8_t)(v|128);v>>=7;}*p++=(uint8_t)v;return p;}
static uint8_t *text(uint8_t *p,uint8_t key,const char *s,size_t n){*p++=key;p=varint(p,(uint32_t)n);memcpy(p,s,n);return p+n;}
static uint8_t *number(uint8_t *p,uint8_t key,uint32_t v){if(v){*p++=key;p=varint(p,v);}return p;}
size_t tdp_info(uint8_t out[TDP_INFO_BYTES],const char *uuid,const char *name,uint32_t size,const char *md5){
 uint8_t body[TDP_INFO_BYTES-3],*p=text(body,0x0a,uuid,strlen(uuid));
 p=text(p,0x12,name,strlen(name));p=number(p,0x18,size);p=text(p,0x22,md5,32);p=number(p,0x28,17);   /* 17: what the phone's own files carry */
 size_t n=(size_t)(p-body);out[0]=0x0a;uint8_t *q=varint(out+1,(uint32_t)n);memcpy(q,body,n);return (size_t)(q-out)+n;
}
size_t tdp_chunk_head(uint8_t *data,const char *uuid,uint32_t id,uint32_t start,uint32_t size){
 uint8_t h[TDP_CHUNK_HEAD],in[TDP_CHUNK_HEAD],*p=text(in,0x0a,uuid,strlen(uuid));
 p=number(p,0x10,id);p=number(p,0x18,start);p=number(p,0x20,size);*p++=0x2a;p=varint(p,size);
 size_t n=(size_t)(p-in);h[0]=0x22;uint8_t *q=varint(h+1,(uint32_t)n+size);memcpy(q,in,n);q+=n;
 size_t total=(size_t)(q-h);memcpy(data-total,h,total);return total;
}
