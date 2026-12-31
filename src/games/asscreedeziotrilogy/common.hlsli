#ifndef SRC_GAMES_ASSCREEDEZIOTRILOGY_COMMON_HLSLI_
#define SRC_GAMES_ASSCREEDEZIOTRILOGY_COMMON_HLSLI_

#include "./presentation.hlsli"
// SM3 converts asfloat(0xff800000u) to a large positive number. In the
// smooth fit a zero channel must contribute zero pressure, i.e. log(0).
// The other literal is a NaN in the disabled human-conditioning diagnostic.
#if __SHADER_TARGET_MAJOR == 3
#define asfloat(bits) ((bits) == 0xff800000u ? -1e30f : 0.f)
#endif
#include "../../shaders/tonemap/psychov/test35.hlsl"
#if __SHADER_TARGET_MAJOR == 3
#undef asfloat
#endif

// SM3 hardware filtering quantizes the fraction, which becomes visible
// when restoring the HDR scale. Interpolate the eight native texels explicitly.
float3 AC2SampleLUT(sampler3D lut, float3 linear_color, float3 scale, float3 offset) {
  float3 position = clamp((renodx::color::srgb::Encode(linear_color) * scale + offset) * 16.f - 0.5f, 0.f, 15.f);
  float3 low = floor(position);
  float3 f = frac(position);
  // Exact binary texel centers in the 16^3 native texture.
  float3 lo = (low + 0.5f) / 16.f;
  float3 hi = (min(low + 1.f, 15.f) + 0.5f) / 16.f;
  float3 c000 = tex3Dlod(lut, float4(lo, 0.f)).rgb;
  float3 c100 = tex3Dlod(lut, float4(hi.x, lo.yz, 0.f)).rgb;
  float3 c010 = tex3Dlod(lut, float4(lo.x, hi.y, lo.z, 0.f)).rgb;
  float3 c110 = tex3Dlod(lut, float4(hi.xy, lo.z, 0.f)).rgb;
  float3 c001 = tex3Dlod(lut, float4(lo.xy, hi.z, 0.f)).rgb;
  float3 c101 = tex3Dlod(lut, float4(hi.x, lo.y, hi.z, 0.f)).rgb;
  float3 c011 = tex3Dlod(lut, float4(lo.x, hi.yz, 0.f)).rgb;
  float3 c111 = tex3Dlod(lut, float4(hi, 0.f)).rgb;
  return renodx::color::srgb::Decode(lerp(
      lerp(lerp(c000, c100, f.x), lerp(c010, c110, f.x), f.y),
      lerp(lerp(c001, c101, f.x), lerp(c011, c111, f.x), f.y), f.z));
}

float3 AC2GradeHDR(float3 linear_bt709, sampler3D lut, float3 coordinate_scale, float3 coordinate_offset) {
  // Bound only the lookup. The native 16³ grade expects sRGB on both sides.
  float minimum = renodx::math::Min(linear_bt709);
  float y = renodx::color::y::from::BT709(linear_bt709);
  if (minimum < 0.f) {
    if (y <= 0.f) return 0.f;
    linear_bt709 = (linear_bt709 - minimum) * (y / (y - minimum));
  }

  // Ghost's anchored C-infinity shoulder keeps the LUT exact through gray.
  // Undo it in linear light, before applying the observer response.
  const float anchor = 0.18f;
  float maximum = renodx::math::Max(linear_bt709);
  float scale = 1.f;
  if (maximum > anchor) {
    float range = 1.f - anchor;
    float distance = maximum - anchor;
    float weight = exp2(-range / (1.5f * distance));
    scale = (anchor + range * distance / (distance * weight + range)) / maximum;
  }
  float3 graded = AC2SampleLUT(lut, linear_bt709 * scale, coordinate_scale, coordinate_offset);
  [branch]
  if (minimum < 0.f) {
    // Restore signed excursions along the LUT's own chroma direction.
    // An identity LUT restores the input and a monochrome LUT stays gray.
    float3 gray = AC2SampleLUT(lut, (y * scale).xxx, coordinate_scale, coordinate_offset);
    graded += (graded - gray) * (-minimum / y);
  }
  return graded / scale;
}

