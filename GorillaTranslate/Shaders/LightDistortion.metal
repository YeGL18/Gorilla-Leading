#include <metal_stdlib>
#include <SwiftUI/SwiftUI.h>
using namespace metal;

/// 液態玻璃光學扭曲 Shader
/// 純視覺效果，唔影響佈局位置
///
/// progress: 0.0 = 無效果, 1.0 = 最大扭曲
/// focalPoint: 扭曲中心點（歸一化座標 0-1）
/// radius: 扭曲影響範圍（歸一化）
[[ stitchable ]]
half4 lightDistortion(float2 position, SwiftUI::Layer layer, float progress, float2 focalPoint, float radius) {
    // 用 position 作為基礎計算（position 係像素座標）
    // 假設螢幕大約 400x900 points，用固定值做歸一化
    float2 uv = position / float2(400, 900);

    // 到焦點嘅距離
    float2 toFocal = uv - focalPoint;
    toFocal.x *= 400.0 / 900.0;  // 修正縱橫比
    float dist = length(toFocal);

    // 影響範圍：越近焦點效果越強
    float influence = smoothstep(radius, 0.0, dist);

    // 光學扭曲強度（最大 20 像素偏移）
    float strength = progress * 20.0 * influence;

    // 扭曲方向：向焦點方向折射（液態玻璃效果）
    float2 dir = normalize(toFocal + 0.0001);
    float2 offset = -dir * strength;

    // 加入微妙嘅波動（液態感）
    float wave = sin(uv.y * 40.0 + progress * 5.0) * cos(uv.x * 35.0 + progress * 4.0);
    offset += float2(wave * 2.0, wave * 1.5) * progress * influence;

    // 採樣扭曲後嘅像素
    float2 distortedPos = position + offset;
    distortedPos = clamp(distortedPos, float2(0), float2(400, 900));

    return layer.sample(distortedPos);
}

static float2 launchWaveOrigin(float2 size) {
    return size * float2(0.5f, 0.95f);
}

// Overlay a refracted copy only along the crest, leaving the live UI visible elsewhere.
[[ stitchable ]]
half4 particleLaunchRefraction(float2 position, SwiftUI::Layer layer, float4 bounds,
                               float progress, float dark, float hasSnapshot) {
    if (progress <= 0.0f || progress >= 1.0f) {
        return half4(0.0h);
    }

    float2 size = bounds.zw;
    float2 point = position - bounds.xy;
    float2 origin = launchWaveOrigin(size);
    float2 fromCenter = point - origin;
    float distance = length(fromCenter);
    // Spread farther sideways on a wide screen without rushing up to the top.
    float horizontalScale = pow(min(1.0f, size.y / size.x), 1.55f);
    float2 waveScale = float2(horizontalScale, 1.0f);
    float width = clamp(min(size.x, size.y) * 0.225f, 78.0f, 138.0f);
    float reach = length(origin * waveScale) + width * 0.48f;
    // Ease in briefly before joining the long deceleration toward the top.
    float remaining = 1.0f - progress;
    float launchEase = 1.0f - 0.94f * pow(remaining, 4.6f);
    float travel = (1.0f - pow(remaining, 2.85f)) * launchEase;
    float radius = mix(14.0f, reach, travel);
    float band = (length(fromCenter * waveScale) - radius) / width;
    constexpr float gradientExpansion = 1.28f;
    constexpr float refractionExpansion = 1.30f;
    float gradientBand = band / gradientExpansion;
    if (abs(gradientBand) > 2.2f) {
        return half4(0.0h);
    }

    float life = smoothstep(0.0f, 0.06f, progress) * (1.0f - smoothstep(0.75f, 1.0f, progress));
    float2 radial = fromCenter / max(distance, 1.0f);
    float sideDistance = max(0.0f, min(point.x, size.x - point.x));
    float sideBand = (band + 0.28f) * 1.35f;
    float sideTrail = exp(-sideBand * sideBand);
    float sideGlow = life * sideTrail * (0.55f * exp(-sideDistance / 6.0f)
                    + 0.32f * exp(-sideDistance / 20.0f));
    float topGlow = life * exp(-max(point.y, 0.0f) / 11.0f) * exp(-1.8f * band * band) * 0.18f;
    float boundaryGlow = clamp(sideGlow + topGlow, 0.0f, 1.0f);

    float4 rings = (gradientBand - float4(-0.88f, -0.40f, 0.03f, 0.48f)) * float4(1.35f, 1.65f, 2.0f, 2.65f);
    rings = exp(-rings * rings) * float4(0.26f, 0.42f, 0.64f, 0.34f);
    float ringSum = dot(rings, float4(1.0f));
    float3 tint = (rings.x * float3(0.26f, 0.65f, 0.84f)
                + rings.y * float3(0.33f, 0.87f, 0.74f)
                + rings.z * float3(0.65f, 0.97f, 0.70f)
                + rings.w * float3(0.86f, 0.98f, 0.62f)) / max(ringSum, 0.001f);
    float light = life * min(1.0f, ringSum);
    float3 glow = float3(0.96f, 1.0f, 0.98f);
    if (hasSnapshot < 0.5f) {
        float alpha = max(light * (dark > 0.5f ? 0.35f : 0.27f), boundaryGlow * 0.86f);
        return half4(half3(mix(tint, glow, boundaryGlow) * alpha), half(alpha));
    }

    // Compress the wake and stretch the leading edge. At the sides, bend the
    // samples inward so the white light accumulates along the screen boundary.
    float sideSign = point.x < size.x * 0.5f ? 1.0f : -1.0f;
    float refractionBand = band / refractionExpansion;
    float lens = refractionBand * exp(-1.7f * refractionBand * refractionBand) * 44.0f;
    float2 shift = life * (radial * lens + float2(sideSign * 10.5f * sideTrail * exp(-sideDistance / 23.0f), 0.0f));
    float2 minSample = bounds.xy + 0.5f;
    float2 maxSample = bounds.xy + size - 0.5f;
    half4 red = layer.sample(clamp(position + shift * 1.08f, minSample, maxSample));
    half4 green = layer.sample(clamp(position + shift, minSample, maxSample));
    half4 blue = layer.sample(clamp(position + shift * 0.92f, minSample, maxSample));
    float3 rgb = float3(red.r, green.g, blue.b);
    if (dark > 0.5f) {
        rgb += (1.0f - rgb) * tint * (0.40f * light);
    } else {
        rgb = mix(rgb, tint * float3(0.58f, 0.95f, 0.74f), 0.36f * light);
    }
    rgb = mix(rgb, glow, boundaryGlow * (dark > 0.5f ? 0.96f : 0.80f));
    float coverage = life * (1.0f - smoothstep(1.0f, 2.15f * gradientExpansion, abs(band)));
    return half4(half3(clamp(rgb, 0.0f, 1.0f) * coverage), half(coverage));
}
