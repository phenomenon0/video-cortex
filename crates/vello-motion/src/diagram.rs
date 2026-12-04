//! Port-attached vector connectors and Sugiyama-style layered DAG auto-layout
//! built directly on `vello::kurbo` with zero extra crate dependencies.

use crate::anim::eval_anim;
use crate::ir::{AnimValue, ColorTrack};
use crate::svg_path::{TrimmedPath, build_arrowhead, trim_bez_path};
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet, VecDeque};
use std::fmt;
use vello::kurbo::{BezPath, ParamCurve, ParamCurveArclen, PathSeg, Point, Vec2};

fn default_from_port() -> PortSide {
    PortSide::Right
}

fn default_to_port() -> PortSide {
    PortSide::Left
}

fn default_stroke_color() -> ColorTrack {
    ColorTrack::Static("#38BDF8".to_string())
}

fn default_stroke_width() -> f64 {
    2.5
}

fn default_true() -> bool {
    true
}

fn default_arrow_size() -> f64 {
    12.0
}

fn default_zero() -> AnimValue {
    AnimValue::Constant(0.0)
}

fn default_one() -> AnimValue {
    AnimValue::Constant(1.0)
}

fn default_orb_radius() -> f64 {
    6.0
}

fn default_node_width() -> f64 {
    180.0
}

fn default_node_height() -> f64 {
    72.0
}

fn default_bounds_width() -> f64 {
    1600.0
}

fn default_bounds_height() -> f64 {
    800.0
}

fn default_layer_gap() -> f64 {
    110.0
}

fn default_node_gap() -> f64 {
    44.0
}

/// Attachment port on a rectangular diagram node.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "lowercase")]
pub enum PortSide {
    Top,
    Bottom,
    Left,
    #[default]
    Right,
    Center,
}

impl PortSide {
    /// Unit outward normal pointing away from the node border (or zero for `Center`).
    pub fn outward_normal(self) -> Vec2 {
        match self {
            PortSide::Top => Vec2::new(0.0, -1.0),
            PortSide::Bottom => Vec2::new(0.0, 1.0),
            PortSide::Left => Vec2::new(-1.0, 0.0),
            PortSide::Right => Vec2::new(1.0, 0.0),
            PortSide::Center => Vec2::new(0.0, 0.0),
        }
    }

    pub fn is_horizontal(self) -> bool {
        matches!(self, PortSide::Left | PortSide::Right)
    }

    pub fn is_vertical(self) -> bool {
        matches!(self, PortSide::Top | PortSide::Bottom)
    }
}

/// Curve routing strategy between two attached node ports.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum ConnectorRouting {
    Straight,
    Orthogonal,
    #[default]
    CurvedBezier,
    ParabolicArc,
}

/// Axis-aligned bounding rectangle of a laid-out diagram node.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct NodeRect {
    pub id: String,
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

impl NodeRect {
    pub fn new(id: impl Into<String>, x: f64, y: f64, width: f64, height: f64) -> Self {
        Self {
            id: id.into(),
            x,
            y,
            width,
            height,
        }
    }

    /// Center point of this rectangle.
    pub fn center(&self) -> Point {
        Point::new(self.x + self.width * 0.5, self.y + self.height * 0.5)
    }

    /// Exact port anchor coordinate on the given [`PortSide`].
    pub fn port_point(&self, side: PortSide) -> Point {
        match side {
            PortSide::Top => Point::new(self.x + self.width * 0.5, self.y),
            PortSide::Bottom => Point::new(self.x + self.width * 0.5, self.y + self.height),
            PortSide::Left => Point::new(self.x, self.y + self.height * 0.5),
            PortSide::Right => Point::new(self.x + self.width, self.y + self.height * 0.5),
            PortSide::Center => self.center(),
        }
    }

    /// Returns `true` if the interiors of `self` and `other` overlap.
    pub fn overlaps(&self, other: &NodeRect) -> bool {
        self.x < other.x + other.width
            && self.x + self.width > other.x
            && self.y < other.y + other.height
            && self.y + self.height > other.y
    }
}

/// Declarative specification for an animated port-attached connector.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ConnectorSpec {
    pub from_id: String,
    #[serde(default = "default_from_port")]
    pub from_port: PortSide,
    pub to_id: String,
    #[serde(default = "default_to_port")]
    pub to_port: PortSide,
    #[serde(default)]
    pub routing: ConnectorRouting,
    #[serde(default)]
    pub arc_lift: Option<f64>,
    #[serde(default = "default_stroke_color")]
    pub stroke_color: ColorTrack,
    #[serde(default = "default_stroke_width")]
    pub stroke_width: f64,
    #[serde(default)]
    pub dash: Option<Vec<f64>>,
    #[serde(default = "default_true")]
    pub arrow_end: bool,
    #[serde(default = "default_arrow_size")]
    pub arrow_size: f64,
    #[serde(default = "default_zero")]
    pub trim_start: AnimValue,
    #[serde(default = "default_one")]
    pub trim_end: AnimValue,
    #[serde(default)]
    pub orb_t: Option<AnimValue>,
    #[serde(default = "default_orb_radius")]
    pub orb_radius: f64,
    #[serde(default)]
    pub orb_color: Option<ColorTrack>,
    #[serde(default)]
    pub label: Option<String>,
}

impl ConnectorSpec {
    /// Construct a connector with sensible defaults between two node IDs.
    pub fn new(from_id: impl Into<String>, to_id: impl Into<String>) -> Self {
        Self {
            from_id: from_id.into(),
            from_port: default_from_port(),
            to_id: to_id.into(),
            to_port: default_to_port(),
            routing: ConnectorRouting::default(),
            arc_lift: None,
            stroke_color: default_stroke_color(),
            stroke_width: default_stroke_width(),
            dash: None,
            arrow_end: true,
            arrow_size: default_arrow_size(),
            trim_start: default_zero(),
            trim_end: default_one(),
            orb_t: None,
            orb_radius: default_orb_radius(),
            orb_color: None,
            label: None,
        }
    }
}

/// Geometry produced by [`route_connector`] ready for direct Vello stroke/fill emission.
pub struct RoutedConnector {
    /// Full untrimmed path from source port to target port.
    pub path: BezPath,
    /// Arc-length trimmed subpath plus tangent-aligned start/end tips.
    pub trimmed: TrimmedPath,
    /// Optional filled arrowhead polygon at `trimmed.end_tip`.
    pub arrowhead: Option<BezPath>,
    /// Optional traveling data-packet orb position evaluated along `path`.
    pub orb_pos: Option<Point>,
    /// Anchor position for an optional connector label (arc-length midpoint).
    pub label_pos: Point,
}

impl fmt::Debug for RoutedConnector {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("RoutedConnector")
            .field("path", &self.path)
            .field("trimmed_path", &self.trimmed.path)
            .field("trimmed_start_tip", &self.trimmed.start_tip)
            .field("trimmed_end_tip", &self.trimmed.end_tip)
            .field("arrowhead", &self.arrowhead)
            .field("orb_pos", &self.orb_pos)
            .field("label_pos", &self.label_pos)
            .finish()
    }
}

