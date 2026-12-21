/// Points are already projected in logical screen units, including perspective
/// division. Rasterize faces to depth first, then just the authored edges and
/// the silhouette where two neighbouring triangles disagree on orientation.
let wireShaders = """
#include <metal_stdlib>
using namespace metal;

float4 clip(float3 p, float4 scale) {
    return float4(p.xy * scale.xy + float2(-1, 1), 0.5 + p.z * scale.z, 1);
}

vertex float4 depthVertex(uint id [[vertex_id]], device const float4 *points [[buffer(0)]],
                          constant float4 &scale [[buffer(1)]]) {
    return clip(points[id].xyz, scale);
}

struct Paint {
    float4 position [[position]];
    half4 tint;
    float2 uv;
};

float facing(device const float4 *p, device const uint *faces, uint face) {
    uint i = 3 * face;
    float2 a = p[faces[i]].xy;
    float2 b = p[faces[i+1]].xy - a;
    float2 c = p[faces[i+2]].xy - a;
    return b.x * c.y - b.y * c.x;
}

vertex Paint wireVertex(uint id [[vertex_id]], uint index [[instance_id]],
                         device const float4 *points [[buffer(0)]],
                         constant float4 &scale [[buffer(1)]],
                         device const uint *faces [[buffer(2)]],
                         device const uint4 *lines [[buffer(3)]],
                         constant float4 *palette [[buffer(4)]],
                         constant uint &hidden [[buffer(5)]]) {
    uint4 edge = lines[index];
    bool contour = edge.w > 0;
    uint ink = contour ? 3 : edge.z;
    bool skip = hidden && (ink < 2 || contour);
    if (contour && !skip) {
        skip = facing(points, faces, edge.z) * facing(points, faces, edge.w-1) >= 0;
    }
    float3 a = points[edge.x].xyz, b = points[edge.y].xyz;
    float2 delta = b.xy - a.xy;
    float len = length(delta);
    if (skip || len < 0.001) return {float4(2, 2, 0, 1), half4(0), float2(0)};
    float4 style = palette[hidden ? 7 : ink];
    float width = style.w * scale.w;
    float2 d = delta / len;
    float3 p = (id & 2) ? b : a;
    p.xy += (float2(-d.y, d.x) * ((id & 1) ? 0.5 : -0.5)
          + d * ((id & 2) ? 0.28 : -0.28)) * width;
    // Account for the depth change across a one-pixel stroke.
    p.z += max(1.15 * scale.w, min(abs(b.z - a.z) / len, 3.0) * width);
    return {clip(p, scale), half4(half3(style.rgb), hidden ? 0.18h : 1.h), float2(0)};
}

fragment half4 wireColor(Paint in [[stage_in]]) { return in.tint; }

struct Glyph { float4 point; float4 uv; };
vertex Paint glyphVertex(uint id [[vertex_id]], device const Glyph *glyphs [[buffer(0)]],
                         constant float4 &scale [[buffer(1)]], constant float4 *palette [[buffer(4)]]) {
    Glyph glyph = glyphs[id];
    float3 p = glyph.point.xyz;
    p.z += 1.05 * scale.w;
    return {clip(p, scale), half4(half3(palette[uint(glyph.uv.z)].rgb), half(glyph.uv.w)), glyph.uv.xy};
}

fragment half4 glyphColor(Paint in [[stage_in]], texture2d<float> masks [[texture(0)]]) {
    constexpr sampler s(filter::linear, address::clamp_to_zero);
    return half4(in.tint.rgb, in.tint.a * half(masks.sample(s, in.uv).r));
}
"""
