use crate::anim::eval_anim;
use crate::assets::AssetLibrary;
use crate::fonts::FontLibrary;
use crate::ir::{
    AlignKind, AnimatedCounter, Dim, Edges, FlexDir, FlexWrapKind, JustifyKind, LayoutStyle, Node,
    NodeKind, PositionKind, SceneIr,
};
use crate::svg_path::parse_svg_path;
use anyhow::Result;
use taffy::prelude::*;
use vello::kurbo::Shape;

#[derive(Debug, Clone, Copy, Default)]
pub struct LayoutBox {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

enum MeasureCtx<'a> {
    None,
    Leaf(&'a Node),
}

pub fn format_text_content(
    text: &str,
    counter: Option<&AnimatedCounter>,
    frame: f64,
    fps: f64,
) -> String {
    if let Some(c) = counter {
        let val = eval_anim(&c.value, frame, fps);
        let formatted = if c.decimals == 0 {
            format!("{}", val.round() as i64)
        } else {
            format!("{:.*}", c.decimals, val)
        };
        format!("{}{}{}", c.prefix, formatted, c.suffix)
    } else if text.contains("{{") {
        let env = crate::expr::ExprEnv::new(frame, fps, 1.0);
        crate::expr::eval_template(text, &env).unwrap_or_else(|_| text.to_string())
    } else {
        text.to_string()
    }
}

/// Compute ByteStrip intrinsic `(width, height)` for Taffy layout.
pub fn measure_byte_strip(node: &Node, frame: f64, fps: f64) -> (f64, f64) {
    if let NodeKind::ByteStrip {
        cells,
        cell_height,
        cell_width,
        cell_gap,
        group_gap,
        sublabel_size,
        collapse_cut,
        ..
    } = &node.kind
    {
        let collapse = eval_anim(collapse_cut, frame, fps).clamp(0.0, 1.0);
        let mut total_w = 0.0_f64;
        let mut has_sublabels = false;
        let mut prev_visible = false;
        let mut pending_gap = 0.0_f64;

        for cell in cells {
            if cell.sublabel.is_some() {
                has_sublabels = true;
            }
            let cut_v = eval_anim(&cell.cut, frame, fps).clamp(0.0, 1.0);
            let shrink = 1.0 - (cut_v * collapse);
            let w = (*cell_width * cell.width_units) * shrink;
            if w > 0.5 {
                if prev_visible {
                    total_w += pending_gap;
                }
                total_w += w;
                prev_visible = true;
                pending_gap = if cell.group_gap_after {
                    *group_gap
                } else {
                    *cell_gap
                };
            } else if cell.group_gap_after && prev_visible {
                pending_gap = pending_gap.max(*group_gap);
            }
        }

        let total_h = if has_sublabels {
            *cell_height + *sublabel_size + 12.0
        } else {
            *cell_height
        };
        (total_w.max(1.0), total_h.max(1.0))
    } else {
        (0.0, 0.0)
    }
}

/// Resolve Taffy Flexbox layout for all nodes in `scene` at a given `frame`.
/// Returns a flat vector of `LayoutBox` in canvas pixel coordinates indexed by preorder traversal.
pub fn compute_scene_layout(
    scene: &SceneIr,
    fonts: &mut FontLibrary,
    frame: f64,
) -> Result<Vec<LayoutBox>> {
    compute_scene_layout_with_assets(scene, fonts, None, frame)
}

/// Resolve Taffy Flexbox layout with optional `AssetLibrary` for intrinsic raster `Image` sizing.
pub fn compute_scene_layout_with_assets(
    scene: &SceneIr,
    fonts: &mut FontLibrary,
    mut assets: Option<&mut AssetLibrary>,
    frame: f64,
) -> Result<Vec<LayoutBox>> {
    let fps = scene.canvas.fps.max(1) as f64;
    let mut tree: TaffyTree<MeasureCtx<'_>> = TaffyTree::new();
    let mut preorder_ids: Vec<NodeId> = Vec::new();

    fn build_subtree<'a>(
        tree: &mut TaffyTree<MeasureCtx<'a>>,
        node: &'a Node,
        preorder_ids: &mut Vec<NodeId>,
    ) -> Result<NodeId> {
        let style = to_taffy_style(&node.style);
        let children = node.children();
        let my_slot = preorder_ids.len();
        preorder_ids.push(NodeId::from(0u64)); // placeholder

        let taffy_id = if children.is_empty() {
            let ctx = match &node.kind {
                NodeKind::Text { .. }
                | NodeKind::HighlighterSpan { .. }
                | NodeKind::ByteStrip { .. }
                | NodeKind::Path { .. }
                | NodeKind::RichText(_)
                | NodeKind::StampSlam(_)
                | NodeKind::Diagram(_)
                | NodeKind::Image { .. } => MeasureCtx::Leaf(node),
                _ => MeasureCtx::None,
            };
            tree.new_leaf_with_context(style, ctx)?
        } else {
            let mut child_ids = Vec::with_capacity(children.len());
            for child in children {
                child_ids.push(build_subtree(tree, child, preorder_ids)?);
            }
            tree.new_with_children(style, &child_ids)?
        };

        preorder_ids[my_slot] = taffy_id;
        Ok(taffy_id)
    }

