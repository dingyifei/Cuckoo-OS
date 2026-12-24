/* The board: the pure text rules of src/board-emu-v2/tb_text.h and the board strings of tio_text.
 * Host only: no device, no stock bytes.
 *
 * Run from the repository root:
 *   cc -std=c11 -Wall -Wextra -Werror -fsanitize=address,undefined -g -I firmware/src firmware/tests/board_v2_text_test.c \
 *      firmware/src/common-v1/tio_text.c -o <scratch>/board_v2_text_test && <scratch>/board_v2_text_test */
#include <stdio.h>
#include <string.h>
#include <time.h>
#include "board-emu-v2/tb_text.h"
#include "common-v1/tio_text.h"

static int fails, checks;
#define CHECK(c) do { checks++; if (!(c)) { printf("FAIL line %d: %s\n", __LINE__, #c); fails++; } } while (0)
#define CHECK_STR(a, b) do { checks++; if (strcmp((a), (b))) { printf("FAIL line %d: \"%s\" != \"%s\"\n", __LINE__, (a), (b)); fails++; } } while (0)

/* The host's own gmtime_r stands in for stock's (both are plain proleptic Gregorian UTC). */
static TBTm tm_of(int64_t t)
{
  time_t tt = (time_t)t;
  struct tm s;
  TBTm o;
  gmtime_r(&tt, &s);
  o.sec = s.tm_sec; o.min = s.tm_min; o.hour = s.tm_hour; o.mday = s.tm_mday; o.mon = s.tm_mon; o.year = s.tm_year;
  o.wday = s.tm_wday; o.yday = s.tm_yday;
  return o;
}
static int64_t utc(int y, int mo, int d, int h, int mi)
{
  struct tm s = {0};
  s.tm_year = y - 1900; s.tm_mon = mo - 1; s.tm_mday = d; s.tm_hour = h; s.tm_min = mi;
  return (int64_t)timegm(&s);
}
static void date(char *out, size_t cap, int64_t t, unsigned lang)
{
  const char *wd[7], *mon[12];
  for (unsigned i = 0; i < 7; i++) wd[i] = tio_text(TT_BOARD_WD_0 + i, lang);
  for (unsigned i = 0; i < 12; i++) mon[i] = tio_text(TT_BOARD_MON_0 + i, lang);
  TBTm tm = tm_of(t);
  (void)tb_date_text(out, cap, &tm, tio_text(TT_BOARD_DATE, lang), wd, mon);
}

