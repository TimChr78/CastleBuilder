//! Deterministic fixtures used by tests, benchmarks and the Godot bridge.
//!
//! * [`m0a_showcase`] — one battered curtain wall and one round tower on the
//!   fixed promontory: the M0a look/performance scene.
//! * [`m0b_showcase`] — two curtain walls fused to a battered drum tower, an
//!   angled wall-to-wall junction and two splayed arrow loops through a 2.5 m
//!   wall: the M0b junction and void scene.
//! * [`stress_200k`] — a large concentric castle used to test the 200k-block
//!   kill criterion. It produces just over 200k blocks, with realistic 24–28 m
//!   curtain walls and 24–28 m drum towers.

use crate::document::{
    BatteredWall, CastleDocument, Ditch, Gatehouse, Keep, Opening, Range, RangeKind, RoundTower,
    TowerPlan,
};
use crate::mesh::{build_scene, SceneData};
use crate::terrain::SiteTerrain;

/// The document behind the M0a look scene.
pub fn m0a_showcase_document() -> CastleDocument {
    let mut doc = CastleDocument::new();

    let mut wall = BatteredWall::new(1, "North curtain", [-15_000, 0], [12_400, 0], 9_000, 2_400);
    wall.batter_mm = 900;
    wall.plinth_height_mm = 900;
    wall.plinth_projection_mm = 300;
    wall.course_height_mm = 450;
    doc.add_wall(wall);

    let mut tower = RoundTower::new(2, "Drum tower", [16_000, 0], 3_500, 13_000);
    tower.thickness_mm = 1_200;
    tower.batter_mm = 500;
    tower.plinth_height_mm = 1_200;
    tower.plinth_projection_mm = 350;
    tower.course_height_mm = 450;
    doc.add_tower(tower);

    doc
}

/// Build the M0a look scene.
pub fn m0a_showcase() -> SceneData {
    let terrain = SiteTerrain::m0a_promontory();
    let document = m0a_showcase_document();
    build_scene(&document, &terrain)
}

/// The document behind the M0b junction/void look scene.
///
/// Curtain wall 1 is a 26 m, 2.5 m thick battered wall running into a battered
/// drum tower at its east end. Curtain wall 2 returns from the north at roughly
/// 115°, starting out on the sloping shoulder of the promontory (r > 25 m) so
/// the junction genuinely bridges two different ground elevations, and its
/// lower priority lets the junction solver trim it cleanly against wall 1. Two
/// splayed arrow loops pierce wall 1 at 28% and 47% along its run, clear of the
/// tower seam. Arrow loops always open toward `-d` (away from the bailey).
pub fn m0b_showcase_document() -> CastleDocument {
    let mut doc = CastleDocument::new();

    let mut wall = BatteredWall::new(1, "North curtain", [-8_000, 0], [18_000, 0], 9_000, 2_500);
    wall.batter_mm = 800;
    wall.plinth_height_mm = 900;
    wall.plinth_projection_mm = 300;
    wall.course_height_mm = 450;
    doc.add_wall(wall);

    // Lower-priority return wall, meeting wall 1 at its west end and rising
    // onto the sloping shoulder to the north (r > 25 m at its far end). Its
    // direction is about 115° from wall 1, so the junction is a real angled
    // seam between two battered walls at different ground elevations.
    let mut return_wall = BatteredWall::new(
        2,
        "North return",
        [4_000, 28_000],
        [-8_000, 0],
        8_000,
        2_200,
    );
    return_wall.batter_mm = 700;
    return_wall.plinth_height_mm = 800;
    return_wall.plinth_projection_mm = 260;
    return_wall.course_height_mm = 420;
    doc.add_wall(return_wall);

    // Battered drum tower at the east end of wall 1. The wall run penetrates
    // the tower footprint, so the junction solver trims it flush to the batter.
    let mut tower = RoundTower::new(3, "Drum tower", [19_000, 0], 4_200, 15_000);
    tower.thickness_mm = 1_300;
    tower.batter_mm = 600;
    tower.plinth_height_mm = 1_100;
    tower.plinth_projection_mm = 350;
    tower.course_height_mm = 450;
    doc.add_tower(tower);

    // Two splayed arrow loops through the 2.5 m wall.
    for (id, name, t) in [
        (10u64, "Arrow loop west", 280i64),
        (11, "Arrow loop east", 470),
    ] {
        let mut opening = Opening::arrow_loop(id, 1, name, t, 1_800);
        opening.splay_depth_mm = 2_500;
        doc.add_opening(opening);
    }

    doc
}

/// Build the M0b junction and void look scene.
pub fn m0b_showcase() -> SceneData {
    let terrain = SiteTerrain::m0a_promontory();
    let document = m0b_showcase_document();
    build_scene(&document, &terrain)
}

/// The document behind the 200k-block stress scene.
pub fn stress_200k_document() -> CastleDocument {
    let mut doc = CastleDocument::new();
    let mut next_id = 100u64;

    // Three concentric square rings of curtain wall. The square plan is
    // intentionally simple: M0a is testing block count and meshing cost, while
    // M0b takes on junctions and angled runs.
    let rings = [
        (88_000i64, 28_500i64, 3_000i64),
        (64_000, 24_500, 2_600),
        (36_000, 26_500, 3_200),
    ];

    for (ring_index, (half, height, thickness)) in rings.into_iter().enumerate() {
        let height = height + ring_index as i64 * 100;
        let mut add_wall = |a: [i64; 2], b: [i64; 2], name: &str| {
            let mut wall = BatteredWall::new(next_id, name, a, b, height, thickness);
            next_id += 1;
            wall.batter_mm = 700;
            wall.plinth_height_mm = 700;
            wall.plinth_projection_mm = 250;
            wall.course_height_mm = 320;
            doc.add_wall(wall);
        };
        add_wall([-half, -half], [half, -half], "South curtain");
        add_wall([half, -half], [half, half], "East curtain");
        add_wall([half, half], [-half, half], "North curtain");
        add_wall([-half, half], [-half, -half], "West curtain");
    }

    // Corner and mid-wall drum towers on each ring.
    let tower_specs = [
        (88_000i64, 5_500i64, 28_000i64),
        (64_000, 4_500, 26_000),
        (36_000, 4_500, 24_000),
    ];
    for (half, radius, height) in tower_specs {
        let positions = [
            [-half, -half],
            [0, -half],
            [half, -half],
            [half, 0],
            [half, half],
            [0, half],
            [-half, half],
            [-half, 0],
        ];
        for (index, centre) in positions.into_iter().enumerate() {
            let mut tower =
                RoundTower::new(next_id, format!("Tower {index}"), centre, radius, height);
            next_id += 1;
            tower.batter_mm = 600;
            tower.plinth_height_mm = 900;
            tower.plinth_projection_mm = 300;
            tower.course_height_mm = 320;
            doc.add_tower(tower);
        }
    }

    doc
}

