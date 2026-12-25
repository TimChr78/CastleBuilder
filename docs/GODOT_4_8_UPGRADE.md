# Godot 4.8 upgrade, audit and plan

Status: 2026-12-24. Engine on the dev PC: `4.8.stable.arch_linux.6b1d9928d`. GPU: Radeon RX 6600 (Navi 23).
Baseline captures: `docs/lookdev/shots/48_00_baseline` (Bohus, 1280x720, 4.8, before any change).

## 1. What Godot 4.8 brings that matters here

Checked against the release notes, the 4.8 migration guide and the 4.8 binary's own class reference (`godot --doctool`).

| 4.8 feature | API | Relevance to Keepwright |
|---|---|---|
| Multi-bounce AO (Forward+) | `rendering/lights_and_shadows/multi_bounce_occlusion/enabled` (on only for *new* projects) | **High.** Pale granite/limestone under strong SSAO (intensity 1.55, power 1.45) goes muddy in creases. Multi-bounce keeps bright stone bright. |
| Directional contact shadows (Forward+) | `rendering/lights_and_shadows/contact_shadow/{enabled,shadow_length,surface_thickness}`, `Light3D.shadow_contact_shadows_allow`, `Light3D.shadow_contact_shadows_blur` | **High.** Grounds grass, heath, ivy, rubble and boulders. They don't need to cast into the 4-split shadow map, and sub-texel masonry joints get contact hardening. Screen-space casting works for objects with Cast Shadow off. |
| Non-volumetric fog in sky reflections | behaviour change, no API | **Medium.** Depth fog now tints sky reflections, so the river and lake pick up the horizon haze. Verify the water look; no code change expected. |
| Texture mip streaming (experimental) | `rendering/textures/streaming/*`, "Texture2D Streamed" importer, `STREAMING_LOD` in shaders | **Low for now.** Material textures are about 170 MB. The docs say projects that fit in VRAM should leave it off. The masonry, terrain and cliff shaders sample world-space/triplanar UVs and would need `STREAMING_LOD`. Revisit when material sets grow past about 500 MB. |
| Preserve alpha-test coverage on import | importer `mipmaps/preserve_alpha_test_coverage`, `mipmaps/alpha_test_threshold` | **Medium.** Foliage cards and grass tufts thin out at distance. This needs the textures to go through the importer, not `Image.load_from_file` (see A3). |
| Trail3D node | `Trail3D` | Low. Later option for swallows, crane rope sway or banner trails. Not planned. |
| Deterministic shader hashes / shader baker | export-time | Relevant once export presets exist (D3). |
| GDShader bool→numeric | none | No impact. |
| Breaking: inner-class self-inheritance, `Node3D._enter_world`, `ClassDB.can_instantiate`, `Image.compress` args | none | Grepped: **not used**. |
| GDExtension: no superclass-shadowing members | none | `keep-gd` loads cleanly on 4.8 (gdext 0.5.6, `api-4-7`; no `api-4-8` feature published yet; forward compatible). |

Tests: `godot --headless --path game --script res://tests/run.gd` passes on 4.8 unchanged (EXIT 0).

## 2. Critical audit

### 2.1 Performance (measured: `game/tools/render_profile.gd`, overview shot)

| Finding | Evidence | Severity |
|---|---|---|
| **21.6 M triangles per frame** against the architecture's 2 M budget (§5.2); 35.5 M on the close-wall shot | 858 draws, 15.3 ms at 720p | Critical |
| `Boulders`: **9.0 M tris** from one MultiMesh of the 12.4k-tri Poly Haven rock_09, **no LODs** | rock is rebuilt as a fresh `ArrayMesh` from `surface_get_arrays`, which drops LODs; one map-wide MultiMesh means LOD is chosen from the nearest instance anyway; casts shadows into 4 cascades | Critical |
| Trees (`Pines`, `Broadleaf`, `Birches`): **9.5 M tris** | ~3k-tri GLBs loaded at runtime via `GLTFDocument` (bypassing importer LODs), map-wide MultiMeshes, all casting shadows | Critical |
| Texture memory **1.35 GB** (video 1.51 GB) | SDFGI alone holds 342 MB; material textures about 170 MB, all **uncompressed RGBA8** `ImageTexture`s with CPU-generated mips | High |
| Shadow rig fights itself every frame | `orbit_camera.update_shadow_splits()` retunes distance/normal bias, then `main._enforce_shadow_rig()` writes the site values back in the same `_process` | Medium |

### 2.2 Technical implementation

| Finding | Where | Severity |
|---|---|---|
| **Imported resources are bypassed.** Seven near-duplicate loaders read PNG/JPG/EXR/GLB with `Image.load_from_file` / `GLTFDocument.append_from_file`. Effects: no VRAM compression, no importer LODs, slow CPU mipmapping at startup, and **broken exports**. Godot warns at startup: *"Loaded resource as image file, this will not work on export"* | `procedural_textures.gd:145`, `main.gd:283,621,783`, `castle_life.gd:5623`, `environment_props.gd:2555,5899,5794,6166` | High |
| `.import` and `.uid` files are inconsistently tracked (some committed, 60+ untracked), so import settings aren't reproducible | git status | Medium |
| Licence check is broken: `tools/check_licences.py` fails (unknown kind `pbr_texture_set`, paths that are directories) | `assets-src/LICENCE_MANIFEST.json` entries 64–66 | Medium (rule 6) |
| The in-game credits are wrong: they say "no photogrammetry, scanned textures" but the game ships Poly Haven/ambientCG scans | `settings_panel.gd` `CREDITS_TEXT` | Medium |
| Site-specific branching is spread through core scripts: about 260 `bohus`/`trakai`/`site_id ==` branches in `environment_props.gd` (7.5k lines), `castle_life.gd` (6.6k), `main.gd` (4k), plus per-site booleans in shaders | | Medium (tech debt) |
| `masonry.gdshader` and `masonry_cutaway.gdshader` are 2.2k-line near-copies | | Medium |
| No graphics-quality settings: SDFGI, volumetric fog, SSIL and 4096 shadows are always on | `settings_panel.gd` | Medium |
| No `export_presets.cfg` and no export smoke test, so export breakage goes unnoticed | | Medium |

### 2.3 Assets (from the baseline captures)

| Finding | Shot | Severity |
|---|---|---|
| **Boulders read as a tiled carpet**: one rock mesh at near-uniform scale, dense regular spacing, bright green sprigs evenly sprinkled between them | 04_river, 03_overview | High |
| Trees read as uniform "lollipop" clones, with ruler-straight rows on the east bank | 03_overview, 04_river | High |
| Inner-range roofs show dark slots/voids at overview distance | 03_overview | Medium |
| Wall ivy is oversaturated flat green and reads as stickers | 01_close_wall | Medium |
| Horizon farmland is smeared low-frequency colour bands | 03_overview | Low |
| Mixed texel density: 2k slate set beside 1k sets, and three generator-made "self-made" 1k sets beside CC0 scans | `assets/textures/pbr` | Low |

## 3. Plan

Each step follows the look-dev rule: capture locked shots before and after, change one thing at a time, and run tests.

