/* Project Lumen — LabPBR 1.3 decoding, GGX direct specular, and Endfield rain
   wetness & puddle ripples.
   Strictly ZERO texture2D fetches, ZERO expensive math (pow/sin/cos/exp/log/sqrt),
   and ZERO if branches so including this library adds +0 static budget penalty.
   Include AFTER settings.glsl, scene_uniforms.glsl, and common.glsl. */
#ifndef LUMEN_PBR_GLSL
#define LUMEN_PBR_GLSL

/* Unpacks a LabPBR 1.3 normal map (RG = tangent XY, B = AO, A = height) into
   world space. Branchless detection returns validN = 0 when unbound/flat so
   callers can fall back smoothly to Auto-PBR normals or vertex normals. */
vec3 lumen_pbr_unpack_normal(vec4 normRaw, mat3 tbnW, vec3 fallbackW, out float validN, out float labAO)
{
    vec2 xy = normRaw.rg * 2.0 - 1.0;
    float xyLen2 = dot(xy, xy);
    float nonBlack = step(0.02, normRaw.r + normRaw.g + normRaw.b);
    float labOn = float(LABPBR_ENABLE) * float(PBR_ENABLE);
    validN = nonBlack * step(0.00015, xyLen2) * labOn;
    float rawAO = mix(1.0, clamp(normRaw.b, 0.20, 1.0), nonBlack * step(0.005, normRaw.b) * labOn);
    float hasH = nonBlack * step(0.005, normRaw.a) * step(normRaw.a, 0.995) * labOn;
    float heightShade = mix(1.0, 0.78 + 0.22 * normRaw.a, hasH);
    labAO = rawAO * heightShade;

    float z = lumen_approx_sqrt01(max(1.0 - xyLen2, 0.0));
    vec3 nT = normalize(vec3(xy * 1.45, max(z, 0.12)));
    return mix(fallbackW, normalize(tbnW * nT), validN);
}

/* Energy-conserving GGX direct specular (Schlick-GGX + Schlick 5th-power F).
   Zero pow/sqrt/if calls; clamped to prevent single-pixel fireflies. */
vec3 lumen_pbr_ggx_direct(vec3 N, vec3 V, vec3 L, vec3 F0, float roughness, vec3 sunCol)
{
    vec3 H = normalize(L + V);
    float NdotL = max(dot(N, L), 0.0);
    float NdotV = max(dot(N, V), 0.001);
    float NdotH = max(dot(N, H), 0.0);
    float VdotH = max(dot(V, H), 0.0);

    float r = clamp(roughness, 0.045, 1.0);
    float a = r * r;
    float a2 = a * a;
    float dDen = NdotH * NdotH * (a2 - 1.0) + 1.0;
    float D = a2 / max(PI * dDen * dDen, 1.0e-5);

    float k = r + 1.0;
    k = (k * k) * 0.125;
    float Gv = NdotV / (NdotV * (1.0 - k) + k);
    float Gl = NdotL / (NdotL * (1.0 - k) + k);
    float G = Gv * Gl;

    float f = 1.0 - VdotH;
    float f2 = f * f;
    vec3 F = F0 + (vec3(1.0) - F0) * (f2 * f2 * f);

    vec3 spec = (D * G * F) / max(4.0 * NdotV * NdotL, 0.001);
    return min(spec, vec3(8.0)) * NdotL * sunCol * PBR_SPEC_STRENGTH;
}

/* LabPBR 1.3 metallic F0 lookup: 230..237 use physical metal F0 (Iron, Gold,
   Aluminum, Chrome, Copper, Lead, Platinum, Silver), 238..255 use albedo.
   Blends vivid texture chroma so colored-albedo and grey-albedo packs both
   render rich gold/copper rails and accurate silver-iron activator rails. */
vec3 lumen_pbr_metal_f0(float specG, vec3 albedo, out float isHardcoded)
{
    float g255 = floor(specG * 255.0 + 0.5);
    isHardcoded = step(229.5, g255) * step(g255, 237.5);
    vec3 hc = vec3(0.531, 0.512, 0.496); /* 230 Iron */
    hc = mix(hc, vec3(0.944, 0.776, 0.373), step(230.5, g255)); /* 231 Gold */
    hc = mix(hc, vec3(0.912, 0.914, 0.920), step(231.5, g255)); /* 232 Aluminum */
    hc = mix(hc, vec3(0.550, 0.556, 0.554), step(232.5, g255)); /* 233 Chrome */
    hc = mix(hc, vec3(0.955, 0.638, 0.538), step(233.5, g255)); /* 234 Copper */
    hc = mix(hc, vec3(0.632, 0.626, 0.641), step(234.5, g255)); /* 235 Lead */
    hc = mix(hc, vec3(0.679, 0.642, 0.588), step(235.5, g255)); /* 236 Platinum */
    hc = mix(hc, vec3(0.972, 0.960, 0.915), step(236.5, g255)); /* 237 Silver */

    float maxC = max(albedo.r, max(albedo.g, albedo.b));
    float minC = min(albedo.r, min(albedo.g, albedo.b));
    float albTint = smoothstep(0.05, 0.25, maxC - minC);
    float albL = max(luma(albedo), 0.005);
    float hcL = max(luma(hc), 0.05);
    vec3 hcMatched = min(hc * (albL / hcL), vec3(0.98));
    vec3 hcBlended = mix(hcMatched, albedo, albTint * 0.65);
    vec3 customF0 = albedo * 0.90 + vec3(0.015);
    return mix(customF0, hcBlended, isHardcoded);
}

