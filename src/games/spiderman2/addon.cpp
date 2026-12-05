/*
 * Copyright (C) 2024 Musa Haji
 * SPDX-License-Identifier: MIT
 */

#define ImTextureID ImU64

#define DEBUG_LEVEL_0

#include <atomic>
#include <cmath>
#include <d3d12.h>
#include <format>

#include <deps/imgui/imgui.h>
#include <include/reshade.hpp>

#include <embed/shaders.h>

#include "../../mods/shader.hpp"
#include "../../utils/date.hpp"
#include "../../utils/random.hpp"
#include "../../utils/settings.hpp"
#include "../../utils/swapchain.hpp"
#include "./shared.h"

namespace {

renodx::mods::shader::CustomShaders custom_shaders = {__ALL_CUSTOM_SHADERS};

ShaderInjectData shader_injection = {};

struct __declspec(uuid("db565639-05c9-41ad-8a16-681543f9aad6")) LookData {
  reshade::api::resource buffer = {};
  reshade::api::resource_view view = {};
  std::atomic_bool ready = false;
  std::atomic_bool hdr_output = false;
};

void OnInitDevice(reshade::api::device* device) {
  using namespace reshade::api;
  auto* look = device->create_private_data<LookData>();
  constexpr uint64_t size = 2u * 32u * 32u * 32u * 4u * sizeof(float);
  if (device->get_api() == device_api::d3d12
      && device->create_resource(resource_desc(size, memory_heap::gpu_only, resource_usage::unordered_access),
                                 nullptr, resource_usage::unordered_access, &look->buffer)) {
    // A D3D12 root UAV holds the GPU address of the structured buffer.
    look->view.handle = reinterpret_cast<ID3D12Resource*>(look->buffer.handle)->GetGPUVirtualAddress();
    return;
  }
  reshade::log::message(reshade::log::level::warning, "Spider-Man 2: HDR grading buffer unavailable.");
}

void OnDestroyDevice(reshade::api::device* device) {
  auto* look = device->get_private_data<LookData>();
  if (look->buffer.handle != 0u) device->destroy_resource(look->buffer);
  device->destroy_private_data<LookData>();
}

bool IsVanillaPlus() { return shader_injection.tone_map_type == 1.f; }

renodx::utils::settings::Settings settings = {
    new renodx::utils::settings::Setting{
        .key = "ToneMapType",
        .binding = &shader_injection.tone_map_type,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 1.f,
        .label = "Tone Mapper",
        .section = "Tone Mapping",
        .tooltip = "Vanilla uses the game's display calibration. Vanilla+ uses the ACES HDR output transform.",
        .labels = {"Vanilla", "Vanilla+"},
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
        .is_enabled = &IsVanillaPlus,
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
        .is_enabled = &IsVanillaPlus,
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
        .is_enabled = &IsVanillaPlus,
    },
    new renodx::utils::settings::Setting{
        .key = "GammaCorrection",
        .binding = &shader_injection.gamma_correction,
        .value_type = renodx::utils::settings::SettingValueType::INTEGER,
        .default_value = 1.f,
        .label = "SDR EOTF Emulation",
        .section = "Tone Mapping",
        .tooltip = "Sets the scene's SDR display response. Gamma 2.2 is the default. The HUD always uses Gamma 2.2.",
        .labels = {"sRGB", "Gamma 2.2", "Gamma 2.4"},
        .is_enabled = &IsVanillaPlus,
    },
    new renodx::utils::settings::Setting{
        .key = "ToneMapACESMidGray",
        .binding = &shader_injection.aces_mid_gray,
        .default_value = 0.10415f,
        .label = "ACES Mid Gray",
        .section = "Tone Mapping",
        .tooltip = "Adjusts ACES midtone brightness. The default targets the game's SDR middle gray.",
        .min = 0.05f,
        .max = 0.25f,
        .format = "%.5f",
        .is_enabled = &IsVanillaPlus,
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeExposure",
        .binding = &shader_injection.exposure,
        .default_value = 1.f,
        .label = "Exposure",
        .section = "Color Grading",
        .max = 2.f,
        .format = "%.2f",
        .is_enabled = &IsVanillaPlus,
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeHighlights",
        .binding = &shader_injection.highlights,
        .default_value = 50.f,
        .label = "Highlights",
        .section = "Color Grading",
        .max = 100.f,
        .is_enabled = &IsVanillaPlus,
        .parse = [](float value) { return value * 0.02f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeShadows",
        .binding = &shader_injection.shadows,
        .default_value = 50.f,
        .label = "Shadows",
        .section = "Color Grading",
        .max = 100.f,
        .is_enabled = &IsVanillaPlus,
        .parse = [](float value) { return value * 0.02f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeContrast",
        .binding = &shader_injection.contrast,
        .default_value = 50.f,
        .label = "Contrast",
        .section = "Color Grading",
        .max = 100.f,
        .is_enabled = &IsVanillaPlus,
        .parse = [](float value) { return value * 0.02f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeSaturation",
        .binding = &shader_injection.saturation,
        .default_value = 50.f,
        .label = "Saturation",
        .section = "Color Grading",
        .max = 100.f,
        .is_enabled = &IsVanillaPlus,
        .parse = [](float value) { return value * 0.02f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeHighlightSaturation",
        .binding = &shader_injection.highlight_saturation,
        .default_value = 50.f,
        .label = "Highlight Saturation",
        .section = "Color Grading",
        .tooltip = "Adds or removes highlight color.",
        .max = 100.f,
        .is_enabled = &IsVanillaPlus,
        .parse = [](float value) { return value * 0.02f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeBlowout",
        .binding = &shader_injection.blowout,
        .default_value = 0.f,
        .label = "Blowout",
        .section = "Color Grading",
        .tooltip = "Controls highlight desaturation due to overexposure.",
        .max = 100.f,
        .is_enabled = &IsVanillaPlus,
        .parse = [](float value) { return value * 0.01f; },
    },
    new renodx::utils::settings::Setting{
        .key = "ColorGradeFlare",
        .binding = &shader_injection.flare,
        .default_value = 0.f,
        .label = "Flare",
        .section = "Color Grading",
        .tooltip = "Flare/Glare Compensation",
        .max = 100.f,
        .is_enabled = &IsVanillaPlus,
        .parse = [](float value) { return value * 0.02f; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxBloom",
        .binding = &shader_injection.bloom,
        .default_value = 50.f,
        .label = "Bloom",
        .section = "Effects",
        .tooltip = "Scales the game's bloom contribution. With in-game Bloom enabled, 0 removes it, 50 is native and 100 doubles it.",
        .max = 100.f,
        .is_enabled = &IsVanillaPlus,
        .parse = [](float value) { return value * 0.02f; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxVignette",
        .binding = &shader_injection.vignette,
        .default_value = 50.f,
        .label = "Vignette",
        .section = "Effects",
        .tooltip = "Scales the game's vignette darkening. With in-game Vignette enabled, 0 removes it, 50 is native and 100 doubles it.",
        .max = 100.f,
        .is_enabled = &IsVanillaPlus,
        .parse = [](float value) { return value * 0.02f; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxChromaticAberration",
        .binding = &shader_injection.chromatic_aberration,
        .default_value = 50.f,
        .label = "Chromatic Aberration",
        .section = "Effects",
        .tooltip = "Scales the game's color fringing. With in-game Chromatic Aberration enabled, 0 removes it, 50 is native and 100 doubles the channel displacement.",
        .max = 100.f,
        .is_enabled = &IsVanillaPlus,
        .parse = [](float value) { return value * 0.02f; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxFilmGrainType",
        .binding = &shader_injection.film_grain_type,
        .value_type = renodx::utils::settings::SettingValueType::BOOLEAN,
        .default_value = 0.f,
        .label = "Film Grain Type",
        .section = "Effects",
        .tooltip = "Selects the game's film grain or RenoDX perceptual film grain.",
        .labels = {"Native", "Perceptual"},
        .is_enabled = &IsVanillaPlus,
    },
    new renodx::utils::settings::Setting{
        .key = "FxFilmGrain",
        .binding = &shader_injection.film_grain,
        .default_value = 50.f,
        .label = "Film Grain Strength",
        .section = "Effects",
        .tooltip = "Adjusts perceptual film grain before the HUD is drawn.",
        .max = 100.f,
        .is_enabled = &IsVanillaPlus,
        .parse = [](float value) { return value * 0.02f; },
        .is_visible = []() { return IsVanillaPlus() && shader_injection.film_grain_type != 0.f; },
    },
    new renodx::utils::settings::Setting{
        .key = "FxSharpeningType",
        .binding = &shader_injection.sharpening_type,
        .value_type = renodx::utils::settings::SettingValueType::BOOLEAN,
        .default_value = 0.f,
        .label = "Sharpening Type",
        .section = "Effects",
        .tooltip = "Selects the game's sharpness filter or Lilium's HDR RCAS.",
        .labels = {"Native", "Lilium HDR RCAS"},
        .is_enabled = &IsVanillaPlus,
    },
    new renodx::utils::settings::Setting{
        .key = "FxSharpening",
        .binding = &shader_injection.sharpening,
        .default_value = 50.f,
        .label = "Sharpening Strength",
        .section = "Effects",
        .tooltip = "Adjusts Lilium's HDR RCAS sharpening. Zero disables sharpening.",
        .max = 100.f,
        .is_enabled = &IsVanillaPlus,
        .parse = [](float value) { return value * 0.01f; },
        .is_visible = []() { return IsVanillaPlus() && shader_injection.sharpening_type != 0.f; },
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Enable HDR in the game's Display settings and select Vanilla+ for ACES tone mapping.",
        .section = "Instructions",
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Set Peak Brightness to your display's peak. Use Game Brightness for the scene and UI Brightness for the HUD.",
        .section = "Instructions",
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = "Presets #1 to #3 save your adjustments separately. Select Off to use the game's native calibration.",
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
        .label = "Github",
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
        .label = "HDR mod by Hartapfel. Original gamma fix by Musa. RenoDX framework by ShortFuse.",
        .section = "About",
    },
    new renodx::utils::settings::Setting{
        .value_type = renodx::utils::settings::SettingValueType::TEXT,
        .label = std::string("Build: ") + renodx::utils::date::ISO_DATE_TIME,
        .section = "About",
    },
};

bool initialized = false;

void OnInitSwapchain(reshade::api::swapchain* swapchain, bool) {
  auto* device = swapchain->get_device();
  const bool hdr = device->get_resource_desc(swapchain->get_back_buffer(0)).texture.format
                   == reshade::api::format::r10g10b10a2_unorm;
  device->get_private_data<LookData>()->hdr_output.store(hdr);
  static bool initialized_peak = false;
  if (!hdr || initialized_peak) return;
  auto peak = renodx::utils::swapchain::GetPeakNits(swapchain);
  if (!peak.has_value() || !std::isfinite(*peak) || *peak <= 0.f) return;
  auto* setting = renodx::utils::settings::FindSetting("ToneMapPeakNits");
  const bool using_default = setting->GetValue() == setting->default_value;
  setting->default_value = std::clamp(peak.value(), setting->min, setting->max);
  setting->can_reset = true;
  if (using_default) setting->Set(setting->default_value)->Write();
  reshade::log::message(reshade::log::level::info,
                        std::format("Spider-Man 2: detected display peak {:.1f} nits, active peak {:.1f} nits.",
                                    *peak, setting->GetValue()).c_str());
  initialized_peak = true;
}

}  // namespace

extern "C" __declspec(dllexport) constexpr const char* NAME = "RenoDX - Marvel's Spider-Man 2";
extern "C" __declspec(dllexport) constexpr const char* DESCRIPTION =
    "RenoDX for Marvel's Spider-Man 2. Adds ACES HDR tone mapping, independent scene and HUD brightness, and color grading.";

BOOL APIENTRY DllMain(HMODULE h_module, DWORD fdw_reason, LPVOID lpv_reserved) {
  switch (fdw_reason) {
    case DLL_PROCESS_ATTACH:

      if (!initialized) {
        for (auto& [hash, shader] : custom_shaders) {
          if (hash == 0x5D10D1A2u || hash == 0x50C68868u) {
            shader.on_replace = [](reshade::api::command_list* cmd) {
              const auto* look = cmd->get_device()->get_private_data<LookData>();
              return IsVanillaPlus() && look->hdr_output.load() && look->ready.load();
            };
            // This DXBC flip shader uses the game's existing graphics layout.
            if (hash == 0x5D10D1A2u) shader.on_inject = [](reshade::api::command_list*) { return false; };
            continue;
          }
          if (hash == 0x49B12008u) {
            shader.on_replace = [](reshade::api::command_list* cmd) {
              const auto* look = cmd->get_device()->get_private_data<LookData>();
              return IsVanillaPlus() && look->hdr_output.load() && look->ready.load()
                     && (shader_injection.bloom != 1.f || shader_injection.chromatic_aberration != 1.f
                         || shader_injection.sharpening_type != 0.f);
            };
            continue;
          }
          shader.views.push_back({
              .type = reshade::api::descriptor_type::buffer_unordered_access_view,
              .slot = 0u,
              .space = 50u,
              .get_view = [](reshade::api::command_list* cmd) {
                return cmd->get_device()->get_private_data<LookData>()->view;
              },
          });
          if (hash != 0xD7E6418Au && hash != 0x4227B675u) {
            shader.on_replace = [](reshade::api::command_list* cmd) {
              auto* look = cmd->get_device()->get_private_data<LookData>();
              if (look->view.handle == 0u) return false;
              // The engine bakes the user's contrast offset into the authored
              // grade. Read its native thousandths only when rebuilding a LUT.
              DWORD contrast = 500, size = sizeof(contrast);
              if (RegGetValueW(HKEY_CURRENT_USER, LR"(Software\Insomniac Games\Marvel's Spider-Man 2\Graphics)",
                               L"Contrast", RRF_RT_REG_DWORD, nullptr, &contrast, &size) == ERROR_SUCCESS && contrast <= 1000) {
                shader_injection.native_contrast_offset = (static_cast<float>(contrast) - 500.f) / 1000.f;
              } else {
                shader_injection.native_contrast_offset = 0.f;
              }
              cmd->barrier(look->buffer, reshade::api::resource_usage::unordered_access,
                           reshade::api::resource_usage::unordered_access);
              return true;
            };
            shader.on_drawn = [](reshade::api::command_list* cmd) {
              auto* look = cmd->get_device()->get_private_data<LookData>();
              if (look->view.handle == 0u) return;
              cmd->barrier(look->buffer, reshade::api::resource_usage::unordered_access,
                           reshade::api::resource_usage::unordered_access);
              if (!look->ready.exchange(true)) {
                reshade::log::message(reshade::log::level::info, "Spider-Man 2: HDR scene and display grading LUTs ready.");
              }
            };
          } else {
            shader.on_replace = [](reshade::api::command_list* cmd) {
              const auto* look = cmd->get_device()->get_private_data<LookData>();
              return IsVanillaPlus() && look->hdr_output.load() && look->ready.load();
            };
          }
        }
        // All three tonemap stages use this compute signature. Extending the
        // game's DXR signatures invalidates its ray-tracing state objects.
        renodx::mods::shader::on_create_pipeline_layout = [](reshade::api::device*, std::span<reshade::api::pipeline_layout_param> params) {
          using namespace reshade::api;
          if (params.size() == 3) {
            if (params[0].type != pipeline_layout_param_type::descriptor_table
                || params[0].descriptor_table.count != 1 || params[1].type != pipeline_layout_param_type::push_descriptors
                || params[2].type != pipeline_layout_param_type::push_descriptors_with_static_samplers) return false;
            const auto& textures = params[0].descriptor_table.ranges[0];
            const auto& constants = params[1].push_descriptors;
            return textures.type == descriptor_type::shader_resource_view && textures.dx_register_index == 0
                   && textures.dx_register_space == 0 && textures.count == 2 && textures.visibility == shader_stage::pixel
                   && constants.type == descriptor_type::constant_buffer && constants.dx_register_index == 0
                   && constants.dx_register_space == 0 && constants.count == 1 && constants.visibility == shader_stage::pixel;
          }
          return params.size() == 6 && params[0].type == pipeline_layout_param_type::push_constants
                 && params[0].push_constants.dx_register_index == 15 && params[0].push_constants.count == 24
                 && params[3].type == pipeline_layout_param_type::descriptor_table
                 && params[3].descriptor_table.count == 1 && params[3].descriptor_table.ranges[0].type == descriptor_type::constant_buffer
                 && params[3].descriptor_table.ranges[0].count == 14
                 && params[4].type == pipeline_layout_param_type::descriptor_table
                 && params[4].descriptor_table.count == 1 && params[4].descriptor_table.ranges[0].type == descriptor_type::unordered_access_view
                 && params[4].descriptor_table.ranges[0].count == 16;
        };
        renodx::mods::shader::force_pipeline_cloning = true;
        renodx::mods::shader::allow_multiple_push_constants = true;
        renodx::mods::shader::expected_constant_buffer_index = 13;
        renodx::mods::shader::expected_constant_buffer_space = 50;

        initialized = true;
      }

      if (!reshade::register_addon(h_module)) return FALSE;
      reshade::register_event<reshade::addon_event::init_device>(&OnInitDevice);
      reshade::register_event<reshade::addon_event::init_swapchain>(&OnInitSwapchain);
      reshade::register_event<reshade::addon_event::destroy_device>(&OnDestroyDevice);
      break;
    case DLL_PROCESS_DETACH:
      reshade::unregister_event<reshade::addon_event::init_swapchain>(&OnInitSwapchain);
      reshade::unregister_event<reshade::addon_event::init_device>(&OnInitDevice);
      reshade::unregister_event<reshade::addon_event::destroy_device>(&OnDestroyDevice);
      reshade::unregister_addon(h_module);
      break;
  }

  renodx::utils::settings::Use(fdw_reason, &settings, []() {
    renodx::utils::settings::UpdateSettings({{"ToneMapType", 0.f}});
  });
  renodx::utils::random::Use(fdw_reason, {&shader_injection.random_seed});
  renodx::mods::shader::Use(fdw_reason, custom_shaders, &shader_injection);

  return TRUE;
}
