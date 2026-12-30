#ifndef ZIGDARKS_DEV_TEXTURE_INCLUDED
#define ZIGDARKS_DEV_TEXTURE_INCLUDED

// =============================================================================
//  ZigdarkS: Dev Texture (_ZS_DEV), replaces the ScaleTilingShader graph.
//
//  Coordinates: object axes, in world units (object position x object scale),
//  so the grid keeps its size on scaled objects and needs no mesh UVs.
//  One projection per pixel, picked by the geometric normal (no blending).
//  Only albedo changes; all other maps keep the material's Mapping / Tiling.
//
//  The pass must call ZS_PrepareTriplanar (Common/ZigdarkS.Planar.hlsl).
//  Statically batched meshes have an identity matrix, i.e. world coordinates.
// =============================================================================

#include "../Common/ZigdarkS.Planar.hlsl"

#if defined(_ZS_DEV)

TEXTURE2D(_ZSDevGridMap);
SAMPLER(sampler_ZSDevGridMap);
TEXTURE2D(_ZSDevOverlayMap);   // shares the grid sampler

half3 ZS_ApplyDevTexture(half3 baseColor)
{
    if (!g_ZSTriReady)
        return baseColor;

    float4x4 m = GetObjectToWorldMatrix();
    float3 ax = normalize(m._m00_m10_m20);
    float3 ay = normalize(m._m01_m11_m21);
    float3 az = normalize(m._m02_m12_m22);
    float3 d  = g_ZSTriPos - m._m03_m13_m23;

    float3 p = float3(dot(d, ax), dot(d, ay), dot(d, az));
    float3 n = float3(dot(g_ZSTriNg, ax), dot(g_ZSTriNg, ay), dot(g_ZSTriNg, az));
    float3 a = abs(n);

    // Derivatives of the position, taken before the face is picked: no mip seams on edges.
    float3 dpdx = ddx(p);
    float3 dpdy = ddy(p);

    // Same face selection and mirroring as the graph.
    float2 uv, gx, gy;
    if (a.z > max(a.x, a.y))
    {
        float2 s = float2(n.z < 0.0 ? 1.0 : -1.0, 1.0);
        uv = p.xy * s;  gx = dpdx.xy * s;  gy = dpdy.xy * s;
    }
    else if (a.x > a.y)
    {
        float2 s = float2(n.x < 0.0 ? -1.0 : 1.0, 1.0);
        uv = p.zy * s;  gx = dpdx.zy * s;  gy = dpdy.zy * s;
    }
    else
    {
        float2 s = float2(n.y < 0.0 ? -1.0 : 1.0, 1.0);
        uv = p.xz * s;  gx = dpdx.xz * s;  gy = dpdy.xz * s;
    }

    uv = uv * _ZSDevST.xy + _ZSDevST.zw;
    gx *= _ZSDevST.xy;
    gy *= _ZSDevST.xy;

    half4 grid = SAMPLE_TEXTURE2D_GRAD(_ZSDevGridMap, sampler_ZSDevGridMap, uv, gx, gy);
    half  overlayAlpha = SAMPLE_TEXTURE2D_GRAD(_ZSDevOverlayMap, sampler_ZSDevGridMap, uv, gx, gy).a;

    half3 color = lerp(baseColor, grid.rgb * _ZSDevGridColor.rgb, grid.a * _ZSDevGridColor.a);

    // As in the graph: the overlay texture is a mask (alpha only), its color is tinted by the base.
    half3 overlay = _ZSDevOverlayColor.rgb * (baseColor + 1.0h);
    return lerp(color, overlay, overlayAlpha * _ZSDevOverlayColor.a);
}

#endif // _ZS_DEV

#endif // ZIGDARKS_DEV_TEXTURE_INCLUDED
