/* Host test of the card features' shared predicate (src/notif-v1/notif_card_up.c)
 * against the stock model of notif_paging_world.h, with tb_guard_on a stub.
 * Built by notif_paging_host_test.py twice: in the tree's form (TIO_BOARD 1 from firmware_profile.h) and with
 * -DTIO_BOARD=0 (R3 i), where guard() is false and tb_guard_on is never called.
 *
 * Cases: everything true gives true; each of the 14 shared inputs false alone gives false (I1..I13 and G, with every
 * way an input can be false); stage 1 false in each of its five ways calls no stub at all, the guard included (no call
 * before the first card); the guard off calls no stage-3 stub and walks no input device; V false leaves tio_card_up
 * true and tio_card_content_shown false; the encoder walk. */
#include "notif_paging_world.h"
#include "notif-v1/notif_card_up.h"

static bool up(void) { return tio_card_up(W_indev[2]); }

#if TIO_BOARD
/* Each input false alone: the predicate is false for tio_card_up and tio_card_up_any. */
static void false_alone(const char *what, void (*set)(void))
{
  W_card(&W_other);
  set();
  bool a = up();
  W_card(&W_other);
  set();
  bool b = tio_card_up_any();
  if (a || b) printf("FAIL %s: true with that input false (up %d any %d)\n", what, a, b), failures++;
}
static void i1(void) { tio_notif_page = NULL; }
static void i2(void) { W_page[TIO_STOCK_NOTIF_CARD_VALID] = 0; }
static void i3a(void) { W_page[TIO_STOCK_NOTIF_CARD_KIND] = 2; }
static void i3b(void) { W_page[TIO_STOCK_NOTIF_CARD_KIND] = 0; }
static void i3c(void) { W_page[TIO_STOCK_NOTIF_CARD_KIND] = 3; }
static void i4(void) { W_page[TIO_STOCK_NOTIF_CARD_SHOWN] = 0; }
static void i13(void) { W_page[TIO_STOCK_NOTIF_CARD_REPLY] = 1; }
static void g(void) { W_guard = 0; }
static void i10(void) { W_screen_on = 0; }
static void i5a(void) { W_put(W_page, TIO_STOCK_NOTIF_CARD_SERVICE, NULL); }
static void i5b(void) { W_put(W_svc, TIO_STOCK_NOTIF_SVC_DISPLAY_TIMER, NULL); }
static void i6(void) { W_put(W_page, TIO_STOCK_NOTIF_CARD_OBJ, NULL); }
static void i7a(void) { W_focused = &W_other; }
static void i7b(void) { W_focused = NULL; }
static void i7c(void) { W_have_group = 0; }
static void i8(void) { W_editing = 0; }
static void i9a(void) { W_root.hidden = 1; }
static void i9b(void) { W_put(W_page, TIO_STOCK_NOTIF_CARD_ROOT, NULL); }
static void i11(void) { W_overlay = 1; }
static void i12a(void) { W_have_monitors = 0; }
static void i12b(void) { W_have_system = 0; }
static void i12c(void) { W_ota = 1; }
#endif

