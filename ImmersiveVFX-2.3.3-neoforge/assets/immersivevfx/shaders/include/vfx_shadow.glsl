#ifndef IMMERSIVEVFX_SHADOW_GLSL
#define IMMERSIVEVFX_SHADOW_GLSL

#include <immersivevfx:vfx_caustic.glsl>
#include <immersivevfx:vfx_shadow_sky.glsl>
#define VFX_NO_TEXTURE_MAT
#include <immersivevfx:vfx_realistic.glsl>
#include <immersivevfx:vfx_sky_lut.glsl>
#include <immersivevfx:vfx_night_grade.glsl>
#include <immersivevfx:vfx_grade.glsl>

#include <immersivevfx:vfx_shadow_cascade.glsl>

uniform sampler2D VfxShadowMap;
#ifdef VFX_OIT_LITE
#define VfxShadowMapPrev VfxShadowMap
#else
uniform sampler2D VfxShadowMapPrev;
#endif
uniform sampler2D VfxSceneDepth;
uniform sampler2D VfxSceneColor;
uniform sampler2D VfxSkyLut;
float vfxMaterialValue = 0.0;
bool vfxMaterialKnown = false;

float vfx_atlas_value(vec2 uv) {
    return vfxMaterialValue;
}

float vfx_atlas_band(vec2 uv) {
    return floor(vfx_atlas_value(uv) / 16.0) * 16.0 / 255.0;
}

bool vfx_foliage(vec2 uv) {
    return mod(vfx_atlas_value(uv), 16.0) > 7.5;
}

float vfx_emissive_alpha(vec2 uv, vec3 albedo) {
    float glow = vfx_atlas_band(uv);
    if (glow > 0.75 || glow > 0.25 && max(albedo.r, max(albedo.g, albedo.b)) > 0.63) {
        return 0.625;
    }
    if (abs(glow - 0.439) < 0.02 || abs(glow - 0.565) < 0.02) {
        return 0.525;
    }
    return 0.5;
}

bool vfx_self_lit(vec2 uv, vec3 albedo) {
    float glow = vfx_atlas_band(uv);
    if (glow > 0.75 || abs(glow - 0.439) < 0.02 || abs(glow - 0.565) < 0.02) {
        return true;
    }
    return glow > 0.25 && max(albedo.r, max(albedo.g, albedo.b)) > 0.63;
}

#include <immersivevfx:vfx_self_fog.glsl>

void vfx_set_material(uint id) {
    uint m = id & 255u;
    vfxMaterialKnown = (m & 64u) != 0u;
    if (!vfxMaterialKnown) {
        vfxMaterialValue = 0.0;
        return;
    }
    if ((m & 128u) != 0u) {
        vfxMaterialValue = 8.0;
        return;
    }
    uint kind = (m >> 4u) & 3u;
    float band = kind == 3u ? 240.0 : kind == 2u ? (HandLevels.z > 0.5 ? 144.0 : 112.0) : kind == 1u ? (HandLevels.z > 0.5 ? 128.0 : 96.0) : 0.0;
    vfxMaterialValue = band + float(m & 15u);
}

bool vfxBelowActive = false;
vec3 vfxWaterSpec = vec3(0.0);
vec3 vfxBelowColor = vec3(0.0);
void vfx_water_below(vec3 textured, vec3 tint, vec3 pos);

bool vfx_water_realistic() {
    return WaterParams.w > 0.0 && WaterLook.x > 0.5;
}

vec3 vfx_water_saturate(vec3 color) {
    return color * 1.15 - vec3((color.r + color.g + color.b) / 3.0 * 0.15);
}

vec3 vfx_water_block_grade(vec3 color) {
    vec3 graded = mix(vec3((color.r + color.g + color.b) / 3.0), color, 0.8);
    graded.g *= 0.85;
    return graded;
}

vec3 vfx_emissive_color(vec2 uv, vec3 albedo, vec3 color) {
    float glow = vfx_atlas_band(uv);
    if (glow < 0.45 || glow > 0.75) {
        return color;
    }
    float bright = smoothstep(0.625, 0.66, max(albedo.r, max(albedo.g, albedo.b)));
    float warm = clamp((albedo.r - albedo.b) * 2.0, 0.0, 1.0);
    float heat = smoothstep(0.35, 0.85, albedo.g);
    vec3 hot = mix(color * (1.0 - 0.2 * warm * (1.0 - heat)), vec3(max(color.r, max(color.g, color.b))), 0.5 * heat * warm);
    return mix(color * 0.6, hot, bright);
}

#if defined(VFX_REFLECT) && !defined(OIT_ALPHA_ONLY)
#ifndef VFX_LOC_INVERSE
#define VFX_LOC_INVERSE 10
#endif
layout(location = VFX_LOC_INVERSE) flat in mat4 vfxFlatInverse;

mat4 vfx_inverse_view_proj(mat4 viewProj) {
    return vfxFlatInverse;
}
#else
mat4 vfx_inverse_view_proj(mat4 viewProj) {
    return inverse(viewProj);
}
#endif

vec3 vfx_project(mat4 viewProj, vec3 p) {
    vec4 clip = viewProj * vec4(p, 1.0);
    vec3 ndc = clip.xyz / clip.w;
    return vec3(ndc.xy * 0.5 + 0.5, WaterParams.y > 0.5 ? ndc.z : ndc.z * 0.5 + 0.5);
}

vec3 vfx_unproject(mat4 inverseViewProj, vec3 screen) {
    vec4 p = inverseViewProj * vec4(screen.xy * 2.0 - 1.0, WaterParams.y > 0.5 ? screen.z : screen.z * 2.0 - 1.0, 1.0);
    return p.xyz / p.w;
}

bool vfx_is_fluid(vec2 uv) {
    return int(mod(vfx_atlas_value(uv), 8.0) + 0.5) == 7;
}

bool vfx_is_water(vec3 tint, vec2 uv) {
    return vfx_is_fluid(uv) && (tint.b - tint.r >= 0.06 || tint.g - tint.r >= 0.06);
}

