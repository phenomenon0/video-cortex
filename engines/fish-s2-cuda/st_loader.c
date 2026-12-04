// st_loader.c — Standalone Zero-Dependency Sharded Safetensors Loader
// Zero external JSON libs; strict overflow/bounds validation; mmap + MADV_DONTNEED.

#define _POSIX_C_SOURCE 200809L
#define _DEFAULT_SOURCE
#include "st_loader.h"
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

static void set_err(char *err, size_t cap, const char *msg) {
  if (err && cap > 0) snprintf(err, cap, "%s", msg);
}

static uint32_t fnv1a_32(const char *s) {
  uint32_t h = 2166136261u;
  for (const unsigned char *p = (const unsigned char *)s; *p; p++) {
    h ^= (uint32_t)(*p);
    h *= 16777619u;
  }
  return h;
}

static int parse_dtype(const char *s, st_dtype_t *out) {
  if (!strcmp(s, "BF16")) { *out = ST_DTYPE_BF16; return 0; }
  if (!strcmp(s, "F32"))  { *out = ST_DTYPE_F32;  return 0; }
  if (!strcmp(s, "F16"))  { *out = ST_DTYPE_F16;  return 0; }
  if (!strcmp(s, "I8"))   { *out = ST_DTYPE_I8;   return 0; }
  if (!strcmp(s, "U8"))   { *out = ST_DTYPE_U8;   return 0; }
  if (!strcmp(s, "I32"))  { *out = ST_DTYPE_I32;  return 0; }
  if (!strcmp(s, "U32"))  { *out = ST_DTYPE_U32;  return 0; }
  if (!strcmp(s, "I64"))  { *out = ST_DTYPE_I64;  return 0; }
  if (!strcmp(s, "F64"))  { *out = ST_DTYPE_F64;  return 0; }
  return -1;
}

// ===========================================================================
// Minimal Bounded JSON Cursor
// ===========================================================================
typedef struct {
  const char *p;
  const char *end;
} js_cur_t;

static void skip_ws(js_cur_t *c) {
  while (c->p < c->end && (*c->p == ' ' || *c->p == '\t' || *c->p == '\n' || *c->p == '\r')) {
    c->p++;
  }
}

static int parse_str(js_cur_t *c, char *buf, size_t cap) {
  skip_ws(c);
  if (c->p >= c->end || *c->p != '"') return -1;
  c->p++;
  size_t n = 0;
  while (c->p < c->end && *c->p != '"') {
    char ch = *c->p++;
    if (ch == '\\') {
      if (c->p >= c->end) return -1;
      char esc = *c->p++;
      switch (esc) {
        case 'n':  ch = '\n'; break;
        case 'r':  ch = '\r'; break;
        case 't':  ch = '\t'; break;
        case '"':  ch = '"';  break;
        case '\\': ch = '\\'; break;
        case '/':  ch = '/';  break;
        default:   ch = esc;  break;
      }
    }
    if (buf && n + 1 < cap) buf[n++] = ch;
  }
  if (c->p >= c->end || *c->p != '"') return -1;
  c->p++;
  if (buf && cap > 0) buf[n] = '\0';
  return 0;
}

static int parse_u64(js_cur_t *c, uint64_t *out) {
  skip_ws(c);
  if (c->p >= c->end || *c->p < '0' || *c->p > '9') return -1;
  uint64_t v = 0;
  while (c->p < c->end && *c->p >= '0' && *c->p <= '9') {
    uint64_t d = (uint64_t)(*c->p++ - '0');
    if (v > (UINT64_MAX - d) / 10ULL) return -1;
    v = v * 10ULL + d;
  }
  *out = v;
  return 0;
}

