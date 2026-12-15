/* The embedded controller file (src/btc-fallback-v1) on the host, against a model of stock's loader: every way the normal load
 * can fail, the good file, a damaged embedded copy, and the status. argv[1] (optional) is the real stock file; without it a
 * made-up file is given the checks' CRC by four free bytes. tests/btc_image_test.py checks the model against stock's code. */
#include "btc-fallback-v1/btc_fallback.h"
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* The three addresses the loader's literals give on stock 1.0.6.11. */
#define BTCFB_TEST_BUFFER 0x39e0b520u
#define BTCFB_TEST_LOADED 0x183e69d4u
#define BTCFB_TEST_STORAGE 0x182502a0u
static unsigned checks;
#define CHECK(x) do { checks++; if (!(x)) { fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__, #x); exit(1); } } while (0)

uint8_t btcfb_file[BTCFB_BYTES] __attribute__((aligned(64)));
static uint8_t good[BTCFB_BYTES + 1], ram[16 + BTCFB_BYTES + 16];
static uint8_t loaded;
static int32_t storage;
static const void *crc_data;
static unsigned crc_calls, traces, hook_calls;
static char lines[4][200];
static bool no_buffer, no_storage;

uint8_t *btcfb_buffer(void) { return no_buffer ? NULL : ram + 16; }
const volatile uint8_t *btcfb_loaded(void) { return &loaded; }
const volatile int32_t *btcfb_storage(void) { return no_storage ? NULL : &storage; }
uint32_t btc_stock_crc32(const void *data, size_t n, uint32_t c) {
  const uint8_t *p = data;
  crc_calls++; crc_data = data;
  while (n--) { c ^= *p++; for (int i = 0; i < 8; i++) c = (c >> 1) ^ (0xedb88320u & (0u - (c & 1u))); }
  return c;
}
int btc_stock_trace(unsigned level, const char *f, ...) {
  va_list a;
  va_start(a, f);
  if (traces < 4) vsnprintf(lines[traces], sizeof lines[0], f, a);
  va_end(a);
  traces++;
  return (int)level;
}

/* Stock's loader, as its code reads (the order of its checks and its error values). */
typedef struct { int nand, open, stat; const uint8_t *data; uint32_t size, fail_at; } File;
static int loader(const File *f, uint8_t **buffer, uint32_t *words) {
  int e = storage = f->nand;
  uint8_t *to = ram + 16;
  static const uint32_t want[4] = BTCFB_TAIL;
  if (!e && !loaded) {
    if (f->open) e = f->open;
    else if (f->stat) e = f->stat;
    else if (f->size != BTCFB_BYTES) e = -22;
    else if (f->fail_at) { memcpy(to, f->data, f->fail_at); e = -5; }
    else {
      memcpy(to, f->data, f->size);
      if (btc_stock_crc32(to, f->size, ~0u) != BTCFB_CRC) e = -74;
      else if (memcmp(to + f->size - 16, want, 16)) e = -22;
      else loaded = 1;
    }
  }
  if (e) {   /* the only way to the hook; the thunk */
    hook_calls++;
    btc_stock_trace(0x12, "BTC firmware load failed: %s, error=%d", "file", e);
    return btcfb_load_failed(e, buffer, words);
  }
  *buffer = to; *words = BTCFB_BYTES / 4;
  return 0;
}
static void reset(void) {
  memset(ram, 0xa5, sizeof ram); memset(lines, 0, sizeof lines);
  loaded = 0; storage = 0; crc_data = NULL; crc_calls = traces = hook_calls = 0; no_buffer = no_storage = false;
  memcpy(btcfb_file, good, sizeof btcfb_file);
}
static bool guards(void) { for (int i = 0; i < 16; i++) if (ram[i] != 0xa5 || ram[16 + BTCFB_BYTES + i] != 0xa5) return false; return true; }
static void falls_back(File f, int error) {
  uint8_t *b = NULL; uint32_t w = 0; char want[40];
  reset();
  CHECK(loader(&f, &b, &w) == 0);
  CHECK(b == ram + 16 && w == 0x26990u && !memcmp(b, good, BTCFB_BYTES) && guards());
  CHECK(hook_calls == 1 && !loaded && btcfb_in_use());
  CHECK(crc_data == ram + 16);   /* the checks ran on the copy, not on the embedded file */
  snprintf(want, sizeof want, "stock error=%d", error);
  CHECK(traces == 2 && strstr(lines[0], "BTC firmware load failed") && strstr(lines[1], "embedded file in use") && strstr(lines[1], want));
}
/* Four bytes at `at` that give the whole buffer the CRC wanted (CRC is linear in them). */
static void force_crc(uint8_t *p, size_t at) {
  memset(p + at, 0, 4);
  uint32_t zero = btc_stock_crc32(p, BTCFB_BYTES, ~0u), need = zero ^ BTCFB_CRC, col[32], bit[32];
  for (int i = 0; i < 32; i++) { p[at + i / 8] = (uint8_t)(1u << (i & 7)); col[i] = btc_stock_crc32(p, BTCFB_BYTES, ~0u) ^ zero; bit[i] = 1u << i; p[at + i / 8] = 0; }
  uint32_t x = 0;   /* Gauss-Jordan: col becomes the identity, bit the inverse */
  for (int b = 0, r = 0; b < 32; b++) {
    int k = r; while (k < 32 && !(col[k] >> b & 1)) k++;
    if (k == 32) continue;
    uint32_t t = col[k]; col[k] = col[r]; col[r] = t; t = bit[k]; bit[k] = bit[r]; bit[r] = t;
    for (int j = 0; j < 32; j++) if (j != r && (col[j] >> b & 1)) { col[j] ^= col[r]; bit[j] ^= bit[r]; }
    r++;
  }
  for (int r = 0; r < 32; r++) if (need & (col[r] & (0u - col[r]))) x ^= bit[r];
  for (int i = 0; i < 4; i++) p[at + i] = (uint8_t)(x >> (8 * i));
}

