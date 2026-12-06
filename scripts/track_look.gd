# Loaded with preload() by main3d.gd (no class_name: new global classes need an editor import to register).
extends RefCounted
## Look of the track surfaces and the sky (roadmap steps B2, B3, B5).
##  - Textured tarmac, gravel, kerbs and grass (CC0 Poly Haven, see assets/textures/CREDITS.md), loaded at runtime.
##    Every texture is optional: when a file is missing the shaders fall back to procedural surfaces.
##  - Raised kerbs with a real cross-section, rumble ribs, painted run-off on corner outsides, a rubbered-in
##    racing line with tyre marks, white edge lines painted in the tarmac shader (no z-fighting strips).
##  - HDRI sky whose sun direction also drives the directional light.
## Kerb profile constants are at the top so the kerb physics (step C10) can use the same numbers.

const TEX_DIR := "res://assets/textures/"

# ---------------------------------------------------------------- kerb cross-section (shared with C10)
## Raised apex kerb: x = distance beyond the tarmac edge (m), y = height above the tarmac (m).
## Sloped inner face, flat top, short drop on the outside.
const KERB_PROFILE := [Vector2(0.0, 0.0), Vector2(0.15, 0.055), Vector2(0.60, 0.065), Vector2(0.90, 0.0)]
const KERB_WIDTH := 0.9          # m
const KERB_FLAT_SCALE := 0.3     # height factor of the low concrete strip used on straights and corner outsides
const KERB_BLOCK := 1.0          # red/white block length along the lap, m
const APEX_CURVATURE := 0.03     # 1/m: corners tighter than about 33 m radius get raised kerbs on the inside
const RUNOFF_WIDTH := 1.4        # painted run-off beyond the kerb on corner outsides, m
const STEP := 1.0                # resampling step of the surface meshes along the lap, m

# Vertex colour: rgb = base tint, alpha = surface kind (the shader decodes round(alpha * 5)).
const C_TARMAC := Color(0.088, 0.088, 0.088, 0.0)        # 0 tarmac
const C_KERB_FLAT := Color(0.84, 0.84, 0.82, 0.2)       # 1 flat concrete kerb
const C_KERB_RED := Color(0.72, 0.72, 0.70, 0.4)        # 2 raised apex kerb (with rumble ribs)
const C_KERB_WHITE := Color(0.86, 0.86, 0.84, 0.4)
const C_GRAVEL := Color(0.50, 0.28, 0.12, 0.6)          # 3 gravel (orange, as in the drone footage)
const C_RUNOFF := Color(0.50, 0.09, 0.08, 0.8)          # 4 painted run-off


## Kerb height (m above the tarmac) at distance d (m) beyond the tarmac edge. 0 outside the kerb.
## raised = false gives the low flat concrete strip.
static func kerb_height_at(d: float, raised := true) -> float:
	if d <= 0.0 or d >= KERB_WIDTH:
		return 0.0
	for i in range(KERB_PROFILE.size() - 1):
		var a: Vector2 = KERB_PROFILE[i]
		var b: Vector2 = KERB_PROFILE[i + 1]
		if d <= b.x:
			var t := (d - a.x) / maxf(b.x - a.x, 0.0001)
			return lerpf(a.y, b.y, t) * (1.0 if raised else KERB_FLAT_SCALE)
	return 0.0


