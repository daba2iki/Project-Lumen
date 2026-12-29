#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"
#include "/lib/common.glsl"

varying vec2 texCoord;
varying vec4 vertexColor;
varying float blockLight;
varying float skyLight;
varying float vDay;
varying vec3 vDirectUnocc;

void main()
{
    gl_Position = ftransform();
    texCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vertexColor = gl_Color;

    vec2 baked = lumen_baked_light((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy);
    blockLight = baked.x;
    skyLight = baked.y;

    vec3 sunW = lumen_sun_world();
    vec3 sunCol = lumen_sun_color(sunW.y);
    float day = lumen_day_factor(sunW.y);
    float moon = lumen_moon_factor(sunW.y) * (1.0 - rainStrength * 0.70);
    vDay = day;
    vDirectUnocc = sunCol * 0.55 * day * SUN_STRENGTH + MOON_COLOR * 0.45 * moon * MOON_STRENGTH;
}
