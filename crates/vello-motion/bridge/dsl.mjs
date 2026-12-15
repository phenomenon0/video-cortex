/**
 * vello-motion v1.0 React/TSX-compatible declarative DSL, Scene/Film IR builder,
 * and Whisper-aligned timeline cue binding (`wordFrame` / `wordFrameAfter`).
 *
 * Familiar Remotion-style primitives:
 *   - Multi-scene composition: `Film`, `SceneSlide`, `Scene`, `Backdrop`
 *   - Layout & core vectors:   `FlexBox`, `Rect`, `Text`, `Path`, `ByteStrip`,
 *                              `HighlighterSpan`, `ProgressBar`
 *   - v1.0 visual primitives:  `RichText`, `Span`, `StampSlam`, `BitMatrix`,
 *                              `LogPlot`, `Diagram`, `Connector`
 *   - Animation helpers:       `interpolate`, `spring`, `keyframes`, `colorKeyframes`
 *   - Timeline helpers:        `wordFrame`, `wordFrameAfter`, `wordSec`,
 *                              `getSceneTiming`, `NEEDLE_ALIASES`
 */

export const Easing = Object.freeze({
  linear: "linear",
  easeInQuad: "ease_in_quad",
  easeOutQuad: "ease_out_quad",
  easeInOutQuad: "ease_in_out_quad",
  easeInCubic: "ease_in_cubic",
  easeOutCubic: "ease_out_cubic",
  easeInOutCubic: "ease_in_out_cubic",
  easeOutExpo: "ease_out_expo",
  easeOutBack: "ease_out_back",
  step: "step",
});

export const Transition = Object.freeze({
  cut: "cut",
  crossfade: "crossfade",
  fadeToBlack: "fade_to_black",
  wipeLeft: "wipe_left",
  whipPanLeft: "whip_pan_left",
  whipPanRight: "whip_pan_right",
  whipPanUp: "whip_pan_up",
  whipPanDown: "whip_pan_down",
  lumaFade: "luma_fade",
  lumaFadeBright: "luma_fade_bright",
  opticalCrossZoom: "optical_cross_zoom",
  dipToWhite: "dip_to_white",
  slidePushLeft: "slide_push_left",
  slidePushRight: "slide_push_right",
  filmBurn: "film_burn",
  anamorphicStreakWipe: "anamorphic_streak_wipe",
  apertureIris: "aperture_iris",
  filmSpliceJump: "film_splice_jump",
  tapeDrop: "tape_drop",
  glitchSplit: "glitch_split",
  directionalWarp: "directional_warp",
});

export const Look = Object.freeze({
  agxClean: "agx_clean",
  opendrtDoc: "opendrt_doc",
  kodak500T: "kodak_500t",
  kodak250D: "kodak_250d",
  barryLyndon: "barry_lyndon",
  noir35mm: "noir_35mm",
  archival16mm: "archival_16mm",
  faded70s: "faded_70s",
  bleachBypass: "bleach_bypass",
  ektachrome: "ektachrome",
  anamorphicTealAmber: "anamorphic_teal_amber",
  twoStripVintage: "two_strip_vintage",
  vhs98: "vhs_98",
  newsroomCrt: "newsroom_crt",
  chiaroscuroPortrait: "chiaroscuro_portrait",
  banknoteEngraving: "banknote_engraving",
});

export const FilmStock = Object.freeze({
  none: "none",
  kodak500T: "kodak_500t",
  kodak250D: "kodak_250d",
  eastman5254: "eastman_5254",
  bwPanNoir: "bw_pan_noir",
  bwOrtho: "bw_ortho",
  ektachrome100: "ektachrome_100",
  aerochromeIr: "aerochrome_ir",
  twoStrip: "two_strip",
  fadedArchival: "faded_archival",
  bleachBypass: "bleach_bypass",
  agfachrome: "agfachrome",
});

export const FilmGauge = Object.freeze({
  super8: "super8",
  mm16: "mm16",
  super35: "super35",
  mm65: "mm65",
});

export const ToneMapper = Object.freeze({
  aces: "aces",
  agx: "agx",
  openDrt: "open_drt",
  linear: "linear",
});

export const VideoFormat = Object.freeze({
  none: "none",
  vhs: "vhs",
  hi8: "hi8",
  miniDv: "mini_dv",
  betacam: "betacam",
  tube70s: "tube_70s",
});

