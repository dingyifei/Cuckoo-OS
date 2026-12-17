/* Host test for the notification card font's slot in the lock's heap state (TMG23): the real lock_card_font_slot of
 * src/lock-v1/lock_native.c, compiled with the lock it lives in, called by the real notif_card_font through the real
 * card layout pass notif_card_measure_font (src/notif-v1/notif_card.c; since tmg23n(9) the font is made and set there,
 * with the board guard's G on here, and the label site is the stock long-mode call alone) and the real
 * tft_card16_font_new (src/font-v1/font_test.c).
 *
 * The lock and its stock model come from tests/lock_native_test.c, included whole (its main is renamed and never run), so
 * lock_card_font_slot, the static ui() it calls and the anchor ui() walks (lock_anchor.c) are the shipped code; only the
 * stock calls below them are stubbed, as there. This file adds the font side's stock: the LVGL heap (malloc, so a free
 * of the font would show as a use after free under ASan), the built-in font, the 20 px default chain's font, and the
 * label setters.
 *
 * Cases (decomp dirty/emu/tmg23-notif/u16/build/BUILD16.md, "tmg23n(4t)"):
 * (a)  lock state present (a PIN set, rebooted: locked and dark): the slot is &c->card_font of that LockCtl, NULL from
 *      boot, the same address on every call, and finding it allocates nothing; with the anchor displaced (a foreign node
 *      at the head of stock's interceptor list) it is still found, as the lock finds itself;
 * (b)  lock state absent (no boot, ui() NULL): NULL; notif_card_font gives NULL, a long-mode call is only the stock call,
 *      the layout measures with stock's font and gives the labels that pointer, and nothing is allocated (no font, and no
 *      lock: the anchor list stays empty);
 * (c)  slot already filled: the same pointer comes back, and notif_card_font returns what the slot holds and makes no
 *      second font;
 * (d)  the card rebuilt after onDestroy -> onInit (the stock rebuild path, decomp dirty/emu/tmg23-notif/paging/
 *      DESIGN-R2.md section 5.1, M4): onDestroy runs no code of ours and drops the card's four labels; the lock keeps
 *      running (ticks, keys, a phone query); onInit builds four new labels, each gets the SAME card_font pointer, no
 *      second font is made and the first is not freed (its bytes are read after the rebuild);
 * (e)  the lock feature off (no lock file: TLK_OFF): the slot exists and the font IS made. The lock switch is not a font
 *      switch.
 * Built with the tree's base flags, like tmg13-lock-native. */
#define main lock_native_test_main
#define LOCK_NATIVE_TEST_LABEL_SETTERS   /* menu_text_font is below, with the font side's stock */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wreturn-type"   /* its main relies on main's implicit return 0; renamed, it is never called */
#include "lock_native_test.c"
#pragma clang diagnostic pop
#undef main
#include "notif-v1/notif_card.h"
#include "notif-v1/notif_page.h"   /* the card's page fields, per stock base */

