# media_wirelog.py

Offline decoder for the music records of TMG24 and later firmware in phone wire-log captures (`wirelog-*.jsonl`). Python 3 stdlib only, no network.

    python3 -I media_wirelog.py [--text] PATH...

PATH is a capture file or a directory (its `wirelog-*.jsonl` files, by name). Records are sorted by `seq` within each file;
files are taken in order.

It walks every record for `{"$hex": ...}` byte fields under a `payload` or `data` key and decodes:

- TMN1 uplink records (business 15, cmd `turbo_media_v1`, the exact `tmn_uplink` bytes or any PB envelope with field 3 JSON):
  STATE, TRACK, TITLE / ARTIST / ALBUM pages. A record that is ours but fails CRC or validation prints `BAD <reason>`.
- `TMS:` / `TMR:` switch carriers (TMQ1 including op 2 counter requests, TMR1, and TMC1 counter pages with each word named as in media_codec.h TMC_W_*,
  pages 0 to 15; firmware before TMG25 answers the pages below the `pages` its replies carry (11 or 13 on TMG24 builds), TMG25 adds page 13, the remote-command words `rc`, `rc_list`, `rc_counts`, `rc_last`;
  firmware with the wake-up measurement adds pages 14 and 15, `eu_kinds`, `eu_same`, `eu_groups`, `ancs_events`, `uplink`, `uplink_fast_ms`, `dark_ticks`, `dark_ms`).
- TMG25 remote commands, TMQ1 and TMR1 op 3: `tx TMS remote req= cmd= origin=` (the AMS RemoteCommandID by name, `probe` for 0xff;
  origin `phone`, `lens`, or `none` for the probe) and `rx TMR remote ... result= status= flags= supported= live=`, results 5 to 11 by name
  (`stale`, `not_ready`, `write_failed`, `unsupported`, `no_answer`, `busy`, `late`). Records the codec would refuse (a command with the wrong
  origin, a reserved byte set) print `BAD invalid`.
- `native.note` records of kind `media.tms` (the addon's own TMS: sends, `tx TMS ... src=note`; an op 3 note carries its command and origin)
  and `media.counters` (each counter page the phone took, `rx TMC1 ... src=note`).

One line per item: `seq wall dir kind fields...`, then a `summary` line (counts per kind, bad records, TMS sent,
TMR replies, replies with no matching TMS request, skipped lines, and byte fields that were cut short in the log).

The default output never prints title, artist or album text, only page numbers and byte counts. `--text` also joins
each set's pages (UTF-8 can straddle pages) and prints the fields, for local reading only. A set is a TRACK and the pages
of its generation that follow it in the same file: the generation restarts at every glasses boot, so pages never join
across files or across a later TRACK of the same generation.

From C41 on, a log no longer holds these pages: a title, artist or album record is written as its envelope with the first 12
bytes of the record (`record`). The tool finds the STATE and TRACK records in such a log, but no pages, and `--text` has nothing
to join. Older logs work as before.

Self-test: `python3 -I tests.py`. It compiles a small generator against `ios-addon/media_codec.c` (set `MEDIA_CODEC_DIR`
to point elsewhere) and builds synthetic captures from its output; nothing comes from a real capture.
