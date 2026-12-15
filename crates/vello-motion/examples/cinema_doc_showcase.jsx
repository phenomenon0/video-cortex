/**
 * Video Cortex v1.1 Cinema Documentary Showcase (9:16 Vertical — 1080x1920 @ 30fps)
 *
 * Demonstrates all 4 cinema upgrades + Visual Storyboard metadata:
 *   1. Scene 1 (2.5D Archival Desk & Polaroids): Archival portrait cutout + tungsten window grid
 *      + tilted vintage wood desk & Polaroids with camera tilt-down & rack-focus DoF.
 *   2. Scene 2 (3D Exploded Mechanical Clutch): Spinning slotted metallic PBR clutch discs,
 *      glowing hot friction ring, HDR radial sparks (bloom!), shaft, and crisp Vello `[ CLUTCH SLIPPING ]` callout.
 *   3. Scene 3 (3D Sliding Steel Factory Doors): Animated weathered steel DoorPair3d slamming shut
 *      across an archival workshop plate with red rim light & physical DoorSlam modal Foley.
 *   4. Scene 4 (3D Rack-Focus Face-Off + Neon Bokeh): Foreground & background cutouts separated
 *      in Z-depth in front of a glowing crimson studio backdrop; optical focus smoothly racks
 *      from foreground (2.6m) to background (5.4m) with CoinDrop + PaperSnap Foley.
 *   5. Scene 5 (Through-the-Clutch Fly-Through Finale): Camera flies straight through the center
 *      aperture of a glowing red slotted clutch disc toward a rotating mechanical gear & kinetic 1963 title.
 */
import {
  h,
  Film,
  SceneSlide,
  FlexBox,
  Rect,
  Text,
  Path,
  HighlighterSpan,
  Image,
  Easing,
  Transition,
  Look,
  FilterSweep,
  ProceduralTex,
  cinemaGrade,
  audioTransition,
  interpolate,
  spring,
} from "../bridge/dsl.mjs";

