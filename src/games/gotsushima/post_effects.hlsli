#ifndef SRC_GAMES_GOTSUSHIMA_POST_EFFECTS_HLSLI_
#define SRC_GAMES_GOTSUSHIMA_POST_EFFECTS_HLSLI_

#include "./display.hlsli"

// After reconstruction the texture holds Ghost's nonlinear composition codes
// in BT.2020. Work in absolute display light and preserve exact black taps.
float3 DecodeSceneNits(float3 code) {
  return select(code > 0.f, renodx::color::pq::Decode(NativeDisplay(code, true), 1.f) * TransportScale(), 0.f);
}

float3 LoadSceneNits(Texture2D<float4> scene, int2 pixel, int2 last) {
  return DecodeSceneNits(scene.Load(int3(clamp(pixel, 0, last), 0)).rgb);
}

float SceneLuma(float3 nits) {
  return renodx::color::y::from::BT2020(nits) / (125.f * min(RENODX_DIFFUSE_WHITE_NITS, RENODX_PEAK_WHITE_NITS));
}

// Lilium's luminance RCAS, as in RenoDX Nioh 3. The normalization point is
// 125 scene whites. Guard black and constant neighborhoods before division.
float3 SharpenScene(float3 center, float b, float d, float f, float h) {
  float e = SceneLuma(center);
  if (e <= 0.f) return center;
  float ring_min = min(min(b, d), min(f, h));
  float ring_max = max(max(b, d), max(f, h));
  float range = max(ring_max, e) - min(ring_min, e);
  if (range <= 0.f || ring_max <= 0.f || ring_min >= 1.f) return center;

  float limited_max = min(ring_max, 0.99f);
  float hit_min = ring_min / (4.f * limited_max);
  float hit_max = (1.f - limited_max) / (4.f * ring_min - 4.f);
  float lobe = clamp(max(-hit_min, hit_max), -0.1875f, 0.f) * CUSTOM_SHARPENING;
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
  float2 weight = frac(position);
  float3 tl = LoadSceneNits(scene, low, last);
  float3 tr = LoadSceneNits(scene, low + int2(1, 0), last);
  float3 bl = LoadSceneNits(scene, low + int2(0, 1), last);
  float3 br = LoadSceneNits(scene, low + int2(1, 1), last);
  [branch] if (CUSTOM_SHARPENING > 0.f) {
    // The four crosses share their center texels. Only the eight outer
    // neighbors need additional loads, even at a clamped image edge.
    float4 y = float4(SceneLuma(tl), SceneLuma(tr), SceneLuma(bl), SceneLuma(br));
    tl = SharpenScene(tl, SceneLuma(LoadSceneNits(scene, low + int2(0, -1), last)),
                      SceneLuma(LoadSceneNits(scene, low + int2(-1, 0), last)), y.y, y.z);
    tr = SharpenScene(tr, SceneLuma(LoadSceneNits(scene, low + int2(1, -1), last)),
                      y.x, SceneLuma(LoadSceneNits(scene, low + int2(2, 0), last)), y.w);
    bl = SharpenScene(bl, y.x, SceneLuma(LoadSceneNits(scene, low + int2(-1, 1), last)),
                      y.w, SceneLuma(LoadSceneNits(scene, low + int2(0, 2), last)));
    br = SharpenScene(br, y.y, y.z, SceneLuma(LoadSceneNits(scene, low + int2(2, 1), last)),
                      SceneLuma(LoadSceneNits(scene, low + int2(1, 2), last)));
  }
  return renodx::color::bt709::from::BT2020(lerp(lerp(tl, tr, weight.x), lerp(bl, br, weight.x), weight.y));
}

float4 GhostApplyPostUpscaleEffects(Texture2D<float4> scene, uint2 pixel) {
  float4 original = scene.Load(int3(pixel, 0));
  if (TONE_MAP_TYPE != TONE_MAP_TYPE_PSYCHOV) return original;
  uint width, height;
  scene.GetDimensions(width, height);
  int2 last = int2(width, height) - 1;
  float2 uv = (float2(pixel) + 0.5f) / float2(width, height);

  // Ghost's original RenoDX fringe model. Keep the central 70% clear.
  // Disperse red and green relative to blue in linear BT.709, retaining
  // signed excursions when returning to the wide-gamut composition target.
  float2 screen = uv * 2.f - 1.f;
  float2 fringe = sign(screen) * saturate((abs(screen) - 0.7f) / 0.3f);
  bool disperse = CUSTOM_CHROMATIC_ABERRATION > 0.f && any(fringe != 0.f);
  if (!disperse && CUSTOM_SHARPENING <= 0.f && CUSTOM_FILM_GRAIN_STRENGTH <= 0.f) return original;

  float3 color = DecodeSceneNits(original.rgb);
  [branch] if (CUSTOM_SHARPENING > 0.f) {
    color = SharpenScene(color,
                         SceneLuma(LoadSceneNits(scene, int2(pixel) + int2(0, -1), last)),
                         SceneLuma(LoadSceneNits(scene, int2(pixel) + int2(-1, 0), last)),
                         SceneLuma(LoadSceneNits(scene, int2(pixel) + int2(1, 0), last)),
                         SceneLuma(LoadSceneNits(scene, int2(pixel) + int2(0, 1), last)));
  }
  [branch] if (disperse) {
    float2 offset = fringe * float2(width, height) * (0.5f * 0.01f * 0.007f * CUSTOM_CHROMATIC_ABERRATION);
    float red = SampleFringe(scene, float2(pixel) - offset * 147.f, last).r;
    float green = SampleFringe(scene, float2(pixel) - offset * 85.f, last).g;
    float2 delta = float2(red, green) - renodx::color::bt709::from::BT2020(color).rg;
    color = max(0.f, color + renodx::color::bt2020::from::BT709(float3(delta, 0.f)));
  }
  if (CUSTOM_FILM_GRAIN_STRENGTH > 0.f) {
    color = renodx::effects::ApplyFilmGrain(
        color, uv, CUSTOM_RANDOM, CUSTOM_FILM_GRAIN_STRENGTH * 0.03f,
        min(RENODX_DIFFUSE_WHITE_NITS, RENODX_PEAK_WHITE_NITS),
        false, renodx::color::BT2020_TO_XYZ_MAT);
  }
  return float4(EncodePsychoVComposition(color), original.a);
}

#endif
