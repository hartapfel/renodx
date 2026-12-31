#ifndef SRC_GAMES_ASSCREEDEZIOTRILOGY_UI_HLSLI_
#define SRC_GAMES_ASSCREEDEZIOTRILOGY_UI_HLSLI_

#include "./presentation.hlsli"

float3 AC2ScaleUI(float4 color) {
  if (!TONE_MAP_IS_PSYCHOV) {
    return color.rgb;
  }
  return AC2EncodeOverlay(
      renodx::draw::DecodeColor(color.rgb, RENODX_SWAP_CHAIN_DECODING)
          * (min(RENODX_GRAPHICS_WHITE_NITS, RENODX_PEAK_WHITE_NITS) / RENODX_DIFFUSE_WHITE_NITS),
      color.a);
}

#endif  // SRC_GAMES_ASSCREEDEZIOTRILOGY_UI_HLSLI_
