/* Host test for the notification card's geometry (TMG23, src/notif-v1/notif_geom.c) against a model of the stock card:
 * LVGL objects with their style values and the coordinates of the last layout pass (lv_obj_update_layout copies one to
 * the other; lv_obj_get_width/height read the coordinates, as LVGL's do), and stock's card layout as read on its bytes
 * (decomp dirty/emu/tmg23-notif static/STATIC.md 1.3 and 1.4, geometry/GEOMETRY.md 1.2 and 1.3): the labels hidden,
 * then shown with stock's positions and widths, the body box of n lines, the panel, container and card sizes, the reply
 * bar, and the align step after it. The blocks:
 * - G1 the stock call: notif_card_geometry makes the align step's layout pass on the same card before anything else,
 *   in every case (geometry, skip, NULL page);
 * - G2 the full card: square corners, padding 4, a 532 x 168 card and panel, the 522 px content box, title and body at
 *   x 0 and 522 wide, the app name at x 32 and 490 wide (geometry.json best-combined; LVGL numbers);
 * - G3 idempotence: for every state of the model, running the geometry again (with no layout pass, or after a fresh
 *   stock layout) gives the same objects byte for byte;
 * - G4 NULL: a NULL page, a page with no card, panel or container, a card that is not the page's: only the stock call;
 * - G5 the skip cases keep stock (smartflight's 472 px panel, a suggestion item, a centred card, no item, the hidden
 *   container of the smartflight widget, the empty card), with the radius back to 12 after a card that took the
 *   geometry;
 * - G6 the lift: y 2 exactly when the geometry applies, stock's y otherwise; the geometry's own writes do not change
 *   that answer;
 * - G7 the reply bar: centred under the shorter card at panel height + 8, the card 34 taller; a reply bar wider than 532
 *   widens the card and centres the panel, as stock does;
 * - G8 the label rules (header row, title only, body only, the split header) and no geometry write to a hidden label,
 *   a label's y or height;
 * - G9 pitch 18 (morelines/MORELINES.md): a shown body of a geometry card gets text line space 0 on every pass (G2, G3);
 *   a hidden body is not written; a card that keeps stock gets the card build's 6 back (G4, G5), so a stock card after
 *   a pitch-18 card is drawn as stock, and a pitch-18 card after a stock card gets 0 again;
 * - G10 stepped intensity (design-tweaks/COST.md T1; owner 2026-12-06, "dim app name and bell only"): the label style
 *   function's lens-full 0x00ff00 on all four labels and the icon's default opa 255 are the model's stock; a geometry
 *   card gives the app name lens-mid 0x007700 and the icon opa 0x77, shown or hidden, on every pass (G2, G3); the
 *   title, subtitle and body get no colour write and nothing but the icon gets an opa write, in every state; a card
 *   that keeps stock after a geometry card gets lens-full and 255 back (G4, G5), and the same page reused through a
 *   sequence of geometry and stock cards always carries the colours of the card just laid out (G10).
 * - G11 the guard (tmg23n(9), decomp dirty/emu/tmg23-notif/paging CARD-GUARD.md): with G (tb_guard_on) false, or with G
 *   true and the card's labels not on the card font (notif_card_font_on, notif_card.c; stubbed here, tested for real in
 *   tests/notif_card_guard_test.c), each entry makes only the stock call: no setter at all, the lift y stock's 8; G is
 *   read once per entry, after the loads (a NULL page, a foreign card or no top item: no read), and the font check only
 *   after G read true; off then on between two shows of the same card object moves every value. One exception (TMG24
 *   F2, tmg24(31)/(37)): G false on a card object that took the geometry earlier this boot (took_geometry: the card font
 *   was made, notif_card_font_made, stubbed here, and the icon reads opa 0x77 through lv_obj_get_style_prop, property
 *   0x5f) runs the restore (radius 12, body line space 6, lens-full, opa 255) once; with no card font made the getter is
 *   not called and nothing is written; with the font made and the icon at 255 the getter is called once and nothing is
 *   written.
 *   The stepped intensity (G10) is behind the same gate (the tweaks integration, the manager's ruling "guard off =
 *   stock colours"): with G false, or the labels not on the card font, the app name's colour and the icon's opa are
 *   not written (lens-full and 255 stay); off then on gives lens-mid and opa 0x77 on show 2 with everything else.
 * Built with the tree's base flags. */
#include "notif-v1/notif_geom.h"
#include "notif-v1/notif_stock.h"
#include "notif-v1/notif_page.h"   /* the card's page fields, per stock base */
#include <assert.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>

/* G11: the guard and the font check, stubbed (default: on, and the labels on the card font, as on an on boot after the
   card's first layout pass) */
static int guard = 1, guard_reads, font_on = 1, font_on_calls;
static const uint8_t *font_on_page;
/* TMG24 F2: took_geometry's two reads, stubbed (default: no card font made this boot, as on a tripped or off boot) */
static int font_made, font_made_calls, opa_gets;
bool tb_guard_on(void) { guard_reads++; return guard; }
int notif_card_font_on(const uint8_t *p)
{
  assert(guard);   /* only after G read true */
  font_on_calls++;
  font_on_page = p;
  return font_on;
}