export const EditorialStyle = Object.freeze({
  none: "none",
  chiaroscuro: "chiaroscuro",
  sfumato: "sfumato",
  codexInk: "codex_ink",
  banknoteEngraving: "banknote_engraving",
});

export const AspectMatte = Object.freeze({
  none: "none",
  widescreen185: "widescreen_185",
  scope239: "scope_239",
  academy137: "academy_137",
  square11: "square_11",
});

export const FilterSweep = Object.freeze({
  none: "none",
  lowPassOpen: "low_pass_open",
  lowPassClose: "low_pass_close",
  highPassOpen: "high_pass_open",
  highPassClose: "high_pass_close",
});

export const FadeCurve = Object.freeze({
  equalPower: "equal_power",
  sCurve: "s_curve",
  linear: "linear",
});

export const CaptionStyle = Object.freeze({
  editorialKaraoke: "editorial_karaoke",
  minimalSubtitle: "minimal_subtitle",
  cinemaLowerThird: "cinema_lower_third",
});

/**
 * Build a normalized CaptionConfig (`style`, `max_words_per_chunk`, `font_size`,
 * `bottom_margin_px`, `highlight_color`, `base_color`, `bg_pill`) for word-synced
 * documentary captions.
 */
export function captionConfig(spec = {}) {
  return {
    style: CaptionStyle.editorialKaraoke,
    max_words_per_chunk: 5,
    font_size: 44,
    bottom_margin_px: 120,
    highlight_color: "#FFE24A",
    base_color: "#F8FAFC",
    bg_pill: true,
    ...normalizeObject(spec),
  };
}

/** Composite blend mode for procedural GLSL / Shadertoy / WGSL scene shader layers. */
export const ShaderBlendMode = Object.freeze({
  replace: "replace",
  alpha: "alpha",
  add: "add",
  screen: "screen",
  multiply: "multiply",
});

/**
 * Build a normalized `ShaderLayerConfig` (`src`, `inline`, `time_offset`, `speed`,
 * `opacity`, `blend_mode`, `uniforms`, `mouse`, `channels`, `y_flip`).
 * Accepts either `shaderLayer("shader://mechanical/02_involute_gear_pair", spec)`
 * or `shaderLayer({ inline: "...", uniforms: { ... } })`.
 */
export function shaderLayer(srcOrSpec, spec = {}) {
  const raw =
    typeof srcOrSpec === "string"
      ? { src: srcOrSpec, ...spec }
      : { ...(srcOrSpec ?? {}) };
  const { uniforms, channels, children: _children, ...rest } = raw;
  const out = normalizeObject(rest);
  if (uniforms !== undefined && uniforms !== null && typeof uniforms === "object") {
    // Preserve exact GLSL uniform casing (e.g. uOpen, uLightMode, uCamMode)!
    const preserved = {};
    for (const [k, v] of Object.entries(uniforms)) {
      if (v === undefined) continue;
      preserved[k] = normalizeObject(v);
    }
    out.uniforms = preserved;
  }
  if (Array.isArray(channels)) {
    out.channels = [
      channels[0] ?? null,
      channels[1] ?? null,
      channels[2] ?? null,
      channels[3] ?? null,
    ];
  }
  return out;
}

/** Build a normalized CinemaGradeConfig object (accepts camelCase or snake_case keys). */
export function cinemaGrade(spec = {}) {
  return normalizeObject(spec);
}

/** Build a normalized AudioTransitionSpec object (J/L-cut, SVF sweep, reverse reverb, tape stop, auto-SFX). */
export function audioTransition(spec = {}) {
  return normalizeObject(spec);
}

/** Built-in deterministic procedural PBR textures & equirectangular HDRIs. */
export const ProceduralTex = Object.freeze({
  windowGrid: "procedural://window_grid",
  woodDesk: "procedural://wood_desk",
  woodDeskNormal: "procedural://wood_desk_normal",
  woodDeskMr: "procedural://wood_desk_mr",
  topoMap: "procedural://topo_map",
  blueprintGrid: "procedural://blueprint_grid",
  steelDoorLeft: "procedural://steel_door_left",
  steelDoorRight: "procedural://steel_door_right",
  brushedMetal: "procedural://brushed_metal",
  brushedMetalNormal: "procedural://brushed_metal_normal",
  brushedMetalMr: "procedural://brushed_metal_mr",
  radialMetal: "procedural://radial_metal",
  radialMetalNormal: "procedural://radial_metal_normal",
  radialMetalMr: "procedural://radial_metal_mr",
  asphalt: "procedural://asphalt",
  sparkStreak: "procedural://spark_streak",
  hdriWorkshop: "procedural://hdri_workshop",
  hdriDaylight: "procedural://hdri_daylight",
  hdriNoir: "procedural://hdri_noir",
});

