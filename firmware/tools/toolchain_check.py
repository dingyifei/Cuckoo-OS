"""The firmware toolchain image: its pin, and the check that an image is the pinned one. Fails closed.

The pin is build-inputs.json "toolchainImage": the recipe (toolchain/Dockerfile) and its SHA-256, the base image by
digest, the Debian snapshot, and the LLVM version with the SHA-256 of its source. build-inputs.json "toolchain" holds the
first lines of `clang --version` and `ld.lld --version`, which build.py hashes into the build identity; the image must
print exactly those. toolchain/llvm-sources.json gives the source SHA-256 of every LLVM version an image may be built
from. build.py does not read "toolchainImage", so the pin does not move the build identity.

  python3 -I firmware/tools/toolchain_check.py spec [--pins BUILD_INPUTS_JSON] [--shell]
      On the host. Prints the image spec: the image tag, the build arguments and the two expected version strings
      (JSON, or with --shell as quoted TIO_TC_* assignments for run.sh). --pins names the build-inputs.json whose
      "toolchain" strings pick the LLVM version (a released tag's, to rebuild that release); the recipe, base and snapshot
      always come from this tree. Default: this tree's build-inputs.json.
  python3 -I firmware/tools/toolchain_check.py verify --spec JSON [-- CMD ARG...]
      In the container (run.sh). Compares /opt/llvm/toolchain.json and the two version strings with the spec, then
      runs CMD in its place.

A missing or malformed pin field, a missing marker, a recipe hash that does not match the file, an LLVM version without
a pinned source, or any difference between the image and the spec is an error (exit 1), never a warning.
"""
from pathlib import Path
import argparse,hashlib,json,os,re,shlex,subprocess,sys
FW=Path(__file__).resolve().parents[1]
IMAGE='turboio-firmware-toolchain'
MARKER=Path('/opt/llvm/toolchain.json')
LLVM_BIN=Path('/opt/llvm/bin')
FIELDS=('recipe','recipeSha256','base','snapshot','llvmVersion','llvmSha256')
HEX64=re.compile(r'[0-9a-f]{64}')
class Fail(Exception):pass
def need(ok,message):
    if not ok:raise Fail(message)
def load(path):
    try:return json.loads(Path(path).read_text())
    except (OSError,ValueError) as error:raise Fail('cannot read %s: %s'%(path,error))
def llvm_version(toolchain,where):
    """The LLVM version both pinned version strings name; they must name the same one."""
    need(isinstance(toolchain,dict),'%s has no "toolchain" object'%where)
    clang=re.fullmatch(r'.* clang version (\d+\.\d+\.\d+)',str(toolchain.get('clang','')))
    lld=re.fullmatch(r'.* LLD (\d+\.\d+\.\d+) .*',str(toolchain.get('lld','')))
    need(clang and lld,'%s "toolchain" does not name a clang and an LLD version: %r'%(where,toolchain))
    need(clang.group(1)==lld.group(1),'%s pins clang %s but LLD %s'%(where,clang.group(1),lld.group(1)))
    return clang.group(1)
