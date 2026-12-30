#ifndef ZIGDARKS_CLEARCOAT_INCLUDED
#define ZIGDARKS_CLEARCOAT_INCLUDED

// =============================================================================
//  ZigdarkS Surface Model: Clear Coat layer (_ZS_CLEARCOAT). ForwardLit only.
//
//  Dielectric film with adjustable IOR (_ZSClearCoatIOR).
//      GGX + Kelemen visibility. The base loses the energy the coat reflects.
//      _ZSClearCoatMap: R = mask, G = roughness (multipliers of the sliders).
//      Coat normal: _ZSClearCoatNormalInfluence blends from the vertex normal
//      (0, smooth film) to the base normal incl. normal/detail maps (1).
//      On top of that comes the optional own map _ZSClearCoatNormalMap
//      (_ZS_COAT_NORMALMAP).
//
//  Uses the tiling of _BaseMap and its sampler (sampler slots are scarce).
// =============================================================================

#include "../Common/ZigdarkS.Planar.hlsl"
#include "../BRDF/ZigdarkS.BRDF.hlsl"

#if defined(_ZS_CLEARCOAT)
    #define ZS_CLEARCOAT_ON 1
#endif

#if defined(ZS_CLEARCOAT_ON) && defined(_ZS_COAT_NORMALMAP)
    #define ZS_COAT_NORMALMAP_ON 1
#endif

#if defined(ZS_CLEARCOAT_ON)
TEXTURE2D(_ZSClearCoatMap);
static float g_ZSCoatMask      = 0.0;
static float g_ZSCoatRoughness = 0.0;
#endif

#if defined(ZS_COAT_NORMALMAP_ON)
TEXTURE2D(_ZSClearCoatNormalMap);
static float3 g_ZSCoatMapNormalWS = float3(0.0, 0.0, 0.0);   // vertex normal bent by the coat map
#endif

// uv: after POM, same as the rest of the surface maps
// normalWS / tangentWS: interpolated vertex frame (for the coat normal map)
void ZS_PrepareClearCoat(float2 uv, float3 normalWS, float4 tangentWS)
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
}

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

#endif // ZIGDARKS_CLEARCOAT_INCLUDED
