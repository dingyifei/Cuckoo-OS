/* TMG23: the target of 'Call site notif_layout_font' (notif_card.c says why). The card layout calls the layout pass on
   its page root with r0 = the root and ignores the result; by then it holds its measuring font, the 20 px font, in r6,
   which it first reads after this call. The thunk makes the stock call with r0 to r3 as it got them, keeps its result,
   asks notif_card_font for the 24 px font and, when that is not NULL, puts it in r6 for the caller. It returns the stock
   result in r0. It saves r4 for its own use and lr; r5, r7 to r11 are preserved by both callees; the stack stays
   8-byte aligned at both calls. */
.syntax unified
.cpu cortex-m33
.thumb
.section .text.notif_card_layout_thunk,"ax",%progbits
.balign 2
.global notif_card_layout_thunk
.type notif_card_layout_thunk,%function
.thumb_func
notif_card_layout_thunk:
push {r4, lr}
bl tio_lv_obj_update_layout
mov r4, r0
bl notif_card_font
cbz r0, 1f
mov r6, r0
1:
mov r0, r4
pop {r4, pc}
.size notif_card_layout_thunk, .-notif_card_layout_thunk
