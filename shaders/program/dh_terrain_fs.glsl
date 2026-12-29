/* DRAWBUFFERS:01 */
#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/shadow.glsl"

uniform sampler2D depthtex0;
uniform mat4 dhProjectionInverse;

varying vec3 vColor;
varying float blockLight;
varying float skyLight;
varying vec3 normalView;
varying vec3 worldNormal;
varying vec3 shadowClip;
varying vec3 sunDirView;
varying vec3 sunColor;
varying float sunElev;
varying float dhEmissiveMat;
varying float isDhLeaves;

void main()
{
    /* Depth guard: never draw DH LOD over loaded vanilla geometry. */
    vec2 uv = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
    float z01 = texture2D(depthtex0, uv).r;
    if (z01 < 0.999999) discard;

    /* Per-pixel relPos reconstruction from dhProjectionInverse (immune to
       vertex-interpolation drift) + tightened cylindrical cutoff + IGN dither
       so DH solid proxies never fill bamboo/leaf/iron-bar cutout gaps. */
    vec4 vp = dhProjectionInverse * vec4(vec3(uv, gl_FragCoord.z) * 2.0 - 1.0, 1.0);
    if (abs(vp.w) < 1.0e-5) discard;
    vec3 viewPosFrag = vp.xyz / vp.w;
    vec3 relPos = (gbufferModelViewInverse * vec4(viewPosFrag, 1.0)).xyz;
    float cylDist = max(length(relPos.xz), abs(relPos.y));
    float dhMinDist = max(far * DH_CUTOFF_RATIO, far - 16.0);
    float dhFade = lumen_ign(gl_FragCoord.xy) * 4.0;
    if (cylDist < dhMinDist + dhFade) discard;

    /* Default to 4x4-per-block 3D micro-noise (iterationT style) because
       dh_sampleTexture() on DH 3.4 / Iris 1.12 corrupts multi-face blocks
       like Nether warped_nylium into cream-white side stripes. Opt-in via
       DH_USE_TEXTURES 1 in settings.glsl. */
    vec3 baseCol = vColor;
    vec3 wN = (dot(worldNormal, worldNormal) > 1.0e-8) ? normalize(worldNormal) : vec3(0.0, 1.0, 0.0);
    #if DH_USE_TEXTURES == 1 && defined(DISTANT_HORIZONS_TEXTURES)
    if (dh_hasTexture())
    {
        vec4 dhTex = dh_sampleTexture();
        vec3 modTex = clamp(dhTex.rgb * 2.0, vec3(0.55), vec3(1.35));
        baseCol = mix(baseCol, clamp(baseCol * modTex, 0.0, 1.0), dhTex.a);
    }
    #else
    vec3 microPos = floor((cameraPosition + relPos - wN * 0.02) * 4.0);
    float microN = lumen_hash21(microPos.xz + microPos.y * 17.3);
    baseCol *= (0.93 + 0.14 * microN);
    #endif
    vec3 albedo = lumen_srgb_to_linear(baseCol);
    vec3 N = (dot(normalView, normalView) > 1.0e-8) ? normalize(normalView) : vec3(0.0, 1.0, 0.0);
    float day = lumen_day_factor(sunElev);

    vec3 ambient = lumen_ambient(wN, skyLight, day);
    vec3 blockTerm = TORCHLIGHT_COLOR * lumen_block_light_factor(blockLight);

    /* Sample real shadow map inside shadow frustum (smoothly fades to 1.0 at
       the shadow map border); distant DH terrain receives screen-space shadows
       plus matching directional height fog in deferred.fsh. */
    float ndotl = max(dot(N, sunDirView), 0.0);
    float moon = lumen_moon_factor(sunElev) * (1.0 - rainStrength * 0.70);
    float ndotlMoon = max(dot(N, -sunDirView), 0.0);
    float activeNdotL = mix(ndotlMoon, ndotl, step(-0.02, sunElev));
    float vDotS = max(dot(normalize(viewPosFrag), sunDirView), 0.0);
    float dhBackPhase = 0.12 + 0.88 * (vDotS * vDotS * vDotS);
    float dhSss = isDhLeaves * dhBackPhase * (1.0 - ndotl * 0.60) * FOLIAGE_SSS_STRENGTH;
    #if defined(DIMENSION_END) || defined(DIMENSION_NETHER)
    float shadow = 1.0;
    #else
    float sunOcc = lumen_sun_occlusion(skyLight);
    float hasDirect = max((ndotl + dhSss) * day, max(ndotlMoon * moon, activeNdotL * (day + moon)));
    float shadow = 0.0;
    if (sunOcc > 0.0 && hasDirect > 1.0e-5)
    {
        shadow = lumen_shadow(shadowClip, 0.0006 + (1.0 - activeNdotL) * 0.0009, gl_FragCoord.xy) * sunOcc;
    }
    #endif
    vec3 direct = (sunColor * (ndotl + dhSss) * day * SUN_STRENGTH + MOON_COLOR * ndotlMoon * moon * MOON_STRENGTH) * shadow;

    float dhEmissive = max(smoothstep(0.90, 0.99, blockLight), dhEmissiveMat);
    vec3 lightSum = ambient + blockTerm + direct + vec3(0.85) * dhEmissive;
    vec3 color = albedo * lightSum;
    float directRatio = luma(direct) / max(luma(lightSum), 1.0e-5);

    /* Gate deferred screen-space shadow outside real shadowtex1 coverage so
       overlap near the vanilla-DH border never double-shadows. */
    float shInside = 0.0;
    #if !defined(DIMENSION_END) && !defined(DIMENSION_NETHER)
    vec2 shXY = shadowClip.xy / ((1.0 - SHADOW_DISTORT_BIAS) + length(shadowClip.xy) * SHADOW_DISTORT_BIAS);
    vec2 shUV = shXY * 0.5 + 0.5;
    vec2 shEdge = min(shUV, vec2(1.0) - shUV);
    shInside = smoothstep(0.0, 0.06, min(shEdge.x, shEdge.y));
    #endif

    gl_FragData[0] = vec4(color, 1.0);
    gl_FragData[1] = vec4(lumen_oct_encode(N) * 0.5 + 0.5, saturate(directRatio * (1.0 - shInside)), 0.0);
}
