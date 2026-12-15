use std::collections::BTreeMap;
use std::path::Path;
use vello::Scene;
use vello_motion::assets::{AssetLibrary, synthesize_procedural_texture};
use vello_motion::cinema3d::parse_glb_mesh;
use vello_motion::fonts::FontLibrary;
use vello_motion::layout::compute_scene_layout;
use vello_motion::render::{append_frame_scene_with_assets, build_frame_scene};
use vello_motion::timeline::CompiledFilmTimeline;
use vello_motion::{LoadedInput, load_input_ir, load_scene_ir};

#[test]
fn example_showcase_ir_validates_layout_and_encodes_keyframes() {
    let manifest_dir = Path::new(env!("CARGO_MANIFEST_DIR"));
    let ir_path = manifest_dir.join("examples/ch1_protobuf_showcase.json");
    let ir = load_scene_ir(&ir_path).expect("load examples/ch1_protobuf_showcase.json");

    assert_eq!(ir.canvas.width, 1920);
    assert_eq!(ir.canvas.height, 1080);
    assert_eq!(ir.canvas.fps, 30);
    assert_eq!(ir.canvas.duration_frames, 150);

    let mut fonts = FontLibrary::new(ir.fonts.clone());
    let mut scene = Scene::new();

    for &frame in &[0u32, 20, 80, 135, 149] {
        let boxes = compute_scene_layout(&ir, &mut fonts, frame as f64)
            .expect("Taffy layout computation");
        assert!(boxes.len() > 20, "expected rich node tree, got {}", boxes.len());

        // Root 0 = editorial-header (0..168), root divider (168..170), vector-stage (170..1026), footer (1026..1080)
        assert_eq!(boxes[0].y, 0.0);
        assert_eq!(boxes[0].height, 168.0);

        // Verify all computed boxes sit within the 1920x1080 canvas bounds
        for (i, b) in boxes.iter().enumerate() {
            assert!(
                b.x >= -1.0 && b.y >= -1.0 && b.x + b.width <= 1921.0 && b.y + b.height <= 1081.0,
                "frame {frame} node #{i} out of canvas bounds: {b:?}"
            );
        }

        build_frame_scene(&ir, &mut fonts, frame, &mut scene)
            .expect("build Vello scene for showcase frame");
        assert!(!scene.encoding().is_empty());
    }
}

#[test]
fn cinema_doc_showcase_validates_film_metadata_cinema_and_assets() {
    let manifest_dir = Path::new(env!("CARGO_MANIFEST_DIR"));
    let ir_path = manifest_dir.join("examples/cinema_doc_showcase.json");
    let loaded = load_input_ir(&ir_path).expect("load cinema_doc_showcase.json");
    let mut assets = loaded.build_asset_library();

    let LoadedInput::Film { ir: film, .. } = loaded else {
        panic!("expected multi-scene FilmIr");
    };
    assert_eq!(film.width, 1080);
    assert_eq!(film.height, 1920);
    assert_eq!(film.scenes.len(), 5);

    let compiled = CompiledFilmTimeline::compile(&film).expect("compile cinema film timeline");
    assert!(compiled.total_frames > 400);

    let mut fonts = FontLibrary::new(Default::default());
    let mut scene = Scene::new();
    for entry in &film.scenes {
        assert!(entry.scene.meta.is_some(), "scene {} missing storyboard meta", entry.id);
        assert!(entry.scene.cinema.is_some(), "scene {} missing cinema 3D config", entry.id);
        scene.reset();
        append_frame_scene_with_assets(
            &entry.scene,
            &mut fonts,
            Some(&mut assets),
            24,
            &mut scene,
            Some(&entry.id),
            None,
            1.0,
            None,
        )
        .expect("encode cinema 2D overlay");
    }

    // Verify built-in procedural cinema textures decode cleanly
    for name in [
        "window_grid",
        "wood_desk",
        "topo_map",
        "blueprint_grid",
        "steel_door_left",
        "steel_door_right",
        "brushed_metal",
        "asphalt",
    ] {
        let img = synthesize_procedural_texture(name).expect("procedural texture");
        assert_eq!(img.width, 512);
        assert_eq!(img.height, 512);
        assert_eq!(img.rgba.len(), 512 * 512 * 4);
    }

    // Verify fail-closed asset trust enforcement on untrusted AssetLibrary
    let untrusted = AssetLibrary::new(BTreeMap::new(), None, false);
    assert!(untrusted.load_bytes("/etc/hosts").is_err());

    // Verify canonical Cowrie untrusted trust gate allows procedural:// + meta.narration
    // and rejects host filesystem paths inside cinema textures or voice_tracks.
    let raw_json: serde_json::Value =
        serde_json::from_str(&std::fs::read_to_string(&ir_path).unwrap()).unwrap();
    let empty_assets = BTreeMap::new();
    vello_motion::cowrie_bundle::enforce_bundle_trust_gate(
        &raw_json,
        &empty_assets,
        vello_motion::cowrie_bundle::BundleTrust::untrusted(),
    )
    .expect("procedural:// showcase must pass untrusted Cowrie gate");

    let mut hostile = raw_json.clone();
    hostile["scenes"][0]["scene"]["cinema"]["objects"][0]["material"]["texture"] =
        serde_json::Value::String("/etc/passwd".to_string());
    assert!(
        vello_motion::cowrie_bundle::enforce_bundle_trust_gate(
            &hostile,
            &empty_assets,
            vello_motion::cowrie_bundle::BundleTrust::untrusted(),
        )
        .is_err(),
        "untrusted bundle must block host path in material.texture"
    );
}

