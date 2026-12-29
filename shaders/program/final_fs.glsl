/* Phase 3 step 5: lightweight FXAA + final IGN dither on display-referred sRGB colortex0. */
#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"

uniform sampler2D colortex0;

float lumen_fxaa_luma(vec3 c)
{
    return dot(c, vec3(0.299, 0.587, 0.114));
}

void main()
{
    vec2 px = vec2(1.0 / max(viewWidth, 1.0), 1.0 / max(viewHeight, 1.0));
    vec2 uv = gl_FragCoord.xy * px;

    vec3 rgbM = texture2D(colortex0, uv).rgb;
    vec3 color = rgbM;

    if (FXAA_ENABLE == 1)
    {
        vec3 rgbNW = texture2D(colortex0, clamp(uv + vec2(-1.0, -1.0) * px, vec2(0.001), vec2(0.999))).rgb;
        vec3 rgbNE = texture2D(colortex0, clamp(uv + vec2( 1.0, -1.0) * px, vec2(0.001), vec2(0.999))).rgb;
        vec3 rgbSW = texture2D(colortex0, clamp(uv + vec2(-1.0,  1.0) * px, vec2(0.001), vec2(0.999))).rgb;
        vec3 rgbSE = texture2D(colortex0, clamp(uv + vec2( 1.0,  1.0) * px, vec2(0.001), vec2(0.999))).rgb;

        float lM  = lumen_fxaa_luma(rgbM);
        float lNW = lumen_fxaa_luma(rgbNW);
        float lNE = lumen_fxaa_luma(rgbNE);
        float lSW = lumen_fxaa_luma(rgbSW);
        float lSE = lumen_fxaa_luma(rgbSE);

        float lMin = min(lM, min(min(lNW, lNE), min(lSW, lSE)));
        float lMax = max(lM, max(max(lNW, lNE), max(lSW, lSE)));
        if ((lMax - lMin) >= max(FXAA_EDGE_THRESH, lMax * 0.125))
        {
            vec2 dir = vec2(-((lNW + lNE) - (lSW + lSE)), (lNW + lSW) - (lNE + lSE));
            float dirReduce = max((lNW + lNE + lSW + lSE) * 0.03125, 1.0 / 128.0);
            float rcpDirMin = 1.0 / (min(abs(dir.x), abs(dir.y)) + dirReduce);
            dir = clamp(dir * rcpDirMin, vec2(-4.0), vec2(4.0)) * px;

            vec3 rgbA = 0.5 * (
                texture2D(colortex0, clamp(uv + dir * (1.0 / 3.0 - 0.5), vec2(0.001), vec2(0.999))).rgb +
                texture2D(colortex0, clamp(uv + dir * (2.0 / 3.0 - 0.5), vec2(0.001), vec2(0.999))).rgb
            );
            float lA = lumen_fxaa_luma(rgbA);
            color = (lA < lMin || lA > lMax) ? rgbM : rgbA;
        }
    }

    float ign = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
    color = clamp(color + (ign - 0.5) / 255.0, 0.0, 1.0);

    gl_FragColor = vec4(color, 1.0);
}