vec4 vfx_water_color(vec4 color, vec3 tint, vec2 uv, vec3 pos, vec3 normal, mat4 viewProj) {
    if (!vfx_is_water(tint, uv)) {
        return color;
    }
    vec3 view = normalize(pos);
    vec3 facing = dot(normal, view) > 0.0 ? -normal : normal;
    float fresnel = clamp(1.0 + dot(facing, view), 0.0, 1.0);
    float fresnel2 = fresnel * fresnel;
    if (WaterParams.w > 0.0) {
        vfx_water_below(color.rgb, tint, pos);
        return vec4(color.rgb, mix(color.a, 1.0, fresnel2 * fresnel2));
    }
    if (WaterParams.x < 0.5) {
        return color;
    }
    vec3 water = tint;
    water.g = max(water.g, 0.39);
    water = sqrt(water) * vec3(1.0, 0.85, 0.8) * 0.375;
    water = WaterLook.x > 0.5 ? vfx_water_saturate(water) : water;
    float texel = dot(color.rgb / max(tint, vec3(0.001)), vec3(0.299, 0.587, 0.114));
    water *= clamp(texel / 0.62, 0.0, 2.0);
    float waterFog = 1.0;
    if (WaterParams.z > 0.5) {
        float depthT = texelFetch(VfxSceneDepth, ivec2(gl_FragCoord.xy), 0).r;
        if (depthT > 0.0) {
            vec2 uv = gl_FragCoord.xy / vec2(textureSize(VfxSceneDepth, 0));
            vec3 floorPos = vfx_unproject(vfx_inverse_view_proj(viewProj), vec3(uv, depthT));
            waterFog = max(1.0 - exp((length(pos) - length(floorPos)) * 0.075), 0.0);
        }
    }
    float alpha = 0.98 * (0.6 + 0.4 * waterFog);
    return vec4(water, mix(alpha, 1.0, fresnel2 * fresnel2));
}

bool vfx_is_ice(vec2 uv) {
    return HandLevels.w > 0.5 && int(mod(vfxMaterialValue, 8.0) + 0.5) == 4;
}

vec3 vfx_reflection_fog(vec3 color, ivec2 pixel, vec2 ndc, vec3 position, float dist, bool sky) {
    return clamp(vfx_fog_apply(color, sky, pixel, ndc, position, dist, position / max(dist, 0.0001), ReflectFogMat[1].w > 0.5, abs(ReflectFogMat[0].x), ReflectFogMat[0].y,
            ReflectFogMat[0].z), 0.0, 1.0);
}

vec3 vfx_reflection_color(vec2 uv, float depth) {
    if (ReflectFogVanilla.w < 0.5) {
        return textureLod(VfxSceneColor, uv, 0.0).rgb;
    }
    vec2 size = vec2(textureSize(VfxSceneDepth, 0));
    ivec2 pixel = clamp(ivec2(uv * size), ivec2(0), ivec2(size) - 1);
    vec2 ndc = (vec2(pixel) + 0.5) / size * 2.0 - 1.0;
    vec4 point = ReflectFogClip * vec4(ndc, ReflectFogMat[0].x > 0.0 ? depth : depth * 2.0 - 1.0, 1.0);
    vec3 position = point.xyz / point.w;
    float dist = length(position);
    float top = ReflectFogExtra.x > 0.0 ? mix(0.12, 0.35, ReflectFogExtra.y) : ReflectFogMat[0].y < 180.0 ? 0.02 : -1.0;
    vec2 texel = uv * size - 0.5;
    ivec2 corner = ivec2(floor(texel));
    vec4 depths = vec4(1.0);
    if (ReflectFogMat[1].w > 0.5 && position.y < (top + 0.01) * dist) {
        for (int i = 0; i < 4; i++) {
            depths[i] = texelFetch(VfxSceneDepth, clamp(corner + ivec2(i & 1, i >> 1), ivec2(0), ivec2(size) - 1), 0).r;
        }
    }
    vec3 ground = vec3(0.0);
    vec3 sky = vec3(0.0);
    float skyWeight = 0.0;
    if (all(greaterThan(depths, vec4(0.0)))) {
        ground = textureLod(VfxSceneColor, uv, 0.0).rgb;
    } else {
        vec2 f = fract(texel);
        float groundWeight = 0.0;
        for (int i = 0; i < 4; i++) {
            ivec2 offset = ivec2(i & 1, i >> 1);
            float w = (offset.x == 1 ? f.x : 1.0 - f.x) * (offset.y == 1 ? f.y : 1.0 - f.y);
            vec3 c = texelFetch(VfxSceneColor, clamp(corner + offset, ivec2(0), ivec2(size) - 1), 0).rgb * w;
            if (depths[i] > 0.0) {
                ground += c;
                groundWeight += w;
            } else {
                sky += c;
                skyWeight += w;
            }
        }
        ground /= max(groundWeight, 0.0001);
    }
    vec3 result = vfx_reflection_fog(ground, pixel, ndc, position, dist, false);
    return skyWeight > 0.0 ? mix(result, vfx_reflection_fog(sky / skyWeight, pixel, ndc, position, dist, true), skyWeight) : result;
}

vec3 vfx_reflection_sky(vec3 direction, vec3 color, vec3 fogColor, float skyLight) {
    if (skyLight <= 0.0) {
        return color * 0.5;
    }
    vec3 sky = fogColor;
    if (ReflectSun.w > 0.5) {
        if (ReflectAtmo[1].w > 0.5) {
            sky = vfx_sky_lut(VfxSkyLut, direction, ReflectSun.xy, VFX_SKY_LUT_AIR);
        } else {
            sky = realisticTonemap(realisticSky(atmosphereUnpack(ReflectSun, ReflectFactors, ReflectSky, ReflectAtmo[0], ReflectAtmo[1], ReflectAtmo[2],
                    ReflectAtmo[3], ReflectAtmo[4], ReflectAtmo[5], ReflectAtmo[6]), direction));
        }
    }
    return mix(color * 0.5, sky, skyLight);
}

