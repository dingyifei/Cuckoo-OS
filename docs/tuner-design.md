# Tuner on the glasses: design

Status: proposed. The pitch detector, the microphone session and the page's logic are in `firmware/src/tuner-v1/` with host tests. They are **not linked into the firmware**: the page's drawing code, the menu tile and the two hooks below are still to be written. Nothing here was tried on glasses.

Base: stock 1.0.7.22. Everything runs on the glasses; the phone can be off.

## What it does

Open Tuner from the menu and play a string. The lens shows the note, a dot that is left of the mark when the string is too low and right of it when it is too high, and one or two words. In tune, the dot becomes a bar on the mark. It knows every note from 38.8 Hz to about 1,200 Hz, so it fits guitar, four-string bass, ukulele, violin, mandolin and voice, with no list of instruments to choose from.

## The page

Board: `docs/design-system/screens/LensTuner.dc.html`. Every number is in `tuner_show.h`. The page is 540 x 180, the dot moves 4 px per cent, and about 1 % of the lens is lit.

| Band | What | Style |
|---|---|---|
| T | One short line of words, centred | 20 px, high; full when in tune; mid when held |
| M | Marks at 0 (two 2 x 8 ticks), ±25 and ±50 cents (2 x 2); the dot, 8 x 8 | ticks mid, others track, dot full |
| B | The note, centred, with its octave beside it | 48 px full, octave 20 px mid |

| State | Words | Chinese |
|---|---|---|
| Listening, nothing heard | Play a string | 弹一根弦 |
| Below the note | Too low | 偏低 |
| Above the note | Too high | 偏高 |
| Within 2.5 cents for 90 ms, until it is 4 cents off | In tune | 音准 |
| The string has stopped (2 s) | the last words, darker | |
| More than one string sounds for 0.3 s, also one that still rings | Mute the other strings | 闷住其他弦 |
| The assistant, a recording, captions or a translation has the microphone | The microphone is in use | 麦克风正在使用 |
| Its switch in the RayNeo app is off | The microphone is switched off | 麦克风已关闭 |
| It did not start, or stopped by itself | The microphone did not start | 麦克风没有启动 |
| The knob was turned (3 s) | A4 = 442 Hz | A4 = 442 Hz |

The tile is called Tuner (调音器). Sharps are written with # (F#). A note's name stays until the string is 60 cents away, so it doesn't flicker half way between two notes. A different note must be read twice (30 ms more), so going from one string to the next takes up to 123 ms.

Knob: a turn moves A4 by 1 Hz, 430 to 450; it is 440 again at the next start and is not stored. A press or back closes the page. The screen stays on while a string is heard and for 30 s after.

## The microphone

Stock has one kind of microphone session that takes turns with everything else, "algo record". Its focus thread decides who has the microphone. The tuner uses that session as it is, and changes two things for a new mode, 9:

1. `algo_options` (0x108e38a8, entry, `80b500af`): for mode 9 return our own format text, plain 16-bit samples of one microphone in blocks of 480 bytes (15 ms), instead of Opus. Other modes run stock. **The hook must keep r1, r2 and r3:** the caller at 0x108e4284 reads r1 and r2 after the call without loading them again.
2. `algo_reader` (0x108e3cb8, entry, `2de9f04f`): when the session's mode byte is 9, run `tu_session_read` on that thread instead of stock's reader, which expects Opus packets with a length in front. On an error it posts message 25 with the session number, as stock's reader does. The thread has 4 KB of stack.

A mode above 8 makes stock choose the plain left microphone (stream 0x3a): no noise reduction, which would take a steady tone for noise, and no licence check of that algorithm. Stock puts the earlier mode back when the session ends.

Symbols for `link.ld` (Thumb): open 0x108e4275, close 0x108e43b1, stopped 0x108e39a1, recorder read 0x1095760b, post to the focus thread 0x108e3bfd, microphone switch 0x105b9695. Session data: recorder 0x19e5260c, result 0x19e52610, context 0x19e52618, mode 0x19e52624, session number 0x19e52628.

**Threads.** The UI thread opens, closes and polls. The focus thread opens the recorder and sends events. The reader thread (stock's, priority 223) reads 15 ms at a time and runs the detector, 2 to 3 ms of every 30 and at most about 6 (estimate). Results cross as one 32-bit word.

**Taking turns.** Not at the same time as the assistant or Life Log. Both hold the wake word's audio focus; stock tells that holder to stop before an algo record session starts, remembers how it was opened (Life Log's mode included), and opens it again when no one else has the microphone. So while the tuner is open, "Hey RayNeo" isn't heard and Life Log has a gap. The other way round, the assistant, a recording, captions and a translation all make stock stop the tuner. If one of them already has the microphone, stock refuses the tuner, except the wake word and Life Log, which give way. Music on the phone goes on.

## How the page can end

The page never frees its session itself. It calls `tu_session_close`, removes its drawing, and its timer calls `tu_session_poll` until that returns true: stock has joined the reader and sent its last event, and the sound is wiped. Opening the tuner again waits for that.

