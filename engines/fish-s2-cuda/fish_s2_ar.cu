// fish_s2_ar.cu — Standalone Pure-CUDA Dual-AR Slow+Fast Transformer for Fish Audio S2 Pro
// Zero PyTorch, zero cuBLAS, zero Eureka Desktop dependencies. Target: sm_86+ (RTX 3090).
//
// Architecture (exact Fish Audio S2 Pro / fish_qwen3_omni DualARTransformer):
//   - Slow Backbone (36 layers, Qwen3-4B exact):
//       dim=2560, Hq=32, Hkv=8, D=128, intermediate=9728, QK-RMSNorm(eps=1e-6),
//       interleaved adjacent-pair RoPE(base=1e6), SwiGLU(w1=gate, w3=up, w2=down),
//       tied LM head (vocab=155776), 10-codebook sum + 1/sqrt(11) scaling on semantic tokens.
//   - Fast Audio Decoder (4 layers, inner 10-codebook AR):
//       dim=2560, Hq=32, Hkv=8, D=128, intermediate=9728, NO QK-Norm,
//       interleaved RoPE(base=1e6), fast_embeddings[4096, 2560], fast_output[4096, 2560],
//       conditioned at pos=0 on post-norm slow hidden state (norm_fastlayer_input=True).

#define _POSIX_C_SOURCE 200809L
#include "fish_s2_ar.cuh"
#include "st_loader.h"

#include <cuda_bf16.h>
#include <float.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

// ===========================================================================
// Timing, Memory Receipts & Error Macros
// ===========================================================================
static double now_ms(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (double)ts.tv_sec * 1e3 + (double)ts.tv_nsec * 1e-6;
}

static void read_proc_mem_mib(double *out_vmhwm_mib, double *out_vmrss_mib) {
  *out_vmhwm_mib = -1.0;
  *out_vmrss_mib = -1.0;
  FILE *f = fopen("/proc/self/status", "r");
  if (!f) return;
  char line[256];
  while (fgets(line, sizeof line, f)) {
    unsigned long kb = 0;
    if (sscanf(line, "VmHWM: %lu kB", &kb) == 1) *out_vmhwm_mib = (double)kb / 1024.0;
    else if (sscanf(line, "VmRSS: %lu kB", &kb) == 1) *out_vmrss_mib = (double)kb / 1024.0;
  }
  fclose(f);
}

#define CUDA_CHECK(call) do {                                               \
  cudaError_t _e = (call);                                                  \
  if (_e != cudaSuccess) {                                                  \
    fprintf(stderr, "[fish_s2_ar] CUDA error %s at %s:%d\n",                \
            cudaGetErrorString(_e), __FILE__, __LINE__);                    \
    return -1;                                                              \
  }                                                                         \
} while (0)

// ===========================================================================
// Low-level Device Intrinsics (sm_86+)
// ===========================================================================
static __device__ __forceinline__ float d_bf16_to_f32(uint16_t b) {
  return __uint_as_float(((uint32_t)b) << 16);
}

static __device__ __forceinline__ uint16_t d_f32_to_bf16(float f) {
  __nv_bfloat16 b = __float2bfloat16_rn(f);
  uint16_t u;
  memcpy(&u, &b, 2);
  return u;
}

static __device__ __forceinline__ float d_bf16_round(float f) {
  return d_bf16_to_f32(d_f32_to_bf16(f));
}

static __device__ __forceinline__ uint32_t d_pack_bf16x2(float lo, float hi) {
  uint16_t u0 = d_f32_to_bf16(lo);
  uint16_t u1 = d_f32_to_bf16(hi);
  return ((uint32_t)u1 << 16) | (uint32_t)u0;
}

static __device__ __forceinline__ float d_silu(float x) {
  return x / (1.0f + expf(-x));
}

static __device__ __forceinline__ float d_warp_sum(float v) {
  #pragma unroll
  for (int off = 16; off > 0; off >>= 1) {
    v += __shfl_xor_sync(0xffffffffu, v, off);
  }
  return v;
}

static __device__ __forceinline__ void d_mma_bf16(
    float d[4], const uint32_t a[4], uint32_t b0, uint32_t b1) {
  asm volatile(
      "mma.sync.aligned.m16n8k16.row.col.f32.bf16.bf16.f32 "
      "{%0,%1,%2,%3}, {%4,%5,%6,%7}, {%8,%9}, {%0,%1,%2,%3};\n"
      : "+f"(d[0]), "+f"(d[1]), "+f"(d[2]), "+f"(d[3])
      : "r"(a[0]), "r"(a[1]), "r"(a[2]), "r"(a[3]), "r"(b0), "r"(b1));
}

static __device__ __forceinline__ void d_cp_async_16(
    void *smem_ptr, const void *gmem_ptr, int pred) {
  uint32_t smem_addr = static_cast<uint32_t>(__cvta_generic_to_shared(smem_ptr));
  int src_bytes = pred ? 16 : 0;
  asm volatile(
      "cp.async.cg.shared.global [%0], [%1], 16, %2;\n"
      :: "r"(smem_addr), "l"(gmem_ptr), "r"(src_bytes) : "memory");
}

static __device__ __forceinline__ void d_cp_async_commit(void) {
  asm volatile("cp.async.commit_group;\n" ::: "memory");
}

template <int N>
static __device__ __forceinline__ void d_cp_async_wait(void) {
  asm volatile("cp.async.wait_group %0;\n" :: "n"(N) : "memory");
}

// ===========================================================================
// 1. Conversion, RoPE Precompute & Embedding Kernels
// ===========================================================================
__global__ void k_bf16_to_f32(const uint16_t *src, float *dst, size_t n) {
  size_t i = (size_t)blockIdx.x * blockDim.x + threadIdx.x;
  if (i < n) dst[i] = d_bf16_to_f32(src[i]);
}

__global__ void k_f32_to_bf16(const float *src, uint16_t *dst, size_t n) {
  size_t i = (size_t)blockIdx.x * blockDim.x + threadIdx.x;
  if (i < n) dst[i] = d_f32_to_bf16(src[i]);
}

// Match llama.py precompute_freqs_cis: freqs_cis computed in f64/f32 then cast to bf16
__global__ void k_precompute_rope(
    float *cos_tbl, float *sin_tbl, int max_seq, int head_dim, double base) {
  int pos = blockIdx.x;
  int j = threadIdx.x; // 0 .. head_dim/2 - 1
  int half = head_dim >> 1;
  if (pos >= max_seq || j >= half) return;
  double freq = 1.0 / pow(base, (double)(2 * j) / (double)head_dim);
  double ang = (double)pos * freq;
  float cs = d_bf16_round((float)cos(ang));
  float sn = d_bf16_round((float)sin(ang));
  cos_tbl[(long)pos * half + j] = cs;
  sin_tbl[(long)pos * half + j] = sn;
}

// Dual-AR slow embedding: x[t] = emb[tok] + mask*(sum_{i=0..9} cb_emb[i*4096 + c_i]), scaled by 1/sqrt(11)
__global__ void k_embed_dual_ar(
    const int32_t *__restrict__ inp_11xL,
    const uint16_t *__restrict__ emb_w,
    const uint16_t *__restrict__ cb_emb_w,
    float *__restrict__ x_out,
    int L, int dim, int vocab_size, int num_cb, int cb_size,
    int sem_begin, int sem_end, int scale_cb, int exact_bf16) {
  long idx = (long)blockIdx.x * blockDim.x + threadIdx.x;
  long tot = (long)L * dim;
  if (idx >= tot) return;
  int t = (int)(idx / dim);
  int c = (int)(idx % dim);
  int tok = inp_11xL[t];
  if (tok < 0) tok = 0;
  if (tok >= vocab_size) tok = vocab_size - 1;
  float acc = d_bf16_to_f32(emb_w[(long)tok * dim + c]);

  if (tok >= sem_begin && tok <= sem_end) {
    float vq_sum = 0.0f;
    for (int i = 0; i < num_cb; i++) {
      int code = inp_11xL[(long)(i + 1) * L + t];
      if (code < 0) code = 0;
      if (code >= cb_size) code = cb_size - 1;
      vq_sum += d_bf16_to_f32(cb_emb_w[(long)(i * cb_size + code) * dim + c]);
    }
    if (exact_bf16) {
      vq_sum = d_bf16_round(vq_sum);
      acc = d_bf16_round(acc + vq_sum);
      if (scale_cb) {
        acc = d_bf16_round(acc / sqrtf((float)(num_cb + 1)));
      }
    } else {
      acc += vq_sum;
      if (scale_cb) {
        acc *= rsqrtf((float)(num_cb + 1));
      }
    }
  }
  x_out[idx] = acc;
}

// Fast decoder embedding lookup for single codebook token (k = 1..9)
__global__ void k_embed_fast_one(
    const uint16_t *__restrict__ fast_emb_w,
    float *__restrict__ x_out,
    int code, int dim, int cb_size) {
  int c = blockIdx.x * blockDim.x + threadIdx.x;
  if (c >= dim) return;
  if (code < 0) code = 0;
  if (code >= cb_size) code = cb_size - 1;
  x_out[c] = d_bf16_to_f32(fast_emb_w[(long)code * dim + c]);
}

// ===========================================================================
// 2. RMSNorm & Elementwise Kernels
// ===========================================================================
__global__ void k_rmsnorm(
    const float *__restrict__ x,
    const float *__restrict__ w,
    uint16_t *__restrict__ y_bf16,
    float *__restrict__ y_f32,
    int rows, int dim, float eps, int exact_bf16) {
  int r = blockIdx.x;
  if (r >= rows) return;
  const float *xr = x + (long)r * dim;
  float ss = 0.0f;
  for (int c = threadIdx.x; c < dim; c += blockDim.x) {
    float v = xr[c];
    ss += v * v;
  }
  __shared__ float sm[32];
  ss = d_warp_sum(ss);
  if ((threadIdx.x & 31) == 0) sm[threadIdx.x >> 5] = ss;
  __syncthreads();
  if (threadIdx.x < 32) {
    float t = (threadIdx.x < (blockDim.x >> 5)) ? sm[threadIdx.x] : 0.0f;
    t = d_warp_sum(t);
    if (threadIdx.x == 0) sm[0] = rsqrtf(t / (float)dim + eps);
  }
  __syncthreads();
  float inv = sm[0];
  uint16_t *yr_bf = y_bf16 ? (y_bf16 + (long)r * dim) : NULL;
  float    *yr_f  = y_f32  ? (y_f32  + (long)r * dim) : NULL;
  for (int c = threadIdx.x; c < dim; c += blockDim.x) {
    float nrm = xr[c] * inv;
    if (exact_bf16) nrm = d_bf16_round(nrm);
    float out = nrm * w[c];
    if (exact_bf16) out = d_bf16_round(out);
    if (yr_bf) yr_bf[c] = d_f32_to_bf16(out);
    if (yr_f)  yr_f[c]  = out;
  }
}

__global__ void k_add_residual(float *dst, const float *src, long n, int exact_bf16) {
  long i = (long)blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= n) return;
  if (exact_bf16) {
    dst[i] = d_bf16_round(d_bf16_round(dst[i]) + d_bf16_round(src[i]));
  } else {
    dst[i] += src[i];
  }
}

__global__ void k_swiglu_pair_bf16(
    const float *__restrict__ gate, const float *__restrict__ up,
    uint16_t *__restrict__ out, long n, int exact_bf16) {
  long i = (long)blockIdx.x * blockDim.x + threadIdx.x;
  if (i >= n) return;
  float g = gate[i];
  float u = up[i];
  if (exact_bf16) {
    g = d_bf16_round(g);
    u = d_bf16_round(u);
    float sg = d_bf16_round(d_silu(g));
    out[i] = d_f32_to_bf16(sg * u);
  } else {
    out[i] = d_f32_to_bf16(d_silu(g) * u);
  }
}

// ===========================================================================
// 3. High-Throughput Decode BF16 GEMV Kernels (M = 1, 936 GB/s DRAM Tuned)
// ===========================================================================
static __device__ __forceinline__ float dot_uint4_bf16(uint4 xv, uint4 wv) {
  float a = 0.0f;
  // Unpack 4 x uint32 (each holds 2 little-endian BF16s: lo = <<16, hi = &0xFFFF0000)
  a = fmaf(__uint_as_float(xv.x << 16),          __uint_as_float(wv.x << 16),          a);
  a = fmaf(__uint_as_float(xv.x & 0xFFFF0000u),  __uint_as_float(wv.x & 0xFFFF0000u),  a);
  a = fmaf(__uint_as_float(xv.y << 16),          __uint_as_float(wv.y << 16),          a);
  a = fmaf(__uint_as_float(xv.y & 0xFFFF0000u),  __uint_as_float(wv.y & 0xFFFF0000u),  a);
  a = fmaf(__uint_as_float(xv.z << 16),          __uint_as_float(wv.z << 16),          a);
  a = fmaf(__uint_as_float(xv.z & 0xFFFF0000u),  __uint_as_float(wv.z & 0xFFFF0000u),  a);
  a = fmaf(__uint_as_float(xv.w << 16),          __uint_as_float(wv.w << 16),          a);
  a = fmaf(__uint_as_float(xv.w & 0xFFFF0000u),  __uint_as_float(wv.w & 0xFFFF0000u),  a);
  return a;
}

// 2 output rows per warp (reuses X loads 2x and doubles memory-level parallelism!)
// Optional fused residual add into res_f32 (if non-NULL).
__global__ void __launch_bounds__(128) k_gemv_bf16_m1_2r(
    const uint16_t *__restrict__ X,
    const uint16_t *__restrict__ W,
    float *__restrict__ Y_f32,
    float *__restrict__ res_f32,
    int N, int K, int exact_bf16) {
  const int warp = threadIdx.x >> 5;
  const int lane = threadIdx.x & 31;
  const int n0 = (blockIdx.x * 4 + warp) * 2;
  if (n0 >= N) return;
  const int n1 = n0 + 1;
  const bool has_n1 = (n1 < N);

  const uint4 *x4 = (const uint4 *)X;
  const uint4 *w0 = (const uint4 *)(W + (long)n0 * K);
  const uint4 *w1 = has_n1 ? (const uint4 *)(W + (long)n1 * K) : w0;
  const int k8 = K >> 3;

  float acc0 = 0.0f;
  float acc1 = 0.0f;

  for (int i = lane; i < k8; i += 32) {
    uint4 xv = x4[i];
    uint4 v0 = w0[i];
    acc0 += dot_uint4_bf16(xv, v0);
    if (has_n1) {
      uint4 v1 = w1[i];
      acc1 += dot_uint4_bf16(xv, v1);
    }
  }

  acc0 = d_warp_sum(acc0);
  if (has_n1) acc1 = d_warp_sum(acc1);

  if (lane == 0) {
    if (exact_bf16) {
      acc0 = d_bf16_round(acc0);
      if (has_n1) acc1 = d_bf16_round(acc1);
    }
    if (res_f32) {
      if (exact_bf16) {
        res_f32[n0] = d_bf16_round(d_bf16_round(res_f32[n0]) + acc0);
        if (has_n1) res_f32[n1] = d_bf16_round(d_bf16_round(res_f32[n1]) + acc1);
      } else {
        res_f32[n0] += acc0;
        if (has_n1) res_f32[n1] += acc1;
      }
    }
    if (Y_f32) {
      Y_f32[n0] = acc0;
      if (has_n1) Y_f32[n1] = acc1;
    }
  }
}

// Fused W1 (gate) + W3 (up) + SwiGLU GEMV for M=1 (reads X once, zero intermediate buffers!)
__global__ void __launch_bounds__(128) k_gemv_swiglu_bf16_m1(
    const uint16_t *__restrict__ X,
    const uint16_t *__restrict__ W1,
    const uint16_t *__restrict__ W3,
    uint16_t *__restrict__ out_bf16,
    int N, int K, int exact_bf16) {
  const int warp = threadIdx.x >> 5;
  const int lane = threadIdx.x & 31;
  const int n = blockIdx.x * 4 + warp;
  if (n >= N) return;

  const uint4 *x4  = (const uint4 *)X;
  const uint4 *w1p = (const uint4 *)(W1 + (long)n * K);
  const uint4 *w3p = (const uint4 *)(W3 + (long)n * K);
  const int k8 = K >> 3;

  float g = 0.0f;
  float u = 0.0f;

  for (int i = lane; i < k8; i += 32) {
    uint4 xv = x4[i];
    uint4 a1 = w1p[i];
    uint4 a3 = w3p[i];
    g += dot_uint4_bf16(xv, a1);
    u += dot_uint4_bf16(xv, a3);
  }

  g = d_warp_sum(g);
  u = d_warp_sum(u);

  if (lane == 0) {
    float val;
    if (exact_bf16) {
      g = d_bf16_round(g);
      u = d_bf16_round(u);
      val = d_bf16_round(d_silu(g)) * u;
    } else {
      val = d_silu(g) * u;
    }
    out_bf16[n] = d_f32_to_bf16(val);
  }
}

