#!/bin/bash
# Repins the firmware tree after a reviewed change to a build input (firmware/README.md, "Update the pins").
# Usage: firmware/tools/repin.sh [--label TMGn] [--out DIR] [--phone cN]
#   --label TMGn  first write TMGn to firmware/RELEASE: the next, untagged label (the series' first commit)
#   --out DIR     a new folder outside the repository for the two builds and the ZIP copy (DIR/inputs/<label>/);
#                 nothing is written to $TURBO_INPUTS. Without it the builds go to a new temporary folder and the ZIP
#                 to $TURBO_INPUTS/<label>/.
#   --phone cN    also point release cN's TMG package in ios-addon/releases.json at the new ZIP and regenerate the
#                 phone pins. Only when the owner has said this candidate goes to the phone (docs/porting-flow.md):
#                 it makes the ZIP flashable from a phone build of cN. It needs TURBO_OWNER_PHONE=cN in the
#                 environment, set only on the owner's word, and refuses a release with an app/cN tag. Not with --out.
# Steps: preflight (clean tree, label not released, rebase check); one --repin build in the toolchain container; the
# pin diff, refused unless only derived output pins change (tools/repin_check.py); the new pins copied over
# firmware/build-inputs.json; a plain build that asserts every new pin and must give the --repin ZIP byte for byte; the
# audit; a re-check that HEAD and firmware/ are as the preflight saw them; the ZIP copied to the inputs folder, never
# over a ZIP of other bytes and never moving aside a ZIP a release or a release tag records. On a failure after the
# builds start, build-inputs.json and RELEASE (and with --phone the files it writes) are put back, and the ZIP copy is
# undone. It never commits, pushes, packages, installs or touches a device; the
# caller reviews and commits the diff.
# macOS /bin/bash 3.2: no ${x,,}, no associative arrays.
set -euo pipefail
umask 022
usage() { echo 'usage: firmware/tools/repin.sh [--label TMGn] [--out DIR] [--phone cN]' >&2; exit 2; }
stop() { echo "REPIN STOP: $*" >&2; exit 2; }
label_arg=; out_arg=; phone=
while [[ $# -gt 0 ]]; do
  case $1 in
    --label) [[ $# -ge 2 ]] || usage; label_arg=$2; shift 2 ;;
    --out) [[ $# -ge 2 ]] || usage; out_arg=$2; shift 2 ;;
    --phone) [[ $# -ge 2 ]] || usage; phone=$2; shift 2 ;;
    *) usage ;;
  esac
done
here=$(cd "$(dirname "$0")" && pwd -P)
R=$(git -C "$here" rev-parse --show-toplevel) || stop 'not inside a git checkout'
FW=$R/firmware
[[ -n ${TURBO_INPUTS:-} && -d ${TURBO_INPUTS:-} ]] || stop 'set TURBO_INPUTS to the inputs folder'
[[ -z $phone || -z $out_arg ]] || stop '--phone writes releases.json for the real inputs folder; it cannot go with --out'
[[ -z $phone || $phone =~ ^c[0-9]+$ ]] || stop "--phone takes a release name such as c38, not $phone"
[[ -z $out_arg || ! -e $out_arg ]] || stop "$out_arg exists: choose a new folder"
if [[ -n $out_arg ]]; then
  # Not under the repository: the logs there hold absolute paths and would sit untracked in the tree.
  o=$out_arg; [[ $o == /* ]] || o=$PWD/$o; rest=
  while [[ ! -d $o ]]; do rest=/$(basename "$o")$rest; o=$(dirname "$o"); done
  case $rest/ in */./*|*/../*) stop "--out: give a folder with no . or .. in its new part, not $out_arg" ;; esac
  o=$(cd "$o" && pwd -P)$rest; Rp=$(cd "$R" && pwd -P)
  [[ $o != "$Rp" && $o != "$Rp"/* ]] || stop "--out $out_arg is inside the repository: choose a folder outside it"
fi
if [[ -n $phone ]]; then
  # A released phone build's entry is never repinned, and this mode runs only on the owner's word.
  ! git -C "$R" rev-parse -q --verify "refs/tags/app/$phone" >/dev/null || stop "--phone $phone: app/$phone is tagged; a released phone build's releases.json entry is never repinned"
  [[ ${TURBO_OWNER_PHONE:-} == "$phone" ]] || stop "--phone $phone needs the owner's word that this candidate goes to the phone (docs/porting-flow.md): set TURBO_OWNER_PHONE=$phone only after the owner has said so"
fi
head0=$(git -C "$R" rev-parse HEAD)
# Files that the next container reads are replaced by a rename, never overwritten in place: the plain build of TMG26's
# first repin stopped in the new pins exactly where the old, shorter file had ended (2026-12-15; not reproduced since).
put() { cat >"$1.tmp" && mv -f "$1.tmp" "$1"; }

# 0. Preflight. The pins describe a commit: no tracked change anywhere, and nothing untracked or ignored under the
# folders the build identity hashes (an untracked .h there is hashed too).
[[ -z $(git -C "$R" status --porcelain --untracked-files=no) ]] || stop 'the tree has uncommitted changes; commit the reviewed change first'
[[ -z $(git -C "$R" status --porcelain --untracked-files=all -- firmware) ]] || stop 'firmware/ has untracked files'
[[ -z $(git -C "$R" ls-files --others -- firmware/src firmware/include firmware/bth-v1) ]] || stop 'firmware/src, include or bth-v1 hold files git does not track (ignored ones count: the identity hashes them)'
if [[ -n $label_arg ]]; then
  [[ $label_arg =~ ^TMG[0-9]+$ ]] || stop "--label takes a label such as TMG26, not $label_arg"
  printf '%s\n' "$label_arg" | put "$FW/RELEASE" || { rm -f "$FW/RELEASE.tmp" || true; stop 'RELEASE was not written'; }
fi
L=$(tr -d '[:space:]' <"$FW/RELEASE")
lower=$(printf '%s' "$L" | tr '[:upper:]' '[:lower:]')
# --phone writes ios-addon/releases.json (repin_check.py phone) and phone_pins.py --write's outputs: FirmwarePins.h and
# firmware-pins-<release>.json for each release. restore puts back exactly those; a firmware-pins-cN.json that did not
# exist before this run is removed.
pins_new=
if [[ -n $phone && ! -e $R/ios-addon/firmware-pins-$phone.json ]]; then pins_new=$R/ios-addon/firmware-pins-$phone.json; fi
restore() {
  rm -f "$FW/build-inputs.json.tmp" "$FW/RELEASE.tmp" || true   # git checkout below writes new files, not into the old ones
  git -C "$R" checkout -q -- firmware/build-inputs.json firmware/RELEASE || true
  if [[ -n $phone ]]; then
    git -C "$R" checkout -q -- ios-addon/releases.json ios-addon/FirmwarePins.h $(git -C "$R" ls-files -- 'ios-addon/firmware-pins-*.json') || true
    [[ -z $pins_new ]] || rm -f "$pins_new"
  fi
}
# Step 4's changes to the inputs folder, undone by the EXIT trap on a later failure: the new ZIP out, the ZIP that was
# moved aside back, the previous SHA256SUMS restored (or removed when there was none), a folder this run made removed.
step4=; made_dir=; moved=; placed=; sums_had=
undo_inputs() {
  [[ -n $step4 ]] || return 0
  rm -f "$dest.tmp" "$sums.tmp" || true
  [[ -z $placed ]] || rm -f "$dest" || true
  if [[ -n $moved ]]; then mv "$moved" "$dest" || true; rmdir "$(dirname "$moved")" 2>/dev/null || true; fi
  if [[ $sums_had == 1 ]]; then cp -p "$D/SHA256SUMS.before" "$sums" || true; else rm -f "$sums" || true; fi
  [[ -z $made_dir ]] || rmdir "$dest_dir" 2>/dev/null || true
  local what='SHA256SUMS as before'
  [[ -z $placed ]] || what="the new ZIP removed, $what"
  [[ -z $moved ]] || what="the earlier ZIP back at its path, $what"
  echo "inputs: step 4 undone in $dest_dir: $what" >&2
}
if [[ $L =~ ^TMG[0-9]+$ ]]; then
  # Fail closed without the release tags (a clone made with --no-tags could not tell a released label).
  newest=$(git -C "$R" tag --merged HEAD --list 'fw/tmg*' | sed -n 's#^fw/tmg\([0-9][0-9]*\)$#\1#p' | sort -n | tail -n 1)
  [[ -n $newest ]] || { restore; stop 'no fw/tmgN tag is merged into HEAD: fetch the tags, or the released labels cannot be told'; }
  if git -C "$R" rev-parse -q --verify "refs/tags/fw/$lower" >/dev/null; then
    restore; stop "$L is released (tag fw/$lower): a released label is never repinned; set the next label first (--label)"
  fi
  [[ ${L#TMG} -gt $newest ]] || { restore; stop "$L is not after the newest release merged here (fw/tmg$newest): set the next label (--label)"; }
elif [[ $L =~ ^EMU-ONLY-[A-Z0-9]+$ ]]; then
  [[ -n $out_arg && -z $phone ]] || { restore; stop "$L is an emulator-only label: repin it only into a scratch folder (--out), never for the phone"; }
else
  restore; stop "RELEASE holds $L, not a label"
fi
STOCK=$(python3 -I "$FW/build.py" --show stock-zip) || { restore; stop 'build.py --show stock-zip failed'; }
ZIP=$(python3 -I "$FW/build.py" --show archive-name) || { restore; stop 'build.py --show archive-name failed'; }
python3 -I "$FW/tools/rebase_apply.py" --check --stock "$STOCK" || { restore; stop 'rebase_apply.py --check failed: the tree is not wholly on its stock base'; }
if [[ -n $phone ]]; then
  python3 -I - "$R/ios-addon/releases.json" "$phone" "$L" <<'PY' || { restore; stop "--phone: releases.json has no release $phone whose first package is $L (write the entry by hand first)"; }
import json,sys
r=json.load(open(sys.argv[1]))['releases'].get(sys.argv[2]);sys.exit(0 if r and r['packages'][0]['label']==sys.argv[3] else 1)
PY
fi
if [[ -n $out_arg ]]; then
  mkdir -p "$out_arg"; D=$(cd "$out_arg" && pwd -P); dest_root=$D/inputs
else
  D=$(mktemp -d "${TMPDIR:-/tmp}/repin.XXXXXX"); dest_root=$TURBO_INPUTS
fi
echo "repin: $L, tree $(git -C "$R" rev-parse HEAD), builds in $D"

# From here a failure puts build-inputs.json and RELEASE (and with --phone the files it writes) back, and undoes step 4.
trap 'rc=$?; if [[ $rc != 0 ]]; then restore; undo_inputs; echo "REPIN FAILED (exit $rc): build-inputs.json and RELEASE are as they were; builds in $D" >&2; fi' EXIT

# 1. One --repin build in the container: it computes every derived pin and writes build-inputs.pinned.json.
bash "$FW/toolchain/build.sh" "$D/repin" --repin >"$D/repin.log" 2>&1 || { tail -n 30 "$D/repin.log" >&2; stop "the --repin build failed: $D/repin.log"; }
[[ -f $D/repin/$ZIP && -f $D/repin/build-inputs.pinned.json ]] || stop "the --repin build left no $ZIP or no build-inputs.pinned.json"

# 2. The pin diff: only derived output pins may change; anything else is a stop.
echo 'pin diff (path: old -> new):'
python3 -I "$FW/tools/repin_check.py" diff "$FW/build-inputs.json" "$D/repin/build-inputs.pinned.json" | tee "$D/pin-diff.txt" \
  || stop "the --repin build changed more than output pins (see above); nothing was copied"

# 3. Copy the pins, then a plain build, which asserts every new pin, must give the same ZIP byte for byte. In --repin
# mode build.py audits against the pins it has just made, so only this second build proves them.
put "$FW/build-inputs.json" <"$D/repin/build-inputs.pinned.json" || stop 'the new pins were not written'
bash "$FW/toolchain/build.sh" "$D/plain" >"$D/plain.log" 2>&1 || { tail -n 30 "$D/plain.log" >&2; stop "the plain build with the new pins failed: $D/plain.log"; }
cmp "$D/repin/$ZIP" "$D/plain/$ZIP" || stop 'the plain build is not the --repin ZIP byte for byte'
python3 -I "$FW/build.py" --stock "$STOCK" --audit "$D/plain/$ZIP" >"$D/audit.json" || stop "the audit of the plain build failed: $D/audit.json"
sha=$(shasum -a 256 "$D/plain/$ZIP" | cut -d' ' -f1)
bytes=$(wc -c <"$D/plain/$ZIP" | tr -d ' ')
python3 -I - "$FW/build-inputs.json" "$sha" "$bytes" <<'PY' || stop 'the ZIP is not the archive pin it was built under'
import json,sys
a=json.load(open(sys.argv[1]))['archive'];sys.exit(0 if (a['sha256'],a['bytes'])==(sys.argv[2],int(sys.argv[3])) else 1)
PY

# The builds must have read the commit the preflight checked: HEAD unchanged; under firmware/ no change but the new pins
# (and RELEASE with --label) and nothing untracked; nothing git does not track under src, include or bth-v1.
[[ $(git -C "$R" rev-parse HEAD) == "$head0" ]] || stop "HEAD moved during the builds (it was $head0): the new pins would describe another commit"
st=$(git -C "$R" status --porcelain --untracked-files=all -- firmware) || stop 'git status failed after the builds'
while IFS= read -r line; do
  case $line in
    ''|' M firmware/build-inputs.json') ;;
    ' M firmware/RELEASE') [[ -n $label_arg ]] || stop "firmware/RELEASE changed during the builds" ;;
    *) stop "firmware/ changed during the builds ($line): the new pins would bless an unreviewed tree" ;;
  esac
done <<<"$st"
[[ -z $(git -C "$R" ls-files --others -- firmware/src firmware/include firmware/bth-v1) ]] || stop 'firmware/src, include or bth-v1 gained files git does not track during the builds'

# 4. The ZIP copy, never over a ZIP of other bytes: that one moves to superseded-<sha8>-DO-NOT-FLASH/ first, and only
# when no release records it: not in HEAD's ios-addon/releases.json (except as the TMG package of the release --phone
# names) and not the archive of any fw/tmg* tag. A later failure undoes this step (undo_inputs).
dest_dir=$dest_root/$lower; dest=$dest_dir/$ZIP; sums=$dest_dir/SHA256SUMS
if [[ ! -d $dest_dir ]]; then mkdir -p "$dest_dir"; made_dir=1; fi
if [[ -f $sums ]]; then cp -p "$sums" "$D/SHA256SUMS.before"; sums_had=1; else sums_had=0; fi
step4=1
if [[ -f $dest ]] && cmp -s "$dest" "$D/plain/$ZIP"; then
  echo "inputs: $dest already holds this ZIP"
else
  if [[ -e $dest ]]; then
    old=$(shasum -a 256 "$dest" | cut -d' ' -f1); aside=$dest_dir/superseded-${old:0:8}-DO-NOT-FLASH
    python3 -I - "$R" "$old" "$phone" <<'PY' || stop "$dest ($old) is a release's ZIP (see above): it is never moved aside; repin a new label (--label)"
import json,subprocess,sys
root,old,phone=sys.argv[1:]
def show(ref):
    r=subprocess.run(['git','-C',root,'show',ref],capture_output=True)
    return json.loads(r.stdout) if r.returncode==0 else None
releases=show('HEAD:ios-addon/releases.json')
if releases is None:sys.exit('cannot read HEAD:ios-addon/releases.json')
held=[]
for name,release in (releases.get('releases') or {}).items():
    for i,package in enumerate(release.get('packages') or []):
        if (package.get('zip') or {}).get('sha256')==old and not (name==phone and i==0):held.append('releases.json '+name+' '+str(package.get('label')))
tags=subprocess.run(['git','-C',root,'tag','--list','fw/tmg*'],capture_output=True,text=True,check=True).stdout.split()
for tag in tags:
    record=show('refs/tags/'+tag+':firmware/build-inputs.json')   # tags before the single tree have none
    if record and (record.get('archive') or {}).get('sha256')==old:held.append(tag+"'s build-inputs.json archive")
for where in held:print('inputs: '+old+' is recorded by '+where,file=sys.stderr)
sys.exit(1 if held else 0)
PY
    [[ ! -e $aside/$ZIP ]] || stop "$aside/$ZIP exists; move it by hand"
    mkdir -p "$aside"; mv "$dest" "$aside/$ZIP"; moved=$aside/$ZIP
    echo "inputs: the earlier $ZIP ($old) moved to $aside/"
    if [[ -n $(git -C "$R" log --oneline -S"$old" -- ios-addon/releases.json) ]]; then
      echo "inputs: $old was in a committed releases.json: it needs a SUPERSEDED_ZIPS entry with its reason (tools/phone_pins.py and tests/phone_pins_test.py)" >&2
    fi
  fi
  cp "$D/plain/$ZIP" "$dest.tmp"; placed=1; mv "$dest.tmp" "$dest"
  echo "inputs: $dest"
fi
# The SHA256SUMS line, written and checked in both branches (a ZIP already in place may have a stale or missing line).
{ [[ -f $sums ]] && grep -v "  $ZIP\$" "$sums" || true; (cd "$dest_dir" && shasum -a 256 "$ZIP"); } >"$sums.tmp"
mv "$sums.tmp" "$sums"
[[ $(grep -F "  $ZIP" "$sums") == "$sha  $ZIP" && $(shasum -a 256 "$dest" | cut -d' ' -f1) == "$sha" ]] || stop "SHA256SUMS in $dest_dir does not hold the copied ZIP's hash"

# 5. Only with --phone (the owner's word): release cN's TMG package takes the new ZIP; the phone pins follow.
if [[ -n $phone ]]; then
  replaced=$(python3 -I "$FW/tools/repin_check.py" phone "$R/ios-addon/releases.json" "$phone" "$L" "$lower/$ZIP" "$dest") || stop '--phone: releases.json was not updated'
  python3 -I "$FW/tools/phone_pins.py" --write "$R/ios-addon" --inputs "$TURBO_INPUTS"
  python3 -I "$FW/tools/phone_pins.py" --check "$R/ios-addon" --inputs "$TURBO_INPUTS"
  if [[ $replaced != none ]]; then
    echo "phone: $phone no longer carries $replaced; if it ever reached a phone build or a device, add it to SUPERSEDED_ZIPS with its reason" >&2
  fi
fi

trap - EXIT
echo
git -C "$R" status --short
echo "ZIP $ZIP"
echo "bytes $bytes"
echo "sha256 $sha"
echo "identity $(cat "$D/plain/identity.sha256")"
echo "builds and logs: $D"
echo "Review the diff and commit it, for example: \"<line>(<n>): repin after <the change>: the ZIP is ${sha:0:8}...\"."
