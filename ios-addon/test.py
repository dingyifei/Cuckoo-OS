"""Portable macOS offline tests. No phone, network, signing or flashing."""
from pathlib import Path
import argparse, concurrent.futures, contextlib, fnmatch, hashlib, json, os, re, shutil, subprocess, sys, tempfile, threading, time, zipfile
P=Path(__file__).resolve().parent
parser=argparse.ArgumentParser();parser.add_argument('--firmware',type=Path,help='the release ZIP under test (required unless --firmware-only)')
parser.add_argument('--app1021',type=Path,help='stock 1.0.21/1 Runner.app (download-only and full host checks)')
parser.add_argument('--app1037',type=Path,help='stock 1.0.37/557 Runner.app (identity, download-only guard, route and selector checks; the gate passes TURBO_APP1037 when package.env sets it)')
parser.add_argument('--only',help='comma-separated test groups')
parser.add_argument('--release',help='phone release configuration from releases.json (cN; default: the only release, when there is exactly one); --firmware must be its ZIP')
parser.add_argument('--out',type=Path,help='log and binary directory (default build/tests)')
parser.add_argument('--tree-firmware',type=Path,help='the ZIP built from the current firmware tree, for the tree audit (default: --firmware)')
parser.add_argument('--tree-stock',type=Path,help="the stock ZIP of the tree's base, for the tree audit and tmg4-stock-abi (default: build.py --show stock-zip)")
parser.add_argument('--stock-package',type=Path,help="the release's second package, the stock ZIP of its base (phone_pins.py --resolve cN --package STOCK-<base>; default: build.py --show stock-zip for the release's base)")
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
    if args.tree_firmware is None:raise SystemExit('--firmware-only needs --tree-firmware')
elif args.firmware is None:raise SystemExit('pass --firmware')
only=set(args.only.split(',')) if args.only else None
if args.firmware_only and only and only-FIRMWARE_GROUPS:raise SystemExit('--firmware-only runs only '+', '.join(sorted(FIRMWARE_GROUPS))+'; not: '+', '.join(sorted(only-FIRMWARE_GROUPS)))
STOCK_ONLY_SKIPS={}   # filled below for a stock-only release: group -> why it has nothing to run
def selected(name):
    if name in STOCK_ONLY_SKIPS:return False
    # A group runs when --only (if given) names it and --half (if given) keeps its half.
    if only is not None and name not in only:return False
    if args.half=='firmware' and name not in FIRMWARE_GROUPS:return False
    if args.half=='phone' and name in FIRMWARE_GROUPS:return False
    return True
def unselected(name):
    if name in STOCK_ONLY_SKIPS:return STOCK_ONLY_SKIPS[name]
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
FW=ROOT/'firmware'   # the single firmware tree; released candidates are the fw/tmgN tags, not folders
def show_stock_zip(base=None):
    # The one resolver of stock ZIP paths: build.py --show stock-zip (the tree's base, or --base).
    r=subprocess.run(['python3','-I',str(FW/'build.py'),'--show','stock-zip']+(['--base',base] if base else []),capture_output=True,text=True)
    if r.returncode:raise SystemExit('cannot resolve the stock ZIP: '+(r.stderr.strip() or r.stdout.strip()))
    return Path(r.stdout.strip())
# The tree audit follows the tree's stock base (build-inputs.json stockBase) and audits the tree's own ZIP.
tree_stock=args.tree_stock or show_stock_zip()
if not tree_stock.is_file():raise SystemExit('stock ZIP not found: pass --tree-stock (looked for '+str(tree_stock)+')')
subprocess.run(['python3','-I',FW/'build.py','--stock',tree_stock,'--audit',args.tree_firmware or args.firmware],check=True)
# The firmware layout checks the gate's fw-layout stage also runs, from their one table.
import importlib.util
_spec=importlib.util.spec_from_file_location('layout_steps',FW/'tests/layout_steps.py');layout_steps=importlib.util.module_from_spec(_spec);_spec.loader.exec_module(layout_steps)
if args.layout_steps_done:layout_steps.read_report(args.layout_steps_done,tree_stock)
if args.firmware_only:release=release_stock=None;release_versions=[];release_define=[];stock_only=tmg1037=False
else:
    # The phone groups test one release configuration: its ZIP (--firmware), its stock base and its version policy.
    # With no --release, the only release in releases.json; with several, --release is required.
    releases=json.loads((P/'releases.json').read_text())['releases']
    if args.release is None:
        if len(releases)!=1:raise SystemExit('pass --release: releases.json lists '+', '.join(releases))
        args.release=next(iter(releases))
    if args.release not in releases:raise SystemExit('unknown release '+args.release)
    release=releases[args.release]
    # A stock-only release (its first package is the base's stock package; phone_pins.py allows that on 1.0.7.22 alone): --firmware is
    # RayNeo's own ZIP and there is no TMG build and no second package. The entry decides this, never a ZIP that is missing. Its form of
    # the groups stands beside the old one; a group that needs a TMG build, two packages or the 1.0.21 host is skipped with that reason.
    stock_only=release['packages'][0]['label']=='STOCK-'+release['stockBase']
    if stock_only and args.stock_package:raise SystemExit('--stock-package: release '+args.release+' has one package, --firmware')
    # The other stock firmware a stock-only release must refuse is 1.0.6.11, which its glasses run before the install.
    release_stock=show_stock_zip('1.0.6.11' if stock_only else release['stockBase'])
    if not release_stock.is_file():raise SystemExit('stock ZIP not found: '+str(release_stock)+' (stock '+release['stockBase']+' of release '+args.release+')')
    # The first package is the default (the TMG build; in a stock-only release the stock package) and is what --firmware is; the second is
    # the stock package.
    release_packages=release['packages'];release_default=release_packages[0]
    release_versions=['Strix OS '+v for v in release_default['acceptCurrent']]
    # C41: a TMG build first and RayNeo's 1.0.7.22 second, made for the full 1.0.37 host (phone_pins.py's second 1.0.7.22 shape). Its
    # groups run on that host (-DTFH_HOST_1037=1, as C40's), with the 1.0.7.22 forms of the tests that know one release shape.
    tmg1037=not stock_only and release['hosts']==['1037-full']
    release_define=['-DTIO_RELEASE_%s=1'%args.release.upper()]+(['-DTIO_TEST_STOCK_ONLY=1','-DTFH_HOST_1037=1'] if stock_only else ['-DTFH_HOST_1037=1'] if tmg1037 else [])
    stock_label=next((p['label'] for p in release_packages[1:] if p['label'].startswith('STOCK-')),None)
    stock_package=args.firmware if stock_only else args.stock_package or release_stock
    if not stock_package.is_file():raise SystemExit('stock package ZIP not found: '+str(stock_package))
    print('release: '+args.release+' ('+release_default['label']+' on stock '+release['stockBase']+'; accepts '+', '.join(release_versions)+'; packages '+', '.join(p['label'] for p in release_packages)+')')
    # The stock app of every host must be there: a full run answers for all releases, --only for the tested one.
    _spec=importlib.util.spec_from_file_location('release_inputs',P/'tests/release_inputs.py');release_inputs=importlib.util.module_from_spec(_spec);_spec.loader.exec_module(release_inputs)
    _missing=release_inputs.missing(release['hosts'] if only else [h for r in releases.values() for h in r['hosts']],args,selected)
    if _missing:raise SystemExit('\n'.join(_missing))
if tmg1037:
    old='release '+args.release+' is made for '+', '.join(release['hosts'])+', not for 1.0.21'
    STOCK_ONLY_SKIPS.update({'flash-sequence-1021':old,'tmg4-wizard':old,'ios1021-full-guard':old,'ios1021-full-edge':old})
