#ifndef ZIGDARKS_TRIPLANAR_INCLUDED
#define ZIGDARKS_TRIPLANAR_INCLUDED

// =============================================================================
//  ZigdarkS: planar mapping for every surface map.
//
//      _ZS_TRIPLANAR   three projections, linear blend by |normal| axis weights.
//      _ZS_BIPLANAR    two projections (Inigo Quilez, iquilezles.org/articles/biplanar):
//                      weights get local support, so the worst projection is dropped
//                      instead of being fetched with weight 0.
//
//  Include AFTER LitInput.hlsl (ZigdarkS.Mask.hlsl does it).
//
//  Per fragment:
//      ZS_PrepareTriplanar(positionWS, normalWS, tangentWS);
//
//  All maps share the same weights, the same tiling (_BaseMap_ST) and the same
//  projection orientation, so albedo / normals / masks can not drift apart.
//  POM moves g_ZSTriPos (ZS_SetTriplanarPosition) to the displaced surface point.
//
//  ZS_Tri* helpers are shared by both modes: "Tri" is the projection frame, not
//  the triplanar mode.
// =============================================================================

#if defined(_ZS_BIPLANAR)
    #define ZS_BIPLANAR_ON 1
#endif

#if defined(_ZS_TRIPLANAR) || defined(ZS_BIPLANAR_ON)
    #define ZS_PLANAR_ON 1
#endif

static float3 g_ZSTriPos   = float3(0.0, 0.0, 0.0);   // sampling position (moved by POM)
static float3 g_ZSTriNg    = float3(0.0, 1.0, 0.0);   // geometric normal (blend weights)
static float3 g_ZSTriSgn   = float3(1.0, 1.0, 1.0);   // projection orientation, per axis
static float3 g_ZSTriW     = float3(0.0, 1.0, 0.0);   // active blend weights (sum = 1)
static float3 g_ZSTriWTri  = float3(0.0, 1.0, 0.0);   // |normal| weights (biplanar fallback)
static float3 g_ZSTriT     = float3(1.0, 0.0, 0.0);   // tangent frame (world <-> tangent)
static float3 g_ZSTriB     = float3(0.0, 0.0, 1.0);
#if defined(ZS_BIPLANAR_ON)
static float3 g_ZSTriDPdx  = float3(0.0, 0.0, 0.0);   // surface gradients, for explicit mip
static float3 g_ZSTriDPdy  = float3(0.0, 0.0, 0.0);
#endif
static bool   g_ZSTriReady = false;

void ZS_PrepareTriplanar(float3 positionWS, float3 normalWS, float4 tangentWS)
{
    float3 n = normalize(normalWS);
    float3 a = abs(n);

    g_ZSTriPos   = positionWS;
    g_ZSTriNg    = n;
    g_ZSTriSgn   = float3(n.x < 0.0 ? -1.0 : 1.0, n.y < 0.0 ? -1.0 : 1.0, n.z < 0.0 ? -1.0 : 1.0);
    g_ZSTriWTri  = a / max(a.x + a.y + a.z, 1e-6);
    g_ZSTriReady = true;
#if defined(ZS_BIPLANAR_ON)
    g_ZSTriDPdx  = ddx(positionWS);
    g_ZSTriDPdy  = ddy(positionWS);

    // 1/sqrt(3) projects at 45 degrees; below it a projection is never better than
    // the two others, so it is remapped to zero. The weight sum reaches zero only on
    // the singular normal (1,1,1)/sqrt(3), which falls back to the plain |normal| weights.
    float3 w  = saturate((a - 0.57735027) * 2.36602540);
    float  ws = w.x + w.y + w.z;
    g_ZSTriW  = (ws > 1e-4) ? w / ws : g_ZSTriWTri;
#else
    g_ZSTriW     = g_ZSTriWTri;
#endif

    float3 t = tangentWS.xyz;
    if (dot(t, t) < 1e-8)
    {
        float3 up = abs(n.y) < 0.99 ? float3(0.0, 1.0, 0.0) : float3(1.0, 0.0, 0.0);
        t = cross(up, n);
    }

    t = normalize(t);
    g_ZSTriT = t;
    g_ZSTriB = (tangentWS.w < 0.0 ? -1.0 : 1.0) * cross(n, t);
}

void ZS_SetTriplanarPosition(float3 positionWS)
{
    g_ZSTriPos = positionWS;
}

// --- Projections -------------------------------------------------------------
// Textures read unmirrored from outside, like on Unity's Quad (T x B = -N in Unity's
// left-handed space). Each T / B matches its UV axes, so normal maps of different
// projections can be blended in world space.