int main(void)
{
#if TIO_BOARD
  /* Everything true. */
  W_card(&W_other);
  CHECK(up());
  CHECK(n_guard == 1 && n_screen == 1 && n_group == 1 && n_focused == 1 && n_editing == 1 && n_flag == 1 && n_overlay == 1 &&
        n_monitors == 1 && n_system == 1 && n_ota == 1 && n_next == 0);
  W_card(&W_other);
  CHECK(tio_card_up_any());
  CHECK(n_next == 3 && n_type == 3);   /* the encoder is the third device: found after G */
  CHECK(tio_card_content_shown());

  /* The 14 inputs, each false alone. */
  false_alone("I1 no singleton", i1);
  false_alone("I2 no item", i2);
  false_alone("I3 kind 2 (suggestion)", i3a);
  false_alone("I3 kind 0", i3b);
  false_alone("I3 kind 3", i3c);
  false_alone("I4 not shown", i4);
  false_alone("I13 reply bar", i13);
  false_alone("G guard off", g);
  false_alone("I10 screen off", i10);
  false_alone("I5 no service", i5a);
  false_alone("I5 no display timer", i5b);
  false_alone("I6 no card object", i6);
  false_alone("I7 another object focused", i7a);
  false_alone("I7 nothing focused", i7b);
  false_alone("I7 no group", i7c);
  false_alone("I8 not editing", i8);
  false_alone("I9 root hidden", i9a);
  false_alone("I9 no root", i9b);
  false_alone("I11 wake overlay", i11);
  false_alone("I12 no monitors", i12a);
  false_alone("I12 no system object", i12b);
  false_alone("I12 OTA status", i12c);
  W_card(&W_other);
  CHECK(!tio_card_up(NULL));   /* no encoder in hand */

  /* Stage 1 false: no stub at all is called, the guard included (the "no call before the first card" proof). */
  void (*stage1[])(void) = {i1, i2, i3a, i4, i13};
  for (unsigned k = 0; k < sizeof stage1 / sizeof *stage1; k++) {
    W_card(&W_other);
    stage1[k]();
    W_reset_counts();
    CHECK(!up());
    CHECK(!tio_card_up_any());
    CHECK(W_calls() == 0);
  }

  /* The guard off: false after G, no stage-3 stub, no input-device walk. */
  W_card(&W_other);
  W_guard = 0;
  CHECK(!up());
  CHECK(!tio_card_up_any());
  CHECK(n_guard == 2 && W_calls() == 2);

  /* V false: the predicate stays true (the hold covers a smartflight card); paging's V is false. */
  W_card(&W_other);
  W_content.hidden = 1;
  CHECK(up());
  CHECK(!tio_card_content_shown());
  W_card(&W_other);
  W_put(W_page, TIO_STOCK_NOTIF_CARD_CONTENT, NULL);
  CHECK(up());
  CHECK(!tio_card_content_shown());
  tio_notif_page = NULL;
  CHECK(!tio_card_content_shown());

  /* A card on the display (the pages behind it): any kind, with or without the reply bar, the guard and the focus not asked;
     also while it slides out (the item gone, still shown). Not once the root is hidden or gone, whatever the shown byte says. */
  for (unsigned kind = 0; kind < 5; kind++)
    for (unsigned reply = 0; reply < 2; reply++) {
      W_card(&W_other);
      W_guard = W_editing = 0;
      W_focused = NULL;
      W_page[TIO_STOCK_NOTIF_CARD_KIND] = (uint8_t)kind;
      W_page[TIO_STOCK_NOTIF_CARD_REPLY] = (uint8_t)reply;
      CHECK(tio_card_on_screen() && n_flag == 1 && W_calls() == 1);
    }
  W_card(&W_other);
  i2();
  CHECK(tio_card_on_screen());
  void (*gone[])(void) = {i1, i4, i9a, i9b};
  for (unsigned k = 0; k < sizeof gone / sizeof *gone; k++) {
    W_card(&W_other);
    gone[k]();
    CHECK(!tio_card_on_screen() && W_calls() == n_flag);
  }

  /* The encoder walk: the first type-4 device; none of that type gives NULL. */
  W_reset_counts();
  CHECK(tio_indev_of_type(4u) == W_indev[2]);
  CHECK(tio_indev_of_type(2u) == W_indev[1]);
  CHECK(tio_indev_of_type(9u) == NULL);
  printf("notif_card_up_test (TIO_BOARD 1): %s\n", failures ? "FAILED" : "PASS");
#else
  /* A tree with TIO_BOARD 0 builds, guard() is false, and the predicate is false with stage 1 true, with no
     guard walk and no stage-3 call. */
  W_card(&W_other);
  CHECK(!up());
  CHECK(!tio_card_up_any());
  CHECK(n_guard == 0 && W_calls() == 0);
  printf("notif_card_up_test (TIO_BOARD 0): %s\n", failures ? "FAILED" : "PASS");
#endif
  free(W_page);
  return failures != 0;
}