// Constrained Slow LM Head GEMV: computes ONLY the (n_sem + 1) allowed tokens:
//   logits_sem[0 .. n_sem-1] -> W_emb[sem_begin + i]
//   logits_sem[n_sem]        -> W_emb[im_end_id]
// 100% mathematically identical to computing all 155,776 logits + semantic_logit_bias,
// while reading 21 MB instead of 798 MB per decode step!
__global__ void __launch_bounds__(128) k_gemv_lm_constrained(
    const uint16_t *__restrict__ X,
    const uint16_t *__restrict__ W_emb,
    float *__restrict__ logits_sem,
    int sem_begin, int n_sem, int im_end_id, int K, int exact_bf16) {
  const int warp = threadIdx.x >> 5;
  const int lane = threadIdx.x & 31;
  const int idx = blockIdx.x * 4 + warp;
  const int total = n_sem + 1;
  if (idx >= total) return;

  const int row = (idx < n_sem) ? (sem_begin + idx) : im_end_id;
  const uint4 *x4 = (const uint4 *)X;
  const uint4 *wr = (const uint4 *)(W_emb + (long)row * K);
  const int k8 = K >> 3;

  float acc = 0.0f;
  for (int i = lane; i < k8; i += 32) {
    acc += dot_uint4_bf16(x4[i], wr[i]);
  }
  acc = d_warp_sum(acc);
  if (lane == 0) {
    logits_sem[idx] = exact_bf16 ? d_bf16_round(acc) : acc;
  }
}

// Extract constrained 4097 logits from full 155,776 vocab logits on GPU
__global__ void k_extract_sem_logits(
    const float *__restrict__ full_logits,
    float *__restrict__ sem_logits,
    int sem_begin, int n_sem, int im_end_id) {
  int i = blockIdx.x * blockDim.x + threadIdx.x;
  if (i < n_sem) {
    sem_logits[i] = full_logits[sem_begin + i];
  } else if (i == n_sem) {
    sem_logits[n_sem] = full_logits[im_end_id];
  }
}

// ===========================================================================
// 4. TensorCore BF16 GEMM Kernels (M > 1 Prefill, Native PTX m16n8k16)
// ===========================================================================
__global__ void __launch_bounds__(128) k_gemv_bf16_small_m(
    const uint16_t *__restrict__ X, const uint16_t *__restrict__ W,
    float *__restrict__ Y_f32, int M, int N, int K) {
  const int warp = threadIdx.x >> 5;
  const int lane = threadIdx.x & 31;
  const int n = blockIdx.x * 4 + warp;
  if (n >= N) return;

  const uint4 *wr = (const uint4 *)(W + (long)n * K);
  const int k8 = K >> 3;
  float acc[4] = {0.0f, 0.0f, 0.0f, 0.0f};

  for (int i = lane; i < k8; i += 32) {
    uint4 wv = wr[i];
    #pragma unroll
    for (int m = 0; m < 4; m++) {
      if (m < M) {
        uint4 xv = ((const uint4 *)(X + (long)m * K))[i];
        acc[m] += dot_uint4_bf16(xv, wv);
      }
    }
  }
  #pragma unroll
  for (int m = 0; m < 4; m++) {
    if (m < M) {
      float sum = d_warp_sum(acc[m]);
      if (lane == 0) Y_f32[(long)m * N + n] = sum;
    }
  }
}

__global__ void __launch_bounds__(256, 2) k_gemm_bf16_128(
    const uint16_t *__restrict__ X, const uint16_t *__restrict__ W,
    float *__restrict__ Y_f32, int M, int N, int K) {
  constexpr int BM = 128, BN = 128, BK = 32, STRIDE = 40;
  __shared__ __align__(16) uint16_t sX[2][BM * STRIDE];
  __shared__ __align__(16) uint16_t sW[2][BN * STRIDE];

  const int n_tiles = gridDim.x;
  const int m_tiles = gridDim.y;
  const int lin = blockIdx.y * n_tiles + blockIdx.x;
  constexpr int GRP = 8;
  const int tiles_per_grp = GRP * n_tiles;
  const int grp_id = lin / tiles_per_grp;
  const int first_m = grp_id * GRP;
  const int grp_m = (m_tiles - first_m < GRP) ? (m_tiles - first_m) : GRP;
  const int in_grp = lin % tiles_per_grp;
  const int m0 = (first_m + (in_grp % grp_m)) * BM;
  const int n0 = (in_grp / grp_m) * BN;

  const int tid  = threadIdx.x;
  const int warp = tid >> 5;
  const int lane = tid & 31;
  const int g    = lane >> 2;
  const int t    = lane & 3;
  const int wm   = (warp >> 1) * 32;
  const int wn   = (warp & 1)  * 64;

  float acc[2][8][4];
  #pragma unroll
  for (int mi = 0; mi < 2; mi++)
    #pragma unroll
    for (int ni = 0; ni < 8; ni++)
      acc[mi][ni][0] = acc[mi][ni][1] = acc[mi][ni][2] = acc[mi][ni][3] = 0.0f;

  const int r0 = tid >> 2,         c0 = (tid & 3) * 8;
  const int r1 = (tid + 256) >> 2, c1 = ((tid + 256) & 3) * 8;
  const int gm0 = m0 + r0, gm1 = m0 + r1;
  const int gn0 = n0 + r0, gn1 = n0 + r1;

  {
    const int px0 = (gm0 < M) && (c0 < K);
    const int px1 = (gm1 < M) && (c1 < K);
    const int pw0 = (gn0 < N) && (c0 < K);
    const int pw1 = (gn1 < N) && (c1 < K);
    d_cp_async_16(sX[0] + r0 * STRIDE + c0, px0 ? (X + (long)gm0 * K + c0) : X, px0);
    d_cp_async_16(sX[0] + r1 * STRIDE + c1, px1 ? (X + (long)gm1 * K + c1) : X, px1);
    d_cp_async_16(sW[0] + r0 * STRIDE + c0, pw0 ? (W + (long)gn0 * K + c0) : W, pw0);
    d_cp_async_16(sW[0] + r1 * STRIDE + c1, pw1 ? (W + (long)gn1 * K + c1) : W, pw1);
    d_cp_async_commit();
  }

  int cur = 0;
  for (int kb = 0; kb < K; kb += BK) {
    const int k_next = kb + BK;
    const int has_next = (k_next < K);
    const int nxt = cur ^ 1;
    if (has_next) {
      const int px0 = (gm0 < M) && (k_next + c0 < K);
      const int px1 = (gm1 < M) && (k_next + c1 < K);
      const int pw0 = (gn0 < N) && (k_next + c0 < K);
      const int pw1 = (gn1 < N) && (k_next + c1 < K);
      d_cp_async_16(sX[nxt] + r0 * STRIDE + c0, px0 ? (X + (long)gm0 * K + k_next + c0) : X, px0);
      d_cp_async_16(sX[nxt] + r1 * STRIDE + c1, px1 ? (X + (long)gm1 * K + k_next + c1) : X, px1);
      d_cp_async_16(sW[nxt] + r0 * STRIDE + c0, pw0 ? (W + (long)gn0 * K + k_next + c0) : W, pw0);
      d_cp_async_16(sW[nxt] + r1 * STRIDE + c1, pw1 ? (W + (long)gn1 * K + k_next + c1) : W, pw1);
      d_cp_async_commit();
      d_cp_async_wait<1>();
    } else {
      d_cp_async_wait<0>();
    }
    __syncthreads();

    const uint16_t *curX = sX[cur];
    const uint16_t *curW = sW[cur];
    #pragma unroll
    for (int ks = 0; ks < 2; ks++) {
      const int ko = ks * 16;
      uint32_t a_frag[2][4];
      #pragma unroll
      for (int mi = 0; mi < 2; mi++) {
        const uint16_t *xr0 = curX + (wm + mi * 16 + g) * STRIDE + ko;
        const uint16_t *xr8 = xr0 + 8 * STRIDE;
        a_frag[mi][0] = *(const uint32_t *)(xr0 + 2 * t);
        a_frag[mi][1] = *(const uint32_t *)(xr8 + 2 * t);
        a_frag[mi][2] = *(const uint32_t *)(xr0 + 8 + 2 * t);
        a_frag[mi][3] = *(const uint32_t *)(xr8 + 8 + 2 * t);
      }
      #pragma unroll
      for (int ni = 0; ni < 8; ni++) {
        const uint16_t *wr = curW + (wn + ni * 8 + g) * STRIDE + ko;
        const uint32_t b0 = *(const uint32_t *)(wr + 2 * t);
        const uint32_t b1 = *(const uint32_t *)(wr + 8 + 2 * t);
        d_mma_bf16(acc[0][ni], a_frag[0], b0, b1);
        d_mma_bf16(acc[1][ni], a_frag[1], b0, b1);
      }
    }
    __syncthreads();
    cur = nxt;
  }

  #pragma unroll
  for (int ni = 0; ni < 8; ni++) {
    const int col = n0 + wn + ni * 8 + 2 * t;
    if (col >= N) continue;
    const bool col1_ok = (col + 1 < N);
    #pragma unroll
    for (int mi = 0; mi < 2; mi++) {
      #pragma unroll
      for (int h8 = 0; h8 < 2; h8++) {
        const int r = m0 + wm + mi * 16 + g + 8 * h8;
        if (r >= M) continue;
        const long off = (long)r * N + col;
        if (col1_ok && ((N & 1) == 0)) {
          *(float2 *)(Y_f32 + off) = make_float2(acc[mi][ni][2 * h8 + 0], acc[mi][ni][2 * h8 + 1]);
        } else {
          Y_f32[off] = acc[mi][ni][2 * h8 + 0];
          if (col1_ok) Y_f32[off + 1] = acc[mi][ni][2 * h8 + 1];
        }
      }
    }
  }
}

__global__ void __launch_bounds__(128) k_gemm_bf16_64(
    const uint16_t *__restrict__ X, const uint16_t *__restrict__ W,
    float *__restrict__ Y_f32, int M, int N, int K) {
  constexpr int BM = 64, BN = 64, BK = 32, STRIDE = 40;
  __shared__ __align__(16) uint16_t sX[BM * STRIDE];
  __shared__ __align__(16) uint16_t sW[BN * STRIDE];

  const int warp = threadIdx.x >> 5;
  const int lane = threadIdx.x & 31;
  const int g = lane >> 2;
  const int t = lane & 3;
  const int wm = (warp >> 1) * 32;
  const int wn = (warp & 1) * 32;
  const int m0 = blockIdx.y * BM;
  const int n0 = blockIdx.x * BN;

  float acc[2][4][4];
  #pragma unroll
  for (int mi = 0; mi < 2; mi++)
    #pragma unroll
    for (int ni = 0; ni < 4; ni++)
      acc[mi][ni][0] = acc[mi][ni][1] = acc[mi][ni][2] = acc[mi][ni][3] = 0.0f;

  const bool fast_k = ((K & 7) == 0) && ((((uintptr_t)X | (uintptr_t)W) & 15) == 0);
  for (int kb = 0; kb < K; kb += BK) {
    if (fast_k && (kb + BK <= K)) {
      #pragma unroll
      for (int iter = 0; iter < 2; iter++) {
        const int idx = threadIdx.x + iter * 128;
        const int r = idx >> 2;
        const int c = (idx & 3) * 8;
        uint4 vx = make_uint4(0, 0, 0, 0);
        if (m0 + r < M) vx = *(const uint4 *)(X + (long)(m0 + r) * K + kb + c);
        *(uint4 *)(sX + r * STRIDE + c) = vx;
        uint4 vw = make_uint4(0, 0, 0, 0);
        if (n0 + r < N) vw = *(const uint4 *)(W + (long)(n0 + r) * K + kb + c);
        *(uint4 *)(sW + r * STRIDE + c) = vw;
      }
    } else {
      for (int idx = threadIdx.x; idx < BM * BK; idx += 128) {
        const int r = idx / BK, c = idx % BK;
        sX[r * STRIDE + c] = (m0 + r < M && kb + c < K) ? X[(long)(m0 + r) * K + kb + c] : 0;
        sW[r * STRIDE + c] = (n0 + r < N && kb + c < K) ? W[(long)(n0 + r) * K + kb + c] : 0;
      }
    }
    __syncthreads();

    #pragma unroll
    for (int ks = 0; ks < 2; ks++) {
      const int ko = ks * 16;
      uint32_t a_frag[2][4];
      #pragma unroll
      for (int mi = 0; mi < 2; mi++) {
        const uint16_t *xr0 = sX + (wm + mi * 16 + g) * STRIDE + ko;
        const uint16_t *xr8 = xr0 + 8 * STRIDE;
        a_frag[mi][0] = *(const uint32_t *)(xr0 + 2 * t);
        a_frag[mi][1] = *(const uint32_t *)(xr8 + 2 * t);
        a_frag[mi][2] = *(const uint32_t *)(xr0 + 8 + 2 * t);
        a_frag[mi][3] = *(const uint32_t *)(xr8 + 8 + 2 * t);
      }
      #pragma unroll
      for (int ni = 0; ni < 4; ni++) {
        const uint16_t *wr = sW + (wn + ni * 8 + g) * STRIDE + ko;
        const uint32_t b0 = *(const uint32_t *)(wr + 2 * t);
        const uint32_t b1 = *(const uint32_t *)(wr + 8 + 2 * t);
        d_mma_bf16(acc[0][ni], a_frag[0], b0, b1);
        d_mma_bf16(acc[1][ni], a_frag[1], b0, b1);
      }
    }
    __syncthreads();
  }

  #pragma unroll
  for (int mi = 0; mi < 2; mi++) {
    #pragma unroll
    for (int ni = 0; ni < 4; ni++) {
      #pragma unroll
      for (int e = 0; e < 4; e++) {
        const int r = m0 + wm + mi * 16 + g + 8 * (e >> 1);
        const int c = n0 + wn + ni * 8 + 2 * t + (e & 1);
        if (r < M && c < N) Y_f32[(long)r * N + c] = acc[mi][ni][e];
      }
    }
  }
}

static void launch_gemm_bf16(
    const uint16_t *X, const uint16_t *W, float *Y_f32,
    int M, int N, int K, int exact_bf16, cudaStream_t s) {
  static int s_carveout_set = 0;
  if (!s_carveout_set) {
    cudaFuncSetAttribute(k_gemm_bf16_128,
                         cudaFuncAttributePreferredSharedMemoryCarveout,
                         cudaSharedmemCarveoutMaxShared);
    s_carveout_set = 1;
  }
  const int aligned16 = ((((uintptr_t)X | (uintptr_t)W) & 15u) == 0) && ((K & 7) == 0);
  if (M == 1 && aligned16) {
    k_gemv_bf16_m1_2r<<<(N + 7) / 8, 128, 0, s>>>(X, W, Y_f32, NULL, N, K, exact_bf16);
  } else if (M <= 4 && aligned16) {
    k_gemv_bf16_small_m<<<(N + 3) / 4, 128, 0, s>>>(X, W, Y_f32, M, N, K);
  } else if (M >= 64 && N >= 64 && aligned16 && (((M + 127) / 128) * ((N + 127) / 128) >= 32)) {
    dim3 grd((N + 127) / 128, (M + 127) / 128);
    k_gemm_bf16_128<<<grd, 256, 0, s>>>(X, W, Y_f32, M, N, K);
  } else {
    dim3 grd((N + 63) / 64, (M + 63) / 64);
    k_gemm_bf16_64<<<grd, 128, 0, s>>>(X, W, Y_f32, M, N, K);
  }
}

