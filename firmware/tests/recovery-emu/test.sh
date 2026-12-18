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
clang "${flags[@]}" "$d"/test.c "$c"/{flow,storage,worker,launcher}.c "${core[@]}" -o "$out/model"
"$out/model"
# One whole run at the real sizes: the caps on calls and bytes ("$out/cost table" prints the figures).
clang "${flags[@]}" "$d"/cost_test.c "$c"/{storage,worker}.c "${core[@]}" -o "$out/cost"
"$out/cost"
# The hooks on stock (hooks.c) over the real flow, store and worker, as the candidate and as the emulator build compile them.
# The emulator profile includes fault.c (hooks_test.c), so it runs only in a tree that has the knob (an emulator tree).
profiles=("-DTD_STOCK_10722=1"); [ -f "$c/fault.c" ] && profiles+=("-DTD_STOCK_10722=1 -DTIO_EMU_ONLY=1") || echo 'no fault knob in this tree (a candidate): the emulator hooks profile is not built'
for profile in "${profiles[@]}"; do
  # shellcheck disable=SC2086
  clang "${flags[@]}" $profile "$d/hooks_test.c" "$c"/{flow,storage,worker,launcher}.c "$c/../diagnostics-v1/backup_probe.c" "${core[@]}" -o "$out/hooks"
  "$out/hooks"
done
# The fault knob and the observer are in emulator trees only: a candidate tree has neither file (build.py refuse_emu_code).
if [ -f "$c/fault.c" ]; then
if clang -fsyntax-only -DTD_STOCK_10722=1 "$c/fault.c" 2>"$out/knob.log"; then
  echo "FAIL fault knob accepted a non-emulator profile" >&2; exit 1
fi
grep -q 'fault knob is only for emulator images' "$out/knob.log"
echo 'PASS fault knob refuses a non-emulator profile'
else echo 'no fault knob in this tree (a candidate)'; fi
# Target adapters with every stock call stubbed (the VFS on the host file system under a scratch root).
clang "${flags[@]}" "$d/target_test.c" "$c"/{target_io,target_launch,task_walk,storage,worker,launcher}.c "${core[@]}" \
  "$c/../dump-v1/dump_md5.c" -o "$out/target"
mkdir "$out/target-root"
"$out/target" "$out/target-root"
# ARM compile and link of the target code against link.ld; LLVM: an LLVM bin directory (default Homebrew's).
mkdir "$out/target-check"
python3 -I -B "$d/target_check.py" "$out/target-check" "${LLVM:-/opt/homebrew/opt/llvm/bin}"
mkdir "$out/hooks-check"
python3 -I -B "$d/brf_width_check.py" "$c"
python3 -I -B "$d/hooks_check.py" "$out/hooks-check" "${LLVM:-/opt/homebrew/opt/llvm/bin}"
python3 -I -B "$d/../../../firmware-research/recovery-10722/verify_abi.py" "${2:?provide stock AP}"
if [ -f "$c/observe.c" ]; then
clang "${flags[@]}" -DTIO_EMU_ONLY=1 -DTD_STOCK_10722=1 "$d/observe_test.c" "$c/observe.c" -o "$out/observe"
"$out/observe"
if clang -fsyntax-only -DTD_STOCK_10722=1 "$c/observe.c" 2>"$out/profile.log"; then
  echo "FAIL observer accepted a non-emulator profile" >&2; exit 1
fi
grep -q 'The recovery observer is only for emulated' "$out/profile.log"
echo 'PASS non-emulator profile rejected'
else echo 'no observer in this tree (a candidate)'; fi
