#include "tuner_pitch.h"
/* See tuner_pitch.h. Every value here has a bound, written beside it. Nothing divides 64-bit numbers (the module links no
 * compiler library): ratio() does it by hand. */
#define TU_FLOOR 144                    /* mean square after the filter's gain of 4: 3 steps RMS at the microphone */
#define TU_ONE (1u<<30)                 /* 1.0 of ratio() */
/* Two strings repeat together at a longer period, and better than the louder one alone does. With both limits at a tenth the
 * louder one is named once the other is about 14 dB quieter. At an eighth, two strings half as loud as each other give notes
 * that nobody plays. */
#define TU_NEAR (TU_ONE/10)             /* a shorter period wins when it is at most this much worse than the best one */
#define TU_CLEAR (TU_ONE/10)            /* one note: at most 10 % different from one period to the next, */
#define TU_CLEAR_LOW (TU_ONE/25)        /* 4 % below 60 Hz, where the pauses of two strings look like a low note */
#define TU_LOW (267u<<16)
#define TU_HIGH (80u<<16)               /* 200 Hz: no pair of strings repeats together faster than this, so step 4 is below it */
#define TU_PAIRS (213u<<16)             /* 75 Hz: above it, two open strings only repeat together as 3:4 or 3:5 */
#define TU_SLIP (TU_ONE/10)             /* step 3 stops when several periods differ this much more than one */
enum {TU_STRIDE=4,TU_HARMONICS=8,TU_LOST=32,TU_ONLY=8,TU_REST=64,TU_TRIES=6};
static const int16_t low_pass[TU_TAPS]={-24,-12,8,50,129,256,439,682,976,1309,1659,1999,2302,2541,2694,2752,
 2694,2541,2302,1999,1659,1309,976,682,439,256,129,50,8,-12,-24};   /* sums to 32768; 600 Hz, Hamming */
static const int8_t quarter[65]={0,3,6,9,12,16,19,22,25,28,31,34,37,40,43,46,49,51,54,57,60,63,65,68,71,73,76,78,81,83,85,88,
 90,92,94,96,98,100,102,104,106,107,109,111,112,113,115,116,117,118,120,121,122,122,123,124,125,125,126,126,126,127,127,127,127};
static int32_t sine(uint32_t phase){   /* 127*sin, phase 2^32 = one turn */
 unsigned i=phase>>24,q=i&63;switch(i>>6){case 0:return quarter[q];case 1:return quarter[64-q];case 2:return -quarter[q];default:return -quarter[64-q];}
}
static unsigned bits(uint64_t v){const uint32_t h=(uint32_t)(v>>32),l=(uint32_t)v;return h?64u-(unsigned)__builtin_clz(h):l?32u-(unsigned)__builtin_clz(l):0;}
/* a*2^shift/b, rounded down, for b>0; the top is cut at 2^32-1. At most 32+shift steps. */
static uint32_t ratio(uint32_t a,unsigned shift,uint32_t b){
 uint64_t q=0;uint64_t r=0;
 for(unsigned i=0;i<32+shift;i++){r=(r<<1)|(i<32?(a>>(31-i))&1u:0u);q<<=1;if(r>=b){r-=b;q|=1;}}
 return q>UINT32_MAX?UINT32_MAX:(uint32_t)q;
}
static int16_t clip(int32_t v){return (int16_t)(v>32767?32767:v<-32768?-32768:v);}
void tu_pitch_init(TUPitch *p){if(p)tu_pitch_wipe(p);}
void tu_pitch_wipe(TUPitch *p){if(!p)return;volatile uint8_t *b=(volatile uint8_t *)p;for(size_t i=0;i<sizeof *p;i++)b[i]=0;}

/* Step 1, one chunk of TU_CHUNK samples: the window moves up and the new end is the low-pass filter's output. The weights
 * are the same from both ends and add up to 32,912 in magnitude, so a sum stays below 2^31. Gain 4: a quiet string keeps
 * its small steps; a loud one is clipped evenly, which leaves its period alone. */
