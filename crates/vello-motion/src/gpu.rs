use crate::assets::AssetLibrary;
use crate::cinema_gpu::{CinemaGpuPipeline, CinemaRenderTarget};
use crate::cinema3d::{CinemaConfig, PostFxConfig};
use crate::grade::CinemaGradeConfig;
use crate::ir::AnimValue;
use crate::shader_fx::ShaderLayerConfig;
use crate::timeline::TransitionKind;
use anyhow::{Context, Result, anyhow};
use std::num::NonZeroUsize;
use std::sync::mpsc;
use vello::peniko::Color;
use vello::{AaConfig, AaSupport, RenderParams, Renderer, RendererOptions, Scene};
use wgpu::{
    Backends, Buffer, BufferDescriptor, BufferUsages, CommandEncoderDescriptor, Device,
    DeviceDescriptor, Extent3d, Instance, InstanceDescriptor, MapMode, Origin3d, PollType,
    PowerPreference, Queue, RequestAdapterOptions, TexelCopyBufferInfo, TexelCopyBufferLayout,
    TexelCopyTextureInfo, Texture, TextureAspect, TextureDescriptor, TextureDimension,
    TextureFormat, TextureUsages, TextureView, TextureViewDescriptor,
};

pub struct HeadlessGpu {
    pub adapter_name: String,
    pub adapter_backend: String,
    pub width: u32,
    pub height: u32,
    pub padded_bytes_per_row: u32,
    pub unpadded_bytes_per_row: u32,
    device: Device,
    queue: Queue,
    renderer: Renderer,
    aa_config: AaConfig,
    textures: [Texture; 2],
    views: [TextureView; 2],
    staging: [Buffer; 2],
    pending_rx: [Option<mpsc::Receiver<Result<(), wgpu::BufferAsyncError>>>; 2],
    cinema: Option<CinemaGpuPipeline>,
}

/// One rendered scene slice ready to composite through the Cinema 3D PBR + Procedural Shader + Vizvim Film/Grade pipeline.
pub struct CinemaSliceSubmission<'a> {
    pub vello_scene: &'a Scene,
    pub base_color: Color,
    pub cinema: Option<&'a CinemaConfig>,
    pub shader: Option<&'a ShaderLayerConfig>,
    pub grade: Option<&'a CinemaGradeConfig>,
    pub local_frame: u32,
    pub fps: f64,
    pub slice_alpha: f32,
    pub clip_x_norm: Option<[f32; 2]>,
    pub transition: TransitionKind,
    pub transition_progress: f32,
}

impl HeadlessGpu {
    pub fn new(width: u32, height: u32, aa_config: AaConfig) -> Result<Self> {
        let mut instance_desc = InstanceDescriptor::new_without_display_handle();
        instance_desc.backends = Backends::VULKAN;
        let instance = Instance::new(instance_desc);

        let adapter = pollster::block_on(instance.request_adapter(&RequestAdapterOptions {
            power_preference: PowerPreference::HighPerformance,
            compatible_surface: None,
            force_fallback_adapter: false,
            ..Default::default()
        }))
        .map_err(|e| anyhow!("Failed to acquire headless Vulkan GPU adapter: {e:?}"))?;

        let info = adapter.get_info();
        let adapter_name = info.name.clone();
        let adapter_backend = format!("{:?}", info.backend);

        let (device, queue) = pollster::block_on(adapter.request_device(&DeviceDescriptor {
            label: Some("vello-motion-device"),
            ..Default::default()
        }))
        .context("Failed to request headless wgpu Device")?;

        let aa_support = AaSupport::from_iter([aa_config]);
        let renderer = Renderer::new(
            &device,
            RendererOptions {
                use_cpu: false,
                antialiasing_support: aa_support,
                num_init_threads: NonZeroUsize::new(2),
                pipeline_cache: None,
            },
        )
        .map_err(|e| anyhow!("Failed to initialize Vello GPU renderer: {e:?}"))?;

        let unpadded_bytes_per_row = width
            .checked_mul(4)
            .context("Canvas width overflowed u32")?;
        // Vulkan / wgpu requires bytes_per_row aligned to COPY_BYTES_PER_ROW_ALIGNMENT (256)
        let align = wgpu::COPY_BYTES_PER_ROW_ALIGNMENT;
        let padded_bytes_per_row = unpadded_bytes_per_row.div_ceil(align) * align;
        let buffer_size = (padded_bytes_per_row as u64) * (height as u64);

        let make_target = |label: &str| -> (Texture, TextureView, Buffer) {
            let tex = device.create_texture(&TextureDescriptor {
                label: Some(label),
                size: Extent3d {
                    width,
                    height,
                    depth_or_array_layers: 1,
                },
                mip_level_count: 1,
                sample_count: 1,
                dimension: TextureDimension::D2,
                format: TextureFormat::Rgba8Unorm,
                usage: TextureUsages::STORAGE_BINDING
                    | TextureUsages::RENDER_ATTACHMENT
                    | TextureUsages::COPY_SRC
                    | TextureUsages::TEXTURE_BINDING,
                view_formats: &[],
            });
            let view = tex.create_view(&TextureViewDescriptor::default());
            let buf = device.create_buffer(&BufferDescriptor {
                label: Some(label),
                size: buffer_size,
                usage: BufferUsages::COPY_DST | BufferUsages::MAP_READ,
                mapped_at_creation: false,
            });
            (tex, view, buf)
        };

        let (t0, v0, b0) = make_target("vello-motion-slot-0");
        let (t1, v1, b1) = make_target("vello-motion-slot-1");

        Ok(Self {
            adapter_name,
            adapter_backend,
            width,
            height,
            padded_bytes_per_row,
            unpadded_bytes_per_row,
            device,
            queue,
            renderer,
            aa_config,
            textures: [t0, t1],
            views: [v0, v1],
            staging: [b0, b1],
            pending_rx: [None, None],
            cinema: None,
        })
    }

