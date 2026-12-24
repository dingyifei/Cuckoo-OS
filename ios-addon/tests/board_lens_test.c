/* The phone's picture of a dashboard page (BoardLens.c), which is the glasses' own drawing code over a byte canvas:
 *   - byte for byte the pictures that the firmware's host test makes of six pages of the built-in layout with the same data;
 *   - every block kind at every size in all seven grids, and Main with every clock position, style and size, in the three examples, both
 *     languages, three times of the day and both hour formats: drawn, inside the rows the page may use, with no character that the glasses'
 *     tables lack. The sanitizers watch;
 *   - an empty to-do list and calendar in the narrowest block, with the shorter text that the glasses take there;
 *   - the clocks that the caller has to draw, what is said to have found no room, and what is refused.
 * Argument: the folder with the firmware's pictures (firmware/tests/board_v2_host_test.py --pictures). */
#undef NDEBUG
#include "../BoardLens.c"
#include <assert.h>
#include <stdio.h>
#include <string.h>

static unsigned Checks, Pictures;
#define CHECK(x) do { Checks++; assert(x); } while (0)
static uint8_t Gray[TB_H * TB_W], Want[TB_H * TB_W];
static TIOBoardLensResult Result;

static int64_t at(int day, int hour, int minute, int second) {   /* December 2026 */
    struct tm t = {.tm_year = 126, .tm_mon = 11, .tm_mday = day, .tm_hour = hour, .tm_min = minute, .tm_sec = second};
    return (int64_t)timegm(&t);
}

/* ---- against the firmware ---- */
static void event(TBData *d, unsigned i, int hour, int minute, const char *title) {
    TBEventTime *e = &d->times[i];
    e->offset = 8 * 3600;
    e->start = (uint32_t)(at(4, hour, minute, 0) - e->offset);
    e->end = e->start + 3600u;
    d->title_of[i] = (uint8_t)i;
    strcpy(d->titles[i], title);
}
/* The data of sample_data in firmware/tests/board_v2_test.c: Main's English to-do is a shorter one, alone. */
static void same_picture(const char *folder, const char *name, int page, bool zh) {
    static const char *const en[4] = {"Prepare slides for Monday's design review", "Pick up parcel", "Pay rent"};
    static const char *const cn[4] = {"整理周一方案评审的幻灯片", "取快递", "交房租"};
    static TBData d;
    memset(&d, 0, sizeof d);
    d.todoN = page || zh ? 4 : 1;
    for (unsigned i = 0; i < 3 && i < d.todoN; i++) strcpy(d.todo[i], zh ? cn[i] : page ? en[i] : "Prepare slides for Monday's review");
    d.schedN = 3;
    memset(d.title_of, TB_NO_TITLE, sizeof d.title_of);
    event(&d, 0, 14, 30, zh ? "方案评审" : "Design review");
    event(&d, 1, 16, 0, zh ? "牙医复诊" : "Dentist");
    event(&d, 2, 19, 0, zh ? "和小林吃饭" : "Dinner with Lin");
    TBCtx x = {.lang = zh ? TLG_ZH : TLG_EN, .now = at(4, 13, 47, 5), .level = 80};
    TSLive live = {.phone = true};
    size_t length;
    const uint8_t *record = tb_strip_default(&length);
    LensCanvas canvas = {Gray, &Result, 0};
    memset(Gray, 0, sizeof Gray);
    memset(&Result, 0, sizeof Result);
    CHECK(lens_page(record, page, &d, &x, &live, false, &canvas) && !canvas.missing && !Result.clocks);
    char path[1024], head[16];
    snprintf(path, sizeof path, "%s/%s.pgm", folder, name);
    FILE *f = fopen(path, "rb");
    if (!f) { printf("no picture %s\n", path); assert(0); }
    CHECK(fread(head, 1, 15, f) == 15 && !memcmp(head, "P5\n540 220\n255\n", 15) && fread(Want, 1, sizeof Want, f) == sizeof Want && fgetc(f) == EOF);
    fclose(f);
    for (int i = 0; i < TB_H * TB_W; i++)
        if (Gray[i] != Want[i]) { printf("%s: (%d, %d) is %u, on the glasses %u\n", name, i % TB_W, i / TB_W, Gray[i], Want[i]); assert(0); }
    Checks++;
}

