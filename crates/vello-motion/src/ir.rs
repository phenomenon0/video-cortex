use serde::{Deserialize, Serialize};
use std::collections::HashMap;

fn default_version() -> u32 {
    1
}

fn default_bg_color() -> ColorTrack {
    ColorTrack::Static("#0B101B".to_string())
}

fn default_one() -> AnimValue {
    AnimValue::Constant(1.0)
}

fn default_zero() -> AnimValue {
    AnimValue::Constant(0.0)
}

fn default_anchor() -> [f64; 2] {
    [0.5, 0.5]
}

fn default_true() -> bool {
    true
}

fn default_font_family() -> String {
    "sans".to_string()
}

fn default_mono_family() -> String {
    "mono".to_string()
}

fn default_font_size() -> f64 {
    24.0
}

fn default_stroke_width() -> f64 {
    2.0
}

fn default_arrow_size() -> f64 {
    12.0
}

fn default_highlight_color() -> ColorTrack {
    ColorTrack::Static("#FFE24A".to_string())
}

fn default_cell_height() -> f64 {
    58.0
}

fn default_cell_width() -> f64 {
    58.0
}

fn default_cell_gap() -> f64 {
    8.0
}

fn default_group_gap() -> f64 {
    22.0
}

fn default_sublabel_size() -> f64 {
    12.0
}

fn default_width_units() -> f64 {
    1.0
}

fn default_pad_x() -> f64 {
    10.0
}

fn default_pad_y() -> f64 {
    4.0
}

fn default_skew_deg() -> f64 {
    -6.0
}

fn default_divider_width() -> f64 {
    2.0
}

fn default_major_every() -> u32 {
    4
}

fn default_subdivisions() -> u32 {
    2
}

/// Verified archival media attribution carried in scene metadata & Cowrie provenance.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct ArchiveCredit {
    #[serde(default)]
    pub title: String,
    #[serde(default)]
    pub asset: String,
    #[serde(default)]
    pub source_url: String,
    #[serde(default)]
    pub license: String,
    #[serde(default)]
    pub creator: String,
}

/// Director & storyboard metadata attached to a `SceneIr` for early preview & direction.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct SceneMeta {
    #[serde(default)]
    pub title: String,
    #[serde(default)]
    pub beat: String,
    #[serde(default)]
    pub narration: String,
    #[serde(default)]
    pub speaker: Option<String>,
    #[serde(default)]
    pub camera_notes: String,
    #[serde(default)]
    pub director_notes: String,
    #[serde(default)]
    pub status: String,
    #[serde(default)]
    pub preview_frames: Vec<u32>,
    #[serde(default)]
    pub sources: Vec<ArchiveCredit>,
}

