"""Python mirror of scripts/kart_physics.gd + tyre_model.gd for headless sanity checks.
Keep in sync by hand. Run: python3 tools/sim_check.py"""
import math

BRAKE_MAX, FRONT_BRAKE_SHARE = 1450.0, 0.40   # calibrated to Club100 onboard video (0.9-1.0 g), not Club100 hardware
FRONT_ASSIST = True

class Tyre:
    mu, B, C = 1.2, 14.0, 1.4
    lateral_priority = True
    def peak_slip(self): return math.tan(math.pi / (2 * self.C)) / self.B
    def forces(self, alpha, fz, fx_req, smu=1.0):
        fmax = self.mu * smu * fz
        if self.lateral_priority:
            fy = -fmax * math.sin(self.C * math.atan(self.B * alpha))
            cap = math.sqrt(max(0.0, fmax*fmax - fy*fy))
            return max(-cap, min(cap, fx_req)), fy
        fx = max(-fmax, min(fmax, fx_req))
        cap = math.sqrt(max(0.0, 1 - (fx / fmax) ** 2)) * fmax
        return fx, -cap * math.sin(self.C * math.atan(self.B * alpha))

class Kart:
    mass, wb, rear_share, k = 145.0, 1.04, 0.55, 0.5
    steer_max, steer_rate = 0.38, 3.0
    wr, ratio, clutch, limit, eff = 0.14, 6.5, 7000.0, 14000.0, 0.95
    curve = [(5500, 12.0), (7000, 17.0), (8500, 19.0), (10000, 15.3), (12000, 10.3), (14000, 6.1), (14800, 3.0)]
    weight_transfer, cg_h, ax = True, 0.13, 0.0
    brake_assist, rear_util, wt_tau = True, 0.0, 0.06
    yaw_damp = 0.0
    brake_max, cda, rho, crr = BRAKE_MAX, 0.45, 1.2, 0.015
    front_share = FRONT_BRAKE_SHARE

    def __init__(self):
        self.pos = [0.0, 0.0]; self.h = 0.0; self.v = [0.0, 0.0]; self.w = 0.0; self.steer = 0.0
        self.throttle = 0.0; self.brake = 0.0; self.steer_in = 0.0
        self.ft, self.rt = Tyre(), Tyre(); self.rpm = 0.0
        self.ft.B, self.ft.mu = FRONT_B, FRONT_MU
        self.margin, self.rate_k = MARGIN, RATE_K

    def torque(self, r):
        c = self.curve
        if r <= c[0][0]: return c[0][1]
        for i in range(1, len(c)):
            if r <= c[i][0]:
                t = (r - c[i-1][0]) / (c[i][0] - c[i-1][0]); return c[i-1][1] + (c[i][1] - c[i-1][1]) * t
        return 0.0

    def drive(self, vx):
        wrpm = abs(vx) / self.wr * self.ratio * 60 / math.tau
        self.rpm = max(wrpm, self.clutch if self.throttle > 0.02 else 3000.0)
        if self.rpm > self.limit: return 0.0
        return self.throttle * self.torque(self.rpm) * self.ratio * self.eff / self.wr

    def step(self, dt, smu=1.0):
        g = 9.81; a = self.wb * self.rear_share; b = self.wb - a; I = self.mass * self.k ** 2
        fwd = (math.cos(self.h), math.sin(self.h)); right = (-fwd[1], fwd[0])
        vx = self.v[0]*fwd[0] + self.v[1]*fwd[1]; vy = self.v[0]*right[0] + self.v[1]*right[1]
        sp = math.hypot(*self.v)
        lim = self.steer_max
        if getattr(self, 'assist', True):
            lim = min(self.steer_max, self.wb*self.ft.mu*smu*g/max(abs(vx),1.0)**2 + self.margin*self.ft.peak_slip())
        d = self.steer_in * lim - self.steer
        rate = self.steer_rate / (1 + self.rate_k * max(0, abs(vx) - 8) / 10)
        self.steer += max(-rate*dt, min(rate*dt, d))
        vref = max(abs(vx), 1.5)
        self.slip_f = math.atan2(vy + a*self.w, vref) - self.steer
        self.slip_r = math.atan2(vy - b*self.w, vref)
        fzf, fzr = self.mass*g*b/self.wb, self.mass*g*a/self.wb
        if self.weight_transfer:
            sh = self.mass*self.ax*self.cg_h/self.wb
            fzf = max(fzf - sh, 0.1*fzf); fzr = max(fzr + sh, 0.1*fzr)
        sgn = (vx > 0) - (vx < 0)
        bs = (1.0 - self.rear_util) if self.brake_assist else 1.0
        bdir = sgn*(1.0 if abs(vx) > 0.1 else 0.0)
        fxr = self.drive(vx) - self.brake*self.brake_max*(1.0 - self.front_share)*bs*bdir
        fxf = -self.brake*self.brake_max*self.front_share*(bs if FRONT_ASSIST else 1.0)*bdir
        ffx, ffy = self.ft.forces(self.slip_f, fzf, fxf, smu)
        frx, fry = self.rt.forces(self.slip_r, fzr, fxr, smu)
        un = max(0.0, min(1.0, abs(fry) / max(self.rt.mu*smu*fzr, 1.0)))
        self.rear_util += (un - self.rear_util) * (1.0 - math.exp(-dt / (2.0 * self.wt_tau)))
        s, c = math.sin(self.steer), math.cos(self.steer)
        fbx = (c*ffx - s*ffy) + frx; fby = (s*ffx + c*ffy) + fry
        fyf = s*ffx + c*ffy
        drag = [-self.v[0]*sp*0.5*self.rho*self.cda, -self.v[1]*sp*0.5*self.rho*self.cda]
        roll = [0.0, 0.0]
        if sp > 0.05: roll = [-self.v[0]/sp*self.crr*self.mass*g, -self.v[1]/sp*self.crr*self.mass*g]
        fw = [fwd[0]*fbx + right[0]*fby + drag[0] + roll[0], fwd[1]*fbx + right[1]*fby + drag[1] + roll[1]]
        torque = a*fyf - b*fry - self.yaw_damp*self.w
        self.ax += ((fw[0]*fwd[0] + fw[1]*fwd[1]) / self.mass - self.ax) * (1.0 - math.exp(-dt / self.wt_tau))
        self.v[0] += fw[0]/self.mass*dt; self.v[1] += fw[1]/self.mass*dt
        self.pos[0] += self.v[0]*dt; self.pos[1] += self.v[1]*dt
        self.w += torque/I*dt; self.h += self.w*dt

