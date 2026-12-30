#ifndef ZIGDARKS_LIGHTING_INCLUDED
#define ZIGDARKS_LIGHTING_INCLUDED

// Include SelfShadow BEFORE URP Lighting.hlsl so ForwardLit's _MainLightColor
// and LightingPhysicallyBased hooks are active when Lighting.hlsl is parsed.
#include "ZigdarkS.SelfShadow.hlsl"
#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"
#include "../Surface/ZigdarkS.Lit.hlsl"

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

// ——— Direct lighting —————————————————————————————————————————————————————————

float3 ZS_LightPBR(ZSShading s, Light light, float selfShadow)
{
    float atten = light.distanceAttenuation * light.shadowAttenuation * selfShadow;
    return ZS_EvaluateDirectSurface(s, float3(light.direction), float3(light.color), atten);
}

// ——— Indirect lighting ———————————————————————————————————————————————————————

URP_LIGHT_ACCUM3 ZS_EvaluateIndirectLighting(
    InputData inputData,
    AmbientOcclusionFactor aoFactor,
    float3 albedo,
    ZSShading s,
    float  alpha,
    float  perceptualRoughness,
    float3 envSpecColor,
    float  NoVs,
    float3 Ng,
    bool   useEnvironmentReflections
#if defined(ZS_CLEARCOAT_ON)
    , float coatNoV
    , float coatRoughness
    , float coatAlpha
#endif
#if defined(ZS_SHEEN_ON)
    , float sheenAlbedo
#endif
)
{
    float ao = saturate(float(aoFactor.indirectAmbientOcclusion));

    float3 R = reflect(-s.V, s.N);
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
    float3 Rd = normalize(lerp(s.N, R, dominant));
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
    float3 diffuseAO = ZS_MultiBounceAO(ao, albedo);
#endif

#if defined(_ZS_DIFFUSE_HORIZON_OFF)
    float diffuseHorizon = 1.0;
#else
    // Normal map relief that leans away from the geometric surface sees less of the sky above it:
    // irradiance of a uniform sky clipped by the geometric plane is (1 + cos(theta)) / 2,
    // theta = angle between N and Ng. Flat areas (N == Ng) are untouched
    float diffuseHorizon = saturate(0.5 + 0.5 * dot(s.N, Ng));
#endif

    float3 giDiffuse = float3(inputData.bakedGI) * s.diffuse * diffuseAO * diffuseHorizon;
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
    float3 coatR = reflect(-s.V, s.coatN);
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
        return URP_LIGHT_ACCUM3(ao, ao, ao);
    else
        return URP_LIGHT_ACCUM3(gi);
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

    // ——— Surface shading parameters ——————————————————————————————————————————
    float3 diffuseColor = float3(brdfData.diffuse);
    ZSShading s;
    float  alpha;
    float  perceptualRoughness;
    float3 envSpecColor;
#if defined(ZS_CLEARCOAT_ON)
    float  coatNoV;
    float  coatRoughness;
    float  coatAlpha;
#endif
#if defined(ZS_SHEEN_ON)
    float  sheenAlbedo;
#endif
    ZS_BuildShading(
        diffuseColor,
        float3(brdfData.specular),
        float(brdfData.grazingTerm),
        float(brdfData.perceptualRoughness),
        N, V, Ng, NoV, NoVs,
        useSpecularHighlights,
        s,
        alpha,
        perceptualRoughness,
        envSpecColor
#if defined(ZS_CLEARCOAT_ON)
        , coatNoV
        , coatRoughness
        , coatAlpha
#endif
#if defined(ZS_SHEEN_ON)
        , sheenAlbedo
#endif
    );

    // ——— AO, shadows, main light —————————————————————————————————————————————
    half4 shadowMask = CalculateShadowMask(inputData);
    AmbientOcclusionFactor aoFactor = CreateAmbientOcclusionFactor(inputData, surfaceData, isSurfaceTypeTransparent);
    uint meshRenderingLayers = GetMeshRenderingLayer();

    Light mainLight = GetMainLight(inputData, shadowMask, aoFactor, receiveShadows, isSurfaceTypeTransparent);
    MixRealtimeAndBakedGI(mainLight, inputData.normalWS, inputData.bakedGI);

    LightingData lightingData = CreateLightingData(inputData, surfaceData);

    // ——— Indirect lighting ———————————————————————————————————————————————————
    lightingData.giColor = ZS_EvaluateIndirectLighting(
        inputData, aoFactor, float3(brdfData.albedo), s,
        alpha, perceptualRoughness, envSpecColor, NoVs, Ng,
        useEnvironmentReflections
#if defined(ZS_CLEARCOAT_ON)
        , coatNoV
        , coatRoughness
        , coatAlpha
#endif
#if defined(ZS_SHEEN_ON)
        , sheenAlbedo
#endif
    );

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
