/* How high the glasses' own code draws a list, for tests/BoardEditTests.m: that file reads the app's copies of the layout headers, this one is
 * the drawing code itself (BoardLens.c), and one source can't hold both. */
#undef NDEBUG
#include "../BoardLens.c"
#include <assert.h>
#include <string.h>

static uint8_t Ink[TB_H * TB_W];
static int lowest(void) {
    for (int y = TB_H - 1; y >= 0; y--)
        for (int x = 0; x < TB_W; x++) if (Ink[y * TB_W + x]) return y;
    return -1;
}
/* From the top of a list's block to the bottom of the last text box drawn in it, with more entries than a list shows and a block of this
 * height. The drawing calls don't say where a box ends, so its bottom is found by its text: the same word drawn alone in a box at the top. */
int board_list_drawn(bool todo, int height) {
    static TBData d;
    static TBTail tail;
    TIOBoardLensResult result;
    LensCanvas canvas = {Ink, &result, 0};
    TBCur c = {&canvas, 0, false, true, &tail};
    TBCtx x = {.lang = TLG_EN, .now = 1000000, .level = 80};
    TBRect r = {TB_CORE_X0, 0, TB_LIST_MIN_W, (int16_t)height};
    TBBlock b = {.type = todo ? TB_BLK_TODO_LIST : TB_BLK_SCHED_LIST};
    memset(&d, 0, sizeof d);
    d.todoN = d.schedN = 4;
    for (unsigned i = 0; i < TB_ROWS; i++) strcpy(d.todo[i], "gy");
    for (unsigned i = 0; i < TB_SCHED_MAX; i++) {
        d.title_of[i] = 0;
        d.times[i].start = 1003600;
        d.times[i].end = 1007200;
    }
    strcpy(d.titles[0], "gy");
    tb_gmtime(x.now, &x.today);
    memset(Ink, 0, sizeof Ink);
    (void)tb_label(&c, 0, 0, TB_LIST_MIN_W, TIO_LENS_FULL, "gy");
    int word = lowest();
    memset(Ink, 0, sizeof Ink);
    tb_block_draw(&c, &b, &r, &d, &x, TB_ST_REST);
    assert(word > 0 && !canvas.missing && c.ok);
    return lowest() - word + TB_TEXT_H;
}
