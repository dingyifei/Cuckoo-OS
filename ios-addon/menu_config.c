#include "menu_config.h"
#include <string.h>
static uint32_t u32(const uint8_t *p){return (uint32_t)p[0]|(uint32_t)p[1]<<8|(uint32_t)p[2]<<16|(uint32_t)p[3]<<24;}
static void w32(uint8_t *p,uint32_t v){for(unsigned i=0;i<4;i++)p[i]=(uint8_t)(v>>(i*8));}
uint32_t tml_crc(const uint8_t *p,size_t n){uint32_t c=~0u;for(size_t i=0;i<n;i++){c^=p[i];for(unsigned b=0;b<8;b++)c=(c>>1)^(0xedb88320u&-(c&1));}return ~c;}
static bool rows_ok(unsigned n){return n==TML_CAROUSEL||n==2||n==3;}
bool tml_detent_valid(unsigned d){return d>=TML_DETENT_MIN&&d<=TML_DETENT_MAX&&d%TML_DETENT_STEP==0;}
unsigned tml_detent(const TMLStored *s){return s&&s->detent?s->detent:TML_DETENT_DEFAULT;}
unsigned tml_fast(const TMLStored *s){return s&&s->fast&&s->fast<=TML_FAST_LEVELS?s->fast-1u:TML_FAST_DEFAULT;}
unsigned tml_text(const TMLStored *s){return s&&s->text&&s->text<=TML_TEXT_SIZES?s->text-1u:TML_TEXT_DEFAULT;}
/* The peer byte and D rules, shared by tml_decode and tml_accept. A query carries neither; a SET carries D only with TML_PEER_TMG9; the
 * carousel needs TMG8 or newer; a grid layout needs no peer byte (TMG7 form) and may carry TMG9 so that D can ride with it. TML_PEER_FAST
 * goes wherever TMG9 goes, and on a query too: it asks for the fast-turn setting in the reply. TML_PEER_TEXT goes wherever TML_PEER_FAST goes
 * and asks for the text size as well. Only these two carry the fast-turn setting, and only the second a text size. */
static bool peer_ok(const TMLCommand *q){
 const bool text=q->caps==TML_PEER_TEXT,fast=text||q->caps==TML_PEER_FAST;
 if(q->fast&&(q->op!=TML_SET||!fast||q->fast>TML_FAST_LEVELS))return false;
 if(q->text&&(q->op!=TML_SET||!text||q->text>TML_TEXT_SIZES))return false;
 if(q->op!=TML_SET)return (!q->caps||fast)&&!q->detent;
 const bool newer=q->caps==TML_PEER_TMG9||fast;
 if(q->detent&&(!newer||!tml_detent_valid(q->detent)))return false;
 return newer||(q->rows==TML_CAROUSEL?q->caps==TML_PEER_TMG8:!q->caps);
}
bool tml_decode(const uint8_t *p,size_t n,TMLCommand *q){
 if(!p||!q||n!=32||memcmp(p,"TMG2",4)||p[4]!=1||p[5]>1||p[7]>TML_PEER_TEXT||!u32(p+8)||!u32(p+20)||u32(p+28)!=tml_crc(p,28))return false;
 *q=(TMLCommand){.request=u32(p+8),.token=u32(p+12),.generation=u32(p+16),.client=u32(p+20),.detent=u32(p+24),.op=p[5],.rows=p[6],.caps=p[7]};
 if(q->caps>=TML_PEER_FAST){if(q->caps==TML_PEER_FAST&&p[27])return false;q->detent&=0xffffu;q->fast=p[26];q->text=p[27];}   /* D, the fast-turn setting and the text size share the word */
 if(!peer_ok(q))return false;
 return q->op==TML_QUERY?(!q->rows&&!q->token&&!q->generation):(rows_ok(q->rows)&&q->token);
}
void tml_encode(uint8_t *p,const TMLCommand *q){memset(p,0,32);memcpy(p,"TMG2",4);p[4]=1;p[5]=q->op;p[6]=q->rows;p[7]=q->caps;w32(p+8,q->request);w32(p+12,q->token);w32(p+16,q->generation);w32(p+20,q->client);w32(p+24,q->detent|(uint32_t)q->fast<<16|(uint32_t)q->text<<24);w32(p+28,tml_crc(p,28));}
size_t tml_carrier(uint8_t *p,const uint8_t *raw,bool reply){static const char h[]="0123456789abcdef";const uint8_t head[]={8,1,16,127,26,68};memcpy(p,head,6);memcpy(p+6,reply?"TMA:":"TML:",4);for(unsigned i=0;i<32;i++){p[10+2*i]=h[raw[i]>>4];p[11+2*i]=h[raw[i]&15];}return 74;}
static int hex(uint8_t c){return c>='0'&&c<='9'?c-'0':c>='a'&&c<='f'?c-'a'+10:-1;}
bool tml_uncarrier(const uint8_t *p,size_t n,uint8_t *raw,bool reply){const uint8_t h[]={8,1,16,127,26,68};if(!p||!raw||n!=74||memcmp(p,h,6)||memcmp(p+6,reply?"TMA:":"TML:",4))return false;for(unsigned i=0;i<32;i++){int a=hex(p[10+2*i]),b=hex(p[11+2*i]);if(a<0||b<0)return false;raw[i]=(uint8_t)(a*16+b);}return true;}
/* Byte 6 is D/50: 0 (the default 400, and what TMG7/TMG8 wrote) or 6..12. */
static bool detent_byte(unsigned b){return !b||tml_detent_valid(b*TML_DETENT_STEP);}
/* Byte 7: the fast-turn setting in bits 0 and 1 as 1 + the level, the text size in bits 4 and 5 as 1 + the size, 0 the default of each (and what
 * every older build wrote). The other bits are 0. */