if stock_only:
    two='release '+args.release+' holds the stock package alone: no TMG build and no second package'
    old='release '+args.release+' is made for '+', '.join(release['hosts'])+', not for 1.0.21'
    STOCK_ONLY_SKIPS.update({'flash-packages':two,'directory':'release '+args.release+' holds the stock package alone: archive checks the folder too',
        'flash-sequence-1021':old,'tmg4-wizard':old,'ios1021-full-guard':old,'ios1021-full-edge':old})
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
    # run (ios1021-download-guard and ios1021-host build the same guard binaries; catalog and research-catalog the same
    # test). The key is the compile argv with each source generated under out (an adapted policy or feed) replaced by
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
catalyst_lock=threading.Lock()   # catalyst-home is one folder
def catalyst_test(name,files,argv=(),extra=(),runs=None,library=None):
    # library: a source built as a dylib beside the test, for code that must live in another image; its path is the last argument.
    seen.add(name)
    if not selected(name):
        skip(name,unselected(name));return
    sdk=subprocess.run(['xcrun','--sdk','macosx','--show-sdk-path'],capture_output=True,text=True).stdout.strip()   # Mac Catalyst's UIKit is in the macOS SDK's iOSSupport
    catalyst=['xcrun','--sdk','macosx','clang','-target','arm64-apple-ios16.0-macabi','-fobjc-arc','-fmodules','-isysroot',sdk,
        '-iframework',sdk+'/System/iOSSupport/System/Library/Frameworks','-framework','Foundation','-framework','UIKit','-I',P,*release_define[:1]]
    def body():
        tail=[out/(name+'-library.dylib')] if library else []
        if library:run(name+'-library-build',catalyst+['-dynamiclib',P/library,'-o',tail[0]])
        run(name+'-build',catalyst+list(extra)+[P/f for f in files]+['-o',out/name])
        with catalyst_lock:
            home=out/'catalyst-home';(home/'Documents').mkdir(parents=True,exist_ok=True)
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
        ctest('backup-refresh-state',[FW/'tests/backup_refresh_state_test.c',P/'backup_word.c',P/'diagnostics.c'],P)   # the refresh state (flag bits 10 to 12): the wire, contradictions, the setter, verdicts and C41's out-of-time reason (TD_BKR_TIME); the phone's copies, which add it (backup-refresh-codec above tests the firmware's)
        run('backup-readonly',['python3','-I',FW/'tests/backup_readonly_test.py'])   # the backup word reaches files only read-only (source rule, with mutations)
        ctest('wear-probe',[FW/'tests/wear_probe_test.c',FW/'src/diagnostics-v1/wear_probe.c',FW/'src/diagnostics-v1/wear_word.c',FW/'src/diagnostics-v1/diagnostics.c'],FW/'src')   # the wear-chip probe on fake I2C buses: allowed register reads only, controls, budget, once per boot, its wire word and verdict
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
        ctest('tmg4-timer-wrap',[FW/'tests/timer_wrap_test.c',FW/'src/menu-grid-v2/tile_config.c',FW/'src/menu-grid-v2/menu_config.c'],FW/'src')
        ctest('tmg4-knob',[FW/'tests/knob_test.c',FW/'src/diagnostics-v1/knob_calibration.c'],FW/'src')
        ctest('tuner-pitch',[FW/'tests/tuner_pitch_test.c',FW/'src/tuner-v1/tuner_pitch.c'],FW/'src')   # made-up strings: 2 cents, 100 ms, noise, two strings, and the readings of tests/tuner_model.py bit by bit
        ctest('tuner-page',[FW/'tests/tuner_page_test.c',FW/'src/tuner-v1/tuner_pitch.c',FW/'src/tuner-v1/tuner_session.c',FW/'src/tuner-v1/tuner_show.c'],FW/'src')   # every way the page can end gives the microphone back and wipes the sound
        ctest('tuner-view',[FW/'tests/tuner_view_test.c',FW/'src/tuner-v1/tuner_view.c',FW/'src/common-v1/tio_text.c'],FW/'src')   # the page's drawing: every state, both languages
        ctest('tuner-font',[FW/'tests/tuner_font_test.c',FW/'src/tuner-v1/tuner_view.c',FW/'src/navigation-runtime-v1/nav_lvgl.c',FW/'src/font-v1/font_test.c',FW/'src/common-v1/tio_text.c'],FW/'src',layout_steps.base_flags())   # the page keeps its fonts at both text sizes of RayNeo's pages, and they hold its words
        run('tuner-service',['python3','-I',FW/'tests/tuner_service_host_test.py'])   # every way the page opens and ends, the knob, the panel, and that the two hooks leave every other session to stock
        run('tuner-stock',['python3','-I',FW/'tests/tuner_stock_test.py','--stock',tree_stock])   # what the two hooks rely on in the stock AP
        run('tuner-private',['python3','-I',FW/'tests/tuner_private_test.py'])   # no file, flash, log or phone message in src/tuner-v1
        run('tmg4-identity',['python3','-I',FW/'tests/identity_test.py'])
        run('tmg25-repin-check',['python3','-I',FW/'tests/repin_check_test.py'])   # firmware/tools/repin.sh: only derived output pins may change, and its preflight refusals (no build)
        run('tmg26-repin-replace',['python3','-I',FW/'tests/repin_replace_test.py'])   # repin.sh replaces the pins and the label by a rename, so the next container never reads a half-known file; in scratch repositories, no container
        run('tmg-release-label',['python3','-I',FW/'tests/release_label_test.py'])   # the label comes from firmware/RELEASE, not the folder name
        ctest('tmg4-tile-config',[FW/'tests/tile_config_test.c',FW/'src/menu-grid-v2/tile_config.c'],FW/'src')
        ctest('tmg4-menu-tiles',[FW/'tests/menu_tiles_test.c'],FW/'src')
        ctest('tmg4-menu-lang',[FW/'tests/menu_lang_test.c',FW/'src/global-remote-v1/lang_flag.c',FW/'src/global-remote-v1/lang_store.c'],FW/'src')
        ctest('tmg4-lang-store',[FW/'tests/lang_store_test.c',FW/'src/global-remote-v1/lang_store.c'],FW/'src')
        ctest('tmg13-lock-core',[FW/'tests/lock_core_test.c',FW/'src/lock-v1/lock_core.c'],FW/'src')   # PIN lock state and start-up tables, delays, clock faults
        ctest('tmg23-guard',[FW/'tests/board_guard_test.c'],FW/'src')   # boot guard state machine: codec, banks, corrupt banks, failing I/O, power cut, K and clear, probation, identity reset (pure code)
        ctest('tmg23-guard-fault',[FW/'tests/board_guard_fault_test.c'],FW/'src')   # the guard under injected storage faults (refused, garbled, power loss atomic and torn; one read failure). Checked after each boot and clear: the bank tbg_load chooses (the newest verified store or one older, or none good), and an ON boot's mark against the true count (at most one low per torn or garbled UNREADABLE repair write). Probation and retry bookkeeping are board_guard_test's (round 3, round 4 G4-N4)
        run('tmg23-guard-switch',['python3','-I',FW/'tests/board_guard_switch_test.py'])   # the guard's test switches compile only in an emuOnly tree
        run('tmg23-card-fault-switch',['python3','-I',FW/'tests/card_fault_switch_test.py'])   # the card features' test switch TIO_HOLD_FAULT_TEST compiles only in an emuOnly tree; the release form holds no fault; value 1 faults only the wheel hold, value 2 only the paging callback, value 3 only the notification card's layout font site right after G (tmg23n(9)'s Gfault-card point)
        run('tmg23-board-v2',['python3','-I',FW/'tests/board_v2_host_test.py','--out',out/'tmg23-board-v2'])   # the board module's host test, device form (about 6 s): the 13 failure-event sites by their real paths and the latch, the guard's place, icon-text font moves and kept fonts (round 2 R2-C3, round 3 C3-S2, C3-N1, C3-N2)
        run('tmg23-guard-glue',['python3','-I',FW/'tests/board_guard_glue_test.py'])   # tb_guard.c's glue against stubbed stock: decision, second ctor, K trip, probation, failed clear, tick wrap, read error, the failure-event latch (round 1 F3, A0)
        run('tmg23-release-switches',['python3','-I',FW/'tests/board_release_switches_test.py'])   # every compile unit, preprocessed with build.py compile_flags, has TB_INJECT 0 and the exact TB_INJ, and each twin's one site expands to (0 == (k)); 15 planted bypasses caught (rounds 1-3 S1, R2-C1, C3-S1); and the card features' TIO_HOLD_FAULT_TEST: 0 with the same flags, one default in notif_card_up.h, named by nothing the build reads (tmg23n(7))
        run('tmg23-guard-gate',['python3','-I',FW/'tests/board_guard_gate_test.py'])   # every board entry point outside the BoardView hooks checks tb_guard_on(), is board-only, data, or absent in a device tree
        run('tmg23-card-gate',['python3','-I',FW/'tests/card_gate_source_test.py'])   # the knob paging, the wheel hold and the remote's raw-skip reach gated work only through tio_card_up/tio_card_up_any; G's callers are the three LVGL-thread entries; G has one function, notif_card_on (notif_card.h), called only by guard() and the card's three sites (tmg23n(9)); self-checked on paging and hold mutants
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
        run('tmg23-notif-font16',['python3','-I',FW/'tests/font16_tables_test.py'])   # turbo-px16, the card's 16 px table derived from GNU Unifont 18.0.02, equals tools/font16_tables.py's output from the pinned inputs and decodes to their pixels for the explicit code point lists (the base list, tmg23n(4b)'s additions and fonts(2)'s four script blocks, 4,980 code points); the additions: A1 GB2312 level 1 complete, A2 the 18 symbols with O6b their Unifont widths, A3 the owner's 24 named interjections pinned by SHA-256, A4 Latin Extended-A, Greek, Cyrillic and IPA each exactly its block's rule at 8 px, G1 under stock's 512-cmap and 65,536 glyph-id limits (the generator's guard refuses past either), G2 no combining or format mark; the license obligations: OFL-only wording, the exact header, license file = copyright notice + the pinned OFL text (= the in-image notice), the generator stops on altered inputs, no placeholder glyph, the 32 narrow symbols at 8 px; the default-chain tables equal fw/tmg22's (C text and digest); the boot path has fw/tmg22's text; the card font's names only where they belong
        layout_step('tmg23-notif-card')   # the card's 16 px font: never made at boot, made at the first card and kept in the lock slot, reused with no new allocation, no chain or fallback into it (every other font byte unchanged), the NULL-buffer-safe bitmap callback, fallback to the first stock font of the 20 px chain with a bounded walk, heap out / no lock / no built-in callbacks give NULL and the layout keeps stock's font; the label site is the stock long-mode call alone and the layout pass with G true gives r6 and the four labels one font, with G false nothing (the layout thunk is Arm code: the image test)
        layout_step('tmg23-notif-lock-slot')   # the real lock_card_font_slot (lock_native.c, with tests/lock_native_test.c's stock model) under the real notif_card_font: lock state present (locked; anchor displaced) gives &card_font with no allocation, no lock state gives NULL with no font and no lock made, a filled slot is returned with no second font, the card rebuilt after onDestroy -> onInit reuses the same font on its new labels (no second font, no free), and with TLK_OFF the font is still made
        run('tmg23-notif-card-image',['python3','-I',FW/'tests/notif_card_image_test.py','--zip',args.tree_firmware or args.firmware,'--stock',tree_stock]+(['--built',args.tree_build] if args.tree_build else []))   # stock 1.0.7.22 only: the card's two call sites and the layout thunk decoded from the built AP image, the five stock functions it reads pinned by hash, r4 the page on every path to the layout site, no other way in, the layout run only for a kind-1 item (its two callers, each behind its kind-1 test), the thunk's r6 the font of the body measure (line space 6, flag 0) and both header measures, the card font's constructor called only by notif_card_font (and that only by the layout site's notif_card_measure_font and the music page's rows_font through notif_card_font_guarded), the label site's wrapper reaching only the stock long-mode setter, and both font notices (turbo-px16's license text, Fusion's TFT_NOTICE) in the linked image
        layout_step('tmg23-notif-geom')   # the card geometry against a model of the stock card and layout: the stock call first, the full card 532 x 168 with radius 0 and padding 4, title/body at x 0 and 522 wide, idempotent over every state (again, and after a fresh layout), NULL page or objects give only the stock call, smartflight / suggestion / centred / empty cards keep stock (radius back to 12, body line space back to 6), the lift y 2 only with the geometry, the reply bar at panel height + 8, the body at pitch 18 (line space 0) on every geometry pass; G10 stepped intensity (tmg23n(6b)): a geometry card gives the app name lens-mid 0x007700 and the icon opa 0x77, shown or hidden, the title, subtitle and body no colour write, and a stock card after it gets lens-full and opa 255 back; G11 the guard (tmg23n(9)): G false, or the labels not on the card font, gives only the stock call and y 8, with no colour or opa write either
        run('tmg23-notif-paging',['python3','-I',FW/'tests/notif_paging_host_test.py'])   # the knob paging: the shared predicate (each of the 14 inputs false alone, no call before the first card, V), G over the real tb_guard.c, the paging callback (registration with no allocation, the gate, the step record, the lazy control block across onDestroy -> onInit, the body block and the cut mark's seven cases, the set_text source rule, the page prefix (the page number, U+00BB, a space) on pages 2-64: its bytes, the first line's word that fits or moves, CJK and emoji first lines, the refused page) under ASan with an exact-size allocator, R3 i-iii, the prefix code points in the card font's list
        run('tmg23-wheel-hold',['python3','-I',FW/'tests/wheel_hold_host_test.py'])   # the wheel hold: the real lock_native.c hook and held read (bounded reads, malformed reads, one step and one activity call per call with INT32_MAX/INT32_MIN x 32, the kept remainder capped at 4 detents and dropped after 250 ms or a reversal, the step record, a remote step during a drain, one calibration call, locked states untouched, no store on a read-only lock state); over the real notif_card_up.c and tb_guard.c the guard off with a card shown is stock in TLK_OFF and TLK_UNLOCKED; R3 (i); the firmware objects call the predicate and keep the held read apart
        layout_step('tmg23-notif-held-slot')   # the real lock_notif_held_slot: no lock state NULL; the step record one-shot; the slot zeroed at boot, kept across the lock's own work, found with the anchor displaced; TLK_OFF the same
        layout_step('tmg27-notif-gone')   # a waiting card whose notification was removed on the phone after it came is skipped; other numbers, kinds and times, texts with message reply on, map: UIDs, the 33rd removal and no lock state are stock's answer
        run('tmg23-notif-geom-image',['python3','-I',FW/'tests/notif_geom_image_test.py','--zip',args.tree_firmware or args.firmware,'--stock',tree_stock]+(['--built',args.tree_build] if args.tree_build else []))   # stock 1.0.7.22 only: the align step's two call sites and both thunks decoded from the built AP image, the thirteen stock functions the geometry was read on pinned by hash, the lift call reached for +0x61 == 1 or 4 only, no other stock-part branch or aligned word to the thunks or their C entries and, in the module, only the thunks branching to the C entries (32-bit branches; no module word pointing at any of the four); the show handler's +0x60/+0x61 stores before show_item and its call of show_item on the handler's page and item, show_item's fill before its align step and the kind-4 widget's restore only for another kind; check 6, stepped intensity (tmg23n(6b)): the label style function's lens-full call, the card and kind-4 widget code's text colour and opa callers exactly the listed ones (stock and built), notif_card_geometry calling each setter once; check 9, the panel radius's writers (the page build's 12, the kind-4 widget's set and restore, the listed radius calls)
        run('tmg27-notif-gone-image',['python3','-I',FW/'tests/notif_gone_image_test.py','--zip',args.tree_firmware or args.firmware,'--stock',tree_stock]+(['--built',args.tree_build] if args.tree_build else []))   # stock 1.0.7.22 only: the Removed event's cancel and the first waiting card's "may this card show" go to ours with stock's arguments, the seven functions around them are stock elsewhere (the arriving card's call included), and nothing else reaches ours
        run('tmg23-notif-card-guard',['python3','-I',FW/'tests/notif_card_guard_host_test.py'])   # the card under the board guard (tmg23n(9)): G off at each of the four card sites gives TMG22's card with no write and no font made, off then on moves fonts, geometry, pitch 18, lift and the stepped intensity in one layout pass (no colour or opa write while G is off), an align-only re-show after the decision stays stock, measure = draw in all four combinations of G and the font, the real tb_guard.c (no on-to-off within a boot but at the 512-timer cap), R3 i-iii
        run('tmg23-notif-card-guard-source',['python3','-I',FW/'tests/card_guard_source_test.py'])   # the four card sites in the source: G after the loads and before every call of ours, G false writes nothing, one G read per call, the stepped intensity behind G and the font check (15 mutants refused)
        run('tmg19-battery-hook-image',['python3','-I',FW/'tests/battery_hook_image_test.py','--zip',args.tree_firmware or args.firmware,'--stock',tree_stock]+(['--built',args.tree_build] if args.tree_build else []))   # the keep-alive hook decoded from the built AP image, named by a rebuild's symbols.json, and every other way in
        ctest('btc-fallback',[FW/'tests/btc_fallback_test.c',FW/'src/btc-fallback-v1/btc_fallback.c'],FW/'src',['-DBTCFB_HOST'])   # the embedded controller file: every way stock's load can fail, the good file (nothing of ours runs), a damaged embedded copy, the status
        run('status-bits',['python3','-I',FW/'tests/status_bits_test.py'])   # the one list of caps bits: no bit or name twice, none unlisted in the firmware's or the phone's diagnostics.h; the phone's codec reads every combination of bits 16 to 18 the firmware's encodes
        dump=[FW/'src/dump-v1'/('dump_'+n+'.c') for n in ('codec','proto','md5','core','list')]
        ctest('dump-core',[FW/'tests/dump_core_test.c',*dump],FW/'src/dump-v1')   # the flash dump: records, region table and range rule, the segment served to a stock-like receiver, the inventory, every refusal, the clock, 200,000 random steps in which no read leaves the open segment
        ctest('shell-codec',[FW/'tests/shell_codec_test.c',FW/'src/shell-v1/shell_codec.c',FW/'src/dump-v1/dump_codec.c'],FW/'src')   # the glasses shell's codec, shared with the phone: TSQ1/TSR1 records, carrier and envelope, the dump's CRC, every result code, the path assembler in and out of order, every path rule of SPEC-A 5 allowed and refused
        layout_step('dump-native')   # its stock side against stubs: gate, hook, jobs, page order and bounds
        layout_step('shell-native')   # the glasses shell against a stock model: TSQ: routing, the gate one condition at a time and its order, session, sequence, busy and a lost job, the lease, every command's bytes, paging and caps, every path refusal, reads only read-only
        run('shell-readonly-source',['python3','-I',FW/'tests/shell_readonly_test.py','--source-only'])   # the shell's sources: no write, remove, rename, mkdir, sync, mount or ioctl name, re_open once and only read-only, no edit into the shell (altered copies refused); the object rule runs in the gate's fw-build stage
        if args.tree_build:run('shell-image',['python3','-I',FW/'tests/shell_image_test.py','--built',args.tree_build,'--zip',args.tree_firmware or args.firmware])   # the linked module: every call of the shell on its read-only list, no indirect call, 0x40080000 its only peripheral address and loaded once, entered only at its message and its tick
        else:skip('shell-image','needs --tree-build (the gate passes its own build)')
        if args.tree_build:run('dump-image',['python3','-I',FW/'tests/dump_image_test.py','--built',args.tree_build,'--zip',args.tree_firmware or args.firmware])   # the linked module: every call and address constant of the dump is on the read-only list, no indirect call
        else:skip('dump-image','needs --tree-build (the gate passes its own build)')
        ctest('tmg24-media-codec',[FW/'tests/media_codec_test.c',FW/'src/media-v1/media_codec.c',FW/'src/media-v1/media_parse.c',FW/'src/media-v1/media_store.c',FW/'src/media-v1/media_uplink.c'],FW/'src')   # TMN1/TMQ1/TMR1 records and carriers, whole-value UTF-8, the AMS Entity Update parser, TMS1 banks, the uplink rate and join (pure code)
        ctest('tmg24-media-ams',[FW/'tests/media_ams_test.c',FW/'src/media-v1/media_ams.c',FW/'src/media-v1/media_hooks.c',FW/'src/media-v1/media_parse.c',FW/'src/media-v1/media_codec.c'],FW/'src',['-DTMA_HOST'])   # the ANCS table-word wrappers and AMS core under the ownership oracle: Service Changed, crossing operations, disconnect, C1 evidence, AMS absent, P4, a second link, not installed
        ctest('tmg24-media-stock',[FW/'tests/media_stock_test.c',FW/'src/media-v1/media_ams.c',FW/'src/media-v1/media_parse.c',FW/'src/media-v1/media_codec.c'],FW/'src')   # media_stock.c's GATT calls against stubs that write the stock stub's whole 28-byte find record: a short caller buffer fails under ASan
        layout_step('tmg24-media-native')   # the counter read (TMQ1 op 2, TMC1): one reply per page, read-only (block, AMS, uplink and switch file unchanged); install, off and anchor reasons; uplink counts
        # TMG25 TMQ1 op 3 against TMG24's codec: the git blobs of firmware/src/media-v1/media_codec.{c,h} (and ios-addon's copy) at
        # feat/tmg24 f8aaa049, never this tree's; its decoders must refuse every golden op 3 record (tests/media_op3_vectors.h).
        # The blobs are read inside the job, so a clone without them (a shallow one) fails this step by name.
        def op3_tmg24():
            codec=out/'tmg25-op3-tmg24-codec';codec.mkdir(parents=True,exist_ok=True)
            for blob,name in (('eece40c9533acbe0f4c8c862efe86cd94b7c0bdd','media_codec.c'),('a5d6481b0ccbe02588495cb740a98275a63b52c4','media_codec.h')):
                r=subprocess.run(['git','-C',ROOT,'cat-file','blob',blob],capture_output=True)
                if r.returncode:raise RuntimeError('TMG24 %s blob %s is not in this clone: %s'%(name,blob[:8],text(r.stderr).strip()))
                (codec/name).write_bytes(r.stdout)
            ctest('tmg25-op3-tmg24',[FW/'tests/media_op3_tmg24_test.c',codec/'media_codec.c'],codec,['-I',FW/'tests'])
        job('tmg25-op3-tmg24',op3_tmg24)
        if args.tree_build:run('tmg24-media-abi-image',['python3','-I',FW/'tests/media_abi_image_test.py','--zip',args.tree_firmware or args.firmware,'--built',args.tree_build])   # the discover wrapper forwards stock's fifth (stack) argument, decoded from the built AP image
        else:skip('tmg24-media-abi-image','needs --tree-build (the gate passes its fw-build)')
        run('tmg25-dnd-lottie',['python3','-I',FW/'tests/dnd_lottie_test.py','--stock',tree_stock])   # the Do Not Disturb overlay's lottie (tools/dnd_lottie.py --check): 60x60, 30 fps, 90 frames, 33 static shape layers of types stock's own overlay animation uses, lens-ramp colours, the moon = icon 07, the ring and its timeline, the ink inside band M, the include = the JSON; planted faults refused
        ctest('tmg25-dnd-overlay',[FW/'tests/dnd_overlay_test.c',FW/'src/dnd-v1/dnd_overlay.c',FW/'src/font-v1/font_test.c'],FW/'src',layout_steps.base_flags())   # the Do Not Disturb overlay hooks against stubbed stock and the real pixel tables: the lottie load stock's or ours by the guard (size = length + NUL), the refresh = the stock call, then on our overlay only each label in the 24 px pixel font iff its whole text is covered, centred on band B, the lottie at the top of band M; one or two lines in band B and the core; tft_text_covered on ASCII, CJK, misses, malformed and over-long text
        run('tmg25-dnd-coverage',['python3','-I',FW/'tests/dnd_coverage_test.py','--stock',tree_stock])   # stock's overlay text from the stock AP (keys by hash, tables from stock's language registration): every en-US and zh-CN character in our 24 px tables; the per-label font of every language, missing code points as U+XXXX, no text printed; dnd_overlay.c's covered-language list is exactly the fully covered languages
        run('tmg25-dnd-image',['python3','-I',FW/'tests/dnd_image_test.py','--zip',args.tree_firmware or args.firmware,'--stock',tree_stock]+(['--built',args.tree_build] if args.tree_build else []))   # the overlay's three call sites decoded from the built AP image, the enclosing stock functions and both callees pinned by hash and otherwise unchanged, dnd_refresh's first call the stock refresh, dnd_lottie_load's the guard and the pack loader, no other way into either hook
        run('tmg27-window-off-image',['python3','-I',FW/'tests/window_off_image_test.py','--zip',args.tree_firmware or args.firmware,'--stock',tree_stock])   # stock 1.0.7.22 switches the flash window off at every start: the start area, with the RAM code and its helpers, is stock byte for byte in the built AP; nine changed bytes refused
        ctest('tmg14-bth-motion',[FW/'tests/bth_motion_test.c'],FW/'bth-v1',['-I',FW/'src/lock-v1'])   # BTH head-motion body: windows, bars, 5 s rate (TIO_MOTION_SEEN_GAP_US), NaN prime at motion on, failed send
        ctest('p722-bth-motion-10722',[FW/'tests/bth_motion_test.c'],FW/'bth-v1',['-I',FW/'src/lock-v1','-DTD_STOCK_10722=1'])   # the same body on 1.0.7.22: batch at sp + 0xf8, and "on" clears the last-send time its uncleared RAM holds (state at the freed heap head, since TMG27)
        run('p722-bth-motion-asm',['python3','-I',FW/'tests/bth_motion_asm_test.py'])   # the rx stub as assembled (the C test above only models it): on both bases the stores at "motion on" are prev = NaN then the enable word, and on 1.0.7.22 the last-send time is zeroed before the enable store; five broken stubs fail it; and the motion hook runs the body only while that same enable word is nonzero
        run('tmg27-bth-block',['python3','-I',FW/'tests/bth_block_10722_test.py'])   # the 1.0.7.22 bth block's two literal edits make bth_state.h's homes (clear to trace ring A covers the enable word; heap starts above the last-send time and prev), and the lock offers head motion exactly when the tree has a bth block (build.py bth_module_flags)
        ctest('tmg4-text',[FW/'tests/tio_text_test.c',FW/'src/common-v1/tio_text.c'],FW/'src')
        ctest('tmg4-grid',[FW/'tests/focus_grid_test.c',FW/'src/focus-v1/focus_menu.c',FW/'src/common-v1/tio_text.c',FW/'src/menu-grid-v2/tile_config.c'],FW/'src')
        layout_step('tmg12-tile-model')
        layout_step('tmg12-tile-model-10611')
        layout_step('p722-tile-model-10722')   # version 3: the six module tiles only (stock 1.0.7.22)
        layout_step('tuner-tile-model')   # version 4: the same with the tuner as the seventh module tile
        ctest('tuner-tile-config',[FW/'tests/tile_config_test.c',FW/'src/menu-grid-v2/tile_config.c'],FW/'src',['-DTD_STOCK_10722=1','-DTIO_TUNER=1'])
        ctest('tmg12-tile-config-10611',[FW/'tests/tile_config_test.c',FW/'src/menu-grid-v2/tile_config.c'],FW/'src',['-DTD_STOCK_10611=1'])
        ctest('tmg12-menu-tiles-10611',[FW/'tests/menu_tiles_test.c'],FW/'src',['-DTD_STOCK_10611=1'])
        ctest('tmg12-grid-10611',[FW/'tests/focus_grid_test.c',FW/'src/focus-v1/focus_menu.c',FW/'src/common-v1/tio_text.c',FW/'src/menu-grid-v2/tile_config.c'],FW/'src',['-DTD_STOCK_10611=1'])
        ctest('p722-grid-10722',[FW/'tests/focus_grid_test.c',FW/'src/focus-v1/focus_menu.c',FW/'src/common-v1/tio_text.c',FW/'src/menu-grid-v2/tile_config.c'],FW/'src',['-DTD_STOCK_10722=1','-DTIO_TUNER=1'])   # the 1.0.7.22 Focus grid (port-1 step 4d): stock's own items from the list rule, ordered, with stock's label and image source, our six with our art and dots, grid layouts only
        ctest('p722-menu-records',[FW/'tests/menu_records_test.c'],FW/'src')   # menu_records.h (1.0.7.22 records hook, step 4c): ours by short-form id only, stock's records kept in order byte for byte, ours appended in order, exact block, refusals, no duplicate on a second append
        ctest('p722-focus-list',[FW/'tests/focus_list_test.c'],FW/'src')   # focus_list.h (1.0.7.22 grid list rule, step 4d RD3): reads only a whole list the records hook built; every mismatch stands the overlay down
        ctest('tmg12-timer-wrap-10611',[FW/'tests/timer_wrap_test.c',FW/'src/menu-grid-v2/tile_config.c',FW/'src/menu-grid-v2/menu_config.c'],FW/'src',['-DTD_STOCK_10611=1'])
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
        layout_step('tmg10-rebase-independent')
        run('tmg20-rebase-call-site',['python3','-I',FW/'tests/rebase_call_site_test.py'])   # both rebase tools refuse each call-site mutation, each by the check named for it; the site is an instruction start
        run('tmg23-rebase-raw-edit',['python3','-I',FW/'tests/rebase_raw_edit_test.py'])   # both rebase tools refuse each raw-edit mutation, each by the check named for it
        run('tmg23-new-only',['python3','-I',FW/'tests/new_only_test.py'])   # newOnly (1.0.6.11-only rows): build.py, the independent pin check and rebase_apply refuse each mutation; --write refuses
        run('p722-rebase-propose-10722',['python3','-I',FW/'tests/rebase_propose_10722_test.py'])   # the committed 1.0.6.11 to 1.0.7.22 table reproduces byte for byte; the moved rows, call and the set-aside off reject exactly their reviewed rows
        run('tmg20-rebase-propose',['python3','-I',FW/'tests/rebase_propose_test.py'])   # the committed table reproduces byte for byte; without addCallSites or addRawEdits only their rows differ, up to the anchors they give
        layout_step('tmg10-render-idle')
