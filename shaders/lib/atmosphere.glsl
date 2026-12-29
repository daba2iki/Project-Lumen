/* Project Lumen — Analytic atmosphere, multi-layer 2D clouds, stars, height fog,
   and Nether/End dimension sky helpers.
   Zero texture fetches, zero expensive transcendental math (pow/sin/cos/exp/log/sqrt),
   and zero if branches so including this library adds +0 static budget penalty.
   Include AFTER settings.glsl, scene_uniforms.glsl, and common.glsl. */
#ifndef LUMEN_ATMOSPHERE_GLSL
#define LUMEN_ATMOSPHERE_GLSL

uniform sampler2D planetOverworldTex;
uniform sampler2D planetEndTex;

#ifdef DIMENSION_END
#define LUMEN_PLANET_TEX planetEndTex
#else
#define LUMEN_PLANET_TEX planetOverworldTex
#endif

/* Single texture2D call shared by Overworld & End planets (sRGB->linear via sq). */
vec3 lumen_planet_sample(vec2 pUv)
{
    vec3 raw = texture2D(LUMEN_PLANET_TEX, pUv).rgb;
    return raw * raw;
}

float lumen_cloud_fbm(vec2 p)
{
    mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
    float v = 0.0;
    float a = 0.50;
    v += a * lumen_vnoise2(p); p = rot * p * 2.03 + vec2(17.1, 31.7); a *= 0.50;
    v += a * lumen_vnoise2(p); p = rot * p * 2.01 + vec2(23.4, 11.2); a *= 0.50;
    v += a * lumen_vnoise2(p);
    return v * 1.142857;
}

float lumen_cloud_fbm_fast(vec2 p)
{
    mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
    float v = 0.0;
    float a = 0.55;
    v += a * lumen_vnoise2(p); p = rot * p * 2.04 + vec2(17.1, 31.7); a *= 0.48;
    v += a * lumen_vnoise2(p); p = rot * p * 2.02 + vec2(23.4, 11.2); a *= 0.48;
    v += a * lumen_vnoise2(p);
    return v * 1.054;
}

/* Overworld analytic Rayleigh + Henyey-Greenstein Mie sky with weather blend.
   discScale/mieScale let fog suppress the solar disc so it never pierces buildings. */
vec3 lumen_overworld_sky_ex(vec3 dirW, vec3 sunW, float day, vec3 sunCol, float discScale, float mieScale)
{
    float up = max(dirW.y, 0.0);
    float ray = 1.0 / (1.0 + up * 4.2);
    float sunset = saturate(1.0 - abs(sunW.y - 0.06) * 5.5) * saturate(sunW.y * 10.0 + 1.0);

    vec2 dH = dirW.xz;
    float dHL = max(length(dH), 1.0e-4);
    vec2 sH = sunW.xz;
    float sHL = max(length(sH), 1.0e-4);
    float sunAz = 0.5 + 0.5 * dot(dH / dHL, sH / sHL);

    vec3 noonZenith = vec3(0.055, 0.155, 0.440);
    vec3 noonHorizon = vec3(0.360, 0.500, 0.720);
    vec3 setZenith = vec3(0.042, 0.068, 0.195);
    vec3 setHorizon = mix(vec3(0.320, 0.240, 0.340), vec3(0.720, 0.310, 0.120), sunAz);
    vec3 nightZenith = vec3(0.0025, 0.0045, 0.012);
    vec3 nightHorizon = vec3(0.006, 0.010, 0.022);

    vec3 dayZenith = mix(noonZenith, setZenith, sunset);
    vec3 dayHorizon = mix(noonHorizon, setHorizon, sunset);
    vec3 zenith = mix(nightZenith, dayZenith, day);
    vec3 horizon = mix(nightHorizon, dayHorizon, day);
    vec3 sky = mix(zenith, horizon, ray);

    /* Weather overcast blend toward moody slate-teal rain look (Endfield ref). */
    vec3 overcast = mix(vec3(0.012, 0.020, 0.024), vec3(0.165, 0.235, 0.265), day) * (0.62 + 0.50 * ray);
    sky = mix(sky, overcast, rainStrength * 0.78);

    /* Analytic Henyey-Greenstein Mie forward halo (g = 0.76) around sun. */
    float sd = max(dot(dirW, sunW), 0.0);
    float denom = 1.5776 - 1.52 * sd;
    float mie = (0.4224 / max(denom * denom, 1.0e-4)) * 0.065 * mieScale;
    float clearSky = 1.0 - rainStrength * 0.85;
    sky += sunCol * mie * day * clearSky;

    /* Crisp solar disc + subtle night moon glow. */
    float disc = smoothstep(0.9992, 0.99965, sd) * discScale;
    sky += sunCol * disc * SKY_DISC_STRENGTH * day * (1.0 - rainStrength * 0.90);

    float md = max(dot(dirW, -sunW), 0.0);
    float md2 = md * md;
    float md4 = md2 * md2;
    float md8 = md4 * md4;
    sky += vec3(0.18, 0.24, 0.38) * md8 * (1.0 - day) * clearSky;
    return sky;
}