vec3 vfx_reflection(vec3 color, vec3 pos, vec3 normal, vec3 fogColor, vec3 tint, vec2 uv, vec2 lm, mat4 viewProj) {
    bool water = vfx_is_water(tint, uv);
    float strength = water ? ReflectParams.z : ReflectParams.w;
    if (strength <= 0.0 || !water && !vfx_is_ice(uv)) {
        return color;
    }
    mat4 unproj = vfx_inverse_view_proj(viewProj);
    vec3 camera = unproj[2].xyz / unproj[2].w;
    float surfaceDist = length(pos - camera);
    vec3 incident = (pos - camera) / max(surfaceDist, 0.0001);
    vec3 facing = faceforward(normal, incident, normal);
    if (water && facing.y < -0.5) {
        return color;
    }
    float cosView = clamp(-dot(facing, incident), 0.0, 1.0);
    float grazing = max(exp(-3.6 * cosView) * 1.0281 - 0.0281, 0.0);
    float blend = mix(0.15, 1.0, grazing) * (water ? 1.0 : 0.7) * strength;
    vec3 bounce = reflect(incident, facing);
    vec4 mirror = vec4(0.0);
    if (WaterParams.z > 0.5) {
        bool fullMatrix = LookExtra.w < 0.5;
        vec3 origin = pos + facing * 0.03;
        vec3 clipOrigin = (viewProj * vec4(origin, 1.0)).xyw;
        vec3 clipDir = (viewProj * vec4(bounce, 0.0)).xyw;
        float farInv = (WaterParams.y > 0.5 ? 0.0 : -unproj[2][3]) + unproj[3][3];
        float reach = 100000.0;
        if (clipDir.z < 0.0) {
            reach = (clipOrigin.z - 0.06) / -clipDir.z;
        } else if (farInv > 0.000001) {
            reach = (1.0 / farInv - clipOrigin.z) / max(clipDir.z, 0.000001);
        }
        vec4 bound = vec4(1.2, 1.1, 1.2, 1.1);
        vec4 grow = vec4(clipDir.xy, -clipDir.xy) - bound * clipDir.z;
        vec4 room = bound * clipOrigin.z + vec4(-clipOrigin.xy, clipOrigin.xy);
        vec4 exits = mix(vec4(100000.0), room / max(grow, vec4(0.000001)), greaterThan(grow, vec4(0.0)));
        reach = min(reach, min(min(exits.x, exits.y), min(exits.z, exits.w)));
        int budget = int(ReflectParams.x);
        int halvings = int(ReflectParams.y);
        float pixel = 2.0 / float(textureSize(VfxSceneDepth, 0).y);
        float span = 0.1 + surfaceDist * 0.02;
        float lo = 0.0;
        float hi = -1.0;
        float shell = 0.0;
        float hitBehind = 0.0;
        float hitDepth = 0.0;
        vec2 hitUv = vec2(0.0);
        int halved = 0;
        for (int i = 0; i < 38; i++) {
            bool bisect = hi > 0.0;
            if (i >= budget || bisect && halved >= halvings || !bisect && lo >= reach) {
                break;
            }
            float probe = bisect ? lo + span : min(lo + span, reach);
            vec3 c = fullMatrix ? (viewProj * vec4(origin + bounce * probe, 1.0)).xyw : clipOrigin + clipDir * probe;
            vec2 screen = c.xy / c.z * 0.5 + 0.5;
            float depth = textureLod(VfxSceneDepth, screen, 0.0).r;
            float behind = -100000.0;
            if (depth > 0.0) {
                float zn = WaterParams.y > 0.5 ? depth : depth * 2.0 - 1.0;
                float sceneW = fullMatrix ? 1.0 / (unproj * vec4(screen * 2.0 - 1.0, zn, 1.0)).w : 1.0 / max(zn * unproj[2][3] + unproj[3][3], 0.000001);
                behind = c.z - sceneW;
            }
            float contact = c.z * pixel;
            if (bisect) {
                if (behind > -contact && behind < shell) {
                    hi = probe;
                    hitUv = screen;
                    hitDepth = depth;
                    hitBehind = behind;
                } else {
                    lo = probe;
                }
                span *= 0.5;
                halved++;
                continue;
            }
            float thickness = abs(clipDir.z) * (probe - lo) * 1.5 + 0.4 + c.z * 0.015;
            if (behind > -contact && behind < thickness) {
                hi = probe;
                hitUv = screen;
                hitDepth = depth;
                hitBehind = behind;
                shell = thickness;
                span = (probe - lo) * 0.5;
            } else {
                if (behind > 0.0 || behind <= -2.0 * thickness) {
                    span *= 2.0;
                }
                lo = probe;
            }
        }
        if (hi > 0.0 && hitBehind < 0.6 + 0.02 * (clipOrigin.z + clipDir.z * hi) + abs(clipDir.z) * (hi - lo) * 2.0) {
            vec2 edge = abs(hitUv - 0.5);
            float fade = (1.0 - smoothstep(0.46, 0.6, edge.x)) * (1.0 - smoothstep(0.32, 0.55, edge.y));
            fade *= clamp((length(origin + bounce * hi - camera) - surfaceDist) * 0.33333 + 1.0, 0.0, 1.0);
            if (fade > 0.001) {
                mirror = vec4(vfx_reflection_color(hitUv, hitDepth), fade);
            }
        }
    }
    float open = max(lm.y * 3.33333 - 2.33333, 0.0);
    open *= open;
    vec3 reflected = mirror.rgb;
    if (mirror.a < 1.0) {
        reflected = mix(vfx_reflection_sky(bounce, color, fogColor, open) + vfxWaterSpec * open, mirror.rgb, mirror.a);
    }
    return mix(color, reflected, blend);
}

#include <immersivevfx:vfx_shadow_block.glsl>

float vfx_surface_reach(vec2 xz) {
    return clamp((23.0 - length(xz)) / 7.0, 0.0, 1.0);
}

vec4 vfx_water_caustics(vec4 color, vec3 tint, vec2 uv, vec3 pos, float skyLight, mat4 viewProj) {
    float depthT = texelFetch(VfxSceneDepth, ivec2(gl_FragCoord.xy), 0).r;
    vec3 floorPos = vfx_unproject(vfx_inverse_view_proj(viewProj), vec3(gl_FragCoord.xy / vec2(textureSize(VfxSceneDepth, 0)), depthT));
    vec3 floorNormal = cross(dFdx(floorPos), dFdy(floorPos));
    if (WaterParams.w > 0.0 || WaterParams.z < 0.5 || WaterCaustic.w <= 0.0 || depthT <= 0.0 || !vfx_is_water(tint, uv)) {
        return color;
    }
    float below = pos.y - floorPos.y;
    if (below <= 0.0 || dot(floorNormal, floorNormal) < 1.0e-12) {
        return color;
    }
    vec3 normal = normalize(floorNormal);
    if (dot(normal, floorPos) > 0.0) {
        normal = -normal;
    }
    float depth = below + 0.11;
    float fade = pow(max(1.0 - depth / 28.0, 0.0), 1.4);
    float floorSky = clamp(skyLight * 15.0 - floor(depth), 0.0, 15.0);
    float facing = smoothstep(0.0, 0.3, dot(normal, ShadowLight.xyz));
    float strength = min(1.0, WaterCaustic.w * fade * (0.45 + 0.55 * floorSky / 15.0) * 1.25) * 0.5 * facing * vfx_surface_reach(floorPos.xz);
    if (strength <= 0.002) {
        return color;
    }
    float a = clamp(color.a, 0.05, 1.0);
    float c = vfx_caustic(floorPos.xz + HandGrade.zw, ShadowLight.xyz, below, HandWater.w);
    return vec4(color.rgb + WaterCaustic.rgb * strength * c * (1.0 - a) / a, color.a);
}

float vfxCastShade = 0.0;

float vfx_shade_fraction(float shade) {
    return ShadowLight.w > 0.00001 ? clamp(shade / ShadowLight.w, 0.0, 1.0) : 0.0;
}

float vfx_shadow_boost(float shade, float weight) {
    return 1.0 - 0.5 * LookExtra.y * vfx_shade_fraction(shade) * clamp(weight, 0.0, 1.0);
}