    /// Encode and submit a GPU compute render + texture-to-staging copy into double-buffer `slot` (0 or 1).
    pub fn submit_frame(&mut self, slot: usize, scene: &Scene, base_color: Color) -> Result<()> {
        let params = RenderParams {
            base_color,
            width: self.width,
            height: self.height,
            antialiasing_method: self.aa_config,
        };

        self.renderer
            .render_to_texture(&self.device, &self.queue, scene, &self.views[slot], &params)
            .map_err(|e| anyhow!("Vello render_to_texture failed: {e:?}"))?;

        let mut encoder = self
            .device
            .create_command_encoder(&CommandEncoderDescriptor {
                label: Some("vello-motion-readback-copy"),
            });

        encoder.copy_texture_to_buffer(
            TexelCopyTextureInfo {
                texture: &self.textures[slot],
                mip_level: 0,
                origin: Origin3d::ZERO,
                aspect: TextureAspect::All,
            },
            TexelCopyBufferInfo {
                buffer: &self.staging[slot],
                layout: TexelCopyBufferLayout {
                    offset: 0,
                    bytes_per_row: Some(self.padded_bytes_per_row),
                    rows_per_image: Some(self.height),
                },
            },
            Extent3d {
                width: self.width,
                height: self.height,
                depth_or_array_layers: 1,
            },
        );

        self.queue.submit(Some(encoder.finish()));

        let (tx, rx) = mpsc::channel();
        self.staging[slot]
            .slice(..)
            .map_async(MapMode::Read, move |res| {
                let _ = tx.send(res);
            });
        self.pending_rx[slot] = Some(rx);
        Ok(())
    }

