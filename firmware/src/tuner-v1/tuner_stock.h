#ifndef TIO_TUNER_STOCK_H
#define TIO_TUNER_STOCK_H
/* The tuner's side of stock 1.0.7.22's "algo record" session (docs/tuner-design.md, "The microphone"; link.ld, newOnly). */
#include "tuner_session.h"
/* rayneo_audio_algo_record_open(mode, event, sound, ctx): 0, or negative and no event ever. Posts to the focus thread. */
extern int stock_algo_open(unsigned mode,TUEventFn event,TUSoundFn sound,void *ctx);
extern int stock_algo_close(void);
/* Is the session stopping? Takes stock's session lock. */
extern bool stock_algo_stopped(void);
/* The recorder's read: 1..n bytes, 0 or negative; waits at most 5 s; -4 = interrupted, read again. */
extern int stock_capture_read(void *recorder,void *to,size_t n);
/* The RayNeo app's microphone switch. */
extern int stock_mic_on(void);
/* Data, never called: two LDR (literal) instructions, whose literals are where stock keeps the session's event callback
 * and its context. */
extern const uint8_t stock_algo_event_ldr[],stock_algo_ctx_ldr[];
extern const TUStock tu_stock;
/* Hook 1 (trampolines.S tuner_mode_shim, where stock is about to set the microphone mode of a session that starts): the recorder's
 * format text for a session of ours, whose mode byte becomes TU_MIC_MODE; or NULL: stock's text and mode stay. */
const char *tuner_options(uint8_t *mode);
/* Hook 2 (trampolines.S tuner_reader_shim, the first call in stock's reader loop): TU_NOT_OURS, or the whole life of the
 * reader thread and how it ended: 0 stopped, negative an error. */
enum {TU_NOT_OURS=1};
int tuner_reader(void *recorder);
#endif