static void slide(TUPitch *p){
 int16_t *w=p->win;
 for(unsigned i=0;i+TU_CHUNK<TU_WINDOW;i++)w[i]=w[i+TU_CHUNK];
 for(unsigned n=0;n<TU_CHUNK;n++){
  const int16_t *a=p->in+n,*z=a+TU_TAPS-1;int32_t sum=(int32_t)a[TU_TAPS/2]*low_pass[TU_TAPS/2];
  for(unsigned i=0;i<TU_TAPS/2;i++)sum+=((int32_t)*a++ + *z--)*low_pass[i];
  w[TU_WINDOW-TU_CHUNK+n]=clip((sum+4096)>>13);
 }
 for(unsigned i=0;i<TU_TAPS-1;i++)p->in[i]=p->in[i+TU_CHUNK];
}

/* Step 2: like[k] for lag TU_LAG_MIN+2k, from every fourth sample. r = sum of a*b, m = sum of a*a+b*b over the same pairs,
 * like = 2r/m. At most 256 pairs: |r| < 2^38, m < 2^40. m is kept up to date instead of summed again. */
static void compare(TUPitch *p){
 const int16_t *w=p->win;int64_t head=0,late[2]={0,0};
 int last=((TU_WINDOW-TU_LAG_MIN-1)/TU_STRIDE)*TU_STRIDE;            /* the newest first-of-pair at the smallest lag */
 for(int i=0;i<=last;i+=TU_STRIDE)head+=(int32_t)w[i]*w[i];
 for(unsigned s=0;s<2;s++)for(int i=TU_LAG_MIN+(int)s*TU_LAG_STEP;i<TU_WINDOW;i+=TU_STRIDE)late[s]+=(int32_t)w[i]*w[i];
 for(int k=0;k<TU_LAGS;k++){
  const int lag=TU_LAG_MIN+k*TU_LAG_STEP;
  while(last+lag>=TU_WINDOW){head-=(int32_t)w[last]*w[last];last-=TU_STRIDE;}
  int64_t r=0;for(int i=0;i<=last;i+=TU_STRIDE)r+=(int32_t)w[i]*w[i+lag];
  const int64_t m=head+late[k&1];late[k&1]-=(int32_t)w[lag]*w[lag];
  const unsigned n=bits((uint64_t)m),cut=n>17?n-17:0;                 /* m>>cut < 2^17 and |2r| <= m */
  const int32_t den=(int32_t)(m>>cut),num=(int32_t)(r>>cut);
  p->like[k]=den>0?(int16_t)(num*32768/den):0;                        /* -65536 <= num <= 65535, so this fits 32 bits */
 }
}
/* Step 3: how different the window is from itself lag samples later: sum of (a-b)^2 over sum of a*a+b*b, TU_ONE = 1.0.
 * 0 = the same, 1 = nothing in common, 2 = upside down. Lags 8..TU_LONGEST+4. */
