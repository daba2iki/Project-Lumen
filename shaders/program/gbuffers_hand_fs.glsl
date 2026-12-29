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
varying vec3 lmColor;
varying float blockLight;
varying float skyLight;
varying vec3 worldNormal;
varying vec3 tangentW;
varying vec3 bitangentW;
varying vec3 playerPosV;
varying vec3 shadowClip;
varying vec3 sunDirView;
varying vec3 sunDirWorld;
varying vec3 sunColor;
varying float sunElev;

void main()
{
    vec4 texel = texture2D(texture, texCoord);
    if (texel.a < 0.01) discard;

    /* Linearize the sRGB texture before lighting. Keep material alpha in
       gl_FragData[0].a for Iris's injected hand alpha tests. */
    vec3 albedo = lumen_srgb_to_linear(texel.rgb * lmColor);
    vec3 geoWN = normalize(worldNormal);
    vec3 wN = geoWN;
    float labAO = 1.0;
    float roughness = 0.76;
    float metalMask = 0.0;
    float isHardcodedMetal = 0.0;
    vec3 f0Col = vec3(0.035);
    float emissive = 0.0;
    #if PBR_ENABLE == 1 && LABPBR_ENABLE == 1
    vec4 normTex = texture2D(normals, texCoord, -0.75);
    vec4 specTex = texture2D(specular, texCoord);
    mat3 tbnW = mat3(normalize(tangentW), normalize(bitangentW), geoWN);
    float hasLabN = 0.0;
    float opaqueMask = step(0.996, texel.a);
    wN = lumen_pbr_unpack_normal(normTex, tbnW, geoWN, hasLabN, labAO);
    labAO = mix(1.0, labAO, opaqueMask);

    float hasLabSpec = step(0.005, specTex.r + specTex.g + specTex.b);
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
    float labEmissive = step(specTex.a, 0.995) * step(0.004, specTex.a) * (specTex.a * (255.0 / 254.0));
    if (labEmissive > 0.001)
    {
        float aL0 = texture2D(specular, texCoord, -16.0).a;
        float emL0 = step(aL0, 0.995) * step(0.004, aL0) * (aL0 * (255.0 / 254.0));
        labEmissive = min(labEmissive, emL0);
    }
    emissive = hasLabSpec * labEmissive;
    #endif
    vec3 N = normalize(mat3(gbufferModelView) * wN);

    float day = lumen_day_factor(sunElev);

    /* Unified hemisphere ambient + ground-bounce pseudo-GI + warm baked block light. */
    vec3 ambient = lumen_ambient(wN, skyLight, day) * labAO;
    vec3 blockTerm = vec3(0.0);
    if (blockLight > 0.001)
    {
        blockTerm = lumen_placed_blocklight_color(playerPosV, geoWN, blockLight) * lumen_block_light_factor(blockLight) * mix(1.0, labAO, 0.65);
    }
    float heldHandLvl = max(float(heldBlockLightValue), float(heldBlockLightValue2)) / 15.0;
    float heldHandSteady = 0.0;
    int heldHandId = (heldBlockLightValue >= heldBlockLightValue2) ? heldItemId : heldItemId2;
    vec3 heldHandCol = lumen_held_light_color(heldHandId, heldHandSteady);
    blockTerm += heldHandCol * (lumen_block_light_factor(heldHandLvl) * 0.28 * DYN_LIGHT_STRENGTH * float(DYN_LIGHT_ENABLE));

    float ndotl = max(dot(N, sunDirView), 0.0);
    float moon = lumen_moon_factor(sunElev) * (1.0 - rainStrength * 0.70);
    float ndotlMoon = max(dot(N, -sunDirView), 0.0);
    float activeNdotL = mix(ndotlMoon, ndotl, step(-0.02, sunElev));
    #if defined(DIMENSION_END) || defined(DIMENSION_NETHER)
    float shadow = 1.0;
    #else
    float sunOcc = lumen_sun_occlusion(skyLight);
    float hasDirect = max(ndotl * day, max(ndotlMoon * moon, activeNdotL * (day + moon)));
    float shadow = 0.0;
    if (sunOcc > 0.0 && hasDirect > 1.0e-5)
    {
        shadow = lumen_shadow(shadowClip, 0.0005 + (1.0 - activeNdotL) * 0.0008, gl_FragCoord.xy) * sunOcc;
    }
    #endif
    vec3 direct = (sunColor * ndotl * day * SUN_STRENGTH + MOON_COLOR * ndotlMoon * moon * MOON_STRENGTH) * (shadow * mix(1.0, labAO, 0.40));
    vec3 specDirect = vec3(0.0);
    vec3 envSpec = vec3(0.0);
    #if PBR_ENABLE == 1
    vec3 viewDirW = normalize(playerPosV - gbufferModelViewInverse[3].xyz);
    if (shadow > 0.001)
    {
        vec3 sunW = normalize(sunDirWorld);
        vec3 keyDirW = mix(-sunW, sunW, step(-0.02, sunElev));
        vec3 keyCol = sunColor * day + MOON_COLOR * (moon * 0.14);
        specDirect = lumen_pbr_ggx_direct(wN, -viewDirW, keyDirW, f0Col, roughness, keyCol) * shadow * (1.0 - rainStrength * 0.55);
    }
    if (roughness < 0.70)
    {
        envSpec = lumen_pbr_env_spec(wN, -viewDirW, f0Col, roughness, skyLight, day, ambient, blockTerm, direct, metalMask) * 0.28;
    }
    #endif

    float eBoost = emissive * emissive * 1.35;
    float albL = luma(albedo);
    vec3 hcLum = min(f0Col * (albL / max(luma(f0Col), 0.05)), vec3(1.0));
    vec3 diffAlbedo = mix(albedo, hcLum, isHardcodedMetal * 0.45);
    vec3 color = diffAlbedo * (1.0 - metalMask * 0.25) * (ambient + blockTerm + direct)
               + specDirect + envSpec + albedo * eBoost;
    gl_FragData[0] = vec4(color, texel.a);
    gl_FragData[1] = vec4(lumen_oct_encode(wN) * 0.5 + 0.5, lumen_pack_light_byte(skyLight, blockLight), 0.0);
}