/** Build a normalized CinemaConfig (camera, lights, objects, postFx/ssaoStrength, envHdri, envIntensity). */
export function cinemaConfig(spec = {}) {
  return normalizeObject(spec);
}

/** Build a normalized CinemaObject (`gltf_mesh`, `disc3d`, `gear3d`, `plane3d`, `box3d`, `spark_emitter3d`, etc.). */
export function cinemaObject(type, spec = {}) {
  return normalizeObject({ type, ...spec });
}

/**
 * Shorthand for a binary glTF 2.0 `.glb` 3D PBR prop with optional auto-fit,
 * floor grounding, and node keyframe animation (`animClip`, `animSpeed`, `animLoop`).
 */
export function gltfMesh(src, spec = {}) {
  const {
    animClip,
    anim_clip,
    animSpeed,
    anim_speed,
    animLoop,
    anim_loop,
    ...rest
  } = spec;
  const payload = { src, ...rest };
  const clip = animClip ?? anim_clip;
  if (clip !== undefined && clip !== null) {
    payload.anim_clip = clip;
  }
  const speed = animSpeed ?? anim_speed;
  if (speed !== undefined) {
    payload.anim_speed = speed;
  }
  const loop = animLoop ?? anim_loop;
  if (loop !== undefined) {
    payload.anim_loop = Boolean(loop);
  }
  return cinemaObject("gltf_mesh", payload);
}

/**
 * Build a 2D Video-Clip / B-Roll `image` node (`NodeKind::Image`) with
 * `video_start_sec`, `video_speed`, and `video_loop` playback properties.
 * Accepts either `videoClip(src, spec)` or `videoClip({ src, ... })`.
 */
export function videoClip(srcOrSpec, spec = {}) {
  const raw =
    typeof srcOrSpec === "string"
      ? { src: srcOrSpec, ...spec }
      : { ...(srcOrSpec ?? {}) };
  const {
    startSec,
    start_sec,
    videoStartSec,
    video_start_sec,
    speed,
    videoSpeed,
    video_speed,
    loop,
    videoLoop,
    video_loop,
    children: _children,
    ...rest
  } = raw;
  const props = { ...rest };
  const vStart = videoStartSec ?? video_start_sec ?? startSec ?? start_sec;
  if (vStart !== undefined) {
    props.video_start_sec = vStart;
  }
  const vSpeed = videoSpeed ?? video_speed ?? speed;
  if (vSpeed !== undefined) {
    props.video_speed = vSpeed;
  }
  const vLoop = videoLoop ?? video_loop ?? loop;
  if (vLoop !== undefined) {
    props.video_loop = Boolean(vLoop);
  }
  return h(Image, props);
}

/** Functional JSX component wrapper for `<VideoClip src="..." startSec={0} speed={1} loop />`. */
export function VideoClip(props) {
  return videoClip(props);
}

export const PortSide = Object.freeze({
  top: "top",
  bottom: "bottom",
  left: "left",
  right: "right",
  center: "center",
});

export const ConnectorRouting = Object.freeze({
  straight: "straight",
  orthogonal: "orthogonal",
  curvedBezier: "curved_bezier",
  parabolicArc: "parabolic_arc",
});

export const LayoutDirection = Object.freeze({
  leftToRight: "left_to_right",
  topToBottom: "top_to_bottom",
});

// ---------------------------------------------------------------------------
// Animation Track Builders
// ---------------------------------------------------------------------------

export function interpolate(input, output, options = {}) {
  return {
    input,
    output,
    easing: options.easing ?? Easing.linear,
    clamp: options.clamp ?? true,
  };
}

export function spring({
  from = 0,
  to = 1,
  startFrame = 0,
  stiffness = 170,
  damping = 20,
  mass = 1,
  initialVelocity = 0,
}) {
  return {
    spring: {
      from,
      to,
      start_frame: startFrame,
      stiffness,
      damping,
      mass,
      initial_velocity: initialVelocity,
    },
  };
}

