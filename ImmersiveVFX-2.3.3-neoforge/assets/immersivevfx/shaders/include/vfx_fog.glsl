#ifndef IMMERSIVEVFX_FOG_GLSL
#define IMMERSIVEVFX_FOG_GLSL

float linearFog(float distance, float start, float end) {
    if (distance <= start) {
        return 0.0;
    }
    if (distance >= end) {
        return 1.0;
    }
    return (distance - start) / (end - start);
}

float atmosphericAltitude(float altitude, float range) {
    float factor = 1.0 - clamp(altitude - 63.1, 0.0, range) / range;
    return factor * factor;
}

float atmosphericAmount(vec3 position, float dist, float cameraY, float eyeBrightness, float rainFactor, float renderDistance, bool near,
                        float atmDistance, float heavy, out float altitudeFactorRaw) {
    float rainFactor2 = rainFactor * rainFactor;
    float invRainFactor = 1.0 - rainFactor;
    float altitudeRange = near ? 90.0 : 60.0;
    float fog;
    if (near) {
        fog = 1.0 - exp2(-max(dist - 40.0, 0.0) * (0.4 + 0.4 * rainFactor) / atmDistance);
    } else {
        float renDisFactor = min(1.0, 192.0 / renderDistance) * 100.0 / atmDistance;
        fog = 1.0 - exp(-pow(dist * (0.001 - 0.0007 * rainFactor), 2.0 - rainFactor2) * dist * renDisFactor);
    }
    float rawFog = fog;
    altitudeFactorRaw = atmosphericAltitude(position.y + cameraY, altitudeRange);
    float altitudeFactor = altitudeFactorRaw * 0.9 + 0.1;
    if (near) {
        float fog2 = fog * fog;
        altitudeFactor = mix(altitudeFactor, 1.0, fog2 * fog2);
    }
    fog *= 0.95 - 0.1 - 0.15 * invRainFactor;
    float cameraAltitudeFactor = atmosphericAltitude(cameraY + 0.25 * altitudeRange, altitudeRange);
    altitudeFactor = mix(altitudeFactor, 1.0, 0.8 * cameraAltitudeFactor);
    altitudeFactor *= 1.0 - 0.5 * cameraAltitudeFactor * invRainFactor;
    float caveFactor = clamp(1.0 - cameraY / 61.9, 0.0, 1.0 - eyeBrightness);
    float indoor = (0.2 + 0.8 * sqrt2(eyeBrightness)) * (1.0 - caveFactor);
    fog *= indoor;
    fog *= altitudeFactor;
    return mix(fog, rawFog * 0.97 * indoor, heavy);
}

vec3 biomeLit(vec3 reference) {
    vec3 luma = vec3(0.2126, 0.7152, 0.0722);
    return VFX_FOG_BIOME * clamp(dot(reference, luma) / max(dot(VFX_FOG_BIOME, luma), 0.02), 0.35, 1.25);
}

vec3 dynamicSky(vec3 color, vec3 dir) {
    float tint = VFX_FOG_EXTRA.x;
    if (tint <= 0.0) {
        return color;
    }
    float heavy = VFX_FOG_EXTRA.y;
    float band = 1.0 - smoothstep(-0.02, mix(0.12, 0.35, heavy), dir.y);
    return mix(color, biomeLit(color), tint * band * mix(0.55, 0.97, heavy) * 0.85);
}

vec3 groundFog(ivec2 pixel, vec2 ndc, vec3 own) {
    if (VFX_FOG_PARAMS.z < 0.5) {
        return VFX_FOG_VANILLA;
    }
    float height = float(textureSize(VFX_FOG_SKY, 0).y);
    float horizon = -(VFX_FOG_HORIZON.x * ndc.x + VFX_FOG_HORIZON.z + VFX_FOG_HORIZON.w) / max(VFX_FOG_HORIZON.y, 0.00001);
    float row = (horizon * 0.5 + 0.5 - 0.03) * height;
    if (float(pixel.y) <= row) {
        return own;
    }
    if (row < 0.0) {
        return VFX_FOG_VANILLA;
    }
    int spacing = max(int(0.02 * height), 1);
    vec3 first = texelFetch(VFX_FOG_SKY, ivec2(pixel.x, int(row)), 0).rgb;
    vec3 second = texelFetch(VFX_FOG_SKY, ivec2(pixel.x, max(int(row) - spacing, 0)), 0).rgb;
    vec3 third = texelFetch(VFX_FOG_SKY, ivec2(pixel.x, max(int(row) - 2 * spacing, 0)), 0).rgb;
    vec3 ground = max(min(first, second), min(max(first, second), third));
    return mix(VFX_FOG_VANILLA, ground, clamp(row / (0.04 * height), 0.0, 1.0));
}

float vanillaAmount(float dist, float cylindrical) {
    return max(linearFog(dist, VFX_FOG_LIMITS.z, VFX_FOG_LIMITS.w), linearFog(cylindrical, VFX_FOG_SUN.z, VFX_FOG_BASE.w)) * VFX_FOG_LIMITS.y;
}

float borderAmount(float cylindrical, float renderDistance, bool lod) {
    float border = cylindrical / max(renderDistance, VFX_FOG_LIMITS.x);
    border *= border;
    border *= border;
    if (!lod) {
        border *= border;
        border *= border;
    }
    return clamp((1.0 - exp(-3.0 * border)) / 0.95, 0.0, 1.0);
}

