#!/usr/bin/env python3
"""The features that make the phone ask for the glasses' status by itself (FeaturesAsk in TDPhoneBridge.m).

usage: features_ask.py <ios-addon>

TDGlassesCapsRefresh asks only while one of the features in FeaturesAsk's list is on. Every page that calls it to learn the caps
(the Developer rows greyed until a caps bit, the pages that read one) must have its feature in that list, or the page waits for
caps that are never asked for whenever the host runs that feature without the others. Each caller is named below with its
feature; a new caller fails here until it is added, and a listed feature that is no feature of FeatureList.h fails too."""
import re
import sys
from pathlib import Path

CALLERS = {'BatteryInfoUI.m': 'battery', 'BoardSend.m': 'board', 'FlashDumpUI.m': 'flashCopy', 'GlassesLockUI.m': 'lock', 'GlassesShellUI.m': 'glassesShell',
           'GlassesShotUI.m': 'screenshot', 'MenuLayoutUI.m': 'menu'}

root = Path(sys.argv[1])
bridge = (root / 'TDPhoneBridge.m').read_text()
m = re.search(r'static BOOL FeaturesAsk\(void\)\{\n const TIOFeature asking\[\]=\{([^}]*)\};', bridge)
if not m: raise SystemExit('FAIL features-ask: no asking[] list in FeaturesAsk (TDPhoneBridge.m)')
asking = [a.strip().removeprefix('TIOFeature_') for a in m.group(1).split(',')]
features = set(re.findall(r'^\s*X\((\w+),', (root / 'FeatureList.h').read_text(), re.M))
callers = sorted(p.name for p in root.glob('*.m') if p.name != 'TDPhoneBridge.m' and not p.name.endswith('Tests.m') and 'TDGlassesCapsRefresh()' in p.read_text())
faults = [f'{c}: calls TDGlassesCapsRefresh but is not named in features_ask.py' for c in callers if c not in CALLERS]
faults += [f'{c}: named here but no longer calls TDGlassesCapsRefresh' for c in CALLERS if c not in callers]
faults += [f'{c}: its feature {CALLERS[c]} is not in FeaturesAsk' for c in callers if c in CALLERS and CALLERS[c] not in asking]
faults += [f'{n}: no feature of FeatureList.h' for n in asking if n not in features]
if faults: raise SystemExit('FAIL features-ask:\n  ' + '\n  '.join(dict.fromkeys(faults)))
print(f'features-ask: PASS ({len(callers)} callers, {len(asking)} features asking: {", ".join(asking)})')