export function keyframes(list) {
  return {
    keyframes: list.map((kf) => ({
      frame: kf.frame,
      value: kf.value,
      easing: kf.easing ?? Easing.linear,
    })),
  };
}

export function colorKeyframes(list) {
  return {
    keyframes: list.map((kf) => ({
      frame: kf.frame,
      color: kf.color,
      easing: kf.easing ?? Easing.linear,
    })),
  };
}

// ---------------------------------------------------------------------------
// Whisper Timeline Cue Binding (`wordFrame` / `wordFrameAfter`)
// Matches `src/timeline.rs::NEEDLE_ALIASES` & cue lookup semantics verbatim.
// ---------------------------------------------------------------------------

export const NEEDLE_ALIASES = Object.freeze([
  ["thousand", ["000", "120"]],
  ["hundred", ["120", "100"]],
  ["drop", ["vanish", "dropped"]],
  ["three", ["3", "371"]],
  ["seven", ["7", "371"]],
  ["one", ["1", "371"]],
  ["two", ["2"]],
  ["four", ["4"]],
  ["five", ["5"]],
  ["eight", ["8"]],
  ["ten", ["10"]],
  ["twelve", ["12"]],
  ["fourteen", ["14"]],
  ["seventeen", ["17"]],
  ["twenty-two", ["22"]],
  ["twenty-three", ["23"]],
  ["twenty", ["20", "120"]],
  ["forty-five", ["45"]],
  ["forty", ["45", "40"]],
  ["fifty", ["50", "504e470", "89504e470d0a1a0a"]],
  ["sixty-nine", ["69"]],
  ["sixty", ["69", "60"]],
  ["eighty-nine", ["89", "0x89", "89504e470d0a1a0a"]],
  ["ninety-nine", ["99"]],
  ["zero-x-eight-nine", ["0x89", "89"]],
  ["four-e", ["504e470", "89504e470d0a1a0a"]],
  ["four-seven", ["504e470", "89504e470d0a1a0a"]],
  ["zero-d", ["0d0a", "89504e470d0a1a0a"]],
  ["zero-a", ["0a", "0d0a", "89504e470d0a1a0a"]],
  ["one-a", ["1a", "89504e470d0a1a0a"]],
  ["json", ["jason", "jayson"]],
  ["fixed-width", ["fixed"]],
  ["self-describing", ["describing", "self"]],
  ["protobuf", ["protocol"]],
  ["numbered", ["compact", "opposite"]],
  ["summing", ["sum"]],
  ["trusted", ["invariance", "skip"]],
  ["failure", ["fail", "broken"]],
  ["growth", ["grow"]],
  ["grep", ["grape", "paged"]],
  ["point", ["10", "zero"]],
  ["pngs", ["png"]],
  ["trap", ["decoration", "0x89"]],
  ["windows-to-unix", ["windows", "unix"]],
  ["newline", ["line"]],
  ["zero-c", ["0c", "12"]],
  ["one-zero", ["10", "two"]],
  ["one-eight", ["18", "three"]],
]);

let _activeTimeline = null;

export function setActiveTimeline(timeline) {
  _activeTimeline = timeline ?? null;
}

export function getActiveTimeline() {
  return _activeTimeline;
}

export function getSceneTiming(timelineOrId, maybeId) {
  const timeline = typeof timelineOrId === "string" ? _activeTimeline : timelineOrId;
  const sceneId = typeof timelineOrId === "string" ? timelineOrId : maybeId;
  if (!timeline || !Array.isArray(timeline.scenes) || !sceneId) {
    return null;
  }
  return timeline.scenes.find((s) => s.id === sceneId) ?? null;
}

export function cleanWordToken(word) {
  return String(word ?? "")
    .toLowerCase()
    .replace(/[^a-z0-9-]/g, "");
}

export function needleAliasesFor(needle) {
  const nd = String(needle ?? "").toLowerCase();
  if (!nd) return [];
  const out = [];
  for (const [key, alts] of NEEDLE_ALIASES) {
    if (key === nd) {
      for (const alt of alts) {
        if (!out.includes(alt)) out.push(alt);
      }
    }
    if (alts.includes(nd) && !out.includes(key)) {
      out.push(key);
    }
  }
  return out;
}

