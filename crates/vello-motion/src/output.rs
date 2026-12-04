use anyhow::{Context, Result, bail};
use std::fs::File;
use std::io::{BufWriter, Write};
use std::path::Path;
use std::process::{Child, ChildStdin, Command, Stdio};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum VideoEncoder {
    H264Nvenc,
    Libx264,
}

pub struct FfmpegPipe {
    child: Child,
    stdin: Option<BufWriter<ChildStdin>>,
}

impl FfmpegPipe {
    pub fn spawn(
        out_path: &Path,
        width: u32,
        height: u32,
        fps: u32,
        encoder: VideoEncoder,
        preset: &str,
        cq: u32,
    ) -> Result<Self> {
        Self::spawn_with_audio(out_path, width, height, fps, encoder, preset, cq, None)
    }

    #[allow(clippy::too_many_arguments)]
    pub fn spawn_with_audio(
        out_path: &Path,
        width: u32,
        height: u32,
        fps: u32,
        encoder: VideoEncoder,
        preset: &str,
        cq: u32,
        audio_path: Option<&Path>,
    ) -> Result<Self> {
        if let Some(parent) = out_path.parent()
            && !parent.as_os_str().is_empty()
        {
            std::fs::create_dir_all(parent)
                .with_context(|| format!("Failed to create output directory {}", parent.display()))?;
        }

        let size_arg = format!("{width}x{height}");
        let fps_arg = fps.to_string();
        let cq_arg = cq.to_string();

        let mut cmd = Command::new("ffmpeg");
        cmd.args([
            "-y",
            "-hide_banner",
            "-loglevel",
            "error",
            "-f",
            "rawvideo",
            "-pix_fmt",
            "rgba",
            "-s",
            &size_arg,
            "-r",
            &fps_arg,
            "-i",
            "-",
        ]);

        if let Some(ap) = audio_path {
            cmd.arg("-i").arg(ap);
        }

        match encoder {
            VideoEncoder::H264Nvenc => {
                cmd.args([
                    "-c:v",
                    "h264_nvenc",
                    "-preset",
                    preset,
                    "-cq",
                    &cq_arg,
                    "-pix_fmt",
                    "yuv420p",
                    "-movflags",
                    "+faststart",
                ]);
            }
            VideoEncoder::Libx264 => {
                cmd.args([
                    "-c:v",
                    "libx264",
                    "-preset",
                    preset,
                    "-crf",
                    &cq_arg,
                    "-pix_fmt",
                    "yuv420p",
                    "-movflags",
                    "+faststart",
                ]);
            }
        }

        if audio_path.is_some() {
            cmd.args(["-c:a", "aac", "-b:a", "256k", "-ar", "48000", "-ac", "2", "-shortest"]);
        }

        cmd.arg(out_path)
            .stdin(Stdio::piped())
            .stdout(Stdio::null())
            .stderr(Stdio::piped());

        let mut child = cmd
            .spawn()
            .context("Failed to spawn `ffmpeg`. Ensure ffmpeg is installed and on PATH.")?;

        let stdin = child
            .stdin
            .take()
            .context("Failed to open ffmpeg stdin pipe")?;

        // Buffer one full 1080p frame or 1 MiB to minimize write syscalls.
        let writer = BufWriter::with_capacity(1024 * 1024, stdin);
        Ok(Self {
            child,
            stdin: Some(writer),
        })
    }

    pub fn write_frame(&mut self, rgba: &[u8]) -> Result<()> {
        let stdin = self.stdin.as_mut().context("ffmpeg stdin already closed")?;
        stdin
            .write_all(rgba)
            .context("Failed writing raw RGBA frame to ffmpeg stdin")
    }

    pub fn finish(mut self) -> Result<()> {
        if let Some(mut stdin) = self.stdin.take() {
            stdin.flush().context("Failed flushing ffmpeg stdin")?;
            drop(stdin);
        }
        let output = self
            .child
            .wait_with_output()
            .context("Failed waiting on ffmpeg child process")?;
        if !output.status.success() {
            let stderr = String::from_utf8_lossy(&output.stderr);
            bail!(
                "ffmpeg exited with status {}: {}",
                output.status,
                stderr.trim()
            );
        }
        Ok(())
    }
}

/// Write a single RGBA8 frame to disk as a PNG file (`frame_{idx:03}.png` or caller-specified path).
pub fn write_png_rgba(path: &Path, width: u32, height: u32, rgba: &[u8]) -> Result<()> {
    if let Some(parent) = path.parent()
        && !parent.as_os_str().is_empty()
    {
        std::fs::create_dir_all(parent)
            .with_context(|| format!("Failed to create PNG directory {}", parent.display()))?;
    }
    let file = File::create(path)
        .with_context(|| format!("Failed creating PNG file {}", path.display()))?;
    let w = BufWriter::new(file);
    let mut encoder = png::Encoder::new(w, width, height);
    encoder.set_color(png::ColorType::Rgba);
    encoder.set_depth(png::BitDepth::Eight);
    let mut writer = encoder.write_header().context("PNG header write failed")?;
    writer
        .write_image_data(rgba)
        .context("PNG pixel write failed")?;
    Ok(())
}

/// Concatenate pre-rendered MP4 scene segments with zero video re-encoding (`-c:v copy`),
/// optionally muxing a mastered stereo audio track into the final container.
pub fn concat_mp4_segments(
    segments: &[std::path::PathBuf],
    audio_path: Option<&Path>,
    out_mp4: &Path,
) -> Result<()> {
    if segments.is_empty() {
        bail!("concat_mp4_segments requires at least one segment");
    }
    if let Some(parent) = out_mp4.parent()
        && !parent.as_os_str().is_empty()
    {
        std::fs::create_dir_all(parent)
            .with_context(|| format!("Failed to create output directory {}", parent.display()))?;
    }
    let list_path = out_mp4.with_extension("concat.txt");
    let mut list_body = String::new();
    for seg in segments {
        let escaped = seg.to_string_lossy().replace('\'', "'\\''");
        list_body.push_str(&format!("file '{escaped}'\n"));
    }
    std::fs::write(&list_path, &list_body)
        .with_context(|| format!("Failed writing concat list {}", list_path.display()))?;

    let mut cmd = Command::new("ffmpeg");
    cmd.args([
        "-y",
        "-hide_banner",
        "-loglevel",
        "error",
        "-f",
        "concat",
        "-safe",
        "0",
        "-i",
    ])
    .arg(&list_path);

    if let Some(ap) = audio_path {
        cmd.arg("-i").arg(ap);
    }

    cmd.args(["-c:v", "copy", "-movflags", "+faststart"]);
    if audio_path.is_some() {
        cmd.args(["-c:a", "aac", "-b:a", "256k", "-ar", "48000", "-ac", "2", "-shortest"]);
    }
    cmd.arg(out_mp4);

    let output = cmd.output().context("Failed invoking ffmpeg concat")?;
    let _ = std::fs::remove_file(&list_path);
    if !output.status.success() {
        let stderr = String::from_utf8_lossy(&output.stderr);
        bail!("ffmpeg concat failed: {}", stderr.trim());
    }
    Ok(())
}
