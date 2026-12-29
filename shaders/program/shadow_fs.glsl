/* Shadow map resolution; keep in sync with SHADOW_MAP_SIZE in lib/settings.glsl. */
const int shadowMapResolution = 2048;

uniform sampler2D gtexture;
varying vec2 texcoord;
varying float vAlpha;
varying float vOpaque;

void main() {
    float a = 1.0;
    /* Skip gtexture alpha-test fetches on guaranteed opaque solid terrain chunks. */
    if (vOpaque < 0.5)
    {
        a = texture2D(gtexture, texcoord).a * vAlpha;
        /* Cutout blocks (leaves, grass, etc.) must not cast block-shaped shadows;
           match gbuffers_terrain discard threshold (0.5) to avoid fringe halos. */
        if (a < 0.5) discard;
    }
    gl_FragData[0] = vec4(0.0, 0.0, 0.0, a);
}
