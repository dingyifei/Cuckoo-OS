#!/bin/bash
set -euo pipefail
umask 077
# never installs to a device
REPO=$(cd "$(dirname "$0")/.." && pwd)
ED=$REPO/ios-addon
TURBO_INPUTS=${TURBO_INPUTS:-"$HOME/projects/personal/turboio-inputs"}
apple_ai_out=''
apple_args=()
# --host is required; there is no default host. 1021 and 1021-full are built from the stock 1.0.21/1 app in TURBO_APP1021,
# 1037-full from the stock 1.0.37/557 app in TURBO_APP1037.
# --host 1021: the download-only 1.0.21/1 build (C19): stock App.framework, no firmware, no flashing.
# --host 1021-full: the full 1.0.21/1 build from TURBO_APP1021: route patch at the 1.0.21 offsets, the TMG ZIP of a
# release built for this host, no device-model list; every TMG transfer frame needs one authorization on the phone.
# --release cN (with --host 1021-full or 1037-full): build release cN of ios-addon/releases.json: the addon is
# compiled with TIO_RELEASE=cN (that release's FirmwarePins.h block) and bundles that release's ZIP, found under
# $TURBO_INPUTS at the path releases.json names and refused unless its size and SHA-256 match. The release's hosts
# (releases.json) must list the --host given. Without --release the build is the only release made for that host
# (1021-full: C39; 1021 carries the pins of the 1021-full release); with several (1037-full: C40 and C41), --release is required. A release that lists a stock package (releases.json
# packages, STOCK-<base>) bundles that ZIP too, resolved and checked the same way (phone_pins.py --package).
# --host 1037-full: RayNeo AI 1.0.37/557, route patch at the 1.0.37 offsets. C40, the recorder and stock flasher: RayNeo's
# own 1.0.7.22 ZIP, no TMG ZIP. C41: the TMG ZIP first and RayNeo's 1.0.7.22 ZIP second. The release entry decides that (the
# kind of its first package), never a missing ZIP. It must be built with --wire-log. TURBO_APP1037 comes from package.env or
# the environment.
# --host 1037 (download-only) isn't packaged.
# --wire-log: build the addon with the passive channel recorder (TIO_WIRE_LOG=1).
# --build-only: build and check the addon as a package run would, then stop before
# anything touches the signing identity or writes a package.
# The package goes to $TURBO_INPUTS/package, the same folder every run: the new package takes the old one's place only after
# it passed every check. --out <new-directory> puts it there instead. The label names the run in its report and the timings.
host=''
release=''
wire_log=0
build_only=0
out_dir=''
usage='Usage: turbo-package.sh --host 1021|1021-full|1037-full [--apple-ai <new-directory>] [--release cN] [--wire-log] [--build-only | --out <new-directory>] <label>'
while [[ $# -gt 1 ]]; do
  case "$1" in
    --apple-ai) [[ -n ${2:-} && -z $apple_ai_out ]] || { echo "$usage" >&2; exit 2; }; apple_ai_out=$2; shift 2 ;;
    --host)
      [[ -z $host ]] || { echo "$usage" >&2; exit 2; }
      case ${2:-} in
        1021|1021-full) host=$2; shift 2 ;;
        1037-full) host=$2; shift 2 ;;
        107|1011|1011-full) printf 'PACKAGE FAIL: --host %s is no longer supported; the hosts are 1021, 1021-full and 1037-full\n' "$2" >&2; exit 2 ;;
        1037) printf 'PACKAGE FAIL: --host %s (download-only) is not packaged; the hosts are 1021, 1021-full and 1037-full\n' "$2" >&2; exit 2 ;;
        *) echo "$usage" >&2; exit 2 ;;
      esac ;;
    --release) [[ ${2:-} =~ ^c[0-9]+$ && -z $release ]] || { echo "$usage" >&2; exit 2; }; release=$2; shift 2 ;;
    --wire-log) wire_log=1; shift ;;
    --build-only) build_only=1; shift ;;
    --out) [[ -n ${2:-} && $2 != -* && -z $out_dir ]] || { echo "$usage" >&2; exit 2; }; out_dir=$2; shift 2 ;;
    *) echo "$usage" >&2; exit 2 ;;
  esac
