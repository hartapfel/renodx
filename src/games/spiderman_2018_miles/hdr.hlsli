#ifndef SRC_GAMES_SPIDERMAN_2018_MILES_HDR_HLSLI_
#define SRC_GAMES_SPIDERMAN_2018_MILES_HDR_HLSLI_

#include "./shared.h"

static const float HUD_GAMMA = 2.2f;

// A companion dispatch captures the display look whenever the game rebuilds its HDR LUT.
RWStructuredBuffer<float4> game_looks : register(u0, space50);
static const uint LOOK_SIZE = 32u;

uint LookIndex(uint3 p) {
  return p.x + LOOK_SIZE * (p.y + LOOK_SIZE * p.z);
}

// Match the game's trilinear sampling at the texel centers in the buffer.
float4 SampleLook(float3 uvw) {
  float3 p = saturate(uvw) * 31.f;
  uint3 lo = min(uint3(p), 30u);
  float3 f = p - lo;
  uint i = LookIndex(lo);
  float4 z0 = lerp(lerp(game_looks[i], game_looks[i + 1u], f.x),
                   lerp(game_looks[i + 32u], game_looks[i + 33u], f.x), f.y);
  i += 1024u;
  float4 z1 = lerp(lerp(game_looks[i], game_looks[i + 1u], f.x),
                   lerp(game_looks[i + 32u], game_looks[i + 33u], f.x), f.y);
  return lerp(z0, z1, f.z);
}

// Authored display LUTs operate on sRGB code values. The native highlight
// extension preserves luminance when a look darkens the edge of the cube.
float3 ApplyDisplayLook(float3 code, float4 look) {
  const float3 luma = float3(0.2126f, 0.7152f, 0.0722f);
  float y0 = dot(saturate(code), luma);
  float y1 = max(0.f, dot(look.rgb, luma));
  float preserve = y1 > 0.f ? max(1.f, (y0 + 0.02f) / (y1 + 0.02f)) : 1.f;
  code = look.rgb * max(code, 1.f) * lerp(preserve, 1.f, smoothstep(0.f, 1.f, 4.f * pow(y1, 2.4f)));
  return look.a != 0.f ? dot(code, luma).xxx : code;
}

float3 SceneNits(float3 scene) {
  renodx::color::grade::Config grade = renodx::color::grade::config::Create(
      shader_injection.exposure, shader_injection.highlights, shader_injection.shadows,
      shader_injection.contrast, shader_injection.flare, shader_injection.saturation,
      shader_injection.blowout, 0.f, 0.f, 0.f, 1.f - shader_injection.highlight_saturation);
  scene = renodx::color::grade::config::ApplyUserColorGrading(scene, grade);
  renodx::tonemap::Config aces = renodx::tonemap::config::Create(
      renodx::tonemap::config::type::ACES, shader_injection.peak_white_nits,
      shader_injection.diffuse_white_nits, shader_injection.gamma_correction);
  aces.mid_gray_value = shader_injection.aces_mid_gray;
  float3 display = renodx::tonemap::config::ApplyACES(scene, aces);

  float3 code = renodx::color::srgb::Encode(max(0.f, display));
  float3 bounded = saturate(code);
  float4 look = SampleLook(bounded);
  // A tinted black texel can pin a channel above black throughout the toe.
  // Keep the neutral pedestal. Treat offsets above two sRGB LUT intervals
  // progressively as an authored tint and leave four or more untouched.
  float3 black = max(0.f, game_looks[0].rgb);
  float3 tint = black - renodx::math::Min(black);
  const float step_size = 1.f / (LOOK_SIZE - 1.f);
  float chroma = renodx::math::Max(tint);
  float width = min(2.f * chroma, 4.f * step_size);
  float level = renodx::math::Max(bounded);
  if (level < width) {
    float strength = 1.f - smoothstep(2.f * step_size, 4.f * step_size, chroma);
    look.rgb -= min(tint, max(0.f, look.rgb - bounded)) * strength * (1.f - smoothstep(0.f, width, level));
  }
  code = ApplyDisplayLook(code, look);
  // Decode the display codes once using the selected EOTF.
  float gamma = shader_injection.gamma_correction == 1.f ? 2.2f : 2.4f;
  display = shader_injection.gamma_correction == 0.f
                ? renodx::color::srgb::DecodeSafe(code)
                : renodx::color::gamma::DecodeSafe(code, gamma);
  return display * shader_injection.diffuse_white_nits;
}

float3 EncodeSceneOutput(float3 bt709_nits, bool for_fsr) {
  float3 bt2020_nits = clamp(mul(renodx::color::BT709_TO_BT2020_MAT, bt709_nits), 0.f, shader_injection.peak_white_nits);
  if (for_fsr) {
    // FSR interpolates a 10-bit code-value buffer and calls the UI merge on each output frame.
    return renodx::color::gamma::Encode(bt2020_nits / shader_injection.peak_white_nits, HUD_GAMMA);
  }
  return renodx::color::pq::Encode(bt2020_nits, 1.f);
}

#endif
