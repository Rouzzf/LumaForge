#include <metal_stdlib>
using namespace metal;

struct LumaUniforms {
    float param0; // warmth
    float param1; // fade
    float param2;
    float param3;
    float time;
    float width;
    float height;
    float padding;
};

kernel void luma_effect(
    texture2d<float, access::read> inTexture [[texture(0)]],
    texture2d<float, access::write> outTexture [[texture(1)]],
    constant LumaUniforms& u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= outTexture.get_width() || gid.y >= outTexture.get_height()) {
        return;
    }

    float4 px = inTexture.read(gid);
    float luma = dot(px.rgb, float3(0.2126, 0.7152, 0.0722));
    float highlight = smoothstep(0.45, 1.0, luma);

    float3 warmTint = float3(1.0, 0.72, 0.42);
    float3 graded = mix(px.rgb, px.rgb * warmTint + float3(0.18, 0.04, 0.0) * highlight, u.param0 * 0.65);
    graded = mix(graded, float3(0.08, 0.07, 0.09) + graded * 0.92, u.param1);

    outTexture.write(float4(clamp(graded, 0.0, 1.0), px.a), gid);
}