done
if [[ $# != 1 || ! $1 =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]; then
  echo "$usage" >&2
  exit 2
fi
label=$1
[[ -n $host ]] || { echo 'PACKAGE FAIL: --host is required: --host 1021 (download-only), --host 1021-full or --host 1037-full' >&2; echo "$usage" >&2; exit 2; }
[[ $host != 1037-full || $wire_log == 1 ]] || { echo 'PACKAGE FAIL: --host 1037-full is the recorder: add --wire-log' >&2; exit 2; }
[[ $build_only == 0 || -z $out_dir ]] || { echo 'PACKAGE FAIL: --build-only writes no package: leave out --out' >&2; exit 2; }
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
unset TURBO_PROFILE TURBO_SIGN_ID TURBO_DEVICE TURBO_APP1021
[[ -f "$TURBO_INPUTS/package.env" ]] || { echo 'PACKAGE FAIL: missing external package.env' >&2; exit 1; }
set -a
source "$TURBO_INPUTS/package.env"
set +a
# Build flags come only from the options below, never from the caller's environment
# or package.env: the addon build also runs in an emptied environment (env -i).
for name in $(compgen -e); do [[ $name != TIO_* ]] || unset "$name"; done
required=(TURBO_PROFILE TURBO_SIGN_ID TURBO_DEVICE TURBO_APP1021)
if [[ $host == 1037-full ]]; then
  TURBO_APP1037=${TURBO_APP1037:-$inherited_app1037}
  required=(TURBO_PROFILE TURBO_SIGN_ID TURBO_DEVICE TURBO_APP1037)
fi
for name in "${required[@]}"; do
  [[ -n ${!name:-} ]] || { printf 'PACKAGE FAIL: package.env must set %s\n' "$name" >&2; exit 1; }
done
firmware=''
stock_label=''
stock_firmware=''
stock_args=()
firmware_args=()
stock_only=0
# Without --release, the build is the only release in releases.json made for this host; with several, --release is required.
# Every addon carries one release block (FirmwarePins.h), the download-only builds too, so the name is always known.
explicit_release=$release
if [[ -z $release ]]; then
  release=$(python3 -I -c 'import json,sys
names=[n for n,r in json.load(open(sys.argv[1]))["releases"].items() if ("1021-full" if sys.argv[2]=="1021" else sys.argv[2]) in r["hosts"]]
if len(names)!=1: sys.exit("several releases in releases.json: pass --release cN")
print(names[0])' "$ED/releases.json" "$host") || { echo 'PACKAGE FAIL: no single release to build for this host; pass --release cN' >&2; exit 2; }
fi
# The release must be built for this host: releases.json lists its hosts.
release_built_for() {
  python3 -I -c 'import json,sys
r=json.load(open(sys.argv[1]))["releases"].get(sys.argv[2])
sys.exit(0 if isinstance(r,dict) and isinstance(r.get("hosts"),list) and sys.argv[3] in r["hosts"] else 1)' "$ED/releases.json" "$1" "$2"
}
if [[ $host == 1021 ]]; then
  [[ -z $explicit_release ]] || { echo 'PACKAGE FAIL: --release needs --host 1021-full or 1037-full (a download-only build bundles no release)' >&2; exit 2; }
else
  release_built_for "$release" "$host" || { echo "PACKAGE FAIL: release $release is not built for --host $host (releases.json hosts)" >&2; exit 2; }
  firmware=$(python3 -I "$REPO/firmware/tools/phone_pins.py" --resolve "$release" --inputs "$TURBO_INPUTS") || { echo "PACKAGE FAIL: no checked ZIP for release $release" >&2; exit 1; }
  firmware_args=(--firmware "$firmware")
  # The release's stock package, when it lists one: its label, then its checked ZIP.
  stock_label=$(python3 -I -c 'import json,sys
r=json.load(open(sys.argv[1]))["releases"][sys.argv[2]]
print(next((p["label"] for p in r["packages"][1:] if p["label"]=="STOCK-"+r["stockBase"]),""))' "$ED/releases.json" "$release") || { echo "PACKAGE FAIL: cannot read the packages of release $release" >&2; exit 1; }
  # A stock-only release (releases.json: its first package is STOCK-<base>; phone_pins.py allows that on 1.0.7.22 alone): the
  # ZIP checked above is the stock package, and there is no TMG ZIP.
  stock_only=$(python3 -I -c 'import json,sys
r=json.load(open(sys.argv[1]))["releases"][sys.argv[2]]
print(1 if r["packages"][0]["label"]=="STOCK-"+r["stockBase"] else 0)' "$ED/releases.json" "$release") || { echo "PACKAGE FAIL: cannot read the packages of release $release" >&2; exit 1; }
  if [[ $stock_only == 1 ]]; then
    [[ -z $stock_label ]] || { echo "PACKAGE FAIL: release $release lists two stock packages" >&2; exit 1; }
    stock_firmware=$firmware; firmware=''; firmware_args=(); stock_args=(--stock-firmware "$stock_firmware")
  elif [[ -n $stock_label ]]; then
    stock_firmware=$(python3 -I "$REPO/firmware/tools/phone_pins.py" --resolve "$release" --package "$stock_label" --inputs "$TURBO_INPUTS") || { echo "PACKAGE FAIL: no checked ZIP for package $stock_label of release $release" >&2; exit 1; }
    stock_args=(--stock-firmware "$stock_firmware")
  fi
fi
# Every package run builds the addon itself, for both hosts, so a dylib left over
# from an earlier build (other flags, other commit) is never packaged. The flag
# sets are the ones these builds already used: the gate's set by default, the
# Apple AI set with --apple-ai. --wire-log adds TIO_WIRE_LOG=1 to either.
if [[ -n "$apple_ai_out" ]]; then
  build_flags=(TIO_APPLE_AI=1 TIO_MAPKIT_ENABLED=1 TIO_IMAGE_RX_LAB=1 TIO_DISPLAY_PHONE=1 TIO_DISPLAY_FLASH=1 TIO_OTA_FLASH_ENABLED=1 TIO_CLASSIC_BINDINGS=1)
else
  build_flags=(TIO_MAPKIT_ENABLED=1 TIO_IMAGE_RX_LAB=1 TIO_IMAGE_RX_WIDE=1 TIO_DISPLAY_PHONE=1 TIO_DISPLAY_FLASH=1 TIO_OTA_FLASH_ENABLED=1 TIO_CLASSIC_BINDINGS=1)
fi
[[ $wire_log != 1 ]] || build_flags+=(TIO_WIRE_LOG=1)
build_flags+=(TIO_RELEASE="$release")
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
  if [[ $wire_log == 1 ]]; then
    grep -Eq ' _TIOWireLogStart$' <<<"$symbols" || { echo 'wire log requested but missing from the addon' >&2; return 1; }
  else
    bash "$REPO/scripts/wirelog-absent.sh" "$ADDON"
  fi
  # The addon names its release once; it must be the requested one (the only release without --release).
  local want=$release
  [[ $(grep -a -o 'ota release=[a-z0-9]*; ' "$ADDON" | sort -u) == "ota release=$want; " ]] || { echo "addon is not release $want" >&2; return 1; }
  grep -a -o "ota release=$want; [^\"]*target Strix OS [0-9.]*" "$ADDON" | head -n 1 >&2
  # A release with a stock package names it in the same marker.
  [[ $stock_only == 0 ]] || grep -aFq "ota release=$want; firmware=STOCK-" "$ADDON" || { echo 'addon is not a stock-only release' >&2; return 1; }
  [[ -z $stock_label ]] || grep -aFq "; package=$stock_label; zip=" "$ADDON" || { echo "addon does not carry package $stock_label" >&2; return 1; }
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
# A full build (1.0.21 or 1.0.37) needs the flag-independent full-host gate (its marker and the functions it names) and the
# download-only guard, which takes over if the profile marker is ever missing.
full_1021_guard() {
  local symbols name
  download_only_guard "$1" || return 1
  symbols=$(nm -g "$1")
  for name in _TIOOTAFullHost _TIOOTAFullHostGuardMarker _TIOOTAFlashBlockCallSnapshot _TIOOTAFlashAuthorize \
    _TIOOTAFlashNoteRefused _TIOFirmwareExportSafetyModelFull; do
    grep -Eq " $name\$" <<<"$symbols" || { echo "missing $name" >&2; return 1; }
  done
  grep -aFq 'ota guard=FULL-HOST-GATE-01; flag-independent; business 9 transfer frames refused without one confirmation; reads and the exact size query pass' "$1" || { echo 'missing full host gate marker' >&2; return 1; }
}
if [[ $build_only == 1 ]]; then
  [[ $host != 1021 ]] || run_logged download-only-guard download_only_guard "$ADDON"
  [[ $host != 1021-full ]] || run_logged full-1021-guard full_1021_guard "$ADDON"
  [[ $host != 1037-full ]] || run_logged full-1037-guard full_1021_guard "$ADDON"
  status=PASS
  active=complete
  # The checked copy goes with the logs, so name the build it was copied from.
  printf 'built %s (%s, release %s)\n' "$ED/build/mapkit/TurboIOPrivateAddon.dylib" "$addon_sha" "$release"
  exit 0
fi
if [[ $host == 1021 ]]; then
  [[ -f "$TURBO_PROFILE" && -d "$TURBO_APP1021" ]] || { echo 'PACKAGE FAIL: missing configured input' >&2; exit 1; }
elif [[ $host == 1037-full ]]; then
  [[ -f "$TURBO_PROFILE" && -f "$stock_firmware" && -d "$TURBO_APP1037" ]] || { echo 'PACKAGE FAIL: missing configured input' >&2; exit 1; }
  # C41: a TMG build first, RayNeo's ZIP second; C40 (stock-only) has no TMG ZIP.
  [[ $stock_only == 1 || -f "$firmware" ]] || { echo 'PACKAGE FAIL: missing configured input' >&2; exit 1; }
else
  [[ -f "$TURBO_PROFILE" && -f "$firmware" && -d "$TURBO_APP1021" ]] || { echo 'PACKAGE FAIL: missing configured input' >&2; exit 1; }
  [[ -z $stock_label || -f "$stock_firmware" ]] || { echo 'PACKAGE FAIL: missing configured input' >&2; exit 1; }
fi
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
}
check_final
# Built and checked next to the final folder, on the same volume, so the move at the end is one rename.
STAGE=$(mktemp -d "$FINAL.unfinished.XXXXXX")
OUT=$STAGE/package
# The local codesign manual documents that --dryrun uses the identity and
# normal access checks but discards the signature without writing anything.
# Probe once because package.mjs deliberately hides child-process stderr.
run_logged signing-preflight codesign --dryrun --force --sign "$TURBO_SIGN_ID" --timestamp=none "$ADDON"
if [[ $host == 1021 ]]; then
pkg_host=ios1021-download; pkg_app=$TURBO_APP1021
# G1/G2: fail closed unless the addon carries the flag-independent download-only guard
# (package.mjs repeats this check with the same symbol list before signing).
run_logged download-only-guard download_only_guard "$ADDON"
# Download-only: no firmware resource and no device-model list; package.mjs keeps App.framework stock.
run_logged addon-unchanged addon_unchanged
run_logged package node "$ED/package.mjs" --host "$pkg_host" --app "$pkg_app" --addon "$ADDON" \
  --profile "$TURBO_PROFILE" --identity "$TURBO_SIGN_ID" --device "$TURBO_DEVICE" \
  --out "$OUT" --bundle com.rayneo.venus.pub ${apple_args[@]+"${apple_args[@]}"}
run_logged codesign codesign --verify --deep --strict "$OUT/Payload/Runner.app"
run_logged unzip unzip -tq "$OUT/TurboIO-local-only.ipa"
run_logged report python3 - "$OUT" <<'PY'
import hashlib,json,pathlib,plistlib,sys
out=pathlib.Path(sys.argv[1])
with (out/'report.json').open() as stream: report=json.load(stream)
assert report['status']=='SIGNED_NOT_DEVICE_ACCEPTED', 'unexpected package status'
assert report['hostProfile']=='ios1021-download' and report['flashAuthorized'] is False, 'unexpected host profile or flash authorization'
assert report['firmwareBundled'] is False and report['routePatched'] is False and report['experimentalOTA'] is False, 'download-only build carries OTA material'
app=out/'Payload/Runner.app'
info=plistlib.loads((app/'Info.plist').read_bytes())
assert info.get('TIOHostProfile')=='ios1021-download', 'missing host profile marker'
for key in ('TIOExperimentalOTABuild','UISupportedDevices'):
    assert key not in info, 'unexpected '+key
assert not (app/'TurboWeReadCandidate.zip').exists() and not (app/'TurboStockFirmware.zip').exists(), 'unexpected firmware resource'
digest=hashlib.sha256((out/'TurboIO-local-only.ipa').read_bytes()).hexdigest()
assert report['ipaSHA256']==digest, 'IPA digest mismatch'
print(digest)
PY
else
# The full 1.0.21 host (C39): its own package.mjs profile, guard and markers. The full 1.0.37 host (C40, C41) takes the same way
# with its own profile and app.
full_profile=ios1021
full_app=$TURBO_APP1021
if [[ $host == 1037-full ]]; then full_profile=ios1037; full_app=$TURBO_APP1037; fi
# Fail closed unless the addon carries this host's gate and guard (package.mjs repeats this check).
run_logged full-1021-guard full_1021_guard "$ADDON"
# Route patch (pinned output) and the ZIP; no device-model list, so no product argument.
run_logged addon-unchanged addon_unchanged
run_logged package node "$ED/package.mjs" --host "$full_profile" --app "$full_app" --addon "$ADDON" \
  --profile "$TURBO_PROFILE" --identity "$TURBO_SIGN_ID" --device "$TURBO_DEVICE" \
  --out "$OUT" --bundle com.rayneo.venus.pub ${firmware_args[@]+"${firmware_args[@]}"} --release "$release" ${stock_args[@]+"${stock_args[@]}"} ${apple_args[@]+"${apple_args[@]}"}
run_logged codesign codesign --verify --deep --strict "$OUT/Payload/Runner.app"
run_logged unzip unzip -tq "$OUT/TurboIO-local-only.ipa"
run_logged report python3 - "$OUT" "$release" "$ED" "$full_profile" <<'PY'
import hashlib,json,pathlib,plistlib,sys,zipfile
out=pathlib.Path(sys.argv[1])
profile=sys.argv[4]
assert profile in ('ios1021','ios1037'), 'unknown full host profile'
with (out/'report.json').open() as stream: report=json.load(stream)
assert report['status']=='SIGNED_NOT_DEVICE_ACCEPTED', 'unexpected package status'
assert report['release']==sys.argv[2], 'unexpected release'
assert report['hostProfile']==profile and report['flashAuthorized'] is False, 'unexpected host profile or flash authorization'
assert report['routePatched'] is True and report['firmwareBundled'] is True, 'full host build lacks its route patch or ZIP'
app=out/'Payload/Runner.app'
info=plistlib.loads((app/'Info.plist').read_bytes())
assert info.get('TIOHostProfile')==profile, 'missing full host profile marker'
assert 'UISupportedDevices' not in info, 'unexpected UISupportedDevices'
pins=json.loads((pathlib.Path(sys.argv[3])/('firmware-pins-'+sys.argv[2]+'.json')).read_text())
# The release's first ZIP: the TMG build; in a stock-only release (C40) RayNeo's own, and then no TMG ZIP at all. A release on
# 1.0.7.22 is made for ios1037 and one on 1.0.6.11 for ios1021; on ios1037 a TMG build comes only with RayNeo's ZIP second (C41).
stock_only=pins['packages'][0]['kind']=='STOCK'
assert (pins['stockBase']=='1.0.7.22')==(profile=='ios1037') and (not stock_only or profile=='ios1037'), 'release and host profile do not belong together'
if profile=='ios1037' and not stock_only:
    assert [(e['kind'],e['name']) for e in pins['packages']][1:]==[('STOCK','STOCK-1.0.7.22')] and pins['packages'][0]['kind']=='TMG' and len(pins['packages'])==2, 'a TMG release on ios1037 must carry RayNeo\'s 1.0.7.22 second'
first='TurboStockFirmware.zip' if stock_only else 'TurboWeReadCandidate.zip'
assert (app/first).exists(), 'missing firmware resource'
if stock_only:
    assert len(pins['packages'])==1 and pins['name']=='STOCK-1.0.7.22' and report.get('stockOnly') is True and report['contents']['en'] and report['contents']['zh'], 'not a stock-only report'
    with zipfile.ZipFile(out/'TurboIO-local-only.ipa') as ipa: assert 'Payload/Runner.app/TurboWeReadCandidate.zip' not in ipa.namelist(), 'unexpected TMG resource'
else: assert 'stockOnly' not in report, 'unexpected stock-only report'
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
    assert stock_only or len(entries)>1 or 'Payload/Runner.app/TurboStockFirmware.zip' not in ipa.namelist(), 'unexpected stock resource'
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
fi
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
contents=''
[[ $stock_only == 0 ]] || contents=$(python3 -I -c 'import json,sys;c=json.load(open(sys.argv[1]))["contents"];print(c["en"]);print(c["zh"])' "$OUT/report.json")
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
[[ -z $contents ]] || printf '%s\n' "$contents"
