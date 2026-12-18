/* Host test of the notification card's guard (TMG23 tmg23n(9); decomp dirty/emu/tmg23-notif/paging CARD-GUARD.md): the real
 * src/notif-v1/notif_card.c and src/notif-v1/notif_geom.c, called at the card's four guarded sites the way stock calls
 * them, against a model of the stock card (LVGL objects with style values, the label style function, the card layout
 * and its align step, as read on the 1.0.6.11 bytes: CARD-GUARD.md section 1 and its check). G is tb_guard_on, stubbed
 * here with a counter (tests/notif_card_guard_real_test.c runs the same sites over the real tb_guard.c). The stock calls
 * write the objects directly; every call of ours (the setters, menu_text_font) also counts as one of "our writes".
 *
 * TMG22's card, from the tmg22b bytes (= stock 1.0.6.11 over the card code, CARD-GUARD.md section 6): the four labels on
 * the 20 px default-chain font and the layout measuring with it; panel radius 12, padding 10, width 524; container width
 * 504; title and body at x 32, 472 wide; body line space 6; align (TOP_MID 2, 0, 8). The TMG23 card: the 16 px card font
 * on the labels and in r6; radius 0, padding 4, width 532; title and body at x 0, 522 wide; body line space 0; y 2.
 *
 * Cases (each fails without the change it names):
 * 1. Guard off at each site: the label site is exactly stock's long-mode call (no font request, no G read); the layout's
 *    helper returns stock's font with no write, no allocation and no font constructor call, and with a card font already
 *    made (the cap) puts the labels back on stock's pointer; the geometry makes only the stock layout pass; the lift
 *    gives 8. A NULL page, card or label gives no G read; G is read at most once per call.
 * 2. Off then on, one card object: show 1 (G false) is TMG22's everywhere with 0 writes of ours; show 2 (G true) makes
 *    the font once and moves every value together (labels and r6 the same font, geometry, pitch 18, y 2); show 3 makes no
 *    second font; a language-callback layout between shows keeps r6 equal to the labels' font. Every pass checks that the
 *    r6 the helper returns is each label's font.
 * 3. An align-only re-show (onShow) after the decision of an item laid out before it stays fully stock (no write, y 8,
 *    stock fonts); the next layout pass moves every value together (check (d) of CARD-GUARD.md).
 * 4. Measure and draw agree in all four combinations of G and "a card font exists", and the look follows the labels.
 * 5. The card font cannot be made (heap out, no lock state) on a G-true pass: the card is drawn stock (rule 4); the next
 *    pass that can make it moves everything.
 * 6. TIO_BOARD 0 (built with -DTIO_BOARD=0 by notif_card_guard_host_test.py): G is never read and every show is stock.
 * 7. The per-object font check of H1 and H3 reads the labels' font only through the four label words stock's own code
 *    NULL-checks (NOTIF_PAGE_APPNAME, _TITLE, _SUBTITLE, _BODY, notif_page.h): each word alone decides, no other page word
 *    reaches the getter, and a NULL word is skipped, never passed (the getter asserts on NULL). A rebuilt card object
 *    (onDestroy zeroes NOTIF_PAGE_PANEL..NOTIF_PAGE_BODY and +0x48; onInit rebuilds the labels with stock's font) reads as "not on the card
 *    font" with no getter call while the words are NULL, and stays stock after the rebuild until the next layout pass.
 * 8. The stepped intensity (tmg23n(6b), integrated under the guard; the manager's ruling "guard off = stock colours"): the
 *    app name's text colour and the icon's opa are written only on a G-true pass whose labels carry the card font, like
 *    the rest of the look: TMG22's card (cases 1 to 5) has the label style function's lens-full 0x00ff00 and the icon's
 *    default opa 255 with no colour or opa call, and the TMG23 card has lens-mid 0x007700 and opa 0x77. Every
 *    tmg22()/tmg23() check above includes these, and case 8 counts the calls per show.
 * Built by tests/notif_card_guard_host_test.py with the tree's base flags, ASan and UBSan. */
