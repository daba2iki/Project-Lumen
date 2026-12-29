/* DRAWBUFFERS:01 */
#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/shadow.glsl"
#include "/lib/water.glsl"

uniform sampler2D depthtex0;
uniform sampler2D dhDepthTex1;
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
varying float isDhWater;

void main()
{
    /* Depth guard: only render where main depth is cleared sky. */
    vec2 uv = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
    float z01 = texture2D(depthtex0, uv).r;
    if (z01 < 0.999999) discard;

    /* Per-pixel relPos reconstruction + cutoff matching dh_terrain. */
    vec4 vp = dhProjectionInverse * vec4(vec3(uv, gl_FragCoord.z) * 2.0 - 1.0, 1.0);
    if (abs(vp.w) < 1.0e-5) discard;
    vec3 viewPosFrag = vp.xyz / vp.w;
    vec3 relPos = (gbufferModelViewInverse * vec4(viewPosFrag, 1.0)).xyz;
    float cylDist = max(length(relPos.xz), abs(relPos.y));
    float dhMinDist = max(far * DH_CUTOFF_RATIO, far - 16.0);
    float dhFade = lumen_ign(gl_FragCoord.xy) * 4.0;
    if (cylDist < dhMinDist + dhFade) discard;

    float dist = length(relPos);
    vec3 vLin = lumen_srgb_to_linear(vColor);
    vec3 wNorm = (dot(worldNormal, worldNormal) > 1.0e-8) ? normalize(worldNormal) : vec3(0.0, 1.0, 0.0);
    vec3 NvBase = (dot(normalView, normalView) > 1.0e-8) ? normalize(normalView) : vec3(0.0, 1.0, 0.0);
    bool isWater = (isDhWater > 0.5);

    vec3 N = isWater
        ? lumen_water_normal(cameraPosition + relPos, float(worldTime) * WATER_WAVE_SPEED, dist)
        : wNorm;
    vec3 Nv = isWater ? normalize(mat3(gbufferModelView) * N) : NvBase;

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
    vec3 blockTerm = TORCHLIGHT_COLOR * lumen_block_light_factor(blockLight);

    if (isWater)
    {
        /* DH LOD water albedo matched to Endfield deep slate-olive / dark teal body. */
        float waveRelief = clamp(1.0 + (N.x + N.z) * 5.0, 0.80, 1.24);
        vec3 tint = mix(WATER_BODY_TINT, vLin * vec3(0.11, 0.18, 0.14), WATER_BIOME_MIX) * waveRelief;
        vec3 ambient = lumen_ambient(N, skyLight, day) + vec3(0.012, 0.026, 0.032) * skyLight * (0.35 + 0.65 * day);
        vec3 refr = tint * (ambient + blockTerm + direct);

        /* Beer-Lambert depth opacity against dhDepthTex1 (matches gbuffers_water). */
        float zDhOpaque = texture2D(dhDepthTex1, uv).r;
        float dDhOpaque = (zDhOpaque < 0.999999) ? lumen_dh_linear_depth(zDhOpaque, dhProjectionInverse) : (-viewPosFrag.z + 32.0);
        float waterDepth = max(dDhOpaque - (-viewPosFrag.z), 0.0);
        float depthFog = 1.0 - exp(-waterDepth * WATER_ABSORPTION);
        float alpha = (isEyeInWater == 1) ? 0.28 : mix(WATER_ALPHA_MIN, WATER_ALPHA_MAX, depthFog);

        gl_FragData[0] = vec4(refr, alpha);
        gl_FragData[1] = vec4(saturate(skyLight), saturate(shadow), saturate(wNorm.y * 0.5 + 0.5), 1.0);
    }
    else
    {
        /* Non-water DH translucent (ice, stained glass, portals): keep flat normal & albedo. */
        vec3 ambient = lumen_ambient(wNorm, skyLight, day);
        vec3 color = vLin * (ambient + blockTerm + direct);
        gl_FragData[0] = vec4(color, 0.55);
        gl_FragData[1] = vec4(lumen_oct_encode(wNorm) * 0.5 + 0.5, saturate(skyLight), 0.0);
    }
}
