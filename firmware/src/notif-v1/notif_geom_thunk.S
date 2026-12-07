/* TMG23: the targets of the card align step's two retargeted calls (notif_geom.c says why). In the card's align step
   r4 holds the page from its third instruction on (mov r4,r0) and is not written again; after each of the
   two calls the step reloads r0 from [r4,#0x48] and sets r1 to r3 before reading them (tests/notif_geom_image_test.py
   pins the step's bytes).
   - notif_card_geometry_thunk ('Call site notif_geometry', the layout pass on the card): r1 = the page, then a tail call
     of notif_card_geometry (card, page), which makes the stock call itself; it returns to the align step.
   - notif_card_lift_thunk ('Call site notif_lift', lv_obj_align (card, TOP_MID, 0, 8)): keeps r0 to r2 and lr, asks
     notif_card_lift_y (page, y) for the y, puts it in r3, restores r0 to r2 and lr and branches to the stock call, which
     returns to the align step. 16 bytes are pushed, so the stack stays 8-byte aligned at both calls. */
.syntax unified
.cpu cortex-m33
.thumb
.section .text.notif_card_geometry_thunk,"ax",%progbits
.balign 2
.global notif_card_geometry_thunk
.type notif_card_geometry_thunk,%function
.thumb_func
notif_card_geometry_thunk:
mov r1, r4
b.w notif_card_geometry
.size notif_card_geometry_thunk, .-notif_card_geometry_thunk

.section .text.notif_card_lift_thunk,"ax",%progbits
.balign 2
.global notif_card_lift_thunk
.type notif_card_lift_thunk,%function
.thumb_func
notif_card_lift_thunk:
push {r0, r1, r2, lr}
mov r0, r4
mov r1, r3
bl notif_card_lift_y
mov r3, r0
pop.w {r0, r1, r2, lr}
b.w tio_lv_obj_align_card
.size notif_card_lift_thunk, .-notif_card_lift_thunk
