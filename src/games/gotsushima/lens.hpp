/*
 * Copyright (C) 2026 Hartapfel
 * SPDX-License-Identifier: MIT
 */
#pragma once

#include <array>
#include <atomic>
#include <map>
#include <memory>
#include <mutex>
#include <vector>

#include "../../utils/render.hpp"
#include "../../utils/state.hpp"
#include "./shared.h"

namespace gotsushima::lens {

inline ShaderInjectData* settings = nullptr;
inline std::atomic_bool hdr_output = false;

inline bool EffectsActive() {
  // on_draw runs before the shader replacement's HDR check.
  return hdr_output.load() && settings->tone_map_type == 2.f
         && (settings->sharpening > 0.f || settings->film_grain > 0.f || settings->chromatic_aberration > 0.f);
}

// The snapshot API cannot remap original root signatures to RenoDX's
// clones. Keep the graphics root values for replay against the clone.
struct __declspec(uuid("cf367ca4-8767-4b78-a326-561913f6cffb")) CommandData {
  // Frame generation can encode the scene on a separate branch before
  // HUD composition. Continue on the original recording for HUD draws.
  uint64_t effects_scene = 0;
  bool effects_pending = false;
  bool output_started = false;
  float output_fallback = 0.f;
  bool native_sharpening = false;
  reshade::api::pipeline_layout layout = {};
  std::map<uint32_t, std::vector<uint32_t>> constants;
  std::vector<renodx::utils::state::PushedDescriptorUpdate> descriptors;
  renodx::utils::FlaggedArray<reshade::api::descriptor_table, renodx::utils::state::D3D12_ROOT_PARAMETER_COUNT> tables;

