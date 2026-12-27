#ifndef ZIGDARKS_POM_INCLUDED
#define ZIGDARKS_POM_INCLUDED

// =============================================================================
//  ZigdarkS Parallax Occlusion Mapping (URP, manual HLSL, with depth write)
//  + HBAO-lite ambient occlusion from height map.
//
//  Include in every pass AFTER LitInput.hlsl and BEFORE *Pass.hlsl from URP
//  (and ZigdarkS.POMProps.hlsl — BEFORE LitInput.hlsl):
//      #include "ZigdarkS.POMProps.hlsl"
//      #include ".../LitInput.hlsl"
//      #include "ZigdarkS.POM.hlsl"
//      #include ".../LitForwardPass.hlsl"
//
//  Planar mapping (_ZS_TRIPLANAR / _ZS_BIPLANAR) marches in world space, so the
//  relief stays aligned with the projected albedo. UV mode marches in UV space.
// =============================================================================

#include "ZigdarkS.Mask.hlsl"

// --- Enabling ---------------------------------------------------------------
#if defined(_PARALLAXMAP)
    #define ZS_POM_ON 1
    #undef _PARALLAXMAP

    // URP DepthNormals pass enables uv interpolator only conditionally (including by _PARALLAXMAP,
    // which we just turned off) — POM needs uv always.
    #ifndef REQUIRES_UV_INTERPOLATOR
        #define REQUIRES_UV_INTERPOLATOR
    #endif
#endif

// Planar samplers keep a uv argument (unused in planar mode), so the
// interpolator must exist even when no other feature asks for it.
#if defined(ZS_PLANAR_ON) && !defined(REQUIRES_UV_INTERPOLATOR)
    #define REQUIRES_UV_INTERPOLATOR
#endif

// Depth write makes sense only if POM is actually enabled.
#if defined(ZS_POM_ON) && defined(_ZS_POM_DEPTH_WRITE)
    #define ZS_POM_WRITE_DEPTH 1
#endif

// Relief self-shadowing by height map (POM). ForwardLit only.
#if defined(ZS_POM_ON) && defined(_ZS_POM_SELF_SHADOW) && defined(ZS_HOOK_MAIN_LIGHT_SHADOW)
    #define ZS_POM_SHADOW_ON 1
#endif

// Self-shadowing by normal map (march along accumulated slopes). ForwardLit only.
#if defined(_ZS_NORMAL_SELF_SHADOW) && defined(_NORMALMAP) && defined(ZS_HOOK_MAIN_LIGHT_SHADOW)
    #define ZS_NORMAL_SHADOW_ON 1
#endif

// ZigdarkS AO: HBAO-lite from height map around POM hit.
// Works in all passes where POM is applied (Forward, GBuffer).
#if defined(ZS_POM_ON) && defined(_ZS_POM_AMBIENT_OCCLUSION)
    #define ZS_POM_AO_ON 1
#endif

// Below this view angle cosine the displacement does not grow (protection against infinite shifts at grazing angles)
#define ZS_POM_MIN_NDOTV 0.05

// --- Helpers ----------------------------------------------------------------

float ZS_HeightFromSample(float4 s)
{
#if defined(_ZSPOMHEIGHTCHANNEL_R)
    float h = s.r;
#elif defined(_ZSPOMHEIGHTCHANNEL_B)
    float h = s.b;
#elif defined(_ZSPOMHEIGHTCHANNEL_A)
    float h = s.a;
#else
    float h = s.g;
#endif
    return saturate(h + _ZSPomHeightBias);
}

float4 ZS_FetchHeightMap(float2 uv, float2 dUVdx, float2 dUVdy)
{
#if defined(_ZS_PACKED_MASK)
    return SAMPLE_TEXTURE2D_GRAD(_ZSMaskMap, sampler_ZSMaskMap, uv, dUVdx, dUVdy);
#else
    return SAMPLE_TEXTURE2D_GRAD(_ParallaxMap, sampler_ParallaxMap, uv, dUVdx, dUVdy);
#endif
}