/// Route a single [`ConnectorSpec`] between matching [`NodeRect`] endpoints at `(frame, fps)`.
///
/// Returns `None` if either `spec.from_id` or `spec.to_id` is absent from `rects`.
pub fn route_connector(
    spec: &ConnectorSpec,
    rects: &[NodeRect],
    frame: f64,
    fps: f64,
) -> Option<RoutedConnector> {
    let from_rect = rects.iter().find(|r| r.id == spec.from_id)?;
    let to_rect = rects.iter().find(|r| r.id == spec.to_id)?;

    let p0 = from_rect.port_point(spec.from_port);
    let p1 = to_rect.port_point(spec.to_port);

    let path = match spec.routing {
        ConnectorRouting::Straight => build_straight_path(p0, p1),
        ConnectorRouting::Orthogonal => {
            build_orthogonal_path(from_rect, spec.from_port, to_rect, spec.to_port, p0, p1)
        }
        ConnectorRouting::CurvedBezier => {
            build_curved_bezier_path(p0, spec.from_port, p1, spec.to_port)
        }
        ConnectorRouting::ParabolicArc => {
            build_parabolic_arc_path(p0, spec.from_port, p1, spec.to_port, spec.arc_lift)
        }
    };

    let ts = eval_anim(&spec.trim_start, frame, fps).clamp(0.0, 1.0);
    let te = eval_anim(&spec.trim_end, frame, fps).clamp(0.0, 1.0);
    let trimmed = trim_bez_path(&path, ts, te);

    let arrowhead = if spec.arrow_end && spec.arrow_size > 0.0 {
        trimmed
            .end_tip
            .map(|(tip, dir)| build_arrowhead(tip, dir, spec.arrow_size))
    } else {
        None
    };

    let orb_pos = spec.orb_t.as_ref().and_then(|anim| {
        let t = eval_anim(anim, frame, fps);
        if !t.is_finite() {
            return None;
        }
        eval_path_at_fraction(&path, t.clamp(0.0, 1.0))
    });

    let label_pos = eval_path_at_fraction(&path, 0.5)
        .unwrap_or_else(|| Point::new(0.5 * (p0.x + p1.x), 0.5 * (p0.y + p1.y)));

    Some(RoutedConnector {
        path,
        trimmed,
        arrowhead,
        orb_pos,
        label_pos,
    })
}

/// Evaluate a point on `path` at normalized arc-length fraction `t` in `[0.0, 1.0]`.
pub fn eval_path_at_fraction(path: &BezPath, t: f64) -> Option<Point> {
    let segs: Vec<PathSeg> = path.segments().collect();
    if segs.is_empty() {
        return None;
    }
    let frac = t.clamp(0.0, 1.0);
    if frac <= 0.0 {
        return Some(segs[0].eval(0.0));
    }
    if frac >= 1.0 {
        return Some(segs[segs.len() - 1].eval(1.0));
    }

    let mut lengths = Vec::with_capacity(segs.len());
    let mut total_len = 0.0_f64;
    for seg in &segs {
        let l = seg.arclen(1e-3);
        lengths.push(l);
        total_len += l;
    }

    if total_len < 1e-9 {
        return Some(segs[0].eval(0.0));
    }

    let target = frac * total_len;
    let mut acc = 0.0_f64;
    for (idx, (seg, seg_len)) in segs.iter().zip(lengths.iter().copied()).enumerate() {
        let next_acc = acc + seg_len;
        if next_acc >= target || idx + 1 == segs.len() {
            if seg_len < 1e-9 {
                return Some(seg.eval(0.0));
            }
            let local_target = (target - acc).clamp(0.0, seg_len);
            let u = match seg {
                PathSeg::Line(_) => local_target / seg_len,
                PathSeg::Quad(_) | PathSeg::Cubic(_) => {
                    let mut lo = 0.0_f64;
                    let mut hi = 1.0_f64;
                    for _ in 0..14 {
                        let mid = 0.5 * (lo + hi);
                        let sub_len = seg.subsegment(0.0..mid).arclen(1e-3);
                        if sub_len < local_target {
                            lo = mid;
                        } else {
                            hi = mid;
                        }
                    }
                    0.5 * (lo + hi)
                }
            };
            return Some(seg.eval(u));
        }
        acc = next_acc;
    }

    Some(segs[segs.len() - 1].eval(1.0))
}

fn build_straight_path(p0: Point, p1: Point) -> BezPath {
    let mut path = BezPath::new();
    path.move_to(p0);
    path.line_to(p1);
    path
}

