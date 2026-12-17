shader_type canvas_item;

uniform float charge = 0.0;
uniform sampler2D rune_mask : filter_nearest;

void fragment() {
	float rune = texture(rune_mask, UV).a;
	COLOR.rgb = mix(COLOR.rgb, vec3(0.72, 1.0, 1.0), rune * charge);
}
