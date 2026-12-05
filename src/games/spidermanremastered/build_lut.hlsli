#ifndef DISABLED_CURVE
#define DISABLED_CURVE 0
#endif
#include "./hdr.hlsli"

cbuffer MiscCBuffer : register(b2) {
  struct MiscCB {
    float4 m_A, m_B, m_C, m_D;
  } g_Misc;
};
Texture3D<float3> correction_a : register(t5);
Texture3D<float3> correction_b : register(t6);
Texture3D<float3> correction_c : register(t7);
Texture3D<float3> correction_d : register(t8);
SamplerState linear_clamp : register(s2);

float4 DisplayLook(float3 code) {
  float3 uvw = (code * 31.f + 0.5f) / 32.f;
  float3 result = 0.f;
  float remaining = 1.f;
#if LOOK_COUNT >= 1
  result += g_Misc.m_B.x * correction_a.SampleLevel(linear_clamp, uvw, 0);
  remaining -= g_Misc.m_B.x;
#endif
#if LOOK_COUNT >= 2
  result += g_Misc.m_B.y * correction_b.SampleLevel(linear_clamp, uvw, 0);
  remaining -= g_Misc.m_B.y;
#endif
#if LOOK_COUNT >= 3
  result += g_Misc.m_B.z * correction_c.SampleLevel(linear_clamp, uvw, 0);
  remaining -= g_Misc.m_B.z;
#endif
#if LOOK_COUNT >= 4
  result += g_Misc.m_B.w * correction_d.SampleLevel(linear_clamp, uvw, 0);
  remaining -= g_Misc.m_B.w;
#endif
  return float4(result + saturate(remaining) * code, (LOOK_COUNT > 0 || DISABLED_CURVE) && g_Misc.m_A.z != 0.f);
}

[numthreads(8, 8, 1)]
void main(uint3 cell : SV_DispatchThreadID) {
  if (any(cell >= LOOK_SIZE)) return;
  game_looks[LookIndex(cell)] = DisplayLook(float3(cell) / 31.f);
}
