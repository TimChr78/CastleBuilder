//! Procedural site terrain.
//!
//! `SiteTerrain` is the authority for ground height and bedrock. The M0a site
//! is an analytical promontory: a broad rock plateau with a cliff falling to a
//! river shelf. Heights are sampled onto a regular integer-millimetre grid so
//! every consumer (masonry, mesh AO, picking later) sees exactly the same
//! ground, and so sampling is cheap enough to bake vertex AO at 200k blocks.

use crate::document::{Ditch, TerrainBrushKind, TerrainSculpt, CASTLE_SEED};
use libm::{floor, round, sqrt};
use serde::{Deserialize, Serialize};

/// Default spacing of the cached height grid.
pub const DEFAULT_CELL_MM: i64 = 1_000;
/// Default extent of the cached height grid (240 m square).
pub const DEFAULT_RESOLUTION: usize = 241;
/// Default south-west origin of the height grid.
pub const DEFAULT_ORIGIN_MM: i64 = -120_000;

/// Lowest terrain height a sculpt may produce, in millimetres.
pub const MIN_HEIGHT_MM: i64 = -25_000;
/// Highest terrain height a sculpt may produce, in millimetres.
pub const MAX_HEIGHT_MM: i64 = 45_000;

/// Curated site metadata is authored as data under `sites/` and compiled in.
const M0A_PROMONTORY_SITE_JSON: &str = include_str!("../../../sites/m0a_promontory.json");
const COASTAL_HEADLAND_SITE_JSON: &str = include_str!("../../../sites/coastal_headland.json");
const LAKE_ISLAND_SITE_JSON: &str = include_str!("../../../sites/lake_island.json");
/// The Bagaholmen crag at the fork of the Göta älv and Nordre älv, the site of
/// Bohus Fortress.
pub const BOHUS_BAGAHOLMEN_SITE_JSON: &str = include_str!("../../../sites/bohus_bagaholmen.json");
/// Lake Galvė glacial island, the site of Trakai Island Castle in Lithuania.
pub const TRAKAI_ISLAND_SITE_JSON: &str = include_str!("../../../sites/trakai_island.json");

/// Public description of one curated site.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct SiteInfo {
    pub id: String,
    pub name: String,
    pub description: String,
    pub latitude_deg: f64,
    pub landforms: Vec<String>,
}

/// Which analytical site profile a terrain grid was built from.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum SiteKind {
    Promontory,
    CoastalHeadland,
    LakeIsland,
    BohusBagaholmen,
    TrakaiIsland,
}

/// Mesh data for the terrain heightfield, in metres and Godot-friendly arrays.
#[derive(Clone, Debug, Default)]
pub struct TerrainMeshData {
    pub positions: Vec<[f32; 3]>,
    pub normals: Vec<[f32; 3]>,
    pub uvs: Vec<[f32; 2]>,
    /// `[normalised_height, bedrock, slope, 1.0]`
    pub colors: Vec<[f32; 4]>,
    pub indices: Vec<i32>,
}

/// Deterministic analytical/procedural terrain with a cached height grid.
#[derive(Clone, Debug)]
pub struct SiteTerrain {
    seed: u64,
    origin_mm: i64,
    cell_mm: i64,
    res: usize,
    heights_mm: Vec<i64>,
    bedrock: Vec<u8>,
}

impl SiteTerrain {
    /// Build the fixed M0a promontory site.
    pub fn m0a_promontory() -> Self {
        Self::new(CASTLE_SEED)
    }

    /// Build a curated site by id, or `None` for an unknown id.
    pub fn for_site(site_id: &str) -> Option<Self> {
        match site_id {
            "m0a_promontory" => Some(Self::new(CASTLE_SEED)),
            "coastal_headland" => Some(Self::with_grid_kind(
                SiteKind::CoastalHeadland,
                CASTLE_SEED ^ 0x00C0_057A_1DEA_D000,
                DEFAULT_ORIGIN_MM,
                DEFAULT_CELL_MM,
                DEFAULT_RESOLUTION,
            )),
            "lake_island" => Some(Self::with_grid_kind(
                SiteKind::LakeIsland,
                CASTLE_SEED ^ 0x0000_1A4E_15A0_0000,
                DEFAULT_ORIGIN_MM,
                DEFAULT_CELL_MM,
                DEFAULT_RESOLUTION,
            )),
            "bohus_bagaholmen" => Some(Self::with_grid_kind(
                SiteKind::BohusBagaholmen,
                CASTLE_SEED ^ 0x0000_B0A5_1A00_0000,
                DEFAULT_ORIGIN_MM,
                DEFAULT_CELL_MM,
                DEFAULT_RESOLUTION,
            )),
            "trakai_island" => Some(Self::with_grid_kind(
                SiteKind::TrakaiIsland,
                CASTLE_SEED ^ 0x0000_7A4A_1151_0000,
                DEFAULT_ORIGIN_MM,
                DEFAULT_CELL_MM,
                DEFAULT_RESOLUTION,
            )),
            _ => None,
        }
    }

    /// Metadata for every curated site, in stable id order.
    pub fn list_sites() -> Vec<SiteInfo> {
        [
            M0A_PROMONTORY_SITE_JSON,
            COASTAL_HEADLAND_SITE_JSON,
            LAKE_ISLAND_SITE_JSON,
            BOHUS_BAGAHOLMEN_SITE_JSON,
            TRAKAI_ISLAND_SITE_JSON,
        ]
        .into_iter()
        .map(|json| serde_json::from_str(json).expect("curated site metadata must parse cleanly"))
        .collect()
    }

    /// Build a terrain grid for `seed` at the default extent.
    pub fn new(seed: u64) -> Self {
        Self::with_grid(seed, DEFAULT_ORIGIN_MM, DEFAULT_CELL_MM, DEFAULT_RESOLUTION)
    }

    /// Build a terrain grid with explicit dimensions (useful for tests).
    pub fn with_grid(seed: u64, origin_mm: i64, cell_mm: i64, res: usize) -> Self {
        Self::with_grid_kind(SiteKind::Promontory, seed, origin_mm, cell_mm, res)
    }

    fn with_grid_kind(kind: SiteKind, seed: u64, origin_mm: i64, cell_mm: i64, res: usize) -> Self {
        assert!(
            res >= 2,
            "terrain grid must have at least two samples per axis"
        );
        assert!(cell_mm > 0, "terrain cell size must be positive");
        let mut heights_mm = Vec::with_capacity(res * res);
        let mut bedrock = Vec::with_capacity(res * res);
        for iz in 0..res {
            let z = origin_mm + iz as i64 * cell_mm;
            for ix in 0..res {
                let x = origin_mm + ix as i64 * cell_mm;
                let (height, rock) = analytic_sample(kind, seed, x, z);
                heights_mm.push(height);
                bedrock.push(rock);
            }
        }
        Self {
            seed,
            origin_mm,
            cell_mm,
            res,
            heights_mm,
            bedrock,
        }
    }

    pub fn seed(&self) -> u64 {
        self.seed
    }

    pub fn origin_mm(&self) -> i64 {
        self.origin_mm
    }

    pub fn cell_mm(&self) -> i64 {
        self.cell_mm
    }

    pub fn resolution(&self) -> usize {
        self.res
    }

    /// Maximum world X/Z extent of the cached grid, in millimetres.
    pub fn extent_mm(&self) -> i64 {
        self.origin_mm + (self.res as i64 - 1) * self.cell_mm
    }

