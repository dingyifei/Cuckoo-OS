// The lyrics lead (MusicLead.h) against the glasses' own line picking (music.c, byte-identical with the firmware's):
// - how a stored setting is read: unset is the default, 0 is "Off", anything else is held to 0...3000 ms in steps of 250;
// - the position sent to the lens is song position + lead, never past what a packet may carry and never wrapped;
// - the lens then shows the line it would show if every row were moved earlier by the lead, whatever the song, the position, the
//   lead and the time since the packet. A row stamped after the song's end is the one exception: it stays unshown, as today.
#import <Foundation/Foundation.h>
#include "MusicLead.h"
#include "music.h"
#include <stdio.h>
#include <string.h>
static unsigned Checks,Failed;
#define CHECK(x) do { Checks++; if(!(x)){Failed++;fprintf(stderr,"FAIL line %d: %s\n",__LINE__,#x);} } while(0)

static uint32_t Seed=7;
static uint32_t Below(uint32_t n){Seed=Seed*1664525u+1013904223u;return (Seed>>8)%n;}   // the same cases on every run
static void Put(uint8_t *p,uint32_t v){for(unsigned i=0;i<4;i++)p[i]=(uint8_t)(v>>(8*i));}
static uint32_t Seq;
static enum TMResult Send(TMMusic *m,unsigned op,unsigned flags,uint32_t gen,const void *data,size_t n){
 uint8_t b[TM_PACKET_MAX];TMPacket q;size_t k=tm_encode(b,sizeof b,op,flags,1,gen,++Seq,0,data,n);
 return k&&tm_decode(b,k,&q)?tm_receive(m,&q,0):TM_BAD;
}
// A song on the lens at tick 0: OPEN with the position, then the rows, each moved earlier by rowLead.
static BOOL Show(TMMusic *m,uint32_t gen,const uint32_t *rows,unsigned n,uint32_t rowLead,uint32_t position,uint32_t duration,BOOL playing){
 uint8_t state[TM_STATE_BYTES]={0},lyrics[64*8];Put(state,position);Put(state+4,duration);state[8]=playing;
 if(Send(m,TM_OPEN,0,gen,state,sizeof state)!=TM_OK)return NO;
 for(unsigned i=0;i<n;i++){uint8_t *r=lyrics+8*i;Put(r,rows[i]>rowLead?rows[i]-rowLead:0);r[4]=2;r[5]=0;r[6]=(uint8_t)('a'+i/26);r[7]=(uint8_t)('a'+i%26);}
 return Send(m,TM_LYRICS,1,gen,lyrics,8*n)==TM_OK;
}

int main(void){@autoreleasepool{
 // The stored setting.
 CHECK(TMLeadRead(false,0)==TM_LEAD_DEFAULT_MS&&TMLeadRead(false,1750)==TM_LEAD_DEFAULT_MS);   // unset
 CHECK(TM_LEAD_DEFAULT_MS==500);
 CHECK(TMLeadRead(true,0)==0);                                                                  // "Off" is a choice, not unset
 for(uint32_t ms=0;ms<=3000;ms+=250)CHECK(TMLeadRead(true,ms)==ms);
 CHECK(TMLeadRead(true,124)==0&&TMLeadRead(true,125)==250&&TMLeadRead(true,374)==250&&TMLeadRead(true,375)==500&&TMLeadRead(true,2999)==3000);
 CHECK(TMLeadRead(true,-1)==0&&TMLeadRead(true,INT64_MIN)==0&&TMLeadRead(true,3001)==3000&&TMLeadRead(true,INT64_MAX)==3000);

 // The position.
 for(unsigned i=0;i<1000;i++){uint32_t p=Below(TM_LEAD_POSITION_MAX_MS+1);CHECK(TMLeadPosition(p,0)==p);}
 CHECK(TMLeadPosition(0,500)==500&&TMLeadPosition(61234,3000)==64234);
 CHECK(TMLeadPosition(TM_LEAD_POSITION_MAX_MS-100,3000)==TM_LEAD_POSITION_MAX_MS&&TMLeadPosition(UINT32_MAX,3000)==TM_LEAD_POSITION_MAX_MS);
 {
  uint8_t state[TM_STATE_BYTES]={0},b[TM_PACKET_MAX];Put(state,TMLeadPosition(UINT32_MAX,3000));
  CHECK(tm_encode(b,sizeof b,TM_CLOCK,0,1,1,1,0,state,sizeof state)>0);   // the lens takes the largest one
 }

 // Moved rows against a moved position.
 static TMMusic rows,position;uint32_t gen=0;unsigned cases=0,differ=0,failed=0;
 for(unsigned song=0;song<400;song++){
  uint32_t t[40],n=1+Below(40),at=Below(5000);for(unsigned i=0;i<n;i++){t[i]=at;at+=Below(4000);}
  uint32_t duration=t[n-1]+Below(8000);   // often ends within the lead of its last row: the lens then caps the position
  for(unsigned k=0;k<50;k++){
   uint32_t lead=250*Below(13),p=Below(duration+1);BOOL playing=Below(2);gen++;
   if(!Show(&rows,gen,t,n,lead,p,duration,playing)||!Show(&position,gen,t,n,0,TMLeadPosition(p,lead),duration,playing)){failed++;continue;}
   for(unsigned s=0;s<3;s++){uint32_t now=s?Below(20001):0;int a=tm_line(&rows,now),b=tm_line(&position,now);cases++;differ+=a!=b;}
  }
 }
 printf("moved rows against a moved position: %u cases, %u differ, %u songs refused\n",cases,differ,failed);
 CHECK(cases==60000&&!differ&&!failed);

 // Rows that start within the lead: only the last of them shows. The rows past the song's end never do.
 const uint32_t start[]={0,1000,2500,6000},end[]={0,9000,10500};
 CHECK(Show(&position,++gen,start,4,0,TMLeadPosition(0,3000),200000,NO)&&tm_line(&position,0)==2);
 CHECK(Show(&position,++gen,end,3,0,TMLeadPosition(9500,3000),10000,NO)&&tm_line(&position,0)==1);
 // A song of unknown length: with length 0 the lens stands at the first line for good; with the largest length it moves.
 const uint32_t unknown[]={0,5000};
 CHECK(Show(&position,++gen,unknown,2,0,1000,0,YES)&&tm_position(&position,9000)==0&&tm_line(&position,9000)==0);
 CHECK(Show(&position,++gen,unknown,2,0,1000,TM_LEAD_POSITION_MAX_MS,YES)&&tm_position(&position,9000)==10000&&tm_line(&position,9000)==1);
 // With the position as the length it stands there, however long the packet says playing.
 CHECK(Show(&position,++gen,unknown,2,0,1000,1000,YES)&&tm_position(&position,20000)==1000&&tm_line(&position,20000)==0);
 if(Failed){fprintf(stderr,"music-lead: %u of %u checks failed\n",Failed,Checks);return 1;}
 printf("music-lead: PASS (%u checks)\n",Checks);
}return 0;}
