#ifndef TIO_TB_LIVE_H
#define TIO_TB_LIVE_H
/* Board: pure rules for the automatic Main's live items and its clock format.
 * No stock call, no LVGL, nothing allocates; host-tested in tests/board_v2_mainlay_test.c. The language's words come in
 * as arguments (tio_text keys in board.c / tb_main.c), so this header holds no CJK text.
 *
 * - 12-hour (format bit 0): the hour 1 to 12 with no leading zero; AM before noon, PM from noon.
 * - The event countdown: relevant when 0 < start - now < soon_min x 60 s, also while another event runs; the minutes left,
 *   rounded up.
 * - The timer: minutes and seconds left, the seconds rounded up.
 * - The next turn: the distance as the navigation title says it (10 m steps under 950 m, else one decimal of km), then the
 *   road.
 * - Weather: stock's icon mapper (read in stock's code, not checked against a captured weather push) and
 *   stock's Fahrenheit formula for unit 2. */
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>
#include "tb_text.h"
#include "tb_icons.h"

/* ---- the clock's format ---- */
/* The clock's text from local seconds: "HH:MM" (24-hour), or "H:MM" / "HH:MM" with the hour 1..12 (12-hour). *one_digit
 * (may be NULL) is set when the 12-hour hour has one digit. out holds 6 bytes. */
static inline void tb_clock_text_fmt(char *out, int64_t local, bool h12, bool *one_digit)
{
  uint32_t d = tb_u32_time(local) % (uint32_t)TB_DAY_SECONDS, h = d / 3600u, m = d / 60u % 60u;
  if (one_digit) *one_digit = false;
  if (!h12) { tb_hhmm(out, h, m); return; }
  h %= 12u;
  if (!h) h = 12u;
  size_t k = 0;
  if (h >= 10u) out[k++] = (char)('0' + h / 10u);
  else if (one_digit) *one_digit = true;
  out[k++] = (char)('0' + h % 10u);
  out[k++] = ':';
  tb_two(out + k, m);
  out[k + 2] = 0;
}
/* PM from 12:00 to 23:59. */
static inline bool tb_clock_pm(int64_t local) { return tb_u32_time(local) % (uint32_t)TB_DAY_SECONDS >= 12u * 3600u; }

/* ---- the event countdown ---- */
/* Whether the event that starts at local second start counts down now (soon_min 0: never). */
static inline bool tb_soon(int64_t start, int64_t now, unsigned soon_min)
{
  return soon_min > 0 && start - now > 0 && start - now < (int64_t)soon_min * 60;
}
/* The event that counts down now: the earliest local start for which tb_soon holds (the first such on a tie), else -1. An
 * event that runs, a whole-day one too, does not hide the next one. */
static inline int tb_soon_event(const TBEventTime *e, unsigned n, int64_t now, unsigned soon_min)
{
  int best = -1;
  int64_t best_start = 0;
  for (unsigned i = 0; i < n; i++) {
    int64_t s = tb_local(e[i].start, e[i].offset);
    if (!tb_soon(s, now, soon_min)) continue;
    if (best < 0 || s < best_start) { best = (int)i; best_start = s; }
  }
  return best;
}
/* The minutes left, rounded up (call only while tb_soon holds: 1 .. 120). */
static inline uint32_t tb_soon_minutes(int64_t start, int64_t now)
{
  int64_t s = start - now;
  return s <= 0 ? 0u : (uint32_t)((uint32_t)s + 59u) / 60u;
}
/* A text from a format of the language with "{n}" for a number ("in {n} min", "{n} 分钟后"). Returns the length. */
static inline size_t tb_fmt_n(char *out, size_t cap, const char *fmt, uint32_t n)
{
  size_t k = 0;
  if (!cap) return 0;
  out[0] = 0;
  for (const char *p = fmt; p && *p;) {
    if (p[0] == '{' && p[1] == 'n' && p[2] == '}') { k = tb_put_uint(out, k, cap, n); p += 3; continue; }
    if (k + 1 < cap) out[k++] = *p;
    p++;
  }
  out[k < cap ? k : cap - 1] = 0;
  return k;
}