    /// Bilinear ground height in millimetres. Values outside the grid are
    /// clamped to the border, matching a heightfield with a skirt.
    pub fn height_mm(&self, x_mm: i64, z_mm: i64) -> i64 {
        let fx = (x_mm - self.origin_mm) as f64 / self.cell_mm as f64;
        let fz = (z_mm - self.origin_mm) as f64 / self.cell_mm as f64;
        let fx = fx.clamp(0.0, (self.res - 1) as f64);
        let fz = fz.clamp(0.0, (self.res - 1) as f64);
        let ix = floor(fx) as usize;
        let iz = floor(fz) as usize;
        let ix1 = (ix + 1).min(self.res - 1);
        let iz1 = (iz + 1).min(self.res - 1);
        let tx = fx - ix as f64;
        let tz = fz - iz as f64;
        let h00 = self.heights_mm[iz * self.res + ix] as f64;
        let h10 = self.heights_mm[iz * self.res + ix1] as f64;
        let h01 = self.heights_mm[iz1 * self.res + ix] as f64;
        let h11 = self.heights_mm[iz1 * self.res + ix1] as f64;
        let top = h00 + (h10 - h00) * tx;
        let bottom = h01 + (h11 - h01) * tx;
        round(top + (bottom - top) * tz) as i64
    }

    pub fn height_m(&self, x_m: f32, z_m: f32) -> f32 {
        self.height_mm((x_m as f64 * 1000.0) as i64, (z_m as f64 * 1000.0) as i64) as f32 / 1000.0
    }

    /// Bedrock mask (1 = rock, 0 = soil). Bilinear, thresholded at 0.5.
    pub fn bedrock_mask(&self, x_mm: i64, z_mm: i64) -> bool {
        let fx = (x_mm - self.origin_mm) as f64 / self.cell_mm as f64;
        let fz = (z_mm - self.origin_mm) as f64 / self.cell_mm as f64;
        let ix = floor(fx.clamp(0.0, (self.res - 1) as f64)) as usize;
        let iz = floor(fz.clamp(0.0, (self.res - 1) as f64)) as usize;
        let idx = iz * self.res + ix;
        self.bedrock[idx] >= 128
    }

    /// Terrain normal from central differences, in metres.
    pub fn normal_at(&self, x_m: f32, z_m: f32) -> [f32; 3] {
        let e_mm = 500;
        let x_mm = (x_m as f64 * 1000.0) as i64;
        let z_mm = (z_m as f64 * 1000.0) as i64;
        let dhdx = (self.height_mm(x_mm + e_mm, z_mm) - self.height_mm(x_mm - e_mm, z_mm)) as f32
            / (2.0 * e_mm as f32);
        let dhdz = (self.height_mm(x_mm, z_mm + e_mm) - self.height_mm(x_mm, z_mm - e_mm)) as f32
            / (2.0 * e_mm as f32);
        let n = [-dhdx, 1.0, -dhdz];
        let len = sqrt((n[0] * n[0] + n[1] * n[1] + n[2] * n[2]) as f64) as f32;
        if len <= f32::EPSILON {
            [0.0, 1.0, 0.0]
        } else {
            [n[0] / len, n[1] / len, n[2] / len]
        }
    }

    /// Return a copy of this terrain with the given ditches carved into it.
    ///
    /// Each ditch lowers the ground along its centreline with a trapezoidal
    /// profile (a flat bottom, then sloping sides) and turns the carved cells
    /// to soil, so freshly cut earth reads differently from bedrock. The
    /// original terrain is never mutated, which makes ditches trivially
    /// reversible when the document undoes the earthwork.
    pub fn with_ditches(&self, ditches: &[&Ditch]) -> SiteTerrain {
        self.with_earthworks(ditches, &[])
    }

    /// Return a copy of this terrain with authoritative sculpts and ditches
    /// applied.
    ///
    /// Sculpts are applied first in stable [`TerrainSculpt::id`] order, then the
    /// ditches are carved into the result. Keeping the two passes separate means
    /// a ditch always reads as a fresh cut through whatever ground the player
    /// sculpted. The original terrain is never mutated, so undo is trivially
    /// reversible.
    pub fn with_earthworks(&self, ditches: &[&Ditch], sculpts: &[&TerrainSculpt]) -> SiteTerrain {
        if ditches.is_empty() && sculpts.is_empty() {
            return self.clone();
        }
        let mut modified = self.clone();
        if !sculpts.is_empty() {
            let mut ordered: Vec<&TerrainSculpt> = sculpts.to_vec();
            ordered.sort_by_key(|sculpt| sculpt.id);
            for sculpt in ordered {
                apply_terrain_sculpt(&mut modified, sculpt);
            }
        }
        if !ditches.is_empty() {
            for iz in 0..self.res {
                let z_mm = self.origin_mm + iz as i64 * self.cell_mm;
                for ix in 0..self.res {
                    let x_mm = self.origin_mm + ix as i64 * self.cell_mm;
                    let mut cut = 0i64;
                    for ditch in ditches {
                        cut = cut.max(ditch_cut_mm(ditch, x_mm, z_mm));
                    }
                    if cut > 0 {
                        let index = iz * self.res + ix;
                        modified.heights_mm[index] =
                            (modified.heights_mm[index] - cut).clamp(MIN_HEIGHT_MM, MAX_HEIGHT_MM);
                        // A ditch exposes soil and scree, not the bedrock face.
                        modified.bedrock[index] = 0;
                    }
                }
            }
        }
        modified
    }

    /// Build a regular-grid heightfield mesh. One shared vertex per grid point
    /// keeps the 240 m site at a modest triangle count.
    pub fn terrain_mesh(&self) -> TerrainMeshData {
        let res = self.res;
        let mut mesh = TerrainMeshData {
            positions: Vec::with_capacity(res * res),
            normals: Vec::with_capacity(res * res),
            uvs: Vec::with_capacity(res * res),
            colors: Vec::with_capacity(res * res),
            indices: Vec::with_capacity((res - 1) * (res - 1) * 6),
        };

        let inv_extent = if self.extent_mm() > self.origin_mm {
            1.0 / (self.extent_mm() - self.origin_mm) as f32
        } else {
            0.0
        };

        for iz in 0..res {
            let z_mm = self.origin_mm + iz as i64 * self.cell_mm;
            for ix in 0..res {
                let x_mm = self.origin_mm + ix as i64 * self.cell_mm;
                let h_mm = self.heights_mm[iz * res + ix];
                let x_m = x_mm as f32 / 1000.0;
                let z_m = z_mm as f32 / 1000.0;
                let h_m = h_mm as f32 / 1000.0;
                let n = self.normal_at(x_m, z_m);
                let u = (x_mm - self.origin_mm) as f32 * inv_extent;
                let v = (z_mm - self.origin_mm) as f32 * inv_extent;
                let height_norm = ((h_m + 20.0) / 32.0).clamp(0.0, 1.0);
                let bedrock = f32::from(self.bedrock[iz * res + ix]) / 255.0;
                let slope = (1.0 - n[1]).clamp(0.0, 1.0);
                mesh.positions.push([x_m, h_m, z_m]);
                mesh.normals.push(n);
                mesh.uvs.push([u, v]);
                mesh.colors.push([height_norm, bedrock, slope, 1.0]);
            }
        }

        smooth_terrain_normals(&mut mesh.normals, res);

        for iz in 0..res - 1 {
            for ix in 0..res - 1 {
                let a = (iz * res + ix) as i32;
                let b = (iz * res + ix + 1) as i32;
                let c = ((iz + 1) * res + ix + 1) as i32;
                let d = ((iz + 1) * res + ix) as i32;
                // Godot treats clockwise winding as front-facing. Viewed from
                // above, this ordering presents an up-facing front face.
                mesh.indices.extend_from_slice(&[a, b, c, a, c, d]);
            }
        }

        mesh
    }
}

