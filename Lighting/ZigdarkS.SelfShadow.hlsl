#ifndef ZIGDARKS_SELF_SHADOW_INCLUDED
#define ZIGDARKS_SELF_SHADOW_INCLUDED

// =============================================================================
//  ZigdarkS Self-Shadowing: relief self-shadowing (POM height ray march +
//  normal map slope march) and ForwardLit main light shadow hook.
//  Include BEFORE URP ShaderLibrary/Lighting.hlsl in ForwardLit.
// =============================================================================

#include "../Material/ZigdarkS.Parallax.hlsl"

#if defined(ZS_POM_SHADOW_ON)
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
#if defined(ZS_HOOK_MAIN_LIGHT_SHADOW) && (defined(ZS_POM_SHADOW_ON) || defined(ZS_NORMAL_SHADOW_ON) || !defined(_RECEIVE_SHADOWS_OFF))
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

#endif // ZIGDARKS_SELF_SHADOW_INCLUDED
