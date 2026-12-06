#!/usr/bin/env python3
"""Builds the engine "grain bank" from a real onboard recording, for the sampled engine sound (scripts/engine_sound.gd).

A two-stroke fires once per crank turn, so the sound is a stream of exhaust pulses 60/rpm seconds apart. This tool finds each
pulse in the recording and cuts out a window of one period either side of it (a "grain"), tagged with the rpm it came from
and whether the engine was on or off the throttle (revs rising/steady = on, falling fast = off). The game then rebuilds the
engine at any rpm by laying grains at the right spacing (pitch-synchronous overlap-add), so the texture of the real engine
is kept. Needs numpy and ffmpeg.

  python tools/build_engine_bank.py reference/audio/silverstone_club100.wav [more.wav ...] [--skip S --length S] [--out local_audio/engine_bank]

Writes <out>.bin (float32 samples) and <out>.json (one row per grain: offset, length, rpm, class). The recordings are
other people's: keep them and the bank out of git (reference/audio/ and local_audio/ are ignored).
"""
import json, subprocess, sys
import numpy as np

SR = 22050
F_MIN, F_MAX = 55.0, 250.0           # firing frequency range searched, Hz (3,300 to 15,000 rpm)


def load(path, skip=0.0, length=None):
    cmd = ["ffmpeg", "-v", "quiet", "-ss", str(skip)] + (["-t", str(length)] if length else []) + \
          ["-i", path, "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"]
    return np.frombuffer(subprocess.run(cmd, capture_output=True, check=True).stdout, dtype=np.float32).astype(np.float64)


def lowpass(x, fc, taps=255):
    n = np.arange(taps) - taps // 2
    h = np.sinc(2 * fc / SR * n) * np.hamming(taps)
    return np.convolve(x, h / h.sum(), mode="same")


def f0_track(x, hop=0.02, win=0.07):
    """Firing-frequency candidates per frame by autocorrelation, then the smoothest path through them."""
    xl = lowpass(x, 1500.0)
    h, w = int(hop * SR), int(win * SR)
    lo, hi = int(SR / F_MAX), int(SR / F_MIN)
    cands, scores, times = [], [], []
    for s in range(0, len(xl) - w - hi, h):
        f = xl[s:s + w + hi]
        f = f - f.mean()
        a = f[:w]
        ac = np.array([np.dot(a, f[l:l + w]) for l in range(lo, hi + 1)])
        e = np.dot(a, a) + 1e-12
        ac = ac / e
        idx = [i for i in range(1, len(ac) - 1) if ac[i] > ac[i - 1] and ac[i] >= ac[i + 1] and ac[i] > 0.15]
        idx = sorted(idx, key=lambda i: -ac[i])[:4]
        cands.append([SR / (lo + i) for i in idx] or [0.0])
        scores.append([ac[i] for i in idx] or [0.0])
        times.append((s + w / 2) / SR)
    # Dynamic programming: maximise correlation, penalise jumps (an engine's revs change smoothly).
    n = len(cands)
    cost = [np.array([-sc for sc in scores[0]])]
    back = []
    for i in range(1, n):
        c = np.zeros(len(cands[i]))
        b = np.zeros(len(cands[i]), dtype=int)
        for j, f in enumerate(cands[i]):
            best, bk = 1e9, 0
            for k, g in enumerate(cands[i - 1]):
                jump = abs(np.log((f + 1e-6) / (g + 1e-6))) if f > 0 and g > 0 else 1.0
                v = cost[i - 1][k] + 3.0 * jump
                if v < best:
                    best, bk = v, k
            c[j] = best - scores[i][j]
            b[j] = bk
        cost.append(c)
        back.append(b)
    path = [int(np.argmin(cost[-1]))]
    for b in reversed(back):
        path.append(int(b[path[-1]]))
    path.reverse()
    f0 = np.array([cands[i][path[i]] for i in range(n)])
    sc = np.array([scores[i][path[i]] for i in range(n)])
    return np.array(times), f0, sc


