/* DRAWBUFFERS:0 */

uniform sampler2D texture;

varying vec2 texCoord;
varying vec4 vertexColor;

void main()
{
    vec4 texel = texture2D(texture, texCoord);
    if (texel.a < 0.01 || dot(texel.rgb, vec3(1.0)) < 0.01) discard;

    /* Emissive eye overlay linearized into HDR colortex0 with additive blend
       (SRC_ALPHA ONE ZERO ONE in shaders.properties); DRAWBUFFERS:0 leaves
       colortex1 untouched. */
    vec3 c = max(texel.rgb * vertexColor.rgb, vec3(0.0));
    vec3 color = (c * c) * (0.65 + c * (0.52 - 0.17 * c)) * 1.15;
    gl_FragData[0] = vec4(color, texel.a * vertexColor.a);
}