/// Build the 200k-block stress scene.
pub fn stress_200k() -> SceneData {
    let terrain = SiteTerrain::m0a_promontory();
    let document = stress_200k_document();
    build_scene(&document, &terrain)
}

/// The document behind the M1 Edwardian showcase on the coastal headland.
///
/// It exercises every new M1 element: a twin-tower gatehouse, battered curtain
/// walls with arrow loops, one round, one square and one D-shaped tower, and a
/// defensive ditch across the landward approach.
pub fn m1_edwardian_document() -> CastleDocument {
    let mut doc = CastleDocument::new();

    let mut gatehouse = Gatehouse::new(1, "Great gatehouse", [0, 0], 0);
    gatehouse.passage_width_mm = 3_200;
    gatehouse.passage_height_mm = 4_200;
    gatehouse.depth_mm = 8_000;
    gatehouse.height_mm = 14_000;
    gatehouse.tower_radius_mm = 3_400;
    doc.add_gatehouse(gatehouse);

    // Landward curtains run west from the two flanking gatehouse towers.
    for (id, name, z) in [
        (2u64, "North curtain", -5_100i64),
        (3, "South curtain", 5_100),
    ] {
        let mut wall = BatteredWall::new(id, name, [-32_000, z], [0, z], 9_000, 2_400);
        wall.batter_mm = 900;
        wall.plinth_height_mm = 900;
        wall.plinth_projection_mm = 300;
        wall.course_height_mm = 450;
        doc.add_wall(wall);
    }

    let mut round = RoundTower::new(4, "West drum", [-32_000, -5_100], 3_600, 13_000);
    round.thickness_mm = 1_300;
    round.batter_mm = 600;
    round.plinth_height_mm = 1_000;
    doc.add_tower(round);

    let mut square = RoundTower::new(5, "Square tower", [-32_000, 5_100], 3_400, 13_000);
    square.thickness_mm = 1_300;
    square.batter_mm = 600;
    square.plinth_height_mm = 1_000;
    square.plan = TowerPlan::Square;
    square.orientation_deg = 0;
    doc.add_tower(square);

    let mut dshaped = RoundTower::new(6, "D-shaped tower", [-16_000, 16_000], 3_600, 13_000);
    dshaped.thickness_mm = 1_300;
    dshaped.batter_mm = 600;
    dshaped.plinth_height_mm = 1_000;
    dshaped.plan = TowerPlan::DShaped;
    dshaped.orientation_deg = 180;
    doc.add_tower(dshaped);

    // A defensive ditch across the landward approach.
    doc.add_ditch(Ditch::new(
        7,
        "Approach ditch",
        [-46_000, -20_000],
        [-46_000, 20_000],
        6_000,
        2_600,
    ));

    for (id, name, wall_id, t) in [
        (10u64, "North loop west", 2u64, 300i64),
        (11, "North loop east", 2, 620),
        (12, "South loop", 3, 480),
    ] {
        let mut opening = Opening::arrow_loop(id, wall_id, name, t, 1_800);
        opening.splay_depth_mm = 2_400;
        doc.add_opening(opening);
    }

    doc
}

/// Build the M1 Edwardian showcase scene on the coastal headland.
pub fn m1_edwardian_showcase() -> SceneData {
    let terrain =
        SiteTerrain::for_site("coastal_headland").expect("coastal_headland is a curated site");
    let document = m1_edwardian_document();
    build_scene(&document, &terrain)
}

/// The document behind the M2 Baltic brick showcase on the lake island.
///
/// A compact brick castle: a tall central keep, hall, chapel and kitchen
/// ranges around a courtyard, a twin-tower gatehouse on the landward curtain,
/// four corner drums and an approach ditch.
pub fn m2_baltic_document() -> CastleDocument {
    let mut doc = CastleDocument::new();

    // Curtain wall ring, 32 m square, with four corner drums.
    let half = 16_000i64;
    let walls = [
        (1u64, "South curtain", [-half, -half], [half, -half]),
        (2, "East curtain", [half, -half], [half, half]),
        (3, "North curtain", [half, half], [-half, half]),
        (4, "West curtain", [-half, half], [-half, -half]),
    ];
    for (id, name, start, end) in walls {
        let mut wall = BatteredWall::new(id, name, start, end, 8_000, 1_800);
        wall.batter_mm = 600;
        wall.plinth_height_mm = 700;
        wall.plinth_projection_mm = 250;
        wall.course_height_mm = 280;
        doc.add_wall(wall);
    }

    // Gatehouse on the south curtain, passage running north into the bailey.
    let mut gatehouse = Gatehouse::new(5, "South gatehouse", [0, -half], 90);
    gatehouse.passage_width_mm = 3_200;
    gatehouse.passage_height_mm = 4_200;
    gatehouse.depth_mm = 8_000;
    gatehouse.height_mm = 12_000;
    gatehouse.tower_radius_mm = 3_000;
    doc.add_gatehouse(gatehouse);

    for (index, (x, z)) in [(-half, -half), (half, -half), (half, half), (-half, half)]
        .into_iter()
        .enumerate()
    {
        let mut tower = RoundTower::new(
            10 + index as u64,
            format!("Corner drum {}", index + 1),
            [x, z],
            3_000,
            11_000,
        );
        tower.thickness_mm = 1_200;
        tower.batter_mm = 450;
        tower.plinth_height_mm = 700;
        tower.plinth_projection_mm = 250;
        tower.course_height_mm = 280;
        doc.add_tower(tower);
    }

    // Central keep.
    let mut keep = Keep::new(20, "High keep", [0, -1_000], 0);
    keep.width_mm = 14_000;
    keep.depth_mm = 12_000;
    keep.height_mm = 22_000;
    keep.wall_thickness_mm = 2_600;
    keep.batter_mm = 450;
    keep.plinth_height_mm = 700;
    doc.add_keep(keep);

    // Domestic ranges around the courtyard.
    let mut hall = Range::new(30, "Great hall", RangeKind::Hall, [0, 10_000], 0);
    hall.length_mm = 18_000;
    hall.width_mm = 8_500;
    hall.wall_height_mm = 7_500;
    hall.roof_pitch_deg = 42;
    doc.add_range(hall);

    let mut chapel = Range::new(31, "Chapel range", RangeKind::Chapel, [10_500, -4_000], 90);
    chapel.length_mm = 10_000;
    chapel.width_mm = 5_500;
    chapel.wall_height_mm = 6_500;
    chapel.roof_pitch_deg = 46;
    doc.add_range(chapel);

    let mut kitchen = Range::new(
        32,
        "Kitchen range",
        RangeKind::Kitchen,
        [-10_500, -4_000],
        90,
    );
    kitchen.length_mm = 9_000;
    kitchen.width_mm = 5_000;
    kitchen.wall_height_mm = 6_000;
    kitchen.roof_pitch_deg = 40;
    doc.add_range(kitchen);

    // Approach ditch across the landward south side.
    doc.add_ditch(Ditch::new(
        40,
        "Approach ditch",
        [-22_000, -26_000],
        [22_000, -26_000],
        5_000,
        2_000,
    ));

    doc
}

