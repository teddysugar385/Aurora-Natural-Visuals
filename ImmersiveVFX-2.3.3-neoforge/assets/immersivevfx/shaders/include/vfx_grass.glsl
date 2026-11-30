#ifndef IMMERSIVEVFX_GRASS_GLSL
#define IMMERSIVEVFX_GRASS_GLSL

layout(std140) uniform VfxGrass {
    vec4 GrassUv[512];
    vec4 GrassWind;
    vec4 GrassCamera;
    vec4 GrassKinds;
    vec4 GrassSway;
};

float vfx_grass_kind(uint material, uint ext) {
    uint m = material & 255u;
    if ((m & 192u) != 192u) {
        return 0.0;
    }
    return float(((m & 7u) | ((m >> 4u) & 3u) << 3u | (ext & 15u) << 5u) + 1u);
}

float vfx_sway_kind(uint material, uint ext) {
    uint kind = ext & 15u;
    if ((material & 128u) != 0u || kind == 0u) {
        return 0.0;
    }
    return (kind == 3u ? GrassSway.y : GrassSway.x) > 0.5 ? float(kind) : 0.0;
}

#if defined(VFX_GRASS_FRAGMENT) && !defined(VFX_GRASS_WIND)
#define VFX_GRASS_WIND
#endif

#ifdef VFX_GRASS_WIND
#if defined(VFX_SWAY) && !defined(VFX_GRASS_NOISE)
#define VFX_GRASS_NOISE
#endif
#ifdef VFX_GRASS_NOISE
uniform sampler2D VfxGrassNoise;
#endif

float vfx_grass_hash(vec2 cell) {
    vec3 p = fract(vec3(cell.xyx) * 0.1031);
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}

float vfx_grass_noise(vec2 p) {
    vec2 cell = floor(p);
    vec2 f = p - cell;
    vec2 s = f * f * (3.0 - 2.0 * f);
    float low = mix(vfx_grass_hash(cell), vfx_grass_hash(cell + vec2(1.0, 0.0)), s.x);
    float high = mix(vfx_grass_hash(cell + vec2(0.0, 1.0)), vfx_grass_hash(cell + vec2(1.0, 1.0)), s.x);
    return mix(low, high, s.y);
}

#ifdef VFX_GRASS_NOISE
vec2 vfx_grass_lattice(vec2 p) {
    vec2 cell = floor(p);
    vec2 f = p - cell;
    vec2 s = f * f * (3.0 - 2.0 * f);
    return textureLod(VfxGrassNoise, (mod(cell, 256.0) + s + 0.5) / 256.0, 0.0).rg;
}
#endif

#ifdef VFX_SWAY
float vfx_sway_fade(vec2 cell) {
    vec2 offset = cell - GrassCamera.xz;
    float distance2 = dot(offset, offset);
    if (GrassSway.w <= 0.0 || distance2 <= GrassSway.z * GrassSway.z) {
        return 1.0;
    }
    return 1.0 - smoothstep(GrassSway.z, GrassSway.w, sqrt(distance2));
}
#endif

float vfx_grass_gust(vec2 plant) {
    vec2 wave = plant - vec2(0.8, 0.6) * GrassWind.x * 0.28;
    #ifdef VFX_GRASS_NOISE
    if (GrassWind.z > 0.5) {
        float gust = vfx_grass_lattice(wave / 8.0).x * 2.0 - 1.0;
        float slow = vfx_grass_lattice(wave / 19.0 + 13.7).y * 2.0 - 1.0;
        return (gust * 0.72 + slow * 0.28) * (1.0 + 0.8 * GrassWind.y);
    }
    #endif
    float gust = vfx_grass_noise(wave / 8.0) * 2.0 - 1.0;
    float slow = vfx_grass_noise(wave / 19.0 + 13.7) * 2.0 - 1.0;
    return (gust * 0.72 + slow * 0.28) * (1.0 + 0.8 * GrassWind.y);
}

#if defined(VFX_SWAY) && !defined(VFX_WIND_TABLE_PASS)
uniform sampler2D VfxGrassWind;
#endif

float vfx_grass_wind(vec2 center, float sky) {
    float shelter = floor(clamp(sky * 3.0, 0.0, 1.0) * 4.0 + 0.5) * 0.25;
    if (shelter <= 0.0) {
        return 0.0;
    }
    vec2 plant = floor(center + GrassCamera.xz) + 0.5;
    #if defined(VFX_SWAY) && !defined(VFX_WIND_TABLE_PASS)
    if (GrassWind.w > 0.5) {
        ivec2 slot = ivec2(floor(plant) - floor(GrassCamera.xz)) + 64;
        if (slot.x >= 0 && slot.y >= 0 && slot.x < 128 && slot.y < 128) {
            vec2 entry = texelFetch(VfxGrassWind, slot, 0).rg;
            shelter *= entry.g;
            return shelter <= 0.0 ? 0.0 : entry.r * shelter;
        }
    }
    #endif
    #ifdef VFX_SWAY
    shelter *= vfx_sway_fade(plant);
    if (shelter <= 0.0) {
        return 0.0;
    }
    #endif
    return vfx_grass_gust(plant) * shelter;
}
#endif

