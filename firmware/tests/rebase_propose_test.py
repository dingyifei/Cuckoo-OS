#!/usr/bin/env python3
"""The committed 1.0.5.12 -> 1.0.6.11 rebase table reproduces from its inputs, and the call-site extension (TMG20,
rebase_derive.py addCallSites) adds nothing but its own rows.

Two runs of tools/rebase_derive.py --propose, each in its own process (the two run at the same time), with the inputs the table records (the
readiness TSV, the old-tree export and both stock ZIPs, under $TURBO_INPUTS):
  1. as the tool is: the output equals baseline/rebase-1.0.5.12-to-1.0.6.11.json byte for byte;
  2. with REVIEWED_UNIVERSE_CHANGES['1.0.6.11']['addCallSites'] removed: the output equals the committed table with the
     call-site edit rows and provenance.reviewed.universe.addCallSites taken out, written the way the tool writes
     (json, indent 1, UTF-8, a final newline), byte for byte. So with no call site listed, the tool writes exactly what
     it wrote before the extension.
Offline; writes only to a temporary folder."""
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

FW = Path(__file__).resolve().parents[1]
REPO = FW.parent
TABLE = FW/'baseline/rebase-1.0.5.12-to-1.0.6.11.json'
RUN = r'''
import importlib.util, sys
spec = importlib.util.spec_from_file_location('rebase_derive', sys.argv[1])
der = importlib.util.module_from_spec(spec); spec.loader.exec_module(der)
if sys.argv[2] == 'without-call-sites':
    der.REVIEWED_UNIVERSE_CHANGES['1.0.6.11'].pop('addCallSites')
sys.exit(der.main(sys.argv[3:]))
'''


def written(table):
    return (json.dumps(table, indent=1, ensure_ascii=False) + '\n').encode()


def propose(mode, inputs, out):
    """Starts one --propose run; finish() waits for it and returns the table it wrote."""
    args = ['--propose', str(inputs/'decomp/dirty/si/port-readiness-1.0.6.11/sites_final_1.0.6.11.tsv'),
            '--old-tree', str(inputs/'decomp/dirty/port/f2/table/accept/tmg11/firmware'),
            '--stock-old', str(REPO/'firmware-research/strix-1.0.5.12/stock/Strix-OS-1.0.5.12-original.zip'),
            '--stock-new', str(inputs/'tmg12-emu/stock/Strix-OS-1.0.6.11-members-canonical.zip'),
            '--from', '1.0.5.12', '--to', '1.0.6.11', '--inputs-root', str(inputs),
            '--out', str(out/(mode + '.json')), '--report', str(out/(mode + '-report.json'))]
    return mode, out, subprocess.Popen([sys.executable, '-I', '-c', RUN, str(FW/'tools/rebase_derive.py'), mode] + args,
                                       cwd=REPO, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)


def finish(run):
    mode, out, process = run
    stdout, stderr = process.communicate()
    assert process.returncode == 0, '%s: rebase_derive --propose failed:\n%s%s' % (mode, stdout[-2000:], stderr[-2000:])
    return (out/(mode + '.json')).read_bytes()


def main():
    inputs = Path(os.environ.get('TURBO_INPUTS', ''))
    assert inputs.is_dir(), 'set TURBO_INPUTS to the inputs folder'
    committed = TABLE.read_bytes()
    table = json.loads(committed)
    assert written(table) == committed, 'the committed table is not in the form the tool writes'
    sites = [e for e in table['edits'] if e['role'].startswith('Call site ')]
    assert sites and 'addCallSites' in table['provenance']['reviewed']['universe'], 'the committed table has no call site'
    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp)
        runs = [propose('as-is', inputs, out), propose('without-call-sites', inputs, out)]
        try:
            full, bare = finish(runs[0]), finish(runs[1])
        finally:
            for _mode, _out, process in runs:
                if process.poll() is None:
                    process.kill()
                    process.wait()
        assert full == committed, 'rebase_derive --propose does not reproduce the committed table byte for byte'
    expected = json.loads(committed)
    expected['edits'] = [e for e in expected['edits'] if not e['role'].startswith('Call site ')]
    del expected['provenance']['reviewed']['universe']['addCallSites']
    assert bare == written(expected), 'without addCallSites the table differs from the committed one in more than the call-site rows'
    print('rebase propose PASS: the committed table reproduces byte for byte (%d edits, %d link.ld rows); without '
          'addCallSites the output is the same table less its %d call-site row(s) and their provenance entry, byte for byte'
          % (len(table['edits']), len(table['linkld']), len(sites)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
