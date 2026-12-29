/* DRAWBUFFERS:0 */
#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"
#include "/lib/common.glsl"

uniform sampler2D texture;

varying vec2 texCoord;
varying vec4 vertexColor;
varying float blockLight;
varying float skyLight;
varying float vDay;
varying vec3 vDirectUnocc;

void main()
{
    vec4 texel = texture2D(texture, texCoord);
    float alpha = saturate(texel.a * vertexColor.a);
    if (alpha < 0.01) discard;

    vec3 rawCol = texel.rgb * vertexColor.rgb;
    vec3 albedo = lumen_srgb_to_linear(rawCol);

    /* Soften hyper-saturated vanilla cobalt-blue rain splash / water drip
       particles into misty translucent droplets that harmonize with water
       and lighting (while preserving cyan soul-flames & purple portal sparks). */
    bool isWaterSplash = (rawCol.b > 1.15 * (rawCol.r + rawCol.g) && rawCol.b > 0.40);
    if (isWaterSplash)
    {
        float gray = luma(albedo);
        albedo = mix(albedo, vec3(gray) * vec3(0.68, 0.84, 1.00), 0.78) * 0.75;
        alpha *= 0.65;
    }

    vec3 ambient = lumen_ambient(vec3(0.0, 1.0, 0.0), skyLight, vDay);
    vec3 blockTerm = TORCHLIGHT_COLOR * lumen_block_light_factor(blockLight);
    vec3 direct = vDirectUnocc * lumen_sun_occlusion(skyLight);
    vec3 lightSum = ambient + blockTerm + direct;
    #if defined(DIMENSION_NETHER) || defined(DIMENSION_END)
    /* Keep dark biome spores (e.g. warped_spore) from crushing into pure-black squares. */
    lightSum = max(lightSum, vec3(0.32));
    #endif

    /* Preserve full-bright emissive particles (flames, lava sparks, glow dots)
       which MC tags with max blockLight (~1.0 in gl_MultiTexCoord1.x). */
    float emissive = smoothstep(0.88, 0.99, blockLight) * (isWaterSplash ? 0.0 : 1.0);
    lightSum = mix(lightSum, max(lightSum, vec3(1.15)), emissive);

    vec3 color = albedo * lightSum;
    gl_FragData[0] = vec4(color, alpha);
}
