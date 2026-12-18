#include "shell_codec.h"
#include <string.h>
/* The places the path rules refuse, found in our sources and the stock 1.0.7.22 AP (idx.py --release 1.0.7.22 --promoted;
 * the string addresses: the bt-shell fw HANDOFF, section 5):
 * - The recordings folder /mnt/nand_data/recordings: rec-v1/rec_guard.c:13 (REC_LIST in it); two stock copies of the string
 *   '/mnt/nand_data/recordings' (one loaded by FUN_106278f4 and FUN_1062e254, one by the OTA transfer's "clear recordings"
 *   at FUN_10859438) and '/mnt/nand_data/recordings/recordings_info.json' (FUN_10627b88 and FUN_1062b708). No other
 *   recordings folder is named in the AP's strings.
 * - The PIN lock record /mnt/nand_data/turbo_lock_v1_0.cfg and _1.cfg (lock-v1/lock_files.inc:2): refused as the name
 *   prefix /mnt/nand_data/turbo_lock, so both banks and any later one are covered.
 * - Sound files: stock records to /tmp/record.wav, /tmp/speaker.wav and /tmp/auth.wav (three AP strings) and keeps .pcm,
 *   .opus and .wav files in /mnt/nand_data; cat refuses every .wav, .pcm and .opus name.
 * The refused names are matched without regard to case, so a case-folding file system can't reach them by another spelling. */
