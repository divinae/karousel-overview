#version 440
// a window's part of its desktop's blurred wallpaper, blurred once for all of its windows
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // where the window is in the wallpaper, 0..1: x, y, width, height
    vec4 sourceRect;
};
layout(binding = 1) uniform sampler2D source;

void main() {
    // outside the wallpaper, e.g. columns off the screen, its edge is stretched
    vec2 uv = clamp(sourceRect.xy + qt_TexCoord0 * sourceRect.zw, vec2(0.0), vec2(1.0));
    fragColor = texture(source, uv) * qt_Opacity;
}
