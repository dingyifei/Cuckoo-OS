#!/bin/bash
set -euo pipefail
umask 077
# never installs to a device
REPO=$(cd "$(dirname "$0")/.." && pwd)
ED=$REPO/ios-addon
TURBO_INPUTS=${TURBO_INPUTS:-"$HOME/projects/personal/turboio-inputs"}
export TURBO_INPUTS   # phone_pins_test.py reads release ZIPs that test.py does not pass
preview=0
only_build=0
skip_tests=0
firmware_only=0
tree_zip_arg=
serial=0
# Three levels. commit (the default): every check, except that a half (firmware or phone) whose inputs equal those of
# a recorded pass is skipped (scripts/gate_cache.py; never with a dirty tree). --candidate: every check, no cache.
# --release: the candidate's checks plus the firmware-only gate's own stages (fw-rebase, fw-build with its object
# checks, fw-audit, fw-reproduce) and the previews, no cache. At every level: private, build, symbols, pins (the pinned
# ZIP sizes and SHA-256), toolchain and source-audit.
level=commit
usage() {
  printf 'Usage: %s [--candidate | --release] [--preview] [--serial]\n       %s [--only-build | --skip-tests] [--serial]\n       %s --firmware-only [--tree-zip ZIP] [--serial]\n' "$0" "$0" "$0" >&2
  exit 2
}
while [[ $# -gt 0 ]]; do
  case "$1" in
    --preview) preview=1 ;;
    --candidate) [[ $level == commit ]] || usage; level=candidate ;;
    --release) [[ $level == commit ]] || usage; level=release ;;
    --only-build) only_build=1 ;;
    --skip-tests) skip_tests=1 ;;
    --firmware-only) firmware_only=1 ;;
    --serial) serial=1 ;;
    --tree-zip) [[ $# -ge 2 && -n $2 ]] || usage; tree_zip_arg=$2; shift ;;
    *) usage ;;
  esac
  shift
done
if [[ $only_build == 1 && $preview == 1 ]]; then
  echo '--only-build and --preview cannot be combined' >&2
  exit 2
fi
if [[ $firmware_only == 1 && ( $preview == 1 || $only_build == 1 || $skip_tests == 1 || $level != commit ) ]]; then
  echo '--firmware-only cannot be combined with --preview, --only-build, --skip-tests, --candidate or --release' >&2
  exit 2
fi
if [[ $level != commit && ( $only_build == 1 || $skip_tests == 1 ) ]]; then
  echo '--only-build and --skip-tests are commit-level options' >&2
  exit 2
fi
[[ $level != release ]] || preview=1
if [[ -n $tree_zip_arg && $firmware_only == 0 ]]; then
  echo '--tree-zip is valid only with --firmware-only' >&2
  exit 2
fi
if [[ -n $tree_zip_arg ]]; then
  [[ -f $tree_zip_arg ]] || { echo "--tree-zip: no such file: $tree_zip_arg" >&2; exit 2; }
  tree_zip_arg=$(cd "$(dirname "$tree_zip_arg")" && pwd)/$(basename "$tree_zip_arg")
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
if [[ $firmware_only == 1 ]]; then
  report set mode firmware-only
  if [[ -n $tree_zip_arg ]]; then report set build compile-only; else report set build plain; fi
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
# The stock ZIP of the tree's base, in both modes. A tree ZIP built by an earlier run is never reused.
STOCK=$(python3 -I "$REPO/firmware/build.py" --show stock-zip --inputs "$TURBO_INPUTS")
# The firmware toolchain runs only in its pinned container (firmware/toolchain/run.sh): every step that compiles or
# links firmware runs there, with the repository and $TURBO_INPUTS read-only and the gate's folder read-write, and gets
# --llvm-bin /opt/llvm/bin. Without Docker those steps fail; there is no host toolchain fallback.
TCRUN=$REPO/firmware/toolchain/run.sh
TC=/opt/llvm/bin
in_toolchain() { bash "$TCRUN" --ro "$STOCK" --rw "$GATE" -- "$@"; }
# The tree is built at most once per run, into $GATE/fw-build (fw-tree-pin, or fw-build with --firmware-only); a build
# left by an earlier run is never reused. tree-build is where older gates built an emulator-only tree.
rm -rf "$GATE/fw-build" "$GATE/tree-build" "$GATE/cache"
# The external configuration is the only source of packaging inputs. The firmware-only gate reads none of it.
# TURBO_APP1021 (the stock 1.0.21/1 Runner.app, a read-only test input) may also come from the environment; the
# stages that need the real app (test, package-test, host1021) require it. TURBO_APP1037 (the stock 1.0.37/557 Runner.app)
# comes the same way: when set, test.py and package.test.mjs check the 1.0.37 host on the real app too. It is optional until a release
# in releases.json lists the host 1037-full; from then on the gate fails without it.
if [[ $firmware_only == 0 ]]; then
  inherited_app1021=${TURBO_APP1021:-}
  inherited_app1037=${TURBO_APP1037:-}
  unset TURBO_PROFILE TURBO_SIGN_ID TURBO_DEVICE TURBO_APP1021 TURBO_APP1037
  [[ -f "$TURBO_INPUTS/package.env" ]] || { echo 'Missing external package.env' >&2; exit 1; }
  set -a
  source "$TURBO_INPUTS/package.env"
  set +a
  TURBO_APP1021=${TURBO_APP1021:-$inherited_app1021}
  TURBO_APP1037=${TURBO_APP1037:-$inherited_app1037}
fi
# The releases built for one packager host (releases.json hosts), space separated; empty when there is none.
releases_for_host() {
  python3 -I -c 'import json,sys;print(" ".join(n for n,r in json.load(open(sys.argv[1]))["releases"].items() if sys.argv[2] in r.get("hosts",[])))' "$ED/releases.json" "$1"
}
# A release for 1.0.37 is never passed without the checks on the real 1.0.37 app.
if [[ $firmware_only == 0 ]]; then
  for_1037=$(releases_for_host 1037-full) || { echo 'releases.json could not be read' >&2; exit 1; }
  if [[ -n $for_1037 && -z $TURBO_APP1037 ]]; then
    echo "release $for_1037 is made for 1037-full: package.env (or the environment) must set TURBO_APP1037, the stock 1.0.37 Runner.app" >&2; exit 1
  fi
fi
# The second host app, as test.py and gate_cache.py arguments (none when it is not set).
app1037_args=()
if [[ $firmware_only == 0 && -n $TURBO_APP1037 ]]; then
  [[ -d "$TURBO_APP1037" ]] || { echo 'TURBO_APP1037 is not a directory' >&2; exit 1; }
  app1037_args=(--app1037 "$TURBO_APP1037")
fi
# The stock 1.0.21/1 app, for the stages that test or package against the real host.
require_app1021() {
  [[ -n ${TURBO_APP1021:-} ]] || { echo 'package.env (or the environment) must set TURBO_APP1021' >&2; return 1; }
  [[ -d "$TURBO_APP1021" ]] || { echo 'TURBO_APP1021 is not a directory' >&2; return 1; }
}
private_stage() {
  local backup=$TURBO_INPUTS/private-backup/ios107 file
  for file in PrivateBootstrap.h PrivateBootstrap.m; do
    if [[ ! -e "$ED/$file" ]]; then cp -p "$backup/$file" "$ED/$file"; fi
  done
  (cd "$backup"; shasum -a 256 -c SHA256SUMS)
  for file in PrivateBootstrap.h PrivateBootstrap.m; do cmp "$backup/$file" "$ED/$file"; done
}
# The checked addon is the first release's (releases.json; today C39), like the full test.py run. Every other release's addon is built by the
# package path of its own host (host1021, host1037).
build_stage() {
  local release
  release=$(first_release)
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
    _TIOOTAFlashNoteRefused _TIOFirmwareExportSafetyModelFull; do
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
# A plain build of the tree into the fresh directory $1; prints the path of the one StrixOS-*.zip it wrote.
# The build's own output goes to stderr (callers capture stdout). Command substitutions do not keep errexit,
# so every step ends in an explicit "|| return 1".
build_tree_zip() {
  local out=$1 zips=() file
  rm -rf "$out" || return 1
  in_toolchain python3 -I "$REPO/firmware/build.py" --stock "$STOCK" --llvm-bin "$TC" --out "$out" >&2 || return 1
  for file in "$out"/StrixOS-*.zip; do [[ -f $file ]] && zips+=("$file"); done
  [[ ${#zips[@]} == 1 ]] || { echo "expected exactly one StrixOS-*.zip in $out" >&2; return 1; }
  printf '%s\n' "${zips[0]}"
}
# Whether a release in releases.json carries the tree's label (RELEASE) as its TMG package: exit 0 yes, 3 no, anything
# else is an error. Only the owner's word puts a label there (docs/porting-flow.md).
tree_label_released() {
  python3 -I - "$ED/releases.json" "$REPO/firmware/RELEASE" <<'PY'
import json,sys
releases=json.load(open(sys.argv[1]))['releases'];label=open(sys.argv[2]).read().strip()
sys.exit(0 if any(r['packages'][0]['label']==label for r in releases.values()) else 3)
PY
}
# The ZIP of the current firmware tree (RELEASE, build-inputs.json), for fw-tree-pin's cmp and test.py's tree audit.
# - A release carries the tree's label: that release's ZIP (phone_pins.py --tree-release and --resolve), so fw-tree-pin
#   compares this run's build with the ZIP the phone carries, byte for byte. A label listed with another ZIP fails here
#   ("no release carries the tree build"), and the pins stage fails on it too.
# - No release carries it (a candidate before the owner pins it for the phone; an emulator-only tree): this run's plain
#   build in $GATE/fw-build, which fw-tree-pin made before any stage asks. The plain build asserted archive.sha256
#   and bytes (build.py), and fw_tree_pin_stage checks the hash again. Commit and candidate levels only: at --release a
#   non-emulator tree whose label no release carries fails ("a release gate needs a releases.json release ...").
# - No release carries it and the firmware half was skipped by the cache (no fw-build): the repin's copy at
#   $TURBO_INPUTS/<label>/<archive name>, used only when its size and SHA-256 are the tree's archive pin.
tree_zip() {
  local emu rc release label name copy
  emu=$(python3 -I "$REPO/firmware/build.py" --show emu-only) || return 1
  if [[ $emu == true ]]; then fw_tree_zip; return; fi
  rc=0; tree_label_released || rc=$?
  if [[ $rc == 0 ]]; then
    release=$(python3 -I "$PINS" --tree-release) || return 1
    python3 -I "$PINS" --resolve "$release" --inputs "$TURBO_INPUTS"
    return
  fi
  [[ $rc == 3 ]] || { echo 'tree_zip: cannot read releases.json or RELEASE' >&2; return 1; }
  label=$(tr -d '[:space:]' <"$REPO/firmware/RELEASE") || return 1
  # The release level ties fw/tmgN to app/cN: the tree it passes is the ZIP a phone release carries.
  [[ $level != release ]] || { echo "tree_zip: a release gate needs a releases.json release that carries $label" >&2; return 1; }
  if [[ -d $GATE/fw-build ]]; then fw_tree_zip; return; fi
  name=$(python3 -I "$REPO/firmware/build.py" --show archive-name) || return 1
  copy=$TURBO_INPUTS/$(printf '%s' "$label" | tr '[:upper:]' '[:lower:]')/$name
  [[ -f $copy ]] || { echo "tree_zip: no release carries $label, this run made no tree build (firmware half skipped), and $copy does not exist; run with --candidate, or copy the repin's ZIP there (firmware/tools/repin.sh)" >&2; return 1; }
  tree_pin_matches "$copy" || { echo "tree_zip: $copy is not the ZIP build-inputs.json pins" >&2; return 1; }
  printf '%s\n' "$copy"
}
# Whether a ZIP is the tree's pinned build: its size and SHA-256 equal build-inputs.json archive.bytes and .sha256.
tree_pin_matches() {
  python3 -I - "$REPO/firmware/build-inputs.json" "$1" <<'PY'
import hashlib,json,sys
pin=json.load(open(sys.argv[1]))['archive'];raw=open(sys.argv[2],'rb').read()
sys.exit(0 if (len(raw),hashlib.sha256(raw).hexdigest())==(pin['bytes'],pin['sha256']) else 1)
PY
}
# The releases in releases.json, in order, as a checked list: a failed read aborts the stage (an assignment keeps
# errexit), and an empty list fails rather than silently testing nothing.
release_list() {
  local names
  names=$(python3 -I -c 'import json,sys;print(" ".join(json.load(open(sys.argv[1]))["releases"]))' "$ED/releases.json")
  [[ -n $names ]] || { echo 'releases.json lists no release' >&2; return 1; }
  printf '%s\n' "$names"
}
# The release the full test.py run tests (the first in releases.json; today C39) and its checked ZIP.
first_release() {
  local names
  names=$(release_list) || return 1
  printf '%s\n' "${names%% *}"
}
first_release_zip() {
  local name
  name=$(first_release) || return 1
  python3 -I "$PINS" --resolve "$name" --inputs "$TURBO_INPUTS"
}
# The stock package of a release (releases.json packages, STOCK-<base>) and its checked ZIP; empty when it lists none.
stock_package_label() {
  python3 -I -c 'import json,sys
r=json.load(open(sys.argv[1]))["releases"][sys.argv[2]]
print(next((p["label"] for p in r["packages"][1:] if p["label"]=="STOCK-"+r["stockBase"]),""))' "$ED/releases.json" "$1"
}
stock_package_zip() {
  local label
  label=$(stock_package_label "$1") || return 1
  [[ -z $label ]] || python3 -I "$PINS" --resolve "$1" --package "$label" --inputs "$TURBO_INPUTS"
}
# The tree built once, in the container, into $GATE/fw-build: a plain build, which asserts every pin, archive.sha256
# and archive.bytes included. Its SHA-256 is checked against the archive pin again here, and when a release carries
# the tree's label the build must also be that release's ZIP byte for byte (tree_zip). With no such release the build
# is the tree ZIP; that a phone package under the label is this same ZIP is then the pins stage's check (phone_pins.py:
# "is the tree label but this is not the ZIP in build-inputs.json"), from the moment a release lists it. test.py reads
# this build (--tree-build) instead of building the tree again for battery_hook_image_test.py.
fw_tree_pin_stage() {
  local built tree emu
  if [[ $level == release ]]; then
    built=$(fw_tree_zip) || return 1   # the release level's fw-build stage made the plain build of this run
    echo "the plain build of this run's fw-build stage: $(basename "$built")"
  else
    built=$(build_tree_zip "$GATE/fw-build") || return 1
  fi
  emu=$(python3 -I "$REPO/firmware/build.py" --show emu-only) || return 1
  tree_pin_matches "$built" || { echo "the tree builds $(basename "$built"), whose size or SHA-256 is not build-inputs.json archive" >&2; return 1; }
  tree=$(tree_zip) || return 1
  cmp "$built" "$tree" || { echo "the tree builds $(basename "$built"), which is not the tree ZIP $tree" >&2; return 1; }
  if [[ $emu == true ]]; then
    echo 'emulator-only tree: no pinned release ZIP; the build is the tree ZIP'
  elif [[ $built == "$tree" ]]; then
    echo "no release in releases.json carries $(tr -d '[:space:]' <"$REPO/firmware/RELEASE"): the build is the tree ZIP (archive pin checked)"
  fi
  printf 'tree build %s\nequals %s\nsha256 %s\n' "$built" "$tree" "$(shasum -a 256 "$built" | cut -d' ' -f1)"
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
      --app1021 "$TURBO_APP1021" ${app1037_args[@]+"${app1037_args[@]}"} --out "$GATE/cache/$half.key" >"$GATE/cache/$half.why"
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
# The release groups of test.py: pins, archive, directory, gate, the recorded flash sequence, feed (with and without the wire log), wizard and
# full-host groups, compiled with the release's TIO_RELEASE define against its own ZIP and stock base.
# flash-packages runs both packages of the release (TMG26 and stock 1.0.6.11) through the gate. test.py gives a stock-only release (C40) its
# own form of these groups and skips, with the reason, what needs a TMG build or the 1.0.21 host; the release's entry decides that.
RELEASE_GROUPS=pins,archive,directory,flash,flash-sequence-1021,flash-sequence-1037,flash-packages,release-host,feed,feed-wirelog,folder-note-wirelog,feed-restart,wizard,tmg4-wizard,tmg4-wizard-1037,ios1021-full-guard,ios1021-full-edge,ios1037-full-guard,ios1037-full-edge,phone-ota-gate,firmware-export
# One full test.py run for the first release (it includes every release group and the real 1.0.21 app's groups), then
# the release groups alone for each other release, so no group runs twice for the same release: the full
# run is C39's, and C40 gets the release groups. test.py skips the layout steps fw-layout passed (--layout-steps-done) and reads the
# tree build of fw-tree-pin (--tree-build).
test_stage() {
  require_app1021
  local tree name zip stock names first
  local -a stock_args half_args=()
  # A half skipped by the cache is left out (test.py --half, with the cache's reason); the fw-layout report and the
  # fw-tree-pin build exist only when the firmware half ran.
  if [[ $run_firmware == skip ]]; then
    half_args=(--half phone --half-reason "$cache_firmware")
  else
    [[ $run_phone == run ]] || half_args=(--half firmware --half-reason "$cache_phone")
    half_args+=(--layout-steps-done "$GATE/fw-layout/report.json" --tree-build "$GATE/fw-build")
  fi
  tree=$(tree_zip)
  names=$(release_list)
  first=$(first_release)
  cd "$ED"
  for name in $names; do
    zip=$(python3 -I "$PINS" --resolve "$name" --inputs "$TURBO_INPUTS")
    stock=$(stock_package_zip "$name")
    stock_args=()
    [[ -z $stock ]] || stock_args=(--stock-package "$stock")
    if [[ $name == "$first" ]]; then
      python3 test.py --release "$name" --firmware "$zip" --tree-firmware "$tree" --tree-stock "$STOCK" --app1021 "$TURBO_APP1021" ${app1037_args[@]+"${app1037_args[@]}"} ${stock_args[@]+"${stock_args[@]}"} \
        ${half_args[@]+"${half_args[@]}"}
    else
      rm -rf "build/tests-$name"
      python3 test.py --release "$name" --out "build/tests-$name" --firmware "$zip" --tree-firmware "$tree" --tree-stock "$STOCK" --app1021 "$TURBO_APP1021" ${app1037_args[@]+"${app1037_args[@]}"} ${stock_args[@]+"${stock_args[@]}"} --only "$RELEASE_GROUPS" \
        ${half_args[@]+"${half_args[@]}"}
    fi
  done
}
# The node tests, with the release ZIP and the real 1.0.21 app for the tests that read them.
package_test_stage() {
  require_app1021
  local zip stock stock1722= name names
  zip=$(first_release_zip)
  stock=$(stock_package_zip "$(first_release)")
  names=$(releases_for_host 1037-full)
  # RayNeo's 1.0.7.22 ZIP by its label: in C40 it is the only package, in C41 the second, after the TMG build.
  for name in $names; do stock1722=$(python3 -I "$PINS" --resolve "$name" --package STOCK-1.0.7.22 --inputs "$TURBO_INPUTS"); done
  cd "$ED"
  TIO_TEST_STOCK1722_ZIP="$stock1722" TIO_TEST_RELEASE_ZIP="$zip" TIO_TEST_STOCK_ZIP="$stock" IOS1021_TEST_APP="$TURBO_APP1021" IOS1037_TEST_APP="$TURBO_APP1037" node --test package.test.mjs apple-ai/package-resources.test.mjs local-translation/package-resources.test.mjs
}
# The package path of both 1.0.21/1 hosts up to signing (--build-only): download-only (C19), and full for every
# release built for 1021-full. The real app's test groups run in test_stage and package_test_stage.
host1021_stage() {
  require_app1021
  local name names
  bash "$REPO/scripts/turbo-package.sh" --host 1021 --build-only gate-1021
  names=$(releases_for_host 1021-full)
  [[ -n $names ]] || { echo 'host1021: no release in releases.json is built for 1021-full' >&2; return 1; }
  for name in $names; do
    bash "$REPO/scripts/turbo-package.sh" --host 1021-full --release "$name" --build-only "gate-1021-full-$name"
  done
}
# The package path of the full 1.0.37 host up to signing (--build-only), for every release made for 1037-full (C40, C41), with the wire log it
# needs. Nothing to build when no release is made for that host.
host1037_stage() {
  local name names
  names=$(releases_for_host 1037-full)
  [[ -n $names ]] || { echo 'no release in releases.json is made for 1037-full: nothing to build'; return 0; }
  for name in $names; do
    TURBO_APP1037="$TURBO_APP1037" bash "$REPO/scripts/turbo-package.sh" --host 1037-full --wire-log --release "$name" --build-only "gate-1037-full-$name"
  done
}
source_audit_stage() {
  cd "$REPO"
  # The audit's own rules and the strings tool, before the audit itself.
  node --test scripts/check-source.test.mjs
  python3 ios-addon/i18n/test_tio_strings.py
  node --input-type=module -e "const m=await import('./scripts/check-source.mjs');const r=m.audit(process.cwd());const f=r.findings.filter(x=>!x.file.startsWith('.remember/'));if(f.length){console.log(JSON.stringify(f,null,1));process.exit(1)}console.log(r.files+' files clean')"
}
preview_stage() {
  bash "$ED/preview/build.sh"
  bash "$ED/preview/shoot.sh"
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
# The firmware-only gate: the firmware tree's own checks, with no phone build, no package.env, no releases.json
# entry and no phone_pins.py call. Without --tree-zip it builds the tree (a plain build, which asserts every pin);
# with it, only the compile path runs and the given ZIP is audited and tested (the tree's pins may not match it).
fw_tree_zip() {
  local zips=() file
  if [[ -n $tree_zip_arg ]]; then printf '%s\n' "$tree_zip_arg"; return 0; fi
  for file in "$GATE"/fw-build/StrixOS-*.zip; do [[ -f $file ]] && zips+=("$file"); done
  [[ ${#zips[@]} == 1 ]] || { echo "expected exactly one StrixOS-*.zip in $GATE/fw-build" >&2; return 1; }
  printf '%s\n' "${zips[0]}"
}
fw_rebase_stage() {
  python3 -I "$REPO/firmware/tools/rebase_apply.py" --check --stock "$STOCK"
}
# The stock layout checks (firmware/tests/layout_steps.py, one table): stock_layout.h proven against the stock AP, no
# raw stock offset in the tree, the host drivers that run on the tree's base, and the rest of the table. They need no
# tree ZIP, so they run before the build in both modes. Its report.json lets test.py skip the steps it shares.
fw_layout_stage() {
  rm -rf "$GATE/fw-layout"
  python3 -I "$REPO/firmware/tests/layout_steps.py" --stock "$STOCK" --out "$GATE/fw-layout" --jobs "$TIO_JOBS"
}
fw_build_stage() {
  local built
  if [[ -n $tree_zip_arg ]]; then
    rm -rf "$GATE/fw-compile"
    in_toolchain python3 -I "$REPO/firmware/build.py" --stock "$STOCK" --llvm-bin "$TC" --out "$GATE/fw-compile" --compile-only
    printf 'compile-only build; tree ZIP given, not built: %s\n' "$tree_zip_arg"
  else
    built=$(build_tree_zip "$GATE/fw-build")
    printf 'plain build: %s\n' "$built"
  fi
  rm -rf "$GATE/fw-light-off"
  in_toolchain python3 -I "$REPO/firmware/tests/sensors_light_off_link_test.py" --stock "$STOCK" --llvm-bin "$TC" --out "$GATE/fw-light-off"
  rm -rf "$GATE/fw-battery-readonly"
  in_toolchain python3 -I "$REPO/firmware/tests/battery_readonly_test.py" --stock "$STOCK" --llvm-bin "$TC" --out "$GATE/fw-battery-readonly"
  rm -rf "$GATE/fw-dump-readonly"
  in_toolchain python3 -I "$REPO/firmware/tests/dump_readonly_test.py" --stock "$STOCK" --llvm-bin "$TC" --out "$GATE/fw-dump-readonly"
  rm -rf "$GATE/fw-shell-readonly"
  in_toolchain python3 -I "$REPO/firmware/tests/shell_readonly_test.py" --stock "$STOCK" --llvm-bin "$TC" --out "$GATE/fw-shell-readonly"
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
  local -a built=()
  [[ -n $tree_zip_arg ]] || built=(--tree-build "$GATE/fw-build")
  python3 test.py --firmware-only --tree-firmware "$zip" --tree-stock "$STOCK" --out build/tests-firmware \
    --layout-steps-done "$GATE/fw-layout/report.json" ${built[@]+"${built[@]}"}
}
# C18's firmware is the newest released fw/tmgN tag. The tree itself may no longer build that ZIP (build.py's identity
# moves with every edit), so the tag is exported and rebuilt with its own build.py and pins, which require its ZIP.
fw_reproduce_stage() {
  local tag base dir stock image zips=() file
  tag=$(git -C "$REPO" tag --merged HEAD --list 'fw/tmg*' --sort=-version:refname | head -n 1) || return 1
  [[ -n $tag ]] || { echo 'no fw/tmgN tag is merged into HEAD' >&2; return 1; }
  base=$(git -C "$REPO" show "$tag":firmware/build-inputs.json | python3 -I -c 'import json,sys;print(json.load(sys.stdin)["stockBase"])') || return 1
  [[ $base =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "bad stock base in $tag: $base" >&2; return 1; }
  dir=$GATE/reproduce
  rm -rf "$dir" || return 1
  mkdir -p "$dir" || return 1
  if git -C "$REPO" cat-file -e "$tag:firmware-research/strix-$base/stock" 2>/dev/null; then
    git -C "$REPO" archive "$tag" firmware "firmware-research/strix-$base/stock" | tar -x -C "$dir" || return 1
    stock=$dir/firmware-research/strix-$base/stock/Strix-OS-$base-original.zip
  else
    # The tag's base keeps its stock ZIP outside the repo (1.0.6.11): the tag's own build.py names it.
    git -C "$REPO" archive "$tag" firmware | tar -x -C "$dir" || return 1
    stock=$(python3 -I "$dir/firmware/build.py" --show stock-zip --inputs "$TURBO_INPUTS") || return 1
  fi
  [[ -f $stock ]] || { echo "stock ZIP for $tag not found" >&2; return 1; }
  # The image with the LLVM version the tag pins (its build-inputs.json "toolchain"), from this tree's recipe.
  image=$(bash "$TCRUN" --pins "$dir/firmware/build-inputs.json" --ensure) || return 1
  report set fwReproduceImage "$image" || return 1
  printf 'toolchain image %s\n' "$image"
  bash "$TCRUN" --pins "$dir/firmware/build-inputs.json" --ro "$stock" --rw "$dir" -- \
    python3 -I "$dir/firmware/build.py" --stock "$stock" --llvm-bin "$TC" --out "$dir/out" || return 1
  for file in "$dir"/out/StrixOS-*.zip; do [[ -f $file ]] && zips+=("$file"); done
  [[ ${#zips[@]} == 1 ]] || { echo "expected exactly one StrixOS-*.zip in $dir/out" >&2; return 1; }
  printf 'tag %s\nzip %s\n' "$tag" "$(basename "${zips[0]}")"
  printf 'sha256 %s\n' "$(shasum -a 256 "${zips[0]}" | cut -d' ' -f1)"
}
if [[ $firmware_only == 1 ]]; then
  # Lanes: the toolchain, the tree build and its audit | the rebase check and the layout steps | the source audit;
  # then, once the build and the layout steps passed, fw-tests and fw-reproduce at the same time.
  active=lanes
  lane build toolchain:toolchain_stage fw-build:fw_build_stage fw-audit:fw_audit_stage
  lane layout fw-rebase:fw_rebase_stage fw-layout:fw_layout_stage
  lane audit source-audit:source_audit_stage
  lanes_wait build layout
  lane tests fw-tests:fw_tests_stage
  lane reproduce fw-reproduce:fw_reproduce_stage
  lanes_wait
  printf 'toolchain image: %s\n' "$(report_field toolchainImage)"
  printf 'fw-reproduce image: %s\n' "$(report_field fwReproduceImage)"
  for name in private build symbols pins test package-test host1021 host1037 preview; do report skip "$name" '--firmware-only'; done
  report skip fw-tree-pin '--firmware-only (no release ZIP; fw-build made the plain build)'
  active=finish
  report finish PASS "$started" 0 ''
  if [[ -n $tree_zip_arg ]]; then
    echo 'GATE PASS (firmware-only, compile-only build; tree ZIP given, not built)'
  else
    echo 'GATE PASS (firmware-only, plain build)'
  fi
  trap - EXIT
  exit 0
fi
stage private private_stage
stage build build_stage
stage symbols symbols_stage
stage pins pins_stage
run_firmware=run
run_phone=run
cache_firmware=
cache_phone=
if [[ $only_build == 1 ]]; then
  stage fw-layout fw_layout_stage
  for name in toolchain cache fw-tree-pin test package-test host1021 host1037 source-audit preview; do report skip "$name" '--only-build'; done
elif [[ $skip_tests == 1 ]]; then
  active=lanes
  lane layout fw-layout:fw_layout_stage
  report skip toolchain '--skip-tests (no stage left that compiles firmware)'
  for name in cache fw-tree-pin test package-test host1021 host1037; do report skip "$name" '--skip-tests'; done
  lane audit source-audit:source_audit_stage
  if [[ $preview == 1 ]]; then lane preview preview:preview_stage; else report skip preview 'not requested'; fi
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
  # Lanes: the layout steps | the tree build (fw-tree-pin; at release, fw-build first and fw-audit after) |
  # package-test, then host1021 and host1037 (they rebuild build/mapkit, which package-test reads) | the source audit | at release,
  # fw-rebase and fw-reproduce | the previews. test starts once the layout steps and fw-tree-pin passed (it skips the
  # steps fw-layout ran and reads that build). A half the cache skips leaves out its stages and its test.py groups.
  active=lanes
  if [[ $run_firmware == run ]]; then
    lane layout fw-layout:fw_layout_stage
    if [[ $level == release ]]; then
      lane firmware fw-build:fw_build_stage fw-tree-pin:fw_tree_pin_stage fw-audit:fw_audit_stage
    else
      lane firmware fw-tree-pin:fw_tree_pin_stage
    fi
  else
    for name in fw-layout fw-tree-pin; do report skip "$name" "$cache_firmware"; done
  fi
  if [[ $run_phone == run ]]; then
    lane package package-test:package_test_stage host1021:host1021_stage host1037:host1037_stage
  else
    for name in package-test host1021 host1037; do report skip "$name" "$cache_phone"; done
  fi
  lane audit source-audit:source_audit_stage
  if [[ $level == release ]]; then
    lane rebase fw-rebase:fw_rebase_stage
    lane reproduce fw-reproduce:fw_reproduce_stage
  else
    for name in fw-rebase fw-build fw-audit fw-reproduce; do report skip "$name" 'release level only'; done
  fi
  if [[ $preview == 1 ]]; then lane preview preview:preview_stage; else report skip preview 'release level (or --preview) only'; fi
  if [[ $run_firmware == run || $run_phone == run ]]; then
    [[ $run_firmware == skip ]] || lanes_wait layout firmware
    lane test test:test_stage
  else
    report skip test 'both halves: a recorded pass with the same inputs'
  fi
  lanes_wait
  [[ $level != release ]] || printf 'fw-reproduce image: %s\n' "$(report_field fwReproduceImage)"
fi
active=timings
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
python3 -I - "$REPORT" <<'PY'
import json,sys
report=json.load(open(sys.argv[1]))
for skip in report['skipped']:print('skipped %s: %s'%(skip['name'],skip['reason']))
print('GATE PASS (%s level) %s s'%(report.get('level','commit'),report['seconds']))
PY
trap - EXIT
