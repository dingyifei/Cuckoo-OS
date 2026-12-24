"""Portable macOS offline tests. No phone, network, signing or flashing."""
from pathlib import Path
import argparse, concurrent.futures, contextlib, fnmatch, hashlib, json, os, re, shutil, subprocess, sys, tempfile, threading, time, zipfile
P=Path(__file__).resolve().parent
parser=argparse.ArgumentParser();parser.add_argument('--firmware',type=Path,help='the release ZIP under test (required unless --firmware-only)')
parser.add_argument('--app1037',type=Path,help='stock 1.0.37/557 Runner.app (identity, guard, route and selector checks; the gate passes TURBO_APP1037)')
parser.add_argument('--only',help='comma-separated test groups')
parser.add_argument('--release',help='the phone release under test: the newest one in releases.json, which is the default; --firmware must be its ZIP. An older release is tested from its app/cN tag')
parser.add_argument('--out',type=Path,help='log and binary directory (default build/tests)')
parser.add_argument('--tree-firmware',type=Path,help='the ZIP built from the current firmware tree, in the folder that its build wrote (after a gate run build/gate/fw-build). Left out, --firmware must be such a build')
parser.add_argument('--tree-stock',type=Path,help="the stock ZIP of the tree's base, for the tree audit and tmg4-stock-abi (default: build.py --show stock-zip)")
parser.add_argument('--stock-package',type=Path,help="the release's second package, the stock ZIP of its base (phone_pins.py --resolve cN --package STOCK-<base>; default: build.py --show stock-zip for the release's base)")
parser.add_argument('--pins-dir',type=Path,help='the pins of a release whose firmware is built from the tree (phone_pins.py --tree --release --out, made from the ZIP that --firmware is); without it the committed pins')
parser.add_argument('--stock-1722',type=Path,help='the stock Strix OS 1.0.7.22 ZIP, the firmware of the 1.0.37 host tests (default: $TURBO_INPUTS/stock-fw-1.0.7.22/Strix-OS-1.0.7.22-original.zip)')
parser.add_argument('--firmware-only',action='store_true',help='the tree audit and the firmware groups only (tmg4-host, tmg9-wheel-hook, tmg9-detent); needs --tree-firmware, refuses --firmware and --release')
parser.add_argument('--layout-steps-done',type=Path,metavar='REPORT',help="the report.json of the gate's fw-layout stage (firmware/tests/layout_steps.py): the steps it proves passed on this tree and --tree-stock are skipped here, with the reason (default: run them)")
parser.add_argument('--half',choices=('firmware','phone'),help='only the firmware groups (tmg4-host, tmg9-wheel-hook, tmg9-detent) or only the other groups; the others are recorded as skipped with --half-reason (the gate passes it when the other half passed in a cached run)')
parser.add_argument('--half-reason',help='the reason recorded for the groups --half leaves out')
parser.add_argument('--serial',action='store_true',help='run one step at a time, in order (default: TIO_JOBS steps at a time, 8 when unset)')
parser.add_argument('--tree-build',type=Path,metavar='DIR',help="a plain build of the tree already made (the gate's fw-build: one StrixOS-*.zip and symbols.json); battery_hook_image_test.py uses it instead of rebuilding (default: it rebuilds in the toolchain container)")
args=parser.parse_args()
FIRMWARE_GROUPS={'tmg4-host','tmg9-wheel-hook','tmg9-detent'}
if args.half_reason and not args.half:raise SystemExit('--half-reason needs --half')
if args.firmware_only:
    if args.half:raise SystemExit('--firmware-only refuses --half')
    if args.firmware is not None:raise SystemExit('--firmware-only refuses --firmware')
    if args.release is not None:raise SystemExit('--firmware-only refuses --release')
    if args.pins_dir is not None:raise SystemExit('--firmware-only refuses --pins-dir')
    if args.tree_firmware is None:raise SystemExit('--firmware-only needs --tree-firmware')
elif args.firmware is None:raise SystemExit('pass --firmware')
only=set(args.only.split(',')) if args.only else None
if args.firmware_only and only and only-FIRMWARE_GROUPS:raise SystemExit('--firmware-only runs only '+', '.join(sorted(FIRMWARE_GROUPS))+'; not: '+', '.join(sorted(only-FIRMWARE_GROUPS)))
def selected(name):
    # A group runs when --only (if given) names it and --half (if given) keeps its half.
    if only is not None and name not in only:return False
    if args.half=='firmware' and name not in FIRMWARE_GROUPS:return False
    if args.half=='phone' and name in FIRMWARE_GROUPS:return False
    return True
def unselected(name):
    if only is not None and name not in only:return 'not selected by --only'
    return args.half_reason or '--half '+args.half
manifest=json.loads((P/'tests/manifest.json').read_text())['tests']
test_files={str(f.relative_to(P)) for f in P.rglob('*') if f.is_file()
    and 'build' not in f.relative_to(P).parts
    and any(fnmatch.fnmatchcase(f.name,g) for g in ('Tests.m','*Tests.m','*Test.m','*_test.c'))}
if test_files!=set(manifest):
    raise SystemExit('manifest mismatch: missing='+str(sorted(test_files-set(manifest)))+
        ' stale='+str(sorted(set(manifest)-test_files)))
for file,entry in manifest.items():
    if entry.get('status')=='run' and entry.get('group'):
        continue
    if entry.get('status')=='excluded' and entry.get('reason'):
        continue
    raise SystemExit('invalid manifest entry: '+file)

ROOT=P.parent
FW=ROOT/'firmware'   # the single firmware tree; released candidates are the fw/<label> tags, not folders
def show_stock_zip(base=None):
    # The one resolver of stock ZIP paths: build.py --show stock-zip (the tree's base, or --base).
    r=subprocess.run(['python3','-I',str(FW/'build.py'),'--show','stock-zip']+(['--base',base] if base else []),capture_output=True,text=True)
    if r.returncode:raise SystemExit('cannot resolve the stock ZIP: '+(r.stderr.strip() or r.stdout.strip()))
    return Path(r.stdout.strip())
# The tree audit follows the tree's stock base (build-inputs.json stockBase) and audits the tree's own ZIP.
tree_stock=args.tree_stock or show_stock_zip()
if not tree_stock.is_file():raise SystemExit('stock ZIP not found: pass --tree-stock (looked for '+str(tree_stock)+')')
tree_audit=subprocess.run(['python3','-I',FW/'build.py','--stock',tree_stock,'--audit',args.tree_firmware or args.firmware],stderr=subprocess.PIPE,text=True)
if tree_audit.returncode:
    why=(tree_audit.stderr.strip().splitlines() or [''])[-1].partition(': ')[2]
    if not why:sys.stderr.write(tree_audit.stderr)   # a check without words of its own: its line in build.py
    raise SystemExit('the tree audit refuses '+('--tree-firmware' if args.tree_firmware else '--firmware, which stands for the build of this tree when there is no --tree-firmware')+': '+(why or 'see above'))
# The firmware layout checks the gate's fw-layout stage also runs, from their one table.
import importlib.util
_spec=importlib.util.spec_from_file_location('layout_steps',FW/'tests/layout_steps.py');layout_steps=importlib.util.module_from_spec(_spec);_spec.loader.exec_module(layout_steps)
if args.layout_steps_done:layout_steps.read_report(args.layout_steps_done,tree_stock)
if args.firmware_only:release=release_stock=None;release_define=[]
else:
    # The phone groups test one release configuration, the newest: its two ZIPs, its stock base and its version policy. The tree tests only
    # itself: an older release is tested from its app/cN tag.
    releases=json.loads((P/'releases.json').read_text())['releases']
    newest=max(releases,key=lambda name:int(name[1:]))
    if args.release is None:args.release=newest
    if args.release not in releases:raise SystemExit('unknown release '+args.release)
    if args.release!=newest:raise SystemExit('this tree tests '+newest+'; check out app/'+args.release+' to test '+args.release)
    release=releases[args.release]
    # The release's shape: a TMG build first and RayNeo's own ZIP of its base second, made for the full 1.0.37 host. The first package is
    # the default and is what --firmware is.
    release_packages=release['packages'];release_default=release_packages[0]
    stock_label='STOCK-'+release['stockBase']
    if release['hosts']!=['1037-full'] or [p['label'] for p in release_packages[1:]]!=[stock_label]:raise SystemExit('release '+args.release+': these tests know a TMG build and the stock package of its base, for 1037-full')
    release_stock=show_stock_zip(release['stockBase'])
    if not release_stock.is_file():raise SystemExit('stock ZIP not found: '+str(release_stock)+' (stock '+release['stockBase']+' of release '+args.release+')')
    release_define=['-DTIO_RELEASE_%s=1'%args.release.upper()]
    # Its pins: the committed files, or for a release whose firmware is built from the tree the folder made from that build.
    if args.pins_dir is None and 'zip' not in release_default:raise SystemExit('release '+args.release+' lists no ZIP: pass --pins-dir with the pins made from the build that --firmware is')
    pins_from=args.pins_dir.resolve() if args.pins_dir else P
    for name in ('FirmwarePins.h','firmware-pins-%s.json'%args.release):
        if not (pins_from/name).is_file():raise SystemExit('no '+name+' in '+str(pins_from))
    if args.pins_dir:
        made=json.loads((pins_from/('firmware-pins-%s.json'%args.release)).read_text())
        if (made['release'],made['name'],made['zipSHA256'])!=(args.release,release_default['label'],hashlib.sha256(args.firmware.read_bytes()).hexdigest()):raise SystemExit('the pins in --pins-dir were not made from --firmware for '+args.release)
    # For the tests of the release's own packages (tests/Tmg1722*Tests.m): its name and its TMG build's label. The sizes and hashes they work out
    # from the ZIPs given.
    package_define=['-DTIO_TEST_RELEASE="%s"'%args.release,'-DTIO_TEST_TMG="%s"'%release_default['label']]
    stock_package=args.stock_package or release_stock
    if not stock_package.is_file():raise SystemExit('stock package ZIP not found: '+str(stock_package))
    print('release: '+args.release+' ('+release_default['label']+' on stock '+release['stockBase']+'; accepts '+', '.join('Strix OS '+v for v in release_default['acceptCurrent'])+'; packages '+', '.join(p['label'] for p in release_packages)+')')
    # The groups on the stock app need it; without it they would be skipped or pass on less.
    app_groups=('ios1037-host','ios1037-full-guard','ota-host-1037','host-selectors','link-words')
    if any(map(selected,app_groups)) and not (args.app1037 and (args.app1037/'Info.plist').is_file()):raise SystemExit('pass --app1037, the stock 1.0.37 (557) Runner.app (TURBO_APP1037 in package.env): '+', '.join(filter(selected,app_groups))+' need it')
out=(args.out or P/'build/tests').resolve();out.mkdir(parents=True,exist_ok=True)
(out/'report.json').unlink(missing_ok=True)   # a report left by an earlier run never stands for this one
# Jobs. While the module plans the run, run(), ctest() and test() each become a job, and jobs run up to JOBS at a time;
# inside a job the same calls run in order. A job waits only for jobs planned before it (after=, or an identical compile
# in build()), so the pool cannot deadlock. --serial or TIO_JOBS=1 runs every job as it is planned, in plan order. The
# first failure cancels the jobs not yet started; the run ends after the running ones, naming each failed step.
JOBS=1 if args.serial else max(1,int(os.environ.get('TIO_JOBS') or 8))
pool=concurrent.futures.ThreadPoolExecutor(JOBS,thread_name_prefix='test') if JOBS>1 else None
lock=threading.RLock()
local=threading.local()
jobs=[]          # (label, future), in plan order
collecting=[]    # the future lists of the open collect() blocks
failed=threading.Event()
class Cancelled(Exception):pass
_excepthook=sys.excepthook
def _planning_failed(*error):
    failed.set();_excepthook(*error)
sys.excepthook=_planning_failed   # an error while planning cancels the queued jobs too
def say(text):
    with lock:print(text,flush=True)
def planning():return not getattr(local,'in_job',False)
def _execute(label,fn,future):
    if failed.is_set():future.set_exception(Cancelled(label));return
    local.in_job=True
    try:future.set_result(fn())
    except BaseException as error:
        failed.set();future.set_exception(error)
        if not isinstance(error,Cancelled):say('FAIL '+label+': '+str(error).split('\n')[0][:300])
    finally:local.in_job=False
def job(label,fn,after=()):
    assert planning(),'job() is called only while planning: '+label
    future=concurrent.futures.Future()
    jobs.append((label,future))
    if collecting:collecting[-1].append(future)
    def launch():
        if pool is None:_execute(label,fn,future)
        else:pool.submit(_execute,label,fn,future)
    after=[f for f in after if f is not None]
    if not after:launch();return future
    left=[len(after)]
    def ready(_):
        with lock:
            left[0]-=1
            if left[0]:return
        if any(f.exception() is not None for f in after):future.set_exception(Cancelled(label))
        else:launch()
    for f in after:f.add_done_callback(ready)
    return future
@contextlib.contextmanager
def collect(name,message=None):
    # A group made of several jobs: the group is planned (groups), and its PASS line prints once all its jobs passed.
    futures=[];collecting.append(futures)
    try:yield futures
    finally:collecting.pop()
    groups.append(name)
    job(name+' (group)',lambda:say(message() if callable(message) else message or name+': PASS'),after=futures)
# Per-step time limits: six times the step's time in tests/step-seconds.json (measured on a full gate run with 8 jobs
# on a loaded machine), at least 120 s; 600 s for a step not measured there; all times TIO_TIMEOUT_SCALE (default 1).
# Every run writes its own times to <out>/step-seconds.json; copy that file over tests/step-seconds.json to re-measure.
# The file keeps compile steps (names ending in -build) under "builds" without that suffix, and every other step under
# "runs": with the suffix, a name ending in "task-binding" plus -build reads as an sk- key to the source audit.
SCALE=float(os.environ.get('TIO_TIMEOUT_SCALE') or 1)
def step_times(table):
    return {**table.get('runs',{}),**{name+'-build':value for name,value in table.get('builds',{}).items()}}
MEASURED=step_times(json.loads((P/'tests/step-seconds.json').read_text())) if (P/'tests/step-seconds.json').is_file() else {}
seconds={}
def limit(name):
    return SCALE*(max(120.0,6*MEASURED[name]) if name in MEASURED else 600.0)
def limit_rule(name):
    rule=('max(120 s, 6 x %g s measured)'%MEASURED[name]) if name in MEASURED else '600 s (not in tests/step-seconds.json)'
    return rule+(' x TIO_TIMEOUT_SCALE %g'%SCALE if SCALE!=1 else '')
def text(value):return value.decode(errors='replace') if isinstance(value,bytes) else value or ''
def run(name,cmd,env=None):
    if planning():return job(name,lambda:run(name,cmd,env))
    # With --pins-dir every compile of the release gets that folder's FirmwarePins.h. It comes last, so a test that brings pins of its
    # own keeps those: the include guard lets only the first one in.
    if args.pins_dir and release_define[0] in cmd:cmd=[*cmd,'-include',pins_from/'FirmwarePins.h']
    allowed=limit(name);start=time.monotonic()
    try:r=subprocess.run(list(map(str,cmd)),capture_output=True,text=True,timeout=allowed,env=env)
    except subprocess.TimeoutExpired as error:
        (out/(name+'.log')).write_text(text(error.stdout)+text(error.stderr)+'\n[stopped: no result after %.0f s]\n'%allowed)
        raise RuntimeError('%s timed out after %.0f s, its limit %s; log %s'%(name,allowed,limit_rule(name),out/(name+'.log')))
    finally:
        with lock:seconds[name]=round(time.monotonic()-start,3)
    (out/(name+'.log')).write_text(r.stdout+r.stderr)
    if r.returncode:raise RuntimeError(name+' failed: '+r.stdout+r.stderr)
def write_seconds():
    with lock:table={'builds':{n[:-len('-build')]:v for n,v in sorted(seconds.items()) if n.endswith('-build')},
                      'runs':{n:v for n,v in sorted(seconds.items()) if not n.endswith('-build')}}
    (out/'step-seconds.json').write_text(json.dumps(table,indent=1)+'\n')
def then(before,name,cmd,check=None):
    # A step that needs the job before (its binary): run, then check(log text) when given; planned as its own job.
    def body():
        run(name,cmd)
        if check:check((out/(name+'.log')).read_text())
    return job(name,body,after=[before])
def wait(futures=None):
    # Waits for the given jobs (default: every job planned so far); after a failure, waits for every job and stops.
    concurrent.futures.wait(futures if futures is not None else [f for _,f in jobs])
    if not failed.is_set():return
    while True:
        pending=[f for _,f in jobs if not f.done()]
        if not pending:break
        concurrent.futures.wait(pending)
    write_seconds()
    errors=[(label,f.exception()) for label,f in jobs if f.exception() is not None and not isinstance(f.exception(),Cancelled)]
    for label,error in errors:say('FAIL '+label+':\n'+str(error)[:4000])
    (out/'report.json').write_text(json.dumps({'passed':False,'jobs':JOBS,'failed':[label for label,_ in errors],'deviceIO':False,'hardwareValidated':False},indent=2)+'\n')
    raise SystemExit('test.py FAIL: '+', '.join(label for label,_ in errors) if errors else 'test.py FAIL')
flags=['xcrun','clang','-O1','-g','-fobjc-arc','-fblocks','-Wno-incompatible-pointer-types','-fsanitize=address,undefined','-framework','Foundation','-I',P]
flags+=release_define
flags+=['-DTIO_TEST_UI_LANGUAGE_ZH=1','-framework','NaturalLanguage',P/'TIOLanguage.m',P/'TIOTextLanguage.m',P/'Localization.m']
groups=[]
skipped=[]
seen=set()
built={}
def build(name,argv):
    # Compiles argv into out/name and returns the binary, or returns the binary of an identical compile earlier in this
    # run. The key is the compile argv with each source generated under out (an adapted policy or feed) replaced by
    # the SHA-256 of its text; the runs themselves stay separate. A second caller waits for the first one's compile.
    key=json.dumps(['sha256:'+hashlib.sha256(Path(a).read_bytes()).hexdigest() if isinstance(a,Path) and out in Path(a).resolve().parents else str(a) for a in argv])
    with lock:
        first=key not in built
        if first:built[key]=(concurrent.futures.Future(),out/name)
    done,binary=built[key]
    if not first:
        done.result()
        (out/(name+'-build.log')).write_text('identical compile, not repeated: uses '+str(binary)+'\n')
        return binary
    try:run(name+'-build',argv+['-o',binary])
    except BaseException as error:
        done.set_exception(error);raise
    done.set_result(None)
    return binary
def skip(name,reason):
    seen.add(name)
    skipped.append([name,reason])
def test(name,files,argv=(),extra=(),san=True,runs=None,after=()):
    seen.add(name)
    if not selected(name):
        skip(name,unselected(name));return
    compile_flags=flags if san else [f for f in flags if f!='-fsanitize=address,undefined']
    def body():
        binary=build(name,compile_flags+list(extra)+[P/f for f in files])
        for i,arguments in enumerate(runs if runs is not None else [argv]):
            run(name+('-'+str(i+1) if runs is not None else ''),[binary,*arguments])
        say(name+': PASS')
    groups.append(name)
    return job(name,body,after)
load_file_lock=threading.Lock()
def catalyst_test(name,files,argv=(),extra=(),runs=None,library=None,load_file=False):
    # library: a source built as a dylib beside the test, for code that must live in another image; its path is the last argument.
    # The tests run side by side. Each has a home folder of its own, but the temp folder and the preference suites are the
    # user's, shared by all of them. load_file: the test writes or reads the hook's TurboIOPrivateAddon-load.txt in the temp
    # folder, so these tests run one at a time.
    seen.add(name)
    if not selected(name):
        skip(name,unselected(name));return
    sdk=subprocess.run(['xcrun','--sdk','macosx','--show-sdk-path'],capture_output=True,text=True).stdout.strip()   # Mac Catalyst's UIKit is in the macOS SDK's iOSSupport
    catalyst=['xcrun','--sdk','macosx','clang','-target','arm64-apple-ios16.0-macabi','-fobjc-arc','-fmodules','-isysroot',sdk,
        '-iframework',sdk+'/System/iOSSupport/System/Library/Frameworks','-framework','Foundation','-framework','UIKit','-I',P,*release_define]
    def body():
        tail=[out/(name+'-library.dylib')] if library else []
        if library:run(name+'-library-build',catalyst+['-dynamiclib',P/library,'-o',tail[0]])
        run(name+'-build',catalyst+list(extra)+[P/f for f in files]+['-o',out/name])
        home=out/'catalyst-home'/name;shutil.rmtree(home,ignore_errors=True);(home/'Documents').mkdir(parents=True)   # a home of its own, empty at the start
        with load_file_lock if load_file else contextlib.nullcontext():
            for i,arguments in enumerate(runs if runs is not None else [argv]):
                run(name+('-'+str(i+1) if runs is not None else ''),[out/name,*arguments,*tail],env={**os.environ,'CFFIXED_USER_HOME':str(home)})
        say(name+': PASS')
    groups.append(name)
    return job(name,body)
