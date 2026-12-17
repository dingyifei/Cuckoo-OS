.syntax unified
.cpu cortex-m33
.thumb
.section .text.trampolines,"ax",%progbits
@ Stock 1.0.7.22 menu entries (steps 4b and 4c): the prologues of show, hide, destroy and event, and the label_key
@ and knob entries. Their edits and resume rows are 1.0.7.22 newOnly rows (S4); the carousel entries are retired.
.balign 2
.global stock_show
.type stock_show,%function
.thumb_func
stock_show:
.byte 0x98,0xb5,0x43,0x6b
b.w resume_show
.balign 2
.global stock_hide
.type stock_hide,%function
.thumb_func
stock_hide:
.byte 0x98,0xb5,0x4,0x46
b.w resume_hide
.balign 2
.global stock_destroy
.type stock_destroy,%function
.thumb_func
stock_destroy:
.byte 0x2d,0xe9,0xf0,0x41
b.w resume_destroy
.balign 2
.global stock_event
.type stock_event,%function
.thumb_func
stock_event:
.byte 0x2d,0xe9,0xf0,0x47
b.w resume_event
.balign 2
.global stock_label_key
.type stock_label_key,%function
.thumb_func
stock_label_key:
.byte 0xb0,0xb5,0xd,0x1e
b.w resume_label_key
.balign 2
.global stock_knob
.type stock_knob,%function
.thumb_func
stock_knob:
.byte 0xb0,0xb5,0x4b,0x6d
b.w resume_knob
.balign 2
.global stock_message
.type stock_message,%function
.thumb_func
stock_message:
.byte 0xb0,0xb5,0xc,0x46
b.w resume_message
.balign 2
.global stock_dc_text
.type stock_dc_text,%function
.thumb_func
stock_dc_text:
.byte 0xf0,0xb5,0xc3,0xb0
b.w resume_dc_text
.balign 2
.global stock_vm_event
.type stock_vm_event,%function
.thumb_func
stock_vm_event:
.byte 0xf0,0xb5,0x85,0xb0
b.w resume_vm_event
.balign 2
.global stock_can_wakeup
.type stock_can_wakeup,%function
.thumb_func
stock_can_wakeup:
.byte 0x2d,0xe9,0xf0,0x41
b.w resume_can_wakeup
.balign 2
.global stock_open_remote_audio
.type stock_open_remote_audio,%function
.thumb_func
stock_open_remote_audio:
.byte 0x2d,0xe9,0xf0,0x47
b.w resume_open_remote_audio
.balign 2
.global stock_open_recorder
.type stock_open_recorder,%function
.thumb_func
stock_open_recorder:
.byte 0xf0,0xb5,0x83,0xb0
b.w resume_open_recorder
.balign 2
.global stock_screen_state
.type stock_screen_state,%function
.thumb_func
stock_screen_state:
.byte 0x2d,0xe9,0xf0,0x41
b.w resume_screen_state
.balign 2
.global stock_factory_reset
.type stock_factory_reset,%function
.thumb_func
stock_factory_reset:
.byte 0xb0,0xb5,0x82,0xb0
b.w resume_factory_reset
.balign 2
.global stock_key_read
.type stock_key_read,%function
.thumb_func
stock_key_read:
.byte 0x0,0x23,0x90,0xb5
b.w resume_key_read
.balign 2
.global stock_wheel_read
.type stock_wheel_read,%function
.thumb_func
stock_wheel_read:
.byte 0x2d,0xe9,0xf0,0x4f
b.w resume_wheel_read
.balign 2
.global stock_neck_rx
.type stock_neck_rx,%function
.thumb_func
stock_neck_rx:
.byte 0xb0,0xb5,0x90,0xb0
b.w resume_neck_rx
.balign 2
.global stock_keepalive
.type stock_keepalive,%function
.thumb_func
stock_keepalive:
.byte 0xf0,0xb5,0x83,0xb0
b.w resume_keepalive
@ Stock 1.0.7.22 Live Rewind: the RecallController trigger's prologue (push.w {r4-r10,lr}); a 1.0.7.22 newOnly row.
.balign 2
.global stock_recall_trigger
.type stock_recall_trigger,%function
.thumb_func
stock_recall_trigger:
.byte 0x2d,0xe9,0xf0,0x47
b.w resume_recall_trigger

