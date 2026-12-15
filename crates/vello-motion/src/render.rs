use crate::anim::{eval_anim, eval_color, eval_color_rgba};
use crate::assets::AssetLibrary;
use crate::backdrop::{build_linear_gradient, draw_backdrops};
use crate::diagram::{ConnectorSpec, DiagramGraphSpec, NodeRect, layout_diagram, route_connector};
use crate::fonts::FontLibrary;
use crate::ir::{
    DropShadow, FontWeight, ImageFit, LineCapKind, LineJoinKind, LinearGradientSpec, Node,
    NodeKind, SceneIr, TextAlign,
};
use crate::layout::{LayoutBox, compute_scene_layout_with_assets, format_text_content};
use crate::svg_path::{build_arrowhead, parse_svg_path, trim_bez_path};
use crate::timeline::StaticBackdropCache;
use anyhow::Result;
use vello::Scene;
use vello::kurbo::{Affine, BezPath, Cap, Circle, Join, Point, Rect, RoundedRect, Stroke};
use vello::peniko::{BlendMode, Color, Fill, Gradient, ImageBrush, ImageQuality};

/// Build a complete `vello::Scene` for a single `frame` of `scene_ir`.
pub fn build_frame_scene(
    scene_ir: &SceneIr,
    fonts: &mut FontLibrary,
    frame: u32,
    scene: &mut Scene,
) -> Result<Color> {
    scene.reset();
    append_frame_scene(scene_ir, fonts, frame, scene, None, None, 1.0, None)
}

/// Append a rendered scene slice into `scene` (supporting multi-scene crossfade/wipe transitions
/// and `StaticBackdropCache` GPU fragment reuse).
#[allow(clippy::too_many_arguments)]
pub fn append_frame_scene(
    scene_ir: &SceneIr,
    fonts: &mut FontLibrary,
    frame: u32,
    scene: &mut Scene,
    cache_key: Option<&str>,
    backdrop_cache: Option<&mut StaticBackdropCache>,
    slice_alpha: f32,
    clip_x_norm: Option<[f32; 2]>,
) -> Result<Color> {
    append_frame_scene_with_assets(
        scene_ir,
        fonts,
        None,
        frame,
        scene,
        cache_key,
        backdrop_cache,
        slice_alpha,
        clip_x_norm,
    )
}

/// Append a rendered scene slice into `scene` with raster `AssetLibrary` support for `Image` nodes.
#[allow(clippy::too_many_arguments)]
pub fn append_frame_scene_with_assets(
    scene_ir: &SceneIr,
    fonts: &mut FontLibrary,
    mut assets: Option<&mut AssetLibrary>,
    frame: u32,
    scene: &mut Scene,
    cache_key: Option<&str>,
    backdrop_cache: Option<&mut StaticBackdropCache>,
    slice_alpha: f32,
    clip_x_norm: Option<[f32; 2]>,
) -> Result<Color> {
    let f = frame as f64;
    let fps = scene_ir.canvas.fps.max(1) as f64;
    let width = scene_ir.canvas.width as f64;
    let height = scene_ir.canvas.height as f64;
    let base_color = eval_color(&scene_ir.canvas.bg_color, f, 1.0);

    let full_rect = Rect::new(0.0, 0.0, width, height);
    let mut pushed_layers = 0usize;

    if let Some([x0, x1]) = clip_x_norm {
        let clip_rect = Rect::new(
            (x0 as f64).clamp(0.0, 1.0) * width,
            0.0,
            (x1 as f64).clamp(0.0, 1.0) * width,
            height,
        );
        scene.push_clip_layer(Fill::NonZero, Affine::IDENTITY, &clip_rect);
        pushed_layers += 1;
    }

    if slice_alpha < 0.999 {
        scene.push_layer(
            Fill::NonZero,
            BlendMode::default(),
            slice_alpha.clamp(0.0, 1.0),
            Affine::IDENTITY,
            &full_rect,
        );
        pushed_layers += 1;
    }

    // 1. Procedural vector backdrops (reusing cached static vello::Scene fragment when possible!)
    let mut used_cache = false;
    if let (Some(key), Some(cache)) = (cache_key, backdrop_cache) {
        used_cache = cache.append_cached_backdrops(key, scene_ir, scene)?;
    }
    if !used_cache {
        draw_backdrops(scene, &scene_ir.backdrops, width, height, f, fps);
    }

    // 2. CSS Flexbox/Grid layout pass via Taffy
    let boxes = compute_scene_layout_with_assets(scene_ir, fonts, assets.as_deref_mut(), f)?;

    // 2b. Collect named NodeRects for port-attached <Connector> nodes
    let mut named_rects: Vec<NodeRect> = Vec::new();
    let mut id_cursor = 0usize;
    for node in &scene_ir.nodes {
        collect_named_rects(node, &boxes, &mut id_cursor, &mut named_rects);
    }

    // 3. Render node hierarchy in preorder
    let mut cursor = 0usize;
    for node in &scene_ir.nodes {
        render_node(
            scene,
            fonts,
            assets.as_deref_mut(),
            node,
            &boxes,
            &named_rects,
            &mut cursor,
            Affine::IDENTITY,
            1.0,
            frame,
            f,
            fps,
        )?;
    }

    for _ in 0..pushed_layers {
        scene.pop_layer();
    }

    Ok(base_color)
}

