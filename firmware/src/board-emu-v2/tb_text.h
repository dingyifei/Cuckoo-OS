#ifndef TIO_TB_TEXT_H
#define TIO_TB_TEXT_H
/* Board, stage 1 (BUILD-STAGE1.md sections 6 and 8): pure text rules, host-tested in tests/board_v2_text_test.c.
 * Clock text, date text from a broken-down time, event time text, the next-event pick, the all-day and tomorrow rules,
 * truncation by columns, count labels and the battery icon choice. No stock call here: board.c turns times into TBTm with
 * stock gmtime_r and passes the language's strings in. Nothing here allocates; every writer takes its buffer size. */
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

#define TB_DAY_SECONDS 86400
#define TB_ALLDAY_MIN 86340              /* stock's schedule card: 23:59, the shortest span that counts as a whole day */

/* The broken-down time board.c copies out of stock gmtime_r's struct tm. */
typedef struct { int32_t sec, min, hour, mday, mon, year, wday, yday; } TBTm;

/* ---- UTF-8 and columns ---- */
/* The next code point of s at *i (advancing *i); a broken sequence is read as one byte. */
static inline uint32_t tb_utf8_next(const char *s, size_t *i)
{
  const uint8_t *p = (const uint8_t *)s + *i;
  uint32_t c = p[0];
  unsigned n = c < 0x80u ? 0 : (c & 0xe0u) == 0xc0u ? 1 : (c & 0xf0u) == 0xe0u ? 2 : (c & 0xf8u) == 0xf0u ? 3 : 0;
  if (n) {
    uint32_t v = c & (0x3fu >> n);
    for (unsigned k = 1; k <= n; k++) {
      if ((p[k] & 0xc0u) != 0x80u) { n = 0; v = c; break; }
      v = (v << 6) | (p[k] & 0x3fu);
    }
    c = v;
  }
  *i += n + 1;
  return c;
}
/* Width of one code point in the 24 px pixel tables: a letter of the Latin table is one column (12 px); a hanzi, an icon
 * (U+E000 run) and anything else is two (24 px). The Latin table (font_tables.inc lat12 cmaps) holds U+0020..U+007E,
 * U+00A0..U+00AC, U+00AE..U+00FF and eight marks of U+2018..U+2027 (' ' " " and U+2024..U+2027, the ellipsis among them). */
static inline int tb_cp_px(uint32_t c)
{
  if ((c >= 0x20u && c <= 0x7eu) || (c >= 0xa0u && c <= 0xacu) || (c >= 0xaeu && c <= 0xffu)) return 12;
  if (c == 0x2018u || c == 0x2019u || c == 0x201cu || c == 0x201du || (c >= 0x2024u && c <= 0x2027u)) return 12;
  return 24;
}
static inline int tb_text_px(const char *s)
{
  int w = 0;
  for (size_t i = 0; s[i];) w += tb_cp_px(tb_utf8_next(s, &i));
  return w;
}
#define TB_ELLIPSIS "\xe2\x80\xa6"         /* U+2026, one column in lat24 */
#define TB_ELLIPSIS_PX 12
/* Copy s to out so it fits max_px: as it is when it fits, else cut at a code point so that it fits max_px - 12 and add "…".
 * out holds at least cap bytes; the copy also stops at cap - 4 bytes. Returns the drawn width. */
static inline int tb_fit(const char *s, int max_px, char *out, size_t cap)
{
  size_t i = 0, keep = 0;
  int w = 0, cut_w = 0;
  bool cut = false;
  if (!cap) return 0;
  if (!s) s = "";
  if (tb_text_px(s) <= max_px) {
    while (s[i] && i + 1 < cap) {
      size_t j = i;
      (void)tb_utf8_next(s, &j);
      if (j + 1 > cap) break;
      while (i < j) { out[i] = s[i]; i++; }
    }
    out[i] = 0;
    return tb_text_px(out);
  }
  while (s[i]) {
    size_t j = i;
    int cw = tb_cp_px(tb_utf8_next(s, &j));
    if (cut_w + cw > max_px - TB_ELLIPSIS_PX || j + sizeof TB_ELLIPSIS > cap) { cut = true; break; }
    cut_w += cw;
    keep = j;
    i = j;
  }
  for (i = 0; i < keep; i++) out[i] = s[i];
  w = cut_w;
  if (cut && max_px >= TB_ELLIPSIS_PX && keep + sizeof TB_ELLIPSIS <= cap) {
    for (size_t k = 0; k < sizeof TB_ELLIPSIS; k++) out[keep + k] = TB_ELLIPSIS[k];
    return w + TB_ELLIPSIS_PX;
  }
  out[keep] = 0;
  return w;
}

