/* DRAWBUFFERS:0 */
/* Project Lumen — Unified deferred pass (Phase 4C):
   - Loaded vanilla pixels (z01 < 0.999999): 28m inverse-depth curvature AO + dual-hand
     dynamic point lights with a single 4-step projective contact shadow (zero mat4/step).
   - Sky / DH pixels (z01 >= 0.999999): 6-step exponential DH screen-space shadows +
     post-shadow directional height fog + 360-degree analytic End sky.
   Compile-time #if guards eliminate GPR register bloat when features are disabled. */
#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/atmosphere.glsl"
#include "/lib/voxel_light.glsl"

uniform sampler2D colortex0;
uniform sampler2D colortex1;
uniform sampler2D depthtex0;

#ifdef DISTANT_HORIZONS
uniform sampler2D dhDepthTex0;
uniform mat4 dhProjection;
uniform mat4 dhProjectionInverse;
#endif

varying vec2 vInvView;
varying float vAspectX;
varying vec3 vSunW;
varying vec3 vSunDirV;
varying vec3 vSunCol;
varying float vDay;
varying float vMoon;
varying float vAirDensity;
varying vec3 vHeldCol1;
varying vec3 vHeldCol2;
varying float vHeldFlick1;
varying float vHeldFlick2;

vec4 lumen_read_meta(vec2 coord)
{
    return texture2D(colortex1, coord);
}

#if DYN_LIGHT_SHADOW == 1 && DYN_LIGHT_ENABLE == 1
/* Single 4-step projective (u, v, invZ) screen-space contact shadow.
   Projects endpoints once using gbufferProjection diagonal scalars (zero mat4 in loop). */
float lumen_torch_shadow(vec3 viewPos, vec3 nView, vec3 lightPosV, float dither)
{
    vec3 toL = lightPosV - viewPos;
    float lightDist = length(toL);
    float marchLen = min(lightDist - 0.38, 7.0);
    vec3 rayDir = toL / max(lightDist, 1.0e-4);
    vec3 startV = viewPos + nView * (0.045 + lightDist * 0.010);
    float maxT = (rayDir.z > 1.0e-4) ? ((-near * 1.5 - startV.z) / rayDir.z) : marchLen;
    float effLen = min(marchLen, maxT);
    if (startV.z >= -near * 1.5 || effLen <= 0.12) return 1.0;

    vec3 endV = startV + rayDir * effLen;
    vec2 pScale = vec2(gbufferProjection[0].x, gbufferProjection[1].y);
    float sInvZ = 1.0 / max(-startV.z, near);
    float eInvZ = 1.0 / max(-endV.z, near);
    vec3 startRay = vec3((startV.xy * pScale) * sInvZ * 0.5 + 0.5, sInvZ);
    vec3 endRay = vec3((endV.xy * pScale) * eInvZ * 0.5 + 0.5, eInvZ);
    float shadow = 1.0;

    for (int i = 0; i < 4; i++)
    {
        float frac = (float(i) + 0.25 + 0.75 * dither) * 0.25;
        vec3 rayP = mix(startRay, endRay, frac * frac * 0.65 + frac * 0.35);
        if (shadow < 0.14 || rayP.x < 0.002 || rayP.x > 0.998 || rayP.y < 0.002 || rayP.y > 0.998)
        {
            break;
        }

        float sZ = texture2D(depthtex0, rayP.xy).r;
        float validS = step(0.560001, sZ) * step(sZ, 0.999998);
        float sceneD = lumen_linear_depth(sZ);
        float rayD = 1.0 / max(rayP.z, 1.0e-5);
        float delta = rayD - sceneD;
        float minBias = 0.045 + rayD * 0.014;
        float thick = max(1.25, rayD * 0.35);

        float occS = validS
                   * smoothstep(minBias, minBias + 0.07, delta)
                   * (1.0 - smoothstep(thick * 0.70, thick, delta));
        shadow = min(shadow, 1.0 - occS * 0.88);
    }

    return shadow;
}
#endif