static int skip_val(js_cur_t *c, int depth) {
  if (depth > 24) return -1;
  skip_ws(c);
  if (c->p >= c->end) return -1;
  if (*c->p == '"') return parse_str(c, NULL, 0);
  if (*c->p == '{') {
    c->p++;
    skip_ws(c);
    if (c->p < c->end && *c->p == '}') { c->p++; return 0; }
    while (c->p < c->end) {
      if (parse_str(c, NULL, 0)) return -1;
      skip_ws(c);
      if (c->p >= c->end || *c->p != ':') return -1;
      c->p++;
      if (skip_val(c, depth + 1)) return -1;
      skip_ws(c);
      if (c->p < c->end && *c->p == ',') { c->p++; continue; }
      if (c->p < c->end && *c->p == '}') { c->p++; return 0; }
      return -1;
    }
    return -1;
  }
  if (*c->p == '[') {
    c->p++;
    skip_ws(c);
    if (c->p < c->end && *c->p == ']') { c->p++; return 0; }
    while (c->p < c->end) {
      if (skip_val(c, depth + 1)) return -1;
      skip_ws(c);
      if (c->p < c->end && *c->p == ',') { c->p++; continue; }
      if (c->p < c->end && *c->p == ']') { c->p++; return 0; }
      return -1;
    }
    return -1;
  }
  while (c->p < c->end && *c->p != ',' && *c->p != '}' && *c->p != ']' &&
         *c->p != ' ' && *c->p != '\n' && *c->p != '\r' && *c->p != '\t') {
    c->p++;
  }
  return 0;
}

// ===========================================================================
// Tensor Table & Hash Index Helpers
// ===========================================================================
static int ensure_tensor_cap(st_index_t *idx, uint32_t need) {
  if (need <= idx->cap_tensors) return 0;
  uint32_t ncap = idx->cap_tensors ? idx->cap_tensors * 2u : 512u;
  while (ncap < need) ncap *= 2u;
  st_tensor_t *nt = (st_tensor_t *)realloc(idx->tensors, (size_t)ncap * sizeof(st_tensor_t));
  if (!nt) return -1;
  idx->tensors = nt;
  idx->cap_tensors = ncap;
  return 0;
}

static int build_hash_table(st_index_t *idx) {
  uint32_t cap = 64u;
  while (cap < idx->n_tensors * 2u + 16u) cap <<= 1;
  uint32_t *slots = (uint32_t *)calloc(cap, sizeof(uint32_t));
  if (!slots) return -1;
  uint32_t mask = cap - 1u;
  for (uint32_t i = 0; i < idx->n_tensors; i++) {
    uint32_t pos = fnv1a_32(idx->tensors[i].name) & mask;
    while (slots[pos] != 0u) {
      pos = (pos + 1u) & mask;
    }
    slots[pos] = i + 1u;
  }
  free(idx->ht_slots);
  idx->ht_slots = slots;
  idx->ht_mask = mask;
  return 0;
}