// Anchored contrast, using PsychoV-35's own cone basis.
// The separate curves flatten at the anchor and leave the opposite range alone.
float3 ApplySplitContrast(float3 exposed_bt709) {
  float3 anchor = renodx::tonemap::psychov::PSYCHO35_D65_WHITE_LMS * RENODX_PSYCHOV_ADAPTATION_ANCHOR;
  float3 cones = mul(renodx::tonemap::psychov::PSYCHO35_BT709_TO_LMS_MAT, exposed_bt709);
  float3 level = abs(cones) / anchor;
  if (RENODX_TONE_MAP_CONTRAST_HIGHLIGHTS != 1.f) {
    float3 distance = max(level - 1.f, 0.f);
    float3 squared = distance * distance;
    float3 flat = (1.f + squared) * exp2(-1.f / max(squared, 1e-12f));
    level = min(level, 1.f) + distance * pow(1.f + flat, 0.5f * (RENODX_TONE_MAP_CONTRAST_HIGHLIGHTS - 1.f));
  }
  if (RENODX_TONE_MAP_CONTRAST_SHADOWS != 1.f) {
    float3 distance = saturate(1.f - level);
    float3 squared = distance * distance;
    float3 flat = squared * distance * exp2(1.f - 1.f / max(squared, 1e-12f));
    level *= pow(1.f + flat, 1.f - RENODX_TONE_MAP_CONTRAST_SHADOWS);
  }
  return mul(renodx::tonemap::psychov::PSYCHO35_LMS_TO_BT709_MAT, renodx::math::CopySign(level * anchor, cones));
}

float3 ToneMapPsychoV(float3 linear_bt709, float peak, renodx::color::grade::Config controls) {
  if (renodx::color::y::from::BT709(linear_bt709) <= 0.f) return 0.f;
  linear_bt709 = renodx::color::grade::config::ApplyUserColorGrading(linear_bt709, controls, false);
  float exposure = RENODX_TONE_MAP_EXPOSURE;
  if (RENODX_TONE_MAP_CONTRAST_HIGHLIGHTS != 1.f || RENODX_TONE_MAP_CONTRAST_SHADOWS != 1.f) {
    linear_bt709 = ApplySplitContrast(linear_bt709 * exposure);
    exposure = 1.f;
  }
  if (any(linear_bt709 < 0.f)) {
    // Signed RGB is valid. Only a negative physiological cone cannot
    // enter the logarithmic response. Move that ray just inside its domain.
    float3 cones = mul(renodx::tonemap::psychov::PSYCHO35_BT709_TO_LMS_MAT, linear_bt709)
                   / renodx::tonemap::psychov::PSYCHO35_D65_WHITE_LMS;
    float minimum = renodx::math::Min(cones);
    if (minimum < 0.f) {
      float y = renodx::color::y::from::BT709(linear_bt709);
      if (y <= 0.f) return 0.f;
      linear_bt709 = lerp(y.xxx, linear_bt709, (y / (y - minimum)) * 0.99999f);
    }
  }
  if (RENODX_TONE_MAP_HIGHLIGHTS != 1.f || RENODX_TONE_MAP_SHADOWS != 1.f) {
    // A common exposure adjustment preserves chromaticity before the cone response.
    // d²/(d + 2) has zero slope at the anchor and slope below one elsewhere,
    // so even the strongest compression retains at least 1/4 stop per stop.
    float3 lms = mul(renodx::tonemap::psychov::PSYCHO35_BT709_TO_LMS_MAT, linear_bt709);
    float yf = dot(renodx::tonemap::psychov::PSYCHO35_YF_WEIGHTS, lms) * exposure;
    float anchor = renodx::tonemap::psychov::PSYCHO35_D65_WHITE_YF * RENODX_PSYCHOV_ADAPTATION_ANCHOR;
    float stops = log2(max(yf / anchor, 1e-20f));
    float amount = stops > 0.f ? RENODX_TONE_MAP_HIGHLIGHTS : RENODX_TONE_MAP_SHADOWS;
    exposure *= exp2(0.75f * (amount - 1.f) * stops * stops / (abs(stops) + 2.f));
  }
  // Map extended linear RGB directly. No SDR OETF or display gamma compensation.
  // Keep contrast positive because PsychoV divides purity by contrast.
  // Mode 2 selects exact fit regardless of power. Only Smooth uses the fourth power.
  return renodx::tonemap::psychov::psychotm_test35(
      linear_bt709, peak, exposure,
      1.f, 1.f, max(0.01f, RENODX_TONE_MAP_CONTRAST),
      RENODX_PSYCHOV_PURITY, 1.f, 100.f, 1.f, 1.f, 0,
      RENODX_PSYCHOV_CONE_RESPONSE_EXPONENT, RENODX_PSYCHOV_ADAPTATION_ANCHOR.xxx,
      RENODX_PSYCHOV_BACKGROUND_ANCHOR.xxx, 1.f, (int)RENODX_PSYCHOV_GAMUT_TARGET,
      1.f, RENODX_PSYCHOV_COMPRESSION, renodx::tonemap::psychov::PSYCHO35_SOURCE_BOUNDARY_BT709,
      false, false, (int)RENODX_PSYCHOV_FIT_MODE, 4.f);
}

