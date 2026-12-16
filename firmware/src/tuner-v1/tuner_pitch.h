#ifndef TIO_TUNER_PITCH_H
#define TIO_TUNER_PITCH_H
/* The tuner's pitch detector. Pure C: integers only, no library call, no allocation, no global that can be written. The
 * caller owns one TUPitch (about 2.9 KB, TU_PITCH_BYTES_MAX) and gives it microphone samples: 16,000 a second, 16 bit, one
 * channel, in blocks of any size. Every TU_HOP samples (30 ms) it gives one reading over the last TU_WINDOW samples (64 ms).
 *
 * How it works:
 *  1. A DC blocker (20 Hz) and a 31-tap low-pass (600 Hz). The harmonics above say nothing more about the note, and a real
 *     string's high harmonics are sharp, so they would pull the reading up.
 *  2. How alike the window is to itself t samples later (the normalised square difference of McLeod and Wyvill, 1 = the
 *     same), for every second t from 12 to 412 samples (about 1,200 Hz down to 38.8 Hz), on every fourth sample. The first t that is nearly as good
 *     as the best is the period. It does not need the fundamental, so a small microphone that loses it does no harm.
 *  3. The same at every sample around that period, with a parabola through the best point; then around 2, 3, 5... periods
 *     while they fit in TU_LONGEST samples, which divides the error by that number.
 *  4. Below 200 Hz, the strength of harmonics 1 to 8. Two strings at once repeat together at a period neither of them has; then
 *     harmonics 1 and 2 are missing, or only every second or third one is there. That reading is TU_MIXED, not a note. So is
 *     one that repeats, but not well enough for a note.
 * A string that still rings does no harm once it is about 14 dB quieter than the one just played. Until then the reading is
 * TU_MIXED, or, for strings an octave, a twelfth or two octaves apart, the lower one's name.
 *
 * Nothing here keeps or gives out sound: a reading is a period and two small numbers. tu_pitch_wipe overwrites the state. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
enum {
 TU_RATE=16000,TU_WINDOW=1024,TU_HOP=480,TU_CHUNK=120,TU_TAPS=31,
 TU_LAG_MIN=12,TU_LAG_MAX=412,TU_LAG_STEP=2,TU_LAGS=(TU_LAG_MAX-TU_LAG_MIN)/TU_LAG_STEP+1,
 TU_LONGEST=640,TU_KEEP=16,TU_PEAKS=40,
 TU_PITCH_BYTES_MAX=3000
};
typedef enum {
 TU_SILENT,     /* quieter than TU_FLOOR */
 TU_UNCLEAR,    /* sound that does not repeat: noise */
 TU_MIXED,      /* more than one string. Speech can give it too */
 TU_PITCH_OK    /* one note: period is valid */
} TUKind;
typedef struct {
 uint8_t kind;        /* TUKind */
 uint16_t clear;      /* 0..1000: how alike one period is to the next (valid for TU_UNCLEAR and above) */
 uint32_t period;     /* samples in one period times 65536; valid for TU_PITCH_OK */
} TUReading;
typedef struct {
 int32_t dc_last,dc;                  /* the DC blocker: last input, output times 256 */
 int16_t in[TU_TAPS-1+TU_CHUNK];      /* after the DC blocker: the low-pass filter's last 30 inputs, then the new ones */
 uint16_t fresh;                      /* new ones so far, below TU_CHUNK */
 uint8_t odd,have_odd;                /* tu_pitch_bytes: the first half of a sample that was split */
 int16_t win[TU_WINDOW];              /* filtered samples, oldest first */
 uint16_t hop;                        /* samples moved into win[] since the last reading */
 int16_t like[TU_LAGS];               /* step 2, times 16384 */
 struct {int16_t lag;uint32_t off;} kept[TU_KEEP];   /* step 3's results in this reading */
 uint8_t kept_at;
} TUPitch;
_Static_assert(sizeof(TUPitch)<=TU_PITCH_BYTES_MAX,"tuner: the detector's state grew");
void tu_pitch_init(TUPitch *);
/* Give n samples. Returns how many readings were made; the newest is in *out (untouched when 0). NULL state, samples or
 * out with n>0: 0 and nothing is read. */
unsigned tu_pitch_push(TUPitch *,const int16_t *samples,size_t n,TUReading *out);
/* The same from a byte stream (a socket may split a sample): little-endian, any address, any length. */
unsigned tu_pitch_bytes(TUPitch *,const void *bytes,size_t n,TUReading *out);
void tu_pitch_wipe(TUPitch *);   /* overwrites every byte with zero, also when the compiler thinks nobody reads it */
/* The note of a period. a4 is the pitch of A4 in tenths of a hertz, 4000..4800 (4400 = 440 Hz). midi 69 = A4. cents is the
 * distance from that note times 256, -50*256..+50*256. false: the period or a4 is out of range. */
typedef struct {uint8_t midi;int16_t cents256;} TUNote;
bool tu_note(uint32_t period,unsigned a4,TUNote *);
#endif