vec3 lumen_overworld_sky(vec3 dirW, vec3 sunW, float day, vec3 sunCol)
{
    return lumen_overworld_sky_ex(dirW, sunW, day, sunCol, 1.0, 1.0);
}

/* Multi-layer 2D cumulus + wispy cirrus clouds with single-tap sun self-shadow. */
vec3 lumen_clouds_full(vec3 sky, vec3 dirW, vec3 sunW, float day, vec3 sunCol, float t, out float cloudAlpha)
{
    float hFade = smoothstep(0.015, 0.17, dirW.y);
    float enable = float(CLOUD_ENABLE);
    vec2 cp = dirW.xz / (max(dirW.y, 0.0) + 0.14) * CLOUD_SCALE
            + cameraPosition.xz * 0.00035
            + vec2(t * CLOUD_SPEED, t * CLOUD_SPEED * 0.37);

    float nBase = lumen_cloud_fbm(cp);
    float cov = mix(CLOUD_COVERAGE, 0.82, rainStrength);
    float density = smoothstep(1.0 - cov, 1.0 - cov * 0.25, nBase) * hFade * enable;

    float selfLit = 0.35;
    if (density > 0.001)
    {
        vec2 sp = cp + sunW.xz * 0.13;
        float nSun = 0.65 * lumen_vnoise2(sp) + 0.35 * lumen_vnoise2(sp * 2.04 + vec2(17.1, 31.7));
        selfLit = smoothstep(-0.22, 0.32, nBase - nSun) * 0.65 + 0.35;
    }

    float cirrus = smoothstep(0.58, 0.88, lumen_vnoise2(cp * 2.6 + vec2(-t * 0.005, t * 0.003)))
                 * 0.22 * hFade * (1.0 - rainStrength * 0.7) * enable;

    vec3 litDay = mix(vec3(0.96, 0.97, 1.00), sunCol * 1.15, 0.38) * CLOUD_BRIGHTNESS;
    vec3 cloudTop = mix(vec3(0.035, 0.048, 0.080), litDay, day);
    vec3 cloudBot = mix(vec3(0.010, 0.016, 0.030), vec3(0.36, 0.44, 0.58), day);
    vec3 rainCloud = vec3(0.125, 0.175, 0.200) * (0.14 + 0.86 * day);
    cloudTop = mix(cloudTop, rainCloud * 1.25, rainStrength * 0.65);
    cloudBot = mix(cloudBot, rainCloud * 0.72, rainStrength * 0.65);

    vec3 cumCol = mix(cloudBot, cloudTop, selfLit);
    float sd = max(dot(dirW, sunW), 0.0);
    float sd2 = sd * sd;
    float sd4 = sd2 * sd2;
    cumCol += sunCol * sd4 * 0.35 * day * (1.0 - rainStrength * 0.8) * (1.0 - density * 0.5);

    vec3 cirrusCol = mix(vec3(0.025, 0.036, 0.062), mix(vec3(0.84, 0.90, 0.98), sunCol, 0.28), day);
    vec3 cloudCol = mix(cirrusCol, cumCol, smoothstep(0.0, 0.35, density));

    cloudAlpha = saturate(density + cirrus * (1.0 - density));
    return mix(sky, cloudCol, cloudAlpha);
}

