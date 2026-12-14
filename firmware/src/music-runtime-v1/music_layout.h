#ifndef TURBO_MUSIC_LAYOUT_H
#define TURBO_MUSIC_LAYOUT_H
/* LensMusic (docs/design-system/screens/LensMusic.dc.html, components/LyricStack), TMG7; TMG8 never truncates the current lyric.
 * Kept out of music.c, which is byte-shared with the phone, so no wire or shared-source change.
 * Band T: 36x36 artwork tile and the track in lens-mid at 16 px, replaced by the transient control hint.
 * Band M: the next lyric, one line of 16 px in lens-high. Band B: the current lyric in lens-full, bottom-aligned on y 172.
 * TMG24: the 16 px rows (track, next lyric, and the current lyric's 16 px step) draw in turbo-px16, the notification card's font
 * (music_service.c rows_font), on a boot whose board guard is on, each row only while turbo-px16's table holds its whole text; otherwise
 * that row draws in stock's 16 px font (music_service.c text_px16). Before TMG24 they asked for 20 px (next) and 18 px (track): the 20 px default chain starts with
 * the 12 px pixel tables (font-v1 tft_preload_shim), so the next lyric drew 12 px glyphs.
 * The current lyric fits in this order (tm_fit_current): 1) up to 2 lines of 24 px in band B with the next lyric shown;
 * 2) up to 4 lines of 24 px growing up into band M (top y 60) with the next lyric hidden; 3) 5 lines of 16 px. Only text that still
 * does not fit at step 3 ends in an ellipsis. The previous line is dropped. TMG24 dropped the old 20 px step (4 lines of 20 px between
 * 2 and 3): the 20 px default chain starts with the 12 px pixel tables, so that step drew 12 px glyphs.
 * Nothing else is drawn. */
#include "../common-v1/tio_ui.h"
#include "../navigation-runtime-v1/nav_text.h"
#define TM_ART 36 /* LyricStack: 36x36 ambient artwork (the 144 px cover is box-averaged 4x4) */
#define TM_ART_FRAME 2
#define TM_ART_LEVEL 0x77u /* artwork never brighter than lens-mid */
#define TM_ART_SRC 144
#define TM_NEXT_FONT TIO_FONT_MIN    /* the size the row is measured and boxed at; drawn in turbo-px16 (or stock's 16 px font) */
#define TM_CUR_FONT TIO_FONT_TITLE
#define TM_TRACK_FONT TIO_FONT_MIN
#define TM_PX16_LINE 18              /* turbo-px16's line height (font-v1/font16_tables.inc); stock's 16 px font is 19 */
_Static_assert(TM_PX16_LINE<=TIO_LINE(TM_TRACK_FONT)&&19<=TIO_LINE(TM_TRACK_FONT),"either 16 px font's line fits the row's box");
#define TM_ROW_GAP 12
static inline TIORect tm_art_rect(void){TIOSpan t=tio_band(TIO_SURFACE_PAGE,TIO_BAND_T);return (TIORect){TIO_CORE_X0,t.y0+(t.y1-t.y0-TM_ART)/2,TM_ART,TM_ART};}
/* The track label sits right of the tile on the tile's centre line; the hint takes the core row instead. The label draws its line from the
 * box top, so the turbo-px16 line (18 px), not the 20 px box, is centred on the tile: y 25 for the tile at y 16. */
static inline TIORect tm_track_rect(void){TIORect a=tm_art_rect();int h=TIO_LINE(TM_TRACK_FONT);int x=a.x+a.w+TM_ROW_GAP;return (TIORect){x,a.y+(a.h-TM_PX16_LINE)/2,TIO_CORE_X1-x,h};}
static inline TIORect tm_next_rect(void){TIOSpan m=tio_band(TIO_SURFACE_PAGE,TIO_BAND_M);return (TIORect){TIO_CORE_X0,m.y0+20,TIO_CORE_W,TIO_LINE(TM_NEXT_FONT)};}   /* 76: the board's row */
/* The current lyric is bottom-aligned on band B's bottom edge (LyricStack, PriorityBands): the line closest to the eye's resting line of
 * sight. Its box is sized to the wrapped line count at the fitted font; TMFit says which. */
_Static_assert(TIO_CORE_W==460,"the current-lyric label is the lens core wide");
#define TM_CUR_SLOTS 2u   /* one label per font: the stock label API has no font setter (nav_view does the same) */
/* The widest text that can still fit step 3 is 140 four-byte glyphs (28 per 16 px row, 5 rows) = 560 bytes; a narrow Latin run is at most
 * 328. So 575 source bytes never hide a lyric that would have fit, and anything longer ends in the ellipsis anyway. */
