#ifndef ZIGDARKS_COMMON_INCLUDED
#define ZIGDARKS_COMMON_INCLUDED

// =============================================================================
//  ZigdarkS Common: shared low-level mathematical and coordinate utilities.
//  Contains no domain-specific shading logic.
// =============================================================================

// ——— Math utilities ——————————————————————————————————————————————————————————

float ZS_Pow5(float x)
{
    float x2 = x * x;
    return x2 * x2 * x;
}

// ——— Coordinate and space transformations ————————————————————————————————————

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

#endif // ZIGDARKS_COMMON_INCLUDED