static void truncation(void)
{
  static const int widths[] = {152, 208, 388, 440};
  static const char *const samples[] = {
    "Prepare slides for Monday's design review and the budget sheet",                /* Latin */
    "\xe6\x95\xb4\xe7\x90\x86\xe5\x91\xa8\xe4\xb8\x80\xe6\x96\xb9\xe6\xa1\x88\xe8\xaf\x84\xe5\xae\xa1\xe7\x9a\x84\xe5\xb9\xbb\xe7\x81\xaf\xe7\x89\x87\xe5\x92\x8c\xe9\xa2\x84\xe7\xae\x97\xe8\xa1\xa8\xe6\xa0\xbc\xe8\xbf\x98\xe6\x9c\x89\xe4\xb8\x8b\xe5\x91\xa8", /* hanzi */
    "Q4 \xe6\x96\xb9\xe6\xa1\x88 review \xe5\x92\x8c budget \xe8\xa1\xa8\xe6\xa0\xbc for Monday \xe8\xaf\x84\xe5\xae\xa1",       /* mixed */
  };
  char out[80];
  for (unsigned s = 0; s < 3; s++)
    for (unsigned w = 0; w < 4; w++) {
      int got = tb_fit(samples[s], widths[w], out, sizeof out);
      int full = tb_text_px(samples[s]);
      CHECK(got == tb_text_px(out));
      CHECK(got <= widths[w]);
      if (full <= widths[w]) CHECK_STR(out, samples[s]);
      else {
        size_t n = strlen(out);
        CHECK(n >= 3 && strcmp(out + n - 3, TB_ELLIPSIS) == 0);
        CHECK(got > widths[w] - 24);                   /* nothing more fits: the next code point would not */
        CHECK(strncmp(out, samples[s], n - 3) == 0);   /* a prefix, cut at a code point */
      }
    }
  /* Exact cuts. Latin at 152: 152 - 12 = 140 -> 11 letters + "…". */
  (void)tb_fit(samples[0], 152, out, sizeof out); CHECK_STR(out, "Prepare sli" TB_ELLIPSIS);
  /* Hanzi at 208: 196 / 24 = 8 hanzi + "…" (the reference picture's "整理周一方案评审…"). */
  (void)tb_fit(samples[1], 208, out, sizeof out);
  CHECK_STR(out, "\xe6\x95\xb4\xe7\x90\x86\xe5\x91\xa8\xe4\xb8\x80\xe6\x96\xb9\xe6\xa1\x88\xe8\xaf\x84\xe5\xae\xa1" TB_ELLIPSIS);
  CHECK(tb_text_px(out) == 8 * 24 + 12);
  /* Mixed at 152: "Q4 " (36) + 方案 (48) + " review " (96) is 180 > 140: "Q4 方案 rev" is 36 + 48 + 48 = 132, then "i" -> 144 > 140. */
  (void)tb_fit(samples[2], 152, out, sizeof out); CHECK_STR(out, "Q4 \xe6\x96\xb9\xe6\xa1\x88 rev" TB_ELLIPSIS);
  /* A hanzi that would end past the limit is left out whole: 11 columns free after "abcdefghij" -> no room for one hanzi. */
  (void)tb_fit("abcdefghijk\xe4\xb8\xad\xe6\x96\x87xx", 152, out, sizeof out); CHECK_STR(out, "abcdefghijk" TB_ELLIPSIS);
  /* Fits exactly: unchanged. 38 letters at 456 > 440; 36 letters at 432 fit 440. */
  (void)tb_fit("abcdefghijabcdefghijabcdefghijabcdef", 440, out, sizeof out); CHECK(strlen(out) == 36);
  /* Empty, NULL and a small buffer. */
  (void)tb_fit("", 152, out, sizeof out); CHECK_STR(out, "");
  (void)tb_fit(NULL, 152, out, sizeof out); CHECK_STR(out, "");
  char tiny[8];
  (void)tb_fit(samples[0], 440, tiny, sizeof tiny); CHECK(strlen(tiny) < sizeof tiny && strcmp(tiny + strlen(tiny) - 3, TB_ELLIPSIS) == 0);
  /* Widths: Latin table 12, everything else 24; the icon run is 24. */
  CHECK(tb_cp_px('A') == 12 && tb_cp_px(0xe9) == 12 && tb_cp_px(0x2026) == 12 && tb_cp_px(0x4e2d) == 24 && tb_cp_px(0xe000) == 24);
  /* Code points outside the Latin table: C1 controls, the soft hyphen, DEL and the 2018 run's gaps are two columns. */
  CHECK(tb_cp_px(0x80) == 24 && tb_cp_px(0x9f) == 24 && tb_cp_px(0xad) == 24 && tb_cp_px(0x7f) == 24 && tb_cp_px(0x201a) == 24);
  CHECK(tb_cp_px(0xa0) == 12 && tb_cp_px(0xac) == 12 && tb_cp_px(0xae) == 12 && tb_cp_px(0x201c) == 12 && tb_cp_px(0x2024) == 12);
  CHECK(tb_text_px("80%") == 36 && tb_text_px("13:47") == 60 && tb_text_px("\xee\x80\x98") == 24);
}