fn collect_named_rects(
    node: &Node,
    boxes: &[LayoutBox],
    cursor: &mut usize,
    out: &mut Vec<NodeRect>,
) {
    let idx = *cursor;
    *cursor += 1;
    if let Some(id) = &node.id
        && let Some(b) = boxes.get(idx)
    {
        out.push(NodeRect::new(id.clone(), b.x, b.y, b.width, b.height));
    }
    for child in node.children() {
        collect_named_rects(child, boxes, cursor, out);
    }
}

fn count_subtree(node: &Node) -> usize {
    1 + node.children().iter().map(count_subtree).sum::<usize>()
}

#[allow(clippy::too_many_arguments)]
fn render_node(
    scene: &mut Scene,
    fonts: &mut FontLibrary,
    mut assets: Option<&mut AssetLibrary>,
    node: &Node,
    boxes: &[LayoutBox],
    named_rects: &[NodeRect],
    cursor: &mut usize,
    parent_xform: Affine,
    parent_alpha: f32,
    frame_u32: u32,
    frame: f64,
    fps: f64,
) -> Result<()> {
    let idx = *cursor;
    let layout = boxes[idx];

    // Visibility range culling
    if let Some([start, end]) = node.visible_range
        && (frame_u32 < start || frame_u32 >= end)
    {
        *cursor += count_subtree(node);
        return Ok(());
    }

    let local_op = eval_anim(&node.opacity, frame, fps).clamp(0.0, 1.0) as f32;
    let alpha = (parent_alpha * local_op).clamp(0.0, 1.0);
    if alpha <= 1e-4 {
        *cursor += count_subtree(node);
        return Ok(());
    }

    *cursor += 1;

    // Compose animated transform around node anchor
    let tx = eval_anim(&node.transform.translate_x, frame, fps);
    let ty = eval_anim(&node.transform.translate_y, frame, fps);
    let base_scale = eval_anim(&node.transform.scale, frame, fps);
    let sx = node
        .transform
        .scale_x
        .as_ref()
        .map(|v| eval_anim(v, frame, fps))
        .unwrap_or(base_scale);
    let sy = node
        .transform
        .scale_y
        .as_ref()
        .map(|v| eval_anim(v, frame, fps))
        .unwrap_or(base_scale);
    let rot_rad = eval_anim(&node.transform.rotation_deg, frame, fps).to_radians();

    let ax = layout.x + node.transform.anchor[0] * layout.width;
    let ay = layout.y + node.transform.anchor[1] * layout.height;

    let local_xform = Affine::translate((tx, ty))
        * Affine::translate((ax, ay))
        * Affine::rotate(rot_rad)
        * Affine::scale_non_uniform(sx, sy)
        * Affine::translate((-ax, -ay));
    let xform = parent_xform * local_xform;

    let rect = Rect::new(
        layout.x,
        layout.y,
        layout.x + layout.width,
        layout.y + layout.height,
    );

    match &node.kind {
        NodeKind::FlexBox {
            fill,
            gradient,
            stroke,
            stroke_width,
            border_radius,
            shadow,
            children,
        } => {
            draw_box_chrome(
                scene,
                xform,
                rect,
                *border_radius,
                fill.as_ref(),
                gradient.as_ref(),
                stroke.as_ref(),
                *stroke_width,
                &[],
                shadow.as_ref(),
                frame,
                alpha,
            );
            let clipped = if node.clip_overflow {
                let clip_shape = RoundedRect::from_rect(rect, *border_radius);
                scene.push_clip_layer(Fill::NonZero, xform, &clip_shape);
                true
            } else {
                false
            };
            for child in children {
                render_node(
                    scene,
                    fonts,
                    assets.as_deref_mut(),
                    child,
                    boxes,
                    named_rects,
                    cursor,
                    xform,
                    alpha,
                    frame_u32,
                    frame,
                    fps,
                )?;
            }
            if clipped {
                scene.pop_layer();
            }
        }
        NodeKind::Rect {
            fill,
            gradient,
            stroke,
            stroke_width,
            border_radius,
            dash_array,
            shadow,
            children,
        } => {
            draw_box_chrome(
                scene,
                xform,
                rect,
                *border_radius,
                fill.as_ref(),
                gradient.as_ref(),
                stroke.as_ref(),
                *stroke_width,
                dash_array,
                shadow.as_ref(),
                frame,
                alpha,
            );
            let clipped = if node.clip_overflow {
                let clip_shape = RoundedRect::from_rect(rect, *border_radius);
                scene.push_clip_layer(Fill::NonZero, xform, &clip_shape);
                true
            } else {
                false
            };
            for child in children {
                render_node(
                    scene,
                    fonts,
                    assets.as_deref_mut(),
                    child,
                    boxes,
                    named_rects,
                    cursor,
                    xform,
                    alpha,
                    frame_u32,
                    frame,
                    fps,
                )?;
            }
            if clipped {
                scene.pop_layer();
            }
        }
        NodeKind::Text {
            text,
            counter,
            font_family,
            font_weight,
            italic,
            font_size,
            line_height,
            letter_spacing,
            color,
            align,
            reveal,
        } => {
            let resolved = format_text_content(text, counter.as_ref(), frame, fps);
            if resolved.is_empty() {
                return Ok(());
            }
            let lh = line_height.unwrap_or(1.25);
            let wrap_w = if layout.width > 0.5 {
                Some(layout.width + 1.0)
            } else {
                None
            };
            let (loaded, shaped) = fonts.shape_text(
                &resolved,
                font_family,
                *font_weight,
                *italic,
                *font_size,
                lh,
                *letter_spacing,
                *align,
                wrap_w,
            )?;

            let reveal_frac = reveal
                .as_ref()
                .map(|r| eval_anim(r, frame, fps).clamp(0.0, 1.0))
                .unwrap_or(1.0);
            if reveal_frac <= 1e-4 {
                return Ok(());
            }

            let clipped = if reveal_frac < 0.999 {
                let clip_r = Rect::new(
                    layout.x - 4.0,
                    layout.y - 8.0,
                    layout.x + layout.width.max(shaped.width) * reveal_frac + 4.0,
                    layout.y + layout.height.max(shaped.height) + 12.0,
                );
                scene.push_clip_layer(Fill::NonZero, xform, &clip_r);
                true
            } else {
                false
            };

            let col = eval_color(color, frame, alpha);
            let text_xform = xform * Affine::translate((layout.x, layout.y));
            for line in shaped.lines {
                scene
                    .draw_glyphs(&loaded.data)
                    .font_size(*font_size as f32)
                    .transform(text_xform)
                    .brush(col)
                    .hint(false)
                    .draw(Fill::NonZero, line.glyphs.into_iter());
            }

            if clipped {
                scene.pop_layer();
            }
        }
        NodeKind::HighlighterSpan {
            text,
            font_family,
            font_weight,
            italic,
            font_size,
            text_color,
            highlight_color,
            progress,
            pad_x,
            pad_y,
            skew_deg,
            border_radius,
        } => {
            let (loaded, shaped) = fonts.shape_text(
                text,
                font_family,
                *font_weight,
                *italic,
                *font_size,
                1.2,
                0.0,
                crate::ir::TextAlign::Left,
                None,
            )?;
            let p = eval_anim(progress, frame, fps).clamp(0.0, 1.0);
            if p > 1e-3 {
                let total_w = shaped.width + pad_x * 2.0;
                let total_h = shaped.height + pad_y * 2.0;
                let hl_w = total_w * p;
                let hl_rect = RoundedRect::from_rect(
                    Rect::new(
                        layout.x,
                        layout.y + total_h * 0.08,
                        layout.x + hl_w,
                        layout.y + total_h * 0.94,
                    ),
                    *border_radius,
                );
                let skew_x = skew_deg.to_radians().tan();
                let cy = layout.y + total_h * 0.5;
                let skew_xform = xform
                    * Affine::translate((layout.x, cy))
                    * Affine::new([1.0, 0.0, skew_x, 1.0, 0.0, 0.0])
                    * Affine::translate((-layout.x, -cy));
                let hl_col = eval_color(highlight_color, frame, alpha);
                scene.fill(Fill::NonZero, skew_xform, hl_col, None, &hl_rect);
            }

            let tcol = eval_color(text_color, frame, alpha);
            let text_xform = xform * Affine::translate((layout.x + pad_x, layout.y + pad_y));
            for line in shaped.lines {
                scene
                    .draw_glyphs(&loaded.data)
                    .font_size(*font_size as f32)
                    .transform(text_xform)
                    .brush(tcol)
                    .hint(false)
                    .draw(Fill::NonZero, line.glyphs.into_iter());
            }
        }
        NodeKind::ByteStrip {
            cells,
            cell_height,
            cell_width,
            cell_gap,
            group_gap,
            border_radius,
            font_size,
            sublabel_size,
            font_family,
            collapse_cut,
            show_cut_slash,
            show_dividers,
            divider_color,
            sublabel_color,
        } => {
            let collapse = eval_anim(collapse_cut, frame, fps).clamp(0.0, 1.0);
            let mut cur_x = layout.x;
            let mut prev_visible = false;
            let mut pending_gap = 0.0_f64;
            let mut pending_is_group = false;

            let div_col = divider_color
                .as_ref()
                .map(|c| eval_color(c, frame, alpha))
                .unwrap_or_else(|| Color::new([0.55, 0.65, 0.78, 0.45 * alpha]));
            let sub_col_default = sublabel_color
                .as_ref()
                .map(|c| eval_color(c, frame, alpha))
                .unwrap_or_else(|| Color::new([0.62, 0.69, 0.78, 0.90 * alpha]));

            for cell in cells {
                let cut_v = eval_anim(&cell.cut, frame, fps).clamp(0.0, 1.0);
                let hl_v = eval_anim(&cell.highlight, frame, fps).clamp(0.0, 1.0);
                let shrink = 1.0 - (cut_v * collapse);
                let w = (*cell_width * cell.width_units) * shrink;

                if w <= 0.5 {
                    if cell.group_gap_after && prev_visible {
                        pending_gap = pending_gap.max(*group_gap);
                        pending_is_group = true;
                    }
                    continue;
                }

                if prev_visible {
                    if *show_dividers && pending_is_group && pending_gap >= *cell_gap + 4.0 {
                        let dx = cur_x + pending_gap * 0.5;
                        let mut div = BezPath::new();
                        div.move_to((dx, layout.y + 6.0));
                        div.line_to((dx, layout.y + *cell_height - 6.0));
                        scene.stroke(&Stroke::new(2.0), xform, div_col, None, &div);
                    }
                    cur_x += pending_gap;
                }

                let cell_alpha = alpha * (1.0 - 0.62 * (cut_v as f32) * (1.0 - 0.5 * collapse as f32))
                    * (shrink.clamp(0.0, 1.0) as f32).powf(0.45);
                let lift_y = -5.0 * hl_v;
                let cell_rect = Rect::new(
                    cur_x,
                    layout.y + lift_y,
                    cur_x + w,
                    layout.y + *cell_height + lift_y,
                );
                let cell_rrect = RoundedRect::from_rect(cell_rect, *border_radius);

                // Glow behind highlighted cell
                if hl_v > 0.02 {
                    let glow_rgba = cell
                        .border_color
                        .as_ref()
                        .map(|c| eval_color_rgba(c, frame))
                        .unwrap_or_else(|| eval_color_rgba(&cell.fill, frame));
                    let glow_col = glow_rgba
                        .with_alpha_mul((0.55 * hl_v as f32) * cell_alpha)
                        .to_peniko();
                    scene.draw_blurred_rounded_rect(
                        xform,
                        cell_rect.inflate(3.0, 3.0),
                        glow_col,
                        *border_radius + 2.0,
                        10.0 * hl_v,
                    );
                }

                // Cell fill
                let fill_col = eval_color(&cell.fill, frame, cell_alpha);
                scene.fill(Fill::NonZero, xform, fill_col, None, &cell_rrect);

                // Cell border
                if let Some(bc) = &cell.border_color {
                    let border_w = 1.5 + 1.5 * hl_v;
                    let bcol = eval_color(bc, frame, cell_alpha);
                    scene.stroke(&Stroke::new(border_w), xform, bcol, None, &cell_rrect);
                } else if hl_v > 0.02 {
                    let bcol = Color::new([1.0, 1.0, 1.0, (0.7 * hl_v as f32) * cell_alpha]);
                    scene.stroke(&Stroke::new(2.0), xform, bcol, None, &cell_rrect);
                }

                // Centered byte label (clipped to shrinking cell width)
                if shrink > 0.25 {
                    let (loaded, glyphs, text_w, cap_h) = fonts.shape_single_line_origin(
                        &cell.label,
                        font_family,
                        FontWeight::Bold,
                        false,
                        *font_size,
                        0.5,
                    )?;
                    let tx = cur_x + (w - text_w) * 0.5;
                    let ty = layout.y + lift_y + (*cell_height + cap_h) * 0.5;
                    let tcol = eval_color(&cell.text_color, frame, cell_alpha);

                    let clip_needed = text_w > w - 4.0;
                    if clip_needed {
                        scene.push_clip_layer(Fill::NonZero, xform, &cell_rrect);
                    }
                    scene
                        .draw_glyphs(&loaded.data)
                        .font_size(*font_size as f32)
                        .transform(xform * Affine::translate((tx, ty)))
                        .brush(tcol)
                        .hint(false)
                        .draw(Fill::NonZero, glyphs.into_iter());
                    if clip_needed {
                        scene.pop_layer();
                    }
                }

                // Crimson sever slash for cut cells
                if *show_cut_slash && cut_v > 0.05 && shrink > 0.15 {
                    let mut slash = BezPath::new();
                    let inset = 6.0;
                    let x0 = cur_x + inset;
                    let y0 = layout.y + *cell_height - inset;
                    let x1 = cur_x + w - inset;
                    let y1 = layout.y + inset;
                    let p = cut_v.min(1.0);
                    slash.move_to((x0, y0));
                    slash.line_to((x0 + (x1 - x0) * p, y0 + (y1 - y0) * p));
                    let slash_col = Color::new([0.96, 0.25, 0.32, (0.95 * alpha) * (shrink as f32)]);
                    scene.stroke(
                        &Stroke::new(3.0).with_caps(Cap::Round),
                        xform,
                        slash_col,
                        None,
                        &slash,
                    );
                }

                // Optional sublabel underneath cell
                if let Some(sub) = &cell.sublabel
                    && shrink > 0.45
                {
                    let (sub_font, sub_glyphs, sub_w, sub_cap) = fonts.shape_single_line_origin(
                        sub,
                        font_family,
                        FontWeight::Medium,
                        false,
                        *sublabel_size,
                        0.4,
                    )?;
                    let sx = cur_x + (w - sub_w) * 0.5;
                    let sy = layout.y + *cell_height + 10.0 + sub_cap;
                    scene
                        .draw_glyphs(&sub_font.data)
                        .font_size(*sublabel_size as f32)
                        .transform(xform * Affine::translate((sx, sy)))
                        .brush(sub_col_default)
                        .hint(false)
                        .draw(Fill::NonZero, sub_glyphs.into_iter());
                }

                cur_x += w;
                prev_visible = true;
                pending_gap = if cell.group_gap_after {
                    *group_gap
                } else {
                    *cell_gap
                };
                pending_is_group = cell.group_gap_after;
            }
        }
        NodeKind::Path {
            d,
            fill,
            stroke,
            stroke_width,
            line_cap,
            line_join,
            dash_array,
            dash_offset,
            trim_start,
            trim_end,
            arrow_start,
            arrow_end,
            arrow_size,
        } => {
            let full_path = parse_svg_path(d);
            let ts = eval_anim(trim_start, frame, fps).clamp(0.0, 1.0);
            let te = eval_anim(trim_end, frame, fps).clamp(0.0, 1.0);
            if te <= ts + 1e-4 {
                return Ok(());
            }

            let trimmed = if ts <= 1e-5 && te >= 1.0 - 1e-5 {
                trim_bez_path(&full_path, 0.0, 1.0)
            } else {
                trim_bez_path(&full_path, ts, te)
            };

            let path_xform = xform * Affine::translate((layout.x, layout.y));

            if let Some(fc) = fill {
                let col = eval_color(fc, frame, alpha);
                scene.fill(Fill::NonZero, path_xform, col, None, &full_path);
            }

            if let Some(sc) = stroke {
                let col = eval_color(sc, frame, alpha);
                let cap = match line_cap {
                    LineCapKind::Round => Cap::Round,
                    LineCapKind::Butt => Cap::Butt,
                    LineCapKind::Square => Cap::Square,
                };
                let join = match line_join {
                    LineJoinKind::Round => Join::Round,
                    LineJoinKind::Miter => Join::Miter,
                    LineJoinKind::Bevel => Join::Bevel,
                };
                let mut st = Stroke::new(*stroke_width).with_caps(cap).with_join(join);
                if !dash_array.is_empty() {
                    let off = eval_anim(dash_offset, frame, fps);
                    st = st.with_dashes(off, dash_array.as_slice());
                }
                scene.stroke(&st, path_xform, col, None, &trimmed.path);

                if *arrow_end
                    && let Some((tip, dir)) = trimmed.end_tip
                {
                    let head = build_arrowhead(tip, dir, *arrow_size);
                    scene.fill(Fill::NonZero, path_xform, col, None, &head);
                }
                if *arrow_start
                    && let Some((tip, dir)) = trimmed.start_tip
                {
                    let head = build_arrowhead(tip, -dir, *arrow_size);
                    scene.fill(Fill::NonZero, path_xform, col, None, &head);
                }
            }
        }
        NodeKind::ProgressBar {
            progress,
            track_color,
            fill_color,
            fill_color_end,
            border_radius,
            glow,
        } => {
            let p = eval_anim(progress, frame, fps).clamp(0.0, 1.0);
            let track_rr = RoundedRect::from_rect(rect, *border_radius);
            let tcol = eval_color(track_color, frame, alpha);
            scene.fill(Fill::NonZero, xform, tcol, None, &track_rr);

            let fw = layout.width * p;
            if fw > 0.5 {
                let fill_rect = Rect::new(layout.x, layout.y, layout.x + fw, layout.y + layout.height);
                let fill_rr = RoundedRect::from_rect(fill_rect, *border_radius);

                if *glow {
                    let glow_col = eval_color_rgba(fill_color_end.as_ref().unwrap_or(fill_color), frame)
                        .with_alpha_mul(0.55 * alpha)
                        .to_peniko();
                    scene.draw_blurred_rounded_rect(
                        xform,
                        fill_rect.inflate(2.0, 3.0),
                        glow_col,
                        *border_radius + 2.0,
                        8.0,
                    );
                }

                if let Some(end_track) = fill_color_end {
                    let c0 = eval_color(fill_color, frame, alpha);
                    let c1 = eval_color(end_track, frame, alpha);
                    let grad = Gradient::new_linear(
                        Point::new(layout.x, layout.y),
                        Point::new(layout.x + layout.width.max(1.0), layout.y),
                    )
                    .with_stops([(0.0_f32, c0), (1.0_f32, c1)].as_slice());
                    scene.fill(Fill::NonZero, xform, &grad, None, &fill_rr);
                } else {
                    let fcol = eval_color(fill_color, frame, alpha);
                    scene.fill(Fill::NonZero, xform, fcol, None, &fill_rr);
                }
            }
        }
        NodeKind::RichText(spec) => {
            crate::viz::draw_rich_text_with_xform(scene, fonts, xform, rect, spec, frame, fps, alpha)?;
        }
        NodeKind::StampSlam(spec) => {
            crate::viz::draw_stamp_slam_with_xform(scene, fonts, xform, rect, spec, frame, fps, alpha)?;
        }
        NodeKind::BitMatrix(spec) => {
            crate::viz::draw_bit_matrix_with_xform(scene, fonts, xform, rect, spec, frame, fps, alpha)?;
        }
        NodeKind::LogPlot(spec) => {
            crate::viz::draw_log_plot_with_xform(scene, fonts, xform, rect, spec, frame, fps, alpha)?;
        }
        NodeKind::Connector(spec) => {
            draw_connector_node(scene, fonts, xform, spec, named_rects, frame, fps, alpha)?;
        }
        NodeKind::Diagram(spec) => {
            draw_diagram_node(scene, fonts, xform, rect, spec, frame, fps, alpha)?;
        }
        NodeKind::Image {
            src,
            fit,
            border_radius,
            stroke,
            stroke_width,
            shadow,
            crop_x,
            crop_y,
            zoom,
            polaroid,
            caption,
            sepia,
            video_start_sec,
            video_speed,
            video_loop,
        } => {
            let Some(lib) = assets.as_deref_mut() else {
                return Ok(());
            };
            let sepia_amt = eval_anim(sepia, frame, fps).clamp(0.0, 1.0) as f32;
            let decoded = if crate::video_clip::is_video_uri(src) {
                let scene_time_sec = frame / fps.max(1.0);
                lib.load_video_frame_sepia(
                    src,
                    scene_time_sec,
                    *video_start_sec,
                    *video_speed,
                    *video_loop,
                    sepia_amt,
                )?
            } else {
                lib.load_image_sepia(src, sepia_amt)?
            };
            let img_data = &decoded.peniko;

            // Optional drop shadow behind outer plate
            if let Some(sh) = shadow {
                let sh_col = eval_color(&sh.color, frame, alpha);
                let sh_rect = Rect::new(
                    rect.x0 + sh.offset_x,
                    rect.y0 + sh.offset_y,
                    rect.x1 + sh.offset_x,
                    rect.y1 + sh.offset_y,
                );
                scene.draw_blurred_rounded_rect(
                    xform,
                    sh_rect,
                    sh_col,
                    *border_radius,
                    sh.blur.max(0.5),
                );
            }

            let inner_rect = if *polaroid {
                let pad_side = (layout.width * 0.055).clamp(8.0, 26.0);
                let pad_bottom = (layout.height * 0.16).clamp(24.0, 68.0);
                let mat_rr = RoundedRect::from_rect(rect, (*border_radius).max(3.0));
                scene.fill(
                    Fill::NonZero,
                    xform,
                    Color::new([0.96, 0.94, 0.89, alpha]),
                    None,
                    &mat_rr,
                );
                scene.stroke(
                    &Stroke::new(1.2),
                    xform,
                    Color::new([0.76, 0.72, 0.64, alpha * 0.75]),
                    None,
                    &mat_rr,
                );
                Rect::new(
                    rect.x0 + pad_side,
                    rect.y0 + pad_side,
                    (rect.x1 - pad_side).max(rect.x0 + 4.0),
                    (rect.y1 - pad_bottom).max(rect.y0 + 4.0),
                )
            } else {
                rect
            };

            let iw = img_data.width.max(1) as f64;
            let ih = img_data.height.max(1) as f64;
            let rw = inner_rect.width().max(1.0);
            let rh = inner_rect.height().max(1.0);
            let z = eval_anim(zoom, frame, fps).max(0.1);
            let cx = eval_anim(crop_x, frame, fps).clamp(0.0, 1.0);
            let cy = eval_anim(crop_y, frame, fps).clamp(0.0, 1.0);

            let (sx, sy) = match fit {
                ImageFit::Cover => {
                    let s = (rw / iw).max(rh / ih) * z;
                    (s, s)
                }
                ImageFit::Contain => {
                    let s = (rw / iw).min(rh / ih) * z;
                    (s, s)
                }
                ImageFit::Fill => ((rw / iw) * z, (rh / ih) * z),
                ImageFit::Native => (z, z),
            };
            let drawn_w = iw * sx;
            let drawn_h = ih * sy;
            let ox = inner_rect.x0 + (rw - drawn_w) * cx;
            let oy = inner_rect.y0 + (rh - drawn_h) * cy;

            let clip_shape = RoundedRect::from_rect(
                inner_rect,
                if *polaroid { 2.0 } else { *border_radius },
            );
            scene.push_clip_layer(Fill::NonZero, xform, &clip_shape);
            let brush = ImageBrush::new(img_data.clone())
                .with_quality(ImageQuality::Medium)
                .multiply_alpha(alpha);
            let img_xform = xform * Affine::translate((ox, oy)) * Affine::scale_non_uniform(sx, sy);
            scene.draw_image(&brush, img_xform);
            scene.pop_layer();

            if let Some(sc) = stroke
                && *stroke_width > 0.0
            {
                let outer_rr = RoundedRect::from_rect(rect, *border_radius);
                scene.stroke(
                    &Stroke::new(*stroke_width),
                    xform,
                    eval_color(sc, frame, alpha),
                    None,
                    &outer_rr,
                );
            }

            if *polaroid
                && let Some(cap_text) = caption
                && !cap_text.trim().is_empty()
            {
                let cap_fs = (layout.width * 0.052).clamp(11.0, 24.0);
                if let Ok((loaded_f, glyphs, tw, cap_h)) = fonts.shape_single_line_origin(
                    cap_text,
                    "serif",
                    FontWeight::Regular,
                    true,
                    cap_fs,
                    0.3,
                ) {
                    let tx = rect.x0 + (rect.width() - tw) * 0.5;
                    let ty = inner_rect.y1 + (rect.y1 - inner_rect.y1 + cap_h) * 0.5;
                    scene
                        .draw_glyphs(&loaded_f.data)
                        .font_size(cap_fs as f32)
                        .transform(xform * Affine::translate((tx, ty)))
                        .brush(Color::new([0.20, 0.17, 0.14, alpha * 0.92]))
                        .hint(false)
                        .draw(Fill::NonZero, glyphs.into_iter());
                }
            }
        }
    }

    Ok(())
}

