#include "tuner_view.h"
#include "../common-v1/tio_text.h"
#include <string.h>
TIO_PAGES_CHECK;
#define LEVEL(c) ((uint8_t)((c)>>8&255u))   /* canvas gray level = green channel */
_Static_assert(TU_LINE_W%8==0&&TU_BAR_W%8==0&&TU_DOT%8==0,"canvas rows are multiples of 8 bytes");
_Static_assert(TU_LINE_X>=TIO_CORE_X0&&TU_LINE_X+TU_LINE_W<=TIO_CORE_X1,"the bar stays inside the core");
TUPicture tu_picture(const TUView *s,TUEnd end,unsigned a4,unsigned lang){
 TUPicture p;memset(&p,0,sizeof p);p.lang=(uint8_t)lang;
 if(end){p.words=end==TU_END_MIC_OFF?TU_W_MIC_OFF:end==TU_END_BUSY||end==TU_END_TAKEN?TU_W_MIC_USED:TU_W_MIC_FAILED;return p;}
 p.bar=true;p.words=s->state==TU_SHOW_TWO?TU_W_MUTE:TU_W_PLAY;
 if(s->state==TU_SHOW_NOTE||s->state==TU_SHOW_HELD){
  p.note=true;p.held=s->state==TU_SHOW_HELD;p.tuned=s->tuned;p.letter=s->letter;p.sharp=s->sharp;p.octave=s->octave;
  p.mark_x=s->tuned?TU_MID_X-TU_BAR_W/2:s->dot_x;p.words=s->tuned?TU_W_IN:s->way<0?TU_W_LOW:TU_W_HIGH;
 }
 if(a4){p.words=TU_W_A4;p.a4=(uint16_t)a4;}
 return p;
}
static void put(char *d,const char *s){size_t n=0;while(n<TU_TEXT_MAX-1&&s[n]){d[n]=s[n];n++;}d[n]=0;}
static void words(char *d,const TUPicture *p){
 static const uint16_t keys[]={TT_TUNER_PLAY,TT_TUNER_LOW,TT_TUNER_HIGH,TT_TUNER_IN,TT_TUNER_MUTE,TT_TUNER_MIC_USED,TT_TUNER_MIC_OFF,TT_TUNER_MIC_FAILED,TT_TUNER_A4};
 const char *s=tio_text(keys[p->words],p->lang);if(p->words!=TU_W_A4){put(d,s);return;}
 size_t n=0;for(;*s&&n<TU_TEXT_MAX-4;s++){   /* "{}" is the pitch: three digits */
  if(s[0]=='{'&&s[1]=='}'){for(unsigned k=100;k;k/=10)d[n++]=(char)('0'+p->a4/k%10);s++;}else d[n++]=*s;}
 d[n]=0;
}
static void dot(uint8_t *px,uint8_t level){   /* a filled circle of TU_DOT */
 for(int y=0;y<TU_DOT;y++)for(int x=0;x<TU_DOT;x++){const int dx=2*x+1-TU_DOT,dy=2*y+1-TU_DOT;px[y*TU_DOT+x]=dx*dx+dy*dy<=TU_DOT*TU_DOT?level:0;}
}
static void wide(uint8_t *px,uint8_t level){   /* TU_BAR_W x TU_DOT, its corners off */
 memset(px,level,TU_BAR_W*TU_DOT);px[0]=px[TU_BAR_W-1]=px[(TU_DOT-1)*TU_BAR_W]=px[TU_DOT*TU_BAR_W-1]=0;
}
static void tick(uint8_t *px,uint8_t level){
 memset(px,0,TU_TICK_BOX*TU_TICK_H);for(unsigned y=0;y<TU_TICK_H;y++)for(unsigned x=0;x<TU_TICK_W;x++)px[y*TU_TICK_BOX+(TU_TICK_BOX-TU_TICK_W)/2+x]=level;
}
bool tu_page_open(TUPage *v,const TNWidgets *api,void *parent){
 if(!v||((uintptr_t)v&63u)||!api||!api->idle(api->ctx))return false;
 memset(v,0,sizeof *v);v->api=*api;void *c=api->ctx;
 memset(v->line_px,LEVEL(TIO_LENS_TRACK),sizeof v->line_px);
 tick(v->tick_px[0],LEVEL(TIO_LENS_MID));tick(v->tick_px[1],LEVEL(TIO_LENS_FULL));
 dot(v->dot_px[0],LEVEL(TIO_LENS_FULL));dot(v->dot_px[1],LEVEL(TIO_LENS_MID));
 wide(v->tuned_px[0],LEVEL(TIO_LENS_FULL));wide(v->tuned_px[1],LEVEL(TIO_LENS_MID));
 v->root=api->root(c,parent);if(!v->root)return false;
 api->place(c,v->root,0,0,TIO_PAGE_W,TIO_PAGE_H);
 const unsigned fonts[TU_LABELS]={TIO_FONT_BODY,TIO_FONT_HERO,TIO_FONT_BODY};
 const TIORect at[TU_LABELS]={tu_words_rect(),tu_note_rect(),tu_octave_rect(false)};
 bool ok=true;
 for(unsigned i=0;ok&&i<TU_LABELS;i++){
  if(!(v->labels[i]=api->label(c,v->root,fonts[i]))){ok=false;break;}
  api->place(c,v->labels[i],at[i].x,at[i].y,at[i].w,at[i].h);if(api->clip_text)api->clip_text(c,v->labels[i]);api->visible(c,v->labels[i],false);
 }
 ok=ok&&(v->line=api->canvas(c,v->root))&&(v->ticks[0]=api->canvas(c,v->root))&&(v->ticks[1]=api->canvas(c,v->root))&&(v->mark=api->canvas(c,v->root));
 if(!ok){api->destroy(c,v->root);memset(v,0,sizeof *v);return false;}
 api->place(c,v->line,TU_LINE_X,TU_LINE_Y+(TU_DOT-TIO_TRACK_H)/2,TU_LINE_W,TIO_TRACK_H);api->buffer(c,v->line,v->line_px,TU_LINE_W,TIO_TRACK_H);
 for(unsigned i=0;i<2;i++)api->place(c,v->ticks[i],TU_MID_X-TU_TICK_BOX/2,i?TU_LINE_Y+TU_DOT+4:TU_LINE_Y-4-TU_TICK_H,TU_TICK_BOX,TU_TICK_H);
 api->visible(c,v->line,false);api->visible(c,v->ticks[0],false);api->visible(c,v->ticks[1],false);api->visible(c,v->mark,false);
 v->open=true;return true;
}
static void color(TUPage *v,unsigned label,uint32_t rgb){if(v->api.color)v->api.color(v->api.ctx,v->labels[label],rgb);}
bool tu_page_draw(TUPage *v,const TUPicture *p){
 if(!v||!p||!v->open||!v->root)return false;
 if(v->drawn&&!memcmp(&v->shown,p,sizeof *p))return true;
 if(!v->api.idle(v->api.ctx))return false;
 const unsigned b=v->bank^1u;void *c=v->api.ctx;char (*t)[TU_TEXT_MAX]=v->text[b];
 words(t[TU_L_WORDS],p);
 t[TU_L_NOTE][0]=p->letter;t[TU_L_NOTE][1]=p->sharp?'#':0;t[TU_L_NOTE][2]=0;
 t[TU_L_OCTAVE][0]=(char)('0'+p->octave%10);t[TU_L_OCTAVE][1]=0;
 for(unsigned i=0;i<TU_LABELS;i++){if(i==TU_L_NOTE)tn_text_large(&v->api,v->labels[i],t[i],TIO_CORE_W);else v->api.text_static(c,v->labels[i],t[i]);v->api.visible(c,v->labels[i],i==TU_L_WORDS||p->note);}
 const TIORect o=tu_octave_rect(p->sharp);v->api.place(c,v->labels[TU_L_OCTAVE],o.x,o.y,o.w,o.h);
 color(v,TU_L_WORDS,p->held&&p->words!=TU_W_A4?TIO_LENS_MID:p->words==TU_W_IN?TIO_LENS_FULL:TIO_LENS_HIGH);
 color(v,TU_L_NOTE,p->held?TIO_LENS_MID:TIO_LENS_FULL);color(v,TU_L_OCTAVE,TIO_LENS_MID);
 v->api.visible(c,v->line,p->bar);
 for(unsigned i=0;i<2;i++){v->api.buffer(c,v->ticks[i],v->tick_px[p->tuned&&!p->held],TU_TICK_BOX,TU_TICK_H);v->api.visible(c,v->ticks[i],p->bar);}
 if(p->note){
  const unsigned w=p->tuned?TU_BAR_W:TU_DOT;
  v->api.place(c,v->mark,p->mark_x,TU_LINE_Y,(int)w,TU_DOT);v->api.buffer(c,v->mark,p->tuned?v->tuned_px[p->held]:v->dot_px[p->held],w,TU_DOT);
 }
 v->api.visible(c,v->mark,p->note);v->api.visible(c,v->root,true);
 v->bank=b;v->shown=*p;v->drawn=true;return true;
}
bool tu_page_close(TUPage *v){
 if(!v||!v->root)return true;
 if(!v->api.idle(v->api.ctx))return false;
 void *root=v->root;v->root=NULL;v->open=false;v->api.destroy(v->api.ctx,root);return true;
}