# ---------------------------------------------------------------- shaders
const SURFACE_SHADER := """
shader_type spatial;
render_mode cull_disabled;

uniform float half_width = 4.0;
uniform float tarmac_has = 0.0;
uniform float gravel_has = 0.0;
uniform float kerb_has = 0.0;
uniform float tarmac_lum = 0.3;
uniform float tarmac_light = 1.0;    // venue look: >1 = older, lighter grey tarmac (JSON look.tarmac)
uniform float gravel_lum = 0.3;
uniform float kerb_lum = 0.3;
uniform float arcade = 0.0;          // 0 = photoreal (everything below unchanged), 1 = arcade style (bold flat colours)
// Weather (scripts/weather.gd; the same maths): water on the surface, the racing line that has dried, puddles.
uniform float wet_level = 0.0;
uniform float line_dry = 0.0;
uniform float puddle_amt = 0.0;
uniform float rain_amt = 0.0;
uniform float lap_len = 1000.0;
uniform vec4 puddles[10];
uniform sampler2D tarmac_diff : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tarmac_nor : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tarmac_rough : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_diff : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_nor : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_rough : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D kerb_diff : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D kerb_nor : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D kerb_rough : filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 wpos;
varying vec3 wnorm;
varying vec3 wtan;
varying float v_half;        // half the tarmac width at this point of the lap (CUSTOM0.x), 0 = use the uniform

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = NORMAL;
	wtan = TANGENT;
	v_half = CUSTOM0.x;
}

float hash21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x), mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

// Texture lookup in world metres with two defences against visible tiling: a second, rotated and
// rescaled copy blended in by low-frequency noise, and a large-scale copy that takes over with distance.
vec4 tex_nt(sampler2D t, vec2 p, float tile, float dist) {
	vec2 uv = p / tile;
	vec4 a = texture(t, uv);
	vec4 b = texture(t, vec2(uv.x * 0.8 + uv.y * 0.6, -uv.x * 0.6 + uv.y * 0.8) * 0.43 + vec2(0.37, 0.61));
	float m = smoothstep(0.30, 0.70, vnoise(p * 0.11));
	vec4 nearc = mix(a, b, m);
	vec4 farc = texture(t, uv * 0.13 + vec2(0.21, 0.47));
	return mix(nearc, farc, smoothstep(14.0, 70.0, dist));
}

void fragment() {
	float kind = floor(COLOR.a * 5.0 + 0.5);
	vec2 p = wpos.xz;
	float dist = length(VERTEX);
	float lat = UV.x;            // metres from the centreline, + = right
	float s = UV.y;              // metres along the lap
	vec3 base = COLOR.rgb;
	vec3 wn = normalize(wnorm);
	vec3 alb = base;
	float rough = 0.85;
	float spec = 0.3;
	vec3 nperturb = vec3(0.0);
	float nfade = 1.0 - smoothstep(8.0, 40.0, dist);
	vec3 lumw = vec3(0.299, 0.587, 0.114);

	if (kind < 0.5 || (kind > 3.5 && kind < 4.5)) {
		// tarmac (0) and painted run-off (4)
		float detail = 1.0;
		if (tarmac_has > 0.5) {
			float l = dot(tex_nt(tarmac_diff, p, 2.0, dist).rgb, lumw);
			detail = clamp(l / tarmac_lum, 0.4, 2.2);
			vec3 nm = tex_nt(tarmac_nor, p, 2.0, dist).xyz * 2.0 - 1.0;
			nperturb += vec3(nm.x, 0.0, -nm.y) * 0.9 * nfade;
			rough = tex_nt(tarmac_rough, p, 2.0, dist).r;
		} else {
			// Procedural fallback: smooth value-noise grain (not hashed cells, which looked blocky up close).
			float fade = clamp(1.0 - length(fwidth(p)) * 18.0, 0.0, 1.0);
			float grain = (vnoise(p * 38.0) - 0.5) * fade;
			float wear_p = vnoise(p * 0.12) * 0.6 + vnoise(p * 0.7) * 0.4;
			detail = (0.82 + 0.32 * wear_p) * (1.0 + 0.30 * grain);
			rough = clamp(0.78 + 0.18 * wear_p - 0.15 * grain, 0.0, 1.0);
		}
		alb = base * detail * (kind < 0.5 ? tarmac_light : 1.0);
		if (kind < 0.5) {
			// M1a: darker repair patches and oil stains scattered over the tarmac, as in the onboard footage
			float pt = smoothstep(0.62, 0.74, vnoise(p * 0.35 + vec2(2.0, 8.0)) * 0.7 + vnoise(p * 1.3) * 0.3);
			alb *= 1.0 - 0.46 * pt;
		}
		spec = 0.35;
		if (kind < 0.5) {
			// Rubbered-in racing line (UV2.x = line offset, UV2.y = intensity) and two tyre-mark streaks.
			float dl = lat - UV2.x;
			float rub = exp(-dl * dl / 0.9) * UV2.y;
			float streak = smoothstep(0.09, 0.03, abs(abs(dl) - 0.55));
			float marks = streak * smoothstep(0.42, 0.62, vnoise(vec2(s * 0.18, 3.7))) * UV2.y;
			alb *= 1.0 - 0.50 * rub;
			alb *= 1.0 - 0.40 * marks;
			rough -= 0.14 * rub;
			// Worn tarmac: hairline cracks, dusty edges, loose rubber and grit off the racing line, bleached aggregate.
			float crk_fade = clamp(1.0 - length(fwidth(p)) * 6.0, 0.0, 1.0);
			float cr1 = 1.0 - abs(vnoise(p * 0.55 + vec2(11.0, 4.0)) * 2.0 - 1.0);
			float cr2 = 1.0 - abs(vnoise(p * 1.7 + vec2(3.0, 19.0)) * 2.0 - 1.0);
			float crack = smoothstep(0.955, 0.985, cr1) * smoothstep(0.35, 0.6, vnoise(p * 0.09)) + 0.6 * smoothstep(0.965, 0.99, cr2) * smoothstep(0.55, 0.75, vnoise(p * 0.2 + vec2(5.0, 1.0)));
			alb *= 1.0 - 0.32 * clamp(crack, 0.0, 1.0) * crk_fade;
			float off_line = smoothstep(1.0, 2.4, abs(dl)) * (1.0 - UV2.y * 0.5);
			float grit = smoothstep(0.55, 0.85, vnoise(p * 7.0)) * crk_fade;
			alb *= 1.0 + 0.16 * grit * off_line;
			float hw2 = v_half > 0.5 ? v_half : half_width;
			float dust = smoothstep(hw2 - 1.6, hw2 - 0.2, abs(lat)) * (0.5 + 0.5 * vnoise(p * 0.8));
			alb = mix(alb, alb * 1.25 + vec3(0.012, 0.011, 0.008), dust * 0.55);
			float bleach = smoothstep(0.5, 0.85, vnoise(p * 0.045 + vec2(30.0, 7.0)));
			alb *= 1.0 + 0.10 * bleach * (1.0 - UV2.y);
			rough = min(1.0, rough + 0.10 * dust);
			// White edge lines, 0.15 m wide just inside the tarmac edge, slightly worn.
			float w = max(fwidth(lat), 0.002);
			float hw = v_half > 0.5 ? v_half : half_width;
			float ea = hw - 0.18;
			float eb = hw - 0.03;
			float al = abs(lat);
			float edge = clamp(smoothstep(ea - w, ea + w, al) - smoothstep(eb - w, eb + w, al), 0.0, 1.0);
			float worn = 0.75 + 0.25 * vnoise(p * 2.5);
			alb = mix(alb, vec3(0.78) * worn * (0.6 + 0.4 * detail), edge);
			rough = mix(rough, 0.7, edge);
		}
	} else if (kind < 2.5) {
		// kerbs: flat concrete (1) and raised apex kerb with rumble ribs (2)
		float detail = 1.0;
		if (kerb_has > 0.5) {
			float l = dot(tex_nt(kerb_diff, p, 3.0, dist).rgb, lumw);
			detail = clamp(l / kerb_lum, 0.55, 1.6);
			vec3 nm = tex_nt(kerb_nor, p, 3.0, dist).xyz * 2.0 - 1.0;
			nperturb += vec3(nm.x, 0.0, -nm.y) * 0.8 * nfade;
			rough = tex_nt(kerb_rough, p, 3.0, dist).r;
		} else {
			detail = 0.9 + 0.2 * vnoise(p * 3.0);
			rough = 0.8;
		}
		alb = base * mix(1.0, detail, 0.7);
		alb *= 0.80 + 0.20 * (vnoise(p * 0.55) * 0.6 + vnoise(p * 3.1) * 0.4);   // dirty weathered concrete, not fresh white
		spec = 0.3;
		if (kind > 1.5) {
			float rib = sin(s * 6.2831853 / 0.30);
			nperturb += normalize(wtan) * rib * 0.35 * nfade;
			alb *= 0.94 + 0.06 * rib;
		}
	} else if (kind < 3.5) {
		// gravel (3)
		float detail = 1.0;
		if (gravel_has > 0.5) {
			float l = dot(tex_nt(gravel_diff, p, 2.1, dist).rgb, lumw);
			detail = clamp(l / gravel_lum, 0.45, 1.9);
			vec3 nm = tex_nt(gravel_nor, p, 2.1, dist).xyz * 2.0 - 1.0;
			nperturb += vec3(nm.x, 0.0, -nm.y) * 1.2 * nfade;
			rough = tex_nt(gravel_rough, p, 2.1, dist).r;
		} else {
			detail = 0.8 + 0.4 * vnoise(p * 30.0);
			rough = 0.95;
		}
		alb = base * detail;
		spec = 0.15;
	} else {
		float wear_o = vnoise(p * 0.12) * 0.6 + vnoise(p * 0.7) * 0.4;
		alb = base * (0.82 + 0.32 * wear_o);
	}

	if (wet_level > 0.001 && arcade < 0.5) {
		// Wet surface: darker, glossier, sky reflected; the racing line dries first; puddles are dark mirrors with rain rings.
		float hw_w = v_half > 0.5 ? v_half : half_width;
		float band = 1.0 - smoothstep(0.2, 0.75, abs(lat) / max(hw_w, 0.1));
		float film = kind < 0.5 ? wet_level * (1.0 - line_dry * band) : wet_level;
		if (kind > 2.5 && kind < 3.5) { film *= 0.5; }
		float pud = 0.0;
		if (kind < 0.5 && puddle_amt > 0.001) {
			for (int i = 0; i < 10; i++) {
				vec4 pz = puddles[i];
				float ds = abs(s - pz.x);
				ds = min(ds, lap_len - ds);
				float dl = lat - pz.y;
				float dd = sqrt(ds * ds / (pz.z * pz.z) + dl * dl / (pz.w * pz.w));
				dd += (vnoise(p * 1.1) - 0.5) * 0.35;
				pud = max(pud, 1.0 - smoothstep(0.5, 1.0, dd));
			}
			pud = clamp(pud * puddle_amt * (1.0 - 0.8 * line_dry * band), 0.0, 1.0);
		}
		float kf = clamp(film, 0.0, 1.0);
		if (kind > 0.5) { kf *= 0.55; }   // painted run-off and kerbs: a lighter sheen than the tarmac
		alb *= mix(1.0, 0.74, kf);
		rough = mix(rough, 0.07 + 0.12 * rough, kf);
		spec = mix(spec, 0.8, kf);
		nperturb *= 1.0 - 0.6 * kf;
		alb *= 1.0 - 0.40 * pud;
		rough = mix(rough, 0.02, pud);
		spec = mix(spec, 1.0, pud);
		nperturb *= 1.0 - 0.9 * pud;
		if (rain_amt > 0.01 && pud > 0.05) {
			// rain rings on the standing water
			vec2 rp = p * 3.2;
			vec2 rid = floor(rp);
			vec2 rf = fract(rp) - 0.5;
			float ph = fract(TIME * 0.9 + hash21(rid));
			float rr = length(rf - (vec2(hash21(rid + 3.0), hash21(rid + 7.0)) - 0.5) * 0.5);
			float ring = smoothstep(0.04, 0.0, abs(rr - ph * 0.45)) * (1.0 - ph);
			nperturb += vec3(rf.x, 0.0, rf.y) * ring * 0.8 * pud * rain_amt;
		}
		if (kind > 2.5 && kind < 3.5) { alb *= 1.0 - 0.25 * wet_level; }
	}
	if (arcade > 0.5) {
		// Arcade style: clean bluish tarmac with crisp white lines (taken from the photoreal pass) and a soft darker
		// racing line, saturated red/white kerbs, bright orange gravel, red/white striped run-off. No texture detail.
		nperturb = vec3(0.0);
		rough = 0.85;
		spec = 0.05;
		if (kind < 0.5) {
			float line_m = smoothstep(0.28, 0.46, dot(alb, lumw));
			float dlr = lat - UV2.x;
			float rub_a = exp(-dlr * dlr / 0.8) * UV2.y;
			vec3 tar = mix(vec3(0.47, 0.43, 0.51), vec3(0.40, 0.37, 0.45), clamp(rub_a, 0.0, 1.0) * 0.8);
			tar *= 0.94 + 0.10 * vnoise(p * 5.0) + 0.04 * vnoise(p * 17.0);   // soft dusty grain
			alb = mix(tar, vec3(1.0), line_m);
		} else if (kind < 1.5) {
			alb = vec3(0.86, 0.84, 0.86);
		} else if (kind < 2.5) {
			float blk = fract(s * 0.5 / 1.0);   // chunky blocks about 2 m long: red, white, red, orange
			vec3 kc = (base.g < 0.3) ? ((blk < 0.75) ? vec3(0.90, 0.12, 0.10) : vec3(0.96, 0.42, 0.10)) : vec3(0.97, 0.95, 0.94);
			alb = kc;
		} else if (kind < 3.5) {
			alb = vec3(0.70, 0.42, 0.32) * (0.94 + 0.06 * vnoise(p * 0.8));   // gravel is kept quiet: dusty terracotta
		} else {
			alb = vec3(0.78, 0.30, 0.22) * (0.96 + 0.04 * step(0.5, fract(s * 0.25)));   // terracotta run-off strip
		}
	}
	vec3 wn2 = normalize(wn + nperturb);
	NORMAL = normalize((VIEW_MATRIX * vec4(wn2, 0.0)).xyz);
	ALBEDO = alb;
	ROUGHNESS = clamp(rough, 0.05, 1.0);
	SPECULAR = spec;
}
"""