#include "notif-v1/notif_card.h"
#include "notif-v1/notif_geom.h"
#include "notif-v1/notif_stock.h"
#include "notif-v1/notif_page.h"   /* the card's page fields, per stock base */
#include "font-v1/font_test.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

/* ---- G, the lock slot and the font constructor ---- */
static int guard, guard_reads;
bool tb_guard_on(void) { guard_reads++; return guard; }
static const void *slot_val;
static int lock_present, slot_calls;
const void **lock_card_font_slot(void) { slot_calls++; return lock_present ? &slot_val : NULL; }
static TFTFont stock20, f16, builtin_default;   /* the 20 px default-chain font, the card font, LVGL's default font */
#define STOCK20 ((const TFTFont *)&stock20)
#define F16 ((const TFTFont *)&f16)
static int new_calls, fail_new;
const TFTFont *tft_card16_font_new(void) { new_calls++; return fail_new ? NULL : F16; }

/* ---- the stock card's objects: 32-bit handles in the page, as on the glasses ---- */
typedef struct {
  int32_t x, y, w, h, cw, ch;
  int hidden, radius, pl, pr, pt, pb, ls;
  const void *font;   /* the text font set locally (labels) */
  uint32_t mode;      /* the label long mode */
  uint32_t color;     /* the text colour, 0x00RRGGBB (labels: the label style function's lens-full) */
  int opa;            /* the opa (255, the default: no stock code sets one on the card's objects) */
} Obj;
enum { O_CARD, O_PANEL, O_BOX, O_ICON, O_TITLE, O_SUB, O_DIVIDER, O_APP, O_BODY, O_REPLY, O_ROOT, N_OBJ };
static const uint32_t page_off[N_OBJ] = {0x48, NOTIF_PAGE_PANEL, NOTIF_PAGE_CONTAINER, NOTIF_PAGE_ICON, NOTIF_PAGE_TITLE, NOTIF_PAGE_SUBTITLE, NOTIF_PAGE_DIVIDER, NOTIF_PAGE_APPNAME, NOTIF_PAGE_BODY, NOTIF_PAGE_REPLY, 0x8};
static Obj o[N_OBJ];
static _Alignas(8) uint8_t page[0x300];
_Static_assert(NOTIF_PAGE_REPLY + 4 <= sizeof page, "the model page holds every card field of this base (notif_page.h)");
static int ours, setters, layout_calls, getter_calls, mode_calls, colour_calls, opa_calls, opa_reads;
enum { LENS_FULL = 0x00ff00, LENS_MID = 0x007700, OPA_STOCK = 0xff, OPA_MID = 0x77 };
static const void *getter_last;   /* the object the getter was last given */
enum { HANDLE_BASE = 0x1000, HANDLE_STEP = 0x10 };
static void *H(unsigned i)
{
  uintptr_t v = HANDLE_BASE + HANDLE_STEP * (uintptr_t)i;
  return (void *)v;
}
static Obj *obj(const void *h)
{
  for (unsigned i = 0; i < N_OBJ; i++)
    if (h == H(i)) return &o[i];
  assert(!"not an object of the card");
  return NULL;
}
static int is_label(const void *h) { return h == H(O_APP) || h == H(O_TITLE) || h == H(O_SUB) || h == H(O_BODY); }
static void put(unsigned i, int present)
{
  uint32_t v = present ? (uint32_t)(uintptr_t)H(i) : 0u;
  memcpy(page + page_off[i], &v, sizeof v);
}

