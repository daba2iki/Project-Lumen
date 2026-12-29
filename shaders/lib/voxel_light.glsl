/* Project Lumen — 1-tap trilinear 3D placed-blocklight color lookup.
   Include ONLY in gbuffers fragment passes after settings, scene_uniforms, common. */
#ifndef LUMEN_VOXEL_LIGHT_GLSL
#define LUMEN_VOXEL_LIGHT_GLSL

uniform sampler3D lumenVoxelSampA;

vec3 lumen_placed_blocklight_color(vec3 playerPos, vec3 worldN, float blockLight)
{
    #if COLORED_BLOCKLIGHT_ENABLE == 1
    vec3 vCoord = (playerPos + fract(cameraPosition) + worldN * 0.25 + vec3(32.0, 16.0, 32.0))
                * vec3(1.0 / 64.0, 1.0 / 32.0, 1.0 / 64.0);
    vec3 edge = min(vCoord, vec3(1.0) - vCoord);
    float minEdge = min(edge.x, min(edge.y, edge.z));
    if (blockLight <= 0.001 || minEdge <= 0.0) return TORCHLIGHT_COLOR;

    float inVol = smoothstep(0.0, 0.08, minEdge);
    vec3 vCol = texture3D(lumenVoxelSampA, clamp(vCoord, vec3(0.008), vec3(0.992))).rgb;
    float vMax = max(vCol.r, max(vCol.g, vCol.b));
    vec3 normCol = vCol / max(vMax, 1.0e-4);
    float blend = smoothstep(0.005, 0.022, vMax) * inVol;
    return mix(TORCHLIGHT_COLOR, normCol, blend);
    #else
    return TORCHLIGHT_COLOR;
    #endif
}

#endif /* LUMEN_VOXEL_LIGHT_GLSL */