function matchesNeedles(cleanWord, needles) {
  const list = Array.isArray(needles) ? needles : [needles];
  for (const rawNd of list) {
    const nd = String(rawNd ?? "").toLowerCase();
    if (!nd) continue;
    if (cleanWord.includes(nd)) return true;
    for (const [key, alts] of NEEDLE_ALIASES) {
      if (key === nd && alts.some((alt) => cleanWord.includes(alt))) {
        return true;
      }
      if (alts.includes(nd) && cleanWord.includes(key)) {
        return true;
      }
    }
  }
  return false;
}

function sceneDurationFrames(sceneTiming, fallbackDuration = 0) {
  if (!sceneTiming) return fallbackDuration;
  const raw =
    sceneTiming.durationInFrames ??
    sceneTiming.duration_in_frames ??
    fallbackDuration;
  return Number.isFinite(raw) ? raw : fallbackDuration;
}

/**
 * Find the local frame offset inside `sceneTiming` for the first matching Whisper
 * word cue (expanding bidirectional `NEEDLE_ALIASES`), or `round(duration * fallbackFrac)`.
 */
export function wordFrame(sceneTiming, needles, fallbackFrac = 0, fallbackDuration = 0) {
  const words = sceneTiming?.words;
  if (Array.isArray(words)) {
    for (const wc of words) {
      const clean = cleanWordToken(wc.w);
      if (matchesNeedles(clean, needles)) {
        return Math.max(0, Math.round(wc.f));
      }
    }
  }
  const dur = sceneDurationFrames(sceneTiming, fallbackDuration);
  return Math.max(0, Math.round(dur * fallbackFrac));
}

/**
 * Find the first matching spoken word cue at or after `minFrame`, chaining beats
 * monotonically across variable-length voice narration.
 */
export function wordFrameAfter(
  sceneTiming,
  needles,
  minFrame = 0,
  fallbackFrac = 0,
  fallbackDuration = 0
) {
  const floor = Math.max(0, Math.round(minFrame));
  const words = sceneTiming?.words;
  if (Array.isArray(words)) {
    for (const wc of words) {
      if (wc.f < floor) continue;
      const clean = cleanWordToken(wc.w);
      if (matchesNeedles(clean, needles)) {
        return Math.max(floor, Math.round(wc.f));
      }
    }
  }
  const dur = sceneDurationFrames(sceneTiming, fallbackDuration);
  const fallback = Math.max(0, Math.round(dur * fallbackFrac));
  return Math.max(floor, fallback);
}

/**
 * Find the global timestamp (seconds) for the first matching spoken word cue.
 */
export function wordSec(sceneTiming, needles, fallbackFrac = 0) {
  if (!sceneTiming) return 0;
  const startSec = sceneTiming.startSec ?? sceneTiming.start_sec ?? 0;
  const words = sceneTiming.words;
  if (Array.isArray(words)) {
    for (const wc of words) {
      const clean = cleanWordToken(wc.w);
      if (matchesNeedles(clean, needles)) {
        return startSec + (wc.t ?? 0);
      }
    }
  }
  const spStart = sceneTiming.speechStartSec ?? sceneTiming.speech_start_sec ?? startSec;
  const spEnd = sceneTiming.speechEndSec ?? sceneTiming.speech_end_sec ?? spStart;
  const span = Math.max(0, spEnd - spStart);
  if (span > 0) {
    return spStart + fallbackFrac * span;
  }
  const durSec = sceneTiming.durationSec ?? sceneTiming.duration_sec ?? 0;
  return startSec + fallbackFrac * Math.max(0, durSec);
}

// ---------------------------------------------------------------------------
// Property Normalization Helpers
// ---------------------------------------------------------------------------

const STYLE_KEY_MAP = {
  position: "position",
  left: "left",
  top: "top",
  right: "right",
  bottom: "bottom",
  width: "width",
  height: "height",
  minWidth: "min_width",
  minHeight: "min_height",
  maxWidth: "max_width",
  maxHeight: "max_height",
  flexDirection: "flex_direction",
  flexWrap: "flex_wrap",
  justifyContent: "justify_content",
  alignItems: "align_items",
  alignSelf: "align_self",
  flexGrow: "flex_grow",
  flexShrink: "flex_shrink",
  flexBasis: "flex_basis",
  gap: "gap",
  rowGap: "row_gap",
  columnGap: "column_gap",
  padding: "padding",
  margin: "margin",
};

