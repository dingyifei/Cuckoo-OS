"""TMG23: one guard predicate gates every board entry point. Host only, source reading.

The board turns itself off for a boot by not arming its tail (tb_guard_allow in m8_hook_board_ctor). Everything the board
adds outside its BoardView hooks must also do nothing on such a boot, so it must check the one predicate tb_guard_on()
(board-emu-v2/tb_guard.c: this boot's decision exists and is on; no I/O). This test lists every place the board adds code
that stock can reach with the tail unarmed and asserts that each is

  gated    its first statement checks tb_guard_on();
  inert    the BoardView hooks: they reach board state only through tb_tail(), and tail_arm runs once, in the
           constructor hook, after tb_guard_allow();
  board    a function only board code calls (so it runs only with the tail armed);
  data     an explicitly listed store or declaration with no call (each with its reason);
  absent   compiled out of a device tree (TIO_BOARD_STORE 0): the stored-record family and its tick.

Usage: python3 -I firmware/tests/board_guard_gate_test.py
"""
from pathlib import Path
import re, sys

FW = Path(__file__).resolve().parents[1]
SRC = FW / 'src'
# Functions only board code calls: their bodies run only once the tail is armed (the census of their callers is below).
BOARD_ONLY = {'fm_board_live', 'tn_board_open', 'tio_board_record', 'tio_board_record_prepare', 'tio_board_last_app',
              'tio_board_last_app_set'}
# #if TIO_BOARD regions inside a stock-reachable function that are data, not entry points: (file, function, reason).
DATA = {('focus-v1/focus_service.c', 'tf_live'): 'one bool store into the caller\'s struct (pomodoro_paused); no call, reads nothing new'}
fails = []


def device_view(text):
    """The text as a device tree compiles it for the store switch: '#if TIO_BOARD_STORE' bodies blanked (their #else / #elif
    parts kept), line numbers unchanged."""
    out, stack = [], []
    for l in text.split('\n'):
        s = l.strip()
        if re.match(r'#\s*if', s):
            stack.append('store' if re.match(r'#\s*if\s+TIO_BOARD_STORE\s*$', s) else 'other')
            out.append('' if stack[-1] == 'store' else l); continue
        if re.match(r'#\s*(else|elif)', s) and stack and stack[-1] == 'store':
            stack[-1] = 'kept'; out.append('#if 1' if s.startswith('#else') else '#if ' + s.split(None, 1)[1] if s.startswith('#elif') else ''); continue
        if re.match(r'#\s*endif', s) and stack:
            k = stack.pop(); out.append('' if k == 'store' else l); continue
        out.append('' if 'store' in stack else l)
    return '\n'.join(out)


def regions(text):
    """(start line, end line, body) of each top-level '#if TIO_BOARD' region (its #else/#elif part excluded)."""
    out, lines, i = [], text.split('\n'), 0
    while i < len(lines):
        if re.match(r'\s*#\s*if\s+TIO_BOARD(\s*&&\s*!TIO_BOARD_STORE)?\s*$', lines[i]):
            depth, j, body = 1, i + 1, []
            while j < len(lines) and depth:
                s = lines[j].strip()
                if re.match(r'#\s*if', s): depth += 1
                elif re.match(r'#\s*endif', s): depth -= 1
                elif depth == 1 and re.match(r'#\s*(else|elif)', s): depth = -1
                if depth > 0: body.append(lines[j])
                j += 1
            if depth == -1:   # skip the #else part to its #endif
                d = 1
                while j < len(lines) and d:
                    s = lines[j].strip()
                    if re.match(r'#\s*if', s): d += 1
                    elif re.match(r'#\s*endif', s): d -= 1
                    j += 1
            out.append((i + 1, j, '\n'.join(body)))
            i = j
        else:
            i += 1
    return out


