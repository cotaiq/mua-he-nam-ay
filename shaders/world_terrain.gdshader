shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, depth_draw_opaque;
// Outer World terrain (WorldStreamer cell meshes). Each cell mesh carries
// baked heights on its vertices and CPU-computed normals (unlike
// realism_mountain.gdshader, there is no height_tex to sample). The surface
// blends 11 CC0 layers (res://assets/world/terrain_{albedo,normal,orm}.res)
// by the cell's two 8-channel baked masks, with a height-aware blend so rock
// pokes through grass gaps, triplanar projection on steep rock/cliff faces,
// macro colour variation plus an anti-tiling second sample, and wet-sand
// darkening near the shoreline. Colour grading matches realism_mountain.gdshader
// (fresh greens, warm tan/grey rock) so the seam with the core mountain zone
// doesn't shift in tone.
//
// Relief pass (2026-09-28): every ground layer now brings its own normal
// map (sand ripples, gravel, mud, road grain, not just grass/dirt/rock), the
// blended layers' ORM height drives a cavity term (crevices and gaps between
// stones darken, tops catch the light), and a large-scale normal from the
// noise gradient adds metre-scale undulation so flat ground reads as 3D
// instead of a painted plane. Cliffs get faint horizontal strata.

// Task 5 animates this to drive the shoreline foam swash; Task 3 only wires
// a subtle static-ish use of it here (see wet_swash below).
global uniform float swash_phase;

// ---- per-cell uniforms (set by WorldStreamer / Task 2)
uniform sampler2D mask_a : filter_linear, repeat_disable; // r grass, g dirt, b rock, a sand
uniform sampler2D mask_b : filter_linear, repeat_disable; // r wetness, g paddy mud, b asphalt, a dirt road
uniform sampler2D shore_tex : filter_linear, repeat_disable; // r: metres to waterline / 255, 0 at/below sea level
uniform vec2 cell_origin = vec2(0.0, 0.0);
uniform float cell_size = 256.0;

// ---- global terrain texture arrays (Task 3)
uniform sampler2DArray terrain_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray terrain_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray terrain_orm : filter_linear_mipmap_anisotropic, repeat_enable; // r AO, g rough, b height
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

// layer indices in terrain_{albedo,normal,orm} -- see task-3-brief.md
const int L_GRASS = 0;
const int L_DIRT = 1;
const int L_ROCK = 2;
const int L_SAND_DRY = 3;
const int L_SAND_WET = 4;
const int L_PADDY_MUD = 5;
const int L_ASPHALT = 6;
const int L_DIRT_ROAD = 7;
const int L_FOREST_FLOOR = 8;
const int L_CLIFF_ROCK_2 = 9;
const int L_GRAVEL = 10;

// colour grade -- kept identical to realism_mountain.gdshader so the seam
// between the core mountain zone and the world terrain doesn't shift tone
uniform vec3 grass_color : source_color = vec3(0.3, 0.46, 0.15);
uniform vec3 grass_dry : source_color = vec3(0.55, 0.56, 0.26);
uniform vec3 dirt_color : source_color = vec3(0.52, 0.41, 0.28);
uniform vec3 litter_color : source_color = vec3(0.34, 0.3, 0.2);
uniform vec3 rock_tan : source_color = vec3(0.62, 0.53, 0.41);
uniform vec3 rock_grey : source_color = vec3(0.5, 0.49, 0.46);
uniform vec3 trail_color : source_color = vec3(0.6, 0.49, 0.34);
uniform vec3 sand_dry_color : source_color = vec3(0.8, 0.74, 0.6); // clean beach sand (brighter blew out to white at noon)
uniform vec3 sand_wet_color : source_color = vec3(0.6, 0.56, 0.46);
uniform vec3 mud_color : source_color = vec3(0.44, 0.37, 0.24);
uniform vec3 asphalt_color : source_color = vec3(0.16, 0.16, 0.17);
uniform vec3 gravel_color : source_color = vec3(0.47, 0.45, 0.42);
uniform float luma_grass = 0.31;
uniform float luma_dirt = 0.46;
uniform float luma_rock = 0.45;
uniform float luma_sand = 0.72;
uniform float luma_mud = 0.34;
uniform float luma_asphalt = 0.18;
uniform float luma_gravel = 0.42;
uniform float cavity_strength = 0.55; // how much the layer heights darken the gaps
uniform float relief_strength = 0.35; // metre-scale undulation from the noise gradient

