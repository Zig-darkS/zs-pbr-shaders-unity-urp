#ifndef ZIGDARKS_BRDF_INCLUDED
#define ZIGDARKS_BRDF_INCLUDED

// =============================================================================
//  ZigdarkS BRDF: pipeline-independent physically based reflection math.
//  Depends only on Common/ZigdarkS.Common.hlsl (no URP Lighting structs,
//  no texture sampling, no material cbuffer globals).
//  The host shader must declare the _ZS_* options used here with dynamic_branch.
// =============================================================================

#include "../Common/ZigdarkS.Common.hlsl"

// ——— Constants ———————————————————————————————————————————————————————————————

#define ZS_MIN_PERCEPTUAL_ROUGHNESS 0.045
#define ZS_SPECAA_SIGMA2            0.15915494   // 1/(2*pi)
#define ZS_SPECAA_KAPPA             0.18         // max addition to roughness^2
#define ZS_HORIZON_FADE             1.3
#define ZS_MAX_SPEC_TERM            1000.0       // protection against fp16 overflow on point light speculars
#define ZS_TOKSVIG_MAX              0.25         // max addition to roughness^2 from normal map variance
#define ZS_TERMINATOR_START         -0.05        // dot(Ng, L) where direct light is fully cut
#define ZS_TERMINATOR_END           0.2          // dot(Ng, L) from which the normal map is trusted fully
#define ZS_MIN_SHEEN_ROUGHNESS      0.07         // lower bound of the sheen albedo fit below

// ——— Diffuse —————————————————————————————————————————————————————————————————

// Disney/Burley diffuse, energy-normalized variant (Lagarde & de Rousiers 2014, Frostbite)
// Returns a multiplier for albedo. The 1/pi is omitted: in URP light is already multiplied by pi,
// so this is directly comparable with Lambert (which equals 1.0 here)
// Adds retro-reflection on rough surfaces at grazing angles and flattens falloff vs. Lambert
float ZS_DiffuseBurley(float NoV, float NoL, float LoH, float perceptualRoughness)
{
    float energyBias   = lerp(0.0, 0.5, perceptualRoughness);
    float energyFactor = lerp(1.0, 1.0 / 1.51, perceptualRoughness);
    float fd90         = energyBias + 2.0 * LoH * LoH * perceptualRoughness;
    float lightScatter = 1.0 + (fd90 - 1.0) * ZS_Pow5(1.0 - NoL);
    float viewScatter  = 1.0 + (fd90 - 1.0) * ZS_Pow5(1.0 - NoV);
    return lightScatter * viewScatter * energyFactor;
}

// ——— Specular (GGX / Smith / Schlick) ————————————————————————————————————————

// D (GGX, without 1/pi: in URP light is already multiplied by pi)
float ZS_GGXDistribution(float NoH, float a2)
{
    float d = (NoH * a2 - NoH) * NoH + 1.0;
    return a2 / max(d * d, 1e-8);
}

// V (height-correlated Smith) = G / (4 NoL NoV)
float ZS_SmithHeightCorrelatedVis(float NoV, float NoL, float a2)
{
    float ggxV = NoL * sqrt(NoV * NoV * (1.0 - a2) + a2);
    float ggxL = NoV * sqrt(NoL * NoL * (1.0 - a2) + a2);
    return 0.5 / max(ggxV + ggxL, 1e-5);
}

// Schlick Fresnel approximation
float3 ZS_FresnelSchlick(float3 f0, float3 f90, float LoH)
{
    return f0 + (f90 - f0) * ZS_Pow5(1.0 - LoH);
}

// Same approximation as DirectBRDFSpecular in URP, with the filtered roughness
float ZS_DirectSpecularURPTerm(float NoH, float LoH, float a2)
{
    float d = NoH * NoH * (a2 - 1.0) + 1.00001;
    return a2 / (d * d * max(0.1, LoH * LoH) * (sqrt(a2) * 4.0 + 2.0));
}

// ——— Environment BRDF & Energy Compensation ——————————————————————————————————