#[allow(clippy::too_many_arguments)]
fn draw_connector_node(
    scene: &mut Scene,
    fonts: &mut FontLibrary,
    xform: Affine,
    spec: &ConnectorSpec,
    rects: &[NodeRect],
    frame: f64,
    fps: f64,
    alpha: f32,
) -> Result<()> {
    let Some(routed) = route_connector(spec, rects, frame, fps) else {
        return Ok(());
    };
    draw_routed_connector_geom(scene, fonts, xform, spec, &routed, frame, alpha)
}

#[allow(clippy::too_many_arguments)]
fn draw_routed_connector_geom(
    scene: &mut Scene,
    fonts: &mut FontLibrary,
    xform: Affine,
    spec: &ConnectorSpec,
    routed: &crate::diagram::RoutedConnector,
    frame: f64,
    alpha: f32,
) -> Result<()> {
    let col = eval_color(&spec.stroke_color, frame, alpha);
    let mut st = Stroke::new(spec.stroke_width).with_caps(Cap::Round).with_join(Join::Round);
    if let Some(dash) = &spec.dash
        && !dash.is_empty()
    {
        st = st.with_dashes(0.0, dash);
    }
    scene.stroke(&st, xform, col, None, &routed.trimmed.path);

    if let Some(head) = &routed.arrowhead {
        scene.fill(Fill::NonZero, xform, col, None, head);
    }

    if let Some(orb_pt) = routed.orb_pos
        && spec.orb_radius > 0.2
    {
        let orb_track = spec.orb_color.as_ref().unwrap_or(&spec.stroke_color);
        let orb_glow = eval_color_rgba(orb_track, frame).with_alpha_mul(0.55 * alpha).to_peniko();
        let orb_rect = Rect::new(
            orb_pt.x - spec.orb_radius,
            orb_pt.y - spec.orb_radius,
            orb_pt.x + spec.orb_radius,
            orb_pt.y + spec.orb_radius,
        );
        scene.draw_blurred_rounded_rect(xform, orb_rect.inflate(3.0, 3.0), orb_glow, spec.orb_radius + 3.0, 7.0);
        let orb_col = eval_color(orb_track, frame, alpha);
        scene.fill(Fill::NonZero, xform, orb_col, None, &Circle::new(orb_pt, spec.orb_radius));
    }

    if let Some(label) = &spec.label
        && !label.is_empty()
    {
        let font_size = 13.0;
        if let Ok((loaded, shaped)) = fonts.shape_text(
            label,
            "mono",
            FontWeight::Semibold,
            false,
            font_size,
            1.15,
            0.3,
            TextAlign::Center,
            None,
        ) {
            let pw = shaped.width + 18.0;
            let ph = shaped.height + 10.0;
            let pill = Rect::new(
                routed.label_pos.x - pw * 0.5,
                routed.label_pos.y - ph * 0.5,
                routed.label_pos.x + pw * 0.5,
                routed.label_pos.y + ph * 0.5,
            );
            let pill_rr = RoundedRect::from_rect(pill, ph * 0.45);
            let bg = Color::from_rgba8(10, 20, 36, (230.0 * alpha).round() as u8);
            scene.fill(Fill::NonZero, xform, bg, None, &pill_rr);
            scene.stroke(&Stroke::new(1.2), xform, col, None, &pill_rr);
            let tx = pill.x0 + (pill.width() - shaped.width) * 0.5;
            let ty = pill.y0 + (pill.height() - shaped.height) * 0.5;
            let txt_col = Color::from_rgba8(232, 244, 255, (255.0 * alpha).round() as u8);
            for line in shaped.lines {
                scene
                    .draw_glyphs(&loaded.data)
                    .font_size(font_size as f32)
                    .transform(xform * Affine::translate((tx, ty)))
                    .brush(txt_col)
                    .hint(false)
                    .draw(Fill::NonZero, line.glyphs.into_iter());
            }
        }
    }
    Ok(())
}

