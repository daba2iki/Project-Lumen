/* Project Lumen — Shadow map sampler & IGN-rotated 4-tap PCF lookup.
   Include ONLY in passes that sample shadowtex1 (after settings, scene_uniforms, common). */
#ifndef LUMEN_SHADOW_GLSL
#define LUMEN_SHADOW_GLSL

/* shadowtex1 holds opaque + cutout depth only, so sunlight passes cleanly
   through clear water and glass onto riverbeds, seagrass, and interiors
   while roofs/overhangs/leaves still cast full shadows. */
uniform sampler2D shadowtex1;

/* Canonical shadow lookup with shadow-frustum early exit and Weierstrass
   rational quarter-circle IGN rotation (zero sin/cos/sqrt). */
float lumen_shadow(vec3 clipPos, float zBias, vec2 px)
{
    float dist = length(clipPos.xy);
    float factor = (1.0 - SHADOW_DISTORT_BIAS) + dist * SHADOW_DISTORT_BIAS;
    vec2 uv = (clipPos.xy / factor) * 0.5 + 0.5;
    vec2 edge = min(uv, vec2(1.0) - uv);
    float minEdge = min(edge.x, edge.y);
    if (minEdge <= 0.0) return 1.0;

    float fragD = (clipPos.z * 0.25) * 0.5 + 0.5 - zBias * (0.25 + factor * 0.35);
    float u = lumen_ign(px);
    float t = u * (0.78 + 0.22 * u);
    float t2 = t * t;
    vec2 rot = vec2(1.0 - t2, 2.0 * t) * (1.0 / (1.0 + t2));
    vec2 texel = vec2(1.0 / float(SHADOW_MAP_SIZE)) * SHADOW_RADIUS;
    vec2 o1 = rot * texel;
    vec2 o2 = vec2(rot.y, -rot.x) * texel;

    float lit = step(fragD, texture2D(shadowtex1, uv + o1).r)
              + step(fragD, texture2D(shadowtex1, uv - o1).r);
    #if SHADOW_PCF_TAPS == 4
    lit = (lit
         + step(fragD, texture2D(shadowtex1, uv + o2).r)
         + step(fragD, texture2D(shadowtex1, uv - o2).r)) * 0.5;
    #endif
    return mix(1.0, lit * 0.5, smoothstep(0.0, 0.04, minEdge));
}

#endif /* LUMEN_SHADOW_GLSL */