# Firmware tests live outside the edition manifest's discovery tree.
def ctest(name,files,inc,flags=()):
    if planning():return job(name,lambda:ctest(name,files,inc,flags))
    run(name+'-build',['xcrun','clang','-std=c11','-O1','-g','-Wall','-Wextra',
        '-fsanitize=address,undefined',*flags,'-I',inc,*files,'-o',out/name])
    run(name,[out/name])
    if 'PASS' not in (out/(name+'.log')).read_text():
        raise RuntimeError(name+' did not report PASS')
def layout_step(twin):
    # A step of firmware/tests/layout_steps.py under its test.py name; skipped (with the reason) when the gate's fw-layout
    # report says it passed there.
    name,step=layout_steps.TWINS[twin]
    if args.layout_steps_done:
        skip(twin,"passed in the gate's fw-layout stage (layout_steps.py "+name+')');return False
    if step['kind']=='cmd':run(twin,layout_steps.command(step,tree_stock,out/twin))
    else:ctest(twin,step['files'],step['include'],layout_steps.defines(step))
    return True
seen.add('tmg4-host')
if selected('tmg4-host'):
    with collect('tmg4-host'):
        run('tmg8-host',['python3','-I',FW/'tests/tmg7_host_test.py','--out',out/'tmg8-host','--brightness',out/'tmg8-host/brightness.json'])   # tokens, app runtime, nav, menu grid and carousel, card, layout EN/ZH, brightness gate (the script keeps its tmg7 name)
        ctest('tmg6-passing',[FW/'tests/tmg6_passing_test.c',FW/'src/navigation-runtime-v1/nav_runtime.c'],FW/'src')
        ctest('tmg4-diagnostics',[FW/'src/diagnostics-v1/diagnostics_test.c',FW/'src/diagnostics-v1/diagnostics.c'],FW/'src/diagnostics-v1')
        ctest('backup-probe',[FW/'tests/backup_probe_test.c',FW/'src/diagnostics-v1/backup_probe.c',FW/'src/diagnostics-v1/backup_word.c',FW/'src/diagnostics-v1/diagnostics.c'],FW/'src')   # the backup status word on a fake file system
        ctest('backup-refresh-codec',[FW/'tests/backup_refresh_codec_test.c',FW/'src/diagnostics-v1/backup_word.c',FW/'src/diagnostics-v1/diagnostics.c'],FW/'src')   # the refresh state (flag bits 10 to 12): the wire, contradictions, the firmware's setter, verdicts
        ctest('backup-refresh-state',[FW/'tests/backup_refresh_state_test.c',P/'backup_word.c',P/'diagnostics.c'],P)   # the refresh state (flag bits 10 to 12): the wire, contradictions, the setter, verdicts and the out-of-time reason (TD_BKR_TIME); the phone's copies, which add it (backup-refresh-codec above tests the firmware's)
        run('backup-readonly',['python3','-I',FW/'tests/backup_readonly_test.py'])   # the backup word reaches files only read-only (source rule, with mutations)
        ctest('wear-word',[FW/'tests/wear_word_test.c',P/'wear_word.c',P/'diagnostics.c'],P)   # the word of the retired wear-chip check, from TMG27 up to 1.0.7.22.1: its verdicts, what the wire refuses, and no word from other firmware (the phone's copies)
        ctest('tmg8-caps',[FW/'tests/tmg8_caps_test.c',FW/'src/menu-grid-v2/menu_config.c',FW/'src/diagnostics-v1/diagnostics.c'],FW/'src')
        setting=[FW/'tests/text_size_setting_test.c',FW/'src/menu-grid-v2/menu_config.c']
        ctest('text-size-setting',setting,FW/'src')   # the text size: wire, two-bank record, older phones' commands and replies
        ctest('text-size-setting-small',setting,FW/'src',['-DTML_TEXT_DEFAULT=TML_TEXT_SMALL'])   # the same with Small as the default: one constant decides it
        ctest('tmg9-stepping',[FW/'tests/tmg9_stepping_test.c'],FW/'src')
        ctest('knob-fast',[FW/'tests/knob_fast_test.c'],FW/'src')   # fast knob turns: the pure rule over turn sequences
        run('knob-fast-scope',['python3','-I',FW/'tests/knob_fast_scope_test.py'])   # who may speed up a knob turn: the app list and the board; never PIN entry, music, cards or our pages
        ctest('knob-setting',[FW/'tests/knob_setting_test.c',FW/'src/menu-grid-v2/menu_config.c'],FW/'src')   # the fast-turn setting: wire, two-bank record, older glasses and phones
        ctest('tmg8-music-input',[FW/'src/music-runtime-v1/music_input_test.c'],FW/'src/music-runtime-v1')
        run('tmg8-icons',['python3','-I',FW/'tests/tmg8_icons_test.py'])
        run('tmg18-lock-glyphs',['python3','-I',FW/'tests/lock_glyphs_test.py'])   # the PIN digit tables equal tools/lock_glyphs.py's output
        run('tmg8-brightness',['python3','-I',FW/'tests/tmg8_brightness_test.py','--out',out/'tmg8-brightness'])
        ctest('tmg8-lyrics',[FW/'tests/tmg8_lyrics_test.c'],FW/'src')
        ctest('tmg25-music-feedback',[FW/'tests/music_feedback_test.c',FW/'src/common-v1/tio_text.c'],FW/'src')   # the Music page's command feedback: glyph tiles, 1000 ms, the CLOCK echo rule, remote kinds, words (the triggers through music_service.c: unarmed_services_test.c feedback_case)
        ctest('tmg8-tile-state',[FW/'tests/tmg8_tile_state_test.c',FW/'src/common-v1/tio_text.c'],FW/'src')
        ctest('tmg8-nav-title',[FW/'tests/tmg8_nav_title_test.c',FW/'src/common-v1/tio_text.c'],FW/'src')
        ctest('tmg8-nav-background',[FW/'tests/tmg8_nav_background_test.c',FW/'src/navigation-runtime-v1/nav_runtime.c',FW/'src/common-v1/tio_text.c'],FW/'src')
        ctest('nav-nearby',[FW/'tests/nav_nearby_test.c',FW/'src/navigation-runtime-v1/nav_view.c',FW/'src/navigation-runtime-v1/nav_runtime.c',FW/'src/navigation-runtime-v1/nav_visual.c',FW/'src/common-v1/tio_text.c'],FW/'src')   # the map without a route: the byte, the fields on the page, the sign, the ring
        ctest('tmg4-command',[FW/'src/diagnostics-v1/command_test.c',FW/'src/diagnostics-v1/command.c',FW/'src/diagnostics-v1/diagnostics.c'],FW/'src/diagnostics-v1')
        ctest('tmg4-status',[FW/'tests/runtime_status_test.c',FW/'src/diagnostics-v1/diagnostics.c',FW/'src/diagnostics-v1/command.c'],FW/'src')
        ctest('tmg4-timer-wrap',[FW/'tests/timer_wrap_test.c',FW/'src/menu-grid-v2/tile_config.c',FW/'src/menu-grid-v2/menu_config.c'],FW/'src',['-DTD_STOCK_10722=1','-DTIO_TUNER=1'])
        ctest('tmg4-knob',[FW/'tests/knob_test.c',FW/'src/diagnostics-v1/knob_calibration.c'],FW/'src')
        ctest('tuner-pitch',[FW/'tests/tuner_pitch_test.c',FW/'src/tuner-v1/tuner_pitch.c'],FW/'src')   # made-up strings: 2 cents, 100 ms, noise, two strings, and the readings of tests/tuner_model.py bit by bit
        ctest('tuner-page',[FW/'tests/tuner_page_test.c',FW/'src/tuner-v1/tuner_pitch.c',FW/'src/tuner-v1/tuner_session.c',FW/'src/tuner-v1/tuner_show.c'],FW/'src')   # every way the page can end gives the microphone back and wipes the sound
        ctest('tuner-view',[FW/'tests/tuner_view_test.c',FW/'src/tuner-v1/tuner_view.c',FW/'src/common-v1/tio_text.c'],FW/'src')   # the page's drawing: every state, both languages
        ctest('tuner-font',[FW/'tests/tuner_font_test.c',FW/'src/tuner-v1/tuner_view.c',FW/'src/navigation-runtime-v1/nav_lvgl.c',FW/'src/font-v1/font_test.c',FW/'src/common-v1/tio_text.c'],FW/'src',layout_steps.base_flags())   # the page keeps its fonts at both text sizes of RayNeo's pages, and they hold its words
        run('tuner-service',['python3','-I',FW/'tests/tuner_service_host_test.py'])   # every way the page opens and ends, the knob, the panel, and that the two hooks leave every other session to stock
        run('tuner-stock',['python3','-I',FW/'tests/tuner_stock_test.py','--stock',tree_stock])   # what the two hooks rely on in the stock AP
        run('tuner-private',['python3','-I',FW/'tests/tuner_private_test.py'])   # no file, flash, log or phone message in src/tuner-v1
        run('tmg4-identity',['python3','-I',FW/'tests/identity_test.py'])
        run('tmg28-build-ref',['python3','-I',FW/'tests/build_ref_test.py'])   # toolchain/build.sh --ref builds a commit's own files and nothing of the working tree; in scratch repositories, no container
        run('tmg-release-label',['python3','-I',FW/'tests/release_label_test.py'])   # the label comes from firmware/RELEASE, not the folder name
        ctest('tmg4-menu-lang',[FW/'tests/menu_lang_test.c',FW/'src/global-remote-v1/lang_flag.c',FW/'src/global-remote-v1/lang_store.c'],FW/'src')
        ctest('tmg4-lang-store',[FW/'tests/lang_store_test.c',FW/'src/global-remote-v1/lang_store.c'],FW/'src')
        ctest('tmg13-lock-core',[FW/'tests/lock_core_test.c',FW/'src/lock-v1/lock_core.c'],FW/'src')   # PIN lock state and start-up tables, delays, clock faults
        ctest('tmg23-guard',[FW/'tests/board_guard_test.c'],FW/'src')   # boot guard state machine: codec, banks, corrupt banks, failing I/O, power cut, K and clear, probation, identity reset (pure code)
        ctest('tmg23-guard-fault',[FW/'tests/board_guard_fault_test.c'],FW/'src')   # the guard under injected storage faults (refused, garbled, power loss atomic and torn; one read failure). Checked after each boot and clear: the bank tbg_load chooses (the newest verified store or one older, or none good), and an ON boot's mark against the true count (at most one low per torn or garbled UNREADABLE repair write). Probation and retry bookkeeping are board_guard_test's
        run('tmg23-guard-switch',['python3','-I',FW/'tests/board_guard_switch_test.py'])   # the guard's test switches compile only in an emuOnly tree
        run('tmg23-card-fault-switch',['python3','-I',FW/'tests/card_fault_switch_test.py'])   # the card features' test switch TIO_HOLD_FAULT_TEST compiles only in an emuOnly tree; the release form holds no fault; value 1 faults only the wheel hold, value 2 only the paging callback, value 3 only the notification card's layout font site right after G (the Gfault-card point)
        run('tmg23-board-v2',['python3','-I',FW/'tests/board_v2_host_test.py','--out',out/'tmg23-board-v2'])   # the board module's host test, device form (about 6 s): the 13 failure-event sites by their real paths and the latch, the guard's place, icon-text font moves and kept fonts
        run('tmg23-guard-glue',['python3','-I',FW/'tests/board_guard_glue_test.py'])   # tb_guard.c's glue against stubbed stock: decision, second ctor, K trip, probation, failed clear, tick wrap, read error, the failure-event latch
        run('tmg23-release-switches',['python3','-I',FW/'tests/board_release_switches_test.py'])   # every compile unit, preprocessed with build.py compile_flags, has TB_INJECT 0 and the exact TB_INJ, and each twin's one site expands to (0 == (k)); 15 planted bypasses caught; and the card features' TIO_HOLD_FAULT_TEST: 0 with the same flags, one default in notif_card_up.h, named by nothing the build reads
        run('tmg23-guard-gate',['python3','-I',FW/'tests/board_guard_gate_test.py'])   # every board entry point outside the BoardView hooks checks tb_guard_on(), is board-only, data, or one of the listed places of the stored layout, which work with the board off
        run('tmg23-card-gate',['python3','-I',FW/'tests/card_gate_source_test.py'])   # the knob paging, the wheel hold and the remote's raw-skip reach gated work only through tio_card_up/tio_card_up_any; G's callers are the three LVGL-thread entries; G has one function, notif_card_on (notif_card.h), called only by guard() and the card's three sites; self-checked on paging and hold mutants
        ctest('tmg13-lock-store',[FW/'tests/lock_store_test.c',FW/'src/lock-v1/lock_store.c',FW/'src/lock-v1/lock_core.c'],FW/'src')
        ctest('tmg13-lock-view',[FW/'tests/lock_view_test.c',FW/'src/lock-v1/lock_view.c',FW/'src/lock-v1/lock_core.c',FW/'src/common-v1/tio_text.c'],FW/'src')
        ctest('tmg13-lock-codec',[FW/'tests/lock_codec_test.c',FW/'src/lock-v1/lock_codec.c',FW/'src/lock-v1/lock_service.c',FW/'src/lock-v1/lock_store.c',FW/'src/lock-v1/lock_core.c'],FW/'src')
        layout_step('tmg13-lock-native')   # key/wheel hooks, gates, boot, anchor, TLK: routing against stubbed stock
        ctest('tmg18-battery-codec',[FW/'tests/battery_codec_test.c',FW/'src/battery-v1/battery_codec.c',FW/'src/battery-v1/battery_service.c'],FW/'src')   # TBQ:/TBA: records, carrier, register allow-list, paging, gate, failed reads (pure code)
        ctest('tmg19-battery-hold',[FW/'tests/battery_hold_test.c',FW/'src/battery-v1/battery_codec.c',FW/'src/battery-v1/battery_hold.c'],FW/'src')   # HOLD/RELEASE records and every way a charge hold ends (pure code)
        ctest('tmg20-battery-limit',[FW/'tests/battery_limit_test.c',FW/'src/battery-v1/battery_codec.c',FW/'src/battery-v1/battery_hold.c',FW/'src/battery-v1/battery_limit.c'],FW/'src')   # LIMIT records, thresholds of every target, hysteresis, insertion, full once, case path, safety releases, the case level byte (pure code)
        layout_step('tmg18-battery-native')   # TBQ: routing, gate, ship mode, NULL record against stubbed stock
        run('tmg21-font-tables',['python3','-I',FW/'tests/font_tables_test.py'])   # the committed font tables equal tools/font_tables.py's output and every glyph decodes, by fmt_txt rules, to the font file's pixels
        run('text24-doubling',['python3','-I',FW/'tests/font_double_test.py'])   # 24 px text from the 12 px tables: every 24 px glyph the image stored before is its 12 px glyph doubled, pixel by pixel; the real callbacks draw the same bytes into the draw buffer as stock's do from those stored tables, for every glyph and four row widths, with equal descriptors for every code point, and draw nothing without a draw buffer
        layout_step('tmg21-font-install')   # the preloader's reset first, the punctuation wrapper requested while the node holds stock, then the Medium text size's fonts ahead of stock on the 18, 20 and 24 px nodes, and Small and Medium swapped later, with the built-in font's descriptor callback and the module's bitmap callback (no buffer: no bitmap and no stock call), stock kept on any miss or with no wrapper; the board label's request gives a font falling back into the pair stock's fallback (stubbed stock)
        layout_step('tmg27-lock-pin-font')   # every text of the PIN screen's band T labels (hint, time, battery; EN and ZH, from tlv_layout) is wholly in the 20 px chain's pixel tables and fits its box at their advances; stock's font, NULL or a missing code point says no (real tables, real install against stubbed stock)
        run('fonts-coverage',['python3','-I',FW/'tests/font_coverage_test.py'])   # which Unicode blocks the 20/24 px default chain (the 12 px tables, read from font_test.c's install calls) and turbo-px16 hold, per block, against pinned counts; the 24 px chain holds exactly the 20 px chain's code points; no combining or format mark and nothing outside plane 0 on any surface
        run('tmg23-notif-font16',['python3','-I',FW/'tests/font16_tables_test.py'])   # turbo-px16, the card's 16 px table derived from GNU Unifont 18.0.02, equals tools/font16_tables.py's output from the pinned inputs and decodes to their pixels for the explicit code point lists (the base list and the additions, 5,022 code points); the additions: A1 GB2312 level 1 complete, A2 the 18 symbols with O6b their Unifont widths, A3 the 24 named interjections pinned by SHA-256, A4 Latin Extended-A, Greek, Cyrillic and IPA each exactly its block's rule at 8 px, G1 under stock's 512-cmap and 65,536 glyph-id limits (the generator's guard refuses past either), G2 no combining or format mark; the license obligations: OFL-only wording, the exact header, license file = copyright notice + the pinned OFL text (= the in-image notice), the generator stops on altered inputs, no placeholder glyph, the 32 narrow symbols at 8 px; the default-chain tables equal fw/tmg22's (C text and digest); the boot path has fw/tmg22's text; the card font's names only where they belong
        layout_step('tmg23-notif-card')   # the card's 16 px font: never made at boot, made at the first card and kept in the lock slot, reused with no new allocation, no chain or fallback into it (every other font byte unchanged), the NULL-buffer-safe bitmap callback, fallback to the first stock font of the 20 px chain with a bounded walk, heap out / no lock / no built-in callbacks give NULL and the layout keeps stock's font; the label site is the stock long-mode call alone and the layout pass with G true gives r6 and the four labels one font, with G false nothing (the layout thunk is Arm code: the image test)
        layout_step('tmg23-notif-lock-slot')   # the real lock_card_font_slot (lock_native.c, with tests/lock_native_test.c's stock model) under the real notif_card_font: lock state present (locked; anchor displaced) gives &card_font with no allocation, no lock state gives NULL with no font and no lock made, a filled slot is returned with no second font, the card rebuilt after onDestroy -> onInit reuses the same font on its new labels (no second font, no free), and with TLK_OFF the font is still made
        run('tmg23-notif-card-image',['python3','-I',FW/'tests/notif_card_image_test.py','--zip',args.tree_firmware or args.firmware,'--stock',tree_stock]+(['--built',args.tree_build] if args.tree_build else []))   # stock 1.0.7.22 only: the card's two call sites and the layout thunk decoded from the built AP image, the five stock functions it reads pinned by hash, r4 the page on every path to the layout site, no other way in, the layout run only for a kind-1 item (its two callers, each behind its kind-1 test), the thunk's r6 the font of the body measure (line space 6, flag 0) and both header measures, the card font's constructor called only by notif_card_font (and that only by the layout site's notif_card_measure_font and the music page's rows_font through notif_card_font_guarded), the label site's wrapper reaching only the stock long-mode setter, and both font notices (turbo-px16's license text, Fusion's TFT_NOTICE) in the linked image
        layout_step('tmg23-notif-geom')   # the card geometry against a model of the stock card and layout: the stock call first, the full card 532 x 168 with radius 0 and padding 4, title/body at x 0 and 522 wide, idempotent over every state (again, and after a fresh layout), NULL page or objects give only the stock call, smartflight / suggestion / centred / empty cards keep stock (radius back to 12, body line space back to 6), the lift y 2 only with the geometry, the reply bar at panel height + 8, the body at pitch 18 (line space 0) on every geometry pass; G10 stepped intensity: a geometry card gives the app name lens-mid 0x007700 and the icon opa 0x77, shown or hidden, the title, subtitle and body no colour write, and a stock card after it gets lens-full and opa 255 back; G11 the guard: G false, or the labels not on the card font, gives only the stock call and y 8, with no colour or opa write either
        run('tmg23-notif-paging',['python3','-I',FW/'tests/notif_paging_host_test.py'])   # the knob paging: the shared predicate (each of the 14 inputs false alone, no call before the first card, V), G over the real tb_guard.c, the paging callback (registration with no allocation, the gate, the step record, the lazy control block across onDestroy -> onInit, the body block and the cut mark's seven cases, the set_text source rule, the page prefix (the page number, U+00BB, a space) on pages 2-64: its bytes, the first line's word that fits or moves, CJK and emoji first lines, the refused page) under ASan with an exact-size allocator, R3 i-iii, the prefix code points in the card font's list
        run('tmg23-wheel-hold',['python3','-I',FW/'tests/wheel_hold_host_test.py'])   # the wheel hold: the real lock_native.c hook and held read (bounded reads, malformed reads, one step and one activity call per call with INT32_MAX/INT32_MIN x 32, the kept remainder capped at 4 detents and dropped after 250 ms or a reversal, the step record, a remote step during a drain, one calibration call, locked states untouched, no store on a read-only lock state); over the real notif_card_up.c and tb_guard.c the guard off with a card shown is stock in TLK_OFF and TLK_UNLOCKED; R3 (i); the firmware objects call the predicate and keep the held read apart
        layout_step('tmg23-notif-held-slot')   # the real lock_notif_held_slot: no lock state NULL; the step record one-shot; the slot zeroed at boot, kept across the lock's own work, found with the anchor displaced; TLK_OFF the same
        layout_step('tmg27-notif-gone')   # a waiting card whose notification was removed on the phone after it came is skipped; other numbers, kinds and times, texts with message reply on, map: UIDs, the 33rd removal and no lock state are stock's answer
        run('tmg23-notif-geom-image',['python3','-I',FW/'tests/notif_geom_image_test.py','--zip',args.tree_firmware or args.firmware,'--stock',tree_stock]+(['--built',args.tree_build] if args.tree_build else []))   # stock 1.0.7.22 only: the align step's two call sites and both thunks decoded from the built AP image, the thirteen stock functions the geometry was read on pinned by hash, the lift call reached for +0x61 == 1 or 4 only, no other stock-part branch or aligned word to the thunks or their C entries and, in the module, only the thunks branching to the C entries (32-bit branches; no module word pointing at any of the four); the show handler's +0x60/+0x61 stores before show_item and its call of show_item on the handler's page and item, show_item's fill before its align step and the kind-4 widget's restore only for another kind; check 6, stepped intensity: the label style function's lens-full call, the card and kind-4 widget code's text colour and opa callers exactly the listed ones (stock and built), notif_card_geometry calling each setter once; check 9, the panel radius's writers (the page build's 12, the kind-4 widget's set and restore, the listed radius calls)
        run('tmg27-notif-gone-image',['python3','-I',FW/'tests/notif_gone_image_test.py','--zip',args.tree_firmware or args.firmware,'--stock',tree_stock]+(['--built',args.tree_build] if args.tree_build else []))   # stock 1.0.7.22 only: the Removed event's cancel and the first waiting card's "may this card show" go to ours with stock's arguments, the seven functions around them are stock elsewhere (the arriving card's call included), and nothing else reaches ours
        run('tmg23-notif-card-guard',['python3','-I',FW/'tests/notif_card_guard_host_test.py'])   # the card under the board guard: G off at each of the four card sites gives TMG22's card with no write and no font made, off then on moves fonts, geometry, pitch 18, lift and the stepped intensity in one layout pass (no colour or opa write while G is off), an align-only re-show after the decision stays stock, measure = draw in all four combinations of G and the font, the real tb_guard.c (no on-to-off within a boot but at the 512-timer cap), R3 i-iii
        run('tmg23-notif-card-guard-source',['python3','-I',FW/'tests/card_guard_source_test.py'])   # the four card sites in the source: G after the loads and before every call of ours, G false writes nothing, one G read per call, the stepped intensity behind G and the font check (15 mutants refused)
        run('tmg19-battery-hook-image',['python3','-I',FW/'tests/battery_hook_image_test.py','--zip',args.tree_firmware or args.firmware,'--stock',tree_stock]+(['--built',args.tree_build] if args.tree_build else []))   # the keep-alive hook decoded from the built AP image, named by a rebuild's symbols.json, and every other way in
        ctest('btc-fallback',[FW/'tests/btc_fallback_test.c',FW/'src/btc-fallback-v1/btc_fallback.c'],FW/'src',['-DBTCFB_HOST'])   # the embedded controller file: every way stock's load can fail, the good file (nothing of ours runs), a damaged embedded copy, the status
        run('status-bits',['python3','-I',FW/'tests/status_bits_test.py'])   # the one list of caps bits: no bit or name twice, none unlisted in the firmware's or the phone's diagnostics.h; the phone's codec reads every combination of the bits above 15 that the firmware's encodes; every field of the status goes from each codec to the other unchanged
        dump=[FW/'src/dump-v1'/('dump_'+n+'.c') for n in ('codec','proto','md5','core','list','shot')]
        ctest('dump-core',[FW/'tests/dump_core_test.c',*dump],FW/'src/dump-v1')   # the flash dump: records, region table and range rule, the segment served to a stock-like receiver, the inventory, every refusal, the clock, 200,000 random steps in which no read leaves the open segment; the screenshot: its records, the picture of every way stock sends a frame, a compose at every moment of every try, every refusal and way out, no write to the display's memory
        ctest('dump-frozen',[FW/'tests/dump_frozen_test.c',FW/'src/dump-v1/dump_codec.c',FW/'src/dump-v1/dump_md5.c'],FW/'src/dump-v1')   # the flash copy's and the installer check's records, region table and range rule are those of C42 + TMG28, byte for byte
        ctest('shell-codec',[FW/'tests/shell_codec_test.c',FW/'src/shell-v1/shell_codec.c',FW/'src/dump-v1/dump_codec.c'],FW/'src')   # the glasses shell's codec, shared with the phone: TSQ1/TSR1 records, carrier and envelope, the dump's CRC, every result code, the path assembler in and out of order, every path rule of SPEC-A 5 allowed and refused
        layout_step('dump-native')   # its stock side against stubs: both gates, hook, jobs, page order and bounds, the display's words
        layout_step('shell-native')   # the glasses shell against a stock model: TSQ: routing, the gate one condition at a time and its order, session, sequence, busy and a lost job, the lease, every command's bytes, paging and caps, every path refusal, reads only read-only
        run('shell-readonly-source',['python3','-I',FW/'tests/shell_readonly_test.py','--source-only'])   # the shell's sources: no write, remove, rename, mkdir, sync, mount or ioctl name, re_open once and only read-only, no edit into the shell (altered copies refused); the object rule runs in the gate's fw-build stage
        if args.tree_build:run('rec-image',['python3','-I',FW/'tests/rec_image_test.py','--zip',args.tree_firmware or args.firmware,'--stock',tree_stock,'--built',args.tree_build])   # the recordings list guard is in the built image, calls only what its rule allows, and nothing else reaches it
        else:skip('rec-image','needs --tree-build (the gate passes its own build)')
        run('backup-manifest',['python3','-I',FW/'tests/backup_manifest_test.py','--zip',args.tree_firmware or args.firmware])   # the recovery-backup table in the built image describes the packed files exactly
        if args.tree_build:run('shell-image',['python3','-I',FW/'tests/shell_image_test.py','--built',args.tree_build,'--zip',args.tree_firmware or args.firmware])   # the linked module: every call of the shell on its read-only list, no indirect call, 0x40080000 its only peripheral address and loaded once, entered only at its message and its tick
        else:skip('shell-image','needs --tree-build (the gate passes its own build)')
        if args.tree_build:run('dump-image',['python3','-I',FW/'tests/dump_image_test.py','--built',args.tree_build,'--zip',args.tree_firmware or args.firmware])   # the linked module: every call and address constant of the dump is on the read-only list, no indirect call
        else:skip('dump-image','needs --tree-build (the gate passes its own build)')
        ctest('tmg24-media-codec',[FW/'tests/media_codec_test.c',FW/'src/media-v1/media_codec.c',FW/'src/media-v1/media_parse.c',FW/'src/media-v1/media_store.c',FW/'src/media-v1/media_uplink.c'],FW/'src')   # TMN1/TMQ1/TMR1 records and carriers, whole-value UTF-8, the AMS Entity Update parser, TMS1 banks, the uplink rate and join (pure code)
        ctest('tmg24-media-ams',[FW/'tests/media_ams_test.c',FW/'src/media-v1/media_ams.c',FW/'src/media-v1/media_hooks.c',FW/'src/media-v1/media_parse.c',FW/'src/media-v1/media_codec.c'],FW/'src',['-DTMA_HOST'])   # the ANCS table-word wrappers and AMS core under the ownership oracle: Service Changed, crossing operations, disconnect, C1 evidence, AMS absent, P4, a second link, not installed
        ctest('tmg24-media-stock',[FW/'tests/media_stock_test.c',FW/'src/media-v1/media_ams.c',FW/'src/media-v1/media_parse.c',FW/'src/media-v1/media_codec.c'],FW/'src')   # media_stock.c's GATT calls against stubs that write the stock stub's whole 28-byte find record: a short caller buffer fails under ASan
        layout_step('tmg24-media-native')   # the counter read (TMQ1 op 2, TMC1): one reply per page, read-only (block, AMS, uplink and switch file unchanged); install, off and anchor reasons; uplink counts
        if args.tree_build:run('tmg24-media-abi-image',['python3','-I',FW/'tests/media_abi_image_test.py','--zip',args.tree_firmware or args.firmware,'--built',args.tree_build])   # the discover wrapper forwards stock's fifth (stack) argument, decoded from the built AP image
        else:skip('tmg24-media-abi-image','needs --tree-build (the gate passes its fw-build)')
        run('tmg25-dnd-lottie',['python3','-I',FW/'tests/dnd_lottie_test.py','--stock',tree_stock])   # the Do Not Disturb overlay's lottie (tools/dnd_lottie.py --check): 60x60, 30 fps, 90 frames, 33 static shape layers of types stock's own overlay animation uses, lens-ramp colours, the moon = icon 07, the ring and its timeline, the ink inside band M, the include = the JSON; planted faults refused
        ctest('tmg25-dnd-overlay',[FW/'tests/dnd_overlay_test.c',FW/'src/dnd-v1/dnd_overlay.c',FW/'src/font-v1/font_test.c'],FW/'src',layout_steps.base_flags())   # the Do Not Disturb overlay hooks against stubbed stock and the real pixel tables: the lottie load stock's or ours by the guard (size = length + NUL), the refresh = the stock call, then on our overlay only each label in the 24 px pixel font iff its whole text is covered, centred on band B, the lottie at the top of band M; one or two lines in band B and the core; tft_text_covered on ASCII, CJK, misses, malformed and over-long text
        run('tmg25-dnd-coverage',['python3','-I',FW/'tests/dnd_coverage_test.py','--stock',tree_stock])   # stock's overlay text from the stock AP (keys by hash, tables from stock's language registration): every en-US and zh-CN character in our 24 px tables; the per-label font of every language, missing code points as U+XXXX, no text printed; dnd_overlay.c's covered-language list is exactly the fully covered languages
        run('tmg25-dnd-image',['python3','-I',FW/'tests/dnd_image_test.py','--zip',args.tree_firmware or args.firmware,'--stock',tree_stock]+(['--built',args.tree_build] if args.tree_build else []))   # the overlay's three call sites decoded from the built AP image, the enclosing stock functions and both callees pinned by hash and otherwise unchanged, dnd_refresh's first call the stock refresh, dnd_lottie_load's the guard and the pack loader, no other way into either hook
        run('tmg27-window-off-image',['python3','-I',FW/'tests/window_off_image_test.py','--zip',args.tree_firmware or args.firmware,'--stock',tree_stock])   # stock 1.0.7.22 switches the flash window off at every start: the start area, with the RAM code and its helpers, is stock byte for byte in the built AP; nine changed bytes refused
        ctest('p722-bth-motion-10722',[FW/'tests/bth_motion_test.c'],FW/'bth-v1',['-I',FW/'src/lock-v1','-DTD_STOCK_10722=1'])   # the same body on 1.0.7.22: batch at sp + 0xf8, and "on" clears the last-send time its uncleared RAM holds (state at the freed heap head, since TMG27)
        run('p722-bth-motion-asm',['python3','-I',FW/'tests/bth_motion_asm_test.py'])   # the rx stub as assembled (the C test above only models it): the stores at "motion on" are prev = NaN, the last-send time zeroed, then the enable word; five broken stubs fail it; and the motion hook runs the body only while that same enable word is nonzero
        run('tmg27-bth-block',['python3','-I',FW/'tests/bth_block_10722_test.py'])   # the 1.0.7.22 bth block's two literal edits make bth_state.h's homes (clear to trace ring A covers the enable word; heap starts above the last-send time and prev), and the lock offers head motion exactly when the tree has a bth block (build.py bth_module_flags)
        ctest('tmg4-text',[FW/'tests/tio_text_test.c',FW/'src/common-v1/tio_text.c'],FW/'src')
        layout_step('tuner-tile-model')   # version 4: the six module tiles and the tuner (stock 1.0.7.22)
        ctest('tuner-tile-config',[FW/'tests/tile_config_test.c',FW/'src/menu-grid-v2/tile_config.c'],FW/'src',['-DTD_STOCK_10722=1','-DTIO_TUNER=1'])
        ctest('p722-grid-10722',[FW/'tests/focus_grid_test.c',FW/'src/focus-v1/focus_menu.c',FW/'src/common-v1/tio_text.c',FW/'src/menu-grid-v2/tile_config.c'],FW/'src',['-DTD_STOCK_10722=1','-DTIO_TUNER=1'])   # the 1.0.7.22 Focus grid (port-1 step 4d): stock's own items from the list rule, ordered, with stock's label and image source, our six with our art and dots, grid layouts only
        ctest('p722-menu-records',[FW/'tests/menu_records_test.c'],FW/'src')   # menu_records.h (1.0.7.22 records hook, step 4c): ours by short-form id only, stock's records kept in order byte for byte, ours appended in order, exact block, refusals, no duplicate on a second append
        ctest('p722-focus-list',[FW/'tests/focus_list_test.c'],FW/'src')   # focus_list.h (1.0.7.22 grid list rule, step 4d RD3): reads only a whole list the records hook built; every mismatch stands the overlay down; the icon rows of RayNeo's nine apps by full name, none for any other
        layout_step('tmg12-menu-tail')
        layout_step('tmg12-nav-service')
        layout_step('tmg12-unarmed-services')
        ctest('tmg5-music',[FW/'src/music-runtime-v1/music_test.c',FW/'src/music-runtime-v1/music.c'],FW/'src/music-runtime-v1')
        ctest('tmg5-noncardinal',[FW/'tests/noncardinal_smoothing_test.c'],FW/'src')
        ctest('tmg5-smoothing',[FW/'tests/smoothing_test.c',FW/'src/navigation-runtime-v1/nav_runtime.c'],FW/'src')
        ctest('nav-query',[FW/'tests/nav_query_test.c',FW/'src/navigation-runtime-v1/nav_runtime.c'],FW/'src')   # the QUERY the phone sends after every START changes nothing on a running route (against a twin that gets none)
        ctest('tmg4-prediction',[FW/'tests/pose_prediction_test.c',FW/'src/navigation-runtime-v1/nav_runtime.c'],FW/'src')
        layout_step('tmg4-native-ui')
        layout_step('tmg4-native-status')
        layout_step('tmg12-native-light')
        layout_step('tmg12-native-display')
        layout_step('tmg4-native')
        layout_step('tmg4-stock-abi')
        layout_step('tmg12-stock-layout')
        layout_step('tmg12-layout-lint')
        ctest('tmg12-native-file',[FW/'src/image-upload-test/native_file_bridge_test.c',FW/'src/image-upload-test/native_file_bridge.c',FW/'src/image-upload-test/image_test.c'],FW/'src/image-upload-test')
        layout_step('tmg4-kept')
        layout_step('tmg4-cjk')
        layout_step('tmg10-stock-base')
        run('tmg23-new-only',['python3','-I',FW/'tests/new_only_test.py'])   # newOnly (stock rows of one base only): build.py, the block tool and rebase_apply refuse each mutation; --write refuses
        layout_step('tmg10-render-idle')
