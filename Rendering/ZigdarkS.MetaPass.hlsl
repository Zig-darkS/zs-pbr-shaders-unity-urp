#ifndef ZIGDARKS_META_PASS_INCLUDED
#define ZIGDARKS_META_PASS_INCLUDED

// =============================================================================
//  ZigdarkS Meta Pass (planar-aware GI baking).
//  Include AFTER Material/SurfaceMaps and URP LitMetaPass.hlsl.
// =============================================================================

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

#endif // ZIGDARKS_META_PASS_INCLUDED