vec4 vfx_shadow_light(vec4 lit, vec4 shaded, float shade, float skyWeight, float upness) {
    if (ShadowSun.w < 0.5) {
        vec3 luma = vec3(0.2126, 0.7152, 0.0722);
        vec4 result = mix(lit, shaded, shade);
        result.rgb *= vfx_shadow_boost(min(vfxCastShade, shade), (1.0 - dot(shaded.rgb, luma) / max(dot(lit.rgb, luma), 0.001)) * 5.0);
        return result;
    }
    vec3 total = ShadowSun.rgb + ShadowAmbient.rgb;
    float norm = max(dot(total, vec3(0.2126, 0.7152, 0.0722)), 0.0001);
    vec3 scene = max(ShadowSun.rgb * (1.0 - vfx_shade_fraction(shade)) + ShadowAmbient.rgb, vec3(0.0)) / norm;
    vec3 light = mix(vec3(1.0), pow(scene, vec3(1.0 / 2.2)), clamp(skyWeight, 0.0, 1.0)) * vfx_shadow_boost(min(vfxCastShade, shade), skyWeight);
    return lit * vec4(light, 1.0);
}

vec4 vfx_shadow_light(vec4 lit, vec4 shaded, float shade, float skyWeight) {
    return vfx_shadow_light(lit, shaded, shade, skyWeight, 1.0);
}

float vfx_vanilla_unshade(vec3 normal) {
    vec3 a = abs(normal);
    if (a.y > 0.99) {
        return normal.y > 0.0 ? 1.0 : 2.0;
    }
    if (a.z > 0.99) {
        return 1.25;
    }
    if (a.x > 0.99) {
        return 1.6667;
    }
    return 1.0;
}

float vfx_mesh_unshade(vec3 normal) {
    return ShadowSun.w > 0.5 ? 1.0 : vfx_vanilla_unshade(normal);
}

float vfx_water_face(vec3 normal) {
    return ShadowSun.w > 0.5 ? 1.0 / vfx_vanilla_unshade(normal) : 1.0;
}

float vfx_vanilla_unshade(vec3 normal, float shade) {
    if (ShadowSun.w < -0.5) {
        return 1.0;
    }
    return mix(1.0, vfx_vanilla_unshade(normal), 1.0 - vfx_shade_fraction(shade));
}

bool vfxBelowSurface = true;
bool vfxFoliageLight = false;
bool vfxBodyLight = false;
vec3 vfxBelowPos = vec3(0.0);
float vfx_water_foliage_visibility(vec3 pos, vec3 normal, float skyLight);

void vfx_water_shadow(vec3 pos, bool foliage) {
    if (WaterParams.w > 0.0) {
        vfxBelowSurface = pos.y < WaterParams.w;
        vfxFoliageLight = foliage;
        vfxBelowPos = pos;
    }
}

