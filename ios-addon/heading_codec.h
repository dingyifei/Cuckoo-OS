#ifndef TIO_HEADING_CODEC_H
#define TIO_HEADING_CODEC_H
/* Stock's own heading channel on the glasses: business 0x58 of RayNeo's link (stock 1.0.7.22, AP 0x109ba720 and 0x109ba0ac).
 * The phone sends START or STOP; while a session runs the glasses send every heading value back.
 *
 * Every message, little-endian: 0 "NV" | 2 version 1 | 3 type | 4 session (u32) | 8 counter (u32) | 12 length of what follows the
 * header (u16) | 14 zero (u16).
 *   START (1) and STOP (2): 12 bytes, a request number (u32) and eight zeros.
 *   A value (0x83): 39 bytes. At 0x08 the heading (f32, degrees clockwise from magnetic north, 0 to below 360), at 0x1e valid
 *   (0 or 1), at 0x22 the confidence (f32, 0 to 1), at 0x26 the mode (THD_MODE_*). The other fields are not read.
 *   The result of a command (0x81; 0x109ba300 and 0x109ba00c): 12 bytes, the command's request number (u32), the result (s16, 0:
 *   taken), the command's type (u8), the session's state (u8: 0 none, 1 starting, 2 running, 3 stopping), active (u8, 0 or 1: the
 *   sensors run) and three zeros.
 * The glasses answer with other types too (0x82 and more). Nothing here reads them; thd_frame only recognises them.
 *
 * A START's results: -2, the glasses are still ending the session before, whose STOP they have; -5, no memory or no thread; -1, -3
 * and -4 from the Bluetooth processor, which has closed the sensors again; -100, the command did not reach it; -101, it gave no
 * answer in 3 seconds and may still start. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
enum {THD_BUSINESS=0x58,THD_HEADER=16,THD_COMMAND_BODY=12,THD_COMMAND=THD_HEADER+THD_COMMAND_BODY,THD_VALUE_BODY=39,THD_VALUE=THD_HEADER+THD_VALUE_BODY,THD_RESULT_BODY=12,THD_RESULT=THD_HEADER+THD_RESULT_BODY};
enum {THD_START=1,THD_STOP=2,THD_ANSWER=0x80,THD_RESULTS=0x81,THD_VALUES=0x83};   /* THD_ANSWER: this bit is set in every type the glasses send */
enum {THD_BUSY=-2};   /* the result of a START while the glasses still end the session before */
enum {THD_MODE_NONE=0,THD_MODE_COMPASS=1,THD_MODE_GYRO=2,THD_MODE_LAST=THD_MODE_GYRO,THD_MODE_UNKNOWN=0xff};
typedef struct {uint32_t session,counter,request;uint8_t type;} THDCommand;
/* valid: the glasses call the value valid and every field is in its range. heading counts only then. confidence is -1 and mode is
 * THD_MODE_UNKNOWN when the field itself is not usable. */
typedef struct {uint32_t session,counter;float heading,confidence;uint8_t mode;bool valid;} THDValue;
typedef struct {int16_t result;uint8_t type,state;bool active;} THDResult;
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
/* A START was refused with this and nothing runs for it, so it needs no STOP. False for every result that doesn't show that. */
bool thd_refused_idle(const THDResult *result);
/* a minus b, the short way round: above -180, up to 180. */
double thd_difference(double a,double b);
#endif