static void clock_and_date(void)
{
  char s[64];
  tb_clock_text(s, utc(2026, 12, 4, 13, 47) + 59); CHECK_STR(s, "13:47");
  tb_clock_text(s, utc(2026, 12, 4, 0, 0)); CHECK_STR(s, "00:00");
  tb_clock_text(s, utc(2026, 12, 31, 23, 59)); CHECK_STR(s, "23:59");
  tb_clock_text(s, -5); CHECK_STR(s, "00:00");
  CHECK(tb_minute_of(utc(2026, 12, 4, 13, 47) + 59) + 1 == tb_minute_of(utc(2026, 12, 4, 13, 48)));
  CHECK(tb_minute_of(utc(2026, 12, 4, 23, 59)) / TB_MINUTES_PER_DAY + 1 == tb_minute_of(utc(2026, 12, 5, 0, 0)) / TB_MINUTES_PER_DAY);
  /* The reference date, both languages. */
  date(s, sizeof s, utc(2026, 12, 4, 13, 47), 0); CHECK_STR(s, "Fri 4 Dec");
  date(s, sizeof s, utc(2026, 12, 4, 13, 47), 1); CHECK_STR(s, "12\xe6\x9c\x88" "4\xe6\x97\xa5 \xe5\x91\xa8\xe4\xba\x94");
  /* Month and year ends, a leap day, every weekday. */
  date(s, sizeof s, utc(2026, 12, 31, 23, 59), 0); CHECK_STR(s, "Thu 31 Dec");
  date(s, sizeof s, utc(2027, 1, 1, 0, 0), 0); CHECK_STR(s, "Fri 1 Jan");
  date(s, sizeof s, utc(2027, 1, 1, 0, 0), 1); CHECK_STR(s, "1\xe6\x9c\x88" "1\xe6\x97\xa5 \xe5\x91\xa8\xe4\xba\x94");
  date(s, sizeof s, utc(2028, 2, 29, 12, 0), 0); CHECK_STR(s, "Tue 29 Feb");
  date(s, sizeof s, utc(2028, 3, 1, 0, 0), 0); CHECK_STR(s, "Wed 1 Mar");
  date(s, sizeof s, utc(2026, 4, 30, 23, 0), 0); CHECK_STR(s, "Thu 30 Apr");
  date(s, sizeof s, utc(2026, 5, 1, 1, 0), 1); CHECK_STR(s, "5\xe6\x9c\x88" "1\xe6\x97\xa5 \xe5\x91\xa8\xe4\xba\x94");
  static const char *const en[7] = {"Sun 6 Dec", "Mon 7 Dec", "Tue 8 Dec", "Wed 9 Dec", "Thu 10 Dec", "Fri 11 Dec", "Sat 12 Dec"};
  static const char *const zh[7] = {"\xe5\x91\xa8\xe6\x97\xa5", "\xe5\x91\xa8\xe4\xb8\x80", "\xe5\x91\xa8\xe4\xba\x8c", "\xe5\x91\xa8\xe4\xb8\x89",
                                    "\xe5\x91\xa8\xe5\x9b\x9b", "\xe5\x91\xa8\xe4\xba\x94", "\xe5\x91\xa8\xe5\x85\xad"};
  for (int i = 0; i < 7; i++) {
    char z[64];
    date(s, sizeof s, utc(2026, 12, 6 + i, 9, 0), 0); CHECK_STR(s, en[i]);
    date(s, sizeof s, utc(2026, 12, 6 + i, 9, 0), 1);
    snprintf(z, sizeof z, "12\xe6\x9c\x88%d\xe6\x97\xa5 %s", 6 + i, zh[i]); CHECK_STR(s, z);
  }
  /* The widest dates fit their 190 px: "Wed 30 Sep" (120), "12月31日 周三" (12+12+24+24+24+12+48 = 156). */
  date(s, sizeof s, utc(2026, 9, 30, 9, 0), 0); CHECK(tb_text_px(s) <= 190);
  date(s, sizeof s, utc(2026, 12, 31, 9, 0), 1); CHECK(tb_text_px(s) == 156);
  /* The date of a 64-bit time past 2038 (the full value goes through gmtime_r). */
  date(s, sizeof s, utc(2040, 6, 15, 8, 0), 0); CHECK_STR(s, "Fri 15 Jun");
  /* Counts. */
  tb_count_text(s, sizeof s, "To-do", 4); CHECK_STR(s, "To-do 4");
  tb_count_text(s, sizeof s, "Schedule", 0); CHECK_STR(s, "Schedule 0");
  tb_count_text(s, sizeof s, "\xe5\xbe\x85\xe5\x8a\x9e", 64); CHECK_STR(s, "\xe5\xbe\x85\xe5\x8a\x9e 64");
}

