#ifndef SRC_GAMES_GOTSUSHIMA_POST_EFFECTS_HLSLI_
#define SRC_GAMES_GOTSUSHIMA_POST_EFFECTS_HLSLI_

#include "./display.hlsli"

// After reconstruction the texture holds Ghost's nonlinear composition codes
// in BT.2020. Work in absolute display light and preserve exact black taps.
float3 LoadSceneNits(Texture2D<float4> scene, int2 pixel, int2 last) {
  float3 code = scene.Load(int3(clamp(pixel, 0, last), 0)).rgb;
  return select(code > 0.f, renodx::color::pq::Decode(NativeDisplay(code, true), 1.f) * TransportScale(), 0.f);
}

// Lilium's luminance RCAS, as in RenoDX Nioh 3. The normalization point is
// 125 scene whites. Guard black and constant neighborhoods before division.
float3 SharpenScene(Texture2D<float4> scene, int2 pixel, int2 last) {
  float3 center = LoadSceneNits(scene, pixel, last);
  if (shader_injection.sharpening <= 0.f) return center;
  float normalization = 125.f * min(shader_injection.diffuse_white_nits, shader_injection.peak_white_nits);
  float e = renodx::color::y::from::BT2020(center) / normalization;
  if (e <= 0.f) return center;
  float b = renodx::color::y::from::BT2020(LoadSceneNits(scene, pixel + int2(0, -1), last)) / normalization;
  float d = renodx::color::y::from::BT2020(LoadSceneNits(scene, pixel + int2(-1, 0), last)) / normalization;
  float f = renodx::color::y::from::BT2020(LoadSceneNits(scene, pixel + int2(1, 0), last)) / normalization;
  float h = renodx::color::y::from::BT2020(LoadSceneNits(scene, pixel + int2(0, 1), last)) / normalization;
  float ring_min = min(min(b, d), min(f, h));
  float ring_max = max(max(b, d), max(f, h));
  float range = max(ring_max, e) - min(ring_min, e);
  if (range <= 0.f || ring_max <= 0.f || ring_min >= 1.f) return center;

  float limited_max = min(ring_max, 0.99f);
  float hit_min = ring_min / (4.f * limited_max);
  float hit_max = (1.f - limited_max) / (4.f * ring_min - 4.f);
  float lobe = clamp(max(-hit_min, hit_max), -0.1875f, 0.f) * shader_injection.sharpening;
  float sum = b + d + f + h;
  float noise = saturate(abs(0.25f * sum - e) / range);
  lobe *= 1.f - 0.5f * noise;
  float sharpened = (sum * lobe + e) / (4.f * lobe + 1.f);
  return center * clamp(sharpened / e, 0.f, 4.f);
}

// Evaluate RCAS at each texel before interpolating a displaced channel.
float3 SampleFringe(Texture2D<float4> scene, float2 position, int2 last) {
  position = clamp(position, 0.f, float2(last));
  int2 low = int2(position);
  int2 high = min(low + 1, last);
  float2 weight = frac(position);
  return renodx::color::bt709::from::BT2020(lerp(
      lerp(SharpenScene(scene, low, last), SharpenScene(scene, int2(high.x, low.y), last), weight.x),
      lerp(SharpenScene(scene, int2(low.x, high.y), last), SharpenScene(scene, high, last), weight.x),
      weight.y));
}

float4 GhostApplyPostUpscaleEffects(Texture2D<float4> scene, uint2 pixel) {
  float4 original = scene.Load(int3(pixel, 0));
  if (shader_injection.tone_map_type != 2.f) return original;
  uint width, height;
  scene.GetDimensions(width, height);
  int2 last = int2(width, height) - 1;
  float2 uv = (float2(pixel) + 0.5f) / float2(width, height);
  float3 color = SharpenScene(scene, int2(pixel), last);

  // Ghost's original RenoDX fringe model. Keep the central 70% clear.
  // Disperse red and green relative to blue in linear BT.709, retaining
  // signed excursions when returning to the wide-gamut composition target.
  float2 screen = uv * 2.f - 1.f;
  float2 fringe = sign(screen) * saturate((abs(screen) - 0.7f) / 0.3f);
  [branch] if (shader_injection.chromatic_aberration > 0.f && any(fringe != 0.f)) {
    float2 offset = fringe * float2(width, height) * (0.5f * 0.01f * 0.007f * shader_injection.chromatic_aberration);
    float red = SampleFringe(scene, float2(pixel) - offset * 147.f, last).r;
    float green = SampleFringe(scene, float2(pixel) - offset * 85.f, last).g;
    float2 delta = float2(red, green) - renodx::color::bt709::from::BT2020(color).rg;
    color = max(0.f, color + renodx::color::bt2020::from::BT709(float3(delta, 0.f)));
  } else if (shader_injection.sharpening <= 0.f && shader_injection.film_grain <= 0.f) {
    return original;
  }
  if (shader_injection.film_grain > 0.f) {
    color = renodx::effects::ApplyFilmGrain(
        color, uv, shader_injection.random_seed, shader_injection.film_grain * 0.03f,
        min(shader_injection.diffuse_white_nits, shader_injection.peak_white_nits),
        false, renodx::color::BT2020_TO_XYZ_MAT);
  }
  return float4(EncodePsychoVComposition(color), original.a);
}

#endif
