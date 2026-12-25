#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float fadeStart;
    float tintAlpha;
    vec4 tintColor;
};

layout(binding = 1) uniform sampler2D source;

void main() {
    float y = clamp(qt_TexCoord0.y, 0.0, 1.0);
    // 真实 S 曲线透明度羽化：顶部完全模糊护字，底部平滑衰减至 0，彻底无硬切线
    float t = smoothstep(fadeStart, 1.0, y);
    float alpha = (1.0 - t) * (1.0 - t * 0.25);
    if (alpha <= 0.002) {
        fragColor = vec4(0.0);
        return;
    }

    vec4 tex = texture(source, qt_TexCoord0);
    vec3 rgb = (tex.a > 0.004) ? (tex.rgb / tex.a) : tex.rgb;
    vec3 col = mix(clamp(rgb, vec3(0.0), vec3(1.0)), tintColor.rgb, tintAlpha * (1.0 - t * 0.6));

    float outA = alpha * qt_Opacity;
    fragColor = vec4(col * outA, outA);
}
