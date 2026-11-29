"""Generate data/tracks/test_circuit.json: a flat closed test circuit, ~800 m.
Not a real track. Replace with a traced Silverstone GP centreline later."""
import json, math, sys

N_FINE = 4000
TARGET_LEN = 800.0
SPACING = 4.0

def r(t):
    return 1.0 + 0.30 * math.cos(2 * t) + 0.10 * math.sin(3 * t + 0.5)

fine = [(r(2 * math.pi * i / N_FINE) * math.cos(2 * math.pi * i / N_FINE),
         r(2 * math.pi * i / N_FINE) * math.sin(2 * math.pi * i / N_FINE)) for i in range(N_FINE)]
L = sum(math.dist(fine[i], fine[(i + 1) % N_FINE]) for i in range(N_FINE))
k = TARGET_LEN / L
fine = [(x * k, y * k) for x, y in fine]

# Resample to even spacing, starting on the first point.
pts, acc, target = [fine[0]], 0.0, SPACING
for i in range(1, N_FINE + 1):
    a, b = fine[i - 1], fine[i % N_FINE]
    seg = math.dist(a, b)
    while acc + seg >= target and len(pts) < int(TARGET_LEN / SPACING):
        t = (target - acc) / seg
        pts.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
        target += SPACING
    acc += seg

# Minimum corner radius check.
rmin = 1e9
for i in range(len(pts)):
    p0, p1, p2 = pts[i - 1], pts[i], pts[(i + 1) % len(pts)]
    a, b, c = math.dist(p0, p1), math.dist(p1, p2), math.dist(p0, p2)
    area2 = abs((p1[0]-p0[0])*(p2[1]-p0[1]) - (p2[0]-p0[0])*(p1[1]-p0[1]))
    if area2 > 1e-9:
        rmin = min(rmin, a * b * c / (2 * area2))
print(f"{len(pts)} points, min radius {rmin:.1f} m", file=sys.stderr)

out = {"name": "Test circuit (flat, not a real track)", "width_m": 8.0,
       "centreline": [[round(x, 3), round(y, 3), 0.0] for x, y in pts]}
json.dump(out, open(sys.argv[1] if len(sys.argv) > 1 else "data/tracks/test_circuit.json", "w"))
