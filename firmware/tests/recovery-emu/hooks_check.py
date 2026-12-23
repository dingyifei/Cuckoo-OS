"""Host build check of the backup refresh's hooks, beside target_check.py. No image, no ZIP, no device.

  python3 -I -B hooks_check.py <empty scratch directory> [<llvm bin directory>]

Compiles every recovery-v1 source of build-inputs.json but the observer, with build.py's own flags, once as the tree's
emulator profile (an emuOnly tree only) and once without the emulator defines (as a candidate compiles them), links them against link.ld with
stand-ins for the few module functions they call, and checks:
  - nothing is undefined and the module part has no .data or .bss (link.ld asserts it);
  - every stock call of hooks.c is a ledger function (abi.json), br_ready_ldr (verify_abi.py checks its bytes) or one of the
    module's shared stock rows;
  - the five call sites' targets are global functions, and br_confirm_shim moves r5 to r0 and tail-calls br_hook_confirm;
  - the candidate profile holds no symbol and no string of the observer or the fault knob (build.py refuse_emu_code,
    which also guards every real build), and the same test does refuse planted ones; when the tree has the knob, the
    emulator profile must hold it, so the test can see it;
  - the sizes of the hooks and of the whole refresh."""
import json
from pathlib import Path
import shutil
import struct
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
import target_check as T

FW = T.FW
OBSERVER = 'recovery-v1/observe.c'
KNOB = 'recovery-v1/fault.c'
SHIM = 'br_confirm_shim'
TARGETS = {'Call site br_confirm': SHIM, 'Call site br_confirm_cleanup': 'br_hook_confirm_cleanup',
           'Call site br_service_init': 'br_hook_service_init', 'Call site br_remote_start': 'br_hook_remote_start',
           'Call site br_local_start': 'br_hook_local_start'}
# Module functions of other features, and stock rows other features bind and pin.
STAND_INS = ('lock_refresh_any', 'lock_dump_any')
SHARED = T.SHARED | {'strcmp', 'native_log', 'stream_tick', 'stream_memalign', 'stream_free', 'td_gettid'}


def shim_source():
    """br_confirm_shim's own text in trampolines.S, up to the blank line that ends it."""
    text = (FW/'trampolines.S').read_text()
    assert text.count('\n%s:\n' % SHIM) == 1
    body = text.split('\n%s:\n' % SHIM)[1].split('\n\n')[0]
    assert [x.split('@')[0].strip() for x in body.splitlines()] == ['mov r0,r5', 'b.w br_hook_confirm'], body
    return '.syntax unified\n.text\n.balign 2\n.global %s\n.type %s,%%function\n.thumb_func\n%s:\n%s\n' % (SHIM, SHIM, SHIM, body)


def link(build, llvm, lld, flags, sources, out):
    out.mkdir()
    objects = {}
    for rel in sources + ['dump-v1/dump_md5.c', 'app-runtime-v1/app_abi.S']:
        objects[rel] = out/(rel.replace('/', '-') + '.o')
        T.run([llvm/'clang', *flags, '-c', FW/'src'/rel, '-o', objects[rel]])
    stubs = out/'stand-ins.S'
    stubs.write_text(shim_source() + ''.join('.global %s\n.type %s,%%function\n.thumb_func\n%s:\n movs r0,#0\n bx lr\n' % (n, n, n)
                                             for n in STAND_INS + ('lock_refresh_slot',)) +
                     '.section .rodata.br_image,"a",%%progbits\n.balign 4\n.global br_image_table\nbr_image_table:\n.space %d\n'
                     % build.RECOVERY_TABLE_BYTES)
    T.run([llvm/'clang', *flags, '-c', stubs, '-o', out/'stand-ins.o'])
    elf = out/'check.elf'
    T.run([lld, '-T', FW/'link.ld', '--entry=rw_worker_entry', *objects.values(), out/'stand-ins.o', '-o', elf])
    assert not T.run([llvm/'llvm-nm', '-u', elf]).strip(), 'undefined symbols'
    T.run([llvm/'llvm-objcopy', '-O', 'binary', elf, out/'module.bin'])
    names = {line.split()[0] for line in T.run([llvm/'llvm-nm', '--defined-only', '--format=posix', elf]).splitlines()}
    return elf, objects, names, (out/'module.bin').read_bytes()


