/* DRAWBUFFERS:01 */
/* Water & glass metadata for composite SSR written unblended via
   shaders.properties (blend.gbuffers_water.colortex1 = off):
   - Water source/flow (10001/10004): colortex1 = (skyLight, shadow, worldNormal.y, 1.0)
   - Reflective glass/ice (10002/10003): (octNormal.rg, skyLight, 0.50)
   - Other translucent: (octNormal.rg, skyLight, 0.0) */
#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/shadow.glsl"
#include "/lib/water.glsl"
#include "/lib/voxel_light.glsl"

uniform sampler2D texture;
uniform sampler2D depthtex1;
#ifdef DISTANT_HORIZONS
uniform sampler2D dhDepthTex1;
uniform mat4 dhProjectionInverse;
#endif

varying vec2 texCoord;
varying vec3 lmColor;
varying float blockLight;
varying float skyLight;
varying vec3 worldPos;
varying vec3 playerPosV;
varying float viewDepth;
varying vec3 worldNormal;
varying float blockId;
varying vec3 normalView;
varying vec3 shadowClip;
varying vec3 sunDirView;
varying vec3 sunColor;
varying float sunElev;

void main()
{
    vec4 texel = texture2D(texture, texCoord);
    vec3 texLin = lumen_srgb_to_linear(texel.rgb);
    vec3 wNorm = normalize(worldNormal);

    bool isWaterSource = abs(blockId - 10001.0) < 0.5;
    bool isWaterFlow = abs(blockId - 10004.0) < 0.5;
    bool isWater = isWaterSource || isWaterFlow;
    bool isClearGlass = abs(blockId - 10002.0) < 0.5;
    bool isReflGlass = isClearGlass || abs(blockId - 10003.0) < 0.5;

    float slopeFlow = smoothstep(0.999, 0.985, wNorm.y);
    float flowFactor = isWaterFlow ? 1.0 : slopeFlow;

    vec3 N = vec3(0.0, 1.0, 0.0);
    vec3 Nv;
    if (isWater)
    {
        /* Shared analytic wave normal — identical to composite SSR march for
           calm source blocks; scroll downhill and slightly boost ripples when flowing. */
        vec2 flowHoriz = wNorm.xz;
        float horizLen = length(flowHoriz);
        vec2 flowDir = flowHoriz / max(horizLen, 1.0e-4);
        float tWave = float(worldTime) * WATER_WAVE_SPEED;
        vec3 wavePos = worldPos - vec3(flowDir.x, 0.0, flowDir.y)
                     * (tWave * 2.2 * flowFactor * step(0.01, horizLen));
        N = lumen_water_normal(wavePos, tWave, viewDepth);
        N = normalize(vec3(N.x * (1.0 + 0.28 * flowFactor), N.y, N.z * (1.0 + 0.28 * flowFactor)));
        Nv = normalize(mat3(gbufferModelView) * N);
    }
    else
    {
        Nv = normalize(normalView);
    }

    /* Direct sun through the same shadow PCF as terrain. */
    float ndotl = max(dot(Nv, sunDirView), 0.0);
    float day = lumen_day_factor(sunElev);
    float moon = lumen_moon_factor(sunElev) * (1.0 - rainStrength * 0.70);
    float ndotlMoon = max(dot(Nv, -sunDirView), 0.0);
    float activeNdotL = mix(ndotlMoon, ndotl, step(-0.02, sunElev));
    #if defined(DIMENSION_END) || defined(DIMENSION_NETHER)
    float shadow = 1.0;
    #else
    float sunOcc = lumen_sun_occlusion(skyLight);
    float shadow = 0.0;
    if (sunOcc > 0.0 && (day > 0.001 || moon > 0.001))
    {
        shadow = lumen_shadow(shadowClip, 0.0005 + (1.0 - activeNdotL) * 0.0007, gl_FragCoord.xy) * sunOcc;
    }
    #endif
    vec3 direct = (sunColor * ndotl * day * SUN_STRENGTH + MOON_COLOR * ndotlMoon * moon * MOON_STRENGTH) * shadow;
    vec3 blockTerm = lumen_placed_blocklight_color(playerPosV, wNorm, blockLight) * lumen_block_light_factor(blockLight);
    if (DYN_LIGHT_ENABLE == 1 && (heldBlockLightValue > 0 || heldBlockLightValue2 > 0))
    {
        vec3 vpW = (gbufferModelView * vec4(playerPosV, 1.0)).xyz;
        float dW = length(vpW);
        int heldMax = (heldBlockLightValue >= heldBlockLightValue2) ? heldBlockLightValue : heldBlockLightValue2;
        int heldIdW = (heldBlockLightValue >= heldBlockLightValue2) ? heldItemId : heldItemId2;
        float heldSteadyW = 0.0;
        vec3 heldColW = lumen_held_light_color(heldIdW, heldSteadyW);
        float wEq = saturate((float(heldMax) - dW / max(DYN_LIGHT_RANGE_MULT, 0.01)) / 15.0);
        float wAtt = lumen_block_light_factor(wEq) / (1.0 + dW * 0.08);
        blockTerm += heldColW * (wAtt * 0.85 * DYN_LIGHT_STRENGTH);
    }

    if (isWater)
    {
        /* Endfield-inspired deep slate-olive / dark teal water body. */
        float texLuma = luma(texLin);
        vec3 biomeTint = lumen_srgb_to_linear(lmColor);
        vec3 baseTint = mix(WATER_BODY_TINT, biomeTint * vec3(0.11, 0.18, 0.14), WATER_BIOME_MIX);
        float waveRelief = clamp(1.0 + (N.x + N.z) * 5.0, 0.80, 1.24);
        float texMod = mix(0.72 + 0.56 * texLuma, 0.92 + 0.16 * texLuma, float(isEyeInWater));
        vec3 tint = baseTint * texMod * waveRelief;

        vec3 ambient = lumen_ambient(N, skyLight, day) + vec3(0.012, 0.026, 0.032) * skyLight * (0.35 + 0.65 * day);
        vec3 lightSum = ambient + blockTerm + direct;
        vec3 refr = tint * lightSum;

        /* Flowing / falling water: subtle froth streaks so source vs flowing is
           distinguishable in survival without altering calm source water color. */
        float flowStreak = smoothstep(0.36, 0.66, texLuma);
        float fallFactor = smoothstep(0.5, 0.1, wNorm.y);
        vec3 flowFroth = vec3(0.42, 0.56, 0.62) * lightSum;
        float flowMix = flowFactor * (0.04 + WATER_FLOW_STREAK * flowStreak)
                      + fallFactor * (0.06 + 0.12 * flowStreak);
        refr = mix(refr, flowFroth, saturate(flowMix));

        /* Depth-based Beer-Lambert water opacity from opaque depthtex1 + subtle shoreline foam. */
        vec2 uv = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
        float zOpaque = texture2D(depthtex1, uv).r;
        float dOpaque = lumen_linear_depth(zOpaque);
        #ifdef DISTANT_HORIZONS
        if (zOpaque >= 0.999999)
        {
            float dhZOp = texture2D(dhDepthTex1, uv).r;
            dOpaque = (dhZOp < 0.999999) ? lumen_dh_linear_depth(dhZOp, dhProjectionInverse) : (viewDepth + 32.0);
        }
        #endif
        float waterDepth = max(dOpaque - viewDepth, 0.0);
        float depthFog = 1.0 - exp(-waterDepth * WATER_ABSORPTION);
        float alpha = mix(WATER_ALPHA_MIN, WATER_ALPHA_MAX, depthFog);

        float foamWave = 0.55 + 0.45 * clamp((N.x + N.z) * 10.0, -1.0, 1.0);
        float foamEdge = 1.0 - smoothstep(0.02, WATER_FOAM_WIDTH, waterDepth);
        float topMask = smoothstep(0.5, 0.9, wNorm.y) * (1.0 - float(isEyeInWater));
        float foam = foamEdge * foamEdge * foamWave * WATER_FOAM_STRENGTH * topMask;
        vec3 foamCol = vec3(0.58, 0.66, 0.70) * lightSum;
        refr = mix(refr, foamCol, foam);
        alpha = saturate(alpha + foam * 0.55 + flowFactor * 0.04 + fallFactor * 0.06);
        if (isEyeInWater == 1) alpha = 0.28;

        /* Specular sun/moon glints and SSR reflections are applied in composite
           after Fresnel mixing so grazing angles do not crush them. */
        gl_FragData[0] = vec4(refr, alpha);
        gl_FragData[1] = vec4(saturate(skyLight), saturate(shadow), saturate(wNorm.y * 0.5 + 0.5), 1.0);
    }
    else
    {
        vec3 ambient = lumen_ambient(wNorm, skyLight, day);
        vec3 albedo = texLin * lmColor * lmColor;
        float alpha = texel.a;
        if (isClearGlass && alpha < 0.05)
        {
            /* Clear glass pane interior: subtle cool glass tint + low opacity so it
               stays crisp and carries Fresnel/SSR reflections instead of vanishing. */
            albedo = vec3(0.45, 0.56, 0.64);
            alpha = GLASS_OPACITY;
        }

        vec3 color = albedo * (ambient + blockTerm + direct);
        float glassFlag = isReflGlass ? 0.50 : 0.0;
        gl_FragData[0] = vec4(color, alpha);
        gl_FragData[1] = vec4(lumen_oct_encode(wNorm) * 0.5 + 0.5, lumen_pack_light_byte(skyLight, blockLight), glassFlag);
    }
}