#ifdef VFX_GRASS_FRAGMENT
bool vfx_grass_uv(vec2 uv, int kind, float sky, vec3 pos, vec2 texel, out vec2 moved) {
    vec4 rect = GrassUv[kind];
    int part = kind < int(GrassKinds.x) ? 0 : kind < int(GrassKinds.y) ? 1 : 2;
    vec2 size = (rect.zw - rect.xy) / texel;
    vec2 local = (uv - rect.xy) / texel;
    float across = local.x / size.x;
    vec2 acrossGrad = vec2(dFdx(across), dFdy(across));
    float k = (0.5 - across) / max(dot(acrossGrad, acrossGrad), 1.0e-20);
    float wind = vfx_grass_wind(pos.xz + dFdx(pos.xz) * (acrossGrad.x * k) + dFdy(pos.xz) * (acrossGrad.y * k), sky);
    bool tall = part != 0;
    float rows = tall ? size.y * 2.0 : size.y;
    float fromTop = floor(local.y) + (part == 1 ? size.y : 0.0);
    float height = clamp(1.0 - fromTop / max(rows - 1.0, 1.0), 0.0, 1.0);
    float bend = pow(height, tall ? 0.7 : 0.35);
    float scale = size.x / 16.0;
    float sway = round((tall ? 8.0 : 5.0) * scale * bend * wind);
    float sag = round((tall ? 3.0 : 2.0) * scale * bend * abs(wind));
    vec2 shifted = vec2(local.x - sway, local.y - sag);
    if (part == 1) {
        shifted.y = max(shifted.y, 0.0);
    }
    if (shifted.x < 0.0 || shifted.x >= size.x || shifted.y < 0.0 || shifted.y >= size.y) {
        return false;
    }
    moved = rect.xy + shifted * texel;
    return true;
}

bool vfx_sway_uv(vec2 uv, int kind, vec2 corner, float sky, vec3 pos, vec2 texel, out vec2 moved) {
    vec2 gradU = vec2(dFdx(corner.x), dFdy(corner.x));
    vec2 gradV = vec2(dFdx(corner.y), dFdy(corner.y));
    float invU = 1.0 / max(dot(gradU, gradU), 1.0e-20);
    float invV = 1.0 / max(dot(gradV, gradV), 1.0e-20);
    vec2 uvU = vec2(dFdx(uv.x), dFdy(uv.x));
    vec2 uvV = vec2(dFdx(uv.y), dFdy(uv.y));
    vec2 size = max(round(abs(vec2(dot(uvU, gradU) * invU, dot(uvV, gradV) * invV)) / texel), vec2(1.0));
    vec2 local = min(corner * size, size - vec2(0.001));
    float scale = size.x / 16.0;
    vec2 shifted;
    float cu = (0.5 - corner.x) * invU;
    if (kind == 2 || kind == 3) {
        float cv = (0.5 - corner.y) * invV;
        vec3 cell = floor(pos + dFdx(pos) * (gradU.x * cu + gradV.x * cv) + dFdy(pos) * (gradU.y * cu + gradV.y * cv) + GrassCamera.xyz + 0.25);
        float wave = sin(dot(cell, vec3(1.3, 0.7, 1.7)) + GrassWind.x * 0.1 + floor(local.y) * 0.6) * (1.0 + 0.8 * GrassWind.y);
        #ifdef VFX_SWAY
        wave *= vfx_sway_fade(cell.xz + 0.5);
        #endif
        float sway = round(wave * (kind == 3 ? 0.8 : 1.4) * scale);
        float wrapped = local.x - sway;
        shifted = vec2(wrapped < 0.0 ? wrapped + size.x : (wrapped >= size.x ? wrapped - size.x : wrapped), local.y);
    } else {
        float wind = vfx_grass_wind(pos.xz + dFdx(pos.xz) * (gradU.x * cu) + dFdy(pos.xz) * (gradU.y * cu), sky);
        bool tall = kind >= 4;
        float rows = tall ? size.y * 2.0 : size.y;
        float fromTop = floor(local.y) + (kind == 4 ? size.y : 0.0);
        float height = clamp(1.0 - fromTop / max(rows - 1.0, 1.0), 0.0, 1.0);
        float bend = pow(height, tall ? 0.7 : 0.35);
        float sway = round((tall ? 5.0 : 3.0) * scale * bend * wind);
        float sag = round((tall ? 2.0 : 1.0) * scale * bend * abs(wind));
        shifted = vec2(local.x - sway, local.y - sag);
        if (kind == 4) {
            shifted.y = max(shifted.y, 0.0);
        }
        if (shifted.x < 0.0 || shifted.x >= size.x || shifted.y < 0.0 || shifted.y >= size.y) {
            return false;
        }
    }
    moved = uv + (shifted - local) * texel;
    return true;
}
#endif

#endif
