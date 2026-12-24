#ifndef TIO_CUT_H
#define TIO_CUT_H
#include <stddef.h>
#include <string.h>
#include "tio_ui.h"
/* How wide a line of our pages is in the two pixel fonts, and the line cut to a width. Their letters all have one width: 24 px is the 12 px
 * table doubled (12 px a letter), 16 to 20 px is turbo-px16 (8 px a letter); Chinese and other wide characters take twice that. */
#define TIO_CELL 8u          /* a letter at 16, 18 and 20 px */
#define TIO_CELL_TITLE 12u   /* a letter at 24 px */
/* The width in px of the first n bytes of s, whole UTF-8 characters, with letters of `half` px. Never below the drawn width of a character these
 * fonts hold. */
static inline unsigned tio_cells(const char *s,size_t n,unsigned half){
 unsigned px=0;const unsigned char *p=(const unsigned char *)s;
 for(size_t i=0;i<n;i++){
  unsigned c=p[i];if(c>=0x80&&c<0xc0)continue;
  unsigned a=i+1<n?p[i+1]:0,b=i+2<n?p[i+2]:0;
  int one=c<0xe0&&!(c==0xc2&&(a==0xa9||a==0xae||(a>=0xbc&&a<=0xbe)));   /* (c), (r) and the fractions are wide */
  if(c==0xe2&&a==0x80&&((b>=0x98&&b<=0x9f)||b==0xa6))one=1;             /* curly quotes and the ellipsis are not */
  px+=one?half:half*2;
 }
 return px;
}
/* s in out (cap bytes, with the NUL), as it is when it fits width px at 16 to 20 px, else cut at a whole character and with "…" at its end, so
 * that a row too long for its box shows that it goes on instead of ending inside a letter. */
static inline void tio_cut(const char *s,unsigned width,char *out,size_t cap){
 size_t n=strlen(s);bool cut=n+1>cap||tio_cells(s,n,TIO_CELL)>width;
 if(cut){
  while(n&&(n+4>cap||tio_cells(s,n,TIO_CELL)+TIO_CELL>width)){n--;while(n&&((unsigned char)s[n]&0xc0)==0x80)n--;}
  while(n&&s[n-1]==' ')n--;
 }
 memcpy(out,s,n);memcpy(out+n,cut?"\xe2\x80\xa6":"",cut?4u:1u);
}
#endif
