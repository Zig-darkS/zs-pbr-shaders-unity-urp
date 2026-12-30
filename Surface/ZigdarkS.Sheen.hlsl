#ifndef ZIGDARKS_SHEEN_INCLUDED
#define ZIGDARKS_SHEEN_INCLUDED

// =============================================================================
//  ZigdarkS Surface Model: Sheen / Cloth layer (_ZS_SHEEN). ForwardLit only.
//
//  Cloth-like retro-reflective lobe under the coat.
//      Charlie distribution (Estevez & Kulla 2017) + Neubelt visibility.
//      The base is scaled down by the sheen directional albedo.
//      _ZSSheenMap: RGB = color, A = roughness (multipliers).
//
//  Uses the tiling of _BaseMap and its sampler (sampler slots are scarce).
// =============================================================================

#include "../Common/ZigdarkS.Planar.hlsl"
#include "../BRDF/ZigdarkS.BRDF.hlsl"

#if defined(_ZS_SHEEN)
    #define ZS_SHEEN_ON 1
#endif

#if defined(ZS_SHEEN_ON)
TEXTURE2D(_ZSSheenMap);
static float3 g_ZSSheenColor     = float3(0.0, 0.0, 0.0);
static float  g_ZSSheenRoughness = 0.5;
#endif

// uv: after POM, same as the rest of the surface maps
void ZS_PrepareSheen(float2 uv)
{
#if defined(ZS_SHEEN_ON)
    float4 sheen = float4(SAMPLE_TEXTURE2D(_ZSSheenMap, sampler_BaseMap, uv));
    #if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        sheen = ZS_TriSample2D(_ZSSheenMap, sampler_BaseMap, g_ZSTriPos, _BaseMap_ST);
    #endif
    g_ZSSheenColor     = saturate(_ZSSheenColor.rgb * sheen.rgb);
    g_ZSSheenRoughness = clamp(_ZSSheenRoughness * sheen.a, ZS_MIN_SHEEN_ROUGHNESS, 1.0);
#endif
}

#endif // ZIGDARKS_SHEEN_INCLUDED
