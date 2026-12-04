// fish_s2_cli.c — Standalone Headless C CLI Orchestrator for Fish Audio S2 Pro CUDA Engine
//
// Zero Python, zero PyTorch, zero Eureka Desktop dependencies. Pure C11.
// Features:
//   - Built-in lightweight Qwen3/Fish-S2 ByteLevel BPE tokenizer (parses <model_dir>/tokenizer.json
//     directly with < 30 MiB RAM, supports both legacy "a b" and HF tokenizers v0.20+ ["a","b"] merges)
//   - Exact Fish S2 Pro (drama3) prompt builder -> FS2P [11, T] prompt binary
//   - Clean fork/execv pipeline orchestration:
//       (optional) fish_s2_dac --encode <ref.wav> -> ref_codes.bin
//       fish_s2_ar --model-dir ... --prompt-tokens ... -> gen_codes.bin
//       fish_s2_dac --codec ... --codes gen_codes.bin --out <out.wav>
//   - Also supports --prompt-tokens directly, --codes decode-only, --encode encode-only,
//     --tokenize-only, and --self-test.
//
// Build: gcc -O3 -std=c11 -Wall -Wextra fish_s2_cli.c -o /var/tmp/fish-s2-cuda-build/fish-s2-cli

#define _POSIX_C_SOURCE 200809L
#define _DEFAULT_SOURCE

#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <libgen.h>
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define FS2_PROMPT_MAGIC       0x50325346u // "FS2P"
#define FS2_NUM_CODEBOOKS      10
#define FS2_SEMANTIC_START_DEF 151678
#define FS2_IM_END_DEF         151645

static double now_ms(void) {
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (double)ts.tv_sec * 1000.0 + (double)ts.tv_nsec * 1e-6;
}

// ============================================================================
// Lightweight C ByteLevel BPE Tokenizer (Qwen3 / Fish S2 Pro tokenizer.json)
// ============================================================================

typedef struct {
  char  *buf;
  size_t len;
  size_t cap;
} StrArena;

static uint32_t arena_add(StrArena *a, const char *s, size_t n) {
  if (a->len + n + 1 > a->cap) {
    size_t ncap = a->cap ? a->cap * 2 : (4u * 1024u * 1024u);
    while (ncap < a->len + n + 1) ncap *= 2;
    a->buf = (char *)realloc(a->buf, ncap);
    a->cap = ncap;
  }
  uint32_t off = (uint32_t)a->len;
  memcpy(a->buf + off, s, n);
  a->buf[off + n] = '\0';
  a->len += n + 1;
  return off;
}

typedef struct {
  uint32_t str_off; // 0xFFFFFFFF = empty
  int32_t  val;
} StrHashSlot;

typedef struct {
  StrHashSlot *slots;
  uint32_t     mask;
  uint32_t     count;
} StrHashMap;

static uint32_t fnv1a_mem(const char *s, size_t n) {
  uint32_t h = 2166136261u;
  for (size_t i = 0; i < n; ++i) {
    h ^= (uint8_t)s[i];
    h *= 16777619u;
  }
  return h;
}

static void hm_init(StrHashMap *hm, uint32_t cap_pow2) {
  hm->slots = (StrHashSlot *)malloc((size_t)cap_pow2 * sizeof(StrHashSlot));
  for (uint32_t i = 0; i < cap_pow2; ++i) {
    hm->slots[i].str_off = 0xFFFFFFFFu;
    hm->slots[i].val = -1;
  }
  hm->mask = cap_pow2 - 1u;
  hm->count = 0;
}

static void hm_free(StrHashMap *hm) {
  free(hm->slots);
  memset(hm, 0, sizeof(*hm));
}

static void hm_put(StrHashMap *hm, const StrArena *a, uint32_t str_off, size_t len, int32_t val) {
  const char *s = a->buf + str_off;
  uint32_t slot = fnv1a_mem(s, len) & hm->mask;
  while (hm->slots[slot].str_off != 0xFFFFFFFFu) {
    const char *es = a->buf + hm->slots[slot].str_off;
    if (strlen(es) == len && memcmp(es, s, len) == 0) {
      hm->slots[slot].val = val;
      return;
    }
    slot = (slot + 1u) & hm->mask;
  }
  hm->slots[slot].str_off = str_off;
  hm->slots[slot].val = val;
  hm->count++;
}

static int32_t hm_get(const StrHashMap *hm, const StrArena *a, const char *s, size_t len) {
  if (!hm->slots) return -1;
  uint32_t slot = fnv1a_mem(s, len) & hm->mask;
  while (hm->slots[slot].str_off != 0xFFFFFFFFu) {
    const char *es = a->buf + hm->slots[slot].str_off;
    if (strncmp(es, s, len) == 0 && es[len] == '\0') {
      return hm->slots[slot].val;
    }
    slot = (slot + 1u) & hm->mask;
  }
  return -1;
}

typedef struct {
  char   *content;
  size_t  len;
  int32_t id;
} AddedTok;

typedef struct {
  StrArena   arena;
  StrHashMap vocab;   // token UTF-8 string -> token_id
  StrHashMap merges;  // "tokA\x01tokB" -> merge rank
  AddedTok  *added;
  int        n_added;
  int        cap_added;
  char       byte_utf8[256][4];
  uint8_t    byte_utf8_len[256];
  int32_t    semantic_start_id;
  int32_t    im_end_id;
} BpeTokenizer;

static void init_gpt2_byte_table(BpeTokenizer *tok) {
  uint8_t direct[256];
  memset(direct, 0, sizeof(direct));
  for (int b = 33; b <= 126; ++b) direct[b] = 1;
  for (int b = 161; b <= 172; ++b) direct[b] = 1;
  for (int b = 174; b <= 255; ++b) direct[b] = 1;

  int extra = 0;
  for (int b = 0; b < 256; ++b) {
    int cp = direct[b] ? b : (256 + extra++);
    if (cp < 0x80) {
      tok->byte_utf8[b][0] = (char)cp;
      tok->byte_utf8[b][1] = '\0';
      tok->byte_utf8_len[b] = 1;
    } else {
      tok->byte_utf8[b][0] = (char)(0xC0 | (cp >> 6));
      tok->byte_utf8[b][1] = (char)(0x80 | (cp & 0x3F));
      tok->byte_utf8[b][2] = '\0';
      tok->byte_utf8_len[b] = 2;
    }
  }
}

// Minimal JSON cursor helpers for tokenizer.json
static void j_skip_ws(const char **p, const char *end) {
  while (*p < end && (**p == ' ' || **p == '\t' || **p == '\r' || **p == '\n')) (*p)++;
}

static int hex_val(char c) {
  if (c >= '0' && c <= '9') return c - '0';
  if (c >= 'a' && c <= 'f') return c - 'a' + 10;
  if (c >= 'A' && c <= 'F') return c - 'A' + 10;
  return 0;
}

static size_t append_utf8(char *out, size_t n, size_t cap, uint32_t cp) {
  if (cp < 0x80) {
    if (n + 1 < cap) out[n] = (char)cp;
    return n + 1;
  } else if (cp < 0x800) {
    if (n + 2 < cap) {
      out[n]     = (char)(0xC0 | (cp >> 6));
      out[n + 1] = (char)(0x80 | (cp & 0x3F));
    }
    return n + 2;
  } else if (cp < 0x10000) {
    if (n + 3 < cap) {
      out[n]     = (char)(0xE0 | (cp >> 12));
      out[n + 1] = (char)(0x80 | ((cp >> 6) & 0x3F));
      out[n + 2] = (char)(0x80 | (cp & 0x3F));
    }
    return n + 3;
  } else {
    if (n + 4 < cap) {
      out[n]     = (char)(0xF0 | (cp >> 18));
      out[n + 1] = (char)(0x80 | ((cp >> 12) & 0x3F));
      out[n + 2] = (char)(0x80 | ((cp >> 6) & 0x3F));
      out[n + 3] = (char)(0x80 | (cp & 0x3F));
    }
    return n + 4;
  }
}

