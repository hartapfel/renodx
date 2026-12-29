#include "./display.hlsli"
#include "../../shaders/tonemap/psychov/test35.hlsl"

// Default native HDR curve, independent of the game's contrast and HDR controls.
float3 NativeHDRCurve(float3 x) {
  return x * (2.21832156f + x * (129.160446f + x * 488.205841f))
       / (1.f + x * (166.410919f + x * (395.682037f + x * 149.832001f)));
}

struct SceneGrade {
  float3x3 post_matrix;
  uint2 lut_indices;
  float4 layout;
  float blend;
};

float3 SampleGrade(SceneGrade grade, SamplerState lut_sampler, float3 coordinates) {
  Texture3D<float4> primary = ResourceDescriptorHeap[grade.lut_indices.x];
  float3 color = primary.Sample(lut_sampler, coordinates * grade.layout.x + grade.layout.y).rgb;
  if (grade.blend > 0.f) {
    Texture3D<float4> secondary = ResourceDescriptorHeap[grade.lut_indices.y];
    color = lerp(color, secondary.Sample(lut_sampler, coordinates * grade.layout.z + grade.layout.w).rgb, grade.blend);
  }
  return color;
}

float3 GradedPsychoVInput(float3 scene, SceneGrade grade, SamplerState lut_sampler) {
  float3 lut_input = mul(grade.post_matrix, scene);
  float minimum = renodx::math::Min(lut_input);
  float y = renodx::color::y::from::BT709(lut_input);
  if (minimum < 0.f) {
    if (y <= 0.f) return 0.f;
    // Only the lookup coordinates have to lie inside the LUT.
    lut_input = (lut_input - minimum) * (y / (y - minimum));
  }
  // Death Stranding 2's anchored C-infinity LUT shoulder. Keep the scale
  // in linear light on both sides of Ghost's square-root lookup coordinates.
  const float anchor = 0.18f;
  float maximum = renodx::math::Max(lut_input);
  float scale = 1.f;
  if (maximum > anchor) {
    float range = 1.f - anchor;
    float distance = maximum - anchor;
    float weight = exp2(-range / (1.5f * distance));
    scale = (anchor + range * distance / mad(distance, weight, range)) / maximum;
  }
  // Ghost addresses its HDR LUT with sqrt(linear). Decode the blended sRGB
  // result once, before restoring linear headroom. Bypass the native display fit.
  float3 graded = renodx::color::srgb::DecodeSafe(SampleGrade(grade, lut_sampler, sqrt(lut_input * scale)));
  if (minimum < 0.f) {
    // Extend the LUT's own chroma direction by the input excursion. An
    // identity LUT restores the signed input; a monochrome LUT stays gray.
    float3 gray = renodx::color::srgb::DecodeSafe(SampleGrade(grade, lut_sampler, sqrt(y * scale).xxx));
    graded += (graded - gray) * (-minimum / y);
  }
  return graded / scale;
}

// Control Resonant's anchored contrast, using PsychoV-35's own cone basis.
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
  int fit_mode = (int)RENODX_PSYCHOV_FIT_MODE;
  return renodx::tonemap::psychov::psychotm_test35(
      linear_bt709, peak, exposure,
      1.f, 1.f, max(0.01f, RENODX_TONE_MAP_CONTRAST),
      RENODX_PSYCHOV_PURITY, 1.f, 100.f, 1.f, 1.f, 0,
      RENODX_PSYCHOV_CONE_RESPONSE_EXPONENT, RENODX_PSYCHOV_ADAPTATION_ANCHOR.xxx,
      RENODX_PSYCHOV_BACKGROUND_ANCHOR.xxx, 1.f, (int)RENODX_PSYCHOV_GAMUT_TARGET,
      1.f, RENODX_PSYCHOV_COMPRESSION, renodx::tonemap::psychov::PSYCHO35_SOURCE_BOUNDARY_BT709,
      false, false, fit_mode, fit_mode == 3 ? 4.f : 0.f);
}

float3 RenderScene(float3 scene, float3 before_matrices, SceneGrade grade, SamplerState lut_sampler) {
  float white = RENODX_DIFFUSE_WHITE_NITS;
  float peak = RENODX_PEAK_WHITE_NITS;
  if (TONE_MAP_IS_PSYCHOV) {
    if (RENODX_TONE_MAP_EXPOSURE <= 0.f) return 0.f;
    white = min(white, peak);
    float relative_peak = peak / white;
    renodx::color::grade::Config controls = renodx::color::grade::config::Create(
        1.f, 1.f, 1.f, 1.f, RENODX_TONE_MAP_FLARE, RENODX_TONE_MAP_SATURATION,
        RENODX_TONE_MAP_BLOWOUT, 0.f, 0.f, 0.f, 1.f - RENODX_TONE_MAP_HIGHLIGHT_SATURATION);
    float3 mapped = ToneMapPsychoV(GradedPsychoVInput(scene, grade, lut_sampler), relative_peak, controls);
    // At zero purity both paths are neutral, so matching graded luminance
    // leaves no reference chroma to blend.
    [branch]
    if (CUSTOM_COLOR_FILTER < 1.f && RENODX_PSYCHOV_PURITY > 0.f) {
      // Retain lighting and user grading on both paths. Only Ghost's two
      // matrices and blended LUTs are absent from the reference color.
      float y = clamp(renodx::color::y::from::BT709(mapped), 0.f, relative_peak);
      float3 reference = ToneMapPsychoV(before_matrices, relative_peak, controls);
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
      float3 limits = renodx::math::DivideSafe(select(target_chroma > 0.f, relative_peak - y, -y), target_chroma, 1.f.xxx);
      mapped = y + chroma * saturate(renodx::math::Min(limits));
    }
    return EncodePsychoVComposition(mul(renodx::color::BT709_TO_BT2020_MAT, mapped) * white);
  }

  float3 coordinates = sqrt(max(0.f, mul(grade.post_matrix, NativeHDRCurve(scene))));
  float maximum = renodx::math::Max(coordinates);
  float t = saturate((1.f - maximum) / 1.05f + 0.5f);
  float lut_scale = maximum <= 0.475f ? 1.f : (1.f - 0.525f * t * t) / maximum;
  float3 code = SampleGrade(grade, lut_sampler, coordinates * lut_scale) * (0.552502453f / lut_scale);

  if (white == 203.f && peak == 1000.f) return code;

  // Vanilla calibrates the finished HDR scene before the HUD is blended.
  float3 nits = renodx::color::pq::Decode(NativeDisplay(code), 1.f) * (white / 203.f);
  float brightest = renodx::math::Max(nits);
  float native_peak = 1000.f * white / 203.f;
  float anchor = min(white, peak);
  if (brightest > anchor && native_peak != peak) {
    float progress = saturate((brightest - anchor) / (native_peak - anchor));
    float headroom = peak - anchor;
    float mapped = anchor + headroom * progress / max(1e-8f, lerp(headroom / (native_peak - anchor), 1.f, progress));
    nits *= mapped / brightest;
  }
  float3 linear_rgb = mul(renodx::color::BT2020_TO_BT709_MAT, NitsToNativeLinear(nits / TransportScale()));
  linear_rgb *= min(1.f, NativeLinear(1.f.xxx).x / max(1e-8f, renodx::math::Max(linear_rgb)));
  return NativeCompositionCode(linear_rgb);
}
