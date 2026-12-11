# Draft tag messages: fw/tmg24 and app/c37

> **Drafts, not tags.** No tag `fw/tmg24` or `app/c37` exists. These texts are for the release step, once the owner releases the pair. A review-fix candidate, with or without the doorbell variant, may replace the current one, so every line marked *[draft]* holds the current candidate's value and must be taken again from command output before tagging. Lines in angle brackets are filled from the owner's own words. Delete this file when the tags are made.

## fw/tmg24

```
fw/tmg24: Cuckoo OS firmware TMG24 (TMG23 plus music from any app and the 16 px music page)

Build commit: 12348ce4  [draft]
ZIP: StrixOS-1.0.6.11-CuckooOS-TMG24-CANDIDATE-NOT-APPROVED.zip
ZIP sha256: 3dbd916ac07cf191b8d42ffa94e19f7f14f8c57b7809a1e710360e9b7a12bbc0 (9,874,131 B)  [draft]
AP (nuttx_ap.bin) sha256: faefbd5e271542b3b0071fb979e924d42c16df4fb1267b90c99095ddfb9f632a (8,794,120 B; 805,880 B under the 9,600,000 B cap)  [draft]
BTH (nuttx_bth.bin) sha256: 8a101a702e3f6a2eb327747f246c40ea62ace22e86cd5a86e1acc88679466ffd (1,251,308 B; unchanged from fw/tmg23)
Stock base: Strix OS 1.0.6.11 (nuttx_ap.bin and nuttx_bth.bin differ from stock; the other 14 payloads are stock). Against TMG23 only nuttx_ap.bin and OtaFileInfo.json differ.
Build identity: bd46d2ae93cdb4d5ec584c66d65b7bcdb4c73093ed017c66b368693247ab99a9 (status build field after flashing)  [draft]
Paired phone build: app/c37. Phones before C37 refuse TMG24's status (caps bit 15).
TMG24 is TMG23 with music from any app (the glasses read now playing from any iPhone app through AMS, behind a phone switch that is off by default), the music page's next lyric, track line and last lyric step at 16 px in turbo-px16, a "tmrw " / "明日 " marker before tomorrow's schedule entries on the board (the TMG23 known issue), the charge limit's VCell floor hysteresis and a narrowed fix for the other chip's new runs, and the knob and card fixes from the TMG23 card review. It is the first ZIP named CuckooOS. It changes no Bluetooth-core code.
Superseded: the first TMG24 ZIP a732bd350901b47f0fb2234a682f26a3c47ac907daf9d81bacdd9a6c5506cead (9,871,894 B), a test build the owner flashed on 2026-12-09; its characteristic lookup overflows a stack buffer (fixed in tmg24(79)/(80)). Never flash it.
<The owner's flash of TMG24 from C37 and its date, the device check result, and the release decision and its date.>
The release-level gate passed on 12348ce4 (2,370.8 s, no cache, previews included): fw-tree-pin passed, so the run's no-cache plain build is identical (cmp) to the pinned tree ZIP 3dbd916a…, and fw-reproduce passed, rebuilding fw/tmg23, the newest merged firmware tag, byte for byte.  [draft]
Emulator: nine first-boot runs of 3dbd916a… over guard records left by TMG23 and by a732bd35… (count 0, 1 and 2, tripped, and with the music switch stored on) all passed, each with one confirm and one guard decision, the record rewritten with the new identity, the board and the card drawn, and no reset.  [draft]
```

## app/c37

```
app/c37: Cuckoo OS phone build C37 (signed local-only IPA)

Build commit: 12348ce4  [draft]
IPA: TurboIO-local-only.ipa
IPA sha256: bf1f8cdeeaab9275971796ad91d71a803dc5cb7cb06e4a9587b33aecb20f05dc (448,510,186 B; built with the wire log, label c37-tmg24-wirelog)  [draft]
Host: RayNeo AI 1.0.21 (1), full host (turbo-package.sh --host 1021-full --wire-log)
Paired firmware: fw/tmg24 (bundled ZIP sha256 3dbd916ac07cf191b8d42ffa94e19f7f14f8c57b7809a1e710360e9b7a12bbc0)  [draft]
Second package: stock Strix OS 1.0.6.11 (bundled ZIP sha256 5821506f720a43a9a3aea9c5722a1548463dcf1cbedcb2d97a242e2a64037d6e, 9,447,267 B), picked in the flash wizard
Accepts glasses on Strix OS 1.0.5.12 or 1.0.6.11; targets 1.0.6.11. Cannot flash TMG23 or older: the way back is app/c36 installed over the app, then fw/tmg23 flashed from it. C36 refuses a TMG24 status, so once the glasses run TMG24, going back to C36 also means that flash.
C37 is C36's phone code with the Music page's "Music from any app (experimental)" switch (off by default, shown only when the glasses report caps bit 15), the music bridge sending an OPEN again (at most 3 times) when the glasses refuse it as busy right after the phone's own CLOSE, the Cuckoo OS name in the tab, hub and texts, and the music feed's and the glasses' music counters in wire-log builds.
Superseded: the C37 IPA 6ff86191… that carried the first TMG24 ZIP, installed on the owner's phone on 2026-12-09 at 09:12 for a test. Never install it again.
<The install of this IPA on the owner's phone (date, by whom, on whose word), the flash of TMG24 and the device check, and the release decision and its date.>
```
