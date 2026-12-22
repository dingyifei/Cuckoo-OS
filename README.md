English | [中文](README-zh.md)

# Cuckoo OS

*Laid in Strix's nest, hatched in QEMU.*

An unofficial SDK and set of patched builds for RayNeo iO glasses. It has two parts:

- **Phone addon.** Objective-C and C code that runs inside the RayNeo AI iPhone app. It adds music with lyrics from any app on your iPhone, Apple Maps navigation, a Pomodoro timer, your own AI model, dashboards and mini-apps.
- **Glasses firmware.** Patched Strix OS builds for the glasses, built from one source tree. TMG27, the last firmware release, is the first on Strix OS 1.0.7.22: it adds a recovery backup that refreshes itself and head motion. It keeps TMG26's flash copy, and the music controls, the Do Not Disturb screen, the dashboard board, the 16 px notification card, the PIN lock, the battery pages and the pixel text of earlier releases.

It is for developers. It is not a finished product. If you just want to use the glasses, keep the official app and firmware.

There are no prebuilt or signed apps here. You merge, sign and install the addon yourself.

This repository is <https://github.com/dingyifei/Cuckoo-OS>. Cuckoo OS was formerly named Turbo IO. It is a fork of the upstream project [Turbo1123/Turbo-IO](https://github.com/Turbo1123/Turbo-IO).

## What it looks like

The glasses show green on a see-through lens; black here is transparent there. Each feature has a page on the glasses and a page on the phone that sets it up.

| Feature | On the glasses | On the phone |
|---|---|---|
| **Menu.** A carousel of the stock tiles and the Cuckoo OS ones. You choose the order and what is hidden. | <img src="docs/images/readme/glasses-menu.png" width="400" alt="Glasses menu: a row of icons with Music in the centre, the time and battery above"> | <img src="docs/images/readme/phone-menu.png" width="170" alt="Phone page: tile order and visibility"> |
| **Navigation.** Apple Maps turn-by-turn, with the next turn, the distance and a small route sketch. | <img src="docs/images/readme/glasses-navigation.png" width="400" alt="Glasses navigation: turn right in 100 m onto Market St, with a route sketch"> | <img src="docs/images/readme/phone-navigation.png" width="170" alt="Phone page: a route on the map with a preview of the glasses page"> |
| **Music and lyrics.** The song playing in any app on your iPhone, with synced lyrics; the current line is lowest and brightest. | <img src="docs/images/readme/glasses-music.png" width="400" alt="Glasses lyrics: track name at the top, the current line at the bottom"> | <img src="docs/images/readme/phone-music.png" width="170" alt="Phone page: the playing song with its controls, and the music settings"> |
| **Focus timer.** A Pomodoro timer that runs on the glasses. | <img src="docs/images/readme/glasses-focus.png" width="400" alt="Glasses focus timer: 18:42 left, session 2 of 4"> | <img src="docs/images/readme/phone-focus.png" width="170" alt="Phone page: focus timer with 15, 25 and 45 minute choices"> |
| **Dashboard.** A card you lay out yourself, filled from your own data source (not on glasses with 1.0.7.22). | <img src="docs/images/readme/glasses-dashboard.png" width="400" alt="Glasses dashboard card: three lines of text and three meters"> | <img src="docs/images/readme/phone-dashboard.png" width="170" alt="Phone page: the dashboard editor"> |
| **Mini-apps.** Small pages built with the app SDK; the knob moves the focus and a press selects. | <img src="docs/images/readme/glasses-mini-app.png" width="400" alt="Glasses mini-app: a commute page with two choices"> | |
| **Glasses lock.** A 4-digit PIN entered with the knob. The glasses lock when folded or left idle. | <img src="docs/images/readme/glasses-lock.png" width="400" alt="Glasses PIN screen: two digits entered as dots, the third digit 7 over a bar"> | <img src="docs/images/readme/phone-lock.png" width="170" alt="Phone page: glasses lock with Lock now and the two lock times"> |
| **Assistant and captions.** Your own AI model behind the glasses assistant, and live captions with translation. | | <img src="docs/images/readme/phone-captions.png" width="170" alt="Phone page: live captions in English and Chinese"> |

