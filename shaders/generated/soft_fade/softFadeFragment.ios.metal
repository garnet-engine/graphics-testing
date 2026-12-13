#include <metal_stdlib>
#include <simd/simd.h>

using namespace metal;

struct SoftFadeParameters_std140
{
    packed_float3 color;
    float fadeDistance;
};

struct _Array_std140_matrix_float_4_4_32
{
    float4x4 data[32];
};

struct _Array_std140_vector_float_4_23
{
    float4 data[23];
};

struct _Array_std140_matrix_float_4_4_128
{
    float4x4 data[128];
};

struct _Array_std140_vector_float_4_6
{
    float4 data[6];
};

struct _Array_std140_vector_float_4_8
{
    float4 data[8];
};

struct _Array_std140_vector_float_4_48
{
    float4 data[48];
};

struct _Array_std140_vector_float_4_15
{
    float4 data[15];
};

struct _Array_std140_vector_float_4_2
{
    float4 data[2];
};

struct Draw3D_std140
{
    float4x4 viewProjection;
    _Array_std140_matrix_float_4_4_32 models;
    float4 tint;
    float4 material;
    float4 attributes;
    float4 uvU;
    float4 uvV;
    _Array_std140_vector_float_4_23 environment;
    float4 options;
    float4x4 shadowView;
    float4 shadow;
    _Array_std140_matrix_float_4_4_128 joints;
    float4 physical;
    float4 emission;
    float4 mapFlags;
    _Array_std140_vector_float_4_6 diffuseProbe;
    _Array_std140_vector_float_4_8 spotCones;
    _Array_std140_vector_float_4_48 boundShadow;
    float4 outline;
    float4 clipPlane;
    float4x4 inverseViewProjection;
    float4 sceneDepthParams;
    _Array_std140_vector_float_4_15 cascadeShadow;
    _Array_std140_vector_float_4_2 sceneEnv;
    float4 lightmap;
    float4 lightmapRect;
    float4x4 previousViewProjection;
    float4x4 previousModel;
    float4 probeBoundsMin;
    float4 probeBoundsMax;
    float4 probeGrid;
    float4 clusterParams;
    float4 reflectionBoundsMin;
    float4 reflectionBoundsMax;
    float4 reflectionOrigin;
    _Array_std140_vector_float_4_2 morphWeights;
    float4 morphParams;
    float4 clusterGridParams;
    float4 clusterDepthParams;
    float4 clusterViewZ;
    float4 instanceParams;
};

struct softFadeFragment_out
{
    float4 entryPointParam_softFadeFragment [[color(0)]];
};

struct softFadeFragment_in
{
    float3 input_worldPosition [[user(locn0)]];
};

fragment softFadeFragment_out softFadeFragment(softFadeFragment_in in [[stage_in]], constant Draw3D_std140& draw [[buffer(2)]], constant SoftFadeParameters_std140& parameters [[buffer(9)]], texture2d<float> sceneDepthImage [[texture(8)]], sampler sceneDepthImageSmplr [[sampler(8)]], float4 gl_FragCoord [[position]])
{
    softFadeFragment_out out = {};
    float _188;
    do
    {
        if (parameters.fadeDistance <= 0.0)
        {
            _188 = 1.0;
            break;
        }
        float _200;
        do
        {
            uint2 _256 = uint2(sceneDepthImage.get_width(), sceneDepthImage.get_height());
            float4 _247 = sceneDepthImage.read(uint2(int3(clamp(int2(floor(gl_FragCoord.xy)), int2(0), int2(float2(float(_256.x), float(_256.y))) - int2(1)), 0).xy), 0);
            float _249 = _247.x;
            if (_249 >= 1.0)
            {
                _200 = 1000000.0;
                break;
            }
            float2 _215 = ((gl_FragCoord.xy * draw.sceneDepthParams.xy) * 2.0) - float2(1.0);
            _215.y = _215.y * draw.sceneDepthParams.w;
            float4 _225 = draw.inverseViewProjection * float4(_215, _249, 1.0);
            _200 = length((_225.xyz / float3(_225.w)) - in.input_worldPosition);
            break;
        } while(false);
        _188 = smoothstep(0.0, parameters.fadeDistance, _200);
        break;
    } while(false);
    out.entryPointParam_softFadeFragment = float4(float3(parameters.color) * _188, _188);
    return out;
}

