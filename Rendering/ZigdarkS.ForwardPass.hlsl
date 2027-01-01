#ifndef ZIGDARKS_FORWARD_PASS_INCLUDED
#define ZIGDARKS_FORWARD_PASS_INCLUDED

// =============================================================================
//  ZigdarkS ForwardLit Pass entry point.
//  Include AFTER Material/Parallax, Lighting/SelfShadow, Lighting/Lighting,
//  and URP LitForwardPass.hlsl (with LitPassFragment renamed to LitPassFragment_URP).
// =============================================================================

TEXTURE2D_X(_ContactShadowTexture);   // sampled only when _CONTACT_SHADOWS_ON

void LitPassFragmentPOM(
    Varyings input
    , out half4 outColor : SV_Target0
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

    float2 screenUV = GetNormalizedScreenSpaceUV(input.positionCS);
    float2 uvOrig = input.uv;   // UV before POM (for derivatives)

    #if defined(REQUIRES_WORLD_SPACE_TANGENT_INTERPOLATOR)
        ZS_PrepareTriplanar(input.positionWS, input.normalWS, input.tangentWS);
    #else
        ZS_PrepareTriplanar(input.positionWS, input.normalWS, float4(0.0, 0.0, 0.0, 1.0));
    #endif

#if defined(ZS_POM_ON)
    float3 displacedPositionWS;
    bool applied = ZS_ParallaxOcclusionMapping(input.uv, input.positionWS, input.normalWS, displacedPositionWS);
    #if defined(ZS_POM_WRITE_DEPTH)
        outDepth = applied ? ZS_DeviceDepth(displacedPositionWS) : input.positionCS.z;
    #endif
#endif

#if defined(ZS_TOKSVIG_ON)
    // Normal map variance inside the pixel (gradients of the ORIGINAL uv, at top level).
    g_ZSNormalVariance = ZS_NormalMapVariance(
        input.uv, g_ZSTriPos, ddx(uvOrig), ddy(uvOrig),
        ddx(input.positionWS), ddy(input.positionWS));
#endif

    // Clear coat / sheen maps, UV after POM
#if defined(REQUIRES_WORLD_SPACE_TANGENT_INTERPOLATOR)
    ZS_PrepareLayers(input.uv, input.normalWS, input.tangentWS);
#else
    ZS_PrepareLayers(input.uv, input.normalWS, float4(0.0, 0.0, 0.0, 1.0));
#endif

#if defined(ZS_NORMAL_SHADOW_ON)
    // State for normal map shadow (ddx/ddy — only here, at top level).
    ZS_PrepareNormalShadow(uvOrig, input.uv, input.positionWS, input.normalWS, input.tangentWS);
#endif

    // Multiplier for MAIN light: POM/Normal shadows by its direction + contact shadows.
    // Other sources (spot/point) are calculated separately in LightingPhysicallyBased hook.
    float selfShadow = 1.0;
#if defined(ZS_POM_SHADOW_ON)
    selfShadow *= ZS_PomShadowForDir(normalize(_MainLightPosition.xyz));
#endif
#if defined(ZS_NORMAL_SHADOW_ON)
    selfShadow *= ZS_NormalShadowForDir(normalize(_MainLightPosition.xyz));
#endif
#if !defined(_RECEIVE_SHADOWS_OFF)
    if (_CONTACT_SHADOWS_ON)
        selfShadow *= SAMPLE_TEXTURE2D_X_LOD(_ContactShadowTexture, sampler_LinearClamp, screenUV, 0).r;
#endif

#if defined(ZS_SELF_SHADOW_HOOKED)
    g_ZSSelfShadow = selfShadow;   // main light (via _MainLightColor)
#endif

#ifdef _WRITE_RENDERING_LAYERS
    LitPassFragment_URP(input, outColor, outRenderingLayers);
#else
    LitPassFragment_URP(input, outColor);
#endif
}

#endif // ZIGDARKS_FORWARD_PASS_INCLUDED
