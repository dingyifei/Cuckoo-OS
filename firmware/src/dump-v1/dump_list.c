/* The inventory (region 0): plain text, one line each, built in steps so rnlink's thread is never held for long.
 *   TIO-DUMP-INVENTORY 1
 *   region <id> <bytes> <flags>
 *   v <block bytes> <blocks> <free> <available> <path>      one per mounted volume ("x <path>": none there)
 *   bad <physical block>                                    every block the NAND marks bad
 *   map <logical block> <physical block>                    every remapped block (65535: none)
 *   nand end
 *   d <path>    a folder; its entries follow once the walk reaches it
 *   f <bytes> <path>    a file ("f ? <path>": its size could not be read)
 *   x <path>    a folder that could not be opened
 *   end, or truncated when the text was full
 * Names and sizes only, no file is opened. Numbers are decimal. The walk needs no memory of its own: the text's own "d"
 * lines are its list of folders to visit. Each folder is opened and closed inside one step, on one thread. */
#include "dump_core.h"
#include <string.h>
enum {HEAD=0,VOLUMES,BLOCKS,WALK};   /* s.length is 0 while the list is built; pos: the stage in bits 16.., the index below */
#define ROOM (TDD_INVENTORY_MAX-16u)   /* the last line always fits */
#define BLOCKS_A_STEP 64u
#define PATH 256u
static const char *const roots[]={"/mnt/nand_font","/mnt/nand_resource","/mnt/nand_resource_backup","/mnt/nand_ota","/mnt/nand_data","/data"};
#define ROOTS (sizeof roots/sizeof *roots)
static bool put(TDDSegment *x,const char *s,size_t n,uint32_t limit){
 if(n>limit-x->text)return false;memcpy(x->list+x->text,s,n);x->text+=(uint32_t)n;return true;
}
/* "<word> <n> <n> ... <path>[/<name>]\n", whole or not at all. */
static bool line(TDDSegment *x,const char *word,const uint32_t *v,unsigned n,const char *path,const char *name){
 uint32_t was=x->text;bool ok=put(x,word,strlen(word),ROOM);char t[10];
 for(unsigned i=0;i<n;i++)ok=ok&&put(x," ",1,ROOM)&&put(x,t,tdp_number(t,v[i],10),ROOM);
 if(path)ok=ok&&put(x," ",1,ROOM)&&put(x,path,strlen(path),ROOM);
 if(name)ok=ok&&put(x,"/",1,ROOM)&&put(x,name,strlen(name),ROOM);
 ok=ok&&put(x,"\n",1,ROOM);if(!ok)x->text=was;return ok;
}
static bool finish(TDDSegment *x,bool whole){(void)put(x,whole?"end\n":"truncated\n",whole?4:10,TDD_INVENTORY_MAX);return false;}
/* A name that would break the line format is left out of the walk, as "." and ".." are. */
static bool plain(const char *s){if(!*s||(s[0]=='.'&&(!s[1]||(s[1]=='.'&&!s[2]))))return false;for(;*s;s++)if((unsigned char)*s<32)return false;return true;}
static bool folder(TDDSegment *x,const char *path){
 void *dir=dump_io_dir(path);if(!dir)return line(x,"x",NULL,0,path,NULL);
 size_t base=strlen(path);bool ok=true,directory=false;char full[PATH];memcpy(full,path,base);full[base]='/';
 for(const char *name;ok&&(name=dump_io_dir_next(dir,&directory));){
  size_t n=strlen(name);if(!plain(name))continue;
  if(base+n+2>PATH){ok=line(x,"f ?",NULL,0,path,name);continue;}   /* too long to follow: named, not visited */
  if(directory){ok=line(x,"d",NULL,0,path,name);continue;}
  uint32_t bytes=0;memcpy(full+base+1,name,n+1);
  ok=dump_io_file_bytes(full,&bytes)?line(x,"f",&bytes,1,path,name):line(x,"f ?",NULL,0,path,name);
 }
 dump_io_dir_end(dir);return ok;
}
bool dump_list_step(TDDSegment *x){
 unsigned stage=x->pos>>16,i=x->pos&0xffffu;bool ok=true;
 if(stage==HEAD){
  ok=line(x,"TIO-DUMP-INVENTORY 1",NULL,0,NULL,NULL);
  for(unsigned r=0;ok&&r<TDD_REGIONS;r++){uint32_t v[]={r,tdd_regions[r].bytes,tdd_regions[r].flags};ok=line(x,"region",v,3,NULL,NULL);}
  x->pos=VOLUMES<<16;
 }else if(stage==VOLUMES){
  uint32_t v[4];ok=dump_io_volume(roots[i],v)?line(x,"v",v,4,roots[i],NULL):line(x,"x",NULL,0,roots[i],NULL);
  x->pos=i+1<ROOTS?x->pos+1:BLOCKS<<16;
 }else if(stage==BLOCKS){
  for(unsigned b=i;ok&&b<i+BLOCKS_A_STEP;b++){
   if(dump_io_nand_bad(x->nand,b)){uint32_t v=b;ok=line(x,"bad",&v,1,NULL,NULL);}
   if(ok&&b&&b<tdd_regions[TDD_REGION_SPARE].first){uint32_t v[]={b,dump_io_nand_map(x->nand,b)};if(v[1]!=b)ok=line(x,"map",v,2,NULL,NULL);}
  }
  if(i+BLOCKS_A_STEP<TDD_NAND_BLOCKS)x->pos+=BLOCKS_A_STEP;
  else{
   x->pos=WALK<<16;ok=ok&&line(x,"nand end",NULL,0,NULL,NULL);x->cursor=x->text;
   for(unsigned r=0;ok&&r<ROOTS;r++)ok=line(x,"d",NULL,0,roots[r],NULL);
  }
 }else{
  while(x->cursor<x->text){
   const char *s=(const char *)x->list+x->cursor;uint32_t n=0;while(s[n]!='\n')n++;   /* every line ends with one */
   x->cursor+=n+1;if(n<3||s[0]!='d'||s[1]!=' '||n-2>=PATH)continue;
   char path[PATH];memcpy(path,s+2,n-2);path[n-2]=0;
   if(!folder(x,path))return finish(x,false);
   return true;
  }
  return finish(x,true);
 }
 return ok?true:finish(x,false);
}
