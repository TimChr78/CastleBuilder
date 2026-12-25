# Keepwright — Agent Instructions

Read [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) before making architectural decisions.

## Core Architecture Rules

1. **Castle Document is the single source of truth.** Never store authoritative castle state in Godot scene nodes.
2. **Engine-agnostic core (`core/keep-core`).** No Godot dependencies in `keep-core`. Layout, terrain authority, massing, masonry, validation, picking, and plan rendering live in Rust so 90% of iteration runs via `cargo test`.
3. **Thin GDExtension binding (`core/keep-gd`).** Only commands in, mesh buffers / terrain tiles / events out.
4. **Determinism.** Use sorted collections (`BTreeMap`, sorted IDs), quantized integer-millimetre layout inputs, and `libm` math where cross-platform determinism matters.
5. **Scenes in code.** Keep `.tscn` files minimal; build UI and dynamic scene trees in GDScript so diffs stay clean and agent-friendly.
6. **Zero-budget & licensing.** Procedural-first, CC0, self-made, or AI-generated seamless PBR surface textures only. Track third-party and generated assets in the licence manifest.
7. **Pinned toolchain.** Check [`tools/versions.toml`](tools/versions.toml) before upgrading Godot, `gdext`, Blender, or Rust.

## Build & Test Commands

```bash
# Rust workspace unit & integration tests
cargo test --manifest-path core/Cargo.toml

# Build the GDExtension and stage it in game/bin/ (debug / release / both).
# game/keep_gd.gdextension loads res://bin/..., so stage once after clone;
# on Linux the staged files are symlinks, so later plain cargo builds are picked up.
python3 tools/build_core.py
python3 tools/build_core.py --release
python3 tools/build_core.py --all
# Cross-compile the Windows DLL on Linux (user-local rustup + mingw-w64; setup in the script's --help)
python3 tools/build_core.py --windows --release

# Check formatting and lints
cargo fmt --manifest-path core/Cargo.toml --check
cargo clippy --manifest-path core/Cargo.toml --all-targets

# Godot: import assets once after clone or after changing import presets
# (textures load as VRAM-compressed imported resources; see tools/apply_texture_import_presets.py)
godot --headless --path game --import

# Godot headless verification
godot --headless --path game --quit
godot --headless --path game --script res://tests/run.gd
```

## Rendering & Asset Rules (Godot 4.8)

- Load authored textures only through `game/scripts/texture_loader.gd` (imported resource first). Never `Image.load_from_file` in game code: it skips VRAM compression and mipmaps and breaks exports.
- New texture files: run `python3 tools/apply_texture_import_presets.py`, then `godot --headless --path game --import`, and commit the `.import` files.
- Measure render cost with `godot --path game --resolution 1280x720 --script res://tools/render_profile.gd -- --shot overview` (per-group GPU ms saved when hidden, per-material GPU ms via slot swapping so trunk/canopy surfaces are split, a noise floor, triangles/draws, texture memory; `--quality high` avoids SDFGI re-voxelisation noise, `--only StandardMaterial3D` lists one material per object). Frame-time A/B runs must be back-to-back; the GPU clocks drift between sessions.
- After changing a rock scan, `ROCK_SCAN_MAX_TRIS` or the rock pipeline, re-bake with `godot --headless --path game --script res://tools/bake_rock_scans.gd` (exports ship only the `_baked.res` twins; the test fails on a stale bake).
- Audit texel density with `godot --headless --path game --script res://tools/texel_density.gd -- --fail-below 280` (texels/m per world-mapped material on every site; castle base surfaces sit at ~290-530).
- Attribute what a layer draws with `lookdev_capture.gd -- --out /abs/dir --shots 04_river --hide BohusHeath,Boulders` (hide by node-name prefix; `--preset edwardian|m2|showcase|trakai` captures other sites; `--eye x,y,z --target x,y,z [--fov 40]` captures one ad-hoc view). Cost a multi-cell, multi-variant layer with `render_profile.gd -- --quality high --prefix Boulders,BohusShoreline`. Add `--shadows` to cost only those nodes' shadow casting.
- Rocks: scatter through `environment_props._create_rock_set()` / `_place_rock_cluster()` (all CC0 scans, power-law sizes, bedded by each variant's real height). New scans go in `ROCK_SCAN_PATHS` with an albedo factor in `ROCK_SCAN_ALBEDO_FACTORS` and a licence manifest entry. Keep small rocks out of the shadow cascades.
- A/B a shader edit in-process with `godot --path game --resolution 2560x1440 --script res://tools/shader_ab.gd -- --shader res://shaders/terrain.gdshader --variant /abs/path/variant.gdshader`. It swaps the shader on every material that uses it and interleaves rounds, so differences of 0.1 ms are reliable.
- Castle masonry shading lives in `game/shaders/masonry_simple.gdshaderinc`. `masonry_simple.gdshader` (hot path, `cull_back`, never discards) and `masonry_cutaway.gdshader` (dollhouse, `cull_disabled`, `#define MASONRY_CUTAWAY`) are thin wrappers; edit the include, and keep any `discard` inside `#ifdef MASONRY_CUTAWAY`.
- Procedural shaders take value noise from the shared `cb_noise_lattice` global (a 256x256 R8 texture built by `game/scripts/noise_lattice.gd` and installed in `main._ready`), using `textureGather` for the four lattice corners. Do not add per-pixel hash-based value noise: at 1440p the hash version cost the terrain shader about 6 ms. Derive bump/normal perturbations from analytic noise gradients (`fbm3_gradient` in foliage, `warped_field_grad` in water), not from extra finite-difference noise evaluations; normal code also runs in the depth prepass for alpha-scissor materials.
- Export smoke test: `python3 tools/export_smoke.py` (import, load every resource via `game/tools/resource_smoke.gd`, `--export-pack` per preset in `game/export_presets.cfg`; `--full` adds `--export-release` for every preset whose release library is staged and runs the host binary headless for 300 frames (on Linux also the Windows binary under Wine, prefix in `build/wineprefix`). Full exports need the Godot 4.8.stable export templates in `~/.local/share/godot/export_templates/4.8.stable/`). Runtime code must load project assets through `ResourceLoader` (`texture_loader.gd`, `environment_props._instantiate_model()`), never by parsing `res://` source files: exports pack only the imported versions.
- Per-site look (terrain palette, water, shadow rig, sun, fog, ambient) lives in `game/sites/looks/<site_id>.tres` (`game/scripts/site_look.gd`, with `season_overrides` for per-season values). Tune a site there, not with `site_id ==` branches in `main.gd`; a test rejects site ids in the look functions. To prove a look refactor changes nothing, diff `godot --headless --path game --script res://tools/look_dump.gd -- --out /abs/path.txt` before and after.
- Graphics presets live in `game/scripts/graphics_quality.gd`. Code that sets Environment effects (SDFGI, SSIL, volumetric fog, ambient energy) must go through it, or through `main._set_reference_ambient()`, so it doesn't override the player's preset. Benchmark presets with `godot --path game --resolution 2560x1440 --script res://tools/quality_bench.gd -- --shot overview [--features]`.
- Upgrade plan and audit: [`docs/GODOT_4_8_UPGRADE.md`](docs/GODOT_4_8_UPGRADE.md).

## Development Workflow

- Use well-scoped, testable tasks.
- Always run `cargo test` and `cargo clippy` after Rust changes, and verify `keep-gd` loads cleanly in `godot --headless --path game --quit`.
- Do not modify `docs/ARCHITECTURE.md` without explicit approval; record new architectural decisions in `docs/adr/`.
