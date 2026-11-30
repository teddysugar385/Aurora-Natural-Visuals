#version 330
#extension GL_ARB_separate_shader_objects : require

#define VFX_NO_TEXTURE_MAT
#include <immersivevfx:vfx_realistic.glsl>
#include <immersivevfx:vfx_sky_lut.glsl>

layout(std140) uniform VfxSkyTable {
    vec4 SkyTableSun;
    vec4 SkyTableFactors;
    vec4 SkyTableSky;
    vec4 SkyTableWater;
};

layout(location = 0) in vec2 texCoord;

layout(location = 0) out vec4 fragColor;

void main() {
    ivec2 texel = ivec2(gl_FragCoord.xy);
    int band = texel.y / VFX_SKY_LUT_ROWS;
    vec2 angles = vfx_sky_lut_angles(ivec2(texel.x, texel.y - band * VFX_SKY_LUT_ROWS));
    vec4 sun = SkyTableSun;
    sun.z = band == VFX_SKY_LUT_AIR ? 0.0 : band == VFX_SKY_LUT_FOG ? SkyTableWater.w : sun.z;
    Atmosphere a = atmosphereFrom(sun, SkyTableFactors, SkyTableSky);
    vec3 color = band <= VFX_SKY_LUT_RAW && sun.z > 0.5 ? realisticSkyBelowAt(a, angles.x, angles.y, SkyTableWater.rgb) : realisticSkyAt(a, angles.x, angles.y);
    fragColor = vec4(band == VFX_SKY_LUT_RAW ? color : realisticTonemap(color), 1.0);
}
