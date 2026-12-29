/* DRAWBUFFERS:01 */
/* colortex1.a = 0.0 on every sky pixel keeps the water mask fresh frame-wide
   (without this, sky pixels keep last frame's mask -> ghost SSR over sky). */
#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/atmosphere.glsl"

varying vec3 sunColor;
varying vec3 vSunW;
varying float vDay;

void main()
{
    /* Reconstruct the view direction per-pixel from the fullscreen-quad NDC. */
    vec2 ndc = gl_FragCoord.xy / vec2(viewWidth, viewHeight) * 2.0 - 1.0;
    vec3 dirV = normalize((gbufferProjectionInverse * vec4(ndc, -1.0, 1.0)).xyz);
    vec3 dirW = normalize(mat3(gbufferModelViewInverse) * dirV);

    #ifdef DIMENSION_END
    /* Discard Minecraft's End upper sky octagon and vanilla stars so they never
       write depth or darken the upper half of deferred.fsh's 360-deg End sky. */
    discard;
    #elif defined(DIMENSION_NETHER)
    vec3 sky = lumen_dim_sky(dirW, vec3(0.0, 1.0, 0.0), 0.0, vec3(0.0), frameTimeCounter);
    gl_FragData[0] = vec4(sky, 1.0);
    gl_FragData[1] = vec4(0.0, 0.0, 0.0, 0.0);
    #else
    vec3 sky = lumen_overworld_sky(dirW, vSunW, vDay, sunColor);
    float planetMask = 0.0;
    if (SKY_PLANET_ENABLE == 1 && dirW.y > -0.05)
    {
        sky = lumen_sky_planet(sky, dirW, vSunW, vDay, sunColor, planetMask);
    }
    float cloudAlpha = 0.0;
    if (CLOUD_ENABLE == 1 && dirW.y > 0.015)
    {
        sky = lumen_clouds_full(sky, dirW, vSunW, vDay, sunColor, frameTimeCounter, cloudAlpha);
    }
    if (vDay < 0.999 && dirW.y > 0.06 && cloudAlpha < 0.999 && rainStrength < 0.999)
    {
        sky += lumen_stars(dirW, vDay, saturate(cloudAlpha + planetMask));
    }

    /* Alpha 1.0 marks sky pixels so composite/final can skip fog on them.
       colortex1 zero-write: fresh water-mask base for the SSR pass. */
    gl_FragData[0] = vec4(sky, 1.0);
    gl_FragData[1] = vec4(0.0, 0.0, 0.0, 0.0);
    #endif
}
