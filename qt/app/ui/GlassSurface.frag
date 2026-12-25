#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 itemSize;
    float cornerRadius;
    float darkMode;
    float bevelStrength;
    float lightStrength;
    float sheenStrength;
    float rimWidth;
    float hoverAmount;
    float pressAmount;
    float accentMode;
    vec4 baseColor;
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

    vec2 n = e.xy;
    float t = e.z;

    // Flat, clean architectural glass body — ZERO glossy plastic 3D vertical shading
    vec3 col = baseColor.rgb;
    float alpha = baseColor.a;

    float h = clamp(hoverAmount, 0.0, 1.0);
    float p = clamp(pressAmount, 0.0, 1.0);
    if (accentMode > 0.5) {
        col = mix(col, col * 1.06 + vec3(0.02), h * 0.65);
        col = mix(col, col * 0.92, p * 0.7);
    } else if (darkMode > 0.5) {
        col += vec3(0.035 * h + 0.015 * p);
    } else {
        col = mix(col, col * 0.965, h * 0.5);
        col = mix(col, col * 0.93, p * 0.7);
    }

    // Crisp razor-thin etched glass hairline (top-left slightly brighter, zero milky plastic glow)
    float tl = clamp(max(-n.x, 0.0) + max(-n.y, 0.0), 0.0, 1.0);
    float br = clamp(max( n.x, 0.0) + max( n.y, 0.0), 0.0, 1.0);

    float rw = max(rimWidth, 0.55);
    float x = t / rw;
    float band = exp(-x * x);
    float ring = exp(-5.0 * t * t);

    float ls = lightStrength * (1.0 + 0.22 * h);

    // Subtle crisp dark outer hairline on light glass so surfaces stay crisp on alabaster canvas
    float outerContour = exp(-5.5 * t * t) * (1.0 - darkMode) * (1.0 - accentMode * 0.75);
    col = mix(col, vec3(0.08, 0.08, 0.10), outerContour * 0.11);

    // Ultra-fine top-left & bottom-right specular hairline (no thick plastic glare)
    float rimIntensity = clamp(ls * (0.72 * tl + 0.26 * br) * band, 0.0, 0.42);
    col = mix(col, vec3(1.0), rimIntensity);

    // Whisper-thin continuous glass edge
    col = mix(col, vec3(1.0), clamp(ls * 0.14 * ring, 0.0, 0.18));

    // Almost-invisible top-left atmospheric glass hint (never a bright milky blob)
    float sheen = (1.0 - smoothstep(0.0, 0.55, length(qt_TexCoord0) * 0.70710678)) * sheenStrength * bevelStrength;
    col = mix(col, vec3(1.0), clamp(sheen * (1.0 + 0.25 * h), 0.0, 0.06));

    float finalAlpha = clamp(max(alpha, rimIntensity * 0.75 + ring * 0.10), 0.0, 1.0) * shapeAlpha * qt_Opacity;
    fragColor = vec4(clamp(col, vec3(0.0), vec3(1.0)) * finalAlpha, finalAlpha);
}
