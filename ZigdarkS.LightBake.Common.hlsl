#ifndef ZIGDARKS_LIGHTBAKE_COMMON_INCLUDED
#define ZIGDARKS_LIGHTBAKE_COMMON_INCLUDED

// =============================================================================
//  ZigdarkS light baker: payload shared by
//      ZigdarkS.LightBake.raytrace   (raygen + miss)
//      ZigdarkS.LightBakeHit.shader  (closest hit + any hit)
// =============================================================================

struct ZSBakePayload
{
    float3 albedo;
    float3 emission;
    float3 normal;     // world space, unit, interpolated vertex normal
    float  hitT;       // < 0: nothing was hit
    float  visible;    // shadow rays: set to 1 by the miss shader
};

ZSBakePayload ZS_NewBakePayload()
{
    ZSBakePayload p;
    p.albedo   = float3(0.0, 0.0, 0.0);
    p.emission = float3(0.0, 0.0, 0.0);
    p.normal   = float3(0.0, 1.0, 0.0);
    p.hitT     = -2.0;
    p.visible  = 0.0;
    return p;
}

#endif // ZIGDARKS_LIGHTBAKE_COMMON_INCLUDED