float4 ZS_FetchHeightMapPlanar(float3 p, float3 dPdx, float3 dPdy)
{
#if defined(_ZS_PACKED_MASK)
    return ZS_TriSample2DGrad(_ZSMaskMap, sampler_ZSMaskMap, p, dPdx, dPdy, _BaseMap_ST);
#else
    return ZS_TriSample2DGrad(_ParallaxMap, sampler_ParallaxMap, p, dPdx, dPdy, _BaseMap_ST);
#endif
}

// Height at a surface point. Both a UV and a world point are supplied; the mode
// picks one, so callers never need two code paths.
float ZS_SampleHeightAt(float3 pWS, float2 uv, float2 dUVdx, float2 dUVdy, float3 dPdx, float3 dPdy)
{
#if defined(ZS_PLANAR_ON)
    return ZS_HeightFromSample(ZS_FetchHeightMapPlanar(pWS, dPdx, dPdy));
#else
    return ZS_HeightFromSample(ZS_FetchHeightMap(uv, dUVdx, dUVdy));
#endif
}

// =============================================================================
//  HBAO-lite by height map.
//  From the POM hit point we look in 8 azimuths, looking for maximum horizon
//  (height difference / distance -> sin angle). Average sin gives the fraction of closed
//  upper hemisphere. This is ambient occlusion from microrelief — does not depend
//  on light direction.
// =============================================================================
#if defined(ZS_POM_AO_ON)
float ZS_PomAmbientOcclusion(
    float3 posHit, float2 uvHit, float hHit,
    float3 dPdu, float3 dPdv,
    float3 dPdx, float3 dPdy,
    float2 dUVdx, float2 dUVdy)
{
    const int DIRS = 8;
    int steps = clamp((int)_ZSPomAOSteps, 1, 8);

    // Search radius = Height Scale x _ZSPomAORange (in meters).
    // We take it from the _Parallax slider, not from local amp: at distance
    // the POM march itself fades (fade), but AO from height map is still meaningful.
    float radiusM = _Parallax * _ZSPomAORange;
    if (radiusM <= 1e-5)
        return 1.0;

    float occSum = 0.0;

    [unroll]
    for (int d = 0; d < DIRS; d++)
    {
        float  ang   = ((float)d + 0.5) * 6.2831853 / (float)DIRS;
        float2 dirUV = float2(cos(ang), sin(ang));

        // World direction for this UV direction and how much UV per meter.
        float3 dirW = dirUV.x * dPdu + dirUV.y * dPdv;
        float  lenW = length(dirW);
        if (lenW < 1e-6) continue;
        float2 uvPerM = dirUV / lenW;
        float3 posPerM = dirW / lenW;

        float maxSin = 0.0;

        [loop]
        for (int s = 1; s <= steps; s++)
        {
            float distM = radiusM * (float)s / (float)steps;
            float h = ZS_SampleHeightAt(
                posHit + posPerM * distM,
                uvHit + uvPerM * distM,
                dUVdx, dUVdy, dPdx, dPdy);
            float dhM = (h - hHit) * _Parallax;   // height difference in meters

            if (dhM > 0.0)
            {
                float tanH = dhM / distM;
                float sinH = tanH * rsqrt(1.0 + tanH * tanH);
                maxSin = max(maxSin, sinH);
            }
        }
        occSum += maxSin;
    }

    float ao = 1.0 - occSum / (float)DIRS;
    return lerp(1.0, saturate(ao), saturate(_ZSPomAOStrength));
}
#endif // ZS_POM_AO_ON

// =============================================================================
//  State for self-shadowing. Filled in fragment shader BEFORE lighting,
//  read when calculating each source (light direction is known only there).
// =============================================================================

#if defined(ZS_POM_SHADOW_ON)
static bool   g_ZSPomValid = false;
static float3 g_ZSPomPos   = float3(0, 0, 0);   // world position of ray view hit point
static float2 g_ZSPomUvHit = float2(0, 0);      // UV of ray view hit point
static float2 g_ZSPomDUVdx = float2(0, 0);
static float2 g_ZSPomDUVdy = float2(0, 0);
static float3 g_ZSPomDPdx  = float3(0, 0, 0);
static float3 g_ZSPomDPdy  = float3(0, 0, 0);
static float  g_ZSPomHHit  = 0.0;               // normalized height of hit point (0..1)
static float  g_ZSPomAmp   = 0.0;               // relief depth, m (already with fade applied)
static float  g_ZSPomJ     = 1.0;
static float  g_ZSPomFade  = 1.0;
static float3 g_ZSPomN     = float3(0, 1, 0);
static float3 g_ZSPomRU    = float3(1, 0, 0);
static float3 g_ZSPomRV    = float3(0, 0, 1);

