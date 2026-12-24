English | [中文](README-zh.md)

# Cuckoo OS

*Laid in Strix's nest, hatched in QEMU.*

An unofficial SDK and set of patched builds for RayNeo iO glasses. It has two parts:

- **Phone addon.** Objective-C and C code that runs inside the RayNeo AI iPhone app. It adds music with lyrics from any app on your iPhone, Apple Maps navigation, a Pomodoro timer, your own AI model, Apple Reminders, live captions and mini-apps.
- **Glasses firmware.** Patched Strix OS for the glasses, built from one source tree. It adds a dashboard board, a new notification card, music controls, a tuner, a PIN lock, a charge limit, pixel fonts and a recovery backup that refreshes itself.

It is for developers. It is not a finished product. If you just want to use the glasses, keep the official app and firmware.

There are no prebuilt or signed apps here. You merge, sign and install the addon yourself.

This repository is <https://github.com/dingyifei/Cuckoo-OS>. Cuckoo OS was formerly named Turbo IO. It is a fork of the upstream project [Turbo1123/Turbo-IO](https://github.com/Turbo1123/Turbo-IO).

## Current pair

**C44 + 1.0.7.22.2**: phone build C44 on RayNeo AI 1.0.37 (557), firmware 1.0.7.22.2 on Strix OS 1.0.7.22 ([release record](ios-addon/RELEASE.md#c44--107222-screenshots-and-your-song-on-the-dashboard)).

The release record has the hashes, the known issues and limits, and the way back. The steps from 1.0.7.22.1 to 1.0.7.22.2 are in [OTA.md](ios-addon/OTA.md). Always use the phone build and the firmware as a pair.

Each release is an annotated git tag, `app/cN` for the phone and `fw/<label>` for the firmware, such as `fw/tmg28` or `fw/1.0.7.22.2`. For an older one, read the docs at its tag; the [list of releases](ios-addon/RELEASE.md#earlier-releases) says which phone build, firmware, RayNeo AI and Strix OS go together.

## What it looks like

The glasses show green on a see-through lens; black here is transparent there. Each feature has a page on the glasses and a page on the phone that sets it up.

| Feature | On the glasses | On the phone |
|---|---|---|
| **Menu.** RayNeo's tiles and the Cuckoo OS ones. You choose the layout, and the order of the Cuckoo OS tiles and which of them are hidden. | <img src="docs/images/readme/glasses-menu.png" width="400" alt="Glasses menu: the Music app, with the line Playing · Café del Mar under its name"> | <img src="docs/images/readme/phone-menu.png" width="170" alt="Phone page: tile order and visibility"> |
| **Dashboard.** A board of pages that you arrange on the phone. Main, the middle one, shows the time, your next event and your top to-do. | <img src="docs/images/readme/glasses-dashboard.png" width="400" alt="Glasses dashboard, Main page: date, battery, a to-do, the next event and a large clock"> | <img src="docs/images/readme/phone-dashboard.png" width="170" alt="Phone page: a preview of the Main page and the list of dashboard pages"> |
| **Navigation.** Apple Maps turn-by-turn, with the next turn, the distance and a small route sketch. | <img src="docs/images/readme/glasses-navigation.png" width="400" alt="Glasses navigation: turn right onto Main St in 1.2 km, with the trip left and a route sketch"> | <img src="docs/images/readme/phone-navigation.png" width="170" alt="Phone page: a walking route on the map, with Start and the options"> |
| **Music and lyrics.** The song playing in any app on your iPhone, with synced lyrics; the current line is lowest and brightest. | <img src="docs/images/readme/glasses-music.png" width="400" alt="Glasses lyrics with sample text: track name at the top, the current line at the bottom"> | <img src="docs/images/readme/phone-music.png" width="170" alt="Phone page: the playing song with its controls, and the music settings"> |
| **Focus timer.** A Pomodoro timer that runs on the glasses. | <img src="docs/images/readme/glasses-focus.png" width="400" alt="Glasses focus timer: a running session of 25:00"> | <img src="docs/images/readme/phone-focus.png" width="170" alt="Phone page: focus timer with 15, 25 and 45 minute choices"> |
| **Mini-apps.** Small pages built with the app SDK; the knob moves the focus and a press selects. | <img src="docs/images/readme/glasses-mini-app.png" width="400" alt="Glasses mini-app: a sample page with text in several sizes, a Details button and a progress bar"> | |
| **Glasses lock.** A 4-digit PIN entered with the knob. The glasses lock when folded or left idle. | <img src="docs/images/readme/glasses-lock.png" width="400" alt="Glasses PIN screen: two digits entered as dots, the third digit 0 over a bar"> | <img src="docs/images/readme/phone-lock.png" width="170" alt="Phone page: glasses lock with Lock now and the two lock times"> |
| **Glasses screenshot.** A picture of what the glasses show, taken from the phone (Cuckoo › Settings › Developer). | | <img src="docs/images/readme/phone-screenshot.png" width="170" alt="Phone page: a sample picture taken from the left eye, with Save to Photos, Share and Delete"> |
| **Assistant and captions.** Your own AI model behind the glasses assistant, and live captions with translation. | | <img src="docs/images/readme/phone-captions.png" width="170" alt="Phone page: live captions in English and Chinese"> |

The glasses pictures are the screen of firmware 1.0.7.22.2 running in an emulator, with sample data, cut to the used part and coloured green. The phone pictures are simulator screenshots of the pages of C44 with sample data. The sample glasses behind the lock page have no head motion; firmware 1.0.7.22.2 supports it. None is a photo through the lens.

**Navigation is experimental and not for driving.** The glasses can lose the link, lag, show an old turn or go dark, so always go by the road itself.

In the RayNeo app, the floating Cuckoo button opens Cuckoo OS. It has three places:

- **Home** shows the glasses' status, a strip for anything running (a trip, the focus timer) and six tiles: Navigation, Camera remote, Focus timer, Music, Live captions and Recordings.
- **Glasses**, opened by tapping the status card, holds the battery and charge limit, the firmware, the menu and wheel, the dashboard (from C43 on), your mini-apps, Reminders, the text size on the glasses, and the lock.
- **Settings**, behind the gear, holds the assistant, voice, privacy and data, and the app's own language. Its last row opens **Developer**: logs, status pages, tests and labs.

A path such as Cuckoo › Glasses › Glasses lock starts on Home.

## Features

<a id="dashboard-board"></a>

### Dashboard board

The dashboard on the glasses is a board of pages. The built-in layout, described here, has six. The stock dashboard keeps running underneath it. How to arrange a layout of your own is in the [Dashboard guide](docs/dashboard.md).

- **Main**, the middle page, lays itself out from what applies now: a large pixel clock, the date and the glasses battery, then the next event, the top to-do, the next turn, a running timer or an event countdown, and small marks when the phone link is lost or a recording runs. An entry for tomorrow has "tmrw" before its title. The data comes from the phone's normal dashboard sync.
- **The song on Main.** From C44 and firmware 1.0.7.22.2 on, Main can also show the title of the song that plays on your iPhone, in any app, for as long as it plays and there is room. It is off until you turn on "Now playing" for Main under Cuckoo › Glasses › Dashboard and then tap "Send to glasses" there. The title comes over the iPhone's Bluetooth link. After a restart of the glasses it appears once RayNeo AI has connected; sometimes, and after a first pairing, only with the next notification.
- **The side pages.** Turn the knob one detent per page. To the left: eight tools, then four quick tiles. To the right: the to-do and schedule lists, eight row tiles, then the apps page. At the ends, one more step shows the brightness, and each step after it turns it down (left) or up (right).
- **Open a tile.** On a side page, a click marks a column, a row or a single tile. Turn to move the mark, and click again to go in or to open. On Main, a click opens the app list. **Hold** the knob 1 s to close a Cuckoo OS page you opened from the board and come back to it. Waking the glasses always lands on Main.
- The layout is built in. From C43 and firmware 1.0.7.22.1 on, you can change it on the phone under Cuckoo › Glasses › Dashboard.

<a id="notification-card-16px"></a>

### Notifications

- **A wider card** with a 16 px pixel font, square corners and five lines of text. The app name and the bell are dimmer than the message.
- **Long cards page with the knob,** one page per detent. Each later page starts with its number, as in "2» ". On a reply card the knob moves the reply choice. From firmware 1.0.7.22.2 on, a page such as Music that is open behind a card doesn't get the turn.
- **Cards that are gone are skipped.** A card still waiting its turn doesn't show once you have opened or cleared its notification on the phone.

<a id="music-controls"></a><a id="music-any-app"></a>

### Music

- **From any app.** The glasses read the playing song from the iPhone themselves, over the Bluetooth link they use for notifications. No sign-in is needed, and there is no off switch. After a restart of the glasses the song appears once RayNeo AI has connected; sometimes, and after a first pairing, only with the next notification.
- **When it opens.** The Music page comes up by itself when a song starts to play, unless you closed it or turned off "Show on glasses". A paused song doesn't open it. Opening Music on the glasses always shows the page.
- **When it goes dark.** "Screen timeout" is 30 s, 1 min or Never. From C43 on, with Never the page also goes dark after 1 min with nothing playing, and lights up again when a song plays. From firmware 1.0.7.22.2 on, a page whose time runs out under a notification card goes dark only once the card is gone.
- **Controls.** On the glasses' Music page, press the knob to pause or play, and turn it for the next or the previous song. The phone's Music page has the same buttons. The app that is playing decides which commands it accepts. The knob's commands go through the RayNeo app, so it must be running and connected; they may not work while the phone is locked and that app is in the background.
- **Synced lyrics** come from lrclib.net. "Lyrics lead" shows them up to 3 s earlier (0.5 s unless you change it).
- **Album covers** come from Apple's iTunes Search. A song with no sure match gets none, and neither does a podcast.

### Navigation

- **Turn by turn from Apple Maps:** the next turn, the distance and a small route sketch. The page says "No GPS" when the position is missing and "Off route" when you leave the route. From C44 on, at a motorway exit the arrow points straight ahead when neither Apple's words nor the route line settle the side; the exit's number still shows. With RayNeo AI in a language other than English or Chinese, exit numbers, roundabouts and road names don't show, and the page says "Follow the route" where the route line alone doesn't show a clear turn.
- **It comes back by itself** after a call, an assistant answer, another app or a fold, unless you closed it.
- **The map without a route** is meant to show the streets around you when you open Navigation on the glasses. It is off until you switch on Navigation › Options › Map without a route, and it needs RayNeo AI in front on the phone. Whether it appears on the glasses is untested. Map requests from glasses, in the page's ⋯ menu, says how far each request got.

### Focus timer, tuner and camera

- **Focus timer.** A Pomodoro timer of 5 to 120 minutes, with breaks of 5 or 15. It runs on the glasses, without the phone if need be, or on the phone alone. On the glasses, press to pause and hold to stop; a restart ends the session.
- **Tuner.** Play a string and the lens shows the note, and whether it is too low or too high. It fits guitar, four-string bass, ukulele, violin, mandolin and voice. It runs on the glasses alone and stores no sound ([details](docs/tuner-design.md)).
- **Camera remote.** The glasses show the iPhone's camera; press the knob for a photo, turn it to zoom. The phone must stay unlocked with the page open.

### Reminders

Cuckoo › Glasses › Reminders shows your Apple Reminders as the glasses' to-do list, in place of the RayNeo app's. Ticking a row on the glasses completes the reminder. It is off until you switch it on ([details and limits](docs/reminders.md)).

### Glasses lock

The glasses lock after they have been folded or left idle for a set time, and at every restart. You unlock them with a 4-digit PIN on the knob, or from the phone. While they are locked the display stays dark until you press the knob for the PIN screen, and no key, knob action or wake word starts anything. Lifelog goes on recording, and the paired phone can still start a recording. After wrong PINs the glasses show at the next unlock how many there were; from 1.0.7.22.1 on, that notice comes back at every unlock until you dismiss it on the glasses or on the phone, or the glasses restart.

With "Stay unlocked while worn" on, head motion keeps the glasses unlocked while you wear them, though they may still lock in some cases. The lock keeps a casual hand off your glasses; it is not built to resist a determined one. Set it up in Cuckoo › Glasses › Glasses lock ([design](docs/lock-design.md)).

### Battery and charge limit

- **Battery details** reads the two battery gauges when you open it: each temple's level, capacity, cycles, temperature, voltage and current.
- **Charge limit.** Choose 60 to 95 %, or 100 % for off, the default. Each side stops charging at that level and charges again once it shows less than the level minus 5. Nothing is written to the battery chips. The glasses forget the limit when they restart, and the phone sends it again on each connect. "Charge to full this time" charges to 100 % once.
- **Untested:** holding the limit for an hour or more, the limit in the charging case, plugging in at a low level, and charging again from below the level minus 5.

The rules and the limits are in the [battery design](docs/battery-design.md).

### Assistant, captions and recordings

- **Your own model.** Settings › Answer with lets your own model or a [Hermes agent](docs/hermes-setup.md) answer ordinary questions. A question that Hermes can't take now is kept on the phone and sent later. Commands such as adding a to-do stay with the RayNeo app. Each time the RayNeo app starts, the choice goes back to the RayNeo assistant.
- **Pause music** (Settings › Voice, on by default). A glasses wake pauses your music and resumes it after the answer, so the car doesn't switch to its call-quality voice path. After live captions or a recording the next answer can still make it switch.
- **Live captions** with translation run on the iPhone. They need iOS 26 and a module you build yourself ([how](ios-addon/local-translation/README.md)). Locking the phone stops them.
- **Recordings** shares the audio files that the RayNeo app prepares, and turns a transcript into Markdown. From C43 on, the copies of Lifelog audio made for sharing, exported Lifelog texts and transcripts saved as Markdown stay out of the phone's backups, so a new or restored phone won't have them.

### Mini-apps

Cuckoo › Glasses › My apps puts small pages built with the [app SDK](docs/DEVELOPER_ECOSYSTEM.md) on the glasses. The [app gallery](app-gallery/README.md) has 20 templates. The SDK's dashboard cards, which you lay out yourself, are switched off in the current phone build.

### Menu, text and look

- **Menu.** Cuckoo › Glasses › Menu and wheel sets the layout: one app at a time, or a grid of two or three rows. From firmware 1.0.7.22.2 on, with one app at a time, a line under Music, Pomodoro and Cuckoo Nav says what runs: the song, the time left or the way left, or that the phone is not connected. "Fast turns" makes a fast turn go further in long lists. The wheel goes on from the last app to the first; a fast turn stops at the end, and the next turn goes on. RayNeo's nine apps have our icons; Muse and plug-ins keep their own pictures.
- **Language.** Our pages on the glasses, trip words, street names and Cuckoo's music lines follow the language that RayNeo AI sets for the glasses.
- **Pixel text.** Labels, menus, lists and titles use pixel fonts for Latin, Greek, Cyrillic, common simplified Chinese and, from firmware 1.0.7.22.2 on, common signs such as € ≈ ≤ ✓ ①. Other characters, such as kana, Hangul and rarer hanzi, draw in RayNeo's fonts. Characters that no font has, such as most emoji, draw as boxes, as on RayNeo's own firmware. The teleprompter's text stays in RayNeo's fonts.
- **Text size.** Cuckoo › Glasses › Text size sets RayNeo's pages to Small or Medium (the default).

<a id="do-not-disturb"></a>

- **Do Not Disturb** has our moon, a ring that fills while you hold the knob to leave, and the pixel font. This applies in English, Simplified Chinese, Spanish, French and Italian; other languages keep RayNeo's look.
- **With Lifelog on.** The Cuckoo OS pages also open while RayNeo's All-day Lifelog records in the background. They still wait while another app is in front or the assistant is active.

<a id="flash-copy"></a>

### Recovery and developer tools

- **Recovery backup.** After each confirmed update the glasses renew their recovery backup from it, and can fall back to it when a later update fails. Glasses runtime shows its state from names, sizes and first bytes; the [computer tool](tools/flash-dump/README.md) checks the contents.
- **Flash copy** copies the glasses' flash memory to your phone, read-only, so that the tool can check it. Personal data is copied only if you add it. It is not a backup you can restore. **Make no recording and no call while a copy runs:** what happens then is untested ([details](docs/flash-dump-design.md)).
- **Crash record** fetches the text the glasses saved at their last crash. Nothing is uploaded.
- **Wire log** records what the RayNeo app and the glasses send each other. It can hold message contents and device IDs, so share it only privately.
- **Glasses shell** runs a fixed set of read-only commands on the glasses.
- **Heading test** shows which way the glasses think you look, next to the phone's own compass.
- **Glasses screenshot** takes a picture of what the glasses draw for one eye, right away or after 5 seconds. It needs C44, firmware 1.0.7.22.2 and a display that is on. A picture can show private text; the last one is deleted from your phone after 24 hours, or when the app next runs after that, and nothing is uploaded ([details](docs/screenshot-design.md)).

All of these are under Cuckoo › Settings › Developer.

### If something goes wrong

A boot guard watches the board, the notification card's look and paging, music from any app and our Do Not Disturb look. If the glasses restart within 15 minutes of starting, three times running, it turns these off and RayNeo's own pages take their place; they get a try back later. From 1.0.7.22.1 on, a dashboard layout that you sent goes first: after three such starts the glasses set it aside and use the built-in one, and only if the next start ends as early too do they turn the rest off ([details](docs/dashboard.md#after-repeated-restarts)). You can also bring this about by hand: follow the [exact steps](ios-addon/RELEASE.md#turning-our-pages-off-by-hand), and never press the knob several times before you hold it. Five presses and a hold is RayNeo's gesture for the factory reset. By its code the firmware ignores the gesture, but that is untested, so don't count on it. The guard doesn't cover the first 30 seconds or so after a start. What the glasses do when an update fails is in [recovery.md](docs/recovery.md).

## Before you flash

- Flashing can leave the glasses unusable. Recovery is not guaranteed. You flash at your own risk.
- Follow [OTA.md](ios-addon/OTA.md). Flash only the ZIPs that the [release record](ios-addon/RELEASE.md) lists for the current pair, and only if the SHA-256 matches. Never flash a ZIP listed under [Never flash these](ios-addon/RELEASE.md#never-flash-these).
- Going back to an older Strix OS version is untested.
- Keep RayNeo Auto Update and AI updates off.
- Install every new build over the existing RayNeo app. Never delete it: that wipes the pairing and the flash gate's state.
- Do not use a phone build older than the one released with your firmware. The release record names the pairs that work.
- Never change a version, hash or authorization check to get past a refusal.

<a id="ios-原厂砸壳-ipa-下载"></a>

## Build

You need your own decrypted copy of the RayNeo AI version named under [Current pair](#current-pair), which the build runs in. You also need your own signing setup and a `package.env` file outside the repo. The scripts find that file through `$TURBO_INPUTS`. None of these commands touches a device.

1. Run the check for each commit: `bash scripts/turbo-gate.sh`. It skips the firmware or phone checks when a recorded pass had the same inputs.
2. Before packaging, run every check with no cache: `bash scripts/turbo-gate.sh --candidate`. For a release, `--release` adds the release-only firmware checks and a pass over every preview screen.
3. Build and sign the phone build, with its number in place of `cN`: `bash scripts/turbo-package.sh --host 1037-full --release cN --wire-log <label>`. It signs only a clean commit: one that step 2 passed on, as the last run of the check, or the checkout of the release's tag `app/cN`. The package goes to `$TURBO_INPUTS/package`; copy an earlier one from there to a `signed-*` folder beside it first, because the script does not replace a package that has no copy.
4. Install the IPA over the existing app yourself. Then flash with [OTA.md](ios-addon/OTA.md).

<a id="让-claude-code--codex-帮你接入"></a>

## Use a coding assistant

You can hand this repo to Claude Code or Codex and let it run the checks and the build. Read [docs/AI_SETUP.md](docs/AI_SETUP.md) first. Coding agents must follow [AGENTS.md](AGENTS.md).

Copy this prompt:

```text
Help me build Cuckoo OS from this repository, for personal non-commercial use.
Read README.md, AGENTS.md and docs/AI_SETUP.md first.
Check my tools and any uncommitted changes. Do not overwrite or reset anything.
Use the repo's own scripts: run scripts/turbo-gate.sh, then build the current phone release with scripts/turbo-package.sh as the Build section of README.md says.
If an input does not match its pinned version or hash, stop and tell me what is missing. Never change a check to get past it.
Do not install the app, flash the glasses or delete any app. I do those myself.
I enter keys and signing passwords myself. Never ask for them in chat, and never commit them.
At the end, report what passed, what failed and what was not run. A passing build does not mean it works on the glasses.
```

## Where to go next

- [OTA.md](ios-addon/OTA.md): flash the current pair, and what to do if the gate refuses.
- [RELEASE.md](ios-addon/RELEASE.md): the release record, with every hash, the known limits and the way back.
- [firmware/README.md](firmware/README.md): the firmware tree, its build, pins and gate. What the lock does is in [docs/lock-design.md](docs/lock-design.md).
- [Addon README](ios-addon/README.md): the phone addon, its build and its test groups.
- [docs/README.md](docs/README.md): the index of all other docs, including the developer SDK and the design system.

## Repository layout

| Path | Contents |
|---|---|
| `ios-addon/` | The iOS addon: build, packaging, tests and the flash guide |
| `firmware/` | The patched glasses firmware, one tree; the release label is in `firmware/RELEASE` |
| `firmware-research/` | Stock Strix OS 1.0.5.5 and 1.0.5.12 ZIPs used by the firmware tools and tests and by rebuilds of earlier releases, and the stock addresses behind the recovery backup, with a script that checks them |
| `dashboard-service/`, `app-gallery/`, `skills/` | The dashboard and mini-app SDK, 20 app templates, and an agent skill |
| `scripts/` | The check gate, packaging and the source audit |
| `tools/` | Offline analysis tools |
| `docs/` | User and developer docs |

<a id="隐私与许可"></a>

## Privacy and license

Your keys stay in your own iPhone keychain. The assistant's speech recognition stays with the RayNeo app and may use its cloud. When your own model or Hermes answers, the recognized text goes to the service you set up, not the audio. Your own model also gets the recent conversation, what you wrote under About me, and the text of a transcript when you clean it up. With Web search on, your model's search terms go to TinyFish. The lyrics lookup sends the song's title, artist and duration to lrclib.net, and the cover lookup sends the title, the artist and your phone's region to Apple; each has its own switch, and from C43 on neither is sent while "Show on glasses" is off and the Music page is closed or the app is in the background. Routes come from Apple Maps. Street maps come from OpenFreeMap, for the area along your route or around you, each only after you allow it. Releases contain no personal recordings, chats, credentials, logs or signing keys.

Original code is under the [PolyForm Noncommercial License 1.0.0](LICENSE). Commercial use or paid distribution needs permission. Earlier MIT grants are not revoked; see [docs/LICENSING.md](docs/LICENSING.md). Third-party components keep their own licenses; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). The pixel font tables in the glasses firmware are made from Fusion Pixel Font and GNU Unifont; both stay under the SIL Open Font License 1.1. RayNeo's own app and firmware stay RayNeo's.

This project is not affiliated with RayNeo.
