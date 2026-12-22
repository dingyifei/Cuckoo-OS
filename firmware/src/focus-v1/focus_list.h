#ifndef TIO_FOCUS_LIST_H
#define TIO_FOCUS_LIST_H
/* Stock 1.0.7.22 only (port-1 step 4d): the grid overlay's reading of stock's own app list. Pure: no stock call, no LVGL,
 * offsets from the caller, so a host test can drive it with a synthetic menu object.
 * Stock's list is three vectors in the menu object: records (20-byte ids, stock's then the module's, menu_records.h),
 * plug-ins (one fixed-size record each) and tiles (one per record, then one per plug-in; LVGL object at +obj, label at
 * +label). The grid shows tile i as item i, so stock's selected index names the same item in both. It reads the list
 * only when it is whole and is the one the records hook built: every tile has its object and label, tiles = records +
 * plug-ins, and the module records are exactly the last ones, in the module's adopted order. Anything else: false,
 * and the overlay stands down (the stock list shows). */
#include "../music-runtime-v1/menu_records.h"
enum {FM_LIST_MAX=64,FM_LIST_STOCK=255};
typedef struct {uint8_t count,records,id[FM_LIST_MAX];} FMList;   /* id: module tile id 0..6, or FM_LIST_STOCK (stock record or plug-in) */
typedef struct {unsigned records,plug_begin,plug_end,plug_bytes,tile_begin,tile_end,tile_bytes,tile_obj,tile_label;} FMListLayout;
/* The icon rows (NN of assets/menu-icons) of RayNeo's nine apps, by full package name and never by position: the phone can reorder and
 * hide them. Muse, plug-ins and apps that stock doesn't know are not here: they keep their own pictures.
 * tests/remote_app_name_test.py compares the names with stock's own app table. */
enum {FM_APPS=9,FM_ART_NONE=255};
typedef struct {const char *id;uint8_t length,row;} FMAppArt;
#define FM_APP_ART(id,row) {id,sizeof(id)-1,row}
static const FMAppArt fm_app_art[FM_APPS]={
 FM_APP_ART("com.rayneo.liteos.recorder",0),
 FM_APP_ART("com.rayneo.liteos.aiSubtitle",1),
 FM_APP_ART("com.rayneo.liteos.conversationAssist",2),
 FM_APP_ART("com.rayneo.liteos.todo",3),
 FM_APP_ART("com.rayneo.liteos.navigation",4),
 FM_APP_ART("com.rayneo.liteos.prompter",5),
 FM_APP_ART("com.rayneo.liteos.ai_memory",6),
 FM_APP_ART("com.rayneo.liteos.focusmode",7),
 FM_APP_ART("com.rayneo.liteos.translation",15)};
/* The icon row of a record of stock's list, or FM_ART_NONE. */
static inline unsigned fm_app_row(const uint8_t *record){
 if(m8_record_word(record,M8_RECORD_TYPE)==M8_TYPE_NO_ENTRY)return FM_ART_NONE;
 for(unsigned k=0;k<FM_APPS;k++)if(m8_record_is(record,fm_app_art[k].id,fm_app_art[k].length))return fm_app_art[k].row;
 return FM_ART_NONE;
}
static inline uint8_t *fm_list_ptr(const uint8_t *p,unsigned o){return *(uint8_t *const *)(const void *)(p+o);}
/* Whole vector of `bytes`-sized entries: its count, or -1. An empty vector (both NULL) has 0. */
static inline int fm_list_span(const uint8_t *b,const uint8_t *e,unsigned bytes){
 if(!b)return e?-1:0;if(e<b||(size_t)(e-b)%bytes)return -1;size_t n=(size_t)(e-b)/bytes;return n>FM_LIST_MAX?-1:(int)n;
}
static inline bool fm_list_read(const uint8_t *app,const FMListLayout *l,const uint8_t *ids,unsigned count,FMList *out){
 if(!app||!l||!ids||!out||!count||count>M8_RECORD_TILES)return false;
 int n=fm_list_span(fm_list_ptr(app,l->tile_begin),fm_list_ptr(app,l->tile_end),l->tile_bytes);
 int r=m8_records_count((const M8Records *)(const void *)(app+l->records));
 int p=fm_list_span(fm_list_ptr(app,l->plug_begin),fm_list_ptr(app,l->plug_end),l->plug_bytes);
 if(n<1||r<0||p<0||r+p!=n||(unsigned)r<count)return false;
 const uint8_t *tiles=fm_list_ptr(app,l->tile_begin),*rec=((const M8Records *)(const void *)(app+l->records))->begin;
 for(int i=0;i<n;i++){const uint8_t *t=tiles+(size_t)i*l->tile_bytes;if(!fm_list_ptr(t,l->tile_obj)||!fm_list_ptr(t,l->tile_label))return false;}
 unsigned first=(unsigned)r-count;
 for(int i=0;i<r;i++){int k=m8_record_tile(rec+(size_t)i*M8_RECORD_BYTES);
  if((unsigned)i<first?k>=0:k!=(int)ids[i-first])return false;out->id[i]=(uint8_t)(k<0?FM_LIST_STOCK:k);}
 for(int i=r;i<n;i++)out->id[i]=FM_LIST_STOCK;
 out->count=(uint8_t)n;out->records=(uint8_t)r;return true;
}
#endif
