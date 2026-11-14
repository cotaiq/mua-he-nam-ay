shader_type canvas_item;
render_mode unshaded;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform vec4 tint : source_color = vec4(0.75, 0.56, 0.0, 0.24);
uniform float blur_lod = 1.0;
uniform float opacity = 0.72;
void fragment() {
	float gradient = smoothstep(0.0, 0.9, UV.x);
	vec3 scene = textureLod(screen_texture, SCREEN_UV, blur_lod).rgb;
	vec3 glass = mix(scene, tint.rgb, tint.a);
	COLOR = vec4(glass, opacity * gradient);
}