/// Number of deterministic 3x3 Gaussian passes applied to the terrain mesh
/// normals. Two passes are enough to iron out the 2 m heightfield triangle
/// creases (the corrugated "comb" streaks along a carved ditch) without
/// visibly softening real landform changes or the map-edge silhouette.
const TERRAIN_NORMAL_SMOOTHING_PASSES: usize = 2;

/// Only vertices this upright count as smooth ground; anything steeper is a
/// cliff face and keeps its crisp, faceted normals so granite stays sharp.
const TERRAIN_SMOOTH_NORMAL_MIN_Y: f32 = 0.52;
/// A neighbour must be at least this upright to contribute to a smoothed
/// normal, which stops the blur from bleeding across a cliff edge.
const TERRAIN_SMOOTH_NEIGHBOUR_MIN_Y: f32 = 0.45;

/// Blend each non-cliff terrain normal with its 8-connected neighbours using a
/// 3x3 Gaussian kernel (centre 4, edges 2, corners 1), then renormalise.
///
/// Positions and the baked colours are untouched: this only replaces the
/// shading normals, so the heightfield geometry and every layout/placement
/// test stays bit-identical. `libm::sqrt` keeps the result identical on every
/// platform. Edge and corner samples clamp to the grid, so the border normals
/// stay well defined.
fn smooth_terrain_normals(normals: &mut [[f32; 3]], res: usize) {
    let mut current = normals.to_vec();
    let mut next = current.clone();
    for _ in 0..TERRAIN_NORMAL_SMOOTHING_PASSES {
        for iz in 0..res {
            for ix in 0..res {
                let index = iz * res + ix;
                let normal = current[index];
                if normal[1] <= TERRAIN_SMOOTH_NORMAL_MIN_Y {
                    // Cliff face: leave the crisp grid normal alone.
                    next[index] = normal;
                    continue;
                }
                let mut sum = [normal[0] * 4.0f32, normal[1] * 4.0f32, normal[2] * 4.0f32];
                let mut weight = 4.0f32;
                for dz in -1i64..=1 {
                    for dx in -1i64..=1 {
                        if dx == 0 && dz == 0 {
                            continue;
                        }
                        let sample_x = (ix as i64 + dx).clamp(0, res as i64 - 1) as usize;
                        let sample_z = (iz as i64 + dz).clamp(0, res as i64 - 1) as usize;
                        let neighbour = current[sample_z * res + sample_x];
                        if neighbour[1] <= TERRAIN_SMOOTH_NEIGHBOUR_MIN_Y {
                            continue;
                        }
                        let w = if dx != 0 && dz != 0 { 1.0f32 } else { 2.0f32 };
                        sum[0] += neighbour[0] * w;
                        sum[1] += neighbour[1] * w;
                        sum[2] += neighbour[2] * w;
                        weight += w;
                    }
                }
                let len = sqrt((sum[0] * sum[0] + sum[1] * sum[1] + sum[2] * sum[2]) as f64) as f32;
                next[index] = if len <= f32::EPSILON {
                    [0.0, 1.0, 0.0]
                } else {
                    [
                        (sum[0] / weight) / len,
                        (sum[1] / weight) / len,
                        (sum[2] / weight) / len,
                    ]
                };
            }
        }
        std::mem::swap(&mut current, &mut next);
    }
    normals.copy_from_slice(&current);
}

impl Default for SiteTerrain {
    fn default() -> Self {
        Self::m0a_promontory()
    }
}

/// Analytical terrain sample in millimetres, plus bedrock mask.
fn analytic_sample(kind: SiteKind, seed: u64, x_mm: i64, z_mm: i64) -> (i64, u8) {
    match kind {
        SiteKind::Promontory => promontory_sample(seed, x_mm, z_mm),
        SiteKind::CoastalHeadland => coastal_headland_sample(seed, x_mm, z_mm),
        SiteKind::LakeIsland => lake_island_sample(seed, x_mm, z_mm),
        SiteKind::BohusBagaholmen => bohus_bagaholmen_sample(seed, x_mm, z_mm),
        SiteKind::TrakaiIsland => trakai_island_sample(seed, x_mm, z_mm),
    }
}

/// The original M0a promontory: a broad rock plateau with an organic, gently
/// undulating surface and a rugged cliff falling to the river shelf.
fn promontory_sample(seed: u64, x_mm: i64, z_mm: i64) -> (i64, u8) {
    let x = x_mm as f64 / 1000.0;
    let z = z_mm as f64 / 1000.0;

    // Elliptical plateau: slightly longer east-west than north-south.
    let r = sqrt((x * 0.82) * (x * 0.82) + (z * 1.18) * (z * 1.18));
    let t = ((r - 25.0) / 38.0).clamp(0.0, 1.0);
    let s = t * t * (3.0 - 2.0 * t);

    let plateau = 10_500.0 - 17_000.0 * s;
    // Organic value-noise relief replaces the old `sin x * cos z` term, which
    // read as diagonal corrugated stripes across the whole plateau.
    // The broad court inside the old curtain footprint stays level so masonry
    // courses seat cleanly; organic relief fades in across the plateau rim.
    let undulation = 240.0
        * fbm2(seed ^ 0x0000_0000_0000_A11A, x, z)
        * (1.0 - s)
        * smoothstep((r - 22.0) / 14.0);
    let cliff_detail = 620.0 * fbm2(seed ^ 0x0000_0000_0000_B22B, x * 2.7, z * 2.7) * t * (1.0 - t);
    let river_shelf = -6_200.0 * s * s;
    // A barely perceptible crown sheds water off the level court; it drops only
    // a centimetre or so across the old curtain footprint.
    let court_crown = -0.06 * r * r * (1.0 - s);
    let h = plateau + undulation + cliff_detail + river_shelf + court_crown;

    let bedrock = if s < 0.62 { 255u8 } else { 0u8 };
    (round(h) as i64, bedrock)
}

/// A steep coastal headland: a broad upper shelf with sharp cliffs on the east
/// and south sides and a gentler landward approach to the west and north.
///
/// The grassy upper shelf carries only soft, low-frequency FBM hills, while the
/// cliff faces get higher-frequency rocky outcrops. Nothing here is periodic in
/// X and Z, so the ground reads as natural ground rather than a sine-wave grid.
fn coastal_headland_sample(seed: u64, x_mm: i64, z_mm: i64) -> (i64, u8) {
    let x = x_mm as f64 / 1000.0;
    let z = z_mm as f64 / 1000.0;

    let east = smoothstep((x - 34.0) / 22.0);
    let south = smoothstep((-z - 30.0) / 24.0);
    let cliff = east.max(south);
    let shelf = 17_500.0 - 31_000.0 * cliff;
    let rolling = 520.0 * fbm2(seed ^ 0x0000_0000_00C0_A57A, x, z) * (1.0 - cliff);
    let outcrops =
        1_050.0 * fbm2(seed ^ 0x0000_0000_00C1_5F00, x * 1.9, z * 1.9) * cliff * (1.0 - cliff);
    let sea_shelf = -2_500.0 * cliff * cliff;
    let h = shelf + rolling + outcrops + sea_shelf;

    // Grass turf (24) across the upper shelf, bare rock (255) only where the
    // sea cliffs are actually steep, and soft sediment on the sea floor.
    let bedrock = if cliff < 0.32 {
        24u8
    } else if cliff < 0.97 {
        255u8
    } else {
        16u8
    };
    (round(h) as i64, bedrock)
}

