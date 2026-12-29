/* Lumen common helpers — pure functions only (no uniforms declared here).
   Include AFTER settings.glsl and after the wrapper has declared its uniforms/samplers. */
#ifndef LUMEN_COMMON_GLSL
#define LUMEN_COMMON_GLSL

const float PI = 3.14159265;

vec3 saturate(vec3 x) { return clamp(x, 0.0, 1.0); }
float saturate(float x) { return clamp(x, 0.0, 1.0); }

float luma(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

/* Fast sRGB-to-linear approximation (max error < 0.00094 on [0, 1], zero pow/NaN). */
vec3 lumen_srgb_to_linear(vec3 raw)
{
    vec3 c = max(raw, vec3(0.0));
    return (c * c) * (0.65 + c * (0.52 - 0.17 * c));
}

/* Interleaved gradient noise (dither / PCF rotation). */
float lumen_ign(vec2 p)
{
    return fract(52.9829189 * fract(0.06711056 * p.x + 0.00583715 * p.y));
}

/* Sine-free 2D hash (shared by DH micro-noise, atmosphere, and PBR puddles). */
float lumen_hash21(vec2 p)
{
    vec3 p3 = fract(vec3(p.x, p.y, p.x) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

/* Smooth 2D value noise (shared by clouds, End nebula, puddles, and portals). */
float lumen_vnoise2(vec2 p)
{
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);

    float a = lumen_hash21(i);
    float b = lumen_hash21(i + vec2(1.0, 0.0));
    float c = lumen_hash21(i + vec2(0.0, 1.0));
    float d = lumen_hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

/* 3-iteration Newton sqrt approximation on [0, 1] (max err < 0.0009, 0 sqrt/if). */
float lumen_approx_sqrt01(float x)
{
    float cx = clamp(x, 0.0, 1.0);
    float y = mix(0.12, 1.0, cx);
    y = 0.5 * (y + cx / max(y, 1.0e-5));
    y = 0.5 * (y + cx / max(y, 1.0e-5));
    y = 0.5 * (y + cx / max(y, 1.0e-5));
    return y * step(1.0e-6, cx);
}

/* Full-sphere octahedral normal encoding into [-1, 1]^2 (branchless).
   Matches lumen_oct_decode across both front and peripheral/grazing view normals. */
vec2 lumen_oct_encode(vec3 n)
{
    float l = abs(n.x) + abs(n.y) + abs(n.z);
    vec2 p = n.xy / max(l, 1.0e-5);
    vec2 s = mix(vec2(-1.0), vec2(1.0), step(vec2(0.0), p));
    vec2 folded = (vec2(1.0) - abs(p.yx)) * s;
    return mix(p, folded, step(n.z, 0.0));
}

vec3 lumen_oct_decode(vec2 p)
{
    float m = abs(p.x) + abs(p.y);
    vec2 s = mix(vec2(-1.0), vec2(1.0), step(vec2(0.0), p));
    vec3 upper = vec3(p.x, p.y, 1.0 - m);
    vec3 corner = vec3(s.x * (1.0 - abs(p.y)), s.y * (1.0 - abs(p.x)), 1.0 - m);
    return normalize(mix(upper, corner, step(1.0, m)));
}

/* Day factor from sun elevation (world-space y of the sun direction). */
float lumen_day_factor(float elev)
{
    #if defined(DIMENSION_END) || defined(DIMENSION_NETHER)
    return 0.0;
    #else
    return saturate(elev * 5.0 + 0.12);
    #endif
}

/* Moon factor from sun elevation (0 until well after sunset shadow flip). */
float lumen_moon_factor(float elev)
{
    #if defined(DIMENSION_END) || defined(DIMENSION_NETHER)
    return 0.0;
    #else
    return saturate((-elev) * 5.0 - 0.15);
    #endif
}

/* Sun tint in linear-light space: white-ish overhead, warm/orange near the horizon. */
vec3 lumen_sun_color(float elev)
{
    float warm = saturate(1.0 - elev * 2.5);
    return mix(vec3(1.0, 0.93, 0.82), vec3(1.0, 0.36, 0.10), warm * warm);
}

/* Procedural sky in linear-light space: horizon->zenith gradient + sun glow + sun disc.
   Colors are deliberately linear (not display sRGB); composite applies ACES + final gamma. */
vec3 lumen_sky_color(vec3 dirW, vec3 sunW, float day, vec3 sunCol)
{
    float up = clamp(dirW.y, -1.0, 1.0);
    /* LINEAR horizon->zenith gradient that NEVER saturates inside the visible
       hemisphere: the old up*0.9+0.15 reached h=1 at up~0.94 (~70 deg elev),
       so above that contour the gradient flattened -> a pitch-dependent color
       boundary. up*0.75+0.2 stays in (0.2, 0.95) for all up in [-1,1], giving a
       smooth, boundary-free transition while keeping the pale horizon. */
    float h = saturate(up * 0.75 + 0.2);
    vec3 zenithDay    = vec3(0.075, 0.170, 0.430);
    vec3 horizonDay   = vec3(0.330, 0.450, 0.680);
    vec3 zenithNight  = vec3(0.003, 0.005, 0.012);
    vec3 horizonNight = vec3(0.005, 0.008, 0.018);
    vec3 zenith = mix(zenithNight, zenithDay, day);
    vec3 horizon = mix(horizonNight, horizonDay, day);
    vec3 sky = mix(horizon, zenith, h);

    float sd = max(dot(dirW, sunW), 0.0);
    float g = sd * sd;
    g = g * g; /* sd^4 falloff for the glow halo */
    sky += sunCol * g * SKY_GLOW_STRENGTH * day;

    float disc = smoothstep(0.9993, 0.9997, sd);
    sky += sunCol * disc * SKY_DISC_STRENGTH * day;
    return sky;
}

/* ---- Baked light (MC 26.x / Iris 1.12 convention) -------------------------
   gl_Color carries only AO x tint here. Block/sky light arrives encoded in
   gl_MultiTexCoord1.xy — the convention every current working pack uses
   (iterationT 3.2.0, iterationRP Alpha 0.8.8, Bliss edits). Decode per
   iterationT's calibration; both channels clamp gracefully to 0 if an
   attribute is absent on some derived program. */
vec2 lumen_baked_light(vec2 raw)
{
    return clamp(raw * vec2(BLOCKLIGHT_A) - vec2(BLOCKLIGHT_B), vec2(0.0), vec2(1.0));
}

/* Lossless 4+4-bit packing of skyLight (high nibble 0..15) and blockLight
   (low nibble 0..15) into 8-bit colortex1.b so deferred1 knows exact existing
   blockLight and never double-counts or inflates albedoEst near torches. */
float lumen_pack_light_byte(float skyL, float blkL)
{
    float sQ = floor(saturate(skyL) * 15.0 + 0.5);
    float bQ = floor(saturate(blkL) * 15.0 + 0.5);
    return (sQ * 16.0 + bQ) * (1.0 / 255.0);
}

void lumen_unpack_light_byte(float rawB, out float skyL, out float blkL)
{
    float byteVal = floor(saturate(rawB) * 255.0 + 0.5);
    float sQ = floor(byteVal * (1.0 / 16.0));
    float bQ = byteVal - sQ * 16.0;
    skyL = sQ * (1.0 / 15.0);
    blkL = bQ * (1.0 / 15.0);
}

/* Unified block light factor (shared by placed lights and handheld dynamic
   point lights). Smooth 0-slope outer edge, clearer low-level colored lights
   without blowing out level-15 lamps; branchless and zero pow(). */
float lumen_block_light_factor(float level)
{
    return (level * level) * (1.42 - 0.42 * level) * TORCHLIGHT_INTENSITY;
}

/* Handheld dynamic light color tint from item.properties (0 branches/math).
   Normalized max(r,g,b) == 1.0 palette matching lumen_block_light_color exactly.
   steady = 1.0 for constant magical/crystal lamps (disables torch flicker). */
vec3 lumen_held_light_color(int itemId, out float steady)
{
    float id = float(itemId);
    float isSoul = step(abs(id - 10101.0), 0.5);
    float isAqua = step(abs(id - 10102.0), 0.5);
    float isRed  = step(abs(id - 10103.0), 0.5);
    float isEnd  = step(abs(id - 10104.0), 0.5);
    float isCop0 = step(abs(id - 10105.0), 0.5);
    float isCop1 = step(abs(id - 10106.0), 0.5);
    float isCop2 = step(abs(id - 10107.0), 0.5);
    float isCop3 = step(abs(id - 10108.0), 0.5);
    steady = saturate(isAqua + isEnd);
    vec3 col = TORCHLIGHT_COLOR;
    col = mix(col, vec3(0.28, 0.82, 1.00), isSoul);
    col = mix(col, vec3(0.32, 0.94, 1.00), isAqua);
    col = mix(col, vec3(1.00, 0.22, 0.08), isRed);
    col = mix(col, vec3(0.78, 0.36, 1.00), isEnd);
    col = mix(col, vec3(0.30, 1.00, 0.42), isCop0);
    col = mix(col, vec3(0.24, 1.00, 0.58), isCop1);
    col = mix(col, vec3(0.18, 1.00, 0.80), isCop2);
    col = mix(col, vec3(0.18, 0.95, 1.00), isCop3);
    return col;
}

/* Placed light-block color palette matching block.properties 10009..10019
   (and identical to lumen_held_light_color, max(r,g,b) == 1.0). Branchless. */
vec3 lumen_block_light_color(float id)
{
    float isSoul = step(abs(id - 10010.0), 0.5);
    float isAqua = saturate(step(abs(id - 10011.0), 0.5) + step(abs(id - 10018.0), 0.5));
    float isRed  = step(abs(id - 10012.0), 0.5);
    float isEnd  = saturate(step(abs(id - 10013.0), 0.5) + step(abs(id - 10019.0), 0.5));
    float isCop0 = step(abs(id - 10014.0), 0.5);
    float isCop1 = step(abs(id - 10015.0), 0.5);
    float isCop2 = step(abs(id - 10016.0), 0.5);
    float isCop3 = step(abs(id - 10017.0), 0.5);
    vec3 col = TORCHLIGHT_COLOR;
    col = mix(col, vec3(0.28, 0.82, 1.00), isSoul);
    col = mix(col, vec3(0.32, 0.94, 1.00), isAqua);
    col = mix(col, vec3(1.00, 0.22, 0.08), isRed);
    col = mix(col, vec3(0.78, 0.36, 1.00), isEnd);
    col = mix(col, vec3(0.30, 1.00, 0.42), isCop0);
    col = mix(col, vec3(0.24, 1.00, 0.58), isCop1);
    col = mix(col, vec3(0.18, 1.00, 0.80), isCop2);
    col = mix(col, vec3(0.18, 0.95, 1.00), isCop3);
    return col;
}

/* Cool sky-light fill factor (open-sky areas; ~0 underground). */
float lumen_sky_light_factor(float level)
{
    return (level * level) * SKYLIGHT_INTENSITY;
}

/* Sunlight leak gate: cuts off direct sunlight in enclosed rooms, caves, and
   under solid overhangs (especially beyond the shadow map boundary). */
float lumen_sun_occlusion(float skyLight)
{
    return smoothstep(0.02, 0.35, skyLight);
}

/* Unified hemisphere ambient + directional ground-bounce pseudo-GI (DESIGN.md 3.1).
   Up-facing surfaces receive cool sky-dome fill; undersides/ceilings dim naturally
   with subtle warm ground bounce; low skyLight cleanly occludes shaded plants. */
vec3 lumen_ambient(vec3 worldN, float skyLight, float day)
{
    float hemi = worldN.y * 0.5 + 0.5;
    #ifdef DIMENSION_END
    vec3 endKeyDir = normalize(vec3(0.35, 0.80, 0.48));
    float endKey = max(dot(worldN, endKeyDir), 0.0);
    return mix(vec3(0.08, 0.06, 0.12), vec3(0.19, 0.16, 0.28), hemi)
         + vec3(0.38, 0.32, 0.54) * endKey;
    #elif defined(DIMENSION_NETHER)
    /* Warm lava-bounce from below, dark smoky crimson-charcoal from above. */
    return mix(vec3(0.24, 0.095, 0.048), vec3(0.14, 0.068, 0.048), hemi);
    #else
    vec3 skyFillDay   = vec3(0.14, 0.20, 0.30);
    vec3 skyFillNight = vec3(0.034, 0.044, 0.066) * NIGHT_AMBIENT_MULT;
    vec3 groundDay    = vec3(0.085, 0.082, 0.075);
    vec3 groundNight  = vec3(0.015, 0.019, 0.029) * NIGHT_AMBIENT_MULT;

    vec3 skyDome = mix(skyFillNight, skyFillDay, day);
    vec3 groundBounce = mix(groundNight, groundDay, day);
    vec3 hemiLight = mix(groundBounce, skyDome, hemi);

    float skyF = skyLight * skyLight;
    float dayFloorGate = day * smoothstep(0.0, 0.55, skyLight);
    vec3 caveFloor = vec3(0.90, 0.95, 1.06) * CAVE_AMBIENT;
    vec3 baseFloor = mix(caveFloor, vec3(AMBIENT_STRENGTH), dayFloorGate) * (0.38 + 0.62 * hemi);
    return baseFloor + hemiLight * skyF;
    #endif
}

/* Linear view-space depth (-viewPos.z) from Iris [0,1] depth buffer value.
   Uses gbufferProjectionInverse directly (MC's OpenGL far plane is far*4,
   not `far`), so vanilla depth matches lumen_dh_linear_depth seamlessly. */
float lumen_linear_depth(float z01)
{
    float ndcZ = z01 * 2.0 - 1.0;
    vec2 zw = ndcZ * gbufferProjectionInverse[2].zw + gbufferProjectionInverse[3].zw;
    return -zw.x / max(zw.y, 1.0e-6);
}

/* Linear view-space depth (-viewPos.z) from a projection inverse (exact for
   Distant Horizons dhProjectionInverse regardless of dynamic dhNearPlane). */
float lumen_dh_linear_depth(float z01, mat4 invProj)
{
    float ndcZ = z01 * 2.0 - 1.0;
    vec2 zw = ndcZ * invProj[2].zw + invProj[3].zw;
    return -zw.x / max(zw.y, 1.0e-6);
}

#endif /* LUMEN_COMMON_GLSL */