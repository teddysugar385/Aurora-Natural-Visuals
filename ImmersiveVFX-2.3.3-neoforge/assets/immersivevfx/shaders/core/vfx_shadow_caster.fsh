#version 330
#extension GL_ARB_separate_shader_objects : require

uniform sampler2D Sampler0;

layout(location = 0) in vec2 texCoord0;
#ifdef VFX_SOLID_LEAVES
layout(location = 1) flat in float casterLeaf;
#endif

layout(location = 0) out vec4 fragColor;

void main() {
#ifdef VFX_SOLID_LEAVES
    if (casterLeaf > 0.5) {
        fragColor = vec4(1.0);
        return;
    }
#endif
    if (textureLod(Sampler0, texCoord0, 0.0).a < 0.1) {
        discard;
    }
    fragColor = vec4(1.0);
}