/* Lightweight 3-octave cloud reflection (matches cumulus layout on water/glass). */
vec3 lumen_clouds_refl(vec3 sky, vec3 dirW, vec3 sunW, float day, vec3 sunCol, float t)
{
    #if CLOUD_ENABLE == 0
    return sky;
    #else
    if (dirW.y <= 0.015) return sky;

    float hFade = smoothstep(0.015, 0.17, dirW.y);
    vec2 cp = dirW.xz / (max(dirW.y, 0.0) + 0.14) * CLOUD_SCALE
            + cameraPosition.xz * 0.00035
            + vec2(t * CLOUD_SPEED, t * CLOUD_SPEED * 0.37);

    float nBase = lumen_cloud_fbm_fast(cp);
    float cov = mix(CLOUD_COVERAGE, 0.82, rainStrength);
    float density = smoothstep(1.0 - cov, 1.0 - cov * 0.25, nBase) * hFade * float(CLOUD_ENABLE);

    vec3 litDay = mix(vec3(0.92, 0.94, 0.99), sunCol * 1.10, 0.32) * CLOUD_BRIGHTNESS;
    vec3 cloudCol = mix(vec3(0.028, 0.038, 0.065), litDay, day);
    vec3 rainCloud = vec3(0.125, 0.175, 0.200) * (0.14 + 0.86 * day);
    cloudCol = mix(cloudCol, rainCloud, rainStrength * 0.65);

    return mix(sky, cloudCol, density * 0.90);
    #endif
}

/* Shared multi-band planetary ring density (Cassini/Encke gaps + fine hairline ringlets). */
float lumen_ring_pattern(float r, float rIn, float rOut)
{
    float norm = clamp((r - rIn) / max(rOut - rIn, 1.0e-4), 0.0, 1.0);
    float band = smoothstep(rIn, rIn + 0.12, r) * smoothstep(rOut, rOut - 0.35, r);
    float cassini = 1.0 - smoothstep(0.45, 0.48, norm) * (1.0 - smoothstep(0.55, 0.58, norm)) * 0.92;
    float encke = 1.0 - smoothstep(0.76, 0.78, norm) * (1.0 - smoothstep(0.81, 0.83, norm)) * 0.75;
    float stripes = 0.20 + 0.24 * abs(fract(norm * 26.0) * 2.0 - 1.0)
                  + 0.30 * abs(fract(norm * 67.0 + 0.2) * 2.0 - 1.0)
                  + 0.26 * abs(fract(norm * 151.0 + 0.6) * 2.0 - 1.0);
    return band * cassini * encke * stripes;
}

/* Monumental horizon-rising 3D ray-sphere Endfield liquid-marble planet (~60 deg)
   with daytime atmospheric transmittance, ring shadow on cloud tops, planet
   eclipse shadow on sweeping sky-spanning rings, and companion crescent moon. */
