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

layout(binding = 1) uniform sampler2D oldTex;
layout(binding = 2) uniform sampler2D newTex;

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

float sq(float x) {
    return x * x;
}

float maxCornerDistAspect(vec2 o, float aspect) {
    vec2 c0 = (vec2(0.0, 0.0) - o) * vec2(aspect, 1.0);
    vec2 c1 = (vec2(1.0, 0.0) - o) * vec2(aspect, 1.0);
    vec2 c2 = (vec2(0.0, 1.0) - o) * vec2(aspect, 1.0);
    vec2 c3 = (vec2(1.0, 1.0) - o) * vec2(aspect, 1.0);
    return max(max(length(c0), length(c1)), max(length(c2), length(c3)));
}

float maxCornerDist(vec2 center, vec2 sz) {
    float d1 = length(center);
    float d2 = length(vec2(sz.x - center.x, center.y));
    float d3 = length(vec2(center.x, sz.y - center.y));
    float d4 = length(sz - center);
    return max(max(d1, d2), max(d3, d4));
}

vec2 sampleParallaxUv(vec2 uv, vec2 shift, float zoom) {
    return clamp((uv - 0.5) / zoom + 0.5 + shift, 0.001, 0.999);
}

vec2 rotateAspectUv(vec2 uv, float angle, float zoom, vec2 sz) {
    float aspect = sz.x / max(1.0, sz.y);
    vec2 c = uv - 0.5;
    c.x *= aspect;
    float cs = cos(angle);
    float sn = sin(angle);
    vec2 r = vec2(c.x * cs - c.y * sn, c.x * sn + c.y * cs) / zoom;
    r.x /= aspect;
    return clamp(r + 0.5, 0.001, 0.999);
}

vec4 sampleSoftBlurOld(vec2 uv, float radius, vec2 sz) {
    if (radius <= 0.0002) return texture(oldTex, uv);
    float aspect = sz.x / max(1.0, sz.y);
    vec2 rx = vec2(radius / aspect, radius);
    vec4 sum = texture(oldTex, uv) * 0.24;
    sum += texture(oldTex, clamp(uv + vec2( rx.x,  0.0), 0.001, 0.999)) * 0.11;
    sum += texture(oldTex, clamp(uv + vec2(-rx.x,  0.0), 0.001, 0.999)) * 0.11;
    sum += texture(oldTex, clamp(uv + vec2( 0.0,  rx.y), 0.001, 0.999)) * 0.11;
    sum += texture(oldTex, clamp(uv + vec2( 0.0, -rx.y), 0.001, 0.999)) * 0.11;
    sum += texture(oldTex, clamp(uv + vec2( rx.x,  rx.y) * 0.72, 0.001, 0.999)) * 0.08;
    sum += texture(oldTex, clamp(uv + vec2(-rx.x,  rx.y) * 0.72, 0.001, 0.999)) * 0.08;
    sum += texture(oldTex, clamp(uv + vec2( rx.x, -rx.y) * 0.72, 0.001, 0.999)) * 0.08;
    sum += texture(oldTex, clamp(uv + vec2(-rx.x, -rx.y) * 0.72, 0.001, 0.999)) * 0.08;
    return sum;
}