const TRANSFORM_KEY_MAP = {
  translateX: "translate_x",
  translateY: "translate_y",
  scale: "scale",
  scaleX: "scale_x",
  scaleY: "scale_y",
  rotationDeg: "rotation_deg",
  anchor: "anchor",
};

function toSnake(key) {
  return key.replace(/[A-Z]/g, (m) => `_${m.toLowerCase()}`);
}

function normalizeObject(obj) {
  if (obj === null || obj === undefined || typeof obj !== "object") {
    return obj;
  }
  if (Array.isArray(obj)) {
    return obj.map(normalizeObject);
  }
  const out = {};
  for (const [k, v] of Object.entries(obj)) {
    if (v === undefined) continue;
    out[toSnake(k)] = normalizeObject(v);
  }
  return out;
}

function normalizeStyle(style) {
  if (!style) return undefined;
  const out = {};
  for (const [k, v] of Object.entries(style)) {
    if (v === undefined) continue;
    const mapped = STYLE_KEY_MAP[k] ?? toSnake(k);
    out[mapped] = v;
  }
  return out;
}

function normalizeTransform(transform) {
  if (!transform) return undefined;
  const out = {};
  for (const [k, v] of Object.entries(transform)) {
    if (v === undefined) continue;
    const mapped = TRANSFORM_KEY_MAP[k] ?? toSnake(k);
    out[mapped] = v;
  }
  return out;
}

function normalizeConnectorFields(raw) {
  const out = normalizeObject(raw);
  if (out.from_id === undefined && out.from !== undefined) {
    out.from_id = out.from;
    delete out.from;
  }
  if (out.to_id === undefined && out.to !== undefined) {
    out.to_id = out.to;
    delete out.to;
  }
  if (out.stroke_color === undefined && out.stroke !== undefined) {
    out.stroke_color = out.stroke;
    delete out.stroke;
  }
  return out;
}

function flattenChildren(children) {
  const flat = [];
  for (const c of children) {
    if (c === null || c === undefined || c === false || c === true) continue;
    if (Array.isArray(c)) {
      flat.push(...flattenChildren(c));
    } else if (c && c.__fragment) {
      flat.push(...flattenChildren(c.children));
    } else {
      flat.push(c);
    }
  }
  return flat;
}

// ---------------------------------------------------------------------------
// Component Tag Symbols
// ---------------------------------------------------------------------------

export const Fragment = Symbol.for("vello-motion.Fragment");
export const Film = Symbol.for("vello-motion.Film");
export const SceneSlide = Symbol.for("vello-motion.SceneSlide");
export const Scene = Symbol.for("vello-motion.Scene");
export const Backdrop = Symbol.for("vello-motion.Backdrop");
export const ShaderLayer = Symbol.for("vello-motion.ShaderLayer");
export const FlexBox = Symbol.for("vello-motion.FlexBox");
export const Rect = Symbol.for("vello-motion.Rect");
export const Text = Symbol.for("vello-motion.Text");
export const Path = Symbol.for("vello-motion.Path");
export const ByteStrip = Symbol.for("vello-motion.ByteStrip");
export const HighlighterSpan = Symbol.for("vello-motion.HighlighterSpan");
export const ProgressBar = Symbol.for("vello-motion.ProgressBar");

// v1.0 Primitives
export const RichText = Symbol.for("vello-motion.RichText");
export const Span = Symbol.for("vello-motion.Span");
export const StampSlam = Symbol.for("vello-motion.StampSlam");
export const BitMatrix = Symbol.for("vello-motion.BitMatrix");
export const LogPlot = Symbol.for("vello-motion.LogPlot");
export const Diagram = Symbol.for("vello-motion.Diagram");
export const Connector = Symbol.for("vello-motion.Connector");
export const Image = Symbol.for("vello-motion.Image");

const NODE_TYPE_NAMES = new Map([
  [FlexBox, "flex_box"],
  [Rect, "rect"],
  [Text, "text"],
  [Path, "path"],
  [ByteStrip, "byte_strip"],
  [HighlighterSpan, "highlighter_span"],
  [ProgressBar, "progress_bar"],
  [RichText, "rich_text"],
  [StampSlam, "stamp_slam"],
  [BitMatrix, "bit_matrix"],
  [LogPlot, "log_plot"],
  [Diagram, "diagram"],
  [Connector, "connector"],
  [Image, "image"],
]);