// ===========================================================================
// 5. Fused QK-RMSNorm + Interleaved RoPE + KV Cache Update (D = 128 exact)
//    CRITICAL: Fish Speech llama.py apply_rotary_emb uses INTERLEAVED PAIRS
//    (2*j, 2*j + 1) — NOT split-half (j, j + 64)!
// ===========================================================================
__global__ void __launch_bounds__(128) k_qk_norm_rope_kv_write(
    const float *__restrict__ qkv_f32,
    const float *__restrict__ q_norm_w, // NULL for fast layers
    const float *__restrict__ k_norm_w, // NULL for fast layers
    const float *__restrict__ rope_cos, // [max_seq, 64]
    const float *__restrict__ rope_sin, // [max_seq, 64]
    float *__restrict__ q_out,          // [L, Hq, 128]
    uint16_t *__restrict__ k_cache,     // [Hkv, max_seq, 128]
    uint16_t *__restrict__ v_cache,     // [Hkv, max_seq, 128]
    int L, int start_pos, int max_seq,
    int Hq, int Hkv, float eps, int exact_bf16) {
  const int warp_id = (blockIdx.x * (blockDim.x >> 5)) + (threadIdx.x >> 5);
  const int lane = threadIdx.x & 31;
  const int total_q  = L * Hq;
  const int total_kv = L * Hkv;
  if (warp_id >= total_q + total_kv) return;

  const int q_size   = Hq * 128;
  const int kv_size  = Hkv * 128;
  const int qkv_dim  = q_size + 2 * kv_size;
  const int p0 = lane;
  const int p1 = lane + 32;

  if (warp_id < total_q) {
    const int t = warp_id / Hq;
    const int h = warp_id % Hq;
    const int pos = start_pos + t;
    const float *qs = qkv_f32 + (long)t * qkv_dim + (long)h * 128;

    float x0 = qs[2 * p0],     x1 = qs[2 * p0 + 1];
    float x2 = qs[2 * p1],     x3 = qs[2 * p1 + 1];
    if (exact_bf16) {
      x0 = d_bf16_round(x0); x1 = d_bf16_round(x1);
      x2 = d_bf16_round(x2); x3 = d_bf16_round(x3);
    }

    if (q_norm_w) {
      float sq = x0 * x0 + x1 * x1 + x2 * x2 + x3 * x3;
      sq = d_warp_sum(sq);
      float inv = rsqrtf(sq * (1.0f / 128.0f) + eps);
      x0 = x0 * inv * q_norm_w[2 * p0];
      x1 = x1 * inv * q_norm_w[2 * p0 + 1];
      x2 = x2 * inv * q_norm_w[2 * p1];
      x3 = x3 * inv * q_norm_w[2 * p1 + 1];
      if (exact_bf16) {
        x0 = d_bf16_round(x0); x1 = d_bf16_round(x1);
        x2 = d_bf16_round(x2); x3 = d_bf16_round(x3);
      }
    }

    const float *rc = rope_cos + (long)pos * 64;
    const float *rs = rope_sin + (long)pos * 64;
    float cs0 = rc[p0], sn0 = rs[p0];
    float cs1 = rc[p1], sn1 = rs[p1];

    float rq0 = x0 * cs0 - x1 * sn0;
    float rq1 = x1 * cs0 + x0 * sn0;
    float rq2 = x2 * cs1 - x3 * sn1;
    float rq3 = x3 * cs1 + x2 * sn1;
    if (exact_bf16) {
      rq0 = d_bf16_round(rq0); rq1 = d_bf16_round(rq1);
      rq2 = d_bf16_round(rq2); rq3 = d_bf16_round(rq3);
    }

    float *qo = q_out + ((long)t * Hq + h) * 128;
    qo[2 * p0]     = rq0;
    qo[2 * p0 + 1] = rq1;
    qo[2 * p1]     = rq2;
    qo[2 * p1 + 1] = rq3;
  } else {
    const int kidx = warp_id - total_q;
    const int t = kidx / Hkv;
    const int h = kidx % Hkv;
    const int pos = start_pos + t;
    const float *ks = qkv_f32 + (long)t * qkv_dim + q_size + (long)h * 128;
    const float *vs = qkv_f32 + (long)t * qkv_dim + q_size + kv_size + (long)h * 128;

    float k0 = ks[2 * p0], k1 = ks[2 * p0 + 1];
    float k2 = ks[2 * p1], k3 = ks[2 * p1 + 1];
    if (exact_bf16) {
      k0 = d_bf16_round(k0); k1 = d_bf16_round(k1);
      k2 = d_bf16_round(k2); k3 = d_bf16_round(k3);
    }

    if (k_norm_w) {
      float sk = k0 * k0 + k1 * k1 + k2 * k2 + k3 * k3;
      sk = d_warp_sum(sk);
      float inv = rsqrtf(sk * (1.0f / 128.0f) + eps);
      k0 = k0 * inv * k_norm_w[2 * p0];
      k1 = k1 * inv * k_norm_w[2 * p0 + 1];
      k2 = k2 * inv * k_norm_w[2 * p1];
      k3 = k3 * inv * k_norm_w[2 * p1 + 1];
      if (exact_bf16) {
        k0 = d_bf16_round(k0); k1 = d_bf16_round(k1);
        k2 = d_bf16_round(k2); k3 = d_bf16_round(k3);
      }
    }

    const float *rc = rope_cos + (long)pos * 64;
    const float *rs = rope_sin + (long)pos * 64;
    float cs0 = rc[p0], sn0 = rs[p0];
    float cs1 = rc[p1], sn1 = rs[p1];

    float rk0 = k0 * cs0 - k1 * sn0;
    float rk1 = k1 * cs0 + k0 * sn0;
    float rk2 = k2 * cs1 - k3 * sn1;
    float rk3 = k3 * cs1 + k2 * sn1;

    uint16_t *ko = k_cache + ((long)h * max_seq + pos) * 128;
    uint16_t *vo = v_cache + ((long)h * max_seq + pos) * 128;

    *(uint32_t *)(ko + 2 * p0) = d_pack_bf16x2(rk0, rk1);
    *(uint32_t *)(ko + 2 * p1) = d_pack_bf16x2(rk2, rk3);
    *(uint32_t *)(vo + 2 * p0) = d_pack_bf16x2(vs[2 * p0], vs[2 * p0 + 1]);
    *(uint32_t *)(vo + 2 * p1) = d_pack_bf16x2(vs[2 * p1], vs[2 * p1 + 1]);
  }
}

// ===========================================================================
// 6. Causal GQA Attention Kernels (Prefill + Multi-Warp FlashDecoding + Fast)
// ===========================================================================
// Prefill Causal GQA Attention (L >= 1, D = 128, 1 warp per (t, hq))
__global__ void __launch_bounds__(128) k_gqa_prefill_attn(
    const float *__restrict__ Q,       // [L, Hq, 128]
    const uint16_t *__restrict__ K,    // [Hkv, max_seq, 128]
    const uint16_t *__restrict__ V,    // [Hkv, max_seq, 128]
    uint16_t *__restrict__ O_bf16,     // [L, Hq, 128]
    int L, int start_pos, int max_seq,
    int Hq, int Hkv, float scale) {
  const int pair = (blockIdx.x * (blockDim.x >> 5)) + (threadIdx.x >> 5);
  const int lane = threadIdx.x & 31;
  if (pair >= L * Hq) return;

  const int t = pair / Hq;
  const int hq = pair % Hq;
  const int hkv = hq / (Hq / Hkv);
  const int qpos = start_pos + t;

  const float4 q4 = *(const float4 *)(Q + ((long)t * Hq + hq) * 128 + lane * 4);
  const uint16_t *kbase = K + (long)hkv * max_seq * 128 + lane * 4;
  const uint16_t *vbase = V + (long)hkv * max_seq * 128 + lane * 4;

  float m_max = -1e30f;
  float l_sum = 0.0f;
  float a0 = 0.0f, a1 = 0.0f, a2 = 0.0f, a3 = 0.0f;

  for (int kpos = 0; kpos <= qpos; kpos++) {
    uint2 kv = *(const uint2 *)(kbase + (long)kpos * 128);
    float dot =
        q4.x * __uint_as_float(kv.x << 16) +
        q4.y * __uint_as_float(kv.x & 0xFFFF0000u) +
        q4.z * __uint_as_float(kv.y << 16) +
        q4.w * __uint_as_float(kv.y & 0xFFFF0000u);
    dot = d_warp_sum(dot) * scale;

    float new_max = fmaxf(m_max, dot);
    float alpha = (l_sum > 0.0f) ? expf(m_max - new_max) : 0.0f;
    float p = expf(dot - new_max);
    l_sum = l_sum * alpha + p;
    m_max = new_max;

    uint2 vv = *(const uint2 *)(vbase + (long)kpos * 128);
    a0 = a0 * alpha + p * __uint_as_float(vv.x << 16);
    a1 = a1 * alpha + p * __uint_as_float(vv.x & 0xFFFF0000u);
    a2 = a2 * alpha + p * __uint_as_float(vv.y << 16);
    a3 = a3 * alpha + p * __uint_as_float(vv.y & 0xFFFF0000u);
  }

  float inv_l = 1.0f / fmaxf(l_sum, 1e-20f);
  uint2 out2;
  out2.x = d_pack_bf16x2(a0 * inv_l, a1 * inv_l);
  out2.y = d_pack_bf16x2(a2 * inv_l, a3 * inv_l);
  *(uint2 *)(O_bf16 + ((long)t * Hq + hq) * 128 + lane * 4) = out2;
}

// Slow Decode GQA Attention (L = 1, 8 warps = 256 threads per head, 32 blocks)
// Exact FlashDecoding online-softmax merge across 8 warps in shared memory!
__global__ void __launch_bounds__(256) k_gqa_decode_attn_8w(
    const float *__restrict__ Q,       // [Hq, 128]
    const uint16_t *__restrict__ K,    // [Hkv, max_seq, 128]
    const uint16_t *__restrict__ V,    // [Hkv, max_seq, 128]
    uint16_t *__restrict__ O_bf16,     // [Hq, 128]
    int kv_len, int max_seq, int Hq, int Hkv, float scale) {
  const int hq = blockIdx.x;
  if (hq >= Hq) return;
  const int hkv = hq / (Hq / Hkv);
  const int warp = threadIdx.x >> 5; // 0..7
  const int lane = threadIdx.x & 31;

  const float4 q4 = *(const float4 *)(Q + (long)hq * 128 + lane * 4);
  const uint16_t *kbase = K + (long)hkv * max_seq * 128 + lane * 4;
  const uint16_t *vbase = V + (long)hkv * max_seq * 128 + lane * 4;

  float m_max = -1e30f;
  float l_sum = 0.0f;
  float a0 = 0.0f, a1 = 0.0f, a2 = 0.0f, a3 = 0.0f;

  for (int kpos = warp; kpos < kv_len; kpos += 8) {
    uint2 kv = *(const uint2 *)(kbase + (long)kpos * 128);
    float dot =
        q4.x * __uint_as_float(kv.x << 16) +
        q4.y * __uint_as_float(kv.x & 0xFFFF0000u) +
        q4.z * __uint_as_float(kv.y << 16) +
        q4.w * __uint_as_float(kv.y & 0xFFFF0000u);
    dot = d_warp_sum(dot) * scale;

    float new_max = fmaxf(m_max, dot);
    float alpha = (l_sum > 0.0f) ? expf(m_max - new_max) : 0.0f;
    float p = expf(dot - new_max);
    l_sum = l_sum * alpha + p;
    m_max = new_max;

    uint2 vv = *(const uint2 *)(vbase + (long)kpos * 128);
    a0 = a0 * alpha + p * __uint_as_float(vv.x << 16);
    a1 = a1 * alpha + p * __uint_as_float(vv.x & 0xFFFF0000u);
    a2 = a2 * alpha + p * __uint_as_float(vv.y << 16);
    a3 = a3 * alpha + p * __uint_as_float(vv.y & 0xFFFF0000u);
  }

  __shared__ float sm_m[8];
  __shared__ float sm_l[8];
  __shared__ float sm_o[8][128];

  if (lane == 0) {
    sm_m[warp] = m_max;
    sm_l[warp] = l_sum;
  }
  sm_o[warp][lane * 4 + 0] = a0;
  sm_o[warp][lane * 4 + 1] = a1;
  sm_o[warp][lane * 4 + 2] = a2;
  sm_o[warp][lane * 4 + 3] = a3;
  __syncthreads();

  if (warp == 0) {
    float g_max = -1e30f;
    #pragma unroll
    for (int w = 0; w < 8; w++) {
      if (sm_l[w] > 0.0f) g_max = fmaxf(g_max, sm_m[w]);
    }
    float g_l = 0.0f;
    float g0 = 0.0f, g1 = 0.0f, g2 = 0.0f, g3 = 0.0f;
    #pragma unroll
    for (int w = 0; w < 8; w++) {
      if (sm_l[w] > 0.0f) {
        float fac = expf(sm_m[w] - g_max);
        g_l += sm_l[w] * fac;
        g0  += sm_o[w][lane * 4 + 0] * fac;
        g1  += sm_o[w][lane * 4 + 1] * fac;
        g2  += sm_o[w][lane * 4 + 2] * fac;
        g3  += sm_o[w][lane * 4 + 3] * fac;
      }
    }
    float inv_l = 1.0f / fmaxf(g_l, 1e-20f);
    uint2 out2;
    out2.x = d_pack_bf16x2(g0 * inv_l, g1 * inv_l);
    out2.y = d_pack_bf16x2(g2 * inv_l, g3 * inv_l);
    *(uint2 *)(O_bf16 + (long)hq * 128 + lane * 4) = out2;
  }
}

// Fast Decode GQA Attention (L = 1, kv_len <= 16, 1 warp per head, zero smem sync)
__global__ void __launch_bounds__(128) k_gqa_decode_attn_1w(
    const float *__restrict__ Q,       // [Hq, 128]
    const uint16_t *__restrict__ K,    // [Hkv, max_seq, 128]
    const uint16_t *__restrict__ V,    // [Hkv, max_seq, 128]
    uint16_t *__restrict__ O_bf16,     // [Hq, 128]
    int kv_len, int max_seq, int Hq, int Hkv, float scale) {
  const int hq = (blockIdx.x * (blockDim.x >> 5)) + (threadIdx.x >> 5);
  const int lane = threadIdx.x & 31;
  if (hq >= Hq) return;
  const int hkv = hq / (Hq / Hkv);

  const float4 q4 = *(const float4 *)(Q + (long)hq * 128 + lane * 4);
  const uint16_t *kbase = K + (long)hkv * max_seq * 128 + lane * 4;
  const uint16_t *vbase = V + (long)hkv * max_seq * 128 + lane * 4;

  float m_max = -1e30f;
  float l_sum = 0.0f;
  float a0 = 0.0f, a1 = 0.0f, a2 = 0.0f, a3 = 0.0f;

  for (int kpos = 0; kpos < kv_len; kpos++) {
    uint2 kv = *(const uint2 *)(kbase + (long)kpos * 128);
    float dot =
        q4.x * __uint_as_float(kv.x << 16) +
        q4.y * __uint_as_float(kv.x & 0xFFFF0000u) +
        q4.z * __uint_as_float(kv.y << 16) +
        q4.w * __uint_as_float(kv.y & 0xFFFF0000u);
    dot = d_warp_sum(dot) * scale;

    float new_max = fmaxf(m_max, dot);
    float alpha = (l_sum > 0.0f) ? expf(m_max - new_max) : 0.0f;
    float p = expf(dot - new_max);
    l_sum = l_sum * alpha + p;
    m_max = new_max;

    uint2 vv = *(const uint2 *)(vbase + (long)kpos * 128);
    a0 = a0 * alpha + p * __uint_as_float(vv.x << 16);
    a1 = a1 * alpha + p * __uint_as_float(vv.x & 0xFFFF0000u);
    a2 = a2 * alpha + p * __uint_as_float(vv.y << 16);
    a3 = a3 * alpha + p * __uint_as_float(vv.y & 0xFFFF0000u);
  }

  float inv_l = 1.0f / fmaxf(l_sum, 1e-20f);
  uint2 out2;
  out2.x = d_pack_bf16x2(a0 * inv_l, a1 * inv_l);
  out2.y = d_pack_bf16x2(a2 * inv_l, a3 * inv_l);
  *(uint2 *)(O_bf16 + (long)hq * 128 + lane * 4) = out2;
}

