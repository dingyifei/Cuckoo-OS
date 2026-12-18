#!/usr/bin/env python3
"""TMG23 card features (decomp dirty/emu/tmg23-notif/paging DESIGN-R2.md rev 2.3.2, section 9 R-card): every entry point of
the knob paging, of the wheel hold and of the remote's raw-skip reaches gated work only through the shared predicate tio_card_up / tio_card_up_any, whose off switch G (tb_guard_on) can only force stock. Host
only, source reading: the C sources are split into their top-level function bodies (comments, strings and preprocessor
lines blanked) and each rule names the functions it allows, so it holds for old and new code alike.

  1  lock_native.c: ots_topic_read only in wheel_read_held and the locked drain wheel_drain; tgr_knob_held,
     native_report_activity and the step record's "card_step = 1" only in wheel_read_held. With the hold in the tree
     (wheel_read_held defined): it is static, has exactly one call, and that call is a later operand of the && chain of
     wheel_read_open whose first operand is tio_card_up(indev).
  2  tgr_knob_held, when defined: exactly one caller in firmware/src, inside wheel_read_held.
  3  notif_scroll_key: before its gate line only stream_event_user and native_event_key are called; every paging work call
     comes after the gate line, or in static helpers reached only from after it (transitively), never taken by address.
  4  lock_notif_held_slot: exactly one caller, notif_scroll_key after the gate line.
  5  notif_scroll_add_event, the one ungated piece: exactly two calls, both stream_add_event.
  6  inject(), with the hold in the tree: its only tgr_raw_wheel call is
     "if(!(lock_on_ui_thread()&&tio_card_up(d)))tgr_raw_wheel(&raw);" (TMG24 F6: the LVGL-thread check before G).
     Without it, inject does not call the predicate and keeps its one call.
  7  G has one function in the card code: tb_guard_on is called in notif-v1, lock-v1 and remote_native.c (sources and
     headers) only by notif_card_on() in notif_card.h (tmg23n(9)'s G, static inline) and by text_tick, which is not card code; notif_card_on's callers are exactly
     guard() in notif_card_up.c and the notification card's three G sites (notif_card_measure_font, the layout's font
     site S2t; notif_card_geometry and notif_card_lift_y, the align step's H1 and H3: inside stock's Notification page
     functions, on the LVGL thread by inference, DESIGN-R2 U6 owed), plus notif_card_font_guarded in notif_card.c (TMG24: the
     music page's 16 px rows; its one caller, rows_font in music_service.c, is pinned by notif_card_image_test.py check 5,
     because this test reads only notif-v1, lock-v1 and global-remote-v1); guard() calls notif_card_on alone and is called by
     exactly tio_card_up and tio_card_up_any; their callers are only wheel_read_open, notif_scroll_key and inject (the
     LVGL-thread list of section 7.1): a new caller of any of them fails. (The tweaks integration of tmg23n(9) below
     this commit: before it, rule 7 read only .c files, and notif_card.h's inline G was a way around it.)
  8  The test must be able to fail: it runs itself on scratch-copy mutants of the tree and requires each to fail: the
     paging's mutants and, since tmg23n(8) put the wheel hold and the remote's raw-skip in the tree, the hold's mutants
     (DESIGN-R2 section 9 R-card item 8). The hold must be present: a tree without wheel_read_held fails.

Usage: python3 -I firmware/tests/card_gate_source_test.py
"""
from pathlib import Path
import re, shutil, sys, tempfile

FW = Path(__file__).resolve().parents[1]
GATE = 'if(card!=tio_notif_page||!tio_card_up_any()||!tio_card_content_shown())return;'
WORK = ('lock_notif_held_slot', 'tio_lv_malloc', 'tio_lv_free', 'tio_lv_label_get_text', 'native_label_text',
        'tio_lv_label_set_long_mode', 'notif_start_display_timer')
NOT_CALLS = {'if', 'while', 'for', 'switch', 'return', 'sizeof', '_Static_assert', '__attribute__', 'defined', 'void', 'int',
             'unsigned', 'char', 'bool', 'short', 'long', 'const', 'volatile', 'struct', 'enum', 'union', 'static', 'extern',
             'inline', 'noinline', 'alignof', '_Alignof', 'offsetof', 'do'}
G_CALLERS = {('lock-v1/lock_native.c', 'wheel_read_open'), ('notif-v1/notif_scroll.c', 'notif_scroll_key'),
             ('global-remote-v1/remote_native.c', 'inject')}