#[test]
fn glb_binary_mesh_parser_loads_triangle_cleanly() {
    // Construct a minimal spec-compliant binary glTF 2.0 (.glb) containing 1 triangle
    let mut bin: Vec<u8> = Vec::new();
    let positions: [[f32; 3]; 3] = [[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.0, 1.0, 0.0]];
    for p in positions {
        for v in p {
            bin.extend_from_slice(&v.to_le_bytes());
        }
    }
    let indices: [u16; 3] = [0, 1, 2];
    for idx in indices {
        bin.extend_from_slice(&idx.to_le_bytes());
    }
    while bin.len() % 4 != 0 {
        bin.push(0);
    }

    let json = format!(
        r#"{{
            "asset": {{"version": "2.0"}},
            "buffers": [{{"byteLength": {}}}],
            "bufferViews": [
                {{"buffer": 0, "byteOffset": 0, "byteLength": 36}},
                {{"buffer": 0, "byteOffset": 36, "byteLength": 6}}
            ],
            "accessors": [
                {{"bufferView": 0, "componentType": 5126, "count": 3, "type": "VEC3"}},
                {{"bufferView": 1, "componentType": 5123, "count": 3, "type": "SCALAR"}}
            ],
            "meshes": [{{"primitives": [{{"attributes": {{"POSITION": 0}}, "indices": 1}}]}}]
        }}"#,
        bin.len()
    );
    let mut json_bytes = json.into_bytes();
    while json_bytes.len() % 4 != 0 {
        json_bytes.push(b' ');
    }

    let total_len = (12 + 8 + json_bytes.len() + 8 + bin.len()) as u32;
    let mut glb = Vec::with_capacity(total_len as usize);
    glb.extend_from_slice(b"glTF");
    glb.extend_from_slice(&2u32.to_le_bytes());
    glb.extend_from_slice(&total_len.to_le_bytes());
    glb.extend_from_slice(&(json_bytes.len() as u32).to_le_bytes());
    glb.extend_from_slice(&0x4E4F_534Au32.to_le_bytes());
    glb.extend_from_slice(&json_bytes);
    glb.extend_from_slice(&(bin.len() as u32).to_le_bytes());
    glb.extend_from_slice(&0x004E_4942u32.to_le_bytes());
    glb.extend_from_slice(&bin);

    let mesh = parse_glb_mesh(&glb).expect("parse minimal GLB");
    assert_eq!(mesh.vertices.len(), 3);
    assert_eq!(mesh.indices, vec![0, 1, 2]);
    assert_eq!(mesh.vertices[1].pos, [1.0, 0.0, 0.0]);
}