### Phase A: toolchain and hygiene (no intended visual change)
- **A1** Pin Godot 4.8 in `tools/versions.toml` and `project.godot` (`config/features`). Keep gdext 0.5.6/`api-4-7` until gdext publishes `api-4-8`.
- **A2** Track all `.uid` and `.import` files so import settings are part of the repo.
- **A3** One shared `TextureLoader` helper: imported resource first (VRAM-compressed, importer mips), raw file only as a dev fallback. Import presets: BPTC for albedo, BC5 (normal-map mode) for normals, mipmaps on, `detect_3d` off. Remove the duplicate loaders.
- **A4** Fix the licence manifest and the in-game credits text.

### Phase B: adopt the 4.8 renderer features
- **B1** Enable multi-bounce AO, then retune SSAO intensity down if stone looks too bright in creases.
- **B2** Enable directional contact shadows (project setting plus sun `shadow_contact_shadows_allow`, mild blur). Then stop small scatter (heath tufts, rubble, ivy, grass, wall-base grass) from casting into the cascaded shadow map.
- **B3** Verify fog-in-sky-reflection on river and lake water; retune water reflection tint if it washes out.
- **B4** Turn on preserve-alpha-test-coverage for foliage card and grass tuft textures, with the threshold matched to the shaders' `alpha_scissor`.
- **B5** Record the texture-streaming decision (off), with the revisit trigger.

### Phase C: performance back within budget
- **C1** Generate mesh LODs for boulders and trees (`ImporterMesh.generate_lods`) and split map-wide MultiMeshes into spatial cells, so LOD and culling work per cell. Shadow casting only for near cells or hero trees.
- **C2** Fix the shadow-rig fight: one owner for cascade parameters.
- **C3** Graphics quality presets in Settings (Low/Medium/High/Ultra): SDFGI, volumetric fog, SSIL, contact shadows, shadow atlas size, FSR 2.2/3D scaling.
- Target: overview < 4 M tris, < 900 draws, 1440p 60 fps on the RX 6600.

### Phase D: code health (incremental)
- **D1** Move per-site look parameters out of `main.gd`/`environment_props.gd`/`castle_life.gd` branches into data (a per-site look profile next to `sites/`). **Done 2026-12-25** for the look (terrain, water, shadow rig, sun, fog, ambient); prop placement and heraldry stay in code (see log).
- **D2** Shared `.gdshaderinc` for masonry and masonry_cutaway. **Done 2026-12-25** (see log).
- **D3** Linux/Windows `export_presets.cfg` plus a CI-able export smoke test that loads every asset through `ResourceLoader`. **Done 2026-12-25.** Linux and Windows release binary exports are verified; Windows is cross-compiled and run under Wine (see log).

### Phase E: assets
- **E1** Boulders: add 3–4 more CC0 rock scans (Poly Haven), wider scale distribution, clustered (Poisson + cluster) placement instead of uniform scatter, fewer bright sprigs. **Done 2026-12-25** (see log).
- **E2** Trees: more silhouette variety (age/scale classes), break row alignment, and cheaper far LOD/impostor cards for horizon belts. **Done 2026-12-25** for variety and row alignment; impostor cards measured and deferred (see log).
- **E3** Fix the dark inner-roof slots; desaturate and break up the ivy. **Done 2026-12-25** (see log).
- **E4** Normalise texel density (all wall sets at 2k, or all at 1k plus detail normals). **Done 2026-12-25** as a measured audit plus fixes to the real outliers (see log).

## 4. Progress log

### 2026-12-24: first implementation pass (branch `godot-4.8-upgrade`)

Done:
- **A1** Godot 4.8 pinned (`tools/versions.toml`, `project.godot`, README). gdext stays 0.5.6/`api-4-7`.
- **A3** `game/scripts/texture_loader.gd` replaces the 7 raw loaders. `tools/apply_texture_import_presets.py` sets BC7/BC6H/lossless-LUT presets on all 61 textures. The "will not work on export" warning is gone.
- **A4** Licence manifest fixed (expanded `pbr_texture_set` entries, listed 12 missing normal/roughness maps; `check_licences.py` passes, `docs/CREDITS.md` regenerated). In-game credits corrected: they now mention the Poly Haven scans and the AI-generated surface textures the policy allows.
- **B1** Multi-bounce AO on.
- **B2** Directional contact shadows on (length 2, sun blur 1.5); wall ivy and wall-base cobbles no longer cast into the cascades.
- **B4** Preserve-alpha-test-coverage on the 4 foliage/grass cards (thresholds match the shaders). Distant canopies are visibly fuller.
- **C1** `_with_lods()` (ImporterMesh LODs) on the CC0 rock, tree GLBs and cliff GLBs. `_cellify_layers()` splits map-wide MultiMeshes into 64 m cells. Fixed a copy-on-write `PackedInt32Array` bug found during this work. A test asserts no instances are lost; it only runs on a GPU, because the headless dummy renderer keeps no MultiMesh buffers.
- **C2** Removed the dead camera-reactive shadow retune; the per-site rig is the single owner.
- Tools: `render_profile.gd` (per-group cost, texture memory, effect toggles). Capture tools now disable vsync and sample 30 frames (vsync had quantised earlier timings to 16.7 ms).

Measured (1280x720, RX 6600, back-to-back against commit ec55f0c on the same 4.8 binary):

| Shot | Triangles before → after | Frame before → after |
|---|---|---|
| 01 close wall | 35.5 M → 3.3 M | 12.0 → 8.4 ms |
| 03 overview | 21.6 M → 2.8 M | 15.7 → 13.0 ms |
| 04 river | 21.4 M → 2.9 M | 16.1 → 12.6 ms |

Material textures: 168 MB → 50 MB. Total texture memory: 1355 → 1140 MB; SDFGI accounts for 342 MB of the remainder. Draw calls rose 860 → 1199 (cells × shadow passes), within the 2,000 budget. Contact shadows cost ~0.6 ms; multi-bounce AO is within noise.

B3 note: fog-in-sky-reflections is already active in every 4.8 capture. No 4.7 binary is installed for a before/after; river and lake water show no regression against the baseline.

Next up: C3 (quality presets, SDFGI as the first toggle), D3 (export preset + smoke test), E1/E2 (boulder and tree variety, placement), D1 (site look profiles), and moving GLBs to imported scenes (`load()`) instead of runtime `GLTFDocument`.

### 2026-12-24: C3 graphics quality presets

- `game/scripts/graphics_quality.gd`: Low/Medium/High/Ultra as pure data plus `apply_global()` (shadow atlas, soft-shadow filter, sun contact shadows, render scale) and `apply_environment()` (SDFGI, SSIL, volumetric fog, SDFGI-off ambient/fog fallback). `main._apply_graphics_quality()` re-runs the time-of-day look, so switching back to Ultra restores exact per-site values. Site code that force-enabled volumetric fog now respects the preset.
- Settings modal: "Graphics Quality" row, persisted in `user://settings.json`. Default is **Ultra** (the look-dev reference).
- Look-dev captures pin a preset (`lookdev_compare.py capture <label> --quality ultra`), so they never depend on a player's saved settings.
- `game/tools/quality_bench.gd`: in-process, interleaved preset benchmark using **GPU render time** (`viewport_get_measured_render_time_gpu`). Wall-clock timing across separate launches drifted by up to 8 ms on this RX 6600 as GPU clocks changed. `--features` prints the cost of each effect relative to Ultra.