// ===========================================================================
// Single Shard mmap + Header Parse
// ===========================================================================
static int open_shard(st_index_t *idx, const char *shard_path, char *err, size_t err_cap) {
  if (idx->n_shards >= ST_MAX_SHARDS) {
    set_err(err, err_cap, "st: too many shards");
    return -1;
  }
  int fd = open(shard_path, O_RDONLY);
  if (fd < 0) {
    if (err && err_cap) snprintf(err, err_cap, "st: open failed: %s (%s)", shard_path, strerror(errno));
    return -1;
  }
  struct stat sb;
  if (fstat(fd, &sb) != 0 || sb.st_size < 10) {
    close(fd);
    set_err(err, err_cap, "st: shard file too small");
    return -1;
  }
  size_t fsz = (size_t)sb.st_size;
  void *base = mmap(NULL, fsz, PROT_READ, MAP_PRIVATE, fd, 0);
  close(fd);
  if (base == MAP_FAILED) {
    set_err(err, err_cap, "st: mmap failed");
    return -1;
  }

  // Advise sequential/willneed NOT set on whole 5 GB file so kernel doesn't aggressively bloat VmRSS
  madvise(base, fsz, MADV_RANDOM);

  uint64_t hdr_len = 0;
  memcpy(&hdr_len, base, 8);
  if (hdr_len == 0 || hdr_len > (64ULL << 20) || hdr_len > (uint64_t)fsz - 8ULL) {
    munmap(base, fsz);
    set_err(err, err_cap, "st: invalid safetensors header length");
    return -1;
  }

  int32_t sidx = idx->n_shards++;
  st_shard_t *sh = &idx->shards[sidx];
  memset(sh, 0, sizeof *sh);
  snprintf(sh->path, sizeof sh->path, "%s", shard_path);
  sh->map_base = base;
  sh->file_size = fsz;
  sh->payload_off = 8ULL + hdr_len;
  const uint64_t payload_size = (uint64_t)fsz - sh->payload_off;

  js_cur_t c = { (const char *)base + 8, (const char *)base + 8 + hdr_len };
  skip_ws(&c);
  if (c.p >= c.end || *c.p != '{') {
    set_err(err, err_cap, "st: bad JSON root in shard header");
    return -1;
  }
  c.p++;
  skip_ws(&c);
  if (c.p < c.end && *c.p == '}') return 0;

  while (c.p < c.end) {
    char key[ST_MAX_NAME];
    if (parse_str(&c, key, sizeof key)) {
      set_err(err, err_cap, "st: bad tensor key in header");
      return -1;
    }
    skip_ws(&c);
    if (c.p >= c.end || *c.p != ':') {
      set_err(err, err_cap, "st: expected colon after tensor key");
      return -1;
    }
    c.p++;

    if (!strcmp(key, "__metadata__")) {
      if (skip_val(&c, 0)) {
        set_err(err, err_cap, "st: bad __metadata__ value");
        return -1;
      }
    } else {
      if (ensure_tensor_cap(idx, idx->n_tensors + 1u) != 0) {
        set_err(err, err_cap, "st: OOM expanding tensor table");
        return -1;
      }
      st_tensor_t *e = &idx->tensors[idx->n_tensors];
      memset(e, 0, sizeof *e);
      snprintf(e->name, sizeof e->name, "%s", key);
      e->shard_idx = sidx;

      skip_ws(&c);
      if (c.p >= c.end || *c.p != '{') {
        set_err(err, err_cap, "st: bad tensor entry object");
        return -1;
      }
      c.p++;
      int got_dt = 0, got_sh = 0, got_off = 0;
      uint64_t off_a = 0, off_b = 0;
      while (c.p < c.end) {
        char fkey[32];
        if (parse_str(&c, fkey, sizeof fkey)) {
          set_err(err, err_cap, "st: bad field key");
          return -1;
        }
        skip_ws(&c);
        if (c.p >= c.end || *c.p != ':') {
          set_err(err, err_cap, "st: expected colon after field key");
          return -1;
        }
        c.p++;
        if (!strcmp(fkey, "dtype")) {
          char dts[16];
          if (parse_str(&c, dts, sizeof dts) || parse_dtype(dts, &e->dtype)) {
            set_err(err, err_cap, "st: unsupported dtype");
            return -1;
          }
          got_dt = 1;
        } else if (!strcmp(fkey, "shape")) {
          skip_ws(&c);
          if (c.p >= c.end || *c.p != '[') {
            set_err(err, err_cap, "st: bad shape array");
            return -1;
          }
          c.p++;
          skip_ws(&c);
          e->rank = 0;
          if (c.p < c.end && *c.p == ']') {
            c.p++;
          } else {
            while (c.p < c.end) {
              uint64_t dim = 0;
              if (parse_u64(&c, &dim) || e->rank >= 5 || dim > (uint64_t)INT32_MAX) {
                set_err(err, err_cap, "st: invalid shape dimension");
                return -1;
              }
              e->shape[e->rank++] = (int64_t)dim;
              skip_ws(&c);
              if (c.p < c.end && *c.p == ',') { c.p++; continue; }
              if (c.p < c.end && *c.p == ']') { c.p++; break; }
              set_err(err, err_cap, "st: malformed shape array");
              return -1;
            }
          }
          got_sh = 1;
        } else if (!strcmp(fkey, "data_offsets")) {
          skip_ws(&c);
          if (c.p >= c.end || *c.p != '[') { set_err(err, err_cap, "st: bad data_offsets"); return -1; }
          c.p++;
          if (parse_u64(&c, &off_a)) { set_err(err, err_cap, "st: bad offset[0]"); return -1; }
          skip_ws(&c);
          if (c.p >= c.end || *c.p != ',') { set_err(err, err_cap, "st: missing offset comma"); return -1; }
          c.p++;
          if (parse_u64(&c, &off_b)) { set_err(err, err_cap, "st: bad offset[1]"); return -1; }
          skip_ws(&c);
          if (c.p >= c.end || *c.p != ']') { set_err(err, err_cap, "st: missing offset ]"); return -1; }
          c.p++;
          got_off = 1;
        } else {
          if (skip_val(&c, 0)) { set_err(err, err_cap, "st: skip unknown entry field"); return -1; }
        }
        skip_ws(&c);
        if (c.p < c.end && *c.p == ',') { c.p++; continue; }
        if (c.p < c.end && *c.p == '}') { c.p++; break; }
        set_err(err, err_cap, "st: malformed entry object");
        return -1;
      }

      if (!got_dt || !got_sh || !got_off || off_b < off_a || off_b > payload_size) {
        set_err(err, err_cap, "st: tensor offset out of bounds");
        return -1;
      }
      uint64_t ne = 1;
      for (int d = 0; d < e->rank; d++) {
        if (e->shape[d] > 0 && ne > UINT64_MAX / (uint64_t)e->shape[d]) {
          set_err(err, err_cap, "st: tensor shape overflow");
          return -1;
        }
        ne *= (uint64_t)e->shape[d];
      }
      uint64_t esz = (uint64_t)st_dtype_size(e->dtype);
      if (esz == 0 || ne > UINT64_MAX / esz || ne * esz != (off_b - off_a)) {
        set_err(err, err_cap, "st: tensor byte size mismatch");
        return -1;
      }
      e->data_off = off_a;
      e->nbytes = off_b - off_a;
      idx->n_tensors++;
    }

    skip_ws(&c);
    if (c.p < c.end && *c.p == ',') { c.p++; continue; }
    if (c.p < c.end && *c.p == '}') { c.p++; break; }
    set_err(err, err_cap, "st: malformed root header JSON");
    return -1;
  }

  // Evict header pages immediately after parsing
  long ps = sysconf(_SC_PAGESIZE);
  if (ps > 0) {
    size_t hdr_pages = ((size_t)sh->payload_off) & ~((size_t)ps - 1u);
    if (hdr_pages > 0) madvise(sh->map_base, hdr_pages, MADV_DONTNEED);
  }
  return 0;
}

