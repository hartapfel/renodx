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
