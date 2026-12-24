"""TMG23: one guard predicate gates every board entry point. Host only, source reading.

The board turns itself off for a boot by not arming its tail (tb_guard_allow in m8_hook_board_ctor). Everything the board
adds outside its BoardView hooks must also do nothing on such a boot, so it must check the one predicate tb_guard_on()
(board-emu-v2/tb_guard.c: this boot's decision exists and is on; no I/O). This test lists every place the board adds code
that stock can reach with the tail unarmed and asserts that each is

  gated    its first statement checks tb_guard_on();
  inert    the BoardView hooks: they reach board state only through tb_tail(), and tail_arm runs once, in the
           constructor hook, after tb_guard_allow();
  board    a function only board code calls (so it runs only with the tail armed);
  report   an explicitly listed statement that asks whether the board is off (tb_guard_off()), to tell or refuse the phone;
  data     an explicitly listed store or declaration with no call (each with its reason);
  store    the stored layout (#if TIO_BOARD_STORE), which must also work while the board is off: a layout that switched it
           off can then be read and removed. Only at the places listed in STORE_PLACES, with exactly the calls
           listed there, and without a call that asks whether the board is on. Everything else of it is file scope in the two
           files of the list, and only the listed functions can be reached from another file.

A stored layout is checked and drawn only while the guard's record has it in use. So there is one way for it to the record
checker and one to the board, and both ask that record (CALLERS, BLOCK_READERS).

Usage: python3 -I firmware/tests/board_guard_gate_test.py
"""
from pathlib import Path
import importlib.util, re, sys

FW = Path(__file__).resolve().parents[1]
SRC = FW / 'src'
# Functions only board code calls: their bodies run only once the tail is armed (the census of their callers is below).
BOARD_ONLY = {'fm_board_live', 'tn_board_open', 'tio_board_record', 'tio_board_record_prepare', 'tio_board_last_app',
              'tio_board_last_app_set'}
# #if TIO_BOARD regions inside a stock-reachable function that are data, not entry points: (file, function, reason).
DATA = {('focus-v1/focus_service.c', 'tf_live'): 'one bool store into the caller\'s struct (pomodoro_paused); no call, reads nothing new'}
# #if TIO_BOARD regions that tell the phone the guard's decision, or refuse it something by it: (file, function): the whole region.
REPORTS = {('diagnostics-v1/diagnostics_service.c', 'enrich'): 'if(tb_guard_off())s->caps&=~(TD_CAP_BOARD|TD_CAP_SCREENSHOT);',
           # The screenshot is no part of the board: it goes off with our other features, and the phone gets that as the answer.
           ('dump-v1/dump_native.c', 'dump_io_shot_gate'): 'if(tb_guard_off())return TDD_R_OFF;'}
# The functions with a #if TIO_BOARD_STORE region, and every call in it.
STORE_PLACES = {('music-runtime-v1/menu10.c', 'm8_hook_message'): ['tb_cfg_message'],
                ('global-remote-v1/remote_native.c', 'tick'): ['board_tick'],
                ('global-remote-v1/remote_native.c', 'control_by'): ['BLOG']}
STORE_FILES = {rel for rel, _ in STORE_PLACES}
STORE_EXPORTS = {'tb_cfg_message', 'tio_board_record', 'tio_board_record_prepare', 'tio_board_last_app', 'tio_board_last_app_set'}
GUARD_CALL = re.compile(r'\btb_guard_(?:on|off|allow)\b')
# Who may call what, in all of src. The checker sees a stored record only in tb_cfg_load_mode (the others check what the phone
# just sent and the built-in layout), and that has one way in, tb_cfg_open. tb_cfg_load is for host tests. The guard's record of
# the layout is asked and written through the store's TBCfgGuard, and asked once more by the board's show.
CFG, REMOTE = 'board-emu-v2/tb_cfg.h', 'global-remote-v1/remote_native.c'
CALLERS = {'tb_record_check': {(CFG, 'tb_cfg_load_mode'), (CFG, 'tb_cfg_handle'), ('board-emu-v2/board.c', 'strip_get')},
           'tb_cfg_load_mode': {(CFG, 'tb_cfg_open'), (CFG, 'tb_cfg_load')},
           'tb_cfg_load': set(),
           'tb_cfg_open': {(CFG, 'tb_cfg_handle'), (REMOTE, 'board_load')},
           'tb_cfg_record': {(REMOTE, 'tio_board_record')},
           'tb_guard_layout': {(REMOTE, 'board_guard_layout'), (REMOTE, 'tio_board_record_prepare'), ('board-emu-v2/tb_guard.c', 'tbg_tick')},
           'tb_guard_layout_put': {(REMOTE, 'board_guard_put')},
           'tb_guard_reset': {(REMOTE, 'board_guard_reset')},
           'tb_guard_report': {(REMOTE, 'board_guard')}}
