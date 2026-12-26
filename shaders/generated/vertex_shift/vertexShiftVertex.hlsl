struct _Array_std140_matrix_float_4_4_32
{
    column_major float4x4 data[32];
};

struct _Array_std140_vector_float_4_23
{
    float4 data[23];
};

struct _Array_std140_matrix_float_4_4_128
{
    column_major float4x4 data[128];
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

static float _1783;

cbuffer Draw3D_std140 : register(b2, space0)
{
    column_major float4x4 draw_viewProjection : packoffset(c0);
    _Array_std140_matrix_float_4_4_32 draw_models : packoffset(c4);
    float4 draw_tint : packoffset(c132);
    float4 draw_material : packoffset(c133);
    float4 draw_attributes : packoffset(c134);
    float4 draw_uvU : packoffset(c135);
    float4 draw_uvV : packoffset(c136);
    _Array_std140_vector_float_4_23 draw_environment : packoffset(c137);
    float4 draw_options : packoffset(c160);
    column_major float4x4 draw_shadowView : packoffset(c161);
    float4 draw_shadow : packoffset(c165);
    _Array_std140_matrix_float_4_4_128 draw_joints : packoffset(c166);
    float4 draw_physical : packoffset(c678);
    float4 draw_emission : packoffset(c679);
    float4 draw_mapFlags : packoffset(c680);
    _Array_std140_vector_float_4_6 draw_diffuseProbe : packoffset(c681);
    _Array_std140_vector_float_4_8 draw_spotCones : packoffset(c687);
    _Array_std140_vector_float_4_48 draw_boundShadow : packoffset(c695);
    float4 draw_outline : packoffset(c743);
    float4 draw_clipPlane : packoffset(c744);
    column_major float4x4 draw_inverseViewProjection : packoffset(c745);
    float4 draw_sceneDepthParams : packoffset(c749);
    _Array_std140_vector_float_4_15 draw_cascadeShadow : packoffset(c750);
    _Array_std140_vector_float_4_2 draw_sceneEnv : packoffset(c765);
    float4 draw_lightmap : packoffset(c767);
    float4 draw_lightmapRect : packoffset(c768);
    column_major float4x4 draw_previousViewProjection : packoffset(c769);
    column_major float4x4 draw_previousModel : packoffset(c773);
    float4 draw_probeBoundsMin : packoffset(c777);
    float4 draw_probeBoundsMax : packoffset(c778);
    float4 draw_probeGrid : packoffset(c779);
    float4 draw_clusterParams : packoffset(c780);
    float4 draw_reflectionBoundsMin : packoffset(c781);
    float4 draw_reflectionBoundsMax : packoffset(c782);
    float4 draw_reflectionOrigin : packoffset(c783);
    _Array_std140_vector_float_4_2 draw_morphWeights : packoffset(c784);
    float4 draw_morphParams : packoffset(c786);
    float4 draw_clusterGridParams : packoffset(c787);
    float4 draw_clusterDepthParams : packoffset(c788);
    float4 draw_clusterViewZ : packoffset(c789);
    float4 draw_instanceParams : packoffset(c790);
};

cbuffer VertexShiftParameters_std140 : register(b9, space0)
{
    float parameters_travel : packoffset(c0);
};

Texture2D<float4> morphTargetsImage : register(t13, space0);
SamplerState _morphTargetsImage_sampler : register(s13, space0);

static float4 gl_Position;
static int gl_VertexIndex;
static int gl_InstanceIndex;
static float3 input_position;
static float2 input_uv;
static float3 input_normal;
static float4 input_jointIndices;
static float4 input_jointWeights;
static float4 input_color;
static float2 input_uv1;
static float2 input_uv2;
static float2 input_uv3;
static float4 input_tangent;
static float4 input_instanceCol0;
static float4 input_instanceCol1;
static float4 input_instanceCol2;
static float4 input_instanceCol3;
static float3 entryPointParam_vertexShiftVertex_worldPosition;
static float3 entryPointParam_vertexShiftVertex_worldNormal;
static float2 entryPointParam_vertexShiftVertex_texcoord;
static float4 entryPointParam_vertexShiftVertex_vertexColor;
static float3 entryPointParam_vertexShiftVertex_objectPosition;
static float2 entryPointParam_vertexShiftVertex_texcoord1;
static float2 entryPointParam_vertexShiftVertex_texcoord2;
static float2 entryPointParam_vertexShiftVertex_texcoord3;
static float4 entryPointParam_vertexShiftVertex_worldTangent;
static float4 entryPointParam_vertexShiftVertex_currClip;
static float4 entryPointParam_vertexShiftVertex_prevClip;

struct SPIRV_Cross_Input
{
    float3 input_position : TEXCOORD0;
    float2 input_uv : TEXCOORD1;
    float3 input_normal : TEXCOORD2;
    float4 input_jointIndices : TEXCOORD3;
    float4 input_jointWeights : TEXCOORD4;
    float4 input_color : TEXCOORD5;
    float2 input_uv1 : TEXCOORD6;
    float2 input_uv2 : TEXCOORD7;
    float2 input_uv3 : TEXCOORD8;
    float4 input_tangent : TEXCOORD9;
    float4 input_instanceCol0 : TEXCOORD10;
    float4 input_instanceCol1 : TEXCOORD11;
    float4 input_instanceCol2 : TEXCOORD12;
    float4 input_instanceCol3 : TEXCOORD13;
    uint gl_VertexIndex : SV_VertexID;
    uint gl_InstanceIndex : SV_InstanceID;
};

struct SPIRV_Cross_Output
{
    float3 entryPointParam_vertexShiftVertex_worldPosition : TEXCOORD0;
    float3 entryPointParam_vertexShiftVertex_worldNormal : TEXCOORD1;
    float2 entryPointParam_vertexShiftVertex_texcoord : TEXCOORD2;
    float4 entryPointParam_vertexShiftVertex_vertexColor : TEXCOORD3;
    float3 entryPointParam_vertexShiftVertex_objectPosition : TEXCOORD4;
    float2 entryPointParam_vertexShiftVertex_texcoord1 : TEXCOORD5;
    float2 entryPointParam_vertexShiftVertex_texcoord2 : TEXCOORD6;
    float2 entryPointParam_vertexShiftVertex_texcoord3 : TEXCOORD7;
    float4 entryPointParam_vertexShiftVertex_worldTangent : TEXCOORD8;
    float4 entryPointParam_vertexShiftVertex_currClip : TEXCOORD9;
    float4 entryPointParam_vertexShiftVertex_prevClip : TEXCOORD10;
    float4 gl_Position : SV_Position;
};

void vert_main()
{
    float2 _1737 = input_uv;
    float4 _1739 = input_jointIndices;
    float4 _1740 = input_jointWeights;
    float4 _1741 = input_color;
    float2 _1742 = input_uv1;
    float2 _1743 = input_uv2;
    float2 _1744 = input_uv3;
    float4 _1745 = input_tangent;
    float4 _1746 = input_instanceCol0;
    float4 _1747 = input_instanceCol1;
    float4 _1748 = input_instanceCol2;
    float4 _1749 = input_instanceCol3;
    int _1027 = int(draw_morphParams.x + 0.5f);
    bool _1001;
    float3 _1002;
    float3 _1003;
    float3 _1004;
    if (_1027 > 0)
    {
        int _1034 = max(int(draw_morphParams.y + 0.5f), 1);
        int _1039 = max(int(draw_morphParams.z + 0.5f), 1);
        int _1044 = max(int(draw_morphParams.w + 0.5f), 1);
        int _1046 = gl_VertexIndex - _1034 * (gl_VertexIndex / _1034);
        int _1047 = gl_VertexIndex / _1034;
        bool _1051 = draw_clusterParams.w > 0.5f;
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
                        _1492 = draw_morphWeights.data[0].x;
                        break;
                    }
                    if (_1005 == 1)
                    {
                        _1492 = draw_morphWeights.data[0].y;
                        break;
                    }
                    if (_1005 == 2)
                    {
                        _1492 = draw_morphWeights.data[0].z;
                        break;
                    }
                    if (_1005 == 3)
                    {
                        _1492 = draw_morphWeights.data[0].w;
                        break;
                    }
                    if (_1005 == 4)
                    {
                        _1492 = draw_morphWeights.data[1].x;
                        break;
                    }
                    if (_1005 == 5)
                    {
                        _1492 = draw_morphWeights.data[1].y;
                        break;
                    }
                    if (_1005 == 6)
                    {
                        _1492 = draw_morphWeights.data[1].z;
                        break;
                    }
                    _1492 = draw_morphWeights.data[1].w;
                    break;
                } while(false);
                if (abs(_1492) < 9.9999999747524270787835121154785e-07f)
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
                float4 _1083 = morphTargetsImage.Load(int3(int2(_1046, _1006), 0));
                if (draw_attributes.y > 0.0f)
                {
                    _1007 = _1083.w > 0.5f;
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
                    _1004 = _1003 + (morphTargetsImage.Load(int3(int2(_1046, _1009), 0)).xyz * _1492);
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
            _1001 = dot(_1003, _1003) > 9.9999999600419720025001879548654e-13f;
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
    float4 _1149 = float4(_1002, 1.0f);
    float4x4 _1010;
    if (draw_instanceParams.x > 0.5f)
    {
        _1010 = transpose(float4x4(_1746, _1747, _1748, _1749));
    }
    else
    {
        _1010 = draw_models.data[uint(gl_InstanceIndex)];
    }
    float4x4 _1011;
    if (draw_attributes.w > 0.0f)
    {
        int4 _1177 = int4(_1739);
        int _1181 = _1177.x;
        int _1195 = _1177.y;
        int _1221 = _1177.z;
        int _1247 = _1177.w;
        float4x4 _1272 = float4x4((((draw_joints.data[_1181][0] * _1740.x) + (draw_joints.data[_1195][0] * _1740.y)) + (draw_joints.data[_1221][0] * _1740.z)) + (draw_joints.data[_1247][0] * _1740.w), (((draw_joints.data[_1181][1] * _1740.x) + (draw_joints.data[_1195][1] * _1740.y)) + (draw_joints.data[_1221][1] * _1740.z)) + (draw_joints.data[_1247][1] * _1740.w), (((draw_joints.data[_1181][2] * _1740.x) + (draw_joints.data[_1195][2] * _1740.y)) + (draw_joints.data[_1221][2] * _1740.z)) + (draw_joints.data[_1247][2] * _1740.w), (((draw_joints.data[_1181][3] * _1740.x) + (draw_joints.data[_1195][3] * _1740.y)) + (draw_joints.data[_1221][3] * _1740.z)) + (draw_joints.data[_1247][3] * _1740.w));
        _1010 = mul(_1010, _1272);
        _1011 = _1272;
    }
    else
    {
        _1011 = float4x4(float4(1.0f, 0.0f, 0.0f, 0.0f), float4(0.0f, 1.0f, 0.0f, 0.0f), float4(0.0f, 0.0f, 1.0f, 0.0f), float4(0.0f, 0.0f, 0.0f, 1.0f));
    }
    float3 _1638 = mul(_1010, _1149).xyz;
    float3 _1283 = float4(_1010[0].x, _1010[1].x, _1010[2].x, _1783).xyz;
    float3 _1286 = float4(_1010[0].y, _1010[1].y, _1010[2].y, _1783).xyz;
    float3 _1289 = float4(_1010[0].z, _1010[1].z, _1010[2].z, _1783).xyz;
    float3 _1290 = cross(_1286, _1289);
    if (draw_attributes.y > 0.0f)
    {
        float _1299 = dot(_1283, _1290);
        float _1625;
        if (_1299 > 0.0f)
        {
            _1625 = 1.0f;
        }
        else
        {
            if (_1299 < 0.0f)
            {
                _1625 = -1.0f;
            }
            else
            {
                _1625 = 0.0f;
            }
        }
        _1003 = mul(transpose(float3x3(_1290, cross(_1289, _1283), cross(_1283, _1286))), _1004) * _1625;
    }
    else
    {
        _1003 = 0.0f.xxx;
    }
    float3 _1639 = _1003;
    float4 _1646;
    if (draw_probeGrid.w > 0.5f)
    {
        _1646 = float4(mul(_1010, float4(_1745.xyz, 0.0f)).xyz, _1745.w);
    }
    else
    {
        _1646 = float4(0.0f, 0.0f, 0.0f, 1.0f);
    }
    float2 _1012;
    if (draw_attributes.x > 0.0f)
    {
        _1012 = _1737;
    }
    else
    {
        _1012 = 0.0f.xx;
    }
    float2 _1640 = _1012;
    if (draw_attributes.x > 1.5f)
    {
        _1012 = _1742;
    }
    else
    {
        _1012 = _1640;
    }
    float2 _1643 = _1012;
    if (draw_attributes.x > 2.5f)
    {
        _1012 = _1743;
    }
    else
    {
        _1012 = _1640;
    }
    float2 _1644 = _1012;
    if (draw_attributes.x > 3.5f)
    {
        _1012 = _1744;
    }
    else
    {
        _1012 = _1640;
    }
    float2 _1645 = _1012;
    float4 _1013;
    if (draw_options.x > 0.0f)
    {
        _1013 = _1741;
    }
    else
    {
        _1013 = 1.0f.xxxx;
    }
    float4 _1641 = _1013;
    float3 _1642 = _1002;
    float4 _1385 = mul(draw_viewProjection, float4(_1638, 1.0f));
    float4 _1014 = _1385;
    float4 _1647 = _1385;
    float4 _1648;
    if (draw_shadow.z == 3.0f)
    {
        float4x4 _1015;
        if (draw_attributes.w > 0.0f)
        {
            _1015 = mul(draw_previousModel, _1011);
        }
        else
        {
            _1015 = draw_previousModel;
        }
        _1648 = mul(draw_previousViewProjection, float4(mul(_1015, _1149).xyz, 1.0f));
    }
    else
    {
        _1648 = _1014;
    }
    if (draw_outline.x > 0.0f)
    {
        _1001 = draw_attributes.y > 0.0f;
    }
    else
    {
        _1001 = false;
    }
    if (_1001)
    {
        _1001 = _1014.w > 0.0f;
    }
    else
    {
        _1001 = false;
    }
    if (_1001)
    {
        float4 _1438 = mul(draw_viewProjection, float4(_1639, 0.0f));
        float2 _1450 = ((_1438.xy * _1014.w) - (_1014.xy * _1438.w)) / draw_outline.yz;
        float _1451 = length(_1450);
        if (_1451 > 9.9999999600419720025001879548654e-13f)
        {
            float _1016;
            if (draw_outline.w > 0.0f)
            {
                _1016 = min(_1014.w, draw_outline.w);
            }
            else
            {
                _1016 = _1014.w;
            }
            float2 _1481 = _1014.xy + (((((_1450 / _1451.xx) * draw_outline.x) * length(input_normal)) * draw_outline.yz) * _1016);
            float4 _1776 = _1014;
            _1776.x = _1481.x;
            _1776.y = _1481.y;
            _1014 = _1776;
        }
    }
    float4 _1489 = _1014;
    _1489.x = _1489.x + (parameters_travel * _1489.w);
    gl_Position = _1489;
    entryPointParam_vertexShiftVertex_worldPosition = _1638;
    entryPointParam_vertexShiftVertex_worldNormal = _1639;
    entryPointParam_vertexShiftVertex_texcoord = _1640;
    entryPointParam_vertexShiftVertex_vertexColor = _1641;
    entryPointParam_vertexShiftVertex_objectPosition = _1642;
    entryPointParam_vertexShiftVertex_texcoord1 = _1643;
    entryPointParam_vertexShiftVertex_texcoord2 = _1644;
    entryPointParam_vertexShiftVertex_texcoord3 = _1645;
    entryPointParam_vertexShiftVertex_worldTangent = _1646;
    entryPointParam_vertexShiftVertex_currClip = _1647;
    entryPointParam_vertexShiftVertex_prevClip = _1648;
}

SPIRV_Cross_Output main(SPIRV_Cross_Input stage_input)
{
    gl_VertexIndex = int(stage_input.gl_VertexIndex);
    gl_InstanceIndex = int(stage_input.gl_InstanceIndex);
    input_position = stage_input.input_position;
    input_uv = stage_input.input_uv;
    input_normal = stage_input.input_normal;
    input_jointIndices = stage_input.input_jointIndices;
    input_jointWeights = stage_input.input_jointWeights;
    input_color = stage_input.input_color;
    input_uv1 = stage_input.input_uv1;
    input_uv2 = stage_input.input_uv2;
    input_uv3 = stage_input.input_uv3;
    input_tangent = stage_input.input_tangent;
    input_instanceCol0 = stage_input.input_instanceCol0;
    input_instanceCol1 = stage_input.input_instanceCol1;
    input_instanceCol2 = stage_input.input_instanceCol2;
    input_instanceCol3 = stage_input.input_instanceCol3;
    vert_main();
    SPIRV_Cross_Output stage_output;
    stage_output.gl_Position = gl_Position;
    stage_output.entryPointParam_vertexShiftVertex_worldPosition = entryPointParam_vertexShiftVertex_worldPosition;
    stage_output.entryPointParam_vertexShiftVertex_worldNormal = entryPointParam_vertexShiftVertex_worldNormal;
    stage_output.entryPointParam_vertexShiftVertex_texcoord = entryPointParam_vertexShiftVertex_texcoord;
    stage_output.entryPointParam_vertexShiftVertex_vertexColor = entryPointParam_vertexShiftVertex_vertexColor;
    stage_output.entryPointParam_vertexShiftVertex_objectPosition = entryPointParam_vertexShiftVertex_objectPosition;
    stage_output.entryPointParam_vertexShiftVertex_texcoord1 = entryPointParam_vertexShiftVertex_texcoord1;
    stage_output.entryPointParam_vertexShiftVertex_texcoord2 = entryPointParam_vertexShiftVertex_texcoord2;
    stage_output.entryPointParam_vertexShiftVertex_texcoord3 = entryPointParam_vertexShiftVertex_texcoord3;
    stage_output.entryPointParam_vertexShiftVertex_worldTangent = entryPointParam_vertexShiftVertex_worldTangent;
    stage_output.entryPointParam_vertexShiftVertex_currClip = entryPointParam_vertexShiftVertex_currClip;
    stage_output.entryPointParam_vertexShiftVertex_prevClip = entryPointParam_vertexShiftVertex_prevClip;
    return stage_output;
}
