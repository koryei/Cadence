/// The liquid in Metal's own language. Keep it in step with site/liquid.js, which
/// explains each part.
enum LiquidMetalShader {
    static let source = """
        #include <metal_stdlib>
        using namespace metal;

        struct Inputs { float2 size; float time; float padding; float4 calm[3]; };

        vertex float4 corners(uint id [[vertex_id]]) {
            // One triangle that covers the whole view.
            return float4(id == 1 ? 3.0 : -1.0, id == 2 ? 3.0 : -1.0, 0.0, 1.0);
        }

        constant float3 ink = float3(7, 8, 15) / 255;
        constant float3 blue = float3(31, 75, 255) / 255;
        constant float3 cream = float3(255, 240, 220) / 255;
        constant float3 orange = float3(255, 143, 43) / 255;
        constant float3 red = float3(232, 56, 44) / 255;

        static float wave(float2 p, float t) {
            return sin(p.x * 1.7 + sin(p.y * 1.3 + t * 0.31) * 1.4 + t * 0.23)
                + sin(p.y * 1.9 - p.x * 0.8 + sin(p.x * 1.1 - t * 0.27) * 1.2) * 0.8;
        }

        static float3 metal_color(float t) {
            float3 c = mix(ink, blue, smoothstep(0.30, 0.43, t));
            c = mix(c, cream, smoothstep(0.44, 0.50, t));
            c = mix(c, orange, smoothstep(0.52, 0.62, t));
            c = mix(c, red, smoothstep(0.62, 0.76, t));
            return mix(c, ink, smoothstep(0.76, 0.97, t));
        }

        fragment float4 liquid(float4 position [[position]], constant Inputs &in [[buffer(0)]]) {
            float2 at = position.xy;
            float unit = max(in.size.y * 0.62, in.size.x * 0.5);
            float2 p = at / unit;
            float2 q = p + 0.42 * float2(
                wave(p * 0.8 + 3.1, in.time), wave(p.yx * 0.7 + 7.7, in.time * 0.8));
            float folds = p.y * 0.55 + 0.34 * wave(q * 0.72, in.time * 0.6);
            float t = fract(folds * 0.92 + in.time * 0.012);

            float focus = 0.5 + 0.5 * sin(q.x * 1.3 + q.y * 0.9 + 1.0);
            float3 c = metal_color(t);
            float3 soft = (metal_color(t - 0.05) + metal_color(t + 0.05)
                + metal_color(t - 0.1) + metal_color(t + 0.1)) * 0.25;
            c = mix(c, soft, focus * 0.8);

            float light = 0.55 + 0.45 * smoothstep(-1.15, 0.1, sin(q.x * 0.9 - q.y * 0.6 + 2.2));
            float reach = min(in.size.y * 0.17, in.size.x * 0.12);
            float close = 0.0;
            for (int i = 0; i < 3; i++) {
                float2 outside = max(max(in.calm[i].xy - at, at - in.calm[i].zw), 0.0);
                close += exp(-length(outside) / reach * 2.5);
            }
            float gap = -log(max(close, 1e-6)) / 2.5;
            light *= smoothstep(0.0, 1.0, gap + 0.1 * (sin(at.y / unit * 7.0 + in.time * 0.4) - 1.0));
            c = mix(ink, c, light);

            float grain = fract(sin(dot(at, float2(12.9898, 78.233))) * 43758.5453) - 0.5;
            return float4(c + grain / 160.0, 1.0);
        }
        """
}
