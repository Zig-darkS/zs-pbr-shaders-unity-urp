#ifndef ZIGDARKS_SURFACE_LIT_INCLUDED
#define ZIGDARKS_SURFACE_LIT_INCLUDED

// =============================================================================
//  ZigdarkS Surface Model: combines Lit base, Clear Coat, and Sheen (Cloth)
//  layers with pipeline-independent BRDF evaluations.
//  No URP Light / InputData / SurfaceData / BRDFData dependencies.
// =============================================================================

#include "../Common/ZigdarkS.Planar.hlsl"
#include "../Material/ZigdarkS.SurfaceMaps.hlsl"
#include "../BRDF/ZigdarkS.BRDF.hlsl"
#include "ZigdarkS.ClearCoat.hlsl"
#include "ZigdarkS.Sheen.hlsl"

// uv: after POM, same as the rest of the surface maps
// normalWS / tangentWS: interpolated vertex frame (for the coat normal map)
void ZS_PrepareLayers(float2 uv, float3 normalWS, float4 tangentWS)
{
    ZS_PrepareClearCoat(uv, normalWS, tangentWS);
    ZS_PrepareSheen(uv);
}

struct ZSShading
{
    float3 diffuse;
    float3 f0;
    float3 f90;
    float3 energyComp;
    float  a2;            // alpha^2 (after specular AA)
    float  diffRoughness; // perceptual roughness for Burley diffuse (before specular AA)
    float3 N;
    float3 V;
    float  NoV;           // abs(dot) + eps
    bool   useSpec;
    float3 Ng;            // geometric normal, see _ZS_TERMINATOR_OFF
#if defined(ZS_CLEARCOAT_ON)
    float3 coatN;         // see ZS_CoatNormal
    float  coatA2;
    float  coatMask;
#endif
#if defined(ZS_SHEEN_ON)
    float3 sheenColor;
    float  sheenRoughness;
    float  sheenScale;    // energy left for the base layer
#endif
};

// Geometric specular AA. The Normal Map mode includes it
bool ZS_GeometricSpecularAA()
{
#if defined(_ZS_NORMAL_TOKSVIG)
    return true;
#else
    return _ZS_SPECULAR_AA;
#endif
}

void ZS_BuildShading(
    float3 diffuseColor,
    float3 baseF0,
    float  grazingTerm,
    float  rawPerceptualRoughness,
    float3 N,
    float3 V,
    float3 Ng,
    float  NoV,
    float  NoVs,
    bool   useSpec,
    out ZSShading s,
    out float  outAlpha,
    out float  outPerceptualRoughness,
    out float3 outEnvSpecColor
#if defined(ZS_CLEARCOAT_ON)
    , out float outCoatNoV
    , out float outCoatRoughness
    , out float outCoatAlpha
#endif
#if defined(ZS_SHEEN_ON)
    , out float outSheenAlbedo
#endif
)
{
    float3 f0   = baseF0;
    float  f90s = saturate(50.0 * dot(f0, float3(0.33, 0.33, 0.33)));
    float3 f90  = float3(f90s, f90s, f90s);

    float perceptualRoughness = max(rawPerceptualRoughness, ZS_MIN_PERCEPTUAL_ROUGHNESS);
    float diffuseRoughness    = perceptualRoughness;   // Burley uses roughness BEFORE specular AA

#if defined(ZS_CLEARCOAT_ON)
    float3 coatN         = ZS_CoatNormal(N, Ng);
    float  coatNoV       = saturate(dot(coatN, V));
    float  coatRoughness = max(g_ZSCoatRoughness, ZS_MIN_PERCEPTUAL_ROUGHNESS);
    // f90 stays as computed from the air-interface F0; a rough coat also blurs the base
    f0                  = lerp(f0, ZS_CoatBaseF0(f0), g_ZSCoatMask);
    perceptualRoughness = lerp(perceptualRoughness, max(perceptualRoughness, coatRoughness), g_ZSCoatMask);

    float coatAlpha = coatRoughness * coatRoughness;
    float coatFilteredA2 = ZS_FilterRoughness2(g_ZSTriNg, coatAlpha * coatAlpha);
    float coatA2    = max(ZS_GeometricSpecularAA() ? coatFilteredA2 : coatAlpha * coatAlpha, 1e-6);
    #if defined(ZS_TOKSVIG_ON)
    // The part of the base normal map the coat follows brings its variance with it
    float coatVariance = g_ZSNormalVariance * _ZSClearCoatNormalInfluence * _ZSClearCoatNormalInfluence;
    coatA2          = min(coatA2 + min(2.0 * coatVariance * _ZSToksvigStrength, ZS_TOKSVIG_MAX), 1.0);
    #endif
    coatAlpha       = sqrt(coatA2);
    coatRoughness   = sqrt(coatAlpha);
#endif

    float alpha0 = perceptualRoughness * perceptualRoughness;
    float filteredA2 = ZS_FilterRoughness2(g_ZSTriNg, alpha0 * alpha0);   // specular AA (geometric)
    float a2     = max(ZS_GeometricSpecularAA() ? filteredA2 : alpha0 * alpha0, 1e-6);
#if defined(ZS_TOKSVIG_ON)
    // + sub-pixel normal map variance (variances add, same 2*sigma^2 convention as above)
    a2 = min(a2 + min(2.0 * g_ZSNormalVariance * _ZSToksvigStrength, ZS_TOKSVIG_MAX), 1.0);
#endif
    float alpha  = sqrt(a2);
    perceptualRoughness = sqrt(alpha);

    // Multi-scatter energy compensation
    float2 dfg        = ZS_EnvBRDFApprox(perceptualRoughness, NoVs);
    float3 energyComp = ZS_EnergyCompensation(f0, dfg);
    float3 envSpecColor;
    if (_ZS_ENV_BRDF_URP)
    {
        float fresnel4 = (1.0 - NoVs) * (1.0 - NoVs);
        fresnel4      *= fresnel4;
        envSpecColor   = lerp(f0, grazingTerm.xxx, fresnel4) / (a2 + 1.0) * energyComp;
    }
    else
    {
        envSpecColor   = (f0 * dfg.x + f90 * dfg.y) * energyComp;
    }

    s.diffuse       = diffuseColor;
    s.f0            = f0;
    s.f90           = f90;
    s.energyComp    = energyComp;
    s.a2            = a2;
    s.diffRoughness = diffuseRoughness;
    s.N             = N;
    s.V             = V;
    s.NoV           = NoV;
    s.useSpec       = useSpec;
    s.Ng            = Ng;
#if defined(ZS_CLEARCOAT_ON)
    s.coatN         = coatN;
    s.coatA2        = coatA2;
    s.coatMask      = g_ZSCoatMask;
    outCoatNoV      = coatNoV;
    outCoatRoughness = coatRoughness;
    outCoatAlpha    = coatAlpha;
#endif
#if defined(ZS_SHEEN_ON)
    float sheenAlbedo = ZS_SheenAlbedo(NoVs, g_ZSSheenRoughness);
    s.sheenColor      = g_ZSSheenColor;
    s.sheenRoughness  = g_ZSSheenRoughness;
    s.sheenScale      = 1.0 - Max3(g_ZSSheenColor.r, g_ZSSheenColor.g, g_ZSSheenColor.b) * sheenAlbedo;
    outSheenAlbedo    = sheenAlbedo;
#endif

    outAlpha               = alpha;
    outPerceptualRoughness = perceptualRoughness;
    outEnvSpecColor        = envSpecColor;
}