static int j_parse_str(const char **p, const char *end, char *out, size_t cap, size_t *out_len) {
  j_skip_ws(p, end);
  if (*p >= end || **p != '"') return -1;
  (*p)++;
  size_t n = 0;
  while (*p < end && **p != '"') {
    unsigned char c = (unsigned char)*(*p)++;
    if (c == '\\' && *p < end) {
      char e = *(*p)++;
      if (e == '"' || e == '\\' || e == '/') {
        if (out && n + 1 < cap) out[n] = e;
        n++;
      } else if (e == 'b') { if (out && n + 1 < cap) out[n] = '\b'; n++; }
      else if (e == 'f') { if (out && n + 1 < cap) out[n] = '\f'; n++; }
      else if (e == 'n') { if (out && n + 1 < cap) out[n] = '\n'; n++; }
      else if (e == 'r') { if (out && n + 1 < cap) out[n] = '\r'; n++; }
      else if (e == 't') { if (out && n + 1 < cap) out[n] = '\t'; n++; }
      else if (e == 'u' && *p + 4 <= end) {
        uint32_t u = 0;
        for (int i = 0; i < 4; ++i) u = (u << 4) | (uint32_t)hex_val(*(*p)++);
        // Handle UTF-16 surrogate pair
        if (u >= 0xD800 && u <= 0xDBFF && *p + 6 <= end && (*p)[0] == '\\' && (*p)[1] == 'u') {
          *p += 2;
          uint32_t u2 = 0;
          for (int i = 0; i < 4; ++i) u2 = (u2 << 4) | (uint32_t)hex_val(*(*p)++);
          u = 0x10000 + (((u - 0xD800) << 10) | (u2 - 0xDC00));
        }
        if (out) n = append_utf8(out, n, cap, u);
        else n += (u < 0x80 ? 1 : (u < 0x800 ? 2 : (u < 0x10000 ? 3 : 4)));
      }
    } else {
      if (out && n + 1 < cap) out[n] = (char)c;
      n++;
    }
  }
  if (*p >= end || **p != '"') return -1;
  (*p)++;
  if (out && cap > 0) out[(n < cap) ? n : (cap - 1)] = '\0';
  if (out_len) *out_len = (out && n >= cap) ? (cap - 1) : n;
  return 0;
}

static int j_parse_int(const char **p, const char *end, int32_t *val) {
  j_skip_ws(p, end);
  int neg = 0;
  if (*p < end && **p == '-') { neg = 1; (*p)++; }
  if (*p >= end || !isdigit((unsigned char)**p)) return -1;
  int64_t v = 0;
  while (*p < end && isdigit((unsigned char)**p)) v = v * 10 + (*(*p)++ - '0');
  *val = (int32_t)(neg ? -v : v);
  return 0;
}

static int j_skip_val(const char **p, const char *end);

static int j_skip_obj(const char **p, const char *end) {
  j_skip_ws(p, end);
  if (*p >= end || **p != '{') return -1;
  (*p)++;
  j_skip_ws(p, end);
  if (*p < end && **p == '}') { (*p)++; return 0; }
  while (*p < end) {
    if (j_parse_str(p, end, NULL, 0, NULL) != 0) return -1;
    j_skip_ws(p, end);
    if (*p >= end || **p != ':') return -1;
    (*p)++;
    if (j_skip_val(p, end) != 0) return -1;
    j_skip_ws(p, end);
    if (*p < end && **p == ',') { (*p)++; continue; }
    if (*p < end && **p == '}') { (*p)++; return 0; }
    return -1;
  }
  return -1;
}

static int j_skip_arr(const char **p, const char *end) {
  j_skip_ws(p, end);
  if (*p >= end || **p != '[') return -1;
  (*p)++;
  j_skip_ws(p, end);
  if (*p < end && **p == ']') { (*p)++; return 0; }
  while (*p < end) {
    if (j_skip_val(p, end) != 0) return -1;
    j_skip_ws(p, end);
    if (*p < end && **p == ',') { (*p)++; continue; }
    if (*p < end && **p == ']') { (*p)++; return 0; }
    return -1;
  }
  return -1;
}

static int j_skip_val(const char **p, const char *end) {
  j_skip_ws(p, end);
  if (*p >= end) return -1;
  if (**p == '"') return j_parse_str(p, end, NULL, 0, NULL);
  if (**p == '{') return j_skip_obj(p, end);
  if (**p == '[') return j_skip_arr(p, end);
  while (*p < end && **p != ',' && **p != '}' && **p != ']' && !isspace((unsigned char)**p)) (*p)++;
  return 0;
}

static int added_tok_cmp_desc(const void *a, const void *b) {
  const AddedTok *ta = (const AddedTok *)a;
  const AddedTok *tb = (const AddedTok *)b;
  if (tb->len > ta->len) return 1;
  if (tb->len < ta->len) return -1;
  return strcmp(ta->content, tb->content);
}

