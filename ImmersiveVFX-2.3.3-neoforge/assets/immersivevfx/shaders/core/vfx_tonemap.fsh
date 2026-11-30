#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:dynamictransforms.glsl>
#include <immersivevfx:vfx_night_grade.glsl>
#include <immersivevfx:vfx_grade.glsl>

layout(std140) uniform VfxGrade {
    vec4 GradeTone;
    vec4 GradeBalance;
    vec4 GradeLevels;
    vec4 GradeBandStrength;
    vec4 GradeBandHue;
};

uniform sampler2D Sampler0;

layout(location = 0) in vec2 texCoord;

layout(location = 0) out vec4 fragColor;

void main() {
    vec3 color = texelFetch(Sampler0, ivec2(gl_FragCoord.xy), 0).rgb;
    float night = ColorModulator.y;
    if (night > 0.0 && ModelOffset.z > 0.5) {
        vec3 view = normalize(vec3((texCoord * 2.0 - 1.0) * TextureMat[0].xy, -1.0));
        vec3 sunView = normalize(vec3(ModelOffset.xy, -1.0));
        float disc = smoothstep(TextureMat[0].w, TextureMat[0].z, dot(view, sunView));
        float white = smoothstep(0.6, 0.9, min(color.r, min(color.g, color.b)));
        night *= 1.0 - disc * white;
    }
    vec3 graded = clamp(vfx_screen_grade(color, ColorModulator.x, night), 0.0, 1.0);
    fragColor = vec4(vfx_user_grade(graded, GradeTone, GradeBalance, GradeLevels, GradeBandStrength, GradeBandHue), 1.0);
}