CARD_G = ('notif-v1/notif_card.h', 'notif_card_on')   # the one G function (tmg23n(9))
TEXT_G = ('global-remote-v1/remote_native.c', 'text_tick')   # not card code: the text size of RayNeo's pages waits for the guard
CARD_G_CALLERS = {('notif-v1/notif_card_up.c', 'guard'), ('notif-v1/notif_card.c', 'notif_card_measure_font'),
                  ('notif-v1/notif_geom.c', 'notif_card_geometry'), ('notif-v1/notif_geom.c', 'notif_card_lift_y'),
                  ('notif-v1/notif_card.c', 'notif_card_font_guarded')}   # TMG24: the music page's 16 px rows (notif_card_image_test.py check 5 pins its caller)
CARD_DIRS = ('notif-v1/', 'lock-v1/', 'global-remote-v1/')


def blank(text):
    """Comments and string and character literals blanked (newlines and length kept), then preprocessor lines."""
    out, i, n = [], 0, len(text)
    while i < n:
        if text.startswith('/*', i):
            j = text.find('*/', i + 2)
            j = n if j < 0 else j + 2
            out.append(re.sub(r'[^\n]', ' ', text[i:j]))
        elif text.startswith('//', i):
            j = text.find('\n', i)
            j = n if j < 0 else j
            out.append(' ' * (j - i))
        elif text[i] in '"\'':
            q, j = text[i], i + 1
            while j < n and text[j] != q:
                j += 2 if text[j] == '\\' else 1
            j += 1
            out.append(q + ' ' * (j - i - 2) + q)
        else:
            j = i + 1
            out.append(text[i])
        i = j
    # Preprocessor lines blanked; of each #if group only the first branch is kept (an #else or #elif branch is blanked), so
    # a function head written twice under #if / #else counts once.
    lines, res, cont, stack = ''.join(out).split('\n'), [], False, []
    for l in lines:
        s = l.strip()
        pre = cont or s.startswith('#')
        if pre and not cont:
            d = re.match(r'#\s*(\w+)', s)
            d = d.group(1) if d else ''
            if d in ('if', 'ifdef', 'ifndef'):
                stack.append(False)
            elif d in ('else', 'elif') and stack:
                stack[-1] = True
            elif d == 'endif' and stack:
                stack.pop()
        cont = pre and l.rstrip().endswith('\\')
        res.append(' ' * len(l) if pre or any(stack) else l)
    return '\n'.join(res)


class Fn:
    def __init__(self, name, static, head, body, start):
        self.name, self.static, self.head, self.body, self.start = name, static, head, body, start

    def calls(self):
        """(name, offset in body) of each call."""
        return [(m.group(1), m.start()) for m in re.finditer(r'\b([A-Za-z_]\w*)\s*\(', self.body) if m.group(1) not in NOT_CALLS]


def functions(text):
    s, fns, depth, last, i, cur = blank(text), [], 0, 0, 0, None
    while i < len(s):
        c = s[i]
        if c == '{':
            if depth == 0:
                head = s[last:i].strip()
                cur = None
                if head.endswith(')') and not re.match(r'(typedef|struct|enum|union)\b', head) and '=' not in head:
                    k, d = len(head) - 1, 0
                    while k >= 0:
                        d += head[k] == ')'
                        d -= head[k] == '('
                        if d == 0:
                            break
                        k -= 1
                    m = re.search(r'([A-Za-z_]\w*)\s*$', head[:k])
                    if m and m.group(1) not in NOT_CALLS:
                        cur = [m.group(1), bool(re.search(r'\bstatic\b', head[:k])), head, i + 1]
            depth += 1
        elif c == '}':
            depth -= 1
            if depth == 0:
                if cur:
                    fns.append(Fn(cur[0], cur[1], cur[2], s[cur[3]:i], cur[3]))
                cur, last = None, i + 1
        elif c == ';' and depth == 0:
            last = i + 1
        i += 1
    return fns


def gate_at(body):
    """Offset in body of the gate line (whitespace ignored), or None; the line must occur once."""
    idx = [k for k, ch in enumerate(body) if not ch.isspace()]
    compact = ''.join(body[k] for k in idx)
    if compact.count(GATE) != 1:
        return None
    p = compact.index(GATE)
    return idx[p], idx[p + len(GATE) - 1]


