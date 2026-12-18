# Tuner on the glasses: design

Status: written, not built into an image yet. The detector, the microphone session, the page, the menu tile and the two hooks are in the firmware tree for stock 1.0.7.22, with host tests. Nothing here has run on the emulator or on glasses.

Base: stock 1.0.7.22. Everything runs on the glasses; the phone can be off.

## What it does

Open Tuner from the menu and play a string. The lens shows the note, a dot that is left of the mark when the string is too low and right of it when it is too high, and one or two words. In tune, the dot becomes a bar on the mark. It knows every note from 38.8 Hz to about 1,200 Hz, so it fits guitar, four-string bass, ukulele, violin, mandolin and voice, with no list of instruments to choose from.

## The page

Board: `docs/design-system/screens/LensTuner.dc.html`. Every number is in `tuner_show.h`. The page is 540 x 180, the dot moves 4 px per cent, and about 1 % of the lens is lit.

| Band | What | Style |
|---|---|---|
| T | One short line of words, centred | 20 px, high; full when in tune; mid when held |
| M | The bar: a line from 50 cents too low to 50 too high (408 x 4), two 2 x 8 ticks at its middle, and on it the dot, 8 x 8, or in tune a 24 x 8 bar | line track, ticks mid (full in tune), dot full (mid when held) |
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

For the messages about the microphone the bar and the note are gone; only the words are on the lens. The drawing (`tuner_view.c`) makes its pictures once, when the page opens, and afterwards only moves the mark and swaps pointers, so nothing can be seen half drawn.

The tile is called Tuner (调音器), is the fifth of our seven module tiles and can be hidden like the others. Sharps are written with # (F#). A note's name stays until the string is 60 cents away, so it doesn't flicker half way between two notes. A different note must be read twice (30 ms more), so going from one string to the next takes up to 123 ms.

Knob: a turn moves A4 by 1 Hz, 430 to 450; it is 440 again at the next start and is not stored. A press or back closes the page. The screen stays on while a string is heard, also while the page asks to mute the other strings, and for 30 s after. In silence the glasses' own screen timeout (15 s) follows, and the page closes with the screen, about 45 s after the last string. Turning the knob only starts that timeout again. While something else keeps the screen on, such as strings without a name, three minutes without a named note close the page.

## The microphone

Stock has one kind of microphone session that takes turns with everything else, "algo record". Its focus thread decides who has the microphone. The tuner uses that session as it is and changes two calls inside it (`firmware/trampolines.S`). Each hook first looks at the callback that stock stored for the session. If it isn't the tuner's, the hook runs the stock call with the registers as they came and does nothing else. So with the tuner closed, stock does what it did.

1. `Call site algo_mode`, 0x108e405c: where the focus thread reads the microphone mode in force, to remember it, just before it sets the one of the session that starts. The session was opened with mode 0, because stock refuses a mode it has no format text for. For the tuner the hook writes mode 9 into the session's mode byte, and puts our own format text in r4, which stock hands to the recorder a few instructions later: plain 16-bit samples of one microphone in blocks of 480 bytes (15 ms), instead of Opus. Stock then sets the mode from that byte itself. **The byte matters at the end too:** stock puts the earlier mode back only while the mode in force is still the session's byte (0x108e3afe). A hook that set the mode without the byte would leave the glasses in mode 9.
2. `Call site algo_reader`, 0x108e3cec: the first question of stock's reader loop, "is the session stopping?". Stock's own code has waited for the start by then. For the tuner the hook runs `tu_session_read` on that thread instead of the loop, which expects Opus packets with a length in front. Then it goes to the end of stock's loop, which stores the result and, after an error, tells the focus thread. The thread has 4 KB of stack; ours uses about 600 bytes of it at most, by the compiler's numbers.

An earlier draft hooked the entries of two functions. The entry of the first, 0x108e38a8, can't be pinned by this tree's rule for stock bytes (constants in front of it make every decode miss it), and the call sites need no displaced stock code.

A mode above 8 makes stock choose the plain left microphone (stream 0x3a): no noise reduction, which would take a steady tone for noise, and no licence check of that algorithm. The addresses, with their pinned bytes, are in `firmware/link.ld` and the `newOnly` part of `firmware/build-inputs.json`; `firmware/tests/tuner_stock_test.py` reads the facts above from the stock image.

**Threads.** The UI thread opens, closes and polls. The focus thread opens the recorder and sends events. The reader thread (stock's, priority 223) reads 15 ms at a time and runs the detector, 2 to 3 ms of every 30 and at most about 6 (estimate). Results cross as one 32-bit word.

**Taking turns.** Not at the same time as the assistant or Life Log. Both hold the wake word's audio focus; stock tells that holder to stop before an algo record session starts, remembers how it was opened (Life Log's mode included), and opens it again when no one else has the microphone. So while the tuner is open, "Hey RayNeo" isn't heard and Life Log has a gap. The other way round, the assistant, a recording, captions and a translation all make stock stop the tuner. If one of them already has the microphone, stock refuses the tuner, except the wake word and Life Log, which give way. Music on the phone goes on.

## How the page can end

The page never frees its session itself. It calls `tu_session_close`, removes its drawing, and its timer calls `tu_session_poll` until that returns true: stock has joined the reader and sent its last event, and the sound is wiped. Opening the tuner again waits for that.

| End | What happens |
|---|---|
| Press, back | close |
| Glasses folded, lock, screen off, another app or page, the menu object destroyed | the menu's hidden and destroyed callbacks and the timer's "still ours" test call close, as on the Focus page |
| The assistant or a recording wants the microphone | stock stops it and sends TAKEN; the page closes when the other one is on the lens, else it says so |
| It is already in use | REFUSED; the page says so |
| Microphone switch off, before or during | never opened, or close; the page says so |
| Read error, no answer in 6 s, no sample for 6 s | FAILED or close; the page says so |
| Silence for about 45 s | the screen goes off (30 s held by the tuner, then stock's 15 s), and the page closes with it |
| No named note for 3 minutes with the screen on, or open for 20 | close |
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

## The menu file

A seventh module tile changes what the menu file means, so its version rises to 4 and it has its own pair of files on the glasses (`turbo_tiles_v4_0.cfg`, `_1.cfg`). The version 3 files stay as they are for a way back. The glasses read them until the menu is first changed under version 4: your order and what you have hidden stay, and the tuner comes last. Without a good file of either version the menu is in its standard order with nothing hidden. The phone's Menu page must know version 4; an app that knows only 1 to 3 can't read or change the order.

## Still to check

On the emulator: that the tile opens the page, what it looks like in both languages and menu sizes, that mode 9 gives samples, and that the assistant and Life Log work as before while the tuner is closed and after it was open.

On the glasses: that blocks of 480 bytes (15 ms) are accepted (stock asks for 15 ms only with five microphones, and for 60 ms with one; with 60 ms the delay is about 120 ms), the level of the left microphone with a guitar, whether a string that still rings gets in the way, whether speech brings the words about muting too often, that the wake word and Life Log come back after each kind of end, and the assistant's button while the tuner is open.
