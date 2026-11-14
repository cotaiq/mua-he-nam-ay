shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, depth_draw_opaque;
// Rugged mountain terrain (RealismMountains.gd). Flat grid chunks are lifted
// in the vertex shader from the baked 1 m heightfield (the same data as the
// HeightMapShape3D colliders and SceneRebuilder._ground_height), so what you
// see is exactly what you stand on. The surface blends grass, forest-floor
// litter, dirt, the worn footpath and triplanar tan/grey rock by slope,
// altitude and the baked masks (R rock, G dirt, B lush, A trail).

uniform sampler2D height_tex : filter_nearest, repeat_disable;
uniform sampler2D normal_tex : filter_linear, repeat_disable;
uniform sampler2D mask_tex : filter_linear, repeat_disable;
uniform sampler2DArray albedo_layers : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray pack_layers : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec2 grid_origin = vec2(-424.0, -441.0);
uniform float grid_n = 833.0;
uniform float skirt_depth = 4.0;
// Cave mouth (game/mountain/Cave.gd): the chunks around the mouth use a copy
// of this shader compiled with CAVE_HOLE, which cuts the terrain where the
// tunnel's entrance passes through the cliff (an elliptic tube along
// cave_dir from cave_span.x to cave_span.y metres past cave_origin; the
// cave's rock lip and tunnel fill the hole).
uniform vec3 cave_origin = vec3(0.0, -1000.0, 0.0);
uniform vec2 cave_dir = vec2(0.0, 1.0);
uniform vec3 cave_hole = vec3(1.0, 1.0, 0.0); // half width, half height, centre height above cave_origin
uniform vec2 cave_span = vec2(0.0, 0.0);
uniform float cave_wobble = 0.06; // the cut's edge wobbles by this fraction (the tunnel wall lies outside it)

uniform int layer_grass = 0;
uniform int layer_dirt = 1;
uniform int layer_rock = 8;
uniform int layer_mud = 10;
uniform int layer_hedge = 13;
uniform int layer_concrete = 6;
uniform float luma_grass = 0.31;
uniform float luma_dirt = 0.46;
uniform float luma_rock = 0.45;
uniform float luma_mud = 0.22;
uniform float luma_hedge = 0.29;
uniform vec3 grass_color : source_color = vec3(0.3, 0.46, 0.15);
uniform vec3 grass_dry : source_color = vec3(0.55, 0.56, 0.26);
uniform vec3 lush_color : source_color = vec3(0.2, 0.4, 0.12);
uniform vec3 litter_color : source_color = vec3(0.34, 0.3, 0.2);
uniform vec3 dirt_color : source_color = vec3(0.52, 0.41, 0.28);
uniform vec3 trail_color : source_color = vec3(0.6, 0.49, 0.34);
uniform vec3 rock_tan : source_color = vec3(0.62, 0.53, 0.41);
uniform vec3 rock_grey : source_color = vec3(0.5, 0.49, 0.46);
// game/world/ValleyForest.gd: forest density (0..1) over the grid, 4 m cells
uniform sampler2D forest_tex : filter_linear, repeat_disable, hint_default_black;
uniform float forest_span = 0.0;
// game/world/ValleyDressing.gd: the wet ground round the plunge pool (x, z, radius, strength)
uniform vec4 wet_spot = vec4(0.0, 0.0, 0.0, 0.0);
uniform vec3 canopy_dark : source_color = vec3(0.07, 0.15, 0.05);
uniform vec3 canopy_light : source_color = vec3(0.2, 0.33, 0.1);

#include "res://shaders/cave_moss.gdshaderinc"

varying vec3 v_world;
varying float v_skirt;