vec3 vfx_linear_to_srgb(vec3 c) {
    return mix(1.055 * pow(max(c, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055, 12.92 * c, lessThan(c, vec3(0.0031308)));
}

void vfx_water_below(vec3 textured, vec3 tint, vec3 pos) {
    vec3 texel = textured / max(tint, vec3(0.001));
    if (WaterLook.x < 0.5) {
        vec3 water = textured;
        if (WaterParams.x > 0.5) {
            water = tint;
            water.g = max(water.g, 0.39);
            water = sqrt(water) * vec3(1.0, 0.85, 0.8) * 0.375;
            water *= clamp(dot(texel, vec3(0.299, 0.587, 0.114)) / 0.62, 0.0, 2.0);
        }
        water = mix(vec3((water.r + water.g + water.b) / 3.0), water, 0.8) * 0.8;
        vfxBelowColor = clamp(water * WaterLook.y, 0.0, 1.0);
        vfxBelowActive = true;
        return;
    }
    vec3 glass = tint;
    glass.g = max(glass.g, 0.39);
    glass = glass * (2.0 - glass) * vec3(1.0, 0.85, 0.8);
    vec3 light = ShadowSun.rgb * max(0.4 - ShadowLight.y, 0.0) * 0.714 * WaterOrigin.w + ShadowAmbient.rgb;
    float fogDistance = length(pos) / max(WaterFogColor.a, 1.0);
    vec3 surface = mix(vfx_water_saturate(texel * texel * glass * light), WaterFogColor.rgb, 1.0 - exp(-fogDistance * fogDistance));
    vfxBelowColor = clamp(vfx_linear_to_srgb(vfx_tone_curve(pow(max(surface, vec3(0.0)), vec3(2.2)))), 0.0, 1.0);
    vfxBelowActive = true;
}

vec3 vfxGlint = vec3(0.0);

float vfx_glint_half(float sunTan, float NoL, float NoV, float VoL) {
    float halfCos = sqrt(max(0.5 + 0.5 * VoL, 0.000001));
    float axis = min((NoL + NoV) / (2.0 * halfCos), 1.0);
    float axisSin = sqrt(max(1.0 - axis * axis, 0.0));
    float lean = (NoL - axis * halfCos) / max(axisSin, 0.00001);
    float slide = min(atan(sunTan) * sqrt(max(1.0 - lean * lean, 0.0)) / (2.0 * halfCos), 0.5);
    float slideCos = cos(slide);
    if (axis >= slideCos) {
        return 1.0;
    }
    float best = axis * slideCos + axisSin * sin(slide);
    return best * best;
}

float vfx_glint_specular(vec3 normal, vec3 view, vec3 light, float NdotL, float smoothness, bool exact) {
    float matte = 1.0 - smoothness;
    float rough = 0.35 + 0.8 * matte * matte;
    float alpha2 = rough * rough;
    alpha2 *= alpha2;
    float NoV = max(-dot(normal, view), 0.0001);
    float VoL = -dot(view, light);
    float halfLight2 = max(0.5 + 0.5 * VoL, 0.0001);
    float NoH2 = exact ? vfx_glint_half(0.01, NdotL, NoV, VoL) : min((NdotL + NoV) * (NdotL + NoV) / (4.0 * halfLight2), 1.0);
    float lobe = NoH2 * (alpha2 - 1.0) + 1.0;
    float ndf = alpha2 / (3.141592653589793 * lobe * lobe);
    float edge = 1.0 - sqrt(halfLight2);
    float edge2 = edge * edge;
    float schlick = 0.05 + 0.95 * edge2 * edge2 * edge;
    float glint = ndf * schlick * smoothstep(0.0, 0.6, NdotL) / halfLight2;
    return glint * 8.0 / (glint + 8.0);
}

float vfx_glint_sun(float shade, float skyLight) {
    bool useMap = ShadowLight.w > 0.00001;
    return (useMap ? 1.0 - vfx_shade_fraction(shade) : pow(skyLight, 8.0)) * WaterOrigin.w;
}

vec3 vfx_glint_tint() {
    if (WaterParams.w <= 0.0) {
        return WaterGlint.rgb;
    }
    vec3 water = max(WaterTint.rgb, vec3(0.0));
    float peak = max(water.r, max(water.g, water.b));
    return peak > 0.0001 ? WaterGlint.rgb * mix(vec3(1.0), water / peak, 0.5) : WaterGlint.rgb;
}

float vfx_glint_amount(float sun) {
    return WaterParams.w > 0.0 ? pow(sun, 0.25) * 0.35 : sun;
}

void vfx_block_glint(sampler2D atlas, vec2 uv, vec3 texel, vec3 tint, vec3 pos, vec3 normal, float shade, float skyLight) {
    if (WaterGlint.w < 0.5) {
        return;
    }
    vec3 light = ShadowLight.xyz;
    vec3 view = normalize(pos);
    float NdotL = dot(normal, light);
    if (NdotL <= 0.0 || dot(normal, view) >= 0.0) {
        return;
    }
    float sun = vfx_glint_sun(shade, skyLight);
    if (WaterParams.w <= 0.0) {
        float open = skyLight * skyLight;
        open *= open;
        open *= open;
        sun *= open * open * smoothstep(0.0, 0.35, dot(view, light));
    }
    if (sun <= 0.0) {
        return;
    }
    vec3 luma = vec3(0.2126, 0.7152, 0.0722);
    vec3 t = mix(texel, textureLod(atlas, uv, 4.0).rgb, WaterLook.w);
    int material = int(mod(vfx_atlas_value(uv), 8.0) + 0.5);
    if (material > 0 && material < 7) {
        float smoothness;
        float mult;
        if (material == 1 || material == 3) {
            float red2 = t.r * t.r;
            float factor = mix(0.75, 1.0, red2 * red2);
            smoothness = material == 1 ? pow(t.g, 16.0) * 2.0 : (1.0 - pow(t.g, 64.0) * 0.3) * 0.4;
            mult = 2.0 / factor;
            sun *= factor;
        } else if (material == 2) {
            smoothness = pow(t.r, 10.0);
            mult = 2.0;
        } else if (material == 4) {
            float g2 = t.g * t.g;
            float factor = min(g2 * 1.5, 1.0);
            smoothness = g2 * t.g;
            mult = factor * factor * 3.5;
        } else {
            float factor = t.g * t.g;
            if (material == 6) {
                factor = min(factor * 1.38, 1.0);
            }
            smoothness = 1.0 - 0.5 * factor;
            mult = factor * factor * 3.5;
        }
        vfxGlint = vfx_glint_amount(sun) * vfx_glint_specular(normal, view, light, NdotL, min(smoothness, 1.0), true) * mult * vfx_glint_tint();
        return;
    }
    float brightness = clamp(dot(t, luma) * min(dot(tint, luma), 1.0), 0.0, 1.0);
    float map = brightness * brightness;
    float specular = vfx_glint_specular(normal, view, light, NdotL, map * 0.65, false) * map * 2.0;
    float boost = 1.0 + 0.5 * smoothstep(0.5, 0.85, brightness);
    vfxGlint = vfx_glint_amount(sun) * specular / (1.0 + specular) * boost * vfx_glint_tint();
}

void vfx_water_surface_glint(vec3 texel, vec3 mean, vec3 pos, vec3 normal, float shade, float skyLight) {
    vec3 light = ShadowLight.xyz;
    vec3 view = normalize(pos);
    float NdotL = dot(normal, light);
    if (NdotL <= 0.0 || dot(normal, view) >= 0.0) {
        return;
    }
    float sun = vfx_glint_sun(shade, skyLight);
    if (sun <= 0.0) {
        return;
    }
    vec3 t = mix(texel, mean, WaterLook.w);
    float fresnel = clamp(1.0 + dot(normal, view), 0.0, 1.0);
    float power = dot(t, t) * 0.4;
    power *= power;
    power *= power;
    float mult = min(power, 0.5) * (16.0 - 15.0 * fresnel * fresnel) * WaterLook.z;
    float specular = vfx_glint_specular(normal, view, light, NdotL, 0.5, true) * mult;
    vfxGlint = vfx_glint_amount(sun) * specular * vfx_glint_tint();
    vfxWaterSpec = sun * specular * WaterGlint.rgb;
}

vec3 vfx_water_plain_grade(vec3 color, vec3 pos, bool selfLit) {
    if (vfx_water_realistic() && pos.y < WaterParams.w && !selfLit) {
        return vfx_water_block_grade(color);
    }
    return color;
}

vec3 vfx_glint_add(vec3 lit) {
    if (vfxGlint.r + vfxGlint.g + vfxGlint.b <= 0.0) {
        return lit;
    }
    if (WaterParams.w > 0.0) {
        return lit + vfxGlint;
    }
    return pow(pow(max(lit, vec3(0.0)), vec3(2.2)) + vfxGlint, vec3(1.0 / 2.2));
}

vec3 vfx_glint_display(vec3 color) {
    if (vfxGlint.r + vfxGlint.g + vfxGlint.b <= 0.0) {
        return color;
    }
    if (WaterParams.w <= 0.0) {
        return clamp(vfx_glint_add(color), 0.0, 1.0);
    }
    vec3 c = clamp(color, 0.0, 1.0);
    vec3 linear = mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
    vec3 lit = pow(vfx_tone_inverse(linear), vec3(1.0 / 2.2)) + vfxGlint;
    return clamp(vfx_linear_to_srgb(vfx_tone_curve(pow(lit, vec3(2.2)))), 0.0, 1.0);
}

vec3 vfx_enhanced_color(vec3 albedo, vec2 lm, vec3 normal, float shade, bool selfLit) {
    float bright = ShadowAmbient.w;
    float ym = lm.y * lm.y * (3.0 - 2.0 * lm.y);
    float x4 = lm.x * lm.x * lm.x * lm.x;
    float xm = lm.x > 0.0 ? pow(x4 * x4 * (3.8 - 0.6 * bright) + lm.x * (1.8 + 0.6 * bright), 2.25) : 0.0;
    vec3 block = xm * vec3(0.1775, 0.104, 0.077);
    if (vfx_water_realistic() && vfxFoliageLight) {
        block = lm.x * lm.x * lm.x * 10.0 * vec3(0.1775, 0.104, 0.077);
    } else if (selfLit) {
        block = min(block, vec3(1.44));
    }
    bool plainFace = !(vfx_water_realistic() && vfxFoliageLight);
    float e2 = normal.x * normal.x;
    vec3 sun = ShadowSun.rgb * (plainFace ? 1.0 + e2 * 0.75 : 1.0);
    float lm2 = lm.y * lm.y;
    vec3 skyOpen = vec3(1.0);
    bool inWater = vfx_water_realistic();
    float inverseSky = 1.0 - lm.y;
    float strength = 2.5 + 5.5 * (inWater ? lm.y - lm.y * inverseSky * inverseSky : lm.y * sqrt(lm.y)) + 2.0 * lm2;
    vec3 ambient = ShadowAmbient.rgb;
    if (inWater) {
        if (plainFace) {
            float north = abs(normal.z);
            ambient = mix(ambient, sun, 0.05 * north * lm2);
            sun *= 1.0 + pow(max(ReflectFactors.z, 0.0), 20.0) * (north * north * 0.8 - e2 * 0.2);
        }
        if (vfxBelowSurface) {
            vec3 waterColor = pow(0.401 * WaterTint.rgb * vec3(0.6, 0.8, 1.1), vec3(0.75)) * 0.5;
            skyOpen = pow(waterColor * strength, vec3(mix(1.5, 0.5, lm2 * lm2)));
        }
    } else if (lm.y < 0.9999) {
        skyOpen = mix(vec3(pow(0.06 * strength, mix(2.0, 0.5, lm2 * lm2))), vec3(1.0), smoothstep(0.86, 1.0, lm.y));
    }
    float sunShade = WaterParams.w > 0.0 && WaterTint.a < 0.5 ? 0.0 : shade;
    float castShade = inWater ? sunShade : min(vfxCastShade, sunShade);
    float sunAmount = inWater
            ? (vfxFoliageLight && WaterTint.a > 0.5 ? vfx_water_foliage_visibility(vfxBelowPos, normal, lm.y) : 1.0 - vfx_shade_fraction(sunShade)) * WaterOrigin.w
            : max(ShadowLight.w - sunShade, 0.0);
    vec3 sunlit = sunAmount * skyOpen;
    vec3 scene = (sun * sunlit + ambient * (inWater ? mix(ym, ym * ym * ym, ReflectSky.w) : ym * (1.0 - 0.5 * castShade))) * vfx_shadow_boost(castShade, 1.0);
    vec3 minimum = max((0.005625 + bright * 0.043) * vec3(0.45, 0.475, 0.6) * (1.0 - ym), ShadowNight.rgb * ShadowNight.rgb);
    float direction = plainFace ? (0.75 + normal.y * 0.25) * (1.0 - 0.1 * e2) * (1.0 + 0.075 * abs(normal.z)) : 1.0;
    vec3 diffuse = sqrt(max(direction * direction * (block + scene * scene + minimum), vec3(0.0)));
    vec3 lit = max(albedo * diffuse, vec3(0.0));
    if (inWater && vfxBelowSurface && !selfLit && !vfxBodyLight) {
        lit = vfx_water_block_grade(lit);
    }
    lit = vfx_glint_add(lit);
    vec3 standard = clamp(lit * 1.25 / (1.0 + 0.25 * lit), 0.0, 1.0);
    vec3 linear = pow(lit, vec3(2.2));
    if (inWater && !selfLit) {
        return clamp(vfx_linear_to_srgb(vfx_tone_curve(linear)), 0.0, 1.0);
    }
    float low = 1.0 - smoothstep(0.0, 0.1, dot(linear, VFX_TONE_LUMA));
    vec3 mapped = mix(vfx_linear_to_srgb(vfx_tone_curve(linear)), lit, low * 0.5625);
    mapped = mix(mapped, vec3(dot(mapped, VFX_TONE_LUMA)), low * 0.25);
    return mix(standard, clamp(mapped, 0.0, 1.0), 0.8);
}

vec3 vfx_enhanced_color(vec3 albedo, vec2 lm, vec3 normal, float shade) {
    return vfx_enhanced_color(albedo, lm, normal, shade, false);
}

bool vfxHandGlow = false;

#ifdef VFX_HAND
vec3 vfx_hand_look(vec3 color, vec3 pos, vec3 normal, float shade, float skyLight) {
    float vfxHandNight = HeldLight.w > 0.0 ? 0.0 : LookExtra.x;
    vec3 c = clamp(color, 0.0, 1.0);
    if (WaterParams.w <= 0.0 || vfxHandGlow) {
        return clamp(vfx_screen_grade(c, HandGrade.x, vfxHandNight), 0.0, 1.0);
    }
    bool realistic = WaterLook.x > 0.5;
    vec3 encoded = mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
    vec3 scene = pow(vfx_tone_inverse(encoded), vec3(1.0 / 2.2));
    if (!realistic) {
        vec3 waterLight = sqrt(HandWater.rgb);
        waterLight /= max(dot(waterLight, vec3(0.2126, 0.7152, 0.0722)), 0.001);
        scene *= mix(vec3(1.0), waterLight, 0.5);
    }
    float above = max(WaterParams.w - pos.y, 0.0);
    if (above > 0.0 && HandGrade.y > 0.002) {
        float facing = smoothstep(0.0, 0.3, dot(normal, ShadowLight.xyz));
        float sun = facing * vfx_glint_sun(shade, skyLight);
        float depthFade = pow(max(1.0 - above / 28.0, 0.0), 1.4);
        vec3 base = scene;
        scene *= 1.0 - 0.34 * HandGrade.y * exp(-above / 63.0) * facing * (1.0 - sun);
        scene += base * HandWater.rgb * sun * HandGrade.y * depthFade * vfx_caustic(pos.xz + HandGrade.zw, ShadowLight.xyz, above, HandWater.w) * (realistic ? 1.875 : 1.5);
    }
    if (realistic) {
        scene *= vec3(0.80, 0.87, 0.97) * 0.85;
    }
    vec3 linear = pow(max(scene, vec3(0.0)), vec3(2.2));
    if (!realistic) {
        return clamp(vfx_night_grade(vfx_linear_to_srgb(vfx_tone_curve(linear)), vfxHandNight), 0.0, 1.0);
    }
    vec3 rec601 = vec3(0.299, 0.587, 0.114);
    vec3 display = clamp(vfx_tone_finish(vfx_linear_to_srgb(vfx_tone_curve(linear)), pow(linear, vec3(1.0 / 2.2)), dot(linear, rec601), rec601), 0.0, 1.0);
    return clamp(vfx_night_grade(display * 1.07 - (display.r + display.g + display.b) / 3.0 * 0.07, vfxHandNight), 0.0, 1.0);
}

vec3 vfx_hand_finish(vec3 color, vec3 pos, vec3 normal, float shade, float skyLight) {
    return vfx_user_grade(vfx_hand_look(color, pos, normal, shade, skyLight), GradeTone, GradeBalance, GradeLevels, GradeBandStrength, GradeBandHue);
}
#endif

vec3 vfx_face_normal(vec3 pos) {
    vec3 n = normalize(cross(dFdx(pos), dFdy(pos)));
    return dot(n, pos) > 0.0 ? -n : n;
}

vec3 vfx_texel_snap(vec3 pos, vec2 uv, vec2 atlasSize) {
    vec2 uvAcross = dFdx(uv);
    vec2 uvDown = dFdy(uv);
    vec3 posAcross = dFdx(pos);
    vec3 posDown = dFdy(pos);
    vec2 toCenter = (floor(uv * atlasSize) + 0.5) / atlasSize - uv;
    float area = uvAcross.x * uvDown.y - uvAcross.y * uvDown.x;
    bool solvable = abs(area) > 0.1 * length(uvAcross) * length(uvDown);
    vec2 screen = solvable ? vec2(toCenter.x * uvDown.y - toCenter.y * uvDown.x, uvAcross.x * toCenter.y - uvAcross.y * toCenter.x) / area : vec2(0.0);
    return pos + clamp(posAcross * screen.x + posDown * screen.y, -1.0, 1.0);
}

float vfx_shadow_lookup(sampler2D map, mat4 matrix, vec3 p, float spread) {
    vec3 shadowPos = (matrix * vec4(p, 1.0)).xyz;
    if (any(lessThanEqual(shadowPos, vec3(0.0))) || any(greaterThanEqual(shadowPos, vec3(1.0)))) {
        return 1.0;
    }
    float o = ShadowRange.x * 0.75 * spread;
    float depth = shadowPos.z + ShadowRange.z;
    float lit = step(textureLod(map, shadowPos.xy, 0.0).r, depth);
    if (ShadowSplit.w > 0.5) {
        return lit;
    }
    lit += step(textureLod(map, shadowPos.xy + vec2(o, 0.0), 0.0).r, depth);
    lit += step(textureLod(map, shadowPos.xy - vec2(o, 0.0), 0.0).r, depth);
    lit += step(textureLod(map, shadowPos.xy + vec2(0.0, o), 0.0).r, depth);
    lit += step(textureLod(map, shadowPos.xy - vec2(0.0, o), 0.0).r, depth);
    return lit * 0.2;
}

const vec2 VFX_FOLIAGE_TAPS[8] = vec2[](
    vec2(0.4619398, 0.1913417), vec2(0.3826834, 0.9238795), vec2(-0.1913417, 0.4619398), vec2(-0.9238795, 0.3826834),
    vec2(-0.4619398, -0.1913417), vec2(-0.3826834, -0.9238795), vec2(0.1913417, -0.4619398), vec2(0.9238795, -0.3826834));

float vfx_foliage_lookup(sampler2D map, mat4 matrix, vec3 p, float reach) {
    vec3 start = (matrix * vec4(p, 1.0)).xyz;
    vec3 stepPos = mat3(matrix) * ShadowLight.xyz * (0.06 * reach);
    vec3 end = start + stepPos * 7.0;
    vec3 low = min(start, end);
    vec3 high = max(start, end);
    float spread = ShadowRange.x * 4.0;
    float lit = 0.0;
    int taps = ShadowSplit.w > 0.5 ? 1 : 8;
    if (all(greaterThan(low, vec3(0.0))) && all(lessThan(high, vec3(1.0)))) {
        for (int i = 0; i < taps; i++) {
            vec3 shadowPos = start + stepPos * float(i);
            lit += step(textureLod(map, shadowPos.xy + VFX_FOLIAGE_TAPS[i] * spread, 0.0).r, shadowPos.z + ShadowRange.z);
        }
        return lit / float(taps);
    }
    for (int i = 0; i < taps; i++) {
        vec3 shadowPos = start + stepPos * float(i);
        if (any(lessThanEqual(shadowPos, vec3(0.0))) || any(greaterThanEqual(shadowPos, vec3(1.0)))) {
            lit += 1.0;
            continue;
        }
        lit += step(textureLod(map, shadowPos.xy + VFX_FOLIAGE_TAPS[i] * spread, 0.0).r, shadowPos.z + ShadowRange.z);
    }
    return lit / float(taps);
}

float vfx_water_foliage_lookup(sampler2D map, mat4 matrix, vec3 p) {
    vec3 shadowPos = (matrix * vec4(p, 1.0)).xyz;
    if (any(lessThanEqual(shadowPos, vec3(0.0))) || any(greaterThanEqual(shadowPos, vec3(1.0)))) {
        return 1.0;
    }
    float spread = ShadowRange.x * 4.0;
    float depth = shadowPos.z + ShadowRange.z;
    float lit = step(textureLod(map, shadowPos.xy, 0.0).r, depth);
    if (ShadowSplit.w > 0.5) {
        return lit;
    }
    lit += step(textureLod(map, shadowPos.xy + vec2(spread, 0.0), 0.0).r, depth);
    lit += step(textureLod(map, shadowPos.xy + vec2(0.0, spread), 0.0).r, depth);
    lit += step(textureLod(map, shadowPos.xy - vec2(spread, 0.0), 0.0).r, depth);
    lit += step(textureLod(map, shadowPos.xy - vec2(0.0, spread), 0.0).r, depth);
    return lit * 0.2;
}

float vfx_cascade_taps(sampler2D map, vec3 shadowPos, float o, float side) {
    float depth = shadowPos.z + ShadowRange.z;
    float lit = step(vfx_cascade_fetch(map, shadowPos.xy, side, ShadowSplit), depth);
    if (ShadowSplit.w > 0.5) {
        return lit;
    }
    lit += step(vfx_cascade_fetch(map, shadowPos.xy + vec2(o, 0.0), side, ShadowSplit), depth);
    lit += step(vfx_cascade_fetch(map, shadowPos.xy - vec2(o, 0.0), side, ShadowSplit), depth);
    lit += step(vfx_cascade_fetch(map, shadowPos.xy + vec2(0.0, o), side, ShadowSplit), depth);
    lit += step(vfx_cascade_fetch(map, shadowPos.xy - vec2(0.0, o), side, ShadowSplit), depth);
    return lit * 0.2;
}

float vfx_cascade_lookup(sampler2D map, mat4 innerMat, mat4 outerMat, vec3 p, float texels) {
    vec3 innerPos = (innerMat * vec4(p, 1.0)).xyz;
    float weight = vfx_cascade_outer(innerPos, ShadowSplit);
    float lit = 0.0;
    if (weight < 1.0) {
        lit = vfx_cascade_outside(innerPos) ? 1.0 : vfx_cascade_taps(map, innerPos, ShadowSplit.x * texels, 0.0);
    }
    if (weight > 0.0) {
        vec3 outerPos = (outerMat * vec4(p, 1.0)).xyz;
        lit = mix(lit, vfx_cascade_outside(outerPos) ? 1.0 : vfx_cascade_taps(map, outerPos, ShadowSplit.x * texels * 0.5, 0.5), weight);
    }
    return lit;
}

float vfx_cascade_march(sampler2D map, vec3 start, vec3 stepPos, float spread, float side) {
    vec3 end = start + stepPos * 7.0;
    vec3 low = min(start, end);
    vec3 high = max(start, end);
    float lit = 0.0;
    int taps = ShadowSplit.w > 0.5 ? 1 : 8;
    if (all(greaterThan(low, vec3(0.0))) && all(lessThan(high, vec3(1.0)))) {
        for (int i = 0; i < taps; i++) {
            vec3 shadowPos = start + stepPos * float(i);
            lit += step(vfx_cascade_fetch(map, shadowPos.xy + VFX_FOLIAGE_TAPS[i] * spread, side, ShadowSplit), shadowPos.z + ShadowRange.z);
        }
        return lit / float(taps);
    }
    for (int i = 0; i < taps; i++) {
        vec3 shadowPos = start + stepPos * float(i);
        if (vfx_cascade_outside(shadowPos)) {
            lit += 1.0;
            continue;
        }
        lit += step(vfx_cascade_fetch(map, shadowPos.xy + VFX_FOLIAGE_TAPS[i] * spread, side, ShadowSplit), shadowPos.z + ShadowRange.z);
    }
    return lit / float(taps);
}

float vfx_cascade_foliage(sampler2D map, mat4 innerMat, mat4 outerMat, vec3 p, float reach) {
    vec3 innerPos = (innerMat * vec4(p, 1.0)).xyz;
    float weight = vfx_cascade_outer(innerPos, ShadowSplit);
    float lit = 0.0;
    if (weight < 1.0) {
        lit = vfx_cascade_march(map, innerPos, mat3(innerMat) * ShadowLight.xyz * (0.06 * reach), ShadowSplit.x * 4.0, 0.0);
    }
    if (weight > 0.0) {
        vec3 outerPos = (outerMat * vec4(p, 1.0)).xyz;
        lit = mix(lit, vfx_cascade_march(map, outerPos, mat3(outerMat) * ShadowLight.xyz * (0.06 * reach), ShadowSplit.x * 2.0, 0.5), weight);
    }
    return lit;
}

float vfx_water_foliage_visibility(vec3 pos, vec3 normal, float skyLight) {
    float skyCurve = skyLight * skyLight * (3.0 - 2.0 * skyLight);
    vec3 origin = WaterOrigin.xzy;
    vec3 center = floor(pos + origin + normal * 0.01) - origin + 0.5;
    vec3 p = mix(center, pos, 0.5 + 0.5 * skyCurve);
    float visibility;
    #ifndef VFX_NO_CASCADES
    if (ShadowSplit.x > 0.0) {
        visibility = vfx_cascade_lookup(VfxShadowMap, ShadowMat, ShadowMatOuter, p, 4.0);
        if (ShadowRange.w < 0.999) {
            visibility = mix(vfx_cascade_lookup(VfxShadowMapPrev, ShadowMatPrev, ShadowMatOuterPrev, p, 4.0), visibility, ShadowRange.w);
        }
    } else
    #endif
    {
        visibility = vfx_water_foliage_lookup(VfxShadowMap, ShadowMat, p);
        if (ShadowRange.w < 0.999) {
            visibility = mix(vfx_water_foliage_lookup(VfxShadowMapPrev, ShadowMatPrev, p), visibility, ShadowRange.w);
        }
    }
    return visibility * mix(0.5, 1.0, smoothstep(0.0, 0.15, dot(normal, ShadowLight.xyz)));
}

float vfx_foliage_reach(vec3 pos, vec3 normal, float NdotL) {
    vec3 axis = step(vec3(0.99), abs(normal));
    if (NdotL > -0.001 || dot(axis, vec3(1.0)) < 0.5) {
        return 1.0;
    }
    vec3 inner = pos + WaterOrigin.xzy - normal * 0.01;
    float cell = dot(fract(inner), axis);
    float wall = (dot(normal, axis) > 0.0 ? cell : 1.0 - cell) + 0.01;
    if (wall > 0.1) {
        return 1.0;
    }
    return clamp(wall * 0.75 / (-NdotL * 0.42), 0.0, 1.0);
}

float vfx_shadow_amount(vec3 pos, vec3 snapped, vec3 normal, bool foliage) {
    vfxCastShade = 0.0;
    if (ShadowLight.w <= 0.0) {
        return 0.0;
    }
    float NdotL = dot(normal, ShadowLight.xyz);
    float direct = ShadowSun.w > 0.5 ? clamp((NdotL + 0.4) * 0.714, 0.0, 1.0) : clamp(NdotL * 2.5 + 0.35, 0.0, 1.0);
    if (foliage) {
        direct = 1.0;
    }
    float visibility = 1.0;
    if (direct > 0.001) {
        if (foliage) {
            float reach = vfx_foliage_reach(pos, normal, NdotL);
            #ifndef VFX_NO_CASCADES
            if (ShadowSplit.x > 0.0) {
                visibility = vfx_cascade_foliage(VfxShadowMap, ShadowMat, ShadowMatOuter, snapped, reach);
                if (ShadowRange.w < 0.999) {
                    visibility = mix(vfx_cascade_foliage(VfxShadowMapPrev, ShadowMatPrev, ShadowMatOuterPrev, snapped, reach), visibility, ShadowRange.w);
                }
            } else
            #endif
            {
                visibility = vfx_foliage_lookup(VfxShadowMap, ShadowMat, snapped, reach);
                if (ShadowRange.w < 0.999) {
                    visibility = mix(vfx_foliage_lookup(VfxShadowMapPrev, ShadowMatPrev, snapped, reach), visibility, ShadowRange.w);
                }
            }
        } else {
            float bias = (0.12 + 0.0008 * pow(dot(pos, pos), 0.75)) * (2.0 - 0.95 * max(NdotL, 0.0));
            vec3 p = snapped + normal * bias;
            #ifndef VFX_NO_CASCADES
            if (ShadowSplit.x > 0.0) {
                visibility = vfx_cascade_lookup(VfxShadowMap, ShadowMat, ShadowMatOuter, p, 0.75);
                if (ShadowRange.w < 0.999) {
                    visibility = mix(vfx_cascade_lookup(VfxShadowMapPrev, ShadowMatPrev, ShadowMatOuterPrev, p, 0.75), visibility, ShadowRange.w);
                }
            } else
            #endif
            {
                visibility = vfx_shadow_lookup(VfxShadowMap, ShadowMat, p, 1.0);
                if (ShadowRange.w < 0.999) {
                    visibility = mix(vfx_shadow_lookup(VfxShadowMapPrev, ShadowMatPrev, p, 1.0), visibility, ShadowRange.w);
                }
            }
        }
        float edge = max(max(abs(pos.x), abs(pos.z)), abs(pos.y));
        visibility = mix(visibility, 1.0, smoothstep(ShadowRange.y * 0.8, ShadowRange.y * 0.95, edge));
    }
    vfxCastShade = ShadowLight.w * (1.0 - visibility);
    return ShadowLight.w * (1.0 - visibility * direct);
}

#endif
