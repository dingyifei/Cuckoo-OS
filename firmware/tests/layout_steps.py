"""The firmware layout checks, as one table: the gate's fw-layout stage and test.py's tmg4-host group read it.

The gate's fw-layout stage runs every step, in order, and writes report.json in its --out directory:

  python3 -I firmware/tests/layout_steps.py --stock <stock ZIP of the tree's base> --out <new or empty directory> [--jobs N]

The steps are independent; --jobs N runs up to N at a time (default: TIO_JOBS, 8 when unset; --jobs 1 runs them one at a
time, in order). Each step's log prints in table order. After a failure no further step starts; the running ones finish.

Most steps also have a test.py name (TWIN). test.py runs those steps from this table under that name, unless the gate
passes --layout-steps-done <report.json>: then test.py checks that report (every step passed, on the same tree and the
same stock ZIP) and records each twin as skipped, with the reason. A direct test.py run still runs them all.

Each step writes <out>/<name>.log; a command step that takes --out gets <out>/<name>. A compiled step (ctest) is built
with the flags of test.py's ctest and must print PASS. A compiled step that includes stock_layout.h (directly or through
firmware_profile.h) takes the tree's base flags (BASE: tests/host_layout.py), never a base typed by hand; the module-owned
models that do not include it (the tile model) build each shape with its own define. Nothing here touches a device.
"""
from pathlib import Path
import argparse, concurrent.futures, importlib.util, json, os, subprocess, sys, threading, time

FW = Path(__file__).resolve().parents[1]
T = FW / 'tests'
TOOLS = FW / 'tools'
STOCK = object()   # placeholder: the stock ZIP of the tree's base
OUT = object()     # placeholder: this step's own output directory
SDK = FW.parent / 'dashboard-service'
BASE = object()    # placeholder (ctest defines): the tree's base flags, tests/host_layout.py flags()

def py(script, *argv):
    return {'kind': 'cmd', 'argv': ['python3', '-I', script, *argv]}

def ctest(files, include, defines=()):
    return {'kind': 'ctest', 'files': list(files), 'include': include, 'defines': list(defines)}

