// =============================================================================
//  ZigdarkS light baker: hit shading (DXR closest hit / any hit).
//
//  Never assigned by hand: ZigdarkS.LightBaker.cs creates one proxy material per scene
//  material and copies _BaseMap / _BaseColor / emission / cutoff / _ZSMapMode into it.
//
//  Mapping (_ZSMapMode: 0 UV, 1 Triplanar, 2 Biplanar) must stay identical to
//  ZigdarkS.Triplanar.hlsl: same projection axes, same orientation, same weights.
// =============================================================================
Shader "Hidden/ZigdarkS/LightBakeHit"
{
    Properties
    {
        [MainTexture] _BaseMap("Base Map", 2D) = "white" {}
        [MainColor] _BaseColor("Base Color", Color) = (1, 1, 1, 1)
        _EmissionMap("Emission Map", 2D) = "white" {}
        [HDR] _EmissionColor("Emission Color", Color) = (0, 0, 0, 0)
        _Cutoff("Alpha Cutoff", Float) = 0.5
        _ZSAlphaClip("Alpha Clip", Float) = 0
        _ZSMapMode("Mapping", Float) = 0
        _ZSHitMip("Hit Mip", Float) = 1
    }

    SubShader
    {
        Tags { "RenderType" = "Opaque" }

        Pass
        {
            Name "ZSLightBake"

            HLSLPROGRAM
            #pragma raytracing ZSLightBake

            #include "UnityRayTracingMeshUtils.cginc"
            #include "ZigdarkS.LightBake.Common.hlsl"

            struct AttributeData
            {
                float2 barycentrics;
            };

            Texture2D<float4> _BaseMap;
            SamplerState      sampler_BaseMap;
            Texture2D<float4> _EmissionMap;
            SamplerState      sampler_EmissionMap;

            float4 _BaseMap_ST;
            float4 _BaseColor;
            float4 _EmissionColor;
            float  _Cutoff;
            float  _ZSAlphaClip;
            float  _ZSMapMode;
            float  _ZSHitMip;

            // --- Planar mapping (mirror of ZigdarkS.Triplanar.hlsl) ---------------------------------
            float2 ZS_UvX(float3 p, float3 sgn) { return float2( sgn.x * p.z, p.y) * _BaseMap_ST.xy + _BaseMap_ST.zw; }
            float2 ZS_UvY(float3 p, float3 sgn) { return float2(p.x,  sgn.y * p.z) * _BaseMap_ST.xy + _BaseMap_ST.zw; }
            float2 ZS_UvZ(float3 p, float3 sgn) { return float2(-sgn.z * p.x, p.y) * _BaseMap_ST.xy + _BaseMap_ST.zw; }

            float3 ZS_PlanarWeights(float3 n, bool biplanar)
            {
                float3 a    = abs(n);
                float3 wTri = a / max(a.x + a.y + a.z, 1e-6);
                if (!biplanar)
                    return wTri;

                float3 w  = saturate((a - 0.57735027) * 2.36602540);
                float  ws = w.x + w.y + w.z;
                return (ws > 1e-4) ? w / ws : wTri;
            }

            float4 ZS_SampleMap(Texture2D<float4> tex, SamplerState smp, float2 uv, float3 pWS, float3 nWS)
            {
                uint mode = (uint)(_ZSMapMode + 0.5);
                if (mode == 0u)
                    return tex.SampleLevel(smp, uv * _BaseMap_ST.xy + _BaseMap_ST.zw, _ZSHitMip);

                float3 n   = normalize(nWS);
                float3 sgn = float3(n.x < 0.0 ? -1.0 : 1.0, n.y < 0.0 ? -1.0 : 1.0, n.z < 0.0 ? -1.0 : 1.0);
                float3 w   = ZS_PlanarWeights(n, mode == 2u);

                float4 c = float4(0.0, 0.0, 0.0, 0.0);
                if (w.x > 0.0) c += tex.SampleLevel(smp, ZS_UvX(pWS, sgn), _ZSHitMip) * w.x;
                if (w.y > 0.0) c += tex.SampleLevel(smp, ZS_UvY(pWS, sgn), _ZSHitMip) * w.y;
                if (w.z > 0.0) c += tex.SampleLevel(smp, ZS_UvZ(pWS, sgn), _ZSHitMip) * w.z;
                return c;
            }

            // --- Surface -------------------------------------------------------------------------------
            void ZS_EvalSurface(AttributeData attr, out float3 albedo, out float alpha, out float3 emission, out float3 nWS)
            {
                uint3 idx = UnityRayTracingFetchTriangleIndices(PrimitiveIndex());

                float3 p0 = UnityRayTracingFetchVertexAttribute3(idx.x, kVertexAttributePosition);
                float3 p1 = UnityRayTracingFetchVertexAttribute3(idx.y, kVertexAttributePosition);
                float3 p2 = UnityRayTracingFetchVertexAttribute3(idx.z, kVertexAttributePosition);
                float3 n0 = UnityRayTracingFetchVertexAttribute3(idx.x, kVertexAttributeNormal);
                float3 n1 = UnityRayTracingFetchVertexAttribute3(idx.y, kVertexAttributeNormal);
                float3 n2 = UnityRayTracingFetchVertexAttribute3(idx.z, kVertexAttributeNormal);
                float2 t0 = UnityRayTracingFetchVertexAttribute2(idx.x, kVertexAttributeTexCoord0);
                float2 t1 = UnityRayTracingFetchVertexAttribute2(idx.y, kVertexAttributeTexCoord0);
                float2 t2 = UnityRayTracingFetchVertexAttribute2(idx.z, kVertexAttributeTexCoord0);

                float3 bary = float3(1.0 - attr.barycentrics.x - attr.barycentrics.y, attr.barycentrics.x, attr.barycentrics.y);
                float2 uv   = t0 * bary.x + t1 * bary.y + t2 * bary.z;
                float3 nOS  = n0 * bary.x + n1 * bary.y + n2 * bary.z;
                if (dot(nOS, nOS) < 1e-8)
                    nOS = cross(p1 - p0, p2 - p0);                 // mesh without normals

                // normal matrix = inverse transpose
                nWS = normalize(mul(normalize(nOS), (float3x3)WorldToObject3x4()));

                float3 pWS = WorldRayOrigin() + WorldRayDirection() * RayTCurrent();

                float4 base = ZS_SampleMap(_BaseMap, sampler_BaseMap, uv, pWS, nWS) * _BaseColor;
                albedo = base.rgb;
                alpha  = base.a;

                emission = float3(0.0, 0.0, 0.0);
                if (dot(_EmissionColor.rgb, float3(1.0, 1.0, 1.0)) > 0.0)
                    emission = ZS_SampleMap(_EmissionMap, sampler_EmissionMap, uv, pWS, nWS).rgb * _EmissionColor.rgb;
            }

            [shader("closesthit")]
            void ZSClosestHit(inout ZSBakePayload payload : SV_RayPayload, AttributeData attr : SV_IntersectionAttributes)
            {
                float3 albedo, emission, nWS;
                float  alpha;
                ZS_EvalSurface(attr, albedo, alpha, emission, nWS);

                payload.albedo   = saturate(albedo);
                payload.emission = emission;
                payload.normal   = nWS;
                payload.hitT     = RayTCurrent();
                payload.visible  = 0.0;
            }

            [shader("anyhit")]
            void ZSAnyHit(inout ZSBakePayload payload : SV_RayPayload, AttributeData attr : SV_IntersectionAttributes)
            {
                if (_ZSAlphaClip > 0.5)
                {
                    float3 albedo, emission, nWS;
                    float  alpha;
                    ZS_EvalSurface(attr, albedo, alpha, emission, nWS);
                    if (alpha < _Cutoff)
                        IgnoreHit();
                }
            }
            ENDHLSL
        }
    }
}
