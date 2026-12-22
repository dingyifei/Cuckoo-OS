# Glasses PIN lock — design

Written by manager, 2026-11-21. Sources: the owner's decisions (`DECISIONS.md`), Block B (`b/REPORT-B.md`, `b/logs/b3-b5-design.md`). Block A (`a/REPORT-A.md`) is folded in. Block C (`b/REPORT-C.md`) is folded in. Block D (`a/REPORT-D.md`) is folded in. Block E (the Bluetooth-image motion hook) is folded in. The owner approved building from this design on 2026-11-21 at 19:18. The investigation reports are private working notes outside the repo; the file names are kept so findings can be traced. This file is the master copy of the design; owner changes are recorded in the decisions log and folded in here.

Releases: firmware TMG13 on stock 1.0.6.11 (modified `nuttx_ap.bin`), phone build C22; firmware TMG14 (TMG13 plus the head-motion hook: modified `nuttx_ap.bin` and, for the first time, `nuttx_bth.bin`), phone build C23. Firmware TMG15 (TMG14 plus the device-feedback-2 fixes; `nuttx_bth.bin` unchanged from TMG14), phone build C24, which also learns the lock from a first QUERY while the glasses are locked. Firmware TMG16 (TMG15 with the design-system PIN screen of §3; `nuttx_bth.bin` unchanged), phone build C25. Firmware TMG17 (TMG16 plus the Do Not Disturb fix of §6 and §7, and the failure notice timeout of §3; `nuttx_bth.bin` unchanged), phone build C26. Every release since carries the lock. The current pair, C41 + TMG27, has it on stock 1.0.7.22, with the head-motion module moved to that base and the worn-lock fix ([release record](../ios-addon/RELEASE.md#c41--tmg27-cuckoo-os-on-strix-os-10722)).

## 1. What it does

When the glasses have stayed folded for the fold delay, or have sat unfolded with the screen off and unused for the idle time, they lock. While locked the display shows nothing. A knob press brings up a PIN screen; four correct digits unlock. The phone paired with the glasses can also unlock from the addon. The phone link, and everything the phone and glasses do over it, keeps running underneath.

It protects against a person who picks the glasses up. It does not protect against someone who reads the flash chip. A factory reset doesn't remove it, as far as we read (section 9).

## 1a. What it is for

The owner's purpose (14:37): stop a co-worker from using the glasses as the owner. Examples given: "hey RayNeo, add to memory that I hate my boss", "tick my most recent to-do", or getting data back out of the glasses. The person may pick the glasses up and wear them, and may never touch a control at all, only speak.

So "locked" means three things, in this order of importance:

1. **Nothing can be started.** No voice assistant session, no voice command, no key or knob action reaches any app. This is what stops writes.
2. **Nothing comes out.** No stored or phone-side content is shown.
3. **The owner finds out.** Wrong tries are counted and shown after the next unlock.

Consequences for the rest of this design:

- The assistant gate (§6a) is a release requirement, like knob capture.
- The rebond and factory-reset gestures are stock's and are left alone.
- The idle rule measures a continuous still period. Once it has been reached the glasses are locked, even if they are then picked up and moved; motion only keeps glasses unlocked that have not yet been still that long.
- Whatever the fold delay and idle time are set to is a window in which the glasses are open to anyone, including by voice from nearby. Shorter is safer; with head motion counting as use, a short idle time no longer costs the wearer anything.

**Scope (owner, 14:44): "防君子不防小人".** The lock is for honest people and casual misuse. It does not try to resist deliberate effort: re-pairing the glasses with another phone, physical access to the electronics, or someone holding the owner's unlocked phone. Where a simpler mechanism covers the casual case, the design uses it and adds no further hardening.

## 2. States

| State | Meaning | Display |
|---|---|---|
| Off | No PIN set | Normal |
| Unlocked | PIN set, in use | Normal |
| Locked, dark | Locked, nobody interacting | Off; nothing lights for any wake source |
| Locked, PIN entry | Knob pressed while locked | PIN screen only |
| Locked, waiting | A wrong-entry delay is running | "Try again in m:ss" only |
| Failure notice | Just unlocked after wrong tries | Notice only, until pressed; dark after 30 s untouched, shown again at the next press or turn |

Transitions:

- **Boot** with a PIN set → Locked, dark. Always, whatever the state before the reboot.
- **Unfold**: if folded time ≥ fold delay → Locked, dark.
- **Screen about to turn on**: if screen-off time with no use ≥ idle time → Locked, dark. The check runs before anything draws.
- **Phone "Lock now"** → Locked, dark.
- **Knob press while Locked, dark** → PIN entry (or Waiting, if a delay is running).
- **Correct PIN, or phone unlock** → Unlocked; if there were wrong tries since the last unlock, show the Failure notice first.
- **30 s without input on the PIN screen, or long press on the first slot** → Locked, dark.
- **Damaged lock record** → Locked, dark (fail closed). See §8.

The locked flag is held in RAM only. That is safe because every boot starts locked.

### 2a. Rules settled in the build

These follow from §2, §3 and §7 and are what `firmware/src/lock-v1/lock_core.c` implements and its host test checks.

- Two counters. *Wrong tries* (consecutive, drives the delay and the glasses' failure notice) resets at any successful unlock. *Wrong tries not yet acknowledged* (shown on the phone page) is cleared only by the phone's ACK_FAILURES.
- The delay follows from the wrong-try count: 1 to 3 wrong tries no delay, then 30 s after the 3rd, 1 min after the 4th, 5 min after the 5th, 15 min after every later one.
- Time for the delay, the fold lock and the idle lock is PMU clock seconds. A reading of zero, or earlier than the stored one, counts as elapsed for the fold and idle locks. For the delay it restarts the full delay for the current step; while no valid reading exists the delay counts as running, so knob entry waits and the phone unlock is the way in.
- "Wrong PIN" shows for 2 s, then the slots again (all at 0) or the waiting screen.
- The 30 s without-input rule applies to the PIN screen and the waiting screen; both return to dark. When a delay ends while the waiting screen is up, the slots appear.
- The idle check runs whenever the glasses leave a screen-off period: a screen-on request, and any knob, key or motion input while the screen is off. The last-use time is the later of the last knob or key input, the last motion message and the last unlock. If that check finds the idle time passed, the glasses lock first and the input is then handled as locked input.
- SET_PIN enables the lock, resets the wrong-try count and the delay, and keeps the current state (it unlocks nothing and locks nothing; from Off it becomes Unlocked). DISABLE turns the lock Off from any state. While the lock record is damaged, knob entry and SET_TIME are refused; UNLOCK, LOCK_NOW, SET_PIN and DISABLE work. Back (0x3b) passes to stock while the glasses are dark and is consumed while any lock screen is up. While the failure notice is up every knob and key input is consumed; a press dismisses it.

## 3. On the glasses

All screens follow the glasses rules in `docs/design-system/README.md`: 540×180 page, primary content in band B, no boxes, focus shown by brightness and the caret, hints in band T for 3 s.

**PIN entry** (as built since TMG16; board `docs/design-system/screens/LensLock.dc.html`). Four slots in band B, 80 px apart and centred on the page. The focused slot shows its digit as a drawn numeral, not type: 34×50 px with 5 px round strokes at `lens-full`, as tall as band B allows above the system caret (24×3, `lens-full`, 4 px under the numeral; it moves to the focused slot without the slide, because the lock screen has no animation timer). The ten numerals are 4-bit tables in `firmware/src/lock-v1/lock_glyphs.h`, generated by `firmware/tools/lock_glyphs.py`. Entered slots are 10 px dots at `lens-high` at the numeral's middle. Empty slots are 24×3 `lens-track` bars on the caret's row. Dots and bars are shapes; no digit other than the focused one is ever drawn. The focused digit starts at 0 for every slot (never at the previous digit, which would leak it). Band T shows the time (left) and battery (right) at `lens-label` in `lens-mid`, as on the launcher menu. The hint "Wheel: digit / Press: next" (ZH "转动：数字 · 按下：下一位"; the EN string stays ASCII) replaces them at `lens-high` for 3 s after the screen opens and again after every turn or press, and fades out over its last 300 ms (TransientHint, `tio_hint.h`). The brightest numeral (8) peaks at 0.529 in the 1° window, under the 0.65 limit for the band-B primary readout. Every canvas buffer the screen hands to the stock draw is 64-byte aligned (the stock draw rounds the pointer up to 64; TMG15's caret bar was not aligned).

**Other lock screens.** One line in band M at `lens-body` in `lens-high` and one in band B at `lens-primary` in `lens-full`, both centred. The layout gate (`firmware/tests/tmg7_layout_preview.m`, Lock) checks every screen strictly, EN and ZH, and every digit 0–9 in every slot.

- Turn: change the digit, one step per `lens-wheel-detent`, wrapping 9 → 0.
- Press: accept the digit and move on. The fourth press submits.
- Long press: back one slot. On the first slot, leave to dark.
- Five-press and the 5 s and 8 s holds are never consumed. They stay stock.

**Wrong PIN.** Band B shows "Wrong PIN" for 2 s, then the slots again, or the waiting screen. Free tries and delays: 3 free tries, then 30 s, 1 min, 5 min, then 15 min before every later try. The count resets on a successful unlock by knob or phone.

**Waiting.** Band M "3 wrong tries", band B "Try again in 0:30", counting down. Knob input is ignored. The remaining delay is kept across a reboot (§7).

**Failure notice** (owner requirement). After an unlock that follows wrong tries: band M "since last unlock", band B "3 wrong tries". A press dismisses it and shows whatever was on screen before the lock. Left untouched for 30 s (the PIN entry timeout; a turn counts as a touch), it goes dark once and stays dark; the next press or turn shows it again instead of dismissing it (since TMG17; before, it had no timeout and the lock relit the panel each time stock turned it off). The phone page shows the same count until the user dismisses it there.

**After unlock.** The cover lifts and the page underneath is as it was. Notifications that arrived while locked are not shown later.

**No menu item.** Locking on demand is on the phone only.

## 4. On the phone

A row "Glasses lock" on the Glasses page (Turbo › Glasses, in its Protect group), always shown (since the C22 respin: hiding it on a stale or refused capability sample lost Unlock while locked). The phone remembers, per glasses, that they have the lock. Its value is the state: "Off", "Unlocked", "Locked". The status card on Home and on the Glasses page shows the same state ("Lock off" when it is off). With no glasses the page shows only the unavailable page "Glasses not connected" with Try again; with glasses without the lock, "Needs newer firmware" with Update firmware (the EmptyState component's unavailable pages).

The page (inset grouped, per the phone rules in `docs/design-system/SPEC.md`):

- **State card** at the top: symbol plus word ("Off", "Unlocked", "Locked", or "Not read yet"), one line under it ("Locks 5 min after folding"), and its one action: **Unlock glasses** (the one filled button) while locked, **Lock now** (secondary) while unlocked, **Read again** before the glasses have answered. When there were wrong tries: `status-warn` "3 wrong tries since last unlock" with a "Dismiss" button. What the card's actions and the reads did ("Waiting for the glasses…", "The glasses did not answer…") shows on the card.
- One group, **Lock**:
  - **Lock with PIN** switch, the feature itself. Turning it on asks for a new 4-digit PIN twice, then sets it. Turning it off asks for confirmation.
  - **After folding** and **When idle**: 1 to 240 minutes each, defaults 5 and 5, chosen on a list page. Glasses without head motion add "Also while worn" under When idle.
  - **Stay unlocked while worn** switch, only on glasses that report head motion. See §7.
  - **Change PIN**. Does not ask for the old PIN, so it is also the "forgot PIN" path.
  - Footer: "This phone can always unlock the glasses."
- The switch, the timers and Change PIN are stored on the glasses, so their row says Sending…, Saved on the glasses, or Not saved with the glasses' reason and Retry. The worn switch is kept on the phone and shows only why it is off or what the glasses refused.
- The (i) holds the longer help: who can unlock, how the two timers count, and (with head motion) what the worn switch does.

No secret is kept (owner, 14:52). Whichever phone is currently paired with the glasses and runs the addon can do everything on this page. Nothing about the lock is stored on the phone except the "Stay unlocked while worn" switch and its early-drop counter (§7): the page reads the state from the glasses each time.

Strings in EN and ZH through `TIOText()`. Preview fixtures for: off, unlocked, locked, locked with wrong tries, a timer saved, a timer not saved, no answer yet, glasses without the lock, and no glasses.

## 5. Phone command

One new command family, `TLK:` (phone to glasses, record magic `TLK1`) and `TKA:` (reply, record magic `TKA1`; `TLA:` is already the language family's reply tag), in the existing 74-byte carrier on business 15, with the existing 32-byte CRC'd record and the existing query-then-set exchange (a QUERY returns a token; a change must carry it within 120 s). Block B's layout in `b/logs/b3-b5-design.md` §B3 is the starting point, simplified because there is no secret:

| Op | Does |
|---|---|
| QUERY | Returns enabled, locked, wrong tries since last unlock, seconds of delay remaining, the two times, and a token |
| UNLOCK | Unlocks; clears the knob wrong-try count and delay |
| LOCK_NOW | Locks |
| SET_PIN | Sets or replaces the PIN (4 digits) and enables the lock |
| SET_TIME | Sets the fold delay and idle time |
| DISABLE | Turns the lock off |
| ACK_FAILURES | Clears the "wrong tries since last unlock" count |
| MOTION_ON | Switches the motion hook on until the next reboot (§7). QUERY reports whether it is on. |
| DIAG | From TMG27. Reads the head-motion check (below) and changes nothing |

There is no keyed hash and no answer field. The protection is what the other commands already have: bonded, connected, a fresh token.

The `TLK:` gate is: no OTA running, bonded, connected. It does not depend on fold state or on which app is on top. While locked, `TGR` input injection, the knob lease and all other settings commands are refused; `TLK:` is the only family that answers.

The record layouts are in `firmware/src/lock-v1/lock_codec.h` (op numbers, result codes, reply flags). `TLK:` is a new family, so it needs no peer byte in the menu-layout family. A refused or mismatched token is spent, as in the menu-layout family. MOTION_ON answers "refused" until the firmware carries the motion hook (reply flag "motion supported").

**DIAG** (op 9) answers one question: when worn glasses lock, was "motion on" refused, or did no motion reports arrive? The command carries no token and no arguments. It makes, uses up and clears no token, writes no record and touches neither the lock nor its timers, so it can go out between a QUERY and its MOTION_ON. The `TLK:` gate applies. Its reply is the usual 32-byte record with token 0 and these values in bytes 20 to 27; every other reply keeps its bytes:

| Byte | Value |
|---|---|
| 20 | The last MOTION_ON since boot: 0 none arrived, else its result code + 1, also when the gate or the token refused it |
| 21 | Bits about the last lock the glasses made by themselves (idle or fold); 0 none since boot. The phone's LOCK_NOW and a locked boot don't count. Bit 0: there was one. Only with bit 0: bit 1, motion reports had arrived that no tick had handled yet; bit 2, the previous tick was 2 s or more before |
| 22 to 23 | Seconds from the last motion report to the last such lock, at most 0xfffe. 0xffff: no such lock, or (byte 21 is not 0) no report that a tick had handled before it |
| 24 to 27 | Seconds since the last motion report; 0xffffffff: none since boot |

The values count only with result OK. "Unavailable" means that the glasses can't say: the lock has no tick, or its state was made a minute or more after the start and may not be the first. While the boot is Pending (§7) there is no answer. Firmware before TMG27 drops op 9 without an answer, so the phone takes silence for "not supported".

A new capability bit (`TD_CAP_PIN_LOCK`, bit 11) tells the phone the firmware has the lock; both copies of the diagnostics codec change together.

## 6. Hiding the display

- Primary: while Locked, dark, the display is kept off by gating the screen-on requests (§7), so nothing has to be covered.
- During PIN entry: an opaque full-page cover object on the system layer, with the top layer hidden, and the PIN view created on top of it. The active screen is not hidden (Block B1 hid it too): stock may load or delete screens while the cover is up, and a screen hidden by us and later replaced would stay black after unlock. The cover must stay the last child of the system layer, the one drawn on top. At every sync while a lock screen is up (each 250 ms tick, each key and knob step) the lock reads the system layer's children list. Stock's toast, voice-assistant and call-notification containers are created once on the system layer before the cover (the layer manager logs each), so what they show stays under the cover and hidden. If the cover is not the last child (stock added a new direct child, such as an overlay, or brought an older child or container to the front), or the list cannot be read, the lock screen is closed as a fold closes it: half-entered digits are dropped and the glasses go dark. The next press opens the PIN screen again, on top. The panel is turned on only once the cover is laid out (drawn), and the whole cover is redrawn then, so the panel never lights on the frame stock drew under it. The failure notice is shown while unlocked, so the check does not apply to it. One exception (since TMG17): stock focus mode ("Do Not Disturb") moves its overlay root to the top of the system layer when its 3 s screen-on timer runs out. When the top child is exactly that root (read through the focus manager pointer, each step checked for NULL) and the cover is still in the list, the cover is moved back on top (`lv_obj_move_to_index`) and redrawn, and the screen stays with its digits. Any other top child still closes the lock screen. The same raise applies to "Unlocked" and the failure notice.
- Backstop: if the cover cannot be created, force the display off (`nav_force_off`). A dark panel is always the failure state.

Host-tested with a model of the children list; not yet shown in the emulator or on the device: a toast, call or assistant view arriving during PIN entry. Focus mode: on TMG15 and TMG16 every PIN screen closed to dark about 3 s after it lit (owner report on TMG15); see §7 for the fix.

## 6a. Nothing can be started while locked (from Block C, `b/REPORT-C.md`)

This is the part the lock exists for (§1a). Three gates, each at a point every path has to pass:

1. **Input gate.** The key and knob capture of §7. While locked it stops the knob double press, which in stock starts the assistant, and with it every quick-launch slot (recorder, AI subtitle, prompter, lifelog, to-do, conversation, navigation), the media gestures and the app list. Shown in the emulator: with the locked flag set a double press started nothing and no assistant message left the glasses; with it clear the stock chain ran.
2. **Assistant gate.** Every assistant start on the glasses, including the wake word, passes stock's own check `AssistantService::canWakeup` (0x1057f034), which already refuses for eight reasons. "Locked" becomes a ninth. It sits before the only place the glasses tell the phone a session began, so nothing leaves the glasses.
3. **Microphone gate (decision D).** The phone can start a session in a way that skips that check, so the function that opens the microphone stream (`openRemoteAudioStream`, 0x10582878) refuses while locked, and so does `AudioAdapter::openRecorder` (0x105819d8). openRecorder is the only writer of the recorder-open flag. All nine callers of the assistant's "recorder start" reach one function, which takes openRecorder while the wake word's recorder is in use and `openNormalRecorder` when it is not; since TMG27 (stock 1.0.7.22) the one call of the second is refused in the same way. So this gate covers the assistant, including the local wake path that does not pass openRemoteAudioStream. It does not cover stock apps that open the microphone themselves: see "What stops while locked, and what goes on" below.

Also:

- **Wake word.** Stock already switches the wake-word engine off while folded and in sleep. While locked and unfolded, the design switches it off with stock's own switch to save power. It does more than save power: the same message ends an assistant session that is running and puts the assistant in stock's mute state, which ignores a recorder start. That switch is not acknowledged, and it is not sent while folded, so nothing relies on it alone; gates 2 and 3 are what guarantee that the assistant does not start.
- **Unlock must not replay input.** Events that arrived while locked are consumed and dropped, and the button queue is flushed at unlock. In the test, a gate that merely skipped the read let one stale event start the assistant at unlock.
- **Stock gestures left alone:** five-press with the 3 s hold (meant as the factory reset, but it does nothing on 1.0.6.11 and 1.0.7.22, see section 9) and the 5 s hold (rebond, which stock allows only while folded). Block C proposed consuming the rebond hold while locked; under the owner's scope it stays stock.
- **Five-press alone opens stock's factory test page** (only when folded and charging). While locked the key read hook blanks the five-press event before stock's gesture handler sees it, so the page is not opened; stock's handling of the factory-reset gesture happens before that and stays stock. The emulator round confirms both.
- The phone page says "Locked", so the user knows why the assistant does not answer.

Not shown in the emulator, so on the owner's device checklist: the wake word while locked (the emulator has no model of that processor), and a phone-started session while locked (the emulator's phone side cannot answer one). Both rest on reading the code. The stock callback on the wake-word audio stream (0x1058098c) was decoded: it drives no LED, vibration, sound or display; it forwards audio to the phone only while the recorder-open flag is set, which the openRecorder gate prevents.

**Phone-started features while locked (device feedback F2-4, TMG14).** The lock passes every phone message except `TLK:` on to stock, so the paired phone can still start stock features while the glasses are locked (the owner started several). A phone-started assistant session can start, but it gets no microphone (gate 3). A recording that the phone starts in the Recorder app does record: it doesn't pass gate 3, and it is left as in stock on purpose. Nothing they show is visible: stock draws under the lock's opaque cover, and a view that lands on top closes the lock screen to dark. No gate on the phone's messages is planned: it would need a list of messages to let through (time sync, status, bonding, OTA), and a wrong entry would break those while locked, for no gain over what the gates already hold. The phone that can do this is the one that can unlock.

**Live Rewind (stock 1.0.7.22 only; owner question 5 of the 1.0.7.22 device plan, default yes).** With Live Rewind chosen as the crown wake, a crown turn on the dark glasses starts a round that sends the last seconds of microphone audio to the phone and opens the Recall page, which then shows the phone's transcript. The crown turn is the only start: the phone's Live Rewind messages are dropped by stock unless a round is already open, and only the trigger opens one. Two gates hold it while locked. The knob gate (§7) never runs stock's wheel read while locked, and since the 1.0.7.22 port it applies the idle rule before stock's read as well, because the crown wake runs inside that read. The trigger itself has an entry trampoline that refuses with the assistant gate's answer (locked, the idle or fold time passed, or no lock yet in the first minute), returning stock's "already running" value, so nothing starts, shows or is sent. A round that is already running ends when the lock engages, however it engages (the phone, the idle or fold rule, a start that locks): once per lock, after the state, the gates and the dark panel (or the PIN screen's cover) are in place, the lock calls stock's own end, the one a press on the Recall page takes. That cancels the audio still to be sent, closes the round so a late transcript is dropped, tells the phone and leaves the page. A packet already handed to the link can still arrive. With no round running the call does nothing that shows. It ends the round, not the recording behind it: the audio comes from stock's Life Log buffer, which this rule does not touch.

**Muse (stock 1.0.7.22 only; since TMG27).** MuseChat opens the microphone itself, past gates 2 and 3, for a spoken question of up to 3 minutes, and in stock nothing about a lock ends it. The rule is the one for Live Rewind. When the lock engages, however it engages, a Muse voice turn that is running ends: once per lock, right after Live Rewind's end, with the two calls stock makes when the Muse page goes, cancel and then recorder off. "Running" is stock's own meaning: waiting for the wake-word engine to let go of the microphone, recording, sending, or being answered. Sound that is not sent yet is dropped, the phone is told that the turn is cancelled, and an answer that is still to come is not shown on the glasses. What was already sent stays sent. With no turn running nothing is called. While locked, MuseChat's one call that starts its recorder is refused with the assistant gate's answer, so a turn that the page opens later gets no microphone; stock then ends it with its "request failed" error. The Muse page itself stays open under the dark and is there after the unlock; folding the glasses closes it, as in stock.

**What stops while locked, and what goes on.**

| | When the lock engages | While locked |
|---|---|---|
| Voice assistant | a running session is ended, by switching the wake word off (when folded, stock's own sleep does that) | no start by the wake word, a key or the phone gets the microphone |
| Audio stream the phone opened by itself (`openRemoteAudioStream`, no assistant session) | not ended by the lock: it goes on sending microphone sound to the phone until the phone stops it, as in stock | a new one is refused (gate 3) |
| Live Rewind | a running round is ended | refused |
| Muse voice turn | a running turn is ended | refused |
| Life Log | goes on recording and uploading, as in stock | the same |
| Recorder app | a running recording goes on, as in stock | the phone can start, and stop, a recording; keys and the knob can't |
| Conversation Assist, Prompter | not ended by the lock | they open the microphone themselves and have no gate; whether the phone alone can start them was not traced |

Other stock apps that use the microphone (AI Subtitle, Translation) were not traced for this table. All of it rests on reading the code; the emulator round has not been run.

**What is being protected on the glasses themselves:** the to-do and schedule lists and the dashboard widget configuration are stored on the glasses. Whether memories, recordings or cached notifications are too was not traced; most assistant data lives on the phone or in the cloud and is reached through the gates above.

## 7. Input, timing and reboot (from Block A)

**Input while locked (decisions A and E).** Two entry patches, on the stock keypad read callback (0x1088f67c) and the stock wheel read callback (0x1078e644). Each patched entry branches to our code, which calls stock through a copy of the replaced instructions. Every caller (the input-device slot and NavigationWheelCapture's chained call) passes through it, so stock lifecycles that reset the slot cannot route around the lock.

- Keys (A, consume and drop): stock's read runs first, so the button hub always drains. While the lock is Off or unlocked nothing is touched. While locked, or while the PIN screen is up, the key is handed to the lock and blanked in the read result, so stock's input interceptors (including the gesture handler that starts the assistant on a double press and opens the factory page on five presses), the focus group and the top app never see it. The interceptors run in the keypad proc after the read returns, so the blank comes first. Two keys always go to stock: the factory-reset confirm (0x3d, five presses then the 3 s hold) and the 5 s rebond hold (0x44). The button queue is flushed at unlock.
- Knob (E, drain): while locked or on a lock screen, stock's wheel read is not called. Our hook drains the wheel's sensor topic itself and turns the summed steps into PIN-entry steps, using stock's detent and direction setting. Neither the LVGL step nor the raw wheel broadcast (launcher carousel, knob screen-wake) runs, and nothing is left queued to replay at unlock. While unlocked, stock runs and the step only counts as use for the idle timer; a step that arrives after the idle time with the screen off locks first and is drained as locked input, so stock's read (and the screen-off crown wake inside it) never sees it.

Tried and not used: a node at the tail of the interceptor list (the gesture handler acts in its own node before it), a node at the head (cannot cover the knob), and wrapping the read callback in the input-device slot (stock resets it; NavigationWheelCapture chains through it).

Still to be shown in the emulator: carousel freeze with no backlog at unlock, keys 0x43/0x3c/0x45 while locked, and every stock gesture unchanged while unlocked.

**Staying dark (decision C).** One gate at stock's screen state update (0x10655a5c), which every screen-on request passes. It runs with the screen controller mutex held, so it only reads the lock's bytes and the PMU clock and calls nothing. While the lock is dark it refuses the screen-on; when the fold delay or idle time has passed it refuses it and asks the lock's tick to lock. "Go dark" sets the flag and calls `nav_force_off`; "show the PIN screen" clears it and calls `nav_screen_on`. No wake lock is held while dark: holding the type-3 wake lock lights the panel. While a time-limited lock screen is lit (PIN entry, wrong PIN, waiting, use phone, "Unlocked"; not the failure notice), the lock holds the stock type-3 wake lock `turbo_lock_v1` (since TMG17). It is taken once the cover is drawn and the panel is lit, and released when the cover goes (unlock, dark, fold, covered, phone lock or disable), so stock's 15 s auto-off and focus mode's 3 s turn-off cannot darken the PIN screen. The lock's own timers bound it: PIN entry goes dark 30 s after the last turn or press, waiting 30 s after it is shown, wrong PIN and use phone 2 s, "Unlocked" 4 to 5 s. A reboot clears stock's wake lock list. The stock fold veto is left alone. The wake-source list on 1.0.6.11 (charger, alarm) is not complete; the backstop in §6 covers what the gate misses.

**Clock.** The boot-relative millisecond clock resets at reboot and is not shown to count through sleep. The only source that should survive both is the PMU real-time clock (getter at 0x1045e794 on 1.0.6.11). It counts through sleep in the emulator; on the real glasses that is a device check.

- Fold and idle decisions compare PMU clock readings at unfold and at screen-on.
- If a reading is missing, zero, or earlier than the stored one, treat the time as elapsed and lock. A clock fault never keeps the glasses unlocked.
- A reading counts as valid only when it is a UTC time from 2024 to 2099. The PMU clock gets such a time from the phone's time sync. Before the first sync, or after the PMU clock has lost its time, fold and idle decisions fall under the rule above: every unfold and every screen-on request while unlocked locks (the panel turning on again after it went off counts), and a running wrong-entry delay cannot end on the glasses (the waiting screen says "Use phone"). Whether the PMU clock keeps its time through power-off and a flat battery is a device check. The emulator's clock starts at 2000 and its virtual phone sync keeps that base, so emulator timing tests use an EMU-only build with the floor set to 2000.
- Until the device check passes, this is the weakest part of the design.

**Idle (from Blocks D and E; owner decision 19:18).** "In use" is knob or key input, or head motion. Glasses that are worn stay unlocked; glasses lying still lock after the idle time.

*Where the motion signal comes from.* The head-up detector runs on the Bluetooth processor (`nuttx_bth.bin`). For every window of samples it already computes a spread value and a "moving" flag. A small patch there sends the main processor one short message when motion is seen, at most once every 5 s (30 s up to TMG26; `TIO_MOTION_SEEN_GAP_US` in `lock_motion_wire.h`), and nothing while still. So while the glasses are worn and moving, the idle time runs from a moment at most 5 s back, and the still allowance is the idle time minus up to 5 s. As built (TMG14): 12 stock bytes change in `nuttx_bth.bin` (a branch at the neck-monitor receive switch, the branch at the window's clock call, and stock's `.bss` clear-end literal, which now also clears the hook's 24 bytes of state), and a 452-byte module is appended before the stock trailer; the image stays under the installer's 0x180000-byte partition. On stock 1.0.7.22 (TMG27) the 1.0.6.11 state address lies inside stock's larger `.bss` clear, so the state is split and the image gets four edits: the same two branches (receive switch at 0x0c0ac80c, clock call at 0x0c0c52a8); the `.bss` clear-end literal moved by 8 bytes, so stock's reset clear also zeroes the enable word in the 8-byte pad below trace ring A (0x2304e8d8); and the heap-start literal moved up 24 bytes (0x2304ea38 to 0x2304ea50), so the allocator never hands out the last-send time and the previous sample kept there. Nothing clears that heap head at boot, so the hook writes it at every "motion on" before it sets the enable word, and the body reads it only while the enable word is set. A tree without the module (no `bth` block in `build-inputs.json`) does not offer head motion: the status leaves "motion supported" clear and the phone says it is not supported on that firmware. "Motion seen" is neck message type 0x0002; "motion on" is type 0x0008 with a magic word (`lock_motion_wire.h`). On the main processor an entry trampoline on stock's neck receive callback counts "motion seen" and passes every other message to stock; the lock's tick records the time of the last motion.

*Off by default, switched on by the phone.* This is the first time the Bluetooth image is modified, and a fault in the hook stops that processor, which drops the phone link. So:

- After every boot the hook is off. Off means the patched site does exactly what stock does: its first instructions test an enable flag that is zero at boot.
- The phone page has a switch, "Stay unlocked while worn". When it is on, the addon sends a "motion on" command each time it connects to the glasses. The module then sets the enable flag. Nothing on the glasses switches the hook on by itself, and the setting is not stored on the glasses.
- If the link drops within 60 s of sending "motion on", the addon counts it. After two such drops in a row it turns the switch off and says why. The user can also turn the switch off at any time, including while disconnected; the next boot of the glasses is then clean.
- A reboot always returns the hook to off.

*The rule.* The glasses lock once the last motion message and the last knob or key input are both older than the idle time. Once that has happened they are locked, even if they are then picked up. Motion never delays the fold lock. A display wake caused by a notification, a call or the phone does not count as use.

*Checking it.* DIAG (§5) reports the last MOTION_ON, the last motion report and the gap before the last automatic lock. The tick stamps a report, not the receive path, so a time can be up to 250 ms late. Where the tick doesn't run (not established for the dark screen), a report that came meanwhile is stamped at the next tick: the last report then looks too recent, and the gap before a lock taken at that tick looks too long, because it counts from the last report the tick had handled. Bits 1 and 2 of byte 21 show this: both set means that the tick had been asleep or late and at least one report was waiting. They don't say how many reports, or since when. Bit 1 alone is normal where a report itself sets off an overdue idle lock (glasses picked up after lying still); that report is not counted in the lock's gap. Ages take the longer of the millisecond tick and the PMU clock, since only the PMU clock is expected to count through sleep. While the PMU clock isn't valid, sleep may be missing from an age, and a forward correction of that clock adds to it and can set bit 2. The PMU clock counts whole seconds, so on that clock bit 2 can mean little more than 1 s.

*While the hook is off* (switch off, or no phone has connected since boot) there is no motion signal, and only knob and key input count as use. The glasses then lock after the idle time even if worn. The phone page says so in its (i), and under When idle on glasses without head motion.

*Thresholds.* The first build uses the detector's own "moving" flag and spread value. Whether the vendor's bar separates "on a head" from "on a desk" well enough is a device calibration.

Accepted limits (owner): unfolded glasses in a bag or a moving car do not idle-lock. A wearer who stays perfectly still for the whole idle time is locked and enters the PIN.

Must be established by the build before the owner is asked to flash, because the emulator cannot show them:

1. What the update installer and the boot code check on the Bluetooth image (Block E found one marker word checked at boot; the installer's own checks, the partition size limit and who writes the marker are unknown). If these cannot be established from the code, the hand-off says so plainly.
2. That with the flag clear the patched image behaves as stock in the emulator, run against a stock control, including pairing, head-up, sleep and wake.
3. How the main processor sets the enable flag on the real hardware (the emulator shows that memory through an alias; that may not hold on the device), or another way to deliver "on".
4. Every branch of the hook executed in the emulator with scripted sensor values, including a stop, still, resume cycle with a second message.
5. What a user does to restart the glasses if the Bluetooth processor stops, and that a restart brings it back with the hook off.

Not used: forwarding the raw sensor stream to the main processor (Block D). It changes no stock bytes and stays the fallback if the Bluetooth patch cannot be shipped.

**Boot (decision E).** Lock state is read from the stored record at the first point our module runs, and the display is gated before the first content frame. The boot animation is stock's own and comes earlier. Measured in the emulator: launcher view appears at 21.2 s, first frame ready at 22.2 s, the first launcher message reaches our module at 23.2 s. So the lock starts at the first of: the launcher's link-callback registration (`stream_register_shim`, at 21.5 s in the emulator, 0.9 s before the first content frame at 22.45 s), any launcher message, a keypad or wheel read, or a `TLK:` message. The keypad and wheel are read only when input arrives (emulator run LKT-R3: no read before the first knob step at 34 s), so they cannot be the boot trigger. The emulator trace shows the shim and the keypad hook on the same thread (LKT-R5, thread id 67), so the lock's timer, cover and `nav_force_off` are called from the LVGL thread. At boot the locked lock turns the panel off at once (stock logs it was on) and refuses the next screen-on request. At that point the lock first asks whether `/mnt/nand_data` is mounted (statfs reports the littlefs type, 0x0a732923; before the mount the path is missing or a plain directory node). Mounted: the record is read and the start-up table in §8 applies (no file = Off, damaged = dark). Not mounted: the lock is **Pending**, dark and gated like a locked boot, with every key and knob step dropped except the factory-reset confirm and the rebond hold, and no answer to the phone; it checks once a second. The record is read at each check anyway, because statfs can fail on a mounted volume (littlefs walks the whole volume to report its size): a CRC-good record cannot come from an unmounted path, so it settles the boot at once. The first mounted read settles the boot by the same table, and Pending is never entered again in that boot, so a later read error cannot reopen or re-darken anything. Leaving Pending unlocked turns the panel back on. Stock mounts nand_data in its bring-up task before it spawns the shell that starts the app (`build/re/MOUNT.md`), so Pending is a backstop that should not occur. Until a lock object exists, the assistant and microphone gates refuse during the first minute of uptime; after that a lock that never started does not keep them off.

*Stated limit:* if storage is still not shown mounted 60 s after boot and no good record can be read, the lock goes Off. A later write (the phone setting a PIN once storage appears) is numbered above any record found then, so the new record wins at the next boot. With nand_data unusable the glasses are broadly broken, and holding every user dark on a storage fault is the worse failure. A related stock behaviour: if the nand_data mount fails, stock retries with a forced format, which removes the lock record (next boot unlocked).

That the first poll comes before the first content frame is still to be measured in the emulator.

**Reboot routes.** Power off and on, and the restart after an OTA, are ordinary cold boots and start locked. Battery-flat shutdown, crash restarts and the watchdog are not characterised. The design does not depend on them: the enabled flag is stored, so any boot of any kind starts locked.

**Wrong-entry delay across reboot.** The record stores the delay step and a PMU-clock deadline. After a reboot, if the clock is valid the remaining delay continues; if not, the full delay for that step starts again.

## 8. Stored data

One file in the existing two-copy, CRC'd, generation-numbered pattern under `/mnt/nand_data/`: `turbo_lock_v1_{0,1}.cfg`, holding enabled, fold and idle minutes, salt, salted PIN hash, wrong-try count, wrong tries since last unlock, delay step and delay-until.

Start-up rules:

| Lock record | Result |
|---|---|
| No file exists | Off |
| Good, enabled | Locked |
| Good, disabled | Off |
| Both copies damaged | Locked; knob entry refused: a press shows "Use phone" in band B for 2 s, then dark; the paired phone unlocks and sets a new PIN |

"No file exists" must mean Off, or an upgrade from TMG12 would boot locked. Disabling the lock deletes nothing; it writes enabled = 0, so a missing file is never the result of normal use.

Writes happen on settings changes, on wrong tries, and when wrong tries are cleared (an unlock that follows wrong tries, and the phone's ACK_FAILURES).

## 9. Ways out

| Situation | Way out |
|---|---|
| Forgot the PIN | Change PIN from the paired phone |
| Phone lost, PIN known | Unlock by knob. A new phone, once paired, can manage the lock. |
| Phone lost and PIN forgotten | Pair a new phone that runs Cuckoo OS and use Change PIN. **No reset helps, as far as we read; none has been run.** Five knob presses and a 3 s hold do nothing on 1.0.6.11 and 1.0.7.22: the byte that has to allow the gesture is only ever written as 0 (1.0.6.11: 0x105a4a10, 0x105a502a; 1.0.7.22: 0x105dc7a4, 0x105dcf6e), and behind it the reset ends with "not implemented". So our patch on stock's factory-reset worker (decision B: it writes an "off" record to both copies of the lock file) never runs. The resets that the phone can start empty stock's settings and leave the lock file alone. |
| A lock bug leaves the glasses dark | Unlock from the phone, or re-flash from the phone. The lock never touches the OTA path or the link. A re-flash of our firmware keeps the lock file; flashing stock 1.0.6.11 leaves it unread. |

Because flashing our firmware again brings an old PIN back, the firmware README must say so.

## 10. Not in this release

Automatic unlock near the phone, Face ID, PINs longer than 4 digits, a lock item in the glasses menu, a phone-only lock without knob entry, wear-sensor based locking.

## 11. Tests

- Host tests: every row of the state and start-up tables; delay schedule; delay kept across a simulated reboot; `TLK:` with a good, a replayed and an expired token; `TGR` refused while locked; the focused digit always starts at 0; every trigger in the Block C list does nothing while locked.
- Emulator on 1.0.6.11: lock at unfold after the delay and not before; idle lock; knob PIN entry over a stock app; nothing visible while locked; assistant trigger starts nothing while locked; phone unlock; failure notice; 24 boots all locked; reboot during a delay; upgrade from TMG12 with no lock files boots unlocked.
- Phone: command tests in the `MenuLayoutTests.m` pattern, catalog test, preview matrix for the four fixtures.
- Owner device checklist: PMU clock counts through sleep, deep sleep and reboot; phone link while folded and after 2 h folded; call and toast during PIN entry; OTA while locked; real knob feel for digit entry; motion thresholds against real wear and a desk; motion hook on and off, and the app switching it off after two early link drops; battery with the lock on and off; wake word and assistant key while locked; idle lock while worn.

## 12. Open points for the owner

None at present. Settled at 14:44 to 14:52: the failure warning is on the glasses and the phone page only; the PIN alone does not turn the lock off; no shared secret.

## 13. The lock in the releases

For the reader who wants what the lock does, not why. `src/…` and `tests/…` are under `firmware/`.

### What the lock does

Everything in TMG12 is still there. TMG15 added the lock:

- **When it locks.** After the glasses have stayed folded for the fold delay, or have sat unfolded and unused for the idle time. Both default to 5 minutes and are set on the phone, from 1 to 240 minutes. With the lock on, every boot starts locked.
- **While locked.** The display stays dark until the knob is pressed. A press shows the PIN screen, with the time and battery at the top. Notifications are not shown, then or later. The phone link keeps running.
- **PIN entry.** Four digits, one at a time: turn the knob to change the digit, press to move on, and the fourth press submits. A long press steps back, then leaves. Entered digits show as dots.
- **Wrong PINs.** Three free tries, then a wait of 30 s, 1 min, 5 min, and 15 min for every later try. The count survives a restart. Nothing is ever wiped. After the next unlock the glasses show "N wrong tries since last unlock", and so does the phone.
- **Nothing can be started on the glasses.** While locked, the keys, the double press and the wake word are refused, so the voice assistant can't be started there. The microphone itself isn't off: Life Log goes on recording, and the paired phone can start a recording in the Recorder app. The rebond hold and the factory-reset confirm pass through to stock.
- **From the phone.** The phone that is paired and runs the addon can unlock, lock now, set or change the PIN, change the two times, and turn the lock off. There is no shared secret. After a phone unlock the glasses show "Unlocked" for 4 s once the panel is lit.
- **Head motion.** With "Stay unlocked while worn" on, head motion counts as use, so worn glasses do not idle-lock. The signal comes from a hook in the Bluetooth core's head-up detector. The hook is off after every boot; the phone switches it on after it connects.
- **Factory reset.** No reset removes the lock. In stock 1.0.6.11 and 1.0.7.22 the five-press reset ends with "not implemented" and never reaches our code that clears the lock record, and the phone's resets leave the record alone. After a reset the old PIN still counts. To remove the lock, turn it off from the phone. This is read in the code, not tried on the glasses.

### What TMG16 and TMG17 changed

- **The PIN screen (TMG16).** It follows the design system ([LensLock](design-system/screens/LensLock.dc.html)). Four places across the bottom band. The digit being entered is drawn as a 34×50 px numeral over a short bar; entered digits show as dots and empty places as short bars. The time and battery are at the top; the hint replaces them for 3 s after the screen opens and after every turn or press. The other lock screens (wrong PIN, waiting, use the phone, the wrong-tries notice, "Unlocked") show one line in the middle band and one in the bottom band. Every buffer the screen hands to the stock drawing code is 64-byte aligned; TMG15's bar under the focused digit was not, and was drawn from the wrong address.
- **Do Not Disturb (TMG17).** On TMG15 and TMG16, with Do Not Disturb on, every PIN screen went dark about 3 s after it lit: Do Not Disturb's overlay moved to the top, and the lock closed any screen it found covered. Now, while a time-limited lock screen is lit (PIN entry, wrong PIN, waiting, use the phone, "Unlocked"), the lock holds the stock wake lock `turbo_lock_v1`, so stock's screen-off requests are refused. It lets go on every way out. When the one thing on top of the lock screen is Do Not Disturb's own overlay, the lock moves its screen back on top; anything else on top still closes it to dark.
- **The wrong-tries notice (TMG17).** It goes dark 30 s after it was shown or last touched, and stays dark. The next press or turn shows it again, and a press then dismisses it. Before, it had no timeout, and the lock relit the panel each time stock turned it off.

Without Do Not Disturb the timings are as in TMG15, except that a long PIN entry no longer blinks off when stock's 15 s screen timeout comes. The PIN rules, the phone protocol, the lock record and the Bluetooth image are unchanged.

### Lock record and patch sites

The lock record is two files, `/mnt/nand_data/turbo_lock_v1_0.cfg` and `turbo_lock_v1_1.cfg`. A firmware update keeps them. A damaged record starts locked.

The Bluetooth image gets a 452-byte module and three patch sites: the message switch (0x0c0aa958), the motion hook in the head-up detector (0x0c0bfe30), and the end of the boot-time memory clear (0x0c02a1fc), which makes the hook start switched off.

### What was checked

What was checked for each release up to TMG26 is in git (`git show 2cf3edb4:ios-addon/RELEASE.md`), and for TMG27 in the [release record](../ios-addon/RELEASE.md#what-was-checked-c41--tmg27). The owner ran the lock's device checklist with TMG14 and TMG15 (2026-11-22 and 23) and confirmed the PIN screen, Do Not Disturb and the wrong-tries notice on TMG17 (2026-11-26); all of it passed. For the lock itself, the emulator ran it from boot on TMG15: fold and idle locking, PIN entry, wrong-PIN waits, phone commands over the emulated link, and every branch of the Bluetooth hook.

Not checked on the glasses: that the lock stays through a factory reset, a damaged lock record, and a restart with no phone in reach.
