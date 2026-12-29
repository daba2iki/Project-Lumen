#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"
#include "/lib/common.glsl"

/* Distant Horizons LOD water program. All working packs (iterationT, Sundial,
   Complementary, Mellow) ship dh_water; without it DH water falls back to the
   opaque dh_terrain and LOD water renders as solid patches over nearby blocks. */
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
varying float isDhWater;

void main()
{
    gl_Position = dhProjection * gl_ModelViewMatrix * gl_Vertex;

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

    vec4 clip4 = shadowProjection * shadowModelView * vec4(playerPos + worldNormal * 0.05, 1.0);
    shadowClip = clip4.xyz;

    vec3 sunW = lumen_sun_world();
    sunDirView = normalize(mat3(gbufferModelView) * sunW);
    sunColor = lumen_sun_color(sunW.y);
    sunElev = sunW.y;

    #ifdef DH_BLOCK_WATER
    isDhWater = (dhMaterialId == DH_BLOCK_WATER) ? 1.0 : 0.0;
    #else
    isDhWater = 1.0;
    #endif
}
