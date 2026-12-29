#ifndef SRC_GAMES_GOTSUSHIMA_SHARED_H_
#define SRC_GAMES_GOTSUSHIMA_SHARED_H_

struct ShaderInjectData {
  float tone_map_type;
  float peak_white_nits;
  float diffuse_white_nits;
  float graphics_white_nits;
  float exposure;
  float highlights;
  float shadows;
  float contrast;
  float saturation;
  float highlight_saturation;
  float blowout;
  float flare;
  float psychov_adaptation_anchor;
  float psychov_background_anchor;
  float psychov_tone_slope;
  float psychov_purity;
  float psychov_compression;
  float psychov_fit_mode;
  float psychov_gamut_target;
  float highlight_contrast;
  float shadow_contrast;
  float color_filter;
  float bloom_strength;
  float sharpening;
  float chromatic_aberration;
  float film_grain;
  float random_seed;
  // Set per output draw only when the HUD has not consumed the scene.
  float post_effects_output_fallback;
};

#ifdef __cplusplus
static_assert(sizeof(ShaderInjectData) == 28 * sizeof(float));
#else
cbuffer shader_injection : register(b13, space50) {
  ShaderInjectData shader_injection : packoffset(c0);
}
#include "../../shaders/renodx.hlsl"
#endif

#endif  // SRC_GAMES_GOTSUSHIMA_SHARED_H_
