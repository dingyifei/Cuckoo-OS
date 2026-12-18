#!/usr/bin/env python3
"""The tuner's pitch detector (src/tuner-v1/tuner_pitch.c) a second time, in Python with the same integers.

It serves two purposes. `--vectors` writes tuner_vectors.inc: synthetic signals by recipe and the exact readings the C code
must give (tests/tuner_pitch_test.c compares them bit by bit). `--sweep` prints how far the readings are from the truth on
made-up strings; tests/tuner_pitch_test.c makes the same claims about the C code itself. Needs numpy; nothing in the gate
runs this file. No recording of any kind is used: every signal is computed here."""
import argparse, math, sys
import numpy as np
RATE, N, HOP, CHUNK, TAPS = 16000, 1024, 480, 120, 31
LMIN, LMAX, LSTEP, LONGEST, STRIDE = 12, 412, 2, 640, 4
ONE = 1 << 30
LOW_PASS = np.array([-24,-12,8,50,129,256,439,682,976,1309,1659,1999,2302,2541,2694,2752,2694,2541,2302,1999,1659,1309,976,
                     682,439,256,129,50,8,-12,-24], np.int64)
SINE = np.array([int(math.copysign(math.floor(abs(127*math.sin(2*math.pi*i/256))+.5), math.sin(2*math.pi*i/256)))
                 for i in range(256)], np.int64)
SILENT, UNCLEAR, MIXED, OK = range(4)
KINDS = ('silent', 'unclear', 'mixed', 'ok')

def clip(v): return np.clip(v, -32768, 32767)
def filtered(samples):
    last = dc = 0; y = []
    for x in samples:
        x = int(x); dc += (x-last)*256; last = x; y.append(max(-32768, min(32767, dc >> 8))); dc -= dc >> 7
    y = np.concatenate([np.zeros(TAPS-1, np.int64), np.array(y, np.int64)])
    return clip((np.convolve(y, LOW_PASS, 'valid')+4096) >> 13)

