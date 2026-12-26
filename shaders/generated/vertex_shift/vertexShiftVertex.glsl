#version 330

struct _Array_std140_matrix_float_4_4_32
{
    mat4 data[32];
};

struct _Array_std140_vector_float_4_23
{
    vec4 data[23];
};

struct _Array_std140_matrix_float_4_4_128
{
    mat4 data[128];
};

struct _Array_std140_vector_float_4_6
{
    vec4 data[6];
};

struct _Array_std140_vector_float_4_8
{
    vec4 data[8];
};

struct _Array_std140_vector_float_4_48
{
    vec4 data[48];
};

struct _Array_std140_vector_float_4_15
{
    vec4 data[15];
};

struct _Array_std140_vector_float_4_2
{
    vec4 data[2];
};

float _1783;

layout(std140) uniform garnet_block2
{
    layout(row_major) mat4 viewProjection;
    layout(row_major) _Array_std140_matrix_float_4_4_32 models;
    vec4 tint;
    vec4 material;
    vec4 attributes;
    vec4 uvU;
    vec4 uvV;
    _Array_std140_vector_float_4_23 environment;
    vec4 options;
    layout(row_major) mat4 shadowView;
    vec4 shadow;
    layout(row_major) _Array_std140_matrix_float_4_4_128 joints;
    vec4 physical;
    vec4 emission;
    vec4 mapFlags;
    _Array_std140_vector_float_4_6 diffuseProbe;
    _Array_std140_vector_float_4_8 spotCones;
    _Array_std140_vector_float_4_48 boundShadow;
    vec4 outline;
    vec4 clipPlane;
    layout(row_major) mat4 inverseViewProjection;
    vec4 sceneDepthParams;
    _Array_std140_vector_float_4_15 cascadeShadow;
    _Array_std140_vector_float_4_2 sceneEnv;
    vec4 lightmap;
    vec4 lightmapRect;
    layout(row_major) mat4 previousViewProjection;
    layout(row_major) mat4 previousModel;
    vec4 probeBoundsMin;
    vec4 probeBoundsMax;
    vec4 probeGrid;
    vec4 clusterParams;
    vec4 reflectionBoundsMin;
    vec4 reflectionBoundsMax;
    vec4 reflectionOrigin;
    _Array_std140_vector_float_4_2 morphWeights;
    vec4 morphParams;
    vec4 clusterGridParams;
    vec4 clusterDepthParams;
    vec4 clusterViewZ;
    vec4 instanceParams;
} draw;

layout(std140) uniform garnet_block9
{
    float travel;
} parameters;

uniform sampler2D garnet_sampler13;

layout(location = 0) in vec3 input_position;
layout(location = 1) in vec2 input_uv;
layout(location = 2) in vec3 input_normal;
layout(location = 3) in vec4 input_jointIndices;
layout(location = 4) in vec4 input_jointWeights;
layout(location = 5) in vec4 input_color;
layout(location = 6) in vec2 input_uv1;
layout(location = 7) in vec2 input_uv2;
layout(location = 8) in vec2 input_uv3;
layout(location = 9) in vec4 input_tangent;
layout(location = 10) in vec4 input_instanceCol0;
layout(location = 11) in vec4 input_instanceCol1;
layout(location = 12) in vec4 input_instanceCol2;
layout(location = 13) in vec4 input_instanceCol3;
out vec3 garnet_varying0;
out vec3 garnet_varying1;
out vec2 garnet_varying2;
out vec4 garnet_varying3;
out vec3 garnet_varying4;
out vec2 garnet_varying5;
out vec2 garnet_varying6;
out vec2 garnet_varying7;
out vec4 garnet_varying8;
out vec4 garnet_varying9;
out vec4 garnet_varying10;

mat4 spvWorkaroundRowMajor(mat4 wrap) { return wrap; }

