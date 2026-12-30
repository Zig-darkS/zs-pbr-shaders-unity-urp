#ifndef ZIGDARKS_MOTION_VECTORS_INCLUDED
#define ZIGDARKS_MOTION_VECTORS_INCLUDED

// =============================================================================
//  ZigdarkS motion vectors (MotionVectors / XRMotionVectors passes).
//
//  Same as URP ObjectMotionVectors.hlsl, except the alpha clip follows the
//  planar mapping (_ZS_TRIPLANAR / _ZS_BIPLANAR), so cutout silhouettes match the lit pass.
//  Include AFTER LitInput.hlsl and Material/ZigdarkS.SurfaceMaps.hlsl.
// =============================================================================

#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/LODCrossFade.hlsl"
#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/MotionVectorsCommon.hlsl"
#include "Packages/com.unity.render-pipelines.universal/Shaders/Utils/MetallicSpecGloss.hlsl"
#include "Packages/com.unity.render-pipelines.universal/Shaders/Utils/SpecGloss.hlsl"

// Planar alpha clip needs the surface position and normal.
#if (defined(_ZS_TRIPLANAR) || defined(_ZS_BIPLANAR)) && defined(_ALPHATEST_ON)
    #define ZS_MOTION_PLANAR 1
#else
    #define ZS_MOTION_PLANAR 0
#endif

struct ZSMotionAttributes
{
    float4 position : POSITION;
    #if defined(_ALPHATEST_ON) || APPLICATION_SPACE_WARP_MOTION_TRANSPARENT
        float2 uv : TEXCOORD0;
    #endif
    float3 positionOld : TEXCOORD4;
    #if defined(_ADD_PRECOMPUTED_VELOCITY)
        float3 alembicMotionVector : TEXCOORD5;
    #endif
    #if ZS_MOTION_PLANAR
        float3 normalOS : NORMAL;
    #endif
    UNITY_VERTEX_INPUT_INSTANCE_ID
};

struct ZSMotionVaryings
{
    float4 positionCS                 : SV_POSITION;
    float4 positionCSNoJitter         : POSITION_CS_NO_JITTER;
    float4 previousPositionCSNoJitter : PREV_POSITION_CS_NO_JITTER;
    #if defined(_ALPHATEST_ON) || APPLICATION_SPACE_WARP_MOTION_TRANSPARENT
        float2 uv : TEXCOORD0;
    #endif
    #if ZS_MOTION_PLANAR
        float3 positionWS : TEXCOORD1;
        float3 normalWS   : TEXCOORD2;
    #endif
    UNITY_VERTEX_INPUT_INSTANCE_ID
    UNITY_VERTEX_OUTPUT_STEREO
};

ZSMotionVaryings ZSMotionVertex(ZSMotionAttributes input)
{
    ZSMotionVaryings output = (ZSMotionVaryings)0;

    UNITY_SETUP_INSTANCE_ID(input);
    UNITY_TRANSFER_INSTANCE_ID(input, output);
    UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(output);

    const VertexPositionInputs vertexInput = GetVertexPositionInputs(input.position.xyz);

    #if defined(_ALPHATEST_ON) || APPLICATION_SPACE_WARP_MOTION_TRANSPARENT
        output.uv = TRANSFORM_TEX(input.uv, _BaseMap);
    #endif

    #if ZS_MOTION_PLANAR
        output.positionWS = vertexInput.positionWS;
        output.normalWS   = TransformObjectToWorldNormal(input.normalOS);
    #endif

    #if defined(APPLICATION_SPACE_WARP_MOTION)
        // We do not need jittered position in ASW
        output.positionCSNoJitter = mul(_NonJitteredViewProjMatrix, mul(UNITY_MATRIX_M, input.position));
        output.positionCS = output.positionCSNoJitter;
    #else
        // Jittered. Match the frame.
        output.positionCS = vertexInput.positionCS;
        output.positionCSNoJitter = mul(_NonJitteredViewProjMatrix, mul(UNITY_MATRIX_M, input.position));
    #endif

    float4 prevPos = (unity_MotionVectorsParams.x == 1) ? float4(input.positionOld, 1) : input.position;

    #if defined(_ADD_PRECOMPUTED_VELOCITY)
        prevPos = prevPos - float4(input.alembicMotionVector, 0);
    #endif

    output.previousPositionCSNoJitter = mul(_PrevViewProjMatrix, mul(UNITY_PREV_MATRIX_M, prevPos));

    return output;
}

float4 ZSMotionFragment(ZSMotionVaryings input) : SV_Target
{
    UNITY_SETUP_INSTANCE_ID(input);
    UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);

    #if ZS_MOTION_PLANAR
        ZS_PrepareTriplanar(input.positionWS, input.normalWS, float4(0.0, 0.0, 0.0, 1.0));
    #endif

    #if defined(_ALPHATEST_ON)
        half albedoAlpha = ZS_SampleBaseMap(input.uv).a;
        AlphaDiscard((UseSmoothnessTextureAlbedoChannelA() || UseGlossinessFromBaseAlpha()) ? _BaseColor.a : albedoAlpha * _BaseColor.a, _Cutoff);
    #endif

    LODFadeCrossFade(input.positionCS);

    #if defined(APPLICATION_SPACE_WARP_MOTION)
        #if APPLICATION_SPACE_WARP_MOTION_TRANSPARENT
            clip((ZS_SampleBaseMap(input.uv).a * _BaseColor.a) - 0.001);
        #endif
        return float4(CalcAswNdcMotionVectorFromCsPositions(input.positionCSNoJitter, input.previousPositionCSNoJitter), 1);
    #else
        return float4(CalcNdcMotionVectorFromCsPositions(input.positionCSNoJitter, input.previousPositionCSNoJitter), 0, 0);
    #endif
}

#endif // ZIGDARKS_MOTION_VECTORS_INCLUDED