/* ---- layouts ---- */
typedef struct { uint8_t bytes[TB_REC_MAX]; size_t length; } Layout;
/* One page on the right (blocks NULL: none), Main with a clock and its switches, and optionally the slot above the clock filled. */
static Layout layout(uint16_t items, unsigned style, unsigned size, unsigned position, unsigned format, unsigned slot, unsigned grid, const uint8_t *blocks, unsigned count) {
    Layout l = {0};
    size_t n;
    memcpy(l.bytes, tb_strip_default(&n), TB_REC_HEADER + TB_REC_MAIN);
    l.bytes[TB_REC_NLEFT] = 0;
    l.bytes[TB_REC_NRIGHT] = blocks ? 1 : 0;
    l.bytes[TB_REC_MAIN_ITEMS] = (uint8_t)items;
    l.bytes[TB_REC_MAIN_ITEMS + 1] = (uint8_t)(items >> 8);
    l.bytes[TB_REC_MAIN_CLOCK] = (uint8_t)style;
    l.bytes[TB_REC_MAIN_CLOCK_SIZE] = (uint8_t)size;
    l.bytes[TB_REC_MAIN_CLOCK + 2] = (uint8_t)position;
    l.bytes[TB_REC_MAIN_CLOCK + 3] = (uint8_t)format;
    if (slot) { l.bytes[TB_REC_MAIN_SLOTS] = TB_SLOT_UPPER; l.bytes[TB_REC_MAIN_SLOTS + 1] = TB_BLK_SHORTCUT; l.bytes[TB_REC_MAIN_SLOTS + 2] = (uint8_t)slot; }
    n = TB_REC_HEADER + TB_REC_MAIN;
    if (blocks) {
        uint8_t page[4] = {(uint8_t)grid, (uint8_t)count, TB_TITLE_TOOLS, TB_STATUS_TIME};
        memcpy(l.bytes + n, page, 4);
        memcpy(l.bytes + n + 4, blocks, 4 * count);
        n += 4 + 4 * count;
    }
    uint16_t crc = tb_crc16(l.bytes, n);
    l.bytes[n] = (uint8_t)crc; l.bytes[n + 1] = (uint8_t)(crc >> 8);
    l.length = n + 2;
    return l;
}
enum { EveryItem = 0x3fff };

/* Draws through the app's own call, then once more to count the characters without a glyph. */
static TBData Data;
static void picture_to(const Layout *l, int page, const TIOBoardLensWant *want, int end) {   /* nothing is lit from y = end on */
    CHECK(tio_board_lens_draw(l->bytes, l->length, page, want, Gray, &Result) && Result.ok);
    TIOBoardLensResult again = {0};
    LensCanvas canvas = {Want, &again, 0};
    TSLive live;
    TBCtx x = {.lang = want->zh ? TLG_ZH : TLG_EN, .now = want->now, .level = want->level, .charging = want->charging};
    memset(Want, 0, sizeof Want);
    lens_example(l->bytes, want, &Data, &live);
    CHECK(lens_page(l->bytes, page, &Data, &x, &live, want->scene == TIO_BOARD_LENS_BUSY, &canvas) && canvas.missing == 0);
    CHECK(!memcmp(Gray, Want, sizeof Gray) && Data.wx_unit == 0);   /* nothing is left over from the picture before; Celsius */
    for (int i = 0; i < TB_H * TB_W; i++) if (Gray[i] && (i < 12 * TB_W || i >= end * TB_W)) { printf("(%d, %d) is lit\n", i % TB_W, i / TB_W); assert(0); }
    for (unsigned i = 0; i < Result.clocks; i++) {
        const TIOBoardLensClock *c = &Result.clock[i];
        CHECK(tb_clock_vector(c->style) && c->x >= 0 && c->y >= 12 && c->w > 0 && c->h > 0 && c->x + c->w <= TB_W && c->y + c->h <= TB_GRID_Y_END && strlen(c->text) >= 4 && (c->gray == 0xff || c->gray == 0xb0));
    }
    CHECK(!page || (!Result.shown && !Result.wanted));
    CHECK(!(Result.shown & ~Result.wanted));
    Pictures++;
}
static void picture(const Layout *l, int page, const TIOBoardLensWant *want) { picture_to(l, page, want, TB_GRID_Y_END); }
/* The next example, language and time of the day, so that a long loop goes through all of them. */
static TIOBoardLensWant turn(unsigned i) {
    const int64_t when[3] = {at(4, 0, 0, 0), at(4, 13, 47, 5), at(4, 23, 45, 59)};
    TIOBoardLensWant w = {.now = when[i / 6 % 3], .zh = i & 1u, .scene = (uint8_t)(i / 2 % 3), .level = i % 5 ? 80 : 15, .charging = i % 7 == 0};
    return w;
}
static bool lit(int x, int y, int w, int h) {
    for (int r = y; r < y + h; r++) for (int c = x; c < x + w; c++) if (Gray[r * TB_W + c]) return true;
    return false;
}

