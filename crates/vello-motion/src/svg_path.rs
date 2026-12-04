use vello::kurbo::{
    BezPath, ParamCurve, ParamCurveArclen, ParamCurveDeriv, PathSeg, Point, Vec2,
};

/// Parse a subset of SVG path data (`M/L/H/V/C/S/Q/T/Z`, absolute & relative) into a `kurbo::BezPath`.
pub fn parse_svg_path(d: &str) -> BezPath {
    let mut path = BezPath::new();
    let bytes = d.as_bytes();
    let len = bytes.len();
    let mut i = 0;

    let mut cur = Point::ZERO;
    let mut subpath_start = Point::ZERO;
    let mut last_ctrl_cubic: Option<Point> = None;
    let mut last_ctrl_quad: Option<Point> = None;
    let mut cmd: Option<u8> = None;

    let skip_sep = |idx: &mut usize| {
        while *idx < len {
            let b = bytes[*idx];
            if b.is_ascii_whitespace() || b == b',' {
                *idx += 1;
            } else {
                break;
            }
        }
    };

    let parse_num = |idx: &mut usize| -> Option<f64> {
        skip_sep(idx);
        let start = *idx;
        if *idx < len && (bytes[*idx] == b'+' || bytes[*idx] == b'-') {
            *idx += 1;
        }
        let mut saw_digit = false;
        while *idx < len && bytes[*idx].is_ascii_digit() {
            saw_digit = true;
            *idx += 1;
        }
        if *idx < len && bytes[*idx] == b'.' {
            *idx += 1;
            while *idx < len && bytes[*idx].is_ascii_digit() {
                saw_digit = true;
                *idx += 1;
            }
        }
        if !saw_digit {
            *idx = start;
            return None;
        }
        if *idx < len && (bytes[*idx] == b'e' || bytes[*idx] == b'E') {
            let exp_start = *idx;
            *idx += 1;
            if *idx < len && (bytes[*idx] == b'+' || bytes[*idx] == b'-') {
                *idx += 1;
            }
            let mut exp_digits = false;
            while *idx < len && bytes[*idx].is_ascii_digit() {
                exp_digits = true;
                *idx += 1;
            }
            if !exp_digits {
                *idx = exp_start;
            }
        }
        d[start..*idx].parse::<f64>().ok()
    };

    while i < len {
        skip_sep(&mut i);
        if i >= len {
            break;
        }
        let b = bytes[i];
        if b.is_ascii_alphabetic() {
            cmd = Some(b);
            i += 1;
        }
        let Some(c) = cmd else {
            break;
        };

        match c {
            b'M' | b'm' => {
                let (Some(x), Some(y)) = (parse_num(&mut i), parse_num(&mut i)) else {
                    break;
                };
                let p = if c == b'm' {
                    Point::new(cur.x + x, cur.y + y)
                } else {
                    Point::new(x, y)
                };
                path.move_to(p);
                cur = p;
                subpath_start = p;
                last_ctrl_cubic = None;
                last_ctrl_quad = None;
                // Subsequent coordinate pairs after M/m are treated as L/l
                cmd = Some(if c == b'm' { b'l' } else { b'L' });
            }
            b'L' | b'l' => {
                let (Some(x), Some(y)) = (parse_num(&mut i), parse_num(&mut i)) else {
                    break;
                };
                let p = if c == b'l' {
                    Point::new(cur.x + x, cur.y + y)
                } else {
                    Point::new(x, y)
                };
                path.line_to(p);
                cur = p;
                last_ctrl_cubic = None;
                last_ctrl_quad = None;
            }
            b'H' | b'h' => {
                let Some(x) = parse_num(&mut i) else {
                    break;
                };
                let p = if c == b'h' {
                    Point::new(cur.x + x, cur.y)
                } else {
                    Point::new(x, cur.y)
                };
                path.line_to(p);
                cur = p;
                last_ctrl_cubic = None;
                last_ctrl_quad = None;
            }
            b'V' | b'v' => {
                let Some(y) = parse_num(&mut i) else {
                    break;
                };
                let p = if c == b'v' {
                    Point::new(cur.x, cur.y + y)
                } else {
                    Point::new(cur.x, y)
                };
                path.line_to(p);
                cur = p;
                last_ctrl_cubic = None;
                last_ctrl_quad = None;
            }
            b'C' | b'c' => {
                let (Some(x1), Some(y1), Some(x2), Some(y2), Some(x), Some(y)) = (
                    parse_num(&mut i),
                    parse_num(&mut i),
                    parse_num(&mut i),
                    parse_num(&mut i),
                    parse_num(&mut i),
                    parse_num(&mut i),
                ) else {
                    break;
                };
                let (p1, p2, p) = if c == b'c' {
                    (
                        Point::new(cur.x + x1, cur.y + y1),
                        Point::new(cur.x + x2, cur.y + y2),
                        Point::new(cur.x + x, cur.y + y),
                    )
                } else {
                    (Point::new(x1, y1), Point::new(x2, y2), Point::new(x, y))
                };
                path.curve_to(p1, p2, p);
                cur = p;
                last_ctrl_cubic = Some(p2);
                last_ctrl_quad = None;
            }
            b'S' | b's' => {
                let (Some(x2), Some(y2), Some(x), Some(y)) = (
                    parse_num(&mut i),
                    parse_num(&mut i),
                    parse_num(&mut i),
                    parse_num(&mut i),
                ) else {
                    break;
                };
                let p1 = match last_ctrl_cubic {
                    Some(prev) => Point::new(2.0 * cur.x - prev.x, 2.0 * cur.y - prev.y),
                    None => cur,
                };
                let (p2, p) = if c == b's' {
                    (
                        Point::new(cur.x + x2, cur.y + y2),
                        Point::new(cur.x + x, cur.y + y),
                    )
                } else {
                    (Point::new(x2, y2), Point::new(x, y))
                };
                path.curve_to(p1, p2, p);
                cur = p;
                last_ctrl_cubic = Some(p2);
                last_ctrl_quad = None;
            }
            b'Q' | b'q' => {
                let (Some(x1), Some(y1), Some(x), Some(y)) = (
                    parse_num(&mut i),
                    parse_num(&mut i),
                    parse_num(&mut i),
                    parse_num(&mut i),
                ) else {
                    break;
                };
                let (p1, p) = if c == b'q' {
                    (
                        Point::new(cur.x + x1, cur.y + y1),
                        Point::new(cur.x + x, cur.y + y),
                    )
                } else {
                    (Point::new(x1, y1), Point::new(x, y))
                };
                path.quad_to(p1, p);
                cur = p;
                last_ctrl_quad = Some(p1);
                last_ctrl_cubic = None;
            }
            b'T' | b't' => {
                let (Some(x), Some(y)) = (parse_num(&mut i), parse_num(&mut i)) else {
                    break;
                };
                let p1 = match last_ctrl_quad {
                    Some(prev) => Point::new(2.0 * cur.x - prev.x, 2.0 * cur.y - prev.y),
                    None => cur,
                };
                let p = if c == b't' {
                    Point::new(cur.x + x, cur.y + y)
                } else {
                    Point::new(x, y)
                };
                path.quad_to(p1, p);
                cur = p;
                last_ctrl_quad = Some(p1);
                last_ctrl_cubic = None;
            }
            b'Z' | b'z' => {
                path.close_path();
                cur = subpath_start;
                last_ctrl_cubic = None;
                last_ctrl_quad = None;
                cmd = None;
            }
            _ => {
                cmd = None;
            }
        }
    }

    path
}

