#ifndef TIO_RECOVERY_FAULT_H
#define TIO_RECOVERY_FAULT_H
/* EMU ONLY (fault.c): stands for the block's file write. */
int br_fault_write(void *ctx,int fd,const void *src,unsigned bytes);
#endif