static const char recordings[]="/mnt/nand_data/recordings",lock_record[]="/mnt/nand_data/turbo_lock";
static const char *const tree_roots[]={"/mnt/nand_data","/mnt/nand_ota","/data","/etc","/proc","/tmp"};   /* ls, stat */
static const char *const cat_under[]={"/mnt/nand_ota","/mnt/nand_data/ota","/proc","/etc","/tmp"};      /* strictly below */
static const char cat_prefix[]="/mnt/nand_data/turbo_br";                                               /* a name prefix */
static const char *const sounds[]={".wav",".pcm",".opus"};
static const uint32_t caps[TSH_CMD_LAST+1]={0,256,64,1024,256,16384,64,65536,8192,16384,32,1024};
static uint32_t u32(const uint8_t *p){return (uint32_t)p[0]|(uint32_t)p[1]<<8|(uint32_t)p[2]<<16|(uint32_t)p[3]<<24;}
static void w32(uint8_t *p,uint32_t v){for(unsigned i=0;i<4;i++)p[i]=(uint8_t)(v>>(8*i));}
static bool zero(const uint8_t *p,size_t n){for(size_t i=0;i<n;i++)if(p[i])return false;return true;}
uint32_t tsh_crc(const uint8_t *p,size_t n){uint32_t c=~0u;for(size_t i=0;i<n;i++){c^=p[i];for(unsigned b=0;b<8;b++)c=(c>>1)^(0xedb88320u&(0u-(c&1)));}return ~c;}
uint32_t tsh_cap(unsigned cmd){return cmd>=1&&cmd<=TSH_CMD_LAST?caps[cmd]:0;}
bool tsh_takes_path(unsigned cmd){return cmd==TSH_CMD_LS||cmd==TSH_CMD_STAT||cmd==TSH_CMD_CAT;}
void tsq_encode(uint8_t *p,const TSHRequest *q){
 memset(p,0,TSH_RAW);memcpy(p,"TSQ1",4);p[4]=1;p[5]=q->op;p[6]=q->cmd;p[7]=q->part;w32(p+8,q->session);w32(p+12,q->sequence);
 w32(p+16,q->arg);memcpy(p+20,q->data,TSH_PIECE);w32(p+28,tsh_crc(p,28));
}
bool tsq_decode(const uint8_t *p,size_t n,TSHRequest *q){
 if(!p||!q||n!=TSH_RAW||memcmp(p,"TSQ1",4)||p[4]!=1||u32(p+28)!=tsh_crc(p,28))return false;
 memset(q,0,sizeof *q);q->op=p[5];q->cmd=p[6];q->part=p[7];q->session=u32(p+8);q->sequence=u32(p+12);q->arg=u32(p+16);
 memcpy(q->data,p+20,TSH_PIECE);return true;
}
unsigned tsq_rule(const TSHRequest *q){
 if(!q->sequence||q->op<TSH_OP_OPEN||q->op>TSH_OP_LAST||(q->op==TSH_OP_OPEN)!=!q->session)return TSH_R_INVALID;
 switch(q->op){
 case TSH_OP_OPEN:
  if(q->cmd||q->part||!zero(q->data,TSH_PIECE))return TSH_R_INVALID;
  return q->arg==TSH_TIER_A?TSH_R_OK:TSH_R_TIER;
 case TSH_OP_CLOSE:return q->cmd||q->part||q->arg||!zero(q->data,TSH_PIECE)?TSH_R_INVALID:TSH_R_OK;
 case TSH_OP_PATH:{
  unsigned count=q->part&15u,index=q->part>>4;
  if(q->cmd||q->arg||!count)return TSH_R_INVALID;
  return count>TSH_PIECES||index>=count?TSH_R_LONG:TSH_R_OK;
 }
 default:
  if(q->part||!zero(q->data,TSH_PIECE))return TSH_R_INVALID;
  return tsh_cap(q->cmd)?TSH_R_OK:TSH_R_CMD;
 }
}
/* A reply's CRC covers bytes 0..27 and the payload: the reply is checked as a whole. */
static uint32_t reply_crc(const uint8_t *p,size_t n){
 uint32_t c=~0u;
 for(size_t i=0;i<n;i++){if(i>=28&&i<TSH_RAW)continue;c^=p[i];for(unsigned b=0;b<8;b++)c=(c>>1)^(0xedb88320u&(0u-(c&1)));}
 return ~c;
}
size_t tsr_encode(uint8_t *p,const TSHReply *r){
 unsigned n=r->result==TSH_R_OK&&r->length<=TSH_PAGE?r->length:0;
 memset(p,0,TSH_RAW);memcpy(p,"TSR1",4);p[4]=1;p[5]=r->result;p[6]=r->op;p[7]=r->cmd;w32(p+8,r->session);w32(p+12,r->sequence);
 if(r->result==TSH_R_OK){w32(p+16,r->offset);w32(p+20,r->total);p[24]=(uint8_t)(r->flags&3u);}
 p[26]=(uint8_t)n;p[27]=(uint8_t)(n>>8);memcpy(p+TSH_RAW,r->payload,n);
 w32(p+28,reply_crc(p,TSH_RAW+n));return TSH_RAW+n;
}
bool tsr_decode(const uint8_t *p,size_t n,TSHReply *r){
 if(!p||!r||n<TSH_RAW||n>TSH_REPLY_MAX||memcmp(p,"TSR1",4)||p[4]!=1||p[5]>TSH_R_LAST||p[6]<TSH_OP_OPEN||p[6]>TSH_OP_LAST)return false;
 unsigned length=(unsigned)p[26]|(unsigned)p[27]<<8,flags=(unsigned)p[24]|(unsigned)p[25]<<8;
 if(n!=TSH_RAW+length||flags&~3u||!u32(p+12))return false;
 if(u32(p+28)!=reply_crc(p,n))return false;
 if(p[5]!=TSH_R_OK&&(length||flags||u32(p+16)||u32(p+20)))return false;   /* a refusal carries nothing */
 memset(r,0,sizeof *r);r->result=p[5];r->op=p[6];r->cmd=p[7];r->session=u32(p+8);r->sequence=u32(p+12);r->offset=u32(p+16);
 r->total=u32(p+20);r->flags=(uint16_t)flags;r->length=(uint16_t)length;memcpy(r->payload,p+TSH_RAW,length);return true;
}
static const uint8_t head[]={8,1,16,127,26,68};
static const char hexdigit[]="0123456789abcdef";
size_t tsq_carrier(uint8_t *p,const uint8_t *raw){
 memcpy(p,head,6);memcpy(p+6,"TSQ:",4);
 for(unsigned i=0;i<TSH_RAW;i++){p[10+2*i]=(uint8_t)hexdigit[raw[i]>>4];p[11+2*i]=(uint8_t)hexdigit[raw[i]&15];}return TSH_CARRIER;
}
static int hex(uint8_t c){return c>='0'&&c<='9'?c-'0':c>='a'&&c<='f'?c-'a'+10:-1;}
bool tsq_uncarrier(const uint8_t *p,size_t n,uint8_t *raw){
 if(!p||!raw||n!=TSH_CARRIER||memcmp(p,head,6)||memcmp(p+6,"TSQ:",4))return false;
 uint8_t d[TSH_RAW];for(unsigned i=0;i<TSH_RAW;i++){int a=hex(p[10+2*i]),b=hex(p[11+2*i]);if(a<0||b<0)return false;d[i]=(uint8_t)(a*16+b);}
 memcpy(raw,d,TSH_RAW);return true;
}
static const char prefix[]="{\"cmd\":\"turbo_shell_v1\",\"payload\":{\"data\":\"",suffix[]="\"}}";
_Static_assert(sizeof prefix-1+sizeof suffix-1==TSH_JSON_FIXED&&TSH_ENVELOPE_SIZE(TSH_REPLY_MAX)<=TSH_WIRE_MAX,"the largest reply fits");
size_t tsr_envelope(uint8_t *out,const uint8_t *record,size_t n){
 if(n<TSH_RAW||n>TSH_REPLY_MAX)return 0;
 size_t len=TSH_JSON_FIXED+2*n,pos=0;   /* 110..622: one varint byte up to a 40-byte record, then two */
 out[pos++]=8;out[pos++]=1;out[pos++]=16;out[pos++]=6;out[pos++]=26;
 if(len<128)out[pos++]=(uint8_t)len;else{out[pos++]=(uint8_t)((len&127)|128);out[pos++]=(uint8_t)(len>>7);}
 memcpy(out+pos,prefix,sizeof prefix-1);pos+=sizeof prefix-1;
 for(size_t i=0;i<n;i++){out[pos++]=(uint8_t)hexdigit[record[i]>>4];out[pos++]=(uint8_t)hexdigit[record[i]&15];}
 memcpy(out+pos,suffix,sizeof suffix-1);return pos+sizeof suffix-1;
}
bool tsr_unenvelope(const uint8_t *p,size_t n,uint8_t *record,size_t *got){
 if(!p||!record||!got||n<6||p[0]!=8||p[1]!=1||p[2]!=16||p[3]!=6||p[4]!=26)return false;
 size_t len=p[5],head=6;
 if(len&128){if(n<7||!p[6]||p[6]&128)return false;len=(len&127)|(size_t)p[6]<<7;head=7;if(len<128)return false;}   /* minimal only */
 if(n!=head+len||len<TSH_JSON_FIXED+2*TSH_RAW||len>TSH_JSON_FIXED+2*TSH_REPLY_MAX||(len-TSH_JSON_FIXED)%2)return false;
 if(memcmp(p+head,prefix,sizeof prefix-1)||memcmp(p+n-(sizeof suffix-1),suffix,sizeof suffix-1))return false;
 const uint8_t *h=p+head+sizeof prefix-1;size_t bytes=(len-TSH_JSON_FIXED)/2;
 for(size_t i=0;i<bytes;i++){int a=hex(h[2*i]),b=hex(h[2*i+1]);if(a<0||b<0)return false;record[i]=(uint8_t)(a*16+b);}
 *got=bytes;return true;
}
void tsh_path_reset(TSHPath *t){memset(t,0,sizeof *t);}
unsigned tsh_path_piece(TSHPath *t,const TSHRequest *q){
 unsigned count=q->part&15u,index=q->part>>4;
 if(index==0)tsh_path_reset(t);   /* a new piece 0 drops any half path, and a whole one */
 else if(t->done||!t->count||index!=t->next||count!=t->count){tsh_path_reset(t);return TSH_R_LONG;}
 size_t at=(size_t)index*TSH_PIECE;bool last=index+1==count,ended=false;
 for(unsigned i=0;i<TSH_PIECE;i++){
  uint8_t c=q->data[i];
  if(!c){if(!last||!i){tsh_path_reset(t);return TSH_R_PATH;}ended=true;continue;}   /* no zero inside, no empty piece */
  if(ended){tsh_path_reset(t);return TSH_R_PATH;}   /* bytes after the end */
  t->text[at+i]=(char)c;
 }
 t->count=(uint8_t)count;t->next=(uint8_t)(index+1);t->done=last;return TSH_R_OK;
}
const char *tsh_path_get(const TSHPath *t){return t->done?t->text:NULL;}
unsigned tsh_path_count(const char *path){
 size_t n=strlen(path);return n&&n<=TSH_PATH_MAX?(unsigned)((n+TSH_PIECE-1)/TSH_PIECE):0;
}
void tsh_path_split(const char *path,unsigned index,uint8_t *data){
 size_t n=strlen(path);memset(data,0,TSH_PIECE);
 for(size_t i=0;i<TSH_PIECE&&(size_t)index*TSH_PIECE+i<n;i++)data[i]=(uint8_t)path[(size_t)index*TSH_PIECE+i];
}
static char lower(char c){return c>='A'&&c<='Z'?(char)(c-'A'+'a'):c;}
/* path is root or below it (whole elements); below: strictly below. */
static bool under(const char *path,const char *root,bool fold,bool below){
 size_t i=0;for(;root[i];i++)if(fold?lower(path[i])!=root[i]:path[i]!=root[i])return false;
 return path[i]=='/'||(!below&&!path[i]);
}
static bool starts(const char *path,const char *prefix,bool fold){
 for(size_t i=0;prefix[i];i++)if(fold?lower(path[i])!=prefix[i]:path[i]!=prefix[i])return false;
 return true;
}
static bool ends(const char *path,size_t n,const char *suffix){
 size_t k=strlen(suffix);if(n<k)return false;
 for(size_t i=0;i<k;i++)if(lower(path[n-k+i])!=suffix[i])return false;
 return true;
}
unsigned tsh_path_rule(const char *path,unsigned cmd,char *out){
 size_t n=0,i=0;out[0]=0;
 if(!tsh_takes_path(cmd))return TSH_R_OK;
 if(!path||path[0]!='/')return TSH_R_PATH;
 for(;path[i];i++){
  if(i>=TSH_PATH_MAX)return TSH_R_LONG;
  char c=path[i];if(c<0x20||c>0x7e)return TSH_R_PATH;
  if(c=='/'&&n&&out[n-1]=='/')continue;
  out[n++]=c;
 }
 if(n>1&&out[n-1]=='/')n--;
 out[n]=0;
 /* No "." or ".." element: refused, never resolved. */
 for(size_t s=0;s<n;s++)if(out[s]=='/'){
  size_t e=s+1;while(e<n&&out[e]!='/')e++;
  if((e==s+2&&out[s+1]=='.')||(e==s+3&&out[s+1]=='.'&&out[s+2]=='.'))return TSH_R_PATH;
 }
 if(under(out,"/dev",true,false)||under(out,recordings,true,false)||starts(out,lock_record,true))return TSH_R_PATH;
 if(cmd==TSH_CMD_CAT){
  for(unsigned k=0;k<sizeof sounds/sizeof *sounds;k++)if(ends(out,n,sounds[k]))return TSH_R_PATH;
  if(starts(out,cat_prefix,false))return TSH_R_OK;
  for(unsigned k=0;k<sizeof cat_under/sizeof *cat_under;k++)if(under(out,cat_under[k],false,true))return TSH_R_OK;
  return TSH_R_PATH;
 }
 for(unsigned k=0;k<sizeof tree_roots/sizeof *tree_roots;k++)if(under(out,tree_roots[k],false,false))return TSH_R_OK;
 return TSH_R_PATH;
}
uint32_t tsh_log_window(uint32_t wanted,uint32_t ring){
 uint32_t n=wanted?wanted:TSH_LOG_DEFAULT,cap=caps[TSH_CMD_LOG];
 if(n>cap)n=cap;
 return n<ring?n:ring;
}
