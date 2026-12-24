#ifndef TURBO_WEAR_WORD_H
#define TURBO_WEAR_WORD_H
/* The phone's reading of the wear-chip probe's word, which glasses with TMG27 up to 1.0.7.22.1 send. Later firmware has no
 * probe: stock's bus driver has a fixed limit of about 1 s for each wait, twice the probe's whole time budget, and a
 * transfer holds the bus and the calling thread until then, so the probe ran out of time on the glasses. The probe only
 * says whether a chip answers at 0x28..0x2F on an AP I2C bus with the rails as stock sets them. "None found" does not
 * prove that no wear sensor is fitted (its rail may be off, it may sit on another bus or address); "found" proves a chip,
 * not that it senses wear. A WhoAmI of 0x20 with revision 0x22 is what Semtech's SX9210 answers. */
#include "diagnostics.h"
enum TDWearVerdict {
 TD_WEAR_NOT_REPORTED=0, /* no word: glasses without caps bit 21, a periodic sample, or a status the probe has not run for yet */
 TD_WEAR_NOT_COUNTED=1,  /* the probe ran, but a control did not answer, a bus could not be opened, or the time ran out first */
 TD_WEAR_NONE=2,         /* every control answered, every address on ports 0..2 was read: nothing answered there */
 TD_WEAR_FOUND=3,        /* every control answered and at least one address answered */
};
enum TDWearReason {
 TD_WR_NONE=0,           /* NONE or FOUND: the controls answered */
 TD_WR_OLD_GLASSES,      /* not reported: the glasses have no probe (no caps bit 21) */
 TD_WR_PENDING,          /* not reported: the probe runs at the first status query 20 s or more after a start */
 TD_WR_CONTROLS,         /* not counted: a control did not answer, so a silent bus proves nothing */
 TD_WR_BUS,              /* not counted: a port's bus could not be opened, so its addresses were not read */
 TD_WR_TIME,             /* not counted: the time budget ran out before every address was read, and nothing answered */
};
/* The verdict of one decoded status sample (td_decode's output); *reason when reason is not NULL. A hit found before the
 * time ran out is still FOUND. Whether the bus recovered after the pass is TW_S_AFTER, shown on its own, not a verdict. */
enum TDWearVerdict td_wear_verdict(const TDSample *s,enum TDWearReason *reason);
#endif
