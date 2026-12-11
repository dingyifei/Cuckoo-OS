# Draft tag messages: fw/tmg24 and app/c37

> **Drafts, not tags.** No tag `fw/tmg24` or `app/c37` exists. These texts are for the release step, once the owner releases the pair. Another candidate may replace the current one, so every line marked *[draft]* holds the current candidate's value and must be taken again from command output before tagging. Lines in angle brackets are filled from the owner's own words or from a result still pending. Delete this file when the tags are made.

## fw/tmg24

```
fw/tmg24: Cuckoo OS firmware TMG24 (TMG23 plus music from any app and the 16 px music page)

Build commit: 954938d0  [draft]
ZIP: StrixOS-1.0.6.11-CuckooOS-TMG24-CANDIDATE-NOT-APPROVED.zip
ZIP sha256: 60e9205f03e95b2bcd2c0cb2d21a85a5b9c3560577e5a79823d0d8c0bff16e9e (9,875,502 B)  [draft]
AP (nuttx_ap.bin) sha256: bf5fd9fcc38fb0ed3a518abdd618648554e89ce19076c012cc398522cc908cbd (8,796,168 B; 803,832 B under the 9,600,000 B cap; module 828,924 B)  [draft]
BTH (nuttx_bth.bin) sha256: 8a101a702e3f6a2eb327747f246c40ea62ace22e86cd5a86e1acc88679466ffd (1,251,308 B; unchanged from fw/tmg23)
Stock base: Strix OS 1.0.6.11 (nuttx_ap.bin and nuttx_bth.bin differ from stock; the other 14 payloads are stock). Against TMG23 only nuttx_ap.bin and OtaFileInfo.json differ.
Flash sequence: 326 slices, 16,405,522 B; manifest sha256 01419f78096773625d22faa7b4bdb03df51deaf15607b70313a469380ef9f858  [draft]
Build identity: 99dffe0568939b34e2e7b0477469ad00302bfc8c61dc680275790bb73029ff8a (status build field after flashing)  [draft]
Paired phone build: app/c37. Phones before C37 refuse TMG24's status (caps bit 15).
TMG24 is TMG23 with music from any app (the glasses read now playing from any iPhone app through AMS; on by default: a switch record that was never stored reads on, an unreadable or damaged one reads off; it starts only after the boot guard decides on), the music page's next lyric, track line and last lyric step at 16 px in turbo-px16, a "tmrw " / "明日 " marker before tomorrow's schedule entries on the board (the TMG23 known issue), the charge limit's VCell floor hysteresis and a narrowed fix for the other chip's new runs, and the knob and card fixes from the TMG23 card review. Music from any app: the AMS search goes on at the result as stock answers it; a step past its 30 s deadline is only marked overdue and its late completion continues; after an iPhone Service Changed it pauses and resumes on the same link, asking iOS again for the track and player values with no new search (at least 5 s between resumes, at most 3 per link without success and 32 failed per boot, after which it stops for that link; successful resumes are not limited); the parser accepts partial playback values and treats an overflowing duration as unknown, with text-free rejection counters; the counters are 52 words on 13 pages. It is the first ZIP named CuckooOS. It changes no Bluetooth-core code.
Superseded, never flash: a732bd350901b47f0fb2234a682f26a3c47ac907daf9d81bacdd9a6c5506cead (9,871,894 B, the first TMG24 ZIP), a test build the owner flashed on 2026-12-09; its characteristic lookup overflows a stack buffer. 3dbd916ac07cf191b8d42ffa94e19f7f14f8c57b7809a1e710360e9b7a12bbc0 (9,874,131 B, the second), flashed by the owner on 2026-12-10, 17:19-17:20 PST: the flash completed; music from any app stalled at the AMS search. 0e179dc70aaeda2ecc2e56a74a0323f242008983c2c30b551a1dfae55fb71e84 (9,874,298 B, the third), flashed by the owner: its AMS setup stopped at SUBSCRIBE when the completion came after the 5 s deadline. 8c49ecc70ccce0263abb3b5af6a29cf45e7adb3a55269d48e2d31e829f4d4084 (9,874,491 B, the fourth, tmg24(17)), flashed by the owner on 2026-12-10: music from any app and the battery fix worked; about 70 minutes after boot a Service Changed from the iPhone stopped music from any app for the rest of the link.
<The owner's flash of TMG24 from C37 and its date, the device check result, and the release decision and its date.>
The release-level gate passed on 954938d0 ("GATE PASS (release level) 2481.856 s", one run, all 17 stages PASS, no cache, previews included): fw-tree-pin passed, so the run's no-cache plain build is identical (cmp) to the pinned tree ZIP 60e9205f…, and fw-reproduce passed, rebuilding fw/tmg23, the newest merged firmware tag, byte for byte.  [draft]
<Emulator: the first-boot table A0X, 27 runs on 60e9205f…; its verdict, pending.>
```