void main()
{
    vec2 _1737 = input_uv;
    vec4 _1739 = input_jointIndices;
    vec4 _1740 = input_jointWeights;
    vec4 _1741 = input_color;
    vec2 _1742 = input_uv1;
    vec2 _1743 = input_uv2;
    vec2 _1744 = input_uv3;
    vec4 _1745 = input_tangent;
    vec4 _1746 = input_instanceCol0;
    vec4 _1747 = input_instanceCol1;
    vec4 _1748 = input_instanceCol2;
    vec4 _1749 = input_instanceCol3;
    int _1027 = int(draw.morphParams.x + 0.5);
    bool _1001;
    vec3 _1002;
    vec3 _1003;
    vec3 _1004;
    if (_1027 > 0)
    {
        int _1034 = max(int(draw.morphParams.y + 0.5), 1);
        int _1039 = max(int(draw.morphParams.z + 0.5), 1);
        int _1044 = max(int(draw.morphParams.w + 0.5), 1);
        int _1046 = gl_VertexID - _1034 * (gl_VertexID / _1034);
        int _1047 = gl_VertexID / _1034;
        bool _1051 = draw.clusterParams.w > 0.5;
        _1001 = false;
        int _1005 = 0;
        _1002 = input_position;
        _1003 = input_normal;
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
                vec4 _1083 = texelFetch(garnet_sampler13, ivec2(_1046, _1006), 0);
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
                    _1004 = _1003 + (texelFetch(garnet_sampler13, ivec2(_1046, _1009), 0).xyz * _1492);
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
            _1004 = normalize(_1003);
        }
        else
        {
            _1004 = _1003;
        }
    }
    else
    {
        _1002 = input_position;
        _1004 = input_normal;
    }
    vec4 _1149 = vec4(_1002, 1.0);
    mat4 _1010;
    if (draw.instanceParams.x > 0.5)
    {
        _1010 = transpose(mat4(_1746, _1747, _1748, _1749));
    }
    else
    {
        _1010 = spvWorkaroundRowMajor(draw.models.data[uint(gl_InstanceID)]);
    }
    mat4 _1011;
    if (draw.attributes.w > 0.0)
    {
        ivec4 _1177 = ivec4(_1739);
        int _1181 = _1177.x;
        int _1195 = _1177.y;
        int _1221 = _1177.z;
        int _1247 = _1177.w;
        mat4 _1272 = mat4((((spvWorkaroundRowMajor(draw.joints.data[_1181])[0] * _1740.x) + (spvWorkaroundRowMajor(draw.joints.data[_1195])[0] * _1740.y)) + (spvWorkaroundRowMajor(draw.joints.data[_1221])[0] * _1740.z)) + (spvWorkaroundRowMajor(draw.joints.data[_1247])[0] * _1740.w), (((spvWorkaroundRowMajor(draw.joints.data[_1181])[1] * _1740.x) + (spvWorkaroundRowMajor(draw.joints.data[_1195])[1] * _1740.y)) + (spvWorkaroundRowMajor(draw.joints.data[_1221])[1] * _1740.z)) + (spvWorkaroundRowMajor(draw.joints.data[_1247])[1] * _1740.w), (((spvWorkaroundRowMajor(draw.joints.data[_1181])[2] * _1740.x) + (spvWorkaroundRowMajor(draw.joints.data[_1195])[2] * _1740.y)) + (spvWorkaroundRowMajor(draw.joints.data[_1221])[2] * _1740.z)) + (spvWorkaroundRowMajor(draw.joints.data[_1247])[2] * _1740.w), (((spvWorkaroundRowMajor(draw.joints.data[_1181])[3] * _1740.x) + (spvWorkaroundRowMajor(draw.joints.data[_1195])[3] * _1740.y)) + (spvWorkaroundRowMajor(draw.joints.data[_1221])[3] * _1740.z)) + (spvWorkaroundRowMajor(draw.joints.data[_1247])[3] * _1740.w));
        _1010 = _1272 * _1010;
        _1011 = _1272;
    }
    else
    {
        _1011 = mat4(vec4(1.0, 0.0, 0.0, 0.0), vec4(0.0, 1.0, 0.0, 0.0), vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
    }
    vec3 _1638 = (_1149 * _1010).xyz;
    vec3 _1283 = vec4(_1010[0].x, _1010[1].x, _1010[2].x, _1783).xyz;
    vec3 _1286 = vec4(_1010[0].y, _1010[1].y, _1010[2].y, _1783).xyz;
    vec3 _1289 = vec4(_1010[0].z, _1010[1].z, _1010[2].z, _1783).xyz;
    vec3 _1290 = cross(_1286, _1289);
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
        _1003 = (_1004 * transpose(mat3(_1290, cross(_1289, _1283), cross(_1283, _1286)))) * _1625;
    }
    else
    {
        _1003 = vec3(0.0);
    }
    vec3 _1639 = _1003;
    vec4 _1646;
    if (draw.probeGrid.w > 0.5)
    {
        _1646 = vec4((vec4(_1745.xyz, 0.0) * _1010).xyz, _1745.w);
    }
    else
    {
        _1646 = vec4(0.0, 0.0, 0.0, 1.0);
    }
    vec2 _1012;
    if (draw.attributes.x > 0.0)
    {
        _1012 = _1737;
    }
    else
    {
        _1012 = vec2(0.0);
    }
    vec2 _1640 = _1012;
    if (draw.attributes.x > 1.5)
    {
        _1012 = _1742;
    }
    else
    {
        _1012 = _1640;
    }
    vec2 _1643 = _1012;
    if (draw.attributes.x > 2.5)
    {
        _1012 = _1743;
    }
    else
    {
        _1012 = _1640;
    }
    vec2 _1644 = _1012;
    if (draw.attributes.x > 3.5)
    {
        _1012 = _1744;
    }
    else
    {
        _1012 = _1640;
    }
    vec2 _1645 = _1012;
    vec4 _1013;
    if (draw.options.x > 0.0)
    {
        _1013 = _1741;
    }
    else
    {
        _1013 = vec4(1.0);
    }
    vec4 _1641 = _1013;
    vec3 _1642 = _1002;
    vec4 _1385 = vec4(_1638, 1.0) * spvWorkaroundRowMajor(draw.viewProjection);
    vec4 _1014 = _1385;
    vec4 _1647 = _1385;
    vec4 _1648;
    if (draw.shadow.z == 3.0)
    {
        mat4 _1015;
        if (draw.attributes.w > 0.0)
        {
            _1015 = _1011 * spvWorkaroundRowMajor(draw.previousModel);
        }
        else
        {
            _1015 = spvWorkaroundRowMajor(draw.previousModel);
        }
        _1648 = vec4((_1149 * _1015).xyz, 1.0) * spvWorkaroundRowMajor(draw.previousViewProjection);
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
        vec4 _1438 = vec4(_1639, 0.0) * spvWorkaroundRowMajor(draw.viewProjection);
        vec2 _1450 = ((_1438.xy * _1014.w) - (_1014.xy * _1438.w)) / draw.outline.yz;
        float _1451 = length(_1450);
        if (_1451 > 9.9999999600419720025001879548654e-13)
        {
            float _1016;
            if (draw.outline.w > 0.0)
            {
                _1016 = min(_1014.w, draw.outline.w);
            }
            else
            {
                _1016 = _1014.w;
            }
            vec2 _1481 = _1014.xy + (((((_1450 / vec2(_1451)) * draw.outline.x) * length(input_normal)) * draw.outline.yz) * _1016);
            vec4 _1776 = _1014;
            _1776.x = _1481.x;
            _1776.y = _1481.y;
            _1014 = _1776;
        }
    }
    vec4 _1489 = _1014;
    _1489.x = _1489.x + (parameters.travel * _1489.w);
    gl_Position = _1489;
    garnet_varying0 = _1638;
    garnet_varying1 = _1639;
    garnet_varying2 = _1640;
    garnet_varying3 = _1641;
    garnet_varying4 = _1642;
    garnet_varying5 = _1643;
    garnet_varying6 = _1644;
    garnet_varying7 = _1645;
    garnet_varying8 = _1646;
    garnet_varying9 = _1647;
    garnet_varying10 = _1648;
    gl_Position.z = 2.0 * gl_Position.z - gl_Position.w;
}