export default function buildCinemaDocShowcase() {
  return (
    <Film
      width={1080}
      height={1920}
      fps={30}
      grade={cinemaGrade({ look: Look.kodak500T, halation: 0.72, grain: 0.52 })}
      audioMap={{
        sample_rate: 48000,
        duration_sec: 15.0,
        sfx_gain: 0.78,
        reverb_mix: 0.18,
        auto_transition_sfx: true,
        procedural_score: {
          mood: "tense_documentary",
          bpm: 112,
          root_hz: 73.42,
          gain: 0.30,
          duck_weight: 0.80,
          accent_times_sec: [0.0, 3.0, 6.2, 9.2, 12.2],
        },
        sfx: [
          { time_sec: 0.15, kind: { type: "sub_drop", start_hz: 84, end_hz: 28, dur_s: 0.75 }, pan: 0.0, gain: 0.9 },
          { time_sec: 1.45, kind: { type: "paper_snap", stiffness: 0.85 }, pan: -0.35, gain: 0.85 },
          { time_sec: 2.85, kind: { type: "whip_whoosh", dur_s: 0.34, pan_start: -0.9, pan_end: 0.9, pitch_hz: 760 }, pan: 0.0, gain: 0.85 },
          { time_sec: 3.20, kind: { type: "metallic_impact", material: "steel", size: 1.1, hardness: 0.85, decay_s: 0.65 }, pan: 0.1, gain: 0.82 },
          { time_sec: 3.55, kind: { type: "spark_crackle", dur_s: 1.8, density: 44 }, pan: 0.0, gain: 0.70 },
          { time_sec: 4.90, kind: { type: "mechanical_ratchet", clicks: 9, rate_hz: 15, pitch_hz: 1520 }, pan: -0.2, gain: 0.72 },
          { time_sec: 6.35, kind: { type: "door_slam", weight: 1.35 }, pan: 0.0, gain: 1.0 },
          { time_sec: 9.20, kind: { type: "tension_riser", dur_s: 1.6, start_hz: 85, end_hz: 880 }, pan: 0.0, gain: 0.65 },
          { time_sec: 9.90, kind: { type: "coin_drop", bounces: 5, base_freq_hz: 2650 }, pan: -0.4, gain: 0.85 },
          { time_sec: 10.95, kind: { type: "paper_snap", stiffness: 1.1 }, pan: 0.4, gain: 0.88 },
          { time_sec: 12.15, kind: { type: "engine_rev", dur_s: 2.2, start_rpm: 1400, peak_rpm: 7600, end_rpm: 2800, cylinders: 12 }, pan: 0.0, gain: 0.88 },
          { time_sec: 14.10, kind: { type: "sub_drop", start_hz: 90, end_hz: 26, dur_s: 0.85 }, pan: 0.0, gain: 0.95 },
        ],
      }}
    >
      {/* SCENE 1 — 2.5D Archival Portrait & Polaroid Desk with Rack Focus */}
      <SceneSlide
        id="s01_archival_desk"
        durationFrames={96}
        bgColor="#120E0B"
        meta={{
          title: "The Tractor Maker's Ferrari",
          beat: "Hook",
          speaker: "Narrator",
          narration: "In 1963, a tractor maker bought a Ferrari — and its slipping clutch would ignite a legend.",
          camera_notes: "Tilt down from warm tungsten studio portrait to archival Polaroid desk; rack focus 4.6m -> 2.7m.",
          status: "draft",
          preview_frames: [12, 48, 84],
          sources: [
            {
              title: "Archival Studio Window & Drafting Desk",
              asset: "procedural://window_grid",
              license: "Procedural Video Cortex Plate",
              creator: "Video Cortex",
            },
          ],
        }}
        cinema={{
          ambient_color: "#FFE3BD",
          ambient_strength: 0.28,
          fog_color: "#120D09",
          fog_density: 0.045,
          env_hdri: ProceduralTex.hdriWorkshop,
          env_intensity: 1.15,
          camera: {
            position: [
              interpolate([0, 95], [-0.18, 0.14], { easing: Easing.easeInOutCubic }),
              interpolate([0, 95], [0.65, -0.35], { easing: Easing.easeInOutCubic }),
              interpolate([0, 95], [4.9, 3.85], { easing: Easing.easeOutCubic }),
            ],
            target: [
              0.0,
              interpolate([0, 95], [0.22, -0.58], { easing: Easing.easeInOutCubic }),
              0.0,
            ],
            fov_deg: 38,
            focus_distance: interpolate([0, 35, 78], [4.8, 4.5, 2.75], { easing: Easing.easeInOutCubic }),
            aperture: 0.62,
            shake_amp: 0.012,
            shake_freq: 1.8,
          },
          lights: [
            { position: [-2.6, 3.4, 4.2], color: "#FFD59A", intensity: 4.2 },
            { position: [3.2, 1.8, 2.6], color: "#E85D3F", intensity: 2.2 },
            { position: [0.0, -1.8, 3.0], color: "#FFE8C2", intensity: 1.4 },
          ],
          post_fx: {
            dof_enabled: true,
            dof_max_blur: 14.0,
            motion_blur_shutter: 0.35,
            bloom_threshold: 0.88,
            bloom_intensity: 0.36,
            vignette: 0.42,
            film_grain: 0.04,
            exposure: 1.08,
            contrast: 1.07,
            saturation: 0.96,
            warmth: 0.22,
            chromatic_aberration: 0.12,
            ssao_strength: 0.48,
            ssao_radius: 0.28,
          },
          objects: [
            {
              id: "studio_window",
              type: "plane3d",
              width: 5.6,
              height: 6.2,
              transform: { position: [-0.8, 1.1, -2.6], rotation_deg: [0, 8, 0] },
              material: {
                texture: "procedural://window_grid",
                color: "#FFE5BA",
                emissive: "#FFAA55",
                emissive_strength: 0.42,
                unlit: true,
              },
            },
            {
              id: "wood_table",
              type: "box3d",
              width: 5.8,
              height: 0.18,
              depth: 4.2,
              transform: { position: [0.0, -1.45, 0.2], rotation_deg: [12, 0, 0] },
              material: {
                texture: "procedural://wood_desk",
                color: "#CFA67A",
                metallic: 0.05,
                roughness: 0.72,
              },
            },
            {
              id: "blueprint_sheet",
              type: "plane3d",
              width: 2.8,
              height: 2.1,
              transform: { position: [0.0, -1.25, 0.25], rotation_deg: [-78, 0, -6] },
              material: {
                texture: "procedural://blueprint_grid",
                color: "#F3E8D0",
                roughness: 0.85,
              },
            },
            {
              id: "polaroid_left",
              type: "plane3d",
              width: 1.05,
              height: 0.88,
              polaroid_border: true,
              transform: {
                position: [-0.52, -0.78, 1.15],
                rotation_deg: [-28, 12, -8],
              },
              material: {
                texture: "procedural://topo_map",
                color: "#FFF4E0",
                roughness: 0.45,
                rim_color: "#FFCA80",
                rim_strength: 0.4,
              },
            },
            {
              id: "polaroid_right",
              type: "plane3d",
              width: 1.05,
              height: 0.88,
              polaroid_border: true,
              transform: {
                position: [0.55, -0.72, 1.28],
                rotation_deg: [-24, -10, 6],
              },
              material: {
                texture: "procedural://brushed_metal",
                color: "#E8C9A4",
                roughness: 0.4,
                rim_color: "#FF5E3A",
                rim_strength: 0.55,
              },
            },
          ],
        }}
      >
        <FlexBox
          style={{
            width: 1080,
            height: 1920,
            padding: [160, 72, 220, 72],
            justifyContent: "space_between",
            alignItems: "center",
          }}
        >
          <FlexBox style={{ alignItems: "center", gap: 14 }}>
            <Text
              text="1963 · MODENA, ITALY"
              fontFamily="mono"
              fontWeight="bold"
              fontSize={26}
              letterSpacing={4}
              color="#F5C06B"
              opacity={interpolate([6, 22], [0, 0.95])}
            />
            <Text
              text="THE CLUTCH THAT BUILT A RIVAL"
              fontFamily="sans"
              fontWeight="extrabold"
              fontSize={58}
              color="#FFF8EE"
              align="center"
              transform={{ translateY: spring({ from: 26, to: 0, startFrame: 8, stiffness: 160, damping: 20 }) }}
              opacity={interpolate([8, 24], [0, 1])}
            />
          </FlexBox>

          <FlexBox
            style={{ alignItems: "center", gap: 14 }}
            opacity={interpolate([34, 52], [0, 1])}
          >
            <HighlighterSpan
              text="BOUGHT A FERRARI"
              fontFamily="sans"
              fontWeight="extrabold"
              fontSize={52}
              textColor="#16110D"
              highlightColor="#F5B841"
              progress={interpolate([38, 60], [0, 1], { easing: Easing.easeOutCubic })}
            />
            <Text
              text="AND FOUND A 10-LIRE TRACTOR PART INSIDE"
              fontFamily="mono"
              fontWeight="semibold"
              fontSize={24}
              letterSpacing={2}
              color="#EADFD0"
              align="center"
            />
          </FlexBox>
        </FlexBox>
      </SceneSlide>

      {/* SCENE 2 — 3D Exploded Metallic Clutch + Glowing Friction Plate + Sparks */}
      <SceneSlide
        id="s02_exploded_clutch"
        durationFrames={96}
        overlapPrevFrames={14}
        transition={Transition.whipPanLeft}
        audioTransition={audioTransition({
          filterSweep: FilterSweep.lowPassOpen,
          sweepDurSec: 0.75,
        })}
        grade={cinemaGrade({ look: Look.bleachBypass, halation: 0.65, grain: 0.55 })}
        bgColor="#090708"
        meta={{
          title: "Exploded 3D Clutch Assembly",
          beat: "Problem",
          speaker: "Narrator",
          narration: "Driven hard, the clutch slipped — glowing white-hot under load until his own mechanics tore it apart.",
          camera_notes: "Orbit & push into 3D exploded PBR clutch stack with emissive orange friction disc & sparks.",
          status: "draft",
          preview_frames: [12, 48, 84],
        }}
        cinema={{
          ambient_color: "#2E2528",
          ambient_strength: 0.24,
          fog_color: "#090708",
          fog_density: 0.055,
          env_hdri: ProceduralTex.hdriWorkshop,
          env_intensity: 1.30,
          camera: {
            position: [
              interpolate([0, 95], [-1.35, 1.2], { easing: Easing.easeInOutCubic }),
              interpolate([0, 95], [1.65, 1.05], { easing: Easing.easeInOutCubic }),
              interpolate([0, 95], [6.4, 5.35], { easing: Easing.easeOutCubic }),
            ],
            target: [0.0, -0.05, 0.0],
            fov_deg: 40,
            focus_distance: 5.7,
            aperture: 0.30,
            shake_amp: 0.015,
            shake_freq: 3.2,
          },
          lights: [
            { position: [3.2, 4.0, 4.0], color: "#FFFFFF", intensity: 4.6 },
            { position: [-3.5, -1.5, 2.5], color: "#FF5A1F", intensity: 5.0 },
            { position: [0.0, 2.5, -3.5], color: "#88B4FF", intensity: 2.6 },
          ],
          post_fx: {
            dof_enabled: true,
            dof_max_blur: 12.0,
            motion_blur_shutter: 0.45,
            bloom_threshold: 0.82,
            bloom_intensity: 0.65,
            vignette: 0.48,
            film_grain: 0.032,
            exposure: 1.05,
            contrast: 1.10,
            saturation: 1.06,
            warmth: 0.06,
            chromatic_aberration: 0.16,
            ssao_strength: 0.48,
            ssao_radius: 0.28,
          },
          objects: [
            {
              id: "central_shaft",
              type: "cylinder3d",
              radius: 0.13,
              height: 4.6,
              segments: 32,
              transform: { position: [0.0, 0.0, 0.0] },
              material: {
                texture: "procedural://brushed_metal",
                color: "#CBD4DE",
                metallic: 0.94,
                roughness: 0.22,
                rim_color: "#FFE4CC",
                rim_strength: 0.6,
              },
            },
            {
              id: "flywheel_top",
              type: "disc3d",
              outer_radius: 1.25,
              inner_radius: 0.28,
              thickness: 0.14,
              slots: 6,
              segments: 48,
              transform: {
                position: [0.0, interpolate([0, 45, 95], [0.42, 1.15, 1.05], { easing: Easing.easeOutCubic }), 0.0],
                rotation_deg: [90, 0, interpolate([0, 95], [0, 260])],
              },
              material: {
                texture: ProceduralTex.radialMetal,
                color: "#D8E0E8",
                metallic: 0.92,
                roughness: 0.24,
                rim_color: "#FFFFFF",
                rim_strength: 0.7,
              },
            },
            {
              id: "hot_friction_disc",
              type: "disc3d",
              outer_radius: 1.18,
              inner_radius: 0.36,
              thickness: 0.11,
              slots: 8,
              segments: 48,
              transform: {
                position: [0.0, 0.0, 0.0],
                rotation_deg: [90, 0, interpolate([0, 95], [0, -540])],
              },
              material: {
                texture: ProceduralTex.radialMetal,
                color: "#E8561A",
                metallic: 0.62,
                roughness: 0.32,
                emissive: "#FF3B08",
                emissive_strength: interpolate([0, 35, 85], [0.55, 1.45, 1.2]),
                rim_color: "#FFAA44",
                rim_strength: 0.9,
              },
            },
            {
              id: "pressure_plate_bottom",
              type: "disc3d",
              outer_radius: 1.28,
              inner_radius: 0.32,
              thickness: 0.16,
              slots: 0,
              segments: 48,
              transform: {
                position: [0.0, interpolate([0, 45, 95], [-0.42, -1.12, -1.02], { easing: Easing.easeOutCubic }), 0.0],
                rotation_deg: [90, 0, interpolate([0, 95], [0, 180])],
              },
              material: {
                texture: ProceduralTex.radialMetal,
                color: "#AEB8C4",
                metallic: 0.90,
                roughness: 0.28,
              },
            },
            {
              id: "clutch_sparks",
              type: "spark_emitter3d",
              count: 48,
              radius: 1.18,
              speed: 1.9,
              streak_length: 0.30,
              seed: 1963,
              transform: { position: [0.0, 0.0, 0.0], rotation_deg: [90, 0, 0] },
              material: {
                texture: ProceduralTex.sparkStreak,
                emissive: "#FF7B24",
                emissive_strength: 4.0,
              },
            },
          ],
        }}
      >
        <FlexBox
          style={{
            width: 1080,
            height: 1920,
            padding: [180, 72, 230, 72],
            justifyContent: "space_between",
            alignItems: "center",
          }}
        >
          <Text
            text="EXPLODED MECHANICAL CUTAWAY"
            fontFamily="mono"
            fontWeight="bold"
            fontSize={24}
            letterSpacing={4}
            color="#FF8C42"
            opacity={interpolate([8, 22], [0, 0.92])}
          />

          <FlexBox style={{ alignItems: "center", gap: 18 }}>
            <Path
              d="M 0 0 L 180 0 L 230 -70"
              stroke="#FFFFFFCC"
              strokeWidth={3}
              trimEnd={interpolate([16, 42], [0, 1], { easing: Easing.easeOutCubic })}
              arrowEnd={true}
              arrowSize={10}
              style={{ width: 240, height: 80 }}
            />
            <Rect
              fill="#0A0A0CCC"
              stroke="#FF5C28"
              strokeWidth={2.5}
              borderRadius={6}
              style={{ padding: [14, 28] }}
              opacity={interpolate([22, 36], [0, 1])}
            >
              <Text
                text="[  CLUTCH SLIPPING  ]"
                fontFamily="mono"
                fontWeight="bold"
                fontSize={34}
                letterSpacing={3}
                color="#FFF5EA"
              />
            </Rect>
          </FlexBox>
        </FlexBox>
      </SceneSlide>

      {/* SCENE 3 — 3D Sliding Weathered Steel Factory Doors + Archival Reveal */}
      <SceneSlide
        id="s03_factory_doors"
        durationFrames={90}
        overlapPrevFrames={16}
        transition={Transition.filmBurn}
        audioTransition={audioTransition({
          reverseReverb: true,
          reverseReverbDurSec: 0.55,
        })}
        grade={cinemaGrade({ look: Look.archival16mm, halation: 0.85, grain: 0.65, gateWeave: 0.25 })}
        bgColor="#100D0B"
        meta={{
          title: "Behind Closed Maranello Doors",
          beat: "Conflict",
          speaker: "Narrator",
          narration: "The factory kept his car for hours — and never let him watch.",
          camera_notes: "Heavy weathered steel DoorPair3d slams shut across backlit workshop plate with red rim glow.",
          status: "draft",
          preview_frames: [10, 44, 78],
        }}
        cinema={{
          ambient_color: "#6B5749",
          ambient_strength: 0.25,
          fog_color: "#0E0B0A",
          fog_density: 0.04,
          env_hdri: ProceduralTex.hdriWorkshop,
          env_intensity: 1.10,
          camera: {
            position: [0.0, 0.12, interpolate([0, 90], [5.8, 4.9], { easing: Easing.easeOutCubic })],
            target: [0.0, 0.12, 0.0],
            fov_deg: 44,
            focus_distance: 5.0,
            aperture: 0.25,
            shake_amp: interpolate([32, 36, 48], [0.004, 0.075, 0.005]),
            shake_freq: 14.0,
          },
          lights: [
            { position: [0.0, 2.4, 4.0], color: "#E8EEFF", intensity: 3.2 },
            { position: [0.0, 0.2, -1.8], color: "#FFAD52", intensity: 5.5 },
            { position: [-2.8, 1.5, 2.2], color: "#D6362C", intensity: 2.4 },
          ],
          post_fx: {
            dof_enabled: true,
            dof_max_blur: 10.0,
            motion_blur_shutter: 0.50,
            bloom_threshold: 0.85,
            bloom_intensity: 0.35,
            vignette: 0.50,
            film_grain: 0.042,
            exposure: 1.06,
            contrast: 1.09,
            saturation: 0.94,
            warmth: 0.14,
            chromatic_aberration: 0.10,
            ssao_strength: 0.48,
            ssao_radius: 0.28,
          },
          objects: [
            {
              id: "workshop_backdrop",
              type: "plane3d",
              width: 3.9,
              height: 5.6,
              transform: { position: [0.0, 0.0, -1.6] },
              material: {
                texture: "procedural://window_grid",
                color: "#FFD18F",
                emissive: "#E68A32",
                emissive_strength: 0.55,
                unlit: true,
              },
            },
            {
              id: "factory_doors",
              type: "door_pair3d",
              total_width: 3.4,
              height: 5.2,
              thickness: 0.18,
              open: interpolate([0, 14, 34], [0.68, 0.62, 0.0], { easing: Easing.easeInCubic }),
              transform: { position: [0.0, 0.0, 0.25] },
              material: {
                color: "#DCE2E8",
                metallic: 0.68,
                roughness: 0.52,
                rim_color: "#FF6A4A",
                rim_strength: 0.45,
              },
            },
          ],
        }}
      >
        <FlexBox
          style={{
            width: 1080,
            height: 1920,
            padding: [190, 72, 230, 72],
            justifyContent: "end",
            alignItems: "center",
            gap: 16,
          }}
        >
          <Text
            text="NEVER LET HIM WATCH"
            fontFamily="sans"
            fontWeight="extrabold"
            fontSize={62}
            color="#FFFFFF"
            align="center"
            transform={{ scale: spring({ from: 1.18, to: 1.0, startFrame: 34, stiffness: 220, damping: 18 }) }}
            opacity={interpolate([33, 42], [0, 1])}
          />
          <Text
            text="MARANELLO SERVICE BAY · RESTRICTED"
            fontFamily="mono"
            fontWeight="bold"
            fontSize={24}
            letterSpacing={3}
            color="#F87171"
            opacity={interpolate([38, 50], [0, 0.92])}
          />
        </FlexBox>
      </SceneSlide>

      {/* SCENE 4 — 3D Rack-Focus Confrontation (10 Lire vs 1000 Lire + Multi-Voice Beat) */}
      <SceneSlide
        id="s04_rack_focus_faceoff"
        durationFrames={96}
        overlapPrevFrames={14}
        transition={Transition.opticalCrossZoom}
        grade={cinemaGrade({ look: Look.barryLyndon, halation: 0.95, diffusion: 0.32, grain: 0.55 })}
        bgColor="#0B0607"
        meta={{
          title: "10 Lire vs 1,000 Lire — Rack Focus",
          beat: "Climax",
          speaker: "Enzo Ferrari",
          narration: "Ten lire for a tractor. A thousand from Ferrari. 'You can drive a tractor, Lamborghini — never a Ferrari.'",
          camera_notes: "Shallow DoF aperture=0.82 racks focus cleanly from foreground bronze coin (2.5m) to rear neon crimson monolith (5.5m).",
          status: "draft",
          preview_frames: [14, 48, 84],
        }}
        cinema={{
          ambient_color: "#2A1518",
          ambient_strength: 0.22,
          fog_color: "#0C0608",
          fog_density: 0.05,
          env_hdri: ProceduralTex.hdriWorkshop,
          env_intensity: 1.20,
          camera: {
            position: [
              interpolate([0, 95], [-0.28, 0.28], { easing: Easing.easeInOutCubic }),
              0.15,
              4.6,
            ],
            target: [0.0, 0.0, 0.0],
            fov_deg: 36,
            focus_distance: interpolate([0, 32, 66, 95], [2.45, 2.45, 5.45, 2.55], { easing: Easing.easeInOutCubic }),
            aperture: 0.82,
            shake_amp: 0.008,
            shake_freq: 1.5,
          },
          lights: [
            { position: [-2.5, 2.5, 4.0], color: "#FFE3BD", intensity: 3.4 },
            { position: [2.2, 1.8, -1.8], color: "#FF1E2D", intensity: 6.5 },
            { position: [0.0, -2.0, 2.5], color: "#F59E0B", intensity: 2.0 },
          ],
          post_fx: {
            dof_enabled: true,
            dof_max_blur: 18.0,
            motion_blur_shutter: 0.25,
            bloom_threshold: 0.78,
            bloom_intensity: 0.72,
            vignette: 0.56,
            film_grain: 0.038,
            exposure: 1.05,
            contrast: 1.12,
            saturation: 1.08,
            warmth: 0.08,
            chromatic_aberration: 0.14,
            ssao_strength: 0.48,
            ssao_radius: 0.28,
          },
          objects: [
            {
              id: "neon_bar_bg",
              type: "box3d",
              width: 2.9,
              height: 0.34,
              depth: 0.14,
              transform: { position: [0.0, 1.25, -1.35] },
              material: {
                color: "#FF2A2A",
                emissive: "#FF1820",
                emissive_strength: 3.4,
                unlit: true,
              },
            },
            {
              id: "rear_plate_ferrari",
              type: "plane3d",
              width: 1.85,
              height: 2.3,
              polaroid_border: true,
              transform: { position: [0.48, -0.05, -0.90], rotation_deg: [0, -14, 2] },
              material: {
                texture: "procedural://asphalt",
                color: "#E8C0B4",
                roughness: 0.42,
                rim_color: "#FF2E36",
                rim_strength: 1.6,
              },
            },
            {
              id: "foreground_coin",
              type: "cylinder3d",
              radius: 0.52,
              height: 0.10,
              segments: 48,
              transform: {
                position: [-0.46, -0.18, 2.10],
                rotation_deg: [76, interpolate([0, 95], [-18, 38]), 12],
              },
              material: {
                texture: ProceduralTex.radialMetal,
                color: "#E8B968",
                metallic: 0.92,
                roughness: 0.24,
                rim_color: "#FFE3A0",
                rim_strength: 0.9,
              },
            },
          ],
        }}
      >
        <FlexBox
          style={{
            width: 1080,
            height: 1920,
            padding: [170, 72, 220, 72],
            justifyContent: "space_between",
            alignItems: "center",
          }}
        >
          <Text
            text="1963"
            fontFamily="sans"
            fontWeight="extrabold"
            fontSize={128}
            color="#EF4444"
            opacity={interpolate([8, 24], [0, 0.95])}
          />
          <Rect
            fill="#0B0708D8"
            stroke="#EF444466"
            strokeWidth={1.5}
            borderRadius={12}
            style={{ padding: [22, 30], alignItems: "center", gap: 14 }}
          >
            <Text
              text="10 LIRE  →  1,000 LIRE"
              fontFamily="mono"
              fontWeight="bold"
              fontSize={42}
              letterSpacing={2}
              color="#FDE68A"
              opacity={interpolate([10, 26], [0, 1])}
            />
            <Text
              text="“NEVER HANDLE A FERRARI PROPERLY”"
              fontFamily="serif"
              italic={true}
              fontWeight="bold"
              fontSize={40}
              color="#FFF5F5"
              align="center"
              opacity={interpolate([30, 48], [0, 1])}
            />
          </Rect>
        </FlexBox>
      </SceneSlide>

      {/* SCENE 5 — Through-the-Clutch Aperture Fly-Through + 34 KM Map Finale */}
      <SceneSlide
        id="s05_aperture_finale"
        durationFrames={96}
        overlapPrevFrames={18}
        transition={Transition.anamorphicStreakWipe}
        audioTransition={audioTransition({
          filterSweep: FilterSweep.highPassOpen,
          sweepDurSec: 0.65,
        })}
        grade={cinemaGrade({ look: Look.kodak500T, anamorphicFlare: 0.48, halation: 0.80 })}
        bgColor="#090A0E"
        meta={{
          title: "Through the Clutch — Sant'Agata 34 KM",
          beat: "Resolution",
          speaker: "Narrator",
          narration: "Thirty-four kilometers down the road, one bad clutch turned a tractor maker into Ferrari's fiercest rival.",
          camera_notes: "Camera flies straight through the spinning slotted red clutch aperture onto the Sant'Agata topo map & gear.",
          status: "draft",
          preview_frames: [14, 48, 82],
        }}
        cinema={{
          ambient_color: "#222530",
          ambient_strength: 0.28,
          fog_color: "#090A0E",
          fog_density: 0.035,
          env_hdri: ProceduralTex.hdriWorkshop,
          env_intensity: 1.25,
          camera: {
            position: [
              0.0,
              0.0,
              interpolate([0, 95], [4.6, -1.8], { easing: Easing.easeInOutCubic }),
            ],
            target: [0.0, 0.0, -5.0],
            roll_deg: interpolate([0, 95], [-10, 6], { easing: Easing.easeInOutCubic }),
            fov_deg: 46,
            focus_distance: interpolate([0, 48, 95], [2.4, 3.6, 2.8]),
            aperture: 0.42,
            shake_amp: 0.01,
            shake_freq: 2.5,
          },
          lights: [
            { position: [2.2, 2.8, -1.5], color: "#FFF2DE", intensity: 5.5 },
            { position: [-2.4, -1.2, -2.0], color: "#FF4A2A", intensity: 4.5 },
            { position: [0.0, 1.5, -2.6], color: "#FFD685", intensity: 4.8 },
          ],
          post_fx: {
            dof_enabled: true,
            dof_max_blur: 14.0,
            motion_blur_shutter: 0.55,
            bloom_threshold: 0.80,
            bloom_intensity: 0.62,
            vignette: 0.45,
            film_grain: 0.035,
            exposure: 1.06,
            contrast: 1.08,
            saturation: 1.04,
            warmth: 0.10,
            chromatic_aberration: 0.14,
            ssao_strength: 0.48,
            ssao_radius: 0.28,
          },
          objects: [
            {
              id: "flythrough_clutch",
              type: "disc3d",
              outer_radius: 2.1,
              inner_radius: 0.92,
              thickness: 0.16,
              slots: 6,
              segments: 64,
              transform: {
                position: [0.0, 0.0, 1.4],
                rotation_deg: [0, 0, interpolate([0, 95], [0, 220])],
              },
              material: {
                texture: ProceduralTex.radialMetal,
                color: "#383D46",
                metallic: 0.90,
                roughness: 0.25,
                emissive: "#E11D24",
                emissive_strength: 1.25,
                rim_color: "#FF6B4A",
                rim_strength: 1.2,
              },
            },
            {
              id: "aperture_sparks",
              type: "spark_emitter3d",
              count: 36,
              radius: 1.85,
              speed: 1.65,
              streak_length: 0.28,
              seed: 1964,
              transform: { position: [0.0, 0.0, 1.35], rotation_deg: [0, 0, 0] },
              material: {
                texture: ProceduralTex.sparkStreak,
                emissive: "#FF6A28",
                emissive_strength: 3.6,
              },
            },
            {
              id: "sant_agata_map",
              type: "plane3d",
              width: 4.8,
              height: 5.8,
              transform: { position: [0.0, 0.0, -5.2], rotation_deg: [-8, 0, 4] },
              material: {
                texture: "procedural://topo_map",
                color: "#F6EAD4",
                roughness: 0.78,
              },
            },
            {
              id: "gear_emblem",
              type: "gear3d",
              outer_radius: 0.95,
              inner_radius: 0.34,
              thickness: 0.18,
              teeth: 18,
              transform: {
                position: [0.0, -0.1, -4.4],
                rotation_deg: [12, 0, interpolate([0, 95], [0, -180])],
              },
              material: {
                texture: ProceduralTex.radialMetal,
                color: "#F5C458",
                metallic: 0.72,
                roughness: 0.28,
                emissive: "#8A5410",
                emissive_strength: 0.35,
                rim_color: "#FFF4CC",
                rim_strength: 1.1,
              },
            },
          ],
        }}
      >
        <FlexBox
          style={{
            width: 1080,
            height: 1920,
            padding: [190, 72, 230, 72],
            justifyContent: "space_between",
            alignItems: "center",
          }}
        >
          <Rect
            fill="#14110EE0"
            stroke="#F5B841"
            strokeWidth={2}
            borderRadius={6}
            style={{ padding: [12, 24] }}
            opacity={interpolate([38, 54], [0, 1])}
          >
            <Text
              text="[  MARANELLO  ↔  SANT'AGATA · 34 KM  ]"
              fontFamily="mono"
              fontWeight="bold"
              fontSize={24}
              letterSpacing={2}
              color="#FFF4DE"
            />
          </Rect>

          <Rect
            fill="#0D0C0EE0"
            stroke="#F5B84166"
            strokeWidth={1.5}
            borderRadius={12}
            style={{ padding: [20, 32], alignItems: "center", gap: 12 }}
            opacity={interpolate([34, 52], [0, 1])}
          >
            <Text
              text="LAMBORGHINI"
              fontFamily="sans"
              fontWeight="extrabold"
              fontSize={82}
              letterSpacing={4}
              color="#FFFFFF"
              transform={{ translateY: spring({ from: 26, to: 0, startFrame: 34, stiffness: 170, damping: 18 }) }}
            />
            <Text
              text="BUILT WITH VIDEO CORTEX · RUST VULKAN + MODAL FOLEY"
              fontFamily="mono"
              fontWeight="semibold"
              fontSize={19}
              letterSpacing={2}
              color="#F5C06B"
            />
          </Rect>
        </FlexBox>
      </SceneSlide>
    </Film>
  );
}
