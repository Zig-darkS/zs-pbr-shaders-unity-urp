#ifndef ZIGDARKS_GBUFFER_PASS_INCLUDED
#define ZIGDARKS_GBUFFER_PASS_INCLUDED

// =============================================================================
//  ZigdarkS GBuffer Pass entry point (planar + POM + optional depth write).
//  Include AFTER Material/Parallax, URP LitGBufferPass.hlsl (with
//  LitGBufferPassFragment renamed to LitGBufferPassFragment_URP), and
//  URP GBufferOutputFormat.hlsl.
// =============================================================================

void LitGBufferPassFragmentPOM(
    Varyings input
    , out GBufferFragOutput output
#if defined(ZS_POM_WRITE_DEPTH)
    , out float outDepth : SV_Depth
#endif
)
{
    UNITY_SETUP_INSTANCE_ID(input);
    UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(input);

    #if defined(REQUIRES_WORLD_SPACE_TANGENT_INTERPOLATOR)
        ZS_PrepareTriplanar(input.positionWS, input.normalWS, input.tangentWS);
    #else
        ZS_PrepareTriplanar(input.positionWS, input.normalWS, float4(0.0, 0.0, 0.0, 1.0));
    #endif

#if defined(ZS_POM_ON)
    float3 displacedPositionWS;
    bool applied = ZS_ParallaxOcclusionMapping(input.uv, input.positionWS, input.normalWS, displacedPositionWS);
    float pomDepth = applied ? ZS_DeviceDepth(displacedPositionWS) : input.positionCS.z;
    #if defined(ZS_POM_WRITE_DEPTH)
        outDepth = pomDepth;
    #endif
#endif

    output = LitGBufferPassFragment_URP(input);

#if defined(ZS_POM_WRITE_DEPTH) && defined(GBUFFER_FEATURE_DEPTH)
    output.depth = pomDepth;
#endif
}

#endif // ZIGDARKS_GBUFFER_PASS_INCLUDED
