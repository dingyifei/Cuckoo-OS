/* The dashboard layout's model on the phone (BoardRecord.h). */
#include "BoardRecord.h"
#include "BoardClockBox.h"
#include <string.h>

#define PAGES_MAX (TB_REC_SIDE_MAX * 2u + TB_REC_LAYER2_MAX + 1u)
#define PAGES_AT (TB_REC_HEADER + TB_REC_MAIN)
_Static_assert(sizeof(TIOBoardPage) == TB_REC_PAGE + TB_REC_BLOCKS_MAX * sizeof(TBBlock), "a page has no padding: memcmp compares it");
_Static_assert(sizeof(TIOBoardLayout) == 2 + 9 + 6 + 2 * TB_REC_SLOT_BYTES + 3 + PAGES_MAX * sizeof(TIOBoardPage), "nor has a layout");
_Static_assert(PAGES_AT + PAGES_MAX * (TB_REC_PAGE + TB_REC_BLOCKS_MAX * TB_REC_BLOCK) + TB_REC_CRC <= TB_REC_MAX, "the largest layout fits a record");

static size_t refuse(unsigned *code, size_t *off, unsigned why, size_t at)
{
  if (code) *code = why;
  if (off) *off = at;
  return 0;
}
static size_t page_size(unsigned blocks) { return TB_REC_PAGE + TB_REC_BLOCK * (size_t)blocks; }
/* The layout's pages in the record's order; the counts are good. */
static unsigned in_order(const TIOBoardLayout *l, const TIOBoardPage *pages[PAGES_MAX])
{
  unsigned n = 0;
  if (l->main_mode) pages[n++] = &l->main_page;
  for (unsigned i = 0; i < l->nl; i++) pages[n++] = &l->left[i];
  for (unsigned i = 0; i < l->nr; i++) pages[n++] = &l->right[i];
  for (unsigned i = 0; i < l->n2; i++) pages[n++] = &l->layer2[i];
  return n;
}
size_t tio_board_encode(const TIOBoardLayout *l, uint32_t gen, uint8_t out[TB_REC_MAX], unsigned *code, size_t *off)
{
  const TIOBoardPage *pages[PAGES_MAX];
  size_t at = PAGES_AT, stop = 0;
  /* The counts index arrays, and a cell and a span share a byte: a larger number would come out as another good one. */
  if (l->nl > TB_REC_SIDE_MAX) return refuse(code, off, TB_CHK_COUNTS, TB_REC_NLEFT);
  if (l->nr > TB_REC_SIDE_MAX) return refuse(code, off, TB_CHK_COUNTS, TB_REC_NRIGHT);
  if (l->n2 > TB_REC_LAYER2_MAX) return refuse(code, off, TB_CHK_COUNTS, TB_REC_NLAYER2);
  unsigned n = in_order(l, pages);
  for (unsigned i = 0; i < n; i++) {
    const TIOBoardPage *pg = pages[i];
    if (pg->n > TB_REC_BLOCKS_MAX) return refuse(code, off, TB_CHK_PAGE, at);
    for (unsigned k = 0; k < pg->n; k++) {
      const TBBlock *b = &pg->block[k];
      if (b->row > 15 || b->col > 15 || b->rows > 15 || b->cols > 15) return refuse(code, off, TB_CHK_PAGE, at + page_size(k));
    }
    at += page_size(pg->n);
  }
  memset(out, 0, PAGES_AT);
  memcpy(out, "TBC1", 4);
  out[TB_REC_VER] = TB_REC_VERSION;
  out[TB_REC_FLAGS] = l->flags;
  out[TB_REC_NLEFT] = l->nl; out[TB_REC_NRIGHT] = l->nr; out[TB_REC_NLAYER2] = l->n2;
  memcpy(out + TB_REC_BEYOND_L, l->beyond_l, 2);
  memcpy(out + TB_REC_BEYOND_R, l->beyond_r, 2);
  memcpy(out + TB_REC_BEYOND_L2, l->beyond_l2, 2);
  memcpy(out + TB_REC_EDGE, l->edge, 2);
  for (unsigned i = 0; i < 4; i++) out[TB_REC_GENERATION + i] = (uint8_t)(gen >> (8 * i));
  out[TB_REC_MAIN_MODE] = l->main_mode;
  out[TB_REC_MAIN_ITEMS] = (uint8_t)l->items; out[TB_REC_MAIN_ITEMS + 1] = (uint8_t)(l->items >> 8);
  out[TB_REC_MAIN_SOON] = l->soon;
  memcpy(out + TB_REC_MAIN_CLOCK, l->clock, sizeof l->clock);
  memcpy(out + TB_REC_MAIN_SLOTS, l->slot, sizeof l->slot);
  at = PAGES_AT;
  for (unsigned i = 0; i < n; i++) {
    const TIOBoardPage *pg = pages[i];
    uint8_t *p = out + at;
    p[0] = pg->grid; p[1] = pg->n; p[2] = pg->title; p[3] = pg->status;
    for (unsigned k = 0; k < pg->n; k++) {
      const TBBlock *b = &pg->block[k];
      uint8_t *q = p + page_size(k);
      q[0] = b->type; q[1] = (uint8_t)(b->row << 4 | b->col); q[2] = (uint8_t)(b->rows << 4 | b->cols); q[3] = b->arg;
    }
    at += page_size(pg->n);
  }
  uint16_t crc = tb_crc16(out, at);
  out[at] = (uint8_t)crc; out[at + 1] = (uint8_t)(crc >> 8);
  at += TB_REC_CRC;
  unsigned why = tb_record_check(out, at, 0, &stop);
  if (why) return refuse(code, off, why, stop);
  (void)refuse(code, off, TB_CHK_OK, 0);
  return at;
}
static void take(TIOBoardPage *to, const TBPage *from)
{
  to->grid = from->grid; to->title = from->title; to->status = from->status; to->n = from->n;
  for (unsigned i = 0; i < from->n; i++) to->block[i] = tb_block(from, i);
}
bool tio_board_decode(const uint8_t *rec, size_t n, TIOBoardLayout *l, unsigned *code, size_t *off)
{
  size_t stop = 0;
  unsigned why = tb_record_check(rec, n, 0, &stop);
  TBPage pg;
  (void)refuse(code, off, why, stop);
  if (why) return false;
  memset(l, 0, sizeof *l);
  l->flags = rec[TB_REC_FLAGS];
  memcpy(l->beyond_l, rec + TB_REC_BEYOND_L, 2);
  memcpy(l->beyond_r, rec + TB_REC_BEYOND_R, 2);
  memcpy(l->beyond_l2, rec + TB_REC_BEYOND_L2, 2);
  memcpy(l->edge, rec + TB_REC_EDGE, 2);
  l->main_mode = rec[TB_REC_MAIN_MODE];
  l->items = tb_strip_items(rec);
  l->soon = rec[TB_REC_MAIN_SOON];
  memcpy(l->clock, rec + TB_REC_MAIN_CLOCK, sizeof l->clock);
  memcpy(l->slot, rec + TB_REC_MAIN_SLOTS, sizeof l->slot);
  l->nl = rec[TB_REC_NLEFT]; l->nr = rec[TB_REC_NRIGHT]; l->n2 = rec[TB_REC_NLAYER2];
  if (tb_strip_main(rec, &pg)) take(&l->main_page, &pg);
  for (int i = 0; i < l->nl; i++) if (tb_strip_side(rec, i - l->nl, &pg)) take(&l->left[i], &pg);
  for (int i = 0; i < l->nr; i++) if (tb_strip_side(rec, i + 1, &pg)) take(&l->right[i], &pg);
  for (int i = 0; i < l->n2; i++) if (tb_strip_l2(rec, i + 1, &pg)) take(&l->layer2[i], &pg);
  return true;
}
void tio_board_default(TIOBoardLayout *l)
{
  size_t n = 0;
  const uint8_t *rec = tb_strip_default(&n);
  if (!tio_board_decode(rec, n, l, NULL, NULL)) memset(l, 0, sizeof *l);   /* never: the glasses' own record passes their check */
}
bool tio_board_same(const uint8_t *a, size_t na, const uint8_t *b, size_t nb)
{
  if (na != nb) return false;
  if (!na) return true;
  if (na < TB_REC_MIN) return memcmp(a, b, na) == 0;
  return memcmp(a, b, TB_REC_GENERATION) == 0 &&
         memcmp(a + TB_REC_MAIN_MODE, b + TB_REC_MAIN_MODE, na - TB_REC_CRC - TB_REC_MAIN_MODE) == 0;
}