    let mut root_children = Vec::with_capacity(scene.nodes.len());
    for node in &scene.nodes {
        root_children.push(build_subtree(&mut tree, node, &mut preorder_ids)?);
    }

    let root_style = Style {
        display: Display::Flex,
        flex_direction: FlexDirection::Column,
        size: Size {
            width: Dimension::length(scene.canvas.width as f32),
            height: Dimension::length(scene.canvas.height as f32),
        },
        ..Default::default()
    };
    let root_id = tree.new_with_children(root_style, &root_children)?;

    let available = Size {
        width: AvailableSpace::Definite(scene.canvas.width as f32),
        height: AvailableSpace::Definite(scene.canvas.height as f32),
    };

    tree.compute_layout_with_measure(
        root_id,
        available,
        |inputs, _node_id, node_ctx, style| {
            taffy::compute_leaf_layout(
                inputs,
                style,
                |_, _| 0.0,
                |known_dimensions, available_space| {
                    let Some(MeasureCtx::Leaf(node)) = node_ctx.as_deref() else {
                        return Size {
                            width: known_dimensions.width.unwrap_or(0.0),
                            height: known_dimensions.height.unwrap_or(0.0),
                        };
                    };

                    let max_w = known_dimensions.width.or(match available_space.width {
                        AvailableSpace::Definite(w) => Some(w),
                        AvailableSpace::MinContent => Some(1.0),
                        AvailableSpace::MaxContent => None,
                    });

                    match &node.kind {
                        NodeKind::Text {
                            text,
                            counter,
                            font_family,
                            font_weight,
                            italic,
                            font_size,
                            line_height,
                            letter_spacing,
                            align,
                            ..
                        } => {
                            let resolved =
                                format_text_content(text, counter.as_ref(), frame, fps);
                            let lh = line_height.unwrap_or(1.25);
                            if let Ok((_, shaped)) = fonts.shape_text(
                                &resolved,
                                font_family,
                                *font_weight,
                                *italic,
                                *font_size,
                                lh,
                                *letter_spacing,
                                *align,
                                max_w.map(|v| v as f64),
                            ) {
                                Size {
                                    width: known_dimensions
                                        .width
                                        .unwrap_or(shaped.width.ceil() as f32),
                                    height: known_dimensions
                                        .height
                                        .unwrap_or(shaped.height.ceil() as f32),
                                }
                            } else {
                                Size::ZERO
                            }
                        }
                        NodeKind::HighlighterSpan {
                            text,
                            font_family,
                            font_weight,
                            italic,
                            font_size,
                            pad_x,
                            pad_y,
                            ..
                        } => {
                            if let Ok((_, shaped)) = fonts.shape_text(
                                text,
                                font_family,
                                *font_weight,
                                *italic,
                                *font_size,
                                1.2,
                                0.0,
                                crate::ir::TextAlign::Left,
                                None,
                            ) {
                                Size {
                                    width: known_dimensions
                                        .width
                                        .unwrap_or((shaped.width + pad_x * 2.0).ceil() as f32),
                                    height: known_dimensions
                                        .height
                                        .unwrap_or((shaped.height + pad_y * 2.0).ceil() as f32),
                                }
                            } else {
                                Size::ZERO
                            }
                        }
                        NodeKind::ByteStrip { .. } => {
                            let (w, h) = measure_byte_strip(node, frame, fps);
                            Size {
                                width: known_dimensions.width.unwrap_or(w.ceil() as f32),
                                height: known_dimensions.height.unwrap_or(h.ceil() as f32),
                            }
                        }
                        NodeKind::Path { d, .. } => {
                            let bez = parse_svg_path(d);
                            let bbox = bez.bounding_box();
                            Size {
                                width: known_dimensions.width.unwrap_or(bbox.x1.max(1.0) as f32),
                                height: known_dimensions.height.unwrap_or(bbox.y1.max(1.0) as f32),
                            }
                        }
                        NodeKind::RichText(spec) => {
                            if let Ok((w, h)) = crate::viz::measure_rich_text(
                                fonts,
                                spec,
                                max_w.map(|v| v as f64),
                            ) {
                                Size {
                                    width: known_dimensions.width.unwrap_or(w.ceil() as f32),
                                    height: known_dimensions.height.unwrap_or(h.ceil() as f32),
                                }
                            } else {
                                Size::ZERO
                            }
                        }
                        NodeKind::StampSlam(spec) => {
                            if let Ok((w, h)) = crate::viz::measure_stamp_slam(fonts, spec) {
                                Size {
                                    width: known_dimensions.width.unwrap_or(w.ceil() as f32),
                                    height: known_dimensions.height.unwrap_or(h.ceil() as f32),
                                }
                            } else {
                                Size::ZERO
                            }
                        }
                        NodeKind::Diagram(spec) => Size {
                            width: known_dimensions.width.unwrap_or(spec.width.max(1.0) as f32),
                            height: known_dimensions.height.unwrap_or(spec.height.max(1.0) as f32),
                        },
                        NodeKind::Image { src, polaroid, .. } => {
                            let (nat_w, nat_h) = assets
                                .as_deref_mut()
                                .and_then(|lib| lib.image_dimensions(src))
                                .map(|(w, h)| (w as f32, h as f32))
                                .unwrap_or((320.0, 240.0));
                            let aspect = (nat_w / nat_h.max(1.0)).max(0.05);
                            let (mut w, mut h) = match (known_dimensions.width, known_dimensions.height) {
                                (Some(kw), Some(kh)) => (kw, kh),
                                (Some(kw), None) => (kw, kw / aspect),
                                (None, Some(kh)) => (kh * aspect, kh),
                                (None, None) => (nat_w, nat_h),
                            };
                            if *polaroid && known_dimensions.height.is_none() {
                                h += w * 0.14;
                            }
                            if w <= 0.0 {
                                w = 1.0;
                            }
                            if h <= 0.0 {
                                h = 1.0;
                            }
                            Size { width: w, height: h }
                        }
                        _ => Size::ZERO,
                    }
                },
            )
        },
    )?;