The glasses pictures are drawn on a Mac by the firmware's own layout code, with a substitute font, so spacing and positions are the real ones and the letter shapes are close. The phone pictures are simulator screenshots of the addon's pages with sample data, taken before the pages got their current layout. Neither is a photo through the lens.

**With Lifelog on.** The Cuckoo OS glasses pages (Navigation, Music, the focus timer, the camera viewfinder and mini-apps) use a copy of stock's "nothing else is running" check without its Lifelog test, so they also open while RayNeo's All-day Lifelog records in the background. The rest of the check stays: they still wait while another app is in front or the assistant is active. Whether recording, audio and wake-up then work side by side still needs a check on the glasses.

In the RayNeo app, Cuckoo in the tab bar opens Cuckoo OS. When that tab is not shown, for example after you switch it off in Settings, the floating Cuckoo button does. Cuckoo OS has three places:

- **Home** shows the glasses' status, a strip for anything running (a trip, the focus timer) and six tiles: Navigation, Camera remote, Focus timer, Music, Live captions and Recordings.
- **Glasses**, opened by tapping the status card, holds the battery and charge limit, the firmware, the menu and wheel, the dashboard, your mini-apps, the language on the glasses and the lock.
- **Settings**, behind the gear, holds the assistant, voice, privacy and data, and the app's own language and tab. Its last row opens **Developer**: logs, status pages, tests and labs.

A path such as Cuckoo › Glasses › Glasses lock starts on Home.

## C41 + TMG27

C41 + TMG27 is the current release, on RayNeo AI 1.0.37 (557) and Strix OS 1.0.7.22. It was released on 2026-12-19 (tags `app/c41` and `fw/tmg27`). C41 carries two packages: TMG27, for glasses on 1.0.7.22, and RayNeo's stock 1.0.7.22, the way back.

| | |
|---|---|
| Phone build | C41: RayNeo AI 1.0.37 (557), full build, with the wire log |
| Firmware | TMG27: the Cuckoo OS features on stock Strix OS 1.0.7.22 |
| TMG27 ZIP SHA-256 | `2ab6d60e84c97d4ddc47d7fb12be660fb079a6a0032187cc7b2cfeefba04b602` |