TIOBoardPlace tio_board_place(const uint8_t *rec, size_t n, size_t off)
{
  TIOBoardPlace none = {TIO_AT_LAYOUT, 0, -1}, r = none;
  if (!rec || n < TB_REC_MIN || off >= n - TB_REC_CRC) return none;
  if (off < PAGES_AT) {
    if (off == TB_REC_FLAGS || (off >= TB_REC_BEYOND_L && off < TB_REC_BEYOND_R + 2) || off == TB_REC_EDGE || off == TB_REC_EDGE + 1 ||
        off == TB_REC_BEYOND_L2 || off == TB_REC_BEYOND_L2 + 1)
      r.at = TIO_AT_CONTROLS;
    else if (off >= TB_REC_MAIN_SLOTS) { r.at = TIO_AT_MAIN_BLOCKS; r.block = (int8_t)((off - TB_REC_MAIN_SLOTS) / TB_REC_SLOT_BYTES); }
    else if (off >= TB_REC_MAIN_CLOCK) r.at = TIO_AT_CLOCK;
    else if (off >= TB_REC_MAIN_ITEMS) r.at = TIO_AT_ITEMS;
    return r;
  }
  /* The pages, as far as the record goes: it may be one that the glasses refused. */
  const struct { uint8_t at; unsigned n; } part[] = {
    {TIO_AT_MAIN_PAGE, rec[TB_REC_MAIN_MODE] ? 1u : 0u}, {TIO_AT_LEFT, rec[TB_REC_NLEFT]}, {TIO_AT_RIGHT, rec[TB_REC_NRIGHT]},
    {TIO_AT_LAYER2, rec[TB_REC_NLAYER2]}};
  size_t at = PAGES_AT, end = n - TB_REC_CRC;
  for (unsigned k = 0; k < sizeof part / sizeof *part; k++)
    for (unsigned i = 0; i < part[k].n; i++) {
      if (end - at < TB_REC_PAGE) return none;
      size_t size = page_size(rec[at + 1]);
      if (off < at + size) {
        size_t block = off < at + TB_REC_PAGE ? 0 : (off - at - TB_REC_PAGE) / TB_REC_BLOCK;
        if (block >= TB_REC_BLOCKS_MAX) return none;
        r.at = part[k].at; r.page = (uint8_t)i;
        if (off >= at + TB_REC_PAGE) r.block = (int8_t)block;
        return r;
      }
      if (size > end - at) return none;
      at += size;
    }
  return none;
}