/* ---- the focus timer ---- */
/* "MM:SS" left from milliseconds, the seconds rounded up; minutes above 99 read 99:59. out holds 6 bytes. */
static inline void tb_timer_text(char *out, uint32_t ms)
{
  uint32_t s = ms / 1000u + (ms % 1000u ? 1u : 0u);
  if (s > 99u * 60u + 59u) s = 99u * 60u + 59u;
  tb_two(out, s / 60u);
  out[2] = ':';
  tb_two(out + 3, s % 60u);
  out[5] = 0;
}

/* ---- the next turn ---- */
/* The distance number: under 950 m to the nearest 10 m ("300"), else km with one decimal ("1.2"). *km set for km. */
static inline size_t tb_turn_number(char *out, size_t cap, uint32_t m, bool *km)
{
  size_t k = 0;
  *km = m >= 950u;
  if (!*km) return tb_put_uint(out, 0, cap, (m + 5u) / 10u * 10u);
  uint32_t d = (m + 50u) / 100u;   /* tenths of a km */
  k = tb_put_uint(out, 0, cap, d / 10u);
  k = tb_put(out, k, cap, ".");
  return tb_put_uint(out, k, cap, d % 10u);
}
/* "300 m  Nanjing Rd": the distance in the language's unit format (metres or km, "{n}" the number), then two spaces (one
 * for a road with hanzi, as the design draws it) and the road. A road that is empty adds nothing. */
static inline size_t tb_turn_text(char *out, size_t cap, uint32_t m, const char *road, const char *fmt_m, const char *fmt_km)
{
  char num[16], dist[32];
  bool km;
  size_t k;
  (void)tb_turn_number(num, sizeof num, m, &km);
  const char *fmt = km ? fmt_km : fmt_m;
  k = 0;
  dist[0] = 0;
  for (const char *p = fmt; p && *p;) {
    if (p[0] == '{' && p[1] == 'n' && p[2] == '}') { k = tb_put(dist, k, sizeof dist, num); p += 3; continue; }
    if (k + 1 < sizeof dist) dist[k++] = *p;
    p++;
  }
  dist[k < sizeof dist ? k : sizeof dist - 1] = 0;
  k = tb_put(out, 0, cap, dist);
  if (road && *road) {
    bool wide = false;
    for (size_t i = 0; road[i];) if (tb_cp_px(tb_utf8_next(road, &i)) > 12) { wide = true; break; }
    k = tb_put(out, k, cap, wide ? " " : "  ");
    k = tb_put(out, k, cap, road);
  }
  return k;
}
/* The turn chip's value: the distance only. */
static inline size_t tb_turn_value(char *out, size_t cap, uint32_t m, const char *fmt_m, const char *fmt_km)
{
  return tb_turn_text(out, cap, m, NULL, fmt_m, fmt_km);
}

/* ---- weather ---- */
enum { TB_WX_SUN, TB_WX_MOON, TB_WX_PARTLY, TB_WX_CLOUD, TB_WX_RAIN, TB_WX_THUNDER, TB_WX_SNOW, TB_WX_FOG };
/* Stock's icon mapper (read in stock's code): its code groups, every other code cloud. */
static inline unsigned tb_wx_kind(int32_t code)
{
  if (code == 100) return TB_WX_SUN;
  if (code == 150) return TB_WX_MOON;
  if (code == 101) return TB_WX_PARTLY;
  if ((code >= 102 && code <= 104) || (code >= 151 && code <= 153)) return TB_WX_CLOUD;
  if (code >= 300 && code <= 318) {
    uint32_t bit = 1u << (code - 300);
    if (bit & 0xc2e3u) return TB_WX_RAIN;
    if (bit & 0x73d00u) return TB_WX_RAIN;    /* stock's heavy rain */
    if (bit & 0x1cu) return TB_WX_THUNDER;
  }
  if (code == 350 || code == 351 || code == 399) return TB_WX_RAIN;
  if ((code >= 400 && code <= 410) || code == 456 || code == 457 || code == 499) return TB_WX_SNOW;
  if ((code >= 500 && code <= 504) || (code >= 507 && code <= 515)) return TB_WX_FOG;
  return TB_WX_CLOUD;
}
static inline const char *tb_wx_icon(int32_t code)
{
  static const char *const icon[] = {TB_ICON_SUN_U8, TB_ICON_MOON_U8, TB_ICON_PARTLY_CLOUDY_U8, TB_ICON_CLOUD_U8, TB_ICON_RAIN_U8,
                                     TB_ICON_THUNDER_U8, TB_ICON_SNOW_U8, TB_ICON_FOG_U8};
  return icon[tb_wx_kind(code)];
}
/* An unsigned 64-bit value divided by 5, truncating (the module links no 64-bit division helper). */
static inline uint64_t tb_div5_u64(uint64_t v)
{
  uint64_t q = 0, r = 0;
  for (int i = 63; i >= 0; i--) {
    r = (r << 1) | ((v >> i) & 1u);
    if (r >= 5u) { r -= 5u; q |= (uint64_t)1 << i; }
  }
  return q;
}
#define TB_UNIT_FAHRENHEIT 2
/* Stock's formula for unit 2 (its temperature formatter): F = (9t + r) / 5 + 32, r = +2 when 9t >= 0 else -2, the division truncating
 * (C division, 64 bits), then clamped to int32. Any other unit: Celsius, as stored. */
