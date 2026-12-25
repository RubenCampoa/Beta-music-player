#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 itemSize;
    float cornerRadius;
    float imageScale;
    float imageOpacity;
};

layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 size = max(itemSize, vec2(1.0));
    vec2 halfSize = size * 0.5;
    vec2 p = qt_TexCoord0 * size - halfSize;

    float r = clamp(cornerRadius, 0.0, min(halfSize.x, halfSize.y));
    vec2 q = abs(p) - (halfSize - vec2(r));
    float d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;

    // 亚像素解析抗锯齿：无论 20px 头像还是 500px 大封面均零锯齿
    float aa = max(fwidth(d), 0.65);
    float maskAlpha = 1.0 - smoothstep(-aa, aa, d);
    if (maskAlpha <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    float sc = max(imageScale, 0.01);
    vec2 uv = (qt_TexCoord0 - vec2(0.5)) / sc + vec2(0.5);
    vec4 tex = texture(source, clamp(uv, vec2(0.0), vec2(1.0)));

    // Qt texture is premultiplied; scale all channels uniformly by mask & opacity
    float factor = maskAlpha * clamp(imageOpacity, 0.0, 1.0) * qt_Opacity;
    fragColor = tex * factor;
}
