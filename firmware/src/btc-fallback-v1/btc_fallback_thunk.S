/* The target of 'Call site btc_load_failed' (btc_fallback.h says why). Stock's loader reaches the site only with an error, in
   r4; it returns r4 to its caller after posting its semaphore, and nothing else is left to do there. r6 points to the
   caller's buffer pointer and r7 to its word count (the loader's own two arguments, not written again before the site;
   tests/btc_image_test.py pins the loader's bytes). The thunk first makes the log call it replaces with r0 to r3 as they
   came, then gives the error to btcfb_load_failed and puts the result in r4: 0 when the embedded file took over, else the
   same error. r3 is pushed only to keep the stack 8-byte aligned; r5 to r11 are preserved by both callees. */
.syntax unified
.cpu cortex-m33
.thumb
.section .text.btc_load_failed_thunk,"ax",%progbits
.balign 2
.global btc_load_failed_thunk
.type btc_load_failed_thunk,%function
.thumb_func
btc_load_failed_thunk:
push {r3, lr}
bl btc_stock_trace
mov r0, r4
mov r1, r6
mov r2, r7
bl btcfb_load_failed
mov r4, r0
pop {r3, pc}
.size btc_load_failed_thunk, .-btc_load_failed_thunk