fn build_orthogonal_path(
    from_rect: &NodeRect,
    from_port: PortSide,
    to_rect: &NodeRect,
    to_port: PortSide,
    p0: Point,
    p1: Point,
) -> BezPath {
    const STUB: f64 = 24.0;
    const CORNER_RADIUS: f64 = 12.0;

    let n0 = from_port.outward_normal();
    let n1 = to_port.outward_normal();

    let mut pts = Vec::with_capacity(6);
    pts.push(p0);

    if from_port.is_horizontal() && to_port.is_horizontal() {
        let forward = (from_port == PortSide::Right && to_port == PortSide::Left && p1.x >= p0.x + 8.0)
            || (from_port == PortSide::Left && to_port == PortSide::Right && p1.x <= p0.x - 8.0);
        if forward {
            if (p1.y - p0.y).abs() >= 1e-3 {
                let mid_x = 0.5 * (p0.x + p1.x);
                pts.push(Point::new(mid_x, p0.y));
                pts.push(Point::new(mid_x, p1.y));
            }
        } else if from_port == to_port {
            let s0 = p0 + n0 * STUB;
            let s1 = p1 + n1 * STUB;
            let outer_x = if n0.x > 0.0 {
                s0.x.max(s1.x)
            } else {
                s0.x.min(s1.x)
            };
            pts.push(Point::new(outer_x, p0.y));
            pts.push(Point::new(outer_x, p1.y));
        } else {
            let s0 = p0 + n0 * STUB;
            let s1 = p1 + n1 * STUB;
            let top_a = from_rect.y;
            let bot_a = from_rect.y + from_rect.height;
            let top_b = to_rect.y;
            let bot_b = to_rect.y + to_rect.height;
            let mid_y = if bot_a + 12.0 <= top_b {
                0.5 * (bot_a + top_b)
            } else if bot_b + 12.0 <= top_a {
                0.5 * (bot_b + top_a)
            } else {
                top_a.min(top_b) - STUB
            };
            pts.push(s0);
            pts.push(Point::new(s0.x, mid_y));
            pts.push(Point::new(s1.x, mid_y));
            pts.push(s1);
        }
    } else if from_port.is_vertical() && to_port.is_vertical() {
        let forward = (from_port == PortSide::Bottom && to_port == PortSide::Top && p1.y >= p0.y + 8.0)
            || (from_port == PortSide::Top && to_port == PortSide::Bottom && p1.y <= p0.y - 8.0);
        if forward {
            if (p1.x - p0.x).abs() >= 1e-3 {
                let mid_y = 0.5 * (p0.y + p1.y);
                pts.push(Point::new(p0.x, mid_y));
                pts.push(Point::new(p1.x, mid_y));
            }
        } else if from_port == to_port {
            let s0 = p0 + n0 * STUB;
            let s1 = p1 + n1 * STUB;
            let outer_y = if n0.y > 0.0 {
                s0.y.max(s1.y)
            } else {
                s0.y.min(s1.y)
            };
            pts.push(Point::new(p0.x, outer_y));
            pts.push(Point::new(p1.x, outer_y));
        } else {
            let s0 = p0 + n0 * STUB;
            let s1 = p1 + n1 * STUB;
            let left_a = from_rect.x;
            let right_a = from_rect.x + from_rect.width;
            let left_b = to_rect.x;
            let right_b = to_rect.x + to_rect.width;
            let mid_x = if right_a + 12.0 <= left_b {
                0.5 * (right_a + left_b)
            } else if right_b + 12.0 <= left_a {
                0.5 * (right_b + left_a)
            } else {
                left_a.min(left_b) - STUB
            };
            pts.push(s0);
            pts.push(Point::new(mid_x, s0.y));
            pts.push(Point::new(mid_x, s1.y));
            pts.push(s1);
        }
    } else if from_port.is_horizontal() && to_port.is_vertical() {
        let clean_l = (p1.x - p0.x) * n0.x > 0.0 && (p0.y - p1.y) * n1.y > 0.0;
        if clean_l {
            pts.push(Point::new(p1.x, p0.y));
        } else {
            let s0 = p0 + n0 * STUB;
            let s1 = p1 + n1 * STUB;
            pts.push(s0);
            pts.push(Point::new(s0.x, s1.y));
            pts.push(s1);
        }
    } else if from_port.is_vertical() && to_port.is_horizontal() {
        let clean_l = (p0.x - p1.x) * n1.x > 0.0 && (p1.y - p0.y) * n0.y > 0.0;
        if clean_l {
            pts.push(Point::new(p0.x, p1.y));
        } else {
            let s0 = p0 + n0 * STUB;
            let s1 = p1 + n1 * STUB;
            pts.push(s0);
            pts.push(Point::new(s1.x, s0.y));
            pts.push(s1);
        }
    } else if (p1.x - p0.x).abs() >= (p1.y - p0.y).abs() {
        if (p1.y - p0.y).abs() >= 1e-3 {
            let mid_x = 0.5 * (p0.x + p1.x);
            pts.push(Point::new(mid_x, p0.y));
            pts.push(Point::new(mid_x, p1.y));
        }
    } else if (p1.x - p0.x).abs() >= 1e-3 {
        let mid_y = 0.5 * (p0.y + p1.y);
        pts.push(Point::new(p0.x, mid_y));
        pts.push(Point::new(p1.x, mid_y));
    }

    pts.push(p1);
    rounded_polyline(&pts, CORNER_RADIUS)
}

fn rounded_polyline(raw: &[Point], corner_radius: f64) -> BezPath {
    // 1. Deduplicate near-coincident consecutive points
    let mut dedup: Vec<Point> = Vec::with_capacity(raw.len());
    for &p in raw {
        if dedup.last().map(|prev| prev.distance(p) > 1e-4).unwrap_or(true) {
            dedup.push(p);
        }
    }

    // 2. Collapse redundant collinear interior points
    let mut pts: Vec<Point> = Vec::with_capacity(dedup.len());
    for (i, &p) in dedup.iter().enumerate() {
        if i == 0 || i + 1 == dedup.len() {
            pts.push(p);
            continue;
        }
        let prev = *pts.last().unwrap();
        let next = dedup[i + 1];
        let v1 = p - prev;
        let v2 = next - p;
        let cross = v1.x * v2.y - v1.y * v2.x;
        let dot = v1.x * v2.x + v1.y * v2.y;
        if cross.abs() < 1e-4 && dot > 0.0 {
            continue;
        }
        pts.push(p);
    }

    let mut path = BezPath::new();
    if pts.is_empty() {
        return path;
    }
    path.move_to(pts[0]);
    if pts.len() == 1 {
        return path;
    }
    if pts.len() == 2 {
        path.line_to(pts[1]);
        return path;
    }

    for i in 1..(pts.len() - 1) {
        let prev = pts[i - 1];
        let curr = pts[i];
        let next = pts[i + 1];
        let v_in = curr - prev;
        let v_out = next - curr;
        let len_in = v_in.hypot();
        let len_out = v_out.hypot();
        // <= 0.45 on each end guarantees adjacent fillets on the same segment never overlap
        let r = corner_radius.min(len_in * 0.45).min(len_out * 0.45);
        if r > 0.5 && len_in > 1e-6 && len_out > 1e-6 {
            let p_enter = curr - v_in.normalize() * r;
            let p_exit = curr + v_out.normalize() * r;
            path.line_to(p_enter);
            path.quad_to(curr, p_exit);
        } else {
            path.line_to(curr);
        }
    }
    path.line_to(pts[pts.len() - 1]);
    path
}

fn build_curved_bezier_path(
    p0: Point,
    from_port: PortSide,
    p1: Point,
    to_port: PortSide,
) -> BezPath {
    let d = p1 - p0;
    let dist = d.hypot();
    if dist < 1e-6 {
        return build_straight_path(p0, p1);
    }

    let n0 = if from_port == PortSide::Center {
        if d.x.abs() >= d.y.abs() {
            Vec2::new(if d.x >= 0.0 { 1.0 } else { -1.0 }, 0.0)
        } else {
            Vec2::new(0.0, if d.y >= 0.0 { 1.0 } else { -1.0 })
        }
    } else {
        from_port.outward_normal()
    };

    let n1 = if to_port == PortSide::Center {
        -n0
    } else {
        to_port.outward_normal()
    };

    let handle = (dist * 0.42).clamp(16.0_f64.min(dist * 0.45), 220.0);
    let c1 = p0 + n0 * handle;
    let c2 = p1 + n1 * handle;

    let mut path = BezPath::new();
    path.move_to(p0);
    path.curve_to(c1, c2, p1);
    path
}

