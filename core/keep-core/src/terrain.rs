//! Procedural site terrain.
//!
//! `SiteTerrain` is the authority for ground height and bedrock. The M0a site
//! is an analytical promontory: a broad rock plateau with a cliff falling to a
//! river shelf. Heights are sampled onto a regular integer-millimetre grid so
//! every consumer (masonry, mesh AO, picking later) sees exactly the same
//! ground, and so sampling is cheap enough to bake vertex AO at 200k blocks.

use crate::document::{Ditch, TerrainBrushKind, TerrainSculpt, CASTLE_SEED};
use libm::{cos, floor, round, sin, sqrt};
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
            / (2.0 * e_mm as f32 / 1000.0);
        let dhdz = (self.height_mm(x_mm, z_mm + e_mm) - self.height_mm(x_mm, z_mm - e_mm)) as f32
            / (2.0 * e_mm as f32 / 1000.0);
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
    }
}

/// The original M0a promontory, byte-for-byte unchanged so existing layout and
/// terrain hash tests keep passing.
fn promontory_sample(seed: u64, x_mm: i64, z_mm: i64) -> (i64, u8) {
    let x = x_mm as f64 / 1000.0;
    let z = z_mm as f64 / 1000.0;
    let phase = (seed % 9973) as f64 * 0.000_731;
    let phase2 = (seed % 7919) as f64 * 0.000_913;

    // Elliptical plateau: slightly longer east-west than north-south.
    let r = sqrt((x * 0.82) * (x * 0.82) + (z * 1.18) * (z * 1.18));
    let t = ((r - 25.0) / 38.0).clamp(0.0, 1.0);
    let s = t * t * (3.0 - 2.0 * t);

    let plateau = 10_500.0 - 17_000.0 * s;
    let undulation = 210.0 * sin(x * 0.21 + phase) * cos(z * 0.17 - phase2) * (1.0 - s);
    let cliff_detail = 650.0 * sin(x * 0.55 + z * 0.33 + phase) * t * (1.0 - t);
    let river_shelf = -6_200.0 * s * s;
    let h = plateau + undulation + cliff_detail + river_shelf;

    let bedrock = if s < 0.62 { 255u8 } else { 0u8 };
    (round(h) as i64, bedrock)
}

/// A steep coastal headland: a broad upper shelf with sharp cliffs on the east
/// and south sides and a gentler landward approach to the west and north.
fn coastal_headland_sample(seed: u64, x_mm: i64, z_mm: i64) -> (i64, u8) {
    let x = x_mm as f64 / 1000.0;
    let z = z_mm as f64 / 1000.0;
    let phase = (seed % 7919) as f64 * 0.000_433;
    let phase2 = (seed % 6151) as f64 * 0.000_271;

    let east = smoothstep((x - 34.0) / 22.0);
    let south = smoothstep((-z - 30.0) / 24.0);
    let cliff = east.max(south);
    let shelf = 17_500.0 - 31_000.0 * cliff;
    let undulation = 180.0 * sin(x * 0.18 + phase) * cos(z * 0.15 - phase2) * (1.0 - cliff);
    let cliff_detail = 520.0 * sin(x * 0.47 - z * 0.39 + phase2) * cliff * (1.0 - cliff);
    let sea_shelf = -2_500.0 * cliff * cliff;
    let h = shelf + undulation + cliff_detail + sea_shelf;

    let bedrock = if cliff < 0.35 { 255u8 } else { 0u8 };
    (round(h) as i64, bedrock)
}

/// A low limestone island plateau surrounded by a flat shallow lake basin.
fn lake_island_sample(seed: u64, x_mm: i64, z_mm: i64) -> (i64, u8) {
    let x = x_mm as f64 / 1000.0;
    let z = z_mm as f64 / 1000.0;
    let phase = (seed % 6007) as f64 * 0.000_577;
    let phase2 = (seed % 5003) as f64 * 0.000_811;

    let r = sqrt(x * x + z * z);
    let shore = smoothstep((r - 26.0) / 26.0);
    let plateau = 4_200.0 - 7_600.0 * shore;
    let undulation = 120.0 * sin(x * 0.26 + phase) * cos(z * 0.22 - phase2) * (1.0 - shore);
    let lake_ripple = 45.0 * sin(x * 0.9 + z * 0.7 + phase) * shore;
    let h = plateau + undulation + lake_ripple;

    // The limestone island is rock; the shallow lake bed is soft sediment.
    let bedrock = if shore < 0.55 { 255u8 } else { 40u8 };
    (round(h) as i64, bedrock)
}