/// Build the M2 Baltic brick showcase scene on the lake island.
pub fn m2_baltic_showcase() -> SceneData {
    let terrain = SiteTerrain::for_site("lake_island").expect("lake_island is a curated site");
    let document = m2_baltic_document();
    build_scene(&document, &terrain)
}

/// The document behind the intact original Bohus Fortress showcase (Track 4A).
///
/// This is Bohus Fästning as drawn in the 1771 `Plan à Vuë d'Oiseau`: the
/// complete inner citadel (tilted about 18° NE-SW) on the +18 m summit, with
/// Fars Hatt, Röda Tornet, Mors Mössa and the SE corner tower, the angled Öfre
/// Platt and inner curtains, the crisp red cruciform west royal wing and the
/// courtyard buildings — plus the sharp five-pointed outer star-bastion
/// ramparts (Svingelen, Nederplatt, Skarpe Nord, Lilla and Stora Våghals, and
/// the Kyrkotornet salient with its western twin-tower gatehouse) wrapping the
/// lower +14 m shelf.
///
/// Coordinate system: X = east, Z = south, so north is -Z and west is -X.
pub fn bohus_fortress_document() -> CastleDocument {
    let mut doc = CastleDocument::new();

    // ---- Inner citadel: four great corner towers -------------------------
    // The 1771 plan tilts the whole citadel about 18° NE-SW. Fars Hatt is the
    // tallest drum on the crag: at 23 m it commands the whole silhouette.
    let mut fars_hatt = RoundTower::new(1, "Fars Hatt", [-14_000, -4_000], 5_800, 23_000);
    fars_hatt.thickness_mm = 2_000;
    fars_hatt.batter_mm = 1_100;
    fars_hatt.plinth_height_mm = 900;
    fars_hatt.plinth_projection_mm = 350;
    fars_hatt.course_height_mm = 500;
    doc.add_tower(fars_hatt);

    let mut roda_tornet = RoundTower::new(2, "Röda Tornet", [8_000, 2_000], 5_000, 18_500);
    roda_tornet.thickness_mm = 1_900;
    roda_tornet.batter_mm = 1_000;
    roda_tornet.plinth_height_mm = 900;
    roda_tornet.plinth_projection_mm = 320;
    roda_tornet.course_height_mm = 500;
    doc.add_tower(roda_tornet);

    let mut mors_mossa = RoundTower::new(3, "Mors Mössa", [-23_000, 20_000], 4_800, 17_500);
    mors_mossa.thickness_mm = 1_800;
    mors_mossa.batter_mm = 1_000;
    mors_mossa.plinth_height_mm = 800;
    mors_mossa.plinth_projection_mm = 320;
    mors_mossa.course_height_mm = 500;
    doc.add_tower(mors_mossa);

    let mut se_tower = RoundTower::new(4, "SE Rounded End Tower", [-4_000, 22_000], 4_200, 16_500);
    se_tower.thickness_mm = 1_700;
    se_tower.batter_mm = 900;
    se_tower.plinth_height_mm = 800;
    se_tower.plinth_projection_mm = 300;
    se_tower.course_height_mm = 500;
    doc.add_tower(se_tower);

    // ---- Inner citadel: angled curtains ----------------------------------
    // Öfre Platt is the angled inner north bastion between Fars Hatt and Röda
    // Tornet; the other three curtains close the tilted enceinte cleanly.
    for (id, name, start, end, thickness) in [
        (
            5u64,
            "Öfre Platt west",
            [-14_000, -4_000],
            [-2_000, -8_500],
            2_800,
        ),
        (
            6,
            "Öfre Platt east",
            [-2_000, -8_500],
            [8_000, 2_000],
            2_800,
        ),
        (
            7,
            "Inner East Curtain",
            [8_000, 2_000],
            [-4_000, 22_000],
            2_600,
        ),
        (
            8,
            "Inner South Curtain",
            [-23_000, 20_000],
            [-4_000, 22_000],
            2_600,
        ),
        (
            9,
            "Inner West Curtain",
            [-23_000, 20_000],
            [-14_000, -4_000],
            2_600,
        ),
    ] {
        let mut wall = BatteredWall::new(id, name, start, end, 11_500, thickness);
        wall.batter_mm = 900;
        wall.plinth_height_mm = 700;
        wall.plinth_projection_mm = 300;
        wall.course_height_mm = 500;
        doc.add_wall(wall);
    }

    // ---- Inner citadel: royal wing and courtyard buildings ---------------
    // The long west royal range, crossed at exactly 90° by the chapel wing to
    // form the unmistakable cruciform red roof of the 1771 bird's-eye plan. The
    // cross-arm is deliberately long and slender so it reads as a bold `+` from
    // above: the 21 m spine and 15.5 m cross-arm protrude more than five metres
    // beyond the spine on both sides. The cross-wing sits clear of both Fars Hatt
    // and Mors Mössa.
    let mut west_hall = Range::new(30, "West Royal Wing", RangeKind::Hall, [-17_500, 8_000], 69);
    west_hall.length_mm = 21_000;
    west_hall.width_mm = 4_200;
    west_hall.wall_height_mm = 9_600;
    west_hall.roof_pitch_deg = 46;
    doc.add_range(west_hall);

    let mut west_cross = Range::new(
        31,
        "Cross-Wing Chapel",
        RangeKind::Chapel,
        [-16_500, 5_500],
        -21,
    );
    west_cross.length_mm = 15_500;
    west_cross.width_mm = 4_200;
    west_cross.wall_height_mm = 9_600;
    west_cross.roof_pitch_deg = 46;
    doc.add_range(west_cross);

    // South wing along the inner south curtain, clear of Mors Mössa and the SE
    // drum so the open courtyard stays readable from above.
    let mut south_kitchen = Range::new(
        32,
        "South Garrison / Kitchen Wing",
        RangeKind::Kitchen,
        [-13_500, 21_500],
        6,
    );
    south_kitchen.length_mm = 10_500;
    south_kitchen.width_mm = 4_200;
    south_kitchen.wall_height_mm = 8_400;
    south_kitchen.roof_pitch_deg = 42;
    doc.add_range(south_kitchen);

    // The East Great Hall runs along the inner east curtain, well clear of the
    // cruciform west wing so the courtyard and the `+` crossing stay open.
    let mut east_hall = Range::new(
        33,
        "East Great Hall / Arsenal",
        RangeKind::Hall,
        [3_500, 12_500],
        58,
    );
    east_hall.length_mm = 14_500;
    east_hall.width_mm = 4_800;
    east_hall.wall_height_mm = 9_200;
    east_hall.roof_pitch_deg = 44;
    doc.add_range(east_hall);

    let mut north_kitchen = Range::new(
        34,
        "North Inner Range",
        RangeKind::Kitchen,
        [-3_500, -3_500],
        12,
    );
    north_kitchen.length_mm = 7_000;
    north_kitchen.width_mm = 4_000;
    north_kitchen.wall_height_mm = 7_800;
    north_kitchen.roof_pitch_deg = 42;
    doc.add_range(north_kitchen);

    // The 1771 courtyard is open around the small well: no central keep.

    // ---- Pointed star-bastion outer enceinte -----------------------------
    // Eighteen angled battered segments trace the real 1771 arrowhead plan:
    // Svingelen, Nederplatt, Skarpe Nord, Lilla and Stora Våghals, and the
    // Kyrkotornet salient guarding the western approach. The whole enceinte
    // reaches far to the NE so the pointed bastions sit on the outer terrace.
    let outer_walls = [
        // Svingelen: the sharp western arrowhead bastion.
        (
            50u64,
            "Svingelen north",
            [-34_000, 6_000],
            [-52_000, -6_000],
        ),
        (51, "Svingelen tip", [-52_000, -6_000], [-32_000, -18_000]),
        (
            52,
            "Svingelen south",
            [-32_000, -18_000],
            [-22_000, -14_000],
        ),
        // Nederplatt: bold northern bastion with a deep re-entrant flank.
        (
            53,
            "Nederplatt west",
            [-22_000, -14_000],
            [-16_000, -34_000],
        ),
        (54, "Nederplatt north", [-16_000, -34_000], [6_000, -28_000]),
        (
            55,
            "Nederplatt north-east",
            [6_000, -28_000],
            [10_000, -16_000],
        ),
        (56, "Nederplatt flank", [10_000, -16_000], [20_000, -20_000]),
        // Skarpe Nord: dramatic sharp NE arrowhead horn bastion.
        (57, "Skarpe Nord west", [20_000, -20_000], [28_000, -30_000]),
        (58, "Skarpe Nord tip", [28_000, -30_000], [52_000, -36_000]),
        (59, "Skarpe Nord east", [52_000, -36_000], [38_000, -4_000]),
        // Lilla and Stora Våghals: SE re-entrant and long southern rampart.
        (
            60,
            "Lilla Våghals north",
            [38_000, -4_000],
            [34_000, 10_000],
        ),
        (
            61,
            "Lilla Våghals south",
            [34_000, 10_000],
            [14_000, 12_000],
        ),
        (62, "Stora Våghals east", [14_000, 12_000], [4_000, 30_000]),
        (
            63,
            "Stora Våghals south-east",
            [4_000, 30_000],
            [-14_000, 29_000],
        ),
        (
            64,
            "Stora Våghals south-west",
            [-14_000, 29_000],
            [-32_000, 28_000],
        ),
        // Kyrkotornet salient and the western approach beside the gatehouse.
        (65, "Kyrkotornet west", [-32_000, 28_000], [-38_000, 18_000]),
        (
            66,
            "Kyrkotornet salient",
            [-38_000, 18_000],
            [-30_000, 12_000],
        ),
        (67, "West approach", [-30_000, 12_000], [-34_000, 6_000]),
    ];
    for (id, name, start, end) in outer_walls {
        let mut wall = BatteredWall::new(id, name, start, end, 8_000, 2_600);
        wall.batter_mm = 900;
        wall.plinth_height_mm = 700;
        wall.plinth_projection_mm = 300;
        wall.course_height_mm = 450;
        doc.add_wall(wall);
    }

    // Twin-tower gatehouse guarding the western approach.
    let mut gatehouse = Gatehouse::new(80, "West Twin-Tower Gatehouse", [-33_000, 15_000], 180);
    gatehouse.passage_width_mm = 4_000;
    gatehouse.passage_height_mm = 4_500;
    gatehouse.depth_mm = 9_000;
    gatehouse.height_mm = 14_500;
    gatehouse.tower_radius_mm = 3_200;
    doc.add_gatehouse(gatehouse);

    // Konsten basin: the rock-cut reservoir in the NE outer ward. It is held
    // well inside the curtain (its widest quarter stops more than seven metres
    // short of the Skarpe Nord east wall), so carving it never undercuts an
    // outer wall or leaves a void beneath the eastern rampart.
    doc.add_ditch(Ditch::new(
        81,
        "Konsten Basin",
        [22_000, -10_000],
        [26_000, -6_000],
        9_000,
        1_800,
    ));

    // Konsten House and the Skarpe Nord guardhouse stand on the NE terrace.
    let mut konsten_house = Range::new(
        35,
        "Konsten House",
        RangeKind::Kitchen,
        [13_000, -13_000],
        75,
    );
    konsten_house.length_mm = 8_000;
    konsten_house.width_mm = 4_500;
    konsten_house.wall_height_mm = 6_500;
    konsten_house.roof_pitch_deg = 40;
    doc.add_range(konsten_house);

    let mut guardhouse = Range::new(
        36,
        "Skarpe Nord Guardhouse",
        RangeKind::Kitchen,
        [32_000, -22_000],
        -16,
    );
    guardhouse.length_mm = 8_500;
    guardhouse.width_mm = 4_200;
    guardhouse.wall_height_mm = 6_000;
    guardhouse.roof_pitch_deg = 40;
    doc.add_range(guardhouse);

    // Splayed arrow loops along the inner west curtain.
    for (id, name, t) in [
        (90u64, "West loop north", 320i64),
        (91, "West loop south", 700),
    ] {
        let mut opening = Opening::arrow_loop(id, 9, name, t, 1_800);
        opening.splay_depth_mm = 2_600;
        doc.add_opening(opening);
    }

    doc
}