  void SetLayout(reshade::api::pipeline_layout next) {
    if (layout == next) return;
    layout = next;
    constants.clear();
    for (auto& update : descriptors) update.count = 0u;
    tables.clear();
  }
};

struct Target {
  reshade::api::resource copy = {};
  renodx::utils::render::RenderPass pass;
  ShaderInjectData pass_settings = {};
};
struct __declspec(uuid("fd4eaacd-387c-4b39-9c33-c76dcbcc3936")) DeviceData {
  std::recursive_mutex mutex;
  std::map<uint64_t, std::unique_ptr<Target>> targets;
  uint32_t width = 0;
  uint32_t height = 0;
  uint64_t effects_scene = 0;
  reshade::api::resource scene_target = {};
  // The first scene-only output can also use a different command list. This
  // reservation is only for output encoding, never for choosing a HUD target.
  reshade::api::command_list* scene_output_owner = nullptr;
  // One additional scene-only output branch may be recorded on another list when
  // DLSS FG is active and the HUD is hidden. Never use this token for HUD draws.
  reshade::api::command_list* output_owner = nullptr;
  // A failed pass cannot restore the native dispatch retroactively. Keep
  // native RCAS on the next attempt, including both FG output branches.
  bool pre_hud_failed = false;
  bool native_sharpening = false;
  bool logged = false;
  bool logged_fallback = false;
  bool logged_continuation = false;
  bool logged_output_continuation = false;
  bool map_pending = false;
  bool logged_map = false;
  bool logged_early_ui = false;
  bool warned = false;
};

inline reshade::api::pipeline_layout ReplacementLayout(reshade::api::pipeline_layout layout) {
  renodx::utils::pipeline_layout::GetPipelineLayoutData(layout, [&layout](const auto* data) {
    if (data->replacement_layout.handle != 0) layout = data->replacement_layout;
  });
  return layout;
}

inline void OnInitCommandList(reshade::api::command_list* cmd_list) {
  cmd_list->create_private_data<CommandData>();
}
inline void OnDestroyCommandList(reshade::api::command_list* cmd_list) {
  if (auto* data = cmd_list->get_device()->get_private_data<DeviceData>()) {
    const std::lock_guard lock(data->mutex);
    if (data->scene_output_owner == cmd_list) data->scene_output_owner = nullptr;
    if (data->output_owner == cmd_list) data->output_owner = nullptr;
  }
  cmd_list->destroy_private_data<CommandData>();
}
inline void OnResetCommandList(reshade::api::command_list* cmd_list) {
  if (auto* data = cmd_list->get_device()->get_private_data<DeviceData>()) {
    const std::lock_guard lock(data->mutex);
    if (data->scene_output_owner == cmd_list) data->scene_output_owner = nullptr;
    if (data->output_owner == cmd_list) data->output_owner = nullptr;
  }
  if (auto* data = cmd_list->get_private_data<CommandData>()) {
    data->effects_pending = false;
    data->output_started = false;
    data->output_fallback = 0.f;
    data->SetLayout({});
  }
}
// Replay the game's root values after the private graphics pass.
inline void RestoreGraphicsState(reshade::api::command_list* cmd_list,
    renodx::utils::state::CommandListState saved, const CommandData& roots,
    const reshade::api::pipeline& graphics_pipeline) {
  using namespace reshade::api;
  // Restore the actual cloned root signatures used by mods::shader, not the
  // original signatures observed in API events. Switching to the latter would
  // invalidate the game's root values before its HUD draw.
  saved.graphics_pipeline_layout = ReplacementLayout(saved.graphics_pipeline_layout);
  saved.compute_pipeline_layout = ReplacementLayout(saved.compute_pipeline_layout);
  saved.Apply(cmd_list);
  cmd_list->bind_pipeline(pipeline_stage::all_graphics, graphics_pipeline);
  const auto layout = ReplacementLayout(roots.layout);
  for (const auto& [param, table] : roots.tables.entries()) {
    if (table.handle != 0) cmd_list->bind_descriptor_tables(shader_stage::all_graphics, layout, static_cast<uint32_t>(param), 1, &table);
  }
  for (const auto& [param, values] : roots.constants) {
    cmd_list->push_constants(shader_stage::all_graphics, layout, param, 0, static_cast<uint32_t>(values.size()), values.data());
  }
  for (const auto& update : roots.descriptors) {
    if (update.count == 0u) continue;
    renodx::utils::state::ReplayPushDescriptors(cmd_list, shader_stage::all_graphics, layout, update.layout_param,
                                              {.binding = update.binding,
                                               .array_offset = update.array_offset,
                                               .count = update.count,
                                               .type = update.type,
                                               .descriptors = update.descriptor_data.Data()});
  }
}

inline void OnPushConstants(reshade::api::command_list* cmd_list, reshade::api::shader_stage stages,
                            reshade::api::pipeline_layout layout, uint32_t param,
                            uint32_t first, uint32_t count, const void* values) {
  if (!EffectsActive() || (stages & reshade::api::shader_stage::all_graphics) == reshade::api::shader_stage(0)) return;
  auto* data = cmd_list->get_private_data<CommandData>();
  if (data == nullptr) return;
  data->SetLayout(layout);
  auto& stored = data->constants[param];
  stored.resize(std::max<size_t>(stored.size(), first + count));
  std::copy_n(static_cast<const uint32_t*>(values), count, stored.begin() + first);
}
inline void OnPushDescriptors(reshade::api::command_list* cmd_list, reshade::api::shader_stage stages,
                              reshade::api::pipeline_layout layout, uint32_t param,
                              const reshade::api::descriptor_table_update& update) {
  if (!EffectsActive() || (stages & reshade::api::shader_stage::all_graphics) == reshade::api::shader_stage(0)) return;
  auto* data = cmd_list->get_private_data<CommandData>();
  if (data == nullptr) return;
  data->SetLayout(layout);
  // Retain typed storage across draws, root signature changes and list resets.
  // ReShade owns the event payload and can reuse it immediately on return.
  if (update.count == 0u || update.descriptors == nullptr || param >= renodx::utils::state::D3D12_ROOT_PARAMETER_COUNT) return;
  if (data->descriptors.size() <= param) data->descriptors.resize(param + 1u);
  data->descriptors[param].Store(param, update);
}
inline void OnBindDescriptorTables(reshade::api::command_list* cmd_list, reshade::api::shader_stage stages,
                                   reshade::api::pipeline_layout layout, uint32_t first,
                                   uint32_t count, const reshade::api::descriptor_table* tables) {
  if (!EffectsActive() || (stages & reshade::api::shader_stage::all_graphics) == reshade::api::shader_stage(0)) return;
  auto* data = cmd_list->get_private_data<CommandData>();
  if (data == nullptr) return;
  data->SetLayout(layout);
  constexpr auto kMaxParams = renodx::utils::state::D3D12_ROOT_PARAMETER_COUNT;
  if (first < kMaxParams && count <= kMaxParams - first && tables != nullptr) data->tables.setRange(first, {tables, count});
}

inline void OnInitDevice(reshade::api::device* device) {
  device->create_private_data<DeviceData>();
}
inline void OnDestroyResource(reshade::api::device* device, reshade::api::resource resource) {
  auto* data = device->get_private_data<DeviceData>();
  if (data == nullptr) return;
  const std::lock_guard lock(data->mutex);
  if (data->scene_target == resource) data->scene_target = {};
  const auto found = data->targets.find(resource.handle);
  if (found == data->targets.end()) return;
  auto target = std::move(found->second);
  data->targets.erase(found);
  // The scratch texture follows the lifetime of the game target whose queue
  // ordering also protects its reuse. Never recycle descriptors across targets.
  target->pass.DestroyAll(device);
  device->destroy_resource(target->copy);
}
inline void OnDestroyDevice(reshade::api::device* device) {
  auto* data = device->get_private_data<DeviceData>();
  if (data == nullptr) return;
  while (!data->targets.empty()) OnDestroyResource(device, {data->targets.begin()->first});
  device->destroy_private_data<DeviceData>();
}
inline void OnInitSwapchain(reshade::api::swapchain* swapchain, bool) {
  auto* data = swapchain->get_device()->get_private_data<DeviceData>();
  if (data == nullptr) return;
  const auto desc = swapchain->get_device()->get_resource_desc(swapchain->get_back_buffer(0));
  const std::lock_guard lock(data->mutex);
  data->width = desc.texture.width;
  data->height = desc.texture.height;
  data->map_pending = false;
  data->pre_hud_failed = false;
  data->native_sharpening = false;
  ++data->effects_scene;
  data->scene_target = {};
  data->scene_output_owner = nullptr;
  data->output_owner = nullptr;
}
// Reconstruction can move the map to a different texture before its
// labels are drawn. Mark the next scene even across command lists.
inline bool OnMapArtwork(reshade::api::command_list* cmd_list) {
  if (auto* data = cmd_list->get_device()->get_private_data<DeviceData>()) {
    const std::lock_guard lock(data->mutex);
    data->map_pending = true;
  }
  return false;  // on_replace: keep the original map draw.
}

inline bool OnScene(reshade::api::command_list* cmd_list) {
  if (auto* data = cmd_list->get_device()->get_private_data<DeviceData>()) {
    const std::lock_guard lock(data->mutex);
    ++data->effects_scene;
    const bool active = EffectsActive() && !data->map_pending;
    if (data->map_pending && !data->logged_map) {
      reshade::log::message(reshade::log::level::info, "[Ghost Effects] Map artwork excluded before reconstruction and HUD composition.");
      data->logged_map = true;
    }
    data->map_pending = false;
    data->native_sharpening = false;
    data->scene_target = {};
    if (active) {
      // TAA also binds an auxiliary luma target. The scene is always RTV 0.
      const auto scene = renodx::utils::state::GetRenderTarget(cmd_list, 0u);
      if (scene.handle != 0u) data->scene_target = cmd_list->get_device()->get_resource_from_view(scene);
    }
    data->scene_output_owner = active ? cmd_list : nullptr;
    data->output_owner = nullptr;
    if (auto* command = cmd_list->get_private_data<CommandData>()) {
      command->effects_scene = data->effects_scene;
      command->effects_pending = active;
      command->output_started = false;
      command->output_fallback = 0.f;
    }
  }
  return true;
}
inline bool BypassSharpening(reshade::api::command_list* cmd_list) {
  if (!EffectsActive() || settings->sharpening <= 0.f) return false;
  auto* data = cmd_list->get_device()->get_private_data<DeviceData>();
  if (data == nullptr) return false;
  const std::lock_guard lock(data->mutex);
  if (data->scene_output_owner == nullptr && data->output_owner == nullptr) return false;
  if (data->pre_hud_failed) data->native_sharpening = true;
  return !data->native_sharpening;
}
inline bool OnOutput(reshade::api::command_list* cmd_list) {
  auto* command = cmd_list->get_private_data<CommandData>();
  if (command == nullptr) return true;
  command->output_fallback = 0.f;
  if (auto* data = cmd_list->get_device()->get_private_data<DeviceData>()) {
    const std::lock_guard lock(data->mutex);
    // DLSS FG can encode a scene-only branch before HUD composition, then
    // encodes the visible branch afterward. The first encode must not consume
    // the untouched composition target's effects. The HUD continuation is local to
    // this recording; one extra scene-only output can cross command lists.
    // A new scene invalidates both forms of continuation.
    const bool initial_output = data->scene_output_owner != nullptr;
    const bool continued_output = data->output_owner != nullptr;
    const bool local_pending = command->effects_pending
                               && command->effects_scene == data->effects_scene;
    // Local ownership survives both encodes for a later HUD draw. It must
    // never authorize a third encode on the original recording.
    const bool pending = initial_output || continued_output;
    command->output_fallback = pending && EffectsActive() ? 1.f : 0.f;
    command->native_sharpening = data->native_sharpening;
    if (command->output_fallback != 0.f) data->pre_hud_failed = false;
    data->scene_output_owner = nullptr;
    // The first encode reserves one more output for this scene. Consuming that
    // reservation must not renew it, even if the outputs use different lists.
    data->output_owner = initial_output && command->output_fallback != 0.f ? cmd_list : nullptr;
    if (continued_output && command->output_fallback != 0.f && !data->logged_output_continuation) {
      reshade::log::message(reshade::log::level::info, "[Ghost Effects] Second scene-only output received effects with no HUD composition.");
      data->logged_output_continuation = true;
    }
    command->effects_scene = data->effects_scene;
    // Consuming the cross-list output reservation does not grant permission
    // to modify a later HUD target on that otherwise unrelated recording.
    command->effects_pending = local_pending;
    command->output_started = true;
    if (command->output_fallback != 0.f && !data->logged_fallback) {
      reshade::log::message(reshade::log::level::info, "[Ghost Effects] Scene-only output effects active after upscaling, before display encoding (HUD hidden / frame-generation branch).");
      data->logged_fallback = true;
    }
  }
  return true;
}

inline bool InjectOutput(reshade::api::command_list* cmd_list) {
  auto* command = cmd_list->get_private_data<CommandData>();
  if (command == nullptr || command->output_fallback == 0.f) return true;
  const auto* info = renodx::utils::state::GetBoundPipelineInfo(cmd_list, reshade::api::pipeline_stage::pixel_shader);
  if (info == nullptr || !renodx::utils::shader::BuildReplacementPipeline(info->pipeline)) return true;
  const auto& details = info->details;
  if (details.injection_layout.handle == 0u || details.injection_index < 0) return true;

  // The shared user settings are read by all recording threads. Never put a
  // per-draw decision there: another output/scene callback can overwrite it
  // before mods::shader uploads the constants. Upload a local snapshot instead.
  ShaderInjectData output_settings = *settings;
  if (command->native_sharpening) output_settings.sharpening = 0.f;
  output_settings.post_effects_output_fallback = command->output_fallback;
  renodx::utils::constants::PushShaderInjections(
      cmd_list, details.injection_layout, static_cast<uint32_t>(details.injection_index), false,
      {reinterpret_cast<float*>(&output_settings), sizeof(output_settings) / sizeof(float)},
      details.injection_constant_buffer_offset);
  return false;  // This draw's constants are already uploaded.
}

inline bool BeforeHUD(reshade::api::command_list* cmd_list) {
  if (!EffectsActive()) return true;
  using namespace reshade::api;
  auto* device = cmd_list->get_device();
  auto* data = device->get_private_data<DeviceData>();
  auto* roots = cmd_list->get_private_data<CommandData>();
  if (data == nullptr || roots == nullptr || device->get_api() != device_api::d3d12) return true;
  const std::lock_guard lock(data->mutex);
  // A same-size map layer on another recording is not necessarily the scene.
  // Only the list that recorded it (or its own output branch) may inject before HUD.
  const bool pending = roots->effects_pending && roots->effects_scene == data->effects_scene;
  const bool continued_output = pending && roots->output_started;
  if (!pending && data->scene_output_owner == nullptr && data->output_owner == nullptr) return true;
  const auto targets = renodx::utils::state::GetRenderTargets(cmd_list);
  if (targets.size() != 1u || targets.front().handle == 0u) return true;
  const auto target_resource = device->get_resource_from_view(targets.front());
  if (target_resource.handle == 0) return true;
  // FSR can draw map tiles into the lower-resolution scene itself. Check
  // its identity before filtering for a full-resolution HUD target.
  if (target_resource == data->scene_target) {
    data->scene_output_owner = nullptr;
    data->output_owner = nullptr;
    ++data->effects_scene;
    roots->effects_pending = false;
    if (!data->logged_early_ui) {
      reshade::log::message(reshade::log::level::info, "[Ghost Effects] Early map/UI composition excluded from post-upscale effects and output fallbacks.");
      data->logged_early_ui = true;
    }
    return true;
  }
  const auto desc = device->get_resource_desc(target_resource);
  // The live capture's post-upscale HUD composition target. Offscreen UI
  // textures rendered before the scene, smaller layers and final output are excluded.
  if (desc.type != resource_type::texture_2d || desc.texture.width != data->width
      || desc.texture.height != data->height
      || desc.texture.format != format::r10g10b10a2_unorm || desc.texture.samples != 1 || desc.texture.levels != 1 || desc.texture.depth_or_layers != 1) return true;
  // A full-resolution HUD draw means a later output can no longer assume its
  // input is scene-only, even if that HUD was recorded on a different list.
  data->scene_output_owner = nullptr;
  ++data->effects_scene;
  data->output_owner = nullptr;
  data->pre_hud_failed = true;
  if (!pending) return true;
  roots->effects_pending = false;
  if (roots->layout.handle == 0) return true;

  // Only materialize the remappable state for the single eligible HUD draw.
  const auto graphics_pipeline = renodx::utils::state::GetBoundShaderPipeline(cmd_list, pipeline_stage::pixel_shader);
  if (graphics_pipeline.handle == 0u) return true;
  auto* state = renodx::utils::state::GetCurrentState(cmd_list);
  if (state == nullptr) return true;
  auto saved = *state;
  auto& target = data->targets[target_resource.handle];
  if (!target) {
    target = std::make_unique<Target>();
    auto copy_desc = desc;
    copy_desc.usage = resource_usage::copy_dest | resource_usage::shader_resource;
    copy_desc.flags = resource_flags::none;
    copy_desc.heap = memory_heap::gpu_only;
    if (!device->create_resource(copy_desc, nullptr, resource_usage::shader_resource, &target->copy)) {
      data->targets.erase(target_resource.handle);
      if (!data->warned) {
        reshade::log::message(reshade::log::level::warning, "[Ghost Effects] Could not create scene copy; effect skipped.");
        data->warned = true;
      }
      return true;
    }
    device->set_resource_name(target->copy, "Ghost post-upscale effects scene copy");
    target->pass.pipeline_subobjects.vertex_shader = __0x7C4BC81C;
    target->pass.pipeline_subobjects.pixel_shader = __0xE4B02509;
    target->pass.render_target_slots.resources = {target_resource};
    target->pass.render_target_slots.view_descs = {resource_view_desc(resource_view_type::texture_2d, desc.texture.format, 0, 1, 0, 1)};
    target->pass.shader_resource_slots.resources = {target->copy};
    target->pass.shader_resource_slots.view_descs = target->pass.render_target_slots.view_descs;
    target->pass.use_render_pass = false;
    target->pass.revert_state_after_render = false;
  }
  const std::array resources = {target_resource, target->copy};
  const std::array before = {resource_usage::render_target, resource_usage::shader_resource};
  const std::array copying = {resource_usage::copy_source, resource_usage::copy_dest};
  cmd_list->barrier(2, resources.data(), before.data(), copying.data());
  cmd_list->copy_resource(target_resource, target->copy);
  cmd_list->barrier(2, resources.data(), copying.data(), before.data());
  target->pass_settings = *settings;
  if (data->native_sharpening) target->pass_settings.sharpening = 0.f;
  target->pass.push_constants[{13, 50}] = std::span<const float>(
      reinterpret_cast<const float*>(&target->pass_settings), sizeof(ShaderInjectData) / sizeof(float));
  const bool rendered = target->pass.Render(cmd_list);
  data->pre_hud_failed = !rendered;

  RestoreGraphicsState(cmd_list, std::move(saved), *roots, graphics_pipeline);
  if (rendered && continued_output && !data->logged_continuation) {
    reshade::log::message(reshade::log::level::info, "[Ghost Effects] Pre-HUD effects continued after the frame-generation output branch.");
    data->logged_continuation = true;
  }
  if (rendered && !data->logged) {
    reshade::log::message(reshade::log::level::info, "[Ghost Effects] Post-upscale scene pass active before full-resolution HUD composition.");
    data->logged = true;
  } else if (!rendered && !data->warned) {
    reshade::log::message(reshade::log::level::warning, "[Ghost Effects] Post-upscale pass failed; scene left unchanged.");
    data->warned = true;
  }
  return true;
}

inline void Use(DWORD reason, ShaderInjectData* injection) {
  settings = injection;
  renodx::utils::resource::Use(reason);
  renodx::utils::state::Use(reason);
  if (reason == DLL_PROCESS_ATTACH) {
    reshade::register_event<reshade::addon_event::init_device>(OnInitDevice);
    reshade::register_event<reshade::addon_event::destroy_device>(OnDestroyDevice);
    reshade::register_event<reshade::addon_event::destroy_resource>(OnDestroyResource);
    reshade::register_event<reshade::addon_event::init_command_list>(OnInitCommandList);
    reshade::register_event<reshade::addon_event::destroy_command_list>(OnDestroyCommandList);
    reshade::register_event<reshade::addon_event::reset_command_list>(OnResetCommandList);
    reshade::register_event<reshade::addon_event::init_swapchain>(OnInitSwapchain);
    reshade::register_event<reshade::addon_event::push_constants>(OnPushConstants);
    reshade::register_event<reshade::addon_event::push_descriptors>(OnPushDescriptors);
    reshade::register_event<reshade::addon_event::bind_descriptor_tables>(OnBindDescriptorTables);
  } else if (reason == DLL_PROCESS_DETACH) {
    reshade::unregister_event<reshade::addon_event::init_device>(OnInitDevice);
    reshade::unregister_event<reshade::addon_event::destroy_device>(OnDestroyDevice);
    reshade::unregister_event<reshade::addon_event::destroy_resource>(OnDestroyResource);
    reshade::unregister_event<reshade::addon_event::init_command_list>(OnInitCommandList);
    reshade::unregister_event<reshade::addon_event::destroy_command_list>(OnDestroyCommandList);
    reshade::unregister_event<reshade::addon_event::reset_command_list>(OnResetCommandList);
    reshade::unregister_event<reshade::addon_event::init_swapchain>(OnInitSwapchain);
    reshade::unregister_event<reshade::addon_event::push_constants>(OnPushConstants);
    reshade::unregister_event<reshade::addon_event::push_descriptors>(OnPushDescriptors);
    reshade::unregister_event<reshade::addon_event::bind_descriptor_tables>(OnBindDescriptorTables);
  }
}
}  // namespace gotsushima::lens
