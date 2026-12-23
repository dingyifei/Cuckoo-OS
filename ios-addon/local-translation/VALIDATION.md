# What the tests cover

`python3 ios-addon/local-translation/test.py` runs on a Mac with synthetic data; the gate runs it at `--release`. It uses no microphone, account, network or device. It covers:

- Captions, in Swift 6 mode: keeping source and translation apart, deduplication, bounded buffers, UTF-8 display, merging of pre-translations, one translation task at a time, final segments first, and stopping on a backlog.
- Audio, with synthetic silence through the app's own audio callback: resampling from 16 kHz mono and 48 kHz stereo, stop and restart, and rejection of late callbacks.
- Lens sync, in Objective-C under ASAN and UBSAN: the caption SID and its receipt, not taking over an official session, the 0.5 second / 384 byte / 20 minute limits, and the unchanged navigation limits of 3 seconds / 4 minutes.
- Packaging: an addon built with the translation entry needs both the module and the models, and an addon without the entry refuses them.

The Hy-MT engine has test programs of its own in `src/` (`HyMTBridgeTests.cpp`, `HyMTTranslationTests.swift`), which need the model; `test.py` does not run them.

## What they do not cover

- Recognition accuracy and translation quality.
- Speed, heat, memory and leaks on a phone, above all in long runs.
- Signing, installing, audio routing, the Apple language packs, AirPods and the display on the glasses.

The 320 ms model chunk, the 500 ms send interval and processing times on a Mac are not the latency from speech to lens.

The build shows compiler warnings from FluidAudio code that this module does not use, and deprecation warnings from the host. A build that passes does not mean that all third-party code is free of risk.