// POM relief shadow for light with direction Ldir (surface -> light).
// Ray from hit point goes up to light through height map.
float ZS_PomShadowForDir(float3 Ldir)
{
    if (!g_ZSPomValid || _ZSPomShadowStrength <= 0.0)
        return 1.0;

    float NdotL = dot(g_ZSPomN, Ldir);
    if (NdotL <= 0.02)
        return 1.0;                                         // back side — shadowed by geometry itself

    float  NdotLc = max(NdotL, 0.1);
    float3 Lt     = Ldir - g_ZSPomN * NdotL;
    float2 uvPerMeterL = float2(dot(Lt, g_ZSPomRU), dot(Lt, g_ZSPomRV)) / (g_ZSPomJ * NdotLc);

    float  hHit   = g_ZSPomHHit;
    float  rise   = 1.0 - hHit;                             // remaining height to top plane
    float  riseM  = rise * g_ZSPomAmp;
    float2 uvRise = uvPerMeterL * riseM;                    // UV shift when rising to top
    float3 posRise = (g_ZSPomN * NdotL + Lt) * (riseM / NdotLc); // same, in world space

    int   sSteps = clamp((int)_ZSPomShadowSteps, 2, 64);
    float occ    = 0.0;
    [loop]
    for (int s = 1; s <= sSteps; s++)
    {
        float f    = (float)s / (float)sSteps;              // 0..1 along ray to light
        float rayH = hHit + rise * f;
        float H    = ZS_SampleHeightAt(
            g_ZSPomPos + posRise * f,
            g_ZSPomUvHit + uvRise * f,
            g_ZSPomDUVdx, g_ZSPomDUVdy, g_ZSPomDPdx, g_ZSPomDPdy);
// Distant occlusions weigh less -> soft penumbra
        occ = max(occ, (H - rayH - 0.005) * (1.0 - f));
    }
    float lit = 1.0 - saturate(occ * _ZSPomShadowHardness);
    return lerp(1.0, lit, saturate(_ZSPomShadowStrength) * g_ZSPomFade);
}
#endif

#if defined(ZS_NORMAL_SHADOW_ON)
static bool   g_ZSNrmValid = false;
static float2 g_ZSNrmUV    = float2(0, 0);
static float2 g_ZSNrmDUVdx = float2(0, 0);
static float2 g_ZSNrmDUVdy = float2(0, 0);
static float3 g_ZSNrmPos   = float3(0, 0, 0);
static float3 g_ZSNrmDPdx  = float3(0, 0, 0);
static float3 g_ZSNrmDPdy  = float3(0, 0, 0);
static float3 g_ZSNrmNg    = float3(0, 1, 0);
static float3 g_ZSNrmT     = float3(1, 0, 0);
static float3 g_ZSNrmB     = float3(0, 0, 1);
static float3 g_ZSNrmRU    = float3(1, 0, 0);
static float3 g_ZSNrmRV    = float3(0, 0, 1);
static float  g_ZSNrmJ     = 1.0;

