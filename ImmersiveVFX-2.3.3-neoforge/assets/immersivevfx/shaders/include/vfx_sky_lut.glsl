#ifndef IMMERSIVEVFX_SKY_LUT_GLSL
#define IMMERSIVEVFX_SKY_LUT_GLSL

#define VFX_SKY_LUT_WIDTH 128
#define VFX_SKY_LUT_ROWS 129
#define VFX_SKY_LUT_BANDS 4
#define VFX_SKY_LUT_DOME 0
#define VFX_SKY_LUT_RAW 1
#define VFX_SKY_LUT_AIR 2
#define VFX_SKY_LUT_FOG 3

vec2 vfx_sky_lut_angles(ivec2 texel) {
    float row = float(texel.y) / float(VFX_SKY_LUT_ROWS - 1) * 2.0 - 1.0;
    float column = float(texel.x) / float(VFX_SKY_LUT_WIDTH - 1) * 2.0 - 1.0;
    float near = 1.0 - abs(column);
    return vec2(sign(row) * row * row, sign(column) * (1.0 - near * near));
}

vec3 vfx_sky_lut(sampler2D lut, vec3 dir, vec2 sun, int band) {
    float up = clamp(dir.y, -1.0, 1.0);
    float toSun = clamp(dir.x * sun.x + dir.y * sun.y, -1.0, 1.0);
    float row = sign(up) * sqrt(abs(up)) * 0.5 + 0.5;
    float column = sign(toSun) * (1.0 - sqrt(1.0 - abs(toSun))) * 0.5 + 0.5;
    vec2 uv = vec2((column * float(VFX_SKY_LUT_WIDTH - 1) + 0.5) / float(VFX_SKY_LUT_WIDTH),
            (float(band * VFX_SKY_LUT_ROWS) + row * float(VFX_SKY_LUT_ROWS - 1) + 0.5) / float(VFX_SKY_LUT_BANDS * VFX_SKY_LUT_ROWS));
    return textureLod(lut, uv, 0.0).rgb;
}

#endif
