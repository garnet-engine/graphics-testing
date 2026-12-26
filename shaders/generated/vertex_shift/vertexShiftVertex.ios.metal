#include <metal_stdlib>
#include <simd/simd.h>

using namespace metal;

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

struct VertexShiftParameters_std140
{
    float travel;
};

constant float _1783 = {};

struct vertexShiftVertex_out
{
    float3 entryPointParam_vertexShiftVertex_worldPosition [[user(locn0)]];
    float3 entryPointParam_vertexShiftVertex_worldNormal [[user(locn1)]];
    float2 entryPointParam_vertexShiftVertex_texcoord [[user(locn2)]];
    float4 entryPointParam_vertexShiftVertex_vertexColor [[user(locn3)]];
    float3 entryPointParam_vertexShiftVertex_objectPosition [[user(locn4)]];
    float2 entryPointParam_vertexShiftVertex_texcoord1 [[user(locn5)]];
    float2 entryPointParam_vertexShiftVertex_texcoord2 [[user(locn6)]];
    float2 entryPointParam_vertexShiftVertex_texcoord3 [[user(locn7)]];
    float4 entryPointParam_vertexShiftVertex_worldTangent [[user(locn8)]];
    float4 entryPointParam_vertexShiftVertex_currClip [[user(locn9)]];
    float4 entryPointParam_vertexShiftVertex_prevClip [[user(locn10)]];
    float4 gl_Position [[position]];
};

struct vertexShiftVertex_in
{
    float3 input_position [[attribute(0)]];
    float2 input_uv [[attribute(1)]];
    float3 input_normal [[attribute(2)]];
    float4 input_jointIndices [[attribute(3)]];
    float4 input_jointWeights [[attribute(4)]];
    float4 input_color [[attribute(5)]];
    float2 input_uv1 [[attribute(6)]];
    float2 input_uv2 [[attribute(7)]];
    float2 input_uv3 [[attribute(8)]];
    float4 input_tangent [[attribute(9)]];
    float4 input_instanceCol0 [[attribute(10)]];
    float4 input_instanceCol1 [[attribute(11)]];
    float4 input_instanceCol2 [[attribute(12)]];
    float4 input_instanceCol3 [[attribute(13)]];
};

