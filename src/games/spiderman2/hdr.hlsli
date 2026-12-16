#ifndef SRC_GAMES_SPIDERMAN2_HDR_HLSLI_
#define SRC_GAMES_SPIDERMAN2_HDR_HLSLI_

#include "./shared.h"

static const float HUD_GAMMA = 2.2f;

// Two 32-cubes share a root UAV. The HDR LUT builder updates them alongside
// the game LUT. The first cube contains the authored scene grade in log space,
// the second the blended display-referred color correction in sRGB.
RWStructuredBuffer<float4> game_looks : register(u0, space50);
static const uint LOOK_SIZE = 32u;
static const uint DISPLAY_LOOK = LOOK_SIZE * LOOK_SIZE * LOOK_SIZE;

uint LookIndex(uint3 p) {
  return p.x + LOOK_SIZE * (p.y + LOOK_SIZE * p.z);
}

// Match the game's trilinear sampling at the texel centers in the buffer.
float4 SampleLook(float3 uvw, uint offset) {
  float3 p = saturate(uvw) * 31.f;
  uint3 lo = min(uint3(p), 30u);
  float3 f = p - lo;
  uint i = offset + LookIndex(lo);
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
  // Below the first log sample, interpolate from zero to the decoded edge.
  // A fixed log offset here would lift or clip channels with non-unit gain.
  const float first = exp2(-10.f);
  scene = max(0.f, scene);
  float3 coords = (log2(max(scene, first)) + 10.f) / 18.f;
  float3 offset = min(scene, first);
  float3 graded_scene = max(0.f, (scene + offset) * exp2(SampleLook(coords, 0u).rgb) - offset);
  renodx::color::grade::Config grade = renodx::color::grade::config::Create(
      shader_injection.exposure, shader_injection.highlights, shader_injection.shadows,
      shader_injection.contrast, shader_injection.flare, shader_injection.saturation,
      shader_injection.blowout, 0.f, 0.f, 0.f, 1.f - shader_injection.highlight_saturation);
  graded_scene = renodx::color::grade::config::ApplyUserColorGrading(graded_scene, grade);
  renodx::tonemap::Config aces = renodx::tonemap::config::Create(
      renodx::tonemap::config::type::ACES, shader_injection.peak_white_nits,
      shader_injection.diffuse_white_nits, shader_injection.gamma_correction);
  aces.mid_gray_value = shader_injection.aces_mid_gray;
  float3 display = renodx::tonemap::config::ApplyACES(graded_scene, aces);

  float3 code = renodx::color::srgb::Encode(max(0.f, display));
  float3 bounded = saturate(code);
  float4 look = SampleLook(bounded, DISPLAY_LOOK);
  // A tinted black texel can pin a channel above black throughout the toe.
  // Keep the neutral pedestal. Treat offsets above two sRGB LUT intervals
  // progressively as an authored tint and leave four or more untouched.
  float3 black = max(0.f, game_looks[DISPLAY_LOOK].rgb);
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

float VignetteGain(float native_gain, bool hdr_effects) {
  if (!hdr_effects || shader_injection.vignette == 1.f) return native_gain;
  return saturate(1.f - (1.f - native_gain) * shader_injection.vignette);
}

bool UsePerceptualGrain(bool hdr_effects) {
  return hdr_effects && shader_injection.film_grain_type != 0.f;
}

void WriteHDROutputs(float3 scene, float4 overlay, float mask, float4 fade,
                     uint2 pixel, bool write_hudless, bool for_fsr,
                     RWTexture2D<float4> output, RWTexture2D<float4> hudless) {
  float3 scene_nits = SceneNits(scene);
  if (shader_injection.film_grain_type != 0.f && shader_injection.film_grain > 0.f) {
    float3 hash = renodx::random::Hash33(float3(pixel, shader_injection.random_seed * 8192.f));
    scene_nits = renodx::effects::ApplyFilmGrain(scene_nits, hash.xy, hash.z,
                                                shader_injection.film_grain * 0.03f,
                                                shader_injection.diffuse_white_nits);
  }
  float ui_white = shader_injection.graphics_white_nits;
  // The UNORM HUD stores premultiplied SDR code values. Composite in code
  // space as the SDR game does, then apply the target display EOTF.
  float3 encoded = renodx::color::gamma::EncodeSafe(scene_nits / ui_white, HUD_GAMMA);
  float3 composite = mask * (encoded * (1.f - overlay.a) + overlay.rgb);
  composite = lerp(composite, fade.rgb, fade.a);
  output[pixel] = float4(EncodeSceneOutput(renodx::color::gamma::DecodeSafe(composite, HUD_GAMMA) * ui_white, for_fsr), 1.f);
  if (write_hudless) {
    float3 faded = lerp(encoded, fade.rgb, fade.a);
    hudless[pixel] = float4(EncodeSceneOutput(renodx::color::gamma::DecodeSafe(faded, HUD_GAMMA) * ui_white, for_fsr), 1.f);
  }
}
#endif