# (name, test.py twin or None, step). The order is the gate's.
STEPS = [
    ('stock_layout', 'tmg12-stock-layout', py(T / 'stock_layout_test.py', '--stock', STOCK)),
    ('layout_lint', 'tmg12-layout-lint', py(TOOLS / 'check_layout.py', FW)),
    ('layout_self_test', None, py(TOOLS / 'check_layout.py', '--self-test', FW)),
    ('macro_clash', None, py(T / 'macro_clash_test.py')),
    ('render_idle', 'tmg10-render-idle', py(T / 'render_idle_host_test.py', '--out', OUT)),
    ('native_ui', 'tmg4-native-ui', py(T / 'native_ui_host_test.py', '--out', OUT)),
    ('tile_picture', None, py(T / 'tile_picture_host_test.py', '--stock', STOCK, '--out', OUT)),   # stock's tile pictures shrunk for the menu, against a second writing
    ('native_status', 'tmg4-native-status', py(T / 'native_status_host_test.py', '--out', OUT)),
    ('native', 'tmg4-native', py(T / 'native_host_test.py', '--out', OUT)),
    # The board's stored layout over the real remote_native.c, in the device's form and in the emulator's with its trace.
    ('board_store_native', None, py(T / 'board_store_native_host_test.py', '--out', OUT)),
    # The twin is test.py's separate group tmg9-wheel-hook (in FIRMWARE_GROUPS), not a tmg4-host step.
    ('tmg9_wheel', 'tmg9-wheel-hook', py(T / 'tmg9_wheel_host_test.py', '--out', OUT)),
    ('menu_tail', 'tmg12-menu-tail', py(T / 'menu_tail_host_test.py', '--out', OUT)),
    ('nav_service', 'tmg12-nav-service', py(T / 'nav_service_host_test.py', '--out', OUT)),
    ('unarmed_services', 'tmg12-unarmed-services', py(T / 'unarmed_services_host_test.py', '--out', OUT)),
    ('native_light', 'tmg12-native-light', py(T / 'native_light_host_test.py', '--stock', STOCK, '--out', OUT)),   # bucket edges read from the stock image
    # The display's own parts: the still picture's player, the picture's check and staging, and the receiver of the display packets.
    ('still', None, ctest([FW / 'src/animation-runtime-v1' / f for f in ('still_test.c', 'animation.c')], FW / 'src')),
    ('menu8_renderer', None, ctest([FW / 'src' / f for f in ('menu8-renderer.test.c', 'menu8-renderer.c')], FW / 'src', [BASE])),
    ('display_runtime', None, ctest([FW / 'src/display-runtime-v1' / f for f in ('display_runtime_test.c', 'display_runtime.c', 'display_carrier.c', 'display_client.c')], FW / 'src', [BASE])),
    ('native_display', 'tmg12-native-display', py(T / 'native_display_host_test.py', '--out', OUT)),
    ('tio_tokens', None, py(T / 'tio_tokens_test.py', '--out', OUT)),
    # The battery read-only rule's link.ld and register-table checks (the object check, which compiles, runs in the
    # firmware-only gate's fw-build stage).
    ('battery_readonly', None, py(Path(__file__).resolve(), '--battery-readonly-static')),
    ('stock_abi', 'tmg4-stock-abi', py(T / 'stock_abi_test.py', '--stock', STOCK)),
    # Stock's runtime stays intact: no edit, Entry trampoline or RAM address of the tree in the surveyed windows of the
    # app-package loader, the business-0x18 UI service and RNLink, no hooked function reachable from them by direct
    # calls, and no stock branch into a patched range. The windows are kept per base in the test.
    ('stock_runtime', None, py(T / 'stock_runtime_test.py', '--stock', STOCK)),
    ('stock_base', 'tmg10-stock-base', py(T / 'stock_base_test.py')),   # labels from stockBase, mixed cores refused, tree on one base
    # What build.py's build() and audit() refuse, on a made-up stock release, and what the fw-rebase stage's own command refuses.
    ('build_audit', None, py(T / 'build_audit_test.py')),
    ('rebase_check', None, py(T / 'rebase_check_test.py', '--stock', STOCK)),
    ('check_kept', 'tmg4-kept', py(TOOLS / 'check_kept.py', FW / 'baseline/kept', FW)),
    ('check_cjk', 'tmg4-cjk', py(TOOLS / 'check_cjk.py', FW)),
    ('remote_app_name', None, py(T / 'remote_app_name_test.py', '--stock', STOCK)),
    # The dashboard: its rule tests one by one (test.py's tmg23-board-v2 runs the module as a whole), and the apps it opens by name.
    ('board_rules', None, py(T / 'board_v2_rules_host_test.py', '--out', OUT)),
    ('board_launch_names', None, py(T / 'board_v2_launch_names_test.py', '--stock', STOCK)),
    # The board's records and the phone's data frames as tools/board_record.py writes them, decoded by code of the test's own and by the firmware's decoders.
    ('board_record_data', None, py(T / 'board_record_data_test.py')),
    ('grid_label_stock', None, py(T / 'grid_label_stock_test.py', '--stock', STOCK)),
    # The tile model as this tree compiles it: the module tiles on 1.0.7.22, the tuner included (version 4).
    ('tile_model_tuner', 'tuner-tile-model', ctest([T / 'tile_model_test.c', FW / 'src/menu-grid-v2/tile_config.c'], FW / 'src', ['-DTD_STOCK_10722=1', '-DTIO_TUNER=1'])),
    # Module models against stubbed stock, compiled with the tree's base flags (they include stock_layout.h through
    # firmware_profile.h). test.py's tmg4-host group runs them under their twin names; the comments there say what each covers.
    ('lock_native', 'tmg13-lock-native', ctest([T / 'lock_native_test.c', *(FW / 'src/lock-v1' / f for f in ('lock_view.c', 'lock_core.c', 'lock_service.c', 'lock_store.c', 'lock_codec.c')), FW / 'src/common-v1/tio_text.c'], FW / 'src', [BASE])),
    ('battery_native', 'tmg18-battery-native', ctest([T / 'battery_native_test.c', *(FW / 'src/battery-v1' / f for f in ('battery_codec.c', 'battery_service.c', 'battery_hold.c', 'battery_limit.c'))], FW / 'src', [BASE])),
    ('font_install', 'tmg21-font-install', ctest([T / 'font_install_test.c', FW / 'src/font-v1/font_test.c'], FW / 'src', [BASE])),
    ('font_install_stock16', None, ctest([T / 'font_install_test.c', FW / 'src/font-v1/font_test.c'], FW / 'src', [BASE, '-DTIO_STOCK16_PIXEL=0'])),   # 16 px stays RayNeo's at Medium
    ('page_fonts', None, py(T / 'page_fonts_test.py', '--out', OUT)),   # every label of our pages in a pixel font, but for the large labels that keep stock's
    ('lock_pin_font', 'tmg27-lock-pin-font', ctest([T / 'lock_pin_font_test.c', *(FW / 'src/lock-v1' / f for f in ('lock_view.c', 'lock_core.c', 'lock_service.c', 'lock_store.c', 'lock_codec.c')), FW / 'src/navigation-runtime-v1/nav_lvgl.c', FW / 'src/common-v1/tio_text.c', FW / 'src/font-v1/font_test.c'], FW / 'src', [BASE])),
    ('notif_card', 'tmg23-notif-card', ctest([T / 'notif_card_test.c', FW / 'src/notif-v1/notif_card.c', FW / 'src/font-v1/font_test.c'], FW / 'src', [BASE])),
    ('notif_lock_slot', 'tmg23-notif-lock-slot', ctest([T / 'notif_lock_slot_test.c', FW / 'src/notif-v1/notif_card.c', FW / 'src/font-v1/font_test.c', *(FW / 'src/lock-v1' / f for f in ('lock_view.c', 'lock_core.c', 'lock_service.c', 'lock_store.c', 'lock_codec.c')), FW / 'src/common-v1/tio_text.c'], FW / 'src', [BASE])),
    ('notif_geom', 'tmg23-notif-geom', ctest([T / 'notif_geom_test.c', FW / 'src/notif-v1/notif_geom.c'], FW / 'src', [BASE])),
    ('notif_held_slot', 'tmg23-notif-held-slot', ctest([T / 'notif_held_slot_test.c', *(FW / 'src/lock-v1' / f for f in ('lock_view.c', 'lock_core.c', 'lock_service.c', 'lock_store.c', 'lock_codec.c')), FW / 'src/common-v1/tio_text.c'], FW / 'src', [BASE])),
    ('notif_gone', 'tmg27-notif-gone', ctest([T / 'notif_gone_test.c', FW / 'src/notif-v1/notif_gone.c'], FW / 'src', [BASE])),
    ('media_native', 'tmg24-media-native', ctest([T / 'media_native_test.c', *(FW / 'src/media-v1' / f for f in ('media_ams.c', 'media_codec.c', 'media_store.c', 'media_uplink.c', 'media_parse.c'))], FW / 'src', [BASE])),
    ('media_song', None, ctest([T / 'media_song_test.c', *(FW / 'src/media-v1' / f for f in ('media_ams.c', 'media_parse.c', 'media_codec.c'))], FW / 'src')),   # which song the dashboard shows, on the real AMS core
    ('dump_native', 'dump-native', ctest([T / 'dump_native_test.c', *(FW / 'src/dump-v1' / ('dump_%s.c' % n) for n in ('codec', 'proto', 'md5', 'core', 'list', 'shot'))], FW / 'src', ['-I', FW / 'src/dump-v1', BASE])),
    ('shot_stock', None, py(T / 'shot_stock_test.py', '--stock', STOCK, '--out', OUT)),   # the screenshot's addresses, and its choice of buffer against stock's own display capture, run from the image
    ('shell_native', 'shell-native', ctest([T / 'shell_native_test.c', *(FW / 'src/shell-v1' / ('shell_%s.c' % n) for n in ('core', 'codec'))], FW / 'src', [BASE])),
    # The same with a release label, as build.py compiles it: the version command names it, and stock's version stays the four-part base.
    ('shell_native_label', None, ctest([T / 'shell_native_test.c', *(FW / 'src/shell-v1' / ('shell_%s.c' % n) for n in ('core', 'codec'))], FW / 'src', [BASE, '-DTIO_RELEASE_LABEL="1.0.7.22.1"'])),
    ('shell_core', None, ctest([T / 'shell_core_test.c', FW / 'src/shell-v1/shell_codec.c', FW / 'src/recovery-v1/storage.c'], FW / 'src', [BASE])),   # brstate's paths against storage.c's rs_path
    # The backup refresh, which replaces the recovery backup after a confirmed update: its core, a model of the flow and the
    # store, its cost, the hooks, the target adapters and its log lines on the host; and the stock addresses it depends on.
    ('recovery_refresh', None, {'kind': 'cmd', 'argv': ['bash', T / 'recovery-emu/test.sh', '--host', OUT]}),
    ('recovery_abi', None, py(FW.parent / 'firmware-research/recovery-10722/verify_abi.py', STOCK)),
    # The recorder list guard against stand-ins, and one broken copy of it per rule, each of which must fail.
    ('rec_guard', None, py(T / 'rec_guard_host_test.py', '--out', OUT)),
    # The mini-app runtime under the developer SDK's own native drivers (dashboard-service/tests/native), by the two tests of the SDK's
    # workflow that build them, so a changed signature of the runtime fails in this local step, sdk_native. test.py's sdk-phone runs those
    # of the phone's sources. No network, no uv: pytest,
    # jsonschema and node of the host.
    ('sdk_native', None, {'kind': 'cmd', 'argv': ['python3', '-I', '-B', '-m', 'pytest', '-q', '-p', 'no:cacheprovider', '-c', SDK / 'pyproject.toml', '-o', 'pythonpath=.',
                                                  '--basetemp', OUT, SDK / 'tests/test_native_app.py', SDK / 'tests/test_app_examples.py']}),
]
NAMES = [name for name, _twin, _step in STEPS]
TWINS = {twin: (name, step) for name, twin, step in STEPS if twin}
assert len(set(NAMES)) == len(NAMES) and len(TWINS) == sum(1 for _n, twin, _s in STEPS if twin), 'duplicate step name'