static bool shows_events(unsigned type) { return type == TB_BLK_EVENT || type == TB_BLK_SCHED_LIST; }
static bool shows_todos(unsigned type) { return type == TB_BLK_TODO1 || type == TB_BLK_TODO_LIST; }
/* A block of such a kind on a page or in a slot, or the items of Main that show the same. */
static bool uses(const TIOBoardLayout *l, bool (*shows)(unsigned), bool item)
{
  const TIOBoardPage *pages[PAGES_MAX];
  unsigned n = in_order(l, pages);
  for (unsigned i = 0; i < n; i++)
    for (unsigned k = 0; k < pages[i]->n; k++) if (shows(pages[i]->block[k].type)) return true;
  if (l->main_mode) return false;   /* a hand-made Main is drawn from its page: the slots and the items wait */
  for (unsigned i = 0; i < 2; i++) if (l->slot[i][0] && shows(l->slot[i][1])) return true;
  return item;
}
bool tio_board_uses_schedule(const TIOBoardLayout *l) { return uses(l, shows_events, (l->items & TB_ITEM_EVENT) || ((l->items & TB_ITEM_SOON) && l->soon)); }
bool tio_board_uses_todos(const TIOBoardLayout *l) { return uses(l, shows_todos, l->items & TB_ITEM_TODO); }
TBClockPick tio_board_clock_drawn(const TIOBoardLayout *l)
{
  uint8_t rec[PAGES_AT] = {0};
  int w, h;
  uint16_t trace = 0;
  memcpy(rec + TB_REC_MAIN_CLOCK, l->clock, sizeof l->clock);
  return tb_ml_clock(rec, tio_board_clock_box, NULL, &w, &h, &trace);
}