/* ---- small writers ---- */
static inline size_t tb_put(char *out, size_t k, size_t cap, const char *s)
{
  while (s && *s && k + 1 < cap) out[k++] = *s++;
  if (cap) out[k < cap ? k : cap - 1] = 0;
  return k;
}
static inline size_t tb_put_uint(char *out, size_t k, size_t cap, uint32_t v)
{
  char d[10];
  unsigned n = 0;
  do { d[n++] = (char)('0' + v % 10u); v /= 10u; } while (v && n < sizeof d);
  while (n && k + 1 < cap) out[k++] = d[--n];
  if (cap) out[k < cap ? k : cap - 1] = 0;
  return k;
}
static inline void tb_two(char *p, uint32_t v) { p[0] = (char)('0' + (v / 10u) % 10u); p[1] = (char)('0' + v % 10u); }
/* "HH:MM", 24-hour, from an hour and a minute. out holds 6 bytes. */
static inline void tb_hhmm(char *out, uint32_t hour, uint32_t min)
{
  tb_two(out, hour % 24u);
  out[2] = ':';
  tb_two(out + 3, min % 60u);
  out[5] = 0;
}
/* Local seconds since 1970 as 32 bits for the clock and the minute count (the module has no 64-bit divide: the AP link has no
 * __aeabi_ldivmod). Exact from 1970 to 2106; before 1970 reads as 1970-01-01 00:00, after 2106 as the last second. The
 * date never goes through this: it takes the full 64-bit value through stock gmtime_r. */
static inline uint32_t tb_u32_time(int64_t local)
{
  return local < 0 ? 0u : local > (int64_t)0xffffffffu ? 0xffffffffu : (uint32_t)local;
}
/* The clock "HH:MM" from local seconds since 1970. */
static inline void tb_clock_text(char *out, int64_t local)
{
  uint32_t d = tb_u32_time(local) % (uint32_t)TB_DAY_SECONDS;
  tb_hhmm(out, d / 3600u, d / 60u % 60u);
}
/* Local minutes since 1970: what the tick compares (one redraw a minute). A change of day is minute / 1440. */
static inline uint32_t tb_minute_of(int64_t local) { return tb_u32_time(local) / 60u; }
#define TB_MINUTES_PER_DAY 1440u

/* The date from a broken-down time and a format of the language: "{w}" the weekday name, "{d}" the day of the month,
 * "{m}" the month name. en "{w} {d} {m}" -> "Fri 4 Dec"; zh "{m}{d}日 {w}" -> "12月4日 周五". wd[7] from Sunday, mon[12]
 * from January. Returns the length. */
static inline size_t tb_date_text(char *out, size_t cap, const TBTm *tm, const char *fmt, const char *const wd[7],
                                  const char *const mon[12])
{
  size_t k = 0;
  if (!cap) return 0;
  out[0] = 0;
  for (const char *p = fmt; p && *p;) {
    if (p[0] == '{' && p[1] && p[2] == '}') {
      if (p[1] == 'w') k = tb_put(out, k, cap, tm->wday >= 0 && tm->wday < 7 ? wd[tm->wday] : "");
      else if (p[1] == 'd') k = tb_put_uint(out, k, cap, (uint32_t)(tm->mday > 0 ? tm->mday : 0));
      else if (p[1] == 'm') k = tb_put(out, k, cap, tm->mon >= 0 && tm->mon < 12 ? mon[tm->mon] : "");
      p += 3;
      continue;
    }
    if (k + 1 < cap) out[k++] = *p;
    p++;
  }
  out[k] = 0;
  return k;
}
/* "To-do 4": a label, a space and a count. */
static inline size_t tb_count_text(char *out, size_t cap, const char *label, uint32_t n)
{
  size_t k = tb_put(out, 0, cap, label);
  k = tb_put(out, k, cap, " ");
  return tb_put_uint(out, k, cap, n);
}

/* Stage 3a: "Brightness 6/17" (a label, a space, the level, "/", the top), or "6/17" for an empty label. */
static inline size_t tb_level_text(char *out, size_t cap, const char *label, unsigned level, unsigned top)
{
  size_t k = 0;
  if (cap) out[0] = 0;
  if (label && *label) { k = tb_put(out, k, cap, label); k = tb_put(out, k, cap, " "); }
  k = tb_put_uint(out, k, cap, level);
  k = tb_put(out, k, cap, "/");
  return tb_put_uint(out, k, cap, top);
}