fn build_parabolic_arc_path(
    p0: Point,
    from_port: PortSide,
    p1: Point,
    to_port: PortSide,
    arc_lift: Option<f64>,
) -> BezPath {
    let d = p1 - p0;
    let dist = d.hypot();
    if dist < 1e-6 {
        return build_straight_path(p0, p1);
    }

    let lift = arc_lift.unwrap_or_else(|| (dist * 0.35).clamp(36.0, 240.0));
    let lift_dir = match (from_port, to_port) {
        (PortSide::Top, PortSide::Top) => Vec2::new(0.0, -1.0),
        (PortSide::Bottom, PortSide::Bottom) => Vec2::new(0.0, 1.0),
        (PortSide::Left, PortSide::Left) => Vec2::new(-1.0, 0.0),
        (PortSide::Right, PortSide::Right) => Vec2::new(1.0, 0.0),
        _ => {
            // Perpendicular to chord, oriented upward (negative Y in screen space)
            let mut u = Vec2::new(-d.y, d.x).normalize();
            if u.y > 0.0 || (u.y.abs() < 1e-9 && u.x < 0.0) {
                u = -u;
            }
            u
        }
    };

    // For quadratic Bezier Q(p0, ctrl, p1), B(0.5) = mid + 0.5 * (ctrl - mid),
    // so multiplying `lift` by 2.0 places the visual apex at exact distance `lift` from `mid`.
    let mid = Point::new(0.5 * (p0.x + p1.x), 0.5 * (p0.y + p1.y));
    let ctrl = mid + lift_dir * (lift * 2.0);

    let mut path = BezPath::new();
    path.move_to(p0);
    path.quad_to(ctrl, p1);
    path
}

// ---------------------------------------------------------------------------
// Sugiyama-Style Layered Auto-Layout
// ---------------------------------------------------------------------------

/// Primary flow axis for Sugiyama layered diagram layout.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum LayoutDirection {
    #[default]
    LeftToRight,
    TopToBottom,
}

/// Node declaration in a [`DiagramGraphSpec`].
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DiagramNodeSpec {
    pub id: String,
    #[serde(default = "default_node_width")]
    pub width: f64,
    #[serde(default = "default_node_height")]
    pub height: f64,
    /// Optional explicit layer index override (0-based).
    #[serde(default)]
    pub rank: Option<usize>,
    /// Optional visual card metadata for direct rendering inside `<Diagram>`.
    #[serde(default)]
    pub label: Option<String>,
    #[serde(default)]
    pub sublabel: Option<String>,
    #[serde(default)]
    pub accent: Option<ColorTrack>,
    #[serde(default)]
    pub fill: Option<ColorTrack>,
    #[serde(default)]
    pub stroke: Option<ColorTrack>,
}

impl DiagramNodeSpec {
    pub fn new(id: impl Into<String>, width: f64, height: f64) -> Self {
        Self {
            id: id.into(),
            width,
            height,
            rank: None,
            label: None,
            sublabel: None,
            accent: None,
            fill: None,
            stroke: None,
        }
    }
}

/// Directed edge declaration in a [`DiagramGraphSpec`].
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DiagramEdgeSpec {
    pub from_id: String,
    pub to_id: String,
    #[serde(default)]
    pub routing: Option<ConnectorRouting>,
    #[serde(default)]
    pub arc_lift: Option<f64>,
    #[serde(default)]
    pub stroke_color: Option<ColorTrack>,
    #[serde(default)]
    pub stroke_width: Option<f64>,
    #[serde(default)]
    pub dash: Option<Vec<f64>>,
    #[serde(default = "default_true")]
    pub arrow_end: bool,
    #[serde(default)]
    pub arrow_size: Option<f64>,
    #[serde(default)]
    pub trim_start: Option<AnimValue>,
    #[serde(default)]
    pub trim_end: Option<AnimValue>,
    #[serde(default)]
    pub orb_t: Option<AnimValue>,
    #[serde(default)]
    pub orb_radius: Option<f64>,
    #[serde(default)]
    pub orb_color: Option<ColorTrack>,
    #[serde(default)]
    pub label: Option<String>,
}

impl DiagramEdgeSpec {
    pub fn new(from_id: impl Into<String>, to_id: impl Into<String>) -> Self {
        Self {
            from_id: from_id.into(),
            to_id: to_id.into(),
            routing: None,
            arc_lift: None,
            stroke_color: None,
            stroke_width: None,
            dash: None,
            arrow_end: true,
            arrow_size: None,
            trim_start: None,
            trim_end: None,
            orb_t: None,
            orb_radius: None,
            orb_color: None,
            label: None,
        }
    }
}

/// Input specification for Sugiyama layered DAG auto-layout.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DiagramGraphSpec {
    pub nodes: Vec<DiagramNodeSpec>,
    #[serde(default)]
    pub edges: Vec<DiagramEdgeSpec>,
    #[serde(default)]
    pub direction: LayoutDirection,
    #[serde(default)]
    pub x: f64,
    #[serde(default)]
    pub y: f64,
    #[serde(default = "default_bounds_width")]
    pub width: f64,
    #[serde(default = "default_bounds_height")]
    pub height: f64,
    #[serde(default = "default_layer_gap")]
    pub layer_gap: f64,
    #[serde(default = "default_node_gap")]
    pub node_gap: f64,
    #[serde(default)]
    pub default_routing: ConnectorRouting,
}

impl Default for DiagramGraphSpec {
    fn default() -> Self {
        Self {
            nodes: Vec::new(),
            edges: Vec::new(),
            direction: LayoutDirection::LeftToRight,
            x: 0.0,
            y: 0.0,
            width: default_bounds_width(),
            height: default_bounds_height(),
            layer_gap: default_layer_gap(),
            node_gap: default_node_gap(),
            default_routing: ConnectorRouting::CurvedBezier,
        }
    }
}

/// Complete output of [`layout_diagram`]: positioned node rectangles, routed connectors,
/// resolved [`ConnectorSpec`]s, and ordered layer membership.
pub struct LayeredLayoutResult {
    /// Positioned bounding rects in the same order as `spec.nodes`.
    pub nodes: Vec<NodeRect>,
    /// Routed connector paths, arrowheads, orbs, and label anchors.
    pub connectors: Vec<RoutedConnector>,
    /// Concrete [`ConnectorSpec`] generated for each valid edge in `spec.edges`.
    pub connector_specs: Vec<ConnectorSpec>,
    /// Ordered node IDs grouped by assigned Sugiyama layer (`0..num_layers`).
    pub layers: Vec<Vec<String>>,
}

impl fmt::Debug for LayeredLayoutResult {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("LayeredLayoutResult")
            .field("nodes", &self.nodes)
            .field("connectors", &self.connectors)
            .field("connector_specs", &self.connector_specs)
            .field("layers", &self.layers)
            .finish()
    }
}

