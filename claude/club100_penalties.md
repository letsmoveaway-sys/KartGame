# Club 100 penalties: what the real rules say and what the game does

Source: Club100 Racing "Rules & Regulations" PDF, 2021 SP60 championship edition (club100.co.uk/wp-content/uploads/2021/02/Club100-SP60-LW-HW-SHW-Championship_Rules-and-Regs_2021.pdf). The Junior regulations and info packs on club100.co.uk/downloads are still "coming soon", so the Junior rules are assumed to match this edition. Re-check when they appear.

## Real rules (article numbers from that PDF)
- Flags (Rule 13): black = penalty, return to pits for a stop/go (10 s, 20 s at Buckmore); ignoring it adds 10 s a lap. Black and white diagonal = warning for contact, kerbing etc. Yellow = incident ahead, no overtaking. Blue = about to be lapped.
- 15a gaining one place by contact: 4 places (second time: black flag, 10 s stop/go). 15b forcing another driver wide: 4. 15c contact that gains and halts a driver: 6. 15d contact that halts several karts: black flag, 40 s. 15e cone: 1. 15f overtaking under yellow: 4 a place. 15g spinning under yellow: 2. 15h excessive kerbing after two warnings: 2. 15i deliberate contact after two warnings: 2. 15k forcing a driver off on purpose: black flag, 0 points. 15l omitting part of the circuit: one lap. 15m blocking (changing direction more than once on a straight): exclusion. 15q deliberate jump start: 2 places per place gained. 15t track limits after two warnings: 2 places.
- 7j false start: 5 minutes off race time. No penalty points exist, and no rule penalises the state of the front bumper or nose cone (6c only lists them as pre-drive checks).

## In the game (scripts/race_control.gd, Setup > Penalties: Off / Lenient / Club 100 strict)
- Only in races (not free practice or the arena). AI karts are judged by the same code as the player.
- Track limits: whole kart (centre 0.7 m) beyond the white line for 0.25 s. Strict: 2 warnings then 2 places each time. Lenient: 4 warnings then 1 place.
- Contact (hits of 1 m/s or more strict, 2 lenient; none in the first 6 s off the grid): fault is the kart behind (rear-end) or the one steering into the other (side by side, otherwise "racing incident"). Judged 2.5 s later: victim stopped 6 places, victim run off the track 4, attacker gained a place 4 (second time 10 s), otherwise warnings then 2 places. Lenient only penalises the first two kinds, at half size.
- Blocking (strict only): changing direction more than once on a straight with a kart close behind. First time a warning, then a black flag and 10 s (real rule is exclusion; too harsh for the game).
- Jump start: full throttle in the last 0.4 s before the lights go out. 5 s strict, 3 s lenient (real rule is for rolling starts; the game uses a standing grid).
- No pit lane, so stop/go and exclusion become seconds added to race time. Seconds add to the finish time, then places drop the kart down the order.
- Not done: yellow flags (overtaking or spinning under yellow, 15f/15g), cones, cutting the circuit (15l), black flag for ignoring, blue flags, AI jump starts, contact after the chequered flag.
- HUD: scripts/penalty_hud.gd (flag banner for you, status strip under the lap time, feed of everyone's penalties). Results screen has a PENALTY column and a RACE CONTROL list with WATCH buttons that open the replay 5 s before each incident.
- Test: run_penalties.bat (36 checks, tools/penalty_test.gd); screenshots: run_penalty_shots.bat.
