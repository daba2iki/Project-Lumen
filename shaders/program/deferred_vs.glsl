#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"
#include "/lib/common.glsl"

varying vec2 vInvView;
varying float vAspectX;
varying vec3 vSunW;
varying vec3 vSunDirV;
varying vec3 vSunCol;
varying float vDay;
varying float vMoon;
varying float vAirDensity;
varying vec3 vHeldCol1;
varying vec3 vHeldCol2;
varying float vHeldFlick1;
varying float vHeldFlick2;

void main()
{
    /* Full-screen quad: MC supplies a two-triangle quad in clip-ready space. */
    gl_Position = vec4(gl_Vertex.xy * 2.0 - 1.0, 0.0, 1.0);
    float invW = 1.0 / max(viewWidth, 1.0);
    vInvView = vec2(invW, 1.0 / max(viewHeight, 1.0));
    vAspectX = viewHeight * invW;

    vec3 sunW = lumen_sun_world();
    vSunW = sunW;
    vSunDirV = normalize(mat3(gbufferModelView) * sunW);
    vSunCol = lumen_sun_color(sunW.y);
    vDay = lumen_day_factor(sunW.y);
    vMoon = lumen_moon_factor(sunW.y) * (1.0 - rainStrength * 0.70);
    vAirDensity = 0.0012 + rainStrength * 0.003;

    float steady1 = 0.0;
    float steady2 = 0.0;
    vHeldCol1 = lumen_held_light_color(heldItemId, steady1);
    vHeldCol2 = lumen_held_light_color(heldItemId2, steady2);
    float flickBase = (lumen_vnoise2(vec2(frameTimeCounter * 3.8, 1.7)) - 0.5) * DYN_LIGHT_FLICKER;
    vHeldFlick1 = 1.0 + flickBase * (1.0 - steady1);
    vHeldFlick2 = 1.0 + flickBase * (1.0 - steady2);
}