// ===========================================================================
// 7. Configuration & Weight Loading (mmap -> VRAM Arena + MADV_DONTNEED)
// ===========================================================================
void fs2_config_default(fs2_config_t *cfg) {
  memset(cfg, 0, sizeof *cfg);
  cfg->vocab_size                = 155776;
  cfg->dim                       = 2560;
  cfg->n_layer                   = 36;
  cfg->n_head                    = 32;
  cfg->n_kv_head                 = 8;
  cfg->head_dim                  = 128;
  cfg->intermediate_size         = 9728;
  cfg->norm_eps                  = 1e-6f;
  cfg->rope_base                 = 1000000.0;
  cfg->max_seq_len               = 4096;

  cfg->num_codebooks             = 10;
  cfg->codebook_size             = 4096;
  cfg->semantic_begin_id         = 151678;
  cfg->semantic_end_id           = 155773;
  cfg->im_end_id                 = 151645;
  cfg->tie_word_embeddings       = 1;
  cfg->scale_codebook_embeddings = 1;
  cfg->norm_fastlayer_input      = 1;

  cfg->n_fast_layer              = 4;
  cfg->fast_dim                  = 2560;
  cfg->fast_n_head               = 32;
  cfg->fast_n_kv_head            = 8;
  cfg->fast_head_dim             = 128;
  cfg->fast_intermediate_size    = 9728;
  cfg->fast_max_seq_len          = 16;

  cfg->exact_mode                = 0;
  cfg->full_lm_head              = 0;
}

static size_t align_up(size_t v, size_t a) {
  return (v + a - 1u) & ~(a - 1u);
}

static const st_tensor_t *find_tensor_dual(
    const st_index_t *idx, const char *omni_name, const char *flat_name) {
  const st_tensor_t *t = st_find(idx, omni_name);
  if (!t && flat_name) t = st_find(idx, flat_name);
  return t;
}

static int verify_shape_2d(const st_tensor_t *t, int64_t r, int64_t c, const char *label) {
  if (!t) {
    fprintf(stderr, "[fish_s2_ar] Missing tensor: %s\n", label);
    return -1;
  }
  if (t->rank != 2 || t->shape[0] != r || t->shape[1] != c) {
    fprintf(stderr, "[fish_s2_ar] Shape mismatch for %s: expected [%lld, %lld], got rank=%d [%lld, %lld]\n",
            label, (long long)r, (long long)c, t->rank,
            t->rank > 0 ? (long long)t->shape[0] : -1LL,
            t->rank > 1 ? (long long)t->shape[1] : -1LL);
    return -1;
  }
  return 0;
}

static int verify_shape_1d(const st_tensor_t *t, int64_t d, const char *label) {
  if (!t) {
    fprintf(stderr, "[fish_s2_ar] Missing tensor: %s\n", label);
    return -1;
  }
  if (t->rank != 1 || t->shape[0] != d) {
    fprintf(stderr, "[fish_s2_ar] Shape mismatch for %s: expected [%lld], got rank=%d [%lld]\n",
            label, (long long)d, t->rank, t->rank > 0 ? (long long)t->shape[0] : -1LL);
    return -1;
  }
  return 0;
}

// Chunked mmap -> VRAM BF16 copy with immediate MADV_DONTNEED page eviction (keeps VmHWM < 200 MiB!)
static int copy_bf16_chunked(
    const st_index_t *idx, const st_tensor_t *t,
    uint16_t *dst_gpu, float *f32_tmp_gpu, size_t tmp_elems) {
  const uint8_t *src = (const uint8_t *)st_tensor_ptr(idx, t);
  if (!src) return -1;
  const size_t n_elems = (size_t)(t->nbytes / st_dtype_size(t->dtype));
  const size_t CHUNK_BYTES = 8u * 1024u * 1024u; // 8 MiB slices

  if (t->dtype == ST_DTYPE_BF16) {
    size_t off = 0;
    size_t total = (size_t)t->nbytes;
    while (off < total) {
      size_t chunk = total - off;
      if (chunk > CHUNK_BYTES) chunk = CHUNK_BYTES;
      CUDA_CHECK(cudaMemcpy((uint8_t *)dst_gpu + off, src + off, chunk, cudaMemcpyHostToDevice));
      st_evict_pages(idx, t->shard_idx, src + off, chunk);
      off += chunk;
    }
    return 0;
  } else if (t->dtype == ST_DTYPE_F32) {
    size_t done = 0;
    while (done < n_elems) {
      size_t chunk_e = n_elems - done;
      if (chunk_e > tmp_elems) chunk_e = tmp_elems;
      CUDA_CHECK(cudaMemcpy(f32_tmp_gpu, src + done * 4u, chunk_e * 4u, cudaMemcpyHostToDevice));
      st_evict_pages(idx, t->shard_idx, src + done * 4u, chunk_e * 4u);
      k_f32_to_bf16<<<(int)((chunk_e + 255u) / 256u), 256>>>(f32_tmp_gpu, dst_gpu + done, chunk_e);
      CUDA_CHECK(cudaDeviceSynchronize());
      done += chunk_e;
    }
    return 0;
  }
  fprintf(stderr, "[fish_s2_ar] Unsupported 2D weight dtype %s for %s\n", st_dtype_name(t->dtype), t->name);
  return -1;
}

static int copy_1d_f32(
    const st_index_t *idx, const st_tensor_t *t,
    float *dst_gpu, uint16_t *bf16_tmp_gpu, size_t tmp_elems) {
  const uint8_t *src = (const uint8_t *)st_tensor_ptr(idx, t);
  if (!src) return -1;
  size_t n_elems = (size_t)t->shape[0];
  if (t->dtype == ST_DTYPE_F32) {
    CUDA_CHECK(cudaMemcpy(dst_gpu, src, n_elems * 4u, cudaMemcpyHostToDevice));
    st_evict_pages(idx, t->shard_idx, src, n_elems * 4u);
    return 0;
  } else if (t->dtype == ST_DTYPE_BF16) {
    if (n_elems > tmp_elems) return -1;
    CUDA_CHECK(cudaMemcpy(bf16_tmp_gpu, src, n_elems * 2u, cudaMemcpyHostToDevice));
    st_evict_pages(idx, t->shard_idx, src, n_elems * 2u);
    k_bf16_to_f32<<<(int)((n_elems + 255u) / 256u), 256>>>(bf16_tmp_gpu, dst_gpu, n_elems);
    CUDA_CHECK(cudaDeviceSynchronize());
    return 0;
  }
  fprintf(stderr, "[fish_s2_ar] Unsupported 1D norm dtype %s for %s\n", st_dtype_name(t->dtype), t->name);
  return -1;
}

int fs2_load_weights(fs2_weights_t *w, fs2_config_t *cfg, const char *model_dir) {
  memset(w, 0, sizeof *w);
  double t0 = now_ms();

  // Auto-resolve special token IDs from tokenizer.json if present (<=64 KiB RAM)
  st_resolve_tokenizer_ids(model_dir, &cfg->im_end_id, &cfg->semantic_begin_id, &cfg->semantic_end_id);

  st_index_t idx;
  char err[256];
  if (st_open(&idx, model_dir, err, sizeof err) != 0) {
    fprintf(stderr, "[fish_s2_ar] Failed to open safetensors in %s: %s\n", model_dir, err);
    return -1;
  }

  w->total_index_tensors = idx.index_weight_count;
  w->n_shards = idx.n_shards;

  const int D = cfg->dim;
  const int QKV = (cfg->n_head + 2 * cfg->n_kv_head) * cfg->head_dim;
  const int QSZ = cfg->n_head * cfg->head_dim;
  const int FFN = cfg->intermediate_size;
  const int FD = cfg->fast_dim;
  const int FQKV = (cfg->fast_n_head + 2 * cfg->fast_n_kv_head) * cfg->fast_head_dim;
  const int FQSZ = cfg->fast_n_head * cfg->fast_head_dim;
  const int FFFN = cfg->fast_intermediate_size;

  // Compute exact 256-byte-aligned GPU arena sizes
  size_t bf_off = 0;
  auto alloc_bf = [&](size_t elems) -> size_t {
    size_t o = align_up(bf_off, 256u);
    bf_off = o + elems * 2u;
    return o;
  };
  size_t f32_off = 0;
  auto alloc_f32 = [&](size_t elems) -> size_t {
    size_t o = align_up(f32_off, 256u);
    f32_off = o + elems * 4u;
    return o;
  };

  size_t off_emb     = alloc_bf((size_t)cfg->vocab_size * D);
  size_t off_cb_emb  = alloc_bf((size_t)cfg->num_codebooks * cfg->codebook_size * D);
  size_t off_f_emb   = alloc_bf((size_t)cfg->codebook_size * FD);
  size_t off_f_out   = alloc_bf((size_t)cfg->codebook_size * FD);
  size_t off_norm    = alloc_f32((size_t)D);
  size_t off_f_norm  = alloc_f32((size_t)FD);

  size_t s_off_wqkv[FS2_MAX_SLOW_LAYERS], s_off_wo[FS2_MAX_SLOW_LAYERS];
  size_t s_off_w1[FS2_MAX_SLOW_LAYERS],   s_off_w3[FS2_MAX_SLOW_LAYERS], s_off_w2[FS2_MAX_SLOW_LAYERS];
  size_t s_off_an[FS2_MAX_SLOW_LAYERS],   s_off_fn[FS2_MAX_SLOW_LAYERS];
  size_t s_off_qn[FS2_MAX_SLOW_LAYERS],   s_off_kn[FS2_MAX_SLOW_LAYERS];

  for (int l = 0; l < cfg->n_layer; l++) {
    s_off_wqkv[l] = alloc_bf((size_t)QKV * D);
    s_off_wo[l]   = alloc_bf((size_t)D * QSZ);
    s_off_w1[l]   = alloc_bf((size_t)FFN * D);
    s_off_w3[l]   = alloc_bf((size_t)FFN * D);
    s_off_w2[l]   = alloc_bf((size_t)D * FFN);
    s_off_an[l]   = alloc_f32((size_t)D);
    s_off_fn[l]   = alloc_f32((size_t)D);
    s_off_qn[l]   = alloc_f32((size_t)cfg->head_dim);
    s_off_kn[l]   = alloc_f32((size_t)cfg->head_dim);
  }

  size_t f_off_wqkv[FS2_MAX_FAST_LAYERS], f_off_wo[FS2_MAX_FAST_LAYERS];
  size_t f_off_w1[FS2_MAX_FAST_LAYERS],   f_off_w3[FS2_MAX_FAST_LAYERS], f_off_w2[FS2_MAX_FAST_LAYERS];
  size_t f_off_an[FS2_MAX_FAST_LAYERS],   f_off_fn[FS2_MAX_FAST_LAYERS];

  for (int l = 0; l < cfg->n_fast_layer; l++) {
    f_off_wqkv[l] = alloc_bf((size_t)FQKV * FD);
    f_off_wo[l]   = alloc_bf((size_t)FD * FQSZ);
    f_off_w1[l]   = alloc_bf((size_t)FFFN * FD);
    f_off_w3[l]   = alloc_bf((size_t)FFFN * FD);
    f_off_w2[l]   = alloc_bf((size_t)FD * FFFN);
    f_off_an[l]   = alloc_f32((size_t)FD);
    f_off_fn[l]   = alloc_f32((size_t)FD);
  }

  w->bf16_arena_bytes = align_up(bf_off, 256u);
  w->f32_arena_bytes  = align_up(f32_off, 256u);

  if (cudaMalloc(&w->bf16_arena, w->bf16_arena_bytes) != cudaSuccess ||
      cudaMalloc(&w->f32_arena, w->f32_arena_bytes) != cudaSuccess) {
    fprintf(stderr, "[fish_s2_ar] GPU OOM allocating %.1f MiB weight arena\n",
            (double)(w->bf16_arena_bytes + w->f32_arena_bytes) / (1024.0 * 1024.0));
    st_close(&idx);
    fs2_free_weights(w);
    return -1;
  }

  // Assign pointers inside contiguous arenas
  w->embeddings          = (uint16_t *)(w->bf16_arena + off_emb);
  w->codebook_embeddings = (uint16_t *)(w->bf16_arena + off_cb_emb);
  w->fast_embeddings     = (uint16_t *)(w->bf16_arena + off_f_emb);
  w->fast_output         = (uint16_t *)(w->bf16_arena + off_f_out);
  w->norm                = (float *)((uint8_t *)w->f32_arena + off_norm);
  w->fast_norm           = (float *)((uint8_t *)w->f32_arena + off_f_norm);

  for (int l = 0; l < cfg->n_layer; l++) {
    w->slow_layers[l].wqkv      = (uint16_t *)(w->bf16_arena + s_off_wqkv[l]);
    w->slow_layers[l].wo        = (uint16_t *)(w->bf16_arena + s_off_wo[l]);
    w->slow_layers[l].w1        = (uint16_t *)(w->bf16_arena + s_off_w1[l]);
    w->slow_layers[l].w3        = (uint16_t *)(w->bf16_arena + s_off_w3[l]);
    w->slow_layers[l].w2        = (uint16_t *)(w->bf16_arena + s_off_w2[l]);
    w->slow_layers[l].attn_norm = (float *)((uint8_t *)w->f32_arena + s_off_an[l]);
    w->slow_layers[l].ffn_norm  = (float *)((uint8_t *)w->f32_arena + s_off_fn[l]);
    w->slow_layers[l].q_norm    = (float *)((uint8_t *)w->f32_arena + s_off_qn[l]);
    w->slow_layers[l].k_norm    = (float *)((uint8_t *)w->f32_arena + s_off_kn[l]);
  }
  for (int l = 0; l < cfg->n_fast_layer; l++) {
    w->fast_layers[l].wqkv      = (uint16_t *)(w->bf16_arena + f_off_wqkv[l]);
    w->fast_layers[l].wo        = (uint16_t *)(w->bf16_arena + f_off_wo[l]);
    w->fast_layers[l].w1        = (uint16_t *)(w->bf16_arena + f_off_w1[l]);
    w->fast_layers[l].w3        = (uint16_t *)(w->bf16_arena + f_off_w3[l]);
    w->fast_layers[l].w2        = (uint16_t *)(w->bf16_arena + f_off_w2[l]);
    w->fast_layers[l].attn_norm = (float *)((uint8_t *)w->f32_arena + f_off_an[l]);
    w->fast_layers[l].ffn_norm  = (float *)((uint8_t *)w->f32_arena + f_off_fn[l]);
    w->fast_layers[l].q_norm    = NULL;
    w->fast_layers[l].k_norm    = NULL;
  }

  // Tiny reusable GPU scratch for 1D BF16->F32 norm conversion & optional F32->BF16 fallback
  const size_t TMP_F32_ELEMS = 2u * 1024u * 1024u; // 8 MiB
  float *tmp_f32_gpu = NULL;
  uint16_t *tmp_bf16_gpu = NULL;
  if (cudaMalloc(&tmp_f32_gpu, TMP_F32_ELEMS * 4u) != cudaSuccess ||
      cudaMalloc(&tmp_bf16_gpu, 65536u * 2u) != cudaSuccess) {
    cudaFree(tmp_f32_gpu);
    cudaFree(tmp_bf16_gpu);
    st_close(&idx);
    fs2_free_weights(w);
    return -1;
  }

  auto load_2d = [&](const char *omni, const char *flat, int64_t r, int64_t c, uint16_t *dst) -> int {
    const st_tensor_t *t = find_tensor_dual(&idx, omni, flat);
    if (verify_shape_2d(t, r, c, omni) != 0) return -1;
    if (copy_bf16_chunked(&idx, t, dst, tmp_f32_gpu, TMP_F32_ELEMS) != 0) return -1;
    w->matched_tensors++;
    return 0;
  };
  auto load_1d = [&](const char *omni, const char *flat, int64_t d, float *dst) -> int {
    const st_tensor_t *t = find_tensor_dual(&idx, omni, flat);
    if (verify_shape_1d(t, d, omni) != 0) return -1;
    if (copy_1d_f32(&idx, t, dst, tmp_bf16_gpu, 65536u) != 0) return -1;
    w->matched_tensors++;
    return 0;
  };

  int rc = 0;
  // Top-level slow & audio_decoder embeddings/norms/heads
  rc |= load_2d("text_model.model.embeddings.weight", "embeddings.weight", cfg->vocab_size, D, w->embeddings);
  rc |= load_1d("text_model.model.norm.weight", "norm.weight", D, w->norm);
  rc |= load_2d("audio_decoder.codebook_embeddings.weight", "codebook_embeddings.weight",
                (int64_t)cfg->num_codebooks * cfg->codebook_size, D, w->codebook_embeddings);
  rc |= load_2d("audio_decoder.embeddings.weight", "fast_embeddings.weight", cfg->codebook_size, FD, w->fast_embeddings);
  rc |= load_1d("audio_decoder.norm.weight", "fast_norm.weight", FD, w->fast_norm);
  rc |= load_2d("audio_decoder.output.weight", "fast_output.weight", cfg->codebook_size, FD, w->fast_output);

  // 36 Slow layers
  char n1[192], n2[192];
  for (int l = 0; l < cfg->n_layer && rc == 0; l++) {
    snprintf(n1, sizeof n1, "text_model.model.layers.%d.attention_norm.weight", l);
    snprintf(n2, sizeof n2, "layers.%d.attention_norm.weight", l);
    rc |= load_1d(n1, n2, D, w->slow_layers[l].attn_norm);

    snprintf(n1, sizeof n1, "text_model.model.layers.%d.attention.wqkv.weight", l);
    snprintf(n2, sizeof n2, "layers.%d.attention.wqkv.weight", l);
    rc |= load_2d(n1, n2, QKV, D, w->slow_layers[l].wqkv);

    snprintf(n1, sizeof n1, "text_model.model.layers.%d.attention.q_norm.weight", l);
    snprintf(n2, sizeof n2, "layers.%d.attention.q_norm.weight", l);
    rc |= load_1d(n1, n2, cfg->head_dim, w->slow_layers[l].q_norm);

    snprintf(n1, sizeof n1, "text_model.model.layers.%d.attention.k_norm.weight", l);
    snprintf(n2, sizeof n2, "layers.%d.attention.k_norm.weight", l);
    rc |= load_1d(n1, n2, cfg->head_dim, w->slow_layers[l].k_norm);

    snprintf(n1, sizeof n1, "text_model.model.layers.%d.attention.wo.weight", l);
    snprintf(n2, sizeof n2, "layers.%d.attention.wo.weight", l);
    rc |= load_2d(n1, n2, D, QSZ, w->slow_layers[l].wo);

    snprintf(n1, sizeof n1, "text_model.model.layers.%d.ffn_norm.weight", l);
    snprintf(n2, sizeof n2, "layers.%d.ffn_norm.weight", l);
    rc |= load_1d(n1, n2, D, w->slow_layers[l].ffn_norm);

    snprintf(n1, sizeof n1, "text_model.model.layers.%d.feed_forward.w1.weight", l);
    snprintf(n2, sizeof n2, "layers.%d.feed_forward.w1.weight", l);
    rc |= load_2d(n1, n2, FFN, D, w->slow_layers[l].w1);

    snprintf(n1, sizeof n1, "text_model.model.layers.%d.feed_forward.w3.weight", l);
    snprintf(n2, sizeof n2, "layers.%d.feed_forward.w3.weight", l);
    rc |= load_2d(n1, n2, FFN, D, w->slow_layers[l].w3);

    snprintf(n1, sizeof n1, "text_model.model.layers.%d.feed_forward.w2.weight", l);
    snprintf(n2, sizeof n2, "layers.%d.feed_forward.w2.weight", l);
    rc |= load_2d(n1, n2, D, FFN, w->slow_layers[l].w2);
  }

  // 4 Fast Audio Decoder layers
  for (int l = 0; l < cfg->n_fast_layer && rc == 0; l++) {
    snprintf(n1, sizeof n1, "audio_decoder.layers.%d.attention_norm.weight", l);
    snprintf(n2, sizeof n2, "fast_layers.%d.attention_norm.weight", l);
    rc |= load_1d(n1, n2, FD, w->fast_layers[l].attn_norm);

    snprintf(n1, sizeof n1, "audio_decoder.layers.%d.attention.wqkv.weight", l);
    snprintf(n2, sizeof n2, "fast_layers.%d.attention.wqkv.weight", l);
    rc |= load_2d(n1, n2, FQKV, FD, w->fast_layers[l].wqkv);

    snprintf(n1, sizeof n1, "audio_decoder.layers.%d.attention.wo.weight", l);
    snprintf(n2, sizeof n2, "fast_layers.%d.attention.wo.weight", l);
    rc |= load_2d(n1, n2, FD, FQSZ, w->fast_layers[l].wo);

    snprintf(n1, sizeof n1, "audio_decoder.layers.%d.ffn_norm.weight", l);
    snprintf(n2, sizeof n2, "fast_layers.%d.ffn_norm.weight", l);
    rc |= load_1d(n1, n2, FD, w->fast_layers[l].ffn_norm);

    snprintf(n1, sizeof n1, "audio_decoder.layers.%d.feed_forward.w1.weight", l);
    snprintf(n2, sizeof n2, "fast_layers.%d.feed_forward.w1.weight", l);
    rc |= load_2d(n1, n2, FFFN, FD, w->fast_layers[l].w1);

    snprintf(n1, sizeof n1, "audio_decoder.layers.%d.feed_forward.w3.weight", l);
    snprintf(n2, sizeof n2, "fast_layers.%d.feed_forward.w3.weight", l);
    rc |= load_2d(n1, n2, FFFN, FD, w->fast_layers[l].w3);

    snprintf(n1, sizeof n1, "audio_decoder.layers.%d.feed_forward.w2.weight", l);
    snprintf(n2, sizeof n2, "fast_layers.%d.feed_forward.w2.weight", l);
    rc |= load_2d(n1, n2, FD, FFFN, w->fast_layers[l].w2);
  }

  cudaFree(tmp_f32_gpu);
  cudaFree(tmp_bf16_gpu);
  st_close(&idx);

  if (rc != 0) {
    fs2_free_weights(w);
    return -1;
  }

  w->load_ms = now_ms() - t0;
  return 0;
}