## app/c37

```
app/c37: Cuckoo OS phone build C37 (signed local-only IPA)

Build commit: 954938d0  [draft]
IPA: TurboIO-local-only.ipa
IPA sha256: 242d95194a8a7ab3be1340120475bcb8c997407fb06501256781a3e7def05464 (448,527,769 B; built with the wire log, label c37-tmg24-wirelog)  [draft]
Host: RayNeo AI 1.0.21 (1), full host (turbo-package.sh --host 1021-full --wire-log)
Paired firmware: fw/tmg24 (bundled ZIP sha256 60e9205f03e95b2bcd2c0cb2d21a85a5b9c3560577e5a79823d0d8c0bff16e9e)  [draft]
Second package: stock Strix OS 1.0.6.11 (bundled ZIP sha256 5821506f720a43a9a3aea9c5722a1548463dcf1cbedcb2d97a242e2a64037d6e, 9,447,267 B), picked in the flash wizard
Accepts glasses on Strix OS 1.0.5.12 or 1.0.6.11; targets 1.0.6.11. Cannot flash TMG23 or older: the way back is app/c36 installed over the app, then fw/tmg23 flashed from it. C36 refuses a TMG24 status, so once the glasses run TMG24, going back to C36 also means that flash.
C37 is C36's phone code with music from any app on glasses that report caps bit 15 (on by default; a missing phone setting reads on; the "Music from any app (experimental)" switch exists only in wire-log builds such as this one, so a plain build has no off switch), the music bridge recovering on a lens resume, the "Show on glasses" toggle or link-up and sending nothing while the link is down, an answer to every lens play, pause, next and previous, a stopped any-app source shown as "Music from any app is reconnecting" with an any-app idle card, the Music page saying it waits for the glasses' boot guard (asking again every 5 s while it does), lyrics asked again when a song's length arrives after its title, the battery pages showing each side (the Home card both or none) and the chosen charge limit sent again at every link-up within a 52-message bound, the Cuckoo OS name in the tab, hub and texts, and the music feed's and the glasses' music counters in wire-log builds.
Superseded, never install again: 6ff86191… (carried a732bd35…, installed on the owner's phone on 2026-12-09 at 09:12 for a test), bf1f8cdeeaab9275971796ad91d71a803dc5cb7cb06e4a9587b33aecb20f05dc (448,510,186 B, carried 3dbd916a…), d1073da679afcd2e5437b3dd4bf7665851d265e0873b1a3191f7b6cc842152fe (448,511,996 B, carried 0e179dc7…, installed over the existing app on 2026-12-10, 20:00-20:02 PST, on the owner's approval), and for 8c49ecc7…: the music-only C37 IPA 14e012b1eb225952654d13a5405e324399d718aebbe22a1d2a36db473fa04be9 (installed on 2026-12-10 at 23:44 PST and again early on 2026-12-11) and the battery C37 IPA 1252ac04be7b7beb49b135452327d2795343f0e6e6aed64ee14c54593525f5d2 (installed on the owner's word on 2026-12-11 at 02:47 PST; with it the owner confirmed music from any app and the battery fix on 8c49ecc7…).
<The install of this IPA on the owner's phone (date, by whom, on whose word), the flash of TMG24 and the device check, and the release decision and its date.>
```
