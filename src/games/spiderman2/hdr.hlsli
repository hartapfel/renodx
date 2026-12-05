#ifndef SRC_GAMES_SPIDERMAN2_HDR_HLSLI_
#define SRC_GAMES_SPIDERMAN2_HDR_HLSLI_

#include "./shared.h"

static const float SDR_DISPLAY_GAMMA = 2.35f;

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
  float y1 = dot(look.rgb, luma);
  float preserve = max(1.f, (y0 + 0.02f) / (y1 + 0.02f));
  code = look.rgb * max(code, 1.f) * lerp(preserve, 1.f, smoothstep(0.f, 1.f, 4.f * pow(y1, 2.4f)));
  return look.a != 0.f ? dot(code, luma).xxx : code;
}

float3 SceneNits(float3 scene) {
  // The input shaper spans -10 to +8 stops. Interpolate the log gain so a
  // neutral game grade also passes zero and out-of-range highlights exactly.
  float3 coords = (log2(max(scene, exp2(-10.f))) + 10.f) / 18.f;
  float3 graded_scene = max(0.f, (scene + exp2(-10.f)) * exp2(SampleLook(coords, 0u).rgb) - exp2(-10.f));
  renodx::color::grade::Config grade = renodx::color::grade::config::Create(
      shader_injection.exposure, shader_injection.highlights, shader_injection.shadows,
      shader_injection.contrast, shader_injection.flare, shader_injection.saturation,
      shader_injection.blowout, 0.f, 0.f, 0.f, 1.f - shader_injection.highlight_saturation);
  graded_scene = renodx::color::grade::config::ApplyUserColorGrading(graded_scene, grade);
  // ApplyACES uses fixed gamma presets. Precompensate both ODT endpoints
  // for this game's selected EOTF before applying the standard ACES transform.
  float gamma = shader_injection.gamma_correction == 1.f ? 2.2f : SDR_DISPLAY_GAMMA;
  float2 limits = float2(0.0001f, shader_injection.peak_white_nits) / shader_injection.diffuse_white_nits;
  if (shader_injection.gamma_correction != 0.f) {
    limits = renodx::color::correct::Gamma(limits, true, gamma);
  }
  float mid_gray_scale = shader_injection.aces_mid_gray / 0.10f;
  limits = (limits / mid_gray_scale) * 48.f;
  float3 display = renodx::tonemap::aces::RGCAndRRTAndODT(graded_scene, limits.x, limits.y) / 48.f * mid_gray_scale;

  float3 code = renodx::color::srgb::Encode(max(0.f, display));
  code = ApplyDisplayLook(code, SampleLook(saturate(code), DISPLAY_LOOK));
  display = renodx::color::srgb::Decode(code);
  if (shader_injection.gamma_correction != 0.f) {
    display = renodx::color::correct::GammaSafe(display, false, gamma);
  }
  return display * shader_injection.diffuse_white_nits;
}

float3 EncodeHDR10(float3 bt709_nits) {
  float3 bt2020 = max(0.f, mul(renodx::color::BT709_TO_BT2020_MAT, bt709_nits));
  return renodx::color::pq::Encode(min(bt2020, shader_injection.peak_white_nits), 1.f);
}

float VignetteGain(float native_gain, float hdr_gamma) {
  if (hdr_gamma == 0.f || shader_injection.vignette == 1.f) return native_gain;
  return saturate(1.f - (1.f - native_gain) * shader_injection.vignette);
}

bool UsePerceptualGrain(float hdr_gamma) {
  return hdr_gamma != 0.f && shader_injection.film_grain_type != 0.f;
}

void WriteHDROutputs(float3 scene, float4 overlay, float mask, float4 fade,
                     uint2 pixel, bool write_hudless,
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
  float3 encoded = renodx::color::gamma::EncodeSafe(scene_nits / ui_white, SDR_DISPLAY_GAMMA);
  float3 composite = mask * (encoded * (1.f - overlay.a) + overlay.rgb);
  composite = lerp(composite, fade.rgb, fade.a);
  output[pixel] = float4(EncodeHDR10(renodx::color::gamma::DecodeSafe(composite, SDR_DISPLAY_GAMMA) * ui_white), 1.f);
  if (write_hudless) {
    float3 faded = lerp(encoded, fade.rgb, fade.a);
    hudless[pixel] = float4(EncodeHDR10(renodx::color::gamma::DecodeSafe(faded, SDR_DISPLAY_GAMMA) * ui_white), 1.f);
  }
}
#endif
