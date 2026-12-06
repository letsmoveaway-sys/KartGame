#!/usr/bin/env python3
"""Sound review helper: measures a clip (the game's, or a real onboard recording) and prints/compares the numbers a
person would hear: loudness range, where the energy sits in frequency, brightness, and the engine's pitch range.
Needs numpy and ffmpeg on the PATH. Real recordings are never committed; only these numbers are.

  python tools/audio_features.py clip1.wav [clip2.wav ...] [--json out.json] [--skip SECONDS --length SECONDS]
"""
import json, subprocess, sys
import numpy as np

SR = 22050
BANDS = [(40, 100), (100, 200), (200, 400), (400, 800), (800, 1600), (1600, 3200), (3200, 6400), (6400, 10500)]


def load(path, skip=0.0, length=None):
    cmd = ["ffmpeg", "-v", "quiet", "-ss", str(skip)] + (["-t", str(length)] if length else []) + \
          ["-i", path, "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"]
    raw = subprocess.run(cmd, capture_output=True, check=True).stdout
    return np.frombuffer(raw, dtype=np.float32)


def features(x):
    x = x - np.mean(x)
    n = len(x)
    win = SR // 2                       # half-second frames
    frames = [x[i:i + win] for i in range(0, n - win, win)]
    rms = np.array([np.sqrt(np.mean(f ** 2)) + 1e-9 for f in frames])
    db = 20 * np.log10(rms)
    spec = np.zeros(win // 2 + 1)
    cent, f0 = [], []
    freqs = np.fft.rfftfreq(win, 1.0 / SR)
    w = np.hanning(win)
    for f in frames:
        s = np.abs(np.fft.rfft(f * w)) ** 2
        spec += s
        cent.append(float(np.sum(freqs * s) / (np.sum(s) + 1e-12)))
        m = (freqs > 60) & (freqs < 450)
        f0.append(float(freqs[m][np.argmax(s[m])]))
    tot = spec.sum() + 1e-12
    band_db = [float(10 * np.log10(spec[(freqs >= lo) & (freqs < hi)].sum() / tot + 1e-12)) for lo, hi in BANDS]
    return {
        "seconds": round(n / SR, 1),
        "level_db_median": float(np.median(db)),
        "level_db_range_p10_p90": float(np.percentile(db, 90) - np.percentile(db, 10)),
        "crest_db": float(20 * np.log10(np.max(np.abs(x)) / (np.sqrt(np.mean(x ** 2)) + 1e-9))),
        "centroid_hz_median": float(np.median(cent)),
        "strongest_low_peak_hz_p10": float(np.percentile(f0, 10)),
        "strongest_low_peak_hz_p90": float(np.percentile(f0, 90)),
        "band_db_vs_total": dict(zip(["%d-%d Hz" % b for b in BANDS], [round(v, 1) for v in band_db])),
    }


def main(argv):
    out = None
    skip, length = 0.0, None
    files = []
    i = 0
    while i < len(argv):
        a = argv[i]
        if a == "--json": out = argv[i + 1]; i += 2
        elif a == "--skip": skip = float(argv[i + 1]); i += 2
        elif a == "--length": length = float(argv[i + 1]); i += 2
        else: files.append(a); i += 1
    res = {f: features(load(f, skip, length)) for f in files}
    names = list(res)
    keys = [k for k in next(iter(res.values())) if k != "band_db_vs_total"]
    print("%-30s" % "" + "".join("%-22s" % n.split("/")[-1][:20] for n in names))
    for k in keys:
        print("%-30s" % k + "".join("%-22s" % res[n][k] for n in names))
    for b in res[names[0]]["band_db_vs_total"]:
        print("%-30s" % b + "".join("%-22s" % res[n]["band_db_vs_total"][b] for n in names))
    if out:
        json.dump(res, open(out, "w"), indent=1)


if __name__ == "__main__":
    main(sys.argv[1:])
