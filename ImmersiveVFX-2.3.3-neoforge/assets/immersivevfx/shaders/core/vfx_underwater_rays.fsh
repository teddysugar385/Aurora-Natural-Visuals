#version 330
#extension GL_ARB_separate_shader_objects : require

uniform sampler2D DepthSampler;
uniform sampler2D FrontDepth;
uniform sampler2D ReferenceNoise;
uniform sampler2D VfxShadowMap;
uniform sampler2D VfxShadowMapPrev;

layout(std140) uniform VfxUnderwater {
    mat4 WaterInvViewProj;
    mat4 WaterShadowMat;
    mat4 WaterShadowPrev;
    vec4 WaterLight;
    vec4 WaterFog;
    vec4 WaterParams;
    vec4 WaterView;
    vec4 WaterCamera;
    vec4 WaterSun;
    vec4 WaterVlColor;
    vec4 WaterVlDensity;
    vec4 WaterVlParams;
    vec4 WaterVlMult;
    vec4 WaterAir;
    vec4 WaterSurface;
    vec4 WaterSprite;
    vec4 WaterFinal;
    mat4 WaterShadowOuter;
    mat4 WaterShadowOuterPrev;
    vec4 WaterSplit;
};

#include <immersivevfx:vfx_shadow_cascade.glsl>

layout(location = 0) in vec2 texCoord;

layout(location = 0) out vec4 fragColor;

const float RAY_REACH = 128.0;
const vec3 SHAFT_TINT = vec3(0.20, 0.23, 0.28);
const vec2 BROAD_DRIFT = vec2(0.66, 0.38);
const vec2 FINE_DRIFT = vec2(-0.12, 0.17);
const float FRAME_STEP = 0.61803399;

vec3 unproject(vec2 uv, float depth) {
    vec4 world = WaterInvViewProj * vec4(uv * 2.0 - 1.0, WaterParams.y > 0.5 ? depth : depth * 2.0 - 1.0, 1.0);
    return world.xyz / world.w;
}

float rayLookup(sampler2D map, mat4 matrix, vec3 p) {
    vec3 pos = (matrix * vec4(p, 1.0)).xyz;
    if (any(lessThanEqual(pos, vec3(0.0))) || any(greaterThanEqual(pos, vec3(1.0)))) {
        return 1.0;
    }
    return step(textureLod(map, pos.xy, 0.0).r, pos.z + 0.0005);
}

float rayVisibility(vec3 p) {
    if (WaterView.y < 0.5) {
        return 1.0;
    }
    if (WaterSplit.x > 0.0) {
        float cascaded = vfx_cascade_point(VfxShadowMap, WaterShadowMat, WaterShadowOuter, p, 0.0005, WaterSplit);
        if (WaterCamera.w < 0.999) {
            cascaded = mix(vfx_cascade_point(VfxShadowMapPrev, WaterShadowPrev, WaterShadowOuterPrev, p, 0.0005, WaterSplit), cascaded, WaterCamera.w);
        }
        return cascaded;
    }
    float now = rayLookup(VfxShadowMap, WaterShadowMat, p);
    if (WaterCamera.w < 0.999) {
        now = mix(rayLookup(VfxShadowMapPrev, WaterShadowPrev, p), now, WaterCamera.w);
    }
    return now;
}

float columnDensity(vec2 column, float spread) {
    float broad = textureLod(ReferenceNoise, (column + BROAD_DRIFT * WaterFog.a) * 0.014, 0.0).g;
    float fine = textureLod(ReferenceNoise, (column + FINE_DRIFT * WaterFog.a) * 0.044, 0.0).g;
    float near = 1.0 - smoothstep(0.0, 72.0, spread);
    float level = 0.64 + 0.75 * near * (1.0 - near);
    return level * exp2((5.0 + 8.0 * near) * (mix(broad, fine, 0.45) - 0.6));
}

float reachWeight(float distance, float veil) {
    float eased = sin(1.5707963 * pow(clamp(distance / RAY_REACH, 0.0, 1.0), WaterVlParams.z));
    return eased * eased * distance * (RAY_REACH + veil) / ((distance + veil) * RAY_REACH);
}

float viewGain(vec3 dir, float sceneEnd, float far) {
    float day = WaterSun.w;
    float up = max(dir.y, 0.0);
    float lift = up * (2.0 - up);
    float up2 = up * up;
    float up8 = up2 * up2;
    up8 *= up8;
    float lean = mix(34.0 * up2 + 20.0 * up8, lift * lift, day);
    float reach = clamp(sceneEnd / far, 0.0, 1.0);
    float facing = clamp(dot(dir, WaterSun.xyz) * 0.5 + 0.5, 0.0, 1.0);
    float gain = mix(exp2(-lean * reach) * facing, 1.0, 0.42 * WaterVlMult.y);
    if (day < 0.5) {
        gain *= 0.8 * exp2(-1.5 * reach) + 0.38 * WaterVlMult.z;
    }
    return gain * WaterVlMult.x;
}