/// A low limestone island plateau surrounded by a flat shallow lake basin.
fn lake_island_sample(seed: u64, x_mm: i64, z_mm: i64) -> (i64, u8) {
    let x = x_mm as f64 / 1000.0;
    let z = z_mm as f64 / 1000.0;

    let r = sqrt(x * x + z * z);
    let shore = smoothstep((r - 26.0) / 26.0);
    let plateau = 4_200.0 - 7_600.0 * shore;
    let undulation = 250.0 * fbm2(seed ^ 0x0000_0000_004E_15A0, x, z) * (1.0 - shore);
    let lake_ripple = 55.0 * fbm2(seed ^ 0x0000_0000_004E_15B0, x * 2.4, z * 2.4) * shore;
    let h = plateau + undulation + lake_ripple;

    // The limestone island is rock; the shallow lake bed is soft sediment.
    let bedrock = if shore < 0.55 { 255u8 } else { 40u8 };
    (round(h) as i64, bedrock)
}

/// Plan outline of the 1771 Bohus star-bastion enceinte, in metres, tracing the
/// outer wall centreline. The 17 vertices run clockwise from the NW gate at
/// `[-34, 6]` around the acute Svingelen arrowhead, the Nederplatt salient, the
/// sharp Skarpe Nord horn, the Våghals ramparts and the Kyrkotornet salient,
/// closing back at the gate.
///
/// The analytic terrain seats this entire footprint on solid granite, so the
/// terrain module owns the shape as data rather than importing the fixture.
const BOHUS_STAR_POLYGON_M: [[f64; 2]; 17] = [
    [-34.0, 6.0],
    [-52.0, -6.0],
    [-32.0, -18.0],
    [-22.0, -14.0],
    [-16.0, -34.0],
    [6.0, -28.0],
    [10.0, -16.0],
    [20.0, -20.0],
    [28.0, -30.0],
    [52.0, -36.0],
    [38.0, -4.0],
    [34.0, 10.0],
    [14.0, 12.0],
    [4.0, 30.0],
    [-32.0, 28.0],
    [-38.0, 18.0],
    [-30.0, 12.0],
];

/// Level granite shelf that surrounds every wall segment and corner, in metres.
///
/// The wall centreline sits on the polygon itself, so a ten-metre margin means
/// that even a battered curtain with its plinth and a gatehouse drum are always
/// fully on rock: there is no cliff undercut beneath any part of the enceinte.
const BOHUS_SHELF_MARGIN_M: f64 = 10.0;

/// Horizontal run over which the crag falls away from the shelf to the river,
/// in metres. A fourteen-metre rocky hillside replaces the old near-vertical
/// cake-mesa wall, so the island reads as a natural granite crag.
const BOHUS_CRAG_SLOPE_M: f64 = 14.0;

/// The star-bastion plan outline, exposed for terrain tests.
fn bohus_star_polygon() -> &'static [[f64; 2]; 17] {
    &BOHUS_STAR_POLYGON_M
}

/// Even-odd ray cast: true when `(x, z)` lies inside `polygon`.
fn point_in_polygon(x: f64, z: f64, polygon: &[[f64; 2]]) -> bool {
    let mut inside = false;
    let n = polygon.len();
    let mut j = n - 1;
    for i in 0..n {
        let [xi, zi] = polygon[i];
        let [xj, zj] = polygon[j];
        if (zi > z) != (zj > z) && x < (xj - xi) * (z - zi) / (zj - zi) + xi {
            inside = !inside;
        }
        j = i;
    }
    inside
}

/// Shortest distance from `(px, pz)` to one line segment.
fn segment_distance(px: f64, pz: f64, ax: f64, az: f64, bx: f64, bz: f64) -> f64 {
    let abx = bx - ax;
    let abz = bz - az;
    let denom = abx * abx + abz * abz;
    let t = if denom <= f64::EPSILON {
        0.0
    } else {
        (((px - ax) * abx + (pz - az) * abz) / denom).clamp(0.0, 1.0)
    };
    let dx = ax + abx * t - px;
    let dz = az + abz * t - pz;
    sqrt(dx * dx + dz * dz)
}

/// Shortest distance from `(x, z)` to the polygon boundary, in metres.
fn polygon_distance(x: f64, z: f64, polygon: &[[f64; 2]]) -> f64 {
    let mut best = f64::INFINITY;
    let n = polygon.len();
    for i in 0..n {
        let [ax, az] = polygon[i];
        let [bx, bz] = polygon[(i + 1) % n];
        best = best.min(segment_distance(x, z, ax, az, bx, bz));
    }
    best
}

/// How much of the fortified granite top covers `(x, z)`.
///
/// The 1771 star-bastion footprint sits exactly on the polygon, so every wall
/// and gatehouse point is guaranteed a level seat. The mask is `1.0` for the
/// whole wall line plus a ten-metre level rocky margin on each side, then ramps
/// down across a fourteen-metre rocky hillside to the river bed. The wide shelf
/// keeps every wall segment and corner — including the acute salient tips — on
/// solid rock with no cliff undercut.
fn bohus_star_ground_mask(x: f64, z: f64) -> f64 {
    let polygon = bohus_star_polygon();
    let distance = polygon_distance(x, z, polygon);
    let outside = if point_in_polygon(x, z, polygon) {
        0.0
    } else {
        distance
    };
    smoothstep((BOHUS_SHELF_MARGIN_M + BOHUS_CRAG_SLOPE_M - outside) / BOHUS_CRAG_SLOPE_M)
}

/// Height of the granite top in metres at the along-axis coordinate `a`.
///
/// The SW inner citadel (a ≤ 14 m) is a flat `+18.0 m` summit; the NE outer
/// ward and the Konsten shelf (a ≥ 22 m) are a flat `+14.0 m` terrace. The
/// eight-metre band between them is a smooth terrace step.
fn bohus_terrace_height_m(a: f64) -> f64 {
    14.0 + 4.0 * (1.0 - smoothstep((a - 14.0) / 8.0))
}