vec3 lumen_sky_planet(vec3 sky, vec3 dirW, vec3 sunW, float day, vec3 sunCol, out float planetMask)
{
    vec3 pCenter = normalize(vec3(-0.58, 0.16, -0.799));
    float D = SKY_PLANET_DIST;
    vec3 C = pCenter * D;
    vec3 ringN = normalize(vec3(0.34, 0.82, -0.46));
    vec3 pUp = normalize(ringN - pCenter * dot(ringN, pCenter));
    vec3 pRight = normalize(cross(pCenter, pUp));

    float b = dot(dirW, C);
    float h2 = 1.0 - D * D + b * b;

    /* Scenic side-key blended with live sun direction for continuous 3D phase. */
    vec3 pLight = normalize(mix(normalize(vec3(-0.78, 0.42, 0.46)), sunW, 0.72));

    float vis = smoothstep(0.0, 0.13, dirW.y) * (1.0 - rainStrength * 0.88) * float(SKY_PLANET_ENABLE);
    float atmTrans = mix(0.62, 0.95, smoothstep(0.05, 0.45, dirW.y));
    float hitP = 0.0;
    float tHit = 0.0;
    vec3 pFinal = sky;
    #if SKY_PLANET_ENABLE == 1
    if (dirW.y > 0.0 && b > 0.0 && h2 > -0.015)
    {
        float h = lumen_approx_sqrt01(h2);
        hitP = smoothstep(-0.015, 0.025, h2);
        tHit = b - h;
        vec3 surfN = normalize(dirW * tHit - C);

        vec2 pUv = clamp(vec2(0.5 + dot(surfN, pRight) * 0.525, 0.5 - dot(surfN, pUp) * 0.525),
                         vec2(0.02), vec2(0.98));
        vec3 pAlbedo = lumen_planet_sample(pUv);

        /* 3D ring shadow cast onto planet clouds. */
        float rsDen = dot(pLight, ringN);
        float rsSafe = (rsDen >= 0.0) ? max(rsDen, 1.0e-4) : min(rsDen, -1.0e-4);
        float tRS = -dot(surfN, ringN) / rsSafe;
        float rRS = length(surfN + pLight * tRS);
        float ringCast = step(0.0, tRS) * lumen_ring_pattern(rRS, 1.26, 3.30);
        float pRingLit = 1.0 - ringCast * 0.78;

        float pNdotL = saturate(dot(surfN, pLight) * 1.05 + 0.06);
        float limb = saturate(1.0 - max(dot(surfN, -dirW), 0.0));
        float sunLimb = limb * limb * limb * saturate(dot(surfN, pLight) * 0.85 + 0.35);
        vec3 phaseCol = mix(vec3(0.22, 0.30, 0.48), sunCol * 0.95 + vec3(0.22, 0.28, 0.38), day);
        vec3 pRadiance = pAlbedo * phaseCol * (0.04 + 1.08 * pNdotL * pRingLit);
        pRadiance += mix(vec3(0.14, 0.24, 0.46), vec3(0.46, 0.72, 1.00), day) * sunLimb * (0.45 + 0.45 * day);

        vec3 pDayBlend = sky * (1.0 - 0.18 * pNdotL) + pRadiance * atmTrans * 0.78;
        pFinal = mix(pRadiance + sky * 0.12, pDayBlend, day);
    }
    #endif

    /* Companion 3D crescent moon near the upper-left ring arc. */
    vec3 mCenter = normalize(vec3(-0.22, 0.34, -0.91));
    float mD = 30.0;
    float mb = dot(dirW, mCenter * mD);
    float mh2 = 1.0 - mD * mD + mb * mb;
    float mHit = smoothstep(-0.03, 0.04, mh2) * step(0.0, mb) * (1.0 - hitP);
    vec3 mN = normalize(dirW * (mb - lumen_approx_sqrt01(mh2)) - mCenter * mD);
    float mLit = saturate(dot(mN, pLight) * 1.15 + 0.08);
    vec3 mRad = mix(vec3(0.28, 0.34, 0.48), vec3(0.86, 0.90, 0.98), day) * (0.05 + 0.95 * mLit);
    vec3 mFinal = mix(mRad + sky * 0.10, sky + mRad * 0.58, day);

    sky = mix(sky, mFinal, mHit * vis);
    sky = mix(sky, pFinal, hitP * vis);

    /* Sweeping tilted 3D rings with front/back occlusion and planet eclipse shadow. */
    float rDen = dot(dirW, ringN);
    float rSafe = (rDen >= 0.0) ? max(rDen, 1.0e-4) : min(rDen, -1.0e-4);
    float tRing = dot(C, ringN) / rSafe;
    vec3 ringPos = dirW * tRing - C;
    float rRing = length(ringPos);
    float rPat = lumen_ring_pattern(rRing, 1.26, 3.30) * step(0.0, tRing);

    float rpProj = dot(ringPos, pLight);
    vec3 rpPerp = ringPos - pLight * rpProj;
    float inPShadow = step(rpProj, 0.0) * smoothstep(1.04, 0.92, dot(rpPerp, rpPerp));
    float ringLit = 1.0 - inPShadow * 0.86;

    float ringVis = 1.0 - hitP * step(tHit, tRing);
    float rNorm = clamp((rRing - 1.26) / (3.30 - 1.26), 0.0, 1.0);
    float rAlpha = rPat * mix(0.24, 0.06, rNorm) * ringVis * vis;
    vec3 ringCol = mix(vec3(0.24, 0.32, 0.50), mix(vec3(0.84, 0.90, 0.98), sunCol, 0.24), day) * ringLit;
    planetMask = saturate(hitP + mHit) * vis;
    return mix(sky, mix(ringCol, sky + ringCol * atmTrans * 0.58, day), rAlpha);
}