#define TM_CUR_RAW 576u   /* source buffer for the current lyric, NUL included */
#define TM_CUR_CAP 576u   /* wrapped output: at most 560 glyph bytes + 4 row breaks + the 3 byte ellipsis + NUL */
#define TM_CUR_MAX_ROWS 5u
static inline unsigned tm_cur_slot_font(unsigned slot){return slot==0?TIO_FONT_TITLE:TIO_FONT_MIN;}
static inline unsigned tm_cur_slot_rows(unsigned slot){return slot==1?5u:4u;}
static inline unsigned tm_cur_slot(unsigned font){return font==TIO_FONT_TITLE?0u:1u;}
/* The label's largest box (its creation rect): the most rows its font may take, ending at band B's bottom edge. */
static inline TIORect tm_cur_rect(unsigned slot){TIOSpan b=tio_band(TIO_SURFACE_PAGE,TIO_BAND_B);int h=(int)tm_cur_slot_rows(slot)*TIO_LINE(tm_cur_slot_font(slot));return (TIORect){TIO_CORE_X0,b.y1-h,TIO_CORE_W,h};}
/* Lyric advance estimate. The nav bound (3/4 em for every Latin glyph) wraps a 28 character line at about 240 px
 * in a 460 px core; lyrics use a class-based estimate that still errs wide (the label clips at the core edge):
 * narrow glyphs 0.4 em, capitals 0.75 em, wide W M m w @ and all non-Latin 1 em, other Latin 0.6 em. */
static inline unsigned tm_advance(uint32_t c,unsigned font){
 if(c>=128||c=='W'||c=='M'||c=='w'||c=='m'||c=='@')return font;
 if(c==' '||c=='i'||c=='l'||c=='j'||c=='t'||c=='f'||c=='r'||c=='I'||c=='.'||c==','||c=='\''||c=='!'||c==':'||c==';'||c=='|')return (font*2+4)/5;
 if(c>='A'&&c<='Z')return (font*3+3)/4;
 return (font*3+4)/5;
}
/* Local copies of the nav_text.h wrap taking an advance callback (nav_text.h is byte-shared with the phone and stays as is). */
typedef unsigned (*TMAdvance)(uint32_t c,unsigned font);
static inline unsigned tm_width_with(const char *s,size_t n,unsigned font,TMAdvance adv){
 unsigned w=0;for(size_t i=0;i<n;){uint32_t c;unsigned k=tn_text_unit(s+i,n-i,&c);if(!k)return UINT32_MAX;w+=adv(c,font);i+=k;}return w;
}
/* Lyric sources come from LRC files: a CR, a tab or a zero width space would stop the wrap at that byte and silently drop the rest of the
 * line (tn_text_unit refuses it). Tabs and line feeds become a space; every other unreadable byte is dropped, in place. */
static inline void tm_clean(char *s){
 size_t n=0,o=0;while(s[n])n++;for(size_t i=0;i<n;){uint32_t c;unsigned k=tn_text_unit(s+i,n-i,&c);
  if(k){for(unsigned j=0;j<k;j++)s[o+j]=s[i+j];o+=k;i+=k;}else{if(s[i]=='\t'||s[i]=='\n')s[o++]=' ';i++;}}   /* o <= i: the copy never overruns */
 s[o]=0;
}
/* Wrap `s` (at most TM_CUR_RAW-1 bytes) onto at most `rows` rows of `width`. Returns true when all of it fits. Without `ellipsis` a text that does not
 * fit returns false (out holds the rows that did); with it the last row is cut at a whole character and ends in an ellipsis. */
