#!/usr/bin/env python3
"""EMU-ONLY board, stage 2 (BUILD-STAGE2.md section 11, item 7): the seven package names the board opens by name
(src/board-emu-v2/tb_select.h, tb_open_package) are the stock launcher table's names, read from the stock AP itself, and
the one entry the board leaves out is the focus mode entry (row 7), which switches Do Not Disturb on and is not an app.

The table is found the way tests/remote_app_name_test.py finds it (its launch-by-index sequence, a halfword scan that must
find exactly one hit; its 8 entries of 16 bytes; word 0 of each a .data address mapped by rebase_apply.data_offset). This
file holds no stock address and prints names only as SHA-256 and length. Host only: no device, nothing written.

  python3 -I firmware/tests/board_v2_launch_names_test.py --stock <1.0.6.11 members ZIP> [--select <tb_select.h>]
"""
from pathlib import Path
import argparse, hashlib, importlib.util, re, zipfile

FW = Path(__file__).resolve().parents[1]
FOCUS_ENTRY = 7
ENTRIES = 8


def load(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def stock_names(ap):
    import struct
    rebase = load(FW/'tools/rebase_apply.py', 'board_launch_names_rebase')
    h = struct.unpack_from('<%dH' % (len(ap) // 2), ap)
    hits = [i for i in range(len(h) - 6) if h[i] == 0x2807 and h[i + 2] & 0xff00 == 0xd800 and h[i + 3] & 0xff00 == 0x4b00
            and h[i + 4] == 0x0100 and h[i + 5] == 0x5818]
    assert len(hits) == 1, 'launch-by-index: %d candidate sequences, want exactly 1' % len(hits)
    ldr = h[hits[0] + 3]
    at = rebase.FLASH + 2 * (hits[0] + 3)
    table = struct.unpack_from('<I', ap, ((at + 4) & ~3) + 4 * (ldr & 0xff) - rebase.FLASH)[0]
    names = []
    for i in range(ENTRIES):
        word = struct.unpack_from('<I', ap, rebase.data_offset(ap, table + 16 * i))[0]
        off = rebase.data_offset(ap, word)
        end = ap.index(b'\0', off)
        s = ap[off:end]
        assert ap[off - 1] == 0 and 0 < len(s) < 64 and all(0x20 < c < 0x7f for c in s), 'entry %d word 0 is not a string' % i
        names.append(s)
    return names


def board_names(path):
    """tb_open_package's body: each `case TB_APP_X: return "...";`, in order. The function holds no other literal."""
    text = path.read_text()
    head = re.search(r'static inline const char \*tb_open_package\(unsigned app\)\s*\{', text)
    assert head, 'no tb_open_package in %s' % path.name
    depth, i = 1, head.end()
    while depth:
        depth += {'{': 1, '}': -1}.get(text[i], 0); i += 1
    body = text[head.end():i - 1]
    pairs = re.findall(r'case\s+(TB_APP_[A-Z_]+)\s*:\s*return\s+"([^"\\]*)"\s*;', body)
    assert len(re.findall(r'"', body)) == 2 * len(pairs), 'tb_open_package holds a literal outside its case/return pairs'
    return [(app, name.encode()) for app, name in pairs]


def main():
    a = argparse.ArgumentParser()
    a.add_argument('--stock', type=Path, required=True)
    a.add_argument('--select', type=Path, default=FW/'src/board-emu-v2/tb_select.h')
    args = a.parse_args()
    with zipfile.ZipFile(args.stock) as z:
        ap = z.read('nuttx_ap.bin')
    stock = stock_names(ap)
    board = board_names(args.select)
    # Board stage 3a: the test strip's Missing tile (compiled only with TB_TEST_STRIP) opens a name that must be in no
    # stock table; it is checked apart from the seven real entries.
    tests = [(app, n) for app, n in board if app.startswith('TB_APP_TEST_')]
    board = [(app, n) for app, n in board if not app.startswith('TB_APP_TEST_')]
    assert [app for app, _ in tests] == ['TB_APP_TEST_MISSING'], 'test entries in tb_open_package: %s' % [a for a, _ in tests]
    assert all(n not in stock for _, n in tests), 'the Missing test name is a stock launcher table name'
    assert len(stock) == ENTRIES and len(set(stock)) == ENTRIES, 'stock table names are not 8 distinct strings'
    assert len(board) == 7, 'tb_open_package names %d apps, want 7' % len(board)
    assert len({n for _, n in board}) == 7 and len({app for app, _ in board}) == 7, 'tb_open_package repeats an app or a name'
    for app, name in board:
        assert name in stock, '%s opens sha256=%s,len=%d, which is not a stock launcher table name' % (
            app, hashlib.sha256(name).hexdigest(), len(name))
        assert stock.index(name) != FOCUS_ENTRY, '%s opens the focus mode entry (row %d)' % (app, FOCUS_ENTRY)
    missing = [i for i, n in enumerate(stock) if n not in {m for _, m in board}]
    assert missing == [FOCUS_ENTRY], 'the board leaves out stock rows %s, want only row %d' % (missing, FOCUS_ENTRY)
    print('PASS board launch names: the 7 names of tb_open_package are stock launcher table rows %s; row %d (sha256=%s,len=%d) '
          'is not opened; the test strip\'s Missing name is in no stock row' % (sorted(stock.index(n) for _, n in board), FOCUS_ENTRY,
                             hashlib.sha256(stock[FOCUS_ENTRY]).hexdigest(), len(stock[FOCUS_ENTRY])))


if __name__ == '__main__':
    main()
