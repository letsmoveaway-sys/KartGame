# Loaded with preload() by main3d.gd (no class_name: new global classes need an editor import to register).
extends RefCounted
## Look and feel styles. 0 = "photoreal" (the default: the photo-matched look and the handling presets exactly as they
## were), 1 = "arcade" (Karting Superstars-like: bright, saturated, bold colours, simpler lighting, easier handling).
## main3d.gd switches with F6. Photoreal is the rollback: nothing here changes it, and switching back restores it.

const NAMES := ["photoreal", "arcade"]

# Arcade handling, applied on top of whichever preset (forgiving / balanced / lively) is selected. The three presets'
# own numbers are untouched. Power and drag are NOT changed, so straight-line speed and lap-time scale stay as they were.
# Tuned on the Python mirror of the physics (tools/sim_check.py): about +10% lateral grip and about 8% shorter braking,
# with no more rear slip than the preset in the left-right weave test (0 spins in 56 cases for every preset).
# Quicker steering, a lower centre of gravity and extra lock were tried and made the weave spin, so they are not used.
const ARCADE_FRONT_GRIP := 1.10   # front tyre peak friction x: more bite on turn-in, less understeer slide
const ARCADE_REAR_GRIP := 1.10    # rear tyre peak friction x: holds the tail on throttle and lift-off
const ARCADE_BRAKE := 1.10        # brake force x: shorter stopping


## Applies (arcade = true) or removes (false) the arcade handling. Always starts from the selected preset's own
## numbers, so it never compounds and switching back to photoreal restores them exactly.
static func apply_handling(kart: KartPhysics, arcade: bool) -> void:
	if not kart.has_meta("style_base"):
		kart.set_meta("style_base", {"rear_mu": kart.rear_tyre.mu, "margin": kart.steer_margin, "brake": kart.brake_force_max})
	var base: Dictionary = kart.get_meta("style_base")
	kart.apply_preset(kart.preset_name)          # the preset's own cg height, front tyre and steering-rate numbers
	kart.rear_tyre.mu = base["rear_mu"]
	kart.steer_margin = base["margin"]
	kart.brake_force_max = base["brake"]
	if not arcade:
		return
	kart.front_tyre.mu *= ARCADE_FRONT_GRIP
	kart.rear_tyre.mu *= ARCADE_REAR_GRIP
	kart.brake_force_max = float(base["brake"]) * ARCADE_BRAKE


const ARCADE_SKY_SHADER := """
shader_type sky;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}
void sky() {
	vec3 d = EYEDIR;
	float h = clamp(d.y, 0.0, 1.0);
	vec3 col = mix(vec3(0.66, 0.88, 1.0), vec3(0.14, 0.46, 0.98), pow(h, 0.55));
	if (d.y > 0.0) {
		// Puffy clouds with fairly hard edges and a soft blue-grey underside, like a cartoon sky.
		vec2 uv = d.xz / (d.y + 0.25) * 1.2 + vec2(3.0, 1.0);
		float body = smoothstep(0.50, 0.58, fbm(uv));
		float under = smoothstep(0.50, 0.78, fbm(uv + vec2(0.12, 0.18)));
		vec3 cloud = mix(vec3(1.0), vec3(0.84, 0.91, 1.0), under * 0.7);
		col = mix(col, cloud, body * smoothstep(0.0, 0.14, d.y));
	} else {
		col = vec3(0.70, 0.89, 1.0);
	}
	COLOR = col;
}
"""


## The bright cartoon sky used by the arcade style (a ShaderMaterial for Sky.sky_material).
static func arcade_sky_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = ARCADE_SKY_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	return m
