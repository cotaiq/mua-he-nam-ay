// Shock waves of the player's techniques (game/world/SkillForces.gd), for the
// grass and the tree crowns. Four slots; each is a segment on the ground
// (a sphere has both ends on its centre, a beam runs from the hands to where
// it struck): a = (x0, z0, x1, z1), b = (radius, strength, age s, 0). A free
// slot has strength 0. The globals are declared in project.godot.
global uniform vec4 skill_force_0a;
global uniform vec4 skill_force_0b;
global uniform vec4 skill_force_1a;
global uniform vec4 skill_force_1b;
global uniform vec4 skill_force_2a;
global uniform vec4 skill_force_2b;
global uniform vec4 skill_force_3a;
global uniform vec4 skill_force_3b;

// xz: the push away from the segment (metres at full strength), w: how hard
// it is (0..~1.5), for the caller to flatten or shake with.
vec3 _skill_slot(vec2 p, vec4 a, vec4 b) {
	if (b.y <= 0.001) {
		return vec3(0.0);
	}
	vec2 p0 = a.xy;
	vec2 seg = a.zw - a.xy;
	float t = clamp(dot(p - p0, seg) / max(dot(seg, seg), 0.0001), 0.0, 1.0);
	vec2 away = p - (p0 + seg * t);
	float d = length(away);
	float w = (1.0 - smoothstep(b.x * 0.45, b.x, d)) * b.y;
	// a sphere blows outwards; a beam pushes sideways off its line and a little along it
	vec2 dir = d > 0.001 ? away / d : vec2(0.0);
	if (dot(seg, seg) > 0.01) {
		dir = normalize(dir + normalize(seg) * 0.6);
	}
	return vec3(dir * w, w);
}

vec3 skill_force(vec2 p) {
	vec3 f = _skill_slot(p, skill_force_0a, skill_force_0b);
	f += _skill_slot(p, skill_force_1a, skill_force_1b);
	f += _skill_slot(p, skill_force_2a, skill_force_2b);
	f += _skill_slot(p, skill_force_3a, skill_force_3b);
	return f;
}

// The crowns' sway after a blast: the age of the strongest slot near p, for a
// damped wobble (sin * exp) instead of a still lean.
float skill_force_wobble(vec2 p) {
	float wob = 0.0;
	vec4 fa[4] = vec4[4](skill_force_0a, skill_force_1a, skill_force_2a, skill_force_3a);
	vec4 fb[4] = vec4[4](skill_force_0b, skill_force_1b, skill_force_2b, skill_force_3b);
	for (int i = 0; i < 4; i++) {
		float w = _skill_slot(p, fa[i], fb[i]).z;
		if (w > 0.001) {
			wob += w * (0.55 + 0.45 * cos(fb[i].z * 11.0));
		}
	}
	return wob;
}