/* ---- events (section 6, "Event rules", following stock's schedule card) ---- */
typedef struct { uint32_t start, end; int32_t offset; uint8_t tomorrow; } TBEventTime;
/* Local time: the UTC u32 zero-extended plus the event's own signed offset, as 64 bits. */
static inline int64_t tb_local(uint32_t utc, int32_t offset) { return (int64_t)utc + (int64_t)offset; }
/* Main's next event: among events whose local end is after now, the smallest local start (the first such on a tie). -1 if
 * none is left. */
static inline int tb_next_event(const TBEventTime *e, unsigned n, int64_t now)
{
  int best = -1;
  int64_t best_start = 0;
  for (unsigned i = 0; i < n; i++) {
    int64_t s = tb_local(e[i].start, e[i].offset), f = tb_local(e[i].end, e[i].offset);
    if (f <= now) continue;
    if (best < 0 || s < best_start) { best = (int)i; best_start = s; }
  }
  return best;
}
/* A whole-day event: its local start is at 00:00 and it lasts at least 86,340 s. */
static inline bool tb_all_day(const TBEventTime *e, const TBTm *local_start)
{
  return local_start->hour == 0 && local_start->min == 0 &&
         tb_local(e->end, e->offset) - tb_local(e->start, e->offset) >= TB_ALLDAY_MIN;
}
/* A "tomorrow" event: its tomorrow byte is set and its local day differs from today's (year or day of year). */
static inline bool tb_tomorrow(const TBEventTime *e, const TBTm *local_start, const TBTm *today)
{
  return e->tomorrow && (local_start->year != today->year || local_start->yday != today->yday);
}
/* TMG24: the day marker before a "tomorrow" event's title (tio_text TT_NAV_TOMORROW: "tmrw ", or the two hanzi for
 * "tomorrow" and a space, 7 bytes) is at most this many bytes. A title buffer holds the stored title (TB_TXT) plus this,
 * so the marker never cuts the stored title short; the drawn width is cut later by columns (tb_fit), at the title's end. */
#define TB_DAY_MARK_MAX 8u
/* The title an event shows: for a "tomorrow" event (tb_tomorrow) the marker and then the title, written to out (cap
 * bytes); any other event its title as it is (out unused). Returns the text to draw. */
static inline const char *tb_day_title(char *out, size_t cap, const char *title, bool tomorrow, const char *mark)
{
  if (!title) title = "";
  if (!tomorrow || !cap) return title;
  size_t k = tb_put(out, 0, cap, mark);
  (void)tb_put(out, k, cap, title);
  return out;
}
/* The time column: "HH:MM" of the local start, or empty for a whole-day event. out holds 6 bytes. */
static inline void tb_event_time_text(char *out, const TBEventTime *e, const TBTm *local_start)
{
  if (tb_all_day(e, local_start)) { out[0] = 0; return; }
  tb_hhmm(out, (uint32_t)local_start->hour, (uint32_t)local_start->min);
}

/* ---- battery (section 6, status row) ---- */
/* Icon index into the icon run (pixel-icons.txt order): batt-0 up to 10 %, batt-1 up to 35, batt-2 up to 60, batt-3 up to
 * 85, batt-4 above; batt-charge while charging; unknown (outside 0..100) batt-0. Returns 0..4, or 5 for charging. */
enum { TB_BATT_0, TB_BATT_1, TB_BATT_2, TB_BATT_3, TB_BATT_4, TB_BATT_CHARGE };
static inline unsigned tb_batt_icon(int level, bool charging)
{
  if (charging) return TB_BATT_CHARGE;
  if (level < 0 || level > 100 || level <= 10) return TB_BATT_0;
  return level <= 35 ? TB_BATT_1 : level <= 60 ? TB_BATT_2 : level <= 85 ? TB_BATT_3 : TB_BATT_4;
}
/* At 20 % and under the chip is drawn high, else mid; unknown is mid. */
static inline bool tb_batt_low(int level) { return level >= 0 && level <= 20; }
/* "80%", "--" when unknown. out holds 5 bytes. */
static inline void tb_batt_text(char *out, int level)
{
  if (level < 0 || level > 100) { out[0] = '-'; out[1] = '-'; out[2] = 0; return; }
  size_t k = tb_put_uint(out, 0, 5, (uint32_t)level);
  (void)tb_put(out, k, 5, "%");
}
#endif
