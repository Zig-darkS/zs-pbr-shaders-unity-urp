#ifndef ZIGDARKS_DEPTH_NORMALS_PASS_INCLUDED
#define ZIGDARKS_DEPTH_NORMALS_PASS_INCLUDED

// =============================================================================
//  ZigdarkS DepthNormals Pass (planar + POM + optional SV_Depth + smoothness).
//  Include AFTER Material/Parallax and URP LitDepthNormalsPass.hlsl (with
//  DepthNormalsFragment renamed to ZS_DepthNormalsFragment_URP).
// =============================================================================

void DepthNormalsFragmentPOM(
    Varyings input
    , out half4 outNormalWS : SV_Target0
#ifdef _WRITE_RENDERING_LAYERS
    , out uint outRenderingLayers : SV_Target1
#endif
#if defined(ZS_POM_WRITE_DEPTH)
    , out float outDepth : SV_Depth
#endif
)
{
    UNITY_SETUP_INSTANCE_ID(input);
    UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);

    float3 positionWS = ZS_ReconstructPositionWS(input.positionCS);
#if defined(REQUIRES_WORLD_SPACE_TANGENT_INTERPOLATOR)
    ZS_PrepareTriplanar(positionWS, input.normalWS, input.tangentWS);
#else
    ZS_PrepareTriplanar(positionWS, input.normalWS, float4(0.0, 0.0, 0.0, 1.0));
#endif

#if defined(ZS_POM_ON)
    float3 displacedPositionWS;
    bool applied = ZS_ParallaxOcclusionMapping(input.uv, positionWS, input.normalWS, displacedPositionWS);
    #if defined(ZS_POM_WRITE_DEPTH)
        outDepth = applied ? ZS_DeviceDepth(displacedPositionWS) : input.positionCS.z;
    #endif
#endif

#if defined(_ALPHATEST_ON) || defined(_WRITE_SMOOTHNESS)
    float alpha = ZS_SampleBaseMap(input.uv).a;
#endif

#if defined(_ALPHATEST_ON)
    half discardAlpha = half(alpha) * GetBaseColor().a;
    if (UseSmoothnessTextureAlbedoChannelA() || UseGlossinessFromBaseAlpha())
        discardAlpha = GetBaseColor().a;
    AlphaDiscard(discardAlpha, GetCutoff());
#endif

    LODFadeCrossFade(input.positionCS);

    half3 normalWS = input.normalWS;

#if defined(REQUIRES_WORLD_SPACE_TANGENT_INTERPOLATOR)
    if (UseNormalMap() || UseDetailMap())
    {
        float sgn = input.tangentWS.w;
        float3 bitangent = sgn * cross(input.normalWS.xyz, input.tangentWS.xyz);
        half3 normalTS = ZS_SampleNormalTS(input.uv);

        if (UseDetailMap())
        {
            half detailMask = ZS_SampleDetailMask(input.uv).a;
            half3 detailNormalTS = normalize(ZS_SampleDetailNormalTS(input.uv));
            normalTS = lerp(normalTS, BlendNormalRNM(normalTS, detailNormalTS), detailMask);
        }

        normalWS = TransformTangentToWorld(normalTS, half3x3(input.tangentWS.xyz, bitangent.xyz, input.normalWS.xyz));
    }
#endif

    outNormalWS = half4(PackNormalWSToTexture(NormalizeNormalPerPixel(normalWS, UseNormalMap())), 0.0);

#if defined(_WRITE_SMOOTHNESS) && !defined(_SCREENSPACEREFLECTIONS_OFF)
    outNormalWS.a = SampleMetallicSpecGloss(input.uv, alpha).a;
#endif

#ifdef _WRITE_RENDERING_LAYERS
    outRenderingLayers = EncodeMeshRenderingLayer();
#endif
}

#endif // ZIGDARKS_DEPTH_NORMALS_PASS_INCLUDED
