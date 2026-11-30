#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:dynamictransforms.glsl>
#include <immersivevfx:vfx_realistic.glsl>
#include <immersivevfx:vfx_sky_lut.glsl>

uniform sampler2D Sampler0;
uniform sampler2D FogDepth;
uniform sampler2D FogCloudAfter;
uniform sampler2D FogCloudBefore;
uniform sampler2D FogSky;
uniform sampler2D FogClouds;
uniform sampler2D VfxSkyLut;

layout(location = 0) in vec2 texCoord;
layout(location = 1) flat in vec4 vfxAtmo0;
layout(location = 2) flat in vec4 vfxAtmo1;
layout(location = 3) flat in vec4 vfxAtmo2;
layout(location = 4) flat in vec4 vfxAtmo3;
layout(location = 5) flat in vec4 vfxAtmo4;
layout(location = 6) flat in vec4 vfxAtmo5;
layout(location = 7) flat in vec4 vfxAtmo6;

layout(location = 0) out vec4 fragColor;

layout(std140) uniform VfxFogExtra {
    mat4 FogExtraView;
    mat4 FogExtraTexture;
    vec4 FogExtraParams;
    vec3 FogExtraOffset;
};

#define VFX_FOG_SKY FogSky
#define VFX_FOG_BASE TextureMat[0]
#define VFX_FOG_SUN TextureMat[1]
#define VFX_FOG_LIMITS ColorModulator
#define VFX_FOG_VANILLA ModelOffset
#define VFX_FOG_PARAMS FogExtraParams
#define VFX_FOG_BIOME FogExtraOffset
#define VFX_FOG_EXTRA FogExtraTexture[0]
#define VFX_FOG_LOW FogExtraTexture[1].rgb
#define VFX_FOG_LUT FogExtraTexture[2][0]
#define VFX_FOG_HORIZON vec4(ModelViewMat[0][1], ModelViewMat[1][1], ModelViewMat[2][1], ModelViewMat[3][1])
#define VFX_FOG_SKY_RAIN TextureMat[3]
#define VFX_FOG_A atmosphereUnpack(TextureMat[1], TextureMat[2], TextureMat[3], vfxAtmo0, vfxAtmo1, vfxAtmo2, vfxAtmo3, vfxAtmo4, vfxAtmo5, vfxAtmo6)
#include <immersivevfx:vfx_fog.glsl>

bool vfx_fog_passthrough(bool sky, vec3 position, float dist, vec3 dir, bool realistic, float renderDistance, float cameraY) {
    if (sky) {
        if (!realistic) {
            return true;
        }
        if (cameraY < 180.0 && dir.y < 0.02) {
            return false;
        }
        return VFX_FOG_EXTRA.x <= 0.0 || dir.y >= mix(0.12, 0.35, VFX_FOG_EXTRA.y);
    }
    float cylindrical = max(length(position.xz), abs(position.y));
    if (vanillaAmount(dist, cylindrical) > 0.0) {
        return false;
    }
    bool atmospheric = VFX_FOG_PARAMS.x > 0.5;
    if (!realistic) {
        return !(atmospheric && dist * VFX_FOG_PARAMS.w > 40.0);
    }
    bool lod = VFX_FOG_LIMITS.x > renderDistance + 16.0;
    float fogDist = atmospheric ? dist * VFX_FOG_PARAMS.w : dist;
    if (!(lod || atmospheric) || fogDist > 40.0) {
        return false;
    }
    return VFX_FOG_EXTRA.w > 0.5 || borderAmount(cylindrical, renderDistance, lod) < 0.0009765625;
}

void main() {
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    vec3 finalColor = texelFetch(Sampler0, pixel, 0).rgb;
    float depth = texelFetch(FogDepth, pixel, 0).r;
    float cloudAfter = texelFetch(FogCloudAfter, pixel, 0).r;
    if (cloudAfter > texelFetch(FogCloudBefore, pixel, 0).r) {
        depth = max(depth, cloudAfter);
    }
    vec3 color = finalColor;
    vec2 ndc = texCoord * 2.0 - 1.0;
    bool sky = depth <= 0.0;
    bool realistic = TextureMat[1].w > 0.5;
    float renderDistance = abs(TextureMat[0].x);
    bool zeroToOne = TextureMat[0].x > 0.0;
    float cameraY = TextureMat[0].y;
    float eyeBrightness = TextureMat[0].z;
    vec4 near = ModelViewMat * vec4(ndc, 1.0, 1.0);
    vec3 dir = normalize(near.xyz / near.w);
    vec3 position = dir * renderDistance;
    float dist = renderDistance;
    if (!sky) {
        vec4 point = ModelViewMat * vec4(ndc, zeroToOne ? depth : depth * 2.0 - 1.0, 1.0);
        position = point.xyz / point.w;
        dist = length(position);
        dir = position / max(dist, 0.0001);
    }
    float coveredSky = sky ? 0.0 : textureLod(FogClouds, gl_FragCoord.xy / vec2(textureSize(Sampler0, 0)), 0.0).r;
    if (FogExtraTexture[2][1] > 0.5 && coveredSky <= 0.0 && vfx_fog_passthrough(sky, position, dist, dir, realistic, renderDistance, cameraY)) {
        fragColor = vec4(clamp(finalColor, 0.0, 1.0), 1.0);
        return;
    }
    vec3 result = clamp(vfx_fog_apply(color, sky, pixel, ndc, position, dist, dir, realistic, renderDistance, cameraY, eyeBrightness), 0.0, 1.0);
    if (coveredSky > 0.0) {
        vec3 skyDir = normalize(near.xyz / near.w);
        vec3 skyBase = finalColor;
        vec3 asSky = clamp(vfx_fog_apply(skyBase, true, pixel, ndc, skyDir * renderDistance, renderDistance, skyDir, realistic, renderDistance, cameraY, eyeBrightness), 0.0, 1.0);
        result = mix(result, asSky, coveredSky);
    }
    fragColor = vec4(clamp(result, 0.0, 1.0), 1.0);
}