const GRASS_SHADER := """
shader_type spatial;

uniform float grass_has = 0.0;
uniform float grass_lum = 0.3;
uniform float wet_level = 0.0;       // weather: wet grass is darker and shinier
uniform float arcade = 0.0;          // 0 = photoreal (unchanged), 1 = arcade style (two flat bright greens)
uniform vec3 grass_col = vec3(0.38, 0.34, 0.15);   // venue look: colour the "dry" weight blends toward (default straw)
uniform float dry = 0.0;             // 0..1 venue look: straw-coloured, sun-dried grass (open airfield circuits)
uniform sampler2D grass_diff : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_nor : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_rough : filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 wpos;
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

float hash21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x), mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

vec4 tex_nt(sampler2D t, vec2 p, float tile, float dist) {
	vec2 uv = p / tile;
	vec4 a = texture(t, uv);
	vec4 b = texture(t, vec2(uv.x * 0.8 + uv.y * 0.6, -uv.x * 0.6 + uv.y * 0.8) * 0.43 + vec2(0.37, 0.61));
	float m = smoothstep(0.30, 0.70, vnoise(p * 0.11));
	vec4 nearc = mix(a, b, m);
	vec4 farc = texture(t, uv * 0.13 + vec2(0.21, 0.47));
	return mix(nearc, farc, smoothstep(14.0, 70.0, dist));
}

void fragment() {
	vec2 p = wpos.xz;
	float dist = length(VERTEX);
	// Mown stripes (two greens, 12 m wide, diagonal), then real grass detail on top.
	float band = step(0.5, fract((wpos.x + wpos.z * 0.35) / 12.0));
	vec3 c = mix(vec3(0.085, 0.190, 0.050), vec3(0.100, 0.215, 0.058), band);
	c = mix(vec3(dot(c, vec3(0.299, 0.587, 0.114))), c, 0.72) * vec3(0.92, 0.88, 0.80);   // real run-off is muted dark olive, not lawn green
	// M1a: patchy, slightly dry English grass: large soft patches of yellow-olive and darker lush clumps
	float pa = vnoise(p * 0.09 + vec2(5.0, 1.0)) * 0.6 + vnoise(p * 0.45) * 0.4;
	c = mix(c, vec3(0.20, 0.205, 0.075), smoothstep(0.52, 0.78, pa) * 0.55);
	c *= 0.85 + 0.3 * vnoise(p * 0.22 + vec2(11.0, 3.0));
	c = mix(c, grass_col * (0.8 + 0.4 * vnoise(p * 0.3)), dry * 0.9);
	float detail = 1.0;
	float rough = 1.0;
	vec3 nm = vec3(0.0, 0.0, 1.0);
	if (grass_has > 0.5) {
		float l = dot(tex_nt(grass_diff, p, 2.0, dist).rgb, vec3(0.299, 0.587, 0.114));
		detail = clamp(l / grass_lum, 0.55, 1.6);
		detail = mix(detail, 1.0, smoothstep(60.0, 250.0, dist));
		nm = tex_nt(grass_nor, p, 2.0, dist).xyz * 2.0 - 1.0;
		rough = clamp(tex_nt(grass_rough, p, 2.0, dist).r, 0.6, 1.0);
	} else {
		float fine = hash21(floor(p * 1.5));
		detail = 0.94 + 0.06 * fine;
	}
	ALBEDO = c * mix(1.0, detail, 0.85) * (1.0 - 0.06 * wet_level);
	ROUGHNESS = mix(rough, rough * 0.72, wet_level);
	SPECULAR = 0.0;
	float nfade = 1.0 - smoothstep(10.0, 60.0, dist);
	vec3 wn = normalize(vec3(nm.x * 0.7 * nfade, 1.0, -nm.y * 0.7 * nfade));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	if (arcade > 0.5) {
		float band_a = step(0.5, fract((wpos.x + wpos.z * 0.35) / 6.0));
		ALBEDO = mix(vec3(0.20, 0.58, 0.09), vec3(0.28, 0.69, 0.13), band_a);
		ROUGHNESS = 1.0;
		NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	}
}
"""

