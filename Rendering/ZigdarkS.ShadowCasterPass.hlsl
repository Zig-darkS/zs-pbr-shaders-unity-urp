#ifndef ZIGDARKS_SHADOW_CASTER_PASS_INCLUDED
#define ZIGDARKS_SHADOW_CASTER_PASS_INCLUDED

// =============================================================================
//  ZigdarkS ShadowCaster Pass (planar-aware alpha clip).
//  Include AFTER Material/SurfaceMaps and URP ShadowCasterPass.hlsl.
// =============================================================================

struct ZSShadowVaryings
{
    #if defined(_ALPHATEST_ON)
        float2 uv       : TEXCOORD0;
    #endif
    #if defined(ZS_PLANAR_ON)
        float3 positionWS : TEXCOORD1;
        float3 normalWS   : TEXCOORD2;
    #endif
    float4 positionCS   : SV_POSITION;
    UNITY_VERTEX_INPUT_INSTANCE_ID
};

ZSShadowVaryings ZSShadowPassVertex(Attributes input)
{
    ZSShadowVaryings output = (ZSShadowVaryings)0;
    UNITY_SETUP_INSTANCE_ID(input);
    UNITY_TRANSFER_INSTANCE_ID(input, output);

    output.positionCS = GetShadowPositionHClip(input);

    #if defined(_ALPHATEST_ON)
        output.uv = TRANSFORM_TEX(input.texcoord, _BaseMap);
    #endif
    #if defined(ZS_PLANAR_ON)
        output.positionWS = TransformObjectToWorld(input.positionOS.xyz);
        output.normalWS   = TransformObjectToWorldNormal(input.normalOS);
    #endif

    return output;
}

half4 ZSShadowPassFragment(ZSShadowVaryings input) : SV_Target
{
    UNITY_SETUP_INSTANCE_ID(input);

    #if defined(_ALPHATEST_ON)
        #if defined(ZS_PLANAR_ON)
            ZS_PrepareTriplanar(input.positionWS, input.normalWS, float4(0.0, 0.0, 0.0, 1.0));
        #endif
        half albedoAlpha = ZS_SampleBaseMap(input.uv).a;
        AlphaDiscard((UseSmoothnessTextureAlbedoChannelA() || UseGlossinessFromBaseAlpha()) ? _BaseColor.a : albedoAlpha * _BaseColor.a, _Cutoff);
    #endif

    LODFadeCrossFade(input.positionCS);

    return 0;
}

#endif // ZIGDARKS_SHADOW_CASTER_PASS_INCLUDED
