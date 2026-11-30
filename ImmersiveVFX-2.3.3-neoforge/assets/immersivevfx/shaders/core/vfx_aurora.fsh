#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:dynamictransforms.glsl>

uniform sampler2D Sampler0;

layout(location = 0) in vec2 texCoord;

layout(location = 0) out vec4 fragColor;

const int SHEETS = 12;
const vec3 AURORA_CROWN = vec3(7.0, 2.2, 12.0);
const vec3 AURORA_RIM = vec3(6.0, 16.0, 12.0);

void main() {
    vec4 far = ModelViewMat * vec4(texCoord * 2.0 - 1.0, 0.5, 1.0);
    vec3 dir = normalize(far.xyz / far.w);
    float up = dir.y;
    float lift = max(up - 0.15, 0.0);
    float visibility = min(lift * inversesqrt(lift + 0.012) * 1.25, 1.0) * mix(1.0, 0.1, up) * ColorModulator.x;
    if (visibility <= 0.001) {
        discard;
    }
    vec2 sky = dir.xz / up;
    vec2 drift = ColorModulator.zw * 0.0007;
    vec2 flowA = ColorModulator.y * vec2(1.2, 0.7);
    vec2 flowB = ColorModulator.y * vec2(-0.6, 1.3);
    float jitter = fract(dot(gl_FragCoord.xy, vec2(0.7548777, 0.5698403)));
    vec3 glow = vec3(0.0);
    for (int k = 0; k < SHEETS; k++) {
        float f = (float(k) + jitter) / float(SHEETS);
        float q = f * f;
        vec2 p = sky * (0.0065 + 0.00475 * q) + drift;
        float line = exp2(-48.0 * abs(texture(Sampler0, p).r - 0.5));
        line *= texture(Sampler0, p * 2.8 + flowA).b * texture(Sampler0, p * 5.3 + flowB).g;
        float weight = f * (2.35 * exp(-16.7 * q) + 2.65 * exp(-1.82 * q));
        glow += line * weight * mix(AURORA_CROWN, AURORA_RIM, 0.84 * exp(-2.8 * q));
    }
    fragColor = vec4(glow * (0.155 * visibility), 1.0);
}
