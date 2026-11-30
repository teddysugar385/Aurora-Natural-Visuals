#version 330
#extension GL_ARB_separate_shader_objects : require

uniform sampler2D Sampler0;
uniform sampler2D History;
uniform sampler2D DepthSampler;
uniform sampler2D FrontDepth;

layout(std140) uniform VfxUnderwaterTemporal {
    mat4 TemporalInvViewProj;
    mat4 TemporalPrevViewProj;
    vec4 TemporalCamera;
    vec4 TemporalView;
};

layout(location = 0) in vec2 texCoord;

layout(location = 0) out vec4 fragColor;

const float historySharpness = 0.7;
const float clipGamma = 1.5;
const float keepStill = 0.9;
const float keepMoving = 0.7;
const float keepFloor = 0.35;
const float settleShift = 0.55;
const float edgeRelease = 0.3;
const float edgeDepthGap = 0.09;
const float cameraStepFull = 0.05;

vec4 cardinalWeights(float t) {
    float t2 = t * t;
    float t3 = t2 * t;
    float hold = 2.0 * t3 - 3.0 * t2 + 1.0;
    float rise = t3 - 2.0 * t2 + t;
    float fall = t3 - t2;
    return vec4(-historySharpness * rise, hold - historySharpness * fall, 1.0 - hold + historySharpness * rise, historySharpness * fall);
}

void splineAxis(float coord, float size, out vec3 taps, out vec3 weights) {
    float anchor = floor(coord - 0.5);
    vec4 w = cardinalWeights(coord - 0.5 - anchor);
    float inner = w.y + w.z;
    taps = (anchor + vec3(-0.5, 0.5 + w.z / inner, 2.5)) / size;
    weights = vec3(w.x, inner, w.w);
}

vec3 sampleHistory(vec2 uv, vec2 size) {
    vec3 tapX;
    vec3 weightX;
    vec3 tapY;
    vec3 weightY;
    splineAxis(uv.x * size.x, size.x, tapX, weightX);
    splineAxis(uv.y * size.y, size.y, tapY, weightY);
    vec3 sum = textureLod(History, vec2(tapX.y, tapY.y), 0.0).rgb * (weightX.y * weightY.y);
    sum += textureLod(History, vec2(tapX.x, tapY.y), 0.0).rgb * (weightX.x * weightY.y);
    sum += textureLod(History, vec2(tapX.z, tapY.y), 0.0).rgb * (weightX.z * weightY.y);
    sum += textureLod(History, vec2(tapX.y, tapY.x), 0.0).rgb * (weightX.y * weightY.x);
    sum += textureLod(History, vec2(tapX.y, tapY.z), 0.0).rgb * (weightX.y * weightY.z);
    return sum / (weightX.y + weightY.y - weightX.y * weightY.y);
}

vec3 clipTowards(vec3 colour, vec3 anchor, vec3 low, vec3 high) {
    vec3 offset = colour - anchor;
    vec3 room = max(mix(anchor - low, high - anchor, step(0.0, offset)), vec3(0.00001));
    vec3 ratio = abs(offset) / room;
    float reach = max(ratio.x, max(ratio.y, ratio.z));
    return reach > 1.0 ? anchor + offset / reach : colour;
}

vec3 unproject(vec2 uv, float depth) {
    vec4 world = TemporalInvViewProj * vec4(uv * 2.0 - 1.0, TemporalView.y > 0.5 ? depth : depth * 2.0 - 1.0, 1.0);
    return world.xyz / world.w;
}

float visibleDepth(ivec2 pixel, vec2 uv) {
    float back = texelFetch(DepthSampler, pixel, 0).r;
    float front = texelFetch(FrontDepth, pixel, 0).r;
    if (front == back) {
        return back;
    }
    return TemporalView.w > 0.001 && abs(unproject(uv, front).y - TemporalView.w) < 0.15 ? back : front;
}

float linearDepth(ivec2 pixel, vec2 view, vec3 eye) {
    float depth = visibleDepth(pixel, (vec2(pixel) + 0.5) / view);
    if (depth <= 0.0) {
        return 1.0;
    }
    float t = min(length(unproject((vec2(pixel) + 0.5) / view, depth) - eye) / max(TemporalView.x, 1.0), 1.0);
    return 2.0 * t / (1.0 + t);
}

void main() {
    vec2 size = vec2(textureSize(Sampler0, 0));
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    vec3 current = texelFetch(Sampler0, pixel, 0).rgb;
    if (TemporalCamera.w < 0.5) {
        fragColor = vec4(current, 1.0);
        return;
    }
    vec4 eyeHomogeneous = TemporalInvViewProj * vec4(0.0, 0.0, 1.0, 0.0);
    vec3 eye = eyeHomogeneous.xyz / eyeHomogeneous.w;
    float sceneDepth = visibleDepth(pixel, texCoord);
    vec3 worldPoint = sceneDepth <= 0.0
            ? eye + normalize(unproject(texCoord, 0.5) - eye) * max(TemporalView.x, 1.0)
            : unproject(texCoord, sceneDepth);
    vec4 lastClip = TemporalPrevViewProj * vec4(worldPoint + TemporalCamera.xyz, 1.0);
    vec2 lastUv = lastClip.xy / lastClip.w * 0.5 + 0.5;

    vec3 history = sampleHistory(lastUv, size);
    if (all(equal(history, vec3(0.0))) || any(isnan(history))) {
        fragColor = vec4(current, 1.0);
        return;
    }

    float centreDepth = linearDepth(pixel, size, eye);
    ivec2 lastPixel = ivec2(size) - 1;
    vec3 low = current;
    vec3 high = current;
    vec3 sum = current;
    vec3 sumSquares = current * current;
    float depthGap = 0.0;
    for (int dy = -1; dy <= 1; dy++) {
        for (int dx = -1; dx <= 1; dx++) {
            if (dx == 0 && dy == 0) {
                continue;
            }
            ivec2 neighbour = clamp(pixel + ivec2(dx, dy), ivec2(0), lastPixel);
            depthGap = max(depthGap, abs(linearDepth(neighbour, size, eye) - centreDepth));
            vec3 tapColour = texelFetch(Sampler0, neighbour, 0).rgb;
            low = min(low, tapColour);
            high = max(high, tapColour);
            sum += tapColour;
            sumSquares += tapColour * tapColour;
        }
    }
    vec3 mean = sum / 9.0;
    vec3 spread = sqrt(max(sumSquares / 9.0 - mean * mean, vec3(0.0))) * clipGamma;
    vec3 boxLow = min(max(mean - spread, low), current);
    vec3 boxHigh = max(min(mean + spread, high), current);
    history = clipTowards(history, mean, boxLow, boxHigh);

    float stillness = 1.0 - smoothstep(0.0, settleShift, length((texCoord - lastUv) * size));
    float travel = clamp(length(TemporalCamera.xyz) / cameraStepFull, 0.0, 1.0);
    float depthBreak = step(edgeDepthGap, depthGap);
    float keep = max(mix(keepMoving, keepStill, stillness) - edgeRelease * travel * depthBreak, keepFloor);
    bool onScreen = all(greaterThan(lastUv, vec2(0.0))) && all(lessThan(lastUv, vec2(1.0)));

    fragColor = vec4(mix(current, history, onScreen ? keep : 0.0), 1.0);
}
