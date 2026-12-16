#!/usr/bin/env python3
"""Build and run tests/tuner_service_test.c: the tuner's service and stock side (src/tuner-v1) whole, with its real drawing,
page logic, session and detector, under the address and undefined-behaviour sanitizers. Host only, no stock bytes.

A 64-bit pointer does not fit where the 32-bit target keeps a timer's callback and user word, and an LDR literal of stock
cannot be read on the host: those few texts become calls of the test. Each must be there, so a changed line fails here.

  python3 -I firmware/tests/tuner_service_host_test.py"""
import importlib.util, subprocess, sys, tempfile
from pathlib import Path
FW = Path(__file__).resolve().parents[1]
SHIMS = {
 'tuner_service.c': [
  ('*(void (**)(void *))((uint8_t *)t+TIO_STOCK_TIMER_CB)', 'host_timer_cb(t)', 1), ('ptr(t,TIO_STOCK_TIMER_USER)', 'host_timer_user(t)', 2),
  ('static void *ptr(void *p,unsigned o){return p?*(void **)((uint8_t *)p+o):NULL;}',
   'static void *ptr(void *p,unsigned o){void *v=NULL;if(p)__builtin_memcpy(&v,(uint8_t *)p+o,sizeof v);return v;}', 1)],
 'tuner_stock.c': [
  ('static void *const volatile *literal(const uint8_t *ins_thumb){', '__attribute__((unused)) static void *const volatile *literal(const uint8_t *ins_thumb){', 1),
  ('*event=literal(stock_algo_event_ldr)', 'event_now=host_event(),*const volatile *event=&event_now', 2),
  ('*ctx=literal(stock_algo_ctx_ldr)', '*ctx=&ctx_now', 1),
  ('int tuner_reader(void *recorder){', 'int tuner_reader(void *recorder){void *const volatile ctx_now=host_ctx();', 1)]}
PREFIX = '#include <stdint.h>\nvoid *host_timer_user(void *),*host_event(void),*host_ctx(void);void (*host_timer_cb(void *))(void *);\n'
def main():
    spec = importlib.util.spec_from_file_location('tuner_host_layout', FW/'tests/host_layout.py'); layout = importlib.util.module_from_spec(spec); spec.loader.exec_module(layout)
    with tempfile.TemporaryDirectory(prefix='tuner-service-') as tmp:
        out = Path(tmp); files = []
        for name, shims in SHIMS.items():
            text = (FW/'src/tuner-v1'/name).read_text()
            for old, new, n in shims:
                assert text.count(old) == n, f'{name}: the host shim no longer matches: {n} of {old!r}, found {text.count(old)}'
                text = text.replace(old, new)
            (out/name).write_text(PREFIX+f'#line 1 "{name}"\n'+text); files.append(out/name)
        flags = ['xcrun', 'clang', '-std=gnu11', '-O1', '-g', '-Wall', '-Wextra', '-Werror', '-fsanitize=address,undefined', '-fno-sanitize-recover=undefined', *layout.flags(),
                 '-DTIO_MUSIC_RUNTIME=1', '-DTD_DIAGNOSTICS_RUNTIME=1', '-DTIO_DISPLAY_RUNTIME=1', '-I', str(FW/'src'), '-I', str(FW/'src/tuner-v1')]
        files += [FW/'tests/tuner_service_test.c', *(FW/'src/tuner-v1'/f'tuner_{n}.c' for n in ('pitch', 'session', 'show', 'view')), FW/'src/common-v1/tio_text.c']
        exe = out/'test'
        subprocess.run([*flags, *map(str, files), '-o', str(exe)], check=True)
        r = subprocess.run([str(exe)], capture_output=True, text=True); print(r.stdout, end=''); sys.stderr.write(r.stderr)
        if r.returncode or 'PASS tuner service' not in r.stdout: sys.exit('tuner service host test failed')
if __name__ == '__main__': main()
