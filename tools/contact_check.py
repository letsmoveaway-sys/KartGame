"""Python mirror of the wall-contact model in scripts/drive_session.gd (_collide_walls / _rigid_hit) on a straight track,
to calibrate constants and test thresholds without Godot. Run: python3 tools/contact_check.py
Keep the constants in sync by hand with drive_session.gd."""
import math, importlib.util, os, sys
here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location('s', os.path.join(here, 'sim_check.py'))
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
m.BRAKE_MAX, m.FRONT_BRAKE_SHARE = 1450.0, 0.4
DT = m.DT
KH_L, KH_W = 0.75, 0.6
K, C, GIVE, SHARE, YAWI = 1200.0, 48.0, 0.45, 0.6, 1.6
WALLS = {'tyres': (True, 0.15, 0.05), 'concrete': (False, 0.25, 0.25)}
LIMIT = 4.0 + 2.5   # half width 4 + wall offset 2.5, wall on the +y side

def rigid(k, r, n, e, mu):
    I = k.mass * k.k ** 2 * YAWI
    vp = (k.v[0] - k.w * r[1], k.v[1] + k.w * r[0])
    vn = vp[0] * n[0] + vp[1] * n[1]
    if vn >= 0: return 0.0
    rn = r[0] * n[1] - r[1] * n[0]
    den = 1 / k.mass + rn * rn / I
    j = -(1 + e) * vn / den
    t = (-n[1], n[0]); vt = vp[0] * t[0] + vp[1] * t[1]
    rt = r[0] * t[1] - r[1] * t[0]
    jt = max(-mu * j, min(mu * j, -vt / (1 / k.mass + rt * rt / I)))
    imp = (n[0] * j + t[0] * jt, n[1] * j + t[1] * jt)
    k.v[0] += imp[0] / k.mass; k.v[1] += imp[1] / k.mass
    k.w += (r[0] * imp[1] - r[1] * imp[0]) / I
    return -vn

def collide(k, kind, dt, st):
    soft, mu, e = WALLS[kind]
    fwd = (math.cos(k.h), math.sin(k.h)); right = (-fwd[1], fwd[0]); I = k.mass * k.k ** 2 * YAWI
    pts = [(-KH_L, -KH_W), (-KH_L, KH_W), (KH_L, -KH_W), (KH_L, KH_W), (0, -KH_W), (0, KH_W)]
    contact = False; appr = 0.0; defl = 0.0; scrape = 0.0
    for _ in range(1 if soft else 3):
        cands = []; pmax = -1.0
        for px, py in pts:
            r = (fwd[0] * px + right[0] * py, fwd[1] * px + right[1] * py)
            n = (0.0, -1.0); pen = k.pos[1] + r[1] - LIMIT
            vp = (k.v[0] - k.w * r[1], k.v[1] + k.w * r[0]); vn = vp[0] * n[0] + vp[1] * n[1]
            pred = pen + max(-vn, 0.0) * dt
            cands.append((r, n, pen, pred)); pmax = max(pmax, pred)
        if pmax <= 0: continue
        for r, n, pen_real, pred in cands:
            if pen_real <= 0.0 and pred < pmax - 0.05: continue
            pen = max(pen_real, 0.0)
            if pen_real < 0.0 and soft: pen = max(pen_real + (pmax - pred), 0.0)
            vp = (k.v[0] - k.w * r[1], k.v[1] + k.w * r[0]); vn = vp[0] * n[0] + vp[1] * n[1]
            contact = True; appr = max(appr, -vn)
            if not soft:
                k.pos[1] -= max(pen_real, 0.0); rigid(k, r, n, e, mu); continue
            if pen > GIVE:
                k.pos[1] -= pen - GIVE; rigid(k, r, n, 0.0, mu); pen = GIVE
                vp = (k.v[0] - k.w * r[1], k.v[1] + k.w * r[0]); vn = vp[0] * n[0] + vp[1] * n[1]
            defl = max(defl, pen)
            acc = max(K * pen + C * (-vn), 0.0) * SHARE
            k.v[0] += n[0] * acc * dt; k.v[1] += n[1] * acc * dt
            k.w += (r[0] * n[1] - r[1] * n[0]) * k.mass * acc / I * dt
            t = (-n[1], n[0]); vt = vp[0] * t[0] + vp[1] * t[1]; fn = k.mass * acc
            ft = max(-mu * fn, min(mu * fn, -vt * k.mass * 0.25 / dt))
            k.v[0] += t[0] * ft / k.mass * dt; k.v[1] += t[1] * ft / k.mass * dt
            k.w += (r[0] * t[1] - r[1] * t[0]) * ft / I * dt
            scrape = max(scrape, abs(vt))
    st['contact'] = contact; st['appr'] = max(st.get('appr', 0.0), appr); st['defl'] = max(st.get('defl', 0.0), defl)
    st['scrape'] = max(st.get('scrape', 0.0), scrape)

def run(kmh, angle_deg, kind='tyres', secs=3.0, y0=None, preset='balanced'):
    """Kart coasting toward the +y wall at `angle_deg` off parallel, starting 2 m from the wall (or y0)."""
    k = m.Kart(); m.apply_preset(k, preset)
    sp = kmh / 3.6; ang = math.radians(angle_deg)
    k.h = ang; k.v = [sp * math.cos(ang), sp * math.sin(ang)]
    k.pos = [0.0, (LIMIT - 2.0) if y0 is None else y0]
    st = {}; hist = []; maxout = 0.0
    for i in range(int(secs / DT)):
        k.step(DT); collide(k, kind, DT, st)
        vyc = k.v[1]
        if st['contact'] is False and st.get('appr', 0) > 0: maxout = max(maxout, -vyc)
        hist.append((k.pos[1], k.h, k.v[0], k.v[1], k.w))
    sp_end = math.hypot(*k.v)
    return dict(v0=sp, v_end=sp_end, frac=sp_end / sp, appr=st.get('appr', 0), defl=st.get('defl', 0), scrape=st.get('scrape', 0),
                h_end=math.degrees(k.h), w_max=max(abs(math.degrees(x[4])) for x in hist), rebound=maxout,
                y_end=k.pos[1], vy_end=k.v[1], vx_end=k.v[0])

if __name__ == '__main__':
    for kind in ('tyres', 'concrete'):
        print('== wall:', kind)
        for name, kmh, ang in (('20 km/h glance (10 deg)', 20, 10), ('60 km/h head-on (90 deg)', 60, 89), ('60 km/h 45 deg', 60, 45),
                               ('60 km/h shallow 20 deg', 60, 20), ('40 km/h 70 deg (front-corner)', 40, 70)):
            r = run(kmh, ang, kind)
            print(f"  {name:32s} appr {r['appr']:4.1f} m/s, dent {r['defl']:.2f} m, speed kept {r['frac']*100:3.0f}%, end heading {r['h_end']:6.1f} deg, "
                  f"peak yaw {r['w_max']:4.0f} deg/s, rebound {r['rebound']:.1f} m/s, end vy {r['vy_end']:+.2f}")
