#ifndef TIO_HEADING_CODEC_H
#define TIO_HEADING_CODEC_H
/* Stock's own heading channel on the glasses: business 0x58 of RayNeo's link (stock 1.0.7.22, AP 0x109ba720 and 0x109ba0ac).
 * The phone sends START or STOP; while a session runs the glasses send every heading value back.
 *
 * Every message, little-endian: 0 "NV" | 2 version 1 | 3 type | 4 session (u32) | 8 counter (u32) | 12 length of what follows the
 * header (u16) | 14 zero (u16).
 *   START (1) and STOP (2): 12 bytes, a request number (u32) and eight zeros.
 *   A value (0x83): 39 bytes. At 0x08 the heading (f32, degrees clockwise from magnetic north, 0 to below 360), at 0x1e valid
 *   (0 or 1), at 0x22 the confidence (f32, 0 to 1), at 0x26 the mode (THD_MODE_*). What tells why there is no direction yet:
 *     0x0c and 0x10  the turn and the tilt since the start (f32, degrees, -180 to 180): yaw grows to the left, so against the heading,
 *                    and pitch grows upwards. Both stay exactly 0 until the glasses know the gyro's zero, which takes a still head.
 *     0x18           the calibration's quality (f32, 0 to 1; 0: none was accepted yet)
 *     0x1c           the filled cells (u16): 24 for every 15 degrees of turn and 19 for every 10 of tilt. Fewer than before: the
 *                    glasses threw away what they had gathered and start over.
 *     0x1f           the calibration is ready, as stock calls it (0 or 1). A stored one is ready before it was checked against the field,
 *                    and 0 doesn't rule out a direction: stock can call one unready and still work with its offsets.
 *     0x20           the motion sensor (THD_SENSOR_*)
 *     0x21           why the compass doesn't count (THD_REASON_*), also while the gyro carries a valid value on; 0 when it counts.
 *                    The glasses fill it only on this channel.
 *     0x00           the sample's time (u64), and 0x14 the head's lean to the side since the start (f32, degrees)
 *   The AP copies these from the Bluetooth core's message (AP 0x109ba0ac), which 0x0c0b9b34 and 0x0c0dc34c fill there; the reasons are
 *   set in 0x0c0da5a0.
 *   The result of a command (0x81; 0x109ba300 and 0x109ba00c): 12 bytes, the command's request number (u32), the result (s16, 0:
 *   taken), the command's type (u8), the session's state (u8: 0 none, 1 starting, 2 running, 3 stopping), active (u8, 0 or 1: the
 *   sensors run) and three zeros.
 *
 * After every twelfth value come two messages about the same sample, for the calibration: DIAGNOSTICS and then SENSOR_SNAPSHOT. The Bluetooth
 * core fills both (0x0c0b9b34 packs them; 0x0c0dbb74 and 0x0c0dc34c fill the fields) and the AP passes them on unchanged (0x109ba108 and
 * 0x109ba126). All times in these messages are microseconds of one clock of the glasses, and so is a value's.
 *   DIAGNOSTICS (0x84), 255 bytes. Every field here lies at an odd place, because the message is packed:
 *     0x00 the sample's time (u64)          0x30 the offset the glasses take off the compass reading (3 f32, uT)       0x3c its quality (f32)
 *     0x40 and 0x44  how far the head moved across while the readings were taken, left and right and up and down (f32, degrees; the first
 *                    at most 360). They start over with the cells.
 *     0x4a and 0x4c  the filled cells of turn (of 24) and of tilt (of 19) (u16)
 *     0x50 and 0x51  the gyro's zero came from the factory record; it was measured on a still head (u8, 0 or 1). Without either the glasses
 *                    take no reading for the calibration.
 *     0x53 ready, as in a value             0x55 the refused tries since the last accepted one or the last start over (u8)
 *     0x58 the calibration's stage: 0 none, then 1 to THD_STAGES (thd_stage_range). At STOP the glasses keep only one of the last stage.
 *     0x59 the stage they work on, 0 after the last            0x5a and 0x5b  the stage and the result (THD_TRY_*) of the last try
 *     0x7c what became of the last reading (THD_READING_*)     0x7d good readings in a row (u16)
 *     0x7f           ten counters since the start (u32), one for each THD_READING_* from 1. Nothing in stock counts the fifth.
 *     0xa7 the strength of the last reading (f32, uT)          0xb9 why the last try was refused (THD_CAUSE_*)
 *     0xbd the compass is set aside after a jump of the field (u8)
 *     0xdb and 0xdf  how badly the last try's readings fit one offset (f32, uT), and how well they determine it (f32)
 *     0xf3 and 0xf7  the weakest and the strongest field in the cells once the offset is off (f32, uT)
 *   The glasses clear the last try and the refused tries when they throw the cells away. After the second or third refusal, or one that is far
 *   off, they do that in the same step, so such a refusal never shows here: only the cells drop, and a LOG line tells why.
 *   SENSOR_SNAPSHOT (0x87), 102 bytes:
 *     0x00 the sample's time (u64)          0x08 the compass reading's (u64)
 *     0x10 the acceleration (3 f32, m/s2)   0x1c and 0x28  the rate of turn as read, and with the gyro's zero off (3 f32 each, rad/s)
 *     0x34 the compass reading as read (3 f32, uT)
 *     0x40 the same with the offset and the soft iron off (3 f32). All zero when this sample brought no new reading or the head moved hard.
 *     0x4c the direction from this reading alone, carried on to the acceleration's time; 0x50 the direction the glasses give, or 0 while the
 *          mode at 0x64 is 0 and they give none; 0x54 the first minus the second before they took it in (f32, degrees). The first and the last
 *          are 0 when the reading didn't count.
 *     0x58 how far the field points away from where it did (f32, degrees)          0x5c the confidence (f32)
 *     0x60 the reading's age (u16, ms)      0x62 a fresh reading, under 160 ms     0x63 a new one      0x64 the mode      0x65 the motion sensor
 *   The direction can be worked out again from these (0x0c0da5a0). a is the acceleration and m the compass reading at 0x40, both turned by the
 *   rotation R between the motion sensor and the head, x to the right, y ahead and z up:
 *     roll = atan2(-ax, az), pitch = atan2(-ay, sqrt(ax*ax + az*az))
 *     direction = atan2(-mx*cos(roll) - mz*sin(roll), -mx*sin(roll)*sin(pitch) + my*cos(pitch) + mz*cos(roll)*sin(pitch))
 *   R comes from the factory record. No message on this channel holds it; stock writes it to its own log only (R_world_imu).
 *   LOG (0x85), 12 bytes and the text: 0x00 the time (u64), 0x08 the level of syslog, 0x09 1 when the text was cut, 0x0a the text's length (u16,
 *   at most 180), 0x0c the text, in ASCII. It is stock's own report on the calibration.
 * The glasses send STATUS (0x82, 60 bytes) and a time answer (0x86, 20 bytes) too. Nothing here reads them.
 *
 * A START's results: -2, the glasses are still ending the session before, whose STOP they have; -5, no memory or no thread; -1, -3
 * and -4 from the Bluetooth processor, which has closed the sensors again; -100, the command did not reach it; -101, it gave no
 * answer in 3 seconds and may still start. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
enum {THD_BUSINESS=0x58,THD_HEADER=16,THD_COMMAND_BODY=12,THD_COMMAND=THD_HEADER+THD_COMMAND_BODY,THD_VALUE_BODY=39,THD_VALUE=THD_HEADER+THD_VALUE_BODY,THD_RESULT_BODY=12,THD_RESULT=THD_HEADER+THD_RESULT_BODY,
 THD_STATUS_BODY=60,THD_DIAGNOSTICS_BODY=255,THD_DIAGNOSTICS=THD_HEADER+THD_DIAGNOSTICS_BODY,THD_LOG_HEAD=12,THD_LOG_TEXT=180,THD_TIME_BODY=20,THD_SNAPSHOT_BODY=102,THD_SNAPSHOT=THD_HEADER+THD_SNAPSHOT_BODY};
enum {THD_START=1,THD_STOP=2,THD_ANSWER=0x80,THD_RESULTS=0x81,THD_STATUS=0x82,THD_VALUES=0x83,THD_DETAILS=0x84,THD_LOGS=0x85,THD_TIMES=0x86,THD_SENSORS=0x87};   /* THD_ANSWER: this bit is set in every type the glasses send */
enum {THD_BUSY=-2};   /* the result of a START while the glasses still end the session before */
enum {THD_MODE_NONE=0,THD_MODE_COMPASS=1,THD_MODE_GYRO=2,THD_MODE_LAST=THD_MODE_GYRO,THD_MODE_UNKNOWN=0xff};
/* A code that isn't here is shown as its number. */
enum {THD_REASON_NONE=0,THD_REASON_COMPASS=2,THD_REASON_MOTION=3,THD_REASON_CALIBRATION=4,THD_REASON_WEAK=5,THD_REASON_DISTURBED=6};
/* COMPASS: no fresh compass reading. MOTION: the acceleration is more than 1.5 m/s2 off gravity. CALIBRATION: no calibration, or the field
 * doesn't fit the one in use. WEAK: the field along the ground is under 2 uT. DISTURBED: the compass
 * disagrees with the gyro, or the field jumped. After a jump stock throws the calibration and its cells away and keeps this reason until
 * it accepts a new one, or until the field fits the one before again. Without a direction it is always the jump, with none before: only
 * looking around ends it, not moving away. */