/// Build the intact original Bohus Fortress showcase on Bagaholmen.
pub fn bohus_fortress_showcase() -> SceneData {
    let terrain =
        SiteTerrain::for_site("bohus_bagaholmen").expect("bohus_bagaholmen is a curated site");
    let document = bohus_fortress_document();
    build_scene(&document, &terrain)
}

/// The document behind the Trakai Island Castle showcase on Lake Galvė.
///
/// Follows the historical early-15th-century Lithuanian Brick Gothic plan:
/// - **Outer Foreburg (south/west trapezoid):** three massive ~10.4 m round
///   corner artillery towers (SW, SE, NW), a single bold square South Gatehouse
///   tower aligned with the Lake Galvė approach bridge, thick outer curtain
///   walls with upper-gallery loops, the long Western Casemate range, and twin
///   southern courtyard casemates.
/// - **Internal Water Moat:** separates the Foreburg (`+1.8 m`) from the raised
///   Ducal Palace plateau (`+2.6 m`).
/// - **Inner Ducal Palace (north/east):** the towering 9.4 × 9.6 m square
///   Donjon (~33 m to roof ridge), flanked by twin parallel Ducal Palace wings
///   around a narrow inner courtyard and wrapped by a low stone-and-brick
///   palace enclosure wall.
pub fn trakai_fortress_document() -> CastleDocument {
    let mut doc = CastleDocument::new();

    // ---- Outer Foreburg: 3 round corner artillery towers -----------------
    let corner_towers = [
        (1u64, "SW Artillery Tower", [-24_000i64, 31_000i64]),
        (2, "SE Artillery Tower", [21_000, 31_000]),
        (3, "NW Artillery Tower", [-31_000, -4_000]),
    ];
    for (id, name, centre) in corner_towers {
        let mut tower = RoundTower::new(id, name, centre, 5_200, 14_500);
        tower.thickness_mm = 2_000;
        tower.batter_mm = 500;
        tower.plinth_height_mm = 1_100;
        tower.plinth_projection_mm = 300;
        tower.course_height_mm = 300;
        doc.add_tower(tower);
    }

    // Single square South Gatehouse tower centred on the approach bridge axis.
    let mut gate_tower =
        RoundTower::new(4, "South Gatehouse Tower", [-2_000, 31_000], 4_300, 15_500);
    gate_tower.plan = TowerPlan::Square;
    gate_tower.orientation_deg = 0;
    gate_tower.thickness_mm = 1_800;
    gate_tower.batter_mm = 350;
    gate_tower.plinth_height_mm = 1_000;
    gate_tower.plinth_projection_mm = 250;
    gate_tower.course_height_mm = 300;
    doc.add_tower(gate_tower);

    // ---- Outer Foreburg: trapezoidal curtain walls -----------------------
    let foreburg_walls = [
        (
            10u64,
            "South-West Curtain",
            [-24_000i64, 31_000i64],
            [-2_000i64, 31_000i64],
        ),
        (11, "South-East Curtain", [-2_000, 31_000], [21_000, 31_000]),
        (
            12,
            "West Foreburg Curtain",
            [-31_000, -4_000],
            [-24_000, 31_000],
        ),
        (
            13,
            "North-West Moat Curtain",
            [-31_000, -4_000],
            [-8_000, -4_000],
        ),
        (
            14,
            "East Foreburg South Curtain",
            [21_000, 31_000],
            [12_000, 10_000],
        ),
        (
            15,
            "East Foreburg North Curtain",
            [12_000, 10_000],
            [8_000, -4_000],
        ),
    ];
    for (id, name, start, end) in foreburg_walls {
        let mut wall = BatteredWall::new(id, name, start, end, 8_200, 2_300);
        wall.batter_mm = 350;
        wall.plinth_height_mm = 900;
        wall.plinth_projection_mm = 250;
        wall.course_height_mm = 300;
        doc.add_wall(wall);
    }

    // Upper brick firing-gallery embrasures along the south approach curtains.
    for (id, wall_id, name, t) in [
        (40u64, 10u64, "SW gallery loop 1", 280i64),
        (41, 10, "SW gallery loop 2", 520),
        (42, 10, "SW gallery loop 3", 740),
        (43, 11, "SE gallery loop 1", 260),
        (44, 11, "SE gallery loop 2", 500),
        (45, 11, "SE gallery loop 3", 740),
    ] {
        let mut opening = Opening::arrow_loop(id, wall_id, name, t, 5_600);
        opening.splay_depth_mm = 2_300;
        doc.add_opening(opening);
    }

    // ---- Foreburg Casemate Ranges ----------------------------------------
    let mut west_casemate = Range::new(
        30,
        "West Casemate Wing",
        RangeKind::Hall,
        [-23_200, 13_500],
        79,
    );
    west_casemate.length_mm = 27_000;
    west_casemate.width_mm = 7_000;
    west_casemate.wall_height_mm = 8_200;
    west_casemate.roof_pitch_deg = 48;
    doc.add_range(west_casemate);

    let mut sw_casemate = Range::new(
        31,
        "South-West Casemate",
        RangeKind::Kitchen,
        [-13_500, 27_200],
        0,
    );
    sw_casemate.length_mm = 12_500;
    sw_casemate.width_mm = 5_000;
    sw_casemate.wall_height_mm = 5_600;
    sw_casemate.roof_pitch_deg = 42;
    doc.add_range(sw_casemate);

    let mut se_casemate = Range::new(
        32,
        "South-East Casemate",
        RangeKind::Kitchen,
        [9_500, 27_200],
        0,
    );
    se_casemate.length_mm = 12_500;
    se_casemate.width_mm = 5_000;
    se_casemate.wall_height_mm = 5_600;
    se_casemate.roof_pitch_deg = 42;
    doc.add_range(se_casemate);

    // ---- Inner Ducal Palace (across the internal water moat) -------------
    // Towering 6-storey square Donjon (~9.4 x 9.6 m, ~33 m to roof ridge).
    let mut donjon = Keep::new(20, "Ducal Donjon", [-2_000, -18_500], 0);
    donjon.width_mm = 9_400;
    donjon.depth_mm = 9_600;
    donjon.height_mm = 24_500;
    donjon.wall_thickness_mm = 2_900;
    donjon.batter_mm = 350;
    donjon.plinth_height_mm = 900;
    doc.add_keep(donjon);

    // Twin parallel Ducal Palace wings framing the narrow inner courtyard.
    let mut west_palace = Range::new(
        33,
        "West Ducal Palace Wing",
        RangeKind::Hall,
        [-6_500, -30_500],
        90,
    );
    west_palace.length_mm = 20_500;
    west_palace.width_mm = 9_200;
    west_palace.wall_height_mm = 13_500;
    west_palace.roof_pitch_deg = 48;
    doc.add_range(west_palace);

    let mut east_palace = Range::new(
        34,
        "East Ducal Palace Wing",
        RangeKind::Chapel,
        [10_500, -30_500],
        90,
    );
    east_palace.length_mm = 20_500;
    east_palace.width_mm = 9_200;
    east_palace.wall_height_mm = 13_500;
    east_palace.roof_pitch_deg = 48;
    doc.add_range(east_palace);

    // North palace closing wall completing the inner courtyard.
    let mut north_palace_wall = BatteredWall::new(
        16,
        "North Palace Wall",
        [-6_500, -40_200],
        [10_500, -40_200],
        12_500,
        2_500,
    );
    north_palace_wall.batter_mm = 250;
    north_palace_wall.plinth_height_mm = 800;
    north_palace_wall.course_height_mm = 300;
    doc.add_wall(north_palace_wall);

    // Low stone-and-brick perimeter wall wrapping the raised Ducal Palace islet.
    let palace_enclosure = [
        (
            17u64,
            "Palace Moat Wall West",
            [-15_500i64, -15_500i64],
            [-6_500i64, -15_500i64],
        ),
        (
            18,
            "Palace Moat Wall East",
            [2_500, -15_500],
            [19_500, -15_500],
        ),
        (
            19,
            "Palace East Enclosure",
            [19_500, -15_500],
            [19_500, -44_500],
        ),
        (
            21,
            "Palace North Enclosure",
            [19_500, -44_500],
            [-15_500, -44_500],
        ),
        (
            22,
            "Palace West Enclosure",
            [-15_500, -44_500],
            [-15_500, -15_500],
        ),
    ];
    for (id, name, start, end) in palace_enclosure {
        let mut wall = BatteredWall::new(id, name, start, end, 5_600, 1_600);
        wall.batter_mm = 250;
        wall.plinth_height_mm = 700;
        wall.plinth_projection_mm = 200;
        wall.course_height_mm = 300;
        doc.add_wall(wall);
    }

    doc
}

