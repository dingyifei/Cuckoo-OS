/* Host test of shell_core.c's fixed paths against their owners. The backup refresh's files that brstate reads are compared
 * with recovery-v1/storage.c's own table (rs_path) and RS_RETAINED_DIR, so a rename there fails here instead of making
 * brstate report "absent" for a file that is there. Also: the shell's own fixed paths against the shared path rules (the
 * refresh's files stay readable by stat and cat, the df mounts are ls roots, the log ring is reachable only through logtail).
 * shell_core.c is included for its static tables; the shell_io_* calls it makes are never reached here. */
#include "../src/shell-v1/shell_core.c"
#include <stdio.h>
#include <stdlib.h>
#define CHECK(x) do{if(!(x)){fprintf(stderr,"FAIL %s:%d: %s\n",__FILE__,__LINE__,#x);exit(1);}}while(0)
/* Never called by this test; present so that shell_core.c links. */
#define NEVER {fprintf(stderr,"FAIL: %s was called\n",__func__);exit(1);}
uint32_t shell_io_ms(void)NEVER
uint32_t shell_io_random(void)NEVER
void *shell_io_alloc(size_t n){(void)n;NEVER}
unsigned shell_io_gate(void)NEVER
bool shell_io_install_busy(void)NEVER
uint32_t shell_io_refresh(void)NEVER
bool shell_io_lvgl(uint32_t *u,uint32_t *p){(void)u;(void)p;NEVER}
bool shell_io_post(const TSHJob *j){(void)j;NEVER}
void shell_io_send(const uint8_t *p,size_t n){(void)p;(void)n;NEVER}
void shell_io_note(unsigned o,unsigned c,unsigned r,uint32_t u,unsigned b){(void)o;(void)c;(void)r;(void)u;(void)b;NEVER}
int shell_io_open(const char *p){(void)p;NEVER}
int shell_io_read(int f,void *p,unsigned n){(void)f;(void)p;(void)n;NEVER}
bool shell_io_seek(int f,uint32_t o){(void)f;(void)o;NEVER}
void shell_io_close(int f){(void)f;NEVER}
int shell_io_lstat(const char *p,uint32_t *m,uint32_t *b){(void)p;(void)m;(void)b;NEVER}
void *shell_io_dir(const char *p){(void)p;NEVER}
const char *shell_io_dir_next(void *d){(void)d;NEVER}
void shell_io_dir_end(void *d){(void)d;NEVER}
bool shell_io_volume(const char *p,uint32_t o[3]){(void)p;(void)o;NEVER}
uint32_t shell_io_chip_id(void)NEVER
uint32_t shell_io_epoch(void)NEVER
const uint8_t *shell_io_build(void)NEVER
const char *shell_io_stock(void)NEVER
const char *shell_io_label(void)NEVER
bool shell_io_receipt(const uint8_t *d,unsigned n,BRPackage *o){(void)d;(void)n;(void)o;NEVER}
static unsigned rule(const char *p,unsigned cmd){char out[TSH_PATH_MAX+1];return tsh_path_rule(p,cmd,out);}
int main(void){
 unsigned n=0;
 /* brstate's files are storage.c's: the counter, the receipt, both records. */
 CHECK(!strcmp(br_attempts,rs_path(BR_ATTEMPTS)));n++;
 CHECK(!strcmp(br_published,rs_path(BR_PUBLISHED)));n++;
 for(unsigned i=0;i<2;i++){CHECK(!strcmp(br_records[i],rs_path(BR_RECORD+i)));n++;}
 /* the retained listing: every retained member lies directly in RS_RETAINED_DIR */
 for(unsigned i=BR_AUDIO;i<=BR_VAD;i++){
  const char *p=rs_path(i);size_t k=strlen(RS_RETAINED_DIR);
  CHECK(p&&!strncmp(p,RS_RETAINED_DIR,k)&&p[k]=='/'&&!strchr(p+k+1,'/'));n++;
 }
 /* the shell's own rules leave them readable by the phone too */
 const char *own[]={br_attempts,br_published,br_records[0],br_records[1],RS_RETAINED_DIR "/smf.json"};
 for(unsigned i=0;i<sizeof own/sizeof *own;i++){CHECK(rule(own[i],TSH_CMD_STAT)==TSH_R_OK&&rule(own[i],TSH_CMD_CAT)==TSH_R_OK);n++;}
 CHECK(rule(RS_RETAINED_DIR,TSH_CMD_LS)==TSH_R_OK);n++;
 for(unsigned i=0;i<sizeof df_mounts/sizeof *df_mounts;i++){CHECK(rule(df_mounts[i],TSH_CMD_LS)==TSH_R_OK);n++;}
 /* the log ring: logtail's fixed path, never a path the phone may name */
 CHECK(!strcmp(ring,"/dev/rnsyslog"));
 for(unsigned c=TSH_CMD_LS;c<=TSH_CMD_CAT;c++){CHECK(rule(ring,c)==TSH_R_PATH);n++;}
 printf("shell-core: PASS (%u checks: brstate's paths are storage.c's rs_path entries and RS_RETAINED_DIR, the phone's rules keep them readable, the df mounts are ls roots, the log ring only through logtail)\n",n);
 return 0;
}
