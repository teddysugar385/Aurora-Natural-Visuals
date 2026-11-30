#version 330
#extension GL_ARB_separate_shader_objects : require

#include <immersivevfx:vfx_shadow.glsl>
#include <immersivevfx:vfx_grass.glsl>
#ifdef VFX_LIGHT
#include <immersivevfx:vfx_colored_light.glsl>
#endif

uniform sampler2D GpuGrassSprite;

layout(location = 0) in vec2 vfxGrassUv;
layout(location = 1) flat in vec3 vfxGrassBase;
layout(location = 2) flat in vec3 vfxGrassTintColor;
layout(location = 3) flat in vec2 vfxGrassLm;
layout(location = 4) flat in vec4 vfxGrassLit;
layout(location = 5) flat in vec4 vfxGrassShaded;
layout(location = 6) flat in float vfxGrassVariant;
layout(location = 7) in vec3 vfxPos;
layout(location = 8) flat in vec3 vfxGrassShadow;

layout(location = 0) out vec4 fragColor;

const float VFX_SPRITES = 4.0;
const float VFX_SHEET_WIDTH = 64.0;
const float VFX_SPRITE_SIZE = 16.0;

void main() {
    vec2 uv = vfxGrassUv;
    if (GrassKinds.w > 0.5) {
        float wind = vfxGrassShadow.x;
        float fromBottom = VFX_SPRITE_SIZE - 1.0 - floor(uv.y * VFX_SPRITE_SIZE);
        float bend = pow(clamp(fromBottom / 12.0, 0.0, 1.0), 0.7);
        uv.x -= round(3.0 * bend * wind) / VFX_SHEET_WIDTH;
        if (floor(uv.x * VFX_SPRITES) != vfxGrassVariant) {
            discard;
        }
    }
    vec4 sprite = textureLod(GpuGrassSprite, uv, 0.0);
    if (sprite.a < 0.5) {
        discard;
    }
    float shade = vfxGrassShadow.y;
    vfxCastShade = vfxGrassShadow.z;
    vec4 color = vec4(sprite.rgb * vfxGrassTintColor, 1.0);
    if (ShadowSun.w > 0.5) {
        vfx_water_shadow(vfxPos, false);
        color.rgb = vfx_enhanced_color(color.rgb, vfxGrassLm, vec3(0.0, 1.0, 0.0), shade, false);
    } else {
        color *= vfx_shadow_light(vfxGrassLit, vfxGrassShaded, shade, 0.0, 1.0);
        color.rgb = vfx_water_plain_grade(color.rgb, vfxPos, false);
    }
    #ifdef VFX_LIGHT
    color.rgb = vfx_colored_light(color.rgb, vfxPos, vec3(0.0, 1.0, 0.0));
    #endif
    fragColor = vec4(color.rgb, 0.5);
}
