"""The stock app each release host is tested on. Without that app its groups are skipped, or pass on less, so test.py
stops when a host of a release in releases.json has none (missing() below).

  python3 -I tests/release_inputs.py   checks the rule itself (test.py does the same each time it loads this file)
"""
from pathlib import Path
from types import SimpleNamespace
import tempfile

# host in releases.json: (stock app, test.py argument, package.env name, the groups that read the app)
HOSTS = {
    '1021-full': ('RayNeo AI 1.0.21 (1)', 'app1021', 'TURBO_APP1021',
                  ('ios1021-host', 'ios1021-full-guard', 'ota-host-1021', 'host-selectors')),
    '1037-full': ('RayNeo AI 1.0.37 (557)', 'app1037', 'TURBO_APP1037',
                  ('ios1037-host', 'ios1037-full-guard', 'ota-host-1037', 'host-selectors')),
}


def missing(hosts, args, selected):
    """One sentence per host without its stock app, for the groups selected(name) keeps; [] when nothing is missing."""
    out = []
    for host in sorted(set(hosts)):
        if host not in HOSTS:
            out.append('release host %s has no stock app in tests/release_inputs.py' % host)
            continue
        app, option, name, readers = HOSTS[host]
        groups = [g for g in readers if selected(g)]
        given = getattr(args, option, None)
        if groups and not (given and (Path(given) / 'Info.plist').is_file()):
            out.append('release host %s needs the stock app %s: pass --%s <Runner.app> (%s in package.env); groups: %s'
                       % (host, app, option, name, ', '.join(groups)))
    return out


def check():
    every, both = (lambda group: True), ['1021-full', '1037-full']
    with tempfile.TemporaryDirectory(prefix='release-inputs-') as folder:
        app = Path(folder)
        (app / 'Info.plist').write_text('')
        none, old = SimpleNamespace(app1021=None), SimpleNamespace(app1021=app)
        new = SimpleNamespace(app1021=None, app1037=app)
        assert not missing(['1021-full'], old, every) and not missing(['1037-full'], new, every)
        assert not missing(both, SimpleNamespace(app1021=app, app1037=app), every)
        for args in (none, SimpleNamespace(), new, SimpleNamespace(app1021=app / 'no')):
            assert len(missing(['1021-full'], args, every)) == 1, args
        # One app is not enough for two hosts, whichever is given, also when the option does not exist yet.
        assert [m.split()[2] for m in missing(both, old, every)] == ['1037-full']
        assert [m.split()[2] for m in missing(both, new, every)] == ['1021-full']
        # Only the groups that run are asked about, and the sentence names them.
        assert not missing(both, none, lambda group: group == 'core')
        assert missing(both, old, lambda group: group == 'host-selectors')[0].endswith('groups: host-selectors')
        assert missing(['9999-full'], old, lambda group: False)   # a host nobody listed here is never passed over


check()
if __name__ == '__main__':
    print('PASS release_inputs: a release host without its stock app is named')