void fs2_free_weights(fs2_weights_t *w) {
  if (!w) return;
  cudaFree(w->bf16_arena);
  cudaFree(w->f32_arena);
  memset(w, 0, sizeof *w);
}

// ===========================================================================
// 8. Runtime State & KV Cache Management
// ===========================================================================
static void free_scratch_buffers(fs2_state_t *st) {
  cudaFree(st->d_inp_tokens); st->d_inp_tokens = NULL;
  cudaFree(st->d_x);          st->d_x = NULL;
  cudaFree(st->d_x_norm);     st->d_x_norm = NULL;
  cudaFree(st->d_qkv);        st->d_qkv = NULL;
  cudaFree(st->d_q_rot);      st->d_q_rot = NULL;
  cudaFree(st->d_attn_out);   st->d_attn_out = NULL;
  cudaFree(st->d_proj_out);   st->d_proj_out = NULL;
  cudaFree(st->d_gate);       st->d_gate = NULL;
  cudaFree(st->d_up);         st->d_up = NULL;
  cudaFree(st->d_ffn_mid);    st->d_ffn_mid = NULL;
  st->scratch_cap_tokens = 0;
}

int fs2_state_ensure_prefill_cap(fs2_state_t *st, const fs2_config_t *cfg, int32_t seq_len) {
  if (seq_len <= st->scratch_cap_tokens) return 0;
  free_scratch_buffers(st);

  int32_t cap = seq_len < 64 ? 64 : seq_len;
  const int D = cfg->dim > cfg->fast_dim ? cfg->dim : cfg->fast_dim;
  const int QSZ = cfg->n_head * cfg->head_dim;
  const int QKV = (cfg->n_head + 2 * cfg->n_kv_head) * cfg->head_dim;
  const int FFN = cfg->intermediate_size > cfg->fast_intermediate_size
                  ? cfg->intermediate_size : cfg->fast_intermediate_size;

  CUDA_CHECK(cudaMalloc(&st->d_inp_tokens, (size_t)(cfg->num_codebooks + 1) * cap * sizeof(int32_t)));
  CUDA_CHECK(cudaMalloc(&st->d_x,          (size_t)cap * D * sizeof(float)));
  CUDA_CHECK(cudaMalloc(&st->d_x_norm,     (size_t)cap * D * sizeof(uint16_t)));
  CUDA_CHECK(cudaMalloc(&st->d_qkv,        (size_t)cap * QKV * sizeof(float)));
  CUDA_CHECK(cudaMalloc(&st->d_q_rot,      (size_t)cap * QSZ * sizeof(float)));
  CUDA_CHECK(cudaMalloc(&st->d_attn_out,   (size_t)cap * QSZ * sizeof(uint16_t)));
  CUDA_CHECK(cudaMalloc(&st->d_proj_out,   (size_t)cap * D * sizeof(float)));
  CUDA_CHECK(cudaMalloc(&st->d_gate,       (size_t)cap * FFN * sizeof(float)));
  CUDA_CHECK(cudaMalloc(&st->d_up,         (size_t)cap * FFN * sizeof(float)));
  CUDA_CHECK(cudaMalloc(&st->d_ffn_mid,    (size_t)cap * FFN * sizeof(uint16_t)));
  st->scratch_cap_tokens = cap;
  return 0;
}

int fs2_state_init(fs2_state_t *st, const fs2_config_t *cfg, int32_t initial_prefill_cap) {
  memset(st, 0, sizeof *st);
  size_t bytes = 0;

  // RoPE tables
  size_t rope_elems = (size_t)cfg->max_seq_len * (cfg->head_dim / 2);
  CUDA_CHECK(cudaMalloc(&st->rope_cos, rope_elems * sizeof(float)));
  CUDA_CHECK(cudaMalloc(&st->rope_sin, rope_elems * sizeof(float)));
  bytes += 2u * rope_elems * sizeof(float);
  k_precompute_rope<<<cfg->max_seq_len, cfg->head_dim / 2>>>(
      st->rope_cos, st->rope_sin, cfg->max_seq_len, cfg->head_dim, cfg->rope_base);
  CUDA_CHECK(cudaDeviceSynchronize());

  // Slow KV cache
  st->slow_kv_layer_elems = (size_t)cfg->n_kv_head * cfg->max_seq_len * cfg->head_dim;
  size_t slow_kv_bytes = (size_t)cfg->n_layer * st->slow_kv_layer_elems * sizeof(uint16_t);
  CUDA_CHECK(cudaMalloc(&st->slow_k_cache, slow_kv_bytes));
  CUDA_CHECK(cudaMalloc(&st->slow_v_cache, slow_kv_bytes));
  bytes += 2u * slow_kv_bytes;

  // Fast KV cache
  st->fast_kv_layer_elems = (size_t)cfg->fast_n_kv_head * cfg->fast_max_seq_len * cfg->fast_head_dim;
  size_t fast_kv_bytes = (size_t)cfg->n_fast_layer * st->fast_kv_layer_elems * sizeof(uint16_t);
  CUDA_CHECK(cudaMalloc(&st->fast_k_cache, fast_kv_bytes));
  CUDA_CHECK(cudaMalloc(&st->fast_v_cache, fast_kv_bytes));
  bytes += 2u * fast_kv_bytes;

  // Single-step slow/fast outputs & logits
  CUDA_CHECK(cudaMalloc(&st->d_slow_hidden,    (size_t)cfg->dim * sizeof(float)));
  CUDA_CHECK(cudaMalloc(&st->d_slow_hidden_bf, (size_t)cfg->dim * sizeof(uint16_t)));
  CUDA_CHECK(cudaMalloc(&st->d_fast_x,         (size_t)cfg->fast_dim * sizeof(float)));
  CUDA_CHECK(cudaMalloc(&st->d_logits_full,    (size_t)cfg->vocab_size * sizeof(float)));
  CUDA_CHECK(cudaMalloc(&st->d_logits_sem,     (size_t)(cfg->codebook_size + 1) * sizeof(float)));
  CUDA_CHECK(cudaMalloc(&st->d_logits_fast,    (size_t)cfg->codebook_size * sizeof(float)));
  bytes += (size_t)cfg->dim * 6u + (size_t)cfg->fast_dim * 4u +
           (size_t)(cfg->vocab_size + cfg->codebook_size * 2 + 1) * 4u;

  CUDA_CHECK(cudaHostAlloc(&st->h_logits_sem,  (size_t)(cfg->codebook_size + 1) * sizeof(float), cudaHostAllocDefault));
  CUDA_CHECK(cudaHostAlloc(&st->h_logits_fast, (size_t)cfg->codebook_size * sizeof(float), cudaHostAllocDefault));

  if (fs2_state_ensure_prefill_cap(st, cfg, initial_prefill_cap) != 0) {
    fs2_state_free(st);
    return -1;
  }

  const int D = cfg->dim;
  const int QSZ = cfg->n_head * cfg->head_dim;
  const int QKV = (cfg->n_head + 2 * cfg->n_kv_head) * cfg->head_dim;
  const int FFN = cfg->intermediate_size;
  bytes += (size_t)st->scratch_cap_tokens * (
      (cfg->num_codebooks + 1) * 4u + D * 10u + QKV * 4u + QSZ * 6u + FFN * 10u);
  st->total_state_bytes = bytes;
  return 0;
}

void fs2_state_free(fs2_state_t *st) {
  if (!st) return;
  free_scratch_buffers(st);
  cudaFree(st->rope_cos);         cudaFree(st->rope_sin);
  cudaFree(st->slow_k_cache);     cudaFree(st->slow_v_cache);
  cudaFree(st->fast_k_cache);     cudaFree(st->fast_v_cache);
  cudaFree(st->d_slow_hidden);    cudaFree(st->d_slow_hidden_bf);
  cudaFree(st->d_fast_x);
  cudaFree(st->d_logits_full);    cudaFree(st->d_logits_sem);
  cudaFree(st->d_logits_fast);
  cudaFreeHost(st->h_logits_sem); cudaFreeHost(st->h_logits_fast);
  memset(st, 0, sizeof *st);
}

// ===========================================================================
// 9. Slow & Fast Forward Pass Implementations
// ===========================================================================
static void run_transformer_layer_prefill(
    const fs2_layer_w_t *lw,
    float *d_x,
    fs2_state_t *st,
    uint16_t *k_cache_layer,
    uint16_t *v_cache_layer,
    int L, int start_pos, int max_seq,
    int dim, int Hq, int Hkv, int head_dim, int FFN,
    float eps, int exact_bf16, cudaStream_t s) {
  const int QSZ = Hq * head_dim;
  const int QKV = (Hq + 2 * Hkv) * head_dim;
  const float scale = 1.0f / sqrtf((float)head_dim);

  // 1. Attention RMSNorm -> BF16
  k_rmsnorm<<<L, 256, 0, s>>>(d_x, lw->attn_norm, st->d_x_norm, NULL, L, dim, eps, exact_bf16);

  // 2. QKV GEMM -> F32
  launch_gemm_bf16(st->d_x_norm, lw->wqkv, st->d_qkv, L, QKV, dim, exact_bf16, s);

  // 3. Fused QK-RMSNorm (optional) + Interleaved RoPE + KV Cache write
  int total_warps = L * (Hq + Hkv);
  k_qk_norm_rope_kv_write<<<(total_warps + 3) / 4, 128, 0, s>>>(
      st->d_qkv, lw->q_norm, lw->k_norm, st->rope_cos, st->rope_sin,
      st->d_q_rot, k_cache_layer, v_cache_layer,
      L, start_pos, max_seq, Hq, Hkv, eps, exact_bf16);

  // 4. Causal GQA Attention -> BF16
  k_gqa_prefill_attn<<<(L * Hq + 3) / 4, 128, 0, s>>>(
      st->d_q_rot, k_cache_layer, v_cache_layer, st->d_attn_out,
      L, start_pos, max_seq, Hq, Hkv, scale);

  // 5. Output Projection + Residual Add
  launch_gemm_bf16(st->d_attn_out, lw->wo, st->d_proj_out, L, dim, QSZ, exact_bf16, s);
  long n_x = (long)L * dim;
  k_add_residual<<<(int)((n_x + 255) / 256), 256, 0, s>>>(d_x, st->d_proj_out, n_x, exact_bf16);

  // 6. FFN RMSNorm -> BF16
  k_rmsnorm<<<L, 256, 0, s>>>(d_x, lw->ffn_norm, st->d_x_norm, NULL, L, dim, eps, exact_bf16);

  // 7. SwiGLU FFN: w1 (gate), w3 (up), silu(gate)*up -> w2 (down) + Residual Add
  launch_gemm_bf16(st->d_x_norm, lw->w1, st->d_gate, L, FFN, dim, exact_bf16, s);
  launch_gemm_bf16(st->d_x_norm, lw->w3, st->d_up,   L, FFN, dim, exact_bf16, s);
  long n_ffn = (long)L * FFN;
  k_swiglu_pair_bf16<<<(int)((n_ffn + 255) / 256), 256, 0, s>>>(
      st->d_gate, st->d_up, st->d_ffn_mid, n_ffn, exact_bf16);
  launch_gemm_bf16(st->d_ffn_mid, lw->w2, st->d_proj_out, L, dim, FFN, exact_bf16, s);
  k_add_residual<<<(int)((n_x + 255) / 256), 256, 0, s>>>(d_x, st->d_proj_out, n_x, exact_bf16);
}