/* Where the lowest text box of a block ends. The glasses draw a list's three rows also in a block that is lower than they are, and a tile's
 * name under its icon also in a cell of the 3 x 3 grid, so in the last row these reach past the grid's end. The picture shows that. */
static int text_end(unsigned type, TBRect r) {
    if (type == TB_BLK_TODO_LIST || type == TB_BLK_SCHED_LIST) return r.y + TB_LIST_ROW0_DY + 2 * TB_LIST_PITCH + TB_TEXT_H;
    TBTileShape shape = tb_tile_shape(r);
    return tb_is_tile(type) && shape.named ? shape.name.y + shape.name.h : 0;
}
static void blocks(void) {
    unsigned i = 0, kinds = 0;
    for (unsigned grid = 0; grid < TB_GRID_COUNT; grid++) {
        TBGridDef g;
        CHECK(tb_grid_def(grid, &g));
        for (unsigned type = 0; type < TB_BLK_KINDS; type++)
            for (unsigned arg = 0; arg <= 16; arg++)
                for (unsigned rows = 1; tb_check_arg(type, arg, 0) && rows <= g.rows; rows++)
                    for (unsigned cols = 1; cols <= g.cols; cols++) {
                        uint8_t block[4] = {(uint8_t)type, (uint8_t)((g.rows - rows) << 4 | (g.cols - cols)), (uint8_t)(rows << 4 | cols), (uint8_t)arg};
                        TBPage pg = {(uint8_t)grid, 1, 0, 0, block};
                        TBBlock b = tb_block(&pg, 0);
                        TBRect r;
                        if (!tb_check_size(grid, &b)) continue;
                        CHECK(tb_span(grid, b.row, b.col, b.rows, b.cols, &r));
                        int end = text_end(type, r);
                        end = end > TB_H ? TB_H : end > TB_GRID_Y_END ? end : TB_GRID_Y_END;
                        Layout l = layout(TB_ITEMS_M1, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, i & 1u ? TB_FMT_12H : 0, 0, grid, block, 1);
                        for (unsigned k = 0; k < 6; k++, i++) {
                            TIOBoardLensWant w = turn(i);
                            picture_to(&l, 1, &w, end);
                            CHECK(lit(r.x, r.y, r.w, r.h) || Result.clocks == 1);   /* a block draws something */
                        }
                        kinds |= 1u << type;
                    }
    }
    CHECK(kinds == (1u << TB_BLK_KINDS) - 1u);
}
/* The top to-do and the next event with nothing in them, in the narrowest block and in one with room for the whole text. */
static void empty(void) {
    static const struct { int w; const char *todo[2], *event[2]; } want[2] = {
        {TB_ML_TILE_MIN_W, {"No to-do", "暂无待办"}, {"No event", "暂无日程"}}, {144, {"No to-dos", "暂无待办"}, {"No events", "暂无日程"}}};
    static const TBData none;
    for (unsigned i = 0; i < 8; i++) {
        bool todo = i & 1u, zh = i & 2u;
        TBRect r = {TB_CORE_X0, 60, (int16_t)want[i / 4].w, 74};
        TBBlock b = {.type = todo ? TB_BLK_TODO1 : TB_BLK_EVENT, .rows = 1, .cols = 1};
        TBCtx x = {.lang = zh ? TLG_ZH : TLG_EN, .now = at(4, 13, 47, 5), .level = 80};
        LensCanvas canvas = {Gray, &Result, 0}, same = {Want, &Result, 0};
        TBCur c = {&canvas, 0, false, true, NULL}, e = {&same, 0, false, true, NULL};
        memset(Gray, 0, sizeof Gray);
        memset(Want, 0, sizeof Want);
        tb_gmtime(x.now, &x.today);
        tb_block_draw(&c, &b, &r, &none, &x, TB_ST_REST);
        (void)tb_label(&e, r.x, r.y + (r.h - TB_TEXT_H) / 2, r.w, TIO_LENS_MID, (todo ? want[i / 4].todo : want[i / 4].event)[zh]);
        CHECK(c.ok && !canvas.missing && lit(r.x, r.y, r.w, r.h) && !memcmp(Gray, Want, sizeof Gray));
    }
}

