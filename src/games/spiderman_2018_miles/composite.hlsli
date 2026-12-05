#include "./hdr.hlsli"
#include "./tone_map_cb.hlsli"

Texture2D<float3> g_TmRadianceMap : register(t6);
Texture2D<float3> bloom_map : register(t7);
#if POST_UI
Texture2D<float3> pre_ui_map : register(t8);
cbuffer GlobalViewportCBuffer : register(b0) {
  float temporal_index : packoffset(c21.z);
  float temporal_cycle : packoffset(c25.w);
};
#else
Texture2D<float3> chromatic_map : register(t8);
#endif
Texture3D<float3> color_filter : register(t9);
Texture2D<float4> grain_map : register(t10);
StructuredBuffer<float> adapted_luminance : register(t11);
Texture2D<float4> overlay_map : register(t12);
Texture2D<float3> blurred_radiance : register(t13);
RWTexture2D<float4> output_image : register(u0);
RWTexture2D<float4> hudless : register(u1);
SamplerState g_PointClampSampler : register(s0);
SamplerState g_LinearClampSampler : register(s2);
SamplerState linear_wrap : register(s3);

#if !POST_UI
#include "./sharpening.hlsli"
#if SHARPEN
groupshared float log_luma[128];

// Each lane loads two texels of the 10x10 tile, including its one-pixel border.
float NativeSharpening(uint2 pixel, uint lane) {
  uint2 tile = uint2(2u * (lane % 5u), lane / 5u);
  float2 uv = (float2((pixel & ~7u) + tile) + 0.5f) * g_TM.m_PixelScale.xy;
  const float3 weights = float3(0.2126f, 0.7152f, 0.0722f);
  uint i = tile.y * 10u + tile.x;
  log_luma[i] = log2(max(1e-5f, dot(weights, g_TmRadianceMap.SampleLevel(g_PointClampSampler, uv, 0, int2(-1, -1)))));
  log_luma[i + 1u] = log2(max(1e-5f, dot(weights, g_TmRadianceMap.SampleLevel(g_PointClampSampler, uv, 0, int2(0, -1)))));
  GroupMemoryBarrierWithGroupSync();
  uint start = (pixel.y & 7u) * 10u + (pixel.x & 7u);
  float center = log_luma[start + 11u];
  float gain = (g_TM.m_SharpenCenter - 1.f) * center;
  [unroll] for (uint y = 0; y < 3; ++y) {
    [unroll] for (uint x = 0; x < 3; ++x) {
      if (x == 1 && y == 1) continue;
      float weight = (x == 1 || y == 1) ? g_TM.m_SharpenSide : g_TM.m_SharpenCorner;
      gain += weight * clamp(log_luma[start + 10u * y + x], center - 0.6f, center + 0.6f);
    }
  }
  return exp2(gain);
}
#endif
float3 SampleScene(uint2 pixel, uint lane, float2 uv) {
  float gain = 1.f;
  if (shader_injection.sharpening_type != 0.f) {
    gain = LiliumSharpeningGain(uv);
  }
#if SHARPEN
  else {
    gain = NativeSharpening(pixel, lane);
  }
#endif
  float3 scene = g_TmRadianceMap.SampleLevel(g_LinearClampSampler, uv, 0) * gain;
#if CHROM_AB
  float2 radius = (2.f * uv - 1.f) * float2(1.f, g_TM.m_InvAspectRatio);
  float amount = saturate(g_TM.m_ChromAbRadScale * dot(radius, radius) - g_TM.m_ChromAbRadBias);
  if (amount * shader_injection.chromatic_aberration > 0.f) {
    float2 shift = radius * (amount * g_TM.m_ChromAbUvScale * shader_injection.chromatic_aberration);
    float3 separated;
    separated.r = chromatic_map.SampleLevel(g_LinearClampSampler, uv, 0).r;
    separated.g = chromatic_map.SampleLevel(g_LinearClampSampler, uv - 0.5f * shift, 0).g;
    separated.b = chromatic_map.SampleLevel(g_LinearClampSampler, uv - shift, 0).b;
    scene = lerp(scene, separated, saturate(amount * 1.6666f) * min(shader_injection.chromatic_aberration, 1.f));
  }
#endif
#if BLOOM
  scene += shader_injection.bloom * bloom_map.SampleLevel(g_LinearClampSampler, uv, 0);
#endif
  return scene;
}
#else
float3 SampleScene(uint2 pixel, uint lane, float2 uv) {
  float3 scene = pre_ui_map.SampleLevel(g_LinearClampSampler, uv, 0);
  float amount = saturate((abs(2.f * uv.x - 1.f) - g_TM.m_AspectBlurStart) / (g_TM.m_AspectBlurEnd - g_TM.m_AspectBlurStart));
  if (amount <= 0.f) return scene;
  if (g_TM.m_AspectBlurRadius <= 0.f) return scene * (1.f - amount);
  float radius = g_TM.m_AspectBlurRadius * amount;
  uint taps = (uint)ceil(radius * g_TM.m_AspectBlurTapScale);
  if (taps == 0) return scene;
  float angle = 6.2831853f * (frac((temporal_cycle + pixel.x + 2.f * pixel.y) * 0.2f)
                             + 0.1f * ((pixel.x + pixel.y + (uint)temporal_index) & 1u));
  float2 dir = float2(cos(angle), sin(angle));
  float3 sum = 0.f;
  for (uint i = 0; i < taps; ++i) {
    sum += pre_ui_map.SampleLevel(g_LinearClampSampler, uv + dir * g_TM.m_PixelScale.xy * radius * sqrt((i + 0.5f) / taps), 0);
    dir = mul(float2x2(-0.73736882f, -0.67549038f, 0.67549038f, -0.73736882f), dir);
  }
  return lerp(scene, sum / taps, saturate(radius));
}
#endif

