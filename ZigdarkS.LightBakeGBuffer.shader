// =============================================================================
//  ZigdarkS light baker: rasterizes meshes into the lightmap atlas using the lightmap UV (uv1),
//  writing world position (w = coverage) and world normal per texel.
//  Drawn by ZigdarkS.LightBaker.cs with CommandBuffer.DrawMesh, _ZSBakeST = renderer's scale/offset.
// =============================================================================
Shader "Hidden/ZigdarkS/LightBakeGBuffer"
{
    SubShader
    {
        Pass
        {
            Name "GBuffer"

            Cull Off
            ZWrite Off
            ZTest Always
            Blend Off
            Conservative True

            HLSLPROGRAM
            #pragma target 4.5
            #pragma vertex vert
            #pragma fragment frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            float4 _ZSBakeST;

            struct Attributes
            {
                float3 positionOS : POSITION;
                float3 normalOS   : NORMAL;
                float2 uv1        : TEXCOORD1;
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float3 positionWS : TEXCOORD0;
                float3 normalWS   : TEXCOORD1;
            };

            Varyings vert(Attributes input)
            {
                Varyings o;
                float2 uv = input.uv1 * _ZSBakeST.xy + _ZSBakeST.zw;
                float2 c  = uv * 2.0 - 1.0;
                #if UNITY_UV_STARTS_AT_TOP
                    c.y = -c.y;     // texture row 0 = v 0
                #endif
                o.positionCS = float4(c, 0.5, 1.0);
                o.positionWS = TransformObjectToWorld(input.positionOS);
                o.normalWS   = TransformObjectToWorldNormal(input.normalOS);
                return o;
            }

            void frag(Varyings input, out float4 outPos : SV_Target0, out float4 outNormal : SV_Target1)
            {
                outPos    = float4(input.positionWS, 1.0);
                outNormal = float4(normalize(input.normalWS), 1.0);
            }
            ENDHLSL
        }
    }
}