#[allow(clippy::too_many_arguments)]
fn draw_diagram_node(
    scene: &mut Scene,
    fonts: &mut FontLibrary,
    xform: Affine,
    rect: Rect,
    spec: &DiagramGraphSpec,
    frame: f64,
    fps: f64,
    alpha: f32,
) -> Result<()> {
    let mut positioned = spec.clone();
    positioned.x = rect.x0;
    positioned.y = rect.y0;
    if rect.width() > 1.0 {
        positioned.width = rect.width();
    }
    if rect.height() > 1.0 {
        positioned.height = rect.height();
    }
    let result = layout_diagram(&positioned, frame, fps);

    // 1. Draw connectors first (cleanly behind node cards)
    for (routed, cspec) in result.connectors.iter().zip(result.connector_specs.iter()) {
        draw_routed_connector_geom(scene, fonts, xform, cspec, routed, frame, alpha)?;
    }

    // 2. Draw positioned Sugiyama node cards
    for (nrect, nspec) in result.nodes.iter().zip(positioned.nodes.iter()) {
        let nr = Rect::new(nrect.x, nrect.y, nrect.x + nrect.width, nrect.y + nrect.height);
        let rr = RoundedRect::from_rect(nr, 10.0);

        let fill_col = nspec
            .fill
            .as_ref()
            .map(|c| eval_color(c, frame, alpha))
            .unwrap_or_else(|| Color::from_rgba8(12, 28, 48, (238.0 * alpha).round() as u8));
        let stroke_col = nspec
            .stroke
            .as_ref()
            .or(nspec.accent.as_ref())
            .map(|c| eval_color(c, frame, alpha))
            .unwrap_or_else(|| Color::from_rgba8(93, 217, 240, (220.0 * alpha).round() as u8));
        let accent_col = nspec
            .accent
            .as_ref()
            .or(nspec.stroke.as_ref())
            .map(|c| eval_color(c, frame, alpha))
            .unwrap_or(stroke_col);

        // Soft shadow + card body + top accent bar
        let sh_col = Color::from_rgba8(0, 0, 0, (110.0 * alpha).round() as u8);
        scene.draw_blurred_rounded_rect(xform, Rect::new(nr.x0, nr.y0 + 8.0, nr.x1, nr.y1 + 8.0), sh_col, 10.0, 12.0);
        scene.fill(Fill::NonZero, xform, fill_col, None, &rr);
        scene.stroke(&Stroke::new(1.8), xform, stroke_col, None, &rr);

        let bar = RoundedRect::from_rect(Rect::new(nr.x0 + 12.0, nr.y0 + 6.0, nr.x1 - 12.0, nr.y0 + 10.0), 2.0);
        scene.fill(Fill::NonZero, xform, accent_col, None, &bar);

        let title = nspec.label.as_deref().unwrap_or(&nspec.id);
        let has_sub = nspec.sublabel.as_deref().is_some_and(|s| !s.is_empty());
        let title_size = 17.5;
        if let Ok((loaded, shaped)) = fonts.shape_text(
            title,
            "mono",
            FontWeight::Bold,
            false,
            title_size,
            1.15,
            0.5,
            TextAlign::Center,
            Some((nr.width() - 24.0).max(40.0)),
        ) {
            let tx = nr.x0 + (nr.width() - shaped.width) * 0.5;
            let ty = if has_sub {
                nr.y0 + 24.0
            } else {
                nr.y0 + (nr.height() - shaped.height) * 0.5 + 2.0
            };
            let title_col = Color::from_rgba8(242, 248, 255, (255.0 * alpha).round() as u8);
            for line in shaped.lines {
                scene
                    .draw_glyphs(&loaded.data)
                    .font_size(title_size as f32)
                    .transform(xform * Affine::translate((tx, ty)))
                    .brush(title_col)
                    .hint(false)
                    .draw(Fill::NonZero, line.glyphs.into_iter());
            }
        }

        if let Some(sub) = nspec.sublabel.as_deref()
            && !sub.is_empty()
        {
            let sub_size = 14.0;
            if let Ok((loaded, shaped)) = fonts.shape_text(
                sub,
                "sans",
                FontWeight::Regular,
                false,
                sub_size,
                1.2,
                0.2,
                TextAlign::Center,
                Some((nr.width() - 24.0).max(40.0)),
            ) {
                let tx = nr.x0 + (nr.width() - shaped.width) * 0.5;
                let ty = nr.y0 + 54.0;
                let sub_col = Color::from_rgba8(168, 198, 228, (235.0 * alpha).round() as u8);
                for line in shaped.lines {
                    scene
                        .draw_glyphs(&loaded.data)
                        .font_size(sub_size as f32)
                        .transform(xform * Affine::translate((tx, ty)))
                        .brush(sub_col)
                        .hint(false)
                        .draw(Fill::NonZero, line.glyphs.into_iter());
                }
            }
        }
    }

    Ok(())
}