static int bpe_load(BpeTokenizer *tok, const char *tokenizer_json_path) {
  memset(tok, 0, sizeof(*tok));
  init_gpt2_byte_table(tok);
  tok->semantic_start_id = FS2_SEMANTIC_START_DEF;
  tok->im_end_id = FS2_IM_END_DEF;

  int fd = open(tokenizer_json_path, O_RDONLY);
  if (fd < 0) {
    fprintf(stderr, "[fish-s2-cli] Cannot open %s: %s\n", tokenizer_json_path, strerror(errno));
    return -1;
  }
  struct stat sb;
  if (fstat(fd, &sb) != 0 || sb.st_size < 16) { close(fd); return -1; }
  size_t fsize = (size_t)sb.st_size;
  void *base = mmap(NULL, fsize, PROT_READ, MAP_PRIVATE, fd, 0);
  close(fd);
  if (base == MAP_FAILED) return -1;

  hm_init(&tok->vocab, 524288u);  // 512K slots for ~156K vocab
  hm_init(&tok->merges, 524288u); // 512K slots for ~152K merges

  const char *p = (const char *)base;
  const char *end = p + fsize;
  j_skip_ws(&p, end);
  if (p >= end || *p != '{') { munmap(base, fsize); return -1; }
  p++;

  char kbuf[512], s1[512], s2[512], pair_buf[1040];
  while (p < end) {
    j_skip_ws(&p, end);
    if (p < end && *p == '}') { p++; break; }
    if (j_parse_str(&p, end, kbuf, sizeof(kbuf), NULL) != 0) break;
    j_skip_ws(&p, end);
    if (p >= end || *p != ':') break;
    p++;

    if (strcmp(kbuf, "added_tokens") == 0) {
      j_skip_ws(&p, end);
      if (p < end && *p == '[') {
        p++;
        j_skip_ws(&p, end);
        if (p < end && *p == ']') { p++; }
        else {
          while (p < end) {
            j_skip_ws(&p, end);
            if (*p != '{') break;
            p++;
            int32_t id = -1;
            char content[256] = {0};
            size_t clen = 0;
            while (p < end) {
              j_skip_ws(&p, end);
              if (*p == '}') { p++; break; }
              char fk[64];
              if (j_parse_str(&p, end, fk, sizeof(fk), NULL) != 0) break;
              j_skip_ws(&p, end);
              if (*p == ':') p++;
              if (strcmp(fk, "id") == 0) j_parse_int(&p, end, &id);
              else if (strcmp(fk, "content") == 0) j_parse_str(&p, end, content, sizeof(content), &clen);
              else j_skip_val(&p, end);
              j_skip_ws(&p, end);
              if (p < end && *p == ',') p++;
            }
            if (id >= 0 && clen > 0) {
              if (strcmp(content, "<|semantic:0|>") == 0) tok->semantic_start_id = id;
              if (strcmp(content, "<|im_end|>") == 0) tok->im_end_id = id;
              // Store non-semantic added tokens for fast text matching (semantic tokens are 4096 audio codes)
              if (strncmp(content, "<|semantic:", 11) != 0) {
                if (tok->n_added >= tok->cap_added) {
                  tok->cap_added = tok->cap_added ? tok->cap_added * 2 : 128;
                  tok->added = (AddedTok *)realloc(tok->added, (size_t)tok->cap_added * sizeof(AddedTok));
                }
                AddedTok *at = &tok->added[tok->n_added++];
                at->content = strdup(content);
                at->len = clen;
                at->id = id;
              }
              uint32_t off = arena_add(&tok->arena, content, clen);
              hm_put(&tok->vocab, &tok->arena, off, clen, id);
            }
            j_skip_ws(&p, end);
            if (p < end && *p == ',') { p++; continue; }
            if (p < end && *p == ']') { p++; break; }
            break;
          }
        }
      }
    } else if (strcmp(kbuf, "model") == 0) {
      j_skip_ws(&p, end);
      if (p < end && *p == '{') {
        p++;
        while (p < end) {
          j_skip_ws(&p, end);
          if (*p == '}') { p++; break; }
          char mk[64];
          if (j_parse_str(&p, end, mk, sizeof(mk), NULL) != 0) break;
          j_skip_ws(&p, end);
          if (*p == ':') p++;
          if (strcmp(mk, "vocab") == 0) {
            j_skip_ws(&p, end);
            if (*p == '{') {
              p++;
              while (p < end) {
                j_skip_ws(&p, end);
                if (*p == '}') { p++; break; }
                size_t tlen = 0;
                if (j_parse_str(&p, end, s1, sizeof(s1), &tlen) != 0) break;
                j_skip_ws(&p, end);
                if (*p == ':') p++;
                int32_t id = -1;
                if (j_parse_int(&p, end, &id) != 0) break;
                uint32_t off = arena_add(&tok->arena, s1, tlen);
                hm_put(&tok->vocab, &tok->arena, off, tlen, id);
                j_skip_ws(&p, end);
                if (p < end && *p == ',') p++;
              }
            }
          } else if (strcmp(mk, "merges") == 0) {
            j_skip_ws(&p, end);
            if (*p == '[') {
              p++;
              int32_t rank = 0;
              while (p < end) {
                j_skip_ws(&p, end);
                if (*p == ']') { p++; break; }
                size_t l1 = 0, l2 = 0;
                if (*p == '[') {
                  // HF tokenizers >= 0.20 format: ["a", "b"]
                  p++;
                  if (j_parse_str(&p, end, s1, sizeof(s1), &l1) != 0) break;
                  j_skip_ws(&p, end);
                  if (p < end && *p == ',') p++;
                  if (j_parse_str(&p, end, s2, sizeof(s2), &l2) != 0) break;
                  j_skip_ws(&p, end);
                  if (p < end && *p == ']') p++;
                } else if (*p == '"') {
                  // Legacy format: "a b"
                  size_t mlen = 0;
                  if (j_parse_str(&p, end, pair_buf, sizeof(pair_buf), &mlen) != 0) break;
                  char *sp = (char *)memchr(pair_buf, ' ', mlen);
                  if (sp) {
                    l1 = (size_t)(sp - pair_buf);
                    l2 = mlen - l1 - 1;
                    memcpy(s1, pair_buf, l1);
                    memcpy(s2, sp + 1, l2);
                  }
                } else {
                  j_skip_val(&p, end);
                }
                if (l1 > 0 && l2 > 0 && l1 + l2 + 1 < sizeof(pair_buf)) {
                  memcpy(pair_buf, s1, l1);
                  pair_buf[l1] = '\x01';
                  memcpy(pair_buf + l1 + 1, s2, l2);
                  size_t plen = l1 + l2 + 1;
                  uint32_t off = arena_add(&tok->arena, pair_buf, plen);
                  hm_put(&tok->merges, &tok->arena, off, plen, rank++);
                }
                j_skip_ws(&p, end);
                if (p < end && *p == ',') p++;
              }
            }
          } else {
            j_skip_val(&p, end);
          }
          j_skip_ws(&p, end);
          if (p < end && *p == ',') p++;
        }
      }
    } else {
      j_skip_val(&p, end);
    }
    j_skip_ws(&p, end);
    if (p < end && *p == ',') p++;
  }

  // Drop tokenizer.json file pages immediately
  madvise(base, fsize, MADV_DONTNEED);
  munmap(base, fsize);

  if (tok->n_added > 1) {
    qsort(tok->added, (size_t)tok->n_added, sizeof(AddedTok), added_tok_cmp_desc);
  }
  return (tok->vocab.count > 0) ? 0 : -1;
}

static void bpe_free(BpeTokenizer *tok) {
  free(tok->arena.buf);
  hm_free(&tok->vocab);
  hm_free(&tok->merges);
  for (int i = 0; i < tok->n_added; ++i) free(tok->added[i].content);
  free(tok->added);
  memset(tok, 0, sizeof(*tok));
}

static int utf8_char_len(unsigned char c) {
  if (c < 0x80) return 1;
  if ((c & 0xE0) == 0xC0) return 2;
  if ((c & 0xF0) == 0xE0) return 3;
  if ((c & 0xF8) == 0xF0) return 4;
  return 1;
}

static int is_letter_at(const char *s, size_t pos, size_t len) {
  unsigned char c = (unsigned char)s[pos];
  if (c < 0x80) return isalpha(c) != 0;
  // Treat multi-byte UTF-8 letters/CJK as letters (exclude common UTF-8 punctuation U+2000..U+206F, U+3000..U+303F)
  if (c == 0xE2 && pos + 2 < len && (unsigned char)s[pos + 1] == 0x80) return 0;
  if (c == 0xE3 && pos + 2 < len && (unsigned char)s[pos + 1] == 0x80) return 0;
  return 1;
}

static int is_digit_at(const char *s, size_t pos) {
  unsigned char c = (unsigned char)s[pos];
  return (c >= '0' && c <= '9');
}

static int is_ws_at(const char *s, size_t pos) {
  unsigned char c = (unsigned char)s[pos];
  return (c == ' ' || c == '\t' || c == '\r' || c == '\n' || c == '\v' || c == '\f');
}

static int match_contraction(const char *s, size_t pos, size_t len) {
  if (pos + 1 >= len || s[pos] != '\'') return 0;
  char c1 = (char)tolower((unsigned char)s[pos + 1]);
  if (c1 == 's' || c1 == 't' || c1 == 'm' || c1 == 'd') return 2;
  if (pos + 2 < len) {
    char c2 = (char)tolower((unsigned char)s[pos + 2]);
    if ((c1 == 'r' && c2 == 'e') || (c1 == 'v' && c2 == 'e') || (c1 == 'l' && c2 == 'l')) return 3;
  }
  return 0;
}

