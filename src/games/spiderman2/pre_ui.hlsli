#ifndef SRC_GAMES_SPIDERMAN2_PRE_UI_HLSLI_
#define SRC_GAMES_SPIDERMAN2_PRE_UI_HLSLI_

#include "./shared.h"

Texture2D<float3> g_TmRadianceMap : register(t1);

Texture2D<float3> g_TmBloomMap : register(t2);

Texture2D<float3> g_TmLensFlareMap : register(t3);

Texture2D<float3> g_TmAnamorphicLensFlareMap : register(t4);

Texture2D<float3> g_TmAnamoprhicLensFlareGarbageMap : register(t5);

Texture2D<float3> g_TmChromaticAbMap : register(t6);

// clang-format off
cbuffer ToneMapCBuffer : register(b2) {
  struct ToneMapCB {
    float2 m_PixelScale;
    uint2 m_MirrorConsts;
    int4 m_DispatchOffset;
    float2 m_GrainTexDims;
    float2 m_GrainTexDimsRcp;
    int2 m_GrainTexOffset;
    float m_GrainStrength;
    float m_InvAspectRatio;
    float m_AcesMiddleGray;
    float m_VignetteHorzScale;
    float m_VignetteVertScale;
    float m_VignetteCenterClear;
    float m_SharpenCenter;
    float m_SharpenSide;
    float m_SharpenCorner;
    float m_HdrGamma;
    float m_ChromAbUvScale;
    float m_ChromAbRadScale;
    float m_ChromAbRadBias;
    float m_ChromAbBlurRamp;
    float2 m_SrgbOverlayScale;
    float2 m_SrgbOverlayBias;
    float4 m_FullScreenFade;
    float m_IsOffscreen;
    float m_PcGamma;
    float m_ToneMappingScale;
    float m_ApplyToneMappingScale;
    float m_HdrWhitePoint;
    float m_AspectBlurStart;
    float m_AspectBlurEnd;
    float m_AspectBlurRadius;
    float m_AspectBlurTapScale;
    int m_AspectBlurMode;
    float2 m_PixelOffset;
    uint m_DoBloom;
    uint m_DoFilmGrain;
    uint m_DoSharpen;
    uint m_DoChromaticAB;
    uint m_DoLensFlare;
    float m_InvAdaptationLum;
    float m_WriteHudless;
    uint m_Pad;
  } g_TM : packoffset(c000.x);
};
// clang-format on

SamplerState g_PointClampSampler : register(s0);

SamplerState g_LinearClampSampler : register(s2);

SamplerState g_LinearWrapSampler : register(s3);

groupshared float _global_0[128];

// Lilium's luminance RCAS, at the native radiance sharpening stage. Normalize
// the exposed BT.709 neighborhood to 125 scene whites, as in Ghost of Tsushima.
float LiliumSharpeningGain(float2 uv) {
  if (shader_injection.sharpening <= 0.f) return 1.f;
  const float3 weights = renodx::color::BT709_TO_XYZ_MAT[1] * (0.18f * g_TM.m_InvAdaptationLum / 125.f);
  const float center = dot(weights, g_TmRadianceMap.SampleLevel(g_LinearClampSampler, uv, 0));
  if (center <= 0.f) return 1.f;
  const float north = dot(weights, g_TmRadianceMap.SampleLevel(g_LinearClampSampler, uv, 0, int2(0, -1)));
  const float south = dot(weights, g_TmRadianceMap.SampleLevel(g_LinearClampSampler, uv, 0, int2(0, 1)));
  const float east = dot(weights, g_TmRadianceMap.SampleLevel(g_LinearClampSampler, uv, 0, int2(1, 0)));
  const float west = dot(weights, g_TmRadianceMap.SampleLevel(g_LinearClampSampler, uv, 0, int2(-1, 0)));
  const float ring_min = min(min(north, south), min(east, west));
  const float ring_max = max(max(north, south), max(east, west));
  const float range = max(ring_max, center) - min(ring_min, center);
  if (range <= 0.f || ring_max <= 0.f || ring_min >= 1.f) return 1.f;

  const float limited_max = min(ring_max, 0.99f);
  const float hit_min = ring_min / (4.f * limited_max);
  const float hit_max = (1.f - limited_max) / (4.f * ring_min - 4.f);
  float lobe = clamp(max(-hit_min, hit_max), -0.1875f, 0.f) * shader_injection.sharpening;
  const float sum = north + south + east + west;
  lobe *= 1.f - 0.5f * saturate(abs(0.25f * sum - center) / range);
  return clamp((sum * lobe + center) / ((4.f * lobe + 1.f) * center), 0.f, 4.f);
}

