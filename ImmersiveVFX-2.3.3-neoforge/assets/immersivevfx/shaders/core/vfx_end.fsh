#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:dynamictransforms.glsl>
#include <immersivevfx:vfx_tone.glsl>

uniform sampler2D Sampler0;
uniform sampler2D EndDepth;
uniform sampler2D EndNoise;
uniform sampler2D EndDither;

layout(location = 0) in vec2 texCoord;

layout(location = 0) out vec4 fragColor;

const vec3 ATM_FOG = vec3(0.40, 0.263, 0.525);
const vec3 BEAM_PURPLE = vec3(0.247, 0.104, 0.964) * 2.5;
const vec3 END_PINK = vec3(1.0, 0.6, 0.9);
const float BEAM_CENTER = 68.0;
const float BEAM_DISTANCE = 1536.0;
const int BEAM_SAMPLES = 24;
const float BEAM_INTENSITY = 1.0;


vec3 voidPillars(vec3 dir, float rayEnd, vec3 camera, float wind, float dither) {
    float span = min(rayEnd, BEAM_DISTANCE);
    float planar = length(dir.xz);
    vec2 wideFlow = wind * vec2(0.6, 0.45);
    vec2 midFlow = wind * vec2(-0.9, 1.1);
    vec2 fineFlow = wind * vec2(-1.0, -0.8);
    vec3 glow = vec3(0.0);
    for (int i = 0; i < BEAM_SAMPLES; i++) {
        float s = (float(i) + dither) / float(BEAM_SAMPLES);
        float t = span * s * (0.5 + 0.5 * s);
        vec3 world = camera + dir * t;
        float reach = planar * t;
        float wide = texture(EndNoise, world.xz * 0.000032 + wideFlow).g;
        vec2 mid = texture(EndNoise, world.xz * 0.00008 + midFlow).rg;
        float fine = texture(EndNoise, world.xz * 0.00045 + fineFlow).g;
        float core = wide * 0.64 + mid.y * 0.2 + fine * 0.16;
        float column = core * core;
        float rise = (world.y - BEAM_CENTER) / max(column * (165.0 + 0.33 * reach), 1.0);
        float shaft = column * (0.25 + 1.5 * mid.x) * exp(-rise * rise);
        float fade = max(1.0 - t / BEAM_DISTANCE, 0.0) * (2.0 - exp(-reach * reach * 0.0002));
        float bloom = exp2(6.0 * abs(2.0 * mid.x - 1.0) - 6.0) * min(reach / 240.0, 1.0);
        glow += (BEAM_PURPLE + END_PINK * (0.45 + 2.6 * bloom)) * (shaft * fade * (0.5 + s));
    }
    return glow * (1.14 * span / (BEAM_DISTANCE * float(BEAM_SAMPLES)));
}

void main() {
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    vec3 color = texelFetch(Sampler0, pixel, 0).rgb;
    float depth = texelFetch(EndDepth, pixel, 0).r;
    vec2 ndc = texCoord * 2.0 - 1.0;
    vec4 farPoint = ModelViewMat * vec4(ndc, 0.5, 1.0);
    vec3 dir = normalize(farPoint.xyz / farPoint.w);
    bool sky = depth <= 0.0;
    float renderDistance = TextureMat[0][0];
    float dist = BEAM_DISTANCE;
    if (!sky) {
        vec4 point = ModelViewMat * vec4(ndc, ColorModulator.z > 0.5 ? depth : depth * 2.0 - 1.0, 1.0);
        dist = length(point.xyz / point.w);
    }
    float border = 1.0;
    if (!sky) {
        float b = dist / renderDistance;
        b *= b;
        border = 1.0 - exp(-3.0 * b * b);
    }
    vec3 result = color;
    if (ColorModulator.w > 0.5 && !sky) {
        float renderFactor = min(1.0, 192.0 / renderDistance);
        float atm = 1.0 - exp(-(dist * 0.001) * (dist * 0.001) * dist * renderFactor);
        float altitude = dir.y * dist + ModelOffset.y;
        float above = 1.0 - clamp(altitude - 55.1, 0.0, 30.0) / 30.0;
        atm *= 0.35 * (above * above * 0.9 + 0.1);
        result = mix(color, ATM_FOG, clamp(atm, 0.0, 1.0));
        result = mix(result, ATM_FOG, clamp(border, 0.0, 1.0));
    }
    if (ColorModulator.x > 0.5) {
        float dither = texelFetch(EndDither, pixel & ivec2(63), 0).r;
        float rayEnd = sky ? BEAM_DISTANCE : mix(min(dist, BEAM_DISTANCE), BEAM_DISTANCE, border);
        vec3 beams = max(voidPillars(dir, rayEnd, ModelOffset, ColorModulator.y, dither), vec3(0.0)) * BEAM_INTENSITY;
        vec3 base = max(pow(max(result, vec3(0.0)), vec3(2.2)), vec3(0.001));
        vec3 linear = vfx_tone_curve(base + beams) * base / max(vfx_tone_curve(base), vec3(1e-5));
        result = pow(clamp(linear, 0.0, 1.0), vec3(1.0 / 2.2));
    }
    fragColor = vec4(clamp(result, 0.0, 1.0), 1.0);
}
