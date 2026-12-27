#ifndef ZIGDARKS_MASK_INCLUDED
#define ZIGDARKS_MASK_INCLUDED

// =============================================================================
//  ZigdarkS: Mask modes (_ZSMaskMode in the material).
//
//  PBR Standard (_ZS_PBR_MASK, default): separate maps.
//      Metallic  = _MetallicGlossMap.r, or the _Metallic slider.
//      Roughness = _ZSRoughnessMap.r (_ZS_ROUGHNESSMAP), or the _ZSRoughnessValue slider.
//      AO from _OcclusionMap, Height from _ParallaxMap.
//  Packed Mask (_ZS_PACKED_MASK): one map _ZSMaskMap:
//      R = Metallic, G = AO, B = POM Height, A = Roughness (x _ZSRoughnessScale).
//  Deprecated URP (no keyword): classic URP Lit, Metallic/Smoothness from
//      _MetallicGlossMap (or Albedo alpha).
//
//  Connection: ZigdarkS.POMProps.hlsl (BEFORE LitInput.hlsl), with ZS_OVERRIDE_SURFACE,
//  renames URP functions InitializeStandardLitSurfaceData / SampleMetallicSpecGloss to
//  ZS_URP_*. Here (AFTER LitInput.hlsl) wrappers are declared under original names,
//  so all passes (Forward, GBuffer, DepthNormals, Meta) get the ZigdarkS surface.
//
//  Mapping (_ZS_TRIPLANAR / _ZS_BIPLANAR) is resolved by ZigdarkS.Triplanar.hlsl, included below.
// =============================================================================

#include "ZigdarkS.Triplanar.hlsl"
#include "ZigdarkS.Dev.hlsl"

TEXTURE2D(_ZSMaskMap);
SAMPLER(sampler_ZSMaskMap);
TEXTURE2D(_ZSRoughnessMap);
SAMPLER(sampler_ZSRoughnessMap);

// ZigdarkS AO: ambient occlusion multiplier from height map.
// Filled in ZigdarkS.POM.hlsl (ZS_ParallaxOcclusionMapping), applied below.
// 1.0 = neutral (POM not applied or AO disabled).
static float g_ZSPomAO = 1.0;

#if defined(ZS_OVERRIDE_SURFACE)

#undef InitializeStandardLitSurfaceData
#undef SampleMetallicSpecGloss

half4 ZS_SampleMask(float2 uv)
{
#if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        return (half4)ZS_TriSample2D(_ZSMaskMap, sampler_ZSMaskMap, g_ZSTriPos, _BaseMap_ST);
#endif
    return SAMPLE_TEXTURE2D(_ZSMaskMap, sampler_ZSMaskMap, uv);
}

half4 ZS_SampleRoughness(float2 uv)
{
#if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        return (half4)ZS_TriSample2D(_ZSRoughnessMap, sampler_ZSRoughnessMap, g_ZSTriPos, _BaseMap_ST);
#endif
    return SAMPLE_TEXTURE2D(_ZSRoughnessMap, sampler_ZSRoughnessMap, uv);
}

half4 ZS_SampleMetallicGloss(float2 uv)
{
#if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        return (half4)ZS_TriSample2D(_MetallicGlossMap, sampler_MetallicGlossMap, g_ZSTriPos, _BaseMap_ST);
#endif
    return SAMPLE_TEXTURE2D(_MetallicGlossMap, sampler_MetallicGlossMap, uv);
}

// URP pass code (depth normals smoothness write) keeps the original name.
#undef SampleMetallicGlossMap
half4 SampleMetallicGlossMap(float2 uv) { return ZS_SampleMetallicGloss(uv); }

// Returns the same as URP original: rgb = metallic (r), a = smoothness.
half4 SampleMetallicSpecGloss(float2 uv, half albedoAlpha)
{
#if defined(_ZS_PACKED_MASK)
    half4 m = ZS_SampleMask(uv);
    return half4(m.r, m.r, m.r, 1.0h - m.a * _ZSRoughnessScale);
#else
    half  smoothness = _Smoothness;
    half  metallic   = _Metallic;

    if (UseMetallicSpecGlossMap())
    {
        half4 map  = ZS_SampleMetallicGloss(uv);
        metallic   = map.r;
        smoothness = map.a * _Smoothness;
    }

    if (UseSmoothnessTextureAlbedoChannelA())
        smoothness = albedoAlpha * _Smoothness;

    #if defined(_ZS_PBR_MASK)
        #if defined(_ZS_ROUGHNESSMAP)
            half roughness = ZS_SampleRoughness(uv).r;
        #else
            half roughness = _ZSRoughnessValue;
        #endif
        smoothness = 1.0h - roughness;
    #endif

    return half4(metallic, metallic, metallic, smoothness);
#endif
}

inline void InitializeStandardLitSurfaceData(float2 uv, out SurfaceData outSurfaceData)
{
    ZERO_INITIALIZE(SurfaceData, outSurfaceData);

    half4 albedoAlpha = ZS_SampleBaseMap(uv);

    outSurfaceData.alpha = AlphaDiscard(
        UseSmoothnessTextureAlbedoChannelA() ? GetBaseColor().a : albedoAlpha.a * GetBaseColor().a,
        GetCutoff());

    outSurfaceData.albedo = albedoAlpha.rgb * GetBaseColor().rgb;
#if defined(_ZS_DEV)
    outSurfaceData.albedo = ZS_ApplyDevTexture(outSurfaceData.albedo);
#endif
    if (UseAlphaModulate())
        outSurfaceData.albedo = ApplyAlphaModulate(outSurfaceData.albedo, outSurfaceData.alpha);

    half4 specGloss = SampleMetallicSpecGloss(uv, albedoAlpha.a);
    outSurfaceData.metallic   = specGloss.r;
    outSurfaceData.specular   = half3(0.0h, 0.0h, 0.0h);
    outSurfaceData.smoothness = specGloss.a;

    outSurfaceData.normalTS  = ZS_SampleNormalTS(uv);
    outSurfaceData.occlusion = ZS_SampleOcclusionValue(uv);
    outSurfaceData.emission  = ZS_SampleEmissionColor(uv);

    if (UseDetailMap())
    {
        half detailMask = ZS_SampleDetailMask(uv).a;

        half3 detailAlbedo = ZS_SampleDetailAlbedo(uv).rgb;
        detailAlbedo = UseDetailMapScaled() ? ScaleDetailAlbedo(detailAlbedo, GetDetailAlbedoMapScale())
                                            : half(2.0) * detailAlbedo;
        outSurfaceData.albedo *= LerpWhiteTo(detailAlbedo, detailMask);

        half3 detailNormalTS = normalize(ZS_SampleDetailNormalTS(uv));
        outSurfaceData.normalTS = lerp(outSurfaceData.normalTS,
            BlendNormalRNM(outSurfaceData.normalTS, detailNormalTS), detailMask);
    }

#if defined(_ZS_PACKED_MASK)
    half4 m = ZS_SampleMask(uv);
    outSurfaceData.metallic  = m.r;
    outSurfaceData.occlusion = lerp(1.0h, m.g, _OcclusionStrength);
#endif

    // ZigdarkS AO: multiply occlusion by ambient occlusion from height map,
    // found in ZS_ParallaxOcclusionMapping. Affects GI/ambient (via
    // inputData.bakedGI), direct lighting is not touched.
#if defined(_ZS_POM_AMBIENT_OCCLUSION)
    outSurfaceData.occlusion *= g_ZSPomAO;
#endif
}

#endif // ZS_OVERRIDE_SURFACE

#endif // ZIGDARKS_MASK_INCLUDED
