"""Per-section track width for a track JSON -> adds a "widths" array (metres, one per centreline point) and sets
"width_m" to the nominal (maximum) width.

Run:  python3 tools/make_widths.py data/tracks/kart_silverstone_gp.json [speed_json]

Why: the OSM trace has no width, so the game used one fixed 8 m everywhere. The real circuit is wide and its width
varies (Dan's son, 2026-12-05: "track width is the exact same on every corner"). Until the layout overlay (D2) gives
measured widths, this is an estimate from two things we do have:
  1. The real speed trace from the Club100 onboard (data/reference/club100_speed.json): fast sections are wide
     (up to MAX_W on the straights), slow infield sections narrower (down to MIN_W).
  2. Fast chicanes: the OSM centreline there has 12-20 m radii but the real kart carries 20 m/s through them, so the
     real line is much straighter than the centreline. That is only possible on a wide track, so fast stretches get
     the full MAX_W.
Widths are smoothed, limited to 1 m of change per 10 m of track, held at MAX_W around the start/finish straight (the
furniture there is built for the nominal width), and checked so the tyre walls of two close strands never touch.
Frames from the onboard video (every 3 s) were looked at to sanity-check the range: the straights and fast sweepers
look 11-12 m, the slow corners 9-10 m. Replace with measured values after D2, then re-run racing_line.py."""
import json, math, sys, os
import numpy as np

MIN_W, MAX_W = 9.5, 12.0
WALL_OFFSET = 2.5
HOLD_BACK, HOLD_FWD = 200.0, 100.0   # metres before / after the start line held at MAX_W


def smooth(a, r):
    n = len(a); out = np.zeros(n)
    for k in range(-r, r + 1):
        out += np.roll(a, k)
    return out / (2 * r + 1)


def limit_slope(w, ds, max_per_m=0.1, iters=40):
    for _ in range(iters):
        step = max_per_m * ds
        w = np.minimum(w, np.roll(w, 1) + step)
        w = np.minimum(w, np.roll(w, -1) + step)
    return w


def main():
    path = sys.argv[1]
    sp_path = sys.argv[2] if len(sys.argv) > 2 else os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(path))), 'reference', 'club100_speed.json')
    d = json.load(open(path))
    P0 = np.array([p[:2] for p in d['centreline']], float)
    seg = np.linalg.norm(np.roll(P0, -1, 0) - P0, axis=1)
    cum = np.concatenate([[0], np.cumsum(seg)]); L = cum[-1]
    # work on a uniform 2 m grid, then sample back at the centreline points
    ds = 2.0
    m = int(round(L / ds)); s = np.arange(m) * L / m; ds = L / m
    Pc = np.vstack([P0, P0[:1]])
    P = np.stack([np.interp(s, cum, Pc[:, 0]), np.interp(s, cum, Pc[:, 1])], 1)
    sp = json.load(open(sp_path))
    v_pts = np.array(sp['speed_ms'], float)           # one value per centreline point (4 m spacing, scaled to the track length)
    assert len(v_pts) == len(P0), (len(v_pts), len(P0))
    v = np.interp(s, cum[:-1], v_pts)
    vmin, vmax = v_pts.min(), v_pts.max()
    w = MIN_W + (MAX_W - MIN_W) * np.clip((v - vmin) / (vmax - vmin), 0, 1) ** 0.8
    hold = (s > L - HOLD_BACK) | (s < HOLD_FWD)
    w = limit_slope(smooth(w, 8), ds)
    w[hold] = MAX_W
    w = limit_slope(smooth(w, 4), ds)
    w[hold] = MAX_W
    w = np.clip(w, MIN_W, MAX_W)
    # two close strands: their tyre walls must not touch (centre distance >= both half widths + 2 walls + 1 m)
    n = len(P)
    for i in range(n):
        for j in range(i + 1, n):
            gap = min(abs(s[j] - s[i]), L - abs(s[j] - s[i]))
            if gap < 40: continue
            dist = np.linalg.norm(P[i] - P[j])
            if dist < 30:
                need_d = w[i] / 2 + w[j] / 2 + 2 * WALL_OFFSET + 1.0
                if dist < need_d:
                    print('close strands at s=%.0f and %.0f: distance %.1f m, widths %.1f %.1f -> narrowed' % (s[i], s[j], dist, w[i], w[j]))
                    over = need_d - dist
                    w[i] = max(MIN_W, w[i] - over); w[j] = max(MIN_W, w[j] - over)
    widths_pts = np.interp(cum[:-1], np.append(s, L), np.append(w, w[0]))
    # mean of the grid values at the points, held smooth
    d['widths'] = [round(float(x), 2) for x in widths_pts]
    d['width_m'] = MAX_W
    d['name'] = d['name'].replace('width and elevation assumed', 'width estimated from the onboard speed trace, elevation assumed')
    json.dump(d, open(path, 'w'), separators=(',', ': '))
    print('widths: min %.1f max %.1f mean %.1f m' % (w.min(), w.max(), w.mean()))
    for a, b in [(0, 100), (380, 470), (180, 210), (560, 590), (790, 815), (870, 950), (1040, 1060), (1100, 1120), (1200, 1240)]:
        i0, i1 = int(a / ds), int(b / ds)
        print('s %4d-%4d: width %.1f-%.1f m (real speed %.1f-%.1f m/s)' % (a, b, w[i0:i1].min(), w[i0:i1].max(), v[i0:i1].min(), v[i0:i1].max()))

if __name__ == '__main__':
    main()
