#ifndef TIO_TUNER_SHOW_H
#define TIO_TUNER_SHOW_H
/* What the tuner page shows, from readings. Pure C, no LVGL. The page draws a TUView: one large note name, one dot that
 * moves along a line, and at most one short line of words. Layout: docs/tuner-design.md. */
#include "tuner_pitch.h"
#include "../common-v1/tio_ui.h"
typedef enum {
 TU_SHOW_PLAY,       /* listening, nothing to show: "Play a string" */
 TU_SHOW_NOTE,       /* a note sounds */
 TU_SHOW_HELD,       /* it stopped sounding less than TU_HOLD_MS ago: the same picture, darker */
 TU_SHOW_TWO         /* more than one string sounds: "Mute the other strings" */
} TUShowState;
enum {
 TU_FADE_MS=150,TU_HOLD_MS=2000,TU_TWO_MS=300,
 TU_IN=640,TU_OUT=1024,          /* in tune from 2.5 cents, until 4 (times 256) */
 TU_IN_READINGS=3,               /* this many in a row: 90 ms */
 TU_KEEP_NOTE=60*256,            /* a note is kept until the string is 60 cents from it, so the name does not flicker at 50 */
 TU_EDGE=50*256
};
typedef struct {
 uint8_t state;                  /* TUShowState */
 uint8_t midi,next,next_n;       /* the note shown; another one heard once */
 int16_t last[3];uint8_t n;      /* its last readings, cents times 256 from the note shown */
 uint8_t good;bool tuned;
 uint32_t heard,mixed;bool mixing;
} TUShow;
typedef struct {
 uint8_t state;bool tuned;
 char letter;bool sharp;uint8_t octave;   /* A4 = 'A', false, 4 */
 int8_t cents;                            /* -50..50, rounded */
 int8_t way;                              /* -1 too low, 0 in tune, 1 too high */
 int16_t dot_x;                           /* left edge of the dot */
} TUView;
void tu_show_init(TUShow *);
/* One reading. a4 in tenths of a hertz. Returns true when it was a note that is now shown. */
bool tu_show_reading(TUShow *,const TUReading *,unsigned a4,uint32_t now);
void tu_show_view(TUShow *,uint32_t now,TUView *);
/* The page: 540 x 180. Four pixels are one cent, so 2 cents can be seen. */
enum {TU_DOT=8,TU_BAR_W=24,TU_PX_CENT=4,TU_MID_X=TIO_PAGE_W/2,TU_LINE_Y=TIO_PAGE_T1+24,TU_TICK_W=2,TU_TICK_H=8};
static inline TIORect tu_words_rect(void){return (TIORect){TIO_CORE_X0,TIO_PAGE_T0+6,TIO_CORE_W,TIO_LINE(TIO_FONT_BODY)};}
static inline TIORect tu_line_rect(void){return (TIORect){TIO_CORE_X0,TU_LINE_Y-TU_TICK_H-4,TIO_CORE_W,TU_DOT+2*(TU_TICK_H+4)};}
static inline TIORect tu_note_rect(void){return (TIORect){TIO_CORE_X0,TIO_PAGE_B1-TIO_LINE(TIO_FONT_HERO),TIO_CORE_W,TIO_LINE(TIO_FONT_HERO)};}
#endif