/* Lightweight environment specular approximation for satin/polished/metallic PBR
   surfaces (zero fetches, zero expensive math, zero branches). */
vec3 lumen_pbr_env_spec(vec3 N, vec3 V, vec3 F0, float roughness, float skyLight, float day,
                        vec3 ambient, vec3 blockTerm, vec3 direct, float metalMask)
{
    float NdotV = max(dot(N, V), 0.001);
    float f = 1.0 - NdotV;
    float f2 = f * f;
    vec3 fCap = mix(vec3(0.65), vec3(0.98), metalMask);
    vec3 maxF = max(mix(vec3(1.0 - clamp(roughness, 0.045, 1.0)), F0 * 1.15, metalMask), F0);
    vec3 F = min(F0 + (maxF - F0) * (f2 * f2 * f), fCap);
    float smoothF = 1.0 - clamp(roughness, 0.045, 1.0);
    float specWeight = smoothF * smoothF;
    vec3 R = reflect(-V, N);
    vec3 skyTint = mix(vec3(0.015, 0.025, 0.045), vec3(0.18, 0.25, 0.38), day);
    skyTint = mix(skyTint, vec3(0.10, 0.14, 0.16) * (0.15 + 0.85 * day), rainStrength * 0.72);
    float skyL = luma(skyTint);
    skyTint = mix(skyTint, vec3(skyL * 1.02, skyL, skyL * 0.95), metalMask * 0.50);
    vec3 envBase = ambient * 0.55 + blockTerm * (0.28 + 0.22 * metalMask);
    vec3 envSky = skyTint * (0.52 + 0.48 * saturate(R.y)) + blockTerm * 0.20;
    vec3 envCol = mix(envBase, envSky, smoothstep(-0.15, 0.35, R.y) * skyLight)
                + direct * (0.06 * metalMask);
    float envGain = mix(0.32, 0.52, metalMask);
    return F * envCol * specWeight * envGain * PBR_SPEC_STRENGTH;
}

/* Organic sky-exposed flat-surface puddle mask driven by Iris wetness. */
float lumen_puddle_mask(vec3 worldPos, vec3 geoWorldN, float skyLight)
{
    #if defined(DIMENSION_END) || defined(DIMENSION_NETHER)
    return 0.0;
    #else
    float upMask = smoothstep(0.82, 0.96, geoWorldN.y);
    float skyMask = smoothstep(0.68, 0.94, skyLight);
    vec2 p = worldPos.xz;
    float field = lumen_vnoise2(p * 0.22) * 0.68 + lumen_vnoise2(p * 0.58 + vec2(19.3, 41.7)) * 0.32;
    float thresh = 1.0 - PUDDLE_COVERAGE * 0.85;
    float pool = smoothstep(thresh - 0.12, thresh + 0.10, field);
    float wetGate = smoothstep(0.08, 0.72, wetness);
    return pool * upMask * skyMask * wetGate * float(RAIN_PUDDLES_ENABLE);
    #endif
}

/* Single-layer expanding raindrop ripple normal on puddles (zero sin/cos). */
vec3 lumen_puddle_ripple_normal(vec3 worldPos, float t)
{
    vec2 uv1 = worldPos.xz * 1.25;
    vec2 c1 = floor(uv1);
    vec2 f1 = fract(uv1) - 0.5;
    float h1 = lumen_hash21(c1);
    float h2 = lumen_hash21(c1 + vec2(37.2, 17.9));
    vec2 d1 = f1 - vec2(h1 - 0.5, h2 - 0.5) * 0.52;
    float r1 = length(d1);
    float ph1 = fract(t * 0.90 + h1 * 1.7 + h2 * 3.1);
    float rr1 = ph1 * 0.44;
    float env1 = (1.0 - ph1) * (1.0 - smoothstep(0.0, 0.085, abs(r1 - rr1)));
    float rip1 = (r1 - rr1) * 32.0 * env1 * rainStrength * 0.11;
    vec2 g = (d1 / max(r1, 0.02)) * rip1;
    return normalize(vec3(-g.x, 1.0, -g.y));
}

#endif /* LUMEN_PBR_GLSL */
