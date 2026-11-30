#ifndef IMMERSIVEVFX_SHADOW_CASCADE_GLSL
#define IMMERSIVEVFX_SHADOW_CASCADE_GLSL

float vfx_cascade_outer(vec3 innerPos, vec4 split) {
    vec2 offset = abs(innerPos.xy - 0.5);
    return 1.0 - smoothstep(split.y, split.y + split.z, 0.5 - max(offset.x, offset.y));
}

bool vfx_cascade_outside(vec3 pos) {
    return any(lessThanEqual(pos, vec3(0.0))) || any(greaterThanEqual(pos, vec3(1.0)));
}

float vfx_cascade_fetch(sampler2D map, vec2 local, float side, vec4 split) {
    float edge = 0.5 * split.x;
    return textureLod(map, vec2(clamp(local.x, edge, 1.0 - edge) * 0.5 + side, local.y), 0.0).r;
}

float vfx_cascade_point(sampler2D map, mat4 innerMat, mat4 outerMat, vec3 p, float bias, vec4 split) {
    vec3 innerPos = (innerMat * vec4(p, 1.0)).xyz;
    float weight = vfx_cascade_outer(innerPos, split);
    float lit = 0.0;
    if (weight < 1.0) {
        lit = vfx_cascade_outside(innerPos) ? 1.0 : step(vfx_cascade_fetch(map, innerPos.xy, 0.0, split), innerPos.z + bias);
    }
    if (weight > 0.0) {
        vec3 outerPos = (outerMat * vec4(p, 1.0)).xyz;
        lit = mix(lit, vfx_cascade_outside(outerPos) ? 1.0 : step(vfx_cascade_fetch(map, outerPos.xy, 0.5, split), outerPos.z + bias), weight);
    }
    return lit;
}

#endif