function buildSceneIr(props, children, defaults = {}) {
  const backdrops = [];
  const nodes = [];
  let childShader = undefined;
  for (const child of children) {
    if (child && child.__backdrop) {
      backdrops.push(child.spec);
    } else if (child && child.__shader_layer) {
      childShader = child.spec;
    } else if (child) {
      nodes.push(child);
    }
  }
  const scene = {
    version: props.version ?? defaults.version ?? 1,
    canvas: {
      width: props.width ?? defaults.width ?? 1920,
      height: props.height ?? defaults.height ?? 1080,
      fps: props.fps ?? defaults.fps ?? 30,
      duration_frames:
        props.durationFrames ??
        props.duration_frames ??
        defaults.durationFrames ??
        150,
      bg_color: props.bgColor ?? props.bg_color ?? defaults.bgColor ?? "#0B101B",
    },
    fonts: { ...(defaults.fonts ?? {}), ...(props.fonts ?? {}) },
    backdrops: [...(props.backdrops ?? []), ...backdrops],
    nodes,
  };
  if (props.meta !== undefined) {
    scene.meta = normalizeObject(props.meta);
  }
  if (props.cinema !== undefined) {
    scene.cinema = normalizeObject(props.cinema);
  }
  if (props.shader !== undefined) {
    scene.shader = shaderLayer(props.shader);
  } else if (childShader !== undefined) {
    scene.shader = childShader;
  }
  if (props.grade !== undefined) {
    scene.grade = normalizeObject(props.grade);
  }
  return scene;
}

/**
 * React-compatible JSX element factory `h(type, props, ...children)`.
 */