/* the stock calls of ours (link.ld rows) */
void tio_lv_obj_update_layout(void *h)
{
  (void)h;
  layout_calls++;
  for (unsigned i = 0; i < N_OBJ; i++) o[i].cw = o[i].w, o[i].ch = o[i].h;
}
_Bool native_has_flag(void *h, uint32_t flag) { assert(flag == TIO_STOCK_OBJ_FLAG_HIDDEN); return obj(h)->hidden; }
int32_t tio_lv_obj_get_width(void *h) { return obj(h)->cw; }
int32_t tio_lv_obj_get_height(void *h) { return obj(h)->ch; }
#define OURS(h) (ours++, setters++, obj(h))
void tio_lv_obj_set_size(void *h, int32_t w, int32_t hh) { Obj *p = OURS(h); p->w = w; p->h = hh; }
void tio_lv_obj_set_x(void *h, int32_t x) { OURS(h)->x = x; }
void tio_lv_obj_set_y(void *h, int32_t y) { OURS(h)->y = y; }
void tio_lv_obj_set_style_radius(void *h, int32_t v, uint32_t s) { assert(s == 0); OURS(h)->radius = v; }
void tio_lv_obj_set_style_pad_left(void *h, int32_t v, uint32_t s) { assert(s == 0); OURS(h)->pl = v; }
void tio_lv_obj_set_style_pad_right(void *h, int32_t v, uint32_t s) { assert(s == 0); OURS(h)->pr = v; }
void tio_lv_obj_set_style_pad_top(void *h, int32_t v, uint32_t s) { assert(s == 0); OURS(h)->pt = v; }
void tio_lv_obj_set_style_pad_bottom(void *h, int32_t v, uint32_t s) { assert(s == 0); OURS(h)->pb = v; }
void tio_lv_obj_set_style_text_line_space(void *h, int32_t v, uint32_t s) { assert(s == 0); OURS(h)->ls = v; }
/* the stepped intensity's two setters (tmg23n(6b)): only the app name's colour and only the icon's opa */
void native_text_color(void *h, uint32_t rgb, uint32_t s) { assert(s == 0 && h == H(O_APP)); colour_calls++; OURS(h)->color = rgb; }
void menu_opa(void *h, uint8_t v, uint32_t s) { assert(s == 0 && h == H(O_ICON)); opa_calls++; OURS(h)->opa = v; }
void menu_text_font(void *h, void *font, uint32_t s)
{
  assert(s == 0 && is_label(h) && font);
  ours++;
  obj(h)->font = font;
}
void tio_lv_label_set_long_mode(void *h, uint32_t mode)
{
  assert(is_label(h));
  mode_calls++;
  obj(h)->mode = mode;
}
/* lv_obj_get_style_prop (obj, part, prop) as read on its bytes: never a NULL object (it asserts), the local value, else
   the inherited or default font (the card's ancestors set none here, so LVGL's default) */
const void *tio_lv_obj_get_style_prop(void *h, uint32_t part, uint32_t prop)
{
  assert(h && part == 0);
  getter_calls++;
  getter_last = h;
  if (h == H(O_ICON)) {                     /* TMG24 F2: the icon's opa (0x5f), local or LVGL's default 255 */
    assert(prop == 0x5f);
    opa_reads++;
    return (const void *)(uintptr_t)obj(h)->opa;
  }
  assert(is_label(h) && prop == 0x5a);
  return obj(h)->font ? obj(h)->font : (const void *)&builtin_default;
}

/* ---- stock's card code (the model) ---- */
/* notif_create, once per card object: the create function's panel values, then the card build's four labels through the
   label style function (stock's own text_font with the 20 px font, line space 0, then the long-mode call: the site), and
   the body's line space 6 */
