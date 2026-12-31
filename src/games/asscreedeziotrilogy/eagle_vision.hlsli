#ifndef AC2_EAGLE_VISION_HLSLI
#define AC2_EAGLE_VISION_HLSLI

#include "./shared.h"

// Eagle Vision adds its signed, 0.5-biased glow/streak filters after the scene
// LUT and PsychoV. Preserve that encoded-domain composition and its black floor.
// The proxy fits the preserved HDR composition after this addition.
float3 AC2CompositeEagleVision(float3 encoded_scene, float3 encoded_effect) {
  float3 composite = encoded_scene + encoded_effect;
  if (!TONE_MAP_IS_PSYCHOV) {
    return saturate(composite);
  }
  // Negative BT.709 components can represent valid BT.2020 primaries.
  // Bound subtraction without clipping the incoming scene at zero.
  return max(composite, min(encoded_scene, 0.f.xxx));
}

#endif
