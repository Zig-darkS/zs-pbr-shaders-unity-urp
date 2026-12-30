#ifndef ZIGDARKS_TRIPLANAR_INCLUDED
#define ZIGDARKS_TRIPLANAR_INCLUDED

// =============================================================================
//  ZigdarkS: planar-aware surface map samplers.
//  Projection frame and coordinate helpers live in Common/ZigdarkS.Planar.hlsl.
// =============================================================================

#include "Common/ZigdarkS.Planar.hlsl"

// --- Surface maps -------------------------------------------------------------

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

#endif // ZIGDARKS_TRIPLANAR_INCLUDED