[numthreads(8, 8, 1)]
void main(uint3 thread : SV_DispatchThreadID, uint lane : SV_GroupIndex) {
  uint2 pixel = thread.xy;
  float2 uv = (float2(pixel) + 0.5f) * g_TM.m_PixelScale.xy;
  float3 scene = SampleScene(pixel, lane, uv);
#if PRE_UI
  output_image[pixel] = float4(scene, 1.f);
#else
  float2 hud_pos = uv * g_TM.m_SrgbOverlayScale + g_TM.m_SrgbOverlayBias;
  float mask = saturate((1.f - max(abs(hud_pos.x), abs(hud_pos.y))) * 4096.f);
  float4 overlay = overlay_map.SampleLevel(g_LinearClampSampler, hud_pos * 0.5f + 0.5f, 0);
  float alpha = 1.f - mask * (1.f - overlay.a);
  float frosted = min(saturate(dot(overlay.rgb * mask, float3(0.2126f, 0.7152f, 0.0722f)) * g_TM.m_FrostedHudScale - g_TM.m_FrostedHudBias),
                      saturate(19.5f - alpha * 20.f));
  if (frosted > 0.f) {
    float3 blurred = 0.f;
    [unroll] for (int y = -1; y <= 1; ++y) {
      [unroll] for (int x = -1; x <= 1; ++x) {
        float weight = (x == 0 ? 0.5f : 0.25f) * (y == 0 ? 0.5f : 0.25f);
        blurred += weight * blurred_radiance.SampleLevel(g_LinearClampSampler, uv, 0, int2(x, y));
      }
    }
    scene = lerp(scene, blurred, frosted);
  }
  float2 pos = (2.f * uv - g_TM.m_VignetteOffset) * float2(g_TM.m_VignetteHorzScale, g_TM.m_VignetteVertScale);
  float r = max(0.f, length(pos) - g_TM.m_VignetteCenterClear);
  float vignette = rcp(1.f + r * r);
  scene *= saturate(1.f - (1.f - vignette * vignette) * shader_injection.vignette);
#if FILM_GRAIN
  if (shader_injection.film_grain_type == 0.f) {
    float phase = g_TM.m_GrainRandom * 2.f - 0.5f;
    float angle = g_TM.m_GrainRandom * 6.2831853f;
    float2 p = uv * float2(1.f, g_TM.m_InvAspectRatio) - phase;
    p = mul(float2x2(cos(angle), -sin(angle), sin(angle), cos(angle)), p) + phase;
    float value = 2.f * grain_map.SampleLevel(linear_wrap, p * g_TM.m_GrainUvScale, 0).r;
    scene *= 1.f + ((value >= 1.f ? value : rcp(2.f - value)) - 1.f) * g_TM.m_GrainStrength;
  }
#endif
  float3 nits = SceneNits(scene * (g_TM.m_AcesMiddleGray * adapted_luminance[1]));
  if (shader_injection.film_grain_type != 0.f && shader_injection.film_grain > 0.f) {
    float3 hash = renodx::random::Hash33(float3(pixel, shader_injection.random_seed * 8192.f));
    nits = renodx::effects::ApplyFilmGrain(nits, hash.xy, hash.z, shader_injection.film_grain * 0.03f, shader_injection.diffuse_white_nits);
  }
  float3 code = renodx::color::gamma::EncodeSafe(nits / shader_injection.graphics_white_nits, HUD_GAMMA);
  float3 composite = mask * (code * (1.f - overlay.a) + overlay.rgb);
  if (g_TM.m_ColorFilterStrength != 0.f) {
    // Native accessibility filter uses the composited pixel to select one color for both outputs.
    float3 scale = max(composite, 1.f);
    float3 filter = color_filter.SampleLevel(g_LinearClampSampler, (composite / scale * 31.f + 0.5f) / 32.f, 0) * scale;
    code = lerp(code, filter, g_TM.m_ColorFilterStrength);
    composite = lerp(composite, filter, g_TM.m_ColorFilterStrength);
  }
  const bool for_fsr = g_TM.m_HdrGamma == 0.f && g_TM.m_WriteHudless != 0.f;
  output_image[pixel] = float4(EncodeSceneOutput(renodx::color::gamma::DecodeSafe(composite, HUD_GAMMA) * shader_injection.graphics_white_nits, for_fsr), 1.f);
  if (g_TM.m_WriteHudless != 0.f) {
    hudless[pixel] = float4(EncodeSceneOutput(renodx::color::gamma::DecodeSafe(code, HUD_GAMMA) * shader_injection.graphics_white_nits, for_fsr), 1.f);
  }
#endif
}
