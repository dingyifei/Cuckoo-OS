#pragma once
/* The box of a clock on the glasses, for the phone's picture of a page and for what the phone lets the user choose. The glasses measure solid, thin and
 * hollow digits in RayNeo's font (Roboto Condensed) and lay Main out around that; the design's table in tb_clock.h has other sizes for them. These are
 * the measured ones: the widest time at each size. Every other clock is drawn from the glasses' own tables, whose sizes the design has.
 * It includes nothing, because the picture is drawn with the firmware's headers and the rest of the app has copies of them: include tb_mainlay.h of
 * either before it. The arguments are those of TBMLBox. */
static inline bool tio_board_clock_box(void *ctx, TBClockPick *p, int *w, int *h)
{
  static const uint8_t box[TB_STYLE_HOLLOW + 1][TB_SIZE_XL + 1][2] = {   /* [style][size] = {w, h}; 0: never drawn */
    [TB_STYLE_SOLID] = {[TB_SIZE_M] = {105, 36}, [TB_SIZE_L] = {157, 53}, [TB_SIZE_XL] = {206, 71}},
    [TB_STYLE_THIN] = {[TB_SIZE_M] = {101, 36}, [TB_SIZE_L] = {152, 53}, [TB_SIZE_XL] = {202, 71}},
    [TB_STYLE_HOLLOW] = {[TB_SIZE_L] = {161, 57}, [TB_SIZE_XL] = {212, 77}},
  };
  if (p->style > TB_STYLE_HOLLOW || p->size > TB_SIZE_XL || !box[p->style][p->size][0]) return tb_ml_design_box(ctx, p, w, h);
  *w = box[p->style][p->size][0];
  *h = box[p->style][p->size][1];
  return true;
}
