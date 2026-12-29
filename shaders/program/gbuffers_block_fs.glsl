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
uniform int blockEntityId;

varying vec2 texCoord;
varying vec3 lmColor;
varying float blockLight;
varying float skyLight;
varying vec3 worldNormal;
varying vec3 tangentW;
varying vec3 bitangentW;
varying vec3 viewPosV;
varying vec3 playerPosV;
varying vec3 shadowClip;
varying vec3 sunDirView;
varying vec3 sunDirWorld;
varying vec3 sunColor;
varying float sunElev;

void main()
{
    vec3 geoWN = normalize(worldNormal);
    vec3 viewDirW = normalize(playerPosV - gbufferModelViewInverse[3].xyz);

    /* End Portal & End Gateway: calm 3-layer vanilla-texture parallax abyss. */
    if (blockEntityId == 10007)
    {
        vec3 worldPos = cameraPosition + playerPosV;
        vec3 absN = abs(geoWN);
        vec3 upHint = mix(vec3(0.0, 1.0, 0.0), vec3(1.0, 0.0, 0.0), step(0.85, absN.y));
        vec3 uAxis = normalize(cross(upHint, geoWN));
        vec3 vAxis = normalize(cross(geoWN, uAxis));
        vec2 baseUV = vec2(dot(worldPos, uAxis), dot(worldPos, vAxis));
        vec2 rayUV = vec2(dot(viewDirW, uAxis), dot(viewDirW, vAxis)) / max(abs(dot(viewDirW, geoWN)), 0.25);
        mat2 r1 = mat2(0.866, -0.500, 0.500, 0.866);
        mat2 r2 = mat2(0.540,  0.841, -0.841, 0.540);
        float pt = frameTimeCounter;
        vec2 pUv0 = baseUV * 0.30 + rayUV * 0.18 + vec2( pt * 0.008,  pt * 0.011);
        vec2 pUv1 = r1 * (baseUV * 0.46 + rayUV * 0.36) + vec2(-pt * 0.012,  pt * 0.009);
        vec2 pUv2 = r2 * (baseUV * 0.68 + rayUV * 0.58) + vec2( pt * 0.010, -pt * 0.015);

        vec3 s0 = texture2D(texture, pUv0).rgb; s0 *= s0;
        vec3 s1 = texture2D(texture, pUv1).rgb; s1 *= s1;
        vec3 s2 = texture2D(texture, pUv2).rgb; s2 *= s2;
        vec3 portalCol = vec3(0.004, 0.008, 0.014)
                       + s0 * vec3(0.09, 0.26, 0.30)
                       + s1 * vec3(0.14, 0.32, 0.42)
                       + s2 * vec3(0.22, 0.30, 0.50);
        gl_FragData[0] = vec4(portalCol, 1.0);
        gl_FragData[1] = vec4(lumen_oct_encode(geoWN) * 0.5 + 0.5, 0.0, 0.0);
        return;
    }

    vec4 texel = texture2D(texture, texCoord);
    if (texel.a < 0.1) discard;

    vec3 albedo = lumen_srgb_to_linear(texel.rgb * lmColor);
    vec3 wN = geoWN;
    float labAO = 1.0;
    float roughness = 0.78;
    float metalMask = 0.0;
    float isHardcodedMetal = 0.0;
    vec3 f0Col = vec3(0.035);
    float emissive = 0.0;
    float pbrRefl = 0.0;
    #if PBR_ENABLE == 1 && LABPBR_ENABLE == 1
    if (dot(playerPosV, playerPosV) < PBR_MAX_DIST * PBR_MAX_DIST)
    {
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
        pbrRefl = smoothstep(PBR_SSR_THRESHOLD, 0.92, specTex.r) * hasLabSpec * opaqueMask * 0.68 * float(PBR_SSR_ENABLE);
    }
    #endif
    vec3 N = normalize(mat3(gbufferModelView) * wN);

    float day = lumen_day_factor(sunElev);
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

    float ndotl = max(dot(N, sunDirView), 0.0);
    float moon = lumen_moon_factor(sunElev) * (1.0 - rainStrength * 0.70);
    float ndotlMoon = max(dot(N, -sunDirView), 0.0);
    float activeNdotL = mix(ndotlMoon, ndotl, step(-0.02, sunElev));
    vec3 specDirect = vec3(0.0);
    #if defined(DIMENSION_END) || defined(DIMENSION_NETHER)
    float shadow = 1.0;
    #else
    float sunOcc = lumen_sun_occlusion(skyLight);
    float hasDirect = max(ndotl * day, max(ndotlMoon * moon, activeNdotL * (day + moon)));
    float shadow = 0.0;
    if (sunOcc > 0.0 && hasDirect > 1.0e-5)
    {
        shadow = lumen_shadow(shadowClip, 0.0005 + (1.0 - activeNdotL) * 0.0008, gl_FragCoord.xy) * sunOcc;
        #if PBR_ENABLE == 1
        vec3 sunW = normalize(sunDirWorld);
        vec3 keyDirW = mix(-sunW, sunW, step(-0.02, sunElev));
        vec3 keyCol = sunColor * day + MOON_COLOR * (moon * 0.14);
        specDirect = lumen_pbr_ggx_direct(wN, -viewDirW, keyDirW, f0Col, roughness, keyCol) * shadow * (1.0 - rainStrength * 0.55);
        #endif
    }
    #endif
    vec3 direct = (sunColor * ndotl * day * SUN_STRENGTH + MOON_COLOR * ndotlMoon * moon * MOON_STRENGTH) * (shadow * mix(1.0, labAO, 0.42));
    vec3 envSpec = vec3(0.0);
    #if PBR_ENABLE == 1
    if (roughness < 0.70)
    {
        envSpec = lumen_pbr_env_spec(wN, -viewDirW, f0Col, roughness, skyLight, day, ambient, blockTerm, direct, metalMask) * 0.75;
    }
    #endif

    float eBoost = emissive * emissive * 1.35;
    float albL = luma(albedo);
    vec3 hcLum = min(f0Col * (albL / max(luma(f0Col), 0.05)), vec3(1.0));
    vec3 diffAlbedo = mix(albedo, hcLum, isHardcodedMetal * 0.45);
    vec3 color = diffAlbedo * (1.0 - metalMask * 0.25) * (ambient + blockTerm + direct)
               + specDirect + envSpec + albedo * eBoost;
    float pbrOut = step(0.14, pbrRefl) * mix(0.02 + pbrRefl * 0.10, 0.13 + pbrRefl * 0.11, metalMask);
    gl_FragData[0] = vec4(color, texel.a);
    gl_FragData[1] = vec4(lumen_oct_encode(wN) * 0.5 + 0.5, lumen_pack_light_byte(skyLight, blockLight), pbrOut);
}
