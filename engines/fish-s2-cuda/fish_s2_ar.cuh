// fish_s2_ar.cuh — Standalone Pure-CUDA Dual-AR Backbone for Fish Audio S2 Pro
// Zero PyTorch, zero cuBLAS, zero Eureka Desktop dependencies. Target: sm_86+ (RTX 3090).

#pragma once

#include <cuda_runtime.h>
#include <stddef.h>
#include <stdint.h>

#define FS2_MAX_SLOW_LAYERS 48
#define FS2_MAX_FAST_LAYERS 16
#define FS2_PROMPT_MAGIC    0x50325346u // "FS2P"

typedef struct {
  // Slow Transformer (Qwen3-4B exact)
  int32_t vocab_size;                // 155776
  int32_t dim;                       // 2560
  int32_t n_layer;                   // 36
  int32_t n_head;                    // 32
  int32_t n_kv_head;                 // 8
  int32_t head_dim;                  // 128
  int32_t intermediate_size;         // 9728
  float   norm_eps;                  // 1e-6f
  double  rope_base;                 // 1000000.0
  int32_t max_seq_len;               // default 4096

  // Codebook / semantic config
  int32_t num_codebooks;             // 10
  int32_t codebook_size;             // 4096
  int32_t semantic_begin_id;         // 151678
  int32_t semantic_end_id;           // 155773
  int32_t im_end_id;                 // auto-resolved from tokenizer.json (default 151645)
  int32_t tie_word_embeddings;       // 1
  int32_t scale_codebook_embeddings; // 1
  int32_t norm_fastlayer_input;      // 1

  // Fast Audio Decoder (4 layers)
  int32_t n_fast_layer;              // 4
  int32_t fast_dim;                  // 2560
  int32_t fast_n_head;               // 32
  int32_t fast_n_kv_head;            // 8
  int32_t fast_head_dim;             // 128
  int32_t fast_intermediate_size;    // 9728
  int32_t fast_max_seq_len;          // 16 (covers 10 codebooks / max_seq_len=11)

  // Execution flags
  int32_t exact_mode;                // 1 = PyTorch-BF16 exact rounding oracle
  int32_t full_lm_head;              // 1 = full 155776 vocab GEMV every decode step
} fs2_config_t;

typedef struct {
  float    *attn_norm;   // [dim] F32
  uint16_t *wqkv;        // [(Hq + 2*Hkv)*D, dim] BF16
  float    *q_norm;      // [D] F32 (NULL for fast layers)
  float    *k_norm;      // [D] F32 (NULL for fast layers)
  uint16_t *wo;          // [dim, Hq*D] BF16
  float    *ffn_norm;    // [dim] F32
  uint16_t *w1;          // [intermediate, dim] BF16 (gate)
  uint16_t *w3;          // [intermediate, dim] BF16 (up)
  uint16_t *w2;          // [dim, intermediate] BF16 (down)
} fs2_layer_w_t;

typedef struct {
  // Single contiguous GPU arenas (zero allocator fragmentation)
  uint8_t *bf16_arena;
  size_t   bf16_arena_bytes;
  float   *f32_arena;
  size_t   f32_arena_bytes;

  // Slow transformer weights
  uint16_t      *embeddings;          // [vocab_size, dim] BF16 (also tied LM head)
  uint16_t      *codebook_embeddings; // [num_codebooks * codebook_size, dim] BF16
  fs2_layer_w_t  slow_layers[FS2_MAX_SLOW_LAYERS];
  float         *norm;                // [dim] F32

  // Fast audio decoder weights
  uint16_t      *fast_embeddings;     // [codebook_size, fast_dim] BF16
  fs2_layer_w_t  fast_layers[FS2_MAX_FAST_LAYERS];
  float         *fast_norm;           // [fast_dim] F32
  uint16_t      *fast_output;         // [codebook_size, fast_dim] BF16

  // Load telemetry
  uint32_t matched_tensors;
  uint32_t total_index_tensors;
  int32_t  n_shards;
  double   load_ms;
} fs2_weights_t;

