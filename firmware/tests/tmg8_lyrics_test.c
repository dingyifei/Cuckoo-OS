#include "../src/music-runtime-v1/music_layout.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
/* TMG8 LyricStack (components/LyricStack/README.md): the current lyric is never truncated. Fit order, bottom-aligned on band B's edge:
 * 1) at most 2 lines of 24 px, next lyric shown; 2) at most 4 lines of 24 px growing up into band M, next hidden; 3) 5 lines of 16 px
 * (no 20 px step: it would draw the same turbo-px16 glyphs); only text beyond step 3 may end in an ellipsis. Pure layout: music.c and the wire are not involved. */
/* A stand-in for font-v1 tft_card16_covers: ASCII, Latin-1 (U+00B7 included), U+FFFD and U+200B (to prove the refusal comes from
 * tn_text_unit, not from coverage) and the basic hanzi block except U+5011. */
static int test_covers(uint32_t c){return c<0x100||c==0xfffd||c==0x200b||(c>=0x4e00&&c<0x9fa6&&c!=0x5011);}
#define ELL "\xe2\x80\xa6"
static const unsigned kRows[4]={0,2,4,5};
static const unsigned kFont[4]={0,TIO_FONT_TITLE,TIO_FONT_TITLE,TIO_FONT_MIN};
static void strip(const char *in,char *out){   /* the text without row breaks and spaces: what must survive a wrap */
 size_t o=0;for(;*in;in++)if(*in!='\n'&&*in!=' ')out[o++]=*in;out[o]=0;}
/* A row as the page's fonts draw it: ASCII is half the font's size wide, 12 px at 24 px (font-v1's 12 px table doubled) and 8 px at 16 px (turbo-px16), and
 * anything else is counted at the full size, so this errs wide. */
static unsigned drawn(const char *s,size_t n,unsigned font){unsigned w=0;for(size_t i=0;i<n;){uint32_t c;unsigned k=tn_text_unit(s+i,n-i,&c);assert(k);w+=c<128?font/2:font;i+=k;}return w;}
static unsigned rows_ok(const char *out,unsigned font){   /* every row fits the 460 px core, by the estimate and as it is drawn; returns the row count */
 unsigned rows=0;const char *row=out;for(;;){const char *e=strchr(row,'\n');size_t n=e?(size_t)(e-row):strlen(row);
  assert(n>0&&row[0]!=' '&&row[n-1]!=' ');assert(tm_width(row,n,font)<=TIO_CORE_W&&drawn(row,n,font)<=TIO_CORE_W);rows++;if(!e)break;row=e+1;}
 return rows;}
