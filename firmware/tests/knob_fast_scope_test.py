"""Where fast knob turns may reach. Host only, source reading, no compile.

  python3 -I firmware/tests/knob_fast_scope_test.py

The rule (src/common-v1/knob_fast.h) moves several items for one step, which is right in a long list and wrong where every
step is a decision. So the callers are listed here, and a new one has to be added on purpose:

  rule       the header's two entry points are called only by remote_native.c (the app list's counts) and board.c
             knob_steps (the board's selections and its schedule list), and the turn over joined ends only by
             remote_native.c;
  callers    tio_knob_counts and tio_knob_wrap (whether the app list goes on past an end) only from menu10.c m8_hook_knob;
             tio_knob_fast only from board.c knob_steps; knob_steps only from the schedule list's and the selection's code;
  never      PIN entry, music, the camera page, My apps, Focus, the notification card's paging and the common page and
             music input name nothing of it, so a step there stays one step.

Comments are ignored, so prose about the rule is free. Each rule is also run on a changed copy it must refuse."""
from pathlib import Path
import re

SRC = Path(__file__).resolve().parents[1] / 'src'
HEADER = 'common-v1/knob_fast.h'
NAMES = {  # the name called: {(file, function): calls}
    'tkf_counts': {('global-remote-v1/remote_native.c', 'tio_knob_counts'): 1},
    'tkf_steps': {('board-emu-v2/board.c', 'knob_steps'): 1},
    'tkf_end_turn': {('global-remote-v1/remote_native.c', 'tio_knob_counts'): 1},
    'tkf_end_held': {('global-remote-v1/remote_native.c', 'tio_knob_wrap'): 1},
    'tio_knob_wrap': {('music-runtime-v1/menu10.c', 'm8_hook_knob'): 1},
    'tio_knob_counts': {('music-runtime-v1/menu10.c', 'm8_hook_knob'): 1},
    'tio_knob_fast': {('board-emu-v2/board.c', 'knob_steps'): 1},
    'knob_steps': {('board-emu-v2/board.c', 'list_key'): 1, ('board-emu-v2/board.c', 'board_key'): 1},
}
NEVER = ('lock-v1', 'music-runtime-v1/music_input.h', 'music-runtime-v1/music_service.c', 'camera-v1', 'app-runtime-v1',
         'focus-v1', 'notif-v1', 'common-v1/wheel_input.h', 'common-v1/menu_wheel.h', 'display-runtime-v1')
WORD = re.compile(r'\b(tkf_\w+|TKF_\w+|TKFast|TKFEnd|tio_knob_counts|tio_knob_wrap|tio_knob_fast|knob_fast\.h)\b')


def code(text):
    """The text with comments blanked and line numbers kept."""
    return re.sub(r'/\*.*?\*/|//[^\n]*', lambda m: re.sub(r'[^\n]', ' ', m.group()), text, flags=re.S)


def calls(text, name):
    """The functions that call `name`, by count. A definition starts in column 1 and its body ends at the next '}' there; a
    one-line function is its own line. Declarations and the definition itself are not calls."""
    out, current, inside = {}, None, False
    for line in code(text).split('\n'):
        head = re.match(r'(?:__attribute__\(\([^)]*\)\)\s*)?(?:static\s+|inline\s+|const\s+|extern\s+)*[A-Za-z_]\w*[\s*]+(?:\w+[\s*]+)*(\w+)\(', line)
        body = line
        if head and not line[:1].isspace():
            if line.rstrip().endswith(';') and '{' not in line:
                continue   # a declaration
            current, inside = head.group(1), True
            body = line[head.end():]
        if inside:
            n = len(re.findall(r'\b%s\(' % name, body))
            if n:
                out[current] = out.get(current, 0) + n
        if line.startswith('}') or (head and not line[:1].isspace() and line.rstrip().endswith('}')):
            inside = False
    return out


def problems(files):
    found = []
    for name, want in NAMES.items():
        got = {(rel, fn): n for rel, text in files.items() if rel != HEADER for fn, n in calls(text, name).items()}
        if got != want:
            found.append('%s is called by %s, listed %s' % (name, got, want))
    for rel, text in files.items():
        if rel.startswith(NEVER):
            for m in WORD.finditer(code(text)):
                found.append('%s names %s' % (rel, m.group()))
    return found


def main():
    files = {str(p.relative_to(SRC)): p.read_text(errors='replace') for p in sorted(SRC.rglob('*'))
             if p.suffix in ('.c', '.h', '.inc', '.S') and p.is_file()}
    assert HEADER in files
    bad = problems(files)
    assert not bad, '\n'.join(bad)
    cases = [('lock-v1/lock_native.c', '\nstatic unsigned x(void){return tio_knob_fast(0);}\n'),
             ('lock-v1/lock_native.c', '\nstatic bool x(void){return tio_knob_wrap();}\n'),
             ('music-runtime-v1/music_input.h', '\n#include "../common-v1/knob_fast.h"\n'),
             ('board-emu-v2/board.c', '\nstatic unsigned x(TBTail *t){return knob_steps(t,0,0,40);}\n'),
             ('navigation-runtime-v1/nav_service.c', '\nstatic unsigned x(void){\n  return tkf_steps(0,true,0,2,40);\n}\n')]
    for rel, extra in cases:
        assert rel in files and problems({**files, rel: files[rel] + extra}), 'accepted in %s: %s' % (rel, extra.strip())
    assert not problems({**files, 'lock-v1/lock_native.c': files['lock-v1/lock_native.c'] + '\n/* tio_knob_fast(now) */\n'})
    print('PASS knob fast scope: %d callers as listed, %d places without it, %d changed copies refused'
          % (sum(len(w) for w in NAMES.values()), len(NEVER), len(cases)))


if __name__ == '__main__':
    main()