static void bpe_encode_chunk(const BpeTokenizer *tok, const char *chunk, size_t clen,
                             int32_t **ids, int *n_ids, int *cap_ids) {
  if (clen == 0) return;

  // Map raw bytes -> initial GPT-2 ByteLevel UTF-8 symbols
  int n_syms = (int)clen;
  char **syms = (char **)malloc((size_t)n_syms * sizeof(char *));
  size_t *slens = (size_t *)malloc((size_t)n_syms * sizeof(size_t));
  for (int i = 0; i < n_syms; ++i) {
    uint8_t b = (uint8_t)chunk[i];
    slens[i] = tok->byte_utf8_len[b];
    syms[i] = (char *)malloc(slens[i] + 1);
    memcpy(syms[i], tok->byte_utf8[b], slens[i] + 1);
  }

  // Standard greedy minimum-rank BPE merge loop
  char pair_buf[1040];
  while (n_syms >= 2) {
    int32_t best_rank = INT32_MAX;
    int best_i = -1;
    for (int i = 0; i + 1 < n_syms; ++i) {
      size_t l1 = slens[i], l2 = slens[i + 1];
      if (l1 + l2 + 1 >= sizeof(pair_buf)) continue;
      memcpy(pair_buf, syms[i], l1);
      pair_buf[l1] = '\x01';
      memcpy(pair_buf + l1 + 1, syms[i + 1], l2);
      int32_t r = hm_get(&tok->merges, &tok->arena, pair_buf, l1 + l2 + 1);
      if (r >= 0 && r < best_rank) {
        best_rank = r;
        best_i = i;
      }
    }
    if (best_i < 0) break;

    // Merge all occurrences of the winning pair (left-to-right)
    size_t target_l1 = slens[best_i];
    size_t target_l2 = slens[best_i + 1];
    char *t1 = strdup(syms[best_i]);
    char *t2 = strdup(syms[best_i + 1]);

    int out_i = 0;
    for (int i = 0; i < n_syms; ) {
      if (i + 1 < n_syms && slens[i] == target_l1 && slens[i + 1] == target_l2 &&
          memcmp(syms[i], t1, target_l1) == 0 && memcmp(syms[i + 1], t2, target_l2) == 0) {
        size_t ml = target_l1 + target_l2;
        char *merged = (char *)malloc(ml + 1);
        memcpy(merged, syms[i], target_l1);
        memcpy(merged + target_l1, syms[i + 1], target_l2);
        merged[ml] = '\0';
        free(syms[i]);
        free(syms[i + 1]);
        syms[out_i] = merged;
        slens[out_i] = ml;
        out_i++;
        i += 2;
      } else {
        syms[out_i] = syms[i];
        slens[out_i] = slens[i];
        out_i++;
        i++;
      }
    }
    free(t1);
    free(t2);
    n_syms = out_i;
  }

  for (int i = 0; i < n_syms; ++i) {
    int32_t id = hm_get(&tok->vocab, &tok->arena, syms[i], slens[i]);
    if (id >= 0) {
      if (*n_ids >= *cap_ids) {
        *cap_ids = (*cap_ids) ? (*cap_ids * 2) : 256;
        *ids = (int32_t *)realloc(*ids, (size_t)(*cap_ids) * sizeof(int32_t));
      }
      (*ids)[(*n_ids)++] = id;
    } else {
      fprintf(stderr, "[fish-s2-cli] Warning: OOV symbol during BPE encode\n");
    }
    free(syms[i]);
  }
  free(syms);
  free(slens);
}

static void bpe_encode_plain(const BpeTokenizer *tok, const char *s, size_t len,
                             int32_t **ids, int *n_ids, int *cap_ids) {
  size_t pos = 0;
  while (pos < len) {
    // 1. Contractions
    int cl = match_contraction(s, pos, len);
    if (cl > 0) {
      bpe_encode_chunk(tok, s + pos, (size_t)cl, ids, n_ids, cap_ids);
      pos += (size_t)cl;
      continue;
    }
    // 2. Optional non-\r\n-letter-digit prefix + 1+ letters
    if (is_letter_at(s, pos, len)) {
      size_t p = pos;
      while (p < len && is_letter_at(s, p, len)) p += (size_t)utf8_char_len((unsigned char)s[p]);
      bpe_encode_chunk(tok, s + pos, p - pos, ids, n_ids, cap_ids);
      pos = p;
      continue;
    }
    if (s[pos] != '\r' && s[pos] != '\n' && !is_digit_at(s, pos)) {
      int step = utf8_char_len((unsigned char)s[pos]);
      if (pos + (size_t)step < len && is_letter_at(s, pos + (size_t)step, len)) {
        size_t p = pos + (size_t)step;
        while (p < len && is_letter_at(s, p, len)) p += (size_t)utf8_char_len((unsigned char)s[p]);
        bpe_encode_chunk(tok, s + pos, p - pos, ids, n_ids, cap_ids);
        pos = p;
        continue;
      }
    }
    // 3. Single ASCII digit (Qwen2/3 splits digits individually)
    if (is_digit_at(s, pos)) {
      bpe_encode_chunk(tok, s + pos, 1, ids, n_ids, cap_ids);
      pos += 1;
      continue;
    }
    // 4. Optional single space + 1+ punctuation/symbols + trailing [\r\n]*
    {
      size_t p = pos;
      if (s[p] == ' ' && p + 1 < len && !is_ws_at(s, p + 1) &&
          !is_letter_at(s, p + 1, len) && !is_digit_at(s, p + 1)) {
        p++;
      }
      if (p < len && !is_ws_at(s, p) && !is_letter_at(s, p, len) && !is_digit_at(s, p)) {
        while (p < len && !is_ws_at(s, p) && !is_letter_at(s, p, len) && !is_digit_at(s, p)) {
          p += (size_t)utf8_char_len((unsigned char)s[p]);
        }
        while (p < len && (s[p] == '\r' || s[p] == '\n')) p++;
        bpe_encode_chunk(tok, s + pos, p - pos, ids, n_ids, cap_ids);
        pos = p;
        continue;
      }
    }
    // 5. Whitespace runs (newline-terminated or trailing)
    {
      size_t p = pos;
      size_t last_nl = (size_t)-1;
      while (p < len && is_ws_at(s, p)) {
        if (s[p] == '\r' || s[p] == '\n') last_nl = p;
        p++;
      }
      if (p == pos) p++;
      if (last_nl != (size_t)-1) {
        size_t end_nl = last_nl + 1;
        bpe_encode_chunk(tok, s + pos, end_nl - pos, ids, n_ids, cap_ids);
        pos = end_nl;
      } else if (p < len && p - pos > 1) {
        // \s+(?!\S): leave last space to attach to next token
        bpe_encode_chunk(tok, s + pos, (p - pos) - 1, ids, n_ids, cap_ids);
        pos = p - 1;
      } else {
        bpe_encode_chunk(tok, s + pos, p - pos, ids, n_ids, cap_ids);
        pos = p;
      }
    }
  }
}

static void bpe_encode(const BpeTokenizer *tok, const char *text,
                       int32_t **ids, int *n_ids, int *cap_ids) {
  size_t len = strlen(text);
  size_t pos = 0;
  size_t plain_start = 0;
  while (pos < len) {
    int matched = -1;
    if (text[pos] == '<') {
      for (int i = 0; i < tok->n_added; ++i) {
        if (pos + tok->added[i].len <= len &&
            memcmp(text + pos, tok->added[i].content, tok->added[i].len) == 0) {
          matched = i;
          break;
        }
      }
    }
    if (matched >= 0) {
      if (pos > plain_start) {
        bpe_encode_plain(tok, text + plain_start, pos - plain_start, ids, n_ids, cap_ids);
      }
      if (*n_ids >= *cap_ids) {
        *cap_ids = (*cap_ids) ? (*cap_ids * 2) : 256;
        *ids = (int32_t *)realloc(*ids, (size_t)(*cap_ids) * sizeof(int32_t));
      }
      (*ids)[(*n_ids)++] = tok->added[matched].id;
      pos += tok->added[matched].len;
      plain_start = pos;
    } else {
      pos++;
    }
  }
  if (len > plain_start) {
    bpe_encode_plain(tok, text + plain_start, len - plain_start, ids, n_ids, cap_ids);
  }
}

