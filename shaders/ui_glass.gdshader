shader_type canvas_item;
// Frosted glass for UI panels (game/ui/Glass.gd). The panel's StyleBoxFlat is
// drawn with a colour code: the body black, the border red. The body becomes a
// blurred, tinted copy of what is under it; the red border becomes a hairline of
// `edge`. Alpha comes from the stylebox, so rounded corners stay antialiased.
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(0.06, 0.07, 0.09, 0.58);
uniform vec4 edge : source_color = vec4(1.0, 1.0, 1.0, 0.22);
uniform float blur = 3.2; // mip level of the screen copy
uniform float lift = 0.0; // hover / press brightening

void fragment() {
	vec4 base = COLOR;
	vec2 px = SCREEN_PIXEL_SIZE * exp2(blur) * 0.75;
	vec3 acc = vec3(0.0);
	float wsum = 0.0;
	for (int x = -2; x <= 2; x++) {
		for (int y = -2; y <= 2; y++) {
			float w = exp(-float(x * x + y * y) * 0.35);
			acc += textureLod(screen_tex, SCREEN_UV + vec2(float(x), float(y)) * px, blur).rgb * w;
			wsum += w;
		}
	}
	vec3 under = acc / wsum;
	// a touch of saturation keeps the glass from looking grey
	float l = dot(under, vec3(0.299, 0.587, 0.114));
	under = mix(vec3(l), under, 1.15);
	vec3 glass = mix(under, tint.rgb, tint.a) + vec3(lift);
	vec3 col = mix(glass, edge.rgb, clamp(base.r, 0.0, 1.0) * edge.a);
	COLOR = vec4(col, base.a);
}