/// Execute Sugiyama layered auto-layout at `(frame, fps)`:
/// 1. Cycle breaking via deterministic 3-color DFS feedback-arc removal.
/// 2. Longest-path topological rank assignment via Kahn's algorithm.
/// 3. 2-pass forward/backward barycenter crossing minimization.
/// 4. Centered non-overlapping coordinate assignment inside `(x, y, width, height)`.
/// 5. Port selection & connector routing via [`route_connector`].
pub fn layout_diagram(spec: &DiagramGraphSpec, frame: f64, fps: f64) -> LayeredLayoutResult {
    let n = spec.nodes.len();
    if n == 0 {
        return LayeredLayoutResult {
            nodes: Vec::new(),
            connectors: Vec::new(),
            connector_specs: Vec::new(),
            layers: Vec::new(),
        };
    }

    let mut id_to_idx: HashMap<&str, usize> = HashMap::with_capacity(n);
    for (idx, node) in spec.nodes.iter().enumerate() {
        id_to_idx.entry(node.id.as_str()).or_insert(idx);
    }

    // Build deduplicated raw adjacency list for cycle breaking
    let mut raw_adj: Vec<Vec<usize>> = vec![Vec::new(); n];
    let mut seen_raw: HashSet<(usize, usize)> = HashSet::new();
    for edge in &spec.edges {
        if let (Some(&u), Some(&v)) = (
            id_to_idx.get(edge.from_id.as_str()),
            id_to_idx.get(edge.to_id.as_str()),
        ) && u != v
            && seen_raw.insert((u, v))
        {
            raw_adj[u].push(v);
        }
    }

    // 1. Break cycles deterministically via 3-color DFS (0 = unvisited, 1 = on stack, 2 = done)
    let mut color = vec![0u8; n];
    let mut dag_edges: Vec<(usize, usize)> = Vec::new();
    for start in 0..n {
        if color[start] == 0 {
            dfs_break_cycles(start, &raw_adj, &mut color, &mut dag_edges);
        }
    }

    // 2. Topological longest-path rank assignment (Kahn's algorithm)
    let mut out_adj: Vec<Vec<usize>> = vec![Vec::new(); n];
    let mut parents: Vec<Vec<usize>> = vec![Vec::new(); n];
    let mut in_deg = vec![0usize; n];
    for &(u, v) in &dag_edges {
        out_adj[u].push(v);
        parents[v].push(u);
        in_deg[v] += 1;
    }

    let mut rank = vec![0usize; n];
    let mut queue = VecDeque::new();
    for (u, &deg) in in_deg.iter().enumerate() {
        if deg == 0 {
            queue.push_back(u);
        }
    }

    while let Some(u) = queue.pop_front() {
        if let Some(explicit) = spec.nodes[u].rank {
            rank[u] = rank[u].max(explicit);
        }
        for &v in &out_adj[u] {
            rank[v] = rank[v].max(rank[u] + 1);
            in_deg[v] -= 1;
            if in_deg[v] == 0 {
                queue.push_back(v);
            }
        }
    }

    // Honor explicit rank overrides verbatim when provided
    for (u, node) in spec.nodes.iter().enumerate() {
        if let Some(explicit) = node.rank {
            rank[u] = explicit;
        }
    }

    // Compact layers while preserving relative rank order
    let max_rank = rank.iter().copied().max().unwrap_or(0);
    let mut raw_layers: Vec<Vec<usize>> = vec![Vec::new(); max_rank + 1];
    for (u, &r) in rank.iter().enumerate() {
        raw_layers[r].push(u);
    }
    let mut layers: Vec<Vec<usize>> = raw_layers
        .into_iter()
        .filter(|layer| !layer.is_empty())
        .collect();

    // Update compacted rank lookup
    let mut compact_rank = vec![0usize; n];
    for (layer_idx, layer) in layers.iter().enumerate() {
        for &u in layer {
            compact_rank[u] = layer_idx;
        }
    }

    // 3. Barycenter crossing minimization (2-pass forward + backward sweep)
    let num_layers = layers.len();
    if num_layers > 1 {
        let mut pos_in_layer = vec![0usize; n];
        for _pass in 0..2 {
            // Forward sweep: order layer `l` by parent barycenters in `0..l`
            refresh_layer_positions(&layers, &mut pos_in_layer);
            for l in 1..num_layers {
                sort_layer_by_barycenter(
                    &mut layers[l],
                    l - 1,
                    &parents,
                    &compact_rank,
                    &pos_in_layer,
                );
                refresh_single_layer_positions(&layers[l], &mut pos_in_layer);
            }

            // Backward sweep: order layer `l` by child barycenters in `(l+1)..num_layers`
            refresh_layer_positions(&layers, &mut pos_in_layer);
            for l in (0..(num_layers - 1)).rev() {
                sort_layer_by_barycenter(
                    &mut layers[l],
                    l + 1,
                    &out_adj,
                    &compact_rank,
                    &pos_in_layer,
                );
                refresh_single_layer_positions(&layers[l], &mut pos_in_layer);
            }
        }
    }

    // 4. Coordinate assignment with clean centering inside (spec.x, spec.y, spec.width, spec.height)
    let mut rects: Vec<NodeRect> = spec
        .nodes
        .iter()
        .map(|nd| NodeRect::new(nd.id.clone(), spec.x, spec.y, nd.width.max(1.0), nd.height.max(1.0)))
        .collect();

    match spec.direction {
        LayoutDirection::LeftToRight => {
            let layer_widths: Vec<f64> = layers
                .iter()
                .map(|layer| {
                    layer
                        .iter()
                        .map(|&u| rects[u].width)
                        .fold(0.0_f64, f64::max)
                })
                .collect();
            let sum_layer_w: f64 = layer_widths.iter().sum();
            let desired_layer_gap = spec.layer_gap.max(8.0);
            let eff_layer_gap = if num_layers > 1 {
                let raw_total = sum_layer_w + desired_layer_gap * (num_layers - 1) as f64;
                if raw_total > spec.width && spec.width > sum_layer_w {
                    ((spec.width - sum_layer_w) / (num_layers - 1) as f64).max(16.0)
                } else {
                    desired_layer_gap
                }
            } else {
                0.0
            };
            let total_w = sum_layer_w + eff_layer_gap * num_layers.saturating_sub(1) as f64;
            let mut col_x = spec.x + (spec.width - total_w) * 0.5;

            for (layer, &col_w) in layers.iter().zip(layer_widths.iter()) {
                let sum_h: f64 = layer.iter().map(|&u| rects[u].height).sum();
                let count = layer.len();
                let desired_node_gap = spec.node_gap.max(8.0);
                let eff_node_gap = if count > 1 {
                    let raw_h = sum_h + desired_node_gap * (count - 1) as f64;
                    if raw_h > spec.height && spec.height > sum_h {
                        ((spec.height - sum_h) / (count - 1) as f64).max(12.0)
                    } else {
                        desired_node_gap
                    }
                } else {
                    0.0
                };
                let total_h = sum_h + eff_node_gap * count.saturating_sub(1) as f64;
                let mut cursor_y = spec.y + (spec.height - total_h) * 0.5;

                for &u in layer {
                    let w = rects[u].width;
                    let h = rects[u].height;
                    rects[u].x = col_x + (col_w - w) * 0.5;
                    rects[u].y = cursor_y;
                    cursor_y += h + eff_node_gap;
                }
                col_x += col_w + eff_layer_gap;
            }
        }
        LayoutDirection::TopToBottom => {
            let layer_heights: Vec<f64> = layers
                .iter()
                .map(|layer| {
                    layer
                        .iter()
                        .map(|&u| rects[u].height)
                        .fold(0.0_f64, f64::max)
                })
                .collect();
            let sum_layer_h: f64 = layer_heights.iter().sum();
            let desired_layer_gap = spec.layer_gap.max(8.0);
            let eff_layer_gap = if num_layers > 1 {
                let raw_total = sum_layer_h + desired_layer_gap * (num_layers - 1) as f64;
                if raw_total > spec.height && spec.height > sum_layer_h {
                    ((spec.height - sum_layer_h) / (num_layers - 1) as f64).max(16.0)
                } else {
                    desired_layer_gap
                }
            } else {
                0.0
            };
            let total_h = sum_layer_h + eff_layer_gap * num_layers.saturating_sub(1) as f64;
            let mut row_y = spec.y + (spec.height - total_h) * 0.5;

            for (layer, &row_h) in layers.iter().zip(layer_heights.iter()) {
                let sum_w: f64 = layer.iter().map(|&u| rects[u].width).sum();
                let count = layer.len();
                let desired_node_gap = spec.node_gap.max(8.0);
                let eff_node_gap = if count > 1 {
                    let raw_w = sum_w + desired_node_gap * (count - 1) as f64;
                    if raw_w > spec.width && spec.width > sum_w {
                        ((spec.width - sum_w) / (count - 1) as f64).max(12.0)
                    } else {
                        desired_node_gap
                    }
                } else {
                    0.0
                };
                let total_w = sum_w + eff_node_gap * count.saturating_sub(1) as f64;
                let mut cursor_x = spec.x + (spec.width - total_w) * 0.5;

                for &u in layer {
                    let w = rects[u].width;
                    let h = rects[u].height;
                    rects[u].x = cursor_x;
                    rects[u].y = row_y + (row_h - h) * 0.5;
                    cursor_x += w + eff_node_gap;
                }
                row_y += row_h + eff_layer_gap;
            }
        }
    }

    // 5. Build ConnectorSpecs with direction- and cycle-aware ports, then route all connectors
    let mut connector_specs = Vec::with_capacity(spec.edges.len());
    let mut connectors = Vec::with_capacity(spec.edges.len());

    for edge in &spec.edges {
        let (Some(&u), Some(&v)) = (
            id_to_idx.get(edge.from_id.as_str()),
            id_to_idx.get(edge.to_id.as_str()),
        ) else {
            continue;
        };
        if u == v {
            continue;
        }

        let ru = compact_rank[u];
        let rv = compact_rank[v];
        let (from_port, to_port) = match spec.direction {
            LayoutDirection::LeftToRight => {
                if ru < rv {
                    (PortSide::Right, PortSide::Left)
                } else if ru > rv {
                    (PortSide::Top, PortSide::Top)
                } else if rects[u].y <= rects[v].y {
                    (PortSide::Bottom, PortSide::Top)
                } else {
                    (PortSide::Top, PortSide::Bottom)
                }
            }
            LayoutDirection::TopToBottom => {
                if ru < rv {
                    (PortSide::Bottom, PortSide::Top)
                } else if ru > rv {
                    (PortSide::Right, PortSide::Right)
                } else if rects[u].x <= rects[v].x {
                    (PortSide::Right, PortSide::Left)
                } else {
                    (PortSide::Left, PortSide::Right)
                }
            }
        };

        let conn_spec = ConnectorSpec {
            from_id: edge.from_id.clone(),
            from_port,
            to_id: edge.to_id.clone(),
            to_port,
            routing: edge.routing.unwrap_or(spec.default_routing),
            arc_lift: edge.arc_lift,
            stroke_color: edge
                .stroke_color
                .clone()
                .unwrap_or_else(default_stroke_color),
            stroke_width: edge.stroke_width.unwrap_or_else(default_stroke_width),
            dash: edge.dash.clone(),
            arrow_end: edge.arrow_end,
            arrow_size: edge.arrow_size.unwrap_or_else(default_arrow_size),
            trim_start: edge.trim_start.clone().unwrap_or_else(default_zero),
            trim_end: edge.trim_end.clone().unwrap_or_else(default_one),
            orb_t: edge.orb_t.clone(),
            orb_radius: edge.orb_radius.unwrap_or_else(default_orb_radius),
            orb_color: edge.orb_color.clone(),
            label: edge.label.clone(),
        };

        if let Some(routed) = route_connector(&conn_spec, &rects, frame, fps) {
            connector_specs.push(conn_spec);
            connectors.push(routed);
        }
    }

    let layer_ids: Vec<Vec<String>> = layers
        .into_iter()
        .map(|layer| {
            layer
                .into_iter()
                .map(|u| spec.nodes[u].id.clone())
                .collect()
        })
        .collect();

    LayeredLayoutResult {
        nodes: rects,
        connectors,
        connector_specs,
        layers: layer_ids,
    }
}

