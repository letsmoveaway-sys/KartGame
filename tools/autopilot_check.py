"""Autopilot laps in the Python mirror (digital keyboard-style inputs), to compare with
tools/autopilot_test.gd running in Godot. Run: python3 tools/autopilot_check.py"""
import json, math, os, importlib.util
here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location('s', os.path.join(here, 'sim_check.py'))
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
DT = m.DT

d = json.load(open(os.path.join(here, '..', 'data', 'tracks', os.environ.get('TRACK', 'test_circuit') + '.json')))
P = [(p[0], p[1]) for p in d['centreline']]; WIDTH = d['width_m']; N = len(P)
SEG = [math.dist(P[i], P[(i+1) % N]) for i in range(N)]
CUM = [sum(SEG[:i]) for i in range(N)]; LEN = sum(SEG)

def point_at(s):
    s %= LEN
    for i in range(N):
        if s < CUM[i] + SEG[i]:
            t = (s - CUM[i]) / SEG[i]
            return (P[i][0] + (P[(i+1) % N][0]-P[i][0])*t, P[i][1] + (P[(i+1) % N][1]-P[i][1])*t)
    return P[0]

def query(p):
    best = (1e18, 0.0, 1.0)
    for i in range(N):
        a = P[i]; b = P[(i+1) % N]; ab = (b[0]-a[0], b[1]-a[1])
        t = max(0.0, min(1.0, ((p[0]-a[0])*ab[0] + (p[1]-a[1])*ab[1]) / (ab[0]**2 + ab[1]**2)))
        c = (a[0]+ab[0]*t, a[1]+ab[1]*t); dd = (p[0]-c[0], p[1]-c[1]); d2 = dd[0]**2 + dd[1]**2
        if d2 < best[0]:
            best = (d2, CUM[i] + t*SEG[i], 1.0 if ab[0]*dd[1] - ab[1]*dd[0] >= 0 else -1.0)
    return best[1], best[2]*math.sqrt(best[0])

def angdiff(a, b):
    return (b - a + math.pi) % (2*math.pi) - math.pi

def curv(s0):
    a = point_at(s0); b = point_at(s0+5); c = point_at(s0+10)
    return abs(angdiff(math.atan2(b[1]-a[1], b[0]-a[0]), math.atan2(c[1]-b[1], c[0]-b[0]))) / 5.0

def speed_plan(a_lat, a_brake, vmax=35.0):
    """Per-point target speed: corner limit sqrt(a_lat/curvature), then a backward braking pass."""
    kap = []
    for i in range(N):
        a, b, c = P[i-1], P[i], P[(i+1) % N]
        h1 = math.atan2(b[1]-a[1], b[0]-a[0]); h2 = math.atan2(c[1]-b[1], c[0]-b[0])
        kap.append(abs(angdiff(h1, h2)) / ((SEG[i-1] + SEG[i]) * 0.5))
    kap = [max(kap[(i+j) % N] for j in range(-3, 4)) for i in range(N)]
    v = [min(vmax, math.sqrt(a_lat / max(k, 1e-6))) for k in kap]
    for _ in range(2):
        for i in range(N-1, -2, -1):
            j = i % N; nxt = v[(j+1) % N]
            v[j] = min(v[j], math.sqrt(nxt*nxt + 2*a_brake*SEG[j]))
    return v

def plan_at(plan, s):
    s %= LEN
    for i in range(N):
        if s < CUM[i] + SEG[i]:
            t = (s - CUM[i]) / SEG[i]; return plan[i]*(1-t) + plan[(i+1) % N]*t
    return plan[0]

def run(label, setup=None, max_laps=5, max_t=240.0, a_lat=7.0, a_brake=5.0):
    k = m.Kart()
    if setup: setup(k)
    plan = speed_plan(a_lat, a_brake)
    k.pos = list(P[0]); k.h = math.atan2(P[1][1]-P[0][1], P[1][0]-P[0][0])
    t = 0.0; lap0 = 0.0; laps = []; prev_s = 0.0; off = 0.0; maxslip = 0.0; spins = 0; spun = False; top = 0.0; lost = False
    while t < max_t and len(laps) < max_laps:
        s, lat = query(k.pos); speed = math.hypot(*k.v)
        look = 5.0 + 0.5*speed
        tg = point_at(s + look)
        err = angdiff(k.h, math.atan2(tg[1]-k.pos[1], tg[0]-k.pos[0]))
        k.steer_in = 1.0 if err > 0.04 else (-1.0 if err < -0.04 else 0.0)
        vt = plan_at(plan, s + 4.0)
        if speed < vt: k.throttle, k.brake = 1.0, 0.0
        elif speed > vt + 1.5: k.throttle, k.brake = 0.0, 1.0
        else: k.throttle, k.brake = 0.3, 0.0
        k.step(DT, 0.5 if abs(lat) > WIDTH*0.5 else 1.0); t += DT
        off += DT if abs(lat) > WIDTH*0.5 else 0.0
        top = max(top, speed*3.6); sl = abs(math.degrees(k.slip_r)); maxslip = max(maxslip, sl)
        if sl > 30.0 and not spun: spins += 1; spun = True
        elif sl < 15.0: spun = False
        if prev_s > LEN*0.75 and s < LEN*0.25: laps.append(t - lap0); lap0 = t
        prev_s = s
        if abs(lat) > 20.0: lost = True; break
    avg = LEN*len(laps)/max(sum(laps), 1e-6)*3.6 if laps else 0.0
    print(f"{label:22s}: laps {len(laps)}{' LOST' if lost else ''} times {[round(x,1) for x in laps]} avg {avg:4.0f} km/h top {top:4.0f} "
          f"off-track {100*off/max(t,1e-6):4.1f}% spins {spins} max rear slip {maxslip:5.1f} deg")

if __name__ == "__main__":
    print(f"track {N} points, {LEN:.0f} m")
    cfgs = [("defaults", None),
            ("no steer assist", lambda k: setattr(k, 'assist', False)),
            ("no lateral priority", lambda k: (setattr(k.ft, 'lateral_priority', False), setattr(k.rt, 'lateral_priority', False))),
            ("no weight transfer", lambda k: setattr(k, 'weight_transfer', False))]
    for al in (4.0, 6.0, 8.0):
        print(f"-- target lateral accel {al} m/s2")
        for name, fn in cfgs: run(name, fn, a_lat=al, a_brake=min(5.0, al))
