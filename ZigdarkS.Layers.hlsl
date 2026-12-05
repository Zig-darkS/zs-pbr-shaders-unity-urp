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

#if defined(_ZS_CLEARCOAT)
    #define ZS_CLEARCOAT_ON 1
#endif
#if defined(_ZS_SHEEN)
    #define ZS_SHEEN_ON 1
#endif

#if defined(ZS_CLEARCOAT_ON) && defined(_ZS_COAT_NORMALMAP)
    #define ZS_COAT_NORMALMAP_ON 1
#endif

#define ZS_MIN_SHEEN_ROUGHNESS 0.07   // lower bound of the albedo fit below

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
    float r = (_ZSClearCoatIOR - 1.0) / (_ZSClearCoatIOR + 1.0);
    return r * r;
}

float ZS_CoatFresnel(float cosTheta)
{
    float f0 = ZS_CoatF0();
    return f0 + (1.0 - f0) * ZS_Pow5(1.0 - cosTheta);
}

// Base F0 is defined against air; under the coat the interface is coat -> base.
// Base IOR = (1 + sqrt(F0)) / (1 - sqrt(F0)), rearranged to avoid the division by zero
float3 ZS_CoatBaseF0(float3 f0)
{
    float3 s = sqrt(saturate(f0));
    float3 a = 1.0 + s;
    float3 b = _ZSClearCoatIOR * (1.0 - s);
    float3 r = (a - b) / (a + b);
    return r * r;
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

// D * V without 1/pi (URP light is already multiplied by pi)
float ZS_CoatDV(float NoH, float LoH, float a2)
{
    float d = (NoH * a2 - NoH) * NoH + 1.0;
    float D = a2 / max(d * d, 1e-8);
    float V = 0.25 / max(LoH * LoH, 1e-4);   // Kelemen
    return D * V;
}
#endif

// ——— Sheen ———————————————————————————————————————————————————————————————————

#if defined(ZS_SHEEN_ON)
// D * V without 1/pi. alpha = roughness^2
float ZS_SheenDV(float NoH, float NoV, float NoL, float roughness)
{
    float invAlpha = 1.0 / (roughness * roughness);
    float sin2h    = max(1.0 - NoH * NoH, 1e-7);
    float D = (2.0 + invAlpha) * pow(sin2h, 0.5 * invAlpha) * 0.5;         // Charlie
    float V = 1.0 / (4.0 * max(NoL + NoV - NoL * NoV, 1e-4));             // Neubelt
    return D * V;
}

// Directional albedo of the lobe above for a white sheen color. Least squares fit of the
// numerically integrated value, error < 0.015 for NoV in [0, 1], roughness in [0.07, 1]
float ZS_SheenAlbedo(float NoV, float roughness)
{
    float  r  = clamp(roughness, ZS_MIN_SHEEN_ROUGHNESS, 1.0);
    float4 br = float4(1.0, r, r * r, 1.0 / r);
    float  r3 = r * r * r;

    float c0 = dot(float4( 1.19659,  -7.37294,   9.84194,  0.0332901), br) -  4.4591  * r3;
    float c1 = dot(float4( 0.028384,  10.0656, -20.7799,  -1.15658),   br) + 11.0995  * r3;
    float c2 = dot(float4(-0.581922, -4.85008,  13.1175,  -0.49395),   br) -  7.64185 * r3;
    float c3 = dot(float4(-0.526013,  4.70163,  -7.84379,  0.0417658), br) +  3.91871 * r3;

    float q4 = ZS_Pow5(1.0 - NoV) * (1.0 - NoV) * (1.0 - NoV) * (1.0 - NoV);   // (1 - NoV)^8
    return saturate(exp(c0 + c1 * NoV + c2 * NoV * NoV + c3 * q4));
}
#endif

#endif // ZIGDARKS_LAYERS_INCLUDED