Findings that shaped the presets (overview, 1600x900, GPU time):
- No single effect is expensive: SDFGI 0.4 ms, SSIL 0.4, contact shadows 0.6, glow 0.3, SSAO and volumetric fog under 0.1, 2048 shadows 0.3. The frame is **bound by per-pixel shading**, so render scale is the main lever.
- FSR 1 at 0.77 saves 5 ms and FSR 2 at 0.77 saves 3.9 ms. The presets use FSR 1: it's cheaper and adds no temporal ghosting on the construction animation.
- SDFGI is cheap in time but holds about 370 MB of VRAM, and Godot injects its light into the volumetric fog. A plain ambient multiplier barely moves the image (×8 gave +5%). The fallback that works: full sky ambient contribution at 4× energy plus fog ambient injection 1.0. With it, High matches Ultra's mean luminance within 1% on the overview, −5% on the winter overview and +6% on the close wall. Low has no volumetric veil, so snowy wide views read darker and crisper.

| Preset | Contents | Overview 1600x900 | Close 1600x900 | Overview 2560x1440 | Texture mem |
|---|---|---|---|---|---|
| Low | no SDFGI/SSIL/vol. fog/contact shadows, 2048 very-soft shadows, FSR 1 0.67 | 9.3 ms | 5.1 ms | 15.6 ms | 705 MB |
| Medium | + volumetric fog, 4096 shadows, FSR 1 0.77 | 11.3 ms | 6.1 ms | 19.5 ms | 778 MB |
| High | + SSIL, contact shadows, FSR 1 0.87 (now 0.80, see C4) | 14.3 ms | 8.1 ms | 26.1 ms | 828 MB |
| Ultra | + SDFGI, native resolution | 17.8 ms | 10.2 ms | 33.5 ms | 1206 MB |

**New top priority (C4):** the architecture target of 1440p at 60 fps on a mid-range PC is not met even on Low (15.6 ms). Effects are cheap, so the cost is per-pixel material shading: `masonry.gdshader` (2.2k lines, many per-site branches), `terrain.gdshader` (1.2k), the water shader's screen-space reflection march, and foliage overdraw. Next step: per-group GPU-time attribution in `render_profile.gd` (hide a group, read GPU time) to rank them, then simplify the worst shader paths with distance-based LOD branches.

### 2026-12-24: C4 shader performance

Attribution first: `render_profile.gd` now reports GPU ms saved per group and per shader, measuring the baseline next to each sample so clock drift doesn't bias rows. New `game/tools/shader_ab.gd` swaps one shader's code on every material that uses it and interleaves rounds, so variants are compared in one process (run-to-run spread under 0.1 ms).

**Finding:** the expensive shaders were bound by hash value noise, not by lighting. Making terrain's `fbm2` return a constant cut 7.25 of its 7.5 ms at 1440p. Each octave evaluated 4 hashes (8 for 3D) per pixel, and terrain ran about 135 fbm evaluations per pixel.

**Change:**
- `game/scripts/noise_lattice.gd` builds a deterministic 256x256 R8 white-noise texture at startup. There is no asset to license or import. It is bound to the `cb_noise_lattice` global shader uniform declared in `project.godot` and installed by `main._ready`.
- `value_noise2` now uses one `textureGather` for the four lattice corners and the same smoothstep interpolation in ALU, so 8-bit filter weights cause no banding. `value_noise3` uses two gathers: z slices are the 2D lattice offset by (37, 17). This applies to terrain, water, horizon_terrain, foliage, foliage_card, grass_blade, cliff_rock, copper_roof, masonry, masonry_cutaway and sky_clouds. The unused hash helpers were removed.
- A filtered single-tap variant measured only 0.3 ms faster than the gather version on terrain, so the gather version is kept for exact smoothness.
- Terrain `tri_noise` skips projections whose weight is under 0.03. The threshold is subtracted before renormalising, so the blend stays continuous. This saves 0.9 ms.
- High preset render scale went from 0.87 to 0.80. This saves 2.1 ms at 1440p and keeps contact shadows. The alternative, turning contact shadows off, saved 1.4 ms.

Per-shader GPU ms saved when hidden (overview, 2560x1364, Ultra): terrain went from 7.6 to 1.75, foliage from 4.3 to 2.7, water from 3.6 to 1.6, horizon_terrain from 0.9 to 0.5.

The look-dev captures (all 7 shots, Ultra) match before and after: mean colour within 1.5%, the same contrast, and the same patterns.

| Preset | Overview 2560x1440 before → after | Close 2560x1440 after |
|---|---|---|
| Low | 15.6 → 10.4 ms (96 fps) | 7.5 ms |
| Medium | 19.5 → 13.0 ms (77 fps) | 9.4 ms |
| High | 26.1 → 16.0 ms (62 fps) | 12.2 ms |
| Ultra | 33.5 → 23.3 ms (43 fps) | 17.9 ms |

**1440p at 60 fps is now met on High on the RX 6600.** The remaining Ultra cost is mostly fixed effects at 1440p: contact shadows 2.0 ms, SSIL 1.4, SDFGI 1.3, 4096 shadows 1.1, glow 0.8.

Next candidates:
- Foliage (2.7 ms: heath shrub overdraw; consider a cheaper distant branch).
- The water shader's custom 28-step SSR march (it could drop on Low/Medium through a quality uniform).
- `StandardMaterial3D` props (1.8 ms over 774 instances).

### 2026-12-25: C4 foliage and water

**Foliage** (`foliage.gdshader`):
- The leaf-cluster normal wobble cost 2.0 of the shader's 2.7 ms at 1440p. It was a forward difference over four full `fbm3` calls. Alpha-scissor foliage also runs its fragment shader in the depth/normal prepass for SSIL and SDFGI, so the normal code ran twice, while the albedo dapple (which looks similar) was nearly free.
- It is now an analytic gradient (`value_noise3_grad` / `fbm3_gradient`). The 0.09 m step had blurred the third octave into uncorrelated noise (correlation 0.007), so two octaves weighted (1.0, 0.85) reproduce the old bump RMS. This saves 1.5 ms.

**Water** (`water.gdshader`):
- The surface normal took forward differences of six domain-warped layers: 54 `fbm2` calls. They are now analytic (`warped_field_grad`), with the chain rule through the warp: 18 calls.
- To keep the old band limit, each octave's slope is weighted by 1/(1 + 0.4 s²), where s is the old step in lattice cells; that fit is within 1% of value-noise statistics up to s = 1.6. The base field uses the step stretched by the warp Jacobian.
- A NumPy port confirms slope RMS within 0.5% of the old normals for every layer. The remaining difference is the forward difference's half-step offset (2–4 cm).
- This saves 0.5 ms in the river shot. The custom SSR march costs 0.4 ms there and was left alone.

