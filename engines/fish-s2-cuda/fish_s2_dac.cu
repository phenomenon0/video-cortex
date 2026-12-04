// fish_s2_dac.cu — Standalone Pure-CUDA Fish Audio S2 Pro DAC Audio Vocoder (Decoder + Encoder)
//
// Zero PyTorch, zero cuBLAS, zero Eureka Desktop dependencies. Target: sm_86+ (RTX 3090).
// Self-contained single-file mmap .safetensors loader with MADV_DONTNEED eviction (host VmHWM < 200 MiB).
//
// Implements Fish Audio S2 Pro `modded_dac_vq`:
//   - Decode: from_indices([10, T]) -> 44100 Hz float32 / 16-bit PCM WAV (2048 samples/frame)
//       1. RVQ lookup + out_proj (1 semantic codebook 4096x8 + 9 residual codebooks 1024x8 -> 1024)
//       2. quantizer.post_module: 8-layer causal WindowLimitedTransformer (dim=1024, H=16, D=64,
//          inter=3072, win=128, RoPE base=10000 interleaved, RMSNorm eps=1e-5, LayerScale)
//       3. quantizer.upsample: 2x (CausalTransConv1d(k=2,s=2) + ConvNeXtBlock(dw7, LN 1e-6, 4x GELU, gamma))
//       4. DAC Decoder: CausalConv1d(1024->1536, k=7) -> 4x DecoderBlock(rates=[8,8,4,2],
//          Snake1d, CausalTransConv1d(k=2s,s=s), 3x ResidualUnit(dil=1,3,9)) -> Snake1d ->
//          CausalConv1d(96->1, k=7) -> Tanh
//   - Encode: encode(wav) -> [10, T] codes (for zero-PyTorch reference voice cloning)
//
// Build: nvcc -O3 -arch=sm_86 -std=c++17 fish_s2_dac.cu -o /var/tmp/fish-s2-cuda-build/fish_s2_dac

#include <cuda_bf16.h>
#include <cuda_fp16.h>
#include <cuda_runtime.h>

#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

// ============================================================================
// Constants & Error Checking
// ============================================================================

#define DAC_SAMPLE_RATE          44100
#define DAC_FRAME_LENGTH         2048
#define DAC_NUM_CODEBOOKS        10
#define DAC_SEMANTIC_CB_SIZE     4096
#define DAC_RESIDUAL_CB_SIZE     1024
#define DAC_CODEBOOK_DIM         8
#define DAC_LATENT_DIM           1024
#define DAC_DECODER_DIM          1536
#define DAC_ENCODER_DIM          64

#define FS2_CODES_MAGIC          0x43325346u // "FS2C"

#define CUDA_CHECK(call)                                                       \
  do {                                                                         \
    cudaError_t _e = (call);                                                   \
    if (_e != cudaSuccess) {                                                   \
      fprintf(stderr, "[fish_s2_dac] CUDA error %s:%d: %s\n", __FILE__,        \
              __LINE__, cudaGetErrorString(_e));                               \
      exit(1);                                                                 \
    }                                                                          \
  } while (0)

static double now_ms(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (double)ts.tv_sec * 1000.0 + (double)ts.tv_nsec * 1e-6;
}

static void read_proc_mem_mib(double *vmhwm_mib, double *vmrss_mib) {
  *vmhwm_mib = -1.0;
  *vmrss_mib = -1.0;
  FILE *f = fopen("/proc/self/status", "r");
  if (!f) return;
  char line[256];
  while (fgets(line, sizeof(line), f)) {
    unsigned long kb = 0;
    if (sscanf(line, "VmHWM: %lu kB", &kb) == 1) *vmhwm_mib = (double)kb / 1024.0;
    if (sscanf(line, "VmRSS: %lu kB", &kb) == 1) *vmrss_mib = (double)kb / 1024.0;
  }
  fclose(f);
}

// ============================================================================
// Self-Contained Single-File mmap .safetensors Loader
// ============================================================================

typedef enum {
  DAC_ST_UNKNOWN = 0,
  DAC_ST_F32     = 1,
  DAC_ST_BF16    = 2,
  DAC_ST_F16     = 3,
} dac_st_dtype_t;

typedef struct {
  char           name[160];
  dac_st_dtype_t dtype;
  int            rank;
  int64_t        shape[4];
  uint64_t       off_start;
  uint64_t       off_end;
} dac_st_entry_t;

typedef struct {
  void           *map_base;
  size_t          file_size;
  uint64_t        payload_off;
  dac_st_entry_t *entries;
  int             n_entries;
  int             cap_entries;
  uint32_t       *ht_slots;
  uint32_t        ht_mask;
  size_t          page_size;
} dac_st_file_t;

static uint32_t fnv1a_hash(const char *s) {
  uint32_t h = 2166136261u;
  while (*s) {
    h ^= (uint8_t)(*s++);
    h *= 16777619u;
  }
  return h;
}

static void skip_ws(const char **p, const char *end) {
  while (*p < end && (**p == ' ' || **p == '\t' || **p == '\r' || **p == '\n')) (*p)++;
}

static int parse_json_string(const char **p, const char *end, char *out, size_t cap) {
  skip_ws(p, end);
  if (*p >= end || **p != '"') return -1;
  (*p)++;
  size_t n = 0;
  while (*p < end && **p != '"') {
    char c = *(*p)++;
    if (c == '\\' && *p < end) {
      char esc = *(*p)++;
      if (esc == 'n') c = '\n';
      else if (esc == 't') c = '\t';
      else if (esc == 'r') c = '\r';
      else c = esc;
    }
    if (out && n + 1 < cap) out[n++] = c;
  }
  if (*p >= end || **p != '"') return -1;
  (*p)++;
  if (out && cap > 0) out[n] = '\0';
  return 0;
}

static int parse_json_uint64(const char **p, const char *end, uint64_t *val) {
  skip_ws(p, end);
  if (*p >= end || !isdigit((unsigned char)**p)) return -1;
  uint64_t v = 0;
  while (*p < end && isdigit((unsigned char)**p)) {
    v = v * 10 + (uint64_t)(*(*p)++ - '0');
  }
  *val = v;
  return 0;
}

static int skip_json_value(const char **p, const char *end);

static int skip_json_object(const char **p, const char *end) {
  skip_ws(p, end);
  if (*p >= end || **p != '{') return -1;
  (*p)++;
  skip_ws(p, end);
  if (*p < end && **p == '}') { (*p)++; return 0; }
  while (*p < end) {
    if (parse_json_string(p, end, NULL, 0) != 0) return -1;
    skip_ws(p, end);
    if (*p >= end || **p != ':') return -1;
    (*p)++;
    if (skip_json_value(p, end) != 0) return -1;
    skip_ws(p, end);
    if (*p < end && **p == ',') { (*p)++; continue; }
    if (*p < end && **p == '}') { (*p)++; return 0; }
    return -1;
  }
  return -1;
}

static int skip_json_array(const char **p, const char *end) {
  skip_ws(p, end);
  if (*p >= end || **p != '[') return -1;
  (*p)++;
  skip_ws(p, end);
  if (*p < end && **p == ']') { (*p)++; return 0; }
  while (*p < end) {
    if (skip_json_value(p, end) != 0) return -1;
    skip_ws(p, end);
    if (*p < end && **p == ',') { (*p)++; continue; }
    if (*p < end && **p == ']') { (*p)++; return 0; }
    return -1;
  }
  return -1;
}

static int skip_json_value(const char **p, const char *end) {
  skip_ws(p, end);
  if (*p >= end) return -1;
  if (**p == '"') return parse_json_string(p, end, NULL, 0);
  if (**p == '{') return skip_json_object(p, end);
  if (**p == '[') return skip_json_array(p, end);
  while (*p < end && **p != ',' && **p != '}' && **p != ']' && !isspace((unsigned char)**p)) (*p)++;
  return 0;
}

static int dac_st_open(dac_st_file_t *st, const char *path) {
  memset(st, 0, sizeof(*st));
  st->page_size = (size_t)sysconf(_SC_PAGESIZE);

  int fd = open(path, O_RDONLY);
  if (fd < 0) {
    fprintf(stderr, "[fish_s2_dac] Failed to open %s: %s\n", path, strerror(errno));
    return -1;
  }
  struct stat sb;
  if (fstat(fd, &sb) != 0 || sb.st_size < 16) {
    fprintf(stderr, "[fish_s2_dac] Invalid safetensors file %s\n", path);
    close(fd);
    return -1;
  }
  st->file_size = (size_t)sb.st_size;
  st->map_base = mmap(NULL, st->file_size, PROT_READ, MAP_PRIVATE, fd, 0);
  close(fd);
  if (st->map_base == MAP_FAILED) {
    st->map_base = NULL;
    fprintf(stderr, "[fish_s2_dac] mmap failed for %s: %s\n", path, strerror(errno));
    return -1;
  }

  uint64_t header_len = 0;
  memcpy(&header_len, st->map_base, 8);
  if (header_len == 0 || 8 + header_len > st->file_size) {
    fprintf(stderr, "[fish_s2_dac] Corrupt safetensors header length: %llu\n",
            (unsigned long long)header_len);
    munmap(st->map_base, st->file_size);
    st->map_base = NULL;
    return -1;
  }
  st->payload_off = 8 + header_len;

  const char *p = (const char *)st->map_base + 8;
  const char *end = p + header_len;
  skip_ws(&p, end);
  if (p >= end || *p != '{') return -1;
  p++;

  st->cap_entries = 512;
  st->entries = (dac_st_entry_t *)calloc((size_t)st->cap_entries, sizeof(dac_st_entry_t));
  if (!st->entries) return -1;

  while (p < end) {
    skip_ws(&p, end);
    if (p < end && *p == '}') { p++; break; }
    char key[160];
    if (parse_json_string(&p, end, key, sizeof(key)) != 0) return -1;
    skip_ws(&p, end);
    if (p >= end || *p != ':') return -1;
    p++;

    if (strcmp(key, "__metadata__") == 0) {
      if (skip_json_value(&p, end) != 0) return -1;
    } else {
      if (st->n_entries >= st->cap_entries) {
        st->cap_entries *= 2;
        st->entries = (dac_st_entry_t *)realloc(
            st->entries, (size_t)st->cap_entries * sizeof(dac_st_entry_t));
      }
      dac_st_entry_t *e = &st->entries[st->n_entries];
      memset(e, 0, sizeof(*e));
      snprintf(e->name, sizeof(e->name), "%s", key);

      skip_ws(&p, end);
      if (p >= end || *p != '{') return -1;
      p++;
      while (p < end) {
        skip_ws(&p, end);
        if (p < end && *p == '}') { p++; break; }
        char fk[64];
        if (parse_json_string(&p, end, fk, sizeof(fk)) != 0) return -1;
        skip_ws(&p, end);
        if (p >= end || *p != ':') return -1;
        p++;

        if (strcmp(fk, "dtype") == 0) {
          char dt[32];
          if (parse_json_string(&p, end, dt, sizeof(dt)) != 0) return -1;
          if (strcmp(dt, "F32") == 0) e->dtype = DAC_ST_F32;
          else if (strcmp(dt, "BF16") == 0) e->dtype = DAC_ST_BF16;
          else if (strcmp(dt, "F16") == 0) e->dtype = DAC_ST_F16;
          else e->dtype = DAC_ST_UNKNOWN;
        } else if (strcmp(fk, "shape") == 0) {
          skip_ws(&p, end);
          if (p >= end || *p != '[') return -1;
          p++;
          e->rank = 0;
          skip_ws(&p, end);
          if (p < end && *p == ']') { p++; }
          else {
            while (p < end) {
              uint64_t dim = 0;
              if (parse_json_uint64(&p, end, &dim) != 0) return -1;
              if (e->rank < 4) e->shape[e->rank++] = (int64_t)dim;
              skip_ws(&p, end);
              if (p < end && *p == ',') { p++; continue; }
              if (p < end && *p == ']') { p++; break; }
              return -1;
            }
          }
        } else if (strcmp(fk, "data_offsets") == 0) {
          skip_ws(&p, end);
          if (p >= end || *p != '[') return -1;
          p++;
          if (parse_json_uint64(&p, end, &e->off_start) != 0) return -1;
          skip_ws(&p, end);
          if (p >= end || *p != ',') return -1;
          p++;
          if (parse_json_uint64(&p, end, &e->off_end) != 0) return -1;
          skip_ws(&p, end);
          if (p >= end || *p != ']') return -1;
          p++;
        } else {
          if (skip_json_value(&p, end) != 0) return -1;
        }
        skip_ws(&p, end);
        if (p < end && *p == ',') p++;
      }
      st->n_entries++;
    }
    skip_ws(&p, end);
    if (p < end && *p == ',') p++;
  }

  // Build open-addressing hash table
  uint32_t ht_cap = 1024;
  while (ht_cap < (uint32_t)st->n_entries * 2u) ht_cap *= 2u;
  st->ht_slots = (uint32_t *)calloc(ht_cap, sizeof(uint32_t));
  st->ht_mask = ht_cap - 1u;
  for (int i = 0; i < st->n_entries; ++i) {
    uint32_t slot = fnv1a_hash(st->entries[i].name) & st->ht_mask;
    while (st->ht_slots[slot] != 0) slot = (slot + 1u) & st->ht_mask;
    st->ht_slots[slot] = (uint32_t)(i + 1);
  }
  return 0;
}

static const dac_st_entry_t *dac_st_find(const dac_st_file_t *st, const char *name) {
  uint32_t slot = fnv1a_hash(name) & st->ht_mask;
  while (st->ht_slots[slot] != 0) {
    const dac_st_entry_t *e = &st->entries[st->ht_slots[slot] - 1u];
    if (strcmp(e->name, name) == 0) return e;
    slot = (slot + 1u) & st->ht_mask;
  }
  return NULL;
}

static void dac_st_evict(const dac_st_file_t *st, uint64_t off_start, uint64_t off_end) {
  uintptr_t base = (uintptr_t)st->map_base;
  uintptr_t lo = base + (uintptr_t)(st->payload_off + off_start);
  uintptr_t hi = base + (uintptr_t)(st->payload_off + off_end);
  uintptr_t ps = st->page_size;
  uintptr_t p_lo = (lo + ps - 1u) & ~(ps - 1u);
  uintptr_t p_hi = hi & ~(ps - 1u);
  if (p_hi > p_lo) {
    madvise((void *)p_lo, (size_t)(p_hi - p_lo), MADV_DONTNEED);
  }
}

