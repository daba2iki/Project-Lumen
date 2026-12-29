#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"

varying vec2 vInvView;
varying float vExposure;

void main()
{
    gl_Position = vec4(gl_Vertex.xy * 2.0 - 1.0, 0.0, 1.0);
    vInvView = vec2(1.0 / max(viewWidth, 1.0), 1.0 / max(viewHeight, 1.0));

    /* Flicker-free temporally smoothed exposure from Iris eyeBrightnessSmooth. */
    float eyeSky = clamp(float(eyeBrightnessSmooth.y) / 240.0, 0.0, 1.0);
    float eyeBlk = clamp(float(eyeBrightnessSmooth.x) / 240.0, 0.0, 1.0);
    vec3 sunW = lumen_sun_world();
    #if defined(DIMENSION_END) || defined(DIMENSION_NETHER)
    float dayAdapt = 0.0;
    #else
    float dayAdapt = clamp(sunW.y * 5.0 + 0.12, 0.0, 1.0);
    #endif
    float sceneEnv = clamp(eyeSky * (0.45 + 0.55 * dayAdapt) * (1.0 - rainStrength * 0.30) + eyeBlk * 0.32, 0.0, 1.0);
    float targetExp = mix(EXPOSURE_MAX, EXPOSURE_MIN, sceneEnv);
    float autoExp = mix(1.0, targetExp, EXPOSURE_STRENGTH);
    vExposure = EXPOSURE * mix(1.0, autoExp, float(AUTO_EXPOSURE_ENABLE));
}
