use crate::anim::{eval_anim, eval_color};
use crate::ir::{AnimatedClipRect, Backdrop, GradientStop};
use vello::Scene;
use vello::kurbo::{Affine, BezPath, Circle, Point, Rect, Stroke};
use vello::peniko::{ColorStop, Fill, Gradient};

pub fn draw_backdrops(
    scene: &mut Scene,
    backdrops: &[Backdrop],
    width: f64,
    height: f64,
    frame: f64,
    fps: f64,
) {
    let canvas_rect = Rect::new(0.0, 0.0, width, height);

    for bg in backdrops {
        match bg {
            Backdrop::Solid {
                color,
                opacity,
                clip_rect,
            } => {
                let op = eval_anim(opacity, frame, fps).clamp(0.0, 1.0) as f32;
                if op <= 1e-4 {
                    continue;
                }
                let clipped = push_optional_clip(scene, clip_rect.as_ref(), width, height, frame, fps);
                let col = eval_color(color, frame, op);
                scene.fill(Fill::NonZero, Affine::IDENTITY, col, None, &canvas_rect);
                if clipped {
                    scene.pop_layer();
                }
            }
            Backdrop::LinearGradient {
                start,
                end,
                stops,
                opacity,
                clip_rect,
            } => {
                let op = eval_anim(opacity, frame, fps).clamp(0.0, 1.0) as f32;
                if op <= 1e-4 || stops.is_empty() {
                    continue;
                }
                let clipped = push_optional_clip(scene, clip_rect.as_ref(), width, height, frame, fps);
                let p0 = Point::new(start[0] * width, start[1] * height);
                let p1 = Point::new(end[0] * width, end[1] * height);
                let grad = build_linear_gradient(p0, p1, stops, frame, op);
                scene.fill(Fill::NonZero, Affine::IDENTITY, &grad, None, &canvas_rect);
                if clipped {
                    scene.pop_layer();
                }
            }
            Backdrop::RadialGradient {
                center,
                radius,
                stops,
                opacity,
                clip_rect,
            } => {
                let op = eval_anim(opacity, frame, fps).clamp(0.0, 1.0) as f32;
                if op <= 1e-4 || stops.is_empty() {
                    continue;
                }
                let clipped = push_optional_clip(scene, clip_rect.as_ref(), width, height, frame, fps);
                let c = Point::new(center[0] * width, center[1] * height);
                let r = (*radius * width.max(height)).max(1.0) as f32;
                let color_stops = eval_stops(stops, frame, op);
                let grad = Gradient::new_radial(c, r).with_stops(color_stops.as_slice());
                scene.fill(Fill::NonZero, Affine::IDENTITY, &grad, None, &canvas_rect);
                if clipped {
                    scene.pop_layer();
                }
            }
            Backdrop::DotGrid {
                spacing,
                radius,
                color,
                opacity,
                clip_rect,
            } => {
                let op = eval_anim(opacity, frame, fps).clamp(0.0, 1.0) as f32;
                let step = spacing.max(6.0);
                if op <= 1e-4 {
                    continue;
                }
                let clipped = push_optional_clip(scene, clip_rect.as_ref(), width, height, frame, fps);
                let col = eval_color(color, frame, op);
                let r = radius.max(0.5);
                let mut y = step * 0.5;
                while y < height {
                    let mut x = step * 0.5;
                    while x < width {
                        scene.fill(
                            Fill::NonZero,
                            Affine::IDENTITY,
                            col,
                            None,
                            &Circle::new((x, y), r),
                        );
                        x += step;
                    }
                    y += step;
                }
                if clipped {
                    scene.pop_layer();
                }
            }
            Backdrop::BlueprintGrid {
                minor_spacing,
                major_every,
                minor_color,
                major_color,
                opacity,
                clip_rect,
            } => {
                let op = eval_anim(opacity, frame, fps).clamp(0.0, 1.0) as f32;
                let step = minor_spacing.max(6.0);
                let major_n = (*major_every).max(1) as usize;
                if op <= 1e-4 {
                    continue;
                }
                let clipped = push_optional_clip(scene, clip_rect.as_ref(), width, height, frame, fps);

                let mut minor_path = BezPath::new();
                let mut major_path = BezPath::new();

                let mut ix = 0usize;
                let mut x = 0.0;
                while x <= width {
                    let target = if ix % major_n == 0 {
                        &mut major_path
                    } else {
                        &mut minor_path
                    };
                    target.move_to((x, 0.0));
                    target.line_to((x, height));
                    x += step;
                    ix += 1;
                }

                let mut iy = 0usize;
                let mut y = 0.0;
                while y <= height {
                    let target = if iy % major_n == 0 {
                        &mut major_path
                    } else {
                        &mut minor_path
                    };
                    target.move_to((0.0, y));
                    target.line_to((width, y));
                    y += step;
                    iy += 1;
                }

                let c_minor = eval_color(minor_color, frame, op);
                let c_major = eval_color(major_color, frame, op);
                scene.stroke(&Stroke::new(1.0), Affine::IDENTITY, c_minor, None, &minor_path);
                scene.stroke(&Stroke::new(1.5), Affine::IDENTITY, c_major, None, &major_path);

                if clipped {
                    scene.pop_layer();
                }
            }
            Backdrop::MathGrid {
                spacing,
                subdivisions,
                grid_color,
                sub_grid_color,
                axis_color,
                show_axes,
                origin,
                opacity,
                clip_rect,
            } => {
                let op = eval_anim(opacity, frame, fps).clamp(0.0, 1.0) as f32;
                let step = spacing.max(12.0);
                if op <= 1e-4 {
                    continue;
                }
                let clipped = push_optional_clip(scene, clip_rect.as_ref(), width, height, frame, fps);
                let org = origin.unwrap_or([0.5, 0.5]);
                let ox = org[0] * width;
                let oy = org[1] * height;

                let sub_div = (*subdivisions).max(1);
                if let Some(sub_col_track) = sub_grid_color
                    && sub_div > 1
                {
                    let sub_step = step / (sub_div as f64);
                    let mut sub_path = BezPath::new();
                    let start_x = ox - ((ox / sub_step).ceil() * sub_step);
                    let mut x = start_x;
                    while x <= width {
                        sub_path.move_to((x, 0.0));
                        sub_path.line_to((x, height));
                        x += sub_step;
                    }
                    let start_y = oy - ((oy / sub_step).ceil() * sub_step);
                    let mut y = start_y;
                    while y <= height {
                        sub_path.move_to((0.0, y));
                        sub_path.line_to((width, y));
                        y += sub_step;
                    }
                    let c_sub = eval_color(sub_col_track, frame, op);
                    scene.stroke(&Stroke::new(0.75), Affine::IDENTITY, c_sub, None, &sub_path);
                }

                let mut major_path = BezPath::new();
                let start_x = ox - ((ox / step).ceil() * step);
                let mut x = start_x;
                while x <= width {
                    major_path.move_to((x, 0.0));
                    major_path.line_to((x, height));
                    x += step;
                }
                let start_y = oy - ((oy / step).ceil() * step);
                let mut y = start_y;
                while y <= height {
                    major_path.move_to((0.0, y));
                    major_path.line_to((width, y));
                    y += step;
                }
                let c_grid = eval_color(grid_color, frame, op);
                scene.stroke(&Stroke::new(1.1), Affine::IDENTITY, c_grid, None, &major_path);

                if *show_axes {
                    let mut axes = BezPath::new();
                    axes.move_to((0.0, oy));
                    axes.line_to((width, oy));
                    axes.move_to((ox, 0.0));
                    axes.line_to((ox, height));
                    let c_axis = axis_color
                        .as_ref()
                        .map(|t| eval_color(t, frame, op))
                        .unwrap_or(c_grid);
                    scene.stroke(&Stroke::new(1.8), Affine::IDENTITY, c_axis, None, &axes);
                }

                if clipped {
                    scene.pop_layer();
                }
            }
            Backdrop::SplitStage {
                split_x,
                left_color,
                right_color,
                divider_color,
                divider_width,
            } => {
                let sx = eval_anim(split_x, frame, fps).clamp(0.0, 1.0) * width;
                if sx > 0.5 {
                    let left_rect = Rect::new(0.0, 0.0, sx, height);
                    scene.fill(
                        Fill::NonZero,
                        Affine::IDENTITY,
                        eval_color(left_color, frame, 1.0),
                        None,
                        &left_rect,
                    );
                }
                if sx < width - 0.5 {
                    let right_rect = Rect::new(sx, 0.0, width, height);
                    scene.fill(
                        Fill::NonZero,
                        Affine::IDENTITY,
                        eval_color(right_color, frame, 1.0),
                        None,
                        &right_rect,
                    );
                }
                if let Some(div_col) = divider_color
                    && *divider_width > 0.0
                    && sx > 1.0
                    && sx < width - 1.0
                {
                    let div_rect = Rect::new(
                        sx - divider_width * 0.5,
                        0.0,
                        sx + divider_width * 0.5,
                        height,
                    );
                    scene.fill(
                        Fill::NonZero,
                        Affine::IDENTITY,
                        eval_color(div_col, frame, 1.0),
                        None,
                        &div_rect,
                    );
                }
            }
        }
    }
}

