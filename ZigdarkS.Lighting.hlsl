#ifndef ZIGDARKS_LIGHTING_INCLUDED
#define ZIGDARKS_LIGHTING_INCLUDED

#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"

// ——— Settings ————————————————————————————————————————————————————————————————
#define ZS_MIN_PERCEPTUAL_ROUGHNESS 0.045
#define ZS_SPECAA_SIGMA2            0.15915494   // 1/(2*pi)
#define ZS_SPECAA_KAPPA             0.18         // max addition to roughness^2
#define ZS_HORIZON_FADE             1.3
#define ZS_MAX_SPEC_TERM            1000.0       // protection against fp16 overflow on point light speculars
#define ZS_TOKSVIG_MAX              0.25         // max addition to roughness^2 from normal map variance
#define ZS_TERMINATOR_START         -0.05        // dot(Ng, L) where direct light is fully cut
#define ZS_TERMINATOR_END           0.2          // dot(Ng, L) from which the normal map is trusted fully

// Normal map specular AA (Toksvig-style, von Mises-Fisher). ForwardLit only
#if defined(_ZS_NORMAL_TOKSVIG) && defined(_NORMALMAP)
    #define ZS_TOKSVIG_ON 1
#endif

#if defined(ZS_TOKSVIG_ON)
// Slope variance of the normal map inside the pixel footprint. Filled in the fragment
// function (needs ddx/ddy at top level), read in ZS_UniversalFragmentPBR
static float g_ZSNormalVariance = 0.0;
#endif

// ——— Helpers —————————————————————————————————————————————————————————————————

float ZS_Pow5(float x)
{
    float x2 = x * x;
    return x2 * x2 * x;
}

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

#if defined(ZS_TOKSVIG_ON)
// Toksvig / vMF: mean length r of unit normals in the footprint -> concentration kappa,
// slope variance ~ 1/kappa. No dependence on the image encoding
// Standard normal maps store XY only (Z is reconstructed to unit length), so the shortening
// of the averaged normal is estimated from 4 fine taps inside the pixel footprint
float ZS_NormalMapVariance(float2 uv, float3 posWS, float2 dUVdx, float2 dUVdy, float3 dPdx, float3 dPdy)
{
    float2 ox = dUVdx * 0.25;
    float2 oy = dUVdy * 0.25;
    float3 wx = dPdx * 0.25;
    float3 wy = dPdy * 0.25;

    float3 sum = normalize(ZS_SampleNormalAtTS(posWS + wx + wy, uv + ox + oy, ox, oy, wx, wy))
               + normalize(ZS_SampleNormalAtTS(posWS + wx - wy, uv + ox - oy, ox, oy, wx, wy))
               + normalize(ZS_SampleNormalAtTS(posWS - wx + wy, uv - ox + oy, ox, oy, wx, wy))
               + normalize(ZS_SampleNormalAtTS(posWS - wx - wy, uv - ox - oy, ox, oy, wx, wy));

    float r     = min(length(sum) * 0.25, 0.9999);
    float kappa = r * (3.0 - r * r) / (1.0 - r * r);   // Banerjee et al. approximation
    return 1.0 / max(kappa, 1e-3);
}
#endif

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

// Relief self-shadowing for additional light sources
// (main light gets it via g_ZSSelfShadow / _MainLightColor)
float ZS_AdditionalSelfShadow(Light light)
{
    float sh = 1.0;
#if defined(ZS_POM_SHADOW_ON) || defined(ZS_NORMAL_SHADOW_ON)
    if (light.distanceAttenuation > 0.002)
    {
        float3 Ld = normalize((float3)light.direction);
    #if defined(ZS_POM_SHADOW_ON)
        sh *= ZS_PomShadowForDir(Ld);
    #endif
    #if defined(ZS_NORMAL_SHADOW_ON)
        sh *= ZS_NormalShadowForDir(Ld);
    #endif
    }
#endif
    return sh;
}

#include "ZigdarkS.Layers.hlsl"   // Clear Coat, Sheen

// AO -> occlusion of a specular-like lobe (follows the Specular Occlusion option)
float ZS_LobeOcclusion(float NoV, float ao, float alpha)
{
#if defined(_ZS_SPEC_OCCLUSION_URP)
    return ao;
#else
    return ZS_SpecularOcclusion(NoV, ao, alpha);
#endif
}