static void events(void)
{
  char s[8];
  int64_t now = utc(2026, 12, 4, 13, 47);           /* local now: 13:47 on Friday 4 December */
  TBTm today = tm_of(now);
  /* Time text with positive, negative and zero offsets: the UTC start plus the event's own offset. */
  TBEventTime e = {(uint32_t)utc(2026, 12, 4, 6, 30), (uint32_t)utc(2026, 12, 4, 7, 30), 8 * 3600, 0};
  TBTm st = tm_of(tb_local(e.start, e.offset));
  tb_event_time_text(s, &e, &st); CHECK_STR(s, "14:30");
  e.start = (uint32_t)utc(2026, 12, 4, 19, 30); e.end = e.start + 3600; e.offset = -5 * 3600;
  st = tm_of(tb_local(e.start, e.offset)); tb_event_time_text(s, &e, &st); CHECK_STR(s, "14:30");
  e.start = (uint32_t)utc(2026, 12, 4, 2, 15); e.offset = -5 * 3600;     /* crosses midnight backwards: 21:15 the day before */
  st = tm_of(tb_local(e.start, e.offset)); tb_event_time_text(s, &e, &st); CHECK_STR(s, "21:15"); CHECK(st.mday == 3);
  e.start = (uint32_t)utc(2026, 12, 4, 14, 30); e.offset = 0;
  st = tm_of(tb_local(e.start, e.offset)); tb_event_time_text(s, &e, &st); CHECK_STR(s, "14:30");
  CHECK(tb_local(0xffffffffu, -3600) == (int64_t)0xffffffffu - 3600);    /* zero-extended, then signed */
  /* The next-event pick: ended events skipped, the earliest start wins, none left. Times are UTC with an offset of +8 h. */
  int32_t off = 8 * 3600;
  TBEventTime list[4] = {
    {(uint32_t)(utc(2026, 12, 4, 9, 0) - off), (uint32_t)(utc(2026, 12, 4, 10, 0) - off), off, 0},   /* ended at 10:00 */
    {(uint32_t)(utc(2026, 12, 4, 16, 0) - off), (uint32_t)(utc(2026, 12, 4, 17, 0) - off), off, 0},  /* 16:00 */
    {(uint32_t)(utc(2026, 12, 4, 13, 0) - off), (uint32_t)(utc(2026, 12, 4, 14, 0) - off), off, 0},  /* running: 13:00..14:00 */
    {(uint32_t)(utc(2026, 12, 4, 14, 30) - off), (uint32_t)(utc(2026, 12, 4, 15, 0) - off), off, 0}, /* 14:30 */
  };
  CHECK(tb_next_event(list, 4, now) == 2);           /* a running event (end after now) with the earliest start */
  CHECK(tb_next_event(list, 4, utc(2026, 12, 4, 14, 0)) == 3);   /* end == now counts as ended */
  CHECK(tb_next_event(list, 4, utc(2026, 12, 4, 16, 30)) == 1);
  CHECK(tb_next_event(list, 4, utc(2026, 12, 4, 17, 0)) == -1);
  CHECK(tb_next_event(list, 0, now) == -1);
  TBEventTime tie[2] = {list[1], list[1]};
  CHECK(tb_next_event(tie, 2, now) == 0);
  /* All day: local start at 00:00 and at least 86,340 s. */
  TBEventTime ad = {(uint32_t)(utc(2026, 12, 4, 0, 0) - off), (uint32_t)(utc(2026, 12, 4, 23, 59) - off), off, 0};
  st = tm_of(tb_local(ad.start, ad.offset));
  CHECK(tb_all_day(&ad, &st)); tb_event_time_text(s, &ad, &st); CHECK_STR(s, "");
  ad.end -= 1; CHECK(!tb_all_day(&ad, &st)); tb_event_time_text(s, &ad, &st); CHECK_STR(s, "00:00");
  ad.end += 2 * 86400; CHECK(tb_all_day(&ad, &st));
  ad.start += 60; st = tm_of(tb_local(ad.start, ad.offset)); CHECK(!tb_all_day(&ad, &st));
  /* Tomorrow: the flag set and the day differs (mid); flag set and the same day (not); flag clear and the day differs (not). */
  TBEventTime tm1 = {(uint32_t)(utc(2026, 12, 5, 9, 0) - off), (uint32_t)(utc(2026, 12, 5, 10, 0) - off), off, 1};
  st = tm_of(tb_local(tm1.start, tm1.offset));
  CHECK(tb_tomorrow(&tm1, &st, &today));
  tm1.tomorrow = 0; CHECK(!tb_tomorrow(&tm1, &st, &today));
  TBEventTime same = {(uint32_t)(utc(2026, 12, 4, 18, 0) - off), (uint32_t)(utc(2026, 12, 4, 19, 0) - off), off, 1};
  st = tm_of(tb_local(same.start, same.offset)); CHECK(!tb_tomorrow(&same, &st, &today));
  /* The year changes, the day of year is the same number: still a different day. */
  TBTm a = today, b = today; b.year++; CHECK(tb_tomorrow(&tm1, &b, &a) == false); tm1.tomorrow = 1; CHECK(tb_tomorrow(&tm1, &b, &a));
}

/* TMG24: the day marker before a "tomorrow" event's title (tb_day_title), with the board's marker strings
 * (TT_NAV_TOMORROW), in both languages: a today event and an all-day one, and a long title cut by columns. */