varying vec3 v_world;
varying vec2 v_guv;
varying vec3 v_world_normal;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world = wp;
	v_guv = UV; // baked by Task 2: (x-cell_origin.x)/cell_size, (z-cell_origin.z)/cell_size
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec3 tint_layer(vec3 tex, vec3 base, float tint, float luma) {
	float l = dot(tex, vec3(0.2126, 0.7152, 0.0722));
	// clamp the luminance ratio: an unclamped ratio lets a bright source
	// texture (e.g. the pale rock/marble album layer) blow the tinted
	// result out past `base`, which is what read as pale grey/marble rock
	// instead of tan even at a high tint weight.
	float ratio = clamp(l / max(luma, 0.02), 0.0, 1.35);
	return mix(tex, base * ratio, tint);
}

vec3 unpack_n(vec3 p, float strength) {
	vec2 xy = (p.rg * 2.0 - 1.0) * strength;
	return vec3(xy, sqrt(max(0.0, 1.0 - dot(xy, xy))));
}

vec2 rotate37(vec2 uv) {
	const float a = 0.6458; // 37 degrees, in radians
	float s = sin(a);
	float c = cos(a);
	return mat2(vec2(c, s), vec2(-s, c)) * uv;
}

void fragment() {
	vec3 n = normalize(v_world_normal);
	vec3 p = v_world;
	vec2 guv = clamp(v_guv, 0.0, 1.0);

	vec4 mk_a = texture(mask_a, guv);
	vec4 mk_b = texture(mask_b, guv);
	float shore_m = texture(shore_tex, guv).r * 255.0;

	float n1 = texture(noise_tex, p.xz * 0.043).r;
	float n2 = texture(noise_tex, p.xz * 0.17 + 0.3).g;
	float n3 = texture(noise_tex, p.xz * 0.009).b;

	// distance-blended anti-tiling detail: a second, rotated + scaled sample
	// mixed in more heavily far from the camera, where the base tiling
	// period becomes visible
	float cam_dist = length(CAMERA_POSITION_WORLD - p);
	float detail_mix = smoothstep(20.0, 140.0, cam_dist) * 0.5;

	// ---- top-projected ground layers
	vec2 uv_grass = p.xz / 2.2;
	vec2 uv_grass2 = rotate37(p.xz * 0.37) + 0.5;
	vec2 uv_dirt = p.xz / 3.5;
	vec2 uv_forest = p.xz / 2.6;
	vec2 uv_sand = p.xz / 3.0;
	vec2 uv_mud = p.xz / 2.4;
	vec2 uv_road = p.xz / 4.0;
	vec2 uv_gravel = p.xz / 1.6;

	vec4 a_grass = texture(terrain_albedo, vec3(uv_grass, float(L_GRASS)));
	vec4 a_grass2 = texture(terrain_albedo, vec3(uv_grass2, float(L_GRASS)));
	vec3 grass_tex = mix(a_grass.rgb, a_grass2.rgb, detail_mix);
	vec4 p_grass = texture(terrain_orm, vec3(uv_grass, float(L_GRASS)));

	vec4 a_dirt = texture(terrain_albedo, vec3(uv_dirt, float(L_DIRT)));
	vec4 p_dirt = texture(terrain_orm, vec3(uv_dirt, float(L_DIRT)));
	vec4 a_forest = texture(terrain_albedo, vec3(uv_forest, float(L_FOREST_FLOOR)));
	vec4 p_forest = texture(terrain_orm, vec3(uv_forest, float(L_FOREST_FLOOR)));
	// forest-floor litter patches break up plain dirt near noise clusters
	float forest_mix = smoothstep(0.4, 0.75, n1) * smoothstep(0.3, 0.7, n2);
	vec3 dirt_tex = mix(a_dirt.rgb, a_forest.rgb, forest_mix);
	vec4 p_dirt_mix = mix(p_dirt, p_forest, forest_mix);

	vec4 a_sand_dry = texture(terrain_albedo, vec3(uv_sand, float(L_SAND_DRY)));
	vec4 p_sand_dry = texture(terrain_orm, vec3(uv_sand, float(L_SAND_DRY)));
	vec4 a_sand_wet = texture(terrain_albedo, vec3(uv_sand, float(L_SAND_WET)));
	vec4 p_sand_wet = texture(terrain_orm, vec3(uv_sand, float(L_SAND_WET)));

	vec4 a_mud = texture(terrain_albedo, vec3(uv_mud, float(L_PADDY_MUD)));
	vec4 p_mud = texture(terrain_orm, vec3(uv_mud, float(L_PADDY_MUD)));
	vec4 a_asphalt = texture(terrain_albedo, vec3(uv_road, float(L_ASPHALT)));
	vec4 p_asphalt = texture(terrain_orm, vec3(uv_road, float(L_ASPHALT)));
	vec4 a_dirtroad = texture(terrain_albedo, vec3(uv_road, float(L_DIRT_ROAD)));
	vec4 p_dirtroad = texture(terrain_orm, vec3(uv_road, float(L_DIRT_ROAD)));
	vec4 a_gravel = texture(terrain_albedo, vec3(uv_gravel, float(L_GRAVEL)));
	vec4 p_gravel = texture(terrain_orm, vec3(uv_gravel, float(L_GRAVEL)));
	// normals of the flat layers (only fetched where the layer shows; explicit
	// gradients so the branches don't break mip selection at mask edges)
	vec2 dpx = dFdx(p.xz);
	vec2 dpy = dFdy(p.xz);
	vec3 nm_sand = vec3(0.5, 0.5, 1.0);
	if (mk_a.a > 0.02) {
		nm_sand = textureGrad(terrain_normal, vec3(uv_sand, float(L_SAND_DRY)), dpx / 3.0, dpy / 3.0).rgb;
	}
	vec3 nm_mud = vec3(0.5, 0.5, 1.0);
	if (mk_b.g > 0.05) {
		nm_mud = textureGrad(terrain_normal, vec3(uv_mud, float(L_PADDY_MUD)), dpx / 2.4, dpy / 2.4).rgb;
	}
	vec3 nm_road = vec3(0.5, 0.5, 1.0);
	if (mk_b.b > 0.05 || mk_b.a > 0.05) {
		nm_road = mix(textureGrad(terrain_normal, vec3(uv_road, float(L_ASPHALT)), dpx / 4.0, dpy / 4.0).rgb, textureGrad(terrain_normal, vec3(uv_road, float(L_DIRT_ROAD)), dpx / 4.0, dpy / 4.0).rgb, step(mk_b.b, mk_b.a));
	}
	vec3 nm_gravel = texture(terrain_normal, vec3(uv_gravel, float(L_GRAVEL))).rgb;
	vec3 nm_grass = texture(terrain_normal, vec3(uv_grass, float(L_GRASS))).rgb;
	vec3 nm_dirt = texture(terrain_normal, vec3(uv_dirt, float(L_DIRT))).rgb;

	// ---- triplanar rock/cliff (steep faces: normal.y < 0.82), two variants
	// (rock, cliff_rock_2) blended by a big-scale noise pattern for variety
	vec3 w = pow(abs(n), vec3(4.0));
	w /= (w.x + w.y + w.z);
	float rs = 1.0 / 6.0;
	vec4 rx1 = texture(terrain_albedo, vec3(p.zy * rs, float(L_ROCK)));
	vec4 ry1 = texture(terrain_albedo, vec3(p.xz * rs, float(L_ROCK)));
	vec4 rz1 = texture(terrain_albedo, vec3(p.xy * rs, float(L_ROCK)));
	vec4 rx2 = texture(terrain_albedo, vec3(p.zy * rs * 0.7, float(L_CLIFF_ROCK_2)));
	vec4 ry2 = texture(terrain_albedo, vec3(p.xz * rs * 0.7, float(L_CLIFF_ROCK_2)));
	vec4 rz2 = texture(terrain_albedo, vec3(p.xy * rs * 0.7, float(L_CLIFF_ROCK_2)));
	float rock_variant = smoothstep(0.4, 0.6, n3);
	vec3 rock_big = mix(rx1.rgb * w.x + ry1.rgb * w.y + rz1.rgb * w.z,
		rx2.rgb * w.x + ry2.rgb * w.y + rz2.rgb * w.z, rock_variant);

	vec4 prx1 = texture(terrain_orm, vec3(p.zy * rs, float(L_ROCK)));
	vec4 pry1 = texture(terrain_orm, vec3(p.xz * rs, float(L_ROCK)));
	vec4 prz1 = texture(terrain_orm, vec3(p.xy * rs, float(L_ROCK)));
	vec4 prx2 = texture(terrain_orm, vec3(p.zy * rs * 0.7, float(L_CLIFF_ROCK_2)));
	vec4 pry2 = texture(terrain_orm, vec3(p.xz * rs * 0.7, float(L_CLIFF_ROCK_2)));
	vec4 prz2 = texture(terrain_orm, vec3(p.xy * rs * 0.7, float(L_CLIFF_ROCK_2)));
	vec4 rock_p_tri = mix(prx1 * w.x + pry1 * w.y + prz1 * w.z,
		prx2 * w.x + pry2 * w.y + prz2 * w.z, rock_variant);

	vec4 nrx = texture(terrain_normal, vec3(p.zy * rs, float(L_ROCK)));
	vec4 nry = texture(terrain_normal, vec3(p.xz * rs, float(L_ROCK)));
	vec4 nrz = texture(terrain_normal, vec3(p.xy * rs, float(L_ROCK)));

	// gentler, top-projected rock for shallow slopes (below the triplanar threshold)
	vec2 uv_rock_flat = p.xz / 3.2;
	vec4 a_rock_flat = texture(terrain_albedo, vec3(uv_rock_flat, float(L_ROCK)));
	vec4 p_rock_flat = texture(terrain_orm, vec3(uv_rock_flat, float(L_ROCK)));
	float triplanar_t = smoothstep(0.76, 0.82, 1.0 - n.y); // active once n.y < 0.82
	vec3 rock_tex = mix(a_rock_flat.rgb, rock_big, triplanar_t);
	vec4 rock_p = mix(p_rock_flat, rock_p_tri, triplanar_t);

	// ---- weights: mask channels plus height-blend so rock pokes through
	// grass/dirt gaps (compares the ORM height channel between layers)
	float slope = 1.0 - n.y;
	float rock_mask = mk_a.b;
	float rock_h = rock_p.b;
	float grass_h = p_grass.b;
	float rock_w = max(rock_mask, smoothstep(0.34, 0.55, slope));
	rock_w = smoothstep(0.32, 0.62, rock_w + (rock_h - grass_h) * 0.4);

	float grass_mask = mk_a.r;
	float dirt_mask = mk_a.g * (0.75 + n2 * 0.5);
	dirt_mask = smoothstep(0.3, 0.68, dirt_mask + (p_dirt_mix.b - p_grass.b) * 0.3);

	float sand_total = mk_a.a;
	// automatic wetting near the waterline, plus the painted wetness channel
	float wet_mix = clamp(mk_b.r + (1.0 - smoothstep(0.0, 10.0, shore_m)), 0.0, 1.0);
	float sand_dry_w = sand_total * (1.0 - wet_mix);
	float sand_wet_w = sand_total * wet_mix;

	float mud_w = smoothstep(0.15, 0.7, mk_b.g);
	float asphalt_w = smoothstep(0.2, 0.65, mk_b.b);
	float dirtroad_w = smoothstep(0.2, 0.65, mk_b.a);

	// loose scree/gravel: moderate slopes just below the rock threshold,
	// and the shoulders of dirt roads
	float gravel_w = smoothstep(0.18, 0.34, slope) * (1.0 - smoothstep(0.3, 0.55, slope)) * (1.0 - rock_w);
	gravel_w = max(gravel_w * 0.6, dirtroad_w * smoothstep(0.4, 0.9, n1) * 0.35);
	gravel_w *= 1.0 - asphalt_w;

	// ---- colours
	float alt = p.y;
	// the leafy_grass source is mostly brown litter (mean ~ 0.59 0.51 0.35):
	// tint it hard towards living green, with patches of darker lush grass
	// and a little straw only on the dry high ground
	vec3 g_base = mix(grass_color, grass_dry, clamp(smoothstep(35.0, 75.0, alt) * 0.5 + (n3 - 0.5) * 0.35 + slope * 0.2, 0.0, 1.0) * 0.55);
	g_base = mix(g_base, grass_color * vec3(0.72, 0.85, 0.7), smoothstep(0.45, 0.75, n1) * 0.5);
	vec3 col_grass = tint_layer(grass_tex, g_base, 0.86, luma_grass);
	vec3 col_dirt = tint_layer(dirt_tex, mix(dirt_color, litter_color, forest_mix * 0.5), 0.58, luma_dirt);
	vec3 col_sand_dry = tint_layer(a_sand_dry.rgb, sand_dry_color, 0.7, luma_sand);
	vec3 col_sand_wet = tint_layer(a_sand_wet.rgb, sand_wet_color, 0.5, luma_sand);
	vec3 col_mud = tint_layer(a_mud.rgb, mud_color, 0.45, luma_mud);
	vec3 col_asphalt = tint_layer(a_asphalt.rgb, asphalt_color, 0.5, luma_asphalt);
	vec3 col_dirtroad = tint_layer(a_dirtroad.rgb, trail_color, 0.55, luma_dirt);
	vec3 col_gravel = tint_layer(a_gravel.rgb, gravel_color, 0.55, luma_gravel);
	// Task 3's world rock albedo (marble_cliff_05 / Rock062) reads notably
	// paler than the core mountain's rock texture, so bias further toward
	// rock_tan (grey only at the highest n3/altitude) and tint harder than
	// realism_mountain.gdshader's 0.7 to keep the pale source from showing
	// through (deferred from Task 3's fix round).
	vec3 rock_base = mix(rock_tan, rock_grey, smoothstep(0.6, 0.95, n3 + alt * 0.003));
	vec3 col_rock = tint_layer(rock_tex, rock_base, 0.85, luma_rock);

	// subtle shoreline swash: a soft band just above the waterline
	// pulses in brightness with the (Task 5 animated) global swash_phase
	float swash_band = smoothstep(0.0, 1.2, shore_m) * (1.0 - smoothstep(1.2, 3.2, shore_m));
	float swash = swash_band * (0.5 + 0.5 * sin(swash_phase - shore_m * 2.0)) * 0.12;
	col_sand_wet += swash;

	vec3 albedo = mix(col_grass, col_dirt, dirt_mask);
	albedo = mix(albedo, col_sand_dry, sand_dry_w);
	albedo = mix(albedo, col_sand_wet, sand_wet_w);
	albedo = mix(albedo, col_mud, mud_w);
	albedo = mix(albedo, col_rock, rock_w);
	albedo = mix(albedo, col_gravel, gravel_w);
	albedo = mix(albedo, col_asphalt, asphalt_w);
	albedo = mix(albedo, col_dirtroad, dirtroad_w);

	// under the water line (the sea, the city river): no grass on the bed but
	// wet sand, with gravel bars on the slopes and patches of silt deeper down
	float bed_w = (1.0 - smoothstep(-0.7, -0.1, p.y)) * (1.0 - asphalt_w) * (1.0 - mud_w); // not the paddies' mud
	if (bed_w > 0.0) {
		float bar = smoothstep(0.62, 0.82, n1 * 0.6 + n2 * 0.45 + slope * 1.8);
		float silt = smoothstep(0.45, 0.75, n3) * (1.0 - smoothstep(-4.0, -1.2, p.y));
		vec3 bed = mix(col_sand_wet * 0.95, col_gravel * 0.85, bar * 0.6);
		bed = mix(bed, col_mud * 0.85, silt * 0.65);
		albedo = mix(albedo, bed, bed_w * (1.0 - rock_w * 0.6));
		sand_wet_w = max(sand_wet_w, bed_w * (1.0 - bar));
		gravel_w = max(gravel_w, bed_w * bar);
		dirt_mask *= 1.0 - bed_w;
	}

	// wetness (painted damp ground, not just sand) darkens whatever is
	// underneath; paddy mud already carries its own wet look (mud_color,
	// tint_layer above), so skip this second darkening pass there or the two
	// stack into a near-black, noisy result.
	albedo *= 1.0 - mk_b.r * (1.0 - sand_total) * (1.0 - mud_w) * 0.25;

	// cavity: the blended layer height (ORM b) darkens the low parts --
	// gaps between pebbles, cracks in rock, the troughs of sand ripples
	float hgt = mix(p_grass.b, p_dirt_mix.b, dirt_mask);
	hgt = mix(hgt, p_sand_dry.b, sand_dry_w);
	hgt = mix(hgt, p_sand_wet.b, sand_wet_w);
	hgt = mix(hgt, p_mud.b, mud_w);
	hgt = mix(hgt, rock_p.b, rock_w);
	hgt = mix(hgt, p_gravel.b, gravel_w);
	hgt = mix(hgt, mix(p_asphalt.b, p_dirtroad.b, step(mk_b.b, mk_b.a)), max(asphalt_w, dirtroad_w));
	float cavity = mix(1.0, smoothstep(0.0, 0.6, hgt) * 0.45 + 0.55, cavity_strength);
	albedo *= cavity;
	// faint horizontal strata on cliff faces
	float strata = sin(p.y * 2.3 + n3 * 6.0) * 0.5 + 0.5;
	albedo *= 1.0 - rock_w * triplanar_t * smoothstep(0.55, 0.95, strata) * 0.12;

	// macro colour variation to avoid a flat, uniformly-tiled look
	float macro = texture(noise_tex, p.xz * 0.011).r * 0.65 + texture(noise_tex, p.xz * 0.061).g * 0.35;
	albedo *= 1.0 + (macro - 0.5) * 0.3;

	// ---- normals: ground layers top-projected (whiteout with vertex normal),
	// rock triplanar
	vec3 nm = mix(nm_grass, nm_dirt, dirt_mask);
	nm = mix(nm, nm_sand, sand_total);
	nm = mix(nm, nm_mud, mud_w);
	nm = mix(nm, nm_gravel, gravel_w);
	nm = mix(nm, nm_road, max(asphalt_w, dirtroad_w));
	vec3 tn_ground = unpack_n(nm, 1.1 + sand_total * 0.4);
	// metre-scale undulation: the gradient of a big noise octave tips the
	// normal (fades out far away, where the mesh's own shape carries it)
	float e = 0.35;
	float h0 = texture(noise_tex, p.xz * 0.07).r;
	float hx = texture(noise_tex, (p.xz + vec2(e, 0.0)) * 0.07).r;
	float hz = texture(noise_tex, (p.xz + vec2(0.0, e)) * 0.07).r;
	vec2 grad = vec2(hx - h0, hz - h0) / e * relief_strength * (1.0 - smoothstep(60.0, 180.0, cam_dist)) * (1.0 - rock_w) * (1.0 - asphalt_w);
	tn_ground.xy -= grad;
	vec3 wn_ground = normalize(vec3(tn_ground.x + n.x, abs(tn_ground.z) * n.y, tn_ground.y + n.z));
	vec3 tnx = unpack_n(nrx.rgb, 1.6);
	vec3 tny = unpack_n(nry.rgb, 0.9);
	vec3 tnz = unpack_n(nrz.rgb, 1.6);
	tnx = vec3(tnx.xy + n.zy, abs(tnx.z) * n.x);
	tny = vec3(tny.xy + n.xz, abs(tny.z) * n.y);
	tnz = vec3(tnz.xy + n.xy, abs(tnz.z) * n.z);
	vec3 wn_rock = normalize(tnx.zyx * w.x + tny.xzy * w.y + tnz.xyz * w.z);
	vec3 wn = normalize(mix(wn_ground, wn_rock, rock_w));

	float rough = mix(mix(p_grass.g, p_dirt_mix.g, dirt_mask), rock_p.g, rock_w);
	// paddy mud carries a shallow skin of standing water, not dry dirt: a
	// low roughness reads as a wet sheen picking up the sky instead of a
	// flat matte (and previously near-black) patch.
	rough = mix(rough, 0.22, mud_w * 0.75);
	// 0.35 read as a near-mirror at grazing angles under the strong daytime
	// sun (a wide flat road catching direct specular glare, clipping to
	// white); worn asphalt is duller than that.
	rough = mix(rough, 0.6, asphalt_w);
	rough = mix(rough, 0.15, sand_wet_w * 0.5);
	float ao = mix(mix(p_grass.r, p_dirt_mix.r, dirt_mask), rock_p.r, rock_w) * mix(1.0, cavity, 0.6);

	ALBEDO = clamp(albedo, 0.0, 1.0);
	ROUGHNESS = clamp(rough * 1.05, 0.05, 1.0);
	SPECULAR = 0.4;
	AO = ao;
	AO_LIGHT_AFFECT = 0.35;
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}
