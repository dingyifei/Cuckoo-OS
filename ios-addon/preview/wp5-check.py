#!/usr/bin/env python3
"""Check the WP5 preview matrix produced by wp5-screens.sh."""
import hashlib
import json
import os
import re
import sys
from pathlib import Path

FIXTURES = (
    'unavailable', 'missing-key', 'auto-on', 'ready-download', 'download-open',
    'stale-version', 'ready-authorize', 'authorized', 'installing', 'failed',
    'full-directory', 'installer-read', 'installer-b', 'look-check', 'look-previous', 'look-busy',
)
# Step 1 opened from the step strip in fixtures that start on a later step: name -> (fixture, passed checks opened).
STEP_ONE_VIEWS = {
    'step1-stale-version': ('stale-version', False),
    'step1-failed': ('failed', False),
    'step1-passed': ('ready-download', True),
    'step1-package-late': ('ready-download', False),   # --ota-package-late: the package check runs, then fails
}
# The Turbo pages: Home (hub), Glasses, Settings and Developer. Recordings, Transcript cleanup and Lifelog are one page
# behind Home's Recordings tile, not a Turbo page.
PAGES = ('hub', 'glasses', 'settings', 'developer')
STEMS = PAGES + tuple(f'ota-{name}' for name in FIXTURES + tuple(STEP_ONE_VIEWS))
# Each page's group titles in order; Home's tiles sit above its table and Home has no group, and untitled groups are ''.
GROUPS = {
    'hub': ([], []),
    'glasses': (['Firmware', 'On the glasses', 'Protect', ''], ['固件', '眼镜上', '保护', '']),
    'settings': (['Assistant', 'Voice', 'Privacy and data', 'App', ''], ['助手', '语音', '隐私与数据', '应用', '']),
    'developer': (['Logs', 'Status', 'Tests', 'Labs', 'Tools'], ['日志', '状态', '测试', '实验室', '工具']),
}
# Rows a page must have. Home has no rows (its tiles are not table rows); the group check above pins that.
REQUIRED = {'hub': set(), 'glasses': {'hub-experimentalOTA', 'hub-textSize', 'hub-glassesLock', 'hub-chargeLimit', 'hub-glassesBattery'},
            'settings': {'hub-language', 'hub-mode', 'hub-developer', 'hub-about'}, 'developer': {'hub-featureCodes', 'hub-status', 'hub-batteryLab'}}
EXPECTED_OTA = {
    'missing-key': (1, False),
    'auto-on': (1, False),
    'ready-download': (2, True),
    'download-open': (2, True),
    'stale-version': (3, False),
    'ready-authorize': (3, True),
    'authorized': (3, True),
    'installing': (3, False),
    'failed': (3, True),
    'full-directory': (2, True),
    'installer-read': (3, False),
    'installer-b': (3, False),
    'look-check': (3, False),
    'look-previous': (3, False),
    'look-busy': (3, False),
    'step1-stale-version': (1, True),
    'step1-failed': (1, False),
    'step1-passed': (1, True),
    'step1-package-late': (1, False),
}
# Step 1 (S11): a card names the version on the glasses and the one in this app over one pill; only the checks that need
# the user are listed, in full, the version read under Before install, and the passed checks fold into one row.
#   name -> (groups as (English title, Chinese title, row ids), passed count, pill tone, Continue enabled)
PICKER = ('Firmware to install', '要安装的固件', ['ota-package-picker-row'])
NEEDS = ('Needs you', '需要你处理')
LATER = ('Before install', '安装前', ['ota-check-version'])
FOLDED = ('', '', ['ota-passed'])
STEP_ONE = {
    'missing-key': ([PICKER, NEEDS + (['ota-check-autoUpdate'],), LATER, FOLDED], 3, 'needs', False),
    'auto-on': ([PICKER, NEEDS + (['ota-check-autoUpdate'],), LATER, FOLDED], 3, 'needs', False),
    'step1-stale-version': ([PICKER, LATER, FOLDED], 4, 'ready', True),
    'step1-failed': ([PICKER, FOLDED], 5, 'stopped', False),
    'step1-passed': ([PICKER, LATER, ('', '', ['ota-passed', 'ota-check-package', 'ota-check-source', 'ota-check-protect',
                                               'ota-check-autoUpdate'])], 4, 'ready', True),
    'step1-package-late': ([PICKER, NEEDS + (['ota-check-package'],), LATER, FOLDED], 3, 'needs', False),
}
# The installer row and the recovery backup row show their whole text on purpose (configureInstaller and configureLook in
# ExperimentalOTAUI.m): what to do next stands only there. They wrap and have no limit, but the row must be there in these
# fixtures, and its text must not be missing or shortened.
WHOLE_TEXT = {'ota-check-installer': ('installer-read', 'installer-b'), 'ota-check-look': ('look-check', 'look-previous', 'look-busy')}
FOLD_WORDS = {'en': ('{} checks passed', 'Show', 'Hide'), 'zh': ('{} 项检查已通过', '展开', '收起')}
STOPPED = 'unexpected slice'   # the failed fixture's failure (OTAWizardModel.m), shown in full on the card