def problems(src):
    """The rule failures of the tree whose firmware/src is src (empty when every rule holds)."""
    out = []
    files = {p.relative_to(src).as_posix(): functions(p.read_text(errors='replace')) for p in sorted(src.rglob('*.c'))}
    def fn(rel, name):
        got = [f for f in files.get(rel, []) if f.name == name]
        return got[0] if len(got) == 1 else None
    def callers(name):
        return [(rel, f, off) for rel, fns in files.items() for f in fns for c, off in f.calls() if c == name]
    lock, scroll, up, remote = 'lock-v1/lock_native.c', 'notif-v1/notif_scroll.c', 'notif-v1/notif_card_up.c', 'global-remote-v1/remote_native.c'
    held = fn(lock, 'wheel_read_held')
    hold = held is not None
    # 1
    allowed = {'ots_topic_read': {'wheel_read_held', 'wheel_drain'}, 'tgr_knob_held': {'wheel_read_held'},
               'native_report_activity': {'wheel_read_held'}}
    for f in files.get(lock, []):
        for name, ok in allowed.items():
            if any(c == name for c, _ in f.calls()) and f.name not in ok:
                out.append('1: %s calls %s (allowed only in %s)' % (f.name, name, ', '.join(sorted(ok))))
        if re.search(r'card_step\s*=(?!=)\s*(?!0\b)', f.body) and f.name != 'wheel_read_held':   # any nonzero record (TMG24 F4: 1 or 2)
            out.append('1: %s sets the step record (only wheel_read_held may)' % f.name)
    if hold:
        calls = [(r, f.name) for r, f, _ in callers('wheel_read_held')]
        opn = fn(lock, 'wheel_read_open')
        if not held.static:
            out.append('1: wheel_read_held is not static')
        if calls != [(lock, 'wheel_read_open')] or not opn:
            out.append('1: wheel_read_held must have exactly one call, in wheel_read_open (has %s)' % calls)
        else:
            compact = re.sub(r'\s+', '', opn.body)
            p = compact.find('if(tio_card_up(indev)&&')
            q = compact.find('wheel_read_held(')
            d, e = 0, -1
            for k in range(p + 2, len(compact)) if p >= 0 else ():
                d += compact[k] == '('
                d -= compact[k] == ')'
                if d == 0:
                    e = k
                    break
            if p < 0 or not (p < q < e):
                out.append('1: the call of wheel_read_held is not a later operand of "if(tio_card_up(indev)&&...)" in wheel_read_open')
    # 2
    defined = [rel for rel, fns in files.items() for f in fns if f.name == 'tgr_knob_held']
    kcalls = [(r, f.name) for r, f, _ in callers('tgr_knob_held')]
    if (defined or kcalls) and kcalls != [(lock, 'wheel_read_held')]:
        out.append('2: tgr_knob_held must have exactly one caller, wheel_read_held (has %s)' % kcalls)
    # 3
    key = fn(scroll, 'notif_scroll_key')
    span = gate_at(key.body) if key else None
    if not key or not span:
        out.append('3: notif_scroll_key or its gate line "%s" (exactly once) is missing' % GATE)
    else:
        before = [c for c, off in key.calls() if off < span[0]]
        if before != ['stream_event_user', 'native_event_key']:
            out.append('3: before the gate notif_scroll_key calls %s (only stream_event_user, native_event_key)' % before)
        statics = {f.name: f for f in files[scroll] if f.static}
        reach, todo = set(), [c for c, off in key.calls() if off > span[1] and c in statics]
        while todo:
            n = todo.pop()
            if n not in reach:
                reach.add(n)
                todo += [c for c, _ in statics[n].calls() if c in statics]
        for f in files[scroll]:
            for c, off in f.calls():
                if c in WORK and not ((f is key and off > span[1]) or f.name in reach):
                    out.append('3: %s calls %s outside the gated part' % (f.name, c))
                if c in reach and not ((f is key and off > span[1]) or f.name in reach):
                    out.append('3: %s calls the gated helper %s' % (f.name, c))
        text = blank((src / scroll).read_text(errors='replace'))
        for n in reach:
            uses = len(re.findall(r'\b%s\b' % n, text))
            ncalls = len(re.findall(r'\b%s\s*\(' % n, text))
            if uses != ncalls:
                out.append('3: the gated helper %s is used other than by a call (taken by address?)' % n)
    # 4
    sc = [(r, f.name, off) for r, f, off in callers('lock_notif_held_slot')]
    if len(sc) != 1 or not span or sc[0][:2] != (scroll, 'notif_scroll_key') or sc[0][2] < span[1]:
        out.append('4: lock_notif_held_slot must have exactly one caller, notif_scroll_key after the gate (has %s)' % [s[:2] for s in sc])
    # 5
    add = fn(scroll, 'notif_scroll_add_event')
    if not add or [c for c, _ in add.calls()] != ['stream_add_event', 'stream_add_event']:
        out.append('5: notif_scroll_add_event must make exactly two calls, both stream_add_event (has %s)' %
                   ([c for c, _ in add.calls()] if add else None))
    # 6
    inj = fn(remote, 'inject')
    if not inj:
        out.append('6: inject() not found in remote_native.c')
    else:
        compact = re.sub(r'\s+', '', inj.body)
        raw = compact.count('tgr_raw_wheel(')
        if hold:
            # TMG24 F6: the LVGL-thread check comes first, so G is never read off the LVGL thread from inject
            if raw != 1 or compact.count('if(!(lock_on_ui_thread()&&tio_card_up(d)))tgr_raw_wheel(&raw);') != 1:
                out.append('6: inject must call tgr_raw_wheel once, as "if(!(lock_on_ui_thread()&&tio_card_up(d)))tgr_raw_wheel(&raw);"')
        elif raw != 1 or 'tio_card_up' in compact:
            out.append('6: without the hold inject keeps its one tgr_raw_wheel call and does not call the predicate')
    # 7
    hdrs = {q.relative_to(src).as_posix(): functions(q.read_text(errors='replace')) for q in sorted(src.rglob('*.h'))
            if q.relative_to(src).as_posix().startswith(CARD_DIRS)}
    card = {**{r: fs for r, fs in files.items() if r.startswith(('notif-v1/', 'lock-v1/')) or r == remote}, **hdrs}
    direct = sorted({(rel, f.name) for rel, fns in card.items() for f in fns if any(c == 'tb_guard_on' for c, _ in f.calls())} - {TEXT_G})
    if direct != [CARD_G]:
        out.append('7: tb_guard_on must be called in the card code only by notif_card_on in notif_card.h (has %s)' % direct)
    g0 = [f for f in hdrs.get(CARD_G[0], []) if f.name == CARD_G[1]]
    if len(g0) != 1 or not g0[0].static or [c for c, _ in g0[0].calls()] != ['tb_guard_on']:
        out.append('7: notif_card_on in notif_card.h is missing, not static or not tb_guard_on() alone')
    allfns = {**files, **hdrs}
    ncall = sorted({(r, f.name) for r, fns in allfns.items() for f in fns if any(c == CARD_G[1] for c, _ in f.calls())})
    if ncall != sorted(CARD_G_CALLERS):
        out.append('7: notif_card_on must be called by exactly %s (has %s)' % (sorted(CARD_G_CALLERS), ncall))
    gb = fn(up, 'guard')
    if gb and [c for c, _ in gb.calls()] != [CARD_G[1]]:
        out.append('7: guard() must make exactly one call, notif_card_on (has %s)' % [c for c, _ in gb.calls()])
    gc = sorted({(r, f.name) for r, f, _ in callers('guard') if r == up})
    if gc != [(up, 'tio_card_up'), (up, 'tio_card_up_any')]:
        out.append('7: guard() must be called by exactly tio_card_up and tio_card_up_any (has %s)' % gc)
    g = fn(up, 'guard')
    if not g or not g.static:
        out.append('7: guard() in notif_card_up.c is missing or not static')
    for name in ('tio_card_up', 'tio_card_up_any'):
        for r, f, _ in callers(name):
            if (r, f.name) not in G_CALLERS:
                out.append('7: %s:%s calls %s (allowed: %s)' % (r, f.name, name, sorted(n for _, n in G_CALLERS)))
    return out


