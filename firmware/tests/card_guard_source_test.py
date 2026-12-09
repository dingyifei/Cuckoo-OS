"""TMG23 tmg23n(9): the source gate for the notification card's four guarded sites (decomp dirty/emu/tmg23-notif/paging
CARD-GUARD.md, section 4 "Source gate"). Host only, no device. At each site G (notif_card_on(), the board guard's
decision) comes after the site's stock call and its loads, and before every other call of ours; G false writes nothing;
G is read once per call. Read on the source text (comments removed, whitespace collapsed), function by function:

  label site  notif_card_long_mode (notif_card.c): stock's long-mode call alone, no font, no G;
  S2t         notif_card_measure_font (notif_card.c): the NULL page test and the four label loads, then exactly one G read;
              no other call before it; the card font made only in the G-true branch; the slot looked up only in the G-false
              branch; one write loop that gives every label the one font f it returns;
  H1          notif_card_geometry (notif_geom.c): the stock layout pass, the card/page test, then G, then the font check,
              before anything else (tmg23n(6b)'s stepped intensity included: guard off = stock colours); G read once;
              TMG24 F2: on G false only took_geometry (the slot test, then the icon's opa read, no write), whose true
              result runs the restore on a card object that took the geometry earlier this boot;
  H3          notif_card_lift_y (notif_geom.c): the loads, then G, then the font check, then the geometry's own test;
  G           notif_card_on (notif_card.h): tb_guard_on() under #if TIO_BOARD, false otherwise; nothing else in notif-v1
              calls tb_guard_on;
  font check  notif_card_font_on (notif_card.c): the NULL page test first; the style getter only after a label's NULL test.
Each rule is shown to refuse a mutant (G before the NULL checks, G inverted, the restore run on G false, the stepped
intensity (tmg23n(6b): the app name's colour and the icon's opa) run before G or before the font check, the label site
setting a font, the helper taking r6 and the labels from two reads, either font check dropped or moved before G, the
getter given a NULL label, the guard replaced by true).

Usage: python3 -I firmware/tests/card_guard_source_test.py
"""
from pathlib import Path
import re, sys

FW = Path(__file__).resolve().parents[1]
FILES = {'card': FW / 'src/notif-v1/notif_card.c', 'geom': FW / 'src/notif-v1/notif_geom.c', 'h': FW / 'src/notif-v1/notif_card.h'}


def norm(text):
    text = re.sub(r'/\*.*?\*/', ' ', text, flags=re.S)
    text = re.sub(r'//[^\n]*', ' ', text)
    return re.sub(r'\s+', ' ', text)


def body(text, name):
    m = re.search(r'\b%s\s*\([^;{]*\)\s*\{' % re.escape(name), text)
    if not m:
        return None
    i, depth = m.end(), 1
    while depth and i < len(text):
        depth += {'{': 1, '}': -1}.get(text[i], 0)
        i += 1
    return text[m.end():i - 1].strip()


CALL = re.compile(r'\b([A-Za-z_]\w*)\s*\(')
KEYWORDS = {'if', 'for', 'while', 'return', 'sizeof', 'switch'}


def calls(text):
    return [m.group(1) for m in CALL.finditer(text) if m.group(1) not in KEYWORDS]