/// Convenience wrapper for [`layout_diagram`] evaluated at frame `0.0` and `30.0` fps.
pub fn layout_diagram_static(spec: &DiagramGraphSpec) -> LayeredLayoutResult {
    layout_diagram(spec, 0.0, 30.0)
}

fn dfs_break_cycles(
    u: usize,
    raw_adj: &[Vec<usize>],
    color: &mut [u8],
    dag_edges: &mut Vec<(usize, usize)>,
) {
    color[u] = 1; // visiting (on recursion stack)
    for &v in &raw_adj[u] {
        if color[v] == 1 {
            // Back-edge closing a cycle: omit from DAG ranking pass
            continue;
        }
        dag_edges.push((u, v));
        if color[v] == 0 {
            dfs_break_cycles(v, raw_adj, color, dag_edges);
        }
    }
    color[u] = 2; // finished
}

fn refresh_layer_positions(layers: &[Vec<usize>], pos_in_layer: &mut [usize]) {
    for layer in layers {
        refresh_single_layer_positions(layer, pos_in_layer);
    }
}

fn refresh_single_layer_positions(layer: &[usize], pos_in_layer: &mut [usize]) {
    for (pos, &u) in layer.iter().enumerate() {
        pos_in_layer[u] = pos;
    }
}

fn sort_layer_by_barycenter(
    layer: &mut [usize],
    preferred_ref_layer: usize,
    neighbors: &[Vec<usize>],
    compact_rank: &[usize],
    pos_in_layer: &[usize],
) {
    let mut scored: Vec<(usize, f64, usize)> = Vec::with_capacity(layer.len());
    for (orig_pos, &u) in layer.iter().enumerate() {
        let mut sum = 0.0_f64;
        let mut count = 0usize;

        // Prioritize direct neighbors in the adjacent reference layer
        for &nb in &neighbors[u] {
            if compact_rank[nb] == preferred_ref_layer {
                sum += pos_in_layer[nb] as f64;
                count += 1;
            }
        }
        // Fallback to any neighbor on the reference side for long-span edges
        if count == 0 {
            for &nb in &neighbors[u] {
                sum += pos_in_layer[nb] as f64;
                count += 1;
            }
        }

        let barycenter = if count > 0 {
            sum / count as f64
        } else {
            orig_pos as f64
        };
        scored.push((u, barycenter, orig_pos));
    }

    scored.sort_by(|a, b| a.1.total_cmp(&b.1).then_with(|| a.2.cmp(&b.2)));
    for (slot, (u, _, _)) in layer.iter_mut().zip(scored.into_iter()) {
        *slot = u;
    }
}

