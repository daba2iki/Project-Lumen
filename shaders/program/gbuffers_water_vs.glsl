#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"
#include "/lib/common.glsl"

attribute vec4 mc_Entity;

varying vec2 texCoord;
varying vec3 lmColor;
varying float blockLight;
varying float skyLight;
varying vec3 worldPos;
varying vec3 playerPosV;
varying float viewDepth;
varying vec3 worldNormal;
varying float blockId;
varying vec3 normalView;
varying vec3 shadowClip;
varying vec3 sunDirView;
varying vec3 sunColor;
varying float sunElev;

void main()
{
    gl_Position = ftransform();
    texCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    /* gl_Color = AO x tint only; baked block(x)/sky(y) light via
       gl_MultiTexCoord1.xy (current-pack convention). */
    lmColor = gl_Color.rgb;
    vec2 baked = lumen_baked_light((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy);
    blockLight = baked.x;
    skyLight = baked.y;
    /* Shadow-space clip position with the same radial distortion the shadow pass applies. */
    vec3 viewPos = (gl_ModelViewMatrix * gl_Vertex).xyz;
    vec3 playerPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
    worldPos = cameraPosition + playerPos;
    playerPosV = playerPos;
    viewDepth = -viewPos.z;
    vec3 nView = normalize(gl_NormalMatrix * gl_Normal);
    worldNormal = normalize(mat3(gbufferModelViewInverse) * nView);
    blockId = mc_Entity.x;
    normalView = gl_NormalMatrix * gl_Normal;
    vec4 clip4 = shadowProjection * shadowModelView * vec4(playerPos + worldNormal * 0.025, 1.0);
    vec3 clipPos = clip4.xyz;
    /* Undistorted; lumen_shadow() applies the shadow pass distortion. */
    shadowClip = clipPos;

    vec3 sunW = lumen_sun_world();
    sunDirView = normalize(mat3(gbufferModelView) * sunW);
    sunColor = lumen_sun_color(sunW.y);
    sunElev = sunW.y;
}