typedef struct {
  int32_t x, y, w, h;          /* style values */
  int32_t cw, ch;              /* coordinates of the last layout pass */
  int hidden, writes;
  int32_t radius, pl, pr, pt, pb;
  int32_t ls;                  /* text line space (the body's) */
  uint32_t color;              /* text colour, 0x00RRGGBB (the labels') */
  int32_t opa;                 /* opa (the icon's) */
  int cw_n, ow_n;              /* colour and opa writes since the last align step */
} Obj;
static Obj card, panel, box, icon, title, sub, divider, app, body, reply;
static Obj *const all[] = {&card, &panel, &box, &icon, &title, &sub, &divider, &app, &body, &reply};
static _Alignas(8) uint8_t page[0x300];
_Static_assert(NOTIF_PAGE_REPLY + 4 <= sizeof page, "the model page holds every card field of this base (notif_page.h)");
static int layout_calls, events;
static void *layout_arg;
static int first_event_was_layout;
static int stray;              /* colour writes to anything but the app name, opa writes to anything but the icon */
enum { FULL = 0x00ff00, MID = 0x007700, OPA_MID = 0x77, OPA_STOCK = 0xff };

/* The page holds 32-bit pointers 4 bytes apart, as on the glasses: here each object has a 32-bit handle, and the stubs
   map a handle back to its object. */
#define N_OBJ (sizeof all / sizeof all[0])
enum { HANDLE_BASE = 0x1000, HANDLE_STEP = 0x10 };
static void *H(unsigned i)
{
  uintptr_t v = HANDLE_BASE + HANDLE_STEP * (uintptr_t)i;
  return (void *)v;
}
static Obj *find(const void *o)
{
  for (unsigned i = 0; i < N_OBJ; i++)
    if (o == H(i)) return all[i];
  return NULL;
}
static void *handle(const Obj *p)
{
  for (unsigned i = 0; i < N_OBJ; i++)
    if (p == all[i]) return H(i);
  return NULL;
}
static Obj *obj(void *o) { Obj *p = find(o); assert(p); return p; }
static void wrote(Obj *o) { assert(!o->hidden || o == &panel); o->writes++; events++; }

void tio_lv_obj_update_layout(void *o)
{
  if (events == 0) first_event_was_layout = 1;
  events++;
  layout_calls++;
  layout_arg = o;
  for (unsigned i = 0; i < N_OBJ; i++) all[i]->cw = all[i]->w, all[i]->ch = all[i]->h;
}
int notif_card_font_made(void) { font_made_calls++; return font_made; }
/* lv_obj_get_style_prop, as took_geometry asks it: the icon's opa only (part 0, property 0x5f), its value in the model */
const void *tio_lv_obj_get_style_prop(void *o, uint32_t part, uint32_t prop)
{
  assert(obj(o) == &icon && part == 0 && prop == 0x5f);
  opa_gets++;
  return (const void *)(uintptr_t)(uint32_t)icon.opa;
}
_Bool native_has_flag(void *o, uint32_t flag) { assert(flag == TIO_STOCK_OBJ_FLAG_HIDDEN); return obj(o)->hidden; }
int32_t tio_lv_obj_get_width(void *o) { return obj(o)->cw; }
int32_t tio_lv_obj_get_height(void *o) { return obj(o)->ch; }
void tio_lv_obj_set_size(void *o, int32_t w, int32_t h) { Obj *p = obj(o); wrote(p); p->w = w; p->h = h; }
void tio_lv_obj_set_x(void *o, int32_t x) { Obj *p = obj(o); wrote(p); p->x = x; }
void tio_lv_obj_set_y(void *o, int32_t y) { Obj *p = obj(o); wrote(p); p->y = y; }
void tio_lv_obj_set_style_radius(void *o, int32_t v, uint32_t s) { assert(obj(o) == &panel && s == 0); wrote(&panel); panel.radius = v; }
void tio_lv_obj_set_style_pad_left(void *o, int32_t v, uint32_t s) { assert(obj(o) == &panel && s == 0); wrote(&panel); panel.pl = v; }
void tio_lv_obj_set_style_pad_right(void *o, int32_t v, uint32_t s) { assert(obj(o) == &panel && s == 0); wrote(&panel); panel.pr = v; }
void tio_lv_obj_set_style_pad_top(void *o, int32_t v, uint32_t s) { assert(obj(o) == &panel && s == 0); wrote(&panel); panel.pt = v; }
void tio_lv_obj_set_style_pad_bottom(void *o, int32_t v, uint32_t s) { assert(obj(o) == &panel && s == 0); wrote(&panel); panel.pb = v; }
/* the body only; 0 only on a shown body; the stock 6 back also on a hidden one (a stock card's style, not a draw) */
void tio_lv_obj_set_style_text_line_space(void *o, int32_t v, uint32_t s)
{
  assert(obj(o) == &body && s == 0 && (v == 6 || !body.hidden));
  body.writes++; events++; body.ls = v;
}

/* the stepped intensity's two setters: any object is accepted and recorded, so a write to the wrong one shows in the
   asserts (the colour the object ends with, stray) instead of stopping here */
void native_text_color(void *o, uint32_t rgb, uint32_t s)
{
  Obj *p = obj(o);
  assert(s == 0);
  if (p != &app) stray++;
  p->color = rgb; p->cw_n++; events++;
}
void menu_opa(void *o, uint8_t v, uint32_t s)
{
  Obj *p = obj(o);
  assert(s == 0);
  if (p != &icon) stray++;
  p->opa = v; p->ow_n++; events++;
}

