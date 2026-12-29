/* Central quality constants for Phase 2 (DESIGN.md rule: all tunables live here).
   Included by every pass that needs a quality knob. */
#ifndef LUMEN_SETTINGS_GLSL
#define LUMEN_SETTINGS_GLSL

const int shadowMapResolution = 2048; // [1024 1536 2048 3072]
#define SHADOW_MAP_SIZE shadowMapResolution
#define SHADOW_PCF_TAPS 4 // [2 4]
#define ENTITY_SHADOWS 1 // [0 1]
#define BLOCK_ENTITY_SHADOWS 1 // [0 1]
#define SHADOW_RADIUS   1.6
#define SHADOW_DISTORT_BIAS 0.80

/* Linear-space lighting / tone-mapping exposure (Phase 2 tuning). */
#define SUN_STRENGTH        1.38
#define MOON_STRENGTH       0.055
#define MOON_COLOR          vec3(0.56, 0.68, 0.92)
#define AMBIENT_STRENGTH    0.14
#define CAVE_AMBIENT        0.032
#define NIGHT_AMBIENT_MULT  1.00
#define EXPOSURE            0.86
#define SKY_GLOW_STRENGTH   0.30
#define SKY_DISC_STRENGTH   5.00

#define CLOUD_ENABLE 1 // [0 1]

/* Baked block light / sky light (MC 26.x convention: gl_MultiTexCoord1.xy
   carries encoded block(x)/sky(y) levels; gl_Color carries only AO x tint).
   Decode constants are iterationT's calibration (verified against packs that
   work on this client). Baked light casts no shadows (vanilla has none);
   dynamic point lights are Phase 3. */
#define BLOCKLIGHT_A          1.103449
#define BLOCKLIGHT_B          0.0689656
#define TORCHLIGHT_COLOR      vec3(1.00, 0.66, 0.34)
#define TORCHLIGHT_CURVE      2.0
#define TORCHLIGHT_INTENSITY  0.84
#define SKYLIGHT_COLOR        vec3(0.60, 0.70, 0.95)
#define SKYLIGHT_CURVE        2.0
#define SKYLIGHT_INTENSITY    0.06
#define FOLIAGE_SSS_STRENGTH  0.32

/* Phase 3 step 1: water waves, depth opacity, shoreline foam, glass & SSR.
   SSR marches uniformly in screen space (Mellow/Reverie/iterationT style) with
   IGN dither and single-loop binary bisection refinement. */
#define WATER_WAVE_SPEED      0.048
#define WATER_WAVE_STRENGTH   1.45
#define WATER_ABSORPTION      0.45
#define WATER_ALPHA_MIN       0.40
#define WATER_ALPHA_MAX       0.96
#define WATER_FOAM_WIDTH      0.42
#define WATER_FOAM_STRENGTH   0.38
#define WATER_FLOW_STREAK     0.20
#define WATER_F0              0.05
#define WATER_FRESNEL_MAX     0.92
#define WATER_BODY_TINT       vec3(0.014, 0.032, 0.036)
#define WATER_BIOME_MIX       0.28
#define GLASS_OPACITY         0.12
#define GLASS_F0              0.04
#define GLASS_FRESNEL_MAX     0.58
#define SSR_STEPS             12
#define SSR_REFINE_STEPS      4
#define SSR_MAX_ITERS         16
#define SSR_PBR_STEPS         7

/* Discards DH LOD proxies inside vanilla render distance so cutout blocks
   (iron bars, fences, leaves) never show solid DH cubes through their gaps. */
#define DH_CUTOFF_RATIO       0.85
#define DH_USE_TEXTURES       0 // [0 1]

/* Phase 3 step 3: analytic Rayleigh+Mie atmosphere, multi-layer 2D clouds,
   giant ringed sky planet, and distance + height fog (Endfield look). */
#define SKY_PLANET_ENABLE     1 // [0 1]
#define SKY_PLANET_DIST       2.00
#define END_PLANET_ENABLE     1 // [0 1]
#define END_PLANET_DIST       1.78
#define CLOUD_COVERAGE        0.46
#define CLOUD_SCALE           0.42
#define CLOUD_SPEED           0.0085
#define CLOUD_BRIGHTNESS      1.15
#define FOG_START_DIST        12.0
#define FOG_HEIGHT_BASE       62.0
#define FOG_HEIGHT_FALLOFF    0.045
#define FOG_HEIGHT_DENSITY    0.0016

/* Underwater spectral absorption, directional in-scattering, and caustics. */
#define UW_ABSORB_COEFF       vec3(0.145, 0.048, 0.024)
#define UW_FOG_DENSITY        0.048
#define UW_SCATTER_SHALLOW    vec3(0.045, 0.240, 0.340)
#define UW_SCATTER_DEEP       vec3(0.010, 0.075, 0.145)
#define UW_CAUSTICS_STRENGTH  0.42

/* Phase 3 step 4: LabPBR 1.3 + vanilla Auto-PBR + Endfield rain wetness & puddles. */
#define PBR_ENABLE            1 // [0 1]
#define LABPBR_ENABLE         1 // [0 1]
#define AUTO_PBR_ENABLE       1 // [0 1]
#define AUTO_NORMAL_STRENGTH  0.42
#define PBR_SPEC_STRENGTH     1.00
#define PBR_SSR_THRESHOLD     0.68
#define PBR_MAX_DIST          32.0
#define PBR_SSR_ENABLE        1 // [0 1]
#define RAIN_PUDDLES_ENABLE   1 // [0 1]
#define PUDDLE_COVERAGE       0.52
#define PUDDLE_REFL_STRENGTH  0.72

/* Phase 3 step 5: lightweight AO, Kawase bloom, auto-exposure, AgX/ACES grading, FXAA. */
#define AO_ENABLE             1 // [0 1]
#define AO_STRENGTH           0.45
#define AO_RADIUS             1.35
#define BLOOM_ENABLE          1 // [0 1]
#define BLOOM_THRESHOLD       1.35
#define BLOOM_STRENGTH        0.28
#define AUTO_EXPOSURE_ENABLE  1 // [0 1]
#define EXPOSURE_STRENGTH     0.42
#define EXPOSURE_MIN          0.78
#define EXPOSURE_MAX          1.24
#define TONEMAP_MODE          1 // [0 1]
#define GRADE_SATURATION      1.14
#define GRADE_CONTRAST        1.12
#define FXAA_ENABLE           1 // [0 1]
#define FXAA_EDGE_THRESH      0.08

/* Phase 3 step 6: dynamic handheld point-light shadows & directional blocklight. */
#define DYN_LIGHT_ENABLE      1 // [0 1]
#define DYN_LIGHT_SHADOW      1 // [0 1]
#define DYN_LIGHT_STRENGTH    1.00
#define DYN_LIGHT_RANGE_MULT  1.00
#define DYN_LIGHT_FLICKER     0.08
#define DYN_BLOCKLIGHT_RELIEF 1.15
#define COLORED_BLOCKLIGHT_ENABLE 1 // [0 1]

#endif /* LUMEN_SETTINGS_GLSL */