vertex vertexShiftVertex_out vertexShiftVertex(vertexShiftVertex_in in [[stage_in]], constant Draw3D_std140& draw [[buffer(2)]], constant VertexShiftParameters_std140& parameters [[buffer(9)]], texture2d<float> morphTargetsImage [[texture(13)]], sampler morphTargetsImageSmplr [[sampler(13)]], uint gl_InstanceIndex [[instance_id]], uint gl_VertexIndex [[vertex_id]])
{
    vertexShiftVertex_out out = {};
    float2 _1737 = in.input_uv;
    float4 _1739 = in.input_jointIndices;
    float4 _1740 = in.input_jointWeights;
    float4 _1741 = in.input_color;
    float2 _1742 = in.input_uv1;
    float2 _1743 = in.input_uv2;
    float2 _1744 = in.input_uv3;
    float4 _1745 = in.input_tangent;
    float4 _1746 = in.input_instanceCol0;
    float4 _1747 = in.input_instanceCol1;
    float4 _1748 = in.input_instanceCol2;
    float4 _1749 = in.input_instanceCol3;
    int _1027 = int(draw.morphParams.x + 0.5);
    bool _1001;
    float3 _1002;
    float3 _1003;
    float3 _1004;
    if (_1027 > 0)
    {
        int _1034 = max(int(draw.morphParams.y + 0.5), 1);
        int _1039 = max(int(draw.morphParams.z + 0.5), 1);
        int _1044 = max(int(draw.morphParams.w + 0.5), 1);
        int _1046 = int(gl_VertexIndex) - _1034 * (int(gl_VertexIndex) / _1034);
        int _1047 = int(gl_VertexIndex) / _1034;
        bool _1051 = draw.clusterParams.w > 0.5;
        _1001 = false;
        int _1005 = 0;
        _1002 = in.input_position;
        _1003 = in.input_normal;
        int _1006;
        bool _1007;
        bool _1008;
        int _1009;
        float _1492;
        for (;;)
        {
            bool _1054_ladder_break = false;
            do
            {
                if (!(_1005 < 8))
                {
                    _1054_ladder_break = true;
                    break;
                }
                if (_1005 >= _1027)
                {
                    _1054_ladder_break = true;
                    break;
                }
                do
                {
                    if (_1005 == 0)
                    {
                        _1492 = draw.morphWeights.data[0].x;
                        break;
                    }
                    if (_1005 == 1)
                    {
                        _1492 = draw.morphWeights.data[0].y;
                        break;
                    }
                    if (_1005 == 2)
                    {
                        _1492 = draw.morphWeights.data[0].z;
                        break;
                    }
                    if (_1005 == 3)
                    {
                        _1492 = draw.morphWeights.data[0].w;
                        break;
                    }
                    if (_1005 == 4)
                    {
                        _1492 = draw.morphWeights.data[1].x;
                        break;
                    }
                    if (_1005 == 5)
                    {
                        _1492 = draw.morphWeights.data[1].y;
                        break;
                    }
                    if (_1005 == 6)
                    {
                        _1492 = draw.morphWeights.data[1].z;
                        break;
                    }
                    _1492 = draw.morphWeights.data[1].w;
                    break;
                } while(false);
                if (abs(_1492) < 9.9999999747524270787835121154785e-07)
                {
                    _1004 = _1003;
                    break;
                }
                int _1071 = _1005 * 2;
                int _1073 = (_1071 * _1039) + _1047;
                if (_1051)
                {
                    _1006 = (_1044 - 1) - _1073;
                }
                else
                {
                    _1006 = _1073;
                }
                float4 _1083 = morphTargetsImage.read(uint2(int2(_1046, _1006)), 0);
                if (draw.attributes.y > 0.0)
                {
                    _1007 = _1083.w > 0.5;
                }
                else
                {
                    _1007 = false;
                }
                if (_1007)
                {
                    int _1102 = ((_1071 + 1) * _1039) + _1047;
                    if (_1051)
                    {
                        _1009 = (_1044 - 1) - _1102;
                    }
                    else
                    {
                        _1009 = _1102;
                    }
                    _1008 = true;
                    _1004 = _1003 + (morphTargetsImage.read(uint2(int2(_1046, _1009)), 0).xyz * _1492);
                }
                else
                {
                    _1008 = _1001;
                    _1004 = _1003;
                }
                _1001 = _1008;
                _1002 += (_1083.xyz * _1492);
                break;
            } while(false);
            if (_1054_ladder_break)
            {
                break;
            }
            _1005++;
            _1003 = _1004;
            continue;
        }
        if (_1001)
        {
            _1001 = dot(_1003, _1003) > 9.9999999600419720025001879548654e-13;
        }
        else
        {
            _1001 = false;
        }
        if (_1001)
        {
            _1004 = fast::normalize(_1003);
        }
        else
        {
            _1004 = _1003;
        }
    }
    else
    {
        _1002 = in.input_position;
        _1004 = in.input_normal;
    }
    float4 _1149 = float4(_1002, 1.0);
    float4x4 _1010;
    if (draw.instanceParams.x > 0.5)
    {
        _1010 = transpose(float4x4(_1746, _1747, _1748, _1749));
    }
    else
    {
        _1010 = transpose(draw.models.data[uint(int(gl_InstanceIndex))]);
    }
    float4x4 _1011;
    if (draw.attributes.w > 0.0)
    {
        int4 _1177 = int4(_1739);
        int _1181 = _1177.x;
        int _1195 = _1177.y;
        int _1221 = _1177.z;
        int _1247 = _1177.w;
        float4x4 _1272 = float4x4((((float4(draw.joints.data[_1181][0][0], draw.joints.data[_1181][1][0], draw.joints.data[_1181][2][0], draw.joints.data[_1181][3][0]) * _1740.x) + (float4(draw.joints.data[_1195][0][0], draw.joints.data[_1195][1][0], draw.joints.data[_1195][2][0], draw.joints.data[_1195][3][0]) * _1740.y)) + (float4(draw.joints.data[_1221][0][0], draw.joints.data[_1221][1][0], draw.joints.data[_1221][2][0], draw.joints.data[_1221][3][0]) * _1740.z)) + (float4(draw.joints.data[_1247][0][0], draw.joints.data[_1247][1][0], draw.joints.data[_1247][2][0], draw.joints.data[_1247][3][0]) * _1740.w), (((float4(draw.joints.data[_1181][0][1], draw.joints.data[_1181][1][1], draw.joints.data[_1181][2][1], draw.joints.data[_1181][3][1]) * _1740.x) + (float4(draw.joints.data[_1195][0][1], draw.joints.data[_1195][1][1], draw.joints.data[_1195][2][1], draw.joints.data[_1195][3][1]) * _1740.y)) + (float4(draw.joints.data[_1221][0][1], draw.joints.data[_1221][1][1], draw.joints.data[_1221][2][1], draw.joints.data[_1221][3][1]) * _1740.z)) + (float4(draw.joints.data[_1247][0][1], draw.joints.data[_1247][1][1], draw.joints.data[_1247][2][1], draw.joints.data[_1247][3][1]) * _1740.w), (((float4(draw.joints.data[_1181][0][2], draw.joints.data[_1181][1][2], draw.joints.data[_1181][2][2], draw.joints.data[_1181][3][2]) * _1740.x) + (float4(draw.joints.data[_1195][0][2], draw.joints.data[_1195][1][2], draw.joints.data[_1195][2][2], draw.joints.data[_1195][3][2]) * _1740.y)) + (float4(draw.joints.data[_1221][0][2], draw.joints.data[_1221][1][2], draw.joints.data[_1221][2][2], draw.joints.data[_1221][3][2]) * _1740.z)) + (float4(draw.joints.data[_1247][0][2], draw.joints.data[_1247][1][2], draw.joints.data[_1247][2][2], draw.joints.data[_1247][3][2]) * _1740.w), (((float4(draw.joints.data[_1181][0][3], draw.joints.data[_1181][1][3], draw.joints.data[_1181][2][3], draw.joints.data[_1181][3][3]) * _1740.x) + (float4(draw.joints.data[_1195][0][3], draw.joints.data[_1195][1][3], draw.joints.data[_1195][2][3], draw.joints.data[_1195][3][3]) * _1740.y)) + (float4(draw.joints.data[_1221][0][3], draw.joints.data[_1221][1][3], draw.joints.data[_1221][2][3], draw.joints.data[_1221][3][3]) * _1740.z)) + (float4(draw.joints.data[_1247][0][3], draw.joints.data[_1247][1][3], draw.joints.data[_1247][2][3], draw.joints.data[_1247][3][3]) * _1740.w));
        _1010 = _1272 * _1010;
        _1011 = _1272;
    }
    else
    {
        _1011 = float4x4(float4(1.0, 0.0, 0.0, 0.0), float4(0.0, 1.0, 0.0, 0.0), float4(0.0, 0.0, 1.0, 0.0), float4(0.0, 0.0, 0.0, 1.0));
    }
    float3 _1638 = (_1149 * _1010).xyz;
    float3 _1283 = float4(_1010[0].x, _1010[1].x, _1010[2].x, _1783).xyz;
    float3 _1286 = float4(_1010[0].y, _1010[1].y, _1010[2].y, _1783).xyz;
    float3 _1289 = float4(_1010[0].z, _1010[1].z, _1010[2].z, _1783).xyz;
    float3 _1290 = cross(_1286, _1289);
    if (draw.attributes.y > 0.0)
    {
        float _1299 = dot(_1283, _1290);
        float _1625;
        if (_1299 > 0.0)
        {
            _1625 = 1.0;
        }
        else
        {
            if (_1299 < 0.0)
            {
                _1625 = -1.0;
            }
            else
            {
                _1625 = 0.0;
            }
        }
        _1003 = (_1004 * transpose(float3x3(_1290, cross(_1289, _1283), cross(_1283, _1286)))) * _1625;
    }
    else
    {
        _1003 = float3(0.0);
    }
    float3 _1639 = _1003;
    float4 _1646;
    if (draw.probeGrid.w > 0.5)
    {
        _1646 = float4((float4(_1745.xyz, 0.0) * _1010).xyz, _1745.w);
    }
    else
    {
        _1646 = float4(0.0, 0.0, 0.0, 1.0);
    }
    float2 _1012;
    if (draw.attributes.x > 0.0)
    {
        _1012 = _1737;
    }
    else
    {
        _1012 = float2(0.0);
    }
    float2 _1640 = _1012;
    if (draw.attributes.x > 1.5)
    {
        _1012 = _1742;
    }
    else
    {
        _1012 = _1640;
    }
    float2 _1643 = _1012;
    if (draw.attributes.x > 2.5)
    {
        _1012 = _1743;
    }
    else
    {
        _1012 = _1640;
    }
    float2 _1644 = _1012;
    if (draw.attributes.x > 3.5)
    {
        _1012 = _1744;
    }
    else
    {
        _1012 = _1640;
    }
    float2 _1645 = _1012;
    float4 _1013;
    if (draw.options.x > 0.0)
    {
        _1013 = _1741;
    }
    else
    {
        _1013 = float4(1.0);
    }
    float4 _1641 = _1013;
    float3 _1642 = _1002;
    float4 _1385 = draw.viewProjection * float4(_1638, 1.0);
    float4 _1014 = _1385;
    float4 _1647 = _1385;
    float4 _1648;
    if (draw.shadow.z == 3.0)
    {
        float4x4 _1015;
        if (draw.attributes.w > 0.0)
        {
            _1015 = _1011 * transpose(draw.previousModel);
        }
        else
        {
            _1015 = transpose(draw.previousModel);
        }
        _1648 = draw.previousViewProjection * float4((_1149 * _1015).xyz, 1.0);
    }
    else
    {
        _1648 = _1014;
    }
    if (draw.outline.x > 0.0)
    {
        _1001 = draw.attributes.y > 0.0;
    }
    else
    {
        _1001 = false;
    }
    if (_1001)
    {
        _1001 = _1014.w > 0.0;
    }
    else
    {
        _1001 = false;
    }
    if (_1001)
    {
        float4 _1438 = draw.viewProjection * float4(_1639, 0.0);
        float2 _1450 = ((_1438.xy * _1014.w) - (_1014.xy * _1438.w)) / draw.outline.yz;
        float _1451 = length(_1450);
        if (_1451 > 9.9999999600419720025001879548654e-13)
        {
            float _1016;
            if (draw.outline.w > 0.0)
            {
                _1016 = precise::min(_1014.w, draw.outline.w);
            }
            else
            {
                _1016 = _1014.w;
            }
            float2 _1481 = _1014.xy + (((((_1450 / float2(_1451)) * draw.outline.x) * length(in.input_normal)) * draw.outline.yz) * _1016);
            float4 _1776 = _1014;
            _1776.x = _1481.x;
            _1776.y = _1481.y;
            _1014 = _1776;
        }
    }
    float4 _1489 = _1014;
    _1489.x = _1489.x + (parameters.travel * _1489.w);
    out.gl_Position = _1489;
    out.entryPointParam_vertexShiftVertex_worldPosition = _1638;
    out.entryPointParam_vertexShiftVertex_worldNormal = _1639;
    out.entryPointParam_vertexShiftVertex_texcoord = _1640;
    out.entryPointParam_vertexShiftVertex_vertexColor = _1641;
    out.entryPointParam_vertexShiftVertex_objectPosition = _1642;
    out.entryPointParam_vertexShiftVertex_texcoord1 = _1643;
    out.entryPointParam_vertexShiftVertex_texcoord2 = _1644;
    out.entryPointParam_vertexShiftVertex_texcoord3 = _1645;
    out.entryPointParam_vertexShiftVertex_worldTangent = _1646;
    out.entryPointParam_vertexShiftVertex_currClip = _1647;
    out.entryPointParam_vertexShiftVertex_prevClip = _1648;
    return out;
}