static void put(uint32_t off, const Obj *p)
{
  uint32_t v = (uint32_t)(uintptr_t)handle(p);
  memcpy(page + off, &v, sizeof v);
}

/* the stock card as the card's create function leaves it, and the page's item copy of a top card */
static void world(void)
{
  memset(page, 0, sizeof page);
  for (unsigned i = 0; i < N_OBJ; i++) memset(all[i], 0, sizeof *all[i]);
  put(0x48, &card); put(NOTIF_PAGE_PANEL, &panel); put(NOTIF_PAGE_CONTAINER, &box); put(NOTIF_PAGE_ICON, &icon); put(NOTIF_PAGE_TITLE, &title); put(NOTIF_PAGE_SUBTITLE, &sub);
  put(NOTIF_PAGE_DIVIDER, &divider); put(NOTIF_PAGE_APPNAME, &app); put(NOTIF_PAGE_BODY, &body); put(NOTIF_PAGE_REPLY, &reply);
  page[0x60] = 1; page[0x61] = 1;
  panel.radius = 12; panel.pl = panel.pr = panel.pt = panel.pb = 10;
  body.ls = 6;                                       /* the card build's body line space */
  title.color = sub.color = app.color = body.color = FULL;   /* the label style function's text colour, all four */
  for (unsigned i = 0; i < N_OBJ; i++) all[i]->opa = OPA_STOCK;   /* no stock code sets an opa on these: the default */
  stray = 0;
  card.w = panel.w = 524; card.h = panel.h = 164;
  divider.hidden = 1;
  layout_calls = events = 0; first_event_was_layout = 0; layout_arg = NULL;
  guard = 1; font_on = 1; guard_reads = font_on_calls = 0; font_on_page = NULL;
  font_made = 0; font_made_calls = opa_gets = 0;
}

typedef struct { int header, title, lines, reply, reply_w, smart; } State;   /* header 0 none, 1 app, 2 subtitle, 3 both */

static void label(Obj *o, int32_t x, int32_t y, int32_t w, int32_t h) { o->hidden = 0; o->x = x; o->y = y; o->w = w; o->h = h; }

/* stock's card layout (notif_card_layout), its object writes in order, without the align step at its end */
static void stock_layout(State s)
{
  int32_t W = s.smart ? 472 : 524, padv = s.smart ? 0 : 10, T = W - 52, y = 0;
  divider.hidden = app.hidden = sub.hidden = 1;
  int header = s.header != 0, fixed = header + (s.title != 0);
  if (s.header == 3) {
    int32_t a = 200, c = 180;                       /* any split with a + c <= W - 65 */
    label(&app, 32, 0, a, 26); divider.hidden = 0; divider.x = a + 38; divider.y = 4; divider.w = 1; divider.h = 18;
    label(&sub, a + 45, 0, c, 26);
  } else if (s.header == 1) label(&app, 32, 0, T, 26);
  else if (s.header == 2) label(&sub, 32, 0, T, 26);
  if (s.title) { y = header ? 34 : 0; label(&title, 32, y, T, 26); y += 26; }
  else { title.hidden = 1; y = header ? 26 : 0; }
  if (s.lines > 0) {
    if (fixed > 0) y += 8;
    int32_t h = s.lines * 26 + (s.lines - 1) * 6;
    label(&body, 32, y, T, h);
    y += h;
  } else body.hidden = 1;
  icon.x = 0; icon.y = -1; icon.w = icon.h = 24;
  int32_t bottom = y < 24 ? 24 : y;
  if (s.smart) bottom = 99 - 2 * padv;
  int32_t panel_h = bottom + 2 * padv, rw = s.reply ? s.reply_w : 0, cw = W > rw ? W : rw;
  card.w = cw; card.h = panel_h + (s.reply ? 34 : 0);
  panel.x = (cw - W) / 2; panel.y = 0; panel.w = W; panel.h = panel_h;
  panel.pl = panel.pr = 10; panel.pt = panel.pb = padv;
  box.x = box.y = 0; box.w = W - 20; box.h = bottom;
  if (s.reply) { reply.hidden = 0; reply.x = (cw - rw) / 2; reply.y = panel_h + 8; reply.w = rw; reply.h = 26; }
  else reply.hidden = 1;
}

typedef struct { Obj o[N_OBJ]; } Snap;
static Snap snap(void)
{
  Snap s;
  for (unsigned i = 0; i < N_OBJ; i++) {
    s.o[i] = *all[i];
    s.o[i].writes = s.o[i].cw_n = s.o[i].ow_n = 0;
    s.o[i].cw = s.o[i].ch = 0;   /* coordinates follow the styles at the next layout pass */
  }
  return s;
}
static int same(Snap a, Snap b) { return memcmp(&a, &b, sizeof a) == 0; }

/* the align step: its layout pass (now the geometry), then the TOP_MID align for a top card */
static int32_t align_y;
static void align_step(void)
{
  events = 0; first_event_was_layout = 0;
  for (unsigned i = 0; i < N_OBJ; i++) all[i]->writes = all[i]->cw_n = all[i]->ow_n = 0;
  notif_card_geometry(H(0), page);
  align_y = page[0x61] == 1 ? notif_card_lift_y(page, 8) : -1;
}

