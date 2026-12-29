/* Post-shadow synchronization barrier trigger (1x1x1): forces Iris to issue
   glMemoryBarrier after shadow.vsh imageStore writes before shadowcomp1.csh. */
layout(local_size_x = 1, local_size_y = 1, local_size_z = 1) in;
const ivec3 workGroups = ivec3(1, 1, 1);

void main()
{
}
