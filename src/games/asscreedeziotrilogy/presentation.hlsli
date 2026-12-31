#ifndef SRC_GAMES_ASSCREEDEZIOTRILOGY_PRESENTATION_HLSLI_
#define SRC_GAMES_ASSCREEDEZIOTRILOGY_PRESENTATION_HLSLI_

#include "./shared.h"

// The scene and covered HUD colors both compensate for the same display
// shoulder that the DX11 proxy applies after native FP16 composition.
float AC2DisplayPeak() {
  return RENODX_PEAK_WHITE_NITS / max(RENODX_DIFFUSE_WHITE_NITS, 1.f);
}

// P3 and BT.2020 both travel in a BT.2020 container. Measure the same
// channel before and after blending, including in external HDR encoders.
float AC2PresentationMaximum(float3 linear_bt709) {
  return renodx::math::Max(RENODX_PSYCHOV_GAMUT_TARGET == 0.f
                               ? linear_bt709 : renodx::color::bt2020::from::BT709(linear_bt709));
}

float3 AC2ExpandForPresentation(float3 linear_bt709) {
  const float peak = AC2DisplayPeak();
  const float knee = min(1.f, peak * 0.5f);
  const float maximum = AC2PresentationMaximum(linear_bt709);
  if (maximum <= knee) return linear_bt709;
  const float distance = maximum - knee;
  // Finite continuation at the endpoint keeps FP16 gamma transport valid.
  const float expanded = knee + distance / max(1.f - distance / (peak - knee), 1e-4f);
  return linear_bt709 * (expanded / maximum);
}

// Invert the display shoulder on the covered source, not on opaque white.
// DX9 multiplies straight RGB by alpha after the shader. Premultiplied RGB
// already includes coverage. The destination stays in the native blend domain.
float3 AC2EncodeOverlay(float3 linear_bt709, float alpha) {
  float coverage = CUSTOM_SOURCE_ALPHA_BLEND != 0.f ? saturate(alpha) : 1.f;
  if (coverage <= 0.f) return 0.f.xxx;
  float3 covered = linear_bt709 * pow(coverage, 2.2f);
  return renodx::draw::EncodeColor(
             AC2ExpandForPresentation(covered), RENODX_SWAP_CHAIN_DECODING)
         / coverage;
}

float3 AC2FitForPresentation(float3 linear_bt709) {
  const float peak = AC2DisplayPeak();
  const float knee = min(1.f, peak * 0.5f);
  const float maximum = AC2PresentationMaximum(linear_bt709);
  if (maximum <= knee) return linear_bt709;
  const float distance = maximum - knee;
  const float fitted = knee + distance * ((peak - knee) / (peak - knee + distance));
  return linear_bt709 * (fitted / maximum);
}

#endif