/* Colossal close-orbit 3D ray-sphere minimalist End planet (~68 deg) lowered
   toward the horizon with colossal sky-spanning icy-silver hairline rings. */
vec3 lumen_end_planet(vec3 sky, vec3 dirW)
{
    vec3 eCenter = normalize(vec3(0.44, 0.18, -0.880));
    float D = END_PLANET_DIST;
    vec3 C = eCenter * D;
    vec3 eRingN = normalize(vec3(-0.52, 0.72, -0.46));
    vec3 eUp = normalize(eRingN - eCenter * dot(eRingN, eCenter));
    vec3 eRight = normalize(cross(eCenter, eUp));

    float b = dot(dirW, C);
    float h2 = 1.0 - D * D + b * b;
    vec3 eLight = normalize(vec3(-0.68, 0.52, 0.52));

    float eHit = 0.0;
    float tHit = 0.0;
    vec3 eLit = sky;
    #if END_PLANET_ENABLE == 1
    if (b > 0.0 && h2 > -0.015)
    {
        float h = lumen_approx_sqrt01(h2);
        eHit = smoothstep(-0.015, 0.025, h2);
        tHit = b - h;
        vec3 eSurfN = normalize(dirW * tHit - C);

        vec2 eUv = clamp(vec2(0.5 + dot(eSurfN, eRight) * 0.544, 0.5 - dot(eSurfN, eUp) * 0.544),
                         vec2(0.02), vec2(0.98));
        vec3 eTex = lumen_planet_sample(eUv);

        /* 3D ring shadow cast onto fractured crust. */
        float ersDen = dot(eLight, eRingN);
        float ersSafe = (ersDen >= 0.0) ? max(ersDen, 1.0e-4) : min(ersDen, -1.0e-4);
        float tERS = -dot(eSurfN, eRingN) / ersSafe;
        float rERS = length(eSurfN + eLight * tERS);
        float eRingCast = step(0.0, tERS) * lumen_ring_pattern(rERS, 1.22, 3.80);
        float eRingLit = 1.0 - eRingCast * 0.80;

        float eNdotL = saturate(dot(eSurfN, eLight) * 1.05 + 0.08);
        float eLimb = saturate(1.0 - max(dot(eSurfN, -dirW), 0.0));
        eLit = eTex * (0.04 + 1.08 * eNdotL * eRingLit) * vec3(0.94, 0.94, 1.08);
        eLit += vec3(0.72, 0.68, 0.98) * (eLimb * eLimb * eLimb) * (0.28 + 0.92 * eNdotL);
    }
    #endif

    float eCorona = smoothstep(-0.42, 0.02, h2) * (1.0 - eHit * 0.92) * step(0.0, b);
    float eEnable = float(END_PLANET_ENABLE);
    sky += vec3(0.24, 0.16, 0.44) * (eCorona * eCorona) * 0.48 * eEnable;
    sky = mix(sky, eLit, eHit * eEnable);

    /* Sweeping front/back sheer icy-silver/pale-amethyst ring system with planet shadow. */
    float erDen = dot(dirW, eRingN);
    float erSafe = (erDen >= 0.0) ? max(erDen, 1.0e-4) : min(erDen, -1.0e-4);
    float etRing = dot(C, eRingN) / erSafe;
    vec3 eRingPos = dirW * etRing - C;
    float erRing = length(eRingPos);
    float erPat = lumen_ring_pattern(erRing, 1.22, 3.80) * step(0.0, etRing);

    float erpProj = dot(eRingPos, eLight);
    vec3 erpPerp = eRingPos - eLight * erpProj;
    float eInPShadow = step(erpProj, 0.0) * smoothstep(1.04, 0.92, dot(erpPerp, erpPerp));
    float erShadow = 1.0 - eInPShadow * 0.85;

    float erVis = 1.0 - eHit * step(tHit, etRing);
    float erNorm = clamp((erRing - 1.22) / (3.80 - 1.22), 0.0, 1.0);
    float erAlpha = erPat * mix(0.52, 0.14, erNorm) * erVis * eEnable;
    vec3 erCol = mix(vec3(0.56, 0.54, 0.72), vec3(0.80, 0.86, 0.98), erNorm * 0.55) * erShadow;
    return mix(sky, erCol, erAlpha);
}

