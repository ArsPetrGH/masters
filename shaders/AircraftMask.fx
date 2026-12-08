#include "ReShade.fxh"

uniform float DepthDifference <
    ui_type = "slider";
    ui_label = "Depth Difference";
    ui_min = 0.0001;
    ui_max = 0.1;
    ui_step = 0.0001;
> = 0.005;

uniform int SampleRadius <
    ui_type = "slider";
    ui_label = "Sample Radius";
    ui_min = 1;
    ui_max = 10;
    ui_step = 1;
> = 2;

float4 PS_AircraftMask(float4 position : SV_Position, float2 texcoord : TEXCOORD) : SV_Target
{
    float centerDepth = ReShade::GetLinearizedDepth(texcoord);
    float2 pixelSize = 1.0 / float2(BUFFER_WIDTH, BUFFER_HEIGHT);
    float difference = 0.0;

    for (int x = -SampleRadius; x <= SampleRadius; x++)
    {
        for (int y = -SampleRadius; y <= SampleRadius; y++)
        {
            if (x == 0 && y == 0)
                continue;

            float2 sampleUV = texcoord + float2(x, y) * pixelSize;
            float sampleDepth = ReShade::GetLinearizedDepth(sampleUV);
            difference += abs(centerDepth - sampleDepth);
        }
    }

    difference /= ((SampleRadius * 2 + 1) * (SampleRadius * 2 + 1) - 1);

    if (difference > DepthDifference)
        return float4(1.0, 1.0, 1.0, 1.0);

    return float4(0.0, 0.0, 0.0, 1.0);
}

technique AircraftMask
{
    pass
    {
        VertexShader = PostProcessVS;
        PixelShader = PS_AircraftMask;
    }
}
