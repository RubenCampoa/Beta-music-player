#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 itemSize;
    vec2 sourceOffset;
    vec2 sourceSize;
    float cornerRadius;
    float darkMode;
    vec4 tintColor;
};

vec4 edgeSDF(vec2 pos, vec2 halfSize, float radius) {
    vec2 q = pos - halfSize;
    float r = clamp(radius, 0.0, min(halfSize.x, halfSize.y));
    vec2 a = abs(q) - (halfSize - vec2(r));
    vec2 m = max(a, vec2(0.0));
    float mLen = length(m);
    float signedInside = r - mLen - min(max(a.x, a.y), 0.0);
    vec2 n = vec2(0.0);
    if (mLen > 0.0001) {
        n = sign(q) * (m / mLen);
    } else if (a.x > a.y) {
        n.x = (q.x >= 0.0) ? 1.0 : -1.0;
    } else {
        n.y = (q.y >= 0.0) ? 1.0 : -1.0;
    }
    return vec4(n, max(signedInside, 0.0), signedInside);
}

layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 size = max(itemSize, vec2(2.0));
    vec2 halfSize = size * 0.5;
    vec2 pos = qt_TexCoord0 * size;

    vec4 e = edgeSDF(pos, halfSize, cornerRadius);
    float aa = max(fwidth(e.w), 0.65);
    float shapeAlpha = smoothstep(-aa, aa, e.w);
    if (shapeAlpha <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    vec2 uv = (pos + sourceOffset) / max(sourceSize, vec2(1.0));
    uv = clamp(uv, vec2(0.001), vec2(0.999));
    vec4 bg = texture(source, uv);
    vec3 bgRgb = (bg.a > 0.004) ? (bg.rgb / bg.a) : bg.rgb;

    // Clean velvety frosted glass blend (zero refraction distortion, zero plastic gloss)
    vec3 col = mix(clamp(bgRgb, vec3(0.0), vec3(1.0)), tintColor.rgb, tintColor.a);

    vec2 n = e.xy;
    float t = e.z;
    float tl = clamp(max(-n.x, 0.0) + max(-n.y, 0.0), 0.0, 1.0);
    float br = clamp(max( n.x, 0.0) + max( n.y, 0.0), 0.0, 1.0);

    // Razor-thin etched glass hairline rim
    float rim = exp(-pow(t / 0.82, 2.0));
    if (darkMode > 0.5) {
        col = mix(col, vec3(1.0), rim * (0.14 * tl + 0.06 * br + 0.04));
    } else {
        float outer = exp(-5.0 * t * t);
        col = mix(col, vec3(0.08, 0.08, 0.10), outer * 0.10);
        col = mix(col, vec3(1.0), rim * (0.48 * tl + 0.16 * br));
    }

    float outAlpha = shapeAlpha * qt_Opacity;
    fragColor = vec4(clamp(col, vec3(0.0), vec3(1.0)) * outAlpha, outAlpha);
}
