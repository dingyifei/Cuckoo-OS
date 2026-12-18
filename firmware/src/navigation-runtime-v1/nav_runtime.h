#ifndef TURBO_NAV_RUNTIME_H
#define TURBO_NAV_RUNTIME_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
/* New, private protocol. NOT accepted by the currently flashed TDP1 firmware.
 * Call only on the Launcher/UI executor, after paired-source validation. */
#define TN_PACKET_MAX 4096u
#define TN_POINTS_MAX 32u
#define TN_ROAD_MAX 96u
#define TN_TURN_MAX 48u
#define TN_IDLE_MS 60000u
#define TN_LINK_MS 30000u
enum TNOp { TN_START=1,TN_UPDATE=2,TN_HEARTBEAT=3,TN_STOP=4,TN_MODE=5,TN_QUERY=6 };
enum TNResult { TN_OK=0,TN_BAD_PACKET=1,TN_UNAUTHORIZED=2,TN_BUSY=3,TN_STALE=4,TN_UI_FAILED=5,TN_NO_SESSION=6 };
enum TNPower { TN_POWER_RELEASE=0,TN_POWER_WAKE_HOLD=1,TN_POWER_SLEEP=2 };
enum TNMode { TN_SMART=0,TN_ALWAYS=1 };
enum TNIcon { TN_UNKNOWN=0,TN_STRAIGHT,TN_LEFT,TN_RIGHT,TN_SLIGHT_LEFT,TN_SLIGHT_RIGHT,
 TN_SHARP_LEFT,TN_SHARP_RIGHT,TN_UTURN,TN_ROUNDABOUT,TN_ARRIVE,TN_ICON_COUNT };
typedef struct { uint16_t x,y; } TNPoint; /* normalized 0..1023, not GPS coordinates */
typedef struct {
 uint32_t distance_m,remaining_m,remaining_s;
 uint16_t heading;TNPoint position;
 uint8_t icon,point_count,mode;
 uint8_t nearby; /* 1: no route, the page says where the wearer is (below); older glasses answer such a scene with TN_BAD_PACKET */
 char road[TN_ROAD_MAX+1],turn[TN_TURN_MAX+1];
 TNPoint points[TN_POINTS_MAX];
} TNScene;
/* A scene with nearby 1. distance_m: to the next intersection, 0 for no number. turn: the street met there, or, with neither a number nor a sign, one
 * line for the whole width. road: the middle line, finished by the phone. remaining_s: the ways on at the intersection in bits 0 to 15 (bit 0 straight
 * ahead, then clockwise every 22.5 degrees; 0 no sign), and TN_NEARBY_LOST while the way the wearer goes is not known: the map then has a ring in
 * place of the arrow. remaining_m: 1 in a START that answers the glasses' request (a reply with session and sequence 0), else 0. */
#define TN_NEARBY_LOST 0x10000u
#define TN_NEARBY_MS 120000u   /* the page closes this long after it opened or was last pressed */
typedef struct {
 void *ctx;
 bool (*available)(void *); /* native business/OTA/recording/assistant conflict gate */
 bool (*enter)(void *,const TNScene *); /* prepare and enter navigation, NOT test page */
 bool (*render)(void *,const TNScene *,bool stale); /* complete update in one UI turn */
 bool (*power)(void *,enum TNPower); /* own token only; never unlock another app */
 void (*leave)(void *); /* release native view ownership; no forced global screen off */
 /* nav(12), both optional (NULL: a resume START opens the page as any START does). A resume START (TN_FLAG_RESUME) with no open page
  * asks keep_closed; true means the wearer closed the page, and start_closed then takes the trip with its page closed (no available, enter
  * or wake): the session starts hidden, as tn_detach leaves one. A false start_closed refuses the START (TN_UI_FAILED), the old session kept. */
 bool (*keep_closed)(void *);
 bool (*start_closed)(void *,const TNScene *);
} TNUI;
typedef struct {
 TNScene scene;
 uint32_t sid,sequence,digest,last_sid,last_link,last_update,last_button;
 bool active,connected,awake,held,stale,button_valid;
 bool hidden; /* TMG8: the route's data session goes on while its page is closed (no UI, no power hold) */
 uint8_t last_result;
} TNRuntime;
typedef struct { enum TNResult result;uint32_t sid,sequence;bool active,awake,stale;uint8_t mode; } TNReply;
void tn_init(TNRuntime *);
TNReply tn_receive(TNRuntime *,const TNUI *,const uint8_t *,size_t,uint32_t now,bool paired);
void tn_tick(TNRuntime *,const TNUI *,uint32_t now);
bool tn_button_wake(TNRuntime *,const TNUI *,uint32_t now);
void tn_disconnect(TNRuntime *,const TNUI *);
void tn_local_exit(TNRuntime *,const TNUI *);
/* TMG8 background route state. tn_detach closes the page (leave, power hold released) but keeps the session's data: scene, sid, sequence and
 * the stale clocks. Updates and heartbeats go on being accepted with no render and no wake. The session ends on STOP, a new START with a newer
 * sid (which takes over an open page too), 60 s without an update, 30 s without any packet, or tn_disconnect. Returns false (nothing changed) unless the session is live and unstale.
 * tn_attach reopens the page from the kept scene without a new handshake; false leaves the session hidden (or ended, when it went stale). */
bool tn_detach(TNRuntime *,const TNUI *);
bool tn_attach(TNRuntime *,const TNUI *,uint32_t now);
/* The instruction of a frame the phone sends while it has no position. The distance in that frame is the last one known and may be minutes old:
 * neither the page nor the menu title shows it. Older firmware does not know the rule and goes on showing the number. */
#define TN_NO_GPS "No GPS"
bool tn_no_gps(const char *turn);
size_t tn_encode(uint8_t *,size_t,enum TNOp,uint32_t sid,uint32_t sequence,const TNScene *);
/* nav(12): header byte 6 is TN_FLAG_RESUME on a START that goes on a trip the glasses already took (a reconnect, a retry after a lost link),
 * else 0; byte 7 is always 0. Any other value, or the flag on another op, is TN_BAD_PACKET. Glasses that take it say so with TN_CAP_RESUME
 * in byte 24 of their QUERY reply (a little-endian word the phone reads whole; the caps are 15 without it, 31 with it); older glasses
 * answer a flagged START with TN_BAD_PACKET. The CRC covers byte 6 as before. */
#define TN_FLAG_RESUME 1u
#define TN_CAP_RESUME 16u
static inline bool tn_flags_ok(const uint8_t *p){return !p[7]&&(!p[6]||(p[5]==TN_START&&p[6]==TN_FLAG_RESUME));}
size_t tn_encode_start(uint8_t *,size_t,uint32_t sid,uint32_t sequence,const TNScene *,bool resume);
size_t tn_reply_encode(uint8_t *,size_t,TNReply);
uint32_t tn_crc(const uint8_t *,size_t);
bool tn_packet_valid(const uint8_t *,size_t);
#endif
