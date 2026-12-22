#ifndef TIO_TUNER_SESSION_H
#define TIO_TUNER_SESSION_H
/* The microphone side of the tuner: from asking for the microphone to the moment it is free again.
 *
 * Stock 1.0.7.22 has one way to the microphone that takes turns with everything else: the "algo record" session
 * (rayneo_audio_algo_record_open and _close, link.ld stock_algo_open and stock_algo_close). Its thread for audio focus (rayneo_audio_thread_focus)
 * pauses the wake word and Life Log before it opens the microphone, puts them back afterwards, and ends the session by
 * itself when the assistant, a recording, Live captions or a translation wants to start. docs/tuner-design.md has the two
 * small hooks that make it give plain samples of one microphone.
 *
 * Three threads touch a TUSession:
 *  - the UI thread (LVGL): every function here except the two callbacks;
 *  - the focus thread: tu_session_event;
 *  - the session's reader thread: tu_session_sound. Stock joins that thread before it sends a last event.
 * What they share is the fields marked shared, one aligned word each. After a last event stock never touches the session
 * again, so tu_session_poll may hand the memory back. Until then it must stay allocated, also when the page is long gone.
 *
 * No sound leaves this file: samples go into the detector and are overwritten, readings are a note. Nothing is written to a
 * file or sent to the phone (tests/tuner_private_test.py reads the sources for that). */
#include "tuner_pitch.h"
enum {
 TU_MODE=0,              /* what the session is opened with: open() takes only a mode that stock has a format text for */
 TU_MIC_MODE=9,          /* what the first hook makes of it: above 8 stock selects the plain left microphone */
 TU_BLOCK=480
};
/* Stock's events (FUN_108e38d4): what happened. All but STARTED and STUCK are last events. */
typedef enum {TU_EV_STARTED=0,TU_EV_CLOSED=1,TU_EV_TAKEN=2,TU_EV_REFUSED=3,TU_EV_FAILED=4,TU_EV_STUCK=5} TUEvent;
typedef enum {
 TU_END_NONE,        /* still going */
 TU_END_PAGE,        /* the page went away: back, fold, lock, screen off, another app, restart of the menu */
 TU_END_TAKEN,       /* stock gave the microphone to something else */
 TU_END_BUSY,        /* something else had it when the tuner asked */
 TU_END_MIC_OFF,     /* the wearer switched the microphone off in the RayNeo app */
 TU_END_IDLE,        /* nobody played for TU_IDLE_MS, or the tuner was open for TU_LONGEST_MS */
 TU_END_BROKEN       /* no samples, or stock reported an error */
} TUEnd;
enum {
 TU_OPEN_MS=6000,        /* to the STARTED event. Stock may wait 5 s for a reader that hangs */
 TU_QUIET_MS=6000,       /* without one new sample: longer than stock's 5 s receive timeout, which reports by itself */
 TU_IDLE_MS=180000,      /* without a note */
 TU_LONGEST_MS=1200000,
 TU_RETRY_MS=500         /* between two tries to close */
};
typedef void (*TUEventFn)(void *ctx,int event,int result);
typedef void (*TUSoundFn)(void *ctx,const void *bytes,size_t n);
typedef struct {
 int (*open)(unsigned mode,TUEventFn,TUSoundFn,void *ctx);   /* 0, or a negative error and no event ever */
 int (*close)(void);                                         /* 0 = asked; the answer is an event */
 bool (*mic_allowed)(void);                                  /* the microphone switch of the RayNeo app */
} TUStock;
/* What the reader thread needs of stock: the session's stop flag and the recorder's read (it waits at most 5 s; -4 = again). */
typedef struct {bool (*stopped)(void);int (*read)(void *recorder,void *to,size_t n);} TUPipe;
typedef struct {
 const TUStock *stock;
 uint32_t opened,asked,moved,noted;      /* UI thread: times in ms */
 uint32_t seen_sound;                    /* UI thread: the last value of sound */
 uint8_t end;                            /* UI thread: TUEnd */
 bool running,closing;                   /* UI thread: open() took the session; close() was asked */
 /* shared, each written by one side with release and read with acquire */
 uint32_t last;                          /* focus thread: 0, or 1 + the last event */
 uint32_t started;                       /* focus thread: 1 after STARTED */
 uint32_t stuck;                         /* focus thread: how often a stop failed */
 uint32_t mute;                          /* UI thread: 1 = throw samples away */
 uint32_t sound;                         /* reader thread: blocks so far */
 uint32_t word;                          /* reader thread: the newest reading, see tu_word */
 /* reader thread only until the last event */
 uint32_t readings;
 uint16_t block[TU_BLOCK/2];             /* 15 ms, as the microphone gives them */
 TUPitch pitch;
} TUSession;
/* One reading in one word: number (5 bits), kind (2), period (25). 416*65536 < 2^25. */
static inline uint32_t tu_word(uint32_t number,const TUReading *r){return (number&31u)<<27|(uint32_t)(r->kind&3u)<<25|(r->period&0x1ffffffu);}
static inline void tu_unword(uint32_t w,TUReading *r){r->kind=(uint8_t)(w>>25&3u);r->period=w&0x1ffffffu;r->clear=0;}
/* Asks for the microphone. false: nothing was opened and the session may be freed at once; end says why. */
bool tu_session_open(TUSession *,const TUStock *,uint32_t now);
/* Ends it, from wherever the page ended. Safe to call again and before the microphone was ever open. */
void tu_session_close(TUSession *,TUEnd why,uint32_t now);
/* On every tick of the page's timer, and on after the page is gone. true: the session is over, its sound is wiped and the
 * memory may be freed. */
bool tu_session_poll(TUSession *,uint32_t now);
/* The newest reading, once. false: no new one since *number (start with 0). */
bool tu_session_reading(TUSession *,uint32_t *number,TUReading *);
/* The page tells that a note was shown, so the tuner does not end for lack of playing. */
void tu_session_played(TUSession *,uint32_t now);
void tu_session_event(void *session,int event,int result);
void tu_session_sound(void *session,const void *bytes,size_t n);
/* The whole life of the reader thread: 0 when stock stopped it, else the negative error it ended with, which the caller
 * reports as stock's own reader does. Uses no stack to speak of (stock's thread has 4 KB). */
int tu_session_read(TUSession *,const TUPipe *,void *recorder);
#endif
