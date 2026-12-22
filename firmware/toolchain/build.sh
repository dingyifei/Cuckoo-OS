#!/usr/bin/env bash
# Builds the firmware with build.py in the pinned toolchain container (run.sh).
# Usage: firmware/toolchain/build.sh OUT [--ref REF | --compile-only]
#   OUT: a directory that does not exist yet; build.py writes the ZIP, audit.json and the rest there, as on the host.
#   Without --ref it builds this working tree, changes and all.
#   --ref REF: builds the commit REF names (HEAD, or a release tag such as fw/tmg27) from an export of its own files, with
#     its own build.py and pins. A changed, untracked or ignored file of the working tree can't get in, and the export is
#     compared with the commit before anything is built. The commit is one of this script's own repository, whatever the
#     current folder or the caller's GIT_* variables name. The container and its recipe are this tree's, with the LLVM
#     version that the commit pins.
# Needs TURBO_INPUTS (the inputs folder) and Docker (OrbStack). The stock ZIP is the tree's own (build.py --show).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P); fw=$(dirname "$here"); repo=$(dirname "$fw")
usage() { echo 'usage: build.sh OUT [--ref REF | --compile-only]' >&2; exit 2; }
[[ -n ${TURBO_INPUTS:-} && -d ${TURBO_INPUTS:-} ]] || { echo 'build.sh: set TURBO_INPUTS to the inputs folder' >&2; exit 2; }
[[ $# -ge 1 ]] || usage
out=$1; shift
[[ ! -e $out ]] || { echo "build.sh: $out exists; choose a fresh output directory" >&2; exit 2; }
if [[ ${1:-} != --ref ]]; then
  stock=$(python3 -I "$fw/build.py" --show stock-zip)
  mkdir -p "$(dirname "$out")"; parent=$(cd "$(dirname "$out")" && pwd); out=$parent/$(basename "$out")
  exec bash "$here/run.sh" --ro "$stock" --rw "$parent" -- \
    python3 -I "$fw/build.py" --stock "$stock" --llvm-bin /opt/llvm/bin --out "$out" "$@"
fi
[[ $# == 2 && -n $2 ]] || usage
unset $(git rev-parse --local-env-vars)   # GIT_DIR and the others that would name another repository
export GIT_NO_REPLACE_OBJECTS=1           # the commit's own files, not a local replacement of them
commit=$(git -C "$repo" rev-parse --quiet --verify --end-of-options "$2^{commit}") || { echo "build.sh: no commit $2 in $repo" >&2; exit 2; }
mkdir -p "$(dirname "$out")"; parent=$(cd "$(dirname "$out")" && pwd); out=$parent/$(basename "$out"); src=$out.src
[[ ! -e $src ]] || { echo "build.sh: $src exists; remove it first" >&2; exit 2; }
trap 'rm -rf "$src"' EXIT
mkdir "$src"
# Exports a folder of the commit into $src and compares it with the commit, file by file. git archive applies the attributes and settings
# of this computer too (.git/info/attributes, the user's attributes file, core.autocrlf), which can change a file or leave it out.
export_folder() {
  git -C "$repo" archive "$commit" "$1" | tar -x -C "$src"
  git -C "$repo" ls-tree -r -z --full-tree "$commit" "$1" | python3 -I -c 'import hashlib,os,sys
src,folder=map(os.fsencode,sys.argv[1:]);want,have={},{}
for row in sys.stdin.buffer.read().split(b"\0")[:-1]:
    (mode,kind,oid),path=row.split(b"\t",1)[0].split(),row.split(b"\t",1)[1]
    want[path]=(mode==b"120000",oid.decode())
if not want: sys.exit("build.sh: the commit has no %s"%sys.argv[2])
algorithm="sha1" if len(oid)==40 else "sha256"
for at,folders,files in os.walk(os.path.join(src,folder)):
    for path in (os.path.join(at,name) for name in files+[d for d in folders if os.path.islink(os.path.join(at,d))]):
        link=os.path.islink(path);data=os.readlink(path) if link else open(path,"rb").read()
        have[os.path.relpath(path,src)]=(link,hashlib.new(algorithm,b"blob %d\0"%len(data)+data).hexdigest())
other=sorted(p for p in want.keys()|have.keys() if want.get(p)!=have.get(p))
if other: sys.exit("build.sh: the export is not what the commit holds: %s. Look for git attributes or settings of this computer that change it (.git/info/attributes, core.attributesFile, core.autocrlf)"%b", ".join(other[:5]).decode(errors="replace"))' "$src" "$1"
}
export_folder firmware
# A record without stockBase is of the first trees, which knew only 1.0.5.5.
base=$(python3 -I -c 'import json,sys;print(json.load(open(sys.argv[1])).get("stockBase","1.0.5.5"))' "$src/firmware/build-inputs.json")
[[ $base =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "build.sh: bad stock base in $2: $base" >&2; exit 1; }
kept=firmware-research/strix-$base/stock
if [[ -n $(git -C "$repo" ls-tree --full-tree "$commit" "$kept") ]]; then
  export_folder "$kept"
  stock=$src/$kept/Strix-OS-$base-original.zip
else   # a base whose stock ZIP is kept under $TURBO_INPUTS: the commit's own build.py names it
  stock=$(python3 -I "$src/firmware/build.py" --show stock-zip --inputs "$TURBO_INPUTS")
fi
[[ -f $stock ]] || { echo "build.sh: the stock ZIP of $2 was not found: $stock" >&2; exit 1; }
echo "build.sh: building commit $commit ($2)" >&2
bash "$here/run.sh" --pins "$src/firmware/build-inputs.json" --ro "$stock" --rw "$parent" -- \
  python3 -I "$src/firmware/build.py" --stock "$stock" --llvm-bin /opt/llvm/bin --out "$out"