// Preparation (call at fragment top level — inside ddx/ddy).
void ZS_PrepareNormalShadow(float2 uvOrig, float2 uvShaded, float3 positionWS, float3 normalWS, float4 tangentWS)
{
    g_ZSNrmValid = false;

    float2 dUVdx = ddx(uvOrig);
    float2 dUVdy = ddy(uvOrig);
    float3 dPdx  = ddx(positionWS);
    float3 dPdy  = ddy(positionWS);

    float3 Ng = normalize(normalWS);

#if defined(ZS_PLANAR_ON)
    float3 rU = g_ZSTriT;
    float3 rV = g_ZSTriB;
    float  J  = 1.0;
#else
    float det = dUVdx.x * dUVdy.y - dUVdx.y * dUVdy.x;
    if (abs(det) < 1e-20)
        return;

    float  invDet = rcp(det);
    float3 dPdu = (dPdx * dUVdy.y - dPdy * dUVdx.y) * invDet;
    float3 dPdv = (dPdy * dUVdx.x - dPdx * dUVdy.x) * invDet;

    float3 rU = cross(dPdv, Ng);
    float3 rV = cross(Ng, dPdu);
    float  J  = dot(dPdu, rU);
    if (abs(J) < 1e-12)
        return;
#endif

    float3 T = normalize(tangentWS.xyz);
    T = normalize(T - Ng * dot(T, Ng));
    float3 B = tangentWS.w * cross(Ng, T);

    g_ZSNrmUV    = uvShaded;
    g_ZSNrmDUVdx = dUVdx;
    g_ZSNrmDUVdy = dUVdy;
    g_ZSNrmPos   = positionWS;
    g_ZSNrmDPdx  = dPdx;
    g_ZSNrmDPdy  = dPdy;
    g_ZSNrmNg    = Ng;
    g_ZSNrmT     = T;
    g_ZSNrmB     = B;
    g_ZSNrmRU    = rU;
    g_ZSNrmRV    = rV;
    g_ZSNrmJ     = J;
    g_ZSNrmValid = true;
}

// Normal map shadow for light with direction Ldir (surface -> light).
float ZS_NormalShadowForDir(float3 Ldir)
{
    if (!g_ZSNrmValid || _ZSNormalShadowStrength <= 0.0)
        return 1.0;

    float NdotL = dot(g_ZSNrmNg, Ldir);
    if (NdotL <= 0.02)
        return 1.0;

    float3 Lt    = Ldir - g_ZSNrmNg * NdotL;
    float  ltLen = length(Lt);
    if (ltLen < 1e-4)
        return 1.0;

    float3 d     = Lt / ltLen;
    float  tanE  = NdotL / ltLen;
    float2 uvPerM = float2(dot(d, g_ZSNrmRU), dot(d, g_ZSNrmRV)) / g_ZSNrmJ;
    float  a = dot(d, g_ZSNrmT);
    float  b = dot(d, g_ZSNrmB);

    float len    = max(_ZSNormalShadowLength, 1e-4);
    int   steps  = clamp((int)_ZSNormalShadowSteps, 2, 32);
    float stepM  = len / (float)steps;

    float h   = 0.0;
    float occ = 0.0;
    [loop]
    for (int s = 1; s <= steps; s++)
    {
        float  t  = stepM * ((float)s - 0.5);
        float2 uvs = g_ZSNrmUV + uvPerM * t;
        float3 ps  = g_ZSNrmPos + d * t;
        float3 n   = normalize(ZS_SampleNormalAtTS(ps, uvs, g_ZSNrmDUVdx, g_ZSNrmDUVdy, g_ZSNrmDPdx, g_ZSNrmDPdy));
        float slope = -(n.x * a + n.y * b) / max(n.z, 0.2);
        h += slope * stepM;

        float ray = tanE * stepM * (float)s;
        float f   = (float)s / (float)steps;
        occ = max(occ, ((h - ray) / len - _ZSNormalShadowBias * 0.1) * (1.0 - 0.5 * f));
    }

    float lit = 1.0 - saturate(occ * _ZSNormalShadowSharpness * 4.0);
    return lerp(1.0, lit, saturate(_ZSNormalShadowStrength));
}
#endif