else:skip('tmg4-host',unselected('tmg4-host'))
# TMG9 bug 1: the REAL m8_hook_wheel (sliced from menu10.c) against a stock model transcribed from the disassembly; the TMG8 body must fail it.
seen.add('tmg9-wheel-hook')
if selected('tmg9-wheel-hook'):
    if args.layout_steps_done:layout_step('tmg9-wheel-hook')   # recorded as skipped
    else:
        with collect('tmg9-wheel-hook'):layout_step('tmg9-wheel-hook')
else:skip('tmg9-wheel-hook',unselected('tmg9-wheel-hook'))
# TMG9 detent D: caps bit 10, the D-carrying TMG2 SET (peer byte 2), D/50 in the menu record, the status pairing; rollback proven against copies of the TMG7/TMG8 decoders.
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
    # TMG27 + C41 join (tmg27(j1)): firmware/src keeps TMG27's bytes (a0ff1bb7, the bytes its image was built and tested from) and
    # ios-addon keeps C41's. These four firmware copies still differ from the phone's, so they are pinned to a0ff1bb7 by SHA-256
    # below: backup_word.{c,h} on the phone add C41's TD_BKR_TIME reason and the repeat functions (no wire change); diagnostics.{c,h}
    # hold the same code in another order (the wear word line and the refresh helpers, from the two lines' own patches). Every other
    # shared file is byte-identical and compared as shared.
    tmg27_copies={'diagnostics.c':'9376d0acab0323001a83aff9fa78ff00773aa616f09eba497f3de7540317378a','diagnostics.h':'010612df62b4f108e636530454484acef619277aa1c86bee7039ff5ce8add785',
                  'backup_word.c':'d680e4aca0bf4bb627f417d92236fd396b9f1a4aa49df42bac8895bc73118e17','backup_word.h':'79fdc4a47b3565a0b7a719cc6e98d63067430a7b3a71201e27da712742fd2b66'}
    for name in tmg27_copies:
        shared_exceptions[name]="firmware copy is TMG27's (a0ff1bb7, pinned below); the phone copy carries C41"
    def c_sources(root):
        found={}
        for path in root.rglob('*'):
            parts=path.relative_to(root).parts
            if path.suffix not in ('.c','.h') or not path.is_file() or 'build' in parts or 'PrivateBootstrap' in path.name:continue
            found.setdefault(path.name,[]).append(path)
        return found
    fw_sources,phone_sources=c_sources(FW),c_sources(P)
    common=sorted(set(fw_sources)&set(phone_sources))
    # These must exist on both sides; a missing copy must not pass as 'not shared'.
    required_shared=['tile_config.c','tile_config.h','lang_store.c','lang_store.h','diagnostics.c','diagnostics.h','command.h',
                     'knob_calibration.c','knob_calibration.h','lock_codec.c','lock_codec.h','battery_codec.c','battery_codec.h','media_codec.c','media_codec.h','backup_word.c','backup_word.h','dump_codec.c','dump_codec.h',
                     'shell_codec.c','shell_codec.h']
    missing=[n+' ('+side+')' for n in required_shared for side,found in (('firmware',fw_sources),('phone',phone_sources)) if n not in found]
    if missing:raise RuntimeError('required shared source missing: '+', '.join(missing))
    stale=sorted(set(shared_exceptions)-set(common))
    if stale:raise RuntimeError('shared-sources exception no longer on both sides, remove it: '+', '.join(stale))
    # The exception can't hide a firmware change: each of those firmware copies must still be a0ff1bb7's bytes.
    for name,want in tmg27_copies.items():
        if len(fw_sources[name])!=1:raise RuntimeError('shared source name is ambiguous: '+name)
        got=hashlib.sha256(fw_sources[name][0].read_bytes()).hexdigest()
        if got!=want:raise RuntimeError('firmware copy changed from TMG27 (a0ff1bb7): '+str(fw_sources[name][0].relative_to(ROOT))+' '+got)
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
    # This release's ZIP against its firmware-pins JSON and its stock base; the gate runs the full generator --check.
    with collect('pins'):
        run('pins',['python3','-I',FW/'tools/phone_pins.py','--verify',args.release,'--zip',args.firmware,'--dir',P])
        # The stock package against its own entry in the firmware-pins JSON (every member equal to the base's stock ZIP).
        if stock_label:run('pins-stock-package',['python3','-I',FW/'tools/phone_pins.py','--verify',args.release,'--package',stock_label,'--zip',stock_package,'--dir',P])
        # The generator itself, with this release's ZIP and the tree's ZIP (once when they are the same file); release ZIPs
        # not given here are read from $TURBO_INPUTS.
        zips=[args.firmware]+([args.tree_firmware] if args.tree_firmware and args.tree_firmware.resolve()!=args.firmware.resolve() else [])
        run('pins-generator',['python3','-I',FW/'tests/phone_pins_test.py',*zips])
        # Which releases may exist: 1.0.6.11 for 1021-full as before, 1.0.7.22 for 1037-full with RayNeo's own ZIP alone.
        run('pins-release-lines',['python3','-I',FW/'tests/phone_release_line_test.py'])
