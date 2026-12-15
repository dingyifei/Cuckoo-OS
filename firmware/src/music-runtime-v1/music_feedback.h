#ifndef TURBO_MUSIC_FEEDBACK_H
#define TURBO_MUSIC_FEEDBACK_H
/* TMG25 lens feedback on the Music page (docs/design-system/components/LyricStack; the owner's decisions 2 and 3 of
 * 2026-12-14): for TIO_FEEDBACK_MS (1000 ms) the 36x36 art tile shows a stroked glyph and the track row a word, both at
 * lens-high ("Paused", "Playing", "Next", "Previous"); then the control hint, or the track, returns. The lyric rows are never
 * touched, no LVGL object is added, and no wire record changes. Pure state, LVGL thread only (music_service.c, one per page).
 * Who arms it (music_service.c):
 *   - a lens press (play or pause) or wheel step, at once, from the press;
 *   - a phone-button remote command (TMQ1 op 3 with origin phone), once the iPhone has accepted it (media_native.c rc_poll);
 *     a lens-origin op 3 shows nothing more, the press already did;
 *   - a play/pause flip in a CLOCK from anywhere else, unless it matches the last play or pause shown, in the last
 *     TM_FB_ECHO_MS (it is then the echo of that press or button, whatever was shown since: a skip in between);
 * and only on an awake page that is not the firmware's waiting card. Never on the wake press (TM_RESUME) or on back; it never
 * wakes the display. A track change nobody asked for shows nothing (the new song appears as before). The firmware cannot
 * tell the song's source, so a Spotify-owned page gets the same feedback. Wrap-safe (unsigned 32-bit milliseconds). */
#include "music_layout.h"
#include "../common-v1/tio_text.h"
#define TM_FB_ECHO_MS 3000u
typedef struct {uint32_t at,pp_at;uint8_t kind,pp_kind;} TMFeedback;   /* at, kind: the last shown; pp_at, pp_kind: the last play or pause shown */
static inline void tm_fb_clear(TMFeedback *f){f->at=f->pp_at=0;f->kind=f->pp_kind=TM_FB_NONE;}
/* The page goes to sleep: nothing left to show, but the last play or pause stays known, so its CLOCK after a wake is still the echo. */
static inline void tm_fb_hide(TMFeedback *f){f->at=0;f->kind=TM_FB_NONE;}
static inline void tm_fb_show(TMFeedback *f,unsigned kind,uint32_t now){
 if(kind>TM_FB_NONE&&kind<TM_FB_KINDS){f->kind=(uint8_t)kind;f->at=now;if(kind==TM_FB_PAUSED||kind==TM_FB_PLAYING){f->pp_kind=(uint8_t)kind;f->pp_at=now;}}}
/* A CLOCK's play/pause flip: shown unless the last play or pause armed, within TM_FB_ECHO_MS, was the same kind. True when shown. */
static inline bool tm_fb_flip(TMFeedback *f,bool playing,uint32_t now){
 unsigned k=playing?TM_FB_PLAYING:TM_FB_PAUSED;if(f->pp_kind==k&&(uint32_t)(now-f->pp_at)<TM_FB_ECHO_MS)return false;tm_fb_show(f,k,now);return true;}
/* The kind on screen at `now`, or TM_FB_NONE. */
static inline unsigned tm_fb_now(const TMFeedback *f,uint32_t now){return f->kind&&(uint32_t)(now-f->at)<TIO_FEEDBACK_MS?f->kind:TM_FB_NONE;}
/* A remote command's kind by its RemoteCommandID (Apple's AMS; media-v1/media_codec.h TMQ_RC_*): Play, Pause, Toggle (by the
 * page's playing flag), Next, Previous; every other command shows nothing. */
static inline unsigned tm_fb_for_remote(unsigned command,bool playing){
 switch(command){case 0:return TM_FB_PLAYING;case 1:return TM_FB_PAUSED;case 2:return playing?TM_FB_PAUSED:TM_FB_PLAYING;
  case 3:return TM_FB_NEXT;case 4:return TM_FB_PREVIOUS;default:return TM_FB_NONE;}}
/* The word of a kind (TT_COUNT for none). */
static inline unsigned tm_fb_text(unsigned kind){
 return kind==TM_FB_PAUSED?TT_MUSIC_PAUSED:kind==TM_FB_PLAYING?TT_MUSIC_PLAYING:kind==TM_FB_NEXT?TT_MUSIC_NEXT:kind==TM_FB_PREVIOUS?TT_MUSIC_PREVIOUS:TT_COUNT;}
#endif
