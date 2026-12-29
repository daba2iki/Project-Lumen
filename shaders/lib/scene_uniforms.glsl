/* Scene uniforms shared by every pass (MC built-ins).
   Include AFTER the wrapper has declared its own uniforms/samplers. */
#ifndef SCENE_UNIFORMS_GLSL
#define SCENE_UNIFORMS_GLSL

uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform vec3 cameraPosition;
uniform vec3 cameraPositionFract;
uniform float near;
uniform float far;
uniform float viewWidth;
uniform float viewHeight;
uniform ivec2 atlasSize;
uniform int   isEyeInWater;
uniform ivec2 eyeBrightnessSmooth;
uniform int   heldItemId;
uniform int   heldItemId2;
uniform int   heldBlockLightValue;
uniform int   heldBlockLightValue2;
uniform int   worldTime;
uniform float frameTimeCounter;
uniform float rainStrength;
uniform float wetness;
uniform float sunPathRotation;
uniform mat4  shadowModelView;
uniform mat4  shadowProjection;

/* Iris/OptiFine built-in: sun direction in view space (length ~100), already
   including sunPathRotation and the day cycle. Iris does NOT provide pixelSize
   or viewSize, only viewWidth/viewHeight/aspectRatio. */
uniform vec3  sunPosition;

/* World-space sun direction (unit). sunW.y is the sun elevation.
   NOTE: do not derive this from sunAngle: in current Iris it is a [0,1) day
   fraction, not radians. sunPosition is the portable source of truth. */
vec3 lumen_sun_world()
{
    return normalize(mat3(gbufferModelViewInverse) * sunPosition);
}

#endif /* SCENE_UNIFORMS_GLSL */