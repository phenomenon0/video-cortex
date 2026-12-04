use std::path::Path;
use vello::Scene;
use vello_motion::fonts::FontLibrary;
use vello_motion::layout::compute_scene_layout;
use vello_motion::load_scene_ir;
use vello_motion::render::build_frame_scene;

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