float revealAt(vec2 uv, vec2 p) {
    if (progress <= 0.0001) return 0.0;
    float pClamp = clamp(progress, 0.0, 1.0);
    if (pClamp >= 0.9999) return 1.0;

    vec2 safeSize = max(itemSize, vec2(1.0));

    // type 0: Fade
    if (transitionType < 0.5) {
        return pClamp;
    }

    // type 1: Wipe
    if (transitionType < 1.5) {
        float d;
        float halfSpan;
        if (params.x > 0.5) {
            d = abs(p.y - safeSize.y * 0.5);
            halfSpan = pClamp * safeSize.y * 0.5;
        } else {
            d = abs(p.x - safeSize.x * 0.5);
            halfSpan = pClamp * safeSize.x * 0.5;
        }
        return clamp(halfSpan - d + 0.5, 0.0, 1.0);
    }

    vec2 center = origin * safeSize;
    float maxR = max(1.0, maxCornerDist(center, safeSize));

    // type 2: Circle
    if (transitionType < 2.5) {
        return clamp(pClamp * maxR - length(p - center) + 0.5, 0.0, 1.0);
    }

    // type 3: Swipe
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

        return clamp(pClamp * total - dist + 0.5, 0.0, 1.0);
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
        return smoothstep(field - feather, field + feather, thresh);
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
        return 1.0 - smoothstep(thresh - aa, thresh + aa, localDist);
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
        return 1.0 - smoothstep(thresh - aa, thresh + aa, diamond);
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
        return 1.0 - smoothstep(curR - aa, curR + aa, dPoly);
    }

    // type 8: Kinetic Ribbon Weave
    float bands = 16.0;
    float row = floor(clamp(uv.y, 0.0, 0.9999) * bands);
    float fromRight = mod(row, 2.0);
    float h = fract(sin(row * 127.1 + seed * 311.7) * 43758.5453);
    float originBias = abs((row + 0.5) / bands - origin.y);
    float delay = clamp(originBias * 0.30 + h * 0.18, 0.0, 0.44);

    float lp = clamp((pClamp - delay) / (1.0 - 0.44), 0.0, 1.0);
    lp = 1.0 - pow(1.0 - lp, 3.0);

    float localY = fract(uv.y * bands) - 0.5;
    float slant = localY * 0.020 * (fromRight > 0.5 ? -1.0 : 1.0);
    float dist = (fromRight > 0.5 ? (1.0 - uv.x) : uv.x) + slant;

    float aa = 0.004;
    float thresh = mix(-0.016, 1.016, lp);
    return 1.0 - smoothstep(thresh - aa, thresh + aa, dist);
}

