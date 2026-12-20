/*
 * Copyright (C) 2024 Musa Haji
 * SPDX-License-Identifier: MIT
 */

#define ImTextureID ImU64

#define DEBUG_LEVEL_0

#include <d3d12.h>
#include <algorithm>
#include <atomic>
#include <cmath>
#include <format>
#include <unordered_map>

#include <deps/imgui/imgui.h>
#include <include/reshade.hpp>

#include <embed/shaders.h>

#include "../../mods/shader.hpp"
#include "../../utils/date.hpp"
#include "../../utils/random.hpp"
#include "../../utils/settings.hpp"
#include "../../utils/state.hpp"
#include "../../utils/swapchain.hpp"
#include "./shared.h"

namespace {

const renodx::mods::shader::CustomShaders embedded_shaders = {__ALL_CUSTOM_SHADERS};
constexpr uint32_t FLIP_SHADER = 0x794C7595u;
constexpr uint32_t FSR_UI_MERGE = 0x55D93252u;
renodx::mods::shader::CustomShaders presentation_shaders = {
    {FLIP_SHADER, embedded_shaders.at(FLIP_SHADER)},
    {FSR_UI_MERGE, embedded_shaders.at(FSR_UI_MERGE)},
};

ShaderInjectData shader_injection = {};
bool IsVanillaPlus() { return shader_injection.tone_map_type == 1.f; }

struct __declspec(uuid("04e754fb-ddc7-4a87-a906-733efad4f481")) LookData {
  reshade::api::resource buffer = {};
  reshade::api::pipeline_layout layout = {};
  std::unordered_map<uint32_t, reshade::api::pipeline> pipelines;
  bool pipelines_ready = false;
  std::atomic_bool ready = false;
  std::atomic_bool hdr_output = false;
};

void OnInitDevice(reshade::api::device* device) {
  using namespace reshade::api;
  auto* look = device->create_private_data<LookData>();
  if (device->get_api() != device_api::d3d12) return;
  // Both games bind SRVs, CBVs, UAVs and samplers in four separate tables.
  // Extend only the addon's compute signature. Original pipelines also use the
  // game's signatures during DXR and indirect command execution.
  const descriptor_range tables[] = {
      {.count = 128, .type = descriptor_type::shader_resource_view},
      {.count = 14, .type = descriptor_type::constant_buffer},
      {.count = 16, .type = descriptor_type::unordered_access_view},
      {.count = 16, .type = descriptor_type::sampler},
  };
  const pipeline_layout_param params[] = {
      {1, &tables[0]},
      {1, &tables[1]},
      {1, &tables[2]},
      {1, &tables[3]},
      constant_range{.dx_register_index = 13, .dx_register_space = 50, .count = sizeof(ShaderInjectData) / 4},
      descriptor_range{.dx_register_space = 50, .count = 1, .type = descriptor_type::buffer_unordered_access_view},
  };
  if (!device->create_pipeline_layout(6, params, &look->layout)
      || !device->create_resource(resource_desc(32u * 32u * 32u * 4u * sizeof(float), memory_heap::gpu_only, resource_usage::unordered_access),
                                  nullptr, resource_usage::unordered_access, &look->buffer)) {
    reshade::log::message(reshade::log::level::error, "Spider-Man HDR: unable to initialize HDR processing.");
    return;
  }
  for (const auto& [hash, shader] : embedded_shaders) {
    if (presentation_shaders.contains(hash)) continue;
    shader_desc desc = {shader.code.data(), shader.code.size()};
    pipeline_subobject subobject = {pipeline_subobject_type::compute_shader, 1, &desc};
    pipeline replacement = {};
    if (device->create_pipeline(look->layout, 1, &subobject, &replacement)) {
      look->pipelines.emplace(hash, replacement);
    } else {
      reshade::log::message(reshade::log::level::error, std::format("Spider-Man HDR: unable to create HDR pipeline {:08X}.", hash).c_str());
    }
  }
  look->pipelines_ready = look->pipelines.size() + presentation_shaders.size() == embedded_shaders.size();
}

void OnDestroyDevice(reshade::api::device* device) {
  auto* look = device->get_private_data<LookData>();
  for (const auto& [hash, pipeline] : look->pipelines) device->destroy_pipeline(pipeline);
  if (look->layout.handle) device->destroy_pipeline_layout(look->layout);
  if (look->buffer.handle) device->destroy_resource(look->buffer);
  device->destroy_private_data<LookData>();
}

bool OnDispatch(reshade::api::command_list* cmd, uint32_t x, uint32_t y, uint32_t z) {
  using namespace reshade::api;
  namespace state = renodx::utils::state;
  auto* look = cmd->get_device()->get_private_data<LookData>();
  if (!look->pipelines_ready || !look->hdr_output.load()) return false;
  state::CommandListStateCache cache;
  const auto hash = state::GetCurrentShaderHash(cmd, pipeline_stage::compute_shader, &cache);
  const auto it = look->pipelines.find(hash);
  if (it == look->pipelines.end()) return false;
  const bool builder = hash == 0x2FB33141u || hash == 0x367404A4u || hash == 0x0BAE0186u
                       || hash == 0x95586763u || hash == 0x83FBD99Du || hash == 0x0B03155Cu;
  if (!builder && (!IsVanillaPlus() || !look->ready.load())) return false;
  const auto compute = state::GetBoundShaderPipeline(cmd, pipeline_stage::compute_shader, &cache);
  const auto bindings = state::CopyBoundDescriptorTables(cmd, state::PipelineBindPoint::COMPUTE, &cache);
  if (!compute.handle || !bindings || !bindings->known || !bindings->layout.handle || bindings->tables.size() != 4) return false;
  descriptor_table tables[4];
  for (uint32_t i = 0; i < 4; ++i) {
    tables[i] = bindings->tables[i];
    if (!tables[i].handle) return false;
  }

  if (builder) cmd->barrier(look->buffer, resource_usage::unordered_access, resource_usage::unordered_access);
  cmd->bind_pipeline(pipeline_stage::compute_shader, it->second);
  cmd->bind_descriptor_tables(shader_stage::all_compute, look->layout, 0, 4, tables);
  cmd->push_constants(shader_stage::all_compute, look->layout, 4, 0, sizeof(shader_injection) / 4, &shader_injection);
  reinterpret_cast<ID3D12GraphicsCommandList*>(cmd->get_native())->SetComputeRootUnorderedAccessView(5, reinterpret_cast<ID3D12Resource*>(look->buffer.handle)->GetGPUVirtualAddress());
  cmd->dispatch(x, y, z);
  cmd->bind_pipeline(pipeline_stage::compute_shader, compute);
  cmd->bind_descriptor_tables(shader_stage::all_compute, bindings->layout, 0, 4, tables);
  if (builder) {
    cmd->barrier(look->buffer, resource_usage::unordered_access, resource_usage::unordered_access);
    if (!look->ready.exchange(true)) reshade::log::message(reshade::log::level::info, "Spider-Man HDR: HDR display grading LUT ready.");
  }
  // The engine always builds its own LUT. Replace only HDR scene dispatches.
  return !builder;
}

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
                        std::format("Spider-Man HDR: detected display peak {:.1f} nits, active peak {:.1f} nits.",
                                    *peak, setting->GetValue())
                            .c_str());
  initialized_peak = true;
}

}  // namespace