/// The Bagaholmen crag at the fork of the Göta älv and Nordre älv.
///
/// A dramatic granite island rises steeply from the river bed (`-5.5 m`, with
/// the water surface at `0.0 m`) to a broad fortified summit plateau at
/// `+18.0 m`. A lower eastern terrace at `+10.0 m` carries the approach and
/// gate, while the two wide river channels wrap around the crag in a winding
/// fork and gently rising forested Nordic riverbanks frame the 240 m site on
/// every outer edge.
fn bohus_bagaholmen_sample(seed: u64, x_mm: i64, z_mm: i64) -> (i64, u8) {
    let x = x_mm as f64 / 1000.0;
    let z = z_mm as f64 / 1000.0;
    let phase = (seed % 7919) as f64 * 0.000_431;
    let phase2 = (seed % 6151) as f64 * 0.000_673;

    // Elliptical crag measure: roughly 38 m east-west by 28 m north-south.
    let ex = x / 38.0;
    let ez = z / 28.0;
    let r = sqrt(ex * ex + ez * ez);

    // Unit direction from the site centre. The fork of the Göta älv and Nordre
    // älv is not a circle, so the crag rim and both channel banks breathe
    // smoothly with the compass angle instead of forming a crater ring.
    let rho = sqrt(x * x + z * z);
    let (nx, nz) = if rho > 1.0e-6 {
        (x / rho, z / rho)
    } else {
        (0.0, 0.0)
    };
    // sin(2θ) = 2 nx nz and cos θ = nx, evaluated without `atan2` so the
    // sample stays bit-identical on every platform.
    let sin_2theta = 2.0 * nx * nz;
    let cos_theta = nx;
    let sin_theta = nz;

    // Winding granite rim: a gentle `sin(2θ)`/`cos(θ)` wander plus a low ridge.
    let rim_shape = 0.045 * sin_2theta + 0.030 * cos_theta - 0.020 * sin_theta;
    let r_rim = r + rim_shape;

    // Summit plateau at +18 m, then a steep granite cliff down to the river bed
    // at -5.5 m. The plateau holds inside r_rim = 0.92 so the whole curtain
    // footprint sits on level bedrock.
    let cliff = smoothstep((r_rim - 0.92) / 0.46);
    let mut h = 18_000.0 - 23_500.0 * cliff;

    // Lower eastern approach terrace: a flat shelf at +10 m running from the
    // east side of the plateau out to the river, about x = 34..54 m and
    // z = -14..14 m. Its edge blends back into the cliff and river.
    let terrace_x = smoothstep((x - 30.0) / 4.0) * (1.0 - smoothstep((x - 54.0) / 8.0));
    let terrace_z = 1.0 - smoothstep((z.abs() - 11.0) / 5.0);
    let terrace = terrace_x * terrace_z;
    h += (10_000.0 - h) * terrace;

    // Wide river channels at -5.5 m wrap the island. Their onset moves with the
    // angle so the two arms meander around the elongated crag as a natural
    // Y-shaped fork. Beyond that the ground climbs organically into gentle
    // rolling granite-and-pine riverbanks around +10.5 m. The wide 38 m ramp
    // keeps the outer banks forested rather than a bare >45° rock wall, so an
    // orbiting camera always sees lush Nordic banks rather than an empty void.
    let bank_onset = 74.0 + 7.0 * sin_2theta - 5.0 * cos_theta + 3.0 * sin_theta;
    let bank = smoothstep((rho - bank_onset) / 38.0);
    let hills = 2_000.0 * sin(x * 0.055 + phase) * cos(z * 0.047 - phase2)
        + 1_000.0 * sin((x + z) * 0.031 + phase2);
    let bank_height = (-5_500.0 + 16_000.0 * bank + hills * bank).min(12_000.0);
    h += (bank_height - h) * bank;

    // Faint ripple on the river bed keeps the water surface from reading as a
    // perfectly flat plane, but never lifts it above the waterline.
    let river_ripple =
        120.0 * sin(x * 0.21 + z * 0.18 + phase) * cliff * (1.0 - bank) * (1.0 - terrace);
    h += river_ripple;

    // Rock palette, tuned for the terrain shader's `max(mask, baked)` blend:
    // outer banks are lush forest floor (18), the summit is mossy turf with
    // granite outcrops (85), only the steep cliff rim is bare granite (255),
    // and the river bed is soft sediment (40).
    let cliff_rim = terrace < 0.5 && cliff > 0.04 && cliff < 0.96;
    let bedrock = if bank > 0.30 {
        18u8
    } else if r_rim < 0.92 {
        85u8
    } else if cliff_rim {
        255u8
    } else {
        40u8
    };
    (round(h) as i64, bedrock)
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
        assert_eq!(sites.len(), 4);
        let ids: Vec<&str> = sites.iter().map(|site| site.id.as_str()).collect();
        assert_eq!(
            ids,
            vec![
                "m0a_promontory",
                "coastal_headland",
                "lake_island",
                "bohus_bagaholmen"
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
    fn bohus_bagaholmen_has_a_plateau_river_and_forested_banks() {
        let terrain = SiteTerrain::for_site("bohus_bagaholmen").unwrap();
        // Summit plateau at +18 m, flat across the whole curtain footprint.
        assert_eq!(terrain.height_mm(0, 0), 18_000);
        assert_eq!(terrain.height_mm(-22_000, -14_000), 18_000);
        assert_eq!(terrain.height_mm(22_000, 14_000), 18_000);

        // Rock palette: mossy summit turf (85) over the court, lush forest
        // banks (18), bare granite only on the steep cliff rim (255), and soft
        // sediment in the river bed (40) — not beige rock everywhere.
        assert_eq!(bedrock_value(&terrain, 0, 0), 85);
        assert_eq!(bedrock_value(&terrain, -22_000, 14_000), 85);
        assert_eq!(bedrock_value(&terrain, 105_000, 105_000), 18);
        assert_eq!(bedrock_value(&terrain, 0, 34_000), 255);
        assert_eq!(bedrock_value(&terrain, 65_000, 0), 40);

        // Eastern approach terrace at +10 m.
        assert_eq!(terrain.height_mm(45_000, 0), 10_000);

        // The river channels sit at -5.5 m all around the crag.
        for (x, z) in [(65_000, 0), (-62_000, 0), (0, 60_000), (0, -60_000)] {
            let height = terrain.height_mm(x, z);
            assert!(
                (-6_500..=-4_500).contains(&height),
                "river sample at ({x}, {z}) was {height}"
            );
        }

        // Outer edges climb into gentle forested riverbanks instead of an empty
        // void, capped at +12 m so no bank becomes a bare rock wall.
        for (x, z) in [(105_000, 105_000), (-105_000, 105_000), (110_000, 0)] {
            let height = terrain.height_mm(x, z);
            assert!(
                (4_000..=12_000).contains(&height),
                "bank sample at ({x}, {z}) was {height}"
            );
        }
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
