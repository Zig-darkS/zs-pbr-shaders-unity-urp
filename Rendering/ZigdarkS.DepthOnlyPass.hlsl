#ifndef ZIGDARKS_DEPTH_ONLY_PASS_INCLUDED
#define ZIGDARKS_DEPTH_ONLY_PASS_INCLUDED

// =============================================================================
//  ZigdarkS DepthOnly Pass (planar-aware alpha clip + POM + optional SV_Depth).
//  Include AFTER Material/Parallax and optional URP LODCrossFade.hlsl.
// =============================================================================

struct ZSDepthAttributes
{
    float4 positionOS : POSITION;
    float3 normalOS   : NORMAL;
    float2 texcoord   : TEXCOORD0;
    UNITY_VERTEX_INPUT_INSTANCE_ID
};

struct ZSDepthVaryings
{
    float2 uv         : TEXCOORD0;
    float3 positionWS : TEXCOORD1;
    half3  normalWS   : TEXCOORD2;
    float4 positionCS : SV_POSITION;
    UNITY_VERTEX_INPUT_INSTANCE_ID
    UNITY_VERTEX_OUTPUT_STEREO
};

ZSDepthVaryings ZSDepthOnlyVertex(ZSDepthAttributes input)
{
    ZSDepthVaryings output = (ZSDepthVaryings)0;
    UNITY_SETUP_INSTANCE_ID(input);
    UNITY_TRANSFER_INSTANCE_ID(input, output);
    UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(output);

    VertexPositionInputs vertexInput = GetVertexPositionInputs(input.positionOS.xyz);
    VertexNormalInputs   normalInput = GetVertexNormalInputs(input.normalOS);

    output.uv         = TRANSFORM_TEX(input.texcoord, _BaseMap);
    output.positionWS = vertexInput.positionWS;
    output.normalWS   = NormalizeNormalPerVertex(normalInput.normalWS);
    output.positionCS = vertexInput.positionCS;
    return output;
}

float ZSDepthOnlyFragment(
    ZSDepthVaryings input
#if defined(ZS_POM_WRITE_DEPTH)
    , out float outDepth : SV_Depth
#endif
) : SV_Target
{
    UNITY_SETUP_INSTANCE_ID(input);
    UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);

    ZS_PrepareTriplanar(input.positionWS, input.normalWS, float4(0.0, 0.0, 0.0, 1.0));

    float depth = input.positionCS.z;

#if defined(ZS_POM_ON)
    float3 displacedPositionWS;
    if (ZS_ParallaxOcclusionMapping(input.uv, input.positionWS, input.normalWS, displacedPositionWS))
        depth = ZS_DeviceDepth(displacedPositionWS);

    #if defined(ZS_POM_WRITE_DEPTH)
        outDepth = depth;
    #endif
#endif

    #if defined(_ALPHATEST_ON)
        Alpha(ZS_SampleBaseMap(input.uv).a, _BaseColor, _Cutoff);
    #endif

    #if defined(LOD_FADE_CROSSFADE)
        LODFadeCrossFade(input.positionCS);
    #endif

    return depth;
}

#endif // ZIGDARKS_DEPTH_ONLY_PASS_INCLUDED