#[test]
fn upgraded_pbr_procedural_maps_geometry_and_trust_gate_hold() {
    use vello_motion::cinema3d::{
        CinemaConfig, build_gear_mesh, build_slotted_disc_mesh, build_sparks_mesh,
    };

    // 1. All procedural PBR normal/ORM, radial metal, spark mask & HDRI maps synthesize cleanly
    for (name, ew, eh) in [
        ("wood_desk_normal", 512, 512),
        ("wood_desk_mr", 512, 512),
        ("brushed_metal_normal", 512, 512),
        ("brushed_metal_mr", 512, 512),
        ("radial_metal", 512, 512),
        ("radial_metal_normal", 512, 512),
        ("radial_metal_mr", 512, 512),
        ("spark_streak", 128, 32),
        ("hdri_workshop", 512, 256),
        ("hdri_daylight", 512, 256),
        ("hdri_noir", 512, 256),
    ] {
        let img = synthesize_procedural_texture(name).expect(name);
        assert_eq!((img.width, img.height), (ew, eh), "{name} dims");
        if name.ends_with("_normal") {
            // Tangent-space normal map Z channel must point outward (> 128)
            assert!(img.rgba[2] > 128, "{name} expected positive Z normal");
        }
    }
    // Spark mask must have transparent borders and bright incandescent core near u=0.82, v=0.5
    let spark = synthesize_procedural_texture("spark_streak").unwrap();
    let corner_a = spark.rgba[3];
    let core_idx = ((16 * 128 + 105) * 4) as usize;
    assert!(corner_a < 10, "spark border should be feathered transparent, got {corner_a}");
    assert!(spark.rgba[core_idx + 3] > 200, "spark head core should be bright opaque");

    // 2. Beveled slotted disc & watertight gear produce radial UVs in [0, 1]
    let disc = build_slotted_disc_mesh(1.0, 0.3, 0.12, 6, 48);
    assert!(disc.vertices.len() > 400);
    assert!(disc.vertices.iter().all(|v| v.uv[0] >= -0.01 && v.uv[0] <= 1.01 && v.uv[1] >= -0.01 && v.uv[1] <= 1.01));

    let gear = build_gear_mesh(1.0, 0.3, 0.12, 16);
    assert!(gear.indices.len() > 500);

    let sparks = build_sparks_mesh(24, 0.8, 1.0, 0.22, 1963, 0.45);
    assert_eq!(sparks.vertices.len(), 24 * 4);
    assert_eq!(sparks.indices.len(), 24 * 6);

    // 3. CinemaConfig serde roundtrip for env_hdri, env_intensity, ssao_strength, ssao_radius
    let cfg_json = serde_json::json!({
        "env_hdri": "procedural://hdri_workshop",
        "env_intensity": 1.25,
        "post_fx": { "ssao_strength": 0.55, "ssao_radius": 0.32 }
    });
    let cfg: CinemaConfig = serde_json::from_value(cfg_json).expect("deserialize CinemaConfig");
    assert_eq!(cfg.env_hdri.as_deref(), Some("procedural://hdri_workshop"));
    assert!((cfg.env_intensity - 1.25).abs() < 1e-6);
    assert!((cfg.post_fx.ssao_strength - 0.55).abs() < 1e-6);

    // 4. Untrusted Cowrie trust gate MUST block host paths in env_hdri & normal_texture
    let empty_assets = BTreeMap::new();
    let hostile_hdri = serde_json::json!({
        "cinema": { "env_hdri": "/etc/passwd" }
    });
    assert!(vello_motion::cowrie_bundle::enforce_bundle_trust_gate(
        &hostile_hdri,
        &empty_assets,
        vello_motion::cowrie_bundle::BundleTrust::untrusted(),
    ).is_err());
    let safe_hdri = serde_json::json!({
        "cinema": { "env_hdri": "procedural://hdri_workshop", "objects": [{ "material": { "normal_texture": "procedural://radial_metal_normal" } }] }
    });
    vello_motion::cowrie_bundle::enforce_bundle_trust_gate(
        &safe_hdri,
        &empty_assets,
        vello_motion::cowrie_bundle::BundleTrust::untrusted(),
    ).expect("procedural:// env_hdri and normal_texture must pass untrusted gate");

    // Untrusted Cowrie trust gate must also block external video:// URIs
    let hostile_video = serde_json::json!({
        "nodes": [{ "type": "image", "src": "video:///etc/passwd.mp4" }]
    });
    assert!(vello_motion::cowrie_bundle::enforce_bundle_trust_gate(
        &hostile_video,
        &empty_assets,
        vello_motion::cowrie_bundle::BundleTrust::untrusted(),
    ).is_err());

    // Untrusted Cowrie trust gate: allow curated shader://<collection>/<slug> & inline GLSL,
    // block host shader paths, traversal URIs, and external shader channel textures.
    let safe_shader = serde_json::json!({
        "shader": {
            "src": "shader://mechanical/02_involute_gear_pair",
            "channels": ["procedural://brushed_metal", null, null, null]
        }
    });
    vello_motion::cowrie_bundle::enforce_bundle_trust_gate(
        &safe_shader,
        &empty_assets,
        vello_motion::cowrie_bundle::BundleTrust::untrusted(),
    ).expect("curated shader:// URI must pass untrusted gate");

    let safe_inline_shader = serde_json::json!({
        "shader": {
            "inline": "#version 300 es\n// https://example.com\nprecision highp float; out vec4 fragColor; void main(){ fragColor = vec4(1.0); }"
        }
    });
    vello_motion::cowrie_bundle::enforce_bundle_trust_gate(
        &safe_inline_shader,
        &empty_assets,
        vello_motion::cowrie_bundle::BundleTrust::untrusted(),
    ).expect("inline GLSL shader must pass untrusted gate");

    for hostile_shader in [
        serde_json::json!({ "shader": { "src": "/etc/passwd.glsl" } }),
        serde_json::json!({ "shader": { "src": "shader://../../etc/passwd" } }),
        serde_json::json!({ "shader": { "src": "shader://mechanical/02_involute_gear_pair", "channels": ["/etc/shadow.png", null, null, null] } }),
    ] {
        assert!(
            vello_motion::cowrie_bundle::enforce_bundle_trust_gate(
                &hostile_shader,
                &empty_assets,
                vello_motion::cowrie_bundle::BundleTrust::untrusted(),
            ).is_err(),
            "expected hostile shader config to be blocked: {hostile_shader}"
        );
    }
}