static void notif_create(int labels_present)
{
  memset(o, 0, sizeof o);
  memset(page, 0, sizeof page);
  for (unsigned i = 0; i < N_OBJ; i++) put(i, 1), o[i].opa = OPA_STOCK;
  o[O_CARD].w = o[O_PANEL].w = 524;
  o[O_CARD].h = o[O_PANEL].h = 164;
  o[O_PANEL].radius = 12;
  o[O_PANEL].pl = o[O_PANEL].pr = o[O_PANEL].pt = o[O_PANEL].pb = 10;
  static const unsigned lab[] = {O_TITLE, O_SUB, O_APP, O_BODY};
  for (unsigned i = 0; i < 4; i++) {
    Obj *l = &o[lab[i]];
    l->font = STOCK20;                       /* the label style function's text_font (stock's call, 0x108c_221e) */
    l->color = LENS_FULL;                    /* and its text colour (0x108c_2224..0x108c_2238) */
    l->ls = 0;
    notif_card_long_mode(H(lab[i]), 1u);     /* 'Call site notif_label_font' */
    if (!labels_present) put(lab[i], 0);
  }
  o[O_BODY].ls = 6;                          /* the card build, after the style function */
  o[O_DIVIDER].hidden = o[O_REPLY].hidden = o[O_SUB].hidden = 1;
}
static const TFTFont *r6;   /* the layout's measuring font after the site */
static int32_t align_y;
/* the align step (0x108c_3488): the layout pass on the card ('Call site notif_geometry', H1), then for a top card
   lv_obj_align(card, TOP_MID, 0, y) with y from 'Call site notif_lift' (H3) */
static void align_step(void)
{
  notif_card_geometry(H(O_CARD), page);
  align_y = page[0x61] == 1 ? notif_card_lift_y(page, 8) : -1;
}
/* the card layout (0x108c_3688) for a full card (app name, title, 3 body lines): its page-root pass ('Call site
   notif_layout_font', S2t: the thunk's stock call, then r6 = notif_card_measure_font(page, r6)), the measure with r6, the
   label boxes, then the align step at its end */
static void layout(void)
{
  tio_lv_obj_update_layout(H(O_ROOT));
  r6 = notif_card_measure_font(page, STOCK20);
  /* measure and draw agree: every label that exists holds the font the layout measures with */
  static const unsigned lab[] = {O_TITLE, O_SUB, O_APP, O_BODY};
  for (unsigned i = 0; i < 4; i++) {
    uint32_t v;
    memcpy(&v, page + page_off[lab[i]], sizeof v);
    if (v) assert(o[lab[i]].font == r6);
  }
  Obj *app = &o[O_APP], *title = &o[O_TITLE], *body = &o[O_BODY], *panel = &o[O_PANEL], *box = &o[O_BOX];
  app->hidden = 0; app->x = 32; app->y = 0; app->w = 472; app->h = 26;
  title->hidden = 0; title->x = 32; title->y = 34; title->w = 472; title->h = 26;
  body->hidden = 0; body->x = 32; body->y = 68; body->w = 472; body->h = 3 * 26 + 2 * 6;
  panel->w = 524; panel->h = 178; panel->x = 0; panel->pl = panel->pr = panel->pt = panel->pb = 10;
  box->w = 504; box->h = 158; box->hidden = 0;
  o[O_CARD].w = 524; o[O_CARD].h = 178;
  align_step();
}
static void show(void) { page[0x60] = 1; page[0x61] = 1; layout(); }   /* show_item: the fill, then the layout */

