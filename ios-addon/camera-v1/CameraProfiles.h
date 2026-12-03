#ifndef TC_CAMERA_PROFILES_H
#define TC_CAMERA_PROFILES_H
#include <stddef.h>
/* The default is the fastest profile: what the camera page uses until the user picks a quality, and what an index out of
 * range falls back to. */
enum {TC_PREVIEW_PROFILES=4,TC_PREVIEW_DEFAULT=0};
typedef struct {unsigned width,height,bits;double sampleSeconds,frameSeconds;} TCPreviewProfile;
const TCPreviewProfile *tc_preview_profile(unsigned index);
/* The profile the camera page starts with. stored is the saved TCCameraPreviewProfile, or -1 when none is saved; chosen says
 * the user picked it on the choice page. Earlier builds saved their default (3) on every page open, so a 3 the user did not
 * choose counts as unset. 0, 1 and 2 were only ever saved by a choice and are kept. */
unsigned tc_preview_start_profile(long stored,int chosen);
double tc_preview_frame_budget(unsigned width,unsigned height,unsigned bits);
#endif
