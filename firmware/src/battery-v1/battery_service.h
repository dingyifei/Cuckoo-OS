#ifndef TIO_BATTERY_SERVICE_H
#define TIO_BATTERY_SERVICE_H
/* Answers one TBQ: READ_PAGE command. No stock calls: the caller passes the gate result and a read function.
 * Reads only, and only the registers in tba_regs, in table order. The page ends at the first read that fails (any
 * nonzero return): the result stays OK, the words before it are valid, it and every later word are 0 with the valid bit
 * clear and are not attempted, so a stuck bus costs one timeout per page. Nothing is kept between calls: every value
 * in a reply was read for that reply, or it is 0 with its valid bit clear. */
#include "battery_codec.h"
/* Reads one register of chip 0 (left) or 1 (right) into *out. 0: read; negative: no value (out is not used). */
typedef int (*TBARead)(void *ctx,unsigned chip,uint16_t reg,uint16_t *out);
void tba_service(const TBQCommand *q,bool allowed,TBARead read,void *ctx,TBAReply *r);
#endif
