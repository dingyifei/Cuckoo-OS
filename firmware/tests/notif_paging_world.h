/* The stock model behind the card features' shared predicate (src/notif-v1/notif_card_up.c), for the TMG23 paging host
 * tests (notif_card_up_test.c, notif_card_up_guard_test.c, notif_scroll_test.c; built by notif_paging_host_test.py).
 *
 * The page is the Notification singleton: a zeroed heap block whose fields sit at the stock_layout.h offsets. The driver
 * builds these tests against a host copy of stock_layout.h with the pointer-field offsets doubled (a 64-bit pointer at the
 * stock +0x8 would cover the +0xc byte), so the code under test reads the same fields by the same macro names. Every stub
 * the predicate can call counts its calls; W_calls() is their sum. */
#ifndef NOTIF_PAGING_WORLD_H
#define NOTIF_PAGING_WORLD_H
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "stock_layout.h"

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #c); failures++; } } while (0)

void *volatile tio_notif_page;
typedef struct { int hidden; } WObj;
static WObj W_root, W_obj, W_content, W_other;
static uint8_t *W_page, W_svc[0x400], W_timer[16];
static uint8_t W_indev[3][16];
static const unsigned W_indev_type[3] = {1u, 2u, 4u};   /* keypad, a button pad, the encoder (LVGL types) */
static uint8_t W_group[16], W_monitors[16], W_system[16];
static int W_screen_on, W_overlay, W_ota, W_have_monitors, W_have_system, W_have_group, W_editing, W_guard;
static void *W_focused;
static int n_screen, n_overlay, n_flag, n_group, n_next, n_type, n_monitors, n_system, n_ota, n_focused, n_editing, n_guard;

static void W_put(uint8_t *base, uint32_t off, const void *p) { memcpy(base + off, &p, sizeof p); }
static void W_reset_counts(void)
{
  n_screen = n_overlay = n_flag = n_group = n_next = n_type = n_monitors = n_system = n_ota = n_focused = n_editing = n_guard = 0;
}
static int W_calls(void)
{
  return n_screen + n_overlay + n_flag + n_group + n_next + n_type + n_monitors + n_system + n_ota + n_focused + n_editing + n_guard;
}
/* A plain kind-1 card, shown and focused in editing mode, with the screen on, the guard on and every other input true. */
static void W_card(void *body_label)
{
  if (!W_page) W_page = calloc(1, 0x800);
  memset(W_page, 0, 0x800);
  memset(W_svc, 0, sizeof W_svc);
  W_root.hidden = W_obj.hidden = W_content.hidden = W_other.hidden = 0;
  W_put(W_page, TIO_STOCK_NOTIF_CARD_ROOT, &W_root);
  W_page[TIO_STOCK_NOTIF_CARD_SHOWN] = 1;
  W_put(W_page, TIO_STOCK_NOTIF_CARD_SERVICE, W_svc);
  W_put(W_page, TIO_STOCK_NOTIF_CARD_OBJ, &W_obj);
  W_page[TIO_STOCK_NOTIF_CARD_VALID] = 1;
  W_page[TIO_STOCK_NOTIF_CARD_KIND] = 1;
  W_page[TIO_STOCK_NOTIF_CARD_REPLY] = 0;
  W_put(W_page, TIO_STOCK_NOTIF_CARD_CONTENT, &W_content);
  W_put(W_page, TIO_STOCK_NOTIF_CARD_BODY, body_label);
  W_put(W_svc, TIO_STOCK_NOTIF_SVC_DISPLAY_TIMER, W_timer);
  W_svc[TIO_STOCK_NOTIF_SVC_FOCUS_SECONDS] = 10;
  tio_notif_page = W_page;
  W_screen_on = 1; W_overlay = 0; W_ota = 0; W_have_monitors = W_have_system = W_have_group = 1; W_editing = 1; W_guard = 1;
  W_focused = &W_obj;
  W_reset_counts();
}

bool focus_screen_on(void) { n_screen++; return W_screen_on; }
bool native_wake_overlay(void) { n_overlay++; return W_overlay; }
bool native_has_flag(void *obj, uint32_t flag)
{
  n_flag++;
  CHECK(flag == TIO_STOCK_OBJ_FLAG_HIDDEN);
  CHECK(obj == &W_root || obj == &W_content);
  return ((WObj *)obj)->hidden;
}
void *tgr_indev_group(void *indev) { n_group++; CHECK(indev == W_indev[2]); return W_have_group ? W_group : NULL; }
void *tgr_indev_next(void *indev)
{
  n_next++;
  if (!indev) return W_indev[0];
  for (int i = 0; i < 2; i++)
    if (indev == W_indev[i]) return W_indev[i + 1];
  return NULL;
}
unsigned tgr_indev_type(void *indev)
{
  n_type++;
  for (int i = 0; i < 3; i++)
    if (indev == W_indev[i]) return W_indev_type[i];
  return 0;
}
void *nav_monitors(void) { n_monitors++; return W_have_monitors ? W_monitors : NULL; }
void *fm_system(void *m) { n_system++; CHECK(m == W_monitors); return W_have_system ? W_system : NULL; }
unsigned tgr_ota_status(void *sys) { n_ota++; CHECK(sys == W_system); return (unsigned)W_ota; }
void *tio_lv_group_get_focused(void *g) { n_focused++; CHECK(g == W_group); return W_focused; }
bool tio_lv_group_get_editing(void *g) { n_editing++; CHECK(g == W_group); return W_editing; }
#ifndef WORLD_REAL_GUARD
bool tb_guard_on(void) { n_guard++; return W_guard; }
#endif
#endif