## Sky from an equirectangular HDRI. u = atan(x, z) / TAU + 0.5 and v = acos(y) / PI; sky_material() finds the sun
## with the inverse of this same mapping, so the directional light and the sun in the picture agree.
const SKY_SHADER := """
shader_type sky;
uniform sampler2D hdri : filter_linear, repeat_enable;
uniform float exposure = 1.0;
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
	for (int i = 0; i < 5; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}
void sky() {
	vec3 d = EYEDIR;
	float u = atan(d.x, d.z) / TAU + 0.5;
	float v = acos(clamp(d.y, -1.0, 1.0)) / PI;
	vec3 col = min(texture(hdri, vec2(u, v)).rgb, vec3(24.0)) * exposure;
	col *= 1.0;
	if (d.y < 0.0) {
		col = mix(col, vec3(0.62, 0.70, 0.78), smoothstep(0.0, -0.05, d.y));
	}
	COLOR = col;
}
"""


# ---------------------------------------------------------------- texture loading
## {tex: ImageTexture, lum: average luma 0..1} or {} when the file is missing or unreadable.
static func load_tex(file: String) -> Dictionary:
	var path := TEX_DIR + file
	if not FileAccess.file_exists(path):
		return {}
	var img := _load_image_sniffed(path)
	if img == null or img.is_empty():
		return {}
	var lum := _average_luma(img)
	img.generate_mipmaps()
	return {"tex": ImageTexture.create_from_image(img), "lum": lum}