#[allow(clippy::too_many_arguments)]
fn draw_box_chrome(
    scene: &mut Scene,
    xform: Affine,
    rect: Rect,
    border_radius: f64,
    fill: Option<&crate::ir::ColorTrack>,
    gradient: Option<&LinearGradientSpec>,
    stroke: Option<&crate::ir::ColorTrack>,
    stroke_width: f64,
    dash_array: &[f64],
    shadow: Option<&DropShadow>,
    frame: f64,
    alpha: f32,
) {
    // Drop shadow via Vello analytic Gaussian blurred rounded rect
    if let Some(sh) = shadow {
        let sh_rect = Rect::new(
            rect.x0 + sh.offset_x,
            rect.y0 + sh.offset_y,
            rect.x1 + sh.offset_x,
            rect.y1 + sh.offset_y,
        );
        let sh_col = eval_color(&sh.color, frame, alpha);
        scene.draw_blurred_rounded_rect(xform, sh_rect, sh_col, border_radius, sh.blur.max(0.5));
    }

    let rrect = RoundedRect::from_rect(rect, border_radius);

    if let Some(grad_spec) = gradient {
        if !grad_spec.stops.is_empty() {
            let p0 = Point::new(
                rect.x0 + grad_spec.start[0] * rect.width(),
                rect.y0 + grad_spec.start[1] * rect.height(),
            );
            let p1 = Point::new(
                rect.x0 + grad_spec.end[0] * rect.width(),
                rect.y0 + grad_spec.end[1] * rect.height(),
            );
            let grad = build_linear_gradient(p0, p1, &grad_spec.stops, frame, alpha);
            scene.fill(Fill::NonZero, xform, &grad, None, &rrect);
        }
    } else if let Some(fc) = fill {
        let col = eval_color(fc, frame, alpha);
        scene.fill(Fill::NonZero, xform, col, None, &rrect);
    }

    if let Some(sc) = stroke
        && stroke_width > 0.0
    {
        let col = eval_color(sc, frame, alpha);
        let mut st = Stroke::new(stroke_width);
        if !dash_array.is_empty() {
            st = st.with_dashes(0.0, dash_array);
        }
        scene.stroke(&st, xform, col, None, &rrect);
    }
}
