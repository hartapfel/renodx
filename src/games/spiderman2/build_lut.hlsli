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


#if LOOK_COUNT >= 1
Texture3D<float3> g_ColorCorrectionTexA : register(t0);
#endif
#if LOOK_COUNT >= 2
Texture3D<float3> g_ColorCorrectionTexB : register(t1);
#endif
#if LOOK_COUNT >= 3
Texture3D<float3> g_ColorCorrectionTexC : register(t2);
#endif
#if LOOK_COUNT >= 4
Texture3D<float3> g_ColorCorrectionTexD : register(t3);
#endif

RWTexture3D<unorm float4> g_ToneMapLookupOutput : register(u0);

cbuffer ToneMapLookupCBuffer : register(b2) {
  ToneMapLookupCB g_TML : packoffset(c000.x);
};

SamplerState g_LinearClampSampler : register(s2);

#if LOOK_COUNT > 0
float3 BlendDisplayLUTs(float3 bounded) {
  float3 uvw = (bounded * 31.f + 0.5f) / 32.f;
  float4 weights = g_TML.m_LutBlendWeights;
  float3 color = weights.x * g_ColorCorrectionTexA.SampleLevel(g_LinearClampSampler, uvw, 0.f);
  float remaining = 1.f - weights.x;
#if LOOK_COUNT >= 2
  color += weights.y * g_ColorCorrectionTexB.SampleLevel(g_LinearClampSampler, uvw, 0.f);
  remaining -= weights.y;
#endif
#if LOOK_COUNT >= 3
  color += weights.z * g_ColorCorrectionTexC.SampleLevel(g_LinearClampSampler, uvw, 0.f);
  remaining -= weights.z;
#endif
#if LOOK_COUNT >= 4
  color += weights.w * g_ColorCorrectionTexD.SampleLevel(g_LinearClampSampler, uvw, 0.f);
  remaining -= weights.w;
#endif
  return color + saturate(remaining) * bounded;
}
#endif

static const float _global_0[6] = { -4.0f, -4.0f, -3.157376527786255f, -0.48524999618530273f, 1.847732424736023f, 1.847732424736023f };
static const float _global_1[6] = { -0.7185482382774353f, 2.0810306072235107f, 3.668124198913574f, 4.0f, 4.0f, 4.0f };