def enclosing(text, line):
    """The name of the function whose body holds `line` (1-based), or None at file scope (column-0 headers, as here)."""
    depth, cand, name = 0, None, None
    for l in text.split('\n')[:line - 1]:
        code = re.sub(r'"(\\.|[^"\\])*"', '""', l)
        code = re.sub(r"'(\\.|[^'\\])'", "''", code)
        code = re.sub(r'/\*.*?\*/', '', code).split('//')[0]
        if code.lstrip().startswith('#'): continue
        if depth == 0:
            m = re.match(r'^[A-Za-z_][^;=]*?\b(\w+)\s*\(', code)
            if code.rstrip().endswith(';') and '{' not in code: cand = None
            elif m and not code.startswith(('typedef', 'struct', 'enum', 'static const', 'const')): cand = m.group(1)
        before = depth
        depth += code.count('{') - code.count('}')
        if before == 0 and depth > 0: name = cand
        if depth <= 0: depth, name = 0, None
    return name


def store_regions(text):
    """(start, end) of each '#if TIO_BOARD_STORE' region: compiled out of a device tree."""
    out, lines, i = [], text.split('\n'), 0
    while i < len(lines):
        if re.match(r'\s*#\s*if\s+TIO_BOARD_STORE\s*$', lines[i]):
            d, j = 1, i + 1
            while j < len(lines) and d:
                s = lines[j].strip()
                if re.match(r'#\s*if', s): d += 1
                elif re.match(r'#\s*endif', s): d -= 1
                j += 1
            out.append((i + 1, j)); i = j
        else: i += 1
    return out


def first_statement(body):
    code = [l for l in body.split('\n') if l.strip() and not l.strip().startswith(('/*', '*', '//'))]
    return code[0] if code else ''


rows = []
for path in sorted(SRC.rglob('*')):
    rel = path.relative_to(SRC).as_posix()
    if path.suffix not in ('.c', '.h', '.inc') or rel.startswith(('board-emu-v1/', 'board-emu-v2/')): continue
    text = device_view(path.read_text(errors='replace'))
    for start, end, body in regions(text):
        fn = enclosing(text, start)
        stmt = first_statement(body)
        if fn is None:
            kind = 'decl'   # file scope: declarations, includes, struct fields, or whole board-only definitions
            defs = re.findall(r'^(?:[A-Za-z_][\w \*]*?\b)(\w+)\s*\([^;]*\)\s*\{', body, re.M)
            bad = [d for d in defs if d not in BOARD_ONLY]
            if bad: fails.append('%s:%d defines %s at file scope, not a listed board-only function' % (rel, start, bad)); kind = 'BAD'
            elif defs: kind = 'board (defines %s)' % ', '.join(defs)
        elif fn in BOARD_ONLY:
            kind = 'board (inside %s)' % fn
        elif (rel, fn) in DATA:
            kind = 'data: ' + DATA[(rel, fn)]
            if re.search(r'\w+\s*\(', re.sub(r'/\*.*?\*/', '', body, flags=re.S)): fails.append('%s:%d listed as data but calls something' % (rel, start)); kind = 'BAD'
        elif 'tb_guard_on()' in stmt:
            kind = 'gated'
        else:
            kind = 'BAD'
            fails.append('%s:%d in %s: a board region whose first statement does not check tb_guard_on(): %s' % (rel, start, fn, stmt.strip()))
        rows.append((rel, start, fn or '-', kind))
    # Statement-level board calls outside a region (a call written without #if, e.g. after a gated #if): each must sit in a
    # statement that checks tb_guard_on() (they are all inside TIO_BOARD regions today; this catches a stray one).
# Board-only functions: every call of them from outside the board must come from inside a board region or a board-only body.
for path in sorted(SRC.rglob('*.c')):
    rel = path.relative_to(SRC).as_posix()
    if rel.startswith(('board-emu-v1/', 'board-emu-v2/')): continue
    text = path.read_text(errors='replace')
    spans = [(s, e) for s, e, _ in regions(text)] + store_regions(text)
    for k, l in enumerate(text.split('\n'), 1):
        for f in BOARD_ONLY:
            if re.search(r'\b%s\s*\(' % f, l) and not any(s <= k <= e for s, e in spans):
                if not re.search(r'#\s*(if|elif)\s+TIO_BOARD', ''.join(text.split('\n')[max(0, k - 40):k])):
                    fails.append('%s:%d calls or defines %s outside any TIO_BOARD region' % (rel, k, f))