#define TXT 64u   /* board.h TB_TXT: a stored title, NUL included */
static void day_marker(void)
{
  static const char *const mark_want[2] = {"tmrw ", "\xe6\x98\x8e\xe6\x97\xa5 "};
  const int64_t off = 8 * 3600;
  TBTm today = tm_of(utc(2026, 12, 4, 13, 47));
  TBEventTime tomorrow = {(uint32_t)(utc(2026, 12, 5, 11, 0) - off), (uint32_t)(utc(2026, 12, 5, 12, 0) - off), off, 1};
  TBEventTime now_day = {(uint32_t)(utc(2026, 12, 4, 11, 0) - off), (uint32_t)(utc(2026, 12, 4, 12, 0) - off), off, 1};
  TBEventTime all_day = {(uint32_t)(utc(2026, 12, 5, 0, 0) - off), (uint32_t)(utc(2026, 12, 6, 0, 0) - off), off, 1};
  for (unsigned l = 0; l < 2; l++) {
    const char *mark = tio_text(TT_NAV_TOMORROW, l);
    char out[TXT + TB_DAY_MARK_MAX], hhmm[6];
    CHECK_STR(mark, mark_want[l]);
    CHECK(strlen(mark) <= TB_DAY_MARK_MAX && tb_text_px(mark) == 60);   /* 4 letters or 2 hanzi, and the space */
    /* Tomorrow: the time column "11:00" unchanged, the title marked. */
    TBTm st = tm_of(tb_local(tomorrow.start, tomorrow.offset));
    bool tm = tb_tomorrow(&tomorrow, &st, &today);
    tb_event_time_text(hhmm, &tomorrow, &st);
    CHECK(tm); CHECK_STR(hhmm, "11:00");
    const char *t = tb_day_title(out, sizeof out, "Dentist", tm, mark);
    char want[96]; snprintf(want, sizeof want, "%sDentist", mark_want[l]);
    CHECK(t == out); CHECK_STR(t, want);
    /* Today (the byte set, the same day): the title as it is, the same pointer, out untouched. */
    st = tm_of(tb_local(now_day.start, now_day.offset));
    tm = tb_tomorrow(&now_day, &st, &today);
    const char *title = "Dentist";
    out[0] = 'x'; out[1] = 0;
    CHECK(!tm && tb_day_title(out, sizeof out, title, tm, mark) == title && !strcmp(out, "x"));
    /* Tomorrow's all-day event: no time, the title marked. */
    st = tm_of(tb_local(all_day.start, all_day.offset));
    tm = tb_tomorrow(&all_day, &st, &today);
    tb_event_time_text(hhmm, &all_day, &st);
    CHECK(tm && tb_all_day(&all_day, &st)); CHECK_STR(hhmm, "");
    snprintf(want, sizeof want, "%sHoliday", mark_want[l]);
    CHECK_STR(tb_day_title(out, sizeof out, "Holiday", tm, mark), want);
    /* A NULL or empty title: the marker alone. */
    CHECK_STR(tb_day_title(out, sizeof out, NULL, true, mark), mark_want[l]);
    CHECK_STR(tb_day_title(out, sizeof out, "", true, mark), mark_want[l]);
    CHECK(!strcmp(tb_day_title(out, sizeof out, NULL, false, mark), ""));
    /* A stored title of the full 63 bytes: the marker never cuts it (the buffer holds both). */
    char longt[TXT];
    memset(longt, 'A', TXT - 1); longt[TXT - 1] = 0;
    t = tb_day_title(out, sizeof out, longt, true, mark);
    CHECK(strlen(t) == strlen(mark) + TXT - 1 && !strncmp(t, mark, strlen(mark)) && !strcmp(t + strlen(mark), longt));
    /* 21 hanzi (63 bytes) too. */
    char longz[TXT];
    for (unsigned i = 0; i < 21; i++) memcpy(longz + 3 * i, "\xe6\x97\xa5", 3);
    longz[63] = 0;
    t = tb_day_title(out, sizeof out, longz, true, mark);
    CHECK(strlen(t) == strlen(mark) + 63 && !strcmp(t + strlen(mark), longz));
    /* Drawn at Main's 388 px (and the list page's): the marker kept, the title's end cut with the ellipsis. Latin: 376 px
     * before the ellipsis = 31 columns: the marker's 5 and 26 letters. Hanzi: the marker (60 px) and 13 hanzi (312 px). */
    char fit[TXT + TB_DAY_MARK_MAX + 4];
    int w = tb_fit(tb_day_title(out, sizeof out, longt, true, mark), 388, fit, sizeof fit);
    snprintf(want, sizeof want, "%s%.26s" TB_ELLIPSIS, mark_want[l], longt);
    CHECK_STR(fit, want); CHECK(w == 60 + 26 * 12 + 12);
    w = tb_fit(tb_day_title(out, sizeof out, longz, true, mark), 388, fit, sizeof fit);
    snprintf(want, sizeof want, "%s%.39s" TB_ELLIPSIS, mark_want[l], longz);
    CHECK_STR(fit, want); CHECK(w == 60 + 13 * 24 + 12);
    /* The list rows' 152 px: "tmrw Dentist" fits (144 px) as it is in English; in Chinese 60 + 84 = 144 px fits too. */
    w = tb_fit(tb_day_title(out, sizeof out, "Dentist", true, mark), 152, fit, sizeof fit);
    snprintf(want, sizeof want, "%sDentist", mark_want[l]);
    CHECK_STR(fit, want); CHECK(w == 144);
    /* A short buffer cuts the copy, never overruns: cap 4 keeps 3 bytes. */
    char tiny[4];
    CHECK(tb_day_title(tiny, sizeof tiny, "Dentist", true, "tmrw ") == tiny && !strcmp(tiny, "tmr"));
  }
}

