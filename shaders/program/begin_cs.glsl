/* Project Lumen — 3D colored placed-blocklight propagation pass 1 (begin.csh).
   Shifts and diffuses lumenVoxelSampA -> lumenVoxelB before shadow.vsh injects
   current-frame emitter voxels (64x32x64 RGBA8, 1.0 MB L2-resident ping-pong).
   Uses a 10x10x10 shared memory tile to cut 3D texelFetch bandwidth ~3.6x. */
layout(local_size_x = 8, local_size_y = 8, local_size_z = 8) in;
const ivec3 workGroups = ivec3(8, 4, 8);

uniform vec3 cameraPosition;
uniform vec3 previousCameraPosition;
uniform sampler3D lumenVoxelSampA;
layout(rgba8) uniform writeonly image3D lumenVoxelB;

shared vec3 sTile[1000];

vec3 lumen_fetch_voxel_a(ivec3 p)
{
    if (p.x < 0 || p.x >= 64 || p.y < 0 || p.y >= 32 || p.z < 0 || p.z >= 64)
        return vec3(0.0);
    return texelFetch(lumenVoxelSampA, p, 0).rgb;
}

vec3 lumen_load_tile_a(ivec3 tileBase, int idx)
{
    int iz = idx / 100;
    int rem = idx - iz * 100;
    int iy = rem / 10;
    int ix = rem - iy * 10;
    return lumen_fetch_voxel_a(tileBase + ivec3(ix, iy, iz));
}

vec3 lumen_pick_brighter(vec3 a, vec3 b)
{
    float ma = max(a.r, max(a.g, a.b));
    float mb = max(b.r, max(b.g, b.b));
    return mix(a, b, clamp((mb - ma) * 12.5 + 0.5, 0.0, 1.0));
}

void main()
{
    ivec3 shift = ivec3(floor(cameraPosition) - floor(previousCameraPosition));
    ivec3 tileBase = ivec3(gl_WorkGroupID.xyz) * 8 - ivec3(1) + shift;
    int tid = int(gl_LocalInvocationIndex);
    sTile[tid] = lumen_load_tile_a(tileBase, tid);
    if (tid < 488)
    {
        sTile[tid + 512] = lumen_load_tile_a(tileBase, tid + 512);
    }
    barrier();

    ivec3 pos = ivec3(gl_GlobalInvocationID.xyz);
    ivec3 t = ivec3(gl_LocalInvocationID.xyz) + ivec3(1);
    int cIdx = (t.z * 10 + t.y) * 10 + t.x;

    vec3 c0 = sTile[cIdx];
    vec3 n1 = sTile[cIdx + 1];
    vec3 n2 = sTile[cIdx - 1];
    vec3 n3 = sTile[cIdx + 10];
    vec3 n4 = sTile[cIdx - 10];
    vec3 n5 = sTile[cIdx + 100];
    vec3 n6 = sTile[cIdx - 100];

    vec3 sum6 = n1 + n2 + n3 + n4 + n5 + n6;
    if (dot(sum6 + c0, vec3(1.0)) <= 1.0e-4)
    {
        imageStore(lumenVoxelB, pos, vec4(0.0));
        return;
    }

    vec3 dom6 = lumen_pick_brighter(n1, n2);
    dom6 = lumen_pick_brighter(dom6, n3);
    dom6 = lumen_pick_brighter(dom6, n4);
    dom6 = lumen_pick_brighter(dom6, n5);
    dom6 = lumen_pick_brighter(dom6, n6);
    dom6 = lumen_pick_brighter(dom6, c0 * 0.94);

    vec3 avg6 = sum6 * (1.0 / 6.0);
    vec3 col = mix(avg6, dom6, 0.60) * 0.88;
    float cMax = max(col.r, max(col.g, col.b));
    vec3 outCol = col * max(1.0 - 0.0018 / max(cMax, 1.0e-5), 0.0);
    imageStore(lumenVoxelB, pos, vec4(outCol, 0.0));
}