else:skip('pins',unselected('pins'))

test('host',['HostCompatibilityTests.m'])
test('feature-list',['tests/FeatureListTests.m','FeatureList.m'])   # the one list of feature names: 1.0.21 has all, 1.0.37 exactly the named ones, any other host none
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
# A trip belongs to the navigation service: it outlives the page and Turbo, ends only by End, another caller, arrival or lost location (each with its reason), offers the same frames, and nothing runs when idle.
test('navigation-service',['tests/NavigationServiceTests.m','NavigationService.m','NavigationTrace.m','NavigationGuidance.m','RoadMap.m','near_roads.c','RoadTiles.m','NativeNavigation.m','nav_runtime.c'],[],['-DTIO_MAPKIT_ENABLED=1','-DNSHomeDirectory=TIOTestHome','-framework','MapKit','-framework','CoreLocation'])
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
test('menu-layout',['MenuLayoutTests.m','MenuLayout.m','menu_config.c','tile_models.c','tile_model_v1.c','tile_model_v2.c','tile_model_v3.c','tile_model_v4.c','AppPresence.m'],extra=['-DTIO_TILE_GLASSES=1'])
test('glasses-known',['tests/GlassesKnownTests.m','GlassesKnown.m'])   # which glasses answered a tapped question: what creates, completes and deletes an entry, two pairs, a restart, damaged values
test('glasses-lock',['tests/GlassesLockTests.m','GlassesLock.m','lock_codec.c','AppPresence.m'])   # TLK:/TKA: through the shared codec, token exchange, caps bit 11, caps stale or refused while locked (seen glasses), first contact while locked (QUERY proves the lock), MOTION_ON refused, page model
test('battery-info',['tests/BatteryInfoTests.m','BatteryInfo.m','BatteryLog.m','battery_codec.c','AppPresence.m','../firmware/src/battery-v1/battery_service.c','../firmware/src/battery-v1/battery_hold.c','../firmware/src/battery-v1/battery_limit.c'])   # TBQ:/TBA: through the shared codec against the firmware services, scaling of every field, caps bits 12 to 14, paging, refusals, timeout, hold, limit
catalyst_test('menu-fast-turns-page',['tests/MenuFastTurnsPageTests.m','MenuLayout.m','menu_config.c','tile_models.c','tile_model_v1.c','tile_model_v2.c','tile_model_v3.c','tile_model_v4.c','MenuLens.m','MenuPicture.m','TDPhoneRun.m','TDPhoneStore.m','TDPhoneReply.m','command.c','diagnostics.c','backup_word.c','wear_word.c','knob_calibration.c','AppPresence.m','TIOScreenHold.m','TIODesign.m','TIOKit.m','TIOKitModel.m','Localization.m','TIOLanguage.m','TIOTextLanguage.m'],extra=['-DTIO_UI_PREVIEW=1','-DTIO_TILE_GLASSES=1','-framework','NaturalLanguage'])   # the Fast turns row of Menu and wheel with the real UIKit, about 20 s
catalyst_test('tile-order-page',['tests/TileOrderPageTests.m','MenuLayout.m','menu_config.c','tile_models.c','tile_model_v1.c','tile_model_v2.c','tile_model_v3.c','tile_model_v4.c','MenuLens.m','MenuPicture.m','TDPhoneRun.m','TDPhoneStore.m','TDPhoneReply.m','command.c','diagnostics.c','backup_word.c','wear_word.c','knob_calibration.c','AppPresence.m','TIOScreenHold.m','TIODesign.m','TIOKit.m','TIOKitModel.m','Localization.m','TIOLanguage.m','TIOTextLanguage.m'],extra=['-DTIO_UI_PREVIEW=1','-DTIO_TILE_GLASSES=1','-framework','NaturalLanguage'])   # Tile order and the menu picture with the real UIKit: the Tuner only for glasses with version 4
catalyst_test('text-size-row',['tests/TextSizeRowTests.m','MenuLayout.m','menu_config.c','tile_models.c','tile_model_v1.c','tile_model_v2.c','tile_model_v3.c','tile_model_v4.c','MenuLens.m','MenuPicture.m','TDPhoneRun.m','TDPhoneStore.m','TDPhoneReply.m','command.c','diagnostics.c','backup_word.c','wear_word.c','knob_calibration.c','AppPresence.m','TIOScreenHold.m','TIODesign.m','TIOKit.m','TIOKitModel.m','Localization.m','TIOLanguage.m','TIOTextLanguage.m'],extra=['-DTIO_TILE_GLASSES=1','-framework','NaturalLanguage'])   # the Text size row of the Glasses page and its list page
test('menu-lens',['tests/MenuLensTests.m','MenuLens.m'],extra=['-framework','CoreGraphics'])
test('menu-picture',['tests/MenuPictureTests.m','MenuPicture.m','MenuLens.m','tile_models.c','tile_model_v1.c','tile_model_v2.c','tile_model_v3.c','tile_model_v4.c'],[P],['-framework','CoreGraphics'])   # which tiles the picture may show for each Strix OS and tile version, and their names
test('tile-layout',['tests/TileLayoutTests.m','MenuLayout.m','menu_config.c','tile_models.c','tile_model_v1.c','tile_model_v2.c','tile_model_v3.c','tile_model_v4.c'],extra=['-DTIO_TILE_GLASSES=1'])
if selected('tile-layout'):
    run('tile-roundtrip',['python3','-I',P/'tests/tile_roundtrip.py',out/'tile-roundtrip'])
# All four phone models against the matching in-memory glasses.
test('tile-model',['tests/TileModelTests.m','MenuLayout.m','menu_config.c','tile_models.c','tile_model_v1.c','tile_model_v2.c','tile_model_v3.c','tile_model_v4.c'],extra=['-DTIO_TILE_GLASSES=1'])
test('apple-ai-core',['AppleAICoreTests.m','AppleAICore.m'])
test('no-network-turn',['tests/NoNetworkTurnTests.m','NoNetworkTurn.m','NoNetworkTurnHost.m','Core.m'],extra=['-framework','Network','-DTIO_NO_NETWORK_TESTING=1'])
test('catalog',['ResearchCatalogTests.m','ResearchCatalog.m','FeatureList.m'],[],['-framework','AppKit','-DTIO_MAPKIT_ENABLED=1','-DTIO_IMAGE_RX_LAB=1','-DTIO_DISPLAY_PHONE=1','-DTIO_DISPLAY_FLASH=1'])
test('research-catalog-apple',['ResearchCatalogTests.m','ResearchCatalog.m','FeatureList.m','AppleAICore.m'],[],['-framework','AppKit','-DTIO_MAPKIT_ENABLED=1','-DTIO_IMAGE_RX_LAB=1','-DTIO_DISPLAY_PHONE=1','-DTIO_DISPLAY_FLASH=1','-DTIO_APPLE_AI=1'])
test('music-compatibility',['tests/MusicCompatibilityTests.m','MusicBridge.m','TIOGlassesFileTransport.m','music.c','tests/diagnostic_stub.m'])
test('music-clock',['tests/MusicClockTests.m'])
test('music-lead',['tests/MusicLeadTests.m','music.c'])   # the lyrics lead: the stored setting's bounds, and the line picked with a moved position against moved rows, by the glasses' own music.c
test('music-lead-player',['tests/MusicLeadPlayerTests.m','MusicPlayer.m'],extra=['-I',P/'tests/shims','-framework','Security','-framework','CoreGraphics','-framework','ImageIO'])   # ... in the player on a recording bridge: which packets have the lead, and what a change of it asks for
test('music-lead-packets',['tests/MusicLeadPacketTests.m','MusicBridge.m'])   # ... in the real bridge's packets: no lead, today's bytes; a change is one CLOCK and no OPEN; nothing to a closed page
test('music-navigation',['tests/MusicNavigationTests.m','GlassesBench.m','card.c','MusicPlayer.m','MusicBridge.m','NativeNavigationUI.m','NativeNavigation.m','TNVTransport.m','TIOGlassesFileTransport.m','nav_runtime.c','music.c','MusicHTTP.m','MusicLyrics.m','MusicCover.m','CoverLookup.m','tests/diagnostic_stub.m'],extra=['-I',P/'tests/shims','-DNSHomeDirectory=TIOTestHome','-framework','Security','-framework','CoreGraphics','-framework','ImageIO'])
test('music-glasses-source',['tests/MusicGlassesSourceTests.m','MusicPlayer.m','MusicBridge.m','NativeNavigationUI.m','NativeNavigation.m','TNVTransport.m','TIOGlassesFileTransport.m','nav_runtime.c','music.c','MusicLyrics.m','MusicCover.m','CoverLookup.m','tests/diagnostic_stub.m'],extra=['-I',P/'tests/shims','-DNSHomeDirectory=TIOTestHome','-framework','Security','-framework','CoreGraphics','-framework','ImageIO'])   # music from any app: a duration sent after the title asks lrclib again with it; clock updates ask nothing
# Album covers for songs from the glasses (C38): the iTunes Search lookup's match rule, storefronts, request shape, caches and
# back-off on fixtures and a fake transport (no network); then the player's use of it and the bridge's one late cover per generation.
test('music-cover-lookup',['tests/CoverLookupTests.m','CoverLookup.m'],[P/'tests/fixtures/itunes'])
test('music-glasses-cover',['tests/MusicGlassesCoverTests.m','MusicPlayer.m','MusicBridge.m','NativeNavigationUI.m','NativeNavigation.m','TNVTransport.m','TIOGlassesFileTransport.m','nav_runtime.c','music.c','MusicLyrics.m','MusicCover.m','CoverLookup.m','tests/diagnostic_stub.m'],extra=['-I',P/'tests/shims','-DNSHomeDirectory=TIOTestHome','-framework','Security','-framework','CoreGraphics','-framework','ImageIO'])
# TMG25 controls on the Music page (C38): a glasses song's buttons through the real MusicPlayer.m on a faked remote link.
test('music-glasses-controls',['tests/MusicGlassesControlsTests.m','MusicPlayer.m','MediaRemote.m','media_codec.c','MusicBridge.m','NativeNavigationUI.m','NativeNavigation.m','TNVTransport.m','TIOGlassesFileTransport.m','nav_runtime.c','music.c','MusicLyrics.m','MusicCover.m','CoverLookup.m','tests/diagnostic_stub.m'],extra=['-I',P/'tests/shims','-DNSHomeDirectory=TIOTestHome','-framework','Security','-framework','CoreGraphics','-framework','ImageIO'])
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
# TMG25 controls (C38): the op 3 client on a fake transport (probe, support per link, one command out, a new request id each, every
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
test('media-feed-log',['tests/MediaFeedLogTests.m','MediaRuntime.m','MediaSwitch.m','MediaRemote.m','MediaFeed.m','media_codec.c'],extra=['-I',P/'tests/shims','-Wno-nullability-completeness','-framework','CoreGraphics','-DTIO_WIRE_LOG=1'])   # wire-log builds: the feed counters, the latch reason and the TMS: note, numbers only
seen.add('flash-dump-tool')
if selected('flash-dump-tool'):run('flash-dump-tool',['python3','-I',P.parent/'tools/flash-dump/tests.py'])   # the recovery backup check on images made there: complete, incomplete, absent, read error
seen.add('media-wirelog-tool')
if selected('media-wirelog-tool'):run('media-wirelog-tool',['python3','-I',P.parent/'tools/media-wirelog/tests.py'])   # the offline decoder for music records in wire-log captures, on fixtures from the codec's encoder
seen.add('media-caps')
if selected('media-caps'):
    # TMG24's status (build TMG6, caps TD_CAPS_TMG24) is taken by this tree's decoder and refused by the newest earlier phone
    # release's (git show app/cN:ios-addon/diagnostics.{c,h}, N < 37): C37 goes on the phone before TMG24 is flashed (M8).
    def _release(tag):
        m=re.fullmatch(r'app/c(\d+)',tag);return int(m[1]) if m else None
    _tags=subprocess.run(['git','-C',ROOT,'tag','-l','app/c*'],capture_output=True,text=True,check=True).stdout.split()
    _earlier=[t for t in sorted(_tags,key=lambda t:_release(t) or 0) if _release(t) is not None and _release(t)<37]
    if not _earlier:raise SystemExit('media-caps: no app/cN tag below c37 to compare with')
    earlier=_earlier[-1];earlier_dir=out/'media-caps-earlier';earlier_dir.mkdir(parents=True,exist_ok=True)
    for _name in ('diagnostics.c','diagnostics.h','knob_calibration.h'):
        (earlier_dir/_name).write_bytes(subprocess.run(['git','-C',ROOT,'show',earlier+':ios-addon/'+_name],capture_output=True,check=True).stdout)
    with collect('media-caps',lambda:'media-caps: PASS (this tree accepts a TMG24 status, '+earlier+' refuses it)'):
        ctest('media-caps-c37',[P/'tests/media_caps_test.c',P/'diagnostics.c'],P,['-DEXPECT_TMG24=1'])
        ctest('media-caps-'+earlier.replace('/','-'),[P/'tests/media_caps_test.c',earlier_dir/'diagnostics.c'],earlier_dir,['-DEXPECT_TMG24=0'])