static inline bool tm_rows_with(const char *s,unsigned width,unsigned font,unsigned rows,bool ellipsis,char *out,size_t cap,TMAdvance adv){
 size_t n=0;while(n<TM_CUR_RAW-1&&s[n])n++;while(n&&s[n-1]==' ')n--;   /* trailing spaces are not text: they must not count as an overflow or push the last word to a new row */
 size_t at=0,used=0;if(!cap)return false;out[0]=0;bool fits=true;
 for(unsigned row=0;row<rows&&at<n;row++){
  while(at<n&&s[at]==' ')at++;size_t end=at,last=at;unsigned w=0;
  while(end<n){uint32_t c;unsigned k=tn_text_unit(s+end,n-end,&c);if(!k)break;unsigned a=adv(c,font);if(w+a>width)break;w+=a;end+=k;if(c==' '||c>=0x2e80)last=end;}
  bool more=end<n;if(more&&last>at)end=last;
  if(row==rows-1&&more){if(!ellipsis){fits=false;}else while(end>at&&tm_width_with(s+at,end-at,font,adv)+font>width){size_t prev=end-1;while(prev>at&&((uint8_t)s[prev]&192)==128)prev--;end=prev;}}
  while(end>at&&s[end-1]==' ')end--;size_t count=end-at;if(!count)break;
  if(used+count+5>cap){fits=false;break;}memcpy(out+used,s+at,count);used+=count;at=end;while(at<n&&s[at]==' ')at++;   /* spaces after a row are not a row */
  if(row==rows-1&&more){if(ellipsis){memcpy(out+used,"\xe2\x80\xa6",3);used+=3;}break;}
  if(at<n&&row<rows-1)out[used++]='\n';
 }
 if(used&&out[used-1]=='\n')used--;   /* a tail that cannot be read (bad UTF-8) leaves no empty row */
 out[used]=0;return fits;
}
static inline void tm_two_lines_with(const char *s,unsigned width,unsigned font,char *out,size_t cap,TMAdvance adv){(void)tm_rows_with(s,width,font,2,true,out,cap,adv);}
static inline unsigned tm_width(const char *s,size_t n,unsigned font){return tm_width_with(s,n,font,tm_advance);}
/* TMG24 (option b, music_service.c text_px16): whether a 16 px row's text may draw in turbo-px16. Every unit must be one tn_text_unit
 * reads and, past ASCII, one `covers` (font-v1 tft_card16_covers) holds. A unit tn_text_unit refuses (U+FFFD, the zero-width and
 * bidi controls U+200B..200F, U+202A..202E, U+2060..206F, C1 controls, bad UTF-8) means stock 16: skipped, it kept a row in turbo-px16
 * with that glyph from turbo-px16's 20 px fallback chain. A '\n' is the row break tm_rows_with puts between the current lyric's wrapped
 * rows, not a glyph, so it is skipped: refused, every multi-row 16 px step drew in stock 16. */
typedef int (*TMCovers)(uint32_t c);
static inline bool tm_text_px16(const char *s,TMCovers covers){
 for(size_t n=strlen(s),i=0;i<n;){if(s[i]=='\n'){i++;continue;}uint32_t ch;unsigned k=tn_text_unit(s+i,n-i,&ch);if(!k)return false;if(ch>=128&&!covers(ch))return false;i+=k;}
 return true;
}
/* TMG24: the music page's 16 px rows (the next lyric and the current lyric's last step) draw in turbo-px16 when the card font exists, or in
 * stock's 16 px font. turbo-px16's advances, read from font-v1/font16_tables.inc (adv_w / 16): all 95 ASCII and 164 other glyphs 8 px,
 * 4,035 glyphs 16 px. tm_advance at 16 px puts 15 narrow ASCII glyphs (space ! ' , . : ; I f i j l r t |) at 7, one pixel short, so a row
 * of mostly narrow glyphs could pass the estimate and then wrap inside the label, which clips the extra row. The lyric estimate keeps
 * every ASCII glyph at 16 px at no less than 8; every other estimate is tm_advance's and already covers both fonts (stock's narrow glyphs
 * are narrower, other turbo-px16 glyphs are 8 or 16 px against 16). */
static inline unsigned tm_advance_lyric(uint32_t c,unsigned font){unsigned a=tm_advance(c,font);return font==TIO_FONT_MIN&&c<128&&a<font/2?font/2:a;}
/* The current lyric's fit. `step` is 1..3 (see the header); `next` says whether the next lyric's row is shown, which is exactly when the
 * lyric fits band B (step 1, at most two lines). */
typedef struct {unsigned step,font,lines;bool next;} TMFit;
static inline unsigned tm_count_lines(const char *wrapped){unsigned n=1;for(;*wrapped;wrapped++)if(*wrapped=='\n')n++;return n;}
/* Wrap the current lyric against the label's own width (TIO_CORE_W) into `out` (TM_CUR_CAP bytes). Below step 3 nothing is cut and no
 * ellipsis is added: the first step whose font and row count hold the whole text wins. */
