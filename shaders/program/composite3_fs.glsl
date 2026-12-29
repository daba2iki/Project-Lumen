/* DRAWBUFFERS:0 */
/* Phase 3 step 5: HDR bloom blend, Auto-Exposure, Troy Sobotka AgX / ACES,
   Endfield cool-shadow / warm-highlight grading, subtle vignette, and sRGB. */
#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"
#include "/lib/common.glsl"

uniform sampler2D colortex2;
uniform sampler2D colortex3;

varying vec2 vInvView;
varying float vExposure;

vec3 lumen_agx_contrast(vec3 x)
{
    vec3 x2 = x * x;
    vec3 x4 = x2 * x2;
    return 15.5 * x4 * x2
         - 40.14 * x4 * x
         + 31.96 * x4
         - 6.868 * x2 * x
         + 0.4298 * x2
         + 0.1191 * x
         - 0.00232;
}

void main()
{
    vec2 uv = gl_FragCoord.xy * vInvView;
    vec3 color = max(texture2D(colortex2, uv).rgb, vec3(0.0));

    if (BLOOM_ENABLE == 1)
    {
        vec4 bloomData = texture2D(colortex3, clamp(uv * 0.5, vec2(0.001), vec2(0.499)));
        color += max(bloomData.rgb, vec3(0.0)) * BLOOM_STRENGTH;
    }

    color *= vExposure;

    #if TONEMAP_MODE == 1
    /* Exact Troy Sobotka AgX with Endfield Punchy look (log2 [-12.47393, 4.026069]).
       Contrast & 2.2 linearization use Pade/quartic approximations (-6 vec3 pow/px). */
    mat3 agxInset = mat3(
        0.84247906, 0.04232824, 0.04237565,
        0.07843360, 0.87846864, 0.07843360,
        0.07922375, 0.07916613, 0.87914297);
    mat3 agxOutset = mat3(
         1.19687900, -0.05289685, -0.05297163,
        -0.09802088,  1.15190313, -0.09804345,
        -0.09902974, -0.09896118,  1.15107367);
    vec3 v = agxInset * max(color, vec3(0.0));
    v = clamp((log2(max(v, vec3(1.0e-10))) + 12.47393) / (4.026069 + 12.47393), 0.0, 1.0);
    v = clamp(lumen_agx_contrast(v), 0.0, 1.0);
    vec3 vc = (v * (0.30 + v)) / (0.44 + 0.86 * v);
    v = clamp(mix(v, vc, (GRADE_CONTRAST - 1.0) * (1.0 / 0.12)), 0.0, 1.0);
    float agxLum = dot(v, vec3(0.2126, 0.7152, 0.0722));
    v = max(mix(vec3(agxLum), v, GRADE_SATURATION), vec3(0.0));
    v = lumen_srgb_to_linear(v);
    color = clamp(agxOutset * v, 0.0, 1.0);
    #else
    color = clamp((color * (2.51 * color + 0.03)) / (color * (2.43 * color + 0.59) + 0.14), 0.0, 1.0);
    float acesLum = dot(color, vec3(0.2126, 0.7152, 0.0722));
    color = clamp(mix(vec3(acesLum), color, GRADE_SATURATION), 0.0, 1.0);
    #endif

    /* Subtle Endfield cool-shadow / warm-highlight balance in linear space. */
    float lum = dot(color, vec3(0.2126, 0.7152, 0.0722));
    vec3 gradeTint = mix(vec3(0.97, 0.995, 1.03), vec3(1.015, 1.005, 0.99), smoothstep(0.08, 0.65, lum));
    color = clamp(color * gradeTint, 0.0, 1.0);

    vec2 vd = uv - 0.5;
    color *= clamp(1.0 - 0.15 * dot(vd, vd), 0.0, 1.0);
    color = pow(max(color, vec3(0.0)), vec3(0.4545));

    gl_FragData[0] = vec4(color, 1.0);
}