else:skip('tmg4-host',unselected('tmg4-host'))
# The wheel hook: the REAL m8_hook_wheel (sliced from menu10.c) against a stock model transcribed from the disassembly; the TMG8 body must fail it.
seen.add('tmg9-wheel-hook')
if selected('tmg9-wheel-hook'):
    if args.layout_steps_done:layout_step('tmg9-wheel-hook')   # recorded as skipped
    else:
        with collect('tmg9-wheel-hook'):layout_step('tmg9-wheel-hook')
else:skip('tmg9-wheel-hook',unselected('tmg9-wheel-hook'))
# TMG9 detent D: caps bit 10, the D-carrying TMG2 SET (peer byte 2), D/50 in the menu record, the status pairing; the record's shape.
seen.add('tmg9-detent')
if selected('tmg9-detent'):
    with collect('tmg9-detent'):ctest('tmg9-detent',[FW/'tests/tmg9_detent_test.c',FW/'src/menu-grid-v2/menu_config.c',FW/'src/diagnostics-v1/diagnostics.c'],FW/'src')
else:skip('tmg9-detent',unselected('tmg9-detent'))
if args.firmware_only:
    # Every other manifest group is skipped by name; the run ends before the release ZIP is opened.
    for group in sorted({v['group'] for v in manifest.values() if v['status']=='run'}-FIRMWARE_GROUPS):skip(group,'firmware-only')
    wait();write_seconds()
    (out/'report.json').write_text(json.dumps({'passed':True,'firmwareOnly':True,'jobs':JOBS,'groups':groups,'deviceIO':False,'hardwareValidated':False,'skipped':skipped,'excluded':sum(v['status']=='excluded' for v in manifest.values())},indent=2)+'\n')
    raise SystemExit(0)
seen.add('shared-sources')
if selected('shared-sources'):
    # Every C/H file name present in both the firmware tree and the addon must be byte-identical, except these.
    shared_exceptions={
        # The firmware copy (in the firmware build) has the TMG7 caret and TMG8 brightness rule and a tint callback;
        # the phone compiles the older copy and AppUI.m mirrors the newer behaviour by hand. Syncing the firmware side
        # would change the ZIP; syncing the phone side needs common-v1 headers and a tint callback in AppUI.m.
        'app_view.c':'firmware and phone copies differ on purpose (see above)','app_view.h':'firmware and phone copies differ on purpose (see above)',
    }
    # Objective-C phone headers with leftover copies in firmware/src: no firmware build or test reads those copies,
    # and the addon's copies are the live ones.
    for name in ['AppBridge.h','AppPackage.h','AppTransport.h','AppUI.h','DashboardCard.h','DisplayPhoneSession.h',
                 'DisplayPhoneTransport.h','DisplayPhoneUI.h','DisplayReplyObserver.h','NativeNavigation.h',
                 'TDPhoneBridge.h','TDPhoneReply.h','TDPhoneRun.h','TDPhoneStore.h','TDPhoneUI.h']:
        shared_exceptions[name]='phone header; the firmware/src copy is an unused leftover'
    # The phone's copies say more: backup_word has the out-of-time reason (TD_BKR_TIME) and the repeat functions, which only the phone
    # uses; diagnostics holds the same code in another order. status-bits (tmg4-host) sends every field of the status from each
    # diagnostics.c to the other.
    for name in ('backup_word.c','backup_word.h','diagnostics.c','diagnostics.h'):
        shared_exceptions[name]='the phone copy adds what only the phone uses; status-bits compares the wire'
    def c_sources(root):
        found={}
        for path in root.rglob('*'):
            parts=path.relative_to(root).parts
            if path.suffix not in ('.c','.h') or not path.is_file() or 'build' in parts:continue
            found.setdefault(path.name,[]).append(path)
        return found
    fw_sources,phone_sources=c_sources(FW),c_sources(P)
    common=sorted(set(fw_sources)&set(phone_sources))
    # These must exist on both sides; a missing copy must not pass as 'not shared'.
    required_shared=['tile_config.c','tile_config.h','lang_store.c','lang_store.h','diagnostics.c','diagnostics.h','command.h',
                     'knob_calibration.c','knob_calibration.h','lock_codec.c','lock_codec.h','battery_codec.c','battery_codec.h','media_codec.c','media_codec.h','backup_word.c','backup_word.h','dump_codec.c','dump_codec.h',
                     'shell_codec.c','shell_codec.h',
                     # The dashboard's layout rules, which the phone reads, checks and writes a layout with.
                     'tb_layout.h','tb_switches.h','tb_strip.h','tb_text.h','tb_select.h','tb_clock.h','tb_check.h','tb_mainlay.h','tb_cfg.h','tb_guard.h']
    missing=[n+' ('+side+')' for n in required_shared for side,found in (('firmware',fw_sources),('phone',phone_sources)) if n not in found]
    if missing:raise RuntimeError('required shared source missing: '+', '.join(missing))
    stale=sorted(set(shared_exceptions)-set(common))
    if stale:raise RuntimeError('shared-sources exception no longer on both sides, remove it: '+', '.join(stale))
    compared=0
    for name in common:
        if name in shared_exceptions:continue
        if len(fw_sources[name])!=1 or len(phone_sources[name])!=1:
            raise RuntimeError('shared source name is ambiguous: '+name+' ('+', '.join(str(p.relative_to(ROOT)) for p in fw_sources[name]+phone_sources[name])+')')
        if fw_sources[name][0].read_bytes()!=phone_sources[name][0].read_bytes():
            raise RuntimeError('shared source mismatch: '+str(fw_sources[name][0].relative_to(ROOT))+' vs '+str(phone_sources[name][0].relative_to(ROOT)))
        compared+=1
    if not compared:raise RuntimeError('shared-sources compared no file')
    groups.append('shared-sources');say(f'shared-sources: PASS ({compared} identical, {len(shared_exceptions)} listed exceptions)')
