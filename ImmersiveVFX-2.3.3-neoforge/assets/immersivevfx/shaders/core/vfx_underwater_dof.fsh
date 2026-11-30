#version 330
#extension GL_ARB_separate_shader_objects : require

uniform sampler2D Sampler0;
uniform sampler2D Sampler1;
uniform sampler2D DepthSampler;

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
};

layout(location = 0) in vec2 texCoord;

layout(location = 0) out vec4 fragColor;

const int TAPS = 18;
const mat2 TURN = mat2(-0.7373689, 0.6754903, -0.6754903, -0.7373689);

vec3 unproject(vec2 uv, float depth) {
    vec4 world = WaterInvViewProj * vec4(uv * 2.0 - 1.0, WaterParams.y > 0.5 ? depth : depth * 2.0 - 1.0, 1.0);
    return world.xyz / world.w;
}

vec3 blurTap(vec2 uv, float coarse) {
    vec4 sharp = textureLod(Sampler0, uv, 0.0);
    vec4 soft = textureLod(Sampler1, uv, 0.0);
    return mix(sharp.rgb / max(sharp.a, 1.0), soft.rgb / max(soft.a, 1.0), coarse);
}

void main() {
    ivec2 pixel = ivec2(gl_FragCoord.xy);
    vec4 center = texelFetch(Sampler0, pixel, 0);
    fragColor = center;
    float depth = texelFetch(DepthSampler, pixel, 0).r;
    vec4 eye = WaterInvViewProj * vec4(0.0, 0.0, 1.0, 0.0);
    float range = depth <= 0.0 ? 1.0e6 : length(unproject(texCoord, depth) - eye.xyz / eye.w);
    float blur = clamp((range - 6.0) * 0.00192, 0.0, 0.192);
    blur *= inversesqrt(blur * blur + 0.1);
    vec2 size = vec2(textureSize(Sampler0, 0));
    if (blur * max(size.x, size.y) <= 2.0) {
        return;
    }
    float coarse = clamp(log2(size.x * blur * 0.00234375), 0.0, 1.0);
    vec2 reach = vec2(1.0, size.x / size.y) * (blur * 0.005185);
    vec2 dir = vec2(1.0, 0.0);
    vec3 total = vec3(0.0);
    for (int i = 0; i < TAPS; i++) {
        total += blurTap(texCoord + reach * dir * sqrt((float(i) + 0.5) / float(TAPS)), coarse);
        dir = TURN * dir;
    }
    fragColor = vec4(total * (center.a / float(TAPS)), center.a);
}