/* One case: every invariant of the contract. `expect` is the step the caller knows it lands in, or 0 to only check the contract. */
#define A(c) do{if(!(c)){printf("line %d: %s\n",line,#c);assert(0);}}while(0)
static TMFit check_at(int line,const char *raw,unsigned expect,bool over){
 char buf[TM_CUR_RAW];A(strlen(raw)<sizeof buf);strcpy(buf,raw);tm_clean(buf);
 char out[TM_CUR_CAP];memset(out,0x5a,sizeof out);TMFit f=tm_fit_current(buf,out,sizeof out);A(memchr(out,0,sizeof out));
 A(f.step>=1&&f.step<=3&&f.font==kFont[f.step]);
 const bool ell=strstr(out,ELL)!=NULL;
 A(ell==over&&(!ell||f.step==3));                                    /* an ellipsis only beyond step 3 */
 A(out[0]&&out[strlen(out)-1]!='\n');
 unsigned rows=rows_ok(out,f.font);A(rows==f.lines&&rows<=kRows[f.step]);
 /* The step is the first that holds the text: every earlier step wrapped to more rows than it allows. */
 for(unsigned s=1;s<f.step;s++){char t[TM_CUR_CAP];A(!tm_rows_with(buf,TIO_CORE_W,kFont[s],kRows[s],false,t,sizeof t,tm_advance_lyric));}
 if(!ell){char a[TM_CUR_RAW],b[TM_CUR_CAP];strip(buf,a);strip(out,b);A(!strcmp(a,b));}   /* nothing lost, nothing added */
 else {char a[TM_CUR_RAW],b[TM_CUR_CAP];strip(buf,a);strip(out,b);size_t n=strlen(b)-3;A(!strcmp(b+n,ELL)&&!strncmp(a,b,n));}   /* a clean prefix */
 /* The next row is hidden exactly when the lyric needs more than two lines. */
 A(f.next==(f.lines<=2)&&f.next==(f.step==1));
 TIORect r=tm_cur_rect_for(&f);TIOSpan m=tio_band(TIO_SURFACE_PAGE,TIO_BAND_M),b=tio_band(TIO_SURFACE_PAGE,TIO_BAND_B);
 A(r.y+r.h==b.y1&&r.h==(int)f.lines*(int)TIO_LINE(f.font)&&r.x==TIO_CORE_X0&&r.w==TIO_CORE_W);   /* bottom-aligned on y 172, core wide */
 A(r.y>=m.y0&&r.y>=60&&r.y+r.h<=172);                                                      /* inside bands M and B, top no higher than y 60 */
 A(f.next?r.y>=b.y0:(r.y<b.y0||f.lines>2));
 const TIORect nx=tm_next_rect();A(nx.y+nx.h<=m.y1&&nx.y>=m.y0);                         /* the next row lives in M */
 if(f.next)A(nx.y+nx.h<=r.y);                                                              /* and never touches the lyric while shown */
 const TIORect tr=tm_track_rect();A(tr.y+tr.h<=m.y0&&r.y>=m.y0);                           /* the track in T stays clear */
 if(expect&&f.step!=expect){printf("line %d: step %u lines %u, want step %u\n",line,f.step,f.lines,expect);assert(0);}
 return f;
}
#define check(...) check_at(__LINE__,__VA_ARGS__)
/* Text builders. */
static void latin(char *out,unsigned chars,unsigned word){   /* words of `word` letters separated by single spaces, uppercase-free */
 size_t o=0;for(unsigned i=0;i<chars;i++){out[o++]=(i%(word+1))==word?' ':(char)('a'+(i*7+3)%26);}out[o]=0;while(o&&out[o-1]==' ')out[--o]=0;}