static void world(int g)
{
  guard = g;
  guard_reads = slot_calls = new_calls = fail_new = ours = setters = layout_calls = getter_calls = mode_calls = 0;
  colour_calls = opa_calls = opa_reads = 0;
  slot_val = NULL;
  lock_present = 1;
  r6 = NULL;
  align_y = 0;
}
static void counts_reset(void)
{
  guard_reads = slot_calls = new_calls = ours = setters = layout_calls = getter_calls = mode_calls = 0;
  colour_calls = opa_calls = opa_reads = 0;
}
/* TMG22's card, exactly: the values above and no write of ours since the last counts_reset */
static void tmg22(void)
{
  assert(ours == 0 && setters == 0 && new_calls == 0);
  static const unsigned lab[] = {O_TITLE, O_SUB, O_APP, O_BODY};
  for (unsigned i = 0; i < 4; i++) assert(o[lab[i]].font == STOCK20 && o[lab[i]].mode == 1);
  assert(r6 == STOCK20);
  const Obj *p = &o[O_PANEL];
  assert(p->radius == 12 && p->pl == 10 && p->pr == 10 && p->pt == 10 && p->pb == 10 && p->w == 524);
  assert(o[O_BOX].w == 504 && o[O_CARD].w == 524);
  assert(o[O_TITLE].x == 32 && o[O_TITLE].w == 472 && o[O_BODY].x == 32 && o[O_BODY].w == 472 && o[O_BODY].ls == 6);
  assert(align_y == 8);
  /* stock's colours: lens-full on the four labels, opa 255 on the icon, and no colour or opa call (case 8) */
  for (unsigned i = 0; i < 4; i++) assert(o[lab[i]].color == LENS_FULL);
  assert(o[O_ICON].opa == OPA_STOCK && colour_calls == 0 && opa_calls == 0);
}
/* the TMG23 card */
static void tmg23(void)
{
  static const unsigned lab[] = {O_TITLE, O_SUB, O_APP, O_BODY};
  for (unsigned i = 0; i < 4; i++) assert(o[lab[i]].font == F16);
  assert(r6 == F16 && slot_val == F16);
  const Obj *p = &o[O_PANEL];
  assert(p->radius == 0 && p->pl == 4 && p->pr == 4 && p->pt == 4 && p->pb == 4 && p->w == 532);
  assert(o[O_BOX].w == 522 && o[O_CARD].w == 532 && o[O_APP].x == 32 && o[O_APP].w == 490);
  assert(o[O_TITLE].x == 0 && o[O_TITLE].w == 522 && o[O_BODY].x == 0 && o[O_BODY].w == 522 && o[O_BODY].ls == 0);
  assert(align_y == 2);
  /* the stepped intensity with the rest (case 8): the app name lens-mid, the icon opa 0x77, the other labels lens-full */
  assert(o[O_APP].color == LENS_MID && o[O_ICON].opa == OPA_MID);
  assert(o[O_TITLE].color == LENS_FULL && o[O_SUB].color == LENS_FULL && o[O_BODY].color == LENS_FULL);
}