static void dac_st_close(dac_st_file_t *st) {
  if (st->map_base) munmap(st->map_base, st->file_size);
  free(st->entries);
  free(st->ht_slots);
  memset(st, 0, sizeof(*st));
}

// ============================================================================
// CUDA Kernels — Conversion, Weight Permutations, Primitives & Implicit GEMM
// ============================================================================

__global__ void k_bf16_to_f32(const __nv_bfloat16 *src, float *dst, size_t n) {
  size_t idx = (size_t)blockIdx.x * blockDim.x + threadIdx.x;
  if (idx < n) dst[idx] = __bfloat162float(src[idx]);
}

__global__ void k_f16_to_f32(const __half *src, float *dst, size_t n) {
  size_t idx = (size_t)blockIdx.x * blockDim.x + threadIdx.x;
  if (idx < n) dst[idx] = __half2float(src[idx]);
}

// Permute Conv1d weight [C_out, C_in, K] -> [K, C_out, C_in]
__global__ void k_permute_conv1d_w(const float *src, float *dst,
                                   int C_out, int C_in, int K) {
  size_t total = (size_t)C_out * C_in * K;
  size_t idx = (size_t)blockIdx.x * blockDim.x + threadIdx.x;
  if (idx >= total) return;
  int k = (int)(idx % (size_t)K);
  size_t tmp = idx / (size_t)K;
  int c_in = (int)(tmp % (size_t)C_in);
  int c_out = (int)(tmp / (size_t)C_in);
  dst[((size_t)k * C_out + c_out) * C_in + c_in] = src[idx];
}

// Permute ConvTranspose1d weight [C_in, C_out, R*S] -> [R, C_out * S, C_in]
__global__ void k_permute_convt1d_w(const float *src, float *dst,
                                    int C_in, int C_out, int S, int R) {
  int K = R * S;
  size_t total = (size_t)C_in * C_out * K;
  size_t idx = (size_t)blockIdx.x * blockDim.x + threadIdx.x;
  if (idx >= total) return;
  int k = (int)(idx % (size_t)K);
  size_t tmp = idx / (size_t)K;
  int c_out = (int)(tmp % (size_t)C_out);
  int c_in = (int)(tmp / (size_t)C_out);
  int p = k / S;
  int r = k % S;
  int M = C_out * S;
  int m = c_out * S + r;
  dst[((size_t)p * M + m) * C_in + c_in] = src[idx];
}

// Fused RVQ decode: 1 semantic codebook (4096x8 -> 1024) + 9 residual codebooks (1024x8 -> 1024)
struct RvqDecodePtrs {
  const float *codebook[DAC_NUM_CODEBOOKS];
  const float *out_w[DAC_NUM_CODEBOOKS];
  const float *out_b[DAC_NUM_CODEBOOKS];
};

__global__ void k_rvq_decode(const int32_t *codes, RvqDecodePtrs ptrs,
                             float *z_q, int T) {
  int t = blockIdx.x * blockDim.x + threadIdx.x;
  int c_out = blockIdx.y;
  if (t >= T || c_out >= DAC_LATENT_DIM) return;

  float acc = 0.0f;
  #pragma unroll
  for (int q = 0; q < DAC_NUM_CODEBOOKS; ++q) {
    int c = codes[(size_t)q * T + t];
    int max_c = (q == 0) ? (DAC_SEMANTIC_CB_SIZE - 1) : (DAC_RESIDUAL_CB_SIZE - 1);
    if (c < 0) c = 0;
    if (c > max_c) c = max_c;
    const float *cb = ptrs.codebook[q] + (size_t)c * DAC_CODEBOOK_DIM;
    const float *w = ptrs.out_w[q] + (size_t)c_out * DAC_CODEBOOK_DIM;
    acc += ptrs.out_b[q][c_out];
    #pragma unroll
    for (int d = 0; d < DAC_CODEBOOK_DIM; ++d) {
      acc = fmaf(w[d], cb[d], acc);
    }
  }
  z_q[(size_t)c_out * T + t] = acc;
}

// Transpose [A, B] -> [B, A]
__global__ void k_transpose_2d(const float *src, float *dst, int A, int B) {
  __shared__ float tile[32][33];
  int x = blockIdx.x * 32 + threadIdx.x;
  int y = blockIdx.y * 32 + threadIdx.y;
  if (x < B && y < A) {
    tile[threadIdx.y][threadIdx.x] = src[(size_t)y * B + x];
  }
  __syncthreads();
  int ox = blockIdx.y * 32 + threadIdx.x;
  int oy = blockIdx.x * 32 + threadIdx.y;
  if (ox < A && oy < B) {
    dst[(size_t)oy * A + ox] = tile[threadIdx.x][threadIdx.y];
  }
}

// RMSNorm along last dim D for [T, D] (1 block of 256 threads per row)
__global__ void k_rmsnorm_rows(const float *x, const float *weight, float *y,
                               int T, int D, float eps) {
  int t = blockIdx.x;
  if (t >= T) return;
  const float *xr = x + (size_t)t * D;
  float *yr = y + (size_t)t * D;

  float sum = 0.0f;
  for (int d = threadIdx.x; d < D; d += blockDim.x) {
    float v = xr[d];
    sum = fmaf(v, v, sum);
  }
  // Warp reduce
  for (int off = 16; off > 0; off >>= 1) sum += __shfl_down_sync(0xffffffffu, sum, off);
  __shared__ float smem[8];
  int warp = threadIdx.x >> 5;
  int lane = threadIdx.x & 31;
  if (lane == 0) smem[warp] = sum;
  __syncthreads();
  if (warp == 0) {
    float v = (lane < (int)(blockDim.x >> 5)) ? smem[lane] : 0.0f;
    for (int off = 4; off > 0; off >>= 1) v += __shfl_down_sync(0xffffffffu, v, off);
    if (lane == 0) smem[0] = rsqrtf(v / (float)D + eps);
  }
  __syncthreads();
  float inv = smem[0];
  for (int d = threadIdx.x; d < D; d += blockDim.x) {
    yr[d] = xr[d] * inv * weight[d];
  }
}

// LayerNorm along last dim D for [T, D] (eps = 1e-6 for ConvNeXt)
__global__ void k_layernorm_rows(const float *x, const float *weight, const float *bias,
                                 float *y, int T, int D, float eps) {
  int t = blockIdx.x;
  if (t >= T) return;
  const float *xr = x + (size_t)t * D;
  float *yr = y + (size_t)t * D;

  float s1 = 0.0f;
  for (int d = threadIdx.x; d < D; d += blockDim.x) s1 += xr[d];
  for (int off = 16; off > 0; off >>= 1) s1 += __shfl_down_sync(0xffffffffu, s1, off);
  __shared__ float smem[8];
  int warp = threadIdx.x >> 5;
  int lane = threadIdx.x & 31;
  if (lane == 0) smem[warp] = s1;
  __syncthreads();
  if (warp == 0) {
    float v = (lane < (int)(blockDim.x >> 5)) ? smem[lane] : 0.0f;
    for (int off = 4; off > 0; off >>= 1) v += __shfl_down_sync(0xffffffffu, v, off);
    if (lane == 0) smem[0] = v / (float)D;
  }
  __syncthreads();
  float mean = smem[0];

  float s2 = 0.0f;
  for (int d = threadIdx.x; d < D; d += blockDim.x) {
    float diff = xr[d] - mean;
    s2 = fmaf(diff, diff, s2);
  }
  for (int off = 16; off > 0; off >>= 1) s2 += __shfl_down_sync(0xffffffffu, s2, off);
  if (lane == 0) smem[warp] = s2;
  __syncthreads();
  if (warp == 0) {
    float v = (lane < (int)(blockDim.x >> 5)) ? smem[lane] : 0.0f;
    for (int off = 4; off > 0; off >>= 1) v += __shfl_down_sync(0xffffffffu, v, off);
    if (lane == 0) smem[0] = rsqrtf(v / (float)D + eps);
  }
  __syncthreads();
  float inv = smem[0];
  for (int d = threadIdx.x; d < D; d += blockDim.x) {
    yr[d] = (xr[d] - mean) * inv * weight[d] + bias[d];
  }
}

// Interleaved RoPE on Q and K in-place inside qkv [T, 3 * D]
// Matches modded_dac.py: precompute_freqs_cis(base=10000, dtype=bf16 when rope_bf16=1) + apply_rotary_emb
__global__ void k_rope_interleaved_qkv(float *qkv, int T, int n_head, int head_dim,
                                       double rope_base, int rope_bf16) {
  int half_d = head_dim >> 1;
  int total_pairs = n_head * half_d;
  int t = blockIdx.x;
  int idx = blockIdx.y * blockDim.x + threadIdx.x;
  if (idx >= total_pairs || t >= T) return;

  int h = idx / half_d;
  int j = idx % half_d;
  int D = n_head * head_dim;

  double freq = 1.0 / pow(rope_base, (double)(2 * j) / (double)head_dim);
  double angle = (double)t * freq;
  float c = (float)cos(angle);
  float s = (float)sin(angle);
  if (rope_bf16) {
    c = __bfloat162float(__float2bfloat16(c));
    s = __bfloat162float(__float2bfloat16(s));
  }

  float *row = qkv + (size_t)t * (3 * D);
  int base_off = h * head_dim + 2 * j;

  // Rotate Q
  float q0 = row[base_off];
  float q1 = row[base_off + 1];
  row[base_off]     = q0 * c - q1 * s;
  row[base_off + 1] = q1 * c + q0 * s;

  // Rotate K
  float k0 = row[D + base_off];
  float k1 = row[D + base_off + 1];
  row[D + base_off]     = k0 * c - k1 * s;
  row[D + base_off + 1] = k1 * c + k0 * s;
}

// Causal Sliding-Window Multi-Head Attention (FlashAttention-style online softmax, 1 warp per (t, h))
// qkv: [T, 3 * D] where D = n_head * 64, out: [T, D]
__global__ void k_window_causal_attn_hd64(const float *qkv, float *out,
                                          int T, int n_head, int window_size) {
  const int head_dim = 64;
  const int D = n_head * head_dim;
  const int stride = 3 * D;
  const int lane = threadIdx.x; // 0..31

  int q_pos = blockIdx.x;
  int h = blockIdx.y;
  if (q_pos >= T || h >= n_head) return;

  const float *q_ptr = qkv + (size_t)q_pos * stride + h * head_dim;
  float q0 = q_ptr[lane];
  float q1 = q_ptr[lane + 32];

  int k_start = q_pos - window_size + 1;
  if (k_start < 0) k_start = 0;

  float m = -1e30f;
  float l = 0.0f;
  float acc0 = 0.0f;
  float acc1 = 0.0f;
  const float scale = 0.125f; // 1 / sqrt(64)

  for (int k_pos = k_start; k_pos <= q_pos; ++k_pos) {
    const float *k_ptr = qkv + (size_t)k_pos * stride + D + h * head_dim;
    const float *v_ptr = qkv + (size_t)k_pos * stride + 2 * D + h * head_dim;
    float dot = q0 * k_ptr[lane] + q1 * k_ptr[lane + 32];
    #pragma unroll
    for (int off = 16; off > 0; off >>= 1) {
      dot += __shfl_xor_sync(0xffffffffu, dot, off);
    }
    float score = dot * scale;
    float m_new = fmaxf(m, score);
    float alpha = expf(m - m_new);
    float p = expf(score - m_new);
    l = l * alpha + p;
    acc0 = acc0 * alpha + p * v_ptr[lane];
    acc1 = acc1 * alpha + p * v_ptr[lane + 32];
    m = m_new;
  }

  float inv_l = 1.0f / l;
  float *o_ptr = out + (size_t)q_pos * D + h * head_dim;
  o_ptr[lane]      = acc0 * inv_l;
  o_ptr[lane + 32] = acc1 * inv_l;
}

// SwiGLU: out[i] = silu(g[i]) * u[i]
__global__ void k_swiglu(const float *g, const float *u, float *out, size_t n) {
  size_t idx = (size_t)blockIdx.x * blockDim.x + threadIdx.x;
  if (idx >= n) return;
  float gv = g[idx];
  float sig = 1.0f / (1.0f + expf(-gv));
  out[idx] = (gv * sig) * u[idx];
}

// Exact erf GELU in-place (matches PyTorch nn.GELU(approximate='none'))
__global__ void k_gelu_exact_inplace(float *x, size_t n) {
  size_t idx = (size_t)blockIdx.x * blockDim.x + threadIdx.x;
  if (idx >= n) return;
  float v = x[idx];
  x[idx] = 0.5f * v * (1.0f + erff(v * 0.70710678118654752440f));
}

// Snake1d: y[c, t] = x[c, t] + (1 / (alpha[c] + 1e-9)) * sin(alpha[c] * x[c, t])^2
__global__ void k_snake1d(const float *x, const float *alpha, float *y, int C, int L) {
  size_t total = (size_t)C * L;
  size_t idx = (size_t)blockIdx.x * blockDim.x + threadIdx.x;
  if (idx >= total) return;
  int c = (int)(idx / (size_t)L);
  float a = alpha[c];
  float v = x[idx];
  float s = sinf(a * v);
  y[idx] = v + (s * s) / (a + 1e-9f);
}

// Depthwise CausalConv1d (groups=C, K=7, stride=1, dilation=1, left-pad=6) on [C, L]
__global__ void k_dw_causal_conv1d_k7(const float *x, const float *w, const float *b,
                                      float *y, int C, int L) {
  int t = blockIdx.x * blockDim.x + threadIdx.x;
  int c = blockIdx.y;
  if (t >= L || c >= C) return;

  const float *xc = x + (size_t)c * L;
  const float *wc = w + (size_t)c * 7;
  float acc = b[c];
  #pragma unroll
  for (int k = 0; k < 7; ++k) {
    int ti = t + k - 6;
    if (ti >= 0) acc = fmaf(wc[k], xc[ti], acc);
  }
  y[(size_t)c * L + t] = acc;
}

// ConvNeXt epilogue: out_cf[c, t] = input_cf[c, t] + x_tf[t, c] * gamma[c]
__global__ void k_convnext_epilogue(const float *input_cf, const float *x_tf,
                                    const float *gamma, float *out_cf, int C, int L) {
  int t = blockIdx.x * blockDim.x + threadIdx.x;
  int c = blockIdx.y;
  if (t >= L || c >= C) return;
  size_t off_cf = (size_t)c * L + t;
  out_cf[off_cf] = input_cf[off_cf] + x_tf[(size_t)t * C + c] * gamma[c];
}