else:skip('shared-sources',unselected('shared-sources'))

seen.add('pins')
if selected('pins'):
    # This release's ZIP against its firmware-pins JSON and its stock base; the gate runs the full generator --check. The pins in
    # --pins-dir were made from this very ZIP by the same checks, and a candidate has no ZIP in releases.json to verify with.
    with collect('pins'):
        if not args.pins_dir:run('pins',['python3','-I',FW/'tools/phone_pins.py','--verify',args.release,'--zip',args.firmware,'--dir',P])
        # The stock package against its own entry in the firmware-pins JSON (every member equal to the base's stock ZIP).
        if stock_label:run('pins-stock-package',['python3','-I',FW/'tools/phone_pins.py','--verify',args.release,'--package',stock_label,'--zip',stock_package,'--dir',pins_from])
        # The generator itself, with this release's ZIP and the tree's ZIP (once when they are the same file); release ZIPs
        # not given here are read from $TURBO_INPUTS.
        zips=[args.firmware]+([args.tree_firmware] if args.tree_firmware and args.tree_firmware.resolve()!=args.firmware.resolve() else [])
        run('pins-generator',['python3','-I',FW/'tests/phone_pins_test.py',*zips])
        # Which releases may exist: on 1.0.7.22 for 1037-full, a TMG build first and RayNeo's own ZIP second.
        run('pins-release-lines',['python3','-I',FW/'tests/phone_release_line_test.py'])
        # firmware/tools/release_pins.py open and record, and build.py's two states of a tree, in scratch repositories with the released ZIP.
        run('pins-release-record',['python3','-I',FW/'tests/release_pins_test.py'])
else:skip('pins',unselected('pins'))

test('host',['HostCompatibilityTests.m'])
test('feature-list',['tests/FeatureListTests.m','FeatureList.m'])   # the one list of feature names: 1.0.37 has exactly the named ones, any other host none
test('guard',['ExperimentalOTAGuardTests.m','ExperimentalOTAGuard.m'])
test('language',['tests/TIOLanguageTests.m'])
test('voice-exit',['tests/VoiceExitTests.m','Core.m'],extra=['-fmodules','-Wno-unused-parameter'])
test('stability',['RoadMap.m','nav_runtime.c','tests/StabilityTests.m'])
test('coordinates',['RoadMap.m','nav_runtime.c','tests/CoordinateTests.m'])
test('replay',['RoadMap.m','NativeNavigation.m','nav_runtime.c','tests/RoadMapTests.m'],[P/'tests/maps',out,'v2'])
test('tmg6-navigation',['NativeNavigation.m','nav_runtime.c','tests/TMG6NavigationTests.m'],extra=['-Dcalloc=TNVTestCalloc'])
test('tmg6-route',['NavigationGuidance.m','RoadMap.m','nav_runtime.c','tests/TMG6RouteTests.m'])
test('guidance',['NavigationGuidance.m','tests/NavigationGuidanceTests.m'])
test('labels',['RoadMap.m','near_roads.c','NavigationGuidance.m','RoadTiles.m','nav_runtime.c','tests/RoadMapLabelTests.m'],[],['-DTIO_MAPKIT_ENABLED=1'])
# Code that waits with dispatch_after, on the test's own clock (tests/LaterClock.h).
LATER_CLOCK=['-I',P/'tests','-Ddispatch_after=TIOLaterAfter','-Ddispatch_time=TIOLaterTime']
# A trip belongs to the navigation service: it outlives the page and Turbo, ends only by End, another caller, arrival or lost location (each with its reason), offers the same frames, and nothing runs when idle.
test('navigation-service',['tests/NavigationServiceTests.m','NavigationService.m','NavigationTrace.m','NavigationGuidance.m','RoadMap.m','near_roads.c','RoadTiles.m','NativeNavigation.m','nav_runtime.c'],[],['-DTIO_MAPKIT_ENABLED=1','-DNSHomeDirectory=TIOTestHome','-framework','MapKit','-framework','CoreLocation',*LATER_CLOCK])
# The glasses reconnect by themselves within bounds, a failed file blocks a new session for 90 s at most, and the trip summary other screens show.
test('navigation-reconnect',['tests/NavigationReconnectTests.m','NavigationService.m','NavigationTrace.m','NavigationGuidance.m','RoadMap.m','near_roads.c','RoadTiles.m','NativeNavigation.m','nav_runtime.c'],[],['-DTIO_MAPKIT_ENABLED=1','-DNSHomeDirectory=TIOTestHome','-framework','MapKit','-framework','CoreLocation'])
# The Navigation page's Position choice: Live until the user picks Simulate, kept by the service across pages.
test('navigation-source',['tests/NavigationSourceTests.m','NavigationService.m','NavigationTrace.m','NavigationGuidance.m','RoadMap.m','near_roads.c','RoadTiles.m','NativeNavigation.m','nav_runtime.c'],[],['-DTIO_MAPKIT_ENABLED=1','-DNSHomeDirectory=TIOTestHome','-framework','MapKit','-framework','CoreLocation'])
# The navigation trace is appended, never rewritten: a two-hour trip writes a few MB, one trip's file is capped, every trip has an end line.
test('navigation-trace',['tests/NavigationTraceTests.m','NavigationTrace.m'])
# TNVPauseForOTA through the real NativeNavigationUI.m on a controlled clock: replacing a session whose file was never resolved keeps it NO until Turbo restarts.
test('navigation-pause',['tests/NavigationPauseTests.m','NativeNavigationUI.m','NativeNavigation.m','TNVTransport.m','nav_runtime.c','tests/diagnostic_stub.m'],extra=['-I',P/'tests/shims','-DNSHomeDirectory=TIOTestHome'])
# The same service without a route: who starts the map, the question before the first request, each state's words, its end, a trip in its place.
test('navigation-nearby',['tests/NavigationNearbyTests.m','NavigationService.m','NavigationTrace.m','NavigationGuidance.m','RoadMap.m','near_roads.c','RoadTiles.m','NativeNavigation.m','nav_runtime.c'],[],['-DTIO_MAPKIT_ENABLED=1','-DNSHomeDirectory=TIOTestHome','-framework','MapKit','-framework','CoreLocation'])
# The page's destination search with the real UIKit: an older search's answer changes nothing after a newer search, a pin, Start or Apple Maps.
catalyst_test('navigation-page',['tests/NavigationPageTests.m','NavigationService.m','NavigationTrace.m','NavigationGuidance.m','RoadMap.m','near_roads.c','RoadTiles.m','NativeNavigation.m','nav_runtime.c','TIODesign.m','TIOKit.m','TIOKitModel.m','Localization.m','TIOLanguage.m','TIOTextLanguage.m'],extra=['-DTIO_MAPKIT_ENABLED=1','-framework','MapKit','-framework','CoreLocation','-framework','NaturalLanguage'])
test('tiles',['RoadTiles.m','tests/RoadTilesTests.m'])
# Where am I without a route: the street, the way along it and the next intersection, on drawn corners and on two real city centres.
test('near-roads',['near_roads.c','tests/near_roads_test.c'])
test('near-roads-map',['near_roads.c','tests/NearRoadsMapTests.m'],[P/'tests/maps'])
# The map without a route: which streets the glasses get, their names in both languages, and the area's own tiles, kept 24 hours. Stand-in tile store, no request.
test('road-map-nearby',['tests/RoadMapNearbyTests.m','RoadMap.m','near_roads.c','NavigationGuidance.m','RoadTiles.m','nav_runtime.c'],[P/'tests/maps'],['-DTIO_MAPKIT_ENABLED=1'])
test('road-map-nearby-en',['tests/RoadMapNearbyTests.m','RoadMap.m','near_roads.c','NavigationGuidance.m','RoadTiles.m','nav_runtime.c'],[P/'tests/maps'],['-DTIO_MAPKIT_ENABLED=1','-UTIO_TEST_UI_LANGUAGE_ZH'])
test('rate',['NativeNavigation.m','nav_runtime.c','tests/PoseRateTests.m'],extra=['-Dcalloc=TNVTestCalloc'])
test('tmg5-navigation',['NativeNavigation.m','nav_runtime.c','NavigationGuidance.m','tests/TMG5NavigationTests.m'],extra=['-Dcalloc=TNVTestCalloc'])
test('tmg5-roads',['RoadMap.m','nav_runtime.c','tests/TMG5RoadFilterTests.m'])
test('session',['NativeNavigationTests.m','NativeNavigation.m','TNVTransport.m','nav_runtime.c','tests/diagnostic_stub.m'])
test('glasses-file',['tests/GlassesFileTransportTests.m','TIOGlassesFileTransport.m','tests/diagnostic_stub.m','tests/fixtures/wp8/LegacyFocusTransport.m','tests/fixtures/wp8/LegacyMusicTransport.m','tests/fixtures/wp8/LegacyTDTransport.m','focus.c','music.c','command.c','diagnostics.c'])
test('app-sends',['tests/AppSendTests.m','AppBridge.m','AppTransport.m','AppPackage.m','app.c','app_command.c','app_runner.c','app_store.c','app_view.c'],extra=['-I',P/'tests/shims','-DNSHomeDirectory=TIOTestHome','-Ddispatch_after=TIOTestAfter','-lz','-framework','CoreGraphics'])   # what a refused, failed or unanswered command to the app slots leaves behind, and whether an update waits for it
test('menu-layout',['MenuLayoutTests.m','MenuLayout.m','menu_config.c','tile_models.c','tile_model_v1.c','tile_model_v2.c','tile_model_v3.c','tile_model_v4.c','AppPresence.m'],extra=['-DTIO_TILE_GLASSES=1',*LATER_CLOCK])
# The dashboard layout's model against records that the firmware's own tool makes from tests/fixtures/board: lossless both ways, every edit
# leaves a record that the glasses take, and where a refused byte belongs.
board_records=[]
if selected('board-record'):
    (out/'board-records').mkdir(exist_ok=True)
    board_records=[run('board-record-'+f.stem,['python3','-I',FW/'tools/board_record.py','record',f,'-o',out/'board-records'/(f.stem+'.bin')]) for f in sorted((P/'tests/fixtures/board').glob('*.json'))]
test('board-record',['tests/BoardRecordTests.m','BoardRecord.c'],[out/'board-records'],['-Wall','-Wextra'],after=board_records)
test('board-draft',['tests/BoardDraftTests.m','BoardDraft.m','BoardRecord.c'],extra=['-Wall','-Wextra',*LATER_CLOCK])   # one draft for each pair of glasses: its file, a damaged one, a failed write, and what each reading of the glasses does to it
test('board-link',['tests/BoardLinkTests.m','BoardLink.m','BoardDraft.m','BoardRecord.c'],extra=['-Wall','-Wextra'])   # the layout messages against the glasses' own store (board/tb_cfg.h) and boot guard (board/tb_guard.h), on two files each in memory: every packet and answer lost, refused, late or changed, the app closed, the store failing, another phone, the layout set aside, the board off, a new start in the middle, the power cut at each write; what the phone says at the end is what the glasses hold
test('board-widgets',['tests/BoardWidgetsTests.m','BoardWidgets.m','A2UIProtocol.m','DashboardCard.m','card.c'],extra=['-Wall','-Wextra','-Wno-unused-parameter'])   # RayNeo's widget list, read only: every form of the answer, our own question and its number, the answers to RayNeo's
test('board-ability',['tests/BoardAbilityTests.m','BoardLink.m','BoardDraft.m','BoardRecord.c','BoardWidgets.m','A2UIProtocol.m','DashboardCard.m','card.c','AppPresence.m','ProtocolContext.m','GlassesKnown.m'],extra=['-I',P/'tests/shims','-DNSHomeDirectory=TIOTestHome','-Wno-nullability-completeness'],runs=[[],['late']])   # which glasses take a layout, and BoardSend.m itself (the test takes it in as text): no byte to others, during an update or in the background; a lost link, other glasses, an old status
test('glasses-known',['tests/GlassesKnownTests.m','GlassesKnown.m'])   # which glasses answered a tapped question: what creates, completes and deletes an entry, two pairs, a restart, damaged values
test('glasses-lock',['tests/GlassesLockTests.m','GlassesLock.m','lock_codec.c','AppPresence.m'],extra=LATER_CLOCK)   # TLK:/TKA: through the shared codec, token exchange, caps bit 11, caps stale or refused while locked (seen glasses), first contact while locked (QUERY proves the lock), MOTION_ON refused, page model
test('battery-info',['tests/BatteryInfoTests.m','BatteryInfo.m','BatteryLog.m','battery_codec.c','AppPresence.m','../firmware/src/battery-v1/battery_service.c','../firmware/src/battery-v1/battery_hold.c','../firmware/src/battery-v1/battery_limit.c'],extra=LATER_CLOCK)   # TBQ:/TBA: through the shared codec against the firmware services, scaling of every field, caps bits 12 to 14, paging, refusals, timeout, hold, limit
catalyst_test('menu-fast-turns-page',['tests/MenuFastTurnsPageTests.m','MenuLayout.m','menu_config.c','tile_models.c','tile_model_v1.c','tile_model_v2.c','tile_model_v3.c','tile_model_v4.c','MenuLens.m','MenuPicture.m','TDPhoneRun.m','TDPhoneStore.m','TDPhoneReply.m','command.c','diagnostics.c','backup_word.c','wear_word.c','knob_calibration.c','AppPresence.m','TIOScreenHold.m','TIODesign.m','TIOKit.m','TIOKitModel.m','Localization.m','TIOLanguage.m','TIOTextLanguage.m'],extra=['-DTIO_UI_PREVIEW=1','-DTIO_TILE_GLASSES=1','-framework','NaturalLanguage'])   # the Fast turns row of Menu and wheel with the real UIKit, about 20 s
catalyst_test('tile-order-page',['tests/TileOrderPageTests.m','MenuLayout.m','menu_config.c','tile_models.c','tile_model_v1.c','tile_model_v2.c','tile_model_v3.c','tile_model_v4.c','MenuLens.m','MenuPicture.m','TDPhoneRun.m','TDPhoneStore.m','TDPhoneReply.m','command.c','diagnostics.c','backup_word.c','wear_word.c','knob_calibration.c','AppPresence.m','TIOScreenHold.m','TIODesign.m','TIOKit.m','TIOKitModel.m','Localization.m','TIOLanguage.m','TIOTextLanguage.m'],extra=['-DTIO_UI_PREVIEW=1','-DTIO_TILE_GLASSES=1','-framework','NaturalLanguage'])   # Tile order and the menu picture with the real UIKit: the Tuner only for glasses with version 4
catalyst_test('text-size-row',['tests/TextSizeRowTests.m','MenuLayout.m','menu_config.c','tile_models.c','tile_model_v1.c','tile_model_v2.c','tile_model_v3.c','tile_model_v4.c','MenuLens.m','MenuPicture.m','TDPhoneRun.m','TDPhoneStore.m','TDPhoneReply.m','command.c','diagnostics.c','backup_word.c','wear_word.c','knob_calibration.c','AppPresence.m','TIOScreenHold.m','TIODesign.m','TIOKit.m','TIOKitModel.m','Localization.m','TIOLanguage.m','TIOTextLanguage.m'],extra=['-DTIO_TILE_GLASSES=1','-DTIO_TEST_UI_LANGUAGE_ZH=1','-framework','NaturalLanguage'])   # the Text size row of the Glasses page and its list page; the language stays in the process, because the test sets Chinese and the preference suite is shared
test('menu-lens',['tests/MenuLensTests.m','MenuLens.m'],extra=['-framework','CoreGraphics'])
test('menu-picture',['tests/MenuPictureTests.m','MenuPicture.m','MenuLens.m','tile_models.c','tile_model_v1.c','tile_model_v2.c','tile_model_v3.c','tile_model_v4.c'],[P],['-framework','CoreGraphics'])   # which tiles the picture may show for each Strix OS and tile version, and their names
# The dashboard's picture on the phone is drawn by the firmware's own files: the same bytes as the pictures of the firmware's host test, which are made first.
board_pictures=[run('board-lens-pictures',['python3','-I',FW/'tests/board_v2_host_test.py','--pictures',out/'board-pictures'])] if selected('board-lens') else []
test('board-lens',['tests/board_lens_test.c','../firmware/src/common-v1/tio_text.c'],[out/'board-pictures'],after=board_pictures)
test('board-edit',['tests/BoardEditTests.m','tests/board_list_drawn.c','BoardEdit.m','BoardRecord.c','../firmware/src/common-v1/tio_text.c'],[],['-Wall','-Wextra'])   # which blocks fit where (a list needs the height that the glasses draw), another grid for a page, pages across Main, Main's clocks: tables, then 20,000 random edits that must leave a layout the glasses take
# Every state of the Dashboard page has words and one button in both languages, and the names are the glasses' own; the font licenses in the app are the files beside the tables, and their page has every word.
test('board-words',['tests/BoardWordsTests.m','BoardWords.m','BoardEdit.m','BoardRecord.c','BoardLens.c','../firmware/src/common-v1/tio_text.c','TIOKitModel.m','BoardFontLicenses.c'],[FW/'src/font-v1/LICENSES'])
# The Dashboard pages with the real UIKit over the real draft store: rows and words in both languages, every edit, moving and deleting pages, questions about a draft that was replaced since, the picture, the largest text. The language stays in the process, because the test changes it and the preference suite is shared.
catalyst_test('board-page',['tests/BoardPageTests.m','BoardLensView.m','BoardWords.m','BoardEdit.m','BoardLink.m','BoardDraft.m','BoardRecord.c','BoardLens.c','../firmware/src/common-v1/tio_text.c','AppPresence.m','TIODesign.m','TIOKit.m','TIOKitModel.m','Localization.m','TIOLanguage.m','TIOTextLanguage.m'],extra=['-Wno-nullability-completeness','-DTIO_TEST_UI_LANGUAGE_ZH=1','-framework','NaturalLanguage'])
catalyst_test('title-fit',['tests/TitleFitTests.m','TIODesign.m'])   # no page title is cut: large titles and titles between bar buttons
test('tile-layout',['tests/TileLayoutTests.m','MenuLayout.m','menu_config.c','tile_models.c','tile_model_v1.c','tile_model_v2.c','tile_model_v3.c','tile_model_v4.c'],extra=['-DTIO_TILE_GLASSES=1',*LATER_CLOCK])
if selected('tile-layout'):
    run('tile-roundtrip',['python3','-I',P/'tests/tile_roundtrip.py',out/'tile-roundtrip'])