static void run_transformer_layer_decode(
    const fs2_layer_w_t *lw,
    float *d_x,
    fs2_state_t *st,
    uint16_t *k_cache_layer,
    uint16_t *v_cache_layer,
    int pos, int max_seq,
    int dim, int Hq, int Hkv, int head_dim, int FFN,
    float eps, int exact_bf16, int is_fast, cudaStream_t s) {
  const int QSZ = Hq * head_dim;
  const int QKV = (Hq + 2 * Hkv) * head_dim;
  const float scale = 1.0f / sqrtf((float)head_dim);
  const int kv_len = pos + 1;

  // 1. Attention RMSNorm -> BF16
  k_rmsnorm<<<1, 256, 0, s>>>(d_x, lw->attn_norm, st->d_x_norm, NULL, 1, dim, eps, exact_bf16);

  // 2. QKV GEMV (2 rows/warp)
  k_gemv_bf16_m1_2r<<<(QKV + 7) / 8, 128, 0, s>>>(
      st->d_x_norm, lw->wqkv, st->d_qkv, NULL, QKV, dim, exact_bf16);

  // 3. Fused QK-RMSNorm (optional) + Interleaved RoPE + KV Cache write
  int total_warps = Hq + Hkv;
  k_qk_norm_rope_kv_write<<<(total_warps + 3) / 4, 128, 0, s>>>(
      st->d_qkv, lw->q_norm, lw->k_norm, st->rope_cos, st->rope_sin,
      st->d_q_rot, k_cache_layer, v_cache_layer,
      1, pos, max_seq, Hq, Hkv, eps, exact_bf16);

  // 4. Causal GQA Decode Attention
  if (is_fast || kv_len <= 16) {
    k_gqa_decode_attn_1w<<<(Hq + 3) / 4, 128, 0, s>>>(
        st->d_q_rot, k_cache_layer, v_cache_layer, st->d_attn_out,
        kv_len, max_seq, Hq, Hkv, scale);
  } else {
    k_gqa_decode_attn_8w<<<Hq, 256, 0, s>>>(
        st->d_q_rot, k_cache_layer, v_cache_layer, st->d_attn_out,
        kv_len, max_seq, Hq, Hkv, scale);
  }

  // 5. Fused WO GEMV + Residual Add
  k_gemv_bf16_m1_2r<<<(dim + 7) / 8, 128, 0, s>>>(
      st->d_attn_out, lw->wo, NULL, d_x, dim, QSZ, exact_bf16);

  // 6. FFN RMSNorm -> BF16
  k_rmsnorm<<<1, 256, 0, s>>>(d_x, lw->ffn_norm, st->d_x_norm, NULL, 1, dim, eps, exact_bf16);

  // 7. Fused W1 + W3 + SwiGLU GEMV -> BF16
  k_gemv_swiglu_bf16_m1<<<(FFN + 3) / 4, 128, 0, s>>>(
      st->d_x_norm, lw->w1, lw->w3, st->d_ffn_mid, FFN, dim, exact_bf16);

  // 8. Fused W2 GEMV + Residual Add
  k_gemv_bf16_m1_2r<<<(dim + 7) / 8, 128, 0, s>>>(
      st->d_ffn_mid, lw->w2, NULL, d_x, dim, FFN, exact_bf16);
}

// Forward Slow Transformer for L tokens starting at start_pos;
// writes post-norm last token hidden state to d_slow_hidden / d_slow_hidden_bf,
// and computes either full 155,776 logits or exact constrained 4097 logits.
static int slow_forward(
    const fs2_weights_t *w,
    const fs2_config_t *cfg,
    fs2_state_t *st,
    const int32_t *h_inp_11xL,
    int L, int start_pos, int compute_full_logits, cudaStream_t s) {
  CUDA_CHECK(cudaMemcpyAsync(
      st->d_inp_tokens, h_inp_11xL,
      (size_t)(cfg->num_codebooks + 1) * L * sizeof(int32_t),
      cudaMemcpyHostToDevice, s));

  long tot_emb = (long)L * cfg->dim;
  k_embed_dual_ar<<<(int)((tot_emb + 255) / 256), 256, 0, s>>>(
      st->d_inp_tokens, w->embeddings, w->codebook_embeddings, st->d_x,
      L, cfg->dim, cfg->vocab_size, cfg->num_codebooks, cfg->codebook_size,
      cfg->semantic_begin_id, cfg->semantic_end_id,
      cfg->scale_codebook_embeddings, cfg->exact_mode);

  for (int l = 0; l < cfg->n_layer; l++) {
    uint16_t *kc = st->slow_k_cache + (size_t)l * st->slow_kv_layer_elems;
    uint16_t *vc = st->slow_v_cache + (size_t)l * st->slow_kv_layer_elems;
    if (L == 1) {
      run_transformer_layer_decode(
          &w->slow_layers[l], st->d_x, st, kc, vc,
          start_pos, cfg->max_seq_len,
          cfg->dim, cfg->n_head, cfg->n_kv_head, cfg->head_dim, cfg->intermediate_size,
          cfg->norm_eps, cfg->exact_mode, 0, s);
    } else {
      run_transformer_layer_prefill(
          &w->slow_layers[l], st->d_x, st, kc, vc,
          L, start_pos, cfg->max_seq_len,
          cfg->dim, cfg->n_head, cfg->n_kv_head, cfg->head_dim, cfg->intermediate_size,
          cfg->norm_eps, cfg->exact_mode, s);
    }
  }

  // Final RMSNorm on last token only: x[:, -1:]
  const float *x_last = st->d_x + (long)(L - 1) * cfg->dim;
  k_rmsnorm<<<1, 256, 0, s>>>(
      x_last, w->norm, st->d_slow_hidden_bf, st->d_slow_hidden,
      1, cfg->dim, cfg->norm_eps, cfg->exact_mode);

  // LM Head (tied embeddings.weight)
  if (compute_full_logits) {
    k_gemv_bf16_m1_2r<<<(cfg->vocab_size + 7) / 8, 128, 0, s>>>(
        st->d_slow_hidden_bf, w->embeddings, st->d_logits_full, NULL,
        cfg->vocab_size, cfg->dim, cfg->exact_mode);
    k_extract_sem_logits<<<(cfg->codebook_size + 1 + 255) / 256, 256, 0, s>>>(
        st->d_logits_full, st->d_logits_sem,
        cfg->semantic_begin_id, cfg->codebook_size, cfg->im_end_id);
  } else {
    k_gemv_lm_constrained<<<(cfg->codebook_size + 1 + 3) / 4, 128, 0, s>>>(
        st->d_slow_hidden_bf, w->embeddings, st->d_logits_sem,
        cfg->semantic_begin_id, cfg->codebook_size, cfg->im_end_id,
        cfg->dim, cfg->exact_mode);
  }
  return 0;
}

// Forward Fast Audio Decoder single step at fast_pos in 0 .. num_codebooks-1
// If compute_logits == 0 (fast_pos == 0): only populates fast KV cache slot 0!
static void fast_forward_step(
    const fs2_weights_t *w,
    const fs2_config_t *cfg,
    fs2_state_t *st,
    float *d_fast_in, // st->d_slow_hidden at k=0, st->d_fast_x at k=1..9
    int fast_pos,
    int compute_logits,
    cudaStream_t s) {
  // Copy conditioning vector into d_fast_x if using d_slow_hidden so layers mutate d_fast_x in place
  if (d_fast_in != st->d_fast_x) {
    cudaMemcpyAsync(st->d_fast_x, d_fast_in, (size_t)cfg->fast_dim * sizeof(float),
                    cudaMemcpyDeviceToDevice, s);
  }

  for (int l = 0; l < cfg->n_fast_layer; l++) {
    uint16_t *kc = st->fast_k_cache + (size_t)l * st->fast_kv_layer_elems;
    uint16_t *vc = st->fast_v_cache + (size_t)l * st->fast_kv_layer_elems;
    run_transformer_layer_decode(
        &w->fast_layers[l], st->d_fast_x, st, kc, vc,
        fast_pos, cfg->fast_max_seq_len,
        cfg->fast_dim, cfg->fast_n_head, cfg->fast_n_kv_head,
        cfg->fast_head_dim, cfg->fast_intermediate_size,
        cfg->norm_eps, cfg->exact_mode, 1, s);
  }

  if (compute_logits) {
    k_rmsnorm<<<1, 256, 0, s>>>(
        st->d_fast_x, w->fast_norm, st->d_x_norm, NULL,
        1, cfg->fast_dim, cfg->norm_eps, cfg->exact_mode);
    k_gemv_bf16_m1_2r<<<(cfg->codebook_size + 7) / 8, 128, 0, s>>>(
        st->d_x_norm, w->fast_output, st->d_logits_fast, NULL,
        cfg->codebook_size, cfg->fast_dim, cfg->exact_mode);
  }
}

// ===========================================================================
// 10. Exact Fish S2 Sampler (Greedy + Top-K / Top-P + RAS Window=10)
//     Matches fish_speech/models/text2semantic/inference.py lines 79-183!
// ===========================================================================
typedef struct {
  uint64_t s[4];
} rng_state_t;

static uint64_t splitmix64(uint64_t *x) {
  uint64_t z = (*x += 0x9e3779b97f4a7c15ULL);
  z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ULL;
  z = (z ^ (z >> 27)) * 0x94d049bb133111ebULL;
  return z ^ (z >> 31);
}

static void rng_seed(rng_state_t *r, uint64_t seed) {
  uint64_t x = seed;
  for (int i = 0; i < 4; i++) r->s[i] = splitmix64(&x);
}

static uint64_t rotl64(uint64_t x, int k) { return (x << k) | (x >> (64 - k)); }

static uint64_t rng_next_u64(rng_state_t *r) {
  const uint64_t res = rotl64(r->s[0] + r->s[3], 23) + r->s[0];
  const uint64_t t = r->s[1] << 17;
  r->s[2] ^= r->s[0];
  r->s[3] ^= r->s[1];
  r->s[1] ^= r->s[2];
  r->s[0] ^= r->s[3];
  r->s[2] ^= t;
  r->s[3] = rotl64(r->s[3], 45);
  return res;
}

static double rng_uniform01(rng_state_t *r) {
  // (0, 1) strictly positive
  return ((double)(rng_next_u64(r) >> 11) + 0.5) * (1.0 / 9007199254740992.0);
}

typedef struct {
  float val;
  int   idx;
} cand_t;

static int sample_logits_exact(
    const float *logits, int n,
    float temperature, float top_p, int top_k, int greedy,
    rng_state_t *rng) {
  if (greedy || temperature <= 1e-6f || top_k == 1) {
    int best_i = 0;
    float best_v = logits[0];
    for (int i = 1; i < n; i++) {
      if (logits[i] > best_v) { best_v = logits[i]; best_i = i; }
    }
    return best_i;
  }

  // 1. Find global max & total partition sum Z = sum exp(logit - max) for exact pre-temp softmax
  float max_v = -FLT_MAX;
  for (int i = 0; i < n; i++) {
    if (logits[i] > max_v) max_v = logits[i];
  }
  double Z = 0.0;
  for (int i = 0; i < n; i++) {
    if (logits[i] > -1e20f) Z += exp((double)(logits[i] - max_v));
  }
  if (!(Z > 0.0)) return 0;

  // 2. Maintain sorted top-K list (K <= 256 fast insertion; default K=30 -> <10 us!)
  int K = (top_k > 0 && top_k < n) ? top_k : n;
  if (K > 512) K = 512;
  cand_t top[512];
  int filled = 0;

  for (int i = 0; i < n; i++) {
    float v = logits[i];
    if (v <= -1e20f) continue;
    if (filled < K) {
      int pos = filled++;
      while (pos > 0 && top[pos - 1].val < v) {
        top[pos] = top[pos - 1];
        pos--;
      }
      top[pos].val = v;
      top[pos].idx = i;
    } else if (v > top[K - 1].val) {
      int pos = K - 1;
      while (pos > 0 && top[pos - 1].val < v) {
        top[pos] = top[pos - 1];
        pos--;
      }
      top[pos].val = v;
      top[pos].idx = i;
    }
  }
  if (filled == 0) return 0;

  // 3. Exact inference.py logits_to_probs: cum_probs = cumsum(softmax(sorted_logits));
  //    remove where cum_probs > top_p, always keeping rank 0!
  double cum_p = 0.0;
  int n_keep = 0;
  for (int r = 0; r < filled; r++) {
    double p = exp((double)(top[r].val - max_v)) / Z;
    cum_p += p;
    if (r == 0 || cum_p <= (double)top_p) {
      n_keep = r + 1;
    } else {
      break;
    }
  }

  // 4. Temperature-scaled softmax over kept candidates + categorical draw
  double inv_t = 1.0 / (double)(temperature > 1e-5f ? temperature : 1e-5f);
  double probs[512];
  double wsum = 0.0;
  double top0 = (double)top[0].val;
  for (int r = 0; r < n_keep; r++) {
    double w = exp(((double)top[r].val - top0) * inv_t);
    probs[r] = w;
    wsum += w;
  }
  double u = rng_uniform01(rng) * wsum;
  double acc = 0.0;
  for (int r = 0; r < n_keep; r++) {
    acc += probs[r];
    if (u <= acc) return top[r].idx;
  }
  return top[n_keep - 1].idx;
}

// ===========================================================================
// 11. Complete Dual-AR Generation Driver
// ===========================================================================
static int write_raw_file(const char *path, const void *data, size_t nbytes) {
  FILE *f = fopen(path, "wb");
  if (!f) {
    fprintf(stderr, "[fish_s2_ar] Cannot open output file: %s\n", path);
    return -1;
  }
  size_t nw = fwrite(data, 1, nbytes, f);
  fclose(f);
  if (nw != nbytes) {
    fprintf(stderr, "[fish_s2_ar] Short write to %s\n", path);
    return -1;
  }
  return 0;
}