    // Resolve absolute coordinates via preorder traversal matching `preorder_ids`.
    let mut boxes = vec![LayoutBox::default(); preorder_ids.len()];
    let mut cursor = 0usize;

    fn collect_boxes(
        tree: &TaffyTree<MeasureCtx<'_>>,
        node: &Node,
        preorder_ids: &[NodeId],
        cursor: &mut usize,
        parent_x: f64,
        parent_y: f64,
        out: &mut [LayoutBox],
    ) -> Result<()> {
        let idx = *cursor;
        *cursor += 1;
        let tid = preorder_ids[idx];
        let layout = tree.layout(tid)?;
        let abs_x = parent_x + layout.location.x as f64;
        let abs_y = parent_y + layout.location.y as f64;
        out[idx] = LayoutBox {
            x: abs_x,
            y: abs_y,
            width: layout.size.width as f64,
            height: layout.size.height as f64,
        };
        for child in node.children() {
            collect_boxes(tree, child, preorder_ids, cursor, abs_x, abs_y, out)?;
        }
        Ok(())
    }

    for node in &scene.nodes {
        collect_boxes(&tree, node, &preorder_ids, &mut cursor, 0.0, 0.0, &mut boxes)?;
    }

    Ok(boxes)
}

fn parse_dim(d: Option<&Dim>) -> Dimension {
    match d {
        None => Dimension::auto(),
        Some(Dim::Px(v)) => Dimension::length(*v),
        Some(Dim::Expr(s)) => {
            let trimmed = s.trim();
            if trimmed.eq_ignore_ascii_case("auto") {
                Dimension::auto()
            } else if let Some(pct) = trimmed.strip_suffix('%') {
                pct.trim()
                    .parse::<f32>()
                    .map(|v| Dimension::percent(v / 100.0))
                    .unwrap_or_else(|_| Dimension::auto())
            } else if let Some(px) = trimmed.strip_suffix("px") {
                px.trim()
                    .parse::<f32>()
                    .map(Dimension::length)
                    .unwrap_or_else(|_| Dimension::auto())
            } else {
                trimmed
                    .parse::<f32>()
                    .map(Dimension::length)
                    .unwrap_or_else(|_| Dimension::auto())
            }
        }
    }
}