else:skip('media-caps',unselected('media-caps'))
seen.add('backup-caps')
if selected('backup-caps'):
    # The backup status word (caps bit 17): this tree's decoder takes a bit-17 status, with and without the word, and the newest
    # earlier phone release's (git show app/cN:ios-addon/diagnostics.{c,h}, N < 39) refuses it, so the phone goes on before the
    # glasses. C39 is the first phone with this decoder: its own tag, and every later one, must not be taken for the comparison.
    def _release_n(tag):
        m=re.fullmatch(r'app/c(\d+)',tag);return int(m[1]) if m else None
    _app_tags=[t for t in subprocess.run(['git','-C',ROOT,'tag','-l','app/c*'],capture_output=True,text=True,check=True).stdout.split() if (_release_n(t) or 39)<39]
    if not _app_tags:raise SystemExit('backup-caps: no app/cN tag below c39 to compare with')
    released=max(_app_tags,key=_release_n);released_dir=out/'backup-caps-released';released_dir.mkdir(parents=True,exist_ok=True)
    for _name in ('diagnostics.c','diagnostics.h','knob_calibration.h'):
        (released_dir/_name).write_bytes(subprocess.run(['git','-C',ROOT,'show',released+':ios-addon/'+_name],capture_output=True,check=True).stdout)
    with collect('backup-caps',lambda:'backup-caps: PASS (this tree accepts a bit-17 status, '+released+' refuses it)'):
        ctest('backup-caps-this',[P/'tests/backup_caps_test.c',P/'diagnostics.c'],P,['-DEXPECT_BACKUP=1'])
        ctest('backup-caps-'+released.replace('/','-'),[P/'tests/backup_caps_test.c',released_dir/'diagnostics.c'],released_dir,['-DEXPECT_BACKUP=0'])
else:skip('backup-caps',unselected('backup-caps'))
seen.add('backup-repeat')
if selected('backup-repeat'):
    with collect('backup-repeat'):ctest('backup-repeat',[P/'tests/backup_repeat_test.c',P/'backup_word.c',P/'diagnostics.c'],P)   # C41 P5: Glasses runtime asks again when the glasses ran out of time (n = present + missing, eight questions at most)