pub fn eval_stops(stops: &[GradientStop], frame: f64, alpha_mul: f32) -> Vec<ColorStop> {
    stops
        .iter()
        .map(|s| {
            let c = eval_color(&s.color, frame, alpha_mul);
            ColorStop::from((s.offset, c))
        })
        .collect()
}

pub fn build_linear_gradient(
    start: Point,
    end: Point,
    stops: &[GradientStop],
    frame: f64,
    alpha_mul: f32,
) -> Gradient {
    let color_stops = eval_stops(stops, frame, alpha_mul);
    Gradient::new_linear(start, end).with_stops(color_stops.as_slice())
}

fn push_optional_clip(
    scene: &mut Scene,
    clip_rect: Option<&AnimatedClipRect>,
    width: f64,
    height: f64,
    frame: f64,
    fps: f64,
) -> bool {
    let Some(cr) = clip_rect else {
        return false;
    };
    let mut x = eval_anim(&cr.x, frame, fps);
    let mut y = eval_anim(&cr.y, frame, fps);
    let mut w = eval_anim(&cr.width, frame, fps);
    let mut h = eval_anim(&cr.height, frame, fps);
    if cr.normalized {
        x *= width;
        y *= height;
        w *= width;
        h *= height;
    }
    let rect = Rect::new(x, y, (x + w).max(x), (y + h).max(y));
    scene.push_clip_layer(Fill::NonZero, Affine::IDENTITY, &rect);
    true
}
