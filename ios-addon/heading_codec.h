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
 * The glasses answer with other types too (0x81, 0x82 and more). Nothing here reads them; thd_frame only recognises them. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
enum {THD_BUSINESS=0x58,THD_HEADER=16,THD_COMMAND_BODY=12,THD_COMMAND=THD_HEADER+THD_COMMAND_BODY,THD_VALUE_BODY=39,THD_VALUE=THD_HEADER+THD_VALUE_BODY};
enum {THD_START=1,THD_STOP=2,THD_ANSWER=0x80,THD_VALUES=0x83};   /* THD_ANSWER: this bit is set in every type the glasses send */
enum {THD_MODE_NONE=0,THD_MODE_COMPASS=1,THD_MODE_GYRO=2,THD_MODE_LAST=THD_MODE_GYRO,THD_MODE_UNKNOWN=0xff};
typedef struct {uint32_t session,counter,request;uint8_t type;} THDCommand;
/* valid: the glasses call the value valid and every field is in its range. heading counts only then. confidence is -1 and mode is
 * THD_MODE_UNKNOWN when the field itself is not usable. */
typedef struct {uint32_t session,counter;float heading,confidence;uint8_t mode;bool valid;} THDValue;
/* The command's THD_COMMAND bytes. 0, with nothing written, for another type or session 0. */
size_t thd_command(uint8_t out[THD_COMMAND],const THDCommand *command);
/* Exactly a START or a STOP as thd_command writes it. */
bool thd_command_decode(const uint8_t *p,size_t n,THDCommand *command);
/* Any whole message of the glasses on this channel; session is the one it names. */
bool thd_frame(const uint8_t *p,size_t n,uint32_t *session);
/* A value of this session (never 0). A message with a wrong length, type or session is refused; one with a number that is not
 * finite or out of range is taken, but its valid is false. */
bool thd_value_decode(const uint8_t *p,size_t n,uint32_t session,THDValue *value);
/* a minus b, the short way round: above -180, up to 180. */
double thd_difference(double a,double b);
#endif