// Complete the native log-space grade. The engine combines the authored look
// and its Display menu contrast before dispatching this LUT builder.
float3 FinishSceneGrade(float3 log_color, float contrast) {
  float3 value = log_color * contrast + 0.96f;
  if (g_TML.m_DoSMH != 0.f) {
    float3 shadow = select(value < g_TML.m_ShadowsLimit, 1.f, 0.f);
    value = (value - g_TML.m_ShadowsLimit) * max(0.f, 1.f - shadow * g_TML.m_Shadows) + g_TML.m_ShadowsLimit;
    float3 highlight = select(value > g_TML.m_HighlightsLimit, 1.f, 0.f);
    value = (value - g_TML.m_HighlightsLimit) * max(0.f, 1.f + highlight * g_TML.m_Highlights) + g_TML.m_HighlightsLimit;
    float3 midtone = g_TML.m_MidTones * (1.f - shadow - highlight);
    float3 pivot = select(g_TML.m_MidTones > 0.f, g_TML.m_HighlightsLimit, g_TML.m_ShadowsLimit);
    value = (value - pivot) * min(1.f + midtone, saturate(1.f - midtone)) + pivot;
  }
  float3 xyz = mul(renodx::color::BT709_TO_XYZ_MAT, exp2(value - 3.f + g_TML.m_PostExposure));
  return xyz.x * g_TML.m_WhiteBalanceMat[0].xyz + xyz.y * g_TML.m_WhiteBalanceMat[1].xyz + xyz.z * g_TML.m_WhiteBalanceMat[2].xyz;
}
[numthreads(8, 8, 1)]
void main(
  uint3 SV_DispatchThreadID : SV_DispatchThreadID,
  uint3 SV_GroupID : SV_GroupID,
  uint3 SV_GroupThreadID : SV_GroupThreadID,
  uint SV_GroupIndex : SV_GroupIndex
) {
  float _10 = float((uint)SV_DispatchThreadID.x);
  float _11 = float((uint)SV_DispatchThreadID.y);
  float _12 = float((uint)SV_DispatchThreadID.z);
  float _13 = _10 * 0.5806451439857483f;
  float _14 = _11 * 0.5806451439857483f;
  float _15 = _12 * 0.5806451439857483f;
  float _16 = _13 + -10.0f;
  float _17 = _14 + -10.0f;
  float _18 = _15 + -10.0f;
  float _19 = exp2(_16);
  float _20 = exp2(_17);
  float _21 = exp2(_18);
  float _24 = exp2(g_TML.m_PreExposure);
  float _25 = _24 * _19;
  float _26 = _24 * _20;
  float _27 = _24 * _21;
  bool _30 = !(g_TML.m_DoLGG == 0.0f);
  float _148;
  float _149;
  float _150;
  float _208;
  float _209;
  float _210;
  float _270;
  float _504;
  float _540;
  float _549;
  float _588;
  float _621;
  float _622;
  float _623;
  float _638;
  float _653;
  float _668;
  float _745;
  float _803;
  float _861;
  float _983;
  float _994;
  float _1005;
  [branch]
  if (_30) {
    float _32 = _25 * 1.5f;
    float _33 = _26 * 1.5f;
    float _34 = _27 * 1.5f;
    float _35 = _32 + 1.0f;
    float _36 = _33 + 1.0f;
    float _37 = _34 + 1.0f;
    float _38 = 1.0f / _35;
    float _39 = 1.0f / _36;
    float _40 = 1.0f / _37;
    float _41 = _38 * _32;
    float _42 = _39 * _33;
    float _43 = _40 * _34;
    float _48 = 1.0f - g_TML.m_Lift.x;
    float _49 = 1.0f - g_TML.m_Lift.y;
    float _50 = 1.0f - g_TML.m_Lift.z;
    float _51 = _41 + -1.0f;
    float _52 = _42 + -1.0f;
    float _53 = _43 + -1.0f;
    float _54 = _48 * _51;
    float _55 = _49 * _52;
    float _56 = _50 * _53;
    float _57 = _54 + 1.0f;
    float _58 = _55 + 1.0f;
    float _59 = _56 + 1.0f;
    float _60 = saturate(_57);
    float _61 = saturate(_58);
    float _62 = saturate(_59);
    bool _67 = (g_TML.m_Gamma.x > 0.0f);
    bool _68 = (g_TML.m_Gamma.y > 0.0f);
    bool _69 = (g_TML.m_Gamma.z > 0.0f);
    float _70 = select(_67, 0.800000011920929f, 4.0f);
    float _71 = g_TML.m_Gamma.x * _70;
    float _72 = 1.0f - _71;
    float _73 = select(_68, 0.800000011920929f, 4.0f);
    float _74 = g_TML.m_Gamma.y * _73;
    float _75 = 1.0f - _74;
    float _76 = select(_69, 0.800000011920929f, 4.0f);
    float _77 = g_TML.m_Gamma.z * _76;
    float _78 = 1.0f - _77;
    float _79 = log2(_60);
    float _80 = log2(_61);
    float _81 = log2(_62);
    float _82 = _72 * _79;
    float _83 = _75 * _80;
    float _84 = _78 * _81;
    float _85 = exp2(_82);
    float _86 = exp2(_83);
    float _87 = exp2(_84);
    float _88 = 1.0f - _85;
    float _89 = 1.0f - _86;
    float _90 = 1.0f - _87;
    float _91 = 1.0f / _88;
    float _92 = 1.0f / _89;
    float _93 = 1.0f / _90;
    float _94 = _85 * 0.6666666865348816f;
    float _95 = _94 * _91;
    float _96 = _86 * 0.6666666865348816f;
    float _97 = _96 * _92;
    float _98 = _87 * 0.6666666865348816f;
    float _99 = _98 * _93;
    float _102 = abs(g_TML.m_Gain.z);
    float _104 = abs(g_TML.m_Gain.y);
    float _106 = abs(g_TML.m_Gain.x);
    float _107 = max(_106, _104);
    float _108 = max(_107, _102);
    bool _109 = (_108 > 0.0f);
    [branch]
    if (_109) {
      float _111 = log2(_95);
      float _112 = log2(_97);
      float _113 = log2(_99);
      float _114 = _111 + 3.0f;
      float _115 = _112 + 3.0f;
      float _116 = _113 + 3.0f;
      float _117 = _114 * 0.25f;
      float _118 = _115 * 0.25f;
      float _119 = _116 * 0.25f;
      float _120 = _117 + 1.0f;
      float _121 = _118 + 1.0f;
      float _122 = _119 + 1.0f;
      float _123 = max(_120, 0.0f);
      float _124 = max(_121, 0.0f);
      float _125 = max(_122, 0.0f);
      float _126 = g_TML.m_Gain.x + 1.0f;
      float _127 = g_TML.m_Gain.y + 1.0f;
      float _128 = g_TML.m_Gain.z + 1.0f;
      float _129 = log2(_126);
      float _130 = log2(_127);
      float _131 = log2(_128);
      float _132 = _129 * _123;
      float _133 = _130 * _124;
      float _134 = _131 * _125;
      float _135 = exp2(_132);
      float _136 = exp2(_133);
      float _137 = exp2(_134);
      float _138 = _135 * _114;
      float _139 = _136 * _115;
      float _140 = _137 * _116;
      float _141 = _138 + -3.0f;
      float _142 = _139 + -3.0f;
      float _143 = _140 + -3.0f;
      float _144 = exp2(_141);
      float _145 = exp2(_142);
      float _146 = exp2(_143);
      _148 = _144;
      _149 = _145;
      _150 = _146;
    } else {
      _148 = _95;
      _149 = _97;
      _150 = _99;
    }
  } else {
    _148 = _25;
    _149 = _26;
    _150 = _27;
  }
  bool _153 = !(g_TML.m_HueShift == 0.0f);
  [branch]
  if (_153) {
    bool _155 = (_149 < _150);
    float _156 = select(_155, _150, _149);
    float _157 = select(_155, _149, _150);
    float _158 = select(_155, -1.0f, 0.0f);
    float _159 = select(_155, 0.6666666865348816f, -0.3333333432674408f);
    bool _160 = (_148 < _156);
    float _161 = select(_160, _156, _148);
    float _162 = select(_160, _159, _158);
    float _163 = select(_160, _148, _156);
    float _164 = min(_163, _157);
    float _165 = _161 - _164;
    float _166 = _163 - _157;
    float _167 = _165 * 6.0f;
    float _168 = _167 + 1.000000013351432e-10f;
    float _169 = _166 / _168;
    float _170 = _169 + _162;
    float _171 = abs(_170);
    float _172 = _161 + 1.000000013351432e-10f;
    float _173 = _165 / _172;
    float _174 = dot(float3(_148, _149, _150), float3(0.2125999927520752f, 0.7152000069618225f, 0.0722000002861023f));
    float _175 = g_TML.m_HueShift + _171;
    float _176 = frac(_175);
    float _177 = _176 * 6.0f;
    float _178 = _177 + -3.0f;
    float _179 = abs(_178);
    float _180 = _179 + -1.0f;
    float _181 = _177 + -2.0f;
    float _182 = abs(_181);
    float _183 = 2.0f - _182;
    float _184 = _177 + -4.0f;
    float _185 = abs(_184);
    float _186 = 2.0f - _185;
    float _187 = saturate(_180);
    float _188 = saturate(_183);
    float _189 = saturate(_186);
    float _190 = _187 + -1.0f;
    float _191 = _188 + -1.0f;
    float _192 = _189 + -1.0f;
    float _193 = _190 * _173;
    float _194 = _191 * _173;
    float _195 = _192 * _173;
    float _196 = _193 + 1.0f;
    float _197 = _194 + 1.0f;
    float _198 = _195 + 1.0f;
    float _199 = _196 * _161;
    float _200 = _197 * _161;
    float _201 = _198 * _161;
    float _202 = dot(float3(_199, _200, _201), float3(0.2125999927520752f, 0.7152000069618225f, 0.0722000002861023f));
    float _203 = _174 / _202;
    float _204 = _199 * _203;
    float _205 = _200 * _203;
    float _206 = _201 * _203;
    _208 = _204;
    _209 = _205;
    _210 = _206;
  } else {
    _208 = _148;
    _209 = _149;
    _210 = _150;
  }
  float _211 = log2(_208);
  float _212 = log2(_209);
  float _213 = log2(_210);
  float _214 = _211 + 3.0f;
  float _215 = _212 + 3.0f;
  float _216 = _213 + 3.0f;
  float _217 = dot(float3(_208, _209, _210), float3(0.2125999927520752f, 0.7152000069618225f, 0.0722000002861023f));
  float _218 = log2(_217);
  float _219 = _218 + 3.0f;
  float _220 = _219 + g_TML.m_PreExposure;
  float _221 = min(_214, _215);
  float _222 = min(_221, _216);
  float _223 = max(_214, _215);
  float _224 = max(_223, _216);
  float _225 = _222 - _224;
  float _226 = exp2(_225);
  float _230 = abs(g_TML.m_ShadowsSat);
  float _233 = abs(g_TML.m_MidTonesSat);
  float _234 = _233 + _230;
  float _237 = abs(g_TML.m_HighlightsSat);
  float _238 = _234 + _237;
  bool _239 = (_238 > 0.0f);
  if (_239) {
    float _242 = _220 + 0.4000000059604645f;
    float _243 = _242 - g_TML.m_ShadowsLimit;
    float _244 = _243 * 1.25f;
    float _245 = 1.0f - _244;
    float _246 = saturate(_245);
    float _247 = _246 * _246;
    float _248 = _246 * 2.0f;
    float _249 = 3.0f - _248;
    float _250 = _247 * _249;
    float _252 = _220 + 0.30000001192092896f;
    float _253 = _252 - g_TML.m_HighlightsLimit;
    float _254 = _253 * 1.6666666269302368f;
    float _255 = saturate(_254);
    float _256 = _255 * _255;
    float _257 = _255 * 2.0f;
    float _258 = 3.0f - _257;
    float _259 = _256 * _258;
    float _260 = 1.0f - _250;
    float _261 = _260 - _259;
    float _262 = saturate(_261);
    float _263 = g_TML.m_ShadowsSat * _250;
    float _264 = _263 + g_TML.m_ColorBoost;
    float _265 = g_TML.m_HighlightsSat * _259;
    float _266 = _264 + _265;
    float _267 = g_TML.m_MidTonesSat * _262;
    float _268 = _266 + _267;
    _270 = _268;
  } else {
    _270 = g_TML.m_ColorBoost;
  }
  float _271 = _270 * _226;
  float _272 = _271 + 1.0f;
  float _273 = _214 - _220;
  float _274 = _215 - _220;
  float _275 = _216 - _220;
  float _276 = _272 * _273;
  float _277 = _272 * _274;
  float _278 = _272 * _275;
  float _280 = g_TML.m_Saturation + 1.0f;
  float _281 = max(_280, 0.0f);
  float _282 = _276 * _281;
  float _283 = _277 * _281;
  float _284 = _278 * _281;
  float _285 = _220 + -0.9599999785423279f;
  float _286 = _285 + _282;
  float _287 = _285 + _283;
  float _288 = _285 + _284;
  float3 log_color = float3(_286, _287, _288);
  float3 native_xyz = FinishSceneGrade(log_color, g_TML.m_Contrast);
  float _434 = native_xyz.x;
  float _437 = native_xyz.y;
  float _440 = native_xyz.z;
  // Capture the native white-balanced scene before the ACES RRT, and the
  // display LUTs before either receives the game's HDR calibration.
  if (shader_injection.peak_white_nits > 0.f) {
    uint index = LookIndex(SV_DispatchThreadID);
    float3 input_cell = float3(_19, _20, _21);
    float3 scene_xyz = native_xyz;
    if (shader_injection.native_contrast_offset != 0.f) {
      scene_xyz = FinishSceneGrade(log_color, g_TML.m_Contrast - shader_injection.native_contrast_offset);
    }
    float3 graded = max(0.f, mul(renodx::color::XYZ_TO_BT709_MAT, scene_xyz));
    game_looks[index] = float4(log2((graded + exp2(-10.f)) / (input_cell + exp2(-10.f))), 0.f);

    float3 cell = float3(SV_DispatchThreadID) / 31.f;
#if LOOK_COUNT > 0
    game_looks[DISPLAY_LOOK + index] = float4(BlendDisplayLUTs(cell), g_TML.m_Grayscale);
#else
    game_looks[DISPLAY_LOOK + index] = float4(cell, 0.f);
#endif
  }
  float _441 = _434 * 1.0130349397659302f;
  float _442 = mad(_437, 0.006105308886617422f, _441);
  float _443 = mad(_440, -0.014970962889492512f, _442);
  float _444 = _434 * 0.007698229979723692f;
  float _445 = mad(_437, 0.9981648325920105f, _444);
  float _446 = mad(_440, -0.005032029934227467f, _445);
  float _447 = _434 * -0.0028413101099431515f;
  float _448 = mad(_437, 0.004685159772634506f, _447);
  float _449 = mad(_440, 0.9245066046714783f, _448);
  float _450 = _443 * 1.049810767173767f;
  float _451 = mad(_449, -9.748499724082649e-05f, _450);
  float _452 = _443 * -0.49590304493904114f;
  float _453 = mad(_446, 1.373313069343567f, _452);
  float _454 = mad(_449, 0.09824004769325256f, _453);
  float _455 = mad(_449, 0.9912520051002502f, 0.0f);
  float _456 = max(_451, _454);
  float _457 = max(_456, _455);
  float _458 = min(_451, _454);
  float _459 = min(_458, _455);
  float _460 = max(_457, 1.000000013351432e-10f);
  float _461 = max(_459, 1.000000013351432e-10f);
  float _462 = _460 - _461;
  float _463 = max(_457, 0.009999999776482582f);
  float _464 = _462 / _463;
  float _465 = _455 - _454;
  float _466 = _465 * _455;
  float _467 = _454 - _451;
  float _468 = _467 * _454;
  float _469 = _466 + _468;
  float _470 = _451 - _455;
  float _471 = _470 * _451;
  float _472 = _469 + _471;
  float _473 = sqrt(_472);
  float _474 = _473 * 1.75f;
  float _475 = _454 + _451;
  float _476 = _475 + _455;
  float _477 = _476 + _474;
  float _478 = _477 * 0.3333333432674408f;
  float _479 = _464 + -0.4000000059604645f;
  float _480 = _479 * 5.0f;
  float _481 = _479 * 2.5f;
  float _482 = abs(_481);
  float _483 = 1.0f - _482;
  float _484 = max(_483, 0.0f);
  bool _485 = (_480 > 0.0f);
  bool _486 = (_480 < 0.0f);
  int _487 = (int)(uint)(_485);
  int _488 = (int)(uint)(_486);
  int _489 = _487 - _488;
  float _490 = float((int)(_489));
  float _491 = _484 * _484;
  float _492 = 1.0f - _491;
  float _493 = _490 * _492;
  float _494 = _493 + 1.0f;
  float _495 = _494 * 0.02500000037252903f;
  bool _496 = !(_478 <= 0.0533333346247673f);
  if (_496) {
    bool _498 = !(_478 >= 0.1599999964237213f);
    if (_498) {
      float _500 = 0.23999999463558197f / _477;
      float _501 = _500 + -0.5f;
      float _502 = _501 * _495;
      _504 = _502;
    } else {
      _504 = 0.0f;
    }
  } else {
    _504 = _495;
  }
  float _505 = _504 + 1.0f;
  float _506 = _505 * _451;
  float _507 = _505 * _454;
  float _508 = _505 * _455;
  bool _509 = (_506 == _507);
  bool _510 = (_507 == _508);
  bool _511 = _509 && _510;
  if (!_511) {
    float _513 = _506 * 2.0f;
    float _514 = _513 - _507;
    float _515 = _514 - _508;
    float _516 = _454 - _455;
    float _517 = _516 * 1.7320507764816284f;
    float _518 = _517 * _505;
    float _519 = _518 / _515;
    float _520 = atan(_519);
    float _521 = _520 + 3.1415927410125732f;
    float _522 = _520 + -3.1415927410125732f;
    bool _523 = (_515 < 0.0f);
    bool _524 = (_515 == 0.0f);
    bool _525 = (_518 >= 0.0f);
    bool _526 = (_518 < 0.0f);
    bool _527 = _525 && _523;
    float _528 = select(_527, _521, _520);
    bool _529 = _526 && _523;
    float _530 = select(_529, _522, _528);
    bool _531 = _526 && _524;
    bool _532 = _525 && _524;
    float _533 = _530 * 57.2957763671875f;
    float _534 = select(_531, -90.0f, _533);
    float _535 = select(_532, 90.0f, _534);
    bool _536 = (_535 < 0.0f);
    if (_536) {
      float _538 = _535 + 360.0f;
      _540 = _538;
    } else {
      _540 = _535;
    }
  } else {
    _540 = 0.0f;
  }
  bool _541 = (_540 < -180.0f);
  if (_541) {
    float _543 = _540 + 360.0f;
    _549 = _543;
  } else {
    bool _545 = (_540 > 180.0f);
    if (_545) {
      float _547 = _540 + -360.0f;
      _549 = _547;
    } else {
      _549 = _540;
    }
  }
  bool _550 = (_549 > -67.5f);
  bool _551 = (_549 < 67.5f);
  bool _552 = _550 && _551;
  if (_552) {
    float _554 = _549 + 67.5f;
    float _555 = _554 * 0.029629629105329514f;
    int _556 = int(_555);
    float _557 = float((int)(_556));
    float _558 = _555 - _557;
    float _559 = _558 * _558;
    float _560 = _559 * _558;
    bool _561 = (_556 == 3);
    if (_561) {
      float _563 = _560 * 0.1666666716337204f;
      float _564 = _559 * 0.5f;
      float _565 = _558 * 0.5f;
      float _566 = 0.1666666716337204f - _565;
      float _567 = _566 + _564;
      float _568 = _567 - _563;
      _588 = _568;
    } else {
      bool _570 = (_556 == 2);
      if (_570) {
        float _572 = _560 * 0.5f;
        float _573 = 0.6666666865348816f - _559;
        float _574 = _573 + _572;
        _588 = _574;
      } else {
        bool _576 = (_556 == 1);
        if (_576) {
          float _578 = _560 * -0.5f;
          float _579 = _559 + _558;
          float _580 = _579 * 0.5f;
          float _581 = _578 + 0.1666666716337204f;
          float _582 = _581 + _580;
          _588 = _582;
        } else {
          bool _584 = (_556 == 0);
          float _585 = _560 * 0.1666666716337204f;
          float _586 = select(_584, _585, 0.0f);
          _588 = _586;
        }
      }
    }
  } else {
    _588 = 0.0f;
  }
  float _589 = 0.029999999329447746f - _506;
  float _590 = _464 * 0.27000001072883606f;
  float _591 = _590 * _589;
  float _592 = _591 * _588;
  float _593 = _592 + _506;
  float _594 = max(_593, 0.0f);
  float _595 = max(_507, 0.0f);
  float _596 = max(_508, 0.0f);
  float _597 = min(_594, 65535.0f);
  float _598 = min(_595, 65535.0f);
  float _599 = min(_596, 65535.0f);
  float _600 = _597 * 1.4514392614364624f;
  float _601 = mad(_598, -0.2365107536315918f, _600);
  float _602 = mad(_599, -0.21492856740951538f, _601);
  float _603 = _597 * -0.07655376940965652f;
  float _604 = mad(_598, 1.17622971534729f, _603);
  float _605 = mad(_599, -0.09967592358589172f, _604);
  float _606 = _597 * 0.008316148072481155f;
  float _607 = mad(_598, -0.006032449658960104f, _606);
  float _608 = mad(_599, 0.9977163076400757f, _607);
  float _609 = max(_602, _605);
  float _610 = max(_609, _608);
  bool _611 = (_610 == 0.0f);
  if (!_611) {
    float _613 = _610 - _602;
    float _614 = abs(_610);
    float _615 = _613 / _614;
    float _616 = _610 - _605;
    float _617 = _616 / _614;
    float _618 = _610 - _608;
    float _619 = _618 / _614;
    _621 = _615;
    _622 = _617;
    _623 = _619;
  } else {
    _621 = 0.0f;
    _622 = 0.0f;
    _623 = 0.0f;
  }
  bool _624 = (_621 < 0.8149999976158142f);
  if (!_624) {
    float _626 = _621 + -0.8149999976158142f;
    float _627 = _626 * 3.0552830696105957f;
    float _628 = log2(_627);
    float _629 = _628 * 1.2000000476837158f;
    float _630 = exp2(_629);
    float _631 = _630 + 1.0f;
    float _632 = log2(_631);
    float _633 = _632 * 0.8333333134651184f;
    float _634 = exp2(_633);
    float _635 = _626 / _634;
    float _636 = _635 + 0.8149999976158142f;
    _638 = _636;
  } else {
    _638 = _621;
  }
  bool _639 = (_622 < 0.8029999732971191f);
  if (!_639) {
    float _641 = _622 + -0.8029999732971191f;
    float _642 = _641 * 3.4972610473632812f;
    float _643 = log2(_642);
    float _644 = _643 * 1.2000000476837158f;
    float _645 = exp2(_644);
    float _646 = _645 + 1.0f;
    float _647 = log2(_646);
    float _648 = _647 * 0.8333333134651184f;
    float _649 = exp2(_648);
    float _650 = _641 / _649;
    float _651 = _650 + 0.8029999732971191f;
    _653 = _651;
  } else {
    _653 = _622;
  }
  bool _654 = (_623 < 0.8799999952316284f);
  if (!_654) {
    float _656 = _623 + -0.8799999952316284f;
    float _657 = _656 * 6.810994625091553f;
    float _658 = log2(_657);
    float _659 = _658 * 1.2000000476837158f;
    float _660 = exp2(_659);
    float _661 = _660 + 1.0f;
    float _662 = log2(_661);
    float _663 = _662 * 0.8333333134651184f;
    float _664 = exp2(_663);
    float _665 = _656 / _664;
    float _666 = _665 + 0.8799999952316284f;
    _668 = _666;
  } else {
    _668 = _623;
  }
  float _669 = abs(_610);
  float _670 = _669 * _638;
  float _671 = _610 - _670;
  float _672 = _669 * _653;
  float _673 = _610 - _672;
  float _674 = _669 * _668;
  float _675 = _610 - _674;
  float _676 = max(_671, 0.0f);
  float _677 = max(_673, 0.0f);
  float _678 = max(_675, 0.0f);
  float _679 = min(_676, 65535.0f);
  float _680 = min(_677, 65535.0f);
  float _681 = min(_678, 65535.0f);
  float _682 = _679 * 0.970889151096344f;
  float _683 = mad(_680, 0.026963284239172935f, _682);
  float _684 = mad(_681, 0.0021475818939507008f, _683);
  float _685 = _679 * 0.010889154858887196f;
  float _686 = mad(_680, 0.9869632720947266f, _685);
  float _687 = mad(_681, 0.0021475818939507008f, _686);
  float _688 = mad(_680, 0.026963284239172935f, _685);
  float _689 = mad(_681, 0.9621475338935852f, _688);
  float _690 = max(_684, 3.0517578125e-05f);
  float _691 = log2(_690);
  float _692 = _691 * 0.3010300099849701f;
  bool _693 = !(_692 <= -5.2601776123046875f);
  if (_693) {
    bool _695 = (_692 > -5.2601776123046875f);
    bool _696 = (_692 < -0.7447274923324585f);
    bool _697 = _695 && _696;
    if (_697) {
      float _699 = _691 * 0.19999998807907104f;
      float _700 = _699 + 3.494786262512207f;
      int _701 = int(_700);
      float _702 = float((int)(_701));
      float _703 = _700 - _702;
      float _705 = _global_0[_701];
      int _706 = _701 + 1;
      float _708 = _global_0[_706];
      int _709 = _701 + 2;
      float _711 = _global_0[_709];
      float _712 = _703 * _703;
      float _713 = _705 * 0.5f;
      float _714 = mad(_708, -1.0f, _713);
      float _715 = mad(_711, 0.5f, _714);
      float _716 = _708 - _705;
      float _717 = mad(_708, 0.5f, _713);
      float _718 = dot(float3(_712, _703, 1.0f), float3(_715, _716, _717));
      _745 = _718;
    } else {
      bool _720 = (_692 >= -0.7447274923324585f);
      bool _721 = (_692 < 4.673812389373779f);
      bool _722 = _720 && _721;
      if (_722) {
        float _724 = _691 * 0.1666666567325592f;
        float _725 = _724 + 0.4123218357563019f;
        int _726 = int(_725);
        float _727 = float((int)(_726));
        float _728 = _725 - _727;
        float _730 = _global_1[_726];
        int _731 = _726 + 1;
        float _733 = _global_1[_731];
        int _734 = _726 + 2;
        float _736 = _global_1[_734];
        float _737 = _728 * _728;
        float _738 = _730 * 0.5f;
        float _739 = mad(_733, -1.0f, _738);
        float _740 = mad(_736, 0.5f, _739);
        float _741 = _733 - _730;
        float _742 = mad(_733, 0.5f, _738);
        float _743 = dot(float3(_737, _728, 1.0f), float3(_740, _741, _742));
        _745 = _743;
      } else {
        _745 = 4.0f;
      }
    }
  } else {
    _745 = -4.0f;
  }
  float _746 = _745 * 3.321928024291992f;
  float _747 = exp2(_746);
  float _748 = max(_687, 3.0517578125e-05f);
  float _749 = log2(_748);
  float _750 = _749 * 0.3010300099849701f;
  bool _751 = !(_750 <= -5.2601776123046875f);
  if (_751) {
    bool _753 = (_750 > -5.2601776123046875f);
    bool _754 = (_750 < -0.7447274923324585f);
    bool _755 = _753 && _754;
    if (_755) {
      float _757 = _749 * 0.19999998807907104f;
      float _758 = _757 + 3.494786262512207f;
      int _759 = int(_758);
      float _760 = float((int)(_759));
      float _761 = _758 - _760;
      float _763 = _global_0[_759];
      int _764 = _759 + 1;
      float _766 = _global_0[_764];
      int _767 = _759 + 2;
      float _769 = _global_0[_767];
      float _770 = _761 * _761;
      float _771 = _763 * 0.5f;
      float _772 = mad(_766, -1.0f, _771);
      float _773 = mad(_769, 0.5f, _772);
      float _774 = _766 - _763;
      float _775 = mad(_766, 0.5f, _771);
      float _776 = dot(float3(_770, _761, 1.0f), float3(_773, _774, _775));
      _803 = _776;
    } else {
      bool _778 = (_750 >= -0.7447274923324585f);
      bool _779 = (_750 < 4.673812389373779f);
      bool _780 = _778 && _779;
      if (_780) {
        float _782 = _749 * 0.1666666567325592f;
        float _783 = _782 + 0.4123218357563019f;
        int _784 = int(_783);
        float _785 = float((int)(_784));
        float _786 = _783 - _785;
        float _788 = _global_1[_784];
        int _789 = _784 + 1;
        float _791 = _global_1[_789];
        int _792 = _784 + 2;
        float _794 = _global_1[_792];
        float _795 = _786 * _786;
        float _796 = _788 * 0.5f;
        float _797 = mad(_791, -1.0f, _796);
        float _798 = mad(_794, 0.5f, _797);
        float _799 = _791 - _788;
        float _800 = mad(_791, 0.5f, _796);
        float _801 = dot(float3(_795, _786, 1.0f), float3(_798, _799, _800));
        _803 = _801;
      } else {
        _803 = 4.0f;
      }
    }
  } else {
    _803 = -4.0f;
  }
  float _804 = _803 * 3.321928024291992f;
  float _805 = exp2(_804);
  float _806 = max(_689, 3.0517578125e-05f);
  float _807 = log2(_806);
  float _808 = _807 * 0.3010300099849701f;
  bool _809 = !(_808 <= -5.2601776123046875f);
  if (_809) {
    bool _811 = (_808 > -5.2601776123046875f);
    bool _812 = (_808 < -0.7447274923324585f);
    bool _813 = _811 && _812;
    if (_813) {
      float _815 = _807 * 0.19999998807907104f;
      float _816 = _815 + 3.494786262512207f;
      int _817 = int(_816);
      float _818 = float((int)(_817));
      float _819 = _816 - _818;
      float _821 = _global_0[_817];
      int _822 = _817 + 1;
      float _824 = _global_0[_822];
      int _825 = _817 + 2;
      float _827 = _global_0[_825];
      float _828 = _819 * _819;
      float _829 = _821 * 0.5f;
      float _830 = mad(_824, -1.0f, _829);
      float _831 = mad(_827, 0.5f, _830);
      float _832 = _824 - _821;
      float _833 = mad(_824, 0.5f, _829);
      float _834 = dot(float3(_828, _819, 1.0f), float3(_831, _832, _833));
      _861 = _834;
    } else {
      bool _836 = (_808 >= -0.7447274923324585f);
      bool _837 = (_808 < 4.673812389373779f);
      bool _838 = _836 && _837;
      if (_838) {
        float _840 = _807 * 0.1666666567325592f;
        float _841 = _840 + 0.4123218357563019f;
        int _842 = int(_841);
        float _843 = float((int)(_842));
        float _844 = _841 - _843;
        float _846 = _global_1[_842];
        int _847 = _842 + 1;
        float _849 = _global_1[_847];
        int _850 = _842 + 2;
        float _852 = _global_1[_850];
        float _853 = _844 * _844;
        float _854 = _846 * 0.5f;
        float _855 = mad(_849, -1.0f, _854);
        float _856 = mad(_852, 0.5f, _855);
        float _857 = _849 - _846;
        float _858 = mad(_849, 0.5f, _854);
        float _859 = dot(float3(_853, _844, 1.0f), float3(_856, _857, _858));
        _861 = _859;
      } else {
        _861 = 4.0f;
      }
    }
  } else {
    _861 = -4.0f;
  }
  float _862 = _861 * 3.321928024291992f;
  float _863 = exp2(_862);
  float _870 = g_TML.m_WhitePoint * 2.670720050446107e-06f;
  float _871 = g_TML.m_ExtSrgbScale * 200.0f;
  float _872 = _871 + 11.0f;
  float _873 = log2(_872);
  float _874 = _873 * 2.4000000953674316f;
  float _875 = exp2(_874);
  float _876 = _870 * _875;
  float _877 = _747 * 6.28000020980835f;
  float _878 = g_TML.m_MinNits * g_TML.m_MinNits;
  float _879 = g_TML.m_MinNits + _877;
  float _880 = _878 / _879;
  float _881 = _880 + _877;
  float _882 = 30.0f / _876;
  float _883 = log2(_747);
  float _884 = _883 * 0.8284668326377869f;
  float _885 = exp2(_884);
  float _886 = _885 * _882;
  float _887 = _886 + 1.0f;
  float _888 = _881 / _887;
  float _889 = _805 * 6.28000020980835f;
  float _890 = g_TML.m_MinNits + _889;
  float _891 = _878 / _890;
  float _892 = _891 + _889;
  float _893 = log2(_805);
  float _894 = _893 * 0.8284668326377869f;
  float _895 = exp2(_894);
  float _896 = _895 * _882;
  float _897 = _896 + 1.0f;
  float _898 = _892 / _897;
  float _899 = _863 * 6.28000020980835f;
  float _900 = g_TML.m_MinNits + _899;
  float _901 = _878 / _900;
  float _902 = _901 + _899;
  float _903 = log2(_863);
  float _904 = _903 * 0.8284668326377869f;
  float _905 = exp2(_904);
  float _906 = _905 * _882;
  float _907 = _906 + 1.0f;
  float _908 = _902 / _907;
  float _909 = 1.0f / g_TML.m_WhitePoint;
  float _910 = _909 * _888;
  float _911 = _909 * _898;
  float _912 = _909 * _908;
  float _913 = _910 * 0.6624542474746704f;
  float _914 = mad(_911, 0.13400419056415558f, _913);
  float _915 = mad(_912, 0.15618771314620972f, _914);
  float _916 = _910 * 0.27222874760627747f;
  float _917 = mad(_911, 0.6740816235542297f, _916);
  float _918 = mad(_912, 0.05368952080607414f, _917);
  float _919 = _910 * -0.005574660841375589f;
  float _920 = mad(_911, 0.004060728941112757f, _919);
  float _921 = mad(_912, 1.0103391408920288f, _920);
  float _922 = _918 + _915;
  float _923 = _922 + _921;
  bool _924 = (_923 == 0.0f);
  float _925 = select(_924, 1.000000013351432e-10f, _923);
  float _926 = _915 / _925;
  float _927 = _918 / _925;
  float _928 = max(_918, 0.0f);
  float _929 = min(_928, 65535.0f);
  float _930 = log2(_929);
  float _931 = _930 * 0.9811000227928162f;
  float _932 = exp2(_931);
  float _933 = _932 * _926;
  float _934 = max(_927, 1.000000013351432e-10f);
  float _935 = _933 / _934;
  float _936 = 1.0f - _926;
  float _937 = _936 - _927;
  float _938 = _932 * _937;
  float _939 = _938 / _934;
  float _940 = _935 * 1.6410233974456787f;
  float _941 = mad(_932, -0.32480335235595703f, _940);
  float _942 = mad(_939, -0.23642471432685852f, _941);
  float _943 = _935 * -0.6636630892753601f;
  float _944 = mad(_932, 1.6153321266174316f, _943);
  float _945 = mad(_939, 0.016756368800997734f, _944);
  float _946 = _935 * 0.011721910908818245f;
  float _947 = mad(_932, -0.008284440264105797f, _946);
  float _948 = mad(_939, 0.9883948564529419f, _947);
  float _949 = _942 * 0.6624542474746704f;
  float _950 = mad(_945, 0.13400419056415558f, _949);
  float _951 = mad(_948, 0.15618771314620972f, _950);
  float _952 = _942 * 0.27222874760627747f;
  float _953 = mad(_945, 0.6740816235542297f, _952);
  float _954 = mad(_948, 0.05368952080607414f, _953);
  float _955 = _942 * -0.005574660841375589f;
  float _956 = mad(_945, 0.004060728941112757f, _955);
  float _957 = mad(_948, 1.0103391408920288f, _956);
  float _958 = _951 * 3.240969657897949f;
  float _959 = mad(_954, -1.5373830795288086f, _958);
  float _960 = mad(_957, -0.4986107051372528f, _959);
  float _961 = _951 * -0.9692434668540955f;
  float _962 = mad(_954, 1.8759671449661255f, _961);
  float _963 = mad(_957, 0.04155505821108818f, _962);
  float _964 = _951 * 0.05563005059957504f;
  float _965 = mad(_954, -0.20397689938545227f, _964);
  float _966 = mad(_957, 1.0569716691970825f, _965);
  float _967 = max(_960, 0.0f);
  float _968 = max(_963, 0.0f);
  float _969 = max(_966, 0.0f);
  float _970 = min(_967, 65535.0f);
  float _971 = min(_968, 65535.0f);
  float _972 = min(_969, 65535.0f);
  bool _973 = !(_970 >= 0.0030399328097701073f);
  if (!_973) {
    float _975 = log2(_970);
    float _976 = _975 * 0.4166666567325592f;
    float _977 = exp2(_976);
    float _978 = _977 * 1.0549999475479126f;
    float _979 = _978 + -0.054999999701976776f;
    _983 = _979;
  } else {
    float _981 = _970 * 12.923210144042969f;
    _983 = _981;
  }
  bool _984 = !(_971 >= 0.0030399328097701073f);
  if (!_984) {
    float _986 = log2(_971);
    float _987 = _986 * 0.4166666567325592f;
    float _988 = exp2(_987);
    float _989 = _988 * 1.0549999475479126f;
    float _990 = _989 + -0.054999999701976776f;
    _994 = _990;
  } else {
    float _992 = _971 * 12.923210144042969f;
    _994 = _992;
  }
  bool _995 = !(_972 >= 0.0030399328097701073f);
  if (!_995) {
    float _997 = log2(_972);
    float _998 = _997 * 0.4166666567325592f;
    float _999 = exp2(_998);
    float _1000 = _999 * 1.0549999475479126f;
    float _1001 = _1000 + -0.054999999701976776f;
    _1005 = _1001;
  } else {
    float _1003 = _972 * 12.923210144042969f;
    _1005 = _1003;
  }
  // Preserve the game's own cached result for immediate switching to Vanilla.
  float3 code = float3(_983, _994, _1005);
#if LOOK_COUNT > 0
  code = ApplyDisplayLook(code, float4(BlendDisplayLUTs(saturate(code)), g_TML.m_Grayscale));
#endif
  g_ToneMapLookupOutput[SV_DispatchThreadID] = float4(code / g_TML.m_ExtSrgbScale, 0.f);
}
