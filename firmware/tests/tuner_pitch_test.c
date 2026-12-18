/* The tuner's pitch detector (src/tuner-v1/tuner_pitch.c) on made-up strings: accuracy, delay, noise, silence, two strings,
 * unsafe input, and the exact readings of its Python twin (tuner_model.py, tuner_vectors.inc). No recording is used. */
#include "../src/tuner-v1/tuner_pitch.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
enum {SEC=TU_RATE,HARMONICS=19,LONG=2880};          /* 180 ms: six readings, the last four over sound only */
static const double PI2=6.283185307179586;
typedef struct {const char *name;double hertz;} String;
static const String guitar[6]={{"E2",82.4069},{"A2",110.0},{"D3",146.8324},{"G3",195.9977},{"B3",246.9417},{"E4",329.6276}};
typedef struct {const char *name;unsigned n;double a[HARMONICS];} Shape;
static const Shape shapes[]={
 {"plain",5,{1,.5,.3,.2,.1}},{"weak fundamental",8,{.2,1,.8,.6,.4,.3,.2,.1}},{"very weak",8,{.05,1,.9,.7,.5,.4,.3,.3}},
 {"third loudest",6,{.3,.4,1,.6,.3,.2}},{"no fundamental",7,{0,1,1,.5,.5,.3,.3}},{"sine",1,{1}},{"almost only the third",5,{.02,.17,1,.5,.5}},
 {"no even ones",5,{.25,0,1,0,.4}}};
enum {SHAPES=sizeof shapes/sizeof *shapes};
static uint32_t seed=1;
static double uniform(void){seed=seed*1664525u+1013904223u;return (seed>>8)/16777216.0;}
static double gauss(void){double s=0;for(unsigned i=0;i<12;i++)s+=uniform();return s-6;}
/* Adds one plucked string of the given RMS from sample `from` on: a 2 ms attack, then a fall of 1.2 s to 1/e (faster for
 * high harmonics). stiff is the string's inharmonicity B. */
static void pluck(double *out,int n,int from,double hertz,const Shape *s,double rms,double stiff){
 double power=0;for(unsigned h=0;h<s->n;h++)power+=s->a[h]*s->a[h]/2;
 const double gain=rms/sqrt(power);
 for(unsigned h=1;h<=s->n;h++){
  const double f=hertz*h*sqrt((1+stiff*h*h)/(1+stiff)),at=uniform()*PI2,slow=(1+.15*(h-1))/1.2;
  if(f>7600)continue;
  for(int i=from;i<n;i++){const double t=(double)(i-from)/SEC;out[i]+=gain*s->a[h-1]*sin(PI2*f*t+at)*exp(-t*slow)*(1-exp(-t/.002));}
 }
}
static void hiss(double *out,int n,double rms){for(int i=0;i<n;i++)out[i]+=rms*gauss();}
static void to_pcm(const double *x,int16_t *out,int n){for(int i=0;i<n;i++){const double v=floor(x[i]+.5);out[i]=(int16_t)(v>32767?32767:v<-32768?-32768:v);}}
static double cents(const TUReading *r,double hertz){return 1200*log2(SEC*65536.0/r->period/hertz);}
/* Feeds n samples a hop at a time and keeps every reading. */
static unsigned listen(const double *x,int n,TUReading *out){
 static TUPitch p;static int16_t pcm[SEC];assert(n<=SEC);to_pcm(x,pcm,n);tu_pitch_init(&p);unsigned made=0;
 for(int i=0;i+TU_HOP<=n;i+=TU_HOP){const unsigned k=tu_pitch_push(&p,pcm+i,TU_HOP,out+made);assert(k==1);made++;}
 return made;
}
static double buf[SEC];static TUReading got[SEC/TU_HOP+1];