static void battery(void)
{
  char s[6];
  CHECK(tb_batt_icon(0, false) == TB_BATT_0);
  CHECK(tb_batt_icon(10, false) == TB_BATT_0);
  CHECK(tb_batt_icon(11, false) == TB_BATT_1);
  CHECK(tb_batt_icon(35, false) == TB_BATT_1);
  CHECK(tb_batt_icon(60, false) == TB_BATT_2);
  CHECK(tb_batt_icon(85, false) == TB_BATT_3);
  CHECK(tb_batt_icon(86, false) == TB_BATT_4);
  CHECK(tb_batt_icon(100, false) == TB_BATT_4);
  CHECK(tb_batt_icon(-1, false) == TB_BATT_0 && tb_batt_icon(101, false) == TB_BATT_0);
  CHECK(tb_batt_icon(80, true) == TB_BATT_CHARGE && tb_batt_icon(-1, true) == TB_BATT_CHARGE);
  CHECK(tb_batt_low(20) && tb_batt_low(0) && !tb_batt_low(21) && !tb_batt_low(-1));
  tb_batt_text(s, 80); CHECK_STR(s, "80%");
  tb_batt_text(s, 5); CHECK_STR(s, "5%");
  tb_batt_text(s, 100); CHECK_STR(s, "100%");
  tb_batt_text(s, -1); CHECK_STR(s, "--");
  tb_batt_text(s, 101); CHECK_STR(s, "--");
}

static void strings(void)
{
  /* Every board string exists in both languages, the English ones in ASCII; tile names fit a 106 px cell, titles 180 px. */
  for (unsigned k = TT_BOARD_TOOLS; k <= TT_BOARD_APP_CAMERA; k++)
    for (unsigned l = 0; l < 2; l++) CHECK(*tio_text(k, l));
  for (unsigned k = TT_BOARD_APP_RECORDER; k <= TT_BOARD_APP_CAMERA; k++)
    for (unsigned l = 0; l < 2; l++) CHECK(tb_text_px(tio_text(k, l)) <= 106);
  for (unsigned l = 0; l < 2; l++) {
    CHECK(tb_text_px(tio_text(TT_BOARD_TOOLS, l)) <= 180 && tb_text_px(tio_text(TT_BOARD_TODAY, l)) <= 180);
    CHECK(tb_text_px(tio_text(TT_BOARD_NO_TODOS, l)) <= 224 && tb_text_px(tio_text(TT_BOARD_NO_EVENTS, l)) <= 224);
    CHECK(tb_text_px(tio_text(TT_BOARD_NO_TODO, l)) <= 106 && tb_text_px(tio_text(TT_BOARD_NO_EVENT, l)) <= 106);
  }
}

int main(void)
{
  truncation();
  clock_and_date();
  events();
  day_marker();
  battery();
  strings();
  printf(fails ? "FAILED %d of %d checks\n" : "board_v2_text_test: all %2$d checks passed\n", fails, checks);
  return fails != 0;
}