pub struct TrimmedPath {
    pub path: BezPath,
    pub start_tip: Option<(Point, Vec2)>,
    pub end_tip: Option<(Point, Vec2)>,
}

/// Extract an arc-length parameterized sub-path for `[trim_start, trim_end]` in `[0, 1]`,
/// along with start/end tip positions and unit tangent vectors for vector arrowheads.
pub fn trim_bez_path(src: &BezPath, trim_start: f64, trim_end: f64) -> TrimmedPath {
    let ts = trim_start.clamp(0.0, 1.0);
    let te = trim_end.clamp(0.0, 1.0);
    if te <= ts + 1e-6 {
        return TrimmedPath {
            path: BezPath::new(),
            start_tip: None,
            end_tip: None,
        };
    }

    let segs: Vec<PathSeg> = src.segments().collect();
    if segs.is_empty() {
        return TrimmedPath {
            path: BezPath::new(),
            start_tip: None,
            end_tip: None,
        };
    }

    let mut lengths = Vec::with_capacity(segs.len());
    let mut total_len = 0.0_f64;
    for seg in &segs {
        let l = seg.arclen(1e-3);
        lengths.push(l);
        total_len += l;
    }

    if total_len < 1e-6 {
        return TrimmedPath {
            path: src.clone(),
            start_tip: None,
            end_tip: None,
        };
    }

    let target_start = ts * total_len;
    let target_end = te * total_len;

    let mut out = BezPath::new();
    let mut acc = 0.0_f64;
    let mut started = false;
    let mut last_end: Option<Point> = None;
    let mut start_tip: Option<(Point, Vec2)> = None;
    let mut end_tip: Option<(Point, Vec2)> = None;

    for (seg, seg_len) in segs.iter().zip(lengths.iter().copied()) {
        let seg_start = acc;
        let seg_end = acc + seg_len;
        acc = seg_end;

        if seg_len < 1e-9 || seg_end <= target_start || seg_start >= target_end {
            continue;
        }

        let u0 = ((target_start - seg_start) / seg_len).clamp(0.0, 1.0);
        let u1 = ((target_end - seg_start) / seg_len).clamp(0.0, 1.0);
        let sub = seg.subsegment(u0..u1);

        let p0 = sub.eval(0.0);
        let p1 = sub.eval(1.0);

        if !started || last_end.map(|lp| lp.distance(p0) > 1e-3).unwrap_or(true) {
            out.move_to(p0);
            started = true;
        }

        match sub {
            PathSeg::Line(l) => out.line_to(l.p1),
            PathSeg::Quad(q) => out.quad_to(q.p1, q.p2),
            PathSeg::Cubic(c) => out.curve_to(c.p1, c.p2, c.p3),
        }

        if start_tip.is_none() {
            let tan = seg_tangent(&sub, 0.0);
            if tan.hypot() > 1e-6 {
                start_tip = Some((p0, tan.normalize()));
            }
        }
        let end_tan = seg_tangent(&sub, 1.0);
        if end_tan.hypot() > 1e-6 {
            end_tip = Some((p1, end_tan.normalize()));
        }
        last_end = Some(p1);
    }

    TrimmedPath {
        path: out,
        start_tip,
        end_tip,
    }
}

fn seg_tangent(seg: &PathSeg, t: f64) -> Vec2 {
    let d = match *seg {
        PathSeg::Line(l) => l.p1 - l.p0,
        PathSeg::Quad(q) => q.deriv().eval(t).to_vec2(),
        PathSeg::Cubic(c) => c.deriv().eval(t).to_vec2(),
    };
    if d.hypot() > 1e-6 {
        d
    } else {
        // Fallback chord for degenerate zero-length handle endpoints
        seg.eval(1.0) - seg.eval(0.0)
    }
}

/// Build a crisp filled triangular arrowhead at `tip` pointing along unit vector `dir`.
pub fn build_arrowhead(tip: Point, dir: Vec2, size: f64) -> BezPath {
    let u = if dir.hypot() > 1e-6 {
        dir.normalize()
    } else {
        Vec2::new(1.0, 0.0)
    };
    let n = Vec2::new(-u.y, u.x);
    let back = tip - u * size;
    let wing = size * 0.48;
    let notch = tip - u * (size * 0.78);

    let mut arrow = BezPath::new();
    arrow.move_to(tip);
    arrow.line_to(back + n * wing);
    arrow.line_to(notch);
    arrow.line_to(back - n * wing);
    arrow.close_path();
    arrow
}