def sub(path, old, new):
    t = path.read_text()
    if old not in t:
        raise SystemExit('FAIL mutant: %r not found in %s' % (old, path.name))
    path.write_text(t.replace(old, new, 1))


TREE_MUTANTS = (
    ('a tio_lv_malloc added to notif_scroll_add_event', 'notif-v1/notif_scroll.c',
     '  void *dsc = stream_add_event(obj, cb, filter, user);', '  void *dsc = stream_add_event(obj, cb, filter, user);\n  (void)tio_lv_malloc(4);'),
    ('the label read moved above the gate line', 'notif-v1/notif_scroll.c',
     '  if (card != tio_notif_page ||', '  (void)tio_lv_label_get_text(card);\n  if (card != tio_notif_page ||'),
    ('lock_notif_held_slot called before the gate', 'notif-v1/notif_scroll.c',
     '  if (card != tio_notif_page ||', '  void **early = lock_notif_held_slot();\n  (void)early;\n  if (card != tio_notif_page ||'),
    ('the predicate dropped from the gate line', 'notif-v1/notif_scroll.c',
     '!tio_card_up_any() || ', ''),
    ('a fourth caller of tio_card_up', 'lock-v1/lock_native.c',
     'const void **lock_card_font_slot(void){LockCtl *c=ui();', 'const void **lock_card_font_slot(void){LockCtl *c=ui();(void)tio_card_up(0);'),
    ('tb_guard_on called directly in notif_scroll.c', 'notif-v1/notif_scroll.c',
     '  void *label = slot(card, TIO_STOCK_NOTIF_CARD_BODY);', '  if (!tb_guard_on()) return;\n  void *label = slot(card, TIO_STOCK_NOTIF_CARD_BODY);'),
    ('tb_guard_on called directly in notif_card.c (the font check)', 'notif-v1/notif_card.c',
     '  if (!page) return 0;\n  const void **slot', '  if (!page || !tb_guard_on()) return 0;\n  const void **slot'),
    ('guard() reading tb_guard_on itself, past notif_card_on', 'notif-v1/notif_card_up.c',
     '  return notif_card_on();', '  return tb_guard_on();'),
    ('a fifth caller of notif_card_on, in notif_scroll.c', 'notif-v1/notif_scroll.c',
     '  void *label = slot(card, TIO_STOCK_NOTIF_CARD_BODY);', '  if (!notif_card_on()) return;\n  void *label = slot(card, TIO_STOCK_NOTIF_CARD_BODY);'),
    ('notif_card_on called from the lock', 'lock-v1/lock_native.c',
     'const void **lock_card_font_slot(void){LockCtl *c=ui();', 'const void **lock_card_font_slot(void){LockCtl *c=ui();(void)notif_card_on();'),
    ('notif_card_on reading G twice', 'notif-v1/notif_card.h',
     '  return tb_guard_on();', '  return tb_guard_on() && tb_guard_on();'),
    ('guard() called by a third function', 'notif-v1/notif_card_up.c',
     '  const uint8_t *p = tio_notif_page;\n  if (!p) return false;\n  void *box', '  const uint8_t *p = tio_notif_page;\n  if (!p || !guard()) return false;\n  void *box'),
    ('a gated helper reached from the registration', 'notif-v1/notif_scroll.c',
     '  return dsc;\n}', '  restart_timer(user);\n  return dsc;\n}'),
    ('a second caller of lock_notif_held_slot', 'notif-v1/notif_scroll.c',
     '  void *label = slot(card, TIO_STOCK_NOTIF_CARD_BODY);', '  (void)lock_notif_held_slot();\n  void *label = slot(card, TIO_STOCK_NOTIF_CARD_BODY);'),
    ('a gated helper taken by address', 'notif-v1/notif_scroll.c',
     '  void *dsc = stream_add_event(obj, cb, filter, user);', '  void *dsc = stream_add_event(obj, cb, filter, user);\n  (void)(void *)ns_drop;'),
)
OPEN = ' if(tio_card_up(indev)&&(ctx=tgr_indev_driver(indev))'   # the first line of wheel_read_open's && chain
HOLD_MUTANTS = (
    ('tgr_knob_held called from wheel_read_open before the predicate', 'lock-v1/lock_native.c',
     OPEN, ' (void)tgr_knob_held(0);\n' + OPEN),
    ('a second caller of wheel_read_held', 'lock-v1/lock_native.c',
     'if(!c){stock_wheel_read(indev,data);return;}', 'if(!c){stock_wheel_read(indev,data);return;}\n if(0)(void)wheel_read_held(c,0,data);'),
    ('an ots_topic_read call added to wheel_read_open', 'lock-v1/lock_native.c',
     OPEN, ' (void)ots_topic_read(0,0,0);\n' + OPEN),
    ('!tio_card_up(d) dropped from inject()', 'global-remote-v1/remote_native.c',
     'if(!(lock_on_ui_thread()&&tio_card_up(d)))tgr_raw_wheel(&raw);', 'tgr_raw_wheel(&raw);'),
    ('the LVGL-thread check dropped from inject() (TMG24 F6)', 'global-remote-v1/remote_native.c',
     'if(!(lock_on_ui_thread()&&tio_card_up(d)))tgr_raw_wheel(&raw);', 'if(!tio_card_up(d))tgr_raw_wheel(&raw);'),
    ('the LVGL-thread check after the predicate in inject() (TMG24 F6)', 'global-remote-v1/remote_native.c',
     'if(!(lock_on_ui_thread()&&tio_card_up(d)))tgr_raw_wheel(&raw);', 'if(!(tio_card_up(d)&&lock_on_ui_thread()))tgr_raw_wheel(&raw);'),
    ('wheel_read_held not static', 'lock-v1/lock_native.c',
     'static __attribute__((noinline)) bool wheel_read_held', '__attribute__((noinline)) bool wheel_read_held'),
    ('wheel_read_held before the predicate in the && chain', 'lock-v1/lock_native.c',
     'if(tio_card_up(indev)&&(ctx=tgr_indev_driver(indev))!=NULL&&*(int *)(ctx+TIO_STOCK_WHEEL_FD)>=0\n    &&wheel_read_held(c,ctx,data))return;',
     'if((ctx=tgr_indev_driver(indev))!=NULL&&wheel_read_held(c,ctx,data)&&tio_card_up(indev))return;'),
    ('native_report_activity called in wheel_read_open', 'lock-v1/lock_native.c',
     ' stock_wheel_read(indev,data);      /* tail position */', ' native_report_activity();stock_wheel_read(indev,data);'),
    ('the step record set outside wheel_read_held', 'lock-v1/lock_native.c',
     OPEN, ' c->card_step=1;\n' + OPEN),
    ('a remainder step record set outside wheel_read_held (TMG24 F4)', 'lock-v1/lock_native.c',
     OPEN, ' c->card_step=2;\n' + OPEN),
    ('the predicate dropped from wheel_read_open', 'lock-v1/lock_native.c',
     'if(tio_card_up(indev)&&(ctx=', 'if((ctx='),
    ('tgr_knob_held called a second time, from the locked drain', 'lock-v1/lock_native.c',
     ' WheelSample buf[8];int32_t sum=0;', ' WheelSample buf[8];int32_t sum=0;(void)tgr_knob_held(0);'),
    ('tgr_knob_held called from remote_native.c too', 'global-remote-v1/remote_native.c',
     '  void *d=tio_indev_of_type(4);if(!d)return TGR_UNAVAILABLE;', '  void *d=tio_indev_of_type(4);if(!d)return TGR_UNAVAILABLE;(void)tgr_knob_held(0);'),
    ('a predicate call added to the paging registration', 'notif-v1/notif_scroll.c',
     '  void *dsc = stream_add_event(obj, cb, filter, user);', '  void *dsc = stream_add_event(obj, cb, filter, user);\n  (void)tio_card_up(obj);'),
)