// ---------------------------------------------------------------------------
// Unit Tests
// ---------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use super::*;

    fn approx_pt(a: Point, b: Point, eps: f64) {
        assert!(
            a.distance(b) <= eps,
            "expected point {b:?}, got {a:?} (dist={})",
            a.distance(b)
        );
    }

    #[test]
    fn port_coordinates_and_straight_routing_with_orb_and_trim() {
        let rects = vec![
            NodeRect::new("a", 100.0, 200.0, 120.0, 60.0),
            NodeRect::new("b", 420.0, 200.0, 120.0, 60.0),
        ];

        approx_pt(rects[0].port_point(PortSide::Top), Point::new(160.0, 200.0), 1e-6);
        approx_pt(rects[0].port_point(PortSide::Bottom), Point::new(160.0, 260.0), 1e-6);
        approx_pt(rects[0].port_point(PortSide::Left), Point::new(100.0, 230.0), 1e-6);
        approx_pt(rects[0].port_point(PortSide::Right), Point::new(220.0, 230.0), 1e-6);
        approx_pt(rects[0].port_point(PortSide::Center), Point::new(160.0, 230.0), 1e-6);

        let mut spec = ConnectorSpec::new("a", "b");
        spec.routing = ConnectorRouting::Straight;
        spec.trim_start = AnimValue::Constant(0.0);
        spec.trim_end = AnimValue::Constant(0.5);
        spec.orb_t = Some(AnimValue::Constant(0.25));

        let routed = route_connector(&spec, &rects, 0.0, 30.0).unwrap();
        // Full path runs from (220, 230) to (420, 230), length 200
        approx_pt(routed.label_pos, Point::new(320.0, 230.0), 1e-3);
        approx_pt(routed.orb_pos.unwrap(), Point::new(270.0, 230.0), 1e-3);
        // Half-trimmed end tip lands at midpoint (320, 230) pointing +X
        let (end_pt, end_dir) = routed.trimmed.end_tip.unwrap();
        approx_pt(end_pt, Point::new(320.0, 230.0), 1e-3);
        assert!((end_dir.x - 1.0).abs() < 1e-6 && end_dir.y.abs() < 1e-6);
        assert!(routed.arrowhead.is_some());
    }

    #[test]
    fn orthogonal_elbows_have_rounded_quad_fillets_and_exact_ports() {
        let rects = vec![
            NodeRect::new("src", 100.0, 100.0, 140.0, 60.0),
            NodeRect::new("dst", 440.0, 280.0, 140.0, 60.0),
        ];

        let mut spec = ConnectorSpec::new("src", "dst");
        spec.from_port = PortSide::Right;
        spec.to_port = PortSide::Left;
        spec.routing = ConnectorRouting::Orthogonal;

        let routed = route_connector(&spec, &rects, 0.0, 30.0).unwrap();
        let segs: Vec<PathSeg> = routed.path.segments().collect();
        let quad_count = segs
            .iter()
            .filter(|s| matches!(s, PathSeg::Quad(_)))
            .count();
        assert_eq!(quad_count, 2, "Z-elbow should have 2 rounded 90-degree fillets");

        // Starts at src.Right (240, 130) and ends at dst.Left (440, 310)
        approx_pt(segs.first().unwrap().eval(0.0), Point::new(240.0, 130.0), 1e-6);
        approx_pt(segs.last().unwrap().eval(1.0), Point::new(440.0, 310.0), 1e-6);
        assert!(routed.arrowhead.is_some());
    }

    #[test]
    fn curved_bezier_smooth_s_curve() {
        let rects = vec![
            NodeRect::new("a", 50.0, 100.0, 150.0, 60.0),
            NodeRect::new("b", 400.0, 260.0, 150.0, 60.0),
        ];
        let mut spec = ConnectorSpec::new("a", "b");
        spec.routing = ConnectorRouting::CurvedBezier;
        spec.orb_t = Some(AnimValue::Constant(0.5));

        let routed = route_connector(&spec, &rects, 0.0, 30.0).unwrap();
        let segs: Vec<PathSeg> = routed.path.segments().collect();
        assert_eq!(segs.len(), 1);
        assert!(matches!(segs[0], PathSeg::Cubic(_)));
        approx_pt(segs[0].eval(0.0), Point::new(200.0, 130.0), 1e-6);
        approx_pt(segs[0].eval(1.0), Point::new(400.0, 290.0), 1e-6);
        // Symmetric S-curve midpoint matches exact geometric center (300, 210)
        approx_pt(routed.orb_pos.unwrap(), Point::new(300.0, 210.0), 1.0);
    }

    #[test]
    fn parabolic_arc_skip_jump_hits_exact_apex_lift() {
        // Protobuf Field #4 skip style: Top -> Top arc jumping 80px above cells
        let rects = vec![
            NodeRect::new("field_3", 100.0, 400.0, 80.0, 56.0),
            NodeRect::new("field_5", 500.0, 400.0, 80.0, 56.0),
        ];
        let mut spec = ConnectorSpec::new("field_3", "field_5");
        spec.from_port = PortSide::Top;
        spec.to_port = PortSide::Top;
        spec.routing = ConnectorRouting::ParabolicArc;
        spec.arc_lift = Some(80.0);
        spec.orb_t = Some(AnimValue::Constant(0.5));

        let routed = route_connector(&spec, &rects, 0.0, 30.0).unwrap();
        let segs: Vec<PathSeg> = routed.path.segments().collect();
        assert_eq!(segs.len(), 1);
        assert!(matches!(segs[0], PathSeg::Quad(_)));

        // Ports: (140, 400) -> (540, 400), midpoint X = 340, apex Y = 400 - 80 = 320
        approx_pt(segs[0].eval(0.0), Point::new(140.0, 400.0), 1e-6);
        approx_pt(segs[0].eval(1.0), Point::new(540.0, 400.0), 1e-6);
        approx_pt(routed.label_pos, Point::new(340.0, 320.0), 1.0);
        approx_pt(routed.orb_pos.unwrap(), Point::new(340.0, 320.0), 1.0);
    }

    #[test]
    fn sugiyama_six_node_fanout_non_overlap_and_centering() {
        // 6-node fanout + reconvergence DAG:
        //   ingest -> {parse, validate, index}
        //   parse, validate -> store
        //   validate, index -> stream
        let spec = DiagramGraphSpec {
            nodes: vec![
                DiagramNodeSpec::new("ingest", 180.0, 72.0),
                DiagramNodeSpec::new("parse", 180.0, 72.0),
                DiagramNodeSpec::new("validate", 180.0, 72.0),
                DiagramNodeSpec::new("index", 180.0, 72.0),
                DiagramNodeSpec::new("store", 180.0, 72.0),
                DiagramNodeSpec::new("stream", 180.0, 72.0),
            ],
            edges: vec![
                DiagramEdgeSpec::new("ingest", "parse"),
                DiagramEdgeSpec::new("ingest", "validate"),
                DiagramEdgeSpec::new("ingest", "index"),
                DiagramEdgeSpec::new("parse", "store"),
                DiagramEdgeSpec::new("validate", "store"),
                DiagramEdgeSpec::new("validate", "stream"),
                DiagramEdgeSpec::new("index", "stream"),
            ],
            direction: LayoutDirection::LeftToRight,
            x: 100.0,
            y: 120.0,
            width: 1400.0,
            height: 700.0,
            layer_gap: 120.0,
            node_gap: 48.0,
            default_routing: ConnectorRouting::CurvedBezier,
        };

        let result = layout_diagram_static(&spec);
        assert_eq!(result.nodes.len(), 6);
        assert_eq!(result.connectors.len(), 7);
        assert_eq!(result.layers.len(), 3);
        assert_eq!(result.layers[0], vec!["ingest"]);
        assert_eq!(result.layers[1].len(), 3);
        assert_eq!(result.layers[2].len(), 2);

        // Strict pairwise non-overlap across all 6 nodes
        for i in 0..result.nodes.len() {
            for j in (i + 1)..result.nodes.len() {
                assert!(
                    !result.nodes[i].overlaps(&result.nodes[j]),
                    "nodes {} and {} overlapped: {:?} vs {:?}",
                    result.nodes[i].id,
                    result.nodes[j].id,
                    result.nodes[i],
                    result.nodes[j]
                );
            }
        }

        // All nodes fit cleanly inside bounding rect and flow strictly left-to-right
        for rect in &result.nodes {
            assert!(rect.x >= spec.x - 1e-6);
            assert!(rect.x + rect.width <= spec.x + spec.width + 1e-6);
            assert!(rect.y >= spec.y - 1e-6);
            assert!(rect.y + rect.height <= spec.y + spec.height + 1e-6);
        }

        let by_id = |id: &str| result.nodes.iter().find(|r| r.id == id).unwrap();
        assert!(by_id("ingest").x < by_id("parse").x);
        assert!(by_id("parse").x < by_id("store").x);

        // Also verify TopToBottom orientation preserves non-overlap and vertical rank ordering
        let mut tb_spec = spec;
        tb_spec.direction = LayoutDirection::TopToBottom;
        let tb = layout_diagram_static(&tb_spec);
        assert_eq!(tb.nodes.len(), 6);
        for i in 0..tb.nodes.len() {
            for j in (i + 1)..tb.nodes.len() {
                assert!(!tb.nodes[i].overlaps(&tb.nodes[j]));
            }
        }
        let tb_id = |id: &str| tb.nodes.iter().find(|r| r.id == id).unwrap();
        assert!(tb_id("ingest").y < tb_id("parse").y);
        assert!(tb_id("parse").y < tb_id("store").y);
    }

    #[test]
    fn barycenter_sweep_eliminates_edge_crossing() {
        // Layer 0: [a, b], Layer 1 initially ordered [d, c] with edges a->c and b->d (1 crossing)
        let spec = DiagramGraphSpec {
            nodes: vec![
                DiagramNodeSpec::new("a", 120.0, 50.0),
                DiagramNodeSpec::new("b", 120.0, 50.0),
                DiagramNodeSpec::new("d", 120.0, 50.0),
                DiagramNodeSpec::new("c", 120.0, 50.0),
            ],
            edges: vec![
                DiagramEdgeSpec::new("a", "c"),
                DiagramEdgeSpec::new("b", "d"),
            ],
            direction: LayoutDirection::LeftToRight,
            x: 0.0,
            y: 0.0,
            width: 800.0,
            height: 400.0,
            layer_gap: 100.0,
            node_gap: 40.0,
            default_routing: ConnectorRouting::Straight,
        };

        let result = layout_diagram_static(&spec);
        assert_eq!(result.layers.len(), 2);
        // Either [a,b] + [c,d] or [b,a] + [d,c] yields 0 crossings
        let pos0_a = result.layers[0].iter().position(|s| s == "a").unwrap();
        let pos0_b = result.layers[0].iter().position(|s| s == "b").unwrap();
        let pos1_c = result.layers[1].iter().position(|s| s == "c").unwrap();
        let pos1_d = result.layers[1].iter().position(|s| s == "d").unwrap();
        assert_eq!(pos0_a < pos0_b, pos1_c < pos1_d, "edge crossing should be eliminated");
    }

    #[test]
    fn sugiyama_gracefully_breaks_cycles() {
        let spec = DiagramGraphSpec {
            nodes: vec![
                DiagramNodeSpec::new("a", 140.0, 60.0),
                DiagramNodeSpec::new("b", 140.0, 60.0),
                DiagramNodeSpec::new("c", 140.0, 60.0),
            ],
            edges: vec![
                DiagramEdgeSpec::new("a", "b"),
                DiagramEdgeSpec::new("b", "c"),
                DiagramEdgeSpec::new("c", "a"),
            ],
            direction: LayoutDirection::LeftToRight,
            x: 0.0,
            y: 0.0,
            width: 1000.0,
            height: 400.0,
            layer_gap: 80.0,
            node_gap: 40.0,
            default_routing: ConnectorRouting::ParabolicArc,
        };

        let result = layout_diagram_static(&spec);
        assert_eq!(result.nodes.len(), 3);
        assert_eq!(result.connectors.len(), 3);
        assert_eq!(result.layers.len(), 3);
        // Back-edge c -> a gets Top -> Top ports so it arcs cleanly over intermediate nodes
        let back_spec = result
            .connector_specs
            .iter()
            .find(|c| c.from_id == "c" && c.to_id == "a")
            .unwrap();
        assert_eq!(back_spec.from_port, PortSide::Top);
        assert_eq!(back_spec.to_port, PortSide::Top);
        for i in 0..result.nodes.len() {
            for j in (i + 1)..result.nodes.len() {
                assert!(!result.nodes[i].overlaps(&result.nodes[j]));
            }
        }
    }

    #[test]
    fn serde_json_deserialization_matches_wire_conventions() {
        let raw = r##"{
            "from_id": "n1",
            "from_port": "top",
            "to_id": "n2",
            "to_port": "bottom",
            "routing": "parabolic_arc",
            "arc_lift": 64.0,
            "stroke_color": "#FBBF24",
            "stroke_width": 3.0,
            "dash": [8.0, 4.0],
            "arrow_end": true,
            "arrow_size": 14.0,
            "trim_start": 0.0,
            "trim_end": 1.0,
            "orb_t": 0.5,
            "orb_radius": 7.0,
            "orb_color": "#FFE24A",
            "label": "skip field #4"
        }"##;
        let spec: ConnectorSpec = serde_json::from_str(raw).unwrap();
        assert_eq!(spec.from_port, PortSide::Top);
        assert_eq!(spec.to_port, PortSide::Bottom);
        assert_eq!(spec.routing, ConnectorRouting::ParabolicArc);
        assert_eq!(spec.arc_lift, Some(64.0));
        assert_eq!(spec.dash, Some(vec![8.0, 4.0]));
        assert_eq!(spec.label.as_deref(), Some("skip field #4"));
    }
}
