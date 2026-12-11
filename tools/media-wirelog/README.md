# media_wirelog.py

Offline decoder for the TMG24 music records in phone wire-log captures (`wirelog-*.jsonl`). Python 3 stdlib only, no network.

    python3 -I media_wirelog.py [--text] PATH...

PATH is a capture file or a directory (its `wirelog-*.jsonl` files, by name). Records are sorted by `seq` within each file;
files are taken in order.

It walks every record for `{"$hex": ...}` byte fields under a `payload` or `data` key and decodes:

- TMN1 uplink records (business 15, cmd `turbo_media_v1`, the exact `tmn_uplink` bytes or any PB envelope with field 3 JSON):
  STATE, TRACK, TITLE / ARTIST / ALBUM pages. A record that is ours but fails CRC or validation prints `BAD <reason>`.
- `TMS:` / `TMR:` switch carriers (TMQ1 including op 2 counter requests, TMR1, and TMC1 counter pages with each word named as in media_codec.h TMC_W_*).
- `native.note` records of kind `media.tms` (the addon's own TMS: sends, `tx TMS ... src=note`) and `media.counters` (each counter page the phone took, `rx TMC1 ... src=note`).

One line per item: `seq wall dir kind fields...`, then a `summary` line (counts per kind, bad records, TMS sent,
TMR replies, replies with no matching TMS request, skipped lines, and byte fields that were cut short in the log).

The default output never prints title, artist or album text, only page numbers and byte counts. `--text` also joins
each set's pages (UTF-8 can straddle pages) and prints the fields, for local reading only. A set is a TRACK and the pages
of its generation that follow it in the same file: the generation restarts at every glasses boot, so pages never join
across files or across a later TRACK of the same generation.

Self-test: `python3 -I tests.py`. It compiles a small generator against `ios-addon/media_codec.c` (set `MEDIA_CODEC_DIR`
to point elsewhere) and builds synthetic captures from its output; nothing comes from a real capture.