float3 AC2ToneMapScene(float3 encoded_scene, sampler3D lut,
                       float3 coordinate_scale, float3 coordinate_offset) {
  if (RENODX_TONE_MAP_EXPOSURE <= 0.f) return 0.f;
  float3 scene = renodx::draw::DecodeColor(encoded_scene, RENODX_SWAP_CHAIN_DECODING);
  scene = renodx::math::Select(isinf(scene), 0.f.xxx, renodx::math::ZeroNaN(scene));
  float relative_peak = AC2DisplayPeak();
  float3 graded = AC2GradeHDR(scene, lut, coordinate_scale, coordinate_offset);
  renodx::color::grade::Config controls = renodx::color::grade::config::Create(
      1.f, 1.f, 1.f, 1.f, RENODX_TONE_MAP_FLARE, RENODX_TONE_MAP_SATURATION,
      RENODX_TONE_MAP_BLOWOUT, 0.f, 0.f, 0.f, 1.f - RENODX_TONE_MAP_HIGHLIGHT_SATURATION);
  float3 mapped = ToneMapPsychoV(graded, relative_peak, controls);
  // At zero purity both paths are neutral, so matching graded luminance
  // leaves no reference chroma to blend.
  [branch]
  if (CUSTOM_COLOR_FILTER < 1.f && RENODX_PSYCHOV_PURITY > 0.f) {
    // Match graded luminance before blending back the pre-LUT color.
    float y = clamp(renodx::color::y::from::BT709(mapped), 0.f, relative_peak);
    float3 reference = ToneMapPsychoV(scene, relative_peak, controls);
    float reference_y = renodx::color::y::from::BT709(reference);
    reference = reference_y > 1e-6f ? reference * (y / reference_y) : y.xxx;
    float3 chroma = lerp(reference, mapped, saturate(CUSTOM_COLOR_FILTER)) - y;

    // Matching the graded luminance can push a channel outside the target.
    // Limit chroma along its ray at fixed Y, keeping signed BT.709 intact.
    float3 target_chroma = chroma;
    if (RENODX_PSYCHOV_GAMUT_TARGET == renodx::tonemap::psychov::PSYCHO35_TARGET_DISPLAY_P3) {
      target_chroma = mul(renodx::color::BT709_TO_DISPLAYP3_MAT, chroma);
    } else if (RENODX_PSYCHOV_GAMUT_TARGET == 1.f) {
      target_chroma = mul(renodx::color::BT709_TO_BT2020_MAT, chroma);
    }
    float3 limits = renodx::math::DivideSafe(
        renodx::math::Select(target_chroma > 0.f, (relative_peak - y).xxx, -y.xxx), target_chroma, 1.f.xxx);
    mapped = y + chroma * saturate(renodx::math::Min(limits));
  }

  // Remove the proxy's shoulder before blending. With no later draws, the
  // final fit recovers the PsychoV response at the selected physical peak.
  return renodx::draw::EncodeColor(AC2ExpandForPresentation(mapped), RENODX_SWAP_CHAIN_DECODING);
}

#endif  // SRC_GAMES_ASSCREEDEZIOTRILOGY_COMMON_HLSLI_
