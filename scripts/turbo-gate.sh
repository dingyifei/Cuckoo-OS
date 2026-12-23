#!/bin/bash
set -euo pipefail
umask 077
# never installs to a device
REPO=$(cd "$(dirname "$0")/.." && pwd)
ED=$REPO/ios-addon
TURBO_INPUTS=${TURBO_INPUTS:-"$HOME/projects/personal/turboio-inputs"}
export TURBO_INPUTS   # phone_pins_test.py reads release ZIPs that test.py does not pass
unset $(git rev-parse --local-env-vars)   # git means this script's own repository, whatever GIT_DIR and the others name
export GIT_NO_REPLACE_OBJECTS=1           # and its objects themselves, not a local replacement of them
source "$REPO/scripts/clean-commit.sh"
preview=
only_build=0
skip_tests=0
firmware_only=0
serial=0
# Three levels. commit (the default): every check, except that a half (firmware or phone) whose inputs equal those of
# a recorded pass is skipped (scripts/gate_cache.py; never with a dirty tree). --candidate: every check, no cache.
# --release: the candidate's checks plus the firmware-only gate's own stages (fw-objects, fw-audit), tool-tests and one pass over the
# preview screens, no cache, on a clean tree only, and only when every release lists its ZIP. At every level: build, symbols,
# pins (the pinned ZIP sizes and SHA-256), toolchain and source-audit; fw-build, the one build of the tree, unless the cache
# skips both halves; and fw-rebase with fw-layout wherever the firmware half runs.
level=commit
usage() {
  printf 'Usage: %s [--candidate | --release] [--preview] [--serial]\n       %s [--only-build | --skip-tests] [--serial]\n       %s --firmware-only [--serial]\n' "$0" "$0" "$0" >&2
  exit 2
}
while [[ $# -gt 0 ]]; do
  case "$1" in
    --preview) preview=pictures ;;
    --candidate) [[ $level == commit ]] || usage; level=candidate ;;
    --release) [[ $level == commit ]] || usage; level=release ;;
    --only-build) only_build=1 ;;
    --skip-tests) skip_tests=1 ;;
    --firmware-only) firmware_only=1 ;;
    --serial) serial=1 ;;
    *) usage ;;
  esac
  shift
done
if [[ $only_build == 1 && -n $preview ]]; then
  echo '--only-build and --preview cannot be combined' >&2
  exit 2
fi
if [[ $firmware_only == 1 && ( -n $preview || $only_build == 1 || $skip_tests == 1 || $level != commit ) ]]; then
  echo '--firmware-only cannot be combined with --preview, --only-build, --skip-tests, --candidate or --release' >&2
  exit 2
fi
if [[ $level != commit && ( $only_build == 1 || $skip_tests == 1 ) ]]; then
  echo '--only-build and --skip-tests are commit-level options' >&2
  exit 2
fi
[[ $level != release || -n $preview ]] || preview=one-pass
# A release is checked as it is committed, with its ZIP recorded.
if [[ $level == release ]]; then
  clean_commit >/dev/null || { echo '--release needs a clean commit' >&2; exit 1; }
  python3 -I -c 'import json,sys