static void mains(void) {
    unsigned i = 0;
    for (unsigned position = TB_POS_BOTTOM; position <= TB_POS_TOP; position++)
        for (unsigned style = TB_STYLE_SOLID; style <= TB_STYLE_ANALOGUE; style++)
            for (unsigned size = TB_SIZE_M; size <= TB_SIZE_XL; size++)
                for (unsigned format = 0; format < 2; format++) {
                    Layout l = layout(EveryItem, style, size, position, format | (i & 32u ? TB_FMT_DATE_UNDER : 0), 0, 0, NULL, 0);
                    for (unsigned k = 0; k < 18; k++, i++) {
                        TIOBoardLensWant w = turn(k);
                        picture(&l, 0, &w);
                        CHECK(Result.clocks == (tb_clock_vector(tb_ml_clock(l.bytes, tio_board_clock_box, NULL, &(int){0}, &(int){0}, &(uint16_t){0}).style) ? 1 : 0));
                    }
                }
    Layout none = layout(EveryItem | TB_ITEM_CLOCK_HIDDEN, TB_STYLE_SOLID, TB_SIZE_L, TB_POS_CENTRE, 0, 0, 0, NULL, 0);
    for (unsigned k = 0; k < 18; k++) { TIOBoardLensWant w = turn(k); picture(&none, 0, &w); CHECK(!Result.clocks); }
    /* The event of the busy example counts down in every layout that counts down at all. */
    for (unsigned soon = 0; soon <= TB_SOON_MAX; soon++) {
        Layout l = layout(TB_ITEM_EVENT | TB_ITEM_SOON, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0, 0, NULL, 0);
        l.bytes[TB_REC_MAIN_SOON] = (uint8_t)soon;
        uint16_t crc = tb_crc16(l.bytes, l.length - 2);
        l.bytes[l.length - 2] = (uint8_t)crc; l.bytes[l.length - 1] = (uint8_t)(crc >> 8);
        for (int second = 0; second < 60; second += 59) {
            TIOBoardLensWant w = {.now = at(4, 23, 59, second), .scene = TIO_BOARD_LENS_BUSY, .level = 80};
            picture(&l, 0, &w);
            CHECK(Result.shown == TB_ML_LINE_BIT(soon ? TB_LN_SOON : TB_LN_EVENT));
        }
    }
}