/// Build the Trakai Island Castle showcase on Lake Galvė.
pub fn trakai_fortress_showcase() -> SceneData {
    let terrain = SiteTerrain::for_site("trakai_island").expect("trakai_island is a curated site");
    let document = trakai_fortress_document();
    build_scene(&document, &terrain)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::document::Element;
    use crate::historian::assess_historian;
    use crate::style::StylePack;
    use crate::validate::validate_structure;

    #[test]
    fn showcase_is_deterministic() {
        let a = m0a_showcase();
        let b = m0a_showcase();
        assert_eq!(a.layout_hash, b.layout_hash);
        assert_eq!(a.block_count, b.block_count);
        assert_eq!(a.triangle_count, b.triangle_count);
        assert_eq!(a.chunks.len(), b.chunks.len());
        for (left, right) in a.chunks.iter().zip(&b.chunks) {
            assert_eq!(left.key, right.key);
            assert_eq!(left.centre, right.centre);
            assert_eq!(left.block_count, right.block_count);
            assert_eq!(left.lod0.positions, right.lod0.positions);
            assert_eq!(left.lod1.positions, right.lod1.positions);
            assert_eq!(left.lod2.positions, right.lod2.positions);
        }
    }

    #[test]
    fn showcase_has_non_empty_valid_chunks() {
        let scene = m0a_showcase();
        assert!(scene.block_count > 0);
        assert!(!scene.chunks.is_empty());
        for chunk in &scene.chunks {
            for lod in [&chunk.lod0, &chunk.lod1, &chunk.lod2] {
                assert!(!lod.is_empty(), "empty LOD in chunk {:?}", chunk.key);
                assert_eq!(lod.positions.len(), lod.normals.len());
                assert_eq!(lod.positions.len(), lod.uvs.len());
                assert_eq!(lod.positions.len(), lod.colors.len());
                assert_eq!(lod.positions.len(), lod.custom0.len());
                assert_eq!(lod.indices.len() % 3, 0);
                for p in &lod.positions {
                    assert!(p[0].is_finite() && p[1].is_finite() && p[2].is_finite());
                }
                for &index in &lod.indices {
                    assert!(index >= 0 && (index as usize) < lod.positions.len());
                }
            }
        }
    }

    #[test]
    fn stress_generates_about_200k_blocks() {
        let scene = stress_200k();
        assert!(
            (180_000..=230_000).contains(&scene.block_count),
            "stress fixture produced {} blocks, outside 180k..=230k",
            scene.block_count
        );
        // Every course carries a top cap, so the stress scene must still stay
        // comfortably inside the 1.5M-triangle budget.
        assert!(
            scene.triangle_count < 1_500_000,
            "stress fixture produced {} triangles, over the 1.5M budget",
            scene.triangle_count
        );
        assert!(!scene.chunks.is_empty());
        for chunk in &scene.chunks {
            assert!(!chunk.lod0.is_empty());
            assert!(!chunk.lod1.is_empty());
            assert!(!chunk.lod2.is_empty());
            for &index in &chunk.lod0.indices {
                assert!(index >= 0 && (index as usize) < chunk.lod0.positions.len());
            }
        }
    }

    #[test]
    fn m0b_showcase_is_deterministic_and_has_openings() {
        let document = m0b_showcase_document();
        assert_eq!(document.opening_count(), 2);
        assert_eq!(document.len(), 3);

        let a = m0b_showcase();
        let b = m0b_showcase();
        assert_eq!(a.layout_hash, b.layout_hash);
        assert_eq!(a.block_count, b.block_count);
        assert_eq!(a.triangle_count, b.triangle_count);
        assert!(
            a.block_count > 1_500,
            "suspiciously few blocks: {}",
            a.block_count
        );
        assert!(!a.chunks.is_empty());
        for chunk in &a.chunks {
            for lod in [&chunk.lod0, &chunk.lod1, &chunk.lod2] {
                assert!(!lod.is_empty());
                assert_eq!(lod.positions.len(), lod.normals.len());
                assert_eq!(lod.indices.len() % 3, 0);
            }
        }
    }

    #[test]
    fn m1_edwardian_showcase_validates_and_builds() {
        let document = m1_edwardian_document();
        let terrain = SiteTerrain::for_site("coastal_headland").unwrap();
        let style = StylePack::edwardian_welsh();
        let report = validate_structure(&document, &terrain, &style);
        assert!(
            report.passed,
            "M1 showcase must pass: {:?}",
            report.findings
        );
        assert_eq!(report.score, 100, "findings: {:?}", report.findings);

        assert_eq!(document.gatehouses().count(), 1);
        assert_eq!(document.ditches().count(), 1);
        assert_eq!(document.opening_count(), 3);

        let scene = m1_edwardian_showcase();
        assert!(
            scene.block_count > 3_000,
            "scene had {} blocks",
            scene.block_count
        );
        assert!(!scene.chunks.is_empty());
        assert!(!scene.terrain_mesh.positions.is_empty());

        let other = m1_edwardian_showcase();
        assert_eq!(scene.layout_hash, other.layout_hash);
        assert_eq!(scene.block_count, other.block_count);
    }

    #[test]
    fn keep_and_range_round_trip_through_session_undo_and_save() {
        use crate::command::{AuthorId, CommandOp};
        use crate::document::{Keep, Range, RangeKind};
        use crate::session::Session;

        let terrain = SiteTerrain::for_site("lake_island").unwrap();
        let author = AuthorId::player("mason").unwrap();
        let mut session = Session::from_document("lake_island", terrain, CastleDocument::new());

        let keep = Keep::new(1, "Test keep", [0, 0], 0);
        let range = Range::new(2, "Test hall", RangeKind::Hall, [0, 12_000], 0);
        let outcome = session
            .apply_batch(
                author.clone(),
                vec![
                    CommandOp::CreateKeep {
                        ref_id: None,
                        name: keep.name.clone(),
                        centre_mm: keep.centre_mm,
                        width_mm: Some(keep.width_mm),
                        depth_mm: Some(keep.depth_mm),
                        height_mm: Some(keep.height_mm),
                        wall_thickness_mm: Some(keep.wall_thickness_mm),
                        orientation_deg: Some(keep.orientation_deg),
                        batter_mm: Some(keep.batter_mm),
                        plinth_height_mm: Some(keep.plinth_height_mm),
                    },
                    CommandOp::CreateRange {
                        ref_id: None,
                        name: range.name.clone(),
                        kind: range.kind,
                        centre_mm: range.centre_mm,
                        length_mm: Some(range.length_mm),
                        width_mm: Some(range.width_mm),
                        wall_height_mm: Some(range.wall_height_mm),
                        roof_pitch_deg: Some(range.roof_pitch_deg),
                        orientation_deg: Some(range.orientation_deg),
                    },
                ],
            )
            .unwrap();
        assert_eq!(session.document().len(), 2);
        assert_eq!(session.document().keeps().count(), 1);
        assert_eq!(session.document().ranges().count(), 1);
        assert!(session.build_scene().block_count > 0);

        let saved = session.to_save_json().unwrap();
        let loaded = Session::from_save_json(&saved).unwrap();
        assert_eq!(
            loaded.document().document_hash(),
            session.document().document_hash()
        );
        assert_eq!(loaded.document().keeps().count(), 1);
        assert_eq!(loaded.document().ranges().count(), 1);

        let hash_after_apply = session.document().document_hash();
        let undo = session.undo_last(&author).unwrap();
        assert_eq!(undo.target_seq, outcome.seq);
        assert!(session.document().is_empty());
        assert_ne!(session.document().document_hash(), hash_after_apply);

        // A single keep also survives its own apply/undo cycle.
        session
            .apply_batch(
                author.clone(),
                vec![CommandOp::CreateKeep {
                    ref_id: None,
                    name: "Solo keep".to_string(),
                    centre_mm: [0, 0],
                    width_mm: None,
                    depth_mm: None,
                    height_mm: None,
                    wall_thickness_mm: None,
                    orientation_deg: None,
                    batter_mm: None,
                    plinth_height_mm: None,
                }],
            )
            .unwrap();
        assert_eq!(session.document().keeps().count(), 1);
        session.undo_last(&author).unwrap();
        assert!(session.document().is_empty());
    }

    #[test]
    fn m2_baltic_showcase_validates_and_builds() {
        let document = m2_baltic_document();
        let terrain = SiteTerrain::for_site("lake_island").unwrap();
        let style = StylePack::baltic_brick();
        let report = validate_structure(&document, &terrain, &style);
        assert!(
            report.passed,
            "M2 showcase must pass structural checks: {:?}",
            report.findings
        );
        assert_eq!(report.score, 100, "findings: {:?}", report.findings);

        assert_eq!(document.keeps().count(), 1);
        assert_eq!(document.ranges().count(), 3);
        assert_eq!(document.gatehouses().count(), 1);
        assert_eq!(document.ditches().count(), 1);

        let historian = assess_historian(&document, &terrain, &style);
        assert!(
            historian.overall_score >= 80,
            "historian overall {} with findings {:?}",
            historian.overall_score,
            historian.findings
        );

        let scene = m2_baltic_showcase();
        assert!(
            scene.block_count > 8_000,
            "scene had {} blocks",
            scene.block_count
        );
        assert!(!scene.chunks.is_empty());
        assert!(!scene.terrain_mesh.positions.is_empty());
        for chunk in &scene.chunks {
            for lod in [&chunk.lod0, &chunk.lod1, &chunk.lod2] {
                assert!(!lod.is_empty());
                for position in &lod.positions {
                    assert!(
                        position.iter().all(|value| value.is_finite()),
                        "non-finite vertex in chunk {:?}",
                        chunk.key
                    );
                }
                for normal in &lod.normals {
                    assert!(
                        normal.iter().all(|value| value.is_finite()),
                        "non-finite normal in chunk {:?}",
                        chunk.key
                    );
                }
            }
        }

        let other = m2_baltic_showcase();
        assert_eq!(scene.layout_hash, other.layout_hash);
        assert_eq!(scene.block_count, other.block_count);
        assert_eq!(scene.triangle_count, other.triangle_count);
    }

    #[test]
    fn bohus_star_curtain_keeps_its_rock_and_the_west_wing_reads_as_a_cross() {
        let document = bohus_fortress_document();
        let terrain = SiteTerrain::for_site("bohus_bagaholmen").unwrap();
        let ditches: Vec<&crate::document::Ditch> = document.ditches().collect();
        let carved = terrain.with_ditches(&ditches);

        // The Konsten basin is held inside the NE ward: no outer-curtain point
        // is lowered or turned to soil by the rock-cut reservoir.
        for element in document.elements() {
            let Element::BatteredWall(wall) = element else {
                continue;
            };
            if wall.id < 50 {
                continue;
            }
            let midpoint = [
                (wall.start_mm[0] + wall.end_mm[0]) / 2,
                (wall.start_mm[1] + wall.end_mm[1]) / 2,
            ];
            for [x, z] in [wall.start_mm, wall.end_mm, midpoint] {
                assert_eq!(
                    carved.height_mm(x, z),
                    terrain.height_mm(x, z),
                    "outer wall {} was cut by the Konsten basin at ({x}, {z})",
                    wall.name
                );
                assert_eq!(
                    carved.bedrock_mask(x, z),
                    terrain.bedrock_mask(x, z),
                    "outer wall {} had its rock palette disturbed by the Konsten basin",
                    wall.name
                );
            }
        }

        // The west royal wing is a true cruciform: the chapel cross-arm meets
        // the hall spine at 90° and protrudes well past the spine on both sides.
        let spine = document
            .ranges()
            .find(|range| range.id == 30)
            .expect("west royal spine");
        let cross = document
            .ranges()
            .find(|range| range.id == 31)
            .expect("cross-wing chapel");
        assert_eq!(
            (spine.orientation_deg - cross.orientation_deg).rem_euclid(180),
            90,
            "the cross-arm must meet the spine at a right angle"
        );

        let angle = spine.orientation_deg as f64 * std::f64::consts::PI / 180.0;
        let normal = [-libm::sin(angle), libm::cos(angle)];
        let half_len = cross.length_mm as f64 / 2.0;
        let orientation = cross.orientation_deg as f64 * std::f64::consts::PI / 180.0;
        for sign in [-1.0f64, 1.0] {
            let end_x = cross.centre_mm[0] as f64 + sign * half_len * libm::cos(orientation);
            let end_z = cross.centre_mm[1] as f64 + sign * half_len * libm::sin(orientation);
            let dx = end_x - spine.centre_mm[0] as f64;
            let dz = end_z - spine.centre_mm[1] as f64;
            let reach = (dx * normal[0] + dz * normal[1]).abs();
            assert!(
                reach - spine.width_mm as f64 / 2.0 > 3_000.0,
                "the cross-arm only reached {:.2} m past the spine centreline",
                reach
            );
        }
    }

    #[test]
    fn bohus_fortress_showcase_validates_and_builds() {
        let document = bohus_fortress_document();
        let terrain = SiteTerrain::for_site("bohus_bagaholmen").unwrap();
        let style = StylePack::find("nordic_granite").unwrap();

        // Faithful 1771 plan: the open inner citadel plus the outer
        // star-bastion ring, the cruciform west royal wing, the second hall,
        // two inner kitchens and the two NE outer-ward buildings.
        assert_eq!(document.keeps().count(), 0);
        assert_eq!(document.ranges().count(), 7);
        assert_eq!(document.gatehouses().count(), 1);
        assert_eq!(document.ditches().count(), 1);
        assert_eq!(
            document
                .elements()
                .filter(|element| matches!(element, Element::BatteredWall(_)))
                .count(),
            23
        );
        assert_eq!(
            document
                .elements()
                .filter(|element| matches!(element, Element::RoundTower(_)))
                .count(),
            4
        );
        assert_eq!(document.opening_count(), 2);

        let report = validate_structure(&document, &terrain, &style);
        assert!(
            report.passed,
            "Bohus fortress must pass structural checks: {:?}",
            report.findings
        );
        assert_eq!(report.error_count(), 0, "findings: {:?}", report.findings);
        assert!(
            report.score >= 95,
            "structural score {} with findings {:?}",
            report.score,
            report.findings
        );

        let historian = assess_historian(&document, &terrain, &style);
        assert!(
            historian.overall_score >= 90,
            "historian overall {} with findings {:?}",
            historian.overall_score,
            historian.findings
        );

        let scene = bohus_fortress_showcase();
        assert!(
            scene.block_count > 10_000,
            "scene had {} blocks",
            scene.block_count
        );
        assert!(
            scene.block_count < 30_000,
            "scene had {} blocks; the 1771 plan must stay responsive",
            scene.block_count
        );
        assert!(!scene.chunks.is_empty());
        assert!(!scene.terrain_mesh.positions.is_empty());

        let other = bohus_fortress_showcase();
        assert_eq!(scene.layout_hash, other.layout_hash);
        assert_eq!(scene.block_count, other.block_count);
        assert_eq!(scene.triangle_count, other.triangle_count);
    }

    #[test]
    fn trakai_fortress_showcase_validates_and_builds() {
        let document = trakai_fortress_document();
        let terrain = SiteTerrain::for_site("trakai_island").unwrap();
        let style = StylePack::find("baltic_brick").unwrap();

        assert_eq!(document.keeps().count(), 1);
        assert_eq!(document.ranges().count(), 5);
        assert_eq!(document.opening_count(), 6);

        // Internal defensive water moat separates foreburg (+1.8 m) and palace (+2.6 m).
        assert!(terrain.height_mm(0, 15_000) > 1_000);
        assert!(terrain.height_mm(0, -10_000) < -500);
        assert!(terrain.height_mm(0, -28_000) > 1_800);

        let report = validate_structure(&document, &terrain, &style);
        assert!(
            report.passed,
            "Trakai fortress must pass structural checks: {:?}",
            report.findings
        );
        assert_eq!(report.error_count(), 0, "findings: {:?}", report.findings);

        let scene = trakai_fortress_showcase();
        assert!(
            scene.block_count > 8_000,
            "scene had {} blocks",
            scene.block_count
        );
        assert!(
            scene.block_count < 45_000,
            "scene had {} blocks",
            scene.block_count
        );
        assert!(!scene.chunks.is_empty());
        assert!(!scene.terrain_mesh.positions.is_empty());

        let other = trakai_fortress_showcase();
        assert_eq!(scene.layout_hash, other.layout_hash);
        assert_eq!(scene.block_count, other.block_count);
        assert_eq!(scene.triangle_count, other.triangle_count);
    }
}