#if DYN_LIGHT_ENABLE == 1
vec3 lumen_eval_held_irrad(vec3 viewPos, vec3 viewDirV, vec3 nView, vec3 lightPosV,
                           int lightVal, vec3 lCol, float flick, float aoTerm, out vec3 outSpec)
{
    outSpec = vec3(0.0);
    if (lightVal <= 0) return vec3(0.0);
    vec3 toLight = lightPosV - viewPos;
    float lightDist = length(toLight);
    float maxRange = max(float(lightVal), 1.0) * DYN_LIGHT_RANGE_MULT;
    if (lightDist >= maxRange) return vec3(0.0);

    /* Match placed blockLight (which measures distance from block center: d=1 -> L-1):
       smoothly map close hand distance so d~1.1m equals placed d=1 (L-1)/15. */
    float eqLevel = saturate((float(lightVal) - max(lightDist * 0.92, 0.85) / max(DYN_LIGHT_RANGE_MULT, 0.01)) / 15.0);
    float baseIrrad = lumen_block_light_factor(eqLevel);

    vec3 L = toLight / max(lightDist, 1.0e-4);
    float rawDot = dot(nView, L);
    /* Gentle directional wrap (~1.0 on facing walls/floors, soft falloff on backfaces)
       so held light matches isotropic placed brightness while keeping contact shadows. */
    float diff = max(rawDot, 0.0) * 0.35 + 0.68 * smoothstep(-0.55, 0.30, rawDot);

    vec3 H = normalize(L - viewDirV);
    float nh = max(dot(nView, H), 0.0);
    nh *= nh; nh *= nh; nh *= nh;

    float gain = baseIrrad * flick * aoTerm * DYN_LIGHT_STRENGTH;
    outSpec = lCol * (0.018 * nh * gain);
    return lCol * (diff * gain);
}
#endif