| End | What happens |
|---|---|
| Press, back | close |
| Glasses folded, lock, screen off, another app or page, the menu object destroyed | the menu's hidden and destroyed callbacks and the timer's "still ours" test call close, as on the Focus page |
| The assistant or a recording wants the microphone | stock stops it and sends TAKEN; the page closes |
| It is already in use | REFUSED; the page says so |
| Microphone switch off, before or during | never opened, or close; the page says so |
| Read error, no answer in 6 s, no sample for 6 s | FAILED or close; the page says so |
| No note for 3 minutes, or open for 20 | close |
| Closed before it was open | stock drops the request; the microphone never opens |
| Stock's stop fails, or the request is lost | asked again every 0.5 s; the memory stays until it worked |
| Power off, restart | nothing is stored; the next start finds no session |

Stock's own wait can be long: if the recorder hangs, its stop waits for the reader up to 5 s, and the assistant waits with it. That is so for every stock recording.

## Privacy

Samples live in one block of memory (3.5 KB, the last 64 ms) that is overwritten all the time and filled with zeros at the end. No sound is stored, logged or sent. Readings aren't either. `firmware/tests/tuner_private_test.py` fails when a file in `tuner-v1` names a file, flash, log or phone function or a global that can be written.

## Accuracy

Measured on the Python twin of the detector (`firmware/tests/tuner_model.py`, the same integers), with made-up strings and no recording.

| | Result |
|---|---|
| Six guitar strings, ±50 cents, eight mixtures of harmonics, also no fundamental at all | within 0.3 cents in a quiet room, 0.7 with noise 30 dB below, 2.0 with noise 20 dB below |
| Stiff strings (harmonics that are sharp) | up to 1.1 cents sharp |
| From the pluck to a reading that stays within 2 cents, after silence | 93 ms at most (low E), 53 ms for B and high E |
| From the pluck to the new name, while the last note is still shown | 123 ms at most, over the target of 100 |
| Six strings plucked from low to high, none muted, each 14 dB quieter at the next pluck | every one named, at most 2.4 cents off |
| The same, each only 7 dB quieter at the next pluck | from the second string on no name: "Mute the other strings". With 10 dB, some strings are named |
| Silence, noise | no note |
| Low E of a bass | right name; within 1 cent in a quiet room, up to 5 in noise |

Two open strings together, all 15 pairs (2,160 readings a row):

| Lower string | Higher string | No note | A note nobody plays | The louder one is off by |
|---|---|---|---|---|
| loud | as loud | 80 % | 0 | half of the readings more than 5.7 cents, at most 33 |
| loud | 6 dB quieter | 61 % | 0 (once in 720 in another run) | 95 % within 10.3 cents, at most 21 |
| loud | 14 dB quieter | 0 | 0 | 95 % within 2.4 cents, at most 10 |
| 6 dB quieter | loud | 80 % | 0.4 % | the rest name the lower string |
| 14 dB quieter | loud | 27 %, and 4 % name the lower string | 0 | 95 % within 2.0 cents, at most 6.6 |
| 20 dB quieter | loud | 1 % | 0 | at most 1.8 cents |

Limits:

- **A string that still rings.** The tuner needs the last string to be about 14 dB quieter than the new one, and the reading is only as good as the table says. How long real strings ring at the glasses isn't measured. Muting the other strings always helps, and the page says so when it can't name the note.
- Strings an octave, a twelfth or two octaves apart (E-E, E-B, A-E): the lower name stays until the lower string is 14 to 20 dB quieter.
- A string without even harmonics is named when its fundamental is at most 12 dB below the third harmonic. With a weaker one the page asks to mute the other strings, or names the third harmonic (D, G and B strings at 20 dB). A string whose odd harmonics are all 12 dB or more below the second asks the same, or reads an octave too high.
- Two strings a whole tone apart, equally loud (G and A of a ukulele, struck together), can read as the note between them.
- Speech can bring "Mute the other strings" too.
- A hum of 50 or 60 Hz reads as a low note. Notes above about 1,200 Hz read an octave too low.

Cost: 74,000 multiply-adds for a typical reading and 154,000 for the worst of 40,000 random ones, plus 7,700 for the filter; 33 readings a second. That is 2.7 million a second, at worst 5.4 million: an estimated 12 to 21 million cycles (6 to 11 % of the 192 MHz that stock sets for every recording), at worst 25 to 41 million (13 to 21 %).

## Still to write

1. The page's drawing and service code, after the Focus page's pattern: one service found through the timer list, no memory at start-up, a failed allocation shows nothing.
2. The two hooks, the symbols and the sources in `build-inputs.json`, then a repin. The files in `tuner-v1` already change the build's input hash.
3. The tile: a seventh module tile raises the menu file's version, so the phone's Menu page changes with it.
4. Device checks: that mode 9 gives samples at all, that blocks of 480 bytes (15 ms) are accepted (stock asks for 15 ms only with five microphones, and for 60 ms with one; with 60 ms the delay is about 120 ms), the level of the left microphone with a guitar, whether a string that still rings gets in the way, whether speech brings the words about muting too often, that the wake word and Life Log come back after each kind of end, and the assistant's button while the tuner is open.