/// The Bagaholmen crag at the fork of the Göta älv and Nordre älv.
///
/// Two directional river channels flank the elongated granite island:
/// *Nordre älv* runs along the north side and *Göta älv* along the south side.
/// Both channels run the full width of the 240 x 240 m tile, so the water flows
/// off the east and west edges rather than closing into a rectangular lake. The
/// far banks are organic, FBM-wobbled slopes rather than straight lines. The
/// island is tilted about 18° NE-SW, and its top is derived directly from the
/// 1771 star-bastion plan: the entire enceinte plus a ten-metre level rocky
/// margin sits on solid granite, with the SW inner citadel at `+18.0 m` and the
/// NE outer ward and Konsten shelf at `+14.0 m`. Beyond the shelf the crag falls
/// away across a fourteen-metre rocky hillside of bare granite ledges, tapering
/// to mossy granite and grass at the waterline, and rolling forested banks rise
/// on both the north and south shores.
fn bohus_bagaholmen_sample(seed: u64, x_mm: i64, z_mm: i64) -> (i64, u8) {
    let x = x_mm as f64 / 1000.0;
    let z = z_mm as f64 / 1000.0;

    // Elongated island axis, tilted 18° NE-SW. `a` runs from the SW inner
    // citadel (negative) to the NE outer ward (positive).
    let cos_tilt = 0.951_056_516_295_153_6_f64;
    let sin_tilt = 0.309_016_994_374_947_45_f64;
    let a = x * cos_tilt - z * sin_tilt;

    // Every point on or within the star-bastion plan sits on level granite.
    let island = bohus_star_ground_mask(x, z);
    let terrace = 1000.0 * bohus_terrace_height_m(a);
    // Rocky ledges break up the hillside: the detail is strongest half way down
    // the slope and vanishes on both the level shelf and the river bed.
    let ledges =
        1_250.0 * fbm2(seed ^ 0x0000_B0A5_0000_0006, x * 1.35, z * 1.35) * island * (1.0 - island);
    let top = terrace + ledges;

    // Rolling forested banks beyond the two channels. The bank line is pushed
    // out by low-frequency noise so the shore is a natural, wavy edge instead of
    // a rectangular lake wall; the river itself stays wide and flat.
    let bank_relief = fbm2(seed ^ 0x0000_B0A5_0000_0003, x * 0.8, z * 0.8);
    let bank_height = (9_000.0 + 5_000.0 * bank_relief).clamp(5_000.0, 14_000.0);
    let north_wobble = 8.0 * (0.5 + 0.5 * fbm2(seed ^ 0x0000_B0A5_0000_0007, x * 0.32, z * 0.04));
    let south_wobble = 8.0 * (0.5 + 0.5 * fbm2(seed ^ 0x0000_B0A5_0000_0008, x * 0.31, z * 0.04));
    let north_bank = smoothstep((-z - 74.0 - north_wobble) / 26.0);
    let south_bank = smoothstep((z - 74.0 - south_wobble) / 26.0);
    let bank = north_bank.max(south_bank);

    let river_ripple = 90.0 * fbm2(seed ^ 0x0000_B0A5_0000_0004, x * 1.6, z * 1.6) * (1.0 - island);
    let riverbed = -5_500.0 + river_ripple;

    let crag = riverbed + (top - riverbed) * island;
    let shore = riverbed + (bank_height - riverbed) * bank;
    let h = crag.max(shore);

    // Rock palette, tuned for the terrain shader's `max(mask, baked)` blend:
    // the level island top is mossy granite (80), the steep upper ledges of the
    // hillside are bare granite (255), the lower apron grades from mossy granite
    // to grass at the waterline, the outer banks are lush forest floor (14), and
    // the river bed is soft sediment (40).
    let bedrock = if island >= 0.985 {
        80u8
    } else if island > 0.42 {
        255u8
    } else if island > 0.05 {
        if h < 2_000.0 {
            24u8
        } else {
            80u8
        }
    } else if bank > 0.35 {
        14u8
    } else {
        40u8
    };
    (round(h) as i64, bedrock)
}

/// Low glacial moraine island in Lithuania's Lake Galvė, the site of Trakai
/// Island Castle.
///
/// Water level sits at `0.0 m`. Two distinct island lobes rise out of the calm
/// lakebed (`-4.2 m`), separated by a carved ~9 m internal defensive water moat
/// along `z ∈ [-14, -6]`:
/// - **Foreburg lobe (South/West):** flat `+1.80 m` glacial lawn seating the
///   trapezoidal outer foreburg, its 3 corner round artillery towers, the South
///   Gatehouse and a grassy lakeside apron.
/// - **Ducal Palace lobe (North/East):** slightly raised `+2.60 m` plateau
///   seating the 33 m Donjon, twin Ducal Palace wings and inner perimeter wall.
/// - **Wooded satellite islets:** two low glacial islets in the lake to the
///   east and northwest (matching the real Lake Galvė archipelago) plus a
///   southern peninsula bridgehead where the long wooden footbridge lands.
fn trakai_island_sample(seed: u64, x_mm: i64, z_mm: i64) -> (i64, u8) {
    let x = x_mm as f64 / 1000.0;
    let z = z_mm as f64 / 1000.0;

    let shore_wobble = fbm2(seed ^ 0x0000_7A4A_0001, x * 0.72, z * 0.72) * 5.2
        + fbm2(seed ^ 0x0000_7A4A_0002, x * 1.9, z * 1.9) * 1.6;

    // 1) South/West Foreburg island lobe: covers the trapezoidal foreburg
    //    ([-31..+21] x [-4..+31]) plus a generous grassy lakeside lawn apron.
    let foreburg_poly: &[[f64; 2]] = &[
        [-38.0, -4.0],
        [15.0, -4.0],
        [30.0, 29.0],
        [24.0, 42.0],
        [-2.0, 45.0],
        [-33.0, 40.0],
    ];
    let fb_dist = if point_in_polygon(x, z, foreburg_poly) {
        0.0
    } else {
        polygon_distance(x, z, foreburg_poly)
    };
    let foreburg_mask = smoothstep((9.5 + shore_wobble - fb_dist) / 10.5);

    // 2) North/East Ducal Palace island lobe: raised slightly higher (+2.6 m)
    //    across the internal moat at z ∈ [-48, -14].
    let palace_poly: &[[f64; 2]] = &[[-20.0, -14.0], [24.0, -14.0], [26.0, -46.0], [-18.0, -48.0]];
    let pal_dist = if point_in_polygon(x, z, palace_poly) {
        0.0
    } else {
        polygon_distance(x, z, palace_poly)
    };
    let palace_mask = smoothstep((8.5 + shore_wobble * 0.85 - pal_dist) / 9.5);

    // 3) Small southern wooded cape curving SE off the foreburg (visible in
    //    aerial references IMG_0519 & IMG_0516).
    let cape_dx = (x - 28.0) / 13.0;
    let cape_dz = (z - 56.0) / 16.0;
    let cape_r = sqrt(cape_dx * cape_dx + cape_dz * cape_dz);
    let cape_mask = smoothstep((1.15 + shore_wobble * 0.04 - cape_r) / 0.55);

    // 4) Wooded satellite islets in Lake Galvė:
    //    - East islet (~66 m east, visible directly right of the palace in IMG_0519)
    let east_dx = (x - 68.0) / 16.0;
    let east_dz = (z + 10.0) / 22.0;
    let east_islet = smoothstep(
        (1.05 + shore_wobble * 0.03 - sqrt(east_dx * east_dx + east_dz * east_dz)) / 0.45,
    );
    //    - Northwest islet (visible behind the castle across the water)
    let nw_dx = (x + 76.0) / 21.0;
    let nw_dz = (z + 68.0) / 15.0;
    let nw_islet =
        smoothstep((1.05 + shore_wobble * 0.03 - sqrt(nw_dx * nw_dx + nw_dz * nw_dz)) / 0.45);

    // 5) Southern bridgehead mainland shore (z >= +96 m) where the wooden
    //    approach footbridge lands.
    let south_shore = smoothstep((z - (96.0 + shore_wobble * 0.7)) / 10.0)
        * smoothstep((44.0 - (x + 2.0).abs()) / 24.0);

    // Combine land masses: palace sits at +2.6 m, foreburg at +1.8 m, islets
    // and southern cape at +1.4..+1.7 m, lakebed at -4.2 m.
    let lakebed_m: f64 = -4.2;
    let mut height_m: f64 = lakebed_m;
    height_m = height_m.max(lakebed_m + (1.80 - lakebed_m) * foreburg_mask);
    height_m = height_m.max(lakebed_m + (2.60 - lakebed_m) * palace_mask);
    height_m = height_m.max(lakebed_m + (1.45 - lakebed_m) * cape_mask);
    height_m = height_m.max(lakebed_m + (1.50 - lakebed_m) * east_islet);
    height_m = height_m.max(lakebed_m + (1.75 - lakebed_m) * nw_islet);
    height_m = height_m.max(lakebed_m + (1.65 - lakebed_m) * south_shore);

    // 6) Carve the internal defensive water moat (~9 m wide) along z ∈ [-14.2, -5.2]
    //    between the Foreburg and the Ducal Palace so water clearly separates
    //    both halves of the island.
    let moat_z_band = smoothstep((z - (-15.0)) / 2.2) * (1.0 - smoothstep((z - (-5.2)) / 2.2));
    let moat_x_band = smoothstep((x - (-42.0)) / 6.0) * (1.0 - smoothstep((x - 32.0) / 6.0));
    let moat_cut = moat_z_band * moat_x_band;
    if moat_cut > 0.001 {
        let moat_floor = -2.2;
        height_m = height_m * (1.0 - moat_cut) + moat_floor * moat_cut;
    }

    // Gentle glacial meadow undulation only outside the flat castle footprints.
    let castle_flat = if fb_dist < 2.0 || pal_dist < 2.0 {
        0.0
    } else {
        1.0
    };
    let ripple = fbm2(seed ^ 0x0000_7A4A_0003, x * 1.4, z * 1.4) * 0.22 * castle_flat;
    height_m += ripple;

    let height_mm = round(height_m * 1000.0) as i64;
    // Low glacial moraine island: grassy earth, almost no exposed cliff bedrock.
    let bedrock: u8 = if height_m < 0.25 { 24 } else { 8 };
    (height_mm.clamp(MIN_HEIGHT_MM, MAX_HEIGHT_MM), bedrock)
}

