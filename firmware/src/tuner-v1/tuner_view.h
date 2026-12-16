#ifndef TIO_TUNER_VIEW_H
#define TIO_TUNER_VIEW_H
/* The tuner page's drawing (docs/tuner-design.md, docs/design-system/screens/LensTuner.dc.html). Bands:
 *   T  one short line of words
 *   M  the bar: a dark line from 50 cents too low to 50 too high, two ticks at its middle, and the mark on it: a dot, or in
 *      tune a short wide bar on the middle
 *   B  the note, 48 px, centred; its octave small beside it
 * Same widget set as the other pages (TNWidgets), so a host test can draw it. Every picture is made once, when the page opens,
 * and never written again: drawing only moves the mark and swaps pointers, so nothing can be seen half drawn. */
#include "tuner_show.h"
#include "tuner_session.h"
#include "../navigation-runtime-v1/nav_view.h"
#include "../common-v1/tio_bank.h"
enum {TU_L_WORDS,TU_L_NOTE,TU_L_OCTAVE,TU_LABELS,TU_TEXT_MAX=48,
 TU_LINE_X=TU_MID_X-TU_DOT/2-50*TU_PX_CENT,TU_LINE_W=100*TU_PX_CENT+TU_DOT,   /* as far as the dot goes */
 TU_TICK_BOX=8,                  /* canvas rows are multiples of 8 bytes wide, as on every page */
 TU_OCTAVE_X=TU_MID_X+25,TU_OCTAVE_SHARP_X=TU_MID_X+40,TU_OCTAVE_W=24};
/* What is on the lens. Equal pictures need no drawing. */
typedef enum {TU_W_PLAY,TU_W_LOW,TU_W_HIGH,TU_W_IN,TU_W_MUTE,TU_W_MIC_USED,TU_W_MIC_OFF,TU_W_MIC_FAILED,TU_W_A4} TUWords;
typedef struct {
 uint8_t words;                  /* TUWords */
 uint16_t a4;                    /* hertz, for TU_W_A4 */
 uint8_t lang;
 bool bar,note,held,tuned;       /* the line with its ticks; the note with its mark; it stopped sounding; in tune */
 char letter;bool sharp;uint8_t octave;
 int16_t mark_x;                 /* left edge of the dot */
} TUPicture;
typedef struct {
 TNWidgets api;void *root,*labels[TU_LABELS],*line,*ticks[2],*mark;
 _Alignas(64) uint8_t line_px[FM_BANK64(TU_LINE_W*TIO_TRACK_H)];
 _Alignas(64) uint8_t tick_px[2][FM_BANK64(TU_TICK_BOX*TU_TICK_H)];      /* resting, in tune */
 _Alignas(64) uint8_t dot_px[2][FM_BANK64(TU_DOT*TU_DOT)];               /* sounding, held */
 _Alignas(64) uint8_t tuned_px[2][FM_BANK64(TU_BAR_W*TU_DOT)];
 char text[2][TU_LABELS][TU_TEXT_MAX];unsigned bank;
 TUPicture shown;bool drawn,open;
} TUPage;
/* From the page's state, and why the microphone is closed (TU_END_NONE while it listens). a4 is 0, or the pitch to show. */
TUPicture tu_picture(const TUView *,TUEnd,unsigned a4,unsigned lang);
/* v must be 64 byte aligned (the canvases' buffers). false: nothing is left behind. */
bool tu_page_open(TUPage *v,const TNWidgets *,void *parent);
/* false: the renderer is busy, ask again. */
bool tu_page_draw(TUPage *,const TUPicture *);
bool tu_page_close(TUPage *);
/* On the note's baseline. */
static inline TIORect tu_octave_rect(bool sharp){return (TIORect){sharp?TU_OCTAVE_SHARP_X:TU_OCTAVE_X,TIO_PAGE_B1-TIO_LINE(TIO_FONT_BODY),TU_OCTAVE_W,TIO_LINE(TIO_FONT_BODY)};}
#endif