float2 ZS_TriUvX(float3 p, float4 st) { return float2( g_ZSTriSgn.x * p.z, p.y) * st.xy + st.zw; }
float2 ZS_TriUvY(float3 p, float4 st) { return float2(p.x,  g_ZSTriSgn.y * p.z) * st.xy + st.zw; }
float2 ZS_TriUvZ(float3 p, float4 st) { return float2(-g_ZSTriSgn.z * p.x, p.y) * st.xy + st.zw; }

float4 ZS_TriSample2DGrad(TEXTURE2D_PARAM(tex, smp), float3 p, float3 gx, float3 gy, float4 st)
{
    float2 uvX = ZS_TriUvX(p, st);
    float2 uvY = ZS_TriUvY(p, st);
    float2 uvZ = ZS_TriUvZ(p, st);

    float2 gxX = float2( g_ZSTriSgn.x * gx.z,  gx.y) * st.xy;
    float2 gyX = float2( g_ZSTriSgn.x * gy.z,  gy.y) * st.xy;
    float2 gxY = float2( gx.x,  g_ZSTriSgn.y * gx.z) * st.xy;
    float2 gyY = float2( gy.x,  g_ZSTriSgn.y * gy.z) * st.xy;
    float2 gxZ = float2(-g_ZSTriSgn.z * gx.x,  gx.y) * st.xy;
    float2 gyZ = float2(-g_ZSTriSgn.z * gy.x,  gy.y) * st.xy;

    float4 c = 0.0;
#if defined(ZS_BIPLANAR_ON)
    if (g_ZSTriW.x > 0.0)
        c += SAMPLE_TEXTURE2D_GRAD(tex, smp, uvX, gxX, gyX) * g_ZSTriW.x;
    if (g_ZSTriW.y > 0.0)
        c += SAMPLE_TEXTURE2D_GRAD(tex, smp, uvY, gxY, gyY) * g_ZSTriW.y;
    if (g_ZSTriW.z > 0.0)
        c += SAMPLE_TEXTURE2D_GRAD(tex, smp, uvZ, gxZ, gyZ) * g_ZSTriW.z;
#else
    c  = SAMPLE_TEXTURE2D_GRAD(tex, smp, uvX, gxX, gyX) * g_ZSTriW.x;
    c += SAMPLE_TEXTURE2D_GRAD(tex, smp, uvY, gxY, gyY) * g_ZSTriW.y;
    c += SAMPLE_TEXTURE2D_GRAD(tex, smp, uvZ, gxZ, gyZ) * g_ZSTriW.z;
#endif
    return c;
}

float4 ZS_TriSample2D(TEXTURE2D_PARAM(tex, smp), float3 p, float4 st)
{
#if defined(ZS_BIPLANAR_ON)
    // The fetched axis depends on the normal, so mip gradients must be explicit.
    return ZS_TriSample2DGrad(tex, smp, p, g_ZSTriDPdx, g_ZSTriDPdy, st);
#else
    float4 c  = SAMPLE_TEXTURE2D(tex, smp, ZS_TriUvX(p, st)) * g_ZSTriW.x;
    c        += SAMPLE_TEXTURE2D(tex, smp, ZS_TriUvY(p, st)) * g_ZSTriW.y;
    c        += SAMPLE_TEXTURE2D(tex, smp, ZS_TriUvZ(p, st)) * g_ZSTriW.z;
    return c;
#endif
}

// --- Normals -----------------------------------------------------------------