def main():
    src = FW / 'src'
    bad = problems(src)
    hold = any(f.name == 'wheel_read_held' for f in functions((src / 'lock-v1/lock_native.c').read_text()))
    if not hold:
        bad.append('the wheel hold (wheel_read_held in lock-v1/lock_native.c) is not in this tree; it is since tmg23n(8)')
    for b in bad:
        print('FAIL ' + b)
    print('  the tree: %s (wheel hold %s)' % ('every rule holds' if not bad else '%d failures' % len(bad),
                                             'present' if hold else 'MISSING'))
    missed = []
    with tempfile.TemporaryDirectory(prefix='card-gate-') as tmp:
        for kind, mutants in (('mutant', TREE_MUTANTS), ('hold mutant', HOLD_MUTANTS)):
            for what, rel, old, new in mutants:
                t = Path(tmp) / 'm' / 'src'
                shutil.rmtree(t.parent, ignore_errors=True)
                shutil.copytree(src, t)
                sub(t / rel, old, new)
                got = problems(t)
                print('  %s %s: %s' % (kind, what, 'refused (%s)' % got[0][:90] if got else 'NOT REFUSED'))
                if not got:
                    missed.append(what)
    for m in missed:
        print('FAIL not refused: ' + m)
    if bad or missed:
        return 1
    print('card_gate_source_test: PASS (rules 1-7 hold on the tree, the wheel hold included; %d paging mutants and %d hold '
          'mutants: each refused)' % (len(TREE_MUTANTS), len(HOLD_MUTANTS)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