fn parse_lpa(d: Option<&Dim>) -> LengthPercentageAuto {
    match d {
        None => LengthPercentageAuto::auto(),
        Some(Dim::Px(v)) => LengthPercentageAuto::length(*v),
        Some(Dim::Expr(s)) => {
            let trimmed = s.trim();
            if trimmed.eq_ignore_ascii_case("auto") {
                LengthPercentageAuto::auto()
            } else if let Some(pct) = trimmed.strip_suffix('%') {
                pct.trim()
                    .parse::<f32>()
                    .map(|v| LengthPercentageAuto::percent(v / 100.0))
                    .unwrap_or_else(|_| LengthPercentageAuto::auto())
            } else if let Some(px) = trimmed.strip_suffix("px") {
                px.trim()
                    .parse::<f32>()
                    .map(LengthPercentageAuto::length)
                    .unwrap_or_else(|_| LengthPercentageAuto::auto())
            } else {
                trimmed
                    .parse::<f32>()
                    .map(LengthPercentageAuto::length)
                    .unwrap_or_else(|_| LengthPercentageAuto::auto())
            }
        }
    }
}

fn edges_to_lp(e: Option<&Edges>) -> Rect<LengthPercentage> {
    match e {
        None => Rect::zero(),
        Some(edges) => {
            let [t, r, b, l] = edges.to_trbl();
            Rect {
                top: LengthPercentage::length(t),
                right: LengthPercentage::length(r),
                bottom: LengthPercentage::length(b),
                left: LengthPercentage::length(l),
            }
        }
    }
}

fn edges_to_lpa(e: Option<&Edges>) -> Rect<LengthPercentageAuto> {
    match e {
        None => Rect::zero(),
        Some(edges) => {
            let [t, r, b, l] = edges.to_trbl();
            Rect {
                top: LengthPercentageAuto::length(t),
                right: LengthPercentageAuto::length(r),
                bottom: LengthPercentageAuto::length(b),
                left: LengthPercentageAuto::length(l),
            }
        }
    }
}