// Vector subtract in-place: a[i] -= b[i]
__global__ void k_sub_inplace(float *a, const float *b, size_t n) {
  size_t idx = (size_t)blockIdx.x * blockDim.x + threadIdx.x;
  if (idx < n) a[idx] -= b[idx];
}

// Tiled Linear GEMM: Y[M, N] = X[M, K] @ W[N, K]^T + bias[N]
// Optional LayerScale + residual: Y[m, n] = res[m, n] + (acc + bias) * gamma[n]
template <int BM, int BN, int BK, int TM, int TN>
__global__ void k_gemm_nt(const float *__restrict__ X,
                          const float *__restrict__ W,
                          const float *__restrict__ bias,
                          const float *__restrict__ gamma,
                          const float *__restrict__ res,
                          float *__restrict__ Y,
                          int M, int N, int K) {
  __shared__ float As[BK][BM + 1];
  __shared__ float Bs[BK][BN + 1];

  const int tid = threadIdx.x;
  const int ty = tid >> 4;
  const int tx = tid & 15;
  const int block_m = blockIdx.y * BM;
  const int block_n = blockIdx.x * BN;

  float acc[TM][TN];
  #pragma unroll
  for (int i = 0; i < TM; ++i)
    #pragma unroll
    for (int j = 0; j < TN; ++j)
      acc[i][j] = 0.0f;

  for (int k0 = 0; k0 < K; k0 += BK) {
    #pragma unroll
    for (int idx = tid; idx < BM * BK; idx += 256) {
      int bm = idx / BK;
      int bk = idx % BK;
      int m = block_m + bm;
      int k = k0 + bk;
      As[bk][bm] = (m < M && k < K) ? X[(size_t)m * K + k] : 0.0f;
    }
    #pragma unroll
    for (int idx = tid; idx < BN * BK; idx += 256) {
      int bn = idx / BK;
      int bk = idx % BK;
      int n = block_n + bn;
      int k = k0 + bk;
      Bs[bk][bn] = (n < N && k < K) ? W[(size_t)n * K + k] : 0.0f;
    }
    __syncthreads();

    #pragma unroll
    for (int bk = 0; bk < BK; ++bk) {
      float a_reg[TM];
      float b_reg[TN];
      #pragma unroll
      for (int i = 0; i < TM; ++i) a_reg[i] = As[bk][ty + 16 * i];
      #pragma unroll
      for (int j = 0; j < TN; ++j) b_reg[j] = Bs[bk][tx + 16 * j];
      #pragma unroll
      for (int i = 0; i < TM; ++i)
        #pragma unroll
        for (int j = 0; j < TN; ++j)
          acc[i][j] = fmaf(a_reg[i], b_reg[j], acc[i][j]);
    }
    __syncthreads();
  }

  #pragma unroll
  for (int i = 0; i < TM; ++i) {
    int m = block_m + ty + 16 * i;
    if (m < M) {
      #pragma unroll
      for (int j = 0; j < TN; ++j) {
        int n = block_n + tx + 16 * j;
        if (n < N) {
          float v = acc[i][j] + (bias ? bias[n] : 0.0f);
          if (gamma) v *= gamma[n];
          size_t off = (size_t)m * N + n;
          if (res) v += res[off];
          Y[off] = v;
        }
      }
    }
  }
}

// Tiled Implicit-GEMM CausalConv1d:
// X: [C_in, L_in], W_perm: [K, C_out, C_in], Y: [C_out, L_out]
// Causal left-pad = (K - 1) * dilation + 1 - stride, right extra-pad to multiple of stride
template <int BM, int BN, int BK, int TM, int TN>
__global__ void k_causal_conv1d(const float *__restrict__ X,
                                const float *__restrict__ W_perm,
                                const float *__restrict__ bias,
                                const float *__restrict__ residual,
                                float *__restrict__ Y,
                                int C_in, int C_out, int L_in, int L_out,
                                int K, int stride, int dilation, int apply_tanh) {
  __shared__ float As[BK][BM + 1];
  __shared__ float Bs[BK][BN + 1];

  const int tid = threadIdx.x;
  const int ty = tid >> 4;
  const int tx = tid & 15;
  const int block_m = blockIdx.y * BM;
  const int block_n = blockIdx.x * BN;
  const int pad = (K - 1) * dilation + 1 - stride;

  float acc[TM][TN];
  #pragma unroll
  for (int i = 0; i < TM; ++i)
    #pragma unroll
    for (int j = 0; j < TN; ++j)
      acc[i][j] = 0.0f;

  for (int k = 0; k < K; ++k) {
    const float *Wk = W_perm + (size_t)k * C_out * C_in;
    const int k_shift = k * dilation - pad;
    for (int c0 = 0; c0 < C_in; c0 += BK) {
      #pragma unroll
      for (int idx = tid; idx < BM * BK; idx += 256) {
        int bm = idx / BK;
        int bk = idx % BK;
        int c_out = block_m + bm;
        int c_in = c0 + bk;
        As[bk][bm] = (c_out < C_out && c_in < C_in) ? Wk[(size_t)c_out * C_in + c_in] : 0.0f;
      }
      #pragma unroll
      for (int idx = tid; idx < BK * BN; idx += 256) {
        int bk = idx / BN;
        int bn = idx % BN;
        int c_in = c0 + bk;
        int t_out = block_n + bn;
        float val = 0.0f;
        if (c_in < C_in && t_out < L_out) {
          int t_in = t_out * stride + k_shift;
          if (t_in >= 0 && t_in < L_in) {
            val = X[(size_t)c_in * L_in + t_in];
          }
        }
        Bs[bk][bn] = val;
      }
      __syncthreads();

      #pragma unroll
      for (int bk = 0; bk < BK; ++bk) {
        float a_reg[TM];
        float b_reg[TN];
        #pragma unroll
        for (int i = 0; i < TM; ++i) a_reg[i] = As[bk][ty + 16 * i];
        #pragma unroll
        for (int j = 0; j < TN; ++j) b_reg[j] = Bs[bk][tx + 16 * j];
        #pragma unroll
        for (int i = 0; i < TM; ++i)
          #pragma unroll
          for (int j = 0; j < TN; ++j)
            acc[i][j] = fmaf(a_reg[i], b_reg[j], acc[i][j]);
      }
      __syncthreads();
    }
  }

  #pragma unroll
  for (int i = 0; i < TM; ++i) {
    int c_out = block_m + ty + 16 * i;
    if (c_out < C_out) {
      float b = bias ? bias[c_out] : 0.0f;
      #pragma unroll
      for (int j = 0; j < TN; ++j) {
        int t_out = block_n + tx + 16 * j;
        if (t_out < L_out) {
          float v = acc[i][j] + b;
          size_t off = (size_t)c_out * L_out + t_out;
          if (residual) v += residual[off];
          if (apply_tanh) v = tanhf(v);
          Y[off] = v;
        }
      }
    }
  }
}

// Tiled Implicit-GEMM CausalTransConv1d (K = R * S, exact unpad(0, K - S) -> L_out = L_in * S):
// X: [C_in, L_in], W_perm: [R, C_out * S, C_in], Y: [C_out, L_in * S]
template <int BM, int BN, int BK, int TM, int TN>
__global__ void k_causal_convt1d(const float *__restrict__ X,
                                 const float *__restrict__ W_perm,
                                 const float *__restrict__ bias,
                                 float *__restrict__ Y,
                                 int C_in, int C_out, int L_in, int S, int R) {
  __shared__ float As[BK][BM + 1];
  __shared__ float Bs[BK][BN + 1];

  const int tid = threadIdx.x;
  const int ty = tid >> 4;
  const int tx = tid & 15;
  const int block_m = blockIdx.y * BM;
  const int block_n = blockIdx.x * BN;
  const int M = C_out * S;

  float acc[TM][TN];
  #pragma unroll
  for (int i = 0; i < TM; ++i)
    #pragma unroll
    for (int j = 0; j < TN; ++j)
      acc[i][j] = 0.0f;

  for (int p = 0; p < R; ++p) {
    const float *Wp = W_perm + (size_t)p * M * C_in;
    for (int c0 = 0; c0 < C_in; c0 += BK) {
      #pragma unroll
      for (int idx = tid; idx < BM * BK; idx += 256) {
        int bm = idx / BK;
        int bk = idx % BK;
        int m = block_m + bm;
        int c_in = c0 + bk;
        As[bk][bm] = (m < M && c_in < C_in) ? Wp[(size_t)m * C_in + c_in] : 0.0f;
      }
      #pragma unroll
      for (int idx = tid; idx < BK * BN; idx += 256) {
        int bk = idx / BN;
        int bn = idx % BN;
        int c_in = c0 + bk;
        int q = block_n + bn;
        float val = 0.0f;
        if (c_in < C_in && q < L_in) {
          int t_in = q - p;
          if (t_in >= 0) val = X[(size_t)c_in * L_in + t_in];
        }
        Bs[bk][bn] = val;
      }
      __syncthreads();

      #pragma unroll
      for (int bk = 0; bk < BK; ++bk) {
        float a_reg[TM];
        float b_reg[TN];
        #pragma unroll
        for (int i = 0; i < TM; ++i) a_reg[i] = As[bk][ty + 16 * i];
        #pragma unroll
        for (int j = 0; j < TN; ++j) b_reg[j] = Bs[bk][tx + 16 * j];
        #pragma unroll
        for (int i = 0; i < TM; ++i)
          #pragma unroll
          for (int j = 0; j < TN; ++j)
            acc[i][j] = fmaf(a_reg[i], b_reg[j], acc[i][j]);
      }
      __syncthreads();
    }
  }

  size_t L_out = (size_t)L_in * S;
  #pragma unroll
  for (int i = 0; i < TM; ++i) {
    int m = block_m + ty + 16 * i;
    if (m < M) {
      int c_out = m / S;
      int r = m % S;
      float b = bias ? bias[c_out] : 0.0f;
      #pragma unroll
      for (int j = 0; j < TN; ++j) {
        int q = block_n + tx + 16 * j;
        if (q < L_in) {
          Y[(size_t)c_out * L_out + (size_t)q * S + r] = acc[i][j] + b;
        }
      }
    }
  }
}

// Encoder VQ nearest-neighbor lookup (L2-normalized Euclidean distance, matches dac/nn/quantize.py)
// z_e: [8, T], codebook: [V, 8] -> codes_row: [T], z_p: [8, T]
__global__ void k_vq_nearest(const float *z_e, const float *codebook,
                             int32_t *codes_row, float *z_p, int T, int V) {
  int t = blockIdx.x;
  if (t >= T) return;

  float e[8];
  float e_sq = 0.0f;
  #pragma unroll
  for (int d = 0; d < 8; ++d) {
    e[d] = z_e[(size_t)d * T + t];
    e_sq += e[d] * e[d];
  }
  float e_inv = 1.0f / fmaxf(sqrtf(e_sq), 1e-12f);
  float en_sq = 0.0f;
  #pragma unroll
  for (int d = 0; d < 8; ++d) {
    e[d] *= e_inv;
    en_sq += e[d] * e[d];
  }

  float best_neg_dist = -1e30f;
  int best_idx = 0;
  for (int v = threadIdx.x; v < V; v += blockDim.x) {
    const float *cb = codebook + (size_t)v * 8;
    float cb_sq = 0.0f;
    #pragma unroll
    for (int d = 0; d < 8; ++d) cb_sq += cb[d] * cb[d];
    float cb_inv = 1.0f / fmaxf(sqrtf(cb_sq), 1e-12f);
    float dot = 0.0f;
    float cbn_sq = 0.0f;
    #pragma unroll
    for (int d = 0; d < 8; ++d) {
      float cn = cb[d] * cb_inv;
      dot += e[d] * cn;
      cbn_sq += cn * cn;
    }
    float neg_dist = -(en_sq - 2.0f * dot + cbn_sq);
    if (neg_dist > best_neg_dist || (neg_dist == best_neg_dist && v < best_idx)) {
      best_neg_dist = neg_dist;
      best_idx = v;
    }
  }

  // Block reduction (256 threads -> 8 warps)
  for (int off = 16; off > 0; off >>= 1) {
    float ov = __shfl_down_sync(0xffffffffu, best_neg_dist, off);
    int oi = __shfl_down_sync(0xffffffffu, best_idx, off);
    if (ov > best_neg_dist || (ov == best_neg_dist && oi < best_idx)) {
      best_neg_dist = ov;
      best_idx = oi;
    }
  }
  __shared__ float sm_val[8];
  __shared__ int sm_idx[8];
  int warp = threadIdx.x >> 5;
  int lane = threadIdx.x & 31;
  if (lane == 0) {
    sm_val[warp] = best_neg_dist;
    sm_idx[warp] = best_idx;
  }
  __syncthreads();
  if (warp == 0) {
    float v = (lane < 8) ? sm_val[lane] : -1e30f;
    int i = (lane < 8) ? sm_idx[lane] : V;
    for (int off = 4; off > 0; off >>= 1) {
      float ov = __shfl_down_sync(0xffffffffu, v, off);
      int oi = __shfl_down_sync(0xffffffffu, i, off);
      if (ov > v || (ov == v && oi < i)) { v = ov; i = oi; }
    }
    if (lane == 0) {
      codes_row[t] = i;
      const float *cb = codebook + (size_t)i * 8;
      #pragma unroll
      for (int d = 0; d < 8; ++d) z_p[(size_t)d * T + t] = cb[d];
    }
  }
}

// ============================================================================
// Kernel Launch Wrappers
// ============================================================================

static void launch_gemm_nt(const float *X, const float *W, const float *bias,
                           const float *gamma, const float *res, float *Y,
                           int M, int N, int K, cudaStream_t s) {
  dim3 block(256);
  if (N >= 128 && M >= 64) {
    dim3 grid((N + 127) / 128, (M + 63) / 64);
    k_gemm_nt<64, 128, 16, 4, 8><<<grid, block, 0, s>>>(X, W, bias, gamma, res, Y, M, N, K);
  } else {
    dim3 grid((N + 63) / 64, (M + 63) / 64);
    k_gemm_nt<64, 64, 16, 4, 4><<<grid, block, 0, s>>>(X, W, bias, gamma, res, Y, M, N, K);
  }
}