/* ---- what the caller is told ---- */
static void clocks(void) {
    TIOBoardLensWant w = {.now = at(4, 13, 47, 5), .level = 80};
    Layout l = layout(TB_ITEMS_M1, TB_STYLE_SOLID, TB_SIZE_L, TB_POS_BOTTOM, 0, 0, 0, NULL, 0);
    picture(&l, 0, &w);
    const TIOBoardLensClock *c = &Result.clock[0];
    CHECK(c->x == (540 - 157) / 2 && c->y == 204 - 53 && c->w == 157 && c->h == 53 && !strcmp(c->text, "13:47") && c->style == TB_STYLE_SOLID && c->size == TB_SIZE_L && c->gray == 0xb0);
    CHECK(!lit(c->x, c->y, c->w, c->h));
    l = layout(TB_ITEMS_M1, TB_STYLE_THIN, TB_SIZE_M, TB_POS_TOP_LEFT, TB_FMT_12H, 0, 0, NULL, 0);
    picture(&l, 0, &w);
    CHECK(c->x == 40 && c->y == 66 && !strcmp(c->text, "1:47") && c->style == TB_STYLE_THIN && c->gray == 0xff);
    /* A very large hollow clock fits a column. */
    l = layout(TB_ITEMS_M1, TB_STYLE_HOLLOW, TB_SIZE_XL, TB_POS_TOP_LEFT, 0, 0, 0, NULL, 0);
    picture(&l, 0, &w);
    CHECK(c->x == 40 && c->y == 66 && c->w == 212 && c->h == 77 && c->style == TB_STYLE_HOLLOW && c->size == TB_SIZE_XL);
    /* At the bottom left the solid one is so wide that the 12-hour mark would meet the line beside it: none is drawn. The thin one leaves it room. */
    for (unsigned thin = 0; thin < 2; thin++) {
        l = layout(TB_ITEMS_M1, thin ? TB_STYLE_THIN : TB_STYLE_SOLID, TB_SIZE_XL, TB_POS_BOTTOM_LEFT, TB_FMT_12H, 0, 0, NULL, 0);
        picture(&l, 0, &w);
        CHECK(c->x == 40 && c->w == (thin ? 202 : 206) && lit(40 + c->w, 180, 276 - 40 - c->w, 28) == thin && lit(276, 180, 224, 28));
    }
    /* A pixel clock is in the picture, and at the top it is small, whatever was asked for. */
    l = layout(TB_ITEMS_M1, TB_STYLE_HOLLOW, TB_SIZE_XL, TB_POS_TOP, 0, 0, 0, NULL, 0);
    picture(&l, 0, &w);
    CHECK(!Result.clocks && lit(500 - 58, 22, 58, 16));
    /* Sixteen clocks on one page. */
    uint8_t all[64];
    for (unsigned i = 0; i < 16; i++) { uint8_t b[4] = {TB_BLK_CLOCK, (uint8_t)((i / 4) << 4 | i % 4), 0x11, TB_STYLE_SOLID}; memcpy(all + 4 * i, b, 4); }
    l = layout(TB_ITEMS_M1, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0, TB_GRID_4X4, all, 16);
    picture(&l, 1, &w);
    CHECK(!Result.clocks && lit(40, 56, 106, 36));   /* too small for one: pixel digits */
    uint8_t two[8] = {TB_BLK_CLOCK, 0x00, 0x11, TB_STYLE_SOLID, TB_BLK_CLOCK, 0x01, 0x11, TB_STYLE_MAIN};
    l = layout(TB_ITEMS_M1, TB_STYLE_HOLLOW, TB_SIZE_L, TB_POS_BOTTOM, 0, 0, TB_GRID_1X2, two, 2);
    picture(&l, 1, &w);
    CHECK(Result.clocks == 2 && Result.clock[0].style == TB_STYLE_SOLID && Result.clock[1].style == TB_STYLE_HOLLOW && Result.clock[1].x >= 276);
}
static void room(void) {
    enum { Turn = 1u << TB_LN_TURN, Timer = 1u << TB_LN_TIMER, Soon = 1u << TB_LN_SOON, Event = 1u << TB_LN_EVENT, Todo = 1u << TB_LN_TODO, Play = 1u << TB_LN_PLAY };
    const uint16_t battery = TB_ML_CHIP_BIT(TB_CH_BATT), lines = Turn | Timer | Soon | Event | Todo | Play;
    TIOBoardLensWant w = {.now = at(4, 13, 47, 5), .level = 80};
    Layout l = layout(TB_ITEMS_M1, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0, 0, NULL, 0);
    picture(&l, 0, &w);
    CHECK(Result.shown == (Event | Todo | battery) && Result.wanted == Result.shown);
    /* Busy: the countdown takes the event's place, and a recording has its sign. */
    w.scene = TIO_BOARD_LENS_BUSY;
    picture(&l, 0, &w);
    CHECK(Result.wanted == (Timer | Soon | Todo | battery | TB_ML_CHIP_BIT(TB_CH_REC)) && Result.shown == Result.wanted);
    /* The one row above a very large clock holds one line; the others found no room. */
    l = layout(EveryItem, TB_STYLE_PIXEL, TB_SIZE_XL, TB_POS_BOTTOM, 0, 0, 0, NULL, 0);
    picture(&l, 0, &w);
    CHECK((Result.shown & lines) == Timer && (Result.wanted & ~Result.shown & lines) == (Soon | Todo | Play));
    /* A solid or thin one in the centre reaches into the row below it: one row is left, above it, for two lines, and a third finds no room. */
    for (unsigned style = TB_STYLE_SOLID; style <= TB_STYLE_THIN; style++) {
        l = layout(TB_ITEMS_M1, style, TB_SIZE_XL, TB_POS_CENTRE, 0, 0, 0, NULL, 0);
        w.scene = TIO_BOARD_LENS_IDLE;
        picture(&l, 0, &w);
        CHECK((Result.shown & lines) == (Event | Todo) && Result.wanted == Result.shown && lit(40, 62, 224, 24) && lit(276, 62, 224, 24) && !lit(40, 176, 460, 24));
        w.scene = TIO_BOARD_LENS_BUSY;
        picture(&l, 0, &w);
        CHECK((Result.shown & lines) == (Timer | Soon) && (Result.wanted & ~Result.shown) == Todo);
    }
    /* With no row at all, the timer and the countdown are chips: not missing. */
    l = layout(TB_ITEM_TIMER | TB_ITEM_TODO, TB_STYLE_PIXEL, TB_SIZE_XL, TB_POS_BOTTOM, 0, TB_APP_MUSIC, 0, NULL, 0);
    picture(&l, 0, &w);
    CHECK((Result.shown & TB_ML_CHIP_BIT(TB_CH_TIMER)) && !(Result.shown & lines) && (Result.wanted & ~Result.shown) == Todo);
    /* On a route the other lines step back by rule, not for want of room. */
    w.scene = TIO_BOARD_LENS_ROUTE;
    l = layout(TB_ITEMS_M1, TB_STYLE_PIXEL, TB_SIZE_L, TB_POS_BOTTOM, 0, 0, 0, NULL, 0);
    picture(&l, 0, &w);
    CHECK((Result.shown & lines) == Turn && Result.wanted == Result.shown);
    l.bytes[TB_REC_FLAGS] &= (uint8_t)~TB_FLAG_ROUTE;
    uint16_t crc = tb_crc16(l.bytes, l.length - 2);
    l.bytes[l.length - 2] = (uint8_t)crc; l.bytes[l.length - 1] = (uint8_t)(crc >> 8);
    picture(&l, 0, &w);
    CHECK((Result.shown & lines) == (Turn | Event | Todo));
}
static void refused(void) {
    size_t length;
    const uint8_t *good = tb_strip_default(&length);
    uint8_t bad[TB_REC_MAX];
    TIOBoardLensWant w = {.now = at(4, 13, 47, 5), .level = 80};
    for (int page = -5; page <= 5; page++) {   /* the built-in layout has two pages on the left and three on the right */
        memset(Gray, 7, sizeof Gray);
        bool has = page >= -2 && page <= 3;
        CHECK(tio_board_lens_draw(good, length, page, &w, Gray, &Result) == has && Result.ok == has && lit(0, 0, TB_W, TB_H) == has);
    }
    memcpy(bad, good, length);
    for (size_t i = 0; i < length; i++) {
        bad[i] ^= 0x10;
        memset(Gray, 7, sizeof Gray);
        CHECK(!tio_board_lens_draw(bad, length, 0, &w, Gray, &Result) && !Result.ok && !lit(0, 0, TB_W, TB_H));
        bad[i] ^= 0x10;
    }
    CHECK(!tio_board_lens_draw(good, 0, 0, &w, Gray, &Result) && !tio_board_lens_draw(NULL, length, 0, &w, Gray, &Result) && !tio_board_lens_draw(good, length - 1, 0, &w, Gray, &Result));
    w.level = 255;   /* a battery that is not known */
    CHECK(tio_board_lens_draw(good, length, 0, &w, Gray, &Result));
}
int main(int argc, char **argv) {
    assert(argc == 2);
    static const struct { const char *name; int page; bool zh; } same[] = {{"main-en", 0, false}, {"r1-en", 1, false}, {"l1-en", -1, false}, {"main-zh", 0, true}, {"r1-zh", 1, true}, {"l1-zh", -1, true}};
    for (unsigned i = 0; i < sizeof same / sizeof same[0]; i++) same_picture(argv[1], same[i].name, same[i].page, same[i].zh);
    clocks();
    room();
    refused();
    blocks();
    empty();
    mains();
    printf("board_lens_test: PASS, %u checks, %u pictures\n", Checks, Pictures);
    return 0;
}
