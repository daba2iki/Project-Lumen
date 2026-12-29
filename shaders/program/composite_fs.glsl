/* DRAWBUFFERS:2 */
/*
const int colortex0Format = R11F_G11F_B10F;
const int colortex1Format = RGBA8;
const int colortex2Format = R11F_G11F_B10F;
const int colortex3Format = R11F_G11F_B10F;
*/
const float shadowDistance = 128.0; // [64.0 96.0 128.0 160.0 192.0]
#if defined(DIMENSION_END) || defined(DIMENSION_NETHER)
const float shadowDistanceRenderMul = 0.35;
#endif
const float entityShadowDistanceMul = 0.375;
const float shadowIntervalSize = 2.0;
const float voxelDistance = 32.0;
#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/water.glsl"
#include "/lib/atmosphere.glsl"

uniform sampler2D colortex0;
uniform sampler2D colortex1;
uniform sampler2D depthtex0;
uniform sampler2D depthtex1;

#ifdef DISTANT_HORIZONS
uniform sampler2D dhDepthTex0;
uniform sampler2D dhDepthTex1;
uniform mat4 dhProjection;
uniform mat4 dhProjectionInverse;

float lumen_dh_opaque_depth(vec2 coord)
{
    return texture2D(dhDepthTex1, coord).r;
}
#endif

varying vec2 vInvView;
varying vec3 vSunW;
varying vec3 vSunCol;
varying float vDay;
varying float vAirDensity;