enum {THD_SENSOR_ST=1,THD_SENSOR_TDK=2};
enum {THD_CELLS=24+19,THD_STAGES=3};
/* NONE: no try since the glasses started or last started over. A refusal that made them start over leaves NONE behind.
 * TRIED, CONFIRMED and UNCONFIRMED (a stored calibration, checked against the field) are set on the way: stock overwrites or clears them in the
 * same step, so they are not expected here. */
enum {THD_TRY_NONE=0,THD_TRY_TRIED=1,THD_TRY_ACCEPTED=2,THD_TRY_UNSOLVED=3,THD_TRY_REFUSED=4,THD_TRY_CONFIRMED=5,THD_TRY_UNCONFIRMED=6};
/* UNSOLVED: no offset came out. NARROW: the readings are too alike to determine one. MISFIT: they don't fit one offset, the residual is over
 * 3.5 uT. FIELD: the offset is over 300 uT, or the field without it is too strong, too weak or too uneven. */
enum {THD_CAUSE_NONE=0,THD_CAUSE_ACCEPTED=1,THD_CAUSE_UNSOLVED=2,THD_CAUSE_NARROW=3,THD_CAUSE_MISFIT=4,THD_CAUSE_FIELD=5};
/* TURN: the gyro's zero or the head's position isn't known. MISSING: no fresh reading. RANGE: outside 2 to 500 uT. JUMP: over 5 uT from the one
 * before. CORRECTED: over 500 uT with the offset off. ROW: not yet five good ones in a row. UNEVEN: over 5 % off the running average. OUTSIDE:
 * the field left the range of the calibration in use by too much. */
