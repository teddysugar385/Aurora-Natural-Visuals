#version 330
#extension GL_ARB_separate_shader_objects : require

uniform sampler2D Sampler0;
uniform sampler2D ReferenceNoise;

layout(std140) uniform VfxUnderwaterTemporal {
    mat4 TemporalInvViewProj;
    mat4 TemporalPrevViewProj;
    vec4 TemporalCamera;
    vec4 TemporalView;
};

layout(location = 0) in vec2 texCoord;

layout(location = 0) out vec4 fragColor;

vec3 sceneAt(vec2 uv) {
    return textureLod(Sampler0, uv, 0.0).rgb;
}

void main() {
    float wave = dot(texCoord, vec2(23.0, 26.0)) + TemporalView.z * 2.9;
    vec2 uv = texCoord + vec2(0.0007, 0.00065) * sin(wave);
    vec2 step = vec2(1.0 / float(textureSize(Sampler0, 0).x), 0.0);
    vec3 center = sceneAt(uv);
    vec3 around = (sceneAt(uv + step) + sceneAt(uv - step) + sceneAt(uv + step.yx) + sceneAt(uv - step.yx)) * 0.25;
    vec3 color = center + (center - around) * 0.25;
    vec2 offCenter = uv - 0.5;
    color *= mix(1.0 - dot(offCenter, offCenter), 1.0, dot(color, vec3(0.299, 0.587, 0.114)));
    float grain = textureLod(ReferenceNoise, gl_FragCoord.xy * 0.0078125, 0.0).b;
    color += vec3(grain * 0.0078 - 0.00195);
    fragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