class Window:
    def __init__(self, w): self.w = np.asarray(w, np.int64); self.kept = {}; self.macs = 0
    def like(self):
        out = []
        for lag in range(LMIN, LMAX+1, LSTEP):
            a, b = self.w[:N-lag:STRIDE], self.w[lag::STRIDE]; r = int((a*b).sum()); m = int((a*a+b*b).sum())
            cut = max(0, m.bit_length()-17); num, den = r >> cut, m >> cut
            q = abs(num)*32768//den if den > 0 else 0; out.append(q if num >= 0 else -q); self.macs += len(a)
        return out
    def differ(self, lag):
        if lag not in self.kept:
            a, b = self.w[:N-lag], self.w[lag:]; d = int(((a-b)**2).sum()); m = int((a*a+b*b).sum())
            cut = max(0, m.bit_length()-31); m >>= cut
            self.kept[lag] = min((1 << 32)-1, ((d >> cut) << 30)//m) if m else ONE; self.macs += 3*len(a)
        return self.kept[lag]
    def bottom(self, lag, span):
        f = self.differ; ok = lambda t: LMIN-4 <= t <= LONGEST+4
        for _ in range(4):
            best = lag
            for t in range(lag-span, lag+span+1):
                if ok(t) and f(t) < f(best): best = t
            if best == lag: break
            lag = best
        if not (ok(lag-1) and ok(lag+1)): return None
        l, c, r = f(lag-1), f(lag), f(lag+1)
        if l < c or r < c: return None
        bend = (l-c)+(r-c); part = 0
        if bend:
            cut = max(0, bend.bit_length()-31); b = bend >> cut
            part = (((l-r) >> cut) << 15)//b if l >= r else -((((r-l) >> cut) << 15)//b)
        return (lag << 16)+part, c
    def one_string(self, period):
        length = (N << 16)//period*period >> 16; a = self.w[:length:STRIDE]; step = (1 << 48)//period; e = [0]
        for h in range(1, 9):
            i = ((np.arange(len(a), dtype=np.int64)*(step*h*STRIDE & 0xffffffff)) & 0xffffffff) >> 24
            s = int((a*SINE[i]).sum()) >> 4; c = int((a*SINE[(i+64) & 255]).sum()) >> 4; e.append(s*s+c*c); self.macs += 2*len(a)
        pair = lambda m, n: sum(v for h, v in enumerate(e) if h % m and h % n)*64 < sum(e)
        if (e[1]+e[2])*32 < e[3]+e[4]+e[5] and (period > 213 << 16 or pair(3, 4) or pair(3, 5)): return False
        return all(sum(v for h, v in enumerate(e) if h % d)*8 >= sum(e) for d in (2, 3))

def read(w):
    """(kind, clear, period) of one window, as read_window() in tuner_pitch.c."""
    k = Window(w); read.macs = 0
    if int((k.w*k.w).sum()) >> 10 < 144: return SILENT, 0, 0
    like = k.like(); peaks = []; at = -1; under = like[1] > like[0]
    for i, v in enumerate(like):
        if v < 0:
            under = True
            if at >= 0: peaks.append(at); at = -1
        elif under and (at < 0 or v > like[at]): at = i
    if 0 <= at < len(like)-1: peaks.append(at)
    peaks = peaks[:40]; read.macs = k.macs
    if not peaks: return UNCLEAR, 0, 0
    top = max(peaks, key=lambda p: (like[p], -p))
    if like[top] < 8192: return UNCLEAR, 0, 0
    got = k.bottom(LMIN+LSTEP*top, 2)
    if not got: return UNCLEAR, 0, 0
    period, off = got
    for p in [p for p in peaks if like[p]*4 >= like[top]*3][:6]:
        got = k.bottom(LMIN+LSTEP*p, 2)
        if got and got[1] <= off+ONE//10: period, off = got; break
    clear = 0 if off >= ONE else (ONE-off)*1000 >> 30
    if off > (ONE//10 if period < 267 << 16 else ONE//25): read.macs = k.macs; return MIXED if off <= ONE//2 else UNCLEAR, clear, 0
    n = 1
    while True:
        nxt = min(2*n+1, (LONGEST << 16)//period)
        if nxt <= n: break
        got = k.bottom((period*nxt+32768) >> 16, 1)
        if not got or got[1] > off+ONE//10: break
        period = got[0]//nxt; n = nxt
    if not (LMIN-2) << 16 <= period <= (LMAX+4) << 16: read.macs = k.macs; return UNCLEAR, clear, 0
    kind = OK if period < 80 << 16 or k.one_string(period) else MIXED; read.macs = k.macs
    return kind, clear, period
def readings(samples):
    f = np.concatenate([np.zeros(N, np.int64), filtered(samples)])
    return [read(f[e:e+N]) for e in range(HOP, len(samples)//HOP*HOP+1, HOP)]
def cents(period, hertz): return 1200*math.log2(RATE*65536/period/hertz)

# ---- signals by recipe: integers only, so C and Python make the same samples (tuner_pitch_test.c recipe()) ----
TABLE = [int(math.floor(16384*math.sin(2*math.pi*i/1024)+.5)) for i in range(1024)]
def recipe(voices, noise, samples):
    """voices: (phase step for one sample of 2^32 a turn, amplitude 0..32767). noise: amplitude of a linear congruential one."""
    phase = [0]*len(voices); seed = 1; out = []
    for _ in range(samples):
        v = 0
        for i, (step, amp) in enumerate(voices): v += TABLE[phase[i] >> 22]*amp; phase[i] = (phase[i]+step) & 0xffffffff
        seed = (seed*1664525+1013904223) & 0xffffffff
        v = (v >> 14)+(((seed >> 16)-32768)*noise >> 15); out.append(max(-32768, min(32767, v)))
    return out
def step(hertz): return round(hertz*(1 << 32)/RATE)
SHAPES = {'plain': (1, .5, .3, .2, .1), 'weak': (.2, 1, .8, .6, .4, .3, .2, .1), 'lost': (0, 1, 1, .5, .5, .3, .3),
          'third': (.3, .4, 1, .6, .3, .2), 'sine': (1,), 'thirds': (.02, .17, 1, .5, .5)}
STRINGS = {'E2': 82.4069, 'A2': 110., 'D3': 146.8324, 'G3': 195.9977, 'B3': 246.9417, 'E4': 329.6276}
def voices(hertz, shape, loud): return [(step(hertz*h), round(a*loud)) for h, a in enumerate(SHAPES[shape], 1) if a]
def vector_cases():
    for name, f in STRINGS.items():
        for shape, d in zip(SHAPES, (-50, -13, 0, 7, 41, 2)): yield f'{name} {d:+d} {shape}', voices(f*2**(d/1200), shape, 4000), 60
    yield 'E1 plain', voices(41.2034, 'plain', 5000), 40
    yield 'C6 sine', voices(1046.5, 'sine', 3000), 40
    yield 'quiet A2', voices(110., 'weak', 25), 1
    yield 'clipped E2', voices(82.4069, 'weak', 32767), 0
    yield 'noise', [], 9000
    yield 'nothing', [], 0
    yield 'hiss', [], 4
    for a, b, rel in (('E2', 'A2', 1), ('A2', 'D3', 1), ('D3', 'G3', 1), ('G3', 'B3', 1), ('B3', 'E4', 1), ('E2', 'G3', .5),
                      ('A2', 'B3', .5), ('G3', 'B3', .5), ('D3', 'E4', .5), ('D3', 'G3', .1),
                      ('E2', 'A2', 5), ('A2', 'D3', 5), ('B3', 'E4', 5), ('E2', 'D3', 2)):
        yield f'{a} and {b} x{rel}', voices(STRINGS[a], 'plain', 3500)+voices(STRINGS[b], 'plain', 3500*rel), 60
VECTOR_SAMPLES, VECTOR_AT = 1920, 3      # four readings; the fourth is compared
def vectors():
    out = ['/* Written by tests/tuner_model.py --vectors. Do not edit. name, voices {step,amplitude}, noise, {kind,clear,period} */']
    for name, v, noise in vector_cases():
        got = readings(recipe(v, noise, VECTOR_SAMPLES))[VECTOR_AT]
        out.append('{"%s",%d,{%s},%d,{%d,%d,%du}},' % (name, len(v), ','.join('{%du,%d}' % x for x in v) or '{0,0}', noise, *got))
    return '\n'.join(out)+'\n'

if __name__ == '__main__':
    p = argparse.ArgumentParser(); p.add_argument('--vectors'); a = p.parse_args()
    if a.vectors: open(a.vectors, 'w').write(vectors()); print('wrote', a.vectors)
