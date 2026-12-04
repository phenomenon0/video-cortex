#!/usr/bin/env python3
"""
Standalone streaming weight-norm folder & safetensors exporter for Fish Audio S2 Pro DAC (codec.pth).

Features:
- Streams codec.pth via torch.load(..., map_location="cpu", mmap=True, weights_only=True)
  without instantiating any PyTorch model (peak host RAM < 400 MiB).
- Folds both legacy weight_norm (*.weight_g + *.weight_v -> *.weight) and
  parametrization weight_norm (*.parametrizations.weight.original0/original1 -> *.weight)
  using PyTorch's exact torch._weight_norm(v, g, dim=0) in fp32.
- Drops non-persistent runtime buffers (*.freqs_cis, *.causal_mask) that are computed on-the-fly.
- Streams output directly into a 64-byte-aligned .safetensors file + JSON manifest.
"""

import argparse
import ctypes
import json
import os
import struct
import sys
import time
from pathlib import Path

import torch


MADV_DONTNEED = 4
PAGE_SIZE = os.sysconf("SC_PAGE_SIZE")

try:
    _libc = ctypes.CDLL("libc.so.6", use_errno=True)
    _libc.madvise.argtypes = [ctypes.c_void_p, ctypes.c_size_t, ctypes.c_int]
    _libc.madvise.restype = ctypes.c_int
except Exception:
    _libc = None


def drop_tensor_mmap_pages(t: torch.Tensor) -> None:
    """Release file-backed mmap PTEs for interior full pages of tensor t to keep VmRSS/VmHWM low."""
    if _libc is None or not t.is_cpu or t.numel() == 0:
        return
    ptr = t.data_ptr()
    nbytes = t.numel() * t.element_size()
    start = (ptr + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1)
    end = (ptr + nbytes) & ~(PAGE_SIZE - 1)
    if end > start:
        _libc.madvise(ctypes.c_void_p(start), ctypes.c_size_t(end - start), MADV_DONTNEED)


def read_vmhwm_mib() -> float:
    """Read Linux process peak resident set size (VmHWM) in MiB."""
    try:
        with open("/proc/self/status", "r") as f:
            for line in f:
                if line.startswith("VmHWM:"):
                    kb = int(line.split()[1])
                    return kb / 1024.0
    except Exception:
        pass
    return -1.0


def read_vmrss_mib() -> float:
    try:
        with open("/proc/self/status", "r") as f:
            for line in f:
                if line.startswith("VmRSS:"):
                    kb = int(line.split()[1])
                    return kb / 1024.0
    except Exception:
        pass
    return -1.0


ST_DTYPE_INFO = {
    torch.float32: ("F32", 4),
    torch.bfloat16: ("BF16", 2),
    torch.float16: ("F16", 2),
    torch.int64: ("I64", 8),
    torch.int32: ("I32", 4),
    torch.bool: ("BOOL", 1),
}


def should_keep_fp32(name: str, shape: tuple) -> bool:
    """Always preserve Snake1d alpha, norms, LayerScale gamma, biases, and codebooks in fp32."""
    if len(shape) <= 1:
        return True
    if name.endswith(".alpha") or name.endswith(".gamma") or name.endswith(".bias"):
        return True
    if ".norm." in name or "_norm." in name or ".codebook." in name:
        return True
    return False


def choose_out_dtype(name: str, shape: tuple, target_mode: str) -> torch.dtype:
    if target_mode == "fp32":
        return torch.float32
    if should_keep_fp32(name, shape):
        return torch.float32
    if target_mode == "bf16":
        return torch.bfloat16
    if target_mode == "fp16":
        return torch.float16
    raise ValueError(f"Unsupported dtype mode: {target_mode}")


def unwrap_state_dict(sd: dict) -> dict:
    if "state_dict" in sd and isinstance(sd["state_dict"], dict):
        sd = sd["state_dict"]
    if any(k.startswith("generator.") for k in sd):
        sd = {k[len("generator."):]: v for k, v in sd.items() if k.startswith("generator.")}
    return sd


