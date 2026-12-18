#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float rowCount;
    float wavePos;
    float feather;
    float unlitAlpha;
    float litAlpha;
    float glowStrength;
};

layout(binding = 1) uniform sampler2D source;

void main() {
    vec4 tex = texture(source, qt_TexCoord0);
    if (tex.a < 0.002) {
        fragColor = vec4(0.0);
        return;
    }

    float rows = max(1.0, rowCount);
    float rowIdx = floor(clamp(qt_TexCoord0.y * rows, 0.0, rows - 0.0001));
    float pos = rowIdx + qt_TexCoord0.x;

    // 严格保持 edge0 < edge1（HLSL/D3D11 规范要求），再用 1.0 - smoothstep 实现从左往右柔边覆盖。
    float halfFeather = max(0.03, feather * 0.5);
    float swept = 1.0 - smoothstep(wavePos - halfFeather, wavePos + halfFeather, pos);

    // 浪峰处柔和玻璃微光（严格保持预乘 Alpha 合法）
    float dist = (pos - wavePos) / max(0.03, feather * 0.52);
    float crest = exp(-dist * dist) * glowStrength;

    float alphaMul = clamp(mix(unlitAlpha, litAlpha, swept) + crest * 0.24, 0.0, 1.0);
    fragColor = tex * (alphaMul * qt_Opacity);
}
