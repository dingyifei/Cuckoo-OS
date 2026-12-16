#ifndef TURBO_NEAR_ROADS_H
#define TURBO_NEAR_ROADS_H
#include <stdbool.h>
#include <stdint.h>
/* "Where am I" without a route: the street the wearer is on, the way they go along it, and the next intersections.
 * Pure C over caller-owned road lines: no allocation, no clock, no location API, no map source named here.
 *
 * Roads are plain lines in metres, x east and y north of an origin the caller picks. They may come from map tiles, so
 * nothing is taken for granted: no node ids, a road cut into pieces at tile edges, the same piece twice (tiles
 * overlap), a side street that stops a metre short of the street it joins. An intersection is therefore found by shape:
 * a place where at least two ways leave besides the one the wearer comes from. A bend, or two pieces of one road end to
 * end, is none. Roads on different levels (bridge, tunnel, layer) meet only where one of them ends. */
typedef struct {double x,y;} NRPoint;
enum {
 NR_BRIDGE=1,NR_TUNNEL=2,
 NR_MINOR=4,      /* alleys, driveways, footways, steps: the wearer may be on one, but crossing one is no intersection */
 NR_BARRED=8,     /* not for this traveller (a motorway on foot): never the wearer's road and never an intersection */
 NR_NAME_ONLY=16  /* a line that only carries a name for the road drawn under it */
};
typedef struct {uint32_t first,count,name;uint8_t cls,flags;int8_t layer;} NRRoad; /* name: the caller's id, 0 none; cls: 0 largest */
typedef struct {
 const NRPoint *points;const NRRoad *roads;uint32_t point_count,road_count;
 double edge;     /* the lines are complete for |x|,|y| up to here; 0 when parts are missing, then no dead end is claimed */
} NRMap;
#define NR_JUNCTIONS 3u
#define NR_PATH 64u
#define NR_AHEAD_M 400.0
typedef struct {
 NRPoint at;double metres;      /* along the road from the wearer */
 uint32_t cross,cross_other;    /* the street met there; the second one when its two sides have different names */
 uint16_t arms;                 /* ways on, bit 0 straight ahead, then clockwise every 22.5 degrees */
 bool ends;                     /* the wearer's street (their half of it, when divided) does not go on here */
} NRJunction;
typedef enum {
 NR_NO_ROADS,   /* the map holds no road */
 NR_WEAK,       /* the position is too rough to name a street */
 NR_OFF_ROAD,   /* no road near */
 NR_ON_ROAD,    /* on a street, the way along it not known yet */
 NR_AHEAD,      /* next[0] is the next intersection */
 NR_DEAD_END,   /* the street ends after end_metres without one */
 NR_CLEAR       /* none within NR_AHEAD_M, or the map ends first */
} NRState;
typedef struct {
 NRState state;
 uint32_t road,street;          /* index of the line matched; its name or 0 */
 NRPoint on;double offset,way;  /* the place on the road, metres from the fix to it, travel bearing or -1 */
 unsigned count;NRJunction next[NR_JUNCTIONS];double end_metres;
 unsigned path_count;NRPoint path[NR_PATH]; /* the street ahead, from the wearer on, as drawn */
} NRView;
typedef struct {
 NRPoint at;double accuracy;    /* metres; negative is no position */
 double heading;                /* degrees clockwise from true north, negative when not known (nr_heading) */
} NRFix;
typedef struct {
 bool valid;NRPoint on;double axis,way;uint32_t name;unsigned strikes;
 bool coming,passed;NRPoint coming_at,passed_at;uint32_t coming_cross,passed_cross;
} NRTrack; /* all zero to start; the same one for every fix */
bool nr_map_ok(const NRMap *);
/* The name of one road at p, where it runs at the bearing `along`: its own, or that of the name line lying over it there; 0 none. */
uint32_t nr_name_at(const NRMap *,uint32_t road,NRPoint p,double along);
/* One fix. False (view all zero) only for a bad map or bad numbers. */
bool nr_look(const NRMap *,NRTrack *,const NRFix *,NRView *);
/* The caller moved the map's origin by (dx,dy) metres: what is remembered moves with it. */
void nr_shift(NRTrack *,double dx,double dy);

/* The way the wearer goes. A GPS course is right only while moving, a phone's compass only while the phone is held
 * pointing ahead (the caller knows), so the caller passes -1 for what does not count. Without either, the last heading
 * holds for NR_HOLD_S and is then unknown: an old arrow is worse than none. */
#define NR_HOLD_S 60.0
typedef enum {NR_HEAD_NONE,NR_HEAD_MOVING,NR_HEAD_COMPASS,NR_HEAD_HELD} NRHeadSource;
typedef struct {double degrees,at;NRHeadSource source;} NRHeading; /* all zero to start */
/* Returns the heading or -1. course_error and compass_error in degrees, negative when the reading is not valid. */
double nr_heading(NRHeading *,double now,double speed,double course,double course_error,double compass,double compass_error);
#endif
