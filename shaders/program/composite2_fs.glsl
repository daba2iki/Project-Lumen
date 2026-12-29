/* DRAWBUFFERS:3 */
/* Phase 3 step 5: half-resolution 5-tap Kawase bloom pass 2 (rotated diamond
   vertical + diagonal blur inside the [0, 0.5] quadrant). */
#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"

uniform sampler2D colortex0;

void main()
{
    vec2 px = vec2(1.0 / max(viewWidth, 1.0), 1.0 / max(viewHeight, 1.0));
    vec2 uvHalf = gl_FragCoord.xy * px;
    if (uvHalf.x > 0.505 || uvHalf.y > 0.505) discard;

    vec2 bMin = vec2(0.001);
    vec2 bMax = vec2(0.499);
    vec3 bloom = texture2D(colortex0, clamp(uvHalf, bMin, bMax)).rgb * 0.24;
    bloom += texture2D(colortex0, clamp(uvHalf + vec2( 1.8,  1.2) * px, bMin, bMax)).rgb * 0.19;
    bloom += texture2D(colortex0, clamp(uvHalf + vec2(-1.8, -1.2) * px, bMin, bMax)).rgb * 0.19;
    bloom += texture2D(colortex0, clamp(uvHalf + vec2(-1.2,  2.6) * px, bMin, bMax)).rgb * 0.19;
    bloom += texture2D(colortex0, clamp(uvHalf + vec2( 1.2, -2.6) * px, bMin, bMax)).rgb * 0.19;

    gl_FragData[0] = vec4(bloom, 1.0);
}
