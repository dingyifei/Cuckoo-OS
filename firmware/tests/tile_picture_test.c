/* tile_picture.h on the host: shrinks the pictures that tile_picture_host_test.py writes, for its comparison, and checks
 * here that every other source is refused with nothing written. Every block has its exact size, so ASan sees a read past it.
 *   tile_picture_test <pictures> <out>   a picture: w, h, stride, bytes, size (5 words), then its bytes; out: size x size levels */
#include "focus-v1/tile_picture.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static bool refuses(const void *source){
 uint8_t *out=malloc(28*28);assert(out);memset(out,0xa5,28*28);bool taken=fm_tile_picture(source,28,out);
 for(unsigned i=0;i<28*28;i++)assert(out[i]==0xa5);free(out);return !taken;
}
static uint8_t data_at[64+4*3];
static M8Image good(void){return (M8Image){.magic=0x19,.cf=9,.width=7,.height=3,.stride=4,.bytes=sizeof data_at,.data=data_at};}
int main(int argc,char **argv){
 assert(argc==3);FILE *in=fopen(argv[1],"rb"),*to=fopen(argv[2],"wb");assert(in&&to);uint32_t h[5];unsigned n=0;
 while(fread(h,sizeof h,1,in)==1){
  uint8_t *data=malloc(h[3]),*out=malloc(h[4]*h[4]);assert(data&&out&&fread(data,1,h[3],in)==h[3]);
  M8Image p={.magic=0x19,.cf=9,.width=(uint16_t)h[0],.height=(uint16_t)h[1],.stride=(uint16_t)h[2],.bytes=h[3],.data=data};
  assert(fm_tile_picture(&p,h[4],out)&&fwrite(out,1,h[4]*h[4],to)==h[4]*h[4]);free(data);free(out);n++;
 }
 fclose(in);assert(!fclose(to)&&n);
 M8Image p=good();uint8_t out[28*28];assert(fm_tile_picture(&p,28,out));
 assert(!fm_tile_picture(&p,2,out));                                                /* no room inside the margin */
 assert(refuses(NULL));                                                            /* a tile without a picture */
 for(unsigned i=1;i<4;i++){static const char name[]="/x/icon.bin";char *s=malloc(sizeof name+i);assert(s);memcpy(s+i,name,sizeof name);assert(refuses(s+i));free(s);}   /* a plug-in's icon: a file name, at any address */
 {char *s=malloc(2);assert(s);memcpy(s,"A",2);assert(refuses(s));free(s);}
 p=good();p.cf=16;assert(refuses(&p));p=good();p.cf=10;assert(refuses(&p));p=good();p.magic=0x18;assert(refuses(&p));   /* other formats */
 p=good();p.bytes--;assert(refuses(&p));p=good();p.bytes=63;assert(refuses(&p));p=good();p.bytes=0;assert(refuses(&p));  /* short data */
 p=good();p.height=4;assert(refuses(&p));p=good();p.stride=3;assert(refuses(&p));p=good();p.stride=0;assert(refuses(&p));
 p=good();p.width=0;assert(refuses(&p));p=good();p.height=0;assert(refuses(&p));p=good();p.data=NULL;assert(refuses(&p));
 printf("tile_picture: %u pictures shrunk, other sources refused\n",n);
}
