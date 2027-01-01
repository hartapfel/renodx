#ifndef SRC_GAMES_ASSCREEDEZIOTRILOGY_SHARED_H_
#define SRC_GAMES_ASSCREEDEZIOTRILOGY_SHARED_H_

// The output bridge and previously built HDR encoders share this marker and
// the presentation offsets in c50-c56. It is independent of the tone mapper.
#define EZIO_INJECTION_VERSION 30.f
struct ShaderInjectData {
  float psychov_cone_bleach;
  float paper_white_nits;
  float peak_white_nits;
  float psychov_hue_clip_point;
  float tone_map_type;
  float tone_map_exposure;
  float highlight_contrast;
  float tone_map_highlights;
  float tone_map_shadows;
  float tone_map_contrast;
  float tone_map_saturation;
  float tone_map_highlight_saturation;
  float tone_map_blowout;
  float tone_map_flare;
  float shadow_contrast;
  float psychov_tone_slope;
  float psychov_adaptation_anchor;
  float psychov_background_anchor;
  float psychov_hue_clip_strength;
  float psychov_gamut_target;
  float psychov_compression;
  float graphics_white_nits;
  float color_filter;
  float source_alpha_blend;
  float injection_version;
  float white_gradient_intensity;
  float video_auto_hdr;
  float psychov_hue_clip_gamut;
};

