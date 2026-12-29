#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"
#include "/lib/common.glsl"

/* Distant Horizons LOD terrain program. Presence of this program is what Iris
   checks for DH compatibility (DHCompatInternal.incompatiblePack == missing
   dh_terrain). DH geometry uses its own projection with different near/far. */
uniform mat4 dhProjection;

varying vec3 vColor;
varying float blockLight;
varying float skyLight;
varying vec3 normalView;
varying vec3 worldNormal;
varying vec3 shadowClip;
varying vec3 sunDirView;
varying vec3 sunColor;
varying float sunElev;
varying float dhEmissiveMat;
varying float isDhLeaves;

void main()
{
    gl_Position = dhProjection * gl_ModelViewMatrix * gl_Vertex;

    /* DH vertex color carries the albedo tint; baked block(x)/sky(y) light
       arrives encoded in gl_MultiTexCoord1 exactly like normal terrain
       (verified against iterationT's working DH program on this build). */
    vColor = gl_Color.rgb;
    vec2 baked = lumen_baked_light((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy);
    blockLight = baked.x;
    skyLight = baked.y;
    vec3 rawN = gl_NormalMatrix * gl_Normal;
    vec3 nView = (dot(rawN, rawN) > 1.0e-8) ? normalize(rawN) : vec3(0.0, 1.0, 0.0);
    normalView = nView;
    worldNormal = normalize(mat3(gbufferModelViewInverse) * nView);
    vec3 viewPos = (gl_ModelViewMatrix * gl_Vertex).xyz;
    vec3 playerPos = (gbufferModelViewInverse * vec4(viewPos, 1.0)).xyz;

    vec4 clip4 = shadowProjection * shadowModelView * vec4(playerPos + worldNormal * 0.045, 1.0);
    shadowClip = clip4.xyz;

    vec3 sunW = lumen_sun_world();
    sunDirView = normalize(mat3(gbufferModelView) * sunW);
    sunColor = lumen_sun_color(sunW.y);
    sunElev = sunW.y;

    float matEmissive = 0.0;
    #ifdef DH_BLOCK_LAVA
    if (dhMaterialId == DH_BLOCK_LAVA) matEmissive = 1.0;
    #endif
    #ifdef DH_BLOCK_ILLUMINATED
    if (dhMaterialId == DH_BLOCK_ILLUMINATED) matEmissive = 1.0;
    #endif
    dhEmissiveMat = matEmissive;

    float leavesFlag = 0.0;
    #ifdef DH_BLOCK_LEAVES
    if (dhMaterialId == DH_BLOCK_LEAVES)
    {
        leavesFlag = 1.0;
        worldNormal = normalize(mix(worldNormal, vec3(0.0, 1.0, 0.0), 0.35));
        normalView = normalize(mat3(gbufferModelView) * worldNormal);
    }
    #endif
    isDhLeaves = leavesFlag;
}
