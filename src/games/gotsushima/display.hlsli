#ifndef SRC_GAMES_GOTSUSHIMA_DISPLAY_HLSLI_
#define SRC_GAMES_GOTSUSHIMA_DISPLAY_HLSLI_
#include "./shared.h"

// Neutral native 0x53EBE0F3. The input is Ghost's 10-bit composition
// signal; wide-gamut conversion occurs between the two native rational fits.
float3 NativeLinear(float3 x) {
  return x * (7.54352758e-9f + x * (5.11533290e-5f + x * (1.15099752f + x * (-29.2816963f + x * 601.394653f))))
       / (1.f + x * (-9.46922016f + x * (64.6968460f + x * 83.2235641f)));
}

float3 NativePQ(float3 linear_rgb) {
  float3 z = sqrt(max(0.f, linear_rgb));
  return (0.000487781013f + z * (3.52092052f + z * (8.06964779f + z * 0.162582204f)))
       / (1.f + z * (10.5308475f + z * 7.96455097f));
}

float3 NativeDisplay(float3 code, bool already_bt2020 = false) {
  float3 linear_rgb = NativeLinear(saturate(code));
  if (!already_bt2020) linear_rgb = mul(renodx::color::BT709_TO_BT2020_MAT, linear_rgb);
  return NativePQ(linear_rgb);
}

float TransportScale() {
  return max(1.f, RENODX_PEAK_WHITE_NITS / 1000.f);
}

// Invert the native PQ approximation in its square-root domain. The exact
// ST 2084 EOTF gives a close initial estimate (one native unit ~250 nits).
float3 NitsToNativeLinear(float3 nits) {
  nits = max(nits, 0.f);
  float3 p = renodx::color::pq::Encode(nits, 1.f);
  float3 b = 8.06964779f - p * 7.96455097f;
  float3 c = 3.52092052f - p * 10.5308475f;
  float3 z = sqrt(nits * (1.f / 250.f));
  [unroll] for (uint i = 0; i < 3; ++i) {
    float3 error = 0.000487781013f - p + z * (c + z * (b + z * 0.162582204f));
    z = max(0.f, z - error / max(1e-5f, c + z * (2.f * b + z * (3.f * 0.162582204f))));
  }
  return z * z;
}

float3 NativeCompositionCode(float3 linear_rgb) {
  // Rational inverse of NativeLinear on [0, NativeLinear(1)]. Fitting in
  // fourth-root space resolves the toe to within 0.021 of a UNORM10 step
  // without running a search per pixel. The sqrt factor preserves black.
  float3 s = sqrt(max(0.f, linear_rgb));
  float3 t = sqrt(s);
  return saturate(s * (82.8833879f + t * (131.699479f + t * (13622.9636f + t * (-25878.4198f
                      + t * (23073.359f + t * (81568.5238f + t * 1674.33096f))))))
                  / (1.f + t * (341.310557f + t * (-3658.17031f + t * (65450.0336f
                      + t * (-167567.237f + t * 273437.066f))))));
}

// Ghost's unmodified composition code for opaque white at 203 nits.
static const float NATIVE_UI_WHITE = 0.516561159f;

// Undo Ghost's display fit on the mapped scene so it cancels after HUD blending.
// Keep BT.2020 primaries here: the UNORM target cannot store signed BT.709.
float3 EncodePsychoVComposition(float3 bt2020_nits) {
  float3 nits = max(0.f, bt2020_nits);
  float peak = RENODX_PEAK_WHITE_NITS;
  nits *= peak / max(peak, renodx::math::Max(nits));
  return NativeCompositionCode(NitsToNativeLinear(nits / TransportScale()));
}

// Coverage is 1 for straight RGB. Unpremultiply before changing brightness
// or primaries and restore the original coverage in Ghost's blend space.
float3 ComposeUI(float3 native_code, float coverage) {
  float white = min(RENODX_GRAPHICS_WHITE_NITS, RENODX_PEAK_WHITE_NITS) / TransportScale();
  if (white == 203.f && !TONE_MAP_IS_PSYCHOV) return native_code;
  if (coverage <= 0.f || all(native_code == 0.f)) return 0.f;
  if (white == 203.f && all(native_code == native_code.xxx)) return native_code;

  float3 linear_rgb = mul(renodx::color::BT709_TO_BT2020_MAT, NativeLinear(saturate(native_code / coverage)));
  if (white != 203.f) {
    // The fitted native transfer is nonlinear. Scale the full HUD ramp in
    // display light, including the compensation for peaks above 1,000 nits.
    float3 nits = renodx::color::pq::Decode(NativePQ(linear_rgb), 1.f);
    linear_rgb = NitsToNativeLinear(nits * (white / 203.f));
    if (!TONE_MAP_IS_PSYCHOV) linear_rgb = mul(renodx::color::BT2020_TO_BT709_MAT, linear_rgb);
  }
  return NativeCompositionCode(linear_rgb) * coverage;
}
#endif
