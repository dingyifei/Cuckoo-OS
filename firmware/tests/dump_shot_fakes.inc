/* The screenshot's fakes, for dump_core_test.c. The display's memory is three real buffers in pages that can only be read while
 * code under test runs, so a write to any of them ends the test. Look says at which of a try's looks something changes. */
#include <sys/mman.h>
enum {STRIDE=302,MARGIN=16,PANEL=280,SCAN=STRIDE*PANEL};
static uint8_t *Scan[3];static TDDScreen Screen;static unsigned ShotGate,Looks;static bool NoScreen,Uncovered=true;
static void (*OnLook)(unsigned look);
static void scan_write(bool on){for(unsigned i=0;i<3;i++)CHECK(!mprotect(Scan[i],SCAN,on?PROT_READ|PROT_WRITE:PROT_READ));}
/* Every byte is worked out from its buffer and its place; the margins hold a value that no picture of these has. */
static uint8_t scan_byte(unsigned buffer,unsigned y,unsigned x){return x<MARGIN||x>=STRIDE-MARGIN?(uint8_t)(0xe0+buffer):(uint8_t)((x*7+y*13+buffer*29)%0xd0);}
static void show_reset(void){
 for(unsigned b=0;b<3;b++)if(!Scan[b]){Scan[b]=mmap(NULL,SCAN,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANON,-1,0);CHECK(Scan[b]!=MAP_FAILED);}
 scan_write(true);for(unsigned b=0;b<3;b++)for(unsigned y=0;y<PANEL;y++)for(unsigned x=0;x<STRIDE;x++)Scan[b][y*STRIDE+x]=scan_byte(b,y,x);
 scan_write(false);
 memset(&Screen,0,sizeof Screen);Screen.main=Scan[0];Screen.left=Scan[1];Screen.right=Scan[2];Screen.stride=STRIDE;Screen.margin=MARGIN;Screen.panel=1;Screen.compose=77;Screen.frame=Screen.last=5;
 ShotGate=0;Looks=0;NoScreen=false;Uncovered=true;OnLook=NULL;
}
unsigned dump_io_shot_gate(void){return ShotGate;}
bool dump_io_screen(TDDScreen *s){Looks++;if(OnLook)OnLook(Looks);*s=Screen;return !NoScreen;}
bool dump_io_uncovered(void){return Uncovered;}
void dump_io_build(char out[8]){memcpy(out,"0a1b2c3d",8);}
