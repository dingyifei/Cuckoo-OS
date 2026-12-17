#!/bin/bash
# Private scratch required. Does not build an image or exercise any hardware.
set -euo pipefail
d=$(cd "$(dirname "$0")" && pwd)
c="$d/../../src/recovery-v1"
out=$(mktemp -d "${1:?provide scratch directory}/emu-recovery.XXXXXXXX")
flags=(-std=c11 -O1 -g -Wall -Wextra -Werror -fsanitize=address,undefined -I "$c")
core=("$c/backup_refresh.c" "$c/backup_manifest.c")
clang "${flags[@]}" "$d/../backup_refresh_test.c" "${core[@]}" -o "$out/core"
"$out/core"
clang "${flags[@]}" "$d"/{test,flow,storage,worker,launcher}.c "${core[@]}" -o "$out/model"
"$out/model"
python3 -I -B "$d/../../../firmware-research/recovery-10722/verify_abi.py" "${2:?provide stock AP}"
