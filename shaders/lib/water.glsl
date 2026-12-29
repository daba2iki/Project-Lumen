/* Project Lumen — Shared analytic water wave normal generator.
   Include ONLY in passes that evaluate water waves (gbuffers_water, dh_water, composite). */
#ifndef LUMEN_WATER_GLSL
#define LUMEN_WATER_GLSL

/* Shared analytic water normal (4 non-orthogonal wave directions with smooth
   distance attenuation to avoid grid-aligned funhouse distortion and far shimmer).
   t = float(worldTime) * WATER_WAVE_SPEED. */
vec3 lumen_water_normal(vec3 worldPos, float t, float dist)
{
    vec2 p = worldPos.xz;
    vec4 w = cos(vec4(
        dot(p, vec2( 1.35,  0.65)) + t * 1.80,
        dot(p, vec2(-0.85,  1.55)) - t * 1.45,
        dot(p, vec2( 2.40, -1.90)) + t * 2.60,
        dot(p, vec2(-1.60, -2.70)) - t * 2.15
    ));

    vec2 grad =
        vec2( 1.35,  0.65) * (w.x * 0.0085) +
        vec2(-0.85,  1.55) * (w.y * 0.0070) +
        vec2( 2.40, -1.90) * (w.z * 0.0038) +
        vec2(-1.60, -2.70) * (w.w * 0.0030);

    float atten = 1.0 / (1.0 + dist * 0.025);
    grad *= atten * WATER_WAVE_STRENGTH;
    return normalize(vec3(-grad.x, 1.0, -grad.y));
}

#endif /* LUMEN_WATER_GLSL */