def command(step, stock, out):
    """The argv of a command step, with the stock ZIP and the step's output directory filled in."""
    return [str(stock) if a is STOCK else str(out) if a is OUT else str(a) for a in step['argv']]

def base_flags():
    """The tree's base flags: tests/host_layout.py flags() (build.py's TD_STOCK_* defines, -include firmware_profile.h)."""
    spec = importlib.util.spec_from_file_location('layout_steps_host_layout', T / 'host_layout.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.flags()

def defines(step):
    """The defines of a ctest step, with BASE replaced by the tree's base flags."""
    out = []
    for flag in step['defines']:
        out.extend(base_flags() if flag is BASE else [str(flag)])
    return out

def ctest_build(step, binary):
    """The compile argv of a ctest step; the same flags as test.py's ctest."""
    return ['xcrun', 'clang', '-std=c11', '-O1', '-g', '-Wall', '-Wextra', '-fsanitize=address,undefined',
            *defines(step), '-I', str(step['include']), *map(str, step['files']), '-o', str(binary)]

def run_step(name, step, stock, out):
    """Runs one step; returns (passed, log text)."""
    log = []
    def call(argv):
        r = subprocess.run(argv, capture_output=True, text=True)
        log.append('$ ' + ' '.join(argv) + '\n' + r.stdout + r.stderr)
        return r.returncode == 0, r.stdout + r.stderr
    if step['kind'] == 'cmd':
        ok, _text = call(command(step, stock, out / name))
    else:
        ok, _text = call(ctest_build(step, out / name))
        if ok:
            ok, text = call([str(out / name)])
            if ok and 'PASS' not in text:
                log.append(name + ' did not report PASS\n')
                ok = False
    return ok, ''.join(log)

def static_battery_readonly():
    spec = importlib.util.spec_from_file_location('battery_readonly_test', T / 'battery_readonly_test.py')
    test = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(test)
    print('PASS battery read-only (link.ld, registers, patches): %d link.ld symbols, none of %d gauge write-path entries; '
          '%d registers, no 0x60; %d limit registers; driver edit %s; report edit %s'
          % (test.check_link(), len(test.FORBIDDEN), test.check_registers(), test.check_limit_registers(),
             test.check_hold_patch(), test.check_report_patch()))

def read_report(path, stock):
    """The steps a gate report proves passed on this tree with this stock ZIP; raises SystemExit otherwise."""
    try:
        report = json.loads(Path(path).read_text())
    except (OSError, ValueError) as error:
        raise SystemExit('--layout-steps-done: cannot read %s: %s' % (path, error))
    if report.get('passed') is not True:
        raise SystemExit('--layout-steps-done: %s did not pass' % path)
    if report.get('fw') != str(FW):
        raise SystemExit('--layout-steps-done: %s is for another tree (%s)' % (path, report.get('fw')))
    if report.get('stock') != str(Path(stock).resolve()):
        raise SystemExit('--layout-steps-done: %s used another stock ZIP (%s)' % (path, report.get('stock')))
    passed = {s['name'] for s in report.get('steps', []) if s.get('status') == 'PASS'}
    missing = [name for name in NAMES if name not in passed]
    if missing:
        raise SystemExit('--layout-steps-done: %s lacks a pass of %s' % (path, ', '.join(missing)))
    return passed

def main():
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('--stock', type=Path, help="the stock ZIP of the tree's base")
    parser.add_argument('--out', type=Path, help='a new or empty directory for the logs, outputs and report.json')
    parser.add_argument('--jobs', type=int, default=int(os.environ.get('TIO_JOBS') or 8), help='steps at a time (default: TIO_JOBS, or 8)')
    parser.add_argument('--battery-readonly-static', action='store_true', help=argparse.SUPPRESS)
    args = parser.parse_args()
    if args.battery_readonly_static:
        static_battery_readonly()
        return
    if args.stock is None or args.out is None:
        parser.error('--stock and --out are required')
    stock = args.stock.resolve()
    if not stock.is_file():
        raise SystemExit('stock ZIP not found: %s' % stock)
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    if any(out.iterdir()):
        raise SystemExit('--out must be new or empty: %s' % out)
    report = {'passed': False, 'fw': str(FW), 'stock': str(stock), 'steps': [], 'deviceIO': False}
    def write_report():
        (out / 'report.json').write_text(json.dumps(report, indent=2) + '\n')
    started = time.monotonic()
    failed = threading.Event()
    def task(name, step):
        if failed.is_set():
            return None   # not started: an earlier step failed
        begin = time.monotonic()
        ok, log = run_step(name, step, stock, out)
        (out / (name + '.log')).write_text(log)
        if not ok:
            failed.set()
        return ok, log, round(time.monotonic() - begin, 3)
    with concurrent.futures.ThreadPoolExecutor(max(1, args.jobs)) as pool:
        futures = [pool.submit(task, name, step) for name, _twin, step in STEPS]
        for (name, twin, _step), future in zip(STEPS, futures):
            result = future.result()
            if result is None:
                report['steps'].append({'name': name, 'twin': twin, 'status': 'NOT RUN'})
                continue
            ok, log, seconds = result
            report['steps'].append({'name': name, 'twin': twin, 'status': 'PASS' if ok else 'FAIL', 'seconds': seconds})
            sys.stdout.write(log)
            print('%s: %s (%.1f s)' % (name, 'PASS' if ok else 'FAIL', seconds), flush=True)
    report['jobs'] = max(1, args.jobs)
    report['seconds'] = round(time.monotonic() - started, 3)
    bad = [s['name'] for s in report['steps'] if s['status'] == 'FAIL']
    if bad:
        report['failedStep'] = bad[0]
        report['failedSteps'] = bad
        write_report()
        raise SystemExit('layout steps failed: %s (logs %s)' % (', '.join(bad), ', '.join(str(out / (n + '.log')) for n in bad)))
    report['passed'] = True
    write_report()
    print('layout steps: PASS (%d steps, %d at a time, %.1f s)' % (len(STEPS), report['jobs'], report['seconds']))

if __name__ == '__main__':
    main()