// ============================================================================
// Fish S2 Pro (drama3) Prompt Builder -> FS2P [11, T] Binary
// ============================================================================

typedef struct {
  int32_t *rows[FS2_NUM_CODEBOOKS + 1];
  int      len;
  int      cap;
} PromptMatrix;

static void pm_reserve(PromptMatrix *pm, int extra) {
  if (pm->len + extra <= pm->cap) return;
  int ncap = pm->cap ? pm->cap * 2 : 512;
  while (ncap < pm->len + extra) ncap *= 2;
  for (int r = 0; r <= FS2_NUM_CODEBOOKS; ++r) {
    pm->rows[r] = (int32_t *)realloc(pm->rows[r], (size_t)ncap * sizeof(int32_t));
  }
  pm->cap = ncap;
}

static void pm_append_text_segment(PromptMatrix *pm, const BpeTokenizer *tok, const char *seg) {
  int32_t *ids = NULL;
  int n = 0, cap = 0;
  bpe_encode(tok, seg, &ids, &n, &cap);
  pm_reserve(pm, n);
  for (int i = 0; i < n; ++i) {
    pm->rows[0][pm->len + i] = ids[i];
    for (int r = 1; r <= FS2_NUM_CODEBOOKS; ++r) pm->rows[r][pm->len + i] = 0;
  }
  pm->len += n;
  free(ids);
}

static void pm_append_codes(PromptMatrix *pm, const uint32_t *codes_10xT, int T_ref,
                            int32_t semantic_start_id) {
  pm_reserve(pm, T_ref);
  for (int t = 0; t < T_ref; ++t) {
    pm->rows[0][pm->len + t] = semantic_start_id + (int32_t)codes_10xT[t];
    for (int cb = 0; cb < FS2_NUM_CODEBOOKS; ++cb) {
      pm->rows[cb + 1][pm->len + t] = (int32_t)codes_10xT[(size_t)cb * T_ref + t];
    }
  }
  pm->len += T_ref;
}

static int pm_write_fs2p(const PromptMatrix *pm, const char *path) {
  FILE *f = fopen(path, "wb");
  if (!f) {
    fprintf(stderr, "[fish-s2-cli] Cannot write FS2P prompt %s: %s\n", path, strerror(errno));
    return -1;
  }
  uint32_t hdr[4] = {FS2_PROMPT_MAGIC, 1u, (uint32_t)(FS2_NUM_CODEBOOKS + 1), (uint32_t)pm->len};
  int ok = (fwrite(hdr, sizeof(uint32_t), 4, f) == 4);
  for (int r = 0; r <= FS2_NUM_CODEBOOKS && ok; ++r) {
    ok = (fwrite(pm->rows[r], sizeof(int32_t), (size_t)pm->len, f) == (size_t)pm->len);
  }
  fclose(f);
  return ok ? 0 : -1;
}

static void pm_free(PromptMatrix *pm) {
  for (int r = 0; r <= FS2_NUM_CODEBOOKS; ++r) free(pm->rows[r]);
  memset(pm, 0, sizeof(*pm));
}

static int has_speaker_prefix(const char *s) {
  while (*s == ' ' || *s == '\t' || *s == '\r' || *s == '\n') s++;
  return strncmp(s, "<|speaker:", 10) == 0;
}

static int load_raw_or_fs2c_codes(const char *path, uint32_t **out_codes, int *out_T) {
  FILE *f = fopen(path, "rb");
  if (!f) {
    fprintf(stderr, "[fish-s2-cli] Cannot open ref codes %s: %s\n", path, strerror(errno));
    return -1;
  }
  fseek(f, 0, SEEK_END);
  long fsz = ftell(f);
  rewind(f);
  if (fsz < 40) { fclose(f); return -1; }

  uint32_t m32 = 0;
  if (fread(&m32, 4, 1, f) != 1) { fclose(f); return -1; }
  if (m32 == 0x43325346u) { // "FS2C"
    uint32_t hdr[3];
    if (fread(hdr, 4, 3, f) != 3 || hdr[0] != FS2_NUM_CODEBOOKS) { fclose(f); return -1; }
    int T = (int)hdr[1];
    uint32_t *buf = (uint32_t *)malloc((size_t)FS2_NUM_CODEBOOKS * T * sizeof(uint32_t));
    if (fread(buf, 4, (size_t)FS2_NUM_CODEBOOKS * T, f) != (size_t)FS2_NUM_CODEBOOKS * T) {
      free(buf); fclose(f); return -1;
    }
    fclose(f);
    *out_codes = buf;
    *out_T = T;
    return 0;
  }
  rewind(f);
  if (fsz % (FS2_NUM_CODEBOOKS * 4) != 0) { fclose(f); return -1; }
  int T = (int)(fsz / (FS2_NUM_CODEBOOKS * 4));
  uint32_t *buf = (uint32_t *)malloc((size_t)fsz);
  if (fread(buf, 4, (size_t)FS2_NUM_CODEBOOKS * T, f) != (size_t)FS2_NUM_CODEBOOKS * T) {
    free(buf); fclose(f); return -1;
  }
  fclose(f);
  *out_codes = buf;
  *out_T = T;
  return 0;
}

// ============================================================================
// Subprocess Runner (fork + execv + waitpid, zero shell injection)
// ============================================================================

static int run_subprocess(char *const argv[]) {
  fprintf(stderr, "[fish-s2-cli] exec:");
  for (int i = 0; argv[i]; ++i) fprintf(stderr, " %s", argv[i]);
  fprintf(stderr, "\n");

  pid_t pid = fork();
  if (pid < 0) {
    fprintf(stderr, "[fish-s2-cli] fork failed: %s\n", strerror(errno));
    return -1;
  }
  if (pid == 0) {
    execv(argv[0], argv);
    fprintf(stderr, "[fish-s2-cli] execv(%s) failed: %s\n", argv[0], strerror(errno));
    _exit(127);
  }
  int status = 0;
  while (waitpid(pid, &status, 0) < 0) {
    if (errno == EINTR) continue;
    return -1;
  }
  if (WIFEXITED(status)) return WEXITSTATUS(status);
  return 1;
}

static void resolve_sibling_bin(const char *self_dir, const char *name, char *out, size_t cap) {
  size_t nlen = strlen(name);
  int max_dir = (cap > nlen + 2) ? (int)(cap - nlen - 2) : 0;
  snprintf(out, cap, "%.*s/%s", max_dir, self_dir, name);
}

static char *read_text_file(const char *path) {
  FILE *f = fopen(path, "rb");
  if (!f) {
    fprintf(stderr, "[fish-s2-cli] Cannot open text file %s: %s\n", path, strerror(errno));
    return NULL;
  }
  fseek(f, 0, SEEK_END);
  long sz = ftell(f);
  rewind(f);
  char *buf = (char *)malloc((size_t)sz + 1);
  if (!buf) { fclose(f); return NULL; }
  size_t rd = fread(buf, 1, (size_t)sz, f);
  buf[rd] = '\0';
  fclose(f);
  while (rd > 0 && (buf[rd - 1] == '\n' || buf[rd - 1] == '\r')) buf[--rd] = '\0';
  return buf;
}