**Tools:**
- `shader_ab.gd` and `quality_bench.gd` gained the look-dev river camera (`--shot river`).
- `shader_ab.gd` refuses a variant that fails to compile, which would otherwise read as a large saving.

The look-dev captures are visually equivalent and their mean colour and contrast match to 0.1.

| Preset (2560x1440) | Overview | Close | River |
|---|---|---|---|
| Low | 9.4 ms (107 fps) | 7.5 ms | 8.7 ms |
| Medium | 11.8 ms (85 fps) | 9.3 ms | 10.9 ms |
| High | 14.7 ms (68 fps) | 12.2 ms | 13.3 ms |
| Ultra | 21.6 ms (46 fps) | 18.0 ms | 19.1 ms |

High now has about 2 ms of headroom under 16.7 ms on every look-dev camera.

### 2026-12-25: C4 StandardMaterial3D props: a profiler misattribution

The "StandardMaterial3D 1.76 ms" row was wrong. Every tree MultiMesh, plus the heath, ivy and shrub MultiMeshes, has a StandardMaterial3D trunk or stem on one surface and a `foliage` / `foliage_card` canopy on the other. `render_profile.gd` keyed each instance by surface 0 and hid whole instances, so canopy cost was booked as trunk cost. An interleaved category test confirmed it: hiding the "StandardMaterial3D" trees saved 1.6 ms, nearly all of it from pine and broadleaf canopies.

`render_profile.gd` now:
- **Material table:** costs each material by swapping its slots (instance override, surface override or mesh surface) for a vertex-culling material, so a multi-surface mesh is split correctly and shadow passes are included.
- **Noise floor:** prints a null-toggle noise floor first.
- **Options:** adds `--quality <preset>` and `--only <material>`, which gives per-object rows for one material.

Corrected table (overview, 2560x1364, High, noise floor 0.02 ms):

| Material | GPU ms when culled |
|---|---|
| terrain | 1.20 |
| water | 0.85 |
| horizon_terrain | 0.68 |
| foliage | 0.47 |
| foliage_card | 0.27 |
| grass_blade | 0.22 |
| cliff_rock | 0.12 |
| copper_roof | −0.03 |
| StandardMaterial3D (621 slots) | −0.13 |
| masonry_simple | −0.62 (culling it exposes terrain) |

No StandardMaterial3D object group is above the noise floor; the largest, window mullions, is 0.07 ms. **No StandardMaterial3D work is warranted.** At High, materials total about 3.7 ms of the 14.6 ms frame. The rest is fixed cost (shadows, SSIL, contact shadows, volumetric fog, post) that scales with render resolution.

### 2026-12-25: shader_ab bias fix; horizon_terrain left as is

- **shader_ab bias:** timing a material's original Shader resource against fresh `Shader.new()` objects showed a constant ~0.1 ms bias for byte-identical code; the shipped slot looked slower. A is now rebuilt from the shipped file like the variants, and an identical copy now reads −0.01 ms. Earlier small shader_ab deltas were about 0.1 ms optimistic. Corrected: water analytic normals −0.17 ms overview / −0.38 ms river; foliage analytic bump −1.4 ms; terrain `tri_noise` skip −0.8 ms. The quality_bench whole-frame numbers were not affected.
- **horizon_terrain** (0.68 ms at High): upper bounds were Voronoi ~0.23 ms and all fbm ~0.54 ms. Two output-identical changes measured as noise, so the shader is unchanged:
  - hashing the Voronoi cell ID only for the winning cell: −0.01 ms;
  - skipping fbm for fields faded to their mean: −0.04 ms. The overview's horizon pixels are rarely fully faded.

C4 has reached diminishing returns. The remaining per-material costs at High are each under about 1 ms, and the frame is dominated by fixed effect costs.

### 2026-12-25: D2 shared masonry body; dollhouse cutaway fixes

- **Audit finding:** `masonry.gdshader` (2,205 lines) was no longer rendered. Castle walls have used `masonry_simple.gdshader` since an earlier step, and `MASONRY_SHADER` was preloaded but unused. The dollhouse cutaway still swapped walls to `masonry_cutaway.gdshader`, a drifted copy of the dead shader using default parameters, so slicing the castle changed its look (warm brown walls instead of grey granite).
- **Shared body:** the castle shading now lives in `shaders/masonry_simple.gdshaderinc`.
  - `masonry_simple.gdshader` is `cull_back` plus the include: the hot path, with no discard, so early-Z holds.
  - `masonry_cutaway.gdshader` is `cull_disabled` plus `#define MASONRY_CUTAWAY` plus the include. The define adds the clip plane and the rubble-core tint on cut and back faces.
  - The cutaway material is a duplicate of the live masonry material, so it carries every parameter.
  - `masonry.gdshader` is deleted.
  - Tests check that every `discard` sits inside the define, that both passes expose the hot-path uniforms, and that duplicated parameters survive the shader swap.
- **Cut-height bug** (pre-existing): on Bohus the horizontal cut landed at 5.98 m, below the whole castle (wall foot at 13.2 m), so the dollhouse showed an empty plateau. Cause: `debug_hud.set_cutaway_range()` assigned `min_value`, and Godot re-snapped the slider value to the step grid and emitted `value_changed`, which overrode main's 18.7 m default. The HUD now blocks signals while re-ranging. The test suite gained a deferred in-tree phase for this check, because Range only emits inside a live tree; the test fails without the fix.
- The normal view is unchanged (mean difference under 1/255).

### 2026-12-25: D3 export presets and smoke test; GLBs load as imported scenes

- **Export presets:** `game/export_presets.cfg` adds Linux and Windows x86_64 presets: BPTC/S3TC textures, `tools/*` and `tests/*` excluded, output under `build/` (gitignored). It was previously gitignored as a Godot 3 habit; Godot 4 keeps signing credentials in `.godot/export_credentials.cfg`, so the presets file is now tracked.
- **Load-all test:** `game/tools/resource_smoke.gd` loads every scene, script, shader, include and imported asset (116 resources) through `ResourceLoader`. It fails on load errors, scripts that don't compile, shaders with uniforms that don't compile, and scenes that can't be instantiated. A planted broken script and broken shader were both caught.
- **Driver:** `tools/export_smoke.py` runs import, the load-all test, and `--export-pack` for every preset. That validates presets, filters and resource conversion without export templates. Both PCKs build (75 MB).
- **Export blocker fixed:** `environment_props.gd` parsed the tree, cliff and CC0 rock models at runtime with `GLTFDocument` from the source `.glb`/`.gltf`, behind a `FileAccess.file_exists("res://…")` guard. Exported PCKs contain only the imported scenes, so in a real build every tree, cliff and scanned boulder would have silently vanished. `_instantiate_model()` now loads the imported `PackedScene` through `ResourceLoader` and keeps the GLTFDocument parse only as the fresh-checkout fallback. Look-dev captures are unchanged: identical means, with per-pixel differences only from the animated grass.
- **Not verified here:** full binary exports (`--export-release`), which need the 4.8 export templates. That includes whether the GDExtension library, referenced as `res://../core/target/release/libkeep_gd.so` outside the project folder, is copied next to the binary. (Fixed below: the library now lives in `res://bin/`.) Next step once templates are installed: export Linux release and run the binary headless for a few hundred frames.