/* G10: the colours a pass leaves: lens-mid app name and opa 0x77 icon when the geometry applies, else stock's; the
   title, subtitle and body never written and always lens-full; no stray colour or opa write */
static void intensity_is(int dim)
{
  assert(app.color == (dim ? MID : FULL) && icon.opa == (dim ? OPA_MID : OPA_STOCK));
  assert(title.color == FULL && sub.color == FULL && body.color == FULL);
  assert(title.cw_n == 0 && sub.cw_n == 0 && body.cw_n == 0 && divider.cw_n == 0 && icon.cw_n == 0);
  for (unsigned i = 0; i < N_OBJ; i++) assert(all[i] == &icon || all[i]->opa == OPA_STOCK);
  assert(stray == 0);
}

/* G11 named cases (manager's fix-check requirement for the TMG24 F2 rewrite). */
static const State g11_states[] = {
  {1, 1, 3, 0, 0, 0}, {2, 1, 2, 0, 0, 0}, {0, 1, 2, 0, 0, 0}, {1, 0, 2, 1, 300, 0}, {3, 1, 1, 0, 0, 0},
  {1, 1, 1, 0, 0, 1}, {0, 0, 0, 0, 0, 0},
};
#define G11_N (sizeof g11_states / sizeof g11_states[0])
/* g11_off_from_boot: the original invariant. On a boot whose guard is false from the start no card font is ever made
   (it is made only on a G-true pass) and no card object ever takes the geometry, so on every card object, in every
   state, over repeated passes (with and without a layout pass between), nothing is set: no setter, not even the
   restore, no colour or opa write, and the icon's opa is never read. */
static void g11_off_from_boot(void)
{
  for (unsigned i = 0; i < G11_N; i++) {
    for (int mode = 1; mode <= 2; mode++) {          /* a top card, and a suggestion item on the same object */
      world();                                         /* a new card object */
      guard = 0; font_made = 0;
      for (int pass = 0; pass < 3; pass++) {
        stock_layout(g11_states[i]);
        page[0x61] = (uint8_t)mode;
        Snap before = snap();
        align_step();
        assert(events == 1 && first_event_was_layout && same(before, snap()));
        for (unsigned k = 0; k < N_OBJ; k++) assert(all[k]->writes == 0 && all[k]->cw_n == 0 && all[k]->ow_n == 0);
        align_step();                                  /* an align step with no layout pass in between */
        assert(events == 1 && same(before, snap()));
      }
      assert(opa_gets == 0 && stray == 0 && panel.radius == 12 && body.ls == 6);
      intensity_is(0);
    }
  }
}
/* g11_flip_restores_once: only the guard's true-to-false flip after this card object took the geometry restores, and
   exactly once: the first G-false pass writes the four stock styles (one radius, one line space, one colour and one opa
   write); every later G-false pass, with or without a layout pass, writes nothing. Counted over 6 passes. */
static void g11_flip_restores_once(void)
{
  for (unsigned i = 0; i < 5; i++) {                   /* the states in which the card takes the geometry */
    world();
    stock_layout(g11_states[i]);
    align_step();
    assert(notif_geom_applies(page) && icon.opa == OPA_MID && panel.radius == 0);
    font_made = 1;                                     /* the G-true pass made the card font */
    guard = 0;                                         /* the flip: the guard walk's 512-timer cap */
    int restoring = 0, colours = 0, opas = 0, radius = 0, linespace = 0;
    for (int pass = 0; pass < 6; pass++) {
      if (pass != 3) stock_layout(g11_states[i]);      /* pass 3: an align step with no layout pass */
      int r0 = panel.radius, l0 = body.ls;
      align_step();
      if (events > 1) restoring++;
      colours += app.cw_n; opas += icon.ow_n;
      radius += panel.radius != r0; linespace += body.ls != l0;
      assert(align_y == 8);
    }
    assert(restoring == 1 && colours == 1 && opas == 1 && radius == 1 && linespace == 1);
    assert(panel.radius == 12 && body.ls == 6 && stray == 0);
    intensity_is(0);
  }
  /* and no restore without the flip: G false from the start with the font made (another card object took the
     geometry), this object never did: nothing over 6 passes */
  world();
  guard = 0; font_made = 1;
  int restoring = 0;
  for (int pass = 0; pass < 6; pass++) { stock_layout(g11_states[0]); align_step(); if (events > 1) restoring++; }
  assert(restoring == 0);
}