static void launch_causal_conv1d(const float *X, const float *W_perm, const float *bias,
                                 const float *residual, float *Y,
                                 int C_in, int C_out, int L_in, int K,
                                 int stride, int dilation, int apply_tanh, cudaStream_t s) {
  int L_out = (L_in + stride - 1) / stride;
  dim3 block(256);
  if (L_out >= 512) {
    dim3 grid((L_out + 127) / 128, (C_out + 63) / 64);
    k_causal_conv1d<64, 128, 16, 4, 8><<<grid, block, 0, s>>>(
        X, W_perm, bias, residual, Y, C_in, C_out, L_in, L_out, K, stride, dilation, apply_tanh);
  } else {
    dim3 grid((L_out + 63) / 64, (C_out + 63) / 64);
    k_causal_conv1d<64, 64, 16, 4, 4><<<grid, block, 0, s>>>(
        X, W_perm, bias, residual, Y, C_in, C_out, L_in, L_out, K, stride, dilation, apply_tanh);
  }
}

static void launch_causal_convt1d(const float *X, const float *W_perm, const float *bias,
                                  float *Y, int C_in, int C_out, int L_in, int S, int R,
                                  cudaStream_t s) {
  int M = C_out * S;
  dim3 block(256);
  if (L_in >= 512) {
    dim3 grid((L_in + 127) / 128, (M + 63) / 64);
    k_causal_convt1d<64, 128, 16, 4, 8><<<grid, block, 0, s>>>(
        X, W_perm, bias, Y, C_in, C_out, L_in, S, R);
  } else {
    dim3 grid((L_in + 63) / 64, (M + 63) / 64);
    k_causal_convt1d<64, 64, 16, 4, 4><<<grid, block, 0, s>>>(
        X, W_perm, bias, Y, C_in, C_out, L_in, S, R);
  }
}

static void launch_snake1d(const float *x, const float *alpha, float *y,
                           int C, int L, cudaStream_t s) {
  size_t total = (size_t)C * L;
  int blocks = (int)((total + 255) / 256);
  k_snake1d<<<blocks, 256, 0, s>>>(x, alpha, y, C, L);
}

static void launch_transpose_2d(const float *src, float *dst, int A, int B, cudaStream_t s) {
  dim3 block(32, 32);
  dim3 grid((B + 31) / 32, (A + 31) / 32);
  k_transpose_2d<<<grid, block, 0, s>>>(src, dst, A, B);
}

// ============================================================================
// Model Weight Structures & Single-Arena GPU Loader
// ============================================================================

struct ConvLayerW {
  float *w; // permuted [K, C_out, C_in] for Conv1d, or [R, C_out*S, C_in] for ConvTranspose1d
  float *b; // [C_out]
};

struct ResidualUnitW {
  float     *alpha0;
  ConvLayerW conv1; // k=7, dil=1/3/9
  float     *alpha1;
  ConvLayerW conv2; // k=1
};

struct DecoderBlockW {
  float        *alpha;
  ConvLayerW    upconv; // CausalTransConv1d(k=2s, s=s)
  ResidualUnitW res[3]; // dil = 1, 3, 9
};

struct EncoderBlockW {
  ResidualUnitW res[3]; // dil = 1, 3, 9
  float        *alpha;
  ConvLayerW    downconv; // CausalConv1d(k=2s, s=s)
};

struct TransformerLayerW {
  float *wqkv;       // [3072, 1024]
  float *wo;         // [1024, 1024]
  float *w1;         // [3072, 1024]
  float *w3;         // [3072, 1024]
  float *w2;         // [1024, 3072]
  float *attn_norm;  // [1024]
  float *ffn_norm;   // [1024]
  float *attn_gamma; // [1024]
  float *ffn_gamma;  // [1024]
};

struct TransformerW {
  int               n_layer;
  int               window_size;
  TransformerLayerW layers[8];
  float            *norm; // [1024]
};

struct ConvNeXtW {
  float *dw_w;    // [1024, 7]
  float *dw_b;    // [1024]
  float *norm_w;  // [1024]
  float *norm_b;  // [1024]
  float *pw1_w;   // [4096, 1024]
  float *pw1_b;   // [4096]
  float *pw2_w;   // [1024, 4096]
  float *pw2_b;   // [1024]
  float *gamma;   // [1024]
};

struct UpDownStageW {
  ConvLayerW conv;
  ConvNeXtW  cnx;
};

struct DacWeights {
  // Single GPU arena for decoder weights
  float  *dec_arena;
  size_t  dec_arena_floats;
  int     dec_tensors_loaded;

  // Optional single GPU arena for encoder weights (only loaded if --encode requested)
  float  *enc_arena;
  size_t  enc_arena_floats;
  int     enc_tensors_loaded;
  int     has_encoder;

  // RVQ (shared codebooks + out_proj in dec_arena; in_proj in enc_arena)
  float *cb_w[DAC_NUM_CODEBOOKS];
  float *out_proj_w[DAC_NUM_CODEBOOKS];
  float *out_proj_b[DAC_NUM_CODEBOOKS];
  float *in_proj_w[DAC_NUM_CODEBOOKS];
  float *in_proj_b[DAC_NUM_CODEBOOKS];

  // Decoder path
  TransformerW  post_module;    // 8 layers, win=128
  UpDownStageW  upsample[2];    // k=2, s=2
  ConvLayerW    dec_in_conv;    // 1024 -> 1536, k=7
  DecoderBlockW dec_blocks[4];  // rates [8, 8, 4, 2]
  float        *dec_out_alpha;  // [96]
  ConvLayerW    dec_out_conv;   // 96 -> 1, k=7

  // Encoder path
  ConvLayerW    enc_in_conv;    // 1 -> 64, k=7
  EncoderBlockW enc_blocks[4];  // rates [2, 4, 8, 8]
  TransformerW  enc_trans;      // 4 layers, win=512 (encoder.block.4.block.5)
  float        *enc_out_alpha;  // [1024]
  ConvLayerW    enc_out_conv;   // 1024 -> 1024, k=3
  UpDownStageW  downsample[2];  // k=2, s=2
  TransformerW  pre_module;     // 8 layers, win=128
};

struct ArenaBuilder {
  const dac_st_file_t *st;
  float               *base;
  size_t               cursor;
  size_t               capacity;
  void                *d_stage;
  size_t               stage_bytes;
  int                  count;
  int                  dry_run;
};

static size_t align_floats(size_t n) {
  return (n + 63u) & ~(size_t)63u;
}

static size_t st_entry_numel(const dac_st_entry_t *e) {
  size_t n = 1;
  for (int i = 0; i < e->rank; ++i) n *= (size_t)e->shape[i];
  return n;
}

static float *arena_load_raw(ArenaBuilder *ab, const char *name, size_t expected_numel) {
  const dac_st_entry_t *e = dac_st_find(ab->st, name);
  if (!e) {
    fprintf(stderr, "[fish_s2_dac] Missing tensor in safetensors: %s\n", name);
    exit(1);
  }
  size_t numel = st_entry_numel(e);
  if (numel != expected_numel) {
    fprintf(stderr, "[fish_s2_dac] Shape mismatch for %s: got %zu elems, expected %zu\n",
            name, numel, expected_numel);
    exit(1);
  }
  size_t off = ab->cursor;
  ab->cursor += align_floats(numel);
  if (ab->dry_run) return NULL;

  float *dst = ab->base + off;
  const uint8_t *src = (const uint8_t *)ab->st->map_base + ab->st->payload_off + e->off_start;
  size_t nbytes = (size_t)(e->off_end - e->off_start);

  if (e->dtype == DAC_ST_F32) {
    CUDA_CHECK(cudaMemcpy(dst, src, nbytes, cudaMemcpyHostToDevice));
  } else if (e->dtype == DAC_ST_BF16 || e->dtype == DAC_ST_F16) {
    if (nbytes > ab->stage_bytes) {
      fprintf(stderr, "[fish_s2_dac] Staging buffer too small for %s (%zu B)\n", name, nbytes);
      exit(1);
    }
    CUDA_CHECK(cudaMemcpy(ab->d_stage, src, nbytes, cudaMemcpyHostToDevice));
    int blocks = (int)((numel + 255) / 256);
    if (e->dtype == DAC_ST_BF16) {
      k_bf16_to_f32<<<blocks, 256>>>((const __nv_bfloat16 *)ab->d_stage, dst, numel);
    } else {
      k_f16_to_f32<<<blocks, 256>>>((const __half *)ab->d_stage, dst, numel);
    }
    CUDA_CHECK(cudaGetLastError());
  } else {
    fprintf(stderr, "[fish_s2_dac] Unsupported dtype for %s\n", name);
    exit(1);
  }
  dac_st_evict(ab->st, e->off_start, e->off_end);
  ab->count++;
  return dst;
}

static float *arena_load_conv1d_w(ArenaBuilder *ab, const char *name,
                                  int C_out, int C_in, int K) {
  size_t numel = (size_t)C_out * C_in * K;
  if (K == 1) return arena_load_raw(ab, name, numel);

  const dac_st_entry_t *e = dac_st_find(ab->st, name);
  if (!e) {
    fprintf(stderr, "[fish_s2_dac] Missing tensor: %s\n", name);
    exit(1);
  }
  if (st_entry_numel(e) != numel) {
    fprintf(stderr, "[fish_s2_dac] Shape mismatch for %s\n", name);
    exit(1);
  }
  size_t off = ab->cursor;
  ab->cursor += align_floats(numel);
  if (ab->dry_run) return NULL;

  float *dst = ab->base + off;
  float *tmp = (float *)ab->d_stage;
  const uint8_t *src = (const uint8_t *)ab->st->map_base + ab->st->payload_off + e->off_start;
  size_t nbytes = (size_t)(e->off_end - e->off_start);

  if (e->dtype == DAC_ST_F32) {
    CUDA_CHECK(cudaMemcpy(tmp, src, nbytes, cudaMemcpyHostToDevice));
  } else {
    // Copy compact bf16/f16 to tail of staging buffer and expand to head
    uint8_t *raw_d = (uint8_t *)ab->d_stage + ab->stage_bytes - nbytes;
    CUDA_CHECK(cudaMemcpy(raw_d, src, nbytes, cudaMemcpyHostToDevice));
    int blocks = (int)((numel + 255) / 256);
    if (e->dtype == DAC_ST_BF16) k_bf16_to_f32<<<blocks, 256>>>((const __nv_bfloat16 *)raw_d, tmp, numel);
    else k_f16_to_f32<<<blocks, 256>>>((const __half *)raw_d, tmp, numel);
  }
  int blocks = (int)((numel + 255) / 256);
  k_permute_conv1d_w<<<blocks, 256>>>(tmp, dst, C_out, C_in, K);
  CUDA_CHECK(cudaGetLastError());
  dac_st_evict(ab->st, e->off_start, e->off_end);
  ab->count++;
  return dst;
}

static float *arena_load_convt1d_w(ArenaBuilder *ab, const char *name,
                                   int C_in, int C_out, int S, int R) {
  int K = R * S;
  size_t numel = (size_t)C_in * C_out * K;
  const dac_st_entry_t *e = dac_st_find(ab->st, name);
  if (!e) {
    fprintf(stderr, "[fish_s2_dac] Missing tensor: %s\n", name);
    exit(1);
  }
  if (st_entry_numel(e) != numel) {
    fprintf(stderr, "[fish_s2_dac] Shape mismatch for %s\n", name);
    exit(1);
  }
  size_t off = ab->cursor;
  ab->cursor += align_floats(numel);
  if (ab->dry_run) return NULL;

  float *dst = ab->base + off;
  float *tmp = (float *)ab->d_stage;
  const uint8_t *src = (const uint8_t *)ab->st->map_base + ab->st->payload_off + e->off_start;
  size_t nbytes = (size_t)(e->off_end - e->off_start);

  if (e->dtype == DAC_ST_F32) {
    CUDA_CHECK(cudaMemcpy(tmp, src, nbytes, cudaMemcpyHostToDevice));
  } else {
    uint8_t *raw_d = (uint8_t *)ab->d_stage + ab->stage_bytes - nbytes;
    CUDA_CHECK(cudaMemcpy(raw_d, src, nbytes, cudaMemcpyHostToDevice));
    int blocks = (int)((numel + 255) / 256);
    if (e->dtype == DAC_ST_BF16) k_bf16_to_f32<<<blocks, 256>>>((const __nv_bfloat16 *)raw_d, tmp, numel);
    else k_f16_to_f32<<<blocks, 256>>>((const __half *)raw_d, tmp, numel);
  }
  int blocks = (int)((numel + 255) / 256);
  k_permute_convt1d_w<<<blocks, 256>>>(tmp, dst, C_in, C_out, S, R);
  CUDA_CHECK(cudaGetLastError());
  dac_st_evict(ab->st, e->off_start, e->off_end);
  ab->count++;
  return dst;
}

static void load_transformer_w(ArenaBuilder *ab, TransformerW *tw,
                               const char *prefix, int n_layer, int win_size) {
  char k[160];
  tw->n_layer = n_layer;
  tw->window_size = win_size;
  for (int l = 0; l < n_layer; ++l) {
    TransformerLayerW *lw = &tw->layers[l];
    snprintf(k, sizeof(k), "%s.layers.%d.attention.wqkv.weight", prefix, l);
    lw->wqkv = arena_load_raw(ab, k, 3072 * 1024);
    snprintf(k, sizeof(k), "%s.layers.%d.attention.wo.weight", prefix, l);
    lw->wo = arena_load_raw(ab, k, 1024 * 1024);
    snprintf(k, sizeof(k), "%s.layers.%d.feed_forward.w1.weight", prefix, l);
    lw->w1 = arena_load_raw(ab, k, 3072 * 1024);
    snprintf(k, sizeof(k), "%s.layers.%d.feed_forward.w3.weight", prefix, l);
    lw->w3 = arena_load_raw(ab, k, 3072 * 1024);
    snprintf(k, sizeof(k), "%s.layers.%d.feed_forward.w2.weight", prefix, l);
    lw->w2 = arena_load_raw(ab, k, 1024 * 3072);
    snprintf(k, sizeof(k), "%s.layers.%d.attention_norm.weight", prefix, l);
    lw->attn_norm = arena_load_raw(ab, k, 1024);
    snprintf(k, sizeof(k), "%s.layers.%d.ffn_norm.weight", prefix, l);
    lw->ffn_norm = arena_load_raw(ab, k, 1024);
    snprintf(k, sizeof(k), "%s.layers.%d.attention_layer_scale.gamma", prefix, l);
    lw->attn_gamma = arena_load_raw(ab, k, 1024);
    snprintf(k, sizeof(k), "%s.layers.%d.ffn_layer_scale.gamma", prefix, l);
    lw->ffn_gamma = arena_load_raw(ab, k, 1024);
  }
  snprintf(k, sizeof(k), "%s.norm.weight", prefix);
  tw->norm = arena_load_raw(ab, k, 1024);
}