void main()
{
    /* Iris has no pixelSize uniform (only viewWidth/viewHeight). */
    vec2 uv = gl_FragCoord.xy * vInvView;
    vec4 scene = texture2D(colortex0, uv);
    vec3 color = scene.rgb;

    /* colortex0.a is material alpha (required by Iris's alpha test injection),
       so depth comes from depthtex0. Iris inverts reverse-Z reads here, giving
       z01: 0 = near, 1 = far (cleared sky = 1.0). */
    float z01 = texture2D(depthtex0, uv).r;
    bool isDH = false;
    float surfZ = z01;
    #ifdef DISTANT_HORIZONS
    if (z01 >= 0.999999)
    {
        float dhZ0 = texture2D(dhDepthTex0, uv).r;
        isDH = (dhZ0 < 0.999999);
        surfZ = isDH ? dhZ0 : z01;
    }
    #endif

    /* Only cleared sky reaches 1.0; distant geometry (vanilla or DH) stays below 1.0. */
    float skyMask = isDH ? 0.0 : step(0.999999, z01);

    /* Fast path: above-water sky pixels skip inverse projection, colortex1,
       SSR checks, aerial fog, and underwater math, jumping straight to bloom. */
    if (skyMask < 0.5 || isEyeInWater != 0)
    {
        /* Phase 3 step 1 & 4: deferred screen-space reflection (SSR) on flat water
           (vanilla + DH), reflective glass/ice, and wet/glossy PBR terrain surfaces.
           - Water:         (skyLight, shadow, geoNormalY, 1.0)
           - Glass/ice:     (octWorldNormal.rg, skyLight, 0.50)
           - PBR dielectric:(octWorldNormal.rg, packed(sky,blk), 0.02 + pbrRefl * 0.10) in (0.018, 0.125]
           - PBR metal:     (octWorldNormal.rg, packed(sky,blk), 0.13 + pbrRefl * 0.11) in (0.125, 0.25]
           Opaque dry passes and skybasic write 0.0 (dh_terrain alpha < 0.25 skipped via !isDH). */
        vec4 reflData = texture2D(colortex1, uv);
        bool isWater = (reflData.a > 0.75 && isEyeInWater == 0 && reflData.b > 0.85 && z01 > 0.56 && (z01 < 0.999999 || isDH));
        bool isGlass = (!isDH && reflData.a > 0.25 && reflData.a <= 0.75 && z01 > 0.56 && z01 < 0.999999);
        bool isPbrRefl = (!isDH && reflData.a > 0.018 && reflData.a <= 0.25 && z01 > 0.56 && z01 < 0.999999);
        bool isMetalPbr = (isPbrRefl && reflData.a > 0.125);
        bool isSolidOrGlass = isGlass || isPbrRefl;

        #ifdef DIMENSION_END
        float fogMinZ = 16.0;
        #elif defined(DIMENSION_NETHER)
        float fogMinZ = 5.5;
        #else
        float fogMinZ = 8.2;
        #endif
        float linZ = isDH ? 999.0 : lumen_linear_depth(z01);
        bool needWork = isWater || isSolidOrGlass || (isEyeInWater == 1) || (!isDH && linZ >= fogMinZ);
        if (needWork)
        {
            /* Unified exact viewPos / worldPos / viewDir reconstruction (shared by SSR,
               directional aerial perspective, height fog, and underwater absorption). */
            vec3 screenPos = vec3(uv, surfZ);
            #ifdef DISTANT_HORIZONS
            vec4 vp = (isDH ? dhProjectionInverse : gbufferProjectionInverse) * vec4(screenPos * 2.0 - 1.0, 1.0);
            #else
            vec4 vp = gbufferProjectionInverse * vec4(screenPos * 2.0 - 1.0, 1.0);
            #endif
            vec3 viewPos = vp.xyz / vp.w;
            float viewDist = length(viewPos);
            vec3 playerPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
            vec3 worldPos = cameraPosition + playerPos;
            vec3 viewDirV = normalize(viewPos);
            vec3 viewDirW = normalize(mat3(gbufferModelViewInverse) * viewDirV);

            bool isDHWaterPx = isDH && (reflData.a > 0.75);
            float airFogMask = (1.0 - skyMask) * ((isDH && !isDHWaterPx) ? 0.0 : 1.0);
            float fogOpt = lumen_fog_optical_depth(viewDist, worldPos.y, vAirDensity) * airFogMask;

            if (isWater || isSolidOrGlass)
        {
            /* Incident ray I (camera -> surface) and view vector V (surface -> camera). */
            vec3 V = -viewDirW;

            vec3 N;
            float surfSky;
            float surfShadow;
            float f0;
            float fMax;
            float glintMult;

            if (isWater)
            {
                N = lumen_water_normal(worldPos, float(worldTime) * WATER_WAVE_SPEED, viewDist);
                /* Smoothly flatten wave slope if grazing reflection would dive into water. */
                vec3 reflTest = reflect(viewDirW, N);
                float grazing = smoothstep(-0.02, 0.15, reflTest.y);
                N = normalize(mix(vec3(0.0, 1.0, 0.0), N, grazing));
                surfSky = smoothstep(0.05, 0.65, reflData.r);
                surfShadow = reflData.g;
                f0 = WATER_F0;
                fMax = WATER_FRESNEL_MAX;
                glintMult = 1.0;
            }
            else
            {
                /* Glass & wet/glossy PBR normals are stored in world space (eliminates
                   8-bit view-space rotation swimming across walls/floors). */
                N = lumen_oct_decode(reflData.rg * 2.0 - 1.0);
                /* Handle back-faces of double-sided glass panes without extra if branch. */
                N *= (dot(N, V) < 0.0) ? -1.0 : 1.0;
                float skyUnp = 0.0;
                float blkUnp = 0.0;
                lumen_unpack_light_byte(reflData.b, skyUnp, blkUnp);
                surfSky = smoothstep(0.05, 0.65, skyUnp);
                surfShadow = 1.0;
                float pbrStrength = isMetalPbr
                    ? saturate((reflData.a - 0.13) / 0.11)
                    : saturate((reflData.a - 0.02) / 0.10);
                f0 = isGlass ? GLASS_F0 : (isMetalPbr ? (0.22 * pbrStrength) : (0.04 + 0.10 * pbrStrength) * pbrStrength);
                fMax = isGlass ? GLASS_FRESNEL_MAX : (isMetalPbr ? (0.36 * pbrStrength) : (pbrStrength * PUDDLE_REFL_STRENGTH));
                glintMult = isGlass ? 0.55 : (0.70 * pbrStrength);
            }

            /* Physical Schlick 5th-power Fresnel: V points surface -> camera (N.V > 0). */
            float ndotv = max(dot(N, V), 0.0);
            float f = 1.0 - ndotv;
            float f2 = f * f;
            float fresnel = clamp(f0 + (1.0 - f0) * (f2 * f2 * f), 0.0, fMax);

            vec3 reflDirW = reflect(viewDirW, N);
            vec3 reflDirV = normalize(mat3(gbufferModelView) * reflDirW);
            vec3 NvSurf = normalize(mat3(gbufferModelView) * N);

            /* Unified projective (u, v, invZ) screen-space raymarch against depthtex1
               (+ dhDepthTex1 when DH is enabled). Glass offsets its start slightly
               along the face normal to avoid self-hitting frames/walls right behind it. */
            float maxDist = far * 4.0;
            #ifdef DISTANT_HORIZONS
            maxDist = max(lumen_dh_linear_depth(0.9999, dhProjectionInverse), maxDist);
            #endif
            float minInvZ = 1.0 / max(maxDist, 64.0);
            float maxInvZ = 1.0 / max(near * 4.0, 0.25);

            vec3 startV = isSolidOrGlass ? (viewPos + NvSurf * (0.06 + viewDist * 0.012)) : viewPos;
            vec4 clipStart = gbufferProjection * vec4(startV, 1.0);
            vec2 startUV = isSolidOrGlass ? (clipStart.xy / max(clipStart.w, 1.0e-4) * 0.5 + 0.5) : uv;
            float startInvZ = 1.0 / max(-startV.z, near);
            vec3 startRay = vec3(startUV, startInvZ);
            float baseEnd = max(viewDist * 0.25, 2.0);
            float endDist = (reflDirV.z > 0.001)
                ? max(min((-near - startV.z) / reflDirV.z * 0.5, baseEnd), 0.05)
                : baseEnd;
            vec3 endV = startV + reflDirV * endDist;
            vec4 clipEnd = gbufferProjection * vec4(endV, 1.0);

            bool hit = false;
            bool hitIsDH = false;
            vec3 hitPos = startRay;
            float hitDepth = -viewPos.z;
            float hitDiff = 0.0;

            if (clipEnd.w > 0.0)
            {
                vec2 endUV = clipEnd.xy / clipEnd.w * 0.5 + 0.5;
                vec3 endRay = vec3(endUV, 1.0 / max(-endV.z, near));
                vec3 rayStep = endRay - startRay;
                vec3 targetEdge = vec3(step(0.0, rayStep.x), step(0.0, rayStep.y), (rayStep.z >= 0.0) ? maxInvZ : minInvZ);
                vec3 tEdge = abs(targetEdge - startRay) / max(abs(rayStep), vec3(1.0e-9));
                float tMax = min(min(tEdge.x, tEdge.y), tEdge.z);

                float marchSteps = isPbrRefl ? float(SSR_PBR_STEPS) : float(SSR_STEPS);
                int maxIter = isPbrRefl ? (SSR_PBR_STEPS + 3) : SSR_MAX_ITERS;
                vec3 stepVec = rayStep * (tMax / marchSteps);
                float dither = lumen_ign(gl_FragCoord.xy);
                vec3 rayPos = startRay + stepVec * (0.15 + 0.85 * dither);
                float prevRayD = -viewPos.z;
                bool refining = false;
                int refineLeft = 0;

                for (int i = 0; i < SSR_MAX_ITERS; i++)
                {
                    if (i >= maxIter ||
                        rayPos.x < 0.0 || rayPos.x > 1.0 ||
                        rayPos.y < 0.0 || rayPos.y > 1.0 ||
                        rayPos.z <= minInvZ || rayPos.z >= maxInvZ)
                    {
                        break;
                    }

                    float sceneZ = texture2D(depthtex1, rayPos.xy).r;
                    float rayD = 1.0 / rayPos.z;
                    bool sampleIsDH = false;
                    bool validScene = (sceneZ > 0.56 && sceneZ < 0.999999);
                    float sceneD = lumen_linear_depth(sceneZ);
                    #ifdef DISTANT_HORIZONS
                    if (!isPbrRefl && sceneZ >= 0.999999)
                    {
                        float dhSceneZ = lumen_dh_opaque_depth(rayPos.xy);
                        validScene = (dhSceneZ < 0.999999);
                        sceneD = lumen_dh_linear_depth(dhSceneZ, dhProjectionInverse);
                        sampleIsDH = true;
                    }
                    #endif

                    if (!refining)
                    {
                        float stepD = abs(rayD - prevRayD);
                        float maxThick = min(max(stepD * 1.6, 0.6 + rayD * 0.08), 18.0 + rayD * 0.25);
                        if (validScene && rayD > sceneD && (rayD - sceneD) < maxThick)
                        {
                            refining = true;
                            refineLeft = isPbrRefl ? 3 : SSR_REFINE_STEPS;
                            hit = true;
                            hitIsDH = sampleIsDH;
                            hitPos = rayPos;
                            hitDepth = rayD;
                            hitDiff = rayD - sceneD;
                            stepVec *= 0.5;
                            rayPos -= stepVec;
                        }
                        else
                        {
                            prevRayD = rayD;
                            rayPos += stepVec;
                        }
                    }
                    else
                    {
                        bool behind = (validScene && rayD > sceneD && (rayD - sceneD) < max(2.0, rayD * 0.25));
                        hitIsDH = behind ? sampleIsDH : hitIsDH;
                        hitPos = behind ? rayPos : hitPos;
                        hitDepth = behind ? rayD : hitDepth;
                        hitDiff = behind ? (rayD - sceneD) : hitDiff;
                        refineLeft--;
                        if (refineLeft <= 0) break;
                        stepVec *= 0.5;
                        rayPos += behind ? -stepVec : stepVec;
                    }
                }

                vec2 hitDelta = hitPos.xy - uv;
                hit = hit && (hitDiff <= max(1.2, hitDepth * 0.22)) && (!isSolidOrGlass || dot(hitDelta, hitDelta) >= 0.000064);
            }

            /* Compute SSR hit first so solid reflections and underground surfaces
               skip the full sky + planet + 3-octave cloud fallback completely. */
            float hitFade = 0.0;
            vec3 hitCol = vec3(0.0);
            if (hit)
            {
                vec2 edgeDist = min(hitPos.xy, vec2(1.0) - hitPos.xy);
                float rayFwdFade = isSolidOrGlass ? smoothstep(0.45, -0.05, reflDirV.z) : smoothstep(0.85, 0.15, reflDirV.z);
                hitFade = smoothstep(0.0, 0.08, edgeDist.x) * smoothstep(0.0, 0.12, edgeDist.y) * rayFwdFade;
                hitCol = texture2D(colortex0, hitPos.xy).rgb;
                float extraFog = hitIsDH ? 0.0 : saturate(1.0 - exp(-max(hitDepth - viewDist, 0.0) * vAirDensity));
                vec3 hitFogCol = (extraFog > 0.001) ? lumen_dim_fog_color(viewDirW, vSunW, vDay, vSunCol) : vec3(0.0);
                hitCol = mix(hitCol, hitFogCol, extraFog);
            }

            vec3 skyRefl = vec3(0.01, 0.015, 0.025);
            if (hitFade < 0.995 && surfSky > 0.001)
            {
                vec3 rawSkyRefl = lumen_dim_sky_refl(reflDirW, vSunW, vDay, vSunCol, frameTimeCounter);
                rawSkyRefl = mix(rawSkyRefl, rawSkyRefl * 0.25, smoothstep(0.0, -0.35, reflDirW.y));
                skyRefl = mix(skyRefl, rawSkyRefl, surfSky);
            }
            vec3 reflCol = mix(skyRefl, hitCol, hitFade);

            vec3 metalTint = clamp(color / max(max(color.r, max(color.g, color.b)), 0.28), vec3(0.06), vec3(1.0));
            reflCol = mix(reflCol, reflCol * metalTint * 1.05, float(isMetalPbr));
            color = mix(color, reflCol, fresnel);

            #if !defined(DIMENSION_END) && !defined(DIMENSION_NETHER)
            /* Sun & moon specular glints AFTER Fresnel mix (so grazing reflections do
               not crush glints; occluded by surface shadow and reflected geometry). */
            float sunVis = (1.0 - hitFade) * surfSky * glintMult * (1.0 - rainStrength * 0.75);
            float sg = max(dot(reflDirW, vSunW), 0.0);
            sg *= sg; sg *= sg; sg *= sg; sg *= sg; sg *= sg; sg *= sg; /* sg^64 */
            color += vSunCol * sg * vDay * surfShadow * sunVis * (0.75 * SUN_STRENGTH);

            float mg = max(dot(reflDirW, -vSunW), 0.0);
            mg *= mg; mg *= mg; mg *= mg; mg *= mg; mg *= mg; mg *= mg; /* mg^64 */
            color += vec3(0.62, 0.68, 0.84) * mg * (1.0 - vDay) * sunVis * 0.55;
            #endif
        }

        /* Lazy distance + height fog (skipped completely indoors / < 12m). */
        vec3 airColor = color;
        if (fogOpt > 0.0001)
        {
            vec3 fogCol = lumen_dim_fog_color(viewDirW, vSunW, vDay, vSunCol);
            airColor = mix(color, fogCol, saturate(1.0 - exp(-fogOpt)));
        }

        /* Underwater: Beer-Lambert spectral absorption, directional in-scattering,
           and dual-layer procedural animated caustics on sunlit underwater geometry. */
        vec3 finalColor = airColor;
        if (isEyeInWater == 1)
        {
            /* Procedural dual-layer animated caustics on sunlit underwater geometry
               (0 texture fetches, 1 vectorized sin, luminance-gated to hide in caves). */
            vec2 cp = worldPos.xz - vSunW.xz * (worldPos.y / max(vSunW.y, 0.25)) * 0.5;
            float ct = float(worldTime) * 0.045;
            vec4 c1 = sin(vec4(cp.x * 1.45 + cp.y * 0.85 + ct * 1.3,
                               cp.y * 1.55 - cp.x * 0.75 - ct * 1.1,
                               cp.x * 2.30 - cp.y * 1.65 + ct * 1.8,
                               cp.y * 2.15 + cp.x * 1.80 - ct * 1.5));
            float web = min(abs(c1.x + c1.y), abs(c1.z + c1.w)) * 0.5;
            float caust = max(1.0 - web * 2.2, 0.0);
            caust = caust * caust * caust;
            float litMask = smoothstep(0.015, 0.14, luma(color)) * (1.0 - skyMask);
            float caustFade = 1.0 / (1.0 + viewDist * 0.075);
            vec3 uwScene = color + color * vSunCol * caust * vDay * (1.0 - rainStrength * 0.65)
                                 * UW_CAUSTICS_STRENGTH * litMask * caustFade;

            /* Physical Beer-Lambert spectral absorption (red absorbs fastest). */
            vec3 uwTrans = exp(-viewDist * UW_ABSORB_COEFF);

            /* Directional turquoise-to-sapphire in-scattering + sunlit glow. */
            float uwUp = clamp(viewDirW.y * 0.5 + 0.5, 0.0, 1.0);
            float uwSun = max(dot(viewDirW, vSunW), 0.0);
            float uwSun4 = uwSun * uwSun; uwSun4 *= uwSun4;
            vec3 uwFogCol = mix(UW_SCATTER_DEEP, UW_SCATTER_SHALLOW, uwUp)
                          * (0.16 + 0.84 * vDay) * (1.0 - rainStrength * 0.30)
                          + vec3(0.06, 0.24, 0.30) * uwSun4 * vDay * (1.0 - rainStrength * 0.65);

            float uwFog = saturate(1.0 - exp(-viewDist * UW_FOG_DENSITY));
            finalColor = mix(uwScene * uwTrans, uwFogCol, mix(uwFog, 0.55, skyMask));
        }
        color = finalColor;
        }
    }

    /* Raw linear HDR output into colortex2 (R11F_G11F_B10F). Soft-knee bloom
       extraction runs at 0.5x resolution inside composite1 (-8.3 MB/frame MRT write). */
    color = max(color, vec3(0.0));
    gl_FragData[0] = vec4(color, 1.0);
}