else:skip('backup-repeat',unselected('backup-repeat'))
test('backup-refresh',['tests/BackupRefreshTests.m','TDPhoneRun.m','TDPhoneStore.m','TDPhoneReply.m','command.c','diagnostics.c','backup_word.c','wear_word.c','knob_calibration.c'],[P])   # the refresh state of the recovery backup: session, the copy line
test('runtime-status',['tests/TDRuntimeTests.m','TDPhoneRun.m','TDPhoneStore.m','TDPhoneReply.m','command.c','diagnostics.c','backup_word.c','wear_word.c','knob_calibration.c'])
# C40: the 1.0.37 host runs no features, and nothing of ours may go to the glasses by itself there. Each test runs twice: features
# off must give 0 calls (no reader called), features on the calls (readers) of the 1.0.21 host, so a test that cannot fail shows up.
# senders: the one switch, TIOProtocolPlugin, for every kind of message. reactions: the real music code answering the glasses.
# hook: the real connection hook and router, who reads what, and that the stock app's own traffic is never changed.
# runtime: the real Glasses runtime page: nothing on opening, one status question per tap, no other command.
# gate, known, closing (C41): features on, but glasses that no tapped question has made known get nothing (ProtocolContext.h); what opens and closes that.
test('features-off-senders',['tests/FeaturesOffSendersTests.m','ProtocolContext.m','GlassesKnown.m'],runs=[['off'],['on'],['gate']])
catalyst_test('senders-keep-nothing',['tests/SendersKeepNothingTests.m','ProtocolContext.m','GlassesKnown.m','A2UIProbe.m','A2UIProtocol.m','GlassesLogProbe.m','GlassesLogGate.m','GlassesLogContract.m','CrashRecord.m','SyslogPullUI.m','SyslogPull.m','TIODesign.m','TIOKit.m','TIOKitModel.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-framework','NaturalLanguage'],runs=[['off'],['on'],['gate']])   # A2UI, crash record and sensor log ask for the connection at each send
catalyst_test('features-off-reactions',['tests/FeaturesOffReactionsTests.m','ProtocolContext.m','GlassesKnown.m','MediaRuntime.m','MediaRemote.m','MediaSwitch.m','MediaFeed.m','media_codec.c','MusicPlayer.m','MusicBridge.m','music.c','MusicLyrics.m','MusicCover.m','CoverLookup.m','TIOGlassesFileTransport.m','TDPhoneBridge.m','TDPhoneRun.m','TDPhoneStore.m','TDPhoneReply.m','command.c','diagnostics.c','backup_word.c','wear_word.c','knob_calibration.c','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-framework','Security','-framework','CoreGraphics','-framework','ImageIO','-framework','NaturalLanguage'],runs=[['off'],['on'],['gate'],['known']])
catalyst_test('features-off-starters',['tests/FeaturesOffStartersTests.m','LanguageFlagRuntime.m','LanguageFlag.m','lang_flag.c','GlassesLockUI.m','GlassesLock.m','lock_codec.c','BatteryInfoUI.m','BatteryInfo.m','BatteryLog.m','battery_codec.c','AppPresence.m','TIOScreenHold.m','ProtocolContext.m','GlassesKnown.m','TIODesign.m','TIOKit.m','TIOKitModel.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-framework','NaturalLanguage'],runs=[['off'],['on'],['gate']])   # language, stay unlocked, charge limit and battery levels, with stored settings and nobody tapping
catalyst_test('features-off-hook',['tests/FeaturesOffHookTests.m','GlassesChannelHook.m','DisplayPhoneUI.m','ProtocolContext.m','GlassesKnown.m','GlassesLogContract.m','A2UIProtocol.m','DownloadOnlySafety.m','TIODesign.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-DTIO_DISPLAY_PHONE=1','-DTIO_IMAGE_RX_LAB=1','-DTIO_NATIVE_NAV=1','-DTIO_DISPLAY_FLASH=1','-framework','NaturalLanguage'],runs=[['off'],['on'],['gate']]+[['closing',what] for what in ('nothing','focus','navigation','music','app')])
catalyst_test('features-off-runtime',['tests/FeaturesOffRuntimeTests.m','TDPhoneUI.m','TDPhoneBridge.m','TDPhoneRun.m','TDPhoneStore.m','TDPhoneReply.m','TIOGlassesFileTransport.m','ProtocolContext.m','GlassesKnown.m','OTAWizardLook.m','OTAWizardModel.m','command.c','diagnostics.c','backup_word.c','wear_word.c','knob_calibration.c','TIODesign.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-framework','NaturalLanguage'],runs=[['off'],['on'],['gate'],['look']])
# installer: one installer reading from the tap to the answer, the real hook and router and the real reading together; features off only.
catalyst_test('features-off-installer',['tests/FeaturesOffInstallerTests.m','GlassesChannelHook.m','DisplayPhoneUI.m','ProtocolContext.m','GlassesKnown.m','DownloadOnlySafety.m','InstallerCheck.m','InstallerMark.m','FlashDump.m','FlashDumpUI.m','GlassesLogContract.m','A2UIProtocol.m','dump_codec.c','TDPhoneUI.m','TDPhoneBridge.m','TDPhoneRun.m','TDPhoneStore.m','TDPhoneReply.m','TIOGlassesFileTransport.m','command.c','diagnostics.c','backup_word.c','wear_word.c','knob_calibration.c','AppPresence.m','TIOScreenHold.m','TIOKit.m','TIOKitModel.m','TIODesign.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-DTIO_DISPLAY_PHONE=1','-DTIO_IMAGE_RX_LAB=1','-DTIO_NATIVE_NAV=1','-DTIO_DISPLAY_FLASH=1','-framework','NaturalLanguage'])
# The old tmg5-native-status run re-ran the frozen TMG5 copy of native_status_host_test.py; with one firmware tree it would repeat tmg4-native-status exactly, so it is dropped.
test('voice-tts',['VoiceTTSTests.m','VoiceTTSText.m'])
test('assistant-audio',['tests/AssistantAudioTests.m','AssistantAudioCore.c'])
test('hermes-turn',['tests/HermesTurnTests.m','HermesTurn.c'])
test('hermes-wire',['tests/HermesWireTests.m','HermesWire.m'])
test('hermes-client',['tests/HermesClientTests.m','HermesClient.m','HermesWire.m','HermesTurn.c'])
# The assistant is the first part of Addon.m. It is cut out here, so the test runs the lines the app has, without the pages after them.
_addon=(P/'Addon.m').read_text();_addon_end='// The Answer with choice that Test replies replaced'
if _addon.count(_addon_end)!=1:raise SystemExit('hermes-assistant: Addon.m must have this comment once: '+_addon_end)
(out/'addon-assistant.inc').write_text(_addon[:_addon.index(_addon_end)])
catalyst_test('hermes-assistant',['tests/HermesAssistantTests.m','HermesClient.m','HermesWire.m','HermesTurn.c','Core.m','WebSearch.m','TodoProtocol.m','BrightnessCodec.m','FeatureList.m','ResearchCatalog.m',
    'AppleAICore.m','NoNetworkTurn.m','NoNetworkTurnHost.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],
    extra=['-I',out,'-framework','Network','-framework','NaturalLanguage','-framework','Security','-DTIO_UI_PREVIEW=1','-DTIO_APPLE_AI=1'])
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
    # What a stock-only release must refuse: stock 1.0.6.11 and the tree's TMG build.
    refused=[release_stock]+([args.tree_firmware] if args.tree_firmware else [])
    if stock_only:test('archive',['tests/StockOnlyArchiveTests.m','ExperimentalOTA.m'],[args.firmware,root/'candidate',root/'stock',*refused],['-lz'])
    # C41-ARCHIVE (tests/Tmg1722ArchiveTests.m): both packages of a TMG + stock release on 1.0.7.22, each with its own target and versions.
    elif tmg1037:test('archive',['tests/Tmg1722ArchiveTests.m','ExperimentalOTA.m'],[args.firmware,stock_package,root/'candidate',root/'stock-package',release_stock],['-lz'])
    else:test('archive',['ExperimentalOTATests.m','ExperimentalOTA.m'],[args.firmware,stock_package],['-lz'])
    test('directory',['ExperimentalOTADirectoryTests.m','ExperimentalOTA.m'],[root/'candidate',root/'stock'],['-lz'])
    gate=['ExperimentalOTA.m','ExperimentalOTAFlash.m','ExperimentalOTAGuard.m']
    # C41-FLASH (tests/Tmg1722FlashTests.m): the gate's per-package checks for TMG27 and stock 1.0.7.22 on the 1.0.37 host.
    if tmg1037:test('flash',['tests/Tmg1722FlashTests.m',*gate,'ExperimentalOTAFeed.m'],[root/'candidate',root/'stock-package'],['-lz'])
    else:test('flash',['ExperimentalOTAFlashTests.m',*gate,'ExperimentalOTAFeed.m'],[root/'candidate',root/'stock'],['-lz'])
    # C41-FEED (tests/Tmg1722FeedTests.m): the feed of a TMG + stock release on 1.0.7.22: TMG27 offered only to glasses on 1.0.7.22, stock.
    feed_test,feed_argv=('tests/StockOnlyFeedTests.m',[args.firmware,*refused]) if stock_only else ('tests/Tmg1722FeedTests.m',[args.firmware,stock_package]) if tmg1037 else ('ExperimentalOTAFeedTests.m',[args.firmware,stock_package])
    test('feed',[feed_test,*gate,'ExperimentalOTAFeed.m'],feed_argv,['-lz','-DTIO_OTA_FEED_ARMING_ENABLED=1'])
    # The same feed test in a wire-log build: every update check and our reply reach the recorder by route, field names and sizes.
    test('feed-wirelog',[feed_test,*gate,'ExperimentalOTAFeed.m','WireLog.m','lock_codec.c','DownloadOnlySafety.m'],feed_argv,['-lz','-fmodules','-DTIO_OTA_FEED_ARMING_ENABLED=1','-DTIO_WIRE_LOG=1'])
    # The note about RayNeo's download folder, through the real recorder.
    test('folder-note-wirelog',['tests/FolderNoteLogTests.m','OTAWizardModel.m',*gate,'ExperimentalOTAFeed.m','WireLog.m','lock_codec.c','DownloadOnlySafety.m'],[],['-lz','-fmodules','-DTIO_WIRE_LOG=1'])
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
    # The wizard and the recorded sequence run on each full host (tests/FullHostFixture.h): on 1.0.21 with this release's TMG build, and
    # on 1.0.37 (-DTFH_HOST_1037=1) with stock 1.0.7.22, because authorization takes a release only on a host it was made for. When
    # another release is tested, that host gets the same pins from the real generator (tests/stock1722_pins.py), put in front of the tree's
    # FirmwarePins.h with -include; the release C40 itself uses its own block. release-host tries every pairing, and the release with no list or a wrong one.
    host_groups=('tmg4-wizard-1037','flash-sequence-1037','release-host','flash-gate-1722')
    pins_dir=out/'release-host-pins'
    # C41's flash-packages replays the derived stock 1.0.7.22 sequence (pins_dir/c40/flash-sequence.json) too.
    if any(selected(g) for g in host_groups) or tmg1037 and selected('flash-packages'):
        stock1722=args.stock_1722 or (Path(os.environ['TURBO_INPUTS'])/'stock-fw-1.0.7.22/Strix-OS-1.0.7.22-original.zip' if os.environ.get('TURBO_INPUTS') else None)
        if stock1722 is None or not stock1722.is_file():raise SystemExit('stock 1.0.7.22 ZIP not found: pass --stock-1722 or set TURBO_INPUTS ('+', '.join(host_groups)+' need it)')
        shutil.rmtree(pins_dir,ignore_errors=True)
        for name,names in (('c40',['1037-full']),('both',['1021-full','1037-full'])):
            subprocess.run(['python3','-I',str(P/'tests/stock1722_pins.py'),str(stock1722),str(pins_dir/name),*names],check=True,stdout=subprocess.DEVNULL)
        # This release's own pins with its host list emptied, left out, or not a list of names.
        tree_pins=(P/'FirmwarePins.h').read_text()
        # The test-only pins are the ones of the release C40, value by value, as long as releases.json lists it.
        made=[l for l in (pins_dir/'c40/FirmwarePins.h').read_text().splitlines() if l.startswith('#define TIO_FW_')]
        if 'c40' in releases:
            listed=re.split(r'(?m)^#(?:el)?if defined\(TIO_RELEASE_C40\)$',tree_pins)[1].split('\n#e',1)[0].strip().splitlines()
            if listed!=made or len(made)<10:raise RuntimeError("tests/stock1722_pins.py no longer makes C40's pins")
        own='1037' if release['hosts']==['1037-full'] else '1021'
        for name,line in (('empty','#define TIO_FW_HOSTS @[]'),('missing',''),('word','#define TIO_FW_HOSTS @"%s-full"'%own),('mixed','#define TIO_FW_HOSTS @[@"%s-full",@1]'%own),('near','#define TIO_FW_HOSTS @[@"%s",@"%s-full ",@"ios%s"]'%(own,own,own))):
            changed,found=re.subn('(?m)^#define TIO_FW_HOSTS .*$',lambda m:line,tree_pins)
            if not found:raise RuntimeError('FirmwarePins.h has no TIO_FW_HOSTS')
            (pins_dir/name).mkdir(parents=True);(pins_dir/name/'FirmwarePins.h').write_text(changed)
        # The 1.0.7.22 files, and a folder of the same names with one byte changed, for the wizard's folder check.
        for target in (root/'stock1722',root/'host-1037/stock'):
            with zipfile.ZipFile(stock1722) as z:z.extractall(target)
        with open(root/'host-1037/stock/nuttx_ap.bin','r+b') as f:f.seek(50);byte=f.read(1)[0]^1;f.seek(50);f.write(bytes([byte]))
    stock1722_pins=('-DTFH_HOST_1037=1',) if stock_only else ('-DTFH_HOST_1037=1','-include',pins_dir/'c40/FirmwarePins.h')
    full_hosts={'1021':((),root/'candidate',root,P/'tests/flash-sequence-1021.json',release_versions,(339,17076818)),
                '1037':(stock1722_pins,root/'stock1722',root/'host-1037',pins_dir/'c40/flash-sequence.json',['Strix OS 1.0.6.11'],(382,19006400))}
    # C41's wizard on the 1.0.37 host runs as for C40: C40's test-only pins, stock 1.0.7.22, glasses on 1.0.6.11 (C41's second package is
    # the same stock ZIP). The recorded stock 1.0.7.22 sequence (flash-sequence-1037) does the same. TMG27 at the guard and gate is covered
    # by the C41 forms of flash-packages, flash, feed and archive (tests/Tmg1722*Tests.m); the wizard's TMG27 flow on 1.0.7.22 is the
    # tmg4-wizard-1037-tmg27 run inside the same group (below).
    wizard_hosts=full_hosts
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
    for group,full_host in (('tmg4-wizard','1021'),('tmg4-wizard-1037','1037')):
        full_host,host_files,host_root,_sequence,host_versions,_totals=wizard_hosts[full_host]
        seen.add(group)
        if selected(group):
            # The full host (tests/FullHostFixture.h): the main image seam as in the guard groups.
            adapted=adapted_policy(group+'-policy.m','ExperimentalOTAFlash.m',{**flash_seams,'TIOHostMainImage()':'TMG4MainImage()'})
            with collect(group):
                built_wizard=run(group+'-build',flags+[P/'tests/TMG4WizardTests.m',P/'OTAWizardModel.m',P/'ExperimentalOTA.m',P/'ExperimentalOTAGuard.m',adapted,installer_check,P/'InstallerMark.m',P/'FlashDump.m',P/'GlassesLogContract.m',P/'A2UIProtocol.m',P/'dump_codec.c','-lz','-DTIO_DISPLAY_FLASH=1','-DTIO_OTA_FLASH_ENABLED=1',*full_host,'-o',out/group])
                for version in host_versions:
                    then(built_wizard,group+'-'+version[len('Strix OS '):],[out/group,host_files,host_root,version])
                # C41's own first package on the same host: TMG27 (root/'candidate') with the tree's C41 pins, for glasses that report
                # 1.0.7.22. tests/ReleasePolicy.h's TRP_C41_TMG27 branch: no installer reading, never "already runs", the grant bound to
                # its connection. The folder collision is RayNeo's own stock 1.0.7.22 download, unchanged, in the same folder name.
                if group=='tmg4-wizard-1037' and tmg1037:
                    tmg_root=root/'host-1037-tmg27'
                    if not (tmg_root/'stock').is_dir():shutil.copytree(root/'stock1722',tmg_root/'stock')
                    built_tmg=run(group+'-tmg27-build',flags+[P/'tests/TMG4WizardTests.m',P/'OTAWizardModel.m',P/'ExperimentalOTA.m',P/'ExperimentalOTAGuard.m',adapted,installer_check,P/'InstallerMark.m',P/'FlashDump.m',P/'GlassesLogContract.m',P/'A2UIProtocol.m',P/'dump_codec.c','-lz','-DTIO_DISPLAY_FLASH=1','-DTIO_OTA_FLASH_ENABLED=1','-DTFH_HOST_1037=1','-DTRP_C41_TMG27=1','-o',out/(group+'-tmg27')])
                    def tmg_pass(log,name=group+'-tmg27'):
                        if 'PASS real OTA wizard/gate' not in log:raise RuntimeError(name+' did not report PASS')
                    then(built_tmg,group+'-tmg27-1.0.7.22',[out/(group+'-tmg27'),root/'candidate',tmg_root,'Strix OS 1.0.7.22'],tmg_pass)
        else:skip(group,unselected(group))
    # C40: whose call it is, through the real hook, gate and wire log: on the marked 1.0.37 host and on the 1.0.21 host.
    if selected('features-off-origin'):
        origin_policy=adapted_policy('features-off-origin-policy.m','ExperimentalOTAFlash.m',{**flash_seams,'TIOHostMainImage()':'TMG4MainImage()'})
        catalyst_test('features-off-origin',['tests/FeaturesOffOriginTests.m','GlassesChannelHook.m','GlassesVersion.m','ProtocolContext.m','GlassesKnown.m','WireLog.m','lock_codec.c','WireLogUI.m','OwnWindow.m','HomeTabLayout.m','GlassesLogContract.m','A2UIProtocol.m','DownloadOnlySafety.m','ExperimentalOTA.m','ExperimentalOTAGuard.m',origin_policy,'TIODesign.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=[*release_define,'-DTIO_WIRE_LOG=1','-lz','-framework','NaturalLanguage'],runs=[['1037'],['1021']],library='tests/StockReply.m')
    else:skip('features-off-origin',unselected('features-off-origin'))
    # C41: Authorize asks every page of ours whether it is idle and makes none whose feature is off: the real gate, the real
    # TDPPhonePauseForOTA (its text from DisplayPhoneUI.m, which needs UIKit as a whole), music player, focus bridge and app bridge.
    if selected('features-off-authorize'):
        authorize_policy=adapted_policy('features-off-authorize-policy.m','ExperimentalOTAFlash.m',{**flash_seams,'TIOHostMainImage()':'TMG4MainImage()'})
        pause=re.findall(r'(?ms)^BOOL TDPPhonePauseForOTA\(void\)\{\n.*?^\}\n',(P/'DisplayPhoneUI.m').read_text())
        if len(pause)!=1:raise RuntimeError('DisplayPhoneUI.m: TDPPhonePauseForOTA not found once')
        (out/'pause_for_ota.inc').write_text(pause[0])
        test('features-off-authorize',['tests/FeaturesOffAuthorizeTests.m',authorize_policy,'ExperimentalOTA.m','ExperimentalOTAGuard.m','AppBridge.m','AppTransport.m','AppPackage.m','app.c','FocusBridge.m','focus.c','MusicPlayer.m','MusicBridge.m','music.c','TIOGlassesFileTransport.m','DisplayDiagnostics.m','display_carrier.c','display_client.c','display_runtime.c'],extra=['-I',P/'tests/shims','-I',out,'-DNSHomeDirectory=TIOTestHome','-DTIO_DISPLAY_PHONE=1','-DTIO_NATIVE_NAV=1','-DTIO_DISPLAY_FLASH=1','-DTIO_OTA_FLASH_ENABLED=1','-lz','-framework','Security','-framework','CoreGraphics','-framework','ImageIO'])
    else:skip('features-off-authorize',unselected('features-off-authorize'))
    # The 1.0.21 flash sequence recorded on 2026-11-15 (tests/flash-sequence-1021.json), replayed through the
    # same unchanged guard and gate on the full host with the slices cut from the host's firmware:
    # every frame allowed, stage 2, 339 slices and 17,076,818 bytes (1.0.7.22: 382 and 19,006,400); then each mutation in its own process
    # (stages 2 and 3 last until the app restarts), each refused.
    for group,full_host in (('flash-sequence-1021','1021'),('flash-sequence-1037','1037')):
        full_host,host_files,_root,sequence,_versions,totals=full_hosts[full_host]
        seen.add(group)
        if selected(group):
            adapted=adapted_policy(group+'-policy.m','ExperimentalOTAFlash.m',{**flash_seams,'TIOHostMainImage()':'TMG4MainImage()'})
            with collect(group,group+': PASS (replay, 11 mutations, and the hook protection in a flash and a non-flash build)'):
                built_sequence=run(group+'-build',flags+[P/'tests/FlashSequenceTests.m',P/'ExperimentalOTA.m',P/'ExperimentalOTAGuard.m',adapted,'-lz','-DTIO_DISPLAY_FLASH=1','-DTIO_OTA_FLASH_ENABLED=1',*full_host,'-o',out/group])
                for mode in ('replay','no-auth','mode','version','manifest','early-slice','flip','unpinned','past-end','device','expired','second-start'):
                    def sequence_check(log,mode=mode,group=group,totals=totals):
                        want='PASS flash sequence replay: ' if mode=='replay' else 'PASS flash sequence mutation '+mode+': refused'
                        if want not in log or (mode=='replay' and 'stage 2 reached, %d slices, %d bytes'%totals not in log):raise RuntimeError(group+'-'+mode+' did not report PASS')
                    then(built_sequence,group+'-'+mode,[out/group,host_files,root,sequence,mode],sequence_check)
                # The hook protection on its own refuses authorization: before the transport hook is ready, and in a
                # build without TIO_OTA_FLASH_ENABLED (same sources, that one define left out).
                built_noflash=run(group+'-noflash-build',flags+[P/'tests/FlashSequenceTests.m',P/'ExperimentalOTA.m',P/'ExperimentalOTAGuard.m',adapted,'-lz','-DTIO_DISPLAY_FLASH=1',*full_host,'-o',out/(group+'-noflash')])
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
    # C41: a release that lists 1.0.7.22 on glasses that run it, through the real gate and the page's model on the 1.0.37 host, with a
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
    # The two packages of the release (tests/FlashPackagesTests.m) through the same unchanged guard and gate with both
    # real ZIPs: the stock replay of the recorded sequence, cross refusals, sizes, selection changes, a fresh process,
    # and (with a test-only package table in a copy of ExperimentalOTA.m) the per-package version acceptance.
    # C39 on 1.0.21: both packages are on stock 1.0.6.11, which is refused on 1.0.37 (release-host). C41 has its own form on 1.0.37.
    for group,full_host in (('flash-packages',()),):
        seen.add(group)
        if selected(group) and tmg1037:
            # C41-PACKAGES (tests/Tmg1722PackagesTests.m): TMG27 and stock 1.0.7.22 on the 1.0.37 host (-DTFH_HOST_1037=1 is in flags) with
            # the release's own pins. The stock replay is the recorded sequence in the form tests/stock1722_pins.py derives for stock 1.0.7.22
            # (pins_dir/c40/flash-sequence.json, made above); its totals are computed here from the stock ZIP in that recorded file order.
            # The real table already gives each package its own versions (TMG27 1.0.7.22, stock 1.0.6.11 and 1.0.7.22): no test-only table.
            if not stock_label:raise RuntimeError(group+': release '+args.release+' has no stock package')
            sequence=pins_dir/'c40/flash-sequence.json'
            fixture=json.loads(sequence.read_text());slice_bytes=fixture['sliceBytes']
            with zipfile.ZipFile(stock_package) as z:sizes={i.filename:i.file_size for i in z.infolist()}
            names=[s['name'] for s in fixture['steps'] if s.get('type')==7]
            stock_slices=sum((sizes[n]+slice_bytes-1)//slice_bytes for n in names);stock_bytes=sum(sizes[n] for n in names)
            say(group+': stock 1.0.7.22 slices in the recorded order: %d slices, %d bytes'%(stock_slices,stock_bytes))
            adapted=adapted_policy(group+'-policy.m','ExperimentalOTAFlash.m',{**flash_seams,'TIOHostMainImage()':'TMG4MainImage()'})
            with collect(group,group+': PASS (C41 on 1.0.37: stock 1.0.7.22 replay %d slices %d bytes, cross refusals, sizes, selection changes, capture-time index check, fresh process, version per package)'%(stock_slices,stock_bytes)):
                built_packages=run(group+'-build',flags+[P/'tests/Tmg1722PackagesTests.m',P/'ExperimentalOTA.m',P/'ExperimentalOTAGuard.m',adapted,'-lz','-DTIO_DISPLAY_FLASH=1','-DTIO_OTA_FLASH_ENABLED=1','-o',out/group])
                base=[root/'candidate',root/'stock-package',root,sequence]
                for mode in ('fresh','stock-replay','tmg-stock-manifest','tmg-stock-slice','stock-tmg-manifest','stock-tmg-slice','size','select-stage1','select-stage2','select-stage3','index','version'):
                    def packages_check(log,mode=mode,group=group):
                        if 'PASS flash packages '+mode not in log:raise RuntimeError(group+'-'+mode+' did not report PASS')
                        if mode=='stock-replay' and ' %d slices, %d bytes'%(stock_slices,stock_bytes) not in log:raise RuntimeError(group+'-stock-replay: slice totals differ')
                    then(built_packages,group+'-'+mode,[out/group,*base,mode]+([str(stock_slices),str(stock_bytes)] if mode=='stock-replay' else []),packages_check)
        elif selected(group):
            if not stock_label:raise RuntimeError(group+': release '+args.release+' has no stock package')
            # The stock slice totals, computed here from the stock ZIP in the recorded file order (not written out by hand).
            fixture=json.loads((P/'tests/flash-sequence-1021.json').read_text());slice_bytes=fixture['sliceBytes']
            with zipfile.ZipFile(stock_package) as z:sizes={i.filename:i.file_size for i in z.infolist()}
            names=[s['name'] for s in fixture['steps'] if s.get('type')==7]
            stock_slices=sum((sizes[n]+slice_bytes-1)//slice_bytes for n in names);stock_bytes=sum(sizes[n] for n in names)
            say(group+': stock slices in the recorded order: %d slices, %d bytes'%(stock_slices,stock_bytes))
            adapted=adapted_policy(group+'-policy.m','ExperimentalOTAFlash.m',{**flash_seams,'TIOHostMainImage()':'TMG4MainImage()'})
            table=package_table(group)
            with collect(group,group+': PASS (stock replay %d slices %d bytes, cross refusals, sizes, selection changes, capture-time index check, fresh process, version per package)'%(stock_slices,stock_bytes)):
                built_packages=run(group+'-build',flags+[P/'tests/FlashPackagesTests.m',P/'ExperimentalOTA.m',P/'ExperimentalOTAGuard.m',adapted,'-lz','-DTIO_DISPLAY_FLASH=1','-DTIO_OTA_FLASH_ENABLED=1',*full_host,'-o',out/group])
                built_version=run(group+'-version-build',flags+[P/'tests/FlashPackagesTests.m',table,P/'ExperimentalOTAGuard.m',adapted,'-lz','-DTIO_DISPLAY_FLASH=1','-DTIO_OTA_FLASH_ENABLED=1',*full_host,'-DTIO_TEST_PACKAGE_TABLE=1','-o',out/(group+'-version')])
                base=[root/'candidate',root/'stock-package',root,P/'tests/flash-sequence-1021.json']
                for mode in ('fresh','stock-replay','tmg-stock-manifest','tmg-stock-slice','stock-tmg-manifest','stock-tmg-slice','size','select-stage1','select-stage2','select-stage3','index','version'):
                    binary=group+'-version' if mode=='version' else group
                    def packages_check(log,mode=mode,group=group):
                        if 'PASS flash packages '+mode not in log:raise RuntimeError(group+'-'+mode+' did not report PASS')
                        if mode=='stock-replay' and ' %d slices, %d bytes'%(stock_slices,stock_bytes) not in log:raise RuntimeError(group+'-stock-replay: slice totals differ')
                    then(built_version if mode=='version' else built_packages,group+'-'+mode,[out/binary,*base,mode]+([str(stock_slices),str(stock_bytes)] if mode=='stock-replay' else []),packages_check)
        else:skip(group,unselected(group))
    # Was the release made for the running host (tests/ReleaseHostTests.m)? This release on the hosts it lists and on the others, stock
    # 1.0.7.22 for 1.0.37 alone and for both, and this release with a broken list.
    seen.add('release-host')
    if selected('release-host'):
        adapted=adapted_policy('release-host-policy.m','ExperimentalOTAFlash.m',{**flash_seams,'TIOHostMainImage()':'TMG4MainImage()'})
        own_files=[root/'candidate']+([root/'stock-package'] if stock_label else [])
        cases=[('own',host,(host+'-full') in release['hosts'],own_files) for host in ('1021','1037')]
        # The test-only pins are for a run of another release; in a run of C40 'own' is the same release with its own pins.
        if not stock_only:cases+=[('c40','1037',True,[root/'stock1722']),('c40','1021',False,[root/'stock1722']),('both','1021',True,[root/'stock1722']),('both','1037',True,[root/'stock1722'])]
        cases+=[(name,'1037' if release['hosts']==['1037-full'] else '1021',False,own_files) for name in ('empty','missing','word','mixed','near')]
        with collect('release-host'):
            for pins_name,host,allowed,folders in cases:
                step='release-host-'+pins_name+'-'+host;want='allowed' if allowed else 'refused'
                extra=(['-DTFH_HOST_1037=1'] if host=='1037' else ['-UTFH_HOST_1037'])+(['-include',pins_dir/pins_name/'FirmwarePins.h'] if pins_name!='own' else [])
                built_host=run(step+'-build',flags+extra+[P/'tests/ReleaseHostTests.m',P/'ExperimentalOTA.m',P/'ExperimentalOTAGuard.m',adapted,'-lz','-DTIO_DISPLAY_FLASH=1','-DTIO_OTA_FLASH_ENABLED=1','-o',out/step])
                def host_check(log,step=step,want=want,host=host):
                    if 'PASS release host: ' not in log or 'on the full 1.0.%s host: %s, '%(host[2:],want) not in log:raise RuntimeError(step+' did not report '+want)
                then(built_host,step,[out/step,root,want,*folders],host_check)
    else:skip('release-host',unselected('release-host'))
    # The guard groups: the same unchanged flash policy and feed with fake host info. G1: the refusal
    # must not depend on build flags. Each test is built in every flag set below; every build must print
    # the same sweep, and that sweep must equal the group's pinned digest.
    # name: (defines, extra sources, flash build expected on the download-only host)
    phone_sources=[P/'DisplayPhoneTransport.m',P/'DisplayDiagnostics.m',P/'display_client.c',P/'display_carrier.c',P/'display_runtime.c']
    guard_configs={
        'full':(['-DTIO_DISPLAY_PHONE=1','-DTIO_DISPLAY_DIAGNOSTICS=1','-DTIO_DISPLAY_FLASH=1','-DTIO_OTA_FLASH_ENABLED=1'],phone_sources,True),
        'flash':(['-DTIO_DISPLAY_FLASH=1','-DTIO_OTA_FLASH_ENABLED=1'],[],True),
        'noflags':([],[],False),
        # Wire log on (tests/WireLogGuardHarness.h runs every guard call through the recorder): same digest required.
        'wire-full':(['-DTIO_DISPLAY_PHONE=1','-DTIO_DISPLAY_DIAGNOSTICS=1','-DTIO_DISPLAY_FLASH=1','-DTIO_OTA_FLASH_ENABLED=1','-DTIO_WIRE_LOG=1'],phone_sources+[P/'WireLog.m',P/'lock_codec.c'],True),
        'wire-noflags':(['-DTIO_WIRE_LOG=1'],[P/'WireLog.m',P/'lock_codec.c'],False),
    }
    # The pinned sweep digests. They hash only the allow/refuse verdicts (no host names), and were the
    # 1.0.11 groups' digests when C19 and C20 were checked against them; a change here is a change in
    # what the phone lets through and needs the owner's review. C21 re-pinned full-edge only: its arm
    # record cases are gone, its profile cases check the gate instead of the arm, and the duplicate-key
    # size queries now follow NSJSONSerialization (first value kept); full-guard is unchanged.
    # C41 re-pinned stock-teleprompter: the sweep gained the cases of the cleaned script copy, which passes on 1.0.37 only and
    # only below Library/Application Support. All earlier verdicts are the same.
    # The owner approved that change on 2026-12-16 ("teleprompter yes").
    GUARD_SWEEPS={
        'download-only':'3f0768f86139352f3eb36673f9eb043a745b8aec721b45a1236fd21ccf119956',
        'full-guard':'dcfa63fb841521a143e97f22585e91037e3469b6a74ce12f883ac1e6528bf29b',
        'full-edge':'1e2873f03455be22d574a839e9c7fe33a858a2fdeef57d85b11d1a24fd830335',
        'stock-teleprompter':'27ae17cd4eaf137602e9a5453528bf943a45e0d08e858a5f413a51f6fa560374',
    }
    # flash_on_for: per flag set, whether the flash path is compiled in on the tested host (default: the download-only host's).
    # host_name: the app version the log must name (None: the teleprompter test prints no host name).
    # host_defines: the fixture's host, for a host other than 1.0.21.
    # feed_seams: more substitutions for the feed (ExperimentalOTAFeed.m) of this group only.
    def guard_group(name,argv,want,test_file='tests/DownloadOnlyGuardTests.m',extra_seams=None,flash_on_for=None,host_name='1.0.21',host_defines=(),feed_seams=None):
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
                run(binary,[build(binary,flags+[P/test_file,P/'ExperimentalOTA.m',P/'ExperimentalOTAGuard.m',P/'DownloadOnlySafety.m',flash,feed,*sources,'-lz',*defines,*host_defines]),*argv])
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
    # Download-only 1.0.21/1 host (C19 onward): the business-9 refusal, flag-independent.
    seen.add('ios1021-download-guard')
    if selected('ios1021-download-guard'):
        with collect('ios1021-download-guard'):guard_group('ios1021-download-guard',[],GUARD_SWEEPS['download-only'])
    else:skip('ios1021-download-guard',unselected('ios1021-download-guard'))
    # RayNeo AI 1.0.37/557: the same refusal, the same pinned sweep. With the marker ios1037 it is a
    # full host (ios1037-full-guard); with the other host's marker it stays download-only.
    seen.add('ios1037-download-guard')
    if selected('ios1037-download-guard'):
        with collect('ios1037-download-guard'):guard_group('ios1037-download-guard',[],GUARD_SWEEPS['download-only'],host_name='1.0.37',host_defines=('-DTDH_HOST_1037=1',))
    else:skip('ios1037-download-guard',unselected('ios1037-download-guard'))
    # D5: the stock teleprompter sendFile allow-list, same unchanged policy and the same flag sets.
    seen.add('stock-teleprompter')
    if selected('stock-teleprompter'):
        # R3: the test sets the OTA gate stage through this seam.
        stage_seam={'static NSUInteger GateStage(void){return ':'NSUInteger TMG4StageOverride(void);\nstatic NSUInteger GateStage(void){if(TMG4StageOverride()!=NSUIntegerMax)return TMG4StageOverride();return '}
        with collect('stock-teleprompter'):guard_group('stock-teleprompter',[],GUARD_SWEEPS['stock-teleprompter'],'tests/StockTeleprompterSendTests.m',stage_seam,host_name=None)
    else:skip('stock-teleprompter',unselected('stock-teleprompter'))
    seen.add('stock-teleprompter-1037')
    if selected('stock-teleprompter-1037'):
        stage_seam={'static NSUInteger GateStage(void){return ':'NSUInteger TMG4StageOverride(void);\nstatic NSUInteger GateStage(void){if(TMG4StageOverride()!=NSUIntegerMax)return TMG4StageOverride();return '}
        with collect('stock-teleprompter-1037'):guard_group('stock-teleprompter-1037',[],GUARD_SWEEPS['stock-teleprompter'],'tests/StockTeleprompterSendTests.m',stage_seam,host_name=None,host_defines=('-DTFH_HOST_1037=1',))
    else:skip('stock-teleprompter-1037',unselected('stock-teleprompter-1037'))
    # Full hosts (ios1021, C20 onward; ios1037, C40, against the same two pins): every business-9 frame goes through the one flash gate in every
    # flag set, and at stage 0 its sweep is one pinned digest. With --app1021 and --app1037 the guard test
    # checks the real Runner too. The edge test covers profile marker near misses, raw-JSON size queries, frame, payload and
    # businessId shapes, and a record left by the retired arm step; known gaps print as XFAIL and abort as
    # XPASS once fixed. The authorized gate is run by tmg4-wizard and flash-sequence-1021.
    # The full-guard test also starts the feed as on the phone and checks that the C40 stops refuse the download
    # window (TIOBeginExperimentalOTAPreparation): its feed gets the route file check, port 0 and the home folder as seams.
    preparation_seams={'TIOOTARouteFileMatches(file,profile)':'TMG4RouteFileMatches(file,profile)','startOnPort:18794':'startOnPort:0','NSHomeDirectory()':'TMG4Home()'}
    for profile,app,full_host in (('ios1021',args.app1021,()),('ios1037',args.app1037,('-DTFH_HOST_1037=1',))):
        for name,test_file,real,want,feed_seams in ((profile+'-full-guard','tests/FullHostGuardTests.m',True,'full-guard',preparation_seams),(profile+'-full-edge','tests/FullHostEdgeTests.m',False,'full-edge',None)):
            seen.add(name)
            if selected(name):
                full_flash={config:'-DTIO_OTA_FLASH_ENABLED=1' in defines for config,(defines,_s,_f) in guard_configs.items()}
                with collect(name):guard_group(name,[app/'Runner',app/'Info.plist'] if real and app else [],GUARD_SWEEPS[want],test_file,None,full_flash,host_name='1.0.'+profile[5:],host_defines=full_host,feed_seams=feed_seams)
            else:skip(name,unselected(name))
    # The stock host apps whose identity test.py pins, one row per stock app: the values package.mjs HOST_PROFILES,
    # patch-route.mjs ROUTE_PROFILES, HostCompatibility.h and host-compatibility.mjs hold, which the host groups below
    # compare against both the real app and those files. 'packager' says whether package.mjs has a row
    # of that name (1.0.37 since C40).
    HOST_APPS={
        'ios1021':{'version':'1.0.21','build':'1','uuid':'74DA0780-DCF0-384F-9E84-1AC12F56CDF5',
            'pins':{'Runner':'9a226b80d3e32b1ec496f45cd51d46bdf5251650225cec99824d9a897f1dd1f2',
                'Frameworks/App.framework/App':'0a78cf75acdaf7b9d999cf27edd4ba7424640811e77cd309fc4c27fcb8c49273',
                'Frameworks/RayneoNet.framework/RayneoNet':'d8befe5f3144d21e4725bc27791c55954a210ee11e5738c197dbb1c18350bfa3',
                'Frameworks/Flutter.framework/Flutter':'4c16499adee04bf904f7795f98e983b9fb593fb93b607ca7941761c2949f0e9a'},
            'routes':[(b'/xrlauncherapi/v1/signApi/gray/upgrade',46796656),(b'/xrlauncherhwapi/v1/signApi/gray/upgrade',37435136)],
            'routeOutput':'cd8be91e82bdbc1c98b5dda4fa0d358b91a2187ea4571200760fac0c53cb7852','packager':True},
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
    # Each stock host app: its HOST_APPS pins (1.0.21: the same as package.mjs, which ios1021-download and ios1021
    # share), the Runner UUID, the route records at that host's offsets, and the download-only guard on the real Runner.
    for profile,app,host_defines in (('ios1021',args.app1021,()),('ios1037',args.app1037,('-DTDH_HOST_1037=1',))):
        name=profile+'-host';seen.add(name)
        if selected(name) and app:
            with collect(name):
                job(name+'-pins',lambda profile=profile,app=app:host_identity_checks(profile,app))
                guard_group(name,[app/'Runner',app/'Info.plist'],GUARD_SWEEPS['download-only'],host_name=HOST_APPS[profile]['version'],host_defines=host_defines)
        else:skip(name,'needs --app'+profile[3:] if not app else unselected(name))
    wait([f for _,f in jobs[mark:]])

for name,files in [('camera-link',['CameraLink.m','CameraProfiles.c']),('camera-image',['CameraImage.m']),('camera-capture',['CameraCapture.m'])]:
    main={'camera-link':'CameraLinkTests.m','camera-image':'CameraImageTests.m','camera-capture':'CameraCaptureTests.m'}[name]
    test(name,['camera-v1/'+main,'camera-v1/camera.c',*['camera-v1/'+f for f in files]],[],['-framework','CoreGraphics','-framework','AVFoundation'])
# WP0 step 6: previously orphaned tests.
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
    # With both apps, the 1.0.37 test also gets the patched 1.0.21 App, which it must refuse.
    if profile=='ios1037' and 'ios1021' in route_jobs:argv.append(out/'ota-host-1021-route/App');after.append(route_jobs['ios1021'])
    test(name,['OTAHost'+profile[3:]+'Tests.m'],argv,after=after)
seen.add('ota-host-1021')
if (selected('ota-host-1021')) and args.app1021:ota_host('ios1021',args.app1021)
else:skip('ota-host-1021','needs --app1021' if not args.app1021 else unselected('ota-host-1021'))
seen.add('ota-host-1037')
if (selected('ota-host-1037')) and args.app1037:ota_host('ios1037',args.app1037)
else:skip('ota-host-1037','needs --app1037' if not args.app1037 else unselected('ota-host-1037'))
# Every host method the addon hooks or calls, with its exact type encoding, in each stock host given.
seen.add('host-selectors')
selector_apps=[a for a in (args.app1021,args.app1037) if a]
if (selected('host-selectors')) and selector_apps:
    with collect('host-selectors'):run('host-selectors',['python3','-I',P/'tests/host_selectors.py',P,*selector_apps])
else:skip('host-selectors','needs --app1021 or --app1037' if not selector_apps else unselected('host-selectors'))
# The Bluetooth state words of the flash gate's link rule, against the ones each stock app builds.
seen.add('link-words')
if (selected('link-words')) and selector_apps:
    with collect('link-words'):run('link-words',['python3','-I',P/'tests/link_words.py',P,*selector_apps])
else:skip('link-words','needs --app1021 or --app1037' if not selector_apps else unselected('link-words'))

# WP0 step 7: previously orphaned tests.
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
catalyst_test('reminders-runtime',['tests/RemindersRuntimeTests.m','RemindersRuntime.m','RemindersSync.m','RemindersPage.m','RemindersModel.m','TodoCodec.m','TodoProtocol.m','ProtocolContext.m','GlassesKnown.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-framework','NaturalLanguage'])   # the switch and C41's gate around the rules of reminders-sync, about 8 s
restart_dir=out/'protocol-restart-dir'
if selected('protocol-restart'):
    import shutil
    shutil.rmtree(restart_dir,ignore_errors=True);restart_dir.mkdir()
test('glasses-version',['tests/GlassesVersionTests.m','GlassesVersion.m','ProtocolContext.m','GlassesKnown.m','ExperimentalOTA.m','ExperimentalOTAFlash.m','ExperimentalOTAGuard.m','ExperimentalOTAFeed.m'],[P],['-lz'])
test('protocol-restart',['ProtocolRestartTests.m', 'ProtocolContext.m','GlassesKnown.m', 'TodoProtocol.m'],argv=[],extra=['-fmodules', '-DNSHomeDirectory=TIOTestHome'],runs=[['write',restart_dir],['read',restart_dir]])
test('recording-exports',['RecordingExportsTests.m', 'RecordingExports.m'],argv=[],extra=['-fmodules'])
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
test('hometab',['HomeTabLayoutTests.m', 'HomeTabLayout.m'],argv=[],extra=['-fmodules'])
catalyst_test('hometab-button',['tests/HomeTabButtonTests.m','HomeTabBridge.m','OwnWindow.m','HomeTabLayout.m','FeatureList.m','TIODesign.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-framework','NaturalLanguage','-framework','QuartzCore'],runs=[['ios1037'],['ios1021']])   # the bridge without its tray (1.0.37, C39's settings stored): hides and shows the floating button, walks nothing, asks Flutter nothing, draws no bar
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
test('flash-dump',['tests/FlashDumpTests.m','FlashDump.m','InstallerMark.m','GlassesLogContract.m','A2UIProtocol.m','dump_codec.c']+['../firmware/src/dump-v1/dump_'+n+'.c' for n in ('core','list','proto','md5')],argv=[],extra=['-fmodules','-I',FW/'src/dump-v1'])   # against the firmware's own core: the order (file list and backup first), personal regions only with the owner's flag, no send without a tap, resume only on a tap, off after two drops, every digest, unreadable pages, a failed transfer, the table check; the installer mark: the rule, the exact requests, when the answer goes, every way it fails, beside a copy
test('crash-record',['CrashRecordTests.m', 'CrashRecord.m'],argv=[],extra=['-fmodules'])
catalyst_test('flash-dump-page',['tests/FlashDumpPageTests.m','FlashDumpUI.m','FlashDump.m','InstallerMark.m','InstallerCheck.m','GlassesLogContract.m','A2UIProtocol.m','dump_codec.c','SyslogPullUI.m','SyslogPull.m','AppPresence.m','TIOScreenHold.m','TIODesign.m','TIOKit.m','TIOKitModel.m','Localization.m','TIOLanguage.m','TIOTextLanguage.m'],argv=[P],extra=['-DTIO_UI_PREVIEW=1'])   # the Flash copy page with the real UIKit: the glasses answer between drawing and a tap; "Out of date" stays; no deletion without a new start; the Sensor log beside a copy
test('screen-hold',['tests/ScreenHoldTests.m','TIOScreenHold.m'],argv=[P])   # one counted hold for "keep the screen on", and no other writer of the flag
test('notif-report',['tests/NotifReportTests.m','NotifReport.m','NotifLedger.m'],argv=[P],extra=['-fmodules'])   # the rows, the latest lines and the copied text of Developer > Notification counts; installing the channel hook starts the counting
test('notif-ledger',['NotifLedgerTests.m', 'NotifLedger.m'],argv=[],extra=['-fmodules'])   # Future directions 2: the business 21 type 1 mirror ledger (lengths, scripts, delay, repeats; no text kept)
catalyst_test('glasses-shell-page',['tests/GlassesShellPageTests.m','GlassesShellUI.m','GlassesShellSend.m','GlassesShell.m','shell_codec.c','AppPresence.m','TIODesign.m','TIOKit.m','TIOKitModel.m','Localization.m','TIOLanguage.m','TIOTextLanguage.m'])   # Developer > Glasses shell with the real UIKit: the row's reason, the switch off until confirmed and stored, greyed commands without caps bit 22, a tap through the one sender under the feature's name, the output group, Save's 0600 file, the sender's stage 0 and TSQ: rules, other glasses' answers dropped, CLOSE when switched off
test('syslog-pull',['SyslogPullTests.m', 'SyslogPull.m'],argv=[],extra=['-fmodules'])
test('glasses-shell',['tests/GlassesShellTests.m','GlassesShell.m','shell_codec.c'],argv=[],extra=['-fmodules'])   # Developer > Glasses shell's model against made-up glasses on the shared codec: the stored switch off by default, every refusal before sending, OPEN/PATH/RUN paging to the last page or the cap, rising sequence numbers, 10 s per answer, other glasses' and stale answers dropped, SESSION once more, gate refusals, CLOSE after the open answer, log and peek32, the saved file's modes
test('wire-log',['WireLogTests.m', 'WireLog.m', 'lock_codec.c'],argv=[],extra=['-fmodules'])
test('wire-log-hook',['tests/WireLogHookTests.m','WireLog.m','lock_codec.c'],extra=['-fmodules','-DTIO_WIRE_LOG=1'],runs=[['both'],['plain'],['queue'],['none']])   # C41: the handler hook whole, in part and not at all: the automatic start still records, the REC pill and the Wire log page say incomplete unless both setters are replaced, and which handlers go unwrapped
catalyst_test('wire-log-flash-copy',['tests/WireLogFlashCopyTests.m','WireLogUI.m','OwnWindow.m','HomeTabLayout.m','WireLog.m','lock_codec.c','TIODesign.m','TIOLanguage.m','TIOTextLanguage.m','Localization.m'],extra=['-DTIO_WIRE_LOG=1','-lz','-framework','NaturalLanguage'])   # C41 (p5n): no recording starts while a flash copy runs
test('image-upload',['ImageUploadTests.m', 'ImageUpload.m'],argv=[],extra=['-fmodules', '-DTIO_IMAGE_RX_LAB=1', '-DTIO_IMAGE_RX_WIDE=1', '-framework', 'ImageIO', '-framework', 'CoreGraphics'])

# WP0 step 8: previously orphaned tests.
test('display-delta',['DisplayDeltaTests.m', 'DisplayDelta.c'],argv=[],extra=['-fmodules', '-DTIO_DISPLAY_PHONE=1', '-DTIO_DISPLAY_DIAGNOSTICS=1', '-DTIO_NATIVE_NAV=1', '-DTIO_IMAGE_RX_WIDE=1'])
test('display-diagnostics',['DisplayDiagnosticsTests.m', 'DisplayDiagnostics.m', 'display_carrier.c', 'display_runtime.c'],argv=[],extra=['-fmodules', '-DTIO_DISPLAY_PHONE=1', '-DTIO_DISPLAY_DIAGNOSTICS=1', '-DTIO_NATIVE_NAV=1', '-DTIO_IMAGE_RX_WIDE=1'])
test('display-navigation',['DisplayNavigationTests.m', 'DisplayNavigation.m', 'DisplayPhoneSession.m', 'DisplayReplyObserver.m', 'DisplayDiagnostics.m', 'display_carrier.c', 'display_client.c', 'display_runtime.c', 'DisplayDelta.c'],argv=[],extra=['-fmodules', '-DTIO_DISPLAY_PHONE=1', '-DTIO_DISPLAY_DIAGNOSTICS=1', '-DTIO_NATIVE_NAV=1', '-DTIO_IMAGE_RX_WIDE=1'])
test('display-reply-observer',['DisplayReplyObserverTests.m', 'DisplayReplyObserver.m', 'display_carrier.c', 'display_client.c', 'display_runtime.c'],argv=[],extra=['-fmodules', '-DTIO_DISPLAY_PHONE=1', '-DTIO_DISPLAY_DIAGNOSTICS=1', '-DTIO_NATIVE_NAV=1', '-DTIO_IMAGE_RX_WIDE=1'])
test('display-phone',['DisplayPhoneTests.m', 'DisplayPhoneSession.m', 'DisplayPhoneTransport.m', 'DisplayReplyObserver.m', 'DisplayDiagnostics.m', 'DisplayDelta.c', 'display_client.c', 'display_carrier.c', 'display_runtime.c'],argv=[],extra=['-fmodules', '-DTIO_DISPLAY_PHONE=1', '-DTIO_DISPLAY_DIAGNOSTICS=1', '-DTIO_NATIVE_NAV=1', '-DTIO_IMAGE_RX_WIDE=1'])
test('display-task-binding',['DisplayTaskBindingTests.m', 'DisplayPhoneSession.m', 'DisplayPhoneTransport.m', 'DisplayReplyObserver.m', 'DisplayDiagnostics.m', 'DisplayDelta.c', 'display_client.c', 'display_carrier.c', 'display_runtime.c'],argv=[],extra=['-fmodules', '-DTIO_DISPLAY_PHONE=1', '-DTIO_DISPLAY_DIAGNOSTICS=1', '-DTIO_NATIVE_NAV=1', '-DTIO_IMAGE_RX_WIDE=1'])
test('display-delta-session',['DisplayDeltaSessionTests.m', 'DisplayPhoneSession.m', 'DisplayPhoneTransport.m', 'DisplayReplyObserver.m', 'DisplayDiagnostics.m', 'DisplayDelta.c', 'display_client.c', 'display_carrier.c', 'display_runtime.c'],argv=[],extra=['-fmodules', '-DTIO_DISPLAY_PHONE=1', '-DTIO_DISPLAY_DIAGNOSTICS=1', '-DTIO_NATIVE_NAV=1', '-DTIO_IMAGE_RX_WIDE=1'])
test('display-frame-pacing',['DisplayFramePacingTests.m', 'DisplayPhoneSession.m', 'DisplayPhoneTransport.m', 'DisplayReplyObserver.m', 'DisplayDiagnostics.m', 'DisplayDelta.c', 'display_client.c', 'display_carrier.c', 'display_runtime.c'],argv=[],extra=['-fmodules', '-DTIO_DISPLAY_PHONE=1', '-DTIO_DISPLAY_DIAGNOSTICS=1', '-DTIO_NATIVE_NAV=1', '-DTIO_IMAGE_RX_WIDE=1'])

# UIKit Catalyst attempts failed on baseline; see manifest exclusion reasons.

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