float3 ZS_EvaluateDirectSurface(ZSShading s, float3 L, float3 lightColor, float atten)
{
    // Geometric terminator: a light behind the real surface cannot light normal map relief.
    // Smooth fade instead of a hard cut, so there is no visible line where the light ends.
    // Scales both the base and the coat (they share `incoming`)
    float terminator = 1.0;
    if (!_ZS_TERMINATOR_OFF)
        terminator = smoothstep(ZS_TERMINATOR_START, ZS_TERMINATOR_END, dot(s.Ng, L));
    if (terminator <= 0.0)
        return 0.0;

    float  NoL = saturate(dot(s.N, L));
#if defined(ZS_CLEARCOAT_ON)
    // The coat has its own normal: it can be lit where the normal-mapped base is not
    float  coatNoL = saturate(dot(s.coatN, L));
    if (NoL <= 0.0 && coatNoL <= 0.0)
        return 0.0;
#else
    if (NoL <= 0.0)
        return 0.0;
#endif

    float3 incoming = lightColor * atten * terminator;
    float3 radiance = incoming * NoL;

    float3 H   = SafeNormalize(L + s.V);
    float  LoH = saturate(dot(L, H));

    float3 brdf = s.diffuse;
    if (!_ZS_DIFFUSE_LAMBERT)
        brdf *= ZS_DiffuseBurley(s.NoV, NoL, LoH, s.diffRoughness);

    [branch]
    if (s.useSpec)
    {
        float  NoH = saturate(dot(s.N, H));

        if (_ZS_SPECULAR_URP)
        {
            float term = ZS_DirectSpecularURPTerm(NoH, LoH, s.a2);
            brdf += min(term, ZS_MAX_SPEC_TERM) * s.f0 * s.energyComp;
        }
        else
        {
            float D   = ZS_GGXDistribution(NoH, s.a2);
            float Vis = ZS_SmithHeightCorrelatedVis(s.NoV, NoL, s.a2);
            float3 F  = ZS_FresnelSchlick(s.f0, s.f90, LoH);

            brdf += min(D * Vis, ZS_MAX_SPEC_TERM) * F * s.energyComp;
        }

#if defined(ZS_SHEEN_ON)
        float sheenDV = ZS_SheenDV(NoH, s.NoV, NoL, s.sheenRoughness);
        brdf = brdf * s.sheenScale + min(sheenDV, ZS_MAX_SPEC_TERM) * s.sheenColor;
#endif
    }
    float3 color = brdf * radiance;

#if defined(ZS_CLEARCOAT_ON)
    [branch]
    if (s.useSpec)
    {
        float coatNoH = saturate(dot(s.coatN, H));
        float Fc      = ZS_CoatFresnel(LoH) * s.coatMask;
        color = color * (1.0 - Fc)
              + incoming * (min(ZS_CoatDV(coatNoH, LoH, s.coatA2), ZS_MAX_SPEC_TERM) * Fc * coatNoL);
    }
#endif
    return color;
}

#endif // ZIGDARKS_SURFACE_LIT_INCLUDED
