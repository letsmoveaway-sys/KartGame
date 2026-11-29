"""Left-right weave spin check (python mirror). Run: python3 tools/weave_check.py"""
import math, importlib.util, os
here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location('s', os.path.join(here, 'sim_check.py'))
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
DT = m.DT
spins = total = 0; worst = 0.0
for sp in (40, 60, 80, 95):
    for thr in (None, 1.0):
        for hz in (0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0):
            k = m.Kart(); k.v = [sp / 3.6, 0.0]; peak = 0.0
            for i in range(int(5 / DT)):
                t = i * DT
                k.steer_in = (1.0 if math.floor(t * 2 * hz) % 2 == 0 else -1.0) if t > 0.5 else 0.0
                k.throttle = thr if thr is not None else (0.35 if math.hypot(*k.v) < sp / 3.6 else 0.0)
                k.step(DT); peak = max(peak, abs(math.degrees(k.slip_r)))
            total += 1; spins += peak > 30; worst = max(worst, peak)
print(f"weave cases: {total}, spins: {spins}, worst peak rear slip {worst:.1f} deg")
