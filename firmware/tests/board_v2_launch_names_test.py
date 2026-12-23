#!/usr/bin/env python3
"""The seven package names the board opens by name (src/board-emu-v2/tb_select.h, tb_open_package) are names in stock's
own app table, read from the stock AP itself, and the board leaves out exactly two rows of it: the focus mode entry
(row 7), which switches Do Not Disturb on and is not an app, and Translation (row 8), which the board has no tile for.

The table is found the way tests/remote_app_name_test.py finds it, with that file's own functions: stock's id-to-index
loop and the entry lookup that calls it, each of which must occur exactly once in the image (1.0.7.22: 9 entries of 20
bytes). This file holds no stock address and prints names only as SHA-256 and length. Host only: no device, nothing
written.

  python3 -I firmware/tests/board_v2_launch_names_test.py --stock <the tree's stock ZIP> [--select <tb_select.h>]
"""
from pathlib import Path
import argparse, hashlib, importlib.util, re, struct

FW = Path(__file__).resolve().parents[1]
LEFT_OUT = [7, 8]   # the rows the board does not open: focus mode, Translation


def load(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def stock_names(path):
    """(names of stock's app table in its order, the other ids stock's entry lookup knows)."""
    chain = load(FW/'tests/remote_app_name_test.py', 'board_launch_names_chain')
    rebase = load(FW/'tools/rebase_apply.py', 'board_launch_names_rebase')
    ap = chain.read_ap(path)
    h = struct.unpack_from('<%dH' % (len(ap) // 2), ap)
    _table, _function, names, extra, _how = chain.CHAINS[chain.tree_base()](ap, rebase, h)
    return names, extra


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
    stock, extra = stock_names(args.stock)
    board = board_names(args.select)
    # The test strip's Missing tile (compiled only with TB_TEST_STRIP) opens a name that must be in no
    # stock table; it is checked apart from the seven real entries.
    tests = [(app, n) for app, n in board if app.startswith('TB_APP_TEST_')]
    board = [(app, n) for app, n in board if not app.startswith('TB_APP_TEST_')]
    assert [app for app, _ in tests] == ['TB_APP_TEST_MISSING'], 'test entries in tb_open_package: %s' % [a for a, _ in tests]
    assert all(n not in stock + extra for _, n in tests), 'the Missing test name is a name stock knows'
    assert len(set(stock)) == len(stock), 'the stock table names an app twice'
    assert len(board) == 7, 'tb_open_package names %d apps, want 7' % len(board)
    assert len({n for _, n in board}) == 7 and len({app for app, _ in board}) == 7, 'tb_open_package repeats an app or a name'
    for app, name in board:
        assert name in stock, '%s opens sha256=%s,len=%d, which is not a name in stock\'s app table' % (
            app, hashlib.sha256(name).hexdigest(), len(name))
    missing = [i for i, n in enumerate(stock) if n not in {m for _, m in board}]
    assert missing == LEFT_OUT, 'the board leaves out stock rows %s, want %s' % (missing, LEFT_OUT)
    print('PASS board launch names: the 7 names of tb_open_package are rows %s of stock\'s app table (%d entries); rows %s are not '
          'opened (%s); the test strip\'s Missing name is none stock knows' % (
              sorted(stock.index(n) for _, n in board), len(stock), LEFT_OUT,
              '; '.join('sha256=%s,len=%d' % (hashlib.sha256(stock[i]).hexdigest(), len(stock[i])) for i in LEFT_OUT)))


if __name__ == '__main__':
    main()