static void load_convnext_w(ArenaBuilder *ab, ConvNeXtW *c, const char *prefix) {
  char k[160];
  snprintf(k, sizeof(k), "%s.dwconv.conv.weight", prefix);
  c->dw_w = arena_load_raw(ab, k, 1024 * 7);
  snprintf(k, sizeof(k), "%s.dwconv.conv.bias", prefix);
  c->dw_b = arena_load_raw(ab, k, 1024);
  snprintf(k, sizeof(k), "%s.norm.weight", prefix);
  c->norm_w = arena_load_raw(ab, k, 1024);
  snprintf(k, sizeof(k), "%s.norm.bias", prefix);
  c->norm_b = arena_load_raw(ab, k, 1024);
  snprintf(k, sizeof(k), "%s.pwconv1.weight", prefix);
  c->pw1_w = arena_load_raw(ab, k, 4096 * 1024);
  snprintf(k, sizeof(k), "%s.pwconv1.bias", prefix);
  c->pw1_b = arena_load_raw(ab, k, 4096);
  snprintf(k, sizeof(k), "%s.pwconv2.weight", prefix);
  c->pw2_w = arena_load_raw(ab, k, 1024 * 4096);
  snprintf(k, sizeof(k), "%s.pwconv2.bias", prefix);
  c->pw2_b = arena_load_raw(ab, k, 1024);
  snprintf(k, sizeof(k), "%s.gamma", prefix);
  c->gamma = arena_load_raw(ab, k, 1024);
}

static void load_resunit_w(ArenaBuilder *ab, ResidualUnitW *ru, const char *prefix, int C) {
  char k[160];
  snprintf(k, sizeof(k), "%s.block.0.alpha", prefix);
  ru->alpha0 = arena_load_raw(ab, k, (size_t)C);
  snprintf(k, sizeof(k), "%s.block.1.conv.weight", prefix);
  ru->conv1.w = arena_load_conv1d_w(ab, k, C, C, 7);
  snprintf(k, sizeof(k), "%s.block.1.conv.bias", prefix);
  ru->conv1.b = arena_load_raw(ab, k, (size_t)C);
  snprintf(k, sizeof(k), "%s.block.2.alpha", prefix);
  ru->alpha1 = arena_load_raw(ab, k, (size_t)C);
  snprintf(k, sizeof(k), "%s.block.3.conv.weight", prefix);
  ru->conv2.w = arena_load_conv1d_w(ab, k, C, C, 1);
  snprintf(k, sizeof(k), "%s.block.3.conv.bias", prefix);
  ru->conv2.b = arena_load_raw(ab, k, (size_t)C);
}

static void bind_decoder_weights(ArenaBuilder *ab, DacWeights *w) {
  char k[160];
  // RVQ codebooks + out_proj (30 tensors)
  w->cb_w[0]       = arena_load_raw(ab, "quantizer.semantic_quantizer.quantizers.0.codebook.weight", 4096 * 8);
  w->out_proj_w[0] = arena_load_raw(ab, "quantizer.semantic_quantizer.quantizers.0.out_proj.weight", 1024 * 8);
  w->out_proj_b[0] = arena_load_raw(ab, "quantizer.semantic_quantizer.quantizers.0.out_proj.bias", 1024);
  for (int i = 0; i < 9; ++i) {
    snprintf(k, sizeof(k), "quantizer.quantizer.quantizers.%d.codebook.weight", i);
    w->cb_w[i + 1] = arena_load_raw(ab, k, 1024 * 8);
    snprintf(k, sizeof(k), "quantizer.quantizer.quantizers.%d.out_proj.weight", i);
    w->out_proj_w[i + 1] = arena_load_raw(ab, k, 1024 * 8);
    snprintf(k, sizeof(k), "quantizer.quantizer.quantizers.%d.out_proj.bias", i);
    w->out_proj_b[i + 1] = arena_load_raw(ab, k, 1024);
  }

  // post_module: 8 layers, window=128 (73 tensors)
  load_transformer_w(ab, &w->post_module, "quantizer.post_module", 8, 128);

  // upsample: 2 stages (22 tensors)
  for (int s = 0; s < 2; ++s) {
    snprintf(k, sizeof(k), "quantizer.upsample.%d.0.conv.weight", s);
    w->upsample[s].conv.w = arena_load_convt1d_w(ab, k, 1024, 1024, 2, 1);
    snprintf(k, sizeof(k), "quantizer.upsample.%d.0.conv.bias", s);
    w->upsample[s].conv.b = arena_load_raw(ab, k, 1024);
    snprintf(k, sizeof(k), "quantizer.upsample.%d.1", s);
    load_convnext_w(ab, &w->upsample[s].cnx, k);
  }

  // DAC Decoder (89 tensors)
  w->dec_in_conv.w = arena_load_conv1d_w(ab, "decoder.model.0.conv.weight", 1536, 1024, 7);
  w->dec_in_conv.b = arena_load_raw(ab, "decoder.model.0.conv.bias", 1536);

  const int dec_rates[4] = {8, 8, 4, 2};
  for (int b = 0; b < 4; ++b) {
    int in_c = DAC_DECODER_DIM >> b;
    int out_c = DAC_DECODER_DIM >> (b + 1);
    int s = dec_rates[b];
    DecoderBlockW *db = &w->dec_blocks[b];
    snprintf(k, sizeof(k), "decoder.model.%d.block.0.alpha", b + 1);
    db->alpha = arena_load_raw(ab, k, (size_t)in_c);
    snprintf(k, sizeof(k), "decoder.model.%d.block.1.conv.weight", b + 1);
    db->upconv.w = arena_load_convt1d_w(ab, k, in_c, out_c, s, 2);
    snprintf(k, sizeof(k), "decoder.model.%d.block.1.conv.bias", b + 1);
    db->upconv.b = arena_load_raw(ab, k, (size_t)out_c);
    for (int u = 0; u < 3; ++u) {
      snprintf(k, sizeof(k), "decoder.model.%d.block.%d", b + 1, u + 2);
      load_resunit_w(ab, &db->res[u], k, out_c);
    }
  }

  w->dec_out_alpha = arena_load_raw(ab, "decoder.model.5.alpha", 96);
  w->dec_out_conv.w = arena_load_conv1d_w(ab, "decoder.model.6.conv.weight", 1, 96, 7);
  w->dec_out_conv.b = arena_load_raw(ab, "decoder.model.6.conv.bias", 1);
}

static void bind_encoder_weights(ArenaBuilder *ab, DacWeights *w) {
  char k[160];
  // Encoder initial conv (2 tensors)
  w->enc_in_conv.w = arena_load_conv1d_w(ab, "encoder.block.0.conv.weight", 64, 1, 7);
  w->enc_in_conv.b = arena_load_raw(ab, "encoder.block.0.conv.bias", 64);

  // Encoder blocks 1..4 (84 tensors + 37 transformer tensors)
  const int enc_rates[4] = {2, 4, 8, 8};
  int cur_c = DAC_ENCODER_DIM;
  for (int b = 0; b < 4; ++b) {
    int in_c = cur_c;
    int out_c = cur_c * 2;
    int s = enc_rates[b];
    EncoderBlockW *eb = &w->enc_blocks[b];
    for (int u = 0; u < 3; ++u) {
      snprintf(k, sizeof(k), "encoder.block.%d.block.%d", b + 1, u);
      load_resunit_w(ab, &eb->res[u], k, in_c);
    }
    snprintf(k, sizeof(k), "encoder.block.%d.block.3.alpha", b + 1);
    eb->alpha = arena_load_raw(ab, k, (size_t)in_c);
    snprintf(k, sizeof(k), "encoder.block.%d.block.4.conv.weight", b + 1);
    eb->downconv.w = arena_load_conv1d_w(ab, k, out_c, in_c, 2 * s);
    snprintf(k, sizeof(k), "encoder.block.%d.block.4.conv.bias", b + 1);
    eb->downconv.b = arena_load_raw(ab, k, (size_t)out_c);
    cur_c = out_c;
  }
  load_transformer_w(ab, &w->enc_trans, "encoder.block.4.block.5", 4, 512);

  // Encoder final snake + conv (3 tensors)
  w->enc_out_alpha = arena_load_raw(ab, "encoder.block.5.alpha", 1024);
  w->enc_out_conv.w = arena_load_conv1d_w(ab, "encoder.block.6.conv.weight", 1024, 1024, 3);
  w->enc_out_conv.b = arena_load_raw(ab, "encoder.block.6.conv.bias", 1024);

  // quantizer.downsample: 2 stages (22 tensors)
  for (int s = 0; s < 2; ++s) {
    snprintf(k, sizeof(k), "quantizer.downsample.%d.0.conv.weight", s);
    w->downsample[s].conv.w = arena_load_conv1d_w(ab, k, 1024, 1024, 2);
    snprintf(k, sizeof(k), "quantizer.downsample.%d.0.conv.bias", s);
    w->downsample[s].conv.b = arena_load_raw(ab, k, 1024);
    snprintf(k, sizeof(k), "quantizer.downsample.%d.1", s);
    load_convnext_w(ab, &w->downsample[s].cnx, k);
  }

  // quantizer.pre_module: 8 layers, window=128 (73 tensors)
  load_transformer_w(ab, &w->pre_module, "quantizer.pre_module", 8, 128);

  // RVQ in_proj (20 tensors)
  w->in_proj_w[0] = arena_load_raw(ab, "quantizer.semantic_quantizer.quantizers.0.in_proj.weight", 8 * 1024);
  w->in_proj_b[0] = arena_load_raw(ab, "quantizer.semantic_quantizer.quantizers.0.in_proj.bias", 8);
  for (int i = 0; i < 9; ++i) {
    snprintf(k, sizeof(k), "quantizer.quantizer.quantizers.%d.in_proj.weight", i);
    w->in_proj_w[i + 1] = arena_load_raw(ab, k, 8 * 1024);
    snprintf(k, sizeof(k), "quantizer.quantizer.quantizers.%d.in_proj.bias", i);
    w->in_proj_b[i + 1] = arena_load_raw(ab, k, 8);
  }
}

static int dac_load_weights(DacWeights *w, const char *codec_path, int load_encoder) {
  memset(w, 0, sizeof(*w));
  dac_st_file_t st;
  if (dac_st_open(&st, codec_path) != 0) return -1;

  // Largest single conv tensor is 1536*768*16 = 75.5 MiB fp32 (37.75 MiB bf16).
  // 128 MiB staging ensures zero overlap between fp32 head [0..75.5M) and bf16 tail [90.25M..128M).
  const size_t stage_bytes = 128u * 1024u * 1024u;
  void *d_stage = NULL;
  CUDA_CHECK(cudaMalloc(&d_stage, stage_bytes));

  // Pass 1 + 2: Decoder arena
  ArenaBuilder ab = {&st, NULL, 0, 0, d_stage, stage_bytes, 0, 1};
  bind_decoder_weights(&ab, w);
  w->dec_arena_floats = ab.cursor;
  CUDA_CHECK(cudaMalloc(&w->dec_arena, w->dec_arena_floats * sizeof(float)));
  ab.base = w->dec_arena;
  ab.cursor = 0;
  ab.capacity = w->dec_arena_floats;
  ab.count = 0;
  ab.dry_run = 0;
  bind_decoder_weights(&ab, w);
  w->dec_tensors_loaded = ab.count;

  if (load_encoder) {
    ArenaBuilder ab_e = {&st, NULL, 0, 0, d_stage, stage_bytes, 0, 1};
    bind_encoder_weights(&ab_e, w);
    w->enc_arena_floats = ab_e.cursor;
    CUDA_CHECK(cudaMalloc(&w->enc_arena, w->enc_arena_floats * sizeof(float)));
    ab_e.base = w->enc_arena;
    ab_e.cursor = 0;
    ab_e.capacity = w->enc_arena_floats;
    ab_e.count = 0;
    ab_e.dry_run = 0;
    bind_encoder_weights(&ab_e, w);
    w->enc_tensors_loaded = ab_e.count;
    w->has_encoder = 1;
  }

  CUDA_CHECK(cudaDeviceSynchronize());
  CUDA_CHECK(cudaFree(d_stage));
  dac_st_close(&st);
  return 0;
}

static void dac_free_weights(DacWeights *w) {
  if (w->dec_arena) cudaFree(w->dec_arena);
  if (w->enc_arena) cudaFree(w->enc_arena);
  memset(w, 0, sizeof(*w));
}

// ============================================================================
// Forward Subgraphs: WindowLimitedTransformer, ConvNeXtBlock, ResidualUnit
// ============================================================================

// Input/output in channels-first [1024, T].
// scratch needs at least 12 * 1024 * T floats.
static void run_window_transformer_cf(const TransformerW *tw,
                                      const float *in_cf, float *out_cf,
                                      float *scratch, int T, int rope_bf16,
                                      cudaStream_t s) {
  const int D = 1024;
  const int inter = 3072;
  const int n_head = 16;
  const int head_dim = 64;

  float *x        = scratch;                       // [T, 1024]
  float *x_norm   = x        + (size_t)T * D;      // [T, 1024]
  float *qkv      = x_norm   + (size_t)T * D;      // [T, 3072]
  float *attn_out = qkv      + (size_t)T * 3 * D;  // [T, 1024]
  float *ffn_g    = attn_out + (size_t)T * D;      // [T, 3072]
  float *ffn_u    = ffn_g    + (size_t)T * inter;  // [T, 3072]

  // [D, T] -> [T, D]
  launch_transpose_2d(in_cf, x, D, T, s);

  dim3 rope_block(256);
  dim3 rope_grid(T, (n_head * (head_dim / 2) + 255) / 256);
  dim3 attn_grid(T, n_head);
  size_t ffn_n = (size_t)T * inter;
  int ffn_blocks = (int)((ffn_n + 255) / 256);

  for (int l = 0; l < tw->n_layer; ++l) {
    const TransformerLayerW *lw = &tw->layers[l];

    // 1. Attention
    k_rmsnorm_rows<<<T, 256, 0, s>>>(x, lw->attn_norm, x_norm, T, D, 1e-5f);
    launch_gemm_nt(x_norm, lw->wqkv, NULL, NULL, NULL, qkv, T, 3 * D, D, s);
    k_rope_interleaved_qkv<<<rope_grid, rope_block, 0, s>>>(
        qkv, T, n_head, head_dim, 10000.0, rope_bf16);
    k_window_causal_attn_hd64<<<attn_grid, 32, 0, s>>>(
        qkv, attn_out, T, n_head, tw->window_size);
    // x = x + (attn_out @ wo^T) * attn_gamma
    launch_gemm_nt(attn_out, lw->wo, NULL, lw->attn_gamma, x, x, T, D, D, s);

    // 2. SwiGLU FFN
    k_rmsnorm_rows<<<T, 256, 0, s>>>(x, lw->ffn_norm, x_norm, T, D, 1e-5f);
    launch_gemm_nt(x_norm, lw->w1, NULL, NULL, NULL, ffn_g, T, inter, D, s);
    launch_gemm_nt(x_norm, lw->w3, NULL, NULL, NULL, ffn_u, T, inter, D, s);
    k_swiglu<<<ffn_blocks, 256, 0, s>>>(ffn_g, ffn_u, ffn_g, ffn_n);
    // x = x + (ffn_g @ w2^T) * ffn_gamma
    launch_gemm_nt(ffn_g, lw->w2, NULL, lw->ffn_gamma, x, x, T, D, inter, s);
  }

  // Final RMSNorm -> transpose back [T, D] -> [D, T]
  k_rmsnorm_rows<<<T, 256, 0, s>>>(x, tw->norm, x_norm, T, D, 1e-5f);
  launch_transpose_2d(x_norm, out_cf, T, D, s);
}