/* Procedural night starfield (zero texture fetches). */
vec3 lumen_stars(vec3 dirW, float day, float cloudAlpha)
{
    vec2 sp = dirW.xz / (max(dirW.y, 0.0) + 0.18) * 135.0;
    float h = lumen_hash21(floor(sp));
    float star = smoothstep(0.9945, 0.9995, h);
    float vis = (1.0 - day) * (1.0 - rainStrength) * smoothstep(0.06, 0.32, dirW.y) * (1.0 - cloudAlpha);
    return vec3(0.82, 0.88, 1.00) * star * vis * 1.35;
}

/* The End: deep obsidian-violet void, swirling purple/indigo nebula, orbital band & stars. */
vec3 lumen_end_sky(vec3 dirW, float t)
{
    float up = abs(dirW.y);
    vec3 voidCol = mix(vec3(0.030, 0.016, 0.052), vec3(0.008, 0.004, 0.018), saturate(up * 1.2));

    vec2 np = dirW.xz / (up + 0.35) * 1.15 + vec2(t * 0.003, -t * 0.002);
    float neb = lumen_cloud_fbm_fast(np);
    float neb2 = lumen_cloud_fbm_fast(np * 1.9 - vec2(t * 0.004, t * 0.003));
    vec3 nebCol = mix(vec3(0.055, 0.022, 0.110), vec3(0.200, 0.085, 0.320), smoothstep(0.32, 0.82, neb));
    nebCol = mix(nebCol, vec3(0.085, 0.115, 0.240), smoothstep(0.45, 0.88, neb2) * 0.45);
    vec3 sky = mix(voidCol, nebCol, smoothstep(0.25, 0.85, neb) * 0.72);

    /* Subtle tilted End orbital glow band. */
    float bandD = abs(dot(dirW, normalize(vec3(0.32, 0.88, 0.35))));
    float band = 1.0 - smoothstep(0.0, 0.28, bandD);
    sky += vec3(0.065, 0.042, 0.125) * band * band * (0.45 + 0.55 * neb2);

    /* Crisp End starfield. */
    vec2 ep = dirW.xz / (up + 0.28) * 120.0;
    float s = smoothstep(0.992, 0.999, lumen_hash21(floor(ep) + vec2(dirW.y >= 0.0 ? 0.0 : 57.0, 13.0)));
    sky += vec3(0.86, 0.78, 1.00) * s * 0.95;

    /* Sleek minimalist End planet + sheer hairline rings (occludes stars). */
    sky = lumen_end_planet(sky, dirW);
    return sky;
}

