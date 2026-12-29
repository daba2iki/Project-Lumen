/* DRAWBUFFERS:01 */
#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/shadow.glsl"
#include "/lib/pbr.glsl"
#include "/lib/voxel_light.glsl"

uniform sampler2D texture;
uniform sampler2D normals;
uniform sampler2D specular;

varying vec2 texCoord;
varying vec2 midTexCoord;
varying vec3 lmColor;
varying float blockLight;
varying float skyLight;
varying vec3 worldNormal;
varying vec3 tangentW;
varying vec3 bitangentW;
varying float foliageType;
varying float matType;
varying vec3 viewPosV;
varying vec3 playerPosV;
varying vec3 shadowClip;
varying vec3 sunDirView;
varying vec3 sunDirWorld;
varying vec3 sunColor;
varying float sunElev;

void main()
{
    vec4 texel = texture2D(texture, texCoord);

    /* Manual cutout discard. Iris's injected per-program alpha test is not
       reliably applied to terrain cutout blocks on this client (MC 26.x/Iris
       1.12): vines/leaves rendered as solid slabs at oblique angles. */
    if (texel.a < 0.5) discard;

    /* Linearize the sRGB texture before lighting. gl_FragData[0].a must hold
       material alpha for the translucent-composited blocks that survive. */
    vec3 albedo = lumen_srgb_to_linear(texel.rgb * lmColor);
    vec3 geoWN = normalize(worldNormal);
    vec3 viewDirV = normalize(viewPosV);
    float viewDist = length(viewPosV);
    float nonFoliage = 1.0 - step(0.5, foliageType);
    float opaqueMask = step(0.996, texel.a);
    float hC = luma(texel.rgb);

    float isGlossy = step(0.5, matType) * step(matType, 1.5);
    float isAutoEmissive = step(1.5, matType);

    /* Defaults (fast path skips high-res LabPBR & Auto-Normal fetches on foliage/far terrain). */
    vec3 wN = geoWN;
    float hasLabN = 0.0;
    float labAO = 1.0;
    float hasLabSpec = 0.0;
    float labSSS = 0.0;
    float roughness = mix(0.82, 0.24, isGlossy);
    float metalMask = 0.0;
    float isHardcodedMetal = 0.0;
    vec3 f0Col = mix(vec3(0.035), mix(vec3(0.07), albedo * 0.65 + vec3(0.25), 0.45), isGlossy);
    float emissive = isAutoEmissive * smoothstep(0.18, 0.68, hC) * 0.85 * float(AUTO_PBR_ENABLE) * float(PBR_ENABLE);
    float labRefl = 0.0;

    #if PBR_ENABLE == 1
    if (nonFoliage > 0.5 && viewDist < PBR_MAX_DIST)
    {
        mat3 tbnW = mat3(normalize(tangentW), normalize(bitangentW), geoWN);
        #if LABPBR_ENABLE == 1
        /* Normal mipmapped LabPBR reads preserve GPU L1 cache speed; opaqueMask = 0.996
           completely blocks mip-averaged cutout false emission on distant rails/ladders/vines. */
        vec4 normTex = texture2D(normals, texCoord, -0.75);
        vec4 specTex = texture2D(specular, texCoord);

        vec3 nLabW = lumen_pbr_unpack_normal(normTex, tbnW, geoWN, hasLabN, labAO);

        hasLabSpec = step(0.005, specTex.r + specTex.g + specTex.b);
        float sInv = 1.0 - specTex.r;
        float labRough = max(sInv * sInv, 0.045);
        roughness = mix(roughness, labRough, hasLabSpec);
        metalMask = step(0.898, specTex.g) * hasLabSpec;
        vec3 labF0 = vec3(clamp(specTex.g, 0.02, 0.88));
        if (metalMask > 0.5)
        {
            float hcFlag = 0.0;
            labF0 = lumen_pbr_metal_f0(specTex.g, albedo, hcFlag);
            isHardcodedMetal = hcFlag;
        }
        f0Col = mix(f0Col, labF0, hasLabSpec);
        labSSS = step(0.255, specTex.b) * hasLabSpec * ((specTex.b - 0.255) / 0.745);
        float labEmissive = step(specTex.a, 0.995) * step(0.004, specTex.a) * (specTex.a * (255.0 / 254.0));
        if (labEmissive > 0.001)
        {
            float aL0 = texture2D(specular, texCoord, -16.0).a;
            float emL0 = step(aL0, 0.995) * step(0.004, aL0) * (aL0 * (255.0 / 254.0));
            labEmissive = min(labEmissive, emL0);
        }
        emissive = mix(emissive, labEmissive, max(max(hasLabSpec, hasLabN), step(0.004, specTex.a)));
        labRefl = smoothstep(PBR_SSR_THRESHOLD, 0.92, specTex.r) * hasLabSpec * 0.68;
        wN = normalize(mix(wN, nLabW, hasLabN / (1.0 + viewDist * 0.018)));
        #endif

        #if AUTO_PBR_ENABLE == 1
        /* Only synthesize 2-tap Auto-Normals inside 18m when the block has neither LabPBR map. */
        if (hasLabN < 0.5 && hasLabSpec < 0.5 && viewDist < 18.0)
        {
            float autoDist = 1.0 / (1.0 + viewDist * 0.06);
            vec2 texelStep = vec2(1.0) / max(vec2(atlasSize), vec2(1.0));
            vec2 dirSign = mix(vec2(1.0), vec2(-1.0), step(midTexCoord, texCoord));
            float hX = luma(texture2D(texture, texCoord + vec2(dirSign.x * texelStep.x, 0.0)).rgb);
            float hY = luma(texture2D(texture, texCoord + vec2(0.0, dirSign.y * texelStep.y)).rgb);
            vec2 autoSlope = vec2((hC - hX) * dirSign.x, (hC - hY) * dirSign.y)
                           * (AUTO_NORMAL_STRENGTH * 4.5 * autoDist);
            wN = normalize(tbnW * vec3(clamp(autoSlope, vec2(-0.55), vec2(0.55)), 1.0));
        }
        #endif
    }
    #endif

    /* Endfield rain wetness darkening + mirror puddles (sky-exposed flat tops only). */
    float puddle = 0.0;
    float damp = 0.0;
    #if RAIN_PUDDLES_ENABLE == 1
    if (wetness > 0.01 && nonFoliage > 0.5 && viewDist < PBR_MAX_DIST && skyLight > 0.55)
    {
        vec3 worldPos = cameraPosition + playerPosV;
        damp = smoothstep(0.05, 0.85, wetness) * smoothstep(0.55, 0.92, skyLight);
        if (geoWN.y > 0.82 && skyLight > 0.68)
        {
            puddle = lumen_puddle_mask(worldPos, geoWN, skyLight);
            if (puddle > 0.02 && rainStrength > 0.01)
            {
                vec3 pNormW = lumen_puddle_ripple_normal(worldPos, float(worldTime) * 0.05);
                wN = normalize(mix(wN, pNormW, puddle));
            }
        }
        albedo *= (1.0 - damp * 0.24 - puddle * 0.14);
        roughness = mix(roughness, 0.28, damp * 0.55);
        roughness = mix(roughness, 0.045, puddle);
        f0Col = mix(f0Col, vec3(0.04), puddle * 0.85);
    }
    #endif

    /* Strict SSR gating: only mirror LabPBR / glossy / actual puddles enter SSR
       (damp stone/walls get analytic envSpec without flooding the whole screen). */
    float ssrDistFade = smoothstep(32.0, 14.0, viewDist);
    float autoRefl = isGlossy * 0.40 * (1.0 - hasLabSpec) * float(AUTO_PBR_ENABLE);
    float solidRefl = max(labRefl, autoRefl) * float(PBR_SSR_ENABLE);
    float pbrRefl = saturate(max(solidRefl, puddle)) * float(PBR_ENABLE) * nonFoliage * opaqueMask * ssrDistFade;

    vec3 N = normalize(mat3(gbufferModelView) * wN);
    float day = lumen_day_factor(sunElev);

    /* Unified hemisphere ambient + ground-bounce pseudo-GI + warm baked block light. */
    vec3 ambient = lumen_ambient(wN, skyLight, day) * labAO;
    vec3 blockTerm = vec3(0.0);
    if (blockLight > 0.001)
    {
        blockTerm = lumen_placed_blocklight_color(playerPosV, geoWN, blockLight)
                  * lumen_block_light_factor(blockLight) * mix(1.0, labAO, 0.72);
        #if DYN_LIGHT_ENABLE == 1
        /* Micro-bevel hemisphere contrast (visible even in multi-lamp flat-gradient rooms)
           + directional placed-torch relief where blockLight has a spatial gradient. */
        vec3 dN = wN - geoWN;
        if (dot(dN, dN) > 1.0e-4)
        {
            float hemiBevel = clamp(1.0 + dN.y * 0.34 + dN.x * 0.14 + dN.z * 0.10, 0.74, 1.26);
            vec2 dB = vec2(dFdx(blockLight), dFdy(blockLight));
            vec3 dPwX = dFdx(playerPosV);
            vec3 dPwY = dFdy(playerPosV);
            float invLx2 = 1.0 / max(dot(dPwX, dPwX), 1.0e-8);
            float invLy2 = 1.0 / max(dot(dPwY, dPwY), 1.0e-8);
            float grad2 = dB.x * dB.x * invLx2 + dB.y * dB.y * invLy2;
            float bValid = smoothstep(0.0003, 0.0028, grad2) * step(0.02, blockLight) * step(blockLight, 0.98);
            vec3 bDirW = dPwX * (dB.x * invLx2) + dPwY * (dB.y * invLy2);
            float bL1 = max(abs(bDirW.x) + abs(bDirW.y) + abs(bDirW.z), 1.0e-4);
            float bRelief = clamp(1.0 + dot(dN, bDirW) * (1.75 * DYN_BLOCKLIGHT_RELIEF / bL1) * (1.0 - blockLight * 0.30), 0.62, 1.38);
            blockTerm *= mix(hemiBevel, bRelief * mix(1.0, hemiBevel, 0.45), bValid);
        }
        #endif
    }

    /* Direct sun, true per-tap PCF on shadowtex1 + skyLight/facing early skip. */
    float ndotl = max(dot(N, sunDirView), 0.0);
    float moon = lumen_moon_factor(sunElev) * (1.0 - rainStrength * 0.70);
    float ndotlMoon = max(dot(N, -sunDirView), 0.0);
    float activeNdotL = mix(ndotlMoon, ndotl, step(-0.02, sunElev));

    /* Foliage & LabPBR backlit subsurface scattering, gated by shadow & skyLight. */
    float sssMask = saturate(step(0.5, foliageType) + labSSS * 0.65);
    float vDotS = max(dot(viewDirV, sunDirView), 0.0);
    float backPhase = 0.12 + 0.88 * (vDotS * vDotS * vDotS);
    float sss = sssMask * backPhase * (1.0 - ndotl * 0.60) * FOLIAGE_SSS_STRENGTH;

    #if defined(DIMENSION_END) || defined(DIMENSION_NETHER)
    float shadow = 1.0;
    #else
    float sunOcc = lumen_sun_occlusion(skyLight);
    float hasDirect = max((ndotl + sss) * day, max(ndotlMoon * moon, activeNdotL * (day + moon)));
    float shadow = 0.0;
    if (sunOcc > 0.0 && hasDirect > 1.0e-5)
    {
        float zBias = (foliageType > 0.5) ? 0.0004 : (0.0005 + (1.0 - activeNdotL) * 0.0008);
        shadow = lumen_shadow(shadowClip, zBias, gl_FragCoord.xy) * sunOcc;
    }
    #endif

    vec3 direct = (sunColor * (ndotl + sss) * day * SUN_STRENGTH + MOON_COLOR * ndotlMoon * moon * MOON_STRENGTH) * (shadow * mix(1.0, labAO, 0.42));
    vec3 specDirect = vec3(0.0);
    vec3 envSpec = vec3(0.0);
    #if PBR_ENABLE == 1
    vec3 viewDirW = normalize(playerPosV - gbufferModelViewInverse[3].xyz);
    if (shadow > 0.001 && nonFoliage > 0.5)
    {
        vec3 sunW = normalize(sunDirWorld);
        vec3 keyDirW = mix(-sunW, sunW, step(-0.02, sunElev));
        vec3 keyCol = sunColor * day + MOON_COLOR * (moon * 0.14);
        specDirect = lumen_pbr_ggx_direct(wN, -viewDirW, keyDirW, f0Col, roughness, keyCol) * shadow * (1.0 - rainStrength * 0.55);
    }

    /* Crisp Fresnel environment specular on satin/polished/metallic PBR blocks. */
    if (roughness < 0.70 && nonFoliage > 0.5)
    {
        envSpec = lumen_pbr_env_spec(wN, -viewDirW, f0Col, roughness, skyLight, day, ambient, blockTerm, direct, metalMask)
                * (1.0 - pbrRefl * 0.65);
    }
    #endif

    float eBoost = emissive * emissive * 1.35;
    float albL = luma(albedo);
    vec3 hcLum = min(f0Col * (albL / max(luma(f0Col), 0.05)), vec3(1.0));
    vec3 diffAlbedo = mix(albedo, hcLum, isHardcodedMetal * 0.45);
    vec3 color = diffAlbedo * (1.0 - metalMask * 0.25) * (ambient + blockTerm + direct)
               + specDirect + envSpec + albedo * eBoost;
    float metalSsrFlag = metalMask * (1.0 - puddle);
    float pbrOut = step(0.14, pbrRefl) * mix(0.02 + pbrRefl * 0.10, 0.13 + pbrRefl * 0.11, metalSsrFlag);
    gl_FragData[0] = vec4(color, texel.a);
    gl_FragData[1] = vec4(lumen_oct_encode(wN) * 0.5 + 0.5, lumen_pack_light_byte(skyLight, blockLight), pbrOut);
}