/* ------------------------------------------------------------------ the font side's stock */
static void ls_glyph_dsc(void) {}
static const void *ls_fmt_txt_bitmap(const void *glyph, uint32_t letter, void *draw_buf)
{
  (void)glyph;
  (void)letter;
  return draw_buf;
}
const TFTFont tio_lv_font_builtin = {ls_glyph_dsc, (void (*)(void))ls_fmt_txt_bitmap, NULL, 16, 3, 0, -1, 1, NULL, NULL, NULL};
static void ls_freetype_bitmap(void) {}
static const TFTFont ls_roboto20 = {ls_glyph_dsc, ls_freetype_bitmap, NULL, 26, 6, 0, -1, 1, NULL, NULL, NULL};
static int ls_allocs, ls_font_requests;
void *tio_lv_malloc(size_t bytes)
{
  assert(bytes == sizeof(TFTFont));   /* only the card font is made here; never the boot pair */
  ls_allocs++;
  return malloc(bytes);
}
void tio_lv_free(void *p) { (void)p; assert(!"nothing is freed here"); }
const TFTFont *stock_punct_font(int size) { (void)size; assert(!"no Chinese stock page in this test"); return NULL; }
const TFTFont *app_font_get(int size, int pixel, int kind, int style)
{
  assert(size == TIO_STOCK_FONT_SIZE_TEXT && pixel == 0 && kind == 0 && style == TIO_STOCK_FONT_STYLE_REGULAR);
  ls_font_requests++;
  return &ls_roboto20;
}
void font_preload_reset(void) { assert(!"the boot shim never runs in this test"); }
void *font_find_node(int route, int size, int style, void **first)
{
  (void)route;
  (void)size;
  (void)style;
  (void)first;
  assert(!"the boot shim never runs in this test");
  return NULL;
}
static int ls_modes, ls_fonts;
static void *ls_font_obj[16];
static const void *ls_font_set[16];
bool tb_guard_on(void) { return true; }   /* G on: this test is about the slot (the guard's cases: notif_card_guard_test.c) */
const void *tio_lv_obj_get_style_prop(void *obj, uint32_t part, uint32_t prop)
{
  (void)obj;
  (void)part;
  (void)prop;
  assert(!"the geometry's font check is not called here");
  return NULL;
}
void tio_lv_label_set_long_mode(void *label, uint32_t mode)
{
  (void)label;
  (void)mode;
  ls_modes++;
}
void menu_text_font(void *obj, void *font, uint32_t selector)
{
  assert(selector == 0 && ls_fonts < 16);
  ls_font_obj[ls_fonts] = obj;
  ls_font_set[ls_fonts] = font;
  ls_fonts++;
}

/* ------------------------------------------------------------------ the card */
/* notif_create's card build: four new labels, the label style function's long-mode call on each (retargeted to
   notif_card_long_mode, the stock call alone), stored in the page's four label fields (32-bit handles, the glasses'
   pointers), then the layout, whose thunk sets r6 = notif_card_measure_font(page, r6) (the thunk is Arm code; this is
   its C call). Labels are new objects at every build, as after onDestroy -> onInit. Returns the layout's font. */
static _Alignas(8) uint8_t ls_page[0x300];
_Static_assert(NOTIF_PAGE_REPLY + 4 <= sizeof ls_page, "the model page holds every card field of this base (notif_page.h)");
static const uint32_t ls_label_off[4] = {NOTIF_PAGE_APPNAME, NOTIF_PAGE_TITLE, NOTIF_PAGE_SUBTITLE, NOTIF_PAGE_BODY};
enum { LS_HANDLE_BASE = 0x2000, LS_HANDLE_STEP = 0x10 };
static void *ls_label(int i)
{
  uintptr_t v = LS_HANDLE_BASE + LS_HANDLE_STEP * (uintptr_t)i;
  return (void *)v;
}
static int ls_next_label;
static const TFTFont *ls_card_build(void)
{
  for (int i = 0; i < 4; i++) {
    void *l = ls_label(ls_next_label++ % 16);
    notif_card_long_mode(l, 1u);
    uint32_t h = (uint32_t)(uintptr_t)l;
    memcpy(ls_page + ls_label_off[i], &h, sizeof h);
  }
  return notif_card_measure_font(ls_page, &ls_roboto20);
}
static void ls_counts_reset(void) { ls_allocs = ls_font_requests = ls_modes = ls_fonts = 0; ls_next_label = 0; }

/* A lock with a PIN, rebooted: locked and dark (the phone sets the PIN, then RAM is gone). */
static LockCtl *ls_boot_locked(void)
{
  reset_world(false);
  (void)boot();
  folded = true;
  TLKCommand pin = {.pin = {2, 0, 0, 5}};
  TLKReply r = op(TLK_OP_SET_PIN, &pin);
  folded = false;
  assert(r.result == TLK_R_OK && (r.flags & TLK_F_ENABLED));
  reset_world(true);
  LockCtl *c = boot();
  assert(c->svc.lock.state == TLK_DARK && c->locked && c->dark);
  ls_counts_reset();
  return c;
}

/* (a) Lock state present: the slot is this LockCtl's card_font, zeroed at boot, found with no allocation, and found with
   the anchor displaced. */