enum {THD_READING_TAKEN=1,THD_READING_TURN=2,THD_READING_MISSING=3,THD_READING_RANGE=4,THD_READING_JUMP=6,THD_READING_CORRECTED=7,THD_READING_ROW=8,THD_READING_UNEVEN=9,THD_READING_OUTSIDE=10,THD_READINGS=10};
typedef struct {uint32_t session,counter,request;uint8_t type;} THDCommand;
/* valid: the glasses call the value valid and every field is in its range. heading counts only then. confidence is -1 and mode is
 * THD_MODE_UNKNOWN when the field itself is not usable; so are quality (-1), yaw, pitch and roll (NaN), which don't decide valid. calibrated,
 * sensor and reason are the bytes as they came. */
typedef struct {uint32_t session,counter;uint64_t time;float heading,confidence,yaw,pitch,roll,quality;uint16_t cells;uint8_t mode,calibrated,sensor,reason;bool valid;} THDValue;
typedef struct {int16_t result;uint8_t type,state;bool active;} THDResult;
/* The numbers as they came, but turn and tilt are NaN when they are no angle from 0 to 360. count[n-1] belongs to THD_READING_* n. */
typedef struct {uint64_t time;float offset[3],quality,turn,tilt,strength,residual,determined,weakest,strongest;uint32_t count[THD_READINGS];uint16_t turn_cells,tilt_cells,row;
 uint8_t ready,refusals,stage,next,tried,result,cause,reading;bool still,jumped;} THDDiagnostics;   /* still: the gyro's zero is known */
