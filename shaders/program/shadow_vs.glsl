/* Canonical shadow vertex shader with Shadow Map Distortion (high player-near
   resolution, matching lumen_shadow() in lib/common.glsl) and Iris light-block
   voxelization into the 64x32x64 3D colored blocklight volume. */
#include "/lib/settings.glsl"
#include "/lib/scene_uniforms.glsl"
#include "/lib/common.glsl"

attribute vec4 mc_Entity;
attribute vec4 at_midBlock;

uniform mat4 shadowModelViewInverse;
uniform int renderStage;
uniform int blockEntityId;
layout(rgba8) uniform writeonly image3D lumenVoxelB;

varying vec2 texcoord;
varying float vAlpha;
varying float vOpaque;

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vAlpha = gl_Color.a;
    vOpaque = 0.0;
    #ifdef MC_RENDER_STAGE_TERRAIN_SOLID
    if (renderStage == MC_RENDER_STAGE_TERRAIN_SOLID) vOpaque = 1.0;
    #endif
    vec4 clip = ftransform();
    float dist = length(clip.xy);
    float factor = (1.0 - SHADOW_DISTORT_BIAS) + dist * SHADOW_DISTORT_BIAS;
    clip.xy /= factor;
    clip.z *= 0.25;
    gl_Position = clip;

    #if COLORED_BLOCKLIGHT_ENABLE == 1
    bool maybeTerrainLight = (mc_Entity.x >= 10008.5 && mc_Entity.x <= 10017.5);
    bool maybeBELight = (blockEntityId == 10018 || blockEntityId == 10019);
    if (maybeTerrainLight || maybeBELight)
    {
        bool isTerrainStage = true;
        bool isBlockEntityStage = false;
        #ifdef MC_RENDER_STAGE_ENTITIES
        if (renderStage == MC_RENDER_STAGE_ENTITIES) isTerrainStage = false;
        #endif
        #ifdef MC_RENDER_STAGE_BLOCK_ENTITIES
        if (renderStage == MC_RENDER_STAGE_BLOCK_ENTITIES) { isTerrainStage = false; isBlockEntityStage = true; }
        #endif
        #ifdef MC_RENDER_STAGE_PARTICLES
        if (renderStage == MC_RENDER_STAGE_PARTICLES) isTerrainStage = false;
        #endif
        #ifdef MC_RENDER_STAGE_HAND_SOLID
        if (renderStage == MC_RENDER_STAGE_HAND_SOLID) isTerrainStage = false;
        #endif
        #ifdef MC_RENDER_STAGE_HAND_TRANSLUCENT
        if (renderStage == MC_RENDER_STAGE_HAND_TRANSLUCENT) isTerrainStage = false;
        #endif
        #ifdef MC_RENDER_STAGE_OUTLINE
        if (renderStage == MC_RENDER_STAGE_OUTLINE) isTerrainStage = false;
        #endif
        #ifdef MC_RENDER_STAGE_TRIPWIRE
        if (renderStage == MC_RENDER_STAGE_TRIPWIRE) isTerrainStage = false;
        #endif
        #ifdef MC_RENDER_STAGE_WEATHER
        if (renderStage == MC_RENDER_STAGE_WEATHER) isTerrainStage = false;
        #endif
        #ifdef MC_RENDER_STAGE_WORLD_BORDER
        if (renderStage == MC_RENDER_STAGE_WORLD_BORDER) isTerrainStage = false;
        #endif
        #ifdef MC_RENDER_STAGE_DEBUG
        if (renderStage == MC_RENDER_STAGE_DEBUG) isTerrainStage = false;
        #endif

        if (isTerrainStage && maybeTerrainLight && ((gl_VertexID & 1) == 0))
        {
            bool hasMid = dot(at_midBlock.xyz, at_midBlock.xyz) > 0.25;
            vec3 midPos = gl_Vertex.xyz + at_midBlock.xyz / 64.0;
            vec3 playerVert = (shadowModelViewInverse * (gl_ModelViewMatrix * gl_Vertex)).xyz;
            vec3 wNorm = normalize(mat3(shadowModelViewInverse) * (gl_NormalMatrix * gl_Normal));
            vec3 playerMid = hasMid
                ? (shadowModelViewInverse * (gl_ModelViewMatrix * vec4(midPos, 1.0))).xyz
                : (playerVert - wNorm * 0.25);
            ivec3 vPos = ivec3(floor(playerMid + fract(cameraPosition))) + ivec3(32, 16, 32);
            if (vPos.x >= 0 && vPos.x < 64 && vPos.y >= 0 && vPos.y < 32 && vPos.z >= 0 && vPos.z < 64)
            {
                float emitLvl = (at_midBlock.w > 0.5 && at_midBlock.w <= 15.5) ? at_midBlock.w : 12.0;
                float emitScale = 0.68 + 0.32 * clamp(emitLvl / 15.0, 0.0, 1.0);
                vec3 lightCol = lumen_block_light_color(mc_Entity.x) * emitScale;
                imageStore(lumenVoxelB, vPos, vec4(lightCol, 1.0));
            }
        }
        else if (isBlockEntityStage && maybeBELight)
        {
            vec3 playerBE = (shadowModelViewInverse * (gl_ModelViewMatrix * gl_Vertex)).xyz + vec3(0.0, 0.02, 0.0);
            ivec3 vPos = ivec3(floor(playerBE + fract(cameraPosition))) + ivec3(32, 16, 32);
            if (vPos.x >= 0 && vPos.x < 64 && vPos.y >= 0 && vPos.y < 32 && vPos.z >= 0 && vPos.z < 64)
            {
                float emitScale = (blockEntityId == 10018) ? 1.0 : 0.83;
                vec3 lightCol = lumen_block_light_color(float(blockEntityId)) * emitScale;
                imageStore(lumenVoxelB, vPos, vec4(lightCol, 1.0));
            }
        }
    }
    #endif

    #if defined(DIMENSION_END) || defined(DIMENSION_NETHER)
    gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
    return;
    #else
    /* Water (10001/10004) and glass/ice (10002/10003) only draw after shadowtex1
       is copied into unused shadowtex0; clip them in VS to skip all rasterization. */
    if (mc_Entity.x >= 10000.5 && mc_Entity.x <= 10004.5)
    {
        gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
        return;
    }
    #endif
}