#ifdef __cplusplus
static_assert(sizeof(ShaderInjectData) == 112);
#else
#if (__SHADER_TARGET_MAJOR == 3)
float4 shader_injection[7] : register(c50);
#else
#if ((__SHADER_TARGET_MAJOR == 5 && __SHADER_TARGET_MINOR >= 1) || __SHADER_TARGET_MAJOR >= 6)
cbuffer shader_injection : register(b13, space50) {
#else
cbuffer shader_injection : register(b13) {
#endif
  ShaderInjectData shader_injection : packoffset(c0);
}
#endif

#if (__SHADER_TARGET_MAJOR == 3)
#define RENODX_PEAK_WHITE_NITS          shader_injection[0].z
#define RENODX_DIFFUSE_WHITE_NITS       min(shader_injection[0].y, RENODX_PEAK_WHITE_NITS)
#define RENODX_GRAPHICS_WHITE_NITS      shader_injection[5].y

#define RENODX_TONE_MAP_TYPE                  shader_injection[1].x
#define RENODX_TONE_MAP_EXPOSURE              shader_injection[1].y
#define RENODX_TONE_MAP_CONTRAST_HIGHLIGHTS   shader_injection[1].z
#define RENODX_TONE_MAP_HIGHLIGHTS            shader_injection[1].w
#define RENODX_TONE_MAP_SHADOWS               shader_injection[2].x
#define RENODX_TONE_MAP_CONTRAST              shader_injection[2].y
#define RENODX_TONE_MAP_SATURATION            shader_injection[2].z
#define RENODX_TONE_MAP_HIGHLIGHT_SATURATION  shader_injection[2].w
#define RENODX_TONE_MAP_BLOWOUT               shader_injection[3].x
#define RENODX_TONE_MAP_FLARE                 shader_injection[3].y
#define RENODX_TONE_MAP_CONTRAST_SHADOWS      shader_injection[3].z
#define RENODX_PSYCHOV_CONE_RESPONSE_EXPONENT shader_injection[3].w
#define RENODX_PSYCHOV_ADAPTATION_ANCHOR      shader_injection[4].x
#define RENODX_PSYCHOV_BACKGROUND_ANCHOR      shader_injection[4].y
#define RENODX_PSYCHOV_CONE_BLEACH            shader_injection[0].x
#define RENODX_PSYCHOV_HUE_CLIP_STRENGTH      shader_injection[4].z
#define RENODX_PSYCHOV_HUE_CLIP_GAMUT         shader_injection[6].w
#define RENODX_PSYCHOV_HUE_CLIP_POINT         shader_injection[0].w
#define RENODX_PSYCHOV_GAMUT_TARGET           shader_injection[4].w
#define RENODX_PSYCHOV_COMPRESSION            shader_injection[5].x

#define CUSTOM_COLOR_FILTER                   shader_injection[5].z
#define CUSTOM_SOURCE_ALPHA_BLEND             shader_injection[5].w
#define CUSTOM_INJECTION_VERSION              shader_injection[6].x
#define CUSTOM_WHITE_GRADIENT_INTENSITY       shader_injection[6].y
#define CUSTOM_VIDEO_AUTO_HDR                 shader_injection[6].z
#else
#define RENODX_PEAK_WHITE_NITS          shader_injection.peak_white_nits
#define RENODX_DIFFUSE_WHITE_NITS       min(shader_injection.paper_white_nits, RENODX_PEAK_WHITE_NITS)
#define RENODX_GRAPHICS_WHITE_NITS      shader_injection.graphics_white_nits

#define RENODX_TONE_MAP_TYPE                  shader_injection.tone_map_type
#define RENODX_TONE_MAP_EXPOSURE              shader_injection.tone_map_exposure
#define RENODX_TONE_MAP_CONTRAST_HIGHLIGHTS   shader_injection.highlight_contrast
#define RENODX_TONE_MAP_HIGHLIGHTS            shader_injection.tone_map_highlights
#define RENODX_TONE_MAP_SHADOWS               shader_injection.tone_map_shadows
#define RENODX_TONE_MAP_CONTRAST              shader_injection.tone_map_contrast
#define RENODX_TONE_MAP_SATURATION            shader_injection.tone_map_saturation
#define RENODX_TONE_MAP_HIGHLIGHT_SATURATION  shader_injection.tone_map_highlight_saturation
#define RENODX_TONE_MAP_BLOWOUT               shader_injection.tone_map_blowout
#define RENODX_TONE_MAP_FLARE                 shader_injection.tone_map_flare
#define RENODX_TONE_MAP_CONTRAST_SHADOWS      shader_injection.shadow_contrast
#define RENODX_PSYCHOV_CONE_RESPONSE_EXPONENT shader_injection.psychov_tone_slope
#define RENODX_PSYCHOV_ADAPTATION_ANCHOR      shader_injection.psychov_adaptation_anchor
#define RENODX_PSYCHOV_BACKGROUND_ANCHOR      shader_injection.psychov_background_anchor
#define RENODX_PSYCHOV_CONE_BLEACH            shader_injection.psychov_cone_bleach
#define RENODX_PSYCHOV_HUE_CLIP_STRENGTH      shader_injection.psychov_hue_clip_strength
#define RENODX_PSYCHOV_HUE_CLIP_GAMUT         shader_injection.psychov_hue_clip_gamut
#define RENODX_PSYCHOV_HUE_CLIP_POINT         shader_injection.psychov_hue_clip_point
#define RENODX_PSYCHOV_GAMUT_TARGET           shader_injection.psychov_gamut_target
#define RENODX_PSYCHOV_COMPRESSION            shader_injection.psychov_compression

#define CUSTOM_COLOR_FILTER                   shader_injection.color_filter
#define CUSTOM_SOURCE_ALPHA_BLEND             shader_injection.source_alpha_blend
#define CUSTOM_INJECTION_VERSION              shader_injection.injection_version
#define CUSTOM_WHITE_GRADIENT_INTENSITY       shader_injection.white_gradient_intensity
#define CUSTOM_VIDEO_AUTO_HDR                 shader_injection.video_auto_hdr
#endif

#define CUSTOM_INJECTION_VALID (CUSTOM_INJECTION_VERSION == EZIO_INJECTION_VERSION)
#define TONE_MAP_IS_PSYCHOV    (CUSTOM_INJECTION_VALID && RENODX_TONE_MAP_TYPE == 1.f \
                                && RENODX_DIFFUSE_WHITE_NITS > 0.f && RENODX_PEAK_WHITE_NITS > 0.f)

// Vanilla and Preset Off share one SDR reference for both scene and UI.
#define RENODX_GAMMA_CORRECTION         renodx::draw::GAMMA_CORRECTION_NONE
#define RENODX_SWAP_CHAIN_OUTPUT_PRESET renodx::draw::SWAP_CHAIN_OUTPUT_PRESET_HDR10
#define RENODX_SWAP_CHAIN_DECODING      (RENODX_TONE_MAP_TYPE == 0.f ? renodx::draw::ENCODING_SRGB : renodx::draw::ENCODING_GAMMA_2_2)
#define RENODX_SWAP_CHAIN_SCALING_NITS  (RENODX_TONE_MAP_TYPE == 0.f ? 203.f : RENODX_DIFFUSE_WHITE_NITS)
#define RENODX_SWAP_CHAIN_CLAMP_NITS    (RENODX_TONE_MAP_TYPE == 0.f ? 203.f : RENODX_PEAK_WHITE_NITS)

#include "../../shaders/renodx.hlsl"
#endif

#endif  // SRC_GAMES_ASSCREEDEZIOTRILOGY_SHARED_H_
