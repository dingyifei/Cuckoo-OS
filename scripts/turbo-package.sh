#!/bin/bash
set -euo pipefail
umask 077
# never installs to a device
REPO=$(cd "$(dirname "$0")/.." && pwd)
ED=$REPO/ios-addon
PINS=$REPO/firmware/tools/phone_pins.py
TURBO_INPUTS=${TURBO_INPUTS:-"$HOME/projects/personal/turboio-inputs"}
export TURBO_INPUTS   # the firmware build and phone_pins.py read it
unset $(git rev-parse --local-env-vars)   # git means this script's own repository, whatever GIT_DIR and the others name
export GIT_NO_REPLACE_OBJECTS=1           # and its objects themselves, not a local replacement of them
source "$REPO/scripts/clean-commit.sh"
apple_ai_out=''
apple_args=()
# --host is required; there is no default host, and 1037-full is the only one: RayNeo AI 1.0.37/557 from the stock app in
# TURBO_APP1037 (package.env or the environment), with the route patch at its offsets. Every TMG transfer frame needs one
# authorization on the phone. It must be built with --wire-log. The download-only build (--host 1037) isn't packaged.
# --release cN: build release cN of ios-addon/releases.json: the addon is compiled with TIO_RELEASE=cN (that release's
# FirmwarePins.h block) and the app bundles that release's two ZIPs: the TMG build, and RayNeo's own firmware of its base
# (STOCK-<base>). The release's hosts (releases.json) must list the --host given. Without --release the
# build is the only release made for that host; with several, --release is required, and only the newest is packaged: this tree's code is
# the newest release's, and an older one is packaged from its tag app/cN.
# Which TMG ZIP: a released label's (it has an fw/<label> tag) is found under $TURBO_INPUTS at the path releases.json names, and
# refused unless it is the ZIP that the tag records (phone_pins.py --resolve); so is RayNeo's, by its own pin. For the label of
# this tree while it has no tag, no stored ZIP is ever read. The run builds the ZIP itself from the commit that is checked out
# (firmware/toolchain/build.sh --ref), which must be clean, and makes the pins from that ZIP. It goes on only when the last full
# gate run passed at the candidate or release level on that commit, that firmware and this release, and signs only while the commit is
# still the same.
# The phone code: a run that writes a package signs only a clean commit, whatever its firmware. With released firmware that commit is the
# one of the tag app/cN, or the last full gate run passed on it as above. The run prints which of the two it was.
# --wire-log (required): the addon is built with the passive channel recorder (TIO_WIRE_LOG=1).
# --build-only: build and check the addon as a package run would, then stop before
# anything touches the signing identity or writes a package.
# --pins-dir DIR (only with --build-only, for the gate): the pins of a release whose firmware is this tree's, already made from
# the gate's own build; no firmware is built or read then.
# The package goes to $TURBO_INPUTS/package, the same folder every run: the new package takes the old one's place only after
# it passed every check, and only when a signed-* folder beside it holds the old one's IPA: the old package is deleted. --out <new-directory> puts it there instead. The label names the run in its report and the timings.
host=''
release=''
wire_log=0
build_only=0
out_dir=''
pins_dir=''
usage='Usage: turbo-package.sh --host 1037-full [--apple-ai <new-directory>] [--release cN] [--wire-log] [--build-only [--pins-dir <directory>] | --out <new-directory>] <label>'
while [[ $# -gt 1 ]]; do
  case "$1" in
    --apple-ai) [[ -n ${2:-} && -z $apple_ai_out ]] || { echo "$usage" >&2; exit 2; }; apple_ai_out=$2; shift 2 ;;
    --host)
      [[ -z $host ]] || { echo "$usage" >&2; exit 2; }
      case ${2:-} in
        1037-full) host=$2; shift 2 ;;
        107|1011|1011-full|1021|1021-full) printf 'PACKAGE FAIL: --host %s is no longer supported; the host is 1037-full\n' "$2" >&2; exit 2 ;;
        1037) printf 'PACKAGE FAIL: --host %s (download-only) is not packaged; the host is 1037-full\n' "$2" >&2; exit 2 ;;
        *) echo "$usage" >&2; exit 2 ;;
      esac ;;
    --release) [[ ${2:-} =~ ^c[0-9]+$ && -z $release ]] || { echo "$usage" >&2; exit 2; }; release=$2; shift 2 ;;
    --wire-log) wire_log=1; shift ;;
    --build-only) build_only=1; shift ;;
    --pins-dir) [[ -n ${2:-} && $2 != -* && -z $pins_dir ]] || { echo "$usage" >&2; exit 2; }; pins_dir=$2; shift 2 ;;
    --out) [[ -n ${2:-} && $2 != -* && -z $out_dir ]] || { echo "$usage" >&2; exit 2; }; out_dir=$2; shift 2 ;;
    *) echo "$usage" >&2; exit 2 ;;
  esac
