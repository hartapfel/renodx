#ifndef SRC_GAMES_SPIDERMAN2_SHARED_H_
#define SRC_GAMES_SPIDERMAN2_SHARED_H_

struct ShaderInjectData {
  float tone_map_type;
  float peak_white_nits;
  float diffuse_white_nits;
  float graphics_white_nits;
  float gamma_correction;
  float exposure;
  float highlights;
  float shadows;
  float contrast;
  float saturation;
  float highlight_saturation;
  float blowout;
  float flare;
  float native_contrast_offset;
  float aces_mid_gray;
  float bloom;
  float vignette;
  float film_grain_type;
  float film_grain;
  float sharpening_type;
  float sharpening;
  float random_seed;
  float chromatic_aberration;
};

#ifndef __cplusplus
cbuffer shader_injection : register(b13, space50) {
  ShaderInjectData shader_injection : packoffset(c0);
}
#include "../../shaders/renodx.hlsl"
#endif

#endif  // SRC_GAMES_SPIDERMAN2_SHARED_H_
