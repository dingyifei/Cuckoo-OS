#ifndef TURBO_MUSIC_LEAD_H
#define TURBO_MUSIC_LEAD_H
#include <stdbool.h>
#include <stdint.h>

/* Lyrics lead: the user's setting for how much earlier the lens shows each lyric line. The position that goes to the lens is the
 * song's position plus the lead. The lens uses it only to pick the line (music.c tm_line; an answer carries it back and the phone
 * does not read it), so the line is the same as with every row moved earlier, in one small packet and without a new generation. */
#define TM_LEAD_DEFAULT_MS 500u   // while nothing is stored; a stored 0 is the user's "Off"
#define TM_LEAD_MAX_MS 3000u
#define TM_LEAD_STEP_MS 250u
#define TM_LEAD_POSITION_MAX_MS 86400000u   // music.c tm_decode refuses a later position

// The stored setting, held to 0...TM_LEAD_MAX_MS and to whole steps. stored: there is one.
static inline uint32_t TMLeadRead(bool stored,int64_t ms){
 if(!stored)return TM_LEAD_DEFAULT_MS;
 if(ms<=0)return 0;
 if(ms>=TM_LEAD_MAX_MS)return TM_LEAD_MAX_MS;
 return ((uint32_t)ms+TM_LEAD_STEP_MS/2)/TM_LEAD_STEP_MS*TM_LEAD_STEP_MS;
}
// The position for the lens. The sum never wraps; the lens itself caps it at the song's length.
static inline uint32_t TMLeadPosition(uint32_t position_ms,uint32_t lead_ms){
 uint64_t sum=(uint64_t)position_ms+lead_ms;
 return sum>TM_LEAD_POSITION_MAX_MS?TM_LEAD_POSITION_MAX_MS:(uint32_t)sum;
}
#endif