void main() {
    if (progress <= 0.0001) {
        fragColor = texture(oldTex, qt_TexCoord0) * qt_Opacity;
        return;
    }
    float pClamp = clamp(progress, 0.0, 1.0);
    if (pClamp >= 0.9999) {
        fragColor = texture(newTex, qt_TexCoord0) * qt_Opacity;
        return;
    }

    vec2 safeSize = max(itemSize, vec2(1.0));
    vec2 uv = qt_TexCoord0;
    vec2 pos = uv * safeSize;

    // --- Types 0..8: Standard + Extra Mask Transitions ---
    if (transitionType < 8.5) {
        float m = revealAt(uv, pos);
        vec2 newUv = uv;
        if (transitionType > 6.5 && transitionType < 7.5) {
            float zoom = 1.0 + (1.0 - pClamp) * 0.055;
            newUv = (uv - 0.5) / zoom + 0.5;
        }
        vec4 oldC = texture(oldTex, uv);
        vec4 newC = texture(newTex, newUv);
        fragColor = mix(oldC, newC, m) * qt_Opacity;
        return;
    }

    // --- Types 9..13: Slow Relaxing Parallax Transitions ---
    float dirSign = (params.x > 0.5) ? -1.0 : 1.0;
    float seed = params.y * 1.37 + params.x * 0.73;
    vec2 center = origin * safeSize;
    float maxR = max(1.0, maxCornerDist(center, safeSize));

    // type 9: Twin Sliding Shoji (center-out parting doors + depth parallax)
    if (transitionType < 9.5) {
        bool isVerticalSplit = (params.x > 0.5);
        float aa = 0.006;
        float open = mix(-aa, 0.5 + aa, pClamp);
        float shiftMag = max(0.0, open);
        float coord = isVerticalSplit ? uv.y : uv.x;
        float d = abs(coord - 0.5);
        float side = (coord >= 0.5) ? 1.0 : -1.0;

        vec2 doorUv = uv;
        if (isVerticalSplit) {
            doorUv.y = clamp(uv.y - side * shiftMag, 0.001, 0.999);
        } else {
            doorUv.x = clamp(uv.x - side * shiftMag, 0.001, 0.999);
        }
        doorUv = sampleParallaxUv(doorUv, vec2(0.0), 1.0 + 0.03 * pClamp);
        vec4 oldC = texture(oldTex, doorUv);

        float newZoom = 1.0 + 0.11 * (1.0 - pClamp);
        vec2 newShift = isVerticalSplit
            ? vec2(0.014 * (1.0 - pClamp), 0.0)
            : vec2(0.0, -0.018 * (1.0 - pClamp));
        vec4 newC = texture(newTex, sampleParallaxUv(uv, newShift, newZoom));

        float shadowSpan = 0.085 * (1.0 - pClamp * 0.55);
        float sDist = clamp((open - d) / max(0.002, shadowSpan), 0.0, 1.0);
        float shadow = mix(0.56, 1.0, smoothstep(0.0, 1.0, sDist));
        newC.rgb *= shadow;

        float rim = exp(-pow((d - open) / 0.007, 2.0)) * (1.0 - pClamp) * 0.18;
        oldC.rgb += vec3(rim);

        float doorMask = smoothstep(open - aa, open + aa, d);
        fragColor = mix(newC, oldC, doorMask) * qt_Opacity;
        return;
    }

    // type 10: Atmospheric Mist Rise (vertical cloud buoyancy)
    if (transitionType < 10.5) {
        float oldZoom = 1.0 + 0.060 * pClamp;
        float newZoom = 1.0 + 0.100 * (1.0 - pClamp);
        vec2 oldShift = vec2(0.0, dirSign * 0.020 * pClamp);
        vec2 newShift = vec2(0.0, -dirSign * 0.042 * (1.0 - pClamp));

        float axis = (dirSign > 0.0) ? (1.0 - uv.y) : uv.y;
        float fog = fbm(vec2(uv.x * 3.2 + seed * 1.7, uv.y * 2.1 - pClamp * 0.65));
        float field = clamp(axis * 0.76 + fog * 0.24, 0.0, 1.0);
        float feather = 0.21;
        float thresh = mix(-feather, 1.0 + feather, pClamp);
        float m = smoothstep(field - feather, field + feather, thresh);

        vec4 oldC = texture(oldTex, sampleParallaxUv(uv, oldShift, oldZoom));
        vec4 newC = texture(newTex, sampleParallaxUv(uv, newShift, newZoom));
        fragColor = mix(oldC, newC, m) * qt_Opacity;
        return;
    }

    // type 11: Cinematic Depth Breath (Z-axis rack focus + radial halo)
    if (transitionType < 11.5) {
        vec2 fromCenter = origin - vec2(0.5);
        float oldZoom = 1.0 + 0.095 * pClamp;
        float newZoom = 1.0 + 0.140 * (1.0 - pClamp);
        vec2 oldShift = -fromCenter * 0.028 * pClamp;
        vec2 newShift = fromCenter * 0.034 * (1.0 - pClamp);

        float r = clamp(length(pos - center) / maxR, 0.0, 1.0);
        float feather = 0.30;
        float thresh = mix(-feather, 1.0 + feather, pClamp);
        float m = smoothstep(r - feather, r + feather, thresh);

        vec2 oldUv = sampleParallaxUv(uv, oldShift, oldZoom);
        vec2 newUv = sampleParallaxUv(uv, newShift, newZoom);
        vec4 oldC = sampleSoftBlurOld(oldUv, 0.0085 * pClamp, safeSize);
        vec4 newC = texture(newTex, newUv);
        fragColor = mix(oldC, newC, m) * qt_Opacity;
        return;
    }

    // type 12: Pond Water Ripple (concentric liquid refraction wave)
    if (transitionType < 12.5) {
        float dist = length(pos - center);
        float waveR = mix(-0.16, 1.16, pClamp) * maxR;
        float normScale = max(1.0, min(safeSize.x, safeSize.y));
        float delta = (dist - waveR) / normScale;

        float env = exp(-delta * delta * 36.0) * sin(pClamp * 3.1415926);
        float ripple = sin(delta * 34.0) * env;
        vec2 radDir = (dist > 0.001) ? ((pos - center) / dist) : vec2(0.0);
        vec2 refractShift = radDir * ripple * 0.024;

        float oldZoom = 1.0 + 0.045 * pClamp;
        float newZoom = 1.0 + 0.095 * (1.0 - pClamp);
        vec2 oldUv = sampleParallaxUv(uv, refractShift * 1.15, oldZoom);
        vec2 newUv = sampleParallaxUv(uv, refractShift * 0.65, newZoom);

        float feather = 0.105 * maxR;
        float m = smoothstep(waveR + feather, waveR - feather, dist);

        vec4 oldC = texture(oldTex, oldUv);
        vec4 newC = texture(newTex, newUv);
        vec4 col = mix(oldC, newC, m);
        float sheen = max(0.0, cos(delta * 34.0)) * env * 0.13;
        col.rgb += vec3(sheen * 0.92, sheen * 0.97, sheen);
        fragColor = col * qt_Opacity;
        return;
    }

    // type 13: Orbital Horizon Swing (rotational pendulum + corner sweeping arc)
    if (transitionType < 13.5) {
        float oldAngle = -dirSign * 0.075 * pClamp;
        float newAngle =  dirSign * 0.090 * (1.0 - pClamp);
        float oldZoom = 1.0 + abs(oldAngle) * 2.05;
        float newZoom = 1.0 + abs(newAngle) * 2.05;

        vec2 oldUv = rotateAspectUv(uv, oldAngle, oldZoom, safeSize);
        vec2 newUv = rotateAspectUv(uv, newAngle, newZoom, safeSize);

        vec2 pivot = (dirSign > 0.0) ? vec2(-0.14, 1.14) : vec2(1.14, 1.14);
        vec2 pv = uv - pivot;
        float ang = atan(pv.y, pv.x);
        float a0 = atan(0.0 - pivot.y, 0.0 - pivot.x);
        float a1 = atan(0.0 - pivot.y, 1.0 - pivot.x);
        float a2 = atan(1.0 - pivot.y, 0.0 - pivot.x);
        float a3 = atan(1.0 - pivot.y, 1.0 - pivot.x);
        float minA = min(min(a0, a1), min(a2, a3));
        float maxA = max(max(a0, a1), max(a2, a3));
        float uArc = clamp((ang - minA) / max(0.001, maxA - minA), 0.0, 1.0);
        if (dirSign < 0.0) uArc = 1.0 - uArc;

        float feather = 0.16;
        float thresh = mix(-feather, 1.0 + feather, pClamp);
        float m = smoothstep(uArc - feather, uArc + feather, thresh);

        vec4 oldC = texture(oldTex, oldUv);
        vec4 newC = texture(newTex, newUv);
        fragColor = mix(oldC, newC, m) * qt_Opacity;
        return;
    }

    // --- Types 14..18: 5 Additional Distinct Parallax Transitions ---
    float aspect = safeSize.x / max(1.0, safeSize.y);
    float arch = sin(pClamp * 3.1415926);

    // type 14: Silk Curtain Peel (curved 3D drape fold + cast shadow + counter-glide)
    if (transitionType < 14.5) {
        float u = (dirSign > 0.0) ? (1.0 - uv.x) : uv.x;
        float belly = (sin(uv.y * 3.1415926) * 0.145 + (uv.y - 0.5) * 0.06) * arch;
        float front = mix(-0.17, 1.17, pClamp);
        float d = (u - belly) - front;

        float curlProx = exp(-sq(max(d, 0.0) / 0.135)) * arch;
        float oldShiftX = dirSign * (0.040 * pClamp + 0.068 * curlProx);
        float oldZoom = 1.0 + 0.045 * pClamp + 0.055 * curlProx;
        vec2 oldUv = sampleParallaxUv(uv, vec2(oldShiftX, 0.0), oldZoom);
        vec4 oldC = texture(oldTex, oldUv);

        float foldGlow = exp(-sq((d - 0.020) / 0.020)) * arch * 0.24;
        float foldShade = exp(-sq((d - 0.072) / 0.052)) * arch * 0.13;
        oldC.rgb = oldC.rgb * (1.0 - foldShade) + vec3(foldGlow * 0.96, foldGlow * 0.98, foldGlow);

        float newZoom = 1.0 + 0.125 * (1.0 - pClamp);
        vec2 newShift = vec2(-dirSign * 0.048 * (1.0 - pClamp), 0.0);
        vec4 newC = texture(newTex, sampleParallaxUv(uv, newShift, newZoom));

        float shadowDist = max(0.0, -d);
        float shadow = exp(-pow(max(0.0001, shadowDist / 0.125), 1.55)) * arch * 0.44;
        newC.rgb *= (1.0 - shadow);

        float m = smoothstep(0.011, -0.011, d);
        fragColor = mix(oldC, newC, m) * qt_Opacity;
        return;
    }

    // type 15: Fluted Glass Prisms (7 staggered refractive depth columns)
    if (transitionType < 15.5) {
        float cols = 7.0;
        float xDir = (dirSign > 0.0) ? uv.x : (1.0 - uv.x);
        float colIdx = floor(clamp(xDir, 0.0, 0.9999) * cols);
        float localX = fract(xDir * cols);

        float stagger = 0.42;
        float delay = (colIdx / (cols - 1.0)) * stagger;
        float lp = clamp((pClamp - delay) / (1.0 - stagger), 0.0, 1.0);
        lp = lp * lp * (3.0 - 2.0 * lp);
        float bell = sin(lp * 3.1415926);

        float alt = (mod(colIdx, 2.0) > 0.5) ? 1.0 : -1.0;
        float flutePos = (localX - 0.5) * 2.0;
        float refractX = sin(flutePos * 3.1415926) * 0.024 * bell;

        vec2 oldShift = vec2(refractX * 1.15, alt * 0.052 * lp);
        float oldZoom = 1.0 + 0.055 * lp + 0.045 * bell;
        vec2 oldUv = sampleParallaxUv(uv, oldShift, oldZoom);
        float chroma = 0.0055 * bell;
        vec4 oldC = vec4(
            texture(oldTex, clamp(oldUv + vec2(chroma, 0.0), 0.001, 0.999)).r,
            texture(oldTex, oldUv).g,
            texture(oldTex, clamp(oldUv - vec2(chroma, 0.0), 0.001, 0.999)).b,
            1.0
        );

        vec2 newShift = vec2(-refractX * 0.72, -alt * 0.064 * (1.0 - lp));
        float newZoom = 1.0 + 0.130 * (1.0 - lp);
        vec2 newUv = sampleParallaxUv(uv, newShift, newZoom);
        vec4 newC = vec4(
            texture(newTex, clamp(newUv + vec2(chroma * 0.65, 0.0), 0.001, 0.999)).r,
            texture(newTex, newUv).g,
            texture(newTex, clamp(newUv - vec2(chroma * 0.65, 0.0), 0.001, 0.999)).b,
            1.0
        );

        float m = smoothstep(0.0, 1.0, clamp(lp * 1.38 - localX * 0.38, 0.0, 1.0));
        vec4 col = mix(oldC, newC, m);

        float seam = (exp(-sq(localX / 0.050)) + exp(-sq((1.0 - localX) / 0.050))) * bell * 0.24;
        float rib = pow(max(0.0001, 1.0 - abs(flutePos + 0.28)), 3.0) * bell * 0.09;
        col.rgb += vec3((seam + rib) * 0.94, (seam + rib) * 0.98, seam + rib);
        fragColor = col * qt_Opacity;
        return;
    }

    // type 16: Horizon Diorama Glide (foreground-vs-sky differential speed parallax)
    if (transitionType < 16.5) {
        float depthSpeed = mix(0.36, 1.38, smoothstep(0.0, 1.0, uv.y));
        float u = (dirSign > 0.0) ? uv.x : (1.0 - uv.x);

        float sCurve = sin(uv.y * 3.1415926 - 0.55) * 0.075 + (1.0 - uv.y) * 0.13;
        float field = clamp(u * 0.80 + sCurve, 0.0, 1.0);
        float feather = 0.20;
        float thresh = mix(-feather, 1.0 + feather, pClamp);
        float m = smoothstep(field - feather, field + feather, thresh);

        vec2 oldShift = vec2(-dirSign * 0.088 * depthSpeed * pClamp, 0.010 * pClamp);
        float oldZoom = 1.0 + (0.065 + 0.035 * depthSpeed) * pClamp;

        vec2 newShift = vec2(dirSign * 0.096 * depthSpeed * (1.0 - pClamp), -0.012 * (1.0 - pClamp));
        float newZoom = 1.0 + (0.115 + 0.040 * depthSpeed) * (1.0 - pClamp);

        vec4 oldC = texture(oldTex, sampleParallaxUv(uv, oldShift, oldZoom));
        vec4 newC = texture(newTex, sampleParallaxUv(uv, newShift, newZoom));
        vec4 col = mix(oldC, newC, m);

        float haze = exp(-sq((field - thresh) / 0.11)) * arch * 0.13;
        col.rgb += vec3(haze * 0.94, haze * 0.97, haze);
        fragColor = col * qt_Opacity;
        return;
    }

    // type 17: Spiral Vortex Drift (2-arm logarithmic spiral + counter-swirl parallax)
    if (transitionType < 17.5) {
        vec2 dVec = (uv - origin) * vec2(aspect, 1.0);
        float maxRA = max(0.001, maxCornerDistAspect(origin, aspect));
        float rn = clamp(length(dVec) / maxRA, 0.0, 1.0);
        float ang = (rn > 0.0005) ? atan(dVec.y, dVec.x) : 0.0;

        float spiralArms = 0.5 + 0.5 * sin(2.0 * ang * dirSign - rn * 7.2 + pClamp * 3.4);
        float field = clamp(rn * 0.77 + spiralArms * 0.23 * smoothstep(0.0, 0.24, rn), 0.0, 1.0);
        float feather = 0.19;
        float thresh = mix(-feather, 1.0 + feather, pClamp);
        float m = smoothstep(field - feather, field + feather, thresh);

        float radialWt = 1.0 - rn * 0.45;
        float oldAngle = dirSign * (0.060 * pClamp + 0.095 * arch * radialWt);
        float oldZoom = 1.0 + abs(oldAngle) * 1.85 + 0.065 * pClamp;

        float newAngle = -dirSign * (0.080 * (1.0 - pClamp) + 0.090 * arch * radialWt);
        float newZoom = 1.0 + abs(newAngle) * 1.85 + 0.135 * (1.0 - pClamp);

        vec4 oldC = texture(oldTex, rotateAspectUv(uv, oldAngle, oldZoom, safeSize));
        vec4 newC = texture(newTex, rotateAspectUv(uv, newAngle, newZoom, safeSize));
        vec4 col = mix(oldC, newC, m);

        float ribbon = exp(-sq((field - thresh) / 0.082)) * arch * 0.12;
        col.rgb += vec3(ribbon * 0.90, ribbon * 0.96, ribbon);
        fragColor = col * qt_Opacity;
        return;
    }

    // type 18: Floating Depth Deck (2.5D rounded spatial card pullback + slide)
    float lift = smoothstep(0.0, 0.85, pClamp);
    float s = mix(1.0, 0.78, lift);
    float slide = pow(pClamp, 1.32);
    vec2 cardCenter = vec2(0.5 - dirSign * 0.98 * slide, 0.5 - 0.055 * arch);

    float cornerR = 0.044 * smoothstep(0.0, 0.22, pClamp);
    vec2 halfSize = vec2(0.5 * aspect, 0.5) * s;
    vec2 pCard = (uv - cardCenter) * vec2(aspect, 1.0);
    vec2 q = abs(pCard) - (halfSize - vec2(cornerR));
    float sdf = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - cornerR;

    float fadeOut = 1.0 - smoothstep(0.76, 1.0, pClamp);
    float cardMask = (1.0 - smoothstep(-0.0028, 0.0028, sdf)) * fadeOut;

    vec2 localUv = (uv - cardCenter) / max(0.001, s) + 0.5;
    vec2 innerCardUv = sampleParallaxUv(localUv, vec2(dirSign * 0.036 * pClamp, 0.0), 1.0 + 0.065 * pClamp);
    vec4 oldC = texture(oldTex, innerCardUv);

    float border = exp(-sq(sdf / 0.0038)) * smoothstep(0.0, 0.16, pClamp) * fadeOut * 0.28;
    oldC.rgb += vec3(border);

    vec2 pShad = (uv - (cardCenter + vec2(dirSign * 0.016, 0.028))) * vec2(aspect, 1.0);
    vec2 qS = abs(pShad) - (halfSize - vec2(cornerR));
    float sdfS = length(max(qS, 0.0)) + min(max(qS.x, qS.y), 0.0) - cornerR;
    float dropShadow = (1.0 - smoothstep(-0.012, 0.115, sdfS)) * 0.54 * smoothstep(0.0, 0.16, pClamp) * fadeOut;

    float newZoom = 1.0 + 0.150 * (1.0 - pClamp);
    vec2 newShift = vec2(dirSign * 0.056 * (1.0 - pClamp), -0.014 * (1.0 - pClamp));
    vec4 newC = texture(newTex, sampleParallaxUv(uv, newShift, newZoom));
    newC.rgb *= (1.0 - dropShadow) * mix(0.86, 1.0, smoothstep(0.12, 0.96, pClamp));

    fragColor = mix(newC, oldC, cardMask) * qt_Opacity;
}