static inline TMFit tm_fit_current_with(const char *raw,char *out,size_t cap,TMAdvance adv){
 static const struct {unsigned font,rows;} steps[3]={{TIO_FONT_TITLE,2},{TIO_FONT_TITLE,4},{TIO_FONT_MIN,5}};
 TMFit f={3,TIO_FONT_MIN,1,false};
 for(unsigned i=0;i<3;i++){bool last=i==2;
  if(tm_rows_with(raw,TIO_CORE_W,steps[i].font,steps[i].rows,last,out,cap,adv)||last){f.step=i+1;f.font=steps[i].font;f.lines=tm_count_lines(out);f.next=i==0;return f;}}
 return f;
}
static inline TMFit tm_fit_current(const char *raw,char *out,size_t cap){return tm_fit_current_with(raw,out,cap,tm_advance_lyric);}
/* The box of the fitted lyric: its lines at the fitted font, ending on band B's bottom edge (a one-line lyric sits on the bottom row). */
/* TMG24: the box of `lines` rows at a pitch of `line` px, ending on band B's bottom edge. The label draws its rows from the box top at the
 * font's own line height, so a box sized at that pitch puts the last row's box on y 172. The 16 px step passes the line height of the font
 * its label draws in (music_service.c cur16_line: turbo-px16 18, stock's 16 px font its own); TIO_LINE(16) = 20 left the block 2 px per row
 * above y 172 (10 px at five rows in turbo-px16, 5 in stock 16). */
static inline TIORect tm_cur_rect_lines(unsigned lines,int line){TIOSpan b=tio_band(TIO_SURFACE_PAGE,TIO_BAND_B);int h=(int)lines*line;return (TIORect){TIO_CORE_X0,b.y1-h,TIO_CORE_W,h};}
static inline TIORect tm_cur_rect_for(const TMFit *f){TIOSpan b=tio_band(TIO_SURFACE_PAGE,TIO_BAND_B);int h=(int)f->lines*TIO_LINE(f->font);return (TIORect){TIO_CORE_X0,b.y1-h,TIO_CORE_W,h};}
/* One line that fits `width`; text that does not fit ends with an ellipsis at a whole character. */
static inline void tm_one_line_with(const char *raw,unsigned width,unsigned font,char *out,size_t cap,TMAdvance adv){
 char two[256];if(!cap)return;out[0]=0;tm_two_lines_with(raw,width,font,two,sizeof two,adv);
 size_t n=0;while(two[n]&&two[n]!='\n')n++;const bool nl=two[n]=='\n';
 if(!nl&&tm_width_with(two,n,font,adv)<=width){if(n>=cap)n=cap-1;memcpy(out,two,n);out[n]=0;return;}
 while(n&&tm_width_with(two,n,font,adv)+font>width){size_t p=n-1;while(p&&((uint8_t)two[p]&192)==128)p--;n=p;}
 while(n&&two[n-1]==' ')n--;if(n+4>cap)n=cap>4?cap-4:0;memcpy(out,two,n);memcpy(out+n,"\xe2\x80\xa6",4);
}
static inline void tm_one_line(const char *raw,unsigned width,unsigned font,char *out,size_t cap){tm_one_line_with(raw,width,font,out,cap,tm_advance_lyric);}
/* TMG24: the track row (band T: the title, " · " and the artist, or the control hint) is one line of its label, cut like the next lyric.
 * The label clips but still wraps, and its 20 px box under turbo-px16's 18 px line showed a 1 px strip of a wrapped second line (the
 * glyph tops at line offset 1). `raw` is cleaned in place first, as the lyric rows are: a refused unit would otherwise end the line there. */
static inline void tm_track_line(char *raw,char *out,size_t cap){tm_clean(raw);
 {size_t o=0;for(size_t i=0;raw[i];i++)if(raw[i]!=' '||(o&&raw[o-1]!=' '))raw[o++]=raw[i];raw[o]=0;}   /* one space where a dropped unit or a line break left two; no leading space */
 tm_one_line(raw,(unsigned)tm_track_rect().w,TM_TRACK_FONT,out,cap);}
/* 36x36 tile: 4x4 box average of the 144x144 cover scaled under lens-mid, inside a 2 px lens-mid frame.
 * `src` NULL (no cover yet) leaves the frame alone. */