def plan_export(sd: dict, target_mode: str):
    """Build export plan from metadata ONLY without faulting tensor pages."""
    keys = list(sd.keys())
    key_set = set(keys)
    consumed = set()
    dropped = []
    plan = []
    folded_legacy = 0
    folded_param = 0

    for k in keys:
        if k in consumed:
            continue

        # Drop non-persistent runtime-computed buffers
        if k.endswith(".freqs_cis") or k.endswith(".causal_mask"):
            t = sd[k]
            dropped.append({
                "name": k,
                "shape": list(t.shape),
                "dtype": str(t.dtype),
                "nbytes": int(t.numel() * t.element_size()),
            })
            consumed.add(k)
            continue

        # Legacy weight_norm: *.weight_g + *.weight_v -> *.weight
        if k.endswith(".weight_g"):
            prefix = k[:-len(".weight_g")]
            vk = prefix + ".weight_v"
            if vk not in key_set:
                raise RuntimeError(f"Missing paired weight_v for {k}")
            tg, tv = sd[k], sd[vk]
            assert tg.ndim == tv.ndim and tg.shape[0] == tv.shape[0] and all(s == 1 for s in tg.shape[1:]), (
                f"Unexpected legacy weight_norm shapes for {prefix}: g={tuple(tg.shape)}, v={tuple(tv.shape)}"
            )
            out_name = prefix + ".weight"
            out_shape = tuple(tv.shape)
            out_dtype = choose_out_dtype(out_name, out_shape, target_mode)
            plan.append({
                "name": out_name,
                "shape": list(out_shape),
                "out_dtype": out_dtype,
                "kind": "wn_legacy",
                "src_g": k,
                "src_v": vk,
            })
            consumed.add(k)
            consumed.add(vk)
            folded_legacy += 1
            continue

        if k.endswith(".weight_v"):
            prefix = k[:-len(".weight_v")]
            gk = prefix + ".weight_g"
            if gk in key_set:
                # Will be or was handled by weight_g branch
                if gk not in consumed:
                    tg, tv = sd[gk], sd[k]
                    assert tg.ndim == tv.ndim and tg.shape[0] == tv.shape[0] and all(s == 1 for s in tg.shape[1:])
                    out_name = prefix + ".weight"
                    out_shape = tuple(tv.shape)
                    out_dtype = choose_out_dtype(out_name, out_shape, target_mode)
                    plan.append({
                        "name": out_name,
                        "shape": list(out_shape),
                        "out_dtype": out_dtype,
                        "kind": "wn_legacy",
                        "src_g": gk,
                        "src_v": k,
                    })
                    consumed.add(gk)
                    consumed.add(k)
                    folded_legacy += 1
                continue

        # Parametrized weight_norm: *.parametrizations.weight.original0 + original1 -> *.weight
        if k.endswith(".parametrizations.weight.original0"):
            prefix = k[:-len(".parametrizations.weight.original0")]
            vk = prefix + ".parametrizations.weight.original1"
            if vk not in key_set:
                raise RuntimeError(f"Missing paired original1 for {k}")
            tg, tv = sd[k], sd[vk]
            assert tg.ndim == tv.ndim and tg.shape[0] == tv.shape[0] and all(s == 1 for s in tg.shape[1:]), (
                f"Unexpected parametrized weight_norm shapes for {prefix}: g={tuple(tg.shape)}, v={tuple(tv.shape)}"
            )
            out_name = prefix + ".weight"
            out_shape = tuple(tv.shape)
            out_dtype = choose_out_dtype(out_name, out_shape, target_mode)
            plan.append({
                "name": out_name,
                "shape": list(out_shape),
                "out_dtype": out_dtype,
                "kind": "wn_param",
                "src_g": k,
                "src_v": vk,
            })
            consumed.add(k)
            consumed.add(vk)
            folded_param += 1
            continue

        if k.endswith(".parametrizations.weight.original1"):
            prefix = k[:-len(".parametrizations.weight.original1")]
            gk = prefix + ".parametrizations.weight.original0"
            if gk in key_set:
                if gk not in consumed:
                    tg, tv = sd[gk], sd[k]
                    assert tg.ndim == tv.ndim and tg.shape[0] == tv.shape[0] and all(s == 1 for s in tg.shape[1:])
                    out_name = prefix + ".weight"
                    out_shape = tuple(tv.shape)
                    out_dtype = choose_out_dtype(out_name, out_shape, target_mode)
                    plan.append({
                        "name": out_name,
                        "shape": list(out_shape),
                        "out_dtype": out_dtype,
                        "kind": "wn_param",
                        "src_g": gk,
                        "src_v": k,
                    })
                    consumed.add(gk)
                    consumed.add(k)
                    folded_param += 1
                continue

        # Regular passthrough tensor
        t = sd[k]
        out_shape = tuple(t.shape)
        out_dtype = choose_out_dtype(k, out_shape, target_mode)
        plan.append({
            "name": k,
            "shape": list(out_shape),
            "out_dtype": out_dtype,
            "kind": "copy",
            "src": k,
        })
        consumed.add(k)

    assert len(consumed) == len(keys), f"Unconsumed keys: {len(keys) - len(consumed)}"
    return plan, dropped, folded_legacy, folded_param