vec3 shaftLight(vec3 eye, vec3 dir, float waterEnd, float sceneEnd, bool sky, float jitter) {
    float far = max(WaterView.x, 1.0);
    float gain = viewGain(dir, sceneEnd, far);
    float reachEnd = min(sky ? RAY_REACH : sceneEnd, RAY_REACH);
    if (WaterSprite.y < 0.5) {
        reachEnd = min(reachEnd, waterEnd);
    }
    if (gain < 0.0001 || reachEnd <= 0.0) {
        return vec3(0.0);
    }
    float shadowReach = clamp(WaterVlParams.w, 1.0, RAY_REACH);
    float marchEnd = min(reachEnd, shadowReach);
    float spacing = max(WaterVlParams.y, 0.25);
    int maxSteps = max(int(WaterVlParams.x), 2);
    int steps = clamp(int(ceil(float(maxSteps) * pow(marchEnd / shadowReach, 1.0 / spacing))), 2, maxSteps);
    float veil = max(0.3 * WaterVlParams.w / float(maxSteps), 0.05);
    vec2 sunSlope = WaterSun.xz / max(WaterSun.y, 0.05);
    vec3 surfacePass = vec3(1.0);
    if (waterEnd < sceneEnd) {
        float graze = 1.0 - max(dir.y, 0.0);
        float graze2 = graze * graze;
        float enter = 0.98 * (1.0 - graze2 * graze2 * graze);
        float fade = pow(clamp(waterEnd / far, 0.0, 1.0), 3.5);
        surfacePass = mix(WaterAir.rgb * enter, vec3(1.0), fade);
    }
    vec3 airTint = exp2(WaterVlColor.w * (3.2 * log2(max(surfacePass, vec3(0.001))) + 4.6));
    vec3 sum = vec3(0.0);
    float last = 0.0;
    float lastWeight = 0.0;
    for (int k = 1; k <= steps; k++) {
        float bound = marchEnd * pow(float(k) / float(steps), spacing);
        float weight = reachWeight(bound, veil);
        float at = mix(last, bound, jitter);
        vec3 p = eye + dir * at;
        float depthBelow = WaterParams.x - p.y;
        vec3 local;
        if (depthBelow > 0.0) {
            vec2 column = p.xz + sunSlope * depthBelow;
            local = WaterVlDensity.rgb * columnDensity(column + WaterCamera.xz, length(column));
        } else {
            local = mix(vec3(1.0), airTint, WaterAir.a * smoothstep(0.0, 40.0, p.y));
        }
        local *= rayVisibility(p);
        if (at > waterEnd) {
            local *= surfacePass;
        }
        sum += local * (weight - lastWeight);
        last = bound;
        lastWeight = weight;
    }
    if (reachEnd > marchEnd) {
        float split = clamp(waterEnd, marchEnd, reachEnd);
        float splitWeight = reachWeight(split, veil);
        sum += WaterVlDensity.a * ((splitWeight - lastWeight) + (reachWeight(reachEnd, veil) - splitWeight) * surfacePass);
    }
    return max(sum * WaterVlColor.rgb * gain, vec3(0.0)) * SHAFT_TINT;
}

float visibleDepth(ivec2 pixel, vec2 uv) {
    float back = texelFetch(DepthSampler, pixel, 0).r;
    float front = texelFetch(FrontDepth, pixel, 0).r;
    if (front == back) {
        return back;
    }
    return WaterParams.x > 0.001 && abs(unproject(uv, front).y - WaterParams.x) < 0.15 ? back : front;
}

void main() {
    float depth = visibleDepth(ivec2(texCoord * vec2(textureSize(DepthSampler, 0))), texCoord);
    vec4 eyeClip = WaterInvViewProj * vec4(0.0, 0.0, 1.0, 0.0);
    vec3 eye = eyeClip.xyz / eyeClip.w;
    vec3 dir = normalize(unproject(texCoord, 0.5) - eye);
    bool sky = depth <= 0.0;
    float toSurface = WaterParams.x > 0.001 && dir.y > 0.001 ? WaterParams.x / dir.y : 1.0e6;
    float viewBack = sky ? 1.0e6 : length(unproject(texCoord, depth) - eye);
    float blue = texelFetch(ReferenceNoise, ivec2(gl_FragCoord.xy) % textureSize(ReferenceNoise, 0), 0).b;
    float jitter = fract(blue + FRAME_STEP * WaterSprite.x);
    fragColor = vec4(shaftLight(eye, dir, min(viewBack, toSurface), viewBack, sky, jitter), min(viewBack, 2048.0));
}