static inline void tm_art_tile(const uint8_t *src,uint8_t *out){
 for(unsigned y=0;y<TM_ART;y++)for(unsigned x=0;x<TM_ART;x++){unsigned v=0;
  if(src){unsigned s=0;for(unsigned j=0;j<4;j++)for(unsigned i=0;i<4;i++)s+=src[(y*4+j)*TM_ART_SRC+x*4+i];v=s/16*TM_ART_LEVEL/255;}
  bool edge=x<TM_ART_FRAME||y<TM_ART_FRAME||x>=TM_ART-TM_ART_FRAME||y>=TM_ART-TM_ART_FRAME;out[y*TM_ART+x]=(uint8_t)(edge?TM_ART_LEVEL:v);}
}
/* TMG25 feedback (music_feedback.h): for TIO_FEEDBACK_MS the tile shows a glyph instead of the cover. Single-ink strokes of a
 * 3x3 pen at lens-high inside the tile's 2 px lens-mid frame; the cover is not drawn under them (no fill, no box). Every glyph's
 * ink is 27 px tall (y 4..30, TIO_GLYPH_MIN or more) and centred on the tile: pause is two bars, play an outlined triangle, next
 * an outlined triangle and a bar, previous the mirror of next. The kinds are music_feedback.h's. */
enum {TM_FB_NONE=0,TM_FB_PAUSED,TM_FB_PLAYING,TM_FB_NEXT,TM_FB_PREVIOUS,TM_FB_KINDS};
#define TM_FB_LEVEL ((uint8_t)((TIO_LENS_HIGH>>8)&0xffu))   /* 0xb0, the hint's level */
#define TM_FB_PEN 1                                      /* pen radius: strokes 3 px wide */
static inline void tm_fb_pen(uint8_t *p,int x,int y){
 for(int j=y-TM_FB_PEN;j<=y+TM_FB_PEN;j++)for(int i=x-TM_FB_PEN;i<=x+TM_FB_PEN;i++)
  if(i>=TM_ART_FRAME&&i<TM_ART-TM_ART_FRAME&&j>=TM_ART_FRAME&&j<TM_ART-TM_ART_FRAME)p[j*TM_ART+i]=TM_FB_LEVEL;   /* never on the frame */
}
/* A stroke: navigation-runtime-v1/nav_view.c line()'s Bresenham (file-static there), bounded the same way. */
static inline void tm_fb_line(uint8_t *p,int ax,int ay,int bx,int by){
 int dx=ax<bx?bx-ax:ax-bx,dy=-(ay<by?by-ay:ay-by),sx=ax<bx?1:-1,sy=ay<by?1:-1,e=dx+dy;
 for(unsigned n=0;n<128;n++){tm_fb_pen(p,ax,ay);if(ax==bx&&ay==by)break;int e2=e*2;if(e2>=dy){e+=dy;ax+=sx;}if(e2<=dx){e+=dx;ay+=sy;}}
}
typedef struct {int8_t ax,ay,bx,by;} TMFbStroke;
/* The strokes of a kind in tile pixels (pen centres), at most 4; 0 for none. Previous is next mirrored (x -> 35 - x). */
static inline unsigned tm_fb_strokes(unsigned kind,TMFbStroke *s){
 static const TMFbStroke pause[2]={{11,5,11,29},{24,5,24,29}};
 static const TMFbStroke play[3]={{8,5,8,29},{8,5,27,17},{8,29,27,17}};
 static const TMFbStroke next[4]={{7,5,7,29},{7,5,22,17},{7,29,22,17},{28,5,28,29}};
 const TMFbStroke *t=kind==TM_FB_PAUSED?pause:kind==TM_FB_PLAYING?play:kind==TM_FB_NEXT||kind==TM_FB_PREVIOUS?next:NULL;
 unsigned n=kind==TM_FB_PAUSED?2u:kind==TM_FB_PLAYING?3u:t?4u:0u;
 for(unsigned i=0;i<n;i++){s[i]=t[i];if(kind==TM_FB_PREVIOUS){s[i].ax=(int8_t)(TM_ART-1-t[i].ax);s[i].bx=(int8_t)(TM_ART-1-t[i].bx);}}
 return n;
}
/* The tile of a feedback kind: the frame (tm_art_tile with no cover) and the glyph's strokes. */
static inline void tm_feedback_tile(unsigned kind,uint8_t *out){
 tm_art_tile(NULL,out);TMFbStroke s[4];unsigned n=tm_fb_strokes(kind,s);
 for(unsigned i=0;i<n;i++)tm_fb_line(out,s[i].ax,s[i].ay,s[i].bx,s[i].by);
}
#endif
