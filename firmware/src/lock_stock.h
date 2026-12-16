#ifndef TIO_LOCK_STOCK_H
#define TIO_LOCK_STOCK_H
/* Stock functions and data the PIN lock (lock-v1) calls or reads (1.0.6.11; the 1.0.7.22 addresses come from the rebase
   table, the layout values from stock_layout.h). Each name is a link.ld symbol that entered the
   tree through the rebase table (REVIEWED_UNIVERSE_CHANGES addLinkld in tools/rebase_derive.py, addedCode/addedRam in
   tests/rebase_independent_test.py). Behaviour notes come from the static lock RE (SYMBOLS.md, HOOKS.md); nothing here
   was checked on a device. The entry-trampoline gates (trampolines.S, lock_hook_*) call the lock_refuse_* and
   lock_on_factory_reset functions declared at the end; lock-v1 defines them. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/* Head word of stock's LVGL input interceptor list (RAM; NULL or the first node {const char *name, int (*handler)(void *),
   uint8_t last result, next}). The keypad read walks it from the head on the LVGL thread with no lock. */
extern void *volatile tio_key_interceptors;

/* SysStateMonitor helper: timegm() of the PMU RTC, UTC seconds; 0 when the read or the conversion fails. A failed PMU
   read can also give a far-future value (tm_year 63636), so callers bound the result. */
extern int64_t pmu_rtc_epoch(void);

/* AssistantService voice wakeup enable / disable (no result). Stock re-enables the wake word on every RUNNING entry. */
extern void kws_enable(void);
extern void kws_disable(void);

/* Frees every queued button event and clears the gesture press state, including the factory-reset prepare byte of a
   five-press in progress. Stock calls it once at app start. */
extern void key_queue_flush(void);

/* read(fd, buf, len) on a uORB topic fd (the rayneo wheel reader's sensor_ots subscription; 16-byte records). */
extern int ots_topic_read(int fd, void *buf, size_t len);

/* The RayNeo keypad and wheel read callbacks (LVGL indev read_cb, void f(lv_indev_t *, lv_indev_data_t *)) are
   entry-patched: every call, from the indev slot or chained by NavigationWheelCapture, enters lock_hook_key_read /
   lock_hook_wheel_read, which call stock_key_read / stock_wheel_read (trampolines.S) to run stock.
   1.0.7.22: stock's wheel read also hands each topic batch (copied, at most 8 records) to a 4-slot raw-sample listener
   table before the raw-wheel callback. The lock's drain (locked) and the card hold read the topic themselves, so those
   listeners get nothing on those polls, as the raw broadcast gets nothing. The one registrant found is stock's input
   monitor, which passes the samples on to the open page only while the screen is on and focus mode allows it: nothing that
   should run while locked, and during a card hold the page under the card is meant to stay still. */
void lock_hook_key_read(void *indev, void *data);
void lock_hook_wheel_read(void *indev, void *data);
extern void stock_key_read(void *indev, void *data);
extern void stock_wheel_read(void *indev, void *data);

/* Neck-monitor link to the Bluetooth core (docs/lock-design.md §7, head motion).
   neck_send: "neck_monitor_rpmsg_ap_send_to_bth": queues a stock neck message (malloc'd 0x408-byte envelope) for the
   neck tx thread, which sends it and frees it. timeout -1 waits for room in the queue, any other value is a timed send;
   0 = queued (the tx thread owns the message), -1 = not queued (RPMsg not initialised or the queue refused it; the
   caller still owns and frees it). Stock's own callers wait for an ACK afterwards; the lock sends fire-and-forget.
   The neck rx endpoint callback is entry-patched: lock_hook_neck_rx (trampolines.S) hands the Bluetooth core's
   "motion seen" messages to lock_motion_rx (RPMsg receive path: no call that can wait) and passes every other
   message to stock_neck_rx. */
extern int neck_send(void *msg, int32_t timeout);
void lock_motion_rx(void);
int lock_hook_neck_rx(void *ept, void *data, size_t len, uint32_t src, void *priv);
extern int stock_neck_rx(void *ept, void *data, size_t len, uint32_t src, void *priv);

/* Entry-trampoline gates (trampolines.S). Return true to refuse the stock call. The first three stand in the assistant
   only: canWakeup, openRemoteAudioStream and openRecorder. Its second recorder and MuseChat's are refused at their calls
   (lock_hook_normal_recorder, lock_hook_muse_start below). No gate of ours is on Life Log, the Recorder app, Conversation
   Assist or Prompter, which open the microphone themselves and go on while locked as in stock (docs/lock-design.md §6a). */
