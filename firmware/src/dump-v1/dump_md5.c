#include "dump_md5.h"
#include <string.h>
static const uint32_t k[64]={
 0xd76aa478u,0xe8c7b756u,0x242070dbu,0xc1bdceeeu,0xf57c0fafu,0x4787c62au,0xa8304613u,0xfd469501u,
 0x698098d8u,0x8b44f7afu,0xffff5bb1u,0x895cd7beu,0x6b901122u,0xfd987193u,0xa679438eu,0x49b40821u,
 0xf61e2562u,0xc040b340u,0x265e5a51u,0xe9b6c7aau,0xd62f105du,0x02441453u,0xd8a1e681u,0xe7d3fbc8u,
 0x21e1cde6u,0xc33707d6u,0xf4d50d87u,0x455a14edu,0xa9e3e905u,0xfcefa3f8u,0x676f02d9u,0x8d2a4c8au,
 0xfffa3942u,0x8771f681u,0x6d9d6122u,0xfde5380cu,0xa4beea44u,0x4bdecfa9u,0xf6bb4b60u,0xbebfbc70u,
 0x289b7ec6u,0xeaa127fau,0xd4ef3085u,0x04881d05u,0xd9d4d039u,0xe6db99e5u,0x1fa27cf8u,0xc4ac5665u,
 0xf4292244u,0x432aff97u,0xab9423a7u,0xfc93a039u,0x655b59c3u,0x8f0ccc92u,0xffeff47du,0x85845dd1u,
 0x6fa87e4fu,0xfe2ce6e0u,0xa3014314u,0x4e0811a1u,0xf7537e82u,0xbd3af235u,0x2ad7d2bbu,0xeb86d391u,
};
static void block(uint32_t s[4],const uint8_t *p){
 static const uint8_t turn[4][4]={{7,12,17,22},{5,9,14,20},{4,11,16,23},{6,10,15,21}};
 uint32_t a=s[0],b=s[1],c=s[2],d=s[3],w[16];
 for(unsigned i=0;i<16;i++)w[i]=(uint32_t)p[4*i]|(uint32_t)p[4*i+1]<<8|(uint32_t)p[4*i+2]<<16|(uint32_t)p[4*i+3]<<24;
 for(unsigned i=0;i<64;i++){
  uint32_t f;unsigned g,r=turn[i/16][i%4];
  if(i<16){f=(b&c)|(~b&d);g=i;}else if(i<32){f=(d&b)|(~d&c);g=(5*i+1)&15;}else if(i<48){f=b^c^d;g=(3*i+5)&15;}else{f=c^(b|~d);g=(7*i)&15;}
  f+=a+k[i]+w[g];a=d;d=c;c=b;b+=f<<r|f>>(32-r);
 }
 s[0]+=a;s[1]+=b;s[2]+=c;s[3]+=d;
}
void tdd_md5_start(TDDHash *h){*h=(TDDHash){.s={0x67452301u,0xefcdab89u,0x98badcfeu,0x10325476u}};}
void tdd_md5_add(TDDHash *h,const uint8_t *p,size_t n){
 while(n){
  size_t at=h->bytes%64,take=64-at;if(take>n)take=n;
  if(take==64)block(h->s,p);else{memcpy(h->tail+at,p,take);if(at+take==64)block(h->s,h->tail);}
  h->bytes+=(uint32_t)take;p+=take;n-=take;
 }
}
void tdd_md5_end(TDDHash *h,uint8_t out[16]){
 static const uint8_t one=0x80,zero=0;uint32_t bytes=h->bytes;uint8_t bits[8];
 for(unsigned i=0;i<8;i++)bits[i]=(uint8_t)((uint64_t)bytes*8>>(8*i));
 tdd_md5_add(h,&one,1);while(h->bytes%64!=56)tdd_md5_add(h,&zero,1);
 tdd_md5_add(h,bits,8);for(unsigned i=0;i<16;i++)out[i]=(uint8_t)(h->s[i/4]>>(8*(i%4)));
}