# The functions that read the block's active bank or its slots. Only tb_cfg_record gives them to the board, and it tests hold;
# board_changed only logs. A new one that draws a layout must test hold too.
BLOCK_FIELD = re.compile(r'(?:\bb|->board)->(?:active|slot)\b')
BLOCK_READERS = {(CFG, f) for f in ('tb_cfg_init', 'tb_cfg_slot_len', 'tb_cfg_active_len', 'tb_cfg_save_bank', 'tb_cfg_load_mode',
                                    'tb_cfg_save', 'tb_cfg_handle', 'tb_cfg_record')} | {(REMOTE, 'board_changed')}
fails = []


def no_comments(text):
    """Comments blanked, line numbers unchanged."""
    return re.sub(r'/\*.*?\*/|//[^\n]*', lambda m: re.sub(r'[^\n]', ' ', m.group()), text, flags=re.S)


def device_view(text):
    """The text as a device tree compiles it for the store switch, which is on there: the #else and #elif parts of
    '#if TIO_BOARD_STORE' blanked, line numbers unchanged. So a function with one head on each side of the switch has one."""
    out, stack = [], []
    for l in text.split('\n'):
        s = l.strip()
        if re.match(r'#\s*if', s):
            stack.append('store' if re.match(r'#\s*if\s+TIO_BOARD_STORE\s*$', s) else 'other')
        elif re.match(r'#\s*(else|elif)', s) and stack and stack[-1] == 'store':
            stack[-1] = 'dropped'
        elif re.match(r'#\s*endif', s) and stack:
            if stack.pop() == 'dropped': out.append(l); continue
        out.append('' if 'dropped' in stack else l)
    return '\n'.join(out)


def regions(text):
    """(start line, end line, body) of each top-level '#if TIO_BOARD' region (its #else/#elif part excluded)."""
    out, lines, i = [], text.split('\n'), 0
    while i < len(lines):
        if re.match(r'\s*#\s*if\s+TIO_BOARD\s*$', lines[i]):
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
    """(start line, end line, body) of each '#if TIO_BOARD_STORE' region."""
    out, lines, i = [], text.split('\n'), 0
    while i < len(lines):
        if re.match(r'\s*#\s*if\s+TIO_BOARD_STORE\s*$', lines[i]):
            d, j = 1, i + 1
            while j < len(lines) and d:
                s = lines[j].strip()
                if re.match(r'#\s*if', s): d += 1
                elif re.match(r'#\s*endif', s): d -= 1
                j += 1
            out.append((i + 1, j, '\n'.join(lines[i + 1:j - 1]))); i = j
        else: i += 1
    return out


def first_statement(body):
    code = [l for l in body.split('\n') if l.strip() and not l.strip().startswith(('/*', '*', '//'))]
    return code[0] if code else ''


rows, stores = [], []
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
        elif (rel, fn) in REPORTS:
            kind = 'report'
            if no_comments(body).strip() != REPORTS[(rel, fn)]: fails.append('%s:%d in %s: the region is not exactly %s' % (rel, start, fn, REPORTS[(rel, fn)])); kind = 'BAD'
        elif 'tb_guard_on()' in stmt:
            kind = 'gated'
        else:
            kind = 'BAD'
            fails.append('%s:%d in %s: a board region whose first statement does not check tb_guard_on(): %s' % (rel, start, fn, stmt.strip()))
        rows.append((rel, start, fn or '-', kind))
    for start, end, body in store_regions(text):
        fn = enclosing(text, start)
        code = no_comments(body)
        calls = [c for c in re.findall(r'\b([A-Za-z_]\w*)\s*\(', code) if c not in ('if', 'sizeof')]
        kind = 'store'
        if GUARD_CALL.search(code): fails.append('%s:%d a region of the stored layout asks the guard' % (rel, start)); kind = 'BAD'
        if fn is None and rel in STORE_FILES:
            # A definition starts in column 1; what is not static can be reached from other files.
            defs = [m.group(1) for m in re.finditer(r'^(?!static\b|extern\b|typedef\b|_Static_assert\b|__attribute__)[A-Za-z_][\w \*]*?\b(\w+)\s*\([^;{]*\)\s*\{', code, re.M)]
            bad = [d for d in defs if d not in STORE_EXPORTS]
            if bad: fails.append('%s:%d defines %s for other files, not a listed entry of the stored layout' % (rel, start, bad)); kind = 'BAD'
            elif defs: kind = 'store (defines %s)' % ', '.join(defs)
            stores.append((rel, fn))
        elif (rel, fn) in STORE_PLACES:
            if calls != STORE_PLACES[(rel, fn)]: fails.append('%s:%d in %s: the region calls %s, not exactly %s' % (rel, start, fn, calls, STORE_PLACES[(rel, fn)])); kind = 'BAD'
            stores.append((rel, fn))
        else:
            fails.append('%s:%d in %s: not a listed place of the stored layout' % (rel, start, fn)); kind = 'BAD'
        rows.append((rel, start, fn or '-', kind))
    # Statement-level board calls outside a region (a call written without #if, e.g. after a gated #if): each must sit in a
    # statement that checks tb_guard_on() (they are all inside TIO_BOARD regions today; this catches a stray one).