int main(void)
{
#if TIO_BOARD
  /* ---- 1. guard off at each site ---- */
  world(0);
  notif_create(1);
  assert(mode_calls == 4 && guard_reads == 0 && slot_calls == 0 && ours == 0);   /* label site: stock's call alone */
  for (unsigned i = O_TITLE; i <= O_BODY; i++)
    if (i != O_DIVIDER) assert(o[i].mode == 1 && o[i].font == STOCK20);
  counts_reset();
  show();
  tmg22();
  assert(guard_reads == 3 && getter_calls == 0 && slot_calls == 2);   /* G: S2t 1, H1 1, H3 1; the slot: S2t's and H1's
                                                                        (TMG24 F2: no card font, so no getter call) */
  /* the S2t helper alone, with a card font already made this boot (the cap: G went off after it was made) */
  slot_val = F16;
  for (unsigned i = O_TITLE; i <= O_BODY; i++) if (i != O_DIVIDER) o[i].font = F16;
  counts_reset();
  assert(notif_card_measure_font(page, STOCK20) == STOCK20 && guard_reads == 1 && new_calls == 0 && ours == 4);
  for (unsigned i = O_TITLE; i <= O_BODY; i++) if (i != O_DIVIDER) assert(o[i].font == STOCK20);
  slot_val = NULL;
  /* H1 alone: exactly one call, no setter; H3: y 8 */
  counts_reset();
  notif_card_geometry(H(O_CARD), page);
  assert(layout_calls == 1 && setters == 0 && ours == 0 && guard_reads == 1 && getter_calls == 0);
  assert(notif_card_lift_y(page, 8) == 8 && guard_reads == 2);
  /* loads first: a NULL page, card or label, or no top item: no G read */
  counts_reset();
  assert(notif_card_measure_font(NULL, STOCK20) == STOCK20);
  for (unsigned i = O_TITLE; i <= O_BODY; i++) if (i != O_DIVIDER) put(i, 0);
  assert(notif_card_measure_font(page, STOCK20) == STOCK20);
  for (unsigned i = O_TITLE; i <= O_BODY; i++) if (i != O_DIVIDER) put(i, 1);
  notif_card_geometry(H(O_CARD), NULL);
  notif_card_geometry(NULL, page);
  notif_card_geometry(H(O_PANEL), page);   /* not the page's card */
  assert(notif_card_lift_y(NULL, 8) == 8);
  page[0x61] = 2;
  assert(notif_card_lift_y(page, 8) == 8);
  page[0x61] = 1;
  assert(guard_reads == 0 && ours == 0 && slot_calls == 0 && getter_calls == 0 && layout_calls == 3);
  assert(notif_card_font_on(NULL) == 0 && guard_reads == 0);

  /* ---- 2. off then on, one card object; G at most once per call ---- */
  world(0);
  notif_create(1);
  counts_reset();
  show();                                   /* show 1, before the decision */
  tmg22();
  guard = 1;                                /* the decision: on */
  counts_reset();
  show();                                   /* show 2 */
  tmg23();
  assert(new_calls == 1 && guard_reads == 3);   /* one font, one G read per site call */
  counts_reset();
  show();                                   /* show 3: no second font */
  tmg23();
  assert(new_calls == 0 && guard_reads == 3);
  counts_reset();
  layout();                                 /* the language callback's layout between shows */
  tmg23();
  assert(new_calls == 0 && r6 == o[O_APP].font);
  /* a second item on the same object (stock writes the same objects again; the align step after it) */
  counts_reset();
  show();
  tmg23();

  /* ---- 3. an align-only re-show after the decision of an item laid out before it ---- */
  world(0);
  notif_create(1);
  counts_reset();
  show();                                   /* laid out before the decision */
  tmg22();
  guard = 1;                                /* the decision lands; then onShow's align step, no layout pass */
  counts_reset();
  align_step();
  tmg22();                                  /* fully stock: no write, y 8, the labels and r6 still stock */
  assert(guard_reads == 2 && getter_calls == 0 && slot_calls == 2);   /* G true, then no card font: no getter call */
  /* another card's layout made the font meanwhile (the font exists, but this card's labels do not carry it) */
  slot_val = F16;
  counts_reset();
  align_step();
  tmg22();
  assert(getter_calls == 2);                /* H1 and H3 each looked at the first label and stopped */
  slot_val = NULL;
  counts_reset();
  show();                                   /* the next layout pass moves every value together */
  tmg23();
  assert(new_calls == 1);

  /* ---- 4. measure and draw agree in all four combinations ---- */
  for (int g = 0; g < 2; g++)
    for (int exists = 0; exists < 2; exists++) {
      world(g);
      notif_create(1);
      if (exists) slot_val = F16;           /* made earlier this boot */
      else fail_new = 1;                    /* and with G true it cannot be made now (heap out) */
      counts_reset();
      show();                               /* layout() asserts every label holds r6 */
      if (g && exists) tmg23();
      else {
        assert(r6 == STOCK20 && o[O_PANEL].radius == 12 && align_y == 8 && setters == 0);
        assert(ours == (g || exists ? 4 : 0));   /* G false with no font: nothing; otherwise the labels get r6 */
      }
      assert(new_calls == (g && !exists ? 1 : 0));
    }
  /* G true and the font cannot be made yet: both stock (case 5) */
  world(1);
  notif_create(1);
  fail_new = 1;
  counts_reset();
  show();
  assert(r6 == STOCK20 && new_calls == 1 && ours == 4 && setters == 0 && o[O_PANEL].radius == 12 && align_y == 8);
  assert(o[O_BODY].ls == 6 && o[O_TITLE].w == 472 && slot_val == NULL);
  fail_new = 0;
  counts_reset();
  show();
  tmg23();
  assert(new_calls == 1);
  /* no lock state: stock, no font request, nothing allocated */
  world(1);
  lock_present = 0;
  notif_create(1);
  counts_reset();
  show();
  assert(r6 == STOCK20 && new_calls == 0 && setters == 0 && align_y == 8 && o[O_PANEL].radius == 12);
  /* the font check skips a label that does not exist: the getter is never given NULL (it asserts on NULL), and the
     labels that exist decide */
  world(1);
  notif_create(1);
  counts_reset();
  show();
  tmg23();
  put(O_SUB, 0);
  put(O_BODY, 0);
  counts_reset();
  assert(notif_card_font_on(page) == 1 && getter_calls == 2);
  o[O_TITLE].font = STOCK20;
  assert(notif_card_font_on(page) == 0);
  put(O_APP, 0);
  put(O_TITLE, 0);
  counts_reset();
  assert(notif_card_font_on(page) == 0 && getter_calls == 0);   /* the font exists but no label does: not "on" */
  /* a card with no labels at all: no G read at S2t, H1 and H3 find no label carrying the font: stock */
  world(1);
  notif_create(0);
  counts_reset();
  show();
  assert(r6 == STOCK20 && new_calls == 0 && setters == 0 && guard_reads == 2 && getter_calls == 0 && align_y == 8);

  /* ---- 7. the font check reads only the four NULL-checked label words; a rebuilt card object ---- */
  world(1);
  notif_create(1);
  counts_reset();
  show();
  tmg23();
  {
    static const unsigned lab[] = {O_APP, O_TITLE, O_SUB, O_BODY};   /* the four label words of notif_page.h */
    assert(page_off[O_APP] == NOTIF_PAGE_APPNAME && page_off[O_TITLE] == NOTIF_PAGE_TITLE && page_off[O_SUB] == NOTIF_PAGE_SUBTITLE && page_off[O_BODY] == NOTIF_PAGE_BODY);
    for (unsigned k = 0; k < 4; k++) {
      for (unsigned i = 0; i < 4; i++) put(lab[i], i == k);   /* only this label word; the icon, divider, reply, panel,
                                                                 container and card words stay non-NULL (the getter
                                                                 stub asserts on any of them) */
      counts_reset();
      getter_last = NULL;
      assert(notif_card_font_on(page) == 1 && getter_calls == 1 && getter_last == H(lab[k]));
      o[lab[k]].font = STOCK20;                               /* that word alone decides */
      assert(notif_card_font_on(page) == 0 && getter_calls == 2);
      o[lab[k]].font = F16;
    }
    for (unsigned i = 0; i < 4; i++) put(lab[i], 1);
    /* onDestroy: the panel, container, icon, title, subtitle, divider, app name and body words and the card word zeroed */
    static const unsigned gone[] = {O_PANEL, O_BOX, O_ICON, O_TITLE, O_SUB, O_DIVIDER, O_APP, O_BODY, O_CARD};
    for (unsigned i = 0; i < sizeof gone / sizeof gone[0]; i++) put(gone[i], 0);
    counts_reset();
    assert(notif_card_font_on(page) == 0 && getter_calls == 0);   /* the card font exists, no label word: not on */
    notif_card_geometry(H(O_CARD), page);                          /* the card word is NULL: the stock pass only */
    assert(layout_calls == 1 && setters == 0 && ours == 0 && getter_calls == 0 && guard_reads == 0);
    put(O_CARD, 1);                                                /* the card word back, the label words still NULL */
    counts_reset();
    notif_card_geometry(H(O_CARD), page);
    assert(notif_card_lift_y(page, 8) == 8);
    assert(layout_calls == 1 && setters == 0 && ours == 0 && getter_calls == 0 && guard_reads <= 2);
    /* onInit rebuilds the objects (stock's font on the labels); before the next layout H1 and H3 keep stock */
    const void *made = slot_val;
    notif_create(1);
    page[0x60] = 1;
    page[0x61] = 1;
    slot_val = made;
    counts_reset();
    align_step();
    assert(setters == 0 && ours == 0 && align_y == 8 && getter_calls == 2 && new_calls == 0);
    for (unsigned i = 0; i < 4; i++) assert(o[lab[i]].font == STOCK20);
    counts_reset();
    show();                                                        /* the next layout pass: the same font, no second one */
    tmg23();
    assert(new_calls == 0);
  }
  /* ---- 8. the stepped intensity follows G and the font check, per show ---- */
  world(0);
  notif_create(1);
  counts_reset();
  show();                                   /* G false: no colour or opa call at all */
  tmg22();
  assert(colour_calls == 0 && opa_calls == 0);
  guard = 1;
  counts_reset();
  align_step();                             /* G true, labels not on the card font yet (an onShow re-show): none either */
  assert(colour_calls == 0 && opa_calls == 0 && o[O_APP].color == LENS_FULL && o[O_ICON].opa == OPA_STOCK);
  counts_reset();
  show();                                   /* the layout pass that sets the font: one colour and one opa call */
  tmg23();
  assert(colour_calls == 1 && opa_calls == 1);
  page[0x61] = 0;                           /* the same object, a centred (stock-geometry) card, G true: stock's back */
  counts_reset();
  layout();
  assert(colour_calls == 1 && opa_calls == 1 && o[O_APP].color == LENS_FULL && o[O_ICON].opa == OPA_STOCK);

  /* ---- 9. TMG24 F2: G turns false later in the boot (the guard walk's 512-timer cap) on a card object that took the
     geometry: the next layout pass gives the whole TMG22 card back, the four styles the layout never rewrites included
     (radius 12, body line space 6, app name lens-full, icon opa 255), with S2t's stock font; a card object that kept
     stock gets no write from H1; a boot whose G is false throughout makes no getter call (cases 1 and 2) ---- */
  world(1);
  notif_create(1);
  counts_reset();
  show();
  tmg23();
  guard = 0;                                /* the cap: G reads false from here on */
  counts_reset();
  show();
  assert(r6 == STOCK20 && slot_val == F16 && new_calls == 0 && align_y == 8);
  for (unsigned i = O_TITLE; i <= O_BODY; i++) if (i != O_DIVIDER) assert(o[i].font == STOCK20 && o[i].color == LENS_FULL);
  assert(o[O_PANEL].radius == 12 && o[O_BODY].ls == 6 && o[O_ICON].opa == OPA_STOCK);
  assert(o[O_PANEL].w == 524 && o[O_PANEL].pl == 10 && o[O_TITLE].x == 32 && o[O_TITLE].w == 472 && o[O_BOX].w == 504);
  assert(guard_reads == 3 && opa_reads == 1 && colour_calls == 1 && opa_calls == 1);
  counts_reset();
  show();                                   /* restored: the icon reads 255, so H1 writes nothing more */
  assert(opa_reads == 1 && colour_calls == 0 && opa_calls == 0 && setters == 0 && ours == 4 && o[O_PANEL].radius == 12);
  /* the font exists this boot, but this card object never took the geometry (a fresh object after G turned false) */
  notif_create(1);
  counts_reset();
  show();
  assert(opa_reads == 1 && setters == 0 && colour_calls == 0 && opa_calls == 0 && o[O_PANEL].radius == 12 && r6 == STOCK20);
  printf("PASS notif card guard: G off at every site gives TMG22's card with no write of ours, no font made and no G read "
         "before the loads; off then on moves the fonts, geometry, pitch 18, lift and the stepped intensity in one layout pass; an align-only "
         "re-show after the decision stays stock; measure equals draw in all four combinations; a font that cannot be made "
         "leaves the card stock; one G read per site call (3 per show); the font check reads only the four NULL-checked label "
         "words, and a rebuilt card object reads as stock until its next layout pass; G turning false on a card that took the "
         "geometry gives back TMG22's whole card (TMG24 F2)\n");
#else
  /* ---- 6. TIO_BOARD 0: no guard in the tree; every show is stock and G is never read ---- */
  (void)tmg23;
  world(1);
  notif_create(1);
  counts_reset();
  show();
  show();
  tmg22();
  assert(guard_reads == 0);
  layout();
  tmg22();
  assert(guard_reads == 0);
  printf("PASS notif card guard TIO_BOARD 0: every show is TMG22's card, G never read\n");
#endif
  return 0;
}
