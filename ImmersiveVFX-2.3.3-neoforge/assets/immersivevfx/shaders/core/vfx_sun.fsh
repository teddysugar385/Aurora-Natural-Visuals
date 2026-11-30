#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:dynamictransforms.glsl>
#include <immersivevfx:vfx_realistic.glsl>

uniform sampler2D Sampler0;

layout(location = 0) in vec2 texCoord0;
layout(location = 1) in vec2 sunLocal;

layout(location = 0) out vec4 fragColor;

void main() {
    vec4 color = texture(Sampler0, texCoord0);
    if (color.a == 0.0) {
        discard;
    }
    float warmth = ModelOffset.x;
    float quad = ModelOffset.y;
    float away = ModelOffset.z;
    float alpha = color.a * ColorModulator.a;
    Atmosphere a = atmosphere();
    vec2 s = a.sunDir.xy;
    vec3 dir = normalize(vec3(away * s.x - quad * sunLocal.y * s.y, away * s.y + quad * sunLocal.y * s.x, quad * sunLocal.x));
    float horizon = clamp((dir.y + 0.1) * 10.0, 0.0, 1.0);
    horizon *= horizon;
    horizon = horizon * horizon * (3.0 - 2.0 * horizon);
    float mask = pow(dot(color.rgb, color.rgb) * 0.45, 6.0 - 5.0 * a.rainFactor);
    vec3 sun = mask * 4.5 * (0.25 + 0.75 * a.sunVisibility * a.sunVisibility + 0.5 * a.noonFactor) * horizon
            * mix(vec3(1.1, 0.55, 0.0), vec3(0.35), 0.75 * a.rainFactor) * alpha;
    vec3 sky = realisticSky(a, dir);
    vec3 light = max(realisticTonemap(sky + sun) - realisticTonemap(sky), vec3(0.0));
    fragColor = vec4(mix(color.rgb * alpha, light, warmth), 0.0);
}
