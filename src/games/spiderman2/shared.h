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

#define RENODX_PEAK_WHITE_NITS     shader_injection.peak_white_nits
#define RENODX_DIFFUSE_WHITE_NITS  shader_injection.diffuse_white_nits
#define RENODX_GRAPHICS_WHITE_NITS shader_injection.graphics_white_nits
#define RENODX_GAMMA_CORRECTION    shader_injection.gamma_correction

#define RENODX_TONE_MAP_EXPOSURE             shader_injection.exposure
#define RENODX_TONE_MAP_HIGHLIGHTS           shader_injection.highlights
#define RENODX_TONE_MAP_SHADOWS              shader_injection.shadows
#define RENODX_TONE_MAP_CONTRAST             shader_injection.contrast
#define RENODX_TONE_MAP_SATURATION           shader_injection.saturation
#define RENODX_TONE_MAP_HIGHLIGHT_SATURATION shader_injection.highlight_saturation
#define RENODX_TONE_MAP_BLOWOUT              shader_injection.blowout
#define RENODX_TONE_MAP_FLARE                shader_injection.flare

#define TONE_MAP_TYPE                 shader_injection.tone_map_type
#define TONE_MAP_IS_VANILLA_PLUS      (TONE_MAP_TYPE == 1.f)
#define TONE_MAP_ACES_MID_GRAY        shader_injection.aces_mid_gray
#define CUSTOM_NATIVE_CONTRAST_OFFSET shader_injection.native_contrast_offset

#define CUSTOM_BLOOM                shader_injection.bloom
#define CUSTOM_VIGNETTE             shader_injection.vignette
#define CUSTOM_FILM_GRAIN_TYPE      shader_injection.film_grain_type
#define CUSTOM_FILM_GRAIN_STRENGTH  shader_injection.film_grain
#define CUSTOM_SHARPENING_TYPE      shader_injection.sharpening_type
#define CUSTOM_SHARPENING           shader_injection.sharpening
#define CUSTOM_CHROMATIC_ABERRATION shader_injection.chromatic_aberration
#define CUSTOM_RANDOM               shader_injection.random_seed

#include "../../shaders/renodx.hlsl"
#endif

#endif  // SRC_GAMES_SPIDERMAN2_SHARED_H_
