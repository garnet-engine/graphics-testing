#include <metal_stdlib>
#include <simd/simd.h>

using namespace metal;

struct ParameterTintParameters_std140
{
    float4 color;
};

struct parameterTintFragment_out
{
    float4 entryPointParam_parameterTintFragment [[color(0)]];
};

fragment parameterTintFragment_out parameterTintFragment(constant ParameterTintParameters_std140& parameters [[buffer(9)]])
{
    parameterTintFragment_out out = {};
    out.entryPointParam_parameterTintFragment = parameters.color;
    return out;
}

