#include "./pre_ui.hlsli"

RWTexture2D<float4> g_TmOutput : register(u0);

[numthreads(8, 8, 1)]
void main(uint3 dispatch_id : SV_DispatchThreadID) {
  uint2 pixel = uint2(g_TM.m_DispatchOffset.xy) + dispatch_id.xy;
  g_TmOutput[pixel] = float4(SamplePreUIScene(pixel, true), 1.f);
}
