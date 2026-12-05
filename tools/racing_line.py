"""K1: minimum-curvature racing line for a track JSON -> data/lines/<track>.line.json

Run (in Claude's workspace, or anywhere with numpy + scipy):
    python3 tools/racing_line.py data/tracks/kart_silverstone_gp.json [margin_m]

Method: resample the centreline every 2 m, then choose a lateral offset at every point (bounded to the local track
half-width minus `margin`; the track JSON may carry a per-point "widths" array) that minimises the summed squared
second difference of the path (= curvature squared for equal spacing) plus MU times the summed squared offset. MU is
small; it stops the line hugging the bounds on a wide track (without it, 12 m of width sharpened some hairpins to a
3 m radius to straighten others), and gave a faster plan than the unregularised line at every width tried. This is a bounded linear least-squares problem, solved exactly (BVLS). The path is
then splined, resampled every 2 m and its curvature stored. The game (scripts/racing_line.gd) builds the speed
plan at load time from the live kart physics, so tuning grip or power (C14) needs no new line file. Re-run this
when the track geometry or width changes (D2).

If the file is missing or does not match the track, the game solves an approximate line itself (projected SOR,
about 0.5 s a lap slower than this exact one)."""
import json, math, os, sys
import numpy as np
from scipy.optimize import lsq_linear
from scipy.interpolate import splprep, splev

DS = 2.0
DEFAULT_MARGIN = 1.0   # m from the tarmac edge to the kart's centre (wheels sit 0.55 m out: 0.45 m to spare)
MU = 0.01              # offset regulariser, same as RacingLine.OFFSET_REG in GDScript


def signature(points, width, widths=None):
    """Same checksum as RacingLine._signature() in GDScript: detects a changed track (layout, nominal width or the
    per-point widths)."""
    s = 0.0
    for i, p in enumerate(points):
        s += p[0] * (1.0 + (i % 7) * 0.01) + p[1] * (1.0 + (i % 5) * 0.013)
    if widths:
        for i, w in enumerate(widths):
            s += w * (1.0 + (i % 11) * 0.01)
    return round(s + width * 1000.0, 3)


def resample_closed(P, ds):
    seg = np.linalg.norm(np.roll(P, -1, 0) - P, axis=1)
    cum = np.concatenate([[0], np.cumsum(seg)])
    n = int(round(cum[-1] / ds))
    s = np.arange(n) * cum[-1] / n
    Pc = np.vstack([P, P[:1]])
    return np.stack([np.interp(s, cum, Pc[:, 0]), np.interp(s, cum, Pc[:, 1])], 1)


def normals(P):
    t = np.roll(P, -1, 0) - np.roll(P, 1, 0)
    t /= np.linalg.norm(t, axis=1)[:, None]
    return np.stack([-t[:, 1], t[:, 0]], 1)   # + side of TrackData.query() lateral (direction rotated +90 deg)


def resample_values(P, V, ds):
    """Per-point values V (one per centreline point P) resampled at the same arc-length positions as resample_closed."""
    seg = np.linalg.norm(np.roll(P, -1, 0) - P, axis=1)
    cum = np.concatenate([[0], np.cumsum(seg)])
    n = int(round(cum[-1] / ds))
    s = np.arange(n) * cum[-1] / n
    return np.interp(s, cum, np.append(V, V[0]))


def min_curvature(C, half):
    n = len(C)
    N = normals(C)
    I = np.eye(n)
    D2 = np.roll(I, -1, 1) - 2 * I + np.roll(I, 1, 1)
    A = np.vstack([D2 * N[:, 0][None, :], D2 * N[:, 1][None, :]])
    b = -np.concatenate([D2 @ C[:, 0], D2 @ C[:, 1]])
    A = np.vstack([A, math.sqrt(MU) * I])
    b = np.concatenate([b, np.zeros(n)])
    r = lsq_linear(A, b, bounds=(-half, half), method='bvls', lsq_solver='exact')
    return r.x, N


def spline_resample(R, ds):
    tck, _ = splprep([np.append(R[:, 0], R[0, 0]), np.append(R[:, 1], R[0, 1])], s=0, per=True)
    fine = np.array(splev(np.linspace(0, 1, 20 * len(R), endpoint=False), tck)).T
    R2 = resample_closed(fine, ds)
    tck, _ = splprep([np.append(R2[:, 0], R2[0, 0]), np.append(R2[:, 1], R2[0, 1])], s=0, per=True)
    uu = np.linspace(0, 1, len(R2), endpoint=False)
    dx, dy = splev(uu, tck, der=1)
    ddx, ddy = splev(uu, tck, der=2)
    k = (dx * ddy - dy * ddx) / np.power(dx * dx + dy * dy, 1.5)   # + = turning right (heading increases, y down)
    return R2, k


def main():
    path = sys.argv[1]
    margin = float(sys.argv[2]) if len(sys.argv) > 2 else DEFAULT_MARGIN
    d = json.load(open(path))
    P = np.array([p[:2] for p in d['centreline']], float)
    width = float(d.get('width_m', 8.0))
    widths = d.get('widths')
    C = resample_closed(P, DS)
    if widths:
        assert len(widths) == len(P), 'widths must have one value per centreline point'
        half = np.maximum(resample_values(P, np.array(widths, float), DS) * 0.5 - margin, 0.0)
    else:
        half = width * 0.5 - margin
    alpha, N = min_curvature(C, half)
    R2, k = spline_resample(C + N * alpha[:, None], DS)
    seg = np.linalg.norm(np.roll(R2, -1, 0) - R2, axis=1)
    name = os.path.splitext(os.path.basename(path))[0]
    out_dir = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(path))), 'lines')
    os.makedirs(out_dir, exist_ok=True)
    out = {
        'track': name,
        'method': 'minimum curvature (bounded least squares, BVLS), spline resampled',
        'signature': signature(d['centreline'], width, widths),
        'width_m': width, 'margin_m': margin, 'ds_m': DS,
        'length_m': round(float(seg.sum()), 2),
        'min_radius_m': round(float(1.0 / np.abs(k).max()), 2),
        'points': [[round(float(x), 3), round(float(y), 3)] for x, y in R2],
        'curvature': [round(float(v), 5) for v in k],
    }
    op = os.path.join(out_dir, name + '.line.json')
    json.dump(out, open(op, 'w'), separators=(',', ':'))
    print('%s: %d points, %.1f m (centreline %.1f m), tightest radius %.1f m -> %s' % (
        name, len(R2), seg.sum(), np.linalg.norm(np.roll(P, -1, 0) - P, axis=1).sum(), 1.0 / np.abs(k).max(), op))


if __name__ == '__main__':
    main()