static void case_a(void)
{
  LockCtl *c = ls_boot_locked();
  const void **slot = lock_card_font_slot();
  assert(slot == &c->card_font && *slot == NULL);   /* zeroed at boot with the rest: no earlier boot's font is carried */
  assert(lock_card_font_slot() == slot && lock_card_font_slot() == slot);
  assert(ls_allocs == 0 && lock_anchor_any() == c);   /* finding the slot allocates nothing and makes no second lock */
  /* The anchor displaced: a foreign interceptor node in front of ours (stock's list); ui() walks to ours. */
  AnchorNode foreign = {.name = "foreign", .handler = NULL, .next = tio_key_interceptors};
  tio_key_interceptors = &foreign;
  assert(!lock_anchor_any() && lock_card_font_slot() == slot);
  tio_key_interceptors = foreign.next;
  assert(lock_anchor_any() == c && ls_allocs == 0);
}

/* (b) Lock state absent: a fresh boot before the lock's first call; ui() finds nothing (no anchor node, no timer). */
static void case_b(void)
{
  reset_world(false);
  ls_counts_reset();
  assert(!lock_anchor_any() && !tio_key_interceptors);
  assert(lock_card_font_slot() == NULL);
  assert(notif_card_font() == NULL);
  notif_card_long_mode(ls_label(0), 1u);
  assert(ls_modes == 1 && ls_fonts == 0);   /* the stock call only */
  assert(ls_card_build() == &ls_roboto20 && ls_modes == 5 && ls_fonts == 4);   /* measured and drawn with stock's font */
  for (int i = 0; i < 4; i++) assert(ls_font_set[i] == &ls_roboto20);
  assert(ls_allocs == 0 && ls_font_requests == 0);   /* no font made */
  assert(!lock_anchor_any() && !tio_key_interceptors);   /* and no lock made for the card */
}

/* (c) The slot already filled: the same pointer back, and notif_card_font returns what it holds, no second font. */
static void case_c(void)
{
  LockCtl *c = ls_boot_locked();
  static const TFTFont kept = {ls_glyph_dsc, ls_freetype_bitmap, NULL, 18, 3, 0, -2, 1, NULL, NULL, NULL};
  const void **slot = lock_card_font_slot();
  assert(slot == &c->card_font);
  *slot = &kept;
  assert(lock_card_font_slot() == slot && *lock_card_font_slot() == &kept);
  assert(notif_card_font() == &kept && notif_card_font() == &kept);
  assert(ls_card_build() == &kept && ls_fonts == 4);
  for (int i = 0; i < 4; i++) assert(ls_font_set[i] == &kept);
  assert(ls_allocs == 0 && ls_font_requests == 0 && c->card_font == &kept);
}

/* (d) The first card makes the font; the card is rebuilt after onDestroy -> onInit and reuses it. */
static void case_d(void)
{
  LockCtl *c = ls_boot_locked();
  const void **slot = lock_card_font_slot();
  const TFTFont *f1 = ls_card_build();
  assert(f1 && slot == &c->card_font && c->card_font == f1 && ls_allocs == 1 && ls_fonts == 4);
  for (int i = 0; i < 4; i++) assert(ls_font_obj[i] == ls_label(i) && ls_font_set[i] == f1);
  TFTFont snap;
  memcpy(&snap, f1, sizeof snap);
  /* onDestroy: stock zeroes the four label slots and the card object; no code of ours runs. The lock keeps running in
     between: its tick, the keypad, a phone query, an unlock (the cover is dropped). */
  for (int i = 0; i < 8; i++) {
    ms += 250;
    do_tick();
  }
  ms += 100;
  key(TIO_STOCK_KEY_CONFIRM);
  TLKReply r = phone(TLK_OP_QUERY, 0, NULL);
  assert(r.result == TLK_R_OK);
  r = unlock();
  assert(r.result == TLK_R_OK && c->svc.lock.state == TLK_UNLOCKED);
  for (int i = 0; i < 8; i++) {
    ms += 250;
    do_tick();
  }
  assert(lock_card_font_slot() == slot && c->card_font == f1);   /* the lock never touches the slot */
  /* onInit: notif_create builds the card again: four NEW labels, each given the same font; no second font, no free. */
  const TFTFont *f2 = ls_card_build();
  /* Two font requests: the card's one, and the PIN screen's (pin_font in lock_native.c asks tft_page_font16, one 20 px request,
     when the key opened the cover; here the node holds stock's font, so it gives NULL and no label setter runs for the PIN labels). */
  assert(f2 == f1 && c->card_font == f1 && ls_allocs == 1 && ls_font_requests == 2 && ls_fonts == 8 && ls_modes == 8);
  for (int i = 4; i < 8; i++) assert(ls_font_obj[i] == ls_label(i) && ls_font_set[i] == f1);
  for (int i = 0; i < 4; i++) assert(ls_font_obj[i] != ls_font_obj[i + 4]);   /* the labels were re-created */
  assert(memcmp(&snap, f1, sizeof snap) == 0);   /* read after the rebuild: still allocated (ASan) and unchanged */
  /* A second card after that, and the language callback's layout: the same font again. */
  assert(ls_card_build() == f1 && notif_card_font() == f1 && ls_allocs == 1);
}