static int fs2_generate_internal(
    const fs2_weights_t *w,
    const fs2_config_t *cfg,
    fs2_state_t *st,
    const int32_t *prompt_11xT,
    int32_t T_prompt,
    const fs2_gen_params_t *params,
    int32_t ignore_eos,
    uint32_t **out_codes_10xTgen,
    int32_t *out_T_gen,
    fs2_gen_stats_t *stats,
    cudaStream_t stream) {
  if (T_prompt <= 0) {
    fprintf(stderr, "[fish_s2_ar] Empty prompt!\n");
    return -1;
  }
  int32_t max_steps = params->max_steps;
  if (max_steps <= 0) max_steps = 1024;
  if (T_prompt + max_steps > cfg->max_seq_len) {
    max_steps = cfg->max_seq_len - T_prompt;
    if (max_steps <= 0) {
      fprintf(stderr, "[fish_s2_ar] Prompt len %d >= max_seq_len %d\n", T_prompt, cfg->max_seq_len);
      return -1;
    }
  }

  if (fs2_state_ensure_prefill_cap(st, cfg, T_prompt) != 0) return -1;

  // Temporary storage for generated frames [max_steps, 10] -> transposed to [10, T_gen] on finish
  uint32_t *frames_Tx10 = (uint32_t *)malloc((size_t)max_steps * cfg->num_codebooks * sizeof(uint32_t));
  if (!frames_Tx10) return -1;

  float *first_fast_dump = NULL;
  if (params->dump_first_fast_logits_path) {
    first_fast_dump = (float *)malloc((size_t)(cfg->num_codebooks - 1) * cfg->codebook_size * sizeof(float));
  }

  rng_state_t rng;
  rng_seed(&rng, params->seed);

  // Fish S2 RAS (Repetition Aware Sampling) rolling window of size 10
  const int RAS_WIN = 10;
  int32_t ras_win[10];
  for (int i = 0; i < RAS_WIN; i++) ras_win[i] = -1;
  const int use_ras = (!params->greedy && params->rep_penalty > 1.0f);

  int32_t cur_tok[32];
  memset(cur_tok, 0, sizeof cur_tok);

  int32_t n_sem = cfg->codebook_size;
  int32_t gen_steps = 0;
  int32_t stopped_eos = 0;

  cudaEvent_t ev_t0, ev_t1, ev_t2;
  cudaEventCreate(&ev_t0);
  cudaEventCreate(&ev_t1);
  cudaEventCreate(&ev_t2);

  double prefill_ms = 0.0;
  double slow_decode_ms = 0.0;
  double fast_decode_ms = 0.0;
  double t_decode_start = 0.0;

  for (int32_t step = 0; step < max_steps; step++) {
    int compute_full = cfg->full_lm_head ||
                       (step == 0 && params->dump_first_logits_path != NULL);

    cudaEventRecord(ev_t0, stream);
    if (step == 0) {
      if (slow_forward(w, cfg, st, prompt_11xT, T_prompt, 0, compute_full, stream) != 0) {
        free(frames_Tx10); free(first_fast_dump); return -1;
      }
    } else {
      int32_t slow_pos = T_prompt + step - 1;
      if (slow_forward(w, cfg, st, cur_tok, 1, slow_pos, compute_full, stream) != 0) {
        free(frames_Tx10); free(first_fast_dump); return -1;
      }
    }
    CUDA_CHECK(cudaMemcpyAsync(
        st->h_logits_sem, st->d_logits_sem,
        (size_t)(n_sem + 1) * sizeof(float), cudaMemcpyDeviceToHost, stream));
    cudaEventRecord(ev_t1, stream);
    CUDA_CHECK(cudaEventSynchronize(ev_t1));

    float slow_ms_f = 0.0f;
    cudaEventElapsedTime(&slow_ms_f, ev_t0, ev_t1);
    if (step == 0) {
      prefill_ms = (double)slow_ms_f;
      // Optional full raw 155,776 logits dump for PyTorch parity verification
      if (params->dump_first_logits_path) {
        float *h_full = (float *)malloc((size_t)cfg->vocab_size * sizeof(float));
        if (!h_full) { free(frames_Tx10); free(first_fast_dump); return -1; }
        CUDA_CHECK(cudaMemcpy(h_full, st->d_logits_full,
                              (size_t)cfg->vocab_size * sizeof(float), cudaMemcpyDeviceToHost));
        write_raw_file(params->dump_first_logits_path, h_full, (size_t)cfg->vocab_size * sizeof(float));
        free(h_full);
      }
      t_decode_start = now_ms();
    } else {
      slow_decode_ms += (double)slow_ms_f;
    }

    // Mask EOS in --bench-only mode so benchmark always completes exact target frames
    if (ignore_eos) {
      st->h_logits_sem[n_sem] = -FLT_MAX;
    }

    // Sample main token (0..4095 -> semantic, 4096 -> im_end_id)
    int pick_normal = sample_logits_exact(
        st->h_logits_sem, n_sem + 1,
        params->temperature, params->top_p, params->top_k, params->greedy, &rng);
    int32_t main_tok = (pick_normal < n_sem) ? (cfg->semantic_begin_id + pick_normal) : cfg->im_end_id;

    if (use_ras) {
      int pick_high = sample_logits_exact(
          st->h_logits_sem, n_sem + 1,
          1.0f, 0.9f, params->top_k, 0, &rng);
      int in_win = 0;
      for (int j = 0; j < RAS_WIN; j++) {
        if (ras_win[j] == main_tok) { in_win = 1; break; }
      }
      int is_sem = (main_tok >= cfg->semantic_begin_id && main_tok <= cfg->semantic_end_id);
      if (in_win && is_sem) {
        main_tok = (pick_high < n_sem) ? (cfg->semantic_begin_id + pick_high) : cfg->im_end_id;
      }
    }

    // Roll RAS window
    for (int j = 0; j < RAS_WIN - 1; j++) ras_win[j] = ras_win[j + 1];
    ras_win[RAS_WIN - 1] = main_tok;

    if (!ignore_eos && main_tok == cfg->im_end_id) {
      stopped_eos = 1;
      break;
    }

    int32_t c0 = main_tok - cfg->semantic_begin_id;
    if (c0 < 0) c0 = 0;
    if (c0 >= cfg->codebook_size) c0 = cfg->codebook_size - 1;

    // Inner Fast Audio Decoder loop (k = 0..9)
    cudaEventRecord(ev_t1, stream);

    // k = 0: condition fast KV cache slot 0 on post-norm slow hidden state (no logits needed)
    fast_forward_step(w, cfg, st, st->d_slow_hidden, 0, 0, stream);

    uint32_t *frame = frames_Tx10 + (size_t)gen_steps * cfg->num_codebooks;
    frame[0] = (uint32_t)c0;
    cur_tok[0] = main_tok;
    cur_tok[1] = c0;

    int32_t prev_code = c0;
    for (int k = 1; k < cfg->num_codebooks; k++) {
      k_embed_fast_one<<<(cfg->fast_dim + 255) / 256, 256, 0, stream>>>(
          w->fast_embeddings, st->d_fast_x, prev_code, cfg->fast_dim, cfg->codebook_size);
      fast_forward_step(w, cfg, st, st->d_fast_x, k, 1, stream);
      CUDA_CHECK(cudaMemcpyAsync(
          st->h_logits_fast, st->d_logits_fast,
          (size_t)cfg->codebook_size * sizeof(float), cudaMemcpyDeviceToHost, stream));
      CUDA_CHECK(cudaStreamSynchronize(stream));

      if (step == 0 && first_fast_dump) {
        memcpy(first_fast_dump + (size_t)(k - 1) * cfg->codebook_size,
               st->h_logits_fast, (size_t)cfg->codebook_size * sizeof(float));
      }

      int32_t ck = sample_logits_exact(
          st->h_logits_fast, cfg->codebook_size,
          params->temperature, params->top_p, params->top_k, params->greedy, &rng);
      frame[k] = (uint32_t)ck;
      cur_tok[k + 1] = ck;
      prev_code = ck;
    }

    cudaEventRecord(ev_t2, stream);
    CUDA_CHECK(cudaEventSynchronize(ev_t2));
    float fast_ms_f = 0.0f;
    cudaEventElapsedTime(&fast_ms_f, ev_t1, ev_t2);
    if (step > 0) {
      fast_decode_ms += (double)fast_ms_f;
    }

    if (step == 0 && first_fast_dump) {
      write_raw_file(params->dump_first_fast_logits_path, first_fast_dump,
                     (size_t)(cfg->num_codebooks - 1) * cfg->codebook_size * sizeof(float));
      free(first_fast_dump);
      first_fast_dump = NULL;
    }

    gen_steps++;
  }

  double total_decode_ms = (gen_steps > 1) ? (now_ms() - t_decode_start) : 0.0;
  // Note: t_decode_start starts right before step 0's fast decoder, so subtract step 0's fast pass
  // by using exact CUDA event sum slow_decode_ms + fast_decode_ms for steps 1..gen_steps-1!
  double measured_decode_ms = slow_decode_ms + fast_decode_ms;
  if (measured_decode_ms <= 0.0) measured_decode_ms = total_decode_ms;

  cudaEventDestroy(ev_t0);
  cudaEventDestroy(ev_t1);
  cudaEventDestroy(ev_t2);
  free(first_fast_dump);

  // Transpose [T_gen, 10] -> [10, T_gen] row-major uint32
  uint32_t *out_10xT = NULL;
  if (gen_steps > 0) {
    out_10xT = (uint32_t *)malloc((size_t)cfg->num_codebooks * gen_steps * sizeof(uint32_t));
    if (!out_10xT) { free(frames_Tx10); return -1; }
    for (int cb = 0; cb < cfg->num_codebooks; cb++) {
      for (int t = 0; t < gen_steps; t++) {
        out_10xT[(size_t)cb * gen_steps + t] = frames_Tx10[(size_t)t * cfg->num_codebooks + cb];
      }
    }
  }
  free(frames_Tx10);

  *out_codes_10xTgen = out_10xT;
  *out_T_gen = gen_steps;
  if (stats) {
    stats->prompt_len     = T_prompt;
    stats->gen_steps      = gen_steps;
    stats->stopped_eos    = stopped_eos;
    stats->prefill_ms     = prefill_ms;
    stats->decode_ms      = measured_decode_ms;
    stats->slow_decode_ms = slow_decode_ms;
    stats->fast_decode_ms = fast_decode_ms;
  }
  return 0;
}

int fs2_generate(
    const fs2_weights_t *w,
    const fs2_config_t *cfg,
    fs2_state_t *st,
    const int32_t *prompt_11xT,
    int32_t T_prompt,
    const fs2_gen_params_t *params,
    uint32_t **out_codes_10xTgen,
    int32_t *out_T_gen,
    fs2_gen_stats_t *stats,
    cudaStream_t stream) {
  return fs2_generate_internal(
      w, cfg, st, prompt_11xT, T_prompt, params, 0,
      out_codes_10xTgen, out_T_gen, stats, stream);
}

// ===========================================================================
// 12. Prompt File Loader (FS2P [11, T] or Raw 1D int32 + Optional --ref-codes)
// ===========================================================================
static int load_prompt_file(
    const char *prompt_path,
    const char *ref_codes_path,
    const fs2_config_t *cfg,
    int32_t **out_11xT,
    int32_t *out_T) {
  FILE *f = fopen(prompt_path, "rb");
  if (!f) {
    fprintf(stderr, "[fish_s2_ar] Cannot open prompt tokens file: %s\n", prompt_path);
    return -1;
  }
  fseek(f, 0, SEEK_END);
  long fsz = ftell(f);
  rewind(f);
  if (fsz < 4) { fclose(f); fprintf(stderr, "[fish_s2_ar] Prompt file too small\n"); return -1; }

  uint32_t magic = 0;
  if (fread(&magic, 4, 1, f) != 1) { fclose(f); return -1; }

  int32_t T = 0;
  int32_t *mat = NULL;
  const int rows = cfg->num_codebooks + 1;

  if (magic == FS2_PROMPT_MAGIC) {
    uint32_t hdr[3] = {0, 0, 0}; // version, n_rows, seq_len
    if (fread(hdr, 4, 3, f) != 3) { fclose(f); return -1; }
    uint32_t ver = hdr[0], n_rows = hdr[1], seq_len = hdr[2];
    if (ver != 1 || (n_rows != 1 && n_rows != (uint32_t)rows) || seq_len == 0) {
      fprintf(stderr, "[fish_s2_ar] Invalid FS2P header: ver=%u rows=%u len=%u\n", ver, n_rows, seq_len);
      fclose(f);
      return -1;
    }
    T = (int32_t)seq_len;
    mat = (int32_t *)calloc((size_t)rows * T, sizeof(int32_t));
    if (!mat) { fclose(f); return -1; }
    size_t need = (size_t)n_rows * T;
    if (fread(mat, sizeof(int32_t), need, f) != need) {
      fprintf(stderr, "[fish_s2_ar] Truncated FS2P prompt payload\n");
      free(mat); fclose(f); return -1;
    }
    fclose(f);
  } else {
    rewind(f);
    if ((fsz % 4) != 0) {
      fprintf(stderr, "[fish_s2_ar] Raw prompt file byte size %ld not multiple of 4\n", fsz);
      fclose(f); return -1;
    }
    T = (int32_t)(fsz / 4);
    mat = (int32_t *)calloc((size_t)rows * T, sizeof(int32_t));
    if (!mat) { fclose(f); return -1; }
    if (fread(mat, sizeof(int32_t), (size_t)T, f) != (size_t)T) {
      free(mat); fclose(f); return -1;
    }
    fclose(f);
    // Default row 1 for any semantic tokens if --ref-codes isn't provided
    for (int t = 0; t < T; t++) {
      int32_t tok = mat[t];
      if (tok >= cfg->semantic_begin_id && tok <= cfg->semantic_end_id) {
        mat[1 * T + t] = tok - cfg->semantic_begin_id;
      }
    }
  }

  // Optional separate reference codebook matrix [10, T_ref] uint32/int32
  if (ref_codes_path) {
    FILE *rf = fopen(ref_codes_path, "rb");
    if (!rf) {
      fprintf(stderr, "[fish_s2_ar] Cannot open ref codes file: %s\n", ref_codes_path);
      free(mat); return -1;
    }
    fseek(rf, 0, SEEK_END);
    long rsz = ftell(rf);
    rewind(rf);
    long frame_bytes = (long)cfg->num_codebooks * 4L;
    if (rsz <= 0 || (rsz % frame_bytes) != 0) {
      fprintf(stderr, "[fish_s2_ar] Invalid ref codes size %ld (must be multiple of %ld)\n", rsz, frame_bytes);
      fclose(rf); free(mat); return -1;
    }
    int32_t T_ref = (int32_t)(rsz / frame_bytes);
    uint32_t *rc = (uint32_t *)malloc((size_t)rsz);
    if (!rc || fread(rc, 1, (size_t)rsz, rf) != (size_t)rsz) {
      free(rc); fclose(rf); free(mat); return -1;
    }
    fclose(rf);

    int32_t sem_idx = 0;
    for (int32_t t = 0; t < T && sem_idx < T_ref; t++) {
      int32_t tok = mat[t];
      if (tok >= cfg->semantic_begin_id && tok <= cfg->semantic_end_id) {
        mat[t] = cfg->semantic_begin_id + (int32_t)rc[0 * T_ref + sem_idx];
        for (int cb = 0; cb < cfg->num_codebooks; cb++) {
          mat[(cb + 1) * T + t] = (int32_t)rc[(size_t)cb * T_ref + sem_idx];
        }
        sem_idx++;
      }
    }
    if (sem_idx != T_ref) {
      fprintf(stderr, "[fish_s2_ar] Warning: filled %d / %d reference VQ frames into semantic prompt slots\n",
              sem_idx, T_ref);
    }
    free(rc);
  }

  *out_11xT = mat;
  *out_T = T;
  return 0;
}

// ===========================================================================
// 13. Standalone CLI Entrypoint
// ===========================================================================
static void print_usage(const char *prog) {
  fprintf(stderr,
      "Usage: %s [options]\n"
      "  --model-dir <dir>              HF Fish S2 Pro model directory (or FISH_S2_MODEL_DIR env)\n"
      "  --prompt-tokens <path.bin>     FS2P [11,T] or raw int32[T] prompt tokens binary\n"
      "  --ref-codes <path.bin>         Optional raw uint32[10,T_ref] reference codebooks for raw prompt\n"
      "  --out-codes <path.bin>         Output raw uint32[10,T_gen] generated codebooks\n"
      "  --max-steps <N>                Maximum audio frames to generate (default: 1024)\n"
      "  --max-seq-len <N>              KV cache capacity (default: 4096)\n"
      "  --temp <f>                     Sampling temperature (default: 0.7)\n"
      "  --top-p <f>                    Nucleus top-p (default: 0.7)\n"
      "  --top-k <N>                    Top-k cutoff (default: 30)\n"
      "  --rep-penalty <f>              >1.0 enables Fish S2 RAS (default: 1.2); <=1.0 disables\n"
      "  --seed <u64>                   PRNG seed (default: 42)\n"
      "  --greedy                       Deterministic argmax decoding\n"
      "  --im-end-id <id>               Override <|im_end|> token ID (auto-detected from tokenizer.json)\n"
      "  --dump-first-logits <path.bin> Dump raw float32[155776] step-0 slow logits\n"
      "  --dump-first-fast-logits <p>   Dump raw float32[9,4096] step-0 fast logits\n"
      "  --exact                        Exact PyTorch-BF16 rounding oracle mode\n"
      "  --full-lm-head                 Force full 155,776-row LM head on every decode step\n"
      "  --bench-only                   Measure load time, VmHWM, VRAM, prefill ms, decode frames/sec\n"
      "  --bench-prompt-len <N>         Synthetic prompt len for --bench-only (default: 64)\n"
      "  --bench-steps <N>              Decode steps for --bench-only (default: 32)\n"
      "  --batch <manifest.tsv>         Run batch TSV lines: prompt.fs2p\\tout_codes.bin[\\tseed[\\tmax_steps]] (loads weights once!)\n",
      prog);
}

