#ifndef ZIGDARKS_LIGHTING_INCLUDED
#define ZIGDARKS_LIGHTING_INCLUDED

#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"
#include "Common/ZigdarkS.Common.hlsl"
#include "Material/ZigdarkS.SurfaceMaps.hlsl"
#include "BRDF/ZigdarkS.BRDF.hlsl"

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
        float term = ZS_DirectSpecularURPTerm(NoH, LoH, s.a2);
        brdf += min(term, ZS_MAX_SPEC_TERM) * s.f0 * s.energyComp;
#else
        float D   = ZS_GGXDistribution(NoH, s.a2);
        float Vis = ZS_SmithHeightCorrelatedVis(s.NoV, NoL, s.a2);
        float3 F  = ZS_FresnelSchlick(s.f0, s.f90, LoH);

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
    float2 dfg        = ZS_EnvBRDFApprox(perceptualRoughness, NoVs);
    float3 energyComp = ZS_EnergyCompensation(f0, dfg);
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