int main(void)
{
  /* G1 + G2: the full card (app name, title, 3 body lines: GEOMETRY.md 1.3's capture case) */
  world();
  stock_layout((State){1, 1, 3, 0, 0, 0});
  align_step();
  assert(first_event_was_layout && layout_calls == 1 && layout_arg == H(0));
  assert(panel.radius == 0 && panel.pl == 4 && panel.pr == 4 && panel.pt == 4 && panel.pb == 4);
  assert(panel.w == 532 && panel.h == 168 && panel.x == 0 && panel.y == 0);
  assert(card.w == 532 && card.h == 168);
  assert(box.w == 522 && box.h == 158 && box.x == 0 && box.y == 0);
  assert(app.x == 32 && app.y == 0 && app.w == 490 && app.h == 26);
  assert(title.x == 0 && title.y == 34 && title.w == 522 && title.h == 26);
  assert(body.x == 0 && body.y == 68 && body.w == 522 && body.h == 90);
  assert(body.ls == 0);                              /* G9: pitch 18 = the 18 px line + 0 in stock's 90 px box: 5 lines */
  assert(icon.x == 0 && icon.y == -1 && icon.w == 24 && icon.h == 24 && icon.writes == 0);
  assert(reply.hidden && reply.writes == 0 && sub.writes == 0 && divider.writes == 0);
  assert(align_y == 2);
  intensity_is(1);                                   /* G10: app name lens-mid, icon opa 0x77, the rest lens-full */
  assert(app.cw_n == 1 && icon.ow_n == 1);           /* one write each per pass */

  /* G3: idempotence over every state: geometry twice, and geometry, a fresh stock layout, geometry */
  int states = 0;
  for (int h = 0; h < 4; h++)
    for (int t = 0; t < 2; t++)
      for (int n = 0; n <= 5; n++)
        for (int r = 0; r < 2; r++)
          for (int rw = 0; rw < 3; rw++) {
            if (!r && rw) continue;
            State s = {h, t, n, r, rw == 0 ? 300 : rw == 1 ? 528 : 600, 0};
            world();
            stock_layout(s);
            align_step();
            Snap once = snap();
            int32_t y1 = align_y;
            align_step();                              /* again, with no layout pass: show_item, the show paths */
            assert(same(once, snap()) && align_y == y1);
            stock_layout(s);                           /* a layout pass (a second card, the language callback) */
            align_step();
            assert(same(once, snap()) && align_y == y1);
            int empty = !h && !t && !n;
            assert(empty ? (panel.w == 524 && panel.radius == 12 && y1 == 8) : (panel.w == 532 && panel.radius == 0 && y1 == 2));
            assert(body.ls == (n > 0 ? 0 : 6));         /* G9: 0 on a shown body; a hidden body keeps 6, unwritten */
            intensity_is(!empty);                      /* G10: also with the app name hidden (header 0 or 2) */
            assert(app.cw_n == 1 && icon.ow_n == 1);
            states++;
          }
  assert(states == 4 * 2 * 6 * 4);

  /* G4: NULL and foreign objects: only the stock call */
  world();
  stock_layout((State){1, 1, 3, 0, 0, 0});
  Snap before = snap();
  events = 0;
  notif_card_geometry(H(0), NULL);
  assert(layout_calls == 1 && layout_arg == H(0) && events == 1 && same(before, snap()));
  assert(notif_geom_applies(NULL) == 0 && notif_card_lift_y(NULL, 8) == 8);
  layout_calls = events = 0;
  notif_card_geometry(NULL, page);                  /* the align step never passes a NULL card; still only the call */
  assert(layout_calls == 1 && layout_arg == NULL && events == 1 && same(before, snap()));
  static const uint32_t holes[] = {0x48, NOTIF_PAGE_PANEL, NOTIF_PAGE_CONTAINER};
  for (unsigned i = 0; i < 3; i++) {
    uint32_t keep, zero = 0;
    memcpy(&keep, page + holes[i], sizeof keep);
    memcpy(page + holes[i], &zero, sizeof zero);
    layout_calls = events = 0;
    notif_card_geometry(H(0), page);
    assert(layout_calls == 1 && same(before, snap()) && notif_card_lift_y(page, 8) == 8);
    /* no card: only the stock call; no panel: the colour, the opa and the line space back to stock; no container: the
       colour, the opa, the radius and the line space */
    assert(holes[i] == 0x48 ? events == 1 : holes[i] == NOTIF_PAGE_PANEL ? events == 4 : events == 5);
    assert(body.ls == 6);
    intensity_is(0);
    memcpy(page + holes[i], &keep, sizeof keep);
  }
  {                                                 /* G9: a card that keeps stock with no body object: no call on NULL */
    uint32_t keep, zero = 0;
    memcpy(&keep, page + NOTIF_PAGE_BODY, sizeof keep);
    memcpy(page + NOTIF_PAGE_BODY, &zero, sizeof zero);
    page[0x61] = 2;
    layout_calls = events = 0;
    notif_card_geometry(H(0), page);
    assert(layout_calls == 1 && events == 4 && panel.radius == 12);   /* the stock call, colour, opa and radius only */
    page[0x61] = 1;
    memcpy(page + NOTIF_PAGE_BODY, &keep, sizeof keep);
  }
  layout_calls = events = 0;
  notif_card_geometry(H(1), page);                  /* a card that is not the page's: never reached by stock */
  assert(layout_calls == 1 && layout_arg == H(1) && events == 1 && same(before, snap()));
  {                                                 /* G10: no app name and no icon object: no call on NULL */
    uint32_t keep_a, keep_i, zero = 0;
    memcpy(&keep_a, page + NOTIF_PAGE_APPNAME, sizeof keep_a); memcpy(&keep_i, page + NOTIF_PAGE_ICON, sizeof keep_i);
    memcpy(page + NOTIF_PAGE_APPNAME, &zero, sizeof zero); memcpy(page + NOTIF_PAGE_ICON, &zero, sizeof zero);
    page[0x61] = 2;
    layout_calls = events = 0;
    notif_card_geometry(H(0), page);
    assert(layout_calls == 1 && events == 3);       /* the stock call, the radius and the line space */
    page[0x61] = 1;
    stock_layout((State){0, 1, 3, 0, 0, 0});         /* a geometry card with neither: geometry, no colour or opa call */
    align_step();
    assert(panel.radius == 0 && app.cw_n == 0 && icon.ow_n == 0 && stray == 0);
    memcpy(page + NOTIF_PAGE_APPNAME, &keep_a, sizeof keep_a); memcpy(page + NOTIF_PAGE_ICON, &keep_i, sizeof keep_i);
  }

  /* G5: the skip cases keep stock; after a geometry card the radius goes back to 12 */
#if defined(TD_STOCK_10722) && TD_STOCK_10722
  enum { G5_CASES = 7 };   /* 1.0.7.22 also puts a kind-4 item at TOP_MID (notif_page.h): case 6 */
#else
  enum { G5_CASES = 6 };
#endif
  for (int k = 0; k < G5_CASES; k++) {
    world();
    stock_layout((State){1, 1, 3, 0, 0, 0});
    align_step();
    assert(panel.radius == 0 && card.w == 532);
    State s = {1, 1, 3, 0, 0, k == 0};
    stock_layout(s);
    if (k == 1) page[0x61] = 2;                       /* a suggestion item (+4 != 0, +5 == 2) */
    if (k == 2) page[0x61] = 0;                       /* any other centred card */
    if (k == 3) page[0x60] = 0;                       /* no item */
    if (k == 4) box.hidden = 1, icon.hidden = 1;      /* the smartflight widget took the item */
    if (k == 5) { stock_layout((State){0, 0, 0, 0, 0, 0}); }   /* the empty card */
    if (k == 6) page[0x61] = 4;                       /* 1.0.7.22: a kind-4 item at TOP_MID keeps stock's card (only +5 == 1) */
    Snap stock = snap();
    align_step();
    Snap got = snap();
    stock.o[1].radius = 12;                           /* panel: the create function's radius */
    stock.o[8].ls = 6;                                /* body: the card build's line space (G9) */
    stock.o[7].color = FULL;                          /* app name: the label style function's colour (G10) */
    stock.o[3].opa = OPA_STOCK;                       /* icon: the default opa (G10) */
    assert(same(stock, got));
    assert(panel.radius == 12 && panel.writes == 1 && card.writes == 0 && body.writes == 1 && title.writes == 0);
    assert(body.ls == 6);
    intensity_is(0);
    assert(app.cw_n == 1 && icon.ow_n == 1);
    assert(notif_card_lift_y(page, 8) == 8 && notif_geom_applies(page) == 0);
    /* G9: the next top card (a layout pass, then the align step) takes pitch 18 again */
    page[0x60] = 1; page[0x61] = 1; box.hidden = 0; icon.hidden = 0;
    stock_layout((State){1, 1, 3, 0, 0, 0});
    align_step();
    assert(panel.radius == 0 && body.ls == 0 && body.h == 90);
    intensity_is(1);
  }

  /* G6: the lift follows the geometry's decision, and the geometry's writes leave the decision as it was */
  world();
  stock_layout((State){0, 1, 2, 0, 0, 0});
  assert(notif_geom_applies(page) == 0);             /* coordinates of no layout pass yet: the panel reads 0 wide */
  tio_lv_obj_update_layout(H(0));
  assert(notif_geom_applies(page) == 1 && notif_card_lift_y(page, 8) == 2 && notif_card_lift_y(page, 5) == 2);
  notif_card_geometry(H(0), page);
  assert(notif_geom_applies(page) == 1 && notif_card_lift_y(page, 8) == 2);   /* coordinates still 524 wide */
  tio_lv_obj_update_layout(H(0));
  assert(notif_geom_applies(page) == 1 && notif_card_lift_y(page, 8) == 2);   /* now 532 wide */
  panel.cw = 472;
  assert(notif_geom_applies(page) == 0 && notif_card_lift_y(page, 8) == 8);

  /* G7: the reply bar */
  world();
  stock_layout((State){1, 1, 3, 1, 300, 0});
  align_step();
  assert(card.w == 532 && card.h == 168 + 34 && panel.h == 168 && panel.x == 0);
  assert(reply.x == (532 - 300) / 2 && reply.y == 168 + 8 && reply.w == 300 && reply.h == 26);
  assert(reply.y + reply.h <= card.h);               /* inside the card, below the panel */
  world();
  stock_layout((State){1, 0, 1, 1, 600, 0});
  align_step();
  assert(card.w == 600 && panel.w == 532 && panel.x == 34 && reply.x == 0 && reply.y == panel.h + 8);
  assert(card.h == panel.h + 34 && panel.h == 26 + 8 + 26 + 10);

  /* G8: the label rules */
  world();
  stock_layout((State){0, 1, 2, 0, 0, 0});           /* no header: the title shares the icon's row, the body is below */
  align_step();
  assert(title.x == 32 && title.y == 0 && title.w == 490 && body.x == 0 && body.y == 34 && body.w == 522);
  world();
  stock_layout((State){0, 0, 2, 0, 0, 0});           /* the body alone shares the icon's row */
  align_step();
  assert(body.x == 32 && body.y == 0 && body.w == 490 && body.h == 58 && title.writes == 0);
  world();
  stock_layout((State){2, 0, 0, 0, 0, 0});           /* the subtitle alone */
  align_step();
  assert(sub.x == 32 && sub.w == 490 && app.writes == 0 && card.h == 26 + 10 && panel.radius == 0);
  world();
  stock_layout((State){3, 1, 1, 0, 0, 0});           /* app name | subtitle split: stock's widths, inside 522 */
  Snap split = snap();
  align_step();
  assert(app.writes == 0 && sub.writes == 0 && divider.writes == 0 && app.w == split.o[7].w && sub.w == split.o[5].w);
  assert(sub.x + sub.w <= 522 && title.x == 0 && title.w == 522 && body.x == 0);
  /* G10: one page reused through a sequence of cards (stock builds the labels once per page and reuses them): after
     each layout pass and align step the app name and icon carry the card just laid out, never the one before; a
     second align step with no layout pass in between changes nothing; a stock card is written stock's values even
     when the one before was stock too (the restore does not depend on remembering the last card) */
  {
    world();
    intensity_is(0);                                 /* the model's stock: what the label style function left */
    static const struct { State s; int item_on, mode, box_hidden, dim; } seq[] = {
      {{1, 1, 3, 0, 0, 0}, 1, 1, 0, 1},              /* a top card */
      {{1, 1, 3, 0, 0, 0}, 1, 2, 0, 0},              /* a suggestion item on the same page */
      {{2, 1, 2, 0, 0, 0}, 1, 1, 0, 1},              /* a top card with the subtitle alone: the app name hidden, dimmed */
      {{1, 1, 1, 0, 0, 1}, 1, 1, 0, 0},              /* smartflight's 472 px card */
      {{1, 0, 2, 1, 300, 0}, 1, 1, 0, 1},            /* a top card with a reply bar */
      {{1, 1, 3, 0, 0, 0}, 1, 0, 0, 0},              /* a centred card */
      {{1, 1, 3, 0, 0, 0}, 1, 0, 0, 0},              /* and another: stock again, written again */
      {{3, 1, 1, 0, 0, 0}, 1, 1, 0, 1},              /* the split header: the app name dimmed, the subtitle not */
      {{1, 1, 3, 0, 0, 0}, 1, 1, 1, 0},              /* the smartflight widget took the item (container hidden) */
      {{0, 0, 0, 0, 0, 0}, 1, 1, 0, 0},              /* the empty card */
      {{1, 0, 0, 0, 0, 0}, 1, 1, 0, 1},              /* the app name alone */
      {{1, 1, 3, 0, 0, 0}, 0, 1, 0, 0},              /* no item */
    };
    for (unsigned i = 0; i < sizeof seq / sizeof seq[0]; i++) {
      box.hidden = 0;
      stock_layout(seq[i].s);
      page[0x60] = (uint8_t)seq[i].item_on; page[0x61] = (uint8_t)seq[i].mode;
      if (seq[i].box_hidden) box.hidden = 1;
      align_step();
      assert(notif_geom_applies(page) == seq[i].dim);
      intensity_is(seq[i].dim);
      assert(app.cw_n == 1 && icon.ow_n == 1);
      Snap once = snap();
      align_step();                                  /* no layout pass in between */
      assert(same(once, snap()));
      intensity_is(seq[i].dim);
    }
  }


  /* G11: the guard. G false, then G true with the labels not on the card font: only the stock call, every object as the
     stock layout left it (radius 12, padding 10, 524 wide, text width 472, body line space 6), y 8; one G read per entry */
  for (int k = 0; k < 2; k++) {
    world();
    stock_layout((State){1, 1, 3, 0, 0, 0});
    if (k == 0) guard = 0;
    else font_on = 0;
    Snap stock = snap();
    align_step();
    assert(first_event_was_layout && layout_calls == 1 && layout_arg == H(0) && events == 1 && same(stock, snap()));
    for (unsigned i = 0; i < N_OBJ; i++) assert(all[i]->writes == 0);
    assert(panel.radius == 12 && panel.pl == 10 && panel.pt == 10 && panel.w == 524 && card.w == 524);
    assert(title.w == 472 && body.w == 472 && body.x == 32 && body.ls == 6 && align_y == 8);
    assert(guard_reads == 2 && font_on_calls == (k == 0 ? 0 : 2) && (k == 0 || font_on_page == page));
    assert(font_made_calls == (k == 0 ? 1 : 0) && opa_gets == 0);   /* G false: took_geometry asks only for the font */
    /* the stepped intensity follows the same gate: no colour and no opa write, stock's lens-full and 255 stay */
    assert(app.cw_n == 0 && icon.ow_n == 0 && stray == 0);
    intensity_is(0);
  }
  /* the same after a geometry card on the same object, for each skip case of G5 (the restore path is not run: on a
     tripped or pre-decision boot no geometry card came first, and on G true without the font nothing is written) */
  world();
  stock_layout((State){1, 1, 3, 0, 0, 0});
  align_step();
  assert(panel.radius == 0 && body.ls == 0);
  font_on = 0;
  stock_layout((State){1, 1, 3, 0, 0, 1});
  Snap kept = snap();
  align_step();
  assert(events == 1 && same(kept, snap()) && align_y == 8);
  /* TMG24 F2: G false later in the boot (the guard walk's cap) on a card object that took the geometry. With the card
     font made and the icon at opa 0x77 the restore runs once: radius 12, body line space 6, the app name lens-full, the
     icon opa 255, nothing else written (the stock layout's sizes and positions stand), y 8, one G read per entry. The
     next pass reads opa 255 and writes nothing. */
  world();
  stock_layout((State){1, 1, 3, 0, 0, 0});
  align_step();
  intensity_is(1);
  assert(panel.radius == 0 && body.ls == 0 && icon.opa == OPA_MID);
  guard = 0; font_made = 1; guard_reads = font_made_calls = opa_gets = 0;
  stock_layout((State){1, 1, 3, 0, 0, 0});
  align_step();
  assert(first_event_was_layout && layout_calls >= 1 && guard_reads == 2 && font_made_calls == 1 && opa_gets == 1);
  assert(panel.radius == 12 && body.ls == 6 && align_y == 8 && panel.w == 524 && panel.pl == 10 && body.x == 32 && body.w == 472);
  assert(app.cw_n == 1 && icon.ow_n == 1 && stray == 0);
  intensity_is(0);
  for (unsigned i = 0; i < N_OBJ; i++) assert(all[i] == &panel || all[i] == &body || all[i]->writes == 0);
  guard_reads = font_made_calls = opa_gets = 0;
  stock_layout((State){1, 1, 3, 0, 0, 0});
  Snap restored = snap();
  align_step();
  assert(events == 1 && same(restored, snap()) && opa_gets == 1 && guard_reads == 2 && align_y == 8);
  /* G false, the font made, but this card object never took the geometry (icon at 255): the getter, no write */
  world();
  guard = 0; font_made = 1;
  stock_layout((State){1, 1, 3, 0, 0, 0});
  Snap fresh = snap();
  align_step();
  assert(events == 1 && same(fresh, snap()) && opa_gets == 1 && font_made_calls == 1 && guard_reads == 2);
  /* G false and no card font made this boot, even with the icon at 0x77: no getter call, no write */
  world();
  guard = 0; icon.opa = OPA_MID;
  stock_layout((State){1, 1, 3, 0, 0, 0});
  Snap none = snap();
  align_step();
  assert(events == 1 && same(none, snap()) && opa_gets == 0 && font_made_calls == 1 && guard_reads == 2);
  g11_off_from_boot();
  g11_flip_restores_once();
  /* the loads come first: a NULL page, a foreign card, no top item: no G read */
  world();
  stock_layout((State){1, 1, 3, 0, 0, 0});
  notif_card_geometry(H(0), NULL);
  notif_card_geometry(NULL, page);
  notif_card_geometry(H(1), page);
  assert(notif_card_lift_y(NULL, 8) == 8);
  page[0x61] = 2;
  assert(notif_card_lift_y(page, 8) == 8);
  page[0x61] = 1; page[0x60] = 0;
  assert(notif_card_lift_y(page, 8) == 8);
  assert(guard_reads == 0 && font_on_calls == 0 && font_made_calls == 0 && opa_gets == 0 && layout_calls == 3);
  /* off then on between two shows of the same card object: show 1 stock, show 2 every value at once */
  world();
  guard = 0;
  stock_layout((State){1, 1, 3, 0, 0, 0});
  align_step();
  assert(panel.radius == 12 && panel.w == 524 && body.ls == 6 && align_y == 8 && events == 1);
  intensity_is(0);                                   /* show 1: stock's colours, nothing written */
  assert(app.cw_n == 0 && icon.ow_n == 0);
  guard = 1;
  stock_layout((State){1, 1, 3, 0, 0, 0});
  align_step();
  assert(panel.radius == 0 && panel.pl == 4 && panel.w == 532 && card.w == 532 && body.x == 0 && body.w == 522);
  assert(body.ls == 0 && align_y == 2);
  intensity_is(1);                                   /* show 2: lens-mid app name and opa 0x77 icon with the rest */
  printf("PASS notif geometry: the stock call first; full card 532 x 168, radius 0, padding 4, content 522, title/body "
         "x 0 w 522, app name x 32 w 490, lift y 2; idempotent over %d states (twice, and after a fresh layout); NULL page, "
         "card, panel or container and a foreign card: only the stock call; smartflight, suggestion, centred, no item, "
         "hidden container and empty card keep stock with radius 12 and body line space 6; reply bar centred at panel "
         "height + 8; label rules; pitch 18: body line space 0 on a geometry card, again after a stock card; stepped "
         "intensity: app name lens-mid 0x007700 and icon opa 0x77 on a geometry card (shown or hidden), title, subtitle "
         "and body never written (lens-full), lens-full and opa 255 back on every stock card, a reused page carries the "
         "card just laid out; the guard: G false or the labels not on the card font give only the stock call and y 8 "
         "(no colour or opa write: lens-full and 255 stay), one G read per entry after the loads, the font check after G, "
         "off then on moves every value at once (lens-mid and opa 0x77 included); TMG24 F2: G false on a card that took the "
         "geometry restores radius 12, line space 6, lens-full and opa 255 once, and with no card font or an icon at 255 "
         "writes nothing; named cases g11_off_from_boot (guard false from boot: nothing set on any card object) and "
         "g11_flip_restores_once (only the flip after a geometry card restores, exactly once)\n",
         states);
  return 0;
}