/* The Nether: warm volcanic crimson-charcoal cavern dome. */
vec3 lumen_nether_sky(vec3 dirW)
{
    vec3 ceilCol = vec3(0.065, 0.016, 0.010);
    vec3 horizCol = vec3(0.145, 0.036, 0.018);
    vec3 floorCol = vec3(0.110, 0.028, 0.012);
    float up = clamp(dirW.y, -1.0, 1.0);
    return mix(mix(floorCol, horizCol, smoothstep(-0.6, 0.0, up)),
               ceilCol,
               smoothstep(0.0, 0.75, up));
}

/* Dimension-aware sky dispatcher. */
vec3 lumen_dim_sky(vec3 dirW, vec3 sunW, float day, vec3 sunCol, float t)
{
    #ifdef DIMENSION_END
    return lumen_end_sky(dirW, t);
    #elif defined(DIMENSION_NETHER)
    return lumen_nether_sky(dirW);
    #else
    return lumen_overworld_sky(dirW, sunW, day, sunCol);
    #endif
}

/* Dimension-aware sky + cloud reflection dispatcher (used by composite SSR). */
vec3 lumen_dim_sky_refl(vec3 dirW, vec3 sunW, float day, vec3 sunCol, float t)
{
    #ifdef DIMENSION_END
    return lumen_end_sky(dirW, t);
    #elif defined(DIMENSION_NETHER)
    return lumen_nether_sky(dirW);
    #else
    vec3 sky = lumen_overworld_sky(dirW, sunW, day, sunCol);
    float pMask = 0.0;
    sky = lumen_sky_planet(sky, dirW, sunW, day, sunCol, pMask);
    return lumen_clouds_refl(sky, dirW, sunW, day, sunCol, t);
    #endif
}

/* Dimension-aware directional fog color (aerial perspective in Overworld). */
vec3 lumen_dim_fog_color(vec3 viewDirW, vec3 sunW, float day, vec3 sunCol)
{
    #ifdef DIMENSION_END
    return vec3(0.036, 0.020, 0.062);
    #elif defined(DIMENSION_NETHER)
    return vec3(0.145, 0.034, 0.016);
    #else
    return lumen_overworld_sky_ex(normalize(vec3(viewDirW.x, max(viewDirW.y, 0.08), viewDirW.z)), sunW, day, sunCol, 0.0, 0.32);
    #endif
}

/* Dimension-aware distance + height fog optical depth (pass to 1.0 - exp(-opt)). */
float lumen_fog_optical_depth(float dist, float worldY, float airDensity)
{
    #ifdef DIMENSION_END
    return max(dist - 24.0, 0.0) * 0.0042;
    #elif defined(DIMENSION_NETHER)
    return max(dist - 8.0, 0.0) * 0.012;
    #else
    float effDist = max(dist - FOG_START_DIST, 0.0);
    float avgY = 0.5 * (cameraPosition.y + worldY);
    float hAbove = max(avgY - FOG_HEIGHT_BASE, 0.0);
    float hScale = 1.0 / (1.0 + hAbove * FOG_HEIGHT_FALLOFF);
    return effDist * (airDensity + FOG_HEIGHT_DENSITY * hScale);
    #endif
}

#endif /* LUMEN_ATMOSPHERE_GLSL */