static bool settings_byte(unsigned b){unsigned fast=b&((1u<<TML_TEXT_SHIFT)-1u);return fast<=TML_FAST_LEVELS&&b>>TML_TEXT_SHIFT<=TML_TEXT_SIZES;}
static bool record(const uint8_t *p,int n){return n==20&&!memcmp(p,"TMC2",4)&&p[4]==1&&rows_ok(p[5])&&detent_byte(p[6])&&settings_byte(p[7])&&u32(p+8)&&!u32(p+12)&&u32(p+16)==tml_crc(p,16);}
TMLStored tml_load(const TMLIO *io){
 TMLStored s={.rows=3,.bank=1,.readable=true,.detent=TML_DETENT_DEFAULT};uint8_t b[21];
 for(unsigned i=0;i<2;i++){int n=io->read(io->ctx,i,b,sizeof b);if(n<0){s.readable=false;continue;}if(!record(b,n))continue;uint32_t g=u32(b+8);if(g>s.generation){s.rows=b[5];s.detent=b[6]?b[6]*TML_DETENT_STEP:TML_DETENT_DEFAULT;s.fast=b[7]&((1u<<TML_TEXT_SHIFT)-1u);s.text=b[7]>>TML_TEXT_SHIFT;s.generation=g;s.bank=i;}}
 return s;
}
/* Reads the record again. A failed read (tml_load then has the older record, or the defaults) changes none of the settings in use. */
static bool reread(const TMLIO *io,TMLStored *s){TMLStored latest=tml_load(io);if(latest.readable)*s=latest;else s->readable=false;return latest.readable;}
/* Persists a layout, D, the fast-turn setting and/or the text size. detent 0 keeps the current D, fast 0 the current setting, text 0 the current
 * size; a record is skipped only when none of the four would change. */
static bool store(const TMLIO *io,TMLStored *s,unsigned rows,unsigned detent,unsigned fast,unsigned text){
 if(!rows_ok(rows)||!s->readable||(detent&&!tml_detent_valid(detent))||fast>TML_FAST_LEVELS||text>TML_TEXT_SIZES)return false;
 unsigned live=tml_detent(s),want=detent?detent:live,level=fast?fast-1u:tml_fast(s),size=text?text-1u:tml_text(s);
 if(rows==s->rows&&want==live&&level==tml_fast(s)&&size==tml_text(s))return true; /* Idempotent; no repeated flash writes. */
 if(s->generation==UINT32_MAX)return false;
 uint8_t b[20]={0};memcpy(b,"TMC2",4);b[4]=1;b[5]=(uint8_t)rows;b[6]=want==TML_DETENT_DEFAULT?0:(uint8_t)(want/TML_DETENT_STEP);w32(b+8,s->generation+1);
 b[7]=(uint8_t)((level==TML_FAST_DEFAULT?0:level+1u)|(size==TML_TEXT_DEFAULT?0:(size+1u)<<TML_TEXT_SHIFT));w32(b+16,tml_crc(b,16));
 unsigned target=s->bank^1;uint32_t generation=s->generation+1;
 bool ok=io->write(io->ctx,target,b,sizeof b);const bool back=reread(io,s);
 return ok&&back&&s->generation==generation&&s->rows==rows&&tml_detent(s)==want&&tml_fast(s)==level&&tml_text(s)==size&&s->bank==target;
}
bool tml_store(const TMLIO *io,TMLStored *s,unsigned rows,unsigned detent){return store(io,s,rows,detent,0,0);}
bool tml_store_knob(const TMLIO *io,TMLStored *s,unsigned rows,unsigned detent,unsigned fast){return store(io,s,rows,detent,fast,0);}
bool tml_store_text(const TMLIO *io,TMLStored *s,unsigned rows,unsigned detent,unsigned text){return store(io,s,rows,detent,0,text);}
unsigned tml_accept(TMLState *s,const TMLCommand *q,uint32_t now,uint32_t nonce,bool allowed,const TMLIO *io){
 if(!allowed){s->token=0;return TML_BLOCKED;}
 if(!peer_ok(q)){s->token=0;return TML_BLOCKED;} /* defence in depth for every op: tml_decode already refuses it (a query with a peer byte or D; a carousel without the peer byte; D without TMG9 or out of range) */
 if(q->op==TML_QUERY){s->token=0;if(!reread(io,&s->stored))return TML_STORAGE;if(!nonce)return TML_UNAVAILABLE;s->token=nonce;s->client=q->client;s->issued=now;return TML_OK;}
 if(!s->token||q->token!=s->token||q->client!=s->client||q->generation!=s->stored.generation||(uint32_t)(now-s->issued)>120000)return TML_SESSION;
 s->token=0;return store(io,&s->stored,q->rows,q->detent,q->fast,q->text)?TML_OK:TML_STORAGE;
}
/* Byte 27 of the reply: what the phone's peer byte says it can read. */
static uint8_t settings_out(const TMLStored *s,unsigned caps){return (uint8_t)((caps>=TML_PEER_FAST?tml_fast(s)+1u:0)|(caps==TML_PEER_TEXT?(tml_text(s)+1u)<<TML_TEXT_SHIFT:0));}
void tml_reply(uint8_t *p,const TMLState *s,const TMLCommand *q,unsigned result){memset(p,0,32);memcpy(p,"TMA2",4);p[4]=1;p[5]=q->op;p[6]=(uint8_t)s->stored.rows;p[7]=(uint8_t)result;w32(p+8,q->request);w32(p+12,s->token);w32(p+16,s->stored.generation);w32(p+20,q->client);p[24]=28;p[25]=2;p[26]=220;p[27]=settings_out(&s->stored,q->caps);w32(p+28,tml_crc(p,28));}