// ConvNeXtBlock on [1024, L]: in_cf -> out_cf. scratch needs >= 7 * 1024 * L floats.
static void run_convnext_cf(const ConvNeXtW *c, const float *in_cf, float *out_cf,
                            float *scratch, int L, cudaStream_t s) {
  const int D = 1024;
  float *dw_out = scratch;                     // [1024, L]
  float *tf_a   = dw_out + (size_t)D * L;      // [L, 1024]
  float *pw_mid = tf_a   + (size_t)D * L;      // [L, 4096]
  float *tf_b   = pw_mid + (size_t)4 * D * L;  // [L, 1024]

  dim3 dw_grid((L + 255) / 256, D);
  k_dw_causal_conv1d_k7<<<dw_grid, 256, 0, s>>>(in_cf, c->dw_w, c->dw_b, dw_out, D, L);
  launch_transpose_2d(dw_out, tf_a, D, L, s);
  k_layernorm_rows<<<L, 256, 0, s>>>(tf_a, c->norm_w, c->norm_b, tf_b, L, D, 1e-6f);
  launch_gemm_nt(tf_b, c->pw1_w, c->pw1_b, NULL, NULL, pw_mid, L, 4 * D, D, s);
  size_t mid_n = (size_t)L * 4 * D;
  k_gelu_exact_inplace<<<(int)((mid_n + 255) / 256), 256, 0, s>>>(pw_mid, mid_n);
  launch_gemm_nt(pw_mid, c->pw2_w, c->pw2_b, NULL, NULL, tf_a, L, D, 4 * D, s);
  k_convnext_epilogue<<<dw_grid, 256, 0, s>>>(in_cf, tf_a, c->gamma, out_cf, D, L);
}

// ResidualUnit: x_res [C, L] -> out [C, L] using tmp_a and tmp_b (each [C, L]).
static void run_residual_unit(const ResidualUnitW *ru, const float *x_res,
                              float *tmp_a, float *tmp_b, float *out,
                              int C, int L, int dilation, cudaStream_t s) {
  launch_snake1d(x_res, ru->alpha0, tmp_a, C, L, s);
  launch_causal_conv1d(tmp_a, ru->conv1.w, ru->conv1.b, NULL, tmp_b, C, C, L, 7, 1, dilation, 0, s);
  launch_snake1d(tmp_b, ru->alpha1, tmp_b, C, L, s);
  launch_causal_conv1d(tmp_b, ru->conv2.w, ru->conv2.b, x_res, out, C, C, L, 1, 1, 1, 0, s);
}

// ============================================================================
// Full DAC Decode: codes [10, T] -> waveform [2048 * T] float32
// ============================================================================

static int dac_decode(const DacWeights *w, const int32_t *h_codes_10xT, int T,
                      float *h_wav_out, int rope_bf16, double *out_gpu_ms,
                      size_t *out_act_bytes) {
  if (T <= 0) return -1;
  cudaStream_t s;
  CUDA_CHECK(cudaStreamCreate(&s));

  // Peak buffer size: 192 * 1024 * T = 96 * 2048 * T = 196608 * T floats
  const size_t buf_floats = (size_t)196608 * (size_t)T;
  const size_t buf_bytes = buf_floats * sizeof(float);
  if (out_act_bytes) *out_act_bytes = 3 * buf_bytes + (size_t)DAC_NUM_CODEBOOKS * T * sizeof(int32_t);

  int32_t *d_codes = NULL;
  float *buf_a = NULL, *buf_b = NULL, *buf_res = NULL;
  CUDA_CHECK(cudaMalloc(&d_codes, (size_t)DAC_NUM_CODEBOOKS * T * sizeof(int32_t)));
  CUDA_CHECK(cudaMalloc(&buf_a, buf_bytes));
  CUDA_CHECK(cudaMalloc(&buf_b, buf_bytes));
  CUDA_CHECK(cudaMalloc(&buf_res, buf_bytes));
  CUDA_CHECK(cudaMemcpyAsync(d_codes, h_codes_10xT,
                             (size_t)DAC_NUM_CODEBOOKS * T * sizeof(int32_t),
                             cudaMemcpyHostToDevice, s));

  cudaEvent_t ev0, ev1;
  CUDA_CHECK(cudaEventCreate(&ev0));
  CUDA_CHECK(cudaEventCreate(&ev1));
  CUDA_CHECK(cudaEventRecord(ev0, s));

  // 1. RVQ lookup + out_proj sum -> buf_a [1024, T]
  RvqDecodePtrs rptrs;
  for (int q = 0; q < DAC_NUM_CODEBOOKS; ++q) {
    rptrs.codebook[q] = w->cb_w[q];
    rptrs.out_w[q] = w->out_proj_w[q];
    rptrs.out_b[q] = w->out_proj_b[q];
  }
  dim3 rvq_grid((T + 255) / 256, DAC_LATENT_DIM);
  k_rvq_decode<<<rvq_grid, 256, 0, s>>>(d_codes, rptrs, buf_a, T);

  // 2. quantizer.post_module (8 layers, dim=1024, win=128) -> buf_b [1024, T]
  run_window_transformer_cf(&w->post_module, buf_a, buf_b, buf_res, T, rope_bf16, s);

  // 3. quantizer.upsample (2 stages, each 2x): T -> 2T -> 4T
  int L = T;
  float *cur = buf_b;
  float *nxt = buf_a;
  for (int stg = 0; stg < 2; ++stg) {
    launch_causal_convt1d(cur, w->upsample[stg].conv.w, w->upsample[stg].conv.b,
                          nxt, 1024, 1024, L, 2, 1, s);
    L *= 2;
    run_convnext_cf(&w->upsample[stg].cnx, nxt, cur, buf_res, L, s);
  }
  // Now cur holds [1024, 4T]

  // 4. DAC Decoder initial conv: 1024 -> 1536, k=7
  launch_causal_conv1d(cur, w->dec_in_conv.w, w->dec_in_conv.b, NULL,
                       nxt, 1024, 1536, L, 7, 1, 1, 0, s);
  { float *tmp = cur; cur = nxt; nxt = tmp; } // cur holds [1536, 4T]

  // 5. 4x DecoderBlock (rates [8, 8, 4, 2])
  const int dec_rates[4] = {8, 8, 4, 2};
  const int dils[3] = {1, 3, 9};
  for (int b = 0; b < 4; ++b) {
    int in_c = DAC_DECODER_DIM >> b;
    int out_c = DAC_DECODER_DIM >> (b + 1);
    int rate = dec_rates[b];
    const DecoderBlockW *db = &w->dec_blocks[b];

    // Snake1d in-place on cur
    launch_snake1d(cur, db->alpha, cur, in_c, L, s);
    // CausalTransConv1d: cur -> buf_res [out_c, L * rate]
    launch_causal_convt1d(cur, db->upconv.w, db->upconv.b, buf_res, in_c, out_c, L, rate, 2, s);
    L *= rate;

    // 3x ResidualUnit (buf_res is residual stream, cur & nxt are scratch)
    float *r_in = buf_res;
    float *r_out = nxt;
    float *t_a = cur;
    // Wait: we need 3 distinct buffers: r_in, t_a, t_b -> write output into t_a after snake/conv!
    // Trace:
    //   snake1d(r_in) -> t_a
    //   conv1(t_a)    -> r_out (acts as tmp_b)
    //   snake1d(r_out)-> r_out
    //   conv2(r_out) + r_in -> t_a (valid! t_a != r_out and t_a != r_in!)
    //   swap(r_in, t_a)
    for (int u = 0; u < 3; ++u) {
      run_residual_unit(&db->res[u], r_in, t_a, r_out, t_a, out_c, L, dils[u], s);
      float *sw = r_in; r_in = t_a; t_a = sw;
    }
    // Re-bind cur = r_in, nxt = r_out, buf_res = t_a
    cur = r_in;
    nxt = r_out;
    buf_res = t_a;
  }

  // 6. Final Snake1d(96) + CausalConv1d(96->1, k=7) + Tanh
  launch_snake1d(cur, w->dec_out_alpha, cur, 96, L, s);
  launch_causal_conv1d(cur, w->dec_out_conv.w, w->dec_out_conv.b, NULL,
                       nxt, 96, 1, L, 7, 1, 1, 1, s);

  CUDA_CHECK(cudaEventRecord(ev1, s));
  CUDA_CHECK(cudaMemcpyAsync(h_wav_out, nxt, (size_t)L * sizeof(float),
                             cudaMemcpyDeviceToHost, s));
  CUDA_CHECK(cudaStreamSynchronize(s));

  float gpu_ms = 0.0f;
  CUDA_CHECK(cudaEventElapsedTime(&gpu_ms, ev0, ev1));
  if (out_gpu_ms) *out_gpu_ms = (double)gpu_ms;

  CUDA_CHECK(cudaEventDestroy(ev0));
  CUDA_CHECK(cudaEventDestroy(ev1));
  CUDA_CHECK(cudaFree(d_codes));
  CUDA_CHECK(cudaFree(buf_a));
  CUDA_CHECK(cudaFree(buf_b));
  CUDA_CHECK(cudaFree(buf_res));
  CUDA_CHECK(cudaStreamDestroy(s));
  return L;
}

// ============================================================================
// Full DAC Encode: mono 44100 Hz float32 wav [n_samples] -> codes [10, T]
// ============================================================================

static int dac_encode(const DacWeights *w, const float *h_wav, int n_samples,
                      int32_t **out_codes_10xT, int rope_bf16, double *out_gpu_ms) {
  if (!w->has_encoder || n_samples <= 0) return -1;
  int T = (n_samples + DAC_FRAME_LENGTH - 1) / DAC_FRAME_LENGTH;
  int L_pad = T * DAC_FRAME_LENGTH;

  cudaStream_t s;
  CUDA_CHECK(cudaStreamCreate(&s));

  // Peak encoder buffer: 64 * 2048 * T = 131072 * T floats (also >= 12 * 1024 * 4T = 49152 * T)
  const size_t buf_floats = (size_t)131072 * (size_t)T;
  const size_t buf_bytes = buf_floats * sizeof(float);

  float *buf_a = NULL, *buf_b = NULL, *buf_res = NULL;
  int32_t *d_codes = NULL;
  CUDA_CHECK(cudaMalloc(&buf_a, buf_bytes));
  CUDA_CHECK(cudaMalloc(&buf_b, buf_bytes));
  CUDA_CHECK(cudaMalloc(&buf_res, buf_bytes));
  CUDA_CHECK(cudaMalloc(&d_codes, (size_t)DAC_NUM_CODEBOOKS * T * sizeof(int32_t)));

  CUDA_CHECK(cudaMemsetAsync(buf_a, 0, (size_t)L_pad * sizeof(float), s));
  CUDA_CHECK(cudaMemcpyAsync(buf_a, h_wav, (size_t)n_samples * sizeof(float),
                             cudaMemcpyHostToDevice, s));

  cudaEvent_t ev0, ev1;
  CUDA_CHECK(cudaEventCreate(&ev0));
  CUDA_CHECK(cudaEventCreate(&ev1));
  CUDA_CHECK(cudaEventRecord(ev0, s));

  // 1. encoder.block.0: CausalConv1d(1 -> 64, k=7) -> buf_res [64, L_pad]
  launch_causal_conv1d(buf_a, w->enc_in_conv.w, w->enc_in_conv.b, NULL,
                       buf_res, 1, 64, L_pad, 7, 1, 1, 0, s);

  // 2. EncoderBlock 1..4 (rates [2, 4, 8, 8])
  const int enc_rates[4] = {2, 4, 8, 8};
  const int dils[3] = {1, 3, 9};
  int L = L_pad;
  int cur_c = DAC_ENCODER_DIM;
  float *r_in = buf_res;
  float *t_a = buf_a;
  float *t_b = buf_b;
  for (int b = 0; b < 4; ++b) {
    int in_c = cur_c;
    int out_c = cur_c * 2;
    int rate = enc_rates[b];
    const EncoderBlockW *eb = &w->enc_blocks[b];

    for (int u = 0; u < 3; ++u) {
      run_residual_unit(&eb->res[u], r_in, t_a, t_b, t_a, in_c, L, dils[u], s);
      float *sw = r_in; r_in = t_a; t_a = sw;
    }
    launch_snake1d(r_in, eb->alpha, r_in, in_c, L, s);
    launch_causal_conv1d(r_in, eb->downconv.w, eb->downconv.b, NULL,
                         t_a, in_c, out_c, L, 2 * rate, rate, 1, 0, s);
    L /= rate;
    cur_c = out_c;
    { float *sw = r_in; r_in = t_a; t_a = sw; }

    if (b == 3) {
      // encoder.block.4.block.5: 4-layer WindowLimitedTransformer (win=512)
      run_window_transformer_cf(&w->enc_trans, r_in, t_a, t_b, L, rope_bf16, s);
      float *sw = r_in; r_in = t_a; t_a = sw;
    }
  }

  // 3. encoder.block.5 (Snake1d 1024) + encoder.block.6 (Conv1d 1024->1024, k=3)
  launch_snake1d(r_in, w->enc_out_alpha, r_in, 1024, L, s);
  launch_causal_conv1d(r_in, w->enc_out_conv.w, w->enc_out_conv.b, NULL,
                       t_a, 1024, 1024, L, 3, 1, 1, 0, s);
  { float *sw = r_in; r_in = t_a; t_a = sw; }

  // 4. quantizer.downsample (2 stages, stride=2): 4T -> 2T -> T
  for (int stg = 0; stg < 2; ++stg) {
    launch_causal_conv1d(r_in, w->downsample[stg].conv.w, w->downsample[stg].conv.b, NULL,
                         t_a, 1024, 1024, L, 2, 2, 1, 0, s);
    L /= 2;
    run_convnext_cf(&w->downsample[stg].cnx, t_a, r_in, t_b, L, s);
  }

  // 5. quantizer.pre_module (8 layers, win=128) -> r_in [1024, T]
  run_window_transformer_cf(&w->pre_module, r_in, t_a, t_b, T, rope_bf16, s);
  { float *sw = r_in; r_in = t_a; t_a = sw; }

  // 6. Semantic quantizer (q=0, V=4096) + 9 Residual quantizers (q=1..9, V=1024)
  // r_in holds residual [1024, T], t_a holds z_e/z_p [8, T], t_b holds z_q_i [1024, T]
  float *d_ze = t_a;
  float *d_zp = t_a + (size_t)8 * T;
  for (int q = 0; q < DAC_NUM_CODEBOOKS; ++q) {
    int V = (q == 0) ? DAC_SEMANTIC_CB_SIZE : DAC_RESIDUAL_CB_SIZE;
    launch_causal_conv1d(r_in, w->in_proj_w[q], w->in_proj_b[q], NULL,
                         d_ze, 1024, 8, T, 1, 1, 1, 0, s);
    k_vq_nearest<<<T, 256, 0, s>>>(d_ze, w->cb_w[q], d_codes + (size_t)q * T, d_zp, T, V);
    launch_causal_conv1d(d_zp, w->out_proj_w[q], w->out_proj_b[q], NULL,
                         t_b, 8, 1024, T, 1, 1, 1, 0, s);
    size_t zn = (size_t)1024 * T;
    k_sub_inplace<<<(int)((zn + 255) / 256), 256, 0, s>>>(r_in, t_b, zn);
  }

  CUDA_CHECK(cudaEventRecord(ev1, s));
  int32_t *h_codes = (int32_t *)malloc((size_t)DAC_NUM_CODEBOOKS * T * sizeof(int32_t));
  CUDA_CHECK(cudaMemcpyAsync(h_codes, d_codes, (size_t)DAC_NUM_CODEBOOKS * T * sizeof(int32_t),
                             cudaMemcpyDeviceToHost, s));
  CUDA_CHECK(cudaStreamSynchronize(s));

  float gpu_ms = 0.0f;
  CUDA_CHECK(cudaEventElapsedTime(&gpu_ms, ev0, ev1));
  if (out_gpu_ms) *out_gpu_ms = (double)gpu_ms;

  CUDA_CHECK(cudaEventDestroy(ev0));
  CUDA_CHECK(cudaEventDestroy(ev1));
  CUDA_CHECK(cudaFree(buf_a));
  CUDA_CHECK(cudaFree(buf_b));
  CUDA_CHECK(cudaFree(buf_res));
  CUDA_CHECK(cudaFree(d_codes));
  CUDA_CHECK(cudaStreamDestroy(s));

  *out_codes_10xT = h_codes;
  return T;
}

