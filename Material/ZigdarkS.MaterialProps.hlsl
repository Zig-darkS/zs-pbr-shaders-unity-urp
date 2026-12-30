#ifndef ZIGDARKS_MATERIAL_PROPS_INCLUDED
#define ZIGDARKS_MATERIAL_PROPS_INCLUDED

// =============================================================================
//  ZigdarkS Material Properties: material fields inside cbuffer UnityPerMaterial.
//
//  Include in EVERY pass STRICTLY BEFORE LitInput.hlsl.
//
//  Why: cbuffer UnityPerMaterial is declared in LitInput.hlsl from URP package,
//  it cannot be redeclared (error "Duplicate constant buffer declaration"),
//  and outside it properties break SRP Batcher / GPU Resident Drawer.
//  LitInput.hlsl inside this cbuffer expands macro
//  UNITY_TEXTURE_STREAMING_DEBUG_VARS — we override it: original content
//  + our variables. They get into UnityPerMaterial the same in all passes.
//
//  Like _BaseMap_ST, these properties are not in DOTS MaterialPropertyMetadata
//  (per-frame instance rewrite not needed), they are read from material cbuffer.
// =============================================================================

// Include original first so include-guard doesn't let LitInput
// redefine it back.
#include "Packages/com.unity.render-pipelines.core/ShaderLibrary/DebugMipmapStreamingMacros.hlsl"

#undef UNITY_TEXTURE_STREAMING_DEBUG_VARS
#define UNITY_TEXTURE_STREAMING_DEBUG_VARS              \
    float4 unity_MipmapStreaming_DebugTex_ST;           \
    float4 unity_MipmapStreaming_DebugTex_TexelSize;    \
    float4 unity_MipmapStreaming_DebugTex_MipInfo;      \
    float4 unity_MipmapStreaming_DebugTex_StreamInfo;   \
    float _ZSPomHeightBias;                             \
    float _ZSPomMinSteps;                               \
    float _ZSPomMaxSteps;                               \
    float _ZSPomRefineSteps;                            \
    float _ZSPomPixelsPerStep;                          \
    float _ZSPomFadeStartPx;                            \
    float _ZSPomFadeEndPx;                              \
    float _ZSPomMaxDistance;                            \
    float _ZSPomShadowStrength;                         \
    float _ZSPomShadowSteps;                            \
    float _ZSPomShadowHardness;                         \
    float _ZSNormalShadowStrength;                      \
    float _ZSNormalShadowSharpness;                     \
    float _ZSNormalShadowBias;                          \
    float _ZSNormalShadowLength;                        \
    float _ZSNormalShadowSteps;                         \
    float _ZSPomAOStrength;                             \
    float _ZSPomAORange;                                \
    float _ZSPomAOSteps;                                \
    float _ZSToksvigStrength;                           \
    float _ZSRoughnessValue;                            \
    float _ZSRoughnessScale;                            \
    float4 _ZSSheenColor;                               \
    float _ZSSheenRoughness;                            \
    float _ZSClearCoatMask;                             \
    float _ZSClearCoatRoughness;                        \
    float _ZSClearCoatIOR;                              \
    float _ZSClearCoatNormalInfluence;                  \
    float _ZSClearCoatNormalScale;                      \
    float4 _ZSDevGridColor;                             \
    float4 _ZSDevOverlayColor;                          \
    float4 _ZSDevST;

// Mask modes: rename URP functions so Material/ZigdarkS.SurfaceMaps.hlsl (after LitInput)
// declares wrappers under original names. Enabled in pass: #define ZS_OVERRIDE_SURFACE
// BEFORE include of this file.
#if defined(ZS_OVERRIDE_SURFACE)
    #define InitializeStandardLitSurfaceData ZS_URP_InitializeStandardLitSurfaceData
    #define SampleMetallicSpecGloss          ZS_URP_SampleMetallicSpecGloss
#endif

// Mapping: Material/ZigdarkS.SurfaceMaps.hlsl (after LitInput) provides the real samplers,
// URP pass code keeps calling them under the original names.
#define SampleBaseMap          ZS_URP_SampleBaseMap
#define SampleMetallicGlossMap ZS_URP_SampleMetallicGlossMap

#endif // ZIGDARKS_MATERIAL_PROPS_INCLUDED