extern "C" __declspec(dllexport) constexpr const char* NAME = "RenoDX - Marvel's Spider-Man Remastered and Miles Morales";
extern "C" __declspec(dllexport) constexpr const char* DESCRIPTION =
    "RenoDX for Marvel's Spider-Man Remastered and Miles Morales. Adds ACES HDR tone mapping, independent scene and HUD brightness, and color grading.";

BOOL APIENTRY DllMain(HMODULE h_module, DWORD fdw_reason, LPVOID lpv_reserved) {
  switch (fdw_reason) {
    case DLL_PROCESS_ATTACH:

      if (!initialized) {
        const auto use_hdr = [](reshade::api::command_list* cmd) {
          const auto* look = cmd->get_device()->get_private_data<LookData>();
          return IsVanillaPlus() && look->hdr_output.load() && look->ready.load();
        };
        presentation_shaders.at(FLIP_SHADER).on_replace = use_hdr;
        presentation_shaders.at(FLIP_SHADER).on_inject = [](reshade::api::command_list*) { return false; };
        presentation_shaders.at(FSR_UI_MERGE).on_replace = use_hdr;
        // Only the FSR presenter uses two pixel SRVs, a pixel root CBV and a static sampler.
        renodx::mods::shader::on_create_pipeline_layout = [](reshade::api::device*, std::span<reshade::api::pipeline_layout_param> params) {
          using namespace reshade::api;
          if (params.size() != 3 || params[0].type != pipeline_layout_param_type::descriptor_table
              || params[0].descriptor_table.count != 1 || params[1].type != pipeline_layout_param_type::push_descriptors
              || params[2].type != pipeline_layout_param_type::push_descriptors_with_static_samplers) return false;
          const auto& textures = params[0].descriptor_table.ranges[0];
          const auto& constants = params[1].push_descriptors;
          return textures.type == descriptor_type::shader_resource_view && textures.dx_register_index == 0
                 && textures.dx_register_space == 0 && textures.count == 2 && textures.visibility == shader_stage::pixel
                 && constants.type == descriptor_type::constant_buffer && constants.dx_register_index == 0
                 && constants.dx_register_space == 0 && constants.count == 1 && constants.visibility == shader_stage::pixel;
        };
        // The companion LUT and compositor need the game's four compute tables.
        renodx::utils::state::use_pipeline_tracking = true;
        renodx::utils::state::use_descriptor_tables = true;
        renodx::mods::shader::expected_constant_buffer_index = 13;
        renodx::mods::shader::expected_constant_buffer_space = 50;
        renodx::mods::shader::force_pipeline_cloning = true;
        initialized = true;
      }

      if (!reshade::register_addon(h_module)) return FALSE;
      reshade::register_event<reshade::addon_event::dispatch>(&OnDispatch);
      reshade::register_event<reshade::addon_event::init_device>(&OnInitDevice);
      reshade::register_event<reshade::addon_event::init_swapchain>(&OnInitSwapchain);
      reshade::register_event<reshade::addon_event::destroy_device>(&OnDestroyDevice);
      break;
    case DLL_PROCESS_DETACH:
      reshade::unregister_event<reshade::addon_event::dispatch>(&OnDispatch);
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
  renodx::utils::state::Use(fdw_reason);
  renodx::mods::shader::Use(fdw_reason, presentation_shaders, &shader_injection);

  return TRUE;
}