// ============================================================================
// I/O Utilities: Codes (.bin FS2C / raw / .npy) and WAV (16-bit PCM & 32-bit F32)
// ============================================================================

static int load_codes_file(const char *path, int32_t **out_codes, int *out_T) {
  FILE *f = fopen(path, "rb");
  if (!f) {
    fprintf(stderr, "[fish_s2_dac] Cannot open codes file %s: %s\n", path, strerror(errno));
    return -1;
  }
  fseek(f, 0, SEEK_END);
  long fsize = ftell(f);
  fseek(f, 0, SEEK_SET);
  if (fsize < 16) {
    fprintf(stderr, "[fish_s2_dac] Codes file too small: %s (%ld B)\n", path, fsize);
    fclose(f);
    return -1;
  }

  uint8_t magic[16];
  if (fread(magic, 1, 16, f) != 16) { fclose(f); return -1; }

  // Format 1: FS2C headered binary (magic, n_cb, n_frames, reserved)
  uint32_t m32 = 0;
  memcpy(&m32, magic, 4);
  if (m32 == FS2_CODES_MAGIC) {
    uint32_t n_cb = 0, n_frames = 0;
    memcpy(&n_cb, magic + 4, 4);
    memcpy(&n_frames, magic + 8, 4);
    if (n_cb != DAC_NUM_CODEBOOKS || n_frames == 0) {
      fprintf(stderr, "[fish_s2_dac] Invalid FS2C dims: [%u, %u]\n", n_cb, n_frames);
      fclose(f);
      return -1;
    }
    int32_t *buf = (int32_t *)malloc((size_t)n_cb * n_frames * sizeof(int32_t));
    if (fread(buf, sizeof(int32_t), (size_t)n_cb * n_frames, f) != (size_t)n_cb * n_frames) {
      free(buf);
      fclose(f);
      return -1;
    }
    fclose(f);
    *out_codes = buf;
    *out_T = (int)n_frames;
    return 0;
  }

  // Format 2: NumPy .npy ("\x93NUMPY")
  if (magic[0] == 0x93 && memcmp(magic + 1, "NUMPY", 5) == 0) {
    uint8_t ver_maj = magic[6];
    uint32_t hlen = 0;
    long data_off = 0;
    if (ver_maj == 1) {
      uint16_t h16 = 0;
      memcpy(&h16, magic + 8, 2);
      hlen = h16;
      data_off = 10 + hlen;
    } else {
      memcpy(&hlen, magic + 8, 4);
      data_off = 12 + hlen;
    }
    char *hdr = (char *)calloc(hlen + 1, 1);
    fseek(f, (ver_maj == 1) ? 10 : 12, SEEK_SET);
    if (fread(hdr, 1, hlen, f) != hlen) { free(hdr); fclose(f); return -1; }

    int elem_bytes = 4;
    if (strstr(hdr, "'<i8'") || strstr(hdr, "'<u8'")) elem_bytes = 8;
    else if (strstr(hdr, "'<i4'") || strstr(hdr, "'<u4'")) elem_bytes = 4;
    else {
      fprintf(stderr, "[fish_s2_dac] Unsupported .npy dtype in %s: %s\n", path, hdr);
      free(hdr); fclose(f); return -1;
    }
    const char *sp = strstr(hdr, "'shape'");
    int dims[4] = {0, 0, 0, 0}, nd = 0;
    if (sp) {
      const char *lp = strchr(sp, '(');
      if (lp) {
        lp++;
        while (*lp && *lp != ')' && nd < 4) {
          while (*lp == ' ' || *lp == ',') lp++;
          if (*lp == ')') break;
          dims[nd++] = atoi(lp);
          while (*lp && isdigit((unsigned char)*lp)) lp++;
        }
      }
    }
    free(hdr);

    int T = 0;
    if (nd == 2 && dims[0] == DAC_NUM_CODEBOOKS) T = dims[1];
    else if (nd == 3 && dims[0] == 1 && dims[1] == DAC_NUM_CODEBOOKS) T = dims[2];
    else {
      fprintf(stderr, "[fish_s2_dac] Unexpected .npy shape (expected [10, T] or [1, 10, T])\n");
      fclose(f);
      return -1;
    }
    size_t count = (size_t)DAC_NUM_CODEBOOKS * T;
    int32_t *buf = (int32_t *)malloc(count * sizeof(int32_t));
    fseek(f, data_off, SEEK_SET);
    if (elem_bytes == 4) {
      if (fread(buf, 4, count, f) != count) { free(buf); fclose(f); return -1; }
    } else {
      int64_t *tmp = (int64_t *)malloc(count * sizeof(int64_t));
      if (fread(tmp, 8, count, f) != count) { free(tmp); free(buf); fclose(f); return -1; }
      for (size_t i = 0; i < count; ++i) buf[i] = (int32_t)tmp[i];
      free(tmp);
    }
    fclose(f);
    *out_codes = buf;
    *out_T = T;
    return 0;
  }

  // Format 3: Raw [10, T] int32/uint32 binary
  if (fsize % (DAC_NUM_CODEBOOKS * 4) != 0) {
    fprintf(stderr, "[fish_s2_dac] Unrecognized codes file %s (size %ld not multiple of 40)\n",
            path, fsize);
    fclose(f);
    return -1;
  }
  int T = (int)(fsize / (DAC_NUM_CODEBOOKS * 4));
  int32_t *buf = (int32_t *)malloc((size_t)fsize);
  fseek(f, 0, SEEK_SET);
  if (fread(buf, 4, (size_t)DAC_NUM_CODEBOOKS * T, f) != (size_t)DAC_NUM_CODEBOOKS * T) {
    free(buf); fclose(f); return -1;
  }
  fclose(f);
  *out_codes = buf;
  *out_T = T;
  return 0;
}

static int save_codes_raw(const char *path, const int32_t *codes, int T) {
  FILE *f = fopen(path, "wb");
  if (!f) {
    fprintf(stderr, "[fish_s2_dac] Cannot open output codes %s: %s\n", path, strerror(errno));
    return -1;
  }
  size_t count = (size_t)DAC_NUM_CODEBOOKS * T;
  if (fwrite(codes, sizeof(int32_t), count, f) != count) {
    fclose(f);
    return -1;
  }
  fclose(f);
  return 0;
}

static int save_codes_fs2c(const char *path, const int32_t *codes, int T) {
  FILE *f = fopen(path, "wb");
  if (!f) {
    fprintf(stderr, "[fish_s2_dac] Cannot open output codes %s: %s\n", path, strerror(errno));
    return -1;
  }
  uint32_t hdr[4] = {FS2_CODES_MAGIC, (uint32_t)DAC_NUM_CODEBOOKS, (uint32_t)T, 0u};
  size_t count = (size_t)DAC_NUM_CODEBOOKS * T;
  int ok = (fwrite(hdr, sizeof(uint32_t), 4, f) == 4) &&
           (fwrite(codes, sizeof(int32_t), count, f) == count);
  fclose(f);
  return ok ? 0 : -1;
}

static int write_wav_pcm16(const char *path, const float *samples, int n_samples, int sr) {
  FILE *f = fopen(path, "wb");
  if (!f) {
    fprintf(stderr, "[fish_s2_dac] Cannot open output WAV %s: %s\n", path, strerror(errno));
    return -1;
  }
  uint32_t data_bytes = (uint32_t)n_samples * 2u;
  uint32_t riff_size = 36u + data_bytes;
  uint16_t audio_fmt = 1, n_ch = 1, bits = 16;
  uint32_t sample_rate = (uint32_t)sr;
  uint32_t byte_rate = sample_rate * n_ch * (bits / 8);
  uint16_t block_align = n_ch * (bits / 8);
  uint32_t fmt_size = 16;

  int ok = 1;
  ok &= (fwrite("RIFF", 1, 4, f) == 4);
  ok &= (fwrite(&riff_size, 4, 1, f) == 1);
  ok &= (fwrite("WAVE", 1, 4, f) == 4);
  ok &= (fwrite("fmt ", 1, 4, f) == 4);
  ok &= (fwrite(&fmt_size, 4, 1, f) == 1);
  ok &= (fwrite(&audio_fmt, 2, 1, f) == 1);
  ok &= (fwrite(&n_ch, 2, 1, f) == 1);
  ok &= (fwrite(&sample_rate, 4, 1, f) == 1);
  ok &= (fwrite(&byte_rate, 4, 1, f) == 1);
  ok &= (fwrite(&block_align, 2, 1, f) == 1);
  ok &= (fwrite(&bits, 2, 1, f) == 1);
  ok &= (fwrite("data", 1, 4, f) == 4);
  ok &= (fwrite(&data_bytes, 4, 1, f) == 1);

  const int chunk = 16384;
  int16_t pcm[chunk];
  int off = 0;
  while (off < n_samples && ok) {
    int n = (n_samples - off < chunk) ? (n_samples - off) : chunk;
    for (int i = 0; i < n; ++i) {
      float v = samples[off + i];
      if (v > 1.0f) v = 1.0f;
      if (v < -1.0f) v = -1.0f;
      long iv = lrintf(v * 32767.0f);
      if (iv > 32767) iv = 32767;
      if (iv < -32768) iv = -32768;
      pcm[i] = (int16_t)iv;
    }
    ok &= (fwrite(pcm, sizeof(int16_t), (size_t)n, f) == (size_t)n);
    off += n;
  }
  fclose(f);
  return ok ? 0 : -1;
}