// ===========================================================================
// Sharded Index JSON Parser (model.safetensors.index.json)
// ===========================================================================
static int open_sharded_index(st_index_t *idx, const char *dir, const char *index_path,
                              char *err, size_t err_cap) {
  FILE *f = fopen(index_path, "rb");
  if (!f) { set_err(err, err_cap, "st: cannot open index json"); return -1; }
  if (fseek(f, 0, SEEK_END) != 0) { fclose(f); return -1; }
  long sz = ftell(f);
  if (sz <= 0 || sz > (16L << 20)) { fclose(f); set_err(err, err_cap, "st: index json size invalid"); return -1; }
  rewind(f);
  char *buf = (char *)malloc((size_t)sz + 1);
  if (!buf) { fclose(f); set_err(err, err_cap, "st: OOM reading index json"); return -1; }
  if (fread(buf, 1, (size_t)sz, f) != (size_t)sz) {
    free(buf); fclose(f); set_err(err, err_cap, "st: read index json failed"); return -1;
  }
  buf[sz] = '\0';
  fclose(f);

  char shard_names[ST_MAX_SHARDS][256];
  int n_unique = 0;
  uint32_t wm_count = 0;

  js_cur_t c = { buf, buf + sz };
  skip_ws(&c);
  if (c.p >= c.end || *c.p != '{') {
    free(buf); set_err(err, err_cap, "st: index json root not object"); return -1;
  }
  c.p++;
  while (c.p < c.end) {
    skip_ws(&c);
    if (c.p < c.end && *c.p == '}') { c.p++; break; }
    char key[64];
    if (parse_str(&c, key, sizeof key)) { free(buf); set_err(err, err_cap, "st: index key"); return -1; }
    skip_ws(&c);
    if (c.p >= c.end || *c.p != ':') { free(buf); set_err(err, err_cap, "st: index colon"); return -1; }
    c.p++;
    if (!strcmp(key, "weight_map")) {
      skip_ws(&c);
      if (c.p >= c.end || *c.p != '{') { free(buf); set_err(err, err_cap, "st: weight_map not obj"); return -1; }
      c.p++;
      skip_ws(&c);
      if (c.p < c.end && *c.p == '}') { c.p++; }
      else {
        while (c.p < c.end) {
          char tname[ST_MAX_NAME];
          char sfile[256];
          if (parse_str(&c, tname, sizeof tname)) { free(buf); set_err(err, err_cap, "st: wm tensor key"); return -1; }
          skip_ws(&c);
          if (c.p >= c.end || *c.p != ':') { free(buf); set_err(err, err_cap, "st: wm colon"); return -1; }
          c.p++;
          if (parse_str(&c, sfile, sizeof sfile)) { free(buf); set_err(err, err_cap, "st: wm shard val"); return -1; }
          wm_count++;
          int found = 0;
          for (int i = 0; i < n_unique; i++) {
            if (!strcmp(shard_names[i], sfile)) { found = 1; break; }
          }
          if (!found) {
            if (n_unique >= ST_MAX_SHARDS) { free(buf); set_err(err, err_cap, "st: too many shards"); return -1; }
            snprintf(shard_names[n_unique++], sizeof shard_names[0], "%s", sfile);
          }
          skip_ws(&c);
          if (c.p < c.end && *c.p == ',') { c.p++; continue; }
          if (c.p < c.end && *c.p == '}') { c.p++; break; }
          free(buf); set_err(err, err_cap, "st: wm syntax"); return -1;
        }
      }
    } else {
      if (skip_val(&c, 0)) { free(buf); set_err(err, err_cap, "st: index skip val"); return -1; }
    }
    skip_ws(&c);
    if (c.p < c.end && *c.p == ',') { c.p++; continue; }
    if (c.p < c.end && *c.p == '}') { c.p++; break; }
    free(buf); set_err(err, err_cap, "st: index root syntax"); return -1;
  }
  free(buf);

  if (n_unique == 0) {
    set_err(err, err_cap, "st: no shards in weight_map");
    return -1;
  }
  // Sort shard names lexicographically for deterministic loading
  for (int i = 0; i < n_unique; i++) {
    for (int j = i + 1; j < n_unique; j++) {
      if (strcmp(shard_names[i], shard_names[j]) > 0) {
        char tmp[256];
        memcpy(tmp, shard_names[i], sizeof tmp);
        memcpy(shard_names[i], shard_names[j], sizeof tmp);
        memcpy(shard_names[j], tmp, sizeof tmp);
      }
    }
  }

  idx->index_weight_count = wm_count;
  for (int i = 0; i < n_unique; i++) {
    char spath[768];
    snprintf(spath, sizeof spath, "%s/%s", dir, shard_names[i]);
    if (open_shard(idx, spath, err, err_cap) != 0) return -1;
  }
  return 0;
}