## Some of the downloaded maps are PNG data saved with a .jpg extension, which Godot's extension-based
## loader rejects as corrupt. Decode by magic bytes instead so either works.
static func _load_image_sniffed(path: String) -> Image:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() < 4:
		return null
	var img := Image.new()
	var err := ERR_FILE_UNRECOGNIZED
	if bytes[0] == 0x89 and bytes[1] == 0x50 and bytes[2] == 0x4E and bytes[3] == 0x47:
		err = img.load_png_from_buffer(bytes)
	elif bytes[0] == 0xFF and bytes[1] == 0xD8:
		err = img.load_jpg_from_buffer(bytes)
	else:
		return Image.load_from_file(path)
	return img if err == OK else null


static func _average_luma(img: Image) -> float:
	var small := img.duplicate() as Image
	if small.is_compressed():
		return 0.5
	small.resize(8, 8, Image.INTERPOLATE_BILINEAR)
	var sum := 0.0
	for y in 8:
		for x in 8:
			var c := small.get_pixel(x, y)
			sum += c.r * 0.299 + c.g * 0.587 + c.b * 0.114
	return maxf(sum / 64.0, 0.02)


## Loads <prefix>_diff/_nor/_rough.jpg into the material. Returns false (and leaves the flag at 0) when the
## diffuse or normal map is missing, so the shader uses its procedural fallback for that surface.
static func _bind(mat: ShaderMaterial, prefix: String) -> bool:
	var d := load_tex(prefix + "_diff.jpg")
	var n := load_tex(prefix + "_nor.jpg")
	if d.is_empty() or n.is_empty():
		return false
	mat.set_shader_parameter(prefix + "_diff", d["tex"])
	mat.set_shader_parameter(prefix + "_lum", d["lum"])
	mat.set_shader_parameter(prefix + "_nor", n["tex"])
	var r := load_tex(prefix + "_rough.jpg")
	if not r.is_empty():
		mat.set_shader_parameter(prefix + "_rough", r["tex"])
	mat.set_shader_parameter(prefix + "_has", 1.0)
	return true