static void cjk(char *out,unsigned chars){size_t o=0;for(unsigned i=0;i<chars;i++){unsigned c=0x4e00+(i*37+11)%2000;out[o++]=(char)(0xe0|(c>>12));out[o++]=(char)(0x80|((c>>6)&63));out[o++]=(char)(0x80|(c&63));}out[o]=0;}
static void wide4(char *out,unsigned chars){size_t o=0;for(unsigned i=0;i<chars;i++){unsigned c=0x20000+(i*13)%500;out[o++]=(char)(0xf0|(c>>18));out[o++]=(char)(0x80|((c>>12)&63));out[o++]=(char)(0x80|((c>>6)&63));out[o++]=(char)(0x80|(c&63));}out[o]=0;}
static unsigned lines_of(const char *raw){char buf[TM_CUR_RAW],out[TM_CUR_CAP];strcpy(buf,raw);tm_clean(buf);return tm_fit_current(buf,out,sizeof out).lines;}
int main(void){
 char t[1024];
 /* Geometry the rule rests on. */
 assert(TIO_FONT_TITLE==24&&TIO_FONT_BODY==20&&TIO_FONT_MIN==16&&TIO_LINE(24)==28&&TIO_LINE(20)==24&&TIO_LINE(16)==20);
 assert(tio_band(TIO_SURFACE_PAGE,TIO_BAND_B).y1==172&&tio_band(TIO_SURFACE_PAGE,TIO_BAND_B).y0==112&&tio_band(TIO_SURFACE_PAGE,TIO_BAND_M).y0==56);
 {TMFit f={1,24,4,false};assert(tm_cur_rect_for(&f).y==60);}   /* four 24 px lines reach y 60 */
 /* TMG24: the next lyric and the track are 16 px rows (turbo-px16, line 18, in a 20 px box). The track's 18 px line is centred on the
  * 36 px tile (y 16..52: line y 25..43, box to 45); the next row keeps y 76 in band M. */
 {TIORect a=tm_art_rect(),tr=tm_track_rect(),nx=tm_next_rect();
  assert(TM_NEXT_FONT==TIO_FONT_MIN&&TM_TRACK_FONT==TIO_FONT_MIN&&TM_PX16_LINE==18);
  assert(a.y==16&&a.h==36&&tr.y==25&&tr.h==20&&tr.y-a.y==a.y+a.h-(tr.y+TM_PX16_LINE)&&tr.x==88&&tr.x+tr.w==TIO_CORE_X1);
  assert(nx.y==76&&nx.h==20&&nx.x==TIO_CORE_X0&&nx.w==TIO_CORE_W);}
 /* TMG24: the 16 px step's box at its font's real line height (turbo-px16 18, stock 16 19 on 1.0.6.11, and the TIO_LINE(16) fallback)
  * ends on y 172 for 1, 3 and 5 rows; the old TIO_LINE(16) pitch left a five-row turbo-px16 block 10 px short of it. */
 {static const int lines_px[3]={18,19,20};static const unsigned rows[3]={1,3,5};
  for(unsigned i=0;i<3;i++)for(unsigned k=0;k<3;k++){TIORect r=tm_cur_rect_lines(rows[k],lines_px[i]);
   assert(r.y+r.h==172&&r.h==(int)rows[k]*lines_px[i]&&r.x==TIO_CORE_X0&&r.w==TIO_CORE_W&&r.y>=60);}
  assert(172-(tm_cur_rect_for(&(TMFit){3,TIO_FONT_MIN,5,false}).y+5*18)==10);}
 /* Two label slots, 24 px and 16 px: no current-lyric label at 20 px (tft_page_font(20) is turbo-px16 too, so it would be no larger than
  * the 16 px one). */
 assert(TM_CUR_SLOTS==2&&tm_cur_slot_font(0)==TIO_FONT_TITLE&&tm_cur_slot_font(1)==TIO_FONT_MIN);
 for(unsigned s=0;s<TM_CUR_SLOTS;s++){TIORect r=tm_cur_rect(s);assert(r.y+r.h==172&&r.y>=60&&r.w==460&&tm_cur_slot(tm_cur_slot_font(s))==s);}
 /* Chinese: 19 characters per 24 px row, 28 per 16 px row (the firmware's estimate is one em per glyph). 77..92 characters, the old 20 px
  * step, now go to 16 px. */
 for(unsigned n=1;n<=140;n++){cjk(t,n);unsigned step=n<=38?1:n<=76?2:3;TMFit f=check(t,step,false);assert(f.font!=TIO_FONT_BODY);}
 /* Chinese and the 575 byte source bound: 81 characters were all the old 243 byte buffer could hold, 140 is the step 3 limit. */
 cjk(t,140);assert(strlen(t)==420);check(t,3,false);
 cjk(t,141);check(t,3,true);cjk(t,180);check(t,3,true);
 /* Four-byte glyphs reach the 560 byte worst case of step 3: 140 fit, 141 end in an ellipsis. */
 wide4(t,140);assert(strlen(t)==560);check(t,3,false);wide4(t,141);check(t,3,true);
 /* Latin, several word lengths: every length lands somewhere with the whole contract intact; the first ellipsis is at 5 full 16 px rows. */
 for(unsigned word=1;word<=14;word+=(word<6?1:4)){bool seen=false;
  for(unsigned n=1;n<=330;n++){latin(t,n,word);if(!t[0])continue;char b[TM_CUR_RAW],o[TM_CUR_CAP];strcpy(b,t);tm_clean(b);
   (void)tm_fit_current(b,o,sizeof o);bool over=strstr(o,ELL)!=NULL;check(t,0,over);if(over)seen=true;else assert(!seen||word>1);}   /* once it overflows it keeps overflowing */
  assert(seen);}
 /* Latin, hand-picked: one line, two lines (step 1), three and four lines (step 2), five (step 3, at 16 px), past five (step 3, ellipsis). */
 check("The morning light",1,false);assert(lines_of("The morning light")==1);
 {const char *three="The morning light is falling on the streets we used to know and every window glows";
  TMFit f=check(three,2,false);assert(f.lines==3&&!f.next);}
 {const char *four="The morning light is falling on the streets we used to know and every window glows with the stories of the city";
  TMFit f=check(four,2,false);assert(f.lines==4&&f.font==24);}
 check("The morning light is falling on the streets we used to know and every window glows with the stories of the city we have loved for years",3,false);   /* the old 20 px step: now five 16 px rows */
 check("The morning light is falling on the streets we used to know and every window glows with the stories of the city we have loved for years and all the nights we sang along until the sun came up over the harbour",3,false);
 {char big[TM_CUR_RAW];size_t o=0;while(o<180)o+=(size_t)snprintf(big+o,sizeof big-o,"%s","walking home ");big[o]=0;TMFit f=check(big,3,false);assert(f.lines<=5);}   /* 180 letters: five 16 px rows, whole */
 {char big[TM_CUR_RAW];size_t o=0;while(o<400)o+=(size_t)snprintf(big+o,sizeof big-o,"%s","walking home ");big[o]=0;check(big,3,true);}
 {char big[TM_CUR_RAW];memset(big,'w',500);big[500]=0;TMFit f=check(big,3,true);assert(f.lines==5);}   /* one 500 letter word: cut at a character, ellipsis */
 {char big[TM_CUR_RAW];size_t o=0;while(o<574)o+=(size_t)snprintf(big+o,sizeof big-o,"%s","no more words ");big[574]=0;check(big,3,true);}   /* past the buffer */
 /* TMG24: the 16 px rows draw in turbo-px16 when the card font exists: ASCII 8 px, the table's other glyphs 8 or 16 px (read from
  * font16_tables.inc). tm_advance put the narrow ASCII glyphs at 7, so a narrow-heavy row could pass the estimate and still be wider
  * than the label at 8 px each; tm_advance_lyric keeps them at 8. Each 16 px row is checked at those real widths (anything not ASCII at
  * 16, so the check errs wide), and the old estimate is shown to have let such a row through. */
 {char big[TM_CUR_RAW];size_t o=0;while(o<300)o+=(size_t)snprintf(big+o,sizeof big-o,"%s","it is ill if it fit; ");big[o]=0;
  char out[TM_CUR_CAP];TMFit f=tm_fit_current(big,out,sizeof out);assert(f.step==3&&f.font==TIO_FONT_MIN&&strstr(out,ELL));
  unsigned widest=0;for(const char *row=out;*row;){const char *e=strchr(row,'\n');size_t n=e?(size_t)(e-row):strlen(row);unsigned w=0;
   for(size_t i=0;i<n;){uint32_t c;unsigned k=tn_text_unit(row+i,n-i,&c);assert(k);w+=c<128?8u:16u;i+=k;}if(w>widest)widest=w;row+=n+(e?1:0);}
  assert(widest<=TIO_CORE_W);
  char old[TM_CUR_CAP];(void)tm_rows_with(big,TIO_CORE_W,TIO_FONT_MIN,5,true,old,sizeof old,tm_advance);
  unsigned oldwide=0;for(const char *row=old;*row;){const char *e=strchr(row,'\n');size_t n=e?(size_t)(e-row):strlen(row);unsigned w=0;
   for(size_t i=0;i<n;){uint32_t c;unsigned k=tn_text_unit(row+i,n-i,&c);w+=c<128?8u:16u;i+=k;}if(w>oldwide)oldwide=w;row+=n+(e?1:0);}
  assert(oldwide>TIO_CORE_W);
  char one[244];tm_one_line(big,TIO_CORE_W,TM_NEXT_FONT,one,sizeof one);unsigned w=0;for(size_t i=0,n=strlen(one);i<n;){uint32_t c;unsigned k=tn_text_unit(one+i,n-i,&c);w+=c<128?8u:16u;i+=k;}
  assert(w<=TIO_CORE_W);
  for(uint32_t c=32;c<127;c++)assert(tm_advance_lyric(c,TIO_FONT_MIN)>=8&&tm_advance_lyric(c,TIO_FONT_TITLE)>=12&&tm_advance_lyric(c,TIO_FONT_TITLE)>=tm_advance(c,TIO_FONT_TITLE));}
 /* The same at 24 px: lines of narrow letters, whose first row the estimate alone would let run past the label's edge. */
 {static const char *const narrow[3]={"It's all right, it's all right, it's all right, little girl","I'll still feel it if I fall, let it fall, still","Let it all fall, let it all fall, fall, fall, fall"};
  for(unsigned i=0;i<3;i++){char old[TM_CUR_CAP];assert(tm_rows_with(narrow[i],TIO_CORE_W,TIO_FONT_TITLE,2,false,old,sizeof old,tm_advance)&&drawn(old,strcspn(old,"\n"),TIO_FONT_TITLE)>TIO_CORE_W);
   check(narrow[i],1,false);}}
 /* TMG24 (option b): a row's font. Units tn_text_unit refuses decide stock 16 (the old loop skipped them and kept turbo-px16): a track
  * title with U+FFFD or U+200B, a C1 control, bad UTF-8. Covered text stays turbo-px16; an uncovered hanzi is stock 16. */
 {assert(tm_text_px16("Morning Light \xc2\xb7 \xe5\x9f\x8e\xe5\xb8\x82",test_covers));                /* ASCII, middle dot, 城市 */
  assert(!tm_text_px16("Morning \xef\xbf\xbd Light",test_covers));                                     /* U+FFFD */
  assert(!tm_text_px16("Morning\xe2\x80\x8bLight",test_covers));                                      /* U+200B */
  assert(!tm_text_px16("a\xc2\x85""b",test_covers)&&!tm_text_px16("a\xff""b",test_covers));                 /* C1 NEL, bad UTF-8 */
  assert(!tm_text_px16("\xe5\x80\x91",test_covers)&&tm_text_px16("",test_covers));}                      /* 們 (not covered); empty */
 /* The current lyric's 16 px step is checked on its wrapped text (music_service.c render), whose rows are joined by '\n'. A row break
  * is not a glyph: covered rows stay turbo-px16, Latin and Chinese; an uncovered glyph on any row, or a refused unit, is still stock 16. */
 {char out[TM_CUR_CAP];
  TMFit f=tm_fit_current("The morning light is falling on the streets we used to know and every window glows with the stories of the city we have loved for years",out,sizeof out);
  assert(f.step==3&&f.lines>=3&&strchr(out,'\n')&&tm_text_px16(out,test_covers));
  char zh[TM_CUR_RAW];size_t o=0;for(unsigned i=0;i<50;i++){memcpy(zh+o,"\xe5\x9f\x8e\xe5\xb8\x82",6);o+=6;}zh[o]=0;   /* 城市 x 50: 100 hanzi */
  f=tm_fit_current(zh,out,sizeof out);assert(f.step==3&&f.lines==4&&strchr(out,'\n')&&tm_text_px16(out,test_covers));
  assert(tm_text_px16("a\nb",test_covers)&&!tm_text_px16("a\n\xe5\x80\x91",test_covers)&&!tm_text_px16("a\n\xef\xbf\xbd",test_covers));
  assert(!tm_text_px16("a\rb",test_covers)&&!tm_text_px16("a\tb",test_covers));}                          /* only the row break is skipped */
 /* TMG24: the track row is one line of its 412 px label (music_service.c render), which would cut a longer one off without a sign. Each case's track must be one row whose real turbo-px16 width (ASCII 8, other
  * 16) fits the label; a short track is left as it is; a refused unit or a line break never ends the track early. */
 {const unsigned w=(unsigned)tm_track_rect().w;assert(w==412);char raw[184],out[184];
  size_t o=0;for(unsigned i=0;i<20;i++){memcpy(raw+o,"\xe5\x9f\x8e\xe5\xb8\x82",6);o+=6;}memcpy(raw+o," \xc2\xb7 ",4);o+=4;   /* 40 hanzi, then " · " */
  for(unsigned i=0;i<10;i++){memcpy(raw+o,"\xe6\x98\x9f",3);o+=3;}raw[o]=0;                                                 /* and a 10 hanzi artist */
  char wrap[256];tm_two_lines_with(raw,w,TM_TRACK_FONT,wrap,sizeof wrap,tm_advance_lyric);assert(strchr(wrap,'\n'));   /* the case wraps uncut */
  tm_track_line(raw,out,sizeof out);assert(!strchr(out,'\n')&&strstr(out,ELL));
  unsigned px=0;for(size_t i=0,n=strlen(out);i<n;){uint32_t c;unsigned k=tn_text_unit(out+i,n-i,&c);assert(k);px+=c<128?8u:16u;i+=k;}assert(px<=w);
  strcpy(raw,"Morning Light \xc2\xb7 The City Choir");tm_track_line(raw,out,sizeof out);assert(!strcmp(out,"Morning Light \xc2\xb7 The City Choir"));
  strcpy(raw,"Morning \xef\xbf\xbd Light\nPart \xe2\x80\x8bTwo");tm_track_line(raw,out,sizeof out);assert(!strcmp(out,"Morning Light Part Two"));
  strcpy(raw,"  A  \xef\xbf\xbd  B \xc2\xb7  C  ");tm_track_line(raw,out,sizeof out);assert(!strcmp(out,"A B \xc2\xb7 C"));   /* a dropped unit leaves no double space */
  memset(raw,'W',150);raw[150]=0;tm_track_line(raw,out,sizeof out);assert(!strchr(out,'\n')&&strstr(out,ELL)&&tm_width(out,strlen(out)-3,TM_TRACK_FONT)+TM_TRACK_FONT<=w);
  raw[0]=0;tm_track_line(raw,out,sizeof out);assert(!*out);}
 /* Bad bytes never swallow the tail: CRLF, tabs, zero width spaces, stray continuation bytes. */
 check("hello world\r",1,false);check("a\tb\nc",1,false);check("one\xe2\x80\x8b""two three",1,false);check("bad \x80 byte \xff here",1,false);
 {char b[64]="a\xe2\x80\x8b\r\tb\n c";tm_clean(b);assert(!strcmp(b,"a b  c"));char c2[16]="";tm_clean(c2);assert(!*c2);}
 /* Trailing and repeated spaces: no phantom row. */
 check("The morning light   ",1,false);assert(lines_of("The morning light      ")==1);check("   leading",1,false);
 {char sp[300];memset(sp,'a',40);memset(sp+40,' ',60);memcpy(sp+100,"tail",5);check(sp,0,false);}
 /* A trailing space (an untrimmed CR or LF turns into one) never changes the fit: it is not text, so it adds no row, no step and does not hide the next lyric. */
 {const char *base="so on love we are baby hold stars my love in never stars day";   /* the second row is 450 px: a space more would not fit */
  char b0[TM_CUR_RAW],b1[TM_CUR_RAW],o0[TM_CUR_CAP],o1[TM_CUR_CAP];strcpy(b0,base);strcpy(b1,base);strcat(b1," ");
  TMFit f0=tm_fit_current(b0,o0,sizeof o0),f1=tm_fit_current(b1,o1,sizeof o1);
  assert(f0.step==1&&f0.lines==2&&f0.next&&f1.step==f0.step&&f1.lines==f0.lines&&f1.next==f0.next&&!strcmp(o0,o1));}
 for(unsigned it=0;it<3000;it++){   /* the same for any text with 1..3 spaces appended, Latin and Chinese */
  char b0[TM_CUR_RAW],b1[TM_CUR_RAW],o0[TM_CUR_CAP],o1[TM_CUR_CAP];unsigned n=1+(unsigned)(rand()%140);
  if(it&1)cjk(b0,n);else latin(b0,n,1+(unsigned)(rand()%7));if(!b0[0])continue;strcpy(b1,b0);for(unsigned k=1+(unsigned)(rand()%3);k;k--)strcat(b1," ");
  TMFit f0=tm_fit_current(b0,o0,sizeof o0),f1=tm_fit_current(b1,o1,sizeof o1);
  assert(f0.step==f1.step&&f0.lines==f1.lines&&f0.next==f1.next&&!strcmp(o0,o1));}
 /* Empty and tiny input: one empty row, next shown, nothing breaks. */
 {char out[TM_CUR_CAP];TMFit f=tm_fit_current("",out,sizeof out);assert(!*out&&f.step==1&&f.lines==1&&f.next);f=tm_fit_current("   ",out,sizeof out);assert(!*out&&f.step==1&&f.lines==1);}
 /* Step boundaries: one more character moves a line to the next step; the first character past a step never leaves an ellipsis. */
 {unsigned last=0;for(unsigned n=1;n<=140;n++){cjk(t,n);char o[TM_CUR_CAP];TMFit f=tm_fit_current(t,o,sizeof o);assert(f.step>=last&&!strstr(o,ELL));last=f.step;}}
 /* A mixed Latin and Chinese line, and a capital and wide-letter heavy line. */
 check("I love you \xe6\x88\x91\xe7\x88\xb1\xe4\xbd\xa0 more than \xe4\xb8\x96\xe7\x95\x8c\xe4\xb8\x8a\xe4\xbb\xbb\xe4\xbd\x95\xe4\xba\x8b\xe7\x89\xa9",0,false);
 {char w[300];memset(w,'M',80);w[80]=0;check(w,0,false);memset(w,'W',200);w[200]=0;check(w,3,true);}
 /* Fuzz: random UTF-8 mixes at every length keep the contract (no crash, no overrun, nothing lost below the last step). */
 srand(7);
 for(unsigned it=0;it<4000;it++){size_t o=0,target=(size_t)(rand()%520);
  while(o<target){unsigned k=(unsigned)(rand()%10);
   if(k<5){t[o++]=(char)('a'+rand()%26);}else if(k<7){t[o++]=' ';}else if(k==7){t[o++]=(char)('A'+rand()%26);}
   else if(k==8){unsigned c=0x4e00+(unsigned)(rand()%2000);t[o++]=(char)(0xe0|(c>>12));t[o++]=(char)(0x80|((c>>6)&63));t[o++]=(char)(0x80|(c&63));}
   else {unsigned c=0xe0+(unsigned)(rand()%30);t[o++]=(char)(0xc0|(c>>6));t[o++]=(char)(0x80|(c&63));}}
  t[o]=0;if(o>TM_CUR_RAW-1)t[TM_CUR_RAW-1]=0;
  char b[TM_CUR_RAW],out[TM_CUR_CAP];strcpy(b,t);tm_clean(b);if(!b[0])continue;
  TMFit f=tm_fit_current(b,out,sizeof out);bool over=strstr(out,ELL)!=NULL;
  /* skip lines made only of spaces: no row to count */
  bool any=false;for(char *p=b;*p;p++)if(*p!=' ')any=true;if(!any)continue;
  check(b,0,over);(void)f;}
 /* The next lyric keeps its one line ellipsis. */
 {char one[244];tm_one_line("Streets of gold and silver rivers running through the evening light of every city we have ever known",TIO_CORE_W,TM_NEXT_FONT,one,sizeof one);
  assert(!strchr(one,'\n')&&strstr(one,ELL)&&tm_width(one,strlen(one),TM_NEXT_FONT)<=TIO_CORE_W);
  tm_one_line("short",TIO_CORE_W,TM_NEXT_FONT,one,sizeof one);assert(!strcmp(one,"short"));tm_one_line("",TIO_CORE_W,TM_NEXT_FONT,one,sizeof one);assert(!*one);
  cjk(t,60);tm_one_line(t,TIO_CORE_W,TM_NEXT_FONT,one,sizeof one);assert(!strchr(one,'\n')&&strstr(one,ELL)&&tm_width(one,strlen(one),TM_NEXT_FONT)<=TIO_CORE_W);
  /* A two row 24 px lyric still shows the next lyric, a three row lyric does not (the service hides the row on fit.next). */
  assert(check("The morning light is falling on the streets we used to know",1,false).next);
  assert(!check("The morning light is falling on the streets we used to know and every window glows",2,false).next);}
 printf("PASS tmg8 lyrics: 3 fit steps (24, 24, 16 px; no 20 px), 16 px rows within turbo-px16's real widths, Latin and Chinese, ellipsis only beyond step 3, next row hidden past 2 lines, inside bands M and B\n");
 return 0;
}