# All four phone models against the matching in-memory glasses.
test('tile-model',['tests/TileModelTests.m','MenuLayout.m','menu_config.c','tile_models.c','tile_model_v1.c','tile_model_v2.c','tile_model_v3.c','tile_model_v4.c'],extra=['-DTIO_TILE_GLASSES=1'])
test('apple-ai-core',['AppleAICoreTests.m','AppleAICore.m'])
catalyst_test('recording-transcribe',['tests/RecordingTranscribeTests.m','AppleAICore.m'],extra=['-DTIO_APPLE_AI=1','-Wno-incompatible-pointer-types','-framework','Speech','-framework','AVFoundation'])   # Transcribe on device with Apple's recogniser stubbed: silent pieces are empty text, a later failure keeps the finished pieces, Auto looks past silence for the language, a recording without speech says so
test('no-network-turn',['tests/NoNetworkTurnTests.m','NoNetworkTurn.m','NoNetworkTurnHost.m','Core.m'],extra=['-framework','Network','-DTIO_NO_NETWORK_TESTING=1'])
test('catalog',['ResearchCatalogTests.m','ResearchCatalog.m','FeatureList.m'],[],['-framework','AppKit','-DTIO_MAPKIT_ENABLED=1','-DTIO_IMAGE_RX_LAB=1','-DTIO_DISPLAY_PHONE=1','-DTIO_DISPLAY_FLASH=1'])
test('research-catalog-apple',['ResearchCatalogTests.m','ResearchCatalog.m','FeatureList.m','AppleAICore.m'],[],['-framework','AppKit','-DTIO_MAPKIT_ENABLED=1','-DTIO_IMAGE_RX_LAB=1','-DTIO_DISPLAY_PHONE=1','-DTIO_DISPLAY_FLASH=1','-DTIO_APPLE_AI=1'])
test('music-compatibility',['tests/MusicCompatibilityTests.m','MusicBridge.m','TIOGlassesFileTransport.m','music.c','tests/diagnostic_stub.m'])
test('music-clock',['tests/MusicClockTests.m'])
test('music-lead',['tests/MusicLeadTests.m','music.c'])   # the lyrics lead: the stored setting's bounds, and the line picked with a moved position against moved rows, by the glasses' own music.c
test('music-lead-player',['tests/MusicLeadPlayerTests.m','MusicPlayer.m','AppPresence.m'],extra=['-I',P/'tests/shims','-framework','Security','-framework','CoreGraphics','-framework','ImageIO'])   # ... in the player on a recording bridge: which packets have the lead, and what a change of it asks for
test('music-lead-packets',['tests/MusicLeadPacketTests.m','MusicBridge.m'])   # ... in the real bridge's packets: no lead, today's bytes; a change is one CLOCK and no OPEN; nothing to a closed page
test('music-navigation',['tests/MusicNavigationTests.m','GlassesBench.m','card.c','MusicPlayer.m','AppPresence.m','MusicBridge.m','NativeNavigationUI.m','NativeNavigation.m','TNVTransport.m','TIOGlassesFileTransport.m','nav_runtime.c','music.c','MusicHTTP.m','MusicLyrics.m','MusicCover.m','CoverLookup.m','tests/diagnostic_stub.m'],extra=['-I',P/'tests/shims','-DNSHomeDirectory=TIOTestHome','-framework','Security','-framework','CoreGraphics','-framework','ImageIO'])
test('music-glasses-source',['tests/MusicGlassesSourceTests.m','MusicPlayer.m','AppPresence.m','MusicBridge.m','NativeNavigationUI.m','NativeNavigation.m','TNVTransport.m','TIOGlassesFileTransport.m','nav_runtime.c','music.c','MusicLyrics.m','MusicCover.m','CoverLookup.m','tests/diagnostic_stub.m'],extra=['-I',P/'tests/shims','-DNSHomeDirectory=TIOTestHome','-framework','Security','-framework','CoreGraphics','-framework','ImageIO'])   # music from any app: a duration sent after the title asks lrclib again with it; clock updates ask nothing
# Album covers for songs from the glasses: the iTunes Search lookup's match rule, storefronts, request shape, caches and
# back-off on fixtures and a fake transport (no network); then the player's use of it and the bridge's one late cover per generation.
test('music-cover-lookup',['tests/CoverLookupTests.m','CoverLookup.m'],[P/'tests/fixtures/itunes'])
test('music-glasses-cover',['tests/MusicGlassesCoverTests.m','MusicPlayer.m','AppPresence.m','MusicBridge.m','NativeNavigationUI.m','NativeNavigation.m','TNVTransport.m','TIOGlassesFileTransport.m','nav_runtime.c','music.c','MusicLyrics.m','MusicCover.m','CoverLookup.m','tests/diagnostic_stub.m'],extra=['-I',P/'tests/shims','-DNSHomeDirectory=TIOTestHome','-framework','Security','-framework','CoreGraphics','-framework','ImageIO'])
# TMG25 controls on the Music page: a glasses song's buttons through the real MusicPlayer.m on a faked remote link.
test('music-glasses-controls',['tests/MusicGlassesControlsTests.m','MusicPlayer.m','AppPresence.m','MediaRemote.m','media_codec.c','MusicBridge.m','NativeNavigationUI.m','NativeNavigation.m','TNVTransport.m','TIOGlassesFileTransport.m','nav_runtime.c','music.c','MusicLyrics.m','MusicCover.m','CoverLookup.m','tests/diagnostic_stub.m'],extra=['-I',P/'tests/shims','-DNSHomeDirectory=TIOTestHome','-framework','Security','-framework','CoreGraphics','-framework','ImageIO'])
catalyst_test('music-controls-row',['tests/MusicControlsRowTests.m','MusicControlsRow.m'])   # the controls row with the real UIKit (Mac Catalyst): tags 0-2 press -1, 0, 1; updates keep the same buttons
catalyst_test('music-panel',['tests/MusicPanelTests.m','MusicUI.m','MusicControlsRow.m','TIODesign.m','TIOKit.m','TIOKitModel.m','Localization.m','TIOLanguage.m','TIOTextLanguage.m'])   # the Music page with the real UIKit: Now playing always first, the why-line on a page without a glasses song, the controls row built once
catalyst_test('music-lead-row',['tests/MusicLeadRowTests.m','MusicUI.m'])   # the Lyrics lead row on the Music page: one kept cell, 0 to 3000 ms by 250, not rebuilt under a finger, greyed while lyrics are off
catalyst_test('caption-observers',['tests/CaptionObserverTests.m','SubtitleHUD.m','SubtitleHUDCore.m','ProtocolContext.m','GlassesKnown.m','TIODesign.m','Localization.m','TIOLanguage.m','TIOTextLanguage.m'])   # the caption page's own code: what takes the lens ends our session, RayNeo's tutorial question doesn't, each send takes the connection in use
test('glasses-bench',['tests/GlassesBenchTests.m','GlassesBench.m','card.c'])
seen.add('shell-codec-phone')
if selected('shell-codec-phone'):
    # The glasses shell's codec table test (tests/shell_codec_test.c, the firmware's firmware/tests/shell_codec_test.c byte for byte) on
    # the phone's copies: it includes "shell-v1/shell_codec.h" and "dump-v1/dump_codec.h", so those two are laid out under out first.
    shell_inc=out/'shell-codec-phone-include'
    for folder,name in (('shell-v1','shell_codec.h'),('dump-v1','dump_codec.h')):
        (shell_inc/folder).mkdir(parents=True,exist_ok=True);shutil.copyfile(P/name,shell_inc/folder/name)
    with collect('shell-codec-phone'):ctest('shell-codec-phone',[P/'tests/shell_codec_test.c',P/'shell_codec.c',P/'dump_codec.c'],shell_inc)   # TSQ1/TSR1 records, carrier and envelope, the dump's CRC, every result code, the path assembler in and out of order, every path rule of SPEC-A 5, compiled from ios-addon/
else:skip('shell-codec-phone',unselected('shell-codec-phone'))
seen.add('heading-codec')
if selected('heading-codec'):
    with collect('heading-codec'):ctest('heading-codec',[P/'tests/heading_codec_test.c',P/'heading_codec.c'],P)   # stock's heading channel: the bytes of START and STOP, answers that are short, long, of another type or session, or hold a NaN, each field of DIAGNOSTICS, SENSOR_SNAPSHOT and LOG, and what the wire log may keep in full
else:skip('heading-codec',unselected('heading-codec'))
seen.add('bench-layout')
if selected('bench-layout'):
    with collect('bench-layout'):ctest('bench-layout',[P/'tests/GlassesBenchLayout_test.c'],FW/'src')   # the bench lyric fixtures under the firmware's own wrapping
else:skip('bench-layout',unselected('bench-layout'))
test('music-lyrics',['MusicHTTP.m','MusicLyrics.m','tests/MusicLyricsTests.m'],[P/'tests/fixtures/lrclib'])
test('music-cover',['MusicCover.m','tests/MusicCoverTests.m'],[],['-framework','CoreGraphics','-framework','ImageIO'])
test('language-flag',['tests/LanguageFlagTests.m','LanguageFlag.m','lang_flag.c','AppPresence.m'])
# TMG24 music from any app: the TMN1 feed (join of one generation, interleaved generations, a lost page and its 2 s query, a
# character split across pages, state records with a negative rate and elapsed as of arrival, the envelope) on sets made by the
# glasses' own uplink scheduler, and the TMS:/TMR: switch link (request and reply matching, 3 s timeout; a query only, never a SET).
test('media',['tests/MediaTests.m','MediaFeed.m','MediaSwitch.m','media_codec.c','../firmware/src/media-v1/media_uplink.c','../firmware/src/media-v1/media_parse.c'],extra=['-I',FW/'src/media-v1'])
test('media-caps-gate',['tests/MediaCapsGateTests.m','MediaRuntime.m','MediaSwitch.m','MediaRemote.m','MediaFeed.m','media_codec.c'],argv=[P/'MusicUI.m',P],extra=['-I',P/'tests/shims','-Wno-nullability-completeness','-framework','CoreGraphics'])   # TMG23 caps: no TMS: request; no any-app switch in any build; no SET anywhere outside the shared codec
test('media-latch',['tests/MediaLatchTests.m','MediaRuntime.m','MediaSwitch.m','MediaRemote.m','MediaFeed.m','media_codec.c'],extra=['-I',P/'tests/shims','-Wno-nullability-completeness','-framework','CoreGraphics'])   # bit 15 latched per peer and link: a stale sample keeps the song; drop, device change, another peer, a status without it clear it
test('media-background',['tests/MediaBackgroundTests.m','MediaRuntime.m','MediaSwitch.m','MediaRemote.m','MediaFeed.m','media_codec.c','MusicPlayer.m','../firmware/src/media-v1/media_uplink.c','../firmware/src/media-v1/media_parse.c'],extra=['-I',P/'tests/shims','-I',FW/'src/media-v1','-Wno-nullability-completeness','-framework','Security','-framework','CoreGraphics','-framework','ImageIO'])   # iOS started the app in the background: every order of the song's records, RayNeo's first message, its notice and the link event; the one question for a missing set, three times at most
# TMG25 controls: the op 3 client on a fake transport (probe, support per link, one command out, a new request id each, every
# result code, NO_ANSWER then LATE, the phone's own time, no retry), the firmware's golden op 3 records, and the runtime's probe
# per link after the latch.
test('media-remote',['tests/MediaRemoteTests.m','MediaRuntime.m','MediaSwitch.m','MediaRemote.m','MediaFeed.m','media_codec.c'],extra=['-I',P/'tests/shims','-I',FW/'tests','-Wno-nullability-completeness','-framework','CoreGraphics'])
test('music-bridge-busy',['tests/MusicBridgeBusyTests.m','MusicBridge.m','TIOGlassesFileTransport.m','music.c','tests/diagnostic_stub.m'],extra=['-I',P/'tests/shims','-DNSHomeDirectory=TIOTestHome'])   # an OPEN refused BUSY right after our own CLOSE is retried (0.5 s, 3 times, 2 s window); a reopen survives an in-flight CLOSE
# The focus timer's answers: the reader and the bridge on messages made by the glasses' own emit() and business number.
if selected('focus-reply'):
    _lines=[l for f in ('stock_layout.h','focus-v1/focus_service.c') for l in (FW/'src'/f).read_text().split('\n') if l.startswith(('#define TIO_STOCK_RNLINK_BUSINESS ','static void emit(TFControl *c,'))]
    if len(_lines)!=2:raise SystemExit('focus-reply: the firmware has no single emit() line and business number')
    (out/'focus_emit.inc').write_text('\n'.join(_lines)+'\n')
test('focus-reply',['tests/FocusBridgeTests.m','FocusBridge.m','TIOGlassesFileTransport.m','focus.c','tests/diagnostic_stub.m'],extra=['-I',out,'-DNSHomeDirectory=TIOTestHome'])
catalyst_test('hub-over-host',['tests/HubOverHostTests.m','ResearchUI.m','FocusBridge.m','TIOGlassesFileTransport.m','focus.c','TIODesign.m','TIOKit.m','TIOKitModel.m','TIOConfirm.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m','tests/diagnostic_stub.m'],extra=['-framework','NaturalLanguage'])   # how the hub is presented: RayNeo's view must stay in its window, or a return from another app closes our pages
catalyst_test('focus-timer-page',['tests/FocusTimerPageTests.m','TIODesign.m','TIOKit.m','TIOKitModel.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-framework','NaturalLanguage'])   # a length chosen for the glasses' timer is the phone timer's too
test('media-feed-log',['tests/MediaFeedLogTests.m','MediaRuntime.m','MediaSwitch.m','MediaRemote.m','MediaFeed.m','media_codec.c'],extra=['-I',P/'tests/shims','-Wno-nullability-completeness','-framework','CoreGraphics','-DTIO_WIRE_LOG=1'])   # wire-log builds: the feed counters, the latch reason and the TMS: note, numbers only
seen.add('flash-dump-tool')
if selected('flash-dump-tool'):run('flash-dump-tool',['python3','-I',P.parent/'tools/flash-dump/tests.py'])   # the recovery backup check on images made there: complete, incomplete, absent, read error
# The phone's sources under the developer SDK's own drivers (dashboard-service/tests/native): what the SDK packs, the phone's package
# reader takes byte for byte, and the API's snapshots pass the dashboard backend's checks. The SDK's workflow runs on Linux and skips both.
seen.add('sdk-phone')
if selected('sdk-phone'):
    SDK=P.parent/'dashboard-service'
    def sdk_phone():
        run('sdk-phone',['python3','-I','-B','-m','pytest','-q','-p','no:cacheprovider','-c',SDK/'pyproject.toml','-o','pythonpath=.','--basetemp',out/'sdk-phone',SDK/'tests/test_app_phone.py',SDK/'tests/test_phone_backend.py'])
        if not re.search(r'(?m)^2 passed\b(?!.*skipped)',(out/'sdk-phone.log').read_text()):raise RuntimeError('sdk-phone: not both tests ran; log '+str(out/'sdk-phone.log'))
    job('sdk-phone',sdk_phone)
seen.add('media-wirelog-tool')
if selected('media-wirelog-tool'):run('media-wirelog-tool',['python3','-I',P.parent/'tools/media-wirelog/tests.py'])   # the offline decoder for music records in wire-log captures, on fixtures from the codec's encoder
seen.add('media-caps')
if selected('media-caps'):
    # TMG24's status (build TMG6, caps TD_CAPS_TMG24) is taken by this tree's decoder.
    with collect('media-caps'):ctest('media-caps-this',[P/'tests/media_caps_test.c',P/'diagnostics.c'],P)
else:skip('media-caps',unselected('media-caps'))
seen.add('backup-caps')
if selected('backup-caps'):
    # The backup status word (caps bit 17): this tree's decoder takes a bit-17 status, with and without the word.
    with collect('backup-caps'):ctest('backup-caps-this',[P/'tests/backup_caps_test.c',P/'diagnostics.c'],P)
else:skip('backup-caps',unselected('backup-caps'))
seen.add('backup-repeat')
if selected('backup-repeat'):
    with collect('backup-repeat'):ctest('backup-repeat',[P/'tests/backup_repeat_test.c',P/'backup_word.c',P/'diagnostics.c'],P)   # Glasses runtime asks again when the glasses ran out of time (n = present + missing, eight questions at most)
