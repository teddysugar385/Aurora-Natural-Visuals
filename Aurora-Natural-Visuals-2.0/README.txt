AURORA NATURAL VISUALS 2.1.3
Official Vibrant Visuals resource pack for Bedrock 1.26.50+ / 26.x.

WHAT IS NEW IN 2.1.2
- Fixed two false positives in the shipped validator: shadows/, pbr/ and
  local_lighting/ carry no description.identifier in the documented schema, and
  a 1x1 RGBA MERS .tga is 48 bytes (18 header + 4 pixels + 26 footer), which the
  old blanket 64-byte minimum rejected. Both are now correct.
- Every push that changes the pack publishes a GitHub Release tagged
  v<version> carrying Aurora-Natural-Visuals-<version>.mcpack and the same
  archive as .zip. Nothing is built by hand any more.

WHAT IS NEW IN 2.1.3 (visible-bug pass - see RESEARCH.md section 8)
- Sky no longer washes out. The horizon blend band was reaching 95% of the sky, which
  painted the whole dome in horizon haze and swallowed the sun; it now stops at 45% by
  day and reaches 78% only at sunrise/sunset.
- sun_glare_shape peaked at MIDNIGHT (7.0) and was lowest at sunset (1.6). Inverted; it
  now peaks at sunrise/sunset, where a sun glare belongs.
- The bundled sun_vv.png was a broken ring with a dark band where the disc belongs.
  Removed, so Vibrant Visuals falls back to the vanilla sun.
- Underwater: water volumetric density was 0.20-0.24 per block, about 13% visibility at
  10 blocks - a blue wall. Now 0.06 across all 49 water-bearing fog files.
- Flicker fix: every fog's transition_fog started at fog_end 0.01 (one centimetre of
  visibility) and re-triggered on each biome or water change, which is the "shader
  turning itself off and on" symptom. The initial fog now matches the target.
- Reflections: the cubemap had directional_light_contribution 0.0, so sunlight never
  reached image-based reflections. Now 0.55, with atmospheric scattering enabled.
- Removed the legacy biomes_client.json, which duplicated every biome's fog definition
  alongside biomes/*.client_biome.json.

WHAT IS NEW IN 2.0
- Fixed subpacks/ directory structure so all 4 quality tiers load properly in Bedrock.
- Pre-baked 164 heightmaps into tile-seamless Scharr tangent normals + Toksvig TAAU variance roughness.
- Procedural 6-face Aurora Borealis + Milky Way night skybox cubemap (zero runtime shader cost).
- Calibrated ACES Filmic tone mapping with subtle OLED shadow lift & 13 differentiated Overworld biomes.
- Fixed 49 collapsed volumetric fog height gradients + 14 zero-density biome fogs + repaired dappled_forest & mangrove_swamp biome refs.
- Fixed dielectric MERS metalness bugs (grass, water, wood, coal, amethyst, quartz, crying obsidian) + chroma-masked glowing ores.

WHAT IS NEW IN 2.1 (TAAU / thermal pass - see RESEARCH.md)
- Local light palette consolidated from ~45 unique colours to 12, and the 60 FPS tier no
  longer inherits 10 dynamic point lights: it keeps 6 hero emitters and demotes the rest
  to static lights. Microsoft documents point lights as the most expensive light class.
- Missing emitters added (enchanting table, amethyst buds and cluster, brewing stand, cave
  vines with berries, firefly bush, ender chest, portal, froglight families).
- Redundant per-subpack local_lighting copies removed so every tier inherits one file.
- tools/ now holds the validator, the .mcpack builder and the NSS texture pipeline that
  NOTICE.md has been referring to since 1.0.1 but which was never shipped.
- .github/workflows/aurora-ci.yml validates, self-tests and packages the pack on every push.

INSTALL FROM THE RELEASE (no terminal needed)
1. Open github.com/teddysugar385/Test/releases and pick the newest v* release.
2. Download Aurora-Natural-Visuals-<version>.mcpack and open it: Minecraft
   imports the pack, then activate it under Settings > Global Resources and
   choose a subpack.
3. The .zip is the same archive for anyone who prefers to unzip it into
   com.mojang/resource_packs/ by hand. Do not install both.

RECOMMENDED VIDEO SETTINGS ON IPHONE 13 PRO MAX (60 FPS LOCK)
1. Subpack: "iPhone 13 Pro Max - Locked 60 FPS"
2. Graphics Mode: Vibrant Visuals | Render Distance: 8-10 chunks
3. Reflections: Medium | Shadows: Low/Medium | Volumetric Fog: Medium
   (Volumetric Fog: Off or Low removes the god-rays completely - the shafts are a
   volumetric-fog feature, not a separate one. Use Medium and accept the cost.)
4. Upscaling: TAAU at 66-75% resolution (not Bilinear; see RESEARCH.md for why)
5. Block Light Quality: Standard unless the scene is dark - point lights are the
   single most expensive light class in Vibrant Visuals.

TOOLS (Python 3.8+; numpy and Pillow only for the texture pipeline)
  python tools/validate_pack.py            # schema floors, cross-references, budget report
  python tools/build_mcpack.py --verify    # deterministic .mcpack in dist/
  python tools/nss_texture_pipeline.py --selftest
  python tools/nss_texture_pipeline.py analyze textures/blocks --out build/nss-report.md

On iPhone there is no terminal: push the repo and let GitHub Actions build the .mcpack
for you, then download it from the run's Artifacts.