def check(src):
    """src: {'card': text, 'geom': text, 'h': text}; returns the list of broken rules."""
    bad = []
    card, geom, h = norm(src['card']), norm(src['geom']), norm(src['h'])
    # label site
    b = body(card, 'notif_card_long_mode')
    if b != 'tio_lv_label_set_long_mode(label, mode);':
        bad.append('label site: not stock\'s long-mode call alone: %r' % b)
    # S2t
    b = body(card, 'notif_card_measure_font') or ''
    g = [m.start() for m in re.finditer(r'notif_card_on\(\)', b)]
    order = [b.find(s) for s in ('if (!page) return stock;', 'field(page, labels[i])', 'if (!any) return stock;')]
    if len(g) != 1:
        bad.append('S2t: G read %d times, not once' % len(g))
    elif min(order) < 0 or order != sorted(order) or order[-1] > g[0]:
        bad.append('S2t: G is not after the NULL page test and the label loads')
    elif set(calls(b[:g[0]])) - {'field'}:
        bad.append('S2t: a call before G: %s' % sorted(set(calls(b[:g[0]])) - {'field'}))
    else:
        branch = re.search(r'if \(notif_card_on\(\)\) \{(.*?)\} else \{(.*?)\}', b)
        if not branch:
            bad.append('S2t: no G-true / G-false branches')
        else:
            on, off = branch.group(1), branch.group(2)
            if b.count('notif_card_font()') != 1 or 'notif_card_font()' not in on:
                bad.append('S2t: the card font is not made only in the G-true branch')
            if b.count('lock_card_font_slot()') != 1 or 'lock_card_font_slot()' not in off:
                bad.append('S2t: the slot is not looked up only in the G-false branch')
            if 'menu_text_font' in on + off:
                bad.append('S2t: a font written inside a branch')
            tail = b[branch.end():]
            if b.count('menu_text_font(') != 1 or not re.search(r'menu_text_font\(l\[i\], \(void \*\)f, SEL_MAIN\)', tail):
                bad.append('S2t: the labels do not get the one font f after the branches')
            if not re.search(r'if \(!f\) return stock; .*return f;$', tail):
                bad.append('S2t: G false with no font does not return before any write, or f is not returned')
    # H1
    b = body(geom, 'notif_card_geometry') or ''
    want = ('tio_lv_obj_update_layout(card); if (!card || !page || field(page, PAGE_CARD) != card) return; '
            'int on = 0; if (!notif_card_on()) { if (!took_geometry(page)) return; } '
            'else { if (!notif_card_font_on(page)) return; on = notif_geom_applies(page); } ')
    if not b.startswith(want):
        bad.append('H1: not the stock call, the card/page test, G, then on G false only the took-geometry test (TMG24 F2) '
                   'and on G true the font check, before anything else')
    if b.count('notif_card_on()') != 1 or b.count('notif_card_font_on(') != 1 or b.count('took_geometry(') != 1:
        bad.append('H1: G, the font check or the took-geometry test not exactly once')
    # TMG24 F2: the took-geometry test reads only: the slot first (no card font this boot: no getter call), then the
    # icon's NULL test, then the opa getter; it writes nothing and reads no G
    b = body(geom, 'took_geometry') or ''
    want = ('if (!notif_card_font_made()) return 0; void *icon = field(page, PAGE_ICON); '
            'if (!icon) return 0; return (uint32_t)(uintptr_t)tio_lv_obj_get_style_prop(icon, PART_MAIN, STYLE_OPA) == '
            'NOTIF_GEOM_ICON_OPA;')
    if b != want:
        bad.append('took_geometry: not the slot test, the icon\'s NULL test, then the opa read alone: %r' % b)
    # H3
    b = body(geom, 'notif_card_lift_y') or ''
    want = ('if (!page || !page[PAGE_ITEM_ON] || page[PAGE_ITEM_MODE] != 1) return stock_y; '
            'if (!notif_card_on()) return stock_y; if (!notif_card_font_on(page)) return stock_y; '
            'return notif_geom_applies(page) ? NOTIF_GEOM_LIFT_Y : stock_y;')
    if b != want:
        bad.append('H3: not the loads, G, the font check, then the geometry\'s test')
    # G
    b = body(h, 'notif_card_on') or ''
    if b != '#if TIO_BOARD return tb_guard_on(); #else return false; #endif':
        bad.append('G: notif_card_on is not tb_guard_on() under TIO_BOARD, false otherwise: %r' % b)
    n = sum(len(re.findall(r'\btb_guard_on\s*\(', norm(t))) for t in src.values())
    if n != 2:   # the declaration and the one call, both in notif_card.h
        bad.append('G: tb_guard_on named %d times in the card files, not 2 (its declaration and notif_card_on)' % n)
    # the font check
    b = body(card, 'notif_card_font_on') or ''
    if not b.startswith('if (!page) return 0;'):
        bad.append('font check: the NULL page test is not first')
    i, j = b.find('if (!l) continue;'), b.find('tio_lv_obj_get_style_prop(')
    if i < 0 or j < 0 or j < i or b.count('tio_lv_obj_get_style_prop(') != 1:
        bad.append('font check: the style getter is not after the label\'s NULL test')
    if 'notif_card_on' in b:
        bad.append('font check: reads G itself (its callers read G first)')
    # TMG24 F2: the font-made test is the one slot lookup alone (read only, no G, no font made)
    b = body(card, 'notif_card_font_made') or ''
    if b != 'const void **slot = lock_card_font_slot(); return slot && *slot;':
        bad.append('notif_card_font_made: not the slot lookup alone: %r' % b)
    return bad


def text():
    return {k: p.read_text() for k, p in FILES.items()}


fails = check(text())
for f in fails:
    print('FAIL ' + f)
if not fails:
    print('ok   the tree: the label site, S2t, H1, H3, G and the font check keep their order')


