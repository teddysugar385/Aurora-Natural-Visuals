#version 330
#extension GL_ARB_separate_shader_objects : require

#define VFX_GRASS_FRAGMENT
#define VFX_SWAY
#define VFX_WIND_TABLE_PASS
#include <immersivevfx:vfx_grass.glsl>

layout(location = 0) out vec4 fragColor;

void main() {
    vec2 plant = floor(GrassCamera.xz) + (floor(gl_FragCoord.xy) - 64.0) + 0.5;
    float fade = vfx_sway_fade(plant);
    fragColor = vec4(fade <= 0.0 ? 0.0 : vfx_grass_gust(plant), fade, 0.0, 1.0);
}
