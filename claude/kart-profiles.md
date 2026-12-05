# Kart profiles (scripts/kart_profiles.gd)
Each venue runs its own kart. `club100_junior` is the original game kart (Rotax Junior MAX 125, 140 kg, KE1 tyres) and is unchanged. A track JSON names its kart with `"kart_profile"`; Setup > Kart overrides ("Venue kart" = the track's own). AI karts use the same profile. Engine sound follows the engine kind (two-stroke, four-stroke at half the firing rate, electric whine).

| Profile | Source | Used at |
|---|---|---|
| daytona_dmax | Daytona spec sheet: Birel ART N35-ST, Junior Rotax 125 cc, 23 hp, 140 kg, Dunlop KE-1, claims 70 mph | Daytona Tamworth (DMAX sessions) |
| daytona_n35st | Daytona: Birel N35-ST, Honda GX270, 8.5 hp, 145 kg, Heidenau, claims 50 mph | Daytona Tamworth (standard) |
| teamsport_petrol | TeamSport Leeds page: Biz Evo3XP, Honda GX200RH, belt drive, up to 45 mph | TeamSport Leeds |
| teamsport_electric | TeamSport: lithium battery electric kart, up to 45 mph, lighter, quick off the line. No figures published | TeamSport Nottingham (page says electric); Sheffield not stated |
| teamsport_junior | TeamSport Leeds: Biz Evo Cadet, Honda GX160RH, up to 25 mph | junior sessions |

ESTIMATES (nothing published): hire-kart tyre grip (Heidenau 0.65, indoor floor 0.55 of Club 100 grip), masses of the TeamSport karts, all gearing, clutch points, drag area, the electric motor curve. Honda GX270/GX200/GX160 torque peaks and power (19.1 Nm and 6.3 kW, 12.4 Nm and 4.1 kW, 10.3 Nm and 3.6 kW) are the Honda datasheet figures with a guessed curve shape. The DMAX has the same engine and tyres as Club 100 Junior, so it drives the same (Daytona's 70 mph claim is not reproduced: that kart tops out near 59 mph). Gearing was set so each kart's top speed on a long straight lands near the venue's quoted speed (tools/kart_profile_test.gd). Still open: kart look (livery, bumpers), TeamSport Sheffield kart type, real drivers' weights.
