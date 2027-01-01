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
  float psychov_cone_bleach;
  float psychov_compression;
  float psychov_hue_clip_strength;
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
  float psychov_hue_clip_gamut;
  float psychov_hue_clip_point;
};

#ifdef __cplusplus
static_assert(sizeof(ShaderInjectData) == 30 * sizeof(float));
#else
cbuffer shader_injection : register(b13, space50) {
  ShaderInjectData shader_injection : packoffset(c0);
}

#define RENODX_PEAK_WHITE_NITS     shader_injection.peak_white_nits
#define RENODX_DIFFUSE_WHITE_NITS  shader_injection.diffuse_white_nits
#define RENODX_GRAPHICS_WHITE_NITS shader_injection.graphics_white_nits

#define RENODX_TONE_MAP_EXPOSURE             shader_injection.exposure
#define RENODX_TONE_MAP_HIGHLIGHTS           shader_injection.highlights
#define RENODX_TONE_MAP_CONTRAST_HIGHLIGHTS  shader_injection.highlight_contrast
#define RENODX_TONE_MAP_SHADOWS              shader_injection.shadows
#define RENODX_TONE_MAP_CONTRAST_SHADOWS     shader_injection.shadow_contrast
#define RENODX_TONE_MAP_CONTRAST             shader_injection.contrast
#define RENODX_TONE_MAP_SATURATION           shader_injection.saturation
#define RENODX_TONE_MAP_HIGHLIGHT_SATURATION shader_injection.highlight_saturation
#define RENODX_TONE_MAP_BLOWOUT              shader_injection.blowout
#define RENODX_TONE_MAP_FLARE                shader_injection.flare
#define CUSTOM_COLOR_FILTER                  shader_injection.color_filter

#define TONE_MAP_TYPE                         shader_injection.tone_map_type
#define TONE_MAP_TYPE_PSYCHOV                 2.f
#define TONE_MAP_IS_PSYCHOV                   (TONE_MAP_TYPE == TONE_MAP_TYPE_PSYCHOV)
#define RENODX_PSYCHOV_ADAPTATION_ANCHOR      shader_injection.psychov_adaptation_anchor
#define RENODX_PSYCHOV_BACKGROUND_ANCHOR      shader_injection.psychov_background_anchor
#define RENODX_PSYCHOV_CONE_RESPONSE_EXPONENT shader_injection.psychov_tone_slope
#define RENODX_PSYCHOV_CONE_BLEACH            shader_injection.psychov_cone_bleach
#define RENODX_PSYCHOV_COMPRESSION            shader_injection.psychov_compression
#define RENODX_PSYCHOV_HUE_CLIP_STRENGTH      shader_injection.psychov_hue_clip_strength
#define RENODX_PSYCHOV_HUE_CLIP_GAMUT         shader_injection.psychov_hue_clip_gamut
#define RENODX_PSYCHOV_HUE_CLIP_POINT         shader_injection.psychov_hue_clip_point
#define RENODX_PSYCHOV_GAMUT_TARGET           shader_injection.psychov_gamut_target

#define CUSTOM_BLOOM                        shader_injection.bloom_strength
#define CUSTOM_FILM_GRAIN_STRENGTH          shader_injection.film_grain
#define CUSTOM_SHARPENING                   shader_injection.sharpening
#define CUSTOM_CHROMATIC_ABERRATION         shader_injection.chromatic_aberration
#define CUSTOM_RANDOM                       shader_injection.random_seed
#define CUSTOM_POST_EFFECTS_OUTPUT_FALLBACK shader_injection.post_effects_output_fallback

#include "../../shaders/renodx.hlsl"
#endif

#endif  // SRC_GAMES_GOTSUSHIMA_SHARED_H_
