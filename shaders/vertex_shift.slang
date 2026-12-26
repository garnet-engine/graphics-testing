// Move a mesh horizontally by a per-draw fraction of the clip width.
// The stock fragment stage must see the same silhouette in every pass.
import garnet.mesh3d;

struct VertexShiftParameters {
    float travel;
};

[[vk::binding(9, 0)]] ConstantBuffer<VertexShiftParameters> parameters;

[shader("vertex")]
Varyings vertexShiftVertex(VertexInput input, uint instance : SV_VulkanInstanceID, uint vertexId : SV_VulkanVertexID) {
    Varyings output = meshVertex(input, instance, vertexId);
    output.position.x += parameters.travel * output.position.w;
    return output;
}
