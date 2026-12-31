#include "./presentation.hlsli"

// Identical native video shader in AC2, Brotherhood and Revelations.
float4 consts : register(c0);
sampler2D tex0 : register(s0);

float4 main(float2 texcoord : TEXCOORD) : COLOR {
  float3 color = tex2D(tex0, texcoord).rgb;
  if (TONE_MAP_IS_PSYCHOV && CUSTOM_VIDEO_AUTO_HDR == 1.f) {
    // BT.2446A takes linear SDR, with a BT.1886 (gamma 2.4) reference.
    // Brightness adjusts the inverse curve while its endpoint stays at peak.
    const float video_peak = RENODX_PEAK_WHITE_NITS * (203.f / RENODX_DIFFUSE_WHITE_NITS);
    color = renodx::tonemap::inverse::bt2446a::BT709(
                renodx::color::gamma::Decode(saturate(color), 2.4f), 100.f, video_peak)
            * (AC2DisplayPeak() / video_peak);
    if (RENODX_PSYCHOV_GAMUT_TARGET != 1.f) {
      // BT.2446A targets BT.2020. Fit narrower targets in their own primaries.
      float y = renodx::color::y::from::BT709(color);
      bool p3 = RENODX_PSYCHOV_GAMUT_TARGET == 3.f;
      if (p3) color = mul(renodx::color::BT709_TO_DISPLAYP3_MAT, color);
      color = max(renodx::color::correct::GamutCompress(color, y), 0.f);
      color *= min(1.f, AC2DisplayPeak() / max(renodx::math::Max(color), 1e-6f));
      if (p3) color = mul(renodx::color::DISPLAYP3_TO_BT709_MAT, color);
    }
    color = AC2EncodeOverlay(color, consts.w);
  }
  // Video texture alpha is unused; c0.w owns the game's fades.
  return float4(color, consts.w);
}