def object_bytes(path):
    """The bytes an object file puts into the image: its sections with the ALLOC flag. The toolchain image has no llvm-size."""
    data = path.read_bytes()
    at, (each, count) = struct.unpack_from('<I', data, 0x20)[0], struct.unpack_from('<HH', data, 0x2e)
    headers = [struct.unpack_from('<10I', data, at + i * each) for i in range(count)]
    return sum(h[5] for h in headers if h[2] & 2)


def refused(build, names, module):
    try:
        build.refuse_emu_code(names, module, False)
    except AssertionError as e:
        return str(e)
    return None


def main(argv):
    scratch = Path(argv[1])
    llvm = Path(argv[2]) if len(argv) > 2 else Path('/opt/homebrew/opt/llvm/bin')
    lld = llvm/'ld.lld' if (llvm/'ld.lld').exists() else Path(shutil.which('ld.lld') or 'ld.lld')
    assert scratch.is_dir() and not any(scratch.iterdir()), 'give an empty scratch directory'
    build = T.load_build()
    spec = build.load_spec()
    listed = [r['source'] for r in spec['sources'] if r['source'].startswith('recovery-v1/')]
    on_disk = sorted('recovery-v1/' + p.name for p in (FW/'src/recovery-v1').glob('*.c'))
    assert sorted(listed) == on_disk, 'recovery-v1 sources on disk and in build-inputs.json differ: %s' % (set(listed) ^ set(on_disk))
    edits = {e['role']: e['target'] for e in spec['edits']}
    assert all(edits.get(role) == target for role, target in TARGETS.items()), 'the five call sites'
    ledger = {int(r['address'], 16) for r in json.loads((FW.parent/'firmware-research/recovery-10722/abi.json').read_text())['functions'].values()}
    linked = build.link_symbols()
    flags = build.compile_flags(spec)
    candidate = [f for f in flags if not T.re.match(r'-DTIO_(EMU_ONLY|RELEASE_LABEL)=', f)]
    emu = build.emu_only(spec)
    assert len(candidate) == len(flags) - 1 - emu, 'the release label, and the emulator define in an emuOnly tree only'
    knob = KNOB in listed
    assert emu or not (knob or OBSERVER in listed), 'a tree that is not emuOnly lists the observer or the fault knob'
    for label, profile in ([('emu', flags)] if emu else []) + [('candidate', candidate)]:
        sources = [s for s in listed if s != OBSERVER and (label == 'emu' or s != KNOB)]
        elf, objects, names, module = link(build, llvm, lld, profile, sources, scratch/label)
        called = {line.split()[-1] for line in T.run([llvm/'llvm-nm', '-u', objects['recovery-v1/hooks.c']]).splitlines() if line.strip()}
        stock = sorted(n for n in called if n in linked and n not in SHARED)
        strange = [n for n in stock if n != 'br_ready_ldr' and linked[n] & ~1 not in ledger]
        assert not strange, 'hooks.c binds stock rows outside the ledger: %s' % strange
        sections, rows = build.elf_symbols(elf.read_bytes())
        build.module_functions(sections, rows, sorted(TARGETS.values()))
        # the observer's link.ld row is in the symbol table of any link against link.ld while the tree has the observer
        code = names - {'re_idle_read'} if OBSERVER in listed else names
        why = refused(build, code, module)
        if label == 'candidate':
            assert why is None, why
            for plant in ('re_observe_tick', 're_init_log', 're_idle_read', 'lock_recovery_head', 'br_fault_write'):
                assert refused(build, code | {plant}, module), 'a planted %s passes' % plant
            for plant in build.EMU_ONLY_TEXT:
                assert refused(build, code, module + plant), 'a planted %r passes' % plant
        else:
            assert (why is not None) == knob, 'the emulator profile: knob in the tree %s, but the test says %s' % (knob, why)
        size = [object_bytes(objects['recovery-v1/%s.c' % n]) for n in ('hooks', 'flow')]
        text, rodata = sections['.text'][1], sections['.rodata'][1] - build.RECOVERY_TABLE_BYTES
        print('PASS hooks build (%s profile): five call-site targets global, %d stock rows all in the ledger, %s' % (
            label, len(stock), 'no observer or knob symbol or string' if why is None else 'the knob is there and the test sees it'))
        print('SIZE %s: hooks.o %s + flow.o %s bytes; whole refresh without the 8416-byte table and the observer, with '
              'dump_md5 and the __aeabi helpers that the image already has: .text %d + .rodata %d = %d' % (label, *size, text, rodata, text + rodata))
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
