# Aurora Natural Visuals — research notes and upgrade log

Everything below comes from three places: the official Vibrant Visuals documentation on
Microsoft Learn, the reference packs shipped in this repository (PrizmaVisuals 1.3.10,
Poggy's Luminous Dreams, and the ImmersiveVFX NeoForge mod), and a line-by-line audit of
this pack. Where something could not be verified it says so instead of guessing.

---

## 1. What Vibrant Visuals is, and what it refuses to be

Vibrant Visuals is a **data-driven** renderer. A resource pack can describe light,
atmosphere, water, shadows and materials, but it cannot ship shader code. There is no HLSL,
GLSL, compute or upscaler hook anywhere in the pack format, on any platform, iOS included.
The engine's real renderer lives under `Content/data/renderer` and contains `.bin` material
files and tone-mapping curves that packs cannot address.

What the player — not the pack — controls:

| Control | Where it lives | Effect |
| --- | --- | --- |
| Upscaling mode | Video settings | `TAAU` (multi-frame reconstruction) or `Bilinear` (stretch) |
| Resolution | Video settings | Auto / 33 / 50 / 66 / 75 / Native % |
| Volumetric Fog Quality | Video settings | Off → Ultra; the usual FPS bottleneck |
| Shadow Quality | Video settings | Low → Ultra (resolution only; JSON sets style) |
| Block Light Quality | Video settings | Standard / Volumetric / Point Lights tiers |
| Render distance | Video settings | 2–12 chunks on iOS/Android, 8–48 on Windows |

What the pack controls: `shadows/global.json`, `water/`, `atmospherics/`, `lighting/`,
`color_grading/`, `cubemaps/`, `local_lighting/`, `fogs/`, `pbr/`, `biomes/`, and the
texture sets.

**Consequence:** on an iPhone 13 Pro Max, the *only* way a pack can make the picture
sharper and more stable at a lower render scale is to change the data the upscaler is fed.

---

## 2. "Something like DLSS 5" — what is actually achievable

DLSS is a temporal neural upscaler: it renders low, reconstructs high, using motion vectors
and a network trained to hallucinate plausible detail. None of that is reachable from a
JSON pack. What *is* reachable is the reason DLSS looks good in the first place: **the input
is temporally stable**. TAAU already exists in this game; a pack's job is to stop feeding it
noise.

Four levers, all authoring-time, all free at runtime:

1. **Toksvig roughness.** A normal map that is minified loses its energy: opposing normals
   inside one pixel footprint average to a shorter vector, so the highlight shrinks and
   starts to sparkle frame to frame. Toksvig's fix is to widen the roughness in proportion
   to that variance. Baking it into the MERS roughness channel (B) makes distant blocks sit
   still under TAAU instead of crawling.
2. **Band-limited minification.** Colour maps minified in sRGB or with a nearest filter
   alias. Averaging in *linear* light is the only correct filter, and doing it at authoring
   time removes detail the reconstruction cannot resolve anyway.
3. **Bake the sharpening.** A clamped, contrast-adaptive unsharp pass (the idea behind AMD's
   CAS) survives a 66–75 % render scale the way a post-process sharpener would, but costs
   nothing per frame — and because it never pushes a channel past its neighbourhood
   min/max, it does not ring.
4. **A number to optimise.** `tools/nss_texture_pipeline.py analyze` scores every set on
   high-frequency energy (detail) and normal-map variance (shimmer), and combines them into
   a 0–100 **stability index**. That turns "looks fine to me" into a loop with a target.

This is what `tools/nss_texture_pipeline.py` implements (`toksvig`, `sharpen`, `downscale`,
`analyze`, plus `--selftest` with deterministic assertions so CI can prove the maths).

Honest limitation: NSS is an authoring pipeline, not a runtime upscaler. It makes the
game's own TAAU behave, which is the closest a data-only pack gets.

---

## 3. How the reference packs compare

| | Aurora 2.0 | PrizmaVisuals 1.3.10 | Poggy's Luminous Dreams | ImmersiveVFX 2.3.3 (Java) |
| --- | --- | --- | --- | --- |
| Platform | Bedrock VV | Bedrock VV | Bedrock VV | NeoForge (Java) |
| Approach | Per-biome lighting/atmosphere/water + 164 PBR texture sets | Per-biome fog/atmosphere, few texture sets | Heightmaps + biome fog + colour grading | Reimplemented Bedrock particle engine + mixins |
| Tiers | 4 subpacks | 3 subpacks (heightmap / normal / none) | 4 subpacks | Client settings enums |
| Shadows | `soft_shadows`, plus a `blocky_shadows`/`texel_size 16` tier | `soft_shadows`, `texel_size 1024` | not overridden | own shadow-mode enum |
| Point lights | `local_lighting`, ~45 unique colours (now 12) | `point_lights/global.json` — **deprecated schema** | same file, embedded in `lighting` | n/a |
| Tone mapping | ACES | ACES | ACES | own grading enum |
| Notable idea worth stealing | — | heightmap and normal variants of the same pack | emissive desaturation 0, minimal fog schema | budgeted spawners + compiled effects |

Concrete observations, not opinions:

* **Prizma still ships `point_lights/global.json`.** That schema was renamed to
  `local_lighting/local_lighting.json` at 1.21.120 and the old file was removed in later
  previews, so on current builds Prizma's 60 hand-picked light colours are very likely
  ignored. This pack already uses the current file — do not copy Prizma here.
* **Prizma's `texel_size: 1024`** with soft shadows asks for a 1024-texel shadow map
  footprint. Aurora's mobile tier uses `blocky_shadows` at `texel_size 16`, which is the
  documented default and far cheaper.
* **Poggy's `lighting/global.json` uses the pre-1.21.40 shape**: no
  `minecraft:lighting_settings` wrapper, and 4-component RGBA colours. Sun/moon colours
  became RGB in 1.21.60. Treat that file as historical reference only.
* **Poggy's `fogs/*.json`** are tiny and do one thing well: volumetric `air` density plus a
  `cloud` medium. The `cloud` / `weather` media keys are *not* in the schema we verified, so
  this pack does not use them.
* **Prizma's `blocks.json`** only remaps the chiselled bookshelf faces — a reminder that
  `blocks.json` is for geometry/texture binding, not lighting.

### What the Java mod actually does

ImmersiveVFX is not a shader mod. Its 315 classes include `bedrock/ParticleSystem`,
`ParticleDef`, `EffectCompiler`, `FastParticles`, `Curve` and `VarMap` — a **re-implementation
of Bedrock's particle JSON runtime in Java** — plus `client/AmbientDirector`, a rule engine
(`Rule`, `Condition`, `Placement`, `Time`, `Visuals`) that decides which effect runs from
biome, time of day and weather. `VfxSettings` exposes enums for `ParticleRate`,
`ParticleStyle`, `ShadowResolution`, `ShadowMode`, `ReflectionQuality`, `FogMode`,
`GradingMode`, `SkyMode`, `CloudRendering` and `WaterColors`.

Why it holds high FPS *and* high quality: it adds no render passes. Effects are compiled once
into a fast quad renderer, spawning is budgeted per rule (`when`/`rebuild` in
`assets/immersivevfx/ambient/*.json`), each `*_before.json` variant lets it defer to another
pack, and every expensive dimension has a user-facing quality enum. The lesson for a JSON
pack is the same shape: **budget the emitters, and give the player a downgrade switch** —
which is exactly what this pack's tiers and `local_lighting` palette now do.

---

## 4. Bugs found in Aurora 2.0

Severity: **A** = wrong on screen or a dropped feature, **B** = wasted work or a documented
violation, **C** = cosmetic.

| # | Sev | Where | Finding | Status |
| --- | --- | --- | --- | --- |
| 1 | A | `local_lighting/local_lighting.json` | ~45 unique light colours and 10 dynamic point lights in **every** tier, including "iPhone 13 Pro Max — Locked 60 FPS". Point lights are the one light class Microsoft explicitly calls "considerably more resource-intensive", and reusing colours is documented as the cheaper pattern. | **Fixed**: root is now 12 colours / 10 point lights; the phone tier is 8 colours / 6 point lights and demotes candle, copper torch, copper lantern and sea pickle to static lights. |
| 2 | A | `local_lighting` | Missing emitters present in the reference packs: enchanting table, amethyst cluster and buds, brewing stand, cave vines with berries, firefly bush, ender chest, portal, froglight families. They rendered with default colours. | **Fixed**: added as `static_light` (cheap) with palette colours. |
| 3 | A | `textures/blocks/amethyst_block.texture_set.json` | Declares `metalness_emissive_roughness_subsurface` as a **uniform array** `[0, 0, 26, 140]`, and there is no `amethyst_block_mers.tga` in the pack. Microsoft documents MERS as an image layer; an invalid set is logged as `CONTENT_ERROR` and the whole set — colour included — is dropped. | **Not changed** (a real MERS image is needed, and images cannot be authored here). The validator now flags uniform MER/MERS and missing layers, so this shows up in CI. |
| 4 | B | 4 × `local_lighting/local_lighting.json` | The same 205-line file was duplicated into all four subpacks, so fixing the root changed nothing. | **Fixed**: the balanced, cinematic and ultra copies are deleted; they now inherit the root. Only the phone tier keeps an override. |
| 5 | B | `NOTICE.md` | Advertised "Original project code includes the static validator and build script" — neither existed in the repository. | **Fixed**: `tools/validate_pack.py` and `tools/build_mcpack.py`. |
| 6 | C | `fogs/mega_spruse_taiga_mutated_fog_setting.json` | Filename misspells "spruce"; the identifier inside is correct, so it works. | Left alone (renaming a file that already resolves buys nothing). |
| 7 | C | `fogs/` | Four fogs are defined but never referenced by a biome: `powder_snow`, `mesa_mutated`, `mega_spruce_taiga`, `mega_taiga_mutated`. | Reported as a warning by the validator; the matching biomes do not exist in Bedrock under those names, so nothing was guessed. |
| 8 | C | `subpacks/iphone_60fps_lock` only | Only the phone tier ships `flipbook_textures.json`. The other tiers animate fire, water and lava at full rate. | Intentional for cinematic/ultra; documented in `README.txt`. |

Verified *correct* (no action): the caustics sheet (`textures/misc/aurora_caustics.png` is
64×1024 = 16 square frames stacked vertically, and is declared in `textures_list.json`); the
six-face cubemap under `textures/environment/overworld_cubemap/`; every `fog_identifier`,
`atmosphere_identifier`, `color_grading_identifier`, `lighting_identifier` and
`water_identifier` in `biomes/*.client_biome.json` resolving to a real identifier; the
`format_version` floors of every schema; and the `pbr` capability with
`min_engine_version [1,26,50]`.

---

## 5. Things deliberately *not* changed

* **Tone-mapping operator.** Learn says the filmic operators (`aces`, `hable`) cost more than
  the non-filmic ones, and that the operator must be identical across every file of a pack.
  A cheaper phone tier therefore has to override all 14 colour-grading files at once. Doing
  that on a guess risks a visible regression for an unmeasured gain, so it stays a queued
  experiment (§7).
* **`amethyst_block`'s uniform MERS** — see bug 3.
* **Water octaves.** The phone tier runs 3, balanced 5, cinematic 8, ultra 14, all inside the
  documented 1–30 range, and the manifest text already advertises those numbers.
* **Legacy `biomes_client.json`.** It duplicates the fog mapping of `biomes/`, but it also
  covers biomes that have no `client_biome` file, so removing it would lose coverage.

---

## 6. What 60 FPS means on an iPhone 13 Pro Max

No first-party FPS number exists for Vibrant Visuals on iPhone; the only published figures
are for Switch and Windows. What is documented is that the cost concentrates in volumetric
fog, shadow quality, reflections and point lights, and that iOS renders at 2–12 chunks with
three device-memory tiers chosen by the engine.

Practical budget, given the pack can only influence part of it:

| Lever | Controlled by | Recommended | Why |
| --- | --- | --- | --- |
| Render distance | player | 8–10 chunks | halving chunks cuts geometry and shadow casters |
| Upscaling | player | **TAAU at 66–75 %** | Bilinear at 75 % is cheaper but mushy; TAAU reconstructs |
| Volumetric fog | player | Low | the single biggest reported FPS lever |
| Shadows | player | Low/Medium | JSON only picks blocky vs soft |
| Block lights | player | Standard, unless dark | point lights are "considerably more resource-intensive" |
| Waves / caustics / point lights / heightmaps | **pack** | phone tier: 3 octaves, caustics off, 6 point lights, normal maps | this is what the tier system now does |
| Thermal ceiling | iOS | — | a sustained 60 FPS budget is roughly half the burst budget; the tier system is what keeps the *sustained* number |

---

## 7. The loop (this is how the pack keeps getting better)

```
1. python tools/validate_pack.py              -> 0 errors, warnings triaged
2. python tools/nss_texture_pipeline.py analyze textures/blocks
                                              -> stability index per texture set
3. take the worst offenders, run:
     nss_texture_pipeline.py toksvig <color> --normal X_normal.png --mers X_mers.tga
     nss_texture_pipeline.py sharpen X.png
   re-run step 2; the index must rise
4. python tools/build_mcpack.py --verify      -> dist/*.mcpack
5. install on device, walk a fixed route at a fixed time of day, record FPS and
   the settings screen, note any shimmer or popping
6. if the phone tier still drops frames, spend the budget in this order:
   caustics -> waves octaves -> point lights -> volumetric density -> shadow style
7. write the number down here, then go back to step 1
```

Steps 1–4 run in CI (`.github/workflows/aurora-ci.yml`) so a push produces a validated,
packaged `.mcpack` you can download from the run's artifacts — which is what replaces a
terminal on the phone.

### Queued experiments (not yet done, in priority order)

1. **Non-filmic tone mapping for the phone tier** — override all 14 colour-grading files
   with `reinhard` and re-balance contrast/gain, then A/B against ACES on device.
2. **A real MERS image for `amethyst_block`** (and any other uniform-valued set the validator
   reports), so the set stops risking `CONTENT_ERROR`.
3. **Weather volumetric density** in one fog file (Prizma's approach) — needs verification
   that the `weather`/`cloud` media keys are accepted at 1.26.x before shipping.
4. **Per-biome `biome_water_color_contribution`** tuning, now that 1.26.0 exposes it.
5. **Heightmap tier review** — heightmaps are documented as less efficient and harder to
   represent than normals; the ultra tier is the only one using them, which is correct, but
   the claim deserves a device comparison.

---

## 8. The visible-bug pass (2.1.3)

Symptoms reported from device screenshots: no sun, washed-out sky, no visible god-rays,
no reflections, an opaque blue wall underwater, and the shader appearing to switch itself
off and on.

| # | Sev | Finding | Fix |
| --- | --- | --- | --- |
| 1 | A | `textures/environment/sun_vv.png` — the file that Vibrant Visuals actually draws the sun from — was a **ring with a dark band across the disc**. Vanilla ships a 165-byte soft disc; this project shipped a 769-byte torus. That is why there is no sun. | Removed the override so the vanilla sun returns; pruned it from `textures_list.json`. |
| 2 | A | `atmospherics` `horizon_blend_stops.start` reached **0.95** at the sunrise/sunset shoulders and 0.82 at noon. The stop is the fraction of the sky the horizon→zenith gradient covers, so 0.82-0.95 paints the entire dome in bright horizon haze. | Default atmosphere now stops at 0.45 by day, 0.78 at sunrise/sunset, with `mie_start` and `max` pulled down to match. |
| 3 | A | `sun_glare_shape` peaked at **7.0 at midnight** and hit its minimum of 1.6 at sunset — an inverted curve. | Re-keyed to peak at sunrise/sunset (4.2) and fall to 1.2-1.6 at noon and midnight. |
| 4 | A | Water volumetric `max_density` was **0.24** (0.20 in the oceans) per block: `e^(-0.24·10) = 9 %` transmittance at ten blocks. That is the blue wall in the underwater screenshot. | 0.06 in all 49 water-bearing fog files, which is ~55 % at ten blocks. |
| 5 | A | Every fog's `transition_fog.init_fog.fog_end` was **0.01** — one centimetre of visibility — and it re-arms every time the fog state re-starts, i.e. on every biome change and every dive. That is the "shaders disable and enable subsequently" symptom, and it is also why a fresh dive is fully opaque. | `init_fog.fog_end` now matches the target distance (60) in all 79 fogs, so the transition is a no-op instead of a blackout. |
| 6 | A | `cubemaps/aurora_night_cubemap.json` had `directional_light_contribution: 0.0`. With `sky_light_contribution: 0.18` as well, image-based reflections received almost no light at all. | `directional_light_contribution: 0.55` (sunlight only, so night is untouched) and `affected_by_atmospheric_scattering: true`. |
| 7 | B | Legacy `biomes_client.json` shipped **alongside** the 89 `biomes/*.client_biome.json` files, defining the same fog twice in two schemas. Whichever the engine prefers, the duplicate is a maintenance trap and a plausible source of state flicker. | Deleted; the `biomes/` files are the authoritative definition. |

Not fixable from JSON, worth knowing: god-rays are a **volumetric fog** feature. Setting
Volumetric Fog to Off or Low removes them entirely, no matter what the pack says. The
README now recommends Medium and says why.

Still open (needs a device, not a guess): whether the 75 texture sets that pass a MERS
*uniform array* instead of an image are accepted or dropped with `CONTENT_ERROR`; and
whether the ~150 MB pack size causes the renderer to fall back under memory pressure on a
6 GB phone. Both are measured, not inferred, in the next pass.

* Microsoft Learn, *Vibrant Visuals* — `vibrantvisuals/` hub plus `watercustomization`,
  `shadowscustomization`, `lightingcustomization`, `atmosphericscustomization`,
  `cubemapcustomization`, `keyframejsonsyntax`, `vvresourcepacks`, `pbroverview`,
  `biomecustomization`; and `texturesetsreference/…/texturesetsintroduction`.
* Minecraft Wiki — *Vibrant Visuals*, *Vibrant Visuals/Configurations*, *Settings*.
* r/Minecraft *Vibrant Visuals troubleshooting* and *performance discussion* threads;
  r/MinecraftSwitch beta settings thread.
* Local pack sources: `PrizmaVisuals 1.3.10 2/`, `Poggys-Luminous-Dreams-Shader-MCPE-26.30plus/`,
  `ImmersiveVFX-2.3.3-neoforge/` (decompiled resources, `META-INF`, class listing).
