#include "./hdr.hlsli"

struct ToneMapLookupCB {
  float4 m_WhiteBalanceMat[3];
  float m_PreExposure;
  float m_PostExposure;
  float m_ShadowsLimit;
  float m_HighlightsLimit;
  float m_HueShift;
  float m_Contrast;
  float m_Saturation;
  float m_ColorBoost;
  float3 m_Lift;
  float m_ExtSrgbScale;
  float3 m_Gamma;
  float m_WhitePoint;
  float3 m_Gain;
  float m_MinNits;
  float3 m_Shadows;
  float m_ShadowsSat;
  float3 m_MidTones;
  float m_MidTonesSat;
  float3 m_Highlights;
  float m_HighlightsSat;
  float m_DoLGG;
  float m_DoSMH;
  float m_OutputLinear;
  float m_Grayscale;
  float4 m_LutBlendWeights;
};


RWTexture3D<unorm float4> g_ToneMapLookupOutput : register(u0);

cbuffer ToneMapLookupCBuffer : register(b2) {
  ToneMapLookupCB g_TML : packoffset(c000.x);
};

[numthreads(8, 8, 1)]
void main(
  uint3 SV_DispatchThreadID : SV_DispatchThreadID,
  uint3 SV_GroupID : SV_GroupID,
  uint3 SV_GroupThreadID : SV_GroupThreadID,
  uint SV_GroupIndex : SV_GroupIndex
) {
  float _7 = float((uint)SV_DispatchThreadID.x);
  float _8 = float((uint)SV_DispatchThreadID.y);
  float _9 = float((uint)SV_DispatchThreadID.z);
  float _10 = _7 * 0.5806451439857483f;
  float _11 = _8 * 0.5806451439857483f;
  float _12 = _9 * 0.5806451439857483f;
  float _13 = _10 + -10.0f;
  float _14 = _11 + -10.0f;
  float _15 = _12 + -10.0f;
  float _16 = exp2(_13);
  float _17 = exp2(_14);
  float _18 = exp2(_15);
  float _19 = _16 * 0.6624542474746704f;
  float _20 = mad(_17, 0.13400419056415558f, _19);
  float _21 = mad(_18, 0.15618771314620972f, _20);
  float _22 = _16 * 0.27222874760627747f;
  float _23 = mad(_17, 0.6740816235542297f, _22);
  float _24 = mad(_18, 0.05368952080607414f, _23);
  float _25 = _16 * -0.005574660841375589f;
  float _26 = mad(_17, 0.004060728941112757f, _25);
  float _27 = mad(_18, 1.0103391408920288f, _26);
  float _28 = _21 * 3.240969657897949f;
  float _29 = mad(_24, -1.5373830795288086f, _28);
  float _30 = mad(_27, -0.4986107051372528f, _29);
  float _31 = _21 * -0.9692434668540955f;
  float _32 = mad(_24, 1.8759671449661255f, _31);
  float _33 = mad(_27, 0.04155505821108818f, _32);
  float _34 = _21 * 0.05563005059957504f;
  float _35 = mad(_24, -0.20397689938545227f, _34);
  float _36 = mad(_27, 1.0569716691970825f, _35);
  if (shader_injection.peak_white_nits > 0.f) {
    uint index = LookIndex(SV_DispatchThreadID);
    float3 cell = float3(_16, _17, _18);
    float3 graded = max(0.f, float3(_30, _33, _36));
    game_looks[index] = float4(log2((graded + exp2(-10.f)) / (cell + exp2(-10.f))), 0.f);
    game_looks[DISPLAY_LOOK + index] = float4(float3(SV_DispatchThreadID) / 31.f, g_TML.m_Grayscale);
  }
  float _37 = max(_30, 0.0f);
  float _38 = max(_33, 0.0f);
  float _39 = max(_36, 0.0f);
  float _40 = min(_37, 65535.0f);
  float _41 = min(_38, 65535.0f);
  float _42 = min(_39, 65535.0f);
  bool _43 = !(_40 >= 0.0030399328097701073f);
  float _53;
  float _64;
  float _75;
  float _85;
  float _86;
  float _87;
  if (!_43) {
    float _45 = log2(_40);
    float _46 = _45 * 0.4166666567325592f;
    float _47 = exp2(_46);
    float _48 = _47 * 1.0549999475479126f;
    float _49 = _48 + -0.054999999701976776f;
    _53 = _49;
  } else {
    float _51 = _40 * 12.923210144042969f;
    _53 = _51;
  }
  bool _54 = !(_41 >= 0.0030399328097701073f);
  if (!_54) {
    float _56 = log2(_41);
    float _57 = _56 * 0.4166666567325592f;
    float _58 = exp2(_57);
    float _59 = _58 * 1.0549999475479126f;
    float _60 = _59 + -0.054999999701976776f;
    _64 = _60;
  } else {
    float _62 = _41 * 12.923210144042969f;
    _64 = _62;
  }
  bool _65 = !(_42 >= 0.0030399328097701073f);
  if (!_65) {
    float _67 = log2(_42);
    float _68 = _67 * 0.4166666567325592f;
    float _69 = exp2(_68);
    float _70 = _69 * 1.0549999475479126f;
    float _71 = _70 + -0.054999999701976776f;
    _75 = _71;
  } else {
    float _73 = _42 * 12.923210144042969f;
    _75 = _73;
  }
  float _76 = _53 * 0.5926694273948669f;
  float _77 = _64 * 0.5926694273948669f;
  float _78 = _75 * 0.5926694273948669f;
  bool _81 = !(g_TML.m_Grayscale == 0.0f);
  if (_81) {
    float _83 = dot(float3(_76, _77, _78), float3(0.2125999927520752f, 0.7152000069618225f, 0.0722000002861023f));
    _85 = _83;
    _86 = _83;
    _87 = _83;
  } else {
    _85 = _76;
    _86 = _77;
    _87 = _78;
  }
  g_ToneMapLookupOutput[int3((int)(SV_DispatchThreadID.x), (int)(SV_DispatchThreadID.y), (int)(SV_DispatchThreadID.z))] = float4(_85, _86, _87, 0.0f);
}
