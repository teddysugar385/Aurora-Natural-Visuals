#ifndef IMMERSIVEVFX_TONE_GLSL
#define IMMERSIVEVFX_TONE_GLSL

const vec3 VFX_TONE_LUMA = vec3(0.2125, 0.7154, 0.0721);
const float VFX_TONE_CONTRAST = 1.05;
const float VFX_TONE_SHOULDER = 0.919;
const float VFX_TONE_TOE = 0.7188;
const float VFX_TONE_LIFT = 0.75;
const float VFX_TONE_DARK = 0.1;
const float VFX_TONE_WHITE = 16.0;
const float VFX_TONE_DESAT = 0.25;

vec3 vfx_tone_curve(vec3 x) {
    vec3 shaped = pow(max(x, vec3(0.0)), vec3(VFX_TONE_CONTRAST));
    return shaped / (shaped * VFX_TONE_SHOULDER + VFX_TONE_TOE);
}

vec3 vfx_tone_inverse(vec3 y) {
    vec3 shaped = VFX_TONE_TOE * y / max(1.0 - VFX_TONE_SHOULDER * y, vec3(0.001));
    return pow(max(shaped, vec3(0.0)), vec3(1.0 / VFX_TONE_CONTRAST));
}

vec3 vfx_tone_encode(vec3 c) {
    c = max(c, vec3(0.0));
    return mix(1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, 12.92 * c, lessThan(c, vec3(0.0031308)));
}

vec3 vfx_tone_finish(vec3 shown, vec3 encoded, float luminance, vec3 weights) {
    float low = 1.0 - smoothstep(0.0, VFX_TONE_DARK, luminance);
    shown = mix(shown, encoded, low * VFX_TONE_LIFT);
    shown = mix(shown, vec3(1.0), smoothstep(0.0, VFX_TONE_WHITE, luminance));
    return mix(shown, vec3(dot(shown, weights)), low * VFX_TONE_DESAT);
}

vec3 vfx_tone_display(vec3 linear, vec3 encoded) {
    return clamp(vfx_tone_finish(vfx_tone_encode(vfx_tone_curve(linear)), encoded, dot(linear, VFX_TONE_LUMA), VFX_TONE_LUMA), 0.0, 1.0);
}

vec3 vfx_tone_linear(vec3 linear) {
    linear = max(linear, vec3(0.0));
    return vfx_tone_display(linear, pow(linear, vec3(1.0 / 2.2)));
}

vec3 vfx_tone(vec3 color) {
    vec3 encoded = max(color, vec3(0.0));
    return vfx_tone_display(pow(encoded, vec3(2.2)), encoded);
}

#endif
