/* menu_records.h (stock 1.0.7.22: the module tiles as records in stock's own app list, port-1 step 4c, D22 (b)), host only.
 * Synthetic ids and stock-shaped records; the allocator counts calls and can fail. Checks: which records are ours (short
 * form only), a failed allocation leaving the vector as it was, stock's records kept byte for byte in stock's order (one
 * of ours dropped), ours appended in the given order as type 0 and hide flag 0, the old block released once with exact
 * capacity, partial vectors and bad ids refused, an empty stock list, a second append replacing ours, and every module
 * id in short form. No stock call, no stock bytes. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "music-runtime-v1/menu_records.h"
static int fails,allocs,releases;static void *last_released;static int fail_alloc;
static void *al(size_t n){if(fail_alloc)return NULL;allocs++;return malloc(n);}
static void rl(void *p){releases++;last_released=p;free(p);}
#define CHECK(c,m) do{if(!(c)){fails++;printf("FAIL %s\n",m);}}while(0)
static void put_short(uint8_t *r,const char *s,uint32_t type,uint32_t hide){memset(r,0,20);size_t n=strlen(s);r[0]=(uint8_t)(n<<1);memcpy(r+1,s,n+1);memcpy(r+12,&type,4);memcpy(r+16,&hide,4);}
static void put_long(uint8_t *r,char *heap,uint32_t len){memset(r,0,20);uint32_t cap=0x11;memcpy(r,&cap,4);memcpy(r+4,&len,4);memcpy(r+8,&heap,sizeof heap<4?sizeof heap:4);}
int main(void){
 /* The 32-bit layout matters only on the target: here the records are opaque 20-byte units. */
 uint8_t *b=malloc(3*20);put_short(b,"fixtureA",0,0);put_short(b+20,"tio.music",0,0);put_short(b+40,"fixB",2,0);
 uint8_t before[60];memcpy(before,b,60);
 M8Records v={b,b+60,b+60};
 CHECK(m8_record_tile(b)==-1&&m8_record_tile(b+20)==2&&m8_record_tile(b+40)==-1,"record_tile on short ids");
 uint8_t lg[20];put_long(lg,(char*)0,15);CHECK(m8_record_tile(lg)==-1,"a long-form record is never ours");
 uint8_t lg2[20];put_short(lg2,"tio.disp",0,0);lg2[0]|=1u;CHECK(m8_record_tile(lg2)==-1,"the long-form bit alone makes a record not ours, whatever its bytes");
 const uint8_t ids[]={6,0,4};
 fail_alloc=1;int r=m8_records_append(&v,ids,3,al,rl);CHECK(r==-1&&v.begin==b&&v.end==b+60&&!memcmp(b,before,60),"alloc failure leaves the vector as it was");
 fail_alloc=0;r=m8_records_append(&v,ids,3,al,rl);
 CHECK(r==3,"three module records written");
 CHECK(m8_records_count(&v)==5,"two stock records kept (our id dropped) + three ours");
 CHECK(!memcmp(v.begin,before,20)&&!memcmp(v.begin+20,before+40,20),"stock records byte-identical, in stock order");
 CHECK(m8_record_tile(v.begin+40)==6&&m8_record_tile(v.begin+60)==0&&m8_record_tile(v.begin+80)==4,"module records in the given order");
 uint32_t t,h;memcpy(&t,v.begin+40+12,4);memcpy(&h,v.begin+40+16,4);CHECK(t==0&&h==0,"type 0 and hide flag 0 (F2)");
 CHECK(v.begin[40]==(uint8_t)(7<<1)&&!memcmp(v.begin+41,"tio.cam",8),"short-form string: length<<1, text, NUL");
 CHECK(releases==1&&last_released==b&&v.cap==v.end,"old block released once; exact capacity");
 M8Records bad={v.begin,v.begin+30,v.begin+40};CHECK(m8_records_append(&bad,ids,1,al,rl)==-1,"a partial record is refused");
 CHECK(v.begin[80]==(uint8_t)(9<<1)&&!memcmp(v.begin+81,"tio.tuner",10),"the tuner's record");
 const uint8_t badid[]={7};CHECK(m8_records_append(&v,badid,1,al,rl)==-1&&m8_records_count(&v)==5,"an id past 6 is refused");
 M8Records empty={0,0,0};r=m8_records_append(&empty,ids,2,al,rl);CHECK(r==2&&m8_records_count(&empty)==2&&releases==1,"empty stock list: ours only, nothing released");
 r=m8_records_append(&v,ids,3,al,rl);CHECK(r==3&&m8_records_count(&v)==5,"a second append replaces ours, never duplicates");
 for(unsigned k=0;k<M8_RECORD_TILES;k++)CHECK(m8_id_len(m8_record_ids[k])<=M8_SHORT_MAX,"every id short-form");
 free(v.begin);free(empty.begin);
 printf("%s: %d failure(s)\n",fails?"FAIL":"PASS",fails);return fails!=0;
}
