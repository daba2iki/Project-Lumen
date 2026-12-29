#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"
#include "/lib/common.glsl"

varying vec2 texCoord;
varying vec3 lmColor;
varying float blockLight;
varying float skyLight;
varying vec3 normalView;
varying vec3 worldNormal;
varying vec3 playerPosV;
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
    vec3 nView = normalize(gl_NormalMatrix * gl_Normal);
    normalView = nView;
    worldNormal = normalize(mat3(gbufferModelViewInverse) * nView);

    /* Undistorted shadow-space clip position; lumen_shadow() applies the same
       radial distortion the shadow pass applies. */
    vec3 viewPos = (gl_ModelViewMatrix * gl_Vertex).xyz;
    vec3 playerPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
    playerPosV = playerPos;
    vec4 clip4 = shadowProjection * shadowModelView * vec4(playerPos + worldNormal * 0.035, 1.0);
    vec3 clipPos = clip4.xyz;
    shadowClip = clipPos;

    vec3 sunW = lumen_sun_world();
    sunDirView = normalize(mat3(gbufferModelView) * sunW);
    sunColor = lumen_sun_color(sunW.y);
    sunElev = sunW.y;
}