int st_open(st_index_t *idx, const char *path_or_dir, char *err, size_t err_cap) {
  memset(idx, 0, sizeof *idx);
  struct stat sb;
  if (stat(path_or_dir, &sb) != 0) {
    if (err && err_cap) snprintf(err, err_cap, "st: path not found: %s", path_or_dir);
    return -1;
  }

  if (S_ISREG(sb.st_mode)) {
    if (open_shard(idx, path_or_dir, err, err_cap) != 0) {
      st_close(idx);
      return -1;
    }
    idx->index_weight_count = idx->n_tensors;
  } else if (S_ISDIR(sb.st_mode)) {
    char p_idx[768], p_single[768];
    snprintf(p_idx, sizeof p_idx, "%s/model.safetensors.index.json", path_or_dir);
    snprintf(p_single, sizeof p_single, "%s/model.safetensors", path_or_dir);
    struct stat sb2;
    if (stat(p_idx, &sb2) == 0 && S_ISREG(sb2.st_mode)) {
      if (open_sharded_index(idx, path_or_dir, p_idx, err, err_cap) != 0) {
        st_close(idx);
        return -1;
      }
    } else if (stat(p_single, &sb2) == 0 && S_ISREG(sb2.st_mode)) {
      if (open_shard(idx, p_single, err, err_cap) != 0) {
        st_close(idx);
        return -1;
      }
      idx->index_weight_count = idx->n_tensors;
    } else {
      set_err(err, err_cap, "st: neither model.safetensors.index.json nor model.safetensors found");
      return -1;
    }
  } else {
    set_err(err, err_cap, "st: unsupported path type");
    return -1;
  }

  if (build_hash_table(idx) != 0) {
    st_close(idx);
    set_err(err, err_cap, "st: OOM building hash table");
    return -1;
  }
  return 0;
}