int main(int argc, char **argv) {
  static const uint32_t tail[4] = BTCFB_TAIL;
  if (argc > 1) {
    FILE *f = fopen(argv[1], "rb");
    CHECK(f && fread(good, 1, sizeof good, f) == BTCFB_BYTES && !fclose(f));
  } else {
    for (uint32_t i = 0; i < BTCFB_BYTES; i++) good[i] = (uint8_t)(i * 31u + (i >> 9));
    memcpy(good + BTCFB_BYTES - 16, tail, 16);
    force_crc(good, 4096);
  }
  CHECK(btc_stock_crc32(good, BTCFB_BYTES, ~0u) == BTCFB_CRC);
  CHECK(!btcfb_check(good, BTCFB_BYTES));
  File ok = {0, 0, 0, good, BTCFB_BYTES, 0}, f;
  uint8_t *b = NULL; uint32_t w = 0;

  /* The good file: nothing of ours runs, stock's one CRC pass is the only one, no line, and the status is clear. */
  reset();
  CHECK(loader(&ok, &b, &w) == 0 && b == ram + 16 && w == 0x26990u);
  CHECK(!hook_calls && !traces && crc_calls == 1 && loaded == 1 && !btcfb_in_use());

  /* The NAND did not start: stock's error comes back, after stock's own line only, and nothing is touched. */
  static const int nand[] = {-19, -5, 1};
  for (unsigned i = 0; i < sizeof nand / sizeof *nand; i++) {
    reset(); b = NULL; w = 7; f = ok; f.nand = nand[i];
    CHECK(loader(&f, &b, &w) == nand[i] && !b && w == 7 && hook_calls == 1 && traces == 1 && !crc_calls && ram[16] == 0xa5);
  }
  reset(); no_storage = true; b = NULL;
  CHECK(btcfb_load_failed(-2, &b, &w) == -2 && !b && !traces && ram[16] == 0xa5);

  /* Every way the file itself can fail, a resource file system that did not mount (no such file) included. */
  f = ok; f.open = -2; falls_back(f, -2);
  f = ok; f.stat = -5; falls_back(f, -5);
  f = ok; f.fail_at = 4096 * 5; falls_back(f, -5);                         /* a read error or a short read, part way */
  static uint8_t other[613996]; memset(other, 0x3c, sizeof other);
  f = ok; f.data = other; f.size = sizeof other; falls_back(f, -22);       /* the size of 1.0.7.22's file */
  f = ok; f.size = BTCFB_BYTES + 1; falls_back(f, -22);
  static uint8_t bad[BTCFB_BYTES]; memcpy(bad, good, sizeof bad); bad[300000] ^= 1;
  f = ok; f.data = bad; falls_back(f, -74);
  memcpy(bad, good, sizeof bad); bad[BTCFB_BYTES - 3] ^= 1; force_crc(bad, 8192);
  f = ok; f.data = bad; falls_back(f, -22);                                /* right CRC, wrong fixed words */

  /* The next start finds a good file again: the status clears by itself. */
  loaded = 0; hook_calls = traces = 0;
  CHECK(loader(&ok, &b, &w) == 0 && !hook_calls && !btcfb_in_use());

  /* A damaged embedded copy: stock's error comes back and the outputs stay as they were. */
  const size_t spots[] = {0, 123456, BTCFB_BYTES - 16, BTCFB_BYTES - 1};
  for (unsigned i = 0; i < sizeof spots / sizeof *spots; i++) {
    reset(); btcfb_file[spots[i]] ^= 0x80; b = NULL; w = 7;
    f = ok; f.open = -2;
    CHECK(loader(&f, &b, &w) == -2 && !b && w == 7 && traces == 2 && strstr(lines[1], "embedded file refused, error=-74"));
  }
  reset(); memcpy(btcfb_file, bad, sizeof btcfb_file); b = NULL; f = ok; f.open = -2;
  CHECK(loader(&f, &b, &w) == -2 && !b && strstr(lines[1], "refused, error=-22"));

  /* No buffer address, no error, missing outputs: nothing is touched. */
  reset(); no_buffer = true; b = NULL;
  CHECK(btcfb_load_failed(-2, &b, &w) == -2 && !b && !traces);
  reset(); CHECK(btcfb_load_failed(0, &b, &w) == 0 && !b && ram[16] == 0xa5);
  CHECK(btcfb_load_failed(-2, NULL, &w) == -2 && btcfb_load_failed(-2, &b, NULL) == -2 && ram[16] == 0xa5);
  CHECK(btcfb_check(NULL, BTCFB_BYTES) == -22 && btcfb_check(good, BTCFB_BYTES - 1) == -22);

  /* The literal reader: LDR.W r8,[pc,#8] at a word boundary and two bytes past it; any other instruction gives 0. */
  _Alignas(4) uint8_t code[24] = {0};
  const uint8_t ldr[4] = {0xdf, 0xf8, 0x08, 0x80}, v[4] = {0xd4, 0x69, 0x3e, 0x18};
  memcpy(code, ldr, 4); memcpy(code + 12, v, 4); CHECK(btcfb_literal(code) == 0x183e69d4u);
  memset(code, 0, sizeof code); memcpy(code + 2, ldr, 4); memcpy(code + 12, v, 4); CHECK(btcfb_literal(code + 2) == 0x183e69d4u);
  code[3] = 0xf0; CHECK(!btcfb_literal(code + 2));
  /* The 16-bit form: LDR r3,[pc,#8], at both alignments. */
  memset(code, 0, sizeof code); code[0] = 2; code[1] = 0x4b; memcpy(code + 12, v, 4); CHECK(btcfb_literal(code) == 0x183e69d4u);
  memset(code, 0, sizeof code); code[2] = 2; code[3] = 0x4b; memcpy(code + 12, v, 4); CHECK(btcfb_literal(code + 2) == 0x183e69d4u);
  code[3] = 0x53; CHECK(!btcfb_literal(code + 2));

  /* The ranges: the loader's own literals pass (tests/btc_image_test.py checks that these are its values), others do not. */
  CHECK(btcfb_is_buffer(BTCFB_TEST_BUFFER) && btcfb_is_variable(BTCFB_TEST_LOADED) && btcfb_is_variable(BTCFB_TEST_STORAGE));
  CHECK(!btcfb_is_buffer(BTCFB_TEST_BUFFER + 2) && !btcfb_is_buffer(0x38e0b520u) && !btcfb_is_buffer(0x3ae0b520u) && !btcfb_is_buffer(0));
  CHECK(!btcfb_is_variable(0x19000000u) && !btcfb_is_variable(0x17fffffcu) && !btcfb_is_variable(0));
  printf("btc fallback: PASS (%u checks%s)\n", checks, argc > 1 ? ", real file" : "");
  return 0;
}