float3 ZS_TriNormalWSFromSamples(float3 nx, float3 ny, float3 nz)
{
    float3 tX = float3(0.0, 0.0, g_ZSTriSgn.x);
    float3 bX = float3(0.0, 1.0, 0.0);
    float3 nX = float3(g_ZSTriSgn.x, 0.0, 0.0);

    float3 tY = float3(1.0, 0.0, 0.0);
    float3 bY = float3(0.0, 0.0, g_ZSTriSgn.y);
    float3 nY = float3(0.0, g_ZSTriSgn.y, 0.0);

    float3 tZ = float3(-g_ZSTriSgn.z, 0.0, 0.0);
    float3 bZ = float3(0.0, 1.0, 0.0);
    float3 nZ = float3(0.0, 0.0, g_ZSTriSgn.z);

    // Whiteout blend: each sample perturbs the geometric normal instead of the projection
    // axis. A flat sample (0,0,1) gives exactly g_ZSTriNg for any weights, which matters
    // for biplanar: its weights do not follow the normal, so blending the axes would
    // shade a sphere like a cube.
    float3 ng = g_ZSTriNg;

    // UnpackNormalScale returns a non-unit vector: only xy are scaled, z still carries the
    // texture detail, even at strength 0. Whiteout is sensitive to that length, so
    // normalize first. Skipped samples are zero and stay zero.
    nx = SafeNormalize(nx);
    ny = SafeNormalize(ny);
    nz = SafeNormalize(nz);

    // Skipped projections have exactly zero weight (biplanar), their samples are unset.
    float3 n = float3(0.0, 0.0, 0.0);
    if (g_ZSTriW.x > 0.0)
        n += g_ZSTriW.x * SafeNormalize(tX * (nx.x + dot(tX, ng)) + bX * (nx.y + dot(bX, ng)) + nX * (nx.z * dot(nX, ng)));
    if (g_ZSTriW.y > 0.0)
        n += g_ZSTriW.y * SafeNormalize(tY * (ny.x + dot(tY, ng)) + bY * (ny.y + dot(bY, ng)) + nY * (ny.z * dot(nY, ng)));
    if (g_ZSTriW.z > 0.0)
        n += g_ZSTriW.z * SafeNormalize(tZ * (nz.x + dot(tZ, ng)) + bZ * (nz.y + dot(bZ, ng)) + nZ * (nz.z * dot(nZ, ng)));
    return SafeNormalize(n);
}

float3 ZS_TriNormalWSGrad(TEXTURE2D_PARAM(tex, smp), float3 p, float3 gx, float3 gy, float4 st, float scale)
{
    float2 gxX = float2( g_ZSTriSgn.x * gx.z,  gx.y) * st.xy;
    float2 gyX = float2( g_ZSTriSgn.x * gy.z,  gy.y) * st.xy;
    float2 gxY = float2( gx.x,  g_ZSTriSgn.y * gx.z) * st.xy;
    float2 gyY = float2( gy.x,  g_ZSTriSgn.y * gy.z) * st.xy;
    float2 gxZ = float2(-g_ZSTriSgn.z * gx.x,  gx.y) * st.xy;
    float2 gyZ = float2(-g_ZSTriSgn.z * gy.x,  gy.y) * st.xy;

    float3 nx = 0.0;
    float3 ny = 0.0;
    float3 nz = 0.0;
#if defined(ZS_BIPLANAR_ON)
    if (g_ZSTriW.x > 0.0)
        nx = UnpackNormalScale(SAMPLE_TEXTURE2D_GRAD(tex, smp, ZS_TriUvX(p, st), gxX, gyX), scale);
    if (g_ZSTriW.y > 0.0)
        ny = UnpackNormalScale(SAMPLE_TEXTURE2D_GRAD(tex, smp, ZS_TriUvY(p, st), gxY, gyY), scale);
    if (g_ZSTriW.z > 0.0)
        nz = UnpackNormalScale(SAMPLE_TEXTURE2D_GRAD(tex, smp, ZS_TriUvZ(p, st), gxZ, gyZ), scale);
#else
    nx = UnpackNormalScale(SAMPLE_TEXTURE2D_GRAD(tex, smp, ZS_TriUvX(p, st), gxX, gyX), scale);
    ny = UnpackNormalScale(SAMPLE_TEXTURE2D_GRAD(tex, smp, ZS_TriUvY(p, st), gxY, gyY), scale);
    nz = UnpackNormalScale(SAMPLE_TEXTURE2D_GRAD(tex, smp, ZS_TriUvZ(p, st), gxZ, gyZ), scale);
#endif
    return ZS_TriNormalWSFromSamples(nx, ny, nz);
}

float3 ZS_TriNormalWS(TEXTURE2D_PARAM(tex, smp), float3 p, float4 st, float scale)
{
#if defined(ZS_BIPLANAR_ON)
    return ZS_TriNormalWSGrad(tex, smp, p, g_ZSTriDPdx, g_ZSTriDPdy, st, scale);
#else
    float3 nx = UnpackNormalScale(SAMPLE_TEXTURE2D(tex, smp, ZS_TriUvX(p, st)), scale);
    float3 ny = UnpackNormalScale(SAMPLE_TEXTURE2D(tex, smp, ZS_TriUvY(p, st)), scale);
    float3 nz = UnpackNormalScale(SAMPLE_TEXTURE2D(tex, smp, ZS_TriUvZ(p, st)), scale);
    return ZS_TriNormalWSFromSamples(nx, ny, nz);
#endif
}

