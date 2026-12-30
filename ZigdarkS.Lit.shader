Shader "ZigdarkS/Lit"
{
    Properties
    {
        // ---- ZigdarkS: mask mode (keywords are set by ZigdarkS.LitShaderGUI) ----
        // 0 = PBR Standard (separate maps, roughness)     -> _ZS_PBR_MASK
        // 1 = Packed Mask (R=Metal G=AO B=Height A=Rough)  -> _ZS_PACKED_MASK
        // 2 = Deprecated URP (classic URP Lit)             -> no keyword
        [Enum(PBR Standard, 0, Packed Mask, 1, Deprecated URP, 2)] _ZSMaskMode("Mask Mode", Float) = 0

        // 0 = UV (Tiling/Offset above), 1 = Triplanar, 2 = Biplanar (world space, same Tiling)
        // 1 -> _ZS_TRIPLANAR, 2 -> _ZS_BIPLANAR (both keywords are set by the GUI)
        [Enum(UV, 0, Triplanar, 1, Biplanar, 2)] _ZSMapMode("Mapping", Float) = 0

        [MainTexture] _BaseMap("Albedo Map", 2D) = "white" {}
        [MainColor] _BaseColor("Color", Color) = (1,1,1,1)

        _Cutoff("Alpha Cutoff", Range(0.0, 1.0)) = 0.5

        // ---- ZigdarkS: Dev Texture (see ZigdarkS.Dev.hlsl) ----
        [Toggle(_ZS_DEV)] _ZSDev("Dev Texture", Float) = 0
        [NoScaleOffset] _ZSDevGridMap("Grid Texture", 2D) = "white" {}
        [HDR] _ZSDevGridColor("Grid Color", Color) = (1,1,1,1)
        [NoScaleOffset] _ZSDevOverlayMap("Overlay Texture", 2D) = "black" {}
        [HDR] _ZSDevOverlayColor("Overlay Color", Color) = (0,0,0,0)
        _ZSDevST("Dev Tiling (XY) Offset (ZW)", Vector) = (1,1,0.5,0.5)

        // Metallic map: PBR Standard (R) and Deprecated URP (RGB metallic, A smoothness)
        _Metallic("Metallic", Range(0.0, 1.0)) = 0.0
        _MetallicGlossMap("Metallic Map", 2D) = "white" {}

        // PBR Standard
        _ZSRoughnessValue("Roughness", Range(0.0, 1.0)) = 0.5
        [NoScaleOffset] _ZSRoughnessMap("Roughness Map", 2D) = "white" {}

        // Packed Mask
        [NoScaleOffset] _ZSMaskMap("Mask Map (R:Metal G:AO B:Height A:Rough)", 2D) = "white" {}

        // Packed Mask only: multiplier of mask A
        _ZSRoughnessScale("Roughness Multiplier", Range(0.0, 1.0)) = 1.0

        // Deprecated URP only
        _Smoothness("Smoothness", Range(0.0, 1.0)) = 0.5
        _SmoothnessTextureChannel("Smoothness texture channel", Float) = 0

        // Part of URP's UnityPerMaterial layout, not used (metallic workflow only)
        [HideInInspector] _SpecColor("Specular", Color) = (0.2, 0.2, 0.2)

        [ToggleOff] _SpecularHighlights("Specular Highlights", Float) = 1.0
        [ToggleOff] _EnvironmentReflections("Environment Reflections", Float) = 1.0
        [ToggleOff] _ScreenSpaceReflections("Screen Space Reflections", Float) = 1.0
        [ToggleUI] _ScreenSpaceReflectionsContributeTransparent("Screen Space Reflections Contribute Transparent", Float) = 1.0

        _BumpScale("Scale", Float) = 1.0
        _BumpMap("Normal Map", 2D) = "bump" {}

        // ZigdarkS: now this is relief depth IN METERS (POM), not UV amplitude as in standard URP
        _Parallax("Height Scale (m)", Range(0.0, 1.0)) = 0.02
        _ParallaxMap("Height Map", 2D) = "black" {}

        // ---- ZigdarkS lighting (ForwardLit), keywords are set by the GUI ----
        [Enum(Burley, 0, Lambert, 1)] _ZSDiffuseModel("ZS Diffuse", Float) = 0
        [Enum(GGXSmith, 0, URP, 1)] _ZSSpecularModel("ZS Specular", Float) = 0
        [Enum(MultiScatter, 0, None, 1)] _ZSEnergyModel("ZS Energy Compensation", Float) = 0
        [Enum(SplitSum, 0, URP, 1)] _ZSEnvBrdfModel("ZS Environment BRDF", Float) = 0
        [Enum(Lagarde, 0, URPAO, 1)] _ZSSpecOcclusionModel("ZS Specular Occlusion", Float) = 0
        [Enum(Fade, 0, None, 1)] _ZSHorizonModel("ZS Horizon Occlusion", Float) = 0
        [Enum(Clip, 0, None, 1)] _ZSDiffuseHorizonModel("ZS Diffuse Horizon Occlusion", Float) = 0
        [Enum(MultiBounce, 0, URPLinear, 1)] _ZSDiffuseAOModel("ZS Diffuse AO", Float) = 0
        [Enum(Dominant, 0, Mirror, 1)] _ZSReflectionDirModel("ZS Reflection Direction", Float) = 0
        // Fade: direct light is faded by the geometric normal, so normal map relief is not lit on the far side
        [Enum(Fade, 0, None, 1)] _ZSTerminatorModel("ZS Geometric Terminator", Float) = 0
        // 2 adds specular AA from normal map variance (Toksvig / vMF)
        [Enum(Off, 0, Geometric, 1, GeometricAndNormalMap, 2)] _ZSSpecularAA("ZS Specular AA", Float) = 2
        // Replaced by the options above, kept only to upgrade old materials
        [HideInInspector] _ZSEnhancedLighting("ZS Enhanced Lighting (legacy)", Float) = 1
        [HideInInspector] _ZSNormalToksvig("ZS Normal Map Specular AA (legacy)", Float) = 1
        [HideInInspector] _ZSLightingVersion("ZS Lighting Version", Float) = 0
        _ZSToksvigStrength("  Strength", Range(0, 2)) = 1.0

        // ---- ZigdarkS POM: height source ----
        [KeywordEnum(R, G, B, A)] _ZSPomHeightChannel("POM Height Channel", Float) = 1
        _ZSPomHeightBias("POM Height Bias", Range(-1.0, 1.0)) = 0.0

        // ---- ZigdarkS POM: marching ----
        _ZSPomMinSteps("POM Min Steps", Range(2, 64)) = 2
        _ZSPomMaxSteps("POM Max Steps", Range(4, 256)) = 64
        _ZSPomRefineSteps("POM Refine Steps", Range(0, 8)) = 8
        _ZSPomPixelsPerStep("POM Pixels per Step", Range(0.25, 16)) = 0.25

        // ---- ZigdarkS POM: fade / culling ----
        _ZSPomFadeStartPx("POM Fade Start (px)", Range(0, 40)) = 0.0
        _ZSPomFadeEndPx("POM Fade End (px)", Range(0, 80)) = 0.0
        _ZSPomMaxDistance("POM Max Distance (m, 0=off)", Range(0, 500)) = 0.0

        // ---- ZigdarkS POM: depth write ----
        [Toggle(_ZS_POM_DEPTH_WRITE)] _ZSPomDepthWrite("POM Write Depth", Float) = 0

        // ---- ZigdarkS: self shadow (only Forward / Forward+, main light) ----
        [Toggle(_ZS_POM_SELF_SHADOW)] _ZSPomSelfShadow("POM Self Shadow", Float) = 0
        _ZSPomShadowStrength("POM Shadow Strength", Range(0, 1)) = 1.0
        _ZSPomShadowSteps("POM Shadow Steps", Range(2, 32)) = 12
        _ZSPomShadowHardness("POM Shadow Hardness", Range(0.5, 32)) = 12.0
        [Toggle(_ZS_NORMAL_SELF_SHADOW)] _ZSNormalSelfShadow("Normal Map Self Shadow", Float) = 0
        _ZSNormalShadowStrength("  Strength", Range(0, 1)) = 1.0
        _ZSNormalShadowSharpness("  Sharpness", Range(0, 32)) = 3.0
        _ZSNormalShadowBias("  Bias (shadow threshold)", Range(-1, 1)) = 0.0
        _ZSNormalShadowLength("  Length (m)", Range(0.001, 0.5)) = 0.03
        _ZSNormalShadowSteps("  Steps", Range(2, 32)) = 8

        // ZigdarkS AO: ambient occlusion from height map (HBAO-lite around POM hit)
        [Toggle(_ZS_POM_AMBIENT_OCCLUSION)] _ZSPomAmbientOcclusion("POM Ambient Occlusion", Float) = 0
        _ZSPomAOStrength("  Strength", Range(0, 1)) = 1.0
        _ZSPomAORange("  Range (x Height Scale)", Range(0, 8)) = 2.0
        _ZSPomAOSteps("  Steps per Direction", Range(1, 8)) = 3

        // ---- ZigdarkS layers (only Forward / Forward+) ----
        [Toggle(_ZS_CLEARCOAT)] _ZSClearCoat("Clear Coat", Float) = 0
        _ZSClearCoatMask("  Mask", Range(0, 1)) = 1.0
        _ZSClearCoatRoughness("  Roughness", Range(0, 1)) = 0.1
        [NoScaleOffset] _ZSClearCoatMap("Clear Coat Map (R:Mask G:Roughness)", 2D) = "white" {}
        _ZSClearCoatIOR("  IOR", Range(1.1, 2.5)) = 1.5
        _ZSClearCoatNormalInfluence("  Normal Map Influence", Range(0, 1)) = 1.0
        [Normal][NoScaleOffset] _ZSClearCoatNormalMap("Clear Coat Normal Map", 2D) = "bump" {}
        _ZSClearCoatNormalScale("  Normal Scale", Range(0, 2)) = 1.0
        [Toggle(_ZS_SHEEN)] _ZSSheen("Sheen", Float) = 0
        _ZSSheenColor("  Color", Color) = (0.5, 0.5, 0.5, 1)
        _ZSSheenRoughness("  Roughness", Range(0, 1)) = 0.5
        [NoScaleOffset] _ZSSheenMap("Sheen Map (RGB:Color A:Roughness)", 2D) = "white" {}

        _OcclusionStrength("Strength", Range(0.0, 1.0)) = 1.0
        _OcclusionMap("Occlusion", 2D) = "white" {}

        [HDR] _EmissionColor("Color", Color) = (0,0,0)
        _EmissionMap("Emission", 2D) = "white" {}

        _DetailMask("Detail Mask", 2D) = "white" {}
        _DetailAlbedoMapScale("Scale", Range(0.0, 2.0)) = 1.0
        _DetailAlbedoMap("Detail Albedo x2", 2D) = "linearGrey" {}
        _DetailNormalMapScale("Scale", Range(0.0, 2.0)) = 1.0
        [Normal] _DetailNormalMap("Normal Map", 2D) = "bump" {}

        // SRP batching compatibility for Clear Coat (Not used in Lit)
        [HideInInspector] _ClearCoatMask("_ClearCoatMask", Float) = 0.0
        [HideInInspector] _ClearCoatSmoothness("_ClearCoatSmoothness", Float) = 0.0

        // Blending state
        _Surface("__surface", Float) = 0.0
        _Blend("__blend", Float) = 0.0
        _ReceiveFog("__receiveFog", Float) = 1.0
        _Cull("__cull", Float) = 2.0
        [ToggleUI] _AlphaClip("__clip", Float) = 0.0
        [HideInInspector] _SrcBlend("__src", Float) = 1.0
        [HideInInspector] _DstBlend("__dst", Float) = 0.0
        [HideInInspector] _SrcBlendAlpha("__srcA", Float) = 1.0
        [HideInInspector] _DstBlendAlpha("__dstA", Float) = 0.0
        [HideInInspector] _ZWrite("__zw", Float) = 1.0
        [HideInInspector] _BlendModePreserveSpecular("_BlendModePreserveSpecular", Float) = 1.0
        [HideInInspector] _AlphaToMask("__alphaToMask", Float) = 0.0
        [HideInInspector] _AddPrecomputedVelocity("_AddPrecomputedVelocity", Float) = 0.0
        [HideInInspector] _XRMotionVectorsPass("_XRMotionVectorsPass", Float) = 1.0

        [ToggleUI] _ReceiveShadows("Receive Shadows", Float) = 1.0
        // Editmode props
        _QueueOffset("Queue offset", Float) = 0.0

        // ObsoleteProperties
        // Old two-mode toggle, read once to migrate materials to _ZSMaskMode
        [HideInInspector] _ZSPackedMask("Packed Mask Mode", Float) = 0
        [HideInInspector] _ZSMaskModeVersion("Mask Mode Version", Float) = 0
        [HideInInspector] _MainTex("BaseMap", 2D) = "white" {}
        [HideInInspector] _Color("Base Color", Color) = (1, 1, 1, 1)
        [HideInInspector] _GlossMapScale("Smoothness", Float) = 0.0
        [HideInInspector] _Glossiness("Smoothness", Float) = 0.0
        [HideInInspector] _GlossyReflections("EnvironmentReflections", Float) = 0.0

        [HideInInspector][NoScaleOffset]unity_Lightmaps("unity_Lightmaps", 2DArray) = "" {}
        [HideInInspector][NoScaleOffset]unity_LightmapsInd("unity_LightmapsInd", 2DArray) = "" {}
        [HideInInspector][NoScaleOffset]unity_ShadowMasks("unity_ShadowMasks", 2DArray) = "" {}
    }

    SubShader
    {
        Tags
        {
            "RenderType" = "Opaque"
            "RenderPipeline" = "UniversalPipeline"
            "UniversalMaterialType" = "Lit"
            "IgnoreProjector" = "True"
        }
        LOD 300

        //  Forward pass. Shades all light in a single pass. GI + emission + Fog
        Pass
        {
            Name "ForwardLit"
            Tags
            {
                "LightMode" = "UniversalForward"
            }

            // Render State Commands
            Blend[_SrcBlend][_DstBlend], [_SrcBlendAlpha][_DstBlendAlpha]
            ZWrite[_ZWrite]
            Cull[_Cull]
            AlphaToMask[_AlphaToMask]

            HLSLPROGRAM
            // ZigdarkS POM: SV_Depth + derivatives require 3.5
            #pragma target 3.5

            // Shader Stages
            #pragma vertex LitPassVertex
            #pragma fragment LitPassFragmentPOM

            // Material Keywords
            #pragma shader_feature_local _NORMALMAP
            #pragma shader_feature_local _PARALLAXMAP
            #pragma shader_feature_local _RECEIVE_SHADOWS_OFF
            #pragma shader_feature_local _ _DETAIL_MULX2 _DETAIL_SCALED
            #pragma shader_feature_local_fragment _SURFACE_TYPE_TRANSPARENT
            #pragma shader_feature_local_fragment _ALPHATEST_ON
            #pragma shader_feature_local_fragment _ _ALPHAPREMULTIPLY_ON _ALPHAMODULATE_ON
            #pragma shader_feature_local_fragment _EMISSION
            #pragma shader_feature_local_fragment _METALLICSPECGLOSSMAP
            #pragma shader_feature_local_fragment _SMOOTHNESS_TEXTURE_ALBEDO_CHANNEL_A
            #pragma shader_feature_local_fragment _OCCLUSIONMAP
            #pragma shader_feature_local_fragment _SPECULARHIGHLIGHTS_OFF
            #pragma shader_feature_local_fragment _ENVIRONMENTREFLECTIONS_OFF
            #pragma shader_feature_local_fragment _SCREENSPACEREFLECTIONS_OFF
            // ZigdarkS POM
            #pragma shader_feature_local_fragment _ZS_POM_DEPTH_WRITE
            #pragma shader_feature_local_fragment _ZSPOMHEIGHTCHANNEL_R _ZSPOMHEIGHTCHANNEL_G _ZSPOMHEIGHTCHANNEL_B _ZSPOMHEIGHTCHANNEL_A
            #pragma shader_feature_local_fragment _ZS_POM_SELF_SHADOW
            #pragma shader_feature_local_fragment _ZS_NORMAL_SELF_SHADOW
            #pragma shader_feature_local_fragment _ZS_POM_AMBIENT_OCCLUSION   // ZigdarkS AO
            #pragma shader_feature_local_fragment _ZS_DIFFUSE_LAMBERT
            #pragma shader_feature_local_fragment _ZS_SPECULAR_URP
            #pragma shader_feature_local_fragment _ZS_ENERGY_COMP_OFF
            #pragma shader_feature_local_fragment _ZS_ENV_BRDF_URP
            #pragma shader_feature_local_fragment _ZS_SPEC_OCCLUSION_URP
            #pragma shader_feature_local_fragment _ZS_HORIZON_OFF
            #pragma shader_feature_local_fragment _ZS_DIFFUSE_HORIZON_OFF
            #pragma shader_feature_local_fragment _ZS_DIFFUSE_AO_URP
            #pragma shader_feature_local_fragment _ZS_REFLECTION_MIRROR
            #pragma shader_feature_local_fragment _ZS_TERMINATOR_OFF
            #pragma shader_feature_local_fragment _ZS_SPECULAR_AA_OFF
            #pragma shader_feature_local_fragment _ZS_NORMAL_TOKSVIG
            // ZigdarkS layers
            #pragma shader_feature_local_fragment _ZS_CLEARCOAT
            #pragma shader_feature_local _ZS_COAT_NORMALMAP   // also vertex: needs tangents
            #pragma shader_feature_local_fragment _ZS_SHEEN
            #pragma multi_compile_fragment _ _CONTACT_SHADOWS_ON

            // Universal Pipeline keywords
#if defined(UNITY_PLATFORM_META_QUEST)
            #pragma multi_compile _ META_QUEST_LIGHTUNROLL
#endif
            #pragma multi_compile _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
            // URP 17.7: without this key the shader ignores global Normal Bias in Shadow Receiver mode.
            #pragma multi_compile _ _SHADOW_RECEIVER_NORMAL_BIAS
            #pragma multi_compile _ _ADDITIONAL_LIGHTS_VERTEX
            #pragma multi_compile_fragment _ _ADDITIONAL_LIGHTS
            #pragma multi_compile _ EVALUATE_SH_MIXED EVALUATE_SH_VERTEX
            #pragma multi_compile_fragment _ _ADDITIONAL_LIGHT_SHADOWS
            #pragma multi_compile_fragment _ _REFLECTION_PROBE_BLENDING
            #pragma multi_compile_fragment _ _REFLECTION_PROBE_BOX_PROJECTION
            #pragma multi_compile_fragment _ _REFLECTION_PROBE_ATLAS
            #pragma multi_compile_fragment _ _SCREEN_SPACE_REFLECTION
            #pragma multi_compile_fragment _ _SHADOWS_SOFT _SHADOWS_SOFT_LOW _SHADOWS_SOFT_MEDIUM _SHADOWS_SOFT_HIGH
            // URP 17.7: without this key PCSS is not enabled (PCF kernel = 1 texel -> "squares" on spheres).
            #pragma multi_compile_fragment _ _SHADOWS_PCSS
            #pragma multi_compile_fragment _ _SCREEN_SPACE_OCCLUSION
            #pragma multi_compile_fragment _ _SCREEN_SPACE_IRRADIANCE
            #pragma multi_compile_fragment _ _DBUFFER_MRT1 _DBUFFER_MRT2 _DBUFFER_MRT3
            #pragma multi_compile_fragment _ _LIGHT_COOKIES
            #pragma multi_compile_fragment _ _VOLUMETRIC_FOG
            #pragma multi_compile_fragment _FOG_ANALYTIC _FOG_VOLUMETRIC
            #pragma shader_feature_local_fragment _TRANSPARENT_RECEIVE_FOG
            #pragma multi_compile _ _LIGHT_LAYERS
            #pragma multi_compile_fragment _ _CLUSTER_LIGHT_LOOP
            #pragma multi_compile _ _EXPOSURE
#if defined(UNITY_PLATFORM_META_QUEST)
            #pragma multi_compile _ META_QUEST_ORTHO_PROJ
            #pragma multi_compile _ META_QUEST_NO_SPOTLIGHTS_LIGHT_LOOP
#endif
            #include_with_pragmas "Packages/com.unity.render-pipelines.core/ShaderLibrary/FoveatedRenderingKeywords.hlsl"
            #include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/RenderingLayers.hlsl"


            // Unity defined keywords
            #pragma multi_compile _ LIGHTMAP_SHADOW_MIXING
            #pragma multi_compile _ SHADOWS_SHADOWMASK
            #pragma multi_compile _ DIRLIGHTMAP_COMBINED
            #pragma multi_compile _ LIGHTMAP_ON
            #pragma multi_compile _ DYNAMICLIGHTMAP_ON
            #pragma multi_compile_fragment _ LIGHTMAP_BICUBIC_SAMPLING
            #pragma multi_compile_fragment _ REFLECTION_PROBE_ROTATION
            #pragma multi_compile _ USE_LEGACY_LIGHTMAPS
            #pragma multi_compile _ LOD_FADE_CROSSFADE
            #pragma multi_compile_fragment _ DEBUG_DISPLAY
            #include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Fog.hlsl"
            #include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/ProbeVolumeVariants.hlsl"

            // GPU Instancing
            #pragma multi_compile_instancing
            #pragma instancing_options renderinglayer
            #include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DOTS.hlsl"

            #pragma shader_feature_local_fragment _ _ZS_PBR_MASK _ZS_PACKED_MASK
            #pragma shader_feature_local_fragment _ZS_ROUGHNESSMAP
            #pragma shader_feature_local_fragment _ZS_DEV
            #pragma shader_feature_local _ZS_TRIPLANAR
            #pragma shader_feature_local _ZS_BIPLANAR
            #define ZS_OVERRIDE_SURFACE         // mask modes (see ZigdarkS.Mask.hlsl)
            #include "Material/ZigdarkS.MaterialProps.hlsl"   // BEFORE LitInput: puts _ZSPom* in UnityPerMaterial
            #include "Packages/com.unity.render-pipelines.universal/Shaders/LitInput.hlsl"
            #define ZS_HOOK_MAIN_LIGHT_SHADOW   // self-shadowing of main light (ForwardLit only)
            #include "Material/ZigdarkS.Parallax.hlsl"
            #include "Lighting/ZigdarkS.SelfShadow.hlsl"
            #include "Lighting/ZigdarkS.Lighting.hlsl"
            #define UniversalFragmentPBR ZS_UniversalFragmentPBR

            // URP interpolates tangents only for its own normal maps
            #if defined(_ZS_COAT_NORMALMAP)
                #define REQUIRES_WORLD_SPACE_TANGENT_INTERPOLATOR 1
            #endif

            #define LitPassFragment LitPassFragment_URP
            #include "Packages/com.unity.render-pipelines.universal/Shaders/LitForwardPass.hlsl"
            #undef LitPassFragment
            #undef UniversalFragmentPBR

            #if defined(_CONTACT_SHADOWS_ON)
            TEXTURE2D_X(_ContactShadowTexture);
            #endif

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
            #if defined(_CONTACT_SHADOWS_ON) && !defined(_RECEIVE_SHADOWS_OFF)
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
            ENDHLSL
        }

        Pass
        {
            Name "ShadowCaster"
            Tags
            {
                "LightMode" = "ShadowCaster"
            }

            // Render State Commands
            ZWrite On
            ZTest LEqual
            ColorMask 0
            Cull[_Cull]

            HLSLPROGRAM
            // Planar mapping needs more than SM2.0 instruction slots
            #pragma target 3.5

            // Shader Stages
            #pragma vertex ZSShadowPassVertex
            #pragma fragment ZSShadowPassFragment

            // Material Keywords
            #pragma shader_feature_local _ALPHATEST_ON
            #pragma shader_feature_local_fragment _SMOOTHNESS_TEXTURE_ALBEDO_CHANNEL_A
            #pragma shader_feature_local _ZS_TRIPLANAR
            #pragma shader_feature_local _ZS_BIPLANAR

            // GPU Instancing
            #pragma multi_compile_instancing
            #include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DOTS.hlsl"

            // Unity defined keywords
            #pragma multi_compile _ LOD_FADE_CROSSFADE

            // This is used during shadow map generation to differentiate between directional and punctual light shadows, as they use different formulas to apply Normal Bias
            #pragma multi_compile_vertex _ _CASTING_PUNCTUAL_LIGHT_SHADOW

            // Includes
            #include "Material/ZigdarkS.MaterialProps.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/Shaders/LitInput.hlsl"
            #include "Material/ZigdarkS.SurfaceMaps.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/Shaders/ShadowCasterPass.hlsl"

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
            ENDHLSL
        }

        Pass
        {
            Name "GBuffer"
            Tags
            {
                "LightMode" = "UniversalGBuffer"
            }

            // Render State Commands
            ZWrite[_ZWrite]
            ZTest LEqual
            Cull[_Cull]

            HLSLPROGRAM
            #pragma target 4.5

            // Deferred Rendering Path does not support the OpenGL-based graphics API:
            // Desktop OpenGL, OpenGL ES 3.0, WebGL 2.0.
            #pragma exclude_renderers gles3 glcore

            // Shader Stages
            #pragma vertex LitGBufferPassVertex
            #pragma fragment LitGBufferPassFragmentPOM

            // Material Keywords
            #pragma shader_feature_local _NORMALMAP
            #pragma shader_feature_local_fragment _ALPHATEST_ON
            #pragma shader_feature_local_fragment _EMISSION
            #pragma shader_feature_local_fragment _METALLICSPECGLOSSMAP
            #pragma shader_feature_local_fragment _SMOOTHNESS_TEXTURE_ALBEDO_CHANNEL_A
            #pragma shader_feature_local_fragment _OCCLUSIONMAP
            #pragma shader_feature_local _PARALLAXMAP
            #pragma shader_feature_local _ _DETAIL_MULX2 _DETAIL_SCALED

            #pragma shader_feature_local_fragment _SPECULARHIGHLIGHTS_OFF
            #pragma shader_feature_local_fragment _ENVIRONMENTREFLECTIONS_OFF
            #pragma shader_feature_local_fragment _SCREENSPACEREFLECTIONS_OFF
            #pragma shader_feature_local _RECEIVE_SHADOWS_OFF
            // ZigdarkS POM
            #pragma shader_feature_local_fragment _ZS_POM_DEPTH_WRITE
            #pragma shader_feature_local_fragment _ZSPOMHEIGHTCHANNEL_R _ZSPOMHEIGHTCHANNEL_G _ZSPOMHEIGHTCHANNEL_B _ZSPOMHEIGHTCHANNEL_A
            #pragma shader_feature_local_fragment _ZS_POM_AMBIENT_OCCLUSION   // ZigdarkS AO
            #pragma shader_feature_local _ZS_TRIPLANAR
            #pragma shader_feature_local _ZS_BIPLANAR

            // Universal Pipeline keywords
            #pragma multi_compile _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
            // URP 17.7: as in Lit.shader (GBuffer) — take global Normal Bias into account.
            #pragma multi_compile _ _SHADOW_RECEIVER_NORMAL_BIAS
            #pragma multi_compile_fragment _ _REFLECTION_PROBE_BLENDING
            #pragma multi_compile_fragment _ _REFLECTION_PROBE_BOX_PROJECTION
            #pragma multi_compile_fragment _ _SCREEN_SPACE_REFLECTION
            #pragma multi_compile_fragment _ _SHADOWS_SOFT _SHADOWS_SOFT_LOW _SHADOWS_SOFT_MEDIUM _SHADOWS_SOFT_HIGH
            #pragma multi_compile_fragment _ _DBUFFER_MRT1 _DBUFFER_MRT2 _DBUFFER_MRT3
            #pragma multi_compile_fragment _ _RENDER_PASS_ENABLED
            #pragma multi_compile_fragment _ _CLUSTER_LIGHT_LOOP
            #pragma multi_compile _ EVALUATE_SH_MIXED EVALUATE_SH_VERTEX
            #pragma multi_compile _ _EXPOSURE
            #include_with_pragmas "Packages/com.unity.render-pipelines.core/ShaderLibrary/FoveatedRenderingKeywords.hlsl"
            #include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/RenderingLayers.hlsl"

            // Unity defined keywords
            #pragma multi_compile _ LIGHTMAP_SHADOW_MIXING
            #pragma multi_compile _ SHADOWS_SHADOWMASK
            #pragma multi_compile _ DIRLIGHTMAP_COMBINED
            #pragma multi_compile _ LIGHTMAP_ON
            #pragma multi_compile_fragment _ LIGHTMAP_BICUBIC_SAMPLING
            #pragma multi_compile_fragment _ REFLECTION_PROBE_ROTATION
            #pragma multi_compile _ DYNAMICLIGHTMAP_ON
            #pragma multi_compile _ USE_LEGACY_LIGHTMAPS
            #pragma multi_compile _ LOD_FADE_CROSSFADE
            #pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT
            #pragma multi_compile_fragment _ _SCREEN_SPACE_IRRADIANCE
            #include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/ProbeVolumeVariants.hlsl"

            // GPU Instancing
            #pragma multi_compile_instancing
            #pragma instancing_options renderinglayer
            #include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DOTS.hlsl"

            // Includes
            #pragma shader_feature_local_fragment _ _ZS_PBR_MASK _ZS_PACKED_MASK
            #pragma shader_feature_local_fragment _ZS_ROUGHNESSMAP
            #pragma shader_feature_local_fragment _ZS_DEV
            #define ZS_OVERRIDE_SURFACE
            #include "Material/ZigdarkS.MaterialProps.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/Shaders/LitInput.hlsl"
            #include "Material/ZigdarkS.Parallax.hlsl"

            #define LitGBufferPassFragment LitGBufferPassFragment_URP
            #include "Packages/com.unity.render-pipelines.universal/Shaders/LitGBufferPass.hlsl"
            #undef LitGBufferPassFragment
            #include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/GBufferOutputFormat.hlsl"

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
            ENDHLSL
        }

        Pass
        {
            Name "DepthOnly"
            Tags
            {
                "LightMode" = "DepthOnly"
            }

            // Render State Commands
            ZWrite On
            ColorMask R
            Cull[_Cull]

            HLSLPROGRAM
            #pragma target 3.5

            // Shader Stages
            #pragma vertex ZSDepthOnlyVertex
            #pragma fragment ZSDepthOnlyFragment

            // Material Keywords
            #pragma shader_feature_local _ALPHATEST_ON
            #pragma shader_feature_local _PARALLAXMAP
            #pragma shader_feature_local_fragment _SMOOTHNESS_TEXTURE_ALBEDO_CHANNEL_A
            // ZigdarkS POM
            #pragma shader_feature_local_fragment _ZS_POM_DEPTH_WRITE
            #pragma shader_feature_local_fragment _ZSPOMHEIGHTCHANNEL_R _ZSPOMHEIGHTCHANNEL_G _ZSPOMHEIGHTCHANNEL_B _ZSPOMHEIGHTCHANNEL_A
            #pragma shader_feature_local _ZS_TRIPLANAR
            #pragma shader_feature_local _ZS_BIPLANAR

            // Unity defined keywords
            #pragma multi_compile _ LOD_FADE_CROSSFADE

            // GPU Instancing
            #pragma multi_compile_instancing
            #include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DOTS.hlsl"

            // Includes
            #pragma shader_feature_local_fragment _ZS_PACKED_MASK
            #include "Material/ZigdarkS.MaterialProps.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/Shaders/LitInput.hlsl"
            #include "Material/ZigdarkS.Parallax.hlsl"

            #if defined(LOD_FADE_CROSSFADE)
                #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/LODCrossFade.hlsl"
            #endif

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
            ENDHLSL
        }

        // This pass is used when drawing to a _CameraNormalsTexture texture
        Pass
        {
            Name "DepthNormals"
            Tags
            {
                "LightMode" = "DepthNormals"
            }

            // Render State Commands
            ZWrite On
            Cull[_Cull]

            HLSLPROGRAM
            #pragma target 3.5

            // Shader Stages
            #pragma vertex DepthNormalsVertex
            #pragma fragment DepthNormalsFragmentPOM

            // Material Keywords
            #pragma shader_feature_local _NORMALMAP
            #pragma shader_feature_local _PARALLAXMAP
            #pragma shader_feature_local _ _DETAIL_MULX2 _DETAIL_SCALED
            #pragma shader_feature_local _ALPHATEST_ON
            #pragma shader_feature_local_fragment _SMOOTHNESS_TEXTURE_ALBEDO_CHANNEL_A
            #pragma shader_feature_local_fragment _METALLICSPECGLOSSMAP
            #pragma shader_feature_local_fragment _SCREENSPACEREFLECTIONS_OFF
            // ZigdarkS POM
            #pragma shader_feature_local_fragment _ZS_POM_DEPTH_WRITE
            #pragma shader_feature_local_fragment _ZSPOMHEIGHTCHANNEL_R _ZSPOMHEIGHTCHANNEL_G _ZSPOMHEIGHTCHANNEL_B _ZSPOMHEIGHTCHANNEL_A
            #pragma shader_feature_local _ZS_TRIPLANAR
            #pragma shader_feature_local _ZS_BIPLANAR

            // Universal Pipeline keywords
            #include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/RenderingLayers.hlsl"
            #pragma multi_compile _ _WRITE_SMOOTHNESS
            #pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT

            // Unity defined keywords
            #pragma multi_compile _ LOD_FADE_CROSSFADE

            // GPU Instancing
            #pragma multi_compile_instancing
            #include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DOTS.hlsl"

            // Includes
            #pragma shader_feature_local_fragment _ _ZS_PBR_MASK _ZS_PACKED_MASK
            #pragma shader_feature_local_fragment _ZS_ROUGHNESSMAP
            #define ZS_OVERRIDE_SURFACE
            #include "Material/ZigdarkS.MaterialProps.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/Shaders/LitInput.hlsl"
            #include "Material/ZigdarkS.Parallax.hlsl"

            #define DepthNormalsFragment ZS_DepthNormalsFragment_URP
            #include "Packages/com.unity.render-pipelines.universal/Shaders/LitDepthNormalsPass.hlsl"
            #undef DepthNormalsFragment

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
            ENDHLSL
        }

        // This pass it not used during regular rendering, only for lightmap baking.
        Pass
        {
            Name "Meta"
            Tags
            {
                "LightMode" = "Meta"
            }

            // Render State Commands
            Cull Off

            HLSLPROGRAM
            // Planar mapping needs more than SM2.0 instruction slots
            #pragma target 3.5

            // Shader Stages
            #pragma vertex ZSMetaVertex
            #pragma fragment ZSMetaFragment

            // Material Keywords
            #pragma shader_feature_local_fragment _METALLICSPECGLOSSMAP
            #pragma shader_feature_local_fragment _ALPHATEST_ON
            #pragma shader_feature_local_fragment _ _SMOOTHNESS_TEXTURE_ALBEDO_CHANNEL_A
            #pragma shader_feature_local _ _DETAIL_MULX2 _DETAIL_SCALED
            #pragma shader_feature_local _ZS_TRIPLANAR
            #pragma shader_feature_local _ZS_BIPLANAR
            #pragma shader_feature EDITOR_VISUALIZATION

            // Required for SampleEmission to sample the emission; GI extraction gates emission
            // by the material's GI flags instead of the keyword.
            #define _EMISSION 1

            // Includes
            #pragma shader_feature_local_fragment _ _ZS_PBR_MASK _ZS_PACKED_MASK
            #pragma shader_feature_local_fragment _ZS_ROUGHNESSMAP
            #pragma shader_feature_local_fragment _ZS_DEV
            #define ZS_OVERRIDE_SURFACE
            #include "Material/ZigdarkS.MaterialProps.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/Shaders/LitInput.hlsl"
            #include "Material/ZigdarkS.SurfaceMaps.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/Shaders/LitMetaPass.hlsl"

            // Own vertex stage: planar mapping needs the world position, URP's meta varyings have none.
            struct ZSMetaAttributes
            {
                float4 positionOS : POSITION;
                float3 normalOS   : NORMAL;
                float2 uv0        : TEXCOORD0;
                float2 uv1        : TEXCOORD1;
                float2 uv2        : TEXCOORD2;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            struct ZSMetaVaryings
            {
                float4 positionCS : SV_POSITION;
                float2 uv         : TEXCOORD0;
                float3 positionWS : TEXCOORD1;
                float3 normalWS   : TEXCOORD2;
                #ifdef EDITOR_VISUALIZATION
                    float2 VizUV      : TEXCOORD3;
                    float4 LightCoord : TEXCOORD4;
                #endif
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            ZSMetaVaryings ZSMetaVertex(ZSMetaAttributes input)
            {
                ZSMetaVaryings output = (ZSMetaVaryings)0;
                UNITY_SETUP_INSTANCE_ID(input);
                UNITY_TRANSFER_INSTANCE_ID(input, output);

                output.positionCS = UnityMetaVertexPosition(input.positionOS.xyz, input.uv1, input.uv2);
                output.uv         = TRANSFORM_TEX(input.uv0, _BaseMap);
                output.positionWS = TransformObjectToWorld(input.positionOS.xyz);
                output.normalWS   = TransformObjectToWorldNormal(input.normalOS);
                #ifdef EDITOR_VISUALIZATION
                    UnityEditorVizData(input.positionOS.xyz, input.uv0, input.uv1, input.uv2,
                        output.VizUV, output.LightCoord);
                #endif
                return output;
            }

            half4 ZSMetaFragment(ZSMetaVaryings input) : SV_Target
            {
                UNITY_SETUP_INSTANCE_ID(input);

                ZS_PrepareTriplanar(input.positionWS, input.normalWS, float4(0.0, 0.0, 0.0, 1.0));

                SurfaceData surfaceData;
                InitializeStandardLitSurfaceData(input.uv, surfaceData);

                BRDFData brdfData = InitializeBRDFData(surfaceData, IsSpecularSetup(), UseAlphaPremultiply());

                MetaInput metaInput;
                metaInput.Albedo    = brdfData.diffuse + brdfData.specular * brdfData.roughness * 0.5;
                metaInput.Emission  = surfaceData.emission;
                #ifdef EDITOR_VISUALIZATION
                    metaInput.VizUV     = input.VizUV;
                    metaInput.LightCoord = input.LightCoord;
                #endif
                return UnityMetaFragment(metaInput);
            }

            ENDHLSL
        }

        Pass
        {
            Name "Universal2D"
            Tags
            {
                "LightMode" = "Universal2D"
            }

            // Render State Commands
            Blend[_SrcBlend][_DstBlend]
            ZWrite[_ZWrite]
            Cull[_Cull]

            HLSLPROGRAM
            #pragma target 2.0

            // Shader Stages
            #pragma vertex vert
            #pragma fragment frag

            // Material Keywords
            #pragma shader_feature_local_fragment _ALPHATEST_ON
            #pragma shader_feature_local_fragment _ _ALPHAPREMULTIPLY_ON

            #include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DOTS.hlsl"

            // Includes
            #include "Material/ZigdarkS.MaterialProps.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/Shaders/LitInput.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/Shaders/Utils/Universal2D.hlsl"
            ENDHLSL
        }

        Pass
        {
            Name "MotionVectors"
            Tags { "LightMode" = "MotionVectors" }
            ColorMask RG

            HLSLPROGRAM
            #pragma target 3.5

            // Shader Stages
            #pragma vertex ZSMotionVertex
            #pragma fragment ZSMotionFragment

            #pragma shader_feature_local _ALPHATEST_ON
            #pragma shader_feature_local _ZS_TRIPLANAR
            #pragma shader_feature_local _ZS_BIPLANAR
            #pragma multi_compile _ LOD_FADE_CROSSFADE
            #pragma shader_feature_local_vertex _ADD_PRECOMPUTED_VELOCITY

            #pragma multi_compile_instancing
            #include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DOTS.hlsl"
            #include_with_pragmas "Packages/com.unity.render-pipelines.core/ShaderLibrary/FoveatedRenderingKeywords.hlsl"

            // Includes
            #include "Material/ZigdarkS.MaterialProps.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/Shaders/LitInput.hlsl"
            #include "Material/ZigdarkS.SurfaceMaps.hlsl"
            #include "ZigdarkS.MotionVectors.hlsl"
            ENDHLSL
        }

        Pass
        {
            Name "XRMotionVectors"
            Tags { "LightMode" = "XRMotionVectors" }
            ColorMask RGBA

            // Stencil write for obj motion pixels
            Stencil
            {
                WriteMask 1
                Ref 1
                Comp Always
                Pass Replace
            }

            HLSLPROGRAM
            #pragma target 3.5

            // Shader Stages
            #pragma vertex ZSMotionVertex
            #pragma fragment ZSMotionFragment

            #pragma shader_feature_local _ALPHATEST_ON
            #pragma shader_feature_local _ZS_TRIPLANAR
            #pragma shader_feature_local _ZS_BIPLANAR
            #pragma multi_compile _ LOD_FADE_CROSSFADE
            #pragma multi_compile _ APPLICATION_SPACE_WARP_MOTION_TRANSPARENT
            #pragma shader_feature_local_vertex _ADD_PRECOMPUTED_VELOCITY
            #define APPLICATION_SPACE_WARP_MOTION 1

            #pragma multi_compile_instancing
            #include_with_pragmas "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DOTS.hlsl"
            #include_with_pragmas "Packages/com.unity.render-pipelines.core/ShaderLibrary/FoveatedRenderingKeywords.hlsl"

            // Includes
            #include "Material/ZigdarkS.MaterialProps.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/Shaders/LitInput.hlsl"
            #include "Material/ZigdarkS.SurfaceMaps.hlsl"
            #include "ZigdarkS.MotionVectors.hlsl"
            ENDHLSL
        }
    }

    FallBack "Hidden/Universal Render Pipeline/FallbackError"
    CustomEditor "ZigdarkSLitShaderGUI"
}
