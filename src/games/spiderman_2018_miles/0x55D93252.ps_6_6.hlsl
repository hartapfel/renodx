#include "./hdr.hlsli"

Texture2D<float4> scene_buffer : register(t0);
Texture2D<float4> ui_buffer : register(t1);
SamplerState point_sampler : register(s0);

cbuffer Constants : register(b0) {
  float2 scene_scale;
  float2 ui_scale;
  float2 ui_offset;
  float2 native_gamma;
  int interpolated;
  int is_hdr;
  float2 hdr_values;
};

float4 main(noperspective float4 position : SV_Position, float2 uv : TEXCOORD0) : SV_Target {
  float3 scene = scene_buffer.SampleLevel(point_sampler, uv * scene_scale, 0.f).rgb;
  float4 ui = ui_buffer.SampleLevel(point_sampler, uv * ui_scale + ui_offset, 0.f);
  if (!is_hdr || hdr_values.x <= 0.f) {
    float3 code = scene * (1.f - ui.a) + ui.rgb;
    if (!is_hdr) code = saturate(pow(code, native_gamma.y) * native_gamma.x);
    return float4(code, 1.f);
  }

  float3 bt2020_nits = renodx::color::gamma::Decode(scene, HUD_GAMMA) * shader_injection.peak_white_nits;
  if (ui.a == 0.f && all(ui.rgb == 0.f)) return float4(renodx::color::pq::Encode(bt2020_nits, 1.f), 1.f);
  float3 scene_code = renodx::color::gamma::EncodeSafe(
      mul(renodx::color::BT2020_TO_BT709_MAT, bt2020_nits) / shader_injection.graphics_white_nits, HUD_GAMMA);
  float3 composite = scene_code * (1.f - ui.a) + ui.rgb;
  float3 nits = renodx::color::gamma::DecodeSafe(composite, HUD_GAMMA) * shader_injection.graphics_white_nits;
  return float4(EncodeSceneOutput(nits, false), 1.f);
}