// ——— Direct lighting —————————————————————————————————————————————————————————

struct ZSShading
{
    float3 diffuse;
    float3 f0;
    float3 f90;
    float3 energyComp;
    float  a2;          // alpha^2 (after specular AA)
    float  diffRoughness; // perceptual roughness for Burley diffuse (before specular AA)
    float3 N;
    float3 V;
    float  NoV;         // abs(dot) + eps
    bool   useSpec;
#if !defined(_ZS_TERMINATOR_OFF)
    float3 Ng;          // geometric normal, see _ZS_TERMINATOR_OFF
#endif
#if defined(ZS_CLEARCOAT_ON)
    float3 coatN;       // see ZS_CoatNormal
    float  coatA2;
    float  coatMask;
#endif
#if defined(ZS_SHEEN_ON)
    float3 sheenColor;
    float  sheenRoughness;
    float  sheenScale;  // energy left for the base layer
#endif
};

float3 ZS_LightPBR(ZSShading s, Light light, float selfShadow)
{
    float3 L   = float3(light.direction);

    // Geometric terminator: a light behind the real surface cannot light normal map relief.
    // Smooth fade instead of a hard cut, so there is no visible line where the light ends.
    // Scales both the base and the coat (they share `incoming`)
#if !defined(_ZS_TERMINATOR_OFF)
    float terminator = smoothstep(ZS_TERMINATOR_START, ZS_TERMINATOR_END, dot(s.Ng, L));
    if (terminator <= 0.0)
        return 0.0;
#endif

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

    float  atten    = light.distanceAttenuation * light.shadowAttenuation * selfShadow;
    float3 incoming = float3(light.color) * atten;
#if !defined(_ZS_TERMINATOR_OFF)
    incoming *= terminator;
#endif
    float3 radiance = incoming * NoL;

    float3 H   = SafeNormalize(L + s.V);
    float  LoH = saturate(dot(L, H));

#if defined(_ZS_DIFFUSE_LAMBERT)
    float3 brdf = s.diffuse;
#else
    float3 brdf = s.diffuse * ZS_DiffuseBurley(s.NoV, NoL, LoH, s.diffRoughness);
#endif

    [branch]
    if (s.useSpec)
    {
        float  NoH = saturate(dot(s.N, H));

#if defined(_ZS_SPECULAR_URP)
        // Same approximation as DirectBRDFSpecular in URP, with the filtered roughness
        float d    = NoH * NoH * (s.a2 - 1.0) + 1.00001;
        float term = s.a2 / (d * d * max(0.1, LoH * LoH) * (sqrt(s.a2) * 4.0 + 2.0));
        brdf += min(term, ZS_MAX_SPEC_TERM) * s.f0 * s.energyComp;
#else
        // D (GGX, without 1/pi: in URP light is already multiplied by pi)
        float d = (NoH * s.a2 - NoH) * NoH + 1.0;
        float D = s.a2 / max(d * d, 1e-8);

        // V (height-correlated Smith) = G / (4 NoL NoV)
        float ggxV = NoL  * sqrt(s.NoV * s.NoV * (1.0 - s.a2) + s.a2);
        float ggxL = s.NoV * sqrt(NoL  * NoL  * (1.0 - s.a2) + s.a2);
        float Vis  = 0.5 / max(ggxV + ggxL, 1e-5);

        float3 F = s.f0 + (s.f90 - s.f0) * ZS_Pow5(1.0 - LoH);

        brdf += min(D * Vis, ZS_MAX_SPEC_TERM) * F * s.energyComp;
#endif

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

// ——— Main function ———————————————————————————————————————————————————————————

URP_LIGHT_ACCUM4 ZS_UniversalFragmentPBR(InputData inputData, SurfaceData surfaceData,
    bool isSpecularSetup, bool useSpecularHighlights, bool useAlphaPremultiply, bool useClearCoat,
    bool receiveShadows, bool isSurfaceTypeTransparent, bool useEnvironmentReflections)
{
    BRDFData brdfData = InitializeBRDFData(surfaceData, isSpecularSetup, useAlphaPremultiply);

#if defined(DEBUG_DISPLAY)
    float4 debugColor;
    if (CanDebugOverrideOutputColor(inputData, surfaceData, brdfData, debugColor))
    {
        return CompensateDebugColorForPreExposure(debugColor);
    }
#endif

    // ——— Geometry ————————————————————————————————————————————————————————————
    float3 N  = normalize(float3(inputData.normalWS));
    float3 V  = float3(inputData.viewDirectionWS);
    float3 Ng = (dot(inputData.geometricNormalWS, inputData.geometricNormalWS) > 1e-8) ? normalize(inputData.geometricNormalWS) : N;

    float NoVraw = dot(N, V);
    float NoV    = abs(NoVraw) + 1e-5;
    float NoVs   = saturate(NoVraw);

    // ——— Material parameters —————————————————————————————————————————————————
    float3 diffuseColor = float3(brdfData.diffuse);
    float3 f0           = float3(brdfData.specular);
    float  f90s         = saturate(50.0 * dot(f0, float3(0.33, 0.33, 0.33)));
    float3 f90          = float3(f90s, f90s, f90s);

    float perceptualRoughness = max(float(brdfData.perceptualRoughness), ZS_MIN_PERCEPTUAL_ROUGHNESS);
    float diffuseRoughness    = perceptualRoughness;   // Burley uses roughness BEFORE specular AA

#if defined(ZS_CLEARCOAT_ON)
    float3 coatN         = ZS_CoatNormal(N, Ng);
    float  coatNoV       = saturate(dot(coatN, V));
    float  coatRoughness = max(g_ZSCoatRoughness, ZS_MIN_PERCEPTUAL_ROUGHNESS);
    // f90 stays as computed from the air-interface F0; a rough coat also blurs the base
    f0                  = lerp(f0, ZS_CoatBaseF0(f0), g_ZSCoatMask);
    perceptualRoughness = lerp(perceptualRoughness, max(perceptualRoughness, coatRoughness), g_ZSCoatMask);

    float coatAlpha = coatRoughness * coatRoughness;
    #if defined(_ZS_SPECULAR_AA_OFF)
    float coatA2    = max(coatAlpha * coatAlpha, 1e-6);
    #else
    float coatA2    = max(ZS_FilterRoughness2(g_ZSTriNg, coatAlpha * coatAlpha), 1e-6);
    #endif
    #if defined(ZS_TOKSVIG_ON)
    // The part of the base normal map the coat follows brings its variance with it
    float coatVariance = g_ZSNormalVariance * _ZSClearCoatNormalInfluence * _ZSClearCoatNormalInfluence;
    coatA2          = min(coatA2 + min(2.0 * coatVariance * _ZSToksvigStrength, ZS_TOKSVIG_MAX), 1.0);
    #endif
    coatAlpha       = sqrt(coatA2);
    coatRoughness   = sqrt(coatAlpha);
#endif
    float alpha0 = perceptualRoughness * perceptualRoughness;
#if defined(_ZS_SPECULAR_AA_OFF)
    float a2     = max(alpha0 * alpha0, 1e-6);
#else
    float a2     = max(ZS_FilterRoughness2(g_ZSTriNg, alpha0 * alpha0), 1e-6);   // specular AA (geometric)
#endif
#if defined(ZS_TOKSVIG_ON)
    // + sub-pixel normal map variance (variances add, same 2*sigma^2 convention as above)
    a2 = min(a2 + min(2.0 * g_ZSNormalVariance * _ZSToksvigStrength, ZS_TOKSVIG_MAX), 1.0);
#endif
    float alpha  = sqrt(a2);
    perceptualRoughness = sqrt(alpha);

    // Multi-scatter energy compensation
    float2 dfg  = ZS_EnvBRDFApprox(perceptualRoughness, NoVs);
    float  Ess  = max(dfg.x + dfg.y, 1e-3);
#if defined(_ZS_ENERGY_COMP_OFF)
    float3 energyComp   = 1.0;
#else
    float3 energyComp   = 1.0 + f0 * (rcp(Ess) - 1.0);
#endif
#if defined(_ZS_ENV_BRDF_URP)
    float  fresnel4     = (1.0 - NoVs) * (1.0 - NoVs);
    fresnel4           *= fresnel4;
    float3 envSpecColor = lerp(f0, float(brdfData.grazingTerm).xxx, fresnel4) / (a2 + 1.0) * energyComp;
#else
    float3 envSpecColor = (f0 * dfg.x + f90 * dfg.y) * energyComp;
#endif

    ZSShading s;
    s.diffuse    = diffuseColor;
    s.f0         = f0;
    s.f90        = f90;
    s.energyComp = energyComp;
    s.a2         = a2;
    s.diffRoughness = diffuseRoughness;
    s.N          = N;
    s.V          = V;
    s.NoV        = NoV;
    s.useSpec    = useSpecularHighlights;
#if !defined(_ZS_TERMINATOR_OFF)
    s.Ng         = Ng;
#endif
#if defined(ZS_CLEARCOAT_ON)
    s.coatN      = coatN;
    s.coatA2     = coatA2;
    s.coatMask   = g_ZSCoatMask;
#endif
#if defined(ZS_SHEEN_ON)
    float sheenAlbedo = ZS_SheenAlbedo(NoVs, g_ZSSheenRoughness);
    s.sheenColor      = g_ZSSheenColor;
    s.sheenRoughness  = g_ZSSheenRoughness;
    s.sheenScale      = 1.0 - Max3(g_ZSSheenColor.r, g_ZSSheenColor.g, g_ZSSheenColor.b) * sheenAlbedo;
#endif

    // ——— AO, shadows, main light —————————————————————————————————————————————
    half4 shadowMask = CalculateShadowMask(inputData);
    AmbientOcclusionFactor aoFactor = CreateAmbientOcclusionFactor(inputData, surfaceData, isSurfaceTypeTransparent);
    uint meshRenderingLayers = GetMeshRenderingLayer();

    Light mainLight = GetMainLight(inputData, shadowMask, aoFactor, receiveShadows, isSurfaceTypeTransparent);
    MixRealtimeAndBakedGI(mainLight, inputData.normalWS, inputData.bakedGI);

    LightingData lightingData = CreateLightingData(inputData, surfaceData);

    // ——— Indirect lighting ———————————————————————————————————————————————————
    {
        float ao = saturate(float(aoFactor.indirectAmbientOcclusion));

        float3 R = reflect(-V, N);
#if defined(_ZS_HORIZON_OFF)
        float horizon = 1.0;
#else
        float horizon = saturate(1.0 + ZS_HORIZON_FADE * dot(R, Ng));
        horizon *= horizon;
#endif

#if defined(_ZS_REFLECTION_MIRROR)
        float3 Rd = R;
#else
        // For rough surfaces the dominant direction is closer to normal
        float  dominant = (1.0 - alpha) * (sqrt(1.0 - alpha) + alpha);
        float3 Rd = normalize(lerp(N, R, dominant));
#endif

        float3 indirectSpec = float3(GlossyEnvironmentReflection(
            half3(Rd), inputData.positionWS, half(perceptualRoughness), half(1.0),
            inputData.normalizedScreenSpaceUV, useEnvironmentReflections));

#if defined(_ZS_SPEC_OCCLUSION_URP)
        float specOcc = ao * horizon;
#else
        float specOcc = ZS_SpecularOcclusion(NoVs, ao, alpha) * horizon;
#endif
#if defined(_ZS_DIFFUSE_AO_URP)
        float3 diffuseAO = ao;
#else
        float3 diffuseAO = ZS_MultiBounceAO(ao, float3(brdfData.albedo));
#endif

#if defined(_ZS_DIFFUSE_HORIZON_OFF)
        float diffuseHorizon = 1.0;
#else
        // Normal map relief that leans away from the geometric surface sees less of the sky above it:
        // irradiance of a uniform sky clipped by the geometric plane is (1 + cos(theta)) / 2,
        // theta = angle between N and Ng. Flat areas (N == Ng) are untouched
        float diffuseHorizon = saturate(0.5 + 0.5 * dot(N, Ng));
#endif

        float3 giDiffuse = float3(inputData.bakedGI) * diffuseColor * diffuseAO * diffuseHorizon;
        float3 giSpec    = indirectSpec * envSpecColor * specOcc;
        float3 gi        = giDiffuse + giSpec;

#if defined(ZS_SHEEN_ON)
        // Approximation: the GGX-prefiltered probe stands in for a Charlie-prefiltered one
        float3 sheenEnv = float3(GlossyEnvironmentReflection(
            half3(R), inputData.positionWS, half(s.sheenRoughness), half(1.0),
            inputData.normalizedScreenSpaceUV, useEnvironmentReflections));
        float  sheenOcc = ZS_LobeOcclusion(NoVs, ao, s.sheenRoughness * s.sheenRoughness) * horizon;
        gi = gi * s.sheenScale + sheenEnv * s.sheenColor * (sheenAlbedo * sheenOcc);
#endif

#if defined(ZS_CLEARCOAT_ON)
        float3 coatR = reflect(-V, coatN);
    #if defined(_ZS_HORIZON_OFF)
        float coatHorizon = 1.0;
    #else
        float coatHorizon = saturate(1.0 + ZS_HORIZON_FADE * dot(coatR, Ng));
        coatHorizon *= coatHorizon;
    #endif
        float3 coatEnv = float3(GlossyEnvironmentReflection(
            half3(coatR), inputData.positionWS, half(coatRoughness), half(1.0),
            inputData.normalizedScreenSpaceUV, useEnvironmentReflections));
        float2 coatDfg = ZS_EnvBRDFApprox(coatRoughness, coatNoV);
        float  coatOcc = ZS_LobeOcclusion(coatNoV, ao, coatAlpha) * coatHorizon;
        float  coatFv  = ZS_CoatFresnel(coatNoV) * s.coatMask;
        gi = gi * (1.0 - coatFv)
           + coatEnv * ((ZS_CoatF0() * coatDfg.x + coatDfg.y) * s.coatMask * coatOcc);
#endif

        if (IsOnlyAOLightingFeatureEnabled())
            lightingData.giColor = URP_LIGHT_ACCUM3(ao, ao, ao);
        else
            lightingData.giColor = URP_LIGHT_ACCUM3(gi);
    }

    // ——— Direct lighting —————————————————————————————————————————————————————
    if (IsMatchingLightLayer(mainLight, meshRenderingLayers))
    {
        lightingData.mainLightColor = URP_LIGHT_ACCUM3(ZS_LightPBR(s, mainLight, 1.0));
    }

    #if defined(_ADDITIONAL_LIGHTS)
    uint pixelLightCount = GetAdditionalLightsCount();

    #if USE_CLUSTER_LIGHT_LOOP
    [loop] for (uint lightIndex = 0; lightIndex < min(URP_FP_DIRECTIONAL_LIGHTS_COUNT, MAX_VISIBLE_LIGHTS); lightIndex++)
    {
        CLUSTER_LIGHT_LOOP_SUBTRACTIVE_LIGHT_CHECK

        Light light = GetAdditionalLight(lightIndex, inputData, shadowMask, aoFactor, receiveShadows, isSurfaceTypeTransparent);

        if (IsMatchingLightLayer(light, meshRenderingLayers))
        {
            lightingData.additionalLightsColor += URP_LIGHT_ACCUM3(ZS_LightPBR(s, light, ZS_AdditionalSelfShadow(light)));
        }
    }
    #endif

    LIGHT_LOOP_BEGIN(pixelLightCount)
        Light light = GetAdditionalLight(lightIndex, inputData, shadowMask, aoFactor, receiveShadows, isSurfaceTypeTransparent);

        if (IsMatchingLightLayer(light, meshRenderingLayers))
        {
            lightingData.additionalLightsColor += URP_LIGHT_ACCUM3(ZS_LightPBR(s, light, ZS_AdditionalSelfShadow(light)));
        }
    LIGHT_LOOP_END
    #endif

    #if defined(_ADDITIONAL_LIGHTS_VERTEX)
    float3 vertexDiffuse = float3(brdfData.diffuse);
        #if defined(ZS_SHEEN_ON)
    vertexDiffuse *= s.sheenScale;
        #endif
        #if defined(ZS_CLEARCOAT_ON)
    vertexDiffuse *= 1.0 - ZS_CoatFresnel(coatNoV) * s.coatMask;
        #endif
    lightingData.vertexLightingColor += inputData.vertexLighting * vertexDiffuse;
    #endif

#if !defined(_EXPOSURE) && REAL_IS_HALF && !defined(UNITY_PLATFORM_META_QUEST)
    return min(CalculateFinalColor(lightingData, surfaceData.alpha), HALF_MAX);
#else
    return CalculateFinalColor(lightingData, surfaceData.alpha);
#endif
}

#endif // ZIGDARKS_LIGHTING_INCLUDED