.balign 2
.global stream_register_shim
.type stream_register_shim,%function
.thumb_func
stream_register_shim:
 push {r0,lr}
 bl lock_boot_early   /* PIN lock: start before the launcher's first content frame (docs/lock-design.md §7 boot) */
 pop.w {r0,lr}
 movs r4,#0
 ldr r0,=0x19610370
 ldr r3,=tio_hook_file
 str r3,[r0,#TIO_STOCK_FILE_CB_RECEIVE]
 ldr r3,=0x105dfd79
 str r3,[r0]
 bx lr
.ltorg
@ Stock 1.0.7.22 records hook (step 4c, RC5): both builder call sites pass the out vector in r0 and hold the menu in r4.
.balign 2
.global m8_records_shim
.type m8_records_shim,%function
.thumb_func
m8_records_shim:
mov r1,r4
b.w m8_hook_records
@ The records call site of stock's rebuild only. Stock empties the list's root right after it, and a module page is a child
@ of that root, so the question "may it run now?" is asked here, before stock has changed anything. No: this leaves stock's
@ rebuild for it, straight to its caller, with the end of stock's own function: its 16 bytes of locals dropped and its
@ push {r4,r5,r7,lr} undone (its whole prologue is pinned as this site's context before, build-inputs.json newOnly;
@ stock_abi_test.py holds the two together). Neither of its two callers uses a result, a flag or r0-r3 after it. The out
@ vector is still unwritten there, so nothing needs freeing. Yes: the records hook, as at the build.
.balign 2
.global m8_rebuild_shim
.type m8_rebuild_shim,%function
.thumb_func
m8_rebuild_shim:
push {r0,lr}
mov r0,r4
bl m8_hook_rebuild_held
cmp r0,#0
pop {r0,lr}
bne 1f
mov r1,r4
b.w m8_hook_records
1:
add sp,#16
pop {r4,r5,r7,pc}

@ PIN lock gates (TMG13). Each stock entry above jumps here (build-inputs.json, Entry trampoline <name>). The gate saves
@ r0-r3 (the stock arguments) and r4 (eight-byte stack alignment) with lr, so stack arguments stay where stock expects
@ them; asks lock-v1 whether to refuse; restores; then either returns the refusal value or runs the stock prologue
@ (stock_<name>) and resumes in stock. POP does not change the flags, so the test survives the restore.
@ can_wakeup: AssistantService::canWakeup(this, notify), bool; 0 = refuse (every caller stops, nothing retried).
@ open_remote_audio: AudioAdapter::openRemoteAudioStream(), bool; 0 = refuse (the stock conflict result).
@ open_recorder: AudioAdapter::openRecorder(), no result its one caller reads (it reloads r0 right after the call);
@   a refusal returns 0 and leaves the recorder-open byte clear, so the audio block callback sends nothing.
@ screen_state: screen_state_update(new_state, source), result ignored by every caller; it runs with the screen
@   controller mutex held, so lock_refuse_screen may only read lock state, never call a screen or nav function.
@ factory_reset: the factory-reset worker, an LVGL timer callback (lv_timer_t *). SysStateMonitor's
@   handleResetFactoryResult creates its timer (1 s) only when the ERPC reset reports success, so it runs after every
@   refusal check (doFactoryReset's battery check, the ERPC result). lock_on_factory_reset runs first, then stock
@   continues unconditionally.
.balign 2
.global lock_hook_can_wakeup
.type lock_hook_can_wakeup,%function
.thumb_func
lock_hook_can_wakeup:
 push {r0-r4,lr}
 bl lock_refuse_can_wakeup
 cmp r0,#0
 pop {r0-r4,lr}
 bne 1f
 b.w stock_can_wakeup
1:
 movs r0,#0
 bx lr
.balign 2
.global lock_hook_open_remote_audio
.type lock_hook_open_remote_audio,%function
.thumb_func
lock_hook_open_remote_audio:
 push {r0-r4,lr}
 bl lock_refuse_open_remote_audio
 cmp r0,#0
 pop {r0-r4,lr}
 bne 1f
 b.w stock_open_remote_audio
1:
 movs r0,#0
 bx lr
.balign 2
.global lock_hook_open_recorder
.type lock_hook_open_recorder,%function
.thumb_func
lock_hook_open_recorder:
 push {r0-r4,lr}
 bl lock_refuse_open_recorder
 cmp r0,#0
 pop {r0-r4,lr}
 bne 1f
 b.w stock_open_recorder
1:
 movs r0,#0
 bx lr
@ recall_trigger (1.0.7.22 only): RecallController's trigger (this), bool. Its one caller, the screen-off crown wake
@ with Live Rewind chosen (handleRawWheelWakeEvent), returns the value and the wake path above it ignores it. The
@ trigger alone opens a Live Rewind round (the round flag the 0x1d receive path tests), starts the audio upload to the
@ phone and launches the Recall page. A refusal returns 1, stock's own value when a round is already running, so nothing
@ starts, nothing is shown and nothing is sent. The gate is lock_refuse_can_wakeup's (locked; unlocked with the idle or
@ fold time passed, which also asks the tick to lock; no lock state in the first minute).
.balign 2
.global lock_hook_recall_trigger
.type lock_hook_recall_trigger,%function
.thumb_func
lock_hook_recall_trigger:
 push {r0-r4,lr}
 bl lock_refuse_recall
 cmp r0,#0
 pop {r0-r4,lr}
 bne 1f
 b.w stock_recall_trigger
1:
 movs r0,#1
 bx lr
@ rec_load (1.0.7.22 only): the BL of RecorderService::init to the recordings list load (no argument; init tests r0).
@ At the call init holds the service in r4, so r4 goes to rec_load as its argument; the tail call returns to init.
.balign 2
.global rec_hook_load
.type rec_hook_load,%function
.thumb_func
rec_hook_load:
 mov r0,r4
 b.w rec_load
.balign 2
.global lock_hook_screen_state
.type lock_hook_screen_state,%function
.thumb_func
lock_hook_screen_state:
 push {r0-r4,lr}
 bl lock_refuse_screen
 cmp r0,#0
 pop {r0-r4,lr}
 bne 1f
 b.w stock_screen_state
1:
 bx lr
.balign 2
.global lock_hook_factory_reset
.type lock_hook_factory_reset,%function
.thumb_func
lock_hook_factory_reset:
 push {r0-r4,lr}
 bl lock_on_factory_reset
 pop {r0-r4,lr}
 b.w stock_factory_reset

@ The tuner's microphone (src/tuner-v1/tuner_stock.h; docs/tuner-design.md, "The microphone"), stock 1.0.7.22 only. Two call
@ sites of stock's "algo record" session; with any other session than the tuner's both run the stock call as it came.
@ mode: stock reads the microphone mode in force (Call site algo_mode), to put it back at the end, when the focus thread starts a
@   session. r4 is the recorder's format text, and r8 the address of the session's mode byte; stock reads both only after this
@   call. The tuner's session: our text, and mode 9, which makes stock choose the plain left microphone. All the rest is stock's:
@   it sets the mode from that byte, and at the end it puts the earlier one back while the mode in force is still that byte's.
@ reader: the first call in the loop of stock's reader thread (Call site algo_reader, "is it stopping?"). Stock has waited there for its
@   "started" signal and holds the recorder in r9, the session number in r6 and its frame in r7. The tuner's session: the
@   thread reads for the tuner until that ends, then goes to stock's own end of the loop (stock_algo_reader_end) with the result in r4, as
@   stock's loop does: it stores the result, and after an error tells the focus thread. That code loads the other registers
@   again, but for r6, r7 and r8 (0: no packets), which the call keeps.
.balign 2
.global tuner_mode_shim
.type tuner_mode_shim,%function
.thumb_func
tuner_mode_shim:
 push {r3,lr}
 mov r0,r8
 bl tuner_options           @ sets the byte, for a session of the tuner's only
 cbz r0,1f
 mov r4,r0
1:
 pop.w {r3,lr}
 b.w stock_algo_get_mode
.balign 2
.global tuner_reader_shim
.type tuner_reader_shim,%function
.thumb_func
tuner_reader_shim:
 push {r4,lr}
 mov r0,r9
 bl tuner_reader
 cmp r0,#1                  @ TU_NOT_OURS
 beq 1f
 mov r4,r0
 add sp,#8
 b.w stock_algo_reader_end
1:
 pop.w {r4,lr}
 b.w stock_algo_stopped

@ The neck-monitor RPMsg endpoint callback (stock gap_10662b64, rpmsg ept cb (ept, data, len, src, priv), run in the
@ RPMsg receive path of the Bluetooth-core link: no lock, no wait here). A "motion seen" message from the Bluetooth
@ core's motion hook (type 0x0002, payload length 12, lock-v1/lock_motion_wire.h) is counted by lock_motion_rx (a
@ few loads and one store, lock-v1/lock_native.c) and consumed (0, as stock returns for a handled type). Anything
@ else goes to stock with r0-r3, lr and the stack argument untouched. Only r12 is used before the decision.
.balign 2
.global lock_hook_neck_rx
.type lock_hook_neck_rx,%function
.thumb_func
lock_hook_neck_rx:
 cbz r1, 1f
 cmp r2, #20                @ 8-byte envelope header + 12-byte payload received
 blo 1f
 ldrh r12, [r1, #TIO_STOCK_NECK_MSG_TYPE]
 cmp r12, #2                @ TIO_MOTION_SEEN_TYPE, the whole u16
 bne 1f
 ldr r12, [r1, #TIO_STOCK_NECK_MSG_LEN]
 cmp r12, #12               @ TIO_MOTION_SEEN_LEN
 bne 1f
 push {r4, lr}
 bl lock_motion_rx
 movs r0, #0
 pop {r4, pc}
1:
 b.w stock_neck_rx

@ Charge hold (TMG19, docs/battery-design.md §7). The MAX17335 keep-alive (Entry trampoline keepalive, int f(record): Status :=
@ 0xffdf under the record mutex and a write-protect unlock/lock) jumps here. Its one caller is the gauge work-queue
@ worker, every 500 ms per chip while a charge source is present. battery_hold_skip (battery-v1/battery_native.c) takes
@ no lock and no wait. While the TMG20 charge limit is off it calls only the record getters and the tick; while it is
@ armed it also reads Config2, RepSOC and VCell through the read primitive every 5 s per chip (30 s after a failed
@ read) and asks for the charger type. It never writes to a chip. Nonzero means
@ hold: return 0 without calling stock, which the worker takes as a successful feed (it only logs a negative result).
@ Zero, or any doubt inside battery_hold_skip, runs the stock prologue and resumes in stock with r0 (the record) and lr
@ untouched. r0-r4 and lr are saved (r4 keeps the stack eight-byte aligned); POP does not change the flags.
.balign 2
.global hold_hook_keepalive
.type hold_hook_keepalive,%function
.thumb_func
hold_hook_keepalive:
 push {r0-r4,lr}
 bl battery_hold_skip
 cmp r0,#0
 pop {r0-r4,lr}
 bne 1f
 b.w stock_keepalive
1:
 movs r0,#0
 bx lr

@ Backup refresh (src/recovery-v1/hooks.h), stock 1.0.7.22 only: the validation confirm's one call ('Call site br_confirm').
@ Its caller read the boot record's state into r5 just before (the PEND and ADOP compares) and keeps it there across the
@ call; the confirm takes no argument. The shim hands r5 to br_hook_confirm as its argument and tail-calls it, so lr is
@ the caller's and the confirm's result comes back unchanged. r5 is not written.
.balign 2
.global br_confirm_shim
.type br_confirm_shim,%function
.thumb_func
br_confirm_shim:
 mov r0,r5
 b.w br_hook_confirm

@ Board (src/board-emu-v2). Stolen prologues of the BoardView key handler and applyDashboardUpdate; neither is PC-relative.
@ TMG23: BoardView::show is no longer entered through a trampoline: its one BL caller is retargeted ('Call site board_show')
@ and the hook calls the stock entry (link.ld stock_board_show), because the 1.0.5.12 rebase cannot carry show + 4. The
@ constructor is called the same way (link.ld stock_board_ctor). So only event and apply are trampolines here. build.py
@ checks each against the stock bytes and the b.w against the site + 4.
@ It stays at the end of the file, behind this comment: tests/battery_readonly_test.py reads the keep-alive blocks up to
@ the next .balign or comment line, so nothing may follow them directly.
#if TIO_BOARD
.balign 2
.global stock_board_event
.type stock_board_event,%function
.thumb_func
stock_board_event:
.byte 0xf8,0xb5,0x4,0x46
b.w resume_board_event
.balign 2
.global stock_board_apply
.type stock_board_apply,%function
.thumb_func
stock_board_apply:
.byte 0x2d,0xe9,0xf0,0x4f
b.w resume_board_apply
#endif