### 2026-12-25: Rock scan ARM maps at 512, matte roughness, AO from ARM

- **Found while halving:** close-ups showed the scanned rocks with a silvery, crumpled-foil sheen. The material was correct (metallic 0, roughness × ARM green), but the source roughness was not. `rock_07`'s ARM green averages 0.30 (range 0.25–0.35) and `rock_09`'s 0.51: wet or polished captures. The Namaqualand and boulder_01 scans sit at 0.78–0.87. Forcing roughness to 0.85 alone removed the sheen, which confirmed the cause. `rock_09` also feeds the wall-base cobbles.
- **Fix:** `build_cc0_rock_mesh()` now drops the ARM roughness and metallic bindings, uses `ROCK_SCAN_ROUGHNESS = 0.85` (dry lichened granite), and binds the ARM red channel as ambient occlusion (`ao_enabled`; it was off before, so the AO data was unused). The five bakes were regenerated. `_check_rock_scans` now fails if a scan material samples ARM roughness or loses its AO.
- **Halved:** with ARM feeding only AO, `tools/apply_texture_import_presets.py` gained `SIZE_LIMITS`, which caps the rock scans' `_arm_` imports at 512 px through `process/size_limit`. The 1k source JPGs are unchanged, so the cap is one line to revert. Each imported ARM went from 1.4 MB to 0.35 MB BPTC. The PCK went from 103.0 to 98.0 MB.
- **Verified:** close-ups of two Bohus boulder groups before, with roughness forced, and after: matte stone, crevice detail kept, and the rest of each frame unchanged. Tests pass; `export_smoke --full` passes on Linux natively and on Windows under Wine.

### 2026-12-25: Windows cross-compile of keep-gd