float fetch_h(ivec2 c) {
	c = clamp(c, ivec2(0), ivec2(int(grid_n) - 1));
	return texelFetch(height_tex, c, 0).r;
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	ivec2 c = ivec2(round(wp.xz - grid_origin));
	float h = fetch_h(c);
	if (UV.y > 0.5) {
		h -= skirt_depth; // LOD seam skirts
	}
	VERTEX.y = h;
	float hl = fetch_h(c + ivec2(-1, 0));
	float hr = fetch_h(c + ivec2(1, 0));
	float hd = fetch_h(c + ivec2(0, -1));
	float hu = fetch_h(c + ivec2(0, 1));
	NORMAL = normalize(vec3(hl - hr, 2.0, hd - hu));
	v_world = vec3(wp.x, h, wp.z);
	v_skirt = UV.y;
}

vec3 tint_layer(vec3 tex, vec3 base, float tint, float luma) {
	float l = dot(tex, vec3(0.2126, 0.7152, 0.0722));
	return mix(tex, base * (l / max(luma, 0.02)), tint);
}

vec3 unpack_n(vec4 p, float strength) {
	vec2 xy = (p.rg * 2.0 - 1.0) * strength;
	return vec3(xy, sqrt(max(0.0, 1.0 - dot(xy, xy))));
}

