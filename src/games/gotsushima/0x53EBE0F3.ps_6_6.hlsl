#include "./post_effects.hlsli"

ByteAddressBuffer descriptors : register(t1, space1);
cbuffer Root : register(b14) { uint root_offset; };
SamplerState composition_sampler : register(s12);
SamplerState noise_sampler : register(s1);

float4 main(noperspective float4 position : SV_Position, float2 uv : TEXCOORD0) : SV_Target {
  Texture2D<float4> composed = ResourceDescriptorHeap[descriptors.Load(root_offset)];
  // With no HUD draw (including the frame-generation scene-only output),
  // reproduce the pre-HUD pass and its UNORM10 store exactly once.
  float3 code;
  [branch] if (shader_injection.post_effects_output_fallback != 0.f) {
    uint width, height;
    composed.GetDimensions(width, height);
    uint2 pixel = min(uint2(saturate(uv) * float2(width, height)), uint2(width, height) - 1u);
    code = round(saturate(GhostApplyPostUpscaleEffects(composed, pixel).rgb) * 1023.f) / 1023.f;
  } else {
    code = composed.Sample(composition_sampler, uv).rgb;
  }
  float peak = shader_injection.peak_white_nits;
  float3 pq = NativeDisplay(code, shader_injection.tone_map_type == 2.f);
  if (TransportScale() != 1.f || renodx::math::Max(pq) > renodx::color::pq::Encode(peak, 1.f)) {
    float3 nits = renodx::color::pq::Decode(pq, 1.f) * TransportScale();
    nits *= min(1.f, peak / max(renodx::math::Max(nits), 1e-6f));
    pq = renodx::color::pq::Encode(nits, 1.f);
  }
  Texture2D<float> noise = ResourceDescriptorHeap[descriptors.Load(root_offset + 32u)];
  float2 noise_uv = asfloat(descriptors.Load2(root_offset + 64u)) * uv + 0.5f;
  float dither = (noise.SampleLevel(noise_sampler, noise_uv, 0.f) - 0.5f) / 1023.f;
  return float4(pq + dither, 1.f);
}