/* A side's pages and their count; NULL for no side. */
static TIOBoardPage *side_of(TIOBoardLayout *l, int side, uint8_t **n)
{
  if (side == TIO_SIDE_LEFT) { *n = &l->nl; return l->left; }
  if (side == TIO_SIDE_RIGHT) { *n = &l->nr; return l->right; }
  return NULL;
}
int tio_board_page_add(TIOBoardLayout *l, int side, unsigned grid)
{
  uint8_t *n;
  TIOBoardPage *pages = side_of(l, side, &n);
  if (!pages || *n >= TB_REC_SIDE_MAX || grid >= TB_GRID_COUNT) return -1;
  int i = side == TIO_SIDE_LEFT ? 0 : *n;
  if (side == TIO_SIDE_LEFT) memmove(pages + 1, pages, *n * sizeof *pages);
  memset(&pages[i], 0, sizeof *pages);
  pages[i].grid = (uint8_t)grid;
  pages[i].status = TB_STATUS_TIME;
  (*n)++;
  return i;
}
bool tio_board_page_remove(TIOBoardLayout *l, int side, int i)
{
  uint8_t *n;
  TIOBoardPage *pages = side_of(l, side, &n);
  if (!pages || *n > TB_REC_SIDE_MAX || i < 0 || i >= *n) return false;
  memmove(pages + i, pages + i + 1, (size_t)(*n - 1 - i) * sizeof *pages);
  (*n)--;
  memset(&pages[*n], 0, sizeof *pages);
  return true;
}
bool tio_board_page_move(TIOBoardLayout *l, int side, int from, int to)
{
  uint8_t *n;
  TIOBoardPage *pages = side_of(l, side, &n), moved;
  if (!pages || *n > TB_REC_SIDE_MAX || from < 0 || from >= *n || to < 0 || to >= *n) return false;
  moved = pages[from];
  if (from < to) memmove(pages + from, pages + from + 1, (size_t)(to - from) * sizeof *pages);
  else memmove(pages + to + 1, pages + to, (size_t)(from - to) * sizeof *pages);
  pages[to] = moved;
  return true;
}
bool tio_board_block_ok(const TIOBoardPage *page, const TBBlock *b, int except)
{
  TBRect r;
  bool replaces = except >= 0 && except < page->n;
  if (page->n > TB_REC_BLOCKS_MAX || (page->n == TB_REC_BLOCKS_MAX && !replaces)) return false;
  if (!tb_span(page->grid, b->row, b->col, b->rows, b->cols, &r) || b->type >= TB_BLK_KINDS) return false;
  for (int i = 0; i < page->n; i++) {
    const TBBlock *o = &page->block[i];
    if (i != except && b->row < o->row + o->rows && o->row < b->row + b->rows && b->col < o->col + o->cols && o->col < b->col + b->cols)
      return false;
  }
  return tb_check_arg(b->type, b->arg, 0) && tb_check_size(page->grid, b);
}
bool tio_board_block_put(TIOBoardPage *page, const TBBlock *b, int replace)
{
  TBBlock put = *b;   /* b may be a block of this page */
  if (replace < -1 || replace >= page->n || !tio_board_block_ok(page, &put, replace)) return false;
  page->block[replace < 0 ? page->n++ : replace] = put;
  return true;
}
bool tio_board_block_remove(TIOBoardPage *page, int i)
{
  if (page->n > TB_REC_BLOCKS_MAX || i < 0 || i >= page->n) return false;
  memmove(page->block + i, page->block + i + 1, (size_t)(page->n - 1 - i) * sizeof *page->block);
  page->n--;
  memset(&page->block[page->n], 0, sizeof *page->block);
  return true;
}