const st_tensor_t *st_find(const st_index_t *idx, const char *name) {
  if (!idx || !idx->ht_slots || !name) return NULL;
  uint32_t pos = fnv1a_32(name) & idx->ht_mask;
  while (idx->ht_slots[pos] != 0u) {
    uint32_t ti = idx->ht_slots[pos] - 1u;
    if (!strcmp(idx->tensors[ti].name, name)) return &idx->tensors[ti];
    pos = (pos + 1u) & idx->ht_mask;
  }
  return NULL;
}

const void *st_tensor_ptr(const st_index_t *idx, const st_tensor_t *t) {
  if (!idx || !t || t->shard_idx < 0 || t->shard_idx >= idx->n_shards) return NULL;
  const st_shard_t *sh = &idx->shards[t->shard_idx];
  return (const uint8_t *)sh->map_base + sh->payload_off + t->data_off;
}

void st_evict_pages(const st_index_t *idx, int32_t shard_idx, const void *ptr, size_t len) {
  if (!idx || shard_idx < 0 || shard_idx >= idx->n_shards || !ptr || len == 0) return;
  const st_shard_t *sh = &idx->shards[shard_idx];
  long ps = sysconf(_SC_PAGESIZE);
  if (ps <= 0) return;
  uintptr_t ps_u = (uintptr_t)ps;
  uintptr_t map_lo = (uintptr_t)sh->map_base;
  uintptr_t map_hi = map_lo + sh->file_size;
  uintptr_t lo = (uintptr_t)ptr;
  uintptr_t hi = lo + len;
  if (lo < map_lo) lo = map_lo;
  if (hi > map_hi) hi = map_hi;
  // Align downward on start and downward on end so we aggressively reclaim full pages
  uintptr_t alo = lo & ~(ps_u - 1u);
  uintptr_t ahi = hi & ~(ps_u - 1u);
  if (alo < map_lo) alo = map_lo;
  if (ahi > alo) {
    madvise((void *)alo, (size_t)(ahi - alo), MADV_DONTNEED);
  }
}

void st_close(st_index_t *idx) {
  if (!idx) return;
  for (int32_t i = 0; i < idx->n_shards; i++) {
    if (idx->shards[i].map_base) {
      munmap(idx->shards[i].map_base, idx->shards[i].file_size);
    }
  }
  free(idx->tensors);
  free(idx->ht_slots);
  memset(idx, 0, sizeof *idx);
}

