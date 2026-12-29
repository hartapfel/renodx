#include "./rcas_copy.hlsli"

// FSR 3 multiplies by t0 exposure before RCAS, then divides by the same
// exposure for output. With RCAS bypassed, t1.rgb is already in output units.
// Replace the history weight in alpha with 1, just like the original pass.
Texture2D<float4> source : register(t1);
RWTexture2D<float4> target : register(u0);

[numthreads(64, 1, 1)]
void main(uint3 group : SV_GroupID, uint3 lane : SV_GroupThreadID) {
  CopyUnsharpenedScene(source, target, group.xy, lane.x);
}