static uint32_t differ(TUPitch *p,int lag){
 for(unsigned i=0;i<TU_KEEP;i++)if(p->kept[i].lag==lag)return p->kept[i].off;
 const int16_t *w=p->win;uint64_t d=0,m=0;
 for(int i=0;i<TU_WINDOW-lag;i++){int32_t a=w[i],b=w[i+lag],c=a-b;d+=(uint64_t)((int64_t)c*c);m+=(uint32_t)(a*a)+(uint32_t)(b*b);}
 const unsigned n=bits(m),cut=n>31?n-31:0;                            /* d <= 2m, so d>>cut < 2^32 */
 const uint32_t den=(uint32_t)(m>>cut),off=den?ratio((uint32_t)(d>>cut),30,den):TU_ONE;
 p->kept[p->kept_at].lag=(int16_t)lag;p->kept[p->kept_at].off=off;p->kept_at=(uint8_t)((p->kept_at+1u)%TU_KEEP);
 return off;
}
/* The bottom nearest to lag, looked for up to span samples away and a few steps on. at: samples times 65536. */
static bool bottom(TUPitch *p,int lag,int span,uint32_t *at,uint32_t *off){
 for(unsigned step=0;step<4;step++){
  int best=lag;for(int t=lag-span;t<=lag+span;t++)if(t>=TU_LAG_MIN-4&&t<=TU_LONGEST+4&&differ(p,t)<differ(p,best))best=t;
  if(best==lag)break;
  lag=best;
 }
 if(lag-1<TU_LAG_MIN-4||lag+1>TU_LONGEST+4)return false;
 const uint32_t l=differ(p,lag-1),c=differ(p,lag),r=differ(p,lag+1);
 if(l<c||r<c)return false;
 const uint64_t bend=(uint64_t)(l-c)+(r-c);int32_t part=0;            /* the parabola's lowest point: (l-r)/2(l-2c+r) */
 if(bend){unsigned n=bits(bend),cut=n>31?n-31:0;const uint32_t b=(uint32_t)(bend>>cut);
  part=l>=r?(int32_t)ratio((l-r)>>cut,15,b):-(int32_t)ratio((r-l)>>cut,15,b);}
 *at=(uint32_t)(((int32_t)lag<<16)+part);*off=c;return true;          /* |part| <= 32768 because l,r >= c */
}
/* Step 4: the strength of harmonic h over whole periods, from every fourth sample. At most 256 products of 2^15*127. */
static uint64_t harmonic(const TUPitch *p,uint32_t step,unsigned h,int pairs){
 int32_t s=0,c=0;uint32_t phase=0;const uint32_t add=step*h*TU_STRIDE;
 for(int i=0;i<pairs;i++){const int32_t v=p->win[i*TU_STRIDE];s+=v*sine(phase);c+=v*sine(phase+0x40000000u);phase+=add;}
 s>>=4;c>>=4;return (uint64_t)((int64_t)s*s)+(uint64_t)((int64_t)c*c);
}
/* Two strings whose harmonics are the multiples of m and of n leave all the others empty; one string does not. */
static bool pair(const uint64_t *e,uint64_t all,unsigned m,unsigned n){
 uint64_t rest=0;for(unsigned h=1;h<=TU_HARMONICS;h++)if(h%m&&h%n)rest+=e[h];return rest*TU_REST<all;   /* e < 2^53, so this stays below 2^62 */
}
static bool one_string(const TUPitch *p,uint32_t period){
 const uint32_t periods=((uint32_t)TU_WINDOW<<16)/period,length=(uint32_t)(((uint64_t)periods*period)>>16);
 const int pairs=(int)((length+TU_STRIDE-1)/TU_STRIDE);
 /* one turn (2^32) divided by the period in samples: 2^48/period */
 const uint32_t step=ratio(0x80000000u,17,period);
 uint64_t e[TU_HARMONICS+1],all=0;e[0]=0;   /* no "={0}": that calls __aeabi_memclr8, which the module does not have */
 for(unsigned h=1;h<=TU_HARMONICS;h++){e[h]=harmonic(p,step,h,pairs);all+=e[h];}
 if((e[1]+e[2])*TU_LOST<e[3]+e[4]+e[5]&&(period>TU_PAIRS||pair(e,all,3,4)||pair(e,all,3,5)))return false;
 for(unsigned d=2;d<=3;d++){uint64_t rest=0;for(unsigned h=1;h<=TU_HARMONICS;h++)if(h%d)rest+=e[h];if(rest*TU_ONLY<all)return false;}
 return true;
}
static uint16_t per_mille(uint32_t off){return off>=TU_ONE?0:(uint16_t)(((uint64_t)(TU_ONE-off)*1000u)>>30);}
static void read_window(TUPitch *p,TUReading *out){
 out->kind=TU_SILENT;out->clear=0;out->period=0;
 uint64_t energy=0;for(unsigned i=0;i<TU_WINDOW;i++)energy+=(uint32_t)((int32_t)p->win[i]*p->win[i]);
 if((energy>>10)<TU_FLOOR)return;
 out->kind=TU_UNCLEAR;
 compare(p);
 uint16_t peak[TU_PEAKS];unsigned peaks=0;int at=-1;
 bool under=p->like[1]>p->like[0];                                   /* still falling from lag 0, or (above 1,000 Hz) already past the first dip */
 for(int k=0;k<TU_LAGS;k++){
  const int v=p->like[k];
  if(v<0){under=true;if(at>=0){if(peaks<TU_PEAKS)peak[peaks++]=(uint16_t)at;at=-1;}}
  else if(under&&(at<0||v>p->like[at]))at=k;
 }
 if(at>=0&&at<TU_LAGS-1&&peaks<TU_PEAKS)peak[peaks++]=(uint16_t)at;
 if(!peaks)return;
 unsigned top=0;for(unsigned i=1;i<peaks;i++)if(p->like[peak[i]]>p->like[peak[top]])top=i;
 const int highest=p->like[peak[top]];
 if(highest<8192)return;                                             /* less than half alike anywhere */
 for(unsigned i=0;i<TU_KEEP;i++)p->kept[i].lag=0;
 p->kept_at=0;
 uint32_t period,off,first,first_off;
 if(!bottom(p,TU_LAG_MIN+TU_LAG_STEP*(int)peak[top],2,&period,&off))return;
 unsigned tries=0;
 for(unsigned i=0;i<peaks&&tries<TU_TRIES;i++){
  if(p->like[peak[i]]*4<highest*3)continue;
  tries++;
  if(bottom(p,TU_LAG_MIN+TU_LAG_STEP*(int)peak[i],2,&first,&first_off)&&first_off<=off+TU_NEAR){period=first;off=first_off;break;}
 }
 out->clear=per_mille(off);
 if(off>(period<TU_LOW?TU_CLEAR:TU_CLEAR_LOW)){if(off<=TU_ONE/2)out->kind=TU_MIXED;return;}   /* it half repeats: more than one string */
 for(uint32_t k=1;;){
  const uint32_t fit=((uint32_t)TU_LONGEST<<16)/period;uint32_t next=2*k+1;if(next>fit)next=fit;
  if(next<=k)break;
  uint32_t far,far_off;
  if(!bottom(p,(int)((period*next+32768u)>>16),1,&far,&far_off)||far_off>off+TU_SLIP)break;
  period=far/next;k=next;
 }
 if(period<(uint32_t)(TU_LAG_MIN-2)<<16||period>(uint32_t)(TU_LAG_MAX+4)<<16)return;   /* what tu_note can name */
 out->period=period;out->kind=period<TU_HIGH||one_string(p,period)?TU_PITCH_OK:TU_MIXED;
}
/* One sample. |x-dc_last| <= 65535 and the blocker's gain is below 2, so |dc| < 2^25. */
static bool take(TUPitch *p,int16_t x,TUReading *out){
 p->dc+=((int32_t)x-p->dc_last)*256;p->dc_last=x;
 p->in[TU_TAPS-1+p->fresh]=clip(p->dc>>8);p->dc-=p->dc>>7;
 if(++p->fresh<TU_CHUNK)return false;
 p->fresh=0;slide(p);
 p->hop+=TU_CHUNK;if(p->hop<TU_HOP)return false;
 p->hop=0;read_window(p,out);return true;
}
unsigned tu_pitch_push(TUPitch *p,const int16_t *s,size_t n,TUReading *out){
 if(!p||!s||!out)return 0;
 unsigned made=0;for(size_t i=0;i<n;i++)if(take(p,s[i],out))made++;
 return made;
}
unsigned tu_pitch_bytes(TUPitch *p,const void *bytes,size_t n,TUReading *out){
 if(!p||!bytes||!out)return 0;
 const uint8_t *b=bytes;unsigned made=0;
 for(size_t i=0;i<n;i++){
  if(!p->have_odd){p->odd=b[i];p->have_odd=1;continue;}
  p->have_odd=0;const uint32_t v=(uint32_t)p->odd|((uint32_t)b[i]<<8);
  if(take(p,(int16_t)(v>=32768u?(int32_t)v-65536:(int32_t)v),out))made++;
 }
 return made;
}
/* log2 of v>0, times 2^20. 20 squarings. */
static uint32_t log2q20(uint32_t v){
 unsigned n=bits(v)-1;uint32_t y=v<<(31-n),out=n<<20;                /* y = 1.0..2.0 times 2^31 */
 for(unsigned b=1u<<19;b;b>>=1){uint64_t s=((uint64_t)y*y)>>31;if(s>>32){out|=b;s>>=1;}y=(uint32_t)s;}
 return out;
}
bool tu_note(uint32_t period,unsigned a4,TUNote *out){
 if(!out||a4<4000||a4>4800||period<(uint32_t)(TU_LAG_MIN-2)<<16||period>(uint32_t)(TU_LAG_MAX+4)<<16)return false;
 /* hertz*10 = 16000*10*65536/period: log2(160000)+16-log2(period)-log2(a4) octaves from A4; 69 half steps up for MIDI */
 const int32_t octaves=(int32_t)(log2q20(160000u)+(16u<<20))-(int32_t)log2q20(period)-(int32_t)log2q20(a4);
 const int32_t cents=(int32_t)(((int64_t)octaves*1200)>>12)+6900*256;   /* times 256; about 2,000..9,400 cents, always above 0 */
 const int32_t midi=(cents+50*256)/(100*256);
 out->midi=(uint8_t)midi;out->cents256=(int16_t)(cents-midi*100*256);return true;
}
