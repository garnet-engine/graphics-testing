// Composition fixture: a blended colour that fades out near the opaque scene
// behind it, through `garnetSoftFade` and the scene depth texture.
import garnet.lighting;

struct SoftFadeParameters {
    [Color] float3 color;
    [Range(0, 10)] float fadeDistance;
};

[[vk::binding(9, 0)]] ConstantBuffer<SoftFadeParameters> parameters;

[shader("fragment")]
float4 softFadeFragment(Varyings input) : SV_Target {
    float fade = garnetSoftFade(input.position.xy, input.worldPosition, parameters.fadeDistance);
    return float4(parameters.color * fade, fade);
}
