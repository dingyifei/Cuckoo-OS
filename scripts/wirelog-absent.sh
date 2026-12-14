#!/bin/bash
# Fails when the addon carries the wire log recorder (TIO_WIRE_LOG=1). The gate runs it
# on the default build and turbo-package.sh on any build made without --wire-log.
# nm's output is read into a variable first: `nm | grep -q` under pipefail reports the
# SIGPIPE nm gets when grep stops at the first match, so a match would read as a pass.
set -euo pipefail
[[ $# == 1 && -f $1 ]] || { echo 'Usage: wirelog-absent.sh <dylib>' >&2; exit 2; }
symbols=$(nm "$1")
if grep -q 'WireLog' <<<"$symbols"; then echo 'Unexpected wire log symbol in a build without the wire log' >&2; exit 1; fi
if grep -aFq 'turbo-wirelog' "$1"; then echo 'Unexpected wire log string in a build without the wire log' >&2; exit 1; fi
# The music feed rows and the TMS: note (MediaRuntime.m, MusicUI.m) exist only in wire-log builds: none of their labels (TMG25:
# the remote link's row and counter page 13's row too).
for text in 'Music feed (wire log build)' 'Feed latch' 'Feed status asks' 'Feed records' 'Feed last record' 'Feed songs' \
            'Feed switch requests' 'Feed last reply' 'media.tms' 'from status bit 15' 'waiting for link-up' \
            'Feed glasses' 'media.counters' 'firmware without counters' 'AMS never started' 'Feed controls' 'no remote commands'; do
  if grep -aFq "$text" "$1"; then echo "Unexpected wire log string in a build without the wire log: $text" >&2; exit 1; fi
done
echo 'no wire log'