// =============================================================================
//  Lighting hooks (ForwardLit only)
// =============================================================================
#if defined(ZS_HOOK_MAIN_LIGHT_SHADOW) && (defined(ZS_POM_SHADOW_ON) || defined(ZS_NORMAL_SHADOW_ON) || defined(_CONTACT_SHADOWS_ON))
    static float g_ZSSelfShadow = 1.0;

    #define _MainLightColor (float4(_MainLightColor.rgb * g_ZSSelfShadow, _MainLightColor.a))
    #define ZS_SELF_SHADOW_HOOKED 1

    #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"

    half3 ZS_HookLightingPhysicallyBased(BRDFData brdfData, BRDFData brdfDataClearCoat,
        Light light, half3 normalWS, half3 viewDirectionWS,
        half clearCoatMask, bool useSpecularHighlights, bool useClearCoat)
    {
        float shadow = 1.0;
        bool isMain = dot((float3)light.direction, _MainLightPosition.xyz) > 0.9999;
        if (!isMain && light.distanceAttenuation > 0.002)
        {
            float3 Ld = normalize((float3)light.direction);
        #if defined(ZS_POM_SHADOW_ON)
            shadow *= ZS_PomShadowForDir(Ld);
        #endif
        #if defined(ZS_NORMAL_SHADOW_ON)
            shadow *= ZS_NormalShadowForDir(Ld);
        #endif
        }

        return LightingPhysicallyBased(brdfData, brdfDataClearCoat,
            light.color, light.direction,
            light.distanceAttenuation * (light.shadowAttenuation * shadow),
            normalWS, viewDirectionWS, clearCoatMask, useSpecularHighlights, useClearCoat);
    }
    #define LightingPhysicallyBased(brdfData, brdfDataClearCoat, light, normalWS, viewDirectionWS, clearCoatMask, useSpecularHighlights, useClearCoat) \
        ZS_HookLightingPhysicallyBased(brdfData, brdfDataClearCoat, light, normalWS, viewDirectionWS, clearCoatMask, useSpecularHighlights, useClearCoat)
#endif

// --- Helper functions for passes ------------------------------------

float ZS_DeviceDepth(float3 positionWS)
{
    float4 clip = TransformWorldToHClip(positionWS);
    float depth = clip.z / clip.w;
    depth = (UNITY_NEAR_CLIP_VALUE < 0.0) ? (depth * 0.5 + 0.5) : depth;
    return depth;
}

float3 ZS_ReconstructPositionWS(float4 positionCS)
{
    float2 uvSS = positionCS.xy * rcp(_ScaledScreenParams.xy);
    return ComputeWorldSpacePosition(uvSS, positionCS.z, UNITY_MATRIX_I_VP);
}

float3 ZS_NormalFromDerivatives(float3 positionWS)
{
    return normalize(cross(ddx(positionWS), ddy(positionWS)));
}