/// Deterministic 2D value noise plus four-octave fractional Brownian motion,
/// returning a value in `[-1.0, 1.0]`.
///
/// The lattice hash is pure integer mixing and the interpolation uses
/// [`libm::floor`] only, so `fbm2` is bit-identical on every platform. It
/// replaces the old `sin(x) * cos(z)` terrain ripples, which produced obvious
/// diagonal corrugated stripes across every site.
pub fn fbm2(seed: u64, x_m: f64, z_m: f64) -> f64 {
    // Base wavelength ~28 m, four octaves down to ~3.5 m detail.
    let mut x = x_m * (1.0 / 28.0);
    let mut z = z_m * (1.0 / 28.0);
    let mut amplitude = 0.5;
    let mut total = 0.0;
    let mut norm = 0.0;
    for octave in 0..4u64 {
        total += amplitude * value_noise2(seed ^ octave.wrapping_mul(0x9E37_79B9_7F4A_7C15), x, z);
        norm += amplitude;
        amplitude *= 0.5;
        x *= 2.0;
        z *= 2.0;
    }
    total / norm
}

/// Bilinearly interpolated value noise on the integer lattice, `[-1.0, 1.0]`.
fn value_noise2(seed: u64, x: f64, z: f64) -> f64 {
    let xi = floor(x) as i64;
    let zi = floor(z) as i64;
    let tx = smoothstep(x - xi as f64);
    let tz = smoothstep(z - zi as f64);

    let n00 = hash2(seed, xi, zi);
    let n10 = hash2(seed, xi + 1, zi);
    let n01 = hash2(seed, xi, zi + 1);
    let n11 = hash2(seed, xi + 1, zi + 1);

    let top = n00 + (n10 - n00) * tx;
    let bottom = n01 + (n11 - n01) * tx;
    top + (bottom - top) * tz
}

/// Hash one integer lattice point to a deterministic value in `[-1.0, 1.0]`.
fn hash2(seed: u64, ix: i64, iz: i64) -> f64 {
    let mut h = seed
        ^ (ix as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15)
        ^ (iz as u64).wrapping_mul(0xC2B2_AE3D_27D4_EB4F);
    h ^= h >> 30;
    h = h.wrapping_mul(0xBF58_476D_1CE4_E5B9);
    h ^= h >> 27;
    h = h.wrapping_mul(0x94D0_49BB_1331_11EB);
    h ^= h >> 31;
    // Top 53 bits give an exact double in [0, 1), mapped to [-1, 1).
    (h >> 11) as f64 * (1.0 / 9_007_199_254_740_992.0) * 2.0 - 1.0
}