float3 SamplePreUIScene(uint2 pixel, bool effects) {
  int _39 = select((g_TM.m_MirrorConsts.x != 0), ((uint)((int)(g_TM.m_MirrorConsts.x) - pixel.x)), pixel.x);
  float _168;
  float _245;
  float _246;
  float _247;
  float _248;
  float _262;
  float _263;
  float _264;
  float _360;
  float _361;
  float _362;
  if (effects && shader_injection.sharpening_type != 0.f) {
    float2 uv = (float2(_39, pixel.y) + 0.5f) * g_TM.m_PixelScale;
    _168 = LiliumSharpeningGain(uv);
  } else if (g_TM.m_DoSharpen != 0u) {
    int _41 = _39 & 7;
    int _42 = pixel.y & 7;
    int _44 = _41 | (_42 << 3);
    int _46 = (uint)((int)(_44 * 3277)) >> 14;
    uint _51 = ((uint)(((int)(_46 * -5)) + _44)) << 1;
    float _61 = g_TM.m_PixelScale.x * (float((uint)((_39 - _41) + _51)) + 0.5f);
    float _62 = g_TM.m_PixelScale.y * (float((uint)((pixel.y - _42) + _46)) + 0.5f);
    float3 _65 = g_TmRadianceMap.SampleLevel(g_PointClampSampler, float2(_61, _62), 0.0f, int2(-1, -1));
    float3 _69 = g_TmRadianceMap.SampleLevel(g_PointClampSampler, float2(_61, _62), 0.0f, int2(0, -1));
    uint _80 = _51 + ((int)(_46 * 10));
    _global_0[_80] = log2(max(dot(float3(_65.x, _65.y, _65.z), float3(0.2125999927520752f, 0.7152000069618225f, 0.0722000002861023f)), 9.999999747378752e-06f));
    _global_0[(_80 | 1)] = log2(max(dot(float3(_69.x, _69.y, _69.z), float3(0.2125999927520752f, 0.7152000069618225f, 0.0722000002861023f)), 9.999999747378752e-06f));
    GroupMemoryBarrierWithGroupSync();
    int _85 = _41 + (_42 * 10);
    float _88 = _global_0[(_85 + 11)];
    float _92 = _88 + -0.6000000238418579f;
    float _93 = _88 + 0.6000000238418579f;
    _168 = exp2((((((((((g_TM.m_SharpenCenter * _88) - _88) + (g_TM.m_SharpenCorner * min(max((_global_0[_85]), _92), _93))) + (g_TM.m_SharpenSide * min(max((_global_0[(_85 + 1)]), _92), _93))) + (g_TM.m_SharpenCorner * min(max((_global_0[(_85 + 2)]), _92), _93))) + (g_TM.m_SharpenSide * min(max((_global_0[(_85 + 10)]), _92), _93))) + (g_TM.m_SharpenSide * min(max((_global_0[(_85 + 12)]), _92), _93))) + (g_TM.m_SharpenCorner * min(max((_global_0[(_85 + 20)]), _92), _93))) + (g_TM.m_SharpenSide * min(max((_global_0[(_85 + 21)]), _92), _93))) + (g_TM.m_SharpenCorner * min(max((_global_0[(_85 + 22)]), _92), _93)));
  } else {
    _168 = 1.0f;
  }
  float _176 = g_TM.m_PixelScale.x * (float((uint)_39) + 0.5f);
  float _177 = g_TM.m_PixelScale.y * (float((uint)pixel.y) + 0.5f);
  float3 _180 = g_TmRadianceMap.SampleLevel(g_LinearClampSampler, float2(_176, _177), 0.0f);
  float ca_strength = effects ? shader_injection.chromatic_aberration : 1.f;
  if (g_TM.m_DoChromaticAB != 0u && ca_strength > 0.f) {
    float _190 = (_176 * 2.0f) + -1.0f;
    float _191 = ((_177 * 2.0f) * g_TM.m_InvAspectRatio) - g_TM.m_InvAspectRatio;
    float _193 = sqrt(dot(float2(_190, _191), float2(_190, _191)));
    float _199 = saturate((g_TM.m_ChromAbRadScale * _193) - g_TM.m_ChromAbRadBias) * ca_strength;
    [branch]
    if (_199 > 0.0f) {
      float _203 = g_TM.m_ChromAbUvScale * _199;
      float _205 = _203 * (1.0f / _193);
      float _206 = _205 * _190;
      float _207 = _205 * _191;
      float _213 = (saturate((_203 * 3840.0f) + -1.0f) * (1.0f - _168)) + _168;
      float _214 = _176 - _206;
      float _215 = _177 - _207;
      float3 _216 = g_TmRadianceMap.SampleLevel(g_LinearClampSampler, float2(_214, _215), 0.0f);
      float _218 = _206 + _176;
      float _219 = _207 + _177;
      float3 _220 = g_TmRadianceMap.SampleLevel(g_LinearClampSampler, float2(_218, _219), 0.0f);
      if (g_TM.m_ChromAbBlurRamp > 0.0f) {
        float _227 = saturate((g_TM.m_ChromAbBlurRamp * _199) + -1.0f);
        float3 _229 = g_TmChromaticAbMap.SampleLevel(g_LinearClampSampler, float2(_214, _215), 0.0f);
        float3 _231 = g_TmChromaticAbMap.SampleLevel(g_LinearClampSampler, float2(_176, _177), 0.0f);
        float3 _233 = g_TmChromaticAbMap.SampleLevel(g_LinearClampSampler, float2(_218, _219), 0.0f);
        _245 = (lerp(_216.x, _229.x, _227));
        _246 = (lerp(_180.y, _231.y, _227));
        _247 = (lerp(_220.z, _233.z, _227));
        _248 = _213;
      } else {
        _245 = _216.x;
        _246 = _180.y;
        _247 = _220.z;
        _248 = _213;
      }
    } else {
      _245 = _180.x;
      _246 = _180.y;
      _247 = _180.z;
      _248 = _168;
    }
  } else {
    _245 = _180.x;
    _246 = _180.y;
    _247 = _180.z;
    _248 = _168;
  }
  float _249 = _248 * _245;
  float _250 = _248 * _246;
  float _251 = _248 * _247;
  if (!(g_TM.m_DoBloom == 0)) {
    float3 _254 = g_TmBloomMap.SampleLevel(g_LinearClampSampler, float2(_176, _177), 0.0f);
    if (effects) _254 *= shader_injection.bloom;
    _262 = (_254.x + _249);
    _263 = (_254.y + _250);
    _264 = (_254.z + _251);
  } else {
    _262 = _249;
    _263 = _250;
    _264 = _251;
  }
  if ((bool)(g_TM.m_DoLensFlare != 0) && (bool)(g_TM.m_DoLensFlare != 0)) {
    float3 _271 = g_TmLensFlareMap.SampleLevel(g_LinearClampSampler, float2(_176, _177), 0.0f);
    float _281 = g_TM.m_PixelOffset.x + _176;
    float _282 = g_TM.m_PixelOffset.y + _177;
    float3 _284 = g_TmAnamorphicLensFlareMap.SampleLevel(g_LinearClampSampler, float2(_281, _282), 0.0f);
    bool _288 = (_284.y < _284.z);
    float _289 = select(_288, _284.z, _284.y);
    float _290 = select(_288, _284.y, _284.z);
    bool _293 = (_284.x < _289);
    float _294 = select(_293, _289, _284.x);
    float _296 = select(_293, _284.x, _289);
    float _298 = _294 - min(_296, _290);
    float _306 = _298 / (_294 + 1.000000013351432e-10f);
    float3 _311 = g_TmAnamoprhicLensFlareGarbageMap.SampleLevel(g_LinearWrapSampler, float2((_281 * 2.0f), (_282 * 2.0f)), 0.0f);
    float _316 = (abs(select(_293, select(_288, 0.6666666865348816f, -0.3333333432674408f), select(_288, -1.0f, 0.0f)) + ((_296 - _290) / ((_298 * 6.0f) + 1.000000013351432e-10f))) + -0.25f) + (_311.x * 0.5f);
    float _320 = select((_316 < 0.0f), (_316 + 1.0f), _316) * 6.0f;
    float _342 = (((saturate(abs(_320 + -3.0f) + -1.0f) + -1.0f) * _306) + 1.0f) * _294;
    float _343 = (((saturate(2.0f - abs(_320 + -2.0f)) + -1.0f) * _306) + 1.0f) * _294;
    float _344 = (((saturate(2.0f - abs(_320 + -4.0f)) + -1.0f) * _306) + 1.0f) * _294;
    float _347 = (pow(_311.y, 8.0f));
    float _351 = _347 * 16.0f;
    _360 = ((_271.x + _262) + (((_342 * _342) * 16.0f) * _347));
    _361 = ((_271.y + _263) + ((_343 * _343) * _351));
    _362 = ((_271.z + _264) + ((_344 * _344) * _351));
  } else {
    _360 = _262;
    _361 = _263;
    _362 = _264;
  }
  return float3(_360, _361, _362);
}
#endif
