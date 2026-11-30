#ifndef IMMERSIVEVFX_SELF_FOG_GLSL
#define IMMERSIVEVFX_SELF_FOG_GLSL

#include <immersivevfx:vfx_reflect_block.glsl>
uniform sampler2D VfxFogSky;
#define VFX_FOG_SKY VfxFogSky
#define VFX_FOG_BASE ReflectFogMat[0]
#define VFX_FOG_SUN ReflectFogMat[1]
#define VFX_FOG_LIMITS ReflectFogLimits
#define VFX_FOG_VANILLA ReflectFogVanilla.rgb
#define VFX_FOG_PARAMS ReflectFogParams
#define VFX_FOG_BIOME ReflectFogBiome.rgb
#define VFX_FOG_EXTRA ReflectFogExtra
#define VFX_FOG_LOW ReflectFogLow.rgb
#define VFX_FOG_LUT ReflectFogBiome.w
#define VFX_FOG_HORIZON vec4(ReflectFogClip[0][1], ReflectFogClip[1][1], ReflectFogClip[2][1], ReflectFogClip[3][1])
#define VFX_FOG_SKY_RAIN ReflectFogMat[3]
#define VFX_FOG_A atmosphereFrom(ReflectFogMat[1], ReflectFogMat[2], ReflectFogMat[3])
#include <immersivevfx:vfx_fog.glsl>

const vec3 VFX_END_HAZE = vec3(0.40, 0.263, 0.525);

vec3 vfx_end_haze(vec3 color, vec3 pos, bool sky) {
    if (sky) {
        return color;
    }
    float renderDistance = max(ReflectFogLow.x, 1.0);
    float dist = length(pos);
    float renderFactor = min(1.0, 192.0 / renderDistance);
    float atm = 1.0 - exp(-(dist * 0.001) * (dist * 0.001) * dist * renderFactor);
    float altitude = pos.y + ReflectFogLow.y;
    float above = 1.0 - clamp(altitude - 55.1, 0.0, 30.0) / 30.0;
    atm *= 0.35 * (above * above * 0.9 + 0.1);
    vec3 result = mix(color, VFX_END_HAZE, clamp(atm, 0.0, 1.0));
    float b = dist / renderDistance;
    b *= b;
    return mix(result, VFX_END_HAZE, clamp(1.0 - exp(-3.0 * b * b), 0.0, 1.0));
}

vec3 vfx_self_fog_at(vec3 color, vec3 pos, bool sky) {
    if (ReflectFogLow.w < 0.5) {
        return color;
    }
    if (ReflectFogLow.w > 1.5) {
        return clamp(vfx_end_haze(color, pos, sky), 0.0, 1.0);
    }
    vec2 size = vec2(textureSize(VfxFogSky, 0));
    ivec2 pixel = clamp(ivec2(gl_FragCoord.xy), ivec2(0), ivec2(size) - 1);
    vec2 ndc = gl_FragCoord.xy / size * 2.0 - 1.0;
    float dist = length(pos);
    return clamp(vfx_fog_apply(color, sky, pixel, ndc, pos, dist, pos / max(dist, 0.0001), ReflectFogMat[1].w > 0.5, abs(ReflectFogMat[0].x), ReflectFogMat[0].y,
            ReflectFogMat[0].z), 0.0, 1.0);
}

vec3 vfx_self_fog(vec3 color, vec3 pos) {
    return vfx_self_fog_at(color, pos, false);
}

#endif