void main()
{
    vec2 uv = gl_FragCoord.xy * vInvView;
    vec4 scene = texture2D(colortex0, uv);
    vec3 color = scene.rgb;
    float z01 = texture2D(depthtex0, uv).r;
    bool isEndSky = false;

    if (z01 < 0.999999)
    {
        float linD = lumen_linear_depth(z01);
        float occ = 0.0;
        float dither = lumen_ign(gl_FragCoord.xy);

        #if AO_ENABLE == 1
        /* 4-tap IGN-rotated inverse-depth curvature AO (0 on arbitrary flat planes). */
        if (z01 > 0.56 && linD < 28.0)
        {
            float t2 = dither * dither;
            vec2 d1 = vec2(1.0 - t2, 2.0 * dither) * (1.0 / (1.0 + t2));
            vec2 d2 = vec2(-d1.y, d1.x);
            float rad = clamp(AO_RADIUS / max(linD, 1.5), 0.0025, 0.024);
            vec2 asp = vec2(vAspectX, 1.0) * rad;
            float range = max(0.35, linD * 0.06);
            float rMax = range * 2.5;
            float bias = max(0.035, linD * 0.004);

            float d1L = lumen_linear_depth(texture2D(depthtex0, clamp(uv + d1 * asp, vec2(0.001), vec2(0.999))).r);
            float d2L = lumen_linear_depth(texture2D(depthtex0, clamp(uv - d1 * asp, vec2(0.001), vec2(0.999))).r);
            float d3L = lumen_linear_depth(texture2D(depthtex0, clamp(uv + d2 * asp, vec2(0.001), vec2(0.999))).r);
            float d4L = lumen_linear_depth(texture2D(depthtex0, clamp(uv - d2 * asp, vec2(0.001), vec2(0.999))).r);

            float vPair1 = step(abs(linD - d1L), rMax) * step(abs(linD - d2L), rMax);
            float vPair2 = step(abs(linD - d3L), rMax) * step(abs(linD - d4L), rMax);
            float invC = 1.0 / max(linD, 0.1);
            float curv1 = max(((1.0 / max(d1L, 0.1)) + (1.0 / max(d2L, 0.1))) * 0.5 - invC, 0.0)
                        * linD * linD * vPair1;
            float curv2 = max(((1.0 / max(d3L, 0.1)) + (1.0 / max(d4L, 0.1))) * 0.5 - invC, 0.0)
                        * linD * linD * vPair2;
            occ = (smoothstep(bias * 1.5, range * 0.9, curv1)
                 + smoothstep(bias * 1.5, range * 0.9, curv2)) * 0.5;
            float aoFade = smoothstep(28.0, 14.0, linD);
            color *= (1.0 - occ * AO_STRENGTH * aoFade);
        }
        #endif

        #if DYN_LIGHT_ENABLE == 1
        /* Dual-hand dynamic point light with single shared 4-step contact shadow. */
        if (z01 > 0.56 && linD < 16.5 && (heldBlockLightValue > 0 || heldBlockLightValue2 > 0))
        {
            vec4 vp = gbufferProjectionInverse * vec4(vec3(uv, z01) * 2.0 - 1.0, 1.0);
            vec3 viewPos = vp.xyz / vp.w;
            vec3 viewDirV = normalize(viewPos);
            vec3 playerPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;

            vec4 meta = lumen_read_meta(uv);
            vec3 wN = lumen_oct_decode(meta.rg * 2.0 - 1.0);
            vec3 nView = normalize(mat3(gbufferModelView) * wN);

            float skyL = 0.0;
            float blkL = 0.0;
            lumen_unpack_light_byte(meta.b, skyL, blkL);

            float existBlk = lumen_block_light_factor(blkL);
            vec3 existCol = lumen_placed_blocklight_color(playerPos, wN, blkL);
            vec3 existBlkVec = existCol * existBlk;

            vec3 envVec = lumen_ambient(wN, skyL, vDay)
                        + existBlkVec
                        + vSunCol * (max(dot(wN, vSunW), 0.0) * vDay * lumen_sun_occlusion(skyL) * SUN_STRENGTH * 0.85)
                        + MOON_COLOR * (max(dot(wN, -vSunW), 0.0) * vMoon * lumen_sun_occlusion(skyL) * MOON_STRENGTH * 0.55);
            vec3 albedoEst = clamp(color / max(envVec, vec3(0.010)), vec3(0.0), vec3(0.95));
            float aoTerm = 1.0 - occ * 0.35;

            vec3 spec1 = vec3(0.0);
            vec3 spec2 = vec3(0.0);
            vec3 h1 = lumen_eval_held_irrad(viewPos, viewDirV, nView, vec3( 0.38, -0.22, -0.22),
                                            heldBlockLightValue, vHeldCol1, vHeldFlick1, aoTerm, spec1);
            vec3 h2 = lumen_eval_held_irrad(viewPos, viewDirV, nView, vec3(-0.38, -0.22, -0.22),
                                            heldBlockLightValue2, vHeldCol2, vHeldFlick2, aoTerm, spec2);
            vec3 heldUnsh = h1 + h2;
            float effHeldUnsh = max(heldUnsh.r, max(heldUnsh.g, heldUnsh.b));

            float sh = 1.0;
            #if DYN_LIGHT_SHADOW == 1
            if (effHeldUnsh > existBlk * 0.38)
            {
                float h1m = max(h1.r, max(h1.g, h1.b));
                float h2m = max(h2.r, max(h2.g, h2.b));
                vec3 handPosV = vec3(mix(-0.38, 0.38, h1m / max(h1m + h2m, 1.0e-4)), -0.22, -0.22);
                sh = lumen_torch_shadow(viewPos, nView, handPosV, dither);
            }
            #endif

            vec3 heldBlkVec = heldUnsh * sh;
            float effHeld = effHeldUnsh * sh;
            float wRep = smoothstep(existBlk * 0.38, existBlk * 1.02 + 0.015, effHeld);
            vec3 hDomCol = heldUnsh / max(effHeldUnsh, 1.0e-4);
            vec3 targetBlkVec = mix(existBlkVec, hDomCol * max(existBlk, effHeld), wRep);
            color = max(color + albedoEst * (targetBlkVec - existBlkVec), vec3(0.0)) + (spec1 + spec2) * sh;
        }
        #endif
    }
    else
    {
        #ifdef DIMENSION_END
        isEndSky = true;
        #endif

        #ifdef DISTANT_HORIZONS
        float dhZ = texture2D(dhDepthTex0, uv).r;
        if (dhZ < 0.999999)
        {
            isEndSky = false;
            vec4 vp = dhProjectionInverse * vec4(vec3(uv, dhZ) * 2.0 - 1.0, 1.0);
            float invW = 1.0 / max(abs(vp.w), 1.0e-5);
            vec3 viewPosLod = vp.xyz * invW;
            float dhDist = length(viewPosLod);
            vec3 dhPlayerPos = (gbufferModelViewInverse * vec4(viewPosLod, 1.0)).xyz;
            vec3 dhWorldPos = cameraPosition + dhPlayerPos;
            vec3 dhDirW = normalize(dhPlayerPos);

            vec4 meta = lumen_read_meta(uv);
            float directRatio = meta.b;
            vec3 nViewLod = lumen_oct_decode(meta.rg * 2.0 - 1.0);

            /* 6-step exponential screen-space DH shadow raymarch (only outside
               real shadowtex1 coverage, front-facing only, non-compounding). */
            if (vDay > 0.01 && vSunW.y > 0.03 && directRatio > 0.02 && dot(nViewLod, vSunDirV) > 0.05)
            {
                float baseStep = max(2.6, dhDist * 0.015);
                float curStep = baseStep;
                vec3 rayPosV = viewPosLod + nViewLod * max(1.5, dhDist * 0.008)
                             + vSunDirV * (baseStep * lumen_ign(gl_FragCoord.xy));
                float minDelta = max(1.8, dhDist * 0.009);
                float dhShadow = 1.0;

                for (int i = 0; i < 6; i++)
                {
                    rayPosV += vSunDirV * curStep;
                    vec4 cp = dhProjection * vec4(rayPosV, 1.0);
                    vec3 sp = cp.xyz / max(cp.w, 1.0e-5) * 0.5 + 0.5;
                    if (dhShadow < 0.10 || cp.w <= 0.0 ||
                        sp.x < 0.0 || sp.x > 1.0 || sp.y < 0.0 || sp.y > 1.0 ||
                        sp.z <= 0.0 || sp.z >= 1.0)
                    {
                        break;
                    }

                    float sampleDhZ = texture2D(dhDepthTex0, sp.xy).r;
                    float sampleDist = lumen_dh_linear_depth(sampleDhZ, dhProjectionInverse);
                    float zDelta = (-rayPosV.z) - sampleDist;
                    float thick = max(4.5, curStep * 2.2);
                    float occ = (sampleDhZ < 0.999999 && zDelta > minDelta && zDelta < thick)
                        ? smoothstep(minDelta, minDelta + thick * 0.25, zDelta)
                          * (1.0 - smoothstep(thick * 0.65, thick, zDelta)) * 0.92
                        : 0.0;
                    dhShadow = min(dhShadow, 1.0 - occ);
                    curStep *= 1.62;
                }

                color *= (1.0 - directRatio * (1.0 - dhShadow));
                float sunsetShift = saturate(1.0 - vSunW.y * 3.0) * directRatio * (1.0 - dhShadow);
                color *= mix(vec3(1.0), vec3(0.92, 0.98, 1.06), sunsetShift);
            }

            /* Apply matching directional height fog AFTER DH screen-space shadows
               so fog itself is never darkened by distant mountain shadows. */
            if (isEyeInWater == 0)
            {
                vec3 fogCol = lumen_dim_fog_color(dhDirW, vSunW, vDay, vSunCol);
                float fogOpt = lumen_fog_optical_depth(dhDist, dhWorldPos.y, vAirDensity);
                float airFog = saturate(1.0 - exp(-fogOpt));
                color = mix(color, fogCol, airFog);
            }
        }
        #endif

        #ifdef DIMENSION_END
        /* Seamless 360-degree End sky (replaces discarded end_sky cube and end_flash). */
        if (isEndSky)
        {
            vec2 ndc = uv * 2.0 - 1.0;
            vec3 skyDirV = normalize((gbufferProjectionInverse * vec4(ndc, -1.0, 1.0)).xyz);
            vec3 skyDirW = normalize(mat3(gbufferModelViewInverse) * skyDirV);
            color = lumen_end_sky(skyDirW, frameTimeCounter);
        }
        #endif
    }

    gl_FragData[0] = vec4(color, isEndSky ? 1.0 : scene.a);
}