On 2026-12-19 the owner flashed TMG27 from C41. It works, and its recovery backup refresh finished ("Backup complete"). The steps are in [OTA.md](ios-addon/OTA.md), and the hashes, known issues and device check in the [release record](ios-addon/RELEASE.md#c41--tmg27-cuckoo-os-on-strix-os-10722).

## C40

C40 was the phone release before C41. It was released on 2026-12-18 (tag `app/c40`; there is no `fw/` tag, because it carries no firmware of ours). It runs on RayNeo AI 1.0.37 (557), records how RayNeo's app and the glasses talk in the wire log, and has the Cuckoo OS features off. Its flash wizard flashes one package: RayNeo's own unchanged Strix OS 1.0.7.22, onto glasses on 1.0.6.11. **It holds no TMG firmware, so it is no way back to one.** The move to 1.0.7.22 is one-way: no way back to 1.0.6.11 has been tried.

| | |
|---|---|
| Phone build | C40: RayNeo AI 1.0.37 (557), full build, with the wire log |
| Firmware | Stock Strix OS 1.0.7.22, unchanged |
| Stock 1.0.7.22 ZIP SHA-256 | `2f040d67f7d66283fe5495af52b1f2dde40a02529a77025e60d6e1ad5d66b78b` |

On 2026-12-18 the owner installed C40 and flashed stock 1.0.7.22 from it. C40's gate validated all 372 of RayNeo's transfer frames and refused none, and the glasses came back on 1.0.7.22. The checks planned before the flash (step 5) were not run as written. Its hashes, limits and device check are in the [release record](ios-addon/RELEASE.md#c40-the-recorder-and-stock-flasher).

<a id="ios107-update"></a>

## C39 + TMG26

C39 + TMG26 is the last release on Strix OS 1.0.6.11. It was released on 2026-12-16 (tags `app/c39` and `fw/tmg26`). C40 can't flash TMG26.

Always use the phone build and the firmware as a pair. **Install C39 first, then flash TMG26:** C38 and older refuse TMG26's status. C39 carries two packages, and you pick one in its flash wizard: TMG26, or stock Strix OS 1.0.6.11 to go back. C39 cannot flash TMG25: to go back to TMG25, install C38 first and flash TMG25 from it. Never flash TMG21 or a ZIP the release record calls superseded.

| | |
|---|---|
| Phone build | C39: RayNeo AI 1.0.21 (1), full build |
| Firmware | TMG26: TMG25 plus a spare Bluetooth file, a read-only copy of the glasses' flash, the recovery backup's status and the next song by the knob, on stock Strix OS 1.0.6.11 |
| TMG26 ZIP SHA-256 | `ba125d71d50e5368874dc70563fc2a1837b9fdb2318f742f0109506ecf475650` |

Every hash, the known limits, what was checked, the device check and the way back are in the [release record](ios-addon/RELEASE.md). C38 + TMG25 is the way back.

This is a preparation build. Apart from the lyrics setting and the next-song fix, it adds nothing you use every day. It prepares the glasses for a later move to a newer Strix OS version, and lets you check their recovery backup first. New in TMG26 and C39:

- **Next song by the knob.** On the glasses' Music page a forward turn now plays the next song. It needs TMG26: before, the glasses showed Next, but the song stayed.
- **Lyrics lead.** Synced lyrics can appear on the glasses up to 3 s earlier. The setting is on the phone, at Cuckoo › Music, below Synced lyrics: Off to 3 s, in steps of a quarter second, 0.5 s unless you change it.

<a id="flash-copy"></a>

- **Flash copy.** Cuckoo › Settings › Developer › Flash copy copies the glasses' own flash memory to your phone, so that the recovery backup in it can be checked on a computer. The glasses only read. After the first 2 MB the copy stops and shows how long the rest takes. Personal data is copied only if you add it. It is not a backup you can restore. **Make no voice recording while a copy runs:** nobody has tried it.
- **Recovery backup.** The glasses keep a copy of the last confirmed update and fall back to it when a later update fails. Cuckoo › Settings › Developer › Glasses runtime now shows whether its files are there and start the right way. That is only a first look: **only COMPLETE from the [computer tool](tools/flash-dump/README.md) opens a flash step.**
- **A spare Bluetooth file.** After a failed update to a newer Strix OS, the older firmware can be left without a Bluetooth file it accepts. TMG26 then starts Bluetooth from its own copy, and the phone says so.
- **The wire log masks more device IDs.** An ID that stands alone in a text or inside a glasses frame can still be in a file, so remove such IDs before you share one.

On 2026-12-16 the owner reported: TMG26 flashed from C39, with installer copy A in use; the status read from the glasses shows TMG26, build identity `c6f61124…`, and no Bluetooth line; the next song by the knob works, and the Lyrics lead works. The owner's first full flash copy was checked on the computer: COMPLETE (`check_backup.py`) and RIGHT (`check_resource.py`, area A in use). The owner skipped the wire-log check. Known issues: once, at the install restart (12:38:59 PST), the phone app crashed inside RayNeo's own networking code (RayneoNet, `RNTransferSender.disconnect`), with no addon frame on any thread. The flash completed and the install succeeded. The phone's Recovery backup line reads "Cannot tell", because the backup probe stops after 500 ms on real flash. The backup itself is complete; the fix goes into TMG27. "Stay unlocked while worn" still locked while the owner wore the glasses. The TMG27 worn lock (folded + head motion) replaces it. A start on the spare Bluetooth file has not been tried on glasses.

### What earlier releases added

C38 + TMG25 was released on 2026-12-15 (tags `app/c38` and `fw/tmg25`). New in TMG25 and C38:

<a id="music-controls"></a>

#### Controls for the music that is playing

- **On the glasses.** On the Music page, press the knob to pause or play; turn it for the next or the previous song (the next one only from TMG26 on: with TMG25 the glasses show Next, but the song stays). It works for whichever iPhone app is playing, and that app decides which commands it accepts. The keys go through the RayNeo app on the phone, so it must be running and connected.
- **On the phone.** The Music page shows previous, play or pause, and next for the same song. A button is off when the app does not offer that command, and the status line says what became of the command. The buttons appear a few seconds after the glasses connect.
- **You see the command on the glasses.** For one second the cover's place shows a symbol and the song's line shows Paused, Playing, Next or Previous. The lyrics stay. A press or a turn on the glasses shows it at once, before the app has answered; a button on the phone shows it once the iPhone has accepted the command.
- **Music from any app is always on.** The switch is gone, and TMG25 ignores an Off stored by TMG24.

#### Album covers for every app

A song from another app now gets its cover, from Apple's iTunes Search. A song with no sure match gets none. The lookup sends the song's title, the artist and your phone's region to Apple. The switch Album covers on the phone's Music page turns it off; it is on by default.

#### No Spotify sign-in

You no longer need a Client ID or a sign-in. A song in the Spotify app shows and is controlled like any other app's. C38 no longer follows playback on another Spotify device, cannot start playback when nothing plays on this iPhone, and does not use Spotify's own covers. It deletes the stored Client ID and sign-in from the phone, so if you go back to C37 you set up Spotify again.

<a id="do-not-disturb"></a>

#### Do Not Disturb in our style

The full-screen Do Not Disturb pages on the glasses get the menu's moon, a ring that fills while you hold the knob to leave, and the 24 px pixel font. The words are still RayNeo's, and so are the pages and the 3 s hold. This applies in English, Simplified Chinese, Spanish, French and Italian. In every other language the pages stay RayNeo's own. Known limit: if you switch to one of those other languages while Do Not Disturb is on, our art stays, with RayNeo's font, until Do Not Disturb ends.

**If something goes wrong.** The boot guard now also covers the new Do Not Disturb look. If the glasses restart within 15 minutes of starting, three times running, it turns the board, the card's paging, music from any app and the new look off, and the glasses behave like TMG22; they get a try back later. The full steps are in the [release record](ios-addon/RELEASE.md#way-back-c38--tmg25).

The C38 IPA (wire log, `4a7bfb15…`) was installed over the existing app on the owner's phone on 2026-12-15 at 11:24 PST by the manager session, on the owner's word. The owner flashed TMG25 from it the same day. On 2026-12-15 the owner reported "the installed tmg25 works", and later "device result past [passed]". That is an overall result; no item-by-item results were reported.

C37 + TMG24 was released on 2026-12-14 (tags `app/c37` and `fw/tmg24`). New in TMG24 and C37:

<a id="music-any-app"></a>

- **Music from any app** (experimental, on by default). The glasses' music page shows what any music app on your iPhone is playing (Apple Music, a podcast app and so on), with lyrics when they can be found. The glasses read it from the iPhone themselves, over the Bluetooth link they use for notifications. A song from another app has no cover, and the glasses cannot pause, play or skip it: use the iPhone. It works with Spotify signed in too: the page follows the app that is playing, and a Spotify song shows as before (C38 has no Spotify sign-in). During the first 30 s or so after the glasses start, the Music page says it is waiting for the glasses' boot guard.
- **It comes back by itself.** When the iPhone tells the glasses its Bluetooth services changed (it can do that at any time on a long connection), the song pauses and comes back on the same connection; the phone shows "Music from any app is reconnecting" meanwhile.
- **Turning it off.** The released C37 build records a wire log, and its Music page has the switch "Music from any app (experimental)". A plain build without the wire log has no such switch. There the glasses keep the last value stored on them, so an Off set once from a wire-log build stays off; otherwise only a boot-guard trip (which also turns the board off) or flashing TMG23 or stock turns it off.
- **The battery pages show each side.** The Battery page and the Home card show both sides' levels, or none, and a level from an old charge is marked as such. The chosen charge limit is sent again each time the glasses reconnect.
- **The music page at 16 px.** The next lyric and the track line use the notification card's 16 px pixel font, and a long current lyric shrinks to five 16 px lines before it is cut short.
- **Tomorrow on the board.** A schedule entry for tomorrow now shows "tmrw " (or "明日 ") before its title. This was the known issue of TMG23.
- **The new name.** The glasses and the app say Cuckoo OS (咕咕OS): the tab reads Cuckoo, and the lens tiles read Cuckoo Display and Cuckoo Nav.
- **Fixes:** the charge limit no longer switches a side between charging and held at each read near its voltage floor, a failed battery read on one side restarts the other side's limit less often, the knob no longer reads the menu files on every step right after boot, and the leftover steps of a fast turn on one notification card no longer page the card that replaces it, along with a few rarer knob and card cases. After Spotify sign-in or sign-out, "Show on glasses" off and on, or a reconnect, the music page comes back on its own instead of waiting for the next track, and every play, pause, next or previous from the lens gets an answer.

**If something goes wrong.** The boot guard from TMG23 now covers music from any app too. If the glasses restart within 15 minutes of starting, three times running, it turns the board, the card's paging and music from any app off, and the glasses behave like TMG22. Music from any app starts only after the guard decides 'on', about 30 s after each start. While that lasts, the Music page says it is waiting for the boot guard. The full steps are in the [release record](ios-addon/RELEASE.md#way-back-c37--tmg24).

C37 was installed on the owner's phone on 2026-12-14, over the existing app, on the owner's word. The owner flashed TMG24 from the C37 build before it on 2026-12-13. On 2026-12-14 the owner reported "everything pass" and released the pair. That is an overall result; no item-by-item results were reported.

New in TMG23 (C36 is C35's phone code, carrying TMG23):

<a id="dashboard-board"></a>

#### The dashboard board

The dashboard on the glasses becomes a board of six pages. The stock dashboard keeps running underneath it.

- **Main**, the middle page, lays itself out from what applies now: a large pixel clock, the date and the glasses battery, then the next event, the top to-do, the next turn, a running timer or an event countdown, and small marks when the phone link is lost or a recording runs. The data comes from the phone's normal dashboard sync.
- **The side pages.** Turn the knob one detent per page, without wrapping. To the left: four quick tiles, then eight tools. To the right: the to-do and schedule lists, eight row tiles, then the apps page with twelve app tiles, My apps, Dimmer and Brighter.
- **At the ends**, one more step turns the brightness down (left end) or up (right end).
- **Click** a tile on a side page to open it: a stock app, a Turbo page or the app list. **Hold** the knob 1 s to close a Turbo page you opened from the board and come back to it. Waking the glasses always lands on Main.
- The layout is built in. In this release nothing on the phone changes it.
- **Known issue:** a schedule entry for tomorrow shows only its time (for example "11:00"), with no day marker, so it reads as today. Fixed in TMG24.

<a id="notification-card-16px"></a>

#### The notification card at 16 px

Notifications from the phone get a new card.

- **A 16 px pixel font** made for the card, turbo-px16, from GNU Unifont, under the SIL Open Font License 1.1. It holds Latin, common symbols and about 3,900 common simplified hanzi, including all of GB2312 level 1 and chat words such as 嗯 and 哒. Kana, Hangul, traditional-only hanzi and emoji still draw in the stock 20 px fonts.
- **More text on the card:** the card is wider, with square corners, the title and body start under the bell, and the body shows five lines instead of four. The app name and the bell are dimmer, so the message stands out.
- **Long cards page with the knob,** one page per detent, while the menu behind stays still. Each later page starts with its number, as in "2» ". The phone remote's NEXT and PREVIOUS page the card too. On a short card the knob does nothing, and on a reply card it moves the reply choice as before.

**If something goes wrong.** A boot guard watches both features. If the glasses restart within 15 minutes of starting, three times running, it turns the board and the card's paging off, and the glasses behave like TMG22; the board gets a try back later. You can trigger this yourself by holding the knob about 10 seconds until the glasses restart, four times (unfolded, with no presses first). If you pressed the knob, for example to wake the display, don't touch it for at least one full minute before you hold it. The full steps, and the limits of the guard, are in the [release record](ios-addon/RELEASE.md#way-back-c36--tmg23).

C36 + TMG23 was released on 2026-12-08 (tags `app/c36` and `fw/tmg23`). C36 was installed on the owner's phone on 2026-12-07 by the manager session, on the owner's word, and the owner reported that it installed and works. The owner flashed TMG23 from C36 on 2026-12-07 and checked it. On 2026-12-08 the owner reported the device check as good: "tmg23 looks good already". That is an overall result; no item-by-item results were reported.

New in C35:
- **Crash record.** Cuckoo › Settings › Developer › Crash record fetches the glasses' crash record when you tap it: the panic text the glasses saved at their last crash. It shows the crash time and the fault lines first, and shares the whole text as a file. For it the glasses send their logs to the phone; Cuckoo OS keeps only the crash record and uploads nothing.

New in C34 and TMG22:
- **The phone app's new layout.** Home, Glasses and Settings replace the single Cuckoo OS list, and Developer is the last row of Settings.
- **CarPlay audio.** With Settings › Voice › Pause music on (the default), a glasses wake pauses your music and resumes it after the answer, instead of the car switching to its call-quality voice path.
- **12 px pixel text on the glasses.** Labels, menus, list cards, the dashboard and toasts use a 12 px pixel font (Fusion Pixel Font, OFL 1.1), and titles the same font at double size. The teleprompter's document text and 18 px text stay in the stock fonts.
- **A teleprompter hold.** If your glasses still run TMG21, C34 keeps your teleprompter documents from them until you flash TMG22: TMG21 restarts whenever it receives them.

C35 was installed on the owner's phone on 2026-12-04 by the manager session, over the existing app. The owner installed C34, flashed TMG22 from it on 2026-12-04 and reported that C34 works and that the teleprompter works after the flash; nothing more was reported. C32 and C33, and the firmware TMG21, were never released.

The automatic charge limit came with TMG20 and C31. On the Battery page you choose a level (60 to 95 %, or 100 % for off, the default). Each side of the glasses stops charging there and charges again once it shows less than the level minus 5, on the charging clip or in the case. It writes nothing to the battery chips. The glasses keep the setting only until they restart, so the phone sends it again on each connect. An optional switch tells the charger the glasses are full while they are held, so a charging case on its own battery with the lid closed stops powering them; the clip never asks, so on the clip the switch changes nothing.

The owner tested the limit on the clip on the night of 2026-12-02 and accepted it on 2026-12-03. Each side stopped at 80 % and stayed there, a restart and a replug came back to the limit within seconds, and "Charge to full this time" charged to 100 %. The hour-long hold and the case were not tested.

Battery lab came with TMG19 and C28, a measurement build: Cuckoo › Settings › Developer › Battery lab shows the charge-control registers, and its "Measurement: hold charging" section makes the glasses skip their own charge keep-alive for 10 s to 10 min, so the battery chips stop charging.

The Battery page (Cuckoo › Glasses › Battery details) came with TMG18 and C27. It reads the glasses' two battery gauges when you open it, and shows each temple's level, a Health table of capacity, cycles, temperature and voltage, and under All readings every value, current included. It also works while the glasses are locked.

The lock came with TMG15. The glasses lock after they have been folded or left idle for a set time. You unlock them with a 4-digit PIN on the knob, or from the phone. While locked, the display is dark and nothing can be started: no key, no wake word, no microphone. With "Stay unlocked while worn" on, glasses on your head do not lock. The lock keeps a casual hand off your glasses; it is not built to resist a determined one. Set it up in Cuckoo › Glasses › Glasses lock.

To flash, follow [OTA.md](ios-addon/OTA.md). Flash only the ZIPs it lists, and only if the SHA-256 matches.

### Earlier releases

Each release is an annotated git tag. Run `git show <tag>` to see its ZIP SHA-256, build commit and paired build. The ZIP hashes are also in the [release record](ios-addon/RELEASE.md#earlier-releases).

| Phone | Firmware | RayNeo AI host | Stock Strix OS | Tags |
|---|---|---|---|---|
| C38 | TMG25 | 1.0.21 (1) | 1.0.6.11 | `app/c38`, `fw/tmg25` |
| C37 | TMG24 | 1.0.21 (1) | 1.0.6.11 | `app/c37`, `fw/tmg24` |
| C36 | TMG23 | 1.0.21 (1) | 1.0.6.11 | `app/c36`, `fw/tmg23` |
| C35 | TMG22 | 1.0.21 (1) | 1.0.6.11 | `app/c35`, `fw/tmg22` |
| C34 | TMG22 | 1.0.21 (1) | 1.0.6.11 | `app/c34`, `fw/tmg22` |
| C31 | TMG20 | 1.0.21 (1) | 1.0.6.11 | `app/c31`, `fw/tmg20` |
| C28 | TMG19 | 1.0.21 (1) | 1.0.6.11 | `app/c28`, `fw/tmg19` |
| C27 | TMG18 | 1.0.21 (1) | 1.0.6.11 | `app/c27`, `fw/tmg18` |
| C26 | TMG17 | 1.0.21 (1) | 1.0.6.11 | `app/c26`, `fw/tmg17` |
| C24 | TMG15 | 1.0.21 (1) | 1.0.6.11 | `app/c24`, `fw/tmg15` |
| C20, C21 | TMG12 | 1.0.21 (1) | 1.0.6.11 | `app/c20`, `app/c21`, `fw/tmg12` |
| C18 | TMG11 | 1.0.11 (259) | 1.0.5.12 | `app/c18`, `fw/tmg11` |
| C16 | TMG10 | 1.0.11 (259) | 1.0.5.12 | `app/c16`, `fw/tmg10` |
| C13 | TMG9 | 1.0.7 (230) | 1.0.5.5 | `app/c13`, `fw/tmg9` |
| C12 | TMG8 | 1.0.7 (230) | 1.0.5.5 | `app/c12`, `fw/tmg8` |
| C11 | TMG7 | 1.0.7 (230) | 1.0.5.5 | `app/c11`, `fw/tmg7` |

Older firmware is in the tags `fw/tmg2` to `fw/tmg6`. Dated notes up to 2026-10-23, and what changed with the phone app's new layout, are in the [changelog](docs/CHANGELOG.md).

## Before you flash

- Flashing can leave the glasses unusable. Recovery is not guaranteed. You flash at your own risk.
- Keep RayNeo Auto Update and AI updates off.
- Install every new build over the existing RayNeo app. Never delete it: that wipes the pairing and the flash gate's state.
- Do not use a phone build older than the one released with your firmware. The release record names the pairs that work.
- Never change a version, hash or authorization check to get past a refusal.

<a id="ios-原厂砸壳-ipa-下载"></a>

## Build

You need your own decrypted copies of RayNeo AI 1.0.37 (557), which the current build runs in, and 1.0.21 (1), which the checks still read. You also need your own signing setup and a `package.env` file outside the repo. The scripts find that file through `$TURBO_INPUTS`. None of these commands touches a device.

1. Run the check for each commit: `bash scripts/turbo-gate.sh`. It skips the firmware or phone checks when a recorded pass had the same inputs.
2. Before packaging, run every check with no cache: `bash scripts/turbo-gate.sh --candidate`. For a release, `--release` adds the release-only firmware checks and the preview screenshots.
3. Build and sign the current phone build, C41: `bash scripts/turbo-package.sh --host 1037-full --release c41 --wire-log <label>`
4. Install the IPA over the existing app yourself. Then flash with [OTA.md](ios-addon/OTA.md).

The stock app inputs this project has published (1.0.7 and older) are listed in [official-apps](official-apps/README.md). They contain no Cuckoo OS code.

<a id="让-claude-code--codex-帮你接入"></a>

## Use a coding assistant

You can hand this repo to Claude Code or Codex and let it run the checks and the build. Read [docs/AI_SETUP.md](docs/AI_SETUP.md) first. Coding agents must follow [AGENTS.md](AGENTS.md).

Copy this prompt:

```text
Help me build Cuckoo OS from this repository, for personal non-commercial use.
Read README.md, AGENTS.md and docs/AI_SETUP.md first.
Check my tools and any uncommitted changes. Do not overwrite or reset anything.
Use the repo's own scripts: run scripts/turbo-gate.sh, then build the phone release with scripts/turbo-package.sh --host 1037-full --release c41 --wire-log.
If an input does not match its pinned version or hash, stop and tell me what is missing. Never change a check to get past it.
Do not install the app, flash the glasses or delete any app. I do those myself.
I enter keys and signing passwords myself. Never ask for them in chat, and never commit them.
At the end, report what passed, what failed and what was not run. A passing build does not mean it works on the glasses.
```

## Where to go next

- [OTA.md](ios-addon/OTA.md): flash the current pair, and what to do if the gate refuses.
- [RELEASE.md](ios-addon/RELEASE.md): the release record, with every hash, the device status and the way back.
- [firmware/README.md](firmware/README.md): the firmware tree, what the lock does, and the build.
- [Addon README](ios-addon/README.md): the phone addon, its build and its test groups.
- [docs/README.md](docs/README.md): the index of all other docs, including the developer SDK and the design system.

## Repository layout

| Path | Contents |
|---|---|
| `ios-addon/` | The iOS addon: build, packaging, tests and the flash guide |
| `firmware/` | The patched glasses firmware, one tree; the release label is in `firmware/RELEASE` |
| `firmware-research/` | Stock Strix OS 1.0.5.5 and 1.0.5.12 ZIPs used by the firmware tests and by rebuilds of earlier releases, and older research notes |
| `official-apps/` | Index and checksums of the published stock app inputs |
| `dashboard-service/`, `app-gallery/`, `skills/` | The dashboard and mini-app SDK, 20 app templates, and an agent skill |
| `rayneo-protocol/`, `rayneo-display/`, `rayneo-audio-container/`, `rayneo-transport-ios/` | Swift packages from the removed V1 client, kept as clean-room reference |
| `scripts/` | The check gate, packaging and the source audit |
| `tools/` | Offline analysis tools |
| `docs/` | User and developer docs |

<a id="隐私与许可"></a>

## Privacy and license

Your keys stay in your own iPhone keychain. Cloud chat uploads audio or recognized text to the service you configure. The lyrics lookup sends the song's title, artist and duration to lrclib.net, and the cover lookup sends the title, the artist and your phone's region to Apple; each has its own switch. Releases contain no personal recordings, chats, credentials, logs or signing keys. See [docs/SOURCE_RELEASE.md](docs/SOURCE_RELEASE.md).

Original code is under the [PolyForm Noncommercial License 1.0.0](LICENSE). Commercial use or paid distribution needs permission. Earlier MIT grants are not revoked; see [docs/LICENSING.md](docs/LICENSING.md). Third-party components keep their own licenses; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). The pixel font tables in the glasses firmware are made from Fusion Pixel Font and, since TMG23, from GNU Unifont; both stay under the SIL Open Font License 1.1. RayNeo's own app and firmware stay RayNeo's.

This project is not affiliated with RayNeo.
