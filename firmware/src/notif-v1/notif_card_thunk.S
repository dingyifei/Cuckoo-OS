/* TMG23: the target of 'Call site notif_layout_font' (notif_card.c says why). The card layout calls the layout pass on
   its page root with r0 = the root and ignores the result; by then it holds its measuring font, the 20 px font, in r6,
   which it first reads after this call, and the page in r4 (mov r4,r0 in its third instruction, not written again on any
   path to the site; tests/notif_card_image_test.py pins the layout's bytes). The thunk makes the stock call with r0 to
   r3 as it got them, then calls notif_card_measure_font(page = r4, stock = r6) and puts its result in r6 for the caller:
   the font the layout measures with from here, which the four labels were given in the same call. r0 is dead on return
   (the caller reloads it from the page right after the site). It saves r4 (callee-saved, left unchanged) and lr; r5, r7 to
   r11 are preserved by both callees; the stack stays 8-byte aligned at both calls. */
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
mov r0, r4
mov r1, r6
bl notif_card_measure_font
mov r6, r0
pop {r4, pc}
.size notif_card_layout_thunk, .-notif_card_layout_thunk