def export_codec(input_path: Path, output_path: Path, manifest_path: Path, target_mode: str) -> None:
    t0 = time.perf_counter()
    output_path.parent.mkdir(parents=True, exist_ok=True)
    manifest_path.parent.mkdir(parents=True, exist_ok=True)

    sd = torch.load(str(input_path), map_location="cpu", mmap=True, weights_only=True)
    sd = unwrap_state_dict(sd)
    n_source = len(sd)

    plan, dropped, folded_legacy, folded_param = plan_export(sd, target_mode)

    # Compute exact byte offsets (64-byte aligned per tensor for fast GPU H2D DMA / alignment)
    header_dict = {
        "__metadata__": {
            "format": "fish_s2_dac_folded",
            "dtype_mode": target_mode,
            "source_tensors": str(n_source),
            "folded_legacy_wn": str(folded_legacy),
            "folded_param_wn": str(folded_param),
            "dropped_buffers": str(len(dropped)),
            "sample_rate": "44100",
            "frame_length": "2048",
            "num_codebooks": "10",
            "semantic_codebook_size": "4096",
            "residual_codebook_size": "1024",
            "codebook_dim": "8",
        }
    }

    manifest_tensors = []
    offset = 0
    for idx, item in enumerate(plan):
        st_dtype, elem_size = ST_DTYPE_INFO[item["out_dtype"]]
        numel = 1
        for d in item["shape"]:
            numel *= d
        nbytes = numel * elem_size
        start = offset
        end = start + nbytes
        # Note: safetensors spec requires contiguous data_offsets with NO gaps between tensors
        # (verified by safetensors Rust deserializer), so offsets are strictly packed!
        header_dict[item["name"]] = {
            "dtype": st_dtype,
            "shape": item["shape"],
            "data_offsets": [start, end],
        }
        entry = {
            "index": idx,
            "name": item["name"],
            "shape": item["shape"],
            "dtype": st_dtype,
            "nbytes": nbytes,
            "offset_start": start,
            "offset_end": end,
            "kind": item["kind"],
        }
        if item["kind"] != "copy":
            entry["folded_from"] = [item["src_g"], item["src_v"]]
        manifest_tensors.append(entry)
        offset = end

    header_bytes = json.dumps(header_dict, separators=(",", ":")).encode("utf-8")
    # Pad header JSON with trailing spaces so (8 + header_len) is 64-byte aligned
    rem = (8 + len(header_bytes)) % 64
    if rem != 0:
        header_bytes += b" " * (64 - rem)
    header_len = len(header_bytes)

    tmp_out = output_path.with_suffix(output_path.suffix + ".tmp")
    with open(tmp_out, "wb", buffering=1024 * 1024) as f:
        f.write(struct.pack("<Q", header_len))
        f.write(header_bytes)
        out_fd = f.fileno()
        written_since_advise = 0

        for idx, item in enumerate(plan):
            out_dtype = item["out_dtype"]
            if item["kind"] in ("wn_legacy", "wn_param"):
                tg = sd[item["src_g"]]
                tv = sd[item["src_v"]]
                with torch.no_grad():
                    w = torch._weight_norm(tv.float(), tg.float(), dim=0)
                    if out_dtype != torch.float32:
                        w = w.to(out_dtype)
                    w = w.contiguous()
                drop_tensor_mmap_pages(tg)
                drop_tensor_mmap_pages(tv)
                raw = memoryview(w.reshape(-1).view(torch.uint8).numpy())
                f.write(raw)
                nbytes = raw.nbytes
                del raw, w
            else:
                ts = sd[item["src"]]
                if ts.dtype == out_dtype and ts.is_contiguous():
                    raw = memoryview(ts.reshape(-1).view(torch.uint8).numpy())
                    f.write(raw)
                    nbytes = raw.nbytes
                    del raw
                    drop_tensor_mmap_pages(ts)
                else:
                    with torch.no_grad():
                        w = ts.to(out_dtype).contiguous()
                    drop_tensor_mmap_pages(ts)
                    raw = memoryview(w.reshape(-1).view(torch.uint8).numpy())
                    f.write(raw)
                    nbytes = raw.nbytes
                    del raw, w

            written_since_advise += nbytes
            if written_since_advise >= 64 * 1024 * 1024:
                f.flush()
                try:
                    os.posix_fadvise(out_fd, 0, 0, os.POSIX_FADV_DONTNEED)
                except OSError:
                    pass
                written_since_advise = 0

        f.flush()
        os.fsync(out_fd)

    os.replace(tmp_out, output_path)
    file_size = output_path.stat().st_size
    assert file_size == 8 + header_len + offset, f"Size mismatch: {file_size} vs {8 + header_len + offset}"

    elapsed = time.perf_counter() - t0
    peak_rss = read_vmhwm_mib()
    cur_rss = read_vmrss_mib()

    manifest = {
        "source": str(input_path),
        "output": str(output_path),
        "dtype_mode": target_mode,
        "source_tensor_count": n_source,
        "dropped_buffer_count": len(dropped),
        "dropped_buffers": dropped,
        "folded_legacy_wn_pairs": folded_legacy,
        "folded_param_wn_pairs": folded_param,
        "total_folded_wn_pairs": folded_legacy + folded_param,
        "output_tensor_count": len(plan),
        "header_bytes": header_len,
        "data_bytes": offset,
        "file_size_bytes": file_size,
        "export_seconds": round(elapsed, 3),
        "peak_rss_mib": round(peak_rss, 2),
        "final_rss_mib": round(cur_rss, 2),
        "tensors": manifest_tensors,
    }
    with open(manifest_path, "w") as mf:
        json.dump(manifest, mf, indent=2)

    print(
        f"[export_dac_safetensors] OK: {n_source} -> {len(plan)} tensors "
        f"(folded {folded_legacy} legacy + {folded_param} param WN pairs, "
        f"dropped {len(dropped)} runtime buffers)"
    )
    print(
        f"[export_dac_safetensors] file={output_path} size={file_size / (1024*1024):.2f} MiB "
        f"({file_size} bytes), header={header_len} B, time={elapsed:.2f}s"
    )
    print(
        f"[export_dac_safetensors] host RAM: VmHWM={peak_rss:.2f} MiB, VmRSS={cur_rss:.2f} MiB"
    )
    print(f"[export_dac_safetensors] manifest={manifest_path}")


def main() -> int:
    p = argparse.ArgumentParser(description="Fold weight_norm and export Fish S2 Pro DAC codec to safetensors")
    default_model_dir = Path(os.environ.get("FISH_S2_MODEL_DIR", "./fish-s2-pro"))
    p.add_argument("--input", type=Path, default=default_model_dir / "codec.pth")
    p.add_argument("--output", type=Path, default=Path("/var/tmp/fish-s2-cuda-build/codec_folded.safetensors"))
    p.add_argument("--manifest", type=Path, default=Path("/var/tmp/fish-s2-cuda-build/codec_manifest.json"))
    p.add_argument("--dtype", choices=["fp32", "bf16", "fp16"], default="fp32")
    args = p.parse_args()

    export_codec(args.input, args.output, args.manifest, args.dtype)
    return 0


if __name__ == "__main__":
    sys.exit(main())