def firmware_name():
    """The build of our firmware that this preview installs: the wizard's subtitle and card name it. It is the first package of
    the release that preview/build.sh builds: TIO_RELEASE, or the newest that lists its ZIP."""
    releases = json.loads((Path(__file__).resolve().parent.parent / 'releases.json').read_text())['releases']
    name = os.environ.get('TIO_RELEASE') or max((n for n in releases if 'zip' in releases[n]['packages'][0]), key=lambda n: int(n[1:]))
    return releases[name]['packages'][0]['label']


def check_step_one(name, case, lang, report, primary, failures):
    groups, passed, tone, enabled = STEP_ONE[case]
    sections = report.get('sections', [])
    titles = [section.get('title', '') for section in sections]
    want = [group[0 if lang == 'en' else 1] for group in groups]
    if titles != want:
        failures.append(f'{name}: step 1 groups {titles!r} != {want!r}')
    # The headers on screen say the same: a check that changes state with the same rows open still redraws its group title.
    shown = [section.get('shownTitle') for section in sections]
    if any(seen is not None and seen != title for seen, title in zip(shown, titles)):
        failures.append(f'{name}: step 1 headers on screen {shown!r} != {titles!r}')
    ids = [[row.get('id', '') for row in section.get('rows', [])] for section in sections]
    if ids != [group[2] for group in groups]:
        failures.append(f'{name}: step 1 rows {ids!r} != {[group[2] for group in groups]!r}')
    rows = {row.get('id', ''): row for section in sections for row in section.get('rows', [])}
    fold, show, hide = FOLD_WORDS[lang]
    folded = rows.get('ota-passed', {})
    opened = len(groups[-1][2]) > 1
    if folded.get('title') != fold.format(passed) or folded.get('status') != (hide if opened else show):
        failures.append(f'{name}: passed row {folded.get("title")!r} / {folded.get("status")!r}')
    for identifier, row in rows.items():
        if identifier.startswith('ota-check-') and (not row.get('status', '').strip() or row.get('status', '').endswith('…')):
            failures.append(f'{name}: {identifier} does not show its status in full: {row.get("status")!r}')
    # The pill and Continue read the same rule: ready exactly when Continue is enabled; "needs you" never beside it.
    summary, card = report.get('otaSummary') or {}, report.get('otaCard') or {}
    is_enabled = bool(primary) and primary.get('enabled') is True
    if summary.get('tone') != tone or is_enabled is not enabled or (summary.get('tone') == 'ready') is not is_enabled:
        failures.append(f'{name}: pill {summary!r} beside Continue enabled={is_enabled}')
    if bool(report.get('otaReason')) is not (tone == 'needs'):
        failures.append(f'{name}: reason under Continue {report.get("otaReason")!r} with a {tone} pill')
    if firmware_name() not in card.get('label', '') or not summary.get('word') or summary.get('word') not in card.get('value', ''):
        failures.append(f'{name}: card {card!r} does not name {firmware_name()} or its pill')
    # The firmware that runs, by its build code; missing-key is the case without an answer. A stopped install has no such line.
    line = ('Firmware now', '当前固件')[lang != 'en']
    runs = ('Not known', '未知')[lang != 'en'] if case == 'missing-key' else ('Cuckoo OS ', '咕咕OS ')[lang != 'en'] + firmware_name()
    label = card.get('label', '')
    if (line in label) is (tone == 'stopped') or (tone != 'stopped' and runs not in label.split(line)[-1]):
        failures.append(f'{name}: card {label!r} does not say {line!r} {runs!r}, or says it after a stopped install')
    if (STOPPED in card.get('value', '')) is not (tone == 'stopped'):
        failures.append(f'{name}: card value {card.get("value")!r} and the stopped install')


def has_cjk(value):
    return any(0x4E00 <= ord(char) <= 0x9FFF for char in str(value))


