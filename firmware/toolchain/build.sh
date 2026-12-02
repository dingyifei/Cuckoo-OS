#!/usr/bin/env bash
# Builds the firmware tree with build.py in the pinned toolchain container (run.sh).
# Usage: firmware/toolchain/build.sh OUT [--repin|--compile-only]
#   OUT: a directory that does not exist yet; build.py writes the ZIP, audit.json and the rest there, as on the host.
# Needs TURBO_INPUTS (the inputs folder) and Docker (OrbStack). The stock ZIP is the tree's own (build.py --show).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P); fw=$(dirname "$here")
[[ -n ${TURBO_INPUTS:-} && -d ${TURBO_INPUTS:-} ]] || { echo 'build.sh: set TURBO_INPUTS to the inputs folder' >&2; exit 2; }
[[ $# -ge 1 ]] || { echo 'usage: build.sh OUT [--repin|--compile-only]' >&2; exit 2; }
out=$1; shift
[[ ! -e $out ]] || { echo "build.sh: $out exists; choose a fresh output directory" >&2; exit 2; }
stock=$(python3 -I "$fw/build.py" --show stock-zip)
mkdir -p "$(dirname "$out")"; parent=$(cd "$(dirname "$out")" && pwd); out=$parent/$(basename "$out")
exec bash "$here/run.sh" --ro "$stock" --rw "$parent" -- \
  python3 -I "$fw/build.py" --stock "$stock" --llvm-bin /opt/llvm/bin --out "$out" "$@"