done
if [[ $# != 1 || ! $1 =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
  echo "$usage" >&2
  exit 2
fi
label=$1
[[ -n $host ]] || { echo 'PACKAGE FAIL: --host is required: --host 1037-full' >&2; echo "$usage" >&2; exit 2; }
[[ $wire_log == 1 ]] || { echo 'PACKAGE FAIL: --host 1037-full is the recorder: add --wire-log' >&2; exit 2; }
[[ $build_only == 0 || -z $out_dir ]] || { echo 'PACKAGE FAIL: --build-only writes no package: leave out --out' >&2; exit 2; }
[[ $build_only == 1 || -z $pins_dir ]] || { echo 'PACKAGE FAIL: --pins-dir goes only with --build-only: a package run makes its pins itself' >&2; exit 2; }
if [[ -n $pins_dir ]]; then pins_dir=$(cd "$pins_dir" 2>/dev/null && pwd -P) || { echo 'PACKAGE FAIL: no such folder for --pins-dir' >&2; exit 2; }; fi
# The logs of a run: a passed package run moves them into its package, a passed --build-only run removes them, a failed run
# keeps them here.
tmp=${TMPDIR:-/tmp}
WORK_LOGS=$(mktemp -d "${tmp%/}/turbo-package-$label.XXXXXX")
LOG_DIR=$WORK_LOGS
REPORT=$LOG_DIR/harness-report.json
printf '{"stages":[]}\n' >"$REPORT"
started=$(python3 -c 'import time; print(time.monotonic())')
active=setup
status=FAIL
FINAL=''   # the package's folder
STAGE=''   # the unfinished folder next to it
BUILT=''   # the firmware this run builds
# write_report <harness-report.json> <status> <exit code> <stage>: the run's result.
write_report() {
  python3 - "$1" "$started" "$2" "$3" "$4" "$FINAL" "$label" <<'PY'
import json,os,sys,time
path,start,status,code,stage,out,label=sys.argv[1:]
with open(path) as stream: data=json.load(stream)
data.update(label=label,status=status,passed=status=='PASS',exitCode=int(code),stage=stage,
            seconds=round(time.monotonic()-float(start),3),output=out if status=='PASS' else '',deviceIO=False)
with open(path+'.tmp','w') as stream: json.dump(data,stream,indent=2); stream.write('\n')
os.replace(path+'.tmp',path)
PY
}
finish() {
  local rc=$?
  trap - EXIT
  trap '' HUP INT TERM   # a second Ctrl-C must not cut the cleanup short
  [[ -z $STAGE ]] || rm -rf "$STAGE" || true
  [[ -z $BUILT ]] || rm -rf "$BUILT" || true
  if [[ $status == PASS ]]; then
    rm -rf "$WORK_LOGS"
  else
    printf 'logs: %s\n' "$LOG_DIR" >&2
    write_report "$REPORT" "$status" "$rc" "$active"
  fi
}
trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
keychain_error() {
  LC_ALL=C grep -Eiq 'errSecInternalComponent|keychain[^[:cntrl:]]*(locked|is not unlocked)|user interaction is not allowed|interaction with the Security Server is not allowed' "$1"
}
run_logged() {
  local name=$1 rc begin
  shift
  active=$name
  begin=$(python3 -c 'import time; print(time.monotonic())')
  set +e
  "$@" >"$LOG_DIR/$name.log" 2>&1
  rc=$?
  set -e
  python3 - "$REPORT" "$name" "$begin" "$rc" <<'PY'
import json,os,sys,time
path,name,start,code=sys.argv[1:]
with open(path) as stream: data=json.load(stream)
data['stages'].append({'name':name,'status':'PASS' if code=='0' else 'FAIL',
                       'seconds':round(time.monotonic()-float(start),3),
                       'exitCode':int(code),'log':name+'.log'})
with open(path+'.tmp','w') as stream: json.dump(data,stream,indent=2); stream.write('\n')
os.replace(path+'.tmp',path)
PY
  if [[ $rc != 0 ]]; then
    if keychain_error "$LOG_DIR/$name.log"; then
      status=BLOCKED
      echo 'PACKAGE BLOCKED: keychain' >&2
      exit 3
    fi
    printf 'PACKAGE FAIL: %s (see %s)\n' "$name" "$LOG_DIR/$name.log" >&2
    exit 1
  fi
}
# Ignore inherited credentials and paths; require the external configuration.
# Only the stock 1.0.37 app may come from the environment (turbo-gate.sh passes it); its bytes are pinned in package.mjs.
inherited_app1037=${TURBO_APP1037:-}
unset TURBO_APP1037
unset TURBO_PROFILE TURBO_SIGN_ID TURBO_DEVICE
[[ -f "$TURBO_INPUTS/package.env" ]] || { echo 'PACKAGE FAIL: missing external package.env' >&2; exit 1; }
set -a
source "$TURBO_INPUTS/package.env"
set +a
# Build flags come only from the options below, never from the caller's environment
# or package.env: the addon build also runs in an emptied environment (env -i).
for name in $(compgen -e); do [[ $name != TIO_* ]] || unset "$name"; done
TURBO_APP1037=${TURBO_APP1037:-$inherited_app1037}
for name in TURBO_PROFILE TURBO_SIGN_ID TURBO_DEVICE TURBO_APP1037; do
  [[ -n ${!name:-} ]] || { printf 'PACKAGE FAIL: package.env must set %s\n' "$name" >&2; exit 1; }
done
# Without --release, the build is the only release in releases.json made for this host; with several, --release is required.
if [[ -z $release ]]; then
  release=$(python3 -I -c 'import json,sys
names=[n for n,r in json.load(open(sys.argv[1]))["releases"].items() if sys.argv[2] in r["hosts"]]
if len(names)!=1: sys.exit("several releases in releases.json: pass --release cN")
print(names[0])' "$ED/releases.json" "$host") || { echo 'PACKAGE FAIL: no single release to build for this host; pass --release cN' >&2; exit 2; }
fi
# The release must be built for this host: releases.json lists its hosts.
release_built_for() {
  python3 -I -c 'import json,sys
r=json.load(open(sys.argv[1]))["releases"].get(sys.argv[2])
sys.exit(0 if isinstance(r,dict) and isinstance(r.get("hosts"),list) and sys.argv[3] in r["hosts"] else 1)' "$ED/releases.json" "$1" "$2"
}
release_built_for "$release" "$host" || { echo "PACKAGE FAIL: release $release is not built for --host $host (releases.json hosts)" >&2; exit 2; }
# The addon is built from this tree's code, which is the newest release's and the only one that the gate tests: under an older release's name
# it would be another app than the one that was released.
newest=$(python3 -I -c 'import json,sys
print(max(json.load(open(sys.argv[1]))["releases"],key=lambda n:int(n[1:])))' "$ED/releases.json")
[[ $release == "$newest" ]] || { echo "PACKAGE FAIL: this tree packages $newest; check out app/$release to package $release" >&2; exit 2; }
# What is packaged here is what the gate tested: its last full run passed with every check on this very commit, so on this phone code and
# this script too, and its own build of the tree is the same ZIP, byte for byte.
gate_passed_on() {
  python3 -I -c 'import json,sys
try: r=json.load(open(sys.argv[1]))
except (OSError,ValueError): sys.exit("there is no report of a full gate run")
if (r.get("status"),r.get("level")) not in (("PASS","candidate"),("PASS","release")): sys.exit("the last full gate run is %s at the %s level"%(r.get("status"),r.get("level")))
if not r.get("commit"): sys.exit("the last full gate run names no commit: the checkout had changes, or changed during the run")
if r["commit"]!=sys.argv[2]: sys.exit("the last full gate run tested commit %s, not %s"%(r["commit"],sys.argv[2]))' "$ED/build/gate/report.json" "$1"
}
gate_passed() {
  gate_passed_on "$commit" || return 1
  cmp "$BUILT/fw/$1" "$ED/build/gate/fw-build/$1" >&2 || { echo 'the firmware of this commit is not the one that the last full gate run tested' >&2; return 1; }
}
# The package in the fixed folder, which a run without --out replaces and deletes, is kept somewhere: a signed-* folder beside it has the
# same IPA, byte for byte. What is no package folder is left to check_final.
package_kept() {
  local old=$TURBO_INPUTS/package kept
  [[ ! -L $old && -f $old/report.json && -f $old/TurboIO-local-only.ipa ]] || return 0
  for kept in "$TURBO_INPUTS"/signed-*/TurboIO-local-only.ipa; do
    ! cmp -s "$old/TurboIO-local-only.ipa" "$kept" || return 0
  done
  printf "PACKAGE FAIL: %s holds a package that no signed-* folder beside it has, and a run without --out replaces it. Keep it first (cp -Rc '%s' '%s/signed-<date-time>-<name>'), or delete it\n" "$old" "$old" "$TURBO_INPUTS" >&2
  return 1
}
# Asked before anything is built, and again before the move (check_final).
[[ $build_only == 1 || -n $out_dir ]] || package_kept || exit 1
# Where the TMG ZIP comes from follows from the label of the release alone (phone_pins.py --source): "released" or "tree". No
# answer, or any other, stops the run.
firmware=''
commit=''         # the commit that a candidate's firmware is built from
phone_commit=''   # the commit of the phone code, and why it may be packaged
phone_rule=''
by_gate='the last full gate run passed on it'
fw_source=$(python3 -I "$PINS" --source "$release") || { echo "PACKAGE FAIL: no firmware for release $release" >&2; exit 1; }
case $fw_source in
  released)
    [[ -z $pins_dir ]] || { echo "PACKAGE FAIL: the firmware of release $release is released: leave out --pins-dir" >&2; exit 2; }
    # The tag of the firmware says nothing about the phone code that goes with it.
    if [[ $build_only == 0 ]]; then
      phone_commit=$(clean_commit) || { echo "PACKAGE FAIL: release $release is packaged only from a clean commit" >&2; exit 1; }
      if [[ $(git -C "$REPO" rev-parse --verify --quiet "refs/tags/app/$release^{commit}") == "$phone_commit" ]]; then
        phone_rule="it is the tag app/$release, so the gate was not asked"
      else
        gate_passed_on "$phone_commit" || { echo "PACKAGE FAIL: release $release is packaged only from the tag app/$release, or after scripts/turbo-gate.sh --candidate on this commit, as the last gate run" >&2; exit 1; }
        phone_rule=$by_gate
      fi
    fi
    firmware=$(python3 -I "$PINS" --resolve "$release" --inputs "$TURBO_INPUTS") || { echo "PACKAGE FAIL: no checked ZIP for release $release" >&2; exit 1; }
    ;;
  tree)
    if [[ -z $pins_dir ]]; then
      commit=$(clean_commit) || { echo "PACKAGE FAIL: the firmware of release $release is not released: it is built only from a clean commit" >&2; exit 1; }
      phone_commit=$commit
      phone_rule=$by_gate
      mkdir -p "$ED/build"
      BUILT=$(mktemp -d "$ED/build/candidate.XXXXXX")
      run_logged firmware-build bash "$REPO/firmware/toolchain/build.sh" "$BUILT/fw" --ref "$commit"
      zip_name=$(python3 -I "$REPO/firmware/build.py" --show archive-name)
      active=firmware-gated
      gate_passed "$zip_name" || { echo 'PACKAGE FAIL: run scripts/turbo-gate.sh --candidate on this commit, as the last gate run' >&2; exit 1; }
      run_logged firmware-pins python3 -I "$PINS" --tree "$BUILT/fw" --release "$release" --out "$LOG_DIR/pins" --inputs "$TURBO_INPUTS"
      # The gate tests one release, the newest, and keeps the pins it made for it. They must be these: the same release on the same ZIPs.
      active=firmware-gated
      diff -rq "$LOG_DIR/pins" "$ED/build/gate/pins" >&2 || { echo "PACKAGE FAIL: the last full gate run did not test release $release as it is now: run scripts/turbo-gate.sh --candidate on this commit, as the last gate run" >&2; exit 1; }
      firmware=$BUILT/fw/$zip_name
      pins_dir=$LOG_DIR/pins
      cp "$BUILT/fw/audit.json" "$BUILT/fw/identity.sha256" "$LOG_DIR/"
      printf '%s\n' "$commit" >"$LOG_DIR/firmware-commit.txt"
    fi
    ;;
  *) echo "PACKAGE FAIL: phone_pins.py --source gave no clear answer for release $release: $fw_source" >&2; exit 1 ;;
esac
# The release's second package, RayNeo's own firmware: its label, then its checked ZIP.
stock_label=$(python3 -I -c 'import json,sys
r=json.load(open(sys.argv[1]))["releases"][sys.argv[2]]
print(next(p["label"] for p in r["packages"][1:] if p["label"]=="STOCK-"+r["stockBase"]))' "$ED/releases.json" "$release") || { echo "PACKAGE FAIL: release $release has no stock package" >&2; exit 1; }
stock_firmware=$(python3 -I "$PINS" --resolve "$release" --package "$stock_label" --inputs "$TURBO_INPUTS") || { echo "PACKAGE FAIL: no checked ZIP for package $stock_label of release $release" >&2; exit 1; }
# Every package run builds the addon itself, so a dylib left over
# from an earlier build (other flags, other commit) is never packaged. The flag
# sets are the ones these builds already used: the gate's set by default, the
# Apple AI set with --apple-ai. The wire log goes into both.
if [[ -n "$apple_ai_out" ]]; then
  build_flags=(TIO_APPLE_AI=1 TIO_MAPKIT_ENABLED=1 TIO_IMAGE_RX_LAB=1 TIO_DISPLAY_PHONE=1 TIO_DISPLAY_FLASH=1 TIO_OTA_FLASH_ENABLED=1 TIO_CLASSIC_BINDINGS=1)
else
  build_flags=(TIO_MAPKIT_ENABLED=1 TIO_IMAGE_RX_LAB=1 TIO_IMAGE_RX_WIDE=1 TIO_DISPLAY_PHONE=1 TIO_DISPLAY_FLASH=1 TIO_OTA_FLASH_ENABLED=1 TIO_CLASSIC_BINDINGS=1)
fi
build_flags+=(TIO_WIRE_LOG=1 TIO_RELEASE="$release")
pins_args=()   # the pins of this run for package.mjs, where the release has none in the repository
if [[ -n $pins_dir ]]; then
  build_flags+=(TIO_PINS_DIR="$pins_dir")
  pins_args=(--pins-dir "$pins_dir" --firmware-commit "$commit")
fi
ADDON=$ED/build/mapkit/TurboIOPrivateAddon.dylib
rm -f "$ADDON"
[[ ! -e "$ADDON" ]] || { echo 'PACKAGE FAIL: cannot remove the previous addon build' >&2; exit 1; }
printf '%s\n' "${build_flags[@]}" >"$LOG_DIR/addon-flags.txt"
# The dylibs are reproducible only with the same Xcode and SDK (C13's addon, rebuilt
# from its commit after an Xcode update, differed in the SDK version load commands).
{ xcodebuild -version; printf 'iphoneos SDK %s\n' "$(xcrun --sdk iphoneos --show-sdk-build-version)"; } >"$LOG_DIR/toolchain.txt" 2>&1 || true
run_logged addon-build env -i PATH="$PATH" HOME="$HOME" ${DEVELOPER_DIR:+DEVELOPER_DIR="$DEVELOPER_DIR"} "${build_flags[@]}" bash "$ED/build.sh" embedded com.rayneo.venus.pub
[[ -f "$ADDON" ]] || { echo 'PACKAGE FAIL: the addon was not built in this run' >&2; exit 1; }
addon_check() {
  local symbols
  symbols=$(nm "$ADDON")
  grep -Eq ' _TIOWireLogStart$' <<<"$symbols" || { echo 'the wire log is missing from the addon' >&2; return 1; }
  # The addon names its release once; it must be the requested one (the only release without --release).
  local want=$release
  [[ $(grep -a -o 'ota release=[a-z0-9]*; ' "$ADDON" | sort -u) == "ota release=$want; " ]] || { echo "addon is not release $want" >&2; return 1; }
  grep -a -o "ota release=$want; [^\"]*target Strix OS [0-9.]*" "$ADDON" | head -n 1 >&2
  # The same marker names the stock package.
  grep -aFq "; package=$stock_label; zip=" "$ADDON" || { echo "addon does not carry package $stock_label" >&2; return 1; }
  shasum -a 256 "$ADDON" | cut -d' ' -f1
}
run_logged addon-check addon_check
# Everything after this point uses a private copy of the checked dylib, so a later
# build into build/mapkit cannot change what is signed. Its SHA-256 is checked
# again right before packaging.
addon_sha=$(tail -n 1 "$LOG_DIR/addon-check.log")
mkdir "$LOG_DIR/addon"
cp -p "$ADDON" "$LOG_DIR/addon/TurboIOPrivateAddon.dylib"
ADDON=$LOG_DIR/addon/TurboIOPrivateAddon.dylib
addon_unchanged() { [[ $(shasum -a 256 "$ADDON" | cut -d' ' -f1) == "$addon_sha" ]] || { echo 'addon changed after its check' >&2; return 1; }; }
run_logged addon-copy addon_unchanged
if [[ -n "$apple_ai_out" ]]; then
  run_logged apple-ai-build python3 "$ED/apple-ai/build.py" --out "$apple_ai_out"
  apple_args=(--apple-ai-dylib "$(cd "$apple_ai_out" && pwd)/TurboAppleAI.dylib")
fi
download_only_guard() {
  local symbols name
  symbols=$(nm -g "$1")
  for name in _TIOOTAFlashBlockCall _TIOOTADownloadOnlyHost _TIOOTADownloadOnlyBlockCall _TIOOTADownloadOnlyGuardMarker \
    _TIOInstallGlassesChannelHook _TIOGlassesChannelHookFailure _TIOChannelHookTargetFailure \
    _TIODownloadOnlyGuardActiveFor _TIOFirmwareExportSafetyModel _TIOHostDownloadOnlyGuardActive \
    _TIOStockTeleprompterSendAllowed; do
    grep -Eq " $name\$" <<<"$symbols" || { echo "missing $name" >&2; return 1; }
  done
  grep -aFq 'ota guard=DOWNLOAD-ONLY-GUARD-04; flag-independent; businessId above 255 refused; stock teleprompter sendFile allow-listed' "$1" || { echo 'missing download-only guard marker' >&2; return 1; }
  [[ $(LC_ALL=C grep -aoE 'ota guard=[A-Z0-9-]*DOWNLOAD[A-Z-]*GUARD-[0-9]*' "$1" | sort -u) == 'ota guard=DOWNLOAD-ONLY-GUARD-04' ]] || { echo 'an older download-only guard marker' >&2; return 1; }
}
# The build needs the flag-independent full-host gate (its marker and the functions it names) and the
# download-only guard, which takes over if the profile marker is ever missing.
full_host_guard() {
  local symbols name
  download_only_guard "$1" || return 1
  symbols=$(nm -g "$1")
  for name in _TIOOTAFullHost _TIOOTAFullHostGuardMarker _TIOOTAFlashBlockCallSnapshot _TIOOTAFlashAuthorize \
    _TIOOTAFlashNoteRefused; do
    grep -Eq " $name\$" <<<"$symbols" || { echo "missing $name" >&2; return 1; }
  done
  grep -aFq 'ota guard=FULL-HOST-GATE-01; flag-independent; business 9 transfer frames refused without one confirmation; reads and the exact size query pass' "$1" || { echo 'missing full host gate marker' >&2; return 1; }
}
phone_note() { printf 'phone code: commit %s: %s\n' "$phone_commit" "$phone_rule"; }
# What a candidate run says at its end, whatever else it prints.
candidate_note() {
  [[ -z $commit ]] || printf 'CANDIDATE %s built from commit %s, not released\n' "$(cat "$REPO/firmware/RELEASE")" "$commit"
}
# The commit that this run started from is still checked out and clean.
commit_unchanged() { [[ $(clean_commit) == "$phone_commit" ]] || { echo "the checkout is no longer the clean commit $phone_commit that this run started from" >&2; return 1; }; }
if [[ $build_only == 1 ]]; then
  run_logged full-host-guard full_host_guard "$ADDON"
  if [[ -n $phone_commit ]]; then run_logged commit-unchanged commit_unchanged; fi
  status=PASS
  active=complete
  # The checked copy goes with the logs, so name the build it was copied from.
  printf 'built %s (%s, release %s)\n' "$ED/build/mapkit/TurboIOPrivateAddon.dylib" "$addon_sha" "$release"
  candidate_note
  exit 0
fi
[[ -f "$TURBO_PROFILE" && -f "$firmware" && -f "$stock_firmware" && -d "$TURBO_APP1037" ]] || { echo 'PACKAGE FAIL: missing configured input' >&2; exit 1; }
FINAL=$TURBO_INPUTS/package
if [[ -n $out_dir ]]; then
  parent=$(cd "$(dirname "$out_dir")" 2>/dev/null && pwd -P) || { echo 'PACKAGE FAIL: the folder that --out goes into does not exist' >&2; exit 1; }
  # A run without --out replaces the fixed folder whole, so a package put inside it would be lost.
  above=$parent
  while [[ $above != / ]]; do
    [[ ! $above -ef $FINAL ]] || { printf 'PACKAGE FAIL: --out is inside %s, which the next run replaces\n' "$FINAL" >&2; exit 1; }
    above=$(dirname "$above")
  done
  FINAL=$parent/$(basename "$out_dir")
fi
# --out must be a new path. The fixed folder may exist, but only as a real folder that holds a package.
check_final() {
  [[ -e "$FINAL" || -L "$FINAL" ]] || return 0
  [[ -z $out_dir ]] || { echo 'PACKAGE FAIL: output already exists' >&2; exit 1; }
  [[ ! -L "$FINAL" && -d "$FINAL" && -f "$FINAL/report.json" && -f "$FINAL/TurboIO-local-only.ipa" ]] || { printf 'PACKAGE FAIL: %s is not a package folder of this script, so it is not replaced\n' "$FINAL" >&2; exit 1; }
  package_kept || exit 1
}
check_final
# Built and checked next to the final folder, on the same volume, so the move at the end is one rename.
STAGE=$(mktemp -d "$FINAL.unfinished.XXXXXX")
OUT=$STAGE/package
# The local codesign manual documents that --dryrun uses the identity and
# normal access checks but discards the signature without writing anything.
# Probe once because package.mjs deliberately hides child-process stderr.
run_logged signing-preflight codesign --dryrun --force --sign "$TURBO_SIGN_ID" --timestamp=none "$ADDON"
full_profile=ios1037
# Fail closed unless the addon carries this host's gate and guard (package.mjs repeats this check).
run_logged full-host-guard full_host_guard "$ADDON"
# The tag rule for every ZIP that releases.json lists, and the committed pins against those ZIPs.
run_logged phone-pins python3 -I "$PINS" --check "$ED" --inputs "$TURBO_INPUTS"
run_logged commit-unchanged commit_unchanged
phone_note >"$LOG_DIR/phone-commit.txt"
# Route patch (pinned output) and the two ZIPs; no device-model list.
run_logged addon-unchanged addon_unchanged
run_logged package node "$ED/package.mjs" --host "$full_profile" --app "$TURBO_APP1037" --addon "$ADDON" \
  --profile "$TURBO_PROFILE" --identity "$TURBO_SIGN_ID" --device "$TURBO_DEVICE" \
  --out "$OUT" --bundle com.rayneo.venus.pub --firmware "$firmware" --stock-firmware "$stock_firmware" --release "$release" --phone-commit "$phone_commit" ${pins_args[@]+"${pins_args[@]}"} ${apple_args[@]+"${apple_args[@]}"}
run_logged codesign codesign --verify --deep --strict "$OUT/Payload/Runner.app"
run_logged unzip unzip -tq "$OUT/TurboIO-local-only.ipa"
run_logged report python3 - "$OUT" "$release" "${pins_dir:-$ED}" "$full_profile" "$commit" "$phone_commit" <<'PY'
import hashlib,json,pathlib,plistlib,sys,zipfile
out=pathlib.Path(sys.argv[1])
profile=sys.argv[4]
assert profile=='ios1037', 'unknown full host profile'
with (out/'report.json').open() as stream: report=json.load(stream)
assert report['status']=='SIGNED_NOT_DEVICE_ACCEPTED', 'unexpected package status'
assert report['release']==sys.argv[2], 'unexpected release'
assert (report['candidate'],report.get('firmwareCommit',''))==(sys.argv[5]!='',sys.argv[5]), 'the report does not say whether the firmware is a candidate, or names another commit'
assert report.get('phoneCommit')==sys.argv[6], 'the report does not name the commit of the phone code'
assert report['hostProfile']==profile and report['flashAuthorized'] is False, 'unexpected host profile or flash authorization'
assert report['routePatched'] is True and report['firmwareBundled'] is True, 'full host build lacks its route patch or ZIP'
app=out/'Payload/Runner.app'
info=plistlib.loads((app/'Info.plist').read_bytes())
assert info.get('TIOHostProfile')==profile, 'missing full host profile marker'
assert 'UISupportedDevices' not in info, 'unexpected UISupportedDevices'
pins=json.loads((pathlib.Path(sys.argv[3])/('firmware-pins-'+sys.argv[2]+'.json')).read_text())
# Two packages, always: the TMG build first and RayNeo's own firmware of the same base second, the way back from it.
assert pins['stockBase']=='1.0.7.22', 'release and host profile do not belong together'
assert [e['kind'] for e in pins['packages']]==['TMG','STOCK'] and pins['packages'][1]['name']=='STOCK-1.0.7.22', 'a release must carry a TMG build and RayNeo\'s 1.0.7.22 second'
first='TurboWeReadCandidate.zip'
assert (app/first).exists(), 'missing firmware resource'
# The ZIP inside the signed IPA is the selected release's ZIP, byte for byte.
with zipfile.ZipFile(out/'TurboIO-local-only.ipa') as ipa: bundled=ipa.read('Payload/Runner.app/'+first)
assert len(bundled)==pins['zipBytes'] and hashlib.sha256(bundled).hexdigest()==pins['zipSHA256'], 'bundled ZIP in the signed IPA is not the release ZIP'
assert report['firmwareSHA256']==pins['zipSHA256'], 'report names another ZIP'
# Every package of the release is in the signed IPA under its resource name, byte for byte, and the report lists them.
entries=pins['packages']
assert entries[0]['resource']==first and entries[0]['zipSHA256']==pins['zipSHA256'], 'first package is not the release ZIP'
with zipfile.ZipFile(out/'TurboIO-local-only.ipa') as ipa:
    for entry in entries:
        bundled=ipa.read('Payload/Runner.app/'+entry['resource'])
        assert len(bundled)==entry['zipBytes'] and hashlib.sha256(bundled).hexdigest()==entry['zipSHA256'], 'bundled ZIP in the signed IPA is not package '+entry['name']
# The app's top folder holds the release's ZIPs and no other.
with zipfile.ZipFile(out/'TurboIO-local-only.ipa') as ipa: top=sorted(n.split('/')[-1] for n in ipa.namelist() if n.startswith('Payload/Runner.app/') and n.count('/')==2 and n.lower().endswith('.zip'))
assert top==sorted(e['resource'] for e in entries), 'other ZIPs in the app: '+', '.join(top)
# Nor is there another firmware ZIP in any folder or under any other name: it is told by what is in it, as in package.mjs (bundledFirmware).
firmware=[]
with zipfile.ZipFile(out/'TurboIO-local-only.ipa') as ipa:
    for n in ipa.namelist():
        with ipa.open(n) as stream:
            if stream.read(4)==b'PK\x03\x04' and b'OtaFileInfo.json' in stream.read(): firmware.append(n)
assert sorted(firmware)==sorted('Payload/Runner.app/'+e['resource'] for e in entries), 'the signed IPA holds %d firmware ZIPs, not the %d of the release: %s'%(len(firmware),len(entries),', '.join(sorted(firmware)))
assert [(e['name'],e['zipSHA256']) for e in report['packages']]==[(e['name'],e['zipSHA256']) for e in entries], 'report lists other packages'
assert report['postSigningRouteVerified'] is True, 'route records not verified after signing'
digest=hashlib.sha256((out/'TurboIO-local-only.ipa').read_bytes()).hexdigest()
assert report['ipaSHA256']==digest, 'IPA digest mismatch'
print(digest)
PY
active=timings
mkdir -p "$TURBO_INPUTS/baseline"
python3 - "$started" "$TURBO_INPUTS/baseline/timings.txt" "$label" <<'PY'
import sys,time
with open(sys.argv[2],'a') as stream:
    stream.write('turbo-package.sh '+sys.argv[3]+' '+str(round(time.monotonic()-float(sys.argv[1]),3))+' s\n')
PY
active=output
# The checks read Payload; the package is the IPA, its report, the entitlements and the logs.
rm -rf "$OUT/Payload"
cp -Rp "$LOG_DIR" "$OUT/logs"
rm -rf "$OUT/logs/addon"
# Everything the run still says or records about the package is settled before the move: after it, another run may replace the folder.
ipa_sha=$(cat "$OUT/logs/report.log")
write_report "$OUT/logs/harness-report.json" PASS 0 complete
check_final
# From here the run ends within a moment; a signal must not cut the move off from its result.
trap '' HUP INT TERM
# An existing package changes places with the new one in one step (renamex_np, RENAME_SWAP), so the final folder always holds
# a whole package; finish then removes the old one with STAGE. With --out nothing is replaced: a plain rename fails when
# something has taken the path since the check (an empty folder holds nothing to lose).
python3 -I - "$OUT" "$FINAL" "$out_dir" <<'PY' || { printf 'PACKAGE FAIL: cannot move the package to %s\n' "$FINAL" >&2; exit 1; }
import ctypes,os,sys
new,final,out=sys.argv[1:]
if out or not os.path.lexists(final): os.rename(new,final)
elif ctypes.CDLL(None,use_errno=True).renamex_np(os.fsencode(new),os.fsencode(final),2): sys.exit(os.strerror(ctypes.get_errno()))
PY
status=PASS
active=complete
printf '%s\n' "$FINAL"
printf 'ipaSHA256 %s\n' "$ipa_sha"
phone_note
candidate_note