// Analytic split-sum (Karis / Lazarov). Returns (scale, bias) for F0 and F90:
// specAlbedo = F0 * AB.x + F90 * AB.y
float2 ZS_EnvBRDFApprox(float perceptualRoughness, float NoV)
{
    const float4 c0 = float4(-1.0, -0.0275, -0.572, 0.022);
    const float4 c1 = float4( 1.0,  0.0425,  1.04, -0.04);
    float4 r = perceptualRoughness * c0 + c1;
    float a004 = min(r.x * r.x, exp2(-9.28 * NoV)) * r.x + r.y;
    return float2(-1.04, 1.04) * a004 + r.zw;
}

// Multi-scatter energy compensation
float3 ZS_EnergyCompensation(float3 f0, float2 dfg)
{
    if (_ZS_ENERGY_COMP_OFF)
        return 1.0;

    float Ess = max(dfg.x + dfg.y, 1e-3);
    return 1.0 + f0 * (rcp(Ess) - 1.0);
}

// ——— Roughness filtering & AO / Occlusion ————————————————————————————————————

// Geometric specular AA: add normal dispersion within the pixel to alpha^2.
// Pass the VERTEX normal only: per-quad derivatives of a normal-mapped normal are noisy and flicker
// under TAA jitter. Normal map variance is handled by ZS_NormalMapVariance
float ZS_FilterRoughness2(float3 N, float a2)
{
    float3 dndx = ddx(N);
    float3 dndy = ddy(N);
    float variance = ZS_SPECAA_SIGMA2 * (dot(dndx, dndx) + dot(dndy, dndy));
    float kernel = min(2.0 * variance, ZS_SPECAA_KAPPA);
    return saturate(a2 + kernel);
}

// Jimenez 2016, "Practical Real-Time Strategies for Accurate Indirect Occlusion"
float3 ZS_MultiBounceAO(float visibility, float3 albedo)
{
    float3 a =  2.0404 * albedo - 0.3324;
    float3 b = -4.7951 * albedo + 0.6417;
    float3 c =  2.7552 * albedo + 0.6903;
    return max(visibility.xxx, ((visibility * a + b) * visibility + c) * visibility);
}

// Lagarde & de Rousiers 2014
float ZS_SpecularOcclusion(float NoV, float ao, float alpha)
{
    return saturate(pow(max(NoV + ao, 1e-4), exp2(-16.0 * alpha - 1.0)) - 1.0 + ao);
}

// AO -> occlusion of a specular-like lobe (follows the Specular Occlusion option)
float ZS_LobeOcclusion(float NoV, float ao, float alpha)
{
    if (_ZS_SPEC_OCCLUSION_URP)
        return ao;

    return ZS_SpecularOcclusion(NoV, ao, alpha);
}

// ——— Clear Coat BRDF —————————————————————————————————————————————————————————

// Reflectance of the air -> coat interface at normal incidence (IOR 1.5 -> 0.04)
float ZS_CoatF0ForIOR(float ior)
{
    float r = (ior - 1.0) / (ior + 1.0);
    return r * r;
}

float ZS_CoatFresnelForIOR(float cosTheta, float ior)
{
    float f0 = ZS_CoatF0ForIOR(ior);
    return f0 + (1.0 - f0) * ZS_Pow5(1.0 - cosTheta);
}

// Base F0 is defined against air; under the coat the interface is coat -> base.
// Base IOR = (1 + sqrt(F0)) / (1 - sqrt(F0)), rearranged to avoid the division by zero
float3 ZS_CoatBaseF0ForIOR(float3 f0, float ior)
{
    float3 s = sqrt(saturate(f0));
    float3 a = 1.0 + s;
    float3 b = ior * (1.0 - s);
    float3 r = (a - b) / (a + b);
    return r * r;
}

// D * V without 1/pi (URP light is already multiplied by pi)
float ZS_CoatDV(float NoH, float LoH, float a2)
{
    float D = ZS_GGXDistribution(NoH, a2);
    float V = 0.25 / max(LoH * LoH, 1e-4);   // Kelemen
    return D * V;
}

// ——— Sheen / Cloth BRDF ——————————————————————————————————————————————————————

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

#endif // ZIGDARKS_BRDF_INCLUDED