static int read_wav_mono_f32(const char *path, float **out_samples, int *out_n, int *out_sr) {
  FILE *f = fopen(path, "rb");
  if (!f) {
    fprintf(stderr, "[fish_s2_dac] Cannot open WAV %s: %s\n", path, strerror(errno));
    return -1;
  }
  char riff[12];
  if (fread(riff, 1, 12, f) != 12 || memcmp(riff, "RIFF", 4) != 0 || memcmp(riff + 8, "WAVE", 4) != 0) {
    fprintf(stderr, "[fish_s2_dac] Not a RIFF WAVE file: %s\n", path);
    fclose(f);
    return -1;
  }

  uint16_t fmt_tag = 0, n_ch = 0, bits = 0;
  uint32_t sr = 0, data_size = 0;
  long data_pos = -1;

  while (!feof(f)) {
    char cid[4];
    uint32_t csize = 0;
    if (fread(cid, 1, 4, f) != 4 || fread(&csize, 4, 1, f) != 1) break;
    if (memcmp(cid, "fmt ", 4) == 0 && csize >= 16) {
      uint8_t fmt_buf[16];
      if (fread(fmt_buf, 1, 16, f) != 16) break;
      memcpy(&fmt_tag, fmt_buf + 0, 2);
      memcpy(&n_ch, fmt_buf + 2, 2);
      memcpy(&sr, fmt_buf + 4, 4);
      memcpy(&bits, fmt_buf + 14, 2);
      if (csize > 16) fseek(f, (long)(csize - 16), SEEK_CUR);
    } else if (memcmp(cid, "data", 4) == 0) {
      data_pos = ftell(f);
      data_size = csize;
      break;
    } else {
      fseek(f, (long)(csize + (csize & 1u)), SEEK_CUR);
    }
  }

  if (data_pos < 0 || n_ch == 0 || (fmt_tag != 1 && fmt_tag != 3)) {
    fprintf(stderr, "[fish_s2_dac] Unsupported WAV format in %s (tag=%u ch=%u bits=%u)\n",
            path, fmt_tag, n_ch, bits);
    fclose(f);
    return -1;
  }

  int bytes_per_sample = bits / 8;
  int n_frames = (int)(data_size / (uint32_t)(n_ch * bytes_per_sample));
  float *wav = (float *)malloc((size_t)n_frames * sizeof(float));
  fseek(f, data_pos, SEEK_SET);

  if (fmt_tag == 1 && bits == 16) {
    int16_t *raw = (int16_t *)malloc(data_size);
    if (fread(raw, 1, data_size, f) != data_size) { free(raw); free(wav); fclose(f); return -1; }
    for (int i = 0; i < n_frames; ++i) {
      float acc = 0.0f;
      for (int c = 0; c < n_ch; ++c) acc += (float)raw[(size_t)i * n_ch + c] / 32768.0f;
      wav[i] = acc / (float)n_ch;
    }
    free(raw);
  } else if (fmt_tag == 3 && bits == 32) {
    float *raw = (float *)malloc(data_size);
    if (fread(raw, 1, data_size, f) != data_size) { free(raw); free(wav); fclose(f); return -1; }
    for (int i = 0; i < n_frames; ++i) {
      float acc = 0.0f;
      for (int c = 0; c < n_ch; ++c) acc += raw[(size_t)i * n_ch + c];
      wav[i] = acc / (float)n_ch;
    }
    free(raw);
  } else {
    fprintf(stderr, "[fish_s2_dac] Only 16-bit PCM or 32-bit float WAV supported (got tag=%u bits=%u)\n",
            fmt_tag, bits);
    free(wav);
    fclose(f);
    return -1;
  }
  fclose(f);

  // Linear resample to 44100 Hz if needed
  if ((int)sr != DAC_SAMPLE_RATE && sr > 0) {
    int new_n = (int)((int64_t)n_frames * DAC_SAMPLE_RATE / (int64_t)sr);
    float *res = (float *)malloc((size_t)new_n * sizeof(float));
    double ratio = (double)sr / (double)DAC_SAMPLE_RATE;
    for (int i = 0; i < new_n; ++i) {
      double pos = (double)i * ratio;
      int i0 = (int)pos;
      int i1 = (i0 + 1 < n_frames) ? (i0 + 1) : (n_frames - 1);
      float frac = (float)(pos - (double)i0);
      res[i] = wav[i0] * (1.0f - frac) + wav[i1] * frac;
    }
    free(wav);
    wav = res;
    n_frames = new_n;
    fprintf(stderr, "[fish_s2_dac] Resampled input WAV %u Hz -> %d Hz (%d samples)\n",
            sr, DAC_SAMPLE_RATE, n_frames);
  }

  *out_samples = wav;
  *out_n = n_frames;
  *out_sr = DAC_SAMPLE_RATE;
  return 0;
}

static void print_waveform_stats(const char *tag, const float *wav, int n) {
  float mn = 1e30f, mx = -1e30f;
  double sum = 0.0, sum_sq = 0.0;
  int n_nan = 0, n_inf = 0, zc = 0;
  for (int i = 0; i < n; ++i) {
    float v = wav[i];
    if (isnan(v)) { n_nan++; continue; }
    if (isinf(v)) { n_inf++; continue; }
    if (v < mn) mn = v;
    if (v > mx) mx = v;
    sum += (double)v;
    sum_sq += (double)v * (double)v;
    if (i > 0 && ((wav[i - 1] < 0.0f && v >= 0.0f) || (wav[i - 1] >= 0.0f && v < 0.0f))) zc++;
  }
  double mean = sum / (double)(n > 0 ? n : 1);
  double rms = sqrt(sum_sq / (double)(n > 0 ? n : 1));
  printf("[%s] samples=%d (%.3fs @ %d Hz) min=%.6f max=%.6f mean=%.6f rms=%.6f zc=%d nan=%d inf=%d\n",
         tag, n, (double)n / DAC_SAMPLE_RATE, DAC_SAMPLE_RATE, mn, mx, mean, rms, zc, n_nan, n_inf);
}

static void print_usage(const char *prog) {
  fprintf(stderr,
          "Usage:\n"
          "  Decode: %s --codec <codec_folded.safetensors> --codes <codes.bin|codes.npy> --out <out.wav> [--out-f32 <out.f32>] [--exact|--rope-fp32]\n"
          "  Encode: %s --codec <codec_folded.safetensors> --encode <in.wav> --out-codes <codes.bin> [--exact|--rope-fp32]\n"
          "  Self-test: %s --codec <codec_folded.safetensors> --self-test [--self-test-frames N] [--out <test.wav>] [--self-test-roundtrip]\n",
          prog, prog, prog);
}

int main(int argc, char **argv) {
  const char *codec_path = "/var/tmp/fish-s2-cuda-build/codec_folded.safetensors";
  const char *codes_path = NULL;
  const char *out_wav_path = NULL;
  const char *out_f32_path = NULL;
  const char *encode_wav_path = NULL;
  const char *out_codes_path = NULL;
  int self_test = 0;
  int self_test_frames = 16;
  int self_test_roundtrip = 0;
  int rope_bf16 = 1; // Default: matches PyTorch modded_dac.py precompute_freqs_cis(dtype=bf16)
  int use_fs2c_out = 0;

  for (int i = 1; i < argc; ++i) {
    if (strcmp(argv[i], "--codec") == 0 && i + 1 < argc) codec_path = argv[++i];
    else if (strcmp(argv[i], "--codes") == 0 && i + 1 < argc) codes_path = argv[++i];
    else if (strcmp(argv[i], "--out") == 0 && i + 1 < argc) out_wav_path = argv[++i];
    else if (strcmp(argv[i], "--out-f32") == 0 && i + 1 < argc) out_f32_path = argv[++i];
    else if (strcmp(argv[i], "--encode") == 0 && i + 1 < argc) encode_wav_path = argv[++i];
    else if (strcmp(argv[i], "--out-codes") == 0 && i + 1 < argc) out_codes_path = argv[++i];
    else if (strcmp(argv[i], "--fs2c-out") == 0) use_fs2c_out = 1;
    else if (strcmp(argv[i], "--self-test") == 0) self_test = 1;
    else if (strcmp(argv[i], "--self-test-frames") == 0 && i + 1 < argc) self_test_frames = atoi(argv[++i]);
    else if (strcmp(argv[i], "--self-test-roundtrip") == 0) { self_test = 1; self_test_roundtrip = 1; }
    else if (strcmp(argv[i], "--exact") == 0) rope_bf16 = 1;
    else if (strcmp(argv[i], "--rope-fp32") == 0) rope_bf16 = 0;
    else if (strcmp(argv[i], "-h") == 0 || strcmp(argv[i], "--help") == 0) {
      print_usage(argv[0]);
      return 0;
    } else {
      fprintf(stderr, "[fish_s2_dac] Unknown argument: %s\n", argv[i]);
      print_usage(argv[0]);
      return 1;
    }
  }

  if (!self_test && !codes_path && !encode_wav_path) {
    print_usage(argv[0]);
    return 1;
  }

  int need_encoder = (encode_wav_path != NULL) || self_test_roundtrip;
  double t0 = now_ms();
  DacWeights w;
  if (dac_load_weights(&w, codec_path, need_encoder) != 0) return 1;
  double load_ms = now_ms() - t0;

  printf("[fish_s2_dac] Loaded %d decoder tensors (%.2f MiB VRAM)",
         w.dec_tensors_loaded, (double)(w.dec_arena_floats * sizeof(float)) / (1024.0 * 1024.0));
  if (w.has_encoder) {
    printf(" + %d encoder tensors (%.2f MiB VRAM)",
           w.enc_tensors_loaded, (double)(w.enc_arena_floats * sizeof(float)) / (1024.0 * 1024.0));
  }
  printf(" in %.1f ms (rope=%s)\n", load_ms, rope_bf16 ? "bf16-exact" : "fp32");

  // Mode 1: Encode reference audio WAV -> FS2C codes.bin
  if (encode_wav_path) {
    float *wav = NULL;
    int n_samples = 0, sr = 0;
    if (read_wav_mono_f32(encode_wav_path, &wav, &n_samples, &sr) != 0) {
      dac_free_weights(&w);
      return 1;
    }
    (void)sr;
    int32_t *codes = NULL;
    double enc_ms = 0.0;
    int T = dac_encode(&w, wav, n_samples, &codes, rope_bf16, &enc_ms);
    free(wav);
    if (T <= 0) {
      fprintf(stderr, "[fish_s2_dac] Encode failed\n");
      dac_free_weights(&w);
      return 1;
    }
    double audio_s = (double)n_samples / DAC_SAMPLE_RATE;
    printf("[fish_s2_dac] Encoded %d samples (%.3fs) -> [10, %d] codes in %.2f ms (%.1fx RT)\n",
           n_samples, audio_s, T, enc_ms, audio_s / (enc_ms * 1e-3));
    if (out_codes_path) {
      int rc = use_fs2c_out ? save_codes_fs2c(out_codes_path, codes, T)
                            : save_codes_raw(out_codes_path, codes, T);
      if (rc != 0) {
        free(codes); dac_free_weights(&w); return 1;
      }
      printf("[fish_s2_dac] Wrote %s uint32 [10, %d] codes to %s\n",
             use_fs2c_out ? "FS2C" : "raw", T, out_codes_path);
    }
    free(codes);
  }

  // Mode 2: Decode codes -> WAV
  if (codes_path) {
    int32_t *codes = NULL;
    int T = 0;
    if (load_codes_file(codes_path, &codes, &T) != 0) {
      dac_free_weights(&w);
      return 1;
    }
    int n_samples = T * DAC_FRAME_LENGTH;
    float *wav = (float *)malloc((size_t)n_samples * sizeof(float));
    double dec_ms = 0.0;
    size_t act_bytes = 0;
    int got = dac_decode(&w, codes, T, wav, rope_bf16, &dec_ms, &act_bytes);
    free(codes);
    if (got != n_samples) {
      fprintf(stderr, "[fish_s2_dac] Decode failed\n");
      free(wav); dac_free_weights(&w); return 1;
    }
    double audio_s = (double)n_samples / DAC_SAMPLE_RATE;
    printf("[fish_s2_dac] Decoded [10, %d] -> %d samples (%.3fs) in %.2f ms (%.1fx RT, act=%.2f MiB)\n",
           T, n_samples, audio_s, dec_ms, audio_s / (dec_ms * 1e-3),
           (double)act_bytes / (1024.0 * 1024.0));
    print_waveform_stats("fish_s2_dac", wav, n_samples);
    if (out_wav_path) {
      if (write_wav_pcm16(out_wav_path, wav, n_samples, DAC_SAMPLE_RATE) != 0) {
        free(wav); dac_free_weights(&w); return 1;
      }
      printf("[fish_s2_dac] Wrote WAV to %s\n", out_wav_path);
    }
    if (out_f32_path) {
      FILE *ff = fopen(out_f32_path, "wb");
      if (ff) {
        size_t wr = fwrite(wav, sizeof(float), (size_t)n_samples, ff);
        fclose(ff);
        if (wr == (size_t)n_samples) {
          printf("[fish_s2_dac] Wrote raw fp32 waveform to %s\n", out_f32_path);
        }
      }
    }
    free(wav);
  }

  // Mode 3: Self-Test
  if (self_test) {
    int T = (self_test_frames > 0) ? self_test_frames : 16;
    int32_t *codes = (int32_t *)malloc((size_t)DAC_NUM_CODEBOOKS * T * sizeof(int32_t));
    for (int t = 0; t < T; ++t) {
      codes[t] = (t * 137 + 42) % DAC_SEMANTIC_CB_SIZE;
      for (int q = 1; q < DAC_NUM_CODEBOOKS; ++q) {
        codes[(size_t)q * T + t] = (t * 73 + q * 97 + 13) % DAC_RESIDUAL_CB_SIZE;
      }
    }
    int n_samples = T * DAC_FRAME_LENGTH;
    float *wav = (float *)malloc((size_t)n_samples * sizeof(float));

    // Warmup + timed pass
    double warm_ms = 0.0, timed_ms = 0.0;
    size_t act_bytes = 0;
    dac_decode(&w, codes, T, wav, rope_bf16, &warm_ms, &act_bytes);
    dac_decode(&w, codes, T, wav, rope_bf16, &timed_ms, &act_bytes);

    double audio_s = (double)n_samples / DAC_SAMPLE_RATE;
    printf("[self-test] T=%d frames -> %d samples (%.3fs) | warmup=%.2f ms, timed=%.2f ms (%.1fx RT)\n",
           T, n_samples, audio_s, warm_ms, timed_ms, audio_s / (timed_ms * 1e-3));
    print_waveform_stats("self-test", wav, n_samples);

    if (out_wav_path) {
      write_wav_pcm16(out_wav_path, wav, n_samples, DAC_SAMPLE_RATE);
      printf("[self-test] Wrote WAV to %s\n", out_wav_path);
    }
    if (out_f32_path) {
      FILE *ff = fopen(out_f32_path, "wb");
      if (ff) {
        size_t wr = fwrite(wav, sizeof(float), (size_t)n_samples, ff);
        (void)wr;
        fclose(ff);
      }
    }

    if (self_test_roundtrip) {
      int32_t *rt_codes = NULL;
      double enc_ms = 0.0;
      int T_rt = dac_encode(&w, wav, n_samples, &rt_codes, rope_bf16, &enc_ms);
      printf("[self-test-rt] Re-encoded %d samples -> [10, %d] in %.2f ms (%.1fx RT)\n",
             n_samples, T_rt, enc_ms, audio_s / (enc_ms * 1e-3));
      free(rt_codes);
    }

    free(wav);
    free(codes);
  }

  double vmhwm = 0.0, vmrss = 0.0;
  read_proc_mem_mib(&vmhwm, &vmrss);
  size_t free_vram = 0, total_vram = 0;
  cudaMemGetInfo(&free_vram, &total_vram);
  printf("[fish_s2_dac] Host RAM: VmHWM=%.2f MiB, VmRSS=%.2f MiB | GPU VRAM free=%.1f / %.1f MiB\n",
         vmhwm, vmrss, (double)free_vram / (1024.0 * 1024.0), (double)total_vram / (1024.0 * 1024.0));

  dac_free_weights(&w);
  return 0;
}