DT = 1/120
FRONT_B, FRONT_MU, MARGIN, RATE_K = 10.5, 1.05, 1.0, 8.0
PRESETS = {'forgiving': (0.09, 9.0, 1.0, 6.0), 'balanced': (0.13, 10.5, 1.05, 8.0), 'lively': (0.18, 12.0, 1.1, 12.0)}

def apply_preset(k, name):
    k.cg_h, k.ft.B, k.ft.mu, k.rate_k = PRESETS[name]

def straight():
    k = Kart(); k.throttle = 1.0; t = 0.0; marks = {}
    for i in range(int(25/DT)):
        k.step(DT); t += DT; v = math.hypot(*k.v) * 3.6
        for m in (30, 60, 80):
            if v >= m and m not in marks: marks[m] = t
    print("straight line: " + ", ".join(f"0-{m} km/h {marks.get(m, float('nan')):.1f}s" for m in (30, 60, 80))
          + f"; at 25 s {math.hypot(*k.v)*3.6:.0f} km/h, {k.rpm:.0f} rpm, distance {k.pos[0]:.0f} m")

def corner(speed_kmh, steer_in):
    k = Kart(); k.v = [speed_kmh/3.6, 0.0]; k.steer_in = steer_in; k.throttle = 0.3
    maxlat = 0.0
    for i in range(int(8/DT)):
        k.throttle = 0.3 if math.hypot(*k.v) < speed_kmh/3.6 else 0.0
        k.step(DT)
        if not all(math.isfinite(x) for x in k.v): print("  UNSTABLE"); return
    sp = math.hypot(*k.v)
    radius = sp / abs(k.w) if abs(k.w) > 1e-6 else float("inf")
    print(f"corner {speed_kmh} km/h, steer {steer_in:+.2f}: settled {sp*3.6:.0f} km/h, radius {radius:.1f} m, "
          f"lat g {sp*abs(k.w)/9.81:.2f}, slip F {math.degrees(k.slip_f):.1f} R {math.degrees(k.slip_r):.1f} deg")

def brake():
    k = Kart(); k.v = [25.0, 0.0]; k.brake = 1.0; n = 0
    while math.hypot(*k.v) > 0.5 and n < 10 * 120:
        k.step(DT); n += 1
    print(f"braking 90 km/h to stop: {n*DT:.1f} s, {k.pos[0]:.0f} m")

def step_input(speed_kmh, assist):
    k = Kart(); k.assist = assist; k.v = [speed_kmh/3.6, 0.0]; k.steer_in = 1.0
    t = 0.0; maxr = 0.0; maxf = 0.0
    for i in range(int(3/DT)):
        k.throttle = 0.4 if math.hypot(*k.v) < speed_kmh/3.6 else 0.0
        k.step(DT)
        maxr = max(maxr, abs(math.degrees(k.slip_r))); maxf = max(maxf, abs(math.degrees(k.slip_f)))
    sp = math.hypot(*k.v)
    print(f"full-lock step at {speed_kmh} km/h assist={assist}: after 3 s {sp*3.6:.0f} km/h, "
          f"yaw {math.degrees(k.w):.0f} deg/s, lat g {sp*abs(k.w)/9.81:.2f}, peak slip F {maxf:.1f} R {maxr:.1f} deg")

if __name__ == "__main__":
    straight(); brake()
    for sp in (30, 50, 70, 90):
        for a in (False, True): step_input(sp, a)
