#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"
#include "/lib/common.glsl"

varying vec2 vInvView;
varying vec3 vSunW;
varying vec3 vSunCol;
varying float vDay;
varying float vAirDensity;

void main()
{
    /* Full-screen quad: MC supplies a two-triangle quad in clip-ready space. */
    gl_Position = vec4(gl_Vertex.xy * 2.0 - 1.0, 0.0, 1.0);
    vInvView = vec2(1.0 / max(viewWidth, 1.0), 1.0 / max(viewHeight, 1.0));
    vec3 sunW = lumen_sun_world();
    vSunW = sunW;
    vSunCol = lumen_sun_color(sunW.y);
    vDay = lumen_day_factor(sunW.y);
    vAirDensity = 0.0012 + rainStrength * 0.003;
}