## Installs the surface and grass shaders and binds whatever textures exist.
static func setup_materials(surface_mat: ShaderMaterial, grass_mat: ShaderMaterial) -> void:
	var sh := Shader.new()
	sh.code = SURFACE_SHADER
	surface_mat.shader = sh
	var gh := Shader.new()
	gh.code = GRASS_SHADER
	grass_mat.shader = gh
	var ok := []
	for prefix in ["tarmac", "gravel", "kerb"]:
		if _bind(surface_mat, prefix):
			ok.append(prefix)
	if _bind(grass_mat, "grass"):
		ok.append("grass")
	print("TrackLook textures: ", ok)


## {material, sun_dir} for the HDRI sky, or {} when assets/textures/sky.hdr is missing.
## sun_dir is the unit vector from the scene towards the sun (the brightest part of the upper half of the image).
static func sky_material() -> Dictionary:
	var path := TEX_DIR + "sky.hdr"
	if not FileAccess.file_exists(path):
		return {}
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		return {}
	var w := img.get_width()
	var h := img.get_height()
	var best := -1.0
	var bx := 0
	var by := 0
	for y in range(0, int(h * 0.5), 4):
		for x in range(0, w, 4):
			var c := img.get_pixel(x, y)
			var l := c.r + c.g + c.b
			if l > best:
				best = l
				bx = x
				by = y
	var bx0 := bx
	var by0 := by
	for y in range(maxi(by0 - 6, 0), mini(by0 + 7, h)):
		for x in range(bx0 - 6, bx0 + 7):
			var xx := posmod(x, w)
			var c2 := img.get_pixel(xx, y)
			var l2 := c2.r + c2.g + c2.b
			if l2 > best:
				best = l2
				bx = xx
				by = y
	var lon := ((float(bx) + 0.5) / float(w) - 0.5) * TAU
	var theta := (float(by) + 0.5) / float(h) * PI
	var sun := Vector3(sin(lon) * sin(theta), cos(theta), cos(lon) * sin(theta))
	var tex := ImageTexture.create_from_image(img)
	var shader := Shader.new()
	shader.code = SKY_SHADER
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter("hdri", tex)
	print("TrackLook sky: sun elevation %.1f deg" % rad_to_deg(asin(clampf(sun.y, -1.0, 1.0))))
	return {"material": m, "sun_dir": sun}


# ---------------------------------------------------------------- track surface meshes
## Builds tarmac, kerbs, gravel and run-off as ribbons along the lap, resampled every STEP metres, and adds them
## to `parent`. Heights come from track.elevation. Gameplay geometry is unchanged (same width and wall offset).
static func build_surfaces(parent: Node3D, track: TrackData, mat: ShaderMaterial, wall_offset: float) -> void:
	var half := track.width * 0.5
	mat.set_shader_parameter("half_width", half)
	var S := _resample(track, half)
	var halfs: PackedFloat32Array = S["h"]   # half the tarmac width at each sample (the track widens and narrows)
	var n: int = S["n"]
	var ks: PackedFloat32Array = S["k"]
	# Raised apex kerbs go on the INSIDE of tight corners (curvature k > 0 means the + side is the inside).
	var raw_p := PackedFloat32Array()
	var raw_n := PackedFloat32Array()
	raw_p.resize(n)
	raw_n.resize(n)
	for i in n:
		raw_p[i] = 1.0 if ks[i] > APEX_CURVATURE else 0.0
		raw_n[i] = 1.0 if ks[i] < -APEX_CURVATURE else 0.0
	var raise_p := _shoulder(raw_p)
	var raise_n := _shoulder(raw_n)

	# Tarmac
	var tarmac_pts := func(i: int) -> Array: return [Vector2(-halfs[i], 0.0), Vector2(halfs[i], 0.0)]
	var tarmac_col := func(_i: int, _k: int) -> Color: return C_TARMAC
	parent.add_child(_ribbon(S, tarmac_pts, tarmac_col, mat))

	var ds: float = S["ds"]
	for side_i in 2:
		var sd := 1.0 if side_i == 0 else -1.0
		var raise: PackedFloat32Array = raise_p if side_i == 0 else raise_n
		var outside: PackedFloat32Array = raise_n if side_i == 0 else raise_p
		# Kerb
		var kerb_pts := func(i: int) -> Array:
			var hs := lerpf(KERB_FLAT_SCALE, 1.0, raise[i])
			var out: Array = []
			for q in KERB_PROFILE:
				var v: Vector2 = q
				out.append(Vector2(sd * (halfs[i] + v.x), v.y * hs))
			return out
		var kerb_col := func(i: int, _k: int) -> Color:
			if raise[i] > 0.35:
				return C_KERB_RED if int(floorf(float(i) * ds / KERB_BLOCK)) % 2 == 0 else C_KERB_WHITE
			return C_KERB_FLAT
		parent.add_child(_ribbon(S, kerb_pts, kerb_col, mat))
		# Gravel from the kerb to the tyre wall
		var gravel_on := track.outer_surface != "grass"   # grass run-off: the ground mesh already is grass
		var gravel_pts := func(i: int) -> Array:
			return [Vector2(sd * (halfs[i] + KERB_WIDTH), 0.004), Vector2(sd * (halfs[i] + wall_offset), 0.004)]
		var gravel_col := func(_i: int, _k: int) -> Color: return C_GRAVEL
		if gravel_on:
			parent.add_child(_ribbon(S, gravel_pts, gravel_col, mat))
		# Painted run-off beyond the kerb on the outside of corners (width follows the corner, 0 elsewhere)
		var runoff_pts := func(i: int) -> Array:
			var a := halfs[i] + KERB_WIDTH
			var b := a + minf(RUNOFF_WIDTH, wall_offset - KERB_WIDTH - 0.1) * outside[i]
			return [Vector2(sd * a, 0.007), Vector2(sd * b, 0.007)]
		var runoff_col := func(_i: int, _k: int) -> Color: return C_RUNOFF
		parent.add_child(_ribbon(S, runoff_pts, runoff_col, mat))