- **Toolchain:** Arch's `rust` package ships no Windows standard library, so the Windows target comes from a user-local rustup: `~/.rustup`, toolchain 1.100.1 (the same compiler as the system Rust), `--profile minimal`, target `x86_64-pc-windows-gnu`. It was installed with `--no-modify-path`, so PATH and the system `rust` package are untouched. The linker is pacman's `mingw-w64-gcc`. `tools/versions.toml` now pins rust 1.100.1, which `build_core.py` reads for the toolchain.
- **Build:** `python3 tools/build_core.py --windows [--release|--all]` cross-compiles into `core/target/cross/` (separate from the host build, so the two don't invalidate each other) and stages `game/bin/keep_gd.windows.{debug,release}.x86_64.dll`. The release DLL is 5.8 MB and imports only Windows system DLLs (UCRT, kernel32, ws2_32, bcrypt, advapi32, ntdll), so no mingw runtime DLLs need to ship.
- **Verified:** `--export-release Windows` writes `keepwright.exe`, `keepwright.pck` and the DLL. Under Wine 11.23, launched from an unrelated directory, the exe loads godot-rust and builds Bohus (19,455 blocks), headless for 300 frames and windowed on Vulkan/RX 6600 for 600 frames. The only warning is Wine not reporting an SDR white level. That is a Wine/HDR query, not the game.
- **Smoke:** `export_smoke.py --full` now runs the Windows binary under Wine as well when Wine is installed. It uses a prefix in `build/wineprefix` with Mono/Gecko disabled, because the install prompt otherwise hangs `wineboot`. Wine is not real Windows: a test on a Windows machine is still worth doing before shipping.

### 2026-12-25: Full binary export with the 4.8 templates

- **Templates:** the official `Godot_v4.8-stable_export_templates.tpz` (1.35 GB, SHA-512 checked against the release's `SHA512-SUMS.txt`) is installed in `~/.local/share/godot/export_templates/4.8.stable/` (2.0 GB unpacked).
- **Linux release:** `--export-release Linux` writes `keepwright.x86_64` (75.8 MB), `keepwright.pck` (103 MB) and `libkeep_gd.linux.release.x86_64.so` (5.9 MB). The exporter followed the `game/bin/` symlink and copied a real file. Run from an unrelated directory, the binary loads godot-rust in release mode ("safeguards balanced") and builds Bohus (19,455 blocks) with no errors, both headless for 300 frames and windowed on Vulkan/RX 6600 for 600 frames.
- **Windows release:** the export fails only because `game/bin/keep_gd.windows.release.x86_64.dll` doesn't exist. This machine has no Windows cross toolchain (no rustup target, no mingw). Build keep-gd on Windows (`python3 tools/build_core.py --release` copies the DLL into `game/bin/`), or add `x86_64-pc-windows-gnu` plus mingw here, then export.
- **Repeatable:** `python3 tools/export_smoke.py --full` runs the release export for every preset whose library is staged, checks that the binary, pck and library were written, and runs the host binary headless for 300 frames from a temporary directory. Presets without a staged library are skipped with a note.

### 2026-12-25: GDExtension library path inside the project

- **Problem:** `keep_gd.gdextension` pointed at `res://../core/target/{debug,release}/libkeep_gd.so`, outside the project folder. `res://..` only resolves while running from the project directory; an exported game or a `--main-pack` run launched from anywhere else failed with `Can't open dynamic library, file not found: '../core/target/debug/libkeep_gd.so'`. Because the library sat outside `res://`, the exporter would not ship it either.
- **Fix:** the libraries now load from `res://bin/` with Godot's platform/target naming (`libkeep_gd.linux.{debug,release}.x86_64.so`, `keep_gd.windows.{debug,release}.x86_64.dll`). `tools/build_core.py` runs `cargo build -p keep-gd` and stages the result there (`--release`, `--all`, `--stage-only`, `--copy`, `--check`). On Linux the staged files are relative symlinks into `core/target`, so a later plain `cargo build` is picked up; Windows gets copies. `game/bin/` binaries were already gitignored. `tools/export_smoke.py` now fails early if the host debug library isn't staged.
- **Verified:** the editor loads KeepBridge from `res://bin/` (`godot --headless --path game --quit` builds Bohus), the tests pass, and both PCKs export (103.0 MB). The export layout was simulated without templates: the Godot binary renamed `keepwright.x86_64`, with `keepwright.pck` and the library beside it, launched from an unrelated working directory. Godot found the library next to the executable, loaded godot-rust and built Bohus (19,455 blocks). A real `--export-release` still needs the templates; it should copy `res://bin/libkeep_gd.linux.release.x86_64.so` next to the binary, because the path is now inside the project.

### 2026-12-25: D1 per-site look profiles

- **Profiles:** `game/scripts/site_look.gd` is a `Resource` describing one site's look: the terrain palette and slope thresholds, the water level and tint, masonry damp course, shadow rig, sun elevation/azimuth/energy, horizon and fog tints, fog depth, volumetric density, valley mist, the ambient fill, SSAO/SDFGI and exposure. `season_overrides` holds per-season replacements (Bohus and Trakai's pinned sun per season, the summer fog on the lake and Bohus, Trakai's winter fog and summer fill, and so on). There is one profile per site in `game/sites/looks/<site_id>.tres`, inside the project so exports pack them (the root `sites/*.json` are compiled into the Rust core). Unknown site ids fall back to `m0a_promontory`.
- **main.gd:** `_apply_site_look`, `_configure_water`, `_apply_sun_time` and `_ensure_valley_mist` read the active profile (`_site_look()` resolves the live season) and no longer contain a single site id. That removes about 40 site branches. Rules shared by every site stay in code: winter key energy, the fixed summer/autumn/winter key colours, autumn's lower sun, winter fog thinning, and the season ambient colours.
- **Exactness check:** `game/tools/look_dump.gd` writes every value the look sets (sun, environment, shadow rig, terrain/water/masonry/sky uniforms, valley mist) for 5 sites × 4 seasons × 5 hours × Ultra/Low, 37,000 lines. Before and after the refactor the dumps are byte-identical, so the look did not change at all. Lerped energies are kept as `float` pairs, not `Vector2`, because `Vector2` is float32 and would have shifted values in the 7th digit.
- **Tests:** every listed site has a profile with a description; override keys must be real properties and seasons must be valid; `resolved()` must not mutate the shared base; and the four look functions must not contain site ids. A planted site branch and a misspelled override key both fail the test.
- **Left in code on purpose:** `environment_props.gd` (76 site checks) is per-landform prop placement (where trees, boulders, reeds and paths go), which is generation logic, not look tuning. `castle_life.gd` (3) picks Trakai's heraldry. The Bohus launch camera framing in `main.gd` also stays. Moving placement into data would be a separate content-pipeline project, not worth doing before E1/E2 rework the placement anyway.

### 2026-12-25: E1 boulders

- **Diagnosis:** a `--hide` capture per layer showed that the "tiled carpet" in the river shot was not the scanned `Boulders` layer at all. It was `BohusShorelineBoulders` and `BohusCreviceRubble`: 980 + 640 copies of one procedural faceted sphere at near-uniform size, in 2–3 rock groups spread evenly along the shore. The bright sprigs were `BohusHeath`.
- **Scans:** 4 more Poly Haven CC0 scans: `namaqualand_boulder_05` and `_04` (rounded glacial boulders), `boulder_01` (craggy) and `rock_07` (flat slab), alongside `rock_09`. They're in the licence manifest, and the credits are regenerated. Each is normalised to a ~1 m radius, decimated to at most 2,000 triangles (`ROCK_SCAN_MAX_TRIS`, first meshoptimizer LOD under budget, vertex buffer compacted), then given its own LOD chain. `ROCK_SCAN_ALBEDO_FACTORS` maps each diffuse map's mean linear colour onto rock_09's, so all five grade to the same charcoal granite through the season code.
- **Placement:** `RockSet` puts one MultiMesh layer per scan (`<name>_<variant>`), and each rock is bedded by a fraction of its variant's real height (slabs are much shallower than boulders). `_place_rock_cluster()` places an anchor plus smaller satellites following the slope, with anchor sizes drawn from a truncated power law (`_rock_size()`). On Bohus a low-frequency noise mask gathers ~760 shore rocks into rock fields with bare wet shore between them, with anchors of 2–6 m. They use the triplanar cliff material, so they share the slabs' moss, waterline and snow. The crevice chips and the general `Boulders` layer on every site use the scans too (the latter with each scan's own material).
- **Heath:** 2500 → 1700 cushions, a patchier mask, and muted olive/dry-moss/heather tints instead of saturated green.
- **Cost:** the first pass made the rock layers 7× more expensive (0.17 → 1.15 ms at 720p). Two causes: shadow casting into four cascades from many variant×cell draws (~0.8 ms), and triangle density (6k-triangle LOD0s). Fixes: rocks under 2.2 m go to a non-casting `BohusShorelineStones` set (contact shadows and SSAO ground them), and the budget dropped to 2k triangles. Final at 2560x1364 High, measured in-process with `render_profile.gd --prefix Boulders,BohusShoreline,BohusCrevice,BohusHeath`: overview 1.20 ms vs 1.16 before, close 0.92 vs 0.78. Frame totals: 14.65 vs 14.64 ms and 11.65 vs 11.73 ms.
- **Tools:** `lookdev_capture.gd` gained `--hide <prefixes>`, `--shots <ids>` and `--preset <main._rebuild key>` (showcase, edwardian, m2, … with three orbit shots for sites without authored ones). `render_profile.gd` gained `--prefix`, which costs every node matching a set of name prefixes together over interleaved rounds (the per-cell groups split a layer into dozens of rows).
- **Not changed:** the Headland, lake, promontory and Trakai views show no regressions. Their boulder layer now draws all five scans with power-law sizes, but those sites have few boulders in frame.
- **Export size:** the exported PCK grows from 75 to 99.7 MB, mostly the imported full-resolution scan meshes (the runtime decimation happens after load). Importing pre-decimated meshes would recover most of it.
- **Also fixed:** the licence manifest still listed `masonry.gdshader`, deleted in D2. It now points at `masonry_simple.gdshaderinc`.


### 2026-12-25: E2 trees

- **Age classes:** `_tree_age_scale()` replaces the narrow uniform scale draws (pine 0.94–1.32, and so on) with 14% saplings, 26% young trees, 46% mature and 14% veterans, relative to each species' old band. It also returns a crown-width factor (0.80–1.22, narrow for saplings, broad for veterans) that `_tree_transform()` applies across the crown in the tree's own frame, so one authored GLB reads as several trees. Pines, birches, broadleaf (on every site) and the Bohus woodland belts use it. The average tree is about 10% shorter, so stands now have an understorey and a broken canopy line instead of one even height.
- **Variant pick:** `_put_tree()` picks a random variant layer and falls through when one is full. The old `placed % 3` pick cycled the three silhouettes in placement order.
- **Rows:** the Bohus woodland belts (`_place_bohus_woodland`) sampled one lerp line plus a sine wave with a narrow lateral spread, which drew the far banks and the east valley as thin ribbons of crowns along a contour. Each belt now seeds grove centres along its axis (`_bohus_belt_groves()`, seeded by belt alone, so pines and broadleaf share the same stands), and trees gather around them, with 16% stragglers across the belt so the glades between groves are not empty holes. In 03_overview the east-valley snake is now separate stands, and the 04_river far bank is clumps instead of a picket line.
- **Cost:** neutral. At 2560x1364 High overview, the on-tile tree layers cost 0.76 ms (0.78 before) and the horizon belts 0.22 ms (0.22).
- **Impostor cards deferred:** the horizon belts are already the cheap procedural crowns, don't cast shadows, and cost 0.22 ms in total for ~2,300 trees. Baked impostor cards would save at most ~0.15 ms, which is not worth an atlas-bake pipeline now. Revisit if the horizon tree count grows or the belt shows up above 0.5 ms.
- **Not changed:** the number of authored silhouettes (3 per species). More GLB variants from `generate_trees.py` would add one layer × cell set of draw calls each. Captures on the Headland, lake island and promontory show the mixed heights with no regressions.
- **Test:** `_check_tree_variety` checks the age span and width spread, the transform's height and width scale, and that a belt seeds several groves. A planted uniform-scale fault fails it.

### 2026-12-25: E3 inner roofs and ivy

- **Dark roof slots, cause:** the "slots" in 03_overview were the shaded slopes and valleys of the inner-range slate roofs, not gaps in the geometry. The masonry shader multiplied the CC0 roof-slate albedo (mean 0.16 linear) by `(0.22, 0.26, 0.33)`, so the slate came out at about 0.04 linear albedo, roughly charcoal. Every slope facing away from the sun then fell to near black under SSAO and the texture AO. Weathered roofing slate is about 0.08–0.12.
- **Roof fix:** the slate tint is now `(0.50, 0.55, 0.64)` (~0.085 linear) in `masonry_simple.gdshaderinc`. The shaded slopes now read as roof planes from the overview; sunlit slopes are lighter grey. This affects every non-brick site with slate inner ranges (Bohus and the lake island show it). Trakai's brick mode is unaffected, and the winter snow on the roofs is unchanged.
- **Ivy colour, cause:** the summer tint `(0.18, 0.30, 0.14)` × base tint `(0.54, 0.66, 0.42)` multiplied the already saturated broadleaf card (0.141, 0.213, 0.055) to (0.014, 0.042, 0.003) linear, with green ~13× blue. It was dark, but exposure lifted it to flat neon. Spring and winter reused the shrub tints, so ivy was ~3× brighter there than in summer.
- **Ivy fix:**
  - Colour: ivy is evergreen, so it now has one `IVY_SUMMER_TINT` `(0.15, 0.175, 0.21)` on a white base tint, about (0.021, 0.037, 0.012) linear, with small per-season multipliers on top.
  - Leaf variation: `foliage_card.gdshader` gained `card_value_spread` (default 0.22, unchanged for trees). Ivy uses 0.55, so old and young leaves differ in value.
  - Shapes: `IVY_VARIANTS` builds three patch silhouettes (3 shoots, a low 2-shoot patch, a tall 4-shoot patch) that share one seasonal material. Shoots go to `WallIvy_<n>` by a hash of their position, so the shared scatter rng, and every shrub placed after the ivy, is unchanged.
- **Cost:** ivy in the close shot at 2560x1364 High is 0.17 ms vs 0.14 ms before (8 → 24 draws). The roof change is a constant.
- **Tools:** `lookdev_capture.gd --eye x,y,z --target x,y,z [--fov] [--season]` captures one ad-hoc view (`99_custom`).
- **Test:** `_check_wall_ivy` checks ≥ 3 distinct ivy meshes on one shared material and bounds the summer tint's saturation. The old tint fails it.

### 2026-12-25: E4 texel density

- **Audit tool:** `game/tools/texel_density.gd` builds every site and lists each world-mapped textured material as texture width × tiles per metre. It covers StandardMaterial3D world-triplanar materials, plus the masonry, cliff and terracotta shader projections declared in the tool. `--fail-below N` exits 1 if any map is under N texels/m.
- **Finding:** resolution was the wrong yardstick. The 2k castle-wall set tiles at 0.24/m (492 texels/m), so it sits in the same band as the 1k roof slates (471), clay tiles (532), Welsh sandstone (532), CC0 brick (356) and planks (328). "All 2k" would have doubled memory for no visible gain. The real outliers were:
  - `_stone_material` (tower wall-walks, well kerb, window surrounds, sills) on every site, and the lake-island plinth. They carried only the 256 px runtime ashlar normal map at 0.20/0.28 tiles/m: **51 and 72 texels/m**, flat albedo.
  - The cliff and boulder triplanar (`cc0_rock_face_03`, 1k at 0.18/m): **184 texels/m**, the most visible surface in the Bohus river and shore views.
- **Fixes:**
  - The stone material and the plinth (on styles without their own plinth stone) now use the CC0 castle-wall set at the masonry wall scale and grade (`_bind_wall_stone()`, 492 texels/m).
  - `cc0_rock_face_03` is now 2k from Poly Haven, checked to be the same scan (1k-downsampled means within 0.6 of the old maps) and converted to 8-bit: **369 texels/m**.
  - The masonry band is now 287–532 texels/m for every base surface.
- **Left as is:**
  - High-density trim: Bohus coping/plinth 655–922 and the lake-island limestone trim 1,075 are finer than the walls. That costs nothing visible. The Baltic soot-stone quoins (3,379) are deliberately granite grain at capstone scale.
  - Timber normal grain (2,867 along the grain): anisotropic on purpose.
  - The self-made `brick_baltic` (287, lake-island buttresses and chimneys) is in band. The CC0 brick is 35% darker, so swapping it would need the tints retuned; not worth it for density alone.
  - The other two self-made sets (`sandstone_welsh`, `limestone_dressed`) have no CC0 equivalent in the repo yet.
- **Dead code removed:** `main.gd` bound `pbr_wall_*`, `pbr_roof_*`, `material_palette` and `use_pbr_albedo` per palette into the masonry material. No current shader declares them (they belonged to the masonry.gdshader deleted in D2).
- **Captures:** Bohus, Headland, lake island, promontory and Trakai differ only on the stone props and close rock faces (mean per-pixel differences 0.1–1.5/255, mostly animated grass and ivy).
- **Cost:**
  - Export PCK 99.7 → 111.7 MB for the 2k rock maps.
  - About +16 MB of VRAM (4 maps at 4× the texels). No measurable GPU time change; the extra mip level only samples close up.
  - At 1440p the 1k map was under one texel per pixel only within ~10 m, so the gain is in close shoreline and courtyard views.

### 2026-12-25: pre-decimated rock scans in exports

- **Problem:** after E1 the export PCK carried each CC0 rock scan's full-resolution imported scene (12k–90k triangles, 9.3 MB in total) only to decimate it to ≤ 2,000 triangles at load.
- **Bake:** `game/tools/bake_rock_scans.gd` runs the runtime pipeline (`build_cc0_rock_mesh()`: normalise, decimate, compact, LOD chain, graded material) and saves `<scan>_1k_baked.res` next to each source. These are 33–50 KB each, with 2–7 LODs, and the material references the imported scan textures rather than embedding them. `_load_cc0_rock_mesh()` loads the bake and falls back to building from the glTF when it is missing.
- **Export:** both presets exclude `assets/models/rocks_cc0/*/*.gltf`. The sources stay in the repo for re-baking. PCK size 111.7 → 103.0 MB.
- **Verified:**
  - The exported PCK lists only the five `_baked.res` files.
  - Run from an isolated directory with `--main-pack`, the game has no glTF sources and loads all five rocks from the bakes (Bohus: 145 boulders and 762 shore rocks, as before).
  - Captures differ only in animated water, foliage and flags; the rock pixels are identical.
- **Guard:** `_check_rock_scans` now requires each bake to exist, to reference ≥ 3 scan textures, and to match a fresh source build (triangle count and bounds). Changing `ROCK_SCAN_MAX_TRIS` without re-baking fails as "stale".
- **Remaining size:** the scans' 15 × 1k BPTC textures (~21 MB with mips) are now the bulk of the rock cost. Halving the ARM (AO/roughness/metal) maps to 512 would save ~5 MB if needed. (Done below, together with a roughness fix.)

### 2026-12-25: foliage cost is tree shadow casting, not overdraw

- **Re-measured after E2/E3** (2560x1364 High, material slot-culling): `foliage_card` 0.26 ms overview, 0.64 ms close; `foliage` 0.23 / −0.06; `grass_blade` 0.19 / 0.11. On-screen overdraw is no longer a large item.
- **Where the close-shot 0.64 ms went:** per object, almost all of it was pine and broadleaf cells standing *behind* the walls (0.36 + 0.32 ms), against 0.09 ms for the ivy in frame. `render_profile.gd --prefix … --shadows` (new: toggles shadow casting instead of visibility) put tree shadow casting at **0.82 ms close and 0.44 ms overview**. Every alpha-scissored leaf card ran its fragment shader in all four cascades.
- **Fix (`_split_tree_shadows()`, after cellify):** each GLB tree cell draws without casting, plus two shadows-only twins switched by camera distance (`visibility_range`):
  - Up to `TREE_CARD_SHADOW_RANGE` (70 m): the same cards on the shared MultiMesh, so near shadows keep their dappling.
  - Beyond it: an opaque crown proxy (a 120-triangle ellipsoid at 0.95 of the card bounds plus a trunk prism, StandardMaterial3D). That takes the depth-only fast path, with no fragment shader.
  - Past ~50 m trees fall in cascades 3–4 (0.1–0.2 m texels), where the card gaps blur anyway.
  - A 0.78 proxy left mid-distance groves flat: the outer cards lost the self-shadowing the upper cards gave them. At 0.95 the crown interiors shade again (grove crop brightness 82.4 vs 84.0, contrast 28.3 vs 29.2).
- **Cost, same-session A/B:** trees 1.08 → 0.50 ms close and 0.76 → 0.37 ms overview. Frame 11.61 → 11.02 ms and 14.76 → 14.38 ms.
- **Look:** captures on all five sites are equivalent. Mean per-pixel differences are 0.5–3/255, mostly animated foliage and water; image brightness is within 1.1/255.
- **Test:** `_check_tree_shadow_split` checks that the visible layer stops casting, the card twin shares the MultiMesh and ends at the range, and the proxy starts there, is opaque, has < 200 triangles and stays inside the tree bounds.

### 2026-12-25: water reflections measured; no change shipped

In-process `shader_ab.gd` A/B, 2560x1364 High unless noted:

| Variant | River | Overview |
|---|---|---|
| Whole water mesh (render_profile `--prefix Water`) | — | 0.46 ms |
| SSR march off (screen texture still referenced) | −0.18…0.20 | −0.07…0.09 |
| 20 steps ×1.27 (371 m reach) / 16 steps ×1.33 (246 m) | −0.04 / −0.06 | −0.01 / −0.03 |
| No screen texture at all (no SSR) | −0.36 | −0.33 |
| Screen texture without mipmaps (mip 0, 4 taps) | +0.01 | 0.00 |

- **Where the water's ~0.46 ms goes:** the reflection march is 0.07–0.18 ms, the screen copy that any `hint_screen_texture` read triggers is 0.18–0.26 ms, and surface shading is ~0.1 ms. Godot makes the copy whether or not the sampler asks for mipmaps, so a mip-free read saves nothing. Shorter marches save almost nothing, because rays that hit stop early.
- **Tried a Low-preset `water_lite`:** the shader split into an include with a `WATER_SSR` define, plus a preset flag swapping main's and the Bohus basin's water materials. It kept the depth-only march and shaded hits as a dark sky-tinted silhouette, without the screen copy.
  - Bohus on Low looked unchanged.
  - Saving on Low: 0.11–0.13 ms (~1.3%); it would be 0.16–0.23 ms on Medium.
  - On Trakai the lake lost its orange-brick castle mirror entirely and became plain blue.
  - Not worth one of the game's signature looks, so it was reverted.
- **Revisit** only if a lower "Very low" tier is added for weak GPUs, where the copy is proportionally larger.

### 2026-12-25: real-castle building audit (Bohus, Trakai)
- **Bohus stone:**
  - Walls had one recoloured slate texture everywhere, with white blocks.
  - Now Poly Haven `castle_wall_varriation` (CC0), chosen per site via `SiteLook.wall_stone_set`, tint, desaturate and tile scale (`main._apply_wall_stone`).
- **Röda Tornet:**
  - Was grey although it is named for its brick.
  - `SiteLook.brick_tower_names` now lays brick above 45% of the drum height, using the `brick_drum` shader mask.
  - keep-gd exports tower names so the mask can find the tower.
- **Trakai fieldstone:**
  - Swapped to Poly Haven `stone_wall` (CC0).
  - Graded down to the reference photos (linear ≈ 0.15); it was rendering near-white.
- **Trakai brick:** pulled redder.
  - G/R multiplier is 0.64/1.14, was 0.78/1.16.
  - The gate crop now sits inside the reference sRGB range.
- **Gables:** courses are trapezoids that follow the roof pitch (`masonry.rs`). The stepped rectangles left sky-visible notches on palace gables.
- **Gothic openings:**
  - The Trakai gate portal and arched windows are now equilateral pointed arches (`castle_life._pointed_arch_mesh`), not Romanesque semicircles.
  - The gate has a brick reveal.
- **Eaves:** gatehouse and round-tower soffits use the warm wood material; they were a black ring.
- **Cost:** two 2K texture sets; the export PCK is 135 MB.
- **Trakai courtyard:**
  - The procedural gravel fill read as a flat concrete slab.
  - The yard mask now paves with Poly Haven `cobblestone_floor_001` (CC0) via `SiteLook.courtyard_paving_set`, with a two-sample anti-tiling blend and a world-space normal.
  - Graded to cool grey, with a lighter worn walkway and darker damp edges.
  - Shoreline boulders are no longer scattered onto the yard (`_paved_yard_zones`).
- **Trakai donjon gable:**
  - The reference photos show it is not crow-stepped. It has straight brick-coped rakes, seven graduated blind pointed niches between pilasters with slits in the tallest, and square pinnacles at the apex and both feet.
  - `castle_life._add_donjon_gable_face` now builds that on both gables; it was a plain triangle with three slits.
- **Bohus inner wings:** they read as more curtain: the same bare stone, sky-glossy pale slate roofs, and no visible windows.
  - **Windows:** range windows faced away from the castle centre, which for inner wings is into the curtain they hug.
    - keep-gd now tags range walls with `range_id`, `range_centre`, `range_half`, `range_yaw_deg` and `range_pitch_deg`.
    - Windows face out of their own building, skip spots blocked by other masonry (`_window_blocked`), and get a second storey on tall ranges.
  - **Render:** weathered lime render on range walls and gables, via `SiteLook.range_render_cover`/`range_render_color` and a box mask in the masonry shader (`main._apply_range_render`). Bohus only.
    - This is an interpretive choice for the intact fortress (Renaissance residential wings were commonly rendered), not a sourced fact about Bohus.
  - **Slate:** darkened by about 20% and given a satin finish (roughness 0.56–0.74).