waiting=[n for n,r in json.load(open(sys.argv[1]))["releases"].items() if "zip" not in r["packages"][0]]
if waiting: sys.exit("--release: %s lists no ZIP yet: record the release first (firmware/tools/release_pins.py record)"%", ".join(waiting))' "$REPO/ios-addon/releases.json" || exit 1
fi
# The firmware-only gate has its own directory, so it never overwrites the full gate's report.
if [[ $firmware_only == 1 ]]; then GATE=$ED/build/gate-firmware; else GATE=$ED/build/gate; fi
mkdir -p "$GATE"
REPORT=$GATE/report.json
started=$(python3 -c 'import time; print(time.monotonic())')
active=setup
report() {
  python3 - "$REPORT" "$@" <<'PY'
import fcntl, json, os, sys, time
path,event,*args=sys.argv[1:]
# Stages in parallel lanes write the report too: one writer at a time.
lock=open(path+'.lock','a');fcntl.flock(lock,fcntl.LOCK_EX)
if event=='init':
    data={'status':'RUNNING','passed':False,'stages':[],'skipped':[],
          'seconds':0,'deviceIO':False,'hardwareValidated':False}
else:
    with open(path) as stream: data=json.load(stream)
if event=='stage':
    name,start,status,code=args
    data['stages'].append({'name':name,'seconds':round(time.monotonic()-float(start),3),
                           'status':status,'exitCode':int(code),'log':name+'.log'})
elif event=='skip': data['skipped'].append({'name':args[0],'reason':args[1]})
elif event=='set': data[args[0]]=args[1]
elif event=='finish':
    status,start,code,active=args
    data.update(status=status,passed=status=='PASS',seconds=round(time.monotonic()-float(start),3),exitCode=int(code))
    if status!='PASS': data['failedStage']=active
temporary=path+'.tmp'
with open(temporary,'w') as stream: json.dump(data,stream,indent=2); stream.write('\n')
os.replace(temporary,path)
PY
}
report init
if [[ $firmware_only == 0 ]]; then report set level "$level"; fi
# The commit that this run tests, for the report: turbo-package.sh packages a candidate only from the commit that the last full run names.
# None when the checkout has changes now, or at the end is no longer this clean commit.
commit=$(clean_commit 2>/dev/null) || commit=
tested_commit() { [[ -z $commit || $(clean_commit 2>/dev/null) != "$commit" ]] || printf '%s\n' "$commit"; }
if [[ $firmware_only == 1 ]]; then
  report set mode firmware-only