def home_labels(report):
    """What VoiceOver reads on Home's status card, tiles and gear (their hub- ids in the report's kit facts)."""
    return [str(fact.get('label', '')) for fact in report.get('kit', [])
            if isinstance(fact, dict) and str(fact.get('id', '')).startswith('hub-')]


def check(out):
    failures = []
    reports = {}
    expected_names = {f'{stem}-{lang}' for stem in STEMS for lang in ('en', 'zh')}
    found_png = {path.stem for path in out.glob('*.png')}
    found_json = {path.stem for path in out.glob('*.json') if path.name != 'ui-report.json'}
    if found_png != expected_names:
        failures.append(f'PNG matrix mismatch: missing={sorted(expected_names-found_png)} extra={sorted(found_png-expected_names)}')
    if found_json != expected_names:
        failures.append(f'JSON matrix mismatch: missing={sorted(expected_names-found_json)} extra={sorted(found_json-expected_names)}')
    for name in sorted(expected_names):
        png = out / f'{name}.png'
        report_file = out / f'{name}.json'
        if png.is_file() and png.stat().st_size <= 40 * 1024:
            failures.append(f'{name}: PNG is not larger than 40 KiB')
        if not report_file.is_file():
            continue
        try:
            report = json.loads(report_file.read_text())
        except (OSError, UnicodeError, json.JSONDecodeError) as error:
            failures.append(f'{name}: unreadable JSON: {error}')
            continue
        if not isinstance(report, dict):
            failures.append(f'{name}: report is not an object')
            continue
        # The old TMG2 release by name; TMG20 and later are not it.
        if re.search(r'TMG2(?![0-9])', json.dumps(report, ensure_ascii=False)):
            failures.append(f'{name}: contains TMG2')
        sections = report.get('sections', [])
        buttons = report.get('buttons', [])
        if not isinstance(sections, list) or not isinstance(buttons, list):
            failures.append(f'{name}: sections/buttons are not arrays')
            continue
        if any(not isinstance(section, dict) or not isinstance(section.get('rows', []), list) for section in sections):
            failures.append(f'{name}: malformed section rows')
            continue
        if any(not isinstance(button, dict) for button in buttons):
            failures.append(f'{name}: malformed button')
            continue
        reports[name] = report
        lang = name.rsplit('-', 1)[-1]
        if lang == 'en':
            strings = [report.get('screen', ''), report.get('subtitle', '')]
            strings += [section.get('title', '') for section in sections if isinstance(section, dict)]
            strings += [row.get(field, '') for section in sections if isinstance(section, dict)
                        for row in section.get('rows', []) if isinstance(row, dict)
                        for field in ('title', 'status')]
            strings += [button.get('title', '') for button in buttons]
            strings += [step.get('label', '') for step in report.get('steps', []) if isinstance(step, dict)]
            strings += home_labels(report) if name.startswith('hub-') else []
            if any(has_cjk(value) for value in strings):
                failures.append(f'{name}: CJK in English UI text')
        else:
            titles = [section.get('title', '') for section in sections if isinstance(section, dict)]
            if name.startswith('hub-'):
                # Home has no groups: its words are the status card's and the tiles'.
                if not any(has_cjk(label) for label in home_labels(report)):
                    failures.append(f'{name}: no Chinese on the status card or the tiles')
            elif not any(titles):
                failures.append(f'{name}: no non-empty section title')
            if any(title and not has_cjk(title) for title in titles):
                failures.append(f'{name}: section title lacks CJK')
        limit = 40 if lang == 'en' else 26   # ShortStatus in ExperimentalOTAUI.m
        for section in sections:
            if not isinstance(section, dict):
                failures.append(f'{name}: malformed section')
                continue
            for row in section.get('rows', []):
                if not isinstance(row, dict):
                    failures.append(f'{name}: malformed row')
                    continue
                status = row.get('status', '')
                if row.get('id') in WHOLE_TEXT:
                    if not status.strip() or status.endswith('…'):
                        failures.append(f'{name}: {row["id"]} does not show its whole text: {status!r}')
                elif len(status) > limit:
                    failures.append(f'{name}: status too long for {row.get("id", "")}: {len(status)}>{limit}')
                elif status.endswith('…') and ('Cuckoo OS' in status or '咕咕OS' in status):
                    failures.append(f'{name}: {row.get("id", "")} cuts the firmware name or what follows it: {status!r}')

    for identifier, fixtures in WHOLE_TEXT.items():
        for name in (f'ota-{fixture}-{lang}' for fixture in fixtures for lang in ('en', 'zh')):
            if name in reports and not any(row.get('id') == identifier for section in reports[name].get('sections', []) for row in section.get('rows', []) if isinstance(row, dict)):
                failures.append(f'{name}: {identifier} is missing')

    for lang in ('en', 'zh'):
        seen = set()
        for page in PAGES:
            report = reports.get(f'{page}-{lang}')
            if not report:
                continue
            sections = report.get('sections', [])
            titles = [section.get('title', '') for section in sections]
            expected = GROUPS[page][0 if lang == 'en' else 1]
            if titles != expected:
                failures.append(f'{page}-{lang}: group order {titles!r} != {expected!r}')
            ids = [row.get('id', '') for section in sections for row in section.get('rows', [])]
            missing = REQUIRED[page] - set(ids)
            if missing:
                failures.append(f'{page}-{lang}: rows missing {sorted(missing)}')
            # Every row is a route under its own key, and each route is on one page only.
            for identifier in ids:
                if not identifier.startswith('hub-'):
                    failures.append(f'{page}-{lang}: non-hub row id {identifier!r}')
                if identifier in seen:
                    failures.append(f'{page}-{lang}: duplicate route {identifier!r}')
                seen.add(identifier)
            # One element per row, its title alone: no description under a title.
            for section in sections:
                for row in section.get('rows', []):
                    label = row.get('axLabel', '')
                    if not label.strip() or ', ' in label or '，' in label:
                        failures.append(f'{page}-{lang}: row {row.get("id", "")!r} is not one element with its title alone: {label!r}')

        for fixture in FIXTURES + tuple(STEP_ONE_VIEWS):
            name = f'ota-{fixture}-{lang}'
            report = reports.get(name)
            if not report:
                continue
            if firmware_name() not in report.get('subtitle', ''):
                failures.append(f'{name}: subtitle does not name {firmware_name()}')
            steps = report.get('steps', [])
            buttons = {button.get('id'): button for button in report.get('buttons', [])}
            primary = buttons.get('ota-primary')
            if fixture == 'unavailable':
                if steps:
                    failures.append(f'{name}: unavailable has visible steps')
                if primary and not primary.get('hidden'):
                    failures.append(f'{name}: unavailable has visible primary button')
                if report.get('otaCard') or report.get('otaSummary'):
                    failures.append(f'{name}: unavailable shows the step-1 card')
                continue
            if [step.get('id') for step in steps] != ['ota-step-1', 'ota-step-2', 'ota-step-3']:
                failures.append(f'{name}: expected exactly three ordered steps')
            selected = [index for index, step in enumerate(steps, 1) if step.get('selected')]
            expected_step, expected_enabled = EXPECTED_OTA[fixture]
            if selected != [expected_step]:
                failures.append(f'{name}: selected step {selected} != {[expected_step]}')
            if not primary or primary.get('hidden') or primary.get('enabled') is not expected_enabled:
                failures.append(f'{name}: primary visibility/enabled state incorrect')
            if expected_step == 1:
                check_step_one(name, fixture, lang, report, primary, failures)
            elif report.get('otaCard') or report.get('otaSummary'):
                failures.append(f'{name}: the step-1 card shows on step {expected_step}')
            if fixture == 'authorized':
                secondary = buttons.get('ota-secondary')
                if not secondary or secondary.get('hidden'):
                    failures.append(f'{name}: revoke button not visible')
            if fixture == 'full-directory':
                secondary = buttons.get('ota-secondary')
                if not secondary or secondary.get('hidden') or secondary.get('enabled') is not True:
                    failures.append(f'{name}: continue button not visible and enabled')

    en_png = out / 'hub-en.png'
    zh_png = out / 'hub-zh.png'
    if en_png.is_file() and zh_png.is_file():
        if hashlib.md5(en_png.read_bytes()).digest() == hashlib.md5(zh_png.read_bytes()).digest():
            failures.append('hub-en and hub-zh screenshots are identical')

    summary = {'pass': not failures, 'cases': len(expected_names), 'checkedReports': len(reports), 'failures': failures}
    out.mkdir(parents=True, exist_ok=True)
    (out / 'ui-report.json').write_text(json.dumps(summary, indent=2, ensure_ascii=False) + '\n')
    if failures:
        print('WP5 CHECK FAIL')
        for failure in failures:
            print(f'- {failure}')
        return 1
    print(f'WP5 CHECK PASS: {len(expected_names)} PNGs and {len(expected_names)} reports')
    return 0


if __name__ == '__main__':
    if len(sys.argv) != 2:
        print('Usage: wp5-check.py SHOTS_DIRECTORY', file=sys.stderr)
        raise SystemExit(2)
    raise SystemExit(check(Path(sys.argv[1])))
