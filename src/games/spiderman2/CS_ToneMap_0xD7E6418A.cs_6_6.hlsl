#include "./hdr.hlsli"
#include "./pre_ui.hlsli"

Texture3D<float3> g_TmToneMapLookup : register(t0);

Texture2D<float> g_TmFilmGrainNoise : register(t7);

StructuredBuffer<float> g_TmAdaptedLumBuffer : register(t8);

Texture2D<float4> g_TmSrgbOverlayMap : register(t9);

RWTexture2D<float4> g_TmOutput : register(u0);

RWTexture2D<float4> g_TmOutputHudless : register(u1);

[numthreads(8, 8, 1)]
void main(
    uint3 SV_DispatchThreadID: SV_DispatchThreadID,
    uint3 SV_GroupID: SV_GroupID,
    uint3 SV_GroupThreadID: SV_GroupThreadID,
    uint SV_GroupIndex: SV_GroupIndex) {
  float _484;
  float _485;
  float _486;
  float _664;
  float _665;
  float _666;
  float _667;
  float _668;
  float _669;
  uint _369 = (int)(g_TM.m_DispatchOffset.x) + SV_DispatchThreadID.x;
  uint _370 = (int)(g_TM.m_DispatchOffset.y) + SV_DispatchThreadID.y;
  // The FSR presenter applies PQ after interpolation on the HDR swapchain.
  bool for_fsr = g_TM.m_HdrGamma == 0.f && g_TM.m_IsOffscreen == 0.f;
  bool hdr_effects = g_TM.m_HdrGamma != 0.f || for_fsr;
  float3 radiance = SamplePreUIScene(uint2(_369, _370), hdr_effects && shader_injection.tone_map_type == 1.f);
  int _375 = select((g_TM.m_MirrorConsts.x != 0), ((uint)((int)(g_TM.m_MirrorConsts.x) - _369)), _369);
  float _380 = (float((uint)_370) + 0.5f) * g_TM.m_PixelScale.y;
  float _391 = ((g_TM.m_PixelScale.x * (float((uint)_369) + 0.5f)) * g_TM.m_SrgbOverlayScale.x) + g_TM.m_SrgbOverlayBias.x;
  float _392 = (g_TM.m_SrgbOverlayScale.y * _380) + g_TM.m_SrgbOverlayBias.y;
  float _398 = saturate((1.0f - max(abs(_391), abs(_392))) * 4096.0f);
  float4 _404 = g_TmSrgbOverlayMap.SampleLevel(g_LinearClampSampler, float2(((_391 * 0.5f) + 0.5f), ((_392 * 0.5f) + 0.5f)), 0.0f);
  float _421 = g_TM.m_VignetteHorzScale * (((g_TM.m_PixelScale.x * 2.0f) * (float((uint)_375) + 0.5f)) + -1.0f);
  float _422 = g_TM.m_VignetteVertScale * ((_380 * 2.0f) + -1.0f);
  float _427 = max((sqrt(dot(float2(_421, _422), float2(_421, _422))) - g_TM.m_VignetteCenterClear), 0.0f);
  float _430 = 1.0f / ((_427 * _427) + 1.0f);
  float _431 = VignetteGain(_430 * _430, hdr_effects);
  float _432 = _431 * radiance.r;
  float _433 = _431 * radiance.g;
  float _434 = _431 * radiance.b;
  if (g_TM.m_DoFilmGrain != 0u && !UsePerceptualGrain(hdr_effects)) {
    uint _439 = (int)(g_TM.m_GrainTexOffset.x) + _375;
    uint _440 = (int)(g_TM.m_GrainTexOffset.y) + _370;
    int _441 = g_TM.m_GrainTexOffset.y ^ g_TM.m_GrainTexOffset.x;
    int _445 = select(((_441 & 2) != 0), (0 - _439), _439);
    bool _447 = ((_441 & 1) != 0);
    float _468 = g_TmFilmGrainNoise.Load(int3(int(g_TM.m_GrainTexDims.x * frac((float((int)(select(_447, _440, _445))) + 0.5f) * g_TM.m_GrainTexDimsRcp.x)), int(g_TM.m_GrainTexDims.y * frac((float((int)(select(_447, _445, _440))) + 0.5f) * g_TM.m_GrainTexDimsRcp.y)), 0));
    float _471 = _468.x * 2.0f;
    float _479 = ((select((_468.x >= 0.5f), _471, (1.0f / (2.0f - _471))) + -1.0f) * g_TM.m_GrainStrength) + 1.0f;
    _484 = (_479 * _432);
    _485 = (_479 * _433);
    _486 = (_479 * _434);
  } else {
    _484 = _432;
    _485 = _433;
    _486 = _434;
  }
  float _489 = g_TmAdaptedLumBuffer[1];
  [branch]
  if (hdr_effects && shader_injection.tone_map_type == 1.f && shader_injection.peak_white_nits > 0.f) {
    WriteHDROutputs(float3(_484, _485, _486) * (0.18f * _489), _404, _398, g_TM.m_FullScreenFade,
                    uint2(_369, _370), g_TM.m_WriteHudless != 0.f, for_fsr, g_TmOutput, g_TmOutputHudless);
    return;
  }
  float _491 = g_TM.m_AcesMiddleGray * _489;
  float3 _505 = g_TmToneMapLookup.SampleLevel(g_LinearClampSampler, float3(((log2(_491 * _484) * 0.0538194440305233f) + 0.553819477558136f), ((log2(_491 * _485) * 0.0538194440305233f) + 0.553819477558136f), ((log2(_491 * _486) * 0.0538194440305233f) + 0.553819477558136f)), 0.0f);
  float _513 = select((!(g_TM.m_ApplyToneMappingScale == 0.0f)), g_TM.m_ToneMappingScale, 1.0f);
  float _514 = _513 * _505.x;
  float _515 = _513 * _505.y;
  float _516 = _513 * _505.z;
  float _518 = -0.0f - (_398 * (_404.w + -1.0f));
  float _522 = (_514 * _518) + (_404.x * _398);
  float _523 = (_515 * _518) + (_404.y * _398);
  float _524 = (_516 * _518) + (_404.z * _398);
  float _536 = ((g_TM.m_FullScreenFade.x - _522) * g_TM.m_FullScreenFade.w) + _522;
  float _537 = ((g_TM.m_FullScreenFade.y - _523) * g_TM.m_FullScreenFade.w) + _523;
  float _538 = ((g_TM.m_FullScreenFade.z - _524) * g_TM.m_FullScreenFade.w) + _524;
  float _545 = ((g_TM.m_FullScreenFade.x - _514) * g_TM.m_FullScreenFade.w) + _514;
  float _546 = ((g_TM.m_FullScreenFade.y - _515) * g_TM.m_FullScreenFade.w) + _515;
  float _547 = ((g_TM.m_FullScreenFade.z - _516) * g_TM.m_FullScreenFade.w) + _516;
  [branch]
  if (!(g_TM.m_HdrGamma == 0.0f)) {
    float _560 = (pow(_536, g_TM.m_HdrGamma));
    float _561 = (pow(_537, g_TM.m_HdrGamma));
    float _562 = (pow(_538, g_TM.m_HdrGamma));
    float _563 = g_TM.m_HdrWhitePoint * 9.999999747378752e-05f;
    float _582 = exp2(log2(mad(0.043299999088048935f, _562, mad(0.3292999863624573f, _561, (_560 * 0.6273999810218811f))) * _563) * 0.1593017578125f);
    float _583 = exp2(log2(mad(0.01140000019222498f, _562, mad(0.9194999933242798f, _561, (_560 * 0.06909999996423721f))) * _563) * 0.1593017578125f);
    float _584 = exp2(log2(mad(0.8956000208854675f, _562, mad(0.08799999952316284f, _561, (_560 * 0.01640000008046627f))) * _563) * 0.1593017578125f);
    float _615 = (pow(_545, g_TM.m_HdrGamma));
    float _616 = (pow(_546, g_TM.m_HdrGamma));
    float _617 = (pow(_547, g_TM.m_HdrGamma));
    float _636 = exp2(log2(mad(0.043299999088048935f, _617, mad(0.3292999863624573f, _616, (_615 * 0.6273999810218811f))) * _563) * 0.1593017578125f);
    float _637 = exp2(log2(mad(0.01140000019222498f, _617, mad(0.9194999933242798f, _616, (_615 * 0.06909999996423721f))) * _563) * 0.1593017578125f);
    float _638 = exp2(log2(mad(0.8956000208854675f, _617, mad(0.08799999952316284f, _616, (_615 * 0.01640000008046627f))) * _563) * 0.1593017578125f);
    _664 = exp2(log2(((_582 * 18.8515625f) + 0.8359375f) / ((_582 * 18.6875f) + 1.0f)) * 78.84375f);
    _665 = exp2(log2(((_583 * 18.8515625f) + 0.8359375f) / ((_583 * 18.6875f) + 1.0f)) * 78.84375f);
    _666 = exp2(log2(((_584 * 18.8515625f) + 0.8359375f) / ((_584 * 18.6875f) + 1.0f)) * 78.84375f);
    _667 = exp2(log2(((_636 * 18.8515625f) + 0.8359375f) / ((_636 * 18.6875f) + 1.0f)) * 78.84375f);
    _668 = exp2(log2(((_637 * 18.8515625f) + 0.8359375f) / ((_637 * 18.6875f) + 1.0f)) * 78.84375f);
    _669 = exp2(log2(((_638 * 18.8515625f) + 0.8359375f) / ((_638 * 18.6875f) + 1.0f)) * 78.84375f);
  } else {
    _664 = _536;
    _665 = _537;
    _666 = _538;
    _667 = _545;
    _668 = _546;
    _669 = _547;
  }
  g_TmOutput[int2(_369, _370)] = float4(_664, _665, _666, 1.0f);
  if (!(g_TM.m_WriteHudless == 0.0f)) {
    g_TmOutputHudless[int2(_369, _370)] = float4(_667, _668, _669, 1.0f);
  }
}
