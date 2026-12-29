/* DRAWBUFFERS:0 */
#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/shadow.glsl"
#include "/lib/voxel_light.glsl"

uniform sampler2D texture;

varying vec2 texCoord;
varying vec3 lmColor;
varying float blockLight;
varying float skyLight;
varying vec3 normalView;
varying vec3 worldNormal;
varying vec3 playerPosV;
varying vec3 shadowClip;
varying vec3 sunDirView;
varying vec3 sunColor;
varying float sunElev;

void main()
{
    vec4 texel = texture2D(texture, texCoord);

    /* Linearize the sRGB texture before lighting, matching terrain/entities. */
    vec3 albedo = lumen_srgb_to_linear(texel.rgb * lmColor);
    vec3 N = normalize(normalView);
    vec3 wNorm = normalize(worldNormal);
    float day = lumen_day_factor(sunElev);

    /* Unified hemisphere ambient + ground-bounce pseudo-GI + warm baked block light. */
    vec3 ambient = lumen_ambient(wNorm, skyLight, day);
    vec3 blockTerm = lumen_placed_blocklight_color(playerPosV, wNorm, blockLight) * lumen_block_light_factor(blockLight);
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
    vec3 direct = (sunColor * ndotl * day * SUN_STRENGTH + MOON_COLOR * ndotlMoon * moon * MOON_STRENGTH) * shadow;

    vec3 color = albedo * (ambient + blockTerm + direct);
    gl_FragData[0] = vec4(color, texel.a);
}