bool lock_refuse_can_wakeup(void);
bool lock_refuse_open_remote_audio(void);
bool lock_refuse_open_recorder(void);
/* 1.0.7.22 Live Rewind: the RecallController trigger entry (trampolines.S lock_hook_recall_trigger). Any thread; the
   same answer as lock_refuse_can_wakeup. */
bool lock_refuse_recall(void);
/* 1.0.7.22 Live Rewind, ending a running round (lock_native.c sync). stock_recall_controller returns the RecallController,
   a static object (the getter only registers its destructor, once). stock_recall_exit(controller, close_page, rc) is the
   one end every stock path takes: a press on the Recall page (close_page 1, rc 0), back (1, 1), the hall fold (1, 5), the
   controller's own timeouts (1, 2), power-off and others. It cancels the audio sender, closes the 0x1d round, tells the
   phone {"id","rc"} once and leaves the page; while the page is still opening it stops the audio at once and the
   controller's 50 ms LVGL timer finishes the rest. With no round open it changes nothing that shows. LVGL thread only:
   stock calls it there from LVGL timers, the launcher's hall message and inside the wheel read. It takes the sender's and
   the protocol's mutexes, which stock's audio worker releases before each send to the link. */
extern void *stock_recall_controller(void);
extern void stock_recall_exit(void *controller, int close_page, unsigned rc);
/* 1.0.7.22 MuseChat, ending a running voice turn (lock_native.c muse_end). A turn is one spoken question to Muse: waiting for
   the wake-word engine to let go of the microphone, recording, sent, being answered.
   stock_muse_running: 1 while a turn is anywhere in that or MuseChat's recorder is on, else 0.
   stock_muse_cancel: stock's own end when the Muse page goes, or is no longer on top. The turn becomes "cancelled", the
   recorded sound still to be sent is dropped, and the phone is told when part of it was sent. It also clears the replies
   Muse keeps for the page, so it is called only with a turn running.
   stock_muse_mic_stop: stops the recorder if MuseChat started it, and lets the wake word follow. If another thread is in the
   recorder at that moment it does nothing, and MuseChat's 50 ms LVGL timer, which sees the turn is over, tries again; sound
   recorded until then is dropped, because the turn is over. Stock's page leave calls the two in this order; the other way
   round, a recording that was just being finished would be sent.
   LVGL thread only, as in stock. They take MuseLink's mutex (statically initialised, so a boot that locks is safe) and the
   recorder's. */
extern int stock_muse_running(void);
extern void stock_muse_cancel(void);
extern void stock_muse_mic_stop(void);
/* RecorderAdapter start (the adapter, the type, the data callback): 1 started, 0 not. The Recorder app, the assistant and
   MuseChat share it. lock_hook_muse_start stands at MuseChat's own call only (its capture timer, LVGL thread), so the other
   users keep stock's. A refusal returns 0: stock then ends the turn with its "request failed" error and frees the callback. */
extern int stock_recorder_start(void *recorder, unsigned type, void *callback);
int lock_hook_muse_start(void *recorder, unsigned type, void *callback);
/* The assistant's second recorder, AudioAdapter openNormalRecorder: stock's "recorder start" takes it instead of openRecorder
   when the wake word's recorder is not in use, and its sound goes to the phone without openRecorder's flag. It also takes
   over a recorder that already runs. lock_hook_normal_recorder stands at its one call, in the assistant's state machine
   (any thread; the result is unused, as openRecorder's is), and refuses as the gate on openRecorder does. Stock has the
   assistant in its mute state while locked, which returns before both; this call is for the times when it has not. */
extern void stock_normal_recorder(void);
void lock_hook_normal_recorder(void);
/* Runs with the screen controller mutex held: read lock state only, never call a screen or nav function. */
bool lock_refuse_screen(uint32_t new_state, uint32_t source);
/* Entry of the factory-reset worker (LVGL timer callback, UI thread). Stock arms it only after the ERPC reset reported
   success. As far as we read that never happens on 1.0.6.11 and 1.0.7.22: the five-press gesture is never allowed, and
   its reset isn't implemented in these builds. The phone's resets don't come here either. So the lock record survives
   every reset we know; docs/lock-design.md section 9 has the details. */
void lock_on_factory_reset(void);

#endif
