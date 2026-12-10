#!/usr/bin/env python3
"""Synthesizes Neon Message's original send sounds (no samples).
Output: android/app/src/main/res/raw/send_<name>.wav, 44.1 kHz mono 16-bit, < 0.4 s.
Run: python3 tools/make_send_sounds.py
"""
import os, wave
import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), '..', 'android', 'app', 'src', 'main', 'res', 'raw')
rng = np.random.default_rng(1234)

def t_of(sec): return np.arange(int(SR * sec)) / SR

def env(t, attack, decay):
    a = np.clip(t / max(attack, 1e-4), 0, 1)
    return a * np.exp(-np.maximum(t - attack, 0) / decay)

def fade_out(x, ms=25):
    n = int(SR * ms / 1000); x[-n:] *= np.linspace(1, 0, n); return x

def sweep_phase(f0, f1, t, curve=1.0):
    T = t[-1] if len(t) else 1
    f = f0 + (f1 - f0) * (t / T) ** curve
    return 2 * np.pi * np.cumsum(f) / SR

def onepole_bp(x, fc):
    """Time-varying resonant band-pass (state variable filter)."""
    y = np.zeros_like(x); low = band = 0.0; q = 0.35
    for i, v in enumerate(x):
        f = 2 * np.sin(np.pi * min(fc[i], SR / 6) / SR)
        low += f * band; high = v - low - q * band; band += f * high
        y[i] = band
    return y

def swoosh():
    t = t_of(0.36)
    noise = rng.standard_normal(len(t))
    fc = 500 * (9 ** (t / t[-1]))            # 500 Hz -> 4.5 kHz
    x = onepole_bp(noise, fc)
    e = np.sin(np.pi * np.clip(t / 0.30, 0, 1)) ** 1.6
    x = x * e
    x += 0.18 * np.sin(sweep_phase(300, 1400, t, 1.4)) * e
    return x

def pop():
    t = t_of(0.34)
    x = np.sin(sweep_phase(1100, 260, t[:int(SR * .09)], 0.5))
    x = np.concatenate([x, np.zeros(len(t) - len(x))])
    x *= env(t, 0.002, 0.035)
    click = rng.standard_normal(len(t)) * env(t, 0.0005, 0.004) * 0.25
    return x + click

def bubble():
    t = t_of(0.37)
    x = np.zeros(len(t))
    for start, f0, f1, amp in [(0.0, 420, 1250, 1.0), (0.11, 560, 1600, 0.65)]:
        s = int(SR * start); tt = t[:len(t) - s]
        seg = np.sin(sweep_phase(f0, f1, tt[:int(SR * .10)], 0.7))
        seg = np.concatenate([seg, np.zeros(len(tt) - len(seg))])
        x[s:] += amp * seg * env(tt, 0.004, 0.045)
    return x

def chime():
    t = t_of(0.38)
    x = np.zeros(len(t))
    for f, a, d in [(1318.5, 1.0, 0.16), (1975.5, 0.55, 0.11), (2637.0, 0.25, 0.07)]:
        x += a * np.sin(2 * np.pi * f * t) * env(t, 0.003, d)
    s = int(SR * 0.075)            # second, higher note
    tt = t[:len(t) - s]
    for f, a, d in [(1760.0, 0.8, 0.14), (2637.0, 0.35, 0.09)]:
        x[s:] += a * np.sin(2 * np.pi * f * tt) * env(tt, 0.003, d)
    return x

def glass():
    t = t_of(0.38)
    x = np.zeros(len(t))
    for f, a, d in [(2093.0, 1.0, 0.13), (3151.0, 0.6, 0.09), (4186.0, 0.4, 0.06),
                    (5274.0, 0.2, 0.04), (2099.0, 0.5, 0.13)]:   # slight beating
        x += a * np.sin(2 * np.pi * f * t) * env(t, 0.0015, d)
    x += rng.standard_normal(len(t)) * env(t, 0.0005, 0.003) * 0.3
    return x

def write(name, x):
    x = fade_out(x.astype(np.float64))
    x = x / (np.max(np.abs(x)) + 1e-9) * 0.7      # -3 dBFS peak, gentle
    pcm = (x * 32767).astype('<i2')
    path = os.path.join(OUT, f'send_{name}.wav')
    with wave.open(path, 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())
    print(path, len(pcm) / SR, os.path.getsize(path))

for n, f in [('swoosh', swoosh), ('pop', pop), ('bubble', bubble), ('chime', chime), ('glass', glass)]:
    write(n, f())