fn smoothstep(value: f64) -> f64 {
    let t = value.clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

/// How far the ditch lowers the ground at a plan point, in millimetres.
fn ditch_cut_mm(ditch: &Ditch, x_mm: i64, z_mm: i64) -> i64 {
    let ax = ditch.start_mm[0] as f64;
    let az = ditch.start_mm[1] as f64;
    let bx = ditch.end_mm[0] as f64;
    let bz = ditch.end_mm[1] as f64;
    let px = x_mm as f64;
    let pz = z_mm as f64;
    let abx = bx - ax;
    let abz = bz - az;
    let denom = abx * abx + abz * abz;
    let t = if denom <= f64::EPSILON {
        0.0
    } else {
        (((px - ax) * abx + (pz - az) * abz) / denom).clamp(0.0, 1.0)
    };
    let dx = ax + abx * t - px;
    let dz = az + abz * t - pz;
    let distance = sqrt(dx * dx + dz * dz);

    let half = ditch.width_mm.max(1) as f64 * 0.5;
    if distance >= half {
        return 0;
    }
    // Trapezoidal profile: a flat floor over the inner quarter, then a
    // straight scree slope out to the original ground.
    let flat = (half * 0.25).max(1.0);
    let depth = ditch.depth_mm.max(0) as f64;
    let cut = if distance <= flat {
        depth
    } else {
        depth * (half - distance) / (half - flat)
    };
    round(cut.max(0.0)) as i64
}

/// Apply one terrain sculpt to a cached height grid in place.
///
/// The falloff is the smooth raised-cosine `0.5 * (1 + cos(pi * d / r))`, so
/// the brush meets the surrounding ground with no hard seam. All trigonometry
/// goes through `libm` so the result is identical on every platform.
fn apply_terrain_sculpt(terrain: &mut SiteTerrain, sculpt: &TerrainSculpt) {
    let radius = sculpt.radius_mm.max(1) as f64;
    let cx = sculpt.centre_mm[0] as f64;
    let cz = sculpt.centre_mm[1] as f64;
    let res = terrain.res;
    let snapshot = if sculpt.kind == TerrainBrushKind::Smooth {
        Some(terrain.heights_mm.clone())
    } else {
        None
    };

    for iz in 0..res {
        let z_mm = terrain.origin_mm + iz as i64 * terrain.cell_mm;
        for ix in 0..res {
            let x_mm = terrain.origin_mm + ix as i64 * terrain.cell_mm;
            let dx = x_mm as f64 - cx;
            let dz = z_mm as f64 - cz;
            let distance = libm::sqrt(dx * dx + dz * dz);
            if distance >= radius {
                continue;
            }
            let falloff = 0.5 * (1.0 + libm::cos(std::f64::consts::PI * distance / radius));
            let index = iz * res + ix;
            let current = terrain.heights_mm[index];
            let sculpted = match sculpt.kind {
                TerrainBrushKind::Raise => {
                    current + libm::round(sculpt.delta_mm as f64 * falloff) as i64
                }
                TerrainBrushKind::Lower => {
                    current - libm::round(sculpt.delta_mm as f64 * falloff) as i64
                }
                TerrainBrushKind::Flatten => {
                    let target = sculpt.delta_mm as f64;
                    current + libm::round((target - current as f64) * falloff) as i64
                }
                TerrainBrushKind::Smooth => {
                    let heights = snapshot.as_ref().expect("smooth snapshot");
                    let mean = neighbourhood_mean(heights, res, ix, iz);
                    let strength = sculpt.delta_mm as f64 / 1000.0;
                    current + libm::round((mean - current as f64) * strength * falloff) as i64
                }
            };
            terrain.heights_mm[index] = sculpted.clamp(MIN_HEIGHT_MM, MAX_HEIGHT_MM);
        }
    }
}

/// Mean of the 3×3 neighbourhood around `(ix, iz)`, ignoring the snapshot out
/// of bounds by clamping to the grid edge.
fn neighbourhood_mean(heights: &[i64], res: usize, ix: usize, iz: usize) -> f64 {
    let mut sum = 0i64;
    let mut count = 0i64;
    for dz in -1i64..=1 {
        for dx in -1i64..=1 {
            let sample_x = (ix as i64 + dx).clamp(0, res as i64 - 1) as usize;
            let sample_z = (iz as i64 + dz).clamp(0, res as i64 - 1) as usize;
            sum += heights[sample_z * res + sample_x];
            count += 1;
        }
    }
    sum as f64 / count as f64
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Raw bedrock sample at an exact grid point, for palette assertions.
    fn bedrock_value(terrain: &SiteTerrain, x_mm: i64, z_mm: i64) -> u8 {
        let ix = ((x_mm - terrain.origin_mm) / terrain.cell_mm) as usize;
        let iz = ((z_mm - terrain.origin_mm) / terrain.cell_mm) as usize;
        terrain.bedrock[iz * terrain.res + ix]
    }

    #[test]
    fn grid_is_deterministic() {
        let a = SiteTerrain::new(7);
        let b = SiteTerrain::new(7);
        assert_eq!(a.heights_mm, b.heights_mm);
        assert_eq!(a.bedrock, b.bedrock);
    }

    #[test]
    fn plateau_is_bedrock_and_valley_is_lower() {
        let terrain = SiteTerrain::m0a_promontory();
        let centre = terrain.height_mm(0, 0);
        let cliff = terrain.height_mm(70_000, 0);
        assert!(terrain.bedrock_mask(0, 0));
        assert!(centre > cliff);
    }

    #[test]
    fn normals_are_unit_length() {
        let terrain = SiteTerrain::m0a_promontory();
        for (x, z) in [(0.0, 0.0), (20.0, 10.0), (-40.0, 30.0)] {
            let n = terrain.normal_at(x, z);
            let length = (n[0] * n[0] + n[1] * n[1] + n[2] * n[2]).sqrt();
            assert!((length - 1.0).abs() < 1.0e-4, "normal length {length}");
            assert!(n[1] > 0.0);
        }
    }

    #[test]
    fn mesh_has_valid_indices() {
        let terrain = SiteTerrain::with_grid(3, -20_000, 1_000, 41);
        let mesh = terrain.terrain_mesh();
        assert_eq!(mesh.positions.len(), 41 * 41);
        assert_eq!(mesh.normals.len(), mesh.positions.len());
        assert_eq!(mesh.uvs.len(), mesh.positions.len());
        assert_eq!(mesh.colors.len(), mesh.positions.len());
        assert!(!mesh.indices.is_empty());
        for index in mesh.indices {
            assert!(index >= 0 && (index as usize) < mesh.positions.len());
        }
    }

    #[test]
    fn all_curated_sites_are_deterministic_and_finite() {
        let sites = SiteTerrain::list_sites();
        assert_eq!(sites.len(), 5);
        let ids: Vec<&str> = sites.iter().map(|site| site.id.as_str()).collect();
        assert_eq!(
            ids,
            vec![
                "m0a_promontory",
                "coastal_headland",
                "lake_island",
                "bohus_bagaholmen",
                "trakai_island",
            ]
        );
        for info in &sites {
            assert!(!info.name.is_empty());
            assert!(!info.description.is_empty());
            assert!(info.latitude_deg.is_finite());
            assert!(!info.landforms.is_empty());
            let a = SiteTerrain::for_site(&info.id).expect("known site");
            let b = SiteTerrain::for_site(&info.id).expect("known site");
            assert_eq!(a.heights_mm, b.heights_mm);
            assert_eq!(a.bedrock, b.bedrock);
            let mesh = a.terrain_mesh();
            for position in &mesh.positions {
                assert!(
                    position[0].is_finite() && position[1].is_finite() && position[2].is_finite()
                );
            }
        }
        assert!(SiteTerrain::for_site("not_a_site").is_none());
    }

    #[test]
    fn coastal_headland_drops_on_two_sides_and_lake_is_flat() {
        let headland = SiteTerrain::for_site("coastal_headland").unwrap();
        let shelf = headland.height_mm(0, 0);
        assert!(headland.height_mm(90_000, 0) < shelf - 10_000);
        assert!(headland.height_mm(0, -90_000) < shelf - 10_000);
        assert!(headland.height_mm(-60_000, 60_000) > shelf - 4_000);

        let lake = SiteTerrain::for_site("lake_island").unwrap();
        let island = lake.height_mm(0, 0);
        let basin = lake.height_mm(80_000, 0);
        assert!(island > basin + 4_000);
        assert!((lake.height_mm(80_000, 0) - lake.height_mm(75_000, 20_000)).abs() < 1_500);
    }

    #[test]
    fn bohus_bagaholmen_has_a_tilted_crag_forked_rivers_and_forested_banks() {
        let terrain = SiteTerrain::for_site("bohus_bagaholmen").unwrap();
        // SW inner-citadel summit at +18 m, level across the court.
        assert_eq!(terrain.height_mm(0, 0), 18_000);
        assert_eq!(terrain.height_mm(-22_000, 14_000), 18_000);
        assert_eq!(terrain.height_mm(-30_000, -10_000), 18_000);

        // NE outer ward / Konsten terrace at +14 m, wide enough for the 1771
        // pointed star-bastions.
        assert_eq!(terrain.height_mm(20_000, -10_000), 14_000);
        assert_eq!(terrain.height_mm(28_000, -20_000), 14_000);
        assert_eq!(terrain.height_mm(30_000, -21_000), 14_000);

        // Two directional channels: Nordre älv north and Göta älv south run all
        // the way off the east, west, and outer tile edges instead of closing
        // into a circular pond.
        for (x, z) in [
            (0, -70_000),
            (0, 70_000),
            (110_000, 0),
            (-110_000, 0),
            (75_000, 0),
            (-75_000, 0),
        ] {
            let height = terrain.height_mm(x, z);
            assert!(
                (-6_500..=-4_500).contains(&height),
                "river sample at ({x}, {z}) was {height}"
            );
        }

        // The fork closes west and east of the elongated island: no dry ridge
        // joins the crag to the tile edge.
        assert!(terrain.height_mm(75_000, 0) < 0);
        assert!(terrain.height_mm(-75_000, 0) < 0);

        // Rolling forested banks north and south of the channels, between +5 m
        // and +14 m so no bank becomes a bare rock wall.
        for (x, z) in [(0, 110_000), (0, -110_000)] {
            let height = terrain.height_mm(x, z);
            assert!(
                (5_000..=14_000).contains(&height),
                "bank sample at ({x}, {z}) was {height}"
            );
        }

        // Rock palette: mossy granite (80) on the island top, bare granite
        // (255) only on the steep crag faces, forest floor (14) on the outer
        // banks, and soft sediment (40) in the river beds.
        assert_eq!(bedrock_value(&terrain, 0, 0), 80);
        assert_eq!(bedrock_value(&terrain, 20_000, -10_000), 80);
        assert_eq!(bedrock_value(&terrain, 0, -110_000), 14);
        assert_eq!(bedrock_value(&terrain, 0, 110_000), 14);
        assert_eq!(bedrock_value(&terrain, 0, -70_000), 40);
        assert_eq!(bedrock_value(&terrain, 0, 70_000), 40);
        let mut cliff_found = false;
        for z in (-48_000..=-30_000).step_by(1_000) {
            if bedrock_value(&terrain, 0, z) == 255 {
                cliff_found = true;
                break;
            }
        }
        assert!(cliff_found, "the north crag face is not bare granite");
    }

    #[test]
    fn bohus_star_bastion_footprint_seats_on_solid_level_granite() {
        let terrain = SiteTerrain::for_site("bohus_bagaholmen").unwrap();
        let polygon = bohus_star_polygon();
        let cos_tilt = 0.951_056_516_295_153_6_f64;
        let sin_tilt = 0.309_016_994_374_947_45_f64;

        let n = polygon.len();
        for i in 0..n {
            let [ax, az] = polygon[i];
            let [bx, bz] = polygon[(i + 1) % n];
            let mx = (ax + bx) * 0.5;
            let mz = (az + bz) * 0.5;
            // Outward-ish perpendicular to the wall, 4 m clear of the line.
            let dx = bx - ax;
            let dz = bz - az;
            let len = sqrt(dx * dx + dz * dz);
            let nx = -dz / len;
            let nz = dx / len;

            for (sx, sz) in [
                (ax, az),
                (mx, mz),
                (mx + nx * 4.0, mz + nz * 4.0),
                (mx - nx * 4.0, mz - nz * 4.0),
            ] {
                let a = sx * cos_tilt - sz * sin_tilt;
                let expected = round(1000.0 * bohus_terrace_height_m(a)) as i64;
                let height = terrain.height_mm((sx * 1000.0) as i64, (sz * 1000.0) as i64);
                assert!(
                    (height - expected).abs() <= 150,
                    "star-bastion point ({sx}, {sz}) sat at {height} mm, expected {expected} mm"
                );
                assert_eq!(
                    bedrock_value(&terrain, (sx * 1000.0) as i64, (sz * 1000.0) as i64),
                    80,
                    "star-bastion point ({sx}, {sz}) is not on the granite top"
                );
            }
        }
    }

    #[test]
    fn fbm2_is_deterministic_bounded_and_non_periodic() {
        for (x, z) in [(0.0, 0.0), (12.5, -7.25), (103.0, 44.0)] {
            let value = fbm2(42, x, z);
            assert!((-1.0..=1.0).contains(&value), "fbm2({x}, {z}) was {value}");
            assert_eq!(value, fbm2(42, x, z), "fbm2 must be deterministic");
        }
        // Neighbouring samples must genuinely differ: this is what removes the
        // regular diagonal bands the old sine terms produced.
        assert_ne!(fbm2(42, 10.0, 0.0), fbm2(42, 20.0, 0.0));
        assert_ne!(fbm2(42, 0.0, 10.0), fbm2(42, 0.0, 20.0));
    }

    #[test]
    fn ditches_lower_the_ground_and_leave_the_original_terrain_untouched() {
        let terrain = SiteTerrain::m0a_promontory();
        let before = terrain.height_mm(0, 5_000);
        let ditch = Ditch::new(1, "Test ditch", [0, 0], [0, 10_000], 4_000, 2_000);
        let carved = terrain.with_ditches(&[&ditch]);
        assert_eq!(terrain.height_mm(0, 5_000), before);
        let after = carved.height_mm(0, 5_000);
        assert_eq!(after, before - 2_000);
        assert_eq!(
            carved.height_mm(20_000, 5_000),
            terrain.height_mm(20_000, 5_000)
        );
        assert!(!carved.bedrock_mask(0, 5_000));
        assert_eq!(carved.with_ditches(&[]).heights_mm, carved.heights_mm);
    }

    #[test]
    fn raise_and_lower_sculpts_apply_in_id_order_and_are_deterministic() {
        let terrain = SiteTerrain::with_grid(7, -30_000, 1_000, 61);
        let before = terrain.height_mm(0, 0);
        let raise = TerrainSculpt::new(1, "Raise", TerrainBrushKind::Raise, [0, 0], 12_000, 3_000);
        let lower = TerrainSculpt::new(2, "Lower", TerrainBrushKind::Lower, [0, 0], 12_000, 2_000);

        let a = terrain.with_earthworks(&[], &[&raise, &lower]);
        let b = terrain.with_earthworks(&[], &[&lower, &raise]);
        assert_eq!(
            a.heights_mm, b.heights_mm,
            "id order must not depend on slice order"
        );
        assert_eq!(a.height_mm(0, 0), before + 1_000);
        assert_eq!(
            a.height_mm(30_000, 30_000),
            terrain.height_mm(30_000, 30_000)
        );
        assert_eq!(terrain.height_mm(0, 0), before, "original is untouched");
    }

    #[test]
    fn flatten_sculpt_reaches_its_target_at_the_centre_and_falls_off_smoothly() {
        let terrain = SiteTerrain::with_grid(7, -30_000, 1_000, 61);
        let flatten = TerrainSculpt::new(
            1,
            "Flatten",
            TerrainBrushKind::Flatten,
            [0, 0],
            10_000,
            12_000,
        );
        let flattened = terrain.with_earthworks(&[], &[&flatten]);
        assert_eq!(flattened.height_mm(0, 0), 12_000);
        // At the brush rim the ground is unchanged.
        assert_eq!(flattened.height_mm(10_000, 0), terrain.height_mm(10_000, 0));
        // Part way out it is blended between the original and the target.
        let original = terrain.height_mm(5_000, 0);
        let blended = flattened.height_mm(5_000, 0);
        assert!(blended > original.min(12_000) && blended < original.max(12_000));
    }

    #[test]
    fn smooth_sculpt_softens_the_centre_toward_the_neighbourhood_mean() {
        let mut terrain = SiteTerrain::with_grid(7, -5_000, 1_000, 11);
        let centre = 5 * 11 + 5;
        let spike = terrain.heights_mm[centre] + 6_000;
        terrain.heights_mm[centre] = spike;
        let smooth =
            TerrainSculpt::new(1, "Smooth", TerrainBrushKind::Smooth, [0, 0], 3_000, 1_000);
        let smoothed = terrain.with_earthworks(&[], &[&smooth]);
        assert!(smoothed.height_mm(0, 0) < spike);
        assert_eq!(
            smoothed.heights_mm,
            terrain.with_earthworks(&[], &[&smooth]).heights_mm
        );
    }

    #[test]
    fn sculpted_heights_are_clamped_to_the_supported_range() {
        let terrain = SiteTerrain::with_grid(7, -5_000, 1_000, 11);
        let sculpts: Vec<TerrainSculpt> = (0..20)
            .map(|id| TerrainSculpt::new(id, "Dig", TerrainBrushKind::Lower, [0, 0], 5_000, 10_000))
            .collect();
        let refs: Vec<&TerrainSculpt> = sculpts.iter().collect();
        let lowered = terrain.with_earthworks(&[], &refs);
        assert!(lowered
            .heights_mm
            .iter()
            .all(|&height| (MIN_HEIGHT_MM..=MAX_HEIGHT_MM).contains(&height)));
        assert_eq!(lowered.height_mm(0, 0), MIN_HEIGHT_MM);
    }

    #[test]
    fn sculpts_are_applied_before_ditches() {
        let terrain = SiteTerrain::with_grid(7, -10_000, 1_000, 21);
        let raise = TerrainSculpt::new(1, "Raise", TerrainBrushKind::Raise, [0, 0], 6_000, 2_000);
        let ditch = Ditch::new(2, "Ditch", [0, -10_000], [0, 10_000], 2_000, 1_000);
        let both = terrain.with_earthworks(&[&ditch], &[&raise]);
        let sculpted = terrain.with_earthworks(&[], &[&raise]);
        assert_eq!(
            both.height_mm(0, 0),
            (sculpted.height_mm(0, 0) - 1_000).clamp(MIN_HEIGHT_MM, MAX_HEIGHT_MM)
        );
    }
}
