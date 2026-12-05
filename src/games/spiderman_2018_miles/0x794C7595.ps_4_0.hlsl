Texture2D<float4> g_InputTexture : register(t0);
SamplerState g_Sampler : register(s0);

float4 main(float4 position : SV_Position, float2 uv : TEXCOORD0) : SV_Target {
  // The HDR compositor has already encoded the scene and UI as PQ.
  // The native flip pass at neutral brightness has gain and exponent 1.
  return float4(g_InputTexture.Sample(g_Sampler, uv).rgb, 1.f);
}
