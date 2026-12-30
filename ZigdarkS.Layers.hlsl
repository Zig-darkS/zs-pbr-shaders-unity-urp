#ifndef ZIGDARKS_LAYERS_INCLUDED
#define ZIGDARKS_LAYERS_INCLUDED

// =============================================================================
//  ZigdarkS: material layers on top of the base BRDF. ForwardLit only.
//
//  Clear Coat (_ZS_CLEARCOAT): dielectric film with adjustable IOR (_ZSClearCoatIOR).
//      GGX + Kelemen visibility. The base loses the energy the coat reflects.
//      _ZSClearCoatMap: R = mask, G = roughness (multipliers of the sliders).
//      Coat normal: _ZSClearCoatNormalInfluence blends from the vertex normal (0, smooth
//      film) to the base normal incl. normal/detail maps (1). On top of that comes the
//      optional own map _ZSClearCoatNormalMap (_ZS_COAT_NORMALMAP).
//
//  Sheen (_ZS_SHEEN): cloth-like retro-reflective lobe under the coat.
//      Charlie distribution (Estevez & Kulla 2017) + Neubelt visibility.
//      The base is scaled down by the sheen directional albedo.
//      _ZSSheenMap: RGB = color, A = roughness (multipliers).
//
//  The new maps use the tiling of _BaseMap and its sampler (sampler slots are scarce).
//  Include after ZS_Pow5 is declared (ZigdarkS.Lighting.hlsl does it).
// =============================================================================

#include "BRDF/ZigdarkS.BRDF.hlsl"

#if defined(_ZS_CLEARCOAT)
    #define ZS_CLEARCOAT_ON 1
#endif
#if defined(_ZS_SHEEN)
    #define ZS_SHEEN_ON 1
#endif

#if defined(ZS_CLEARCOAT_ON) && defined(_ZS_COAT_NORMALMAP)
    #define ZS_COAT_NORMALMAP_ON 1
#endif

// ——— Per fragment parameters —————————————————————————————————————————————————
// Filled by ZS_PrepareLayers in the fragment function, read in ZS_UniversalFragmentPBR

#if defined(ZS_CLEARCOAT_ON)
TEXTURE2D(_ZSClearCoatMap);
static float g_ZSCoatMask      = 0.0;
static float g_ZSCoatRoughness = 0.0;
#endif

#if defined(ZS_COAT_NORMALMAP_ON)
TEXTURE2D(_ZSClearCoatNormalMap);
static float3 g_ZSCoatMapNormalWS = float3(0.0, 0.0, 0.0);   // vertex normal bent by the coat map
#endif

#if defined(ZS_SHEEN_ON)
TEXTURE2D(_ZSSheenMap);
static float3 g_ZSSheenColor     = float3(0.0, 0.0, 0.0);
static float  g_ZSSheenRoughness = 0.5;
#endif

// uv: after POM, same as the rest of the surface maps
// normalWS / tangentWS: interpolated vertex frame (for the coat normal map)
void ZS_PrepareLayers(float2 uv, float3 normalWS, float4 tangentWS)
{
#if defined(ZS_CLEARCOAT_ON)
    float4 coat = float4(SAMPLE_TEXTURE2D(_ZSClearCoatMap, sampler_BaseMap, uv));
    #if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        coat = ZS_TriSample2D(_ZSClearCoatMap, sampler_BaseMap, g_ZSTriPos, _BaseMap_ST);
    #endif
    g_ZSCoatMask      = saturate(_ZSClearCoatMask * coat.r);
    g_ZSCoatRoughness = saturate(_ZSClearCoatRoughness * coat.g);
#endif

#if defined(ZS_COAT_NORMALMAP_ON)
    float3 coatTS = UnpackNormalScale(
        SAMPLE_TEXTURE2D(_ZSClearCoatNormalMap, sampler_BaseMap, uv), _ZSClearCoatNormalScale);
    float3 bitangent = tangentWS.w * cross(normalWS, tangentWS.xyz);
    g_ZSCoatMapNormalWS = SafeNormalize(mul(coatTS, float3x3(tangentWS.xyz, bitangent, normalWS)));
    #if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        g_ZSCoatMapNormalWS = ZS_TriNormalWS(_ZSClearCoatNormalMap, sampler_BaseMap,
            g_ZSTriPos, _BaseMap_ST, _ZSClearCoatNormalScale);
    #endif
#endif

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

// ——— Clear Coat ——————————————————————————————————————————————————————————————

#if defined(ZS_CLEARCOAT_ON)
// Reflectance of the air -> coat interface at normal incidence (IOR 1.5 -> 0.04)
float ZS_CoatF0()
{
    return ZS_CoatF0ForIOR(_ZSClearCoatIOR);
}

float ZS_CoatFresnel(float cosTheta)
{
    return ZS_CoatFresnelForIOR(cosTheta, _ZSClearCoatIOR);
}

// Base F0 is defined against air; under the coat the interface is coat -> base.
float3 ZS_CoatBaseF0(float3 f0)
{
    return ZS_CoatBaseF0ForIOR(f0, _ZSClearCoatIOR);
}

// N: shading normal of the base, Ng: vertex normal
float3 ZS_CoatNormal(float3 N, float3 Ng)
{
    float3 n = lerp(Ng, N, _ZSClearCoatNormalInfluence);
    #if defined(ZS_COAT_NORMALMAP_ON)
    n = SafeNormalize(n) + (g_ZSCoatMapNormalWS - Ng);   // add the coat map perturbation
    #endif
    return SafeNormalize(n);
}
#endif

#endif // ZIGDARKS_LAYERS_INCLUDED
