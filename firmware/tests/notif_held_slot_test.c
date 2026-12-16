/* Host test for the knob paging's step record and control-block slot in the lock's heap state (TMG23; decomp
 * dirty/emu/tmg23-notif/paging DESIGN-R2.md rev 2.3.2, sections 5.1 and 5.6): the real lock_notif_held_slot of
 * src/lock-v1/lock_native.c, compiled with the lock it lives in. As tests/notif_lock_slot_test.c does, this file includes
 * tests/lock_native_test.c whole (its main renamed and never run), so lock_notif_held_slot, the static ui() it calls and
 * the anchor ui() walks are the shipped code; only the stock calls below them are stubbed, as there.
 *
 * Cases:
 * (a) no lock state: NULL, and nothing is made (no lock, no allocation);
 * (b) lock state present, no step record: NULL, and the record and the slot are untouched;
 * (c) the record set (the wheel hold's held read made this poll's step): &notif_ctl of that LockCtl, the record cleared;
 *     a second call in the same poll gives NULL (one held step pages at most once);
 * (d) the slot is zeroed at boot, keeps what the paging callback stores across the lock's own work (ticks, keys, a phone
 *     query, an unlock), and is found with the anchor displaced;
 * (e) the lock feature off (TLK_OFF): the slot exists and works the same (the lock switch is not a paging switch);
 * (f) a LockCtl made again (a new boot here): its slot is NULL and its record clear;
 * (g) lock_notif_gone_any, the removed notifications' list in the same state (notif-v1/notif_gone.h). */
#define main lock_native_test_main
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wreturn-type"   /* its main relies on main's implicit return 0; renamed, it is never called */
#include "lock_native_test.c"
#pragma clang diagnostic pop
#undef main

void **lock_notif_held_slot(bool *remainder);

static LockCtl *hs_boot_locked(void)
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
  assert(c->svc.lock.state == TLK_DARK && c->locked);
  return c;
}

static void case_a(void)
{
  reset_world(false);
  assert(!lock_anchor_any() && !tio_key_interceptors);
  assert(lock_notif_held_slot(NULL) == NULL);
  assert(!lock_anchor_any() && !tio_key_interceptors);   /* no lock was made for the paging callback */
}

static void case_b_c(void)
{
  LockCtl *c = hs_boot_locked();
  assert(c->card_step == 0 && c->notif_ctl == NULL);
  assert(lock_notif_held_slot(NULL) == NULL && c->card_step == 0 && c->notif_ctl == NULL);
  c->card_step = 1;
  void **slot = lock_notif_held_slot(NULL);
  assert(slot == &c->notif_ctl && c->card_step == 0);
  assert(lock_notif_held_slot(NULL) == NULL);   /* consumed */
  c->card_step = 1;
  assert(lock_notif_held_slot(NULL) == slot && c->card_step == 0);
  /* TMG24 F4: the kind of step: 1 a fresh step, 2 the kept remainder alone; a refusal leaves *remainder untouched */
  bool rem = true;
  c->card_step = 1;
  assert(lock_notif_held_slot(&rem) == slot && !rem && c->card_step == 0);
  c->card_step = 2;
  assert(lock_notif_held_slot(&rem) == slot && rem && c->card_step == 0);
  rem = false;
  assert(lock_notif_held_slot(&rem) == NULL && !rem);
}

static void case_d(void)
{
  LockCtl *c = hs_boot_locked();
  static char block[150];
  c->card_step = 1;
  void **slot = lock_notif_held_slot(NULL);
  assert(slot == &c->notif_ctl && *slot == NULL);
  *slot = block;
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
  assert(c->notif_ctl == block && c->card_step == 0);   /* the lock never touches the slot or sets the record */
  AnchorNode foreign = {.name = "foreign", .handler = NULL, .next = tio_key_interceptors};
  tio_key_interceptors = &foreign;
  assert(!lock_anchor_any());
  c->card_step = 1;
  assert(lock_notif_held_slot(NULL) == slot && *slot == block && c->card_step == 0);
  tio_key_interceptors = foreign.next;
}

static void case_e_f(void)
{
  reset_world(false);
  LockCtl *c = boot();
  assert(c->svc.lock.state == TLK_OFF && !c->locked);
  assert(lock_notif_held_slot(NULL) == NULL);
  c->card_step = 1;
  assert(lock_notif_held_slot(NULL) == &c->notif_ctl && c->card_step == 0);
  c->notif_ctl = c;   /* any pointer */
  reset_world(false);
  LockCtl *d = boot();
  assert(d->notif_ctl == NULL && d->card_step == 0 && lock_notif_held_slot(NULL) == NULL);
}

/* The removed notifications' list (notif-v1/notif_gone.h) lives in the same state: none without a lock state or with the
 * anchor displaced (any thread asks, so no list walk), empty at boot, and kept across the lock's own work. */
static void case_g(void)
{
  reset_world(false);
  assert(lock_notif_gone_any() == NULL && !lock_anchor_any());
  LockCtl *c = hs_boot_locked();
  NotifGone *g = lock_notif_gone_any(), none, kept;
  memset(&none, 0, sizeof none);
  assert(g == &c->notif_gone && !memcmp(g, &none, sizeof none));
  memset(g, 0x5a, sizeof *g);
  kept = *g;
  for (int i = 0; i < 8; i++) {
    ms += 250;
    do_tick();
  }
  ms += 100;
  key(TIO_STOCK_KEY_CONFIRM);
  TLKReply r = unlock();
  assert(r.result == TLK_R_OK && lock_notif_gone_any() == g && !memcmp(g, &kept, sizeof kept));
  AnchorNode foreign = {.name = "foreign", .handler = NULL, .next = tio_key_interceptors};
  tio_key_interceptors = &foreign;
  assert(lock_notif_gone_any() == NULL);
  tio_key_interceptors = foreign.next;
  assert(lock_notif_gone_any() == g);
}

int main(void)
{
  case_a();
  case_b_c();
  case_d();
  case_e_f();
  case_g();
  puts("PASS notif_held_slot: the real lock_notif_held_slot: no lock state gives NULL and makes no lock; without the step "
       "record NULL; with it &notif_ctl and the record cleared (one-shot); the slot is zeroed at boot, kept across the lock's "
       "own work and found with the anchor displaced; the same with TLK_OFF; a new LockCtl starts with both clear; "
       "lock_notif_gone_any: NULL without a lock state or with the anchor displaced, empty at boot, kept by the lock's work");
  return 0;
}
