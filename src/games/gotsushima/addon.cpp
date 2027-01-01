/*
 * Copyright (C) 2024 Carlos Lopez
 * SPDX-License-Identifier: MIT
 */

#define ImTextureID ImU64

#define DEBUG_LEVEL_0

#include <deps/imgui/imgui.h>
#include <include/reshade.hpp>

#include <embed/shaders.h>

#include <algorithm>
#include <cmath>
#include <string>

#include "../../mods/shader.hpp"
#include "../../utils/date.hpp"
#include "../../utils/platform.hpp"
#include "../../utils/random.hpp"
#include "../../utils/settings.hpp"
#include "../../utils/swapchain.hpp"
#include "./shared.h"
#include "./lens.hpp"

namespace lens = gotsushima::lens;
namespace {
ShaderInjectData shader_injection{};
renodx::mods::shader::CustomShaders shaders = {__ALL_CUSTOM_SHADERS};
using lens::hdr_output;

bool HasHDRControls() { return shader_injection.tone_map_type != 0.f; }

bool IsPsychoV() { return shader_injection.tone_map_type == 2.f; }

bool ShowHueClipSettings() { return IsPsychoV() && shader_injection.psychov_hue_clip_strength > 0.f; }

// PsychoV combines the two contrast factors multiplicatively. Keep each
// factor in [0.5, 2] so the response remains positive at both slider limits.
float ParseContrast(float value) { return std::exp2((value - 50.f) * 0.02f) - 1.f; }

bool ReplaceHDR(reshade::api::command_list*) { return hdr_output.load() && HasHDRControls(); }

bool ReplaceHUD(reshade::api::command_list* cmd_list) {
  if (!ReplaceHDR(cmd_list)) return false;
  const auto* info = renodx::utils::state::GetBoundPipelineInfo(cmd_list, reshade::api::pipeline_stage::pixel_shader);
  if (info == nullptr) return false;

  for (const auto& subobject : info->details.subobjects) {
    if (subobject.type != reshade::api::pipeline_subobject_type::blend_state
        || subobject.count == 0u || subobject.data == nullptr) continue;
    const auto& blend = *static_cast<const reshade::api::blend_desc*>(subobject.data);
    // The same HUD shader can draw colors or multiply the destination.
    // Multipliers must retain their native identity of 1; treating them as
    // encoded colors makes the neutral region of a quad darken the background.
    return !blend.blend_enable[0]
           || (blend.source_color_blend_factor[0] != reshade::api::blend_factor::dest_color
               && blend.source_color_blend_factor[0] != reshade::api::blend_factor::one_minus_dest_color
               && blend.dest_color_blend_factor[0] != reshade::api::blend_factor::source_color
               && blend.dest_color_blend_factor[0] != reshade::api::blend_factor::one_minus_source_color);
  }
  return false;
}

renodx::utils::settings::Settings settings = {
    new renodx::utils::settings::Setting{
        .key = "ToneMapType",
        .binding = &shader_injection.tone_map_type,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 2.f,
        .label = "Tone Mapper",
        .section = "Tone Mapping",
        .tooltip = "Vanilla keeps the game's HDR curve and color grading. PsychoV-39 replaces the curve and enables RenoDX color grading. Both use RenoDX brightness controls.",
        // Keep the saved mapper IDs. Only Preset Off writes zero.
        .labels = {"Off", "Vanilla", "PsychoV-39"},
        .min = 1.f,
    },
    new renodx::utils::settings::Setting{
        .key = "ToneMapPeakNits",
        .binding = &shader_injection.peak_white_nits,
        .default_value = 1000.f,
        .label = "Peak Brightness",
        .section = "Tone Mapping",
        .tooltip = "Sets the HDR peak in nits. Reset uses the peak reported by your HDR display when available.",
        .min = 48.f,
        .max = 10000.f,
        .is_enabled = &HasHDRControls,
        .parse = [](float value) { return std::isfinite(value) ? value : 1000.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ToneMapGameNits",
        .binding = &shader_injection.diffuse_white_nits,
        .default_value = 203.f,
        .label = "Game Brightness",
        .section = "Tone Mapping",
        .tooltip = "Sets the value of 100% white in nits",
        .min = 48.f,
        .max = 500.f,
        .is_enabled = &HasHDRControls,
    },
    new renodx::utils::settings::Setting{
        .key = "ToneMapUINits",
        .binding = &shader_injection.graphics_white_nits,
        .default_value = 203.f,
        .label = "UI Brightness",
        .section = "Tone Mapping",
        .tooltip = "Sets the brightness of UI and HUD elements in nits",
        .min = 48.f,
        .max = 500.f,
        .is_enabled = &HasHDRControls,
    },
    new renodx::utils::settings::Setting{
        .key = "PsychoVAdaptationAnchor",
        .binding = &shader_injection.psychov_adaptation_anchor,
        .default_value = 0.18f,
        .label = "Adaptation Anchor",
        .section = "Tone Mapping",
        .tooltip = "Scene-linear input that maps to the background anchor.",
        .min = 0.01f,
        .max = 0.5f,
        .format = "%.3f",
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .key = "PsychoVBackgroundAnchor",
        .binding = &shader_injection.psychov_background_anchor,
        .default_value = 0.145f,
        .label = "Background Anchor",
        .section = "Tone Mapping",
        .tooltip = "Output at the adaptation anchor, relative to game white.",
        .min = 0.01f,
        .max = 0.5f,
        .format = "%.4f",
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeConeContrast",
        .binding = &shader_injection.psychov_tone_slope,
        .default_value = 63.f,
        .label = "Tone Slope",
        .section = "Tone Mapping",
        .tooltip = "Adjusts the cone response around the adaptation anchor. 50 gives an exponent of 1.",
        .min = 10.f,
        .max = 100.f,
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .key = "PsychoVHighlightCompression",
        .binding = &shader_injection.psychov_compression,
        .default_value = 0.86f,
        .label = "Highlight Compression",
        .section = "Tone Mapping",
        .tooltip = "Controls how the cone response approaches peak brightness. Use 0 for automatic compression.",
        .max = 5.f,
        .format = "%.2f",
        // Values below one slider step can round the anchor power to 1.
        .parse = [](float value) { return value == 0.f ? 0.f : std::max(value, 0.01f); },
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .key = "PsychoVGamutCompressionMode",
        .binding = &shader_injection.psychov_gamut_target,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 2.f,
        .label = "HDR Gamut Target",
        .section = "Tone Mapping",
        .tooltip = "Sets the target for the PsychoV Log 1-Step gamut fit. HDR10 output uses the BT.2020 container.",
        .labels = {"BT.709", "BT.2020", "Display P3"},
        .parse = [](float value) { return value == 2.f ? 3.f : value; },
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeExposure",
        .binding = &shader_injection.exposure,
        .default_value = 1.f,
        .label = "Exposure",
        .section = "Color Grading",
        .max = 2.f,
        .format = "%.2f",
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeHighlights",
        .binding = &shader_injection.highlights,
        .default_value = 50.f,
        .label = "Highlights",
        .section = "Color Grading",
        .tooltip = "Adjusts scene exposure above the adaptation anchor before tone mapping. 50 is neutral.",
        .max = 100.f,
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeHighlightContrast",
        .binding = &shader_injection.highlight_contrast,
        .default_value = 50.f,
        .label = "Highlight Contrast",
        .section = "Color Grading",
        .tooltip = "Higher values brighten tones above the gray anchor while keeping the peak fixed. 50 is neutral.",
        .max = 100.f,
        .parse = &ParseContrast,
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeShadows",
        .binding = &shader_injection.shadows,
        .default_value = 50.f,
        .label = "Shadows",
        .section = "Color Grading",
        .tooltip = "Adjusts scene exposure below the adaptation anchor before tone mapping. 50 is neutral.",
        .max = 100.f,
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeShadowContrast",
        .binding = &shader_injection.shadow_contrast,
        .default_value = 50.f,
        .label = "Shadow Contrast",
        .section = "Color Grading",
        .tooltip = "Higher values deepen shadows below the gray anchor while keeping black fixed. 50 is neutral.",
        .max = 100.f,
        .parse = &ParseContrast,
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeContrast",
        .binding = &shader_injection.contrast,
        .default_value = 50.f,
        .label = "Midtone Contrast",
        .section = "Color Grading",
        .tooltip = "Adjusts both sides of the gray anchor together. 50 is neutral.",
        .max = 100.f,
        .parse = &ParseContrast,
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeSaturation",
        .binding = &shader_injection.saturation,
        .default_value = 50.f,
        .label = "Saturation",
        .section = "Color Grading",
        .max = 100.f,
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .key = "PsychoVConeBleach",
        .binding = &shader_injection.psychov_cone_bleach,
        .default_value = 100.f,
        .label = "Cone Bleaching",
        .section = "Color Grading",
        .tooltip = "Blends in the individual cone responses to change how bright colors lose saturation. 0 keeps the standard response.",
        .max = 100.f,
        .format = "%.0f%%",
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .key = "PsychoVHueClipStrength",
        .binding = &shader_injection.psychov_hue_clip_strength,
        .default_value = 35.f,
        .label = "Hue Clip Strength",
        .section = "Color Grading",
        .tooltip = "Emulates the hue shift of clipped highlights while retaining brightness. 0 disables the effect.",
        .max = 100.f,
        .format = "%.0f%%",
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .key = "PsychoVHueClipGamut",
        .binding = &shader_injection.psychov_hue_clip_gamut,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 0.f,
        .label = "Hue Clip Gamut",
        .section = "Color Grading",
        .tooltip = "Sets the color space for the simulated clipping. The HDR gamut target stays independent.",
        .labels = {"AP1", "BT.709", "BT.2020"},
        .is_visible = &ShowHueClipSettings,
    },
    new renodx::utils::settings::Setting{
        .key = "PsychoVHueClipPoint",
        .binding = &shader_injection.psychov_hue_clip_point,
        .default_value = 1.f,
        .label = "Hue Clip Point",
        .section = "Color Grading",
        .tooltip = "Sets the simulated clipping level relative to game white. Lower values shift hues earlier.",
        .min = 0.01f,
        .max = 10.f,
        .format = "%.2f",
        .is_visible = &ShowHueClipSettings,
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeHighlightSaturation",
        .binding = &shader_injection.highlight_saturation,
        .default_value = 50.f,
        .label = "Highlight Saturation",
        .section = "Color Grading",
        .tooltip = "Adjusts color above middle gray after tone mapping. 50 is neutral. Brightness stays fixed.",
        .max = 100.f,
        .parse = [](float value) {
          // Fine steps near 50, with up to two-thirds more or less chroma at the ends.
          const float offset = (value - 50.f) * 0.02f;
          return 1.f + offset * (1.f / 6.f + 0.5f * offset * offset);
        },
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeBlowout",
        .binding = &shader_injection.blowout,
        .default_value = 0.f,
        .label = "Blowout",
        .section = "Color Grading",
        .tooltip = "Controls highlight desaturation due to overexposure.",
        .max = 100.f,
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeFlare",
        .binding = &shader_injection.flare,
        .default_value = 69.f,
        .label = "Flare",
        .section = "Color Grading",
        .tooltip = "Darkens near-black tones while preserving the adaptation anchor. Set to 0 to disable.",
        .max = 100.f,
        // PsychoV takes flare as a fraction of game white.
        .parse = [](float value) { return 0.1f * std::pow(value * 0.01f, 10.f); },
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeFilter",
        .binding = &shader_injection.color_filter,
        .default_value = 100.f,
        .label = "Color Filter",
        .section = "Color Grading",
        .tooltip = "Controls the scene's color filter while preserving lighting and graded luminance. 100% keeps the full filter.",
        .max = 100.f,
        .format = "%.0f%%",
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .key = "FxBloomIntensity",
        .binding = &shader_injection.bloom_strength,
        .default_value = 100.f,
        .label = "Bloom Intensity",
        .section = "Effects",
        .tooltip = "Scales native bloom before the blur pass. 100% keeps the original intensity. Lens flares are independent.",
        .max = 200.f,
        .format = "%.0f%%",
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .key = "FxSharpening",
        .binding = &shader_injection.sharpening,
        .default_value = 0.f,
        .label = "Lilium RCAS Sharpening",
        .section = "Effects",
        .tooltip = "Sharpens the reconstructed HDR scene before the HUD. 0 keeps the game's sharpening path.",
        .max = 100.f,
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .key = "FxChromaticAberrationIntensity",
        .binding = &shader_injection.chromatic_aberration,
        .default_value = 0.f,
        .label = "Chromatic Aberration",
        .section = "Effects",
        .tooltip = "Adds color fringing toward the edges of the scene. 0 disables it.",
        .max = 100.f,
        .parse = [](float value) { return value * 0.05f; },
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .key = "FxFilmGrain",
        .binding = &shader_injection.film_grain,
        .default_value = 0.f,
        .label = "Perceptual Film Grain",
        .section = "Effects",
        .tooltip = "Adds animated film grain after sharpening and chromatic aberration. 0 disables the added grain.",
        .max = 100.f,
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = &IsPsychoV,
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "Reset All",
        .section = "Options",
        .group = "button-line-1",
        .tooltip = "Restore the default settings for the current preset.",
        .on_change = []() { renodx::utils::settings::ResetSettings(); },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Enable HDR in the game's Display settings. Choose Vanilla for the original HDR curve or PsychoV-39 for custom tone mapping and color grading.",
        .section = "Instructions",
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Set Peak Brightness to your display's peak. Adjust Game Brightness for the scene and UI Brightness for the HUD and menus.",
        .section = "Instructions",
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Presets #1 to #3 save your adjustments separately. Select Off to use the game's own HDR settings.",
        .section = "Instructions",
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "RenoDX Discord",
        .section = "Links",
        .group = "button-line-2",
        .tint = 0x5865F2,
        .on_change = []() {
          renodx::utils::platform::LaunchURL("https://discord.gg/", "Ce9bQHQrSV");
        },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "HDR Den Discord",
        .section = "Links",
        .group = "button-line-2",
        .tint = 0x5865F2,
        .on_change = []() {
          renodx::utils::platform::LaunchURL("https://discord.gg/", "5WZXDpmbpP");
        },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "More Mods",
        .section = "Links",
        .group = "button-line-2",
        .tint = 0x2B3137,
        .on_change = []() {
          renodx::utils::platform::LaunchURL("https://github.com/clshortfuse/renodx/wiki/Mods");
        },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "GitHub",
        .section = "Links",
        .group = "button-line-2",
        .tint = 0x2B3137,
        .on_change = []() {
          renodx::utils::platform::LaunchURL("https://github.com/clshortfuse/renodx");
        },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "Hartapfel's Ko-Fi",
        .section = "Links",
        .group = "button-line-3",
        .tint = 0xFF5A16,
        .on_change = []() { renodx::utils::platform::LaunchURL("https://ko-fi.com/hartapfel"); },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "Musa's Ko-Fi",
        .section = "Links",
        .group = "button-line-3",
        .tint = 0xFF5A16,
        .on_change = []() { renodx::utils::platform::LaunchURL("https://ko-fi.com/musaqh"); },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::BUTTON,
        .label = "ShortFuse's Ko-Fi",
        .section = "Links",
        .group = "button-line-3",
        .tint = 0xFF5A16,
        .on_change = []() { renodx::utils::platform::LaunchURL("https://ko-fi.com/shortfuse"); },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "HDR mod by Hartapfel. RenoDX framework by ShortFuse. HDR RCAS by Lilium.",
        .section = "About",
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = std::string("Build: ") + renodx::utils::date::ISO_DATE_TIME,
        .section = "About",
    },
};

void OnInitSwapchain(reshade::api::swapchain* swapchain, bool) {
  auto* device = swapchain->get_device();
  const bool hdr = device->get_resource_desc(swapchain->get_back_buffer(0)).texture.format
                   == reshade::api::format::r10g10b10a2_unorm;
  hdr_output.store(hdr);
  if (!hdr) return;
  auto peak = renodx::utils::swapchain::GetPeakNits(swapchain);
  if (!peak.has_value() || !std::isfinite(*peak) || *peak <= 0.f) return;
  auto* setting = renodx::utils::settings::FindSetting("ToneMapPeakNits");
  if (setting == nullptr) return;

  // Refresh Reset on each HDR display change. A saved 1,000 nits is a
  // deliberate override even when it equals the initial fallback.
  const auto preset = renodx::utils::settings::GetCurrentPresetName();
  float saved_peak = 0.f;
  const bool has_override = !preset.empty()
                            && reshade::get_config_value(nullptr, preset.c_str(), setting->key.c_str(), saved_peak)
                            && std::isfinite(saved_peak);
  const bool use_detected_peak = !preset.empty() && !has_override
                                 && (setting->GetValue() == setting->default_value || !std::isfinite(setting->GetValue()));
  setting->default_value = std::clamp(peak.value(), setting->min, setting->max);
  setting->can_reset = true;
  if (use_detected_peak) {
    setting->Set(setting->default_value)->Write();
  }
}

}  // namespace

extern "C" __declspec(dllexport) constexpr const char* NAME = "RenoDX - Ghost of Tsushima";
extern "C" __declspec(dllexport) constexpr const char* DESCRIPTION = "RenoDX for Ghost of Tsushima DIRECTOR'S CUT";

BOOL APIENTRY DllMain(HMODULE module, DWORD reason, LPVOID) {
  if (reason == DLL_PROCESS_ATTACH) {
    if (!reshade::register_addon(module)) return FALSE;
    renodx::utils::settings::overlay_title = "RenoDX";
    renodx::mods::shader::expected_constant_buffer_index = 13;
    renodx::mods::shader::expected_constant_buffer_space = 50;
    renodx::mods::shader::force_pipeline_cloning = true;
    renodx::mods::shader::allow_multiple_push_constants = true;
    renodx::utils::shader::use_shader_cache = true;
    // Capture render targets and pipeline state for the private pre-HUD pass, even without DevKit.
    renodx::utils::state::use_snapshot = true;
    // These two shaders are used by the private pre-HUD pass only.
    shaders.erase(0x7C4BC81Cu);
    shaders.erase(0xE4B02509u);
    // FSR 3's wave-size and precision variants share the t1 -> u0 copy.
    for (uint32_t hash : {0xB8B308D3u, 0xED8DF7B9u, 0x55D0270Fu}) {
      shaders.emplace(hash, renodx::mods::shader::CustomShader{.crc32 = hash, .code = __0xC8192EEF});
    }
    for (auto& [hash, shader] : shaders) {
      switch (hash) {
        case 0x313ABA52:
        case 0x43D9A412:
          shader.on_replace = &ReplaceHDR;
          shader.on_draw = &lens::OnScene;
          break;
        case 0x53EBE0F3:
          shader.on_replace = &ReplaceHDR;
          shader.on_draw = &lens::OnOutput;
          shader.on_inject = &lens::InjectOutput;
          break;
        case 0x5D10D1A2:
          shader.on_replace = &ReplaceHDR;
          shader.on_inject = [](reshade::api::command_list*) { return false; };
          break;
        case 0xB71F148A:
          shader.on_replace = [](reshade::api::command_list*) {
            return hdr_output.load() && IsPsychoV() && shader_injection.bloom_strength != 1.f;
          };
          break;
        case 0xC8192EEF:  // FSR 3 RCAS
        case 0xB8B308D3:
        case 0xED8DF7B9:
        case 0x55D0270F:
        case 0xD75731AE:  // Standalone RCAS
          shader.on_replace = &lens::BypassSharpening;
          shader.on_inject = [](reshade::api::command_list*) { return false; };
          break;
        default:
          shader.on_replace = &ReplaceHUD;
          shader.on_draw = &lens::BeforeHUD;
          break;
      }
    }
    // Observe the map artwork draw without replacing its code or bindings.
    constexpr uint32_t kMapArtwork = 0x50B1BF00u;
    shaders.emplace(kMapArtwork, renodx::mods::shader::CreateCallbackShader(kMapArtwork, {}, &lens::OnMapArtwork));
    reshade::register_event<reshade::addon_event::init_swapchain>(&OnInitSwapchain);
  } else if (reason == DLL_PROCESS_DETACH) {
    reshade::unregister_event<reshade::addon_event::init_swapchain>(&OnInitSwapchain);
    reshade::unregister_addon(module);
  }
  renodx::utils::settings::Use(reason, &settings, []() {
    renodx::utils::settings::UpdateSettings({{"ToneMapType", 0.f}});
  });
  renodx::utils::random::Use(reason, {&shader_injection.random_seed});
  renodx::mods::shader::Use(reason, shaders, &shader_injection);
  lens::Use(reason, &shader_injection);
  return TRUE;
}
