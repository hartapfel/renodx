#ifndef SRC_GAMES_GOTSUSHIMA_EFFECTS_RCAS_COPY_HLSLI_
#define SRC_GAMES_GOTSUSHIMA_EFFECTS_RCAS_COPY_HLSLI_

void CopyUnsharpenedScene(Texture2D<float4> source, RWTexture2D<float4> target, uint2 group, uint lane) {
  // Each lane covers the same position in the four 8x8 quadrants.
  uint2 pixel = group * 16u + uint2((lane >> 1u) & 7u, ((lane >> 3u) & 6u) | (lane & 1u));
  static const uint2 offsets[4] = {uint2(0, 0), uint2(8, 0), uint2(8, 8), uint2(0, 8)};
  [unroll] for (uint i = 0; i < 4; ++i) {
    uint2 xy = pixel + offsets[i];
    target[xy] = float4(source.Load(int3(xy, 0)).rgb, 1.f);
  }
}

#endif
