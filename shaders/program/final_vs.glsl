void main()
{
    /* Full-screen quad: MC supplies a two-triangle quad in clip-ready space. */
    gl_Position = vec4(gl_Vertex.xy * 2.0 - 1.0, 0.0, 1.0);
}