typedef struct {
  // Precomputed RoPE tables [max_seq_len, head_dim / 2] F32 (BF16-quantized to match llama.py)
  float *rope_cos;
  float *rope_sin;

  // Slow KV cache: [n_layer, n_kv_head, max_seq_len, head_dim] BF16
  uint16_t *slow_k_cache;
  uint16_t *slow_v_cache;
  size_t    slow_kv_layer_elems; // n_kv_head * max_seq_len * head_dim

  // Fast KV cache: [n_fast_layer, fast_n_kv_head, fast_max_seq_len, fast_head_dim] BF16
  uint16_t *fast_k_cache;
  uint16_t *fast_v_cache;
  size_t    fast_kv_layer_elems;

  // Dynamic activation scratch (grown to max_batch_tokens for prefill)
  int32_t   scratch_cap_tokens;
  int32_t  *d_inp_tokens;      // [11 * cap_tokens]
  float    *d_x;               // [cap_tokens, dim] F32 residual stream
  uint16_t *d_x_norm;          // [cap_tokens, dim] BF16
  float    *d_qkv;             // [cap_tokens, (Hq + 2*Hkv)*D] F32
  float    *d_q_rot;           // [cap_tokens, Hq*D] F32
  uint16_t *d_attn_out;        // [cap_tokens, Hq*D] BF16
  float    *d_proj_out;        // [cap_tokens, dim] F32 (prefill wo/w2)
  float    *d_gate;            // [cap_tokens, intermediate] F32 (prefill w1)
  float    *d_up;              // [cap_tokens, intermediate] F32 (prefill w3)
  uint16_t *d_ffn_mid;         // [cap_tokens, intermediate] BF16

  // Single-step slow/fast output buffers
  float    *d_slow_hidden;     // [dim] F32 (post-norm slow_out -> fast step 0 input)
  uint16_t *d_slow_hidden_bf;  // [dim] BF16
  float    *d_fast_x;          // [fast_dim] F32
  float    *d_logits_full;     // [vocab_size] F32 (for full LM head / --dump-first-logits)
  float    *d_logits_sem;      // [codebook_size + 1] F32 (constrained 4097 slow logits)
  float    *d_logits_fast;     // [codebook_size] F32 (4096 fast logits)

  // Pinned small host buffer for low-latency logits D2H (4097 floats = 16 KiB)
  float    *h_logits_sem;
  float    *h_logits_fast;

  size_t    total_state_bytes;
} fs2_state_t;

typedef struct {
  int32_t  max_steps;
  float    temperature;
  float    top_p;
  int32_t  top_k;
  float    rep_penalty;
  uint64_t seed;
  int32_t  greedy;
  const char *dump_first_logits_path;
  const char *dump_first_fast_logits_path;
} fs2_gen_params_t;

typedef struct {
  int32_t  prompt_len;
  int32_t  gen_steps;
  int32_t  stopped_eos;
  double   prefill_ms;
  double   decode_ms;
  double   slow_decode_ms;
  double   fast_decode_ms;
} fs2_gen_stats_t;

// Initialize default Fish Audio S2 Pro configuration
void fs2_config_default(fs2_config_t *cfg);

// Load all 358 safetensors weights directly from mmap -> VRAM with MADV_DONTNEED
int fs2_load_weights(fs2_weights_t *w, fs2_config_t *cfg, const char *model_dir);
void fs2_free_weights(fs2_weights_t *w);

// Allocate KV caches, RoPE tables, and scratch buffers
int fs2_state_init(fs2_state_t *st, const fs2_config_t *cfg, int32_t initial_prefill_cap);
int fs2_state_ensure_prefill_cap(fs2_state_t *st, const fs2_config_t *cfg, int32_t seq_len);
void fs2_state_free(fs2_state_t *st);

// Run Dual-AR generation given prompt matrix [11, T_prompt] int32 row-major.
// Writes generated codes to out_codes_cb_major: [10, *out_T_gen] uint32 row-major (caller frees).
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
    cudaStream_t stream);
