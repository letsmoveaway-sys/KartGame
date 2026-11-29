"""Mid-corner brake/throttle stability check. Run: python3 tools/corner_check.py"""
import math, importlib.util, os
here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location('s', os.path.join(here, 'sim_check.py'))
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
DT = m.DT

def scen(name, entry_kmh, steer, action, assist, secs=2.0):
    k = m.Kart()
    k.ft.lateral_priority = k.rt.lateral_priority = assist
    k.v = [entry_kmh / 3.6, 0.0]; k.steer_in = steer
    tgt = entry_kmh / 3.6
    for i in range(int(2 / DT)):
        k.throttle = 0.35 if math.hypot(*k.v) < tgt else 0.0; k.step(DT)
    h0 = k.h; maxslip = 0
    k.brake = 1.0 if action == 'brake' else 0.0
    k.throttle = 1.0 if action == 'throttle' else 0.0
    for i in range(int(secs / DT)):
        k.step(DT); maxslip = max(maxslip, abs(math.degrees(k.slip_r)))
    print(f"  {name:22s} assist={assist!s:5}: yaw change {abs(math.degrees(k.h-h0)):4.0f} deg, "
          f"peak rear slip {maxslip:5.1f} deg, final {math.hypot(*k.v)*3.6:3.0f} km/h")

for sp in (40, 60, 80):
    print(f"cornering at {sp} km/h, steering held, input at t=2 s")
    for act in ('none', 'brake', 'throttle'):
        for a in (False, True): scen(act, sp, 0.6, act, a)
