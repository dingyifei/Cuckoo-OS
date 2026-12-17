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
clang "${flags[@]}" "$d"/{test,flow}.c "$c"/{storage,worker,launcher}.c "${core[@]}" -o "$out/model"
"$out/model"
python3 -I -B "$d/../../../firmware-research/recovery-10722/verify_abi.py" "${2:?provide stock AP}"
clang "${flags[@]}" -DTIO_EMU_ONLY=1 -DTD_STOCK_10722=1 "$d/observe_test.c" "$c/observe.c" -o "$out/observe"
"$out/observe"
if clang -fsyntax-only -DTD_STOCK_10722=1 "$c/observe.c" 2>"$out/profile.log"; then
  echo "FAIL observer accepted a non-emulator profile" >&2; exit 1
fi
grep -q 'The recovery observer is only for emulated' "$out/profile.log"
echo 'PASS non-emulator profile rejected'
