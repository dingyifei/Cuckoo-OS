#ifndef TURBO_NAV_VISUAL_H
#define TURBO_NAV_VISUAL_H
#include "nav_runtime.h"
/* Stable storage owned by a page; LVGL line point references must not point to
 * a stack temporary. Two visual slots permit idle-checked swap by the adapter. */
typedef struct {int32_t x,y;} TNXY;
typedef struct {
 TNXY icon[16],route[TN_POINTS_MAX],position[4];
 unsigned icon_count,route_count;
 char distance[24],turn[TN_TURN_MAX+1],road[TN_ROAD_MAX+1],summary[48],status[64];
 bool stale;
 bool no_position; /* the phone has no position (tn_no_gps): `turn` then holds the page's words for it, and `distance` is out of date */
 bool nearby,ring;uint16_t sign;char wide[TN_TURN_MAX+1]; /* a scene without a route (nav_runtime.h): its sign of the ways on, the ring, and the line for the whole width */
} TNVisual;
bool tn_visual(const TNScene *,bool stale,TNVisual *);
/* local epoch is the already timezone-adjusted native system clock. ETA is
 * anchored at the last accepted scene, never advanced by a heartbeat. */
void tn_clock_text(char out[64],int64_t local_epoch,int64_t eta_epoch,bool stale);
#endif