export function h(type, rawProps, ...rawChildren) {
  const props = rawProps ?? {};
  const children = flattenChildren(rawChildren);

  if (type === Fragment) {
    return { __fragment: true, children };
  }

  if (typeof type === "function") {
    return type({ ...props, children });
  }

  // Multi-scene Film IR (`src/timeline.rs::FilmIr`)
  if (type === Film) {
    const width = props.width ?? 1920;
    const height = props.height ?? 1080;
    const fps = props.fps ?? 30;
    const filmFonts = props.fonts ?? {};
    const scenes = [];

    for (let idx = 0; idx < children.length; idx++) {
      const child = children[idx];
      if (!child) continue;
      if (child.__scene_slide) {
        const slideScene = child.explicitScene
          ? {
              ...child.explicitScene,
              fonts: { ...filmFonts, ...(child.explicitScene.fonts ?? {}) },
            }
          : buildSceneIr(child.props, child.children, {
              width,
              height,
              fps,
              fonts: filmFonts,
            });
        const slideEntry = {
          id: child.id ?? `scene_${idx + 1}`,
          overlap_prev_frames: child.overlapPrevFrames,
          transition: child.transition,
          scene: slideScene,
        };
        if (child.audioTransition !== undefined) {
          slideEntry.audio_transition = normalizeObject(child.audioTransition);
        }
        scenes.push(slideEntry);
      } else if (child.canvas && Array.isArray(child.nodes)) {
        // Direct <Scene> child inside <Film>
        scenes.push({
          id: child.id ?? `scene_${idx + 1}`,
          overlap_prev_frames: 0,
          transition: Transition.cut,
          scene: {
            ...child,
            fonts: { ...filmFonts, ...(child.fonts ?? {}) },
          },
        });
      }
    }

    const film = {
      version: props.version ?? 1,
      width,
      height,
      fps,
      scenes,
    };
    const audioPath = props.audioPath ?? props.audio_path;
    if (audioPath !== undefined) {
      film.audio_path = audioPath;
    }
    const audioMap = props.audioMap ?? props.audio_map;
    if (audioMap !== undefined) {
      film.audio_map = normalizeObject(audioMap);
    }
    if (props.grade !== undefined) {
      film.grade = normalizeObject(props.grade);
    }
    return film;
  }

  // Single slide entry inside <Film> (`src/timeline.rs::FilmSceneEntry`)
  if (type === SceneSlide) {
    const overlapPrevFrames =
      props.overlapPrevFrames ??
      props.overlap_prev_frames ??
      props.overlap ??
      0;
    const transition = props.transition ?? Transition.cut;
    const audioTransitionProp = props.audioTransition ?? props.audio_transition;
    const explicitScene =
      children.length === 1 && children[0]?.canvas && Array.isArray(children[0]?.nodes)
        ? children[0]
        : null;
    return {
      __scene_slide: true,
      id: props.id,
      overlapPrevFrames,
      transition,
      audioTransition: audioTransitionProp,
      props,
      children,
      explicitScene,
    };
  }

  if (type === Scene) {
    return buildSceneIr(props, children);
  }

  if (type === Backdrop) {
    const spec = normalizeObject(props);
    return { __backdrop: true, spec };
  }

  if (type === ShaderLayer) {
    const spec = shaderLayer(props);
    return { __shader_layer: true, spec };
  }

  // Inline rich text span child (`src/viz.rs::RichSpan`)
  if (type === Span) {
    const spec = normalizeObject(props);
    if (spec.text === undefined && children.length > 0) {
      spec.text = children.map((c) => String(c)).join("");
    }
    if (spec.text === undefined) {
      spec.text = "";
    }
    return { __rich_span: true, spec };
  }

  const nodeType = NODE_TYPE_NAMES.get(type);
  if (!nodeType) {
    throw new Error(`Unknown vello-motion element type: ${String(type)}`);
  }

  const node = { type: nodeType };
  const {
    id,
    style,
    transform,
    opacity,
    visibleRange,
    visible_range,
    clipOverflow,
    clip_overflow,
    ...rest
  } = props;

  if (id !== undefined) node.id = id;
  if (style !== undefined) node.style = normalizeStyle(style);
  if (transform !== undefined) node.transform = normalizeTransform(transform);
  if (opacity !== undefined) node.opacity = opacity;
  if (visibleRange !== undefined) node.visible_range = visibleRange;
  else if (visible_range !== undefined) node.visible_range = visible_range;
  if (clipOverflow !== undefined) node.clip_overflow = clipOverflow;
  else if (clip_overflow !== undefined) node.clip_overflow = clip_overflow;

  if (nodeType === "connector") {
    Object.assign(node, normalizeConnectorFields(rest));
  } else {
    for (const [k, v] of Object.entries(rest)) {
      if (v === undefined) continue;
      node[toSnake(k)] = normalizeObject(v);
    }
  }

  if (nodeType === "text" || nodeType === "highlighter_span" || nodeType === "stamp_slam") {
    if (node.text === undefined && children.length > 0) {
      node.text = children.map((c) => String(c)).join("");
    }
  } else if (nodeType === "rich_text") {
    const spans = Array.isArray(node.spans) ? [...node.spans] : [];
    for (const child of children) {
      if (child && child.__rich_span) {
        spans.push(child.spec);
      } else {
        const text = String(child);
        const prev = spans[spans.length - 1];
        // Coalesce adjacent unstyled plain text fragments cleanly
        if (prev && Object.keys(prev).length === 1 && prev.text !== undefined) {
          prev.text += text;
        } else {
          spans.push({ text });
        }
      }
    }
    node.spans = spans;
  } else if (nodeType === "diagram") {
    const edges = Array.isArray(node.edges)
      ? node.edges.map((e) => normalizeConnectorFields(e))
      : [];
    const childNodes = [];
    for (const child of children) {
      if (child && child.type === "connector") {
        const { type: _t, ...edgeSpec } = child;
        edges.push(edgeSpec);
      } else if (child) {
        childNodes.push(child);
      }
    }
    node.edges = edges;
    if (!Array.isArray(node.nodes)) {
      node.nodes = childNodes
        .filter((c) => c && c.id !== undefined)
        .map((c) => ({
          id: c.id,
          width: typeof c.style?.width === "number" ? c.style.width : 180,
          height: typeof c.style?.height === "number" ? c.style.height : 72,
        }));
    }
    if (childNodes.length > 0) {
      node.children = childNodes;
    }
  } else if (nodeType === "flex_box" || nodeType === "rect") {
    if (children.length > 0) {
      node.children = children;
    }
  }

  return node;
}

export function defineScene(builderFn) {
  return builderFn;
}

export function defineFilm(builderFn) {
  return builderFn;
}
