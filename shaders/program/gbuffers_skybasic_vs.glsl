#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"
#include "/lib/common.glsl"

varying vec3 sunColor;
varying vec3 vSunW;
varying float vDay;

void main()
{
    #ifdef DIMENSION_END
    gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
    sunColor = vec3(0.0);
    vSunW = vec3(0.0, 1.0, 0.0);
    vDay = 0.0;
    return;
    #endif

    vec4 clip = ftransform();
    gl_Position = clip;

    /* dirW is reconstructed PER-PIXEL in the fragment shader (the sky is a
       fullscreen quad; per-vertex direction + linear interpolation is only an
       affine approximation and biases the gradient). Only sun terms vary per
       frame, so those stay in the vertex shader. */
    vec3 sunW = lumen_sun_world();
    vSunW = sunW;
    vDay = lumen_day_factor(sunW.y);
    sunColor = lumen_sun_color(sunW.y);
}
