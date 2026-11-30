#ifndef IMMERSIVEVFX_SHADOW_BLOCK_GLSL
#define IMMERSIVEVFX_SHADOW_BLOCK_GLSL

layout(std140) uniform VfxShadow {
    mat4 ShadowMat;
    mat4 ShadowMatPrev;
    vec4 ShadowLight;
    vec4 ShadowRange;
    vec4 ShadowSun;
    vec4 ShadowAmbient;
    mat4 ShadowMatOuter;
    mat4 ShadowMatOuterPrev;
    vec4 ShadowSplit;
    vec4 ShadowNight;
};

#endif
