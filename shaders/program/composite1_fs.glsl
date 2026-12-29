/* DRAWBUFFERS:0 */
/* Phase 4B: half-resolution inline soft-knee bloom extract + 5-tap Kawase H blur.
   Reads colortex2 directly at 0.5x (hardware 2x2 bilinear downsample), eliminating
   the full-resolution colortex3 MRT write in composite (-8.3 MB/frame). */
#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"

uniform sampler2D colortex2;

vec3 lumen_extract_bloom(vec3 c, float gain)
{
    vec3 pos = max(c, vec3(0.0));
    float br = max(max(pos.r, pos.g), pos.b);
    float knee = max(br - BLOOM_THRESHOLD, 0.0);
    float soft = knee / (knee + 0.85);
    return pos * ((soft / max(br, 1.0e-4)) * gain);
}

void main()
{
    vec2 px = vec2(1.0 / max(viewWidth, 1.0), 1.0 / max(viewHeight, 1.0));
    vec2 uvHalf = gl_FragCoord.xy * px;
    /* Guard for OptiFine where scale.composite1 is ignored (keeps quadrant clean). */
    if (uvHalf.x > 0.505 || uvHalf.y > 0.505) discard;

    vec2 uv = uvHalf * 2.0;
    float hx = 1.0 + rainStrength * 0.45;
    float gain = 0.85 + rainStrength * 0.40;
    vec3 sum = lumen_extract_bloom(texture2D(colortex2, clamp(uv, vec2(0.001), vec2(0.999))).rgb, gain) * 0.28;
    sum += lumen_extract_bloom(texture2D(colortex2, clamp(uv + vec2( 2.0 * hx,  0.5) * px, vec2(0.001), vec2(0.999))).rgb, gain) * 0.22;
    sum += lumen_extract_bloom(texture2D(colortex2, clamp(uv + vec2(-2.0 * hx, -0.5) * px, vec2(0.001), vec2(0.999))).rgb, gain) * 0.22;
    sum += lumen_extract_bloom(texture2D(colortex2, clamp(uv + vec2( 5.5 * hx, -0.5) * px, vec2(0.001), vec2(0.999))).rgb, gain) * 0.14;
    sum += lumen_extract_bloom(texture2D(colortex2, clamp(uv + vec2(-5.5 * hx,  0.5) * px, vec2(0.001), vec2(0.999))).rgb, gain) * 0.14;

    gl_FragData[0] = vec4(sum, 1.0);
}
