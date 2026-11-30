#ifndef IMMERSIVEVFX_CAUSTIC_GLSL
#define IMMERSIVEVFX_CAUSTIC_GLSL

vec2 vfx_caustic_hash(vec2 p) {
    p = vec2(dot(p, vec2(127.1, 311.7)), dot(p, vec2(269.5, 183.3)));
    return fract(sin(p) * 43758.5453);
}

float vfx_caustic_cells(vec2 p, float t) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    float d1 = 8.0;
    float d2 = 8.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 g = vec2(float(x), float(y));
            vec2 o = 0.5 + 0.4 * sin(t + 6.2831853 * vfx_caustic_hash(i + g));
            vec2 r = g + o - f;
            float d = dot(r, r);
            if (d < d1) {
                d2 = d1;
                d1 = d;
            } else if (d < d2) {
                d2 = d;
            }
        }
    }
    return 1.0 - smoothstep(0.0, 0.2, sqrt(d2) - sqrt(d1));
}

float vfx_caustic(vec2 world, vec3 light, float depth, float time) {
    vec2 entry = world + light.xz / max(light.y, 0.2) * depth;
    vec2 p = (floor(entry * 16.0) + 0.5) / 16.0;
    float c = vfx_caustic_cells(p * 0.75, time * 0.7) * 0.65 + vfx_caustic_cells(p * 1.35 + vec2(7.3, 2.9), time * 1.05) * 0.35;
    return c * c * 1.3 + c * 0.15;
}

#endif