vec3 fogged(vec3 color, vec3 position, float dist, float cylindrical, float vanillaFog, vec3 dir, vec3 background, bool realistic, float renderDistance, float cameraY,
           float eyeBrightness) {
    vec3 result = vanillaFog > 0.0 ? clamp(color + vanillaFog * (background - VFX_FOG_VANILLA), 0.0, 1.0) : clamp(color, 0.0, 1.0);
    bool atmospheric = VFX_FOG_PARAMS.x > 0.5;
    if (!realistic) {
        float hazeDist = dist * VFX_FOG_PARAMS.w;
        if (atmospheric && hazeDist > 40.0) {
            float hazeAltitude;
            float haze = atmosphericAmount(position, hazeDist, cameraY, eyeBrightness, VFX_FOG_PARAMS.y, renderDistance, true, 50.0, VFX_FOG_EXTRA.y, hazeAltitude);
            result = mix(result, VFX_FOG_VANILLA, clamp(haze, 0.0, 1.0));
        }
        return result;
    }
    float rainFactor = VFX_FOG_SKY_RAIN.w;
    float VdotS = dot(dir, vec3(VFX_FOG_SUN.xy, 0.0));
    bool lod = VFX_FOG_LIMITS.x > renderDistance + 16.0;
    bool near = lod || atmospheric;
    float altitudeFactorRaw = 0.0;
    float fogDist = atmospheric ? dist * VFX_FOG_PARAMS.w : dist;
    float fog = near && fogDist <= 40.0 ? 0.0 : atmosphericAmount(position, fogDist, cameraY, eyeBrightness, rainFactor, renderDistance, near, atmospheric ? 50.0 : max(VFX_FOG_SUN.w, 1.0),
                                  atmospheric ? VFX_FOG_EXTRA.y : 0.0, altitudeFactorRaw);
    if (fog > 0.0) {
        Atmosphere colors = VFX_FOG_A;
        float altitudeFactorRaw2 = altitudeFactorRaw * altitudeFactorRaw;
        float nightFogMult = 2.5 - 0.625 * max(altitudeFactorRaw2 * altitudeFactorRaw2, rainFactor);
        float sunVisibility2 = colors.sunVisibility * colors.sunVisibility;
        float dayNightFogBlend = pow(1.0 - colors.nightFactor, 4.0 - VdotS - 2.5 * sunVisibility2);
        vec3 dayFog = colors.dayDown * (0.9 + 0.3 * colors.noonFactor);
        if (near) {
            dayFog += colors.dayUp * 0.2 * sqrt1(colors.noonFactor);
        }
        vec3 atmosphericColor = mix(colors.nightUp * (nightFogMult - dayNightFogBlend * nightFogMult), dayFog, dayNightFogBlend);
        vec3 realisticFog = realisticTonemap(atmosphericColor);
        vec3 fogColor = mix(realisticFog, biomeLit(realisticFog), VFX_FOG_EXTRA.x * 0.85);
        result = mix(result, fogColor, clamp(fog, 0.0, 1.0));
    }
    float border = VFX_FOG_EXTRA.w > 0.5 ? 0.0 : borderAmount(cylindrical, renderDistance, lod);
    return border >= 0.0009765625 ? mix(result, background, border) : result;
}

vec3 vfx_fog_apply(inout vec3 color, bool sky, ivec2 pixel, vec2 ndc, vec3 position, float dist, vec3 dir, bool realistic, float renderDistance, float cameraY,
                   float eyeBrightness) {
    float cylindrical = sky ? 0.0 : max(length(position.xz), abs(position.y));
    float vanillaFog = sky ? 0.0 : vanillaAmount(dist, cylindrical);
    bool wantBackground = !sky && vanillaFog > 0.0;
    if (!sky && realistic && !wantBackground && VFX_FOG_EXTRA.w < 0.5) {
        wantBackground = borderAmount(cylindrical, renderDistance, VFX_FOG_LIMITS.x > renderDistance + 16.0) >= 0.0009765625;
    }
    vec3 background = wantBackground ? texelFetch(VFX_FOG_SKY, pixel, 0).rgb : vec3(0.0);
    if (realistic) {
        if (sky || wantBackground) {
            float below = cameraY < 180.0 ? smoothstep(0.02, -0.02, dir.y) : 0.0;
            if (below > 0.0) {
                vec3 lowBase;
                if (VFX_FOG_LUT > 0.5) {
                    lowBase = vfx_sky_lut(VfxSkyLut, dir, VFX_FOG_SUN.xy, VFX_SKY_LUT_FOG);
                } else {
                    lowBase = realisticTonemap(realisticSky(VFX_FOG_A, dir));
                }
                vec3 lowSky = mix(lowBase, VFX_FOG_LOW, VFX_FOG_EXTRA.z);
                background = mix(background, lowSky, below);
                if (sky) {
                    color = mix(color, lowSky, below);
                }
            }
        }
    }
    if (wantBackground && !realistic) {
        background = groundFog(pixel, ndc, background);
    }
    if (realistic) {
        if (sky) {
            color = dynamicSky(color, dir);
        } else if (wantBackground) {
            background = dynamicSky(background, dir);
        }
    }
    return sky ? color : fogged(color, position, dist, cylindrical, vanillaFog, dir, background, realistic, renderDistance, cameraY, eyeBrightness);
}

#endif