/* 1. Every guitar string, 1 to 50 cents off both ways, eight mixtures of harmonics. */
static void accuracy(double below_db,double limit){
 static const double off[]={-50,-41,-33,-27,-18,-9,-5,-2,-1,0,1,2,5,9,18,27,33,41,50};double worst=0;
 for(unsigned s=0;s<6;s++)for(unsigned h=0;h<SHAPES;h++)for(unsigned d=0;d<sizeof off/sizeof *off;d++){
  const double f=guitar[s].hertz*pow(2,off[d]/1200);memset(buf,0,sizeof buf);pluck(buf,LONG,0,f,&shapes[h],1000,0);hiss(buf,LONG,1000*pow(10,-below_db/20));
  const unsigned n=listen(buf,LONG,got);assert(n==6);
  for(unsigned i=2;i<n;i++){
   if(got[i].kind!=TU_PITCH_OK||fabs(cents(&got[i],f))>limit){fprintf(stderr,"%s %+.0f cents, %s, noise -%.0f dB: kind %u clear %u, %.2f cents off\n",guitar[s].name,off[d],shapes[h].name,below_db,got[i].kind,got[i].clear,got[i].period?cents(&got[i],f):0.0);abort();}
   if(fabs(cents(&got[i],f))>worst)worst=fabs(cents(&got[i],f));
  }
 }
 printf("accuracy, noise %.0f dB below the string: within %.2f cents (limit %.1f)\n",below_db,worst,limit);
}
/* 2. Real strings are stiff: their harmonics are sharp. The reading may move up by a little, and only up. */
static void stiff(void){
 static const double b[6]={5e-5,8e-5,6e-5,6e-5,1e-4,3e-5};double worst=0;
 for(unsigned s=0;s<6;s++)for(unsigned h=0;h<4;h++){memset(buf,0,sizeof buf);pluck(buf,LONG,0,guitar[s].hertz,&shapes[h],1000,b[s]);const unsigned n=listen(buf,LONG,got);
  for(unsigned i=2;i<n;i++){assert(got[i].kind==TU_PITCH_OK);const double e=cents(&got[i],guitar[s].hertz);assert(e>-.3&&e<2);if(e>worst)worst=e;}}
 printf("stiff strings: at most %.2f cents sharp\n",worst);
}
/* 3. From a pluck in a quiet room to the first reading from which on all are within 2 cents. */
static void delay(void){
 double worst=0;
 for(unsigned s=0;s<6;s++)for(unsigned h=0;h<4;h++)for(int at=0;at<TU_HOP;at+=40){
  const int from=3*TU_HOP-at,n=11*TU_HOP;const double f=guitar[s].hertz*pow(2,17/1200.0);memset(buf,0,sizeof buf);pluck(buf,n,from,f,&shapes[h],1000,5e-5);hiss(buf,n,10);
  const unsigned k=listen(buf,n,got);double right=-1;
  for(unsigned i=0;i<k;i++){const double ms=((double)(i+1)*TU_HOP-from)*1000/SEC;if(ms<=0){assert(got[i].kind!=TU_PITCH_OK);continue;}
   if(got[i].kind==TU_PITCH_OK&&fabs(cents(&got[i],f))>50)assert(!"a wrong note on the way in");
   if(got[i].kind==TU_PITCH_OK&&fabs(cents(&got[i],f))<=2){if(right<0)right=ms;}else right=-1;}
  assert(right>0);if(right>worst)worst=right;
 }
 assert(worst<100);printf("delay: %.0f ms at most (limit 100)\n",worst);
}
/* 4. No note in silence, noise, or sound that only sounds alike by chance. */
static void nothing(void){
 memset(buf,0,sizeof buf);unsigned n=listen(buf,SEC,got);for(unsigned i=0;i<n;i++)assert(got[i].kind==TU_SILENT&&!got[i].period);
 for(int i=0;i<SEC;i++)buf[i]=20000;   /* a constant: only its start is sound */
 n=listen(buf,SEC,got);for(unsigned i=12;i<n;i++)assert(got[i].kind==TU_SILENT);
 for(unsigned r=0;r<40;r++){memset(buf,0,sizeof buf);hiss(buf,SEC,r%2?300:3000);if(r>=20){double sum=0;for(int i=0;i<SEC;i++){sum=sum*.98+buf[i];buf[i]=sum*.2;}}
  n=listen(buf,SEC,got);for(unsigned i=0,run=0;i<n;i++){assert((got[i].kind==TU_UNCLEAR||got[i].kind==TU_MIXED)&&!got[i].period);run=got[i].kind==TU_MIXED?run+1:0;assert(run<5);}}   /* the page speaks up after ten in a row */
 puts("silence, a constant and noise: no note");
}
/* 5. Two open strings at once, every pair: equally loud, the higher one quieter, the lower one quieter (tuning from low to
 * high with strings that still ring). third: how many readings in 1,000 may give a note that nobody plays; none: how many may
 * give no note. One ten times quieter: the loud one, within 10 cents. Pairs an octave, a twelfth or two octaves apart (E2-B3,
 * E2-E4, A2-E4) sound like one string with strong harmonics: there the lower name is right too. */