static void print_usage(const char *prog) {
  fprintf(stderr,
          "Fish Audio S2 Pro Standalone Headless CUDA CLI (zero Python / PyTorch)\n"
          "Usage:\n"
          "  TTS from text:\n"
          "    %s --text \"Hello world.\" --out out.wav [--ref-audio ref.wav --ref-text \"...\"]\n"
          "  TTS from pre-tokenized prompt:\n"
          "    %s --prompt-tokens prompt.fs2p --out out.wav [--ref-codes ref.bin]\n"
          "  Vocode codes -> WAV only:\n"
          "    %s --codes gen_codes.bin --out out.wav\n"
          "  Encode WAV -> codes only:\n"
          "    %s --encode ref.wav --out-codes ref_codes.bin\n"
          "  Tokenize text -> FS2P only (CPU):\n"
          "    %s --text \"Hello world.\" --tokenize-only prompt.fs2p\n"
          "  Self-test DAC (+ optional AR bench):\n"
          "    %s --self-test [--out test.wav]\n\n"
          "Options:\n"
          "  --model-dir <dir>       HF Fish S2 Pro dir (default: $FISH_S2_MODEL_DIR or ./fish-s2-pro)\n"
          "  --codec <path>          Folded DAC safetensors (default: <bin_dir>/codec_folded.safetensors)\n"
          "  --ar-bin <path>         Path to fish_s2_ar binary (default: <bin_dir>/fish_s2_ar)\n"
          "  --dac-bin <path>        Path to fish_s2_dac binary (default: <bin_dir>/fish_s2_dac)\n"
          "  --work-dir <dir>        Scratch dir for intermediate files (default: <bin_dir>, NEVER /tmp)\n"
          "  --text <str>            Input text to synthesize\n"
          "  --text-file <path>      Read input text from file\n"
          "  --ref-audio <wav>       Reference WAV for zero-shot voice cloning\n"
          "  --ref-text <str>        Reference transcript (required with --ref-audio / --ref-codes)\n"
          "  --ref-codes <bin>       Pre-encoded reference codes [10, T_ref]\n"
          "  --prompt-tokens <bin>   Pre-tokenized FS2P [11, T] or raw int32[T] prompt\n"
          "  --codes <bin|npy>       Decode existing codes directly via fish_s2_dac\n"
          "  --encode <wav>          Encode WAV to codes directly via fish_s2_dac\n"
          "  --out <wav>             Output 44.1 kHz 16-bit PCM WAV path\n"
          "  --out-codes <bin>       Save generated/encoded [10, T] codes binary\n"
          "  --tokenize-only <fs2p>  Tokenize prompt to FS2P and exit\n"
          "  --max-steps <N>         Max AR audio frames (default: 1024; 21.53 frames/sec)\n"
          "  --max-seq-len <N>       AR KV cache capacity (default: 4096)\n"
          "  --temp <f>              Sampling temperature (default: 0.7)\n"
          "  --top-p <f>             Nucleus top-p (default: 0.7)\n"
          "  --top-k <N>             Top-k cutoff (default: 30)\n"
          "  --rep-penalty <f>       RAS repetition penalty (default: 1.2)\n"
          "  --seed <u64>            PRNG seed (default: 42)\n"
          "  --greedy                Deterministic argmax decoding\n"
          "  --exact                 Exact BF16/FP32 oracle mode for AR and DAC\n"
          "  --full-lm-head          Force full 155,776-row LM head on every AR step\n"
          "  --keep-intermediates    Keep intermediate prompt.fs2p / codes.bin in work-dir\n",
          prog, prog, prog, prog, prog, prog);
}