/* (e) The lock feature off (no lock file): TLK_OFF, and the font is still made. The lock switch is not a font switch. */
static void case_e(void)
{
  reset_world(false);
  ls_counts_reset();
  LockCtl *c = boot();
  assert(c->svc.lock.state == TLK_OFF && !c->locked);
  assert(lock_card_font_slot() == &c->card_font && c->card_font == NULL);
  const TFTFont *f = notif_card_font();
  assert(f && c->card_font == f && ls_allocs == 1);
  assert(f->line_height == 18 && f->base_line == 3 && f->fallback == &ls_roboto20);
  assert(f->get_glyph_bitmap != tio_lv_font_builtin.get_glyph_bitmap);   /* the module's NULL-buffer-safe callback */
  assert(((TFTGlyphBitmap)f->get_glyph_bitmap)(NULL, 'A', NULL) == NULL);
  assert(ls_card_build() == f && ls_fonts == 4 && ls_allocs == 1);
  for (int i = 0; i < 4; i++) assert(ls_font_set[i] == f);
}

/* (f) TMG24: the kept knob detent's slot (lock_knob_detent_slot, remote_native.c detent_of): this LockCtl's knob_d, zeroed at
   boot, found as the lock finds itself (ui()) with no allocation, also with the anchor displaced, so a menu-file write in a
   displaced tick drops the kept D (P7 review); NULL only with no lock state (the detent is then read from the files). The lock
   never touches it. */
extern uint16_t *lock_knob_detent_slot(void);
static void case_f(void)
{
  reset_world(false);
  ls_counts_reset();
  assert(lock_knob_detent_slot() == NULL);   /* no lock state */
  LockCtl *c = ls_boot_locked();
  uint16_t *slot = lock_knob_detent_slot();
  assert(slot == &c->knob_d && *slot == 0 && ls_allocs == 0);
  *slot = 450;
  AnchorNode foreign = {.name = "foreign", .handler = NULL, .next = tio_key_interceptors};
  tio_key_interceptors = &foreign;
  uint16_t *kept = lock_knob_detent_slot();   /* displaced: ui() walks to ours */
  assert(kept == slot && *kept == 450);
  *kept = 0;                                   /* menu_files.inc's drop in that tick */
  tio_key_interceptors = foreign.next;
  assert(lock_knob_detent_slot() == slot && c->knob_d == 0 && ls_allocs == 0);   /* the anchor back: nothing stale kept */
}

/* All cases in order, or the one named by the argument ("a" to "f"; the kill-check runs them one by one). */
int main(int argc, char **argv)
{
  static void (*const cases[])(void) = {case_a, case_b, case_c, case_d, case_e, case_f};
  if (argc > 1) {
    assert(argv[1][0] >= 'a' && argv[1][0] <= 'f' && !argv[1][1]);
    cases[argv[1][0] - 'a']();
    printf("PASS notif_lock_slot case %s\n", argv[1]);
    return 0;
  }
  for (unsigned i = 0; i < 6; i++) cases[i]();
  puts("PASS notif_lock_slot: the real lock_card_font_slot: lock state present (locked, and with the anchor displaced) "
       "gives &card_font with no allocation; no lock state gives NULL, no font and no lock; a filled slot is returned "
       "and no second font is made; the card rebuilt after onDestroy -> onInit gets the same font on its new labels, "
       "no second font, no free; with TLK_OFF the font is still made; the kept knob detent's slot is the LockCtl's, "
       "zeroed at boot, found with the anchor displaced, NULL with no lock state");
  return 0;
}
