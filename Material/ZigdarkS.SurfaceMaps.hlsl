#ifndef ZIGDARKS_SURFACE_MAPS_INCLUDED
#define ZIGDARKS_SURFACE_MAPS_INCLUDED

// =============================================================================
//  ZigdarkS Material Surface Maps & Mask Modes (_ZSMaskMode in the material).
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
//  Connection: Material/ZigdarkS.MaterialProps.hlsl (BEFORE LitInput.hlsl), with
//  ZS_OVERRIDE_SURFACE, renames URP functions InitializeStandardLitSurfaceData /
//  SampleMetallicSpecGloss to ZS_URP_*. Here (AFTER LitInput.hlsl) wrappers are
//  declared under original names, so all passes (Forward, GBuffer, DepthNormals,
//  Meta) get the ZigdarkS surface.
//
//  Mapping (_ZS_TRIPLANAR / _ZS_BIPLANAR) is resolved by Common/ZigdarkS.Planar.hlsl.
// =============================================================================

#include "../Common/ZigdarkS.Planar.hlsl"
#include "ZigdarkS.DevTexture.hlsl"

TEXTURE2D(_ZSMaskMap);
SAMPLER(sampler_ZSMaskMap);
TEXTURE2D(_ZSRoughnessMap);
SAMPLER(sampler_ZSRoughnessMap);

// ZigdarkS AO: ambient occlusion multiplier from height map.
// Filled in Material/ZigdarkS.Parallax.hlsl (ZS_ParallaxOcclusionMapping), applied below.
// 1.0 = neutral (POM not applied or AO disabled).
static float g_ZSPomAO = 1.0;

// Normal map specular AA (Toksvig-style, von Mises-Fisher). ForwardLit only.
#if defined(_ZS_NORMAL_TOKSVIG) && defined(_NORMALMAP)
    #define ZS_TOKSVIG_ON 1
#endif

#if defined(ZS_TOKSVIG_ON)
// Slope variance of the normal map inside the pixel footprint. Filled in the fragment
// function (needs ddx/ddy at top level), read during shading setup.
static float g_ZSNormalVariance = 0.0;
#endif

// ——— Surface map samplers (UV / Triplanar / Biplanar) ————————————————————————

half4 ZS_SampleBaseMap(float2 uv)
{
#if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        return (half4)ZS_TriSample2D(_BaseMap, sampler_BaseMap, g_ZSTriPos, _BaseMap_ST);
#endif
    return SAMPLE_TEXTURE2D(_BaseMap, sampler_BaseMap, uv);
}

// URP pass code (depth normals alpha clip, shadow caster) keeps the original name.
#undef SampleBaseMap
half4 SampleBaseMap(float2 uv) { return ZS_SampleBaseMap(uv); }

half3 ZS_SampleNormalTS(float2 uv)
{
    if (!UseNormalMap())
        return half3(0.0h, 0.0h, 1.0h);
#if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        return ZS_NWSToTangent(ZS_TriNormalWS(_BumpMap, sampler_BumpMap, g_ZSTriPos, _BaseMap_ST, GetBumpScale()));
#endif
    return UnpackNormalScale(SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, uv), GetBumpScale());
}

// Explicit gradients: safe inside the self shadow / variance loops.
half3 ZS_SampleNormalAtTS(float3 p, float2 uv, float2 gxUV, float2 gyUV, float3 gxW, float3 gyW)
{
    if (!UseNormalMap())
        return half3(0.0h, 0.0h, 1.0h);
#if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        return ZS_NWSToTangent(ZS_TriNormalWSGrad(_BumpMap, sampler_BumpMap, p, gxW, gyW, _BaseMap_ST, GetBumpScale()));
#endif
    return UnpackNormalScale(SAMPLE_TEXTURE2D_GRAD(_BumpMap, sampler_BumpMap, uv, gxUV, gyUV), GetBumpScale());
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

half ZS_SampleOcclusionValue(float2 uv)
{
    if (!UseOcclusionMap())
        return half(1.0);
#if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        return LerpWhiteTo(ZS_TriSample2D(_OcclusionMap, sampler_OcclusionMap, g_ZSTriPos, _BaseMap_ST).g, GetOcclusionStrength());
#endif
    return LerpWhiteTo(SAMPLE_TEXTURE2D(_OcclusionMap, sampler_OcclusionMap, uv).g, GetOcclusionStrength());
}

half3 ZS_SampleEmissionColor(float2 uv)
{
    if (!UseEmission())
        return half3(0.0h, 0.0h, 0.0h);
#if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        return ZS_TriSample2D(_EmissionMap, sampler_EmissionMap, g_ZSTriPos, _BaseMap_ST).rgb * GetEmissionColor().rgb;
#endif
    return SAMPLE_TEXTURE2D(_EmissionMap, sampler_EmissionMap, uv).rgb * GetEmissionColor().rgb;
}

half4 ZS_SampleDetailMask(float2 uv)
{
#if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        return (half4)ZS_TriSample2D(_DetailMask, sampler_DetailMask, g_ZSTriPos, _BaseMap_ST);
#endif
    return SAMPLE_TEXTURE2D(_DetailMask, sampler_DetailMask, uv);
}

half4 ZS_SampleDetailAlbedo(float2 uv)
{
#if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        return (half4)ZS_TriSample2D(_DetailAlbedoMap, sampler_DetailAlbedoMap, g_ZSTriPos, _DetailAlbedoMap_ST);
#endif
    float2 detailUv = uv * _DetailAlbedoMap_ST.xy + _DetailAlbedoMap_ST.zw;
    return SAMPLE_TEXTURE2D(_DetailAlbedoMap, sampler_DetailAlbedoMap, detailUv);
}

half3 ZS_SampleDetailNormalTS(float2 uv)
{
#if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        return ZS_NWSToTangent(ZS_TriNormalWS(_DetailNormalMap, sampler_DetailNormalMap, g_ZSTriPos, _DetailAlbedoMap_ST, GetDetailNormalMapScale()));
#endif
    float2 detailUv = uv * _DetailAlbedoMap_ST.xy + _DetailAlbedoMap_ST.zw;
    return UnpackNormalScale(SAMPLE_TEXTURE2D(_DetailNormalMap, sampler_DetailNormalMap, detailUv), GetDetailNormalMapScale());
}

// ——— Mask modes and URP SurfaceData overrides ————————————————————————————————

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

#endif // ZIGDARKS_SURFACE_MAPS_INCLUDED
