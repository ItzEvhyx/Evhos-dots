#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 itemSize;
    float progress;
    float transitionType;
    vec2 origin;
    vec4 params;
};

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise(p);
        p = rot * p * 2.04 + vec2(11.3, 7.7);
        a *= 0.5;
    }
    return v;
}

float maxCornerDist(vec2 center, vec2 sz) {
    float d1 = length(center);
    float d2 = length(vec2(sz.x - center.x, center.y));
    float d3 = length(vec2(center.x, sz.y - center.y));
    float d4 = length(sz - center);
    return max(max(d1, d2), max(d3, d4));
}

void main() {
    vec2 safeSize = max(itemSize, vec2(1.0));
    vec2 p = qt_TexCoord0 * safeSize;
    float pClamp = clamp(progress, 0.0, 1.0);

    if (pClamp <= 0.0001) {
        fragColor = vec4(0.0);
        return;
    }
    if (pClamp >= 0.9999) {
        fragColor = vec4(1.0) * qt_Opacity;
        return;
    }

    // type 0: Fade
    if (transitionType < 0.5) {
        fragColor = vec4(vec3(pClamp), pClamp) * qt_Opacity;
        return;
    }

    // type 1: Wipe (params.x > 0.5: vertical, center split wipe)
    if (transitionType < 1.5) {
        bool isVertical = params.x > 0.5;
        float d;
        float halfSpan;
        if (isVertical) {
            d = abs(p.y - safeSize.y * 0.5);
            halfSpan = pClamp * safeSize.y * 0.5;
        } else {
            d = abs(p.x - safeSize.x * 0.5);
            halfSpan = pClamp * safeSize.x * 0.5;
        }
        float edge = clamp(halfSpan - d + 0.5, 0.0, 1.0);
        fragColor = vec4(vec3(edge), edge) * qt_Opacity;
        return;
    }

    vec2 center = origin * safeSize;
    float maxR = max(1.0, maxCornerDist(center, safeSize));

    // type 2: Circle (expanding circle from origin)
    if (transitionType < 2.5) {
        float currentR = pClamp * maxR;
        float dist = length(p - center);
        float edge = clamp(currentR - dist + 0.5, 0.0, 1.0);
        fragColor = vec4(vec3(edge), edge) * qt_Opacity;
        return;
    }

    // type 3: Swipe / directional wipe (params.y: swipe direction 0..7)
    if (transitionType < 3.5) {
        int dir = int(floor(params.y + 0.5));
        float dist = 0.0;
        float total = 1.0;

        if (dir == 0) {
            dist = p.x;
            total = safeSize.x;
        } else if (dir == 1) {
            dist = safeSize.x - p.x;
            total = safeSize.x;
        } else if (dir == 2) {
            dist = p.y;
            total = safeSize.y;
        } else if (dir == 3) {
            dist = safeSize.y - p.y;
            total = safeSize.y;
        } else {
            vec2 dirVec;
            vec2 originPt;
            if (dir == 4) {
                originPt = vec2(0.0, 0.0);
                dirVec = normalize(safeSize);
            } else if (dir == 5) {
                originPt = vec2(safeSize.x, 0.0);
                dirVec = normalize(vec2(-safeSize.x, safeSize.y));
            } else if (dir == 6) {
                originPt = vec2(0.0, safeSize.y);
                dirVec = normalize(vec2(safeSize.x, -safeSize.y));
            } else {
                originPt = safeSize;
                dirVec = normalize(-safeSize);
            }
            dist = dot(p - originPt, dirVec);
            total = length(safeSize);
        }

        float currentLimit = pClamp * total;
        float edge = clamp(currentLimit - dist + 0.5, 0.0, 1.0);
        fragColor = vec4(vec3(edge), edge) * qt_Opacity;
        return;
    }

    float seed = params.y * 1.37 + params.x * 0.73;

    // type 4: Organic Ink Bloom
    if (transitionType < 4.5) {
        float r = length(p - center) / maxR;
        float scale = max(8.0, min(safeSize.x, safeSize.y) * 0.135);
        float n = fbm(p / scale + vec2(seed * 5.3, seed * 3.1));
        float detail = vnoise(p / (scale * 0.35) - vec2(seed * 2.1, pClamp * 1.4));
        float field = clamp(r * 0.74 + n * 0.21 + detail * 0.05, 0.0, 1.0);
        float feather = 0.038;
        float thresh = mix(-feather, 1.0 + feather, pClamp);
        float edge = smoothstep(field - feather, field + feather, thresh);
        fragColor = vec4(vec3(edge), edge) * qt_Opacity;
        return;
    }

    // type 5: Diagonal Venetian Louvers
    if (transitionType < 5.5) {
        float ang = (params.x > 0.5) ? 0.46 : -0.46;
        vec2 dvec = vec2(cos(ang), sin(ang));
        float c0 = 0.0;
        float c1 = dot(vec2(safeSize.x, 0.0), dvec);
        float c2 = dot(vec2(0.0, safeSize.y), dvec);
        float c3 = dot(safeSize, dvec);
        float minP = min(min(c0, c1), min(c2, c3));
        float maxP = max(max(c0, c1), max(c2, c3));
        float span = max(1.0, maxP - minP);
        float u = clamp((dot(p, dvec) - minP) / span, 0.0, 0.9999);

        float count = 14.0;
        float idx = floor(u * count);
        float localDist = abs(fract(u * count) - 0.5) * 2.0;

        float stagger = 0.44;
        float delay = (idx / (count - 1.0)) * stagger;
        float lp = clamp((pClamp - delay) / (1.0 - stagger), 0.0, 1.0);
        lp = lp * lp * (3.0 - 2.0 * lp);

        float aa = 2.5 / max(1.0, span / count);
        float thresh = mix(-aa, 1.0 + aa, lp);
        float edge = 1.0 - smoothstep(thresh - aa, thresh + aa, localDist);
        fragColor = vec4(vec3(edge), edge) * qt_Opacity;
        return;
    }

    // type 6: Diamond Mosaic Cascade
    if (transitionType < 6.5) {
        float cols = 15.0;
        float cell = max(8.0, safeSize.x / cols);
        vec2 grid = p / cell;
        vec2 cellCenter = (floor(grid) + 0.5) * cell;
        vec2 local = abs(fract(grid) - 0.5) * 2.0;
        float diamond = (local.x + local.y) * 0.5;

        float dWave = clamp(length(cellCenter - center) / maxR, 0.0, 1.0);
        float stagger = 0.54;
        float lp = clamp((pClamp - dWave * stagger) / (1.0 - stagger), 0.0, 1.0);
        lp = lp * lp * (3.0 - 2.0 * lp);

        float aa = 2.2 / cell;
        float thresh = mix(-aa, 1.0 + aa, lp);
        float edge = 1.0 - smoothstep(thresh - aa, thresh + aa, diamond);
        fragColor = vec4(vec3(edge), edge) * qt_Opacity;
        return;
    }

    // type 7: Rotating Shutter Iris
    if (transitionType < 7.5) {
        vec2 rel = p - center;
        float rotDir = (params.x > 0.5) ? 1.0 : -1.0;
        float theta = rotDir * (1.0 - pClamp) * 0.85;
        float cs = cos(theta);
        float sn = sin(theta);
        vec2 rpos = vec2(rel.x * cs - rel.y * sn, rel.x * sn + rel.y * cs);

        float sides = 8.0;
        float lenR = length(rpos);
        float a = (lenR > 0.0001) ? atan(rpos.y, rpos.x) : 0.0;
        float sector = 6.2831853 / sides;
        float dPoly = cos(floor(0.5 + a / sector) * sector - a) * lenR;

        float aa = 2.0;
        float curR = mix(-aa, maxR + aa, pClamp);
        float edge = 1.0 - smoothstep(curR - aa, curR + aa, dPoly);
        fragColor = vec4(vec3(edge), edge) * qt_Opacity;
        return;
    }

    // type 8: Kinetic Ribbon Weave
    float bands = 16.0;
    float row = floor(clamp(qt_TexCoord0.y, 0.0, 0.9999) * bands);
    float fromRight = mod(row, 2.0);
    float h = fract(sin(row * 127.1 + seed * 311.7) * 43758.5453);
    float originBias = abs((row + 0.5) / bands - origin.y);
    float delay = clamp(originBias * 0.30 + h * 0.18, 0.0, 0.44);

    float lp = clamp((pClamp - delay) / (1.0 - 0.44), 0.0, 1.0);
    lp = 1.0 - pow(1.0 - lp, 3.0);

    float localY = fract(qt_TexCoord0.y * bands) - 0.5;
    float slant = localY * 0.020 * (fromRight > 0.5 ? -1.0 : 1.0);
    float dist = (fromRight > 0.5 ? (1.0 - qt_TexCoord0.x) : qt_TexCoord0.x) + slant;

    float aa = 0.004;
    float thresh = mix(-0.016, 1.016, lp);
    float edge = 1.0 - smoothstep(thresh - aa, thresh + aa, dist);
    fragColor = vec4(vec3(edge), edge) * qt_Opacity;
}
