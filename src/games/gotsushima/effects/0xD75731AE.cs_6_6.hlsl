#include "./rcas_copy.hlsli"

// The game's RCAS dispatch writes a separate target. When Lilium's RCAS
// replaces it, keep the copy and opaque alpha, dropping the five-tap filter.
ByteAddressBuffer descriptors : register(t1, space1);

cbuffer Root : register(b14) {
  uint root_offset;
  uint root_unused;
};

[numthreads(64, 1, 1)]
void main(uint3 group : SV_GroupID, uint3 lane : SV_GroupThreadID) {
  Texture2D<float4> source = ResourceDescriptorHeap[descriptors.Load(root_offset)];
  RWTexture2D<float4> target = ResourceDescriptorHeap[descriptors.Load(root_offset + 32u)];
  CopyUnsharpenedScene(source, target, group.xy, lane.x);
}