/* The numbers as they came. counted: this sample brought a new compass reading and corrected holds it. compass is NaN when that reading gave no
 * direction, and heading is NaN when the glasses gave none (mode 0). */
typedef struct {uint64_t time,compass_time;float acceleration[3],rate[3],rate_corrected[3],field[3],corrected[3],compass,heading,step,swing,confidence;uint16_t age;uint8_t mode,sensor;bool fresh,counted;} THDSnapshot;
typedef struct {uint64_t time;uint8_t level;bool cut;char text[THD_LOG_TEXT+1];} THDLog;
/* The command's THD_COMMAND bytes. 0, with nothing written, for another type or session 0. */
size_t thd_command(uint8_t out[THD_COMMAND],const THDCommand *command);
/* Exactly a START or a STOP as thd_command writes it. */
bool thd_command_decode(const uint8_t *p,size_t n,THDCommand *command);
/* Any whole message of the glasses on this channel; session is the one it names. */
bool thd_frame(const uint8_t *p,size_t n,uint32_t *session);
/* A value of this session (never 0). A message with a wrong length, type or session is refused; one with a number that is not
 * finite or out of range is taken, but its valid is false. */
bool thd_value_decode(const uint8_t *p,size_t n,uint32_t session,THDValue *value);
/* The result of the command with this number in this session (never 0). Everything else is refused, also bytes the glasses never
 * write: another command type, an active that is neither 0 nor 1, a rest that is not zero. */
bool thd_result_decode(const uint8_t *p,size_t n,uint32_t session,uint32_t request,THDResult *result);
/* DIAGNOSTICS, a SENSOR_SNAPSHOT and a LOG of this session (never 0). A wrong length, type or session is refused. The text of a LOG ends at its
 * first zero byte, loses the line ends after it, and any other byte that isn't printable ASCII becomes '?'. */
bool thd_diagnostics_decode(const uint8_t *p,size_t n,uint32_t session,THDDiagnostics *out);
bool thd_snapshot_decode(const uint8_t *p,size_t n,uint32_t session,THDSnapshot *out);
bool thd_log_decode(const uint8_t *p,size_t n,uint32_t session,THDLog *out);
/* How far the head must have moved, more than so many degrees each way, before the glasses try this stage; they try at most every 5 seconds, and
 * need 3 filled cells of turn and 2 of tilt. False for a number that is no stage. */
bool thd_stage_range(uint8_t stage,unsigned *turn,unsigned *tilt);
/* The glasses say that they tried a calibration and didn't take it. */
bool thd_try_refused(const THDDiagnostics *diagnostics);
/* A message of this channel that is whole: a START or a STOP, or one of the seven types of the glasses with exactly the length that type has. The
 * wire log keeps only these in full. */
bool thd_known(const uint8_t *p,size_t n);
/* A START was refused with this and nothing runs for it, so it needs no STOP. False for every result that doesn't show that. */
bool thd_refused_idle(const THDResult *result);
/* a minus b, the short way round: above -180, up to 180. */
double thd_difference(double a,double b);
#endif
