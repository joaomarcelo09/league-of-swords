shader_type canvas_item;

void vertex() {
	mat4 transform = CANVAS_MATRIX * MODEL_MATRIX;
	if (abs(transform[0][0] - 0.5) < 0.00001 && abs(transform[1][1] - 0.5) < 0.00001 &&
			abs(transform[0][1]) < 0.00001 && abs(transform[1][0]) < 0.00001) {
		vec2 origin = transform[3].xy;
		vec2 phase = origin - floor(origin + vec2(0.5));
		UV += TEXTURE_PIXEL_SIZE * (vec2(0.5) + 2.0 * phase);
	}
}