fn map_align_items(a: Option<AlignKind>) -> AlignItems {
    match a {
        None => AlignItems::NORMAL,
        Some(AlignKind::Start) => AlignItems::FLEX_START,
        Some(AlignKind::Center) => AlignItems::CENTER,
        Some(AlignKind::End) => AlignItems::FLEX_END,
        Some(AlignKind::Stretch) => AlignItems::STRETCH,
        Some(AlignKind::Baseline) => AlignItems::BASELINE,
    }
}

fn map_align_self(a: Option<AlignKind>) -> Option<AlignSelf> {
    a.map(|v| match v {
        AlignKind::Start => AlignSelf::FLEX_START,
        AlignKind::Center => AlignSelf::CENTER,
        AlignKind::End => AlignSelf::FLEX_END,
        AlignKind::Stretch => AlignSelf::STRETCH,
        AlignKind::Baseline => AlignSelf::BASELINE,
    })
}

fn map_justify(j: Option<JustifyKind>) -> JustifyContent {
    match j {
        None => JustifyContent::NORMAL,
        Some(JustifyKind::Start) => JustifyContent::FLEX_START,
        Some(JustifyKind::Center) => JustifyContent::CENTER,
        Some(JustifyKind::End) => JustifyContent::FLEX_END,
        Some(JustifyKind::SpaceBetween) => JustifyContent::SPACE_BETWEEN,
        Some(JustifyKind::SpaceAround) => JustifyContent::SPACE_AROUND,
        Some(JustifyKind::SpaceEvenly) => JustifyContent::SPACE_EVENLY,
    }
}

fn to_taffy_style(s: &LayoutStyle) -> Style {
    let row_gap = s.row_gap.or(s.gap).unwrap_or(0.0);
    let col_gap = s.column_gap.or(s.gap).unwrap_or(0.0);

    Style {
        display: Display::Flex,
        position: match s.position {
            PositionKind::Relative => Position::Relative,
            PositionKind::Absolute => Position::Absolute,
        },
        inset: Rect {
            left: parse_lpa(s.left.as_ref()),
            right: parse_lpa(s.right.as_ref()),
            top: parse_lpa(s.top.as_ref()),
            bottom: parse_lpa(s.bottom.as_ref()),
        },
        size: Size {
            width: parse_dim(s.width.as_ref()),
            height: parse_dim(s.height.as_ref()),
        },
        min_size: Size {
            width: parse_lpa(s.min_width.as_ref()),
            height: parse_lpa(s.min_height.as_ref()),
        },
        max_size: Size {
            width: parse_lpa(s.max_width.as_ref()),
            height: parse_lpa(s.max_height.as_ref()),
        },
        flex_direction: match s.flex_direction {
            FlexDir::Column => FlexDirection::Column,
            FlexDir::Row => FlexDirection::Row,
            FlexDir::ColumnReverse => FlexDirection::ColumnReverse,
            FlexDir::RowReverse => FlexDirection::RowReverse,
        },
        flex_wrap: match s.flex_wrap {
            FlexWrapKind::NoWrap => FlexWrap::NoWrap,
            FlexWrapKind::Wrap => FlexWrap::Wrap,
        },
        justify_content: map_justify(s.justify_content),
        align_items: map_align_items(s.align_items),
        align_self: map_align_self(s.align_self),
        flex_grow: s.flex_grow.unwrap_or(0.0),
        flex_shrink: s.flex_shrink.unwrap_or(1.0),
        flex_basis: parse_dim(s.flex_basis.as_ref()),
        gap: Size {
            width: LengthPercentage::length(col_gap),
            height: LengthPercentage::length(row_gap),
        },
        padding: edges_to_lp(s.padding.as_ref()),
        margin: edges_to_lpa(s.margin.as_ref()),
        ..Default::default()
    }
}
