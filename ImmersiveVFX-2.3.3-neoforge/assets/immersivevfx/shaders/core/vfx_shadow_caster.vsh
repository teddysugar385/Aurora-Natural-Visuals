#version 330
#extension GL_ARB_separate_shader_objects : require

#include <minecraft:globals.glsl>
#include <minecraft:projection.glsl>
#include <minecraft:terrainglobals.glsl>
#include <minecraft:chunksection.glsl>

layout(location = 0) in vec3 Position;
layout(location = 1) in vec4 Color;
layout(location = 2) in vec2 UV0;
layout(location = 3) in ivec2 UV2;

layout(location = 0) out vec2 texCoord0;
#ifdef VFX_SOLID_LEAVES
layout(location = 1) flat out float casterLeaf;
#endif

void main() {
    vec3 pos = Position + (ChunkPosition - CameraBlockPos) + CameraOffset;
    gl_Position = ProjMat * ModelViewMat * vec4(pos, 1.0);
    texCoord0 = UV0;
#ifdef VFX_SOLID_LEAVES
    int material = (UV2.y >> 8) & 255;
    int ext = (UV2.x >> 8) & 255;
    casterLeaf = (material & 128) == 0 && (ext & 15) == 3 ? 1.0 : 0.0;
#endif
}
