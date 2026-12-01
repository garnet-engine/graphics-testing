// Composition fixture: draws its parameter colour, to check that each draw
// binds its own material parameters.
import garnet.mesh3d;

struct ParameterTintParameters {
    [Color] float4 color;
};

[[vk::binding(9, 0)]] ConstantBuffer<ParameterTintParameters> parameters;

[shader("fragment")]
float4 parameterTintFragment(Varyings input) : SV_Target {
    return parameters.color;
}