void fragment() {
#ifdef CAVE_HOLE
	vec3 cq = v_world - cave_origin;
	float cs_along = dot(cq.xz, cave_dir);
	// the LOD skirts hanging from the chunk edges would hang across the
	// mouth like a curtain: none around it
	if (v_skirt > 0.01 && cs_along > cave_span.x - 2.0 && cs_along < cave_span.y + 2.0 && abs(dot(cq.xz, vec2(-cave_dir.y, cave_dir.x))) < cave_hole.x * 1.6 + 1.5) {
		discard;
	}
	if (cs_along > cave_span.x && cs_along < cave_span.y) {
		float cl = dot(cq.xz, vec2(-cave_dir.y, cave_dir.x));
		vec2 ce = vec2(cl / cave_hole.x, (cq.y - cave_hole.z) / cave_hole.y);
		float ce_len = length(ce);
		vec2 ce_dir = ce / max(ce_len, 0.0001);
		// (Cave.gd samples the same texel for the tunnel wall: mip 0, no s term)
		float wob = textureLod(noise_tex, ce_dir * 0.23 + vec2(0.61, 0.41), 0.0).r * 2.0 - 1.0;
		// the apron's ground in front of the face stays; the lumps of the cliff's
		// foot above it and everything past the face go (the tunnel floor is there)
		if (ce_len < 1.0 + cave_wobble * wob && (cq.y > 0.06 || cs_along > 0.0)) {
			discard;
		}
		// the chunk is double-sided for the rim seen from inside the mouth;
		// low down, the back of the cut lumps must not show
		if (!FRONT_FACING && cq.y < 0.7) {
			discard;
		}
	}
#endif
	vec2 guv = (v_world.xz - grid_origin + 0.5) / grid_n;
	vec3 n = normalize(texture(normal_tex, guv).rgb * 2.0 - 1.0);
	vec4 mk = texture(mask_tex, guv);
	vec3 p = v_world;
	float n1 = texture(noise_tex, p.xz * 0.043).r;
	float n2 = texture(noise_tex, p.xz * 0.17 + 0.3).g;
	float n3 = texture(noise_tex, p.xz * 0.009).b;

	// ---- top-projected ground layers
	vec2 uv_g = p.xz / 2.2;
	vec2 uv_d = p.xz / 3.5;
	vec4 a_grass = texture(albedo_layers, vec3(uv_g, float(layer_grass)));
	vec4 a_grass2 = texture(albedo_layers, vec3(uv_g * 0.37 + 0.5, float(layer_grass)));
	vec4 a_hedge = texture(albedo_layers, vec3(p.xz / 1.8, float(layer_hedge)));
	vec4 a_dirt = texture(albedo_layers, vec3(uv_d, float(layer_dirt)));
	vec4 a_mud = texture(albedo_layers, vec3(p.xz / 3.0, float(layer_mud)));
	vec4 p_grass = texture(pack_layers, vec3(uv_g, float(layer_grass)));
	vec4 p_dirt = texture(pack_layers, vec3(uv_d, float(layer_dirt)));

	// ---- triplanar rock: big fractured blocks (rock layer at 18 m) under
	// weathered, water-streaked faces (concrete layer, streaks run down the
	// side projections) and a finer grit on top
	vec3 w = pow(abs(n), vec3(4.0));
	w /= (w.x + w.y + w.z);
	float rs = 1.0 / 18.0;
	float cs = 1.0 / 4.5;
	vec4 rx = texture(albedo_layers, vec3(p.zy * rs, float(layer_rock)));
	vec4 ry = texture(albedo_layers, vec3(p.xz * rs, float(layer_rock)));
	vec4 rz = texture(albedo_layers, vec3(p.xy * rs, float(layer_rock)));
	vec4 cx = texture(albedo_layers, vec3(p.zy * cs, float(layer_concrete)));
	vec4 cy = texture(albedo_layers, vec3(p.xz * cs * 1.7, float(layer_mud)));
	vec4 cz = texture(albedo_layers, vec3(p.xy * cs, float(layer_concrete)));
	// joint lines soften in the normals and AO too (a blurrier mip)
	vec4 prx = textureLod(pack_layers, vec3(p.zy * rs, float(layer_rock)), 3.5);
	vec4 pry = textureLod(pack_layers, vec3(p.xz * rs, float(layer_rock)), 3.5);
	vec4 prz = textureLod(pack_layers, vec3(p.xy * rs, float(layer_rock)), 3.5);
	vec4 pcx = texture(pack_layers, vec3(p.zy * cs, float(layer_concrete)));
	vec4 pcz = texture(pack_layers, vec3(p.xy * cs, float(layer_concrete)));
	vec3 rock_big = rx.rgb * w.x + ry.rgb * w.y + rz.rgb * w.z;
	// the layer's thin dark joint lines read as paving at this scale: lift
	// them to the blurred (low mip) tone, keep the broad colour variation
	vec3 rock_soft = textureLod(albedo_layers, vec3(p.zy * rs, float(layer_rock)), 5.0).rgb * w.x
		+ textureLod(albedo_layers, vec3(p.xz * rs, float(layer_rock)), 5.0).rgb * w.y
		+ textureLod(albedo_layers, vec3(p.xy * rs, float(layer_rock)), 5.0).rgb * w.z;
	rock_big = max(rock_big, rock_soft * 0.93);
	vec3 rock_fine = cx.rgb * w.x + cy.rgb * w.y + cz.rgb * w.z;
	vec4 rock_a = vec4(mix(rock_big, rock_fine * vec3(1.02, 0.98, 0.92), 0.55), rx.a * w.x + ry.a * w.y + rz.a * w.z);
	// sedimentary banding along the height, warped by noise
	float band = sin(p.y * 2.1 + n1 * 5.0 + n3 * 3.0);
	rock_a.rgb *= 0.92 + 0.12 * smoothstep(-0.3, 0.8, band);
	vec4 rock_p = prx * w.x + pry * w.y + prz * w.z;
	rock_p.rg = mix(rock_p.rg, (pcx.rg * w.x + pcz.rg * w.z + pry.rg * w.y), 0.4);

	// ---- weights
	float slope = 1.0 - n.y; // 0 flat .. ~0.5 at 60 deg
	float alt = v_world.y;
	float rock_w = max(mk.r, smoothstep(0.34, 0.46, slope + (n1 - 0.5) * 0.08));
	// height-aware edge: rock pokes through where its texture is high
	rock_w = smoothstep(0.35, 0.65, rock_w + (rock_a.a - 0.5) * 0.35);
	float dirt_w = clamp(mk.g * (0.7 + n2 * 0.6), 0.0, 1.0);
	dirt_w = smoothstep(0.35, 0.7, dirt_w + (a_dirt.a - a_grass.a) * 0.3);
	float trail_w = smoothstep(0.25, 0.6, mk.a + (a_dirt.a - 0.5) * 0.25);
	float lush = mk.b;
	// the jungle around Hang Dơi: damp, leaf-littered forest floor
	float jungle = jungle_weight(p);
	lush = max(lush, jungle * jungle_shape.w);

	// grass: fresh green, darker and lusher in hollows, yellower on dry high ground
	vec3 g_base = mix(grass_color, grass_dry, clamp(smoothstep(35.0, 75.0, alt) * 0.6 + (n3 - 0.5) * 0.6 + slope * 0.25, 0.0, 1.0) * 0.8);
	g_base = mix(g_base, lush_color, lush * 0.7);
	vec3 col_grass = tint_layer(mix(a_grass.rgb, a_grass2.rgb, 0.35), g_base, 0.62, luma_grass);
	vec3 col_hedge = tint_layer(a_hedge.rgb, mix(lush_color, litter_color, n2 * 0.6), 0.55, luma_hedge);
	col_grass = mix(col_grass, col_hedge, smoothstep(0.35, 0.8, lush + (n1 - 0.5) * 0.4) * 0.6);
	vec3 col_dirt = tint_layer(mix(a_dirt.rgb, a_mud.rgb, n2 * 0.4), mix(dirt_color, litter_color, lush * 0.5), 0.6, luma_dirt);
	vec3 col_trail = tint_layer(a_dirt.rgb, trail_color, 0.55, luma_dirt);
	vec3 rock_base = mix(rock_tan, rock_grey, smoothstep(0.45, 0.9, n3 + alt * 0.003));
	vec3 col_rock = tint_layer(rock_a.rgb, rock_base, 0.72, luma_rock);
	// joints: thin dark cracks running down the faces, warped by noise
	float side_w = 1.0 - w.y;
	float jn = texture(noise_tex, vec2((p.x + p.z) * 0.021 + n2 * 0.05, p.y * 0.008)).r;
	float joint = 1.0 - smoothstep(0.0, 0.012, abs(jn - 0.5));
	joint *= smoothstep(0.45, 0.65, texture(noise_tex, p.xz * 0.013 + 0.61).g);
	col_rock *= 1.0 - joint * side_w * 0.35;
	// hollows and overhangs darker
	col_rock *= 1.0 - smoothstep(0.35, 0.9, lush) * 0.2;
	// moss and grime in the cracks of the flatter rock
	col_rock = mix(col_rock, col_rock * vec3(0.72, 0.8, 0.6), smoothstep(0.75, 0.9, n.y) * (1.0 - rock_a.a) * 0.8);

	vec3 albedo = mix(col_grass, col_dirt, dirt_w);
	albedo = mix(albedo, col_trail, trail_w);
	albedo = mix(albedo, col_rock, rock_w);
	// moss over the cave mouth's rock and on the jungle's ledges (never on
	// the trodden apron and trails)
	float moss = max(moss_weight(p, n, rock_a.a), jungle_moss(p, n, rock_a.a) * rock_w);
	moss *= 1.0 - max(trail_w, dirt_w * 0.85);
	albedo = mix(albedo, moss_albedo(p, n), moss);
	albedo *= 1.0 - jungle * jungle_shape.w * 0.12 * (1.0 - trail_w);
	float macro = texture(noise_tex, p.xz * 0.011).r * 0.65 + texture(noise_tex, p.xz * 0.061).g * 0.35;
	albedo *= 1.0 + (macro - 0.5) * 0.3;

	// ---- the forest (ValleyForest): leaf litter and shade under the stands;
	// from afar the ground takes the colour of the canopy over it, lumpy with
	// crowns, so a distant slope reads as unbroken forest between the trees
	float forest = forest_span > 0.0 ? texture(forest_tex, (p.xz - grid_origin) / forest_span).r : 0.0;
	forest *= 1.0 - max(rock_w, trail_w);
	vec3 litter = mix(litter_color * 0.8, lush_color * 0.55, n2);
	albedo = mix(albedo, litter, smoothstep(0.2, 0.8, forest) * 0.55 * (1.0 - dirt_w));
	float cam_d = length(CAMERA_POSITION_WORLD - p);
	float crowns = texture(noise_tex, p.xz * 0.19).r * 0.55 + texture(noise_tex, p.xz * 0.071 + 0.37).g * 0.45;
	float far_k = smoothstep(90.0, 320.0, cam_d) * smoothstep(0.12, 0.6, forest);
	vec3 canopy = mix(canopy_dark, canopy_light, smoothstep(0.3, 0.75, crowns));
	canopy *= 0.85 + 0.3 * texture(noise_tex, p.xz * 0.013 + 0.2).b; // stands of darker and lighter species
	albedo = mix(albedo, canopy, far_k * 0.9);
	// spray-soaked ground and rock round the waterfall: darker, greener, glossy
	float wet = wet_spot.w * (1.0 - smoothstep(wet_spot.z * 0.35, wet_spot.z, distance(p.xz, wet_spot.xy)));
	// the gorge walls in the spray grow moss and weep dark streaks
	float streak = texture(noise_tex, vec2((p.x + p.z) * 0.09, p.y * 0.012)).r;
	albedo = mix(albedo, moss_albedo(p, n) * 0.8, wet * rock_w * smoothstep(0.35, 0.7, streak + n1 * 0.3) * 0.75);
	albedo = mix(albedo, albedo * vec3(0.5, 0.56, 0.48), wet * (0.7 + 0.3 * streak));

	// ---- normals: ground layers top-projected, rock triplanar (whiteout)
	vec3 tn_ground = unpack_n(mix(p_grass, p_dirt, max(dirt_w, trail_w)), 1.1);
	vec3 wn_ground = normalize(vec3(tn_ground.x + n.x, abs(tn_ground.z) * n.y, tn_ground.y + n.z));
	vec3 tnx = unpack_n(mix(prx, pcx, 0.6), 1.7);
	vec3 tny = unpack_n(pry, 0.9);
	vec3 tnz = unpack_n(mix(prz, pcz, 0.6), 1.7);
	tnx = vec3(tnx.xy + n.zy, abs(tnx.z) * n.x);
	tny = vec3(tny.xy + n.xz, abs(tny.z) * n.y);
	tnz = vec3(tnz.xy + n.xy, abs(tnz.z) * n.z);
	vec3 wn_rock = normalize(tnx.zyx * w.x + tny.xzy * w.y + tnz.xyz * w.z);
	vec3 wn = normalize(mix(wn_ground, wn_rock, rock_w));
	// the crowns bulge: a soft bump from the same noise, far away only
	vec2 cg = vec2(texture(noise_tex, p.xz * 0.19 + vec2(0.012, 0.0)).r - texture(noise_tex, p.xz * 0.19 - vec2(0.012, 0.0)).r,
		texture(noise_tex, p.xz * 0.19 + vec2(0.0, 0.012)).r - texture(noise_tex, p.xz * 0.19 - vec2(0.0, 0.012)).r);
	wn = normalize(wn + vec3(-cg.x, 0.0, -cg.y) * 9.0 * far_k);
	wn = normalize(mix(wn, normalize(n + wn_rock * 0.35), moss * 0.6)); // a soft cushion over the joints

	float rough = mix(mix(p_grass.b, p_dirt.b, dirt_w), rock_p.b, rock_w);
	rough = mix(rough, 0.92, moss);
	float ao = mix(mix(p_grass.a, p_dirt.a, dirt_w), mix(rock_p.a, 1.0, 0.5), rock_w);
	ao *= 1.0 - far_k * (1.0 - smoothstep(0.25, 0.7, crowns)) * 0.5; // the gaps between crowns
	rough = mix(rough, 0.8, far_k);
	rough = mix(rough, 0.3, wet * 0.8);
	ALBEDO = clamp(albedo, 0.0, 1.0);
	ROUGHNESS = clamp(rough * 1.05, 0.35, 1.0);
	SPECULAR = 0.4;
	AO = ao;
	AO_LIGHT_AFFECT = 0.35;
#ifdef CAVE_HOLE
	if (!FRONT_FACING) {
		wn = -wn; // the cliff's rim seen from inside the cave mouth
	}
#endif
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}
