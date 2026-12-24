#!/usr/bin/env python3
"""No label of our own pages falls back to RayNeo's smooth font unnoticed.

1. tests/page_fonts_test.c draws our pages with the real widgets and fonts and checks the font of every label.
2. DRAWN and OTHER list every place in src/ (*.c, *.h and *.inc) that asks for a font or makes a label through the widget tables, per file. A new one fails until its page is
   drawn in page_fonts_test.c (or its file says below why it needs no page there) and the count here is raised.

usage: python3 -I firmware/tests/page_fonts_test.py --out <folder for the binary> [--src <another src folder>]
"""
import argparse
import importlib.util
import pathlib
import re
import subprocess
import sys

FW = pathlib.Path(__file__).resolve().parents[1]
T = FW / 'tests'
SITE = re.compile(r'\b(?:tft_\w*font\w*|menu_font|app_font_get|(?:\w+(?:\.|->))+label)\s*\(')
DRAWN = {   # drawn in page_fonts_test.c
    'focus-v1/focus_menu.c': 7, 'focus-v1/menu_line.h': 1, 'focus-v1/focus_view.c': 1, 'tuner-v1/tuner_view.c': 1, 'navigation-runtime-v1/nav_view.c': 1,
    'navigation-runtime-v1/nav_lvgl.c': 3, 'lock-v1/lock_view.c': 1, 'camera-v1/camera_native.c': 3, 'app-runtime-v1/app_lvgl.c': 2,
    'dashboard-v1/native.c': 4, 'dashboard-editor-v1/editor_native.c': 2,
}
OTHER = {   # file: (count, why its labels need no page in page_fonts_test.c)
    'music-runtime-v1/music_service.c': (3, 'its rows are 24 and 16 px; tmg8_lyrics_test.c and unarmed_services_test.c'),
    'music-runtime-v1/menu10.c': (4, "names in stock's own list, 20 px, in the font RayNeo's pages have"),
    'navigation-runtime-v1/menu9.c': (2, "names in stock's own list, 20 px"),
    'menu8-native-carousel.c': (2, "names in stock's own list, 20 px"),
    'lock-v1/lock_native.c': (1, "the PIN screen's small labels in turbo-px16; lock_pin_font_test.c"),
    'dnd-v1/dnd_overlay.c': (1, 'the pixel font at 24 px, label by label; dnd_overlay_test.c'),
    'board-emu-v1/board.c': (2, 'not in the module'),
    'board-emu-v2/board.c': (4, 'every text at 24 px; board_v2_test.c'),
    'board-emu-v2/tb_clock.c': (10, 'the clock tables and icons, 24 px texts, and the smooth clocks the wearer can choose'),
    'board-emu-v2/tb_main.c': (1, 'a declaration'),
    'notif-v1/notif_card.c': (1, "the card's turbo-px16; notif_card_test.c"),
}


def sites(src):
    found = {}
    for p in sorted(p for kind in ('*.c', '*.h', '*.inc') for p in src.rglob(kind)):
        rel = p.relative_to(src).as_posix()
        if rel.startswith('font-v1/') or rel.endswith('_test.c'):
            continue
        n = len(SITE.findall(re.sub(r'/\*.*?\*/|//[^\n]*', '', p.read_text(encoding='utf-8'), flags=re.S)))
        if n:
            found[rel] = n
    return found


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--out', required=True, type=pathlib.Path)
    ap.add_argument('--src', type=pathlib.Path, default=FW / 'src')
    args = ap.parse_args()
    spec = importlib.util.spec_from_file_location('host_layout', T / 'host_layout.py')
    layout = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(layout)
    args.out.mkdir(parents=True, exist_ok=True)
    binary = args.out / 'page_fonts_test'
    units = ['focus-v1/focus_menu.c', 'focus-v1/focus_view.c', 'tuner-v1/tuner_view.c', 'lock-v1/lock_view.c', 'lock-v1/lock_core.c',
             'camera-v1/camera.c', 'app-runtime-v1/app.c', 'app-runtime-v1/app_view.c', 'app-runtime-v1/app_shelf.c',
             'app-runtime-v1/app_runner.c', 'app-runtime-v1/app_store.c', 'app-runtime-v1/app_lvgl.c', 'dashboard-v1/card.c', 'dashboard-v1/native.c',
             'dashboard-editor-v1/editor.c', 'dashboard-editor-v1/editor_native.c',
             'navigation-runtime-v1/nav_view.c', 'navigation-runtime-v1/nav_visual.c', 'navigation-runtime-v1/nav_runtime.c',
             'navigation-runtime-v1/nav_lvgl.c', 'common-v1/tio_text.c', 'font-v1/font_test.c']
    # The camera reads pointers at stock's 32-bit offsets, so alignment is not checked.
    build = subprocess.run(['xcrun', 'clang', '-std=c11', '-O1', '-g', '-Wall', '-Wextra', '-fsanitize=address,undefined', '-fno-sanitize=alignment',
                            *layout.flags(), '-DTIO_TUNER=1', '-DTIO_MUSIC_RUNTIME=1', '-DTD_DIAGNOSTICS_RUNTIME=1',
                            '-I', args.src, T / 'page_fonts_test.c', T / 'page_fonts_camera.c',
                            *(args.src / u for u in units), '-o', binary], capture_output=True, text=True)
    if build.returncode:
        print(build.stdout + build.stderr)
        return 1
    run = subprocess.run([binary.resolve()], capture_output=True, encoding='utf-8', errors='replace')
    print(run.stdout + run.stderr, end='')
    bad = run.returncode != 0 or 'PASS' not in run.stdout
    want = {**DRAWN, **{f: n for f, (n, _why) in OTHER.items()}}
    got = sites(args.src)
    for f in sorted(set(want) | set(got)):
        if want.get(f, 0) != got.get(f, 0):
            bad = True
            print('FAIL %s asks for a font or makes a label in %d places, listed are %d: draw the new label in tests/page_fonts_test.c, '
                  'then change the count in %s' % (f, got.get(f, 0), want.get(f, 0), pathlib.Path(__file__).name))
    if bad:
        return 1
    print('PASS font requests: %d places in %d files, all listed' % (sum(got.values()), len(got)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
