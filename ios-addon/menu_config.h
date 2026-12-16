#ifndef TURBO_MENU_CONFIG_H
#define TURBO_MENU_CONFIG_H
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
enum { TML_QUERY=0,TML_SET=1,TML_OK=0,TML_BLOCKED=1,TML_SESSION=2,TML_STORAGE=3,TML_UNAVAILABLE=4 };
/* Layout record values: 1 is the TMG8 carousel, 2 and 3 are the grid row counts.
 *
 * Wire byte 7 of a TMG2 command is the peer byte: the newest glasses generation the phone has seen (from the caps bits of the glasses'
 * own status) and speaks for. It is 0 on every query and on every command meant for TMG7 or older glasses, which require exactly that.
 *   TML_PEER_TMG8  the phone has seen TD_CAP_MENU_CAROUSEL. Written only on a carousel SET (value 1).
 *   TML_PEER_TMG9  the phone has seen TD_CAP_KNOB_DETENT. TMG9 is a superset of TMG8: it is accepted wherever TMG8 is (the carousel) and also
 *                  on a grid SET (values 2 and 3), so a TMG9 peer can set any layout and carry D in the same command.
 * Wire bytes 24..27 (the spare u32) are the knob detent D, 300..600 raw counts in steps of 50. They are 0 on every query and on every
 * command whose peer byte is not TML_PEER_TMG9. In a TMG9 SET, D = 0 means "leave the stored D unchanged" (a layout change from a TMG9 phone
 * that does not touch the knob step must not reset it), and a non-zero D must be in range and a multiple of 50. A command that breaks any of
 * this is refused by tml_decode and again by tml_accept (TML_BLOCKED, session token dropped). TMG8 glasses reject byte 7 = 2 and a non-zero
 * u32 at 24 outright, so a phone must never send either to a peer that did not report TD_CAP_KNOB_DETENT.
 *   TML_PEER_FAST  the phone has seen TD_CAP_KNOB_FAST. It is accepted on a query and on every SET. The u32 at 24 then holds D in its low
 *                  half and the fast-turn setting in its high half (knob_fast.h): 0 "leave it unchanged", else 1 + the level (1 off, 2 normal,
 *                  3 strong). A query carries neither. The reply to such a command carries the stored setting in byte 27 in the same form;
 *                  byte 27 is 0 in the reply to every older peer byte, as older phones require.
 *   TML_PEER_TEXT  the phone has seen TD_CAP_TEXT_SIZE. Glasses with the text size have the fast turns too, so it is accepted wherever
 *                  TML_PEER_FAST is and carries the same: D in bytes 24 and 25, the fast-turn setting in byte 26. Byte 27 is the text size: 0
 *                  "leave it unchanged", else 1 + the size. A query carries none of them. The reply to such a command, and only to such a
 *                  command, carries the stored size, as 1 + the size, in bits 4 and 5 of byte 27, next to the fast-turn setting in its low bits.
 *
 * Storage (TMC2, the 20-byte record in the two-bank file): byte 6 holds D/50 (6..12), 0 meaning the default 400. A record is written with
 * byte 6 = 0 whenever D is the default, which keeps it readable by TMG7 and TMG8 (they require byte 6 = 0 and ignore the record otherwise).
 * Byte 7 holds the fast-turn setting in its low bits and the text size in bits 4 and 5 in the same way: 0 is the default, else 1 + the level or
 * the size. Firmware before TD_CAP_KNOB_FAST requires byte 7 = 0, so after going back to it only a record with both defaults is read. */
enum { TML_CAROUSEL=1,TML_PEER_TMG8=1,TML_PEER_TMG9=2,TML_PEER_FAST=3,TML_PEER_TEXT=4 };
enum { TML_FAST_OFF=0,TML_FAST_NORMAL=1,TML_FAST_STRONG=2,TML_FAST_LEVELS=3,TML_FAST_DEFAULT=TML_FAST_NORMAL };   /* the levels of common-v1/knob_fast.h (TKF_*), which the phone does not have */
/* The text size of RayNeo's pages (font-v1/font_test.h tft_text_size). TML_TEXT_DEFAULT is the size of glasses that were never told one: the one
 * place that decides what an update shows. */
#ifndef TML_TEXT_DEFAULT
#define TML_TEXT_DEFAULT TML_TEXT_MEDIUM
#endif
enum { TML_TEXT_SMALL=0,TML_TEXT_MEDIUM=1,TML_TEXT_SIZES=2,TML_TEXT_SHIFT=4 };
enum { TML_DETENT_MIN=300,TML_DETENT_MAX=600,TML_DETENT_STEP=50,TML_DETENT_DEFAULT=400 };
typedef struct {uint32_t request,token,generation,client,detent;uint8_t op,rows,caps,fast,text;} TMLCommand; /* detent: D, or 0 = unchanged / absent; fast: 1 + the level, text: 1 + the size, or 0 = unchanged / absent */
typedef struct {uint32_t generation;unsigned rows,bank;bool readable;unsigned detent;uint8_t fast,text;} TMLStored; /* detent: the live D; fast: 1 + the level; text: 1 + the size; 0 reads as the default in each */
typedef struct {uint32_t token,client,issued;TMLStored stored;} TMLState;
typedef struct {void *ctx;int (*read)(void *,unsigned,uint8_t *,size_t);bool (*write)(void *,unsigned,const uint8_t *,size_t);} TMLIO;
uint32_t tml_crc(const uint8_t *,size_t);
bool tml_decode(const uint8_t *,size_t,TMLCommand *);
void tml_encode(uint8_t *,const TMLCommand *);
size_t tml_carrier(uint8_t *,const uint8_t *,bool);
bool tml_uncarrier(const uint8_t *,size_t,uint8_t *,bool);
TMLStored tml_load(const TMLIO *);
bool tml_detent_valid(unsigned);            /* 300..600 in steps of 50 */
unsigned tml_detent(const TMLStored *);      /* the live D: the stored value, or 400 when none is stored */
unsigned tml_fast(const TMLStored *);        /* the fast-turn level: the stored one, or the default when none is stored */
unsigned tml_text(const TMLStored *);        /* the text size: the stored one, or the default when none is stored */
bool tml_store(const TMLIO *,TMLStored *,unsigned rows,unsigned detent); /* detent 0: keep the current D; keeps the fast-turn level and the text size */
bool tml_store_knob(const TMLIO *,TMLStored *,unsigned rows,unsigned detent,unsigned fast); /* fast: 1 + the level, 0: keep the current one; keeps the text size */
bool tml_store_text(const TMLIO *,TMLStored *,unsigned rows,unsigned detent,unsigned text); /* text: 1 + the size, 0: keep the current one; keeps the fast-turn level */
unsigned tml_accept(TMLState *,const TMLCommand *,uint32_t,uint32_t,bool,const TMLIO *);
void tml_reply(uint8_t *,const TMLState *,const TMLCommand *,unsigned);
unsigned fm_menu_rows(void); /* the stored layout value: 1 carousel, 2 or 3 grid rows */
void fm_relayout(unsigned);
#endif
