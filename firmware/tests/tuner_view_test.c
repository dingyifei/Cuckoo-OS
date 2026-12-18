/* The tuner page's drawing (tuner_view.c) on fake widgets: what each state shows, where, in which colour, in both languages;
 * that pictures are made once and only swapped; that an unchanged picture draws nothing and a busy renderer is asked again;
 * and that a page that cannot be made leaves nothing behind. */
#include "../src/tuner-v1/tuner_view.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
enum {MAXO=16};
typedef struct {bool used,shown,canvas;unsigned font;int x,y,w,h;const char *text;uint32_t rgb;const uint8_t *px;unsigned pw,ph;} Obj;
static Obj o[MAXO];static int made,destroyed,calls,fail_at=-1;static bool idle_now=true;
static bool idle(void *c){(void)c;return idle_now;}
static void *mk(void){if(made==fail_at)return NULL;assert(made<MAXO);o[made]=(Obj){.used=true,.shown=true};return &o[made++];}
static void *root(void *c,void *p){(void)c;assert(p);return mk();}
static void *label(void *c,void *p,unsigned f){(void)c;assert(p==&o[0]);Obj *n=mk();if(n)n->font=f;return n;}
static void *canvas(void *c,void *p){(void)c;assert(p==&o[0]);Obj *n=mk();if(n)n->canvas=true;return n;}
static void place(void *c,void *p,int x,int y,int w,int h){(void)c;assert(x>=0&&y>=0&&w>0&&h>0&&x+w<=TIO_PAGE_W&&y+h<=TIO_PAGE_H);Obj *n=p;n->x=x;n->y=y;n->w=w;n->h=h;calls++;}
static void buffer(void *c,void *p,const uint8_t *d,unsigned w,unsigned h){(void)c;Obj *n=p;assert(n->canvas&&d&&!((uintptr_t)d&63)&&w%8==0);n->px=d;n->pw=w;n->ph=h;calls++;}
static void text(void *c,void *p,const char *s){(void)c;((Obj *)p)->text=s;calls++;}
static void visible(void *c,void *p,bool on){(void)c;((Obj *)p)->shown=on;calls++;}
static void color(void *c,void *p,uint32_t rgb){(void)c;((Obj *)p)->rgb=rgb;calls++;}
static void destroy(void *c,void *p){(void)c;assert(p==&o[0]);destroyed++;}
static const TNWidgets W={.idle=idle,.root=root,.canvas=canvas,.label=label,.place=place,.buffer=buffer,.text_static=text,.visible=visible,.destroy=destroy,.color=color};
static TUPage *v;static int parent;
static Obj *L(unsigned i){return v->labels[i];}
static void show(const TUPicture *p){assert(tu_page_draw(v,p));}
static unsigned peak(const uint8_t *px,unsigned n){unsigned m=0;while(n--)if(*px++>m)m=px[-1];return m;}
static TUView note(uint8_t state,char letter,bool sharp,uint8_t octave,int cents,bool tuned){
 return (TUView){.state=state,.letter=letter,.sharp=sharp,.octave=octave,.cents=(int8_t)cents,.way=(int8_t)(tuned?0:cents<0?-1:1),.tuned=tuned,.dot_x=(int16_t)(TU_MID_X-TU_DOT/2+cents*TU_PX_CENT)};
}
static void fresh(void){made=destroyed=0;memset(o,0,sizeof o);memset(v,0xa5,sizeof *v);assert(tu_page_open(v,&W,&parent));}
static uint32_t sum(const TUPage *p){uint32_t s=0;for(const uint8_t *b=p->line_px;b<(const uint8_t *)p->text;b++)s=s*31+*b;return s;}
int main(void){
 assert(!posix_memalign((void **)&v,64,sizeof *v));
 TUView s=note(TU_SHOW_PLAY,0,0,0,0,0);TUPicture p;
 fresh();for(int i=1;i<made;i++)assert(!o[i].shown);   /* nothing before the first picture */
 const uint32_t pictures=sum(v);
 /* listening: the words and the empty bar with its middle, no note, no mark */
 p=tu_picture(&s,TU_END_NONE,0,0);show(&p);
 Obj *line=v->line,*mark=v->mark,*t0=v->ticks[0],*t1=v->ticks[1];
 assert(!strcmp(L(TU_L_WORDS)->text,"Play a string")&&L(TU_L_WORDS)->rgb==TIO_LENS_HIGH&&L(TU_L_WORDS)->font==TIO_FONT_BODY);
 assert(line->shown&&t0->shown&&t1->shown&&!mark->shown&&!L(TU_L_NOTE)->shown&&!L(TU_L_OCTAVE)->shown);
 assert(line->w==408&&line->x+line->w/2==TU_MID_X&&line->h==TIO_TRACK_H&&peak(line->px,line->pw*line->ph)==56);
 assert(t0->x+t0->w/2==TU_MID_X&&t0->y+t0->h+4==TU_LINE_Y&&t1->y==TU_LINE_Y+TU_DOT+4&&peak(t0->px,64)==0x77);
 /* low E, 23 cents too low: the dot is 92 px left of the middle, on the bar; the note is large, the octave small */
 s=note(TU_SHOW_NOTE,'E',false,2,-23,false);p=tu_picture(&s,TU_END_NONE,0,0);show(&p);
 assert(!strcmp(L(TU_L_WORDS)->text,"Too low")&&!strcmp(L(TU_L_NOTE)->text,"E")&&!strcmp(L(TU_L_OCTAVE)->text,"2"));
 assert(L(TU_L_NOTE)->font==TIO_FONT_HERO&&L(TU_L_NOTE)->rgb==TIO_LENS_FULL&&L(TU_L_OCTAVE)->font==TIO_FONT_BODY&&L(TU_L_OCTAVE)->rgb==TIO_LENS_MID);
 assert(L(TU_L_NOTE)->x+L(TU_L_NOTE)->w/2==TU_MID_X&&L(TU_L_NOTE)->y+L(TU_L_NOTE)->h<=TIO_PAGE_B1&&L(TU_L_OCTAVE)->x>TU_MID_X);
 assert(mark->shown&&mark->x+mark->w/2==TU_MID_X-92&&mark->w==TU_DOT&&mark->pw==TU_DOT&&peak(mark->px,64)==255&&mark->y<line->y&&mark->y+mark->h>line->y+line->h);
 assert(sum(v)==pictures);
 /* the same picture again draws nothing; the bar's two ends still hold the dot */
 {const int n=calls;show(&p);assert(calls==n);}
 for(int c=-50;c<=50;c+=100){s=note(TU_SHOW_NOTE,'E',false,2,c,false);p=tu_picture(&s,TU_END_NONE,0,0);show(&p);assert(mark->x>=line->x&&mark->x+mark->w<=line->x+line->w);}
 assert(!strcmp(L(TU_L_WORDS)->text,"Too high"));
 /* a sharp moves the octave aside */
 {const int at=L(TU_L_OCTAVE)->x;s=note(TU_SHOW_NOTE,'F',true,4,8,false);p=tu_picture(&s,TU_END_NONE,0,0);show(&p);assert(!strcmp(L(TU_L_NOTE)->text,"F#")&&L(TU_L_OCTAVE)->x>at);}
 /* in tune: the dot is a bar on the middle, and the words and ticks are as bright as the note */
 s=note(TU_SHOW_NOTE,'A',false,2,1,true);p=tu_picture(&s,TU_END_NONE,0,0);show(&p);
 assert(!strcmp(L(TU_L_WORDS)->text,"In tune")&&L(TU_L_WORDS)->rgb==TIO_LENS_FULL&&mark->w==TU_BAR_W&&mark->x+mark->w/2==TU_MID_X&&peak(t0->px,64)==255);
 /* it stopped sounding: the same, darker */
 s.state=TU_SHOW_HELD;p=tu_picture(&s,TU_END_NONE,0,0);show(&p);
 assert(!strcmp(L(TU_L_NOTE)->text,"A")&&L(TU_L_NOTE)->rgb==TIO_LENS_MID&&L(TU_L_WORDS)->rgb==TIO_LENS_MID&&mark->shown&&peak(mark->px,mark->pw*mark->ph)==0x77&&peak(t0->px,64)==0x77);
 /* the two sentences, in both languages, without a note; the microphone's takes the bar away */
 s=note(TU_SHOW_TWO,0,0,0,0,0);p=tu_picture(&s,TU_END_NONE,0,0);show(&p);assert(!strcmp(L(TU_L_WORDS)->text,"Mute the other strings")&&line->shown&&!mark->shown&&!L(TU_L_NOTE)->shown&&!L(TU_L_OCTAVE)->shown);
 p=tu_picture(&s,TU_END_NONE,0,1);show(&p);assert(!strcmp(L(TU_L_WORDS)->text,"闷住其他弦"));
 p=tu_picture(&s,TU_END_MIC_OFF,0,0);show(&p);assert(!strcmp(L(TU_L_WORDS)->text,"The microphone is switched off")&&!line->shown&&!t0->shown&&!t1->shown&&!mark->shown&&!L(TU_L_NOTE)->shown);
 p=tu_picture(&s,TU_END_MIC_OFF,0,1);show(&p);assert(!strcmp(L(TU_L_WORDS)->text,"麦克风已关闭"));
 p=tu_picture(&s,TU_END_BUSY,0,0);show(&p);assert(!strcmp(L(TU_L_WORDS)->text,"The microphone is in use"));
 {const TUPicture q=tu_picture(&s,TU_END_TAKEN,0,0);assert(!memcmp(&p,&q,sizeof p));}
 p=tu_picture(&s,TU_END_BROKEN,0,0);show(&p);assert(!strcmp(L(TU_L_WORDS)->text,"The microphone did not start"));
 /* the knob: the pitch of A4 in place of the words, the note stays */
 s=note(TU_SHOW_NOTE,'A',false,4,-8,false);p=tu_picture(&s,TU_END_NONE,442,0);show(&p);assert(!strcmp(L(TU_L_WORDS)->text,"A4 = 442 Hz")&&L(TU_L_NOTE)->shown&&mark->shown);
 p=tu_picture(&s,TU_END_NONE,430,1);show(&p);assert(!strcmp(L(TU_L_WORDS)->text,"A4 = 430 Hz"));
 /* words that are on the lens are never written over: the next ones are in the other bank */
 {const char *was=L(TU_L_WORDS)->text;p=tu_picture(&s,TU_END_NONE,0,0);show(&p);assert(L(TU_L_WORDS)->text!=was&&!strcmp(was,"A4 = 430 Hz"));}
 assert(sum(v)==pictures);
 /* a busy renderer: nothing is touched, and the next try draws */
 {const int n=calls;p=tu_picture(&s,TU_END_NONE,441,0);idle_now=false;assert(!tu_page_draw(v,&p)&&calls==n&&!tu_page_close(v)&&!destroyed);idle_now=true;show(&p);assert(calls>n);}
 assert(tu_page_close(v)&&destroyed==1&&tu_page_close(v)&&destroyed==1&&!tu_page_draw(v,&p));
 /* a widget that cannot be made: the page says so and takes the others away */
 for(int n=0;n<8;n++){made=destroyed=0;fail_at=n;assert(!tu_page_open(v,&W,&parent)&&destroyed==(n>0));}
 fail_at=8;made=destroyed=0;assert(tu_page_open(v,&W,&parent)&&made==8);
 free(v);puts("PASS tuner view: every state, both languages, pictures made once, busy renderer, no widget");return 0;
}