static inline int32_t tb_wx_temp(int32_t t, int unit)
{
  if (unit != TB_UNIT_FAHRENHEIT) return t;
  int64_t v = (int64_t)t * 9;
  v += v >= 0 ? 2 : -2;
  int64_t q = v >= 0 ? (int64_t)tb_div5_u64((uint64_t)v) : -(int64_t)tb_div5_u64((uint64_t)(-v));
  q += 32;
  return q > INT32_MAX ? INT32_MAX : q < INT32_MIN ? INT32_MIN : (int32_t)q;
}
/* The chip's value: the number and the degree sign, no letter ("18°", "-3°"). A number of three columns or more ("-12",
 * "100") drops the sign, so the value always fits the chip's three columns (a four-column value would grow the
 * chip into the pager's zone or onto the battery chip's "100%"). out holds 16 bytes. */
static inline void tb_wx_text(char *out, size_t cap, int32_t t)
{
  size_t k = 0;
  if (t < 0) { k = tb_put(out, 0, cap, "-"); k = tb_put_uint(out, k, cap, (uint32_t)(-(int64_t)t)); }
  else k = tb_put_uint(out, 0, cap, (uint32_t)t);
  if (k < 3) (void)tb_put(out, k, cap, "\xc2\xb0");
}
/* The snapshot has weather: first stock's own has_data for current_weather, the icon code not
 * negative (DashboardRefreshCoordinator's has_data, type 100, reads the data's word +0x58, which is the weather's icon at
 * +0x10; stock's weather reset sets place "", temperature 0 and icon -1, and no weather frame ever sent leaves it so: without
 * this test a cloud at 0 degrees would be drawn then); and then a place or an icon code that is not 0 (a clear
 * push of place "" and icon 0 shows nothing). */
static inline bool tb_wx_have(const char *place, int32_t icon) { return icon >= 0 && ((place && place[0]) || icon != 0); }
/* At most 24 bytes of a place name, never cut inside a UTF-8 sequence; reads no byte past n (<= 24) of src. */
#define TB_WX_PLACE 24u
static inline void tb_wx_place(char *out, const char *src, size_t n)
{
  if (n > TB_WX_PLACE) n = TB_WX_PLACE;
  size_t k = 0;
  for (size_t i = 0; i < n; i++) out[i] = src ? src[i] : 0;
  k = n;
  /* Drop a trailing sequence that is not complete within the n bytes. */
  size_t start = k;
  while (start > 0 && ((uint8_t)out[start - 1] & 0xc0u) == 0x80u) start--;
  if (start > 0) {
    uint8_t lead = (uint8_t)out[start - 1];
    size_t need = lead < 0x80u ? 1 : (lead & 0xe0u) == 0xc0u ? 2 : (lead & 0xf0u) == 0xe0u ? 3 : (lead & 0xf8u) == 0xf0u ? 4 : 1;
    if (k - (start - 1) < need) k = start - 1;
  } else k = 0;
  for (size_t i = 0; i < k; i++) if ((uint8_t)out[i] < 0x20u) out[i] = ' ';
  out[k] = 0;
}

/* ---- recording ---- */
/* Stock's recorder state: 1 recording, 2 paused show the chip; 0 (no service), 3 (stopped) and anything else do not. */
static inline bool tb_rec_shows(int v) { return v == 1 || v == 2; }
#endif
