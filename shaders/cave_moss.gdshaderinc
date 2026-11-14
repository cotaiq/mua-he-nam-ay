// Moss around Hang Dơi's mouth and on the rock of the jungle around it
// (game/mountain/CaveJungle.gd sets these; the defaults switch it off).
// Include after the shader's own `albedo_layers` and `noise_tex` uniforms.
//  moss_centre   the mouth's floor centre
//  moss_shape    x: full-moss radius, y: fade-out radius (m), z: vertical
//                stretch above the mouth (the cliff face above it is mossy
//                further up than out to the sides), w: strength (0 = off)
//  jungle_shape  x: full radius, y: fade-out radius of the jungle around the
//                mouth, z: moss on up-facing rock there, w: forest floor
// Moss favours up-facing surfaces (ledges, the tops of blocks) and breaks
// up into patches by noise and the texture's height, so it looks grown.
uniform vec3 moss_centre = vec3(0.0, -1000.0, 0.0);
uniform vec4 moss_shape = vec4(3.0, 9.0, 2.2, 0.0);
uniform vec4 jungle_shape = vec4(25.0, 45.0, 0.0, 0.0);
uniform float moss_bias = 0.0; // added to the weight (rim blocks and cushions: mossier)
uniform vec3 moss_tint : source_color = vec3(0.2, 0.33, 0.07);
uniform vec3 moss_tint2 : source_color = vec3(0.33, 0.43, 0.11);

float cave_moss_noise(vec3 p) {
	return texture(noise_tex, p.xz * 0.31 + p.y * 0.23).r * 0.6 + texture(noise_tex, (p.xz + vec2(p.y)) * 1.7 + 0.37).g * 0.4;
}

float moss_weight(vec3 p, vec3 n, float h_tex) {
	if (moss_shape.w <= 0.0 && moss_bias <= 0.0) {
		return 0.0;
	}
	vec3 d = p - moss_centre - vec3(0.0, 2.0, 0.0);
	d.y = d.y > 0.0 ? d.y / moss_shape.z : d.y * 1.6;
	float prox = (1.0 - smoothstep(moss_shape.x, moss_shape.y, length(d))) * moss_shape.w;
	prox = max(prox, moss_bias);
	if (prox <= 0.0) {
		return 0.0;
	}
	float above = smoothstep(-0.2, 0.8, p.y - moss_centre.y); // not the trodden floor
	float up = smoothstep(-0.3, 0.7, n.y);
	float m = prox * mix(0.5, 1.0, up) * mix(above, 1.0, clamp(moss_bias, 0.0, 1.0));
	return smoothstep(0.3, 0.62, m + (cave_moss_noise(p) - 0.5) * 0.8 + (h_tex - 0.5) * 0.25);
}

// 0 outside .. 1 in the heart of the jungle around the mouth
float jungle_weight(vec3 p) {
	if (moss_centre.y < -500.0) {
		return 0.0;
	}
	return 1.0 - smoothstep(jungle_shape.x, jungle_shape.y, length(p.xz - moss_centre.xz));
}

// moss on the up-facing rock of the jungle (ledges, boulder tops)
float jungle_moss(vec3 p, vec3 n, float h_tex) {
	if (jungle_shape.z <= 0.0) {
		return 0.0;
	}
	float m = jungle_weight(p) * jungle_shape.z * smoothstep(0.35, 0.85, n.y);
	return smoothstep(0.35, 0.65, m + (cave_moss_noise(p * 0.7) - 0.5) * 0.9 + (h_tex - 0.5) * 0.3);
}

vec3 moss_albedo(vec3 p, vec3 n) {
	vec2 uv = abs(n.y) > 0.55 ? p.xz : vec2(p.x + p.z, p.y);
	vec3 t = texture(albedo_layers, vec3(uv / 0.75, 13.0)).rgb; // HEDGE: fine leafy grain
	float l = dot(t, vec3(0.2126, 0.7152, 0.0722));
	float v = texture(noise_tex, p.xz * 0.9 + p.y * 0.7).b;
	vec3 base = mix(moss_tint, moss_tint2, smoothstep(0.3, 0.75, v));
	return base * (0.5 + l * 1.7);
}