fi
on_exit() {
  rc=$?
  trap - EXIT
  if [[ $rc != 0 ]]; then
    lanes_kill || true
    report finish FAIL "$started" "$rc" "$active" || true
    if [[ $active == setup ]]; then echo 'GATE FAIL setup' >&2; fi
  fi
}
trap on_exit EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
stage() {
  local name=$1 begin rc
  shift
  active=$name
  begin=$(python3 -c 'import time; print(time.monotonic())')
  # Run outside a conditional so errexit remains active inside shell functions.
  set +e
  (set -e; "$@") >"$GATE/$name.log" 2>&1
  rc=$?
  set -e
  if [[ $rc == 0 ]]; then
    report stage "$name" "$begin" PASS 0
    printf '%s: PASS\n' "$name"
  else
    report stage "$name" "$begin" FAIL "$rc"
    printf 'GATE FAIL %s\n' "$name" >&2
    tail -n 30 "$GATE/$name.log" >&2
    exit 1
  fi
}
# Lanes: stages that run at the same time. Each lane is a background subshell that runs its stages in order (stage
# NAME:FUNCTION pairs) and writes its exit status to $GATE/lanes/LABEL.rc. lanes_wait waits for lanes; when one fails,
# every running lane's process tree gets TERM, the stages that never reported are recorded as stopped, and the gate
# fails naming the failed stage(s). --serial runs each lane in the foreground instead, one after another, in the order
# the lanes are started (the gate's stage order before lanes).
TIO_JOBS=${TIO_JOBS:-8}
[[ $serial == 0 ]] || TIO_JOBS=1
export TIO_JOBS
LANES=$GATE/lanes
rm -rf "$LANES"
mkdir -p "$LANES"
lane_labels=()
lane_pids=()
lane_stages=()
lane() {
  local label=$1 spec names=
  shift
  for spec in "$@"; do names+="${names:+ }${spec%%:*}"; done
  lane_labels+=("$label")
  lane_stages+=("$names")
  if [[ $serial == 1 ]]; then
    for spec in "$@"; do stage "${spec%%:*}" "${spec#*:}"; done
    echo 0 >"$LANES/$label.rc"
    lane_pids+=('')
    return 0
  fi
  (
    set +e
    (set -e; for spec in "$@"; do stage "${spec%%:*}" "${spec#*:}"; done)
    echo $? >"$LANES/$label.rc.tmp" && mv "$LANES/$label.rc.tmp" "$LANES/$label.rc"
  ) &
  lane_pids+=($!)
}
lane_done() { [[ -f $LANES/$1.rc ]]; }
kill_tree() {
  local child
  for child in $(pgrep -P "$1" 2>/dev/null); do kill_tree "$child"; done
  kill -TERM "$1" 2>/dev/null || true
}
lanes_kill() {
  local i
  for i in ${lane_pids[@]+"${!lane_pids[@]}"}; do
    [[ -n ${lane_pids[$i]} ]] || continue
    lane_done "${lane_labels[$i]}" || kill_tree "${lane_pids[$i]}"
  done
  wait 2>/dev/null || true
}
lanes_fail() {
  local i name failed
  lanes_kill
  for i in "${!lane_labels[@]}"; do
    for name in ${lane_stages[$i]}; do
      python3 -I -c 'import json,sys;r=json.load(open(sys.argv[1]));sys.exit(0 if any(s["name"]==sys.argv[2] for s in r["stages"]) else 1)' "$REPORT" "$name" ||
        report skip "$name" "stopped: another lane failed ($1)"
    done
  done
  failed=$(python3 -I -c 'import json,sys;print(" ".join(s["name"] for s in json.load(open(sys.argv[1]))["stages"] if s["status"]!="PASS"))' "$REPORT")
  active=${failed:-$1}
  printf 'GATE FAIL %s\n' "$active" >&2
  exit 1
}
# lanes_wait [LABEL...]: returns when the named lanes (every lane when none is named) have ended, all passing.
lanes_wait() {
  local label failed want=("$@") pending
  [[ ${#want[@]} -gt 0 ]] || want=("${lane_labels[@]}")
  while :; do
    failed=
    for label in "${lane_labels[@]}"; do
      if lane_done "$label" && [[ $(cat "$LANES/$label.rc") != 0 ]]; then failed+="${failed:+ }$label"; fi
    done
    [[ -z $failed ]] || lanes_fail "lane $failed"
    pending=0
    for label in "${want[@]}"; do lane_done "$label" || pending=1; done
    [[ $pending == 1 ]] || return 0
    sleep 1
  done
}
# The stock ZIP of the tree's base, in both modes.
STOCK=$(python3 -I "$REPO/firmware/build.py" --show stock-zip --inputs "$TURBO_INPUTS")
# The firmware toolchain runs only in its pinned container (firmware/toolchain/run.sh): every step that compiles or
# links firmware runs there, with the repository and $TURBO_INPUTS read-only and the gate's folder read-write, and gets
# --llvm-bin /opt/llvm/bin. Without Docker those steps fail; there is no host toolchain fallback.
TCRUN=$REPO/firmware/toolchain/run.sh
TC=/opt/llvm/bin
in_toolchain() { bash "$TCRUN" --ro "$STOCK" --rw "$GATE" -- "$@"; }
# The tree is built once per run, into $GATE/fw-build (the fw-build stage), and $GATE/pins holds the phone pins made from that build
# when the release under test takes its firmware from it; neither is ever left over from an earlier run.
rm -rf "$GATE/fw-build" "$GATE/pins" "$GATE/pins.tmp" "$GATE/cache"
# The external configuration is the only source of packaging inputs. The firmware-only gate reads none of it.
# TURBO_APP1037 (the stock 1.0.37/557 Runner.app, a read-only test input) may also come from the environment; the gate
# doesn't run without it, because every release is made for that app.
if [[ $firmware_only == 0 ]]; then
  inherited_app1037=${TURBO_APP1037:-}
  unset TURBO_PROFILE TURBO_SIGN_ID TURBO_DEVICE TURBO_APP1037
  [[ -f "$TURBO_INPUTS/package.env" ]] || { echo 'Missing external package.env' >&2; exit 1; }
  set -a
  source "$TURBO_INPUTS/package.env"
  set +a
  TURBO_APP1037=${TURBO_APP1037:-$inherited_app1037}
  [[ -n $TURBO_APP1037 ]] || { echo 'package.env (or the environment) must set TURBO_APP1037, the stock 1.0.37 Runner.app' >&2; exit 1; }
  [[ -d "$TURBO_APP1037" ]] || { echo 'TURBO_APP1037 is not a directory' >&2; exit 1; }
fi
# The checked addon is that of the newest release with committed pins. One whose firmware is still built from the tree has none:
# host1037 builds its addon.
build_stage() {
  local release
  release=$(newest_release listed)
  cd "$ED"
  TIO_MAPKIT_ENABLED=1 TIO_IMAGE_RX_LAB=1 TIO_IMAGE_RX_WIDE=1 \
    TIO_DISPLAY_PHONE=1 TIO_DISPLAY_FLASH=1 TIO_OTA_FLASH_ENABLED=1 \
    TIO_CLASSIC_BINDINGS=1 TIO_RELEASE="$release" bash build.sh embedded com.rayneo.venus.pub
  # Localization.m must be exactly what i18n/strings.jsonl generates.
  python3 -I i18n/tio_strings.py gen --check
}
symbols_stage() {
  local addon=$ED/build/mapkit/TurboIOPrivateAddon.dylib marker_count
  nm -g "$addon" >"$GATE/symbols.txt"
  grep -Fq '_TIOOTAFlashBuild' "$GATE/symbols.txt"
  grep -Fq 'OBJC_CLASS_$_TIOMapKitNavigationPanel' "$GATE/symbols.txt"
  grep -Fq 'TIOMenuLayoutController' "$GATE/symbols.txt"
  grep -Fq 'OBJC_CLASS_$_TIORoadMap' "$GATE/symbols.txt"
  if grep -Fq 'AMapNavi' "$GATE/symbols.txt"; then echo 'Unexpected AMapNavi symbol' >&2; return 1; fi
  # The default build carries no wire log: its recorder exists only in TIO_WIRE_LOG=1 builds.
  bash "$REPO/scripts/wirelog-absent.sh" "$addon"
  marker_count=$(grep -a -c 'display extension=TMG-OTA-PHONE-01;' "$addon" || true)
  [[ $marker_count -ge 1 ]] || { echo 'Missing TMG-OTA-PHONE-01 display marker' >&2; return 1; }
  # G1/G2: the flag-independent download-only guard is in every build.
  local name
  for name in _TIOOTADownloadOnlyHost _TIOOTADownloadOnlyBlockCall _TIOOTADownloadOnlyGuardMarker \
    _TIOGlassesChannelHookFailure _TIOChannelHookTargetFailure _TIODownloadOnlyGuardActiveFor _TIOFirmwareExportSafetyModel _TIOHostDownloadOnlyGuardActive \
    _TIOStockTeleprompterSendAllowed; do
    grep -Eq " $name\$" "$GATE/symbols.txt" || { echo "Missing download-only guard symbol $name" >&2; return 1; }
  done
  grep -aFq 'ota guard=DOWNLOAD-ONLY-GUARD-04; flag-independent; businessId above 255 refused; stock teleprompter sendFile allow-listed' "$addon" || { echo 'Missing download-only guard marker' >&2; return 1; }
  [[ $(LC_ALL=C grep -aoE 'ota guard=[A-Z0-9-]*DOWNLOAD[A-Z-]*GUARD-[0-9]*' "$addon" | sort -u) == 'ota guard=DOWNLOAD-ONLY-GUARD-04' ]] || { echo 'an older download-only guard marker' >&2; return 1; }
  # The flag-independent full-host gate (every business-9 frame through the one gate on the full host) is in every build too.
  for name in _TIOOTAFullHost _TIOOTAFullHostGuardMarker _TIOOTAFlashBlockCallSnapshot _TIOOTAFlashAuthorize \
    _TIOOTAFlashNoteRefused; do
    grep -Eq " $name\$" "$GATE/symbols.txt" || { echo "Missing full host gate symbol $name" >&2; return 1; }
  done
  grep -aFq 'ota guard=FULL-HOST-GATE-01; flag-independent; business 9 transfer frames refused without one confirmation; reads and the exact size query pass' "$addon" || { echo 'Missing full host gate marker' >&2; return 1; }
}
# Release configurations (releases.json). The phone pins of every release are generated from the release ZIPs,
# found under $TURBO_INPUTS at the paths releases.json names and checked by size and SHA-256.
PINS=$REPO/firmware/tools/phone_pins.py
pins_stage() {
  python3 -I "$PINS" --check "$ED" --inputs "$TURBO_INPUTS"
}
# The ZIP of this run's tree build (fw-build), the one ZIP every stage that reads the tree's build uses.
fw_tree_zip() {
  local zips=() file
  for file in "$GATE"/fw-build/StrixOS-*.zip; do [[ -f $file ]] && zips+=("$file"); done
  [[ ${#zips[@]} == 1 ]] || { echo "expected exactly one StrixOS-*.zip in $GATE/fw-build" >&2; return 1; }
  printf '%s\n' "${zips[0]}"
}
# The one build of the tree, in the container: a plain build, which asserts every output pin that build-inputs.json holds. In the
# full gate phone_pins.py --tree then compares it with the record of the tree's label (a released label must still build its tag's
# ZIP), and makes the pins of the release under test when its firmware is this build.
fw_build_stage() {
  local built release from
  in_toolchain python3 -I "$REPO/firmware/build.py" --stock "$STOCK" --llvm-bin "$TC" --out "$GATE/fw-build"
  built=$(fw_tree_zip)
  printf 'plain build: %s\nsha256 %s\n' "$built" "$(shasum -a 256 "$built" | cut -d' ' -f1)"
  [[ $firmware_only == 0 ]] || return 0
  release=$(newest_release)
  from=$(python3 -I "$PINS" --source "$release")
  case $from in
    released) python3 -I "$PINS" --tree "$GATE/fw-build" ;;
    tree) python3 -I "$PINS" --tree "$GATE/fw-build" --release "$release" --out "$GATE/pins" --inputs "$TURBO_INPUTS" ;;
    *) echo "no clear answer where the firmware of $release comes from: $from" >&2; return 1 ;;
  esac
}
# The release under test: the newest in releases.json; with "listed", the newest that lists the ZIP of its firmware.
newest_release() {
  python3 -I -c 'import json,sys
r=json.load(open(sys.argv[1]))["releases"]
print(max((n for n in r if len(sys.argv)<3 or "zip" in r[n]["packages"][0]),key=lambda n:int(n[1:])))' "$ED/releases.json" "$@"
}
# Its TMG ZIP: this run's build of the tree when fw-build made the pins from it, else the stored ZIP that the release tag records.
release_zip() {
  if [[ -d $GATE/pins ]]; then fw_tree_zip; else python3 -I "$PINS" --resolve "$1" --inputs "$TURBO_INPUTS"; fi
}
# A release's second package, RayNeo's own firmware of its base (STOCK-<base>): its checked ZIP.
stock_package_zip() {
  local label
  label=$(python3 -I -c 'import json,sys
r=json.load(open(sys.argv[1]))["releases"][sys.argv[2]]
print(next(p["label"] for p in r["packages"][1:] if p["label"]=="STOCK-"+r["stockBase"]))' "$ED/releases.json" "$1") || return 1
  python3 -I "$PINS" --resolve "$1" --package "$label" --inputs "$TURBO_INPUTS"
}
# The cache decision for both halves (scripts/gate_cache.py check). The keys are computed at every level, so a
# candidate or release pass is recorded too; only the commit level skips a half on a hit. Writes
# $GATE/cache/HALF.{key,decision,why}.
cache_stage() {
  local half image rc
  rm -rf "$GATE/cache"
  mkdir -p "$GATE/cache"
  image=$(report_field toolchainImage)
  for half in firmware phone; do
    set +e
    python3 -I "$REPO/scripts/gate_cache.py" check "$half" --inputs "$TURBO_INPUTS" --stock "$STOCK" --toolchain "$image" \
      --app1037 "$TURBO_APP1037" --out "$GATE/cache/$half.key" >"$GATE/cache/$half.why"
    rc=$?
    set -e
    if [[ $rc == 0 && $level == commit ]]; then
      echo skip >"$GATE/cache/$half.decision"
    else
      echo run >"$GATE/cache/$half.decision"
      if [[ $level != commit ]]; then printf '%s half: run (%s level: no cache)\n' "$half" "$level" >"$GATE/cache/$half.why"; fi
      [[ -s $GATE/cache/$half.why ]] || printf '%s half: run (the key could not be computed; see cache.log)\n' "$half" >"$GATE/cache/$half.why"
    fi
    cat "$GATE/cache/$half.why"
  done
}
# One test.py run, for the newest release in releases.json: the tree tests only itself, and an older release is tested from its
# app/cN tag. test.py skips the layout steps fw-layout passed (--layout-steps-done) and reads the build of fw-build (--tree-build).
test_stage() {
  local tree name zip stock
  local -a half_args=() pins_args=()
  # A half skipped by the cache is left out (test.py --half, with the cache's reason); the fw-layout report exists only
  # when the firmware half ran.
  if [[ $run_firmware == skip ]]; then
    half_args=(--half phone --half-reason "$cache_firmware")
  else
    [[ $run_phone == run ]] || half_args=(--half firmware --half-reason "$cache_phone")
    half_args+=(--layout-steps-done "$GATE/fw-layout/report.json")
  fi
  tree=$(fw_tree_zip)
  name=$(newest_release)
  zip=$(release_zip "$name")
  [[ ! -d $GATE/pins ]] || pins_args=(--pins-dir "$GATE/pins")
  stock=$(stock_package_zip "$name")
  cd "$ED"
  python3 test.py --release "$name" --firmware "$zip" --stock-package "$stock" --tree-firmware "$tree" --tree-build "$GATE/fw-build" --tree-stock "$STOCK" --app1037 "$TURBO_APP1037" \
    ${pins_args[@]+"${pins_args[@]}"} ${half_args[@]+"${half_args[@]}"}
}
# The node tests, with the newest release's two ZIPs and the real 1.0.37 app for the tests that read them.
package_test_stage() {
  local name zip stock pins=
  name=$(newest_release)
  zip=$(release_zip "$name")
  [[ ! -d $GATE/pins ]] || pins=$GATE/pins
  stock=$(stock_package_zip "$name")
  cd "$ED"
  TIO_TEST_RELEASE="$name" TIO_TEST_RELEASE_ZIP="$zip" TIO_TEST_STOCK_ZIP="$stock" TIO_TEST_PINS_DIR="$pins" IOS1037_TEST_APP="$TURBO_APP1037" node --test package.test.mjs apple-ai/package-resources.test.mjs local-translation/package-resources.test.mjs
}
# The package path of the newest release up to signing (--build-only), on the full 1.0.37 host and with the wire log it needs.
host1037_stage() {
  local name
  local -a pins_args=()
  name=$(newest_release)
  [[ ! -d $GATE/pins ]] || pins_args=(--pins-dir "$GATE/pins")
  TURBO_APP1037="$TURBO_APP1037" bash "$REPO/scripts/turbo-package.sh" --host 1037-full --wire-log --release "$name" --build-only ${pins_args[@]+"${pins_args[@]}"} "gate-1037-full-$name"
}
source_audit_stage() {
  cd "$REPO"
  # The audit's own rules and the strings tool, before the audit itself.
  node --test scripts/check-source.test.mjs
  python3 -I scripts/orphan_tests.py   # every test file is run by something
  python3 ios-addon/i18n/test_tio_strings.py
  node --input-type=module -e "const m=await import('./scripts/check-source.mjs');const r=m.audit(process.cwd());const f=r.findings.filter(x=>!x.file.startsWith('.remember/'));if(f.length){console.log(JSON.stringify(f,null,1));process.exit(1)}console.log(r.files+' files clean')"
}
# The preview app with every screen opened. --release opens each screen once (English, light) and checks its texts, rows and actions, and that
# nothing crashes (preview/tmg4-check.py). --preview makes the whole set of pictures, for a run by hand whose pictures someone looks at.
preview_stage() {
  bash "$ED/preview/build.sh"
  if [[ $preview == pictures ]]; then bash "$ED/preview/shoot.sh"; else bash "$ED/preview/shoot.sh" --one-pass; fi
}
# The pinned toolchain image: built if missing (the only step that needs the network), checked against
# build-inputs.json (tools/toolchain_check.py), and its tag and local image ID recorded in the report, so two runs can
# be compared. A missing Docker, a failed image build or any difference from the pin fails the stage.
toolchain_stage() {
  local image
  image=$(bash "$TCRUN" --ensure)
  report set toolchainImage "$image"
  printf 'toolchain image %s\n' "$image"
}
# Prints a report field after its stage has set it.
report_field() {
  python3 -I -c 'import json,sys;print(json.load(open(sys.argv[1])).get(sys.argv[2],""))' "$REPORT" "$1"
}
print_skipped() {
  python3 -I -c 'import json,sys
for skip in json.load(open(sys.argv[1]))["skipped"]:print("skipped %s: %s"%(skip["name"],skip["reason"]))' "$REPORT"
}
# The tree against its stock ZIP (under a second): every patch site, `before` byte, prologue and address, and the
# reviewed address tables by hash. It is what keeps the stock addresses right, so it runs at every level.
fw_rebase_stage() {
  python3 -I "$REPO/firmware/tools/rebase_apply.py" --check --stock "$STOCK"
}
# The stock layout checks (firmware/tests/layout_steps.py, one table): stock_layout.h proven against the stock AP, no
# raw stock offset in the tree, the host drivers that run on the tree's base, and the rest of the table. They need no
# tree ZIP, so they run beside the build. The report.json lets test.py skip the steps they share.
fw_layout_stage() {
  rm -rf "$GATE/fw-layout"
  python3 -I "$REPO/firmware/tests/layout_steps.py" --stock "$STOCK" --out "$GATE/fw-layout" --jobs "$TIO_JOBS"
}
# The object checks: tests that compile parts of the tree on their own, in the container.
fw_objects_stage() {
  rm -rf "$GATE/fw-light-off"
  in_toolchain python3 -I "$REPO/firmware/tests/sensors_light_off_link_test.py" --stock "$STOCK" --llvm-bin "$TC" --out "$GATE/fw-light-off"
  rm -rf "$GATE/fw-battery-readonly"
  in_toolchain python3 -I "$REPO/firmware/tests/battery_readonly_test.py" --stock "$STOCK" --llvm-bin "$TC" --out "$GATE/fw-battery-readonly"
  rm -rf "$GATE/fw-dump-readonly"
  in_toolchain python3 -I "$REPO/firmware/tests/dump_readonly_test.py" --stock "$STOCK" --llvm-bin "$TC" --out "$GATE/fw-dump-readonly"
  rm -rf "$GATE/fw-shell-readonly"
  in_toolchain python3 -I "$REPO/firmware/tests/shell_readonly_test.py" --stock "$STOCK" --llvm-bin "$TC" --out "$GATE/fw-shell-readonly"
  # The backup refresh as ARM code: its target sources and its hooks, linked alone against link.ld.
  rm -rf "$GATE/fw-recovery-target" "$GATE/fw-recovery-hooks"
  mkdir "$GATE/fw-recovery-target" "$GATE/fw-recovery-hooks"
  in_toolchain python3 -I -B "$REPO/firmware/tests/recovery-emu/target_check.py" "$GATE/fw-recovery-target" "$TC"
  in_toolchain python3 -I -B "$REPO/firmware/tests/recovery-emu/hooks_check.py" "$GATE/fw-recovery-hooks" "$TC"
}
# What no build of a release carries: the tooth-tap recording tool and the optional translation module, on data made by the tests.
tool_tests_stage() {
  python3 -I -B "$REPO/tools/clench/tests.py"
  python3 "$REPO/ios-addon/local-translation/test.py"
}
fw_audit_stage() {
  local zip
  zip=$(fw_tree_zip)
  python3 -I "$REPO/firmware/build.py" --stock "$STOCK" --audit "$zip"
}
fw_tests_stage() {
  local zip
  zip=$(fw_tree_zip)
  cd "$ED"
  rm -rf build/tests-firmware
  python3 test.py --firmware-only --tree-firmware "$zip" --tree-stock "$STOCK" --out build/tests-firmware \
    --layout-steps-done "$GATE/fw-layout/report.json" --tree-build "$GATE/fw-build"
}
# The firmware-only gate: the firmware tree's own checks, with no phone build, no package.env, no releases.json entry and no
# phone_pins.py call.
if [[ $firmware_only == 1 ]]; then
  # Lanes: the toolchain, the tree build, the object checks and the audit | the rebase check and the layout steps | the source audit;
  # then, once the build and the layout steps passed, fw-tests.
  active=lanes
  lane build toolchain:toolchain_stage fw-build:fw_build_stage fw-objects:fw_objects_stage fw-audit:fw_audit_stage
  lane layout fw-rebase:fw_rebase_stage fw-layout:fw_layout_stage
  lane audit source-audit:source_audit_stage
  lanes_wait build layout
  lane tests fw-tests:fw_tests_stage
  lanes_wait
  printf 'toolchain image: %s\n' "$(report_field toolchainImage)"
  for name in build symbols pins test package-test host1037 tool-tests preview; do report skip "$name" '--firmware-only'; done
  active=finish
  report finish PASS "$started" 0 ''
  print_skipped
  echo 'GATE PASS (firmware-only, plain build)'
  trap - EXIT
  exit 0
fi
stage build build_stage
stage symbols symbols_stage
stage pins pins_stage
run_firmware=run
run_phone=run
cache_firmware=
cache_phone=
both_skipped='both halves: a recorded pass with the same inputs'
if [[ $only_build == 1 ]]; then
  stage fw-rebase fw_rebase_stage
  stage fw-layout fw_layout_stage
  for name in toolchain cache fw-build test package-test host1037 source-audit tool-tests preview; do report skip "$name" '--only-build'; done
elif [[ $skip_tests == 1 ]]; then
  active=lanes
  lane layout fw-rebase:fw_rebase_stage fw-layout:fw_layout_stage
  report skip toolchain '--skip-tests (no stage left that compiles firmware)'
  for name in cache fw-build test package-test host1037 tool-tests; do report skip "$name" '--skip-tests'; done
  lane audit source-audit:source_audit_stage
  if [[ -n $preview ]]; then lane preview preview:preview_stage; else report skip preview 'not requested'; fi
  lanes_wait
else
  stage toolchain toolchain_stage
  printf 'toolchain image: %s\n' "$(report_field toolchainImage)"
  stage cache cache_stage
  run_firmware=$(cat "$GATE/cache/firmware.decision")
  run_phone=$(cat "$GATE/cache/phone.decision")
  cache_firmware=$(cat "$GATE/cache/firmware.why")
  cache_phone=$(cat "$GATE/cache/phone.why")
  printf '%s\n%s\n' "$cache_firmware" "$cache_phone"
  report set cacheFirmware "$cache_firmware"
  report set cachePhone "$cache_phone"
  # Lanes: the tree build | the address check and the layout steps | the source audit | the previews. When the tree build has
  # passed: package-test, then host1037 (it rebuilds build/mapkit, which package-test reads) | at release, the object checks and
  # the audit of the build, and the tests of the tools | and, once the layout steps passed too, test (it skips the steps fw-layout ran). A half the cache
  # skips leaves out its stages and its test.py groups; the tree is built when either half runs.
  active=lanes
  if [[ $run_firmware == run || $run_phone == run ]]; then lane tree fw-build:fw_build_stage; else report skip fw-build "$both_skipped"; fi
  if [[ $run_firmware == run ]]; then
    lane layout fw-rebase:fw_rebase_stage fw-layout:fw_layout_stage
  else
    for name in fw-rebase fw-layout; do report skip "$name" "$cache_firmware"; done
  fi
  lane audit source-audit:source_audit_stage
  if [[ -n $preview ]]; then lane preview preview:preview_stage; else report skip preview 'release level (or --preview) only'; fi
  if [[ $run_firmware == run || $run_phone == run ]]; then lanes_wait tree; fi
  if [[ $run_phone == run ]]; then
    lane package package-test:package_test_stage host1037:host1037_stage
  else
    for name in package-test host1037; do report skip "$name" "$cache_phone"; done
  fi
  if [[ $level == release ]]; then
    lane objects fw-objects:fw_objects_stage fw-audit:fw_audit_stage
    lane tools tool-tests:tool_tests_stage
  else
    for name in fw-objects fw-audit tool-tests; do report skip "$name" 'release level only'; done
  fi
  if [[ $run_firmware == run || $run_phone == run ]]; then
    [[ $run_firmware == skip ]] || lanes_wait layout
    lane test test:test_stage
  else
    report skip test "$both_skipped"
  fi
  lanes_wait
fi
active=timings
report set commit "$(tested_commit)"
report finish PASS "$started" 0 ''
mkdir -p "$TURBO_INPUTS/baseline"
python3 - "$REPORT" "$TURBO_INPUTS/baseline/timings.txt" <<'PY'
import json,sys
with open(sys.argv[1]) as stream: report=json.load(stream)
with open(sys.argv[2],'a') as stream:
    stream.write('turbo-gate.sh PASS '+str(report['seconds'])+' s ('+report.get('level','commit')+' level)\n')
    for stage in report['stages']:
        if stage['name']=='test': stream.write('test.py full '+str(stage['seconds'])+' s (gate)\n')
PY
# Record each half that ran in full, for the commit level's cache (never fatal: a pass that is not recorded just runs
# again next time).
if [[ $only_build == 0 && $skip_tests == 0 ]]; then
  for half in firmware phone; do
    if [[ $(cat "$GATE/cache/$half.decision" 2>/dev/null) == run && -f $GATE/cache/$half.key ]]; then
      python3 -I "$REPO/scripts/gate_cache.py" record "$half" --key "$GATE/cache/$half.key" --inputs "$TURBO_INPUTS" \
        --report "$REPORT" || echo "cache: the $half half was not recorded"
    fi
  done
fi
print_skipped
python3 -I - "$REPORT" <<'PY'
import json,sys
report=json.load(open(sys.argv[1]))
print('GATE PASS (%s level) %s s'%(report.get('level','commit'),report['seconds']))
PY
trap - EXIT