/// Top-level declarative JSON Scene IR consumed by `vello-motion`.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SceneIr {
    #[serde(default = "default_version")]
    pub version: u32,
    pub canvas: CanvasConfig,
    /// Optional explicit font aliases mapping family/weight keys to `.ttf`/`.otf` paths.
    #[serde(default)]
    pub fonts: HashMap<String, String>,
    /// Optional storyboard & archival director metadata.
    #[serde(default)]
    pub meta: Option<SceneMeta>,
    /// Optional 2.5D/3D PBR cinema rig + optical post-FX pass rendered behind 2D Vello nodes.
    #[serde(default)]
    pub cinema: Option<crate::cinema3d::CinemaConfig>,
    /// Optional procedural GLSL / Shadertoy / WGSL shader layer rendered into the HDR pipeline.
    #[serde(default)]
    pub shader: Option<crate::shader_fx::ShaderLayerConfig>,
    /// Optional Cinema Grade / Vizvim Film Stock / AgX / `.cube` LUT applied to 2D or 3D scenes.
    #[serde(default)]
    pub grade: Option<crate::grade::CinemaGradeConfig>,
    /// Procedural vector backdrops rendered bottom-to-top behind the layout tree.
    #[serde(default)]
    pub backdrops: Vec<Backdrop>,
    /// Root scene nodes laid out on the canvas via Taffy Flexbox.
    #[serde(default)]
    pub nodes: Vec<Node>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CanvasConfig {
    pub width: u32,
    pub height: u32,
    pub fps: u32,
    pub duration_frames: u32,
    #[serde(default = "default_bg_color")]
    pub bg_color: ColorTrack,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum Easing {
    #[default]
    Linear,
    EaseInQuad,
    EaseOutQuad,
    EaseInOutQuad,
    EaseInCubic,
    EaseOutCubic,
    EaseInOutCubic,
    EaseOutExpo,
    EaseOutBack,
    Step,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Keyframe {
    pub frame: f64,
    pub value: f64,
    #[serde(default)]
    pub easing: Easing,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SpringConfig {
    pub from: f64,
    pub to: f64,
    #[serde(default)]
    pub start_frame: f64,
    #[serde(default = "default_stiffness")]
    pub stiffness: f64,
    #[serde(default = "default_damping")]
    pub damping: f64,
    #[serde(default = "default_mass")]
    pub mass: f64,
    #[serde(default)]
    pub initial_velocity: f64,
}

fn default_stiffness() -> f64 {
    170.0
}

fn default_damping() -> f64 {
    20.0
}

fn default_mass() -> f64 {
    1.0
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct InterpolateConfig {
    pub input: Vec<f64>,
    pub output: Vec<f64>,
    #[serde(default)]
    pub easing: Easing,
    #[serde(default = "default_true")]
    pub clamp: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(untagged)]
pub enum AnimValue {
    Constant(f64),
    Keyframes { keyframes: Vec<Keyframe> },
    Spring { spring: SpringConfig },
    Interpolate(InterpolateConfig),
}

impl Default for AnimValue {
    fn default() -> Self {
        Self::Constant(0.0)
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ColorKeyframe {
    pub frame: f64,
    pub color: String,
    #[serde(default)]
    pub easing: Easing,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(untagged)]
pub enum ColorTrack {
    Static(String),
    Keyframes { keyframes: Vec<ColorKeyframe> },
}

impl Default for ColorTrack {
    fn default() -> Self {
        Self::Static("#FFFFFF".to_string())
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct GradientStop {
    pub offset: f32,
    pub color: ColorTrack,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LinearGradientSpec {
    /// Start point normalized to bounding box `[0..1, 0..1]`.
    pub start: [f64; 2],
    /// End point normalized to bounding box `[0..1, 0..1]`.
    pub end: [f64; 2],
    pub stops: Vec<GradientStop>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AnimatedClipRect {
    #[serde(default = "default_zero")]
    pub x: AnimValue,
    #[serde(default = "default_zero")]
    pub y: AnimValue,
    #[serde(default = "default_one")]
    pub width: AnimValue,
    #[serde(default = "default_one")]
    pub height: AnimValue,
    /// When true (default), coordinates are normalized `[0..1]` to canvas size; otherwise pixels.
    #[serde(default = "default_true")]
    pub normalized: bool,
}

/// Procedural backdrops matching editorial paper, dark vector stage, blueprint, and math worlds.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum Backdrop {
    Solid {
        color: ColorTrack,
        #[serde(default = "default_one")]
        opacity: AnimValue,
        #[serde(default)]
        clip_rect: Option<AnimatedClipRect>,
    },
    LinearGradient {
        start: [f64; 2],
        end: [f64; 2],
        stops: Vec<GradientStop>,
        #[serde(default = "default_one")]
        opacity: AnimValue,
        #[serde(default)]
        clip_rect: Option<AnimatedClipRect>,
    },
    RadialGradient {
        center: [f64; 2],
        radius: f64,
        stops: Vec<GradientStop>,
        #[serde(default = "default_one")]
        opacity: AnimValue,
        #[serde(default)]
        clip_rect: Option<AnimatedClipRect>,
    },
    DotGrid {
        spacing: f64,
        radius: f64,
        color: ColorTrack,
        #[serde(default = "default_one")]
        opacity: AnimValue,
        #[serde(default)]
        clip_rect: Option<AnimatedClipRect>,
    },
    BlueprintGrid {
        minor_spacing: f64,
        #[serde(default = "default_major_every")]
        major_every: u32,
        minor_color: ColorTrack,
        major_color: ColorTrack,
        #[serde(default = "default_one")]
        opacity: AnimValue,
        #[serde(default)]
        clip_rect: Option<AnimatedClipRect>,
    },
    MathGrid {
        spacing: f64,
        #[serde(default = "default_subdivisions")]
        subdivisions: u32,
        grid_color: ColorTrack,
        #[serde(default)]
        sub_grid_color: Option<ColorTrack>,
        #[serde(default)]
        axis_color: Option<ColorTrack>,
        #[serde(default)]
        show_axes: bool,
        #[serde(default)]
        origin: Option<[f64; 2]>,
        #[serde(default = "default_one")]
        opacity: AnimValue,
        #[serde(default)]
        clip_rect: Option<AnimatedClipRect>,
    },
    SplitStage {
        /// Horizontal split position in normalized `[0..1]` canvas coordinates.
        split_x: AnimValue,
        left_color: ColorTrack,
        right_color: ColorTrack,
        #[serde(default)]
        divider_color: Option<ColorTrack>,
        #[serde(default = "default_divider_width")]
        divider_width: f64,
    },
}

/// Dimension value supporting px numbers, percentage strings (`"50%"`), or `"auto"`.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(untagged)]
pub enum Dim {
    Px(f32),
    Expr(String),
}

/// Spacing shorthand: uniform number, `[vertical, horizontal]`, or `[top, right, bottom, left]`.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(untagged)]
pub enum Edges {
    All(f32),
    Axis([f32; 2]),
    Trbl([f32; 4]),
}

impl Edges {
    pub fn to_trbl(&self) -> [f32; 4] {
        match *self {
            Edges::All(v) => [v, v, v, v],
            Edges::Axis([v, h]) => [v, h, v, h],
            Edges::Trbl(trbl) => trbl,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum PositionKind {
    #[default]
    Relative,
    Absolute,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum FlexDir {
    #[default]
    Column,
    Row,
    ColumnReverse,
    RowReverse,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum FlexWrapKind {
    #[default]
    NoWrap,
    Wrap,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AlignKind {
    Start,
    Center,
    End,
    Stretch,
    Baseline,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum JustifyKind {
    Start,
    Center,
    End,
    SpaceBetween,
    SpaceAround,
    SpaceEvenly,
}

/// CSS Flexbox layout style mapped directly to `taffy::Style`.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct LayoutStyle {
    #[serde(default)]
    pub position: PositionKind,
    #[serde(default)]
    pub left: Option<Dim>,
    #[serde(default)]
    pub top: Option<Dim>,
    #[serde(default)]
    pub right: Option<Dim>,
    #[serde(default)]
    pub bottom: Option<Dim>,
    #[serde(default)]
    pub width: Option<Dim>,
    #[serde(default)]
    pub height: Option<Dim>,
    #[serde(default)]
    pub min_width: Option<Dim>,
    #[serde(default)]
    pub min_height: Option<Dim>,
    #[serde(default)]
    pub max_width: Option<Dim>,
    #[serde(default)]
    pub max_height: Option<Dim>,
    #[serde(default)]
    pub flex_direction: FlexDir,
    #[serde(default)]
    pub flex_wrap: FlexWrapKind,
    #[serde(default)]
    pub justify_content: Option<JustifyKind>,
    #[serde(default)]
    pub align_items: Option<AlignKind>,
    #[serde(default)]
    pub align_self: Option<AlignKind>,
    #[serde(default)]
    pub flex_grow: Option<f32>,
    #[serde(default)]
    pub flex_shrink: Option<f32>,
    #[serde(default)]
    pub flex_basis: Option<Dim>,
    #[serde(default)]
    pub gap: Option<f32>,
    #[serde(default)]
    pub row_gap: Option<f32>,
    #[serde(default)]
    pub column_gap: Option<f32>,
    #[serde(default)]
    pub padding: Option<Edges>,
    #[serde(default)]
    pub margin: Option<Edges>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TransformSpec {
    #[serde(default = "default_zero")]
    pub translate_x: AnimValue,
    #[serde(default = "default_zero")]
    pub translate_y: AnimValue,
    #[serde(default = "default_one")]
    pub scale: AnimValue,
    #[serde(default)]
    pub scale_x: Option<AnimValue>,
    #[serde(default)]
    pub scale_y: Option<AnimValue>,
    #[serde(default = "default_zero")]
    pub rotation_deg: AnimValue,
    #[serde(default = "default_anchor")]
    pub anchor: [f64; 2],
}

impl Default for TransformSpec {
    fn default() -> Self {
        Self {
            translate_x: default_zero(),
            translate_y: default_zero(),
            scale: default_one(),
            scale_x: None,
            scale_y: None,
            rotation_deg: default_zero(),
            anchor: default_anchor(),
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DropShadow {
    #[serde(default)]
    pub offset_x: f64,
    #[serde(default = "default_shadow_offset_y")]
    pub offset_y: f64,
    #[serde(default = "default_shadow_blur")]
    pub blur: f64,
    pub color: ColorTrack,
}

fn default_shadow_offset_y() -> f64 {
    12.0
}

fn default_shadow_blur() -> f64 {
    18.0
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum FontWeight {
    Light,
    #[default]
    Regular,
    Medium,
    Semibold,
    Bold,
    Extrabold,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum TextAlign {
    #[default]
    Left,
    Center,
    Right,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum LineCapKind {
    #[default]
    Round,
    Butt,
    Square,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum LineJoinKind {
    #[default]
    Round,
    Miter,
    Bevel,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AnimatedCounter {
    pub value: AnimValue,
    #[serde(default)]
    pub decimals: usize,
    #[serde(default)]
    pub prefix: String,
    #[serde(default)]
    pub suffix: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ByteCell {
    pub label: String,
    #[serde(default)]
    pub sublabel: Option<String>,
    pub fill: ColorTrack,
    #[serde(default)]
    pub text_color: ColorTrack,
    #[serde(default)]
    pub border_color: Option<ColorTrack>,
    #[serde(default = "default_zero")]
    pub highlight: AnimValue,
    #[serde(default = "default_zero")]
    pub cut: AnimValue,
    #[serde(default = "default_width_units")]
    pub width_units: f64,
    #[serde(default)]
    pub group_gap_after: bool,
}

/// Core scene graph node combining Taffy layout, animated transforms, and vector primitives.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Node {
    #[serde(default)]
    pub id: Option<String>,
    #[serde(default)]
    pub style: LayoutStyle,
    #[serde(default)]
    pub transform: TransformSpec,
    #[serde(default = "default_one")]
    pub opacity: AnimValue,
    /// Optional `[start_frame, end_frame)` inclusive-start / exclusive-end visibility range.
    #[serde(default)]
    pub visible_range: Option<[u32; 2]>,
    #[serde(default)]
    pub clip_overflow: bool,
    #[serde(flatten)]
    pub kind: NodeKind,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum NodeKind {
    FlexBox {
        #[serde(default)]
        fill: Option<ColorTrack>,
        #[serde(default)]
        gradient: Option<LinearGradientSpec>,
        #[serde(default)]
        stroke: Option<ColorTrack>,
        #[serde(default = "default_stroke_width")]
        stroke_width: f64,
        #[serde(default)]
        border_radius: f64,
        #[serde(default)]
        shadow: Option<DropShadow>,
        #[serde(default)]
        children: Vec<Node>,
    },
    Rect {
        #[serde(default)]
        fill: Option<ColorTrack>,
        #[serde(default)]
        gradient: Option<LinearGradientSpec>,
        #[serde(default)]
        stroke: Option<ColorTrack>,
        #[serde(default = "default_stroke_width")]
        stroke_width: f64,
        #[serde(default)]
        border_radius: f64,
        #[serde(default)]
        dash_array: Vec<f64>,
        #[serde(default)]
        shadow: Option<DropShadow>,
        #[serde(default)]
        children: Vec<Node>,
    },
    Text {
        #[serde(default)]
        text: String,
        #[serde(default)]
        counter: Option<AnimatedCounter>,
        #[serde(default = "default_font_family")]
        font_family: String,
        #[serde(default)]
        font_weight: FontWeight,
        #[serde(default)]
        italic: bool,
        #[serde(default = "default_font_size")]
        font_size: f64,
        #[serde(default)]
        line_height: Option<f64>,
        #[serde(default)]
        letter_spacing: f64,
        #[serde(default)]
        color: ColorTrack,
        #[serde(default)]
        align: TextAlign,
        #[serde(default)]
        reveal: Option<AnimValue>,
    },
    Path {
        /// SVG path data string (`M/L/H/V/C/S/Q/T/Z`, absolute & relative).
        d: String,
        #[serde(default)]
        fill: Option<ColorTrack>,
        #[serde(default)]
        stroke: Option<ColorTrack>,
        #[serde(default = "default_stroke_width")]
        stroke_width: f64,
        #[serde(default)]
        line_cap: LineCapKind,
        #[serde(default)]
        line_join: LineJoinKind,
        #[serde(default)]
        dash_array: Vec<f64>,
        #[serde(default = "default_zero")]
        dash_offset: AnimValue,
        #[serde(default = "default_zero")]
        trim_start: AnimValue,
        #[serde(default = "default_one")]
        trim_end: AnimValue,
        #[serde(default)]
        arrow_start: bool,
        #[serde(default)]
        arrow_end: bool,
        #[serde(default = "default_arrow_size")]
        arrow_size: f64,
    },
    ByteStrip {
        cells: Vec<ByteCell>,
        #[serde(default = "default_cell_height")]
        cell_height: f64,
        #[serde(default = "default_cell_width")]
        cell_width: f64,
        #[serde(default = "default_cell_gap")]
        cell_gap: f64,
        #[serde(default = "default_group_gap")]
        group_gap: f64,
        #[serde(default = "default_byte_radius")]
        border_radius: f64,
        #[serde(default = "default_byte_font_size")]
        font_size: f64,
        #[serde(default = "default_sublabel_size")]
        sublabel_size: f64,
        #[serde(default = "default_mono_family")]
        font_family: String,
        #[serde(default = "default_zero")]
        collapse_cut: AnimValue,
        #[serde(default = "default_true")]
        show_cut_slash: bool,
        #[serde(default = "default_true")]
        show_dividers: bool,
        #[serde(default)]
        divider_color: Option<ColorTrack>,
        #[serde(default)]
        sublabel_color: Option<ColorTrack>,
    },
    HighlighterSpan {
        text: String,
        #[serde(default = "default_font_family")]
        font_family: String,
        #[serde(default)]
        font_weight: FontWeight,
        #[serde(default)]
        italic: bool,
        #[serde(default = "default_font_size")]
        font_size: f64,
        #[serde(default)]
        text_color: ColorTrack,
        #[serde(default = "default_highlight_color")]
        highlight_color: ColorTrack,
        #[serde(default = "default_one")]
        progress: AnimValue,
        #[serde(default = "default_pad_x")]
        pad_x: f64,
        #[serde(default = "default_pad_y")]
        pad_y: f64,
        #[serde(default = "default_skew_deg")]
        skew_deg: f64,
        #[serde(default = "default_byte_radius")]
        border_radius: f64,
    },
    ProgressBar {
        progress: AnimValue,
        track_color: ColorTrack,
        fill_color: ColorTrack,
        #[serde(default)]
        fill_color_end: Option<ColorTrack>,
        #[serde(default)]
        border_radius: f64,
        #[serde(default)]
        glow: bool,
    },
    /// Multi-span inline rich typography with animated highlighter, underline & strikethrough.
    RichText(crate::viz::RichTextSpec),
    /// Animated spring rubber-stamp slam (`rotate` + `scale 1.85 -> 1.0`).
    StampSlam(crate::viz::StampSlamSpec),
    /// 16x16 (or MxN) cryptographic digest bit-flip avalanche matrix.
    BitMatrix(crate::viz::BitMatrixSpec),
    /// Publication-grade 2D log-log multi-curve chart with reveal clip & callouts.
    LogPlot(crate::viz::LogPlotSpec),
    /// Auto-routed Sugiyama layered DAG diagram (svg-os architecture).
    Diagram(crate::diagram::DiagramGraphSpec),
    /// Standalone port-attached vector connector between two named layout nodes.
    Connector(crate::diagram::ConnectorSpec),
    /// Raster archival photograph, video B-roll clip, cutout sprite, or Polaroid plate
    /// (`asset://`, `procedural://`, `video://`, or path).
    Image {
        src: String,
        #[serde(default)]
        fit: ImageFit,
        #[serde(default)]
        border_radius: f64,
        #[serde(default)]
        stroke: Option<ColorTrack>,
        #[serde(default)]
        stroke_width: f64,
        #[serde(default)]
        shadow: Option<DropShadow>,
        /// Normalized horizontal focal point `[0..1]` for Ken Burns pan/zoom.
        #[serde(default = "default_half")]
        crop_x: AnimValue,
        /// Normalized vertical focal point `[0..1]` for Ken Burns pan/zoom.
        #[serde(default = "default_half")]
        crop_y: AnimValue,
        /// Ken Burns zoom multiplier inside frame (`1.0` = default).
        #[serde(default = "default_one")]
        zoom: AnimValue,
        /// Render inside a cream archival Polaroid mat with bottom caption margin.
        #[serde(default)]
        polaroid: bool,
        #[serde(default)]
        caption: Option<String>,
        /// Archival sepia grade amount `[0..1]`.
        #[serde(default = "default_zero")]
        sepia: AnimValue,
        /// Optional start trim offset (seconds) when `src` is a video clip.
        #[serde(default)]
        video_start_sec: f64,
        /// Playback speed multiplier when `src` is a video clip (default `1.0`).
        #[serde(default = "default_one_f64")]
        video_speed: f64,
        /// Loop playback when scene time exceeds video clip duration (default `true`).
        #[serde(default = "default_true")]
        video_loop: bool,
    },
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum ImageFit {
    #[default]
    Cover,
    Contain,
    Fill,
    Native,
}

fn default_half() -> AnimValue {
    AnimValue::Constant(0.5)
}

fn default_one_f64() -> f64 {
    1.0
}

fn default_byte_radius() -> f64 {
    6.0
}

fn default_byte_font_size() -> f64 {
    20.0
}

impl Node {
    pub fn children(&self) -> &[Node] {
        match &self.kind {
            NodeKind::FlexBox { children, .. } | NodeKind::Rect { children, .. } => children,
            _ => &[],
        }
    }
}