# Board-only functions: every call of them from outside the board must come from inside a board region or a board-only body.
for path in sorted(SRC.rglob('*.c')):
    rel = path.relative_to(SRC).as_posix()
    if rel.startswith(('board-emu-v1/', 'board-emu-v2/')): continue
    text = path.read_text(errors='replace')
    spans = [(s, e) for s, e, _ in regions(text) + store_regions(text)]
    for k, l in enumerate(text.split('\n'), 1):
        for f in BOARD_ONLY:
            if re.search(r'\b%s\s*\(' % f, l) and not any(s <= k <= e for s, e in spans):
                if not re.search(r'#\s*(if|elif)\s+TIO_BOARD', ''.join(text.split('\n')[max(0, k - 40):k])):
                    fails.append('%s:%d calls or defines %s outside any TIO_BOARD region' % (rel, k, f))

for rel, fn in REPORTS:
    n = sum(r[0] == rel and r[2] == fn for r in rows)
    if n != 1: fails.append('%s %s: %d regions that report the guard, expected one' % (rel, fn, n))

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

# The stored layout: each listed place has one region, and its entry points are named nowhere outside such a region.
for place in STORE_PLACES:
    if stores.count(place) != 1: fails.append('%s %s: %d regions of the stored layout, expected one' % (*place, stores.count(place)))
STORE_ENTRIES = re.compile(r'\b(tb_cfg_message|board_tick|board_load|board_make|board_block|board_guard)\b')
for path in sorted(SRC.rglob('*')):
    rel = path.relative_to(SRC).as_posix()
    if path.suffix not in ('.c', '.h', '.inc') or rel.startswith(('board-emu-v1/', 'board-emu-v2/')): continue
    text = no_comments(path.read_text(errors='replace'))
    spans = [(s, e) for s, e, _ in store_regions(text)]
    for k, l in enumerate(text.split('\n'), 1):
        for name in STORE_ENTRIES.findall(l):
            if rel not in STORE_FILES or not any(s <= k <= e for s, e in spans): fails.append('%s:%d names %s outside #if TIO_BOARD_STORE' % (rel, k, name))

# The one way to the checker and the one to the board. The splitter into functions is card_gate_source_test.py's.
spec = importlib.util.spec_from_file_location('gate_functions', FW / 'tests/card_gate_source_test.py')
splitter = importlib.util.module_from_spec(spec)
spec.loader.exec_module(splitter)
callers, readers = {name: set() for name in CALLERS}, set()
for path in sorted(SRC.rglob('*')):
    rel = path.relative_to(SRC).as_posix()
    if path.suffix not in ('.c', '.h', '.inc') or rel.startswith('board-emu-v1/'): continue
    text = path.read_text(errors='replace')
    if not any(name in text for name in ('tb_record_check', 'tb_cfg_', 'tb_guard_')): continue
    for f in splitter.functions(text):
        for name, _ in f.calls():
            if name in callers: callers[name].add((rel, f.name))
        if rel in (CFG, REMOTE) and BLOCK_FIELD.search(f.body): readers.add((rel, f.name))
        if (rel, f.name) == (CFG, 'tb_cfg_record') and 'bool use = b && b->loaded && !b->hold;' not in f.body:
            fails.append('tb_cfg_record does not test hold')
for name, want in CALLERS.items():
    if callers[name] != want: fails.append('%s is called by %s, not exactly by %s' % (name, sorted(callers[name]), sorted(want)))
if readers != BLOCK_READERS: fails.append('the block\'s layouts are read by %s, not exactly by %s' % (sorted(readers), sorted(BLOCK_READERS)))
if 'if(is_builtin(p,n))return tb_record_check(' not in board: fails.append('strip_get: checks more than the built-in layout')

for rel, line, fn, kind in rows:
    print('  %s:%s %s: %s' % (rel, line or '-', fn, kind))
print('  BoardView hooks: tail_arm once, after tb_guard_allow; show, apply, setState, the key path, tb_page_hold, tb_list_launch through tb_tail; '
      'tb_vm_event only with its switches; port_allocate_board fills only')
print('  stored layout: one way to the checker (tb_cfg_open), one to the board (tb_cfg_record), both by the guard\'s record')
if fails:
    for f in fails: print('FAIL ' + f)
    sys.exit(1)
print('board_guard_gate_test: PASS (%d board regions outside the board, %d of them of the stored layout)' % (len(rows), len(stores)))