## Closed-loop resampling of the centreline every `step` metres with tangent, elevation, smoothed signed curvature
## and an estimate of the racing line (lateral offset and rubber intensity) used by the tarmac shader.
static func _resample(track: TrackData, _half: float) -> Dictionary:
	var np := track.points.size()
	var n := maxi(int(round(track.length / STEP)), 8)
	var ds := track.length / float(n)
	var ps := PackedVector2Array()
	var ys := PackedFloat32Array()
	var ts := PackedVector2Array()
	var ks := PackedFloat32Array()
	var hs := PackedFloat32Array()
	ps.resize(n)
	ys.resize(n)
	ts.resize(n)
	ks.resize(n)
	hs.resize(n)
	var seg := 0
	for i in n:
		var s := ds * float(i)
		while seg < np - 1 and track.cum[seg] + track.seg_len[seg] < s:
			seg += 1
		var f := clampf((s - track.cum[seg]) / maxf(track.seg_len[seg], 0.0001), 0.0, 1.0)
		var j := (seg + 1) % np
		ps[i] = track.points[seg].lerp(track.points[j], f)
		ys[i] = lerpf(track.elevation[seg], track.elevation[j], f)
		hs[i] = track.half_at_s(s)
	for i in n:
		ts[i] = (ps[(i + 1) % n] - ps[(i - 1 + n) % n]).normalized()
	for i in n:
		var h0 := ts[(i - 2 + n) % n].angle()
		var h1 := ts[(i + 2) % n].angle()
		ks[i] = angle_difference(h0, h1) / (4.0 * ds)
	ks = _blur(ks, 4)
	var wide := _blur(ks, 10)
	var lin := PackedFloat32Array()
	var lw := PackedFloat32Array()
	lin.resize(n)
	lw.resize(n)
	for i in n:
		var u := clampf(wide[i] / 0.06, -1.0, 1.0)
		lin[i] = u * maxf(hs[i] - 0.9, 0.0)
		lw[i] = 0.55 + 0.45 * absf(u)
	return {"n": n, "ds": ds, "p": ps, "t": ts, "y": ys, "k": ks, "lin": lin, "lw": lw, "h": hs}


static func _blur(a: PackedFloat32Array, r: int) -> PackedFloat32Array:
	var n := a.size()
	var out := PackedFloat32Array()
	out.resize(n)
	var w := float(2 * r + 1)
	for i in n:
		var sum := 0.0
		for k in range(-r, r + 1):
			sum += a[posmod(i + k, n)]
		out[i] = sum / w
	return out


## Turns a 0/1 flag into a ramp that extends a few metres past each end of the flagged stretch.
static func _shoulder(a: PackedFloat32Array) -> PackedFloat32Array:
	var b := _blur(a, 5)
	for i in b.size():
		b[i] = clampf(b[i] * 2.2, 0.0, 1.0)
	return b