int main(int argc, char **argv) {
  // Resolve directory containing this binary
  char self_exe[PATH_MAX] = {0};
  char self_dir[PATH_MAX] = "/var/tmp/fish-s2-cuda-build";
  ssize_t nexe = readlink("/proc/self/exe", self_exe, sizeof(self_exe) - 1);
  if (nexe > 0) {
    self_exe[nexe] = '\0';
    char *d = dirname(self_exe);
    snprintf(self_dir, sizeof(self_dir), "%s", d);
  }
  const char *env_bdir = getenv("FISH_S2_BUILD_DIR");
  if (env_bdir && env_bdir[0]) snprintf(self_dir, sizeof(self_dir), "%s", env_bdir);

  char ar_bin_default[PATH_MAX], dac_bin_default[PATH_MAX], codec_default[PATH_MAX];
  resolve_sibling_bin(self_dir, "fish_s2_ar", ar_bin_default, sizeof(ar_bin_default));
  resolve_sibling_bin(self_dir, "fish_s2_dac", dac_bin_default, sizeof(dac_bin_default));
  resolve_sibling_bin(self_dir, "codec_folded.safetensors", codec_default, sizeof(codec_default));

  const char *env_mdir = getenv("FISH_S2_MODEL_DIR");
  const char *model_dir = (env_mdir && env_mdir[0]) ? env_mdir : "./fish-s2-pro";
  const char *codec_path = codec_default;
  const char *ar_bin = ar_bin_default;
  const char *dac_bin = dac_bin_default;
  const char *work_dir = self_dir;

  const char *text = NULL;
  const char *text_file = NULL;
  const char *ref_audio = NULL;
  const char *ref_text = NULL;
  const char *ref_codes_path = NULL;
  const char *prompt_tokens_path = NULL;
  const char *codes_in_path = NULL;
  const char *encode_wav_path = NULL;
  const char *out_wav_path = NULL;
  const char *out_codes_path = NULL;
  const char *tokenize_only_path = NULL;

  const char *max_steps = NULL;
  const char *max_seq_len = NULL;
  const char *temp = NULL;
  const char *top_p = NULL;
  const char *top_k = NULL;
  const char *rep_penalty = NULL;
  const char *seed = NULL;
  int greedy = 0;
  int exact = 0;
  int full_lm_head = 0;
  int self_test = 0;
  int keep_inter = 0;

  for (int i = 1; i < argc; ++i) {
    if (!strcmp(argv[i], "--model-dir") && i + 1 < argc) model_dir = argv[++i];
    else if (!strcmp(argv[i], "--codec") && i + 1 < argc) codec_path = argv[++i];
    else if (!strcmp(argv[i], "--ar-bin") && i + 1 < argc) ar_bin = argv[++i];
    else if (!strcmp(argv[i], "--dac-bin") && i + 1 < argc) dac_bin = argv[++i];
    else if (!strcmp(argv[i], "--work-dir") && i + 1 < argc) work_dir = argv[++i];
    else if (!strcmp(argv[i], "--text") && i + 1 < argc) text = argv[++i];
    else if (!strcmp(argv[i], "--text-file") && i + 1 < argc) text_file = argv[++i];
    else if (!strcmp(argv[i], "--ref-audio") && i + 1 < argc) ref_audio = argv[++i];
    else if (!strcmp(argv[i], "--ref-text") && i + 1 < argc) ref_text = argv[++i];
    else if (!strcmp(argv[i], "--ref-codes") && i + 1 < argc) ref_codes_path = argv[++i];
    else if (!strcmp(argv[i], "--prompt-tokens") && i + 1 < argc) prompt_tokens_path = argv[++i];
    else if (!strcmp(argv[i], "--codes") && i + 1 < argc) codes_in_path = argv[++i];
    else if (!strcmp(argv[i], "--encode") && i + 1 < argc) encode_wav_path = argv[++i];
    else if (!strcmp(argv[i], "--out") && i + 1 < argc) out_wav_path = argv[++i];
    else if (!strcmp(argv[i], "--out-codes") && i + 1 < argc) out_codes_path = argv[++i];
    else if (!strcmp(argv[i], "--tokenize-only") && i + 1 < argc) tokenize_only_path = argv[++i];
    else if (!strcmp(argv[i], "--max-steps") && i + 1 < argc) max_steps = argv[++i];
    else if (!strcmp(argv[i], "--max-seq-len") && i + 1 < argc) max_seq_len = argv[++i];
    else if (!strcmp(argv[i], "--temp") && i + 1 < argc) temp = argv[++i];
    else if (!strcmp(argv[i], "--top-p") && i + 1 < argc) top_p = argv[++i];
    else if (!strcmp(argv[i], "--top-k") && i + 1 < argc) top_k = argv[++i];
    else if (!strcmp(argv[i], "--rep-penalty") && i + 1 < argc) rep_penalty = argv[++i];
    else if (!strcmp(argv[i], "--seed") && i + 1 < argc) seed = argv[++i];
    else if (!strcmp(argv[i], "--greedy")) greedy = 1;
    else if (!strcmp(argv[i], "--exact")) exact = 1;
    else if (!strcmp(argv[i], "--full-lm-head")) full_lm_head = 1;
    else if (!strcmp(argv[i], "--self-test")) self_test = 1;
    else if (!strcmp(argv[i], "--keep-intermediates")) keep_inter = 1;
    else if (!strcmp(argv[i], "-h") || !strcmp(argv[i], "--help")) { print_usage(argv[0]); return 0; }
    else {
      fprintf(stderr, "[fish-s2-cli] Unknown argument: %s\n", argv[i]);
      print_usage(argv[0]);
      return 1;
    }
  }

  double t_total0 = now_ms();

  // Mode 1: --self-test
  if (self_test) {
    char *dac_argv[16];
    int k = 0;
    dac_argv[k++] = (char *)dac_bin;
    dac_argv[k++] = (char *)"--codec";
    dac_argv[k++] = (char *)codec_path;
    dac_argv[k++] = (char *)"--self-test";
    if (exact) dac_argv[k++] = (char *)"--exact";
    if (out_wav_path) { dac_argv[k++] = (char *)"--out"; dac_argv[k++] = (char *)out_wav_path; }
    dac_argv[k] = NULL;
    return run_subprocess(dac_argv);
  }

  // Mode 2: Encode-only passthrough
  if (encode_wav_path) {
    if (!out_codes_path) {
      fprintf(stderr, "[fish-s2-cli] --encode requires --out-codes <path>\n");
      return 1;
    }
    char *dac_argv[16];
    int k = 0;
    dac_argv[k++] = (char *)dac_bin;
    dac_argv[k++] = (char *)"--codec";
    dac_argv[k++] = (char *)codec_path;
    dac_argv[k++] = (char *)"--encode";
    dac_argv[k++] = (char *)encode_wav_path;
    dac_argv[k++] = (char *)"--out-codes";
    dac_argv[k++] = (char *)out_codes_path;
    if (exact) dac_argv[k++] = (char *)"--exact";
    dac_argv[k] = NULL;
    return run_subprocess(dac_argv);
  }

  // Mode 3: Decode-only passthrough
  if (codes_in_path) {
    if (!out_wav_path) {
      fprintf(stderr, "[fish-s2-cli] --codes requires --out <out.wav>\n");
      return 1;
    }
    char *dac_argv[16];
    int k = 0;
    dac_argv[k++] = (char *)dac_bin;
    dac_argv[k++] = (char *)"--codec";
    dac_argv[k++] = (char *)codec_path;
    dac_argv[k++] = (char *)"--codes";
    dac_argv[k++] = (char *)codes_in_path;
    dac_argv[k++] = (char *)"--out";
    dac_argv[k++] = (char *)out_wav_path;
    if (exact) dac_argv[k++] = (char *)"--exact";
    dac_argv[k] = NULL;
    return run_subprocess(dac_argv);
  }

  char *loaded_text = NULL;
  if (text_file && !text) {
    loaded_text = read_text_file(text_file);
    if (!loaded_text) return 1;
    text = loaded_text;
  }

  if (!text && !prompt_tokens_path) {
    print_usage(argv[0]);
    free(loaded_text);
    return 1;
  }

  // Guard: never write intermediates to /tmp (tmpfs)
  if (strncmp(work_dir, "/tmp", 4) == 0 && (work_dir[4] == '\0' || work_dir[4] == '/')) {
    fprintf(stderr, "[fish-s2-cli] Refusing --work-dir inside /tmp (RAM tmpfs); use /var/tmp/fish-s2-cuda-build\n");
    free(loaded_text);
    return 1;
  }

  pid_t mypid = getpid();
  char tmp_ref_codes[PATH_MAX] = {0};
  char tmp_prompt[PATH_MAX] = {0};
  char tmp_gen_codes[PATH_MAX] = {0};
  int created_ref_codes = 0, created_prompt = 0, created_gen_codes = 0;

  // Step A: If --ref-audio provided without --ref-codes, encode reference audio via fish_s2_dac
  const char *effective_ref_codes = ref_codes_path;
  if (ref_audio && !effective_ref_codes) {
    if (snprintf(tmp_ref_codes, sizeof(tmp_ref_codes), "%s/.fs2_ref_%d.codes.bin",
                 work_dir, (int)mypid) >= (int)sizeof(tmp_ref_codes)) {
      fprintf(stderr, "[fish-s2-cli] work-dir path too long\n");
      free(loaded_text);
      return 1;
    }
    char *enc_argv[16];
    int k = 0;
    enc_argv[k++] = (char *)dac_bin;
    enc_argv[k++] = (char *)"--codec";
    enc_argv[k++] = (char *)codec_path;
    enc_argv[k++] = (char *)"--encode";
    enc_argv[k++] = (char *)ref_audio;
    enc_argv[k++] = (char *)"--out-codes";
    enc_argv[k++] = tmp_ref_codes;
    if (exact) enc_argv[k++] = (char *)"--exact";
    enc_argv[k] = NULL;
    int rc = run_subprocess(enc_argv);
    if (rc != 0) { free(loaded_text); return rc; }
    effective_ref_codes = tmp_ref_codes;
    created_ref_codes = 1;
  }

  // Step B: If --text provided, build exact Fish S2 Pro (drama3) FS2P [11, T] prompt in pure C
  const char *effective_prompt = prompt_tokens_path;
  if (text && !effective_prompt) {
    char tok_path[PATH_MAX];
    if (snprintf(tok_path, sizeof(tok_path), "%s/tokenizer.json", model_dir) >= (int)sizeof(tok_path)) {
      fprintf(stderr, "[fish-s2-cli] model-dir path too long\n");
      if (created_ref_codes && !keep_inter) unlink(tmp_ref_codes);
      free(loaded_text);
      return 1;
    }
    BpeTokenizer tok;
    double tt0 = now_ms();
    if (bpe_load(&tok, tok_path) != 0) {
      fprintf(stderr, "[fish-s2-cli] Failed to load BPE tokenizer from %s\n", tok_path);
      if (created_ref_codes && !keep_inter) unlink(tmp_ref_codes);
      free(loaded_text);
      return 1;
    }
    fprintf(stderr, "[fish-s2-cli] Loaded C BPE tokenizer (%u vocab, %u merges, %d special) in %.1f ms\n",
            tok.vocab.count, tok.merges.count, tok.n_added, now_ms() - tt0);

    PromptMatrix pm;
    memset(&pm, 0, sizeof(pm));
    pm_append_text_segment(&pm, &tok, "<|im_start|>system\n");

    if (effective_ref_codes) {
      if (!ref_text || !ref_text[0]) {
        fprintf(stderr, "[fish-s2-cli] Reference audio/codes require --ref-text <transcript>\n");
        pm_free(&pm); bpe_free(&tok);
        if (created_ref_codes && !keep_inter) unlink(tmp_ref_codes);
        free(loaded_text);
        return 1;
      }
      uint32_t *rc_buf = NULL;
      int T_ref = 0;
      if (load_raw_or_fs2c_codes(effective_ref_codes, &rc_buf, &T_ref) != 0) {
        pm_free(&pm); bpe_free(&tok);
        if (created_ref_codes && !keep_inter) unlink(tmp_ref_codes);
        free(loaded_text);
        return 1;
      }
      pm_append_text_segment(&pm, &tok, "convert the provided text to speech reference to the following:");
      size_t rlen = strlen(ref_text) + 128;
      char *ref_seg = (char *)malloc(rlen);
      if (has_speaker_prefix(ref_text)) {
        snprintf(ref_seg, rlen, "\n\n[Reference 1]\nText: %s\nSpeech: ", ref_text);
      } else {
        snprintf(ref_seg, rlen, "\n\n[Reference 1]\nText: <|speaker:0|> %s\nSpeech: ", ref_text);
      }
      pm_append_text_segment(&pm, &tok, ref_seg);
      free(ref_seg);
      pm_append_codes(&pm, rc_buf, T_ref, tok.semantic_start_id);
      free(rc_buf);
    } else {
      pm_append_text_segment(&pm, &tok, "convert the provided text to speech");
    }

    pm_append_text_segment(&pm, &tok, "<|im_end|>\n");
    pm_append_text_segment(&pm, &tok, "<|im_start|>user\n");
    if (has_speaker_prefix(text)) {
      pm_append_text_segment(&pm, &tok, text);
    } else {
      size_t ulen = strlen(text) + 32;
      char *u = (char *)malloc(ulen);
      snprintf(u, ulen, "<|speaker:0|> %s", text);
      pm_append_text_segment(&pm, &tok, u);
      free(u);
    }
    pm_append_text_segment(&pm, &tok, "<|im_end|>\n");
    pm_append_text_segment(&pm, &tok, "<|im_start|>assistant\n<|voice|>");

    if (tokenize_only_path) {
      int rc = pm_write_fs2p(&pm, tokenize_only_path);
      fprintf(stderr, "[fish-s2-cli] Wrote FS2P [11, %d] prompt to %s\n", pm.len, tokenize_only_path);
      pm_free(&pm);
      bpe_free(&tok);
      if (created_ref_codes && !keep_inter) unlink(tmp_ref_codes);
      free(loaded_text);
      return rc == 0 ? 0 : 1;
    }

    if (snprintf(tmp_prompt, sizeof(tmp_prompt), "%s/.fs2_prompt_%d.fs2p",
                 work_dir, (int)mypid) >= (int)sizeof(tmp_prompt)) {
      fprintf(stderr, "[fish-s2-cli] work-dir path too long\n");
      pm_free(&pm); bpe_free(&tok);
      if (created_ref_codes && !keep_inter) unlink(tmp_ref_codes);
      free(loaded_text);
      return 1;
    }
    if (pm_write_fs2p(&pm, tmp_prompt) != 0) {
      pm_free(&pm); bpe_free(&tok);
      if (created_ref_codes && !keep_inter) unlink(tmp_ref_codes);
      free(loaded_text);
      return 1;
    }
    fprintf(stderr, "[fish-s2-cli] Built FS2P prompt: [11, %d] rows -> %s\n", pm.len, tmp_prompt);
    pm_free(&pm);
    bpe_free(&tok);
    effective_prompt = tmp_prompt;
    created_prompt = 1;
  }

  // Step C: Spawn fish_s2_ar to generate [10, T_gen] codes
  const char *effective_out_codes = out_codes_path;
  if (!effective_out_codes) {
    if (snprintf(tmp_gen_codes, sizeof(tmp_gen_codes), "%s/.fs2_codes_%d.bin",
                 work_dir, (int)mypid) >= (int)sizeof(tmp_gen_codes)) {
      fprintf(stderr, "[fish-s2-cli] work-dir path too long\n");
      if (created_ref_codes && !keep_inter) unlink(tmp_ref_codes);
      if (created_prompt && !keep_inter) unlink(tmp_prompt);
      free(loaded_text);
      return 1;
    }
    effective_out_codes = tmp_gen_codes;
    created_gen_codes = 1;
  }

  char *ar_argv[48];
  int k = 0;
  ar_argv[k++] = (char *)ar_bin;
  ar_argv[k++] = (char *)"--model-dir";
  ar_argv[k++] = (char *)model_dir;
  ar_argv[k++] = (char *)"--prompt-tokens";
  ar_argv[k++] = (char *)effective_prompt;
  // Pass --ref-codes only when user supplied a raw --prompt-tokens (FS2P already embeds ref codes)
  if (prompt_tokens_path && effective_ref_codes) {
    ar_argv[k++] = (char *)"--ref-codes";
    ar_argv[k++] = (char *)effective_ref_codes;
  }
  ar_argv[k++] = (char *)"--out-codes";
  ar_argv[k++] = (char *)effective_out_codes;
  if (max_steps)    { ar_argv[k++] = (char *)"--max-steps";   ar_argv[k++] = (char *)max_steps; }
  if (max_seq_len)  { ar_argv[k++] = (char *)"--max-seq-len"; ar_argv[k++] = (char *)max_seq_len; }
  if (temp)         { ar_argv[k++] = (char *)"--temp";        ar_argv[k++] = (char *)temp; }
  if (top_p)        { ar_argv[k++] = (char *)"--top-p";       ar_argv[k++] = (char *)top_p; }
  if (top_k)        { ar_argv[k++] = (char *)"--top-k";       ar_argv[k++] = (char *)top_k; }
  if (rep_penalty)  { ar_argv[k++] = (char *)"--rep-penalty"; ar_argv[k++] = (char *)rep_penalty; }
  if (seed)         { ar_argv[k++] = (char *)"--seed";        ar_argv[k++] = (char *)seed; }
  if (greedy)       ar_argv[k++] = (char *)"--greedy";
  if (exact)        ar_argv[k++] = (char *)"--exact";
  if (full_lm_head) ar_argv[k++] = (char *)"--full-lm-head";
  ar_argv[k] = NULL;

  int rc = run_subprocess(ar_argv);
  if (rc != 0) {
    fprintf(stderr, "[fish-s2-cli] fish_s2_ar exited with status %d\n", rc);
    goto cleanup;
  }

  // Step D: Spawn fish_s2_dac to vocode [10, T_gen] -> 44.1 kHz WAV
  if (out_wav_path) {
    char *dac_argv[16];
    int d = 0;
    dac_argv[d++] = (char *)dac_bin;
    dac_argv[d++] = (char *)"--codec";
    dac_argv[d++] = (char *)codec_path;
    dac_argv[d++] = (char *)"--codes";
    dac_argv[d++] = (char *)effective_out_codes;
    dac_argv[d++] = (char *)"--out";
    dac_argv[d++] = (char *)out_wav_path;
    if (exact) dac_argv[d++] = (char *)"--exact";
    dac_argv[d] = NULL;
    rc = run_subprocess(dac_argv);
    if (rc != 0) {
      fprintf(stderr, "[fish-s2-cli] fish_s2_dac exited with status %d\n", rc);
      goto cleanup;
    }
  }

  fprintf(stderr, "[fish-s2-cli] End-to-end synthesis complete in %.1f ms -> %s\n",
          now_ms() - t_total0, out_wav_path ? out_wav_path : effective_out_codes);

cleanup:
  if (!keep_inter) {
    if (created_ref_codes) unlink(tmp_ref_codes);
    if (created_prompt) unlink(tmp_prompt);
    if (created_gen_codes) unlink(tmp_gen_codes);
  }
  free(loaded_text);
  return rc;
}