    /// Encode and submit one or two (transition overlap) Cinema 3D PBR + Optical Post-FX + Vello 2D
    /// overlay slices into double-buffer `slot` (0 or 1), then kick off async readback.
    pub fn submit_cinema_slices(
        &mut self,
        slot: usize,
        slices: &[CinemaSliceSubmission<'_>],
        assets: &mut AssetLibrary,
    ) -> Result<()> {
        if self.cinema.is_none() {
            let pipe = CinemaGpuPipeline::new(&self.device, &self.queue, self.width, self.height)?;
            self.cinema = Some(pipe);
        }
        let cinema_pipe = self.cinema.as_mut().expect("cinema pipeline initialized");

        let neutral_2d_cinema = CinemaConfig {
            post_fx: PostFxConfig {
                dof_enabled: false,
                dof_max_blur: 0.0,
                motion_blur_shutter: AnimValue::Constant(0.0),
                bloom_threshold: 10.0,
                bloom_intensity: AnimValue::Constant(0.0),
                vignette: AnimValue::Constant(0.0),
                film_grain: AnimValue::Constant(0.0),
                exposure: AnimValue::Constant(1.0),
                contrast: AnimValue::Constant(1.0),
                saturation: AnimValue::Constant(1.0),
                warmth: AnimValue::Constant(0.0),
                chromatic_aberration: AnimValue::Constant(0.0),
                ssao_strength: 0.0,
                ssao_radius: 0.28,
                grade: None,
            },
            ..CinemaConfig::default()
        };

        let visible: Vec<&CinemaSliceSubmission<'_>> = slices
            .iter()
            .filter(|s| s.slice_alpha > 1e-4)
            .collect();

        if visible.is_empty() {
            let mut encoder = self
                .device
                .create_command_encoder(&CommandEncoderDescriptor {
                    label: Some("cinema-clear-empty-encoder"),
                });
            {
                let _rp = encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                    label: Some("cinema-clear-black"),
                    color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                        view: &self.views[slot],
                        depth_slice: None,
                        resolve_target: None,
                        ops: wgpu::Operations {
                            load: wgpu::LoadOp::Clear(wgpu::Color::BLACK),
                            store: wgpu::StoreOp::Store,
                        },
                    })],
                    depth_stencil_attachment: None,
                    timestamp_writes: None,
                    occlusion_query_set: None,
                    multiview_mask: None,
                });
            }
            encoder.copy_texture_to_buffer(
                TexelCopyTextureInfo {
                    texture: &self.textures[slot],
                    mip_level: 0,
                    origin: Origin3d::ZERO,
                    aspect: TextureAspect::All,
                },
                TexelCopyBufferInfo {
                    buffer: &self.staging[slot],
                    layout: TexelCopyBufferLayout {
                        offset: 0,
                        bytes_per_row: Some(self.padded_bytes_per_row),
                        rows_per_image: Some(self.height),
                    },
                },
                Extent3d {
                    width: self.width,
                    height: self.height,
                    depth_or_array_layers: 1,
                },
            );
            self.queue.submit(Some(encoder.finish()));
        } else if visible.len() == 2 && visible[1].transition != TransitionKind::Cut {
            // Dual-frame GPU transition engine: render Scene A -> trans_a, Scene B -> trans_b,
            // then run the unified 20-mode `transition.wgsl` shader into `self.views[slot]`!
            for (idx, s) in visible.iter().enumerate() {
                let has_3d = s.cinema.is_some();
                let has_shader = s.shader.is_some();
                let vello_clear = if has_3d || has_shader {
                    Color::TRANSPARENT
                } else {
                    s.base_color
                };
                let params = RenderParams {
                    base_color: vello_clear,
                    width: self.width,
                    height: self.height,
                    antialiasing_method: self.aa_config,
                };
                self.renderer
                    .render_to_texture(
                        &self.device,
                        &self.queue,
                        s.vello_scene,
                        cinema_pipe.vello_overlay_view(),
                        &params,
                    )
                    .map_err(|e| anyhow!("Vello overlay render_to_texture failed: {e:?}"))?;

                let mut encoder = self
                    .device
                    .create_command_encoder(&CommandEncoderDescriptor {
                        label: Some("cinema-transition-slice-encoder"),
                    });
                let active_cfg = s.cinema.unwrap_or(&neutral_2d_cinema);
                let target = if idx == 0 {
                    CinemaRenderTarget::TransitionA
                } else {
                    CinemaRenderTarget::TransitionB
                };
                cinema_pipe.render_cinema_pass_with_shader(
                    &self.device,
                    &self.queue,
                    &mut encoder,
                    active_cfg,
                    has_3d,
                    s.shader,
                    s.grade,
                    assets,
                    s.local_frame,
                    s.fps,
                    None,
                    s.base_color,
                    target,
                    true,
                    1.0,
                    None,
                )?;
                self.queue.submit(Some(encoder.finish()));
            }

            let mut encoder = self
                .device
                .create_command_encoder(&CommandEncoderDescriptor {
                    label: Some("cinema-transition-compose-encoder"),
                });
            let incoming = visible[1];
            let t_sec = (incoming.local_frame as f32) / (incoming.fps.max(1.0) as f32);
            cinema_pipe.render_transition_pass(
                &self.device,
                &mut encoder,
                incoming.transition,
                incoming.transition_progress,
                t_sec,
                incoming.local_frame.wrapping_mul(31),
                &self.views[slot],
            );
            encoder.copy_texture_to_buffer(
                TexelCopyTextureInfo {
                    texture: &self.textures[slot],
                    mip_level: 0,
                    origin: Origin3d::ZERO,
                    aspect: TextureAspect::All,
                },
                TexelCopyBufferInfo {
                    buffer: &self.staging[slot],
                    layout: TexelCopyBufferLayout {
                        offset: 0,
                        bytes_per_row: Some(self.padded_bytes_per_row),
                        rows_per_image: Some(self.height),
                    },
                },
                Extent3d {
                    width: self.width,
                    height: self.height,
                    depth_or_array_layers: 1,
                },
            );
            self.queue.submit(Some(encoder.finish()));
        } else {
            for (idx, s) in visible.iter().enumerate() {
                let has_3d = s.cinema.is_some();
                let has_shader = s.shader.is_some();
                let vello_clear = if has_3d || has_shader {
                    Color::TRANSPARENT
                } else {
                    s.base_color
                };
                let params = RenderParams {
                    base_color: vello_clear,
                    width: self.width,
                    height: self.height,
                    antialiasing_method: self.aa_config,
                };
                self.renderer
                    .render_to_texture(
                        &self.device,
                        &self.queue,
                        s.vello_scene,
                        cinema_pipe.vello_overlay_view(),
                        &params,
                    )
                    .map_err(|e| anyhow!("Vello overlay render_to_texture failed: {e:?}"))?;

                let mut encoder = self
                    .device
                    .create_command_encoder(&CommandEncoderDescriptor {
                        label: Some("cinema-slice-encoder"),
                    });

                let effective_alpha = if idx == 0
                    && visible.len() == 2
                    && (visible[0].slice_alpha + visible[1].slice_alpha) >= 0.99
                    && visible[0].clip_x_norm.is_none()
                {
                    1.0
                } else {
                    s.slice_alpha
                };

                let active_cfg = s.cinema.unwrap_or(&neutral_2d_cinema);
                cinema_pipe.render_cinema_pass_with_shader(
                    &self.device,
                    &self.queue,
                    &mut encoder,
                    active_cfg,
                    has_3d,
                    s.shader,
                    s.grade,
                    assets,
                    s.local_frame,
                    s.fps,
                    None,
                    s.base_color,
                    CinemaRenderTarget::External(&self.views[slot]),
                    idx == 0,
                    effective_alpha,
                    s.clip_x_norm,
                )?;

                if idx + 1 == visible.len() {
                    encoder.copy_texture_to_buffer(
                        TexelCopyTextureInfo {
                            texture: &self.textures[slot],
                            mip_level: 0,
                            origin: Origin3d::ZERO,
                            aspect: TextureAspect::All,
                        },
                        TexelCopyBufferInfo {
                            buffer: &self.staging[slot],
                            layout: TexelCopyBufferLayout {
                                offset: 0,
                                bytes_per_row: Some(self.padded_bytes_per_row),
                                rows_per_image: Some(self.height),
                            },
                        },
                        Extent3d {
                            width: self.width,
                            height: self.height,
                            depth_or_array_layers: 1,
                        },
                    );
                }
                self.queue.submit(Some(encoder.finish()));
            }
        }

        let (tx, rx) = mpsc::channel();
        self.staging[slot]
            .slice(..)
            .map_async(MapMode::Read, move |res| {
                let _ = tx.send(res);
            });
        self.pending_rx[slot] = Some(rx);
        Ok(())
    }

    /// Wait for `slot` readback to complete and copy tightly packed RGBA8 pixels into `dst_rgba`.
    pub fn readback_frame(&mut self, slot: usize, dst_rgba: &mut [u8]) -> Result<()> {
        let rx = self.pending_rx[slot]
            .take()
            .context("readback_frame called without pending submit_frame")?;

        let _ = self.device.poll(PollType::wait_indefinitely());
        rx.recv()
            .context("Staging buffer map channel closed")?
            .context("Staging buffer async map failed")?;

        {
            let slice = self.staging[slot].slice(..);
            let mapped = slice
                .get_mapped_range()
                .map_err(|e| anyhow!("Failed getting mapped staging range: {e:?}"))?;
            let padded = self.padded_bytes_per_row as usize;
            let unpadded = self.unpadded_bytes_per_row as usize;
            let h = self.height as usize;

            if padded == unpadded {
                dst_rgba[..unpadded * h].copy_from_slice(&mapped[..unpadded * h]);
            } else {
                for row in 0..h {
                    let src_off = row * padded;
                    let dst_off = row * unpadded;
                    dst_rgba[dst_off..dst_off + unpadded]
                        .copy_from_slice(&mapped[src_off..src_off + unpadded]);
                }
            }
        }
        self.staging[slot].unmap();
        Ok(())
    }
}