half3 ZS_NWSToTangent(float3 nWS)
{
    return half3(dot(nWS, g_ZSTriT), dot(nWS, g_ZSTriB), dot(nWS, g_ZSTriNg));
}

// --- Surface maps -------------------------------------------------------------

half4 ZS_SampleBaseMap(float2 uv)
{
#if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        return (half4)ZS_TriSample2D(_BaseMap, sampler_BaseMap, g_ZSTriPos, _BaseMap_ST);
#endif
    return SAMPLE_TEXTURE2D(_BaseMap, sampler_BaseMap, uv);
}

// URP pass code (depth normals alpha clip, shadow caster) keeps the original name.
#undef SampleBaseMap
half4 SampleBaseMap(float2 uv) { return ZS_SampleBaseMap(uv); }

half3 ZS_SampleNormalTS(float2 uv)
{
    if (!UseNormalMap())
        return half3(0.0h, 0.0h, 1.0h);
#if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        return ZS_NWSToTangent(ZS_TriNormalWS(_BumpMap, sampler_BumpMap, g_ZSTriPos, _BaseMap_ST, GetBumpScale()));
#endif
    return UnpackNormalScale(SAMPLE_TEXTURE2D(_BumpMap, sampler_BumpMap, uv), GetBumpScale());
}

// Explicit gradients: safe inside the self shadow / variance loops.
half3 ZS_SampleNormalAtTS(float3 p, float2 uv, float2 gxUV, float2 gyUV, float3 gxW, float3 gyW)
{
    if (!UseNormalMap())
        return half3(0.0h, 0.0h, 1.0h);
#if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        return ZS_NWSToTangent(ZS_TriNormalWSGrad(_BumpMap, sampler_BumpMap, p, gxW, gyW, _BaseMap_ST, GetBumpScale()));
#endif
    return UnpackNormalScale(SAMPLE_TEXTURE2D_GRAD(_BumpMap, sampler_BumpMap, uv, gxUV, gyUV), GetBumpScale());
}

half ZS_SampleOcclusionValue(float2 uv)
{
    if (!UseOcclusionMap())
        return half(1.0);
#if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        return LerpWhiteTo(ZS_TriSample2D(_OcclusionMap, sampler_OcclusionMap, g_ZSTriPos, _BaseMap_ST).g, GetOcclusionStrength());
#endif
    return LerpWhiteTo(SAMPLE_TEXTURE2D(_OcclusionMap, sampler_OcclusionMap, uv).g, GetOcclusionStrength());
}

half3 ZS_SampleEmissionColor(float2 uv)
{
    if (!UseEmission())
        return half3(0.0h, 0.0h, 0.0h);
#if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        return ZS_TriSample2D(_EmissionMap, sampler_EmissionMap, g_ZSTriPos, _BaseMap_ST).rgb * GetEmissionColor().rgb;
#endif
    return SAMPLE_TEXTURE2D(_EmissionMap, sampler_EmissionMap, uv).rgb * GetEmissionColor().rgb;
}

half4 ZS_SampleDetailMask(float2 uv)
{
#if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        return (half4)ZS_TriSample2D(_DetailMask, sampler_DetailMask, g_ZSTriPos, _BaseMap_ST);
#endif
    return SAMPLE_TEXTURE2D(_DetailMask, sampler_DetailMask, uv);
}

half4 ZS_SampleDetailAlbedo(float2 uv)
{
#if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        return (half4)ZS_TriSample2D(_DetailAlbedoMap, sampler_DetailAlbedoMap, g_ZSTriPos, _DetailAlbedoMap_ST);
#endif
    float2 detailUv = uv * _DetailAlbedoMap_ST.xy + _DetailAlbedoMap_ST.zw;
    return SAMPLE_TEXTURE2D(_DetailAlbedoMap, sampler_DetailAlbedoMap, detailUv);
}

half3 ZS_SampleDetailNormalTS(float2 uv)
{
#if defined(ZS_PLANAR_ON)
    if (g_ZSTriReady)
        return ZS_NWSToTangent(ZS_TriNormalWS(_DetailNormalMap, sampler_DetailNormalMap, g_ZSTriPos, _DetailAlbedoMap_ST, GetDetailNormalMapScale()));
#endif
    float2 detailUv = uv * _DetailAlbedoMap_ST.xy + _DetailAlbedoMap_ST.zw;
    return UnpackNormalScale(SAMPLE_TEXTURE2D(_DetailNormalMap, sampler_DetailNormalMap, detailUv), GetDetailNormalMapScale());
}

#endif // ZIGDARKS_TRIPLANAR_INCLUDED
