# KartGame: real values for kart physics

## Applied 2026-12-05 (Sonnet)
- Clutch: grabs from 4000 rpm (sourced), full lock-up stays 7000 (guess). Feather throttle no longer launches the kart.
- Brakes: rear only (front share 0). To keep about 0.9 g stopping, tyre grip was raised: rear mu 1.2 -> 1.8, front 1.5-1.65 by preset (same front/rear ratio as before). Tuned, no KE1 figure exists.
- Mass 130 kg (Oli is Junior Super-LW: 60 kg driver + about 70 kg kart; 140 kg for Lightweight), wheelbase 1.07 m and rear track 1.41 m (Birel N-35 XR ST rental table, the N35X is assumed the same).
- power_scale 0.43 -> 0.48 and cda 0.45 -> 0.50, refitted on the best-acceleration envelope of the onboard speed trace (2 to 2.5 m/s2 at 10-14 m/s, 1.8 at 16-20, 1.2 at 22, 0.6-0.9 at 24-25). Flat out about 95 km/h (video 93). The torque curve shape is still a guess, so the match is within about 0.3 m/s2.
- Still unconfirmed, flagged in `KartPhysics.UNCONFIRMED_VALUES`: Club100 Junior weight, sprockets (overall_ratio), rev limit, lock-up rpm, torque curve shape, rear weight share.
- New (all ESTIMATES): solid axle with inner rear wheel lift (onset 1.0 g, full 1.3 g), axle scrub, tyre temperature (best 55 C) and wear, marbles off the racing line.

- Update 2026-12-05 (later): all tyre grip multiplied by `KartPhysics.GRIP_SCALE = 1.5` (rear mu 2.7, balanced front 2.36), supported by the speed trace vs track curvature (about 1.7 g p95, 2.1 g peak). Stops are now pedal-limited at about 1.1 g (video 1.13 g). AI flying lap 75.2 s vs video 72.0 s.

