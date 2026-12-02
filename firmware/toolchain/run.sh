#!/usr/bin/env bash
# Runs a command in the pinned firmware toolchain container (Docker Compose under OrbStack: compose.yaml, Dockerfile).
# Usage:
#   firmware/toolchain/run.sh [--pins BUILD_INPUTS_JSON] [--ro PATH]... [--rw DIR]... -- CMD [ARG...]
#   firmware/toolchain/run.sh [--pins BUILD_INPUTS_JSON] --ensure
# The repository and $TURBO_INPUTS (when set) are mounted read-only at their own paths, each --ro PATH read-only and
# each --rw DIR read-write, so host paths work unchanged in the container. clang, ld.lld, llvm-nm and llvm-objcopy are
# in /opt/llvm/bin: give build.py and the firmware tests --llvm-bin /opt/llvm/bin. The container has no network.
# The image is the one build-inputs.json "toolchainImage" pins (tools/toolchain_check.py spec); --pins takes the LLVM
# version from another build-inputs.json, as the gate's fw-reproduce does for a released tag. A missing image is built
# first, and that is the only step that needs the network. Before CMD runs, the image's /opt/llvm/toolchain.json and its
# clang and ld.lld version strings are checked against the pin; any difference fails, and CMD does not run.
# --ensure builds the image if needed, checks it and prints "IMAGE_TAG IMAGE_ID".
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P); fw=$(dirname "$here"); repo=$(dirname "$fw")
usage() { echo 'usage: run.sh [--pins FILE] [--ro PATH]... [--rw DIR]... (-- CMD [ARG...] | --ensure)' >&2; exit 2; }
pins=; ensure=0; mounts=()
# Mounts PATH at its own path, as given (made absolute) and resolved, so either spelling works inside.
add_mount() {
  local path=$1 mode=$2 logical physical
  [[ -e $path ]] || { echo "run.sh: no such path: $path" >&2; exit 2; }
  if [[ -d $path ]]; then
    logical=$(cd "$path" && pwd -L); physical=$(cd "$path" && pwd -P)
  else
    logical=$(cd "$(dirname "$path")" && pwd -L)/$(basename "$path")
    physical=$(cd "$(dirname "$path")" && pwd -P)/$(basename "$path")
  fi
  [[ $logical != *[:,]* && $physical != *[:,]* ]] || { echo "run.sh: cannot mount a path with ':' or ',': $path" >&2; exit 2; }
  mounts+=(-v "$physical:$logical:$mode")
  [[ $physical == "$logical" ]] || mounts+=(-v "$physical:$physical:$mode")
}
while [[ $# -gt 0 ]]; do
  case $1 in
    --pins) [[ $# -ge 2 ]] || usage; pins=$2; shift 2 ;;
    --ro) [[ $# -ge 2 ]] || usage; add_mount "$2" ro; shift 2 ;;
    --rw) [[ $# -ge 2 ]] || usage; [[ -d $2 ]] || { echo "run.sh: --rw needs an existing directory: $2" >&2; exit 2; }; add_mount "$2" rw; shift 2 ;;
    --ensure) ensure=1; shift ;;
    --) shift; break ;;
    *) usage ;;
  esac
done
[[ $ensure == 1 || $# -gt 0 ]] || usage
[[ $ensure == 0 || $# == 0 ]] || usage
add_mount "$repo" ro
if [[ -n ${TURBO_INPUTS:-} ]]; then add_mount "$TURBO_INPUTS" ro; fi
command -v docker >/dev/null 2>&1 || { echo 'run.sh: docker is not on PATH. The firmware toolchain runs only in its container (Docker Compose under OrbStack); there is no host fallback.' >&2; exit 3; }
docker info >/dev/null 2>&1 || { echo 'run.sh: Docker is not running (start OrbStack). The firmware toolchain runs only in its container; there is no host fallback.' >&2; exit 3; }
spec=$(python3 -I "$fw/tools/toolchain_check.py" spec --shell ${pins:+--pins "$pins"}) || exit 1
eval "$spec"
compose=(docker compose -f "$here/compose.yaml")
if ! docker image inspect "$TIO_TC_IMAGE" >/dev/null 2>&1; then
  echo "run.sh: building the toolchain image $TIO_TC_IMAGE (LLVM $TIO_TC_LLVM_VERSION from source, about 11 minutes; needs the network)" >&2
  if ! "${compose[@]}" build firmware >&2; then
    echo "run.sh: the toolchain image $TIO_TC_IMAGE is not on this machine and could not be built. Building it is the only step that needs the network (the Debian snapshot and the LLVM $TIO_TC_LLVM_VERSION source from GitHub): connect, then run firmware/toolchain/run.sh --ensure. Nothing was built with any other toolchain." >&2
    exit 3
  fi
fi
run=("${compose[@]}" run --rm --no-deps -T --user "$(id -u):$(id -g)" "${mounts[@]}" firmware
  python3 -I "$fw/tools/toolchain_check.py" verify --spec "$TIO_TC_SPEC")
if [[ $ensure == 1 ]]; then
  "${run[@]}" >&2
  printf '%s %s\n' "$TIO_TC_IMAGE" "$(docker image inspect --format '{{.Id}}' "$TIO_TC_IMAGE")"
else
  exec "${run[@]}" -- "$@"
fi