## One ribbon: for every sample i, pt_fn(i) -> Array of Vector2(lateral offset m, height m) across the section;
## col_fn(i, k) -> Color of the quad between section points k and k+1. UV = (lateral, distance along the lap),
## UV2 = (racing-line offset, rubber intensity), tangent = along the lap (all used by SURFACE_SHADER).
static func _ribbon(S: Dictionary, pt_fn: Callable, col_fn: Callable, mat: ShaderMaterial) -> MeshInstance3D:
	var n: int = S["n"]
	var ds: float = S["ds"]
	var ps: PackedVector2Array = S["p"]
	var ts: PackedVector2Array = S["t"]
	var ys: PackedFloat32Array = S["y"]
	var lin: PackedFloat32Array = S["lin"]
	var lw: PackedFloat32Array = S["lw"]
	var hh: PackedFloat32Array = S["h"]
	var profs: Array = []
	var rows: Array = []
	for i in n:
		var nr: Vector2 = ts[i].rotated(PI * 0.5)
		var prof: Array = pt_fn.call(i)
		var row := PackedVector3Array()
		for q in prof:
			var v: Vector2 = q
			row.append(Vector3(ps[i].x + nr.x * v.x, ys[i] + v.y, ps[i].y + nr.y * v.x))
		profs.append(prof)
		rows.append(row)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
	for i in n:
		var j := (i + 1) % n
		var ra: PackedVector3Array = rows[i]
		var rb: PackedVector3Array = rows[j]
		var pa: Array = profs[i]
		var pb: Array = profs[j]
		var tan_i := Vector3(ts[i].x, 0.0, ts[i].y)
		var tan_j := Vector3(ts[j].x, 0.0, ts[j].y)
		var s0 := ds * float(i)
		var s1 := ds * float(i + 1)
		for k in ra.size() - 1:
			var a0 := ra[k]
			var a1 := ra[k + 1]
			var b0 := rb[k]
			var b1 := rb[k + 1]
			var nrm := (b0 - a0).cross(a1 - a0)
			if nrm.length_squared() < 1e-10:
				continue   # collapsed quad (width 0 here)
			nrm = nrm.normalized()
			if nrm.y < 0.0:
				nrm = -nrm
			var col: Color = col_fn.call(i, k)
			var qa0: Vector2 = pa[k]
			var qa1: Vector2 = pa[k + 1]
			var qb0: Vector2 = pb[k]
			var qb1: Vector2 = pb[k + 1]
			_vtx(st, a0, nrm, tan_i, col, qa0.x, s0, lin[i], lw[i], hh[i])
			_vtx(st, a1, nrm, tan_i, col, qa1.x, s0, lin[i], lw[i], hh[i])
			_vtx(st, b0, nrm, tan_j, col, qb0.x, s1, lin[j], lw[j], hh[j])
			_vtx(st, a1, nrm, tan_i, col, qa1.x, s0, lin[i], lw[i], hh[i])
			_vtx(st, b1, nrm, tan_j, col, qb1.x, s1, lin[j], lw[j], hh[j])
			_vtx(st, b0, nrm, tan_j, col, qb0.x, s1, lin[j], lw[j], hh[j])
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func _vtx(st: SurfaceTool, pos: Vector3, nrm: Vector3, tan3: Vector3, col: Color, lat: float, s: float, lin: float, lw: float, half_w: float) -> void:
	st.set_custom(0, Color(half_w, 0.0, 0.0, 0.0))
	st.set_color(col)
	st.set_normal(nrm)
	st.set_tangent(Plane(tan3, 1.0))
	st.set_uv(Vector2(lat, s))
	st.set_uv2(Vector2(lin, lw))
	st.add_vertex(pos)


# ---------------------------------------------------------------- scenery helpers
## Ground height (m) at a 2D point: the elevation of the nearest centreline point.
static func ground_y(track: TrackData, p: Vector2) -> float:
	var q := track.query(p)
	var s: float = q["s"]
	var np := track.points.size()
	var seg := 0
	while seg < np - 1 and track.cum[seg] + track.seg_len[seg] < s:
		seg += 1
	var f := clampf((s - track.cum[seg]) / maxf(track.seg_len[seg], 0.0001), 0.0, 1.0)
	return lerpf(track.elevation[seg], track.elevation[(seg + 1) % np], f)


## Tree positions in rows parallel to the track (hedgerow style, with gaps), 2D metres. Deterministic per seed.
## Spots closer than 40 m to any part of the circuit are dropped (the double spiral folds back on itself).
static func tree_line_points(track: TrackData, seed_value: int) -> PackedVector2Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var out := PackedVector2Array()
	var rows := [[46.0, 6.5], [-54.0, 7.0], [70.0, 8.0], [-86.0, 8.0]]
	for row in rows:
		var off: float = row[0]
		var gap: float = row[1]
		var s := rng.randf() * gap
		while s < track.length:
			s += gap * rng.randf_range(0.6, 1.2)
			if rng.randf() < 0.05:
				s += rng.randf_range(30.0, 90.0)   # a gap in the hedge
				continue
			var p := track.point_at(s)
			var t := (track.point_at(s + 0.5) - track.point_at(s - 0.5)).normalized()
			var nr := t.rotated(PI * 0.5)
			var tp := p + nr * (off + rng.randf_range(-3.0, 3.0)) + t * rng.randf_range(-2.0, 2.0)
			if absf(track.query(tp)["lateral"]) < 40.0:
				continue
			out.append(tp)
	return out
