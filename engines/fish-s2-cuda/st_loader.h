// st_loader.h — Standalone Zero-Dependency Sharded Safetensors Loader
// Supports HuggingFace model.safetensors.index.json + single .safetensors files.
// Uses mmap + MADV_DONTNEED chunked eviction to keep host VmHWM strictly < 200 MiB.

#pragma once

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define ST_MAX_SHARDS  64
#define ST_MAX_NAME    192

typedef enum {
  ST_DTYPE_UNKNOWN = 0,
  ST_DTYPE_F32     = 1,
  ST_DTYPE_F16     = 2,
  ST_DTYPE_BF16    = 3,
  ST_DTYPE_I8      = 4,
  ST_DTYPE_U8      = 5,
  ST_DTYPE_I32     = 6,
  ST_DTYPE_U32     = 7,
  ST_DTYPE_I64     = 8,
  ST_DTYPE_F64     = 9,
} st_dtype_t;

typedef struct {
  char       name[ST_MAX_NAME];
  st_dtype_t dtype;
  int32_t    rank;
  int64_t    shape[5];
  uint64_t   data_off;   // offset from shard payload start
  uint64_t   nbytes;
  int32_t    shard_idx;
} st_tensor_t;

typedef struct {
  char     path[768];
  void    *map_base;
  size_t   file_size;
  uint64_t payload_off;
} st_shard_t;

typedef struct {
  st_shard_t   shards[ST_MAX_SHARDS];
  int32_t      n_shards;
  st_tensor_t *tensors;
  uint32_t     n_tensors;
  uint32_t     cap_tensors;
  uint32_t     index_weight_count; // count from index.json weight_map (or n_tensors for single file)
  // Open-addressing hash table: name -> (tensor_idx + 1), 0 = empty
  uint32_t    *ht_slots;
  uint32_t     ht_mask;
} st_index_t;

static inline size_t st_dtype_size(st_dtype_t dt) {
  switch (dt) {
    case ST_DTYPE_F32:  return 4;
    case ST_DTYPE_F16:  return 2;
    case ST_DTYPE_BF16: return 2;
    case ST_DTYPE_I8:   return 1;
    case ST_DTYPE_U8:   return 1;
    case ST_DTYPE_I32:  return 4;
    case ST_DTYPE_U32:  return 4;
    case ST_DTYPE_I64:  return 8;
    case ST_DTYPE_F64:  return 8;
    default:            return 0;
  }
}

static inline const char *st_dtype_name(st_dtype_t dt) {
  switch (dt) {
    case ST_DTYPE_F32:  return "F32";
    case ST_DTYPE_F16:  return "F16";
    case ST_DTYPE_BF16: return "BF16";
    case ST_DTYPE_I8:   return "I8";
    case ST_DTYPE_U8:   return "U8";
    case ST_DTYPE_I32:  return "I32";
    case ST_DTYPE_U32:  return "U32";
    case ST_DTYPE_I64:  return "I64";
    case ST_DTYPE_F64:  return "F64";
    default:            return "UNKNOWN";
  }
}

// Open sharded directory (model.safetensors.index.json or model.safetensors) or direct .safetensors path.
int st_open(st_index_t *idx, const char *path_or_dir, char *err, size_t err_cap);

// Lookup tensor by exact name (O(1) hash lookup). Returns NULL if not found.
const st_tensor_t *st_find(const st_index_t *idx, const char *name);

// Return direct mmap pointer to tensor's raw bytes.
const void *st_tensor_ptr(const st_index_t *idx, const st_tensor_t *t);

// Advise kernel to drop PTEs for a byte range inside a shard (keeps VmHWM tiny!).
void st_evict_pages(const st_index_t *idx, int32_t shard_idx, const void *ptr, size_t len);

// Unmap all shards and free metadata.
void st_close(st_index_t *idx);

// Lightweight streaming scan of <model_dir>/tokenizer.json (<= 64 KiB RAM) to resolve special token IDs.
// Any output pointer may be NULL. Unresolved IDs are left untouched. Returns 0 if file opened, -1 otherwise.
int st_resolve_tokenizer_ids(
    const char *model_dir,
    int32_t *out_im_end_id,
    int32_t *out_sem_begin_id,
    int32_t *out_sem_end_id);

#ifdef __cplusplus
}
#endif