def pulses(x, times, f0, sc):
    """Pulse positions: integrate the firing frequency to get the expected phase, then snap each pulse to the nearest
    local maximum of the smoothed signal energy."""
    valid = (f0 > 0) & (sc > 0.2)
    t = np.arange(len(x)) / SR
    f_at = np.interp(t, times, np.where(valid, f0, np.nan), left=np.nan, right=np.nan)
    env = lowpass(np.abs(x), 900.0)
    out = []
    i = 0
    n = len(x)
    while i < n:
        if np.isnan(f_at[i]):
            i += 1
            continue
        T = SR / f_at[i]
        a, b = int(i), int(min(n - 1, i + 0.6 * T))
        if out and a - out[-1] < 0.5 * T:
            a = int(out[-1] + 0.5 * T)
        if b <= a:
            i = a + 1
            continue
        p = a + int(np.argmax(env[a:b]))
        out.append(p)
        i = p + int(0.7 * T)
    return np.array(out)


def main(argv):
    out = "local_audio/engine_bank"
    skip, length, files = 0.0, None, []
    i = 0
    while i < len(argv):
        if argv[i] == "--out": out = argv[i + 1]; i += 2
        elif argv[i] == "--skip": skip = float(argv[i + 1]); i += 2
        elif argv[i] == "--length": length = float(argv[i + 1]); i += 2
        else: files.append(argv[i]); i += 1
    samples, rows = [], []
    off = 0
    for path in files:
        x = load(path, skip, length)
        x = x / (np.sqrt(np.mean(x ** 2)) + 1e-9) * 0.1        # fixed overall level; relative levels inside a clip are kept
        times, f0, sc = f0_track(x)
        p = pulses(x, times, f0, sc)
        # rpm trend at each pulse (per second) from the pulse spacing
        per = np.diff(p).astype(float)
        rpm = 60.0 * SR / np.maximum(per, 1.0)
        rpm_s = np.convolve(rpm, np.ones(9) / 9, mode="same")
        slope = np.gradient(rpm_s, p[:-1] / SR) if len(p) > 3 else np.zeros(len(rpm))
        kept = 0
        for k in range(1, len(p) - 1):
            Tl, Tr = p[k] - p[k - 1], p[k + 1] - p[k]
            if min(Tl, Tr) < 20 or max(Tl, Tr) > 1.4 * min(Tl, Tr):
                continue                                      # an irregular gap: tracking slipped, skip this grain
            seg = x[p[k] - Tl: p[k] + Tr].copy()
            win = np.concatenate([np.hanning(2 * Tl)[:Tl], np.hanning(2 * Tr)[Tr:] if False else np.hanning(2 * Tr)[Tr:]])
            seg *= win[:len(seg)] if len(win) >= len(seg) else np.pad(win, (0, len(seg) - len(win)))
            r = 60.0 * SR / (0.5 * (Tl + Tr))
            cls = 0 if slope[min(k, len(slope) - 1)] < -1200 else 1
            rows.append({"o": off, "l": len(seg), "tl": int(Tl), "r": round(r, 1), "c": cls})
            samples.append(seg.astype(np.float32))
            off += len(seg)
            kept += 1
        rr = [row["r"] for row in rows[-kept:]] if kept else [0]
        print("%s: %d pulses, %d grains kept, rpm %.0f..%.0f (median %.0f), off-throttle grains %d" %
              (path, len(p), kept, min(rr), max(rr), float(np.median(rr)), sum(1 for row in rows[-kept:] if row["c"] == 0)))
    import os
    os.makedirs(os.path.dirname(out) or ".", exist_ok=True)
    np.concatenate(samples).astype(np.float32).tofile(out + ".bin")
    json.dump({"sr": SR, "grains": rows}, open(out + ".json", "w"))
    print("wrote %s.bin/.json: %d grains, %.1f s of audio" % (out, len(rows), off / SR))


if __name__ == "__main__":
    main(sys.argv[1:])
