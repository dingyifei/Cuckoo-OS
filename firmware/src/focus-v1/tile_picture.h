#ifndef TIO_TILE_PICTURE_H
#define TIO_TILE_PICTURE_H
/* Stock 1.0.7.22 only: shrinks the picture of one of stock's own tiles into a grey canvas of size x size, so that the menu
 * draws it unscaled, the way it draws the module's tiles. Pure: no stock call, no LVGL.
 * Stock's picture (M8Image, menu8-renderer.h, the descriptor LVGL reads): magic 0x19, format 9 (I4): 16 colours of four
 * bytes (blue, green, red, alpha), then the rows, two pixels per byte, the left one in the high half. Stock loads it
 * whole before it gives it to a tile. On black, the brightness of a colour is green times alpha; stock's icons keep
 * their shades in alpha.
 * Each output pixel is the average of the picture's pixels whose centres lie in it; the longer side fills the canvas.
 * false, and nothing written: any other source. A plug-in's icon is one: its source is the name of a file, whose first
 * byte is a letter or '/', never the magic. */
#include "../menu8-renderer.h"
enum {FM_PICTURE_MAGIC=0x19,FM_PICTURE_I4=9,FM_PICTURE_COLORS=16};
/* The picture's pixels [*from, *to) of `side` that fall into output pixel k of `size`; at least one, also when it enlarges. */
static inline void fm_picture_span(uint32_t k,uint32_t side,uint32_t size,uint32_t *from,uint32_t *to){
 *from=(2*k*side+size)/(2*size);*to=(2*(k+1)*side+size)/(2*size);
 if(*from==*to){*from=(2*k+1)*side/(2*size);*to=*from+1;}
}
static inline bool fm_tile_picture(const void *source,unsigned size,uint8_t *out){
 const M8Image *p=source;if(!source||*(const uint8_t *)source!=FM_PICTURE_MAGIC||p->cf!=FM_PICTURE_I4)return false;
 const uint32_t w=p->width,h=p->height,stride=p->stride,side=w>h?w:h;
 if(!w||!h||!p->data||stride<(w+1)/2||p->bytes<FM_PICTURE_COLORS*4u||(p->bytes-FM_PICTURE_COLORS*4u)/stride<h)return false;
 const uint8_t *rows=p->data+FM_PICTURE_COLORS*4;uint8_t level[FM_PICTURE_COLORS];
 for(unsigned i=0;i<FM_PICTURE_COLORS;i++)level[i]=(uint8_t)((p->data[4*i+1]*p->data[4*i+3]+127u)/255);
 const uint32_t left=(side-w)/2,top=(side-h)/2;
 for(uint32_t y=0;y<size;y++){
  uint32_t y0,y1;fm_picture_span(y,side,size,&y0,&y1);
  for(uint32_t x=0;x<size;x++){
   uint32_t x0,x1,sum=0;fm_picture_span(x,side,size,&x0,&x1);
   for(uint32_t v=y0;v<y1;v++)for(uint32_t u=x0;u<x1;u++)if(v-top<h&&u-left<w)
    sum+=level[rows[(v-top)*stride+(u-left)/2]>>((u-left)&1?0:4)&15];
   const uint32_t n=(y1-y0)*(x1-x0);out[y*size+x]=(uint8_t)((sum+n/2)/n);
  }
 }
 return true;
}
#endif