static void two(void){
 static const struct {double a,b;unsigned third,none;} loud[7]={{1,1,0,850},{1,.5,10,700},{1,.2,0,20},{1,.1,0,0},{.5,1,10,850},{.2,1,0,350},{.1,1,0,30}};
 for(unsigned q=0;q<sizeof loud/sizeof *loud;q++){unsigned all=0,none=0,third=0;
  for(unsigned a=0;a<6;a++)for(unsigned b=a+1;b<6;b++)for(unsigned h=0;h<4;h++)for(unsigned d=0;d<3;d++){
   static const double da[3]={0,7,-20},db[3]={0,-4,15};const double fa=guitar[a].hertz*pow(2,da[d]/1200),fb=guitar[b].hertz*pow(2,db[d]/1200);
   memset(buf,0,sizeof buf);pluck(buf,LONG,0,fa,&shapes[h],1000*loud[q].a,0);pluck(buf,LONG,0,fb,&shapes[h],1000*loud[q].b,0);hiss(buf,LONG,10);const unsigned n=listen(buf,LONG,got);
   for(unsigned i=2;i<n;i++){
    all++;if(got[i].kind!=TU_PITCH_OK){none++;continue;}
    const double ea=fabs(cents(&got[i],fa)),eb=fabs(cents(&got[i],fb));third+=ea>=50&&eb>=50;
    if((loud[q].b<.15&&ea>10)||(loud[q].a<.15&&eb>10)){fprintf(stderr,"%s x%.1f and %s x%.1f, %s: reads %.1f Hz, clear %u\n",guitar[a].name,loud[q].a,guitar[b].name,loud[q].b,shapes[h].name,SEC*65536.0/got[i].period,got[i].clear);abort();}
   }
  }
  printf("two strings, lower x%.1f, higher x%.1f: %u readings, %u name none, %u name a third note\n",loud[q].a,loud[q].b,all,none,third);
  assert(third*1000<=all*loud[q].third&&none*1000<=all*loud[q].none);
 }
}
/* 6. The twin: integer recipes, compared bit by bit. */
typedef struct {const char *name;unsigned n;struct {uint32_t step;int amp;} v[16];int noise;struct {unsigned kind,clear;uint32_t period;} want;} Vector;
static const Vector vectors[]={
#include "tuner_vectors.inc"
};
static void twin(void){
 static int table[1024];static int16_t pcm[4*TU_HOP];for(unsigned i=0;i<1024;i++)table[i]=(int)floor(16384*sin(PI2*i/1024)+.5);
 for(unsigned c=0;c<sizeof vectors/sizeof *vectors;c++){const Vector *x=&vectors[c];uint32_t phase[16]={0},r=1;
  for(unsigned i=0;i<4*TU_HOP;i++){int64_t v=0;for(unsigned k=0;k<x->n;k++){v+=(int64_t)table[phase[k]>>22]*x->v[k].amp;phase[k]+=x->v[k].step;}
   r=r*1664525u+1013904223u;v=(v>>14)+((((int64_t)(r>>16)-32768)*x->noise)>>15);pcm[i]=(int16_t)(v>32767?32767:v<-32768?-32768:v);}
  TUPitch p;TUReading out={0};tu_pitch_init(&p);assert(tu_pitch_push(&p,pcm,4*TU_HOP,&out)==4);
  if(out.kind!=x->want.kind||out.clear!=x->want.clear||out.period!=x->want.period){fprintf(stderr,"twin: %s gives {%u,%u,%u}, not {%u,%u,%u}\n",x->name,out.kind,out.clear,out.period,x->want.kind,x->want.clear,x->want.period);abort();}
  /* the same samples as bytes, cut at odd places, from an odd address */
  TUPitch q;TUReading o2={0};tu_pitch_init(&q);static uint8_t raw[8*TU_HOP+1];memcpy(raw+1,pcm,8*TU_HOP);unsigned made=0,at=0,cut=1;
  while(at<8*TU_HOP){unsigned k=cut<8*TU_HOP-at?cut:8*TU_HOP-at;made+=tu_pitch_bytes(&q,raw+1+at,k,&o2);at+=k;cut=cut*5%997+1;}
  assert(made==4&&o2.kind==out.kind&&o2.clear==out.clear&&o2.period==out.period);
 }
 printf("twin: %zu signals read the same as the model, also as bytes cut anywhere\n",sizeof vectors/sizeof *vectors);
}
/* 7. Input nobody should send. The sanitizers watch every access. */
static unsigned round_period(unsigned round){return 2+round%700;}
static void unsafe(void){
 TUPitch *p=malloc(sizeof *p);int16_t *s=malloc(TU_WINDOW*sizeof *s);TUReading r={.kind=99};assert(p&&s);tu_pitch_init(p);
 assert(!tu_pitch_push(NULL,s,4,&r)&&!tu_pitch_push(p,NULL,4,&r)&&!tu_pitch_push(p,s,4,NULL)&&!tu_pitch_bytes(p,NULL,9,&r)&&!tu_pitch_bytes(NULL,s,9,&r)&&!tu_pitch_bytes(p,s,0,&r)&&r.kind==99);
 tu_pitch_init(NULL);tu_pitch_wipe(NULL);
 for(unsigned kind=0;kind<6;kind++)for(unsigned round=0;round<400;round++){
  for(unsigned i=0;i<TU_WINDOW;i++){const double u=uniform();s[i]=(int16_t)(kind==0?(u<.5?-32768:32767):kind==1?-32768:kind==2?(i&1?-32768:32767):kind==3?(i%round_period(round)<round_period(round)/2?32767:-32768):kind==4?(int)(u*65535)-32768:(u<.01?32767:0));}
  const unsigned n=1+(unsigned)(uniform()*(TU_WINDOW-1));if(tu_pitch_push(p,s,n,&r)){assert(r.kind<=TU_PITCH_OK&&r.clear<=1000);TUNote t;if(r.kind==TU_PITCH_OK){assert(r.period>=10u<<16&&r.period<=416u<<16&&tu_note(r.period,4400,&t));}else if(r.kind!=TU_MIXED)assert(!r.period);}
 }
 tu_pitch_wipe(p);for(size_t i=0;i<sizeof *p;i++)assert(!((uint8_t *)p)[i]);
 free(p);free(s);puts("unsafe input: refused or bounded; the state is zero after a wipe");
}
/* 8. Note names and cents. */
static void note(void){
 TUNote t;
 for(unsigned a4=4000;a4<=4800;a4+=7)for(unsigned m=28;m<=86;m++)for(int d=-49;d<=49;d+=7){
  const double f=a4/10.0*pow(2,(m-69.0)/12+d/1200.0);const uint32_t period=(uint32_t)(SEC*65536.0/f+.5);if(period<10u<<16||period>416u<<16)continue;
  assert(tu_note(period,a4,&t)&&t.midi==m&&fabs(t.cents256/256.0-d)<.05);
 }
 assert(!tu_note(0,4400,&t)&&!tu_note((10u<<16)-1,4400,&t)&&!tu_note((416u<<16)+1,4400,&t)&&!tu_note(UINT32_MAX,4400,&t)&&!tu_note(100u<<16,3999,&t)&&!tu_note(100u<<16,4801,&t)&&!tu_note(100u<<16,4400,NULL));
 puts("notes: every half step from 38.5 to 1,600 Hz, A4 from 400 to 480 Hz, within 0.05 cents");
}
int main(void){
 printf("state: %zu bytes\n",sizeof(TUPitch));
 accuracy(60,.5);accuracy(30,2);accuracy(20,2);stiff();delay();nothing();two();twin();unsafe();note();
 puts("PASS tuner pitch: strings, stiffness, delay, noise, two strings, twin, unsafe input, notes");
}