def mut(key, old, new):
    t = text()
    if t[key].count(old) != 1:
        return None
    t[key] = t[key].replace(old, new)
    return t


G1 = '  if (!notif_card_on()) {                    /* G false: nothing written, stock\'s values stand, unless this card object */\n'
FC1 = ('    if (!notif_card_font_on(page)) return;   /* the labels are not on the card font yet: stock\'s look until the layout\n'
       '                                                pass that sets the font, which moves the font and the look together */\n')
TG1 = '    if (!took_geometry(page)) return;        /* took the geometry earlier this boot (TMG24 F2): then the restore below */\n'
CHK1 = '  if (!card || !page || field(page, PAGE_CARD) != card) return;\n'
ON1 = '  int on = 0;\n'
MUTANTS = (
    ('G before the NULL checks (H1)', 'geom', CHK1 + ON1 + G1, ON1 + '  (void)notif_card_on();\n' + CHK1 + G1),
    ('G inverted (H1)', 'geom', 'if (!notif_card_on()) {', 'if (notif_card_on()) {'),
    ('the restore run on G false (H1)', 'geom', G1, '  tio_lv_obj_set_style_radius(field(page, PAGE_PANEL), STOCK_RADIUS, SEL_MAIN);\n' + G1),
    ('the restore run on G false before the took-geometry test (H1; TMG24 F2)', 'geom', TG1, '    tio_lv_obj_set_style_radius(field(page, PAGE_PANEL), STOCK_RADIUS, SEL_MAIN);\n' + TG1),
    ('the stepped intensity run before G (H1; tmg23n(6b) under the guard)', 'geom', G1, '  intensity(page, notif_geom_applies(page));\n' + G1),
    ('the stepped intensity run before the font check (H1)', 'geom', FC1, '  intensity(page, notif_geom_applies(page));\n' + FC1),
    ('the font check dropped (H1)', 'geom', FC1, ''),
    ('the took-geometry test dropped: the restore on every G false (H1; TMG24 F2)', 'geom', TG1, ''),
    ('the took-geometry test without the slot test: a getter call on a boot whose G is false throughout (TMG24 F2)', 'geom',
     '  if (!notif_card_font_made()) return 0;     /* no G-true pass this boot */\n', ''),
    ('the took-geometry test writing (TMG24 F2)', 'geom', '  if (!icon) return 0;                       /* the getter asserts on NULL */\n',
     '  if (!icon) return 0;\n  menu_opa(icon, NOTIF_GEOM_STOCK_OPA, SEL_MAIN);\n'),
    ('the font check dropped (H3)', 'geom', '  if (!notif_card_font_on(page)) return stock_y;', '  if (0) return stock_y;'),
    ('the font check before G (H3)', 'geom', 'if (!notif_card_on()) return stock_y;', 'if (!notif_card_font_on(page) || !notif_card_on()) return stock_y;'),
    ('G inverted (H3)', 'geom', 'if (!notif_card_on()) return stock_y;', 'if (notif_card_on()) return stock_y;'),
    ('the label site setting a font', 'card', '  tio_lv_label_set_long_mode(label, mode);   /* stock\'s call alone: no font here (see the file comment) */\n',
     '  tio_lv_label_set_long_mode(label, mode);\n  const TFTFont *f = notif_card_font();\n  if (f) menu_text_font(label, (void *)f, 0);\n'),
    ('the helper taking r6 and the labels from two reads', 'card', 'if (!f) return stock;', 'if (!f || !notif_card_on()) return stock;'),
    ('G before the loads (S2t)', 'card', '  if (!page) return stock;\n  void *l[', '  if (!page) return stock;\n  (void)notif_card_on();\n  void *l['),
    ('the card font made on G false (S2t)', 'card', 'if (slot && *slot) f = stock;', 'if (slot && *slot) f = notif_card_font();'),
    ('the getter given a NULL label', 'card', '    if (!l) continue;', '    if (0) continue;'),
    ('the guard replaced by true', 'h', '  return tb_guard_on();', '  return true;'),
)
for what, key, old, new in MUTANTS:
    t = mut(key, old, new)
    if t is None:
        fails.append('mutant "%s": its text is not in the tree once' % what)
    elif not check(t):
        fails.append('mutant "%s" passes the gate' % what)
    else:
        print('ok   refused: %s' % what)
for f in fails:
    print('FAIL ' + f)
if fails:
    sys.exit(1)
print('card_guard_source_test: PASS (the four card sites: G after the loads and before every call of ours, G false writes '
      'nothing (but the TMG24 F2 restore on a card that took the geometry), one G read per call; %d mutants refused)' % len(MUTANTS))