int main(int argc, char **argv) {
  fs2_config_t cfg;
  fs2_config_default(&cfg);

  const char *model_dir   = getenv("FISH_S2_MODEL_DIR");
  const char *prompt_path = NULL;
  const char *ref_path    = NULL;
  const char *out_path    = NULL;
  const char *batch_path  = NULL;

  fs2_gen_params_t gp;
  memset(&gp, 0, sizeof gp);
  gp.max_steps   = 1024;
  gp.temperature = 0.7f;
  gp.top_p       = 0.7f;
  gp.top_k       = 30;
  gp.rep_penalty = 1.2f;
  gp.seed        = 42ULL;
  gp.greedy      = 0;

  int bench_only = 0;
  int bench_prompt_len = 64;
  int bench_steps = 32;
  int max_steps_set = 0;
  int im_end_override = -1;

  for (int i = 1; i < argc; i++) {
    if (!strcmp(argv[i], "--model-dir") && i + 1 < argc)               model_dir = argv[++i];
    else if (!strcmp(argv[i], "--prompt-tokens") && i + 1 < argc)      prompt_path = argv[++i];
    else if (!strcmp(argv[i], "--ref-codes") && i + 1 < argc)          ref_path = argv[++i];
    else if (!strcmp(argv[i], "--out-codes") && i + 1 < argc)          out_path = argv[++i];
    else if (!strcmp(argv[i], "--max-steps") && i + 1 < argc)        { gp.max_steps = atoi(argv[++i]); max_steps_set = 1; }
    else if (!strcmp(argv[i], "--max-seq-len") && i + 1 < argc)        cfg.max_seq_len = atoi(argv[++i]);
    else if (!strcmp(argv[i], "--temp") && i + 1 < argc)               gp.temperature = strtof(argv[++i], NULL);
    else if (!strcmp(argv[i], "--top-p") && i + 1 < argc)              gp.top_p = strtof(argv[++i], NULL);
    else if (!strcmp(argv[i], "--top-k") && i + 1 < argc)              gp.top_k = atoi(argv[++i]);
    else if (!strcmp(argv[i], "--rep-penalty") && i + 1 < argc)        gp.rep_penalty = strtof(argv[++i], NULL);
    else if (!strcmp(argv[i], "--seed") && i + 1 < argc)               gp.seed = strtoull(argv[++i], NULL, 10);
    else if (!strcmp(argv[i], "--im-end-id") && i + 1 < argc)          im_end_override = atoi(argv[++i]);
    else if (!strcmp(argv[i], "--dump-first-logits") && i + 1 < argc)  gp.dump_first_logits_path = argv[++i];
    else if (!strcmp(argv[i], "--dump-first-fast-logits") && i + 1 < argc) gp.dump_first_fast_logits_path = argv[++i];
    else if (!strcmp(argv[i], "--greedy"))                             gp.greedy = 1;
    else if (!strcmp(argv[i], "--exact"))                              cfg.exact_mode = 1;
    else if (!strcmp(argv[i], "--full-lm-head"))                       cfg.full_lm_head = 1;
    else if (!strcmp(argv[i], "--bench-only"))                         bench_only = 1;
    else if (!strcmp(argv[i], "--bench-prompt-len") && i + 1 < argc)   bench_prompt_len = atoi(argv[++i]);
    else if (!strcmp(argv[i], "--bench-steps") && i + 1 < argc)        bench_steps = atoi(argv[++i]);
    else if (!strcmp(argv[i], "--batch") && i + 1 < argc)              batch_path = argv[++i];
    else if (!strcmp(argv[i], "-h") || !strcmp(argv[i], "--help"))   { print_usage(argv[0]); return 0; }
    else {
      fprintf(stderr, "[fish_s2_ar] Unknown argument: %s\n", argv[i]);
      print_usage(argv[0]);
      return 1;
    }
  }

  if (!model_dir || !model_dir[0]) {
    fprintf(stderr, "[fish_s2_ar] Error: specify --model-dir <dir> (or set FISH_S2_MODEL_DIR)\n");
    print_usage(argv[0]);
    return 1;
  }

  if (!bench_only && !prompt_path && !batch_path) {
    fprintf(stderr, "[fish_s2_ar] Error: specify --prompt-tokens <path.bin>, --batch <manifest.tsv>, or --bench-only\n");
    print_usage(argv[0]);
    return 1;
  }

  // Record initial CUDA VRAM before weight allocation
  cudaSetDevice(0);
  size_t vram_free_before = 0, vram_total = 0;
  cudaMemGetInfo(&vram_free_before, &vram_total);

  // Load weights directly mmap -> VRAM
  fs2_weights_t w;
  if (fs2_load_weights(&w, &cfg, model_dir) != 0) return 1;
  if (im_end_override >= 0) cfg.im_end_id = im_end_override;

  double hwm_after_load = 0.0, rss_after_load = 0.0;
  read_proc_mem_mib(&hwm_after_load, &rss_after_load);

  double weight_mib = (double)(w.bf16_arena_bytes + w.f32_arena_bytes) / (1024.0 * 1024.0);
  double load_gbps  = (weight_mib / 1024.0) / (w.load_ms / 1000.0);
  printf("[fish_s2_ar] Model: %s\n", model_dir);
  printf("[fish_s2_ar] Matched tensors: %u / %u (shards: %d)\n",
         w.matched_tensors, w.total_index_tensors, w.n_shards);
  printf("[fish_s2_ar] Special IDs: im_end=%d, semantic=[%d..%d]\n",
         cfg.im_end_id, cfg.semantic_begin_id, cfg.semantic_end_id);
  printf("[fish_s2_ar] Weight load (mmap->VRAM): %.2f ms (%.1f MiB, %.2f GB/s)\n",
         w.load_ms, weight_mib, load_gbps);
  printf("[fish_s2_ar] Host RAM after load: VmHWM=%.2f MiB, VmRSS=%.2f MiB\n",
         hwm_after_load, rss_after_load);

  // Batch mode: load weights once, run all TSV manifest prompts sequentially
  if (batch_path) {
    FILE *bf = fopen(batch_path, "r");
    if (!bf) {
      fprintf(stderr, "[fish_s2_ar] Cannot open batch manifest: %s\n", batch_path);
      fs2_free_weights(&w);
      return 1;
    }
    fs2_state_t st;
    if (fs2_state_init(&st, &cfg, 1024) != 0) {
      fclose(bf);
      fs2_free_weights(&w);
      return 1;
    }
    cudaStream_t stream = NULL;
    cudaStreamCreate(&stream);

    char line[4096];
    int job_idx = 0, ok_cnt = 0, fail_cnt = 0;
    double tot_dec_ms = 0.0;
    int64_t tot_frames = 0;
    while (fgets(line, sizeof line, bf)) {
      size_t ln = strlen(line);
      while (ln > 0 && (line[ln - 1] == '\n' || line[ln - 1] == '\r')) line[--ln] = '\0';
      if (ln == 0 || line[0] == '#') continue;

      char *c1 = strchr(line, '\t');
      if (!c1) continue;
      *c1++ = '\0';
      char *c2 = strchr(c1, '\t');
      char *c3 = NULL;
      if (c2) { *c2++ = '\0'; c3 = strchr(c2, '\t'); if (c3) *c3++ = '\0'; }

      const char *jp = line;
      const char *jo = c1;
      fs2_gen_params_t jgp = gp;
      if (c2 && c2[0]) jgp.seed = strtoull(c2, NULL, 10);
      if (c3 && c3[0]) jgp.max_steps = atoi(c3);
      jgp.dump_first_logits_path = NULL;
      jgp.dump_first_fast_logits_path = NULL;
      job_idx++;

      int32_t *p11 = NULL;
      int32_t tp = 0;
      if (load_prompt_file(jp, ref_path, &cfg, &p11, &tp) != 0) {
        fprintf(stderr, "[fish_s2_ar] [batch %d] Failed to load prompt: %s\n", job_idx, jp);
        fail_cnt++;
        continue;
      }
      if (tp + jgp.max_steps > cfg.max_seq_len) {
        jgp.max_steps = cfg.max_seq_len - tp;
        if (jgp.max_steps < 1) jgp.max_steps = 1;
      }
      if (fs2_state_ensure_prefill_cap(&st, &cfg, tp) != 0) {
        free(p11);
        fail_cnt++;
        continue;
      }
      uint32_t *oc = NULL;
      int32_t tg = 0;
      fs2_gen_stats_t js;
      memset(&js, 0, sizeof js);
      int jrc = fs2_generate_internal(&w, &cfg, &st, p11, tp, &jgp, 0, &oc, &tg, &js, stream);
      free(p11);
      if (jrc != 0 || !oc || tg <= 0) {
        fprintf(stderr, "[fish_s2_ar] [batch %d] Generation failed for %s\n", job_idx, jp);
        free(oc);
        fail_cnt++;
        continue;
      }
      size_t nb = (size_t)cfg.num_codebooks * tg * sizeof(uint32_t);
      if (write_raw_file(jo, oc, nb) != 0) {
        fail_cnt++;
      } else {
        ok_cnt++;
        tot_frames += tg;
        tot_dec_ms += js.decode_ms;
        double fps = (js.decode_ms > 0.0 && tg > 1) ? ((double)(tg - 1) / (js.decode_ms / 1000.0)) : 0.0;
        printf("[fish_s2_ar] [batch %02d] T_in=%d -> %d frames (%.2fs audio, eos=%d, %.1f fr/s) -> %s\n",
               job_idx, tp, tg, (double)tg / 21.5332, js.stopped_eos, fps, jo);
        fflush(stdout);
      }
      free(oc);
    }
    fclose(bf);
    double hwm_end = 0.0, rss_end = 0.0;
    read_proc_mem_mib(&hwm_end, &rss_end);
    printf("[fish_s2_ar] Batch complete: %d ok, %d failed | %lld total frames (%.1fs audio) | avg %.2f fr/s | VmHWM=%.2f MiB\n",
           ok_cnt, fail_cnt, (long long)tot_frames, (double)tot_frames / 21.5332,
           tot_dec_ms > 0.0 ? ((double)tot_frames / (tot_dec_ms / 1000.0)) : 0.0, hwm_end);
    cudaStreamDestroy(stream);
    fs2_state_free(&st);
    fs2_free_weights(&w);
    return fail_cnt > 0 ? 1 : 0;
  }

  // Prepare prompt
  int32_t *prompt_11xT = NULL;
  int32_t T_prompt = 0;
  if (prompt_path) {
    if (load_prompt_file(prompt_path, ref_path, &cfg, &prompt_11xT, &T_prompt) != 0) {
      fs2_free_weights(&w);
      return 1;
    }
  } else {
    T_prompt = bench_prompt_len;
    prompt_11xT = (int32_t *)calloc((size_t)(cfg.num_codebooks + 1) * T_prompt, sizeof(int32_t));
    // Synthetic valid token IDs inside text vocab (non-semantic)
    for (int t = 0; t < T_prompt; t++) prompt_11xT[t] = 100 + (t % 1000);
  }

  if (bench_only && !max_steps_set) {
    gp.max_steps = bench_steps;
  }

  // Auto-expand max_seq_len if needed
  if (T_prompt + gp.max_steps > cfg.max_seq_len) {
    cfg.max_seq_len = ((T_prompt + gp.max_steps + 255) / 256) * 256;
  }

  fs2_state_t st;
  if (fs2_state_init(&st, &cfg, T_prompt) != 0) {
    free(prompt_11xT);
    fs2_free_weights(&w);
    return 1;
  }

  size_t vram_free_after = 0;
  cudaMemGetInfo(&vram_free_after, &vram_total);
  double vram_used_delta_mib = (double)(vram_free_before - vram_free_after) / (1024.0 * 1024.0);
  double vram_total_used_mib = (double)(vram_total - vram_free_after) / (1024.0 * 1024.0);
  double state_mib = (double)st.total_state_bytes / (1024.0 * 1024.0);
  printf("[fish_s2_ar] VRAM: weights=%.1f MiB, KV+scratch=%.1f MiB (max_seq=%d), delta=%.1f MiB, total_used=%.1f / %.1f MiB\n",
         weight_mib, state_mib, cfg.max_seq_len, vram_used_delta_mib,
         vram_total_used_mib, (double)vram_total / (1024.0 * 1024.0));

  cudaStream_t stream = NULL;
  cudaStreamCreate(&stream);

  // Warmup 1 step in bench-only mode so GPU clocks boost to P0 before timing
  if (bench_only) {
    fs2_gen_params_t wp = gp;
    wp.max_steps = 2;
    wp.greedy = 1;
    wp.dump_first_logits_path = NULL;
    wp.dump_first_fast_logits_path = NULL;
    uint32_t *w_codes = NULL;
    int32_t w_t = 0;
    fs2_generate_internal(&w, &cfg, &st, prompt_11xT, T_prompt, &wp, 1, &w_codes, &w_t, NULL, stream);
    free(w_codes);
  }

  uint32_t *out_codes = NULL;
  int32_t T_gen = 0;
  fs2_gen_stats_t stats;
  memset(&stats, 0, sizeof stats);

  int rc = fs2_generate_internal(
      &w, &cfg, &st, prompt_11xT, T_prompt, &gp,
      bench_only ? 1 : 0, &out_codes, &T_gen, &stats, stream);

  if (rc != 0) {
    fprintf(stderr, "[fish_s2_ar] Generation failed!\n");
    cudaStreamDestroy(stream);
    free(prompt_11xT);
    fs2_state_free(&st);
    fs2_free_weights(&w);
    return 1;
  }

  double hwm_final = 0.0, rss_final = 0.0;
  read_proc_mem_mib(&hwm_final, &rss_final);

  int32_t dec_steps = stats.gen_steps > 1 ? (stats.gen_steps - 1) : 0;
  double prefill_tps = (stats.prefill_ms > 0.0) ? ((double)T_prompt / (stats.prefill_ms / 1000.0)) : 0.0;
  double ms_per_frame = (dec_steps > 0) ? (stats.decode_ms / (double)dec_steps) : 0.0;
  double frames_per_sec = (ms_per_frame > 0.0) ? (1000.0 / ms_per_frame) : 0.0;
  double slow_ms_step = (dec_steps > 0) ? (stats.slow_decode_ms / (double)dec_steps) : 0.0;
  double fast_ms_step = (dec_steps > 0) ? (stats.fast_decode_ms / (double)dec_steps) : 0.0;
  // Exact BF16 weight bytes streamed per frame:
  //   36 slow layers (7.267 GB) + LM head (0.021 GB or 0.798 GB) + 10*4 fast layers (8.074 GB) + 9 fast heads (0.189 GB)
  double frame_gb = cfg.full_lm_head ? 16.327 : 15.550;
  double eff_gbps = (ms_per_frame > 0.0) ? (frame_gb / (ms_per_frame / 1000.0)) : 0.0;

  printf("[fish_s2_ar] Mode: %s | LM-head: %s | Sampling: %s\n",
         cfg.exact_mode ? "exact-bf16" : "fast-bf16",
         cfg.full_lm_head ? "full-155776" : "constrained-4097",
         gp.greedy ? "greedy" : (gp.rep_penalty > 1.0f ? "top-kp+RAS" : "top-kp"));
  printf("[fish_s2_ar] Prefill (T=%d): %.2f ms (%.1f tok/s)\n",
         T_prompt, stats.prefill_ms, prefill_tps);
  printf("[fish_s2_ar] Generated %d audio frames (stopped_eos=%d)\n",
         T_gen, stats.stopped_eos);
  if (dec_steps > 0) {
    printf("[fish_s2_ar] Decode (%d measured frames): %.2f ms/frame (%.2f frames/sec, %.2fx realtime @ 21.53 Hz)\n",
           dec_steps, ms_per_frame, frames_per_sec, frames_per_sec / 21.5332);
    printf("[fish_s2_ar]   Breakdown: slow=%.2f ms/frame, fast(x10)=%.2f ms/frame | Effective DRAM BW: %.1f GB/s\n",
           slow_ms_step, fast_ms_step, eff_gbps);
  }
  printf("[fish_s2_ar] Final Host RAM: VmHWM=%.2f MiB, VmRSS=%.2f MiB\n",
         hwm_final, rss_final);

  if (out_path && out_codes && T_gen > 0) {
    size_t nbytes = (size_t)cfg.num_codebooks * T_gen * sizeof(uint32_t);
    if (write_raw_file(out_path, out_codes, nbytes) != 0) {
      rc = 1;
    } else {
      printf("[fish_s2_ar] Wrote uint32 [%d, %d] codes (%zu bytes) -> %s\n",
             cfg.num_codebooks, T_gen, nbytes, out_path);
    }
  } else if (out_path && T_gen == 0) {
    write_raw_file(out_path, "", 0);
    printf("[fish_s2_ar] Wrote empty codes (0 frames) -> %s\n", out_path);
  }

  free(out_codes);
  free(prompt_11xT);
  cudaStreamDestroy(stream);
  fs2_state_free(&st);
  fs2_free_weights(&w);
  return rc;
}
