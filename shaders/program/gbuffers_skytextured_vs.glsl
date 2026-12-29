varying vec2 texCoord;
varying vec4 vertexColor;

void main()
{
    #ifdef DIMENSION_END
    gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
    texCoord = vec2(0.0);
    vertexColor = vec4(0.0);
    return;
    #endif

    texCoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    vertexColor = gl_Color;
    gl_Position = ftransform();
}