- Research 2026-12-05 (Sonnet), Club100 Junior details:
  - Kart is a **Birel N35X** (rental-type chassis, Kelgate K brake, Dellorto 34 mm fixed-jet carb), Rotax Junior MAX, Dunlop KE1, "free revving 20 hp" (so possibly under the 23 hp datasheet figure) [club100.co.uk/about/karts](https://club100.co.uk/about/karts/adult-karts/). Our wheelbase 1.045 m is from the S19 racing chassis, not the N35X.
  - **Weights** are by driver class with lead ballast on the kart: Junior Super-LW 60 kg (driver must be 41 kg+), Junior LW 70 kg (driver 63 kg+) [FAQs](https://club100.co.uk/about/faqs/). So total = driver class weight + kart (about 70 kg, CIK minimum): about 130 kg Super-LW, 140 kg LW. We use 140. Tell me Oli's class to set it exactly.
  - **Sprockets**: Club100 publishes nothing (its Junior regulations page says "coming soon"). Closest published Junior MAX figures: Rotax Grand Finals 13 front, 73-75 rear (ratio 5.6-5.8) [RMCGF 2025 tech regs](https://www.eikoms.com/ROTAX/RMCGF/2025_Bahrain/TECHNICAL_REGS_RMCGF2025_JUN_MAX_DD2_APPROVED.pdf); Rotax manual example 12/78 (6.5). Kept 6.5 pending the real figure; the true value is somewhere 5.6-6.5. Ask club100 racing@club100.co.uk or read the chain sprockets off Oli's kart.
  - **Rev limit**: Rotax datasheets and the Motorsport UK yearbook give none. kart-sim.com lists Junior MAX at 14,800; kartpulse forum users see 14,200 (pre-Evo) and expect 14,800 (Evo). Set 14,800. Not reached at Silverstone (about 11,500 rpm flat out).
  - Clutch: Motorsport UK Karting Yearbook 2026 D2.4 repeats "engage at 4000 rpm maximum" for the Junior MAX. Other class weight (Motorsport UK Rotax Junior Max, D2.7.2): 145 kg including driver, a general UK class rule, not Club100.

- Update 2026-12-05 (N35X): wheelbase 1.045 -> 1.07 m, track_width (lateral transfer) 1.20 -> 1.41 m, from the Birel rental brochure's N-35 XR ST table (front track 1.208 m, 40 mm axle, rear hydraulic 180 mm disc, so rear-only braking still fits) [Birel rental brochure](https://www.birelart.com/assets/elfinder-2/files/download/brochure/rental_gasoline_web.pdf). Its 140 kg weight is a complete rental kart and not usable. Power: Club100 says "20hp", so a new `engine_derate = 20/23 = 0.87` multiplies the datasheet torque; power_scale was refit to 0.55 so the product stays 0.48 (the video-fitted figure). Lap unchanged: AI 75.3 s vs video 72.0 s, top speed 95 km/h.

- Oli is Junior Super-Lightweight (Dan, 2026-12-05): mass 130 kg, pedal brake force 1450 -> 1350 N so stops stay about 1.1 g (video 1.13 g). AI lap 74.65 s vs video 72.0 s.

Original research notes follow.


Scope: `scripts/kart_physics.gd` and `scripts/tyre_model.gd`. No code was changed. Researched 2026-12-05.

**Status key:** SOURCED = a published figure. DERIVED = arithmetic from sourced figures. ESTIMATE = my engineering judgement, no source found, needs measuring. TUNED = already set by feel or against the onboard video, so keep it unless the underlying numbers change.

## The headline findings

1. **`power_scale = 0.43` is probably hiding errors elsewhere.** The code uses the real Rotax torque at 100% of the datasheet, then scales it to 43% to match 1.1-1.6 m/s² from the onboard video. That video acceleration is averaged over a corner-heavy lap, where the driver is part-throttle and also fighting cornering drag. At 20 m/s the kart at full datasheet torque would give about 4.8 m/s² with the current ratio. I would not trust the 0.43 until it is refit against a straight-line segment of the speed trace (`data/reference/club100_speed.json`) with sourced gearing, drag and rolling resistance in place. Flat-out 93 km/h needs only about 5 kW at the wheels with the current drag figures, so top speed is not what limits it.
2. **Clutch engagement conflicts with the Rotax regs.** The Rotax technical specification says engagement of the centrifugal clutch must be at **4,000 rpm maximum** (the kart without driver must start to move). The code has `clutch_rpm = 7000` as the slip-to-lock point. That can be defended as full lock-up, but engagement itself should start at or below 4,000 rpm.
3. **Braking should be rear-only for a Club100 Junior.** CIK-FIA Art. 4.12.1 says that in direct-drive classes the brake acts on the rear axle only, and the Birel RY30 direct-drive model lists a rear hydraulic brake only. The 40% front share exists to compensate for low tyre grip, so the root fix is the tyre mu below, not the brake split.
4. **There is no published Dunlop KE1 grip data.** Tyre `mu`, `B` and `C` can only be fitted from the video (corner speeds against track curvature). Every other number can at least be bounded by regulations.
5. **Club100's own Junior minimum weight was not found.** Club100's site gives only driver minimum weight 41 kg and height 157 cm. The Club100 regs were not retrievable. The closest sourced figure is CIK-FIA OK-Junior (140 kg kart plus driver), which I use as a proxy. Please confirm against the Club100 regs/infopack.

## Class facts used (sourced)

- Club100 Junior and Senior run the **Rotax Junior Max** engine, a **Birel ART** chassis (identical in both classes) and **Dunlop KE1** tyres, all supplied by the club. [Wikipedia: Club100](https://en.wikipedia.org/wiki/Club100)
- Junior driver minimum weight 41 kg, minimum height 157 cm. [club100.co.uk](https://club100.co.uk/)
- Rotax 125 Junior MAX Evo: 17 kW (23 hp) and 19 Nm at 8,500 rpm, bare engine 11.8 kg, power pack 23.0 kg. [Rotax](https://rotax-racing.com/products/125-junior-max-evo). Check: 17 kW / (8500 x 2pi/60) = 19.1 Nm, so the two figures are consistent.
- Rotax clutch engagement at most 4,000 rpm. [Rotax MAX technical specifications](https://autosport.ee/wp-content/uploads/2025/04/Rotax-MAX-Engines-2024-Technical-Specifications2025.pdf)
- Birel ART RY30-S19 DD: wheelbase 1045 mm, rear track 635, front track 715, 50 mm axle, rear-only hydraulic brake, 180 mm rear disc. [Birel ART brochure](https://www.birelart.com/assets/elfinder-2/files/download/brochure/Birel%20ART%20S19web.pdf)
- CIK-FIA Technical Regulations 2023 ([PDF](https://www.fiakarting.com/sites/default/files/2023-01/6.0_RT2023.pdf)): 5-inch wheels, max outer diameter 280 mm front and 300 mm rear (Art. 4.13.1); OK-Junior minimum 140 kg kart plus driver, kart alone at least 70 kg without fuel; Group 2 wheelbase 101-107 cm; rear axle 50 mm maximum; direct-drive brakes on the rear axle only (Art. 4.12.1).
- Dunlop kart tyre sizes: front 10x4.50-5, rear 11x7.10-5, as listed in the [Dunlop catalogue](https://cdn.shopify.com/s/files/1/1173/8622/files/2017Dunlop_KartTyre_catlog.pdf) (the KE1 is not in that catalogue; sizes are the standard ones, not confirmed for KE1).

## Chassis

| Constant | Now | Proposed | Basis | Status |
|---|---|---|---|---|
| `mass` | 145 | **140** (before fuel), then add about 2 kg fuel as a separate term if wanted | CIK OK-Junior minimum 140 kg kart plus driver. Club100 figure unconfirmed. | SOURCED (proxy) |
| `wheelbase` | 1.04 | **1.045** | Birel RY30-S19 1045 mm; CIK range 1.01-1.07 m. Current value is within regs, so low priority. | SOURCED |
| `rear_weight_share` | 0.55 | keep 0.55 until measured | No source. Karts are usually quoted at roughly 55-60% rear with a driver, but I could not verify it. Corner-weight a real kart if possible. | ESTIMATE |
| `yaw_gyration` | 0.5 | keep 0.5 | No source. Plausible for a compact kart with the driver and engine near the centre. | ESTIMATE |
| `steer_max` | 0.38 | keep 0.38 | No source for steering lock. Rule-of-thumb figure only. | ESTIMATE |
| `cg_height` | 0.18 | keep 0.18 | Already tuned: 0.25 made lift-off spin, 0.12 felt dead. No sourced figure. | TUNED |

## Drivetrain

| Constant | Now | Proposed | Basis | Status |
|---|---|---|---|---|
| `wheel_radius` | 0.14 | keep 0.14 | An 11-inch rear tyre is about 279 mm outside diameter (radius 0.14 m), under the CIK 300 mm maximum. Front tyre is the smaller 10-inch (about 0.127 m), which matters only if front wheel speed is ever used. | DERIVED |
| `overall_ratio` | 6.5 | keep 6.5 until the real sprockets are confirmed | 12/78 from a Rotax manual example. Club100's actual gearing was not published where I looked; ask the club or read it off a kart. | ESTIMATE |
| `clutch_rpm` | 7000 | split into engage (about 4,000) and full lock-up (keep about 7,000) | Rotax regs: engagement 4,000 rpm maximum. Lock-up rpm is not published. | SOURCED (engage) / ESTIMATE (lock-up) |
| `rev_limit` | 14000 | keep, but verify | I could not find the Junior Max limiter in the datasheets I could read. The code's torque curve already tails off to 14,800. | ESTIMATE |
| `torque_curve` | 12 / 17 / 19 / 15.3 / 10.3 / 6.1 / 3.0 Nm at 5.5k...14.8k rpm | keep the 8,500 rpm point; replace the shape with the datasheet graph | Only the peak (19 Nm at 8,500 rpm, 17 kW) is published as numbers. The Rotax data sheet has a power graph but no readable table. Trace the graph by hand. | SOURCED (peak) / ESTIMATE (shape) |
| `drivetrain_eff` | 0.95 | keep | Typical chain drive figure, no kart-specific source. | ESTIMATE |
| `power_scale` | 0.43 | **refit** (see headline 1) | Calibrated to corner-heavy video data, not straight-line data. | TUNED, suspect |
| `brake_force_max` / `front_brake_share` | 1450 N / 0.40 | **rear only** (share 0.0), with force set so tyre grip limits it | CIK Art. 4.12.1 and Birel DD spec. The front share is a workaround for low tyre mu. | TUNED, conflicts with source |

## Weight transfer, resistance

| Constant | Now | Proposed | Basis | Status |
|---|---|---|---|---|
| `wt_tau` | 0.06 s | keep | Chosen to stop 120 Hz chatter; not a physical constant. | TUNED |
| `cda` | 0.45 m² | keep, then fit to the 93 km/h top speed once gearing is confirmed | No source for a seated-driver kart. Plausible. | ESTIMATE |
| `air_density` | 1.2 | keep (1.225 is the ISA sea-level figure; 1.2 is fine for a 15-20 °C UK day) | Standard atmosphere. | SOURCED |
| `rolling_resistance` | 0.015 | keep, tune with `cda` | No source for kart slicks. | ESTIMATE |

## Steering feel (all tuned, no real-world values to find)

`steer_rate`, `steer_margin`, `steer_rate_speed_k`, `analog_steer_k_scale`, `steer_flick_time_analog` (0.10 s), `steer_flick_time_keys` (0.18 s). These are input-feel settings, and the flick times came directly from playtest feedback on 2026-12-05. Leave them alone.

## Tyre model (`tyre_model.gd`)

| Constant | Now | Proposed | Basis | Status |
|---|---|---|---|---|
| `mu` | 1.2 | fit from video | No published KE1 grip. Fit it so the model's cornering speeds match the speed trace on the known track curvature. Kart slicks are generally quoted well above road-car tyres, but I have no source for a KE1 number. | ESTIMATE |
| `B`, `C` | 14, 1.4 | keep for shape; check peak slip (8-9 deg) against a real kart if telemetry exists | No source. | ESTIMATE |
| load sensitivity | none | consider adding | Real tyres lose mu as load rises; the file already says it is a swap-in module. | n/a |

## Suggested order of work (with the model for each step)

Target feel is Club100 Junior, KartSim-style but fun: medium realism now, a harder sim preset later. So the sourced numbers go in the balanced preset first, and the tuned-by-feel ones stay as they are.

1. Ask the club (or read it off Oli's kart) for the Junior minimum weight, sprocket sizes and rev limit. Dan, or Sonnet to draft the message.
2. Read the Rotax power graph into a torque table. **Sonnet** (careful graph reading, low risk).
3. Refit `power_scale`, `cda` and `rolling_resistance` together on a straight-line section of the speed trace. **Opus** (several coupled unknowns, easy to hide errors).
4. Fit tyre `mu` from corner speeds, then set the front brake share to zero and check braking is still near the video's roughly 40 km/h per second. **Opus**.
5. Apply the sourced values (mass, wheelbase, clutch engagement split) and rerun the headless tests. **Sonnet**.
6. Only then revisit the tuned-by-feel numbers, with Oli driving. Dan and Oli.