// ===========================================================================
// Streaming Low-RAM Special Token ID Resolver (<model_dir>/tokenizer.json)
// Looks for added_tokens objects: {"id": N, "content": "<|...|>", ...}
// ===========================================================================
static int find_id_near_token(const char *buf, size_t len, const char *needle, int32_t *out_id) {
  size_t nlen = strlen(needle);
  const char *p = buf;
  const char *end = buf + len;
  while (p + nlen < end) {
    const char *hit = (const char *)memchr(p, needle[0], (size_t)(end - p));
    if (!hit || hit + nlen > end) break;
    if (memcmp(hit, needle, nlen) == 0) {
      // Case 1: added_tokens entry {"id": 151645, "content": "<|im_end|>" ...}
      // Search backward up to 128 bytes for "\"id\""
      const char *scan_lo = (hit - buf > 128) ? (hit - 128) : buf;
      const char *q = hit;
      while (q > scan_lo) {
        q--;
        if (*q == '{') break;
        if (q + 4 < hit && memcmp(q, "\"id\"", 4) == 0) {
          const char *r = q + 4;
          while (r < hit && (*r == ' ' || *r == ':' || *r == '\t' || *r == '\n' || *r == '\r')) r++;
          if (r < hit && *r >= '0' && *r <= '9') {
            long val = strtol(r, NULL, 10);
            if (val >= 0 && val < 1000000) {
              *out_id = (int32_t)val;
              return 1;
            }
          }
        }
      }
      // Case 2: vocab map "\"<|im_end|>\": 151645"
      const char *r = hit + nlen;
      while (r < end && (*r == ' ' || *r == '\t' || *r == '\n' || *r == '\r')) r++;
      if (r < end && *r == ':') {
        r++;
        while (r < end && (*r == ' ' || *r == '\t' || *r == '\n' || *r == '\r')) r++;
        if (r < end && *r >= '0' && *r <= '9') {
          long val = strtol(r, NULL, 10);
          if (val >= 0 && val < 1000000) {
            *out_id = (int32_t)val;
            return 1;
          }
        }
      }
    }
    p = hit + 1;
  }
  return 0;
}

int st_resolve_tokenizer_ids(
    const char *model_dir,
    int32_t *out_im_end_id,
    int32_t *out_sem_begin_id,
    int32_t *out_sem_end_id) {
  char path[768];
  snprintf(path, sizeof path, "%s/tokenizer.json", model_dir);
  FILE *f = fopen(path, "rb");
  if (!f) return -1;

  // Read in overlapping 64 KiB windows so peak RAM is 64 KiB!
  const size_t CHUNK = 65536;
  const size_t OVERLAP = 256;
  char *buf = (char *)malloc(CHUNK + OVERLAP + 1);
  if (!buf) { fclose(f); return -1; }

  int got_im = (out_im_end_id == NULL);
  int got_sb = (out_sem_begin_id == NULL);
  int got_se = (out_sem_end_id == NULL);
  size_t carry = 0;

  while (!(got_im && got_sb && got_se)) {
    size_t nr = fread(buf + carry, 1, CHUNK, f);
    if (nr == 0) break;
    size_t tot = carry + nr;
    buf[tot] = '\0';
    if (!got_im && find_id_near_token(buf, tot, "\"<|im_end|>\"", out_im_end_id)) got_im = 1;
    if (!got_sb && find_id_near_token(buf, tot, "\"<|semantic:0|>\"", out_sem_begin_id)) got_sb = 1;
    if (!got_se && find_id_near_token(buf, tot, "\"<|semantic:4095|>\"", out_sem_end_id)) got_se = 1;
    if (tot > OVERLAP) {
      memmove(buf, buf + tot - OVERLAP, OVERLAP);
      carry = OVERLAP;
    } else {
      carry = tot;
    }
  }

  free(buf);
  fclose(f);
  return 0;
}
