shader_type canvas_item;

uniform float charge = 0.0;

void fragment() {
	vec4 color = texture(TEXTURE, UV);
	float cyan = step(color.r + 0.1, color.g) * step(color.r + 0.1, color.b);
	COLOR.rgb = mix(COLOR.rgb, vec3(0.72, 1.0, 1.0), cyan * charge);
}