// -----------------------------------------------------------------------------
//  Main POM function.
// -----------------------------------------------------------------------------
bool ZS_ParallaxOcclusionMapping(inout float2 uv, float3 positionWS, float3 normalWS, out float3 displacedPositionWS)
{
    displacedPositionWS = positionWS;
#if defined(ZS_POM_SHADOW_ON)
    g_ZSPomValid = false;
#endif
// g_ZSPomAO is already 1.0 from ZigdarkS.Mask.hlsl; on POM miss we leave it as is.

// 1. Derivatives BEFORE any branching (otherwise they are undefined)
    float2 dUVdx = ddx(uv);
    float2 dUVdy = ddy(uv);
    float3 dPdx  = ddx(positionWS);
    float3 dPdy  = ddy(positionWS);

    float3 V = GetWorldSpaceNormalizeViewDir(positionWS);
    float3 N = normalize(normalWS);
    float  NdotVsigned = dot(N, V);
    N *= (NdotVsigned < 0.0) ? -1.0 : 1.0;
    float NdotV  = abs(NdotVsigned);
    float NdotVc = max(NdotV, ZS_POM_MIN_NDOTV);

// 2. UV -> world frame
#if defined(ZS_PLANAR_ON)
    float3 dPdu = g_ZSTriT;
    float3 dPdv = g_ZSTriB;
#else
    float det = dUVdx.x * dUVdy.y - dUVdx.y * dUVdy.x;
    if (abs(det) < 1e-20)
        return false;

    float  invDet = rcp(det);
    float3 dPdu = (dPdx * dUVdy.y - dPdy * dUVdx.y) * invDet;
    float3 dPdv = (dPdy * dUVdx.x - dPdx * dUVdy.x) * invDet;
#endif

    float3 rU = cross(dPdv, N);
    float3 rV = cross(N, dPdu);
    float  J  = dot(dPdu, rU);
    if (abs(J) < 1e-12)
        return false;

    float3 Vt = V - N * NdotV;
    float2 uvPerMeter = -float2(dot(Vt, rU), dot(Vt, rV)) / (J * NdotVc);

    float amp = _Parallax;
    if (amp <= 0.0)
        return false;

    float2 uvShift = uvPerMeter * amp;
    float3 marchStep = -V * (amp / NdotVc);   // world offset at depth 1

// 3a. Distance cull.
    float distFade = 1.0;
    if (_ZSPomMaxDistance > 0.0)
    {
        float camDist = distance(positionWS, _WorldSpaceCameraPos);
        distFade = 1.0 - saturate((camDist - _ZSPomMaxDistance * 0.5)
                                  / max(_ZSPomMaxDistance * 0.5, 1e-3));
        if (distFade <= 0.0)
            return false;
    }

    // 3b. Silhouette fade.
    float pixelShiftRaw;
#if defined(ZS_PLANAR_ON)
    float worldPerPixel = max(length(dPdx), length(dPdy));
    pixelShiftRaw = (amp / NdotVc) / max(worldPerPixel, 1e-6);
#else
    float uvPerPixel = max(length(dUVdx), length(dUVdy));
    pixelShiftRaw = length(uvShift) / max(uvPerPixel, 1e-9);
#endif

    float denom  = max(_ZSPomFadeEndPx - _ZSPomFadeStartPx, 1e-3);
    float pxFade = saturate((pixelShiftRaw - _ZSPomFadeStartPx) / denom);
    float fade   = pxFade * distFade;
    if (fade <= 0.0)
        return false;

    uvShift     *= fade;
    amp         *= fade;
    marchStep   *= fade;
    float pixelShift = pixelShiftRaw * fade;

// 4. Adaptive number of steps.
    int steps = (int)ceil(pixelShift / max(_ZSPomPixelsPerStep, 0.25));
    steps = clamp(steps, (int)_ZSPomMinSteps, (int)_ZSPomMaxSteps);
    steps = max(steps, 1);

    float stepSize = rcp((float)steps);

    float prevD = 0.0;
    float hitD  = 1.0;
    [loop]
    for (int i = 1; i <= steps; i++)
    {
        float  d  = (float)i * stepSize;
        float2 uvd = uv + uvShift * d;
        float3 p   = positionWS + marchStep * d;
        float  gap = (1.0 - ZS_SampleHeightAt(p, uvd, dUVdx, dUVdy, dPdx, dPdy)) - d;
        if (gap <= 0.0)
        {
            hitD = d;
            break;
        }
        prevD = d;
    }

// 5. Bisection refinement in the found interval
    int refine = (int)_ZSPomRefineSteps;
    float lo = prevD;
    float hi = hitD;
    [loop]
    for (int k = 0; k < refine; k++)
    {
        float  mid = 0.5 * (lo + hi);
        float2 uvd = uv + uvShift * mid;
        float3 p   = positionWS + marchStep * mid;
        float  gap = (1.0 - ZS_SampleHeightAt(p, uvd, dUVdx, dUVdy, dPdx, dPdy)) - mid;
        if (gap > 0.0) lo = mid; else hi = mid;
    }
    float t = 0.5 * (lo + hi);

// 5b. Hit point: shared for POM shadow, POM AO and planar sampling.
    float2 uvHit  = uv + uvShift * t;
    float  hHit   = 1.0 - t;
    float3 posHit = positionWS + marchStep * t;

#if defined(ZS_POM_SHADOW_ON)
    g_ZSPomPos   = posHit;
    g_ZSPomUvHit = uvHit;
    g_ZSPomDUVdx = dUVdx;
    g_ZSPomDUVdy = dUVdy;
    g_ZSPomDPdx  = dPdx;
    g_ZSPomDPdy  = dPdy;
    g_ZSPomHHit  = hHit;
    g_ZSPomAmp   = amp;
    g_ZSPomJ     = J;
    g_ZSPomFade  = fade;
    g_ZSPomN     = N;
    g_ZSPomRU    = rU;
    g_ZSPomRV    = rV;
    g_ZSPomValid = true;
#endif

#if defined(ZS_POM_AO_ON)
    g_ZSPomAO = ZS_PomAmbientOcclusion(posHit, uvHit, hHit, dPdu, dPdv, dPdx, dPdy, dUVdx, dUVdy);
#endif

// 6. Result
    uv += uvShift * t;
    displacedPositionWS = posHit;

#if defined(ZS_PLANAR_ON) || defined(_ZS_DEV)
    ZS_SetTriplanarPosition(posHit);
#endif
    return true;
}

#endif // ZIGDARKS_POM_INCLUDED
