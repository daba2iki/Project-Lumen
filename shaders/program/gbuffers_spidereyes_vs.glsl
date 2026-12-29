varying vec2 texCoord;
varying vec4 vertexColor;

void main()
{
    /* Match gbuffers_entities.vsh's exact ftransform() for bit-exact depth
       invariance on coplanar spider/enderman/phantom eye overlay meshes. */
    gl_Position = ftransform();
    texCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vertexColor = gl_Color;
}
