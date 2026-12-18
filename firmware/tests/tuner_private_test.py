#!/usr/bin/env python3
"""The tuner keeps no sound: its sources (src/tuner-v1) may not name anything that writes a file, flash, a log or a message
to the phone, and only the detector may hold samples. Self-checked: each rule must catch a line that breaks it."""
import re, sys
from pathlib import Path
SRC = Path(__file__).resolve().parents[1]/'src/tuner-v1'
RULES = {
 'writes a file or flash': r'tap_fs_|stock_nand|stock_nor|stock_pref|\bfopen|\bfwrite|\bopen\(\s*"|/mnt/|/data/',
 'sends to the phone': r'rnlink|tdp_|stock_ctl_post|stock_queue|neck_send|nav_link\b',
 'logs': r'native_log|syslog|printf|snprintf',
 'has a global that can be written': r'^(?!.*\bconst\b)(?:volatile\s+)?(?:u?int\d+_t|int|bool|char|unsigned|struct\s+\w+|TU\w+)\s+\*?\w+(?:\[[^\]]*\])?\s*(?:=[^;(]*)?;',
 'has a global struct that can be written': r'^(?:volatile\s+)?(?:struct|union)\b[^;{(]*\{[^}]*\}\s*\w',
 'keeps something between calls': r'\b(?:static|_Thread_local)\s+(?![^;={(]*\bconst\b)(?:[^;={(]*[;=\[]|[^;={(]*\b(?:struct|union)\b[^;={(]*\{[^}]*\}\s*\w)',
}
INCLUDES = {'stdbool.h', 'stddef.h', 'stdint.h', 'string.h', 'tuner_pitch.h', 'tuner_session.h', 'tuner_show.h', 'tuner_stock.h', 'tuner_view.h', 'tuner_service.h',
 '../common-v1/tio_ui.h', '../common-v1/tio_text.h', '../common-v1/tio_bank.h', '../common-v1/wheel_input.h', '../common-v1/business_idle.h',
 # the drawing helpers, and the other pages' "is it on the lens" questions
 '../navigation-runtime-v1/nav_view.h', '../navigation-runtime-v1/nav_lvgl.h', '../navigation-runtime-v1/menu9.h', '../music-runtime-v1/music_service.h',
 '../focus-v1/focus_service.h', '../focus-v1/focus_menu.h', '../app-runtime-v1/app_service.h', '../camera-v1/camera_native.h'}
def bare(text): return re.sub(r'//[^\n]*', '', re.sub(r'/\*.*?\*/', ' ', text, flags=re.S))
def findings(name, text):
    code = bare(text); out = [f'{name}: {what}' for what, rule in RULES.items() if re.search(rule, code, re.M)]
    return out+[f'{name}: includes {i}' for i in re.findall(r'#include\s*[<"]([^>"]+)', code) if i not in INCLUDES]
MUTANTS = ['static int f(void){return tap_fs_fwrite(a,1,2,b);}', 'void g(void){tdp_rnlink_send(6,p,n,NULL);}', 'void g(void){native_log(1,0,0,0,"x");}',
           'static uint32_t count;', 'int16_t keep[480];', 'void h(void){\n static int16_t keep[16000];\n}', 'static volatile uint8_t keep[9];',
           'static struct {int16_t s[99];} keep;', 'struct {int16_t s[99];} keep;', 'volatile uint8_t keep[9];', ' static TUPitch *p=0;', '#include "../app-runtime-v1/app_files.h"']
FINE = ['static const int16_t t[2]={1,2};', 'static int f(int a){int b=a;return b;}', 'static const struct {int a;} t[1]={{1}};', 'typedef struct {int a;} TUx;', ' static const char n[2]={1,2};']
def main():
    for m in MUTANTS: assert findings('mutant', m), 'a rule misses: '+m
    for m in FINE: assert not findings('fine', m), 'a rule is too strict: '+m
    files = sorted(SRC.glob('*.[ch]')); assert [f.name for f in files] == ['tuner_'+n+e for n in ('pitch', 'service', 'session', 'show', 'stock', 'view') for e in ('.c', '.h')], files
    bad = [x for f in files for x in findings(f.name, f.read_text())]
    if bad: sys.exit('\n'.join(bad))
    print('PASS tuner privacy:', len(files), 'files, no file, flash, log, phone message or writable global')
if __name__ == '__main__': main()