def spec(pins_path=None):
    tree_path=FW/'build-inputs.json';tree=load(tree_path)
    pin=tree.get('toolchainImage')
    need(isinstance(pin,dict),'%s has no "toolchainImage" object'%tree_path)
    missing=[f for f in FIELDS if not isinstance(pin.get(f),str) or not pin[f]]
    need(not missing,'"toolchainImage" lacks %s'%', '.join(missing))
    need(set(pin)==set(FIELDS),'"toolchainImage" has unknown fields %s'%sorted(set(pin)-set(FIELDS)))
    for f in ('recipeSha256','llvmSha256'):need(HEX64.fullmatch(pin[f]),'"toolchainImage" %s is not a SHA-256: %r'%(f,pin[f]))
    need(re.fullmatch(r'[^@\s]+@sha256:[0-9a-f]{64}',pin['base']),'"toolchainImage" base is not pinned by digest: %r'%pin['base'])
    need(re.fullmatch(r'\d{8}T\d{6}Z',pin['snapshot']),'"toolchainImage" snapshot is not a snapshot.debian.org timestamp: %r'%pin['snapshot'])
    recipe=(FW/pin['recipe']).resolve()
    need(recipe.parent==(FW/'toolchain').resolve() and recipe.is_file(),'"toolchainImage" recipe %r is not a file in firmware/toolchain'%pin['recipe'])
    got=hashlib.sha256(recipe.read_bytes()).hexdigest()
    need(got==pin['recipeSha256'],'the recipe %s has SHA-256 %s; build-inputs.json pins %s'%(pin['recipe'],got,pin['recipeSha256']))
    sources=load(FW/'toolchain/llvm-sources.json').get('sha256')
    need(isinstance(sources,dict) and sources,'toolchain/llvm-sources.json has no "sha256" table')
    for version,value in sources.items():need(HEX64.fullmatch(str(value)),'llvm-sources.json %s is not a SHA-256'%version)
    # This tree's own pins must agree with each other, whatever --pins names.
    own=llvm_version(tree.get('toolchain'),str(tree_path))
    need(pin['llvmVersion']==own,'"toolchainImage" llvmVersion %s, but "toolchain" names %s'%(pin['llvmVersion'],own))
    need(sources.get(own)==pin['llvmSha256'],'"toolchainImage" llvmSha256 is not llvm-sources.json\'s %s'%own)
    pins=load(pins_path) if pins_path else tree
    where=str(pins_path or tree_path)
    version=llvm_version(pins.get('toolchain'),where)
    need(version in sources,'%s pins LLVM %s, which llvm-sources.json does not list; add its source SHA-256 there'%(where,version))
    other=pins.get('toolchainImage')
    if pins_path and isinstance(other,dict) and 'llvmSha256' in other:
        need(other['llvmSha256']==sources[version],'%s pins an LLVM %s source other than llvm-sources.json\'s'%(where,version))
    args={'BASE':pin['base'],'SNAPSHOT':pin['snapshot'],'LLVM_VERSION':version,'LLVM_SHA256':sources[version],'RECIPE_SHA256':pin['recipeSha256']}
    key=hashlib.sha256(json.dumps(args,sort_keys=True).encode()).hexdigest()[:12]
    return {'image':'%s:llvm-%s-%s'%(IMAGE,version,key),'args':args,
            'expect':{'clang':pins['toolchain']['clang'],'lld':pins['toolchain']['lld']}}
def first_line(tool):
    try:r=subprocess.run([str(LLVM_BIN/tool),'--version'],capture_output=True,text=True)
    except OSError as error:raise Fail('%s does not run: %s'%(tool,error))
    need(r.returncode==0 and r.stdout.strip(),'%s --version failed'%tool)
    return r.stdout.splitlines()[0].strip()
def verify(want):
    need(isinstance(want,dict) and isinstance(want.get('args'),dict) and isinstance(want.get('expect'),dict),'malformed --spec')
    need(MARKER.is_file(),'%s is missing: this image was not built from the pinned recipe'%MARKER)
    marker=load(MARKER);args=want['args']
    expected={'base':args['BASE'],'snapshot':args['SNAPSHOT'],'llvmVersion':args['LLVM_VERSION'],
              'llvmSha256':args['LLVM_SHA256'],'recipeSha256':args['RECIPE_SHA256']}
    wrong=sorted(k for k in set(marker)|set(expected) if marker.get(k)!=expected.get(k))
    need(not wrong,'the image %s differs from the pin in %s'%(want.get('image'),', '.join(wrong)))
    for tool,key in (('clang','clang'),('ld.lld','lld')):
        got=first_line(tool)
        need(got==want['expect'][key],'%s --version prints %r; the pin is %r'%(tool,got,want['expect'][key]))
def main():
    parser=argparse.ArgumentParser(description='The firmware toolchain image pin and its check.')
    sub=parser.add_subparsers(dest='command',required=True)
    s=sub.add_parser('spec');s.add_argument('--pins',type=Path);s.add_argument('--shell',action='store_true')
    v=sub.add_parser('verify');v.add_argument('--spec',required=True);v.add_argument('cmd',nargs=argparse.REMAINDER)
    args=parser.parse_args()
    try:
        if args.command=='spec':
            result=spec(args.pins.resolve() if args.pins else None)
            if not args.shell:print(json.dumps(result,indent=2));return
            values={'TIO_TC_IMAGE':result['image'],'TIO_TC_SPEC':json.dumps(result,sort_keys=True)}
            values.update(('TIO_TC_'+k,v) for k,v in result['args'].items())
            for k,v in values.items():print('export %s=%s'%(k,shlex.quote(v)))
            return
        try:want=json.loads(args.spec)
        except ValueError as error:raise Fail('--spec is not JSON: %s'%error)
        verify(want)
        cmd=args.cmd[1:] if args.cmd[:1]==['--'] else args.cmd
        if not cmd:print('toolchain OK: %s (%s; %s)'%(want['image'],want['expect']['clang'],want['expect']['lld']));return
        sys.stdout.flush();os.execvp(cmd[0],cmd)
    except Fail as error:
        print('toolchain_check FAIL: %s'%error,file=sys.stderr);sys.exit(1)
if __name__=='__main__':main()
