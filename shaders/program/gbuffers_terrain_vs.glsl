#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"
#include "/lib/common.glsl"

attribute vec4 mc_Entity;
attribute vec4 at_tangent;
attribute vec2 mc_midTexCoord;

varying vec2 texCoord;
varying vec2 midTexCoord;
varying vec3 lmColor;
varying float blockLight;
varying float skyLight;
varying vec3 worldNormal;
varying vec3 tangentW;
varying vec3 bitangentW;
varying float foliageType;
varying float matType;
varying vec3 viewPosV;
varying vec3 playerPosV;
varying vec3 shadowClip;
varying vec3 sunDirView;
varying vec3 sunDirWorld;
varying vec3 sunColor;
varying float sunElev;

void main()
{
    gl_Position = ftransform();
    texCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    midTexCoord = mc_midTexCoord;
    /* gl_Color = AO x tint only (no baked light in MC 26.x/Iris 1.12).
       Baked block(x)/sky(y) light: encoded levels in gl_MultiTexCoord1.xy. */
    lmColor = gl_Color.rgb;
    vec2 baked = lumen_baked_light((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy);
    blockLight = baked.x;
    skyLight = baked.y;
    vec3 nView = normalize(gl_NormalMatrix * gl_Normal);
    vec3 wNorm = normalize(mat3(gbufferModelViewInverse) * nView);
    bool isCrossPlant = abs(mc_Entity.x - 10005.0) < 0.5;
    bool isLeaves = abs(mc_Entity.x - 10006.0) < 0.5;
    bool isGlossy = abs(mc_Entity.x - 10008.0) < 0.5;
    bool isEmissive = (mc_Entity.x >= 10008.5 && mc_Entity.x <= 10019.5);
    foliageType = isCrossPlant ? 1.0 : (isLeaves ? 2.0 : 0.0);
    matType = isGlossy ? 1.0 : (isEmissive ? 2.0 : 0.0);

    if (isCrossPlant)
    {
        wNorm = vec3(0.0, 1.0, 0.0);
    }
    else if (isLeaves)
    {
        wNorm = normalize(mix(wNorm, vec3(0.0, 1.0, 0.0), 0.35));
    }
    worldNormal = wNorm;

    vec3 rawT = (length(at_tangent.xyz) > 0.01) ? at_tangent.xyz : vec3(1.0, 0.0, 0.0);
    vec3 tView = normalize(gl_NormalMatrix * rawT);
    vec3 tW = mat3(gbufferModelViewInverse) * tView;
    tW = tW - wNorm * dot(tW, wNorm);
    vec3 tFallback = normalize(cross(mix(vec3(0.0, 1.0, 0.0), vec3(1.0, 0.0, 0.0), step(0.85, abs(wNorm.y))), wNorm));
    tW = (length(tW) > 0.001) ? normalize(tW) : tFallback;
    float tSign = (abs(at_tangent.w) > 0.1) ? sign(at_tangent.w) : 1.0;
    tangentW = tW;
    bitangentW = cross(tW, wNorm) * tSign;

    /* Undistorted shadow-space clip position with normal-offset bias (tight
       for thin foliage so shadows under opaque blocks occlude cleanly). */
    vec3 viewPos = (gl_ModelViewMatrix * gl_Vertex).xyz;
    viewPosV = viewPos;
    vec3 playerPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;
    playerPosV = playerPos;
    float nBias = (isCrossPlant || isLeaves) ? 0.012 : 0.035;
    vec4 clip4 = shadowProjection * shadowModelView * vec4(playerPos + wNorm * nBias, 1.0);
    shadowClip = clip4.xyz;

    /* Sun direction in view & world space + tint from MC day cycle. */
    vec3 sunW = lumen_sun_world();
    sunDirWorld = sunW;
    sunDirView = normalize(mat3(gbufferModelView) * sunW);
    sunColor = lumen_sun_color(sunW.y);
    sunElev = sunW.y;
}