# The BoardView hooks (board.c): inert without the tail; tail_arm once, after tb_guard_allow.
board = (SRC / 'board-emu-v2/board.c').read_text()
def body_of(name):
    m = re.search(r'^[^\n;]*\b%s\([^)]*\)\{\n(.*?)^\}' % re.escape(name), board, re.M | re.S)
    return m.group(1) if m else None
ctor = body_of('m8_hook_board_ctor')
arms = len(re.findall(r'\btail_arm\(bv\)', board))
if not ctor or arms != 1 or 'tail_arm(bv)' not in ctor or ctor.find('tb_guard_allow()') < 0 or ctor.find('tb_guard_allow()') > ctor.find('tail_arm(bv)'):
    fails.append('tail_arm must be called once, in m8_hook_board_ctor, after tb_guard_allow()')
hooks = {'m8_hook_board_show': 'tb_tail(bv)', 'm8_hook_board_apply': 'tb_tail(bv)', 'm8_hook_vm_set_state': 'tb_tail(',
         'page_key': 'tb_tail(bv)', 'tb_page_hold': 'tb_tail(', 'tb_list_launch': 'tb_tail(',
         'tb_vm_event': 'TB_KEYS_IN_VM_CHAIN||TB_CLICK_IN_VM_CHAIN'}
for h, want in hooks.items():
    b = body_of(h) if h != 'page_key' else (re.search(r'^static bool page_key\([^)]*\)\{\n(.*?)^\}', board, re.M | re.S) or [None, None])[1]
    if b is None or want not in b: fails.append('%s: does not reach board state only through %s' % (h, want))
if 'page_key(bv,event)' not in (body_of('m8_hook_board_event') or ''): fails.append('m8_hook_board_event: not page_key then stock')
alloc = body_of('port_allocate_board') or ''
if alloc.strip() != 'void *bv=port_stock_new(TB_TAIL_END);\n  if(bv)tail_fill(bv);\n  return bv;'.strip():
    fails.append('port_allocate_board: expected the allocation and the fill only')

# Absent in a device tree: the stored-record family and its tick (TIO_BOARD_STORE regions only).
for rel, names in (('global-remote-v1/remote_native.c', ('tb_cfg_message', 'board_tick', 'board_load', 'board_block')),
                   ('music-runtime-v1/menu10.c', ('tb_cfg_message',))):
    text = (SRC / rel).read_text()
    stripped, stack = [], []
    for l in text.split('\n'):
        s = l.strip()
        if re.match(r'#\s*if', s): stack.append('store' if re.match(r'#\s*if\s+TIO_BOARD_STORE\s*$', s) else 'other'); continue
        if re.match(r'#\s*(else|elif)', s) and stack and stack[-1] == 'store': stack[-1] = 'kept'; continue
        if re.match(r'#\s*endif', s) and stack: stack.pop(); continue
        if 'store' not in stack: stripped.append(l)
    left = [n for n in names if re.search(r'\b%s\b' % n, '\n'.join(stripped))]
    if left: fails.append('%s: %s outside TIO_BOARD_STORE' % (rel, left))
    rows.append((rel, 0, '-', 'absent in a device tree: %s' % ', '.join(names)))

for rel, line, fn, kind in rows:
    print('  %s:%s %s: %s' % (rel, line or '-', fn, kind))
print('  BoardView hooks: tail_arm once, after tb_guard_allow; show, apply, setState, the key path, tb_page_hold, tb_list_launch through tb_tail; '
      'tb_vm_event only with its switches; port_allocate_board fills only')
if fails:
    for f in fails: print('FAIL ' + f)
    sys.exit(1)
print('board_guard_gate_test: PASS (%d board regions outside the board)' % sum(1 for r in rows if r[1]))
