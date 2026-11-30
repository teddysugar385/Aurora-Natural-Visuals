AURORA NATURAL VISUALS 2.0
Official Vibrant Visuals resource pack for Bedrock 1.26.50+ / 26.x.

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

RECOMMENDED VIDEO SETTINGS ON IPHONE 13 PRO MAX (60 FPS LOCK)
1. Subpack: "iPhone 13 Pro Max - Locked 60 FPS"
2. Graphics Mode: Vibrant Visuals | Render Distance: 8-10 chunks
3. Reflections: Medium | Shadows: Low/Medium | Volumetric Fog: Low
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
