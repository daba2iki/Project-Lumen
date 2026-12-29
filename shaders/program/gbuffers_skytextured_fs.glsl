/* DRAWBUFFERS:01 */
#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"
#include "/lib/common.glsl"

uniform sampler2D texture;

varying vec2 texCoord;
varying vec4 vertexColor;

void main()
{
    #ifdef DIMENSION_END
    /* Discard Minecraft's End sky cube AND periodic additive end_flash quad
       (which otherwise draws a sharp bright purple square around the planet).
       deferred.fsh renders seamless 360-degree analytic End sky instead. */
    discard;
    #elif defined(DIMENSION_NETHER)
    discard;
    #else
    /* Overworld moon (sun and vanilla square stars disabled in shaders.properties). */
    vec4 texel = texture2D(texture, texCoord) * vertexColor;
    vec3 col = lumen_srgb_to_linear(texel.rgb);
    if (texel.a < 0.01 || luma(col) < 0.002) discard;

    vec2 ndc = gl_FragCoord.xy / vec2(viewWidth, viewHeight) * 2.0 - 1.0;
    vec3 dirV = normalize((gbufferProjectionInverse * vec4(ndc, -1.0, 1.0)).xyz);
    vec3 dirW = normalize(mat3(gbufferModelViewInverse) * dirV);
    float fade = smoothstep(0.0, 0.14, dirW.y) * (1.0 - rainStrength * 0.85);

    gl_FragData[0] = vec4(col * fade * 1.15, texel.a);
    gl_FragData[1] = vec4(0.0, 0.0, 0.0, 0.0);
    #endif
}
