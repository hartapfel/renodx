Texture2D<float4> image : register(t0);
SamplerState image_sampler : register(s0);

// The HDR display pass already applied calibration and the PQ transfer.
float4 main(float4 position : SV_Position, float2 uv : TEXCOORD0) : SV_Target {
  return float4(image.Sample(image_sampler, uv).rgb, 1.f);
}