else:skip('backup-repeat',unselected('backup-repeat'))
test('backup-refresh',['tests/BackupRefreshTests.m','TDPhoneRun.m','TDPhoneStore.m','TDPhoneReply.m','command.c','diagnostics.c','backup_word.c','wear_word.c','knob_calibration.c'],[P])   # the refresh state of the recovery backup: session, the copy line
test('firmware-names',['tests/FirmwareNamesTests.m','FirmwareNames.m'])   # the name of the running firmware by its build code
test('runtime-status',['tests/TDRuntimeTests.m','TDPhoneRun.m','TDPhoneStore.m','TDPhoneReply.m','command.c','diagnostics.c','backup_word.c','wear_word.c','knob_calibration.c'])
# Without its feature nothing of ours may go to the glasses by itself. Each test runs twice: features off must give 0 calls (no
# reader called), features on and nothing asked first all the calls (readers), so a test that cannot fail shows up.
# senders: the one switch, TIOProtocolPlugin, for every kind of message. reactions: the real music code answering the glasses.
# hook: the real connection hook and router, who reads what, and that the stock app's own traffic is never changed.
# runtime: the real Glasses runtime page: nothing on opening, one status question per tap, no other command.
# gate, known, closing: features on, but glasses that no tapped question has made known get nothing (ProtocolContext.h); what opens and closes that.
test('features-off-senders',['tests/FeaturesOffSendersTests.m','ProtocolContext.m','GlassesKnown.m'],runs=[['off'],['on'],['gate']])
catalyst_test('senders-keep-nothing',['tests/SendersKeepNothingTests.m','ProtocolContext.m','GlassesKnown.m','A2UIProbe.m','A2UIProtocol.m','GlassesLogProbe.m','GlassesLogGate.m','GlassesLogContract.m','CrashRecord.m','SyslogPullUI.m','SyslogPull.m','TIODesign.m','TIOKit.m','TIOKitModel.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-framework','NaturalLanguage'],runs=[['off'],['on'],['gate']])   # A2UI, crash record and sensor log ask for the connection at each send
_music_start=re.findall(r'(?m)^ *(if\(TIOFeatureOn\(TIOFeature_music\)\)TIOMedia(SetPlayer|Start)\(.*\);)$',(P/'Addon.m').read_text())   # the test starts music with the two lines the app has
if [call for _,call in _music_start]!=['SetPlayer','Start']:raise SystemExit('features-off-reactions: Addon.m must set the music player on one line and start music on a later one')
(out/'music_start.inc').write_text(''.join(line+'\n' for line,_ in _music_start))
catalyst_test('features-off-reactions',['tests/FeaturesOffReactionsTests.m','ProtocolContext.m','GlassesKnown.m','MediaRuntime.m','MediaRemote.m','MediaSwitch.m','MediaFeed.m','media_codec.c','MusicPlayer.m','MusicBridge.m','music.c','MusicLyrics.m','MusicCover.m','CoverLookup.m','TIOGlassesFileTransport.m','TDPhoneBridge.m','TDPhoneRun.m','TDPhoneStore.m','TDPhoneReply.m','command.c','diagnostics.c','backup_word.c','wear_word.c','knob_calibration.c','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-I',out,'-framework','Security','-framework','CoreGraphics','-framework','ImageIO','-framework','NaturalLanguage'],runs=[['off'],['on'],['gate'],['known'],['songs']])
catalyst_test('features-off-starters',['tests/FeaturesOffStartersTests.m','LanguageFlagRuntime.m','LanguageFlag.m','lang_flag.c','GlassesLockUI.m','GlassesLock.m','lock_codec.c','BatteryInfoUI.m','BatteryInfo.m','BatteryLog.m','battery_codec.c','AppPresence.m','TIOScreenHold.m','ProtocolContext.m','GlassesKnown.m','TIODesign.m','TIOKit.m','TIOKitModel.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-framework','NaturalLanguage'],runs=[['off'],['on'],['gate'],['drops'],['pin']])   # language, stay unlocked, charge limit and battery levels, with stored settings and nobody tapping
catalyst_test('sections-gone',['tests/SectionsGoneTests.m','BatteryInfoUI.m','BatteryInfo.m','BatteryLog.m','battery_codec.c','GlassesLockUI.m','GlassesLock.m','lock_codec.c','AppPresence.m','TIOScreenHold.m','RemindersUI.m','RemindersPage.m','RemindersModel.m','TodoCodec.m','TodoProtocol.m','GlassesTestBenchUI.m','GlassesBench.m','card.c','TIODesign.m','TIOKit.m','TIOKitModel.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-DTIO_UI_PREVIEW=1','-framework','CoreGraphics','-framework','NaturalLanguage'])   # pages that lose sections while they open or are shown, as when the glasses disconnect
catalyst_test('features-off-hook',['tests/FeaturesOffHookTests.m','GlassesChannelHook.m','DisplayPhoneUI.m','ProtocolContext.m','GlassesKnown.m','GlassesLogContract.m','A2UIProtocol.m','DownloadOnlySafety.m','TIODesign.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-DTIO_DISPLAY_PHONE=1','-DTIO_IMAGE_RX_LAB=1','-DTIO_NATIVE_NAV=1','-DTIO_DISPLAY_FLASH=1','-framework','NaturalLanguage'],runs=[['off'],['on'],['gate']]+[['closing',what] for what in ('nothing','focus','navigation','music','app')],load_file=True)
catalyst_test('features-off-runtime',['tests/FeaturesOffRuntimeTests.m','TDPhoneUI.m','FirmwareNames.m','TDPhoneBridge.m','TDPhoneRun.m','TDPhoneStore.m','TDPhoneReply.m','TIOGlassesFileTransport.m','ProtocolContext.m','GlassesKnown.m','OTAWizardLook.m','OTAWizardModel.m','command.c','diagnostics.c','backup_word.c','wear_word.c','knob_calibration.c','TIODesign.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-framework','NaturalLanguage'],runs=[['off'],['on'],['gate'],['look']])
# installer: one installer reading from the tap to the answer, the real hook and router and the real reading together; features off only.
catalyst_test('features-off-installer',['tests/FeaturesOffInstallerTests.m','GlassesChannelHook.m','DisplayPhoneUI.m','ProtocolContext.m','GlassesKnown.m','DownloadOnlySafety.m','InstallerCheck.m','InstallerMark.m','FlashDump.m','FlashDumpUI.m','GlassesLogContract.m','A2UIProtocol.m','dump_codec.c','TDPhoneUI.m','FirmwareNames.m','TDPhoneBridge.m','TDPhoneRun.m','TDPhoneStore.m','TDPhoneReply.m','TIOGlassesFileTransport.m','command.c','diagnostics.c','backup_word.c','wear_word.c','knob_calibration.c','AppPresence.m','TIOScreenHold.m','TIOKit.m','TIOKitModel.m','TIODesign.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-DTIO_DISPLAY_PHONE=1','-DTIO_IMAGE_RX_LAB=1','-DTIO_NATIVE_NAV=1','-DTIO_DISPLAY_FLASH=1','-framework','NaturalLanguage'],load_file=True)
# native_status_host_test.py runs once, as tmg4-native-status.
test('voice-tts',['VoiceTTSTests.m','VoiceTTSText.m'])
test('assistant-audio',['tests/AssistantAudioTests.m','AssistantAudioCore.c'])
catalyst_test('assistant-audio-session',['tests/AssistantAudioSessionTests.m','AssistantAudio.m','AssistantAudioCore.c','VoiceTTS.m','VoiceTTSText.m'],extra=['-framework','AVFAudio','-framework','CallKit','-DTIO_WIRE_LOG=1'])   # a setup that iOS refuses is put back, on a stand-in session
test('hermes-turn',['tests/HermesTurnTests.m','HermesTurn.c'])
test('hermes-wire',['tests/HermesWireTests.m','HermesWire.m'])
test('hermes-client',['tests/HermesClientTests.m','HermesClient.m','HermesWire.m','HermesTurn.c'])
# The assistant is the first part of Addon.m. It is cut out here, so the test runs the lines the app has, without the pages after them.
_addon=(P/'Addon.m').read_text();_addon_end='// The Answer with choice that Test replies replaced'
if _addon.count(_addon_end)!=1:raise SystemExit('hermes-assistant: Addon.m must have this comment once: '+_addon_end)
(out/'addon-assistant.inc').write_text(_addon[:_addon.index(_addon_end)])
catalyst_test('hermes-assistant',['tests/HermesAssistantTests.m','HermesClient.m','HermesWire.m','HermesTurn.c','Core.m','WebSearch.m','TodoProtocol.m','BrightnessCodec.m','FeatureList.m','ResearchCatalog.m',
    'AppleAICore.m','NoNetworkTurn.m','NoNetworkTurnHost.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],
    extra=['-I',out,'-framework','Network','-framework','NaturalLanguage','-framework','Security','-DTIO_UI_PREVIEW=1','-DTIO_APPLE_AI=1','-DTIO_TEST_UI_LANGUAGE_ZH=1'])   # the last one: a language of its own, not the one in the settings that all tests share
# The floating button's title: the function that places it, cut out of Addon.m the same way.
_entry_ends=('static BOOL SyncEntry(','// YES once the host window exists and the entry is in place.')
if any(_addon.count(end)!=1 for end in _entry_ends):raise SystemExit('entry-language: Addon.m must have each of these once: '+str(_entry_ends))
(out/'addon-entry.inc').write_text(_addon[_addon.index(_entry_ends[0]):_addon.index(_entry_ends[1])])
catalyst_test('entry-language',['tests/EntryLanguageTests.m','EntryButton.m','TIODesign.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-I',out,'-framework','NaturalLanguage','-DTIO_TEST_UI_LANGUAGE_ZH=1'])
catalyst_test('hermes-page',['tests/HermesPageTests.m','HermesUI.m','HermesClient.m','HermesWire.m','HermesTurn.c','TIODesign.m','TIOKit.m','TIOKitModel.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-framework','NaturalLanguage'])
with tempfile.TemporaryDirectory(prefix='turbo-navs3-test-') as tmp:
    root=Path(tmp)
    for name,archive in [('stock',release_stock),('candidate',args.firmware),('stock-package',stock_package)]:
        target=root/name;target.mkdir()
        with zipfile.ZipFile(archive) as z:
            for member in z.namelist():
                assert Path(member).name==member
                (target/member).write_bytes(z.read(member))
    mark=len(jobs)   # every job planned in this block reads tmp, so the block waits for them before tmp goes
    # Both packages, each with its own target and versions (tests/Tmg1722ArchiveTests.m).
    test('archive',['tests/Tmg1722ArchiveTests.m','ExperimentalOTA.m'],[args.firmware,stock_package,root/'candidate',root/'stock-package',release_stock],['-lz',*package_define])
    test('directory',['ExperimentalOTADirectoryTests.m','ExperimentalOTA.m'],[root/'candidate',root/'stock'],['-lz'])
    gate=['ExperimentalOTA.m','ExperimentalOTAFlash.m','ExperimentalOTAGuard.m']
    # The gate's per-package checks for the TMG build and stock 1.0.7.22 on the 1.0.37 host (tests/Tmg1722FlashTests.m).
    test('flash',['tests/Tmg1722FlashTests.m',*gate,'ExperimentalOTAFeed.m'],[args.firmware,root/'candidate',root/'stock-package'],['-lz',*package_define])
    # The feed (tests/Tmg1722FeedTests.m): the TMG build offered only to glasses on 1.0.7.22, and the stock package.
    feed_test,feed_argv='tests/Tmg1722FeedTests.m',[args.firmware,stock_package]
    test('feed',[feed_test,*gate,'ExperimentalOTAFeed.m'],feed_argv,['-lz','-DTIO_OTA_FEED_ARMING_ENABLED=1',*package_define])
    # The same feed test in a wire-log build: every update check and our reply reach the recorder by route, field names and sizes.
    test('feed-wirelog',[feed_test,*gate,'ExperimentalOTAFeed.m','WireLog.m','lock_codec.c','heading_codec.c','DownloadOnlySafety.m'],feed_argv,['-lz','-fmodules','-DTIO_OTA_FEED_ARMING_ENABLED=1','-DTIO_WIRE_LOG=1',*package_define])
    # The note about RayNeo's download folder, through the real recorder.
    test('folder-note-wirelog',['tests/FolderNoteLogTests.m','OTAWizardModel.m',*gate,'ExperimentalOTAFeed.m','WireLog.m','lock_codec.c','heading_codec.c','DownloadOnlySafety.m'],[],['-lz','-fmodules','-DTIO_WIRE_LOG=1'])
    # The self-test's own code is static, so this test takes in the feed's source.
    test('feed-health',['tests/OTAFeedHealthTests.m',*gate],[],['-lz'])
    test('feed-restart',['tests/OTAFeedRestartTests.m',*gate,'ExperimentalOTAFeed.m'],[],['-lz'])
    test('wizard',['OTAWizardModelTests.m','OTAWizardModel.m',*gate,'ExperimentalOTAFeed.m'],[],['-lz'])
    def adapted_policy(name,file,substitutions):
        # Execute the unchanged phone policy on macOS. Only platform imports
        # and OS-owned providers are substituted; policy/body bytes are kept.
        source=(P/file).read_text()
        for old,new in substitutions.items():
            assert old in source, 'wizard platform seam changed: '+old
            source=source.replace(old,new)
        adapted=out/name
        adapted.write_text('#import "tests/TMG4WizardHost.h"\n'+source)
        return adapted
    # The wizard and the recorded sequence run on the full 1.0.37 host (tests/FullHostFixture.h) with stock 1.0.7.22 going
    # onto glasses on 1.0.6.11, as a release's second package does. Those pins, with that one package, are for the tests only: the real
    # generator makes them (tests/stock1722_pins.py), and -include puts them in front of the tree's FirmwarePins.h.
    host_groups=('tmg4-wizard-1037','flash-sequence-1037','release-host','flash-gate-1722')
    pins_dir=out/'release-host-pins'
    # flash-packages replays the derived stock 1.0.7.22 sequence (pins_dir/stock1722/flash-sequence.json) too.
    if any(selected(g) for g in (*host_groups,'flash-packages')):
        stock1722=args.stock_1722 or (Path(os.environ['TURBO_INPUTS'])/'stock-fw-1.0.7.22/Strix-OS-1.0.7.22-original.zip' if os.environ.get('TURBO_INPUTS') else None)
        if stock1722 is None or not stock1722.is_file():raise SystemExit('stock 1.0.7.22 ZIP not found: pass --stock-1722 or set TURBO_INPUTS ('+', '.join(host_groups)+' need it)')
        shutil.rmtree(pins_dir,ignore_errors=True)
        subprocess.run(['python3','-I',str(P/'tests/stock1722_pins.py'),str(stock1722),str(pins_dir/'stock1722')],check=True,stdout=subprocess.DEVNULL)
        # This release's own pins with its host list emptied, left out, or not a list of names.
        tree_pins=(pins_from/'FirmwarePins.h').read_text()
        for name,line in (('empty','#define TIO_FW_HOSTS @[]'),('missing',''),('word','#define TIO_FW_HOSTS @"1037-full"'),('mixed','#define TIO_FW_HOSTS @[@"1037-full",@1]'),('near','#define TIO_FW_HOSTS @[@"1037",@"1037-full ",@"ios1037"]')):
            changed,found=re.subn('(?m)^#define TIO_FW_HOSTS .*$',lambda m:line,tree_pins)
            if not found:raise RuntimeError('FirmwarePins.h has no TIO_FW_HOSTS')
            (pins_dir/name).mkdir(parents=True);(pins_dir/name/'FirmwarePins.h').write_text(changed)
        # The 1.0.7.22 files, and a folder of the same names with one byte changed, for the wizard's folder check.
        for target in (root/'stock1722',root/'host-1037/stock'):
            with zipfile.ZipFile(stock1722) as z:z.extractall(target)
        with open(root/'host-1037/stock/nuttx_ap.bin','r+b') as f:f.seek(50);byte=f.read(1)[0]^1;f.seek(50);f.write(bytes([byte]))
    stock1722_pins=('-include',pins_dir/'stock1722/FirmwarePins.h')
    # The TMG build at the guard and gate is covered by flash-packages, flash, feed and archive (tests/Tmg1722*Tests.m), and in the wizard by the
    # tmg4-wizard-1037-tmg27 run below.
    flash_seams={
        '#include <TargetConditionals.h>':'#include <TargetConditionals.h>\n#undef TARGET_OS_IPHONE\n#define TARGET_OS_IPHONE 1',
        '#import "DisplayPhoneUI.h"':'BOOL TDPPhonePauseForOTA(void);',
        'NSHomeDirectory()':'TMG4Home()',
        'clock_gettime_nsec_np(CLOCK_MONOTONIC)/1e9':'TMG4Now()',
        'NSBundle.mainBundle.infoDictionary':'TMG4HostInfo()',
        'NSUserDefaults.standardUserDefaults.dictionaryRepresentation':'TMG4Prefs()'}
    # The installer reading before stock 1.0.7.22 goes onto glasses on 1.0.6.11, with the clock as the only seam; then inside the wizard.
    installer_check=adapted_policy('installer-check.m','InstallerCheck.m',{'clock_gettime_nsec_np(CLOCK_MONOTONIC)/1e9':'TMG4Now()'})
    test('installer-check',['tests/InstallerCheckTests.m',installer_check,'InstallerMark.m','FlashDump.m','GlassesLogContract.m','A2UIProtocol.m','dump_codec.c'])
    for group in ('tmg4-wizard-1037',):
        seen.add(group)
        if selected(group):
            # The full host (tests/FullHostFixture.h): the main image seam as in the guard groups.
            adapted=adapted_policy(group+'-policy.m','ExperimentalOTAFlash.m',{**flash_seams,'TIOHostMainImage()':'TMG4MainImage()'})
            with collect(group):
                built_wizard=run(group+'-build',flags+[P/'tests/TMG4WizardTests.m',P/'OTAWizardModel.m',P/'ExperimentalOTA.m',P/'ExperimentalOTAGuard.m',adapted,installer_check,P/'InstallerMark.m',P/'FlashDump.m',P/'GlassesLogContract.m',P/'A2UIProtocol.m',P/'dump_codec.c','-lz','-DTIO_DISPLAY_FLASH=1','-DTIO_OTA_FLASH_ENABLED=1',*stock1722_pins,'-o',out/group])
                then(built_wizard,group+'-1.0.6.11',[out/group,root/'stock1722',root/'host-1037','Strix OS 1.0.6.11'])
                # C41's own first package on the same host: TMG27 (root/'candidate') with the tree's C41 pins, for glasses that report
                # 1.0.7.22. tests/ReleasePolicy.h's TRP_C41_TMG27 branch: no installer reading, never "already runs", the grant bound to
                # its connection. The folder collision is RayNeo's own stock 1.0.7.22 download, unchanged, in the same folder name.
                tmg_root=root/'host-1037-tmg27'
                if not (tmg_root/'stock').is_dir():shutil.copytree(root/'stock1722',tmg_root/'stock')
                built_tmg=run(group+'-tmg27-build',flags+[P/'tests/TMG4WizardTests.m',P/'OTAWizardModel.m',P/'ExperimentalOTA.m',P/'ExperimentalOTAGuard.m',adapted,installer_check,P/'InstallerMark.m',P/'FlashDump.m',P/'GlassesLogContract.m',P/'A2UIProtocol.m',P/'dump_codec.c','-lz','-DTIO_DISPLAY_FLASH=1','-DTIO_OTA_FLASH_ENABLED=1','-DTRP_C41_TMG27=1','-o',out/(group+'-tmg27')])
                def tmg_pass(log,name=group+'-tmg27'):
                    if 'PASS real OTA wizard/gate' not in log:raise RuntimeError(name+' did not report PASS')
                then(built_tmg,group+'-tmg27-1.0.7.22',[out/(group+'-tmg27'),root/'candidate',tmg_root,'Strix OS 1.0.7.22'],tmg_pass)
        else:skip(group,unselected(group))
    # Whose call it is, through the real hook, gate and wire log, without features and with them.
    if selected('features-off-origin'):
        origin_policy=adapted_policy('features-off-origin-policy.m','ExperimentalOTAFlash.m',{**flash_seams,'TIOHostMainImage()':'TMG4MainImage()'})
        catalyst_test('features-off-origin',['tests/FeaturesOffOriginTests.m','GlassesChannelHook.m','GlassesVersion.m','ProtocolContext.m','GlassesKnown.m','WireLog.m','lock_codec.c','heading_codec.c','WireLogUI.m','OwnWindow.m','EntryButton.m','GlassesLogContract.m','A2UIProtocol.m','DownloadOnlySafety.m','ExperimentalOTA.m','ExperimentalOTAGuard.m',origin_policy,'TIODesign.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=[*release_define,'-DTIO_WIRE_LOG=1','-lz','-framework','NaturalLanguage'],runs=[['off'],['on']],library='tests/StockReply.m',load_file=True)
    else:skip('features-off-origin',unselected('features-off-origin'))
    # Authorize asks every page of ours whether it is idle and makes none whose feature is off: the real gate, the real
    # TDPPhonePauseForOTA (its text from DisplayPhoneUI.m, which needs UIKit as a whole), music player, focus bridge and app bridge.
    if selected('features-off-authorize'):
        authorize_policy=adapted_policy('features-off-authorize-policy.m','ExperimentalOTAFlash.m',{**flash_seams,'TIOHostMainImage()':'TMG4MainImage()'})
        pause=re.findall(r'(?ms)^BOOL TDPPhonePauseForOTA\(void\)\{\n.*?^\}\n',(P/'DisplayPhoneUI.m').read_text())
        if len(pause)!=1:raise RuntimeError('DisplayPhoneUI.m: TDPPhonePauseForOTA not found once')
        (out/'pause_for_ota.inc').write_text(pause[0])
        test('features-off-authorize',['tests/FeaturesOffAuthorizeTests.m',authorize_policy,'ExperimentalOTA.m','ExperimentalOTAGuard.m','AppBridge.m','AppTransport.m','AppPackage.m','app.c','FocusBridge.m','focus.c','MusicPlayer.m','AppPresence.m','MusicBridge.m','music.c','TIOGlassesFileTransport.m','DisplayDiagnostics.m','display_carrier.c','display_client.c','display_runtime.c'],extra=['-I',P/'tests/shims','-I',out,'-DNSHomeDirectory=TIOTestHome','-DTIO_DISPLAY_PHONE=1','-DTIO_NATIVE_NAV=1','-DTIO_DISPLAY_FLASH=1','-DTIO_OTA_FLASH_ENABLED=1','-lz','-framework','Security','-framework','CoreGraphics','-framework','ImageIO'])
    else:skip('features-off-authorize',unselected('features-off-authorize'))
    # The flash sequence recorded on 2026-11-15 (tests/flash-sequence-1021.json) in the form tests/stock1722_pins.py makes for stock 1.0.7.22,
    # replayed through the same unchanged guard and gate on the full host with the slices cut from that ZIP: every frame allowed, stage 2,
    # 382 slices and 19,006,400 bytes; then each mutation in its own process (stages 2 and 3 last until the app restarts), each refused.
    for group in ('flash-sequence-1037',):
        host_files,sequence,totals=root/'stock1722',pins_dir/'stock1722/flash-sequence.json',(382,19006400)
        seen.add(group)
        if selected(group):
            adapted=adapted_policy(group+'-policy.m','ExperimentalOTAFlash.m',{**flash_seams,'TIOHostMainImage()':'TMG4MainImage()'})
            with collect(group,group+': PASS (replay, 11 mutations, and the hook protection in a flash and a non-flash build)'):
                built_sequence=run(group+'-build',flags+[P/'tests/FlashSequenceTests.m',P/'ExperimentalOTA.m',P/'ExperimentalOTAGuard.m',adapted,'-lz','-DTIO_DISPLAY_FLASH=1','-DTIO_OTA_FLASH_ENABLED=1',*stock1722_pins,'-o',out/group])
                for mode in ('replay','no-auth','mode','version','manifest','early-slice','flip','unpinned','past-end','device','expired','second-start'):
                    def sequence_check(log,mode=mode,group=group,totals=totals):
                        want='PASS flash sequence replay: ' if mode=='replay' else 'PASS flash sequence mutation '+mode+': refused'
                        if want not in log or (mode=='replay' and 'stage 2 reached, %d slices, %d bytes'%totals not in log):raise RuntimeError(group+'-'+mode+' did not report PASS')
                    then(built_sequence,group+'-'+mode,[out/group,host_files,root,sequence,mode],sequence_check)
                # The hook protection on its own refuses authorization: before the transport hook is ready, and in a
                # build without TIO_OTA_FLASH_ENABLED (same sources, that one define left out).
                built_noflash=run(group+'-noflash-build',flags+[P/'tests/FlashSequenceTests.m',P/'ExperimentalOTA.m',P/'ExperimentalOTAGuard.m',adapted,'-lz','-DTIO_DISPLAY_FLASH=1',*stock1722_pins,'-o',out/(group+'-noflash')])
                for binary,state,before in ((group,'on',built_sequence),(group+'-noflash','off',built_noflash)):
                    def unprotected_check(log,binary=binary,state=state):
                        if 'PASS flash sequence unprotected: authorization refused without the hook protection (flash build '+state+')' not in log:raise RuntimeError(binary+'-unprotected did not report PASS')
                    then(before,binary+'-unprotected',[out/binary,host_files,root,sequence,'unprotected'],unprotected_check)
        else:skip(group,unselected(group))
    # A copy of ExperimentalOTA.m whose package table comes from the test (TMG4TestPackages).
    def package_table(group):
        source=(P/'ExperimentalOTA.m').read_text()
        for old,new in {'static NSArray<NSDictionary *> *Packages(void){':'NSArray *TMG4TestPackages(NSArray *);\nstatic NSArray<NSDictionary *> *Packages(void){','packages=TIO_FW_PACKAGES;':'packages=TMG4TestPackages(TIO_FW_PACKAGES);'}.items():
            assert source.count(old)==1,'package table seam changed: '+old
            source=source.replace(old,new)
        table=out/(group+'-ota.m');table.write_text(source)
        return table
    # A release that lists 1.0.7.22 on glasses that run it, through the real gate and the page's model on the 1.0.37 host, with a
    # test-only package table over the files of stock 1.0.7.22: the version must be read on this connection, and what ends an authorization.
    seen.add('flash-gate-1722')
    if selected('flash-gate-1722'):
        adapted=adapted_policy('flash-gate-1722-policy.m','ExperimentalOTAFlash.m',{**flash_seams,'TIOHostMainImage()':'TMG4MainImage()'})
        with collect('flash-gate-1722'):
            built_gate=run('flash-gate-1722-build',flags+[P/'tests/FlashGate1722Tests.m',P/'OTAWizardModel.m',package_table('flash-gate-1722'),P/'ExperimentalOTAGuard.m',adapted,'-lz','-DTIO_DISPLAY_FLASH=1','-DTIO_OTA_FLASH_ENABLED=1',*stock1722_pins,'-o',out/'flash-gate-1722'])
            def gate_check(log):
                if 'PASS flash gate 1.0.7.22' not in log:raise RuntimeError('flash-gate-1722 did not report PASS')
            then(built_gate,'flash-gate-1722',[out/'flash-gate-1722',root/'stock1722',root],gate_check)
    else:skip('flash-gate-1722',unselected('flash-gate-1722'))
    for group in ('flash-packages',):
        seen.add(group)
        if selected(group):
            # Both packages of the release (tests/Tmg1722PackagesTests.m) through the same unchanged guard and gate, on the 1.0.37 host with the
            # release's own pins and both real ZIPs: the stock replay, cross refusals, sizes, selection changes, a fresh process. The stock replay is the recorded sequence in the form tests/stock1722_pins.py derives for stock 1.0.7.22
            # (pins_dir/stock1722/flash-sequence.json, made above); its totals are computed here from the stock ZIP in that recorded file order.
            # The real table already gives each package its own versions (the TMG build 1.0.7.22, stock 1.0.6.11 and 1.0.7.22): no test-only table.
            sequence=pins_dir/'stock1722/flash-sequence.json'
            fixture=json.loads(sequence.read_text());slice_bytes=fixture['sliceBytes']
            with zipfile.ZipFile(stock_package) as z:sizes={i.filename:i.file_size for i in z.infolist()}
            names=[s['name'] for s in fixture['steps'] if s.get('type')==7]
            stock_slices=sum((sizes[n]+slice_bytes-1)//slice_bytes for n in names);stock_bytes=sum(sizes[n] for n in names)
            say(group+': stock 1.0.7.22 slices in the recorded order: %d slices, %d bytes'%(stock_slices,stock_bytes))
            adapted=adapted_policy(group+'-policy.m','ExperimentalOTAFlash.m',{**flash_seams,'TIOHostMainImage()':'TMG4MainImage()'})
            with collect(group,group+': PASS ('+args.release+' on 1.0.37: stock 1.0.7.22 replay %d slices %d bytes, cross refusals, sizes, selection changes, capture-time index check, fresh process, version per package)'%(stock_slices,stock_bytes)):
                built_packages=run(group+'-build',flags+[P/'tests/Tmg1722PackagesTests.m',P/'ExperimentalOTA.m',P/'ExperimentalOTAGuard.m',adapted,'-lz',*package_define,'-DTIO_DISPLAY_FLASH=1','-DTIO_OTA_FLASH_ENABLED=1','-o',out/group])
                base=[root/'candidate',root/'stock-package',root,sequence]
                for mode in ('fresh','stock-replay','tmg-stock-manifest','tmg-stock-slice','stock-tmg-manifest','stock-tmg-slice','size','select-stage1','select-stage2','select-stage3','index','version'):
                    def packages_check(log,mode=mode,group=group):
                        if 'PASS flash packages '+mode not in log:raise RuntimeError(group+'-'+mode+' did not report PASS')
                        if mode=='stock-replay' and ' %d slices, %d bytes'%(stock_slices,stock_bytes) not in log:raise RuntimeError(group+'-stock-replay: slice totals differ')
                    then(built_packages,group+'-'+mode,[out/group,*base,mode]+([str(stock_slices),str(stock_bytes)] if mode=='stock-replay' else []),packages_check)
        else:skip(group,unselected(group))
    # Was the release made for the running host (tests/ReleaseHostTests.m)? This release on the 1.0.37 host, and with a
    # broken list of hosts.
    seen.add('release-host')
    if selected('release-host'):
        adapted=adapted_policy('release-host-policy.m','ExperimentalOTAFlash.m',{**flash_seams,'TIOHostMainImage()':'TMG4MainImage()'})
        own_files=[root/'candidate',root/'stock-package']
        cases=[('own',True)]+[(name,False) for name in ('empty','missing','word','mixed','near')]
        with collect('release-host'):
            for pins_name,allowed in cases:
                step='release-host-'+pins_name;want='allowed' if allowed else 'refused'
                extra=['-include',pins_dir/pins_name/'FirmwarePins.h'] if pins_name!='own' else []
                built_host=run(step+'-build',flags+extra+[P/'tests/ReleaseHostTests.m',P/'ExperimentalOTA.m',P/'ExperimentalOTAGuard.m',adapted,'-lz','-DTIO_DISPLAY_FLASH=1','-DTIO_OTA_FLASH_ENABLED=1','-o',out/step])
                def host_check(log,step=step,want=want):
                    if 'PASS release host: ' not in log or 'on the full 1.0.37 host: %s, '%want not in log:raise RuntimeError(step+' did not report '+want)
                then(built_host,step,[out/step,root,want,*own_files],host_check)
    else:skip('release-host',unselected('release-host'))
    # The guard groups: the same unchanged flash policy and feed with fake host info. The refusal
    # must not depend on build flags. Each test is built in every flag set below; every build must print
    # the same sweep, and that sweep must equal the group's pinned digest.
    # name: (defines, extra sources, flash build expected on the download-only host)
    phone_sources=[P/'DisplayPhoneTransport.m',P/'DisplayDiagnostics.m',P/'display_client.c',P/'display_carrier.c',P/'display_runtime.c']
    guard_configs={
        'full':(['-DTIO_DISPLAY_PHONE=1','-DTIO_DISPLAY_DIAGNOSTICS=1','-DTIO_DISPLAY_FLASH=1','-DTIO_OTA_FLASH_ENABLED=1'],phone_sources,True),
        'flash':(['-DTIO_DISPLAY_FLASH=1','-DTIO_OTA_FLASH_ENABLED=1'],[],True),
        'noflags':([],[],False),
        # Wire log on (tests/WireLogGuardHarness.h runs a fixed sample of the guard calls through the recorder): same digest required.
        'wire-full':(['-DTIO_DISPLAY_PHONE=1','-DTIO_DISPLAY_DIAGNOSTICS=1','-DTIO_DISPLAY_FLASH=1','-DTIO_OTA_FLASH_ENABLED=1','-DTIO_WIRE_LOG=1'],phone_sources+[P/'WireLog.m',P/'lock_codec.c',P/'heading_codec.c'],True),
    }
    # The pinned sweep digests. They hash only the allow/refuse verdicts (no host names): a change here is a change in
    # what the phone lets through, so a new digest needs a review of the verdicts that changed. In full-edge the duplicate-key
    # size queries follow NSJSONSerialization (first value kept). stock-teleprompter includes the cleaned
    # script copy, which passes on 1.0.37 only and only below Library/Application Support.
    GUARD_SWEEPS={
        'download-only':'3f0768f86139352f3eb36673f9eb043a745b8aec721b45a1236fd21ccf119956',
        'full-guard':'dcfa63fb841521a143e97f22585e91037e3469b6a74ce12f883ac1e6528bf29b',
        'full-edge':'1e2873f03455be22d574a839e9c7fe33a858a2fdeef57d85b11d1a24fd830335',
        'stock-teleprompter':'27ae17cd4eaf137602e9a5453528bf943a45e0d08e858a5f413a51f6fa560374',
    }
    # flash_on_for: per flag set, whether the flash path is compiled in on the tested host (default: the download-only host's).
    # host_name: the app version the log must name (None: the teleprompter test prints no host name).
    # feed_seams: more substitutions for the feed (ExperimentalOTAFeed.m) of this group only.
    def guard_group(name,argv,want,test_file='tests/DownloadOnlyGuardTests.m',extra_seams=None,flash_on_for=None,host_name='1.0.37',feed_seams=None):
        # Plans one job per flag set and a last job that compares the sweeps; call it inside collect(name).
        seams={**flash_seams,'TIOHostMainImage()':'TMG4MainImage()',**(extra_seams or {})}
        flash=adapted_policy(name+'-policy.m','ExperimentalOTAFlash.m',seams)
        feed=adapted_policy(name+'-feed.m','ExperimentalOTAFeed.m',{'TIOOTAHostProfile(bundle.infoDictionary)':'TIOOTAHostProfile(TMG4HostInfo())',
            'TIOHostFullImageMatches(TIOHostMainImage(),bundle.infoDictionary)':'TIOHostFullImageMatches(TMG4MainImage(),TMG4HostInfo())',**(feed_seams or {})})
        sweeps={}
        configs=[]
        for config,(defines,sources,flash_on) in guard_configs.items():
            for flag in ('TIO_OTA_FLASH_ENABLED','TIO_DISPLAY_FLASH','TIO_DISPLAY_PHONE'):
                present=any(d.startswith('-D'+flag+'=') for d in defines)
                if config=='full' and not present or config=='noflags' and present:raise RuntimeError('guard flag set '+config+': '+flag)
            binary=name+'-'+config
            def one(config=config,binary=binary,defines=defines,sources=sources,flash_on=flash_on):
                run(binary,[build(binary,flags+[P/test_file,P/'ExperimentalOTA.m',P/'ExperimentalOTAGuard.m',P/'DownloadOnlySafety.m',flash,feed,*sources,'-lz',*defines]),*argv])
                log=(out/(binary+'.log')).read_text()
                if 'PASS' not in log:raise RuntimeError(binary+' did not report PASS')
                sweeps[config]=re.search(r'sweep=([0-9a-f]{64})',log).group(1)
                if ('flash build on' in log)!=(flash_on if flash_on_for is None else flash_on_for[config]):raise RuntimeError(binary+': unexpected flash build state')
                if ('wirelog harness: ' in log)!=('-DTIO_WIRE_LOG=1' in defines):raise RuntimeError(binary+': wire log harness state does not match the build')
                if host_name and ' '+host_name+' ' not in log:raise RuntimeError(binary+': the log does not name the '+host_name+' host')
            configs.append(job(binary,one))
        def compare():
            if len(set(sweeps.values()))!=1:raise RuntimeError(name+': refusal differs between flag sets '+repr(sweeps))
            sweep=next(iter(sweeps.values()))
            if sweep!=want:raise RuntimeError(name+': sweep '+sweep[:16]+' differs from the pinned '+want[:16])
            say(name+': same refusal in flag sets '+', '.join(c for c in guard_configs if c in sweeps)+', equal to the pin (sweep '+sweep[:16]+')')
        return job(name+'-sweep',compare,after=configs)
    # The stock teleprompter sendFile allow-list, same unchanged policy and the same flag sets.
    # The test sets the OTA gate stage through this seam.
    seen.add('stock-teleprompter-1037')
    if selected('stock-teleprompter-1037'):
        stage_seam={'static NSUInteger GateStage(void){return ':'NSUInteger TMG4StageOverride(void);\nstatic NSUInteger GateStage(void){if(TMG4StageOverride()!=NSUIntegerMax)return TMG4StageOverride();return '}
        with collect('stock-teleprompter-1037'):guard_group('stock-teleprompter-1037',[],GUARD_SWEEPS['stock-teleprompter'],'tests/StockTeleprompterSendTests.m',stage_seam,host_name=None)
    else:skip('stock-teleprompter-1037',unselected('stock-teleprompter-1037'))
    # The full 1.0.37 host: every business-9 frame goes through the one flash gate in every
    # flag set, and at stage 0 its sweep is one pinned digest. With --app1037 the guard test
    # checks the real Runner too. The edge test covers profile marker near misses, raw-JSON size queries, frame, payload and
    # businessId shapes, and a record left by the retired arm step; known gaps print as XFAIL and abort as
    # XPASS once fixed. The authorized gate is run by tmg4-wizard-1037 and flash-sequence-1037.
    # The full-guard test also starts the feed as on the phone and checks that the stops refuse the download
    # window (TIOBeginExperimentalOTAPreparation): its feed gets the route file check, port 0 and the home folder as seams.
    preparation_seams={'TIOOTARouteFileMatches(file,profile)':'TMG4RouteFileMatches(file,profile)','startOnPort:18794':'startOnPort:0','NSHomeDirectory()':'TMG4Home()'}
    for profile,app in (('ios1037',args.app1037),):
        for name,test_file,real,want,feed_seams in ((profile+'-full-guard','tests/FullHostGuardTests.m',True,'full-guard',preparation_seams),(profile+'-full-edge','tests/FullHostEdgeTests.m',False,'full-edge',None)):
            seen.add(name)
            if selected(name):
                full_flash={config:'-DTIO_OTA_FLASH_ENABLED=1' in defines for config,(defines,_s,_f) in guard_configs.items()}
                with collect(name):guard_group(name,[app/'Runner',app/'Info.plist'] if real and app else [],GUARD_SWEEPS[want],test_file,None,full_flash,host_name='1.0.'+profile[5:],feed_seams=feed_seams)
            else:skip(name,unselected(name))
    # The stock host apps whose identity test.py pins, one row per stock app: the values package.mjs HOST_PROFILES,
    # patch-route.mjs ROUTE_PROFILES, HostCompatibility.h and host-compatibility.mjs hold, which the host groups below
    # compare against both the real app and those files. 'packager' says whether package.mjs has a row
    # of that name.
    HOST_APPS={
        'ios1037':{'version':'1.0.37','build':'557','uuid':'539482CD-EB3C-3A17-B4F2-620F527DF8A0',
            'pins':{'Runner':'c14b1c5e830009b65f8242da40b39eb99f8aaf067cd4abb1534d8dac562677b5',
                'Frameworks/App.framework/App':'cd750c209a96628bbc4cadf5cc8914dfc06c2c2568a450bb27eee68aadb2c0b7',
                'Frameworks/RayneoNet.framework/RayneoNet':'b73c7eb4edf45bb10378aa48ca3614b0000667a6cee1eb837147438ee5d4705f',
                'Frameworks/Flutter.framework/Flutter':'355b16dbfa62689dbba0cad3b6e3ebf3ef3fc3ec9ae190b06e131c5a88a366cd'},
            'routes':[(b'/xrlauncherapi/v1/signApi/gray/upgrade',52951584),(b'/xrlauncherhwapi/v1/signApi/gray/upgrade',43249952)],
            'routeOutput':'ddec9f063c621b56cbb36188f74dfe6b36cb763d42aa8ce03be3bcf13904986a','packager':True},
    }
    def host_identity_checks(profile,app):
        # The stock app against its HOST_APPS row, and the row against the packager's and the addon's copies.
        import plistlib
        host=HOST_APPS[profile];name=host['version']
        info=plistlib.loads((app/'Info.plist').read_bytes())
        assert (info.get('CFBundleIdentifier'),info.get('CFBundleShortVersionString'),str(info.get('CFBundleVersion')),info.get('CFBundleExecutable'))==('com.rayneo.venus.pub',host['version'],host['build'],'Runner'),name+' Info.plist identity'
        assert not [k for k in info if k.startswith('TIO')] and 'UISupportedDevices' not in info,'stock '+name+' Info.plist expected'
        package=(P/'package.mjs').read_text()
        assert ('  %s:Object.freeze({name:'%profile in package)==host['packager'],'package.mjs '+name+' row'
        for rel,want in host['pins'].items():
            got=hashlib.sha256((app/rel).read_bytes()).hexdigest()
            if got!=want:raise RuntimeError(name+' pin mismatch: '+rel)
            assert not host['packager'] or want in package,'package.mjs '+name+' pin missing: '+rel
        uuid=subprocess.run(['xcrun','dwarfdump','--uuid',app/'Runner'],capture_output=True,text=True,check=True).stdout.split()
        assert uuid[1]==host['uuid'] and uuid[2]=='(arm64)',name+' Runner UUID'
        image=(app/'Frameworks/App.framework/App').read_bytes()
        for route,offset in host['routes']:
            if image.count(route)!=1 or image.find(route)!=offset:raise RuntimeError(name+' route record moved: '+route.decode())
        header=(P/'HostCompatibility.h').read_text();compat=(P/'host-compatibility.mjs').read_text()
        assert '"%s"]&&[build isEqual:@"%s"])return @"%s"'%(host['version'],host['build'],host['uuid']) in header
        assert "version:'%s',build:'%s',uuid:'%s'"%(host['version'],host['build'],host['uuid'].replace('-','').lower()) in compat
    # The stock host app: its HOST_APPS pins, the Runner UUID, the route records at that host's offsets, and the download-only guard on the
    # real Runner: without our marker 1.0.37 refuses every flash frame.
    for profile,app in (('ios1037',args.app1037),):
        name=profile+'-host';seen.add(name)
        if selected(name) and app:
            with collect(name):
                job(name+'-pins',lambda profile=profile,app=app:host_identity_checks(profile,app))
                guard_group(name,[app/'Runner',app/'Info.plist'],GUARD_SWEEPS['download-only'],host_name=HOST_APPS[profile]['version'])
        else:skip(name,'needs --app'+profile[3:] if not app else unselected(name))
    wait([f for _,f in jobs[mark:]])

for name,files in [('camera-link',['CameraLink.m','CameraProfiles.c']),('camera-image',['CameraImage.m']),('camera-capture',['CameraCapture.m'])]:
    main={'camera-link':'CameraLinkTests.m','camera-image':'CameraImageTests.m','camera-capture':'CameraCaptureTests.m'}[name]
    test(name,['camera-v1/'+main,'camera-v1/camera.c',*['camera-v1/'+f for f in files]],[],['-framework','CoreGraphics','-framework','AVFoundation'])
catalyst_test('camera-save',['tests/CameraSaveTests.m','camera-v1/CameraUI.m','camera-v1/CameraLink.m','camera-v1/CameraImage.m','camera-v1/CameraCapture.m','camera-v1/CameraProfiles.c','camera-v1/camera.c','AppPresence.m','TIOScreenHold.m','ProtocolContext.m','GlassesKnown.m','TIODesign.m','TIOKit.m','TIOKitModel.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-framework','AVFoundation','-framework','Photos','-framework','CoreImage','-framework','ImageIO','-framework','QuartzCore','-framework','NaturalLanguage'])   # the camera page after a photo that Photos refused
# More phone groups.
test('ota-guard',['ExperimentalOTAGuardTests.m', 'ExperimentalOTAGuard.m'],argv=[],extra=['-fmodules'])
test('phone-ota-gate',['PhoneOTAGateTests.m', 'ExperimentalOTA.m', 'ExperimentalOTAFlash.m', 'ExperimentalOTAGuard.m', 'ExperimentalOTAFeed.m', 'DisplayPhoneTransport.m', 'DisplayDiagnostics.m', 'display_client.c', 'display_carrier.c', 'display_runtime.c'],argv=[],extra=['-fmodules', '-lz', '-DTIO_DISPLAY_PHONE=1', '-DTIO_DISPLAY_DIAGNOSTICS=1', '-DTIO_DISPLAY_FLASH=1', '-DTIO_OTA_FLASH_ENABLED=1', '-DTIO_OTA_FEED_ARMING_ENABLED=1'])
test('image-upload-transport',['ImageUploadTransportTests.m', 'ImageUploadTransport.m', 'ImageUpload.m', 'ExperimentalOTA.m', 'ExperimentalOTAFlash.m', 'ExperimentalOTAGuard.m', 'ExperimentalOTAFeed.m'],argv=[],extra=['-fmodules', '-lz', '-DTIO_IMAGE_RX_LAB=1', '-DTIO_IMAGE_RX_WIDE=1'])
# Each full host: patch-route.mjs on its stock App must give the pinned output, an input one byte different must be
# refused before anything is written, and OTAHost.h must accept the output only for that profile, at that host's offsets.
route_jobs={}
def ota_host(profile,app):
    host=HOST_APPS[profile];version=host['version'];name='ota-host-'+profile[3:]
    route_out=out/(name+'-route');stock_app=app/'Frameworks/App.framework/App'
    def route_patch():
        shutil.rmtree(route_out,ignore_errors=True)
        run(name+'-patch',['node',P/'patch-route.mjs',stock_app,route_out,profile])
        if hashlib.sha256((route_out/'App').read_bytes()).hexdigest()!=host['routeOutput']:raise RuntimeError(version+' route output does not match its pin')
        report=json.loads((route_out/'report.json').read_text())
        assert report['profile']==profile and report['host']==version and [c['offset'] for c in report['changes']]==[o for _,o in host['routes']] and report['deviceIO'] is False
        # One byte different (far from the two records): the input pin refuses it and no output folder appears.
        near=out/(name+'-near-App');data=bytearray(stock_app.read_bytes());data[4096]^=1;near.write_bytes(bytes(data))
        refused_out=out/(name+'-near-route');shutil.rmtree(refused_out,ignore_errors=True)
        r=subprocess.run(['node',str(P/'patch-route.mjs'),str(near),str(refused_out),profile],capture_output=True,text=True)
        (out/(name+'-near.log')).write_text(r.stdout+r.stderr)
        if r.returncode==0 or 'Wrong host image: requires pinned '+version+'/'+host['build'] not in r.stderr or refused_out.exists():raise RuntimeError('patch-route.mjs '+profile+' accepted an input one byte off the pin')
        near.unlink()
    route_jobs[profile]=job(name+'-patch',route_patch)
    argv,after=[stock_app,route_out/'App'],[route_jobs[profile]]
    test(name,['OTAHost%sTests.m'%profile[3:]],argv,after=after)
seen.add('ota-host-1037')
if (selected('ota-host-1037')) and args.app1037:ota_host('ios1037',args.app1037)
else:skip('ota-host-1037','needs --app1037' if not args.app1037 else unselected('ota-host-1037'))
# Every host method the addon hooks or calls, with its exact type encoding, in the stock host.
seen.add('host-selectors')
selector_apps=[args.app1037] if args.app1037 else []
if (selected('host-selectors')) and selector_apps:
    with collect('host-selectors'):run('host-selectors',['python3','-I',P/'tests/host_selectors.py',P,*selector_apps])
else:skip('host-selectors','needs --app1037' if not selector_apps else unselected('host-selectors'))
# The Bluetooth state words of the flash gate's link rule, against the ones each stock app builds.
seen.add('link-words')
if (selected('link-words')) and selector_apps:
    with collect('link-words'):run('link-words',['python3','-I',P/'tests/link_words.py',P,*selector_apps])
else:skip('link-words','needs --app1037' if not selector_apps else unselected('link-words'))

# More phone groups.
test('core',['Tests.m', 'Core.m'],argv=[],extra=['-fmodules', '-Wno-unused-parameter'])
test('knowledge-tool-flow',['KnowledgeToolFlowTests.m', 'Core.m', 'WebSearch.m'],argv=[],extra=['-fmodules'])
test('todo-tool-flow',['TodoToolFlowTests.m', 'Core.m', 'WebSearch.m'],argv=[],extra=['-fmodules'])
test('web-search-flow',['WebSearchFlowTests.m', 'Core.m', 'WebSearch.m'],argv=[],extra=['-fmodules'])
test('web-search',['WebSearchTests.m', 'WebSearch.m', 'Core.m'],argv=[],extra=['-fmodules'])
test('research-catalog',['ResearchCatalogTests.m','ResearchCatalog.m','FeatureList.m'],[],['-framework','AppKit','-DTIO_MAPKIT_ENABLED=1','-DTIO_IMAGE_RX_LAB=1','-DTIO_DISPLAY_PHONE=1','-DTIO_DISPLAY_FLASH=1'])
# A wire log build: the recorder row also shows on the download-only host.
test('research-catalog-wire',['ResearchCatalogTests.m','ResearchCatalog.m','FeatureList.m'],[],['-framework','AppKit','-DTIO_MAPKIT_ENABLED=1','-DTIO_IMAGE_RX_LAB=1','-DTIO_DISPLAY_PHONE=1','-DTIO_DISPLAY_FLASH=1','-DTIO_WIRE_LOG=1'])
test('todo-protocol',['TodoProtocolTests.m', 'TodoProtocol.m', 'BrightnessCodec.m'],argv=[],extra=['-fmodules'])
test('todo-codec',['TodoCodecTests.m', 'TodoCodec.m', 'TodoProtocol.m'],argv=[],extra=['-fmodules'])
test('reminders-model',['RemindersModelTests.m', 'RemindersModel.m', 'TodoCodec.m', 'TodoProtocol.m'],argv=[],extra=['-fmodules'])
test('reminders-page',['RemindersPageTests.m', 'RemindersPage.m', 'RemindersModel.m', 'TodoCodec.m', 'TodoProtocol.m'],argv=[],extra=['-fmodules'])
test('reminders-sync',['RemindersSyncTests.m', 'RemindersSync.m', 'RemindersPage.m', 'RemindersModel.m', 'TodoCodec.m', 'TodoProtocol.m'],argv=[],extra=['-fmodules'])
catalyst_test('reminders-runtime',['tests/RemindersRuntimeTests.m','RemindersRuntime.m','RemindersSync.m','RemindersPage.m','RemindersModel.m','TodoCodec.m','TodoProtocol.m','ProtocolContext.m','GlassesKnown.m','TDPhoneBridge.m','TDPhoneRun.m','TDPhoneStore.m','TDPhoneReply.m','TIOGlassesFileTransport.m','command.c','diagnostics.c','backup_word.c','wear_word.c','knob_calibration.c','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-framework','NaturalLanguage'])   # the switch and the gate around the rules of reminders-sync, about 45 s
restart_dir=out/'protocol-restart-dir'
if selected('protocol-restart'):
    import shutil
    shutil.rmtree(restart_dir,ignore_errors=True);restart_dir.mkdir()
test('glasses-version',['tests/GlassesVersionTests.m','GlassesVersion.m','ProtocolContext.m','GlassesKnown.m','ExperimentalOTA.m','ExperimentalOTAFlash.m','ExperimentalOTAGuard.m','ExperimentalOTAFeed.m'],[P],['-lz'])
test('protocol-restart',['ProtocolRestartTests.m', 'ProtocolContext.m','GlassesKnown.m', 'TodoProtocol.m'],argv=[],extra=['-fmodules', '-DNSHomeDirectory=TIOTestHome'],runs=[['write',restart_dir],['read',restart_dir]])
test('recording-exports',['RecordingExportsTests.m', 'RecordingExports.m'],argv=[],extra=['-fmodules'])
catalyst_test('recordings-share',['tests/RecordingsShareTests.m','RecordingExportsUI.m','RecordingExports.m','TIODesign.m','TIOKit.m','TIOKitModel.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-framework','NaturalLanguage'])   # a shared copy goes, one of a cancelled share goes after a day
test('firmware-export',['tests/FirmwareExportTests.m','FirmwareExport.m'],argv=[args.firmware],extra=['-fmodules','-lz'])
test('download-only-safety',['tests/DownloadOnlySafetyTests.m','DownloadOnlySafety.m'],argv=[],extra=['-fmodules'])
test('recording-text',['RecordingTextTests.m', 'RecordingText.m'],argv=[],extra=['-fmodules'])
test('alwayson-audio',['AlwaysOnAudioTests.m', 'AlwaysOnAudioFiles.m', 'AlwaysOnOgg.m'],argv=[],extra=['-fmodules'])
test('alwayson-ogg',['AlwaysOnOggTests.m', 'AlwaysOnOgg.m'],argv=[],extra=['-fmodules'])
# Clench Lab model (TIO_IMAGE_RX_LAB). Also writes one complete synthetic session under build/tests/clench-sample/
# for a separate run of the offline session validator; this group does not import or run that validator.
clench_sample=out/'clench-sample'
if selected('clench-lab'):
    import shutil
    shutil.rmtree(clench_sample,ignore_errors=True)
test('clench-lab',['ClenchLabTests.m','ClenchLab.m','A2UIProtocol.m','AlwaysOnAudioFiles.m','AlwaysOnOgg.m'],argv=[clench_sample],extra=['-fmodules','-lz','-DTIO_IMAGE_RX_LAB=1','-DNSHomeDirectory=TIOTestHome'])
test('subtitle-hud',['SubtitleHUDTests.m', 'SubtitleHUDCore.m'],argv=[],extra=['-fmodules'])
test('entry-button',['tests/EntryButtonTests.m','EntryButton.m'])   # the floating button: its host window and what hides it
test('tio-design',['TIODesignTests.m'],argv=[ROOT/'docs/design-system/tokens.json'])
test('tio-kit',['tests/TIOKitModelTests.m','TIOKitModel.m'],argv=[],extra=['-fmodules'])   # the shared building blocks' words, settle rule, choice and form state
test('knowledge-agents',['tests/KnowledgeAgentTests.m','KnowledgeClient.m','TIOKitModel.m'],argv=[],extra=['-fmodules','-framework','Security'])   # only an agent with an executor can be chosen
test('knowledge-import',['tests/KnowledgeImportTests.m','KnowledgeClient.m','TIOKitModel.m'],argv=[],extra=['-fmodules','-framework','Security','-DNSHomeDirectory=TIOTestHome'])   # a read import file is deleted, accepted or not
# The features that make the phone ask for the glasses' status: each page that waits for caps has its feature in FeaturesAsk.
seen.add('features-ask')
if selected('features-ask'):
    with collect('features-ask'):run('features-ask',['python3','-I',P/'tests/features_ask.py',P])
else:skip('features-ask',unselected('features-ask'))
seen.add('tio-design-literals')
if selected('tio-design-literals'):
    with collect('tio-design-literals'):run('tio-design-literals',['python3','-I',P/'tests/design_literals.py',P])
else:skip('tio-design-literals',unselected('tio-design-literals'))
seen.add('tio-design-swift')
if selected('tio-design-swift'):
    with collect('tio-design-swift'):run('tio-design-swift',['python3','-I',P/'tests/tio_design_swift.py',ROOT/'docs/design-system/tokens.json',P/'local-translation/src/TIODesign.swift'])
else:skip('tio-design-swift',unselected('tio-design-swift'))
test('a2ui-protocol',['A2UIProtocolTests.m', 'A2UIProtocol.m'],argv=[],extra=['-fmodules'])
test('dashboard-card',['DashboardCardTests.m', 'DashboardCard.m', 'A2UIProtocol.m', 'card.c'],argv=[],extra=['-fmodules'])
test('glasses-log-contract',['GlassesLogContractTests.m', 'GlassesLogContract.m', 'A2UIProtocol.m'],argv=[],extra=['-fmodules'])
test('glasses-log-gate',['GlassesLogGateTests.m', 'GlassesLogGate.m', 'GlassesLogContract.m', 'A2UIProtocol.m'],argv=[],extra=['-fmodules'])
test('flash-dump',['tests/FlashDumpTests.m','FlashDump.m','InstallerMark.m','GlassesLogContract.m','A2UIProtocol.m','dump_codec.c']+['../firmware/src/dump-v1/dump_'+n+'.c' for n in ('core','list','shot','proto','md5')],argv=[],extra=['-fmodules','-I',FW/'src/dump-v1'])   # against the firmware's own core: the order (file list and backup first), personal regions only with the user's flag, no send without a tap, resume only on a tap, off after two drops, every digest, unreadable pages, a failed transfer, the table check; the installer mark: the rule, the exact requests, when the answer goes, every way it fails, beside a copy
test('crash-record',['CrashRecordTests.m', 'CrashRecord.m'],argv=[],extra=['-fmodules'])
test('glasses-shot',['tests/GlassesShotTests.m','GlassesShot.m','FlashDump.m','GlassesLogContract.m','A2UIProtocol.m','dump_codec.c']+['../firmware/src/dump-v1/dump_'+n+'.c' for n in ('core','list','shot','proto','md5')],argv=[],extra=['-fmodules','-I',FW/'src/dump-v1'])   # the screenshot's phone side against the firmware's own core: every pixel of the picture, its three files and their rights, every refusal and what it leaves, the 5 seconds, an answer that is late or never comes, every kind of wrong file, the 24 hours, a folder that was changed
catalyst_test('glasses-shot-page',['tests/GlassesShotPageTests.m','GlassesShotUI.m','GlassesShotSend.m','GlassesShot.m','FlashDump.m','GlassesLogContract.m','A2UIProtocol.m','dump_codec.c','AppPresence.m','TIOScreenHold.m','TIODesign.m','TIOKit.m','TIOKitModel.m','Localization.m','TIOLanguage.m','TIOTextLanguage.m'],extra=['-DTIO_WIRE_LOG=1','-framework','Photos','-framework','ImageIO','-framework','CoreGraphics'])   # Developer > Glasses screenshot with the real UIKit: nothing sent on opening, old firmware and every other reason greyed, one request from a tap under the feature's name, an earlier picture never under a failed try's words, the picture without smoothing, Save, Share and Delete only from a tap, leaving the page, the sender's rules, the log's one line
catalyst_test('flash-dump-page',['tests/FlashDumpPageTests.m','FlashDumpUI.m','FlashDump.m','InstallerMark.m','InstallerCheck.m','GlassesLogContract.m','A2UIProtocol.m','dump_codec.c','SyslogPullUI.m','SyslogPull.m','AppPresence.m','TIOScreenHold.m','TIODesign.m','TIOKit.m','TIOKitModel.m','Localization.m','TIOLanguage.m','TIOTextLanguage.m'],argv=[P],extra=['-DTIO_UI_PREVIEW=1'])   # the Flash copy page with the real UIKit: the glasses answer between drawing and a tap; "Out of date" stays; no deletion without a new start; the Sensor log beside a copy
test('screen-hold',['tests/ScreenHoldTests.m','TIOScreenHold.m'],argv=[P])   # one counted hold for "keep the screen on", and no other writer of the flag
test('notif-report',['tests/NotifReportTests.m','NotifReport.m','NotifLedger.m'],argv=[P],extra=['-fmodules'])   # the rows, the latest lines and the copied text of Developer > Notification counts; installing the channel hook starts the counting
test('notif-ledger',['NotifLedgerTests.m', 'NotifLedger.m'],argv=[],extra=['-fmodules'])   # Future directions 2: the business 21 type 1 mirror ledger (lengths, scripts, delay, repeats; no text kept)
catalyst_test('glasses-shell-page',['tests/GlassesShellPageTests.m','GlassesShellUI.m','GlassesShellSend.m','GlassesShell.m','shell_codec.c','AppPresence.m','TIODesign.m','TIOKit.m','TIOKitModel.m','Localization.m','TIOLanguage.m','TIOTextLanguage.m'])   # Developer > Glasses shell with the real UIKit: the row's reason, the switch off until confirmed and stored, greyed commands without caps bit 22, a tap through the one sender under the feature's name, the output group, Save's 0600 file, the sender's stage 0 and TSQ: rules, other glasses' answers dropped, CLOSE when switched off
catalyst_test('heading-probe-page',['tests/HeadingProbePageTests.m','HeadingProbeUI.m','HeadingProbeSend.m','HeadingProbe.m','heading_codec.c','AppPresence.m','TIOScreenHold.m','TIODesign.m','TIOKit.m','TIOKitModel.m','Localization.m','TIOLanguage.m','TIOTextLanguage.m'],extra=['-DTIO_MAPKIT_ENABLED=1','-framework','MapKit','-framework','CoreLocation'])   # Developer > Heading test with the real UIKit: Start greyed with the reason, one START from a tap under the feature's name on business 0x58, both directions and the difference, Mark and Copy, the STOP on leaving, in the background and beside a trip, the sender's rules
test('heading-probe',['tests/HeadingProbeTests.m','HeadingProbe.m','heading_codec.c'],argv=[],extra=['-fmodules'])   # its model against made-up glasses: every refusal, one STOP for each START however the session ends, never to other glasses, no answer in 5 s, foreign and broken answers, a refused calibration only on the glasses' word, the pair, the marks with the sensors' readings and the copied text
test('syslog-pull',['SyslogPullTests.m', 'SyslogPull.m'],argv=[],extra=['-fmodules'])
test('glasses-shell',['tests/GlassesShellTests.m','GlassesShell.m','shell_codec.c'],argv=[],extra=['-fmodules'])   # Developer > Glasses shell's model against made-up glasses on the shared codec: the stored switch off by default, every refusal before sending, OPEN/PATH/RUN paging to the last page or the cap, rising sequence numbers, 10 s per answer, other glasses' and stale answers dropped, SESSION once more, gate refusals, CLOSE after the open answer, log and peek32, the saved file's modes
test('wire-log',['WireLogTests.m', 'WireLog.m', 'lock_codec.c', 'heading_codec.c'],argv=[],extra=['-fmodules'])
test('wire-log-hook',['tests/WireLogHookTests.m','WireLog.m','lock_codec.c','heading_codec.c'],extra=['-fmodules','-DTIO_WIRE_LOG=1'],runs=[['both'],['plain'],['queue'],['none']])   # The handler hook whole, in part and not at all: the automatic start still records, the REC pill and the Wire log page say incomplete unless both setters are replaced, and which handlers go unwrapped
catalyst_test('wire-log-flash-copy',['tests/WireLogFlashCopyTests.m','WireLogUI.m','OwnWindow.m','EntryButton.m','WireLog.m','lock_codec.c','heading_codec.c','TIODesign.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-DTIO_WIRE_LOG=1','-lz','-framework','NaturalLanguage'])   # No recording starts while a flash copy runs
catalyst_test('wire-log-pill',['tests/WireLogPillTests.m','WireLogUI.m','WireLog.m','lock_codec.c','heading_codec.c','TIODesign.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-DTIO_WIRE_LOG=1','-lz','-framework','NaturalLanguage'])   # The REC mark comes up on the app's new window scene when iOS dropped the old one
test('image-upload',['ImageUploadTests.m', 'ImageUpload.m'],argv=[],extra=['-fmodules', '-DTIO_IMAGE_RX_LAB=1', '-DTIO_IMAGE_RX_WIDE=1', '-framework', 'ImageIO', '-framework', 'CoreGraphics'])

# More phone groups.
test('display-delta',['DisplayDeltaTests.m', 'DisplayDelta.c'],argv=[],extra=['-fmodules', '-DTIO_DISPLAY_PHONE=1', '-DTIO_DISPLAY_DIAGNOSTICS=1', '-DTIO_NATIVE_NAV=1', '-DTIO_IMAGE_RX_WIDE=1'])
test('display-diagnostics',['DisplayDiagnosticsTests.m', 'DisplayDiagnostics.m', 'display_carrier.c', 'display_runtime.c'],argv=[],extra=['-fmodules', '-DTIO_DISPLAY_PHONE=1', '-DTIO_DISPLAY_DIAGNOSTICS=1', '-DTIO_NATIVE_NAV=1', '-DTIO_IMAGE_RX_WIDE=1'])
test('display-navigation',['DisplayNavigationTests.m', 'DisplayNavigation.m', 'DisplayPhoneSession.m', 'DisplayReplyObserver.m', 'DisplayDiagnostics.m', 'display_carrier.c', 'display_client.c', 'display_runtime.c', 'DisplayDelta.c'],argv=[],extra=['-fmodules', '-DTIO_DISPLAY_PHONE=1', '-DTIO_DISPLAY_DIAGNOSTICS=1', '-DTIO_NATIVE_NAV=1', '-DTIO_IMAGE_RX_WIDE=1'])
test('display-reply-observer',['DisplayReplyObserverTests.m', 'DisplayReplyObserver.m', 'display_carrier.c', 'display_client.c', 'display_runtime.c'],argv=[],extra=['-fmodules', '-DTIO_DISPLAY_PHONE=1', '-DTIO_DISPLAY_DIAGNOSTICS=1', '-DTIO_NATIVE_NAV=1', '-DTIO_IMAGE_RX_WIDE=1'])
test('display-phone',['DisplayPhoneTests.m', 'DisplayPhoneSession.m', 'DisplayPhoneTransport.m', 'DisplayReplyObserver.m', 'DisplayDiagnostics.m', 'DisplayDelta.c', 'display_client.c', 'display_carrier.c', 'display_runtime.c'],argv=[],extra=['-fmodules', '-DTIO_DISPLAY_PHONE=1', '-DTIO_DISPLAY_DIAGNOSTICS=1', '-DTIO_NATIVE_NAV=1', '-DTIO_IMAGE_RX_WIDE=1'])
test('display-task-binding',['DisplayTaskBindingTests.m', 'DisplayPhoneSession.m', 'DisplayPhoneTransport.m', 'DisplayReplyObserver.m', 'DisplayDiagnostics.m', 'DisplayDelta.c', 'display_client.c', 'display_carrier.c', 'display_runtime.c'],argv=[],extra=['-fmodules', '-DTIO_DISPLAY_PHONE=1', '-DTIO_DISPLAY_DIAGNOSTICS=1', '-DTIO_NATIVE_NAV=1', '-DTIO_IMAGE_RX_WIDE=1'])
test('display-delta-session',['DisplayDeltaSessionTests.m', 'DisplayPhoneSession.m', 'DisplayPhoneTransport.m', 'DisplayReplyObserver.m', 'DisplayDiagnostics.m', 'DisplayDelta.c', 'display_client.c', 'display_carrier.c', 'display_runtime.c'],argv=[],extra=['-fmodules', '-DTIO_DISPLAY_PHONE=1', '-DTIO_DISPLAY_DIAGNOSTICS=1', '-DTIO_NATIVE_NAV=1', '-DTIO_IMAGE_RX_WIDE=1'])
test('display-frame-pacing',['DisplayFramePacingTests.m', 'DisplayPhoneSession.m', 'DisplayPhoneTransport.m', 'DisplayReplyObserver.m', 'DisplayDiagnostics.m', 'DisplayDelta.c', 'display_client.c', 'display_carrier.c', 'display_runtime.c'],argv=[],extra=['-fmodules', '-DTIO_DISPLAY_PHONE=1', '-DTIO_DISPLAY_DIAGNOSTICS=1', '-DTIO_NATIVE_NAV=1', '-DTIO_IMAGE_RX_WIDE=1'])

seen.add('apple-ai-swift')
if selected('apple-ai-swift'):
    with collect('apple-ai-swift'):run('apple-ai-swift',['python3',P/'apple-ai/test.py'])
else:skip('apple-ai-swift',unselected('apple-ai-swift'))
wait()
if only is None:
    missing={v['group'] for v in manifest.values() if v['status']=='run'}-set(groups)-{n for n,_ in skipped}
    if missing:raise SystemExit('manifest groups not executed: '+str(sorted(missing)))
elif only-seen-{'apple-ai-swift'}:
    raise SystemExit('unknown groups: '+str(sorted(only-seen)))
write_seconds()
if pool:pool.shutdown()
(out/'report.json').write_text(json.dumps({'passed':True,'jobs':JOBS,'groups':groups,'deviceIO':False,'hardwareValidated':False,'skipped':skipped,'excluded':sum(v['status']=='excluded' for v in manifest.values())},indent=2)+'\n')
